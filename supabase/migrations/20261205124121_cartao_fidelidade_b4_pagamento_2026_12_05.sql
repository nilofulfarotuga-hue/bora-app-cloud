-- Aplicada em produção a 2026-12-05; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Origem: supabase/migrations/PROPOSTA_20261205_cartao_fidelidade_b4_pagamento.sql (igual ao de produção ignorando comentários e espaços).
-- =============================================================================
-- Cartão de fidelidade — BLOCO B4: o prémio desconta no pagamento e a loja paga-o no acerto.
-- Missão parceiros-fidelidade-relatorio-2026-12-05.
--
-- ⚠️ MEXE EM DINHEIRO. AUTORIZO do Danilo 05/12/2026 09:18, por voz (e2e_log 22999):
--    "eu já autorizo essa parte de dinheiro do cartão de fidelidade."
--    Vale só para este B4. Aplicar DEPOIS de PROPOSTA_20261205_cartao_fidelidade_loja.sql.
--
-- A CONTA (prémio P, em cêntimos):
--   cliente  paga  total − P              (cartão, MB Way e dinheiro)
--   loja     recebe parte_da_loja − P     (linha 'cartao_fidelidade' negativa no razão)
--   Bora     igual (comissão e taxas não mudam)
--   estafeta igual (driver_earnings não muda; em dinheiro cobra menos P e deve menos P)
--   P = prato_ate: MIN(valor do prémio, produtos, o que falta pagar)
--       desconto_pct: MIN(produtos × pct, o que falta pagar)
--   Nunca acima do que falta pagar depois de saldo, crédito de menu e tokens. Um prémio só se
--   usa uma vez (FOR UPDATE + estado 'usado' + índice único por pedido). Pedido cancelado
--   devolve o prémio a 'ganho'. "Ir buscar" (takeaway) fica de fora, como o vale do check-in.
--
-- COMO (o caminho que já existe, para nada ficar de fora):
--   * o desconto soma-se a menu_credit_applied_cents no create_order (como o crédito das
--     reservas). Assim o valor cobrado no cartão, o cash_total_due que o estafeta cobra, o
--     finalize_storeshopping_purchase, o order_cash_in_hand, o post_order_to_ledger (dívida do
--     estafeta), o código de entrega e o recibo já o descontam sem mudar nada neles;
--   * o quote_order_pricing (valor do PaymentIntent do cartão) desconta o mesmo valor,
--     sem gastar o prémio;
--   * a parte que a loja paga fica numa linha própria do razão (type 'cartao_fidelidade',
--     negativa), como a embalagem, e o compute_partner_weekly_settlement soma-a ao líquido.
--     Não entra em 'earning' para não estragar a conferência ledger = order_financials do
--     extrato_parceiro.
--
-- As três funções grandes (_create_order_core, quote_order_pricing,
-- compute_partner_weekly_settlement) são remendadas por âncoras sobre a versão que estiver no
-- servidor: cada âncora tem de existir UMA vez, senão a migração rebenta e nada muda.
-- Versões conferidas a 05/12/2026 (md5 de pg_get_functiondef):
--   _create_order_core 83181796597a8e9e5330db5fd2a02e35
--   quote_order_pricing 0c8ce51f839f03621533d4af92f194f7
--   compute_partner_weekly_settlement 9b5dc5b9760a5f3dc5e6d3aba8d98886
-- Desligar sem migração: platform_settings.cartao_fidelidade_desconto_no_pagamento = false
-- (o prémio volta a ser dado à mão pela loja).
-- =============================================================================

-- 1. Razão: novo tipo de linha + coluna no acerto persistido ---------------------
ALTER TABLE public.ledger_entries DROP CONSTRAINT IF EXISTS ledger_entries_type_check;
ALTER TABLE public.ledger_entries ADD CONSTRAINT ledger_entries_type_check
  CHECK (type = ANY (ARRAY['earning', 'cash_adjustment', 'commission', 'payout',
                           'deposit_volta', 'embalagem', 'cartao_fidelidade']));

ALTER TABLE public.partner_weekly_settlements
  ADD COLUMN IF NOT EXISTS cartao_fidelidade_total numeric NOT NULL DEFAULT 0;
COMMENT ON COLUMN public.partner_weekly_settlements.cartao_fidelidade_total IS
  'Prémios do cartão de fidelidade descontados aos clientes na semana (negativo: a loja paga). Já entra no net_balance.';

-- 2. A conta do desconto (pura) ---------------------------------------------------
CREATE OR REPLACE FUNCTION public.cartao_fidelidade_desconto_calc(
  p_tipo text, p_valor_cents int, p_pct int, p_itens_cents int, p_restante_cents int)
RETURNS int
LANGUAGE sql
IMMUTABLE
AS $function$
  SELECT GREATEST(0, LEAST(
           CASE WHEN p_tipo = 'desconto_pct'
                THEN ROUND(GREATEST(COALESCE(p_itens_cents, 0), 0) * GREATEST(COALESCE(p_pct, 0), 0) / 100.0)::int
                ELSE LEAST(GREATEST(COALESCE(p_valor_cents, 0), 0), GREATEST(COALESCE(p_itens_cents, 0), 0))
           END,
           GREATEST(COALESCE(p_restante_cents, 0), 0)))::int;
$function$;
GRANT EXECUTE ON FUNCTION public.cartao_fidelidade_desconto_calc(text, int, int, int, int) TO authenticated, service_role;

-- 3. Pré-visualização (quote, carrinho): quanto desconta, sem gastar --------------
CREATE OR REPLACE FUNCTION public.cartao_fidelidade_desconto_previsto(
  p_user_id uuid, p_restaurant_id text, p_itens_cents int, p_restante_cents int)
RETURNS int
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_p public.cartao_fidelidade_premios%ROWTYPE;
BEGIN
  IF p_user_id IS NULL OR p_restaurant_id IS NULL OR NOT public._cartao_fidelidade_desconto_ligado() THEN
    RETURN 0;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.restaurants r WHERE r.id = p_restaurant_id AND COALESCE(r.is_partner, false)) THEN
    RETURN 0;
  END IF;
  SELECT * INTO v_p FROM public.cartao_fidelidade_premios p
   WHERE p.restaurant_id = p_restaurant_id AND p.user_id = p_user_id AND p.estado = 'ganho'
   ORDER BY p.ganho_em LIMIT 1;
  IF NOT FOUND THEN
    RETURN 0;
  END IF;
  RETURN public.cartao_fidelidade_desconto_calc(v_p.regra->>'premio_tipo',
           (v_p.regra->>'premio_valor_cents')::int, (v_p.regra->>'premio_pct')::int,
           p_itens_cents, p_restante_cents);
END;
$function$;
REVOKE ALL ON FUNCTION public.cartao_fidelidade_desconto_previsto(uuid, text, int, int) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.cartao_fidelidade_desconto_previsto(uuid, text, int, int) TO service_role;

-- 4. Gastar o prémio no pedido (só o create_order chama) ----------------------------
CREATE OR REPLACE FUNCTION public.cartao_fidelidade_usar_no_pedido(
  p_user_id uuid, p_restaurant_id text, p_order_id text, p_itens_cents int, p_restante_cents int)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_p public.cartao_fidelidade_premios%ROWTYPE;
  v_desc int;
BEGIN
  IF p_user_id IS NULL OR p_restaurant_id IS NULL OR p_order_id IS NULL
     OR NOT public._cartao_fidelidade_desconto_ligado() THEN
    RETURN jsonb_build_object('used', false, 'desconto_cents', 0);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.restaurants r WHERE r.id = p_restaurant_id AND COALESCE(r.is_partner, false)) THEN
    RETURN jsonb_build_object('used', false, 'desconto_cents', 0);
  END IF;
  -- O mais antigo à espera, trancado: dois pedidos ao mesmo tempo nunca gastam o mesmo prémio.
  SELECT * INTO v_p FROM public.cartao_fidelidade_premios p
   WHERE p.restaurant_id = p_restaurant_id AND p.user_id = p_user_id AND p.estado = 'ganho'
   ORDER BY p.ganho_em LIMIT 1
   FOR UPDATE SKIP LOCKED;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('used', false, 'desconto_cents', 0);
  END IF;
  v_desc := public.cartao_fidelidade_desconto_calc(v_p.regra->>'premio_tipo',
              (v_p.regra->>'premio_valor_cents')::int, (v_p.regra->>'premio_pct')::int,
              p_itens_cents, p_restante_cents);
  IF v_desc <= 0 THEN
    -- Nada a pagar (saldo/tokens cobriram tudo): o prémio fica para a próxima.
    RETURN jsonb_build_object('used', false, 'desconto_cents', 0);
  END IF;
  UPDATE public.cartao_fidelidade_premios
     SET estado = 'usado', usado_no_order_id = p_order_id, usado_em = now(), desconto_cents = v_desc
   WHERE id = v_p.id AND estado = 'ganho';
  RETURN jsonb_build_object('used', true, 'desconto_cents', v_desc, 'premio_id', v_p.id);
END;
$function$;
REVOKE ALL ON FUNCTION public.cartao_fidelidade_usar_no_pedido(uuid, text, text, int, int) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.cartao_fidelidade_usar_no_pedido(uuid, text, text, int, int) TO service_role;

-- 5. Entregue → a loja paga o prémio no razão; cancelado → o prémio volta ------------
CREATE OR REPLACE FUNCTION public._cartao_fidelidade_no_razao()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_p public.cartao_fidelidade_premios%ROWTYPE;
BEGIN
  IF NEW.status = 'delivered' THEN
    -- Mesmas condições do post_order_to_ledger (só pedidos pagos de loja parceira).
    IF NEW.payment_status IS DISTINCT FROM 'paid' OR NOT COALESCE(NEW.is_partner_store, false) THEN
      RETURN NEW;
    END IF;
    SELECT * INTO v_p FROM public.cartao_fidelidade_premios
     WHERE usado_no_order_id = NEW.id AND estado = 'usado' AND COALESCE(desconto_cents, 0) > 0;
    IF NOT FOUND THEN
      RETURN NEW;
    END IF;
    -- Dinheiro que fica na loja (ir buscar / loja chamou): o acerto já lhe conta o total cheio
    -- em cash_kept_by_partner e ela só recebeu total − P em mão — já pagou o prémio.
    IF NEW.payment_method = 'cash'
       AND (NEW.takeaway_picked_up_at IS NOT NULL
            OR public.pedido_parceiro_chamou(NEW.is_partner_store, NEW.order_type, NEW.user_id)) THEN
      RETURN NEW;
    END IF;
    INSERT INTO public.ledger_entries (user_id, user_type, order_id, amount, type, reference)
    VALUES (NEW.restaurant_id::text, 'restaurant', NEW.id::uuid,
            -ROUND(v_p.desconto_cents / 100.0, 2), 'cartao_fidelidade', 'cartao_fidelidade')
    ON CONFLICT (order_id, user_id, type, reference) DO NOTHING;
  ELSIF NEW.status IN ('cancelled', 'rejected') THEN
    UPDATE public.cartao_fidelidade_premios
       SET estado = 'ganho', usado_no_order_id = NULL, usado_em = NULL, desconto_cents = NULL
     WHERE usado_no_order_id = NEW.id AND estado = 'usado';
  END IF;
  RETURN NEW;
EXCEPTION WHEN OTHERS THEN
  -- Nunca trava a entrega nem o cancelamento; a conferência do fecho apanha a falta.
  RAISE WARNING '[cartao_fidelidade_no_razao] pedido %: %', NEW.id, SQLERRM;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._cartao_fidelidade_no_razao() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS orders_cartao_fidelidade_razao ON public.orders;
CREATE TRIGGER orders_cartao_fidelidade_razao
  AFTER UPDATE OF status ON public.orders
  FOR EACH ROW
  WHEN (NEW.status IS DISTINCT FROM OLD.status AND NEW.status IN ('delivered', 'cancelled', 'rejected'))
  EXECUTE FUNCTION public._cartao_fidelidade_no_razao();

-- 6. Remendos por âncora nas três funções de dinheiro ----------------------------------
CREATE OR REPLACE FUNCTION pg_temp._remendar(p_func regprocedure, p_marca text, p_pares text[])
RETURNS void
LANGUAGE plpgsql
AS $function$
DECLARE
  v_d text := pg_get_functiondef(p_func);
  v_i int;
  v_n int;
BEGIN
  IF position(p_marca IN v_d) > 0 THEN
    RAISE NOTICE '% já tem o remendo do cartão de fidelidade', p_func;
    RETURN;
  END IF;
  FOR v_i IN 1 .. array_length(p_pares, 1) / 2 LOOP
    v_n := (length(v_d) - length(replace(v_d, p_pares[2 * v_i - 1], ''))) / length(p_pares[2 * v_i - 1]);
    IF v_n <> 1 THEN
      RAISE EXCEPTION '%: âncora % aparece % vezes (tem de ser 1) — nada aplicado', p_func, v_i, v_n;
    END IF;
    v_d := replace(v_d, p_pares[2 * v_i - 1], p_pares[2 * v_i]);
  END LOOP;
  EXECUTE v_d;
END;
$function$;

-- 6a. create_order: gasta o prémio e soma-o ao crédito de menu.
SELECT pg_temp._remendar('public._create_order_core(jsonb)'::regprocedure, 'cartao_fidelidade_usar_no_pedido', ARRAY[
E'  v_credit_cents       INTEGER := 0;\n',
E'  v_credit_cents       INTEGER := 0;\n  v_fid_result         JSONB;            -- 05/12/2026 cartão de fidelidade (B4)\n  v_fid_cents          INTEGER := 0;\n',

E'  v_charge_total := GREATEST(0, v_customer_total - v_wallet_eur - (v_credit_cents / 100.0) - (v_token_cents / 100.0));',
E'  -- 05/12/2026 B4 cartão de fidelidade (AUTORIZO do Danilo 05/12 09:18, e2e_log 22999): o prémio\n' ||
E'  -- ganho nesta loja desconta no total (nunca acima do que falta pagar) e entra no crédito de menu,\n' ||
E'  -- que o cartão, o dinheiro do estafeta, o finalize e o recibo já descontam. A loja paga-o no acerto.\n' ||
E'  IF v_restaurant_id IS NOT NULL AND v_is_partner_store AND NOT v_is_takeaway THEN\n' ||
E'    v_fid_result := public.cartao_fidelidade_usar_no_pedido(\n' ||
E'      v_user_id, v_restaurant_id, v_order_id,\n' ||
E'      ROUND(v_subtotal_server * 100)::int,\n' ||
E'      GREATEST(0, ROUND((v_customer_total - v_wallet_eur - v_credit_cents / 100.0 - v_token_cents / 100.0) * 100))::int);\n' ||
E'    v_fid_cents := COALESCE((v_fid_result->>''desconto_cents'')::int, 0);\n' ||
E'    v_credit_cents := v_credit_cents + v_fid_cents;\n' ||
E'  END IF;\n\n' ||
E'  v_charge_total := GREATEST(0, v_customer_total - v_wallet_eur - (v_credit_cents / 100.0) - (v_token_cents / 100.0));',

E'    ''menu_credit_applied_cents'', v_credit_cents,\n',
E'    ''menu_credit_applied_cents'', v_credit_cents,\n    ''cartao_fidelidade_desconto_cents'', v_fid_cents,\n'
]);

-- 6b. quote (valor do PaymentIntent do cartão e o carrinho): o mesmo desconto, sem gastar.
SELECT pg_temp._remendar('public.quote_order_pricing(jsonb)'::regprocedure, 'cartao_fidelidade_desconto_previsto', ARRAY[
E'  v_token_cap INTEGER;\n',
E'  v_token_cap INTEGER;\n  v_fid_cents INTEGER := 0;   -- 05/12/2026 cartão de fidelidade (B4)\n',

E'  IF v_include_debt THEN\n',
E'  -- 05/12/2026 B4 cartão de fidelidade: a mesma conta do create_order, sem gastar o prémio.\n' ||
E'  IF v_restaurant_id IS NOT NULL AND v_is_partner_store AND NOT v_is_takeaway THEN\n' ||
E'    v_fid_cents := public.cartao_fidelidade_desconto_previsto(v_user_id, v_restaurant_id,\n' ||
E'      ROUND(v_subtotal_server * 100)::int, GREATEST(0, ROUND(v_charge_total * 100))::int);\n' ||
E'    v_charge_total := GREATEST(0, v_charge_total - v_fid_cents / 100.0);\n' ||
E'  END IF;\n\n' ||
E'  IF v_include_debt THEN\n',

E'    ''tokens_applied_value_cents'', v_token_cents,\n',
E'    ''tokens_applied_value_cents'', v_token_cents,\n    ''cartao_fidelidade_desconto_cents'', v_fid_cents,\n'
]);

-- 6c. Acerto semanal da loja: soma a linha do prémio (negativa) ao líquido.
SELECT pg_temp._remendar('public.compute_partner_weekly_settlement(text,timestamptz,boolean)'::regprocedure, 'v_fidelidade', ARRAY[
E'  v_embalagem numeric := 0; -- 23/11/2026 embalagem da loja\n',
E'  v_embalagem numeric := 0; -- 23/11/2026 embalagem da loja\n  v_fidelidade numeric := 0; -- 05/12/2026 cartão de fidelidade: prémios que a loja paga (negativo)\n',

E'  v_net := ROUND(v_share + v_deposit + v_embalagem - v_cash_partner - v_extra_receitas, 2);',
E'  -- 05/12/2026 cartão de fidelidade (AUTORIZO 09:18): o prémio descontado ao cliente sai da parte da loja.\n' ||
E'  SELECT COALESCE(SUM(le.amount), 0) INTO v_fidelidade\n' ||
E'    FROM public.ledger_entries le\n' ||
E'    JOIN public.orders o ON o.id = le.order_id::text\n' ||
E'   WHERE le.user_type = ''restaurant'' AND le.type = ''cartao_fidelidade''\n' ||
E'     AND o.restaurant_id = p_partner_id\n' ||
E'     AND o.status = ''delivered''\n' ||
E'     AND o.delivered_at >= v_bounds.week_start\n' ||
E'     AND o.delivered_at <= v_bounds.week_end;\n' ||
E'  v_net := ROUND(v_share + v_deposit + v_embalagem + v_fidelidade - v_cash_partner - v_extra_receitas, 2);',

E'      pago_em_mao_na_recolha, comissao_extra, comissao_extra_receitas, embalagem_total\n',
E'      pago_em_mao_na_recolha, comissao_extra, comissao_extra_receitas, embalagem_total, cartao_fidelidade_total\n',

E'      v_pago_recolha, v_extra, v_extra_receitas, v_embalagem\n',
E'      v_pago_recolha, v_extra, v_extra_receitas, v_embalagem, v_fidelidade\n',

E'      embalagem_total         = EXCLUDED.embalagem_total,\n',
E'      embalagem_total         = EXCLUDED.embalagem_total,\n      cartao_fidelidade_total = EXCLUDED.cartao_fidelidade_total,\n',

E'    ''embalagem_total'', v_embalagem,\n',
E'    ''embalagem_total'', v_embalagem,\n    ''cartao_fidelidade_total'', v_fidelidade,\n'
]);

-- 7. Ligar (autorizado) ---------------------------------------------------------------
INSERT INTO public.platform_settings (key, value, description, category)
VALUES ('cartao_fidelidade_desconto_no_pagamento', 'true'::jsonb,
        'Cartão de fidelidade: o prémio desconta no total do cliente e sai do acerto da loja. AUTORIZO do Danilo 05/12/2026 09:18 (e2e_log 22999). false = a loja dá o prémio à mão.',
        'parceiros')
ON CONFLICT (key) DO UPDATE SET value = 'true'::jsonb, description = EXCLUDED.description;

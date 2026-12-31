-- CARTÃO: segurar o valor e cobrar só depois do talão (ordem do Danilo, 31/12/2026 18:28:
-- "vai cobrar dele só depois que o estafeta passar no caixa... se for menos vai cobrar só o valor que foi
-- menos, se for mais vai cobrar mais... Se der, pode fazer").
--
-- Loja onde o ESTAFETA compra (não-parceira, restaurant/storeShopping), pedido pago com cartão e reservado:
--   · o estafeta aceita           → NÃO se cobra (o valor fica só seguro no cartão);
--   · o talão fecha               → cobra o reservado MENOS o que saiu mais barato (orders.reserva_a_cobrar_cents);
--                                   nada vai para o saldo. Saiu mais caro → cobra o reservado e a diferença à
--                                   parte no mesmo cartão (cobrar-diferenca-peso, como já era);
--   · entregue sem talão          → cobra o reservado (rede de segurança);
--   · reserva quase a caducar     → a ronda cobra (como já era).
-- Loja parceira, MB Way, dinheiro e Favores: nada muda. Nenhum preço, comissão ou taxa muda.
-- Interruptor: platform_settings.cartao_reserva_cobra_no_talao (nasce DESLIGADO; liga-se depois de as
-- funções do servidor estarem publicadas). Repetir a migração não faz nada.

ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS reserva_a_cobrar_cents integer;
COMMENT ON COLUMN public.orders.reserva_a_cobrar_cents IS
  'Cartão reservado: quanto cobrar da reserva depois do talão (cêntimos). NULL = talão por fechar ou cobra tudo.';

INSERT INTO public.platform_settings (key, value, description, category)
SELECT 'cartao_reserva_cobra_no_talao', 'false'::jsonb,
       'Cartão: nas lojas onde o entregador compra, cobrar só depois do talão e só o valor certo.',
       (SELECT category FROM public.platform_settings WHERE key = 'cartao_reserva_ligado')
ON CONFLICT (key) DO NOTHING;

-- O talão ainda não fechou e é o estafeta que compra? Então a cobrança espera. (igual a esperaPeloTalao, reserva_cartao.ts)
CREATE OR REPLACE FUNCTION public._reserva_espera_talao(
  p_parceira boolean, p_servico text, p_compra_fechada boolean, p_status text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
  SELECT COALESCE((SELECT value #>> '{}' FROM public.platform_settings WHERE key = 'cartao_reserva_cobra_no_talao'), 'true') <> 'false'
     AND NOT COALESCE(p_parceira, false)
     AND p_servico IN ('restaurant', 'storeShopping')
     AND NOT COALESCE(p_compra_fechada, false)
     AND p_status IS DISTINCT FROM 'delivered';
$f$;
REVOKE ALL ON FUNCTION public._reserva_espera_talao(boolean, text, boolean, text) FROM PUBLIC, anon, authenticated;

DO $mig$
DECLARE
  v_def text;
  v_t   text[];
  -- troca um pedaço que tem de aparecer exatamente uma vez no texto que está no ar
  v_trocas text[][];
BEGIN
  ---------------------------------------------------------------- gatilho da cobrança
  v_def := pg_get_functiondef('public._orders_reserva_cartao_avanca()'::regprocedure);
  IF position('_reserva_espera_talao' IN v_def) = 0 THEN
    v_trocas := ARRAY[ARRAY[
      $a$    v_acao := 'libertar';
  ELSIF$a$,
      $b$    v_acao := 'libertar';
  ELSIF public._reserva_espera_talao(NEW.is_partner_store, NEW.service_type::text, NEW.is_purchase_finalized, NEW.status::text) THEN
    RETURN NEW;  -- 31/12/2026: o estafeta ainda está a comprar; cobra-se quando o talão fechar
  ELSIF$b$]];
    FOREACH v_t SLICE 1 IN ARRAY v_trocas LOOP
      IF (length(v_def) - length(replace(v_def, v_t[1], ''))) <> length(v_t[1]) THEN
        RAISE EXCEPTION 'gatilho: pedaço não encontrado uma vez: %', left(v_t[1], 80);
      END IF;
      v_def := replace(v_def, v_t[1], v_t[2]);
    END LOOP;
    EXECUTE v_def;
  END IF;

  ---------------------------------------------------------------- texto ao cliente
  v_def := pg_get_functiondef('public._acerto_compra_resumo(integer,integer,integer,integer,integer,integer,text,integer)'::regprocedure);
  IF position('cartao_a_menos' IN v_def) = 0 THEN
    v_trocas := ARRAY[ARRAY[
      $a$    WHEN 'cartao_pendente' THEN$a$,
      $b$    WHEN 'cartao_a_menos'  THEN 'Saiu mais barato: cobramos menos ' || public._euros_pt(abs(p_liquido)) || ' no teu cartão.'
    WHEN 'cartao_pendente' THEN$b$]];
    FOREACH v_t SLICE 1 IN ARRAY v_trocas LOOP
      IF (length(v_def) - length(replace(v_def, v_t[1], ''))) <> length(v_t[1]) THEN
        RAISE EXCEPTION 'resumo: pedaço não encontrado uma vez: %', left(v_t[1], 80);
      END IF;
      v_def := replace(v_def, v_t[1], v_t[2]);
    END LOOP;
    EXECUTE v_def;
  END IF;

  ---------------------------------------------------------------- fecho do talão
  v_def := pg_get_functiondef('public.finalizar_talao_nao_parceiro(text,text,integer,jsonb,integer)'::regprocedure);
  IF position('v_reservado' IN v_def) = 0 THEN
    v_trocas := ARRAY[
      ARRAY[$a$  v_conta               jsonb;
BEGIN$a$,
$b$  v_conta               jsonb;
  v_reservado           boolean := false;  -- 31/12/2026: o cartão só tem o valor seguro, por cobrar
  v_a_cobrar_cents      integer;           -- quanto cobrar dessa reserva
BEGIN$b$],
      ARRAY[$a$         cash_total_due, wallet_applied_cents, tokens_applied_value_cents, menu_credit_applied_cents
    INTO v_order$a$,
$b$         cash_total_due, wallet_applied_cents, tokens_applied_value_cents, menu_credit_applied_cents,
         payment_status, reserva_cents, reserva_capturada_em, reserva_libertada_em
    INTO v_order$b$],
      ARRAY[$a$      v_settled_via := v_conta->>'via';
      IF v_settled_via = 'carteira' THEN$a$,
$b$      v_settled_via := v_conta->>'via';
      -- 31/12/2026 (Danilo): cartão só reservado → cobra-se o valor certo agora; nada vai para o saldo.
      v_reservado := v_order.payment_method IN ('card', 'stripe') AND v_order.payment_status = 'authorized'
        AND COALESCE(v_order.reserva_cents, 0) > 0
        AND v_order.reserva_capturada_em IS NULL AND v_order.reserva_libertada_em IS NULL;
      IF v_reservado THEN
        -- nunca acima do reservado; a Stripe não cobra menos de 0,50 €
        v_a_cobrar_cents := LEAST(v_order.reserva_cents, GREATEST(50, v_order.reserva_cents + LEAST(v_net_cents, 0)));
      END IF;
      IF v_settled_via = 'carteira' AND v_reservado THEN
        v_settled_via := 'cartao_a_menos';
        v_total_final_cents := GREATEST(0, v_total_antes_cents + v_net_cents);
        -- só quando parte foi paga com saldo e o que baixou passa a parte do cartão: essa parte volta ao saldo de onde saiu
        v_wallet_credit_cents := LEAST(COALESCE(v_order.wallet_applied_cents, 0),
                                       GREATEST(0, -v_net_cents - (v_order.reserva_cents - v_a_cobrar_cents)));
        IF v_wallet_credit_cents > 0 THEN
          INSERT INTO public.wallet_transactions (user_id, amount_cents, kind, reason, related_order_id, idempotency_key)
          VALUES (v_order.user_id, v_wallet_credit_cents, 'refund_credit_free', 'storeshopping_v2_acerto_compra', p_order_id, 'v2_acerto_' || p_order_id)
          ON CONFLICT (idempotency_key) DO NOTHING;
        END IF;
      ELSIF v_settled_via = 'carteira' THEN$b$],
      ARRAY[$a$        extra_charge_amount = CASE WHEN v_card_extra_cents > 0$a$,
$b$        reserva_a_cobrar_cents = COALESCE(v_a_cobrar_cents, reserva_a_cobrar_cents),
        extra_charge_amount = CASE WHEN v_card_extra_cents > 0$b$],
      ARRAY[$a$    INSERT INTO public.order_purchase_acerto ($a$,
$b$    IF v_settled_via = 'cartao_a_menos' AND v_wallet_credit_cents > 0 THEN
      v_resumo := v_resumo || ' Desses, ' || public._euros_pt(v_wallet_credit_cents) || ' tinhas pago com saldo e voltaram ao teu saldo Bora.';
    END IF;
    INSERT INTO public.order_purchase_acerto ($b$],
      ARRAY[$a$  GET DIAGNOSTICS v_rows = ROW_COUNT;

  RETURN jsonb_build_object($a$,
$b$  GET DIAGNOSTICS v_rows = ROW_COUNT;
  -- o gatilho cobra quando o estado muda; se o pedido já ia a caminho, pede-se aqui (a ronda é a rede)
  IF v_reservado AND v_rows = 0 THEN
    BEGIN PERFORM public._reserva_cartao_chamar('capturar', p_order_id);
    EXCEPTION WHEN OTHERS THEN RAISE WARNING 'cobrar depois do talao %: %', p_order_id, SQLERRM; END;
  END IF;

  RETURN jsonb_build_object($b$]
    ];
    FOREACH v_t SLICE 1 IN ARRAY v_trocas LOOP
      IF (length(v_def) - length(replace(v_def, v_t[1], ''))) <> length(v_t[1]) THEN
        RAISE EXCEPTION 'talao: pedaço não encontrado uma vez: %', left(v_t[1], 80);
      END IF;
      v_def := replace(v_def, v_t[1], v_t[2]);
    END LOOP;
    EXECUTE v_def;
  END IF;

  ---------------------------------------------------------------- ganhos do estafeta
  -- Se a Stripe falhar por momentos, o pedido pode ser entregue ainda 'authorized': o ganho do estafeta
  -- regista-se na mesma (a cobrança continua a ser tentada pela ronda, com alerta).
  v_def := pg_get_functiondef('public.post_order_to_ledger()'::regprocedure);
  IF position('''authorized''' IN v_def) = 0 THEN
    v_t := ARRAY[$a$  IF NEW.payment_status IS DISTINCT FROM 'paid' THEN RETURN NEW; END IF;$a$,
                 $b$  IF COALESCE(NEW.payment_status, '') NOT IN ('paid', 'authorized') THEN RETURN NEW; END IF;$b$];
    IF (length(v_def) - length(replace(v_def, v_t[1], ''))) <> length(v_t[1]) THEN
      RAISE EXCEPTION 'ledger: pedaço não encontrado uma vez';
    END IF;
    EXECUTE replace(v_def, v_t[1], v_t[2]);
  END IF;
END $mig$;

DROP TRIGGER IF EXISTS orders_post_to_ledger ON public.orders;
CREATE TRIGGER orders_post_to_ledger AFTER UPDATE OF status ON public.orders
  FOR EACH ROW WHEN (NEW.status = 'delivered' AND NEW.payment_status IN ('paid', 'authorized'))
  EXECUTE FUNCTION public.post_order_to_ledger();

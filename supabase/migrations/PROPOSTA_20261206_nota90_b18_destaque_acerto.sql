-- ============================================================================
-- PROPOSTA (NÃO APLICADA) · nota-90 B18 · DESTAQUE BORA — LINHA NO ACERTO SEMANAL
-- 06/12/2026 · ramo ai/2026-12-06-nota-90-b18
--
-- ⚠️ ISTO MEXE EM PAGAMENTO/DINHEIRO. Só se aplica com o "autorizo" do Danilo,
-- DEPOIS de PROPOSTA_20261206_nota90_b18_destaque_bora.sql.
--
-- O que faz (só acrescenta, nunca tira nada ao que o acerto já faz):
--   1. partner_weekly_settlements ganha a coluna destaque_bora_total (default 0):
--      a linha própria "Destaque Bora" do acerto, em negativo (a loja paga).
--   2. compute_partner_weekly_settlement: cópia FIEL da versão em produção
--      (lida por pg_get_functiondef a 06/12/2026) + 1 soma nova (v_destaque) que
--      entra no saldo da semana. Com o interruptor destaque_cobrar_no_acerto
--      DESLIGADO (o estado de fábrica), v_destaque = 0 e o resultado é igual,
--      número a número, ao de hoje (provado na base local).
--   3. close_partner_week_settlements: cópia fiel + as lojas que só têm destaque
--      a pagar nessa semana (sem pedidos entregues) também ganham acerto. Com o
--      interruptor desligado, a lista de lojas é a mesma de hoje.
-- A tranche conta na semana (segunda a domingo, Lisboa) em que começa.
-- Não toca em ledger_entries, orders, carteiras, tokens, Stripe.
-- Reverter: docs/propostas/nota-90-2026-12-05/b18/reverter_acerto.sql
-- ============================================================================

insert into public.platform_settings (key, value, description, category) values
  ('destaque_cobrar_no_acerto', 'false'::jsonb,
   'Destaque Bora: cobrar os destaques aprovados no acerto semanal da loja (linha própria "Destaque Bora"). MEXE EM DINHEIRO — só liga com AUTORIZO do Danilo.',
   'destaque_bora')
on conflict (key) do nothing;

alter table public.partner_weekly_settlements
  add column if not exists destaque_bora_total numeric not null default 0;

-- Soma das tranches a cobrar de uma loja numa semana (negativo = a loja paga).
create or replace function public._destaque_total_semana(p_partner_id text, p_week_start timestamptz, p_week_end timestamptz)
returns numeric language sql stable security definer set search_path = public as $$
  select case when coalesce((select value #>> '{}' from public.platform_settings
                               where key = 'destaque_cobrar_no_acerto') = 'true', false)
    then -coalesce((select sum(c.valor) from public.destaque_cobrancas c
                     where c.restaurant_id = p_partner_id and c.estado = 'a_cobrar'
                       and (c.semana_inicio::timestamp at time zone 'Europe/Lisbon') >= p_week_start
                       and (c.semana_inicio::timestamp at time zone 'Europe/Lisbon') <= p_week_end), 0)
    else 0 end;
$$;
revoke all on function public._destaque_total_semana(text, timestamptz, timestamptz) from public, anon, authenticated;

-- Rasto: as tranches que entraram no acerto guardam o settlement_id dele. Quando esse acerto
-- fica pago/recebido, a tranche conta como cobrada (painel: "Já cobrado" / "Falta cobrar").
create or replace function public._destaque_ligar_acerto(p_partner_id text, p_week_start timestamptz,
                                                         p_week_end timestamptz, p_settlement_id uuid)
returns void language sql volatile security definer set search_path = public as $$
  update public.destaque_cobrancas c set settlement_id = p_settlement_id
   where c.restaurant_id = p_partner_id and c.estado = 'a_cobrar'
     and coalesce((select value #>> '{}' from public.platform_settings
                    where key = 'destaque_cobrar_no_acerto') = 'true', false)
     and (c.semana_inicio::timestamp at time zone 'Europe/Lisbon') >= p_week_start
     and (c.semana_inicio::timestamp at time zone 'Europe/Lisbon') <= p_week_end;
$$;
revoke all on function public._destaque_ligar_acerto(text, timestamptz, timestamptz, uuid) from public, anon, authenticated;

CREATE OR REPLACE FUNCTION public.compute_partner_weekly_settlement(p_partner_id text, p_week_start timestamp with time zone DEFAULT NULL::timestamp with time zone, p_persist boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_caller uuid := auth.uid();
  v_bounds record;
  v_total_orders int := 0;
  v_gross numeric := 0;
  v_share numeric := 0;
  v_cash_partner numeric := 0;
  v_pago_recolha numeric := 0; -- 10/11/2026 pagar-na-loja: estafeta pagou a loja em mao na recolha
  v_commission numeric := 0;
  v_net numeric := 0;
  v_deposit numeric := 0;   -- 09/11/2026 Volta
  v_embalagem numeric := 0; -- 23/11/2026 embalagem da loja
  v_fidelidade numeric := 0; -- 05/12/2026 cartão de fidelidade: prémios que a loja paga (negativo)
  v_destaque numeric := 0;  -- 06/12/2026 nota-90 B18: Destaque Bora que a loja paga (negativo)
  v_extra numeric := 0;     -- 14/11/2026 farmacias: comissao extra das vendas na app depois da data de inicio
  v_receitas numeric := 0;  -- 14/11/2026 farmacias: valor dos medicamentos das receitas/pedidos especiais entregues
  v_extra_receitas numeric := 0;
  v_direction text;
  v_id uuid;
BEGIN
  IF v_caller IS NOT NULL AND NOT public._is_admin(v_caller) THEN
    IF NOT EXISTS (SELECT 1 FROM public.restaurants r
                    WHERE r.id = p_partner_id
                      AND COALESCE(r.user_id, r.user_) = v_caller) THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
  END IF;

  SELECT * INTO v_bounds FROM public.driver_settlement_week_bounds(
    COALESCE(p_week_start, now())
  );

  SELECT
    COUNT(*),
    COALESCE(SUM(COALESCE(o.subtotal, 0) + CASE WHEN public.pedido_parceiro_chamou(o.is_partner_store, o.order_type, o.user_id) THEN COALESCE(o.partner_commission_visible, 0) ELSE 0 END), 0),
    COALESCE(SUM(ls.share), 0),
    COALESCE(SUM(CASE WHEN o.payment_method = 'cash'
                       AND (o.takeaway_picked_up_at IS NOT NULL OR public.pedido_parceiro_chamou(o.is_partner_store, o.order_type, o.user_id))
                  THEN COALESCE(o.final_total, o.total, o.price, 0)
                  ELSE 0 END), 0),
    -- 10/11/2026 pagar-na-loja: pedido de app a dinheiro em loja parceira em que o estafeta
    -- pagou a loja na recolha. A loja ja recebeu este valor em mao.
    COALESCE(SUM(CASE WHEN o.payment_method = 'cash'
                       AND COALESCE(o.is_partner_store, false)
                       AND COALESCE(o.is_purchase_finalized, false)
                       AND o.takeaway_picked_up_at IS NULL
                       AND NOT public.pedido_parceiro_chamou(o.is_partner_store, o.order_type, o.user_id)
                  THEN COALESCE(o.final_purchase_value, 0)
                  ELSE 0 END), 0),
    -- 14/11/2026 farmacias (AUTORIZO do Danilo): comissao extra (ex.: 10 %) sobre a parte da loja, so nos
    -- pedidos criados a partir de restaurants.partner_extra_commission_starts_at. Lojas sem % ou sem data: 0.
    COALESCE(ROUND(SUM(COALESCE(ls.share, 0) * public._comissao_extra_pct(o.restaurant_id, o.created_at)), 2), 0)
  INTO v_total_orders, v_gross, v_share, v_cash_partner, v_pago_recolha, v_extra
  FROM public.orders o
  LEFT JOIN LATERAL (
    SELECT SUM(le.amount) AS share
    FROM public.ledger_entries le
    WHERE le.order_id::text = o.id
      AND le.user_type = 'restaurant'
      AND le.type = 'earning'
  ) ls ON true
  WHERE o.restaurant_id = p_partner_id
    AND o.status = 'delivered'
    AND o.delivered_at >= v_bounds.week_start
    AND o.delivered_at <= v_bounds.week_end;

  v_cash_partner := ROUND(v_cash_partner + v_pago_recolha, 2);
  -- A comissao extra sai da parte da loja (a loja ja recebeu ou vai receber 100 %; fica a dever a diferenca).
  v_share := ROUND(v_share - v_extra, 2);
  v_commission := ROUND(v_gross - v_share, 2);

  -- 14/11/2026 farmacias: receitas e pedidos especiais (Favor) entregues na semana. O estafeta paga os
  -- medicamentos na farmacia (a farmacia ja recebeu); depois da data de inicio a farmacia deve os 10 %.
  SELECT COALESCE(ROUND(SUM(COALESCE(pp.valor_medicamentos_cents, 0)) / 100.0, 2), 0),
         COALESCE(ROUND(SUM(COALESCE(pp.valor_medicamentos_cents, 0) / 100.0
                            * public._comissao_extra_pct(pp.restaurant_id, pp.created_at)), 2), 0)
    INTO v_receitas, v_extra_receitas
    FROM public.pedidos_prescricao pp
   WHERE pp.restaurant_id = p_partner_id
     AND pp.estado = 'entregue'
     AND NOT COALESCE(pp.is_demo, false)
     AND pp.entregue_em >= v_bounds.week_start
     AND pp.entregue_em <= v_bounds.week_end;
  v_commission := ROUND(v_commission + v_extra_receitas, 2);

  -- 09/11/2026 Volta: depositos dos pedidos da semana, 100 % do parceiro, a parte da comissao.
  SELECT COALESCE(SUM(le.amount), 0) INTO v_deposit
    FROM public.ledger_entries le
    JOIN public.orders o ON o.id = le.order_id::text
   WHERE le.user_type = 'restaurant' AND le.type = 'deposit_volta'
     AND o.restaurant_id = p_partner_id
     AND o.status = 'delivered'
     AND o.delivered_at >= v_bounds.week_start
     AND o.delivered_at <= v_bounds.week_end;
  -- 23/11/2026 embalagem da loja: 100 % da loja, à parte da comissão.
  SELECT COALESCE(SUM(le.amount), 0) INTO v_embalagem
    FROM public.ledger_entries le
    JOIN public.orders o ON o.id = le.order_id::text
   WHERE le.user_type = 'restaurant' AND le.type = 'embalagem'
     AND o.restaurant_id = p_partner_id
     AND o.status = 'delivered'
     AND o.delivered_at >= v_bounds.week_start
     AND o.delivered_at <= v_bounds.week_end;
  -- 05/12/2026 cartão de fidelidade (AUTORIZO 09:18): o prémio descontado ao cliente sai da parte da loja.
  SELECT COALESCE(SUM(le.amount), 0) INTO v_fidelidade
    FROM public.ledger_entries le
    JOIN public.orders o ON o.id = le.order_id::text
   WHERE le.user_type = 'restaurant' AND le.type = 'cartao_fidelidade'
     AND o.restaurant_id = p_partner_id
     AND o.status = 'delivered'
     AND o.delivered_at >= v_bounds.week_start
     AND o.delivered_at <= v_bounds.week_end;
  -- 06/12/2026 nota-90 B18: Destaque Bora (linha própria). 0 com destaque_cobrar_no_acerto desligado.
  v_destaque := public._destaque_total_semana(p_partner_id, v_bounds.week_start, v_bounds.week_end);
  v_net := ROUND(v_share + v_deposit + v_embalagem + v_fidelidade + v_destaque - v_cash_partner - v_extra_receitas, 2);
  v_direction := CASE
    WHEN v_net > 0 THEN 'bora_pays_partner'
    WHEN v_net < 0 THEN 'partner_pays_bora'
    ELSE 'zero'
  END;

  IF p_persist THEN
    INSERT INTO public.partner_weekly_settlements (
      partner_id, week_start_at, week_end_at,
      total_orders, gross_sales, commission_total, partner_share,
      cash_kept_by_partner, net_balance, direction, status, deposit_volta_total,
      pago_em_mao_na_recolha, comissao_extra, comissao_extra_receitas, embalagem_total, cartao_fidelidade_total,
      destaque_bora_total
    ) VALUES (
      p_partner_id, v_bounds.week_start, v_bounds.week_end,
      v_total_orders, v_gross, v_commission, v_share,
      v_cash_partner, v_net, v_direction, 'pending', v_deposit,
      v_pago_recolha, v_extra, v_extra_receitas, v_embalagem, v_fidelidade,
      v_destaque
    )
    ON CONFLICT (partner_id, week_start_at) DO UPDATE SET
      total_orders            = EXCLUDED.total_orders,
      gross_sales             = EXCLUDED.gross_sales,
      commission_total        = EXCLUDED.commission_total,
      partner_share           = EXCLUDED.partner_share,
      cash_kept_by_partner    = EXCLUDED.cash_kept_by_partner,
      net_balance             = EXCLUDED.net_balance,
      deposit_volta_total     = EXCLUDED.deposit_volta_total,
      pago_em_mao_na_recolha  = EXCLUDED.pago_em_mao_na_recolha,
      comissao_extra          = EXCLUDED.comissao_extra,
      comissao_extra_receitas = EXCLUDED.comissao_extra_receitas,
      embalagem_total         = EXCLUDED.embalagem_total,
      cartao_fidelidade_total = EXCLUDED.cartao_fidelidade_total,
      destaque_bora_total     = EXCLUDED.destaque_bora_total,
      direction               = EXCLUDED.direction
    WHERE public.partner_weekly_settlements.status NOT IN ('paid','received')
    RETURNING id INTO v_id;
    -- 06/12/2026 nota-90 B18: as tranches desta semana ficam ligadas a este acerto (rasto).
    IF v_id IS NOT NULL THEN
      PERFORM public._destaque_ligar_acerto(p_partner_id, v_bounds.week_start, v_bounds.week_end, v_id);
    END IF;
  END IF;

  RETURN jsonb_build_object(
    'partner_id', p_partner_id,
    'week_start', v_bounds.week_start,
    'week_end', v_bounds.week_end,
    'total_orders', v_total_orders,
    'gross_sales', v_gross,
    'commission_total', v_commission,
    'comissao_extra', v_extra,
    'receitas_valor', v_receitas,
    'comissao_extra_receitas', v_extra_receitas,
    'partner_share', v_share,
    'cash_kept_by_partner', v_cash_partner,
    'pago_em_mao_na_recolha', v_pago_recolha,
    'net_balance', v_net,
    'deposit_volta_total', v_deposit,
    'embalagem_total', v_embalagem,
    'cartao_fidelidade_total', v_fidelidade,
    'destaque_bora_total', v_destaque,
    'direction', v_direction,
    'settlement_id', v_id,
    'persisted', p_persist
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.close_partner_week_settlements(p_anchor timestamp with time zone DEFAULT (now() - '1 day'::interval))
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_count int := 0;
  v_p RECORD;
BEGIN
  FOR v_p IN
    SELECT DISTINCT o.restaurant_id AS id
    FROM public.orders o, public.driver_settlement_week_bounds(p_anchor) b
    WHERE o.status = 'delivered'
      AND o.is_partner_store = true
      AND o.restaurant_id IS NOT NULL
      AND o.delivered_at >= b.week_start
      AND o.delivered_at <= b.week_end
    -- 06/12/2026 nota-90 B18: lojas que só têm Destaque Bora a pagar nesta semana.
    UNION
    SELECT DISTINCT c.restaurant_id
    FROM public.destaque_cobrancas c, public.driver_settlement_week_bounds(p_anchor) b
    WHERE c.estado = 'a_cobrar'
      AND coalesce((SELECT value #>> '{}' FROM public.platform_settings
                      WHERE key = 'destaque_cobrar_no_acerto') = 'true', false)
      AND (c.semana_inicio::timestamp AT TIME ZONE 'Europe/Lisbon') >= b.week_start
      AND (c.semana_inicio::timestamp AT TIME ZONE 'Europe/Lisbon') <= b.week_end
  LOOP
    PERFORM public.compute_partner_weekly_settlement(v_p.id, p_anchor, true);
    v_count := v_count + 1;
  END LOOP;
  RETURN v_count;
END;
$function$;

-- (as permissões de compute_/close_ ficam como estão em produção: CREATE OR REPLACE não as muda)

-- Histórico do parceiro e "Acertos da semana" do admin passam a trazer destaque_bora_total, para
-- uma semana fechada explicar o net_balance mais baixo (mesma técnica da embalagem, 23/11/2026).
-- Só corre onde as funções existem (a base de prova local não as tem).
DO $mig$
DECLARE d text; d0 text; f text;
BEGIN
  FOREACH f IN ARRAY array['partner_my_weekly_closeout', 'admin_list_partner_settlements_for_week'] LOOP
    CONTINUE WHEN to_regproc('public.' || f) IS NULL;
    d := pg_get_functiondef(('public.' || f)::regproc); d0 := d;
    CONTINUE WHEN position('destaque_bora_total' in d) > 0;   -- já aplicado (idempotente)
    d := regexp_replace(d, '(\n\s*)''net_balance'',(\s*)s\.net_balance,',
                        '\1''destaque_bora_total'', COALESCE(s.destaque_bora_total, 0), -- 06/12/2026 nota-90 B18\1''net_balance'',\2s.net_balance,');
    IF d = d0 THEN RAISE EXCEPTION '%: texto nao encontrado', f; END IF;
    EXECUTE d;
  END LOOP;
END
$mig$;

-- Aplicada em produção a 2026-12-07; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Origem: supabase/migrations/PROPOSTA_20261206_nota90_b36_parte2_acerto.sql (igual ao de produção ignorando comentários e espaços).
-- PROPOSTA · nota-90 B36 · MOEDA DA GUARDA · parte 2 de 2 (as duas linhas no acerto semanal)
-- 06/12/2026 · Claude Code · missão nota-90-2026-12-05 · aplicar DEPOIS da parte 1.
--
-- ISTO MEXE EM PAGAMENTO/DINHEIRO (acerto semanal do parceiro). Autorização do Danilo:
-- 05/12/2026 10:02. NÃO APLICADA.
--
-- O que faz:
--   * partner_weekly_settlements: 2 colunas NOVAS (add column if not exists, padrão 0):
--       moeda_tokens_ganhos_total  (negativo: a loja paga ao Bora os tokens que o cliente ganhou)
--       moeda_tokens_usados_total  (positivo: o Bora devolve à loja o desconto pago com tokens)
--   * _moeda_totais_semana e _moeda_ligar_acerto (novas, só o servidor as chama).
--   * compute_partner_weekly_settlement: CREATE OR REPLACE com a MESMA assinatura. O corpo é o
--     de produção lido a 06/12/2026 (md5 do corpo c75aae3e25447d8577574cc9a964745f) com 4
--     acrescentos marcados "nota-90 B36": 2 variáveis, a soma das 2 linhas ao saldo, as 2
--     colunas no insert/update e a ligação das compras ao acerto. Nada sai, nada muda de sítio.
--   * GUARDA (primeira coisa da parte): se o corpo em produção já não for o de 06/12 (outra
--     sessão mexeu entretanto), a parte pára com erro ANTES de mexer em qualquer coisa. Aí refaz-se esta parte
--     a partir do corpo novo (o gerador está em docs/propostas/nota-90-2026-12-05/b36/).
--
-- Sem compras ao balcão (interruptor feature_moeda_guarda desligado), as 2 linhas valem 0 e o
-- acerto dá exatamente o mesmo de hoje (provado em rollback: correr_prova.sh).
-- Nada se apaga; sem REVOKE em coisa que já exista. Idempotente.
-- Desfazer: REVERTER_b36.sql (volta a pôr o corpo de 06/12, byte a byte).

-- GUARDA: só troca a função se o corpo for o de 06/12 (ou já for o desta parte, md5 b026ae6f65b24c2f6077df1032c97a58: 2.ª corrida).
do $guarda$
declare v_md5 text;
begin
  select md5(p.prosrc) into v_md5 from pg_proc p
   where p.oid = 'public.compute_partner_weekly_settlement(text,timestamptz,boolean)'::regprocedure;
  if v_md5 is distinct from 'c75aae3e25447d8577574cc9a964745f' and v_md5 is distinct from 'b026ae6f65b24c2f6077df1032c97a58' then
    raise exception 'B36 parte 2 PARADA: o acerto semanal do parceiro mudou desde 06/12 (md5 %). Refazer a parte 2 a partir do corpo de hoje; nada foi aplicado.', v_md5;
  end if;
end $guarda$;

alter table public.partner_weekly_settlements
  add column if not exists moeda_tokens_ganhos_total numeric not null default 0,
  add column if not exists moeda_tokens_usados_total numeric not null default 0;

-- As duas linhas de uma semana (compras registadas, pela hora da compra).
create or replace function public._moeda_totais_semana(p_partner_id text, p_week_start timestamptz, p_week_end timestamptz)
returns table(ganhos numeric, usados numeric)
language sql stable security definer set search_path to 'public' as $$
  select -round(coalesce(sum(m.custo_tokens_ganhos_eur), 0), 2),
          round(coalesce(sum(m.desconto_cents), 0) / 100.0, 2)
    from public.moeda_movimentos m
   where m.restaurant_id = p_partner_id
     and m.estado = 'registado'
     and m.criado_em >= p_week_start
     and m.criado_em <= p_week_end
$$;

create or replace function public._moeda_ligar_acerto(p_partner_id text, p_week_start timestamptz, p_week_end timestamptz, p_settlement_id uuid)
returns void language sql security definer set search_path to 'public' as $$
  update public.moeda_movimentos m set settlement_id = p_settlement_id
   where m.restaurant_id = p_partner_id
     and m.criado_em >= p_week_start
     and m.criado_em <= p_week_end
     and m.settlement_id is distinct from p_settlement_id
$$;

revoke all on function public._moeda_totais_semana(text, timestamptz, timestamptz) from public, anon, authenticated;
revoke all on function public._moeda_ligar_acerto(text, timestamptz, timestamptz, uuid) from public, anon, authenticated;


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
  v_cupoes_loja numeric := 0; -- 06/12/2026 B22: cupões pagos pela loja (negativo)
  v_destaque numeric := 0;  -- 06/12/2026 nota-90 B18: Destaque Bora que a loja paga (negativo)
  v_moeda_ganhos numeric := 0; -- 06/12/2026 nota-90 B36: tokens ganhos ao balcão, a loja paga (negativo)
  v_moeda_usados numeric := 0; -- 06/12/2026 nota-90 B36: tokens usados ao balcão, o Bora devolve à loja (positivo)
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
  -- 06/12/2026 B22: os cupões da loja descontados aos clientes saem da parte da loja (linha própria).
  SELECT COALESCE(SUM(cr.amount), 0) INTO v_cupoes_loja
    FROM public.cupoes_loja_razao cr
    JOIN public.orders o ON o.id = cr.order_id
   WHERE o.restaurant_id = p_partner_id
     AND o.status = 'delivered'
     AND o.delivered_at >= v_bounds.week_start
     AND o.delivered_at <= v_bounds.week_end;
  v_net := ROUND(v_share + v_deposit + v_embalagem + v_fidelidade + v_cupoes_loja - v_cash_partner - v_extra_receitas, 2);
  -- 06/12/2026 nota-90 B18: Destaque Bora (linha própria). 0 com destaque_cobrar_no_acerto desligado.
  v_destaque := public._destaque_total_semana(p_partner_id, v_bounds.week_start, v_bounds.week_end);
  v_net := ROUND(v_net + v_destaque, 2);
  -- 06/12/2026 nota-90 B36 Moeda da Guarda (duas linhas próprias). 0 sem compras ao balcão.
  SELECT t.ganhos, t.usados INTO v_moeda_ganhos, v_moeda_usados
    FROM public._moeda_totais_semana(p_partner_id, v_bounds.week_start, v_bounds.week_end) t;
  v_net := ROUND(v_net + v_moeda_ganhos + v_moeda_usados, 2);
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
      destaque_bora_total, pago_em_mao_na_recolha, comissao_extra, comissao_extra_receitas, embalagem_total, cartao_fidelidade_total, cupoes_loja_total,
      moeda_tokens_ganhos_total, moeda_tokens_usados_total
    ) VALUES (
      p_partner_id, v_bounds.week_start, v_bounds.week_end,
      v_total_orders, v_gross, v_commission, v_share,
      v_cash_partner, v_net, v_direction, 'pending', v_deposit,
      v_destaque, v_pago_recolha, v_extra, v_extra_receitas, v_embalagem, v_fidelidade, v_cupoes_loja,
      v_moeda_ganhos, v_moeda_usados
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
      cupoes_loja_total       = EXCLUDED.cupoes_loja_total,
      destaque_bora_total     = EXCLUDED.destaque_bora_total,
      moeda_tokens_ganhos_total = EXCLUDED.moeda_tokens_ganhos_total,
      moeda_tokens_usados_total = EXCLUDED.moeda_tokens_usados_total,
      direction               = EXCLUDED.direction
    WHERE public.partner_weekly_settlements.status NOT IN ('paid','received')
    RETURNING id INTO v_id;
    -- 06/12/2026 nota-90 B18: as tranches desta semana ficam ligadas a este acerto (rasto).
    IF v_id IS NOT NULL THEN
      PERFORM public._destaque_ligar_acerto(p_partner_id, v_bounds.week_start, v_bounds.week_end, v_id);
      -- 06/12/2026 nota-90 B36: as compras ao balcão desta semana ficam ligadas a este acerto.
      PERFORM public._moeda_ligar_acerto(p_partner_id, v_bounds.week_start, v_bounds.week_end, v_id);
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
    'cupoes_loja_total', v_cupoes_loja,
    'destaque_bora_total', v_destaque,
    'moeda_tokens_ganhos_total', v_moeda_ganhos,
    'moeda_tokens_usados_total', v_moeda_usados,
    'direction', v_direction,
    'settlement_id', v_id,
    'persisted', p_persist
  );
END;
$function$;

-- Fim da parte 2. Depois de aplicar: PROVA_EM_ROLLBACK_b36.sql (acaba em exceção com
-- "RESULT TUDO CERTO" e não deixa nada escrito).

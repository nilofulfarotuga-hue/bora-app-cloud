-- Cópia das funções tal como estavam em produção a 25/12/2026, antes da gorjeta
-- nos serviços (lidas por pg_get_functiondef). Base da prova gorjeta_servicos_prova.mjs.
CREATE OR REPLACE FUNCTION public.driver_settlement_week_bounds(p_anchor timestamp with time zone)
 RETURNS TABLE(week_start timestamp with time zone, week_end timestamp with time zone)
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
DECLARE
  v_lisbon TIMESTAMP;
  v_start_lisbon TIMESTAMP;
BEGIN
  -- Converter ancora para Lisbon local time
  v_lisbon := p_anchor AT TIME ZONE 'Europe/Lisbon';
  -- Segunda 00:00 da semana
  v_start_lisbon := date_trunc('week', v_lisbon);
  -- Voltar a TIMESTAMPTZ
  week_start := v_start_lisbon AT TIME ZONE 'Europe/Lisbon';
  week_end := week_start + interval '7 days' - interval '1 second';
  RETURN NEXT;
END;
$function$;

CREATE OR REPLACE FUNCTION public.admin_listar_gorjetas(p_desde timestamp with time zone DEFAULT (now() - '90 days'::interval), p_ate timestamp with time zone DEFAULT now())
 RETURNS TABLE(id uuid, criada_em timestamp with time zone, paga_em timestamp with time zone, alvo text, pedido text, corrida uuid, cliente_id uuid, cliente_nome text, prestador_id uuid, prestador_nome text, valor_cents integer, metodo text, momento text, estado text, stripe_pi text, taxa_stripe_cents integer, reembolsada_em timestamp with time zone, motivo_reembolso text, liquido_prestador_cents integer, cobrada_junto boolean, como_foi_paga text, quem_pagou_taxa text, taxa_descontada_prestador_cents integer, taxa_por_ler boolean)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF NOT public.is_admin() THEN RAISE EXCEPTION 'so_admin' USING ERRCODE = '42501'; END IF;
  RETURN QUERY
  SELECT t.id, t.created_at, t.paid_at, t.target, t.order_id, t.tvde_ride_id,
         t.client_user_id, COALESCE(uc.name, uc.email, ''),
         t.provider_user_id, COALESCE(d.name, up.name, up.email, ''),
         t.amount_cents, t.method, t.moment, t.status,
         t.stripe_payment_intent_id, t.stripe_fee_cents, t.refunded_at, t.refund_reason,
         t.liquido_prestador_cents,
         COALESCE(t.cobrada_junto, false),
         c.como,
         CASE c.como WHEN 'depois' THEN 'prestador' WHEN 'a_parte_no_carrinho' THEN 'bora' ELSE 'nenhuma' END,
         (t.amount_cents - t.liquido_prestador_cents),
         (c.como IN ('depois', 'a_parte_no_carrinho') AND t.stripe_fee_cents IS NULL)
    FROM public.tips t
    CROSS JOIN LATERAL (
      SELECT CASE
               WHEN t.method = 'cash' THEN 'dinheiro'
               WHEN COALESCE(t.cobrada_junto, false) THEN 'junto_da_compra'
               WHEN t.moment = 'checkout' THEN 'a_parte_no_carrinho'
               ELSE 'depois'
             END AS como
    ) c
    LEFT JOIN public.users uc ON uc.id = t.client_user_id
    LEFT JOIN public.users up ON up.id = t.provider_user_id
    LEFT JOIN public.drivers d ON d.user_id = t.provider_user_id
   WHERE t.created_at BETWEEN p_desde AND p_ate
   ORDER BY t.created_at DESC;
END $function$;

CREATE OR REPLACE FUNCTION public.casa_calcular_acerto(p_prof_id uuid, p_week_start timestamp with time zone, p_persist boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE c casa_profissionais; v record; v_net int; v_prem int; v_dir text; v_fim timestamptz := p_week_start + interval '7 days';
BEGIN
  SELECT * INTO c FROM casa_profissionais WHERE id = p_prof_id;
  IF c.id IS NULL THEN RETURN NULL; END IF;
  IF COALESCE(public.is_demo_email(c.email), false) OR COALESCE(public.is_demo_user(c.user_id), false) THEN
    RETURN jsonb_build_object('ignorado', 'demo');
  END IF;
  SELECT count(*)::int AS n, COALESCE(sum(total_cents), 0)::int AS bruto, COALESCE(sum(comissao_cents), 0)::int AS com,
         COALESCE(sum(total_cents) FILTER (WHERE payment_method = 'cash'), 0)::int AS mao,
         COALESCE(sum(ganho_cents) FILTER (WHERE payment_method <> 'cash'), 0)::int AS app_ganho,
         COALESCE(sum(comissao_cents) FILTER (WHERE payment_method = 'cash'), 0)::int AS com_mao
    INTO v FROM casa_pedidos
   WHERE profissional_id = p_prof_id AND estado = 'confirmado' AND NOT is_test_order
     AND NOT reembolso_pendente  -- 31/10: com reembolso por decidir, o Danilo decide antes de pagar
     AND confirmed_at >= p_week_start AND confirmed_at < v_fim;
  SELECT COALESCE(sum(valor_cents), 0)::int INTO v_prem FROM embaixador_premios
   WHERE embaixador_user_id = c.user_id AND ganho_em >= p_week_start AND ganho_em < v_fim;
  v_net := v.app_ganho - v.com_mao + v_prem;
  v_dir := CASE WHEN v_net > 0 THEN 'bora_to_handyman' WHEN v_net < 0 THEN 'handyman_to_bora' ELSE 'zero' END;
  IF p_persist AND (v.n > 0 OR v_prem > 0) THEN
    INSERT INTO casa_acertos_semanais (profissional_id, user_id, week_start_at, week_end_at, total_jobs,
           total_bruto_cents, total_comissao_cents, recebido_em_mao_cents, net_payout_cents, direction, premios_cents)
    VALUES (c.id, c.user_id, p_week_start, v_fim, v.n, v.bruto, v.com, v.mao, abs(v_net), v_dir, v_prem)
    ON CONFLICT (profissional_id, week_start_at) DO UPDATE SET
      total_jobs = EXCLUDED.total_jobs, total_bruto_cents = EXCLUDED.total_bruto_cents,
      total_comissao_cents = EXCLUDED.total_comissao_cents, recebido_em_mao_cents = EXCLUDED.recebido_em_mao_cents,
      net_payout_cents = EXCLUDED.net_payout_cents, direction = EXCLUDED.direction, premios_cents = EXCLUDED.premios_cents
    WHERE casa_acertos_semanais.status = 'pending';
  END IF;
  RETURN jsonb_build_object('profissional_id', c.id, 'trabalhos', v.n, 'bruto_cents', v.bruto, 'comissao_cents', v.com,
                            'recebido_em_mao_cents', v.mao, 'premios_cents', v_prem, 'net_payout_cents', abs(v_net), 'direction', v_dir);
END $function$;

CREATE OR REPLACE FUNCTION public.casa_calcular_acertos_todos(p_week_start timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_ini timestamptz := COALESCE(p_week_start, public._casa_inicio_semana(now()) - interval '7 days'); r record; n int := 0;
BEGIN
  -- Sem o "autorizo" dos valores não há percentagem válida para acertar.
  IF NOT public._casa_valores_validos() THEN RETURN jsonb_build_object('ignorado', 'valores_por_autorizar'); END IF;
  FOR r IN SELECT DISTINCT profissional_id FROM casa_pedidos
            WHERE estado = 'confirmado' AND NOT is_test_order AND NOT reembolso_pendente
              AND confirmed_at >= v_ini AND confirmed_at < v_ini + interval '7 days'
            UNION SELECT c.id FROM casa_profissionais c JOIN embaixador_premios m ON m.embaixador_user_id = c.user_id
            WHERE m.ganho_em >= v_ini AND m.ganho_em < v_ini + interval '7 days'
  LOOP
    PERFORM public.casa_calcular_acerto(r.profissional_id, v_ini, true);
    n := n + 1;
  END LOOP;
  RETURN jsonb_build_object('semana', v_ini, 'calculados', n);
END $function$;

CREATE OR REPLACE FUNCTION public.compute_all_cleaner_weekly_settlements()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_count  INT := 0;
  v_anchor TIMESTAMPTZ := now() - interval '1 day';
  v_row    RECORD;
BEGIN
  FOR v_row IN
    SELECT DISTINCT cb.cleaner_id AS id
    FROM public.cleaning_bookings cb,
         public.driver_settlement_week_bounds(v_anchor) b
    WHERE cb.status = 'completed'
      AND COALESCE(cb.is_test_order, false) = false
      AND cb.cleaner_id IS NOT NULL
      AND COALESCE(cb.completed_at, cb.scheduled_at) >= b.week_start
      AND COALESCE(cb.completed_at, cb.scheduled_at) <= b.week_end
  LOOP
    PERFORM public.compute_cleaner_weekly_settlement(v_row.id, v_anchor, true);
    v_count := v_count + 1;
  END LOOP;
  RETURN v_count;
END;
$function$;

CREATE OR REPLACE FUNCTION public.compute_washer_weekly_settlement(
  p_washer_id uuid,
  p_week_start timestamp with time zone DEFAULT NULL,
  p_persist boolean DEFAULT true
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_bounds        RECORD;
  v_anchor        TIMESTAMPTZ := COALESCE(p_week_start, now());
  v_total_jobs    INT := 0;
  v_total_earn    INT := 0;
  v_total_fee     INT := 0;
  v_earn_a_pagar  INT := 0;
  v_fee_em_divida INT := 0;
  v_net           INT := 0;
  v_id            UUID;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT public.is_admin() THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_bounds
  FROM public.driver_settlement_week_bounds(v_anchor);

  SELECT
    COUNT(*),
    COALESCE(SUM(washer_earnings_cents), 0),
    COALESCE(SUM(bora_fee_cents), 0),
    COALESCE(SUM(washer_earnings_cents)
             FILTER (WHERE payment_method IS DISTINCT FROM 'cash'), 0),
    COALESCE(SUM(bora_fee_cents)
             FILTER (WHERE payment_method = 'cash'), 0)
  INTO v_total_jobs, v_total_earn, v_total_fee, v_earn_a_pagar, v_fee_em_divida
  FROM public.carwash_bookings
  WHERE washer_id = p_washer_id
    AND status = 'completed'
    AND COALESCE(completed_at, scheduled_at) >= v_bounds.week_start
    AND COALESCE(completed_at, scheduled_at) <= v_bounds.week_end;

  v_net := v_earn_a_pagar - v_fee_em_divida;

  IF p_persist THEN
    INSERT INTO public.washer_weekly_settlements (
      washer_id, week_start_at, week_end_at,
      total_jobs, total_earnings_cents, total_bora_fee_cents,
      net_payout_cents, direction, status
    ) VALUES (
      p_washer_id, v_bounds.week_start, v_bounds.week_end,
      v_total_jobs, v_total_earn, v_total_fee,
      v_net,
      CASE WHEN v_net < 0 THEN 'washer_to_bora' ELSE 'bora_to_washer' END,
      'pending'
    )
    ON CONFLICT (washer_id, week_start_at) DO UPDATE SET
      week_end_at          = EXCLUDED.week_end_at,
      total_jobs           = EXCLUDED.total_jobs,
      total_earnings_cents = EXCLUDED.total_earnings_cents,
      total_bora_fee_cents = EXCLUDED.total_bora_fee_cents,
      net_payout_cents     = EXCLUDED.net_payout_cents,
      direction            = EXCLUDED.direction
    RETURNING id INTO v_id;
  END IF;

  RETURN jsonb_build_object(
    'washer_id',             p_washer_id,
    'week_start',            v_bounds.week_start,
    'week_end',              v_bounds.week_end,
    'total_jobs',            v_total_jobs,
    'total_earnings_cents',  v_total_earn,
    'total_bora_fee_cents',  v_total_fee,
    'earnings_a_pagar_cents', v_earn_a_pagar,
    'fee_em_divida_cents',   v_fee_em_divida,
    'net_payout_cents',      v_net,
    'settlement_id',         v_id,
    'persisted',             p_persist
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.compute_cleaner_weekly_settlement(p_cleaner_id uuid, p_week_start timestamp with time zone DEFAULT NULL::timestamp with time zone, p_persist boolean DEFAULT true)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_bounds        RECORD;
  v_anchor        TIMESTAMPTZ := COALESCE(p_week_start, now());
  v_total_jobs    INT := 0;
  v_total_earn    INT := 0;
  v_total_fee     INT := 0;
  v_earn_a_pagar  INT := 0;   -- ganho dos trabalhos que a Bora ainda deve
  v_fee_em_divida INT := 0;   -- taxa da Bora que ficou na mao do prestador
  v_comp          INT := 0;   -- 24/11/2026: deslocacoes pagas quando o cliente cancelou com ela a caminho
  v_te_earn       INT := 0;   -- 03/12/2026: tempo extra (parte dela, por vaga)
  v_te_fee        INT := 0;   -- 03/12/2026: tempo extra (parte da Bora, contada uma vez na vaga 1)
  v_te_a_pagar    INT := 0;   -- tempo extra pago com cartao/MB Way: a Bora deve-lhe
  v_te_divida     INT := 0;   -- tempo extra pago em dinheiro: ela deve a parte da Bora
  v_net           INT := 0;
  v_id            UUID;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT public.is_admin() THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_bounds
  FROM public.driver_settlement_week_bounds(v_anchor);

  SELECT
    COUNT(*),
    COALESCE(SUM(cleaner_earnings_cents), 0),
    COALESCE(SUM(bora_fee_cents), 0),
    COALESCE(SUM(cleaner_earnings_cents)
             FILTER (WHERE payment_method IS DISTINCT FROM 'cash'), 0),
    COALESCE(SUM(bora_fee_cents)
             FILTER (WHERE payment_method = 'cash'), 0)
  INTO v_total_jobs, v_total_earn, v_total_fee, v_earn_a_pagar, v_fee_em_divida
  FROM public.cleaning_bookings
  WHERE cleaner_id = p_cleaner_id
    AND status = 'completed'
    AND COALESCE(is_test_order, false) = false
    AND COALESCE(completed_at, scheduled_at) >= v_bounds.week_start
    AND COALESCE(completed_at, scheduled_at) <= v_bounds.week_end;

  SELECT COALESCE(SUM(cleaner_compensation_cents), 0) INTO v_comp
  FROM public.cleaning_bookings
  WHERE cleaner_id = p_cleaner_id
    AND status = 'cancelled_client'
    AND cleaner_compensation_cents > 0
    AND COALESCE(is_test_order, false) = false
    AND cancelled_at >= v_bounds.week_start
    AND cancelled_at <= v_bounds.week_end;

  -- 03/12/2026: tempo extra aplicado, das limpezas concluidas desta profissional nesta semana (uma linha por vaga dela)
  SELECT
    COALESCE(SUM(x.ganho), 0),
    COALESCE(SUM(x.fee), 0),
    COALESCE(SUM(x.ganho) FILTER (WHERE x.metodo <> 'cash'), 0),
    COALESCE(SUM(x.cents - x.ganho) FILTER (WHERE x.metodo = 'cash'), 0)
  INTO v_te_earn, v_te_fee, v_te_a_pagar, v_te_divida
  FROM (
    SELECT t.metodo, t.cents,
           CASE WHEN t.estado = 'pago'
                  OR (t.estado IN ('a_devolver','devolvido') AND COALESCE(t.devolucao_pagar_pro, true))
                THEN t.pro_cents ELSE 0 END AS ganho,
           CASE WHEN b.id = t.booking_id AND t.estado = 'pago'
                THEN GREATEST(t.cents - t.pro_cents * GREATEST(jsonb_array_length(t.vagas), 1), 0) ELSE 0 END AS fee
      FROM public.cleaning_tempo_extra t
      CROSS JOIN LATERAL jsonb_array_elements(t.vagas) v
      JOIN public.cleaning_bookings b ON b.id = (v ->> 'booking_id')::uuid
     WHERE b.cleaner_id = p_cleaner_id
       AND t.aplicado_em IS NOT NULL
       AND t.estado IN ('pago','a_devolver','devolvido')
       AND b.status = 'completed'
       AND COALESCE(b.is_test_order, false) = false
       AND COALESCE(b.completed_at, b.scheduled_at) >= v_bounds.week_start
       AND COALESCE(b.completed_at, b.scheduled_at) <= v_bounds.week_end
  ) x;

  v_total_earn    := v_total_earn + v_comp + v_te_earn;
  v_total_fee     := v_total_fee + v_te_fee;
  v_earn_a_pagar  := v_earn_a_pagar + v_comp + v_te_a_pagar;
  v_fee_em_divida := v_fee_em_divida + v_te_divida;

  -- Era `v_net := v_total_earn`. Pagava as limpezas de dinheiro outra vez.
  v_net := v_earn_a_pagar - v_fee_em_divida;

  IF p_persist THEN
    INSERT INTO public.cleaner_weekly_settlements (
      cleaner_id, week_start_at, week_end_at,
      total_jobs, total_earnings_cents, total_bora_fee_cents,
      net_payout_cents, direction, status
    ) VALUES (
      p_cleaner_id, v_bounds.week_start, v_bounds.week_end,
      v_total_jobs, v_total_earn, v_total_fee,
      v_net,
      CASE WHEN v_net < 0 THEN 'cleaner_to_bora' ELSE 'bora_to_cleaner' END,
      'pending'
    )
    ON CONFLICT (cleaner_id, week_start_at) DO UPDATE SET
      week_end_at          = EXCLUDED.week_end_at,
      total_jobs           = EXCLUDED.total_jobs,
      total_earnings_cents = EXCLUDED.total_earnings_cents,
      total_bora_fee_cents = EXCLUDED.total_bora_fee_cents,
      net_payout_cents     = EXCLUDED.net_payout_cents,
      direction            = EXCLUDED.direction
    RETURNING id INTO v_id;
  END IF;

  RETURN jsonb_build_object(
    'cleaner_id',            p_cleaner_id,
    'week_start',            v_bounds.week_start,
    'week_end',              v_bounds.week_end,
    'total_jobs',            v_total_jobs,
    'total_earnings_cents',  v_total_earn,
    'total_bora_fee_cents',  v_total_fee,
    'earnings_a_pagar_cents', v_earn_a_pagar,
    'fee_em_divida_cents',   v_fee_em_divida,
    'compensacoes_deslocacao_cents', v_comp,
    'tempo_extra_pro_cents', v_te_earn,
    'net_payout_cents',      v_net,
    'settlement_id',         v_id,
    'persisted',             p_persist
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.compute_all_washer_weekly_settlements()
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_count  INT := 0;
  v_anchor TIMESTAMPTZ := now() - interval '1 day';
  v_row    RECORD;
BEGIN
  FOR v_row IN
    SELECT DISTINCT cb.washer_id AS id
    FROM public.carwash_bookings cb,
         public.driver_settlement_week_bounds(v_anchor) b
    WHERE cb.status = 'completed'
      AND cb.washer_id IS NOT NULL
      AND COALESCE(cb.completed_at, cb.scheduled_at) >= b.week_start
      AND COALESCE(cb.completed_at, cb.scheduled_at) <= b.week_end
  LOOP
    PERFORM public.compute_washer_weekly_settlement(v_row.id, v_anchor, true);
    v_count := v_count + 1;
  END LOOP;
  RETURN v_count;
END;
$function$;

CREATE OR REPLACE FUNCTION public.gorjetas_online_do_prestador(p_user_id uuid, p_ini timestamp with time zone, p_fim timestamp with time zone)
 RETURNS numeric
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  -- 30/10/2026: soma o que o prestador recebe (gorjeta paga depois já sem a taxa da Stripe).
  -- 01/11/2026: gorjeta de pedido conta na semana em que fica ganha (a mais tarde entre o pagamento e a
  -- entrega) e só com o pedido entregue; gorjeta TVDE conta no pagamento, como antes.
  SELECT COALESCE(SUM(t.liquido_prestador_cents), 0) / 100.0
    FROM public.tips t
    LEFT JOIN public.orders o ON o.id = t.order_id
   WHERE t.provider_user_id = p_user_id
     AND t.status = 'succeeded'
     AND t.method IN ('card', 'mbway')
     AND (t.target <> 'order' OR o.status = 'delivered')
     AND CASE WHEN t.target = 'order' THEN GREATEST(t.paid_at, o.delivered_at) ELSE t.paid_at END >= p_ini
     AND CASE WHEN t.target = 'order' THEN GREATEST(t.paid_at, o.delivered_at) ELSE t.paid_at END <= p_fim;
$function$;

CREATE OR REPLACE FUNCTION public.casa_meus_ganhos()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE c casa_profissionais := public._casa_prof_atual(); v_ini timestamptz := public._casa_inicio_semana(now()); s record; v_prem int;
BEGIN
  SELECT count(*)::int AS n, COALESCE(sum(total_cents), 0)::int AS bruto, COALESCE(sum(comissao_cents), 0)::int AS com,
         COALESCE(sum(ganho_cents), 0)::int AS ganho,
         COALESCE(sum(total_cents) FILTER (WHERE payment_method = 'cash'), 0)::int AS mao,
         (COALESCE(sum(ganho_cents) FILTER (WHERE payment_method <> 'cash'), 0)
          - COALESCE(sum(comissao_cents) FILTER (WHERE payment_method = 'cash'), 0))::int AS a_receber
    INTO s FROM casa_pedidos
   WHERE profissional_id = c.id AND estado = 'confirmado' AND NOT reembolso_pendente AND confirmed_at >= v_ini;
  SELECT COALESCE(sum(valor_cents), 0)::int INTO v_prem FROM embaixador_premios
   WHERE embaixador_user_id = c.user_id AND ganho_em >= v_ini;
  RETURN jsonb_build_object(
    'semana', jsonb_build_object('inicio', v_ini, 'fim', v_ini + interval '7 days', 'trabalhos', s.n,
                                 'bruto_cents', s.bruto, 'comissao_cents', s.com, 'ganho_cents', s.ganho + v_prem, 'premios_cents', v_prem,
                                 'recebido_em_mao_cents', s.mao, 'a_receber_cents', s.a_receber + v_prem),
    'acertos', COALESCE((SELECT jsonb_agg(jsonb_build_object('id', a.id, 'week_start_at', a.week_start_at,
                 'week_end_at', a.week_end_at, 'total_jobs', a.total_jobs, 'net_payout_cents', a.net_payout_cents,
                 'direction', a.direction, 'status', a.status, 'paid_at', a.paid_at) ORDER BY a.week_start_at DESC)
                 FROM casa_acertos_semanais a WHERE a.profissional_id = c.id), '[]'::jsonb),
    'trabalhos', COALESCE((SELECT jsonb_agg(jsonb_build_object('id', b.id,
                 'servico_nome', (SELECT nome FROM casa_servicos WHERE id = b.servico_id), 'confirmed_at', b.confirmed_at,
                 'total_cents', b.total_cents, 'comissao_cents', b.comissao_cents, 'ganho_cents', b.ganho_cents,
                 'payment_method', b.payment_method) ORDER BY b.confirmed_at DESC)
                 FROM (SELECT * FROM casa_pedidos WHERE profissional_id = c.id AND estado = 'confirmado'
                        ORDER BY confirmed_at DESC LIMIT 50) b), '[]'::jsonb));
END $function$;

CREATE OR REPLACE FUNCTION public.admin_carwash_recalc_settlement(p_washer_id uuid, p_week_start date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_start timestamptz := (p_week_start::timestamp AT TIME ZONE 'Europe/Lisbon');
  v_end   timestamptz := ((p_week_start + 7)::timestamp AT TIME ZONE 'Europe/Lisbon');
  v_jobs int; v_earn int; v_fee int; v_id uuid;
BEGIN
  PERFORM public._carwash_require_admin();

  SELECT count(*), COALESCE(sum(washer_earnings_cents),0), COALESCE(sum(bora_fee_cents),0)
  INTO v_jobs, v_earn, v_fee
  FROM carwash_bookings
  WHERE washer_id = p_washer_id AND status = 'completed'
    AND completed_at >= v_start AND completed_at < v_end
    AND NOT is_test_order;

  INSERT INTO washer_weekly_settlements (washer_id, week_start_at, week_end_at,
    total_jobs, total_earnings_cents, total_bora_fee_cents, net_payout_cents, status)
  VALUES (p_washer_id, v_start, v_end, v_jobs, v_earn, v_fee, v_earn, 'pending')
  ON CONFLICT (washer_id, week_start_at) DO UPDATE
    SET total_jobs = EXCLUDED.total_jobs,
        total_earnings_cents = EXCLUDED.total_earnings_cents,
        total_bora_fee_cents = EXCLUDED.total_bora_fee_cents,
        net_payout_cents = EXCLUDED.net_payout_cents
  RETURNING id INTO v_id;

  PERFORM public._carwash_audit('carwash_settlement_recalc', v_id,
    jsonb_build_object('washer', p_washer_id, 'semana', p_week_start, 'jobs', v_jobs));

  RETURN (SELECT to_jsonb(s) FROM washer_weekly_settlements s WHERE s.id = v_id);
END $function$;

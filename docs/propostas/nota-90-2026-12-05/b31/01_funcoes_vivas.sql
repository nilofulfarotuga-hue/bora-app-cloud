-- B31 · cópias VERBATIM da produção (pg_get_functiondef, lidas por SELECT a 06/12/2026).
-- A prova confere o md5 do prosrc de cada uma com o md5 da produção (ver correr_prova.sh).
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

-- compute_driver_settlement: corpo VIVO lido por SELECT a 07/12/2026 depois do B30 (levantar já);
-- md5(prosrc)=7635b4fee6ecaad2a1941a103000b73f, md5(pg_get_functiondef)=6255d1cc1d49e9498bb3ed10efafca23.
CREATE OR REPLACE FUNCTION public.compute_driver_settlement(p_driver_id uuid, p_week_start timestamp with time zone DEFAULT NULL::timestamp with time zone, p_persist boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_caller UUID := auth.uid();
  v_bounds RECORD;
  v_total_deliveries INT := 0;
  v_total_earnings NUMERIC := 0;
  v_total_cash_received NUMERIC := 0;
  v_total_card_orders NUMERIC := 0;
  v_cash_adjustments_due NUMERIC := 0;
  v_total_reimbursements NUMERIC := 0;
  v_tokens_converted_value NUMERIC := 0;
  v_tvde_rides INT := 0;
  v_tvde_earnings NUMERIC := 0;
  v_tvde_cash NUMERIC := 0;
  v_tvde_online NUMERIC := 0;
  v_tvde_sem_tarifa INT := 0;
  v_cancel_comp NUMERIC := 0;
  v_pago_loja NUMERIC := 0; -- 10/11/2026 pagar-na-loja
  v_levantado NUMERIC := 0; -- nota-90 B30 (06/12/2026): "Levantar já" desta semana
  v_net_balance NUMERIC := 0;
  v_direction TEXT;
  v_settlement_id UUID;
BEGIN
  IF v_caller IS NOT NULL AND v_caller <> p_driver_id THEN
    IF NOT EXISTS (SELECT 1 FROM auth.users
                    WHERE id = v_caller
                      AND raw_app_meta_data->>'role' = 'admin') THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
  END IF;

  SELECT * INTO v_bounds FROM public.driver_settlement_week_bounds(
    COALESCE(p_week_start, now())
  );

  SELECT
    COUNT(*),
    COALESCE(SUM(driver_earnings), 0),
    COALESCE(SUM(CASE WHEN payment_method='cash' THEN public.order_cash_in_hand(id) /* 30/11 dinheiro na porta */ ELSE 0 END), 0),
    COALESCE(SUM(CASE WHEN payment_method IN ('card','mbway') THEN COALESCE(final_total, price, 0) ELSE 0 END), 0),
    COALESCE(SUM(CASE WHEN payment_method='cash'
                  THEN public.order_driver_reimbursement(id) ELSE 0 END), 0),
    COALESCE(SUM(CASE WHEN payment_method='cash'
                  THEN GREATEST(public.order_cash_in_hand(id)
                                - COALESCE(driver_earnings, 0)
                                - public.order_driver_reimbursement(id), 0)
                  ELSE 0 END), 0)
  INTO v_total_deliveries, v_total_earnings, v_total_cash_received,
       v_total_card_orders, v_total_reimbursements, v_cash_adjustments_due
  FROM public.orders
  WHERE assigned_driver_id = p_driver_id::text
    AND status = 'delivered'
    AND delivered_at >= v_bounds.week_start
    AND delivered_at <= v_bounds.week_end
    AND NOT COALESCE(is_test_order, false); -- 04/12/2026: pedidos de teste fora do acerto (ordem do Danilo)

  SELECT COALESCE(SUM(public.order_driver_reimbursement(id)), 0)
    INTO v_pago_loja
    FROM public.orders
   WHERE assigned_driver_id = p_driver_id::text
     AND status = 'delivered'
     AND delivered_at >= v_bounds.week_start
     AND delivered_at <= v_bounds.week_end
     AND payment_method = 'cash'
     AND COALESCE(is_partner_store, false)
     AND COALESCE(is_purchase_finalized, false)
     AND takeaway_picked_up_at IS NULL
     AND NOT public.pedido_parceiro_chamou(is_partner_store, order_type, user_id)
     AND NOT COALESCE(is_test_order, false); -- 04/12/2026: pedidos de teste fora do acerto

  SELECT
    COUNT(*),
    COALESCE(SUM(COALESCE(driver_earn_cents, 0)), 0) / 100.0,
    COALESCE(SUM(COALESCE(cash_in_hand_cents, 0)), 0) / 100.0,
    COALESCE(SUM(CASE WHEN payment_method IN ('card','mbway')
                  THEN COALESCE(final_fare_cents, est_fare_cents, 0) ELSE 0 END), 0) / 100.0,
    COUNT(*) FILTER (WHERE cash_in_hand_cents IS NULL)
  INTO v_tvde_rides, v_tvde_earnings, v_tvde_cash, v_tvde_online, v_tvde_sem_tarifa
  FROM public.tvde_rides
  WHERE driver_id = p_driver_id
    AND status = 'finalizada'
    AND created_at >= v_bounds.week_start
    AND created_at <= v_bounds.week_end;

  SELECT COALESCE(SUM(c.driver_cents), 0) / 100.0
    INTO v_cancel_comp
    FROM public.tvde_cancel_compensations c
   WHERE c.driver_id = p_driver_id
     AND c.created_at >= v_bounds.week_start
     AND c.created_at <= v_bounds.week_end;
  v_tvde_earnings := v_tvde_earnings + v_cancel_comp;

  v_total_earnings      := v_total_earnings + v_tvde_earnings
    + public.gorjetas_online_do_prestador(p_driver_id, v_bounds.week_start, v_bounds.week_end);
  v_total_cash_received := v_total_cash_received + v_tvde_cash;
  v_total_card_orders   := v_total_card_orders + v_tvde_online;

  SELECT COALESCE(SUM(amount), 0) INTO v_tokens_converted_value
  FROM public.driver_transactions
  WHERE driver_id = p_driver_id
    AND type = 'token_conversion'
    AND status = 'completed'
    AND created_at >= v_bounds.week_start
    AND created_at <= v_bounds.week_end;

  -- nota-90 B30 (06/12/2026): o que o estafeta já levantou esta semana por "Levantar já"
  -- (não recusado) sai do acerto. Sem levantamentos é 0 e o acerto fica igual ao de antes.
  SELECT COALESCE(SUM(l.valor_cents), 0) / 100.0
    INTO v_levantado
    FROM public.levantamentos_ja l
   WHERE l.driver_id = p_driver_id
     AND l.semana_inicio = v_bounds.week_start
     AND l.estado <> 'recusado';

  v_net_balance := ROUND(v_total_earnings - v_total_cash_received
                       + v_total_reimbursements
                       + v_tokens_converted_value
                       - v_levantado, 2);
  v_direction := CASE
    WHEN v_net_balance > 0 THEN 'bora_pays_driver'
    WHEN v_net_balance < 0 THEN 'driver_pays_bora'
    ELSE 'zero'
  END;

  IF p_persist THEN
    INSERT INTO public.driver_weekly_settlements (
      driver_id, week_start_at, week_end_at,
      total_deliveries, total_earnings, total_cash_received,
      total_card_orders, cash_adjustments_due, total_reimbursements,
      tokens_converted_value,
      tvde_rides_count, tvde_earnings, tvde_cash_received,
      net_balance, direction, status, pago_loja_na_recolha, levantado_ja
    ) VALUES (
      p_driver_id, v_bounds.week_start, v_bounds.week_end,
      v_total_deliveries, v_total_earnings, v_total_cash_received,
      v_total_card_orders, v_cash_adjustments_due, v_total_reimbursements,
      v_tokens_converted_value,
      v_tvde_rides, v_tvde_earnings, v_tvde_cash,
      v_net_balance, v_direction, 'pending', v_pago_loja, v_levantado
    )
    ON CONFLICT (driver_id, week_start_at) DO UPDATE SET
      total_deliveries       = EXCLUDED.total_deliveries,
      total_earnings         = EXCLUDED.total_earnings,
      total_cash_received    = EXCLUDED.total_cash_received,
      total_card_orders      = EXCLUDED.total_card_orders,
      cash_adjustments_due   = EXCLUDED.cash_adjustments_due,
      total_reimbursements   = EXCLUDED.total_reimbursements,
      tokens_converted_value = EXCLUDED.tokens_converted_value,
      tvde_rides_count       = EXCLUDED.tvde_rides_count,
      tvde_earnings          = EXCLUDED.tvde_earnings,
      tvde_cash_received     = EXCLUDED.tvde_cash_received,
      net_balance            = EXCLUDED.net_balance,
      direction              = EXCLUDED.direction,
      pago_loja_na_recolha   = EXCLUDED.pago_loja_na_recolha,
      levantado_ja           = EXCLUDED.levantado_ja
    WHERE public.driver_weekly_settlements.status NOT IN ('paid','received')
    RETURNING id INTO v_settlement_id;
  END IF;

  RETURN jsonb_build_object(
    'driver_id', p_driver_id,
    'week_start', v_bounds.week_start,
    'week_end', v_bounds.week_end,
    'total_deliveries', v_total_deliveries,
    'total_earnings', v_total_earnings,
    'total_cash_received', v_total_cash_received,
    'total_card_orders', v_total_card_orders,
    'cash_adjustments_due', v_cash_adjustments_due,
    'total_reimbursements', v_total_reimbursements,
    'pago_loja_na_recolha', v_pago_loja,
    'tokens_converted_value', v_tokens_converted_value,
    'tvde_rides_count', v_tvde_rides,
    'tvde_earnings', v_tvde_earnings,
    'tvde_cash_received', v_tvde_cash,
    'tvde_sem_dinheiro_em_mao_gravado', v_tvde_sem_tarifa,
    'tvde_cancel_comp', v_cancel_comp,
    'levantado_ja', v_levantado,
    'net_balance', v_net_balance,
    'direction', v_direction,
    'settlement_id', v_settlement_id,
    'persisted', p_persist
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.driver_settlement_parcelas(p_total_deliveries integer, p_total_earnings numeric, p_tvde_rides_count integer, p_tvde_earnings numeric, p_total_reimbursements numeric, p_tokens_converted_value numeric, p_total_cash_received numeric)
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT
         -- As parcelas, pela ordem por que se leem: o que ganhou, o que
         -- adiantou e lhe volta, e por fim o que tem em mao e devolve.
         (CASE WHEN COALESCE(p_total_deliveries,0) <> 0
                 OR round((COALESCE(p_total_earnings,0) - COALESCE(p_tvde_earnings,0)) * 100)::int <> 0
               THEN jsonb_build_array(jsonb_build_object(
                      'label','Entregas',
                      'qty', COALESCE(p_total_deliveries,0),
                      'value_cents', round((COALESCE(p_total_earnings,0) - COALESCE(p_tvde_earnings,0)) * 100)::int))
               ELSE '[]'::jsonb END)
      || (CASE WHEN COALESCE(p_tvde_rides_count,0) <> 0
                 OR round(COALESCE(p_tvde_earnings,0) * 100)::int <> 0
               THEN jsonb_build_array(jsonb_build_object(
                      'label','Corridas',
                      'qty', COALESCE(p_tvde_rides_count,0),
                      'value_cents', round(COALESCE(p_tvde_earnings,0) * 100)::int))
               ELSE '[]'::jsonb END)
      || (CASE WHEN round(COALESCE(p_total_reimbursements,0) * 100)::int <> 0
               THEN jsonb_build_array(jsonb_build_object(
                      'label','Compras que adiantou do bolso',
                      'value_cents', round(COALESCE(p_total_reimbursements,0) * 100)::int))
               ELSE '[]'::jsonb END)
      || (CASE WHEN round(COALESCE(p_tokens_converted_value,0) * 100)::int <> 0
               THEN jsonb_build_array(jsonb_build_object(
                      'label','Tokens convertidos',
                      'value_cents', round(COALESCE(p_tokens_converted_value,0) * 100)::int))
               ELSE '[]'::jsonb END)
      || (CASE WHEN round(COALESCE(p_total_cash_received,0) * 100)::int <> 0
               THEN jsonb_build_array(jsonb_build_object(
                      'label','Dinheiro que recebeu em mão (devolve à Bora)',
                      'value_cents', -round(COALESCE(p_total_cash_received,0) * 100)::int))
               ELSE '[]'::jsonb END)
$function$;

CREATE OR REPLACE FUNCTION public.driver_settlement_parcelas(p_total_deliveries integer, p_total_earnings numeric, p_tvde_rides_count integer, p_tvde_earnings numeric, p_total_reimbursements numeric, p_tokens_converted_value numeric, p_total_cash_received numeric, p_pago_loja numeric)
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- 10/11/2026 pagar-na-loja: separa o que o estafeta pagou a loja parceira na recolha (pedido de app a
  -- dinheiro) das compras que adiantou do bolso. As outras parcelas sao as mesmas da versao de 7 argumentos.
  WITH base AS (
    SELECT public.driver_settlement_parcelas(p_total_deliveries, p_total_earnings, p_tvde_rides_count, p_tvde_earnings,
             COALESCE(p_total_reimbursements, 0) - COALESCE(p_pago_loja, 0), p_tokens_converted_value, p_total_cash_received) AS a
  )
  SELECT CASE WHEN round(COALESCE(p_pago_loja, 0) * 100)::int = 0 THEN a
    ELSE (SELECT COALESCE(jsonb_agg(x.e ORDER BY x.o), '[]'::jsonb) FROM (
            SELECT t.e, t.o FROM jsonb_array_elements(a) WITH ORDINALITY t(e, o) WHERE t.e->>'label' NOT LIKE 'Dinheiro que recebeu%'
            UNION ALL
            SELECT jsonb_build_object('label', 'Pagou à loja na recolha (preço de balcão)',
                                      'value_cents', round(COALESCE(p_pago_loja, 0) * 100)::int), 1000
            UNION ALL
            SELECT t.e, 2000 + t.o FROM jsonb_array_elements(a) WITH ORDINALITY t(e, o) WHERE t.e->>'label' LIKE 'Dinheiro que recebeu%'
         ) x)
  END
  FROM base
$function$;

CREATE OR REPLACE FUNCTION public._prestador_semana_em_curso(p_uid uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  RETURN public.compute_driver_settlement(p_uid, now(), false);
END;
$function$;

-- Lida por SELECT a 07/12/2026 (correção do revisor: é o caminho real do painel que recalcula
-- e grava o acerto de QUALQUER semana escolhida, também semanas passadas).
CREATE OR REPLACE FUNCTION public.admin_list_settlements_for_week(p_week_start timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_bounds RECORD;
  v_drivers JSONB;
  v_drv RECORD;
BEGIN
  IF NOT public._is_admin() THEN
    RAISE EXCEPTION 'forbidden_admin_only' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_bounds FROM public.driver_settlement_week_bounds(
    COALESCE(p_week_start, now())
  );

  FOR v_drv IN
    SELECT DISTINCT assigned_driver_id::uuid AS id
      FROM public.orders
     WHERE status = 'delivered'
       AND delivered_at >= v_bounds.week_start
       AND delivered_at <= v_bounds.week_end
       AND assigned_driver_id ~ '^[0-9a-f]{8}-'
  LOOP
    INSERT INTO public.driver_weekly_settlements (
      driver_id, week_start_at, week_end_at, direction, status
    ) VALUES (
      v_drv.id, v_bounds.week_start, v_bounds.week_end, 'zero', 'pending'
    )
    ON CONFLICT (driver_id, week_start_at) DO NOTHING;

    PERFORM public.compute_driver_settlement(v_drv.id, v_bounds.week_start, true);
  END LOOP;

  SELECT jsonb_agg(jsonb_build_object(
    'settlement_id',         s.id,
    'driver_id',             s.driver_id,
    'driver_name',           COALESCE(d.name, 'Estafeta ' || left(s.driver_id::text, 8)),
    'mbway_phone',           COALESCE(NULLIF(d.mbway_phone, ''), d.phone),
    'total_deliveries',      s.total_deliveries,
    'total_earnings',        s.total_earnings,
    'total_cash_received',   s.total_cash_received,
    'cash_adjustments_due',  s.cash_adjustments_due,
    'net_balance',           s.net_balance,
    'direction',             s.direction,
    'status',                s.status,
    'paid_at',               s.paid_at,
    'payment_reference',     s.payment_reference,
    'notes',                 s.notes
  ) ORDER BY ABS(s.net_balance) DESC)
  INTO v_drivers
  FROM public.driver_weekly_settlements s
  LEFT JOIN LATERAL (
    SELECT dd.name, dd.mbway_phone, dd.phone
      FROM public.drivers dd
     WHERE dd.id = s.driver_id OR dd.user_id = s.driver_id
     ORDER BY (dd.user_id = s.driver_id) DESC
     LIMIT 1
  ) d ON true
  WHERE s.week_start_at = v_bounds.week_start;

  RETURN jsonb_build_object(
    'week_start', v_bounds.week_start,
    'week_end',   v_bounds.week_end,
    'settlements', COALESCE(v_drivers, '[]'::jsonb)
  );
END;
$function$;

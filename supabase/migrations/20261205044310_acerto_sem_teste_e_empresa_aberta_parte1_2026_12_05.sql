-- Aplicada em produção a 2026-12-05; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- PARTE 1 de 2 (missão acerto-sem-teste-2026-12-04). Autorizado pelo Danilo: 04/12 19:25/19:29 e "Sim" a 05/12 04:42.
INSERT INTO public.platform_settings (key, value, description, category, is_secret)
VALUES ('empresa_aberta_em', '"2026-10-09"'::jsonb,
        'Data em que a empresa abriu (Danilo Fulfaro da Silva - Unipessoal Lda). Extratos, ganhos e painel só mostram dinheiro a partir desta data. Só apresentação: não mexe em acertos nem pagamentos.',
        'empresa', false)
ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value, description = EXCLUDED.description,
                                category = EXCLUDED.category, updated_at = now();

CREATE OR REPLACE FUNCTION public.empresa_aberta_em()
 RETURNS timestamptz
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  SELECT (COALESCE((SELECT NULLIF(ps.value #>> '{}', '') FROM public.platform_settings ps
                     WHERE ps.key = 'empresa_aberta_em'), '2026-10-09')::date::timestamp)
         AT TIME ZONE 'Europe/Lisbon'
$function$;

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

  v_net_balance := ROUND(v_total_earnings - v_total_cash_received
                       + v_total_reimbursements
                       + v_tokens_converted_value, 2);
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
      net_balance, direction, status, pago_loja_na_recolha
    ) VALUES (
      p_driver_id, v_bounds.week_start, v_bounds.week_end,
      v_total_deliveries, v_total_earnings, v_total_cash_received,
      v_total_card_orders, v_cash_adjustments_due, v_total_reimbursements,
      v_tokens_converted_value,
      v_tvde_rides, v_tvde_earnings, v_tvde_cash,
      v_net_balance, v_direction, 'pending', v_pago_loja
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
      pago_loja_na_recolha   = EXCLUDED.pago_loja_na_recolha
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
    'net_balance', v_net_balance,
    'direction', v_direction,
    'settlement_id', v_settlement_id,
    'persisted', p_persist
  );
END;
$function$;

-- PROPOSTA-A5-acerto-no-repo.sql — missão pin-pagamento-misto-2026-11-30, bloco A ponto 5.
--
-- O QUE É: a migração acerto_estafeta_dinheiro_na_porta_2026_11_30 (versão 20261130104741),
-- que a Claude.ai já aplicou em produção por MCP, trazida para o repo IGUAL ao servidor.
-- Lá foi aplicada com um bloco DO que trocava texto dentro das funções vivas; aqui fica o
-- CORPO VIVO das três funções tal como o servidor as devolve (pg_get_functiondef, lido a 30/11)
-- e a order_cash_in_hand tal como está no registo da migração. Nada foi reescrito à mão.
--
-- PORQUÊ ESTÁ AQUI: a bora-tranca recusou o Write em supabase/migrations/ ("migration que toca
-- tokens/wallet/pagamentos/ledger"). COMO FECHAR (Claude.ai): copiar este ficheiro tal e qual para
-- supabase/migrations/20261130104741_acerto_estafeta_dinheiro_na_porta_2026_11_30.sql.
-- NÃO é para reaplicar na produção (já lá está; seria igual).
-- PROVA de igualdade: md5 do prosrc de cada função no servidor = md5 do corpo aqui (ver e2e_log,
-- passo A5).
--
-- 30/11/2026 caso Isabel (pedido 531f02be): pagou 27,19 com saldo Bora e 0,33 em dinheiro.
-- AUTORIZO do Danilo 30/11 10:47. O acerto semanal e o extrato do estafeta contavam o TOTAL (27,52)
-- como dinheiro recebido em mao, por isso o estafeta nao recebia de volta os 20,07 que pagou no Continente.
-- Regra unica (a mesma do post_order_to_ledger e do apply_driver_cash_settlement, AUTORIZO 29/10 prop-9f87a6c6):
-- dinheiro em mao = cash_total_due (total - saldo - tokens - credito de menu) + divida antiga cobrada.

CREATE OR REPLACE FUNCTION public.order_cash_in_hand(p_order_id text)
RETURNS numeric
LANGUAGE sql
STABLE
SET search_path TO 'public'
AS $fn$
  SELECT ROUND((COALESCE(o.cash_total_due,
            GREATEST(0, COALESCE(o.final_total, o.price, 0)
                        - (COALESCE(o.wallet_applied_cents, 0)
                           + COALESCE(o.tokens_applied_value_cents, 0)
                           + COALESCE(o.menu_credit_applied_cents, 0)) / 100.0))
          + COALESCE(o.debt_collected_cents, 0) / 100.0)::numeric, 2)
    FROM public.orders o
   WHERE o.id = p_order_id
$fn$;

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
    AND delivered_at <= v_bounds.week_end;

  -- 10/11/2026 pagar-na-loja: parte das compras adiantadas que foi o preco de balcao pago a loja
  -- parceira na recolha (pedido de app a dinheiro). Ja esta dentro de v_total_reimbursements;
  -- aqui so se separa para o recibo mostrar a linha. Nao muda a conta.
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
     AND NOT public.pedido_parceiro_chamou(is_partner_store, order_type, user_id);

  -- CONTAS CLARAS: as corridas TVDE entram no acerto semanal.
  --
  -- CORRECAO 21/09 (substitui a regra "tarifa em falta = ganho + corte" que a Claude.ai
  -- aplicou a 20/09 e que estava ERRADA): tarifa a zero nem sempre e dado em falta.
  -- Nas VOLTAS de pacote e nas corridas de plano o zero e o valor certo — o passageiro
  -- ja pagou na ida ou no plano e na volta o motorista nao recebe nada. Deduzir ganho +
  -- corte cobrava dinheiro que nunca existiu (13 corridas erradas, 68,00 EUR a mais ao
  -- Danilo). O dinheiro em mao passa a vir de tvde_rides.cash_in_hand_cents, gravado por
  -- gatilho pela regra unica tvde_ride_cash_in_hand, que e a mesma regra do saldo.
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

  -- 17/10/2026 · compensações de cancelamento tardio (o cliente cancelou depois da graça):
  -- o motorista recebe a compensação fixa; entra em "Corridas" do acerto da semana.
  SELECT COALESCE(SUM(c.driver_cents), 0) / 100.0
    INTO v_cancel_comp
    FROM public.tvde_cancel_compensations c
   WHERE c.driver_id = p_driver_id
     AND c.created_at >= v_bounds.week_start
     AND c.created_at <= v_bounds.week_end;
  v_tvde_earnings := v_tvde_earnings + v_cancel_comp;

  v_total_earnings      := v_total_earnings + v_tvde_earnings
    + public.gorjetas_online_do_prestador(p_driver_id, v_bounds.week_start, v_bounds.week_end); -- gorjetas 100% prestador (04/10)
  v_total_cash_received := v_total_cash_received + v_tvde_cash;
  v_total_card_orders   := v_total_card_orders + v_tvde_online;

  SELECT COALESCE(SUM(amount), 0) INTO v_tokens_converted_value
  FROM public.driver_transactions
  WHERE driver_id = p_driver_id
    AND type = 'token_conversion'
    AND status = 'completed'
    AND created_at >= v_bounds.week_start
    AND created_at <= v_bounds.week_end;

  -- FIX 2026-08-03: o que o estafeta adiantou nas compras volta para ele.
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

CREATE OR REPLACE FUNCTION public.list_driver_orders_in_week(p_driver_id uuid, p_week_start timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS TABLE(order_id text, delivered_at timestamp with time zone, payment_method text, service_type text, vendor_name text, final_total numeric, driver_earnings numeric, cash_received numeric, net_per_order numeric)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_caller UUID := auth.uid();
  v_bounds RECORD;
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

  RETURN QUERY
    SELECT
      o.id,
      o.delivered_at,
      o.payment_method,
      o.service_type,
      o.vendor_name,
      ROUND(COALESCE(o.final_total, o.price, 0)::numeric, 2),
      ROUND(COALESCE(o.driver_earnings, 0)::numeric, 2),
      CASE WHEN o.payment_method = 'cash'
        THEN ROUND(public.order_cash_in_hand(o.id), 2)
        ELSE 0::numeric
      END,
      CASE WHEN o.payment_method = 'cash'
        THEN ROUND((COALESCE(o.driver_earnings, 0)
                  - public.order_cash_in_hand(o.id))::numeric, 2)
        ELSE ROUND(COALESCE(o.driver_earnings, 0)::numeric, 2)
      END
    FROM public.orders o
    WHERE o.assigned_driver_id = p_driver_id::text
      AND o.status = 'delivered'
      AND o.delivered_at >= v_bounds.week_start
      AND o.delivered_at <= v_bounds.week_end
    ORDER BY o.delivered_at;
END;
$function$;

CREATE OR REPLACE FUNCTION public._prestador_trabalhos(p_uid uuid, p_de timestamp with time zone)
 RETURNS TABLE(tipo text, ref_id text, quando timestamp with time zone, descricao text, de text, para text, pagamento text, cliente_pagou_cents integer, ganhou_cents integer, parte_bora_cents integer, pagou_na_loja_cents integer, recebeu_em_mao_cents integer, fica_para_a_bora_cents integer, acerto_cents integer, distancia_km numeric, tokens integer, parcelas jsonb, entra_no_acerto boolean, nota text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT 'entrega'::text,
         o.id::text,
         COALESCE(o.delivered_at, o.status_updated_at, o.created_at),
         (CASE WHEN o.service_type IN ('storeShopping','carryGroceries','sendPackage') THEN 'Favor · ' ELSE 'Entrega · ' END)
           || COALESCE(NULLIF(o.vendor_name,''), NULLIF(o.pickup_address,''), 'Pedido'),
         COALESCE(NULLIF(o.pickup_address,''), o.vendor_name, ''),
         COALESCE(o.dropoff_address, ''),
         o.payment_method,
         ROUND(COALESCE(o.final_total, o.price, 0) * 100)::int,
         ROUND(COALESCE(o.driver_earnings, 0) * 100)::int,
         ROUND(COALESCE(o.platform_commission, 0) * 100)::int,
         ROUND(public.order_driver_reimbursement(o.id) * 100)::int,
         CASE WHEN o.payment_method = 'cash' THEN ROUND(public.order_cash_in_hand(o.id) * 100)::int ELSE 0 END,
         CASE WHEN o.payment_method = 'cash'
              THEN COALESCE(
                     (SELECT ROUND(dt.amount * 100)::int FROM public.driver_transactions dt
                       WHERE dt.order_id::text = o.id AND dt.type = 'cash_adjustment' LIMIT 1),
                     ROUND((public.order_cash_in_hand(o.id) - COALESCE(o.driver_earnings, 0)
                            - public.order_driver_reimbursement(o.id)) * 100)::int)
              ELSE 0 END,
         CASE WHEN o.payment_method = 'cash'
              THEN COALESCE(
                     (SELECT ROUND(dt.amount * 100)::int FROM public.driver_transactions dt
                       WHERE dt.order_id::text = o.id AND dt.type = 'cash_adjustment' LIMIT 1),
                     ROUND((public.order_cash_in_hand(o.id) - COALESCE(o.driver_earnings, 0)
                            - public.order_driver_reimbursement(o.id)) * 100)::int)
              ELSE -(ROUND(COALESCE(o.driver_earnings, 0) * 100)::int) END,
         o.distance_km,
         COALESCE((SELECT SUM(t.amount) FROM public.bora_tokens t
                    WHERE t.user_id = p_uid AND t.role = 'driver' AND t.source_order_id = o.id), 0)::int,
         (SELECT jsonb_agg(p) FROM (
            SELECT jsonb_build_object('nome', 'Ganho da entrega' ||
                     CASE WHEN o.distance_km IS NOT NULL THEN ' (' || replace(ROUND(o.distance_km, 1)::text, '.', ',') || ' km)' ELSE '' END,
                     'valor_cents', ROUND(COALESCE(o.driver_earnings, 0) * 100)::int) AS p
            UNION ALL
            -- 30/10/2026: o que ele recebe da gorjeta (e a taxa, quando a houve).
            SELECT jsonb_build_object('nome', 'Gorjeta do cliente' ||
                     CASE WHEN g.valor > g.recebe
                          THEN ' ' || replace(to_char(g.valor / 100.0, 'FM999990.00'), '.', ',') || ' €'
                               || ' · taxa do pagamento −'
                               || replace(to_char((g.valor - g.recebe) / 100.0, 'FM999990.00'), '.', ',') || ' €'
                          ELSE '' END,
                     'valor_cents', g.recebe, 'informativo', true)
              FROM (SELECT SUM(tp.amount_cents)::int AS valor,
                           SUM(tp.liquido_prestador_cents)::int AS recebe
                      FROM public.tips tp
                     WHERE tp.order_id = o.id
                       AND tp.status IN ('succeeded', 'cash_due', 'cash_collected')) g
             WHERE COALESCE(g.valor, 0) > 0
            UNION ALL
            SELECT jsonb_build_object('nome', 'Adiantou na loja (talão)', 'valor_cents', ROUND(public.order_driver_reimbursement(o.id) * 100)::int)
             WHERE public.order_driver_reimbursement(o.id) > 0
            UNION ALL
            SELECT jsonb_build_object('nome', 'Tokens ganhos', 'valor_cents', NULL, 'tokens',
                     COALESCE((SELECT SUM(t.amount) FROM public.bora_tokens t
                                WHERE t.user_id = p_uid AND t.role = 'driver' AND t.source_order_id = o.id), 0)::int)
             WHERE EXISTS (SELECT 1 FROM public.bora_tokens t WHERE t.user_id = p_uid AND t.role = 'driver' AND t.source_order_id = o.id)
         ) s),
         true,
         NULL::text
    FROM public.orders o
   WHERE o.assigned_driver_id = p_uid::text
     AND o.status = 'delivered'
     AND COALESCE(o.delivered_at, o.status_updated_at, o.created_at) >= p_de
     AND COALESCE(o.is_test_order, false) = false

  UNION ALL

  SELECT 'compensacao'::text,
         l.order_id::text,
         l.created_at,
         'Compensação · pedido cancelado depois de aceite' || COALESCE(' · ' || NULLIF(o.vendor_name, ''), ''),
         COALESCE(o.pickup_address, o.vendor_name, ''),
         COALESCE(o.dropoff_address, ''),
         NULL::text,
         0, ROUND(l.amount * 100)::int, 0, 0, 0, 0,
         -(ROUND(l.amount * 100)::int),
         NULL::numeric, 0,
         jsonb_build_array(jsonb_build_object('nome', 'Compensação de cancelamento', 'valor_cents', ROUND(l.amount * 100)::int)),
         false,
         'Está no livro-razão e aqui; ainda não entra no acerto semanal (achado contas-claras 20/09/2026).'
    FROM public.ledger_entries l
    LEFT JOIN public.orders o ON o.id = l.order_id::text
   WHERE l.user_type = 'driver' AND l.type = 'earning'
     AND l.user_id = p_uid::text
     AND l.created_at >= p_de
     AND (o.id IS NULL OR o.status <> 'delivered')

  UNION ALL

  SELECT 'compensacao'::text,
         c.ride_id::text,
         c.created_at,
         'Compensação · corrida cancelada pelo cliente',
         COALESCE(r.origin_label, ''),
         COALESCE(r.dest_label, ''),
         COALESCE(r.payment_method, 'cash'),
         CASE WHEN c.collected_via = 'pagamento_retido' THEN c.fee_cents ELSE 0 END,
         c.driver_cents,
         GREATEST(c.bora_cents, 0),
         0, 0, 0,
         -c.driver_cents,
         NULL::numeric, 0,
         jsonb_build_array(jsonb_build_object('nome', 'Compensação de cancelamento', 'valor_cents', c.driver_cents)),
         true,
         CASE WHEN c.origem = 'admin' THEN 'Compensação dada pela Bora. Entra no acerto semanal.'
              ELSE 'O cliente cancelou depois da janela de graça, com o motorista já a caminho. Entra no acerto semanal.' END
    FROM public.tvde_cancel_compensations c
    JOIN public.tvde_rides r ON r.id = c.ride_id
   WHERE (c.driver_id = p_uid OR c.driver_id IN (SELECT d.id FROM public.drivers d WHERE d.user_id = p_uid))
     AND c.created_at >= p_de

  UNION ALL

  SELECT 'corrida'::text,
         r.id::text,
         r.updated_at,
         'Corrida · ' || COALESCE(NULLIF(r.origin_label, ''), 'Origem') || ' → ' || COALESCE(NULLIF(r.dest_label, ''), 'Destino')
           || CASE WHEN r.roundtrip_credit_id IS NOT NULL THEN (CASE WHEN COALESCE(r.is_return_leg, false) THEN ' · volta do pacote' ELSE ' · ida do pacote' END)
                   WHEN COALESCE(r.used_subscription_ride, false) THEN ' · plano' ELSE '' END,
         COALESCE(r.origin_label, ''),
         COALESCE(r.dest_label, ''),
         COALESCE(r.payment_method, 'cash'),
         CASE WHEN r.roundtrip_credit_id IS NOT NULL AND NOT COALESCE(r.is_return_leg, false)
              THEN COALESCE((SELECT c.paid_cents FROM public.tvde_roundtrip_credits c WHERE c.id = r.roundtrip_credit_id), 0) + COALESCE(r.extra_stops_fee_cents, 0)
              ELSE COALESCE(r.final_fare_cents, 0) END,
         COALESCE(r.driver_earn_cents, 0),
         COALESCE(r.bora_cut_cents, 0),
         0,
         COALESCE(r.cash_in_hand_cents, (SELECT h.cash_in_hand_cents FROM public.tvde_ride_cash_in_hand(r.id) h), 0),
         GREATEST(COALESCE(r.cash_in_hand_cents, (SELECT h.cash_in_hand_cents FROM public.tvde_ride_cash_in_hand(r.id) h), 0) - COALESCE(r.driver_earn_cents, 0), 0),
         COALESCE(r.cash_in_hand_cents, (SELECT h.cash_in_hand_cents FROM public.tvde_ride_cash_in_hand(r.id) h), 0) - COALESCE(r.driver_earn_cents, 0),
         r.final_distance_km,
         COALESCE((SELECT SUM(t.amount) FROM public.bora_tokens t
                    WHERE t.user_id = p_uid AND t.role = 'driver' AND t.source_order_id = r.id::text), 0)::int,
         (SELECT jsonb_agg(p) FROM (
            SELECT jsonb_build_object('nome', 'Ganho da corrida' ||
                     CASE WHEN r.final_distance_km IS NOT NULL THEN ' (' || replace(ROUND(r.final_distance_km, 1)::text, '.', ',') || ' km)' ELSE '' END,
                     'valor_cents', COALESCE(r.driver_earn_cents, 0) - COALESCE(r.extra_stops_driver_cents, 0)) AS p
            UNION ALL
            SELECT jsonb_build_object('nome', 'Paragens extra', 'valor_cents', r.extra_stops_driver_cents)
             WHERE COALESCE(r.extra_stops_driver_cents, 0) > 0
            UNION ALL
            -- 30/10/2026: a gorjeta da corrida passa a aparecer no extrato do motorista.
            SELECT jsonb_build_object('nome', 'Gorjeta do cliente' ||
                     CASE WHEN g.valor > g.recebe
                          THEN ' ' || replace(to_char(g.valor / 100.0, 'FM999990.00'), '.', ',') || ' €'
                               || ' · taxa do pagamento −'
                               || replace(to_char((g.valor - g.recebe) / 100.0, 'FM999990.00'), '.', ',') || ' €'
                          ELSE '' END,
                     'valor_cents', g.recebe, 'informativo', true)
              FROM (SELECT SUM(tp.amount_cents)::int AS valor,
                           SUM(tp.liquido_prestador_cents)::int AS recebe
                      FROM public.tips tp
                     WHERE tp.tvde_ride_id = r.id
                       AND tp.status IN ('succeeded', 'cash_due', 'cash_collected')) g
             WHERE COALESCE(g.valor, 0) > 0
            UNION ALL
            SELECT jsonb_build_object('nome', 'Tokens ganhos', 'valor_cents', NULL, 'tokens',
                     COALESCE((SELECT SUM(t.amount) FROM public.bora_tokens t
                                WHERE t.user_id = p_uid AND t.role = 'driver' AND t.source_order_id = r.id::text), 0)::int)
             WHERE EXISTS (SELECT 1 FROM public.bora_tokens t WHERE t.user_id = p_uid AND t.role = 'driver' AND t.source_order_id = r.id::text)
         ) s),
         true,
         CASE WHEN r.fare_deduced THEN 'Corrida a dinheiro sem tarifa gravada: o valor em mão foi deduzido (ganho + parte da Bora).'
              WHEN r.roundtrip_credit_id IS NOT NULL AND COALESCE(r.is_return_leg, false) THEN 'Volta do pacote: o passageiro pagou tudo na ida; nesta perna não há dinheiro a receber.'
              ELSE NULL END
    FROM public.tvde_rides r
   WHERE (r.driver_id = p_uid OR r.driver_id IN (SELECT d.id FROM public.drivers d WHERE d.user_id = p_uid))
     AND r.status = 'finalizada'
     AND r.updated_at >= p_de
$function$;

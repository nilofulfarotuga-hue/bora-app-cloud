-- Aplicada em produção 05/12/2026 04:5x pela Claude.ai ("Sim" do Danilo 04:42). Partes 1, 1b e 2.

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
  -- meia-noite de Lisboa do dia em que a empresa abriu (reserva: 09/10/2026)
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
     AND NOT public.pedido_parceiro_chamou(is_partner_store, order_type, user_id)
     AND NOT COALESCE(is_test_order, false); -- 04/12/2026: pedidos de teste fora do acerto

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
      AND NOT COALESCE(o.is_test_order, false) -- 04/12/2026: igual ao acerto
    ORDER BY o.delivered_at;
END;
$function$;

CREATE OR REPLACE FUNCTION public.get_driver_current_week_summary()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_uid UUID := auth.uid();
  v_summary JSONB;
  v_orders JSONB;
  v_history JSONB;
  v_mbway TEXT;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'unauthenticated' USING ERRCODE = '42501';
  END IF;

  v_summary := public.compute_driver_settlement(v_uid, now(), false);

  SELECT jsonb_agg(row_to_json(t.*))
    INTO v_orders
    FROM public.list_driver_orders_in_week(v_uid, now()) t;

  SELECT jsonb_agg(jsonb_build_object(
            'id', s.id,
            'week_start_at', s.week_start_at,
            'week_end_at', s.week_end_at,
            'total_deliveries', s.total_deliveries,
            'net_balance', s.net_balance,
            'direction', s.direction,
            'status', s.status,
            'paid_at', s.paid_at,
            'payment_reference', s.payment_reference
          ) ORDER BY s.week_start_at DESC)
    INTO v_history
    FROM public.driver_weekly_settlements s
   WHERE s.driver_id = v_uid
     AND s.week_start_at < (v_summary->>'week_start')::timestamptz
     AND s.week_end_at >= public.empresa_aberta_em()  -- 04/12/2026: nada de antes da empresa
   LIMIT 12;

  SELECT mbway_phone INTO v_mbway FROM public.drivers WHERE id = v_uid;

  RETURN jsonb_build_object(
    'summary',     v_summary,
    'orders',      COALESCE(v_orders, '[]'::jsonb),
    'history',     COALESCE(v_history, '[]'::jsonb),
    'mbway_phone', v_mbway
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.extrato_prestador(p_semanas integer DEFAULT 4, p_user_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_caller     uuid := auth.uid();
  v_uid        uuid;
  v_nome       text;
  v_dia_ini    timestamptz;
  v_sem_ini    timestamptz;
  v_semp_ini   timestamptz;
  v_de         timestamptz;
  v_empresa    timestamptz := public.empresa_aberta_em();  -- 04/12/2026: nada de antes da empresa
  v_trabalhos  jsonb;
  v_resumo     jsonb;
  v_entregas   jsonb;
  v_corridas   jsonb;
  v_carteira   jsonb;
  v_cash       jsonb;
  v_acertos    jsonb;
  v_semana     jsonb;
  v_taloes     jsonb;
  v_deve_lhe   jsonb;
  v_deve       jsonb;
  v_linhas_lhe jsonb := '[]'::jsonb;
  v_linhas_dev jsonb := '[]'::jsonb;
  v_db         numeric;   -- driver_balances (euros)
  v_tvde       numeric;   -- tvde_driver_balances (euros; positivo = deve à Bora)
  v_tvde_fora  integer := 0;  -- corridas de semanas passadas que nenhum acerto contou (cêntimos; positivo = a Bora deve)
  v_vida_e     integer;   -- saldo vitalício das entregas (só para o 'bate' com a arca)
  v_vida_c     integer;   -- saldo vitalício das corridas (só para o 'bate' com a arca)
  v_wallet     integer;
  v_r          record;
  v_semana_ja_tem_linha boolean := false;
BEGIN
  IF v_caller IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'auth_required');
  END IF;
  v_uid := COALESCE(p_user_id, v_caller);
  IF v_uid <> v_caller AND NOT public.is_admin() THEN
    RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
  END IF;
  p_semanas := LEAST(GREATEST(COALESCE(p_semanas, 4), 1), 26);

  SELECT d.name INTO v_nome FROM public.drivers d WHERE d.user_id = v_uid LIMIT 1;

  v_dia_ini  := date_trunc('day',  now() AT TIME ZONE 'Europe/Lisbon') AT TIME ZONE 'Europe/Lisbon';
  v_sem_ini  := date_trunc('week', now() AT TIME ZONE 'Europe/Lisbon') AT TIME ZONE 'Europe/Lisbon';
  v_semp_ini := v_sem_ini - interval '7 days';
  v_de       := GREATEST(v_sem_ini - make_interval(weeks => p_semanas - 1), v_empresa);

  -- trabalhos do período (mais recentes primeiro)
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'tipo', t.tipo, 'ref_id', t.ref_id, 'quando', t.quando,
           'quando_txt', to_char(t.quando AT TIME ZONE 'Europe/Lisbon', 'DD/MM HH24:MI'),
           'dia', to_char(t.quando AT TIME ZONE 'Europe/Lisbon', 'YYYY-MM-DD'),
           'descricao', t.descricao, 'de', t.de, 'para', t.para, 'pagamento', t.pagamento,
           'cliente_pagou_cents', t.cliente_pagou_cents, 'ganhou_cents', t.ganhou_cents,
           'parte_bora_cents', t.parte_bora_cents, 'pagou_na_loja_cents', t.pagou_na_loja_cents,
           'recebeu_em_mao_cents', t.recebeu_em_mao_cents, 'fica_para_a_bora_cents', t.fica_para_a_bora_cents,
           'acerto_cents', t.acerto_cents, 'distancia_km', t.distancia_km, 'tokens', t.tokens,
           'parcelas', COALESCE(t.parcelas, '[]'::jsonb), 'entra_no_acerto', t.entra_no_acerto, 'nota', t.nota
         ) ORDER BY t.quando DESC), '[]'::jsonb),
         jsonb_build_object(
           'hoje', jsonb_build_object(
              'ganho_cents', COALESCE(SUM(t.ganhou_cents) FILTER (WHERE t.quando >= v_dia_ini), 0),
              'trabalhos',   COUNT(*) FILTER (WHERE t.quando >= v_dia_ini),
              'tokens',      COALESCE(SUM(t.tokens) FILTER (WHERE t.quando >= v_dia_ini), 0)),
           'semana', jsonb_build_object(
              'ganho_cents', COALESCE(SUM(t.ganhou_cents) FILTER (WHERE t.quando >= v_sem_ini), 0),
              'trabalhos',   COUNT(*) FILTER (WHERE t.quando >= v_sem_ini),
              'tokens',      COALESCE(SUM(t.tokens) FILTER (WHERE t.quando >= v_sem_ini), 0),
              'entregas_cents', COALESCE(SUM(t.ganhou_cents) FILTER (WHERE t.quando >= v_sem_ini AND t.tipo = 'entrega'), 0),
              'corridas_cents', COALESCE(SUM(t.ganhou_cents) FILTER (WHERE t.quando >= v_sem_ini AND t.tipo = 'corrida'), 0),
              'compensacoes_cents', COALESCE(SUM(t.ganhou_cents) FILTER (WHERE t.quando >= v_sem_ini AND t.tipo = 'compensacao'), 0)),
           'semana_passada', jsonb_build_object(
              'ganho_cents', COALESCE(SUM(t.ganhou_cents) FILTER (WHERE t.quando >= v_semp_ini AND t.quando < v_sem_ini), 0),
              'trabalhos',   COUNT(*) FILTER (WHERE t.quando >= v_semp_ini AND t.quando < v_sem_ini),
              'tokens',      COALESCE(SUM(t.tokens) FILTER (WHERE t.quando >= v_semp_ini AND t.quando < v_sem_ini), 0)))
    INTO v_trabalhos, v_resumo
    FROM public._prestador_trabalhos(v_uid, v_de) t;

  -- conta-corrente das ENTREGAS: histórico (driver_transactions) × saldo (driver_balances)
  -- 04/12/2026: os totais mostrados contam só desde a abertura da empresa; o 'bate' continua
  -- a comparar a vida toda com a arca (é a verificação interna, não um número para mostrar).
  SELECT b.balance INTO v_db FROM public.driver_balances b WHERE b.driver_id = v_uid;
  SELECT jsonb_build_object(
           'ganhos_total_cents',        COALESCE(ROUND(SUM(dt.amount) FILTER (WHERE dt.type = 'delivery_earning' AND dt.created_at >= v_empresa) * 100), 0)::int,
           'tokens_convertidos_cents',  COALESCE(ROUND(SUM(dt.amount) FILTER (WHERE dt.type = 'token_conversion' AND dt.created_at >= v_empresa) * 100), 0)::int,
           'ficou_para_a_bora_cents',   COALESCE(ROUND(SUM(dt.amount) FILTER (WHERE dt.type = 'cash_adjustment' AND dt.created_at >= v_empresa) * 100), 0)::int,
           'saldo_historico_cents',     COALESCE(ROUND((SUM(dt.amount) FILTER (WHERE dt.type IN ('delivery_earning','token_conversion') AND dt.created_at >= v_empresa)
                                                       - COALESCE(SUM(dt.amount) FILTER (WHERE dt.type = 'cash_adjustment' AND dt.created_at >= v_empresa), 0)) * 100), 0)::int,
           'saldo_arca_cents',          CASE WHEN v_db IS NULL THEN NULL ELSE ROUND(v_db * 100)::int END,
           'linhas',                    COUNT(*) FILTER (WHERE dt.created_at >= v_empresa)),
         COALESCE(ROUND((SUM(dt.amount) FILTER (WHERE dt.type IN ('delivery_earning','token_conversion'))
                         - COALESCE(SUM(dt.amount) FILTER (WHERE dt.type = 'cash_adjustment'), 0)) * 100), 0)::int
    INTO v_entregas, v_vida_e
    FROM public.driver_transactions dt
   WHERE dt.driver_id = v_uid AND dt.status = 'completed';
  v_entregas := v_entregas || jsonb_build_object(
    'bate', CASE WHEN v_db IS NULL THEN false ELSE ROUND(v_db * 100)::int = v_vida_e END,
    'desde', v_empresa,
    'nota', 'Entregas desde a abertura da empresa: ganhos + tokens convertidos − o que ficou em mão e é da Bora. Não desce quando um acerto é pago — o acerto semanal é que diz o que falta receber.');

  -- conta-corrente das CORRIDAS (TVDE): eventos × tvde_driver_balances (positivo = deve à Bora)
  SELECT b.balance INTO v_tvde FROM public.tvde_driver_balances b
   WHERE b.driver_id = v_uid OR b.driver_id IN (SELECT d.id FROM public.drivers d WHERE d.user_id = v_uid) LIMIT 1;
  SELECT jsonb_build_object(
           'bora_deve_cents',        COALESCE(-SUM((e.meta->>'settle_cents')::int) FILTER (WHERE (e.meta->>'settle_cents')::int < 0 AND r.created_at >= v_empresa), 0),
           'deve_a_bora_cents',      COALESCE( SUM((e.meta->>'settle_cents')::int) FILTER (WHERE (e.meta->>'settle_cents')::int > 0 AND r.created_at >= v_empresa), 0),
           'saldo_historico_cents',  COALESCE(-SUM((e.meta->>'settle_cents')::int) FILTER (WHERE r.created_at >= v_empresa), 0),
           'saldo_arca_cents',       CASE WHEN v_tvde IS NULL THEN NULL ELSE -ROUND(v_tvde * 100)::int END,
           'corridas',               COUNT(*) FILTER (WHERE r.created_at >= v_empresa)),
         COALESCE(-SUM((e.meta->>'settle_cents')::int), 0)
    INTO v_corridas, v_vida_c
    FROM public.tvde_ride_events e
    JOIN public.tvde_rides r ON r.id = e.ride_id
   WHERE e.status = 'finalizada'
     AND (r.driver_id = v_uid OR r.driver_id IN (SELECT d.id FROM public.drivers d WHERE d.user_id = v_uid));
  v_corridas := v_corridas || jsonb_build_object(
    'bate', CASE WHEN v_tvde IS NULL THEN false ELSE -ROUND(v_tvde * 100)::int = v_vida_c END,
    'desde', v_empresa,
    'nota', 'Corridas desde a abertura da empresa. Positivo = a Bora deve-lhe (corridas pagas na app); negativo = deve à Bora (parte da Bora nas corridas a dinheiro). O TVDE entra no acerto semanal; as corridas de semanas passadas que nenhum acerto contou ficam aqui como "fora do acerto".');

  -- Corridas de semanas PASSADAS que nenhum acerto contou: positivo = a Bora deve.
  -- A semana em curso vem pela previsão oficial. 04/12/2026: nada antes de 20/09 (dado como
  -- pago pelo Danilo) nem antes da abertura da empresa.
  SELECT COALESCE(-SUM((e.meta->>'settle_cents')::int), 0)
    INTO v_tvde_fora
    FROM public.tvde_ride_events e
    JOIN public.tvde_rides r ON r.id = e.ride_id
   WHERE e.status = 'finalizada'
     AND (r.driver_id = v_uid OR r.driver_id IN (SELECT d.id FROM public.drivers d WHERE d.user_id = v_uid))
     AND r.created_at < v_sem_ini
     AND r.created_at >= GREATEST(timestamptz '2026-09-20 00:00:00+00', v_empresa)
     AND NOT EXISTS (
       SELECT 1 FROM public.driver_weekly_settlements s
        WHERE s.driver_id = v_uid
          AND COALESCE(s.tvde_rides_count, 0) > 0
          AND r.created_at >= s.week_start_at AND r.created_at <= s.week_end_at);

  -- carteira (reembolsos de talão creditados, saldo livre)
  SELECT w.free_balance_cents INTO v_wallet FROM public.client_wallets w WHERE w.user_id = v_uid;
  SELECT jsonb_build_object(
           'saldo_cents', v_wallet,
           'linhas', COALESCE((SELECT jsonb_agg(jsonb_build_object(
                        'quando', wt.created_at, 'quando_txt', to_char(wt.created_at AT TIME ZONE 'Europe/Lisbon', 'DD/MM HH24:MI'),
                        'kind', wt.kind, 'valor_cents', wt.amount_cents, 'motivo', wt.reason,
                        'pedido', wt.related_order_id, 'saldo_depois_cents', wt.balance_after_cents,
                        'conta_no_saldo', NOT (wt.kind = ANY (public.wallet_kinds_fora_do_saldo()))) ORDER BY wt.created_at DESC)
                      FROM (SELECT * FROM public.wallet_transactions
                             WHERE user_id = v_uid AND created_at >= v_empresa
                             ORDER BY created_at DESC LIMIT 30) wt), '[]'::jsonb))
    INTO v_carteira;

  -- dinheiro em mão (período): pedidos e corridas a dinheiro
  SELECT jsonb_build_object(
           'total_recebido_cents',   COALESCE(SUM(t.recebeu_em_mao_cents), 0),
           'total_pagou_na_loja_cents', COALESCE(SUM(t.pagou_na_loja_cents) FILTER (WHERE t.pagamento = 'cash'), 0),
           'total_fica_para_ela_cents', COALESCE(SUM(t.ganhou_cents) FILTER (WHERE t.pagamento = 'cash'), 0),
           'total_fica_para_a_bora_cents', COALESCE(SUM(t.fica_para_a_bora_cents), 0),
           'linhas', COALESCE(jsonb_agg(jsonb_build_object(
                        'tipo', t.tipo, 'ref_id', t.ref_id, 'quando', t.quando,
                        'quando_txt', to_char(t.quando AT TIME ZONE 'Europe/Lisbon', 'DD/MM HH24:MI'),
                        'descricao', t.descricao,
                        'recebeu_do_cliente_cents', t.recebeu_em_mao_cents,
                        'pagou_na_loja_cents', t.pagou_na_loja_cents,
                        'fica_para_ela_cents', t.ganhou_cents,
                        'fica_para_a_bora_cents', t.fica_para_a_bora_cents) ORDER BY t.quando DESC), '[]'::jsonb))
    INTO v_cash
    FROM public._prestador_trabalhos(v_uid, v_de) t
   WHERE t.recebeu_em_mao_cents > 0;

  -- acertos semanais (os últimos 8) + comprovativo — só semanas com dias da empresa aberta
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'id', s.id, 'semana', to_char(s.week_start_at AT TIME ZONE 'Europe/Lisbon', 'DD/MM') || '–' || to_char(s.week_end_at AT TIME ZONE 'Europe/Lisbon', 'DD/MM'),
           'week_start', s.week_start_at, 'entregas', s.total_deliveries,
           'ganhos_cents', ROUND(s.total_earnings * 100)::int,
           'cash_recebido_cents', ROUND(COALESCE(s.total_cash_received, 0) * 100)::int,
           'tokens_cents', ROUND(COALESCE(s.tokens_converted_value, 0) * 100)::int,
           'liquido_cents', ROUND(s.net_balance * 100)::int,
           -- as MESMAS parcelas do recibo semanal (driver_settlement_parcelas), pela mesma ordem
           'parcelas', public.driver_settlement_parcelas(s.total_deliveries, s.total_earnings, s.tvde_rides_count, s.tvde_earnings,
                                                         s.total_reimbursements, s.tokens_converted_value, s.total_cash_received, s.pago_loja_na_recolha),
           'sentido', s.direction, 'estado', s.status,
           'pago_em', s.paid_at, 'pago_em_txt', CASE WHEN s.paid_at IS NULL THEN NULL ELSE to_char(s.paid_at AT TIME ZONE 'Europe/Lisbon', 'DD/MM/YYYY') END,
           'metodo', s.payment_method, 'referencia', s.payment_reference,
           'comprovativo', (SELECT jsonb_build_object('estado', sr.status, 'enviado_em', sr.sent_at, 'para', sr.to_email)
                              FROM public.settlement_receipts sr
                             WHERE sr.subject_type = 'driver' AND sr.subject_id = v_uid::text
                               AND sr.week_start_at = s.week_start_at
                             ORDER BY sr.created_at DESC LIMIT 1)
         ) ORDER BY s.week_start_at DESC), '[]'::jsonb)
    INTO v_acertos
    FROM (SELECT * FROM public.driver_weekly_settlements
           WHERE driver_id = v_uid AND week_end_at >= v_empresa
           ORDER BY week_start_at DESC LIMIT 8) s;

  -- semana em curso pela fórmula oficial do acerto (sem persistir). O invólucro
  -- _prestador_semana_em_curso chama a função do acerto; se ainda não existir, a app
  -- mostra "—" com a razão — nunca um número inventado.
  BEGIN
    v_semana := public._prestador_semana_em_curso(v_uid);
  EXCEPTION WHEN OTHERS THEN
    v_semana := jsonb_build_object('erro', 'previsao_indisponivel', 'detalhe', SQLERRM);
  END;
  -- A previsão leva as MESMAS parcelas do recibo (mesma função, mesma ordem), para o
  -- ecrã da app e o email dizerem a mesma coisa ao cêntimo.
  IF v_semana ? 'net_balance' THEN
    v_semana := v_semana || jsonb_build_object('parcelas', public.driver_settlement_parcelas(
      (v_semana->>'total_deliveries')::int, (v_semana->>'total_earnings')::numeric,
      (v_semana->>'tvde_rides_count')::int, (v_semana->>'tvde_earnings')::numeric,
      (v_semana->>'total_reimbursements')::numeric, (v_semana->>'tokens_converted_value')::numeric,
      (v_semana->>'total_cash_received')::numeric));
  END IF;

  -- talões por reembolsar / reembolsados (pedidos desta pessoa; sem pedidos de teste)
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'receipt_id', rc.id, 'pedido', rc.order_id, 'quando', rc.created_at,
           'valor_cents', COALESCE(rc.reimbursement_amount_cents, rc.driver_typed_total_cents),
           'estado', rc.reimbursement_status, 'forma', rc.reimbursement_method,
           'pago_em', COALESCE(rc.reimbursement_external_paid_at, rc.reimbursement_processed_at),
           'texto', CASE rc.reimbursement_status
                      WHEN 'pending_admin' THEN 'Reembolso do talão por pagar'
                      WHEN 'admin_paid' THEN 'Reembolso ' || CASE rc.reimbursement_method
                          WHEN 'wallet' THEN 'creditado na carteira'
                          WHEN 'mbway' THEN 'pago por MB Way'
                          WHEN 'cash' THEN 'pago em dinheiro'
                          WHEN 'transfer' THEN 'pago por transferência'
                          ELSE 'pago (forma não registada)' END
                          || COALESCE(' a ' || to_char(COALESCE(rc.reimbursement_external_paid_at, rc.reimbursement_processed_at) AT TIME ZONE 'Europe/Lisbon', 'DD/MM'), '')
                      WHEN 'cash_settled' THEN 'Talão liquidado com o dinheiro do cliente'
                      WHEN 'rejected' THEN 'Reembolso recusado'
                      ELSE rc.reimbursement_status END
         ) ORDER BY rc.created_at DESC), '[]'::jsonb)
    INTO v_taloes
    FROM public.order_receipts_v2 rc
    JOIN public.orders o ON o.id = rc.order_id
   WHERE o.assigned_driver_id = v_uid::text
     AND NOT COALESCE(o.is_test_order, false)
     AND rc.created_at >= v_de;

  -- "A Bora deve-lhe" e "Deve à Bora": linhas com nome, nunca um número solto
  FOR v_r IN SELECT s.* FROM public.driver_weekly_settlements s
            WHERE s.driver_id = v_uid AND s.status NOT IN ('paid','received') AND s.net_balance <> 0
              AND s.week_end_at >= v_empresa
            ORDER BY s.week_start_at LOOP
    -- a linha pendente da semana em curso é provisória: se a previsão viva existir, é ela que conta
    IF v_r.week_start_at >= v_sem_ini AND (v_semana ? 'net_balance') THEN CONTINUE; END IF;
    IF v_r.week_start_at >= v_sem_ini THEN v_semana_ja_tem_linha := true; END IF;
    IF v_r.net_balance > 0 THEN
      v_linhas_lhe := v_linhas_lhe || jsonb_build_object('nome',
                        CASE WHEN v_r.week_start_at >= v_sem_ini THEN 'Esta semana (fecha na segunda-feira)'
                             ELSE 'Acerto da semana ' || to_char(v_r.week_start_at AT TIME ZONE 'Europe/Lisbon', 'DD/MM') || ' por pagar' END,
                        'valor_cents', ROUND(v_r.net_balance * 100)::int, 'origem', 'acerto_semanal', 'ref_id', v_r.id);
    ELSE
      v_linhas_dev := v_linhas_dev || jsonb_build_object('nome',
                        CASE WHEN v_r.week_start_at >= v_sem_ini THEN 'Esta semana (fecha na segunda-feira)'
                             ELSE 'Acerto da semana ' || to_char(v_r.week_start_at AT TIME ZONE 'Europe/Lisbon', 'DD/MM') || ' por entregar à Bora' END,
                        'valor_cents', -ROUND(v_r.net_balance * 100)::int, 'origem', 'acerto_semanal', 'ref_id', v_r.id);
    END IF;
  END LOOP;
  -- a previsão da semana em curso só entra se ainda não houver linha de acerto para esta semana
  IF (v_semana ? 'net_balance') AND NOT v_semana_ja_tem_linha THEN
    IF (v_semana->>'net_balance')::numeric > 0 THEN
      v_linhas_lhe := v_linhas_lhe || jsonb_build_object('nome', 'Esta semana (ainda por fechar)', 'valor_cents', ROUND((v_semana->>'net_balance')::numeric * 100)::int, 'origem', 'semana_em_curso');
    ELSIF (v_semana->>'net_balance')::numeric < 0 THEN
      v_linhas_dev := v_linhas_dev || jsonb_build_object('nome', 'Esta semana (ainda por fechar)', 'valor_cents', -ROUND((v_semana->>'net_balance')::numeric * 100)::int, 'origem', 'semana_em_curso');
    END IF;
  END IF;
  IF v_tvde_fora <> 0 THEN
    IF v_tvde_fora > 0 THEN
      v_linhas_lhe := v_linhas_lhe || jsonb_build_object('nome', 'Corridas TVDE de semanas passadas (nenhum acerto as contou)', 'valor_cents', v_tvde_fora, 'origem', 'tvde_fora_do_acerto');
    ELSE
      v_linhas_dev := v_linhas_dev || jsonb_build_object('nome', 'Parte da Bora nas corridas a dinheiro de semanas passadas (nenhum acerto as contou)', 'valor_cents', -v_tvde_fora, 'origem', 'tvde_fora_do_acerto');
    END IF;
  END IF;
  FOR v_r IN SELECT rc.id, rc.driver_typed_total_cents, rc.order_id FROM public.order_receipts_v2 rc JOIN public.orders o ON o.id = rc.order_id
            WHERE o.assigned_driver_id = v_uid::text AND rc.reimbursement_status = 'pending_admin'
              AND NOT COALESCE(o.is_test_order, false) AND rc.created_at >= v_empresa LOOP
    v_linhas_lhe := v_linhas_lhe || jsonb_build_object('nome', 'Talão por reembolsar (pedido ' || left(v_r.order_id, 8) || ')', 'valor_cents', v_r.driver_typed_total_cents, 'origem', 'talao', 'ref_id', v_r.id);
  END LOOP;
  IF COALESCE(v_wallet, 0) < 0 THEN
    v_linhas_dev := v_linhas_dev || jsonb_build_object('nome', 'Carteira Bora em negativo', 'valor_cents', -v_wallet, 'origem', 'carteira');
  END IF;
  SELECT jsonb_build_object('total_cents', COALESCE(SUM((x->>'valor_cents')::int), 0), 'linhas', v_linhas_lhe)
    INTO v_deve_lhe FROM jsonb_array_elements(v_linhas_lhe) x;
  SELECT jsonb_build_object('total_cents', COALESCE(SUM((x->>'valor_cents')::int), 0), 'linhas', v_linhas_dev)
    INTO v_deve FROM jsonb_array_elements(v_linhas_dev) x;

  RETURN jsonb_build_object(
    'ok', true,
    'gerado_em', now(),
    'pessoa', jsonb_build_object('user_id', v_uid, 'nome', v_nome),
    'periodo', jsonb_build_object('de', v_de, 'ate', now(), 'semanas', p_semanas),
    'empresa_aberta_em', to_char(v_empresa AT TIME ZONE 'Europe/Lisbon', 'YYYY-MM-DD'),
    'resumo', v_resumo,
    'trabalhos', v_trabalhos,
    'entregas', v_entregas,
    'corridas', v_corridas,
    'carteira', v_carteira,
    'dinheiro_em_mao', v_cash,
    'acertos', v_acertos,
    'semana_em_curso', v_semana,
    'taloes', v_taloes,
    'deve_lhe_a_bora', v_deve_lhe,
    'deve_a_bora', v_deve,
    'saldo_cents', (v_deve_lhe->>'total_cents')::int - (v_deve->>'total_cents')::int
  );
END;
$function$;


CREATE OR REPLACE FUNCTION public.admin_extrato_dono(p_de date DEFAULT NULL::date, p_ate date DEFAULT NULL::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_de   timestamptz;
  v_ate  timestamptz;
  v_empresa timestamptz := public.empresa_aberta_em();  -- 04/12/2026: nada de antes da empresa
  v_entradas jsonb;
  v_saidas   jsonb;
  v_deve     jsonb := '[]'::jsonb;
  v_devem    jsonb := '[]'::jsonb;
  v_retido   jsonb;
  v_arcas    jsonb;
  v_r        record;
BEGIN
  IF NOT public.is_admin() THEN
    RETURN jsonb_build_object('ok', false, 'error', 'NOT_ADMIN');
  END IF;
  v_de  := (COALESCE(p_de,  (now() AT TIME ZONE 'Europe/Lisbon')::date)::timestamp) AT TIME ZONE 'Europe/Lisbon';
  v_ate := ((COALESCE(p_ate, (now() AT TIME ZONE 'Europe/Lisbon')::date) + 1)::timestamp) AT TIME ZONE 'Europe/Lisbon';
  v_de  := GREATEST(v_de, v_empresa);

  WITH e AS (
    SELECT 'pedido' AS origem, o.payment_method AS meio, ROUND(COALESCE(o.final_total, o.price, 0) * 100)::int AS cents,
           ROUND(COALESCE(o.platform_commission, 0) * 100)::int AS parte_bora_cents
      FROM public.orders o
     WHERE o.status = 'delivered' AND COALESCE(o.is_test_order, false) = false AND NOT public.is_demo_order(o)
       AND COALESCE(o.delivered_at, o.status_updated_at) >= v_de AND COALESCE(o.delivered_at, o.status_updated_at) < v_ate
    UNION ALL
    SELECT 'corrida', COALESCE(r.payment_method, 'cash'), COALESCE(r.final_fare_cents, 0), COALESCE(r.bora_cut_cents, 0)
      FROM public.tvde_rides r
     WHERE r.status = 'finalizada' AND r.updated_at >= v_de AND r.updated_at < v_ate
       AND NOT public.is_demo_user(r.client_id) AND NOT public.is_demo_driver(r.driver_id::text)
    UNION ALL
    SELECT 'limpeza', COALESCE(b.payment_method, 'cash'), COALESCE(b.total_cents, 0), COALESCE(b.bora_fee_cents, 0)
      FROM public.cleaning_bookings b
     WHERE COALESCE(b.is_test_order, false) = false AND NOT public.is_demo_user(b.client_user_id) AND b.status = 'completed' AND b.completed_at >= v_de AND b.completed_at < v_ate
    UNION ALL
    SELECT 'lavagem', COALESCE(b.payment_method, 'cash'), COALESCE(b.total_cents, 0), COALESCE(b.bora_fee_cents, 0)
      FROM public.carwash_bookings b
     WHERE COALESCE(b.is_test_order, false) = false AND NOT public.is_demo_user(b.client_user_id) AND b.status = 'completed' AND b.completed_at >= v_de AND b.completed_at < v_ate
  )
  SELECT jsonb_build_object(
           'total_cents', COALESCE(SUM(cents), 0),
           'online_cents', COALESCE(SUM(cents) FILTER (WHERE meio IN ('card', 'mbway')), 0),
           'dinheiro_em_mao_de_terceiros_cents', COALESCE(SUM(cents) FILTER (WHERE meio = 'cash'), 0),
           'parte_bora_registada_cents', COALESCE(SUM(parte_bora_cents), 0),
           'por_meio', COALESCE((SELECT jsonb_agg(jsonb_build_object('meio', m.meio, 'n', m.n, 'cents', m.c) ORDER BY m.c DESC)
                                   FROM (SELECT meio, COUNT(*) AS n, SUM(cents) AS c FROM e GROUP BY meio) m), '[]'::jsonb),
           'por_origem', COALESCE((SELECT jsonb_agg(jsonb_build_object('origem', g.origem, 'n', g.n, 'cents', g.c, 'parte_bora_cents', g.pb) ORDER BY g.c DESC)
                                     FROM (SELECT origem, COUNT(*) AS n, SUM(cents) AS c, SUM(parte_bora_cents) AS pb FROM e GROUP BY origem) g), '[]'::jsonb),
           'n', COUNT(*))
    INTO v_entradas
    FROM e;

  WITH s AS (
    SELECT 'acerto_estafeta' AS tipo, d.name AS quem, ROUND(s.net_balance * 100)::int AS cents, s.paid_at AS quando, s.payment_method AS meio, s.payment_reference AS ref
      FROM public.driver_weekly_settlements s LEFT JOIN public.drivers d ON d.user_id = s.driver_id
     WHERE NOT public.is_demo_driver(s.driver_id::text) AND s.status IN ('paid','received') AND s.direction = 'bora_pays_driver' AND s.paid_at >= v_de AND s.paid_at < v_ate
    UNION ALL
    SELECT 'acerto_parceiro', r.name, ROUND(s.net_balance * 100)::int, s.paid_at, NULL, s.payment_reference
      FROM public.partner_weekly_settlements s LEFT JOIN public.restaurants r ON r.id = s.partner_id
     WHERE NOT public.is_demo_restaurant(s.partner_id) AND s.status IN ('paid','received') AND s.direction = 'bora_pays_partner' AND s.paid_at >= v_de AND s.paid_at < v_ate
    UNION ALL
    SELECT 'acerto_limpeza', COALESCE(u.email, s.cleaner_id::text), s.net_payout_cents, s.paid_at, s.payment_method, s.payment_reference
      FROM public.cleaner_weekly_settlements s LEFT JOIN public.cleaners c ON c.id = s.cleaner_id LEFT JOIN auth.users u ON u.id = c.user_id
     WHERE NOT public.is_demo_subject('cleaner', s.cleaner_id::text) AND s.status IN ('paid','received') AND s.direction = 'bora_pays_cleaner' AND s.paid_at >= v_de AND s.paid_at < v_ate
    UNION ALL
    SELECT 'acerto_lavagem', COALESCE(u.email, s.washer_id::text), s.net_payout_cents, s.paid_at, s.payment_method, s.payment_reference
      FROM public.washer_weekly_settlements s LEFT JOIN public.washers w ON w.id = s.washer_id LEFT JOIN auth.users u ON u.id = w.user_id
     WHERE NOT public.is_demo_subject('washer', s.washer_id::text) AND s.status IN ('paid','received') AND s.direction = 'bora_pays_washer' AND s.paid_at >= v_de AND s.paid_at < v_ate
    UNION ALL
    SELECT 'reembolso_cliente', COALESCE(o.customer_name, o.user_id::text), ROUND(COALESCE(o.refund_amount, 0) * 100)::int, o.refunded_at, o.refund_method, o.refund_id
      FROM public.orders o
     WHERE NOT public.is_demo_order(o) AND o.refund_status = 'refunded' AND o.refunded_at >= v_de AND o.refunded_at < v_ate AND COALESCE(o.refund_amount, 0) > 0
    UNION ALL
    SELECT 'talao_pago_' || rc.reimbursement_method, d.name, COALESCE(rc.reimbursement_amount_cents, rc.driver_typed_total_cents),
           COALESCE(rc.reimbursement_external_paid_at, rc.reimbursement_processed_at), rc.reimbursement_method, rc.reimbursement_external_reference
      FROM public.order_receipts_v2 rc JOIN public.orders o ON o.id = rc.order_id LEFT JOIN public.drivers d ON d.user_id::text = o.assigned_driver_id
     WHERE NOT public.is_demo_order(o) AND rc.reimbursement_status = 'admin_paid'
       AND COALESCE(rc.reimbursement_external_paid_at, rc.reimbursement_processed_at) >= v_de
       AND COALESCE(rc.reimbursement_external_paid_at, rc.reimbursement_processed_at) < v_ate
    UNION ALL
    SELECT 'acerto_barbearia', COALESCE(sp.name, s.provider_id), s.net_payout_cents, s.paid_at, s.payment_method, s.payment_reference
      FROM public.appointment_payouts s LEFT JOIN public.service_providers sp ON sp.id = s.provider_id
     WHERE NOT public.is_demo_provider(s.provider_id) AND s.status IN ('paid','received') AND s.net_payout_cents > 0
       AND s.paid_at >= v_de AND s.paid_at < v_ate
    UNION ALL
    SELECT 'credito_carteira', COALESCE(u.email, wt.user_id::text), wt.amount_cents, wt.created_at, wt.kind, wt.reason
      FROM public.wallet_transactions wt LEFT JOIN auth.users u ON u.id = wt.user_id
     WHERE NOT public.is_demo_user(wt.user_id) AND wt.kind IN ('admin_grant', 'cashback', 'referral', 'forgive') AND wt.amount_cents > 0
       AND wt.created_at >= v_de AND wt.created_at < v_ate
  )
  SELECT jsonb_build_object(
           'total_cents', COALESCE(SUM(cents), 0),
           'n', COUNT(*),
           'linhas', COALESCE(jsonb_agg(jsonb_build_object('tipo', tipo, 'quem', quem, 'cents', cents, 'quando', quando,
                       'quando_txt', to_char(quando AT TIME ZONE 'Europe/Lisbon', 'DD/MM HH24:MI'), 'meio', meio, 'ref', ref) ORDER BY quando DESC), '[]'::jsonb))
    INTO v_saidas
    FROM s;

  FOR v_r IN
    SELECT 'acerto_estafeta' AS tipo, s.driver_id::text AS quem_id, d.name AS quem, ROUND(s.net_balance * 100)::int AS cents,
           'Acerto da semana ' || to_char(s.week_start_at AT TIME ZONE 'Europe/Lisbon', 'DD/MM')
             || CASE WHEN s.week_end_at > now() THEN ' (semana em curso — valor provisório até ao fecho de segunda)' ELSE '' END AS motivo, s.id::text AS ref,
           jsonb_build_object('rpc', 'admin_marcar_acerto_pago', 'p_user_id', s.driver_id, 'p_semana', (s.week_start_at AT TIME ZONE 'Europe/Lisbon')::date) AS accao
      FROM public.driver_weekly_settlements s LEFT JOIN public.drivers d ON d.user_id = s.driver_id
     WHERE s.status NOT IN ('paid','received') AND s.direction = 'bora_pays_driver' AND s.net_balance > 0
       AND s.week_end_at >= v_empresa
    UNION ALL
    SELECT 'acerto_parceiro', s.partner_id, r.name, ROUND(s.net_balance * 100)::int,
           'Acerto da semana ' || to_char(s.week_start_at AT TIME ZONE 'Europe/Lisbon', 'DD/MM'), s.id::text,
           jsonb_build_object('rpc', 'admin_set_partner_settlement_status', 'p_settlement_id', s.id, 'p_new_status', 'paid')
      FROM public.partner_weekly_settlements s LEFT JOIN public.restaurants r ON r.id = s.partner_id
     WHERE s.status NOT IN ('paid','received') AND s.direction = 'bora_pays_partner' AND s.net_balance > 0
       AND s.week_end_at >= v_empresa
    UNION ALL
    SELECT 'acerto_barbearia', s.provider_id, COALESCE(sp.name, s.provider_id), s.net_payout_cents,
           'Repasse da semana ' || to_char(s.week_start_at AT TIME ZONE 'Europe/Lisbon', 'DD/MM'), s.id::text,
           jsonb_build_object('rpc', 'admin_set_settlement_state', 'p_subject_type', 'provider', 'p_subject_id', s.provider_id,
                              'p_week_start', (s.week_start_at AT TIME ZONE 'Europe/Lisbon')::date)
      FROM public.appointment_payouts s LEFT JOIN public.service_providers sp ON sp.id = s.provider_id
     WHERE s.status = 'pending' AND s.net_payout_cents > 0
       AND s.week_end_at >= v_empresa
    UNION ALL
    SELECT 'tvde', f.uid::text, d.name, f.fora,
           'Corridas TVDE de semanas passadas que nenhum acerto contou', NULL, NULL
      FROM (SELECT COALESCE(dd.user_id, r.driver_id) AS uid, -SUM((e.meta->>'settle_cents')::int) AS fora
              FROM public.tvde_ride_events e
              JOIN public.tvde_rides r ON r.id = e.ride_id
              LEFT JOIN public.drivers dd ON dd.id = r.driver_id
             WHERE e.status = 'finalizada'
               AND r.created_at < date_trunc('week', now() AT TIME ZONE 'Europe/Lisbon') AT TIME ZONE 'Europe/Lisbon'
               AND r.created_at >= GREATEST(timestamptz '2026-09-20 00:00:00+00', v_empresa)
               AND NOT EXISTS (SELECT 1 FROM public.driver_weekly_settlements s
                                WHERE s.driver_id = COALESCE(dd.user_id, r.driver_id) AND COALESCE(s.tvde_rides_count, 0) > 0
                                  AND r.created_at >= s.week_start_at AND r.created_at <= s.week_end_at)
             GROUP BY 1) f
      LEFT JOIN public.drivers d ON d.user_id = f.uid
     WHERE f.fora > 0
    UNION ALL
    SELECT 'talao', o.assigned_driver_id, d.name, rc.driver_typed_total_cents,
           'Talão por reembolsar (pedido ' || left(rc.order_id, 8) || ')', rc.id::text,
           jsonb_build_object('rpc', 'admin_mark_receipt_paid | admin_mark_receipt_paid_external', 'p_receipt_id', rc.id)
      FROM public.order_receipts_v2 rc JOIN public.orders o ON o.id = rc.order_id LEFT JOIN public.drivers d ON d.user_id::text = o.assigned_driver_id
     WHERE rc.reimbursement_status = 'pending_admin'
       AND COALESCE(o.is_test_order, false) = false AND rc.created_at >= v_empresa
    UNION ALL
    SELECT 'carteira_cliente', w.user_id::text, COALESCE(u.email, w.user_id::text), w.free_balance_cents,
           'Saldo livre na carteira (crédito que pode gastar na app)', NULL, NULL
      FROM public.client_wallets w LEFT JOIN auth.users u ON u.id = w.user_id
     WHERE w.free_balance_cents > 0
  LOOP
    CONTINUE WHEN CASE v_r.tipo WHEN 'acerto_parceiro' THEN public.is_demo_restaurant(v_r.quem_id)
                                WHEN 'acerto_barbearia' THEN public.is_demo_provider(v_r.quem_id)
                                WHEN 'carteira_cliente' THEN public._vigia_e_demo('wallet', v_r.quem_id)
                                ELSE public.is_demo_driver(v_r.quem_id) END;
    v_deve := v_deve || jsonb_build_object('tipo', v_r.tipo, 'quem_id', v_r.quem_id, 'quem', v_r.quem, 'cents', v_r.cents,
                                           'motivo', v_r.motivo, 'ref', v_r.ref, 'accao', v_r.accao);
  END LOOP;

  FOR v_r IN
    SELECT 'acerto_estafeta' AS tipo, s.driver_id::text AS quem_id, d.name AS quem, -ROUND(s.net_balance * 100)::int AS cents,
           'Acerto da semana ' || to_char(s.week_start_at AT TIME ZONE 'Europe/Lisbon', 'DD/MM') || ' (ficou com dinheiro da Bora)' AS motivo, s.id::text AS ref,
           jsonb_build_object('rpc', 'admin_marcar_acerto_pago', 'p_user_id', s.driver_id, 'p_semana', (s.week_start_at AT TIME ZONE 'Europe/Lisbon')::date) AS accao
      FROM public.driver_weekly_settlements s LEFT JOIN public.drivers d ON d.user_id = s.driver_id
     WHERE s.status NOT IN ('paid','received') AND s.direction = 'driver_pays_bora' AND s.net_balance < 0
       AND s.week_end_at >= v_empresa
    UNION ALL
    SELECT 'acerto_parceiro', s.partner_id, r.name, -ROUND(s.net_balance * 100)::int,
           'Acerto da semana ' || to_char(s.week_start_at AT TIME ZONE 'Europe/Lisbon', 'DD/MM') || ' (recebeu em dinheiro)', s.id::text,
           jsonb_build_object('rpc', 'admin_set_partner_settlement_status', 'p_settlement_id', s.id, 'p_new_status', 'received')
      FROM public.partner_weekly_settlements s LEFT JOIN public.restaurants r ON r.id = s.partner_id
     WHERE s.status NOT IN ('paid','received') AND s.direction = 'partner_pays_bora' AND s.net_balance < 0
       AND s.week_end_at >= v_empresa
    UNION ALL
    SELECT 'acerto_barbearia', s.provider_id, COALESCE(sp.name, s.provider_id), -s.net_payout_cents,
           'Repasse da semana ' || to_char(s.week_start_at AT TIME ZONE 'Europe/Lisbon', 'DD/MM') || ' (deve a Bora)', s.id::text,
           jsonb_build_object('rpc', 'admin_set_settlement_state', 'p_subject_type', 'provider', 'p_subject_id', s.provider_id,
                              'p_week_start', (s.week_start_at AT TIME ZONE 'Europe/Lisbon')::date)
      FROM public.appointment_payouts s LEFT JOIN public.service_providers sp ON sp.id = s.provider_id
     WHERE s.status = 'pending' AND s.net_payout_cents < 0
       AND s.week_end_at >= v_empresa
    UNION ALL
    SELECT 'tvde', f.uid::text, d.name, -f.fora,
           'Parte da Bora nas corridas a dinheiro de semanas passadas que nenhum acerto contou', NULL, NULL
      FROM (SELECT COALESCE(dd.user_id, r.driver_id) AS uid, -SUM((e.meta->>'settle_cents')::int) AS fora
              FROM public.tvde_ride_events e
              JOIN public.tvde_rides r ON r.id = e.ride_id
              LEFT JOIN public.drivers dd ON dd.id = r.driver_id
             WHERE e.status = 'finalizada'
               AND r.created_at < date_trunc('week', now() AT TIME ZONE 'Europe/Lisbon') AT TIME ZONE 'Europe/Lisbon'
               AND r.created_at >= GREATEST(timestamptz '2026-09-20 00:00:00+00', v_empresa)
               AND NOT EXISTS (SELECT 1 FROM public.driver_weekly_settlements s
                                WHERE s.driver_id = COALESCE(dd.user_id, r.driver_id) AND COALESCE(s.tvde_rides_count, 0) > 0
                                  AND r.created_at >= s.week_start_at AND r.created_at <= s.week_end_at)
             GROUP BY 1) f
      LEFT JOIN public.drivers d ON d.user_id = f.uid
     WHERE f.fora < 0
    UNION ALL
    SELECT 'carteira_cliente', w.user_id::text, COALESCE(u.email, w.user_id::text), -w.free_balance_cents,
           'Carteira em negativo (taxa de cancelamento por pagar)', NULL,
           jsonb_build_object('rpc', 'admin_forgive_wallet_debt | wallet_settle_debt', 'p_user_id', w.user_id)
      FROM public.client_wallets w LEFT JOIN auth.users u ON u.id = w.user_id
     WHERE w.free_balance_cents < 0
  LOOP
    CONTINUE WHEN CASE v_r.tipo WHEN 'acerto_parceiro' THEN public.is_demo_restaurant(v_r.quem_id)
                                WHEN 'acerto_barbearia' THEN public.is_demo_provider(v_r.quem_id)
                                WHEN 'carteira_cliente' THEN public._vigia_e_demo('wallet', v_r.quem_id)
                                ELSE public.is_demo_driver(v_r.quem_id) END;
    v_devem := v_devem || jsonb_build_object('tipo', v_r.tipo, 'quem_id', v_r.quem_id, 'quem', v_r.quem, 'cents', v_r.cents,
                                             'motivo', v_r.motivo, 'ref', v_r.ref, 'accao', v_r.accao);
  END LOOP;

  SELECT jsonb_build_object(
           'bora_deve_cents', COALESCE((SELECT SUM((x->>'cents')::int) FROM jsonb_array_elements(v_deve) x), 0),
           'devem_a_bora_cents', COALESCE((SELECT SUM((x->>'cents')::int) FROM jsonb_array_elements(v_devem) x), 0))
    INTO v_retido;

  SELECT jsonb_build_object(
           'carteiras_saldo_cents', (SELECT COALESCE(SUM(free_balance_cents), 0) FROM public.client_wallets WHERE NOT public.is_demo_user(user_id)),
           'carteiras_historico_cents', (SELECT COALESCE(SUM(amount_cents), 0) FROM public.wallet_transactions WHERE NOT public.is_demo_user(user_id) AND kind <> ALL (public.wallet_kinds_fora_do_saldo())),
           'estafetas_saldo_cents', (SELECT COALESCE(ROUND(SUM(balance) * 100), 0)::int FROM public.driver_balances WHERE NOT public.is_demo_driver(driver_id::text)),
           'tvde_saldo_cents', (SELECT COALESCE(ROUND(SUM(balance) * 100), 0)::int FROM public.tvde_driver_balances WHERE NOT public.is_demo_driver(driver_id::text)),
           'ledger_comissao_cents', (SELECT COALESCE(ROUND(SUM(amount) * 100), 0)::int FROM public.ledger_entries WHERE user_type = 'platform'),
           'achados_abertos', (SELECT COUNT(*) FROM public.payment_reconciliation_findings WHERE resolved_at IS NULL AND NOT public._vigia_e_demo(entity_type, entity_id)))
    INTO v_arcas;

  RETURN jsonb_build_object(
    'ok', true,
    'gerado_em', now(),
    'periodo', jsonb_build_object('de', v_de, 'ate', v_ate),
    'empresa_aberta_em', to_char(v_empresa AT TIME ZONE 'Europe/Lisbon', 'YYYY-MM-DD'),
    'entradas', v_entradas,
    'saidas', v_saidas,
    'retido', v_retido,
    'bora_deve', v_deve,
    'devem_a_bora', v_devem,
    'arcas', v_arcas,
    'descontos_checkin', public._checkin_descontos_resumo(v_de, v_ate)  -- 11/11/2026 R7
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.meus_ganhos_semana(p_semana date DEFAULT NULL::date, p_user_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_caller  uuid := auth.uid();
  v_uid     uuid;
  v_seg     date;   -- segunda-feira da semana pedida (Lisboa)
  v_atual   date;
  v_ini     timestamptz;
  v_fim     timestamptz;
  v_emp     timestamptz := public.empresa_aberta_em();  -- 04/12/2026: nada de antes da empresa
  v_emp_seg date;
  v_papeis  text[];
  v_tem_drv boolean;
  v_cl_id   uuid;
  v_ws_id   uuid;
  v_casa_id uuid;
  v_out     jsonb;
BEGIN
  IF v_caller IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'auth_required');
  END IF;
  v_uid := COALESCE(p_user_id, v_caller);
  IF v_uid <> v_caller AND NOT public.is_admin() THEN
    RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
  END IF;

  v_atual   := date_trunc('week', now() AT TIME ZONE 'Europe/Lisbon')::date;
  v_seg     := date_trunc('week', COALESCE(p_semana, v_atual)::timestamp)::date;
  v_emp_seg := date_trunc('week', v_emp AT TIME ZONE 'Europe/Lisbon')::date;
  IF v_seg < v_emp_seg THEN v_seg := v_emp_seg; END IF;  -- as setas não recuam para antes da empresa
  v_ini   := GREATEST(v_seg::timestamp AT TIME ZONE 'Europe/Lisbon', v_emp);
  v_fim   := (v_seg + 7)::timestamp AT TIME ZONE 'Europe/Lisbon';

  SELECT COALESCE(array_agg(DISTINCT ur.role), ARRAY[]::text[])
    INTO v_papeis FROM public.user_roles ur WHERE ur.user_id = v_uid;
  v_tem_drv := EXISTS (SELECT 1 FROM public.drivers d WHERE d.user_id = v_uid);
  SELECT c.id INTO v_cl_id   FROM public.cleaners c            WHERE c.user_id = v_uid LIMIT 1;
  SELECT w.id INTO v_ws_id   FROM public.washers w             WHERE w.user_id = v_uid LIMIT 1;
  SELECT p.id INTO v_casa_id FROM public.casa_profissionais p  WHERE p.user_id = v_uid LIMIT 1;

  WITH trab AS (
    -- entregas, compras e corridas (a mesma fonte do extrato)
    SELECT 'entregas'::text AS papel, t.quando, t.descricao, t.ganhou_cents::bigint AS cents,
           COALESCE(t.tokens, 0) AS tokens, COALESCE(t.recebeu_em_mao_cents, 0) AS em_mao,
           true AS conta_trabalho
      FROM public._prestador_trabalhos(v_uid, v_ini) t
     WHERE v_tem_drv AND t.quando < v_fim
    UNION ALL
    SELECT 'limpeza', b.completed_at, 'Limpeza', COALESCE(b.cleaner_earnings_cents, 0)::bigint, 0,
           0, true
      FROM public.cleaning_bookings b
     WHERE v_cl_id IS NOT NULL AND b.cleaner_id = v_cl_id AND b.status = 'completed'
       AND COALESCE(b.is_test_order, false) = false
       AND b.completed_at >= v_ini AND b.completed_at < v_fim
    UNION ALL
    SELECT 'lavagem', b.completed_at, 'Lavagem de carro', COALESCE(b.washer_earnings_cents, 0)::bigint, 0,
           0, true
      FROM public.carwash_bookings b
     WHERE v_ws_id IS NOT NULL AND b.washer_id = v_ws_id AND b.status = 'completed'
       AND b.completed_at >= v_ini AND b.completed_at < v_fim
    UNION ALL
    SELECT 'casa', p.confirmed_at,
           COALESCE((SELECT s.nome FROM public.casa_servicos s WHERE s.id = p.servico_id), 'Casa e manutenção'),
           COALESCE(p.ganho_cents, 0)::bigint, 0,
           CASE WHEN p.payment_method = 'cash' THEN COALESCE(p.total_cents, 0) ELSE 0 END, true
      FROM public.casa_pedidos p
     WHERE v_casa_id IS NOT NULL AND p.profissional_id = v_casa_id AND p.estado = 'confirmado'
       AND p.confirmed_at >= v_ini AND p.confirmed_at < v_fim
    UNION ALL
    SELECT 'gorjetas', t.paid_at, 'Gorjeta', COALESCE(t.liquido_prestador_cents, 0)::bigint, 0, 0, false
      FROM public.tips t
     WHERE t.provider_user_id = v_uid AND t.status = 'succeeded'
       AND t.paid_at >= v_ini AND t.paid_at < v_fim
  ),
  dias AS (
    SELECT g.d::date AS dia,
           COALESCE(sum(x.cents), 0)::bigint AS cents,
           count(x.papel) FILTER (WHERE x.conta_trabalho)::int AS n
      FROM generate_series(v_seg::timestamp, (v_seg + 6)::timestamp, interval '1 day') g(d)
      LEFT JOIN trab x ON (x.quando AT TIME ZONE 'Europe/Lisbon')::date = g.d::date
     GROUP BY g.d
  ),
  -- os tipos de trabalho em que a pessoa está INSCRITA (lidos das inscrições,
  -- nunca uma lista fixa) + gorjetas só quando houve
  papeis AS (
    SELECT 1 AS ord, 'entregas'::text AS papel, 'Entregas'::text AS titulo
     WHERE v_tem_drv OR v_papeis && ARRAY['driver','delivery']
    UNION ALL SELECT 2, 'limpeza', 'Limpeza'
     WHERE v_cl_id IS NOT NULL OR 'cleaner' = ANY(v_papeis)
    UNION ALL SELECT 3, 'lavagem', 'Lavagem de carros'
     WHERE v_ws_id IS NOT NULL OR 'washer' = ANY(v_papeis)
    UNION ALL SELECT 4, 'casa', 'Casa e manutenção'
     WHERE v_casa_id IS NOT NULL OR 'handyman' = ANY(v_papeis)
    UNION ALL SELECT 5, 'gorjetas', 'Gorjetas'
     WHERE EXISTS (SELECT 1 FROM trab WHERE papel = 'gorjetas')
  )
  SELECT jsonb_build_object(
    'ok', true,
    'user_id', v_uid,
    'semana_inicio', to_char(v_seg, 'YYYY-MM-DD'),
    'semana_fim', to_char(v_seg + 6, 'YYYY-MM-DD'),
    'semana_txt', to_char(v_seg, 'DD/MM') || ' – ' || to_char(v_seg + 6, 'DD/MM'),
    'e_semana_atual', v_seg = v_atual,
    'tem_semana_seguinte', v_seg < v_atual,
    'tem_semana_anterior', v_seg > v_emp_seg,
    'empresa_aberta_em', to_char(v_emp AT TIME ZONE 'Europe/Lisbon', 'YYYY-MM-DD'),
    -- o cartão "Ganhos de hoje" lê daqui: o número do ecrã inicial é a barra de hoje
    'hoje', to_char((now() AT TIME ZONE 'Europe/Lisbon')::date, 'YYYY-MM-DD'),
    'hoje_cents', COALESCE((SELECT d.cents FROM dias d
                             WHERE d.dia = (now() AT TIME ZONE 'Europe/Lisbon')::date), 0),
    'total_cents', (SELECT COALESCE(sum(cents), 0) FROM trab),
    'trabalhos', (SELECT count(*) FROM trab WHERE conta_trabalho),
    'tokens', (SELECT COALESCE(sum(tokens), 0) FROM trab),
    -- tempo online: o servidor não guarda um registo fiável (só is_online e o
    -- heartbeat do momento). Não se inventa: a app mostra só 2 números.
    'online_min', NULL,
    'dias', (SELECT jsonb_agg(jsonb_build_object(
               'dia', to_char(d.dia, 'YYYY-MM-DD'),
               'rotulo', (ARRAY['seg','ter','qua','qui','sex','sáb','dom'])[extract(isodow FROM d.dia)::int],
               'total_cents', d.cents, 'trabalhos', d.n) ORDER BY d.dia) FROM dias d),
    'por_papel', COALESCE((SELECT jsonb_agg(jsonb_build_object(
               'papel', p.papel, 'titulo', p.titulo,
               'total_cents', COALESCE((SELECT sum(x.cents) FROM trab x WHERE x.papel = p.papel), 0),
               'trabalhos', (SELECT count(*) FROM trab x WHERE x.papel = p.papel AND x.conta_trabalho))
               ORDER BY p.ord) FROM papeis p), '[]'::jsonb),
    'lista', COALESCE((SELECT jsonb_agg(jsonb_build_object(
               'papel', x.papel,
               'quando_txt', to_char(x.quando AT TIME ZONE 'Europe/Lisbon', 'DD/MM HH24:MI'),
               'dia', to_char(x.quando AT TIME ZONE 'Europe/Lisbon', 'YYYY-MM-DD'),
               'descricao', left(x.descricao, 80),
               'ganhou_cents', x.cents, 'tokens', x.tokens,
               'recebeu_em_mao_cents', x.em_mao) ORDER BY x.quando DESC) FROM trab x), '[]'::jsonb),
    'bora_mbway', public.bora_mbway_para_cobranca()
  ) INTO v_out;
  RETURN v_out;
END
$function$;

-- PARTE 1 de 2 da migração acerto_sem_teste_e_empresa_aberta (missão acerto-sem-teste-2026-12-04).
-- A bora-tranca recusou gravar isto em supabase/migrations/ ("migration que toca
-- tokens/wallet/pagamentos/ledger"). Não se contornou: fica aqui. Quem fechar copia as duas
-- partes, por ordem, para supabase/migrations/<versão>_acerto_sem_teste_e_empresa_aberta.sql.
--
-- Autorização do Danilo (Claude.ai, 04/12 19:25 e 19:29): "o pedido que foi teste também,
-- pode apagar" e "antes da empresa estar aberta não tem que aparecer nada; só da empresa
-- quando abriu para a frente".
--
-- BLOCO 1 — o acerto semanal deixa de contar pedidos de teste (is_test_order = true).
--   compute_driver_settlement: as DUAS consultas a public.orders ganham
--   AND NOT COALESCE(is_test_order, false). Nada mais muda na função.
--   list_driver_orders_in_week e as listas de talões do extrato filtram igual.
--   order_cash_in_hand é por pedido (não soma nada): fica como está.
--
-- BLOCO 2 — nada de antes da empresa (Danilo Fulfaro da Silva - Unipessoal Lda, 09/10/2026).
--   platform_settings.empresa_aberta_em = '2026-10-09' e public.empresa_aberta_em().
--   Só leitura e apresentação. Nenhuma linha antiga é apagada ou alterada; o fecho semanal
--   e os pagamentos não mudam.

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

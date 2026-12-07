-- Aplicada em produção a 2026-12-05; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Origem: .claude/.ai/missoes/acerto-sem-teste-2026-12-04/PROPOSTA-2-admin-e-ganhos.sql (igual ao de produção ignorando comentários e espaços).
-- PARTE 2 de 2 da migração acerto_sem_teste_e_empresa_aberta (missão acerto-sem-teste-2026-12-04).
-- A PARTE 1 (PROPOSTA-1-acerto-e-extrato.sql) tem de correr antes: cria public.empresa_aberta_em().
--
-- admin_extrato_dono: o período nunca começa antes da abertura da empresa; as listas
--   "A Bora deve" / "Devem à Bora" escondem acertos, talões e corridas de antes; talões de
--   pedidos de teste saem. Devolve 'empresa_aberta_em' para o painel mostrar a linha.
-- meus_ganhos_semana: a semana mais antiga é a de 05/10/2026 (a da abertura); dentro dela
--   só conta o que é de 09/10 em diante. Devolve 'tem_semana_anterior' e 'empresa_aberta_em'.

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

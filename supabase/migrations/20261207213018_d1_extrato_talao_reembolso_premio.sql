-- 07/12/2026 · missão fecho-tudo-2026-12-07 · BLOCO D1 (dinheiro com erro, autorizado pelo Danilo
-- a 07/12/2026 20:55: "corrigir contas erradas", sem mudar preços nem comissões).
--
-- ERRO (e2e_log compra-estafeta-legivel-04-12, passo C3): na lista "a Bora deve-lhe" do
-- extrato_prestador e na lista "bora_deve" do admin_extrato_dono, a linha "Talão por reembolsar"
-- usava rc.driver_typed_total_cents (o talão inteiro). Num pedido A DINHEIRO com prémio do
-- check-in, o finalizar grava reimbursement_amount_cents = só o custo do prémio (o resto o
-- estafeta já recebeu do cliente em mão). Resultado: o extrato mostrava o talão inteiro a receber.
-- CONSERTO: COALESCE(rc.reimbursement_amount_cents, rc.driver_typed_total_cents), a MESMA conta de
-- order_driver_reimbursement, admin_pendencias_operacao e da lista "taloes" do próprio extrato.
-- Em MB WAY/cartão os dois valores são iguais: nada muda.
--
-- Antes: extrato_prestador md5 1bb215bd0a6935523f705f7d41a9789e,
--        admin_extrato_dono  md5 10364ce6cb023dc865fc27adee0a2bb0
--        (cópias em supabase/backups_funcoes/20261207_*_antes_md5_*.sql).
-- Só CREATE OR REPLACE, com o resto do corpo letra a letra igual.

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
  v_empresa    timestamptz := public.empresa_aberta_em();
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
  v_db         numeric;
  v_tvde       numeric;
  v_tvde_fora  integer := 0;
  v_vida_e     integer;
  v_vida_c     integer;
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

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'id', s.id, 'semana', to_char(s.week_start_at AT TIME ZONE 'Europe/Lisbon', 'DD/MM') || '–' || to_char(s.week_end_at AT TIME ZONE 'Europe/Lisbon', 'DD/MM'),
           'week_start', s.week_start_at, 'entregas', s.total_deliveries,
           'ganhos_cents', ROUND(s.total_earnings * 100)::int,
           'cash_recebido_cents', ROUND(COALESCE(s.total_cash_received, 0) * 100)::int,
           'tokens_cents', ROUND(COALESCE(s.tokens_converted_value, 0) * 100)::int,
           'liquido_cents', ROUND(s.net_balance * 100)::int,
           'parcelas', public.driver_settlement_parcelas(s.total_deliveries, s.total_earnings, s.tvde_rides_count, s.tvde_earnings,
                                                         s.total_reimbursements, s.tokens_converted_value, s.total_cash_received, s.pago_loja_na_recolha, COALESCE(s.bonus_meta, 0)),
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

  BEGIN
    v_semana := public._prestador_semana_em_curso(v_uid);
  EXCEPTION WHEN OTHERS THEN
    v_semana := jsonb_build_object('erro', 'previsao_indisponivel', 'detalhe', SQLERRM);
  END;
  IF v_semana ? 'net_balance' THEN
    v_semana := v_semana || jsonb_build_object('parcelas', public.driver_settlement_parcelas(
      (v_semana->>'total_deliveries')::int, (v_semana->>'total_earnings')::numeric,
      (v_semana->>'tvde_rides_count')::int, (v_semana->>'tvde_earnings')::numeric,
      (v_semana->>'total_reimbursements')::numeric, (v_semana->>'tokens_converted_value')::numeric,
      (v_semana->>'total_cash_received')::numeric, 0, COALESCE((v_semana->>'bonus_meta')::numeric, 0)));
  END IF;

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

  FOR v_r IN SELECT s.* FROM public.driver_weekly_settlements s
            WHERE s.driver_id = v_uid AND s.status NOT IN ('paid','received') AND s.net_balance <> 0
              AND s.week_end_at >= v_empresa
            ORDER BY s.week_start_at LOOP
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
  FOR v_r IN SELECT rc.id, COALESCE(rc.reimbursement_amount_cents, rc.driver_typed_total_cents) AS valor_cents, rc.order_id FROM public.order_receipts_v2 rc JOIN public.orders o ON o.id = rc.order_id
            WHERE o.assigned_driver_id = v_uid::text AND rc.reimbursement_status = 'pending_admin'
              AND NOT COALESCE(o.is_test_order, false) AND rc.created_at >= v_empresa LOOP
    v_linhas_lhe := v_linhas_lhe || jsonb_build_object('nome', 'Talão por reembolsar (pedido ' || left(v_r.order_id, 8) || ')', 'valor_cents', v_r.valor_cents, 'origem', 'talao', 'ref_id', v_r.id);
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
  v_empresa timestamptz := public.empresa_aberta_em();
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
    SELECT 'talao', o.assigned_driver_id, d.name, COALESCE(rc.reimbursement_amount_cents, rc.driver_typed_total_cents),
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
    'descontos_checkin', public._checkin_descontos_resumo(v_de, v_ate)
  );
END;
$function$;

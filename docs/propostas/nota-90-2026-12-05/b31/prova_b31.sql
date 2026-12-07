-- B31 · simulação de UMA SEMANA (30/11–06/12/2026) com as duas PROPOSTAS aplicadas.
-- Tudo dentro de BEGIN … ROLLBACK: nada fica gravado. Cada conta foi feita à mão primeiro
-- (DINHEIRO.md) e aqui só se confere. Qualquer diferença -> 'FALHOU' e a transação pára.
\set ON_ERROR_STOP 1
BEGIN;

CREATE FUNCTION pg_temp.conferir(p_nome text, p_obtido anyelement, p_esperado anyelement) RETURNS void
LANGUAGE plpgsql AS $$
BEGIN
  IF p_obtido IS DISTINCT FROM p_esperado THEN
    RAISE EXCEPTION 'FALHOU %: obtido=% esperado=%', p_nome, p_obtido, p_esperado;
  END IF;
  RAISE NOTICE 'ok  %: %', p_nome, p_obtido;
END $$;

SELECT set_config('prova.demo', 'eeeeeeee-0000-4000-8000-00000000000e', true);

-- ── 1. Interruptor DESLIGADO (como nasce): o acerto é IGUAL ao de antes das propostas ──
DO $$
DECLARE r record; v jsonb; n int := 0;
BEGIN
  PERFORM pg_temp.conferir('interruptor nasce desligado',
    (SELECT value FROM platform_settings WHERE key = 'feature_metas_semana'), 'false'::jsonb);
  FOR r IN SELECT * FROM prova_antes LOOP
    v := public.compute_driver_settlement(r.uid, '2026-11-30 12:00+00', false) - 'settlement_id';
    IF (v - 'bonus_meta') IS DISTINCT FROM r.r OR (v->>'bonus_meta')::numeric <> 0 THEN
      RAISE EXCEPTION 'FALHOU desligado muda o acerto de %: antes=% depois=%', r.uid, r.r, v;
    END IF;
    n := n + 1;
  END LOOP;
  PERFORM pg_temp.conferir('estafetas com acerto igual ao de antes (desligado)', n, 8);
END $$;

-- Relógio da prova: "agora" vem da GUC prova.agora (só dentro deste ROLLBACK). É a única
-- coisa trocada nas PROPOSTAS; tudo o resto corre tal e qual.
CREATE OR REPLACE FUNCTION public._metas_semana_semana_em_curso()
RETURNS timestamptz LANGUAGE sql STABLE SET search_path TO 'public', 'pg_temp' AS
$$ SELECT b.week_start FROM public.driver_settlement_week_bounds(current_setting('prova.agora')::timestamptz) b $$;

-- ── 1b. Correção do revisor (bónus retroativo sem dono) ─────────────────────────────
-- "Agora" = quarta 09/12/2026: a semana 30/11–06/12 JÁ PASSOU e nunca teve metas.
-- Liga-se o interruptor e abre-se no painel o acerto dessa semana: bónus tem de ser 0.
SAVEPOINT revisor;
SELECT set_config('prova.agora', '2026-12-09 12:00+00', true);
-- compute_driver_settlement (verbatim) só deixa outro utilizador recalcular se for admin em auth.users.
INSERT INTO auth.users (id, raw_app_meta_data) VALUES ('adadadad-0000-4000-8000-0000000000ad', '{"role":"admin"}');
SELECT set_config('request.jwt.claim.sub', 'adadadad-0000-4000-8000-0000000000ad', true),
       set_config('prova.admin', '1', true);
DO $$
DECLARE r record; v jsonb; n int := 0; lista jsonb;
BEGIN
  PERFORM pg_temp.conferir('revisor: ligar pelo painel',
    (public.admin_metas_semana_configurar(true, NULL)->>'ok')::boolean, true);
  PERFORM pg_temp.conferir('revisor: ligar congelou SÓ a semana em curso (07/12)',
    (SELECT string_agg(to_char(week_start_at AT TIME ZONE 'Europe/Lisbon', 'DD/MM'), ',') FROM metas_semana_semanas), '07/12');
  PERFORM pg_temp.conferir('revisor: semana 30/11 passada sem linha -> sem config',
    public._metas_semana_config_da_semana('2026-11-30 12:00+00'), NULL::jsonb);
  PERFORM pg_temp.conferir('revisor: congelar semana passada não grava',
    public._metas_semana_congelar('2026-11-30 12:00+00', 'prova'), NULL::jsonb);
  PERFORM pg_temp.conferir('revisor: congelar semana futura não grava',
    public._metas_semana_congelar('2026-12-16 12:00+00', 'prova'), NULL::jsonb);
  PERFORM pg_temp.conferir('revisor: continua só 1 semana congelada',
    (SELECT count(*) FROM metas_semana_semanas)::int, 1);

  -- Caminho real do painel: admin_list_settlements_for_week (cópia verbatim da produção)
  -- recalcula e GRAVA (persist=true) o acerto de cada estafeta da semana escolhida.
  lista := public.admin_list_settlements_for_week('2026-11-30 12:00+00');
  FOR r IN SELECT * FROM prova_antes WHERE uid::text <> current_setting('prova.demo') LOOP
    PERFORM pg_temp.conferir('revisor: semana passada, bónus de ' || r.uid,
      public.metas_semana_bonus_estafeta(r.uid, '2026-11-30 12:00+00'), 0::numeric);
    PERFORM pg_temp.conferir('revisor: linha gravada bonus_meta=0 de ' || r.uid,
      (SELECT bonus_meta FROM driver_weekly_settlements WHERE driver_id = r.uid), 0::numeric);
    PERFORM pg_temp.conferir('revisor: líquido gravado = antes (sem bónus) de ' || r.uid,
      (SELECT net_balance FROM driver_weekly_settlements WHERE driver_id = r.uid), (r.r->>'net_balance')::numeric);
    n := n + 1;
  END LOOP;
  PERFORM pg_temp.conferir('revisor: estafetas conferidos (demo fora)', n, 7);
  PERFORM pg_temp.conferir('revisor: A no painel continua 88,00 (não 100,00)',
    (SELECT (x->>'net_balance')::numeric FROM jsonb_array_elements(lista->'settlements') x
      WHERE x->>'driver_id' = 'aaaaaaaa-0000-4000-8000-00000000000a'), 88::numeric);

  -- A barra de uma semana passada também não promete nada nem congela.
  PERFORM set_config('request.jwt.claim.sub', 'aaaaaaaa-0000-4000-8000-00000000000a', true);
  PERFORM pg_temp.conferir('revisor: barra da semana passada desligada',
    (public.metas_semana_meu_progresso('2026-11-30 12:00+00')->>'ligado')::boolean, false);
  PERFORM pg_temp.conferir('revisor: barra não congelou a semana passada',
    (SELECT count(*) FROM metas_semana_semanas)::int, 1);
END $$;
ROLLBACK TO SAVEPOINT revisor;

-- ── 1c. Correção do revisor (valores mudados a meio da semana / desligar sem congelar) ──
-- "Agora" = quarta 02/12/2026 (semana 30/11 em curso). O interruptor está LIGADO mas a
-- semana ainda NÃO está congelada (ligado numa semana anterior e ninguém abriu a barra).
SAVEPOINT meio_semana;
SELECT set_config('prova.agora', '2026-12-02 12:00+00', true);
SELECT set_config('request.jwt.claim.sub', 'adadadad-0000-4000-8000-0000000000ad', true),
       set_config('prova.admin', '1', true);
UPDATE platform_settings SET value = 'true'::jsonb WHERE key = 'feature_metas_semana';
DO $$ BEGIN
  PERFORM pg_temp.conferir('meio da semana: ainda sem semana congelada',
    (SELECT count(*) FROM metas_semana_semanas)::int, 0);
  PERFORM pg_temp.conferir('mudar valores sem motivo é recusado',
    public.admin_metas_semana_configurar(NULL, '{"degraus":[{"entregas":10,"bonus_eur":3}],"teto_semana_eur":20}')->>'error',
    'motivo_obrigatorio');
  PERFORM pg_temp.conferir('motivo curto (só espaços) é recusado',
    public.admin_metas_semana_configurar(NULL, '{"degraus":[{"entregas":10,"bonus_eur":3}],"teto_semana_eur":20}', '   ')->>'error',
    'motivo_obrigatorio');
  PERFORM pg_temp.conferir('recusa sem motivo não congelou nem mudou nada',
    (SELECT count(*) FROM metas_semana_semanas)::int * 10
      + (SELECT count(*) FROM platform_settings WHERE key = 'metas_semana_config'
           AND value = '{"degraus":[{"entregas":15,"bonus_eur":5},{"entregas":30,"bonus_eur":7}],"teto_semana_eur":50}'::jsonb)::int, 1);
  PERFORM pg_temp.conferir('mudar valores com motivo',
    (public.admin_metas_semana_configurar(NULL, '{"degraus":[{"entregas":10,"bonus_eur":3}],"teto_semana_eur":20}',
       'teste do revisor')->>'ok')::boolean, true);
  PERFORM pg_temp.conferir('a semana em curso ficou congelada com os valores de ANTES',
    (SELECT config FROM metas_semana_semanas WHERE week_start_at = '2026-11-30 00:00+00'),
    '{"degraus":[{"entregas":15,"bonus_eur":5},{"entregas":30,"bonus_eur":7}],"teto_semana_eur":50}'::jsonb);
  PERFORM pg_temp.conferir('os valores novos ficaram gravados (valem para a semana seguinte)',
    (SELECT value FROM platform_settings WHERE key = 'metas_semana_config'),
    '{"degraus":[{"entregas":10,"bonus_eur":3}],"teto_semana_eur":20}'::jsonb);
  PERFORM pg_temp.conferir('A continua com 12 nesta semana (valores antigos)',
    public.metas_semana_bonus_estafeta('aaaaaaaa-0000-4000-8000-00000000000a', '2026-11-30 12:00+00'), 12.00);
  PERFORM pg_temp.conferir('motivo ficou no admin_audit_log',
    (SELECT details->>'motivo' FROM admin_audit_log WHERE action = 'metas_semana_configurar'
      ORDER BY created_at DESC LIMIT 1), 'teste do revisor');
END $$;
ROLLBACK TO SAVEPOINT meio_semana;

SAVEPOINT desligar_meio;
-- (o ROLLBACK TO SAVEPOINT desfaz também os set_config: repor relógio e sessão de admin)
SELECT set_config('prova.agora', '2026-12-02 12:00+00', true);
SELECT set_config('request.jwt.claim.sub', 'adadadad-0000-4000-8000-0000000000ad', true),
       set_config('prova.admin', '1', true);
UPDATE platform_settings SET value = 'true'::jsonb WHERE key = 'feature_metas_semana';
DO $$ BEGIN
  PERFORM pg_temp.conferir('desligar pelo painel (sem ninguém ter aberto a barra)',
    (public.admin_metas_semana_configurar(false, NULL)->>'ok')::boolean, true);
  PERFORM pg_temp.conferir('desligar congelou antes a semana em curso',
    (SELECT config FROM metas_semana_semanas WHERE week_start_at = '2026-11-30 00:00+00'),
    '{"degraus":[{"entregas":15,"bonus_eur":5},{"entregas":30,"bonus_eur":7}],"teto_semana_eur":50}'::jsonb);
  PERFORM pg_temp.conferir('desligado a meio: A continua com 12 nesta semana',
    public.metas_semana_bonus_estafeta('aaaaaaaa-0000-4000-8000-00000000000a', '2026-11-30 12:00+00'), 12.00);
  PERFORM pg_temp.conferir('desligar com o interruptor já desligado não congela nada',
    (public.admin_metas_semana_configurar(false, NULL)->>'ok')::boolean
      AND (SELECT count(*) FROM metas_semana_semanas) = 1, true);
END $$;
ROLLBACK TO SAVEPOINT desligar_meio;
SELECT set_config('request.jwt.claim.sub', '', true), set_config('prova.admin', '', true);

-- ── 2. Liga o interruptor (pelo caminho do painel, como admin) ──────────────────────
-- "Agora" = quarta 02/12/2026: a semana 30/11–06/12 é a semana EM CURSO.
SELECT set_config('prova.agora', '2026-12-02 12:00+00', true);
SELECT set_config('request.jwt.claim.sub', 'adadadad-0000-4000-8000-0000000000ad', true),
       set_config('prova.admin', '1', true);
DO $$ BEGIN
  PERFORM pg_temp.conferir('config inválida recusada (degraus a descer)',
    public.admin_metas_semana_configurar(NULL, '{"degraus":[{"entregas":30,"bonus_eur":7},{"entregas":15,"bonus_eur":5}],"teto_semana_eur":50}')->>'error',
    'config_invalida');
  PERFORM pg_temp.conferir('config inválida recusada (bónus negativo)',
    public.admin_metas_semana_configurar(NULL, '{"degraus":[{"entregas":15,"bonus_eur":-5}],"teto_semana_eur":50}')->>'error',
    'config_invalida');
  PERFORM pg_temp.conferir('ligar pelo painel',
    (public.admin_metas_semana_configurar(true, NULL)->>'ok')::boolean, true);
  PERFORM pg_temp.conferir('ligar ficou auditado',
    (SELECT count(*) FROM admin_audit_log WHERE action = 'metas_semana_configurar')::int, 1);
  PERFORM pg_temp.conferir('ligar congelou a semana em curso (30/11) com 15=5, 30=+7, teto 50',
    (SELECT config FROM metas_semana_semanas WHERE week_start_at = '2026-11-30 00:00+00'),
    '{"degraus":[{"entregas":15,"bonus_eur":5},{"entregas":30,"bonus_eur":7}],"teto_semana_eur":50}'::jsonb);
END $$;
SELECT set_config('request.jwt.claim.sub', '', true), set_config('prova.admin', '', true);

-- ── 3. A atribuição da semana, degrau a degrau, por ordem de chegada ────────────────
\echo '  quem chegou a cada degrau (ordem de chegada; teto 50,00 €):'
SELECT '  ' || rpad(d.name, 11) || ' degrau ' || a.degrau || ' (' || a.entregas_necessarias || ') às '
       || to_char(a.atingido_em AT TIME ZONE 'Europe/Lisbon', 'Dy DD/MM HH24:MI') || '  bónus ' || a.bonus_eur
       || '  pago ' || a.pago_eur || CASE WHEN a.cortado THEN '  (CORTADO pelo teto)' ELSE '' END AS linha
  FROM public._metas_semana_atribuicao('2026-11-30 12:00+00',
         public._metas_semana_config_da_semana('2026-11-30 12:00+00')) a
  JOIN drivers d ON d.user_id = a.driver_id
 ORDER BY a.atingido_em, a.degrau;

DO $$
DECLARE
  esperado jsonb := '{"aaaaaaaa-0000-4000-8000-00000000000a":12,"bbbbbbbb-0000-4000-8000-00000000000b":5,
                      "cccccccc-0000-4000-8000-00000000000c":0,"dddddddd-0000-4000-8000-00000000000d":12,
                      "ffffffff-0000-4000-8000-00000000000f":12,"99999999-0000-4000-8000-000000000009":9,
                      "88888888-0000-4000-8000-000000000008":0,"eeeeeeee-0000-4000-8000-00000000000e":0}';
  k text; total numeric := 0; b numeric;
BEGIN
  FOR k IN SELECT jsonb_object_keys(esperado) LOOP
    b := public.metas_semana_bonus_estafeta(k::uuid, '2026-11-30 12:00+00');
    PERFORM pg_temp.conferir('bónus ' || (SELECT name FROM drivers WHERE user_id = k::uuid), b, (esperado->>k)::numeric);
    total := total + b;
  END LOOP;
  PERFORM pg_temp.conferir('total pago a todos = teto', total, 50.00);
  PERFORM pg_temp.conferir('G: 2.º degrau cortado (recebe só o que sobra)',
    (SELECT pago_eur FROM public._metas_semana_atribuicao('2026-11-30 12:00+00', public._metas_semana_config_da_semana('2026-11-30 12:00+00'))
      WHERE driver_id = '99999999-0000-4000-8000-000000000009' AND degrau = 2), 4.00);
END $$;

-- ── 4. O acerto de cada estafeta com o bónus ──────────────────────────────────────
DO $$
DECLARE
  esperado jsonb := '{"aaaaaaaa-0000-4000-8000-00000000000a":[32,128,40,12,100],
                      "bbbbbbbb-0000-4000-8000-00000000000b":[16,64,0,5,69],
                      "cccccccc-0000-4000-8000-00000000000c":[14,56,0,0,56],
                      "dddddddd-0000-4000-8000-00000000000d":[31,124,0,12,136],
                      "ffffffff-0000-4000-8000-00000000000f":[30,120,0,12,132],
                      "99999999-0000-4000-8000-000000000009":[30,120,0,9,129],
                      "88888888-0000-4000-8000-000000000008":[15,60,0,0,60]}';
  k text; v jsonb; e jsonb; antes jsonb;
BEGIN
  FOR k IN SELECT jsonb_object_keys(esperado) LOOP
    e := esperado->k;
    v := public.compute_driver_settlement(k::uuid, '2026-11-30 12:00+00', false);
    SELECT r INTO antes FROM prova_antes WHERE uid = k::uuid;
    PERFORM pg_temp.conferir('acerto ' || k || ' entregas', (v->>'total_deliveries')::int, (e->>0)::int);
    PERFORM pg_temp.conferir('acerto ' || k || ' ganhos (sem bónus, igual a antes)', (v->>'total_earnings')::numeric, (antes->>'total_earnings')::numeric);
    PERFORM pg_temp.conferir('acerto ' || k || ' ganhos = ' || (e->>1), (v->>'total_earnings')::numeric, (e->>1)::numeric);
    PERFORM pg_temp.conferir('acerto ' || k || ' dinheiro em mão', (v->>'total_cash_received')::numeric, (e->>2)::numeric);
    PERFORM pg_temp.conferir('acerto ' || k || ' bónus meta', (v->>'bonus_meta')::numeric, (e->>3)::numeric);
    PERFORM pg_temp.conferir('acerto ' || k || ' líquido = antes + bónus',
      (v->>'net_balance')::numeric, (antes->>'net_balance')::numeric + (e->>3)::numeric);
    PERFORM pg_temp.conferir('acerto ' || k || ' líquido = ' || (e->>4), (v->>'net_balance')::numeric, (e->>4)::numeric);
  END LOOP;
END $$;

-- ── 5. A barra do estafeta (metas_semana_meu_progresso) ───────────────────────────
DO $$
DECLARE v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', 'aaaaaaaa-0000-4000-8000-00000000000a', true);
  v := public.metas_semana_meu_progresso('2026-11-30 12:00+00');
  RAISE NOTICE 'barra A: %', v;
  PERFORM pg_temp.conferir('barra A entregas', (v->>'entregas')::int, 32);
  PERFORM pg_temp.conferir('barra A bónus ganho (cêntimos)', (v->>'bonus_ganho_cents')::int, 1200);
  PERFORM pg_temp.conferir('barra A sem próximo degrau', v->'proximo', 'null'::jsonb);
  PERFORM pg_temp.conferir('barra A teto esgotado', (v->>'teto_esgotado')::boolean, true);

  PERFORM set_config('request.jwt.claim.sub', 'cccccccc-0000-4000-8000-00000000000c', true);
  v := public.metas_semana_meu_progresso('2026-11-30 12:00+00');
  RAISE NOTICE 'barra C: %', v;
  PERFORM pg_temp.conferir('barra C faltam', (v->'proximo'->>'faltam')::int, 1);
  PERFORM pg_temp.conferir('barra C próximo bónus', (v->'proximo'->>'bonus_cents')::int, 500);

  PERFORM set_config('request.jwt.claim.sub', '88888888-0000-4000-8000-000000000008', true);
  v := public.metas_semana_meu_progresso('2026-11-30 12:00+00');
  PERFORM pg_temp.conferir('barra H 1.º degrau atingido mas cortado',
    (v->'degraus'->0->>'atingido')::boolean AND (v->'degraus'->0->>'cortado')::boolean
      AND (v->'degraus'->0->>'pago_cents')::int = 0, true);

  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM pg_temp.conferir('barra sem sessão recusa', public.metas_semana_meu_progresso('2026-11-30 12:00+00')->>'error', 'auth_required');
END $$;

-- ── 6. Semana congelada: desligar a meio NÃO tira o bónus prometido; mudar valores só na seguinte ──
DO $$
BEGIN
  PERFORM public._metas_semana_congelar('2026-11-30 12:00+00', 'prova');
  PERFORM pg_temp.conferir('semana congelada', (SELECT count(*) FROM metas_semana_semanas)::int, 1);
  UPDATE platform_settings SET value = 'false'::jsonb WHERE key = 'feature_metas_semana';
  UPDATE platform_settings SET value = '{"degraus":[{"entregas":10,"bonus_eur":3}],"teto_semana_eur":20}'::jsonb
   WHERE key = 'metas_semana_config';
  PERFORM pg_temp.conferir('desligado depois de congelar: A continua com 12',
    public.metas_semana_bonus_estafeta('aaaaaaaa-0000-4000-8000-00000000000a', '2026-11-30 12:00+00'), 12.00);
  PERFORM pg_temp.conferir('semana seguinte sem linha e desligado: 0',
    public.metas_semana_bonus_estafeta('aaaaaaaa-0000-4000-8000-00000000000a', '2026-12-07 12:00+00'), 0::numeric);
  PERFORM pg_temp.conferir('congelar desligado não cria semana nova',
    public._metas_semana_congelar('2026-12-07 12:00+00', 'prova'), NULL::jsonb);
END $$;

-- ── 7. Fecho da semana: a linha do acerto grava o bónus; recibos com a linha "Bónus meta" ──
DO $$
DECLARE v jsonb; s record; parc jsonb; soma int; ex jsonb; wc jsonb;
BEGIN
  v := public.compute_driver_settlement('aaaaaaaa-0000-4000-8000-00000000000a', '2026-11-30 12:00+00', true);
  SELECT * INTO s FROM driver_weekly_settlements WHERE driver_id = 'aaaaaaaa-0000-4000-8000-00000000000a';
  PERFORM pg_temp.conferir('linha do acerto: bonus_meta', s.bonus_meta, 12.00);
  PERFORM pg_temp.conferir('linha do acerto: net_balance', s.net_balance, 100.00);
  PERFORM pg_temp.conferir('linha do acerto: sentido', s.direction, 'bora_pays_driver');

  parc := public.driver_settlement_parcelas(s.total_deliveries, s.total_earnings, s.tvde_rides_count, s.tvde_earnings,
            s.total_reimbursements, s.tokens_converted_value, s.total_cash_received, s.pago_loja_na_recolha, s.bonus_meta);
  RAISE NOTICE 'parcelas A: %', parc;
  PERFORM pg_temp.conferir('parcelas A pela ordem', (SELECT string_agg(e->>'label', ' | ' ORDER BY o) FROM jsonb_array_elements(parc) WITH ORDINALITY t(e, o)),
    'Entregas | Bónus meta | Dinheiro que recebeu em mão (devolve à Bora)');
  SELECT sum((e->>'value_cents')::int) INTO soma FROM jsonb_array_elements(parc) e;
  PERFORM pg_temp.conferir('soma das parcelas = líquido (cêntimos)', soma, 10000);
  PERFORM pg_temp.conferir('sem bónus a sobrecarga de 9 = a de 8',
    public.driver_settlement_parcelas(32, 128, 0, 0, 0, 0, 40, 0, 0), public.driver_settlement_parcelas(32, 128, 0, 0, 0, 0, 40, 0));

  ex := public.extrato_prestador(4, 'aaaaaaaa-0000-4000-8000-00000000000a');
  PERFORM pg_temp.conferir('extrato (app): acerto fechado tem "Bónus meta" 1200',
    (SELECT (e->>'value_cents')::int FROM jsonb_array_elements(ex->'acertos'->0->'parcelas') e WHERE e->>'label' = 'Bónus meta'), 1200);
  PERFORM pg_temp.conferir('extrato (app): semana em curso tem parcelas',
    jsonb_typeof(ex->'semana_em_curso'->'parcelas'), 'array');

  wc := public.weekly_closeout_compile('2026-11-30');
  PERFORM pg_temp.conferir('comprovativo por email tem "Bónus meta" 1200',
    (SELECT (p->>'value_cents')::int FROM jsonb_array_elements(wc) x, jsonb_array_elements(x->'breakdown') p
      WHERE x->>'subject_id' = 'aaaaaaaa-0000-4000-8000-00000000000a' AND p->>'label' = 'Bónus meta'), 1200);

  -- Linha já PAGA não é reescrita (regra que já existia; o bónus não a fura).
  UPDATE driver_weekly_settlements SET status = 'paid', net_balance = 88, bonus_meta = 0
   WHERE driver_id = 'aaaaaaaa-0000-4000-8000-00000000000a';
  PERFORM public.compute_driver_settlement('aaaaaaaa-0000-4000-8000-00000000000a', '2026-11-30 12:00+00', true);
  PERFORM pg_temp.conferir('linha paga fica como estava',
    (SELECT net_balance FROM driver_weekly_settlements WHERE driver_id = 'aaaaaaaa-0000-4000-8000-00000000000a'), 88::numeric);
END $$;

-- ── 8. Painel admin e portas fechadas ────────────────────────────────────────────
DO $$
DECLARE v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', 'aaaaaaaa-0000-4000-8000-00000000000a', true);
  PERFORM pg_temp.conferir('painel recusa quem não é admin', public.admin_metas_semana_painel('2026-11-30 12:00+00')->>'error', 'forbidden');
  PERFORM pg_temp.conferir('configurar recusa quem não é admin', public.admin_metas_semana_configurar(true, NULL)->>'error', 'forbidden');
  PERFORM set_config('request.jwt.claim.sub', 'adadadad-0000-4000-8000-0000000000ad', true);
  PERFORM set_config('prova.admin', '1', true);
  v := public.admin_metas_semana_painel('2026-11-30 12:00+00');
  PERFORM pg_temp.conferir('painel: usado', (v->>'usado_cents')::int, 5000);
  PERFORM pg_temp.conferir('painel: teto', (v->>'teto_cents')::int, 5000);
  PERFORM pg_temp.conferir('painel: semana congelada', (v->>'semana_congelada')::boolean, true);
  PERFORM pg_temp.conferir('painel: estafetas (demo fora)', jsonb_array_length(v->'estafetas'), 7);
  PERFORM pg_temp.conferir('painel: 1.ª linha (A, 32 entregas, 1200)',
    (v->'estafetas'->0->>'entregas')::int * 100000 + (v->'estafetas'->0->>'bonus_cents')::int, 3201200);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM set_config('prova.admin', '', true);

  PERFORM pg_temp.conferir('anon não chama o bónus por estafeta',
    has_function_privilege('anon', 'public.metas_semana_bonus_estafeta(uuid,timestamptz)', 'EXECUTE'), false);
  PERFORM pg_temp.conferir('authenticated não chama o bónus por estafeta',
    has_function_privilege('authenticated', 'public.metas_semana_bonus_estafeta(uuid,timestamptz)', 'EXECUTE'), false);
  PERFORM pg_temp.conferir('anon não chama a barra',
    has_function_privilege('anon', 'public.metas_semana_meu_progresso(timestamptz)', 'EXECUTE'), false);
  PERFORM pg_temp.conferir('authenticated chama a barra',
    has_function_privilege('authenticated', 'public.metas_semana_meu_progresso(timestamptz)', 'EXECUTE'), true);
  PERFORM pg_temp.conferir('anon não chama as parcelas de 9 (nasce fechada)',
    has_function_privilege('anon', 'public.driver_settlement_parcelas(integer,numeric,integer,numeric,numeric,numeric,numeric,numeric,numeric)', 'EXECUTE'), false);
  PERFORM pg_temp.conferir('authenticated chama as parcelas de 9 (igual à de 8)',
    has_function_privilege('authenticated', 'public.driver_settlement_parcelas(integer,numeric,integer,numeric,numeric,numeric,numeric,numeric,numeric)', 'EXECUTE'), true);
  PERFORM pg_temp.conferir('RLS ligada em metas_semana_semanas',
    (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.metas_semana_semanas'::regclass), true);
END $$;

\echo '  PRONTO B31: semana simulada, contas certas, tudo em ROLLBACK.'
ROLLBACK;

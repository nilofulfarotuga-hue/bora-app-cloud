-- Aplicada em produção a 2026-12-07; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Origem: supabase/migrations/PROPOSTA_20261206_nota90_b31_parte1_metas_semana.sql (texto igual ao de produção).
-- =============================================================================
-- PROPOSTA (NÃO aplicada em produção) — nota-90 B31, 06/12/2026 — PARTE 1 de 2
-- METAS DA SEMANA DO ESTAFETA (DINHEIRO)
--
-- Regra (Danilo, 05/12/2026 10:02, "Eu autorizo fazer o que mexe com o dinheiro aí"):
--   15 entregas na semana = 5,00 € de bónus; 30 entregas = mais 7,00 € (12,00 € no total).
--   Teto de 50,00 € por semana para TODOS os estafetas juntos (configurável no painel).
--   Quem chega primeiro a cada degrau fica com o bónus; quando o teto acaba, o degrau que
--   o passa recebe só o que sobra e os seguintes recebem 0 (ficam marcados "cortado").
--
-- Esta PARTE 1 só CRIA coisas novas. Não toca no acerto semanal, no ledger, nos preços,
-- no despacho, nem em nenhuma função que já exista. Aplicada sozinha, ninguém recebe um
-- cêntimo a mais: o dinheiro só entra no acerto com a PARTE 2.
--
-- Sem DROP e sem REVOKE sobre nada que já exista: tudo é CREATE OR REPLACE / CREATE ... IF
-- NOT EXISTS / INSERT ... ON CONFLICT DO NOTHING; os REVOKE do fim só fecham a anon as
-- funções NOVAS deste ficheiro. Aplicar duas vezes dá o mesmo resultado.
-- O interruptor feature_metas_semana nasce DESLIGADO.
--
-- O que conta como entrega: pedido em orders com status 'delivered', delivered_at dentro da
-- semana do acerto (driver_settlement_week_bounds: segunda 00:00 a domingo 23:59:59, hora de
-- Lisboa), assigned_driver_id = user_id do estafeta (skill identidade-estafeta), NÃO é
-- pedido de teste (is_test_order) e o estafeta NÃO é de demonstração (is_demo_driver).
-- São os pedidos que o compute_driver_settlement conta como "Entregas", MENOS os dos
-- estafetas de demonstração (o acerto conta-os; as metas não lhes dão bónus).
--
-- Semana "congelada": a semana EM CURSO fica gravada em metas_semana_semanas com os degraus
-- e o teto desse momento quando, com o interruptor LIGADO, (a) um estafeta abre a barra ou
-- (b) o admin liga o interruptor no painel (admin_metas_semana_configurar(true, ...)).
-- A partir daí:
--   · desligar o interruptor a meio da semana não tira o bónus prometido nessa semana;
--   · mudar os valores no painel só vale para a semana seguinte.
-- Correção 07/12/2026 (revisor, "valores mudados a meio da semana"): com o interruptor
-- ligado, mudar valores ou desligar no painel congela PRIMEIRO a semana em curso com a config
-- de antes da mudança (mesmo que nenhum estafeta tenha aberto a barra). Mudar valores pede
-- motivo (p_motivo, mínimo 5 letras), que fica no admin_audit_log.
-- Correção 07/12/2026 (revisor, "bónus retroativo sem dono"): a config ATUAL só vale para a
-- semana EM CURSO. Uma semana passada (ou futura) só tem bónus se tiver linha congelada;
-- sem linha = 0 €, mesmo com o interruptor ligado. Assim abrir no painel os acertos de uma
-- semana antiga (admin_list_settlements_for_week, admin_corrigir_pago_loja) nunca cria bónus
-- numa semana que não começou com metas, e só a semana em curso pode ser congelada.
--
-- O que cria:
--   1. platform_settings.feature_metas_semana (false) e platform_settings.metas_semana_config.
--   2. metas_semana_semanas (RLS ligada, sem políticas: só as funções abaixo leem e escrevem).
--   3. _metas_semana_config_valida(jsonb)     -> config limpa ou NULL se inválida.
--   4. _metas_semana_semana_em_curso()        -> segunda 00:00 (Lisboa) da semana de agora.
--      _metas_semana_config_da_semana(ts)     -> config congelada / atual (só semana em curso
--                                                e interruptor ligado) / NULL.
--   5. _metas_semana_atribuicao(ts, jsonb)    -> quem chegou a cada degrau e quanto recebe.
--   6. metas_semana_bonus_estafeta(uid, ts)   -> € do bónus desse estafeta nessa semana
--                                                (é o que a PARTE 2 soma ao acerto).
--   7. metas_semana_meu_progresso(ts)         -> a barra da app do estafeta.
--   8. admin_metas_semana_painel(ts) e admin_metas_semana_configurar(bool, jsonb, text)
--      -> painel admin PT-BR (ver, ligar/desligar, editar, exportar), auditado.
-- Fechado a anon: as funções de pessoa recusam sem sessão; as de admin sem is_admin();
-- os EXECUTE vão só para authenticated (as auxiliares "_" ficam sem GRANT a ninguém).
-- =============================================================================

-- 1. Interruptor (nasce desligado) e valores ---------------------------------
INSERT INTO public.platform_settings (key, value, description, category)
VALUES ('feature_metas_semana', 'false'::jsonb,
        'Metas da semana do estafeta (B31): bónus por número de entregas na semana, pago no acerto semanal. Desligado = barra escondida e 0 € de bónus nas semanas que não começaram com metas.',
        'drivers')
ON CONFLICT (key) DO NOTHING;

INSERT INTO public.platform_settings (key, value, description, category)
VALUES ('metas_semana_config',
        '{"degraus":[{"entregas":15,"bonus_eur":5},{"entregas":30,"bonus_eur":7}],"teto_semana_eur":50}'::jsonb,
        'Metas da semana (B31): degraus (entregas -> bónus em € a somar) e teto em € por semana para todos os estafetas juntos. Mudar aqui vale a partir da semana seguinte.',
        'drivers')
ON CONFLICT (key) DO NOTHING;

-- 2. Semanas congeladas -------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.metas_semana_semanas (
  week_start_at timestamptz PRIMARY KEY,
  week_end_at   timestamptz NOT NULL,
  config        jsonb NOT NULL,
  congelada_em  timestamptz NOT NULL DEFAULT now(),
  congelada_por text
);
ALTER TABLE public.metas_semana_semanas ENABLE ROW LEVEL SECURITY;
COMMENT ON TABLE public.metas_semana_semanas IS
  'nota-90 B31: degraus e teto das metas da semana, congelados na primeira vez que a semana correu com o interruptor ligado. Só as funções metas_semana_* / admin_metas_semana_* leem e escrevem.';

-- 3. Config limpa -------------------------------------------------------------
-- Aceita só: degraus com entregas inteiras 1..500 a subir, bónus 0..100 €, no máximo 5
-- degraus; teto 0..10000 €. Qualquer coisa fora disto -> NULL (= sem metas).
CREATE OR REPLACE FUNCTION public._metas_semana_config_valida(p_config jsonb)
RETURNS jsonb
LANGUAGE plpgsql
IMMUTABLE
SET search_path TO 'public', 'pg_temp'
AS $fn$
DECLARE
  v_deg  jsonb := '[]'::jsonb;
  v_e    jsonb;
  v_n    int;
  v_b    numeric;
  v_ant  int := 0;
  v_teto numeric;
BEGIN
  IF p_config IS NULL OR jsonb_typeof(p_config) <> 'object'
     OR jsonb_typeof(p_config->'degraus') <> 'array'
     OR jsonb_array_length(p_config->'degraus') NOT BETWEEN 1 AND 5 THEN
    RETURN NULL;
  END IF;
  BEGIN
    v_teto := round((p_config->>'teto_semana_eur')::numeric, 2);
  EXCEPTION WHEN OTHERS THEN RETURN NULL;
  END;
  IF v_teto IS NULL OR v_teto < 0 OR v_teto > 10000 THEN RETURN NULL; END IF;
  FOR v_e IN SELECT e FROM jsonb_array_elements(p_config->'degraus') e LOOP
    BEGIN
      v_n := (v_e->>'entregas')::int;
      v_b := round((v_e->>'bonus_eur')::numeric, 2);
    EXCEPTION WHEN OTHERS THEN RETURN NULL;
    END;
    IF v_n IS NULL OR v_b IS NULL OR v_n < 1 OR v_n > 500 OR v_n <= v_ant
       OR v_b < 0 OR v_b > 100 THEN
      RETURN NULL;
    END IF;
    v_deg := v_deg || jsonb_build_array(jsonb_build_object('entregas', v_n, 'bonus_eur', v_b));
    v_ant := v_n;
  END LOOP;
  RETURN jsonb_build_object('degraus', v_deg, 'teto_semana_eur', v_teto);
END;
$fn$;

-- 4. Config de uma semana ------------------------------------------------------
-- Início (segunda 00:00, Lisboa) da semana em curso. Função à parte só para haver um sítio
-- único que diz "agora"; a prova local troca-a, dentro do ROLLBACK, para fingir outra data.
CREATE OR REPLACE FUNCTION public._metas_semana_semana_em_curso()
RETURNS timestamptz
LANGUAGE sql
STABLE
SET search_path TO 'public', 'pg_temp'
AS $fn$
  SELECT b.week_start FROM public.driver_settlement_week_bounds(now()) b
$fn$;

-- Linha congelada da semana; sem linha, a config atual SÓ se a semana for a em curso e o
-- interruptor estiver ligado; qualquer outra semana sem linha -> NULL (= 0 € de bónus).
CREATE OR REPLACE FUNCTION public._metas_semana_config_da_semana(p_semana timestamptz)
RETURNS jsonb
LANGUAGE sql
STABLE
SET search_path TO 'public', 'pg_temp'
AS $fn$
  SELECT COALESCE(
    (SELECT s.config FROM public.metas_semana_semanas s WHERE s.week_start_at = b.week_start),
    CASE WHEN b.week_start = public._metas_semana_semana_em_curso()
          AND COALESCE((SELECT (ps.value #>> '{}')::boolean FROM public.platform_settings ps
                         WHERE ps.key = 'feature_metas_semana'), false)
         THEN public._metas_semana_config_valida(
                (SELECT ps.value FROM public.platform_settings ps WHERE ps.key = 'metas_semana_config'))
    END)
    FROM public.driver_settlement_week_bounds(COALESCE(p_semana, public._metas_semana_semana_em_curso())) b
$fn$;

-- Congela a semana (só a semana EM CURSO, só com o interruptor ligado e a config válida).
-- Pedida para outra semana não grava nada e devolve o que essa semana já tem.
CREATE OR REPLACE FUNCTION public._metas_semana_congelar(p_semana timestamptz, p_por text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path TO 'public', 'pg_temp'
AS $fn$
DECLARE
  v_b   record;
  v_cfg jsonb;
BEGIN
  SELECT * INTO v_b FROM public.driver_settlement_week_bounds(COALESCE(p_semana, public._metas_semana_semana_em_curso()));
  IF v_b.week_start = public._metas_semana_semana_em_curso()
     AND COALESCE((SELECT (value #>> '{}')::boolean FROM public.platform_settings
                WHERE key = 'feature_metas_semana'), false) THEN
    v_cfg := public._metas_semana_config_valida(
               (SELECT value FROM public.platform_settings WHERE key = 'metas_semana_config'));
    IF v_cfg IS NOT NULL THEN
      INSERT INTO public.metas_semana_semanas (week_start_at, week_end_at, config, congelada_por)
      VALUES (v_b.week_start, v_b.week_end, v_cfg, p_por)
      ON CONFLICT (week_start_at) DO NOTHING;
    END IF;
  END IF;
  RETURN public._metas_semana_config_da_semana(v_b.week_start);
END;
$fn$;

-- 5. Atribuição da semana ------------------------------------------------------
-- Uma linha por (estafeta, degrau) que o estafeta ATINGIU. atingido_em = hora da N-ésima
-- entrega da semana. Ordem de chegada: atingido_em, depois degrau, depois user_id (empate
-- ao segundo). pago_eur = o bónus, até acabar o teto; o degrau que passa o teto recebe o
-- que sobra; os seguintes 0.
CREATE OR REPLACE FUNCTION public._metas_semana_atribuicao(p_semana timestamptz, p_config jsonb)
RETURNS TABLE (driver_id uuid, degrau int, entregas_necessarias int, bonus_eur numeric,
               atingido_em timestamptz, pago_eur numeric, cortado boolean)
LANGUAGE sql
STABLE
SET search_path TO 'public', 'pg_temp'
AS $fn$
  WITH b AS (
    SELECT * FROM public.driver_settlement_week_bounds(COALESCE(p_semana, public._metas_semana_semana_em_curso()))
  ), cfg AS (
    SELECT public._metas_semana_config_valida(p_config) AS c
  ), deg AS (
    SELECT d.ord::int AS degrau, (d.e->>'entregas')::int AS n, (d.e->>'bonus_eur')::numeric AS bonus
      FROM cfg, jsonb_array_elements(cfg.c->'degraus') WITH ORDINALITY d(e, ord)
     WHERE cfg.c IS NOT NULL
  ), ent AS (
    SELECT o.assigned_driver_id::uuid AS uid, o.delivered_at,
           row_number() OVER (PARTITION BY o.assigned_driver_id ORDER BY o.delivered_at, o.id) AS k
      FROM public.orders o, b
     WHERE o.status = 'delivered'
       AND o.delivered_at >= b.week_start
       AND o.delivered_at <= b.week_end
       AND o.assigned_driver_id ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
       AND NOT COALESCE(o.is_test_order, false)
       AND NOT public.is_demo_driver(o.assigned_driver_id)
  ), atingidos AS (
    SELECT e.uid, deg.degrau, deg.n, deg.bonus, e.delivered_at AS quando
      FROM deg JOIN ent e ON e.k = deg.n
  ), ordem AS (
    SELECT a.*,
           COALESCE(SUM(a.bonus) OVER (ORDER BY a.quando, a.degrau, a.uid
                                       ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING), 0) AS antes
      FROM atingidos a
  )
  SELECT o.uid, o.degrau, o.n, o.bonus, o.quando,
         round(GREATEST(0, LEAST(o.bonus, (SELECT (c->>'teto_semana_eur')::numeric FROM cfg) - o.antes)), 2),
         (o.antes + o.bonus) > (SELECT (c->>'teto_semana_eur')::numeric FROM cfg)
    FROM ordem o
   ORDER BY o.quando, o.degrau, o.uid
$fn$;

-- 6. Bónus de um estafeta numa semana (o que a PARTE 2 soma ao acerto) -----------
CREATE OR REPLACE FUNCTION public.metas_semana_bonus_estafeta(p_driver_id uuid, p_semana timestamptz)
RETURNS numeric
LANGUAGE sql
STABLE
SET search_path TO 'public', 'pg_temp'
AS $fn$
  SELECT COALESCE((
    SELECT round(SUM(a.pago_eur), 2)
      FROM public._metas_semana_atribuicao(p_semana, public._metas_semana_config_da_semana(p_semana)) a
     WHERE a.driver_id = p_driver_id), 0)
$fn$;

-- 7. A barra do estafeta -------------------------------------------------------
CREATE OR REPLACE FUNCTION public.metas_semana_meu_progresso(p_semana timestamptz DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $fn$
DECLARE
  v_uid      uuid := auth.uid();
  v_b        record;
  v_cfg      jsonb;
  v_entregas int;
  v_deg      jsonb;
  v_ganho    numeric;
  v_usado    numeric;
  v_teto     numeric;
  v_prox     jsonb;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'auth_required');
  END IF;
  SELECT * INTO v_b FROM public.driver_settlement_week_bounds(COALESCE(p_semana, public._metas_semana_semana_em_curso()));
  -- Só a semana em curso congela (abrir uma semana antiga nunca cria promessa nova:
  -- _metas_semana_congelar recusa qualquer outra semana).
  v_cfg := public._metas_semana_congelar(v_b.week_start, 'estafeta');
  IF v_cfg IS NULL THEN
    RETURN jsonb_build_object('ok', true, 'ligado', false);
  END IF;

  SELECT count(*) INTO v_entregas
    FROM public.orders o
   WHERE o.assigned_driver_id = v_uid::text
     AND o.status = 'delivered'
     AND o.delivered_at >= v_b.week_start AND o.delivered_at <= v_b.week_end
     AND NOT COALESCE(o.is_test_order, false)
     AND NOT public.is_demo_driver(v_uid::text);

  WITH a AS (
    SELECT * FROM public._metas_semana_atribuicao(v_b.week_start, v_cfg)
  )
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'degrau', d.ord,
           'entregas', (d.e->>'entregas')::int,
           'bonus_cents', round((d.e->>'bonus_eur')::numeric * 100)::int,
           'atingido', m.driver_id IS NOT NULL,
           'pago_cents', CASE WHEN m.driver_id IS NULL THEN 0 ELSE round(m.pago_eur * 100)::int END,
           'cortado', COALESCE(m.cortado, false)) ORDER BY d.ord), '[]'::jsonb),
         COALESCE(SUM(m.pago_eur), 0),
         (SELECT COALESCE(SUM(x.pago_eur), 0) FROM a x)
    INTO v_deg, v_ganho, v_usado
    FROM jsonb_array_elements(v_cfg->'degraus') WITH ORDINALITY d(e, ord)
    LEFT JOIN a m ON m.driver_id = v_uid AND m.degrau = d.ord;

  v_teto := (v_cfg->>'teto_semana_eur')::numeric;
  SELECT jsonb_build_object('entregas', (x->>'entregas')::int,
                            'faltam', (x->>'entregas')::int - v_entregas,
                            'bonus_cents', (x->>'bonus_cents')::int)
    INTO v_prox
    FROM jsonb_array_elements(v_deg) x
   WHERE NOT (x->>'atingido')::boolean
   ORDER BY (x->>'degrau')::int
   LIMIT 1;

  RETURN jsonb_build_object(
    'ok', true,
    'ligado', true,
    'semana_inicio', v_b.week_start,
    'semana_fim', v_b.week_end,
    'entregas', v_entregas,
    'degraus', v_deg,
    'bonus_ganho_cents', round(v_ganho * 100)::int,
    'proximo', v_prox,
    'teto_esgotado', v_usado >= v_teto);
END;
$fn$;

-- 8. Painel admin (PT-BR) ------------------------------------------------------
CREATE OR REPLACE FUNCTION public.admin_metas_semana_painel(p_semana timestamptz DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $fn$
DECLARE
  v_b       record;
  v_cfg     jsonb;
  v_congel  jsonb;
  v_lista   jsonb;
  v_usado   numeric;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
  END IF;
  SELECT * INTO v_b FROM public.driver_settlement_week_bounds(COALESCE(p_semana, public._metas_semana_semana_em_curso()));
  SELECT to_jsonb(s) INTO v_congel FROM public.metas_semana_semanas s WHERE s.week_start_at = v_b.week_start;
  v_cfg := public._metas_semana_config_da_semana(v_b.week_start);

  WITH ent AS (
    SELECT o.assigned_driver_id AS uid, count(*) AS n
      FROM public.orders o
     WHERE o.status = 'delivered'
       AND o.delivered_at >= v_b.week_start AND o.delivered_at <= v_b.week_end
       AND o.assigned_driver_id ~ '^[0-9a-f]{8}-'
       AND NOT COALESCE(o.is_test_order, false)
       AND NOT public.is_demo_driver(o.assigned_driver_id)
     GROUP BY o.assigned_driver_id
  ), a AS (
    SELECT * FROM public._metas_semana_atribuicao(v_b.week_start, v_cfg) WHERE v_cfg IS NOT NULL
  )
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'user_id', e.uid,
           'nome', COALESCE((SELECT d.name FROM public.drivers d WHERE d.user_id::text = e.uid LIMIT 1), 'Estafeta'),
           'entregas', e.n,
           'degraus_atingidos', (SELECT count(*) FROM a WHERE a.driver_id::text = e.uid),
           'bonus_cents', (SELECT COALESCE(round(SUM(a.pago_eur) * 100), 0)::int FROM a WHERE a.driver_id::text = e.uid),
           'cortado', COALESCE((SELECT bool_or(a.cortado) FROM a WHERE a.driver_id::text = e.uid), false),
           'atingiu_em', (SELECT to_char(max(a.atingido_em) AT TIME ZONE 'Europe/Lisbon', 'DD/MM HH24:MI')
                            FROM a WHERE a.driver_id::text = e.uid)
         ) ORDER BY e.n DESC, e.uid), '[]'::jsonb),
         (SELECT COALESCE(SUM(pago_eur), 0) FROM a)
    INTO v_lista, v_usado
    FROM ent e;

  RETURN jsonb_build_object(
    'ok', true,
    'ligado', COALESCE((SELECT (value #>> '{}')::boolean FROM public.platform_settings
                         WHERE key = 'feature_metas_semana'), false),
    'config_atual', (SELECT value FROM public.platform_settings WHERE key = 'metas_semana_config'),
    'config_da_semana', v_cfg,
    'semana_congelada', v_congel IS NOT NULL,
    'semana_inicio', v_b.week_start,
    'semana_fim', v_b.week_end,
    'semana_txt', to_char(v_b.week_start AT TIME ZONE 'Europe/Lisbon', 'DD/MM') || '–'
                  || to_char(v_b.week_end AT TIME ZONE 'Europe/Lisbon', 'DD/MM'),
    'teto_cents', CASE WHEN v_cfg IS NULL THEN NULL ELSE round((v_cfg->>'teto_semana_eur')::numeric * 100)::int END,
    'usado_cents', round(COALESCE(v_usado, 0) * 100)::int,
    'estafetas', v_lista);
END;
$fn$;

CREATE OR REPLACE FUNCTION public.admin_metas_semana_configurar(
  p_ligado boolean DEFAULT NULL, p_config jsonb DEFAULT NULL, p_motivo text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $fn$
DECLARE
  v_cfg    jsonb;
  v_antes  jsonb;
  v_semana jsonb;
  v_motivo text := NULLIF(btrim(COALESCE(p_motivo, '')), '');
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
  END IF;
  IF p_config IS NOT NULL THEN
    v_cfg := public._metas_semana_config_valida(p_config);
    IF v_cfg IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'error', 'config_invalida');
    END IF;
    -- Mudar valores de dinheiro pede motivo (fica no admin_audit_log).
    IF v_motivo IS NULL OR length(v_motivo) < 5 THEN
      RETURN jsonb_build_object('ok', false, 'error', 'motivo_obrigatorio');
    END IF;
  END IF;
  -- Antes de mudar valores ou desligar: se estiver LIGADO, congela a semana em curso com a
  -- config de AGORA (a de antes da mudança). Assim mudar valores só vale para a semana
  -- seguinte e desligar não tira o bónus já prometido, mesmo que nenhum estafeta tenha
  -- aberto a barra. Desligado, _metas_semana_congelar não grava nada.
  IF p_config IS NOT NULL OR p_ligado IS FALSE THEN
    v_antes := public._metas_semana_congelar(public._metas_semana_semana_em_curso(), 'painel');
  END IF;
  IF p_config IS NOT NULL THEN
    UPDATE public.platform_settings SET value = v_cfg, updated_at = now(), updated_by = auth.uid()
     WHERE key = 'metas_semana_config';
  END IF;
  IF p_ligado IS NOT NULL THEN
    UPDATE public.platform_settings SET value = to_jsonb(p_ligado), updated_at = now(), updated_by = auth.uid()
     WHERE key = 'feature_metas_semana';
  END IF;
  -- Ligar congela logo a semana em curso (com a config deste momento), para que a semana
  -- não fique sem bónus só porque nenhum estafeta abriu a barra. Semana já congelada fica
  -- como estava (mudar valores só vale para a seguinte).
  IF p_ligado IS TRUE THEN
    v_semana := public._metas_semana_congelar(public._metas_semana_semana_em_curso(), 'painel');
  END IF;
  v_semana := COALESCE(v_semana, v_antes);
  INSERT INTO public.admin_audit_log (admin_id, action, entity_type, entity_id_text, details)
  VALUES (auth.uid(), 'metas_semana_configurar', 'platform_settings', 'feature_metas_semana',
          jsonb_build_object('ligado', p_ligado, 'config', v_cfg, 'motivo', v_motivo,
                             'semana_congelada', v_semana));
  RETURN jsonb_build_object('ok', true, 'config', v_cfg, 'config_da_semana', v_semana);
END;
$fn$;

-- Fechar a anon (só funções NOVAS deste ficheiro): as auxiliares e o bónus por estafeta
-- não se chamam de fora; correm dentro das funções SECURITY DEFINER acima e do acerto.
REVOKE ALL ON FUNCTION public._metas_semana_config_valida(jsonb) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._metas_semana_semana_em_curso() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._metas_semana_config_da_semana(timestamptz) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._metas_semana_congelar(timestamptz, text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._metas_semana_atribuicao(timestamptz, jsonb) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.metas_semana_bonus_estafeta(uuid, timestamptz) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.metas_semana_meu_progresso(timestamptz) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_metas_semana_painel(timestamptz) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_metas_semana_configurar(boolean, jsonb, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.metas_semana_meu_progresso(timestamptz) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_metas_semana_painel(timestamptz) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_metas_semana_configurar(boolean, jsonb, text) TO authenticated;

-- REVERTER (não se corre; só para quem desfaz): desligar o interruptor no painel chega.
-- As funções novas e a tabela não mexem em nada enquanto a PARTE 2 não estiver aplicada.

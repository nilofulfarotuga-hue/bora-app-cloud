-- =============================================================================
-- PROPOSTA (NÃO aplicada em produção) — nota-90 B27, 06/12/2026
-- AGENDAR E MELHORES HORAS (app do estafeta + painel admin).
--
--   · O estafeta marca "vou estar online amanhã das 12 às 15" (até N dias à
--     frente, por blocos de horas inteiras, hora de Lisboa). É um compromisso
--     de intenção: NÃO liga o estafeta, NÃO mexe no despacho nem nas ofertas.
--   · O admin vê a cobertura do dia seguinte (quantos estafetas marcaram cada
--     hora, comparado com a procura média dessa hora no mesmo dia da semana) e
--     as horas sem ninguém.
--   · O estafeta vê as melhores horas (pedidos e ganho médio por hora, por dia
--     da semana) e as melhores zonas, a partir do histórico, ao lado do mapa de
--     procura que já existe (estafeta_mapa_procura, adendo 4).
--
-- Não mexe em dinheiro, preços, ganhos, despacho nem RLS de orders/wallets/ledger.
-- Só LÊ orders (como o mapa de procura) e escreve na tabela nova estafeta_agenda.
--
-- Sem DROP e sem REVOKE: tudo é CREATE ... IF NOT EXISTS / CREATE OR REPLACE /
-- INSERT ... ON CONFLICT DO NOTHING. Aplicar duas vezes dá o mesmo resultado.
-- O interruptor nasce DESLIGADO: aplicada, nada muda até o admin ligar.
--
-- Fechado a quem não tem sessão: todas as funções recusam sem auth.uid() (ou sem
-- admin, nas do painel); a tabela tem RLS ligada e nenhuma política (só as
-- funções abaixo, SECURITY DEFINER, leem e escrevem). Identidade: user_id manda
-- (drivers.user_id), nunca drivers.id.
--
-- O que cria:
--   1. platform_settings.feature_agenda_estafeta (false) e
--      platform_settings.agenda_estafeta_max_dias (7).
--   2. estafeta_agenda — as marcações (dia, hora_inicio, hora_fim, cancelado_em).
--   3. _agenda_estafeta_aprovado(uid) — estafeta aprovado, não banido, não apagado.
--   4. estafeta_agenda_marcar(dia, inicio, fim) / estafeta_agenda_cancelar(id) /
--      estafeta_agenda_minha() — app do estafeta.
--   5. estafeta_melhores_horas(dias) — gráfico das horas e zonas (só leitura).
--   6. admin_agenda_cobertura(dia) e admin_agenda_configurar(ligado, max_dias) —
--      painel admin PT-BR; configurar fica em admin_audit_log.
-- =============================================================================

-- 1. Interruptor e dias à frente -------------------------------------------------
INSERT INTO public.platform_settings (key, value, description, category)
VALUES ('feature_agenda_estafeta', 'false'::jsonb,
        'Agendar e melhores horas (estafeta): marcar "vou estar online amanhã das 12 às 15" e ver as melhores horas e zonas. Desligado = o atalho não aparece e o servidor recusa marcações novas.',
        'estafetas'),
       ('agenda_estafeta_max_dias', '7'::jsonb,
        'Agendar (estafeta): quantos dias à frente o estafeta pode marcar (1 a 14).',
        'estafetas')
ON CONFLICT (key) DO NOTHING;

-- 2. Marcações ----------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.estafeta_agenda (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id      uuid NOT NULL,
  dia          date NOT NULL,
  hora_inicio  smallint NOT NULL CHECK (hora_inicio BETWEEN 0 AND 23),
  hora_fim     smallint NOT NULL CHECK (hora_fim BETWEEN 1 AND 24),
  criado_em    timestamptz NOT NULL DEFAULT now(),
  cancelado_em timestamptz,
  CONSTRAINT estafeta_agenda_horas_certas CHECK (hora_fim > hora_inicio)
);
COMMENT ON TABLE public.estafeta_agenda IS
  'nota-90 B27: o estafeta diz quando vai estar online (dia e horas de Lisboa). Intenção, não liga nem despacha. Só as funções estafeta_agenda_* e admin_agenda_* leem e escrevem.';
CREATE INDEX IF NOT EXISTS estafeta_agenda_dia_idx ON public.estafeta_agenda (dia) WHERE cancelado_em IS NULL;
CREATE INDEX IF NOT EXISTS estafeta_agenda_user_idx ON public.estafeta_agenda (user_id, dia);
ALTER TABLE public.estafeta_agenda ENABLE ROW LEVEL SECURITY;

-- 3. Quem é estafeta ------------------------------------------------------------------
-- As três auxiliares NÃO são SECURITY DEFINER: só são chamadas de dentro das funções
-- públicas (essas sim DEFINER, correm como dono). Assim um cliente com sessão que as
-- chame à mão não fica a saber se um uuid é estafeta aprovado (o RLS de drivers manda).
CREATE OR REPLACE FUNCTION public._agenda_estafeta_aprovado(p_uid uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SET search_path TO 'public', 'pg_temp'
AS $$
  SELECT p_uid IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.drivers d
     WHERE d.user_id = p_uid
       AND d.approval_status = 'approved'
       AND COALESCE(d.is_banned, false) = false
       AND (d.banned_until IS NULL OR d.banned_until < now())
       AND d.deleted_at IS NULL);
$$;

CREATE OR REPLACE FUNCTION public._agenda_estafeta_ligado()
RETURNS boolean
LANGUAGE sql
STABLE
SET search_path TO 'public', 'pg_temp'
AS $$
  SELECT COALESCE((SELECT (value #>> '{}')::boolean FROM public.platform_settings
                    WHERE key = 'feature_agenda_estafeta'), false);
$$;

CREATE OR REPLACE FUNCTION public._agenda_estafeta_max_dias()
RETURNS integer
LANGUAGE sql
STABLE
SET search_path TO 'public', 'pg_temp'
AS $$
  SELECT LEAST(GREATEST(COALESCE((SELECT (value #>> '{}')::integer FROM public.platform_settings
                                   WHERE key = 'agenda_estafeta_max_dias'), 7), 1), 14);
$$;

-- 4. App do estafeta ----------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.estafeta_agenda_marcar(
  p_dia date, p_hora_inicio integer, p_hora_fim integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
  v_uid   uuid := auth.uid();
  v_agora timestamp := now() AT TIME ZONE 'Europe/Lisbon';
  v_hoje  date := (now() AT TIME ZONE 'Europe/Lisbon')::date;
  v_id    uuid;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'sem_sessao');
  END IF;
  IF NOT public._agenda_estafeta_ligado() THEN
    RETURN jsonb_build_object('ok', false, 'error', 'desligado');
  END IF;
  IF NOT public._agenda_estafeta_aprovado(v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'nao_e_estafeta');
  END IF;
  IF p_dia IS NULL OR p_hora_inicio IS NULL OR p_hora_fim IS NULL
     OR p_hora_inicio < 0 OR p_hora_inicio > 23 OR p_hora_fim < 1 OR p_hora_fim > 24
     OR p_hora_fim <= p_hora_inicio THEN
    RETURN jsonb_build_object('ok', false, 'error', 'horas_invalidas');
  END IF;
  IF p_dia < v_hoje OR p_dia > v_hoje + public._agenda_estafeta_max_dias() THEN
    RETURN jsonb_build_object('ok', false, 'error', 'dia_fora',
                              'max_dias', public._agenda_estafeta_max_dias());
  END IF;
  IF p_dia = v_hoje AND p_hora_fim <= EXTRACT(hour FROM v_agora) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'ja_passou');
  END IF;

  -- Uma marcação de cada vez por estafeta (dois toques seguidos não se sobrepõem).
  PERFORM pg_advisory_xact_lock(hashtext('estafeta_agenda:' || v_uid::text));

  IF EXISTS (SELECT 1 FROM public.estafeta_agenda a
              WHERE a.user_id = v_uid AND a.dia = p_dia AND a.cancelado_em IS NULL
                AND a.hora_inicio < p_hora_fim AND a.hora_fim > p_hora_inicio) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'sobreposto');
  END IF;
  IF (SELECT count(*) FROM public.estafeta_agenda a
       WHERE a.user_id = v_uid AND a.dia = p_dia AND a.cancelado_em IS NULL) >= 4 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'limite_do_dia');
  END IF;

  INSERT INTO public.estafeta_agenda (user_id, dia, hora_inicio, hora_fim)
  VALUES (v_uid, p_dia, p_hora_inicio, p_hora_fim)
  RETURNING id INTO v_id;
  RETURN jsonb_build_object('ok', true, 'id', v_id);
END;
$$;

CREATE OR REPLACE FUNCTION public.estafeta_agenda_cancelar(p_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_n   integer;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'sem_sessao');
  END IF;
  -- Cancelar não depende do interruptor: o estafeta pode sempre desmarcar.
  UPDATE public.estafeta_agenda
     SET cancelado_em = now()
   WHERE id = p_id AND user_id = v_uid AND cancelado_em IS NULL;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  IF v_n = 0 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'nao_encontrado');
  END IF;
  RETURN jsonb_build_object('ok', true);
END;
$$;

CREATE OR REPLACE FUNCTION public.estafeta_agenda_minha()
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
  v_uid  uuid := auth.uid();
  v_hoje date := (now() AT TIME ZONE 'Europe/Lisbon')::date;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'sem_sessao');
  END IF;
  RETURN jsonb_build_object(
    'ok', true,
    'ligado', public._agenda_estafeta_ligado(),
    'hoje', v_hoje,
    'hora_agora', EXTRACT(hour FROM (now() AT TIME ZONE 'Europe/Lisbon'))::int,
    'max_dias', public._agenda_estafeta_max_dias(),
    'marcacoes', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
               'id', a.id, 'dia', a.dia,
               'hora_inicio', a.hora_inicio, 'hora_fim', a.hora_fim)
             ORDER BY a.dia, a.hora_inicio)
        FROM public.estafeta_agenda a
       WHERE a.user_id = v_uid AND a.cancelado_em IS NULL AND a.dia >= v_hoje), '[]'::jsonb));
END;
$$;

-- 5. Melhores horas e zonas (só leitura) ---------------------------------------------
-- Mesma base do mapa de procura: pedidos de loja (restaurant_id), sem cancelados nem
-- recusados nem pedidos de teste, pelo ponto de RECOLHA (nunca a morada do cliente).
-- Horas e dias da semana em Lisboa (1 = segunda … 7 = domingo). O ganho médio é o
-- driver_earnings dos pedidos ENTREGUES dessa hora (só para mostrar; não muda nada).
CREATE OR REPLACE FUNCTION public.estafeta_melhores_horas(p_dias integer DEFAULT 30)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
  v_uid  uuid := auth.uid();
  v_dias integer := LEAST(GREATEST(COALESCE(p_dias, 30), 7), 90);
  v_lat_passo constant double precision := 0.0045;
  v_lng_passo constant double precision := 0.0059;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'sem_sessao');
  END IF;
  IF NOT (public.is_admin() OR public._agenda_estafeta_aprovado(v_uid)) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'nao_e_estafeta');
  END IF;
  IF NOT public.is_admin() AND NOT public._agenda_estafeta_ligado() THEN
    RETURN jsonb_build_object('ok', false, 'error', 'desligado');
  END IF;

  RETURN (
    WITH base AS (
      SELECT EXTRACT(isodow FROM (o.created_at AT TIME ZONE 'Europe/Lisbon'))::int AS dia_semana,
             EXTRACT(hour   FROM (o.created_at AT TIME ZONE 'Europe/Lisbon'))::int AS hora,
             o.status,
             o.driver_earnings,
             COALESCE(o.pickup_lat::double precision, r.lat) AS lat,
             COALESCE(o.pickup_lng::double precision, r.lng) AS lng,
             COALESCE(NULLIF(r.name, ''), o.vendor_name) AS loja
        FROM public.orders o
        LEFT JOIN public.restaurants r ON r.id = o.restaurant_id
       WHERE o.restaurant_id IS NOT NULL
         AND o.created_at >= now() - make_interval(days => v_dias)
         AND o.status NOT IN ('cancelled', 'rejected')
         AND COALESCE(o.is_test_order, false) = false
    ), horas AS (
      SELECT dia_semana, hora, count(*)::int AS pedidos,
             round(avg(driver_earnings) FILTER (WHERE status = 'delivered'), 2) AS ganho_medio
        FROM base GROUP BY 1, 2
    ), zonas AS (
      SELECT floor(lat / v_lat_passo) * v_lat_passo + v_lat_passo / 2 AS lat_celula,
             floor(lng / v_lng_passo) * v_lng_passo + v_lng_passo / 2 AS lng_celula,
             count(*)::int AS pedidos,
             mode() WITHIN GROUP (ORDER BY loja) AS perto_de
        FROM base WHERE lat IS NOT NULL AND lng IS NOT NULL
       GROUP BY 1, 2
       ORDER BY 3 DESC, 1, 2
       LIMIT 5
    )
    SELECT jsonb_build_object(
      'ok', true,
      'dias', v_dias,
      'horas', COALESCE((SELECT jsonb_agg(jsonb_build_object(
                           'dia_semana', h.dia_semana, 'hora', h.hora,
                           'pedidos', h.pedidos, 'ganho_medio', h.ganho_medio)
                         ORDER BY h.dia_semana, h.hora) FROM horas h), '[]'::jsonb),
      'zonas', COALESCE((SELECT jsonb_agg(jsonb_build_object(
                           'lat', z.lat_celula, 'lng', z.lng_celula,
                           'pedidos', z.pedidos, 'perto_de', z.perto_de)
                         ORDER BY z.pedidos DESC, z.lat_celula, z.lng_celula) FROM zonas z), '[]'::jsonb))
  );
END;
$$;

-- 6. Painel admin (PT-BR) ----------------------------------------------------------
-- Cobertura de um dia (por defeito AMANHÃ em Lisboa): estafetas marcados por hora,
-- procura média dessa hora no mesmo dia da semana nas últimas 4 semanas, e as
-- marcações com o nome do estafeta.
CREATE OR REPLACE FUNCTION public.admin_agenda_cobertura(p_dia date DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
  v_dia date := COALESCE(p_dia, (now() AT TIME ZONE 'Europe/Lisbon')::date + 1);
  v_dow integer := EXTRACT(isodow FROM v_dia)::int;
  -- Base: as 4 últimas ocorrências COMPLETAS do mesmo dia da semana, antes de hoje
  -- (Lisboa). Para amanhã é igual a v_dia-28..v_dia; para dias mais à frente não
  -- conta hoje (incompleto) nem dias futuros (0 pedidos), que baixavam a média.
  v_ref date := LEAST(v_dia, (now() AT TIME ZONE 'Europe/Lisbon')::date);
  v_ultimo date := v_ref - (((EXTRACT(isodow FROM v_ref)::int - v_dow + 6) % 7) + 1);
  v_inicio_4s timestamptz := ((v_ultimo - 21)::timestamp) AT TIME ZONE 'Europe/Lisbon';
  v_fim_4s    timestamptz := ((v_ultimo + 1)::timestamp) AT TIME ZONE 'Europe/Lisbon';
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;
  RETURN (
    WITH marc AS (
      SELECT a.id, a.user_id, a.hora_inicio, a.hora_fim, a.criado_em,
             COALESCE(NULLIF(d.name, ''), 'Estafeta') AS nome
        FROM public.estafeta_agenda a
        LEFT JOIN public.drivers d ON d.user_id = a.user_id
       WHERE a.dia = v_dia AND a.cancelado_em IS NULL
    ), procura AS (
      SELECT EXTRACT(hour FROM (o.created_at AT TIME ZONE 'Europe/Lisbon'))::int AS hora,
             count(*)::numeric / 4 AS media
        FROM public.orders o
       WHERE o.restaurant_id IS NOT NULL
         AND o.created_at >= v_inicio_4s AND o.created_at < v_fim_4s
         AND EXTRACT(isodow FROM (o.created_at AT TIME ZONE 'Europe/Lisbon'))::int = v_dow
         AND o.status NOT IN ('cancelled', 'rejected')
         AND COALESCE(o.is_test_order, false) = false
       GROUP BY 1
    ), por_hora AS (
      SELECT h AS hora,
             (SELECT count(DISTINCT m.user_id) FROM marc m
               WHERE m.hora_inicio <= h AND m.hora_fim > h)::int AS estafetas,
             COALESCE((SELECT round(p.media, 1) FROM procura p WHERE p.hora = h), 0) AS procura_media
        FROM generate_series(0, 23) AS h
    )
    SELECT jsonb_build_object(
      'ligado', public._agenda_estafeta_ligado(),
      'max_dias', public._agenda_estafeta_max_dias(),
      'dia', v_dia,
      'dia_semana', v_dow,
      'estafetas_distintos', (SELECT count(DISTINCT user_id) FROM marc)::int,
      'por_hora', (SELECT jsonb_agg(jsonb_build_object(
                     'hora', ph.hora, 'estafetas', ph.estafetas, 'procura_media', ph.procura_media)
                   ORDER BY ph.hora) FROM por_hora ph),
      'horas_com_procura_sem_estafeta', COALESCE((SELECT jsonb_agg(ph.hora ORDER BY ph.hora)
                   FROM por_hora ph WHERE ph.estafetas = 0 AND ph.procura_media >= 0.5), '[]'::jsonb),
      'marcacoes', COALESCE((SELECT jsonb_agg(jsonb_build_object(
                     'id', m.id, 'estafeta', m.nome,
                     'hora_inicio', m.hora_inicio, 'hora_fim', m.hora_fim,
                     'marcado_em', to_char(m.criado_em AT TIME ZONE 'Europe/Lisbon', 'DD/MM HH24:MI'))
                   ORDER BY m.hora_inicio, m.nome) FROM marc m), '[]'::jsonb))
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_agenda_configurar(
  p_ligado boolean DEFAULT NULL, p_max_dias integer DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;
  IF p_max_dias IS NOT NULL AND (p_max_dias < 1 OR p_max_dias > 14) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'max_dias_fora_de_1_a_14');
  END IF;
  IF p_ligado IS NOT NULL THEN
    UPDATE public.platform_settings SET value = to_jsonb(p_ligado), updated_at = now(), updated_by = auth.uid()
     WHERE key = 'feature_agenda_estafeta';
  END IF;
  IF p_max_dias IS NOT NULL THEN
    UPDATE public.platform_settings SET value = to_jsonb(p_max_dias), updated_at = now(), updated_by = auth.uid()
     WHERE key = 'agenda_estafeta_max_dias';
  END IF;
  INSERT INTO public.admin_audit_log (admin_id, action, entity_type, entity_id_text, details)
  VALUES (auth.uid(), 'agenda_estafeta_configurar', 'platform_settings', 'feature_agenda_estafeta',
          jsonb_build_object('ligado', p_ligado, 'max_dias', p_max_dias));
  RETURN jsonb_build_object('ok', true);
END;
$$;

GRANT EXECUTE ON FUNCTION public.estafeta_agenda_marcar(date, integer, integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.estafeta_agenda_cancelar(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.estafeta_agenda_minha() TO authenticated;
GRANT EXECUTE ON FUNCTION public.estafeta_melhores_horas(integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_agenda_cobertura(date) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_agenda_configurar(boolean, integer) TO authenticated;

-- Aplicada em produção a 2026-12-07; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Origem: supabase/migrations/PROPOSTA_20261206_nota90_b25_parte1_caminho_casa.sql (texto igual ao de produção).
-- =============================================================================
-- PROPOSTA (NÃO aplicada em produção) — nota-90 B25, 06/12/2026 · PARTE 1 de 2
-- A CAMINHO DE CASA: duas vezes por dia o estafeta marca o destino (casa ou
-- outro sítio) e, enquanto o modo dura, recebe PRIMEIRO os pedidos que o levam
-- nesse sentido. É uma PREFERÊNCIA: nunca filtra, nunca bloqueia um pedido.
--
-- Esta parte 1 NÃO mexe no despacho: cria o interruptor, a tabela e as funções
-- do estafeta e do painel. A parte 2 (PROPOSTA_..._b25_parte2_despacho.sql) é a
-- que põe a preferência na ordem dos candidatos (_dispatch_candidatos_online).
-- Aplicada só a parte 1, o estafeta marca o destino mas o despacho não muda.
--
-- Não apaga nem retira nada: tudo é CREATE OR REPLACE / CREATE ... IF NOT EXISTS
-- / INSERT ... ON CONFLICT DO NOTHING. Aplicar duas vezes dá o mesmo resultado.
-- O interruptor nasce DESLIGADO (feature_caminho_casa = false).
--
-- Regra "no sentido do destino" (_caminho_casa_no_sentido), em linha reta:
--   d0     = estafeta -> destino
--   avanço = d0 - (entrega -> destino)                      >= caminho_casa_avanco_min_km (1 km)
--   desvio = (estafeta -> recolha) + (recolha -> entrega)
--            + (entrega -> destino) - d0                    <= caminho_casa_desvio_max_km (3 km)
-- Qualquer dado em falta ou erro -> false (o pedido segue a ordem de sempre).
--
-- O que cria:
--   1. platform_settings: feature_caminho_casa (false), caminho_casa_vezes_dia (2),
--      caminho_casa_validade_min (90), caminho_casa_avanco_min_km (1),
--      caminho_casa_desvio_max_km (3).
--   2. estafeta_caminho_casa — cada vez que o estafeta liga o modo (RLS ligada,
--      sem políticas: só as funções abaixo leem e escrevem).
--   3. _caminho_casa_km, _caminho_casa_no_sentido (usada pela parte 2; SECURITY
--      INVOKER: chamada direta por um cliente dá sempre false, ver prova T12).
--   4. estafeta_caminho_casa_estado / _marcar / _parar (app do estafeta).
--   5. admin_caminho_casa_painel / admin_caminho_casa_configurar (painel PT-BR,
--      auditado em admin_audit_log).
-- Não toca em preços, ganhos, ofertas, pedidos nem carteiras.
-- =============================================================================

-- 1. Interruptor e valores ------------------------------------------------------
INSERT INTO public.platform_settings (key, value, description, category)
VALUES ('feature_caminho_casa', 'false'::jsonb,
        'A caminho de casa (estafeta): o estafeta marca o destino e recebe primeiro os pedidos nesse sentido. Desligado = o botão some da app e o despacho ignora o destino.',
        'estafetas'),
       ('caminho_casa_vezes_dia', '2'::jsonb,
        'A caminho de casa: quantas vezes por dia (hora de Lisboa) o estafeta pode ligar o modo (1 a 5).',
        'estafetas'),
       ('caminho_casa_validade_min', '90'::jsonb,
        'A caminho de casa: quantos minutos dura o modo depois de ligado (15 a 240).',
        'estafetas'),
       ('caminho_casa_avanco_min_km', '1'::jsonb,
        'A caminho de casa: quanto a entrega tem de aproximar o estafeta do destino, em km (0,2 a 10).',
        'estafetas'),
       ('caminho_casa_desvio_max_km', '3'::jsonb,
        'A caminho de casa: desvio máximo aceite (recolha + entrega) face a ir direto para o destino, em km (0,5 a 15).',
        'estafetas')
ON CONFLICT (key) DO NOTHING;

-- 2. Registo das ativações ------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.estafeta_caminho_casa (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id       uuid NOT NULL,
  destino_lat   double precision NOT NULL,
  destino_lng   double precision NOT NULL,
  destino_nome  text,
  ativado_em    timestamptz NOT NULL DEFAULT now(),
  valido_ate    timestamptz NOT NULL,
  terminado_em  timestamptz,
  motivo_fim    text,
  CONSTRAINT estafeta_caminho_casa_lat_ok CHECK (destino_lat BETWEEN -90 AND 90),
  CONSTRAINT estafeta_caminho_casa_lng_ok CHECK (destino_lng BETWEEN -180 AND 180)
);
CREATE INDEX IF NOT EXISTS estafeta_caminho_casa_user_idx
  ON public.estafeta_caminho_casa (user_id, ativado_em DESC);
ALTER TABLE public.estafeta_caminho_casa ENABLE ROW LEVEL SECURITY;
COMMENT ON TABLE public.estafeta_caminho_casa IS
  'nota-90 B25: modo "A caminho de casa" do estafeta. Só as funções estafeta_caminho_casa_* e admin_caminho_casa_* leem e escrevem (RLS sem políticas).';

-- 3. Contas -----------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public._caminho_casa_km(
  p_lat1 double precision, p_lng1 double precision,
  p_lat2 double precision, p_lng2 double precision)
RETURNS double precision
LANGUAGE sql IMMUTABLE
SET search_path TO 'public'
AS $$
  SELECT CASE WHEN p_lat1 IS NULL OR p_lng1 IS NULL OR p_lat2 IS NULL OR p_lng2 IS NULL THEN NULL
    ELSE 6371 * 2 * asin(sqrt(
           power(sin(radians(p_lat2 - p_lat1) / 2), 2)
         + cos(radians(p_lat1)) * cos(radians(p_lat2))
           * power(sin(radians(p_lng2 - p_lng1) / 2), 2))) END
$$;

-- O pedido leva o estafeta no sentido do destino que ele marcou? Nunca dá erro:
-- qualquer falha devolve false e o despacho segue como sempre.
-- SECURITY INVOKER de propósito (revisão 07/12/2026): o destino do estafeta é
-- privado (onde ele mora). Quem a chama é _dispatch_candidatos_online, que é
-- SECURITY DEFINER do postgres, por isso continua a ler a tabela. Uma chamada
-- direta de um cliente (authenticated, que no Supabase recebe EXECUTE pelo ACL
-- por defeito) bate na RLS sem políticas e devolve sempre false: não dá para
-- triangular a casa de ninguém varrendo posições. Prova T12.
CREATE OR REPLACE FUNCTION public._caminho_casa_no_sentido(
  p_uid uuid, p_lat double precision, p_lng double precision, p_order_id text)
RETURNS boolean
LANGUAGE plpgsql STABLE SECURITY INVOKER
SET search_path TO 'public'
AS $$
DECLARE
  c         record;
  o         record;
  v_ent_lat double precision;
  v_ent_lng double precision;
  v_d0      double precision;
  v_dent    double precision;
  v_desvio  double precision;
BEGIN
  IF p_uid IS NULL OR p_lat IS NULL OR p_lng IS NULL THEN RETURN false; END IF;
  IF NOT COALESCE((public.get_setting('feature_caminho_casa') #>> '{}')::boolean, false) THEN
    RETURN false;
  END IF;
  SELECT x.destino_lat, x.destino_lng INTO c
    FROM public.estafeta_caminho_casa x
   WHERE x.user_id = p_uid AND x.terminado_em IS NULL AND x.valido_ate > now()
   ORDER BY x.ativado_em DESC LIMIT 1;
  IF NOT FOUND THEN RETURN false; END IF;

  SELECT x.pickup_lat, x.pickup_lng, x.dropoff_lat, x.dropoff_lng,
         x.errand_location_lat, x.errand_location_lng
    INTO o FROM public.orders x WHERE x.id = p_order_id;
  IF NOT FOUND OR o.pickup_lat IS NULL OR o.pickup_lng IS NULL THEN RETURN false; END IF;
  v_ent_lat := COALESCE(o.dropoff_lat::double precision, o.errand_location_lat);
  v_ent_lng := COALESCE(o.dropoff_lng::double precision, o.errand_location_lng);
  IF v_ent_lat IS NULL OR v_ent_lng IS NULL THEN RETURN false; END IF;

  v_d0   := public._caminho_casa_km(p_lat, p_lng, c.destino_lat, c.destino_lng);
  v_dent := public._caminho_casa_km(v_ent_lat, v_ent_lng, c.destino_lat, c.destino_lng);
  v_desvio := public._caminho_casa_km(p_lat, p_lng, o.pickup_lat::double precision, o.pickup_lng::double precision)
            + public._caminho_casa_km(o.pickup_lat::double precision, o.pickup_lng::double precision, v_ent_lat, v_ent_lng)
            + v_dent - v_d0;
  RETURN (v_d0 - v_dent) >= COALESCE((public.get_setting('caminho_casa_avanco_min_km') #>> '{}')::numeric, 1)
     AND v_desvio <= COALESCE((public.get_setting('caminho_casa_desvio_max_km') #>> '{}')::numeric, 3);
EXCEPTION WHEN OTHERS THEN
  RAISE WARNING '_caminho_casa_no_sentido(%, %): % — segue sem preferência', p_uid, p_order_id, SQLERRM;
  RETURN false;
END;
$$;

-- 4. App do estafeta ------------------------------------------------------------
-- Dia de Lisboa: as "duas vezes por dia" contam de 00:00 a 23:59 em Portugal.
CREATE OR REPLACE FUNCTION public.estafeta_caminho_casa_estado()
RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_uid    uuid := auth.uid();
  v_ligado boolean := COALESCE((public.get_setting('feature_caminho_casa') #>> '{}')::boolean, false);
  v_vezes  int := COALESCE((public.get_setting('caminho_casa_vezes_dia') #>> '{}')::int, 2);
  v_valid  int := COALESCE((public.get_setting('caminho_casa_validade_min') #>> '{}')::int, 90);
  v_usadas int;
  v_ativo  jsonb;
  v_ultimo jsonb;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'error', 'unauthorized'); END IF;
  IF NOT v_ligado THEN RETURN jsonb_build_object('ok', true, 'ligado', false); END IF;
  SELECT count(*) INTO v_usadas FROM public.estafeta_caminho_casa x
   WHERE x.user_id = v_uid
     AND (x.ativado_em AT TIME ZONE 'Europe/Lisbon')::date = (now() AT TIME ZONE 'Europe/Lisbon')::date;
  SELECT jsonb_build_object(
           'id', x.id, 'destino_nome', x.destino_nome, 'lat', x.destino_lat, 'lng', x.destino_lng,
           'valido_ate', x.valido_ate,
           'faltam_min', GREATEST(ceil(extract(epoch FROM x.valido_ate - now()) / 60), 0)::int)
    INTO v_ativo
    FROM public.estafeta_caminho_casa x
   WHERE x.user_id = v_uid AND x.terminado_em IS NULL AND x.valido_ate > now()
   ORDER BY x.ativado_em DESC LIMIT 1;
  SELECT jsonb_build_object('nome', x.destino_nome, 'lat', x.destino_lat, 'lng', x.destino_lng)
    INTO v_ultimo
    FROM public.estafeta_caminho_casa x
   WHERE x.user_id = v_uid ORDER BY x.ativado_em DESC LIMIT 1;
  RETURN jsonb_build_object(
    'ok', true, 'ligado', true,
    'vezes_dia', v_vezes, 'usadas_hoje', v_usadas, 'restam_hoje', GREATEST(v_vezes - v_usadas, 0),
    'validade_min', v_valid,
    'ativo', v_ativo,
    'ultimo_destino', v_ultimo);
END;
$$;

CREATE OR REPLACE FUNCTION public.estafeta_caminho_casa_marcar(
  p_lat double precision, p_lng double precision, p_nome text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_uid    uuid := auth.uid();
  v_vezes  int := COALESCE((public.get_setting('caminho_casa_vezes_dia') #>> '{}')::int, 2);
  v_valid  int := COALESCE((public.get_setting('caminho_casa_validade_min') #>> '{}')::int, 90);
  v_usadas int;
  v_nome   text := NULLIF(left(btrim(COALESCE(p_nome, '')), 120), '');
  v_ativo  uuid;
  v_ate    timestamptz;
  v_id     uuid;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'error', 'unauthorized'); END IF;
  IF NOT COALESCE((public.get_setting('feature_caminho_casa') #>> '{}')::boolean, false) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'desligado');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.drivers d
                  WHERE d.user_id = v_uid AND d.approval_status = 'approved' AND d.deleted_at IS NULL) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'nao_e_estafeta');
  END IF;
  IF p_lat IS NULL OR p_lng IS NULL OR p_lat NOT BETWEEN -90 AND 90 OR p_lng NOT BETWEEN -180 AND 180
     OR (p_lat = 0 AND p_lng = 0) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'destino_invalido');
  END IF;

  -- Uma ativação por estafeta de cada vez (duas chamadas ao mesmo tempo não contam a dobrar).
  PERFORM pg_advisory_xact_lock(hashtext('caminho_casa:' || v_uid::text));

  -- Já está ligado: troca só o destino (não gasta outra vez, não estica o tempo).
  SELECT x.id, x.valido_ate INTO v_ativo, v_ate FROM public.estafeta_caminho_casa x
   WHERE x.user_id = v_uid AND x.terminado_em IS NULL AND x.valido_ate > now()
   ORDER BY x.ativado_em DESC LIMIT 1;
  IF v_ativo IS NOT NULL THEN
    UPDATE public.estafeta_caminho_casa
       SET destino_lat = p_lat, destino_lng = p_lng, destino_nome = v_nome
     WHERE id = v_ativo;
    RETURN jsonb_build_object('ok', true, 'id', v_ativo, 'valido_ate', v_ate, 'trocou_destino', true);
  END IF;

  SELECT count(*) INTO v_usadas FROM public.estafeta_caminho_casa x
   WHERE x.user_id = v_uid
     AND (x.ativado_em AT TIME ZONE 'Europe/Lisbon')::date = (now() AT TIME ZONE 'Europe/Lisbon')::date;
  IF v_usadas >= v_vezes THEN
    RETURN jsonb_build_object('ok', false, 'error', 'limite_do_dia', 'vezes_dia', v_vezes);
  END IF;

  INSERT INTO public.estafeta_caminho_casa (user_id, destino_lat, destino_lng, destino_nome, valido_ate)
  VALUES (v_uid, p_lat, p_lng, v_nome, now() + make_interval(mins => v_valid))
  RETURNING id, valido_ate INTO v_id, v_ate;
  RETURN jsonb_build_object('ok', true, 'id', v_id, 'valido_ate', v_ate,
                            'restam_hoje', GREATEST(v_vezes - v_usadas - 1, 0));
END;
$$;

CREATE OR REPLACE FUNCTION public.estafeta_caminho_casa_parar()
RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_n   int;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'error', 'unauthorized'); END IF;
  UPDATE public.estafeta_caminho_casa
     SET terminado_em = now(), motivo_fim = 'estafeta'
   WHERE user_id = v_uid AND terminado_em IS NULL AND valido_ate > now();
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN jsonb_build_object('ok', true, 'parou', v_n > 0);
END;
$$;

-- 5. Painel admin (PT-BR) --------------------------------------------------------
CREATE OR REPLACE FUNCTION public.admin_caminho_casa_painel(p_dias integer DEFAULT 7)
RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_dias  int := LEAST(GREATEST(COALESCE(p_dias, 7), 1), 90);
  v_desde timestamptz;
  v_ult   jsonb;
  v_tot   jsonb;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;
  v_desde := ((now() AT TIME ZONE 'Europe/Lisbon')::date - (v_dias - 1)) AT TIME ZONE 'Europe/Lisbon';

  WITH j AS (
    SELECT x.*, COALESCE(d.name, x.user_id::text) AS estafeta,
           LEAST(COALESCE(x.terminado_em, x.valido_ate), now()) AS fim,
           (SELECT count(*) FROM public.orders o
             WHERE o.assigned_driver_id = x.user_id::text
               AND o.created_at >= x.ativado_em
               AND o.created_at < LEAST(COALESCE(x.terminado_em, x.valido_ate), now())) AS pedidos
      FROM public.estafeta_caminho_casa x
      LEFT JOIN public.drivers d ON d.user_id = x.user_id
     WHERE x.ativado_em >= v_desde
  )
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'quando', to_char(j.ativado_em AT TIME ZONE 'Europe/Lisbon', 'DD/MM HH24:MI'),
           'estafeta', j.estafeta,
           'destino', COALESCE(j.destino_nome,
                               round(j.destino_lat::numeric, 4)::text || ', ' || round(j.destino_lng::numeric, 4)::text),
           'minutos', GREATEST(round(extract(epoch FROM j.fim - j.ativado_em) / 60), 0)::int,
           'fim', CASE WHEN j.terminado_em IS NULL AND j.valido_ate > now() THEN 'ativo'
                       WHEN j.terminado_em IS NULL THEN 'expirou'
                       ELSE COALESCE(j.motivo_fim, 'terminado') END,
           'pedidos', j.pedidos) ORDER BY j.ativado_em DESC), '[]'::jsonb),
         jsonb_build_object(
           'ativacoes', count(*),
           'estafetas', count(DISTINCT j.user_id),
           'pedidos_na_janela', COALESCE(sum(j.pedidos), 0))
    INTO v_ult, v_tot
    FROM j;

  RETURN jsonb_build_object(
    'ligado', COALESCE((public.get_setting('feature_caminho_casa') #>> '{}')::boolean, false),
    'vezes_dia', COALESCE((public.get_setting('caminho_casa_vezes_dia') #>> '{}')::int, 2),
    'validade_min', COALESCE((public.get_setting('caminho_casa_validade_min') #>> '{}')::int, 90),
    'avanco_min_km', COALESCE((public.get_setting('caminho_casa_avanco_min_km') #>> '{}')::numeric, 1),
    'desvio_max_km', COALESCE((public.get_setting('caminho_casa_desvio_max_km') #>> '{}')::numeric, 3),
    'dias', v_dias,
    'ativos_agora', (SELECT count(*) FROM public.estafeta_caminho_casa x
                      WHERE x.terminado_em IS NULL AND x.valido_ate > now()),
    'totais', v_tot,
    'ultimas', v_ult);
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_caminho_casa_configurar(
  p_ligado boolean DEFAULT NULL, p_vezes_dia integer DEFAULT NULL, p_validade_min integer DEFAULT NULL,
  p_avanco_min_km numeric DEFAULT NULL, p_desvio_max_km numeric DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO 'public'
AS $$
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;
  IF p_vezes_dia IS NOT NULL AND (p_vezes_dia < 1 OR p_vezes_dia > 5) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'vezes_fora_de_1_a_5');
  END IF;
  IF p_validade_min IS NOT NULL AND (p_validade_min < 15 OR p_validade_min > 240) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'validade_fora_de_15_a_240');
  END IF;
  IF p_avanco_min_km IS NOT NULL AND (p_avanco_min_km < 0.2 OR p_avanco_min_km > 10) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'avanco_fora_de_0_2_a_10');
  END IF;
  IF p_desvio_max_km IS NOT NULL AND (p_desvio_max_km < 0.5 OR p_desvio_max_km > 15) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'desvio_fora_de_0_5_a_15');
  END IF;
  IF p_ligado IS NOT NULL THEN
    UPDATE public.platform_settings SET value = to_jsonb(p_ligado), updated_at = now(), updated_by = auth.uid()
     WHERE key = 'feature_caminho_casa';
  END IF;
  IF p_vezes_dia IS NOT NULL THEN
    UPDATE public.platform_settings SET value = to_jsonb(p_vezes_dia), updated_at = now(), updated_by = auth.uid()
     WHERE key = 'caminho_casa_vezes_dia';
  END IF;
  IF p_validade_min IS NOT NULL THEN
    UPDATE public.platform_settings SET value = to_jsonb(p_validade_min), updated_at = now(), updated_by = auth.uid()
     WHERE key = 'caminho_casa_validade_min';
  END IF;
  IF p_avanco_min_km IS NOT NULL THEN
    UPDATE public.platform_settings SET value = to_jsonb(p_avanco_min_km), updated_at = now(), updated_by = auth.uid()
     WHERE key = 'caminho_casa_avanco_min_km';
  END IF;
  IF p_desvio_max_km IS NOT NULL THEN
    UPDATE public.platform_settings SET value = to_jsonb(p_desvio_max_km), updated_at = now(), updated_by = auth.uid()
     WHERE key = 'caminho_casa_desvio_max_km';
  END IF;
  INSERT INTO public.admin_audit_log (admin_id, action, entity_type, entity_id_text, details)
  VALUES (auth.uid(), 'caminho_casa_configurar', 'platform_settings', 'feature_caminho_casa',
          jsonb_build_object('ligado', p_ligado, 'vezes_dia', p_vezes_dia, 'validade_min', p_validade_min,
                             'avanco_min_km', p_avanco_min_km, 'desvio_max_km', p_desvio_max_km));
  RETURN jsonb_build_object('ok', true);
END;
$$;

GRANT EXECUTE ON FUNCTION public.estafeta_caminho_casa_estado() TO authenticated;
GRANT EXECUTE ON FUNCTION public.estafeta_caminho_casa_marcar(double precision, double precision, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.estafeta_caminho_casa_parar() TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_caminho_casa_painel(integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_caminho_casa_configurar(boolean, integer, integer, numeric, numeric) TO authenticated;

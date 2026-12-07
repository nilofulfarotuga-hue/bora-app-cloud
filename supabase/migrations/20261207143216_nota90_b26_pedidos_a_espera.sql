-- Aplicada em produção a 2026-12-07; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Origem: supabase/migrations/PROPOSTA_20261206_nota90_b26_pedidos_a_espera.sql (igual ao de produção ignorando comentários e espaços).
-- =============================================================================
-- PROPOSTA (NÃO aplicada em produção) — nota-90 B26, 06/12/2026
-- PEDIDOS À ESPERA: o estafeta vê os pedidos perto que estão à procura de
-- estafeta (ganho, distância, paragens) e carrega "Fico com este".
--
-- MEXE NO DESPACHO (zona protegida): só proposta. A Claude.ai/Danilo aplicam.
-- Sem DROP e sem REVOKE: tudo é CREATE OR REPLACE / CREATE ... IF NOT EXISTS /
-- INSERT ... ON CONFLICT DO NOTHING. Aplicar duas vezes dá o mesmo resultado.
-- O interruptor nasce DESLIGADO: aplicada, a app e o servidor comportam-se como
-- antes até o admin ligar.
--
-- O que NÃO muda: driver_accept_offer, o motor de ofertas (dispatch_*,
-- _dispatch_candidatos_online), preços e ganhos. O "Fico com este" faz a MESMA
-- escrita que driver_accept_offer (mesmas colunas, mesma guarda fiscal), com
-- app.order_transition_source = 'estafeta_fico_com_este' (fica no
-- order_driver_assignment_audit como caminho oficial, nunca como "SQL direta").
-- Não se escreve current_driver_offer_id antes de aceitar, para não disparar o
-- push de oferta (tr_notify_driver_on_offer) nem abrir linha falsa em
-- ofertas_prestador_log.
--
-- TRINCO (sem dois estafetas no mesmo pedido): SELECT ... FOR UPDATE na linha do
-- pedido + UPDATE com WHERE status='callingDriver' AND assigned_driver_id IS NULL.
-- O segundo estafeta fica à espera da tranca do primeiro e, quando entra, vê o
-- pedido já com estafeta: devolve 'ja_tem_estafeta'. Prova com duas sessões
-- reais em docs/propostas/nota-90-2026-12-05/b26/.
--
-- Respeita a oferta em curso: se o despacho ofereceu o pedido a OUTRO estafeta e
-- a oferta ainda não expirou, "Fico com este" recusa ('oferecido_a_outro') e
-- diz quantos segundos faltam. Nunca se rouba uma oferta.
--
-- Quem pode (as mesmas regras de _dispatch_candidatos_online): aprovado, não
-- banido, não apagado, online com sinal fresco, não 'rides_only', aceita o papel
-- 'delivery', sem viagem TVDE ativa, menos de 3 entregas ativas, sem favor ativo
-- (favor novo só com 0 ativas), sem oferta viva noutro pedido (oferta_ocupada: a mesma
-- exceção de mesma loja; revisão 07/12), carro quando o pedido pede carro, regra do modo
-- demonstração, e o pedido dentro do raio (pedidos_a_espera_raio_km, 5 km).
--
-- O que cria:
--   1. platform_settings.feature_pedidos_a_espera (false) e
--      platform_settings.pedidos_a_espera_raio_km (5).
--   2. pedidos_a_espera_registo — cada carregar em "Fico com este" (RLS ligada,
--      sem políticas: só as funções abaixo leem e escrevem).
--   3. _pedidos_a_espera_estafeta(uid) — o estafeta e a carga dele (SECURITY INVOKER e
--      só devolve a linha de quem tem a sessão: nunca o GPS/telefone de outro).
--      _pedidos_a_espera_oferta_ocupada(uid, pedido) — a regra oferta_ocupada do despacho.
--   4. estafeta_pedidos_a_espera() — a lista (só leitura).
--   5. estafeta_fico_com_este(pedido) — ficar com o pedido (com trinco).
--   6. admin_pedidos_a_espera_painel(dias) e admin_pedidos_a_espera_configurar
--      (painel admin PT-BR; auditado em admin_audit_log).
-- Fechado a anon: todas as funções recusam sem sessão (auth.uid() nulo) ou sem
-- admin; a tabela tem RLS sem políticas. (Fechar também o EXECUTE a anon é um
-- REVOKE opcional, fora desta proposta: ver RESUMO.md.)
-- =============================================================================

-- 1. Interruptor e raio ---------------------------------------------------------
INSERT INTO public.platform_settings (key, value, description, category)
VALUES ('feature_pedidos_a_espera', 'false'::jsonb,
        'Pedidos à espera (estafeta): lista dos pedidos perto à procura de estafeta e botão "Fico com este". Desligado = a lista não aparece e o servidor recusa.',
        'estafetas'),
       ('pedidos_a_espera_raio_km', '5'::jsonb,
        'Pedidos à espera: distância máxima (km) do estafeta à loja de recolha para o pedido aparecer na lista (1 a 20).',
        'estafetas')
ON CONFLICT (key) DO NOTHING;

-- 2. Registo ----------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.pedidos_a_espera_registo (
  id         bigserial PRIMARY KEY,
  order_id   text NOT NULL,
  user_id    uuid NOT NULL,
  resultado  text NOT NULL,
  km         numeric,
  ganho      numeric,
  criado_em  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS pedidos_a_espera_registo_criado_em_idx
  ON public.pedidos_a_espera_registo (criado_em DESC);
ALTER TABLE public.pedidos_a_espera_registo ENABLE ROW LEVEL SECURITY;
COMMENT ON TABLE public.pedidos_a_espera_registo IS
  'nota-90 B26: cada "Fico com este" (ficou, ja_tem_estafeta, oferecido_a_outro, ...). Só as funções estafeta_fico_com_este e admin_pedidos_a_espera_painel lhe tocam.';

-- 3. O estafeta que pede, com as regras do despacho ---------------------------------
-- SECURITY INVOKER de propósito (revisão 07/12): devolve GPS e telefone do estafeta, e o
-- PostgREST expõe funções começadas por '_' (em produção as funções novas dão EXECUTE a
-- authenticated por defeito). Só é chamada de dentro de estafeta_pedidos_a_espera e
-- estafeta_fico_com_este (SECURITY DEFINER), que lhe passam auth.uid(); aí corre com os
-- direitos delas. Chamada direta por um cliente: corre com os direitos dele (RLS de drivers
-- só deixa ver a própria linha) e o 'd.user_id = auth.uid()' devolve zero linhas para
-- qualquer outro estafeta. Fica fechada sem REVOKE.
CREATE OR REPLACE FUNCTION public._pedidos_a_espera_estafeta(p_uid uuid)
RETURNS TABLE(d_id uuid, d_uid uuid, d_lat double precision, d_lng double precision,
              d_veh text, d_phone text, ativos integer, tem_favor boolean, online boolean)
LANGUAGE sql
STABLE SECURITY INVOKER
SET search_path TO 'public'
AS $$
  WITH d AS (
    SELECT d.id, d.user_id, d.lat, d.lng, d.vehicle_type, d.phone,
           ARRAY[d.id::text, COALESCE(d.user_id, d.id)::text] AS chaves,
           COALESCE(d.is_online
            AND d.last_heartbeat_at > now() - make_interval(secs =>
                  COALESCE((public.get_setting('dispatch_gps_fresh_seconds_entregas') #>> '{}')::int, 900))
            AND public.driver_gps_last_at(d.user_id, d.id) > now() - make_interval(secs =>
                  COALESCE((public.get_setting('dispatch_gps_fresh_seconds_entregas') #>> '{}')::int, 900))
            AND (d.work_mode IS NULL OR d.work_mode <> 'rides_only')
            AND public.aceita_papel(COALESCE(d.user_id, d.id), 'delivery')
            AND NOT EXISTS (SELECT 1 FROM public.tvde_rides r
                             WHERE r.driver_id = d.user_id
                               AND r.status IN ('motorista_atribuido','motorista_a_caminho','motorista_chegou','em_andamento'))
           , false) AS online
      FROM public.drivers d
     WHERE d.user_id = p_uid
       AND p_uid = auth.uid()
       AND d.approval_status = 'approved'
       AND (COALESCE(d.is_banned, false) = false
            OR (d.banned_until IS NOT NULL AND d.banned_until <= now()))
       AND d.deleted_at IS NULL
     LIMIT 1
  )
  SELECT d.id, d.user_id, d.lat, d.lng, d.vehicle_type, d.phone,
         (SELECT count(*)::int FROM public.orders a
           WHERE a.assigned_driver_id = ANY(d.chaves)
             AND a.status IN ('driverAccepted','pickedUp','onTheWay')),
         EXISTS (SELECT 1 FROM public.orders a
           WHERE a.assigned_driver_id = ANY(d.chaves)
             AND a.status IN ('driverAccepted','pickedUp','onTheWay')
             AND a.service_type = 'errand'),
         d.online
    FROM d;
$$;

-- oferta_ocupada (revisão 07/12): a MESMA regra de _dispatch_candidatos_online. O estafeta
-- que tem uma oferta viva noutro pedido não fica com este, salvo se os dois forem da mesma
-- loja e nenhum for favor. Sem isto, podia ficar com um favor (ativos=0) e logo a seguir
-- aceitar a oferta pelo driver_accept_offer, que não confere a carga.
-- SECURITY INVOKER e só para auth.uid(), como a função de cima.
CREATE OR REPLACE FUNCTION public._pedidos_a_espera_oferta_ocupada(p_uid uuid, p_order_id text)
RETURNS boolean
LANGUAGE sql
STABLE SECURITY INVOKER
SET search_path TO 'public'
AS $$
  SELECT COALESCE((
    SELECT EXISTS (
      SELECT 1 FROM public.orders a
       WHERE a.id <> o.id
         AND a.status = 'callingDriver'
         AND a.current_driver_offer_id = ANY(ARRAY[d.id::text, COALESCE(d.user_id, d.id)::text])
         AND a.driver_offer_expires_at > now()
         AND (o.service_type = 'errand' OR a.service_type = 'errand'
              OR o.restaurant_id IS NULL OR a.restaurant_id IS DISTINCT FROM o.restaurant_id))
      FROM public.drivers d, public.orders o
     WHERE d.user_id = p_uid
       AND p_uid = auth.uid()
       AND o.id = p_order_id
     LIMIT 1), false);
$$;

CREATE OR REPLACE FUNCTION public._pedidos_a_espera_km(
  p_lat1 double precision, p_lng1 double precision,
  p_lat2 double precision, p_lng2 double precision)
RETURNS double precision
LANGUAGE sql IMMUTABLE
AS $$
  SELECT CASE WHEN p_lat1 IS NULL OR p_lng1 IS NULL OR p_lat2 IS NULL OR p_lng2 IS NULL THEN NULL
    ELSE 6371 * 2 * asin(sqrt(
           power(sin(radians(p_lat2 - p_lat1) / 2), 2)
         + cos(radians(p_lat1)) * cos(radians(p_lat2))
           * power(sin(radians(p_lng2 - p_lng1) / 2), 2))) END;
$$;

-- Paragens do pedido: recolha + entrega, mais a paragem em casa e o regresso dos favores.
CREATE OR REPLACE FUNCTION public._pedidos_a_espera_paragens(o public.orders)
RETURNS integer
LANGUAGE sql IMMUTABLE
AS $$
  SELECT 2 + CASE WHEN COALESCE(o.errand_home_stop, false) THEN 1 ELSE 0 END
           + CASE WHEN COALESCE(o.errand_return_leg, false) THEN 1 ELSE 0 END;
$$;

-- 4. A lista ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.estafeta_pedidos_a_espera()
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_uid      uuid := auth.uid();
  v_ligado   boolean;
  v_raio     numeric;
  v_d        record;
  v_demo_uid uuid;
  v_lista    jsonb;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'unauthorized');
  END IF;
  v_ligado := COALESCE((SELECT (value #>> '{}')::boolean FROM public.platform_settings
                         WHERE key = 'feature_pedidos_a_espera'), false);
  IF NOT v_ligado THEN
    RETURN jsonb_build_object('ok', true, 'ligado', false, 'pedidos', '[]'::jsonb);
  END IF;
  v_raio := COALESCE((SELECT (value #>> '{}')::numeric FROM public.platform_settings
                       WHERE key = 'pedidos_a_espera_raio_km'), 5);

  SELECT * INTO v_d FROM public._pedidos_a_espera_estafeta(v_uid);
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'nao_estafeta');
  END IF;
  IF NOT v_d.online THEN
    RETURN jsonb_build_object('ok', true, 'ligado', true, 'online', false,
                              'raio_km', v_raio, 'pedidos', '[]'::jsonb);
  END IF;
  IF v_d.d_lat IS NULL OR v_d.d_lng IS NULL THEN
    RETURN jsonb_build_object('ok', true, 'ligado', true, 'online', true, 'sem_gps', true,
                              'raio_km', v_raio, 'pedidos', '[]'::jsonb);
  END IF;
  v_demo_uid := public._modo_demo_estafeta();

  SELECT COALESCE(jsonb_agg(x.j ORDER BY x.oferecido_a_outro, x.km), '[]'::jsonb)
    INTO v_lista
    FROM (
      SELECT o.id,
             (o.current_driver_offer_id IS NOT NULL
              AND o.current_driver_offer_id <> v_uid::text
              AND o.driver_offer_expires_at > now()) AS oferecido_a_outro,
             public._pedidos_a_espera_km(v_d.d_lat, v_d.d_lng,
                                         o.pickup_lat::double precision, o.pickup_lng::double precision) AS km,
             jsonb_build_object(
               'order_id', o.id,
               'loja', COALESCE(o.vendor_name, 'Pedido'),
               'recolha', COALESCE(o.pickup_street, o.pickup_address),
               -- Só a cidade: a rua do cliente não se mostra antes de alguém aceitar.
               'entrega_zona', NULLIF(btrim(o.dropoff_city), ''),
               'servico', o.service_type,
               'ganho', COALESCE(o.driver_earnings, 0),
               'gorjeta', round(COALESCE(o.tip_amount_cents, 0) / 100.0, 2),
               'km_ate_recolha', round(public._pedidos_a_espera_km(v_d.d_lat, v_d.d_lng,
                                   o.pickup_lat::double precision, o.pickup_lng::double precision)::numeric, 1),
               'km_entrega', round(COALESCE(o.distance_km, 0)::numeric, 1),
               'paragens', public._pedidos_a_espera_paragens(o),
               'precisa_carro', (COALESCE(o.requires_car, false) OR o.service_type = 'carryGroceries'),
               'a_espera_seg', GREATEST(0, EXTRACT(EPOCH FROM (now() - COALESCE(o.dispatch_calling_since, o.created_at)))::int),
               'oferecido_a_outro', (o.current_driver_offer_id IS NOT NULL
                                     AND o.current_driver_offer_id <> v_uid::text
                                     AND o.driver_offer_expires_at > now()),
               'oferta_faltam_seg', CASE WHEN o.current_driver_offer_id IS NOT NULL
                                          AND o.current_driver_offer_id <> v_uid::text
                                          AND o.driver_offer_expires_at > now()
                                    THEN CEIL(EXTRACT(EPOCH FROM (o.driver_offer_expires_at - now())))::int END,
               'pode_ficar', (v_d.ativos < 3 AND NOT v_d.tem_favor
                              AND (o.service_type IS DISTINCT FROM 'errand' OR v_d.ativos = 0)
                              AND NOT public._pedidos_a_espera_oferta_ocupada(v_uid, o.id))
             ) AS j
        FROM public.orders o
       WHERE o.status = 'callingDriver'
         AND o.assigned_driver_id IS NULL
         AND o.pickup_lat IS NOT NULL AND o.pickup_lng IS NOT NULL
         AND (NOT (COALESCE(o.requires_car, false) OR o.service_type = 'carryGroceries')
              OR v_d.d_veh IN ('car', 'carro_passageiros'))
         AND (CASE WHEN public._e_pedido_demo_loja(o.id)
                   THEN v_demo_uid IS NOT NULL AND v_uid = v_demo_uid
                   ELSE v_demo_uid IS NULL OR v_uid <> v_demo_uid END)
         AND public._pedidos_a_espera_km(v_d.d_lat, v_d.d_lng,
               o.pickup_lat::double precision, o.pickup_lng::double precision) <= v_raio
       ORDER BY 2, 3
       LIMIT 20
    ) x;

  RETURN jsonb_build_object('ok', true, 'ligado', true, 'online', true,
                            'raio_km', v_raio, 'pedidos', v_lista);
END;
$$;

-- 5. Fico com este (com trinco) ---------------------------------------------------
CREATE OR REPLACE FUNCTION public.estafeta_fico_com_este(p_order_id text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_uid      uuid := auth.uid();
  v_ligado   boolean;
  v_raio     numeric;
  v_d        record;
  o          public.orders%ROWTYPE;
  v_km       double precision;
  v_carro    boolean;
  v_demo_uid uuid;
  v_rows     integer;
  v_res      text;
  v_extra    jsonb := '{}'::jsonb;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'unauthorized');
  END IF;
  v_ligado := COALESCE((SELECT (value #>> '{}')::boolean FROM public.platform_settings
                         WHERE key = 'feature_pedidos_a_espera'), false);
  IF NOT v_ligado THEN
    RETURN jsonb_build_object('ok', false, 'error', 'desligado');
  END IF;
  v_raio := COALESCE((SELECT (value #>> '{}')::numeric FROM public.platform_settings
                       WHERE key = 'pedidos_a_espera_raio_km'), 5);

  -- Trinco por estafeta (revisão 07/12): o mesmo estafeta a pedir dois pedidos ao mesmo
  -- tempo (dois aparelhos) espera aqui, e o segundo já lê a carga com o primeiro pedido.
  PERFORM pg_advisory_xact_lock(hashtext('fico_' || v_uid::text));

  SELECT * INTO v_d FROM public._pedidos_a_espera_estafeta(v_uid);
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'nao_estafeta');
  END IF;

  -- TRINCO: a partir daqui, quem chegar em segundo espera por esta transação.
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'pedido_inexistente');
  END IF;

  v_km := public._pedidos_a_espera_km(v_d.d_lat, v_d.d_lng,
            o.pickup_lat::double precision, o.pickup_lng::double precision);
  v_carro := COALESCE(o.requires_car, false) OR o.service_type = 'carryGroceries';
  v_demo_uid := public._modo_demo_estafeta();

  IF o.assigned_driver_id = v_uid::text
     AND o.status IN ('driverAccepted', 'pickedUp', 'onTheWay', 'delivered') THEN
    RETURN jsonb_build_object('ok', true, 'order_id', p_order_id,
                              'status', 'driverAccepted', 'idempotent', true);
  END IF;

  v_res := CASE
    WHEN o.status <> 'callingDriver' OR o.assigned_driver_id IS NOT NULL THEN 'ja_tem_estafeta'
    WHEN o.current_driver_offer_id IS NOT NULL AND o.current_driver_offer_id <> v_uid::text
         AND o.driver_offer_expires_at > now() THEN 'oferecido_a_outro'
    WHEN public._estafeta_fiscal_bloqueado(v_uid) THEN 'estafeta_sem_nif_atividade'
    WHEN NOT v_d.online THEN 'estafeta_offline'
    WHEN v_d.ativos >= 3 OR v_d.tem_favor
         OR (o.service_type = 'errand' AND v_d.ativos > 0)
         OR public._pedidos_a_espera_oferta_ocupada(v_uid, o.id) THEN 'estafeta_ocupado'
    WHEN v_carro AND COALESCE(v_d.d_veh, '') NOT IN ('car', 'carro_passageiros') THEN 'precisa_carro'
    WHEN (CASE WHEN public._e_pedido_demo_loja(o.id)
               THEN NOT (v_demo_uid IS NOT NULL AND v_uid = v_demo_uid)
               ELSE v_demo_uid IS NOT NULL AND v_uid = v_demo_uid END) THEN 'pedido_indisponivel'
    WHEN v_km IS NULL OR v_km > v_raio THEN 'longe_demais'
  END;

  IF v_res = 'oferecido_a_outro' THEN
    v_extra := jsonb_build_object('faltam_seg',
                 CEIL(EXTRACT(EPOCH FROM (o.driver_offer_expires_at - now())))::int);
  ELSIF v_res = 'estafeta_sem_nif_atividade' THEN
    v_extra := jsonb_build_object('hint', 'Confirme o NIF e a atividade aberta nas Finanças na app');
  END IF;

  IF v_res IS NULL THEN
    -- A mesma escrita de driver_accept_offer, por caminho oficial.
    PERFORM set_config('app.order_transition_source', 'estafeta_fico_com_este', true);
    UPDATE public.orders
       SET assigned_driver_id = v_uid::text,
           driver_id = v_uid,
           status = 'driverAccepted',
           current_driver_offer_id = NULL,
           driver_offer_expires_at = NULL,
           driver_phone = COALESCE(driver_phone, v_d.d_phone)
     WHERE id = p_order_id
       AND status = 'callingDriver'
       AND assigned_driver_id IS NULL;
    GET DIAGNOSTICS v_rows = ROW_COUNT;
    v_res := CASE WHEN v_rows = 1 THEN 'ficou' ELSE 'ja_tem_estafeta' END;
  END IF;

  INSERT INTO public.pedidos_a_espera_registo (order_id, user_id, resultado, km, ganho)
  VALUES (p_order_id, v_uid, v_res, round(v_km::numeric, 2), o.driver_earnings);

  IF v_res = 'ficou' THEN
    RETURN jsonb_build_object('ok', true, 'order_id', p_order_id,
                              'status', 'driverAccepted', 'via', 'pedidos_a_espera');
  END IF;
  RETURN jsonb_build_object('ok', false, 'error', v_res) || v_extra;
END;
$$;

GRANT EXECUTE ON FUNCTION public.estafeta_pedidos_a_espera() TO authenticated;
GRANT EXECUTE ON FUNCTION public.estafeta_fico_com_este(text) TO authenticated;

-- 6. Painel admin (PT-BR) ----------------------------------------------------------
CREATE OR REPLACE FUNCTION public.admin_pedidos_a_espera_painel(p_dias integer DEFAULT 7)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_dias integer := LEAST(GREATEST(COALESCE(p_dias, 7), 1), 90);
  v_desde timestamptz;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;
  -- Hora de Lisboa: "hoje" começa à meia-noite de Lisboa.
  v_desde := ((now() AT TIME ZONE 'Europe/Lisbon')::date - (v_dias - 1)) AT TIME ZONE 'Europe/Lisbon';
  RETURN jsonb_build_object(
    'ligado', COALESCE((SELECT (value #>> '{}')::boolean FROM public.platform_settings
                         WHERE key = 'feature_pedidos_a_espera'), false),
    'raio_km', COALESCE((SELECT (value #>> '{}')::numeric FROM public.platform_settings
                          WHERE key = 'pedidos_a_espera_raio_km'), 5),
    'a_espera_agora', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
               'order_id', o.id,
               'loja', o.vendor_name,
               'a_espera_min', GREATEST(0, EXTRACT(EPOCH FROM (now() - COALESCE(o.dispatch_calling_since, o.created_at))) / 60)::int,
               'oferecido_a', o.current_driver_offer_id,
               'ganho', o.driver_earnings)
             ORDER BY COALESCE(o.dispatch_calling_since, o.created_at))
        FROM public.orders o
       WHERE o.status = 'callingDriver' AND o.assigned_driver_id IS NULL), '[]'::jsonb),
    'totais', COALESCE((
      SELECT jsonb_object_agg(r.resultado, r.n)
        FROM (SELECT resultado, count(*) AS n FROM public.pedidos_a_espera_registo
               WHERE criado_em >= v_desde GROUP BY resultado) r), '{}'::jsonb),
    'ultimas', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
               'quando', to_char(g.criado_em AT TIME ZONE 'Europe/Lisbon', 'DD/MM HH24:MI:SS'),
               'pedido', g.order_id,
               'estafeta', COALESCE(d.name, g.user_id::text),
               'resultado', g.resultado,
               'km', g.km,
               'ganho', g.ganho) ORDER BY g.criado_em DESC)
        FROM (SELECT * FROM public.pedidos_a_espera_registo
               WHERE criado_em >= v_desde ORDER BY criado_em DESC LIMIT 300) g
        LEFT JOIN public.drivers d ON d.user_id = g.user_id), '[]'::jsonb));
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_pedidos_a_espera_configurar(
  p_ligado boolean DEFAULT NULL, p_raio_km numeric DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;
  IF p_raio_km IS NOT NULL AND (p_raio_km < 1 OR p_raio_km > 20) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'raio_fora_de_1_a_20');
  END IF;
  IF p_ligado IS NOT NULL THEN
    UPDATE public.platform_settings SET value = to_jsonb(p_ligado), updated_at = now(), updated_by = auth.uid()
     WHERE key = 'feature_pedidos_a_espera';
  END IF;
  IF p_raio_km IS NOT NULL THEN
    UPDATE public.platform_settings SET value = to_jsonb(p_raio_km), updated_at = now(), updated_by = auth.uid()
     WHERE key = 'pedidos_a_espera_raio_km';
  END IF;
  INSERT INTO public.admin_audit_log (admin_id, action, entity_type, entity_id_text, details)
  VALUES (auth.uid(), 'pedidos_a_espera_configurar', 'platform_settings', 'feature_pedidos_a_espera',
          jsonb_build_object('ligado', p_ligado, 'raio_km', p_raio_km));
  RETURN jsonb_build_object('ok', true);
END;
$$;

GRANT EXECUTE ON FUNCTION public.admin_pedidos_a_espera_painel(integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_pedidos_a_espera_configurar(boolean, numeric) TO authenticated;

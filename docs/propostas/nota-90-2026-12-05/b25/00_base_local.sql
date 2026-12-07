-- B25 · base de brincar para a prova LOCAL (Postgres do contentor, nunca produção).
-- Colunas e funções lidas da produção por SELECT (pg_proc / information_schema, 06/12/2026).
-- Só as colunas que o despacho e a PROPOSTA usam. Cópias VERBATIM da produção (para a
-- simulação correr pelo mesmo caminho que o dispatch-engine): dispatch_candidatos_entrega,
-- dispatch_fase_entrega, _dispatch_candidatos_online (a versão de HOJE, antes da parte 2)
-- e aceita_papel.
-- Duplos (mesma assinatura, lógica reduzida, ditos aqui):
--   auth.uid()                 -> GUC request.jwt.claim.sub
--   is_admin()                 -> GUC prova.admin = '1'
--   get_setting(k)             -> lê platform_settings
--   driver_gps_last_at(u, d)   -> drivers.last_heartbeat_at (na produção: última posição GPS)
--   _modo_demo_estafeta()      -> GUC prova.demo_uid
--   _e_pedido_demo_loja(id)    -> orders.is_test_order AND restaurant_id = 'loja-demo'
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN CREATE ROLE anon NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN CREATE ROLE authenticated NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN CREATE ROLE service_role NOLOGIN BYPASSRLS; END IF;
END $$;

CREATE SCHEMA IF NOT EXISTS auth;
CREATE OR REPLACE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS
$$ SELECT nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
GRANT USAGE ON SCHEMA auth TO anon, authenticated, service_role;
GRANT USAGE ON SCHEMA public TO anon, authenticated, service_role;

CREATE TABLE public.platform_settings (
  key text PRIMARY KEY, value jsonb NOT NULL, description text, category text,
  updated_at timestamptz NOT NULL DEFAULT now(), updated_by uuid, is_secret boolean NOT NULL DEFAULT false);

CREATE TABLE public.admin_audit_log (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), admin_id uuid, admin_email text, action text NOT NULL,
  entity_type text, entity_id uuid, details jsonb NOT NULL DEFAULT '{}'::jsonb, ip_address text,
  created_at timestamptz NOT NULL DEFAULT now(), entity_id_text text);

CREATE TABLE public.drivers (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), user_id uuid UNIQUE, name text, phone text,
  is_online boolean, vehicle_type text, lat double precision, lng double precision,
  approval_status text, is_banned boolean, banned_until timestamptz, deleted_at timestamptz,
  work_mode text, last_heartbeat_at timestamptz, priority_until timestamptz);

CREATE TABLE public.tvde_rides (id uuid PRIMARY KEY DEFAULT gen_random_uuid(), driver_id uuid, status text);
CREATE TABLE public.preferencias_papel (user_id uuid, papel text, aceita boolean, PRIMARY KEY (user_id, papel));

CREATE TABLE public.orders (
  id text PRIMARY KEY, created_at timestamptz NOT NULL DEFAULT now(), status text,
  service_type text, driver_id uuid, assigned_driver_id text, current_driver_offer_id text,
  driver_offer_expires_at timestamptz, vendor_name text, requires_car boolean,
  pickup_lat numeric, pickup_lng numeric, dropoff_lat numeric, dropoff_lng numeric,
  errand_location_lat double precision, errand_location_lng double precision,
  is_test_order boolean, restaurant_id text, dispatch_extended_until timestamptz);

CREATE OR REPLACE FUNCTION public.is_admin() RETURNS boolean LANGUAGE sql STABLE AS
$$ SELECT auth.uid() IS NOT NULL AND coalesce(current_setting('prova.admin', true), '') = '1' $$;
CREATE OR REPLACE FUNCTION public.get_setting(p_key text) RETURNS jsonb LANGUAGE sql STABLE AS
$$ SELECT value FROM public.platform_settings WHERE key = p_key $$;
CREATE OR REPLACE FUNCTION public.driver_gps_last_at(p_user_id uuid, p_driver_id uuid) RETURNS timestamptz
LANGUAGE sql STABLE AS $$ SELECT last_heartbeat_at FROM public.drivers WHERE user_id = p_user_id OR id = p_driver_id LIMIT 1 $$;
CREATE OR REPLACE FUNCTION public._modo_demo_estafeta() RETURNS uuid LANGUAGE sql STABLE AS
$$ SELECT nullif(current_setting('prova.demo_uid', true), '')::uuid $$;
CREATE OR REPLACE FUNCTION public._e_pedido_demo_loja(p_order_id text) RETURNS boolean LANGUAGE sql STABLE AS
$$ SELECT EXISTS (SELECT 1 FROM public.orders o WHERE o.id = p_order_id
                   AND coalesce(o.is_test_order, false) AND o.restaurant_id = 'loja-demo') $$;

-- Cópia VERBATIM da produção (06/12/2026).
CREATE OR REPLACE FUNCTION public.aceita_papel(p_user_id uuid, p_papel text)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT COALESCE(
    (SELECT p.aceita FROM public.preferencias_papel p
      WHERE p.user_id = p_user_id AND p.papel = p_papel),
    true
  );
$function$;

-- Cópia VERBATIM da produção (06/12/2026): o despacho de HOJE (antes da parte 2).
CREATE OR REPLACE FUNCTION public._dispatch_candidatos_online(p_order_id text)
 RETURNS TABLE(driver_id uuid, user_id uuid, lat double precision, lng double precision, vehicle_type text, dist_km double precision, mesma_loja boolean)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  o          record;
  v_fresh    int     := COALESCE((public.get_setting('dispatch_gps_fresh_seconds_entregas') #>> '{}')::int, 900);
  v_raio     numeric := COALESCE((public.get_setting('dispatch_raio_max_oferta_km') #>> '{}')::numeric, 20);
  v_req_car  boolean;
  v_favor    boolean;
  -- 27/10/2026 modo demonstracao (boom-burger): pedido demo -> so o estafeta demo; pedido normal -> nunca ele
  v_demo     boolean;
  v_demo_uid uuid;
BEGIN
  SELECT x.id, x.service_type, x.requires_car, x.pickup_lat, x.pickup_lng, x.restaurant_id
    INTO o FROM public.orders x WHERE x.id = p_order_id;
  IF NOT FOUND THEN RETURN; END IF;
  v_req_car := COALESCE(o.requires_car, false) OR o.service_type = 'carryGroceries';
  v_favor   := o.service_type = 'errand';
  v_demo     := public._e_pedido_demo_loja(o.id);
  v_demo_uid := public._modo_demo_estafeta();

  RETURN QUERY
  WITH base AS (
    SELECT d.id AS d_id, d.user_id AS d_uid, d.lat AS d_lat, d.lng AS d_lng, d.vehicle_type AS d_veh,
           -- 04/12/2026 Bloco P: prioridade comprada com tokens (só ordena, não filtra)
           (d.priority_until IS NOT NULL AND d.priority_until > now()) AS d_prio,
           ARRAY[d.id::text, COALESCE(d.user_id, d.id)::text] AS chaves
      FROM public.drivers d
     WHERE d.is_online
       AND d.approval_status = 'approved'
       AND (COALESCE(d.is_banned, false) = false
            OR (d.banned_until IS NOT NULL AND d.banned_until <= now()))
       AND d.deleted_at IS NULL
       AND (CASE WHEN v_demo THEN d.user_id IS NOT DISTINCT FROM v_demo_uid AND v_demo_uid IS NOT NULL
                 ELSE (v_demo_uid IS NULL OR d.user_id IS DISTINCT FROM v_demo_uid) END)
       AND (d.work_mode IS NULL OR d.work_mode <> 'rides_only')
       AND d.last_heartbeat_at > now() - make_interval(secs => v_fresh)
       AND public.driver_gps_last_at(d.user_id, d.id) > now() - make_interval(secs => v_fresh)
       AND (NOT v_req_car OR d.vehicle_type IN ('car', 'carro_passageiros'))
       AND public.aceita_papel(COALESCE(d.user_id, d.id), 'delivery')
       AND NOT EXISTS (SELECT 1 FROM public.tvde_rides r
                        WHERE r.driver_id = d.user_id
                          AND r.status IN ('motorista_atribuido','motorista_a_caminho','motorista_chegou','em_andamento'))
  ), carga AS (
    SELECT b.*,
           (SELECT count(*) FROM public.orders a
             WHERE a.assigned_driver_id = ANY(b.chaves)
               AND a.status IN ('driverAccepted','pickedUp','onTheWay')) AS ativos,
           EXISTS (SELECT 1 FROM public.orders a
             WHERE a.assigned_driver_id = ANY(b.chaves)
               AND a.status IN ('driverAccepted','pickedUp','onTheWay')
               AND a.service_type = 'errand') AS tem_favor,
           EXISTS (SELECT 1 FROM public.orders a
             WHERE a.assigned_driver_id = ANY(b.chaves)
               AND a.status IN ('driverAccepted','pickedUp','onTheWay')
               AND o.restaurant_id IS NOT NULL AND a.restaurant_id = o.restaurant_id) AS leva_mesma_loja,
           EXISTS (SELECT 1 FROM public.orders a
             WHERE a.id <> o.id
               AND a.status = 'callingDriver'
               AND a.current_driver_offer_id = ANY(b.chaves)
               AND a.driver_offer_expires_at > now()
               AND (v_favor OR a.service_type = 'errand'
                    OR o.restaurant_id IS NULL OR a.restaurant_id IS DISTINCT FROM o.restaurant_id)) AS oferta_ocupada
      FROM base b
  ), dist AS (
    SELECT c.*,
           CASE WHEN o.pickup_lat IS NULL OR o.pickup_lng IS NULL OR c.d_lat IS NULL OR c.d_lng IS NULL THEN NULL
                ELSE 6371 * 2 * asin(sqrt(
                       power(sin(radians(o.pickup_lat::double precision - c.d_lat) / 2), 2)
                     + cos(radians(c.d_lat)) * cos(radians(o.pickup_lat::double precision))
                       * power(sin(radians(o.pickup_lng::double precision - c.d_lng) / 2), 2)))
           END AS km
      FROM carga c
  )
  SELECT x.d_id, x.d_uid, x.d_lat, x.d_lng, x.d_veh, x.km, x.leva_mesma_loja
    FROM dist x
   WHERE NOT x.oferta_ocupada
     AND x.ativos < 3
     AND NOT x.tem_favor
     AND (NOT v_favor OR x.ativos = 0)
     AND (o.pickup_lat IS NULL OR o.pickup_lng IS NULL OR (x.km IS NOT NULL AND x.km <= v_raio))
   -- mesma loja continua acima de tudo; a prioridade só desempata antes da distância
   ORDER BY x.leva_mesma_loja DESC, x.d_prio DESC, x.km ASC NULLS LAST;
END;
$function$;

-- Cópia VERBATIM da produção (06/12/2026). Com dispatch_forcado_ligado ausente/false
-- devolve 'online1' logo no início (as funções do reforço não chegam a ser chamadas).
CREATE OR REPLACE FUNCTION public.dispatch_fase_entrega(p_order_id text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_online   uuid[];
  v_ofertas  jsonb;
  v_forcados uuid[];
  v_dec      jsonb;
  v_ext      timestamptz;
BEGIN
  IF NOT COALESCE((public.get_setting('dispatch_forcado_ligado') #>> '{}')::boolean, false) THEN
    RETURN jsonb_build_object('fase', 'online1', 'motivo', 'chamada_de_reforco_desligada');
  END IF;

  SELECT COALESCE(array_agg(COALESCE(c.user_id, c.driver_id)), '{}'::uuid[])
    INTO v_online FROM public._dispatch_candidatos_online(p_order_id) c;
  SELECT COALESCE(jsonb_agg(jsonb_build_object('user_id', l.user_id, 'fase', l.fase) ORDER BY l.oferecida_em), '[]'::jsonb)
    INTO v_ofertas
    FROM public.ofertas_prestador_log l
   WHERE l.pedido_ref = p_order_id AND l.categoria IN ('entrega', 'favor')
     AND l.fase IN ('online1', 'forcado', 'online2');
  SELECT COALESCE(array_agg(f.user_id ORDER BY f.ordem, f.visto_em DESC), '{}'::uuid[])
    INTO v_forcados FROM public._dispatch_forcados_entrega(p_order_id) f;

  v_dec := public.dispatch_fase_decidir(
    v_online, v_ofertas, v_forcados, true,
    COALESCE((public.get_setting('dispatch_voltas_online_antes_forcado') #>> '{}')::int, 2),
    COALESCE((public.get_setting('dispatch_forcado_tentativas') #>> '{}')::int, 2),
    COALESCE((public.get_setting('dispatch_voltas_online_depois_forcado') #>> '{}')::int, 1));

  -- O parceiro pediu mais tempo ("Continuar"): enquanto durar, não está esgotado.
  SELECT x.dispatch_extended_until INTO v_ext FROM public.orders x WHERE x.id = p_order_id;
  IF v_dec->>'fase' = 'esgotado' AND v_ext IS NOT NULL AND v_ext > now() THEN
    v_dec := v_dec || jsonb_build_object('fase', 'online2', 'motivo', 'prolongado_pelo_parceiro');
  END IF;

  RETURN v_dec || jsonb_build_object(
    'online_n', cardinality(v_online),
    'ofertas_n', jsonb_array_length(v_ofertas),
    'forcados_disponiveis_n', cardinality(v_forcados));
END;
$function$;

-- Cópia VERBATIM da produção (06/12/2026): a função que o dispatch-engine chama
-- (supabase/functions/dispatch-engine/index.ts, carregarCandidatos) e cuja 1.ª linha
-- livre recebe a oferta (findNextDriver).
CREATE OR REPLACE FUNCTION public.dispatch_candidatos_entrega(p_order_id text)
 RETURNS TABLE(driver_id uuid, user_id uuid, lat double precision, lng double precision, vehicle_type text, dist_km double precision, mesma_loja boolean)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  -- m10-reforco-20261109: fases da chamada de reforço por cima do corpo de 27/10
  v_fase jsonb;
  v_f    record;
  v_tem  boolean := false;
BEGIN
  -- Revisão M10 (P3): um erro no cálculo da fase (definição mal escrita, função em falta) NUNCA
  -- pára o despacho: avisa e segue com a lista online de sempre.
  BEGIN
    v_fase := public.dispatch_fase_entrega(p_order_id);
    IF v_fase->>'fase' = 'forcado' THEN
      SELECT f.driver_id, f.user_id, f.lat, f.lng, f.vehicle_type, f.dist_km, f.mesma_loja
        INTO v_f
        FROM public._dispatch_forcados_entrega(p_order_id) f
       WHERE f.user_id = (v_fase->>'user_id')::uuid
       LIMIT 1;
      v_tem := FOUND;
    END IF;
  EXCEPTION WHEN OTHERS THEN
    RAISE WARNING 'dispatch_candidatos_entrega: fase do reforço falhou (%), segue a lista online', SQLERRM;
    v_fase := NULL;
    v_tem := false;
  END;
  IF v_fase->>'fase' = 'forcado' THEN
    IF v_tem THEN
      driver_id := v_f.driver_id; user_id := v_f.user_id; lat := v_f.lat; lng := v_f.lng;
      vehicle_type := v_f.vehicle_type; dist_km := v_f.dist_km; mesma_loja := v_f.mesma_loja;
      RETURN NEXT;
    END IF;
    RETURN;
  END IF;
  RETURN QUERY SELECT * FROM public._dispatch_candidatos_online(p_order_id);
END;
$function$;

-- Como no Supabase: tabelas novas nascem com ALL para anon/authenticated (pior caso para a
-- tabela da PROPOSTA, que só se defende com RLS sem políticas).
GRANT SELECT ON ALL TABLES IN SCHEMA public TO authenticated;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON TABLES TO anon, authenticated;

-- Mapa de brincar (Guarda, ~40.537 N, -7.268 W; 0,01 de latitude ~ 1,1 km para norte).
--   Loja L (recolha)  40.5373, -7.2680   (centro)
--   Estafeta A        40.5380, -7.2680   ~0,08 km da loja, SEM modo casa
--   Estafeta B        40.5300, -7.2680   ~0,8 km da loja; casa dele a NORTE (40.5800, -7.2680)
--   Pedido N: entrega a norte (40.5650, -7.2680) -> no sentido da casa do B
--   Pedido S: entrega a sul   (40.5100, -7.2680) -> sentido contrário
INSERT INTO public.drivers (user_id, name, phone, is_online, vehicle_type, lat, lng, approval_status, last_heartbeat_at) VALUES
  ('aaaaaaaa-0000-0000-0000-00000000000a', 'Estafeta A', '911000001', true, 'moto', 40.5380, -7.2680, 'approved', now()),
  ('bbbbbbbb-0000-0000-0000-00000000000b', 'Estafeta B', '911000002', true, 'moto', 40.5300, -7.2680, 'approved', now());

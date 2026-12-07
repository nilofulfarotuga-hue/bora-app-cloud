-- Aplicada em produção a 2026-12-04; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Origem: supabase/migrations/20261204181000_dispatch_prioridade_com_tokens.sql (igual ao de produção ignorando comentários e espaços).
-- Missão ganhos-simples-2026-12-04 — BLOCO P: a prioridade comprada com tokens
-- passa a contar no despacho.
--
-- Verificado a 04/12/2026: o botão "Activar Prioridade" grava drivers.priority_until,
-- mas nenhuma função do servidor nem o dispatch-engine o liam. O estafeta gastava
-- tokens e não ganhava nada.
--
-- O que muda (SÓ a ordem final de _dispatch_candidatos_online, que é a lista que
-- dispatch_candidatos_entrega devolve fora da fase "forçado"):
--   antes:  mesma loja primeiro, depois o mais perto
--   agora:  mesma loja primeiro, depois quem tem priority_until > now(), depois o mais perto
-- NÃO muda: filtros (online, aprovado, GPS fresco, raio, máx. 3 ativos, favor
-- sozinho, demo, TVDE ocupado), TTL, ofertas, motor, fase forçada.
-- Corpo igual ao que estava no ar a 04/12/2026 (27/10 + reforço M10), mais a coluna
-- d_prio no CTE base e um critério no ORDER BY.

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

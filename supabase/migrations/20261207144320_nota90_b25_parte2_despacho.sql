-- Aplicada em produção a 2026-12-07; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Origem: supabase/migrations/PROPOSTA_20261206_nota90_b25_parte2_despacho.sql (texto igual ao de produção).
-- =============================================================================
-- PROPOSTA (NÃO aplicada em produção) — nota-90 B25, 06/12/2026 · PARTE 2 de 2
-- A CAMINHO DE CASA no DESPACHO (zona protegida). Só proposta: a Claude.ai /
-- Danilo aplicam. Aplicar DEPOIS da parte 1 (a guarda abaixo para tudo se a
-- parte 1 ainda não estiver aplicada, sem mudar nada).
--
-- O que muda (SÓ a ordem final de _dispatch_candidatos_online, a lista que
-- dispatch_candidatos_entrega devolve ao dispatch-engine fora da fase "forçado"):
--   hoje:  mesma loja, prioridade com tokens, mais perto
--   agora: mesma loja, prioridade com tokens, A CAMINHO DE CASA NESSE SENTIDO, mais perto
--   (decisão do Danilo, 07/12/2026 08:35: a prioridade paga com tokens fica À FRENTE do
--   "a caminho de casa")
-- NÃO muda: filtros (online, aprovado, GPS fresco, raio, máx. 3 ativos, favor
-- sozinho, demo, TVDE ocupado), quem entra na lista, TTL, ofertas, motor, fase
-- forçada, preços, ganhos. Um estafeta a caminho de casa continua a receber os
-- pedidos que NÃO vão no sentido dele, pela ordem de sempre: é preferência,
-- nunca bloqueia um pedido.
-- Com feature_caminho_casa = false (como nasce) a coluna nova é sempre false e a
-- ordem é exatamente a de hoje (provado em docs/propostas/nota-90-2026-12-05/b25/).
-- Corpo igual ao que está no ar a 06/12/2026 (lido por SELECT a pg_get_functiondef),
-- mais: a variável v_casa, a coluna no_sentido no CTE dist e um critério no ORDER BY.
-- Mesma assinatura e mesmo tipo de retorno: CREATE OR REPLACE chega.
--
-- REVERTER (fora deste ficheiro, não se aplica): voltar a correr o corpo de
-- supabase/migrations/20261204181000_dispatch_prioridade_com_tokens.sql, ou só
-- desligar o interruptor feature_caminho_casa (fica inerte).
-- =============================================================================

DO $guarda$
BEGIN
  IF to_regprocedure('public._caminho_casa_no_sentido(uuid,double precision,double precision,text)') IS NULL THEN
    RAISE EXCEPTION 'B25 parte 2: aplica primeiro a parte 1 (falta public._caminho_casa_no_sentido). Nada foi mudado.';
  END IF;
END
$guarda$;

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
  -- 06/12/2026 nota-90 B25: "A caminho de casa" (só ordena, nunca filtra). Comparação de texto:
  -- um valor estranho no interruptor nunca dá erro aqui, só deixa a preferência desligada.
  v_casa     boolean := (public.get_setting('feature_caminho_casa') #>> '{}') = 'true';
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
           END AS km,
           -- B25: o pedido leva este estafeta no sentido do destino que ele marcou?
           -- (_caminho_casa_no_sentido nunca dá erro: falha = false)
           CASE WHEN v_casa THEN public._caminho_casa_no_sentido(c.d_uid, c.d_lat, c.d_lng, o.id)
                ELSE false END AS no_sentido
      FROM carga c
  )
  SELECT x.d_id, x.d_uid, x.d_lat, x.d_lng, x.d_veh, x.km, x.leva_mesma_loja
    FROM dist x
   WHERE NOT x.oferta_ocupada
     AND x.ativos < 3
     AND NOT x.tem_favor
     AND (NOT v_favor OR x.ativos = 0)
     AND (o.pickup_lat IS NULL OR o.pickup_lng IS NULL OR (x.km IS NOT NULL AND x.km <= v_raio))
   -- mesma loja continua acima de tudo; depois a prioridade paga com tokens; depois quem vai
   -- a caminho de casa nesse sentido (B25, decisão do Danilo 07/12/2026); por fim a distância
   ORDER BY x.leva_mesma_loja DESC, x.d_prio DESC, x.no_sentido DESC, x.km ASC NULLS LAST;
END;
$function$;

-- Missão servidor-leve-2026-12-07 · Bloco 1 (lado do servidor).
-- JÁ APLICADA EM PRODUÇÃO pela Claude.ai a 07/12/2026 05:45 UTC (versão 20261207054501).
-- Copiada aqui tal e qual de supabase_migrations.schema_migrations para o repo ficar igual ao servidor.
--
-- driver_update_location: parado (≤ 15 m) ou repetido em menos de 4,5 s, dentro de 25 s
-- desde a última escrita e sem mudar o estado online, NÃO escreve em drivers nem em
-- driver_locations (cada escrita passava pelo tempo real).
-- driver_posicao_segredo: só reescreve fonte/fonte_em quando mudou algo ou passou 60 s.

CREATE OR REPLACE FUNCTION public.driver_update_location(p_latitude numeric, p_longitude numeric, p_heading numeric DEFAULT NULL::numeric, p_speed_kmh numeric DEFAULT NULL::numeric, p_is_online boolean DEFAULT true)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_online boolean;
  v_prev record;
  v_dist_m double precision;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'driver_required: not authenticated' USING ERRCODE = '42501';
  END IF;
  IF p_latitude IS NULL OR p_longitude IS NULL THEN
    RAISE EXCEPTION 'invalid_coords: latitude/longitude required' USING ERRCODE = '22023';
  END IF;
  IF p_latitude < -90 OR p_latitude > 90 OR p_longitude < -180 OR p_longitude > 180 THEN
    RAISE EXCEPTION 'invalid_coords: out of range' USING ERRCODE = '22023';
  END IF;

  -- Travão leve (07/12/2026): parado ou repetido em menos de 4,5 s não escreve.
  SELECT l.latitude, l.longitude, l.is_online, l.last_updated
    INTO v_prev
    FROM public.driver_locations l
   WHERE l.driver_id = v_uid;
  IF FOUND AND v_prev.last_updated IS NOT NULL
     AND COALESCE(p_is_online, true) IS NOT DISTINCT FROM v_prev.is_online
     AND v_prev.last_updated > now() - interval '25 seconds' THEN
    v_dist_m := 6371000 * sqrt(
        power(radians(p_latitude::float8 - v_prev.latitude::float8), 2)
      + power(radians(p_longitude::float8 - v_prev.longitude::float8)
              * cos(radians((p_latitude::float8 + v_prev.latitude::float8) / 2)), 2));
    IF v_prev.last_updated > now() - interval '4.5 seconds' OR v_dist_m <= 15 THEN
      RETURN;
    END IF;
  END IF;

  UPDATE public.drivers
  SET lat = p_latitude,
      lng = p_longitude,
      is_online = CASE WHEN p_is_online IS FALSE THEN false ELSE is_online END,
      last_heartbeat_at = NOW(),
      updated_at = NOW()
  WHERE user_id = v_uid OR id = v_uid
  RETURNING is_online INTO v_online;

  INSERT INTO public.driver_locations (
    driver_id, latitude, longitude, heading, speed_kmh, is_online, last_updated
  ) VALUES (
    v_uid, p_latitude, p_longitude, p_heading, p_speed_kmh,
    COALESCE(p_is_online, true) AND COALESCE(v_online, false), NOW()
  )
  ON CONFLICT (driver_id) DO UPDATE SET
    latitude = EXCLUDED.latitude,
    longitude = EXCLUDED.longitude,
    heading = EXCLUDED.heading,
    speed_kmh = EXCLUDED.speed_kmh,
    is_online = EXCLUDED.is_online,
    last_updated = NOW();
END;
$function$;

CREATE OR REPLACE FUNCTION public.driver_posicao_segredo(p_driver_id text, p_segredo text, p_latitude numeric, p_longitude numeric, p_heading numeric DEFAULT NULL::numeric, p_speed_kmh numeric DEFAULT NULL::numeric, p_app_build integer DEFAULT NULL::integer, p_permissao text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_id     uuid;
  v_uid    uuid;
  v_ok     boolean;
  v_online boolean;
begin
  begin
    v_id := trim(p_driver_id)::uuid;
  exception when others then
    return jsonb_build_object('ok', false, 'error', 'forbidden');
  end;
  if p_segredo is null or length(p_segredo) < 32 then
    return jsonb_build_object('ok', false, 'error', 'forbidden');
  end if;

  select d.user_id, (s.segredo = p_segredo), d.is_online
    into v_uid, v_ok, v_online
    from public.driver_heartbeat_segredos s
    join public.drivers d on d.user_id = s.user_id
   where d.user_id = v_id or d.id = v_id
   limit 1;
  if not coalesce(v_ok, false) or v_uid is null then
    return jsonb_build_object('ok', false, 'error', 'forbidden');
  end if;
  if not coalesce(v_online, false) then
    return jsonb_build_object('ok', false, 'error', 'offline');
  end if;

  perform set_config('request.jwt.claim.sub', v_uid::text, true);
  perform public.driver_update_location(p_latitude, p_longitude, p_heading, p_speed_kmh, true);

  update public.driver_locations
     set fonte = 'servico_fundo',
         fonte_em = now(),
         app_build = coalesce(p_app_build, app_build),
         permissao_gps = coalesce(left(p_permissao, 20), permissao_gps)
   where driver_id = v_uid
     and (fonte is distinct from 'servico_fundo'
          or fonte_em is null or fonte_em < now() - interval '60 seconds'
          or app_build is distinct from coalesce(p_app_build, app_build)
          or permissao_gps is distinct from coalesce(left(p_permissao, 20), permissao_gps));

  return jsonb_build_object('ok', true, 'em', now());
end;
$function$;

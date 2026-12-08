-- Aplicada em produção a 2026-12-07; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- A posição vinda do PATCH em drivers era gravada em driver_locations com drivers.id,
-- e a RPC driver_update_location com drivers.user_id: 2 linhas e 2 escritas por estafeta
-- (24 de 29 têm id <> user_id). A app do cliente só ouve a linha do user_id.
-- Agora o gatilho grava na linha do user_id e não regrava se ela foi escrita há menos de 4,5 s
-- (a RPC já a atualizou). As linhas antigas por drivers.id ficam (não se apaga nada);
-- todas as leituras do servidor já procuram as duas chaves e ficam com a mais recente.
CREATE OR REPLACE FUNCTION public.fn_sync_drivers_to_driver_locations()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_pos_nova boolean := (NEW.lat IS DISTINCT FROM OLD.lat) OR (NEW.lng IS DISTINCT FROM OLD.lng);
  v_chave uuid := COALESCE(NEW.user_id, NEW.id);
BEGIN
  IF pg_trigger_depth() > 1 THEN
    RETURN NEW;
  END IF;
  IF NOT v_pos_nova AND NEW.is_online IS NOT DISTINCT FROM OLD.is_online THEN
    RETURN NEW;
  END IF;
  IF v_pos_nova THEN
    INSERT INTO public.driver_locations (
      driver_id, latitude, longitude, is_online, last_updated
    ) VALUES (
      v_chave,
      COALESCE(NEW.lat, 0),
      COALESCE(NEW.lng, 0),
      COALESCE(NEW.is_online, true),
      NOW()
    )
    ON CONFLICT (driver_id) DO UPDATE SET
      latitude = EXCLUDED.latitude,
      longitude = EXCLUDED.longitude,
      is_online = EXCLUDED.is_online,
      last_updated = NOW()
    WHERE driver_locations.last_updated IS NULL
       OR driver_locations.last_updated < NOW() - interval '4.5 seconds'
       OR driver_locations.is_online IS DISTINCT FROM EXCLUDED.is_online;
  ELSE
    -- 2026-09-23 (A10): só o estado mudou — espelha sem renovar a data do GPS.
    UPDATE public.driver_locations
       SET is_online = COALESCE(NEW.is_online, true)
     WHERE driver_id IN (NEW.id, NEW.user_id);
  END IF;
  RETURN NEW;
END;
$function$;

-- _agent_eta_min só lia a linha do drivers.id: passa a ler as duas e ficar com a mais recente.
do $$
declare d text;
begin
  d := pg_get_functiondef('public._agent_eta_min'::regproc);
  d := replace(d, 'JOIN public.drivers d ON d.id = l.driver_id', 'JOIN public.drivers d ON l.driver_id IN (d.id, d.user_id)');
  if position('l.driver_id IN (d.id, d.user_id)' in d) = 0 then raise exception 'troca falhou'; end if;
  execute d;
end $$;

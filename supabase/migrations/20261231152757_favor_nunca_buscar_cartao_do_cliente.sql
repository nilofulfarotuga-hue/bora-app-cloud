-- 31/12/2026, ordem do Danilo: o estafeta nunca pode levar o cartao do cliente.
-- Apps antigas ainda mandam o motivo 'cartao' (era o valor por defeito): passa a 'outro'.
-- Nao mexe em precos, ganhos nem pagamentos. JA APLICADA em producao pelo MCP.
CREATE OR REPLACE FUNCTION public.fn_orders_errand_home_stop_fallback()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  if coalesce(new.service_type,'') = 'errand' and new.errand_home_stop_reason = 'cartao' then
    new.errand_home_stop_reason := 'outro';
  end if;
  if coalesce(new.service_type,'') = 'errand' and coalesce(new.errand_home_stop,false)
     and new.errand_home_stop_lat is null and new.dropoff_lat is not null then
    new.errand_home_stop_address := coalesce(nullif(trim(new.errand_home_stop_address),''), new.dropoff_address);
    new.errand_home_stop_lat := new.dropoff_lat::double precision;
    new.errand_home_stop_lng := new.dropoff_lng::double precision;
  end if;
  return new;
end $function$;

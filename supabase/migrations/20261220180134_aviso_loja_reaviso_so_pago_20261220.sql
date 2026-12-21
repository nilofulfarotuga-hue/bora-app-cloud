-- Aplicada em produção a 20/12/2026 (missão fecho-20-12, bloco 1). Igual ao servidor.
-- Regra do Danilo 18/12: a loja só é re-avisada (push e chamada) de pedidos pagos/autorizados ou a dinheiro.
CREATE OR REPLACE FUNCTION public.partner_reavisar_pedidos_por_aceitar()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_url text;
  v_key text;
  r record;
  n integer := 0;
begin
  select decrypted_secret into v_url from vault.decrypted_secrets where name = 'project_url';
  select decrypted_secret into v_key from vault.decrypted_secrets where name = 'service_role_key';
  if v_url is null or v_key is null then return 0; end if;

  -- 1) aviso no telemóvel da loja de 5 em 5 s (só pedidos pagos/autorizados ou a dinheiro — regra do Danilo 18/12)
  for r in
    select o.id, o.restaurant_id
      from orders o
      join restaurants rs on rs.id = o.restaurant_id
     where o.status = 'created'
       and public._loja_pode_ser_avisada(o)
       and o.created_at > now() - interval '15 minutes'
       and o.created_at < now() - interval '5 seconds'
       and (o.scheduled_for is null
            or exists (select 1 from loja_entrega_semanal c
                        where c.restaurant_id = o.restaurant_id and c.ligado))
       and exists (select 1 from partner_push_tokens p
                    where p.partner_id = coalesce(rs.user_, rs.user_id) and p.active)
       and not exists (select 1 from partner_order_alert_pings g
                        where g.order_id = o.id
                          and (g.last_ping_at > now() - interval '4 seconds' or g.pings >= 180))
     limit 20
  loop
    begin
      perform net.http_post(
        url := v_url || '/functions/v1/notify-partner',
        headers := jsonb_build_object('Authorization', 'Bearer ' || v_key, 'Content-Type', 'application/json'),
        body := jsonb_build_object('restaurantId', r.restaurant_id, 'orderId', r.id, 'kind', 'new_order'),
        timeout_milliseconds := 5000);
      insert into partner_order_alert_pings (order_id, restaurant_id, pings, last_ping_at)
      values (r.id, r.restaurant_id, 1, now())
      on conflict (order_id) do update set pings = partner_order_alert_pings.pings + 1, last_ping_at = now();
      n := n + 1;
    exception when others then
      raise notice 'partner_reavisar: %', sqlerrm;
    end;
  end loop;

  -- 2) chamada telefónica: mesma regra do pagamento
  for r in
    select o.id, o.restaurant_id, rs.alert_call_webhook_url as hook
      from orders o
      join restaurants rs on rs.id = o.restaurant_id
     where o.status = 'created'
       and public._loja_pode_ser_avisada(o)
       and o.created_at > now() - interval '15 minutes'
       and o.created_at < now() - interval '60 seconds'
       and (o.scheduled_for is null
            or exists (select 1 from loja_entrega_semanal c
                        where c.restaurant_id = o.restaurant_id and c.ligado))
       and coalesce(rs.alert_call_webhook_url, '') <> ''
       and not exists (select 1 from partner_order_alert_pings g
                        where g.order_id = o.id
                          and (g.last_call_at > now() - interval '3 minutes' or g.calls >= 4))
     limit 5
  loop
    begin
      perform net.http_get(url := r.hook, timeout_milliseconds := 5000);
      insert into partner_order_alert_pings (order_id, restaurant_id, calls, last_call_at)
      values (r.id, r.restaurant_id, 1, now())
      on conflict (order_id) do update set calls = partner_order_alert_pings.calls + 1, last_call_at = now();
    exception when others then
      raise notice 'partner_chamada: %', sqlerrm;
    end;
  end loop;

  return n;
end $function$;

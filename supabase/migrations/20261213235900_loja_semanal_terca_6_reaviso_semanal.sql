-- Missão loja-semanal-terca-2026-12-13 · parte 6 (Danilo, 13/12/2026):
-- "os pedidos dos ovos e do Guarda FC repetem o toque até a loja aceitar, como
-- nas outras parceiras" — o Danilo quer que lhe toque no telemóvel quando
-- alguém pede ovos.
--
-- Antes: o reaviso de 5 em 5 s só apanhava pedidos SEM hora marcada
-- (o.scheduled_for is null). Os pedidos das lojas semanais/diárias nascem com
-- a janela gravada em scheduled_for, por isso tocavam uma vez e calavam-se.
-- Agora: também tocam os pedidos de lojas com loja_entrega_semanal.ligado.
-- Tudo o resto fica igual ao que está no ar (lido por pg_get_functiondef a
-- 13/12/2026 21:35), incluindo a parte da chamada telefónica.
--
-- APLICAR FORA DAS HORAS DOS PEDIDOS (regra 15: não entre 18:30 e 22:30).
-- Desfazer: voltar a pôr "and o.scheduled_for is null" nas duas consultas.

create or replace function public.partner_reavisar_pedidos_por_aceitar()
 returns integer
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  v_url text;
  v_key text;
  r record;
  n integer := 0;
begin
  select decrypted_secret into v_url from vault.decrypted_secrets where name = 'project_url';
  select decrypted_secret into v_key from vault.decrypted_secrets where name = 'service_role_key';
  if v_url is null or v_key is null then return 0; end if;

  -- 1) aviso no telemóvel da loja de 5 em 5 s
  for r in
    select o.id, o.restaurant_id
      from orders o
      join restaurants rs on rs.id = o.restaurant_id
     where o.status = 'created'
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

  -- 2) chamada telefónica (lojas com alert_call_webhook_url): ao fim de 1 min, depois de 3 em 3 min, máx. 4
  for r in
    select o.id, o.restaurant_id, rs.alert_call_webhook_url as hook
      from orders o
      join restaurants rs on rs.id = o.restaurant_id
     where o.status = 'created'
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

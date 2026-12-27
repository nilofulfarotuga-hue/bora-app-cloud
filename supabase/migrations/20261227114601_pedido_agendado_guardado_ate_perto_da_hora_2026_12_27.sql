-- 27/12/2026 (Danilo): pedido agendado de restaurante parceiro fica GUARDADO, sem tocar na loja,
-- até X minutos antes da hora de entrega (60 de origem). Não mexe em dinheiro nem no despacho.
insert into public.platform_settings(key, value, category, description)
values ('pedido_agendado_tocar_loja_minutos', '60'::jsonb, 'dispatch',
        'Pedido agendado de restaurante parceiro: fica guardado sem som e só toca na loja estes minutos antes da hora de entrega (27/12/2026).')
on conflict (key) do nothing;

-- Hora em que a loja é chamada a aceitar; null = pedido que toca logo (sem hora marcada, não parceiro,
-- lojas que não são de comida e lojas de entrega semanal, que têm fluxo próprio).
create or replace function public._pedido_agendado_toca_em(o public.orders)
returns timestamptz language plpgsql stable security definer set search_path to 'public'
as $f$
declare v_min integer;
begin
  if o.scheduled_for is null or not coalesce(o.is_partner_store, false)
     or coalesce(o.service_type, '') <> 'restaurant'
     or public._loja_nao_comida(o.restaurant_id)
     or exists (select 1 from public.loja_entrega_semanal c where c.restaurant_id = o.restaurant_id and c.ligado)
  then return null; end if;
  begin
    v_min := (public.get_setting('pedido_agendado_tocar_loja_minutos') #>> '{}')::integer;
  exception when others then v_min := null;
  end;
  return o.scheduled_for - make_interval(mins => least(greatest(coalesce(v_min, 60), 30), 720));
end $f$;
revoke all on function public._pedido_agendado_toca_em(public.orders) from public, anon, authenticated;
grant execute on function public._pedido_agendado_toca_em(public.orders) to service_role;

-- Para a notify-partner: true enquanto o pedido está guardado (não tocar).
create or replace function public.pedido_agendado_guardado(p_order_id text)
returns boolean language sql stable security definer set search_path to 'public'
as $f$
  select coalesce((select o.status = 'created' and now() < public._pedido_agendado_toca_em(o)
                     from public.orders o where o.id = p_order_id), false);
$f$;
revoke all on function public.pedido_agendado_guardado(text) from public, anon, authenticated;
grant execute on function public.pedido_agendado_guardado(text) to service_role;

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

  -- 1) aviso no telemóvel da loja de 5 em 5 s (só pedidos pagos/autorizados ou a dinheiro — regra do Danilo 18/12)
  -- 27/12/2026: o agendado começa a tocar na hora dele (_pedido_agendado_toca_em), não quando é criado.
  for r in
    select o.id, o.restaurant_id
      from orders o
      join restaurants rs on rs.id = o.restaurant_id
      cross join lateral (select public._pedido_agendado_toca_em(o) as toca) t
     where o.status = 'created'
       and public._loja_pode_ser_avisada(o)
       and greatest(o.created_at, t.toca) > now() - interval '15 minutes'
       and greatest(o.created_at, t.toca) < now() - interval '5 seconds'
       and (o.scheduled_for is null or t.toca is not null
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

  -- 2) chamada telefónica: mesma regra do pagamento e a mesma hora
  for r in
    select o.id, o.restaurant_id, rs.alert_call_webhook_url as hook
      from orders o
      join restaurants rs on rs.id = o.restaurant_id
      cross join lateral (select public._pedido_agendado_toca_em(o) as toca) t
     where o.status = 'created'
       and public._loja_pode_ser_avisada(o)
       and greatest(o.created_at, t.toca) > now() - interval '15 minutes'
       and greatest(o.created_at, t.toca) < now() - interval '60 seconds'
       and (o.scheduled_for is null or t.toca is not null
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

-- Alerta à equipa "a loja ainda não aceitou": conta a partir da hora em que tocou, não da hora de entrega.
do $do$
declare v_def text; v_novo text;
begin
  v_def := pg_get_functiondef('public._sentinela_det_pedidos()'::regprocedure);
  v_novo := replace(v_def, 'greatest(o.created_at, coalesce(o.scheduled_for, o.created_at))',
                           'greatest(o.created_at, coalesce(public._pedido_agendado_toca_em(o), o.scheduled_for, o.created_at))');
  v_novo := replace(v_novo, E'and o.order_type in (''partnerRestaurant'', ''takeaway'')\n       and coalesce(o.is_test_order, false) = false\n       and (o.scheduled_for is null or o.scheduled_for <= now())\n       and o.created_at > now() - interval ''12 hours''',
                            E'and o.order_type in (''partnerRestaurant'', ''takeaway'')\n       and coalesce(o.is_test_order, false) = false\n       and (o.scheduled_for is null or coalesce(public._pedido_agendado_toca_em(o), o.scheduled_for) <= now())\n       and greatest(o.created_at, public._pedido_agendado_toca_em(o)) > now() - interval ''12 hours''');
  if v_novo = v_def or position('greatest(o.created_at, public._pedido_agendado_toca_em(o)) >' in v_novo) = 0 then
    raise exception 'sentinela: texto esperado não encontrado';
  end if;
  execute v_novo;
end $do$;

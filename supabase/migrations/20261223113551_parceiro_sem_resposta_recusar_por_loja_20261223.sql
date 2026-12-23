-- Danilo 23/12/2026 11:33 (Churrasqueira do Mileu): se a loja não aceitar em X minutos, o pedido NÃO avança;
-- é recusado e o cliente é avisado de que o restaurante está indisponível. Só para as lojas listadas em
-- partner_sem_resposta_recusar_lojas ({"<restaurant_id>": minutos}). As outras ficam como estavam.
insert into public.platform_settings (key, value, description, category)
values ('partner_sem_resposta_recusar_lojas', '{"churrasqueira-do-mileu-guarda": 30}'::jsonb,
        'Parceiros: lojas em que o pedido por aceitar é recusado ao fim de X minutos e o cliente avisado (restaurante indisponível), em vez de o Bora aceitar pela loja. Formato {"id da loja": minutos}.', 'parceiros')
on conflict (key) do nothing;

create or replace function public.partner_sem_resposta_chamar_estafeta()
 returns integer
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  v_min    integer;
  v_lojas  jsonb;
  v_url    text;
  v_key    text;
  v_corpo  text;
  r        record;
  n        integer := 0;
begin
  if auth.uid() is not null and not public.is_admin() then
    return 0;
  end if;

  select value into v_lojas from public.platform_settings where key = 'partner_sem_resposta_recusar_lojas';
  if v_lojas is null or jsonb_typeof(v_lojas) <> 'object' then v_lojas := '{}'::jsonb; end if;

  -- 1) Lojas que preferem recusar quando não respondem (23/12/2026).
  if v_lojas <> '{}'::jsonb then
    for r in
      select o.id, o.user_id, o.vendor_name, o.payment_method
        from public.orders o
        join jsonb_each_text(v_lojas) l on l.key = o.restaurant_id
       where o.status = 'created'
         and coalesce(o.is_partner_store, false)
         and o.service_type in ('restaurant', 'takeaway')
         and o.scheduled_for is null
         and l.value ~ '^[0-9]{1,3}$' and l.value::integer > 0
         and o.created_at < now() - make_interval(mins => l.value::integer)
         and o.created_at > now() - interval '6 hours'
         and o.assigned_driver_id is null
         and o.driver_id is null
         and (coalesce(o.payment_method, 'cash') = 'cash' or o.payment_status in ('paid', 'authorized'))
       order by o.created_at
       limit 20
       for update of o skip locked
    loop
      begin
        perform set_config('app.order_transition_source', 'partner_sem_resposta_recusar', true);
        update public.orders set status = 'rejected'
         where id = r.id and status = 'created';
        if found then
          n := n + 1;
          begin
            v_url := (select decrypted_secret from vault.decrypted_secrets where name = 'project_url' limit 1);
            v_key := nullif(public._service_role_key(), '');
            if r.user_id is not null and v_url is not null and v_key is not null then
              v_corpo := coalesce(nullif(r.vendor_name, ''), 'O restaurante')
                || ' está indisponível neste momento e não conseguiu aceitar o teu pedido.'
                || case when coalesce(r.payment_method, 'cash') = 'cash' then ' Não pagas nada.'
                        else ' O valor pago é devolvido.' end;
              perform net.http_post(
                url     := v_url || '/functions/v1/notify-client',
                headers := jsonb_build_object('Content-Type', 'application/json', 'Authorization', 'Bearer ' || v_key),
                body    := jsonb_build_object('clientId', r.user_id::text, 'orderId', r.id,
                                              'title', 'Restaurante indisponível', 'body', v_corpo,
                                              'kind', 'cancellation', 'type', 'order_status'));
            end if;
          exception when others then
            raise notice 'partner_sem_resposta_recusar aviso: %', sqlerrm;
          end;
        end if;
      exception when others then
        insert into public.order_lifecycle_errors (order_id, component, error_message)
        values (r.id, 'partner_sem_resposta_recusar', sqlerrm);
      end;
    end loop;
  end if;

  -- 2) Regra geral de 08/12/2026: o Bora aceita pela loja e chama o estafeta.
  select (value #>> '{}')::integer into v_min
    from public.platform_settings where key = 'partner_sem_resposta_chamar_estafeta_minutos';
  v_min := coalesce(v_min, 30);
  if v_min <= 0 then return n; end if;

  for r in
    select o.id
      from public.orders o
     where o.status = 'created'
       and coalesce(o.is_partner_store, false)
       and o.service_type = 'restaurant'
       and o.scheduled_for is null
       and not (v_lojas ? coalesce(o.restaurant_id, ''))
       and o.created_at < now() - make_interval(mins => v_min)
       and o.created_at > now() - interval '3 hours'
       and o.assigned_driver_id is null
       and o.driver_id is null
       and (coalesce(o.payment_method, 'cash') = 'cash' or o.payment_status in ('paid', 'authorized'))
     order by o.created_at
     limit 20
     for update skip locked
  loop
    begin
      perform set_config('app.order_transition_source', 'partner_sem_resposta_chamar_estafeta', true);
      update public.orders set status = 'preparing'
       where id = r.id and status = 'created';
      if found then
        update public.orders set prep_time_minutes = 5
         where id = r.id and status = 'preparing';
        n := n + 1;
      end if;
    exception when others then
      insert into public.order_lifecycle_errors (order_id, component, error_message)
      values (r.id, 'partner_sem_resposta_chamar_estafeta', sqlerrm);
    end;
  end loop;
  return n;
end $function$;

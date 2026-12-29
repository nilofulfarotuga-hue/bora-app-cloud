create or replace function public._entrega_sai_junta(p_order_id text, p_driver_id text)
returns boolean language sql stable security definer set search_path to 'public' as $$
  select exists (
    select 1 from public.orders o join public.orders x
      on x.assigned_driver_id = p_driver_id and x.id <> o.id
     and x.restaurant_id = o.restaurant_id and x.status = 'driverAccepted'
    where o.id = p_order_id and o.restaurant_id is not null);
$$;
create or replace function public._ganho_entrega_cheio(o public.orders)
returns numeric language sql stable security definer set search_path to 'public' as $$
  select p.driver_earnings from public.pricing_calculate_loja(o.service_type::text, o.subtotal::numeric, o.distance_km::numeric,
    coalesce(o.is_partner_store, false), coalesce(o.apartment_delivery, false), false, coalesce(o.bag_count, 0), o.restaurant_id) p;
$$;
create or replace function public._ganho_entrega_junta(o public.orders)
returns numeric language sql stable security definer set search_path to 'public' as $$
  select round(
    coalesce((select (value #>> '{}')::numeric from public.platform_settings where key = 'partner_driver_stacking_bonus_cents'), 0) / 100.0
    + case when coalesce(o.is_partner_store, false) then 0 else 0.30 * coalesce(o.platform_commission, 0) end
    + case when coalesce(o.apartment_delivery, false)
           then coalesce((select (value #>> '{}')::numeric from public.platform_settings where key = 'apartment_driver_share_cents'), 0) / 100.0
           else 0 end, 2);
$$;
create or replace function public.recalc_driver_earnings_on_stack(p_order_id text, p_driver_id text)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare
  o public.orders%rowtype;
  v_novo numeric;
begin
  select * into o from public.orders where id = p_order_id;
  if not found then return jsonb_build_object('ok', false, 'error', 'order_not_found'); end if;
  if public._entrega_sai_junta(p_order_id, p_driver_id) then
    v_novo := public._ganho_entrega_junta(o);
  elsif coalesce(o.is_partner_store, false) and o.driver_earnings = public._ganho_entrega_junta(o) then
    -- tinha ficado com o valor de entrega junta de um estafeta anterior
    v_novo := greatest(o.driver_earnings, public._ganho_entrega_cheio(o));
  else
    return jsonb_build_object('ok', true, 'not_stacked', true);
  end if;
  perform set_config('app.financial_bypass', 'true', true);
  update public.orders set driver_earnings = v_novo where id = p_order_id;
  return jsonb_build_object('ok', true, 'stacked', public._entrega_sai_junta(p_order_id, p_driver_id),
    'is_partner', o.is_partner_store, 'old_earnings', o.driver_earnings, 'new_earnings', v_novo);
end $function$;
create or replace function public.ganho_oferta_adicional(p_order_id text)
returns jsonb language plpgsql stable security definer set search_path to 'public', 'pg_temp' as $function$
declare
  v_uid uuid := auth.uid();
  o public.orders%rowtype;
begin
  if v_uid is null then raise exception 'not_authenticated' using errcode = '42501'; end if;
  select * into o from public.orders where id = p_order_id;
  if not found then return jsonb_build_object('ok', false, 'error', 'order_not_found'); end if;
  if not (coalesce(o.current_driver_offer_id, '') = v_uid::text
          or coalesce(o.assigned_driver_id, '') = v_uid::text or public.is_admin()) then
    return jsonb_build_object('ok', false, 'error', 'forbidden');
  end if;
  if o.assigned_driver_id is null and public._entrega_sai_junta(p_order_id, v_uid::text) then
    return jsonb_build_object('ok', true, 'stacked', true, 'driver_earnings', public._ganho_entrega_junta(o));
  end if;
  return jsonb_build_object('ok', true, 'stacked', false, 'driver_earnings', o.driver_earnings);
end $function$;
-- Aceitou os dois, mas saiu so com um: ao recolher o segundo, volta ao valor normal.
create or replace function public._ganho_ao_recolher()
returns trigger language plpgsql security definer set search_path to 'public' as $function$
begin
  if coalesce(new.is_partner_store, false) and new.assigned_driver_id is not null
     and new.driver_earnings = public._ganho_entrega_junta(new)
     and not exists (
       select 1 from public.orders x
        where x.assigned_driver_id = new.assigned_driver_id and x.id <> new.id
          and x.restaurant_id = new.restaurant_id
          and (x.status = 'driverAccepted'
               or (x.status in ('pickedUp', 'onTheWay')
                   and exists (select 1 from public.order_status_events e
                                where e.order_id::text = x.id::text and e.to_status = 'pickedUp'
                                  and e.occurred_at > now() - interval '10 minutes')))) then
    perform set_config('app.financial_bypass', 'true', true);
    update public.orders set driver_earnings = greatest(new.driver_earnings, public._ganho_entrega_cheio(new))
     where id = new.id and driver_earnings = new.driver_earnings;
  end if;
  return null;
exception when others then
  raise warning '_ganho_ao_recolher %: %', new.id, sqlerrm;
  return null;
end $function$;
create or replace trigger trg_ganho_ao_recolher after update of status on public.orders
  for each row when (new.status = 'pickedUp' and old.status is distinct from 'pickedUp')
  execute function public._ganho_ao_recolher();
-- Hora de chegada pelo preparo da loja: pronto + estrada + 5 min para recolher, janela de 10 min. So adia.
create or replace function public._pedido_promessa_pelo_preparo()
returns trigger language plpgsql security definer set search_path to 'public' as $function$
declare
  pr public.pedido_promessas%rowtype;
  v_de timestamptz;
  v_ate timestamptz;
  v_delta integer;
  v_conta integer;
begin
  begin
    select * into pr from public.pedido_promessas where order_id = new.id for update;
    if not found then return null; end if;
    v_de := to_timestamp(ceil(extract(epoch from (
              coalesce(new.accepted_at, now()) + make_interval(mins => new.prep_time_minutes + 5)
              + make_interval(secs => coalesce((pr.componentes ->> 'estrada_min')::numeric, 10)::double precision * 60))) / 300.0) * 300);
    v_ate := v_de + interval '10 minutes';
    if v_ate <= pr.prometido_ate_mostrado then return null; end if;
    v_delta := ceil(extract(epoch from (v_ate - pr.prometido_ate_mostrado)) / 60.0)::integer;
    v_conta := least(v_delta, greatest(public._tj_int('tempos_justos_adiamento_teto_min', 15, 0, 120) - pr.adiado_min_garantia, 0));
    update public.pedido_promessas
       set prometido_de = greatest(prometido_de, v_de),
           prometido_ate_mostrado = v_ate,
           prometido_ate_garantia = prometido_ate_garantia + make_interval(mins => v_conta),
           adiado_min_garantia = adiado_min_garantia + v_conta
     where order_id = new.id;
    perform public._pedido_avisar_cliente(new.id, 'promessa_entrega_mudou', 'A loja já está a preparar o teu pedido',
      'Deve chegar entre as ' || to_char(greatest(pr.prometido_de, v_de) at time zone 'Europe/Lisbon', 'HH24:MI')
      || ' e as ' || to_char(v_ate at time zone 'Europe/Lisbon', 'HH24:MI') || '.');
  exception when others then
    perform public._tj_erro('pedido_promessa_pelo_preparo', new.id, sqlerrm);
  end;
  return null;
end $function$;
create or replace trigger zzzzz_pedido_promessa_pelo_preparo after update of prep_time_minutes on public.orders
  for each row when (new.prep_time_minutes is distinct from old.prep_time_minutes and new.prep_time_minutes is not null
                     and new.ready_at_promised is null and new.scheduled_for is null and new.status = 'preparing')
  execute function public._pedido_promessa_pelo_preparo();
revoke all on function public._entrega_sai_junta(text, text) from public, anon, authenticated;
revoke all on function public._ganho_entrega_cheio(public.orders) from public, anon, authenticated;
revoke all on function public._ganho_entrega_junta(public.orders) from public, anon, authenticated;

-- Missão jyosmi-parceiro-2026-12-02: funções da reserva grátis com mesas e do idioma do parceiro.

create or replace function public._reserva_turno(p_restaurant_id text, p_date date, p_meal text)
returns table(inicio time, fim time)
language sql stable security definer set search_path = public as $$
  with d as (
    select business_hours -> (array['sun','mon','tue','wed','thu','fri','sat'])[extract(dow from p_date)::int + 1] as h
    from public.restaurants where id = p_restaurant_id
  )
  select
    case when p_meal = 'lunch' then (h->>'open')::time
         else coalesce(nullif(h->>'break_end','')::time, (h->>'open')::time) end,
    case when p_meal = 'lunch' then coalesce(nullif(h->>'break_start','')::time, (h->>'close')::time)
         else (h->>'close')::time end
  from d
  where h is not null and coalesce((h->>'closed')::boolean, false) = false and h ? 'open' and h ? 'close'
    and p_meal in ('lunch','dinner');
$$;

create or replace function public.client_reserva_mesas_livres(p_restaurant_id text, p_date date, p_meal text, p_people integer)
returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_r record; v_ini time; v_fim time; v_max int; v_hoje date := (now() at time zone 'Europe/Lisbon')::date;
  v_mesas jsonb;
begin
  select id, reservations_enabled, reservation_mode into v_r from public.restaurants where id = p_restaurant_id;
  if v_r.id is null then return jsonb_build_object('ok', false, 'motivo', 'loja_nao_existe'); end if;
  if not coalesce(v_r.reservations_enabled, false) or v_r.reservation_mode <> 'free' then
    return jsonb_build_object('ok', false, 'motivo', 'reservas_desligadas');
  end if;
  if p_people is null or p_people < 1 or p_people > 200 then return jsonb_build_object('ok', false, 'motivo', 'pessoas_invalidas'); end if;
  if p_date < v_hoje or p_date > v_hoje + 60 then return jsonb_build_object('ok', false, 'motivo', 'data_fora_do_prazo'); end if;
  select inicio, fim into v_ini, v_fim from public._reserva_turno(p_restaurant_id, p_date, p_meal);
  if v_ini is null then return jsonb_build_object('ok', false, 'motivo', 'fechado'); end if;

  select max(capacity) into v_max from public.restaurant_tables where restaurant_id = p_restaurant_id and active;
  if v_max is null then return jsonb_build_object('ok', false, 'motivo', 'sem_mesas'); end if;

  if p_people > v_max then
    return jsonb_build_object('ok', true, 'inicio', to_char(v_ini,'HH24:MI'), 'fim', to_char(v_fim - interval '30 minutes','HH24:MI'),
      'large_group', true, 'mesas', '[]'::jsonb, 'max_capacity', v_max);
  end if;

  select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'numero', t.numero, 'capacity', t.capacity,
           'capacity_min', t.capacity_min, 'zona', t.zona) order by t.numero), '[]'::jsonb)
    into v_mesas
  from public.restaurant_tables t
  where t.restaurant_id = p_restaurant_id and t.active
    and p_people between t.capacity_min and t.capacity
    and not exists (
      select 1 from public.reservation_table_assignments a
      join public.reservations x on x.id = a.reservation_id
      where a.table_id = t.id and x.meal = p_meal
        and (x.reserved_for at time zone 'Europe/Lisbon')::date = p_date
        and x.status in ('pending','approved','confirmed','arrived','seated'));

  return jsonb_build_object('ok', true, 'inicio', to_char(v_ini,'HH24:MI'), 'fim', to_char(v_fim - interval '30 minutes','HH24:MI'),
    'large_group', false, 'mesas', v_mesas, 'max_capacity', v_max);
end $$;

create or replace function public.client_create_free_reservation(
  p_restaurant_id text, p_date date, p_meal text, p_time time, p_people integer,
  p_table_id uuid, p_client_name text, p_client_phone text, p_notes text default null)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid(); v_r record; v_ini time; v_fim time; v_max int; v_t record;
  v_when timestamptz; v_id uuid; v_grupo boolean;
begin
  if v_uid is null then raise exception 'auth_required' using errcode = '42501'; end if;
  select id, reservations_enabled, reservation_mode into v_r from public.restaurants where id = p_restaurant_id;
  if v_r.id is null then raise exception 'loja_nao_existe'; end if;
  if not coalesce(v_r.reservations_enabled, false) or v_r.reservation_mode <> 'free' then
    raise exception 'reservas_desligadas' using errcode = '22023';
  end if;
  if p_people is null or p_people < 1 or p_people > 200 then raise exception 'pessoas_invalidas' using errcode = '22023'; end if;
  if length(trim(coalesce(p_client_name,''))) < 2 then raise exception 'nome_obrigatorio' using errcode = '22023'; end if;

  select inicio, fim into v_ini, v_fim from public._reserva_turno(p_restaurant_id, p_date, p_meal);
  if v_ini is null then raise exception 'fechado_neste_turno' using errcode = '22023'; end if;
  if p_time is null or p_time < v_ini or p_time > v_fim - interval '30 minutes' then
    raise exception 'hora_fora_do_turno: % - %', to_char(v_ini,'HH24:MI'), to_char(v_fim - interval '30 minutes','HH24:MI') using errcode = '22023';
  end if;
  v_when := (p_date + p_time) at time zone 'Europe/Lisbon';
  if v_when < now() + interval '30 minutes' then raise exception 'hora_ja_passou' using errcode = '22023'; end if;
  if v_when > now() + interval '61 days' then raise exception 'data_fora_do_prazo' using errcode = '22023'; end if;

  if (select count(*) from public.reservations where client_user_id = v_uid and status = 'pending') >= 3 then
    raise exception 'demasiadas_pendentes' using errcode = '22023';
  end if;
  if exists (select 1 from public.reservations where client_user_id = v_uid and restaurant_id = p_restaurant_id
             and meal = p_meal and (reserved_for at time zone 'Europe/Lisbon')::date = p_date
             and status in ('pending','approved','confirmed')) then
    raise exception 'ja_tem_reserva_neste_turno' using errcode = '22023';
  end if;

  select max(capacity) into v_max from public.restaurant_tables where restaurant_id = p_restaurant_id and active;
  v_grupo := v_max is null or p_people > v_max;

  if not v_grupo then
    if p_table_id is null then raise exception 'escolha_uma_mesa' using errcode = '22023'; end if;
    select * into v_t from public.restaurant_tables where id = p_table_id and restaurant_id = p_restaurant_id and active for update;
    if v_t.id is null then raise exception 'mesa_nao_existe' using errcode = '22023'; end if;
    if p_people < v_t.capacity_min or p_people > v_t.capacity then raise exception 'mesa_nao_serve_o_grupo' using errcode = '22023'; end if;
    if exists (select 1 from public.reservation_table_assignments a join public.reservations x on x.id = a.reservation_id
               where a.table_id = p_table_id and x.meal = p_meal
                 and (x.reserved_for at time zone 'Europe/Lisbon')::date = p_date
                 and x.status in ('pending','approved','confirmed','arrived','seated')) then
      raise exception 'mesa_ocupada' using errcode = '22023';
    end if;
  end if;

  insert into public.reservations (restaurant_id, client_user_id, client_name, client_phone, people, reserved_for,
    notes, status, prepayment_cents, meal, is_group_request, origem)
  values (p_restaurant_id, v_uid, trim(p_client_name), p_client_phone, p_people, v_when,
    nullif(trim(coalesce(p_notes,'')), ''), 'pending', 0, p_meal, v_grupo, 'app')
  returning id into v_id;

  if not v_grupo then
    insert into public.reservation_table_assignments (reservation_id, table_id, is_primary, assigned_by)
    values (v_id, p_table_id, true, v_uid);
  end if;

  return jsonb_build_object('success', true, 'reservation_id', v_id, 'status', 'pending',
    'mesa', case when v_grupo then null else v_t.numero end, 'grupo', v_grupo, 'reserved_for', v_when);
end $$;

create or replace function public.client_cancel_free_reservation(p_reservation_id uuid, p_reason text default null)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_rsv record;
begin
  if v_uid is null then raise exception 'auth_required' using errcode = '42501'; end if;
  select * into v_rsv from public.reservations where id = p_reservation_id for update;
  if v_rsv.id is null then raise exception 'reservation_not_found'; end if;
  if v_rsv.client_user_id <> v_uid then raise exception 'not_your_reservation' using errcode = '42501'; end if;
  if coalesce(v_rsv.prepayment_cents, 0) > 0 then raise exception 'reserva_paga_usa_client_cancel_reservation' using errcode = '22023'; end if;
  if v_rsv.status not in ('pending','approved') then raise exception 'cannot_cancel_status: %', v_rsv.status; end if;
  update public.reservations set status = 'cancelled', cancelled_at = now(), cancel_reason = p_reason where id = p_reservation_id;
  perform public._push_in_app_notification(v_uid, 'cancellation', 'Reserva cancelada',
    'A sua reserva foi cancelada. A mesa ficou livre.', p_reservation_id::text);
  perform public._reservas_pro_notify_partner_push(public._reservas_pro_get_partner_user_id(v_rsv.restaurant_id),
    'reservation_cancelled', 'Reserva cancelada pelo cliente',
    coalesce(v_rsv.client_name,'Cliente') || ' • ' || v_rsv.people || ' pessoas • ' ||
    to_char(v_rsv.reserved_for at time zone 'Europe/Lisbon', 'DD/MM HH24:MI'), p_reservation_id::text);
  return jsonb_build_object('success', true, 'status', 'cancelled');
end $$;

create or replace function public.reserva_mesas_de(p_reservation_ids uuid[])
returns table(reservation_id uuid, numero text)
language sql stable security definer set search_path = public as $$
  select a.reservation_id, t.numero
  from public.reservation_table_assignments a
  join public.restaurant_tables t on t.id = a.table_id
  join public.reservations x on x.id = a.reservation_id
  join public.restaurants r on r.id = x.restaurant_id
  where a.reservation_id = any(p_reservation_ids) and a.is_primary
    and (r.user_ = auth.uid() or r.user_id = auth.uid() or x.client_user_id = auth.uid() or coalesce(public.is_admin(), false));
$$;

create or replace function public.partner_set_lang(p_lang text)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_n int;
begin
  if auth.uid() is null then raise exception 'auth_required' using errcode = '42501'; end if;
  if p_lang not in ('pt','en') then raise exception 'idioma_invalido' using errcode = '22023'; end if;
  update public.restaurants set partner_lang = p_lang where user_ = auth.uid() or user_id = auth.uid();
  get diagnostics v_n = row_count;
  return jsonb_build_object('success', v_n > 0, 'lojas', v_n, 'lang', p_lang);
end $$;

revoke all on function public._reserva_turno(text, date, text) from public;
revoke all on function public.client_reserva_mesas_livres(text, date, text, integer) from public;
revoke all on function public.client_create_free_reservation(text, date, text, time, integer, uuid, text, text, text) from public;
revoke all on function public.client_cancel_free_reservation(uuid, text) from public;
revoke all on function public.reserva_mesas_de(uuid[]) from public;
revoke all on function public.partner_set_lang(text) from public;
grant execute on function public.client_reserva_mesas_livres(text, date, text, integer) to anon, authenticated;
grant execute on function public.client_create_free_reservation(text, date, text, time, integer, uuid, text, text, text) to authenticated;
grant execute on function public.client_cancel_free_reservation(uuid, text) to authenticated;
grant execute on function public.reserva_mesas_de(uuid[]) to authenticated;
grant execute on function public.partner_set_lang(text) to authenticated;
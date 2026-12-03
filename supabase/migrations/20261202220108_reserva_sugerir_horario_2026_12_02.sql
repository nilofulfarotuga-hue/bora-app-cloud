-- Missão reserva-sugerir-horario-2026-12-02: na reserva GRÁTIS (restaurants.reservation_mode = 'free') o
-- parceiro pode, além de aceitar e recusar, sugerir outra hora (e outra mesa livre). Como no TheFork/OpenTable:
-- uma contraproposta de cada vez, com prazo. O cliente aceita (reserva confirmada com a hora e a mesa novas) ou
-- recusa (reserva cancelada, mesa livre). Sem resposta em 30 min, ou até 1 h antes da hora proposta, caduca
-- (reserva cancelada, aviso aos dois). Reservas com sinal de 3 EUR e tudo o que é dinheiro: nada muda aqui.
--
-- Estado durante a proposta: 'suggested_other_time' (já previsto na app, ReservationStatus.suggestedOtherTime).
-- A mesa proposta fica presa para a hora proposta enquanto o cliente decide.

alter table public.reservations
  add column if not exists proposed_for timestamptz,
  add column if not exists proposed_meal text,
  add column if not exists proposed_table_id uuid references public.restaurant_tables(id) on delete set null,
  add column if not exists proposed_at timestamptz,
  add column if not exists proposal_expires_at timestamptz,
  add column if not exists proposal_original_for timestamptz,
  add column if not exists proposal_note text,
  add column if not exists proposal_outcome text;
alter table public.reservations add constraint reservations_proposed_meal_chk
  check (proposed_meal is null or proposed_meal in ('lunch','dinner'));
alter table public.reservations add constraint reservations_proposal_outcome_chk
  check (proposal_outcome is null or proposal_outcome in ('accepted','declined','expired'));
comment on column public.reservations.proposed_for is 'Hora sugerida pelo parceiro (reserva grátis). Vale enquanto status = suggested_other_time.';
comment on column public.reservations.proposal_expires_at is 'Prazo da sugestão: o menor entre 30 min depois de sugerir e 1 h antes da hora sugerida.';
comment on column public.reservations.proposal_original_for is 'Hora que o cliente pediu antes da sugestão (histórico).';
comment on column public.reservations.proposal_outcome is 'Resposta à sugestão: accepted, declined ou expired.';
create index if not exists reservations_proposta_caduca_idx
  on public.reservations (proposal_expires_at) where status = 'suggested_other_time';

-- Os campos da proposta só mudam pelas funções do servidor (o cliente tem UPDATE na própria reserva).
create or replace function public._reservas_campos_mesa_protegidos()
returns trigger language plpgsql set search_path = public as $$
begin
  if current_user in ('authenticated','anon') and not coalesce(public.is_admin(), false) then
    if new.meal is distinct from old.meal
       or new.is_group_request is distinct from old.is_group_request
       or new.origem is distinct from old.origem
       or new.proposed_for is distinct from old.proposed_for
       or new.proposed_meal is distinct from old.proposed_meal
       or new.proposed_table_id is distinct from old.proposed_table_id
       or new.proposed_at is distinct from old.proposed_at
       or new.proposal_expires_at is distinct from old.proposal_expires_at
       or new.proposal_original_for is distinct from old.proposal_original_for
       or new.proposal_note is distinct from old.proposal_note
       or new.proposal_outcome is distinct from old.proposal_outcome then
      raise exception 'reserva_campo_protegido: este campo so muda pelas funcoes do servidor' using errcode = '42501';
    end if;
  end if;
  return new;
end $$;

-- Mesa presa num turno: conta a hora e o turno sugeridos enquanto a sugestão está em aberto.
create or replace function public._reserva_mesa_ocupada(p_table_id uuid, p_date date, p_meal text, p_ignorar uuid default null)
returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.reservation_table_assignments a
    join public.reservations x on x.id = a.reservation_id
    where a.table_id = p_table_id
      and (p_ignorar is null or x.id <> p_ignorar)
      and x.status in ('pending','approved','confirmed','arrived','seated','suggested_other_time')
      and (case when x.status = 'suggested_other_time' then x.proposed_meal else x.meal end) = p_meal
      and ((case when x.status = 'suggested_other_time' then x.proposed_for else x.reserved_for end)
             at time zone 'Europe/Lisbon')::date = p_date);
$$;

-- Turno (almoço/jantar) de uma hora num dia; prefere o turno pedido quando a hora cabe nos dois.
create or replace function public._reserva_turno_da_hora(p_restaurant_id text, p_date date, p_time time, p_preferir text default null)
returns text
language sql stable security definer set search_path = public as $$
  select m.meal
  from unnest(array['lunch','dinner']) as m(meal)
  cross join lateral public._reserva_turno(p_restaurant_id, p_date, m.meal) t
  where t.inicio is not null and p_time >= t.inicio and p_time <= t.fim - interval '30 minutes'
  order by (m.meal = p_preferir) desc nulls last, m.meal = 'dinner'
  limit 1;
$$;

-- As duas funções do cliente passam a contar a mesa presa por uma sugestão em aberto.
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
    and not public._reserva_mesa_ocupada(t.id, p_date, p_meal);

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

  if (select count(*) from public.reservations where client_user_id = v_uid
        and status in ('pending','suggested_other_time')) >= 3 then
    raise exception 'demasiadas_pendentes' using errcode = '22023';
  end if;
  if exists (select 1 from public.reservations where client_user_id = v_uid and restaurant_id = p_restaurant_id
             and (case when status = 'suggested_other_time' then proposed_meal else meal end) = p_meal
             and ((case when status = 'suggested_other_time' then proposed_for else reserved_for end)
                    at time zone 'Europe/Lisbon')::date = p_date
             and status in ('pending','approved','confirmed','suggested_other_time')) then
    raise exception 'ja_tem_reserva_neste_turno' using errcode = '22023';
  end if;

  select max(capacity) into v_max from public.restaurant_tables where restaurant_id = p_restaurant_id and active;
  v_grupo := v_max is null or p_people > v_max;

  if not v_grupo then
    if p_table_id is null then raise exception 'escolha_uma_mesa' using errcode = '22023'; end if;
    select * into v_t from public.restaurant_tables where id = p_table_id and restaurant_id = p_restaurant_id and active for update;
    if v_t.id is null then raise exception 'mesa_nao_existe' using errcode = '22023'; end if;
    if p_people < v_t.capacity_min or p_people > v_t.capacity then raise exception 'mesa_nao_serve_o_grupo' using errcode = '22023'; end if;
    if public._reserva_mesa_ocupada(p_table_id, p_date, p_meal) then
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

-- Parceiro: horas e mesas que pode sugerir para esta reserva (num dia; por defeito o dia pedido).
create or replace function public.partner_reserva_opcoes_sugestao(p_reservation_id uuid, p_date date default null)
returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid(); v_rsv record; v_dia date; v_turnos jsonb := '[]'::jsonb; v_m text;
  v_ini time; v_fim time; v_ini_ant time; v_fim_ant time; v_mesas jsonb; v_mesa_id uuid; v_mesa_num text;
begin
  if v_uid is null then raise exception 'auth_required' using errcode = '42501'; end if;
  select x.*, r.user_ as dono, r.user_id as dono2, r.reservation_mode as modo into v_rsv
  from public.reservations x join public.restaurants r on r.id = x.restaurant_id
  where x.id = p_reservation_id;
  if v_rsv.id is null then raise exception 'reservation_not_found'; end if;
  if v_rsv.dono is distinct from v_uid and v_rsv.dono2 is distinct from v_uid and not coalesce(public.is_admin(), false) then
    raise exception 'not_your_restaurant' using errcode = '42501';
  end if;
  if coalesce(v_rsv.prepayment_cents, 0) > 0 or v_rsv.modo <> 'free' then
    raise exception 'so_reserva_gratis' using errcode = '22023';
  end if;
  v_dia := coalesce(p_date, (v_rsv.reserved_for at time zone 'Europe/Lisbon')::date);

  select t.id, t.numero into v_mesa_id, v_mesa_num
  from public.reservation_table_assignments a join public.restaurant_tables t on t.id = a.table_id
  where a.reservation_id = p_reservation_id and a.is_primary limit 1;

  foreach v_m in array array['lunch','dinner'] loop
    select inicio, fim into v_ini, v_fim from public._reserva_turno(v_rsv.restaurant_id, v_dia, v_m);
    continue when v_ini is null;
    -- Loja sem pausa: almoço e jantar são a mesma janela; mostra-se uma vez.
    continue when v_ini = v_ini_ant and v_fim = v_fim_ant;
    v_ini_ant := v_ini; v_fim_ant := v_fim;
    if v_rsv.is_group_request then
      v_mesas := '[]'::jsonb;
    else
      select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'numero', t.numero, 'capacity', t.capacity,
               'capacity_min', t.capacity_min, 'zona', t.zona, 'atual', t.id is not distinct from v_mesa_id)
               order by t.numero), '[]'::jsonb)
        into v_mesas
      from public.restaurant_tables t
      where t.restaurant_id = v_rsv.restaurant_id and t.active
        and v_rsv.people between t.capacity_min and t.capacity
        and not public._reserva_mesa_ocupada(t.id, v_dia, v_m, p_reservation_id);
    end if;
    v_turnos := v_turnos || jsonb_build_array(jsonb_build_object('meal', v_m,
      'inicio', to_char(v_ini, 'HH24:MI'), 'fim', to_char(v_fim - interval '30 minutes', 'HH24:MI'), 'mesas', v_mesas));
  end loop;

  return jsonb_build_object('ok', true, 'data', v_dia,
    'hora_atual', to_char(v_rsv.reserved_for at time zone 'Europe/Lisbon', 'HH24:MI'),
    'meal_atual', v_rsv.meal, 'mesa_atual', v_mesa_num, 'mesa_atual_id', v_mesa_id,
    'grupo', v_rsv.is_group_request, 'pessoas', v_rsv.people, 'turnos', v_turnos,
    'minimo', to_char((now() + interval '75 minutes') at time zone 'Europe/Lisbon', 'YYYY-MM-DD"T"HH24:MI'));
end $$;

-- Parceiro: sugere outra hora (e, se quiser, outra mesa). Só reservas grátis e pendentes.
create or replace function public.partner_suggest_reservation_time(
  p_reservation_id uuid, p_time time, p_table_id uuid default null, p_date date default null, p_note text default null)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid(); v_rsv record; v_r record; v_dia date; v_meal text; v_when timestamptz; v_expira timestamptz;
  v_mesa_atual uuid; v_mesa uuid; v_t record; v_num text; v_loja text; v_corpo text; v_mesmo_dia boolean;
begin
  if v_uid is null then raise exception 'auth_required' using errcode = '42501'; end if;
  select * into v_rsv from public.reservations where id = p_reservation_id for update;
  if v_rsv.id is null then raise exception 'reservation_not_found'; end if;
  select id, name, user_, user_id, reservation_mode into v_r from public.restaurants where id = v_rsv.restaurant_id;
  if v_r.user_ is distinct from v_uid and v_r.user_id is distinct from v_uid then
    raise exception 'not_your_restaurant' using errcode = '42501';
  end if;
  if v_rsv.status <> 'pending' then raise exception 'reservation_not_pending: %', v_rsv.status using errcode = '22023'; end if;
  if coalesce(v_rsv.prepayment_cents, 0) > 0 or coalesce(v_rsv.prepayment_pi, '') <> '' or v_r.reservation_mode <> 'free' then
    raise exception 'so_reserva_gratis' using errcode = '22023';
  end if;
  if p_time is null then raise exception 'hora_obrigatoria' using errcode = '22023'; end if;

  v_dia := coalesce(p_date, (v_rsv.reserved_for at time zone 'Europe/Lisbon')::date);
  v_meal := public._reserva_turno_da_hora(v_rsv.restaurant_id, v_dia, p_time, v_rsv.meal);
  if v_meal is null then raise exception 'hora_fora_do_horario' using errcode = '22023'; end if;
  v_when := (v_dia + p_time) at time zone 'Europe/Lisbon';
  if v_when = v_rsv.reserved_for then raise exception 'mesma_hora' using errcode = '22023'; end if;
  -- 1 h de folga antes da hora + pelo menos 15 min para o cliente responder.
  if v_when < now() + interval '75 minutes' then raise exception 'hora_muito_perto' using errcode = '22023'; end if;
  if v_when > now() + interval '61 days' then raise exception 'data_fora_do_prazo' using errcode = '22023'; end if;

  select a.table_id into v_mesa_atual from public.reservation_table_assignments a
  where a.reservation_id = p_reservation_id and a.is_primary limit 1;

  if v_rsv.is_group_request then
    if p_table_id is not null then raise exception 'pedido_de_grupo_sem_mesa' using errcode = '22023'; end if;
    v_mesa := null;
  else
    v_mesa := coalesce(p_table_id, v_mesa_atual);
    if v_mesa is null then raise exception 'escolha_uma_mesa' using errcode = '22023'; end if;
    select * into v_t from public.restaurant_tables where id = v_mesa and restaurant_id = v_rsv.restaurant_id and active for update;
    if v_t.id is null then raise exception 'mesa_nao_existe' using errcode = '22023'; end if;
    if v_rsv.people < v_t.capacity_min or v_rsv.people > v_t.capacity then
      raise exception 'mesa_nao_serve_o_grupo' using errcode = '22023';
    end if;
    if public._reserva_mesa_ocupada(v_mesa, v_dia, v_meal, p_reservation_id) then
      raise exception 'mesa_ocupada' using errcode = '22023';
    end if;
    v_num := v_t.numero;
    if v_mesa_atual is null then
      insert into public.reservation_table_assignments (reservation_id, table_id, is_primary, assigned_by)
      values (p_reservation_id, v_mesa, true, v_uid);
    elsif v_mesa_atual <> v_mesa then
      update public.reservation_table_assignments
         set table_id = v_mesa, assigned_at = now(), assigned_by = v_uid
       where reservation_id = p_reservation_id and is_primary;
    end if;
  end if;

  v_expira := least(now() + interval '30 minutes', v_when - interval '1 hour');
  update public.reservations set
    status = 'suggested_other_time',
    proposed_for = v_when, proposed_meal = v_meal, proposed_table_id = v_mesa,
    proposed_at = now(), proposal_expires_at = v_expira,
    proposal_original_for = reserved_for,
    proposal_note = nullif(trim(coalesce(p_note, '')), ''),
    proposal_outcome = null,
    decided_at = now()
  where id = p_reservation_id;

  -- "Jyosmi Sushi não tem mesa às 20:00, propõe às 21:00 (mesa B3). Aceitas? Responde até 19:45."
  v_loja := coalesce(nullif(trim(v_r.name), ''), 'O restaurante');
  v_mesmo_dia := (v_rsv.reserved_for at time zone 'Europe/Lisbon')::date = v_dia;
  v_corpo := v_loja || ' não tem mesa às ' || to_char(v_rsv.reserved_for at time zone 'Europe/Lisbon', 'HH24:MI')
    || ', propõe ' || case when v_mesmo_dia then '' else 'dia ' || to_char(v_dia, 'DD/MM') || ' ' end
    || 'às ' || to_char(v_when at time zone 'Europe/Lisbon', 'HH24:MI')
    || case when v_num is not null then ' (mesa ' || v_num || ')' else '' end
    || '. Aceitas? Responde até ' || to_char(v_expira at time zone 'Europe/Lisbon', 'HH24:MI') || '.';
  perform public._reservas_pro_notify_client_push(v_rsv.client_user_id, 'reservation',
    v_loja || ' sugere outra hora', v_corpo, p_reservation_id::text);

  return jsonb_build_object('success', true, 'status', 'suggested_other_time', 'proposed_for', v_when,
    'meal', v_meal, 'mesa', v_num, 'expires_at', v_expira);
end $$;

-- Fecha uma sugestão (aceite, recusada ou caducada) e avisa os dois. Só a chamam as funções abaixo.
create or replace function public._reserva_proposta_fechar(p_reservation_id uuid, p_resultado text)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_rsv record; v_r record; v_num text; v_en boolean; v_quando text; v_resumo text; v_t_parc text; v_c_parc text;
begin
  if p_resultado not in ('accepted','declined','expired') then raise exception 'resultado_invalido'; end if;
  select * into v_rsv from public.reservations where id = p_reservation_id for update;
  if v_rsv.id is null or v_rsv.status <> 'suggested_other_time' then
    return jsonb_build_object('success', false, 'status', coalesce(v_rsv.status, 'not_found'));
  end if;
  select id, name, partner_lang into v_r from public.restaurants where id = v_rsv.restaurant_id;
  v_en := coalesce(v_r.partner_lang, 'pt') = 'en';
  select t.numero into v_num from public.reservation_table_assignments a join public.restaurant_tables t on t.id = a.table_id
  where a.reservation_id = p_reservation_id and a.is_primary limit 1;
  v_quando := to_char(v_rsv.proposed_for at time zone 'Europe/Lisbon', 'DD/MM HH24:MI');
  v_resumo := coalesce(nullif(v_rsv.client_name, ''), case when v_en then 'Customer' else 'Cliente' end)
    || ' • ' || v_rsv.people || case when v_en then ' people • ' else ' pessoas • ' end || v_quando;

  if p_resultado = 'accepted' then
    update public.reservations set status = 'approved', reserved_for = proposed_for, meal = proposed_meal,
      proposal_outcome = 'accepted', decided_at = now()
    where id = p_reservation_id;
    perform public._push_in_app_notification(v_rsv.client_user_id, 'reservation', 'Reserva confirmada ✅',
      'Vemo-nos a ' || v_quando || case when v_num is not null then ', mesa ' || v_num else '' end || '. Até já!',
      p_reservation_id::text);
    v_t_parc := case when v_en then 'New time accepted ✅' else 'Nova hora aceite ✅' end;
    v_c_parc := v_resumo || case when v_num is not null
      then case when v_en then ' • table ' else ' • mesa ' end || v_num else '' end;
  else
    update public.reservations set status = 'cancelled', cancelled_at = now(), proposal_outcome = p_resultado,
      cancel_reason = case when p_resultado = 'declined' then 'Cliente recusou a hora sugerida'
                           else 'A hora sugerida não teve resposta a tempo' end
    where id = p_reservation_id;
    if p_resultado = 'declined' then
      perform public._push_in_app_notification(v_rsv.client_user_id, 'cancellation', 'Reserva cancelada',
        'Recusaste a hora sugerida. A reserva foi cancelada; podes escolher outra hora na app.', p_reservation_id::text);
      v_t_parc := case when v_en then 'Customer declined the new time' else 'O cliente recusou a nova hora' end;
    else
      perform public._reservas_pro_notify_client_push(v_rsv.client_user_id, 'cancellation', 'Reserva cancelada',
        'Não respondeste a tempo à hora sugerida por ' || coalesce(nullif(trim(v_r.name), ''), 'restaurante')
        || '. A reserva foi cancelada; podes escolher outra hora na app.', p_reservation_id::text);
      v_t_parc := case when v_en then 'Suggested time expired' else 'A hora sugerida caducou' end;
    end if;
    v_c_parc := v_resumo || case when v_en then '. Reservation cancelled, table free.'
                                         else '. Reserva cancelada, mesa livre.' end;
  end if;

  perform public._reservas_pro_notify_partner_push(public._reservas_pro_get_partner_user_id(v_rsv.restaurant_id),
    'reservation_proposal_answer', v_t_parc, v_c_parc, p_reservation_id::text);

  return jsonb_build_object('success', true, 'resultado', p_resultado,
    'status', case when p_resultado = 'accepted' then 'approved' else 'cancelled' end,
    'reserved_for', v_rsv.proposed_for, 'mesa', v_num);
end $$;

-- Cliente: responde à sugestão.
create or replace function public.client_respond_time_proposal(p_reservation_id uuid, p_accept boolean)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_rsv record; v_mesa uuid;
begin
  if v_uid is null then raise exception 'auth_required' using errcode = '42501'; end if;
  if p_accept is null then raise exception 'resposta_obrigatoria' using errcode = '22023'; end if;
  select * into v_rsv from public.reservations where id = p_reservation_id for update;
  if v_rsv.id is null then raise exception 'reservation_not_found'; end if;
  if v_rsv.client_user_id is distinct from v_uid then raise exception 'not_your_reservation' using errcode = '42501'; end if;
  if v_rsv.status <> 'suggested_other_time' then
    raise exception 'sem_sugestao_em_aberto: %', v_rsv.status using errcode = '22023';
  end if;
  if v_rsv.proposal_expires_at <= now() then
    perform public._reserva_proposta_fechar(p_reservation_id, 'expired');
    return jsonb_build_object('success', false, 'status', 'cancelled', 'motivo', 'sugestao_caducou');
  end if;
  if p_accept and not v_rsv.is_group_request then
    select a.table_id into v_mesa from public.reservation_table_assignments a
    where a.reservation_id = p_reservation_id and a.is_primary limit 1;
    if v_mesa is not null and public._reserva_mesa_ocupada(v_mesa,
         (v_rsv.proposed_for at time zone 'Europe/Lisbon')::date, v_rsv.proposed_meal, p_reservation_id) then
      raise exception 'mesa_ocupada' using errcode = '22023';
    end if;
  end if;
  return public._reserva_proposta_fechar(p_reservation_id, case when p_accept then 'accepted' else 'declined' end);
end $$;

-- De minuto a minuto: sugestões sem resposta dentro do prazo caducam (reserva cancelada, aviso aos dois).
create or replace function public._cron_reservas_sugestoes_caducar()
returns integer
language plpgsql security definer set search_path = public as $$
declare v_id uuid; v_n int := 0;
begin
  for v_id in
    select id from public.reservations
    where status = 'suggested_other_time' and proposal_expires_at <= now()
    order by proposal_expires_at
    for update skip locked
  loop
    perform public._reserva_proposta_fechar(v_id, 'expired');
    v_n := v_n + 1;
  end loop;
  return v_n;
end $$;

-- Cancelamento tardio (<2 h): não conta quando vem de uma sugestão recusada ou caducada (não foi o cliente a
-- desistir da hora que pediu). Resto da função igual.
create or replace function public._reservas_pro_trg_late_cancel()
returns trigger
language plpgsql security definer set search_path to 'public' as $function$
declare
  v_partner_user_id uuid;
  v_hours_until numeric;
  v_matched integer;
begin
  if new.status not in ('cancelled_refunded','cancelled_no_refund','cancelled') then
    return new;
  end if;
  if old.status in ('cancelled_refunded','cancelled_no_refund','cancelled') then
    return new;
  end if;
  if old.status = 'suggested_other_time' then
    return new;
  end if;

  v_hours_until := extract(epoch from (new.reserved_for - now())) / 3600;

  if v_hours_until between 0 and 2 then
    v_partner_user_id := _reservas_pro_get_partner_user_id(new.restaurant_id);
    perform _reservas_pro_notify_partner_push(
      v_partner_user_id,
      'reservation_late_cancel',
      'Cancelamento tardio (oportunidade)',
      'Mesa ' || new.people || ' pessoas livre as ' || to_char(new.reserved_for, 'HH24:MI'),
      new.id::text
    );
    perform _reservas_pro_update_client_profile(new.client_user_id, new.restaurant_id, 'late_cancel');
    v_matched := _reservas_pro_match_notify_list(new.restaurant_id, new.reserved_for, new.people);
    if v_matched > 0 then
      perform _reservas_pro_notify_partner_push(
        v_partner_user_id,
        'reservation_notify_dispatched',
        'Notify list activada',
        v_matched || ' clientes notificados — possivel substituicao automatica',
        new.id::text
      );
    end if;
  end if;
  return new;
end;
$function$;

-- Permissões: as três funções públicas só para quem tem sessão; as auxiliares para ninguém de fora.
revoke all on function public._reserva_mesa_ocupada(uuid, date, text, uuid) from public, anon, authenticated;
revoke all on function public._reserva_turno_da_hora(text, date, time, text) from public, anon, authenticated;
revoke all on function public._reserva_proposta_fechar(uuid, text) from public, anon, authenticated;
revoke all on function public._cron_reservas_sugestoes_caducar() from public, anon, authenticated;
revoke all on function public.partner_reserva_opcoes_sugestao(uuid, date) from public, anon;
revoke all on function public.partner_suggest_reservation_time(uuid, time, uuid, date, text) from public, anon;
revoke all on function public.client_respond_time_proposal(uuid, boolean) from public, anon;
grant execute on function public.partner_reserva_opcoes_sugestao(uuid, date) to authenticated;
grant execute on function public.partner_suggest_reservation_time(uuid, time, uuid, date, text) to authenticated;
grant execute on function public.client_respond_time_proposal(uuid, boolean) to authenticated;

select cron.schedule('reservas-sugestoes-caducar', '* * * * *', 'select public._cron_reservas_sugestoes_caducar()');

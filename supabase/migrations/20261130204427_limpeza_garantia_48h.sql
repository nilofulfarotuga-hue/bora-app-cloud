-- Aplicada em produção pela Claude.ai a 30/11/2026 (versão 20261130204427), com o "eu autorizo os três" do Danilo (20:26).
-- Cópia da PROPOSTA-3 (texto de aplicação igual; só o cabeçalho e o bloco de provas do fim mudam).
-- PROPOSTA (NÃO APLICADA) · 30/11/2026 · missão limpeza-extras-2026-11-30, Bloco I (3)
-- Garantia «Não ficou bem? Voltamos em 48 h sem custo».
--   · 1 garantia por limpeza (por grupo, na equipa), pedida até garantia_horas depois de concluída.
--   · O cliente diz o que ficou mal (texto + fotos 'garantia' da PROPOSTA-1) e escolhe a hora.
--   · Cria uma reserva NOVA a 0 € para o cliente, oferecida primeiro à MESMA profissional
--     (requested_cleaner_id). Ela volta sem novo pagamento (cleaner_earnings 0).
--   · Se ela recusar / não responder até ao fim da oferta: passa às outras; quem for é PAGA
--     PELA BORA (preço/h da profissional × duração) e o admin recebe alerta URGENTE.
--
-- MEXE EM DINHEIRO (a Bora paga a outra profissional) → a Claude.ai revê e aplica.
-- Depende da PROPOSTA-1 (definições e fotos) e da PROPOSTA-2 (_cleaning_preco_hora).
--
-- COMO APLICAR: apply_migration limpeza_garantia_48h; copiar para supabase/migrations.
-- PONTO A CONFIRMAR antes de aplicar: o motor de ofertas (_cleaning_next_offer) já respeita
-- requested_cleaner_id (série semanal, 15/10) — a garantia usa o mesmo caminho. A troca para
-- "paga pela Bora" faz-se no gatilho abaixo quando a oferta sai da profissional original.

create table if not exists public.cleaning_garantias (
  id                  uuid primary key default gen_random_uuid(),
  booking_id          uuid not null references public.cleaning_bookings(id),
  grupo_id            uuid not null,          -- team_group_id ou o próprio booking_id
  client_user_id      uuid not null,
  motivo              text not null check (length(trim(motivo)) between 5 and 1000),
  quando              timestamptz not null,
  estado              text not null default 'pedida'
                      check (estado in ('pedida','marcada','outra_profissional','feita','cancelada')),
  nova_booking_id     uuid references public.cleaning_bookings(id),
  cleaner_original_id uuid,
  paga_pela_bora_cents integer not null default 0,
  admin_alertado_em   timestamptz,
  nota_admin          text,
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now(),
  unique (grupo_id)
);
alter table public.cleaning_garantias enable row level security;

alter table public.cleaning_bookings
  add column if not exists garantia_de uuid references public.cleaning_bookings(id);

-- Estado da garantia de uma limpeza (cliente, profissional dela ou admin)
create or replace function public.cleaning_garantia_estado(p_booking_id uuid)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare v_b cleaning_bookings; v_g cleaning_garantias; v_horas int := public._cleaning_q_int('garantia_horas', 48);
        v_fim timestamptz;
begin
  if not public._cleaning_photo_pode(p_booking_id::text) then
    raise exception 'booking_not_yours' using errcode = '42501';
  end if;
  select * into v_b from cleaning_bookings where id = p_booking_id;
  select * into v_g from cleaning_garantias where grupo_id = coalesce(v_b.team_group_id, v_b.id);
  v_fim := coalesce(v_b.done_at, v_b.completed_at) + make_interval(hours => v_horas);
  return jsonb_build_object(
    'ligada', public._cleaning_q_bool('garantia_ligada', false),
    'pode_pedir', public._cleaning_q_bool('garantia_ligada', false)
                  and v_g.id is null and v_b.garantia_de is null
                  and v_b.status in ('done','completed') and now() <= v_fim,
    'ate', v_fim,
    'garantia', case when v_g.id is null then null else to_jsonb(v_g) end);
end $$;

-- O cliente pede a garantia
create or replace function public.cleaning_garantia_pedir(p_booking_id uuid, p_motivo text, p_quando timestamptz)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  v_b cleaning_bookings; v_g cleaning_garantias; v_nova uuid; v_dur int := public._cleaning_q_int('garantia_duracao_min', 60);
  v_horas int := public._cleaning_q_int('garantia_horas', 48);
  v_ant int := public._cleaning_q_int('garantia_antecedencia_horas', 12);
  v_maxd int := public._cleaning_q_int('garantia_max_dias', 7);
begin
  if auth.uid() is null then raise exception 'not_authenticated' using errcode = '42501'; end if;
  if not public._cleaning_q_bool('garantia_ligada', false) then raise exception 'garantia_desligada'; end if;
  select * into v_b from cleaning_bookings where id = p_booking_id for update;
  if v_b.id is null then raise exception 'booking_not_found'; end if;
  if v_b.client_user_id <> auth.uid() then raise exception 'booking_not_yours' using errcode = '42501'; end if;
  if v_b.garantia_de is not null then raise exception 'garantia_de_garantia_nao'; end if;
  if v_b.status not in ('done','completed') then raise exception 'limpeza_ainda_nao_acabou'; end if;
  if now() > coalesce(v_b.done_at, v_b.completed_at) + make_interval(hours => v_horas) then
    raise exception 'garantia_fora_do_prazo';
  end if;
  if p_quando < now() + make_interval(hours => v_ant) or p_quando > now() + make_interval(days => v_maxd) then
    raise exception 'garantia_hora_invalida';
  end if;

  -- idempotente: um segundo toque devolve a mesma garantia
  select * into v_g from cleaning_garantias where grupo_id = coalesce(v_b.team_group_id, v_b.id);
  if v_g.id is not null then return to_jsonb(v_g); end if;

  insert into cleaning_bookings (
    client_user_id, requested_cleaner_id, recurrence, cleaning_type, pricing_mode, home_size, hours,
    scheduled_at, duration_min, address_street, address_city, address_postal, lat, lng, notes,
    products_by, status, payment_method, payment_status,
    base_cents, type_surcharge_cents, recurring_discount_cents, products_fee_cents, total_cents,
    cleaner_earnings_cents, bora_fee_cents, travel_fee_cents, is_test_order, garantia_de, idempotency_key)
  values (
    v_b.client_user_id, v_b.cleaner_id, 'single', v_b.cleaning_type, 'hourly', v_b.home_size, greatest(1, v_dur / 60),
    p_quando, v_dur, v_b.address_street, v_b.address_city, v_b.address_postal, v_b.lat, v_b.lng,
    'GARANTIA: ' || left(trim(p_motivo), 500),
    'client', 'scheduled', 'cash', 'cash_settled',     -- 0 € ao cliente; nada a cobrar nem a acertar
    0, 0, 0, 0, 0,
    0, 0, 0, v_b.is_test_order, v_b.id, 'garantia:' || v_b.id::text)
  returning id into v_nova;

  insert into cleaning_garantias (booking_id, grupo_id, client_user_id, motivo, quando, estado,
                                  nova_booking_id, cleaner_original_id)
  values (v_b.id, coalesce(v_b.team_group_id, v_b.id), auth.uid(), trim(p_motivo), p_quando, 'pedida',
          v_nova, v_b.cleaner_id)
  returning * into v_g;

  perform public._cleaning_notify_admin('Garantia de limpeza pedida',
    'Cliente pediu a garantia da limpeza ' || left(v_b.id::text, 8) || ' para '
    || to_char(p_quando at time zone 'Europe/Lisbon', 'DD/MM HH24:MI') || '. Motivo: ' || left(trim(p_motivo), 120));
  perform public._cleaning_next_offer(v_nova);
  return to_jsonb(v_g);
end $$;

-- Quando a reserva da garantia é aceite: mesma profissional → 'marcada' (0 €);
-- outra → 'outra_profissional', paga pela Bora + alerta URGENTE ao admin.
create or replace function public._cleaning_garantia_on_accept()
returns trigger language plpgsql security definer set search_path to 'public' as $$
declare v_g cleaning_garantias; v_pro int;
begin
  if new.garantia_de is null or new.cleaner_id is null or new.cleaner_id is not distinct from old.cleaner_id then
    return new;
  end if;
  select * into v_g from cleaning_garantias where nova_booking_id = new.id for update;
  if v_g.id is null then return new; end if;
  if new.cleaner_id = v_g.cleaner_original_id then
    update cleaning_garantias set estado = 'marcada', updated_at = now() where id = v_g.id;
  else
    select pro_cents into v_pro from public._cleaning_preco_hora(v_g.booking_id);
    new.cleaner_earnings_cents := round(new.duration_min * v_pro / 60.0)::int;
    new.bora_fee_cents := -new.cleaner_earnings_cents;           -- custo da Bora
    update cleaning_garantias set estado = 'outra_profissional', paga_pela_bora_cents = new.cleaner_earnings_cents,
           admin_alertado_em = now(), updated_at = now() where id = v_g.id;
    perform public._cleaning_notify_admin('⚠️ URGENTE: garantia com outra profissional',
      'A profissional original não pôde voltar. A garantia ' || left(v_g.id::text, 8)
      || ' vai ser feita por outra, paga pela Bora (' || round(new.cleaner_earnings_cents / 100.0, 2) || ' €).');
  end if;
  return new;
end $$;

drop trigger if exists cleaning_garantia_on_accept on public.cleaning_bookings;
create trigger cleaning_garantia_on_accept before update of cleaner_id on public.cleaning_bookings
  for each row execute function public._cleaning_garantia_on_accept();

-- Fecho: quando a visita de garantia fica concluída
create or replace function public._cleaning_garantia_on_done()
returns trigger language plpgsql security definer set search_path to 'public' as $$
begin
  if new.garantia_de is not null and new.status in ('done','completed') and old.status is distinct from new.status then
    update cleaning_garantias set estado = 'feita', updated_at = now()
     where nova_booking_id = new.id and estado <> 'feita';
  end if;
  return new;
end $$;
drop trigger if exists cleaning_garantia_on_done on public.cleaning_bookings;
create trigger cleaning_garantia_on_done after update of status on public.cleaning_bookings
  for each row execute function public._cleaning_garantia_on_done();

-- Painel
create or replace function public.admin_cleaning_garantias(p_estado text default null)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
begin
  if not public.is_admin() then raise exception 'forbidden' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(to_jsonb(g) || jsonb_build_object(
            'nova_status', nb.status, 'nova_cleaner_id', nb.cleaner_id,
            'cliente_email', u.email) order by g.created_at desc)
     from cleaning_garantias g
     left join cleaning_bookings nb on nb.id = g.nova_booking_id
     left join auth.users u on u.id = g.client_user_id
    where p_estado is null or g.estado = p_estado), '[]'::jsonb);
end $$;

create or replace function public.admin_cleaning_garantia_nota(p_id uuid, p_nota text, p_cancelar boolean default false)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v_g cleaning_garantias;
begin
  if not public.is_admin() then raise exception 'forbidden' using errcode = '42501'; end if;
  update cleaning_garantias set nota_admin = p_nota,
         estado = case when p_cancelar and estado in ('pedida','marcada','outra_profissional') then 'cancelada' else estado end,
         updated_at = now()
   where id = p_id returning * into v_g;
  if p_cancelar and v_g.nova_booking_id is not null then
    update cleaning_bookings set status = 'cancelled_client', cancelled_at = now(), cancelled_by = 'admin',
           cancel_reason = 'garantia cancelada pelo admin'
     where id = v_g.nova_booking_id and status in ('scheduled','accepted');
  end if;
  insert into admin_audit_log (admin_id, action, entity_type, entity_id_text, details)
  values (auth.uid(), 'cleaning_garantia_nota', 'cleaning_garantias', p_id::text,
          jsonb_build_object('nota', p_nota, 'cancelar', p_cancelar));
  return to_jsonb(v_g);
end $$;

revoke execute on function public._cleaning_garantia_on_accept() from public, anon, authenticated;
revoke execute on function public._cleaning_garantia_on_done() from public, anon, authenticated;
revoke execute on function public.cleaning_garantia_estado(uuid) from public, anon;
revoke execute on function public.cleaning_garantia_pedir(uuid, text, timestamptz) from public, anon;
revoke execute on function public.admin_cleaning_garantias(text) from public, anon;
revoke execute on function public.admin_cleaning_garantia_nota(uuid, text, boolean) from public, anon;
grant execute on function public.cleaning_garantia_estado(uuid) to authenticated;
grant execute on function public.cleaning_garantia_pedir(uuid, text, timestamptz) to authenticated;
grant execute on function public.admin_cleaning_garantias(text) to authenticated;
grant execute on function public.admin_cleaning_garantia_nota(uuid, text, boolean) to authenticated;

-- PROVAS (transação + ROLLBACK, conta de teste):
--   1) limpeza 'completed' há 2 h → cleaning_garantia_pedir(...) cria cleaning_garantias 'pedida'
--      e reserva nova total_cents 0, requested_cleaner_id = profissional original.
--   2) repetir o pedido → devolve a MESMA garantia (unique grupo_id).
--   3) update cleaner_id = original → estado 'marcada', cleaner_earnings 0.
--   4) update cleaner_id = outra → estado 'outra_profissional', cleaner_earnings = duração × pro/h,
--      bora_fee negativo, admin_notifications com «URGENTE».
--   5) limpeza concluída há 50 h → 'garantia_fora_do_prazo'.
-- A CONFIRMAR pela Claude.ai: (a) o acerto semanal da profissional soma cleaner_earnings_cents de
-- reservas 'cash_settled'? Se não, a parte paga pela Bora tem de entrar no acerto por outra via;
-- (b) os gatilhos trg_00a_exige_contacto e trg_cleaning_paid_offer com uma reserva 'cash_settled' a 0 € (o _cleaning_next_offer é chamado à mão no fim do pedido).

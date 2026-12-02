-- Missão jyosmi-parceiro-2026-12-02 (Blocos 1 e 2): colunas novas.
alter table public.restaurants
  add column if not exists partner_lang text not null default 'pt',
  add column if not exists reservation_mode text not null default 'prepaid';
alter table public.restaurants add constraint restaurants_partner_lang_chk check (partner_lang in ('pt','en'));
alter table public.restaurants add constraint restaurants_reservation_mode_chk check (reservation_mode in ('prepaid','free'));
comment on column public.restaurants.partner_lang is 'Idioma do painel do parceiro (pt/en). Muda pelo botão PT/EN do painel ou pelo admin.';
comment on column public.restaurants.reservation_mode is 'prepaid = sinal de 3 EUR (regra geral); free = reserva grátis, sem pagamento (ex.: Jyosmi, 02/12/2026).';

alter table public.restaurant_tables add column if not exists capacity_min integer not null default 1;
alter table public.restaurant_tables add constraint restaurant_tables_capacity_min_chk check (capacity_min >= 1 and capacity_min <= capacity);
comment on column public.restaurant_tables.capacity_min is 'Mínimo de pessoas para esta mesa (ex.: mesa de 4 só a partir de 3).';

alter table public.reservations
  add column if not exists meal text,
  add column if not exists is_group_request boolean not null default false,
  add column if not exists origem text not null default 'app';
alter table public.reservations add constraint reservations_meal_chk check (meal is null or meal in ('lunch','dinner'));
alter table public.reservations add constraint reservations_origem_chk check (origem in ('app','whatsapp','admin','telefone'));

create or replace function public._reservas_campos_mesa_protegidos()
returns trigger language plpgsql set search_path = public as $$
begin
  if current_user in ('authenticated','anon') and not coalesce(public.is_admin(), false) then
    if new.meal is distinct from old.meal
       or new.is_group_request is distinct from old.is_group_request
       or new.origem is distinct from old.origem then
      raise exception 'reserva_campo_protegido: este campo so muda pelas funcoes do servidor' using errcode = '42501';
    end if;
  end if;
  return new;
end $$;
create trigger trg_00b_reservas_campos_mesa before update on public.reservations
  for each row execute function public._reservas_campos_mesa_protegidos();

-- Loja em modo grátis nunca recebe reserva com sinal (uma app antiga abriria o fluxo pago).
create or replace function public._reservas_loja_gratis_sem_sinal()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if coalesce(new.prepayment_cents, 0) > 0
     and exists (select 1 from public.restaurants r where r.id = new.restaurant_id and r.reservation_mode = 'free') then
    raise exception 'RESERVA_GRATIS: nesta loja a reserva e gratis; atualize a app Bora para reservar.'
      using errcode = 'P0001', hint = 'RESERVA_GRATIS';
  end if;
  return new;
end $$;
create trigger trg_00c_reservas_loja_gratis before insert on public.reservations
  for each row execute function public._reservas_loja_gratis_sem_sinal();
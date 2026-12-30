-- 30/12/2026 (Danilo, Ovos Fulfaro): "A caminho" pode ser marcado por outro
-- aparelho (painel no PC, Claude). Nesse caso o telemóvel de quem entrega não
-- partilha a posição por entrega_propria_posicao. Se quem entrega também é
-- estafeta com a app ligada, a posição dele passa para o pedido enquanto está
-- a caminho (máx. 90 min, como em entrega_propria_posicao). Não mexe em
-- dinheiro nem atribui estafeta ao pedido.
create table if not exists public.entrega_propria_quem_entrega (
  restaurant_id text primary key references public.restaurants(id) on delete cascade,
  driver_user_id uuid not null,
  criado_em timestamptz not null default now()
);
alter table public.entrega_propria_quem_entrega enable row level security;
revoke all on public.entrega_propria_quem_entrega from anon, authenticated;
create index if not exists entrega_propria_quem_entrega_driver_idx
  on public.entrega_propria_quem_entrega (driver_user_id);

create or replace function public._entrega_propria_segue_estafeta()
returns trigger language plpgsql security definer set search_path to 'public' as $f$
begin
  if coalesce(new.latitude, 0) = 0 and coalesce(new.longitude, 0) = 0 then return null; end if;
  if not exists (select 1 from public.entrega_propria_quem_entrega q where q.driver_user_id = new.driver_id) then
    return null;
  end if;
  update public.orders o
     set driver_lat = new.latitude, driver_lng = new.longitude
    from public.entrega_propria_quem_entrega q
   where q.driver_user_id = new.driver_id
     and o.restaurant_id = q.restaurant_id
     and o.status = 'onTheWay'
     and coalesce(o.status_updated_at, o.created_at) > now() - interval '90 minutes';
  return null;
exception when others then
  raise notice '_entrega_propria_segue_estafeta: %', sqlerrm;
  return null;
end $f$;
revoke all on function public._entrega_propria_segue_estafeta() from public, anon, authenticated;

drop trigger if exists trg_entrega_propria_segue_estafeta on public.driver_locations;
create trigger trg_entrega_propria_segue_estafeta
  after insert or update of latitude, longitude on public.driver_locations
  for each row execute function public._entrega_propria_segue_estafeta();

-- Primeira posição logo ao marcar "A caminho" (se tiver menos de 5 minutos).
create or replace function public._entrega_propria_primeira_posicao()
returns trigger language plpgsql security definer set search_path to 'public' as $f$
declare v_lat double precision; v_lng double precision;
begin
  select l.latitude, l.longitude into v_lat, v_lng
    from public.entrega_propria_quem_entrega q
    join public.driver_locations l on l.driver_id = q.driver_user_id
   where q.restaurant_id = new.restaurant_id
     and l.is_online and l.last_updated > now() - interval '5 minutes';
  if found then
    new.driver_lat := v_lat;
    new.driver_lng := v_lng;
  end if;
  return new;
exception when others then
  raise notice '_entrega_propria_primeira_posicao: %', sqlerrm;
  return new;
end $f$;
revoke all on function public._entrega_propria_primeira_posicao() from public, anon, authenticated;

drop trigger if exists trg_entrega_propria_primeira_posicao on public.orders;
create trigger trg_entrega_propria_primeira_posicao
  before update of status on public.orders
  for each row when (new.status = 'onTheWay' and old.status is distinct from 'onTheWay' and new.driver_id is null)
  execute function public._entrega_propria_primeira_posicao();

insert into public.entrega_propria_quem_entrega (restaurant_id, driver_user_id)
select 'ovos-frescos-guarda', '4f61dd31-5e9e-4a7c-a557-7d53d2ceded7'
 where exists (select 1 from public.restaurants where id = 'ovos-frescos-guarda')
on conflict (restaurant_id) do update set driver_user_id = excluded.driver_user_id;

-- B20 · base de brincar para a prova LOCAL (Postgres 16 do contentor).
-- Só o que a PROPOSTA usa de produção, lido por SELECT a 06/12/2026 em
-- information_schema.columns / pg_policies / pg_proc (projeto ojykpzwqrtusfeakzrna):
--   restaurants(id text, user_ uuid, user_id uuid, name text, email text)   <- DUAS colunas de dono
--   orders(id text, restaurant_id text, status text, subtotal numeric, total numeric, created_at timestamptz)
--     + as 3 políticas SELECT de produção (orders_select_partner/_client/_admin)
--   products(id text, restaurant_id text, name, price) + as políticas de dono de produção:
--     products_public_read (select true), products_update_owner (user_id),
--     products_update_own_restaurant (user_ ou is_admin), products_insert_owner (user_id),
--     products_write_own_restaurant (user_ ou is_admin)
--   platform_settings(key, value jsonb, description, category, ...)
--   auth.uid() / auth.role() (iguais às de produção), is_admin() (raw_app_meta_data.role = admin).
-- NÃO é para aplicar em lado nenhum além da base descartável da prova.

do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin bypassrls; end if;
end $$;

create extension if not exists pgcrypto;
-- Como no Supabase: tabelas novas no public dão tudo a anon/authenticated/service_role
-- e funções novas dão EXECUTE a public (por isso a PROPOSTA tem de tirar à mão).
alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
create schema auth;
grant usage on schema public, auth to anon, authenticated, service_role;

create table auth.users (id uuid primary key, email text, raw_app_meta_data jsonb default '{}'::jsonb);
insert into auth.users (id, email, raw_app_meta_data) values
  ('00000000-0000-0000-0000-00000000000a', 'admin@prova.local', '{"role":"admin"}'),
  ('00000000-0000-0000-0000-0000000000d1', 'dono@prova.local', '{}'),
  ('00000000-0000-0000-0000-0000000000d2', 'outro-dono@prova.local', '{}'),
  ('00000000-0000-0000-0000-0000000000f1', 'funcionario@prova.local', '{}'),
  ('00000000-0000-0000-0000-0000000000f2', 'gerente@prova.local', '{}'),
  ('00000000-0000-0000-0000-00000000000c', 'cliente@prova.local', '{}');

create function auth.uid() returns uuid language sql stable as $$
  select coalesce(nullif(current_setting('request.jwt.claim.sub', true), ''),
    (nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub'))::uuid
$$;
create function auth.role() returns text language sql stable as $$
  select coalesce(nullif(current_setting('request.jwt.claim.role', true), ''),
    (nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'role'))::text
$$;
grant execute on function auth.uid(), auth.role() to anon, authenticated, service_role;

create function public.is_admin() returns boolean
language plpgsql stable security definer set search_path to 'public' as $$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null then return false; end if;
  return exists (select 1 from auth.users where id = v_uid and coalesce(raw_app_meta_data->>'role','') = 'admin');
end $$;
grant execute on function public.is_admin() to anon, authenticated, service_role;

create table public.platform_settings (
  key text primary key, value jsonb not null, description text, category text,
  updated_at timestamptz not null default now(), updated_by uuid, is_secret boolean not null default false);

-- O dono d1 tem DUAS lojas: uma pela coluna user_ (antiga) e outra pela user_id (nova).
create table public.restaurants (id text primary key default gen_random_uuid(), user_ uuid, user_id uuid, name text, email text);
insert into public.restaurants (id, user_, user_id, name) values
  ('loja-1', '00000000-0000-0000-0000-0000000000d1', null, 'Tasca de Prova'),
  ('loja-3', null, '00000000-0000-0000-0000-0000000000d1', 'Tasca de Prova II'),
  ('loja-2', null, '00000000-0000-0000-0000-0000000000d2', 'Outra Loja');

create table public.orders (
  id text primary key, restaurant_id text, status text, subtotal numeric, total numeric,
  user_id uuid, created_at timestamptz not null default now());
insert into public.orders (id, restaurant_id, status, subtotal, total) values
  ('p1', 'loja-1', 'delivered', 20.00, 23.50),
  ('p2', 'loja-1', 'delivered', 12.50, 15.00),
  ('p3', 'loja-1', 'cancelled', 99.00, 99.00),
  ('p4', 'loja-2', 'delivered', 40.00, 44.00);
-- A RLS de orders é zona protegida (não se mexe). Na base de brincar copiam-se as
-- políticas de LEITURA que produção tem (pg_policies lido por SELECT a 06/12/2026):
-- orders_select_partner (parceiro_minhas_lojas: user_id OU user_), orders_select_client
-- e orders_select_admin. Assim a prova 9c compara o dono (lê) com o funcionário (não lê),
-- em vez de uma tabela que não deixava ninguém ler.
create function public.parceiro_minhas_lojas() returns setof text
language sql stable security definer set search_path to 'public' as $$
  select r.id from public.restaurants r
   where auth.uid() is not null and (r.user_id = auth.uid() or r.user_ = auth.uid());
$$;
grant execute on function public.parceiro_minhas_lojas() to authenticated;
alter table public.orders enable row level security;
create policy orders_select_admin on public.orders for select to authenticated
  using ((select is_admin()));
create policy orders_select_client on public.orders for select to authenticated
  using (auth.uid() = user_id);
create policy orders_select_partner on public.orders for select to authenticated
  using (restaurant_id in (select parceiro_minhas_lojas()));

create table public.products (id text primary key, restaurant_id text, name text, price numeric);
insert into public.products (id, restaurant_id, name, price) values
  ('prato-1', 'loja-1', 'Bacalhau à Brás', 12.5),
  ('prato-2', 'loja-2', 'Francesinha', 11);
alter table public.products enable row level security;
create policy products_public_read on public.products for select using (true);
create policy products_update_owner on public.products for update
  using (auth.uid() = (select r.user_id from restaurants r where r.id = products.restaurant_id))
  with check (auth.uid() = (select r.user_id from restaurants r where r.id = products.restaurant_id));
create policy products_update_own_restaurant on public.products for update to authenticated
  using ((restaurant_id in (select r.id from restaurants r where r.user_ = auth.uid())) or is_admin())
  with check ((restaurant_id in (select r.id from restaurants r where r.user_ = auth.uid())) or is_admin());
create policy products_insert_owner on public.products for insert
  with check (auth.uid() = (select r.user_id from restaurants r where r.id = products.restaurant_id));
create policy products_write_own_restaurant on public.products for insert to authenticated
  with check ((restaurant_id in (select r.id from restaurants r where r.user_ = auth.uid())) or is_admin());
grant all on public.products, public.restaurants, public.platform_settings, public.orders to service_role;

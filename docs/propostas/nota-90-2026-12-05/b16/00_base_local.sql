-- B16 · base de brincar para a prova LOCAL (Postgres 16 do contentor).
-- Só o que a PROPOSTA usa, com os nomes e tipos lidos de produção por SELECT
-- em information_schema.columns a 06/12/2026: restaurants, orders,
-- order_status_events, ratings, products, product_view_daily,
-- platform_settings, o tipo cancellation_reason_code e as funções is_admin e
-- is_demo_restaurant (esta última simplificada: em produção também olha para
-- emails e utilizadores de demonstração).
-- NÃO é para aplicar em lado nenhum além da base descartável da prova.

do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin bypassrls; end if;
end $$;

create schema auth;
grant usage on schema public, auth to anon, authenticated, service_role;

create table auth.users (id uuid primary key, email text, raw_app_meta_data jsonb default '{}'::jsonb);
insert into auth.users (id, email, raw_app_meta_data) values
  ('00000000-0000-0000-0000-00000000000a', 'admin@prova.local', '{"role":"admin"}'),
  ('00000000-0000-0000-0000-0000000000b1', 'dono-jyosmi@prova.local', '{}'),
  ('00000000-0000-0000-0000-0000000000b2', 'dona-a@prova.local', '{}'),
  ('00000000-0000-0000-0000-0000000000b3', 'dono-b@prova.local', '{}'),
  ('00000000-0000-0000-0000-00000000000c', 'cliente@prova.local', '{}');

create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
$$;
grant execute on function auth.uid() to anon, authenticated;

-- igual a produção (sem a lista de emails do dono)
create function public.is_admin() returns boolean
language plpgsql stable security definer set search_path to 'public' as $$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null then return false; end if;
  return exists (select 1 from auth.users
                  where id = v_uid and coalesce(raw_app_meta_data->>'role','') = 'admin');
end $$;

create table public.platform_settings (
  key text primary key, value jsonb not null, description text, category text,
  updated_at timestamptz default now(), updated_by uuid, is_secret boolean not null default false);
alter table public.platform_settings enable row level security;

create table public.restaurants (
  id text primary key, created_at timestamptz default now(), user_ uuid, name text,
  user_id uuid, is_partner boolean default false, email text);
alter table public.restaurants enable row level security;

create function public.is_demo_restaurant(p_restaurant_id text) returns boolean
language sql stable security definer set search_path to 'public' as $$
  select coalesce(p_restaurant_id = 'demo-parceiro-loja', false)
$$;

create type public.cancellation_reason_code as enum (
  'address_invalid', 'client_request', 'driver_unavailable', 'food_quality_issue',
  'fraud_suspected', 'other', 'partner_unable', 'payment_failed', 'system_error');

create table public.orders (
  id text primary key default gen_random_uuid()::text,
  created_at timestamptz default now(), user_id uuid, status text,
  subtotal numeric, scheduled_for timestamptz, is_test_order boolean,
  cancellation_reason_code public.cancellation_reason_code,
  restaurant_id text, items jsonb, delivered_at timestamptz,
  payment_status text, accepted_at timestamptz);
alter table public.orders enable row level security;

create table public.order_status_events (
  id bigserial primary key, order_id text, from_status text, to_status text,
  actor_uid uuid, source text, occurred_at timestamptz default now(), metadata jsonb);
alter table public.order_status_events enable row level security;

create table public.ratings (
  id uuid primary key default gen_random_uuid(), created_at timestamptz default now(),
  order_id uuid, driver_id uuid, rating numeric, comment text, subject_type text,
  subject_id text, stars smallint, rater_user_id uuid);
alter table public.ratings enable row level security;

create table public.products (id text primary key, restaurant_id text, name text);
alter table public.products enable row level security;

create table public.product_view_daily (
  product_id text not null, restaurant_id text not null,
  day date not null default ((now() at time zone 'Europe/Lisbon')::date),
  user_id uuid not null, primary key (product_id, day, user_id));
alter table public.product_view_daily enable row level security;

-- Como no Supabase: funções novas ficam com EXECUTE para todos até alguém tirar.
alter default privileges in schema public grant execute on functions to anon, authenticated, service_role;

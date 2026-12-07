-- B17 · base de brincar para a prova LOCAL (Postgres 16 do contentor).
-- Só o que a PROPOSTA usa de produção, lido por SELECT a 06/12/2026 em
-- information_schema.columns / pg_policies / pg_proc:
--   products(id text, restaurant_id text, name, description, is_available,
--            diet_tags text[] not null default '{}', diet_tags_source, diet_tags_at, photo_url, category)
--   restaurants(id text, user_ uuid, user_id uuid, name)
--   platform_settings(key, value jsonb, description, category, updated_at, updated_by, is_secret)
--   ia_robos_regra(robo, classe, nota, atualizado_em)
--   auth.uid() / auth.role() (iguais às de produção), is_admin().
--   Política de leitura de products em produção: products_public_read (true).
-- NÃO é para aplicar em lado nenhum além da base descartável da prova.

do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin bypassrls; end if;
end $$;

create extension if not exists pgcrypto;
-- Como no Supabase: tabelas novas no public dão tudo a anon/authenticated/service_role
-- (por isso a PROPOSTA tem de tirar à mão).
alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
create schema auth;
grant usage on schema public, auth to anon, authenticated, service_role;

create table auth.users (id uuid primary key, email text, raw_app_meta_data jsonb default '{}'::jsonb);
insert into auth.users (id, email, raw_app_meta_data) values
  ('00000000-0000-0000-0000-00000000000a', 'admin@prova.local', '{"role":"admin"}'),
  ('00000000-0000-0000-0000-0000000000d1', 'dono@prova.local', '{}'),
  ('00000000-0000-0000-0000-0000000000d2', 'outro-dono@prova.local', '{}'),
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
insert into public.platform_settings (key, value) values
  ('claude_robos', '{"ligado": true, "edge-etiquetas-menu": {"usar": true, "modelo": "claude-haiku-5-5"}}');

create table public.ia_robos_regra (
  robo text primary key,
  classe text not null check (classe in ('pessoas', 'privado', 'jai', 'interno')),
  nota text, atualizado_em timestamptz not null default now());

create table public.restaurants (id text primary key default gen_random_uuid(), user_ uuid, user_id uuid, name text);
insert into public.restaurants (id, user_, user_id, name) values
  ('loja-1', '00000000-0000-0000-0000-0000000000d1', null, 'Tasca de Prova'),
  ('loja-2', null, '00000000-0000-0000-0000-0000000000d2', 'Outra Loja');

create table public.products (
  id text primary key default gen_random_uuid(), restaurant_id text, name text, description text,
  is_available boolean, diet_tags text[] not null default '{}'::text[], diet_tags_source text,
  diet_tags_at timestamptz, photo_url text, category text);
insert into public.products (id, restaurant_id, name, description, is_available, photo_url) values
  ('prato-1', 'loja-1', 'Bacalhau à Brás', 'Bacalhau', true, 'https://exemplo/foto-real-1.jpg'),
  ('prato-2', 'loja-1', 'Salada da horta', null, true, 'https://exemplo/foto-real-2.jpg'),
  ('prato-3', 'loja-2', 'Francesinha', 'Molho picante', true, null);
alter table public.products enable row level security;
create policy products_public_read on public.products for select using (true);
grant select on public.products to anon, authenticated;
grant all on public.products, public.restaurants, public.platform_settings to service_role;

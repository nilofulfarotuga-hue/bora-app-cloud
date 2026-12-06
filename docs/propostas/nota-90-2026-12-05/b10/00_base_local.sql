-- nota-90 B10 — base para a prova LOCAL (Postgres 16 de usar e deitar fora, NÃO é produção).
-- Recria só o que a proposta precisa: as tabelas mínimas (colunas e tipos lidos em produção a
-- 05/12/2026: orders.id/restaurant_id TEXT, orders.user_id UUID, orders.items JSONB com
-- productId; products.id/restaurant_id TEXT; restaurants.id TEXT) e as funções de produção
-- que a proposta chama (is_admin sem a lista de e-mails, _admin_op_guard igual,
-- lojas_escondidas_para_mim como duplo que lê uma tabela de brincar).
-- net.http_post e cron.schedule são duplos: escrevem numa tabela em vez de chamar a Edge / o pg_cron.

do $papeis$
begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin bypassrls; end if;
end $papeis$;

grant usage on schema public to anon, authenticated, service_role;

create schema auth;
create table auth.users (id uuid primary key, email text, raw_app_meta_data jsonb default '{}'::jsonb);
create or replace function auth.uid() returns uuid language sql stable as $$
  select coalesce(
    nullif(current_setting('request.jwt.claim.sub', true), ''),
    (nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub')
  )::uuid
$$;
create or replace function auth.jwt() returns jsonb language sql stable as $$
  select coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb
$$;
grant usage on schema auth to anon, authenticated, service_role;
grant select on auth.users to anon, authenticated, service_role;

create schema vault;
create table vault.decrypted_secrets (name text primary key, decrypted_secret text);
insert into vault.decrypted_secrets values ('project_url', 'http://local'), ('service_role_key', 'chave-local');

create schema net;
create table net.fila (id bigserial primary key, url text, body jsonb);
create or replace function net.http_post(url text, headers jsonb, body jsonb, timeout_milliseconds integer default 5000)
returns bigint language plpgsql as $$
declare v bigint;
begin
  insert into net.fila (url, body) values (url, body) returning id into v;
  return v;
end $$;

create schema cron;
create table cron.job (jobid bigserial primary key, jobname text unique, schedule text, command text);
create or replace function cron.schedule(job_name text, schedule text, command text)
returns bigint language plpgsql as $$
declare v bigint;
begin
  insert into cron.job (jobname, schedule, command) values (job_name, schedule, command)
  on conflict (jobname) do update set schedule = excluded.schedule, command = excluded.command
  returning jobid into v;
  return v;
end $$;
create or replace function cron.unschedule(job_name text)
returns boolean language plpgsql as $$
begin
  delete from cron.job where jobname = job_name;
  return found;
end $$;

create table public.platform_settings (
  key text primary key, value jsonb not null, description text, category text,
  updated_at timestamptz not null default now(), updated_by uuid references auth.users(id),
  is_secret boolean not null default false, created_at timestamptz not null default now());
create table public.admin_audit_log (id uuid default gen_random_uuid(), admin_id uuid, admin_email text, action text not null,
  entity_type text, entity_id uuid, details jsonb not null, ip_address text,
  created_at timestamptz not null default now(), entity_id_text text);
create table public.restaurants (
  id text primary key, name text not null, category text, cuisine_type text,
  approval_status text default 'approved', is_online boolean default true,
  is_active_admin boolean default true, coming_soon boolean default false, avg_rating numeric);
create table public.products (
  id text primary key, restaurant_id text not null, name text not null, is_available boolean default true);
create table public.orders (
  id text primary key, user_id uuid, restaurant_id text, status text, items jsonb,
  created_at timestamptz not null default now());
create table public.lojas_escondidas_de_brincar (user_id uuid, restaurant_id text);

-- duplo: em produção devolve as lojas que esta pessoa não pode ver
create or replace function public.lojas_escondidas_para_mim() returns text[]
language sql stable security definer set search_path to 'public' as $$
  select coalesce(array_agg(l.restaurant_id), '{}'::text[])
    from public.lojas_escondidas_de_brincar l where l.user_id = auth.uid()
$$;

-- ===== cópias de produção (05/12/2026) =====
CREATE OR REPLACE FUNCTION public.is_admin()
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_uid UUID := auth.uid();
BEGIN
  IF v_uid IS NULL THEN RETURN false; END IF;
  RETURN EXISTS (
    SELECT 1 FROM auth.users
    WHERE id = v_uid
      AND (
        COALESCE(raw_app_meta_data->>'role','') = 'admin'
      )
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public._admin_op_guard()
 RETURNS TABLE(admin_id uuid, admin_email text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_uid uuid; v_email text; v_app_role text;
begin
  v_uid := auth.uid();
  if v_uid is null then
    raise exception 'admin_required: not authenticated' using errcode = '42501';
  end if;
  v_email := coalesce(
    auth.jwt() ->> 'email',
    auth.jwt() -> 'user_metadata' ->> 'email'
  );
  v_app_role := auth.jwt() -> 'app_metadata' ->> 'role';
  if v_app_role is distinct from 'admin' and not public.is_admin() then
    raise exception 'admin_required: app_metadata.role=% (need admin)',
      coalesce(v_app_role, 'NULL') using errcode = '42501';
  end if;
  return query select v_uid, v_email;
end;
$function$;

-- ===== gente e lojas de brincar =====
insert into auth.users (id, email, raw_app_meta_data) values
  ('00000000-0000-0000-0000-00000000000a', 'admin@local', '{"role":"admin"}'),
  ('00000000-0000-0000-0000-0000000000a1', 'ana@local', '{}'),
  ('00000000-0000-0000-0000-0000000000b2', 'bruno@local', '{}'),
  ('00000000-0000-0000-0000-0000000000c3', 'carla@local', '{}');

insert into public.restaurants (id, name, category, cuisine_type, approval_status, is_online, coming_soon, avg_rating) values
  ('piz-1', 'Pizzaria Um',        'restaurant',  'Pizzas · Massas', 'approved', true,  false, 4.2),
  ('piz-2', 'Pizzaria Dois',      'restaurant',  'Pizzas · Forno a lenha', 'approved', true, false, 4.8),
  ('piz-3', 'Pizzaria Em Breve',  'restaurant',  'Pizzas', 'approved', true, true, 5.0),
  ('piz-4', 'Pizzaria Por Aprovar','restaurant', 'Pizzas', 'pending',  true, false, 5.0),
  ('piz-5', 'Pizzaria Escondida', 'restaurant',  'Pizzas', 'approved', true, false, 4.9),
  ('sus-1', 'Sushi Um',           'restaurant',  'Sushi · Japonesa', 'approved', true, false, 4.5),
  ('mer-1', 'Mercado Um',         'supermarket', 'Supermercado', 'approved', true, false, null),
  ('fec-1', 'Loja Desligada',     'restaurant',  'Pizzas', 'approved', false, false, 4.0);

insert into public.products (id, restaurant_id, name, is_available) values
  ('p-marg',   'piz-1', 'Pizza Margherita', true),
  ('p-diav',   'piz-1', 'Pizza Diavola', true),
  ('p-esgot',  'piz-1', 'Pizza Esgotada', false),
  ('p-sushi',  'sus-1', 'Combinado 12 peças', true),
  ('p-leite',  'mer-1', 'Leite meio-gordo', true),
  ('p-fech',   'fec-1', 'Pizza da Loja Desligada', true);

-- A Ana pede muito na Pizzaria Um; o Bruno só no Sushi; a Carla nunca pediu.
insert into public.orders (id, user_id, restaurant_id, status, items, created_at) values
  ('o-a1', '00000000-0000-0000-0000-0000000000a1', 'piz-1', 'delivered',
   '[{"productId":"p-marg","quantity":1,"name":"Pizza Margherita"},{"productId":"p-diav","quantity":2,"name":"Pizza Diavola"}]', now() - interval '3 days'),
  ('o-a2', '00000000-0000-0000-0000-0000000000a1', 'piz-1', 'delivered',
   '[{"productId":"p-marg","quantity":1,"name":"Pizza Margherita"},{"productId":"p-esgot","quantity":1,"name":"Pizza Esgotada"}]', now() - interval '10 days'),
  ('o-a3', '00000000-0000-0000-0000-0000000000a1', 'piz-1', 'completed',
   '[{"productId":"p-marg","quantity":3,"name":"Pizza Margherita"}]', now() - interval '20 days'),
  ('o-a4', '00000000-0000-0000-0000-0000000000a1', 'mer-1', 'delivered',
   '[{"productId":"p-leite","quantity":6,"name":"Leite meio-gordo"}]', now() - interval '5 days'),
  -- não contam: cancelado, antigo de mais, loja desligada, itens que não são lista
  ('o-a5', '00000000-0000-0000-0000-0000000000a1', 'sus-1', 'cancelled',
   '[{"productId":"p-sushi","quantity":1,"name":"Combinado 12 peças"}]', now() - interval '2 days'),
  ('o-a6', '00000000-0000-0000-0000-0000000000a1', 'sus-1', 'delivered',
   '[{"productId":"p-sushi","quantity":1,"name":"Combinado 12 peças"}]', now() - interval '400 days'),
  ('o-a7', '00000000-0000-0000-0000-0000000000a1', 'fec-1', 'delivered',
   '[{"productId":"p-fech","quantity":1,"name":"Pizza da Loja Desligada"}]', now() - interval '4 days'),
  ('o-a8', '00000000-0000-0000-0000-0000000000a1', 'piz-1', 'delivered', '{"estranho":true}', now() - interval '6 days'),
  ('o-b1', '00000000-0000-0000-0000-0000000000b2', 'sus-1', 'delivered',
   '[{"productId":"p-sushi","quantity":2,"name":"Combinado 12 peças"}]', now() - interval '1 day');

-- a Pizzaria Escondida não se mostra à Ana
insert into public.lojas_escondidas_de_brincar values ('00000000-0000-0000-0000-0000000000a1', 'piz-5');

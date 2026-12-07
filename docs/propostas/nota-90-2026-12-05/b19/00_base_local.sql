-- nota-90 B19 — base para a prova LOCAL (Postgres 16 de usar e deitar fora, NÃO é produção).
-- Recria só o que a PROPOSTA usa, com as colunas e tipos lidos em produção a 06/12/2026
-- (SELECT em information_schema.columns / pg_constraint):
--   platform_settings(key text PK, value jsonb not null, description text, category text,
--                     updated_at timestamptz not null default now(), updated_by uuid,
--                     is_secret boolean not null default false)
--   restaurants(id text PK default gen_random_uuid(), name text, user_id uuid, user_ uuid)  -- só estas
--   orders(id text PK default gen_random_uuid(), restaurant_id text, status text) -- só estas
-- is_admin() igual à de produção, sem a lista de e-mails (o papel vem de raw_app_meta_data).

do $papeis$
begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
end $papeis$;

grant usage on schema public to anon, authenticated;
-- Como em produção (pg_default_acl): cada tabela/sequência nova do public dá
-- TUDO ao anon e ao authenticated. A PROPOSTA tem de tirar isso ela própria.
alter default privileges in schema public grant all on tables to anon, authenticated;
alter default privileges in schema public grant all on sequences to anon, authenticated;

create schema auth;
create table auth.users (id uuid primary key, email text, raw_app_meta_data jsonb default '{}'::jsonb);
create or replace function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
$$;
grant usage on schema auth to anon, authenticated;
grant execute on function auth.uid() to anon, authenticated;

create table public.platform_settings (
  key text primary key,
  value jsonb not null,
  description text,
  category text,
  updated_at timestamptz not null default now(),
  updated_by uuid,
  is_secret boolean not null default false
);

create table public.restaurants (
  id text primary key default gen_random_uuid()::text,
  name text,
  user_id uuid,
  user_ uuid  -- 2.ª coluna de dono, como em produção
);

create table public.orders (
  id text primary key default gen_random_uuid()::text,
  restaurant_id text,
  status text
);

create or replace function public.is_admin() returns boolean
language plpgsql stable security definer set search_path = public as $$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null then return false; end if;
  return exists (select 1 from auth.users where id = v_uid
                 and coalesce(raw_app_meta_data->>'role', '') = 'admin');
end $$;
grant execute on function public.is_admin() to anon, authenticated;
grant select on public.restaurants to authenticated;

-- Pessoas e lojas de brincar.
insert into auth.users values
  ('00000000-0000-0000-0000-0000000000a1', 'dono-a@teste', '{}'),
  ('00000000-0000-0000-0000-0000000000b2', 'dono-b@teste', '{}'),
  ('00000000-0000-0000-0000-0000000000ad', 'admin@teste', '{"role":"admin"}');
insert into auth.users values
  ('00000000-0000-0000-0000-0000000000c3', 'dono-c@teste', '{}');
insert into public.restaurants values
  ('loja-a', 'Loja A', '00000000-0000-0000-0000-0000000000a1', null),
  ('loja-b', 'Loja B', '00000000-0000-0000-0000-0000000000b2', null),
  -- loja C: dono só na coluna user_ (como aceita o partner_takeaway_accept)
  ('loja-c', 'Loja C', null, '00000000-0000-0000-0000-0000000000c3');
insert into public.orders values ('pedido-a1', 'loja-a', 'preparing'), ('pedido-b1', 'loja-b', 'preparing');

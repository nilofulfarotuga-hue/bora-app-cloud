-- B29 · base de brincar para a prova LOCAL (Postgres 16 do contentor).
-- Copia só o que a PROPOSTA usa de produção (lido por SELECT a 06/12/2026): colunas de
-- orders/drivers/platform_settings, storage.objects, a extensão unaccent no esquema
-- extensions e as funções is_admin, log_admin_action (as duas assinaturas) e
-- _haversine_km (as duas, tal como estão em produção).
-- NÃO é para aplicar em lado nenhum além da base descartável da prova.

do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin bypassrls; end if;
end $$;

create schema auth;
create schema storage;
create schema extensions;
create extension unaccent schema extensions;
grant usage on schema public, auth, storage, extensions to anon, authenticated, service_role;

create table auth.users (
  id uuid primary key, email text,
  raw_app_meta_data jsonb default '{}'::jsonb);

create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
$$;

-- em produção o Supabase dá EXECUTE/ALL a anon/authenticated em tudo o que nasce no
-- esquema public; a base de brincar faz o mesmo, para a prova mostrar que a PROPOSTA
-- fecha o que tem de fechar.
alter default privileges in schema public grant execute on functions to anon, authenticated, service_role;
alter default privileges in schema public grant all on tables to anon, authenticated, service_role;

create function public.is_admin() returns boolean
language plpgsql stable security definer set search_path to 'public' as $$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null then return false; end if;
  return exists (select 1 from auth.users
                  where id = v_uid and coalesce(raw_app_meta_data->>'role','') = 'admin');
end $$;

create table public.admin_audit_log (
  id bigserial primary key, admin_id uuid, action text, entity_type text,
  entity_id_text text, details jsonb, created_at timestamptz default now());
alter table public.admin_audit_log enable row level security;
create function public.log_admin_action(p_action_type text, p_entity_type text, p_entity_id text, p_details jsonb default null)
returns void language plpgsql security definer set search_path to 'public' as $$
begin
  insert into public.admin_audit_log (admin_id, action, entity_type, entity_id_text, details)
  values (auth.uid(), p_action_type, p_entity_type, p_entity_id, coalesce(p_details, '{}'::jsonb));
end $$;
-- a outra assinatura que existe em produção (uuid): a PROPOSTA tem de escolher a de texto.
create function public.log_admin_action(p_action text, p_entity_type text default null, p_entity_id uuid default null, p_details jsonb default '{}'::jsonb)
returns uuid language plpgsql security definer set search_path to 'public' as $$
begin
  raise exception 'assinatura errada: a PROPOSTA devia chamar a de texto';
end $$;

-- tal como em produção (pg_get_functiondef, 06/12/2026)
create function public._haversine_km(lat1 double precision, lng1 double precision, lat2 double precision, lng2 double precision)
 returns double precision language sql immutable set search_path to 'public', 'pg_temp' as $function$
  select case
    when lat1 is null or lng1 is null or lat2 is null or lng2 is null then null
    else 6371.0 * 2 * asin(sqrt(
      power(sin(radians(lat2 - lat1) / 2), 2)
      + cos(radians(lat1)) * cos(radians(lat2)) * power(sin(radians(lng2 - lng1) / 2), 2)))
  end;
$function$;
create function public._haversine_km(lat1 numeric, lng1 numeric, lat2 numeric, lng2 numeric)
 returns numeric language sql immutable set search_path to 'public', 'pg_temp' as $function$
  SELECT 6371.0 * 2 * asin(sqrt(
      power(sin(radians(lat2 - lat1) / 2), 2)
    + cos(radians(lat1)) * cos(radians(lat2)) * power(sin(radians(lng2 - lng1) / 2), 2)
  ));
$function$;

create table public.platform_settings (
  key text primary key, value jsonb not null, description text, category text,
  updated_at timestamptz not null default now(), updated_by uuid, is_secret boolean not null default false);
alter table public.platform_settings enable row level security;

create table public.orders (
  id text primary key, user_id uuid, status text, assigned_driver_id text,
  dropoff_address text, dropoff_lat numeric, dropoff_lng numeric,
  delivered_at timestamptz, is_test_order boolean default false);
alter table public.orders enable row level security;

create table public.drivers (id uuid primary key default gen_random_uuid(), user_id uuid, name text);
alter table public.drivers enable row level security;

create table storage.objects (id uuid primary key default gen_random_uuid(), bucket_id text, name text);
alter table storage.objects enable row level security;
grant select on storage.objects to authenticated;

-- nota-90 B37 — base para a prova LOCAL (Postgres 16 de usar e deitar fora, NÃO é produção).
-- Recria só o que a proposta lê, com as colunas lidas em produção a 06/12/2026:
-- papéis do Supabase, auth.uid(), auth.users, platform_settings, is_admin(), orders,
-- restaurants, cleaning_plans, cleaning_bookings, farmacia_lembretes e
-- _push_in_app_notification (aqui só guarda o aviso numa tabela para se conferir).
create role anon nologin;
create role authenticated nologin;
create role service_role nologin bypassrls;
create schema auth;
create table auth.users (id uuid primary key, created_at timestamptz default now());
create or replace function auth.uid() returns uuid language sql stable as $$
  select nullif(nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub', '')::uuid
$$;
grant usage on schema auth to anon, authenticated, service_role;
grant usage on schema public to anon, authenticated, service_role;
-- como em produção (pg_default_acl do postgres): funções novas dão EXECUTE a anon/authenticated/service_role
alter default privileges in schema public grant execute on functions to anon, authenticated, service_role;
create table public.platform_settings (
  key text primary key, value jsonb, description text, category text,
  updated_at timestamptz default now(), updated_by uuid, is_secret boolean default false
);
-- uma definição do bloco que já existe com outro valor: a proposta não a pode mudar
insert into public.platform_settings (key, value, category) values ('plano_casa_max_cabazes', '2'::jsonb, 'cliente');
create or replace function public.is_admin() returns boolean language sql stable as $$
  select coalesce(nullif(current_setting('request.jwt.claims', true), '')::jsonb -> 'app_metadata' ->> 'role', '') = 'admin'
$$;
create table public.restaurants (id text primary key, name text);
create table public.orders (
  id text primary key, created_at timestamptz not null default now(), user_id uuid, status text,
  service_type text, vendor_name text, items jsonb not null default '[]', is_test_order boolean not null default false
);
create table public.cleaning_plans (
  id uuid primary key default gen_random_uuid(), client_user_id uuid not null, segment text not null,
  frequency text not null, days_of_week integer[] not null, visit_time time not null, start_date date not null,
  end_date date, hours integer not null, status text not null default 'pending_card',
  client_cents_per_hour integer not null, pro_cents_per_hour integer not null, total_per_visit_cents integer not null,
  lat double precision not null, lng double precision not null, skipped_dates date[] not null default '{}'
);
create table public.cleaning_bookings (
  id uuid primary key default gen_random_uuid(), client_user_id uuid not null, scheduled_at timestamptz not null,
  status text not null default 'scheduled', team_slot integer not null default 1, plan_id uuid, plan_visit_date date,
  cancel_reason text
);
-- como em produção (20260705100003): fechada ao cliente; a proposta chama-a por dentro (security definer)
create or replace function public._cleaning_setting_int(p_key text, p_default integer)
returns integer language sql stable security definer set search_path to 'public' as $$
  select coalesce((select (value #>> '{}')::numeric::integer from platform_settings where key = p_key), p_default);
$$;
revoke all on function public._cleaning_setting_int(text, integer) from public, anon, authenticated;
create table public.farmacia_lembretes (
  id uuid primary key default gen_random_uuid(), created_at timestamptz not null default now(),
  user_id uuid not null, restaurant_id text not null references public.restaurants(id), prescricao_id uuid,
  order_id text, dia_do_mes integer not null, ativo boolean not null default true, proximo_em date not null,
  ultimo_aviso_em timestamptz
);
create table public.avisos_enviados (user_id uuid, kind text, title text, body text, related_id text, em timestamptz default now());
grant select on public.avisos_enviados to authenticated;
create or replace function public._push_in_app_notification(p_user_id uuid, p_kind text, p_title text, p_body text, p_related_id text)
returns void language sql as $$
  insert into public.avisos_enviados (user_id, kind, title, body, related_id) values (p_user_id, p_kind, p_title, p_body, p_related_id);
$$;

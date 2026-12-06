-- B18 · base de brincar para a prova LOCAL (Postgres 16 do contentor). NUNCA aplicar noutro lado.
-- Só o que as duas PROPOSTAS usam, com as colunas e tipos lidos de produção por SELECT em
-- information_schema a 06/12/2026 (restaurants, orders, ledger_entries, pedidos_prescricao,
-- partner_weekly_settlements, platform_settings, admin_audit_log) e CÓPIAS FIÉIS
-- (pg_get_functiondef) de _is_admin, driver_settlement_week_bounds, _comissao_extra_pct e
-- pedido_parceiro_chamou. As duas funções de acerto de produção (compute_partner_weekly_settlement,
-- close_partner_week_settlements) estão em _producao_funcoes_acerto.sql, que o correr_prova.sh
-- carrega a seguir; o md5 de cada uma é conferido contra o md5 lido em produção.

do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin bypassrls; end if;
end $$;

-- Como no Supabase: o que nasce em public fica aberto a todos; cada migração fecha o que não é para eles.
alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
alter default privileges in schema public grant all on sequences to anon, authenticated, service_role;
alter default privileges in schema public grant execute on functions to anon, authenticated, service_role;

create schema auth;
grant usage on schema public, auth to anon, authenticated, service_role;
create table auth.users (id uuid primary key, email text, raw_app_meta_data jsonb default '{}'::jsonb);
create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
$$;
grant execute on function auth.uid() to anon, authenticated, service_role;

create table public.platform_settings (
  key text primary key, value jsonb not null, description text, category text,
  updated_at timestamptz not null default now(), updated_by uuid, is_secret boolean not null default false);

create table public.admin_audit_log (
  id uuid primary key default gen_random_uuid(), admin_id uuid, admin_email text, action text not null,
  entity_type text, entity_id uuid, details jsonb not null default '{}'::jsonb, ip_address text,
  created_at timestamptz not null default now(), entity_id_text text);

create table public.restaurants (
  id text primary key default gen_random_uuid(), created_at timestamptz not null default now(),
  user_ uuid, name text, category text, photo_url text default '', is_online boolean default true,
  is_active_admin boolean not null default true, approval_status text not null default 'pending',
  hero_image_url text, user_id uuid, cover_url text, gallery_urls jsonb not null default '[]'::jsonb,
  partner_extra_commission_pct numeric, partner_extra_commission_starts_at timestamptz);

create table public.orders (
  id text primary key, created_at timestamptz default now(), user_id uuid, status text, price numeric,
  is_partner_store boolean, payment_method text, subtotal numeric, order_type text,
  is_purchase_finalized boolean, final_purchase_value double precision, partner_commission_visible numeric,
  total numeric, restaurant_id text, delivered_at timestamptz, final_total numeric,
  takeaway_picked_up_at timestamptz);

create table public.ledger_entries (
  id uuid primary key default gen_random_uuid(), user_id text not null, user_type text not null,
  order_id uuid, amount numeric not null, type text not null, reference text not null,
  created_at timestamptz not null default now());

create table public.pedidos_prescricao (
  id uuid primary key default gen_random_uuid(), created_at timestamptz not null default now(),
  restaurant_id text not null, user_id uuid not null, tipo text not null, estado text not null default 'enviado',
  valor_medicamentos_cents integer, is_demo boolean not null default false, entregue_em timestamptz);

create table public.partner_weekly_settlements (
  id uuid primary key default gen_random_uuid(), partner_id text not null,
  week_start_at timestamptz not null, week_end_at timestamptz not null,
  total_orders integer not null default 0, gross_sales numeric not null default 0,
  commission_total numeric not null default 0, partner_share numeric not null default 0,
  cash_kept_by_partner numeric not null default 0, net_balance numeric not null default 0,
  direction text not null default 'zero', status text not null default 'pending',
  payment_reference text, notes text, paid_at timestamptz, paid_by uuid,
  created_at timestamptz not null default now(), deposit_volta_total numeric not null default 0,
  pago_em_mao_na_recolha numeric not null default 0, comissao_extra numeric not null default 0,
  comissao_extra_receitas numeric not null default 0, embalagem_total numeric not null default 0,
  cartao_fidelidade_total numeric not null default 0,
  unique (partner_id, week_start_at));

CREATE OR REPLACE FUNCTION public._is_admin(p_uid uuid DEFAULT auth.uid())
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
BEGIN
  IF p_uid IS NULL THEN RETURN false; END IF;
  RETURN EXISTS (
    SELECT 1 FROM auth.users
     WHERE id = p_uid
       AND raw_app_meta_data->>'role' = 'admin'
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.driver_settlement_week_bounds(p_anchor timestamp with time zone)
 RETURNS TABLE(week_start timestamp with time zone, week_end timestamp with time zone)
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
DECLARE
  v_lisbon TIMESTAMP;
  v_start_lisbon TIMESTAMP;
BEGIN
  -- Converter ancora para Lisbon local time
  v_lisbon := p_anchor AT TIME ZONE 'Europe/Lisbon';
  -- Segunda 00:00 da semana
  v_start_lisbon := date_trunc('week', v_lisbon);
  -- Voltar a TIMESTAMPTZ
  week_start := v_start_lisbon AT TIME ZONE 'Europe/Lisbon';
  week_end := week_start + interval '7 days' - interval '1 second';
  RETURN NEXT;
END;
$function$;

CREATE OR REPLACE FUNCTION public._comissao_extra_pct(p_restaurant_id text, p_em timestamp with time zone)
 RETURNS numeric
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  -- % extra (ex.: 0,10) só a partir de partner_extra_commission_starts_at; antes, ou sem data, 0.
  SELECT COALESCE((SELECT r.partner_extra_commission_pct
                     FROM public.restaurants r
                    WHERE r.id = p_restaurant_id
                      AND r.partner_extra_commission_pct IS NOT NULL
                      AND r.partner_extra_commission_starts_at IS NOT NULL
                      AND p_em >= r.partner_extra_commission_starts_at), 0);
$function$;

CREATE OR REPLACE FUNCTION public.pedido_parceiro_chamou(p_is_partner boolean, p_order_type text, p_user_id uuid)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public'
AS $function$
  SELECT COALESCE(p_is_partner, false)
     AND p_order_type = 'partnerRestaurant'
     AND p_user_id IS NULL;
$function$;

-- Esqueleto mínimo do Bora para ensaiar as PROPOSTAS de 05/12/2026 (não é produção).
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='anon') THEN CREATE ROLE anon NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='authenticated') THEN CREATE ROLE authenticated NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='service_role') THEN CREATE ROLE service_role NOLOGIN BYPASSRLS; END IF;
END $$;
CREATE EXTENSION IF NOT EXISTS pgcrypto;
CREATE SCHEMA auth;
CREATE TABLE auth.users (id uuid primary key, email text, raw_app_meta_data jsonb default '{}', raw_user_meta_data jsonb default '{}');
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
GRANT USAGE ON SCHEMA auth, public TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION auth.uid() TO anon, authenticated, service_role;
CREATE SCHEMA cron; CREATE TABLE cron.job (jobid serial, jobname text, schedule text, command text);
CREATE FUNCTION cron.schedule(n text, s text, c text) RETURNS bigint LANGUAGE sql AS $$ INSERT INTO cron.job(jobname,schedule,command) VALUES (n,s,c) RETURNING jobid::bigint $$;
CREATE FUNCTION cron.unschedule(n text) RETURNS boolean LANGUAGE sql AS $$ DELETE FROM cron.job WHERE jobname=n RETURNING true $$;

CREATE TABLE public.platform_settings (key text primary key, value jsonb, description text, category text, updated_at timestamptz default now(), updated_by uuid, is_secret boolean default false);
CREATE TABLE public.admin_audit_log (id uuid primary key default gen_random_uuid(), admin_id uuid, admin_email text, action text, entity_type text, entity_id uuid, details jsonb, ip_address text, created_at timestamptz default now(), entity_id_text text);
CREATE TABLE public.restaurants (id text primary key, name text, user_id uuid, user_ uuid, is_partner boolean, partner_lang text default 'pt', email text default '', whatsapp text, phone text, coming_soon boolean default false, is_active_admin boolean default true, approval_status text default 'approved', produto_destaque_id text);
CREATE TABLE public.products (id text primary key, restaurant_id text, name text);
CREATE TABLE public.product_view_daily (product_id text, restaurant_id text, day date, user_id uuid);
CREATE TABLE public.orders (id text primary key, restaurant_id text, user_id uuid, status text, is_test_order boolean default false, is_partner_store boolean, order_type text, items jsonb, subtotal numeric, delivered_at timestamptz, created_at timestamptz default now());
CREATE TABLE public.partner_weekly_settlements (id uuid primary key default gen_random_uuid(), partner_id text, week_start_at timestamptz, week_end_at timestamptz, total_orders int, partner_share numeric, net_balance numeric, direction text, status text, embalagem_total numeric, cash_kept_by_partner numeric, created_at timestamptz default now());

CREATE FUNCTION public.is_admin() RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
  SELECT auth.uid() IS NOT NULL AND EXISTS (SELECT 1 FROM auth.users WHERE id = auth.uid() AND raw_app_meta_data->>'role' = 'admin') $$;
CREATE OR REPLACE FUNCTION public.driver_settlement_week_bounds(p_anchor timestamp with time zone)
 RETURNS TABLE(week_start timestamp with time zone, week_end timestamp with time zone)
 LANGUAGE plpgsql SET search_path TO 'public', 'pg_temp' AS $function$
DECLARE v_lisbon TIMESTAMP; v_start_lisbon TIMESTAMP;
BEGIN
  v_lisbon := p_anchor AT TIME ZONE 'Europe/Lisbon';
  v_start_lisbon := date_trunc('week', v_lisbon);
  week_start := v_start_lisbon AT TIME ZONE 'Europe/Lisbon';
  week_end := week_start + interval '7 days' - interval '1 second';
  RETURN NEXT;
END; $function$;
CREATE OR REPLACE FUNCTION public.pedido_parceiro_chamou(p_is_partner boolean, p_order_type text, p_user_id uuid)
 RETURNS boolean LANGUAGE sql IMMUTABLE AS $$ SELECT COALESCE(p_is_partner, false) AND p_order_type = 'partnerRestaurant' AND p_user_id IS NULL $$;
-- Stubs simples (as contas a sério vivem em produção; aqui só se ensaia a ligação).
CREATE FUNCTION public.compute_partner_weekly_settlement(p_partner_id text, p_week_start timestamptz DEFAULT NULL, p_persist boolean DEFAULT false)
RETURNS jsonb LANGUAGE plpgsql AS $$ DECLARE b record; n int; s numeric; BEGIN
  SELECT * INTO b FROM public.driver_settlement_week_bounds(COALESCE(p_week_start, now()));
  SELECT count(*), COALESCE(sum(subtotal),0)*0.85 INTO n, s FROM public.orders WHERE restaurant_id=p_partner_id AND status='delivered' AND delivered_at BETWEEN b.week_start AND b.week_end;
  RETURN jsonb_build_object('week_start', b.week_start, 'week_end', b.week_end, 'total_orders', n, 'partner_share', s, 'net_balance', s, 'direction', CASE WHEN s>0 THEN 'bora_pays_partner' ELSE 'zero' END, 'embalagem_total', 0, 'cash_kept_by_partner', 0);
END $$;
CREATE FUNCTION public._parceiro_vendas_semana(p_share numeric, p_restaurant_id text, p_ini timestamptz, p_fim timestamptz) RETURNS numeric LANGUAGE sql AS $$ SELECT round(p_share/0.85, 2) $$;

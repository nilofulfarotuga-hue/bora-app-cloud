-- B27 · base de brincar para a prova LOCAL (Postgres do contentor, nunca produção).
-- Colunas lidas da produção por SELECT (information_schema, 06/12/2026). Só as que a
-- PROPOSTA usa. Duplos (mesma assinatura, lógica reduzida):
--   auth.uid()  -> GUC request.jwt.claim.sub
--   is_admin()  -> GUC prova.admin = '1'
-- Como no Supabase, as tabelas novas do schema public dão todos os privilégios a anon e
-- authenticated (quem fecha é a RLS): assim a prova vê se a RLS da tabela nova fecha mesmo.
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN CREATE ROLE anon NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN CREATE ROLE authenticated NOLOGIN; END IF;
END $$;

CREATE SCHEMA IF NOT EXISTS auth;
CREATE OR REPLACE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS
$$ SELECT nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
GRANT USAGE ON SCHEMA auth TO anon, authenticated;
GRANT USAGE ON SCHEMA public TO anon, authenticated;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON TABLES TO anon, authenticated;

CREATE TABLE public.platform_settings (
  key text PRIMARY KEY, value jsonb NOT NULL, description text, category text,
  updated_at timestamptz NOT NULL DEFAULT now(), updated_by uuid, is_secret boolean NOT NULL DEFAULT false);

CREATE TABLE public.admin_audit_log (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), admin_id uuid, admin_email text, action text NOT NULL,
  entity_type text, entity_id uuid, details jsonb NOT NULL DEFAULT '{}'::jsonb, ip_address text,
  created_at timestamptz NOT NULL DEFAULT now(), entity_id_text text);

CREATE TABLE public.drivers (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), user_id uuid UNIQUE, name text, phone text,
  is_online boolean, vehicle_type text, approval_status text, is_banned boolean,
  banned_until timestamptz, deleted_at timestamptz, work_mode text);

CREATE TABLE public.restaurants (id text PRIMARY KEY, name text, lat double precision, lng double precision);

CREATE TABLE public.orders (
  id text PRIMARY KEY, created_at timestamptz NOT NULL DEFAULT now(), status text,
  service_type text, assigned_driver_id text, vendor_name text, restaurant_id text,
  pickup_lat numeric, pickup_lng numeric, driver_earnings numeric, is_test_order boolean,
  delivered_at timestamptz);

CREATE OR REPLACE FUNCTION public.is_admin() RETURNS boolean LANGUAGE sql STABLE AS
$$ SELECT auth.uid() IS NOT NULL AND coalesce(current_setting('prova.admin', true), '') = '1' $$;

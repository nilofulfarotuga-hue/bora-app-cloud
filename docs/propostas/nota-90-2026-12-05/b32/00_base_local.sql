-- B32 · base de brincar para a prova LOCAL (Postgres do contentor, nunca produção).
-- Colunas lidas da produção por SELECT (information_schema, 06/12/2026); só as que a prova usa.
-- Definições de preço = valores da produção a 06/12/2026 (SELECT em platform_settings).
-- Cópias VERBATIM das funções de preço em 01_funcoes_vivas.sql (md5 conferido).
-- Duplos (mesma assinatura, lógica reduzida, ditos aqui):
--   auth.uid()   -> GUC request.jwt.claim.sub
--   is_admin()   -> GUC prova.admin = '1'
--   quote_order_pricing(jsonb) / _create_order_core(jsonb) -> 02_excertos.sql: funções pequenas
--     com o BLOCO DE PREÇO da produção LETRA A LETRA (pricing_calculate_loja, embalagem, a
--     entrega grátis do 1.º pedido e a linha que a PARTE 2 procura). A PARTE 2 corre sobre elas
--     sem mudar uma letra. A contagem do texto nas funções INTEIRAS foi feita na produção (1 e 1).
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN CREATE ROLE anon NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN CREATE ROLE authenticated NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN CREATE ROLE service_role NOLOGIN BYPASSRLS; END IF;
END $$;

CREATE SCHEMA IF NOT EXISTS auth;
CREATE OR REPLACE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS
$$ SELECT nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
CREATE TABLE auth.users (id uuid PRIMARY KEY, email text, raw_app_meta_data jsonb DEFAULT '{}'::jsonb);
GRANT USAGE ON SCHEMA auth TO anon, authenticated, service_role;
GRANT USAGE ON SCHEMA public TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION auth.uid() TO anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.is_admin() RETURNS boolean LANGUAGE sql STABLE AS
$$ SELECT current_setting('prova.admin', true) = '1' $$;

CREATE TABLE public.platform_settings (
  key text PRIMARY KEY, value jsonb NOT NULL, description text, category text,
  updated_at timestamptz NOT NULL DEFAULT now(), updated_by uuid, is_secret boolean NOT NULL DEFAULT false);

INSERT INTO public.platform_settings (key, value) VALUES
('apartment_driver_share_cents', '100'::jsonb),
('apartment_platform_share_cents', '50'::jsonb),
('apartment_surcharge_total_cents', '150'::jsonb),
('bag_fee_restaurant_cents', '30'::jsonb),
('bag_fee_supermarket_per_bag_cents', '10'::jsonb),
('client_service_fee_pct', '0.05'::jsonb),
('delivery_base_distance_km', '4'::jsonb),
('delivery_base_fee_cents', '250'::jsonb),
('delivery_per_km_cents', '50'::jsonb),
('driver_base_fee_cents', '380'::jsonb),
('driver_per_km_cents', '20'::jsonb),
('driver_profit_share_pct', '0.30'::jsonb),
('driver_surcharge_cents', '80'::jsonb),
('logistics_driver_base_cents', '400'::jsonb),
('logistics_driver_per_km_cents', '50'::jsonb),
('min_order_cents', '1500'::jsonb),
('non_partner_markup_pct', '0.15'::jsonb),
('non_partner_service_fee_cents', '99'::jsonb),
('package_base_fee_cents', '600'::jsonb),
('package_platform_share_cents', '200'::jsonb),
('partner_driver_stacking_bonus_cents', '300'::jsonb),
('partner_hidden_markup_pct', '0.05'::jsonb),
('partner_visible_commission_pct', '0.10'::jsonb),
('pharmacy_service_fee_fixed_cents', '99'::jsonb),
('small_order_fee_cents', '139'::jsonb),
('small_order_fee_enabled', 'true'::jsonb);

CREATE TABLE public.admin_audit_log (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), admin_id uuid, admin_email text, action text NOT NULL,
  entity_type text, entity_id uuid, details jsonb NOT NULL DEFAULT '{}'::jsonb, ip_address text,
  created_at timestamptz NOT NULL DEFAULT now(), entity_id_text text);

CREATE TABLE public.restaurants (
  id text PRIMARY KEY, name text, is_partner boolean, category text, app_markup_pct numeric,
  free_delivery_min_cents integer, embalagem_cents integer, embalagem_escalao_cents integer,
  min_order_cents_override integer, small_order_fee_cents_override integer);

CREATE TABLE public.campanha_entrega_gratis_1o_pedido (
  user_id uuid PRIMARY KEY, ativada_em timestamptz NOT NULL, valido_ate timestamptz NOT NULL);

CREATE TABLE public.orders (
  id text PRIMARY KEY, created_at timestamptz NOT NULL DEFAULT now(), user_id uuid, status text,
  service_type text, subtotal numeric, delivery_fee numeric, service_fee numeric,
  platform_commission numeric, driver_earnings numeric, customer_total numeric, bag_fee numeric,
  restaurant_id text, is_test_order boolean, payment_status text);

-- Revisão 07/12: o sininho do painel (colunas e CHECK lidos da produção por SELECT a 07/12/2026).
CREATE TABLE public.admin_notifications (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), created_at timestamptz NOT NULL DEFAULT now(),
  event_type text NOT NULL,
  severity text NOT NULL CHECK (severity = ANY (ARRAY['low', 'medium', 'high', 'critical'])),
  entity_type text, entity_id text, summary text NOT NULL, payload jsonb DEFAULT '{}'::jsonb,
  deep_link text, read_at timestamptz, archived_at timestamptz);

-- Pessoas e lojas da prova (iguais antes e depois das PROPOSTAS).
INSERT INTO auth.users (id, email) VALUES
  ('a0000000-0000-0000-0000-00000000000a', 'ana@prova.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'bruno@prova.local'),
  ('d0000000-0000-0000-0000-00000000000d', 'admin@prova.local');
INSERT INTO public.restaurants (id, name, is_partner, category, free_delivery_min_cents) VALUES
  ('r-parceiro', 'Restaurante Parceiro', true, 'restaurant', NULL),
  ('r-promo', 'Parceiro com promo', true, 'restaurant', 1000),
  ('m-mercado', 'Mercado não parceiro', false, 'supermarket', NULL);

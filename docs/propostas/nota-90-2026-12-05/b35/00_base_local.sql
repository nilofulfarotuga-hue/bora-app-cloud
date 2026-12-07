-- B35 · base de brincar para a prova LOCAL (Postgres do contentor, nunca produção).
-- Colunas lidas da produção por SELECT (information_schema, 06/12/2026); só as que a prova usa.
-- Constraints de wallet_transactions iguais às da produção (kind_check, chave única).
-- Cópias VERBATIM da produção em 01_funcoes_vivas.sql (md5 conferido pelo correr_prova.sh).
-- Duplos (mesma assinatura, lógica reduzida, ditos aqui):
--   auth.uid()                    -> GUC request.jwt.claim.sub
--   is_admin()                    -> GUC prova.admin = '1'
--   _push_in_app_notification(..) -> grava numa tabela prova_avisos (para ler o texto)
--   _preassign_to_offer()         -> só a parte que interessa: preassigned_driver_id vira
--                                    current_driver_offer_id (a oferta vai primeiro a ele).
--                                    O vivo (md5 8b241922d4fb66b2645aacac5ac88191) ainda confere
--                                    se o estafeta está ligado e com notificações; aqui está sempre.
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN CREATE ROLE anon NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN CREATE ROLE authenticated NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN CREATE ROLE service_role NOLOGIN BYPASSRLS; END IF;
END $$;

CREATE SCHEMA IF NOT EXISTS auth;
CREATE OR REPLACE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS
$$ SELECT nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
CREATE TABLE auth.users (id uuid PRIMARY KEY, email text);
GRANT USAGE ON SCHEMA auth TO anon, authenticated, service_role;
GRANT USAGE ON SCHEMA public TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION auth.uid() TO anon, authenticated;

CREATE TABLE public.platform_settings (
  key text PRIMARY KEY, value jsonb NOT NULL, description text, category text,
  updated_at timestamptz NOT NULL DEFAULT now(), updated_by uuid, is_secret boolean NOT NULL DEFAULT false);

CREATE TABLE public.admin_audit_log (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), admin_id uuid, admin_email text, action text NOT NULL,
  entity_type text, entity_id uuid, details jsonb NOT NULL DEFAULT '{}'::jsonb, ip_address text,
  created_at timestamptz NOT NULL DEFAULT now(), entity_id_text text);

CREATE TABLE public.restaurants (id text PRIMARY KEY, name text);

-- Moradas guardadas (colunas lidas da produção a 07/12/2026; só as que a prova usa + obrigatórias).
CREATE TABLE public.client_addresses (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), user_id uuid NOT NULL, label text NOT NULL DEFAULT 'Casa',
  address text NOT NULL DEFAULT 'Rua de teste', lat double precision, lng double precision,
  is_default boolean NOT NULL DEFAULT false, created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now());

CREATE TABLE public.orders (
  id text PRIMARY KEY DEFAULT gen_random_uuid()::text, created_at timestamptz NOT NULL DEFAULT now(),
  user_id uuid, status text, service_type text, order_type text, restaurant_id text, vendor_name text,
  is_partner_store boolean DEFAULT false, is_test_order boolean DEFAULT false,
  subtotal numeric DEFAULT 0, delivery_fee numeric DEFAULT 0, service_fee numeric DEFAULT 0,
  driver_earnings numeric DEFAULT 0, final_total numeric, price numeric, payment_method text,
  dropoff_lat numeric, dropoff_lng numeric, pickup_lat numeric, pickup_lng numeric,
  scheduled_for timestamptz, assigned_driver_id text, driver_id uuid, current_driver_offer_id text,
  driver_offer_expires_at timestamptz, preassigned_driver_id text, preassigned_at timestamptz,
  preassigned_by text, driver_assigned_at timestamptz, dispatch_calling_since timestamptz,
  dispatch_online_attempt_seconds integer, dispatch_next_retry_at timestamptz,
  dispatch_last_tick_at timestamptz, status_updated_at timestamptz DEFAULT now());

CREATE TABLE public.client_wallets (
  user_id uuid PRIMARY KEY, free_balance_cents integer NOT NULL DEFAULT 0,
  created_at timestamptz DEFAULT now(), updated_at timestamptz DEFAULT now());

CREATE TABLE public.wallet_transactions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), user_id uuid REFERENCES auth.users(id) ON DELETE CASCADE,
  amount_cents integer, kind text, reason text, related_order_id text, related_admin_id uuid,
  created_at timestamptz DEFAULT now(), balance_after_cents integer, idempotency_key text,
  CONSTRAINT wallet_transactions_idempotency_key_unique UNIQUE (idempotency_key),
  CONSTRAINT wallet_transactions_kind_check CHECK ((kind = ANY (ARRAY['refund_credit_free'::text, 'refund_credit_tokens'::text, 'order_payment'::text, 'admin_grant'::text, 'admin_revoke'::text, 'cashback'::text, 'referral'::text, 'debit'::text, 'settlement'::text, 'adjustment'::text, 'forgive'::text, 'cancel_fee_debit'::text, 'reimbursement_storeshopping'::text]))));

CREATE TABLE public.prova_avisos (user_id uuid, kind text, title text, body text, related_id text);

CREATE OR REPLACE FUNCTION public.is_admin() RETURNS boolean LANGUAGE sql STABLE AS
$$ SELECT auth.uid() IS NOT NULL AND coalesce(current_setting('prova.admin', true), '') = '1' $$;

CREATE OR REPLACE FUNCTION public._push_in_app_notification(p_user_id uuid, p_kind text, p_title text, p_body text, p_related_id text)
RETURNS void LANGUAGE sql AS
$$ INSERT INTO public.prova_avisos VALUES (p_user_id, p_kind, p_title, p_body, p_related_id) $$;

CREATE OR REPLACE FUNCTION public._preassign_to_offer() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF new.preassigned_driver_id IS NOT NULL THEN
    new.current_driver_offer_id := new.preassigned_driver_id;
    new.driver_offer_expires_at := now() + interval '60 seconds';
  END IF;
  RETURN new;
END $$;

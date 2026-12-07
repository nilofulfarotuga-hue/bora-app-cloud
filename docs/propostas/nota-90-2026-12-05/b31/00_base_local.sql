-- B31 · base de brincar para a prova LOCAL (Postgres do contentor, nunca produção).
-- Colunas lidas da produção por SELECT (information_schema, 06/12/2026); só as que a prova usa.
-- Cópias VERBATIM da produção estão em 01_funcoes_vivas.sql (md5 conferido).
-- Duplos (mesma assinatura, lógica reduzida, ditos aqui):
--   auth.uid()                       -> GUC request.jwt.claim.sub
--   is_admin() e _is_admin()         -> GUC prova.admin = '1'
--   is_demo_driver(text)             -> uid na GUC prova.demo (lista separada por vírgulas)
--   order_cash_in_hand(id)           -> orders.final_total (pedido pago todo em dinheiro)
--   order_driver_reimbursement(id)   -> 0 (sem compras adiantadas nesta simulação)
--   pedido_parceiro_chamou(...)      -> false
--   gorjetas_online_do_prestador(..) -> 0
--   extrato_prestador / weekly_closeout_compile -> funções pequenas que contêm, LETRA A LETRA,
--     as linhas da produção que a PARTE 2 troca (a chamada a driver_settlement_parcelas).
--     Servem para provar que a troca encontra o texto e que a linha "Bónus meta" aparece.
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

CREATE TABLE public.platform_settings (
  key text PRIMARY KEY, value jsonb NOT NULL, description text, category text,
  updated_at timestamptz NOT NULL DEFAULT now(), updated_by uuid, is_secret boolean NOT NULL DEFAULT false);

CREATE TABLE public.admin_audit_log (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), admin_id uuid, admin_email text, action text NOT NULL,
  entity_type text, entity_id uuid, details jsonb NOT NULL DEFAULT '{}'::jsonb, ip_address text,
  created_at timestamptz NOT NULL DEFAULT now(), entity_id_text text);

CREATE TABLE public.drivers (id uuid PRIMARY KEY DEFAULT gen_random_uuid(), user_id uuid UNIQUE, name text, email text,
  phone text, mbway_phone text);

CREATE TABLE public.orders (
  id text PRIMARY KEY, created_at timestamptz NOT NULL DEFAULT now(), status text,
  assigned_driver_id text, delivered_at timestamptz, driver_earnings numeric,
  payment_method text, final_total numeric, price numeric, is_test_order boolean,
  is_partner_store boolean, is_purchase_finalized boolean, takeaway_picked_up_at timestamptz,
  order_type text, user_id text);

CREATE TABLE public.tvde_rides (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), driver_id uuid, status text, created_at timestamptz DEFAULT now(),
  driver_earn_cents int, cash_in_hand_cents int, payment_method text, final_fare_cents int, est_fare_cents int);
CREATE TABLE public.tvde_cancel_compensations (driver_id uuid, driver_cents int, created_at timestamptz DEFAULT now());
CREATE TABLE public.driver_transactions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), driver_id uuid, type text, status text, amount numeric,
  created_at timestamptz DEFAULT now());

CREATE TABLE public.driver_weekly_settlements (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), driver_id uuid NOT NULL,
  week_start_at timestamptz NOT NULL, week_end_at timestamptz NOT NULL,
  total_deliveries integer DEFAULT 0, total_earnings numeric DEFAULT 0, total_cash_received numeric DEFAULT 0,
  total_card_orders numeric DEFAULT 0, cash_adjustments_due numeric DEFAULT 0, tokens_converted_value numeric DEFAULT 0,
  net_balance numeric DEFAULT 0, direction text, status text DEFAULT 'pending', payment_method text,
  payment_reference text, paid_at timestamptz, paid_by uuid, notes text, created_at timestamptz DEFAULT now(),
  tvde_rides_count integer DEFAULT 0, tvde_earnings numeric DEFAULT 0, tvde_cash_received numeric DEFAULT 0,
  total_reimbursements numeric DEFAULT 0, pago_loja_na_recolha numeric DEFAULT 0,
  levantado_ja numeric NOT NULL DEFAULT 0, -- nota-90 B30 (aplicado em produção a 07/12/2026)
  UNIQUE (driver_id, week_start_at));
-- nota-90 B30 "Levantar já" (em produção desde 07/12/2026): só as colunas que o corpo vivo de
-- compute_driver_settlement lê. Na prova fica vazia, logo v_levantado = 0.
CREATE TABLE public.levantamentos_ja (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), driver_id uuid NOT NULL, valor_cents integer NOT NULL,
  semana_inicio timestamptz NOT NULL, estado text NOT NULL DEFAULT 'na_fila');

CREATE OR REPLACE FUNCTION public.is_admin() RETURNS boolean LANGUAGE sql STABLE AS
$$ SELECT auth.uid() IS NOT NULL AND coalesce(current_setting('prova.admin', true), '') = '1' $$;
-- _is_admin() (usado pela cópia verbatim de admin_list_settlements_for_week) = mesma regra do duplo is_admin().
CREATE OR REPLACE FUNCTION public._is_admin() RETURNS boolean LANGUAGE sql STABLE AS
$$ SELECT public.is_admin() $$;
CREATE OR REPLACE FUNCTION public.is_demo_driver(p_driver_id text) RETURNS boolean LANGUAGE sql STABLE AS
$$ SELECT p_driver_id = ANY (string_to_array(coalesce(current_setting('prova.demo', true), ''), ',')) $$;
CREATE OR REPLACE FUNCTION public.order_cash_in_hand(p_order_id text) RETURNS numeric LANGUAGE sql STABLE AS
$$ SELECT COALESCE(final_total, price, 0) FROM public.orders WHERE id = p_order_id $$;
CREATE OR REPLACE FUNCTION public.order_driver_reimbursement(p_order_id text) RETURNS numeric LANGUAGE sql STABLE AS
$$ SELECT 0::numeric $$;
CREATE OR REPLACE FUNCTION public.pedido_parceiro_chamou(p_partner boolean, p_type text, p_user text) RETURNS boolean
LANGUAGE sql IMMUTABLE AS $$ SELECT false $$;
CREATE OR REPLACE FUNCTION public.gorjetas_online_do_prestador(p_user_id uuid, p_ini timestamptz, p_fim timestamptz)
RETURNS numeric LANGUAGE sql STABLE AS $$ SELECT 0::numeric $$;

-- Duplos de extrato_prestador e weekly_closeout_compile: as linhas com a chamada às parcelas
-- são cópia LETRA A LETRA da produção (as mesmas que a PARTE 2 procura).
CREATE OR REPLACE FUNCTION public.extrato_prestador(p_semanas integer DEFAULT 4, p_user_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $function$
DECLARE
  v_uid uuid := COALESCE(p_user_id, auth.uid());
  v_acertos jsonb;
  v_semana jsonb;
BEGIN
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'week_start', s.week_start_at,
           'liquido_cents', ROUND(s.net_balance * 100)::int,
           'parcelas', public.driver_settlement_parcelas(s.total_deliveries, s.total_earnings, s.tvde_rides_count, s.tvde_earnings,
                                                         s.total_reimbursements, s.tokens_converted_value, s.total_cash_received, s.pago_loja_na_recolha)
         ) ORDER BY s.week_start_at DESC), '[]'::jsonb)
    INTO v_acertos
    FROM public.driver_weekly_settlements s WHERE s.driver_id = v_uid;
  v_semana := public._prestador_semana_em_curso(v_uid);
  IF v_semana ? 'net_balance' THEN
    v_semana := v_semana || jsonb_build_object('parcelas', public.driver_settlement_parcelas(
      (v_semana->>'total_deliveries')::int, (v_semana->>'total_earnings')::numeric,
      (v_semana->>'tvde_rides_count')::int, (v_semana->>'tvde_earnings')::numeric,
      (v_semana->>'total_reimbursements')::numeric, (v_semana->>'tokens_converted_value')::numeric,
      (v_semana->>'total_cash_received')::numeric));
  END IF;
  RETURN jsonb_build_object('ok', true, 'acertos', v_acertos, 'semana_em_curso', v_semana);
END;
$function$;

CREATE OR REPLACE FUNCTION public.weekly_closeout_compile(p_week_start date)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
BEGIN
  RETURN (SELECT COALESCE(jsonb_agg(jsonb_build_object(
         'subject_id', s.driver_id,
         'net_cents', round(s.net_balance * 100)::int,
         'breakdown',
         -- As parcelas (uma verdade só: driver_settlement_parcelas — o extrato da app lê a mesma)
         public.driver_settlement_parcelas(s.total_deliveries, s.total_earnings, s.tvde_rides_count, s.tvde_earnings,
                                          s.total_reimbursements, s.tokens_converted_value, s.total_cash_received, s.pago_loja_na_recolha))), '[]'::jsonb)
  FROM driver_weekly_settlements s
  WHERE s.week_start_at::date = p_week_start);
END;
$function$;

-- B28 · base de brincar para a prova LOCAL (Postgres do contentor, nunca produção).
-- Colunas lidas da produção por SELECT (information_schema / pg_proc, 06/12/2026). Só as
-- colunas e funções que a PROPOSTA usa. Cópias VERBATIM da produção: log_admin_action (as
-- duas assinaturas) e os CHECK da tabela complaints. Duplos (mesma assinatura, lógica
-- reduzida, ditos aqui):
--   auth.uid()                        -> GUC request.jwt.claim.sub
--   auth.jwt() / auth.role()          -> '{}' / 'authenticated'
--   is_admin()                        -> GUC prova.admin = '1'
--   _audit_chamada_direta_nao_admin() -> false (a auditoria grava sempre na prova)
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN CREATE ROLE anon NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN CREATE ROLE authenticated NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN CREATE ROLE service_role NOLOGIN BYPASSRLS; END IF;
END $$;

CREATE SCHEMA IF NOT EXISTS auth;
CREATE OR REPLACE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS
$$ SELECT nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
CREATE OR REPLACE FUNCTION auth.jwt() RETURNS jsonb LANGUAGE sql STABLE AS $$ SELECT '{}'::jsonb $$;
CREATE OR REPLACE FUNCTION auth.role() RETURNS text LANGUAGE sql STABLE AS $$ SELECT 'authenticated'::text $$;
CREATE TABLE auth.users (id uuid PRIMARY KEY);
GRANT USAGE ON SCHEMA auth TO anon, authenticated, service_role;
GRANT USAGE ON SCHEMA public TO anon, authenticated, service_role;

CREATE TABLE public.platform_settings (
  key text PRIMARY KEY, value jsonb NOT NULL, description text, category text,
  updated_at timestamptz NOT NULL DEFAULT now(), updated_by uuid, is_secret boolean NOT NULL DEFAULT false);
INSERT INTO public.platform_settings (key, value) VALUES
  ('claude_robos', '{"ligado": true, "edge-suporte": {"nome": "Chat de ajuda na app", "usar": true, "modelo": "claude-sonnet-5-5", "prioridade": 1}}');

CREATE TABLE public.admin_audit_log (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), admin_id uuid, admin_email text, action text NOT NULL,
  entity_type text, entity_id uuid, details jsonb NOT NULL DEFAULT '{}'::jsonb, ip_address text,
  created_at timestamptz NOT NULL DEFAULT now(), entity_id_text text);

CREATE TABLE public.ia_robos_regra (
  robo text PRIMARY KEY, classe text NOT NULL CHECK (classe IN ('pessoas', 'privado', 'jai', 'interno')),
  nota text, atualizado_em timestamptz NOT NULL DEFAULT now());
INSERT INTO public.ia_robos_regra (robo, classe, nota) VALUES ('edge-suporte', 'pessoas', 'Chat de ajuda na app');

CREATE TABLE public.drivers (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), user_id uuid UNIQUE, name text, phone text NOT NULL DEFAULT '',
  approval_status text NOT NULL DEFAULT 'pending', is_banned boolean NOT NULL DEFAULT false, deleted_at timestamptz);

CREATE TABLE public.orders (
  id text PRIMARY KEY, created_at timestamptz DEFAULT now(), user_id uuid, status text,
  service_type text, vendor_name text, is_partner_store boolean, payment_method text,
  assigned_driver_id text, client_phone text, customer_name text, customer_notes text,
  dropoff_address text, apartment_delivery boolean, bag_count integer, cash_total_due numeric,
  deixar_a_porta boolean, has_age_restricted boolean, is_purchase_finalized boolean,
  errand_description text, is_test_order boolean);

-- complaints: colunas e CHECK copiados da produção.
CREATE TABLE public.complaints (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), reporter_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  reporter_role text NOT NULL CHECK (reporter_role = ANY (ARRAY['client'::text, 'driver'::text, 'partner'::text])),
  category text NOT NULL CHECK (category = ANY (ARRAY['order_issue'::text, 'payment_issue'::text, 'driver_behavior'::text, 'partner_behavior'::text, 'app_bug'::text, 'other'::text])),
  subject text NOT NULL CHECK ((length(subject) >= 3) AND (length(subject) <= 200)),
  body text NOT NULL CHECK ((length(body) >= 5) AND (length(body) <= 5000)),
  related_order_id text REFERENCES public.orders(id) ON DELETE SET NULL,
  status text NOT NULL DEFAULT 'open' CHECK (status = ANY (ARRAY['open'::text, 'in_progress'::text, 'resolved'::text, 'dismissed'::text])),
  admin_notes text NOT NULL DEFAULT '', resolved_at timestamptz, resolved_by uuid,
  created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now());

CREATE OR REPLACE FUNCTION public.is_admin() RETURNS boolean LANGUAGE sql STABLE AS
$$ SELECT coalesce(current_setting('prova.admin', true), '') = '1' $$;
CREATE OR REPLACE FUNCTION public._audit_chamada_direta_nao_admin() RETURNS boolean LANGUAGE sql STABLE AS $$ SELECT false $$;

-- log_admin_action: as duas assinaturas, verbatim da produção.
CREATE OR REPLACE FUNCTION public.log_admin_action(p_action_type text, p_entity_type text, p_entity_id text, p_details jsonb DEFAULT NULL::jsonb)
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $function$
declare v_uuid uuid;
begin
  if public._audit_chamada_direta_nao_admin() then
    return;
  end if;
  if p_entity_id ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    v_uuid := p_entity_id::uuid;
  end if;
  insert into public.admin_audit_log (admin_id, admin_email, action, entity_type, entity_id, entity_id_text, details)
  values (auth.uid(),
          coalesce(auth.jwt() ->> 'email', auth.jwt() -> 'user_metadata' ->> 'email'),
          coalesce(nullif(trim(p_action_type), ''), 'acao_admin'),
          p_entity_type, v_uuid, p_entity_id, coalesce(p_details, '{}'::jsonb));
exception when others then
  raise warning 'log_admin_action(text): auditoria falhou: %', sqlerrm;
end;
$function$;
CREATE OR REPLACE FUNCTION public.log_admin_action(p_action text, p_entity_type text DEFAULT NULL::text, p_entity_id uuid DEFAULT NULL::uuid, p_details jsonb DEFAULT '{}'::jsonb)
 RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $function$
declare
  v_admin_id    uuid;
  v_admin_email text;
  v_log_id      uuid;
begin
  if public._audit_chamada_direta_nao_admin() then
    return null;
  end if;

  v_admin_id := auth.uid();
  v_admin_email := coalesce(auth.jwt() ->> 'email', (auth.jwt() -> 'user_metadata' ->> 'email'));

  if v_admin_id is null then
    raise exception 'log_admin_action: not authenticated';
  end if;
  if p_action is null or length(trim(p_action)) = 0 then
    raise exception 'log_admin_action: action cannot be null or empty';
  end if;

  insert into public.admin_audit_log (admin_id, admin_email, action, entity_type, entity_id, details)
  values (v_admin_id, v_admin_email, p_action, p_entity_type, p_entity_id, coalesce(p_details, '{}'::jsonb))
  returning id into v_log_id;

  return v_log_id;
end;
$function$;

-- Na produção authenticated lê orders/drivers pelas RLS próprias; as funções da PROPOSTA
-- são SECURITY DEFINER e não dependem disso.
GRANT SELECT ON ALL TABLES IN SCHEMA public TO authenticated;

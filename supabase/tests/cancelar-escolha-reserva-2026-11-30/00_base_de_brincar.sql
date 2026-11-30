-- Base de brincar para provar as migrações da missão cancelar-escolha-reserva-2026-11-30 num Postgres
-- LOCAL e vazio (nunca em produção). Imita só o que as migrações tocam: tabelas mínimas e funções de
-- fora (cron, cofre, pg_net, avisos) trocadas por registos em tabelas, para se ver o que foi chamado.
-- Corre-se pelo provar.sh desta pasta.

DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN CREATE ROLE service_role; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN CREATE ROLE authenticated; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN CREATE ROLE anon; END IF;
END $$;

CREATE SCHEMA extensions;
CREATE SCHEMA cron;
CREATE TABLE cron.job (jobname text PRIMARY KEY, schedule text, command text);
CREATE FUNCTION cron.schedule(p_nome text, p_quando text, p_comando text) RETURNS bigint LANGUAGE plpgsql AS $$
BEGIN
  INSERT INTO cron.job VALUES (p_nome, p_quando, p_comando)
  ON CONFLICT (jobname) DO UPDATE SET schedule = excluded.schedule, command = excluded.command;
  RETURN 1;
END $$;

CREATE SCHEMA vault;
CREATE TABLE vault.decrypted_secrets (name text PRIMARY KEY, decrypted_secret text);
INSERT INTO vault.decrypted_secrets VALUES ('project_url', 'https://exemplo.invalid'), ('service_role_key', 'chave-de-brincar');

CREATE SCHEMA net;
CREATE TABLE net.pedidos (id bigserial PRIMARY KEY, url text, headers jsonb, body jsonb);
CREATE FUNCTION net.http_post(url text, headers jsonb DEFAULT '{}', body jsonb DEFAULT '{}', timeout_milliseconds integer DEFAULT 5000)
RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE v bigint;
BEGIN
  INSERT INTO net.pedidos (url, headers, body) VALUES (url, headers, body) RETURNING id INTO v;
  RETURN v;
END $$;

CREATE TABLE public.platform_settings (
  key text PRIMARY KEY, value jsonb NOT NULL, description text, category text,
  updated_at timestamptz NOT NULL DEFAULT now());

CREATE TABLE public.e2e_log (
  id bigserial PRIMARY KEY, fluxo text, passo text, estado text, detalhe text, device text,
  criado_em timestamptz DEFAULT now());

CREATE TABLE public.orders (
  id text PRIMARY KEY, user_id uuid, status text NOT NULL DEFAULT 'created',
  payment_status text NOT NULL DEFAULT 'pending', payment_method text, payment_intent_id text,
  cancel_reason text, cancel_fee double precision, customer_total numeric, final_total numeric, total numeric,
  wallet_applied_cents integer NOT NULL DEFAULT 0, is_test_order boolean DEFAULT false,
  is_partner_store boolean DEFAULT false, service_type text, cancellation_initiator text,
  restaurant_id text, created_at timestamptz NOT NULL DEFAULT now());

CREATE TABLE public.support_pending_actions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), action_type text NOT NULL,
  action_payload jsonb NOT NULL DEFAULT '{}', status text NOT NULL DEFAULT 'pending',
  proposed_at timestamptz NOT NULL DEFAULT now());

CREATE TABLE public.in_app_notifications (
  id bigserial PRIMARY KEY, user_id uuid, kind text, title text, body text, related_id text);
CREATE FUNCTION public._push_in_app_notification(p_user uuid, p_kind text, p_title text, p_body text, p_related text)
RETURNS void LANGUAGE sql AS $$
  INSERT INTO public.in_app_notifications (user_id, kind, title, body, related_id) VALUES (p_user, p_kind, p_title, p_body, p_related);
$$;

CREATE TABLE public.avisos_admin (
  id bigserial PRIMARY KEY, event_type text, summary text, entity_type text, entity_id text, payload jsonb, deep_link text);
CREATE FUNCTION public.notify_admin_urgent_push(p_event_type text, p_summary text, p_entity_type text, p_entity_id text, p_payload jsonb, p_deep_link text)
RETURNS uuid LANGUAGE plpgsql AS $$
BEGIN
  INSERT INTO public.avisos_admin (event_type, summary, entity_type, entity_id, payload, deep_link)
  VALUES (p_event_type, p_summary, p_entity_type, p_entity_id, p_payload, p_deep_link);
  RETURN gen_random_uuid();
END $$;

-- O aviso de cancelamento como está hoje em produção (20261027180000), para a migração o substituir.
CREATE FUNCTION public._notify_on_order_cancel() RETURNS trigger LANGUAGE plpgsql
SET search_path TO 'public', 'extensions', 'pg_temp' AS $function$
BEGIN
  IF COALESCE(NEW.is_test_order, false) AND COALESCE(NEW.cancel_reason, '') LIKE 'Demonstracao%' THEN
    RETURN NEW;
  END IF;
  IF NEW.status = 'cancelled' AND OLD.status <> 'cancelled' AND NEW.user_id IS NOT NULL THEN
    PERFORM _push_in_app_notification(NEW.user_id, 'cancellation', 'Pedido cancelado',
      'O teu pedido ' || LEFT(NEW.id, 8) || ' foi cancelado. Reembolso em curso se aplicável.', NEW.id);
  END IF;
  RETURN NEW;
END $function$;
CREATE TRIGGER trg_notify_on_order_cancel AFTER UPDATE OF status ON public.orders FOR EACH ROW
  WHEN (((new.status = 'cancelled'::text) AND (old.status IS DISTINCT FROM 'cancelled'::text)))
  EXECUTE FUNCTION _notify_on_order_cancel();

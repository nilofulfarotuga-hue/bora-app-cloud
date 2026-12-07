-- B26 · base de brincar para a prova LOCAL (Postgres do contentor, nunca produção).
-- Colunas e funções lidas da produção por SELECT (pg_proc / information_schema, 06/12/2026).
-- Só as colunas que a PROPOSTA usa. Cópias VERBATIM da produção (para a prova correr pelo
-- mesmo caminho): driver_accept_offer, aceita_papel e o gatilho _guard_order_driver_state.
-- Duplos (mesma assinatura, lógica reduzida, ditos aqui):
--   auth.uid()                 -> GUC request.jwt.claim.sub
--   is_admin()                 -> GUC prova.admin = '1'
--   get_setting(k)             -> lê platform_settings
--   driver_gps_last_at(u, d)   -> drivers.last_heartbeat_at (na produção: última posição GPS)
--   _modo_demo_estafeta()      -> GUC prova.demo_uid
--   _e_pedido_demo_loja(id)    -> orders.is_test_order AND restaurant_id = 'loja-demo'
--   _estafeta_fiscal_bloqueado -> GUC prova.fiscal_bloqueado (uids separados por vírgula)
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN CREATE ROLE anon NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN CREATE ROLE authenticated NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN CREATE ROLE service_role NOLOGIN BYPASSRLS; END IF;
END $$;

CREATE SCHEMA IF NOT EXISTS auth;
CREATE OR REPLACE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS
$$ SELECT nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
GRANT USAGE ON SCHEMA auth TO anon, authenticated, service_role;
GRANT USAGE ON SCHEMA public TO anon, authenticated, service_role;

CREATE TABLE public.platform_settings (
  key text PRIMARY KEY, value jsonb NOT NULL, description text, category text,
  updated_at timestamptz NOT NULL DEFAULT now(), updated_by uuid, is_secret boolean NOT NULL DEFAULT false);

CREATE TABLE public.admin_audit_log (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), admin_id uuid, admin_email text, action text NOT NULL,
  entity_type text, entity_id uuid, details jsonb NOT NULL DEFAULT '{}'::jsonb, ip_address text,
  created_at timestamptz NOT NULL DEFAULT now(), entity_id_text text);

CREATE TABLE public.drivers (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), user_id uuid UNIQUE, name text, phone text,
  is_online boolean, vehicle_type text, lat double precision, lng double precision,
  approval_status text, is_banned boolean, banned_until timestamptz, deleted_at timestamptz,
  work_mode text, last_heartbeat_at timestamptz);

CREATE TABLE public.tvde_rides (id uuid PRIMARY KEY DEFAULT gen_random_uuid(), driver_id uuid, status text);
CREATE TABLE public.preferencias_papel (user_id uuid, papel text, aceita boolean, PRIMARY KEY (user_id, papel));

CREATE TABLE public.orders (
  id text PRIMARY KEY, created_at timestamptz NOT NULL DEFAULT now(), status text,
  service_type text, driver_id uuid, assigned_driver_id text, current_driver_offer_id text,
  driver_offer_expires_at timestamptz, driver_phone text, vendor_name text,
  pickup_address text, pickup_street text, dropoff_street text, dropoff_city text,
  pickup_lat numeric, pickup_lng numeric, driver_earnings numeric, tip_amount_cents integer,
  distance_km numeric, requires_car boolean, dispatch_calling_since timestamptz,
  errand_home_stop boolean, errand_return_leg boolean, is_test_order boolean, restaurant_id text);

CREATE OR REPLACE FUNCTION public.is_admin() RETURNS boolean LANGUAGE sql STABLE AS
$$ SELECT auth.uid() IS NOT NULL AND coalesce(current_setting('prova.admin', true), '') = '1' $$;
CREATE OR REPLACE FUNCTION public.get_setting(p_key text) RETURNS jsonb LANGUAGE sql STABLE AS
$$ SELECT value FROM public.platform_settings WHERE key = p_key $$;
CREATE OR REPLACE FUNCTION public.driver_gps_last_at(p_user_id uuid, p_driver_id uuid) RETURNS timestamptz
LANGUAGE sql STABLE AS $$ SELECT last_heartbeat_at FROM public.drivers WHERE user_id = p_user_id OR id = p_driver_id LIMIT 1 $$;
-- Cópia VERBATIM da produção (06/12/2026).
CREATE OR REPLACE FUNCTION public.aceita_papel(p_user_id uuid, p_papel text)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT COALESCE(
    (SELECT p.aceita FROM public.preferencias_papel p
      WHERE p.user_id = p_user_id AND p.papel = p_papel),
    true
  );
$function$;
CREATE OR REPLACE FUNCTION public._modo_demo_estafeta() RETURNS uuid LANGUAGE sql STABLE AS
$$ SELECT nullif(current_setting('prova.demo_uid', true), '')::uuid $$;
CREATE OR REPLACE FUNCTION public._e_pedido_demo_loja(p_order_id text) RETURNS boolean LANGUAGE sql STABLE AS
$$ SELECT EXISTS (SELECT 1 FROM public.orders o WHERE o.id = p_order_id
                   AND coalesce(o.is_test_order, false) AND o.restaurant_id = 'loja-demo') $$;
CREATE OR REPLACE FUNCTION public._estafeta_fiscal_bloqueado(p_uid uuid) RETURNS boolean LANGUAGE sql STABLE AS
$$ SELECT p_uid::text = ANY (string_to_array(coalesce(current_setting('prova.fiscal_bloqueado', true), ''), ',')) $$;

-- Cópia VERBATIM da produção (06/12/2026).
CREATE OR REPLACE FUNCTION public._guard_order_driver_state()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NEW.status IN ('driverAccepted', 'pickedUp', 'onTheWay', 'delivered')
     AND COALESCE(NEW.service_type, '') <> 'takeaway'
     AND (NEW.driver_id IS NULL OR NEW.assigned_driver_id IS NULL) THEN
    RAISE EXCEPTION
      'order_driver_required: status % requires driver_id and assigned_driver_id',
      NEW.status
      USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END;
$function$;
CREATE TRIGGER trg_guard_order_driver_state BEFORE INSERT OR UPDATE OF status, driver_id, assigned_driver_id
  ON public.orders FOR EACH ROW EXECUTE FUNCTION public._guard_order_driver_state();

-- Cópia VERBATIM da produção (06/12/2026): a RPC oficial de aceitar uma oferta do despacho.
-- (O comentário do fecho mensal foi tirado; o código é o mesmo.)
CREATE OR REPLACE FUNCTION public.driver_accept_offer(p_order_id text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_rows integer;
  v_fiscal_bloqueado boolean := false;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'unauthorized');
  END IF;
  v_fiscal_bloqueado := public._estafeta_fiscal_bloqueado(v_uid);
  PERFORM set_config('app.order_transition_source', 'driver_accept_offer', true);
  UPDATE public.orders
     SET assigned_driver_id = v_uid::text,
         driver_id = v_uid,
         status = 'driverAccepted',
         current_driver_offer_id = NULL,
         driver_offer_expires_at = NULL,
         driver_phone = COALESCE(
           driver_phone,
           (SELECT d.phone FROM public.drivers d
             WHERE d.user_id = v_uid LIMIT 1)
         )
   WHERE id = p_order_id
     AND status = 'callingDriver'
     AND assigned_driver_id IS NULL
     AND current_driver_offer_id = v_uid::text
     AND NOT v_fiscal_bloqueado;
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  IF v_rows = 0 THEN
    IF EXISTS (
      SELECT 1 FROM public.orders
      WHERE id = p_order_id
        AND assigned_driver_id = v_uid::text
        AND status IN ('driverAccepted', 'pickedUp', 'onTheWay', 'delivered')
    ) THEN
      RETURN jsonb_build_object('ok', true, 'order_id', p_order_id,
                                'status', 'driverAccepted',
                                'idempotent', true);
    END IF;
    IF v_fiscal_bloqueado THEN
      RETURN jsonb_build_object('ok', false, 'error', 'estafeta_sem_nif_atividade',
                                'hint', 'Confirme o NIF e a atividade aberta nas Finanças na app');
    END IF;
    RETURN jsonb_build_object('ok', false, 'error', 'offer_expired_or_taken');
  END IF;
  RETURN jsonb_build_object('ok', true, 'order_id', p_order_id,
                            'status', 'driverAccepted');
END;
$function$;
GRANT EXECUTE ON FUNCTION public.driver_accept_offer(text) TO authenticated;

-- Estafetas de teste (centro da Guarda ~ 40.5373, -7.2680).
INSERT INTO public.drivers (user_id, name, phone, is_online, vehicle_type, lat, lng, approval_status, last_heartbeat_at) VALUES
  ('aaaaaaaa-0000-0000-0000-00000000000a', 'Estafeta A', '911000001', true,  'moto', 40.5373, -7.2680, 'approved', now()),
  ('bbbbbbbb-0000-0000-0000-00000000000b', 'Estafeta B', '911000002', true,  'moto', 40.5375, -7.2682, 'approved', now()),
  ('cccccccc-0000-0000-0000-00000000000c', 'Estafeta C', '911000003', true,  'car',  40.5380, -7.2690, 'approved', now()),
  ('dddddddd-0000-0000-0000-00000000000d', 'Estafeta D offline', '911000004', false, 'moto', 40.5373, -7.2680, 'approved', now()),
  ('eeeeeeee-0000-0000-0000-00000000000e', 'Estafeta E ocupado', '911000005', true, 'moto', 40.5373, -7.2680, 'approved', now()),
  ('ffffffff-0000-0000-0000-00000000000f', 'Estafeta F papel desligado', '911000006', true, 'moto', 40.5373, -7.2680, 'approved', now());
INSERT INTO public.preferencias_papel VALUES ('ffffffff-0000-0000-0000-00000000000f', 'delivery', false);

-- Pedidos.
INSERT INTO public.orders (id, status, service_type, vendor_name, pickup_street, dropoff_city, pickup_lat, pickup_lng,
                           driver_earnings, tip_amount_cents, distance_km, dispatch_calling_since,
                           current_driver_offer_id, driver_offer_expires_at, requires_car,
                           errand_home_stop, errand_return_leg, is_test_order, restaurant_id, assigned_driver_id, driver_id) VALUES
  ('P1-perto',    'callingDriver', 'restaurant', 'Sushi Teste', 'Rua do Comércio', 'Guarda', 40.5390, -7.2700, 4.60, 100, 2.1, now() - interval '4 minutes', NULL, NULL, false, false, false, false, 'loja-a', NULL, NULL),
  ('P2-oferta-C', 'callingDriver', 'restaurant', 'Pizza Teste', 'Rua Direita', 'Guarda', 40.5400, -7.2710, 5.00, 0, 3.0, now() - interval '2 minutes', 'cccccccc-0000-0000-0000-00000000000c', now() + interval '40 seconds', false, false, false, false, 'loja-b', NULL, NULL),
  ('P3-carro',    'callingDriver', 'carryGroceries', 'Mercado', 'Av. Teste', 'Guarda', 40.5380, -7.2690, 6.20, 0, 2.0, now() - interval '1 minute', NULL, NULL, true, false, false, false, 'loja-c', NULL, NULL),
  ('P4-longe',    'callingDriver', 'restaurant', 'Longe', 'Celorico', 'Celorico', 40.6360, -7.3930, 9.00, 0, 15.0, now(), NULL, NULL, false, false, false, false, 'loja-d', NULL, NULL),
  ('P5-ja-tem',   'driverAccepted', 'restaurant', 'Já tem', 'Rua X', 'Guarda', 40.5373, -7.2680, 4.00, 0, 1.0, now(), NULL, NULL, false, false, false, false, 'loja-e', 'cccccccc-0000-0000-0000-00000000000c', 'cccccccc-0000-0000-0000-00000000000c'),
  ('P6-favor',    'callingDriver', 'errand', 'Favor', 'Farmácia', 'Guarda', 40.5376, -7.2684, 5.50, 0, 1.5, now() - interval '30 seconds', NULL, NULL, false, true, true, false, NULL, NULL, NULL),
  ('P7-demo',     'callingDriver', 'restaurant', 'Loja demo', 'Rua Demo', 'Guarda', 40.5373, -7.2680, 4.00, 0, 1.0, now(), NULL, NULL, false, false, false, true, 'loja-demo', NULL, NULL),
  ('E1-ativo',    'pickedUp', 'restaurant', 'Ativo1', 'R', 'Guarda', 40.5373, -7.2680, 4, 0, 1, now(), NULL, NULL, false, false, false, false, 'x', 'eeeeeeee-0000-0000-0000-00000000000e', 'eeeeeeee-0000-0000-0000-00000000000e'),
  ('E2-ativo',    'pickedUp', 'restaurant', 'Ativo2', 'R', 'Guarda', 40.5373, -7.2680, 4, 0, 1, now(), NULL, NULL, false, false, false, false, 'x', 'eeeeeeee-0000-0000-0000-00000000000e', 'eeeeeeee-0000-0000-0000-00000000000e'),
  ('E3-ativo',    'onTheWay', 'restaurant', 'Ativo3', 'R', 'Guarda', 40.5373, -7.2680, 4, 0, 1, now(), NULL, NULL, false, false, false, false, 'x', 'eeeeeeee-0000-0000-0000-00000000000e', 'eeeeeeee-0000-0000-0000-00000000000e');

-- Como no Supabase: tabelas novas nascem com ALL para anon/authenticated (pior caso para a
-- tabela de registo da PROPOSTA, que só se defende com RLS sem políticas).
GRANT SELECT ON ALL TABLES IN SCHEMA public TO authenticated;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON TABLES TO anon, authenticated;

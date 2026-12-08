-- Base de brincar (Postgres LOCAL, nunca produção) para provar a migração
DO $r$ BEGIN IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN CREATE ROLE service_role; END IF; END $r$;
-- 20261208120000_cartao_reserva_portoes_que_faltavam.sql com o comportamento real.
-- As duas funções que importam (enforce_payment_before_preparing e partner_sem_resposta_chamar_estafeta)
-- estão aqui com o texto lido NO AR a 08/12/2026 (pg_get_functiondef). As outras três só têm a linha do
-- portão, para a migração as poder trocar.

CREATE SCHEMA IF NOT EXISTS auth;
CREATE SCHEMA IF NOT EXISTS cron;
CREATE OR REPLACE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql AS $$ SELECT NULL::uuid $$;
CREATE OR REPLACE FUNCTION cron.schedule(text, text, text) RETURNS bigint LANGUAGE sql AS $$ SELECT 1::bigint $$;
CREATE OR REPLACE FUNCTION public.is_admin() RETURNS boolean LANGUAGE sql AS $$ SELECT false $$;

CREATE TABLE public.platform_settings (key text PRIMARY KEY, value jsonb, description text, category text);
INSERT INTO public.platform_settings (key, value) VALUES ('partner_sem_resposta_chamar_estafeta_minutos', '30');
CREATE TABLE public.e2e_log (id bigserial, fluxo text, passo text, estado text, detalhe text, device text, run_id text,
  created_at timestamptz DEFAULT now());
CREATE TABLE public.order_lifecycle_errors (order_id text, component text, error_message text);

CREATE TABLE public.orders (
  id text PRIMARY KEY,
  status text NOT NULL DEFAULT 'created',
  payment_method text,
  payment_status text,
  payment_intent_id text,
  is_partner_store boolean,
  service_type text,
  scheduled_for timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  assigned_driver_id text,
  driver_id text,
  prep_time_minutes int
);

-- ── texto NO AR a 08/12/2026 ──────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.enforce_payment_before_preparing()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  -- Only check status transitions from 'created' to anything else
  IF OLD.status = 'created' AND NEW.status <> 'created' THEN
    -- Cash payments are auto-confirmed, no payment gate needed
    IF NEW.payment_method = 'cash' THEN
      RETURN NEW;
    END IF;

    -- For card/mbway, payment_status MUST be 'paid' before any status advance
    IF NEW.payment_status <> 'paid' THEN
      -- EXCEPTION: allow status='cancelled' regardless of payment_status
      -- (cancellation flow needs to work even when payment failed)
      IF NEW.status = 'cancelled' THEN
        RETURN NEW;
      END IF;

      RAISE EXCEPTION 'PAYMENT_NOT_CONFIRMED: cannot advance order % from created to % while payment_status is %',
        NEW.id, NEW.status, NEW.payment_status;
    END IF;
  END IF;

  RETURN NEW;
END;
$function$;
CREATE TRIGGER orders_enforce_payment_before_preparing BEFORE UPDATE ON public.orders
  FOR EACH ROW EXECUTE FUNCTION enforce_payment_before_preparing();

CREATE OR REPLACE FUNCTION public.partner_sem_resposta_chamar_estafeta()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_min integer;
  r     record;
  n     integer := 0;
begin
  if auth.uid() is not null and not public.is_admin() then
    return 0;
  end if;

  select (value #>> '{}')::integer into v_min
    from public.platform_settings where key = 'partner_sem_resposta_chamar_estafeta_minutos';
  v_min := coalesce(v_min, 30);
  if v_min <= 0 then return 0; end if;

  for r in
    select o.id
      from public.orders o
     where o.status = 'created'
       and coalesce(o.is_partner_store, false)
       and o.service_type = 'restaurant'
       and o.scheduled_for is null
       and o.created_at < now() - make_interval(mins => v_min)
       and o.created_at > now() - interval '3 hours'
       and o.assigned_driver_id is null
       and o.driver_id is null
       and (coalesce(o.payment_method, 'cash') = 'cash' or o.payment_status = 'paid')
     order by o.created_at
     limit 20
     for update skip locked
  loop
    begin
      perform set_config('app.order_transition_source', 'partner_sem_resposta_chamar_estafeta', true);
      update public.orders set status = 'preparing'
       where id = r.id and status = 'created';
      if found then
        update public.orders set prep_time_minutes = 5
         where id = r.id and status = 'preparing';
        n := n + 1;
      end if;
    exception when others then
      insert into public.order_lifecycle_errors (order_id, component, error_message)
      values (r.id, 'partner_sem_resposta_chamar_estafeta', sqlerrm);
    end;
  end loop;
  return n;
end $function$;

-- ── só a linha do portão (o corpo verdadeiro está no ar; aqui só se prova que a troca encaixa) ──
CREATE OR REPLACE FUNCTION public.partner_auto_dispatch_ready_orders() RETURNS integer LANGUAGE sql AS $f$
  SELECT count(*)::int FROM public.orders WHERE status = 'readyForPickup'
       AND (COALESCE(payment_method, 'cash') = 'cash' OR payment_status = 'paid')
$f$;
CREATE OR REPLACE FUNCTION public.partner_mark_ready(p_order_id text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v_order record;
BEGIN
  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id;
  IF COALESCE(v_order.payment_method, 'cash') <> 'cash'
     AND v_order.payment_status <> 'paid' THEN
    RETURN 'payment_not_confirmed';
  END IF;
  RETURN 'ok';
END $f$;
CREATE OR REPLACE FUNCTION public.admin_loja_marcar_pronto(p_order_id text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v_order record;
BEGIN
  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id;
  if coalesce(v_order.payment_method, '') <> 'cash' and v_order.payment_status <> 'paid' then
    return 'payment_not_confirmed';
  end if;
  return 'ok';
END $f$;

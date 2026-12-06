-- B30 · base de brincar para a prova LOCAL (Postgres 16 do contentor). NUNCA aplicar noutro lado.
-- Copia, à mão, só o que as PROPOSTAS do B30 usam de produção (lido por SELECT a 06/12/2026):
-- colunas de orders / drivers / payouts / ledger_entries / user_balance_snapshots /
-- driver_weekly_settlements / platform_settings / tvde_rides / tvde_cancel_compensations / tips /
-- driver_transactions / order_receipts_v2 / admin_audit_log / admin_notifications, as restrições
-- de payouts e ledger_entries (incluindo o ledger só-de-acrescentar) e CÓPIAS FIÉIS
-- (pg_get_functiondef) das funções oficiais que as PROPOSTAS chamam ou substituem:
-- compute_driver_settlement (a de produção, ANTES do B30), driver_settlement_week_bounds,
-- order_cash_in_hand, order_driver_reimbursement, pedido_parceiro_chamou,
-- gorjetas_online_do_prestador, recompute_user_balance, ledger_after_insert_recompute,
-- ledger_append_only_guard, is_admin (sem a lista de emails do dono), _admin_op_guard,
-- notify_admin_event (sem o filtro de demonstração). log_admin_action simplificada (só grava).

do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin bypassrls; end if;
end $$;

-- Como no Supabase: tudo o que nasce em public fica aberto; cada migração fecha o que não é para eles.
alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
alter default privileges in schema public grant all on sequences to anon, authenticated, service_role;
alter default privileges in schema public grant execute on functions to anon, authenticated, service_role;

create schema if not exists auth;
grant usage on schema public, auth to anon, authenticated, service_role;

create table auth.users (id uuid primary key, email text, raw_app_meta_data jsonb default '{}'::jsonb);
create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
$$;
create function auth.role() returns text language sql stable as $$
  select coalesce(nullif(current_setting('request.jwt.claim.role', true), ''), 'anon')
$$;
create function auth.jwt() returns jsonb language sql stable as $$
  select coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb
$$;
grant execute on all functions in schema auth to anon, authenticated, service_role;

create table public.platform_settings (
  key text primary key, value jsonb not null, description text, category text,
  updated_at timestamptz default now(), updated_by uuid, is_secret boolean not null default false);
insert into public.platform_settings (key, value, description, category) values
  ('stripe_connect_enabled', 'false'::jsonb, 'Connect', 'stripe');

create table public.drivers (
  id uuid primary key default gen_random_uuid(), user_id uuid unique, name text, phone text,
  email text, approval_status text, is_banned boolean, deleted_at timestamptz,
  blocked_for_debt boolean, debt_cents integer, mbway_phone text, iban text,
  stripe_account_id text, stripe_payouts_enabled boolean, stripe_account_owner text);

create table public.orders (
  id text primary key, user_id uuid, status text, price numeric, is_partner_store boolean,
  payment_method text, assigned_driver_id text, driver_earnings numeric, order_type text,
  is_purchase_finalized boolean, final_purchase_value double precision,
  wallet_applied_cents integer, tokens_applied_value_cents integer,
  menu_credit_applied_cents integer, delivered_at timestamptz, cash_total_due numeric,
  final_total numeric, is_test_order boolean, debt_collected_cents integer,
  takeaway_picked_up_at timestamptz);

create table public.order_receipts_v2 (
  order_id text, driver_typed_total_cents integer, reimbursement_amount_cents integer,
  created_at timestamptz default now());

create table public.tvde_rides (
  driver_id uuid, est_fare_cents integer, final_fare_cents integer, driver_earn_cents integer,
  payment_method text, status text, created_at timestamptz, cash_in_hand_cents integer);
create table public.tvde_cancel_compensations (driver_id uuid, driver_cents integer, created_at timestamptz);
create table public.tips (
  target text, order_id text, provider_user_id uuid, method text, status text,
  paid_at timestamptz, liquido_prestador_cents integer);
create table public.driver_transactions (
  id uuid primary key default gen_random_uuid(), driver_id uuid, order_id uuid, amount numeric,
  type text, created_at timestamptz default now(), status text, processed_at timestamptz,
  processed_by uuid, notes text);

-- payouts e ledger_entries: as colunas e as restrições de produção.
create table public.payouts (
  id uuid primary key default gen_random_uuid(),
  user_id text not null,
  user_type text not null check (user_type = any (array['driver','restaurant'])),
  amount numeric not null check (amount > 0),
  status text not null default 'pending' check (status = any (array['pending','paid','failed'])),
  created_at timestamptz not null default now());

create table public.ledger_entries (
  id uuid primary key default gen_random_uuid(),
  user_id text not null,
  user_type text not null check (user_type = any (array['driver','restaurant','platform'])),
  order_id uuid,
  amount numeric not null check (amount <> 0),
  type text not null check (type = any (array['earning','cash_adjustment','commission','payout',
                                              'deposit_volta','embalagem','cartao_fidelidade'])),
  reference text not null,
  created_at timestamptz not null default now(),
  constraint ux_ledger_idempotency unique nulls not distinct (order_id, user_id, type, reference));

create table public.user_balance_snapshots (
  user_id text not null, user_type text not null, balance numeric, updated_at timestamptz,
  primary key (user_id, user_type));

create table public.driver_weekly_settlements (
  id uuid primary key default gen_random_uuid(),
  driver_id uuid not null references public.drivers(user_id),
  week_start_at timestamptz not null, week_end_at timestamptz not null,
  total_deliveries integer not null default 0, total_earnings numeric not null default 0,
  total_cash_received numeric not null default 0, total_card_orders numeric not null default 0,
  cash_adjustments_due numeric not null default 0, tokens_converted_value numeric not null default 0,
  net_balance numeric not null default 0,
  direction text not null check (direction = any (array['bora_pays_driver','driver_pays_bora','zero'])),
  status text not null default 'pending' check (status = any (array['pending','paid','received','disputed'])),
  payment_method text default 'mbway', payment_reference text, paid_at timestamptz, paid_by uuid,
  notes text, created_at timestamptz not null default now(),
  tvde_rides_count integer default 0, tvde_earnings numeric default 0, tvde_cash_received numeric default 0,
  total_reimbursements numeric not null default 0, pago_loja_na_recolha numeric not null default 0,
  unique (driver_id, week_start_at));

create table public.admin_audit_log (
  id uuid primary key default gen_random_uuid(), admin_id uuid, admin_email text, action text,
  entity_type text, entity_id uuid, details jsonb, ip_address text,
  created_at timestamptz default now(), entity_id_text text);
create table public.admin_notifications (
  id uuid primary key default gen_random_uuid(), created_at timestamptz default now(),
  event_type text, severity text, entity_type text, entity_id text, summary text,
  payload jsonb, deep_link text, read_at timestamptz, archived_at timestamptz);

-- ── cópias de produção ───────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.is_admin()
 RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $function$
DECLARE v_uid UUID := auth.uid();
BEGIN
  IF v_uid IS NULL THEN RETURN false; END IF;
  RETURN EXISTS (SELECT 1 FROM auth.users WHERE id = v_uid
                   AND COALESCE(raw_app_meta_data->>'role','') = 'admin');
END;
$function$;

CREATE OR REPLACE FUNCTION public._admin_op_guard()
 RETURNS TABLE(admin_id uuid, admin_email text)
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
declare v_uid uuid; v_email text; v_app_role text;
begin
  v_uid := auth.uid();
  if v_uid is null then
    raise exception 'admin_required: not authenticated' using errcode = '42501';
  end if;
  v_email := coalesce(auth.jwt() ->> 'email', auth.jwt() -> 'user_metadata' ->> 'email');
  v_app_role := auth.jwt() -> 'app_metadata' ->> 'role';
  if v_app_role is distinct from 'admin' and not public.is_admin() then
    raise exception 'admin_required: app_metadata.role=% (need admin)',
      coalesce(v_app_role, 'NULL') using errcode = '42501';
  end if;
  return query select v_uid, v_email;
end;
$function$;

-- simplificada: em produção salta quando a chamada não vem de um admin; aqui grava sempre.
CREATE OR REPLACE FUNCTION public.log_admin_action(p_action_type text, p_entity_type text, p_entity_id text, p_details jsonb DEFAULT NULL::jsonb)
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  insert into public.admin_audit_log (admin_id, action, entity_type, entity_id_text, details)
  values (auth.uid(), p_action_type, p_entity_type, p_entity_id, coalesce(p_details, '{}'::jsonb));
end;
$function$;

CREATE OR REPLACE FUNCTION public.notify_admin_event(p_event_type text, p_severity text, p_summary text, p_entity_type text DEFAULT NULL::text, p_entity_id text DEFAULT NULL::text, p_payload jsonb DEFAULT '{}'::jsonb, p_deep_link text DEFAULT NULL::text)
 RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
DECLARE v_id uuid; v_sev text;
BEGIN
  v_sev := CASE lower(coalesce(p_severity, ''))
             WHEN 'warning' THEN 'medium' WHEN 'warn' THEN 'medium'
             WHEN 'info' THEN 'low' WHEN 'error' THEN 'high' ELSE p_severity END;
  INSERT INTO public.admin_notifications (event_type, severity, summary, entity_type, entity_id, payload, deep_link)
  VALUES (p_event_type, v_sev, p_summary, p_entity_type, p_entity_id, COALESCE(p_payload, '{}'::jsonb), p_deep_link)
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.recompute_user_balance(p_user_id text, p_user_type text)
 RETURNS numeric LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
DECLARE
  v_balance NUMERIC(12, 2);
BEGIN
  SELECT COALESCE(SUM(amount), 0)::NUMERIC(12,2)
    INTO v_balance
  FROM public.ledger_entries
  WHERE user_id = p_user_id AND user_type = p_user_type;

  INSERT INTO public.user_balance_snapshots (user_id, user_type, balance, updated_at)
  VALUES (p_user_id, p_user_type, v_balance, now())
  ON CONFLICT (user_id, user_type) DO UPDATE
    SET balance    = EXCLUDED.balance,
        updated_at = now();

  RETURN v_balance;
END;
$function$;

CREATE OR REPLACE FUNCTION public.ledger_after_insert_recompute()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
BEGIN
  IF NEW.user_type = 'platform' THEN RETURN NEW; END IF;
  PERFORM public.recompute_user_balance(NEW.user_id, NEW.user_type);
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.ledger_append_only_guard()
 RETURNS trigger LANGUAGE plpgsql SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
BEGIN
  RAISE EXCEPTION 'ledger_entries is append-only (% rejected)', TG_OP
    USING ERRCODE = 'restrict_violation';
END;
$function$;

CREATE TRIGGER ledger_no_delete BEFORE DELETE ON public.ledger_entries FOR EACH ROW EXECUTE FUNCTION ledger_append_only_guard();
CREATE TRIGGER ledger_no_update BEFORE UPDATE ON public.ledger_entries FOR EACH ROW EXECUTE FUNCTION ledger_append_only_guard();
CREATE TRIGGER ledger_recompute_on_insert AFTER INSERT ON public.ledger_entries FOR EACH ROW EXECUTE FUNCTION ledger_after_insert_recompute();

CREATE OR REPLACE FUNCTION public.driver_settlement_week_bounds(p_anchor timestamp with time zone)
 RETURNS TABLE(week_start timestamp with time zone, week_end timestamp with time zone)
 LANGUAGE plpgsql SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
DECLARE
  v_lisbon TIMESTAMP;
  v_start_lisbon TIMESTAMP;
BEGIN
  v_lisbon := p_anchor AT TIME ZONE 'Europe/Lisbon';
  v_start_lisbon := date_trunc('week', v_lisbon);
  week_start := v_start_lisbon AT TIME ZONE 'Europe/Lisbon';
  week_end := week_start + interval '7 days' - interval '1 second';
  RETURN NEXT;
END;
$function$;

CREATE OR REPLACE FUNCTION public.pedido_parceiro_chamou(p_is_partner boolean, p_order_type text, p_user_id uuid)
 RETURNS boolean LANGUAGE sql IMMUTABLE SET search_path TO 'public'
AS $function$
  SELECT COALESCE(p_is_partner, false)
     AND p_order_type = 'partnerRestaurant'
     AND p_user_id IS NULL;
$function$;

CREATE OR REPLACE FUNCTION public.order_cash_in_hand(p_order_id text)
 RETURNS numeric LANGUAGE sql STABLE SET search_path TO 'public'
AS $function$
  SELECT ROUND((COALESCE(o.cash_total_due,
            GREATEST(0, COALESCE(o.final_total, o.price, 0)
                        - (COALESCE(o.wallet_applied_cents, 0)
                           + COALESCE(o.tokens_applied_value_cents, 0)
                           + COALESCE(o.menu_credit_applied_cents, 0)) / 100.0))
          + COALESCE(o.debt_collected_cents, 0) / 100.0)::numeric, 2)
    FROM public.orders o
   WHERE o.id = p_order_id
$function$;

CREATE OR REPLACE FUNCTION public.order_driver_reimbursement(p_order_id text)
 RETURNS numeric LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $function$
  SELECT ROUND(COALESCE(
    (SELECT COALESCE(o.final_total, o.price, 0)::numeric
       FROM public.orders o
      WHERE o.id = p_order_id
        AND public.pedido_parceiro_chamou(o.is_partner_store, o.order_type, o.user_id)),
    (SELECT COALESCE(r.reimbursement_amount_cents, r.driver_typed_total_cents)::numeric / 100
       FROM public.order_receipts_v2 r
      WHERE r.order_id::text = p_order_id
      ORDER BY r.created_at DESC
      LIMIT 1),
    (SELECT CASE WHEN COALESCE(o.is_purchase_finalized, false)
                 THEN COALESCE(o.final_purchase_value, 0)::numeric ELSE 0 END
       FROM public.orders o WHERE o.id = p_order_id),
    0), 2);
$function$;

CREATE OR REPLACE FUNCTION public.gorjetas_online_do_prestador(p_user_id uuid, p_ini timestamp with time zone, p_fim timestamp with time zone)
 RETURNS numeric LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $function$
  SELECT COALESCE(SUM(t.liquido_prestador_cents), 0) / 100.0
    FROM public.tips t
    LEFT JOIN public.orders o ON o.id = t.order_id
   WHERE t.provider_user_id = p_user_id
     AND t.status = 'succeeded'
     AND t.method IN ('card', 'mbway')
     AND (t.target <> 'order' OR o.status = 'delivered')
     AND CASE WHEN t.target = 'order' THEN GREATEST(t.paid_at, o.delivered_at) ELSE t.paid_at END >= p_ini
     AND CASE WHEN t.target = 'order' THEN GREATEST(t.paid_at, o.delivered_at) ELSE t.paid_at END <= p_fim;
$function$;

-- compute_driver_settlement TAL COMO ESTÁ EM PRODUÇÃO a 06/12/2026 (antes do B30).
CREATE OR REPLACE FUNCTION public.compute_driver_settlement(p_driver_id uuid, p_week_start timestamp with time zone DEFAULT NULL::timestamp with time zone, p_persist boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_caller UUID := auth.uid();
  v_bounds RECORD;
  v_total_deliveries INT := 0;
  v_total_earnings NUMERIC := 0;
  v_total_cash_received NUMERIC := 0;
  v_total_card_orders NUMERIC := 0;
  v_cash_adjustments_due NUMERIC := 0;
  v_total_reimbursements NUMERIC := 0;
  v_tokens_converted_value NUMERIC := 0;
  v_tvde_rides INT := 0;
  v_tvde_earnings NUMERIC := 0;
  v_tvde_cash NUMERIC := 0;
  v_tvde_online NUMERIC := 0;
  v_tvde_sem_tarifa INT := 0;
  v_cancel_comp NUMERIC := 0;
  v_pago_loja NUMERIC := 0; -- 10/11/2026 pagar-na-loja
  v_net_balance NUMERIC := 0;
  v_direction TEXT;
  v_settlement_id UUID;
BEGIN
  IF v_caller IS NOT NULL AND v_caller <> p_driver_id THEN
    IF NOT EXISTS (SELECT 1 FROM auth.users
                    WHERE id = v_caller
                      AND raw_app_meta_data->>'role' = 'admin') THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
  END IF;

  SELECT * INTO v_bounds FROM public.driver_settlement_week_bounds(
    COALESCE(p_week_start, now())
  );

  SELECT
    COUNT(*),
    COALESCE(SUM(driver_earnings), 0),
    COALESCE(SUM(CASE WHEN payment_method='cash' THEN public.order_cash_in_hand(id) /* 30/11 dinheiro na porta */ ELSE 0 END), 0),
    COALESCE(SUM(CASE WHEN payment_method IN ('card','mbway') THEN COALESCE(final_total, price, 0) ELSE 0 END), 0),
    COALESCE(SUM(CASE WHEN payment_method='cash'
                  THEN public.order_driver_reimbursement(id) ELSE 0 END), 0),
    COALESCE(SUM(CASE WHEN payment_method='cash'
                  THEN GREATEST(public.order_cash_in_hand(id)
                                - COALESCE(driver_earnings, 0)
                                - public.order_driver_reimbursement(id), 0)
                  ELSE 0 END), 0)
  INTO v_total_deliveries, v_total_earnings, v_total_cash_received,
       v_total_card_orders, v_total_reimbursements, v_cash_adjustments_due
  FROM public.orders
  WHERE assigned_driver_id = p_driver_id::text
    AND status = 'delivered'
    AND delivered_at >= v_bounds.week_start
    AND delivered_at <= v_bounds.week_end
    AND NOT COALESCE(is_test_order, false); -- 04/12/2026: pedidos de teste fora do acerto (ordem do Danilo)

  SELECT COALESCE(SUM(public.order_driver_reimbursement(id)), 0)
    INTO v_pago_loja
    FROM public.orders
   WHERE assigned_driver_id = p_driver_id::text
     AND status = 'delivered'
     AND delivered_at >= v_bounds.week_start
     AND delivered_at <= v_bounds.week_end
     AND payment_method = 'cash'
     AND COALESCE(is_partner_store, false)
     AND COALESCE(is_purchase_finalized, false)
     AND takeaway_picked_up_at IS NULL
     AND NOT public.pedido_parceiro_chamou(is_partner_store, order_type, user_id)
     AND NOT COALESCE(is_test_order, false); -- 04/12/2026: pedidos de teste fora do acerto

  SELECT
    COUNT(*),
    COALESCE(SUM(COALESCE(driver_earn_cents, 0)), 0) / 100.0,
    COALESCE(SUM(COALESCE(cash_in_hand_cents, 0)), 0) / 100.0,
    COALESCE(SUM(CASE WHEN payment_method IN ('card','mbway')
                  THEN COALESCE(final_fare_cents, est_fare_cents, 0) ELSE 0 END), 0) / 100.0,
    COUNT(*) FILTER (WHERE cash_in_hand_cents IS NULL)
  INTO v_tvde_rides, v_tvde_earnings, v_tvde_cash, v_tvde_online, v_tvde_sem_tarifa
  FROM public.tvde_rides
  WHERE driver_id = p_driver_id
    AND status = 'finalizada'
    AND created_at >= v_bounds.week_start
    AND created_at <= v_bounds.week_end;

  SELECT COALESCE(SUM(c.driver_cents), 0) / 100.0
    INTO v_cancel_comp
    FROM public.tvde_cancel_compensations c
   WHERE c.driver_id = p_driver_id
     AND c.created_at >= v_bounds.week_start
     AND c.created_at <= v_bounds.week_end;
  v_tvde_earnings := v_tvde_earnings + v_cancel_comp;

  v_total_earnings      := v_total_earnings + v_tvde_earnings
    + public.gorjetas_online_do_prestador(p_driver_id, v_bounds.week_start, v_bounds.week_end);
  v_total_cash_received := v_total_cash_received + v_tvde_cash;
  v_total_card_orders   := v_total_card_orders + v_tvde_online;

  SELECT COALESCE(SUM(amount), 0) INTO v_tokens_converted_value
  FROM public.driver_transactions
  WHERE driver_id = p_driver_id
    AND type = 'token_conversion'
    AND status = 'completed'
    AND created_at >= v_bounds.week_start
    AND created_at <= v_bounds.week_end;

  v_net_balance := ROUND(v_total_earnings - v_total_cash_received
                       + v_total_reimbursements
                       + v_tokens_converted_value, 2);
  v_direction := CASE
    WHEN v_net_balance > 0 THEN 'bora_pays_driver'
    WHEN v_net_balance < 0 THEN 'driver_pays_bora'
    ELSE 'zero'
  END;

  IF p_persist THEN
    INSERT INTO public.driver_weekly_settlements (
      driver_id, week_start_at, week_end_at,
      total_deliveries, total_earnings, total_cash_received,
      total_card_orders, cash_adjustments_due, total_reimbursements,
      tokens_converted_value,
      tvde_rides_count, tvde_earnings, tvde_cash_received,
      net_balance, direction, status, pago_loja_na_recolha
    ) VALUES (
      p_driver_id, v_bounds.week_start, v_bounds.week_end,
      v_total_deliveries, v_total_earnings, v_total_cash_received,
      v_total_card_orders, v_cash_adjustments_due, v_total_reimbursements,
      v_tokens_converted_value,
      v_tvde_rides, v_tvde_earnings, v_tvde_cash,
      v_net_balance, v_direction, 'pending', v_pago_loja
    )
    ON CONFLICT (driver_id, week_start_at) DO UPDATE SET
      total_deliveries       = EXCLUDED.total_deliveries,
      total_earnings         = EXCLUDED.total_earnings,
      total_cash_received    = EXCLUDED.total_cash_received,
      total_card_orders      = EXCLUDED.total_card_orders,
      cash_adjustments_due   = EXCLUDED.cash_adjustments_due,
      total_reimbursements   = EXCLUDED.total_reimbursements,
      tokens_converted_value = EXCLUDED.tokens_converted_value,
      tvde_rides_count       = EXCLUDED.tvde_rides_count,
      tvde_earnings          = EXCLUDED.tvde_earnings,
      tvde_cash_received     = EXCLUDED.tvde_cash_received,
      net_balance            = EXCLUDED.net_balance,
      direction              = EXCLUDED.direction,
      pago_loja_na_recolha   = EXCLUDED.pago_loja_na_recolha
    WHERE public.driver_weekly_settlements.status NOT IN ('paid','received')
    RETURNING id INTO v_settlement_id;
  END IF;

  RETURN jsonb_build_object(
    'driver_id', p_driver_id,
    'week_start', v_bounds.week_start,
    'week_end', v_bounds.week_end,
    'total_deliveries', v_total_deliveries,
    'total_earnings', v_total_earnings,
    'total_cash_received', v_total_cash_received,
    'total_card_orders', v_total_card_orders,
    'cash_adjustments_due', v_cash_adjustments_due,
    'total_reimbursements', v_total_reimbursements,
    'pago_loja_na_recolha', v_pago_loja,
    'tokens_converted_value', v_tokens_converted_value,
    'tvde_rides_count', v_tvde_rides,
    'tvde_earnings', v_tvde_earnings,
    'tvde_cash_received', v_tvde_cash,
    'tvde_sem_dinheiro_em_mao_gravado', v_tvde_sem_tarifa,
    'tvde_cancel_comp', v_cancel_comp,
    'net_balance', v_net_balance,
    'direction', v_direction,
    'settlement_id', v_settlement_id,
    'persisted', p_persist
  );
END;
$function$;

-- B14 · base de brincar para a prova LOCAL (Postgres 16 do contentor).
-- Copia só o que a PROPOSTA usa de produção (lido por SELECT a 05/12/2026):
--   * colunas de orders, users, drivers, driver_locations, platform_settings,
--     admin_notifications, client_wallets e wallet_transactions (com as
--     restrições e os gatilhos da carteira);
--   * CÓPIAS FIÉIS (pg_get_functiondef) das funções oficiais que a PROPOSTA
--     chama ou substitui: wallet_credit_generic (a de 5 parâmetros, como está
--     em produção), _wallet_tx_before_insert, _wallet_tx_append_only,
--     _wallet_tx_sync_balance, wallet_recompute_balance,
--     wallet_kinds_fora_do_saldo, _notify_on_cashback, get_setting, _agent_km,
--     _agent_eta_min, _estafeta_atribuido, is_demo_email e is_demo_user.
--   * is_admin e log_admin_action vão simplificadas (a de produção tem os
--     emails do dono e a tabela de auditoria completa; aqui só importa quem é
--     admin e que a chamada de texto existe).
-- NÃO é para aplicar em lado nenhum além da base descartável da prova.

do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin bypassrls; end if;
end $$;

create schema auth;
grant usage on schema public, auth to anon, authenticated, service_role;

create table auth.users (id uuid primary key, email text, raw_app_meta_data jsonb default '{}'::jsonb);

create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
$$;
create function auth.role() returns text language sql stable as $$
  select coalesce(nullif(current_setting('request.jwt.claim.role', true), ''), 'anon')
$$;
create function auth.jwt() returns jsonb language sql stable as $$ select '{}'::jsonb $$;

create function public.is_admin() returns boolean
language plpgsql stable security definer set search_path to 'public' as $$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null then return false; end if;
  return exists (select 1 from auth.users
                  where id = v_uid and coalesce(raw_app_meta_data->>'role','') = 'admin');
end $$;

create table public.admin_audit_log (
  id bigserial primary key, admin_id uuid, action text, entity_type text,
  entity_id_text text, details jsonb, created_at timestamptz default now());
create function public.log_admin_action(p_action_type text, p_entity_type text, p_entity_id text, p_details jsonb default null)
returns void language plpgsql security definer set search_path to 'public' as $$
begin
  insert into public.admin_audit_log (admin_id, action, entity_type, entity_id_text, details)
  values (auth.uid(), p_action_type, p_entity_type, p_entity_id, coalesce(p_details, '{}'::jsonb));
end $$;
-- a outra assinatura que existe em produção (uuid): a PROPOSTA tem de escolher a de texto.
create function public.log_admin_action(p_action text, p_entity_type text default null, p_entity_id uuid default null, p_details jsonb default '{}'::jsonb)
returns uuid language plpgsql security definer set search_path to 'public' as $$
begin
  raise exception 'assinatura errada: a PROPOSTA devia chamar a de texto';
end $$;

create table public.admin_notifications (
  id uuid primary key default gen_random_uuid(), created_at timestamptz not null default now(),
  event_type text not null,
  severity text not null check (severity = any (array['low', 'medium', 'high', 'critical'])),
  entity_type text, entity_id text, summary text not null, payload jsonb default '{}'::jsonb,
  deep_link text, read_at timestamptz, archived_at timestamptz);
alter table public.admin_notifications enable row level security;
create policy admin_notif_select_admin on public.admin_notifications for select to public using (public.is_admin());
grant select, update on public.admin_notifications to authenticated;

create table public.platform_settings (
  key text primary key, value jsonb not null, description text, category text,
  updated_at timestamptz not null default now(), updated_by uuid, is_secret boolean not null default false);
grant select on public.platform_settings to authenticated;

-- get_setting: cópia fiel de produção.
CREATE OR REPLACE FUNCTION public.get_setting(p_key text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_row    record;
  v_claims text;
  v_role   text;
  v_admin  boolean := false;
begin
  select value, is_secret into v_row from public.platform_settings where key = p_key;
  if not found then return null; end if;
  if not v_row.is_secret then return v_row.value; end if;

  -- Chave sensível: só passa a quem tem autoridade.
  v_claims := nullif(current_setting('request.jwt.claims', true), '');
  if v_claims is not null then
    begin
      v_role := v_claims::jsonb ->> 'role';
    exception when others then
      v_role := null;
    end;
    if v_role = 'service_role' then
      return v_row.value;
    end if;
    begin
      v_admin := public.is_admin();
    exception when others then
      v_admin := false;
    end;
    if v_admin then return v_row.value; end if;
    return null;
  end if;

  -- Sem claims: só o próprio servidor (o current_user aqui dentro é sempre o dono da função).
  if session_user in ('postgres', 'supabase_admin') then
    return v_row.value;
  end if;
  return null;
end $function$;

-- is_demo_email / is_demo_user: cópias fiéis de produção (pg_get_functiondef, 05/12/2026).
-- São a forma oficial de saber se uma conta é de demonstração (o extrato do dono usa-as).
CREATE OR REPLACE FUNCTION public.is_demo_email(p_email text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT CASE
    WHEN p_email IS NULL OR p_email = '' THEN false
    ELSE COALESCE((
      SELECT bool_or(lower(p_email) LIKE pat)
      FROM jsonb_array_elements_text(
        COALESCE(
          (SELECT value FROM public.platform_settings WHERE key = 'admin_demo_email_patterns'),
          '["demo%@bora.app","teste%@bora.app","prova.%@bora.app","%@boraapp.test","%@test.com","e2e_%","test_%"]'::jsonb
        )
      ) AS pat
    ), false)
  END
$function$;

CREATE OR REPLACE FUNCTION public.is_demo_user(p_user_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT CASE
    WHEN p_user_id IS NULL THEN false
    WHEN p_user_id IN ('dede0000-0000-4000-8000-000000000001',
                       'dede0000-0000-4000-8000-000000000003',
                       'dcdc0000-0000-4000-8000-000000000001') THEN true
    ELSE COALESCE((SELECT public.is_demo_email(u.email) FROM auth.users u WHERE u.id = p_user_id), false)
  END
$function$;

create table public.users (id uuid primary key, name text, email text, phone text);

create table public.drivers (id uuid primary key default gen_random_uuid(), user_id uuid);
create table public.driver_locations (
  driver_id uuid, latitude double precision, longitude double precision, last_updated timestamptz);

-- orders: só as colunas que a PROPOSTA e as funções copiadas leem (nomes e tipos de produção).
create table public.orders (
  id text primary key,
  created_at timestamptz default now(),
  user_id uuid,
  status text,
  service_type text,
  vendor_name text,
  customer_name text,
  client_phone text,
  dropoff_address text,
  price numeric,
  assigned_driver_id text,
  scheduled_for timestamptz,
  delivered_at timestamptz,
  cancelled_at timestamptz,
  status_updated_at timestamptz,
  distance_km numeric,
  pickup_lat numeric, pickup_lng numeric, dropoff_lat numeric, dropoff_lng numeric,
  driver_lat double precision, driver_lng double precision,
  prep_time_minutes integer,
  ready_at_promised timestamptz);

-- Cópias fiéis de produção.
CREATE OR REPLACE FUNCTION public._agent_km(a_lat double precision, a_lng double precision, b_lat double precision, b_lng double precision)
 RETURNS double precision
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public'
AS $function$
  SELECT CASE WHEN a_lat IS NULL OR a_lng IS NULL OR b_lat IS NULL OR b_lng IS NULL THEN NULL
    ELSE 6371 * 2 * asin(sqrt(power(sin(radians(b_lat - a_lat) / 2), 2)
         + cos(radians(a_lat)) * cos(radians(b_lat)) * power(sin(radians(b_lng - a_lng) / 2), 2))) END
$function$;

CREATE OR REPLACE FUNCTION public._agent_eta_min(p_order_id text)
 RETURNS integer
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  o       record;
  v_kmh   numeric := 28;
  v_km    double precision;
  v_dlat  double precision;
  v_dlng  double precision;
  v_min   double precision;
  v_esp   double precision;
BEGIN
  SELECT status, distance_km, pickup_lat, pickup_lng, dropoff_lat, dropoff_lng, driver_lat, driver_lng,
         prep_time_minutes, ready_at_promised, assigned_driver_id
    INTO o FROM public.orders WHERE id = p_order_id;
  IF NOT FOUND THEN RETURN NULL; END IF;
  BEGIN
    v_kmh := COALESCE(NULLIF((public.get_setting('eta_avg_speed_kmh') #>> '{}'), '')::numeric, 28);
  EXCEPTION WHEN OTHERS THEN v_kmh := 28; END;
  IF v_kmh <= 0 THEN v_kmh := 28; END IF;
  v_dlat := o.driver_lat; v_dlng := o.driver_lng;
  IF v_dlat IS NULL AND o.assigned_driver_id IS NOT NULL THEN
    SELECT l.latitude, l.longitude INTO v_dlat, v_dlng
      FROM public.driver_locations l
      JOIN public.drivers d ON d.id = l.driver_id
     WHERE d.user_id::text = o.assigned_driver_id OR d.id::text = o.assigned_driver_id
     ORDER BY l.last_updated DESC NULLS LAST LIMIT 1;
  END IF;

  IF o.status IN ('created', 'preparing', 'callingDriver') THEN
    v_km := COALESCE(NULLIF(o.distance_km, 0)::double precision,
                     public._agent_km(o.pickup_lat, o.pickup_lng, o.dropoff_lat, o.dropoff_lng));
    IF v_km IS NULL THEN RETURN NULL; END IF;
    IF o.ready_at_promised IS NOT NULL THEN
      v_esp := GREATEST(0, EXTRACT(EPOCH FROM (o.ready_at_promised - now())) / 60.0);
      v_min := (v_km / v_kmh) * 60 + v_esp;
    ELSE
      v_min := (v_km / v_kmh) * 60 + COALESCE(o.prep_time_minutes, 8);
    END IF;
  ELSIF o.status = 'driverAccepted' THEN
    IF v_dlat IS NULL OR public._agent_km(v_dlat, v_dlng, o.pickup_lat, o.pickup_lng) > 60 THEN
      v_km := COALESCE(NULLIF(o.distance_km, 0)::double precision,
                       public._agent_km(o.pickup_lat, o.pickup_lng, o.dropoff_lat, o.dropoff_lng));
      IF v_km IS NULL THEN RETURN NULL; END IF;
      v_min := (v_km / v_kmh) * 60 + 2;
    ELSE
      v_min := ((public._agent_km(v_dlat, v_dlng, o.pickup_lat, o.pickup_lng)
                 + COALESCE(public._agent_km(o.pickup_lat, o.pickup_lng, o.dropoff_lat, o.dropoff_lng), 0)) / v_kmh) * 60 + 2;
    END IF;
  ELSIF o.status IN ('pickedUp', 'onTheWay') THEN
    IF v_dlat IS NULL THEN RETURN NULL; END IF;
    v_km := public._agent_km(v_dlat, v_dlng, o.dropoff_lat, o.dropoff_lng);
    IF v_km IS NULL OR v_km > 60 THEN RETURN NULL; END IF;
    v_min := (v_km / v_kmh) * 60;
  ELSE
    RETURN NULL;
  END IF;
  IF v_min IS NULL THEN RETURN NULL; END IF;
  IF v_min <= 5 THEN RETURN 5; END IF;
  RETURN (ceil(v_min / 5) * 5)::int;
END $function$;

CREATE OR REPLACE FUNCTION public._estafeta_atribuido(p_assigned text, p_uid uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT p_uid IS NOT NULL AND p_assigned IS NOT NULL AND (
    p_assigned = p_uid::text
    OR EXISTS (SELECT 1 FROM public.drivers d
                WHERE d.user_id = p_uid AND d.id::text = p_assigned));
$function$;

-- ── A CARTEIRA, como em produção ─────────────────────────────────────────────
create table public.client_wallets (
  user_id uuid primary key references auth.users (id) on delete cascade,
  free_balance_cents integer not null default 0 check (free_balance_cents >= '-4000'::integer),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now());
alter table public.client_wallets enable row level security;
create policy wallet_select_self on public.client_wallets for select to authenticated using (user_id = auth.uid());
create policy wallet_select_admin on public.client_wallets for select to authenticated using (public.is_admin());
grant select on public.client_wallets to authenticated;

create table public.wallet_transactions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  amount_cents integer not null,
  kind text not null,
  reason text not null,
  related_order_id text,
  related_admin_id uuid,
  created_at timestamptz not null default now(),
  balance_after_cents integer,
  idempotency_key text,
  constraint wallet_transactions_idempotency_key_unique unique (idempotency_key),
  constraint wallet_transactions_kind_check check (kind = any (array['refund_credit_free'::text, 'refund_credit_tokens'::text, 'order_payment'::text, 'admin_grant'::text, 'admin_revoke'::text, 'cashback'::text, 'referral'::text, 'debit'::text, 'settlement'::text, 'adjustment'::text, 'forgive'::text, 'cancel_fee_debit'::text, 'reimbursement_storeshopping'::text])));
alter table public.wallet_transactions enable row level security;
create policy wallet_tx_select_self on public.wallet_transactions for select to authenticated using (user_id = auth.uid());
create policy wallet_tx_select_admin on public.wallet_transactions for select to authenticated using (public.is_admin());
grant select on public.wallet_transactions to authenticated;

CREATE OR REPLACE FUNCTION public.wallet_kinds_fora_do_saldo()
 RETURNS text[]
 LANGUAGE sql
 IMMUTABLE PARALLEL SAFE
 SET search_path TO 'public', 'pg_temp'
AS $function$ SELECT ARRAY['refund_credit_tokens']::text[] $function$;

CREATE OR REPLACE FUNCTION public.wallet_recompute_balance(p_user_id uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_sum integer;
BEGIN
  IF p_user_id IS NULL THEN RETURN NULL; END IF;
  SELECT COALESCE(SUM(amount_cents), 0)::int INTO v_sum
    FROM public.wallet_transactions
   WHERE user_id = p_user_id
     AND kind <> ALL (public.wallet_kinds_fora_do_saldo());
  INSERT INTO public.client_wallets (user_id, free_balance_cents, updated_at)
  VALUES (p_user_id, v_sum, now())
  ON CONFLICT (user_id) DO UPDATE
    SET free_balance_cents = EXCLUDED.free_balance_cents,
        updated_at         = now()
    WHERE public.client_wallets.free_balance_cents IS DISTINCT FROM EXCLUDED.free_balance_cents;
  RETURN v_sum;
END;
$function$;

CREATE OR REPLACE FUNCTION public._wallet_tx_append_only()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF COALESCE(current_setting('bora.wallet_tx_manutencao', true), '') = 'on' THEN
    RETURN COALESCE(NEW, OLD);
  END IF;
  RAISE EXCEPTION 'wallet_transactions é só de acrescentar: corrige-se com uma linha nova de estorno, com o motivo escrito'
    USING ERRCODE = '55000';
END;
$function$;

CREATE OR REPLACE FUNCTION public._wallet_tx_before_insert()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_prev integer;
BEGIN
  INSERT INTO public.client_wallets (user_id, free_balance_cents, updated_at)
  VALUES (NEW.user_id, 0, now())
  ON CONFLICT (user_id) DO NOTHING;
  PERFORM 1 FROM public.client_wallets WHERE user_id = NEW.user_id FOR UPDATE;

  SELECT COALESCE(SUM(amount_cents), 0)::int INTO v_prev
    FROM public.wallet_transactions
   WHERE user_id = NEW.user_id
     AND kind <> ALL (public.wallet_kinds_fora_do_saldo());

  NEW.balance_after_cents := v_prev
    + CASE WHEN NEW.kind = ANY (public.wallet_kinds_fora_do_saldo()) THEN 0 ELSE NEW.amount_cents END;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public._wallet_tx_sync_balance()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  PERFORM public.wallet_recompute_balance(NEW.user_id);
  RETURN NULL;
END;
$function$;

-- _push_in_app_notification: em produção escreve o aviso na app; aqui só existe
-- para o gatilho do cashback compilar (o cartão-presente não é 'cashback').
create table public.avisos_de_prova (user_id uuid, kind text, title text, body text, related_id text);
create function public._push_in_app_notification(p_user_id uuid, p_kind text, p_title text, p_body text, p_related_id text)
returns void language plpgsql security definer set search_path to 'public' as $$
begin
  insert into public.avisos_de_prova values (p_user_id, p_kind, p_title, p_body, p_related_id);
end $$;

CREATE OR REPLACE FUNCTION public._notify_on_cashback()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NEW.kind = 'cashback' AND NEW.amount_cents > 0 THEN
    PERFORM _push_in_app_notification(
      NEW.user_id, 'cashback',
      'Cashback creditado',
      'Recebeste €' || TO_CHAR(NEW.amount_cents / 100.0, 'FM999990.00') || ' no Saldo Bora.',
      NEW.related_order_id
    );
  END IF;
  RETURN NEW;
END;
$function$;

create trigger trg_notify_on_cashback after insert on public.wallet_transactions
  for each row execute function public._notify_on_cashback();
create trigger trg_wallet_tx_aa_before_insert before insert on public.wallet_transactions
  for each row execute function public._wallet_tx_before_insert();
create trigger trg_wallet_tx_append_only before delete or update on public.wallet_transactions
  for each row execute function public._wallet_tx_append_only();
create constraint trigger trg_wallet_tx_zz_sync_balance after insert on public.wallet_transactions
  deferrable initially deferred for each row execute function public._wallet_tx_sync_balance();

-- wallet_credit_generic: cópia fiel da que está em produção HOJE (5 parâmetros).
CREATE OR REPLACE FUNCTION public.wallet_credit_generic(p_user_id uuid, p_amount_cents integer, p_kind text, p_reason text, p_related_order_id text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF p_amount_cents <= 0 THEN RAISE EXCEPTION 'amount_must_be_positive'; END IF;
  IF p_kind NOT IN ('cashback','referral','admin_grant') THEN
    RAISE EXCEPTION 'invalid_kind: %', p_kind;
  END IF;
  INSERT INTO public.client_wallets (user_id, free_balance_cents, updated_at)
  VALUES (p_user_id, p_amount_cents, now())
  ON CONFLICT (user_id) DO UPDATE
    SET free_balance_cents = public.client_wallets.free_balance_cents + EXCLUDED.free_balance_cents,
        updated_at = now();
  INSERT INTO public.wallet_transactions (user_id, amount_cents, kind, reason, related_order_id)
  VALUES (p_user_id, p_amount_cents, p_kind, p_reason, p_related_order_id);
  RETURN jsonb_build_object('success', true, 'credited_cents', p_amount_cents);
END;
$function$;
revoke all on function public.wallet_credit_generic(uuid, integer, text, text, text) from public, anon, authenticated;
grant execute on function public.wallet_credit_generic(uuid, integer, text, text, text) to service_role;

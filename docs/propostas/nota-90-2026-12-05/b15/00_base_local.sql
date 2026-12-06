-- B15 · base de brincar para a prova LOCAL (Postgres 16 do contentor).
-- Copia, à mão, só o que a PROPOSTA usa de produção (lido por SELECT a 05/12/2026):
-- colunas de orders / order_status_events / restaurants / drivers / complaints / bora_tokens /
-- in_app_notifications / admin_notifications / platform_settings, o índice único dos tokens,
-- e CÓPIAS FIÉIS (pg_get_functiondef) das funções oficiais que a PROPOSTA chama:
-- add_tokens, _pedido_avisar_cliente, _push_in_app_notification, is_admin, is_demo_email,
-- is_demo_user, is_demo_driver, is_demo_restaurant, _loja_nao_comida.
-- NÃO é para aplicar em lado nenhum além da base descartável da prova.

do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin bypassrls; end if;
  -- Em produção a app liga-se como "authenticator" (session_user) e só depois troca de papel.
  if not exists (select 1 from pg_roles where rolname = 'authenticator') then create role authenticator noinherit nologin; end if;
end $$;
grant anon, authenticated, service_role to authenticator;

-- Como no Supabase: tudo o que nasce em public fica aberto a anon/authenticated/service_role,
-- e é cada migração que tem de fechar o que não é para eles (assim a prova apanha um revoke esquecido).
alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
alter default privileges in schema public grant all on sequences to anon, authenticated, service_role;
alter default privileges in schema public grant execute on functions to anon, authenticated, service_role;

create schema auth;
create schema vault;
grant usage on schema public, auth to anon, authenticated, service_role;

create table auth.users (id uuid primary key, email text, raw_app_meta_data jsonb default '{}'::jsonb);
create table vault.decrypted_secrets (name text, decrypted_secret text);

create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
$$;
create function auth.role() returns text language sql stable as $$
  select coalesce(nullif(current_setting('request.jwt.claim.role', true), ''), 'anon')
$$;
create function auth.jwt() returns jsonb language sql stable as $$ select '{}'::jsonb $$;

-- cópia de produção (sem a lista de emails do dono, que não vem para um ficheiro do repo)
CREATE OR REPLACE FUNCTION public.is_admin()
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_uid UUID := auth.uid();
BEGIN
  IF v_uid IS NULL THEN RETURN false; END IF;
  RETURN EXISTS (
    SELECT 1 FROM auth.users
    WHERE id = v_uid
      AND (
        COALESCE(raw_app_meta_data->>'role','') = 'admin'
      )
  );
END;
$function$;

create table public.platform_settings (
  key text primary key, value jsonb not null, description text, category text,
  updated_at timestamptz default now(), updated_by uuid, is_secret boolean not null default false);
insert into public.platform_settings (key, value, description, category) values
  ('eta_avg_speed_kmh', '28'::jsonb, 'velocidade', 'eta'),
  ('partner_busy_mode_enabled', 'true'::jsonb, 'modo ocupado', 'partners');

-- restaurants: só as colunas usadas. Tem DUAS colunas de dono em produção (user_ e user_id).
create table public.restaurants (
  id text primary key, name text, user_ uuid, user_id uuid, email text, category text,
  lat double precision, lng double precision, is_partner boolean, is_active_admin boolean,
  busy_extra_minutes integer, busy_until timestamptz);

create table public.drivers (
  id uuid primary key default gen_random_uuid(), user_id uuid, email text, is_online boolean,
  is_banned boolean, deleted_at timestamptz);

-- orders: as colunas que a PROPOSTA lê, com os tipos de produção (id TEXT, coordenadas numeric,
-- assigned_driver_id TEXT, status / service_type / order_type TEXT).
create table public.orders (
  id text primary key default gen_random_uuid()::text,
  created_at timestamptz not null default now(),
  user_id uuid,
  status text,
  service_type text,
  order_type text,
  restaurant_id text,
  is_partner_store boolean default false,
  is_test_order boolean not null default false,
  assigned_driver_id text,
  scheduled_for timestamptz,
  accepted_at timestamptz,
  delivered_at timestamptz,
  ready_at_promised timestamptz,
  prep_time_minutes integer,
  pickup_lat numeric, pickup_lng numeric, dropoff_lat numeric, dropoff_lng numeric,
  distance_km numeric default 0,
  -- 06/12/2026 (revisão de dinheiro): o relógio da promessa olha para o pagamento.
  -- Em produção: payment_method cash | mbway | card; payment_status pending → paid (stripe-webhook).
  payment_method text, payment_status text);

create table public.order_status_events (
  id bigserial primary key, order_id text, from_status text, to_status text, actor_uid uuid,
  source text, occurred_at timestamptz not null default now(), metadata jsonb);

create table public.complaints (
  id uuid primary key default gen_random_uuid(), reporter_id uuid, reporter_role text, category text,
  subject text, body text, related_order_id text, status text, created_at timestamptz default now());

-- bora_tokens como em produção: check do valor e do papel, e o índice único (pedido, papel).
create table public.bora_tokens (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null,
  role text not null check (role = any (array['client'::text, 'driver'::text, 'cleaner'::text])),
  amount integer not null check (amount > 0),
  created_at timestamptz not null default now(),
  expires_at timestamptz,
  source_order_id text,
  is_used boolean default false,
  used_at timestamptz);
create unique index idx_bora_tokens_order_role on public.bora_tokens using btree (source_order_id, role)
  where (source_order_id is not null);
alter table public.bora_tokens enable row level security;
create policy tokens_select_own on public.bora_tokens for select using (user_id = auth.uid());

create table public.in_app_notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references auth.users(id) on delete cascade,
  kind text, title text, body text, related_id text, read_at timestamptz, created_at timestamptz default now());

create table public.admin_notifications (
  id uuid primary key default gen_random_uuid(), created_at timestamptz not null default now(),
  event_type text not null,
  severity text not null check (severity = any (array['low', 'medium', 'high', 'critical'])),
  entity_type text, entity_id text, summary text not null, payload jsonb default '{}'::jsonb,
  deep_link text, read_at timestamptz, archived_at timestamptz);

-- ── cópias fiéis de produção (pg_get_functiondef, 05/12/2026) ─────────────────
CREATE OR REPLACE FUNCTION public.add_tokens(p_user_id uuid, p_role text, p_amount integer, p_order_id text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_id UUID;
BEGIN
  INSERT INTO bora_tokens (
    user_id,
    role,
    amount,
    expires_at,
    source_order_id
  )
  VALUES (
    p_user_id,
    p_role,
    p_amount,
    now() + INTERVAL '60 days',
    p_order_id
  )
  ON CONFLICT (source_order_id, role)
    WHERE source_order_id IS NOT NULL
    DO NOTHING
  RETURNING id INTO v_id;

  RETURN v_id;   -- NULL when DO NOTHING fired (already awarded)
END;
$function$;
revoke all on function public.add_tokens(uuid, text, integer, text) from public, anon, authenticated;
grant execute on function public.add_tokens(uuid, text, integer, text) to service_role;

CREATE OR REPLACE FUNCTION public._push_in_app_notification(p_user_id uuid, p_kind text, p_title text, p_body text DEFAULT NULL::text, p_related_id text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_id uuid;
BEGIN
  -- Guard: user órfão (apagado de auth.users) → no-op silencioso.
  -- A FK real é para auth.users (ON DELETE CASCADE), não public.users.
  IF p_user_id IS NULL
     OR NOT EXISTS (SELECT 1 FROM auth.users au WHERE au.id = p_user_id) THEN
    RETURN NULL;
  END IF;

  INSERT INTO in_app_notifications (user_id, kind, title, body, related_id)
    VALUES (p_user_id, p_kind, p_title, p_body, p_related_id)
    RETURNING id INTO v_id;
  RETURN v_id;
EXCEPTION WHEN OTHERS THEN
  -- Safety net (race com delete-account entre o guard e o INSERT, etc.):
  -- uma notificação falhada nunca pode abortar a transação que a originou.
  RAISE NOTICE '[_push_in_app_notification] skipped for user %: %', p_user_id, SQLERRM;
  RETURN NULL;
END;
$function$;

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

CREATE OR REPLACE FUNCTION public.is_demo_driver(p_driver_id text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT CASE
    WHEN p_driver_id IS NULL OR p_driver_id = '' THEN false
    WHEN p_driver_id IN ('dede0000-0000-4000-8000-000000000001',
                         'dede0000-0000-4000-8000-000000000002') THEN true
    WHEN p_driver_id !~ '^[0-9a-f]{8}-' THEN false
    ELSE COALESCE((
      SELECT bool_or(public.is_demo_email(d.email) OR public.is_demo_user(d.user_id))
      FROM public.drivers d
      WHERE d.id = p_driver_id::uuid OR d.user_id = p_driver_id::uuid
    ), false)
  END
$function$;

CREATE OR REPLACE FUNCTION public.is_demo_restaurant(p_restaurant_id text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT CASE
    WHEN p_restaurant_id IS NULL OR p_restaurant_id = '' THEN false
    WHEN p_restaurant_id = 'demo-parceiro-loja' THEN true
    ELSE COALESCE((
      SELECT public.is_demo_email(r.email) OR public.is_demo_user(COALESCE(r.user_id, r.user_))
      FROM public.restaurants r WHERE r.id = p_restaurant_id
    ), false)
  END
$function$;

CREATE OR REPLACE FUNCTION public._loja_nao_comida(p_restaurant_id text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select coalesce(
    (select r.category in ('store', 'festas', 'pharmacy', 'supermarket', 'beauty')
       from public.restaurants r
      where r.id = p_restaurant_id),
    false);
$function$;

-- em produção devolve a chave de serviço; aqui devolve vazio (não há Edge local para chamar)
create function public._service_role_key() returns text language sql stable as $$ select ''::text $$;

CREATE OR REPLACE FUNCTION public._pedido_avisar_cliente(p_order_id text, p_tipo text, p_titulo text, p_corpo text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'net'
AS $function$
declare
  v_user uuid;
  v_url  text;
  v_key  text;
begin
  select user_id into v_user from public.orders where id = p_order_id;
  if v_user is null then return; end if;
  begin
    if public.is_demo_user(v_user) then return; end if;
  exception when others then null;
  end;
  begin
    perform public._push_in_app_notification(v_user, p_tipo, p_titulo, p_corpo, p_order_id);
  exception when others then
    raise notice '_pedido_avisar_cliente sininho: %', sqlerrm;
  end;
  begin
    v_key := nullif(public._service_role_key(), '');
    v_url := (select decrypted_secret from vault.decrypted_secrets where name = 'project_url' limit 1);
    if v_url is not null and v_key is not null then
      perform net.http_post(
        url     := v_url || '/functions/v1/notify-client',
        headers := jsonb_build_object('Authorization', 'Bearer ' || v_key,
                                      'Content-Type', 'application/json'),
        body    := jsonb_build_object('clientId', v_user, 'orderId', p_order_id,
                                      'type', p_tipo, 'title', p_titulo, 'body', p_corpo));
    end if;
  exception when others then
    raise notice '_pedido_avisar_cliente notify-client: %', sqlerrm;
  end;
end;
$function$;


-- ── 06/12/2026 · fecho do contabilista (CÓPIA REDUZIDA) ─────────────────────────
-- Em produção fecho_contabilista_extras tem ~10 kB e lê 10 tabelas do fecho. Aqui fica SÓ a
-- parte dos "tokens oferecidos", com o CASE copiado letra a letra de pg_get_functiondef
-- (06/12/2026), incluindo a indentação: é sobre esse texto que a PROPOSTA acrescenta a linha
-- da garantia. Os limites do mês ficam à mão (em produção vêm de _fecho_limites).
CREATE OR REPLACE FUNCTION public.fecho_contabilista_extras(p_year integer, p_month integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_ini timestamptz; v_fim timestamptz; v_eur_token numeric;
  v_tok jsonb;
begin
  v_ini := make_timestamptz(p_year, p_month, 1, 0, 0, 0, 'Europe/Lisbon');
  v_fim := v_ini + interval '1 month';
  v_eur_token := 0.005;

  -- Tokens oferecidos aos clientes no mês (só leitura de bora_tokens; nada se altera).
  with t as (
    select bt.amount,
           case when bt.source_order_id like 'promo-%' then 'codigos_promocionais'
                when bt.source_order_id like 'checkin-%' then 'checkin_diario'
                when bt.source_order_id like 'cleaning:%' then 'limpezas'
                when bt.source_order_id like 'devolucao%' then 'devolucoes'
                when bt.source_order_id is not null
                     and exists (select 1 from public.orders o where o.id = bt.source_order_id) then 'pedidos'
                else 'outros' end as origem
      from public.bora_tokens bt
     where bt.role = 'client' and bt.amount > 0
       and bt.created_at >= v_ini and bt.created_at < v_fim)
  select jsonb_build_object(
           'registos', count(*), 'tokens', coalesce(sum(amount), 0),
           'valor', round(coalesce(sum(amount), 0) * v_eur_token, 2), 'valor_por_token', v_eur_token,
           'por_origem', coalesce((select jsonb_agg(jsonb_build_object('origem', g.origem, 'registos', g.n, 'tokens', g.tk,
                                                                       'valor', round(g.tk * v_eur_token, 2)) order by g.tk desc)
                                     from (select origem, count(*) n, sum(amount) tk from t group by origem) g), '[]'::jsonb))
    into v_tok from t;
  return jsonb_build_object('tokens_oferecidos', v_tok);
end $function$;
revoke all on function public.fecho_contabilista_extras(integer, integer) from public, anon;

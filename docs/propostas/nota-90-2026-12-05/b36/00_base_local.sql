-- B36 · Moeda da Guarda · base de brincar para a prova LOCAL (Postgres 16 do contentor).
-- Copia, à mão, só o que as PROPOSTA do B36 usam de produção (lido por SELECT a 06/12/2026):
--   colunas de restaurants / restaurant_members / bora_tokens / platform_settings /
--   partner_weekly_settlements / admin_audit_log, o índice único dos tokens
--   (idx_bora_tokens_order_role) e CÓPIAS FIÉIS (pg_get_functiondef) de:
--   add_tokens, consume_tokens, get_user_tokens, admin_revoke_token_grant, _admin_op_guard,
--   equipa_e_dono, equipa_pode, _equipa_ligada, driver_settlement_week_bounds,
--   _destaque_total_semana, _destaque_ligar_acerto.
-- O compute_partner_weekly_settlement de produção entra a seguir (01_compute_producao.sql),
-- byte a byte, e a prova confere o md5 do corpo (c75aae3e25447d8577574cc9a964745f).
-- NÃO é para aplicar em lado nenhum além da base descartável da prova.

do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin bypassrls; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticator') then create role authenticator noinherit nologin; end if;
end $$;
grant anon, authenticated, service_role to authenticator;

-- Como no Supabase: tudo o que nasce em public fica aberto a anon/authenticated/service_role;
-- é a PROPOSTA que tem de fechar o que não é para eles (a prova apanha um revoke esquecido).
alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
alter default privileges in schema public grant all on sequences to anon, authenticated, service_role;
alter default privileges in schema public grant execute on functions to anon, authenticated, service_role;

create schema if not exists auth;
grant usage on schema public, auth to anon, authenticated, service_role;

create table auth.users (id uuid primary key, email text, raw_app_meta_data jsonb default '{}'::jsonb);

-- cópia de produção (lê claim.sub ou o sub de request.jwt.claims)
CREATE OR REPLACE FUNCTION auth.uid()
 RETURNS uuid
 LANGUAGE sql
 STABLE
AS $function$
  select 
  coalesce(
    nullif(current_setting('request.jwt.claim.sub', true), ''),
    (nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub')
  )::uuid
$function$;
create function auth.jwt() returns jsonb language sql stable as $$
  select coalesce(nullif(current_setting('request.jwt.claims', true), '')::jsonb, '{}'::jsonb)
$$;
grant execute on all functions in schema auth to anon, authenticated, service_role;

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

create function public._is_admin(p_uid uuid) returns boolean language sql stable security definer
set search_path to 'public' as $$
  select exists (select 1 from auth.users where id = p_uid and coalesce(raw_app_meta_data->>'role','') = 'admin')
$$;

create table public.admin_audit_log (
  id uuid primary key default gen_random_uuid(), admin_id uuid, admin_email text, action text,
  entity_type text, entity_id uuid, details jsonb default '{}'::jsonb, ip_address text,
  created_at timestamptz default now(), entity_id_text text);

-- cópia de produção
CREATE OR REPLACE FUNCTION public._admin_op_guard()
 RETURNS TABLE(admin_id uuid, admin_email text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_uid uuid; v_email text; v_app_role text;
begin
  v_uid := auth.uid();
  if v_uid is null then
    raise exception 'admin_required: not authenticated' using errcode = '42501';
  end if;
  v_email := coalesce(
    auth.jwt() ->> 'email',
    auth.jwt() -> 'user_metadata' ->> 'email'
  );
  v_app_role := auth.jwt() -> 'app_metadata' ->> 'role';
  -- 15/11/2026: o mesmo porteiro das regras de acesso (is_admin) também passa aqui.
  if v_app_role is distinct from 'admin' and not public.is_admin() then
    raise exception 'admin_required: app_metadata.role=% (need admin)',
      coalesce(v_app_role, 'NULL') using errcode = '42501';
  end if;
  return query select v_uid, v_email;
end;
$function$;

create table public.platform_settings (
  key text primary key, value jsonb not null, description text, category text,
  updated_at timestamptz default now(), updated_by uuid, is_secret boolean not null default false);
-- valores de produção a 06/12/2026 (SELECT key, value FROM platform_settings WHERE key ILIKE '%token%')
insert into public.platform_settings (key, value, description, category) values
  ('token_value_cents_x100', '50'::jsonb, 'valor do token x100 (50 = 0,5 cêntimo = 0,005 €)', 'tokens'),
  ('client_token_award_pct', '3'::jsonb, 'tokens por euro', 'tokens'),
  ('token_balance_max_use_pct', '50'::jsonb, 'máximo do valor dos tokens que se usa', 'tokens'),
  ('feature_equipa_lojas', 'true'::jsonb, 'equipa das lojas', 'partners'),
  ('destaque_cobrar_no_acerto', 'false'::jsonb, 'B18', 'partners');


-- admin_update_setting e log_admin_action(text, ...): cópias de produção (06/12/2026), para o
-- bloco PROVA_EM_ROLLBACK ligar o interruptor pelo caminho oficial. _audit_chamada_direta_nao_admin
-- é um stub (false = deixa auditar).
create function public._audit_chamada_direta_nao_admin() returns boolean language sql stable as $$ select false $$;
CREATE OR REPLACE FUNCTION public.log_admin_action(p_action_type text, p_entity_type text, p_entity_id text, p_details jsonb DEFAULT NULL::jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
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

CREATE OR REPLACE FUNCTION public.admin_update_setting(p_key text, p_value jsonb)
 RETURNS platform_settings
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_admin RECORD;
  v_old   JSONB;
  v_new   public.platform_settings;
BEGIN
  SELECT admin_id, admin_email INTO v_admin FROM public._admin_op_guard();
  IF p_key IS NULL OR length(trim(p_key)) = 0 THEN
    RAISE EXCEPTION 'key_required' USING ERRCODE='23502';
  END IF;
  IF p_value IS NULL THEN
    RAISE EXCEPTION 'value_required' USING ERRCODE='23502';
  END IF;
  SELECT value INTO v_old FROM public.platform_settings WHERE key = p_key;
  IF v_old IS NULL THEN
    RAISE EXCEPTION 'unknown_setting: %', p_key USING ERRCODE='23503';
  END IF;
  UPDATE public.platform_settings
  SET value = p_value, updated_at = now(), updated_by = v_admin.admin_id
  WHERE key = p_key
  RETURNING * INTO v_new;
  PERFORM public.log_admin_action(
    'platform_setting_updated', 'platform_setting', NULL,
    jsonb_build_object('key', p_key, 'old', v_old, 'new', p_value)
  );
  RETURN v_new;
END;
$function$;

create table public.restaurants (
  id text primary key, name text, user_ uuid, user_id uuid, is_partner boolean, category text,
  approval_status text, partner_extra_commission_pct numeric, partner_extra_commission_starts_at timestamptz);

create table public.restaurant_members (
  id uuid primary key default gen_random_uuid(), restaurant_id text not null, email text not null,
  user_id uuid, nome text, pode_pedidos boolean not null default true, pode_menu boolean not null default false,
  pode_dinheiro boolean not null default false, estado text not null default 'convidado',
  convidado_por uuid, criado_em timestamptz default now(), aceite_em timestamptz,
  retirado_em timestamptz, atualizado_em timestamptz default now(),
  unique (restaurant_id, email));

CREATE OR REPLACE FUNCTION public._equipa_ligada()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce((select value = 'true'::jsonb or value = '"true"'::jsonb
                   from public.platform_settings where key = 'feature_equipa_lojas'), false)
$function$;

CREATE OR REPLACE FUNCTION public.equipa_e_dono(p_restaurant_id text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select auth.uid() is not null and exists (
    select 1 from public.restaurants r
    where r.id = p_restaurant_id
      and (r.user_ = auth.uid() or r.user_id = auth.uid()))
$function$;

CREATE OR REPLACE FUNCTION public.equipa_pode(p_restaurant_id text, p_permissao text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select public.equipa_e_dono(p_restaurant_id)
      or (public._equipa_ligada() and exists (
            select 1 from public.restaurant_members m
            where m.restaurant_id = p_restaurant_id
              and m.user_id = auth.uid()
              and m.estado = 'ativo'
              and case p_permissao
                    when 'pedidos'  then m.pode_pedidos
                    when 'menu'     then m.pode_menu
                    when 'dinheiro' then m.pode_dinheiro
                    else false
                  end))
$function$;

-- ── Tokens (zona protegida: só cópias, a PROPOSTA nunca lhes mexe) ─────────────────────
create table public.bora_tokens (
  id uuid primary key default gen_random_uuid(), user_id uuid not null, role text not null,
  amount integer not null, created_at timestamptz not null default now(),
  expires_at timestamptz not null, source_order_id text, is_used boolean not null default false,
  used_at timestamptz);
CREATE UNIQUE INDEX idx_bora_tokens_order_role ON public.bora_tokens USING btree (source_order_id, role) WHERE (source_order_id IS NOT NULL);

create table public.pedido_tokens_gastos (
  id bigint generated by default as identity primary key, order_id text not null,
  user_id uuid not null, token_id uuid not null, role text not null,
  quantidade integer not null check (quantidade > 0), expira_em timestamptz not null,
  gasto_em timestamptz not null default now(), app_absorvido_em timestamptz,
  devolvido_em timestamptz, devolvido_token_id uuid, devolucao_resultado text, motivo_devolucao text);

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

CREATE OR REPLACE FUNCTION public.get_user_tokens(p_user_id uuid)
 RETURNS integer
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_caller uuid := auth.uid();
BEGIN
  IF v_caller IS NOT NULL
     AND v_caller IS DISTINCT FROM p_user_id
     AND NOT public.is_admin()
     AND COALESCE(auth.jwt() ->> 'role', '') <> 'service_role'
     AND COALESCE(current_setting('bora.internal_token_consume', true), '') <> 'on' THEN
    RAISE EXCEPTION 'forbidden: get_user_tokens só do próprio (caller %, pedido %)', v_caller, p_user_id
      USING ERRCODE = '42501';
  END IF;
  RETURN (
    SELECT COALESCE(SUM(amount), 0)::INTEGER
      FROM public.bora_tokens
     WHERE user_id    = p_user_id
       AND is_used    = FALSE
       AND expires_at > now()
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.consume_tokens(p_user_id uuid, p_amount integer)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_current_balance  INTEGER;
  v_remaining        INTEGER := p_amount;
  v_row              RECORD;
  v_ponte            INTEGER := 0;
BEGIN
  IF auth.uid() IS NOT NULL
     AND auth.uid() <> p_user_id
     AND NOT public.is_admin()
     AND COALESCE(current_setting('bora.internal_token_consume', true), '') <> 'on' THEN
    RAISE EXCEPTION 'consume_tokens: caller % cannot consume tokens of user %',
      auth.uid(), p_user_id USING ERRCODE = '42501';
  END IF;
  IF p_amount <= 0 THEN
    RAISE EXCEPTION 'consume_tokens: p_amount must be > 0, got %', p_amount;
  END IF;

  -- PONTE 28/10/2026: o servidor já gastou os tokens do pedido (consumir_tokens_do_pedido).
  -- A app antiga chama consume_tokens logo a seguir ao pedido: "absorve-se" essa chamada (TRUE sem
  -- gastar) se houver um pedido deste cliente com tokens gastos pelo servidor nos últimos 30 min,
  -- ainda não absorvido, e o pedido da app for >= ao que o servidor gastou (o servidor corta).
  IF COALESCE(current_setting('bora.internal_token_consume', true), '') <> 'on'
     AND auth.uid() IS NOT NULL AND auth.uid() = p_user_id THEN
    UPDATE public.pedido_tokens_gastos g
       SET app_absorvido_em = now()
     WHERE g.app_absorvido_em IS NULL
       AND g.order_id = (
             SELECT x.order_id
               FROM public.pedido_tokens_gastos x
              WHERE x.user_id = p_user_id
                AND x.app_absorvido_em IS NULL
                AND x.gasto_em > now() - interval '30 minutes'
              GROUP BY x.order_id
             HAVING SUM(x.quantidade) <= p_amount
              ORDER BY MAX(x.gasto_em) DESC
              LIMIT 1);
    GET DIAGNOSTICS v_ponte = ROW_COUNT;
    IF v_ponte > 0 THEN
      RETURN TRUE;
    END IF;
  END IF;

  v_current_balance := get_user_tokens(p_user_id);
  IF v_current_balance < p_amount THEN
    RAISE NOTICE 'consume_tokens: insufficient balance for user %. Have %, need %',
      p_user_id, v_current_balance, p_amount;
    RETURN FALSE;
  END IF;
  FOR v_row IN
    SELECT id, amount, expires_at, role FROM bora_tokens
    WHERE user_id = p_user_id AND is_used = FALSE AND expires_at > now()
    ORDER BY expires_at ASC, created_at ASC FOR UPDATE
  LOOP
    EXIT WHEN v_remaining = 0;
    IF v_row.amount <= v_remaining THEN
      UPDATE bora_tokens SET is_used = TRUE, used_at = now() WHERE id = v_row.id;
      v_remaining := v_remaining - v_row.amount;
    ELSE
      UPDATE bora_tokens SET is_used = TRUE, used_at = now() WHERE id = v_row.id;
      INSERT INTO bora_tokens (user_id, role, amount, expires_at)
      VALUES (p_user_id, v_row.role, v_row.amount - v_remaining, v_row.expires_at);
      v_remaining := 0;
    END IF;
  END LOOP;
  IF v_remaining > 0 THEN
    RAISE EXCEPTION 'consume_tokens: consumed less than requested (remaining=%). Rolling back.', v_remaining;
  END IF;
  RETURN TRUE;
END;
$function$;

CREATE OR REPLACE FUNCTION public.admin_revoke_token_grant(p_token_id uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_admin RECORD; v_grant RECORD;
BEGIN
  SELECT admin_id, admin_email INTO v_admin FROM public._admin_op_guard();
  IF p_reason IS NULL OR length(trim(p_reason)) < 3 THEN RAISE EXCEPTION 'reason required'; END IF;
  SELECT id, user_id, role, amount, is_used INTO v_grant FROM public.bora_tokens WHERE id = p_token_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'grant not found'; END IF;
  IF v_grant.is_used THEN RAISE EXCEPTION 'already revoked/used'; END IF;
  UPDATE public.bora_tokens SET is_used = true, used_at = now() WHERE id = p_token_id;
  INSERT INTO public.admin_audit_log (admin_id, admin_email, action, entity_type, entity_id, details)
  VALUES (v_admin.admin_id, v_admin.admin_email, 'tokens_revoke', 'user', v_grant.user_id,
    jsonb_build_object('token_id', p_token_id, 'amount', v_grant.amount, 'role', v_grant.role, 'reason', trim(p_reason)));
  RETURN jsonb_build_object('success', true, 'token_id', p_token_id, 'amount', v_grant.amount, 'user_id', v_grant.user_id);
END;
$function$;

-- ── Acerto semanal do parceiro (o que o compute de produção lê) ───────────────────────
CREATE OR REPLACE FUNCTION public.driver_settlement_week_bounds(p_anchor timestamp with time zone)
 RETURNS TABLE(week_start timestamp with time zone, week_end timestamp with time zone)
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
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

create table public.orders (
  id text primary key, restaurant_id text, user_id uuid, status text, delivered_at timestamptz,
  created_at timestamptz default now(), subtotal numeric, partner_commission_visible numeric,
  is_partner_store boolean, order_type text, payment_method text, takeaway_picked_up_at timestamptz,
  final_total numeric, total numeric, price numeric, is_purchase_finalized boolean,
  final_purchase_value numeric);
create table public.ledger_entries (
  id uuid primary key default gen_random_uuid(), order_id text, user_type text, type text,
  amount numeric, created_at timestamptz default now());
create table public.pedidos_prescricao (
  id uuid primary key default gen_random_uuid(), restaurant_id text, estado text, is_demo boolean,
  valor_medicamentos_cents integer, created_at timestamptz default now(), entregue_em timestamptz);
create table public.cupoes_loja_razao (
  id uuid primary key default gen_random_uuid(), order_id text, amount numeric);
create table public.destaque_cobrancas (
  id uuid primary key default gen_random_uuid(), restaurant_id text, estado text, valor numeric,
  semana_inicio date, settlement_id uuid);

-- stubs (0 em tudo o que não é desta prova; as cópias de produção não mudam o resultado do B36)
create function public.pedido_parceiro_chamou(p_is_partner boolean, p_order_type text, p_user uuid)
  returns boolean language sql immutable as $$ select false $$;
create function public._comissao_extra_pct(p_restaurant_id text, p_em timestamptz)
  returns numeric language sql stable as $$ select 0::numeric $$;

CREATE OR REPLACE FUNCTION public._destaque_total_semana(p_partner_id text, p_week_start timestamp with time zone, p_week_end timestamp with time zone)
 RETURNS numeric
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select case when coalesce((select value #>> '{}' from public.platform_settings
                               where key = 'destaque_cobrar_no_acerto') = 'true', false)
    then -coalesce((select sum(c.valor) from public.destaque_cobrancas c
                     where c.restaurant_id = p_partner_id and c.estado = 'a_cobrar'
                       and (c.semana_inicio::timestamp at time zone 'Europe/Lisbon') >= p_week_start
                       and (c.semana_inicio::timestamp at time zone 'Europe/Lisbon') <= p_week_end), 0)
    else 0 end;
$function$;

CREATE OR REPLACE FUNCTION public._destaque_ligar_acerto(p_partner_id text, p_week_start timestamp with time zone, p_week_end timestamp with time zone, p_settlement_id uuid)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  update public.destaque_cobrancas c set settlement_id = p_settlement_id
   where c.restaurant_id = p_partner_id and c.estado = 'a_cobrar'
     and coalesce((select value #>> '{}' from public.platform_settings
                    where key = 'destaque_cobrar_no_acerto') = 'true', false)
     and (c.semana_inicio::timestamp at time zone 'Europe/Lisbon') >= p_week_start
     and (c.semana_inicio::timestamp at time zone 'Europe/Lisbon') <= p_week_end;
$function$;

create table public.partner_weekly_settlements (
  id uuid primary key default gen_random_uuid(), partner_id text not null,
  week_start_at timestamptz not null, week_end_at timestamptz not null,
  total_orders integer default 0, gross_sales numeric default 0, commission_total numeric default 0,
  partner_share numeric default 0, cash_kept_by_partner numeric default 0, net_balance numeric default 0,
  direction text, status text default 'pending', payment_reference text, notes text,
  paid_at timestamptz, paid_by uuid, created_at timestamptz default now(),
  deposit_volta_total numeric default 0, pago_em_mao_na_recolha numeric default 0,
  comissao_extra numeric default 0, comissao_extra_receitas numeric default 0,
  embalagem_total numeric default 0, cartao_fidelidade_total numeric default 0,
  cupoes_loja_total numeric default 0, destaque_bora_total numeric default 0,
  unique (partner_id, week_start_at));

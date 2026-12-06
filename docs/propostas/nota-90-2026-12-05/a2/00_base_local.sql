-- A2 · base de brincar para a prova LOCAL (Postgres 16 do contentor).
-- Copia, à mão, só o que a PROPOSTA usa de produção (lido por SELECT a
-- 05/12/2026): colunas de referral_codes/referral_invites/link_clicks/
-- bora_tokens/orders/users/platform_settings/order_lifecycle_errors, os índices
-- e políticas dessas tabelas, e CÓPIAS FIÉIS (pg_get_functiondef) das funções
-- oficiais que a PROPOSTA chama ou substitui: add_tokens, get_setting,
-- _admin_op_guard, log_admin_action (as duas), _audit_chamada_direta_nao_admin,
-- _gen_referral_code, client_get_or_create_referral_code,
-- client_register_with_referral, fn_referral_reward_on_first_delivery e o
-- gatilho trg_referral_reward.
-- Única diferença consciente: is_admin() aqui só olha para app_metadata.role
-- (em produção aceita também dois emails do dono, que não se copiam para um
-- ficheiro do repo).
-- NÃO é para aplicar em lado nenhum além da base descartável da prova.

do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin bypassrls; end if;
end $$;

create schema auth;
grant usage on schema public, auth to anon, authenticated, service_role;

create table auth.users (
  id uuid primary key, email text,
  raw_app_meta_data jsonb default '{}'::jsonb, raw_user_meta_data jsonb default '{}'::jsonb,
  created_at timestamptz default now());

create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
$$;
create function auth.role() returns text language sql stable as $$
  select coalesce(nullif(current_setting('request.jwt.claim.role', true), ''), 'anon')
$$;
create function auth.jwt() returns jsonb language sql stable as $$
  select coalesce(nullif(current_setting('request.jwt.claims', true), '')::jsonb, '{}'::jsonb)
$$;

create function public.is_admin() returns boolean
language plpgsql stable security definer set search_path to 'public' as $$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null then return false; end if;
  return exists (select 1 from auth.users
                  where id = v_uid and coalesce(raw_app_meta_data->>'role','') = 'admin');
end $$;

-- ── cópias fiéis ────────────────────────────────────────────────────────────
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
revoke all on function public._admin_op_guard() from public, anon, authenticated;

create table public.admin_audit_log (
  id uuid primary key default gen_random_uuid(), admin_id uuid, admin_email text,
  action text not null, entity_type text, entity_id uuid, entity_id_text text,
  details jsonb not null default '{}'::jsonb, ip_address text,
  created_at timestamptz not null default now());

CREATE OR REPLACE FUNCTION public._audit_chamada_direta_nao_admin()
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_ctx text;
begin
  if coalesce(auth.role(), '') not in ('authenticated', 'anon') then
    return false;
  end if;
  if public.is_admin() then
    return false;
  end if;
  get diagnostics v_ctx = pg_context;
  -- linha 1 = esta funcao; linha 2 = log_admin_action; mais linhas = chamada de dentro de outra funcao
  return coalesce(array_length(string_to_array(v_ctx, E'\n'), 1), 0) <= 2;
end;
$function$;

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
-- a outra assinatura que existe em produção (uuid): a PROPOSTA tem de escolher a de texto.
create function public.log_admin_action(p_action text, p_entity_type text default null, p_entity_id uuid default null, p_details jsonb default '{}'::jsonb)
returns uuid language plpgsql security definer set search_path to 'public' as $$
begin
  raise exception 'assinatura errada: a PROPOSTA devia chamar a de texto';
end $$;

create table public.platform_settings (
  key text primary key, value jsonb not null, description text, category text,
  updated_at timestamptz not null default now(), updated_by uuid, is_secret boolean not null default false);
alter table public.platform_settings enable row level security;
create policy platform_settings_select_sem_segredos on public.platform_settings for select to authenticated
  using (coalesce(is_secret, false) = false or (select public.is_admin()));
grant select on public.platform_settings to authenticated;
-- os valores de produção a 05/12/2026 (SELECT)
insert into public.platform_settings (key, value, description, category) values
  ('referral_invite_expires_days', '30', 'Convite expira em N dias', 'referral'),
  ('referral_invited_reward_cents', '500', 'Reward invited no 1º pedido', 'referral'),
  ('referral_referrer_reward_cents', '500', 'Reward referrer no 1º pedido invited', 'referral'),
  ('referral_min_first_order_cents', '1000', 'Mínimo do 1º pedido para desbloquear prémio referral: €10', 'referral'),
  ('token_value_cents_x100', '50', 'Valor 1 token: 1 token = €0,005', 'tokens');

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
grant execute on function public.get_setting(text) to anon, authenticated, service_role;

-- Revisão de dinheiro (05/12/2026): a PROPOSTA passou a recusar contas de
-- demonstração com public.is_demo_user. Cópias fiéis (pg_get_functiondef) de
-- is_demo_email e is_demo_user. A chave admin_demo_email_patterns existe em
-- produção; aqui não se cria, vale a lista por omissão que a função traz.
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

CREATE OR REPLACE FUNCTION public.admin_update_money_setting(p_key text, p_value jsonb, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_admin RECORD;
  v_old   jsonb;
BEGIN
  SELECT admin_id, admin_email INTO v_admin FROM public._admin_op_guard();

  IF p_key IS NULL OR length(trim(p_key)) = 0 THEN
    RAISE EXCEPTION 'key_required' USING ERRCODE = '23502';
  END IF;
  IF p_value IS NULL THEN
    RAISE EXCEPTION 'value_required' USING ERRCODE = '23502';
  END IF;
  IF p_reason IS NULL OR length(trim(p_reason)) < 3 THEN
    RAISE EXCEPTION 'reason_required';
  END IF;

  SELECT value INTO v_old FROM public.platform_settings WHERE key = p_key;
  IF v_old IS NULL THEN
    RAISE EXCEPTION 'unknown_setting: %', p_key USING ERRCODE = '23503';
  END IF;

  -- O TIPO nao muda. Trocar um numero por texto (ou por nulo) partia quem le a
  -- chave em runtime, e o erro so aparecia na proxima corrida ou no proximo
  -- checkout — longe do ecra onde foi feito.
  IF jsonb_typeof(v_old) IS DISTINCT FROM jsonb_typeof(p_value) THEN
    RAISE EXCEPTION 'type_mismatch: % era %, tentou-se %',
      p_key, jsonb_typeof(v_old), jsonb_typeof(p_value);
  END IF;

  UPDATE public.platform_settings
     SET value = p_value, updated_at = now(), updated_by = v_admin.admin_id
   WHERE key = p_key;

  INSERT INTO public.admin_audit_log (
    admin_id, admin_email, action, entity_type, entity_id_text, details
  ) VALUES (
    v_admin.admin_id, v_admin.admin_email, 'update_money_setting',
    'platform_settings', p_key,
    jsonb_build_object('old_value', v_old, 'new_value', p_value,
                       'reason', trim(p_reason))
  );

  RETURN jsonb_build_object('ok', true, 'key', p_key,
                            'old', v_old, 'new', p_value);
END;
$function$;
revoke all on function public.admin_update_money_setting(text, jsonb, text) from public, anon;
grant execute on function public.admin_update_money_setting(text, jsonb, text) to authenticated;

-- ── tabelas (só as colunas que a PROPOSTA lê ou escreve) ─────────────────────
create table public.users (
  id uuid primary key, name text, email text, phone text, role text,
  created_at timestamptz default now());

create table public.orders (
  id text primary key, user_id uuid, status text, restaurant_id text,
  payment_method text, payment_status text, refund_status text, refunded_at timestamptz,
  cancelled_at timestamptz, is_test_order boolean default false,
  customer_total numeric, final_total numeric, total numeric,
  delivered_at timestamptz, created_at timestamptz default now(),
  -- 06/12/2026 (correções do revisor): a morada de entrega, para o antifraude
  dropoff_lat numeric, dropoff_lng numeric, dropoff_address text,
  -- 06/12/2026 (2.a ronda do revisor): os tokens usados no pedido, para gastar
  -- o prémio como a produção gasta (consumir_tokens_do_pedido)
  tokens_applied_count integer, tokens_applied_value_cents integer);

create table public.order_lifecycle_errors (
  id bigint generated always as identity primary key,
  occurred_at timestamptz not null default now(),
  order_id text, component text not null, error_message text not null,
  context jsonb not null default '{}'::jsonb);
alter table public.order_lifecycle_errors enable row level security;
create policy order_lifecycle_errors_admin_select on public.order_lifecycle_errors
  for select to authenticated using (public.is_admin());

create table public.bora_tokens (
  id uuid primary key default gen_random_uuid(), user_id uuid not null,
  role text not null check (role = any (array['client'::text, 'driver'::text, 'cleaner'::text])),
  amount integer not null check (amount > 0),
  expires_at timestamptz not null, source_order_id text,
  is_used boolean default false, used_at timestamptz, created_at timestamptz default now());
create unique index idx_bora_tokens_order_role on public.bora_tokens using btree (source_order_id, role)
  where (source_order_id is not null);
alter table public.bora_tokens enable row level security;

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

-- 06/12/2026 (correções do revisor): a função OFICIAL que retira um crédito de
-- tokens (painel), cópia fiel de produção (md5 conferido em prova_a2_revisor.sql).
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
revoke all on function public.admin_revoke_token_grant(uuid, text) from public, anon;
grant execute on function public.admin_revoke_token_grant(uuid, text) to authenticated, service_role;

-- 06/12/2026 (2.a ronda do revisor de dinheiro): como a produção GASTA tokens.
-- consumir_tokens_do_pedido (servidor) e consume_tokens (app antiga) marcam a
-- linha inteira is_used=true e criam uma linha NOVA com o resto (o "troco"),
-- sem source_order_id; o que foi gasto fica em pedido_tokens_gastos e
-- devolver_tokens_do_pedido devolve numa linha nova (devolvido_token_id).
-- Cópias fiéis de produção (md5 conferido em prova_a2_correcoes.sql, K4).
create table public.pedido_tokens_gastos (
  id bigint generated by default as identity primary key,
  order_id text not null references public.orders(id) on delete cascade,
  user_id uuid not null, token_id uuid not null, role text not null,
  quantidade integer not null check (quantidade > 0),
  expira_em timestamptz not null, gasto_em timestamptz not null default now(),
  app_absorvido_em timestamptz, devolvido_em timestamptz, devolvido_token_id uuid,
  devolucao_resultado text check (devolucao_resultado = any (array['devolvido'::text, 'expirado'::text])),
  motivo_devolucao text);
create unique index uq_pedido_tokens_gastos_pedido_token on public.pedido_tokens_gastos using btree (order_id, token_id);
alter table public.pedido_tokens_gastos enable row level security;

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

CREATE OR REPLACE FUNCTION public.consumir_tokens_do_pedido(p_order_id text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_o       record;
  v_x100    numeric;
  v_precisa integer;
  v_falta   integer;
  v_row     record;
  v_usa     integer;
  v_total   integer := 0;
begin
  select id, user_id,
         coalesce(tokens_applied_value_cents, 0) as tv
    into v_o
    from public.orders where id = p_order_id
    for update;
  if not found then
    return jsonb_build_object('ok', false, 'motivo', 'pedido_nao_encontrado');
  end if;
  if v_o.tv <= 0 or v_o.user_id is null then
    return jsonb_build_object('ok', true, 'tokens', 0, 'motivo', 'pedido_sem_tokens');
  end if;
  if exists (select 1 from public.pedido_tokens_gastos where order_id = p_order_id) then
    return jsonb_build_object('ok', true, 'already_applied', true,
      'tokens', (select coalesce(sum(quantidade), 0) from public.pedido_tokens_gastos
                  where order_id = p_order_id));
  end if;

  v_x100 := coalesce(nullif(public.get_setting('token_value_cents_x100') #>> '{}', '')::numeric, 50);
  v_precisa := ceil(v_o.tv * 100.0 / v_x100)::integer;
  v_falta := v_precisa;

  for v_row in
    select id, amount, expires_at, role
      from public.bora_tokens
     where user_id = v_o.user_id and is_used = false and expires_at > now()
     order by expires_at asc, created_at asc
     for update
  loop
    exit when v_falta = 0;
    v_usa := least(v_row.amount, v_falta);
    update public.bora_tokens set is_used = true, used_at = now() where id = v_row.id;
    if v_row.amount > v_usa then
      insert into public.bora_tokens (user_id, role, amount, expires_at)
        values (v_o.user_id, v_row.role, v_row.amount - v_usa, v_row.expires_at);
    end if;
    insert into public.pedido_tokens_gastos (order_id, user_id, token_id, role, quantidade, expira_em)
      values (p_order_id, v_o.user_id, v_row.id, v_row.role, v_usa, v_row.expires_at);
    v_falta := v_falta - v_usa;
    v_total := v_total + v_usa;
  end loop;

  if v_falta > 0 then
    raise exception 'TOKENS_INSUFICIENTES: pedido % precisa de % tokens e faltam %',
      p_order_id, v_precisa, v_falta using errcode = 'P0001';
  end if;

  update public.orders set tokens_applied_count = v_total where id = p_order_id;
  return jsonb_build_object('ok', true, 'tokens', v_total, 'valor_cents', v_o.tv);
end;
$function$;

CREATE OR REPLACE FUNCTION public.devolver_tokens_do_pedido(p_order_id text, p_motivo text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_g      record;
  v_novo   uuid;
  v_dev    integer := 0;
  v_exp    integer := 0;
  v_linhas integer := 0;
  v_tv     integer;
begin
  for v_g in
    select * from public.pedido_tokens_gastos
     where order_id = p_order_id and devolvido_em is null
     order by id
     for update
  loop
    v_linhas := v_linhas + 1;
    if v_g.expira_em > now() then
      insert into public.bora_tokens (user_id, role, amount, expires_at)
        values (v_g.user_id, v_g.role, v_g.quantidade, v_g.expira_em)
        returning id into v_novo;
      update public.pedido_tokens_gastos
         set devolvido_em = now(), devolvido_token_id = v_novo,
             devolucao_resultado = 'devolvido', motivo_devolucao = p_motivo
       where id = v_g.id;
      v_dev := v_dev + v_g.quantidade;
    else
      update public.pedido_tokens_gastos
         set devolvido_em = now(), devolucao_resultado = 'expirado', motivo_devolucao = p_motivo
       where id = v_g.id;
      v_exp := v_exp + v_g.quantidade;
    end if;
  end loop;

  if v_linhas > 0 then
    return jsonb_build_object('ok', true, 'tokens', v_dev, 'expirados', v_exp, 'already_applied', false);
  end if;
  if exists (select 1 from public.pedido_tokens_gastos where order_id = p_order_id) then
    return jsonb_build_object('ok', true, 'tokens', 0, 'already_applied', true);
  end if;

  select coalesce(tokens_applied_value_cents, 0) into v_tv from public.orders where id = p_order_id;
  if coalesce(v_tv, 0) > 0 then
    begin
      perform public.notify_admin_event('tokens_pedido_antigo_por_devolver', 'medium',
        format('Pedido #%s cancelado: tinha %s cêntimos em tokens gastos antes de 28/10 — não se sabe quais, ver à mão',
               left(p_order_id, 8), v_tv),
        'order', p_order_id, jsonb_build_object('tokens_value_cents', v_tv),
        '/admin/orders/' || p_order_id);
    exception when others then
      raise warning 'devolver_tokens_do_pedido: aviso falhou % %', p_order_id, sqlerrm;
    end;
    return jsonb_build_object('ok', false, 'tokens', 0, 'motivo', 'pedido_antigo_sem_registo');
  end if;
  return jsonb_build_object('ok', true, 'tokens', 0, 'motivo', 'pedido_sem_tokens');
end;
$function$;

create table public.link_clicks (
  id uuid primary key default gen_random_uuid(), created_at timestamptz not null default now(),
  origin text not null check (char_length(origin) <= 100),
  page text not null default '/baixar' check (char_length(page) <= 100),
  platform text check (char_length(platform) <= 20),
  referrer text, user_agent text, ip_trunc text);
create index idx_link_clicks_created_at on public.link_clicks using btree (created_at desc);
create index idx_link_clicks_origin on public.link_clicks using btree (origin);
alter table public.link_clicks enable row level security;
create policy link_clicks_insert_anon on public.link_clicks for insert to anon with check (true);
create policy link_clicks_select_admin on public.link_clicks for select to authenticated using (public.is_admin());
grant insert on public.link_clicks to anon;
grant select on public.link_clicks to authenticated;

create table public.referral_codes (
  user_id uuid primary key references auth.users(id) on delete cascade,
  code text unique not null,
  invites_sent integer not null default 0,
  invites_completed integer not null default 0,
  total_earned_cents integer not null default 0,
  created_at timestamptz not null default now());
create table public.referral_invites (
  id uuid primary key default gen_random_uuid(),
  referrer_user_id uuid not null references auth.users(id) on delete cascade,
  invited_user_id uuid references auth.users(id) on delete set null,
  invited_email text,
  status text not null default 'pending'
    check (status = any (array['pending'::text, 'signed_up'::text, 'first_order_done'::text, 'expired'::text])),
  signed_up_at timestamptz, first_order_at timestamptz, reward_paid_at timestamptz,
  expires_at timestamptz not null, created_at timestamptz not null default now());
create index idx_referral_invites_referrer on public.referral_invites using btree (referrer_user_id, created_at desc);
create index idx_referral_invites_invited on public.referral_invites using btree (invited_user_id) where (invited_user_id is not null);
alter table public.referral_codes enable row level security;
alter table public.referral_invites enable row level security;
create policy ref_codes_select_self on public.referral_codes for select to authenticated using (user_id = auth.uid());
create policy ref_codes_select_admin on public.referral_codes for select to authenticated using (public.is_admin());
create policy ref_invites_select_self on public.referral_invites for select to authenticated
  using ((referrer_user_id = auth.uid()) or (invited_user_id = auth.uid()));
create policy ref_invites_select_admin on public.referral_invites for select to authenticated using (public.is_admin());
grant select on public.referral_codes, public.referral_invites to authenticated;

CREATE OR REPLACE FUNCTION public._gen_referral_code(p_user_id uuid)
 RETURNS text
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
DECLARE
  v_full_name TEXT; v_prefix TEXT; v_suffix TEXT; v_code TEXT; v_attempts INT := 0;
BEGIN
  SELECT (raw_user_meta_data->>'full_name') INTO v_full_name FROM auth.users WHERE id = p_user_id;
  v_prefix := UPPER(REGEXP_REPLACE(COALESCE(v_full_name, 'BORA'), '[^A-Za-z]', '', 'g'));
  v_prefix := LEFT(COALESCE(NULLIF(v_prefix, ''), 'BORA'), 3);
  LOOP
    v_suffix := UPPER(SUBSTRING(MD5(random()::text || clock_timestamp()::text) FROM 1 FOR 4));
    v_code := 'BORA-' || v_prefix || '-' || v_suffix;
    EXIT WHEN NOT EXISTS (SELECT 1 FROM public.referral_codes WHERE code = v_code);
    v_attempts := v_attempts + 1;
    IF v_attempts > 10 THEN RAISE EXCEPTION 'Failed to generate unique referral code after 10 attempts'; END IF;
  END LOOP;
  RETURN v_code;
END;
$function$;

CREATE OR REPLACE FUNCTION public.client_get_or_create_referral_code()
 RETURNS referral_codes
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_user UUID := auth.uid(); v_row public.referral_codes;
BEGIN
  IF v_user IS NULL THEN RAISE EXCEPTION 'unauthorized' USING ERRCODE='42501'; END IF;
  SELECT * INTO v_row FROM public.referral_codes WHERE user_id = v_user;
  IF v_row.user_id IS NULL THEN
    INSERT INTO public.referral_codes (user_id, code)
    VALUES (v_user, public._gen_referral_code(v_user))
    RETURNING * INTO v_row;
  END IF;
  RETURN v_row;
END;
$function$;
revoke all on function public.client_get_or_create_referral_code() from public, anon;
grant execute on function public.client_get_or_create_referral_code() to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.client_register_with_referral(p_referral_code text)
 RETURNS referral_invites
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_user UUID := auth.uid();
  v_referrer_id UUID;
  v_invite public.referral_invites;
  v_expires_days INT;
BEGIN
  IF v_user IS NULL THEN RAISE EXCEPTION 'unauthorized' USING ERRCODE='42501'; END IF;
  IF p_referral_code IS NULL OR length(trim(p_referral_code)) = 0 THEN RAISE EXCEPTION 'code_required'; END IF;
  SELECT user_id INTO v_referrer_id FROM public.referral_codes WHERE code = trim(p_referral_code);
  IF v_referrer_id IS NULL THEN RAISE EXCEPTION 'invalid_referral_code'; END IF;
  IF v_referrer_id = v_user THEN RAISE EXCEPTION 'cannot_self_refer'; END IF;
  IF EXISTS (SELECT 1 FROM public.referral_invites
             WHERE invited_user_id = v_user AND status <> 'expired') THEN
    RAISE EXCEPTION 'already_referred';
  END IF;
  SELECT COALESCE((public.get_setting('referral_invite_expires_days'))::int, 30) INTO v_expires_days;
  INSERT INTO public.referral_invites
    (referrer_user_id, invited_user_id, status, signed_up_at, expires_at)
  VALUES (v_referrer_id, v_user, 'signed_up', now(), now() + (v_expires_days || ' days')::interval)
  RETURNING * INTO v_invite;
  UPDATE public.referral_codes SET invites_sent = invites_sent + 1
  WHERE user_id = v_referrer_id;
  RETURN v_invite;
END;
$function$;
revoke all on function public.client_register_with_referral(text) from public, anon;
grant execute on function public.client_register_with_referral(text) to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.fn_referral_reward_on_first_delivery()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_invite public.referral_invites;
  v_min_total INTEGER;
  v_total_cents INTEGER;
  v_referrer_tokens INTEGER;
  v_invited_tokens INTEGER;
BEGIN
  IF NEW.status <> 'delivered' OR OLD.status = 'delivered' THEN RETURN NEW; END IF;
  IF NEW.user_id IS NULL THEN RETURN NEW; END IF;

  SELECT * INTO v_invite FROM public.referral_invites
  WHERE invited_user_id = NEW.user_id AND status = 'signed_up' AND expires_at > now() LIMIT 1;
  IF v_invite.id IS NULL THEN RETURN NEW; END IF;

  -- Ler mínimo das settings (default €20)
  SELECT COALESCE((public.get_setting('referral_min_first_order_cents'))::int, 2000) INTO v_min_total;

  v_total_cents := COALESCE(
    ROUND(COALESCE(NEW.customer_total, NEW.final_total, NEW.total, 0)::numeric * 100), 0);
  IF v_total_cents < v_min_total THEN RETURN NEW; END IF;

  -- Ler recompensa em tokens das settings (€5 = 1000 tokens, default)
  SELECT COALESCE((public.get_setting('referral_referrer_reward_cents'))::int / 5, 1000) INTO v_referrer_tokens;
  SELECT COALESCE((public.get_setting('referral_invited_reward_cents'))::int / 5, 1000) INTO v_invited_tokens;

  PERFORM public.add_tokens(v_invite.referrer_user_id, 'client', v_referrer_tokens, 'referral-ref-' || v_invite.id::text);
  PERFORM public.add_tokens(NEW.user_id, 'client', v_invited_tokens, 'referral-inv-' || v_invite.id::text);

  UPDATE public.referral_invites
  SET status = 'first_order_done', first_order_at = now(), reward_paid_at = now()
  WHERE id = v_invite.id;

  UPDATE public.referral_codes
  SET invites_completed = invites_completed + 1,
      total_earned_cents = total_earned_cents + v_referrer_tokens * 5
  WHERE user_id = v_invite.referrer_user_id;

  RETURN NEW;
EXCEPTION WHEN OTHERS THEN
  RAISE WARNING 'fn_referral_reward failed: %', SQLERRM;
  RETURN NEW;
END;
$function$;
revoke all on function public.fn_referral_reward_on_first_delivery() from public, anon, authenticated;

CREATE TRIGGER trg_referral_reward AFTER UPDATE OF status ON public.orders FOR EACH ROW
  WHEN (((new.status = 'delivered'::text) AND (old.status IS DISTINCT FROM 'delivered'::text)))
  EXECUTE FUNCTION fn_referral_reward_on_first_delivery();

-- nota-90 B12 — base para a prova LOCAL (Postgres 16 de usar e deitar fora, NÃO é produção).
-- Recria só o que a proposta precisa: tabelas mínimas e as funções de produção que a
-- proposta altera, copiadas do pg_get_functiondef lido em produção a 05/12/2026
-- (restaurante_do_dia_processar, loja_da_manha_processar, _admin_broadcast_alvos,
-- _reativacao_candidatos, set_marketing_opt_in, client_checkin_lembrete_definir,
-- is_admin, _admin_op_guard, _checkin_e_cliente). Diferenças para produção, todas fora das
-- linhas que a proposta troca: is_admin sem a lista de e-mails; _admin_broadcast_alvos só com
-- os segmentos all_clients e all_users; checkin_lembretes_processar REDUZIDA aos dois blocos
-- "base" (os que têm a linha trocada), a devolver quem receberia em vez de enviar.
-- net.http_post é um duplo: escreve em net.fila em vez de chamar a Edge.

create role anon nologin;
create role authenticated nologin;
create role service_role nologin bypassrls;

create schema auth;
create table auth.users (id uuid primary key, email text, raw_app_meta_data jsonb default '{}'::jsonb);
create or replace function auth.uid() returns uuid language sql stable as $$
  select coalesce(
    nullif(current_setting('request.jwt.claim.sub', true), ''),
    (nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub')
  )::uuid
$$;
create or replace function auth.jwt() returns jsonb language sql stable as $$
  select coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb
$$;
grant usage on schema auth to anon, authenticated, service_role;

create schema vault;
create table vault.decrypted_secrets (name text primary key, decrypted_secret text);
insert into vault.decrypted_secrets values ('project_url', 'http://local'), ('service_role_key', 'chave-local');

create schema net;
create table net.fila (id bigserial primary key, url text, body jsonb);
create or replace function net.http_post(url text, headers jsonb, body jsonb, timeout_milliseconds integer default 5000)
returns bigint language plpgsql as $$
declare v bigint;
begin
  insert into net.fila (url, body) values (url, body) returning id into v;
  return v;
end $$;

create table public.users (
  id uuid primary key, name text, email text, phone text, role text,
  marketing_opt_in boolean not null default false,
  marketing_opt_in_at timestamptz, marketing_respondido_em timestamptz);
create table public.user_roles (user_id uuid not null, role text not null);
create table public.platform_settings (
  key text primary key, value jsonb not null, description text, category text,
  updated_at timestamptz not null default now(), updated_by uuid, is_secret boolean not null default false);
create table public.client_push_tokens (user_id uuid not null, fcm_token text not null, active boolean not null default true);
create table public.checkin_lembrete_prefs (
  user_id uuid primary key, desligado boolean not null default false, atualizado_em timestamptz not null default now());
create table public.restaurante_do_dia_pessoas (dia date not null, user_id uuid not null, restaurant_id text not null,
  criado_em timestamptz not null default now(), primary key (dia, user_id));
create table public.restaurante_do_dia_envios (dia date not null, restaurant_id text, loja_nome text, produto_id text,
  produto_nome text, motivo text, pessoas int, pedido_http bigint, primary key (dia, restaurant_id, motivo));
create table public.loja_da_manha_pessoas (dia date not null, user_id uuid not null, restaurant_id text,
  criado_em timestamptz default now(), primary key (dia, user_id));
create table public.loja_da_manha_envios (dia date primary key, restaurant_id text, loja_nome text, categoria text,
  produto_id text, produto_nome text, pessoas int, pedido_http bigint);
create table public.daily_checkins (user_id uuid not null, checkin_date date not null, streak_day int not null);
create table public.checkin_lembretes_envios (user_id uuid not null, dia date not null, turno text not null);
create table public.orders (id text primary key, user_id uuid, created_at timestamptz, is_test_order boolean, status text);
create table public.reativacao_envios (id uuid default gen_random_uuid(), user_id uuid, enviado_em timestamptz default now());
create table public.admin_audit_log (id uuid default gen_random_uuid(), admin_id uuid, admin_email text, action text not null,
  entity_type text, entity_id uuid, details jsonb not null, created_at timestamptz not null default now(), entity_id_text text);

insert into public.platform_settings (key, value) values
  ('restaurante_do_dia_ativo', 'true'), ('restaurante_do_dia_hora', '"17:30"'), ('restaurante_do_dia_so_opt_in', 'true'),
  ('loja_da_manha_ativo', 'true'), ('loja_da_manha_hora', '"10:00"'),
  ('checkin_push_so_opt_in', 'false'), ('reativacao_so_opt_in', 'true'), ('reativacao_dias', '14');

-- duplos das escolhas do robô (em produção escolhem a loja e o prato do dia)
create or replace function public._rdd_escolher(p_dia date) returns table (restaurant_id text, nome text)
language sql stable as $$ select 'rest-1'::text, 'Tasca do Teste - Guarda'::text $$;
create or replace function public._ldm_escolher(p_dia date) returns table (restaurant_id text, nome text, categoria text)
language sql stable as $$ select 'loja-1'::text, 'Mercado do Teste'::text, 'supermarket'::text $$;
create or replace function public._rdd_prato(p_rest text, p_dia date) returns table (produto_id text, produto_nome text)
language sql stable as $$ select 'prod-1'::text, 'Bitoque'::text $$;
create or replace function public._promo_banner_do_dia(a text, b text, c text, d text) returns void
language sql as $$ select $$;

-- ===== cópias de produção (05/12/2026) =====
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
  if v_app_role is distinct from 'admin' and not public.is_admin() then
    raise exception 'admin_required: app_metadata.role=% (need admin)',
      coalesce(v_app_role, 'NULL') using errcode = '42501';
  end if;
  return query select v_uid, v_email;
end;
$function$;

CREATE OR REPLACE FUNCTION public._checkin_e_cliente(p_uid uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT EXISTS (SELECT 1 FROM public.user_roles r WHERE r.user_id = p_uid AND r.role = 'client')
      OR EXISTS (SELECT 1 FROM public.users u WHERE u.id = p_uid AND u.role = 'client')
$function$;

CREATE OR REPLACE FUNCTION public.set_marketing_opt_in(p_opt_in boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'unauthenticated' using errcode = '42501'; end if;
  update public.users set marketing_opt_in = coalesce(p_opt_in, false),
                          marketing_opt_in_at = case when coalesce(p_opt_in, false) then now() else marketing_opt_in_at end,
                          marketing_respondido_em = now()
   where id = v_uid;
  if not found then
    insert into public.users (id, role, marketing_opt_in, marketing_opt_in_at, marketing_respondido_em)
    values (v_uid, 'client', coalesce(p_opt_in, false), case when coalesce(p_opt_in, false) then now() end, now())
    on conflict (id) do update set marketing_opt_in = excluded.marketing_opt_in,
                                   marketing_opt_in_at = excluded.marketing_opt_in_at,
                                   marketing_respondido_em = excluded.marketing_respondido_em;
  end if;
  return jsonb_build_object('ok', true, 'marketing_opt_in', coalesce(p_opt_in, false));
end;
$function$;

CREATE OR REPLACE FUNCTION public.client_checkin_lembrete_definir(p_ligado boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'sem_sessao');
  END IF;
  INSERT INTO public.checkin_lembrete_prefs (user_id, desligado, atualizado_em)
  VALUES (v_uid, NOT COALESCE(p_ligado, true), now())
  ON CONFLICT (user_id) DO UPDATE SET desligado = EXCLUDED.desligado, atualizado_em = now();
  RETURN jsonb_build_object('ok', true, 'ligado', COALESCE(p_ligado, true));
END;
$function$;

CREATE OR REPLACE FUNCTION public.restaurante_do_dia_processar(p_forcar boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_hoje date := (now() at time zone 'Europe/Lisbon')::date;
  v_agora time := (now() at time zone 'Europe/Lisbon')::time;
  v_ativo boolean := coalesce((select (value #>> '{}')::boolean from public.platform_settings where key='restaurante_do_dia_ativo'), false);
  v_hora time := coalesce((select (value #>> '{}')::time from public.platform_settings where key='restaurante_do_dia_hora'), '17:30'::time);
  v_so_opt_in boolean := coalesce((select (value #>> '{}')::boolean from public.platform_settings where key='restaurante_do_dia_so_opt_in'), false);
  v_rot text; v_nome text; v_url text; v_key text; v_prod_id text; v_prod text;
  v_titulo text; v_texto text; v_req bigint; v_pessoas int := 0; v_pedidos int := 0; g record;
begin
  if not v_ativo and not p_forcar then return jsonb_build_object('ok',true,'enviados',0,'motivo','desligado'); end if;
  if not p_forcar and (v_agora < v_hora or v_agora > v_hora + interval '2 hours') then
    return jsonb_build_object('ok',true,'enviados',0,'motivo','fora_de_hora','hora_lisboa',v_agora); end if;
  if not p_forcar and exists (select 1 from public.restaurante_do_dia_envios where dia = v_hoje) then
    return jsonb_build_object('ok',true,'enviados',0,'motivo','ja_enviado_hoje'); end if;

  select e.restaurant_id, e.nome into v_rot, v_nome from public._rdd_escolher(v_hoje) e;
  if v_rot is null then return jsonb_build_object('ok',true,'enviados',0,'motivo','sem_restaurante_aberto'); end if;
  v_nome := split_part(v_nome, ' - ', 1);
  select p.produto_id, p.produto_nome into v_prod_id, v_prod from public._rdd_prato(v_rot, v_hoje) p;
  v_titulo := 'Jantar de hoje: ' || v_nome;
  v_texto := 'Hoje sugerimos ' || coalesce(v_prod, 'o que te apetecer') || '. Pedes na app e nós levamos-to a casa.';

  perform public._promo_banner_do_dia(v_rot, v_titulo, coalesce(v_prod, 'Pede já na app'), v_prod_id);

  select decrypted_secret into v_url from vault.decrypted_secrets where name='project_url' limit 1;
  select decrypted_secret into v_key from vault.decrypted_secrets where name='service_role_key' limit 1;
  if v_url is null or v_key is null then return jsonb_build_object('ok',false,'erro','segredos_em_falta'); end if;

  for g in
    with alvo as (
      select u.id as user_id from public.users u
       where public._checkin_e_cliente(u.id)
         and exists (select 1 from public.client_push_tokens t where t.user_id = u.id and t.active)
         and (not v_so_opt_in or coalesce(u.marketing_opt_in, false))
         and not exists (select 1 from public.restaurante_do_dia_pessoas x where x.dia = v_hoje and x.user_id = u.id)
    ), lotes as (select a.user_id, (row_number() over (order by a.user_id) - 1) / 150 as lote from alvo a)
    select array_agg(l.user_id) as ids from lotes l group by l.lote
  loop
    insert into public.restaurante_do_dia_pessoas (dia, user_id, restaurant_id)
    select v_hoje, x, v_rot from unnest(g.ids) as x on conflict do nothing;
    select net.http_post(url := v_url || '/functions/v1/push-clientes-alvo',
      headers := jsonb_build_object('Authorization','Bearer '||v_key,'Content-Type','application/json'),
      body := jsonb_build_object('user_ids',to_jsonb(g.ids),'title',v_titulo,'body',v_texto,
                                 'type','restaurante_do_dia','extra',jsonb_build_object('restaurant_id',v_rot)),
      timeout_milliseconds := 60000) into v_req;
    v_pessoas := v_pessoas + array_length(g.ids,1); v_pedidos := v_pedidos + 1;
  end loop;

  insert into public.restaurante_do_dia_envios (dia, restaurant_id, loja_nome, produto_id, produto_nome, motivo, pessoas, pedido_http)
  values (v_hoje, v_rot, v_nome, v_prod_id, v_prod, 'rotacao', v_pessoas, v_req)
  on conflict (dia, restaurant_id, motivo) do update set pessoas = public.restaurante_do_dia_envios.pessoas + excluded.pessoas,
     pedido_http = excluded.pedido_http;

  return jsonb_build_object('ok',true,'dia',v_hoje,'loja',v_nome,'pessoas',v_pessoas,'pedidos_http',v_pedidos);
end;
$function$;

CREATE OR REPLACE FUNCTION public.loja_da_manha_processar(p_forcar boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_hoje date := (now() at time zone 'Europe/Lisbon')::date;
  v_agora time := (now() at time zone 'Europe/Lisbon')::time;
  v_ativo boolean := coalesce((select (value #>> '{}')::boolean from public.platform_settings where key='loja_da_manha_ativo'), false);
  v_hora time := coalesce((select (value #>> '{}')::time from public.platform_settings where key='loja_da_manha_hora'), '10:00'::time);
  v_so_opt_in boolean := coalesce((select (value #>> '{}')::boolean from public.platform_settings where key='restaurante_do_dia_so_opt_in'), false);
  v_loja text; v_nome text; v_cat text; v_url text; v_key text; v_prod_id text; v_prod text;
  v_titulo text; v_texto text; v_req bigint; v_pessoas int := 0; g record;
begin
  if not v_ativo and not p_forcar then return jsonb_build_object('ok',true,'motivo','desligado'); end if;
  if not p_forcar and (v_agora < v_hora or v_agora > v_hora + interval '2 hours') then
    return jsonb_build_object('ok',true,'motivo','fora_de_hora'); end if;
  if not p_forcar and exists (select 1 from public.loja_da_manha_envios where dia = v_hoje) then
    return jsonb_build_object('ok',true,'motivo','ja_enviado_hoje'); end if;

  select e.restaurant_id, e.nome, e.categoria into v_loja, v_nome, v_cat from public._ldm_escolher(v_hoje) e;
  if v_loja is null then return jsonb_build_object('ok',true,'motivo','sem_loja_aberta'); end if;
  v_nome := split_part(v_nome, ' - ', 1);
  select p.produto_id, p.produto_nome into v_prod_id, v_prod from public._rdd_prato(v_loja, v_hoje) p;
  v_titulo := case v_cat when 'pharmacy' then 'Bom dia! A ' || v_nome || ' leva-te a casa'
                         when 'supermarket' then 'Compras do ' || v_nome || ' sem sair de casa'
                         else v_nome || ' no Bora' end;
  v_texto := 'Hoje em destaque: ' || coalesce(v_prod, 'tudo o que precisas') || '. Pedes na app e nós levamos-to a casa.';

  perform public._promo_banner_do_dia(v_loja, v_titulo, coalesce(v_prod,'Pede já na app'), v_prod_id);

  select decrypted_secret into v_url from vault.decrypted_secrets where name='project_url' limit 1;
  select decrypted_secret into v_key from vault.decrypted_secrets where name='service_role_key' limit 1;
  if v_url is null or v_key is null then return jsonb_build_object('ok',false,'erro','segredos_em_falta'); end if;

  for g in
    with alvo as (
      select u.id as user_id from public.users u
       where public._checkin_e_cliente(u.id)
         and exists (select 1 from public.client_push_tokens t where t.user_id = u.id and t.active)
         and (not v_so_opt_in or coalesce(u.marketing_opt_in, false))
         and not exists (select 1 from public.loja_da_manha_pessoas x where x.dia = v_hoje and x.user_id = u.id)
    ), lotes as (select a.user_id, (row_number() over (order by a.user_id) - 1) / 150 as lote from alvo a)
    select array_agg(l.user_id) as ids from lotes l group by l.lote
  loop
    insert into public.loja_da_manha_pessoas (dia, user_id, restaurant_id)
    select v_hoje, x, v_loja from unnest(g.ids) as x on conflict do nothing;
    select net.http_post(url := v_url || '/functions/v1/push-clientes-alvo',
      headers := jsonb_build_object('Authorization','Bearer '||v_key,'Content-Type','application/json'),
      body := jsonb_build_object('user_ids',to_jsonb(g.ids),'title',v_titulo,'body',v_texto,
                                 'type','restaurante_do_dia','extra',jsonb_build_object('restaurant_id',v_loja)),
      timeout_milliseconds := 60000) into v_req;
    v_pessoas := v_pessoas + array_length(g.ids,1);
  end loop;

  insert into public.loja_da_manha_envios (dia, restaurant_id, loja_nome, categoria, produto_id, produto_nome, pessoas, pedido_http)
  values (v_hoje, v_loja, v_nome, v_cat, v_prod_id, v_prod, v_pessoas, v_req)
  on conflict (dia) do update set pessoas = public.loja_da_manha_envios.pessoas + excluded.pessoas;

  return jsonb_build_object('ok',true,'dia',v_hoje,'loja',v_nome,'categoria',v_cat,'pessoas',v_pessoas);
end; $function$;

CREATE OR REPLACE FUNCTION public._admin_broadcast_alvos(p_segment text, p_kind text DEFAULT 'admin'::text)
 RETURNS uuid[]
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_ids uuid[];
  v_marketing boolean := COALESCE(p_kind, 'admin') IN ('promo', 'cashback', 'referral');
BEGIN
  CASE p_segment
    WHEN 'all_clients' THEN
      SELECT array_agg(u.id) INTO v_ids FROM public.users u WHERE u.role = 'client';
    WHEN 'all_users' THEN
      SELECT array_agg(u.id) INTO v_ids FROM public.users u WHERE u.role IN ('client', 'partner');
    ELSE
      RAISE EXCEPTION 'invalid_segment: %', p_segment;
  END CASE;

  -- 2026-09-23 (D3): comunicação comercial só a quem deu opt-in separado.
  IF v_marketing AND v_ids IS NOT NULL THEN
    SELECT array_agg(x) INTO v_ids
      FROM unnest(v_ids) AS x
     WHERE EXISTS (SELECT 1 FROM public.users pu WHERE pu.id = x AND pu.marketing_opt_in);
  END IF;

  -- só contas que existem mesmo (guarda de órfãos, como antes)
  IF v_ids IS NOT NULL THEN
    SELECT array_agg(x) INTO v_ids
      FROM unnest(v_ids) AS x
     WHERE EXISTS (SELECT 1 FROM auth.users au WHERE au.id = x);
  END IF;

  RETURN COALESCE(v_ids, ARRAY[]::uuid[]);
END;
$function$;

CREATE OR REPLACE FUNCTION public._reativacao_candidatos()
 RETURNS TABLE(user_id uuid, ultimo_pedido_em timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_dias int := COALESCE((SELECT (value #>> '{}')::int FROM public.platform_settings WHERE key = 'reativacao_dias'), 14);
  v_intervalo int := COALESCE((SELECT (value #>> '{}')::int FROM public.platform_settings WHERE key = 'reativacao_intervalo_dias'), 30);
  v_opt_in boolean := COALESCE((SELECT (value #>> '{}')::boolean FROM public.platform_settings WHERE key = 'reativacao_so_opt_in'), true);
BEGIN
  RETURN QUERY
  WITH ult AS (
    SELECT o.user_id AS uid, max(o.created_at) AS u
      FROM public.orders o
     WHERE o.user_id IS NOT NULL
       AND COALESCE(o.is_test_order, false) = false
       AND o.status NOT IN ('cancelled', 'rejected')
     GROUP BY o.user_id
  )
  SELECT ult.uid, ult.u
    FROM ult
    JOIN public.users us ON us.id = ult.uid AND us.role = 'client'
   WHERE ult.u < now() - make_interval(days => v_dias)
     AND (NOT v_opt_in OR us.marketing_opt_in)
     AND EXISTS (SELECT 1 FROM public.client_push_tokens t WHERE t.user_id = ult.uid AND t.active)
     AND NOT EXISTS (SELECT 1 FROM public.reativacao_envios e
                      WHERE e.user_id = ult.uid
                        AND e.enviado_em > now() - make_interval(days => v_intervalo))
     AND NOT EXISTS (SELECT 1 FROM public.orders o2
                      WHERE o2.user_id = ult.uid
                        AND o2.status NOT IN ('delivered', 'cancelled', 'rejected'));
END;
$function$;

-- REDUZIDA (ver topo): devolve quem receberia o lembrete; as duas linhas trocadas pela
-- proposta estão aqui com o mesmo texto de produção.
CREATE OR REPLACE FUNCTION public.checkin_lembretes_processar()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_hoje      date := (now() AT TIME ZONE 'Europe/Lisbon')::date;
  v_so_opt_in boolean := COALESCE((SELECT (value #>> '{}')::boolean FROM public.platform_settings WHERE key = 'checkin_push_so_opt_in'), false);
  v_habitual  uuid[];
  v_antigo    uuid[];
BEGIN
  SELECT array_agg(b.user_id ORDER BY b.user_id) INTO v_habitual FROM (
        SELECT u.id AS user_id
          FROM public.users u
         WHERE public._checkin_e_cliente(u.id)
           AND EXISTS (SELECT 1 FROM public.client_push_tokens t WHERE t.user_id = u.id AND t.active)
           AND (NOT v_so_opt_in OR COALESCE(u.marketing_opt_in, false))
           AND NOT EXISTS (SELECT 1 FROM public.checkin_lembrete_prefs p WHERE p.user_id = u.id AND p.desligado)
           AND NOT EXISTS (SELECT 1 FROM public.checkin_lembretes_envios e WHERE e.user_id = u.id AND e.dia = v_hoje)
  ) b;
  SELECT array_agg(b.user_id ORDER BY b.user_id) INTO v_antigo FROM (
      SELECT u.id AS user_id
        FROM public.users u
       WHERE public._checkin_e_cliente(u.id)
         AND EXISTS (SELECT 1 FROM public.client_push_tokens t WHERE t.user_id = u.id AND t.active)
         AND (NOT v_so_opt_in OR COALESCE(u.marketing_opt_in, false))
         AND NOT EXISTS (SELECT 1 FROM public.checkin_lembrete_prefs p WHERE p.user_id = u.id AND p.desligado)
  ) b;
  RETURN jsonb_build_object('habitual', to_jsonb(v_habitual), 'antigo', to_jsonb(v_antigo));
END;
$function$;

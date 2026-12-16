-- Base de prova (PGlite, Postgres em memória) para a migração 20261216130000_entrega_propria_fluxo_avisos.
-- Papéis do Supabase (as políticas da migração referem-nos).
create role anon; create role authenticated; create role service_role;
-- Tabelas mínimas com as colunas que as funções usam; esquemas auth/vault/net/cron de brincar (o net.http_post
-- grava a chamada numa tabela em vez de chamar a Edge); e as definições de PRODUÇÃO (pg_get_functiondef,
-- 16/12/2026) das funções que a migração troca por replace() e dos gatilhos que importam ao fluxo.

create schema auth;
create table auth.users (id uuid primary key, email text);
create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('t.uid', true), '')::uuid $$;
create function auth.role() returns text language sql stable as $$ select 'postgres' $$;

create schema vault;
create table vault.decrypted_secrets (name text, decrypted_secret text);
insert into vault.decrypted_secrets values ('project_url', 'https://prova.supabase.co'), ('service_role_key', 'chave-de-prova');

create schema net;
create table public.net_chamadas (id serial primary key, url text, body jsonb);
create function net.http_post(url text, headers jsonb default '{}'::jsonb, body jsonb default '{}'::jsonb, timeout_milliseconds integer default 5000)
returns bigint language plpgsql as $$
declare v bigint; begin insert into public.net_chamadas(url, body) values (url, body) returning id into v; return v; end $$;

create schema cron;
create table cron.job (jobid serial primary key, jobname text, schedule text, command text, active boolean default true);
create function cron.schedule(p_name text, p_schedule text, p_command text) returns bigint language plpgsql as $$
declare v bigint; begin insert into cron.job(jobname, schedule, command) values (p_name, p_schedule, p_command) returning jobid into v; return v; end $$;

create table public.platform_settings (key text primary key, value jsonb);
create table public.users (id uuid primary key, name text, email text, phone text);
create table public.drivers (id uuid primary key, name text, user_id uuid);
create table public.restaurants (
  id text primary key, name text, address text, lat double precision, lng double precision,
  user_id uuid, user_ uuid, is_partner boolean default true, approval_status text default 'approved',
  is_active_admin boolean default true, entrega_propria boolean not null default false);
create table public.orders (
  id text primary key, user_id uuid, restaurant_id text, status text default 'created',
  service_type text default 'restaurant', is_partner_store boolean default true,
  scheduled_for timestamptz, created_at timestamptz default now(), status_updated_at timestamptz, accepted_at timestamptz,
  delivered_at timestamptz, payment_method text default 'cash', payment_status text default 'pending',
  assigned_driver_id text, driver_id uuid, current_driver_offer_id text, driver_offer_expires_at timestamptz,
  driver_lat double precision, driver_lng double precision,
  preassigned_driver_id text, customer_name text, client_phone text, dropoff_address text, dropoff_street text,
  dropoff_lat double precision, dropoff_lng double precision, items jsonb default '[]', total numeric, customer_total numeric,
  price numeric, cash_total_due numeric, customer_notes text, is_test_order boolean default false, vendor_name text,
  prep_time_minutes integer, ready_at_promised timestamptz);
create table public.order_lifecycle_errors (id serial primary key, order_id text, component text, error_message text, context jsonb, occurred_at timestamptz default now());
create table public.admin_audit_log (id serial primary key, admin_id uuid, admin_email text, action text, entity_type text, entity_id_text text, details jsonb);
create table public.porteiro_entrada (id serial primary key, created_at timestamptz default now(), origem text, nivel text, texto text);
create table public.encomendas_telefone (order_id text primary key, restaurant_id text, encomendado_em timestamptz, cancelado_em timestamptz, libertado_em timestamptz, encomendado_por uuid, encomendado_por_nome text);
create table public.despacho_chamadas (id serial primary key, order_id text);

-- auxiliares de brincar
create function public.is_admin() returns boolean language sql stable as $$ select auth.uid() = '33333333-3333-3333-3333-333333333333'::uuid $$;
create function public.is_demo_user(p uuid) returns boolean language sql as $$ select false $$;
create function public._service_role_key() returns text language sql as $$ select 'chave-de-prova' $$;
create function public._agendado_minutos_antes(p_id text) returns integer language sql as $$ select 30 $$;
create function public._partner_owns_order(p_order_id text, p_uid uuid) returns boolean language sql as $$
  select exists (select 1 from public.orders o join public.restaurants r on r.id = o.restaurant_id
                  where o.id = p_order_id and (r.user_id = p_uid or r.user_ = p_uid)) $$;
create function public.invoke_dispatch_engine() returns void language sql as $$ select null::void $$;
-- o despacho de verdade: fica registado quando um pedido chega a callingDriver
create function public.fn_dispatch_on_calling_driver() returns trigger language plpgsql as $$
begin
  if new.status = 'callingDriver' and (tg_op = 'INSERT' or old.status is distinct from 'callingDriver') then
    insert into public.despacho_chamadas(order_id) values (new.id);
  end if;
  return new;
end $$;
create trigger trg_dispatch_on_calling_driver after insert or update of status on public.orders for each row execute function public.fn_dispatch_on_calling_driver();
create function public._set_order_status_updated_at() returns trigger language plpgsql as $$ begin new.status_updated_at := now(); return new; end $$;
create trigger trg_set_order_status_updated_at before update of status on public.orders for each row execute function public._set_order_status_updated_at();

-- ───────────── definições de PRODUÇÃO (16/12/2026) ─────────────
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
CREATE TRIGGER trg_guard_order_driver_state BEFORE INSERT OR UPDATE OF status, driver_id, assigned_driver_id ON public.orders FOR EACH ROW EXECUTE FUNCTION _guard_order_driver_state();

CREATE OR REPLACE FUNCTION public.auto_confirm_cod_payment()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NEW.payment_method IN ('cash', 'mbway')
     AND COALESCE(NEW.payment_status, '') IS DISTINCT FROM 'paid'
  THEN
    NEW.payment_status := 'paid';
    RAISE NOTICE 'auto_confirm_cod_payment: order=% method=% payment_status=paid', NEW.id, NEW.payment_method;
  END IF;
  RETURN NEW;
END;
$function$;
CREATE TRIGGER orders_auto_confirm_cod BEFORE UPDATE OF status ON public.orders FOR EACH ROW WHEN (((new.status = 'delivered'::text) AND (old.status IS DISTINCT FROM 'delivered'::text) AND (new.payment_method = ANY (ARRAY['cash'::text, 'mbway'::text])))) EXECUTE FUNCTION auto_confirm_cod_payment();

CREATE OR REPLACE FUNCTION public.partner_mark_ready(p_order_id text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_order public.orders%ROWTYPE;
  v_rows integer;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'auth_required');
  END IF;
  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'order_not_found');
  END IF;
  IF NOT public._partner_owns_order(p_order_id, v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
  END IF;
  IF NOT COALESCE(v_order.is_partner_store, false)
     OR v_order.service_type <> 'restaurant' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'wrong_order_type');
  END IF;
  IF v_order.status IN ('callingDriver', 'driverAccepted', 'pickedUp', 'onTheWay', 'delivered') THEN
    RETURN jsonb_build_object('ok', true, 'status', v_order.status,
                              'idempotent', true);
  END IF;
  IF v_order.status <> 'preparing' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_status',
                              'status', v_order.status);
  END IF;
  IF COALESCE(v_order.payment_method, '') <> 'cash'
     AND v_order.payment_status NOT IN ('paid', 'authorized') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'payment_not_confirmed');
  END IF;
  PERFORM set_config('app.order_transition_source', 'partner_mark_ready', true);
  UPDATE public.orders SET status = 'callingDriver'
   WHERE id = p_order_id AND status = 'preparing';
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  IF v_rows <> 1 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'concurrent_transition');
  END IF;
  RETURN jsonb_build_object('ok', true, 'status', 'callingDriver');
END;
$function$;

-- Versão REDUZIDA (só o arranque, com a linha que a migração troca): a de produção cria o pedido inteiro.
CREATE OR REPLACE FUNCTION public.partner_chamar_estafeta(p_restaurant_id text, p_itens jsonb, p_nome_cliente text, p_telefone_cliente text, p_morada text, p_lat double precision DEFAULT NULL::double precision, p_lng double precision DEFAULT NULL::double precision, p_notas text DEFAULT NULL::text, p_distancia_km numeric DEFAULT NULL::numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  r public.restaurants%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'auth_required');
  END IF;
  SELECT * INTO r FROM public.restaurants WHERE id = p_restaurant_id;
  IF NOT FOUND OR NOT (r.user_id = auth.uid() OR r.user_ = auth.uid() OR public.is_admin()) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
  END IF;
  IF NOT COALESCE(r.is_partner, false) OR r.approval_status <> 'approved'
     OR NOT COALESCE(r.is_active_admin, true) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'loja_nao_parceira');
  END IF;
  RETURN jsonb_build_object('ok', true, 'prova', 'chegou ao fim do arranque');
END;
$function$;

CREATE OR REPLACE FUNCTION public.admin_chamar_estafeta_ja(p_order_id text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_nome text; v_n int; e public.encomendas_telefone; v_status text;
begin
  if not public.is_admin() then raise exception 'so_admin' using errcode = '42501'; end if;

  select * into e from public.encomendas_telefone where order_id = p_order_id for update;
  if e.order_id is null then return jsonb_build_object('ok', false, 'motivo', 'nao_e_encomenda_por_telefone'); end if;
  if e.cancelado_em is not null then return jsonb_build_object('ok', false, 'motivo', 'encomenda_cancelada'); end if;
  if e.libertado_em is not null then return jsonb_build_object('ok', false, 'motivo', 'estafeta_ja_chamado'); end if;

  select status into v_status from public.orders where id = p_order_id;
  if v_status is distinct from 'preparing' then
    return jsonb_build_object('ok', false, 'motivo', 'pedido_nao_esta_em_preparacao', 'estado', v_status);
  end if;

  select coalesce(u.name, u.email) into v_nome from public.users u where u.id = auth.uid();
  -- se ainda ninguém tinha carregado "Encomendado à loja", fica registado agora
  update public.encomendas_telefone
     set encomendado_em = coalesce(encomendado_em, now()),
         encomendado_por = coalesce(encomendado_por, auth.uid()),
         encomendado_por_nome = coalesce(encomendado_por_nome, v_nome)
   where order_id = p_order_id;

  perform set_config('app.phone_order_release', 'true', true);
  perform set_config('app.order_transition_source', 'admin_chamar_estafeta_ja', true);
  update public.orders set status = 'callingDriver' where id = p_order_id and status = 'preparing';
  get diagnostics v_n = row_count;
  perform set_config('app.phone_order_release', 'false', true);
  if v_n <> 1 then return jsonb_build_object('ok', false, 'motivo', 'nao_libertou'); end if;

  update public.encomendas_telefone set libertado_em = now() where order_id = p_order_id;

  insert into public.admin_audit_log (admin_id, admin_email, action, entity_type, entity_id_text, details)
  values (auth.uid(), (select email from auth.users where id = auth.uid()), 'chamar_estafeta_ja', 'order', p_order_id,
          jsonb_build_object('restaurant_id', e.restaurant_id, 'encomendado_em', e.encomendado_em,
                             'origem', 'painel: encomendas por telefone'));

  return jsonb_build_object('ok', true, 'chamado_as', to_char(now() at time zone 'Europe/Lisbon', 'HH24:MI'));
end $function$;

CREATE OR REPLACE FUNCTION public.agendados_nao_parceiros_despachar()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_o   record;
  v_n   integer := 0;
begin
  for v_o in
    select id, status
      from public.orders
     where status in ('created', 'preparing')
       and scheduled_for is not null
       and service_type in ('restaurant', 'storeShopping')
       and not (service_type = 'restaurant' and coalesce(is_partner_store, false))
       and assigned_driver_id is null
       and driver_id is null
       and (coalesce(payment_method, 'cash') = 'cash' or payment_status in ('paid', 'authorized'))
       and now() >= coalesce(ready_at_promised, scheduled_for)
                    - make_interval(mins => public._agendado_minutos_antes(id))
     order by scheduled_for
     limit 50
     for update skip locked
  loop
    begin
      perform set_config('app.order_transition_source', 'agendados_nao_parceiros_despachar', true);
      if v_o.status = 'created' then
        update public.orders set status = 'preparing' where id = v_o.id and status = 'created';
      end if;
      update public.orders set status = 'callingDriver' where id = v_o.id and status = 'preparing';
      v_n := v_n + 1;
    exception when others then
      insert into public.order_lifecycle_errors(order_id, component, error_message)
      values (v_o.id, 'agendados_nao_parceiros_despachar', sqlerrm);
    end;
  end loop;
  return v_n;
end;
$function$;

CREATE OR REPLACE FUNCTION public.fn_push_cliente_fase_pedido()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_key text; v_url text; v_driver text;
BEGIN
  IF NEW.status IS NOT DISTINCT FROM OLD.status THEN RETURN NEW; END IF;
  IF NEW.status NOT IN ('preparing','readyForPickup','driverAccepted','pickedUp','onTheWay','delivered') THEN RETURN NEW; END IF;
  IF NEW.user_id IS NULL THEN RETURN NEW; END IF;
  BEGIN
    IF public.is_demo_user(NEW.user_id) THEN RETURN NEW; END IF;
  EXCEPTION WHEN OTHERS THEN NULL; END;

  BEGIN
    v_key := nullif(public._service_role_key(), '');
    v_url := (SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = 'project_url' LIMIT 1);
    IF v_key IS NULL OR v_url IS NULL THEN
      RAISE NOTICE 'fn_push_cliente_fase_pedido: sem chave/url';
      RETURN NEW;
    END IF;
    SELECT d.name INTO v_driver FROM public.drivers d
     WHERE d.id = coalesce(NEW.assigned_driver_id, NEW.driver_id) LIMIT 1;
    PERFORM net.http_post(
      url     := v_url || '/functions/v1/notify-client',
      headers := jsonb_build_object('Content-Type','application/json','Authorization','Bearer ' || v_key),
      body    := jsonb_build_object(
        'clientId',   NEW.user_id::text,
        'orderId',    NEW.id::text,
        'status',     NEW.status,
        'type',       'order_status',
        'vendorName', coalesce(NEW.vendor_name, ''),
        'driverName', coalesce(v_driver, '')
      )
    );
  EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'fn_push_cliente_fase_pedido erro: %', sqlerrm;
  END;
  RETURN NEW;
END
$function$;
CREATE TRIGGER trg_push_cliente_fase_pedido AFTER UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION fn_push_cliente_fase_pedido();

create table public.avisos_in_app (id serial primary key, user_id uuid, kind text, title text, body text, related_id text);
create function public._push_in_app_notification(p_user_id uuid, p_kind text, p_title text, p_body text default null, p_related_id text default null) returns uuid language plpgsql as $$
begin insert into public.avisos_in_app(user_id, kind, title, body, related_id) values (p_user_id, p_kind, p_title, p_body, p_related_id); return gen_random_uuid(); end $$;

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

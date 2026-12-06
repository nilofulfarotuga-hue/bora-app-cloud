-- B22 · base de brincar para a prova LOCAL (Postgres 16 do contentor).
-- Só o que a PROPOSTA usa de produção, lido por SELECT a 06/12/2026 em
-- information_schema.columns / pg_constraint / pg_policies / pg_get_functiondef
-- (projeto ojykpzwqrtusfeakzrna):
--   restaurants(id text, user_ uuid, user_id uuid, name, is_partner, partner_extra_commission_*)
--   orders(... só as colunas que o acerto e o gatilho leem)
--   ledger_entries (igual: check de type com 'cartao_fidelidade', ux_ledger_idempotency)
--   partner_weekly_settlements (igual, com cartao_fidelidade_total)
--   pedidos_prescricao (só as colunas que o acerto lê)
--   in_app_notifications (igual + políticas de produção)
--   platform_settings(key, value jsonb, description, category, ...)
--   compute_partner_weekly_settlement: CÓPIA TAL E QUAL da produção
--     (md5 de pg_get_functiondef cb2ccd124d2f9c090d017e8cc5ee2d36 a 06/12/2026).
--   driver_settlement_week_bounds, pedido_parceiro_chamou, _comissao_extra_pct,
--   _is_admin, is_admin: iguais às de produção (sem a lista de emails pessoais).
-- NÃO é para aplicar em lado nenhum além da base descartável da prova.

do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin bypassrls; end if;
end $$;

create extension if not exists pgcrypto;
-- Como no Supabase: tabelas novas no public dão tudo a anon/authenticated/service_role
-- e funções novas dão EXECUTE a public (por isso a PROPOSTA tem de tirar à mão).
alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
create schema auth;
grant usage on schema public, auth to anon, authenticated, service_role;

create table auth.users (id uuid primary key, email text, raw_app_meta_data jsonb default '{}'::jsonb);
insert into auth.users (id, email, raw_app_meta_data) values
  ('00000000-0000-0000-0000-00000000000a', 'admin@prova.local', '{"role":"admin"}'),
  ('00000000-0000-0000-0000-0000000000d1', 'dono@prova.local', '{}'),
  ('00000000-0000-0000-0000-0000000000d2', 'outro-dono@prova.local', '{}'),
  ('00000000-0000-0000-0000-0000000000c1', 'cliente1@prova.local', '{}'),
  ('00000000-0000-0000-0000-0000000000c2', 'cliente2@prova.local', '{}'),
  ('00000000-0000-0000-0000-0000000000c3', 'cliente-de-outra-loja@prova.local', '{}');

create function auth.uid() returns uuid language sql stable as $$
  select coalesce(nullif(current_setting('request.jwt.claim.sub', true), ''),
    (nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub'))::uuid
$$;
create function auth.role() returns text language sql stable as $$
  select coalesce(nullif(current_setting('request.jwt.claim.role', true), ''),
    (nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'role'))::text
$$;
grant execute on function auth.uid(), auth.role() to anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.is_admin()
 RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $function$
DECLARE
  v_uid UUID := auth.uid();
BEGIN
  IF v_uid IS NULL THEN RETURN false; END IF;
  RETURN EXISTS (SELECT 1 FROM auth.users WHERE id = v_uid
     AND COALESCE(raw_app_meta_data->>'role','') = 'admin');
END;
$function$;

CREATE OR REPLACE FUNCTION public._is_admin(p_uid uuid DEFAULT auth.uid())
 RETURNS boolean LANGUAGE plpgsql STABLE SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF p_uid IS NULL THEN RETURN false; END IF;
  RETURN EXISTS (SELECT 1 FROM auth.users WHERE id = p_uid AND raw_app_meta_data->>'role' = 'admin');
END;
$function$;

create table public.platform_settings (
  key text primary key, value jsonb, description text, category text,
  updated_at timestamptz default now(), updated_by uuid, is_secret boolean default false);

create table public.restaurants (
  id text primary key default gen_random_uuid()::text,
  user_ uuid, user_id uuid, name text, is_partner boolean,
  partner_extra_commission_pct numeric, partner_extra_commission_starts_at timestamptz);
insert into public.restaurants (id, user_, user_id, name, is_partner) values
  ('loja-1', '00000000-0000-0000-0000-0000000000d1', null, 'Tasca da Prova', true),
  ('loja-2', null, '00000000-0000-0000-0000-0000000000d2', 'Pizzaria do Lado', true);

create table public.orders (
  id text primary key default gen_random_uuid()::text,
  created_at timestamptz default now(),
  user_id uuid, status text, price numeric, payment_method text,
  payment_status text default 'pending', is_partner_store boolean default false,
  order_type text, customer_name text, subtotal numeric default 0, total numeric,
  final_total numeric, partner_commission_visible numeric default 0,
  is_purchase_finalized boolean default false, final_purchase_value double precision,
  takeaway_picked_up_at timestamptz, restaurant_id text, delivered_at timestamptz,
  is_test_order boolean default false, menu_credit_applied_cents integer default 0);

create table public.ledger_entries (
  id uuid primary key default gen_random_uuid(),
  user_id text not null, user_type text not null, order_id uuid,
  amount numeric not null, type text not null, reference text not null,
  created_at timestamptz not null default now(),
  constraint ledger_entries_amount_check check (amount <> 0),
  constraint ledger_entries_type_check check (type = any (array['earning','cash_adjustment','commission','payout','deposit_volta','embalagem','cartao_fidelidade'])),
  constraint ledger_entries_user_type_check check (user_type = any (array['driver','restaurant','platform'])),
  constraint ux_ledger_idempotency unique nulls not distinct (order_id, user_id, type, reference));

create table public.partner_weekly_settlements (
  id uuid primary key default gen_random_uuid(), partner_id text,
  week_start_at timestamptz, week_end_at timestamptz, total_orders integer default 0,
  gross_sales numeric default 0, commission_total numeric default 0, partner_share numeric default 0,
  cash_kept_by_partner numeric default 0, net_balance numeric default 0, direction text default 'zero',
  status text default 'pending', payment_reference text, notes text, paid_at timestamptz, paid_by uuid,
  created_at timestamptz default now(), deposit_volta_total numeric default 0,
  pago_em_mao_na_recolha numeric default 0, comissao_extra numeric default 0,
  comissao_extra_receitas numeric default 0, embalagem_total numeric default 0,
  cartao_fidelidade_total numeric not null default 0,
  unique (partner_id, week_start_at));

create table public.pedidos_prescricao (
  id uuid primary key default gen_random_uuid(), created_at timestamptz default now(),
  restaurant_id text, estado text, valor_medicamentos_cents integer, is_demo boolean,
  entregue_em timestamptz);

create table public.in_app_notifications (
  id uuid primary key default gen_random_uuid(), user_id uuid, kind text, title text,
  body text, related_id text, read_at timestamptz, created_at timestamptz default now());
alter table public.in_app_notifications enable row level security;
create policy in_app_notif_own_select on public.in_app_notifications for select using (user_id = auth.uid());
create policy in_app_notif_own_update on public.in_app_notifications for update using (user_id = auth.uid());

CREATE OR REPLACE FUNCTION public._comissao_extra_pct(p_restaurant_id text, p_em timestamp with time zone)
 RETURNS numeric LANGUAGE sql STABLE SET search_path TO 'public'
AS $function$
  SELECT COALESCE((SELECT r.partner_extra_commission_pct
                     FROM public.restaurants r
                    WHERE r.id = p_restaurant_id
                      AND r.partner_extra_commission_pct IS NOT NULL
                      AND r.partner_extra_commission_starts_at IS NOT NULL
                      AND p_em >= r.partner_extra_commission_starts_at), 0);
$function$;

CREATE OR REPLACE FUNCTION public.driver_settlement_week_bounds(p_anchor timestamp with time zone)
 RETURNS TABLE(week_start timestamp with time zone, week_end timestamp with time zone)
 LANGUAGE plpgsql SET search_path TO 'public', 'pg_temp'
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

-- Cópia tal e qual da produção (06/12/2026, md5 cb2ccd124d2f9c090d017e8cc5ee2d36).
CREATE OR REPLACE FUNCTION public.compute_partner_weekly_settlement(p_partner_id text, p_week_start timestamp with time zone DEFAULT NULL::timestamp with time zone, p_persist boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_caller uuid := auth.uid();
  v_bounds record;
  v_total_orders int := 0;
  v_gross numeric := 0;
  v_share numeric := 0;
  v_cash_partner numeric := 0;
  v_pago_recolha numeric := 0; -- 10/11/2026 pagar-na-loja: estafeta pagou a loja em mao na recolha
  v_commission numeric := 0;
  v_net numeric := 0;
  v_deposit numeric := 0;   -- 09/11/2026 Volta
  v_embalagem numeric := 0; -- 23/11/2026 embalagem da loja
  v_fidelidade numeric := 0; -- 05/12/2026 cartão de fidelidade: prémios que a loja paga (negativo)
  v_extra numeric := 0;     -- 14/11/2026 farmacias: comissao extra das vendas na app depois da data de inicio
  v_receitas numeric := 0;  -- 14/11/2026 farmacias: valor dos medicamentos das receitas/pedidos especiais entregues
  v_extra_receitas numeric := 0;
  v_direction text;
  v_id uuid;
BEGIN
  IF v_caller IS NOT NULL AND NOT public._is_admin(v_caller) THEN
    IF NOT EXISTS (SELECT 1 FROM public.restaurants r
                    WHERE r.id = p_partner_id
                      AND COALESCE(r.user_id, r.user_) = v_caller) THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
  END IF;

  SELECT * INTO v_bounds FROM public.driver_settlement_week_bounds(
    COALESCE(p_week_start, now())
  );

  SELECT
    COUNT(*),
    COALESCE(SUM(COALESCE(o.subtotal, 0) + CASE WHEN public.pedido_parceiro_chamou(o.is_partner_store, o.order_type, o.user_id) THEN COALESCE(o.partner_commission_visible, 0) ELSE 0 END), 0),
    COALESCE(SUM(ls.share), 0),
    COALESCE(SUM(CASE WHEN o.payment_method = 'cash'
                       AND (o.takeaway_picked_up_at IS NOT NULL OR public.pedido_parceiro_chamou(o.is_partner_store, o.order_type, o.user_id))
                  THEN COALESCE(o.final_total, o.total, o.price, 0)
                  ELSE 0 END), 0),
    -- 10/11/2026 pagar-na-loja: pedido de app a dinheiro em loja parceira em que o estafeta
    -- pagou a loja na recolha. A loja ja recebeu este valor em mao.
    COALESCE(SUM(CASE WHEN o.payment_method = 'cash'
                       AND COALESCE(o.is_partner_store, false)
                       AND COALESCE(o.is_purchase_finalized, false)
                       AND o.takeaway_picked_up_at IS NULL
                       AND NOT public.pedido_parceiro_chamou(o.is_partner_store, o.order_type, o.user_id)
                  THEN COALESCE(o.final_purchase_value, 0)
                  ELSE 0 END), 0),
    -- 14/11/2026 farmacias (AUTORIZO do Danilo): comissao extra (ex.: 10 %) sobre a parte da loja, so nos
    -- pedidos criados a partir de restaurants.partner_extra_commission_starts_at. Lojas sem % ou sem data: 0.
    COALESCE(ROUND(SUM(COALESCE(ls.share, 0) * public._comissao_extra_pct(o.restaurant_id, o.created_at)), 2), 0)
  INTO v_total_orders, v_gross, v_share, v_cash_partner, v_pago_recolha, v_extra
  FROM public.orders o
  LEFT JOIN LATERAL (
    SELECT SUM(le.amount) AS share
    FROM public.ledger_entries le
    WHERE le.order_id::text = o.id
      AND le.user_type = 'restaurant'
      AND le.type = 'earning'
  ) ls ON true
  WHERE o.restaurant_id = p_partner_id
    AND o.status = 'delivered'
    AND o.delivered_at >= v_bounds.week_start
    AND o.delivered_at <= v_bounds.week_end;

  v_cash_partner := ROUND(v_cash_partner + v_pago_recolha, 2);
  -- A comissao extra sai da parte da loja (a loja ja recebeu ou vai receber 100 %; fica a dever a diferenca).
  v_share := ROUND(v_share - v_extra, 2);
  v_commission := ROUND(v_gross - v_share, 2);

  -- 14/11/2026 farmacias: receitas e pedidos especiais (Favor) entregues na semana. O estafeta paga os
  -- medicamentos na farmacia (a farmacia ja recebeu); depois da data de inicio a farmacia deve os 10 %.
  SELECT COALESCE(ROUND(SUM(COALESCE(pp.valor_medicamentos_cents, 0)) / 100.0, 2), 0),
         COALESCE(ROUND(SUM(COALESCE(pp.valor_medicamentos_cents, 0) / 100.0
                            * public._comissao_extra_pct(pp.restaurant_id, pp.created_at)), 2), 0)
    INTO v_receitas, v_extra_receitas
    FROM public.pedidos_prescricao pp
   WHERE pp.restaurant_id = p_partner_id
     AND pp.estado = 'entregue'
     AND NOT COALESCE(pp.is_demo, false)
     AND pp.entregue_em >= v_bounds.week_start
     AND pp.entregue_em <= v_bounds.week_end;
  v_commission := ROUND(v_commission + v_extra_receitas, 2);

  -- 09/11/2026 Volta: depositos dos pedidos da semana, 100 % do parceiro, a parte da comissao.
  SELECT COALESCE(SUM(le.amount), 0) INTO v_deposit
    FROM public.ledger_entries le
    JOIN public.orders o ON o.id = le.order_id::text
   WHERE le.user_type = 'restaurant' AND le.type = 'deposit_volta'
     AND o.restaurant_id = p_partner_id
     AND o.status = 'delivered'
     AND o.delivered_at >= v_bounds.week_start
     AND o.delivered_at <= v_bounds.week_end;
  -- 23/11/2026 embalagem da loja: 100 % da loja, à parte da comissão.
  SELECT COALESCE(SUM(le.amount), 0) INTO v_embalagem
    FROM public.ledger_entries le
    JOIN public.orders o ON o.id = le.order_id::text
   WHERE le.user_type = 'restaurant' AND le.type = 'embalagem'
     AND o.restaurant_id = p_partner_id
     AND o.status = 'delivered'
     AND o.delivered_at >= v_bounds.week_start
     AND o.delivered_at <= v_bounds.week_end;
  -- 05/12/2026 cartão de fidelidade (AUTORIZO 09:18): o prémio descontado ao cliente sai da parte da loja.
  SELECT COALESCE(SUM(le.amount), 0) INTO v_fidelidade
    FROM public.ledger_entries le
    JOIN public.orders o ON o.id = le.order_id::text
   WHERE le.user_type = 'restaurant' AND le.type = 'cartao_fidelidade'
     AND o.restaurant_id = p_partner_id
     AND o.status = 'delivered'
     AND o.delivered_at >= v_bounds.week_start
     AND o.delivered_at <= v_bounds.week_end;
  v_net := ROUND(v_share + v_deposit + v_embalagem + v_fidelidade - v_cash_partner - v_extra_receitas, 2);
  v_direction := CASE
    WHEN v_net > 0 THEN 'bora_pays_partner'
    WHEN v_net < 0 THEN 'partner_pays_bora'
    ELSE 'zero'
  END;

  IF p_persist THEN
    INSERT INTO public.partner_weekly_settlements (
      partner_id, week_start_at, week_end_at,
      total_orders, gross_sales, commission_total, partner_share,
      cash_kept_by_partner, net_balance, direction, status, deposit_volta_total,
      pago_em_mao_na_recolha, comissao_extra, comissao_extra_receitas, embalagem_total, cartao_fidelidade_total
    ) VALUES (
      p_partner_id, v_bounds.week_start, v_bounds.week_end,
      v_total_orders, v_gross, v_commission, v_share,
      v_cash_partner, v_net, v_direction, 'pending', v_deposit,
      v_pago_recolha, v_extra, v_extra_receitas, v_embalagem, v_fidelidade
    )
    ON CONFLICT (partner_id, week_start_at) DO UPDATE SET
      total_orders            = EXCLUDED.total_orders,
      gross_sales             = EXCLUDED.gross_sales,
      commission_total        = EXCLUDED.commission_total,
      partner_share           = EXCLUDED.partner_share,
      cash_kept_by_partner    = EXCLUDED.cash_kept_by_partner,
      net_balance             = EXCLUDED.net_balance,
      deposit_volta_total     = EXCLUDED.deposit_volta_total,
      pago_em_mao_na_recolha  = EXCLUDED.pago_em_mao_na_recolha,
      comissao_extra          = EXCLUDED.comissao_extra,
      comissao_extra_receitas = EXCLUDED.comissao_extra_receitas,
      embalagem_total         = EXCLUDED.embalagem_total,
      cartao_fidelidade_total = EXCLUDED.cartao_fidelidade_total,
      direction               = EXCLUDED.direction
    WHERE public.partner_weekly_settlements.status NOT IN ('paid','received')
    RETURNING id INTO v_id;
  END IF;

  RETURN jsonb_build_object(
    'partner_id', p_partner_id,
    'week_start', v_bounds.week_start,
    'week_end', v_bounds.week_end,
    'total_orders', v_total_orders,
    'gross_sales', v_gross,
    'commission_total', v_commission,
    'comissao_extra', v_extra,
    'receitas_valor', v_receitas,
    'comissao_extra_receitas', v_extra_receitas,
    'partner_share', v_share,
    'cash_kept_by_partner', v_cash_partner,
    'pago_em_mao_na_recolha', v_pago_recolha,
    'net_balance', v_net,
    'deposit_volta_total', v_deposit,
    'embalagem_total', v_embalagem,
    'cartao_fidelidade_total', v_fidelidade,
    'direction', v_direction,
    'settlement_id', v_id,
    'persisted', p_persist
  );
END;
$function$;

-- Pedidos de brincar: dois clientes já compraram na loja-1 (entregues), um só na loja-2,
-- e um pedido cancelado na loja-1 (não conta como "já comprou").
insert into public.orders (id, user_id, status, restaurant_id, is_partner_store, order_type,
  payment_method, payment_status, customer_name, subtotal, total, delivered_at, created_at) values
  ('11111111-1111-1111-1111-000000000001', '00000000-0000-0000-0000-0000000000c1', 'delivered', 'loja-1', true, 'partnerRestaurant',
   'card', 'paid', 'Ana Prova', 12.00, 15.00, now() - interval '2 days', now() - interval '2 days'),
  ('11111111-1111-1111-1111-000000000002', '00000000-0000-0000-0000-0000000000c2', 'delivered', 'loja-1', true, 'partnerRestaurant',
   'card', 'paid', 'Bruno Prova', 20.00, 24.00, now() - interval '20 days', now() - interval '20 days'),
  ('11111111-1111-1111-1111-000000000003', '00000000-0000-0000-0000-0000000000c3', 'delivered', 'loja-2', true, 'partnerRestaurant',
   'card', 'paid', 'Carla Outra', 9.00, 11.00, now() - interval '1 day', now() - interval '1 day'),
  ('11111111-1111-1111-1111-000000000004', '00000000-0000-0000-0000-0000000000c1', 'cancelled', 'loja-1', true, 'partnerRestaurant',
   'card', 'refunded', 'Ana Prova', 8.00, 10.00, null, now() - interval '3 days');

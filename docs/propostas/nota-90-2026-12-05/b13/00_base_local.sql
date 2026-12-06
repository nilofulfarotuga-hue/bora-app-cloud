-- B13 · base de brincar para a prova LOCAL (Postgres 16 do contentor).
-- Copia, à mão, só o que a PROPOSTA usa de produção (lido por SELECT a 05/12/2026):
-- colunas de restaurants/products/product_option_groups/product_option_items/orders/
-- platform_settings/partner_status_override e as funções is_admin, is_conta_convidado,
-- log_admin_action (as duas assinaturas), _promotions_enabled, product_promo_active,
-- product_promocao_ativa e order_line_options_extras (estas quatro tal como estão em
-- produção). is_partner_open e lojas_escondidas_para_mim são versões curtas com o
-- mesmo contrato (ver nota em cada uma).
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
  raw_app_meta_data jsonb default '{}'::jsonb,
  is_anonymous boolean not null default false);

create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
$$;

-- em produção o Supabase dá EXECUTE a anon/authenticated em todas as funções novas do
-- esquema public; a base de brincar faz o mesmo, para a prova mostrar que a PROPOSTA
-- fecha o que tem de fechar.
alter default privileges in schema public grant execute on functions to anon, authenticated, service_role;
alter default privileges in schema public grant all on tables to anon, authenticated, service_role;

create function public.is_admin() returns boolean
language plpgsql stable security definer set search_path to 'public' as $$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null then return false; end if;
  return exists (select 1 from auth.users
                  where id = v_uid and coalesce(raw_app_meta_data->>'role','') = 'admin');
end $$;

create function public.is_conta_convidado() returns boolean
language sql stable security definer set search_path to 'public', 'auth' as $$
  select exists (
    select 1 from auth.users u
    where u.id = auth.uid() and lower(u.email) = 'guest@bora.com'
  );
$$;

create table public.admin_audit_log (
  id bigserial primary key, admin_id uuid, action text, entity_type text,
  entity_id_text text, details jsonb, created_at timestamptz default now());
alter table public.admin_audit_log enable row level security;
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

create table public.platform_settings (
  key text primary key, value jsonb not null, description text, category text,
  updated_at timestamptz not null default now(), updated_by uuid, is_secret boolean not null default false);
alter table public.platform_settings enable row level security;
insert into public.platform_settings (key, value, description, category) values
  ('non_partner_markup_pct', '0.15'::jsonb, 'markup não parceiro', 'pricing'),
  ('promotions_enabled', 'true'::jsonb, 'promoções', 'cliente');

create table public.restaurants (
  id text primary key, name text, user_id uuid, is_partner boolean,
  approval_status text, coming_soon boolean, so_lista_permissao boolean default false,
  business_hours jsonb);
alter table public.restaurants enable row level security;

create table public.partner_status_override (
  id uuid primary key default gen_random_uuid(), restaurant_id text, forced_state text,
  reason text, starts_at timestamptz default now(), ends_at timestamptz,
  set_by_admin uuid, created_at timestamptz default now());
alter table public.partner_status_override enable row level security;

-- Versão curta de is_partner_open com o mesmo contrato (jsonb com is_open): em produção
-- a função também lê o horário da semana; aqui chega o fecho/abertura forçados, que é
-- como a prova fecha a loja a meio.
create function public.is_partner_open(p_restaurant_id text, p_at timestamptz default now())
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare v_override record;
begin
  select forced_state, ends_at, reason into v_override
    from public.partner_status_override
   where restaurant_id = p_restaurant_id and starts_at <= p_at
     and (ends_at is null or ends_at > p_at)
   order by starts_at desc limit 1;
  if found then
    return jsonb_build_object('is_open', v_override.forced_state = 'open', 'override_active', true);
  end if;
  return jsonb_build_object('is_open', true, 'override_active', false, 'note', 'no_hours_configured');
end $$;

-- Versão curta de lojas_escondidas_para_mim (mesmo contrato: text[]): as lojas
-- so_lista_permissao ficam escondidas para toda a gente menos o admin.
create function public.lojas_escondidas_para_mim() returns text[]
language sql stable security definer set search_path to 'public' as $$
  select coalesce(array_agg(r.id), '{}'::text[]) from public.restaurants r
   where coalesce(r.so_lista_permissao, false) and not public.is_admin();
$$;

create table public.products (
  id text primary key, created_at timestamptz not null default now(), restaurant_id text,
  name text, is_available boolean, price numeric, discount_price double precision,
  discount_enabled boolean not null default true, discount_starts_at timestamptz,
  discount_ends_at timestamptz, sold_by_weight boolean not null default false,
  esgotado_ate timestamptz, age_restricted boolean not null default false,
  variable_weight boolean not null default false, deposit_units integer not null default 0);
alter table public.products enable row level security;

create table public.product_option_groups (
  id text primary key, product_id text not null, name text not null, description text,
  is_required boolean not null default false, min_choices integer not null default 0,
  max_choices integer not null default 1, sort_order integer not null default 0,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now());
create table public.product_option_items (
  id text primary key, group_id text not null, name text not null,
  price_add numeric not null default 0, is_available boolean not null default true,
  sort_order integer not null default 0, created_at timestamptz not null default now(),
  deposit_units integer not null default 0);
alter table public.product_option_groups enable row level security;
alter table public.product_option_items enable row level security;

create table public.orders (
  id text primary key, created_at timestamptz default now(), user_id uuid, status text,
  restaurant_id text, vendor_name text, payment_status text, items jsonb, total numeric,
  customer_notes text, is_test_order boolean default false);
alter table public.orders enable row level security;

-- ── tal como em produção (pg_get_functiondef lido a 05/12/2026) ─────────────────────
create function public._promotions_enabled() returns boolean
language sql stable security definer set search_path to 'public' as $function$
  select coalesce((select (s.value #>> '{}') = 'true' from public.platform_settings s where s.key = 'promotions_enabled'), false);
$function$;

create function public.product_promo_active(p_price numeric, p_discount numeric, p_enabled boolean, p_starts timestamp with time zone, p_ends timestamp with time zone, p_at timestamp with time zone default now())
returns boolean language sql immutable parallel safe set search_path to 'public', 'pg_temp' as $function$
  select coalesce(
    p_price is not null and p_discount is not null and p_discount > 0 and p_discount < p_price
    and coalesce(p_enabled, true) and p_starts is not null and p_starts <= p_at
    and (p_ends is null or p_at < p_ends), false);
$function$;

create function public.product_promocao_ativa(p_product_id text) returns boolean
language sql stable security definer set search_path to 'public' as $function$
  select public._promotions_enabled()
     and exists (select 1 from public.products p
                  where p.id = p_product_id and not coalesce(p.sold_by_weight, false)
                    and public.product_promo_active(p.price::numeric, p.discount_price::numeric, p.discount_enabled,
                                                    p.discount_starts_at, p.discount_ends_at, now()));
$function$;

create function public.order_line_options_extras(p_product_id text, p_selected_options jsonb)
returns table(extras_total numeric, options_priced jsonb)
language sql stable set search_path to 'public' as $function$
  WITH sel AS (
    SELECT g.value->>'group' AS group_name,
           it.item_name
    FROM jsonb_array_elements(COALESCE(p_selected_options, '[]'::jsonb)) g
    CROSS JOIN LATERAL jsonb_array_elements_text(COALESCE(g.value->'items', '[]'::jsonb)) it(item_name)
  ),
  matched AS (
    -- MIN + FILTER: nunca cobra a mais (nome duplicado no grupo → o mais barato;
    -- item indisponível ou sem match → 0).
    SELECT s.group_name, s.item_name,
           COALESCE(MIN(poi.price_add) FILTER (WHERE poi.is_available), 0) AS price_add
    FROM sel s
    LEFT JOIN product_option_groups pog
      ON pog.product_id = p_product_id
     AND pog.name = s.group_name
    LEFT JOIN product_option_items poi
      ON poi.group_id = pog.id
     AND poi.name = s.item_name
    GROUP BY s.group_name, s.item_name
  ),
  grouped AS (
    SELECT group_name,
           jsonb_agg(jsonb_build_object('name', item_name, 'price_add', price_add)) AS items_priced,
           SUM(price_add) AS group_total
    FROM matched
    GROUP BY group_name
  )
  SELECT COALESCE((SELECT SUM(group_total) FROM grouped), 0)::NUMERIC,
         COALESCE((SELECT jsonb_agg(jsonb_build_object('group', group_name, 'items', items_priced)) FROM grouped), '[]'::jsonb);
$function$;

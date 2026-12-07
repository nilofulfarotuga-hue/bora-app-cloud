-- B33 · base de brincar para a prova LOCAL (Postgres 16 do contentor). NUNCA aplicar noutro lado.
-- Copia, à mão, só o que as PROPOSTAS do B33 usam de produção (lido por SELECT a 06/12/2026):
-- colunas de restaurants / products / product_option_groups / platform_settings / admin_audit_log,
-- o índice trigram de products.search_normalized e CÓPIAS FIÉIS (pg_get_functiondef) de
-- f_unaccent, is_admin (sem a lista de emails do dono), product_promo_active, _promotions_enabled,
-- product_promocao_ativa e loja_produto_json. is_demo_restaurant simplificada (só o id de demonstração).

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
create schema if not exists extensions;
grant usage on schema public, auth, extensions to anon, authenticated, service_role;
create extension if not exists unaccent schema extensions;
create extension if not exists pg_trgm schema extensions;

create table auth.users (id uuid primary key, email text, raw_app_meta_data jsonb default '{}'::jsonb);
create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
$$;
grant execute on all functions in schema auth to anon, authenticated, service_role;

create table public.platform_settings (
  key text primary key, value jsonb not null, description text, category text,
  updated_at timestamptz default now(), updated_by uuid, is_secret boolean not null default false);
insert into public.platform_settings (key, value, category) values
  ('promotions_enabled', 'true'::jsonb, 'promocoes'),
  ('claude_robos', '{"ligado": true, "edge-amigo": {"nome": "Amigo Bora", "usar": true, "modelo": "claude-sonnet-5-5", "prioridade": 1}}'::jsonb, 'ia');

create table public.admin_audit_log (
  id uuid primary key default gen_random_uuid(), admin_id uuid, admin_email text, action text,
  entity_type text, entity_id uuid, details jsonb, ip_address text,
  created_at timestamptz default now(), entity_id_text text);

create table public.restaurants (
  id text primary key, name text, is_partner boolean, category text, lat double precision,
  lng double precision, is_online boolean, is_active_admin boolean, approval_status text,
  coming_soon boolean, so_lista_permissao boolean, pausa_ate timestamptz, email text,
  user_id uuid, user_ uuid);

create table public.products (
  id text primary key, restaurant_id text, name text, description text, photo_url text,
  is_available boolean, price numeric, category text, price_low numeric, is_popular boolean,
  is_on_sale boolean, discount_price double precision, category_root text, search_normalized text,
  allergens text[], partner_shelf_price numeric, sold_by_weight boolean, shelf_price_per_kg numeric,
  esgotado_ate timestamptz, age_restricted boolean, variable_weight boolean, diet_tags text[],
  discount_starts_at timestamptz, discount_ends_at timestamptz, discount_enabled boolean,
  deposit_units integer, sort_order integer);
create index products_search_trgm_idx on public.products using gin (search_normalized extensions.gin_trgm_ops);

create table public.product_option_groups (id uuid primary key default gen_random_uuid(), product_id text, name text);

-- Cópias fiéis de produção ------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.f_unaccent(p text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE PARALLEL SAFE STRICT
 SET search_path TO 'public', 'extensions'
AS $function$
  select lower(extensions.unaccent('extensions.unaccent'::regdictionary, p));
$function$;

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
      AND COALESCE(raw_app_meta_data->>'role','') = 'admin'
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.is_demo_restaurant(p_restaurant_id text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT COALESCE(p_restaurant_id = 'demo-parceiro-loja', false)
$function$;

CREATE OR REPLACE FUNCTION public.product_promo_active(p_price numeric, p_discount numeric, p_enabled boolean, p_starts timestamp with time zone, p_ends timestamp with time zone, p_at timestamp with time zone DEFAULT now())
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE PARALLEL SAFE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select coalesce(
    p_price is not null and p_discount is not null and p_discount > 0 and p_discount < p_price
    and coalesce(p_enabled, true) and p_starts is not null and p_starts <= p_at
    and (p_ends is null or p_at < p_ends), false);
$function$;

CREATE OR REPLACE FUNCTION public._promotions_enabled()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce((select (s.value #>> '{}') = 'true' from public.platform_settings s where s.key = 'promotions_enabled'), false);
$function$;

CREATE OR REPLACE FUNCTION public.product_promocao_ativa(p_product_id text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select public._promotions_enabled()
     and exists (select 1 from public.products p
                  where p.id = p_product_id and not coalesce(p.sold_by_weight, false)
                    and public.product_promo_active(p.price::numeric, p.discount_price::numeric, p.discount_enabled,
                                                    p.discount_starts_at, p.discount_ends_at, now()));
$function$;

create or replace function public.loja_produto_json(p public.products)
returns jsonb
language sql
stable
as $$
  select jsonb_build_object(
    'id', p.id, 'restaurant_id', p.restaurant_id, 'name', p.name,
    'description', p.description, 'price', p.price, 'price_low', p.price_low,
    'partner_shelf_price', p.partner_shelf_price, 'photo_url', p.photo_url,
    'is_available', p.is_available, 'category', p.category,
    'category_root', p.category_root, 'is_popular', p.is_popular,
    'is_on_sale', p.is_on_sale, 'discount_price', p.discount_price,
    'allergens', p.allergens, 'sold_by_weight', p.sold_by_weight,
    'shelf_price_per_kg', p.shelf_price_per_kg, 'diet_tags', p.diet_tags,
    'variable_weight', p.variable_weight, 'deposit_units', p.deposit_units,
    'sort_order', p.sort_order)
$$;

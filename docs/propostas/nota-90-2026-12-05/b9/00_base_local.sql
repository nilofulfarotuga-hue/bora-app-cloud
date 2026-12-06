-- B9 · base de brincar para a prova LOCAL (Postgres 16 do contentor).
-- Copia, à mão, só o que a PROPOSTA usa de produção (lido por SELECT a
-- 05/12/2026): colunas de restaurants/orders/products/product_option_groups/
-- platform_settings e as funções is_admin, is_demo_restaurant, is_demo_order,
-- bora_normalize, pesquisa_produtos e loja_produto_json.
--
-- ATENÇÃO: `pesquisa_produtos` e `loja_produto_json` aqui são versões de
-- brincar (a verdadeira pesquisa usa sinónimos, trigramas e vetores). Servem
-- para provar os FILTROS da PROPOSTA (opções, peso, +18, esgotado, tipo de
-- acerto, limite), não a qualidade da pesquisa. Essa foi vista em produção,
-- só com SELECT: ver producao_lista_select.sql e producao_resultados.txt.
-- NÃO é para aplicar em lado nenhum além da base descartável da prova.

do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin bypassrls; end if;
  -- Em produção a app liga-se como `authenticator` e só depois veste o papel
  -- (anon / authenticated). É o que faz session_user <> 'postgres'.
  if not exists (select 1 from pg_roles where rolname = 'authenticator') then create role authenticator nologin noinherit; end if;
end $$;
grant anon, authenticated, service_role to authenticator;

create schema auth;
grant usage on schema public, auth to anon, authenticated, service_role;

create table auth.users (id uuid primary key, email text, raw_app_meta_data jsonb default '{}'::jsonb);
insert into auth.users (id, email, raw_app_meta_data) values
  ('00000000-0000-0000-0000-00000000000a', 'admin@prova.local', '{"role":"admin"}'),
  ('00000000-0000-0000-0000-00000000000c', 'cliente@prova.local', '{}'),
  ('00000000-0000-0000-0000-00000000000d', 'outra@prova.local', '{}');

create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
$$;

create function public.is_admin() returns boolean
language plpgsql stable security definer set search_path to 'public' as $$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null then return false; end if;
  return exists (select 1 from auth.users
                  where id = v_uid and coalesce(raw_app_meta_data->>'role','') = 'admin');
end $$;

-- platform_settings: como em produção, quem tem sessão lê o que não é segredo.
create table public.platform_settings (
  key text primary key, value jsonb not null, description text, category text,
  updated_at timestamptz default now(), updated_by uuid, is_secret boolean not null default false);
alter table public.platform_settings enable row level security;
create policy platform_settings_select_sem_segredos on public.platform_settings
  for select to authenticated using (coalesce(is_secret, false) = false or (select public.is_admin()));
grant select on public.platform_settings to authenticated;

create function public.bora_normalize(input text) returns text
language sql immutable as $$
  select lower(translate(coalesce(input, ''),
    'áàâãäéèêëíìîïóòôõöúùûüçñÁÀÂÃÄÉÈÊËÍÌÎÏÓÒÔÕÖÚÙÛÜÇÑ',
    'aaaaaeeeeiiiiooooouuuucnAAAAAEEEEIIIIOOOOOUUUUCN'))
$$;

-- restaurants: só as colunas que a PROPOSTA lê.
create table public.restaurants (
  id text primary key, name text not null, category text not null default 'restaurant',
  approval_status text not null default 'approved', is_active_admin boolean default true,
  coming_soon boolean default false, so_lista_permissao boolean default false,
  avg_rating numeric, ratings_count integer default 0,
  aberta_ao_publico_em timestamptz, created_at timestamptz not null default now());
alter table public.restaurants enable row level security;
create policy restaurants_public_read on public.restaurants
  for select using (approval_status = 'approved' or public.is_admin());
grant select on public.restaurants to anon, authenticated;

create function public.is_demo_restaurant(p_restaurant_id text) returns boolean
language sql stable security definer set search_path to 'public' as $$
  select coalesce(p_restaurant_id like 'demo-%', false)
$$;
revoke all on function public.is_demo_restaurant(text) from public, anon;
grant execute on function public.is_demo_restaurant(text) to authenticated, service_role;

-- orders: o cliente só lê os SEUS pedidos (é por isso que descobrir_colecoes
-- é SECURITY DEFINER e só devolve a ordem das lojas).
create table public.orders (
  id text primary key default gen_random_uuid()::text, restaurant_id text, customer_id uuid,
  status text not null default 'delivered', is_test_order boolean default false,
  is_demo boolean default false, total numeric default 10, created_at timestamptz not null default now());
alter table public.orders enable row level security;
create policy orders_do_proprio on public.orders
  for select to authenticated using (customer_id = auth.uid() or public.is_admin());
grant select on public.orders to authenticated;

create function public.is_demo_order(o public.orders) returns boolean
language sql stable security definer set search_path to 'public' as $$
  select coalesce(o.is_demo, false)
$$;
revoke all on function public.is_demo_order(public.orders) from public, anon;
grant execute on function public.is_demo_order(public.orders) to authenticated, service_role;

create table public.products (
  id text primary key, restaurant_id text not null references public.restaurants (id),
  name text not null, category text default '', price numeric not null default 0,
  is_available boolean not null default true, sold_by_weight boolean default false,
  age_restricted boolean default false, esgotado_ate timestamptz,
  search_normalized text);
alter table public.products enable row level security;
create policy products_public_read on public.products for select using (true);
grant select on public.products to anon, authenticated;

create table public.product_option_groups (
  id uuid primary key default gen_random_uuid(), product_id text not null references public.products (id),
  name text, is_required boolean default false);
alter table public.product_option_groups enable row level security;
create policy public_read_option_groups on public.product_option_groups for select using (true);
grant select on public.product_option_groups to anon, authenticated;

-- De brincar (ver o aviso no topo). Mesma assinatura e mesmas colunas de
-- produção. 'texto' = o produto tem todas as palavras procuradas;
-- 'parecido' = só tem a primeira (a PROPOSTA tem de o deixar de fora).
create function public.pesquisa_produtos(
  p_q text, p_restaurant_id text, p_limit integer default 24, p_embedding text default null)
returns table (id text, name text, category text, category_root text, price numeric,
               photo_url text, restaurant_id text, match_kind text, score real)
language sql stable security definer set search_path to 'public' as $$
  with q as (select string_to_array(btrim(public.bora_normalize(p_q)), ' ') as palavras)
  select p.id, p.name, p.category, ''::text, p.price, ''::text, p.restaurant_id,
         case when p.search_normalized like all (select '%' || w || '%' from unnest(q.palavras) w)
              then 'texto' else 'parecido' end,
         (case when p.search_normalized like all (select '%' || w || '%' from unnest(q.palavras) w)
               then 1.0 else 0.2 end - length(p.name) / 1000.0)::real
    from public.products p, q
   where p.restaurant_id = p_restaurant_id
     and p.search_normalized like '%' || q.palavras[1] || '%'
   order by 9 desc, 2
   limit p_limit
$$;
grant execute on function public.pesquisa_produtos(text, text, integer, text) to anon, authenticated;

create function public.loja_produto_json(p public.products) returns jsonb
language sql stable set search_path to 'public' as $$
  select jsonb_build_object('id', p.id, 'restaurant_id', p.restaurant_id, 'name', p.name,
                            'price', p.price, 'price_low', p.price, 'category', p.category,
                            'is_available', p.is_available, 'sold_by_weight', p.sold_by_weight)
$$;
grant execute on function public.loja_produto_json(public.products) to anon, authenticated;

-- ── Dados ───────────────────────────────────────────────────────────────────
-- Lojas. As que têm id igual ao da semente da PROPOSTA nascem "da terra".
insert into public.restaurants (id, name, category, avg_rating, ratings_count, created_at, aberta_ao_publico_em) values
  ('boom-burger-guarda',      'Boom Burger',       'restaurant',  4.8, 10, now() - interval '200 days', now() - interval '20 days'),
  ('goola-acai-guarda',       'Goola Açaí',        'restaurant',  4.6,  5, now() - interval '300 days', null),
  ('fuku-sushi-guarda',       'Fuku Sushi',        'restaurant',  4.2,  2, now() - interval '300 days', null),
  ('sabores-brasil-guarda',   'Sabores do Brasil', 'restaurant',  5.0,  1, now() - interval '100 days', null),
  ('pizzaria-central-guarda', 'Pizzaria Central',  'restaurant', null,  0, now() - interval '10 days',  null),
  ('mcdonalds-guarda',        'McDonald''s',       'restaurant',  3.9, 40, now() - interval '400 days', null),
  ('kfc-guarda',              'KFC',               'restaurant',  4.1,  8, now() - interval '30 days',  null),
  ('continente-guarda',       'Continente',        'supermarket', null, 0, now() - interval '400 days', null),
  ('pingodoce-guarda',        'Pingo Doce',        'supermarket', null, 0, now() - interval '400 days', null);
-- Lojas que NUNCA podem aparecer: "em breve", demonstração, escondida, por aprovar, suspensa.
insert into public.restaurants (id, name, category, avg_rating, ratings_count, created_at, coming_soon, so_lista_permissao, approval_status, is_active_admin) values
  ('davinci-guarda',      'Da Vinci',         'restaurant',  4.9,  3, now() - interval '5 days', true,  false, 'approved', true),
  ('demo-restaurante',    'Demo',             'restaurant',  5.0, 50, now() - interval '1 day',  false, false, 'approved', true),
  ('a3-guarda',           'A3',               'restaurant',  5.0,  9, now() - interval '2 days', false, true,  'approved', true),
  ('tiagos-pizza-guarda', 'Tiago''s Pizza',   'restaurant',  5.0,  9, now() - interval '2 days', false, false, 'pending',  true),
  ('mrkebab-guarda',      'Mr Kebab',         'restaurant',  5.0,  9, now() - interval '2 days', false, false, 'approved', false),
  ('auchan-guarda',       'Auchan',           'supermarket', null, 0, now() - interval '400 days', true, false, 'approved', true);

-- Pedidos (todos de OUTRA cliente: o cliente da prova não os consegue ler).
-- Em 24 h só 2 lojas têm pedidos; em 72 h já são 4 → a janela tem de alargar.
insert into public.orders (restaurant_id, customer_id, status, created_at)
select v.loja, '00000000-0000-0000-0000-00000000000d', 'delivered', now() - v.ha
  from (values ('boom-burger-guarda', interval '1 hour'), ('boom-burger-guarda', interval '2 hours'),
               ('boom-burger-guarda', interval '3 hours'), ('goola-acai-guarda', interval '2 hours'),
               ('mcdonalds-guarda', interval '30 hours'), ('mcdonalds-guarda', interval '31 hours'),
               ('mcdonalds-guarda', interval '32 hours'), ('mcdonalds-guarda', interval '33 hours'),
               ('mcdonalds-guarda', interval '34 hours'), ('fuku-sushi-guarda', interval '40 hours'),
               ('fuku-sushi-guarda', interval '41 hours')) v(loja, ha);
-- Não contam: cancelados, recusados, de teste, de demonstração e de lojas escondidas.
insert into public.orders (restaurant_id, customer_id, status, is_test_order, is_demo, created_at)
select v.loja, '00000000-0000-0000-0000-00000000000d', v.estado, v.teste, v.demo, now() - interval '1 hour'
  from (values ('kfc-guarda', 'cancelled', false, false), ('kfc-guarda', 'rejected', false, false),
               ('kfc-guarda', 'delivered', true, false), ('sabores-brasil-guarda', 'delivered', false, true),
               ('demo-restaurante', 'delivered', false, false), ('davinci-guarda', 'delivered', false, false)) v(loja, estado, teste, demo),
       generate_series(1, 10);

-- Produtos das lojas de comida (preço mediano e "do frio").
insert into public.products (id, restaurant_id, name, category, price) values
  ('bb-1', 'boom-burger-guarda', 'Hambúrguer clássico', 'Hambúrgueres', 8),
  ('bb-2', 'boom-burger-guarda', 'Batata frita', 'Acompanhamentos', 6),
  ('bb-3', 'boom-burger-guarda', 'Hambúrguer duplo', 'Hambúrgueres', 10),
  ('ga-1', 'goola-acai-guarda', 'Açaí 300 ml', 'Açaí', 5),
  ('ga-2', 'goola-acai-guarda', 'Açaí 400 ml', 'Açaí', 5),
  ('ga-3', 'goola-acai-guarda', 'Açaí 500 ml', 'Açaí', 7),
  ('fs-1', 'fuku-sushi-guarda', 'Ramen de porco', 'Quentes', 12),
  ('fs-2', 'fuku-sushi-guarda', 'Combinado 20 peças', 'Sushi', 14),
  ('sb-1', 'sabores-brasil-guarda', 'Picanha', 'Pratos', 9),
  ('sb-2', 'sabores-brasil-guarda', 'Feijoada completa', 'Pratos', 9),
  ('sb-3', 'sabores-brasil-guarda', 'Caldo verde', 'Entradas', 4),
  ('mc-1', 'mcdonalds-guarda', 'Sopa de legumes', 'Sopas', 2),
  ('mc-2', 'mcdonalds-guarda', 'Cheeseburger', 'Hambúrgueres', 4),
  ('mc-3', 'mcdonalds-guarda', 'Big Mac', 'Hambúrgueres', 6),
  -- "ensopado" tem "sopa" lá dentro mas não é sopa: não pode contar.
  ('kf-1', 'kfc-guarda', 'Frango ensopado', 'Frango', 7),
  ('kf-2', 'kfc-guarda', 'Balde 8 peças', 'Frango', 9),
  ('pc-1', 'pizzaria-central-guarda', 'Lasanha à bolonhesa', 'Massas', 9),
  ('pc-2', 'pizzaria-central-guarda', 'Pizza margarita', 'Pizzas', 11),
  ('dv-1', 'davinci-guarda', 'Sopa de peixe', 'Sopas', 1);

-- Catálogo do mercado para a lista "Pequeno-almoço".
insert into public.products (id, restaurant_id, name, category, price, is_available, sold_by_weight, age_restricted, esgotado_ate) values
  ('c-leite-mimosa',   'continente-guarda', 'Leite Meio Gordo Mimosa 1 L',        'Laticínios', 0.95, true,  false, false, null),
  ('c-leite-marca',    'continente-guarda', 'Leite Meio Gordo Continente 1 L',    'Laticínios', 0.86, true,  false, false, null),
  ('c-leite-peso',     'continente-guarda', 'Leite Meio Gordo a granel',          'Laticínios', 0.80, true,  true,  false, null),
  ('c-leite-esgotado', 'continente-guarda', 'Leite Meio Gordo Agros',             'Laticínios', 0.90, true,  false, false, now() + interval '1 day'),
  ('c-leite-voltou',   'continente-guarda', 'Leite Meio Gordo Gresso',            'Laticínios', 0.91, true,  false, false, now() - interval '1 day'),
  ('c-leite-fora',     'continente-guarda', 'Leite Meio Gordo Vigor',             'Laticínios', 0.99, false, false, false, null),
  ('c-leite-opcoes',   'continente-guarda', 'Leite Meio Gordo à escolha',         'Laticínios', 1.10, true,  false, false, null),
  ('c-leite-18',       'continente-guarda', 'Leite Meio Gordo com licor',         'Bebidas',    4.00, true,  false, true,  null),
  ('c-leite-gratis',   'continente-guarda', 'Leite Meio Gordo amostra',           'Laticínios', 0,    true,  false, false, null),
  ('c-leite-parecido', 'continente-guarda', 'Leite Gordo Agros',                  'Laticínios', 1.05, true,  false, false, null),
  ('c-pao',            'continente-guarda', 'Pão de Forma Panrico',               'Padaria',    1.99, true,  false, false, null),
  ('p-leite',          'pingodoce-guarda',  'Leite Meio Gordo Pingo Doce 1 L',    'Laticínios', 0.84, true,  false, false, null);
insert into public.products (id, restaurant_id, name, category, price)
select 'c-cereais-' || n, 'continente-guarda', 'Cereais marca ' || n, 'Cereais', 2 + n / 10.0
  from generate_series(1, 9) n;
insert into public.product_option_groups (product_id, name, is_required) values
  ('c-leite-opcoes', 'Tamanho', false);

update public.products set search_normalized = public.bora_normalize(name || ' ' || coalesce(category, ''));

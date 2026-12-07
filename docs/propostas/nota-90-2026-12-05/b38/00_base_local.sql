-- B38 · base de brincar para a prova LOCAL (Postgres 16 do contentor). NÃO é para aplicar em
-- lado nenhum além da base descartável da prova (correr_prova.sh).
--
-- Colunas lidas de produção por SELECT a 06/12/2026 (information_schema): users, restaurants,
-- products, product_option_groups, platform_settings, client_wallets, payment_drafts e as
-- colunas de orders que a PROPOSTA lê. auth.uid() igual ao do Supabase (lê
-- request.jwt.claim.sub e depois request.jwt.claims->>'sub').
--
-- quote_order_pricing é uma IMITAÇÃO (a de produção tem 19 866 caracteres e depende de dezenas
-- de funções de preços). A imitação segue as regras do business_rules.md para restaurante:
--   parceiro: produtos × 1,05 (os 5% no preço); não-parceiro: produtos × 1,15 (balcão + 15%);
--   taxa de serviço 5% dos produtos (parceiro) ou 0 (não-parceiro);
--   entrega 2,50 € até 4 km, + 0,50 € por km acima, ao km proporcional (como a regra e produção);
--   saco 0,30 €;
--   charge_total = produtos + serviço + entrega + saco; payment_buffer_total = charge_total
--   (× non_partner_payment_buffer_multiplier no não-parceiro, como em produção; hoje vale 1).
-- ATENÇÃO: os 1,05/1,15 e os 5% de serviço são da imitação. Em produção o parceiro NÃO leva
-- × 1,05, há taxa de serviço fixa e taxa de pedido pequeno (ver DINHEIRO.md). Os totais desta
-- base NÃO são os de produção: só provam a mecânica.
-- Serve para provar que a PROPOSTA (1) pergunta à função oficial EM NOME da conta de quem liga,
-- (2) manda a mesma entrada à cotação e ao pagamento, (3) cobra exatamente o payment_buffer_total
-- que a função devolve e (4) devolve a identidade de antes. As contas da imitação estão feitas
-- à mão em DINHEIRO.md. Em produção, o valor é SEMPRE o da função oficial.

do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin bypassrls; end if;
end $$;

create schema auth;
grant usage on schema public, auth to anon, authenticated, service_role;

create table auth.users (id uuid primary key, email text, raw_app_meta_data jsonb default '{}'::jsonb);

create function auth.uid() returns uuid language sql stable as $$
  select coalesce(nullif(current_setting('request.jwt.claim.sub', true), ''),
                  (nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub'))::uuid
$$;
grant execute on function auth.uid() to anon, authenticated, service_role;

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

create table public.platform_settings (
  key text primary key, value jsonb not null, description text, category text,
  updated_at timestamptz not null default now(), updated_by uuid, is_secret boolean not null default false);
insert into public.platform_settings (key, value) values
  ('wallet_negative_enabled', 'true'::jsonb),
  ('wallet_max_negative_balance_cents', '-4000'::jsonb),
  ('stripe_conta_nao_tvde', '"empresa"'::jsonb);

create table public.users (
  id uuid primary key, created_at timestamptz default now(), name text, email text, phone text,
  role text, fcm_token text, photo_url text, stripe_customer_id text, tvde_access boolean,
  platform text, is_counter_client boolean, created_by_admin uuid, marketing_opt_in boolean,
  marketing_opt_in_at timestamptz, stripe_customer_id_empresa text, marketing_respondido_em timestamptz);

create table public.restaurants (
  id text primary key, name text, address text, phone text, is_partner boolean, category text,
  lat double precision, lng double precision, approval_status text not null default 'approved',
  user_id uuid, coming_soon boolean not null default false, pausa_ate timestamptz);

create table public.products (
  id text primary key, restaurant_id text, name text, description text, is_available boolean,
  price numeric, category text);

create table public.product_option_groups (
  id text primary key, product_id text not null, name text not null, description text,
  is_required boolean not null default false, min_choices integer not null default 0,
  max_choices integer not null default 1, sort_order integer not null default 0,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now());

create table public.client_wallets (
  user_id uuid primary key, free_balance_cents integer not null default 0,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now());

create table public.payment_drafts (
  id uuid primary key default gen_random_uuid(), payment_intent_id text, user_id uuid, payload jsonb,
  amount_cents integer, wallet_applied_cents integer, expires_at timestamptz, used_at timestamptz,
  order_id text, created_at timestamptz default now(), stripe_account text);

create table public.orders (
  id text primary key, created_at timestamptz default now(), user_id uuid, status text,
  client_phone text, customer_name text, vendor_name text, cancelled_at timestamptz,
  payment_intent_id text, restaurant_id text, delivered_at timestamptz, is_test_order boolean);

create table public.wallet_transactions (id bigserial primary key, user_id uuid, amount_cents integer);

-- Quem a cotação viu como utilizador (prova da identidade emprestada).
create table public.prova_quem_cotou (id bigserial primary key, uid uuid, entrada jsonb, quando timestamptz default now());

-- IMITAÇÃO da quote_order_pricing (ver o topo). Recusa sem sessão como a de produção.
create function public.quote_order_pricing(p_input jsonb) returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare
  v_uid uuid := auth.uid();
  v_parc boolean := coalesce((p_input->>'is_partner_store')::boolean, false);
  v_km numeric := coalesce((p_input->>'distance_km')::numeric, 1);
  v_cat numeric := 0;
  v_prod numeric; v_serv numeric; v_ent numeric; v_saco numeric := 0.30; v_tot numeric;
  v_l jsonb;
  v_buf numeric;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if coalesce((p_input->>'wallet_applied_cents')::integer, 0) <> 0 then raise exception 'prova: carteira não devia ir'; end if;
  if coalesce((p_input->>'include_debt')::boolean, false) then raise exception 'prova: dívida não devia ir'; end if;
  insert into public.prova_quem_cotou (uid, entrada) values (v_uid, p_input);
  for v_l in select * from jsonb_array_elements(p_input->'product_lines') loop
    select v_cat + p.price * (v_l->>'quantity')::integer into v_cat from public.products p where p.id = v_l->>'product_id';
  end loop;
  v_prod := round(v_cat * case when v_parc then 1.05 else 1.15 end, 2);
  v_serv := case when v_parc then round(v_prod * 0.05, 2) else 0 end;
  v_ent  := round(2.50 + 0.50 * greatest(0, v_km - 4), 2);
  v_tot  := v_prod + v_serv + v_ent + v_saco;
  v_buf  := case when v_parc then v_tot
                 else round(v_tot * coalesce((select (value #>> '{}')::numeric from public.platform_settings
                                              where key = 'non_partner_payment_buffer_multiplier'), 1), 2) end;
  return jsonb_build_object('subtotal', v_prod, 'service_fee', v_serv, 'delivery_fee', v_ent, 'bag_fee', v_saco,
                            'charge_total', v_tot, 'payment_buffer_total', v_buf, 'wallet_applied_cents', 0,
                            'customer_total', v_tot);
end $$;

-- Dados de brincar
insert into auth.users (id, email, raw_app_meta_data) values
  ('11000000-0000-0000-0000-000000000001', 'avo@x.pt', '{}'),
  ('11000000-0000-0000-0000-000000000002', 'bloqueado@x.pt', '{}'),
  ('40000000-0000-0000-0000-000000000004', 'admin@x.pt', '{"role":"admin"}'),
  ('50000000-0000-0000-0000-000000000005', 'cliente@x.pt', '{}'),
  ('12000000-0000-0000-0000-000000000001', 'teste-rollback@x.pt', '{}');
insert into public.users (id, name, email, phone, role) values
  ('11000000-0000-0000-0000-000000000001', 'Maria Silva', 'avo@x.pt', '+351912345678', 'client'),
  ('11000000-0000-0000-0000-000000000002', 'Zé Devedor', 'bloqueado@x.pt', '+351913000000', 'client'),
  ('40000000-0000-0000-0000-000000000004', 'Admin', 'admin@x.pt', null, 'admin'),
  ('50000000-0000-0000-0000-000000000005', 'Cliente', 'cliente@x.pt', null, 'client'),
  ('12000000-0000-0000-0000-000000000001', 'Conta de Teste', 'teste-rollback@x.pt', '965555666', 'client');
insert into public.client_wallets (user_id, free_balance_cents) values
  ('11000000-0000-0000-0000-000000000002', -4500);
-- Loja parceira na Guarda (Sé) e uma não-parceira; uma farmácia (não entra).
insert into public.restaurants (id, name, address, is_partner, category, lat, lng) values
  ('loja-parceira', 'Tasca da Sé', 'Praça Luís de Camões, Guarda', true, 'restaurant', 40.5373, -7.2680),
  ('loja-balcao', 'Churrasqueira do Bairro', 'Rua Batalha Reis, Guarda', false, 'restaurant', 40.5440, -7.2600),
  ('farmacia', 'Farmácia Central', 'Guarda', true, 'pharmacy', 40.5370, -7.2670);
insert into public.restaurants (id, name, is_partner, category, lat, lng, coming_soon) values
  ('loja-em-breve', 'Ainda Não Abriu', true, 'restaurant', 40.54, -7.26, true);
insert into public.products (id, restaurant_id, name, is_available, price, category) values
  ('sopa', 'loja-parceira', 'Sopa de legumes', true, 2.00, 'sopas'),
  ('bacalhau', 'loja-parceira', 'Bacalhau à Brás', true, 9.50, 'pratos'),
  ('pizza', 'loja-parceira', 'Pizza média', true, 8.00, 'pizzas'),
  ('esgotado', 'loja-parceira', 'Arroz de pato', false, 10.00, 'pratos'),
  ('frango', 'loja-balcao', 'Frango assado', true, 7.00, 'grelhados'),
  ('ben-u-ron', 'farmacia', 'Ben-u-ron', true, 3.00, 'farmacia');
insert into public.product_option_groups (id, product_id, name, is_required, min_choices) values
  ('g-tamanho', 'pizza', 'Tamanho', true, 1);

grant select on all tables in schema public to authenticated;

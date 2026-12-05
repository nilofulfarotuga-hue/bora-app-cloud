-- B6 · base de brincar para a prova LOCAL (Postgres 16 do contentor).
-- Copia, à mão, só o que a PROPOSTA usa de produção (lido por SELECT a
-- 05/12/2026): colunas de ratings/orders/restaurants/products/platform_settings,
-- as políticas de ratings, a política da foto e as funções is_admin,
-- is_conta_convidado, log_admin_action e get_restaurant_ratings_summary.
-- NÃO é para aplicar em lado nenhum além da base descartável da prova.

do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin bypassrls; end if;
end $$;

create schema auth;
create schema storage;
grant usage on schema public, auth, storage to anon, authenticated, service_role;

create table auth.users (id uuid primary key, email text, raw_app_meta_data jsonb default '{}'::jsonb);

create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
$$;
create function auth.role() returns text language sql stable as $$
  select coalesce(nullif(current_setting('request.jwt.claim.role', true), ''), 'anon')
$$;
create function auth.jwt() returns jsonb language sql stable as $$ select '{}'::jsonb $$;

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
  select exists (select 1 from auth.users u
                  where u.id = auth.uid() and lower(u.email) = 'guest@bora.com');
$$;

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

-- avisos do painel, como em produção (colunas, check da gravidade, só o admin lê; sem gatilhos)
create table public.admin_notifications (
  id uuid primary key default gen_random_uuid(), created_at timestamptz not null default now(),
  event_type text not null,
  severity text not null check (severity = any (array['low', 'medium', 'high', 'critical'])),
  entity_type text, entity_id text, summary text not null, payload jsonb default '{}'::jsonb,
  deep_link text, read_at timestamptz, archived_at timestamptz);
alter table public.admin_notifications enable row level security;
create policy admin_notif_select_admin on public.admin_notifications for select to public using (public.is_admin());
create policy admin_notif_update_admin on public.admin_notifications for update to public using (public.is_admin());
grant select, update on public.admin_notifications to authenticated;

create table public.platform_settings (
  key text primary key, value jsonb not null, description text, category text,
  updated_at timestamptz default now(), updated_by uuid, is_secret boolean not null default false);
insert into public.platform_settings (key, value, description, category) values
  ('feature_resumo_avaliacoes_ia', 'true'::jsonb, 'resumo IA', 'partners'),
  ('feature_avaliacao_com_foto', 'true'::jsonb, 'foto', 'cliente');

-- restaurants tem DUAS colunas de dono em produção (user_ e user_id, as duas uuid).
create table public.restaurants (
  id text primary key, name text, user_ uuid, user_id uuid, category text,
  avg_rating numeric, ratings_count integer default 0);
create table public.products (
  id text primary key, name text, restaurant_id text, is_available boolean default true);
create table public.orders (
  id text primary key, user_id uuid, status text, restaurant_id text, items jsonb,
  customer_name text, customer_phone text, delivery_address text,
  is_test_order boolean default false, rated_at timestamptz, created_at timestamptz default now());

create table public.ratings (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  order_id uuid, driver_id uuid, rating numeric, comment text,
  subject_type text, subject_id text, stars smallint,
  tags text[] default '{}'::text[], is_private boolean default false,
  rater_user_id uuid, response_text text, response_at timestamptz,
  flagged_inappropriate boolean default false, flagged_at timestamptz, flagged_by uuid,
  photo_url text);
alter table public.ratings enable row level security;
grant select, insert, update, delete on public.ratings to anon, authenticated, service_role;
create policy ratings_admin_all on public.ratings for all to public using (public.is_admin()) with check (public.is_admin());
create policy ratings_insert_own on public.ratings for insert to public with check (rater_user_id = auth.uid());
create policy ratings_own_read on public.ratings for select to public using (rater_user_id = auth.uid());
create policy ratings_partner_owner_read on public.ratings for select to public
  using (subject_type = 'partner' and subject_id in (select restaurants.id from public.restaurants where restaurants.user_ = auth.uid()));
create policy ratings_public_read on public.ratings for select to public
  using ((is_private is not true) and (flagged_inappropriate is not true));
grant select on public.restaurants, public.products, public.platform_settings to anon, authenticated;

create table public.restaurant_review_summary (
  restaurant_id text primary key, summary text not null,
  ratings_count integer not null default 0, generated_at timestamptz not null default now());
alter table public.restaurant_review_summary enable row level security;
create policy restaurant_review_summary_dono on public.restaurant_review_summary for select to authenticated
  using (public.is_admin() or exists (select 1 from public.restaurants r
          where r.id = restaurant_review_summary.restaurant_id and r.user_ = auth.uid()));
grant select on public.restaurant_review_summary to authenticated;

create table storage.objects (id uuid primary key default gen_random_uuid(), bucket_id text, name text);
alter table storage.objects enable row level security;
grant select on storage.objects to authenticated;
create policy order_photos_select_avaliacao on storage.objects for select to authenticated
  using (bucket_id = 'order-photos' and name like '%avaliacao\_%' and exists (
    select 1 from public.ratings r where r.photo_url is not null
       and r.photo_url = any (array['order-photos/' || objects.name, objects.name,
             'https://ojykpzwqrtusfeakzrna.supabase.co/storage/v1/object/public/order-photos/' || objects.name])
       and (r.rater_user_id = auth.uid()
            or (r.is_private is not true and r.flagged_inappropriate is not true)
            or exists (select 1 from public.restaurants rest
                        where rest.id = r.subject_id and r.subject_type = 'partner' and rest.user_ = auth.uid()))));

-- a função antiga, como está em produção (com acesso de anon)
create function public.get_restaurant_ratings_summary(p_restaurant_id text)
returns jsonb language sql stable security definer set search_path to 'public' as $f$
  select jsonb_build_object('total', count(*)) from public.ratings
   where subject_type='partner' and subject_id = p_restaurant_id
     and (is_private is not true) and (flagged_inappropriate is not true);
$f$;
grant execute on function public.get_restaurant_ratings_summary(text) to anon, authenticated;

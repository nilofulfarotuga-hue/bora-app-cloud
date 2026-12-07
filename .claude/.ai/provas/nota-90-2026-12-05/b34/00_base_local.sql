-- nota-90 B34 — base para a prova LOCAL (Postgres 16 de usar e deitar fora, NÃO é produção).
-- Recria só o que a proposta precisa: papéis do Supabase, auth.uid(), platform_settings (as
-- mesmas colunas lidas em produção a 06/12/2026: key, value, description, category, updated_at,
-- updated_by, is_secret) e is_admin() reduzida ao papel 'admin' do JWT.
create role anon nologin;
create role authenticated nologin;
create role service_role nologin bypassrls;
create schema auth;
create or replace function auth.uid() returns uuid language sql stable as $$
  select nullif(nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub', '')::uuid
$$;
grant usage on schema auth to anon, authenticated, service_role;
grant usage on schema public to anon, authenticated, service_role;
create table public.platform_settings (
  key text primary key, value jsonb, description text, category text,
  updated_at timestamptz default now(), updated_by uuid, is_secret boolean default false
);
-- uma definição que já existe com outro valor: a proposta não a pode mudar
insert into public.platform_settings (key, value, category) values ('prato_cidade_max_resultados', '5'::jsonb, 'assistente');
create or replace function public.is_admin() returns boolean language sql stable as $$
  select coalesce(nullif(current_setting('request.jwt.claims', true), '')::jsonb -> 'app_metadata' ->> 'role', '') = 'admin'
$$;

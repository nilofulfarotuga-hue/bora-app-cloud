-- B0.1 · base de brincar para a prova LOCAL (Postgres 16 do contentor).
-- Só o que a PROPOSTA usa de produção: a tabela platform_settings (colunas
-- lidas por SELECT a 05/12/2026) e uma linha que já lá existe, para provar
-- que a PROPOSTA não lhe toca.
-- NÃO é para aplicar em lado nenhum além da base descartável da prova.

create table public.platform_settings (
  key text primary key, value jsonb not null, description text, category text,
  updated_at timestamptz default now(), updated_by uuid, is_secret boolean not null default false);

insert into public.platform_settings (key, value, description, category) values
  ('home_convite_categorias', 'true'::jsonb, 'onda das categorias', null);

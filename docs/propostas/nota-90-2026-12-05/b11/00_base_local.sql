-- B11 · base de brincar para a prova LOCAL (Postgres 16 do contentor).
-- Cópia mínima do esquema real (colunas de public.platform_settings lidas em
-- produção por SELECT a 05/12/2026: key, value, description, category,
-- updated_at, updated_by, is_secret). NÃO é para aplicar em lado nenhum além da
-- base descartável da prova.

create table public.platform_settings (
  key         text primary key,
  value       jsonb not null,
  description text,
  category    text,
  updated_at  timestamptz not null default now(),
  updated_by  uuid,
  is_secret   boolean not null default false
);

-- O que já lá está em produção e não pode ser mexido pela PROPOSTA.
insert into public.platform_settings (key, value, description, category) values
  ('feature_barra_pedido_ativo', 'true'::jsonb,
   'Barra fixa do pedido em curso (estado e tempo estimado recalculado) nos ecrãs do cliente.',
   'cliente');

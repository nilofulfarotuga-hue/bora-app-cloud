-- Esquema das tabelas loja_online_* (nichos, subcategorias, produtos) tirado por LEITURA do Supabase
-- ojykpzwqrtusfeakzrna a 03/12/2026 (information_schema.columns, pg_constraint, pg_trigger, pg_index).
-- Só serve para validar as propostas num Postgres local. NÃO é migração: não aplicar em produção.
create extension if not exists pgcrypto;

create table if not exists public.loja_online_nichos (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique check (slug ~ '^[a-z0-9-]{2,40}$'),
  nome text not null,
  ordem integer not null default 100,
  ativo boolean not null default true,
  destaque_desde timestamptz,
  criado_em timestamptz not null default now(),
  atualizado_em timestamptz not null default now(),
  publico boolean not null default false
);

create table if not exists public.loja_online_subcategorias (
  id uuid primary key default gen_random_uuid(),
  nicho_id uuid not null references public.loja_online_nichos(id) on delete restrict,
  slug text not null check (slug ~ '^[a-z0-9-]{2,40}$'),
  nome text not null,
  ordem integer not null default 100,
  ativo boolean not null default true,
  criado_em timestamptz not null default now(),
  unique (nicho_id, slug)
);

create table if not exists public.loja_online_produtos (
  id uuid primary key default gen_random_uuid(),
  shopify_product_id text not null unique,
  shopify_variant_id text,
  nicho_id uuid not null references public.loja_online_nichos(id) on delete restrict,
  titulo text not null,
  descricao text,
  imagens text[] not null default '{}'::text[],
  custo_fornecedor_cents integer not null default 0 check (custo_fornecedor_cents >= 0),
  preco_bora_cents integer not null default 0 check (preco_bora_cents >= 0),
  prazo_min_dias integer not null default 0 check (prazo_min_dias >= 0),
  prazo_max_dias integer not null default 0,
  ativo boolean not null default false,
  destaque boolean not null default false,
  criado_em timestamptz not null default now(),
  atualizado_em timestamptz not null default now(),
  subcategoria_id uuid references public.loja_online_subcategorias(id) on delete set null,
  cj_listas integer not null default 0 check (cj_listas >= 0),
  vendas_loja integer not null default 0 check (vendas_loja >= 0),
  ordem_manual integer,
  check (prazo_max_dias >= prazo_min_dias)
);
create index if not exists loja_online_produtos_nicho_ativo_idx on public.loja_online_produtos (nicho_id, ativo, destaque);
create index if not exists loja_online_produtos_ordem_idx on public.loja_online_produtos (nicho_id, subcategoria_id, ordem_manual, vendas_loja desc, cj_listas desc);

create or replace function public._loja_online_sub_do_nicho() returns trigger
language plpgsql security definer set search_path to 'public', 'pg_temp' as $function$
begin
  if new.subcategoria_id is not null and not exists (
       select 1 from public.loja_online_subcategorias s where s.id = new.subcategoria_id and s.nicho_id = new.nicho_id) then
    raise exception 'subcategoria_de_outro_nicho' using errcode = '22023';
  end if;
  return new;
end;
$function$;
drop trigger if exists trg_loja_online_sub_do_nicho on public.loja_online_produtos;
create trigger trg_loja_online_sub_do_nicho before insert or update of subcategoria_id, nicho_id
  on public.loja_online_produtos for each row execute function public._loja_online_sub_do_nicho();

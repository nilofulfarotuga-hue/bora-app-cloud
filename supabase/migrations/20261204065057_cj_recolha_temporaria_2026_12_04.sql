-- Aplicada em produção a 2026-12-04; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- NOTA: a senha de uso único que estava no texto aplicado foi trocada por <SENHA_REDIGIDA> (segredo não vai para ficheiro versionado; a função foi desligada na migração 20261204065610).
-- 04/12/2026: recolha de produtos da CJ feita pela Claude.ai no Chrome do Danilo (conta CJ dele), para os nichos da Loja Online.
-- Tabela fechada (RLS sem políticas) + função com senha de uso único; a função é desligada no fim da recolha.
create table if not exists public.cj_recolha (
  id bigint generated always as identity primary key,
  slug text not null,
  tipo text not null,          -- 'pesquisa' ou 'produtos'
  termo text,
  dados jsonb not null,
  criado_em timestamptz not null default now()
);
alter table public.cj_recolha enable row level security;
comment on table public.cj_recolha is 'Recolha da CJ (04/12/2026) para os nichos da Loja Online: pesquisas e fichas públicas dos produtos. Só leitura por admin/serviço.';

create or replace function public.cj_recolha_guardar(p_senha text, p_slug text, p_tipo text, p_termo text, p_dados jsonb)
returns bigint language plpgsql security definer set search_path to 'public' as $$
declare v_id bigint;
begin
  if p_senha is distinct from '<SENHA_REDIGIDA>' then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if p_slug !~ '^[a-z0-9-]{3,40}$' or p_tipo not in ('pesquisa','produtos') or pg_column_size(p_dados) > 2000000 then
    raise exception 'dados_invalidos';
  end if;
  insert into public.cj_recolha(slug, tipo, termo, dados) values (p_slug, p_tipo, left(p_termo, 200), p_dados) returning id into v_id;
  return v_id;
end $$;
grant execute on function public.cj_recolha_guardar(text, text, text, text, jsonb) to anon, authenticated;

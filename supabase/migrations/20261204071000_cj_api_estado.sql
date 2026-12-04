-- 04/12/2026 — Loja Online: estado da API oficial da CJ (Edge Function cj-api).
-- As fichas públicas da CJ vêm agora cifradas; os dados passam a vir da API oficial com a chave
-- da conta CJ (segredo CJ_API_KEY). Esta tabela guarda o token (15 dias) e conta os pedidos do dia
-- (contas grátis da CJ: 1000 por dia). Só o service_role lê e escreve (RLS ligada, sem políticas).
create table if not exists public.cj_api_estado (
  id smallint primary key default 1 check (id = 1),
  access_token text,
  token_expira timestamptz,
  dia date,
  pedidos int not null default 0,
  ultimo_erro text,
  atualizado timestamptz not null default now()
);
alter table public.cj_api_estado enable row level security;
insert into public.cj_api_estado (id) values (1) on conflict (id) do nothing;

-- A recolha pelo Chrome parou (fichas cifradas): a função que a recebia passa a recusar sempre.
create or replace function public.cj_recolha_guardar(p_senha text, p_slug text, p_tipo text, p_termo text, p_dados jsonb)
returns bigint language plpgsql security definer set search_path to 'public' as $$
begin
  raise exception 'recolha_desligada' using errcode = '42501';
end $$;

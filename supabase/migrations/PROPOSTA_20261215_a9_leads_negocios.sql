-- PROPOSTA (missão radar-pendentes-2026-12-15, bloco A9). Quem aplica é a Claude.ai; depois de aplicada, o ficheiro
-- passa a ter o número de versão que o MCP der.
--
-- leads_negocios: negócios da Guarda achados no Google Maps pelo ator do Apify, por nicho, com a marca de quem não tem
-- site ou tem o site partido. Fica SEPARADA de prospects_presenca de propósito: essa tabela alimenta o carteiro, que
-- manda emails. Daqui não sai mensagem nenhuma, nem há coluna, fila ou função de envio.
-- Só dados públicos do próprio negócio. Só o admin lê; o script do PC escreve por RPC com a chave do Vault
-- 'prospects_presenca_key' (a mesma dos outros robôs de prospeção; nenhuma chave nova).
-- Desfazer: drop table public.leads_negocios cascade; drop function das 3 funções abaixo.

create table if not exists public.leads_negocios (
  id             bigint generated always as identity primary key,
  place_id       text not null unique,
  nicho          text not null,
  nome           text not null,
  telefone       text,
  morada         text,
  nota           numeric(2,1) check (nota between 0 and 5),
  avaliacoes     integer not null default 0 check (avaliacoes >= 0),
  site           text,
  site_estado    text not null default 'por_ver' check (site_estado in ('sem_site','so_redes','partido','ok','por_ver')),
  maps_url       text,
  estado         text not null default 'novo' check (estado in ('novo','interessa','contactado','cliente','nao_interessa')),
  notas          text,
  criado_em      timestamptz not null default now(),
  atualizado_em  timestamptz not null default now()
);
create index if not exists leads_negocios_nicho_idx on public.leads_negocios (nicho, site_estado);
alter table public.leads_negocios enable row level security;
revoke all on table public.leads_negocios from anon, authenticated;
grant select on table public.leads_negocios to authenticated;
drop policy if exists leads_negocios_admin_le on public.leads_negocios;
create policy leads_negocios_admin_le on public.leads_negocios for select to authenticated using ((select public.is_admin()));
comment on table public.leads_negocios is 'Negocios da Guarda por nicho (Google Maps via Apify), com marca de sem site / site partido. So admin le. Nada e enviado a partir daqui.';

-- Escrita pelo script do PC. Repetir a caça atualiza os dados públicos e nunca mexe no estado nem nas notas do admin.
create or replace function public.leads_negocios_registar(p_chave text, p_linhas jsonb)
returns integer
language plpgsql security definer set search_path = public as $$
declare v_n integer;
begin
  perform public._caca_chave_ok(p_chave);
  if jsonb_typeof(p_linhas) is distinct from 'array' or jsonb_array_length(p_linhas) > 100 then
    raise exception 'linhas_invalidas';
  end if;
  insert into public.leads_negocios as l
    (place_id, nicho, nome, telefone, morada, nota, avaliacoes, site, site_estado, maps_url)
  select distinct on (x->>'place_id')
         x->>'place_id', x->>'nicho', x->>'nome', nullif(x->>'telefone',''), nullif(x->>'morada',''),
         nullif(x->>'nota','')::numeric, coalesce(nullif(x->>'avaliacoes','')::integer, 0),
         nullif(x->>'site',''), coalesce(nullif(x->>'site_estado',''),'por_ver'), nullif(x->>'maps_url','')
    from jsonb_array_elements(p_linhas) x
   where coalesce(x->>'place_id','') <> '' and coalesce(x->>'nome','') <> '' and coalesce(x->>'nicho','') <> ''
  on conflict (place_id) do update
     set nicho = excluded.nicho, nome = excluded.nome, telefone = coalesce(excluded.telefone, l.telefone),
         morada = coalesce(excluded.morada, l.morada), nota = excluded.nota, avaliacoes = excluded.avaliacoes,
         site = excluded.site, site_estado = excluded.site_estado, maps_url = excluded.maps_url, atualizado_em = now();
  get diagnostics v_n = row_count;
  return v_n;
end $$;
revoke all on function public.leads_negocios_registar(text, jsonb) from public;
grant execute on function public.leads_negocios_registar(text, jsonb) to anon, authenticated, service_role;

create or replace function public.admin_leads_lista(p_nicho text default null, p_site text default null, p_estado text default null)
returns setof public.leads_negocios
language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.is_admin(), false) then raise exception 'so_admin' using errcode = '42501'; end if;
  return query
    select * from public.leads_negocios l
     where (p_nicho is null or l.nicho = p_nicho)
       and (p_site is null or l.site_estado = p_site)
       and (p_estado is null or l.estado = p_estado)
     order by (l.site_estado in ('sem_site','partido')) desc, l.avaliacoes desc, l.nome
     limit 500;
end $$;
revoke all on function public.admin_leads_lista(text, text, text) from public, anon;
grant execute on function public.admin_leads_lista(text, text, text) to authenticated, service_role;

create or replace function public.admin_leads_acao(p_id bigint, p_acao text, p_valor text default null)
returns void
language plpgsql security definer set search_path = public as $$
begin
  if not coalesce(public.is_admin(), false) then raise exception 'so_admin' using errcode = '42501'; end if;
  if p_acao = 'estado' then
    update public.leads_negocios set estado = p_valor, atualizado_em = now() where id = p_id;
  elsif p_acao = 'notas' then
    update public.leads_negocios set notas = nullif(left(trim(coalesce(p_valor,'')), 1000),''), atualizado_em = now() where id = p_id;
  elsif p_acao = 'apagar' then
    delete from public.leads_negocios where id = p_id;
  else
    raise exception 'acao_desconhecida';
  end if;
  if not found then raise exception 'lead_inexistente'; end if;
end $$;
revoke all on function public.admin_leads_acao(bigint, text, text) from public, anon;
grant execute on function public.admin_leads_acao(bigint, text, text) to authenticated, service_role;

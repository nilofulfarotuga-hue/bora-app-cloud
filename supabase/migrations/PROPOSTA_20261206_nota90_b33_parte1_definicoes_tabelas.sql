-- PROPOSTA · NÃO APLICADA · nota-90-2026-12-05 · B33 "Lista mais barata da Guarda" · parte 1 de 2
--
-- ⚠️ ISTO MEXE EM PAGAMENTO/DINHEIRO: a taxa de 1,50 € por loja a mais na mesma volta
-- (lista_barata_taxa_loja_extra_cents) nasce aqui. Autorização do Danilo: 05/12/2026 10:02
-- ("Eu autorizo fazer o que mexe com o dinheiro aí"). Tudo nasce DESLIGADO.
-- Nesta fase a taxa só entra na COMPARAÇÃO mostrada ao cliente; nenhuma função de pedido,
-- preço, carteira, tokens ou ledger é tocada (ver DINHEIRO.md, secção "O que fica por fazer").
--
-- O que faz (idempotente, sem DROP e sem REVOKE de nada que já exista):
--   1. Definições em platform_settings (só se não existirem):
--        feature_lista_mais_barata      false  (interruptor)
--        lista_barata_lojas             ["continente-guarda","pingodoce-guarda","auchan-guarda","mercadona-guarda"]
--        lista_barata_taxa_loja_extra_cents   150   (DINHEIRO: +1,50 € por loja a mais)
--        lista_barata_max_km_entre_lojas      2     (km em linha reta entre as duas lojas)
--        lista_barata_max_itens               40
--        lista_barata_comparacoes_por_dia     30    (por cliente, hora de Lisboa)
--        lista_barata_fotos_por_dia           5     (ração das fotos lidas pelo Claude Haiku)
--   2. Robô 'edge-lista-barata' no porteiro (claude_robos: Haiku, prioridade 1), só se não existir.
--   3. Tabelas NOVAS lista_barata_comparacoes e lista_barata_fotos (RLS ligada; o cliente só lê
--      as suas; escrever só pelas funções da parte 2; anon sem acesso).
--
-- Reverter: docs/propostas/nota-90-2026-12-05/b33/REVERTER_b33.sql (só objetos criados aqui).

-- 1. Definições ---------------------------------------------------------------------------------
insert into public.platform_settings (key, value, description, category)
values
  ('feature_lista_mais_barata', 'false'::jsonb,
   'Lista mais barata da Guarda (nota-90 B33): o cliente escreve ou fotografa a lista e o Bora compara os supermercados. Desligado = a entrada não aparece e o servidor recusa.',
   'lista_barata'),
  ('lista_barata_lojas',
   '["continente-guarda", "pingodoce-guarda", "auchan-guarda", "mercadona-guarda"]'::jsonb,
   'Lojas comparadas na Lista mais barata (ids de restaurants). Só entram as que estão abertas à venda.',
   'lista_barata'),
  ('lista_barata_taxa_loja_extra_cents', '150'::jsonb,
   'DINHEIRO. Cêntimos a mais por cada loja a mais na mesma volta (lista dividida por duas lojas). 150 = 1,50 €.',
   'lista_barata'),
  ('lista_barata_max_km_entre_lojas', '2'::jsonb,
   'Distância máxima (km, linha reta) entre as duas lojas para a lista poder ser dividida numa só entrega.',
   'lista_barata'),
  ('lista_barata_max_itens', '40'::jsonb,
   'Máximo de produtos numa lista comparada.', 'lista_barata'),
  ('lista_barata_comparacoes_por_dia', '30'::jsonb,
   'Máximo de comparações por cliente e por dia (hora de Lisboa).', 'lista_barata'),
  ('lista_barata_fotos_por_dia', '5'::jsonb,
   'Máximo de fotos de lista lidas pelo Claude Haiku por cliente e por dia (ração).', 'lista_barata')
on conflict (key) do nothing;

-- 2. Robô no porteiro (ia_claude_pode lê claude_robos) -----------------------------------------
update public.platform_settings
   set value = value || jsonb_build_object('edge-lista-barata', jsonb_build_object(
         'nome', 'Lista mais barata (ler a foto da lista de compras; Haiku, sem motor gratis)',
         'usar', true, 'modelo', 'claude-haiku-5-5', 'prioridade', 1)),
       updated_at = now()
 where key = 'claude_robos'
   and jsonb_typeof(value) = 'object'
   and not (value ? 'edge-lista-barata');

-- 3. Tabelas ------------------------------------------------------------------------------------
create table if not exists public.lista_barata_comparacoes (
  id                uuid primary key default gen_random_uuid(),
  user_id           uuid not null,
  origem            text not null default 'escrito' check (origem in ('escrito', 'foto')),
  itens             jsonb not null default '[]'::jsonb,
  n_itens           integer not null default 0,
  n_encontrados     integer not null default 0,
  recomendacao      text not null check (recomendacao in ('uma_loja', 'duas_lojas', 'sem_resultado')),
  lojas             text[] not null default '{}',
  total_cents       integer,
  taxa_extra_cents  integer not null default 0,
  mais_cara_cents   integer,
  poupanca_cents    integer,
  poupanca_uma_loja_cents integer,
  resultado         jsonb,
  criado_em         timestamptz not null default now()
);
-- Poupança da opção de UMA loja (a que hoje se pode encomendar); poupanca_cents é a da
-- recomendação, que pode ser a divisão por 2 lojas (ainda não encomendável = poupança teórica).
alter table public.lista_barata_comparacoes add column if not exists poupanca_uma_loja_cents integer;
create index if not exists lista_barata_comparacoes_quando_idx
  on public.lista_barata_comparacoes (criado_em desc);
create index if not exists lista_barata_comparacoes_user_idx
  on public.lista_barata_comparacoes (user_id, criado_em desc);
comment on table public.lista_barata_comparacoes is
  'nota-90 B33: cada comparação da Lista mais barata (o que o cliente pediu e o que o Bora respondeu). '
  'Escreve só lista_mais_barata(); o cliente lê as suas, o admin lê tudo.';

create table if not exists public.lista_barata_fotos (
  id         bigserial primary key,
  user_id    uuid not null,
  criado_em  timestamptz not null default now()
);
create index if not exists lista_barata_fotos_user_idx
  on public.lista_barata_fotos (user_id, criado_em desc);
comment on table public.lista_barata_fotos is
  'nota-90 B33: uma linha por foto de lista enviada ao Claude (ração por cliente e por dia). '
  'Escreve só lista_barata_foto_reservar().';

alter table public.lista_barata_comparacoes enable row level security;
alter table public.lista_barata_fotos enable row level security;

do $$
begin
  if not exists (select 1 from pg_policies where schemaname = 'public'
                   and tablename = 'lista_barata_comparacoes' and policyname = 'lista_barata_comparacoes_ver') then
    create policy lista_barata_comparacoes_ver on public.lista_barata_comparacoes
      for select to authenticated using (auth.uid() = user_id or public.is_admin());
  end if;
  if not exists (select 1 from pg_policies where schemaname = 'public'
                   and tablename = 'lista_barata_fotos' and policyname = 'lista_barata_fotos_admin') then
    create policy lista_barata_fotos_admin on public.lista_barata_fotos
      for select to authenticated using (public.is_admin());
  end if;
end $$;

-- Tabelas NOVAS: no Supabase nascem abertas; fecham-se aqui (nada que já exista é tocado).
revoke all on table public.lista_barata_comparacoes from public, anon, authenticated;
revoke all on table public.lista_barata_fotos from public, anon, authenticated;
revoke all on sequence public.lista_barata_fotos_id_seq from public, anon, authenticated;
grant select on table public.lista_barata_comparacoes to authenticated;
grant select on table public.lista_barata_fotos to authenticated;
grant all on table public.lista_barata_comparacoes, public.lista_barata_fotos to service_role;
grant usage, select on sequence public.lista_barata_fotos_id_seq to service_role;

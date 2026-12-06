-- =====================================================================================
-- PROPOSTA (por aplicar) — nota-90-2026-12-05 · B34 Qualquer prato da Guarda
-- =====================================================================================
-- O QUE FAZ
--   1. Três definições em platform_settings (on conflict do nothing: nada que já exista muda):
--        feature_prato_da_cidade        false  liga/desliga a função toda (nasce DESLIGADA;
--                                              liga-se no painel depois do pedido de teste)
--        prato_cidade_nivel_preco_cents {"0":800,"1":900,"2":1300,"3":2000,"4":3000}
--                                              preço aproximado de um prato pelo nível de
--                                              preço da Google (0 a 4), em cêntimos, quando
--                                              não há referência no painel
--        prato_cidade_max_resultados    3      quantos restaurantes o Amigo vê (1 a 5)
--   2. Duas tabelas novas, com RLS ligada e só o admin a ler/escrever pela app:
--        public.prato_cidade_referencias  preços de referência que o admin escreve
--                                         ("cozido à portuguesa" 14,50 € no restaurante X)
--        public.prato_cidade_pesquisas    cada pesquisa do Amigo (prato, restaurantes
--                                         encontrados, preço aproximado) — para o painel
--      A Edge Function client-assistant escreve as pesquisas com a chave do servidor.
--
-- PORQUÊ
--   Bloco 34 da missão nota-90 (caso da Bruna, cozido à portuguesa, 20/11): o cliente pede
--   um prato que nenhuma loja do Bora tem; o Amigo Bora encontra na Guarda quem o faz
--   (places-proxy), diz o preço aproximado e abre um Favor já preenchido para o estafeta
--   ir buscar e pagar ao balcão. O preço real confirma-se antes de comprar pelo fluxo de
--   aprovação do Favor que já existe (favor_aprovacoes, tecto da compra).
--
-- NÃO MEXE EM DINHEIRO
--   Nenhum preço, taxa, comissão, token, carteira ou ledger muda. O preço aproximado só
--   pré-preenche a estimativa do Favor (o cliente pode mudá-la); o Favor é criado e cobrado
--   pelo caminho de sempre (create_order, quote_order_pricing, finalize_errand_purchase).
--   Não toca em orders, drivers, carteiras, ledger_entries nem bora_tokens.
--
-- SEM DROP, SEM REVOKE SOBRE O QUE JÁ EXISTE (ordem da Claude.ai, 06/12 21:15)
--   Tudo é "create ... if not exists" ou "on conflict do nothing"; as políticas só se criam
--   se não existirem (DO $$ ... if not exists). Os REVOKE são só sobre as duas tabelas novas.
--   Aplicar duas vezes dá o mesmo resultado (provado na prova local).
--
-- CHAMADA DE VOZ AO RESTAURANTE: FICA DE FORA
--   A central de voz da VPS (voz/atendente, Asterisk + central.py) só ATENDE chamadas; não
--   tem saída para fora e a VPS tem 1 CPU e ~330 MB livres. Pôr chamadas para fora era peso
--   novo na VPS: fica registado e não se faz (regra do bloco).
--
-- PROVA EM ROLLBACK (corre-se depois de aplicar; não deixa nada gravado)
--   do $prova$
--   declare v_ref uuid; v_pes uuid; v_on jsonb; v_niv jsonb; v_max jsonb; v_rls int;
--   begin
--     select value into v_on from public.platform_settings where key = 'feature_prato_da_cidade';
--     select value into v_niv from public.platform_settings where key = 'prato_cidade_nivel_preco_cents';
--     select value into v_max from public.platform_settings where key = 'prato_cidade_max_resultados';
--     insert into public.prato_cidade_referencias (prato, preco_cents, restaurante)
--       values ('cozido à portuguesa', 1450, 'Restaurante de teste') returning id into v_ref;
--     insert into public.prato_cidade_pesquisas (prato, resultados, preco_aprox_cents, fonte_preco)
--       values ('cozido à portuguesa', '[{"nome":"Restaurante de teste","preco_cents":1450}]', 1450, 'referencia_loja')
--       returning id into v_pes;
--     select count(*) into v_rls from pg_class
--       where oid in ('public.prato_cidade_referencias'::regclass, 'public.prato_cidade_pesquisas'::regclass)
--         and relrowsecurity;
--     raise exception 'RESULT %', jsonb_build_object(
--       'interruptor', v_on, 'nivel_preco', v_niv, 'max', v_max, 'rls_ligada', v_rls,
--       'referencia', v_ref is not null, 'pesquisa', v_pes is not null,
--       'veredicto', case when v_on = 'false'::jsonb and v_rls = 2 and v_ref is not null and v_pes is not null
--                         and (v_niv ->> '2')::int = 1300 and (v_max #>> '{}')::int between 1 and 5 then 'PASSA' else 'FALHA' end);
--   end $prova$;
--
-- COMO SE REVERTE
--   Para só desligar, sem reverter: no painel, Definições → CLIENTE → feature_prato_da_cidade
--   (ou Amigo Bora → "Qualquer prato da Guarda") → desligar. A app volta ao Favor normal.
--   Reverter de vez (apaga as duas tabelas e as definições; corre-se à mão, nunca por esta
--   proposta):
--   do $rev$ begin
--     execute 'drop table if exists public.prato_cidade_pesquisas';
--     execute 'drop table if exists public.prato_cidade_referencias';
--   end $rev$;
--   delete from public.platform_settings where key in ('feature_prato_da_cidade', 'prato_cidade_nivel_preco_cents', 'prato_cidade_max_resultados');
-- =====================================================================================

-- 1) Definições ---------------------------------------------------------------------------------
insert into public.platform_settings (key, value, description, category) values
  ('feature_prato_da_cidade', 'false'::jsonb,
   'Qualquer prato da Guarda (nota-90 B34): quando o cliente pede ao Amigo Bora um prato que nenhuma loja do Bora tem (ex.: cozido à portuguesa), o Amigo procura na Guarda o restaurante que faz, diz o preço aproximado e abre um Favor já preenchido (o entregador vai buscar, paga no balcão e confirma o preço real com o cliente antes de pagar). Desligado: o Amigo oferece o Favor normal, como antes. Não muda nenhum valor cobrado ou pago.',
   'cliente'),
  ('prato_cidade_nivel_preco_cents', '{"0":800,"1":900,"2":1300,"3":2000,"4":3000}'::jsonb,
   'Qualquer prato da Guarda: preço APROXIMADO de um prato pelo nível de preço do Google (0 = muito barato … 4 = muito caro), em centavos de euro. Só se usa quando não há preço de referência no painel. Só preenche a estimativa do Favor; nunca é cobrado.',
   'assistente'),
  ('prato_cidade_max_resultados', '3'::jsonb,
   'Qualquer prato da Guarda: quantos restaurantes o Amigo Bora vê em cada pesquisa (1 a 5). O botão de pedir vai sempre para o primeiro (aberto agora e mais bem avaliado).',
   'assistente')
on conflict (key) do nothing;

-- 2) Preços de referência (o admin escreve) -------------------------------------------------------
create table if not exists public.prato_cidade_referencias (
  id            uuid primary key default gen_random_uuid(),
  prato         text not null check (length(btrim(prato)) between 3 and 60),
  preco_cents   integer not null check (preco_cents between 50 and 20000),
  restaurante   text check (restaurante is null or length(btrim(restaurante)) between 2 and 80),
  ativo         boolean not null default true,
  nota          text check (nota is null or length(nota) <= 200),
  criado_em     timestamptz not null default now(),
  atualizado_em timestamptz not null default now(),
  atualizado_por uuid default auth.uid()
);
create index if not exists prato_cidade_referencias_prato on public.prato_cidade_referencias (lower(prato));

-- 3) Registo das pesquisas do Amigo ---------------------------------------------------------------
create table if not exists public.prato_cidade_pesquisas (
  id                uuid primary key default gen_random_uuid(),
  user_id           uuid,
  conversation_id   uuid,
  prato             text not null,
  resultados        jsonb not null default '[]'::jsonb,
  preco_aprox_cents integer,
  fonte_preco       text,
  criado_em         timestamptz not null default now()
);
create index if not exists prato_cidade_pesquisas_quando on public.prato_cidade_pesquisas (criado_em desc);

-- 4) RLS: só o admin, pela app; a Edge Function usa a chave do servidor --------------------------
alter table public.prato_cidade_referencias enable row level security;
alter table public.prato_cidade_pesquisas enable row level security;
revoke all on public.prato_cidade_referencias from anon;
revoke all on public.prato_cidade_pesquisas from anon;
grant select, insert, update, delete on public.prato_cidade_referencias to authenticated;
grant select on public.prato_cidade_pesquisas to authenticated;

do $$
begin
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'prato_cidade_referencias'
                 and policyname = 'prato_cidade_referencias_admin') then
    create policy prato_cidade_referencias_admin on public.prato_cidade_referencias
      for all to authenticated using (public.is_admin()) with check (public.is_admin());
  end if;
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'prato_cidade_pesquisas'
                 and policyname = 'prato_cidade_pesquisas_admin_ler') then
    create policy prato_cidade_pesquisas_admin_ler on public.prato_cidade_pesquisas
      for select to authenticated using (public.is_admin());
  end if;
end $$;

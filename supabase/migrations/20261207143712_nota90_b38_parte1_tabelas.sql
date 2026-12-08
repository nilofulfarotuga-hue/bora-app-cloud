-- Aplicada em produção a 2026-12-07; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Origem: supabase/migrations/PROPOSTA_20261206_nota90_b38_parte1_tabelas.sql (texto igual ao de produção).
-- PROPOSTA — nota-90-2026-12-05 · bloco B38 · Pede por telefone e paga um familiar
-- PARTE 1 de 3: definições (interruptores DESLIGADOS) e as duas tabelas novas. NÃO APLICADA.
--
-- ⚠️ ISTO MEXE EM PAGAMENTO/DINHEIRO (o bloco todo cria cobranças por link; ESTA parte não
-- cobra nada nem mexe em dinheiro). Autorização: Danilo, 05/12/2026 10:02, "Eu autorizo fazer o
-- que mexe com o dinheiro aí". Nenhum preço, taxa, comissão ou ganho muda: o valor de cada
-- pedido vem SEMPRE da função oficial quote_order_pricing e o pedido nasce pela função oficial
-- create_order (caminho do rascunho payment_drafts → stripe-webhook → finalize-order-from-intent).
--
-- SEM APAGAR NADA (regra da Claude.ai de 06/12/2026 21:15): nenhum DROP; nenhum REVOKE de coisa
-- que já exista (só se fecham as tabelas NOVAS desta parte, que no Supabase nascem abertas).
-- Idempotente: pode correr duas vezes sem mudar nada.
--
-- ORDEM DE APLICAÇÃO (impressões digitais em docs/propostas/nota-90-2026-12-05/b38/PARTES.md)
--   1. PROPOSTA_20261206_nota90_b38_parte1_tabelas.sql      (esta)
--   2. PROPOSTA_20261206_nota90_b38_parte2_funcoes.sql      (DINHEIRO: cotação e pagamento)
--   3. PROPOSTA_20261206_nota90_b38_parte3_cron.sql
--   Depois: deploy da Edge pedido-telefone (verify_jwt = false: a página do link não tem
--   sessão) e da voz-cerebro nova; prova em rollback (b38/PROVA_EM_ROLLBACK_b38.sql); e só
--   então ligar feature_pedido_telefone.
--
-- NÃO TOCA
--   orders, drivers, payment_drafts, client_wallets, wallet_transactions, ledger_entries,
--   bora_tokens, payouts (só leituras, na parte 2), quote_order_pricing, create_order,
--   _create_order_core, post_order_to_ledger, apply_order_financial_split, finalizePurchase,
--   stripe-webhook, finalize-order-from-intent, dispatch-engine. Nunca usa whatsapp_saida.
--
-- COMO SE REVERTE
--   Desligar já, sem migração:
--     select public.admin_update_setting('feature_pedido_telefone', 'false'::jsonb);
--   Desfazer o esquema: docs/propostas/nota-90-2026-12-05/b38/REVERTER_b38.sql (recusa correr
--   com um pedido por telefone a meio de pagar).

-- ════════════════════════════════════════════════════════════════════════════
-- 0. Definições (platform_settings). Os interruptores nascem DESLIGADOS.
-- ════════════════════════════════════════════════════════════════════════════
insert into public.platform_settings (key, value, description, category) values
  ('feature_pedido_telefone', 'false'::jsonb,
   'Pedido por telefone: a atendente de voz monta o pedido, confirma tudo em voz e manda um link de pagamento a quem liga ou a um familiar (nota-90 B38). DINHEIRO: só ligar depois da prova real.',
   'cliente'),
  ('pedido_telefone_criar_conta', 'false'::jsonb,
   'Pedido por telefone: criar uma conta Bora para quem liga e ainda não tem (só com o sim dele na chamada). Desligado: só quem já tem conta pede por telefone.',
   'cliente'),
  ('pedido_telefone_sms_ativo', 'false'::jsonb,
   'Pedido por telefone: mandar o link e os avisos por SMS da Bora (Zadarma). Desligado: as mensagens ficam no painel para a equipa copiar o link e mandar à mão.',
   'cliente'),
  ('pedido_telefone_max_cents', '8000'::jsonb,
   'Pedido por telefone: valor máximo a cobrar por pedido, em cêntimos (8000 = 80 €).',
   'cliente'),
  ('pedido_telefone_link_minutos', '120'::jsonb,
   'Pedido por telefone: minutos em que o link de pagamento vale (depois expira e o pedido não se faz).',
   'cliente'),
  ('pedido_telefone_max_dia_numero', '3'::jsonb,
   'Pedido por telefone: máximo de links de pagamento por dia para o mesmo número que liga.',
   'cliente'),
  ('pedido_telefone_fator_estrada', '1.3'::jsonb,
   'Pedido por telefone: quando não há distância pela estrada, distância em linha reta × este fator (o mesmo cálculo serve a cotação e o pedido).',
   'cliente'),
  ('pedido_telefone_apagar_dias', '30'::jsonb,
   'Pedido por telefone: dias depois de o pedido acabar em que o nome e o telemóvel do familiar, a morada e as notas são apagados (RGPD).',
   'cliente'),
  ('pedido_telefone_link_base_url', to_jsonb('https://app.boraguarda.com/pagar.html?c='::text),
   'Pedido por telefone: princípio do link de pagamento (o código vai colado no fim).',
   'cliente')
on conflict (key) do nothing;

-- ════════════════════════════════════════════════════════════════════════════
-- 1. Os pedidos montados ao telefone.
-- ════════════════════════════════════════════════════════════════════════════
create table if not exists public.pedidos_telefone (
  id                      uuid primary key default gen_random_uuid(),
  criado_em               timestamptz not null default now(),
  atualizado_em           timestamptz not null default now(),
  chamada_id              text,
  telefone_quem_liga      text not null,
  user_id                 uuid not null,
  conta_criada            boolean not null default false,
  nome_quem_liga          text,
  restaurant_id           text not null,
  itens                   jsonb not null default '[]'::jsonb,
  morada                  text,
  dropoff_lat             double precision,
  dropoff_lng             double precision,
  distancia_km            numeric(8,2),
  notas                   text,
  cotacao                 jsonb,
  total_cents             integer,
  cobrar_cents            integer,
  cotado_em               timestamptz,
  confirmado_em           timestamptz,
  resumo_confirmado       text,
  pagador                 text,
  pagador_nome            text,
  pagador_telefone        text,
  avisar_telefone         text,
  codigo                  text,
  link_expira_em          timestamptz,
  estado                  text not null default 'rascunho',
  draft_id                uuid,
  payment_intent_id       text,
  stripe_account          text,
  pagamento_reservado_ate timestamptz,
  order_id                text,
  pago_em                 timestamptz,
  entregue_em             timestamptz,
  cancelado_em            timestamptz,
  motivo                  text,
  is_teste                boolean not null default false,
  dados_apagados_em       timestamptz,
  constraint pedidos_telefone_estado_check check (estado in
    ('rascunho', 'cotado', 'por_pagar', 'a_pagar', 'pago', 'entregue', 'cancelado', 'expirado')),
  constraint pedidos_telefone_pagador_check check (pagador is null or pagador in ('quem_liga', 'familiar')),
  constraint pedidos_telefone_valores_check check (
    (total_cents is null or total_cents >= 0) and (cobrar_cents is null or cobrar_cents >= 0)),
  constraint pedidos_telefone_codigo_check check (codigo is null or codigo ~ '^[0-9a-f]{64}$')
);
create unique index if not exists pedidos_telefone_codigo_uq on public.pedidos_telefone (codigo) where codigo is not null;
create unique index if not exists pedidos_telefone_draft_uq on public.pedidos_telefone (draft_id) where draft_id is not null;
create index if not exists pedidos_telefone_estado_idx on public.pedidos_telefone (estado, atualizado_em);
create index if not exists pedidos_telefone_tel_idx on public.pedidos_telefone (telefone_quem_liga, criado_em);
create index if not exists pedidos_telefone_order_idx on public.pedidos_telefone (order_id) where order_id is not null;

alter table public.pedidos_telefone enable row level security;
revoke all on table public.pedidos_telefone from anon, authenticated;
grant select on table public.pedidos_telefone to authenticated;

do $pol$
begin
  if not exists (select 1 from pg_policies where schemaname = 'public'
                   and tablename = 'pedidos_telefone' and policyname = 'pedidos_telefone_le_admin') then
    create policy pedidos_telefone_le_admin on public.pedidos_telefone
      for select to authenticated
      using (public.is_admin());
  end if;
end $pol$;
-- Sem políticas de escrita: só as funções da parte 2 escrevem. Quem liga não lê esta tabela
-- (o pedido dele aparece na app como qualquer outro, depois de pago).

-- ════════════════════════════════════════════════════════════════════════════
-- 2. As mensagens (link, pago, entregue, cancelado). A Edge pedido-telefone manda-as por SMS
--    da Bora quando pedido_telefone_sms_ativo = true; senão ficam 'sem_canal' no painel.
-- ════════════════════════════════════════════════════════════════════════════
create table if not exists public.pedido_telefone_mensagens (
  id           bigserial primary key,
  pedido_id    uuid not null references public.pedidos_telefone (id) on delete cascade,
  criado_em    timestamptz not null default now(),
  tipo         text not null,
  telefone     text,
  texto        text,
  estado       text not null default 'por_enviar',
  tentativas   integer not null default 0,
  enviada_em   timestamptz,
  erro         text,
  constraint pedido_telefone_mensagens_tipo_check check (tipo in ('link', 'pago', 'pago_familiar', 'entregue', 'cancelado')),
  constraint pedido_telefone_mensagens_estado_check check (estado in ('por_enviar', 'enviada', 'falhou', 'sem_canal', 'apagada'))
);
create unique index if not exists pedido_telefone_mensagens_uq
  on public.pedido_telefone_mensagens (pedido_id, tipo, coalesce(telefone, ''));
create index if not exists pedido_telefone_mensagens_estado_idx
  on public.pedido_telefone_mensagens (estado, criado_em);

alter table public.pedido_telefone_mensagens enable row level security;
revoke all on table public.pedido_telefone_mensagens from anon, authenticated;
grant select on table public.pedido_telefone_mensagens to authenticated;
revoke all on sequence public.pedido_telefone_mensagens_id_seq from anon, authenticated;

do $pol$
begin
  if not exists (select 1 from pg_policies where schemaname = 'public'
                   and tablename = 'pedido_telefone_mensagens' and policyname = 'pedido_telefone_mensagens_le_admin') then
    create policy pedido_telefone_mensagens_le_admin on public.pedido_telefone_mensagens
      for select to authenticated
      using (public.is_admin());
  end if;
end $pol$;

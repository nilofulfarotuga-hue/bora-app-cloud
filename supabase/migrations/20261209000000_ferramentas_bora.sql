-- Ferramentas Bora (missão ferramentas-bora-2026-12-08): Professora Bora, Tradutor Bora e Em Dia.
-- As apps web (bora-professor.pages.dev, bora-tradutor.pages.dev) só funcionam com conta Bora:
--  - aberta pelo Bora App: a app pede um bilhete de uso único (ferramentas_criar_bilhete) e abre o
--    link com ele; a página troca-o por uma "entrada" (chave aleatória guardada no navegador; aqui só
--    fica o sha256). Zero escrita para o cliente.
--  - aberta fora da app: código de 6 números que o Bora App mostra (válido 10 min) ou email+senha.
-- Minutos grátis por dia POR PESSOA (user_id) e por ferramenta, configuráveis no painel, mais um teto
-- global por dia para o custo do Gemini não fugir. Comprar mais minutos fica preparado e DESLIGADO
-- (compra_ligada=false); a parte que mexe em saldo é uma proposta à parte, só com o "autorizo".
-- Ninguém de fora lê ou escreve nestas tabelas: RLS ligado e sem políticas; a Edge Function
-- `ferramentas` (service_role) chama as funções ferramentas_*; o Bora App só chama
-- ferramentas_criar_bilhete e ferramentas_meu_uso; o painel usa admin_ferramentas_*.

create table if not exists public.ferramentas_definicoes (
  chave text primary key,
  valor jsonb not null,
  descricao text not null default '',
  atualizado_em timestamptz not null default now()
);

insert into public.ferramentas_definicoes (chave, valor, descricao) values
  ('professora_ligada', 'true', 'Professora Bora aparece no Bora App e aceita aulas'),
  ('tradutor_ligado', 'true', 'Tradutor Bora aparece no Bora App e aceita traduções'),
  ('emdia_ligado', 'true', 'Cartão do Em Dia aparece na categoria Ferramentas'),
  ('minutos_dia_professora', '10', 'Minutos grátis de aula por dia, por pessoa'),
  ('minutos_dia_tradutor_premium', '10', 'Minutos grátis por dia do tradutor premium (voz do Gemini Live), por pessoa'),
  ('traducoes_dia_poupanca', '300', 'Traduções por dia no modo poupança (voz do telemóvel + texto), por pessoa'),
  ('minutos_dia_total', '600', 'Teto de minutos Live por dia, somando todas as pessoas (Professora + tradutor premium)'),
  ('traducoes_dia_total', '20000', 'Teto de traduções do modo poupança por dia, somando todas as pessoas'),
  ('sessoes_dia_pessoa', '40', 'Ligações ao Gemini Live por dia por pessoa (inclui religar)'),
  ('minutos_sessao_max', '30', 'Duração máxima de uma ligação ao Gemini Live (minutos)'),
  ('modelo_live_professora', '"models/gemini-4-live"', 'Modelo Gemini Live da Professora'),
  ('modelo_live_tradutor', '"models/gemini-4-live"', 'Modelo Gemini Live do tradutor premium'),
  ('modelo_texto_poupanca', '"models/gemini-2.5-flash-lite"', 'Modelo de texto do modo poupança'),
  ('custo_minuto_live_usd', '0.03', 'Custo estimado de 1 minuto de Gemini Live (USD)'),
  ('custo_traducao_texto_usd', '0.00004', 'Custo estimado de 1 tradução do modo poupança (USD)'),
  ('compra_ligada', 'false', 'Comprar mais minutos (desligado até o Danilo autorizar)'),
  ('compra_minutos_pacote', '10', 'Minutos de cada pacote extra'),
  ('compra_preco_pacote_moedas', '30', 'Preço de um pacote extra em moedas Bora (proposta, desligado)'),
  ('assinatura_ligada', 'false', 'Assinatura mensal de minutos (desligado até o Danilo autorizar)')
on conflict (chave) do nothing;

-- entradas das apps web (uma por navegador): só o sha256 da chave aleatória
create table if not exists public.ferramentas_entradas (
  entrada_hash text primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  como text not null check (como in ('bilhete', 'codigo', 'senha')),
  ip text,
  criada_em timestamptz not null default now(),
  vista_em timestamptz not null default now(),
  revogada boolean not null default false
);
create index if not exists ferramentas_entradas_user on public.ferramentas_entradas (user_id);

-- bilhetes de uso único criados pelo Bora App (link = 32 hex, 5 min; codigo = 6 números, 10 min)
create table if not exists public.ferramentas_bilhetes (
  bilhete_hash text primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  tipo text not null check (tipo in ('link', 'codigo')),
  expira_em timestamptz not null,
  usado_em timestamptz,
  criado_em timestamptz not null default now()
);
create index if not exists ferramentas_bilhetes_user on public.ferramentas_bilhetes (user_id, criado_em);

create table if not exists public.ferramentas_tentativas (
  id bigint generated always as identity primary key,
  ip text,
  criado_em timestamptz not null default now()
);
create index if not exists ferramentas_tentativas_ip on public.ferramentas_tentativas (ip, criado_em);

-- uso: uma linha por ligação Live (segundos) ou por dia do modo poupança (pedidos)
create table if not exists public.ferramentas_uso (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  ferramenta text not null check (ferramenta in ('professora', 'tradutor_premium', 'tradutor_poupanca')),
  dia date not null default (now() at time zone 'Europe/Lisbon')::date,
  iniciada_em timestamptz not null default now(),
  ultimo_pulso_em timestamptz not null default now(),
  segundos integer not null default 0 check (segundos >= 0),
  pedidos integer not null default 0 check (pedidos >= 0),
  ip text
);
create index if not exists ferramentas_uso_dia on public.ferramentas_uso (dia, ferramenta);
create index if not exists ferramentas_uso_user_dia on public.ferramentas_uso (user_id, dia, ferramenta);

create table if not exists public.ferramentas_progresso (
  user_id uuid not null references auth.users(id) on delete cascade,
  ferramenta text not null check (ferramenta in ('professora', 'tradutor')),
  dados jsonb not null default '{}'::jsonb,
  atualizado_em timestamptz not null default now(),
  primary key (user_id, ferramenta),
  constraint ferramentas_progresso_tamanho check (pg_column_size(dados) < 600000)
);

create table if not exists public.ferramentas_bloqueios (
  user_id uuid primary key references auth.users(id) on delete cascade,
  motivo text not null default '',
  ativo boolean not null default true,
  criado_em timestamptz not null default now()
);

-- minutos extra (comprados) por pessoa e por dia; só se escreve quando a compra for ligada
create table if not exists public.ferramentas_extras (
  id bigint generated always as identity primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  ferramenta text not null check (ferramenta in ('professora', 'tradutor_premium')),
  dia date not null default (now() at time zone 'Europe/Lisbon')::date,
  segundos integer not null check (segundos > 0),
  origem text not null default 'compra',
  criado_em timestamptz not null default now()
);
create index if not exists ferramentas_extras_user_dia on public.ferramentas_extras (user_id, dia);

alter table public.ferramentas_definicoes enable row level security;
alter table public.ferramentas_entradas enable row level security;
alter table public.ferramentas_bilhetes enable row level security;
alter table public.ferramentas_tentativas enable row level security;
alter table public.ferramentas_uso enable row level security;
alter table public.ferramentas_progresso enable row level security;
alter table public.ferramentas_bloqueios enable row level security;
alter table public.ferramentas_extras enable row level security;
revoke all on public.ferramentas_definicoes, public.ferramentas_entradas, public.ferramentas_bilhetes,
  public.ferramentas_tentativas, public.ferramentas_uso, public.ferramentas_progresso,
  public.ferramentas_bloqueios, public.ferramentas_extras from anon, authenticated;

-- As funções estão em 20261209000100_ferramentas_bora_funcoes.sql. As definições vivem em
-- platform_settings (chaves ferramentas_*, adendo do Danilo 08/12 22:20); a tabela ferramentas_definicoes
-- ficou criada mas não é lida por nada (fica para remover numa limpeza).

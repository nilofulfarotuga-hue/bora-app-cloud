-- ╔══════════════════════════════════════════════════════════════════════════╗
-- ║ SUBSTITUÍDA a 06/12/2026 (ordem da Claude.ai das 21:15). NÃO APLICAR ESTE ║
-- ║ FICHEIRO: apaga e recria objetos e o Supabase pede confirmação humana.     ║
-- ║ Aplicar as partes PROPOSTA_20261206_nota90_<bloco>_parteN, pela ordem e    ║
-- ║ com as impressões digitais de docs/propostas/nota-90-2026-12-05/          ║
-- ║ b14-b15-sem-drop/PARTES.md. Fica aqui só como histórico (e para a prova  ║
-- ║ que compara as partes novas com esta versão).                             ║
-- ╚══════════════════════════════════════════════════════════════════════════╝
-- =============================================================================
-- PROPOSTA · nota-90 · B15 + adendo 3 · Tempos justos e garantia de pontualidade
-- ISTO MEXE EM PAGAMENTO/DINHEIRO (a parte 7 dá tokens ao cliente). NÃO APLICADA.
-- Autorização: Danilo, 05/12/2026 10:02 ("Eu autorizo fazer o que mexe com o dinheiro aí")
-- e adendo 3 das 10:27. Quem aplica é o dono; nasce tudo DESLIGADO.
--
-- O QUE FAZ
--  1. Definições (platform_settings): dois interruptores DESLIGADOS
--     (feature_tempos_justos, feature_garantia_pontualidade) e os números da regra.
--  2. Robô "tempos justos" (só SQL, sem IA): todas as noites calcula, por loja, dia da
--     semana e faixa (manhã, almoço 12–15, tarde, jantar 19–22, noite), a mediana e o
--     percentil 80 de: aceitação da loja, preparação até sair da loja, recolha (do
--     estafeta aceitar até sair da loja) e total (do pedido à porta). Guarda em
--     tempos_justos_lojas. Sem pedidos de teste, de demonstração, agendados, para
--     levantar na loja, nem os que o estafeta reportou como atraso do cliente.
--  3. Referências públicas por loja e por tipo de loja (tempos_justos_referencias),
--     editáveis no painel. As sementes por tipo foram conferidas com os tempos reais de
--     produção (06/12/2026); as de tipos com menos de 8 entregas ficam conferido=false.
--  4. Promessa de entrega, calculada SÓ no servidor: intervalo "de–até" em minutos.
--     de = mediana, até = percentil 80 (arredondados a 5), mais a carga do momento e a
--     estrada; nunca abaixo da referência; cadeias ao fim de semana, almoço e jantar,
--     nunca abaixo de 40–50 min.
--  5. A promessa fica gravada por pedido (pedido_promessas) por um gatilho AFTER INSERT
--     em orders, que nunca faz falhar a criação do pedido (apanha o erro e regista-o).
--  6. Os botões "+ minutos" do parceiro (que mexem em orders.ready_at_promised) passam a
--     empurrar a promessa mostrada e a avisar o cliente; para a garantia só contam até
--     um teto (padrão +15 min por pedido). De fábrica a loja nunca tira um pedido da
--     garantia a adiar (tempos_justos_hora_marcada_min = 0).
--  7. Garantia de pontualidade: pedido entregue mais de 15 min depois do FIM do
--     intervalo prometido dá 200 tokens (1 €) ao cliente, pela função oficial
--     add_tokens (a mesma da entrega; validade de 60 dias), uma vez por pedido, no
--     máximo uma vez por dia por cliente, com teto mensal (padrão 12 000 tokens = 60 €).
--     Corre num cron de 5 em 5 minutos sobre pedidos já entregues: uma falha aqui nunca
--     impede uma entrega. Fica desligada sozinha enquanto o robô não tiver 7 dias de
--     dados e enquanto menos de 85% dos pedidos dos últimos 7 dias chegarem a horas.
--  8. Funções do painel admin (ver, editar referências) e crons.
--  9. Fecho do contabilista: os tokens da garantia passam a ter linha própria
--     ("garantia_pontualidade") em vez de cair em "outros". Só se ACRESCENTA uma linha ao
--     CASE de fecho_contabilista_extras (ver a parte 11); nada mais nessa função muda.
--
-- CORREÇÕES DA REVISÃO DE DINHEIRO (06/12/2026, e2e_log 23472 e 23740)
--  · O relógio da promessa começa no PAGAMENTO CONFIRMADO (MB WAY e cartão por aprovar) ou
--    na criação (dinheiro e pagos logo): a espera do MB WAY já não conta contra a promessa.
--  · O teto do mês conta pelo mês de Lisboa em que o token é DADO (coluna mes_pago), o mesmo
--    mês em que o fecho do contabilista o mostra (bora_tokens.created_at).
--  · "+ minutos" da loja: o cliente recebe UM aviso só (se a função da loja já o avisou na
--    mesma transação, a promessa não manda outro).
--  · Sementes das referências por tipo ajustadas ao real (mediana e P80 de produção, 90 dias).
--
-- NÃO TOCA em: _create_order_core, quote_order_pricing, post_order_to_ledger,
-- apply_order_financial_split, dispatch, preços, taxas, comissões, ganhos, carteira,
-- stripe-webhook. Não escreve em orders, drivers, wallets, ledger_entries. Em bora_tokens só
-- entra pela função oficial add_tokens.
--
-- COMO SE REVERTE (por esta ordem)
--   update public.platform_settings set value = 'false'::jsonb
--    where key in ('feature_garantia_pontualidade', 'feature_tempos_justos');   -- pára logo
--   select cron.unschedule('garantia-pontualidade'); select cron.unschedule('tempos-justos-recalcular');
--   drop trigger if exists zzzzz_pedido_promessa_gravar on public.orders;
--   drop trigger if exists zzzzz_pedido_promessa_pago on public.orders;
--   drop trigger if exists zzzzz_pedido_promessa_adiar on public.orders;
--   drop trigger if exists zzzzz_pedido_promessa_avisar on public.orders;
--   -- fecho do contabilista: tirar só a linha acrescentada (volta a "outros"):
--   --   do $r$ declare d text := pg_get_functiondef('public.fecho_contabilista_extras(integer,integer)'::regprocedure);
--   --   begin execute regexp_replace(d, '\n\s*when bt\.source_order_id like ''garantia-pontualidade-%'' then ''garantia_pontualidade''', ''); end $r$;
--   -- tokens já dados: lista em garantia_pontualidade_pagamentos (estado = 'pago', token_id);
--   -- anular um a um com a função oficial admin_revoke_token_grant(token_id, 'motivo').
--   -- as tabelas podem ficar (são histórico); para as tirar: drop table ... (6 tabelas abaixo)
--   -- e drop function das funções desta proposta.
--
-- Idempotente: pode correr duas vezes.
-- =============================================================================

-- ── 1. Definições ────────────────────────────────────────────────────────────
insert into public.platform_settings (key, value, description, category) values
  ('feature_tempos_justos', 'false'::jsonb,
   'Tempos justos: a app mostra o tempo de entrega como intervalo calculado pelo servidor ("35–45 min · até às 13:10") a partir dos tempos reais de cada loja, e a promessa fica gravada em cada pedido. Desligado, cada ecrã mostra o tempo de antes.', 'tempos_justos'),
  ('feature_garantia_pontualidade', 'false'::jsonb,
   'DINHEIRO. Garantia de pontualidade: pedido entregue mais de 15 min depois do fim do intervalo prometido dá tokens ao cliente. Mesmo ligada, só paga depois de 7 dias de dados e com pelo menos 85% dos pedidos a horas.', 'tempos_justos'),
  ('tempos_justos_min_entregas', '8'::jsonb,
   'Tempos justos: mínimo de entregas numa faixa para os tempos dessa faixa contarem. Abaixo disto usa-se a faixa geral da loja e depois a referência.', 'tempos_justos'),
  ('tempos_justos_janela_dias', '90'::jsonb,
   'Tempos justos: quantos dias para trás o robô olha quando calcula a mediana e o percentil 80.', 'tempos_justos'),
  ('tempos_justos_cadeias', '["mcdonalds-guarda","burgerking-guarda","kfc-guarda"]'::jsonb,
   'Tempos justos: lojas que são cadeias (lista de ids). Ao fim de semana, ao almoço e ao jantar, nunca prometem menos do que o intervalo das cadeias.', 'tempos_justos'),
  ('tempos_justos_cadeia_fds_de_min', '40'::jsonb,
   'Tempos justos: início mínimo (minutos) do intervalo das cadeias ao fim de semana, almoço e jantar.', 'tempos_justos'),
  ('tempos_justos_cadeia_fds_ate_min', '50'::jsonb,
   'Tempos justos: fim mínimo (minutos) do intervalo das cadeias ao fim de semana, almoço e jantar.', 'tempos_justos'),
  ('tempos_justos_fator_estrada_pct', '130'::jsonb,
   'Tempos justos: a distância em linha reta da loja ao cliente vezes esta percentagem dá a distância pela estrada (130 = mais 30%).', 'tempos_justos'),
  ('tempos_justos_carga_min_por_pedido', '3'::jsonb,
   'Tempos justos: minutos somados à promessa por cada pedido que a loja já tem em curso.', 'tempos_justos'),
  ('tempos_justos_carga_sem_estafeta_min', '10'::jsonb,
   'Tempos justos: minutos somados à promessa quando não há estafeta online, ou há mais do dobro de pedidos na rua do que estafetas.', 'tempos_justos'),
  ('tempos_justos_carga_teto_min', '15'::jsonb,
   'Tempos justos: máximo de minutos que a carga do momento pode somar à promessa.', 'tempos_justos'),
  ('tempos_justos_adiamento_teto_min', '15'::jsonb,
   'Tempos justos: quantos minutos, no total por pedido, os "+ minutos" da loja empurram o fim do intervalo que conta para a garantia. O cliente é sempre avisado da hora nova; acima deste teto a garantia continua a contar pela hora antiga mais o teto.', 'tempos_justos'),
  ('tempos_justos_hora_marcada_min', '0'::jsonb,
   'Garantia de pontualidade: 0 = a loja NUNCA tira um pedido da garantia a adiar (regra de fábrica). Com N maior que 0, o pedido em que a loja marca o "pronto" para mais de N minutos depois do fim prometido passa a contar como encomenda com hora marcada e fica fora da garantia.', 'tempos_justos'),
  ('garantia_pontualidade_tokens', '200'::jsonb,
   'DINHEIRO. Garantia de pontualidade: tokens dados ao cliente por pedido atrasado (200 tokens = 1 €). O servidor nunca dá mais de 1000 por pedido.', 'tempos_justos'),
  ('garantia_pontualidade_atraso_min', '15'::jsonb,
   'Garantia de pontualidade: minutos depois do FIM do intervalo prometido a partir dos quais o pedido conta como atrasado.', 'tempos_justos'),
  ('garantia_pontualidade_teto_mensal_tokens', '12000'::jsonb,
   'DINHEIRO. Garantia de pontualidade: teto do mês em tokens para todos os clientes juntos (12 000 tokens = 60 €). Ao chegar ao teto não paga mais nesse mês e avisa o painel.', 'tempos_justos'),
  ('garantia_pontualidade_min_dias_dados', '7'::jsonb,
   'Garantia de pontualidade: dias que o robô dos tempos justos tem de ter corrido antes de a garantia poder pagar.', 'tempos_justos'),
  ('garantia_pontualidade_min_pct_a_horas', '85'::jsonb,
   'Garantia de pontualidade: percentagem mínima de pedidos dos últimos 7 dias entregues dentro da promessa. Abaixo disto a garantia desliga-se sozinha.', 'tempos_justos'),
  ('garantia_pontualidade_min_pedidos_7d', '10'::jsonb,
   'Garantia de pontualidade: mínimo de pedidos com promessa nos últimos 7 dias para a percentagem contar. Com menos, a garantia fica desligada.', 'tempos_justos')
on conflict (key) do nothing;

-- ── 2. Tabelas ───────────────────────────────────────────────────────────────
-- dia_semana: 1 = segunda … 7 = domingo; 0 = todos os dias. faixa 'todas' = o dia inteiro.
create table if not exists public.tempos_justos_lojas (
  restaurant_id   text        not null,
  dia_semana      smallint    not null check (dia_semana between 0 and 7),
  faixa           text        not null check (faixa in ('todas', 'manha', 'almoco', 'tarde', 'jantar', 'noite')),
  n               integer     not null,
  aceit_med       numeric,
  aceit_p80       numeric,
  prep_med        numeric,
  prep_p80        numeric,
  recolha_med     numeric,
  recolha_p80     numeric,
  total_med       numeric     not null,
  total_p80       numeric     not null,
  semestrada_med  numeric,
  semestrada_p80  numeric,
  calculado_em    timestamptz not null default now(),
  primary key (restaurant_id, dia_semana, faixa)
);
comment on table public.tempos_justos_lojas is
  'Tempos justos (nota-90 B15): mediana e percentil 80, em minutos, dos tempos reais por loja, dia da semana e faixa. Recalculada todas as noites por tempos_justos_recalcular().';

create table if not exists public.tempos_justos_corridas (
  id          bigserial   primary key,
  correu_em   timestamptz not null default now(),
  dia_lisboa  date        not null default ((now() at time zone 'Europe/Lisbon')::date),
  pedidos     integer     not null default 0,
  lojas       integer     not null default 0,
  linhas      integer     not null default 0
);
comment on table public.tempos_justos_corridas is
  'Tempos justos: uma linha por corrida do robô. Os dias diferentes aqui são os "dias de dados" que a garantia exige.';

create table if not exists public.tempos_justos_referencias (
  id             bigserial   primary key,
  restaurant_id  text,
  tipo_loja      text,
  de_min         integer     not null check (de_min between 5 and 240),
  ate_min        integer     not null check (ate_min between 10 and 300),
  fonte          text        not null default 'manual',
  conferido      boolean     not null default false,
  nota           text,
  atualizado_em  timestamptz not null default now(),
  atualizado_por uuid,
  constraint tempos_justos_referencias_alvo check ((restaurant_id is null) <> (tipo_loja is null)),
  constraint tempos_justos_referencias_ordem check (ate_min > de_min)
);
create unique index if not exists tempos_justos_referencias_loja_uq
  on public.tempos_justos_referencias (restaurant_id) where restaurant_id is not null;
create unique index if not exists tempos_justos_referencias_tipo_uq
  on public.tempos_justos_referencias (tipo_loja) where tipo_loja is not null;
comment on table public.tempos_justos_referencias is
  'Tempos justos: tempo de entrega que a Glovo e a Uber Eats mostram ao público, por loja (restaurant_id) ou por tipo de loja (restaurants.category). A promessa nunca fica abaixo disto. conferido=false = semente ainda por conferir.';

-- Sementes por tipo de loja, CONFERIDAS com produção a 06/12/2026 (SELECT de só leitura,
-- docs/propostas/nota-90-2026-12-05/b15/producao_mediana_p80.sql, parte 2): entregas reais dos
-- últimos 90 dias, do pedido à porta, sem teste/demo/agendados/levantar.
--   de = mediana arredondada a 5; até = percentil 80 arredondado a 5 PARA CIMA (a promessa
--   nunca fica mais curta do que o real).
--   restaurant   n=52 (10 lojas)  mediana 39,3  P80 53,9  → 40–55 (era 30–40: prometia pouco)
--   supermarket  n=22 (2 lojas)   mediana 38,1  P80 62,2  → 40–65 (era 45–60)
--   festas       n=5  (1 loja)    mediana 61,7  P80 69,2  → 60–70 (poucos dados, mas o real
--                                                           está ACIMA da semente: sobe)
--   pharmacy     n=3  (2 lojas)   mediana 19,1  P80 28,4  → fica 30–45 (poucos dados e o real
--                                                           está abaixo: não se encurta)
--   store, beauty: sem nenhuma entrega real → ficam 40–55, por conferir.
-- Só as de 8 ou mais entregas (o mesmo mínimo do robô) ficam conferido=true.
insert into public.tempos_justos_referencias (tipo_loja, de_min, ate_min, fonte, conferido, nota) values
  ('restaurant',  40, 55, 'producao_90d', true,  'Conferida com produção a 06/12/2026: 52 entregas, mediana 39,3 min, P80 53,9 min.'),
  ('supermarket', 40, 65, 'producao_90d', true,  'Conferida com produção a 06/12/2026: 22 entregas, mediana 38,1 min, P80 62,2 min.'),
  ('festas',      60, 70, 'producao_90d', false, 'Produção a 06/12/2026: só 5 entregas (mediana 61,7, P80 69,2). Subida ao real; conferir quando houver 8.'),
  ('pharmacy',    30, 45, 'semente',      false, 'Produção a 06/12/2026: só 3 entregas (mediana 19,1, P80 28,4). Fica a semente; conferir quando houver 8.'),
  ('store',       40, 55, 'semente',      false, 'Produção a 06/12/2026: nenhuma entrega real. Semente a conferir.'),
  ('beauty',      40, 55, 'semente',      false, 'Produção a 06/12/2026: nenhuma entrega real. Semente a conferir.')
on conflict (tipo_loja) where tipo_loja is not null do nothing;

create table if not exists public.tempos_justos_erros (
  id         bigserial   primary key,
  criado_em  timestamptz not null default now(),
  onde       text        not null,
  ref        text,
  erro       text        not null
);
comment on table public.tempos_justos_erros is
  'Tempos justos e garantia: erros apanhados pelos gatilhos e crons (nunca se cala um erro; nunca se deixa um erro daqui parar um pedido).';

create table if not exists public.pedido_promessas (
  order_id                text        primary key,
  restaurant_id           text        not null,
  user_id                 uuid,
  criado_em               timestamptz not null default now(),
  de_min                  integer     not null,
  ate_min                 integer     not null,
  prometido_de            timestamptz not null,
  prometido_ate           timestamptz not null,
  prometido_ate_mostrado  timestamptz not null,
  prometido_ate_garantia  timestamptz not null,
  adiado_min_total        integer     not null default 0,
  adiado_min_garantia     integer     not null default 0,
  adiamentos              integer     not null default 0,
  adiado_em               timestamptz,
  -- Só fica true se a definição tempos_justos_hora_marcada_min for maior que 0 (de fábrica é 0:
  -- nunca) e a loja marcar o "pronto" para mais do que esses minutos depois do fim prometido:
  -- aí conta como agendado, fora da garantia. De fábrica a loja não tira nenhum pedido da garantia.
  hora_marcada_loja       boolean     not null default false,
  fonte                   text        not null,
  componentes             jsonb       not null default '{}'::jsonb,
  -- De onde conta o relógio (criado_em): 'criacao' (dinheiro, ou já pago ao criar) ou
  -- 'pagamento' (MB WAY / cartão por aprovar: só conta a partir do pagamento confirmado).
  relogio_origem          text        not null default 'criacao' check (relogio_origem in ('criacao', 'pagamento'))
);
alter table public.pedido_promessas
  add column if not exists relogio_origem text not null default 'criacao' check (relogio_origem in ('criacao', 'pagamento'));
create index if not exists pedido_promessas_user_idx on public.pedido_promessas (user_id);
comment on table public.pedido_promessas is
  'Promessa de entrega gravada no momento do pedido (ou do pagamento confirmado, no MB WAY), calculada pelo servidor. criado_em = início do relógio. prometido_ate = fim do intervalo original; prometido_ate_mostrado = o que o cliente vê (com os adiamentos da loja); prometido_ate_garantia = o fim que conta para a garantia (adiamentos só até ao teto).';

create table if not exists public.garantia_pontualidade_pagamentos (
  order_id       text        primary key,
  user_id        uuid,
  restaurant_id  text,
  dia_lisboa     date        not null,
  -- Mês de Lisboa em que a linha é decidida (= em que o token é dado, se pago). O teto do mês
  -- conta por aqui: é o mesmo mês em que o fecho do contabilista mostra o token.
  mes_pago       date        not null default (date_trunc('month', now() at time zone 'Europe/Lisbon'))::date,
  estado         text        not null check (estado in ('pago', 'limite_diario', 'teto_mensal', 'garantia_desligada',
                                                        'culpa_cliente', 'teste', 'demo', 'agendado', 'sem_cliente')),
  tokens         integer     not null default 0 check (tokens >= 0),
  token_id       uuid,
  atraso_min     numeric     not null,
  detalhe        jsonb       not null default '{}'::jsonb,
  criado_em      timestamptz not null default now()
);
alter table public.garantia_pontualidade_pagamentos
  add column if not exists mes_pago date not null default (date_trunc('month', now() at time zone 'Europe/Lisbon'))::date;
create index if not exists garantia_pontualidade_mes_idx
  on public.garantia_pontualidade_pagamentos (mes_pago) where estado = 'pago';
-- No máximo UMA garantia paga por cliente por dia de Lisboa (a regra fica na própria tabela).
create unique index if not exists garantia_pontualidade_um_por_dia
  on public.garantia_pontualidade_pagamentos (user_id, dia_lisboa) where estado = 'pago';
create index if not exists garantia_pontualidade_dia_idx
  on public.garantia_pontualidade_pagamentos (dia_lisboa);
comment on table public.garantia_pontualidade_pagamentos is
  'Garantia de pontualidade: UMA linha por pedido atrasado avaliado (chave = pedido, por isso nunca paga duas vezes). estado diz se pagou ou porque não pagou.';

alter table public.tempos_justos_lojas              enable row level security;
alter table public.tempos_justos_corridas           enable row level security;
alter table public.tempos_justos_referencias        enable row level security;
alter table public.tempos_justos_erros              enable row level security;
alter table public.pedido_promessas                 enable row level security;
alter table public.garantia_pontualidade_pagamentos enable row level security;

do $politicas$
begin
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'tempos_justos_lojas' and policyname = 'tempos_justos_lojas_admin_le') then
    create policy tempos_justos_lojas_admin_le on public.tempos_justos_lojas for select to authenticated using (public.is_admin());
  end if;
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'tempos_justos_corridas' and policyname = 'tempos_justos_corridas_admin_le') then
    create policy tempos_justos_corridas_admin_le on public.tempos_justos_corridas for select to authenticated using (public.is_admin());
  end if;
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'tempos_justos_referencias' and policyname = 'tempos_justos_referencias_admin_le') then
    create policy tempos_justos_referencias_admin_le on public.tempos_justos_referencias for select to authenticated using (public.is_admin());
  end if;
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'tempos_justos_erros' and policyname = 'tempos_justos_erros_admin_le') then
    create policy tempos_justos_erros_admin_le on public.tempos_justos_erros for select to authenticated using (public.is_admin());
  end if;
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'pedido_promessas' and policyname = 'pedido_promessas_dono_ou_admin_le') then
    create policy pedido_promessas_dono_ou_admin_le on public.pedido_promessas for select to authenticated
      using (user_id = auth.uid() or public.is_admin());
  end if;
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'garantia_pontualidade_pagamentos' and policyname = 'garantia_pontualidade_dono_ou_admin_le') then
    create policy garantia_pontualidade_dono_ou_admin_le on public.garantia_pontualidade_pagamentos for select to authenticated
      using ((user_id = auth.uid() and estado = 'pago') or public.is_admin());
  end if;
end $politicas$;

-- Ninguém escreve nestas tabelas a não ser as funções abaixo (sem políticas de escrita).
revoke all on public.tempos_justos_lojas, public.tempos_justos_corridas, public.tempos_justos_referencias,
              public.tempos_justos_erros, public.pedido_promessas, public.garantia_pontualidade_pagamentos
  from public, anon, authenticated;
grant select on public.tempos_justos_lojas, public.tempos_justos_corridas, public.tempos_justos_referencias,
                public.tempos_justos_erros, public.pedido_promessas, public.garantia_pontualidade_pagamentos
  to authenticated;
grant all on public.tempos_justos_lojas, public.tempos_justos_corridas, public.tempos_justos_referencias,
             public.tempos_justos_erros, public.pedido_promessas, public.garantia_pontualidade_pagamentos
  to service_role;
grant usage, select on sequence public.tempos_justos_corridas_id_seq, public.tempos_justos_referencias_id_seq,
                                public.tempos_justos_erros_id_seq
  to service_role;

-- ── 3. Ajudantes ─────────────────────────────────────────────────────────────
-- Lê um número das definições; valor mal escrito ou fora dos limites nunca passa.
create or replace function public._tj_int(p_key text, p_defeito integer, p_min integer, p_max integer)
returns integer
language sql stable security definer set search_path to 'public'
as $$
  select least(greatest(coalesce(
           (select case when (s.value #>> '{}') ~ '^-?[0-9]{1,7}(\.[0-9]+)?$'
                        then round((s.value #>> '{}')::numeric)::integer end
              from public.platform_settings s where s.key = p_key),
           p_defeito), p_min), p_max);
$$;

create or replace function public._tj_bool(p_key text)
returns boolean
language sql stable security definer set search_path to 'public'
as $$
  select coalesce((select lower(s.value #>> '{}') = 'true' from public.platform_settings s where s.key = p_key), false);
$$;

-- Faixa do dia pela hora de Lisboa: manhã 06–12, almoço 12–15, tarde 15–19, jantar 19–22, noite 22–06.
create or replace function public._tj_faixa(p_quando timestamptz)
returns text
language sql stable set search_path to 'public'
as $$
  select case when x.h between 6 and 11 then 'manha'
              when x.h between 12 and 14 then 'almoco'
              when x.h between 15 and 18 then 'tarde'
              when x.h between 19 and 21 then 'jantar'
              else 'noite' end
    from (select extract(hour from p_quando at time zone 'Europe/Lisbon')::integer as h) x;
$$;

-- Arredonda ao múltiplo de 5 mais próximo.
create or replace function public._tj_round5(p_min numeric)
returns integer
language sql immutable set search_path to 'public'
as $$
  select (round(p_min / 5.0) * 5)::integer;
$$;

create or replace function public._tj_cadeia(p_restaurant_id text)
returns boolean
language sql stable security definer set search_path to 'public'
as $$
  select coalesce((
    select case when jsonb_typeof(s.value) = 'array' then s.value ? p_restaurant_id else false end
      from public.platform_settings s where s.key = 'tempos_justos_cadeias'), false);
$$;

-- Minutos de estrada da loja ao cliente: linha reta × fator de estrada, à velocidade média das
-- definições (eta_avg_speed_kmh, a mesma do tempo de chegada que o servidor já calcula).
create or replace function public._tj_estrada_min(p_lat1 double precision, p_lng1 double precision,
                                                  p_lat2 double precision, p_lng2 double precision)
returns numeric
language sql stable security definer set search_path to 'public'
as $$
  select case
    when p_lat1 is null or p_lng1 is null or p_lat2 is null or p_lng2 is null then null
    else round((
      (6371 * 2 * asin(sqrt(power(sin(radians(p_lat2 - p_lat1) / 2), 2)
        + cos(radians(p_lat1)) * cos(radians(p_lat2)) * power(sin(radians(p_lng2 - p_lng1) / 2), 2))))
      * public._tj_int('tempos_justos_fator_estrada_pct', 130, 100, 200) / 100.0
      / public._tj_int('eta_avg_speed_kmh', 28, 5, 90) * 60)::numeric, 1)
  end;
$$;

-- Atraso por culpa do cliente. A única marca que existe no esquema é o problema que o
-- estafeta reporta na entrega (complaints, com o motivo entre parênteses no texto):
-- "cliente_ausente" (não atende / não está) e "morada_errada".
create or replace function public._tj_culpa_cliente(p_order_id text)
returns boolean
language sql stable security definer set search_path to 'public'
as $$
  select exists (
    select 1 from public.complaints c
     where c.related_order_id = p_order_id
       and c.reporter_role = 'driver'
       and (c.body ilike '%(cliente_ausente)%' or c.body ilike '%(morada_errada)%'));
$$;

-- Regista um erro sem nunca o deixar subir (um erro daqui não pode parar um pedido).
create or replace function public._tj_erro(p_onde text, p_ref text, p_erro text)
returns void
language plpgsql security definer set search_path to 'public'
as $$
begin
  insert into public.tempos_justos_erros (onde, ref, erro) values (p_onde, p_ref, left(coalesce(p_erro, '?'), 500));
exception when others then
  raise warning '[tempos_justos] % (%): % · e não consegui registar: %', p_onde, p_ref, p_erro, sqlerrm;
end $$;

-- A promessa aplica-se a este pedido? Entregas de restaurante e de loja, com loja conhecida,
-- não agendadas, que não são para levantar. Lojas PARCEIRAS que não são de comida (por
-- marcação: a loja escolhe o dia e a hora) ficam de fora.
create or replace function public._promessa_aplica(o public.orders)
returns boolean
language sql stable security definer set search_path to 'public'
as $$
  select o.restaurant_id is not null
     and o.service_type in ('restaurant', 'storeShopping')
     and coalesce(o.order_type, '') <> 'takeaway'
     and o.scheduled_for is null
     and not (coalesce(o.is_partner_store, false) and public._loja_nao_comida(o.restaurant_id));
$$;

-- ── 4. Robô dos tempos justos ────────────────────────────────────────────────
-- Um pedido entregue = uma linha com os tempos em minutos. O relógio começa onde começa o da
-- promessa: pedido_promessas.criado_em (pagamento confirmado no MB WAY) quando existe, senão
-- orders.created_at (pedidos antigos, feitos sem promessa: aí a espera do MB WAY entra na conta,
-- o que só alarga a promessa; nunca a encurta). Carimbos usados:
--   aceitação  = orders.accepted_at (ou o 1.º evento 'preparing') − início do relógio
--   preparação = 1.º evento 'pickedUp'/'onTheWay' (saiu da loja) − aceitação
--   recolha    = saiu da loja − 1.º evento 'driverAccepted'
--                (inclui o caminho do estafeta até à loja E a espera dele na loja: não há
--                carimbo de "chegou à loja" e driver_locations só guarda a última posição;
--                medir a espera exigia mexer na app do estafeta / despacho — fica de fora)
--   total      = orders.delivered_at − início do relógio
--   semestrada = total − minutos de estrada loja→cliente (o que a loja e a recolha demoram)
create or replace function public._tempos_justos_pedidos(p_dias integer)
returns table (order_id text, restaurant_id text, dia_semana integer, faixa text,
               aceit_min numeric, prep_min numeric, recolha_min numeric, total_min numeric, semestrada_min numeric)
language sql stable security definer set search_path to 'public'
as $$
  with base as (
    select o.id, o.restaurant_id, o.created_at, o.delivered_at,
           coalesce(pp.criado_em, o.created_at) as inicio,
           coalesce(o.accepted_at, ev.preparing) as aceite,
           ev.estafeta_aceitou, ev.saiu,
           public._tj_estrada_min(r.lat, r.lng, o.dropoff_lat::double precision, o.dropoff_lng::double precision) as estrada
      from public.orders o
      join public.restaurants r on r.id = o.restaurant_id
      left join public.pedido_promessas pp on pp.order_id = o.id
      left join lateral (
        select min(e.occurred_at) filter (where e.to_status = 'preparing')                as preparing,
               min(e.occurred_at) filter (where e.to_status = 'driverAccepted')           as estafeta_aceitou,
               min(e.occurred_at) filter (where e.to_status in ('pickedUp', 'onTheWay'))  as saiu
          from public.order_status_events e
         where e.order_id = o.id) ev on true
     where o.status = 'delivered'
       and o.delivered_at is not null
       and o.created_at >= now() - make_interval(days => greatest(coalesce(p_dias, 90), 1))
       and not coalesce(o.is_test_order, false)
       and o.scheduled_for is null
       and o.service_type in ('restaurant', 'storeShopping')
       and coalesce(o.order_type, '') <> 'takeaway'
       and o.delivered_at - o.created_at between interval '5 minutes' and interval '180 minutes'
       and not public.is_demo_user(o.user_id)
       and not public.is_demo_restaurant(o.restaurant_id)
       and not public._tj_culpa_cliente(o.id)
  )
  select b.id, b.restaurant_id,
         extract(isodow from b.created_at at time zone 'Europe/Lisbon')::integer,
         public._tj_faixa(b.created_at),
         case when b.aceite >= b.inicio
              then round((extract(epoch from (b.aceite - b.inicio)) / 60.0)::numeric, 1) end,
         case when b.saiu >= b.aceite
              then round((extract(epoch from (b.saiu - b.aceite)) / 60.0)::numeric, 1) end,
         case when b.saiu >= b.estafeta_aceitou
              then round((extract(epoch from (b.saiu - b.estafeta_aceitou)) / 60.0)::numeric, 1) end,
         round((extract(epoch from (b.delivered_at - b.inicio)) / 60.0)::numeric, 1),
         case when b.estrada is not null
              then greatest(round((extract(epoch from (b.delivered_at - b.inicio)) / 60.0)::numeric - b.estrada, 1), 5) end
    from base b;
$$;

create or replace function public.tempos_justos_recalcular()
returns jsonb
language plpgsql security definer set search_path to 'public'
as $$
declare
  v_dias    integer;
  v_pedidos integer;
  v_lojas   integer;
  v_linhas  integer;
begin
  -- Guarda: admin pelo JWT, ou ligação direta (cron). Nunca current_user.
  if not (coalesce(public.is_admin(), false) or session_user = 'postgres') then
    raise exception 'so_admin' using errcode = '42501';
  end if;
  v_dias := public._tj_int('tempos_justos_janela_dias', 90, 7, 365);

  delete from public.tempos_justos_lojas where true;
  insert into public.tempos_justos_lojas
    (restaurant_id, dia_semana, faixa, n, aceit_med, aceit_p80, prep_med, prep_p80,
     recolha_med, recolha_p80, total_med, total_p80, semestrada_med, semestrada_p80, calculado_em)
  select t.restaurant_id, coalesce(t.dia_semana, 0), coalesce(t.faixa, 'todas'), count(*),
         round((percentile_cont(0.5) within group (order by t.aceit_min))::numeric, 1),
         round((percentile_cont(0.8) within group (order by t.aceit_min))::numeric, 1),
         round((percentile_cont(0.5) within group (order by t.prep_min))::numeric, 1),
         round((percentile_cont(0.8) within group (order by t.prep_min))::numeric, 1),
         round((percentile_cont(0.5) within group (order by t.recolha_min))::numeric, 1),
         round((percentile_cont(0.8) within group (order by t.recolha_min))::numeric, 1),
         round((percentile_cont(0.5) within group (order by t.total_min))::numeric, 1),
         round((percentile_cont(0.8) within group (order by t.total_min))::numeric, 1),
         round((percentile_cont(0.5) within group (order by t.semestrada_min))::numeric, 1),
         round((percentile_cont(0.8) within group (order by t.semestrada_min))::numeric, 1),
         now()
    from public._tempos_justos_pedidos(v_dias) t
   group by grouping sets ((t.restaurant_id, t.dia_semana, t.faixa), (t.restaurant_id, t.faixa), (t.restaurant_id));
  get diagnostics v_linhas = row_count;
  -- A linha "loja inteira" (dia 0, faixa 'todas') tem todos os pedidos da loja.
  select coalesce(sum(l.n), 0)::integer, count(*)::integer into v_pedidos, v_lojas
    from public.tempos_justos_lojas l where l.dia_semana = 0 and l.faixa = 'todas';

  insert into public.tempos_justos_corridas (pedidos, lojas, linhas) values (v_pedidos, v_lojas, v_linhas);
  return jsonb_build_object('ok', true, 'pedidos', v_pedidos, 'lojas', v_lojas, 'linhas', v_linhas, 'janela_dias', v_dias);
end $$;

-- ── 5. A promessa (uma função só, no servidor) ───────────────────────────────
-- Devolve {de_min, ate_min, fonte, estrada_min, carga_min, ...} ou null se a loja não existe.
--   com dados da loja: de = arred5(mediana sem estrada + estrada + carga)
--                      até = arred5(percentil 80 sem estrada + estrada + carga)
--   ordem dos dados:   dia+faixa → faixa (todos os dias) → loja inteira (cada um só com n ≥ mínimo)
--   sem dados:         a referência pública da loja, depois a do tipo de loja, mais a carga
--   sem nada:          a conta de sempre da app (estrada + 8 min de preparação, janela de 10)
--   mínimos:           nunca abaixo da referência; cadeias ao sábado e domingo, almoço e jantar,
--                      nunca abaixo de 40–50; o fim fica sempre pelo menos 10 min depois do início.
create or replace function public._promessa_entrega_calcular(
  p_restaurant_id text,
  p_dest_lat      double precision,
  p_dest_lng      double precision,
  p_quando        timestamptz default now(),
  p_excluir_pedido text default null,
  p_com_carga     boolean default true)
returns jsonb
language plpgsql stable security definer set search_path to 'public'
as $$
declare
  r           record;
  t           record;
  ref         record;
  v_min_n     integer := public._tj_int('tempos_justos_min_entregas', 8, 1, 1000);
  v_dia       integer := extract(isodow from p_quando at time zone 'Europe/Lisbon')::integer;
  v_faixa     text    := public._tj_faixa(p_quando);
  v_estrada   numeric;
  v_carga     numeric := 0;
  v_ocupado   numeric := 0;
  v_ped_loja  integer := 0;
  v_ped_rua   integer := 0;
  v_online    integer := 0;
  v_de        integer;
  v_ate       integer;
  v_fonte     text;
  v_cadeia    boolean;
  v_cadeia_fds boolean;
  v_min_de    integer := 0;
  v_min_ate   integer := 0;
begin
  select x.id, x.lat, x.lng, x.category, x.busy_until, x.busy_extra_minutes
    into r from public.restaurants x where x.id = p_restaurant_id;
  if not found then return null; end if;

  v_estrada := public._tj_estrada_min(r.lat, r.lng, p_dest_lat, p_dest_lng);

  -- Carga do momento: pedidos em curso nesta loja, e estafetas online contra pedidos na rua.
  if p_com_carga then
    select count(*) into v_ped_loja
      from public.orders o
     where o.restaurant_id = p_restaurant_id
       and o.status in ('created', 'preparing', 'callingDriver')
       and o.scheduled_for is null
       and not coalesce(o.is_test_order, false)
       and o.created_at > now() - interval '3 hours'
       and (p_excluir_pedido is null or o.id <> p_excluir_pedido);
    select count(*) into v_ped_rua
      from public.orders o
     where o.status in ('callingDriver', 'driverAccepted', 'pickedUp', 'onTheWay')
       and not coalesce(o.is_test_order, false)
       and o.created_at > now() - interval '3 hours'
       and (p_excluir_pedido is null or o.id <> p_excluir_pedido);
    select count(*) into v_online
      from public.drivers d
     where coalesce(d.is_online, false) and not coalesce(d.is_banned, false) and d.deleted_at is null;
    v_carga := v_ped_loja * public._tj_int('tempos_justos_carga_min_por_pedido', 3, 0, 15);
    if v_online = 0 or v_ped_rua > v_online * 2 then
      v_carga := v_carga + public._tj_int('tempos_justos_carga_sem_estafeta_min', 10, 0, 30);
    end if;
    v_carga := least(v_carga, public._tj_int('tempos_justos_carga_teto_min', 15, 0, 60));
    -- Modo ocupado da loja (o que ela própria declarou), se o interruptor dele estiver ligado.
    if public._tj_bool('partner_busy_mode_enabled') and r.busy_until is not null and r.busy_until > now() then
      v_ocupado := greatest(coalesce(r.busy_extra_minutes, 0), 0);
    end if;
  end if;

  select l.* into t
    from public.tempos_justos_lojas l
   where l.restaurant_id = p_restaurant_id
     and l.n >= v_min_n
     and ((l.dia_semana = v_dia and l.faixa = v_faixa)
       or (l.dia_semana = 0 and l.faixa = v_faixa)
       or (l.dia_semana = 0 and l.faixa = 'todas'))
   order by (l.dia_semana <> 0) desc, (l.faixa <> 'todas') desc
   limit 1;

  select f.de_min, f.ate_min, (f.restaurant_id is not null) as da_loja into ref
    from public.tempos_justos_referencias f
   where f.restaurant_id = p_restaurant_id or f.tipo_loja = r.category
   order by (f.restaurant_id is not null) desc
   limit 1;

  if t.restaurant_id is not null then
    v_fonte := case when t.dia_semana <> 0 then 'dia_faixa' when t.faixa <> 'todas' then 'faixa' else 'loja' end;
    if v_estrada is not null and t.semestrada_med is not null and t.semestrada_p80 is not null then
      v_de  := public._tj_round5(t.semestrada_med + v_estrada + v_carga + v_ocupado);
      v_ate := public._tj_round5(t.semestrada_p80 + v_estrada + v_carga + v_ocupado);
    else
      v_de  := public._tj_round5(t.total_med + v_carga + v_ocupado);
      v_ate := public._tj_round5(t.total_p80 + v_carga + v_ocupado);
    end if;
  elsif ref.de_min is not null then
    v_fonte := case when ref.da_loja then 'referencia_loja' else 'referencia_tipo' end;
    v_de  := public._tj_round5(ref.de_min + v_carga + v_ocupado);
    v_ate := public._tj_round5(ref.ate_min + v_carga + v_ocupado);
  else
    v_fonte := 'omissao';
    v_de  := greatest(10, (floor((coalesce(v_estrada, 10) + 8 + v_carga + v_ocupado) / 5.0) * 5)::integer);
    v_ate := v_de + 10;
  end if;

  -- Mínimos.
  if ref.de_min is not null then
    v_min_de := ref.de_min; v_min_ate := ref.ate_min;
  end if;
  v_cadeia := public._tj_cadeia(p_restaurant_id);
  v_cadeia_fds := v_cadeia and v_dia in (6, 7) and v_faixa in ('almoco', 'jantar');
  if v_cadeia_fds then
    v_min_de  := greatest(v_min_de,  public._tj_int('tempos_justos_cadeia_fds_de_min', 40, 10, 180));
    v_min_ate := greatest(v_min_ate, public._tj_int('tempos_justos_cadeia_fds_ate_min', 50, 15, 240));
  end if;
  v_de  := greatest(v_de, v_min_de, 10);
  v_ate := greatest(v_ate, v_min_ate, v_de + 10);

  return jsonb_build_object(
    'de_min', v_de, 'ate_min', v_ate, 'fonte', v_fonte,
    'dia_semana', v_dia, 'faixa', v_faixa,
    'estrada_min', v_estrada, 'carga_min', v_carga, 'ocupado_min', v_ocupado,
    'pedidos_loja', v_ped_loja, 'pedidos_rua', v_ped_rua, 'estafetas_online', v_online,
    'minimo_de', v_min_de, 'minimo_ate', v_min_ate, 'cadeia', v_cadeia, 'cadeia_fds', v_cadeia_fds,
    'n', t.n);
end $$;

-- O que a app chama para as listas, a página da loja, o carrinho e o checkout: a promessa
-- de cada loja para a morada do cliente. Interruptor desligado = nenhuma linha (a app mostra
-- o tempo de antes).
create or replace function public.promessas_entrega(
  p_lat double precision,
  p_lng double precision,
  p_restaurant_id text default null)
returns table (restaurant_id text, de_min integer, ate_min integer, fonte text)
language plpgsql stable security definer set search_path to 'public'
as $$
begin
  -- Sem guarda de sessão de propósito: a lista de lojas vê-se antes do login e o visitante
  -- tem de ver o MESMO tempo que vê depois de entrar. Só devolve minutos por loja (nada pessoal).
  if not public._tj_bool('feature_tempos_justos') then
    return;
  end if;
  return query
    select r.id, (c.p ->> 'de_min')::integer, (c.p ->> 'ate_min')::integer, c.p ->> 'fonte'
      from public.restaurants r
      cross join lateral (select public._promessa_entrega_calcular(r.id, p_lat, p_lng) as p) c
     where (p_restaurant_id is null or r.id = p_restaurant_id)
       and coalesce(r.is_active_admin, true)
       and c.p is not null;
end $$;

-- ── 6. A promessa gravada no pedido ──────────────────────────────────────────
-- Gatilhos em orders (não se toca em _create_order_core, quote_order_pricing nem no
-- stripe-webhook). Tudo dentro de blocos que apanham o erro e o registam: a criação do
-- pedido e a confirmação do pagamento nunca falham por causa da promessa.
--
-- QUANDO COMEÇA O RELÓGIO (revisão de dinheiro, 06/12/2026):
--   · dinheiro, ou pedido que já nasce pago/autorizado → no momento em que o pedido é criado;
--   · MB WAY ou cartão ainda por aprovar (payment_status 'pending'/'processing') → só quando o
--     pagamento fica confirmado (o stripe-webhook muda payment_status para 'paid'). A espera
--     do cliente a aprovar no telemóvel não conta contra a promessa.

-- O pedido está à espera que o cliente aprove o pagamento?
create or replace function public._promessa_espera_pagamento(o public.orders)
returns boolean
language sql stable security definer set search_path to 'public'
as $$
  select lower(coalesce(o.payment_method, 'cash')) not in ('cash', 'dinheiro')
     and lower(coalesce(o.payment_status, '')) in ('pending', 'processing', 'requires_action');
$$;

-- Calcula e grava a promessa do pedido com o relógio a começar AGORA. Uma vez por pedido.
create or replace function public._pedido_promessa_registar(o public.orders, p_origem text)
returns void
language plpgsql security definer set search_path to 'public'
as $$
declare
  p       jsonb;
  v_agora timestamptz := now();
  v_ate   timestamptz;
begin
  if not public._tj_bool('feature_tempos_justos') then return; end if;
  if not public._promessa_aplica(o) then return; end if;
  p := public._promessa_entrega_calcular(o.restaurant_id, o.dropoff_lat::double precision,
                                         o.dropoff_lng::double precision, v_agora, o.id);
  if p is null then return; end if;
  v_ate := v_agora + make_interval(mins => (p ->> 'ate_min')::integer);
  insert into public.pedido_promessas
    (order_id, restaurant_id, user_id, criado_em, de_min, ate_min, prometido_de, prometido_ate,
     prometido_ate_mostrado, prometido_ate_garantia, fonte, componentes, relogio_origem)
  values
    (o.id, o.restaurant_id, o.user_id, v_agora, (p ->> 'de_min')::integer, (p ->> 'ate_min')::integer,
     v_agora + make_interval(mins => (p ->> 'de_min')::integer), v_ate, v_ate, v_ate, p ->> 'fonte', p, p_origem)
  on conflict (order_id) do nothing;
end $$;

-- AFTER INSERT: grava já, a não ser que o pedido esteja à espera do pagamento.
create or replace function public._pedido_promessa_gravar()
returns trigger
language plpgsql security definer set search_path to 'public'
as $$
begin
  begin
    if public._promessa_espera_pagamento(new) then return null; end if;
    perform public._pedido_promessa_registar(new, 'criacao');
  exception when others then
    perform public._tj_erro('pedido_promessa_gravar', new.id, sqlerrm);
  end;
  return null;
end $$;

drop trigger if exists zzzzz_pedido_promessa_gravar on public.orders;
create trigger zzzzz_pedido_promessa_gravar
  after insert on public.orders
  for each row execute function public._pedido_promessa_gravar();

-- AFTER UPDATE do pagamento: o MB WAY / cartão ficou confirmado → a promessa nasce AGORA
-- (se o pedido ainda está vivo e ainda não tem promessa).
create or replace function public._pedido_promessa_pago()
returns trigger
language plpgsql security definer set search_path to 'public'
as $$
begin
  begin
    -- Só o pedido que estava À ESPERA do pagamento (MB WAY / cartão por aprovar). O dinheiro
    -- que passa a 'paid' na entrega, ou um pedido já com promessa, não mexe em nada.
    if not public._promessa_espera_pagamento(old) then return null; end if;
    if lower(coalesce(new.payment_status, '')) not in ('paid', 'authorized', 'succeeded') then return null; end if;
    if new.status::text in ('cancelled', 'canceled', 'rejected', 'delivered') then return null; end if;
    perform public._pedido_promessa_registar(new, 'pagamento');
  exception when others then
    perform public._tj_erro('pedido_promessa_pago', new.id, sqlerrm);
  end;
  return null;
end $$;

drop trigger if exists zzzzz_pedido_promessa_pago on public.orders;
create trigger zzzzz_pedido_promessa_pago
  after update of payment_status on public.orders
  for each row
  when (new.payment_status is distinct from old.payment_status)
  execute function public._pedido_promessa_pago();

-- "+ minutos" do parceiro. partner_mais_tempo e partner_set_ready_at mudam
-- orders.ready_at_promised; este gatilho apanha a mudança (não se mexe nessas funções).
-- Se a hora nova de ficar pronto, mais a estrada, passa do fim prometido:
--   · o fim MOSTRADO ao cliente anda para a hora nova (arredondado a 5 min, para cima);
--   · o fim que conta para a GARANTIA só anda até ao teto (padrão 15 min no total por pedido);
--   · o cliente é avisado UMA vez (sininho, push e página do pedido) — ver o gatilho
--     zzzzz_pedido_promessa_avisar, logo abaixo.
-- A promessa nunca encolhe: adiantar a hora de pronto não a mexe.
create or replace function public._pedido_promessa_adiar()
returns trigger
language plpgsql security definer set search_path to 'public'
as $$
declare
  pr        public.pedido_promessas%rowtype;
  v_chegada timestamptz;
  v_delta   integer;
  v_conta   integer;
  v_novo    timestamptz;
  v_marcada integer;
begin
  begin
    if new.ready_at_promised is null
       or new.status::text not in ('created', 'preparing', 'callingDriver') then
      return null;
    end if;
    select * into pr from public.pedido_promessas where order_id = new.id for update;
    if not found then return null; end if;
    v_chegada := new.ready_at_promised
                 + make_interval(secs => coalesce((pr.componentes ->> 'estrada_min')::numeric, 0) * 60);
    if v_chegada <= pr.prometido_ate_mostrado then return null; end if;
    v_delta := (ceil(extract(epoch from (v_chegada - pr.prometido_ate_mostrado)) / 300.0) * 5)::integer;
    v_conta := least(v_delta, greatest(public._tj_int('tempos_justos_adiamento_teto_min', 15, 0, 120)
                                       - pr.adiado_min_garantia, 0));
    v_novo := pr.prometido_ate_mostrado + make_interval(mins => v_delta);
    v_marcada := public._tj_int('tempos_justos_hora_marcada_min', 0, 0, 1440);
    update public.pedido_promessas
       set prometido_ate_mostrado = v_novo,
           prometido_ate_garantia = prometido_ate_garantia + make_interval(mins => v_conta),
           adiado_min_total = adiado_min_total + v_delta,
           adiado_min_garantia = adiado_min_garantia + v_conta,
           adiamentos = adiamentos + 1,
           adiado_em = now(),
           -- De fábrica (definição a 0) isto nunca liga: a loja não anula a garantia a adiar,
           -- por muito que adie. Só se o dono puser N minutos na definição é que um "pronto"
           -- marcado para mais de N minutos depois do fim prometido conta como hora marcada.
           hora_marcada_loja = hora_marcada_loja
                               or (v_marcada > 0
                                   and new.ready_at_promised > pr.prometido_ate + make_interval(mins => v_marcada))
     where order_id = new.id;
    -- O aviso ao cliente NÃO sai daqui: sai no fim da transação (gatilho diferido abaixo),
    -- para não repetir o aviso que a função da loja (partner_mais_tempo) manda logo a seguir.
  exception when others then
    perform public._tj_erro('pedido_promessa_adiar', new.id, sqlerrm);
  end;
  return null;
end $$;

drop trigger if exists zzzzz_pedido_promessa_adiar on public.orders;
create trigger zzzzz_pedido_promessa_adiar
  after update of ready_at_promised on public.orders
  for each row
  when (new.ready_at_promised is distinct from old.ready_at_promised)
  execute function public._pedido_promessa_adiar();

-- AVISO DUPLO (revisão de dinheiro, 06/12/2026): partner_mais_tempo muda a hora de pronto E
-- avisa o cliente ("O restaurante precisa de mais um pouco") na mesma transação, DEPOIS do
-- UPDATE. Um aviso a partir do gatilho de cima saía antes desse e o cliente recebia dois.
-- Por isso o aviso da promessa corre no FIM da transação (gatilho de restrição, diferido):
--   · a promessa mostrada não andou nesta transação → não avisa;
--   · a loja já avisou nesta transação ('pedido_hora_mudou') → não avisa (a página do pedido
--     mostra a hora nova de chegada);
--   · já avisámos nesta transação (vários UPDATE seguidos) → não avisa outra vez;
--   · senão (por exemplo partner_set_ready_at num restaurante, que não avisa) → UM aviso.
-- Nunca faz falhar a transação da loja: apanha qualquer erro e regista-o.
create or replace function public._pedido_promessa_avisar()
returns trigger
language plpgsql security definer set search_path to 'public'
as $$
declare
  pr public.pedido_promessas%rowtype;
begin
  begin
    select * into pr from public.pedido_promessas where order_id = new.id;
    if not found or pr.adiado_em is distinct from now() then return null; end if;
    if exists (select 1 from public.in_app_notifications n
                where n.related_id = new.id
                  and n.kind in ('pedido_hora_mudou', 'promessa_entrega_mudou')
                  and n.created_at >= now()) then
      return null;
    end if;
    perform public._pedido_avisar_cliente(new.id, 'promessa_entrega_mudou',
      'A loja precisa de mais um pouco de tempo',
      'O teu pedido deve chegar até às ' || to_char(pr.prometido_ate_mostrado at time zone 'Europe/Lisbon', 'HH24:MI')
      || '. Obrigado pela paciência.');
  exception when others then
    perform public._tj_erro('pedido_promessa_avisar', new.id, sqlerrm);
  end;
  return null;
end $$;

drop trigger if exists zzzzz_pedido_promessa_avisar on public.orders;
create constraint trigger zzzzz_pedido_promessa_avisar
  after update of ready_at_promised on public.orders
  deferrable initially deferred
  for each row
  when (new.ready_at_promised is distinct from old.ready_at_promised)
  execute function public._pedido_promessa_avisar();

-- O que a página do pedido lê: a promessa gravada e, se houve, a compensação.
create or replace function public.promessa_do_pedido(p_order_id text)
returns jsonb
language plpgsql stable security definer set search_path to 'public'
as $$
declare
  pr public.pedido_promessas%rowtype;
  g  record;
begin
  select * into pr from public.pedido_promessas where order_id = p_order_id;
  if not found then return null; end if;
  if not (coalesce(public.is_admin(), false) or (auth.uid() is not null and pr.user_id = auth.uid())) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  select tokens into g from public.garantia_pontualidade_pagamentos
   where order_id = p_order_id and estado = 'pago';
  return jsonb_build_object(
    'order_id', pr.order_id,
    'de_min', pr.de_min,
    'ate_min', pr.ate_min,
    'criado_em', pr.criado_em,
    'prometido_de', pr.prometido_de,
    'prometido_ate', pr.prometido_ate_mostrado,
    'adiado_min', pr.adiado_min_total,
    'compensado_tokens', coalesce(g.tokens, 0));
end $$;

-- ── 7. Garantia de pontualidade (DINHEIRO) ───────────────────────────────────
-- Estado da garantia, com os números. "A horas" = entregue até ao fim que conta para a garantia.
create or replace function public._garantia_pontualidade_estado()
returns jsonb
language plpgsql stable security definer set search_path to 'public'
as $$
declare
  v_interruptor boolean := public._tj_bool('feature_garantia_pontualidade');
  v_tempos      boolean := public._tj_bool('feature_tempos_justos');
  v_min_dias    integer := public._tj_int('garantia_pontualidade_min_dias_dados', 7, 1, 60);
  v_min_pct     integer := public._tj_int('garantia_pontualidade_min_pct_a_horas', 85, 1, 100);
  v_min_ped     integer := public._tj_int('garantia_pontualidade_min_pedidos_7d', 10, 1, 1000);
  v_teto        integer := public._tj_int('garantia_pontualidade_teto_mensal_tokens', 12000, 0, 200000);
  v_tokens      integer := public._tj_int('garantia_pontualidade_tokens', 200, 1, 1000);
  v_mes_atual   date    := (date_trunc('month', now() at time zone 'Europe/Lisbon'))::date;
  v_dias        integer;
  v_ped         integer;
  v_a_horas     integer;
  v_pct         numeric;
  v_mes         integer;
  v_motivo      text;
begin
  select count(distinct c.dia_lisboa) into v_dias from public.tempos_justos_corridas c;
  select count(*), count(*) filter (where o.delivered_at <= p.prometido_ate_garantia)
    into v_ped, v_a_horas
    from public.pedido_promessas p
    join public.orders o on o.id = p.order_id
   where o.status = 'delivered'
     and o.delivered_at >= now() - interval '7 days'
     and not coalesce(o.is_test_order, false)
     and not public.is_demo_user(o.user_id)
     and not public.is_demo_restaurant(o.restaurant_id)
     and not p.hora_marcada_loja;
  v_pct := case when v_ped > 0 then round(100.0 * v_a_horas / v_ped, 1) end;
  select coalesce(sum(g.tokens), 0)::integer into v_mes
    from public.garantia_pontualidade_pagamentos g
   where g.estado = 'pago'
     and g.mes_pago = v_mes_atual;
  v_motivo := case
    when not v_interruptor then 'interruptor_desligado'
    when not v_tempos then 'tempos_justos_desligado'
    when v_dias < v_min_dias then 'faltam_dias_de_dados'
    when v_ped < v_min_ped then 'poucos_pedidos'
    when v_pct < v_min_pct then 'abaixo_da_percentagem'
    else null end;
  return jsonb_build_object(
    'interruptor', v_interruptor,
    'tempos_justos', v_tempos,
    'ativa', v_motivo is null,
    'motivo', v_motivo,
    'dias_dados', v_dias, 'min_dias', v_min_dias,
    'pedidos_7d', v_ped, 'a_horas_7d', v_a_horas, 'min_pedidos_7d', v_min_ped,
    'pct_a_horas', v_pct, 'min_pct', v_min_pct,
    'tokens_por_pedido', v_tokens,
    'mes_tokens', v_mes, 'mes_euros', round(v_mes * 0.005, 2),
    'teto_tokens', v_teto, 'teto_euros', round(v_teto * 0.005, 2),
    'teto_atingido', v_mes + v_tokens > v_teto);
end $$;

-- Cron de 5 em 5 minutos (e não um gatilho na entrega: o que corre dentro da transação da
-- entrega pode fazê-la falhar; aqui o pedido já está entregue e fechado).
-- Cada pedido atrasado é decidido UMA vez (linha própria, chave = pedido):
--   pago | limite_diario | teto_mensal | garantia_desligada | culpa_cliente | teste | demo | agendado | sem_cliente
create or replace function public.garantia_pontualidade_processar()
returns jsonb
language plpgsql security definer set search_path to 'public'
as $$
declare
  v_estado   jsonb;
  v_ativa    boolean;
  v_tokens   integer := public._tj_int('garantia_pontualidade_tokens', 200, 1, 1000);
  v_atraso   integer := public._tj_int('garantia_pontualidade_atraso_min', 15, 1, 240);
  v_teto     integer := public._tj_int('garantia_pontualidade_teto_mensal_tokens', 12000, 0, 200000);
  r          record;
  v_dia      date;
  -- Teto do mês: mês de Lisboa em que o token é DADO (agora), não o da entrega. É o mês em que
  -- o fecho do contabilista o conta (bora_tokens.created_at). Um pedido entregue a 31 às 23:55
  -- e pago pelo cron a 1 às 00:03 conta para o mês novo.
  v_mes_atual date := (date_trunc('month', now() at time zone 'Europe/Lisbon'))::date;
  v_mes      integer;
  v_res      text;
  v_token_id uuid;
  v_chave    text;
  v_vistos   integer := 0;
  v_pagos    integer := 0;
begin
  -- Guarda: admin pelo JWT, ou ligação direta (cron). Nunca current_user.
  if not (coalesce(public.is_admin(), false) or session_user = 'postgres') then
    raise exception 'so_admin' using errcode = '42501';
  end if;
  -- O teto do mês e o limite do dia leem-se com dados acabados de gravar: só corre em READ
  -- COMMITTED (o normal do cron e do painel). Noutro nível de isolamento recusa, em vez de
  -- arriscar ler somas antigas e passar do teto.
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'garantia_pontualidade_processar: so corre em read committed' using errcode = '0A000';
  end if;
  -- Interruptor desligado: não avalia nem escreve nada.
  if not public._tj_bool('feature_garantia_pontualidade') then
    return jsonb_build_object('ok', true, 'vistos', 0, 'pagos', 0, 'motivo', 'interruptor_desligado');
  end if;
  -- Uma corrida de cada vez: o teto do mês e o limite do dia leem-se sem corridas a par.
  perform pg_advisory_xact_lock(hashtextextended('garantia_pontualidade', 0));
  v_estado := public._garantia_pontualidade_estado();
  v_ativa := coalesce((v_estado ->> 'ativa')::boolean, false);

  for r in
    select o.id, o.user_id, o.restaurant_id, o.assigned_driver_id, o.delivered_at, o.scheduled_for,
           coalesce(o.is_test_order, false) as teste,
           p.prometido_ate_garantia, p.hora_marcada_loja,
           round((extract(epoch from (o.delivered_at - p.prometido_ate_garantia)) / 60.0)::numeric, 1) as atraso
      from public.pedido_promessas p
      join public.orders o on o.id = p.order_id
     where o.status = 'delivered'
       and o.delivered_at is not null
       and o.delivered_at >= now() - interval '48 hours'
       -- 10 min de espera: dá tempo ao estafeta de reportar "cliente não atende / morada errada".
       and o.delivered_at <= now() - interval '10 minutes'
       and o.delivered_at > p.prometido_ate_garantia + make_interval(mins => v_atraso)
       and not exists (select 1 from public.garantia_pontualidade_pagamentos g where g.order_id = o.id)
     order by o.delivered_at
  loop
    v_vistos := v_vistos + 1;
    begin
      v_dia := (r.delivered_at at time zone 'Europe/Lisbon')::date;
      select coalesce(sum(g.tokens), 0)::integer into v_mes
        from public.garantia_pontualidade_pagamentos g
       where g.estado = 'pago' and g.mes_pago = v_mes_atual;
      v_res := case
        when r.scheduled_for is not null or r.hora_marcada_loja then 'agendado'
        when r.teste then 'teste'
        when r.user_id is null then 'sem_cliente'
        when public.is_demo_user(r.user_id) or public.is_demo_restaurant(r.restaurant_id)
             or public.is_demo_driver(r.assigned_driver_id) then 'demo'
        when public._tj_culpa_cliente(r.id) then 'culpa_cliente'
        when not v_ativa then 'garantia_desligada'
        when exists (select 1 from public.garantia_pontualidade_pagamentos g
                      where g.user_id = r.user_id and g.dia_lisboa = v_dia and g.estado = 'pago') then 'limite_diario'
        when v_mes + v_tokens > v_teto then 'teto_mensal'
        else 'pago' end;

      insert into public.garantia_pontualidade_pagamentos
        (order_id, user_id, restaurant_id, dia_lisboa, mes_pago, estado, tokens, atraso_min, detalhe)
      values
        (r.id, r.user_id, r.restaurant_id, v_dia, v_mes_atual, v_res, case when v_res = 'pago' then v_tokens else 0 end, r.atraso,
         jsonb_build_object('prometido_ate', r.prometido_ate_garantia, 'entregue_em', r.delivered_at,
                            'motivo_desligada', case when v_res = 'garantia_desligada' then v_estado ->> 'motivo' end,
                            'mes_tokens_antes', v_mes, 'teto_tokens', v_teto));

      if v_res = 'pago' then
        -- Crédito pela função oficial dos tokens (a mesma da entrega: 60 dias de validade).
        -- A chave 'garantia-pontualidade-<pedido>' é única em bora_tokens (source_order_id, role):
        -- mesmo que esta linha se repetisse, a função não daria tokens segunda vez.
        v_chave := 'garantia-pontualidade-' || r.id;
        v_token_id := public.add_tokens(r.user_id, 'client', v_tokens, v_chave);
        if v_token_id is null then
          select b.id into v_token_id from public.bora_tokens b
           where b.source_order_id = v_chave and b.role = 'client';
        end if;
        update public.garantia_pontualidade_pagamentos set token_id = v_token_id where order_id = r.id;
        v_pagos := v_pagos + 1;
        begin
          perform public._pedido_avisar_cliente(r.id, 'garantia_pontualidade',
            'Chegámos atrasados. Desculpa!',
            'O teu pedido chegou depois da hora prometida. Pusemos ' || v_tokens || ' tokens ('
            || replace(to_char(v_tokens * 0.005, 'FM999990.00'), '.', ',')
            || ' €) na tua conta para usares no próximo pedido.');
        exception when others then
          perform public._tj_erro('garantia_aviso_cliente', r.id, sqlerrm);
        end;
      elsif v_res = 'teto_mensal' then
        -- "Teto atingido": um aviso por mês no painel.
        if not exists (select 1 from public.admin_notifications n
                        where n.event_type = 'garantia_pontualidade_teto'
                          and n.entity_id = to_char(v_mes_atual, 'YYYY-MM')) then
          insert into public.admin_notifications (event_type, severity, entity_type, entity_id, summary, payload, deep_link)
          values ('garantia_pontualidade_teto', 'medium', 'garantia_pontualidade', to_char(v_mes_atual, 'YYYY-MM'),
                  'Garantia de pontualidade: teto do mês atingido (' || v_mes || ' de ' || v_teto
                  || ' tokens). Não paga mais neste mês.',
                  jsonb_build_object('mes', to_char(v_mes_atual, 'YYYY-MM'), 'mes_tokens', v_mes, 'teto_tokens', v_teto,
                                     'primeiro_pedido_sem_pagar', r.id),
                  '/admin/tempos-justos');
        end if;
      end if;
    exception when others then
      -- Um pedido com erro não trava os outros; a linha dele desfaz-se e o erro fica registado.
      perform public._tj_erro('garantia_processar', r.id, sqlerrm);
    end;
  end loop;

  return jsonb_build_object('ok', true, 'vistos', v_vistos, 'pagos', v_pagos, 'ativa', v_ativa,
                            'motivo', v_estado ->> 'motivo');
end $$;

-- ── 8. Painel admin ──────────────────────────────────────────────────────────
create or replace function public.admin_tempos_justos_painel()
returns jsonb
language plpgsql stable security definer set search_path to 'public'
as $$
begin
  if not coalesce(public.is_admin(), false) then
    raise exception 'so_admin' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'estado', public._garantia_pontualidade_estado(),
    'definicoes', (select coalesce(jsonb_object_agg(s.key, s.value), '{}'::jsonb)
                     from public.platform_settings s where s.category = 'tempos_justos'),
    'ultima_corrida', (select to_jsonb(c) from public.tempos_justos_corridas c order by c.correu_em desc limit 1),
    'lojas', (select coalesce(jsonb_agg(x order by x.nome, x.dia_semana, x.faixa), '[]'::jsonb) from (
                select l.restaurant_id, coalesce(r.name, l.restaurant_id) as nome, r.category as tipo,
                       public._tj_cadeia(l.restaurant_id) as cadeia,
                       l.dia_semana, l.faixa, l.n,
                       l.aceit_med, l.aceit_p80, l.prep_med, l.prep_p80, l.recolha_med, l.recolha_p80,
                       l.total_med, l.total_p80, l.semestrada_med, l.semestrada_p80,
                       to_char(l.calculado_em at time zone 'Europe/Lisbon', 'DD/MM HH24:MI') as calculado
                  from public.tempos_justos_lojas l
                  left join public.restaurants r on r.id = l.restaurant_id) x),
    'promessas_agora', (select coalesce(jsonb_agg(y order by y.nome), '[]'::jsonb) from (
                select r.id as restaurant_id, r.name as nome, r.category as tipo,
                       public._tj_cadeia(r.id) as cadeia,
                       public._promessa_entrega_calcular(r.id, null, null) as promessa
                  from public.restaurants r
                 where coalesce(r.is_active_admin, true)) y),
    'referencias', (select coalesce(jsonb_agg(z order by z.tipo_loja nulls last, z.nome), '[]'::jsonb) from (
                select f.id, f.restaurant_id, f.tipo_loja, coalesce(r.name, f.restaurant_id) as nome,
                       f.de_min, f.ate_min, f.fonte, f.conferido, f.nota,
                       to_char(f.atualizado_em at time zone 'Europe/Lisbon', 'DD/MM/YYYY') as atualizado
                  from public.tempos_justos_referencias f
                  left join public.restaurants r on r.id = f.restaurant_id) z),
    'compensados', (select coalesce(jsonb_agg(w order by w.criado_em desc), '[]'::jsonb) from (
                select g.order_id, g.estado, g.tokens, g.atraso_min, g.criado_em,
                       to_char(g.criado_em at time zone 'Europe/Lisbon', 'DD/MM HH24:MI') as quando,
                       coalesce(r.name, g.restaurant_id) as loja, g.detalhe ->> 'motivo_desligada' as motivo_desligada
                  from public.garantia_pontualidade_pagamentos g
                  left join public.restaurants r on r.id = g.restaurant_id
                 order by g.criado_em desc limit 200) w),
    'erros_7d', (select count(*) from public.tempos_justos_erros e where e.criado_em > now() - interval '7 days'));
end $$;

-- Referência pública de uma loja ou de um tipo de loja (painel, ou o robô que lê a Glovo).
create or replace function public.admin_tempos_justos_referencia_gravar(
  p_restaurant_id text,
  p_tipo_loja     text,
  p_de_min        integer,
  p_ate_min       integer,
  p_fonte         text default 'manual',
  p_conferido     boolean default true,
  p_nota          text default null)
returns jsonb
language plpgsql security definer set search_path to 'public'
as $$
declare
  v_id bigint;
begin
  if not (coalesce(public.is_admin(), false) or session_user = 'postgres' or auth.role() = 'service_role') then
    raise exception 'so_admin' using errcode = '42501';
  end if;
  if (nullif(trim(coalesce(p_restaurant_id, '')), '') is null) = (nullif(trim(coalesce(p_tipo_loja, '')), '') is null) then
    return jsonb_build_object('ok', false, 'error', 'indicar_loja_ou_tipo');
  end if;
  if p_de_min is null or p_ate_min is null or p_de_min < 5 or p_de_min > 240 or p_ate_min > 300 or p_ate_min <= p_de_min then
    return jsonb_build_object('ok', false, 'error', 'minutos_invalidos');
  end if;
  if nullif(trim(coalesce(p_restaurant_id, '')), '') is not null then
    if not exists (select 1 from public.restaurants r where r.id = trim(p_restaurant_id)) then
      return jsonb_build_object('ok', false, 'error', 'loja_nao_encontrada');
    end if;
    insert into public.tempos_justos_referencias (restaurant_id, de_min, ate_min, fonte, conferido, nota, atualizado_por)
    values (trim(p_restaurant_id), p_de_min, p_ate_min, coalesce(nullif(trim(p_fonte), ''), 'manual'),
            coalesce(p_conferido, true), p_nota, auth.uid())
    on conflict (restaurant_id) where restaurant_id is not null do update
      set de_min = excluded.de_min, ate_min = excluded.ate_min, fonte = excluded.fonte,
          conferido = excluded.conferido, nota = excluded.nota, atualizado_em = now(), atualizado_por = auth.uid()
    returning id into v_id;
  else
    insert into public.tempos_justos_referencias (tipo_loja, de_min, ate_min, fonte, conferido, nota, atualizado_por)
    values (trim(p_tipo_loja), p_de_min, p_ate_min, coalesce(nullif(trim(p_fonte), ''), 'manual'),
            coalesce(p_conferido, true), p_nota, auth.uid())
    on conflict (tipo_loja) where tipo_loja is not null do update
      set de_min = excluded.de_min, ate_min = excluded.ate_min, fonte = excluded.fonte,
          conferido = excluded.conferido, nota = excluded.nota, atualizado_em = now(), atualizado_por = auth.uid()
    returning id into v_id;
  end if;
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;

create or replace function public.admin_tempos_justos_referencia_apagar(p_id bigint)
returns jsonb
language plpgsql security definer set search_path to 'public'
as $$
declare
  v_n integer;
begin
  if not coalesce(public.is_admin(), false) then
    raise exception 'so_admin' using errcode = '42501';
  end if;
  delete from public.tempos_justos_referencias where id = p_id;
  get diagnostics v_n = row_count;
  return jsonb_build_object('ok', v_n > 0);
end $$;

-- ── 9. Quem pode chamar o quê ────────────────────────────────────────────────
-- No Supabase as funções novas nascem abertas também a "authenticated" (privilégios por omissão),
-- por isso fecha-se a todos e só depois se abre, uma a uma, o que a app e o painel chamam.
revoke all on function public._tj_int(text, integer, integer, integer) from public, anon, authenticated;
revoke all on function public._tj_bool(text) from public, anon, authenticated;
revoke all on function public._tj_faixa(timestamptz) from public, anon, authenticated;
revoke all on function public._tj_round5(numeric) from public, anon, authenticated;
revoke all on function public._tj_cadeia(text) from public, anon, authenticated;
revoke all on function public._tj_estrada_min(double precision, double precision, double precision, double precision) from public, anon, authenticated;
revoke all on function public._tj_culpa_cliente(text) from public, anon, authenticated;
revoke all on function public._tj_erro(text, text, text) from public, anon, authenticated;
revoke all on function public._promessa_aplica(public.orders) from public, anon, authenticated;
revoke all on function public._tempos_justos_pedidos(integer) from public, anon, authenticated;
revoke all on function public.tempos_justos_recalcular() from public, anon, authenticated;
revoke all on function public._promessa_entrega_calcular(text, double precision, double precision, timestamptz, text, boolean) from public, anon, authenticated;
revoke all on function public.promessas_entrega(double precision, double precision, text) from public, anon, authenticated;
revoke all on function public._pedido_promessa_gravar() from public, anon, authenticated;
revoke all on function public._promessa_espera_pagamento(public.orders) from public, anon, authenticated;
revoke all on function public._pedido_promessa_registar(public.orders, text) from public, anon, authenticated;
revoke all on function public._pedido_promessa_pago() from public, anon, authenticated;
revoke all on function public._pedido_promessa_avisar() from public, anon, authenticated;
revoke all on function public._pedido_promessa_adiar() from public, anon, authenticated;
revoke all on function public.promessa_do_pedido(text) from public, anon, authenticated;
revoke all on function public._garantia_pontualidade_estado() from public, anon, authenticated;
revoke all on function public.garantia_pontualidade_processar() from public, anon, authenticated;
revoke all on function public.admin_tempos_justos_painel() from public, anon, authenticated;
revoke all on function public.admin_tempos_justos_referencia_gravar(text, text, integer, integer, text, boolean, text) from public, anon, authenticated;
revoke all on function public.admin_tempos_justos_referencia_apagar(bigint) from public, anon, authenticated;

-- App: a promessa das lojas e a do próprio pedido.
-- promessas_entrega fica ABERTA A ANON de propósito (motivo: app antes do login; a lista de lojas
-- e a página da loja mostram o tempo de entrega ao visitante, e tem de ser o mesmo de quem entrou).
grant execute on function public.promessas_entrega(double precision, double precision, text) to anon, authenticated, service_role;
grant execute on function public.promessa_do_pedido(text) to authenticated, service_role;
-- Painel admin (cada função confirma is_admin lá dentro).
grant execute on function public.admin_tempos_justos_painel() to authenticated;
grant execute on function public.admin_tempos_justos_referencia_gravar(text, text, integer, integer, text, boolean, text) to authenticated, service_role;
grant execute on function public.admin_tempos_justos_referencia_apagar(bigint) to authenticated;
grant execute on function public.tempos_justos_recalcular() to authenticated, service_role;
grant execute on function public.garantia_pontualidade_processar() to authenticated, service_role;

-- ── 10. Crons ────────────────────────────────────────────────────────────────
-- O robô corre todas as noites (03:40 UTC); a garantia de 5 em 5 minutos.
do $crons$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('tempos-justos-recalcular', '40 3 * * *', 'select public.tempos_justos_recalcular()');
    perform cron.schedule('garantia-pontualidade', '3-59/5 * * * *', 'select public.garantia_pontualidade_processar()');
  end if;
end $crons$;

-- ── 11. Fecho do contabilista: categoria própria para os tokens da garantia ─────────
-- fecho_contabilista_extras (de outra área: o fecho mensal) classifica os tokens dados aos
-- clientes pela chave bora_tokens.source_order_id. 'garantia-pontualidade-<pedido>' não é
-- um id de pedido, por isso caía em "outros". Aqui só se ACRESCENTA uma linha ao CASE, antes
-- da linha dos "pedidos":
--     when bt.source_order_id like 'garantia-pontualidade-%' then 'garantia_pontualidade'
-- Não se reescreve a função à mão: lê-se a definição que estiver em produção, acrescenta-se a
-- linha e volta-se a criar (mantém dono e permissões). Se a função não existir, se a linha já
-- lá estiver, ou se o sítio onde entra não aparecer exatamente uma vez, NÃO mexe e avisa.
-- O e-mail do fecho (fecho-mensal-contabilista) e o painel já mostram qualquer origem nova
-- ("garantia pontualidade"); não precisam de mudar.
do $fecho$
declare
  v_def  text;
  v_novo text;
  v_n    integer;
begin
  if to_regprocedure('public.fecho_contabilista_extras(integer,integer)') is null then
    raise notice 'fecho_contabilista_extras não existe: categoria da garantia não acrescentada';
    return;
  end if;
  v_def := pg_get_functiondef('public.fecho_contabilista_extras(integer,integer)'::regprocedure);
  if position('garantia-pontualidade-' in v_def) > 0 then
    raise notice 'fecho_contabilista_extras já tem a categoria da garantia';
    return;
  end if;
  select count(*) into v_n
    from regexp_matches(v_def, '\n(\s*)when bt\.source_order_id is not null', 'g');
  if v_n <> 1 then
    raise notice 'fecho_contabilista_extras: sítio da linha nova encontrado % vezes (esperava 1): não mexi', v_n;
    return;
  end if;
  v_novo := regexp_replace(v_def,
    '\n(\s*)(when bt\.source_order_id is not null)',
    E'\n\\1when bt.source_order_id like ''garantia-pontualidade-%'' then ''garantia_pontualidade''\n\\1\\2');
  execute v_novo;
end $fecho$;

-- =============================================================================
-- PROVA EM ROLLBACK (para correr à mão em produção, DEPOIS de aplicar; não deixa nada escrito).
-- Usa os 2 pedidos verdadeiros entregues mais recentes, de clientes diferentes (precisa de 2
-- clientes com entrega nas últimas 47 horas), fabrica-lhes uma promessa (um 16 min atrasado,
-- um a horas), liga os interruptores só dentro da transação, corre a garantia duas vezes e
-- desfaz tudo com a exceção final (tokens, promessas e definições voltam ao que eram).
-- Esperado: RESULT pedidos_na_prova=2 atrasado=pago tokens=200 token_criado=t
--           a_horas=sem linha (certo) segunda_corrida_pagos=0
--
-- do $prova$
-- declare
--   v_r1 jsonb; v_r2 jsonb; v_n integer; v_atrasado text; v_tokens integer; v_token uuid; v_a_horas text;
-- begin
--   update public.platform_settings set value = 'true'::jsonb
--    where key in ('feature_tempos_justos', 'feature_garantia_pontualidade');
--   update public.platform_settings set value = '1'::jsonb
--    where key in ('garantia_pontualidade_min_dias_dados', 'garantia_pontualidade_min_pedidos_7d',
--                  'garantia_pontualidade_min_pct_a_horas');
--   insert into public.tempos_justos_corridas (pedidos, lojas, linhas) values (0, 0, 0);
--   insert into public.pedido_promessas (order_id, restaurant_id, user_id, criado_em, de_min, ate_min,
--          prometido_de, prometido_ate, prometido_ate_mostrado, prometido_ate_garantia, fonte)
--   select o.id, o.restaurant_id, o.user_id, o.created_at, 30, 40, o.created_at + interval '30 minutes',
--          x.fim, x.fim, x.fim, case when o.k = 1 then 'prova_atrasado' else 'prova_a_horas' end
--     from (select d.*, row_number() over (order by d.delivered_at desc) as k
--             from (select distinct on (o.user_id) o.id, o.restaurant_id, o.user_id, o.created_at, o.delivered_at
--                     from public.orders o
--                    where o.status = 'delivered' and o.restaurant_id is not null and o.user_id is not null
--                      and not coalesce(o.is_test_order, false) and o.scheduled_for is null
--                      and not public.is_demo_user(o.user_id) and not public.is_demo_restaurant(o.restaurant_id)
--                      and not public.is_demo_driver(o.assigned_driver_id)
--                      and o.delivered_at between now() - interval '47 hours' and now() - interval '11 minutes'
--                    order by o.user_id, o.delivered_at desc) d) o
--     cross join lateral (select case when o.k = 1 then o.delivered_at - interval '16 minutes'
--                                     else o.delivered_at + interval '5 minutes' end as fim) x
--    where o.k <= 2
--   on conflict (order_id) do nothing;
--   get diagnostics v_n = row_count;
--   v_r1 := public.garantia_pontualidade_processar();
--   v_r2 := public.garantia_pontualidade_processar();
--   select g.estado, g.tokens, g.token_id into v_atrasado, v_tokens, v_token
--     from public.garantia_pontualidade_pagamentos g
--     join public.pedido_promessas p on p.order_id = g.order_id and p.fonte = 'prova_atrasado';
--   select coalesce(max(g.estado), 'sem linha (certo)') into v_a_horas
--     from public.pedido_promessas p
--     left join public.garantia_pontualidade_pagamentos g on g.order_id = p.order_id
--    where p.fonte = 'prova_a_horas';
--   raise exception 'RESULT pedidos_na_prova=% atrasado=% tokens=% token_criado=% a_horas=% segunda_corrida_pagos=% (1.a corrida: %)',
--     v_n, coalesce(v_atrasado, 'sem linha'), v_tokens, v_token is not null, v_a_horas, v_r2 ->> 'pagos', v_r1;
-- end $prova$;
-- =============================================================================

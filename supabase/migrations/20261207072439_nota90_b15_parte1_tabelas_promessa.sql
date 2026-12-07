-- Aplicada em produção a 2026-12-07; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Origem: supabase/migrations/PROPOSTA_20261206_nota90_b15_parte1_tabelas_promessa.sql (texto igual ao de produção).
-- =============================================================================
-- PROPOSTA · nota-90 · B15 + adendo 3 · Tempos justos e garantia de pontualidade
-- VERSÃO SEM APAGAR NADA (06/12/2026, ordem da Claude.ai das 21:15) · PARTE 1 de 3: definições, tabelas, robô e cálculo da promessa
--
-- ISTO MEXE EM PAGAMENTO/DINHEIRO (a garantia dá tokens ao cliente). NÃO APLICADA.
-- Autorização: Danilo, 05/12/2026 10:02 ("Eu autorizo fazer o que mexe com o dinheiro aí")
-- e adendo 3 das 10:27. Nasce tudo DESLIGADO.
--
-- ESTA PARTE
--   Definições (os dois interruptores nascem DESLIGADOS), as 6 tabelas (RLS; políticas
--   só se ainda não existirem), os ajudantes, o robô dos tempos justos e o cálculo da
--   promessa. Não mexe em dinheiro nem em orders.
--
-- PORQUÊ ESTA VERSÃO
--   A versão de 05/12 trocava os gatilhos (apagava e recriava). Esta não apaga nada:
--   as funções são CREATE OR REPLACE (todas novas), os gatilhos e as políticas só nascem
--   se ainda não existirem, e só se fecham permissões de funções e tabelas NOVAS (que no
--   Supabase nascem abertas). Idempotente: cada parte pode correr duas vezes.
--
-- ORDEM DE APLICAÇÃO (impressões digitais em
--   docs/propostas/nota-90-2026-12-05/b14-b15-*/PARTES.md)
--   1. PROPOSTA_20261206_nota90_b15_parte1_tabelas_promessa.sql
--   2. PROPOSTA_20261206_nota90_b15_parte2_gatilhos_pedido.sql
--   3. PROPOSTA_20261206_nota90_b15_parte3_garantia_painel_crons.sql
--   Depois: prova em rollback (b14-b15-*/PROVA_EM_ROLLBACK_b15.sql).
--
-- NÃO TOCA em: _create_order_core, quote_order_pricing, post_order_to_ledger,
-- apply_order_financial_split, dispatch, preços, taxas, comissões, ganhos, carteira,
-- finalizePurchase, stripe-webhook. Não escreve em orders, drivers, wallets,
-- ledger_entries. Em bora_tokens só entra pela função oficial add_tokens.
--
-- COMO SE REVERTE
--   Parar já: update public.platform_settings set value = 'false'::jsonb
--              where key in ('feature_garantia_pontualidade', 'feature_tempos_justos');
--   Desfazer o esquema: b14-b15-*/REVERTER_b15.sql (os tokens já dados anulam-se
--   um a um com a função oficial admin_revoke_token_grant).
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

-- Quem pode chamar o quê (só as funções NOVAS desta parte). No Supabase as funções novas
-- nascem abertas a "authenticated": fecha-se a todos e só depois se abre o que a app e o
-- painel chamam.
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
-- promessas_entrega fica ABERTA A ANON de propósito (motivo: app antes do login; a lista de lojas
-- e a página da loja mostram o tempo de entrega ao visitante, e tem de ser o mesmo de quem entrou).
grant execute on function public.promessas_entrega(double precision, double precision, text) to anon, authenticated, service_role;
grant execute on function public.tempos_justos_recalcular() to authenticated, service_role;

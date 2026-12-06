-- APLICADA em produção a 06/12/2026 pela ronda-2h, por MCP, em partes (versões 20261206022054, 20261206022111, 20261206022152).
-- É o SQL do PROPOSTA_20261205_nota90_b9_descobrir.sql (que fica, porque os testes o leem);
-- os 'drop policy if exists' foram omitidos por as tabelas serem novas. Interruptores como no ficheiro.

-- PROPOSTA (05/12/2026) — missão nota-90-2026-12-05, bloco B9 "Descobrir".
-- NÃO aplicada por este bloco: o orquestrador revê e aplica tal como está.
-- Pode correr mais de uma vez (idempotente) sem desfazer o que o admin gravar.
--
-- O QUE FAZ
--   1. Interruptor `feature_descobrir` (nasce DESLIGADO aqui e na app; liga-se
--      no painel, Clientes > Descobrir, quando o Danilo quiser).
--   2. `descobrir_colecoes` (configuração das 6 coleções: ligar/desligar cada
--      uma, mínimo de lojas, janelas de horas, nota mínima, palavras do frio).
--   3. Tabela `descobrir_lojas_da_terra`: a marca "loja da terra" (não é
--      cadeia). Em produção não há coluna que distinga uma loja local de uma
--      cadeia (SELECT de 05/12/2026 às colunas de `restaurants`), por isso a
--      marca nasce aqui, editável no painel. Semente: as 18 lojas que não são
--      cadeias nacionais ou internacionais.
--   4. Tabela `listas_prontas`: as listas prontas de mercado (cada lista é um
--      conjunto de pedidos de produto: nome que o cliente lê, texto que se
--      procura no catálogo, unidades). Sementes: "Pequeno-almoço", "Cabaz da
--      semana", "Jantar rápido" e "Churrasco de domingo".
--   5. Função `descobrir_colecoes(p_tudo)`: SÓ LEITURA. Devolve, por coleção,
--      a lista ORDENADA de ids de loja. Nunca devolve contagens de pedidos,
--      clientes, moradas nem valores: só a ordem. Uma coleção só sai com pelo
--      menos 3 lojas (configurável). Com p_tudo = true (só admin) saem as 6,
--      mesmo desligadas ou com poucas lojas, para o painel as mostrar.
--        a_bombar_hoje  : mais pedidos nas últimas 24 h; se a Guarda não tiver
--                         3 lojas com pedidos em 24 h, a janela alarga para
--                         72 h e depois 7 dias (a app muda o título para "esta
--                         semana"). A 05/12/2026 havia 2 lojas com pedidos em
--                         24 h e 5 em 72 h.
--        bem_avaliados  : nota >= 4,0 com pelo menos 1 avaliação, ordenadas
--                         por média ponderada (mais avaliações pesa mais).
--        os_da_terra    : as marcadas no ponto 3, as mais pedidas primeiro.
--        baratos_e_bons : nota >= 4,0 e preço mediano dos produtos na metade
--                         mais barata das lojas de comida.
--        novos_no_bora  : abertas ao público há 60 dias ou menos.
--        para_o_frio    : lojas de comida com sopas e pratos quentes (pelo
--                         nome/categoria dos produtos; palavras editáveis).
--   6. Função `descobrir_lista_do_mercado(p_lista, p_restaurant_id, p_opcoes)`:
--      SÓ LEITURA. Resolve cada pedido de produto de uma lista no catálogo do
--      mercado escolhido, pelo motor de pesquisa que a lupa da loja já usa
--      (`pesquisa_produtos`), e devolve até p_opcoes produtos por pedido (o
--      primeiro vem marcado na app; os outros são as marcas à escolha). Só
--      entram produtos disponíveis, com preço, que não sejam ao peso, nem para
--      maiores de 18, nem tenham grupos de opções (regra do "+": produto com
--      opções nunca entra direto no carrinho). O produto sai no mesmo formato
--      do catálogo (`loja_produto_json`); o preço mostrado e cobrado é
--      calculado pela app no caminho de sempre (PricingService / CartStore).
--
-- PORQUÊ
--   Os quatro grandes têm uma zona de descoberta (coleções que mudam sozinhas)
--   e listas de compras prontas; no Bora o cliente só chegava às lojas pelas
--   categorias e pela lupa.
--
-- NÃO MEXE EM DINHEIRO: nenhum preço, taxa, comissão, token ou carteira. Não
-- escreve em orders, drivers, wallets, ledger_entries nem bora_tokens (as duas
-- funções são STABLE e só fazem SELECT).
--
-- SEM ESTA MIGRAÇÃO a app nova funciona na mesma: `feature_descobrir` fica no
-- valor de recurso (desligado) e a secção "Descobrir" não aparece.
--
-- COMO SE REVERTE
--   drop function if exists public.descobrir_lista_do_mercado(text, text, integer);
--   drop function if exists public.descobrir_colecoes(boolean);
--   drop function if exists public._descobrir_num(jsonb, text[], numeric, numeric, numeric);
--   drop table if exists public.listas_prontas;
--   drop table if exists public.descobrir_lojas_da_terra;
--   delete from public.platform_settings where key in ('feature_descobrir', 'descobrir_colecoes');
--   -- (ou só desligar no painel: Clientes > Descobrir > "Seção Descobrir ligada")

-- ── 1 e 2. Interruptor e configuração ───────────────────────────────────────
insert into public.platform_settings (key, value, description, category) values
  ('feature_descobrir', 'false'::jsonb,
   'Secção "Descobrir" na página inicial do cliente: coleções de lojas que mudam sozinhas (a bombar hoje, bem avaliados, os da terra, baratos e bons, novos no Bora, para o frio) e listas prontas de mercado que enchem o carrinho num toque. Desligado: a secção some. Não muda nenhum valor cobrado ou pago.',
   'cliente'),
  ('descobrir_colecoes',
   jsonb_build_object(
     'minimo_lojas', 3,
     'maximo_lojas', 10,
     'a_bombar_hoje', jsonb_build_object('ligada', true, 'janelas_horas', jsonb_build_array(24, 72, 168)),
     'bem_avaliados', jsonb_build_object('ligada', true, 'nota_minima', 4.0, 'avaliacoes_minimas', 1),
     'os_da_terra', jsonb_build_object('ligada', true),
     'baratos_e_bons', jsonb_build_object('ligada', true, 'nota_minima', 4.0, 'so_metade_mais_barata', true),
     'novos_no_bora', jsonb_build_object('ligada', true, 'dias', 60),
     'para_o_frio', jsonb_build_object('ligada', true, 'termos', jsonb_build_array(
       'sopa', 'caldo', 'canja', 'ramen', 'lasanha', 'guisado', 'estufado',
       'cozido', 'feijoada', 'chocolate quente'))),
   'Coleções da secção "Descobrir" do cliente: ligar/desligar cada uma, mínimo de lojas para a coleção aparecer, janelas de horas de "A bombar hoje", nota mínima e palavras de "Para o frio". Edita-se em Clientes > Descobrir.',
   'cliente')
on conflict (key) do nothing;

-- ── 3. Marca "loja da terra" ────────────────────────────────────────────────
create table if not exists public.descobrir_lojas_da_terra (
  restaurant_id  text primary key references public.restaurants (id) on delete cascade,
  da_terra       boolean not null default true,
  atualizado_em  timestamptz not null default now(),
  atualizado_por uuid
);

comment on table public.descobrir_lojas_da_terra is
  'nota-90 B9 (05/12/2026): marca "loja da terra" (não é cadeia) para a coleção "Os da terra" da secção Descobrir. Desmarcar = da_terra false (a linha fica, para a semente não a voltar a marcar).';

alter table public.descobrir_lojas_da_terra enable row level security;

drop policy if exists descobrir_lojas_da_terra_admin on public.descobrir_lojas_da_terra;
create policy descobrir_lojas_da_terra_admin on public.descobrir_lojas_da_terra
  for all to authenticated
  using (public.is_admin())
  with check (public.is_admin());

revoke all on table public.descobrir_lojas_da_terra from public, anon;
grant select, insert, update, delete on table public.descobrir_lojas_da_terra to authenticated;
grant all on table public.descobrir_lojas_da_terra to service_role;

-- Semente: as lojas que não são cadeias (lista lida de `restaurants` a
-- 05/12/2026). ON CONFLICT DO NOTHING: nunca desfaz uma escolha do admin.
insert into public.descobrir_lojas_da_terra (restaurant_id)
select r.id
  from public.restaurants r
 where r.id in (
   'boom-burger-guarda', 'goola-acai-guarda', 'jyosmi-sushi-guarda',
   '12aa2cbb-01bd-443b-a17e-633c169d4864', 'sabores-brasil-guarda',
   'baresi-pastelaria-guarda', 'mrkebab-guarda', 'donerkebab-guarda',
   'fuku-sushi-guarda', 'pizzaria-central-guarda', 'pordosol-guarda',
   'tiagos-pizza-guarda', 'amaya-sushi-guarda', 'davinci-guarda',
   'farmacia-se-guarda', 'farmacia-teixeira-guarda', 'farmacia-rego-guarda',
   'a3-guarda')
on conflict (restaurant_id) do nothing;

-- ── 4. Listas prontas de mercado ────────────────────────────────────────────
create table if not exists public.listas_prontas (
  id            uuid primary key default gen_random_uuid(),
  slug          text not null unique,
  titulo        text not null,
  descricao     text not null default '',
  icone         text not null default 'cesto',
  -- [{"nome": "Leite", "pesquisa": "leite meio gordo", "unidades": 1}, ...]
  itens         jsonb not null default '[]'::jsonb,
  ordem         integer not null default 0,
  ativa         boolean not null default true,
  criado_em     timestamptz not null default now(),
  atualizado_em timestamptz not null default now(),
  constraint listas_prontas_itens_lista check (jsonb_typeof(itens) = 'array'),
  constraint listas_prontas_slug_formato check (slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$'),
  constraint listas_prontas_titulo_preenchido check (btrim(titulo) <> '')
);

comment on table public.listas_prontas is
  'nota-90 B9 (05/12/2026): listas prontas de mercado da secção Descobrir. Cada item é um pedido de produto (nome que o cliente lê, texto procurado no catálogo, unidades), resolvido no mercado escolhido por descobrir_lista_do_mercado. Sem preços: o preço vem sempre do catálogo.';

alter table public.listas_prontas enable row level security;

drop policy if exists listas_prontas_ler on public.listas_prontas;
create policy listas_prontas_ler on public.listas_prontas
  for select to authenticated
  using (ativa or public.is_admin());

drop policy if exists listas_prontas_admin on public.listas_prontas;
create policy listas_prontas_admin on public.listas_prontas
  for all to authenticated
  using (public.is_admin())
  with check (public.is_admin());

revoke all on table public.listas_prontas from public, anon;
grant select, insert, update, delete on table public.listas_prontas to authenticated;
grant all on table public.listas_prontas to service_role;

-- Sementes. Os textos de pesquisa foram experimentados a 05/12/2026 contra o
-- catálogo real de Continente, Auchan, Intermarché e Pingo Doce (só SELECT).
insert into public.listas_prontas (slug, titulo, descricao, icone, ordem, itens) values
  ('pequeno-almoco', 'Pequeno-almoço', 'O básico para começar bem o dia.', 'cafe', 1,
   '[{"nome":"Leite","pesquisa":"leite meio gordo","unidades":1},
     {"nome":"Pão de forma","pesquisa":"pão de forma","unidades":1},
     {"nome":"Manteiga","pesquisa":"manteiga com sal","unidades":1},
     {"nome":"Fiambre","pesquisa":"fiambre fatiado","unidades":1},
     {"nome":"Queijo","pesquisa":"queijo flamengo fatiado","unidades":1},
     {"nome":"Cereais","pesquisa":"cereais","unidades":1},
     {"nome":"Iogurtes","pesquisa":"iogurte natural","unidades":1},
     {"nome":"Sumo de laranja","pesquisa":"sumo de laranja","unidades":1}]'::jsonb),
  ('cabaz-da-semana', 'Cabaz da semana', 'A despensa da semana numa só entrega.', 'cesto', 2,
   '[{"nome":"Arroz","pesquisa":"arroz agulha","unidades":1},
     {"nome":"Massa","pesquisa":"massa esparguete","unidades":1},
     {"nome":"Azeite","pesquisa":"azeite virgem extra","unidades":1},
     {"nome":"Leite","pesquisa":"leite meio gordo","unidades":2},
     {"nome":"Ovos","pesquisa":"ovos classe m","unidades":1},
     {"nome":"Batata","pesquisa":"batata branca","unidades":1},
     {"nome":"Cebola","pesquisa":"cebola","unidades":1},
     {"nome":"Frango","pesquisa":"peito de frango","unidades":1},
     {"nome":"Atum","pesquisa":"atum em óleo","unidades":2},
     {"nome":"Papel higiénico","pesquisa":"papel higiénico","unidades":1},
     {"nome":"Detergente da loiça","pesquisa":"detergente loiça","unidades":1}]'::jsonb),
  ('jantar-rapido', 'Jantar rápido', 'Massa, molho e pouco mais: jantar na mesa em 20 minutos.', 'panela', 3,
   '[{"nome":"Massa","pesquisa":"massa esparguete","unidades":1},
     {"nome":"Polpa de tomate","pesquisa":"polpa de tomate","unidades":1},
     {"nome":"Carne picada","pesquisa":"carne picada","unidades":1},
     {"nome":"Queijo ralado","pesquisa":"queijo ralado","unidades":1},
     {"nome":"Salada","pesquisa":"salada","unidades":1},
     {"nome":"Pizza","pesquisa":"pizza","unidades":1}]'::jsonb),
  ('churrasco-de-domingo', 'Churrasco de domingo', 'Carne, pão e acompanhamentos para a brasa.', 'brasa', 4,
   '[{"nome":"Entrecosto","pesquisa":"entrecosto","unidades":1},
     {"nome":"Salsichas","pesquisa":"salsichas","unidades":1},
     {"nome":"Chouriço","pesquisa":"chouriço","unidades":1},
     {"nome":"Pão","pesquisa":"pão","unidades":1},
     {"nome":"Batata frita","pesquisa":"batata frita","unidades":1},
     {"nome":"Alface","pesquisa":"alface","unidades":1},
     {"nome":"Tomate","pesquisa":"tomate","unidades":1},
     {"nome":"Refrigerante","pesquisa":"refrigerante cola","unidades":1}]'::jsonb)
on conflict (slug) do nothing;

-- ── 5. Coleções ─────────────────────────────────────────────────────────────
-- Lê um número da configuração sem nunca rebentar: se o admin gravar outra
-- coisa (texto, nulo), vale o valor de recurso; o resultado fica entre
-- p_min e p_max.
create or replace function public._descobrir_num(
  p_cfg jsonb, p_caminho text[], p_recurso numeric, p_min numeric, p_max numeric)
returns numeric
language sql
immutable
set search_path to 'public'
as $function$
  select greatest(p_min, least(p_max,
           case when jsonb_typeof(p_cfg #> p_caminho) = 'number'
                then (p_cfg #>> p_caminho)::numeric
                else p_recurso end));
$function$;

revoke all on function public._descobrir_num(jsonb, text[], numeric, numeric, numeric) from public, anon;
grant execute on function public._descobrir_num(jsonb, text[], numeric, numeric, numeric) to authenticated, service_role;

-- SECURITY DEFINER porque o cliente não lê os pedidos dos outros; por isso só
-- sai a ORDEM das lojas, nunca a contagem. Ficam de fora: pedidos de teste, de
-- demonstração, cancelados e recusados; lojas de demonstração, "em breve",
-- suspensas, por aprovar e escondidas (so_lista_permissao).
create or replace function public.descobrir_colecoes(p_tudo boolean default false)
returns table (colecao text, posicao integer, ligada boolean, visivel boolean,
               janela_horas integer, lojas text[])
language sql
stable
security definer
set search_path to 'public'
as $function$
  with acesso as materialized (
    -- Só com sessão iniciada (ou o próprio servidor, para conferir à mão).
    select (auth.uid() is not null or session_user = 'postgres') as entra,
           -- "Tudo" (coleções desligadas ou com poucas lojas) só para o admin.
           (coalesce(p_tudo, false)
            and (coalesce(public.is_admin(), false)
                 or (auth.uid() is null and session_user = 'postgres'))) as tudo
  ),
  cfg as materialized (
    select coalesce((select s.value from public.platform_settings s
                      where s.key = 'descobrir_colecoes'
                        and jsonb_typeof(s.value) = 'object'), '{}'::jsonb) as c,
           coalesce((select (s.value #>> '{}') <> 'false' from public.platform_settings s
                      where s.key = 'feature_descobrir'), false) as on_
  ),
  par as materialized (
    select public._descobrir_num(c, '{minimo_lojas}', 3, 1, 20)::int as minimo,
           public._descobrir_num(c, '{maximo_lojas}', 10, 3, 30)::int as maximo,
           public._descobrir_num(c, '{bem_avaliados,nota_minima}', 4.0, 1, 5) as nota_avaliados,
           public._descobrir_num(c, '{bem_avaliados,avaliacoes_minimas}', 1, 1, 1000)::int as min_avaliacoes,
           public._descobrir_num(c, '{baratos_e_bons,nota_minima}', 4.0, 1, 5) as nota_baratos,
           coalesce((c #>> '{baratos_e_bons,so_metade_mais_barata}') <> 'false', true) as metade_barata,
           public._descobrir_num(c, '{novos_no_bora,dias}', 60, 1, 365)::int as dias_novos
      from cfg
  ),
  janelas_cfg as (
    select distinct greatest(1, least(720, (e.v #>> '{}')::numeric))::int as horas
      from cfg,
           jsonb_array_elements(
             case when jsonb_typeof(cfg.c #> '{a_bombar_hoje,janelas_horas}') = 'array'
                  then cfg.c #> '{a_bombar_hoje,janelas_horas}'
                  else '[]'::jsonb end) as e(v)
     where jsonb_typeof(e.v) = 'number'
  ),
  janelas as (
    select horas from janelas_cfg
    union all
    select v.h from (values (24), (72), (168)) v(h)
     where not exists (select 1 from janelas_cfg)
  ),
  frio_rx as (
    -- '(^| )(sopa|caldo|…)' sobre products.search_normalized (nome + categoria
    -- sem acentos). Só letras, números e espaços: nada de símbolos de regex.
    select '(^| )(' || string_agg(distinct z.t, '|') || ')' as rx
      from (select btrim(regexp_replace(public.bora_normalize(e.v #>> '{}'), '[^a-z0-9 ]', '', 'g')) as t
              from cfg,
                   jsonb_array_elements(
                     case when jsonb_typeof(cfg.c #> '{para_o_frio,termos}') = 'array'
                          then cfg.c #> '{para_o_frio,termos}'
                          else '[]'::jsonb end) as e(v)
             where jsonb_typeof(e.v) = 'string') z
     where length(z.t) >= 3
  ),
  lojas_vis as materialized (
    select r.id, r.name, r.category, r.avg_rating,
           coalesce(r.ratings_count, 0) as ratings_count,
           coalesce(r.aberta_ao_publico_em, r.created_at) as desde
      from public.restaurants r, acesso a
     where a.entra
       and r.approval_status = 'approved'
       and coalesce(r.is_active_admin, true)
       and not coalesce(r.coming_soon, false)
       and not coalesce(r.so_lista_permissao, false)
       and not public.is_demo_restaurant(r.id)
  ),
  pedidos as materialized (
    select o.restaurant_id, o.created_at
      from public.orders o
      join lojas_vis l on l.id = o.restaurant_id
     where o.created_at >= now() - make_interval(
             hours => greatest(720, (select max(j.horas) from janelas j)))
       and o.status not in ('cancelled', 'rejected')
       and not coalesce(o.is_test_order, false)
       and not public.is_demo_order(o)
  ),
  por_janela as (
    select j.horas, p.restaurant_id, count(*) as n, max(p.created_at) as ultimo
      from janelas j
      join pedidos p on p.created_at >= now() - make_interval(hours => j.horas)
     group by j.horas, p.restaurant_id
  ),
  janela_boa as (
    -- A janela mais curta em que há lojas que cheguem; senão, a mais curta.
    select coalesce(
             (select min(z.horas)
                from (select pj.horas from por_janela pj
                       group by pj.horas
                      having count(*) >= (select minimo from par)) z),
             (select min(j.horas) from janelas j)) as horas
  ),
  c_bombar as (
    select 'a_bombar_hoje'::text as colecao, pj.restaurant_id as id,
           row_number() over (order by pj.n desc, pj.ultimo desc, pj.restaurant_id) as ord
      from por_janela pj
     where pj.horas = (select horas from janela_boa)
  ),
  media_geral as (
    select coalesce(avg(l.avg_rating), 4.5) as m
      from lojas_vis l
     where l.ratings_count > 0 and l.avg_rating is not null
  ),
  c_avaliados as (
    -- Média ponderada: 3 avaliações "de peso" puxam a loja para a média geral,
    -- para uma loja com 1 avaliação de 5 não passar à frente de uma com 30.
    select 'bem_avaliados'::text, l.id,
           row_number() over (
             order by ((l.ratings_count * l.avg_rating + 3 * mg.m) / (l.ratings_count + 3)) desc,
                      l.ratings_count desc, l.name, l.id)
      from lojas_vis l, media_geral mg, par
     where l.avg_rating is not null
       and l.avg_rating >= par.nota_avaliados
       and l.ratings_count >= par.min_avaliacoes
  ),
  pedidos_30 as (
    select p.restaurant_id, count(*) as n
      from pedidos p
     where p.created_at >= now() - interval '30 days'
     group by p.restaurant_id
  ),
  c_terra as (
    select 'os_da_terra'::text, l.id,
           row_number() over (order by coalesce(p3.n, 0) desc, l.name, l.id)
      from lojas_vis l
      join public.descobrir_lojas_da_terra t on t.restaurant_id = l.id and t.da_terra
      left join pedidos_30 p3 on p3.restaurant_id = l.id
  ),
  comida as materialized (
    -- Lojas de comida: preço mediano dos produtos e quantos são "do frio".
    select p.restaurant_id as id,
           percentile_cont(0.5) within group (order by p.price) as mediana,
           count(*) filter (where p.search_normalized ~ (select f.rx from frio_rx f)) as n_frio
      from public.products p
      join lojas_vis l on l.id = p.restaurant_id
     where l.category in ('restaurant', 'festas')
       and p.is_available
       and p.price > 0
     group by p.restaurant_id
  ),
  corte as (
    select percentile_cont(0.5) within group (order by c.mediana) as m from comida c
  ),
  c_baratos as (
    select 'baratos_e_bons'::text, l.id,
           row_number() over (order by c.mediana, l.avg_rating desc, l.name, l.id)
      from lojas_vis l
      join comida c on c.id = l.id, corte, par
     where l.avg_rating is not null
       and l.avg_rating >= par.nota_baratos
       and l.ratings_count >= 1
       and (not par.metade_barata or c.mediana <= corte.m)
  ),
  c_novos as (
    select 'novos_no_bora'::text, l.id,
           row_number() over (order by l.desde desc, l.name, l.id)
      from lojas_vis l, par
     where l.desde >= now() - make_interval(days => par.dias_novos)
  ),
  c_frio as (
    select 'para_o_frio'::text, l.id,
           row_number() over (order by c.n_frio desc, l.name, l.id)
      from lojas_vis l
      join comida c on c.id = l.id
     where c.n_frio > 0
  ),
  todas as (
    select * from c_bombar
    union all select * from c_avaliados
    union all select * from c_terra
    union all select * from c_baratos
    union all select * from c_novos
    union all select * from c_frio
  ),
  juntas as (
    select t.colecao, array_agg(t.id order by t.ord) as ids
      from todas t
     where t.ord <= (select maximo from par)
     group by t.colecao
  ),
  catalogo as (
    select v.colecao, v.posicao
      from (values ('a_bombar_hoje', 1), ('bem_avaliados', 2), ('os_da_terra', 3),
                   ('baratos_e_bons', 4), ('novos_no_bora', 5), ('para_o_frio', 6)) v(colecao, posicao)
  )
  select k.colecao,
         k.posicao,
         lig.ligada,
         (lig.ligada and cardinality(coalesce(j.ids, '{}'::text[])) >= par.minimo) as visivel,
         case when k.colecao = 'a_bombar_hoje' then (select jb.horas from janela_boa jb) end as janela_horas,
         coalesce(j.ids, '{}'::text[]) as lojas
    from catalogo k
    cross join par
    cross join acesso a
    cross join cfg
    left join juntas j on j.colecao = k.colecao
    cross join lateral (
      select coalesce((cfg.c #>> array[k.colecao, 'ligada']) <> 'false', true) as ligada
    ) lig
   where a.entra
     and (a.tudo
          or (cfg.on_ and lig.ligada
              and cardinality(coalesce(j.ids, '{}'::text[])) >= par.minimo))
   order by k.posicao;
$function$;

comment on function public.descobrir_colecoes(boolean) is
  'nota-90 B9 (05/12/2026): coleções da secção Descobrir. Por coleção, a lista ordenada de ids de loja (só a ordem; nenhuma contagem de pedidos nem dado de cliente). p_tudo = true só para admin: devolve as 6, mesmo desligadas ou com poucas lojas.';

-- Nasce fechada a anónimos; só quem tem sessão a chama.
revoke all on function public.descobrir_colecoes(boolean) from public, anon;
grant execute on function public.descobrir_colecoes(boolean) to authenticated, service_role;

-- ── 6. Lista pronta resolvida no catálogo de um mercado ─────────────────────
-- SECURITY INVOKER de propósito: lê só o que quem chama já pode ler
-- (listas ativas, catálogo público) e a pesquisa é a da lupa da loja.
create or replace function public.descobrir_lista_do_mercado(
  p_lista text, p_restaurant_id text, p_opcoes integer default 5)
returns jsonb
language sql
stable
set search_path to 'public'
as $function$
  with entra as (
    select (auth.uid() is not null or session_user = 'postgres') as sim,
           coalesce((select (s.value #>> '{}') <> 'false' from public.platform_settings s
                      where s.key = 'feature_descobrir'), false) as ligado
  ),
  lista as (
    select l.slug, l.titulo, l.itens
      from public.listas_prontas l, entra
     where entra.sim and entra.ligado
       and l.slug = p_lista
       and l.ativa
  ),
  loja as (
    select r.id
      from public.restaurants r, entra
     where entra.sim
       and r.id = p_restaurant_id
       and r.approval_status = 'approved'
       and coalesce(r.is_active_admin, true)
       and not coalesce(r.coming_soon, false)
       and not coalesce(r.so_lista_permissao, false)
       and not public.is_demo_restaurant(r.id)
  ),
  itens as (
    select e.ord,
           btrim(coalesce(e.v ->> 'nome', '')) as nome,
           btrim(coalesce(nullif(btrim(coalesce(e.v ->> 'pesquisa', '')), ''), e.v ->> 'nome', '')) as pesquisa,
           public._descobrir_num(e.v, '{unidades}', 1, 1, 20)::int as unidades
      from lista, jsonb_array_elements(lista.itens) with ordinality as e(v, ord)
     where jsonb_typeof(e.v) = 'object'
  ),
  resolvidos as (
    select i.ord, i.nome, i.unidades,
           coalesce((
             select jsonb_agg(z.j order by z.score desc, z.name)
               from (
                 select public.loja_produto_json(p) - 'partner_shelf_price' - 'shelf_price_per_kg' as j, x.score, x.name
                   from public.pesquisa_produtos(i.pesquisa, lj.id, 24) x
                   join public.products p on p.id = x.id
                  where x.match_kind in ('exato', 'comeca', 'texto', 'sinonimo')
                    and p.is_available
                    and p.price > 0
                    and not coalesce(p.sold_by_weight, false)
                    and not coalesce(p.age_restricted, false)
                    and (p.esgotado_ate is null or p.esgotado_ate <= now())
                    -- Regra do "+": produto com opções nunca entra direto.
                    and not exists (select 1 from public.product_option_groups g
                                     where g.product_id = p.id)
                  order by x.score desc, x.name
                  limit greatest(1, least(coalesce(p_opcoes, 5), 8))
               ) z), '[]'::jsonb) as opcoes
      from itens i
      cross join loja lj
     where i.nome <> ''
  )
  select case
    when not (select sim from entra) then
      jsonb_build_object('ok', false, 'erro', 'sem_sessao')
    when not (select ligado from entra) then
      jsonb_build_object('ok', false, 'erro', 'desligado')
    when not exists (select 1 from lista) then
      jsonb_build_object('ok', false, 'erro', 'lista_desconhecida')
    when not exists (select 1 from loja) then
      jsonb_build_object('ok', false, 'erro', 'mercado_indisponivel')
    else jsonb_build_object(
      'ok', true,
      'lista', (select slug from lista),
      'titulo', (select titulo from lista),
      'restaurant_id', (select id from loja),
      'itens', coalesce((
        select jsonb_agg(jsonb_build_object(
                 'nome', r.nome, 'unidades', r.unidades, 'opcoes', r.opcoes)
               order by r.ord)
          from resolvidos r), '[]'::jsonb))
  end;
$function$;

comment on function public.descobrir_lista_do_mercado(text, text, integer) is
  'nota-90 B9 (05/12/2026): resolve uma lista pronta no catálogo de um mercado (motor pesquisa_produtos). Por pedido de produto devolve até p_opcoes produtos no formato do catálogo (loja_produto_json); sem produtos com opções, ao peso ou para maiores de 18. Só leitura; não calcula preços.';

revoke all on function public.descobrir_lista_do_mercado(text, text, integer) from public, anon;
grant execute on function public.descobrir_lista_do_mercado(text, text, integer) to authenticated, service_role;

-- CONFERIR DEPOIS DE APLICAR (só leitura):
--   select colecao, ligada, visivel, janela_horas, lojas from public.descobrir_colecoes(true);
--     -- a 05/12/2026 o corpo desta função, corrido à mão como SELECT simples,
--     -- deu as 6 coleções visíveis (ver docs/propostas/nota-90-2026-12-05/b9/).
--   select public.descobrir_lista_do_mercado('pequeno-almoco', 'continente-guarda');
--   select has_function_privilege('anon', 'public.descobrir_colecoes(boolean)', 'execute');                  -- false
--   select has_function_privilege('anon', 'public.descobrir_lista_do_mercado(text, text, integer)', 'execute'); -- false
--   select slug, titulo, jsonb_array_length(itens) from public.listas_prontas order by ordem;
--   select count(*) from public.descobrir_lojas_da_terra where da_terra;

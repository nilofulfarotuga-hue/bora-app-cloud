-- B9 · PROVA no servidor (Postgres 16 local, base descartável).
-- Corre DEPOIS de 00_base_local.sql, da PROPOSTA, de 01_escolhas_do_admin.sql
-- e da PROPOSTA outra vez (ver correr_prova.sh). Cada linha "OK ..." é uma
-- afirmação verificada; a primeira que falhar pára tudo com erro.
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on

create schema prova;
grant usage on schema prova to anon, authenticated, service_role;

create function prova.ok(p_cond boolean, p_msg text) returns text language plpgsql as $$
begin
  if p_cond is not true then raise exception 'FALHOU: %', p_msg; end if;
  return 'OK  ' || p_msg;
end $$;
-- corre o SQL com o papel atual e devolve o SQLSTATE (ou SEM_ERRO)
create function prova.estado(p_sql text) returns text language plpgsql as $$
begin
  execute p_sql;
  return 'SEM_ERRO';
exception when others then
  return sqlstate;
end $$;
-- as lojas de uma coleção, como a app as recebe
create function prova.lojas(p_colecao text, p_tudo boolean default false) returns text[]
language sql stable as $$
  select c.lojas from public.descobrir_colecoes(p_tudo) c where c.colecao = p_colecao
$$;
-- os ids das opções da linha p_nome de uma lista resolvida
create function prova.opcoes(p_resposta jsonb, p_nome text) returns text[]
language sql stable as $$
  select coalesce(array_agg(o.v ->> 'id' order by o.ord), '{}')
    from jsonb_array_elements(p_resposta -> 'itens') i(v),
         jsonb_array_elements(i.v -> 'opcoes') with ordinality o(v, ord)
   where i.v ->> 'nome' = p_nome
$$;
grant execute on all functions in schema prova to anon, authenticated;

\set admin   '''00000000-0000-0000-0000-00000000000a'''
\set cliente '''00000000-0000-0000-0000-00000000000c'''

-- ── 0. Estrutura (como postgres) ────────────────────────────────────────────
select prova.ok((select value = 'false'::jsonb and category = 'cliente' from public.platform_settings where key = 'feature_descobrir'),
  'interruptor feature_descobrir criado DESLIGADO (false, categoria cliente)');
-- O resto da prova corre com o interruptor ligado, como o admin o ligará no painel.
update public.platform_settings set value = 'true'::jsonb where key = 'feature_descobrir';
select prova.ok((select (value ->> 'minimo_lojas')::int = 3 and jsonb_array_length(value #> '{para_o_frio,termos}') = 10
                   from public.platform_settings where key = 'descobrir_colecoes'),
  'configuração descobrir_colecoes criada (mínimo 3, 10 palavras do frio)');
select prova.ok((select bool_and(c.relrowsecurity) and count(*) = 2 from pg_class c
                  where c.oid in ('public.listas_prontas'::regclass, 'public.descobrir_lojas_da_terra'::regclass)),
  'as 2 tabelas novas nascem com RLS ligada');
select prova.ok(
  not has_function_privilege('anon', 'public.descobrir_colecoes(boolean)', 'execute')
  and not has_function_privilege('anon', 'public.descobrir_lista_do_mercado(text, text, integer)', 'execute')
  and not has_function_privilege('anon', 'public._descobrir_num(jsonb, text[], numeric, numeric, numeric)', 'execute')
  and not has_function_privilege('public', 'public.descobrir_colecoes(boolean)', 'execute'),
  'as 3 funções novas estão fechadas a anon e a public');
select prova.ok(
  has_function_privilege('authenticated', 'public.descobrir_colecoes(boolean)', 'execute')
  and has_function_privilege('authenticated', 'public.descobrir_lista_do_mercado(text, text, integer)', 'execute'),
  'quem tem sessão pode chamar as 2 funções');
select prova.ok((select bool_and(p.provolatile = 's') from pg_proc p
                  where p.oid in ('public.descobrir_colecoes(boolean)'::regprocedure,
                                  'public.descobrir_lista_do_mercado(text, text, integer)'::regprocedure)),
  'as 2 funções são STABLE: só leem, não podem escrever');
select prova.ok(
  (select p.prosecdef and p.proconfig @> array['search_path=public'] from pg_proc p where p.oid = 'public.descobrir_colecoes(boolean)'::regprocedure)
  and (select not p.prosecdef and p.proconfig @> array['search_path=public'] from pg_proc p where p.oid = 'public.descobrir_lista_do_mercado(text, text, integer)'::regprocedure),
  'descobrir_colecoes é DEFINER com search_path fixo; a das listas é INVOKER');
select prova.ok(pg_get_function_result('public.descobrir_colecoes(boolean)'::regprocedure)
                  = 'TABLE(colecao text, posicao integer, ligada boolean, visivel boolean, janela_horas integer, lojas text[])',
  'descobrir_colecoes devolve só coleção, posição, ligada, visível, janela e ids de loja: nenhuma contagem');
select prova.ok((select count(*) = 4 from public.listas_prontas where slug in ('pequeno-almoco', 'cabaz-da-semana', 'jantar-rapido', 'churrasco-de-domingo')),
  'as 4 listas-semente existem');
select prova.ok((select count(*) = 9 from public.descobrir_lojas_da_terra),
  'semente "da terra": só as lojas da lista que existem nesta base (9)');

-- ── 1. A 2.ª aplicação não desfez as escolhas do admin ──────────────────────
select prova.ok((select not da_terra from public.descobrir_lojas_da_terra where restaurant_id = 'fuku-sushi-guarda'),
  'idempotente: a loja que o admin desmarcou continua desmarcada');
select prova.ok((select titulo = 'Pequeno-almoço da casa' from public.listas_prontas where slug = 'pequeno-almoco'),
  'idempotente: o título que o admin mudou continua mudado');
select prova.ok((select (value #>> '{novos_no_bora,dias}')::int = 45 from public.platform_settings where key = 'descobrir_colecoes'),
  'idempotente: a configuração que o admin gravou continua gravada');
select prova.ok((select count(*) = 5 from public.listas_prontas),
  'idempotente: a lista que o admin criou continua lá (5 listas, nenhuma repetida)');
update public.platform_settings set value = jsonb_set(value, '{novos_no_bora,dias}', '60'::jsonb) where key = 'descobrir_colecoes';

-- ── 2. Sem sessão (como a app: authenticator → anon / authenticated) ────────
set session authorization authenticator;
set role anon;
select set_config('request.jwt.claim.sub', '', false);
select prova.ok(prova.estado('select * from public.descobrir_colecoes()') = '42501',
  'anon: descobrir_colecoes recusa (permission denied)');
select prova.ok(prova.estado($$select public.descobrir_lista_do_mercado('pequeno-almoco', 'continente-guarda')$$) = '42501',
  'anon: descobrir_lista_do_mercado recusa');
select prova.ok(prova.estado('select * from public.listas_prontas') = '42501'
            and prova.estado('select * from public.descobrir_lojas_da_terra') = '42501',
  'anon: nem lê as tabelas novas');
set role authenticated;
select prova.ok((select count(*) = 0 from public.descobrir_colecoes())
            and (select count(*) = 0 from public.descobrir_colecoes(true)),
  'papel authenticated sem utilizador (auth.uid() nulo): 0 coleções, mesmo com p_tudo');
select prova.ok(public.descobrir_lista_do_mercado('pequeno-almoco', 'continente-guarda') = '{"ok": false, "erro": "sem_sessao"}'::jsonb,
  'papel authenticated sem utilizador: a lista responde sem_sessao');

-- ── 3. Cliente com sessão: as coleções ──────────────────────────────────────
select set_config('request.jwt.claim.sub', :cliente, false);
select prova.ok((select count(*) = 0 from public.orders),
  'o cliente não consegue ler os pedidos dos outros (RLS de orders)');
select prova.ok((select array_agg(colecao order by posicao) = array['a_bombar_hoje', 'bem_avaliados', 'os_da_terra', 'baratos_e_bons', 'novos_no_bora', 'para_o_frio']
                   and bool_and(ligada) and bool_and(visivel) from public.descobrir_colecoes()),
  'cliente: recebe as 6 coleções, pela ordem do painel, todas visíveis');
select prova.ok(prova.lojas('a_bombar_hoje') = array['mcdonalds-guarda', 'boom-burger-guarda', 'fuku-sushi-guarda', 'goola-acai-guarda'],
  'a bombar: mais pedidos primeiro; cancelados, recusados, de teste e de demonstração não contam');
select prova.ok((select janela_horas = 72 from public.descobrir_colecoes() where colecao = 'a_bombar_hoje'),
  'a bombar: em 24 h só havia 2 lojas, a janela alargou para 72 h');
select prova.ok((select bool_and(janela_horas is null) from public.descobrir_colecoes() where colecao <> 'a_bombar_hoje'),
  'as outras coleções não têm janela');
select prova.ok(prova.lojas('bem_avaliados') = array['boom-burger-guarda', 'sabores-brasil-guarda', 'goola-acai-guarda', 'fuku-sushi-guarda', 'kfc-guarda'],
  'bem avaliados: nota >= 4,0, média ponderada (4,8 com 10 avaliações à frente de 5,0 com 1)');
select prova.ok(prova.lojas('os_da_terra') = array['boom-burger-guarda', 'goola-acai-guarda', 'pizzaria-central-guarda', 'sabores-brasil-guarda'],
  'os da terra: só as marcadas (sem a que o admin desmarcou), as mais pedidas primeiro');
select prova.ok(prova.lojas('baratos_e_bons') = array['goola-acai-guarda', 'boom-burger-guarda', 'kfc-guarda'],
  'baratos e bons: nota >= 4,0 e preço mediano na metade mais barata, o mais barato primeiro');
select prova.ok(prova.lojas('novos_no_bora') = array['pizzaria-central-guarda', 'boom-burger-guarda', 'kfc-guarda'],
  'novos no Bora: 60 dias pela data de abertura ao público (ou de criação), o mais novo primeiro');
select prova.ok(prova.lojas('para_o_frio') = array['sabores-brasil-guarda', 'fuku-sushi-guarda', 'mcdonalds-guarda', 'pizzaria-central-guarda'],
  'para o frio: lojas com sopas e pratos quentes; "ensopado" não conta como sopa');
select prova.ok((select not exists (
    select 1 from public.descobrir_colecoes(true) c, unnest(c.lojas) l(id)
     where l.id in ('davinci-guarda', 'demo-restaurante', 'a3-guarda', 'tiagos-pizza-guarda', 'mrkebab-guarda', 'auchan-guarda'))),
  'lojas "em breve", de demonstração, escondidas, por aprovar e suspensas nunca aparecem');
select prova.ok((select count(*) = 6 from public.descobrir_colecoes(true))
            and (select bool_and(visivel) from public.descobrir_colecoes(true)),
  'cliente com p_tudo = true recebe o mesmo que sem ele (p_tudo é só do admin)');

-- ── 4. Painel: desligar, mínimo de lojas, lixo na configuração ──────────────
reset role; reset session authorization;
update public.platform_settings set value = jsonb_set(value, '{minimo_lojas}', '4'::jsonb) where key = 'descobrir_colecoes';
update public.platform_settings set value = jsonb_set(value, '{para_o_frio,ligada}', 'false'::jsonb) where key = 'descobrir_colecoes';
set session authorization authenticator; set role authenticated;
select prova.ok((select array_agg(colecao order by posicao) = array['a_bombar_hoje', 'bem_avaliados', 'os_da_terra'] from public.descobrir_colecoes()),
  'mínimo 4: as coleções com 3 lojas somem; a desligada no painel some');
select set_config('request.jwt.claim.sub', :admin, false);
select prova.ok((select count(*) = 6 from public.descobrir_colecoes(true)),
  'admin com p_tudo: vê as 6, mesmo desligadas ou com poucas lojas');
select prova.ok((select array_agg(colecao order by posicao) = array['baratos_e_bons', 'novos_no_bora', 'para_o_frio']
                   from public.descobrir_colecoes(true) where not visivel)
            and (select not ligada and cardinality(lojas) = 4 from public.descobrir_colecoes(true) where colecao = 'para_o_frio'),
  'admin: as 3 que o cliente não vê vêm marcadas visivel = false, com as lojas que teriam');
select prova.ok((select count(*) = 3 from public.descobrir_colecoes()),
  'admin sem p_tudo vê o mesmo que o cliente');

reset role; reset session authorization;
update public.platform_settings set value = value || '{"minimo_lojas": "muitas", "maximo_lojas": null}'::jsonb || jsonb_build_object('para_o_frio', (value -> 'para_o_frio') || '{"ligada": true, "termos": "sopa"}'::jsonb)
 where key = 'descobrir_colecoes';
set session authorization authenticator; set role authenticated;
select set_config('request.jwt.claim.sub', :cliente, false);
select prova.ok((select array_agg(colecao order by posicao) = array['a_bombar_hoje', 'bem_avaliados', 'os_da_terra', 'baratos_e_bons', 'novos_no_bora'] from public.descobrir_colecoes()),
  'lixo na configuração (texto no mínimo, nulo no máximo, palavras que não são lista): não rebenta, vale o valor de recurso');

reset role; reset session authorization;
update public.platform_settings set value = 'false'::jsonb where key = 'feature_descobrir';
set session authorization authenticator; set role authenticated;
select prova.ok((select count(*) = 0 from public.descobrir_colecoes()),
  'feature_descobrir desligado: o cliente não recebe coleções');
select prova.ok(public.descobrir_lista_do_mercado('pequeno-almoco', 'continente-guarda') ->> 'erro' = 'desligado',
  'feature_descobrir desligado: a lista responde desligado');
select set_config('request.jwt.claim.sub', :admin, false);
select prova.ok((select count(*) = 6 from public.descobrir_colecoes(true)),
  'feature_descobrir desligado: o admin continua a ver as 6 no painel');
reset role; reset session authorization;
update public.platform_settings set value = 'true'::jsonb where key = 'feature_descobrir';

-- ── 5. Tabelas: o cliente lê as listas ativas e não escreve nada ────────────
update public.listas_prontas set ativa = false where slug = 'jantar-rapido';
set session authorization authenticator; set role authenticated;
select set_config('request.jwt.claim.sub', :cliente, false);
select prova.ok((select count(*) = 4 and bool_and(ativa) from public.listas_prontas),
  'cliente: lê só as listas ativas (4 de 5)');
select prova.ok((select count(*) = 0 from public.descobrir_lojas_da_terra),
  'cliente: não lê a tabela das lojas da terra');
select prova.ok(prova.estado($$insert into public.listas_prontas (slug, titulo) values ('minha', 'Minha')$$) = '42501',
  'cliente: não cria listas (RLS)');
update public.listas_prontas set titulo = 'Hackeada' where slug = 'pequeno-almoco';
delete from public.listas_prontas where slug = 'cabaz-da-semana';
update public.descobrir_lojas_da_terra set da_terra = true;
select prova.ok(prova.estado($$insert into public.descobrir_lojas_da_terra (restaurant_id) values ('kfc-guarda')$$) = '42501',
  'cliente: não marca lojas da terra (RLS)');
select set_config('request.jwt.claim.sub', :admin, false);
select prova.ok((select count(*) = 5 from public.listas_prontas)
            and (select titulo = 'Pequeno-almoço da casa' from public.listas_prontas where slug = 'pequeno-almoco')
            and (select count(*) = 9 from public.descobrir_lojas_da_terra)
            and (select not da_terra from public.descobrir_lojas_da_terra where restaurant_id = 'fuku-sushi-guarda'),
  'cliente: os UPDATE/DELETE/INSERT dele não mexeram em nada; o admin lê tudo (5 listas, 9 lojas)');
select prova.ok(prova.estado($$insert into public.listas_prontas (slug, titulo) values ('Com Espaços', 'x')$$) = '23514'
            and prova.estado($$insert into public.listas_prontas (slug, titulo, itens) values ('objeto', 'x', '{}'::jsonb)$$) = '23514'
            and prova.estado($$insert into public.listas_prontas (slug, titulo) values ('vazio', '  ')$$) = '23514',
  'admin: slug mal formado, itens que não são lista e título vazio são recusados (CHECK)');

-- ── 6. Lista pronta resolvida no mercado ────────────────────────────────────
select set_config('request.jwt.claim.sub', :cliente, false);
select public.descobrir_lista_do_mercado('pequeno-almoco', 'continente-guarda') as r \gset
select prova.ok((:'r'::jsonb ->> 'ok')::boolean and :'r'::jsonb ->> 'lista' = 'pequeno-almoco'
            and :'r'::jsonb ->> 'titulo' = 'Pequeno-almoço da casa' and :'r'::jsonb ->> 'restaurant_id' = 'continente-guarda',
  'lista: responde ok com a lista, o título e o mercado');
select prova.ok((select array_agg(i.v ->> 'nome' order by i.ord) = array['Leite', 'Pão de forma', 'Manteiga', 'Fiambre', 'Queijo', 'Cereais', 'Iogurtes', 'Sumo de laranja']
                   from jsonb_array_elements(:'r'::jsonb -> 'itens') with ordinality i(v, ord)),
  'lista: uma linha por pedido de produto, pela ordem da lista');
select prova.ok(prova.opcoes(:'r'::jsonb, 'Leite') = array['c-leite-voltou', 'c-leite-mimosa', 'c-leite-marca'],
  'leite: ficam de fora o que tem opções, ao peso, +18, esgotado, indisponível, sem preço e o "parecido"; o que já voltou de esgotado entra');
select prova.ok(prova.opcoes(:'r'::jsonb, 'Pão de forma') = array['c-pao'],
  'pão de forma: a pesquisa sem acentos encontra o produto');
select prova.ok(prova.opcoes(:'r'::jsonb, 'Fiambre') = '{}' and prova.opcoes(:'r'::jsonb, 'Manteiga') = '{}',
  'o que o mercado não tem vem com opções vazias (a app mostra "Não há neste mercado")');
select prova.ok(prova.opcoes(:'r'::jsonb, 'Cereais') = array['c-cereais-1', 'c-cereais-2', 'c-cereais-3', 'c-cereais-4', 'c-cereais-5'],
  'cereais: no máximo 5 marcas por omissão');
select prova.ok(cardinality(prova.opcoes(public.descobrir_lista_do_mercado('pequeno-almoco', 'continente-guarda', 1), 'Cereais')) = 1
            and cardinality(prova.opcoes(public.descobrir_lista_do_mercado('pequeno-almoco', 'continente-guarda', 99), 'Cereais')) = 8
            and cardinality(prova.opcoes(public.descobrir_lista_do_mercado('pequeno-almoco', 'continente-guarda', 0), 'Cereais')) = 1
            and cardinality(prova.opcoes(public.descobrir_lista_do_mercado('pequeno-almoco', 'continente-guarda', null), 'Cereais')) = 5,
  'p_opcoes fica entre 1 e 8 (1 → 1, 99 → 8, 0 → 1, nulo → 5)');
select prova.ok((select bool_and(o.v ? 'id' and o.v ? 'restaurant_id' and o.v ? 'name' and o.v ? 'price')
                   from jsonb_array_elements(:'r'::jsonb -> 'itens') i(v), jsonb_array_elements(i.v -> 'opcoes') o(v)),
  'cada opção vem no formato do catálogo (loja_produto_json), com o preço de catálogo tal como está');
select prova.ok(prova.opcoes(public.descobrir_lista_do_mercado('pequeno-almoco', 'pingodoce-guarda'), 'Leite') = array['p-leite'],
  'outro mercado: só produtos desse mercado');
select prova.ok((select (i.v ->> 'unidades')::int = 2 from jsonb_array_elements(public.descobrir_lista_do_mercado('cabaz-da-semana', 'continente-guarda') -> 'itens') i(v) where i.v ->> 'nome' = 'Leite')
            and (select (i.v ->> 'unidades')::int = 3 from jsonb_array_elements(public.descobrir_lista_do_mercado('lanche-da-tarde', 'continente-guarda') -> 'itens') i(v)),
  'as unidades de cada pedido vêm da lista (2 leites no cabaz; 3 na lista criada pelo admin)');
select prova.ok(public.descobrir_lista_do_mercado('nao-existe', 'continente-guarda') ->> 'erro' = 'lista_desconhecida'
            and public.descobrir_lista_do_mercado('jantar-rapido', 'continente-guarda') ->> 'erro' = 'lista_desconhecida',
  'lista que não existe ou está desligada: lista_desconhecida');
select prova.ok(public.descobrir_lista_do_mercado('pequeno-almoco', 'auchan-guarda') ->> 'erro' = 'mercado_indisponivel'
            and public.descobrir_lista_do_mercado('pequeno-almoco', 'nao-existe') ->> 'erro' = 'mercado_indisponivel'
            and public.descobrir_lista_do_mercado('pequeno-almoco', 'tiagos-pizza-guarda') ->> 'erro' = 'mercado_indisponivel',
  'mercado "em breve", por aprovar ou que não existe: mercado_indisponivel');

-- ── 7. Nada foi escrito onde não devia ──────────────────────────────────────
reset role; reset session authorization;
select prova.ok((select count(*) = 71 from public.orders) and (select count(*) = 15 from public.restaurants),
  'orders e restaurants ficaram como estavam (71 pedidos, 15 lojas)');
select 'FIM  todas as afirmações passaram';

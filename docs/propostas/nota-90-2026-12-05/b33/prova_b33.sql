-- B33 · afirmações da prova LOCAL (corre depois de 00_base_local + 01_dados_prova + 02_esperado
-- + as 2 partes da PROPOSTA). Cada linha "OK ..." é uma afirmação que passou; a primeira que
-- falha pára tudo (ON_ERROR_STOP) com a mensagem FALHOU.
-- Os números certos vêm de contas_a_mao.py (02_esperado.sql) e estão escritos em DINHEIRO.md.

\set ON_ERROR_STOP 1
\set cliente   '''11111111-1111-1111-1111-111111111111'''
\set cliente2  '''22222222-2222-2222-2222-222222222222'''
\set admin     '''99999999-9999-9999-9999-999999999999'''
\set lista '[{"nome":"leite meio gordo 1l","unidades":6},{"nome":"ovos 12 un","unidades":1},{"nome":"arroz agulha 1kg","unidades":2},{"nome":"esparguete 500g","unidades":2},{"nome":"azeite virgem extra 750ml","unidades":1},{"nome":"açúcar 1kg","unidades":1},{"nome":"pão de forma","unidades":1},{"nome":"manteiga 250g","unidades":1},{"nome":"iogurte natural 4x120g","unidades":1},{"nome":"bananas","unidades":1},{"nome":"café moído 250g","unidades":1},{"nome":"papel higiénico 12 rolos","unidades":1},{"nome":"detergente roupa","unidades":1},{"nome":"atum","unidades":3},{"nome":"água 1,5l","unidades":6}]'

insert into auth.users (id, email, raw_app_meta_data) values
  (:cliente, 'cliente@teste.local', '{}'), (:cliente2, 'cliente2@teste.local', '{}'),
  (:admin, 'admin@teste.local', '{"role":"admin"}');

create function pg_temp.ok(p_cond boolean, p_txt text) returns text language plpgsql as $$
begin
  if p_cond is not true then raise exception 'FALHOU: %', p_txt; end if;
  return 'OK ' || p_txt;
end $$;

create table public.prova_res (cenario text primary key, j jsonb);

-- 1. Ajudantes ------------------------------------------------------------------------------
select pg_temp.ok(public._lista_barata_tamanho('Leite UHT Meio Gordo (emb. 1 lt)') = 'ml:1000', 'tamanho: "emb. 1 lt" = 1000 ml');
select pg_temp.ok(public._lista_barata_tamanho('LEITE AUCHAN UHT 1L') = 'ml:1000', 'tamanho: "1L" = 1000 ml');
select pg_temp.ok(public._lista_barata_tamanho('Água (emb. 1,5 lt)') = 'ml:1500', 'tamanho: "1,5 lt" = 1500 ml (vírgula)');
select pg_temp.ok(public._lista_barata_tamanho('ÁGUA 1.5L') = 'ml:1500', 'tamanho: "1.5L" = 1500 ml (ponto)');
select pg_temp.ok(public._lista_barata_tamanho('Iogurte (emb. 4 x 120 g)') = 'g:480', 'tamanho: "4 x 120 g" = 480 g (pack)');
select pg_temp.ok(public._lista_barata_tamanho('IOGURTE 4X120G') = 'g:480', 'tamanho: "4X120G" = 480 g');
select pg_temp.ok(public._lista_barata_tamanho('Arroz 1 kg') = 'g:1000', 'tamanho: "1 kg" = 1000 g');
select pg_temp.ok(public._lista_barata_tamanho('Ovos Frescos M 12 unidades') = 'un:12', 'tamanho: "12 unidades" = 12 un');
select pg_temp.ok(public._lista_barata_tamanho('Papel (emb. 12 rolos)') = 'un:12', 'tamanho: "12 rolos" = 12 un');
select pg_temp.ok(public._lista_barata_tamanho('Vinho 75 cl') = 'ml:750', 'tamanho: "75 cl" = 750 ml');
select pg_temp.ok(public._lista_barata_tamanho('bananas') is null, 'tamanho: sem número = nenhum');
select pg_temp.ok(public._lista_barata_tamanho('2 limões') is null, 'tamanho: "2 limões" não é embalagem');
select pg_temp.ok(public._lista_barata_palavras('Pão de Forma') = array['forma', 'pao'], 'palavras: sem acentos, sem "de"');
select pg_temp.ok(public._lista_barata_palavras('bananas 1kg') = array['banana'], 'palavras: plural e tamanho saem');
select pg_temp.ok(public._lista_barata_palavras('limões') = array['limao'], 'palavras: "limões" → "limao"');
select pg_temp.ok(public._lista_barata_palavras('papel higiénico 12 rolos') = array['higienico', 'papel', 'rolo'], 'palavras: papel higiénico');
select pg_temp.ok(public._lista_barata_preco_cents(0.89, false) = 102, 'preço: 0,89 × 1,15 = 1,0235 → 1,02');
select pg_temp.ok(public._lista_barata_preco_cents(0.70, false) = 81, 'preço: 0,70 × 1,15 = 0,805 → 0,81 (empate sobe)');
select pg_temp.ok(public._lista_barata_preco_cents(0.50, false) = 57, 'preço: 0,50 × 1,15 = 0,575 mas em double 57,4999… → 0,57 (igual ao Dart; a conta exata daria 0,58)');
select pg_temp.ok(public._lista_barata_preco_cents(0.89, true) = 89, 'preço: loja parceira sem +15%');
select pg_temp.ok(round(public._lista_barata_km(40.546172, -7.265104, 40.540592, -7.266362)::numeric, 3) = 0.630, 'km: Continente–Auchan = 0,630');
select pg_temp.ok(round(public._lista_barata_km(40.540592, -7.266362, 40.5521191, -7.2466606)::numeric, 3) = 2.101, 'km: Auchan–Mercadona = 2,101 (> 2 km)');

-- 2. Permissões e interruptor ------------------------------------------------------------------
select pg_temp.ok(not has_function_privilege('anon', 'public.lista_mais_barata(jsonb, text)', 'execute'), 'anon não chama lista_mais_barata');
select pg_temp.ok(not has_function_privilege('anon', 'public.lista_barata_foto_reservar()', 'execute'), 'anon não chama lista_barata_foto_reservar');
select pg_temp.ok(not has_function_privilege('authenticated', 'public._lista_barata_preco_cents(numeric, boolean)', 'execute'), 'ajudantes fechados a authenticated');
select pg_temp.ok(has_function_privilege('authenticated', 'public.lista_mais_barata(jsonb, text)', 'execute'), 'authenticated chama lista_mais_barata');
select pg_temp.ok(not has_table_privilege('anon', 'public.lista_barata_comparacoes', 'select'), 'anon não lê lista_barata_comparacoes');
select pg_temp.ok(not has_table_privilege('authenticated', 'public.lista_barata_comparacoes', 'insert'), 'cliente não escreve em lista_barata_comparacoes');
select pg_temp.ok((select value from public.platform_settings where key = 'feature_lista_mais_barata') = 'false'::jsonb, 'interruptor nasce DESLIGADO');
select pg_temp.ok((select value from public.platform_settings where key = 'lista_barata_taxa_loja_extra_cents') = '150'::jsonb, 'taxa por loja a mais = 150 cêntimos');
select pg_temp.ok((select value -> 'edge-lista-barata' ->> 'modelo' from public.platform_settings where key = 'claude_robos') = 'claude-haiku-5-5', 'robô edge-lista-barata no porteiro com Haiku');
select pg_temp.ok((select value ? 'edge-amigo' from public.platform_settings where key = 'claude_robos'), 'os robôs que já lá estavam ficam');

set role authenticated;
select set_config('request.jwt.claim.sub', '', false);
insert into public.prova_res values ('sem_sessao', public.lista_mais_barata(:'lista'::jsonb));
select set_config('request.jwt.claim.sub', :cliente, false);
insert into public.prova_res values ('desligado', public.lista_mais_barata(:'lista'::jsonb));
insert into public.prova_res values ('foto_desligado', public.lista_barata_foto_reservar());
reset role;
select pg_temp.ok((select j ->> 'erro' from public.prova_res where cenario = 'sem_sessao') = 'sem_sessao', 'sem sessão → recusa');
select pg_temp.ok((select j ->> 'erro' from public.prova_res where cenario = 'desligado') = 'desligado', 'cliente com o interruptor desligado → recusa');
select pg_temp.ok((select j ->> 'motivo' from public.prova_res where cenario = 'foto_desligado') = 'desligado', 'foto com o interruptor desligado → recusa');
select pg_temp.ok((select count(*) from public.lista_barata_comparacoes) = 0, 'recusas não ficam registadas');

-- O cliente não consegue ligar o interruptor nem mudar a taxa.
set role authenticated;
select set_config('request.jwt.claim.sub', :cliente, false);
do $$ begin
  perform public.admin_lista_barata_definir(p_ligado => true);
  raise exception 'FALHOU: cliente ligou o interruptor';
exception when insufficient_privilege then null; end $$;
do $$ begin
  perform public.admin_lista_barata_resumo(30);
  raise exception 'FALHOU: cliente leu o resumo do painel';
exception when insufficient_privilege then null; end $$;
reset role;
select pg_temp.ok(true, 'cliente não chama as funções do painel (so_admin)');

-- O admin liga (e fica no admin_audit_log); valores fora do intervalo são recusados.
set role authenticated;
select set_config('request.jwt.claim.sub', :admin, false);
do $$ begin
  perform public.admin_lista_barata_definir(p_taxa_cents => 501);
  raise exception 'FALHOU: taxa 5,01 aceite';
exception when invalid_parameter_value then null; end $$;
do $$ begin
  perform public.admin_lista_barata_definir(p_lojas => array['loja-que-nao-existe']);
  raise exception 'FALHOU: loja inexistente aceite';
exception when invalid_parameter_value then null; end $$;
select public.admin_lista_barata_definir(p_ligado => true);
reset role;
select pg_temp.ok((select value from public.platform_settings where key = 'feature_lista_mais_barata') = 'true'::jsonb, 'admin liga o interruptor');
select pg_temp.ok((select count(*) from public.admin_audit_log where action = 'lista_barata_definir'
                    and details = '{"ligado": true}'::jsonb and admin_email = 'admin@teste.local') = 1, 'mudança fica no admin_audit_log');

-- 3. Cenário A: as 4 lojas, 2 km, 1,50 € (a lista de 15) ------------------------------------------
set role authenticated;
select set_config('request.jwt.claim.sub', :cliente, false);
insert into public.prova_res values ('A', public.lista_mais_barata(:'lista'::jsonb));
reset role;

select pg_temp.ok((j ->> 'ok')::boolean, 'A: ok') from public.prova_res where cenario = 'A';
select pg_temp.ok((j ->> 'n_itens')::int = 15, 'A: 15 produtos na lista') from public.prova_res where cenario = 'A';
select pg_temp.ok(j -> 'nao_encontrados' = '[]'::jsonb, 'A: todos os produtos encontrados') from public.prova_res where cenario = 'A';
select pg_temp.ok(jsonb_array_length(j -> 'lojas') = 4 and not (j::text like '%lidl%'), 'A: 4 lojas comparadas, o Lidl desligado fica de fora') from public.prova_res where cenario = 'A';

-- Cada linha, em cada loja, é o produto e o preço que as contas à mão dizem (59 linhas).
with saiu as (
  select (l ->> 'id') as loja, (it ->> 'i')::int as i, it -> 'produto' ->> 'id' as id,
         (it ->> 'preco_cents')::int as preco, (it ->> 'linha_cents')::int as linha
    from public.prova_res r, jsonb_array_elements(r.j -> 'lojas') l, jsonb_array_elements(l -> 'itens') it
   where r.cenario = 'A')
select pg_temp.ok(
  (select count(*) from saiu) = (select count(*) from public.esperado_linhas)
  and not exists (select i, loja, id, preco_cents, linha_cents from public.esperado_linhas
                  except select i, loja, id, preco, linha from saiu),
  'A: as ' || (select count(*) from public.esperado_linhas) || ' linhas (produto, preço da app, linha) batem com as contas à mão');

select pg_temp.ok(not (j::text like '%c-leite-200%') and not (j::text like '%c-leite-opc%')
                  and not (j::text like '%a-espar-1kg%') and not (j::text like '%a-azeite-esg%')
                  and not (j::text like '%m-pao%') and not (j::text like '%p-atum-pack%') and not (j::text like '%m-deter%'),
                  'A: nenhuma isca (tamanho errado, com opções, indisponível, embalagem de 1 loja só)')
  from public.prova_res where cenario = 'A';

with l as (select x from public.prova_res r, jsonb_array_elements(r.j -> 'lojas') x where r.cenario = 'A')
select pg_temp.ok(
  (select (x ->> 'total_cents')::int from l where x ->> 'id' = 'continente-guarda') = 5535
  and (select (x ->> 'total_cents')::int from l where x ->> 'id' = 'pingodoce-guarda') = 5525
  and (select (x ->> 'total_cents')::int from l where x ->> 'id' = 'auchan-guarda') = 5324
  and (select (x ->> 'total_cents')::int from l where x ->> 'id' = 'mercadona-guarda') = 2273
  and (select (x ->> 'cobertura')::int from l where x ->> 'id' = 'mercadona-guarda') = 9,
  'A: totais por loja 55,35 / 55,25 / 53,24 / 22,73 (Mercadona só tem 9)');

select pg_temp.ok(
  r.j ->> 'recomendacao' = e.recomendacao and (r.j ->> 'total_cents')::int = e.total
  and (r.j ->> 'cobertura')::int = e.cobertura and (r.j ->> 'poupanca_cents')::int = e.poupanca
  and (r.j ->> 'poupanca_vs_uma_loja_cents')::int is not distinct from e.vs_uma
  and r.j -> 'uma_loja' ->> 'loja' = e.uma_loja and (r.j -> 'uma_loja' ->> 'total_cents')::int = e.uma_total
  and r.j -> 'mais_cara' ->> 'loja' = e.mais_cara and (r.j -> 'mais_cara' ->> 'total_cents')::int = e.mais_cara_total
  and r.j -> 'duas_lojas' -> 'lojas' = jsonb_build_array(e.par_a, e.par_b)
  and (r.j -> 'duas_lojas' ->> 'subtotal_cents')::int = e.par_sub
  and (r.j -> 'duas_lojas' ->> 'taxa_extra_cents')::int = 150
  and (r.j -> 'duas_lojas' ->> 'total_cents')::int = e.par_sub + 150
  and r.j -> 'duas_lojas' -> 'partes' -> 0 -> 'itens' = to_jsonb(e.partes_a)
  and r.j -> 'duas_lojas' -> 'partes' -> 1 -> 'itens' = to_jsonb(e.partes_b),
  'A: dividir Pingo Doce + Auchan = 50,18 + 1,50 = 51,68 €; poupa 3,67 € face ao Continente e 1,56 € face a só Auchan')
  from public.prova_res r join public.esperado_cenarios e on e.cenario = r.cenario where r.cenario = 'A';
select pg_temp.ok((j -> 'duas_lojas' ->> 'km')::numeric = 1.99, 'A: Pingo Doce–Auchan a 1,99 km (dentro dos 2 km)') from public.prova_res where cenario = 'A';

select pg_temp.ok(c.user_id = :cliente::uuid and c.recomendacao = 'duas_lojas' and c.total_cents = 5168
                  and c.taxa_extra_cents = 150 and c.mais_cara_cents = 5535 and c.poupanca_cents = 367
                  and c.lojas = array['pingodoce-guarda', 'auchan-guarda'] and c.n_itens = 15 and c.n_encontrados = 15
                  and c.origem = 'escrito' and c.id = (r.j ->> 'id')::uuid,
                  'A: comparação registada em lista_barata_comparacoes com os mesmos números')
  from public.lista_barata_comparacoes c, public.prova_res r where r.cenario = 'A';
select pg_temp.ok((r.j ->> 'poupanca_uma_loja_cents')::int = 211
                  and r.j -> 'mais_cara_uma_loja' ->> 'loja' = 'continente-guarda'
                  and (r.j -> 'mais_cara_uma_loja' ->> 'total_cents')::int = 5535
                  and c.poupanca_uma_loja_cents = 211,
                  'A: a opção que se encomenda hoje (só Auchan 53,24 €) poupa 2,11 € face ao Continente, e fica registada')
  from public.lista_barata_comparacoes c, public.prova_res r where r.cenario = 'A' and c.id = (r.j ->> 'id')::uuid;

-- 4. Cenários B, C e D (o admin muda os valores no painel) ----------------------------------------
set role authenticated;
select set_config('request.jwt.claim.sub', :admin, false);
select public.admin_lista_barata_definir(p_lojas => array['continente-guarda', 'auchan-guarda', 'mercadona-guarda']);
select set_config('request.jwt.claim.sub', :cliente, false);
insert into public.prova_res values ('B', public.lista_mais_barata(:'lista'::jsonb));
select set_config('request.jwt.claim.sub', :admin, false);
select public.admin_lista_barata_definir(p_max_km => 2.2);
select set_config('request.jwt.claim.sub', :cliente, false);
insert into public.prova_res values ('C', public.lista_mais_barata(:'lista'::jsonb));
select set_config('request.jwt.claim.sub', :admin, false);
select public.admin_lista_barata_definir(p_lojas => array['continente-guarda', 'pingodoce-guarda', 'auchan-guarda', 'mercadona-guarda'],
                                         p_max_km => 2, p_taxa_cents => 400);
select set_config('request.jwt.claim.sub', :cliente, false);
insert into public.prova_res values ('D', public.lista_mais_barata(:'lista'::jsonb));
select set_config('request.jwt.claim.sub', :admin, false);
select public.admin_lista_barata_definir(p_taxa_cents => 150);
reset role;

select pg_temp.ok(
  r.j ->> 'recomendacao' = e.recomendacao and (r.j ->> 'total_cents')::int = e.total
  and (r.j ->> 'poupanca_cents')::int = e.poupanca
  and (r.j ->> 'poupanca_vs_uma_loja_cents')::int is not distinct from e.vs_uma
  and r.j -> 'uma_loja' ->> 'loja' = e.uma_loja and r.j -> 'mais_cara' ->> 'loja' = e.mais_cara
  and r.j -> 'duas_lojas' -> 'lojas' = jsonb_build_array(e.par_a, e.par_b)
  and (r.j -> 'duas_lojas' ->> 'subtotal_cents')::int = e.par_sub
  and (r.j -> 'duas_lojas' ->> 'total_cents')::int = e.par_sub + (r.j ->> 'taxa_loja_extra_cents')::int
  and r.j -> 'duas_lojas' -> 'partes' -> 0 -> 'itens' = to_jsonb(e.partes_a)
  and r.j -> 'duas_lojas' -> 'partes' -> 1 -> 'itens' = to_jsonb(e.partes_b),
  r.cenario || ': ' || case r.cenario
    when 'B' then 'sem Pingo Doce, Auchan+Mercadona (2,10 km) fica de fora; melhor par Continente+Auchan 52,36+1,50 = 53,86 > 53,24 → só Auchan, poupa 2,11 €'
    when 'C' then 'com 2,2 km entra Auchan+Mercadona 50,47+1,50 = 51,97 € → dividir, poupa 3,38 € (1,27 € face a só Auchan)'
    else 'taxa de 4,00 €: 50,18+4,00 = 54,18 > 53,24 → só Auchan, poupa 2,11 €' end)
  from public.prova_res r join public.esperado_cenarios e on e.cenario = r.cenario where r.cenario in ('B', 'C', 'D')
 order by r.cenario;
select pg_temp.ok((r.j ->> 'poupanca_uma_loja_cents')::int = 211
                  and (r.cenario = 'C' or (r.j ->> 'poupanca_uma_loja_cents')::int = (r.j ->> 'poupanca_cents')::int),
                  r.cenario || ': só Auchan poupa 2,11 € face ao Continente (em B e D é a própria recomendação)')
  from public.prova_res r where r.cenario in ('B', 'C', 'D') order by r.cenario;
select pg_temp.ok((j ->> 'taxa_loja_extra_cents')::int = 400 and (j -> 'duas_lojas' ->> 'taxa_extra_cents')::int = 400, 'D: a taxa do painel chega à conta')
  from public.prova_res where cenario = 'D';
select pg_temp.ok((select count(*) from public.lista_barata_comparacoes where recomendacao = 'uma_loja' and taxa_extra_cents = 0) = 2,
                  'B e D: "uma loja" fica registada sem taxa');

-- 5. Casos de borda ----------------------------------------------------------------------------------
set role authenticated;
select set_config('request.jwt.claim.sub', :cliente2, false);
insert into public.prova_res values ('nada', public.lista_mais_barata('[{"nome":"caviar beluga","unidades":1},{"nome":"atum","unidades":2}]'::jsonb, 'foto'));
insert into public.prova_res values ('vazia', public.lista_mais_barata('[]'::jsonb));
insert into public.prova_res values ('so_espacos', public.lista_mais_barata('[{"nome":"   "}]'::jsonb));
insert into public.prova_res values ('grande', public.lista_mais_barata((select jsonb_agg(jsonb_build_object('nome', 'atum')) from generate_series(1, 41))));
insert into public.prova_res values ('texto', public.lista_mais_barata('["atum", "água 1,5l"]'::jsonb));
insert into public.prova_res values ('unidades', public.lista_mais_barata('[{"nome":"atum","unidades":99}]'::jsonb));
reset role;
select pg_temp.ok(j -> 'nao_encontrados' = '["caviar beluga"]'::jsonb and j ->> 'recomendacao' = 'uma_loja'
                  and j -> 'uma_loja' ->> 'loja' = 'mercadona-guarda' and (j ->> 'total_cents')::int = 228
                  and (j -> 'mais_cara' ->> 'total_cents')::int = 288 and (j ->> 'poupanca_cents')::int = 60,
                  'produto que ninguém tem vai para "não encontrados"; 2 atuns: Mercadona 2,28 € vs Pingo Doce 2,88 €')
  from public.prova_res where cenario = 'nada';
select pg_temp.ok((select origem from public.lista_barata_comparacoes where user_id = :cliente2::uuid order by criado_em limit 1) = 'foto', 'origem "foto" fica registada');
select pg_temp.ok((select j ->> 'erro' from public.prova_res where cenario = 'vazia') = 'lista_vazia', 'lista vazia → recusa');
select pg_temp.ok((select j ->> 'erro' from public.prova_res where cenario = 'so_espacos') = 'lista_vazia', 'lista só com espaços → recusa');
select pg_temp.ok((select j ->> 'erro' from public.prova_res where cenario = 'grande') = 'lista_grande', '41 produtos (> 40) → recusa');
select pg_temp.ok((select (j ->> 'ok')::boolean and (j ->> 'n_itens')::int = 2 from public.prova_res where cenario = 'texto'), 'lista em texto simples ["atum", …] também serve');
select pg_temp.ok((select (j -> 'itens' -> 0 ->> 'unidades')::int = 20 from public.prova_res where cenario = 'unidades'), 'unidades acima de 20 ficam em 20');

-- Limite por dia: com 3 por dia, a 4.ª comparação do dia é recusada (o cliente2 já fez 3 válidas).
set role authenticated;
select set_config('request.jwt.claim.sub', :admin, false);
select public.admin_lista_barata_definir(p_comparacoes_por_dia => 3);
select set_config('request.jwt.claim.sub', :cliente2, false);
insert into public.prova_res values ('limite', public.lista_mais_barata('["atum"]'::jsonb));
select set_config('request.jwt.claim.sub', :admin, false);
insert into public.prova_res values ('limite_admin', public.lista_mais_barata('["atum"]'::jsonb));
select public.admin_lista_barata_definir(p_comparacoes_por_dia => 30);
reset role;
select pg_temp.ok((select j ->> 'erro' from public.prova_res where cenario = 'limite') = 'limite_do_dia', 'limite de comparações por dia → recusa');
select pg_temp.ok((select (j ->> 'ok')::boolean from public.prova_res where cenario = 'limite_admin'), 'o admin testa sem limite');

-- 6. Ração das fotos (2 por dia) -------------------------------------------------------------------
set role authenticated;
select set_config('request.jwt.claim.sub', :admin, false);
select public.admin_lista_barata_definir(p_fotos_por_dia => 2);
select set_config('request.jwt.claim.sub', :cliente, false);
insert into public.prova_res values ('foto1', public.lista_barata_foto_reservar());
insert into public.prova_res values ('foto2', public.lista_barata_foto_reservar());
insert into public.prova_res values ('foto3', public.lista_barata_foto_reservar());
reset role;
select pg_temp.ok((select (j ->> 'pode')::boolean and (j ->> 'usadas')::int = 1 from public.prova_res where cenario = 'foto1')
              and (select (j ->> 'pode')::boolean and (j ->> 'usadas')::int = 2 from public.prova_res where cenario = 'foto2')
              and (select not (j ->> 'pode')::boolean and j ->> 'motivo' = 'racao_esgotada' from public.prova_res where cenario = 'foto3')
              and (select count(*) from public.lista_barata_fotos where user_id = :cliente::uuid) = 2,
              'fotos: 1.ª e 2.ª passam, 3.ª recusada (ração de 2), só 2 linhas gravadas');

-- 7. RLS: cada cliente só vê as suas comparações; o admin vê todas ------------------------------
set role authenticated;
select set_config('request.jwt.claim.sub', :cliente, false);
insert into public.prova_res values ('rls_cliente', to_jsonb((select count(*) from public.lista_barata_comparacoes)));
insert into public.prova_res values ('rls_cliente_outro', to_jsonb((select count(*) from public.lista_barata_comparacoes where user_id = :cliente2::uuid)));
insert into public.prova_res values ('rls_fotos_cliente', to_jsonb((select count(*) from public.lista_barata_fotos)));
select set_config('request.jwt.claim.sub', :admin, false);
insert into public.prova_res values ('rls_admin', to_jsonb((select count(*) from public.lista_barata_comparacoes)));
insert into public.prova_res values ('resumo', public.admin_lista_barata_resumo(30));
insert into public.prova_res values ('lista_admin', public.admin_lista_barata_lista(30, 500));
reset role;
select pg_temp.ok((select j::int from public.prova_res where cenario = 'rls_cliente') = 4
              and (select j::int from public.prova_res where cenario = 'rls_cliente_outro') = 0
              and (select j::int from public.prova_res where cenario = 'rls_fotos_cliente') = 0
              and (select j::int from public.prova_res where cenario = 'rls_admin') = (select count(*) from public.lista_barata_comparacoes),
              'RLS: o cliente vê as suas 4, nenhuma do outro, nenhuma foto; o admin vê todas');
select pg_temp.ok((j ->> 'comparacoes')::int = (select count(*) from public.lista_barata_comparacoes)
                  and (j ->> 'clientes')::int = 3 and (j ->> 'duas_lojas')::int = 2 and (j ->> 'por_foto')::int = 1
                  and (j ->> 'ligado')::boolean and (j -> 'definicoes' ->> 'taxa_loja_extra_cents')::int = 150
                  and (j ->> 'fotos_hoje')::int = 2,
                  'painel: resumo conta comparações, clientes, divisões, fotos e mostra a taxa')
  from public.prova_res where cenario = 'resumo';
select pg_temp.ok((j ->> 'poupanca_uma_loja_total_cents')::int
                    = (select sum(poupanca_uma_loja_cents) from public.lista_barata_comparacoes)
                  and (j ->> 'poupanca_uma_loja_total_cents')::int < (j ->> 'poupanca_total_cents')::int,
                  'painel: poupança de uma loja (a real) somada à parte e menor do que a teórica')
  from public.prova_res where cenario = 'resumo';
select pg_temp.ok(jsonb_array_length(j) = (select count(*) from public.lista_barata_comparacoes)
                  and not (j::text like '%11111111-1111-1111-1111-111111111111%'),
                  'painel: a lista para exportar não traz o id inteiro do cliente')
  from public.prova_res where cenario = 'lista_admin';

select 'FIM: ' || count(*) || ' comparações registadas na prova' from public.lista_barata_comparacoes;

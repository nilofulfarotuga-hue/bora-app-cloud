-- B38 · afirmações da prova LOCAL (corre como postgres na base prova_b38, depois das 3 partes).
-- Cada bloco rebenta com "FALHOU ..." se a afirmação não se cumprir; senão escreve "OK ...".
-- As contas esperadas estão feitas à mão em DINHEIRO.md (com a imitação da cotação de 00_base_local.sql).
\set ON_ERROR_STOP 1
set client_min_messages = notice;

create function pg_temp.ok(p_cond boolean, p_texto text) returns void language plpgsql as $$
begin
  if p_cond is distinct from true then raise exception 'FALHOU: %', p_texto; end if;
  raise notice 'OK  %', p_texto;
end $$;

-- ── 1. Desligado: nada funciona ────────────────────────────────────────────
select pg_temp.ok((select value::text from platform_settings where key = 'feature_pedido_telefone') = 'false',
  'feature_pedido_telefone nasce false');
select pg_temp.ok((select value::text from platform_settings where key = 'pedido_telefone_criar_conta') = 'false'
                  and (select value::text from platform_settings where key = 'pedido_telefone_sms_ativo') = 'false',
  'criar conta e SMS nascem desligados');
select pg_temp.ok(public.pedido_telefone_montar('{"telefone":"912345678"}')->>'erro' = 'desligado',
  'desligado: montar recusa');
select pg_temp.ok(public.pedido_telefone_produtos('loja-parceira', 'sopa')->>'erro' = 'desligado',
  'desligado: procurar pratos recusa');
select pg_temp.ok(public.pedido_telefone_reservar_pagamento(repeat('a', 64))->>'erro' = 'desligado',
  'desligado: pagar recusa');

-- ── 2. Permissões ───────────────────────────────────────────────────────────
select pg_temp.ok(not has_table_privilege('anon', 'public.pedidos_telefone', 'select')
                  and not has_table_privilege('anon', 'public.pedido_telefone_mensagens', 'select')
                  and not has_table_privilege('authenticated', 'public.pedidos_telefone', 'insert')
                  and not has_table_privilege('authenticated', 'public.pedidos_telefone', 'update'),
  'anon não lê as tabelas; ninguém de fora escreve');
select pg_temp.ok(bool_and(not has_function_privilege('anon', f, 'execute') and not has_function_privilege('authenticated', f, 'execute')
                           and has_function_privilege('service_role', f, 'execute')),
  'funções do servidor: só service_role (montar, cotar, confirmar, reservar, ligar, largar, falhou, sincronizar, mensagens)')
  from unnest(array['public.pedido_telefone_produtos(text,text)', 'public.pedido_telefone_montar(jsonb)',
                    'public.pedido_telefone_cotar(uuid)',
                    'public.pedido_telefone_confirmar(uuid,boolean,text,text,text,text,boolean)',
                    'public.pedido_telefone_reservar_pagamento(text)',
                    'public.pedido_telefone_ligar_pagamento(uuid,uuid,text,text,integer)',
                    'public.pedido_telefone_largar_reserva(uuid)', 'public.pedido_telefone_pagamento_falhou(uuid,text)',
                    'public.pedido_telefone_sincronizar()', 'public.pedido_telefone_mensagens_por_enviar(integer)',
                    'public.pedido_telefone_mensagem_resultado(bigint,boolean,text)']) f;
select pg_temp.ok(bool_and(not has_function_privilege('anon', f, 'execute') and not has_function_privilege('authenticated', f, 'execute')),
  'ajudantes internos (_b38_*) fechados a anon e authenticated')
  from unnest(array['public._b38_entrada(uuid)', 'public._b38_cotar(uuid)', 'public._b38_cotacao_oficial(uuid,jsonb)',
                    'public._b38_cfg_num(text,numeric)', 'public.pedido_telefone_cron()']) f;
select pg_temp.ok(has_function_privilege('anon', 'public.pedido_telefone_ver(text)', 'execute'),
  'a página do link (anon) só pode chamar pedido_telefone_ver');

-- ── 3. Ligar (só nesta base) e montar ──────────────────────────────────────
update platform_settings set value = 'true'::jsonb where key = 'feature_pedido_telefone';

create temp table m (k text primary key, v jsonb);
grant all on m to public;
insert into m values ('base', jsonb_build_object('telefone', '912 345 678', 'user_id', '11000000-0000-0000-0000-000000000001',
  'nome', 'Maria Silva', 'loja_id', 'loja-parceira', 'morada', 'Rua do Comércio 10, Guarda', 'lat', 40.5400, 'lng', -7.2650,
  'chamada_id', 'chamada-1', 'notas', 'tocar à campainha 2',
  'itens', '[{"product_id":"sopa","quantidade":2},{"product_id":"bacalhau","quantidade":1}]'::jsonb));

select pg_temp.ok(public.pedido_telefone_montar((select v from m where k='base') || '{"telefone":"21 123 4567"}')->>'erro' = 'telefone_invalido',
  'telefone fixo/estranho recusado');
select pg_temp.ok(public.pedido_telefone_montar((select v from m where k='base') || '{"user_id":"99999999-0000-0000-0000-000000000000"}')->>'erro' = 'sem_conta',
  'sem conta Bora: recusa (a Edge cria a conta só com o sim de quem liga e o interruptor ligado)');
select pg_temp.ok(public.pedido_telefone_montar((select v from m where k='base') || '{"loja_id":"farmacia","itens":[{"product_id":"ben-u-ron","quantidade":1}]}')->>'erro' = 'loja_nao_disponivel',
  'farmácia não se pede por telefone (só restaurantes)');
select pg_temp.ok(public.pedido_telefone_montar((select v from m where k='base') || '{"loja_id":"loja-em-breve"}')->>'erro' = 'loja_nao_disponivel',
  'loja "em breve" recusada');
select pg_temp.ok(public.pedido_telefone_montar((select v from m where k='base') || '{"itens":[{"product_id":"pizza","quantidade":1}]}')->>'erro' = 'prato_com_opcoes',
  'regra do "+": prato com grupo de opções NÃO entra sem as escolhas');
select pg_temp.ok(public.pedido_telefone_montar((select v from m where k='base') || '{"itens":[{"product_id":"esgotado","quantidade":1}]}')->>'erro' = 'prato_nao_disponivel',
  'prato esgotado recusado');
select pg_temp.ok(public.pedido_telefone_montar((select v from m where k='base') || '{"itens":[{"product_id":"frango","quantidade":1}]}')->>'erro' = 'prato_nao_disponivel',
  'prato de OUTRA loja recusado');
select pg_temp.ok(public.pedido_telefone_montar((select v from m where k='base') || '{"itens":[{"product_id":"sopa","quantidade":0}]}')->>'erro' = 'quantidade_invalida'
                  and public.pedido_telefone_montar((select v from m where k='base') || '{"itens":[{"product_id":"sopa","quantidade":21}]}')->>'erro' = 'quantidade_invalida',
  'quantidade 0 ou 21 recusada');
select pg_temp.ok(public.pedido_telefone_montar((select v from m where k='base') - 'lat')->>'erro' = 'morada_sem_coordenadas',
  'morada sem coordenadas recusada');
select pg_temp.ok(public.pedido_telefone_montar((select v from m where k='base') || '{"lat":41.15,"lng":-8.61}')->>'erro' = 'morada_longe',
  'morada a mais de 30 km recusada (Porto)');

insert into m select 'p1', public.pedido_telefone_montar((select v from m where k='base'));
select pg_temp.ok((select v->>'ok' from m where k='p1') = 'true', 'montar: pedido da Maria (2 sopas + 1 bacalhau) ok');
select pg_temp.ok((select telefone_quem_liga from pedidos_telefone where id = (select (v->>'id')::uuid from m where k='p1')) = '+351912345678',
  'telefone gravado como +351912345678');
-- distância: sem distância da estrada → linha reta × 1,3
select pg_temp.ok((select distancia_km from pedidos_telefone where id = (select (v->>'id')::uuid from m where k='p1'))
                  = round(public._b38_km(40.5373, -7.2680, 40.5400, -7.2650) * 1.3, 2),
  'distância = linha reta × 1,3 quando a Edge não manda a da estrada');
select pg_temp.ok((public.pedido_telefone_montar((select v from m where k='base') || '{"distancia_km": 0.1}')->>'distancia_km')::numeric
                  = round(public._b38_km(40.5373, -7.2680, 40.5400, -7.2650) * 1.3, 2),
  'distância da estrada MENOR que a linha reta não é aceite (o create_order recusava)');
select pg_temp.ok((public.pedido_telefone_montar((select v from m where k='base') || '{"distancia_km": 0.55}')->>'distancia_km')::numeric = 0.55,
  'distância da estrada plausível (≥ linha reta e ≤ 3×) é usada');

-- ── 4. Cotar pela função oficial, em nome de quem liga ─────────────────────
select set_config('request.jwt.claim.sub', '40000000-0000-0000-0000-000000000004', false);
insert into m select 'c1', public.pedido_telefone_cotar((select (v->>'id')::uuid from m where k='p1'));
select pg_temp.ok(current_setting('request.jwt.claim.sub', true) = '40000000-0000-0000-0000-000000000004',
  'depois de cotar, a identidade de quem chamou volta a ser a de antes');
select set_config('request.jwt.claim.sub', '', false);
select pg_temp.ok((select uid from prova_quem_cotou order by id desc limit 1) = '11000000-0000-0000-0000-000000000001',
  'a cotação foi feita EM NOME da conta de quem liga (Maria)');
select pg_temp.ok((select (v->>'cobrar_cents')::integer from m where k='c1') = 1769
                  and (select (v->>'total_cents')::integer from m where k='c1') = 1769
                  and (select v->>'total_texto' from m where k='c1') = '17,69 €',
  'conta à mão: (2×2,00 + 9,50) × 1,05 = 14,18 + serviço 0,71 + entrega 2,50 + saco 0,30 = 17,69 €');
select pg_temp.ok((select (v->>'produtos_cents')::integer from m where k='c1') = 1418
                  and (select (v->>'taxa_servico_cents')::integer from m where k='c1') = 71
                  and (select (v->>'entrega_cents')::integer from m where k='c1') = 250,
  'as parcelas lidas a quem liga são as da cotação oficial (14,18 / 0,71 / 2,50)');
select pg_temp.ok((select (entrada->>'wallet_applied_cents')::integer = 0 and (entrada->>'include_debt')::boolean = false
                          and not (entrada ? 'token_discount_cents') and not (entrada ? 'checkin_vale_id')
                          and entrada->>'service_type' = 'restaurant' and entrada->>'order_type' = 'partnerRestaurant'
                          and (entrada->>'bag_count')::integer = 1 and entrada->>'payment_method' = 'card'
                     from prova_quem_cotou order by id desc limit 1),
  'a entrada não leva carteira, tokens, dívida nem vale; restaurante parceiro, 1 saco, cartão');

insert into m select 'pb', public.pedido_telefone_montar((select v from m where k='base') ||
  '{"loja_id":"loja-balcao","itens":[{"product_id":"frango","quantidade":2}]}');
select pg_temp.ok((public.pedido_telefone_cotar((select (v->>'id')::uuid from m where k='pb'))->>'cobrar_cents')::integer = 1890,
  'conta à mão (não-parceiro): 2×7,00 × 1,15 = 16,10 + entrega 2,50 + saco 0,30 = 18,90 €');
insert into m select 'pl', public.pedido_telefone_montar((select v from m where k='base') || '{"lat":40.6000,"lng":-7.3000}');
select pg_temp.ok((public.pedido_telefone_cotar((select (v->>'id')::uuid from m where k='pl'))->>'cobrar_cents')::integer = 2055
                  and (select distancia_km from pedidos_telefone where id = (select (v->>'id')::uuid from m where k='pl')) = 9.72,
  'conta à mão (longe, 9,72 km = linha reta × 1,3): entrega 2,50 + 0,50 × 5,72 = 5,36 (km proporcional) → 14,18 + 0,71 + 5,36 + 0,30 = 20,55 €');
insert into platform_settings (key, value) values ('non_partner_payment_buffer_multiplier', '1.10'::jsonb)
  on conflict (key) do update set value = excluded.value;
select pg_temp.ok((select v->>'erro' = 'margem_de_pagamento' and (v->>'total_cents')::integer = 1890 and (v->>'cobrar_cents')::integer = 2079
                     from (select public.pedido_telefone_cotar((select (v->>'id')::uuid from m where k='pb')) v) x),
  'margem de pagamento acima de 1 (18,90 € × 1,10 = 20,79 €): recusado antes do link, o familiar nunca paga mais do que ouviu');
update platform_settings set value = '1'::jsonb where key = 'non_partner_payment_buffer_multiplier';
select pg_temp.ok((public.pedido_telefone_cotar((select (v->>'id')::uuid from m where k='pb'))->>'cobrar_cents')::integer = 1890,
  'margem de volta a 1: o não-parceiro volta a cotar 18,90 €');
insert into m select 'pmax', public.pedido_telefone_montar((select v from m where k='base') || '{"itens":[{"product_id":"bacalhau","quantidade":8}]}');
select pg_temp.ok(public.pedido_telefone_cotar((select (v->>'id')::uuid from m where k='pmax'))->>'erro' = 'acima_do_maximo',
  'acima do máximo (8 bacalhaus = 86,59 € > 80 €) recusado antes de haver link');
insert into m select 'pz', public.pedido_telefone_montar((select v from m where k='base') ||
  '{"telefone":"913000000","user_id":"11000000-0000-0000-0000-000000000002"}');
select pg_temp.ok(public.pedido_telefone_cotar((select (v->>'id')::uuid from m where k='pz'))->>'erro' = 'conta_bloqueada',
  'conta com a carteira abaixo de -40 € recusada ANTES do link (o create_order recusava depois de pago)');

-- ── 5. Confirmar em voz → link ─────────────────────────────────────────────
select pg_temp.ok(public.pedido_telefone_confirmar((select (v->>'id')::uuid from m where k='p1'), false, 'x', 'quem_liga')->>'erro' = 'sem_confirmacao',
  'sem o "sim" de quem liga não há link');
select pg_temp.ok(public.pedido_telefone_confirmar((select (v->>'id')::uuid from m where k='p1'), true, 'x', 'familiar', 'Rui', '12345')->>'erro' = 'telefone_familiar_invalido',
  'telemóvel do familiar inválido recusado');
select pg_temp.ok(public.pedido_telefone_confirmar((select (v->>'id')::uuid from m where k='p1'), true, 'x', 'familiar', '', '936000111')->>'erro' = 'falta_nome_familiar',
  'familiar sem nome recusado');
select pg_temp.ok(public.pedido_telefone_confirmar((select (v->>'id')::uuid from m where k='pmax'), true, 'x', 'quem_liga')->>'erro' = 'falta_cotar',
  'pedido sem cotação válida não confirma');
update pedidos_telefone set cotado_em = now() - interval '31 minutes' where id = (select (v->>'id')::uuid from m where k='pb');
select pg_temp.ok(public.pedido_telefone_confirmar((select (v->>'id')::uuid from m where k='pb'), true, 'x', 'quem_liga')->>'erro' = 'cotacao_velha',
  'cotação com mais de 30 min tem de ser refeita antes do link');

insert into m select 'l1', public.pedido_telefone_confirmar((select (v->>'id')::uuid from m where k='p1'), true,
  'Tasca da Sé: 2 sopas e 1 bacalhau, Rua do Comércio 10, 17,69 €, paga o Rui', 'familiar', 'Rui Silva', '+351 936 000 111');
select pg_temp.ok((select v->>'ok' from m where k='l1') = 'true' and (select v->>'url' from m where k='l1') ~ '^https://app\.boraguarda\.com/pagar\.html\?c=[0-9a-f]{64}$',
  'confirmado: link https://app.boraguarda.com/pagar.html?c=<64 letras>');
select pg_temp.ok((select estado = 'por_pagar' and pagador = 'familiar' and pagador_telefone = '+351936000111'
                          and avisar_telefone = '+351936000111' and link_expira_em between now() + interval '119 minutes' and now() + interval '121 minutes'
                     from pedidos_telefone where id = (select (v->>'id')::uuid from m where k='p1')),
  'por pagar; o familiar paga e recebe o aviso de entrega; link vale 120 min');
select pg_temp.ok((select estado = 'sem_canal' and telefone = '+351936000111' and texto like 'Bora: Olá Rui, Maria pediu-lhe que pague%17,69 €%https://app.boraguarda.com/pagar.html?c=%'
                     from pedido_telefone_mensagens where pedido_id = (select (v->>'id')::uuid from m where k='p1') and tipo = 'link'),
  'mensagem do link para o Rui (SMS desligado → fica "sem canal" no painel para mandar à mão)');
select pg_temp.ok(public.pedido_telefone_cotar((select (v->>'id')::uuid from m where k='p1'))->>'erro' = 'ja_confirmado'
                  and public.pedido_telefone_montar((select v from m where k='base') || jsonb_build_object('id', (select v->>'id' from m where k='p1')))->>'erro' = 'ja_confirmado',
  'depois do link já não se muda o pedido nem o preço');

-- ── 6. A página do link (anon) ─────────────────────────────────────────────
insert into m values ('cod1', to_jsonb((select codigo from pedidos_telefone where id = (select (v->>'id')::uuid from m where k='p1'))));
set role anon;
select pg_temp.ok((select (r->>'ok')::boolean and r->>'estado' = 'por_pagar' and r->>'total_texto' = '17,69 €' and r->>'para' = 'Maria'
                          and r->>'loja' = 'Tasca da Sé' and (r->>'pode_pagar')::boolean
                          and not (r ? 'morada') and not (r ? 'telefone_quem_liga') and not (r ? 'user_id') and not (r ? 'pagador_telefone')
                          and r::text not like '%912345678%' and r::text not like '%Comércio%'
                     from (select public.pedido_telefone_ver((select v #>> '{}' from m where k='cod1')) r) s),
  'página do link: loja, pratos, 17,69 €, "Maria"; nunca a morada, telefones nem a conta');
select pg_temp.ok(public.pedido_telefone_ver(repeat('0', 64))->>'motivo' = 'invalido' and public.pedido_telefone_ver('abc')->>'motivo' = 'invalido',
  'código errado: "link não é válido"');
reset role;

-- ── 7. RLS: só o admin lê ──────────────────────────────────────────────────
set role authenticated;
select set_config('request.jwt.claim.sub', '50000000-0000-0000-0000-000000000005', false);
select pg_temp.ok((select count(*) from public.pedidos_telefone) = 0 and (select count(*) from public.pedido_telefone_mensagens) = 0,
  'cliente com sessão não vê pedidos por telefone (nem os de outros)');
select set_config('request.jwt.claim.sub', '40000000-0000-0000-0000-000000000004', false);
select pg_temp.ok((select count(*) from public.pedidos_telefone) > 0, 'o admin vê');
select set_config('request.jwt.claim.sub', '', false);
reset role;

-- ── 8. Pagar: reservar, um só PaymentIntent, preço que mudou ───────────────
insert into m select 'r1', public.pedido_telefone_reservar_pagamento((select v #>> '{}' from m where k='cod1'));
select pg_temp.ok((select (v->>'ok')::boolean and not (v->>'reusar')::boolean and (v->>'cobrar_cents')::integer = 1769
                          and v->'entrada'->>'user_id' = '11000000-0000-0000-0000-000000000001'
                          and v->'entrada'->>'pedido_telefone_id' = (select v->>'id' from m where k='p1') from m where k='r1'),
  'reservar: volta a cotar (17,69 € igual), devolve a entrada do create_order com a conta da Maria');
select pg_temp.ok((select (v->>'link_expira_em')::timestamptz = p.link_expira_em from m, pedidos_telefone p
                    where k='r1' and p.id = (select (v->>'id')::uuid from m where k='p1')),
  'reservar devolve o prazo do link (a Edge põe o rascunho a valer até lá + 30 min, não os 30 min padrão)');
select pg_temp.ok((select v->'entrada' from m where k='r1') - 'pedido_telefone_id' = public._b38_entrada((select (v->>'id')::uuid from m where k='p1')) - 'pedido_telefone_id',
  'a entrada do pagamento é a MESMA que foi cotada');
select pg_temp.ok(public.pedido_telefone_reservar_pagamento((select v #>> '{}' from m where k='cod1'))->>'erro' = 'a_preparar',
  'segundo toque em "Pagar" durante a reserva: "a preparar" (não nasce outro pagamento)');
select pg_temp.ok(public.pedido_telefone_ligar_pagamento((select (v->>'id')::uuid from m where k='p1'), gen_random_uuid(), 'pi_teste1', 'empresa', 1700)->>'erro' = 'valor_diferente',
  'ligar um PaymentIntent de valor diferente do que se ouviu: recusado');
select pg_temp.ok(public.pedido_telefone_ligar_pagamento((select (v->>'id')::uuid from m where k='p1'), gen_random_uuid(), 'nao_pi', 'empresa', 1769)->>'erro' = 'dados_invalidos',
  'id de PaymentIntent estranho recusado');
insert into m values ('d1', to_jsonb(gen_random_uuid()::text));
select pg_temp.ok(public.pedido_telefone_ligar_pagamento((select (v->>'id')::uuid from m where k='p1'), (select (v #>> '{}')::uuid from m where k='d1'), 'pi_teste1', 'empresa', 1769)->>'ok' = 'true',
  'ligar o PaymentIntent de 17,69 € (conta empresa)');
select pg_temp.ok(public.pedido_telefone_ligar_pagamento((select (v->>'id')::uuid from m where k='p1'), gen_random_uuid(), 'pi_teste2', 'empresa', 1769)->>'erro' = 'sem_reserva',
  'um SEGUNDO PaymentIntent no mesmo pedido: recusado');
select pg_temp.ok((select (r->>'reusar')::boolean and r->>'payment_intent_id' = 'pi_teste1'
                     from (select public.pedido_telefone_reservar_pagamento((select v #>> '{}' from m where k='cod1')) r) s),
  'abrir o link outra vez: reaproveita o mesmo PaymentIntent');

-- preço que mudou entre a chamada e o pagamento
insert into m select 'p2', public.pedido_telefone_montar((select v from m where k='base') || '{"itens":[{"product_id":"sopa","quantidade":1}]}');
select public.pedido_telefone_cotar((select (v->>'id')::uuid from m where k='p2'));
insert into m select 'l2', public.pedido_telefone_confirmar((select (v->>'id')::uuid from m where k='p2'), true, 'x', 'quem_liga');
update products set price = 2.50 where id = 'sopa';
select pg_temp.ok((select r->>'erro' = 'preco_mudou' and (r->>'antes_cents')::integer < (r->>'agora_cents')::integer
                     from (select public.pedido_telefone_reservar_pagamento(substring((select v->>'url' from m where k='l2') from 'c=(.*)$')) r) s),
  'o preço mudou depois da chamada: o link deixa de valer (nunca se cobra um valor que ninguém ouviu)');
select pg_temp.ok((select estado = 'cancelado' and motivo = 'preco_mudou' from pedidos_telefone where id = (select (v->>'id')::uuid from m where k='p2')),
  'e fica cancelado com o motivo');
update products set price = 2.00 where id = 'sopa';

-- link que expirou
insert into m select 'p3', public.pedido_telefone_montar((select v from m where k='base') || '{"itens":[{"product_id":"bacalhau","quantidade":1}]}');
select public.pedido_telefone_cotar((select (v->>'id')::uuid from m where k='p3'));
insert into m select 'l3', public.pedido_telefone_confirmar((select (v->>'id')::uuid from m where k='p3'), true, 'x', 'quem_liga');
update pedidos_telefone set link_expira_em = now() - interval '1 minute' where id = (select (v->>'id')::uuid from m where k='p3');
select pg_temp.ok(public.pedido_telefone_reservar_pagamento(substring((select v->>'url' from m where k='l3') from 'c=(.*)$'))->>'erro' = 'expirado',
  'link expirado: não paga');

-- limite por dia (3 links por número): p1, p2, p3 já usaram os 3
insert into m select 'p4', public.pedido_telefone_montar((select v from m where k='base') || '{"itens":[{"product_id":"sopa","quantidade":1}]}');
select public.pedido_telefone_cotar((select (v->>'id')::uuid from m where k='p4'));
select pg_temp.ok(public.pedido_telefone_confirmar((select (v->>'id')::uuid from m where k='p4'), true, 'x', 'quem_liga')->>'erro' = 'limite_diario',
  '4.º link do mesmo número no mesmo dia: recusado (máximo 3)');

-- ── 9. Sincronizar: falhou, pago, entregue, RGPD ───────────────────────────
-- (a) o rascunho não existe (o webhook apaga-o quando o pagamento falha) → a Edge vai à Stripe
select pg_temp.ok((select bool_or(x->>'id' = (select v->>'id' from m where k='p1') and x->>'motivo' = 'sem_rascunho')
                     from jsonb_array_elements(public.pedido_telefone_sincronizar()->'ver_na_stripe') x),
  'sincronizar: pagamento sem rascunho vai para a lista que a Edge confirma na Stripe (nada muda sozinho)');
select pg_temp.ok((select estado from pedidos_telefone where id = (select (v->>'id')::uuid from m where k='p1')) = 'a_pagar',
  'e o pedido continua "a pagar" até a Edge confirmar na Stripe');
select pg_temp.ok(public.pedido_telefone_pagamento_falhou((select (v->>'id')::uuid from m where k='p1'), 'pi_outro')->>'erro' = 'nao_aplica',
  'falhou com OUTRO PaymentIntent: não mexe');
select pg_temp.ok(public.pedido_telefone_pagamento_falhou((select (v->>'id')::uuid from m where k='p1'), 'pi_teste1')->>'ok' = 'true',
  'falhou (confirmado na Stripe pela Edge): aceite');
select pg_temp.ok((select estado = 'por_pagar' and payment_intent_id is null and draft_id is null from pedidos_telefone where id = (select (v->>'id')::uuid from m where k='p1')),
  'volta a "por pagar" e o Rui pode tentar outra vez');
-- (b) segunda tentativa: paga; o webhook (fora daqui) criou o pedido e marcou o rascunho
select (public.pedido_telefone_reservar_pagamento((select v #>> '{}' from m where k='cod1'))->>'ok')::boolean;
select public.pedido_telefone_ligar_pagamento((select (v->>'id')::uuid from m where k='p1'), (select (v #>> '{}')::uuid from m where k='d1'), 'pi_teste3', 'empresa', 1769);
insert into payment_drafts (id, payment_intent_id, user_id, payload, amount_cents, wallet_applied_cents, used_at, order_id, stripe_account)
values ((select (v #>> '{}')::uuid from m where k='d1'), 'pi_teste3', '11000000-0000-0000-0000-000000000001',
        (select v->'entrada' from m where k='r1'), 1769, 0, now(), 'ord-maria', 'empresa');
insert into orders (id, user_id, status, restaurant_id, payment_intent_id) values
  ('ord-maria', '11000000-0000-0000-0000-000000000001', 'preparing', 'loja-parceira', 'pi_teste3');
select pg_temp.ok((public.pedido_telefone_sincronizar()->>'pagos')::integer = 1, 'sincronizar: 1 pago');
select pg_temp.ok((select estado = 'pago' and order_id = 'ord-maria' from pedidos_telefone where id = (select (v->>'id')::uuid from m where k='p1')),
  'o pedido por telefone fica pago e ligado ao pedido ord-maria');
select pg_temp.ok((select count(*) from pedido_telefone_mensagens where pedido_id = (select (v->>'id')::uuid from m where k='p1')
                     and ((tipo = 'pago' and telefone = '+351912345678' and texto like '%pago por Rui%')
                          or (tipo = 'pago_familiar' and telefone = '+351936000111' and texto like '%17,69 €%'))) = 2,
  'mensagens: "pago por Rui" à Maria e "pagamento de 17,69 € recebido" ao Rui');
select pg_temp.ok((select r->>'estado' = 'pago' and not (r->>'pode_pagar')::boolean and r->>'estado_texto' like 'Pago. A loja está a preparar%'
                     from (select public.pedido_telefone_ver((select v #>> '{}' from m where k='cod1')) r) s),
  'a página mostra "Pago. A loja está a preparar o pedido." e já não deixa pagar');
select pg_temp.ok((public.pedido_telefone_sincronizar()->>'pagos')::integer = 0
                  and (select count(*) from pedido_telefone_mensagens where pedido_id = (select (v->>'id')::uuid from m where k='p1')) = 3,
  'sincronizar outra vez não repete nada (idempotente)');
update orders set status = 'delivered', delivered_at = now() where id = 'ord-maria';
select pg_temp.ok((public.pedido_telefone_sincronizar()->>'entregues')::integer = 1, 'sincronizar: 1 entregue');
select pg_temp.ok((select estado from pedidos_telefone where id = (select (v->>'id')::uuid from m where k='p1')) = 'entregue',
  'o pedido por telefone fica entregue');
select pg_temp.ok((select count(*) from pedido_telefone_mensagens where pedido_id = (select (v->>'id')::uuid from m where k='p1')
                     and tipo = 'entregue' and telefone = '+351936000111' and texto like 'Bora: o pedido de Maria foi entregue às %') = 1,
  'o familiar (Rui) recebe o aviso de entrega');
-- (c) RGPD
update pedidos_telefone set atualizado_em = now() - interval '31 days' where id = (select (v->>'id')::uuid from m where k='p1');
select public.pedido_telefone_sincronizar();
select pg_temp.ok((select pagador_nome is null and pagador_telefone is null and avisar_telefone is null and morada is null
                          and notas is null and dados_apagados_em is not null and total_cents = 1769 and order_id = 'ord-maria'
                     from pedidos_telefone where id = (select (v->>'id')::uuid from m where k='p1')),
  'RGPD: 30 dias depois apagam-se nome/telemóvel do familiar, morada e notas (os valores e o pedido ficam para as contas)');
select pg_temp.ok((select bool_and(telefone is null and texto is null and estado = 'apagada') from pedido_telefone_mensagens
                    where pedido_id = (select (v->>'id')::uuid from m where k='p1')),
  'RGPD: as mensagens ficam sem telefone e sem texto');
select pg_temp.ok(public.pedido_telefone_ver((select v #>> '{}' from m where k='cod1'))->>'motivo' = 'invalido',
  'RGPD: o link deixa de funcionar');
-- (d) expirados
select pg_temp.ok((select estado from pedidos_telefone where id = (select (v->>'id')::uuid from m where k='p3')) = 'expirado',
  'link passado do prazo sem pagamento: expirado');

-- ── 10. Cancelado depois de pago ───────────────────────────────────────────
insert into m select 'p5', public.pedido_telefone_montar((select v from m where k='base') ||
  '{"telefone":"960000222","user_id":"50000000-0000-0000-0000-000000000005","nome":"Ana"}');
select public.pedido_telefone_cotar((select (v->>'id')::uuid from m where k='p5'));
insert into m select 'l5', public.pedido_telefone_confirmar((select (v->>'id')::uuid from m where k='p5'), true, 'x', 'quem_liga');
select (public.pedido_telefone_reservar_pagamento(substring((select v->>'url' from m where k='l5') from 'c=(.*)$'))->>'ok')::boolean;
insert into m values ('d5', to_jsonb(gen_random_uuid()::text));
select public.pedido_telefone_ligar_pagamento((select (v->>'id')::uuid from m where k='p5'), (select (v #>> '{}')::uuid from m where k='d5'), 'pi_ana', 'empresa', 1769);
insert into payment_drafts (id, payment_intent_id, user_id, used_at, order_id, stripe_account)
values ((select (v #>> '{}')::uuid from m where k='d5'), 'pi_ana', '50000000-0000-0000-0000-000000000005', now(), 'ord-ana', 'empresa');
insert into orders (id, user_id, status) values ('ord-ana', '50000000-0000-0000-0000-000000000005', 'cancelled');
select public.pedido_telefone_sincronizar();
select public.pedido_telefone_sincronizar();
select pg_temp.ok((select estado from pedidos_telefone where id = (select (v->>'id')::uuid from m where k='p5')) = 'cancelado'
                  and (select count(*) from pedido_telefone_mensagens where pedido_id = (select (v->>'id')::uuid from m where k='p5') and tipo = 'cancelado') = 1,
  'pedido cancelado depois de pago: o pedido por telefone fica cancelado e avisa quem pagou (a devolução é a dos cancelamentos)');

-- ── 11. Painel admin ───────────────────────────────────────────────────────
set role authenticated;
select set_config('request.jwt.claim.sub', '50000000-0000-0000-0000-000000000005', false);
do $$ begin
  begin
    perform public.admin_pedidos_telefone_listar(30);
    raise exception 'FALHOU: cliente leu a lista do painel';
  exception when insufficient_privilege then raise notice 'OK  painel: cliente sem admin não lê a lista';
  end;
end $$;
select set_config('request.jwt.claim.sub', '40000000-0000-0000-0000-000000000004', false);
select pg_temp.ok(jsonb_array_length(public.admin_pedidos_telefone_listar(30)) >= 6, 'painel: o admin vê a lista');
select pg_temp.ok((select (r->>'ligado')::boolean and (r->>'mes_pagos')::integer = 2 and (r->>'mes_pagos_cents')::integer = 3538
                          and (r->>'mes_pagos_familiar')::integer = 1
                     from (select public.admin_pedidos_telefone_resumo() r) s),
  'painel: resumo do mês = 2 pagos, 35,38 € (17,69 + 17,69), 1 pago por familiar');
select pg_temp.ok(public.admin_pedido_telefone_cancelar((select (v->>'id')::uuid from m where k='p4'), '')->>'erro' = 'motivo_obrigatorio',
  'painel: cancelar pede motivo');
select pg_temp.ok(public.admin_pedido_telefone_cancelar((select (v->>'id')::uuid from m where k='p4'), 'cliente desistiu')->>'ok' = 'true',
  'painel: cancelar um pedido cotado');
select pg_temp.ok(public.admin_pedido_telefone_cancelar((select (v->>'id')::uuid from m where k='p5'), 'tentar')->>'erro' = 'nao_da_para_cancelar',
  'painel: depois de pago não se cancela aqui (cancela-se o pedido pelo caminho normal)');
select pg_temp.ok((select count(*) from admin_audit_log where action = 'pedido_telefone_cancelar') = 1,
  'painel: o cancelamento fica na auditoria');
select pg_temp.ok((public.admin_pedido_telefone_mensagem_enviada((select min(id) from pedido_telefone_mensagens where estado = 'sem_canal'))->>'ok')::boolean,
  'painel: "marcar como enviada à mão"');
select set_config('request.jwt.claim.sub', '', false);
reset role;

-- ── 12. SMS ligado: fila, tentativas ───────────────────────────────────────
update platform_settings set value = 'true'::jsonb where key = 'pedido_telefone_sms_ativo';
insert into m select 'p6', public.pedido_telefone_montar((select v from m where k='base') ||
  '{"telefone":"961111333","user_id":"50000000-0000-0000-0000-000000000005","nome":"Ana"}');
select public.pedido_telefone_cotar((select (v->>'id')::uuid from m where k='p6'));
select public.pedido_telefone_confirmar((select (v->>'id')::uuid from m where k='p6'), true, 'x', 'quem_liga');
select pg_temp.ok((select estado from pedido_telefone_mensagens where pedido_id = (select (v->>'id')::uuid from m where k='p6')) = 'por_enviar',
  'SMS ligado: a mensagem do link fica "por enviar"');
select pg_temp.ok((select count(*) from public.pedido_telefone_mensagens_por_enviar(10)) = 1, 'a Edge apanha-a (1.ª tentativa)');
select public.pedido_telefone_mensagem_resultado((select id from pedido_telefone_mensagens where pedido_id = (select (v->>'id')::uuid from m where k='p6')), false, 'erro 1');
select public.pedido_telefone_mensagens_por_enviar(10);
select public.pedido_telefone_mensagem_resultado((select id from pedido_telefone_mensagens where pedido_id = (select (v->>'id')::uuid from m where k='p6')), false, 'erro 2');
select public.pedido_telefone_mensagens_por_enviar(10);
select public.pedido_telefone_mensagem_resultado((select id from pedido_telefone_mensagens where pedido_id = (select (v->>'id')::uuid from m where k='p6')), false, 'erro 3');
select pg_temp.ok((select estado = 'falhou' and tentativas = 3 from pedido_telefone_mensagens where pedido_id = (select (v->>'id')::uuid from m where k='p6')),
  'SMS que falha 3 vezes fica "falhou" (o painel mostra-o para mandar à mão)');
update platform_settings set value = 'false'::jsonb where key = 'pedido_telefone_sms_ativo';

-- ── 13. Nada fora das tabelas novas ────────────────────────────────────────
select pg_temp.ok((select count(*) from client_wallets) = 1 and (select free_balance_cents from client_wallets) = -4500,
  'a carteira não foi tocada');
select pg_temp.ok((select count(*) from orders) = 2 and (select count(*) from payment_drafts) = 2,
  'orders e payment_drafts só têm o que a prova lá pôs à mão (a PROPOSTA nunca escreve neles)');

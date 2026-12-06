-- B16 · PROVA no servidor (Postgres 16 local, base descartável).
-- Corre DEPOIS de 00_base_local.sql, 01_amostra_jyosmi.sql e da PROPOSTA (ver
-- correr_prova.sh). Cada linha "OK ..." é uma afirmação verificada; a primeira
-- que falhar pára tudo com erro.
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on

create schema prova;
grant usage on schema prova to anon, authenticated;
create function prova.ok(p_cond boolean, p_msg text) returns text language plpgsql as $$
begin
  if p_cond is not true then raise exception 'FALHOU: %', p_msg; end if;
  return 'OK  ' || p_msg;
end $$;
create function prova.estado(p_sql text) returns text language plpgsql as $$
begin
  execute p_sql;
  return 'SEM_ERRO';
exception when others then
  return sqlstate || ' ' || sqlerrm;
end $$;
grant execute on all functions in schema prova to anon, authenticated;

-- ── Dados de brincar (janela de 7 dias até 2026-12-01 12:00 UTC) ──────────────
insert into public.restaurants (id, name, user_, user_id) values
  ('loja-a', 'Loja A', null, '00000000-0000-0000-0000-0000000000b2'),
  ('loja-b', 'Loja B', '00000000-0000-0000-0000-0000000000b3', null),
  ('demo-parceiro-loja', 'Demo', null, null);

insert into public.orders (id, created_at, user_id, status, subtotal, scheduled_for, is_test_order, cancellation_reason_code, restaurant_id, items) values
  ('a1', '2026-11-25 19:00+00', '00000000-0000-0000-0000-0000000000c1', 'delivered', 10, null, false, null, 'loja-a', '[{"productId":"pa-x","quantity":1}]'),
  ('a2', '2026-11-26 20:00+00', '00000000-0000-0000-0000-0000000000c2', 'delivered', 20, null, false, null, 'loja-a', '[{"productId":"pa-y","quantity":3}]'),
  ('a3', '2026-11-26 20:30+00', '00000000-0000-0000-0000-0000000000c3', 'cancelled', 12, null, false, 'client_request', 'loja-a', '[{"productId":"pa-x","quantity":4}]'),
  ('a4', '2026-11-27 12:00+00', '00000000-0000-0000-0000-0000000000c3', 'rejected', 12, null, false, null, 'loja-a', '[]'),
  ('a5', '2026-11-28 19:30+00', '00000000-0000-0000-0000-0000000000c1', 'delivered', 30, '2026-11-28 21:00+00', false, null, 'loja-a', '[]'),
  ('a6', '2026-11-28 13:00+00', '00000000-0000-0000-0000-0000000000c4', 'delivered', 100, null, true, null, 'loja-a', '[{"productId":"pa-x","quantity":9}]'),
  ('p1', '2026-11-20 13:00+00', '00000000-0000-0000-0000-0000000000c2', 'delivered', 15, null, false, null, 'loja-a', '[]'),
  ('p2', '2026-11-21 13:00+00', '00000000-0000-0000-0000-0000000000c3', 'delivered', 15, null, false, null, 'loja-a', '[]'),
  ('b1', '2026-11-29 13:00+00', '00000000-0000-0000-0000-0000000000c1', 'delivered', 25, null, false, null, 'loja-b', '[]'),
  ('b2', '2026-11-29 13:05+00', '00000000-0000-0000-0000-0000000000c1', 'cancelled', 25, null, false, 'partner_unable', 'loja-b', '[]'),
  ('b3', '2026-11-29 13:10+00', '00000000-0000-0000-0000-0000000000c1', 'cancelled', 25, null, false, 'partner_unable', 'loja-b', '[]'),
  ('b4', '2026-11-29 13:15+00', '00000000-0000-0000-0000-0000000000c1', 'cancelled', 25, null, false, null, 'loja-b', '[]'),
  ('d1', '2026-11-29 13:00+00', '00000000-0000-0000-0000-0000000000c1', 'cancelled', 25, null, false, null, 'demo-parceiro-loja', '[]');

-- Revisão: checkouts que nunca chegaram à loja (pagamento falhado/abandonado,
-- nunca aceites) NÃO contam; o que foi aceite e depois cancelado sem cobrança conta.
insert into public.orders (id, created_at, user_id, status, subtotal, is_test_order, restaurant_id, items, payment_status, accepted_at) values
  ('a8', '2026-11-26 20:29+00', '00000000-0000-0000-0000-0000000000c3', 'cancelled', 12, false, 'loja-a', '[{"productId":"pa-y","quantity":5}]', 'failed', null),
  ('a9', '2026-11-26 20:29:30+00', '00000000-0000-0000-0000-0000000000c3', 'cancelled', 12, false, 'loja-a', '[]', 'cancelled_no_charge', null),
  ('b5', '2026-11-29 14:00+00', '00000000-0000-0000-0000-0000000000c1', 'cancelled', 25, false, 'loja-b', '[]', 'failed', null),
  ('b6', '2026-11-29 14:10+00', '00000000-0000-0000-0000-0000000000c1', 'cancelled', 25, false, 'loja-b', '[]', 'cancelled_no_charge', '2026-11-29 14:11+00');

insert into public.order_status_events (order_id, to_status, occurred_at) values
  ('a1', 'preparing', '2026-11-25 19:04+00'), ('a1', 'preparing', '2026-11-25 19:10+00'),
  ('a1', 'pickedUp',  '2026-11-25 19:28+00'), ('a1', 'onTheWay', '2026-11-25 19:29+00'),
  ('a2', 'preparing', '2026-11-26 20:02+00'), ('a2', 'onTheWay', '2026-11-26 20:32+00'),
  ('a5', 'preparing', '2026-11-28 20:30+00'), ('a5', 'onTheWay', '2026-11-28 21:05+00'),
  -- revisão: a preparação acaba quando a loja chama o estafeta (callingDriver /
  -- readyForPickup), não quando ele sai com o pedido
  ('a1', 'callingDriver', '2026-11-25 19:20+00'), ('a1', 'callingDriver', '2026-11-25 19:22+00'),
  ('a2', 'readyForPickup', '2026-11-26 20:22+00'),
  ('a5', 'callingDriver', '2026-11-28 20:50+00'),
  -- loja B: chamada automática 20 s depois de aceitar → não mede a cozinha
  ('b1', 'preparing', '2026-11-29 13:01+00'), ('b1', 'callingDriver', '2026-11-29 13:01:20+00'),
  ('b1', 'onTheWay', '2026-11-29 13:30+00');

insert into public.ratings (created_at, subject_type, subject_id, stars, rating) values
  ('2026-11-26 21:00+00', 'partner', 'loja-a', 5, 5),
  ('2026-11-27 21:00+00', 'partner', 'loja-a', 3, 3),
  ('2026-11-10 21:00+00', 'partner', 'loja-a', 1, 1),
  ('2026-11-27 21:00+00', 'driver',  'loja-a', 1, 1);

insert into public.products (id, restaurant_id, name) values
  ('pa-x', 'loja-a', 'Prato X'), ('pa-y', 'loja-a', 'Prato Y');
insert into public.product_view_daily (product_id, restaurant_id, day, user_id)
select 'pa-x', 'loja-a', date '2026-11-26', gen_random_uuid() from generate_series(1, 6);
insert into public.product_view_daily (product_id, restaurant_id, day, user_id)
select 'pa-y', 'loja-a', date '2026-11-26', gen_random_uuid() from generate_series(1, 3);

grant select on all tables in schema public to authenticated;  -- só para provar que a função não depende disto

\set A '''00000000-0000-0000-0000-00000000000a'''
\set DONA_A '''00000000-0000-0000-0000-0000000000b2'''
\set DONO_B '''00000000-0000-0000-0000-0000000000b3'''
\set CLIENTE '''00000000-0000-0000-0000-00000000000c'''
\set ATE '''2026-12-01 12:00+00'''

\echo '== 1. Portas fechadas'
select prova.ok(
  (select count(*) from platform_settings where key = 'feature_saude_loja' and value = 'false'::jsonb) = 1,
  'interruptor feature_saude_loja nasce DESLIGADO');
select prova.ok(not has_function_privilege('anon', 'public.loja_saude(text,integer,timestamptz)', 'execute'),
  'anon NÃO executa loja_saude');
select prova.ok(not has_function_privilege('anon', 'public.admin_lojas_saude(integer,timestamptz)', 'execute'),
  'anon NÃO executa admin_lojas_saude');
select prova.ok(not has_function_privilege('authenticated', 'public._loja_saude_numeros(text,timestamptz,timestamptz)', 'execute'),
  'authenticated NÃO executa a interna _loja_saude_numeros');
select prova.ok(not has_function_privilege('anon', 'public._loja_saude_numeros(text,timestamptz,timestamptz)', 'execute'),
  'anon NÃO executa a interna _loja_saude_numeros');
select prova.ok(has_function_privilege('authenticated', 'public.loja_saude(text,integer,timestamptz)', 'execute'),
  'authenticated executa loja_saude');

set role anon;
select prova.ok(prova.estado($q$select public.loja_saude('loja-a', 7)$q$) like '42501%',
  'anon chamado a loja_saude → 42501 (sem permissão)');
reset role;

set role authenticated;
\o /dev/null
select set_config('request.jwt.claim.sub', :CLIENTE, false);
\o
select prova.ok(prova.estado($q$select public.loja_saude('loja-a', 7)$q$) like '42501%forbidden%',
  'cliente qualquer na loja A → forbidden');
select prova.ok(prova.estado($q$select public.admin_lojas_saude(7)$q$) like '42501%forbidden%',
  'cliente qualquer no admin_lojas_saude → forbidden');

\o /dev/null
select set_config('request.jwt.claim.sub', :DONA_A, false);
\o
select prova.ok(public.loja_saude('loja-a', 7, :ATE) = '{"ok":false,"error":"desligado"}'::jsonb,
  'interruptor desligado: dona da loja A recebe {ok:false, error:desligado}');
\o /dev/null
select set_config('request.jwt.claim.sub', :A, false);
\o
select prova.ok((public.loja_saude('loja-a', 7, :ATE) ->> 'ok')::boolean,
  'interruptor desligado: admin continua a ver');
reset role;

update platform_settings set value = 'true'::jsonb where key = 'feature_saude_loja';

\echo '== 2. Só a própria loja'
set role authenticated;
\o /dev/null
select set_config('request.jwt.claim.sub', :DONA_A, false);
\o
select prova.ok((public.loja_saude('loja-a', 7, :ATE) ->> 'ok')::boolean,
  'dona da loja A (restaurants.user_id) vê a loja A');
select prova.ok(prova.estado($q$select public.loja_saude('loja-b', 7)$q$) like '42501%forbidden%',
  'dona da loja A NÃO vê a loja B');
select prova.ok(prova.estado($q$select public.admin_lojas_saude(7)$q$) like '42501%forbidden%',
  'dona da loja A NÃO vê a lista do admin');
\o /dev/null
select set_config('request.jwt.claim.sub', :DONO_B, false);
\o
select prova.ok((public.loja_saude('loja-b', 7, :ATE) ->> 'ok')::boolean,
  'dono da loja B (restaurants.user_) vê a loja B');
select prova.ok(prova.estado($q$select public.loja_saude('loja-a', 7)$q$) like '42501%forbidden%',
  'dono da loja B NÃO vê a loja A');

\echo '== 3. Os números da loja A (contados à mão)'
\o /dev/null
select set_config('request.jwt.claim.sub', :DONA_A, false);
\o
create temp table r as select public.loja_saude('loja-a', 7, :ATE) as j;
select prova.ok((j #>> '{atual,pedidos}')::int = 5, 'pedidos = 5 (o de teste não conta, os da semana passada não contam, os 2 checkouts nunca pagos nem aceites não contam)') from r;
select prova.ok((j #>> '{atual,entregues}')::int = 3, 'entregues = 3') from r;
select prova.ok((j #>> '{atual,cancelados}')::int = 2, 'cancelados = 2 (cancelado + recusado)') from r;
select prova.ok((j #>> '{atual,faturacao}')::numeric = 60, 'faturação = 60,00 (10 + 20 + 30)') from r;
select prova.ok((j #>> '{atual,ticket_medio}')::numeric = 20, 'ticket médio = 20,00') from r;
select prova.ok((j #>> '{atual,clientes_novos}')::int = 1, 'clientes novos = 1 (c1)') from r;
select prova.ok((j #>> '{atual,clientes_repetidos}')::int = 1, 'clientes repetidos = 1 (c2 já comprou na semana anterior)') from r;
select prova.ok((j #>> '{atual,aceitacao_min}')::numeric = 3.0, 'aceitação média = 3,0 min (4 e 2; o agendado fica de fora; conta o 1.º preparing)') from r;
select prova.ok((j #>> '{atual,preparacao_min}')::numeric = 18.0 and (j #>> '{atual,preparacao_n}')::int = 2,
  'preparação média = 18,0 min em 2 (16 e 20: até a loja chamar o estafeta, sem a espera dele; o agendado fica de fora)') from r;
select prova.ok((j #>> '{atual,avaliacao_media}')::numeric = 4.00 and (j #>> '{atual,avaliacoes_n}')::int = 2,
  'avaliações = 4,00 em 2 (a antiga e a do estafeta não contam)') from r;
select prova.ok((j #>> '{anterior,pedidos}')::int = 2 and (j #>> '{anterior,faturacao}')::numeric = 30,
  'semana anterior: 2 pedidos, 30,00') from r;
select prova.ok((select (e->>'pedidos')::int from jsonb_array_elements(j->'por_hora') e where (e->>'hora')::int = 19) = 2
  and jsonb_array_length(j->'por_hora') = 24, 'por hora: 24 horas, às 19h (Lisboa) 2 pedidos') from r;
select prova.ok((select string_agg((e->>'dia') || ':' || (e->>'pedidos'), ',' order by (e->>'dia')::int)
                   from jsonb_array_elements(j->'por_dia') e) = '1:0,2:0,3:1,4:1,5:0,6:1,7:0',
  'por dia da semana: quarta 1, quinta 1, sábado 1') from r;
select prova.ok(j->'cancelamentos' = '[{"n":1,"motivo":"client_request"},{"n":1,"motivo":"partner_rejected"}]'::jsonb,
  'cancelamentos por motivo: client_request 1, partner_rejected 1 (sem "sem_motivo" dos checkouts nunca pagos)') from r;
select prova.ok(j->'pratos_pouco_pedidos' = '[{"nome":"Prato X","vistas":6,"pedidos":1,"product_id":"pa-x"}]'::jsonb,
  'pratos vistos e pouco pedidos: só o Prato X (6 vistas, 1 pedido; o Y vende)') from r;
select prova.ok((select (e->>'n')::int from jsonb_array_elements(j->'estrelas') e where (e->>'estrelas')::int = 5) = 1
  and (select (e->>'n')::int from jsonb_array_elements(j->'estrelas') e where (e->>'estrelas')::int = 3) = 1,
  'estrelas: uma de 5 e uma de 3') from r;

\echo '== 4. Admin: as lojas, pior primeiro'
\o /dev/null
select set_config('request.jwt.claim.sub', :A, false);
\o
select 'INFO admin_lojas_saude = ' || string_agg(restaurant_id || '=' || nota, ',') from public.admin_lojas_saude(7, :ATE);
select prova.ok((select string_agg(restaurant_id || '=' || nota, ',') from public.admin_lojas_saude(7, :ATE)
                  where restaurant_id like 'loja-%') = 'loja-b=60,loja-a=70',
  'admin_lojas_saude: loja B (60: 4 de 5, o b5 nunca pago fica fora, o b6 aceite conta) antes da loja A (70)');
select prova.ok((select pedidos = 5 and cancelados = 4 and preparacao_min is null
                   from public.admin_lojas_saude(7, :ATE) where restaurant_id = 'loja-b'),
  'loja B: 5 pedidos, 4 cancelados, preparação vazia (a chamada automática de 20 s não conta)');
select prova.ok(not exists (select 1 from public.admin_lojas_saude(7, :ATE) where restaurant_id = 'demo-parceiro-loja'),
  'admin_lojas_saude: a loja de demonstração fica de fora');

\echo '== 5. Loja REAL (Jyosmi Sushi, amostra de produção) = SELECT direto em produção'
\o /dev/null
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000b1', false);
\o
create temp table jy as select public.loja_saude('jyosmi-sushi-guarda', 30, '2026-12-06 18:00+00') as j;
select prova.ok((j #>> '{atual,pedidos}')::int = 11, 'Jyosmi pedidos = 11 (produção: 11; os 4 checkouts nunca pagos saem)') from jy;
select prova.ok((j #>> '{atual,entregues}')::int = 11, 'Jyosmi entregues = 11 (produção: 11)') from jy;
select prova.ok((j #>> '{atual,cancelados}')::int = 0, 'Jyosmi cancelados = 0 (produção: 0; antes da revisão contava 4)') from jy;
select prova.ok(j->'cancelamentos' = '[]'::jsonb, 'Jyosmi: nenhum motivo de cancelamento (antes: 4 "sem_motivo")') from jy;
select prova.ok((j #>> '{atual,faturacao}')::numeric = 336.55, 'Jyosmi faturação = 336,55 (produção: 336.55)') from jy;
select prova.ok((j #>> '{atual,ticket_medio}')::numeric = 30.60, 'Jyosmi ticket médio = 30,60 (produção: 30.60)') from jy;
select prova.ok((j #>> '{atual,clientes_novos}')::int = 5, 'Jyosmi clientes novos = 5 (produção: 5)') from jy;
select prova.ok((j #>> '{atual,clientes_repetidos}')::int = 2, 'Jyosmi clientes repetidos = 2 (produção: 2)') from jy;
select prova.ok((j #>> '{atual,aceitacao_min}')::numeric = 1.8, 'Jyosmi aceitação = 1,8 min (produção: 1.8)') from jy;
select prova.ok((j #>> '{atual,preparacao_min}')::numeric = 24.2 and (j #>> '{atual,preparacao_n}')::int = 9,
  'Jyosmi preparação = 24,2 min em 9 (produção: 24.2 em 9; antes 47,3 com a espera do estafeta)') from jy;
select prova.ok((j #>> '{atual,avaliacoes_n}')::int = 0, 'Jyosmi avaliações = 0 (produção: 0)') from jy;
select prova.ok((select (e->>'hora')::int from jsonb_array_elements(j->'por_hora') e
                  order by (e->>'pedidos')::int desc, (e->>'hora')::int limit 1) = 20,
  'Jyosmi hora de pico = 20h Lisboa (produção: 20)') from jy;
select prova.ok((select (e->>'vistas')::int from jsonb_array_elements(j->'pratos_pouco_pedidos') e
                  where e->>'product_id' = 'jyosmi-ts10') = 11,
  'Jyosmi prato ts10: 11 vistas (produção à hora da amostra: 11; a 06/12 à noite já 12, dado vivo)') from jy;
select 'INFO Jyosmi atual = ' || (j->'atual')::text from jy;
select 'INFO Jyosmi anterior = ' || (j->'anterior')::text from jy;
reset role;
\echo '== FIM: tudo a passar'

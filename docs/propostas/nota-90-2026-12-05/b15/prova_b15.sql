-- B15 · PROVA no servidor (Postgres 16 local, base descartável).
-- Corre DEPOIS de 00_base_local.sql e da PROPOSTA aplicada DUAS vezes (ver correr_prova.sh).
-- Cada linha "OK ..." é uma afirmação verificada; a primeira que falhar pára tudo com erro.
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
create function prova.definir(p_key text, p_valor jsonb) returns void language sql as $$
  update public.platform_settings set value = p_valor where key = p_key;
$$;
-- a promessa "de–até" de uma loja para o cliente da prova (a 2 km), sem a carga do momento
create function prova.promessa(p_loja text, p_quando timestamptz) returns text language sql as $$
  select (p ->> 'de_min') || '-' || (p ->> 'ate_min') || ' ' || (p ->> 'fonte')
    from (select public._promessa_entrega_calcular(p_loja, 40.5580, -7.2700, p_quando, null, false) as p) x;
$$;
-- pedido entregue há 30 min, com a promessa a acabar p_atraso minutos ANTES da entrega
-- (p_atraso negativo = chegou a horas)
create function prova.pedido(p_id text, p_user uuid, p_loja text, p_atraso numeric,
                             p_teste boolean default false) returns void language plpgsql as $$
declare v_entrega timestamptz := now() - interval '30 minutes';
begin
  insert into public.orders (id, created_at, user_id, status, service_type, order_type, restaurant_id,
                             is_test_order, dropoff_lat, dropoff_lng)
  values (p_id, now() - interval '90 minutes', p_user, 'onTheWay', 'restaurant', 'nonPartnerPurchase', p_loja,
          p_teste, 40.5580, -7.2700);
  update public.pedido_promessas
     set prometido_ate = v_entrega - make_interval(secs => p_atraso * 60),
         prometido_ate_mostrado = v_entrega - make_interval(secs => p_atraso * 60),
         prometido_ate_garantia = v_entrega - make_interval(secs => p_atraso * 60)
   where order_id = p_id;
  update public.orders set status = 'delivered', delivered_at = v_entrega where id = p_id;
end $$;
grant execute on all functions in schema prova to anon, authenticated;

-- ── Dados ────────────────────────────────────────────────────────────────────
insert into auth.users (id, email, raw_app_meta_data) values
  ('a0000000-0000-0000-0000-00000000000a', 'ana@x.pt', '{}'),
  ('b0000000-0000-0000-0000-00000000000b', 'bruno@x.pt', '{}'),
  ('c0000000-0000-0000-0000-00000000000c', 'carla@x.pt', '{}'),
  ('d0000000-0000-0000-0000-00000000000d', 'duarte@x.pt', '{}'),
  ('e0000000-0000-0000-0000-00000000000e', 'eva@x.pt', '{}'),
  ('f0000000-0000-0000-0000-00000000000f', 'filipe@x.pt', '{}'),
  ('10000000-0000-0000-0000-000000000001', 'demo1@bora.app', '{}'),
  ('40000000-0000-0000-0000-000000000004', 'admin@x.pt', '{"role":"admin"}'),
  ('70000000-0000-0000-0000-000000000007', 'estafeta@x.pt', '{}');

insert into public.restaurants (id, name, category, lat, lng, is_partner, is_active_admin) values
  ('loja-dados',       'Tasca com Dados',   'restaurant',  40.5400, -7.2700, true,  true),
  ('loja-rapida',      'Loja Rápida',       'restaurant',  40.5400, -7.2700, true,  true),
  ('mcdonalds-guarda', 'McDonald''s',       'restaurant',  40.5400, -7.2700, false, true),
  ('super-guarda',     'Supermercado',      'supermarket', 40.5400, -7.2700, false, true),
  ('papelaria-parc',   'Papelaria Parceira','store',       40.5400, -7.2700, true,  true),
  ('loja-sem-tipo',    'Loja Sem Tipo',     'outra',       40.5400, -7.2700, false, true);
insert into public.drivers (user_id, email, is_online) values
  ('70000000-0000-0000-0000-000000000007', 'estafeta@x.pt', true);

-- Sábado passado às 20:00 e terça passada às 13:00 (hora de Lisboa).
create table prova.datas as
  select ((date_trunc('week', now() at time zone 'Europe/Lisbon') - interval '2 days' + interval '20 hours')
            at time zone 'Europe/Lisbon') as sabado_jantar,
         ((date_trunc('week', now() at time zone 'Europe/Lisbon') - interval '6 days' + interval '13 hours')
            at time zone 'Europe/Lisbon') as terca_almoco,
         ((date_trunc('week', now() at time zone 'Europe/Lisbon') - interval '6 days' + interval '20 hours')
            at time zone 'Europe/Lisbon') as terca_jantar;
grant select on prova.datas to authenticated;

select prova.ok(public._tj_faixa((select sabado_jantar from prova.datas)) = 'jantar'
  and extract(isodow from (select sabado_jantar from prova.datas) at time zone 'Europe/Lisbon') = 6,
  'as datas da prova: sábado ao jantar é dia 6, faixa jantar');
select prova.ok(
  (select array_agg(public._tj_faixa(('2026-12-01 ' || h || ':30:00 Europe/Lisbon')::timestamptz) order by h)
     from unnest(array['05','06','11','12','14','15','18','19','21','22']) h)
  = array['noite','manha','manha','almoco','almoco','tarde','tarde','jantar','jantar','noite'],
  'FAIXAS: manhã 06–12, almoço 12–15, tarde 15–19, jantar 19–22, noite 22–06 (hora de Lisboa)');
select prova.ok(public._tj_round5(32.4) = 30 and public._tj_round5(32.5) = 35 and public._tj_round5(37.4) = 35
  and public._tj_round5(37.6) = 40, 'arredonda ao múltiplo de 5 mais próximo (32,4→30; 32,5→35; 37,6→40)');
select prova.ok(public._tj_estrada_min(40.5400, -7.2700, 40.5580, -7.2700) = 5.6,
  'ESTRADA: 2,0 km em linha reta × 1,3 a 28 km/h = 5,6 min');

-- ════════════════════════════════════════════════════════════════════════════
-- 1. NASCE DESLIGADO
-- ════════════════════════════════════════════════════════════════════════════
select prova.ok((select bool_and(value = 'false'::jsonb) from public.platform_settings
                  where key in ('feature_tempos_justos', 'feature_garantia_pontualidade')),
  'os dois interruptores nascem DESLIGADOS no SQL');
select prova.ok((select count(*) from public.promessas_entrega(40.5580, -7.2700)) = 0,
  'interruptor desligado: promessas_entrega não devolve nada (a app mostra o tempo de antes)');

-- ════════════════════════════════════════════════════════════════════════════
-- 2. ROBÔ DOS TEMPOS JUSTOS (com o interruptor desligado o gatilho não grava promessas)
-- ════════════════════════════════════════════════════════════════════════════
-- loja-dados: 10 entregas ao sábado ao jantar (30, 32 … 48 min) e 2 à terça ao almoço (20, 22).
insert into public.orders (id, created_at, user_id, status, service_type, order_type, restaurant_id,
                           accepted_at, delivered_at, dropoff_lat, dropoff_lng)
select 'D-sab-' || i, d.sabado_jantar + make_interval(mins => i), 'a0000000-0000-0000-0000-00000000000a',
       'delivered', 'restaurant', 'partnerRestaurant', 'loja-dados',
       case when i % 2 = 0 then d.sabado_jantar + make_interval(mins => i + 2) end,
       d.sabado_jantar + make_interval(mins => i + 28 + 2 * i), 40.5580, -7.2700
  from generate_series(1, 10) i, prova.datas d;
insert into public.orders (id, created_at, user_id, status, service_type, order_type, restaurant_id,
                           delivered_at, dropoff_lat, dropoff_lng)
select 'D-ter-' || i, d.terca_almoco, 'a0000000-0000-0000-0000-00000000000a',
       'delivered', 'restaurant', 'partnerRestaurant', 'loja-dados',
       d.terca_almoco + make_interval(mins => 18 + 2 * i), 40.5580, -7.2700
  from generate_series(1, 2) i, prova.datas d;
-- loja-rapida: 8 entregas ao sábado ao jantar (15 … 22 min).
insert into public.orders (id, created_at, user_id, status, service_type, order_type, restaurant_id,
                           delivered_at, dropoff_lat, dropoff_lng)
select 'R-sab-' || i, d.sabado_jantar, 'b0000000-0000-0000-0000-00000000000b',
       'delivered', 'restaurant', 'partnerRestaurant', 'loja-rapida',
       d.sabado_jantar + make_interval(mins => 14 + i), 40.5580, -7.2700
  from generate_series(1, 8) i, prova.datas d;
-- carimbos: a loja aceita aos 2 min, o estafeta aceita aos 10, sai da loja aos 20
insert into public.order_status_events (order_id, to_status, occurred_at)
select o.id, e.estado, o.created_at + make_interval(mins => e.aos)
  from public.orders o, (values ('preparing', 2), ('driverAccepted', 10), ('pickedUp', 20), ('onTheWay', 21)) e(estado, aos)
 where o.id like 'D-sab-%';
-- pedidos que NÃO podem entrar nas contas (todos com 170 min, para se notar se entrassem):
insert into public.orders (id, created_at, user_id, status, service_type, order_type, restaurant_id,
                           is_test_order, scheduled_for, delivered_at, dropoff_lat, dropoff_lng)
select x.id, d.sabado_jantar, x.uid::uuid, 'delivered', x.servico, x.tipo, 'loja-dados', x.teste,
       case when x.agendado then d.sabado_jantar + interval '2 hours' end,
       d.sabado_jantar + make_interval(mins => x.total), 40.5580, -7.2700
  from prova.datas d, (values
    ('X-teste',    'a0000000-0000-0000-0000-00000000000a', 'restaurant', 'partnerRestaurant', true,  false, 170),
    ('X-agendado', 'a0000000-0000-0000-0000-00000000000a', 'restaurant', 'partnerRestaurant', false, true,  170),
    ('X-demo',     '10000000-0000-0000-0000-000000000001', 'restaurant', 'partnerRestaurant', false, false, 170),
    ('X-levantar', 'a0000000-0000-0000-0000-00000000000a', 'restaurant', 'takeaway',          false, false, 170),
    ('X-favor',    'a0000000-0000-0000-0000-00000000000a', 'errand',     'errand',            false, false, 170),
    ('X-culpa',    'a0000000-0000-0000-0000-00000000000a', 'restaurant', 'partnerRestaurant', false, false, 170),
    ('X-absurdo',  'a0000000-0000-0000-0000-00000000000a', 'restaurant', 'partnerRestaurant', false, false, 600)
  ) x(id, uid, servico, tipo, teste, agendado, total);
insert into public.complaints (reporter_id, reporter_role, category, subject, body, related_order_id)
values ('70000000-0000-0000-0000-000000000007', 'driver', 'order_issue', 'Estafeta: O cliente não atende / não está',
        'Motivo: O cliente não atende / não está (cliente_ausente)', 'X-culpa');

select prova.ok((select count(*) from public.pedido_promessas) = 0,
  'interruptor desligado: criar pedidos não grava promessa nenhuma');

select public.tempos_justos_recalcular() as robo \gset
select prova.ok((:'robo'::jsonb ->> 'pedidos')::int = 20,
  'ROBÔ: contou 20 pedidos (12 + 8); ficaram de fora teste, agendado, demonstração, levantar na loja, favor, culpa do cliente e o de 600 min');
select prova.ok((select count(*) from public.tempos_justos_lojas) = 8,
  'ROBÔ: 8 linhas (loja-dados: sábado-jantar, terça-almoço, jantar, almoço, loja inteira; loja-rapida: 3)');
select prova.ok((select (n, total_med, total_p80, semestrada_med, semestrada_p80) = (10, 39.0, 44.4, 33.4, 38.8)
                   from public.tempos_justos_lojas
                  where restaurant_id = 'loja-dados' and dia_semana = 6 and faixa = 'jantar'),
  'ROBÔ: sábado ao jantar na loja-dados: 10 entregas, total mediana 39,0 e P80 44,4; sem estrada 33,4 e 38,8');
select prova.ok((select (aceit_med, prep_med, recolha_med) = (2.0, 18.0, 10.0)
                   from public.tempos_justos_lojas
                  where restaurant_id = 'loja-dados' and dia_semana = 6 and faixa = 'jantar'),
  'ROBÔ: os outros três tempos: aceitação 2 min, preparação até sair 18 min, recolha 10 min');
select prova.ok((select (n, semestrada_med, semestrada_p80) = (12, 31.4, 38.0)
                   from public.tempos_justos_lojas
                  where restaurant_id = 'loja-dados' and dia_semana = 0 and faixa = 'todas'),
  'ROBÔ: loja inteira (todos os dias, todas as faixas): 12 entregas, sem estrada 31,4 e 38,0');
select prova.ok((select count(*) from public.tempos_justos_corridas) = 1, 'ROBÔ: a corrida ficou registada');

-- ════════════════════════════════════════════════════════════════════════════
-- 3. A PROMESSA (os mesmos casos do teste da função em Dart: test/promessa_entrega_test.dart)
-- ════════════════════════════════════════════════════════════════════════════
-- 06/12/2026 (revisão de dinheiro, nota 7): as sementes por tipo passaram a ser os tempos
-- REAIS de produção (producao_mediana_p80.sql, parte 2). Primeiro confirma-se que a PROPOSTA as
-- traz assim e o que prometem; depois, para os casos da regra continuarem iguais aos do teste
-- em Dart (números redondos), a prova volta a pôr as duas sementes antigas que esses casos usam.
select prova.ok((select array_agg(tipo_loja || '=' || de_min || '-' || ate_min || ' ' || fonte || ' ' || conferido order by tipo_loja)
                   from public.tempos_justos_referencias where tipo_loja is not null)
                = array['beauty=40-55 semente false', 'festas=60-70 producao_90d false', 'pharmacy=30-45 semente false',
                        'restaurant=40-55 producao_90d true', 'store=40-55 semente false', 'supermarket=40-65 producao_90d true'],
  'SEMENTES CONFERIDAS COM PRODUÇÃO: restaurante 40–55 (52 entregas), supermercado 40–65 (22), festas 60–70 (sobe, só 5); farmácia, loja e beleza ficam por conferir');
select prova.ok(prova.promessa('mcdonalds-guarda', (select terca_jantar from prova.datas)) = '40-55 referencia_tipo'
            and prova.promessa('super-guarda', (select terca_almoco from prova.datas)) = '40-65 referencia_tipo'
            and prova.promessa('loja-rapida', (select sabado_jantar from prova.datas)) = '40-55 dia_faixa',
  'SEMENTES REAIS: restaurante sem dados promete 40–55, supermercado 40–65, e a loja rápida (dados de 20–30) nunca abaixo de 40–55');
update public.tempos_justos_referencias set de_min = 30, ate_min = 40 where tipo_loja = 'restaurant';
update public.tempos_justos_referencias set de_min = 45, ate_min = 60 where tipo_loja = 'supermarket';
select prova.ok(prova.promessa('loja-dados', (select sabado_jantar from prova.datas)) = '40-50 dia_faixa',
  'PROMESSA: loja com dados, sábado ao jantar: 33,4+5,6=39→40 e 38,8+5,6=44,4→45, fim pelo menos 10 min depois = 40–50');
select prova.ok(prova.promessa('loja-dados', (select terca_almoco from prova.datas)) = '35-45 loja',
  'PROMESSA: terça ao almoço só tem 2 entregas (menos de 8): usa a loja inteira = 35–45');
select prova.ok(prova.promessa('mcdonalds-guarda', (select sabado_jantar from prova.datas)) = '40-50 referencia_tipo',
  'PROMESSA: SÁBADO AO JANTAR NO McDONALD''S (cadeia, sem dados): nunca menos de 40–50');
select prova.ok(prova.promessa('mcdonalds-guarda', (select terca_jantar from prova.datas)) = '30-40 referencia_tipo',
  'PROMESSA: McDonald''s à terça ao jantar: vale a referência do tipo de loja, 30–40');
select prova.ok(prova.promessa('loja-rapida', (select sabado_jantar from prova.datas)) = '30-40 dia_faixa',
  'PROMESSA: loja rápida (os dados dariam 20–30): nunca abaixo da referência do tipo, 30–40');
select prova.ok(prova.promessa('super-guarda', (select terca_almoco from prova.datas)) = '45-60 referencia_tipo',
  'PROMESSA: supermercado sem dados: referência do tipo, 45–60');
select prova.ok(prova.promessa('loja-sem-tipo', (select terca_almoco from prova.datas)) = '10-20 omissao',
  'PROMESSA: loja sem dados nem referência: a conta de hoje (estrada + 8 min) = 10–20');

-- referência POR LOJA, gravada pelo admin, passa à frente da do tipo
set session authorization authenticator;
set role authenticated;
select set_config('request.jwt.claim.sub', 'a0000000-0000-0000-0000-00000000000a', false);
select prova.ok(prova.estado($$select public.admin_tempos_justos_referencia_gravar('loja-rapida', null, 20, 30)$$) = '42501',
  'cliente normal não grava referências (42501)');
select set_config('request.jwt.claim.sub', '40000000-0000-0000-0000-000000000004', false);
select prova.ok((public.admin_tempos_justos_referencia_gravar('loja-rapida', null, 20, 30, 'glovo') ->> 'ok')::boolean,
  'o admin grava a referência da loja-rapida: 20–30 (fonte glovo)');
select prova.ok((public.admin_tempos_justos_referencia_gravar('loja-rapida', null, 30, 20) ->> 'error') = 'minutos_invalidos',
  'referência com o fim antes do início é recusada');
reset role;
reset session authorization;
select set_config('request.jwt.claim.sub', '', false);
select prova.ok(prova.promessa('loja-rapida', (select sabado_jantar from prova.datas)) = '20-30 dia_faixa',
  'PROMESSA: com a referência da própria loja em 20–30, a loja rápida passa a 20–30');

-- cadeias: lista editável
select prova.definir('tempos_justos_cadeias', '["loja-rapida"]'::jsonb);
select prova.ok(prova.promessa('loja-rapida', (select sabado_jantar from prova.datas)) = '40-50 dia_faixa'
  and prova.promessa('mcdonalds-guarda', (select sabado_jantar from prova.datas)) = '30-40 referencia_tipo',
  'CADEIAS: a lista é editável (loja-rapida entra e passa a 40–50 ao sábado ao jantar; quem sai volta a 30–40)');
select prova.definir('tempos_justos_cadeias', '["mcdonalds-guarda","burgerking-guarda","kfc-guarda"]'::jsonb);

-- carga do momento: 2 pedidos em curso na loja e nenhum estafeta online
update public.drivers set is_online = false;
insert into public.orders (id, user_id, status, service_type, order_type, restaurant_id, dropoff_lat, dropoff_lng) values
  ('C-1', 'c0000000-0000-0000-0000-00000000000c', 'preparing', 'restaurant', 'nonPartnerPurchase', 'mcdonalds-guarda', 40.5580, -7.2700),
  ('C-2', 'c0000000-0000-0000-0000-00000000000c', 'preparing', 'restaurant', 'nonPartnerPurchase', 'mcdonalds-guarda', 40.5580, -7.2700);
select prova.ok((select (p ->> 'carga_min')::numeric = 15 and (p ->> 'pedidos_loja')::int = 2 and (p ->> 'estafetas_online')::int = 0
                   and (p ->> 'de_min')::int = 45 and (p ->> 'ate_min')::int = 55
                   from (select public._promessa_entrega_calcular('mcdonalds-guarda', 40.5580, -7.2700,
                                  (select terca_jantar from prova.datas)) as p) x),
  'CARGA: 2 pedidos em curso (2×3) e nenhum estafeta online (+10) = 16, com teto de 15: 30–40 passa a 45–55');
update public.restaurants set busy_until = now() + interval '1 hour', busy_extra_minutes = 10 where id = 'mcdonalds-guarda';
select prova.ok((select (p ->> 'ocupado_min')::numeric = 10 and (p ->> 'de_min')::int = 55 and (p ->> 'ate_min')::int = 65
                   from (select public._promessa_entrega_calcular('mcdonalds-guarda', 40.5580, -7.2700,
                                  (select terca_jantar from prova.datas)) as p) x),
  'CARGA: loja em modo ocupado (+10 min declarados por ela): 55–65');
update public.restaurants set busy_until = null, busy_extra_minutes = 0 where id = 'mcdonalds-guarda';
update public.orders set status = 'cancelled' where id in ('C-1', 'C-2');
update public.drivers set is_online = true;

-- ════════════════════════════════════════════════════════════════════════════
-- 4. A PROMESSA GRAVADA NO PEDIDO (gatilho) E IGUAL EM TODO O LADO
-- ════════════════════════════════════════════════════════════════════════════
select prova.definir('feature_tempos_justos', 'true'::jsonb);

set session authorization authenticator;
set role anon;
select prova.ok((select count(*) from public.promessas_entrega(40.5580, -7.2700)) = 6
            and prova.estado($$select public.promessa_do_pedido('x')$$) = '42501'
            and prova.estado($$select public._promessa_entrega_calcular('loja-dados', 1, 1)$$) = '42501'
            and prova.estado($$select public.garantia_pontualidade_processar()$$) = '42501'
            and prova.estado($$select * from public.pedido_promessas$$) = '42501',
  'visitante sem sessão (anon): vê os tempos das lojas (lista antes do login) e mais nada do bloco (42501)');
set role authenticated;
select set_config('request.jwt.claim.sub', 'a0000000-0000-0000-0000-00000000000a', false);
create temporary table lista as select * from public.promessas_entrega(40.5580, -7.2700);
select prova.ok((select count(*) from lista) = 6, 'com sessão e o interruptor ligado: uma promessa por loja (6 lojas)');
reset role;
reset session authorization;
select set_config('request.jwt.claim.sub', '', false);

insert into public.orders (id, user_id, status, service_type, order_type, restaurant_id, dropoff_lat, dropoff_lng) values
  ('P-1', 'a0000000-0000-0000-0000-00000000000a', 'created', 'restaurant', 'partnerRestaurant', 'loja-dados', 40.5580, -7.2700);
select prova.ok((select (p.de_min, p.ate_min) = (l.de_min, l.ate_min)
                    and p.prometido_ate = p.criado_em + make_interval(mins => p.ate_min)
                    and p.prometido_ate_garantia = p.prometido_ate and p.prometido_ate_mostrado = p.prometido_ate
                   from public.pedido_promessas p join lista l on l.restaurant_id = p.restaurant_id
                  where p.order_id = 'P-1'),
  'GATILHO: o pedido novo fica com a promessa gravada, IGUAL à que a lista mostrou para essa loja e morada');

insert into public.orders (id, user_id, status, service_type, order_type, restaurant_id, scheduled_for, is_partner_store, dropoff_lat, dropoff_lng) values
  ('P-agendado', 'a0000000-0000-0000-0000-00000000000a', 'created', 'restaurant', 'partnerRestaurant', 'loja-dados', now() + interval '1 day', true, 40.5580, -7.2700),
  ('P-levantar', 'a0000000-0000-0000-0000-00000000000a', 'created', 'restaurant', 'takeaway', 'loja-dados', null, true, 40.5580, -7.2700),
  ('P-favor',    'a0000000-0000-0000-0000-00000000000a', 'created', 'errand', 'errand', null, null, false, 40.5580, -7.2700),
  ('P-papelaria','a0000000-0000-0000-0000-00000000000a', 'created', 'restaurant', 'partnerRestaurant', 'papelaria-parc', null, true, 40.5580, -7.2700),
  ('P-super',    'a0000000-0000-0000-0000-00000000000a', 'created', 'storeShopping', 'nonPartnerPurchase', 'super-guarda', null, false, 40.5580, -7.2700);
select prova.ok((select array_agg(order_id order by order_id) from public.pedido_promessas where order_id like 'P-%')
                = array['P-1', 'P-super'],
  'GATILHO: agendado, levantar na loja, favor e loja parceira por marcação não levam promessa; supermercado leva');

-- o gatilho NUNCA faz falhar a criação do pedido
alter table public.pedido_promessas add constraint prova_parte check (order_id <> 'P-erro') not valid;
insert into public.orders (id, user_id, status, service_type, order_type, restaurant_id, dropoff_lat, dropoff_lng) values
  ('P-erro', 'a0000000-0000-0000-0000-00000000000a', 'created', 'restaurant', 'partnerRestaurant', 'loja-dados', 40.5580, -7.2700);
select prova.ok((select count(*) from public.orders where id = 'P-erro') = 1
            and (select count(*) from public.pedido_promessas where order_id = 'P-erro') = 0
            and (select count(*) from public.tempos_justos_erros where onde = 'pedido_promessa_gravar' and ref = 'P-erro') = 1,
  'GATILHO: com um erro ao gravar a promessa, o pedido cria-se na mesma e o erro fica registado');
alter table public.pedido_promessas drop constraint prova_parte;

-- o cliente não forja nem mexe na promessa
set session authorization authenticator;
set role authenticated;
select set_config('request.jwt.claim.sub', 'a0000000-0000-0000-0000-00000000000a', false);
select prova.ok(prova.estado($$update public.pedido_promessas set ate_min = 1 where order_id = 'P-1'$$) = '42501'
            and prova.estado($$insert into public.pedido_promessas (order_id, restaurant_id, de_min, ate_min, prometido_de, prometido_ate, prometido_ate_mostrado, prometido_ate_garantia, fonte) values ('Z', 'loja-dados', 1, 2, now(), now(), now(), now(), 'x')$$) = '42501',
  'o cliente não consegue escrever em pedido_promessas (42501): a promessa é do servidor');
select prova.ok((public.promessa_do_pedido('P-1') ->> 'ate_min')::int = (select ate_min from lista where restaurant_id = 'loja-dados'),
  'o cliente lê a promessa do SEU pedido (promessa_do_pedido)');
select set_config('request.jwt.claim.sub', 'b0000000-0000-0000-0000-00000000000b', false);
select prova.ok(prova.estado($$select public.promessa_do_pedido('P-1')$$) = '42501'
            and (select count(*) from public.pedido_promessas) = 0,
  'outro cliente não lê a promessa de um pedido que não é dele');
reset role;
reset session authorization;
select set_config('request.jwt.claim.sub', '', false);

-- ════════════════════════════════════════════════════════════════════════════
-- 5. "+ MINUTOS" DA LOJA: avisa o cliente; para a garantia só conta até ao teto (+15)
-- ════════════════════════════════════════════════════════════════════════════
update public.orders set status = 'preparing' where id = 'P-1';
create temporary table antes as select * from public.pedido_promessas where order_id = 'P-1';
-- a loja diz que fica pronto 20 min antes do fim prometido: mais a estrada (5,6) ainda chega a horas
update public.orders set ready_at_promised = (select prometido_ate - interval '20 minutes' from antes) where id = 'P-1';
select prova.ok((select adiamentos = 0 and prometido_ate_mostrado = (select prometido_ate from antes)
                   from public.pedido_promessas where order_id = 'P-1')
            and (select count(*) from public.in_app_notifications where kind = 'promessa_entrega_mudou') = 0,
  'ADIAR: hora de pronto que ainda cabe na promessa não mexe em nada nem incomoda o cliente');
-- +: pronto 4 min depois do fim prometido → chegada 9,6 min depois → +10
update public.orders set ready_at_promised = (select prometido_ate + interval '4 minutes' from antes) where id = 'P-1';
select prova.ok((select p.adiado_min_total = 10 and p.adiado_min_garantia = 10
                    and p.prometido_ate_mostrado = a.prometido_ate + interval '10 minutes'
                    and p.prometido_ate_garantia = a.prometido_ate + interval '10 minutes'
                   from public.pedido_promessas p, antes a where p.order_id = 'P-1'),
  'ADIAR: a loja pede mais tempo: o fim mostrado e o da garantia andam +10 min');
-- ++: mais 12 min → chegada 21,6 min depois do fim original → mostrado +25; garantia pára nos +15
update public.orders set ready_at_promised = (select prometido_ate + interval '16 minutes' from antes) where id = 'P-1';
select prova.ok((select p.adiado_min_total = 25 and p.adiado_min_garantia = 15 and p.adiamentos = 2
                    and p.prometido_ate_mostrado = a.prometido_ate + interval '25 minutes'
                    and p.prometido_ate_garantia = a.prometido_ate + interval '15 minutes'
                   from public.pedido_promessas p, antes a where p.order_id = 'P-1'),
  'ADIAR: novo adiamento: o cliente vê +25 min, mas para a garantia o fim só anda até +15 (teto)');
update public.orders set ready_at_promised = (select prometido_ate + interval '60 minutes' from antes) where id = 'P-1';
select prova.ok((select p.adiado_min_garantia = 15 and p.prometido_ate_garantia = a.prometido_ate + interval '15 minutes'
                    and p.adiado_min_total = 70
                   from public.pedido_promessas p, antes a where p.order_id = 'P-1'),
  'ADIAR: a loja não anula a garantia a adiar: mesmo com +70 min mostrados, a garantia conta pelo fim original +15');
update public.orders set ready_at_promised = (select prometido_ate from antes) where id = 'P-1';
select prova.ok((select adiado_min_total = 70 from public.pedido_promessas where order_id = 'P-1'),
  'ADIAR: puxar a hora para trás não encolhe a promessa');
select prova.ok((select count(*) = 3 and bool_and(body like 'O teu pedido deve chegar até às __:__. Obrigado pela paciência.')
                   from public.in_app_notifications
                  where kind = 'promessa_entrega_mudou' and related_id = 'P-1'
                    and user_id = 'a0000000-0000-0000-0000-00000000000a'),
  'ADIAR: o cliente foi avisado das 3 vezes em que a hora andou (sininho; o push sai pela mesma função oficial)');
update public.orders set status = 'cancelled' where id like 'P-%';

-- ════════════════════════════════════════════════════════════════════════════
-- 6. GARANTIA DE PONTUALIDADE
-- ════════════════════════════════════════════════════════════════════════════
-- 6.0 interruptor desligado: não avalia nem escreve nada
select prova.pedido('G-desligado', 'f0000000-0000-0000-0000-00000000000f', 'loja-dados', 16);
select public.garantia_pontualidade_processar() as r \gset
select prova.ok((:'r'::jsonb ->> 'motivo') = 'interruptor_desligado'
            and (select count(*) from public.garantia_pontualidade_pagamentos) = 0
            and (select count(*) from public.bora_tokens) = 0,
  'GARANTIA: interruptor desligado = não paga, não avalia, não escreve');
delete from public.pedido_promessas where order_id = 'G-desligado';
select prova.definir('feature_garantia_pontualidade', 'true'::jsonb);

-- 6.1 desligada sozinha por MENOS DE 85% a horas (7 dias de dados, 10 a horas, 2 atrasados = 83,3%)
insert into public.tempos_justos_corridas (dia_lisboa)
select (now() at time zone 'Europe/Lisbon')::date - i from generate_series(1, 6) i;
select prova.pedido('H-' || i, 'e0000000-0000-0000-0000-00000000000e', 'loja-dados', -5) from generate_series(1, 10) i;
select prova.pedido('L-1', 'a0000000-0000-0000-0000-00000000000a', 'loja-dados', 16);
select prova.pedido('L-2', 'b0000000-0000-0000-0000-00000000000b', 'loja-dados', 16);
select prova.ok((select (e ->> 'ativa')::boolean = false and e ->> 'motivo' = 'abaixo_da_percentagem'
                    and (e ->> 'dias_dados')::int = 7 and (e ->> 'pedidos_7d')::int = 12 and (e ->> 'pct_a_horas')::numeric = 83.3
                   from (select public._garantia_pontualidade_estado() as e) x),
  'GARANTIA: 7 dias de dados mas só 83,3% a horas (10 de 12): desligada sozinha, motivo "abaixo_da_percentagem"');
select public.garantia_pontualidade_processar() as r \gset
select prova.ok((:'r'::jsonb ->> 'pagos')::int = 0
            and (select count(*) = 2 and bool_and(estado = 'garantia_desligada' and tokens = 0
                                                  and detalhe ->> 'motivo_desligada' = 'abaixo_da_percentagem')
                   from public.garantia_pontualidade_pagamentos where order_id in ('L-1', 'L-2'))
            and (select count(*) from public.bora_tokens) = 0,
  'GARANTIA: com menos de 85% NÃO paga; os 2 atrasados ficam registados como "garantia_desligada"');

-- 6.2 desligada sozinha por FALTA DE 7 DIAS de dados (a percentagem já está boa)
select prova.pedido('H-' || i, 'e0000000-0000-0000-0000-00000000000e', 'loja-dados', -5) from generate_series(11, 200) i;
create temporary table corridas_guardadas as select * from public.tempos_justos_corridas;
delete from public.tempos_justos_corridas where dia_lisboa < (now() at time zone 'Europe/Lisbon')::date - 2;
select prova.pedido('L-3', 'c0000000-0000-0000-0000-00000000000c', 'loja-dados', 16);
select prova.ok((select (e ->> 'ativa')::boolean = false and e ->> 'motivo' = 'faltam_dias_de_dados'
                    and (e ->> 'dias_dados')::int = 3 and (e ->> 'pct_a_horas')::numeric >= 85
                   from (select public._garantia_pontualidade_estado() as e) x),
  'GARANTIA: 98% a horas mas só 3 dias de dados: desligada sozinha, motivo "faltam_dias_de_dados"');
select public.garantia_pontualidade_processar() as r \gset
select prova.ok((:'r'::jsonb ->> 'pagos')::int = 0
            and (select estado = 'garantia_desligada' and detalhe ->> 'motivo_desligada' = 'faltam_dias_de_dados'
                   from public.garantia_pontualidade_pagamentos where order_id = 'L-3')
            and (select count(*) from public.bora_tokens) = 0,
  'GARANTIA: sem 7 dias de dados NÃO paga');
insert into public.tempos_justos_corridas (correu_em, dia_lisboa, pedidos, lojas, linhas)
select correu_em, dia_lisboa, pedidos, lojas, linhas from corridas_guardadas g
 where not exists (select 1 from public.tempos_justos_corridas c where c.dia_lisboa = g.dia_lisboa);
select prova.ok((select (e ->> 'ativa')::boolean and e ->> 'motivo' is null
                   from (select public._garantia_pontualidade_estado() as e) x),
  'GARANTIA: com 7 dias de dados e mais de 85% a horas fica ATIVA');

-- 6.3 a horas e 10 min depois do fim: não paga (nem fica linha)
select prova.pedido('G-a-horas', 'a0000000-0000-0000-0000-00000000000a', 'loja-dados', -3);
select prova.pedido('G-10min',   'a0000000-0000-0000-0000-00000000000a', 'loja-dados', 10);
select prova.pedido('G-15min',   'a0000000-0000-0000-0000-00000000000a', 'loja-dados', 15);
select public.garantia_pontualidade_processar() as r \gset
select prova.ok((:'r'::jsonb ->> 'vistos')::int = 0
            and (select count(*) from public.garantia_pontualidade_pagamentos
                  where order_id in ('G-a-horas', 'G-10min', 'G-15min')) = 0
            and (select count(*) from public.bora_tokens) = 0,
  'GARANTIA: a horas, 10 min e 15 min certos depois do fim: NÃO paga');

-- 6.4 16 min depois do fim: paga 200 tokens, UMA vez
select prova.pedido('G-16min', 'a0000000-0000-0000-0000-00000000000a', 'loja-dados', 16);
select public.garantia_pontualidade_processar() as r \gset
select prova.ok((:'r'::jsonb ->> 'pagos')::int = 1
            and (select estado = 'pago' and tokens = 200 and atraso_min = 16.0 and token_id is not null
                   from public.garantia_pontualidade_pagamentos where order_id = 'G-16min'),
  'GARANTIA: 16 min depois do fim do intervalo: PAGA 200 tokens');
select prova.ok((select count(*) = 1 and min(amount) = 200 and min(role) = 'client'
                    and min(source_order_id) = 'garantia-pontualidade-G-16min'
                    and min(expires_at) between now() + interval '59 days' and now() + interval '61 days'
                    and bool_and(not is_used)
                   from public.bora_tokens where user_id = 'a0000000-0000-0000-0000-00000000000a'),
  'GARANTIA: os tokens entraram pela função oficial add_tokens: 200, do cliente, validade de 60 dias, chave do pedido');
select prova.ok((select count(*) = 1 and min(title) = 'Chegámos atrasados. Desculpa!'
                    and min(body) = 'O teu pedido chegou depois da hora prometida. Pusemos 200 tokens (1,00 €) na tua conta para usares no próximo pedido.'
                   from public.in_app_notifications where kind = 'garantia_pontualidade' and related_id = 'G-16min'),
  'GARANTIA: o cliente recebe o aviso simpático (sininho e push pela função oficial de aviso do pedido)');
select public.garantia_pontualidade_processar() as r \gset
select public.garantia_pontualidade_processar() as r2 \gset
select prova.ok((:'r'::jsonb ->> 'pagos')::int = 0
            and (:'r2'::jsonb ->> 'vistos')::int = 0
            and (select count(*) from public.bora_tokens) = 1,
  'GARANTIA: o cron repete (2 vezes): não paga outra vez');
update public.orders set status = 'onTheWay' where id = 'G-16min';
update public.orders set status = 'delivered', delivered_at = now() - interval '12 minutes' where id = 'G-16min';
select public.garantia_pontualidade_processar() as r \gset
select prova.ok((:'r'::jsonb ->> 'pagos')::int = 0
            and (select count(*) from public.garantia_pontualidade_pagamentos where order_id = 'G-16min') = 1
            and (select count(*) from public.bora_tokens) = 1,
  'GARANTIA: o pedido volta a "entregue" segunda vez: continua com UM pagamento só');
select coalesce(public.add_tokens('a0000000-0000-0000-0000-00000000000a', 'client', 200, 'garantia-pontualidade-G-16min')::text, 'NADA') as repetido \gset
select prova.ok(:'repetido' = 'NADA'
            and (select count(*) from public.bora_tokens) = 1,
  'GARANTIA: mesmo chamando a função oficial outra vez com a chave do pedido, ela não dá tokens (índice único)');

-- 6.5 segundo atraso do mesmo cliente no mesmo dia: não paga
select prova.pedido('G-16min-b', 'a0000000-0000-0000-0000-00000000000a', 'loja-rapida', 40);
select public.garantia_pontualidade_processar() as r \gset
select prova.ok((:'r'::jsonb ->> 'pagos')::int = 0
            and (select estado = 'limite_diario' and tokens = 0 from public.garantia_pontualidade_pagamentos where order_id = 'G-16min-b')
            and (select count(*) from public.bora_tokens) = 1,
  'GARANTIA: segundo atraso do mesmo cliente no mesmo dia: NÃO paga ("limite_diario")');
select prova.ok(prova.estado($$insert into public.garantia_pontualidade_pagamentos (order_id, user_id, dia_lisboa, estado, tokens, atraso_min)
                               select 'forjado', user_id, dia_lisboa, 'pago', 200, 20 from public.garantia_pontualidade_pagamentos where order_id = 'G-16min'$$) = '23505',
  'GARANTIA: a regra "uma por dia por cliente" está na própria tabela (índice único: 23505)');

-- 6.6 agendado, teste, demonstração e culpa do cliente: não pagam
insert into public.orders (id, created_at, user_id, status, service_type, order_type, restaurant_id, scheduled_for, delivered_at, dropoff_lat, dropoff_lng)
values ('G-agendado', now() - interval '3 hours', 'b0000000-0000-0000-0000-00000000000b', 'delivered', 'restaurant', 'partnerRestaurant',
        'loja-dados', now() - interval '1 hour', now() - interval '30 minutes', 40.5580, -7.2700);
select prova.ok((select count(*) from public.pedido_promessas where order_id = 'G-agendado') = 0,
  'GARANTIA: pedido agendado nem promessa tem (logo nunca entra na garantia)');
-- mesmo que alguém lhe pusesse uma promessa à mão, a garantia recusava
insert into public.pedido_promessas (order_id, restaurant_id, user_id, de_min, ate_min, prometido_de, prometido_ate, prometido_ate_mostrado, prometido_ate_garantia, fonte)
values ('G-agendado', 'loja-dados', 'b0000000-0000-0000-0000-00000000000b', 30, 40, now() - interval '3 hours',
        now() - interval '2 hours', now() - interval '2 hours', now() - interval '2 hours', 'prova');
select prova.pedido('G-teste', 'b0000000-0000-0000-0000-00000000000b', 'loja-dados', 30, true);
select prova.pedido('G-demo',  '10000000-0000-0000-0000-000000000001', 'loja-dados', 30);
select prova.pedido('G-culpa', 'b0000000-0000-0000-0000-00000000000b', 'loja-dados', 30);
insert into public.complaints (reporter_id, reporter_role, category, subject, body, related_order_id)
values ('70000000-0000-0000-0000-000000000007', 'driver', 'order_issue', 'Estafeta: A morada está errada',
        'Motivo: A morada está errada (morada_errada)', 'G-culpa');
select public.garantia_pontualidade_processar() as r \gset
select prova.ok((:'r'::jsonb ->> 'pagos')::int = 0
            and (select array_agg(order_id || '=' || estado order by order_id) from public.garantia_pontualidade_pagamentos
                  where order_id in ('G-agendado', 'G-teste', 'G-demo', 'G-culpa'))
                = array['G-agendado=agendado', 'G-culpa=culpa_cliente', 'G-demo=demo', 'G-teste=teste']
            and (select count(*) from public.bora_tokens) = 1,
  'GARANTIA: agendado, pedido de teste, conta de demonstração e atraso por culpa do cliente (morada errada): NÃO pagam');
select prova.pedido('G-bruno', 'b0000000-0000-0000-0000-00000000000b', 'loja-dados', 20);
select public.garantia_pontualidade_processar() as r \gset
select prova.ok((:'r'::jsonb ->> 'pagos')::int = 1
            and (select estado = 'pago' from public.garantia_pontualidade_pagamentos where order_id = 'G-bruno')
            and (select coalesce(sum(amount), 0) from public.bora_tokens) = 400,
  'GARANTIA: outro cliente, atraso verdadeiro: paga (as recusas de antes não lhe gastaram o dia)');

-- 6.7 teto mensal atingido: não paga e regista
select prova.definir('garantia_pontualidade_teto_mensal_tokens', '500'::jsonb);
select prova.pedido('G-teto-1', 'c0000000-0000-0000-0000-00000000000c', 'loja-dados', 20);
select prova.pedido('G-teto-2', 'd0000000-0000-0000-0000-00000000000d', 'loja-dados', 20);
select public.garantia_pontualidade_processar() as r \gset
select prova.ok((:'r'::jsonb ->> 'pagos')::int = 0
            and (select count(*) = 2 and bool_and(estado = 'teto_mensal' and tokens = 0)
                   from public.garantia_pontualidade_pagamentos where order_id in ('G-teto-1', 'G-teto-2'))
            and (select coalesce(sum(amount), 0) from public.bora_tokens) = 400,
  'GARANTIA: teto do mês em 500 tokens e já pagos 400: o próximo (200) passava do teto, NÃO paga ("teto_mensal")');
select prova.ok((select count(*) = 1 and min(summary) like 'Garantia de pontualidade: teto do mês atingido (400 de 500 tokens)%'
                   from public.admin_notifications where event_type = 'garantia_pontualidade_teto'),
  'GARANTIA: "teto atingido" fica registado no painel, UM aviso por mês (e não um por pedido)');
select prova.ok((select (e ->> 'teto_atingido')::boolean and (e ->> 'mes_tokens')::int = 400 and (e ->> 'mes_euros')::numeric = 2.00
                    and (e ->> 'teto_euros')::numeric = 2.50
                   from (select public._garantia_pontualidade_estado() as e) x),
  'GARANTIA: o painel vê o custo do mês (400 tokens = 2,00 €) e o teto (2,50 €)');
select prova.definir('garantia_pontualidade_teto_mensal_tokens', '12000'::jsonb);
select prova.pedido('G-eva', 'e0000000-0000-0000-0000-00000000000e', 'loja-dados', 20);
select public.garantia_pontualidade_processar() as r \gset
select prova.ok((:'r'::jsonb ->> 'pagos')::int = 1
            and (select estado from public.garantia_pontualidade_pagamentos where order_id = 'G-teto-1') = 'teto_mensal',
  'GARANTIA: com o teto de volta a 12 000 volta a pagar os novos; os recusados pelo teto não são pagos depois');

-- 6.8 adiamentos da loja contra a garantia: +30 min pedidos, só +15 contam
select prova.pedido('G-adiado', 'f0000000-0000-0000-0000-00000000000f', 'loja-dados', 16);
update public.pedido_promessas
   set prometido_ate_mostrado = prometido_ate + interval '30 minutes',
       prometido_ate_garantia = prometido_ate + interval '15 minutes',
       adiado_min_total = 30, adiado_min_garantia = 15
 where order_id = 'G-adiado';
select public.garantia_pontualidade_processar() as r \gset
select prova.ok((:'r'::jsonb ->> 'pagos')::int = 0
            and (select count(*) from public.garantia_pontualidade_pagamentos where order_id = 'G-adiado') = 0,
  'GARANTIA: com +15 min aceites pela garantia, 16 min depois do fim ORIGINAL ainda não é atraso (só 1 min)');
update public.pedido_promessas
   set prometido_ate = prometido_ate - interval '16 minutes',
       prometido_ate_mostrado = prometido_ate_mostrado - interval '16 minutes',
       prometido_ate_garantia = prometido_ate_garantia - interval '16 minutes'
 where order_id = 'G-adiado';
select public.garantia_pontualidade_processar() as r \gset
select prova.ok((:'r'::jsonb ->> 'pagos')::int = 1
            and (select estado = 'pago' and atraso_min = 17.0 from public.garantia_pontualidade_pagamentos where order_id = 'G-adiado'),
  'GARANTIA: 32 min depois do fim original (17 depois do fim +15): paga, mesmo com a loja a mostrar +30');

-- 6.8b DE FÁBRICA (tempos_justos_hora_marcada_min = 0) a loja NUNCA tira um pedido da garantia a
--      adiar, por muito que adie (adendo 3, ponto 6: "senão a loja anulava a garantia a adiar")
select prova.ok((select value = '0'::jsonb from public.platform_settings where key = 'tempos_justos_hora_marcada_min'),
  'HORA MARCADA: a definição nasce a 0 (a loja nunca tira um pedido da garantia a adiar)');
insert into public.orders (id, user_id, status, service_type, order_type, restaurant_id, dropoff_lat, dropoff_lng) values
  ('G-loja-adia', 'c0000000-0000-0000-0000-00000000000c', 'preparing', 'restaurant', 'partnerRestaurant', 'loja-dados', 40.5580, -7.2700);
update public.orders
   set ready_at_promised = (select prometido_ate + interval '3 hours' from public.pedido_promessas where order_id = 'G-loja-adia')
 where id = 'G-loja-adia';
select prova.ok((select not hora_marcada_loja and adiado_min_garantia = 15
                    and prometido_ate_garantia = prometido_ate + interval '15 minutes'
                    and prometido_ate_mostrado >= prometido_ate + interval '3 hours'
                   from public.pedido_promessas where order_id = 'G-loja-adia'),
  'HORA MARCADA: de fábrica, a loja adia 3 horas: o cliente vê a hora nova, mas a garantia continua a contar pelo fim original +15');
update public.pedido_promessas
   set prometido_ate = now() - interval '5 hours', prometido_ate_mostrado = now() - interval '2 hours',
       prometido_ate_garantia = now() - interval '5 hours' + interval '15 minutes'
 where order_id = 'G-loja-adia';
update public.orders set status = 'delivered', delivered_at = now() - interval '30 minutes' where id = 'G-loja-adia';
select public.garantia_pontualidade_processar() as r \gset
select prova.ok((:'r'::jsonb ->> 'pagos')::int = 1
            and (select estado = 'pago' and tokens = 200 from public.garantia_pontualidade_pagamentos where order_id = 'G-loja-adia'),
  'HORA MARCADA: de fábrica, a loja que adiou 3 horas NÃO anulou a garantia: o cliente recebe os 200 tokens');

-- 6.8c OPÇÃO DO DONO: com a definição em 60, o "pronto" marcado para mais de 1 h depois do fim
--      prometido ("Fica pronto às …") conta como encomenda com hora marcada e nunca paga
select prova.definir('tempos_justos_hora_marcada_min', '60'::jsonb);
insert into public.orders (id, user_id, status, service_type, order_type, restaurant_id, dropoff_lat, dropoff_lng) values
  ('G-marcada', 'd0000000-0000-0000-0000-00000000000d', 'preparing', 'restaurant', 'partnerRestaurant', 'loja-dados', 40.5580, -7.2700);
update public.orders
   set ready_at_promised = (select prometido_ate + interval '3 hours' from public.pedido_promessas where order_id = 'G-marcada')
 where id = 'G-marcada';
select prova.ok((select hora_marcada_loja and adiado_min_garantia = 15 from public.pedido_promessas where order_id = 'G-marcada')
            and (select not hora_marcada_loja from public.pedido_promessas where order_id = 'P-1'),
  'HORA MARCADA (definição em 60): pronto para mais de 1 h depois do fim prometido fica marcado como hora marcada pela loja');
update public.pedido_promessas
   set prometido_ate = now() - interval '5 hours', prometido_ate_mostrado = now() - interval '2 hours',
       prometido_ate_garantia = now() - interval '4 hours'
 where order_id = 'G-marcada';
update public.orders set status = 'delivered', delivered_at = now() - interval '30 minutes' where id = 'G-marcada';
select public.garantia_pontualidade_processar() as r \gset
select prova.ok((:'r'::jsonb ->> 'pagos')::int = 0
            and (select estado = 'agendado' and tokens = 0 from public.garantia_pontualidade_pagamentos where order_id = 'G-marcada'),
  'HORA MARCADA (definição em 60): mesmo entregue horas depois do fim original, NÃO paga (fica "agendado")');
select prova.definir('tempos_justos_hora_marcada_min', '0'::jsonb);

-- 6.9 valores mal postos no painel não passam dos limites do servidor
select prova.definir('garantia_pontualidade_tokens', '999999'::jsonb);
select prova.ok((public._garantia_pontualidade_estado() ->> 'tokens_por_pedido')::int = 1000,
  'GARANTIA: alguém põe 999 999 tokens por pedido no painel: o servidor nunca dá mais de 1000');
select prova.definir('garantia_pontualidade_tokens', '"abc"'::jsonb);
select prova.ok((public._garantia_pontualidade_estado() ->> 'tokens_por_pedido')::int = 200,
  'GARANTIA: valor mal escrito no painel: vale o padrão (200)');
select prova.definir('garantia_pontualidade_tokens', '200'::jsonb);

-- 6.10 contas finais
select prova.ok((select count(*) = 5 and sum(amount) = 1000 from public.bora_tokens)
            and (select count(*) = 5 and sum(tokens) = 1000 from public.garantia_pontualidade_pagamentos where estado = 'pago')
            and (select count(*) from public.garantia_pontualidade_pagamentos p
                  where p.estado = 'pago' and not exists (select 1 from public.bora_tokens b where b.id = p.token_id)) = 0,
  'CONTAS: 5 pagamentos = 5 linhas de tokens = 1000 tokens (5 €); cada pagamento aponta para a sua linha de tokens');
select prova.ok((select count(*) from public.tempos_justos_erros where onde like 'garantia%') = 0,
  'CONTAS: nenhum erro registado pela garantia durante a prova');

-- ════════════════════════════════════════════════════════════════════════════
-- 7. QUEM PODE O QUÊ
-- ════════════════════════════════════════════════════════════════════════════
set session authorization authenticator;
set role authenticated;
select set_config('request.jwt.claim.sub', 'a0000000-0000-0000-0000-00000000000a', false);
select prova.ok(prova.estado($$select public.garantia_pontualidade_processar()$$) = '42501'
            and prova.estado($$select public.tempos_justos_recalcular()$$) = '42501'
            and prova.estado($$select public.admin_tempos_justos_painel()$$) = '42501'
            and prova.estado($$select public.admin_tempos_justos_referencia_apagar(1)$$) = '42501',
  'cliente normal não corre a garantia, nem o robô, nem o painel (42501)');
select prova.ok(prova.estado($$select public.add_tokens(auth.uid(), 'client', 200, 'x')$$) = '42501'
            and prova.estado($$select public._promessa_entrega_calcular('loja-dados', 1, 1)$$) = '42501'
            and prova.estado($$select public._garantia_pontualidade_estado()$$) = '42501',
  'cliente normal não chama as funções de dentro (add_tokens, cálculo, estado): 42501');
select prova.ok(prova.estado($$insert into public.garantia_pontualidade_pagamentos (order_id, user_id, dia_lisboa, estado, tokens, atraso_min) values ('z', auth.uid(), current_date, 'pago', 200, 99)$$) = '42501'
            and prova.estado($$update public.tempos_justos_referencias set de_min = 5$$) = '42501'
            and prova.estado($$delete from public.tempos_justos_lojas$$) = '42501',
  'cliente normal não escreve em nenhuma tabela do bloco (42501)');
select prova.ok((select count(*) = 1 and min(order_id) = 'G-16min' from public.garantia_pontualidade_pagamentos),
  'o cliente só vê a SUA compensação paga (não vê as dos outros nem as recusadas)');
select prova.ok((public.promessa_do_pedido('G-16min') ->> 'compensado_tokens')::int = 200,
  'a página do pedido sabe que este pedido foi compensado com 200 tokens');
select prova.ok((select count(*) from public.tempos_justos_lojas) = 0
            and (select count(*) from public.tempos_justos_referencias) = 0,
  'cliente normal não lê os tempos das lojas nem as referências (só o admin)');
select set_config('request.jwt.claim.sub', '40000000-0000-0000-0000-000000000004', false);
select prova.ok((select jsonb_array_length(p -> 'lojas') = 8 and jsonb_array_length(p -> 'referencias') = 7
                    and jsonb_array_length(p -> 'promessas_agora') = 6
                    and (p -> 'estado' ->> 'ativa')::boolean
                    and (p -> 'estado' ->> 'mes_tokens')::int = 1000
                    and (select count(*) from jsonb_array_elements(p -> 'compensados') c where c ->> 'estado' = 'pago') = 5
                    and (select count(*) from jsonb_array_elements(p -> 'compensados') c where c ->> 'estado' = 'teto_mensal') = 2
                   from (select public.admin_tempos_justos_painel() as p) x),
  'ADMIN: o painel traz a tabela por loja/dia/faixa, as referências, as promessas de agora, o estado, o custo do mês e a lista dos pedidos');
reset role;
reset session authorization;
select set_config('request.jwt.claim.sub', '', false);

-- ════════════════════════════════════════════════════════════════════════════
-- 8. EXEMPLO PARA LER: o que cada loja promete num sábado ao jantar, cliente a 2 km
-- ════════════════════════════════════════════════════════════════════════════
select 'EXEMPLO sábado ao jantar · ' || r.name || ': ' || (p ->> 'de_min') || '–' || (p ->> 'ate_min') || ' min (' || (p ->> 'fonte')
       || case when (p ->> 'cadeia_fds')::boolean then ', mínimo das cadeias ao fim de semana' else '' end || ')'
  from public.restaurants r
  cross join lateral (select public._promessa_entrega_calcular(r.id, 40.5580, -7.2700,
                               (select sabado_jantar from prova.datas), null, false) as p) c
 order by r.name;

set session authorization authenticator;
set role authenticated;
select set_config('request.jwt.claim.sub', '40000000-0000-0000-0000-000000000004', false);
select prova.ok((public.tempos_justos_recalcular() ->> 'ok')::boolean, 'ADMIN: pode mandar recalcular os tempos à mão');
reset role;
reset session authorization;

set role none;
select set_config('request.jwt.claim.sub', '', false);

-- ════════════════════════════════════════════════════════════════════════════
-- 9. CORREÇÕES DA REVISÃO DE DINHEIRO (06/12/2026, e2e_log 23472 e 23740)
-- ════════════════════════════════════════════════════════════════════════════
insert into auth.users (id, email, raw_app_meta_data) values
  ('11000000-0000-0000-0000-000000000011', 'gil@x.pt', '{}'),
  ('12000000-0000-0000-0000-000000000012', 'helena@x.pt', '{}'),
  ('13000000-0000-0000-0000-000000000013', 'ines@x.pt', '{}');

-- 9.1 NOTA 2 · o relógio da promessa conta desde o PAGAMENTO CONFIRMADO (MB WAY), não da criação
insert into public.orders (id, created_at, user_id, status, service_type, order_type, restaurant_id,
                           payment_method, payment_status, dropoff_lat, dropoff_lng) values
  ('M-mbway',  now() - interval '10 minutes', '11000000-0000-0000-0000-000000000011', 'created', 'restaurant', 'partnerRestaurant', 'loja-dados', 'mbway', 'pending', 40.5580, -7.2700),
  ('M-falhou', now() - interval '10 minutes', '11000000-0000-0000-0000-000000000011', 'created', 'restaurant', 'partnerRestaurant', 'loja-dados', 'mbway', 'pending', 40.5580, -7.2700),
  ('M-cash',   now() - interval '10 minutes', '11000000-0000-0000-0000-000000000011', 'created', 'restaurant', 'partnerRestaurant', 'loja-dados', 'cash',  'pending', 40.5580, -7.2700),
  ('M-card',   now() - interval '10 minutes', '11000000-0000-0000-0000-000000000011', 'created', 'restaurant', 'partnerRestaurant', 'loja-dados', 'card',  'paid',    40.5580, -7.2700);
select prova.ok((select count(*) from public.pedido_promessas where order_id in ('M-mbway', 'M-falhou')) = 0
            and (select bool_and(relogio_origem = 'criacao' and criado_em > now() - interval '1 minute') and count(*) = 2
                   from public.pedido_promessas where order_id in ('M-cash', 'M-card')),
  'RELÓGIO: MB WAY por aprovar NÃO tem promessa ainda; dinheiro e cartão já pago têm-na desde a criação');
update public.orders set payment_status = 'paid' where id = 'M-mbway';
update public.orders set payment_status = 'failed', status = 'cancelled' where id = 'M-falhou';
select prova.ok((select relogio_origem = 'pagamento'
                    and criado_em > o.created_at + interval '9 minutes'
                    and prometido_ate = criado_em + make_interval(mins => ate_min)
                   from public.pedido_promessas p join public.orders o on o.id = p.order_id where p.order_id = 'M-mbway')
            and (select count(*) from public.pedido_promessas where order_id = 'M-falhou') = 0,
  'RELÓGIO: o MB WAY aprovado 10 min depois de criado ganha a promessa NESSE momento (os 10 min de espera não contam); o que falhou nunca a ganha');
create temporary table cash_antes as select criado_em from public.pedido_promessas where order_id = 'M-cash';
update public.orders set payment_status = 'paid' where id = 'M-cash';
select prova.ok((select p.criado_em = a.criado_em and p.relogio_origem = 'criacao'
                   from public.pedido_promessas p, cash_antes a where p.order_id = 'M-cash'),
  'RELÓGIO: dinheiro que passa a "pago" não mexe na promessa (o relógio continua na criação)');
-- o gatilho do pagamento NUNCA faz falhar a confirmação do pagamento
insert into public.orders (id, user_id, status, service_type, order_type, restaurant_id, payment_method, payment_status, dropoff_lat, dropoff_lng)
values ('M-erro', '11000000-0000-0000-0000-000000000011', 'created', 'restaurant', 'partnerRestaurant', 'loja-dados', 'mbway', 'pending', 40.5580, -7.2700);
alter table public.pedido_promessas add constraint prova_parte check (order_id <> 'M-erro') not valid;
update public.orders set payment_status = 'paid' where id = 'M-erro';
select prova.ok((select payment_status from public.orders where id = 'M-erro') = 'paid'
            and (select count(*) from public.tempos_justos_erros where onde = 'pedido_promessa_pago' and ref = 'M-erro') = 1,
  'RELÓGIO: com um erro ao gravar a promessa no pagamento, o pagamento fica confirmado na mesma e o erro fica registado');
alter table public.pedido_promessas drop constraint prova_parte;
-- o robô mede do mesmo sítio: o pedido MB WAY entregue 30 min depois do pagamento conta 30, não 40
update public.orders set status = 'delivered',
       delivered_at = (select criado_em + interval '30 minutes' from public.pedido_promessas where order_id = 'M-mbway')
 where id = 'M-mbway';
select prova.ok((select total_min = 30.0 from public._tempos_justos_pedidos(90) where order_id = 'M-mbway'),
  'RELÓGIO: o robô mede o MB WAY desde o pagamento (30 min), não desde a criação (40 min): a promessa e a medição contam igual');
update public.orders set status = 'cancelled' where id in ('M-cash', 'M-card', 'M-erro');

-- 9.2 NOTA 3 · o teto do mês conta pelo mês de Lisboa em que o token é DADO
select prova.ok((select count(*) > 0 and bool_and(mes_pago = (date_trunc('month', now() at time zone 'Europe/Lisbon'))::date)
                   from public.garantia_pontualidade_pagamentos),
  'TETO DO MÊS: cada decisão fica com o mês de Lisboa em que foi tomada (mes_pago = este mês)');
-- um pagamento do mês PASSADO (mes_pago) cuja entrega até foi registada hoje não gasta o teto deste mês
insert into public.garantia_pontualidade_pagamentos (order_id, user_id, dia_lisboa, mes_pago, estado, tokens, atraso_min)
values ('mes-passado', null, (now() at time zone 'Europe/Lisbon')::date,
        (date_trunc('month', now() at time zone 'Europe/Lisbon') - interval '1 month')::date, 'pago', 50000, 20);
select prova.definir('garantia_pontualidade_teto_mensal_tokens', to_jsonb((select sum(tokens) + 200 from public.garantia_pontualidade_pagamentos
                                                                            where estado = 'pago' and order_id <> 'mes-passado')));
select prova.pedido('T-gil', '11000000-0000-0000-0000-000000000011', 'loja-dados', 20);
select public.garantia_pontualidade_processar() as r \gset
select prova.ok((:'r'::jsonb ->> 'pagos')::int = 1
            and (select estado = 'pago' from public.garantia_pontualidade_pagamentos where order_id = 'T-gil'),
  'TETO DO MÊS: 50 000 tokens pagos no mês PASSADO (mesmo com entrega no dia de hoje) não contam: com espaço para 200 neste mês, paga');
-- e um pagamento dado ESTE mês por uma entrega do mês passado conta para este mês
insert into public.garantia_pontualidade_pagamentos (order_id, user_id, dia_lisboa, mes_pago, estado, tokens, atraso_min)
values ('entrega-mes-passado', null, (date_trunc('month', now() at time zone 'Europe/Lisbon') - interval '1 day')::date,
        (date_trunc('month', now() at time zone 'Europe/Lisbon'))::date, 'pago', 200, 20);
select prova.definir('garantia_pontualidade_teto_mensal_tokens', to_jsonb((select sum(tokens) + 199 from public.garantia_pontualidade_pagamentos
                                                                            where estado = 'pago' and order_id <> 'mes-passado')));
select prova.pedido('T-helena', '12000000-0000-0000-0000-000000000012', 'loja-dados', 20);
select public.garantia_pontualidade_processar() as r \gset
select prova.ok((:'r'::jsonb ->> 'pagos')::int = 0
            and (select estado = 'teto_mensal' from public.garantia_pontualidade_pagamentos where order_id = 'T-helena')
            and (public._garantia_pontualidade_estado() ->> 'mes_tokens')::int
                = (select sum(tokens) from public.garantia_pontualidade_pagamentos where estado = 'pago' and order_id <> 'mes-passado'),
  'TETO DO MÊS: os 200 tokens dados ESTE mês por uma entrega do último dia do mês passado contam para ESTE mês (teto cheio: não paga); o painel soma igual');
select prova.ok((select count(*) = 1 and min(entity_id) = to_char(now() at time zone 'Europe/Lisbon', 'YYYY-MM')
                   from public.admin_notifications where event_type = 'garantia_pontualidade_teto'),
  'TETO DO MÊS: o aviso "teto atingido" é o do mês em que se paga, e continua UM só');
delete from public.garantia_pontualidade_pagamentos where order_id in ('mes-passado', 'entrega-mes-passado');
select prova.definir('garantia_pontualidade_teto_mensal_tokens', '12000'::jsonb);

-- 9.3 NOTA 1 · fecho do contabilista: os tokens da garantia têm categoria própria
select prova.ok((select (length(d) - length(replace(d, 'garantia-pontualidade-', ''))) / length('garantia-pontualidade-') = 1
                   from (select pg_get_functiondef('public.fecho_contabilista_extras(integer,integer)'::regprocedure) d) x),
  'FECHO: a PROPOSTA (aplicada 2 vezes) acrescentou a linha da garantia UMA vez ao fecho do contabilista');
select public.add_tokens('13000000-0000-0000-0000-000000000013', 'client', 10, 'origem-desconhecida-x') is not null as ok_outro \gset
select public.fecho_contabilista_extras(extract(year from now() at time zone 'Europe/Lisbon')::int,
                                        extract(month from now() at time zone 'Europe/Lisbon')::int) -> 'tokens_oferecidos' as f \gset
select prova.ok(:'ok_outro'
            and (select (o ->> 'tokens')::int = (select sum(amount) from public.bora_tokens where source_order_id like 'garantia-pontualidade-%')
                        and (o ->> 'valor')::numeric = (select sum(amount) * 0.005 from public.bora_tokens where source_order_id like 'garantia-pontualidade-%')
                   from jsonb_array_elements(:'f'::jsonb -> 'por_origem') o where o ->> 'origem' = 'garantia_pontualidade')
            and (select (o ->> 'tokens')::int = 10 from jsonb_array_elements(:'f'::jsonb -> 'por_origem') o where o ->> 'origem' = 'outros'),
  'FECHO: os tokens da garantia aparecem em "garantia_pontualidade" (tokens e euros certos) e "outros" fica só com o que é mesmo outro');

-- 9.4 NOTA 6 · "+ minutos" da loja: UM aviso só
insert into public.orders (id, user_id, status, service_type, order_type, restaurant_id, dropoff_lat, dropoff_lng) values
  ('A-mais', '13000000-0000-0000-0000-000000000013', 'preparing', 'restaurant', 'partnerRestaurant', 'loja-dados', 40.5580, -7.2700),
  ('A-hora', '13000000-0000-0000-0000-000000000013', 'preparing', 'restaurant', 'partnerRestaurant', 'loja-dados', 40.5580, -7.2700);
-- partner_mais_tempo (produção): UPDATE de ready_at_promised e, a seguir, na MESMA transação, o
-- aviso 'pedido_hora_mudou' ao cliente pela função oficial. Aqui fazem-se os mesmos dois passos.
begin;
update public.orders set ready_at_promised = (select prometido_ate + interval '10 minutes' from public.pedido_promessas where order_id = 'A-mais')
 where id = 'A-mais';
select public._pedido_avisar_cliente('A-mais', 'pedido_hora_mudou', 'O restaurante precisa de mais um pouco',
                                     'O seu pedido fica pronto por volta das 20:00.');
commit;
select prova.ok((select count(*) = 1 and min(kind) = 'pedido_hora_mudou' from public.in_app_notifications where related_id = 'A-mais')
            and (select adiado_min_total > 0 from public.pedido_promessas where order_id = 'A-mais'),
  'AVISO: "+ minutos" da loja: a promessa anda, mas o cliente recebe UM aviso só (o da loja), não dois');
-- partner_set_ready_at num restaurante não avisa: aí a promessa avisa, uma vez, mesmo com dois UPDATE seguidos
begin;
update public.orders set ready_at_promised = (select prometido_ate + interval '10 minutes' from public.pedido_promessas where order_id = 'A-hora')
 where id = 'A-hora';
update public.orders set ready_at_promised = (select prometido_ate + interval '20 minutes' from public.pedido_promessas where order_id = 'A-hora')
 where id = 'A-hora';
commit;
select prova.ok((select count(*) = 1 and min(kind) = 'promessa_entrega_mudou'
                    and min(body) = 'O teu pedido deve chegar até às '
                                    || (select to_char(prometido_ate_mostrado at time zone 'Europe/Lisbon', 'HH24:MI') from public.pedido_promessas where order_id = 'A-hora')
                                    || '. Obrigado pela paciência.'
                   from public.in_app_notifications where related_id = 'A-hora'),
  'AVISO: a loja muda a hora sem avisar (2 vezes na mesma transação): o cliente recebe UM aviso, com a hora final');
-- o aviso, que corre no fim da transação, nunca faz falhar a mudança de hora da loja
begin;
alter table public.in_app_notifications rename to in_app_notifications_fora;
update public.orders set ready_at_promised = (select prometido_ate + interval '40 minutes' from public.pedido_promessas where order_id = 'A-hora')
 where id = 'A-hora';
commit;
alter table public.in_app_notifications_fora rename to in_app_notifications;
select prova.ok((select ready_at_promised = p.prometido_ate + interval '40 minutes' from public.orders o, public.pedido_promessas p
                  where o.id = 'A-hora' and p.order_id = 'A-hora')
            and (select count(*) from public.tempos_justos_erros where onde = 'pedido_promessa_avisar' and ref = 'A-hora') = 1,
  'AVISO: com um erro no aviso (no fim da transação), a hora nova da loja fica gravada na mesma e o erro fica registado');
update public.orders set status = 'cancelled' where id in ('A-mais', 'A-hora');

select 'FIM: todas as afirmações passaram';

-- nota-90 B37 — prova LOCAL da proposta (Postgres de usar e deitar fora; NÃO é produção).
-- Correr com 02_correr_prova_local.sh. Qualquer falha pára com erro.
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
create or replace function pg_temp.confere(p_o_que text, p_ok boolean) returns text language plpgsql as $$
begin
  if p_ok is not true then raise exception 'FALHOU: %', p_o_que; end if;
  return 'OK    ' || p_o_que;
end $$;
-- espera que p_sql dê erro com p_codigo no início da mensagem
create or replace function pg_temp.recusa(p_o_que text, p_sql text, p_codigo text) returns text language plpgsql as $$
begin
  begin
    execute p_sql;
  exception when others then
    if sqlerrm like p_codigo || '%' then return 'OK    ' || p_o_que || ' (' || split_part(sqlerrm, ':', 1) || ')'; end if;
    raise exception 'FALHOU: % — erro inesperado: %', p_o_que, sqlerrm;
  end;
  raise exception 'FALHOU: % — não recusou', p_o_que;
end $$;

\echo == aplicar a PROPOSTA (1.ª vez) ==
\i :proposta
\echo == aplicar a PROPOSTA (2.ª vez: tem de dar o mesmo) ==
\i :proposta

select pg_temp.confere('definição que já existia (max=2) não mudou', value = '2'::jsonb) from public.platform_settings where key = 'plano_casa_max_cabazes';
select pg_temp.confere('feature_plano_casa nasce false', value = 'false'::jsonb) from public.platform_settings where key = 'feature_plano_casa';
select pg_temp.confere('véspera às 18 e resumo às 19', (select value from public.platform_settings where key = 'plano_casa_vespera_hora') = '18'::jsonb and (select value from public.platform_settings where key = 'plano_casa_resumo_hora') = '19'::jsonb);
select pg_temp.confere('uma política em cada tabela, mesmo aplicada 2 vezes', count(*) = 3) from pg_policies where tablename like 'plano_casa_%';
select pg_temp.confere('RLS ligada nas três tabelas', count(*) = 3) from pg_class where relname in ('plano_casa_cabazes', 'plano_casa_utilizadores', 'plano_casa_eventos') and relrowsecurity;
select pg_temp.confere('anon sem acesso às tabelas', not has_table_privilege('anon', 'public.plano_casa_cabazes', 'select') and not has_table_privilege('anon', 'public.plano_casa_eventos', 'select'));
select pg_temp.confere('anon não chama o calendário', not has_function_privilege('anon', 'public.plano_casa_calendario(integer)', 'execute'));
select pg_temp.confere('cliente não chama o tick nem as internas', not has_function_privilege('authenticated', 'public.plano_casa_tick()', 'execute') and not has_function_privilege('authenticated', 'public._plano_casa_eventos(uuid, date, date)', 'execute') and not has_function_privilege('authenticated', 'public._plano_casa_resumo(date)', 'execute'));
select pg_temp.confere('cliente e anon não chamam _plano_casa_int nem _plano_casa_ligado (mesmo com o default ACL de produção)', not has_function_privilege('authenticated', 'public._plano_casa_int(text, integer)', 'execute') and not has_function_privilege('anon', 'public._plano_casa_int(text, integer)', 'execute') and not has_function_privilege('authenticated', 'public._plano_casa_ligado()', 'execute') and not has_function_privilege('anon', 'public._plano_casa_ligado()', 'execute'));
insert into public.platform_settings (key, value, is_secret) values ('b37_segredo_prova', '42'::jsonb, true);
select pg_temp.confere('_plano_casa_int não lê chaves fora de plano_casa_* (segredo devolve o recurso)', public._plano_casa_int('b37_segredo_prova', -1) = -1 and public._plano_casa_int(null, -1) = -1 and public._plano_casa_int('plano_casa_max_cabazes', -1) = 2);
delete from public.platform_settings where key = 'b37_segredo_prova';
set role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000000a","role":"authenticated"}', false);
select pg_temp.recusa('cliente com sessão não chama _plano_casa_int', 'select public._plano_casa_int(''plano_casa_max_cabazes'', -1)', 'permission denied');
reset role;
select set_config('request.jwt.claims', '', false);
select pg_temp.confere('tick desligado não faz nada', public.plano_casa_tick() = '{"ligado": false}'::jsonb);

\echo == dados de teste: cliente A (3 pedidos entregues, 1 a caminho), cliente B, farmácia ==
insert into auth.users (id) values ('00000000-0000-0000-0000-00000000000a'), ('00000000-0000-0000-0000-00000000000b');
insert into public.restaurants (id, name) values ('farm-1', 'Farmácia de teste');
insert into public.orders (id, user_id, status, service_type, vendor_name, items) values
  ('o1', '00000000-0000-0000-0000-00000000000a', 'delivered', 'storeShopping', 'Mercado A', '[{"name":"Leite","quantity":6},{"name":"Pão","quantity":2}]'),
  ('o2', '00000000-0000-0000-0000-00000000000a', 'delivered', 'storeShopping', 'Mercado B', '[{"name":"Fruta","quantity":1}]'),
  ('o3', '00000000-0000-0000-0000-00000000000a', 'delivered', 'restaurant', 'Tasca', '[{"name":"Bitoque","quantity":1}]'),
  ('o4', '00000000-0000-0000-0000-00000000000a', 'onTheWay', 'storeShopping', 'Mercado A', '[{"name":"Água","quantity":1}]'),
  ('o5', '00000000-0000-0000-0000-00000000000a', 'delivered', 'sendPackage', null, '[{"name":"Caixa","quantity":1}]'),
  ('ob', '00000000-0000-0000-0000-00000000000b', 'delivered', 'storeShopping', 'Mercado A', '[{"name":"Ovos","quantity":1}]');
create temp table hoje as select (now() at time zone 'Europe/Lisbon')::date as d;
grant select on hoje to authenticated;
-- plano de limpeza semanal (daqui a 2 dias) com a 1.ª visita já marcada; quinzenal a começar daqui a 3 dias
insert into public.cleaning_plans (id, client_user_id, segment, frequency, days_of_week, visit_time, start_date, hours,
       status, client_cents_per_hour, pro_cents_per_hour, total_per_visit_cents, lat, lng)
select '11111111-1111-1111-1111-111111111111', '00000000-0000-0000-0000-00000000000a', 'casa', 'weekly',
       array[extract(isodow from d + 2)::int], '10:00', d, 3, 'active', 1500, 1000, 4500, 40.5, -7.2 from hoje;
insert into public.cleaning_plans (client_user_id, segment, frequency, days_of_week, visit_time, start_date, hours,
       status, client_cents_per_hour, pro_cents_per_hour, total_per_visit_cents, lat, lng)
select '00000000-0000-0000-0000-00000000000a', 'casa', 'biweekly', array[extract(isodow from d + 3)::int], '09:30', d + 3, 2,
       'active', 1500, 1000, 3000, 40.5, -7.2 from hoje;
-- plano cancelado (não aparece)
insert into public.cleaning_plans (client_user_id, segment, frequency, days_of_week, visit_time, start_date, hours,
       status, client_cents_per_hour, pro_cents_per_hour, total_per_visit_cents, lat, lng)
select '00000000-0000-0000-0000-00000000000a', 'casa', 'weekly', array[1,2,3,4,5,6,7], '08:00', d, 2,
       'cancelled', 1500, 1000, 3000, 40.5, -7.2 from hoje;
insert into public.cleaning_bookings (client_user_id, scheduled_at, status, plan_id, plan_visit_date)
select '00000000-0000-0000-0000-00000000000a', ((d + 2) + time '10:00') at time zone 'Europe/Lisbon', 'scheduled',
       '11111111-1111-1111-1111-111111111111', d + 2 from hoje;
-- limpeza avulsa cancelada e a 2.ª pessoa de uma equipa (não aparecem)
insert into public.cleaning_bookings (client_user_id, scheduled_at, status)
select '00000000-0000-0000-0000-00000000000a', ((d + 1) + time '15:00') at time zone 'Europe/Lisbon', 'cancelled_client' from hoje;
insert into public.cleaning_bookings (client_user_id, scheduled_at, status, team_slot)
select '00000000-0000-0000-0000-00000000000a', ((d + 1) + time '15:00') at time zone 'Europe/Lisbon', 'scheduled', 2 from hoje;
insert into public.farmacia_lembretes (user_id, restaurant_id, dia_do_mes, proximo_em)
select '00000000-0000-0000-0000-00000000000a', 'farm-1', 15, d + 5 from hoje;
insert into public.farmacia_lembretes (user_id, restaurant_id, dia_do_mes, proximo_em, ativo)
select '00000000-0000-0000-0000-00000000000a', 'farm-1', 15, d + 6, false from hoje;

\echo == cliente A, função desligada ==
set role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000000a","role":"authenticated"}', false);
select pg_temp.confere('desligado: calendário vazio', public.plano_casa_calendario(14) = '[]'::jsonb);
select pg_temp.recusa('desligado: não cria cabaz', $q$select public.plano_casa_cabaz_criar('o1', 1, null)$q$, 'DESLIGADO');
reset role;
update public.platform_settings set value = 'true'::jsonb where key = 'feature_plano_casa';

\echo == cliente A, função ligada: cabazes ==
set role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000000a","role":"authenticated"}', false);
select pg_temp.recusa('pedido de outro cliente', $q$select public.plano_casa_cabaz_criar('ob', 1, null)$q$, 'NAO_ENCONTRADO');
select pg_temp.recusa('pedido ainda a caminho', $q$select public.plano_casa_cabaz_criar('o4', 1, null)$q$, 'PEDIDO_INVALIDO');
select pg_temp.recusa('pedido que não é de loja (envio)', $q$select public.plano_casa_cabaz_criar('o5', 1, null)$q$, 'PEDIDO_INVALIDO');
select pg_temp.recusa('dia da semana 9', $q$select public.plano_casa_cabaz_criar('o1', 9, null)$q$, 'DIA_INVALIDO');
create temp table cab (nome text, id uuid);
reset role;
grant all on cab to authenticated;
set role authenticated;
-- cabaz 1: entrega amanhã (hoje é a véspera); cabaz 2: daqui a 4 dias
insert into cab select 'c1', public.plano_casa_cabaz_criar('o1', extract(isodow from d + 1)::int, '  Cabaz da semana  ') from hoje;
insert into cab select 'c2', public.plano_casa_cabaz_criar('o2', extract(isodow from d + 4)::int, null) from hoje;
select pg_temp.confere('cabaz 1 com entrega amanhã e 2 artigos', proxima_entrega = (select d + 1 from hoje) and jsonb_array_length(itens) = 2 and loja = 'Mercado A' and nome = 'Cabaz da semana') from public.plano_casa_cabazes where id = (select id from cab where nome = 'c1');
select pg_temp.recusa('máximo de cabazes (2, valor do painel)', $q$select public.plano_casa_cabaz_criar('o3', 3, null)$q$, 'DEMASIADOS_CABAZES');
select pg_temp.recusa('cliente não escreve direto na tabela', $q$insert into public.plano_casa_cabazes (user_id, order_id, dia_semana, proxima_entrega) values ('00000000-0000-0000-0000-00000000000a', 'o3', 1, current_date)$q$, 'permission denied');
select pg_temp.confere('criar cabaz NÃO liga o resumo de domingo (só o cliente o liga)', not resumo_domingo) from public.plano_casa_utilizadores where user_id = '00000000-0000-0000-0000-00000000000a';
select pg_temp.confere('o cliente liga o resumo de domingo', public.plano_casa_resumo_definir(true) = true);
select pg_temp.confere('resumo ligado fica gravado', resumo_domingo) from public.plano_casa_utilizadores where user_id = '00000000-0000-0000-0000-00000000000a';

\echo == o calendário (14 dias) tem as três coisas ==
create temp table cal as select e from jsonb_array_elements(public.plano_casa_calendario(14)) e;
select pg_temp.confere('tem limpeza, cabaz e farmácia', (select count(distinct e ->> 'tipo') from cal) = 3);
select pg_temp.confere('limpezas: visita marcada + 1 dia do plano semanal + 1 quinzenal = 3', (select count(*) from cal where e ->> 'tipo' = 'limpeza') = 3);
select pg_temp.confere('a visita já marcada não aparece a dobrar', (select count(*) from cal, hoje where e ->> 'tipo' = 'limpeza' and (e ->> 'data')::date = d + 2) = 1);
select pg_temp.confere('quinzenal: só uma vez em 14 dias, às 09:30', (select count(*) from cal where e ->> 'tipo' = 'limpeza' and e ->> 'hora' = '09:30') = 1);
select pg_temp.confere('cancelada e 2.ª da equipa não aparecem', (select count(*) from cal, hoje where (e ->> 'data')::date = d + 1 and e ->> 'tipo' = 'limpeza') = 0);
select pg_temp.confere('cabazes: 2 semanas de cada um = 4', (select count(*) from cal where e ->> 'tipo' = 'cabaz') = 4);
select pg_temp.confere('cabaz de amanhã está por confirmar', (select e ->> 'estado' from cal, hoje where e ->> 'tipo' = 'cabaz' and (e ->> 'data')::date = d + 1) = 'por_confirmar');
select pg_temp.confere('só a próxima entrega pede confirmação', (select count(*) from cal where e ->> 'tipo' = 'cabaz' and (e ->> 'precisa_confirmar')::boolean) = 2);
select pg_temp.confere('farmácia: só o lembrete ligado, com o nome da loja', (select count(*) from cal where e ->> 'tipo' = 'farmacia' and e ->> 'nome' = 'Farmácia de teste') = 1);
select pg_temp.confere('por ordem de data', (select bool_and(ok) from (select (e ->> 'data') >= lag(e ->> 'data', 1, '0') over () as ok from cal) x));
select pg_temp.confere('cliente B não vê nada do A', (select count(*) from public.plano_casa_cabazes) = 2);
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000000b","role":"authenticated"}', false);
select pg_temp.confere('cliente B: tabela vazia', count(*) = 0) from public.plano_casa_cabazes;
select pg_temp.confere('cliente B: calendário vazio', public.plano_casa_calendario(14) = '[]'::jsonb);
select pg_temp.recusa('cliente B não confirma o cabaz do A', format('select public.plano_casa_cabaz_confirmar(%L)', (select id from cab where nome = 'c1')), 'NAO_ENCONTRADO');
select pg_temp.recusa('cliente não vê o painel', 'select public.plano_casa_admin_resumo()', 'SO_ADMIN');

\echo == cliente C: o calendário segue o gerador de visitas dos planos ==
reset role;
insert into auth.users (id) values ('00000000-0000-0000-0000-00000000000c');
insert into public.cleaning_plans (id, client_user_id, segment, frequency, days_of_week, visit_time, start_date, hours,
       status, client_cents_per_hour, pro_cents_per_hour, total_per_visit_cents, lat, lng)
select '22222222-2222-2222-2222-222222222222', '00000000-0000-0000-0000-00000000000c', 'casa', 'weekly',
       array[extract(isodow from d + 1)::int, extract(isodow from d + 5)::int], '10:00', d, 2, 'active', 1500, 1000, 3000, 40.5, -7.2 from hoje;
-- visita de d+5 desmarcada por mudança de horário: o gerador refá-la, o calendário tem de a mostrar
insert into public.cleaning_bookings (client_user_id, scheduled_at, status, plan_id, plan_visit_date, cancel_reason)
select '00000000-0000-0000-0000-00000000000c', ((d + 5) + time '10:00') at time zone 'Europe/Lisbon', 'cancelled_client',
       '22222222-2222-2222-2222-222222222222', d + 5, 'plano_mudou_horario' from hoje;
set role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000000c","role":"authenticated"}', false);
create temp table cal_c as select e from jsonb_array_elements(public.plano_casa_calendario(14)) e;
select pg_temp.confere('amanhã às 10h fica a menos de 36 h: o gerador não cria, o calendário não mostra', (select count(*) from cal_c, hoje where (e ->> 'data')::date = d + 1) = 0);
select pg_temp.confere('dia com visita desmarcada por mudança de horário volta a aparecer do plano', (select count(*) from cal_c, hoje where (e ->> 'data')::date = d + 5 and e ->> 'estado' = 'plano') = 1);
select pg_temp.confere('cliente C: as semanas seguintes aparecem (d+8 e d+12)', (select count(*) from cal_c, hoje where (e ->> 'data')::date in (d + 8, d + 12)) = 2);
select pg_temp.recusa('cliente com sessão não chama _cleaning_setting_int', 'select public._cleaning_setting_int(''cleaning_plan_min_lead_hours'', 0)', 'permission denied');
reset role;
delete from public.cleaning_bookings where plan_id = '22222222-2222-2222-2222-222222222222';
delete from public.cleaning_plans where id = '22222222-2222-2222-2222-222222222222';
set role authenticated;

\echo == confirmar na véspera; fora de tempo recusa ==
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000000a","role":"authenticated"}', false);
select pg_temp.confere('confirmar devolve o pedido antigo para o carrinho', public.plano_casa_cabaz_confirmar((select id from cab where nome = 'c1')) ->> 'order_id' = 'o1');
select pg_temp.confere('confirmar 2 vezes não regista 2 vezes', (public.plano_casa_cabaz_confirmar((select id from cab where nome = 'c1')) ->> 'order_id') = 'o1' and (select count(*) from public.plano_casa_eventos where tipo = 'confirmado') = 1);
select pg_temp.recusa('confirmar a 4 dias da entrega', format('select public.plano_casa_cabaz_confirmar(%L)', (select id from cab where nome = 'c2')), 'FORA_DE_TEMPO');
select pg_temp.confere('calendário mostra o cabaz confirmado', (select count(*) from jsonb_array_elements(public.plano_casa_calendario(14)) e where e ->> 'estado' = 'confirmado') = 1);
reset role;

\echo == tick: aviso da véspera (uma vez) só a quem não confirmou ==
update public.platform_settings set value = '0'::jsonb where key = 'plano_casa_vespera_hora';
set role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000000a","role":"authenticated"}', false);
select pg_temp.confere('mudar o dia do cabaz 2 para amanhã', public.plano_casa_cabaz_mudar_dia((select id from cab where nome = 'c2'), extract(isodow from (select d + 1 from hoje))::int) = (select d + 1 from hoje));
reset role;
select pg_temp.confere('tick: 1 aviso de véspera', (public.plano_casa_tick() ->> 'avisos_vespera')::int = 1);
select pg_temp.confere('tick outra vez: não repete o aviso', (public.plano_casa_tick() ->> 'avisos_vespera')::int = 0);
select pg_temp.confere('o aviso diz que sem confirmação não compra', count(*) = 1) from public.avisos_enviados where kind = 'plano_casa_vespera' and body like '%Sem a sua confirmação não fazemos a compra.%' and related_id = (select id::text from cab where nome = 'c2');
select pg_temp.confere('o aviso da véspera diz que é dia de ENCOMENDAR (o dia não agenda a entrega)', count(*) = 1) from public.avisos_enviados where kind = 'plano_casa_vespera' and title = 'Amanhã é dia de encomendar o seu cabaz' and body like '%hoje ou amanhã e o pedido segue logo%';

\echo == tick: virar a semana — sem confirmação fica SALTADO, confirmado não ==
update public.plano_casa_cabazes set proxima_entrega = (select d - 1 from hoje), confirmado_para = null where id = (select id from cab where nome = 'c2');
update public.plano_casa_cabazes set proxima_entrega = (select d - 1 from hoje), confirmado_para = (select d - 1 from hoje) where id = (select id from cab where nome = 'c1');
select pg_temp.confere('tick: 2 virados, 1 saltado', (select (t ->> 'virados')::int = 2 and (t ->> 'saltados')::int = 1 from (select public.plano_casa_tick() t) x));
select pg_temp.confere('saltado é o não confirmado, com o motivo', count(*) = 1) from public.plano_casa_eventos where tipo = 'saltado' and cabaz_id = (select id from cab where nome = 'c2') and detalhe ->> 'motivo' = 'sem_confirmacao';
select pg_temp.confere('próxima entrega passa para daqui a 6 dias e limpa a confirmação', bool_and(proxima_entrega = (select d + 6 from hoje) and confirmado_para is null)) from public.plano_casa_cabazes;

\echo == resumo de domingo: uma vez por semana, só a quem quer ==
-- (a semana de d+8: hoje pode ser domingo e o tick já ter mandado o da semana de d+1)
select pg_temp.confere('resumo: 1 cliente avisado', public._plano_casa_resumo((select d + 8 from hoje)) = 1);
select pg_temp.confere('resumo outra vez: ninguém (uma vez por semana)', public._plano_casa_resumo((select d + 8 from hoje)) = 0);
select pg_temp.confere('resumo conta a limpeza e os cabazes da semana', count(*) = 1) from public.avisos_enviados where kind = 'plano_casa_resumo' and related_id = (select (d + 8)::text from hoje) and body = 'Esta semana: 1 limpeza, 2 cabazes. Toque para ver o calendário.';
-- (o resumo corre numa instrução à parte: o count da mesma instrução não vê o que a função acabou de gravar;
--  só passava ao domingo depois das 19h, quando o tick já o tinha mandado)
select pg_temp.confere('resumo da semana de d+1 corre (0 se o tick de domingo já o mandou)', public._plano_casa_resumo((select d + 1 from hoje)) >= 0);
select pg_temp.confere('resumo com farmácia (semana de d+1)', (select count(*) from public.avisos_enviados where kind = 'plano_casa_resumo' and related_id = (select (d + 1)::text from hoje) and body = 'Esta semana: 2 limpezas, 2 cabazes, 1 lembrete da farmácia. Toque para ver o calendário.') = 1);
set role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000000a","role":"authenticated"}', false);
select pg_temp.confere('desligar o resumo', public.plano_casa_resumo_definir(false) = false);
reset role;
select pg_temp.confere('sem resumo para quem desligou', public._plano_casa_resumo((select d + 15 from hoje)) = 0);

\echo == saltar uma semana e desligar o cabaz ==
set role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000000a","role":"authenticated"}', false);
select pg_temp.confere('saltar passa 7 dias', public.plano_casa_cabaz_saltar((select id from cab where nome = 'c1')) = (select d + 13 from hoje));
select pg_temp.confere('desligar', public.plano_casa_cabaz_desligar((select id from cab where nome = 'c2'))::text = '');
select pg_temp.confere('desligado sai do calendário (fica 1 cabaz)', (select count(*) from jsonb_array_elements(public.plano_casa_calendario(14)) e where e ->> 'tipo' = 'cabaz') = 1);
reset role;

\echo == interruptor desligado: mudar o dia e saltar recusam ==
update public.platform_settings set value = 'false'::jsonb where key = 'feature_plano_casa';
set role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000000a","role":"authenticated"}', false);
select pg_temp.recusa('desligado: não muda o dia', format('select public.plano_casa_cabaz_mudar_dia(%L, 3)', (select id from cab where nome = 'c1')), 'DESLIGADO');
select pg_temp.recusa('desligado: não salta', format('select public.plano_casa_cabaz_saltar(%L)', (select id from cab where nome = 'c1')), 'DESLIGADO');
reset role;
update public.platform_settings set value = 'true'::jsonb where key = 'feature_plano_casa';

\echo == painel (admin) ==
set role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000ad","role":"authenticated","app_metadata":{"role":"admin"}}', false);
select pg_temp.confere('admin: números do painel', (select (r ->> 'cabazes_ativos')::int = 1 and (r ->> 'confirmados_30d')::int = 1 and (r ->> 'saltados_30d')::int = 2 and (r ->> 'avisos_30d')::int = 1 and (r ->> 'ligado')::boolean from (select public.plano_casa_admin_resumo() r) x));
select pg_temp.confere('admin: lista para exportar sem o id inteiro do cliente', (select jsonb_array_length(l) = 2 and length(l -> 0 ->> 'cliente') = 8 from (select public.plano_casa_admin_listar(50) l) x));
select pg_temp.confere('admin lê o registo', count(*) > 0) from public.plano_casa_eventos;
reset role;

\echo == bloco de prova do cabeçalho (rollback) ==
delete from public.plano_casa_eventos; delete from public.plano_casa_cabazes; delete from public.plano_casa_utilizadores;
update public.platform_settings set value = 'false'::jsonb where key = 'feature_plano_casa';
\set ON_ERROR_STOP off
\i :bloco_prova
\set ON_ERROR_STOP on
select pg_temp.confere('o bloco de prova não deixou nada gravado', (select count(*) from public.plano_casa_cabazes) = 0 and (select count(*) from public.cleaning_plans) = 3 and (select value from public.platform_settings where key = 'feature_plano_casa') = 'false'::jsonb);

\echo == reverter (ficheiro à parte) ==
\i :reverter
select pg_temp.confere('reverter tirou as tabelas', to_regclass('public.plano_casa_cabazes') is null and to_regclass('public.plano_casa_eventos') is null and to_regclass('public.plano_casa_utilizadores') is null);
select pg_temp.confere('reverter tirou as funções', count(*) = 0) from pg_proc where proname like '%plano_casa%';
select pg_temp.confere('reverter tirou as definições', count(*) = 0) from public.platform_settings where key like '%plano_casa%';
\echo == FIM: todas as verificações passaram ==

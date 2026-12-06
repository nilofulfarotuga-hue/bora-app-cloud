-- B15 · PROVA DO REVISOR DE DINHEIRO (Postgres 16 local, base descartável prova_b15_rev).
-- Casos que a prova do implementador (prova_b15.sql) não cobria:
--   A. fronteira do TETO DO MÊS (paga até bater exatamente no teto; 1 token abaixo já não paga;
--      teto a zero; teto mal escrito; teto com dígitos a mais)
--   B. fronteira do LIMITE POR DIA (dias de Lisboa diferentes pagam; o mesmo dia não)
--   C. o gatilho dos "+ minutos" nunca faz falhar a mudança de hora da loja
--   D. a função da garantia recusa correr fora de READ COMMITTED (somas antigas = teto furado)
--   D2. a percentagem "a horas" não conta pedidos de contas de demonstração
-- A CORRIDA entre duas ligações faz-se no correr_prova_revisor.sh, que chama este ficheiro
-- primeiro (variável :parte = 'base') e depois confere os resultados (variável :parte = 'corrida').
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on

\if :{?parte}
\else
  \set parte base
\endif

select :'parte' = 'base' as e_base \gset
\if :e_base

create schema prova;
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
  return sqlstate;
end $$;
create function prova.definir(p_key text, p_valor jsonb) returns void language sql as $$
  update public.platform_settings set value = p_valor where key = p_key;
$$;
create function prova.cliente(p_n integer) returns uuid language sql immutable as $$
  select ('c0000000-0000-0000-0000-' || lpad(p_n::text, 12, '0'))::uuid;
$$;
-- pedido entregue em p_entrega, com o fim da promessa p_atraso minutos ANTES da entrega
create function prova.pedido(p_id text, p_cliente integer, p_atraso numeric,
                             p_entrega timestamptz default now() - interval '30 minutes') returns void
language plpgsql as $$
begin
  insert into public.orders (id, created_at, user_id, status, service_type, order_type, restaurant_id, dropoff_lat, dropoff_lng)
  values (p_id, p_entrega - interval '60 minutes', prova.cliente(p_cliente), 'onTheWay', 'restaurant',
          'nonPartnerPurchase', 'loja-dados', 40.5580, -7.2700);
  update public.pedido_promessas
     set prometido_ate = p_entrega - make_interval(secs => p_atraso * 60),
         prometido_ate_mostrado = p_entrega - make_interval(secs => p_atraso * 60),
         prometido_ate_garantia = p_entrega - make_interval(secs => p_atraso * 60)
   where order_id = p_id;
  update public.orders set status = 'delivered', delivered_at = p_entrega where id = p_id;
end $$;

insert into auth.users (id, email, raw_app_meta_data)
select prova.cliente(i), 'cliente' || i || '@x.pt', '{}' from generate_series(0, 40) i;
insert into public.restaurants (id, name, category, lat, lng, is_partner, is_active_admin) values
  ('loja-dados', 'Tasca com Dados', 'restaurant', 40.5400, -7.2700, true, true);
select prova.definir('feature_tempos_justos', 'true'::jsonb);
select prova.definir('feature_garantia_pontualidade', 'true'::jsonb);
insert into public.tempos_justos_corridas (dia_lisboa)
select (now() at time zone 'Europe/Lisbon')::date - i from generate_series(0, 6) i;
-- 400 pedidos a horas do cliente 0: a percentagem fica sempre acima de 85%
select count(*) from (select prova.pedido('H-' || i, 0, -5) from generate_series(1, 400) i) x \gset
select prova.ok((select (e ->> 'ativa')::boolean from (select public._garantia_pontualidade_estado() as e) x),
  'PREPARAÇÃO: garantia ATIVA (7 dias de dados, 400 pedidos a horas)');

-- ════════════════════════════════════════════════════════════════════════════
-- A. FRONTEIRA DO TETO DO MÊS
-- ════════════════════════════════════════════════════════════════════════════
-- A1. teto 600, 4 atrasados de 4 clientes NUMA só corrida: pagam 3 (200+200+200 = 600, bate
--     exatamente no teto) e o 4.º fica "teto_mensal"
select prova.definir('garantia_pontualidade_teto_mensal_tokens', '600'::jsonb);
select prova.pedido('A1-1', 1, 20, now() - interval '44 minutes');
select prova.pedido('A1-2', 2, 20, now() - interval '43 minutes');
select prova.pedido('A1-3', 3, 20, now() - interval '42 minutes');
select prova.pedido('A1-4', 4, 20, now() - interval '41 minutes');
select public.garantia_pontualidade_processar() as r \gset
select prova.ok((:'r'::jsonb ->> 'pagos')::int = 3 and (:'r'::jsonb ->> 'vistos')::int = 4
            and (select array_agg(order_id || '=' || estado order by order_id) from public.garantia_pontualidade_pagamentos where order_id like 'A1-%')
                = array['A1-1=pago', 'A1-2=pago', 'A1-3=pago', 'A1-4=teto_mensal']
            and (select sum(amount) = 600 and count(*) = 3 from public.bora_tokens),
  'TETO: teto de 600 e 4 atrasados na mesma corrida: pagam 3 (600 tokens, exatamente o teto) e o 4.º NÃO ("teto_mensal")');
select prova.ok((select (e ->> 'teto_atingido')::boolean and (e ->> 'mes_tokens')::int = 600 and (e ->> 'teto_tokens')::int = 600
                   from (select public._garantia_pontualidade_estado() as e) x)
            and (select count(*) = 1 from public.admin_notifications where event_type = 'garantia_pontualidade_teto'),
  'TETO: o painel vê 600 de 600, "teto atingido", e ficou UM aviso');

-- A2. teto 799 (1 token abaixo do que era preciso): 600 + 200 = 800 > 799, NÃO paga
select prova.definir('garantia_pontualidade_teto_mensal_tokens', '799'::jsonb);
select prova.pedido('A2-1', 5, 20);
select public.garantia_pontualidade_processar() as r \gset
select prova.ok((:'r'::jsonb ->> 'pagos')::int = 0
            and (select estado = 'teto_mensal' and tokens = 0 from public.garantia_pontualidade_pagamentos where order_id = 'A2-1')
            and (select sum(amount) = 600 from public.bora_tokens),
  'TETO: teto de 799 com 600 já pagos: faltava 1 token para caber, NÃO paga (nunca passa do teto)');

-- A3. teto 800: 600 + 200 = 800, cabe à justa e paga; o seguinte já não
select prova.definir('garantia_pontualidade_teto_mensal_tokens', '800'::jsonb);
select prova.pedido('A3-1', 6, 20, now() - interval '36 minutes');
select prova.pedido('A3-2', 7, 20, now() - interval '35 minutes');
select public.garantia_pontualidade_processar() as r \gset
select prova.ok((:'r'::jsonb ->> 'pagos')::int = 1
            and (select estado = 'pago' from public.garantia_pontualidade_pagamentos where order_id = 'A3-1')
            and (select estado = 'teto_mensal' from public.garantia_pontualidade_pagamentos where order_id = 'A3-2')
            and (select sum(amount) = 800 from public.bora_tokens)
            and (select count(*) = 1 from public.admin_notifications where event_type = 'garantia_pontualidade_teto'),
  'TETO: teto de 800 com 600 pagos: o próximo cabe à justa e PAGA (800 de 800); o seguinte NÃO; continua UM aviso no mês');

-- A4. teto a zero = não paga nada
select prova.definir('garantia_pontualidade_teto_mensal_tokens', '0'::jsonb);
select prova.pedido('A4-1', 8, 20);
select public.garantia_pontualidade_processar() as r \gset
select prova.ok((:'r'::jsonb ->> 'pagos')::int = 0
            and (select estado = 'teto_mensal' from public.garantia_pontualidade_pagamentos where order_id = 'A4-1')
            and (public._garantia_pontualidade_estado() ->> 'teto_tokens')::int = 0,
  'TETO: teto a 0 = a garantia não paga nada');

-- A5. teto mal escrito ou com dígitos a mais nunca vira "sem teto"
select prova.definir('garantia_pontualidade_teto_mensal_tokens', '"abc"'::jsonb);
select prova.ok((public._garantia_pontualidade_estado() ->> 'teto_tokens')::int = 12000,
  'TETO: valor mal escrito ("abc"): vale o padrão de 12 000 tokens (60 €), nunca "sem teto"');
select prova.definir('garantia_pontualidade_teto_mensal_tokens', 'null'::jsonb);
select prova.ok((public._garantia_pontualidade_estado() ->> 'teto_tokens')::int = 12000,
  'TETO: valor vazio (null): vale o padrão de 12 000 tokens');
select prova.definir('garantia_pontualidade_teto_mensal_tokens', '99999999'::jsonb);
select prova.ok((public._garantia_pontualidade_estado() ->> 'teto_tokens')::int = 12000,
  'TETO: 99 999 999 (dígitos a mais): vale o padrão de 12 000, não o número gigante');
select prova.definir('garantia_pontualidade_teto_mensal_tokens', '9999999'::jsonb);
select prova.ok((public._garantia_pontualidade_estado() ->> 'teto_tokens')::int = 200000,
  'TETO: 9 999 999: o servidor corta nos 200 000 tokens (1000 €)');
select prova.definir('garantia_pontualidade_teto_mensal_tokens', '-5'::jsonb);
select prova.ok((public._garantia_pontualidade_estado() ->> 'teto_tokens')::int = 0,
  'TETO: número negativo conta como 0 (não paga)');
select prova.definir('garantia_pontualidade_teto_mensal_tokens', '12000'::jsonb);

-- ════════════════════════════════════════════════════════════════════════════
-- B. FRONTEIRA DO LIMITE POR DIA (dia de Lisboa da entrega)
-- ════════════════════════════════════════════════════════════════════════════
-- o mesmo cliente: anteontem às 23:58, ontem às 23:50 e ontem às 23:58 (hora de Lisboa)
create table prova.dias as
  select (date_trunc('day', now() at time zone 'Europe/Lisbon') at time zone 'Europe/Lisbon') as hoje_00;
select prova.pedido('B-anteontem', 9, 20, (select hoje_00 - interval '24 hours 2 minutes' from prova.dias));
select prova.pedido('B-ontem-1',   9, 20, (select hoje_00 - interval '10 minutes' from prova.dias));
select prova.pedido('B-ontem-2',   9, 20, (select hoje_00 - interval '2 minutes' from prova.dias));
select public.garantia_pontualidade_processar() as r \gset
select prova.ok((:'r'::jsonb ->> 'pagos')::int = 2
            and (select array_agg(order_id || '=' || estado order by order_id) from public.garantia_pontualidade_pagamentos where order_id like 'B-%')
                = array['B-anteontem=pago', 'B-ontem-1=pago', 'B-ontem-2=limite_diario']
            and (select count(distinct dia_lisboa) = 2 from public.garantia_pontualidade_pagamentos where order_id like 'B-%' and estado = 'pago')
            and (select sum(amount) = 400 from public.bora_tokens where user_id = prova.cliente(9)),
  'DIA: o mesmo cliente com 3 atrasos: anteontem 23:58 PAGA, ontem 23:50 PAGA (outro dia de Lisboa), ontem 23:58 NÃO (mesmo dia)');

-- ════════════════════════════════════════════════════════════════════════════
-- C. O GATILHO DOS "+ MINUTOS" NUNCA FAZ FALHAR A LOJA
-- ════════════════════════════════════════════════════════════════════════════
insert into public.orders (id, user_id, status, service_type, order_type, restaurant_id, dropoff_lat, dropoff_lng) values
  ('C-erro', prova.cliente(10), 'preparing', 'restaurant', 'partnerRestaurant', 'loja-dados', 40.5580, -7.2700);
alter table public.pedido_promessas add constraint prova_parte check (order_id <> 'C-erro' or adiamentos = 0) not valid;
update public.orders set ready_at_promised = now() + interval '3 hours' where id = 'C-erro';
select prova.ok((select ready_at_promised > now() + interval '2 hours' from public.orders where id = 'C-erro')
            and (select adiamentos = 0 from public.pedido_promessas where order_id = 'C-erro')
            and (select count(*) = 1 from public.tempos_justos_erros where onde = 'pedido_promessa_adiar' and ref = 'C-erro'),
  'GATILHO: com um erro ao atualizar a promessa, a loja muda a hora do pedido na mesma e o erro fica registado');
alter table public.pedido_promessas drop constraint prova_parte;
update public.orders set status = 'cancelled' where id = 'C-erro';
delete from public.tempos_justos_erros where ref = 'C-erro';

-- ════════════════════════════════════════════════════════════════════════════
-- D. SÓ CORRE EM READ COMMITTED
-- ════════════════════════════════════════════════════════════════════════════
select prova.pedido('D-1', 11, 20);
begin isolation level repeatable read;
select prova.ok(prova.estado($$select public.garantia_pontualidade_processar()$$) = '0A000',
  'ISOLAMENTO: em REPEATABLE READ a função recusa correr (0A000), em vez de ler somas antigas');
commit;
select prova.ok((select count(*) = 0 from public.garantia_pontualidade_pagamentos where order_id = 'D-1'),
  'ISOLAMENTO: a recusa não pagou nem escreveu nada');
select public.garantia_pontualidade_processar() as r \gset
select prova.ok((:'r'::jsonb ->> 'pagos')::int = 1, 'ISOLAMENTO: em READ COMMITTED (o normal) paga');

-- ════════════════════════════════════════════════════════════════════════════
-- D2. A PERCENTAGEM "A HORAS" SÓ CONTA CLIENTES VERDADEIROS
-- ════════════════════════════════════════════════════════════════════════════
update auth.users set email = 'demo40@bora.app' where id = prova.cliente(40);
select (public._garantia_pontualidade_estado() ->> 'pedidos_7d')::int as antes_demo,
       (public._garantia_pontualidade_estado() ->> 'a_horas_7d')::int as a_horas_antes_demo \gset
select count(*) from (select prova.pedido('DEMO-' || i, 40, -5) from generate_series(1, 50) i) x \gset
select prova.ok(public.is_demo_user(prova.cliente(40))
            and (select count(*) = 50 from public.pedido_promessas where order_id like 'DEMO-%')
            and (public._garantia_pontualidade_estado() ->> 'pedidos_7d')::int = :antes_demo
            and (public._garantia_pontualidade_estado() ->> 'a_horas_7d')::int = :a_horas_antes_demo,
  'PERCENTAGEM: 50 pedidos "a horas" de uma conta de demonstração não entram na conta dos 85% (nem nos pedidos dos 7 dias)');

-- ════════════════════════════════════════════════════════════════════════════
-- preparar a CORRIDA: 6 atrasados de 6 clientes ainda por avaliar, e o teto só com espaço para 4
-- ════════════════════════════════════════════════════════════════════════════
create table prova.antes_corrida as
  select (select coalesce(sum(tokens), 0) from public.garantia_pontualidade_pagamentos
           where estado = 'pago' and date_trunc('month', dia_lisboa) = date_trunc('month', (now() at time zone 'Europe/Lisbon')::date)) as mes_tokens,
         (select count(*) from public.bora_tokens) as linhas_tokens;
select prova.definir('garantia_pontualidade_teto_mensal_tokens', to_jsonb((select mes_tokens + 800 from prova.antes_corrida)));
select prova.pedido('R-' || i, 20 + i, 20, now() - make_interval(mins => 50 - i)) from generate_series(1, 6) i;
select 'PREPARAÇÃO DA CORRIDA: 6 atrasados por avaliar; teto do mês com espaço para 4 (800 tokens)';

\else

-- ════════════════════════════════════════════════════════════════════════════
-- E. DEPOIS DAS CORRIDAS (duas ligações psql ao mesmo tempo; depois quatro)
-- ════════════════════════════════════════════════════════════════════════════
select prova.ok((select array_agg(order_id || '=' || estado order by order_id) from public.garantia_pontualidade_pagamentos where order_id like 'R-%')
                = array['R-1=pago', 'R-2=pago', 'R-3=pago', 'R-4=pago', 'R-5=teto_mensal', 'R-6=teto_mensal'],
  'CORRIDA: 6 atrasados e duas ligações ao mesmo tempo: cada pedido foi decidido UMA vez (4 pagos, 2 no teto)');
select prova.ok((select count(*) = 4 and sum(amount) = 800 and count(distinct source_order_id) = 4
                   from public.bora_tokens where source_order_id like 'garantia-pontualidade-R-%'),
  'CORRIDA: 4 linhas de tokens (800), uma por pedido, nenhuma a dobrar');
select prova.ok((select array_agg(order_id || '=' || estado order by order_id) from public.garantia_pontualidade_pagamentos where order_id like 'S-%')
                = array['S-1=pago', 'S-2=teto_mensal', 'S-3=teto_mensal']
            and (select count(*) = 1 and sum(amount) = 200 from public.bora_tokens where source_order_id like 'garantia-pontualidade-S-%'),
  'CORRIDA: 3 atrasados novos, teto com espaço para 1 e QUATRO ligações juntas: pagou-se 1 só (200 tokens); os outros 2 ficaram no teto');
select prova.ok((select coalesce(sum(tokens), 0) from public.garantia_pontualidade_pagamentos
                  where estado = 'pago' and date_trunc('month', dia_lisboa) = date_trunc('month', (now() at time zone 'Europe/Lisbon')::date))
                = (select mes_tokens + 1000 from prova.antes_corrida)
            and (select count(*) from public.bora_tokens) = (select linhas_tokens + 5 from prova.antes_corrida),
  'CORRIDA: o mês ficou exatamente no teto (nem 1 token acima), com as ligações a competir');
select prova.ok((select count(*) = 0 from public.tempos_justos_erros where onde like 'garantia%'),
  'CORRIDA: nenhum erro registado (a segunda ligação esperou pela primeira e não encontrou nada por fazer)');
select prova.ok((select count(*) = sum(case when estado = 'pago' and token_id is not null then 1 when estado <> 'pago' and token_id is null then 1 else 0 end)
                   from public.garantia_pontualidade_pagamentos),
  'CONTAS: todo o "pago" aponta para a sua linha de tokens e nenhum "não pago" tem tokens');
select prova.ok((select count(*) from public.garantia_pontualidade_pagamentos p
                  where p.estado = 'pago'
                    and not exists (select 1 from public.bora_tokens b
                                     where b.id = p.token_id and b.amount = p.tokens and b.user_id = p.user_id
                                       and b.source_order_id = 'garantia-pontualidade-' || p.order_id)) = 0
            and (select count(*) from public.bora_tokens) = (select count(*) from public.garantia_pontualidade_pagamentos where estado = 'pago')
            and (select max(c) = 1 from (select count(*) c from public.garantia_pontualidade_pagamentos where estado = 'pago' group by user_id, dia_lisboa) x),
  'CONTAS: tokens dados = pagamentos registados, linha a linha; nunca dois pagos ao mesmo cliente no mesmo dia');
select 'FIM: prova do revisor passou';

\endif

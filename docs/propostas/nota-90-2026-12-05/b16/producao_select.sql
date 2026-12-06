-- B16 · conta feita à mão, por SELECT direto em PRODUÇÃO (só leitura, MCP
-- Supabase, 06/12/2026), para a loja real Jyosmi Sushi, janela de 30 dias que
-- acaba a 2026-12-06 18:00 UTC. Escrita de propósito SEM usar as funções da
-- PROPOSTA (que não existem em produção): cada número é contado de outra
-- maneira, para comparar com loja_saude() na base local com os mesmos dados
-- (ver 01_amostra_jyosmi.sql e o bloco "loja real" de prova_b16.sql).
-- Resultado gravado em producao_resultados.txt.
with j as (select timestamptz '2026-12-06 18:00+00' as ate,
                  timestamptz '2026-11-06 18:00+00' as de),
o as (select o.* from orders o, j
       where o.restaurant_id = 'jyosmi-sushi-guarda' and not coalesce(o.is_test_order, false)
         and o.created_at >= j.de and o.created_at < j.ate),
ev as (select e.order_id,
              min(e.occurred_at) filter (where e.to_status = 'preparing') as prep
         from order_status_events e where e.order_id in (select id from o) group by 1),
sai as (select ev.order_id, ev.prep,
               (select min(e2.occurred_at) from order_status_events e2
                 where e2.order_id = ev.order_id and e2.to_status in ('pickedUp','onTheWay')
                   and e2.occurred_at >= ev.prep) as saiu
          from ev where ev.prep is not null)
select 'pedidos' k, count(*)::text v from o
union all select 'entregues', count(*)::text from o where status = 'delivered'
union all select 'cancelados', count(*)::text from o where status in ('cancelled','rejected')
union all select 'faturacao', sum(subtotal)::text from o where status = 'delivered'
union all select 'ticket_medio', round(avg(subtotal), 2)::text from o where status = 'delivered'
union all select 'clientes_novos', count(*)::text from (
    select distinct user_id from o where status = 'delivered'
    except select user_id from orders, j where restaurant_id = 'jyosmi-sushi-guarda'
      and status = 'delivered' and not coalesce(is_test_order,false) and created_at < j.de) x
union all select 'clientes_repetidos', count(*)::text from (
    select distinct user_id from o where status = 'delivered'
    intersect select user_id from orders, j where restaurant_id = 'jyosmi-sushi-guarda'
      and status = 'delivered' and not coalesce(is_test_order,false) and created_at < j.de) x
union all select 'aceitacao_min', round(avg(extract(epoch from s.prep - o.created_at)/60)::numeric, 1)::text
  from o join sai s on s.order_id = o.id where o.scheduled_for is null
union all select 'preparacao_min', round(avg(extract(epoch from s.saiu - s.prep)/60)::numeric, 1)::text
  from sai s join o on o.id = s.order_id where s.saiu is not null and o.scheduled_for is null
union all select 'avaliacoes_n', count(*)::text from ratings r, j
  where r.subject_type = 'partner' and r.subject_id = 'jyosmi-sushi-guarda'
    and r.created_at >= j.de and r.created_at < j.ate
union all select 'hora_pico_lisboa', (select extract(hour from created_at at time zone 'Europe/Lisbon')::text
  from o where status = 'delivered' group by 1 order by count(*) desc, 1 limit 1)
union all select 'vistas_ts10', count(*)::text from product_view_daily
  where restaurant_id = 'jyosmi-sushi-guarda' and product_id = 'jyosmi-ts10'
    and day between date '2026-11-06' and date '2026-12-06';

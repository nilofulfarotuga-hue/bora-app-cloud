-- B15 · MEDIANA e P80 VERDADEIROS em produção (só leitura), 3 lojas reais.
-- Corrido a 05/12/2026 no projeto de produção pela ferramenta de SELECT. Janela: 90 dias.
-- É a mesma conta do robô da PROPOSTA (função _tempos_justos_pedidos), escrita aqui sem depender
-- dela porque a PROPOSTA ainda não está aplicada. Fica de fora só a regra "culpa do cliente"
-- (em produção ainda não há nenhuma queixa de estafeta com cliente_ausente / morada_errada).

with base as (
  select o.id, o.restaurant_id, o.created_at, o.delivered_at,
         coalesce(o.accepted_at, ev.preparing) as aceite, ev.estafeta_aceitou, ev.saiu,
         extract(hour from o.created_at at time zone 'Europe/Lisbon')::int as h
    from public.orders o
    left join lateral (
      select min(e.occurred_at) filter (where e.to_status = 'preparing') as preparing,
             min(e.occurred_at) filter (where e.to_status = 'driverAccepted') as estafeta_aceitou,
             min(e.occurred_at) filter (where e.to_status in ('pickedUp','onTheWay')) as saiu
        from public.order_status_events e where e.order_id = o.id) ev on true
   where o.status = 'delivered' and o.delivered_at is not null
     and o.created_at >= now() - interval '90 days'
     and not coalesce(o.is_test_order, false)
     and o.scheduled_for is null
     and o.service_type in ('restaurant','storeShopping')
     and coalesce(o.order_type,'') <> 'takeaway'
     and o.delivered_at - o.created_at between interval '5 minutes' and interval '180 minutes'
     and not public.is_demo_user(o.user_id)
     and not public.is_demo_restaurant(o.restaurant_id)
     and o.restaurant_id in ('continente-guarda','jyosmi-sushi-guarda','mcdonalds-guarda')
), t as (
  select restaurant_id,
         case when h between 6 and 11 then 'manha' when h between 12 and 14 then 'almoco'
              when h between 15 and 18 then 'tarde' when h between 19 and 21 then 'jantar' else 'noite' end as faixa,
         case when aceite >= created_at then extract(epoch from (aceite - created_at))/60.0 end as aceit,
         case when saiu >= aceite then extract(epoch from (saiu - aceite))/60.0 end as prep,
         case when saiu >= estafeta_aceitou then extract(epoch from (saiu - estafeta_aceitou))/60.0 end as recolha,
         extract(epoch from (delivered_at - created_at))/60.0 as total
    from base
)
select restaurant_id as loja, coalesce(faixa,'todas') as faixa, count(*) as n,
       round((percentile_cont(0.5) within group (order by aceit))::numeric,1) as aceit_med,
       round((percentile_cont(0.8) within group (order by aceit))::numeric,1) as aceit_p80,
       round((percentile_cont(0.5) within group (order by prep))::numeric,1) as prep_med,
       round((percentile_cont(0.8) within group (order by prep))::numeric,1) as prep_p80,
       round((percentile_cont(0.5) within group (order by recolha))::numeric,1) as recolha_med,
       round((percentile_cont(0.8) within group (order by recolha))::numeric,1) as recolha_p80,
       round((percentile_cont(0.5) within group (order by total))::numeric,1) as total_med,
       round((percentile_cont(0.8) within group (order by total))::numeric,1) as total_p80
  from t
 group by grouping sets ((restaurant_id, faixa), (restaurant_id))
 order by 1, (faixa is not null), 2;

-- RESULTADO (minutos; "recolha" = estafeta aceitou → saiu da loja, inclui o caminho até à loja):
--
-- loja                 faixa    n  aceit med/p80  prep med/p80  recolha med/p80  TOTAL med/p80
-- continente-guarda    todas   19    0,0 / 0,0    28,4 / 43,7    28,2 / 43,6      39,8 / 61,0
-- continente-guarda    almoco   2    0,0 / 0,0    18,7 / 18,7    22,8 / 26,0      34,7 / 37,8
-- continente-guarda    manha    8    0,0 / 0,0    38,7 / 50,7    42,7 / 54,7      57,7 / 66,2
-- continente-guarda    tarde    9    0,0 / 0,1    25,7 / 27,9    24,5 / 28,3      30,4 / 36,2
-- jyosmi-sushi-guarda  todas   11    0,0 / 0,6    38,0 / 56,2    20,7 / 23,8      52,6 / 66,3
-- jyosmi-sushi-guarda  almoco   1    3,8 / 3,8    27,7 / 27,7    17,1 / 17,1      39,3 / 39,3
-- jyosmi-sushi-guarda  jantar   9    0,0 / 0,5    38,0 / 54,5    23,5 / 25,6      52,6 / 69,1
-- jyosmi-sushi-guarda  tarde    1    0,0 / 0,0    56,2 / 56,2    19,5 / 19,5      61,9 / 61,9
-- mcdonalds-guarda     todas   11    0,0 / 2,4    20,9 / 22,4    23,3 / 35,0      39,3 / 46,5
-- mcdonalds-guarda     almoco   3     –  /  –       –  /  –      26,5 / 33,9      24,5 / 37,7
-- mcdonalds-guarda     jantar   6    0,0 / 2,4    20,9 / 22,4    22,0 / 23,4      35,4 / 39,8
-- mcdonalds-guarda     noite    1     –  /  –       –  /  –      46,2 / 46,2      64,4 / 64,4
-- mcdonalds-guarda     tarde    1     –  /  –       –  /  –      34,0 / 34,0      42,6 / 42,6
--
-- O QUE ISTO DARIA DE PROMESSA (mediana → "de", P80 → "até", arredondados a 5; mínimo de 8 entregas):
--   Continente, loja inteira (19):  40–60, e nunca abaixo da referência dos supermercados (45–60) = 45–60
--   Continente, de manhã (8):       60–70 (o fim fica pelo menos 10 min depois do início)
--   Jyosmi Sushi, ao jantar (9):    55–70
--   McDonald's, loja inteira (11):  40–50; ao jantar só tem 6 entregas, por isso usa a loja inteira;
--                                   ao sábado e domingo, almoço e jantar, nunca menos de 40–50
-- Hoje a app mostra cerca de "10–20 min" nestas lojas (estrada + 8 min de preparação).
--
-- LEITURA HONESTA:
--   * aceitação a 0,0: nos pedidos de loja não parceira não há loja a aceitar (o pedido nasce aceite);
--     accepted_at só está preenchido numa parte dos pedidos.
--   * há poucos pedidos (cerca de 113 entregues em 120 dias em todas as lojas): quase todas as
--     combinações loja × dia × faixa ficam abaixo de 8 e caem para a loja inteira ou para a referência.
--   * não existe carimbo de "o estafeta chegou à loja": a espera dele NA loja não se consegue medir.

-- =============================================================================
-- PARTE 2 · 06/12/2026 · MEDIANA e P80 POR TIPO DE LOJA (revisão de dinheiro, nota 7)
-- Corrido no projeto de produção pela ferramenta de SELECT (só leitura). Janela: 90 dias.
-- Mesmos filtros do robô; o tempo é do pedido à porta (created_at → delivered_at).
-- =============================================================================
with base as (
  select o.id, r.category, o.restaurant_id, o.created_at, o.delivered_at
    from public.orders o join public.restaurants r on r.id = o.restaurant_id
   where o.status = 'delivered' and o.delivered_at is not null
     and o.created_at >= now() - interval '90 days'
     and not coalesce(o.is_test_order, false)
     and o.scheduled_for is null
     and o.service_type in ('restaurant','storeShopping')
     and coalesce(o.order_type,'') <> 'takeaway'
     and o.delivered_at - o.created_at between interval '5 minutes' and interval '180 minutes'
     and not public.is_demo_user(o.user_id)
     and not public.is_demo_restaurant(o.restaurant_id))
select coalesce(category,'(todas)') as tipo, count(*) as n, count(distinct restaurant_id) as lojas,
  round((percentile_cont(0.5) within group (order by extract(epoch from delivered_at-created_at)/60))::numeric,1) as med,
  round((percentile_cont(0.8) within group (order by extract(epoch from delivered_at-created_at)/60))::numeric,1) as p80
from base group by grouping sets ((category),()) order by 1;

-- RESULTADO (06/12/2026, minutos):
--   tipo         n   lojas  mediana   P80    → semente nova (de = mediana a 5; até = P80 a 5 para cima)
--   (todas)      82   15     38,8     59,6
--   restaurant   52   10     39,3     53,9   → 40–55 (era 30–40)      conferido
--   supermarket  22    2     38,1     62,2   → 40–65 (era 45–60)      conferido
--   festas        5    1     61,7     69,2   → 60–70 (era 40–55)      sobe, poucos dados
--   pharmacy      3    2     19,1     28,4   → fica 30–45             poucos dados, não se encurta
--   store, beauty: 0 entregas                → ficam 40–55, por conferir
--
-- NOTA: os pedidos MB WAY de produção contam desde a criação (não há carimbo de "pago"):
-- incluem a espera do cliente a aprovar (em média a aceitação MB WAY é 18,4 min contra 8,1 min
-- em dinheiro). Isto só torna as sementes mais largas, nunca mais curtas.

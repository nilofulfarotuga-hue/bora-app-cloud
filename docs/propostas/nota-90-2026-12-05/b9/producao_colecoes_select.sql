-- B9 · o corpo de descobrir_colecoes corrido em PRODUÇÃO como SELECT simples
-- (05/12/2026, só leitura, nada aplicado). É o corpo da PROPOSTA com 4 trocas,
-- porque em produção ainda não existem a configuração, a tabela nem a função
-- auxiliar:
--   1. p_tudo → true;
--   2. a configuração `descobrir_colecoes` → o mesmo JSON da semente, escrito aqui;
--   3. public._descobrir_num(...) → a mesma conta, escrita por extenso;
--   4. a tabela descobrir_lojas_da_terra → a lista de ids da semente.
-- O resultado está em producao_resultados.txt.
with acesso as materialized (
    -- Só com sessão iniciada (ou o próprio servidor, para conferir à mão).
    select (auth.uid() is not null or session_user = 'postgres') as entra,
           -- "Tudo" (coleções desligadas ou com poucas lojas) só para o admin.
           (true
            and (coalesce(public.is_admin(), false)
                 or (auth.uid() is null and session_user = 'postgres'))) as tudo
  ),
  cfg as materialized (
    select jsonb_build_object('minimo_lojas',3,'maximo_lojas',10,'a_bombar_hoje',jsonb_build_object('ligada',true,'janelas_horas',jsonb_build_array(24,72,168)),'bem_avaliados',jsonb_build_object('ligada',true,'nota_minima',4.0,'avaliacoes_minimas',1),'os_da_terra',jsonb_build_object('ligada',true),'baratos_e_bons',jsonb_build_object('ligada',true,'nota_minima',4.0,'so_metade_mais_barata',true),'novos_no_bora',jsonb_build_object('ligada',true,'dias',60),'para_o_frio',jsonb_build_object('ligada',true,'termos',jsonb_build_array('sopa','caldo','canja','ramen','lasanha','guisado','estufado','cozido','feijoada','chocolate quente'))) as c,
           coalesce((select (s.value #>> '{}') <> 'false' from public.platform_settings s
                      where s.key = 'feature_descobrir'), true) as on_
  ),
  par as materialized (
    select greatest(1, least(20, case when jsonb_typeof(c #> '{minimo_lojas}') = 'number' then (c #>> '{minimo_lojas}')::numeric else 3 end))::int as minimo,
           greatest(3, least(30, case when jsonb_typeof(c #> '{maximo_lojas}') = 'number' then (c #>> '{maximo_lojas}')::numeric else 10 end))::int as maximo,
           greatest(1, least(5, case when jsonb_typeof(c #> '{bem_avaliados,nota_minima}') = 'number' then (c #>> '{bem_avaliados,nota_minima}')::numeric else 4.0 end)) as nota_avaliados,
           greatest(1, least(1000, case when jsonb_typeof(c #> '{bem_avaliados,avaliacoes_minimas}') = 'number' then (c #>> '{bem_avaliados,avaliacoes_minimas}')::numeric else 1 end))::int as min_avaliacoes,
           greatest(1, least(5, case when jsonb_typeof(c #> '{baratos_e_bons,nota_minima}') = 'number' then (c #>> '{baratos_e_bons,nota_minima}')::numeric else 4.0 end)) as nota_baratos,
           coalesce((c #>> '{baratos_e_bons,so_metade_mais_barata}') <> 'false', true) as metade_barata,
           greatest(1, least(365, case when jsonb_typeof(c #> '{novos_no_bora,dias}') = 'number' then (c #>> '{novos_no_bora,dias}')::numeric else 60 end))::int as dias_novos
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
      join (select r.id as restaurant_id, true as da_terra from public.restaurants r where r.id in ('boom-burger-guarda','goola-acai-guarda','jyosmi-sushi-guarda','12aa2cbb-01bd-443b-a17e-633c169d4864','sabores-brasil-guarda','baresi-pastelaria-guarda','mrkebab-guarda','donerkebab-guarda','fuku-sushi-guarda','pizzaria-central-guarda','pordosol-guarda','tiagos-pizza-guarda','amaya-sushi-guarda','davinci-guarda','farmacia-se-guarda','farmacia-teixeira-guarda','farmacia-rego-guarda','a3-guarda')) t on t.restaurant_id = l.id and t.da_terra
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
   order by k.posicao

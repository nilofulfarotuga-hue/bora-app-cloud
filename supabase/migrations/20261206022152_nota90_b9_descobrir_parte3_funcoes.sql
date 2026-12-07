-- Aplicada em produção a 2026-12-06; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- nota-90 B9 Descobrir, parte 3 de 3 (ronda-2h 06/12): funções só de leitura.
create or replace function public._descobrir_num(
  p_cfg jsonb, p_caminho text[], p_recurso numeric, p_min numeric, p_max numeric)
returns numeric
language sql
immutable
set search_path to 'public'
as $function$
  select greatest(p_min, least(p_max,
           case when jsonb_typeof(p_cfg #> p_caminho) = 'number'
                then (p_cfg #>> p_caminho)::numeric
                else p_recurso end));
$function$;

revoke all on function public._descobrir_num(jsonb, text[], numeric, numeric, numeric) from public, anon;
grant execute on function public._descobrir_num(jsonb, text[], numeric, numeric, numeric) to authenticated, service_role;

create or replace function public.descobrir_colecoes(p_tudo boolean default false)
returns table (colecao text, posicao integer, ligada boolean, visivel boolean,
               janela_horas integer, lojas text[])
language sql
stable
security definer
set search_path to 'public'
as $function$
  with acesso as materialized (
    select (auth.uid() is not null or session_user = 'postgres') as entra,
           (coalesce(p_tudo, false)
            and (coalesce(public.is_admin(), false)
                 or (auth.uid() is null and session_user = 'postgres'))) as tudo
  ),
  cfg as materialized (
    select coalesce((select s.value from public.platform_settings s
                      where s.key = 'descobrir_colecoes'
                        and jsonb_typeof(s.value) = 'object'), '{}'::jsonb) as c,
           coalesce((select (s.value #>> '{}') <> 'false' from public.platform_settings s
                      where s.key = 'feature_descobrir'), false) as on_
  ),
  par as materialized (
    select public._descobrir_num(c, '{minimo_lojas}', 3, 1, 20)::int as minimo,
           public._descobrir_num(c, '{maximo_lojas}', 10, 3, 30)::int as maximo,
           public._descobrir_num(c, '{bem_avaliados,nota_minima}', 4.0, 1, 5) as nota_avaliados,
           public._descobrir_num(c, '{bem_avaliados,avaliacoes_minimas}', 1, 1, 1000)::int as min_avaliacoes,
           public._descobrir_num(c, '{baratos_e_bons,nota_minima}', 4.0, 1, 5) as nota_baratos,
           coalesce((c #>> '{baratos_e_bons,so_metade_mais_barata}') <> 'false', true) as metade_barata,
           public._descobrir_num(c, '{novos_no_bora,dias}', 60, 1, 365)::int as dias_novos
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
      join public.descobrir_lojas_da_terra t on t.restaurant_id = l.id and t.da_terra
      left join pedidos_30 p3 on p3.restaurant_id = l.id
  ),
  comida as materialized (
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
   order by k.posicao;
$function$;

comment on function public.descobrir_colecoes(boolean) is
  'nota-90 B9 (05/12/2026): coleções da secção Descobrir. Por coleção, a lista ordenada de ids de loja (só a ordem; nenhuma contagem de pedidos nem dado de cliente). p_tudo = true só para admin: devolve as 6, mesmo desligadas ou com poucas lojas.';

revoke all on function public.descobrir_colecoes(boolean) from public, anon;
grant execute on function public.descobrir_colecoes(boolean) to authenticated, service_role;

create or replace function public.descobrir_lista_do_mercado(
  p_lista text, p_restaurant_id text, p_opcoes integer default 5)
returns jsonb
language sql
stable
set search_path to 'public'
as $function$
  with entra as (
    select (auth.uid() is not null or session_user = 'postgres') as sim,
           coalesce((select (s.value #>> '{}') <> 'false' from public.platform_settings s
                      where s.key = 'feature_descobrir'), false) as ligado
  ),
  lista as (
    select l.slug, l.titulo, l.itens
      from public.listas_prontas l, entra
     where entra.sim and entra.ligado
       and l.slug = p_lista
       and l.ativa
  ),
  loja as (
    select r.id
      from public.restaurants r, entra
     where entra.sim
       and r.id = p_restaurant_id
       and r.approval_status = 'approved'
       and coalesce(r.is_active_admin, true)
       and not coalesce(r.coming_soon, false)
       and not coalesce(r.so_lista_permissao, false)
       and not public.is_demo_restaurant(r.id)
  ),
  itens as (
    select e.ord,
           btrim(coalesce(e.v ->> 'nome', '')) as nome,
           btrim(coalesce(nullif(btrim(coalesce(e.v ->> 'pesquisa', '')), ''), e.v ->> 'nome', '')) as pesquisa,
           public._descobrir_num(e.v, '{unidades}', 1, 1, 20)::int as unidades
      from lista, jsonb_array_elements(lista.itens) with ordinality as e(v, ord)
     where jsonb_typeof(e.v) = 'object'
  ),
  resolvidos as (
    select i.ord, i.nome, i.unidades,
           coalesce((
             select jsonb_agg(z.j order by z.score desc, z.name)
               from (
                 select public.loja_produto_json(p) - 'partner_shelf_price' - 'shelf_price_per_kg' as j, x.score, x.name
                   from public.pesquisa_produtos(i.pesquisa, lj.id, 24) x
                   join public.products p on p.id = x.id
                  where x.match_kind in ('exato', 'comeca', 'texto', 'sinonimo')
                    and p.is_available
                    and p.price > 0
                    and not coalesce(p.sold_by_weight, false)
                    and not coalesce(p.age_restricted, false)
                    and (p.esgotado_ate is null or p.esgotado_ate <= now())
                    and not exists (select 1 from public.product_option_groups g
                                     where g.product_id = p.id)
                  order by x.score desc, x.name
                  limit greatest(1, least(coalesce(p_opcoes, 5), 8))
               ) z), '[]'::jsonb) as opcoes
      from itens i
      cross join loja lj
     where i.nome <> ''
  )
  select case
    when not (select sim from entra) then
      jsonb_build_object('ok', false, 'erro', 'sem_sessao')
    when not (select ligado from entra) then
      jsonb_build_object('ok', false, 'erro', 'desligado')
    when not exists (select 1 from lista) then
      jsonb_build_object('ok', false, 'erro', 'lista_desconhecida')
    when not exists (select 1 from loja) then
      jsonb_build_object('ok', false, 'erro', 'mercado_indisponivel')
    else jsonb_build_object(
      'ok', true,
      'lista', (select slug from lista),
      'titulo', (select titulo from lista),
      'restaurant_id', (select id from loja),
      'itens', coalesce((
        select jsonb_agg(jsonb_build_object(
                 'nome', r.nome, 'unidades', r.unidades, 'opcoes', r.opcoes)
               order by r.ord)
          from resolvidos r), '[]'::jsonb))
  end;
$function$;

comment on function public.descobrir_lista_do_mercado(text, text, integer) is
  'nota-90 B9 (05/12/2026): resolve uma lista pronta no catálogo de um mercado (motor pesquisa_produtos). Por pedido de produto devolve até p_opcoes produtos no formato do catálogo (loja_produto_json); sem produtos com opções, ao peso ou para maiores de 18. Só leitura; não calcula preços.';

revoke all on function public.descobrir_lista_do_mercado(text, text, integer) from public, anon;
grant execute on function public.descobrir_lista_do_mercado(text, text, integer) to authenticated, service_role;

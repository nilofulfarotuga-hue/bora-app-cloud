-- B9 · o corpo de descobrir_lista_do_mercado corrido em PRODUÇÃO como SELECT
-- simples (05/12/2026, só leitura, nada aplicado): a lista "Pequeno-almoço" no
-- Continente. É o corpo da PROPOSTA com a lista escrita aqui (a tabela
-- listas_prontas ainda não existe em produção) e 5 opções por produto. Em vez
-- do JSON inteiro devolve um resumo por linha e o tempo gasto.
-- O resultado está em producao_resultados.txt.
with t0 as materialized (select clock_timestamp() as t),
lista as (
  select 'pequeno-almoco'::text as slug, '[{"nome":"Leite","pesquisa":"leite meio gordo","unidades":1},{"nome":"Pão de forma","pesquisa":"pão de forma","unidades":1},{"nome":"Manteiga","pesquisa":"manteiga com sal","unidades":1},{"nome":"Fiambre","pesquisa":"fiambre fatiado","unidades":1},{"nome":"Queijo","pesquisa":"queijo flamengo fatiado","unidades":1},{"nome":"Cereais","pesquisa":"cereais","unidades":1},{"nome":"Iogurtes","pesquisa":"iogurte natural","unidades":1},{"nome":"Sumo de laranja","pesquisa":"sumo de laranja","unidades":1}]'::jsonb as itens
),
loja as (
  select r.id from public.restaurants r
   where r.id = 'continente-guarda' and r.approval_status = 'approved'
     and coalesce(r.is_active_admin, true) and not coalesce(r.coming_soon, false)
),
itens as (
  select e.ord, btrim(coalesce(e.v ->> 'nome', '')) as nome,
         btrim(coalesce(nullif(btrim(coalesce(e.v ->> 'pesquisa', '')), ''), e.v ->> 'nome', '')) as pesquisa
    from lista, t0, jsonb_array_elements(lista.itens) with ordinality as e(v, ord)
   where jsonb_typeof(e.v) = 'object'
),
resolvidos as materialized (
  select i.ord, i.nome,
         coalesce((
           select jsonb_agg(z.j order by z.score desc, z.name)
             from (
               select public.loja_produto_json(p) as j, x.score, x.name
                 from public.pesquisa_produtos(i.pesquisa, lj.id, 24) x
                 join public.products p on p.id = x.id
                where x.match_kind in ('exato', 'comeca', 'texto', 'sinonimo')
                  and p.is_available and p.price > 0
                  and not coalesce(p.sold_by_weight, false)
                  and not coalesce(p.age_restricted, false)
                  and (p.esgotado_ate is null or p.esgotado_ate <= now())
                  and not exists (select 1 from public.product_option_groups g where g.product_id = p.id)
                order by x.score desc, x.name
                limit 5
             ) z), '[]'::jsonb) as opcoes
    from itens i cross join loja lj
   where i.nome <> ''
)
select r.ord, r.nome, jsonb_array_length(r.opcoes) as n_opcoes,
       r.opcoes -> 0 ->> 'name' as primeira, r.opcoes -> 0 ->> 'price' as preco_catalogo,
       (select jsonb_agg(k) from jsonb_object_keys(r.opcoes -> 0) k) as campos,
       round(extract(epoch from (clock_timestamp() - (select t from t0))) * 1000) as ms_desde_o_inicio
  from resolvidos r order by r.ord;

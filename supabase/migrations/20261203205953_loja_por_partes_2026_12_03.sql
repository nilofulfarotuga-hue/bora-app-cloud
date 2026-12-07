-- Aplicada em produção a 2026-12-03; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Origem: supabase/migrations/20261203213000_loja_por_partes_2026_12_03.sql (igual ao de produção ignorando comentários e espaços).
-- Missão app-leve-sem-fechar (03/12/2026), Bloco 3 — lojas grandes por partes.
--
-- PORQUÊ: ao abrir o Continente a app puxava os 19 997 produtos (20 páginas de
-- 1000) para a memória do telemóvel; num Android de 3 GB o sistema matava a
-- app. Agora, como a Glovo/Uber Eats: ao abrir vêm as secções e os primeiros
-- 12 produtos de cada (1 pedido); cada secção carrega mais ao rolar; a
-- pesquisa continua no servidor (search_products).
--
-- A secção é a MESMA chave que os ecrãs já usavam em memória
-- (category_root, senão category, senão a 1.ª palavra do nome), em minúsculas
-- — a app põe a 1.ª letra em maiúscula. Assim as categorias não partem
-- (lição do build 288).
--
-- Interruptor: platform_settings.loja_por_partes_ativa (não financeiro).
-- false = a app volta ao modo antigo (loja inteira) num toque.
-- Só entram lojas NÃO parceiras com mais de loja_por_partes_minimo_produtos.
--
-- As duas funções são SECURITY INVOKER: a RLS de products aplica-se como
-- nas leituras diretas que a app fazia antes.

create or replace function public.loja_chave_secao(p_root text, p_cat text, p_nome text)
returns text
language sql
immutable
parallel safe
as $$
  select lower(coalesce(nullif(p_root, ''), nullif(p_cat, ''), split_part(coalesce(p_nome, ''), ' ', 1)))
$$;

create index if not exists idx_products_loja_secao_ordem
  on public.products (restaurant_id, public.loja_chave_secao(category_root, category, name), sort_order, id)
  where is_available = true;

-- As 2 linhas do interruptor (loja_por_partes_ativa, loja_por_partes_minimo_produtos)
-- não entram aqui: a trava do modo automático recusa escrever em platform_settings.
-- Estão em docs/missoes/app-leve-sem-fechar-2026-12-03/PROPOSTA_interruptor_loja_por_partes.sql
-- para a Claude.ai aplicar. Sem as linhas, as funções assumem ligado e 1500.

-- Linha de produto para a app: as mesmas colunas que a leitura direta pedia
-- (RestaurantStore._productProjection + deposit_units + sort_order).
create or replace function public.loja_produto_json(p public.products)
returns jsonb
language sql
stable
as $$
  select jsonb_build_object(
    'id', p.id, 'restaurant_id', p.restaurant_id, 'name', p.name,
    'description', p.description, 'price', p.price, 'price_low', p.price_low,
    'partner_shelf_price', p.partner_shelf_price, 'photo_url', p.photo_url,
    'is_available', p.is_available, 'category', p.category,
    'category_root', p.category_root, 'is_popular', p.is_popular,
    'is_on_sale', p.is_on_sale, 'discount_price', p.discount_price,
    'allergens', p.allergens, 'sold_by_weight', p.sold_by_weight,
    'shelf_price_per_kg', p.shelf_price_per_kg, 'diet_tags', p.diet_tags,
    'variable_weight', p.variable_weight, 'deposit_units', p.deposit_units,
    'sort_order', p.sort_order)
$$;

create or replace function public.loja_secoes(p_restaurant_id text, p_por_secao int default 12)
returns jsonb
language plpgsql
stable
set search_path to 'public'
as $$
declare
  v_ativa boolean;
  v_minimo int;
  v_parceira boolean;
  v_total int;
  v_n int := greatest(1, least(coalesce(p_por_secao, 12), 40));
  v_secoes jsonb;
  v_promo jsonb;
  v_pop jsonb;
begin
  select coalesce((value #>> '{}')::boolean, true) into v_ativa
    from platform_settings where key = 'loja_por_partes_ativa';
  if v_ativa is false then
    return jsonb_build_object('por_partes', false, 'motivo', 'desligado');
  end if;

  select coalesce(is_partner, false) into v_parceira from restaurants where id = p_restaurant_id;
  if coalesce(v_parceira, false) then
    return jsonb_build_object('por_partes', false, 'motivo', 'parceira');
  end if;

  select coalesce((value #>> '{}')::int, 1500) into v_minimo
    from platform_settings where key = 'loja_por_partes_minimo_produtos';
  select count(*) into v_total from products
    where restaurant_id = p_restaurant_id and is_available = true;
  if v_total < coalesce(v_minimo, 1500) then
    return jsonb_build_object('por_partes', false, 'motivo', 'pequena', 'total', v_total);
  end if;

  with base as (
    select p.*, loja_chave_secao(p.category_root, p.category, p.name) as chave,
           row_number() over (partition by loja_chave_secao(p.category_root, p.category, p.name)
                              order by p.sort_order nulls last, p.id) as rn
      from products p
     where p.restaurant_id = p_restaurant_id and p.is_available = true
  ), resumo as (
    select chave, count(*) as total,
           (array_agg(photo_url order by (not coalesce(is_popular, false)), sort_order nulls last, id)
              filter (where coalesce(photo_url, '') <> ''))[1] as foto
      from base group by chave
  ), primeira as (
    select chave, sort_order, id from base where rn = 1
  ), subs as (
    select chave, array_agg(category order by m) as subcategorias from (
      select chave, category, min(rn) as m,
             row_number() over (partition by chave order by min(rn)) as k
        from base
       where coalesce(category, '') <> '' and lower(category) <> chave
       group by chave, category
    ) x where k <= 3 group by chave
  ), prods as (
    select b.chave, jsonb_agg(loja_produto_json(p) order by b.rn) as produtos
      from base b join products p on p.id = b.id
     where b.rn <= v_n group by b.chave
  )
  select jsonb_agg(jsonb_build_object(
           'chave', r.chave, 'total', r.total, 'foto', r.foto,
           'subcategorias', coalesce(to_jsonb(s.subcategorias), '[]'::jsonb),
           'produtos', pr.produtos)
         order by f.sort_order nulls last, f.id)
    into v_secoes
    from resumo r
    join primeira f using (chave)
    join prods pr using (chave)
    left join subs s using (chave);

  select coalesce(jsonb_agg(loja_produto_json(p) order by p.sort_order nulls last, p.id), '[]'::jsonb) into v_promo
    from products p
   where p.id in (select id from products where restaurant_id = p_restaurant_id and is_available = true and is_on_sale = true
                  order by sort_order nulls last, id limit 12);
  select coalesce(jsonb_agg(loja_produto_json(p) order by p.sort_order nulls last, p.id), '[]'::jsonb) into v_pop
    from products p
   where p.id in (select id from products where restaurant_id = p_restaurant_id and is_available = true and is_popular = true
                  order by sort_order nulls last, id limit 12);

  return jsonb_build_object(
    'por_partes', true, 'total', v_total, 'por_secao', v_n,
    'secoes', coalesce(v_secoes, '[]'::jsonb),
    'promocoes', v_promo, 'populares', v_pop);
end;
$$;

-- Página seguinte de UMA secção, por cursor (sort_order, id) na mesma ordem
-- (sort_order crescente com os vazios no fim, depois id).
create or replace function public.loja_secao_pagina(
  p_restaurant_id text,
  p_chave text,
  p_depois_sort int default null,
  p_depois_id text default null,
  p_limite int default 60
)
returns jsonb
language sql
stable
set search_path to 'public'
as $$
  select coalesce(jsonb_agg(loja_produto_json(p) order by p.sort_order nulls last, p.id), '[]'::jsonb)
    from products p
   where p.id in (
      select id from products
       where restaurant_id = p_restaurant_id
         and is_available = true
         and loja_chave_secao(category_root, category, name) = lower(p_chave)
         and (
           p_depois_id is null
           or (p_depois_sort is not null and (sort_order > p_depois_sort
                 or (sort_order = p_depois_sort and id > p_depois_id)
                 or sort_order is null))
           or (p_depois_sort is null and sort_order is null and id > p_depois_id)
         )
       order by sort_order nulls last, id
       limit greatest(1, least(coalesce(p_limite, 60), 200))
    )
$$;

grant execute on function public.loja_secoes(text, int) to authenticated;
grant execute on function public.loja_secao_pagina(text, text, int, text, int) to authenticated;

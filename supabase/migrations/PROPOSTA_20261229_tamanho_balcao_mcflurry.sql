-- Missão opcoes-claras-estafeta (29/12/2026, pedido 1fdc75fd — McDonald's).
-- O estafeta via "McFlurry Snickers" sem saber se era o normal ou o Mini.
-- Fonte: https://www.mcdonalds.pt/produtos/sobremesas (lido a 29/12/2026): cada McFlurry® existe também
-- como Mini McFlurry®, produto à parte. O do Bora é o normal (nome e preço do normal no Glovo).
--
-- NÃO se muda products.name: o robo-glovo-restaurantes casa os produtos pelo NOME e o talão também.
-- A regra fica em platform_settings (editável no painel: Configurações) e só diz o TAMANHO A MOSTRAR.
-- Não toca em preços, comissões, pagamentos nem em orders.

insert into public.platform_settings (key, value, description, category)
values (
  'tamanhos_balcao_regras',
  to_jsonb(E'mcdonalds-guarda | mini mcflurry | MINI | NORMAL\nmcdonalds-guarda | mcflurry | NORMAL | MINI'::text),
  'Tamanho que o entregador vê quando o nome do produto não o diz e o balcão tem mais de um (ex.: McFlurry normal e Mini). Uma regra por linha: id da loja | início do nome do produto | tamanho | outros tamanhos do balcão (separados por vírgula). Vale a primeira linha que bater. Para desligar uma regra, põe # no início da linha. Não mexe em preços.',
  'catalogo')
on conflict (key) do nothing;

-- A primeira regra que bate com o produto, ou null. Nunca rebenta: uma regra mal escrita no painel
-- não pode deixar o estafeta sem a lista de compras.
create or replace function public.tamanho_balcao_regra(p_loja text, p_nome text)
 returns jsonb
 language plpgsql
 stable
 set search_path to 'public'
as $function$
declare v jsonb; l text; c text[];
begin
  select value into v from public.platform_settings where key = 'tamanhos_balcao_regras';
  if v is null or jsonb_typeof(v) <> 'string' then return null; end if;
  for l in select t.linha from regexp_split_to_table(v #>> '{}', E'\\r?\\n') with ordinality t(linha, ord) order by t.ord loop
    c := array(select btrim(x.parte) from unnest(string_to_array(l, '|')) with ordinality x(parte, ord) order by x.ord);
    if cardinality(c) >= 3 and c[1] = p_loja and c[2] <> '' and c[3] <> ''
       and starts_with(public.f_unaccent(btrim(coalesce(p_nome, ''))), public.f_unaccent(c[2])) then
      return jsonb_build_object(
        'tamanho', c[3],
        'outros', coalesce((select jsonb_agg(btrim(o)) from unnest(string_to_array(coalesce(c[4], ''), ',')) o where btrim(o) <> ''), '[]'::jsonb));
    end if;
  end loop;
  return null;
exception when others then return null;
end $function$;

revoke all on function public.tamanho_balcao_regra(text, text) from public, anon, authenticated;

create or replace function public.estafeta_info_itens(p_order_id uuid)
 returns jsonb
 language plpgsql
 stable security definer
 set search_path to 'public'
as $function$
declare o record; res jsonb;
begin
  select id, driver_id, assigned_driver_id, helper_driver_id, items into o
  from orders where id = p_order_id::text;
  if o.id is null then return '[]'::jsonb; end if;
  if not (auth.uid() is not distinct from o.driver_id
          or auth.uid()::text is not distinct from o.assigned_driver_id
          or auth.uid() is not distinct from o.helper_driver_id
          or public.is_admin()) then
    raise exception 'sem acesso a este pedido';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
      'product_id', it->>'productId',
      'nome', it->>'name',
      'tamanho', coalesce(rg.regra->>'tamanho', public.tamanho_do_produto(coalesce(p.name, it->>'name'))),
      'foto', p.photo_url,
      'outros_tamanhos', case when rg.regra is not null then rg.regra->'outros' else coalesce((
         select jsonb_agg(distinct public.tamanho_do_produto(s.name))
         from products s
         where p.id is not null
           and s.restaurant_id = p.restaurant_id
           and public.nome_base_produto(s.name) = public.nome_base_produto(p.name)
           and s.id <> p.id and s.is_available
           and public.tamanho_do_produto(s.name) is not null
           and public.tamanho_do_produto(s.name) is distinct from public.tamanho_do_produto(p.name)
      ), '[]'::jsonb) end
    ) order by x.ord), '[]'::jsonb)
  into res
  from jsonb_array_elements(coalesce(o.items,'[]'::jsonb)) with ordinality as x(it, ord)
  left join products p on p.id = x.it->>'productId'
  left join lateral (select public.tamanho_balcao_regra(p.restaurant_id, p.name) as regra) rg on true;
  return res;
end $function$;

create or replace function public.admin_produto_tamanho(p_product_id text)
 returns jsonb
 language plpgsql
 stable security definer
 set search_path to 'public'
as $function$
declare p record; res jsonb; rg jsonb;
begin
  perform public._admin_op_guard();
  select id, name, restaurant_id into p from products where id = p_product_id;
  if p.id is null then return jsonb_build_object('ok', false, 'erro', 'Produto não encontrado.'); end if;
  rg := public.tamanho_balcao_regra(p.restaurant_id, p.name);
  select jsonb_build_object(
      'ok', true,
      'tamanho', coalesce(rg->>'tamanho', public.tamanho_do_produto(p.name)),
      'pela_regra', rg is not null,
      'outros_balcao', coalesce(rg->'outros', '[]'::jsonb),
      'nome_base', public.nome_base_produto(p.name),
      'outros', coalesce((
         select jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name,
                                             'tamanho', public.tamanho_do_produto(s.name),
                                             'disponivel', s.is_available)
                          order by s.name)
         from products s
         where s.restaurant_id = p.restaurant_id
           and s.id <> p.id
           and public.nome_base_produto(s.name) = public.nome_base_produto(p.name)
           and public.tamanho_do_produto(s.name) is not null
           and public.tamanho_do_produto(s.name) is distinct from public.tamanho_do_produto(p.name)
      ), '[]'::jsonb))
  into res;
  return res;
end $function$;

-- 14/12/2026 (Danilo, pedido be861155: estafeta levou Pantene 500 ml em vez de 225 ml).
-- Tamanho do produto tirado do nome (225 ml, 1 kg, 6 x 33 cl, GRANDE...) e deteção de
-- "outros tamanhos" na mesma loja, para o ecrã de compras do estafeta mostrar em grande.
-- Não mexe em preços nem em linhas de products (só funções, índice e RPC de leitura).

create or replace function public.unidade_tamanho(u text) returns text
language sql immutable as $$
 select case when u in ('kg','kgs','quilo','quilos') then 'kg'
   when u ~ '^(g|gr|grs|grama|gramas)$' then 'g'
   when u in ('ml','cl','dl') then u
   when u ~ '^(l|lt|lts|litro|litros)$' then 'L'
   when u ~ '^(un|und|unid|unidade|unidades)$' then 'un'
   when u ~ '^peca' then 'peças' when u ~ '^pedaco' then 'pedaços'
   when u ~ '^capsula' then 'cápsulas'
   else u end $$;

create or replace function public.tamanho_do_produto(p text) returns text
language plpgsql immutable as $$
declare
  n text := public.f_unaccent(coalesce(p,''));
  r text[] := '{}';
  m text[];
  u text := '(kg|kgs|quilos?|gramas?|grs?|g|ml|cl|dl|litros?|lts?|lt|l|unidades|unidade|unid|und|un|pecas|peca|rolos|doses|capsulas|saquetas|comprimidos|toalhitas|pedacos)';
begin
  m := regexp_match(n, '(\d+)\s*[x×]\s*(\d+(?:[.,]\d+)?)\s*'||u||'\M');
  if m is not null then
    r := r || (m[1]||' x '||m[2]||' '||public.unidade_tamanho(m[3]));
  else
    m := regexp_match(n, '\mpack\s*(?:de\s*)?(\d+)');
    if m is not null then r := r || ('pack '||m[1]); end if;
    m := regexp_match(n, '(\d+(?:[.,]\d+)?)\s*'||u||'\M');
    if m is not null then r := r || (m[1]||' '||public.unidade_tamanho(m[2])); end if;
  end if;
  m := regexp_match(n, '\m(pequen[oa]s?|medi[oa]s?|grandes?|familiar)\M');
  if m is not null then
    r := r || upper(case when m[1] ~ '^pequen' then 'pequeno' when m[1] ~ '^medi' then 'médio'
                         when m[1] ~ '^grande' then 'grande' else m[1] end);
  end if;
  return nullif(array_to_string(r,' · '),'');
end $$;

create or replace function public.nome_base_produto(p text) returns text
language plpgsql immutable as $$
declare
  n text := public.f_unaccent(coalesce(p,''));
  u text := '(kg|kgs|quilos?|gramas?|grs?|g|ml|cl|dl|litros?|lts?|lt|l|unidades|unidade|unid|und|un|pecas|peca|rolos|doses|capsulas|saquetas|comprimidos|toalhitas|pedacos)';
begin
  n := regexp_replace(n, '(\d+)\s*[x×]\s*(\d+(?:[.,]\d+)?)\s*'||u||'\M', ' ', 'g');
  n := regexp_replace(n, '\mpack\s*(?:de\s*)?\d+', ' ', 'g');
  n := regexp_replace(n, '(\d+(?:[.,]\d+)?)\s*'||u||'\M', ' ', 'g');
  n := regexp_replace(n, '\m(pequen[oa]s?|medi[oa]s?|grandes?|familiar|embalagem|emb|de|da|do|com|e)\M', ' ', 'g');
  n := regexp_replace(n, '[^a-z0-9]+', ' ', 'g');
  return btrim(regexp_replace(n, '\s+', ' ', 'g'));
end $$;

create index if not exists idx_products_loja_nome_base
  on public.products (restaurant_id, public.nome_base_produto(name));

-- Leitura para o ecrã de compras do estafeta: tamanho em grande + outros tamanhos da mesma loja.
create or replace function public.estafeta_info_itens(p_order_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare o record; res jsonb;
begin
  select id, driver_id, assigned_driver_id, helper_driver_id, items into o
  from orders where id = p_order_id;
  if o.id is null then return '[]'::jsonb; end if;
  if not (auth.uid() is not distinct from o.driver_id
          or auth.uid() is not distinct from o.assigned_driver_id
          or auth.uid() is not distinct from o.helper_driver_id
          or public.is_admin()) then
    raise exception 'sem acesso a este pedido';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
      'product_id', it->>'productId',
      'nome', it->>'name',
      'tamanho', public.tamanho_do_produto(coalesce(p.name, it->>'name')),
      'foto', p.photo_url,
      'outros_tamanhos', coalesce((
         select jsonb_agg(distinct public.tamanho_do_produto(s.name))
         from products s
         where p.id is not null
           and s.restaurant_id = p.restaurant_id
           and public.nome_base_produto(s.name) = public.nome_base_produto(p.name)
           and s.id <> p.id and s.is_available
           and public.tamanho_do_produto(s.name) is not null
           and public.tamanho_do_produto(s.name) is distinct from public.tamanho_do_produto(p.name)
      ), '[]'::jsonb)
    ) order by x.ord), '[]'::jsonb)
  into res
  from jsonb_array_elements(coalesce(o.items,'[]'::jsonb)) with ordinality as x(it, ord)
  left join products p on p.id = x.it->>'productId';
  return res;
end $$;

revoke all on function public.estafeta_info_itens(uuid) from public, anon;
grant execute on function public.estafeta_info_itens(uuid) to authenticated, service_role;

-- KFC: no quiosque a bebida vem antes do complemento (asas) — visto a 03/12/2026 no pedido da Solaidy.
create table if not exists public.bkp_option_groups_kfc_ordem_20261214 as
  select g.* from product_option_groups g join products p on p.id = g.product_id
  where p.restaurant_id = 'kfc-guarda';

with par as (
  select b.id bid, b.sort_order bs, c.id cid, c.sort_order cs
  from product_option_groups b
  join product_option_groups c on c.product_id = b.product_id
  join products p on p.id = b.product_id
  where p.restaurant_id = 'kfc-guarda'
    and b.name ilike 'Escolha a Bebida' and c.name ilike 'Escolhe o Complemento'
    and c.sort_order < b.sort_order)
update product_option_groups g
   set sort_order = case when g.id = par.bid then par.cs else par.bs end
  from par where g.id in (par.bid, par.cid);

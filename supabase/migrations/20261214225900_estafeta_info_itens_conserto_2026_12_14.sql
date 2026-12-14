-- Missão estafeta-nao-se-engana (14/12/2026): conserto de public.estafeta_info_itens.
-- A versão da migração 20261214182806 falhava SEMPRE com "operator does not exist: text = uuid"
-- (provado a 14/12 ~19:40 numa transação desfeita, como o estafeta do pedido be861155):
-- orders.id e orders.assigned_driver_id são TEXT em produção (legado) e eram comparados com uuid.
-- Agora compara como texto. Mesmo resultado, mesmas regras de acesso, só leitura.
-- Prova da consulta corrigida (sem gravar): be861155 → Carapau Médio "MÉDIO" com outros_tamanhos
-- ["PEQUENO"]; Pantene "225 ml" com outros_tamanhos [].
-- APLICAR FORA das horas dos pedidos (AGENTS.md regra 15).

create or replace function public.estafeta_info_itens(p_order_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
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

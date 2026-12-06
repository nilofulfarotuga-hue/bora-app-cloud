-- nota-90 B7 (05/12/2026), aplicado pela Claude.ai com autorização expressa do Danilo às 15:40 ("autorizo as 3 partes da nota-90").
-- Ficheiro original: supabase/migrations/PROPOSTA_20261205_nota90_b7_ordenar_lojas.sql (ramo ai/2026-12-05-nota-90-fase2).
do $nota90_b7$
begin
  if not exists (select 1 from public.platform_settings
                  where key = 'feature_ordenar_lojas') then
    insert into public.platform_settings (key, value, description, category) values
      ('discovery_filters',
       jsonb_build_object(
         'open_now_enabled', true,
         'takeaway_enabled', true,
         'free_delivery_enabled', true,
         'dietary_enabled', false,
         'dietary_tags', jsonb_build_array(),
         'default_sort', 'mais_perto'),
       'Que filtros aparecem ao cliente a procurar lojas (aberto agora, ir buscar, entrega grátis) e a ordem padrão das listas.',
       'delivery')
    on conflict (key) do nothing;

    update public.platform_settings
       set value = value || jsonb_build_object(
             'open_now_enabled', true,
             'takeaway_enabled', true,
             'free_delivery_enabled', true,
             'default_sort', coalesce(value ->> 'default_sort', 'mais_perto')),
           updated_at = now()
     where key = 'discovery_filters'
       and jsonb_typeof(value) = 'object';
  end if;
end
$nota90_b7$;

insert into public.platform_settings (key, value, description, category) values
  ('feature_ordenar_lojas', 'true'::jsonb,
   'Botão "Ordenar" nas listas de restaurantes, mercados, lojas e farmácias da app do cliente (mais perto, mais rápido, mais barato, melhor nota, mais pedidos). Desligado: as listas voltam à ordem de antes. A ordem padrão escolhe-se em Clientes > Filtros de Descoberta. Não muda nenhum valor cobrado ou pago.',
   'cliente')
on conflict (key) do nothing;

create or replace function public.lojas_mais_pedidas(p_dias integer default 90)
returns table (restaurant_id text, posicao integer)
language sql
stable
security definer
set search_path to 'public'
as $function$
  with contagem as (
    select o.restaurant_id, count(*) as n
      from public.orders o
     where o.status = 'delivered'
       and o.restaurant_id is not null
       and not coalesce(o.is_test_order, false)
       and not public.is_demo_order(o)
       and o.created_at >= now() - make_interval(
             days => greatest(7, least(coalesce(p_dias, 90), 365)))
     group by o.restaurant_id
  )
  select c.restaurant_id,
         (dense_rank() over (order by c.n desc))::integer as posicao
    from contagem c
    join public.restaurants r on r.id = c.restaurant_id
   where not coalesce(r.so_lista_permissao, false)
     and not public.is_demo_restaurant(r.id)
     and (auth.uid() is not null or session_user = 'postgres');
$function$;

comment on function public.lojas_mais_pedidas(integer) is
  'nota-90 B7 (05/12/2026): lugar de cada loja em pedidos entregues nos últimos p_dias (1 = a mais pedida), para a ordem "Mais pedidos" das listas do cliente. Só o lugar; nenhuma contagem nem dado de cliente.';

revoke all on function public.lojas_mais_pedidas(integer) from public, anon;
grant execute on function public.lojas_mais_pedidas(integer) to authenticated, service_role;

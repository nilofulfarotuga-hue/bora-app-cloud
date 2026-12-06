-- PROPOSTA (05/12/2026) — missão nota-90-2026-12-05, bloco B7 "Ordenar e filtrar".
-- NÃO aplicada por este bloco: o orquestrador revê e aplica tal como está.
--
-- O QUE FAZ
--   1. Interruptor `feature_ordenar_lojas` (nasce LIGADO): botão "Ordenar" nas
--      listas de restaurantes, mercados, lojas e farmácias da app do cliente
--      (mais perto, mais rápido, mais barato, melhor nota, mais pedidos).
--   2. `discovery_filters`: os três filtros rápidos que já existiam ("Aberto
--      agora", "Ir buscar", "Entrega grátis") passam a ligados e entra a chave
--      `default_sort` (ordem padrão das listas, 'mais_perto'). Só corre na
--      PRIMEIRA aplicação (guarda: o interruptor do ponto 1 ainda não existir);
--      depois disso manda o que o admin gravar em Clientes > Filtros de
--      Descoberta.
--   3. Função `lojas_mais_pedidas(p_dias)`: para a ordem "Mais pedidos". Devolve
--      só o LUGAR de cada loja (1 = a mais pedida) em pedidos entregues nos
--      últimos p_dias (padrão 90; entre 7 e 365). Não devolve contagens, nem
--      clientes, nem moradas, nem valores. Só leitura.
--
-- PORQUÊ
--   Os quatro grandes deixam ordenar a lista; no Bora a lista de restaurantes só
--   saía por nome e a dos mercados por nome ou avaliação. Os filtros rápidos
--   existiam desde 29/10/2026 mas estavam os três desligados em produção
--   (SELECT de 05/12/2026: open_now_enabled, takeaway_enabled e
--   free_delivery_enabled = false), por isso nenhum cliente os via.
--
-- NÃO MEXE EM DINHEIRO: nenhum preço, taxa, comissão, token ou carteira. Não
-- escreve em orders, drivers, wallets, ledger_entries nem bora_tokens.
--
-- SEM ESTA MIGRAÇÃO a app nova funciona na mesma: o interruptor tem valor de
-- recurso "ligado" na app, a ordem padrão é "mais perto", os filtros ficam como
-- o admin os tem, e a opção "Mais pedidos" simplesmente não aparece na folha.
--
-- COMO SE REVERTE
--   drop function if exists public.lojas_mais_pedidas(integer);
--   delete from public.platform_settings where key = 'feature_ordenar_lojas';
--   -- (ou só desligar no painel: Sistema e Configurações > Configurações >
--   --  CLIENTE > feature_ordenar_lojas = false)
--   update public.platform_settings
--      set value = (value - 'default_sort')
--                  || jsonb_build_object('open_now_enabled', false,
--                                        'takeaway_enabled', false,
--                                        'free_delivery_enabled', false),
--          updated_at = now()
--    where key = 'discovery_filters';
--   -- (ou desligar cada filtro em Clientes > Filtros de Descoberta)

-- Ponto 2 do cabeçalho (corre ANTES do interruptor, por causa da guarda).
--    Filtros rápidos sempre à vista + ordem padrão. Só na PRIMEIRA aplicação:
--    a guarda é a linha do interruptor (criada logo a seguir) ainda não existir.
--    Assim, voltar a correr este ficheiro nunca desfaz o que o admin gravar
--    depois em Clientes > Filtros de Descoberta. Uma ordem padrão que o admin
--    já tenha escolhido (default_sort) fica como está.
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

-- Ponto 1 do cabeçalho: o interruptor. ON CONFLICT DO NOTHING: nunca desfaz
--    uma escolha do admin.
insert into public.platform_settings (key, value, description, category) values
  ('feature_ordenar_lojas', 'true'::jsonb,
   'Botão "Ordenar" nas listas de restaurantes, mercados, lojas e farmácias da app do cliente (mais perto, mais rápido, mais barato, melhor nota, mais pedidos). Desligado: as listas voltam à ordem de antes. A ordem padrão escolhe-se em Clientes > Filtros de Descoberta. Não muda nenhum valor cobrado ou pago.',
   'cliente')
on conflict (key) do nothing;

-- Ponto 3 do cabeçalho: lugar de cada loja em pedidos entregues. SECURITY DEFINER porque o cliente
--    não lê os pedidos dos outros; por isso só sai o lugar, nunca a contagem.
--    Ficam de fora: pedidos de teste e de demonstração, lojas de demonstração e
--    lojas escondidas (so_lista_permissao).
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
     -- Só com sessão iniciada (ou o próprio servidor, para conferir à mão).
     and (auth.uid() is not null or session_user = 'postgres');
$function$;

comment on function public.lojas_mais_pedidas(integer) is
  'nota-90 B7 (05/12/2026): lugar de cada loja em pedidos entregues nos últimos p_dias (1 = a mais pedida), para a ordem "Mais pedidos" das listas do cliente. Só o lugar; nenhuma contagem nem dado de cliente.';

-- Nasce fechada a anónimos; só quem tem sessão a chama.
revoke all on function public.lojas_mais_pedidas(integer) from public, anon;
grant execute on function public.lojas_mais_pedidas(integer) to authenticated, service_role;

-- CONFERIR DEPOIS DE APLICAR (só leitura):
--   select * from public.lojas_mais_pedidas() order by posicao, restaurant_id;
--     -- a 05/12/2026 o mesmo SELECT, corrido à mão, deu 15 lojas (1.º continente-guarda).
--   select value from public.platform_settings where key in ('feature_ordenar_lojas','discovery_filters');
--   select has_function_privilege('anon', 'public.lojas_mais_pedidas(integer)', 'execute');  -- false

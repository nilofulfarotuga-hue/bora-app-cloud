-- PROPOSTA OPCIONAL (fecho-2-semanas B-1, 01/01/2027). NÃO APLICADA: é a Claude.ai que revê e aplica.
-- O despacho NÃO tem avaria. O pedido de7f254f (pronto 19:05) foi chamado às 19:00:03, a hora certa: a
-- antecedência é 5 min desde 27/12/2026, a pedido do Danilo (eram 15). A ronda fez a conta com 15 e deu
-- falso alarme às 18:57. O comentário dentro da função do despacho ainda diz "15 min".
-- Para não se repetir: uma função só de leitura que diz a hora certa da chamada, para as rondas
-- perguntarem em vez de fazerem a conta. Não toca em partner_auto_dispatch_ready_orders nem em pedidos.
-- Uso: select public._agendado_parceiro_chama_em(o) from public.orders o where o.id = '…';
create or replace function public._agendado_parceiro_chama_em(o public.orders)
returns timestamptz language sql stable security definer set search_path to '' as $f$
  -- Mesmo ramo do partner_auto_dispatch_ready_orders; null = pedido que não segue esta regra.
  select case when o.scheduled_for is not null
                   and o.service_type = 'restaurant' and coalesce(o.is_partner_store, false)
                   and not public._loja_nao_comida(o.restaurant_id)
                   and not exists (select 1 from public.restaurants r
                                    where r.id = o.restaurant_id and r.entrega_propria)
              then coalesce(public._pedido_agendado_pronto_de(o), o.scheduled_for)
                   - make_interval(mins => greatest(coalesce(
                       (select (s.value #>> '{}')::int from public.platform_settings s
                         where s.key = 'dispatch_antecedencia_pronto_agendado_minutos'), 15), 0))
         end
$f$;
revoke all on function public._agendado_parceiro_chama_em(public.orders) from public, anon, authenticated;
grant execute on function public._agendado_parceiro_chama_em(public.orders) to service_role;
comment on function public._agendado_parceiro_chama_em(public.orders) is
  'Hora a que o despacho chama o estafeta num agendado de restaurante parceiro. Usar antes de dar alarme: a antecedência está em platform_settings.dispatch_antecedencia_pronto_agendado_minutos (5 desde 27/12/2026), não é 15.';

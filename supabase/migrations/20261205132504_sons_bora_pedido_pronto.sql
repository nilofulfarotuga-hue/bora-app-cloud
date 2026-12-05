-- Missão sons-bora-2026-12-05 · B6 (a) — "Pedido pronto na <loja>" ao estafeta, com o som `pronto`.
--
-- ESTADO: APLICADA em produção a 05/12/2026 (depois de `notify-driver-assigned` v16 estar no ar
-- com o tipo `order_ready`). Hoje fica adormecida: ver "O que falta" mais abaixo.
-- Como reverter: apagar o gatilho trg_zz_sons_pedido_pronto e a função.
--
-- O que faz: quando um pedido passa a `readyForPickup` (a loja marcou pronto) e JÁ tem
-- estafeta atribuído, chama a Edge Function `notify-driver-assigned` com type `order_ready`
-- (título "Pedido pronto", texto "Pedido pronto na <loja>"), pelo mesmo caminho dos outros
-- avisos ao estafeta: `public._notify_driver_assigned_http` (pg_net + chave do cofre).
--
-- O que NÃO faz: não muda estado, despacho, valores nem quem é chamado. É só um aviso.
-- Nunca faz falhar o UPDATE do pedido: qualquer erro vira RAISE WARNING (não se cala).
-- Migração só aditiva: uma função nova e um gatilho novo; nada existente é alterado.
--
-- `orders.assigned_driver_id` é TEXT e guarda o user_id do estafeta (regra da identidade).
-- A função Edge confirma que o pedido está mesmo atribuído a esse estafeta antes de enviar.
--
-- O QUE FALTA (medido em produção a 05/12/2026, só leitura):
--   Hoje NENHUM pedido de entrega chega a `readyForPickup`: esse estado é só do takeaway
--   (botão "Marcar como Pronto" → `partner_takeaway_mark_ready`, pedido sem estafeta).
--   Nas entregas a loja diz "fica pronto em X min" ao aceitar e o servidor chama o estafeta
--   a tempo; não existe um "pronto" da loja depois de o estafeta estar atribuído
--   (order_status_events: 0 passagens a readyForPickup em pedidos com estafeta).
--   Por isso este gatilho fica adormecido até a loja ter um sinal de "pedido pronto" nas
--   entregas. Sem esse sinal, o aviso com o som `pronto` não toca a ninguém.

create or replace function public._orders_avisar_estafeta_pedido_pronto()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  begin
    if new.status = 'readyForPickup'
       and old.status is distinct from new.status
       and nullif(new.assigned_driver_id, '') is not null then
      perform public._notify_driver_assigned_http(
        new.assigned_driver_id,
        new.id,
        'order_ready',
        'Pedido pronto',
        'Pedido pronto na ' || coalesce(nullif(btrim(new.vendor_name), ''), 'loja'));
    end if;
  exception when others then
    -- O aviso nunca pode partir o pedido; o erro fica nos logs do banco.
    raise warning '_orders_avisar_estafeta_pedido_pronto(%): %', new.id, sqlerrm;
  end;
  return null;
end;
$function$;

comment on function public._orders_avisar_estafeta_pedido_pronto() is
  'sons-bora 05/12/2026: avisa o estafeta atribuído (notify-driver-assigned, type order_ready) quando o pedido passa a readyForPickup. Só aviso; nunca falha o UPDATE.';

-- Função de gatilho: ninguém a chama à mão.
revoke all on function public._orders_avisar_estafeta_pedido_pronto() from public, anon, authenticated;

create or replace trigger trg_zz_sons_pedido_pronto
  after update of status on public.orders
  for each row
  when (new.status = 'readyForPickup'
        and old.status is distinct from 'readyForPickup'
        and new.assigned_driver_id is not null)
  execute function public._orders_avisar_estafeta_pedido_pronto();

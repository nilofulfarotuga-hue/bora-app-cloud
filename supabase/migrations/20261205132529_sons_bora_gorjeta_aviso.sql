-- Missão sons-bora-2026-12-05 · B6 (b) — "Recebeste uma gorjeta de X €" ao estafeta, com o som `gorjeta`.
--
-- ESTADO: APLICADA em produção a 05/12/2026 (depois de `notify-driver-assigned` v16 estar no ar
-- com o tipo `tip_received`). O gatilho fica na tabela `tips` (registo das gorjetas) mas só LÊ
-- a linha e manda um aviso: não muda valores nem quem recebe. Pedido expresso da missão (B6 b),
-- autorização do Danilo de 05/12/2026 12:13 ("faz o resto ... pra gorjeta, pra tudo").
-- Como reverter: apagar os dois gatilhos trg_zz_sons_gorjeta_* e a função.
--
-- Onde a gorjeta fica confirmada (lido em produção a 05/12/2026):
--   tabela public.tips, coluna status = 'succeeded' (cartão / MB Way). Quem a põe assim:
--     • a função Edge das gorjetas (gorjeta dada DEPOIS da entrega, moment = 'after');
--     • o gatilho do pagamento do pedido (gorjeta do carrinho, cobrada junto).
--   O dono da gorjeta (tips.provider_user_id) só fica certo na entrega: ao passar o pedido a
--   `delivered`, o gatilho que faz a gorjeta acompanhar o pedido grava provider_user_id.
--
-- Regra deste aviso: avisa-se quando a gorjeta está paga E o pedido está entregue:
--   A) gorjeta dada depois da entrega  → no momento em que passa a 'succeeded';
--   B) gorjeta do carrinho (já paga)   → no momento da entrega (a gravação de provider_user_id).
--
-- O que NÃO faz: não mexe em valores, em quem recebe, na função das gorjetas nem no Stripe.
-- Só lê a linha da gorjeta e o estado do pedido, e manda um aviso pelo caminho de sempre
-- (public._notify_driver_assigned_http → notify-driver-assigned, type `tip_received`).
-- Nunca faz falhar a gravação da gorjeta: qualquer erro vira RAISE WARNING.
-- Migração só aditiva: uma função nova e um gatilho novo; nada existente é alterado.
--
-- Fora deste aviso, de propósito:
--   • TVDE (target = 'tvde'): está fechado, não se toca.
--   • Gorjeta em dinheiro ('cash_collected'): o estafeta recebeu-a em mão.
--
-- Valor mostrado: tips.liquido_prestador_cents (o que o estafeta recebe; é o número dos
-- "Meus ganhos"). Na gorjeta dada depois, enquanto a taxa real do Stripe não chega, a coluna
-- usa uma estimativa (25 cênt. + 1,5 %): o aviso pode diferir uns cêntimos do extrato final.

create or replace function public._tips_avisar_gorjeta_recebida()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_cents    integer;
  v_entregue boolean;
begin
  begin
    if new.target is distinct from 'order' or new.order_id is null then return null; end if;
    if new.status is distinct from 'succeeded' or new.provider_user_id is null then return null; end if;
    -- Gorjeta ainda sem dono (pedido sem estafeta): o marcador "sem prestador" não é ninguém.
    if new.provider_user_id = '00000000-0000-0000-0000-000000000000'::uuid then return null; end if;
    -- Gatilho A: só conta a PASSAGEM a paga (um UPDATE que regrava o mesmo status não avisa outra vez).
    if tg_op = 'UPDATE' and tg_name = 'trg_zz_sons_gorjeta_paga'
       and old.status is not distinct from new.status then
      return null;
    end if;

    select (o.status = 'delivered') into v_entregue from public.orders o where o.id = new.order_id;
    if not coalesce(v_entregue, false) then return null; end if;

    v_cents := coalesce(new.liquido_prestador_cents, new.amount_cents);
    if coalesce(v_cents, 0) <= 0 then return null; end if;

    perform public._notify_driver_assigned_http(
      new.provider_user_id::text,
      new.order_id,
      'tip_received',
      'Gorjeta recebida',
      'Recebeste uma gorjeta de '
        || replace(to_char(v_cents / 100.0, 'FM999999990.00'), '.', ',') || ' €');
  exception when others then
    -- O aviso nunca pode partir a gravação da gorjeta; o erro fica nos logs do banco.
    raise warning '_tips_avisar_gorjeta_recebida(%): %', new.id, sqlerrm;
  end;
  return null;
end;
$function$;

comment on function public._tips_avisar_gorjeta_recebida() is
  'sons-bora 05/12/2026: avisa o estafeta (notify-driver-assigned, type tip_received) quando a gorjeta de um pedido está paga e o pedido entregue. Só aviso; não mexe em valores; nunca falha a gravação.';

revoke all on function public._tips_avisar_gorjeta_recebida() from public, anon, authenticated;

-- A) passa a paga (INSERT já paga, ou UPDATE de status para 'succeeded').
create or replace trigger trg_zz_sons_gorjeta_paga
  after insert or update of status on public.tips
  for each row
  when (new.status = 'succeeded' and new.target = 'order')
  execute function public._tips_avisar_gorjeta_recebida();

-- B) já estava paga e o pedido acaba de ser entregue (a entrega grava provider_user_id).
--    Um gatilho só para a coluna provider_user_id: não dispara quando só o status muda.
create or replace trigger trg_zz_sons_gorjeta_entregue
  after update of provider_user_id on public.tips
  for each row
  when (new.status = 'succeeded' and old.status = 'succeeded' and new.target = 'order')
  execute function public._tips_avisar_gorjeta_recebida();

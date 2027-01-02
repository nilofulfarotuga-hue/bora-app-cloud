-- PROPOSTA (fecho-2-semanas B-3, 01/01/2027). NÃO APLICADA: é a Claude.ai que revê e aplica.
-- A tarefa que fecha sozinha as lavagens entregues há mais de 24 h JÁ EXISTE desde 25/12/2026
-- (cron 'carwash-auto-confirm' → _carwash_cron_auto_confirm, migração avaliar_servicos) e o ensaio
-- provou que funciona. Não se cria outra. Só ficou presa a 6418e64b, entregue a 24/12 às 18:34:
-- a tarefa só conta entregas a partir de 25/12 14:30, de propósito ("as de antes ficam à espera do cliente").
-- Isto fecha essa única lavagem com a função de sempre, _carwash_complete(…, true): estado completed,
-- pagamento em dinheiro 'cash_pending', +1 lavagem feita, tokens já configurados (cliente 60, lavador 40).
-- Nenhum valor muda. Atenção de quem aplica: completed_at fica com a hora de aplicar, por isso entra no
-- acerto dessa semana; o lavador recebe um aviso. Correr duas vezes não repete nada.
do $mig$
declare
  v_id constant uuid := '6418e64b-d088-4b8a-ad26-de47d99f9cb9';
  v_horas int := public._carwash_setting_int('carwash_auto_confirm_hours', 24);
begin
  if exists (select 1 from public.carwash_bookings
              where id = v_id and status = 'delivered'
                and delivered_at < now() - make_interval(hours => v_horas)) then
    perform public._carwash_complete(v_id, true);
  end if;
end $mig$;

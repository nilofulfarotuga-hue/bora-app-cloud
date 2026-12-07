-- APLICADA como 20261207144241_nota90_b38_parte3_cron (ver supabase/migrations/20261207144241_nota90_b38_parte3_cron.sql)
-- PROPOSTA — nota-90-2026-12-05 · bloco B38 · Pede por telefone e paga um familiar
-- PARTE 3 de 3: o cron. NÃO APLICADA.
--
-- ⚠️ ISTO MEXE EM PAGAMENTO/DINHEIRO (o bloco). Esta parte só agenda: de 2 em 2 minutos o banco
-- chama pedido_telefone_cron(), que só acorda a Edge pedido-telefone quando há pedidos por
-- telefone a meio ou mensagens por enviar. Com o interruptor desligado não há nenhum.
-- cron.schedule com o MESMO nome atualiza o trabalho que lá estiver: aplicar duas vezes deixa
-- 1 trabalho, nunca 2. Nada se apaga.
--
-- COMO SE REVERTE
--   select cron.unschedule('pedido-telefone-sincronizar');   (ver REVERTER_b38.sql)
do $$
begin
  if exists (select 1 from pg_namespace where nspname = 'cron') then
    perform cron.schedule('pedido-telefone-sincronizar', '*/2 * * * *',
      'select public.pedido_telefone_cron()');
  end if;
end $$;

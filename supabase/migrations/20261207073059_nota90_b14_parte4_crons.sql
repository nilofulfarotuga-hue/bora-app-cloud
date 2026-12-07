-- Aplicada em produção a 2026-12-07; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Origem: supabase/migrations/PROPOSTA_20261206_nota90_b14_parte4_crons.sql (texto igual ao de produção).
-- PROPOSTA — nota-90-2026-12-05 · bloco B14 · Presente e cartão-presente
-- VERSÃO SEM APAGAR NADA (06/12/2026, ordem da Claude.ai das 21:15) · PARTE 4 de 4: os 4 crons
--
-- ⚠️ ISTO MEXE EM PAGAMENTO/DINHEIRO (parte B, cartão-presente). NÃO APLICADA.
-- Autorização: Danilo, 05/12/2026 10:02, "Eu autorizo fazer o que mexe com o
-- dinheiro aí", só com os valores do bloco (10, 20, 50 € ou valor livre entre
-- 5 € e 150 €; validade 24 meses). Interruptores nascem DESLIGADOS.
--
-- ESTA PARTE
--   Agenda os 4 crons (expirar, confirmar pagamentos a meio, devoluções vistas na
--   Stripe, limpeza RGPD dos presentes). Com os interruptores desligados não fazem nada.
--
-- PORQUÊ ESTA VERSÃO
--   A ronda das 20:25 (e2e_log 24304) não conseguiu aplicar a versão de 05/12: o
--   Supabase pediu confirmação humana porque ela apagava e recriava a função oficial
--   da carteira (mudava-lhe a assinatura) e a restrição dos tipos da carteira. Esta
--   versão não apaga nada: nenhuma função, gatilho, tabela, política, índice, coluna ou
--   restrição que já exista é apagada ou trocada; não se tira permissão a nada que já
--   exista (só se fecham as funções e tabelas NOVAS, que nascem abertas no Supabase).
--   A função oficial da carteira fica igual; o cartão credita por uma função NOVA,
--   public.wallet_credit_gift_card (parte 2).
--   Idempotente: cada parte pode correr duas vezes sem mudar nada.
--
-- ORDEM DE APLICAÇÃO (impressões digitais em
--   docs/propostas/nota-90-2026-12-05/b14-b15-*/PARTES.md)
--   1. PROPOSTA_20261206_nota90_b14_parte1_presente.sql
--   2. PROPOSTA_20261206_nota90_b14_parte2_cartao_tabelas_carteira.sql
--   3. PROPOSTA_20261206_nota90_b14_parte3_cartao_funcoes.sql
--   4. PROPOSTA_20261206_nota90_b14_parte4_crons.sql
--   Depois: deploy das Edge cartao-presente-pagamento e cartao-presente-confirmar
--   (não mudaram: nunca chamaram a carteira), prova em rollback
--   (b14-b15-*/PROVA_EM_ROLLBACK_b14.sql) e só então ligar os interruptores.
--
-- NÃO TOCA
--   orders (só lê), drivers (só lê), ledger_entries, bora_tokens, payouts,
--   post_order_to_ledger, apply_order_financial_split, _create_order_core,
--   quote_order_pricing, finalizePurchase, stripe-webhook, wallet_credit_generic,
--   wallet_transactions_kind_check. Nenhum preço, taxa, comissão ou ganho muda.
--
-- COMO SE REVERTE
--   Desligar já, sem migração:
--     select public.admin_update_setting('feature_cartao_presente', 'false'::jsonb);
--     select public.admin_update_setting('feature_enviar_presente', 'false'::jsonb);
--   Desfazer o esquema: b14-b15-*/REVERTER_b14.sql (recusa correr com cartões
--   pagos por resgatar; as linhas já creditadas na carteira ficam sempre).

-- ════════════════════════════════════════════════════════════════════════════
-- Cron (só onde o pg_cron existe). cron.schedule com o MESMO nome atualiza o
-- trabalho que lá estiver: aplicar duas vezes deixa 4 trabalhos, nunca 8.
-- ════════════════════════════════════════════════════════════════════════════
do $$
begin
  if exists (select 1 from pg_namespace where nspname = 'cron') then
    perform cron.schedule('cartao-presente-devolucoes-stripe', '41 * * * *',
      'select public.cartao_presente_cron_devolucoes()');
    perform cron.schedule('cartao-presente-expirar', '7 4 * * *',
      'select public.cartao_presente_expirar()');
    perform cron.schedule('cartao-presente-confirmar-pendentes', '*/15 * * * *',
      'select public.cartao_presente_cron_confirmar()');
    perform cron.schedule('presentes-rgpd-limpeza', '23 4 * * *',
      'select public.presente_limpar_dados_antigos()');
  end if;
end $$;

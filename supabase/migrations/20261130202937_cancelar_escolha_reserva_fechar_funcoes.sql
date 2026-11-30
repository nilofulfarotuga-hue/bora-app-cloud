-- 30/11/2026 — missão cancelar-escolha-reserva-2026-11-30: a prova 5 do documento de aplicação exige que as
-- funções novas fiquem fechadas a anon e authenticated. O REVOKE ... FROM PUBLIC das migrações não chega
-- neste projeto (os privilégios por defeito dão EXECUTE a authenticated). Fecha-as: só o service_role.
-- Aplicada pela Claude.ai a 30/11/2026 (versão 20261130202937).
REVOKE EXECUTE ON FUNCTION public._texto_destino_reembolso(text, text, text, numeric, numeric, integer, text) FROM anon, authenticated;
REVOKE EXECUTE ON FUNCTION public._cron_alerta_cancelamento_por_aprovar() FROM anon, authenticated;
REVOKE EXECUTE ON FUNCTION public._reserva_cartao_chamar(text, text) FROM anon, authenticated;
REVOKE EXECUTE ON FUNCTION public._cron_reserva_cartao_varrer() FROM anon, authenticated;
REVOKE EXECUTE ON FUNCTION public._orders_reserva_cartao_avanca() FROM anon, authenticated;

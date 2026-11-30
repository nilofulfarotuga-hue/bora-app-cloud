-- 30/11/2026 — missão cancelar-escolha-reserva-2026-11-30. _texto_destino_reembolso é só texto (IMMUTABLE, não
-- lê nem escreve nada). O gatilho _notify_on_order_cancel não é SECURITY DEFINER: quando o cancelamento corre
-- na sessão de um utilizador autenticado, o gatilho precisa de poder chamar esta função para o aviso dizer o
-- destino do dinheiro (sem isto o aviso sai na mesma, mas sem a frase). Fica aberta a authenticated; anon não.
-- Aplicada pela Claude.ai a 30/11/2026 (versão 20261130202953).
GRANT EXECUTE ON FUNCTION public._texto_destino_reembolso(text, text, text, numeric, numeric, integer, text) TO authenticated;

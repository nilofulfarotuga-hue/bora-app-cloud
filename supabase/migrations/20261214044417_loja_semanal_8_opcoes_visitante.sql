-- 14/12/2026 (Claude.ai, teste do link do Guarda FC sem conta): quem vê a app
-- sem conta (visitante ou link do site) recebia "permission denied" em
-- entrega_semanal_opcoes e o carrinho caía no carrinho normal (takeaway,
-- alergénios, sem janela de entrega). A função só lê a configuração pública
-- da loja (janelas, taxas, levantar); não usa auth.uid() nem mexe em nada.
-- Aplicada em produção pela Claude.ai a 14/12/2026 04:44 (versão 20261214044417).
grant execute on function public.entrega_semanal_opcoes(text) to anon;

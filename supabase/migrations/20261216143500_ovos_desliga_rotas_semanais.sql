-- 16/12/2026 (Claude.ai, aplicado em produção às 14:40 junto com 20261216130000): a loja Ovos Fulfaro passou a
-- entrega própria; o sistema antigo de rotas semanais (loja_entrega_semanal, cron entrega-semanal-rotas) deixava
-- de fazer sentido e chegou a pôr o pedido das 14h na conta de estafeta da Bora às 13:00. Desligado só nos Ovos.
-- Antes (13:30) o rota_minimo_estafeta dos Ovos tinha passado de 3 para 9999 para nunca oferecer a rota a estafetas.
UPDATE public.loja_entrega_semanal SET rota_minimo_estafeta = 9999, ligado = false
 WHERE restaurant_id = 'ovos-frescos-guarda';

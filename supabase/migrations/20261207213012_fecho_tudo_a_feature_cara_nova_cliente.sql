-- 07/12/2026 — missão fecho-tudo-2026-12-07, bloco A ("cara nova da app do
-- cliente", desenho aprovado pelo Danilo a 07/12).
--
-- O QUE FAZ
--   Cria UM interruptor em public.platform_settings, A NASCER DESLIGADO:
--     feature_cara_nova_cliente — liga a cara nova nos 4 ecrãs do cliente
--     (Início, Loja, Carrinho, Acompanhar o pedido): verde escuro #0F5132,
--     fundo creme #FBF7F1, títulos em Space Grotesk, laranja só no botão
--     principal. Só faz efeito com o feature_visual_v2 ligado.
--
-- PORQUÊ
--   É uma troca de pele, não de lógica: o caminho do pedido, os botões e as
--   categorias da página inicial ficam iguais. Nasce desligado para o chefe
--   o ligar só depois do CI verde.
--
-- NÃO MEXE EM DINHEIRO: nenhum preço, taxa, comissão, token ou carteira. Só
-- acrescenta uma linha de configuração (verdadeiro/falso). Não cria funções,
-- não muda permissões, não toca noutra tabela.
--
-- SEM ESTA MIGRAÇÃO a app funciona na mesma: o interruptor tem valor de
-- recurso "desligado" na app (lib/services/interruptores_app.dart).
--
-- IDEMPOTENTE: "on conflict (key) do nothing" — correr outra vez nunca
-- desfaz o que o admin tiver gravado no painel.
--
-- COMO SE LIGA
--   Painel admin > Sistema e Configurações > Configurações > CLIENTE >
--   feature_cara_nova_cliente.
--
-- COMO SE REVERTE
--   Desligar no painel (false) — os 4 ecrãs voltam ao visual v2 na abertura
--   seguinte. Para apagar de vez:
--     delete from public.platform_settings where key = 'feature_cara_nova_cliente';

insert into public.platform_settings (key, value, description, category) values
  ('feature_cara_nova_cliente',
   'false'::jsonb,
   'Cara nova da app do cliente (Início, Loja, Carrinho, Acompanhar o pedido): verde escuro, fundo creme, títulos em Space Grotesk e laranja só no botão principal. Só funciona com o feature_visual_v2 ligado. Desligado = os ecrãs ficam como estão.',
   'cliente')
on conflict (key) do nothing;

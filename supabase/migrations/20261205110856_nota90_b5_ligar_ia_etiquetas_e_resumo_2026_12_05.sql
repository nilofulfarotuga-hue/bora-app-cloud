-- nota-90-2026-12-05, Bloco 5: ligar a IA das etiquetas do menu e do resumo das avaliações.
-- Custo medido no livro ia_gastos (Claude Haiku, linhas reais sem cache, 20 dias: 165 chamadas,
-- 93 225 tokens de entrada + 25 660 de saída = 0,0222 USD; uma chamada de ~300 tokens de entrada e
-- 12 de saída custa 0,000035 USD):
--   etiquetas: cerca de 0,00004 USD por prato. Maior restaurante parceiro hoje (58 pratos) = 0,002 USD;
--              os 7 restaurantes parceiros juntos (161 pratos com descrição) = menos de 0,01 USD.
--   resumo:    no máximo 60 comentários de 400 letras = cerca de 0,001 USD por resumo, no máximo 1 por
--              dia por loja. Hoje nenhuma loja tem 3 comentários, por isso o custo de arranque é zero.
-- O gasto do mês por robô (edge-etiquetas-menu, edge-resumo-avaliacoes) já aparece no painel admin,
-- em Motores de IA, "Gasto por robô (este mês)".
-- Não são definições de preço: são interruptores de funcionalidade (categoria partners).
update public.platform_settings
   set value = 'true'::jsonb,
       description = 'Deixar a IA sugerir as etiquetas do menu a partir da descrição do prato. O parceiro corrige no ecrã dos produtos. Ligado a 05/12/2026: custa cerca de 0,00004 USD por prato (Claude Haiku).'
 where key = 'feature_etiquetas_menu_ia';

update public.platform_settings
   set value = 'true'::jsonb,
       description = 'Resumo das avaliações escrito por IA no painel do parceiro. Ligado a 05/12/2026: cerca de 0,001 USD por resumo, no máximo 1 por dia por loja (Claude Haiku).'
 where key = 'feature_resumo_avaliacoes_ia';

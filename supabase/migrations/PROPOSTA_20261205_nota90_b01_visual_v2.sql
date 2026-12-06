-- PROPOSTA (05/12/2026) — missão nota-90-2026-12-05, bloco B0.1 parte A
-- "Sistema visual v2, modo escuro e letra grande".
-- NÃO aplicada por este bloco: o orquestrador revê e aplica tal como está.
--
-- O QUE FAZ
--   Cria três interruptores em public.platform_settings, os TRÊS A NASCER
--   DESLIGADOS:
--     1. feature_visual_v2   — liga o visual novo da app (tema "v2 claro":
--        fundos quentes, uma só escala de cantos e de sombras, cartões com
--        mais respiro, categorias da página inicial a respirar).
--     2. feature_modo_escuro — mostra em Perfil > Aparência a escolha
--        Automático / Claro / Escuro e deixa a app seguir o modo escuro do
--        telemóvel. Só faz efeito com o feature_visual_v2 ligado.
--     3. feature_letra_grande — mostra em Perfil > Tamanho da letra a escolha
--        Normal / Grande / Muito grande (fator 1,0 / 1,15 / 1,3 por cima da
--        letra do telemóvel). Independente do visual v2 (06/12/2026).
--
-- PORQUÊ
--   Regra de ouro da Fase 0: com os interruptores desligados a app fica
--   EXATAMENTE como está hoje. O desenho novo entra por cima, atrás de um
--   interruptor, e só se liga quando o Danilo vir as fotos (Fase 6).
--
-- NÃO MEXE EM DINHEIRO: nenhum preço, taxa, comissão, token ou carteira. Só
-- acrescenta três linhas de configuração (verdadeiro/falso). Não cria funções,
-- não muda permissões, não toca noutra tabela.
--
-- SEM ESTA MIGRAÇÃO a app nova funciona na mesma: os três interruptores têm
-- valor de recurso "desligado" na app (lib/services/interruptores_app.dart),
-- por isso sem as linhas a app fica no visual de sempre.
--
-- IDEMPOTENTE: "on conflict (key) do nothing" — correr outra vez nunca
-- desfaz o que o admin tiver gravado no painel.
--
-- COMO SE LIGA (depois de aplicada)
--   Painel admin > Sistema e Configurações > Configurações > CLIENTE >
--   feature_visual_v2 / feature_modo_escuro / feature_letra_grande.
--
-- COMO SE REVERTE
--   Desligar no painel (as três chaves a false) — volta tudo ao visual de
--   sempre na abertura seguinte da app. Para apagar de vez:
--     delete from public.platform_settings
--      where key in ('feature_visual_v2', 'feature_modo_escuro', 'feature_letra_grande');

insert into public.platform_settings (key, value, description, category) values
  ('feature_visual_v2',
   'false'::jsonb,
   'Visual novo da app (v2): fundos quentes, cantos e sombras numa só escala, cartões com mais respiro e categorias da página inicial a respirar. Desligado = a app fica igual à de sempre.',
   'cliente'),
  ('feature_modo_escuro',
   'false'::jsonb,
   'Modo escuro: mostra em Perfil > Aparência a escolha Automático / Claro / Escuro. Só funciona com o feature_visual_v2 ligado. Desligado = a app fica sempre clara.',
   'cliente'),
  ('feature_letra_grande',
   'false'::jsonb,
   'Letra grande: mostra em Perfil > Tamanho da letra a escolha Normal / Grande / Muito grande (multiplica a letra do telemóvel). Independente do visual v2. Desligado = a letra é a do telemóvel, como sempre.',
   'cliente')
on conflict (key) do nothing;

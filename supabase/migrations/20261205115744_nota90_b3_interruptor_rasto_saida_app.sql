-- Missão nota-90-2026-12-05, bloco B3 (fechos da app no telemóvel do estafeta).
-- Aplicada em produção a 05/12/2026 pelo orquestrador da missão, depois de rever (é idempotente).
--
-- O QUE FAZ
--   Cria o interruptor `saida_app_guardar_rasto` em platform_settings (ligado).
--   Com ele ligado, a linha que a app grava em debug_crash_logs quando percebe
--   que fechou sozinha (screen = 'saida_app') passa a levar o rasto na coluna
--   stack_trace: a exceção Java/Kotlin que matou o processo, ou o rasto que o
--   Android guardou de um ANR ou de um crash nativo (no máximo 6000 letras).
--   Desligado, a linha segue como até hoje (motivo, importância, memória).
--
-- PORQUÊ
--   Os 17 fechos CRASH do Galaxy A36 de um estafeta (03/12 e 05/12) chegaram
--   sem uma linha que dissesse onde rebentou. A app nova traz essa linha; o
--   interruptor é a forma de a calar no painel sem publicar outra versão
--   (painel admin > Configurações > operacao). A app lê-o por get_setting,
--   aberta a anon, por isso is_secret fica a false (é o valor por omissão).
--
-- NÃO MEXE em dinheiro, em pedidos, em estafetas nem em funções: é uma linha
-- de configuração. A função log_client_crash já corta o stack_trace aos 8000.
--
-- COMO SE REVERTE
--   Desligar (fica a linha):
--     update public.platform_settings set value = 'false'::jsonb
--      where key = 'saida_app_guardar_rasto';
--   Tirar de vez (a app assume ligado quando a linha não existe):
--     delete from public.platform_settings where key = 'saida_app_guardar_rasto';

insert into public.platform_settings (key, value, description, category)
values (
  'saida_app_guardar_rasto',
  'true'::jsonb,
  'Quando a app percebe que fechou sozinha, manda também o rastro (stack trace: onde o código quebrou ou ficou preso) para o quadro "Erros da app > Fechos da app". Desligar = a linha do fecho continua a chegar, mas sem o rastro.',
  'operacao'
)
on conflict (key) do nothing;

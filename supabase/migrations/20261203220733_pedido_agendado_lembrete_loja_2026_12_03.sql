-- Aplicada em produção a 2026-12-03; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Aplica a PARTE 3 da pagina sql-pedido-agendado-pronto-2026-12-03 (revista pela Claude.ai 03/12 22:12; md5 do texto 48abc8f4b357f9d604bda1ea0aaf6830).
DO $x$
DECLARE s text; i int;
BEGIN
  SELECT conteudo INTO s FROM public.claude_ai_memoria WHERE pagina = 'sql-pedido-agendado-pronto-2026-12-03';
  i := strpos(s, 'create or replace function public._pedido_agendado_pronto_de');
  IF i = 0 OR md5(substr(s, i)) <> '48abc8f4b357f9d604bda1ea0aaf6830' THEN
    RAISE EXCEPTION 'texto da PARTE 3 mudou depois da revisao';
  END IF;
  EXECUTE substr(s, i);
END
$x$;

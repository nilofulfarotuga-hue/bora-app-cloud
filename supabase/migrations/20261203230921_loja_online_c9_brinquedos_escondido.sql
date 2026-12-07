-- Aplicada em produção a 2026-12-03; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- C9 brinquedos (escondido, publico=false), ficheiro docs/propostas/loja-online-2026-12-03/C9-brinquedos.sql do commit 37e6ca54
-- (Juiz 4/10 com consertos + Refinador 8/10). Revisto pela Claude.ai 03/12 23:12; md5 ec9a3e0f1922387996947b7eda05c3dd.
DO $x$
DECLARE s text;
BEGIN
  SELECT content INTO s FROM net._http_response WHERE id = 70526 AND status_code = 200;
  IF s IS NULL OR md5(s) <> 'ec9a3e0f1922387996947b7eda05c3dd' THEN
    RAISE EXCEPTION 'C9: ficheiro em falta ou diferente do revisto';
  END IF;
  EXECUTE s;
END
$x$;

-- JÁ APLICADA EM PRODUÇÃO a 07/12/2026 (Claude.ai por MCP). Cópia para o histórico.
-- Bug: estafetas com drivers.id <> drivers.user_id (24 de 29) recebiam NOT_A_DRIVER ao converter tokens (caso Valdemir).
do $$
declare d text;
begin
  d := pg_get_functiondef('public.driver_convert_tokens'::regproc);
  d := replace(d, 'IF NOT EXISTS (SELECT 1 FROM drivers WHERE id = v_driver_id) THEN', 'IF NOT EXISTS (SELECT 1 FROM drivers WHERE user_id = v_driver_id OR id = v_driver_id) THEN');
  execute d;
  d := pg_get_functiondef('public.driver_tokens_conversao_estado'::regproc);
  d := replace(d, 'IF NOT EXISTS (SELECT 1 FROM drivers WHERE id = v_uid) THEN', 'IF NOT EXISTS (SELECT 1 FROM drivers WHERE user_id = v_uid OR id = v_uid) THEN');
  execute d;
end $$;

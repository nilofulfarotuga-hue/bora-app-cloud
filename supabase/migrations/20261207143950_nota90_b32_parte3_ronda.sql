-- Aplicada em produção a 2026-12-07; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Origem: supabase/migrations/PROPOSTA_20261206_nota90_b32_parte3_ronda.sql (texto igual ao de produção).
-- =============================================================================
-- PROPOSTA (NÃO aplicada em produção) — nota-90 B32, 06/12/2026 — PARTE 3 de 3
-- BORA+ : ronda de hora a hora que confere as assinaturas na Stripe (renovações, cobranças
-- falhadas, fim do período de quem cancelou). Sem ela, uma renovação paga só aparece quando
-- o cliente abre o Perfil > Bora+.
--
-- Aplicar DEPOIS de publicar a Edge Function bora-mais (a ronda chama a ação 'conferir').
-- Sem DROP, sem REVOKE sobre coisas que já existem. cron.schedule com o MESMO nome atualiza o
-- trabalho (aplicar 2 vezes = 1 trabalho). Com feature_bora_mais desligado e ninguém assinado
-- não chama nada.
--
-- REVERTER (em comentário): select cron.unschedule('bora-mais-conferir');
-- =============================================================================

CREATE OR REPLACE FUNCTION public.bora_mais_cron_conferir()
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $fn$
DECLARE
  v_url text;
  v_key text;
  v_req bigint;
BEGIN
  IF NOT (session_user IN ('postgres', 'supabase_admin') OR public.is_admin()) THEN
    RAISE EXCEPTION 'admin_required' USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.bora_mais_por_conferir(1)) THEN
    RETURN NULL;
  END IF;
  SELECT decrypted_secret INTO v_url FROM vault.decrypted_secrets WHERE name = 'project_url' LIMIT 1;
  SELECT decrypted_secret INTO v_key FROM vault.decrypted_secrets WHERE name = 'service_role_key' LIMIT 1;
  IF v_url IS NULL OR v_key IS NULL THEN
    RAISE WARNING '[bora_mais_cron_conferir] segredos do vault em falta';
    RETURN NULL;
  END IF;
  SELECT net.http_post(
    url := v_url || '/functions/v1/bora-mais',
    headers := jsonb_build_object('Content-Type', 'application/json', 'Authorization', 'Bearer ' || v_key),
    body := '{"acao":"conferir"}'::jsonb,
    timeout_milliseconds := 55000
  ) INTO v_req;
  RETURN v_req;
END
$fn$;
REVOKE ALL ON FUNCTION public.bora_mais_cron_conferir() FROM PUBLIC, anon, authenticated;

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_namespace WHERE nspname = 'cron') THEN
    PERFORM cron.schedule('bora-mais-conferir', '17 * * * *', 'select public.bora_mais_cron_conferir()');
  END IF;
END $$;

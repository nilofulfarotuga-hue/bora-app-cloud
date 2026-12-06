-- 05/12/2026 · missão sons-bora-2026-12-05 (bloco B4 e B7).
--
-- 1) Cada aparelho passa a dizer que versão da app tem (`app_build`): o
--    Android grava o versionCode, o iPhone o número do build do CI. Só a app
--    com os sons novos grava este valor; quem não o tem recebe exactamente os
--    avisos de sempre (ver supabase/functions/_shared/sons.ts).
-- 2) Interruptor `ios_alerta_critico_ativo` (nasce DESLIGADO): quando a Apple
--    aprovar a licença "Critical Alerts", as ofertas e o pedido novo do
--    parceiro passam a tocar com o botão de silêncio ligado.
--
-- Só acrescenta: 4 colunas, 1 função nova e 1 linha de definição. Não muda
-- nenhuma função existente (o registo do aparelho, `register_push_token`,
-- fica como está) nem nenhum valor de dinheiro.
-- Como reverter: ALTER TABLE ... DROP COLUMN app_build nas 4 tabelas,
-- DROP FUNCTION public.push_token_gravar_build(text, integer) e apagar a linha
-- `ios_alerta_critico_ativo` de platform_settings.

ALTER TABLE public.driver_push_tokens   ADD COLUMN IF NOT EXISTS app_build integer;
ALTER TABLE public.client_push_tokens   ADD COLUMN IF NOT EXISTS app_build integer;
ALTER TABLE public.partner_push_tokens  ADD COLUMN IF NOT EXISTS app_build integer;
ALTER TABLE public.provider_push_tokens ADD COLUMN IF NOT EXISTS app_build integer;

COMMENT ON COLUMN public.driver_push_tokens.app_build   IS 'Build da app neste aparelho (Android: versionCode; iPhone: build do CI). Nulo = app anterior aos sons do Bora (05/12/2026).';
COMMENT ON COLUMN public.client_push_tokens.app_build   IS 'Build da app neste aparelho (Android: versionCode; iPhone: build do CI). Nulo = app anterior aos sons do Bora (05/12/2026).';
COMMENT ON COLUMN public.partner_push_tokens.app_build  IS 'Build da app neste aparelho (Android: versionCode; iPhone: build do CI). Nulo = app anterior aos sons do Bora (05/12/2026).';
COMMENT ON COLUMN public.provider_push_tokens.app_build IS 'Build da app neste aparelho (Android: versionCode; iPhone: build do CI). Nulo = app anterior aos sons do Bora (05/12/2026).';

-- A app chama isto logo a seguir a registar o aparelho. Grava o build em
-- todas as linhas DESTA pessoa com ESTE token (uma pessoa pode ter o mesmo
-- aparelho em vários papéis). Devolve quantas linhas mudou.
CREATE OR REPLACE FUNCTION public.push_token_gravar_build(p_fcm_token text, p_app_build integer)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_total integer := 0;
  v_n integer;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'UNAUTHENTICATED';
  END IF;
  IF p_fcm_token IS NULL OR length(trim(p_fcm_token)) = 0
     OR p_app_build IS NULL OR p_app_build <= 0 THEN
    RETURN 0;
  END IF;

  UPDATE public.client_push_tokens SET app_build = p_app_build
   WHERE user_id = v_uid AND fcm_token = p_fcm_token AND app_build IS DISTINCT FROM p_app_build;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_total := v_total + v_n;

  UPDATE public.driver_push_tokens SET app_build = p_app_build
   WHERE user_id = v_uid AND fcm_token = p_fcm_token AND app_build IS DISTINCT FROM p_app_build;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_total := v_total + v_n;

  UPDATE public.partner_push_tokens SET app_build = p_app_build
   WHERE partner_id = v_uid AND fcm_token = p_fcm_token AND app_build IS DISTINCT FROM p_app_build;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_total := v_total + v_n;

  UPDATE public.provider_push_tokens SET app_build = p_app_build
   WHERE user_id = v_uid AND fcm_token = p_fcm_token AND app_build IS DISTINCT FROM p_app_build;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_total := v_total + v_n;

  RETURN v_total;
END;
$function$;

-- Nasce fechada: só quem tem sessão a pode chamar (nunca o visitante).
REVOKE ALL ON FUNCTION public.push_token_gravar_build(text, integer) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.push_token_gravar_build(text, integer) FROM anon;
GRANT EXECUTE ON FUNCTION public.push_token_gravar_build(text, integer) TO authenticated;

INSERT INTO public.platform_settings (key, value, category, description)
VALUES (
  'ios_alerta_critico_ativo',
  'false'::jsonb,
  'operacao',
  'Alerta crítico do iPhone: as ofertas (estafetas e prestadores) e o pedido novo da loja tocam mesmo com o botão de silêncio ligado. SÓ LIGAR depois de a Apple aprovar a licença "Critical Alerts" e de a versão com essa licença estar na loja (passos em docs/sons-bora/ALERTA_CRITICO_IPHONE.md). Ligado antes disso, o iPhone ignora o pedido e o aviso toca como hoje. Não muda nenhum valor.'
)
ON CONFLICT (key) DO NOTHING;

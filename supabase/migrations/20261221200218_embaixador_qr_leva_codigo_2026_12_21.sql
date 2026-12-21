-- A app instalada só lê da área de transferência códigos com a forma BORA-XXXX-XXXX.
-- A página do QR copia BORA-DOIS-5EUR e aqui isso vale BORA2.
CREATE OR REPLACE FUNCTION public._promo_codigo_real(p_code text)
RETURNS text LANGUAGE sql IMMUTABLE SET search_path TO 'public' AS $f$
  SELECT CASE upper(trim(p_code))
    WHEN 'BORA-UM-5EUR' THEN 'BORA1'
    WHEN 'BORA-DOIS-5EUR' THEN 'BORA2'
    WHEN 'BORA-TRES-5EUR' THEN 'BORA3'
    ELSE upper(trim(p_code)) END
$f$;
REVOKE ALL ON FUNCTION public._promo_codigo_real(text) FROM PUBLIC, anon, authenticated;

DO $mig$
DECLARE d text; n text;
BEGIN
  d := pg_get_functiondef('public.client_redeem_promo_tokens(text)'::regprocedure);
  n := replace(d, 'UPPER(trim(p_code))', 'public._promo_codigo_real(p_code)');
  IF n = d THEN RAISE EXCEPTION 'resgate nao mudou'; END IF;
  EXECUTE n;
END $mig$;

CREATE OR REPLACE FUNCTION public.trg_embaixador_qr_lido()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE e embaixadores;
BEGIN
  SELECT * INTO e FROM embaixadores WHERE code = upper(substr(NEW.origin, 10));
  IF e.user_id IS NULL THEN RETURN NEW; END IF;
  -- o mesmo telemóvel conta uma vez por dia; no máximo 20 avisos por dia
  IF (SELECT count(*) FROM link_clicks c WHERE c.origin = NEW.origin AND c.created_at > now() - interval '24 hours'
        AND c.ip_trunc IS NOT DISTINCT FROM NEW.ip_trunc AND c.user_agent IS NOT DISTINCT FROM NEW.user_agent) > 1
     OR (SELECT count(*) FROM in_app_notifications i WHERE i.user_id = e.user_id AND i.title = 'Leram o teu panfleto!'
           AND i.created_at > now() - interval '24 hours') >= 20 THEN
    RETURN NEW;
  END IF;
  PERFORM _embaixador_avisar(e.user_id, 'Leram o teu panfleto!',
    'Alguém acabou de ler o QR do teu panfleto, código ' || e.code || '. Avisamos-te quando essa pessoa criar conta com o código.');
  RETURN NEW;
EXCEPTION WHEN OTHERS THEN
  INSERT INTO notification_failures (user_id, kind, source, erro) VALUES (e.user_id, 'embaixador', 'trg_embaixador_qr_lido', SQLERRM);
  RETURN NEW;
END $f$;
REVOKE ALL ON FUNCTION public.trg_embaixador_qr_lido() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER trg_embaixador_qr_lido AFTER INSERT ON public.link_clicks FOR EACH ROW
  WHEN (NEW.origin ~ '^panfleto-[a-z0-9]+$' AND NEW.platform IN ('android','ios')) EXECUTE FUNCTION public.trg_embaixador_qr_lido();

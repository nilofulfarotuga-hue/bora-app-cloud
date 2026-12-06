-- Missão sons-bora-2026-12-05 · B8 (página "Sons do app" do painel admin).
--
-- O que faz: dá ao painel a lista das pessoas que têm aparelhos registados
-- para receber avisos (estafetas, prestadores, parceiros e clientes), com
-- quantos aparelhos têm por plataforma e quantos já trazem a app com os sons
-- novos (coluna app_build). É por aqui que o admin escolhe em que telemóvel
-- testar um som ("Testar no celular de…" → Edge Function testar-toque).
--
-- Só LEITURA. Não mexe em pedidos, dinheiro, tokens nem envio de pedidos.
-- Só admin (o mesmo guarda das outras RPCs admin_*); fechada a anon.
--
-- Como reverter: DROP FUNCTION public.admin_sons_aparelhos(text, integer);

CREATE OR REPLACE FUNCTION public.admin_sons_aparelhos(
  p_busca text DEFAULT NULL,
  p_limite integer DEFAULT 30
)
RETURNS TABLE(
  user_id uuid,
  nome text,
  papel text,
  aparelhos integer,
  android integer,
  ios integer,
  web integer,
  com_sons_novos integer
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_busca text := nullif(btrim(coalesce(p_busca, '')), '');
BEGIN
  PERFORM 1 FROM public._admin_op_guard();

  RETURN QUERY
  WITH t AS (
    SELECT d.user_id AS uid, 'estafeta'::text AS papel, d.platform, d.app_build
      FROM public.driver_push_tokens d WHERE d.active
    UNION ALL
    SELECT p.user_id, coalesce(p.role, 'prestador'), p.platform, p.app_build
      FROM public.provider_push_tokens p WHERE p.active
    UNION ALL
    SELECT pp.partner_id, 'parceiro', pp.platform, pp.app_build
      FROM public.partner_push_tokens pp WHERE pp.active
    UNION ALL
    SELECT c.user_id, 'cliente', c.platform, c.app_build
      FROM public.client_push_tokens c WHERE c.active
  ),
  g AS (
    SELECT t.uid, t.papel,
           count(*)::integer AS aparelhos,
           (count(*) FILTER (WHERE lower(coalesce(t.platform, '')) = 'android'))::integer AS android,
           (count(*) FILTER (WHERE lower(coalesce(t.platform, '')) = 'ios'))::integer AS ios,
           (count(*) FILTER (WHERE lower(coalesce(t.platform, '')) LIKE 'web%'))::integer AS web,
           (count(*) FILTER (WHERE coalesce(t.app_build, 0) > 0))::integer AS com_sons_novos
      FROM t
     WHERE t.uid IS NOT NULL
     GROUP BY t.uid, t.papel
  ),
  n AS (
    SELECT g.*,
           coalesce(
             CASE WHEN g.papel = 'parceiro' THEN (
               SELECT r.name FROM public.restaurants r
                WHERE r.user_id = g.uid OR r.user_ = g.uid
                ORDER BY r.name LIMIT 1) END,
             CASE WHEN g.papel = 'estafeta' THEN (
               SELECT d.name FROM public.drivers d
                WHERE d.user_id = g.uid LIMIT 1) END,
             (SELECT u.name FROM public.users u WHERE u.id = g.uid),
             'Sem nome'
           ) AS nome
      FROM g
  )
  SELECT n.uid, n.nome, n.papel, n.aparelhos, n.android, n.ios, n.web, n.com_sons_novos
    FROM n
   WHERE v_busca IS NULL OR n.nome ILIKE '%' || v_busca || '%'
   ORDER BY CASE n.papel
              WHEN 'estafeta' THEN 1
              WHEN 'cleaner' THEN 2 WHEN 'washer' THEN 2 WHEN 'handyman' THEN 2 WHEN 'prestador' THEN 2
              WHEN 'parceiro' THEN 3
              ELSE 4 END,
            n.nome
   LIMIT greatest(1, least(coalesce(p_limite, 30), 100));
END;
$function$;

COMMENT ON FUNCTION public.admin_sons_aparelhos(text, integer) IS
  'Painel admin "Sons do app" (sons-bora 05/12/2026): pessoas com aparelhos registados para avisos, por papel e plataforma. Só leitura, só admin.';

REVOKE ALL ON FUNCTION public.admin_sons_aparelhos(text, integer) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_sons_aparelhos(text, integer) FROM anon;
GRANT EXECUTE ON FUNCTION public.admin_sons_aparelhos(text, integer) TO authenticated;

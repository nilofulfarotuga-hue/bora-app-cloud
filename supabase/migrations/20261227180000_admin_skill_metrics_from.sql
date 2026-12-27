-- 27/12/2026: a tela de métricas das propostas dos robôs dava sempre erro
-- ('column "reviewed_at" does not exist'): a consulta não tinha FROM. Só leitura, sem dinheiro.
CREATE OR REPLACE FUNCTION public.admin_skill_suggestions_metrics()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_result jsonb;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'NOT_ADMIN';
  END IF;

  SELECT jsonb_build_object(
    'avg_review_hours', COALESCE((SELECT AVG(EXTRACT(EPOCH FROM (reviewed_at - suggested_at))/3600.0)
                                    FROM skill_suggestions WHERE reviewed_at IS NOT NULL), 0),
    'top_categories', COALESCE((SELECT jsonb_agg(jsonb_build_object('category', cat, 'count', cnt))
       FROM (SELECT suggested_category AS cat, COUNT(*) AS cnt FROM skill_suggestions
              WHERE suggested_category IS NOT NULL GROUP BY suggested_category ORDER BY cnt DESC LIMIT 10) t), '[]'::jsonb),
    'by_month', COALESCE((SELECT jsonb_agg(jsonb_build_object('month', m, 'count', cnt) ORDER BY m)
       FROM (SELECT date_trunc('month', suggested_at)::date AS m, COUNT(*) AS cnt FROM skill_suggestions
              WHERE suggested_at > now() - interval '6 months' GROUP BY 1) t), '[]'::jsonb),
    'by_type', COALESCE((SELECT jsonb_object_agg(proposal_type, cnt)
       FROM (SELECT proposal_type, COUNT(*) AS cnt FROM skill_suggestions
              WHERE proposal_type IS NOT NULL GROUP BY proposal_type) t), '{}'::jsonb),
    'by_zone', COALESCE((SELECT jsonb_object_agg(zone_type, cnt)
       FROM (SELECT zone_type, COUNT(*) AS cnt FROM skill_suggestions
              WHERE zone_type IS NOT NULL GROUP BY zone_type) t), '{}'::jsonb)
  ) INTO v_result;

  RETURN v_result;
END; $function$;

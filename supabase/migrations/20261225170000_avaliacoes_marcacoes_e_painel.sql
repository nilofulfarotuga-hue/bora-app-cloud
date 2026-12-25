-- Missão avaliar-gorjeta-servicos-2026-12-25, etapa 3 (blocos F e G).
-- 1) Marcações (beleza/barbearias): a função avaliar_marcacao existe desde sempre
--    mas a app nunca a chamou. Entram no mesmo caminho das outras três: histórico,
--    cartão "Por avaliar" e a mesma nota única. Sem gorjeta: nenhuma casa tem IBAN
--    nem conta com pagamentos ligados, não há por onde lha entregar.
-- 2) Painel: notas, comentários e gorjetas dos serviços, com nomes.

CREATE OR REPLACE FUNCTION pg_temp.remendar(p_fn regprocedure, p_de text, p_para text)
RETURNS void LANGUAGE plpgsql AS $f$
DECLARE v_def text := replace(pg_get_functiondef(p_fn), chr(13), '');
BEGIN
  IF position(p_para IN v_def) > 0 THEN RETURN; END IF;
  IF (length(v_def) - length(replace(v_def, p_de, ''))) / length(p_de) <> 1 THEN
    RAISE EXCEPTION 'remendo: texto esperado não está uma só vez em % (%)', p_fn, left(p_de, 60);
  END IF;
  EXECUTE replace(v_def, p_de, p_para);
END $f$;

SELECT pg_temp.remendar('public.servico_avaliar(text,uuid,integer,text)',
$a$  ELSE
    RAISE EXCEPTION 'categoria_invalida';$a$, $b$  ELSIF p_categoria = 'marcacao' THEN
    SELECT client_user_id, status INTO v_dono, v_estado FROM appointments WHERE id = p_id FOR UPDATE;
    IF v_dono IS DISTINCT FROM v_uid THEN RAISE EXCEPTION 'sem_permissao' USING ERRCODE = '42501'; END IF;
    IF v_estado <> 'completed' THEN RAISE EXCEPTION 'estado_invalido'; END IF;
    IF EXISTS (SELECT 1 FROM appointment_ratings WHERE appointment_id = p_id) THEN
      RAISE EXCEPTION 'ja_avaliado';
    END IF;
    IF NOT COALESCE((public.avaliar_marcacao(p_id, p_nota::smallint, p_comentario) ->> 'ok')::boolean, false) THEN
      RAISE EXCEPTION 'nao_gravou';
    END IF;

  ELSE
    RAISE EXCEPTION 'categoria_invalida';$b$);

SELECT pg_temp.remendar('public.cliente_servicos_acabados(integer)',
$a$       AND p.estado IN ('concluido', 'confirmado', 'cancelado', 'expirado')
$a$, $b$       AND p.estado IN ('concluido', 'confirmado', 'cancelado', 'expirado')
    UNION ALL
    SELECT 'marcacao', a.id, sp.name::text, NULL, 'concluido',
           COALESCE(a.completed_at, a.scheduled_at), a.service_price_cents, a.full_payment_method,
           ar.stars::int, ar.comment, ar.id IS NULL, NULL
      FROM appointments a
      LEFT JOIN service_providers sp ON sp.id = a.provider_id
      LEFT JOIN appointment_ratings ar ON ar.appointment_id = a.id
     WHERE a.client_user_id = (SELECT auth.uid()) AND a.status = 'completed'
$b$);

CREATE OR REPLACE FUNCTION public.admin_listar_avaliacoes_servicos(
  p_categoria text DEFAULT NULL, p_max_nota integer DEFAULT NULL, p_limite integer DEFAULT 200)
RETURNS TABLE (categoria text, id uuid, quando timestamptz, cliente text, profissional text,
               nota integer, comentario text, gorjeta_cents integer, gorjeta_estado text)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $function$
BEGIN
  IF public.is_admin() IS NOT TRUE THEN RAISE EXCEPTION 'so_admin' USING ERRCODE = '42501'; END IF;
  RETURN QUERY
  SELECT s.categoria, s.id, s.quando, COALESCE(u.name, u.email, '')::text, COALESCE(s.pro, '')::text,
         s.nota, NULLIF(btrim(COALESCE(s.comentario, '')), ''), g.amount_cents, g.status
    FROM (
      SELECT 'lavagem'::text AS categoria, b.id, COALESCE(b.completed_at, b.delivered_at) AS quando,
             b.client_user_id AS cli, w.name::text AS pro, b.rating::int AS nota, b.rating_comment AS comentario
        FROM carwash_bookings b LEFT JOIN washers w ON w.id = b.washer_id WHERE b.rating IS NOT NULL
      UNION ALL
      SELECT 'limpeza', b.id, r.created_at, b.client_user_id, c.name::text, r.stars::int, r.comment
        FROM ratings r JOIN cleaning_bookings b ON b.id::text = r.order_id::text AND b.client_user_id = r.rater_user_id
        LEFT JOIN cleaners c ON c.id = b.cleaner_id
      UNION ALL
      SELECT 'casa', p.id, COALESCE(p.confirmed_at, p.done_at), p.client_user_id, c.name::text,
             p.rating_cliente::int, p.comentario_cliente
        FROM casa_pedidos p LEFT JOIN casa_profissionais c ON c.id = p.profissional_id WHERE p.rating_cliente IS NOT NULL
      UNION ALL
      SELECT 'marcacao', a.id, r.created_at, a.client_user_id, sp.name::text, r.stars::int, r.comment
        FROM appointment_ratings r JOIN appointments a ON a.id = r.appointment_id
        LEFT JOIN service_providers sp ON sp.id = a.provider_id
    ) s
    LEFT JOIN users u ON u.id = s.cli
    LEFT JOIN LATERAL (SELECT t.amount_cents, t.status FROM tips t
                        WHERE t.servico_id = s.id AND t.target = s.categoria AND t.status IN ('succeeded', 'refunded')
                        ORDER BY t.created_at DESC LIMIT 1) g ON true
   WHERE (p_categoria IS NULL OR s.categoria = p_categoria)
     AND (p_max_nota IS NULL OR s.nota <= p_max_nota)
   ORDER BY s.quando DESC NULLS LAST
   LIMIT LEAST(GREATEST(COALESCE(p_limite, 200), 1), 1000);
END $function$;
REVOKE ALL ON FUNCTION public.admin_listar_avaliacoes_servicos(text, integer, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_listar_avaliacoes_servicos(text, integer, integer) TO authenticated;

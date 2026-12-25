-- Missão avaliar-gorjeta-servicos-2026-12-25, etapa 1 (blocos A, B e C).
-- Avaliar Lavagem, Limpeza e Casa por uma porta só, histórico dos serviços
-- acabados no separador Pedidos, e a lavagem com lembrete e fecho sozinha.
-- Não muda preços, comissões, ganhos nem tokens: o fecho usa as funções que já
-- existem (_carwash_complete, _cleaning_complete, _casa_confirmar).

ALTER TABLE public.carwash_bookings
  ADD COLUMN IF NOT EXISTS client_confirm_reminded_at timestamptz;

INSERT INTO public.platform_settings (key, value, description, category)
VALUES
  ('carwash_confirm_reminder_hours', '2'::jsonb,
   'Horas depois de o carro ser entregue em que lembramos o cliente de confirmar e avaliar a lavagem.', 'carwash'),
  ('carwash_auto_confirm_hours', '24'::jsonb,
   'Horas depois de o carro ser entregue em que a lavagem fecha sozinha se o cliente não disser nada.', 'carwash'),
  ('cleaning_confirm_reminder_hours', '2'::jsonb,
   'Horas depois de a limpeza acabar em que lembramos o cliente de confirmar e avaliar.', 'cleaning')
ON CONFLICT (key) DO NOTHING;

-- ── Lavagem: nota validada, uma só vez, média recalculada pelas notas ───────
CREATE OR REPLACE FUNCTION public._carwash_gravar_nota(p_booking_id uuid, p_nota integer, p_comentario text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE v_b carwash_bookings;
BEGIN
  SELECT * INTO v_b FROM carwash_bookings WHERE id = p_booking_id FOR UPDATE;
  IF p_nota IS NULL OR p_nota NOT BETWEEN 1 AND 5 THEN RAISE EXCEPTION 'nota_invalida'; END IF;
  IF v_b.status NOT IN ('delivered', 'completed') THEN RAISE EXCEPTION 'estado_invalido'; END IF;
  IF v_b.rating IS NOT NULL THEN RAISE EXCEPTION 'ja_avaliado'; END IF;

  UPDATE carwash_bookings
     SET rating = p_nota, rating_comment = NULLIF(left(btrim(COALESCE(p_comentario, '')), 1000), '')
   WHERE id = p_booking_id;

  UPDATE washers w
     SET rating_avg = x.m, ratings_count = x.n, flagged_low_rating = (x.m < 3.5)
    FROM (SELECT count(*)::int AS n, round(avg(rating)::numeric, 2) AS m
            FROM carwash_bookings WHERE washer_id = v_b.washer_id AND rating IS NOT NULL) x
   WHERE w.id = v_b.washer_id;
END $function$;

REVOKE ALL ON FUNCTION public._carwash_gravar_nota(uuid, integer, text) FROM PUBLIC, anon, authenticated;

-- As apps já instaladas continuam a chamar esta. Mesma assinatura e resposta.
CREATE OR REPLACE FUNCTION public.carwash_confirm_completion(p_booking_id uuid, p_rating integer DEFAULT NULL::integer, p_comment text DEFAULT NULL::text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE v_b carwash_bookings;
BEGIN
  SELECT * INTO v_b FROM carwash_bookings WHERE id = p_booking_id FOR UPDATE;
  IF v_b.id IS NULL OR v_b.client_user_id IS DISTINCT FROM auth.uid() THEN
    RAISE EXCEPTION 'booking_not_yours';
  END IF;
  IF v_b.status NOT IN ('delivered', 'completed') THEN RAISE EXCEPTION 'estado_invalido'; END IF;

  IF p_rating IS NOT NULL THEN
    PERFORM public._carwash_gravar_nota(p_booking_id, p_rating, p_comment);
  END IF;
  PERFORM public._carwash_complete(p_booking_id, false);
  RETURN (SELECT to_jsonb(b) FROM carwash_bookings b WHERE b.id = p_booking_id);
END $function$;

-- ── A porta única da avaliação do cliente ───────────────────────────────────
-- Avaliar também fecha o pedido se ainda faltar a confirmação.
CREATE OR REPLACE FUNCTION public.servico_avaliar(p_categoria text, p_id uuid, p_nota integer, p_comentario text DEFAULT ''::text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_dono uuid;
  v_estado text;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'sem_permissao' USING ERRCODE = '42501'; END IF;
  IF p_nota IS NULL OR p_nota NOT BETWEEN 1 AND 5 THEN RAISE EXCEPTION 'nota_invalida'; END IF;

  IF p_categoria = 'lavagem' THEN
    SELECT client_user_id, status INTO v_dono, v_estado FROM carwash_bookings WHERE id = p_id FOR UPDATE;
    IF v_dono IS DISTINCT FROM v_uid THEN RAISE EXCEPTION 'sem_permissao' USING ERRCODE = '42501'; END IF;
    PERFORM public._carwash_gravar_nota(p_id, p_nota, p_comentario);
    PERFORM public._carwash_complete(p_id, false);

  ELSIF p_categoria = 'limpeza' THEN
    SELECT client_user_id, status INTO v_dono, v_estado FROM cleaning_bookings WHERE id = p_id FOR UPDATE;
    IF v_dono IS DISTINCT FROM v_uid THEN RAISE EXCEPTION 'sem_permissao' USING ERRCODE = '42501'; END IF;
    IF v_estado NOT IN ('done', 'completed') THEN RAISE EXCEPTION 'estado_invalido'; END IF;
    IF EXISTS (SELECT 1 FROM ratings WHERE order_id = p_id AND rater_user_id = v_uid) THEN
      RAISE EXCEPTION 'ja_avaliado';
    END IF;
    PERFORM public.cleaning_submit_rating(p_id, p_nota::smallint, left(btrim(COALESCE(p_comentario, '')), 1000));
    PERFORM public._cleaning_complete(p_id, false);

  ELSIF p_categoria = 'casa' THEN
    SELECT client_user_id, estado INTO v_dono, v_estado FROM casa_pedidos WHERE id = p_id FOR UPDATE;
    IF v_dono IS DISTINCT FROM v_uid THEN RAISE EXCEPTION 'sem_permissao' USING ERRCODE = '42501'; END IF;
    IF v_estado NOT IN ('concluido', 'confirmado') THEN RAISE EXCEPTION 'estado_invalido'; END IF;
    PERFORM public._casa_confirmar(p_id, false);
    PERFORM public.casa_avaliar(p_id, p_nota, btrim(COALESCE(p_comentario, '')));

  ELSE
    RAISE EXCEPTION 'categoria_invalida';
  END IF;

  RETURN jsonb_build_object('ok', true, 'categoria', p_categoria, 'id', p_id, 'nota', p_nota);
END $function$;

REVOKE ALL ON FUNCTION public.servico_avaliar(text, uuid, integer, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.servico_avaliar(text, uuid, integer, text) TO authenticated;

-- ── Serviços acabados do cliente (separador Pedidos) ────────────────────────
CREATE OR REPLACE FUNCTION public.cliente_servicos_acabados(p_limite integer DEFAULT 60)
RETURNS TABLE (
  categoria text, id uuid, titulo text, profissional text, estado text,
  quando timestamptz, total_cents integer, payment_method text,
  nota integer, comentario text, pode_avaliar boolean, gorjeta_cents integer)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
  SELECT * FROM (
    SELECT 'lavagem'::text, b.id, NULL::text, w.name::text,
           CASE WHEN b.status LIKE 'cancelled%' THEN 'cancelado'
                WHEN b.status = 'delivered' THEN 'por_confirmar' ELSE 'concluido' END,
           COALESCE(b.delivered_at, b.completed_at, b.cancelled_at, b.created_at),
           b.total_cents, b.payment_method, b.rating::int, b.rating_comment,
           (b.status IN ('delivered', 'completed') AND b.rating IS NULL), NULL::int
      FROM carwash_bookings b LEFT JOIN washers w ON w.id = b.washer_id
     WHERE b.client_user_id = (SELECT auth.uid())
       AND (b.status IN ('delivered', 'completed') OR b.status LIKE 'cancelled%')
    UNION ALL
    -- Equipa: uma linha só, a da vaga 1, que traz o total da equipa.
    SELECT 'limpeza', b.id, NULL, c.name::text,
           CASE WHEN b.status LIKE 'cancelled%' THEN 'cancelado'
                WHEN b.status = 'done' THEN 'por_confirmar' ELSE 'concluido' END,
           COALESCE(b.done_at, b.completed_at, b.cancelled_at, b.scheduled_at),
           COALESCE(b.team_total_cents, b.total_cents), b.payment_method, r.stars::int, r.comment,
           (b.status IN ('done', 'completed') AND r.id IS NULL), NULL
      FROM cleaning_bookings b
      LEFT JOIN cleaners c ON c.id = b.cleaner_id
      LEFT JOIN LATERAL (SELECT x.id, x.stars, x.comment FROM ratings x
                          WHERE x.order_id = b.id AND x.rater_user_id = b.client_user_id
                          ORDER BY x.created_at LIMIT 1) r ON true
     WHERE b.client_user_id = (SELECT auth.uid()) AND COALESCE(b.team_slot, 1) = 1
       AND (b.status IN ('done', 'completed') OR b.status LIKE 'cancelled%')
    UNION ALL
    SELECT 'casa', p.id, s.nome, c.name::text,
           CASE WHEN p.estado = 'concluido' THEN 'por_confirmar'
                WHEN p.estado = 'confirmado' THEN 'concluido' ELSE 'cancelado' END,
           COALESCE(p.done_at, p.confirmed_at, p.cancelled_at, p.scheduled_at),
           p.total_cents, p.payment_method, p.rating_cliente::int, NULLIF(p.comentario_cliente, ''),
           (p.estado IN ('concluido', 'confirmado') AND p.rating_cliente IS NULL), NULL
      FROM casa_pedidos p
      LEFT JOIN casa_servicos s ON s.id = p.servico_id
      LEFT JOIN casa_profissionais c ON c.id = p.profissional_id
     WHERE p.client_user_id = (SELECT auth.uid())
       AND p.estado IN ('concluido', 'confirmado', 'cancelado', 'expirado')
  ) t(categoria, id, titulo, profissional, estado, quando, total_cents, payment_method,
      nota, comentario, pode_avaliar, gorjeta_cents)
  ORDER BY t.quando DESC
  LIMIT LEAST(GREATEST(COALESCE(p_limite, 60), 1), 200);
$function$;

REVOKE ALL ON FUNCTION public.cliente_servicos_acabados(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cliente_servicos_acabados(integer) TO authenticated;

-- ── Lavagem: lembrete e fecho sozinha (desenho da limpeza) ──────────────────
-- Só conta lavagens entregues DEPOIS desta regra existir: as de antes ficam à
-- espera do cliente, ninguém lhes fecha o pedido por ele.
CREATE OR REPLACE FUNCTION public._carwash_cron_auto_confirm()
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_desde constant timestamptz := '2026-12-25 14:30:00+00';
  v_hours int := public._carwash_setting_int('carwash_auto_confirm_hours', 24);
  v_lembrete int := public._carwash_setting_int('carwash_confirm_reminder_hours', 2);
  v_count int := 0;
  v_rec record;
BEGIN
  FOR v_rec IN
    SELECT id, client_user_id FROM carwash_bookings
     WHERE status = 'delivered' AND client_confirm_reminded_at IS NULL
       AND delivered_at >= v_desde
       AND delivered_at < now() - make_interval(hours => v_lembrete)
       AND delivered_at >= now() - make_interval(hours => v_hours)
  LOOP
    PERFORM public._carwash_notify_user(v_rec.client_user_id, 'carwash_avaliar',
      'Como correu a lavagem?',
      'Avalia na app e fica tudo fechado. Se não disseres nada, fechamos por ti.',
      v_rec.id::text);
    UPDATE carwash_bookings SET client_confirm_reminded_at = now() WHERE id = v_rec.id;
  END LOOP;

  FOR v_rec IN
    SELECT id FROM carwash_bookings
     WHERE status = 'delivered' AND delivered_at >= v_desde
       AND delivered_at < now() - make_interval(hours => v_hours)
  LOOP
    PERFORM public._carwash_complete(v_rec.id, true);
    v_count := v_count + 1;
  END LOOP;
  RETURN v_count;
END $function$;

REVOKE ALL ON FUNCTION public._carwash_cron_auto_confirm() FROM PUBLIC, anon, authenticated;

SELECT cron.schedule('carwash-auto-confirm', '12,42 * * * *', 'SELECT public._carwash_cron_auto_confirm();');

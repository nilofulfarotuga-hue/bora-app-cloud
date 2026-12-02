-- Missão jyosmi-parceiro-2026-12-02: só mudam os TEXTOS para reservas grátis (prepayment_cents = 0).
-- Estados, permissões e o caminho das reservas pagas ficam iguais.
CREATE OR REPLACE FUNCTION public.partner_decide_reservation(p_reservation_id uuid, p_accept boolean, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_rsv        record;
  v_uid        uuid := auth.uid();
  v_partner_ok boolean;
  v_new_status text;
  v_title      text;
  v_body       text;
  v_gratis     boolean;
  v_mesa       text;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'auth_required'; END IF;

  SELECT * INTO v_rsv FROM reservations WHERE id = p_reservation_id;
  IF v_rsv IS NULL THEN RAISE EXCEPTION 'reservation_not_found'; END IF;
  IF v_rsv.status != 'pending' THEN
    RAISE EXCEPTION 'reservation_not_pending: %', v_rsv.status;
  END IF;

  -- FIX BUG-7E-C-003: usar restaurants.user_ FK directo
  SELECT EXISTS (
    SELECT 1 FROM restaurants r
    WHERE r.id = v_rsv.restaurant_id AND r.user_ = v_uid
  ) INTO v_partner_ok;
  IF NOT v_partner_ok THEN RAISE EXCEPTION 'not_your_restaurant'; END IF;

  v_new_status := CASE WHEN p_accept THEN 'approved' ELSE 'rejected_refunded' END;
  v_gratis := coalesce(v_rsv.prepayment_cents, 0) = 0;

  UPDATE reservations
  SET
    status       = v_new_status,
    decided_at   = NOW(),
    cancel_reason = CASE WHEN p_accept THEN cancel_reason ELSE p_reason END
  WHERE id = p_reservation_id;

  SELECT t.numero INTO v_mesa
  FROM reservation_table_assignments a JOIN restaurant_tables t ON t.id = a.table_id
  WHERE a.reservation_id = p_reservation_id AND a.is_primary LIMIT 1;

  -- Mensagens PT-PT
  IF p_accept THEN
    v_title := 'Reserva confirmada ✅';
    v_body  := 'Vemo-nos a ' || to_char(v_rsv.reserved_for AT TIME ZONE 'Europe/Lisbon', 'DD/MM HH24:MI')
               || CASE WHEN v_mesa IS NOT NULL THEN ', mesa ' || v_mesa ELSE '' END || '. Até já!';
  ELSIF v_gratis THEN
    v_title := 'Reserva não aceite';
    v_body  := 'O restaurante não pôde aceitar a sua reserva para ' ||
               to_char(v_rsv.reserved_for AT TIME ZONE 'Europe/Lisbon', 'DD/MM HH24:MI') ||
               CASE WHEN coalesce(p_reason,'') <> '' THEN ' (' || p_reason || ')' ELSE '' END ||
               '. Pode escolher outra hora na app.';
  ELSE
    v_title := 'Reserva não aceite';
    v_body  := 'O parceiro não pôde aceitar a sua reserva. Reembolso em curso.';
  END IF;

  -- Push FCM + in-app ao cliente (novo helper)
  PERFORM _reservas_pro_notify_client_push(
    v_rsv.client_user_id,
    'reservation',
    v_title,
    v_body,
    p_reservation_id::text
  );

  RETURN jsonb_build_object(
    'success',      true,
    'status',       v_new_status,
    'will_refund',  NOT p_accept AND NOT v_gratis,
    'prepayment_pi', v_rsv.prepayment_pi
  );
END;
$function$;
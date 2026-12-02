-- Reserva grátis: marcar chegada NÃO dá crédito nem cria pagamento ao parceiro.
-- Autorizado pelo Danilo a 02/12/2026 21:43 ("conserta esse negócio de 2 euros, não é para cobrar nada,
-- reserva é gratuita"). Origem: PROPOSTA-chegada-reserva-gratis.sql (missão jyosmi-parceiro-2026-12-02).
--
-- Antes: partner_mark_arrival dava sempre 2 € de crédito ao cliente e registava 2 € a pagar ao parceiro,
-- mesmo em reservas grátis (prepayment_cents = 0, lojas com reservation_mode = 'free', ex.: Jyosmi).
-- Agora: se a reserva não teve sinal pago, só marca a chegada. Reservas pagas ficam exatamente iguais.

CREATE OR REPLACE FUNCTION public.partner_mark_arrival(p_reservation_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_rsv record;
  v_uid uuid := auth.uid();
  v_partner_owns boolean;
  v_credit_id uuid;
  v_payout_id uuid;
  v_payout_cents int;
  v_expiry_days int;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'auth_required'; END IF;

  SELECT * INTO v_rsv FROM public.reservations WHERE id = p_reservation_id;
  IF v_rsv IS NULL THEN RAISE EXCEPTION 'reservation_not_found'; END IF;
  IF v_rsv.status != 'approved' THEN
    RAISE EXCEPTION 'reservation_not_approved: %', v_rsv.status;
  END IF;
  IF v_rsv.arrived_at IS NOT NULL THEN
    RAISE EXCEPTION 'already_arrived';
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM public.restaurants r
    JOIN auth.users u ON u.email = r.email
    WHERE r.id = v_rsv.restaurant_id AND u.id = v_uid
  ) INTO v_partner_owns;
  IF NOT v_partner_owns THEN RAISE EXCEPTION 'not_your_restaurant'; END IF;

  -- 02/12/2026: reserva grátis (sem sinal pago) → só marca a chegada, sem crédito nem pagamento.
  IF COALESCE(v_rsv.prepayment_cents, 0) = 0 THEN
    UPDATE public.reservations
    SET arrived_at = NOW(), status = 'arrived'
    WHERE id = p_reservation_id;
    RETURN jsonb_build_object('success', true, 'credit_cents', 0, 'payout_cents', 0, 'gratis', true);
  END IF;

  -- v2: lê €2 (não €3) das settings
  SELECT (value::text)::int INTO v_payout_cents
  FROM public.platform_settings WHERE key = 'reservation_partner_payout_cents';
  v_payout_cents := COALESCE(v_payout_cents, 200);

  SELECT (value::text)::int INTO v_expiry_days
  FROM public.platform_settings WHERE key = 'reservation_credit_expiry_days';
  v_expiry_days := COALESCE(v_expiry_days, 30);

  -- Atomic: marca arrived + status='arrived'
  UPDATE public.reservations
  SET arrived_at = NOW(), status = 'arrived'
  WHERE id = p_reservation_id;

  -- Crédito de €2 para cliente naquele restaurante
  INSERT INTO public.restaurant_menu_credits (
    user_id, restaurant_id, amount_cents, source_reservation_id, expires_at
  ) VALUES (
    v_rsv.client_user_id, v_rsv.restaurant_id, v_payout_cents,
    p_reservation_id, NOW() + (v_expiry_days || ' days')::interval
  ) RETURNING id INTO v_credit_id;

  -- Obrigação de payout: Bora deve €2 ao parceiro no settlement semanal
  INSERT INTO public.partner_reservation_payouts (
    partner_id, reservation_id, amount_cents
  ) VALUES (
    v_rsv.restaurant_id, p_reservation_id, v_payout_cents
  )
  ON CONFLICT (reservation_id) DO NOTHING
  RETURNING id INTO v_payout_id;

  -- Notificação cliente
  PERFORM public._push_in_app_notification(
    v_rsv.client_user_id, 'reservation',
    'Crédito de €' || ROUND(v_payout_cents / 100.0, 2)::text || ' creditado',
    'Aplicado automaticamente no teu próximo pedido neste restaurante.',
    p_reservation_id::text
  );

  -- Audit
  PERFORM public.log_admin_action(
    'reservation_arrival_marked', 'reservation', p_reservation_id::text,
    jsonb_build_object(
      'credit_cents', v_payout_cents,
      'payout_cents', v_payout_cents,
      'partner_id', v_rsv.restaurant_id,
      'client_user_id', v_rsv.client_user_id
    )
  );

  RETURN jsonb_build_object(
    'success', true,
    'credit_id', v_credit_id,
    'credit_cents', v_payout_cents,
    'payout_id', v_payout_id,
    'payout_cents', v_payout_cents
  );
END;
$function$;

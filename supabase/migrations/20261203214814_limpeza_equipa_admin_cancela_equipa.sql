-- Aplicada em produção a 2026-12-03; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
CREATE OR REPLACE FUNCTION public.admin_cancel_cleaning(p_booking_id uuid, p_reason text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_b cleaning_bookings; v_s record;
BEGIN
  PERFORM public._admin_op_guard();
  SELECT * INTO v_b FROM cleaning_bookings WHERE id = p_booking_id FOR UPDATE;
  IF v_b.id IS NULL THEN RAISE EXCEPTION 'booking_not_found'; END IF;
  IF v_b.status NOT IN ('scheduled','accepted','on_the_way','in_progress','done') THEN
    RAISE EXCEPTION 'cannot_cancel_from_%', v_b.status;
  END IF;

  UPDATE cleaning_bookings
  SET status = 'cancelled_client', cancelled_at = now(), cancelled_by = 'admin',
      cancel_reason = COALESCE(NULLIF(p_reason,''), 'cancelado_pelo_suporte'),
      cancel_fee_cents = 0,
      payment_status = CASE WHEN payment_status = 'held' THEN 'estornado' ELSE payment_status END,
      offer_cleaner_id = NULL, offer_expires_at = NULL
  WHERE id = p_booking_id;

  PERFORM public.log_admin_action('cleaning_cancelled', 'cleaning_booking', p_booking_id::text,
    jsonb_build_object('reason', p_reason, 'previous_status', v_b.status));

  PERFORM public._cleaning_notify_user(v_b.client_user_id, 'cleaning_cancelled',
    'Limpeza cancelada pelo suporte',
    'A tua limpeza foi cancelada pela equipa Bora. Sem qualquer custo.', p_booking_id::text);
  IF v_b.cleaner_id IS NOT NULL THEN
    PERFORM public._cleaning_notify_user(
      (SELECT user_id FROM cleaners WHERE id = v_b.cleaner_id),
      'cleaning_cancelled', 'Limpeza cancelada pelo suporte',
      'Uma limpeza da tua agenda foi cancelada pela equipa Bora.', p_booking_id::text);
  END IF;

  -- 03/12/2026: a vaga 1 leva a equipa toda (as irmãs não têm pagamento próprio).
  IF v_b.team_group_id IS NOT NULL AND COALESCE(v_b.team_size, 1) > 1
     AND COALESCE(v_b.team_slot, 1) = 1 THEN
    FOR v_s IN
      SELECT id, status, cleaner_id FROM cleaning_bookings
      WHERE team_group_id = v_b.team_group_id AND id <> v_b.id
        AND status IN ('scheduled','accepted','on_the_way','in_progress','done')
      FOR UPDATE
    LOOP
      UPDATE cleaning_bookings
      SET status = 'cancelled_client', cancelled_at = now(), cancelled_by = 'admin',
          cancel_reason = COALESCE(NULLIF(p_reason,''), 'cancelado_pelo_suporte'),
          cancel_fee_cents = 0,
          payment_status = CASE WHEN payment_status = 'held' THEN 'estornado' ELSE payment_status END,
          offer_cleaner_id = NULL, offer_expires_at = NULL
      WHERE id = v_s.id;
      PERFORM public.log_admin_action('cleaning_cancelled', 'cleaning_booking', v_s.id::text,
        jsonb_build_object('reason', p_reason, 'previous_status', v_s.status,
                           'equipa_da_vaga_1', p_booking_id));
      IF v_s.cleaner_id IS NOT NULL THEN
        PERFORM public._cleaning_notify_user(
          (SELECT user_id FROM cleaners WHERE id = v_s.cleaner_id),
          'cleaning_cancelled', 'Limpeza cancelada pelo suporte',
          'Uma limpeza da tua agenda foi cancelada pela equipa Bora.', v_s.id::text);
      END IF;
    END LOOP;
  END IF;

  RETURN (SELECT to_jsonb(b) FROM cleaning_bookings b WHERE b.id = p_booking_id);
END $function$;

-- 26/12/2026 (pedido do Danilo): num pedido AGENDADO de restaurante, "Pronto" antes da hora
-- não chama estafeta; responde que é agendado e avisa a loja. Caso Mileu 9dfa9684.
CREATE OR REPLACE FUNCTION public.partner_mark_ready(p_order_id text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_order public.orders%ROWTYPE;
  v_rows integer;
  v_ant integer;
  v_chama timestamptz;
  v_msg text;
  v_url text;
  v_key text;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'auth_required');
  END IF;
  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'order_not_found');
  END IF;
  IF NOT public._partner_owns_order(p_order_id, v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
  END IF;
  IF NOT COALESCE(v_order.is_partner_store, false)
     OR v_order.service_type <> 'restaurant' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'wrong_order_type');
  END IF;
  IF public._loja_entrega_propria(v_order.restaurant_id) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'entrega_propria');
  END IF;
  IF v_order.status IN ('callingDriver', 'driverAccepted', 'pickedUp', 'onTheWay', 'delivered') THEN
    RETURN jsonb_build_object('ok', true, 'status', v_order.status,
                              'idempotent', true);
  END IF;
  IF v_order.status <> 'preparing' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_status',
                              'status', v_order.status);
  END IF;
  IF COALESCE(v_order.payment_method, '') <> 'cash'
     AND v_order.payment_status NOT IN ('paid', 'authorized') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'payment_not_confirmed');
  END IF;

  -- Mesma hora a que o partner_auto_dispatch_ready_orders chama o estafeta sozinho.
  IF v_order.scheduled_for IS NOT NULL AND NOT public._loja_nao_comida(v_order.restaurant_id) THEN
    SELECT (value #>> '{}')::integer INTO v_ant
      FROM public.platform_settings WHERE key = 'dispatch_antecedencia_pronto_agendado_minutos';
    v_chama := COALESCE(public._pedido_agendado_pronto_de(v_order), v_order.scheduled_for)
               - make_interval(mins => GREATEST(COALESCE(v_ant, 15), 0));
    IF now() < v_chama THEN
      v_msg := 'Este pedido é agendado para '
               || to_char(v_order.scheduled_for AT TIME ZONE 'Europe/Lisbon', 'DD/MM "às" HH24:MI')
               || '. Ainda não é para fazer. O estafeta é chamado sozinho às '
               || to_char(v_chama AT TIME ZONE 'Europe/Lisbon', 'HH24:MI') || ' desse dia.';
      BEGIN
        SELECT decrypted_secret INTO v_url FROM vault.decrypted_secrets WHERE name = 'project_url' LIMIT 1;
        SELECT decrypted_secret INTO v_key FROM vault.decrypted_secrets WHERE name = 'service_role_key' LIMIT 1;
        IF v_url IS NOT NULL AND v_key IS NOT NULL THEN
          PERFORM net.http_post(
            url := v_url || '/functions/v1/notify-partner',
            headers := jsonb_build_object('Authorization', 'Bearer ' || v_key, 'Content-Type', 'application/json'),
            body := jsonb_build_object('restaurantId', v_order.restaurant_id, 'orderId', v_order.id,
                                       'kind', 'scheduled_prep_reminder',
                                       'customTitle', 'Pedido agendado', 'customBody', v_msg, 'items', v_msg));
        END IF;
      EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'partner_mark_ready aviso agendado %: %', p_order_id, SQLERRM;
      END;
      RETURN jsonb_build_object('ok', false, 'error', 'pedido_agendado', 'status', v_order.status,
                                'message', v_msg, 'scheduled_for', v_order.scheduled_for,
                                'chama_estafeta_em', v_chama);
    END IF;
  END IF;

  PERFORM set_config('app.order_transition_source', 'partner_mark_ready', true);
  UPDATE public.orders SET status = 'callingDriver'
   WHERE id = p_order_id AND status = 'preparing';
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  IF v_rows <> 1 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'concurrent_transition');
  END IF;
  RETURN jsonb_build_object('ok', true, 'status', 'callingDriver');
END;
$function$;

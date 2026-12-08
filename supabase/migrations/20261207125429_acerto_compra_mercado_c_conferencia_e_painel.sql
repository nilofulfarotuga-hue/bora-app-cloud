-- Aplicada em produção a 2026-12-07; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
CREATE OR REPLACE FUNCTION public.talao_conferir_itens(p_order_id text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions'
AS $function$
DECLARE
  v_lines       jsonb;
  v_order       RECORD;
  v_item        RECORD;
  v_line        jsonb;
  v_sim         numeric;
  v_best        numeric;
  v_falta_talao text[] := '{}';
  v_fora        text[] := '{}';
  v_sacos       integer := 0;
  v_nomes       text[] := '{}';
  v_res         jsonb;
  v_msg         text;
  v_driver_uid  uuid;
BEGIN
  -- só o servidor (ocr-receipt com a chave de servidor) ou um admin
  IF COALESCE(auth.role(), '') <> 'service_role' AND NOT COALESCE(public.is_admin(), false) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  SELECT r.receipt_parsed->'lines' INTO v_lines FROM public.order_receipts_v2 r WHERE r.order_id = p_order_id;
  IF v_lines IS NULL OR jsonb_typeof(v_lines) <> 'array' OR jsonb_array_length(v_lines) = 0 THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'sem_linhas');
  END IF;
  SELECT id, user_id, assigned_driver_id, bag_count, payment_method INTO v_order FROM public.orders WHERE id = p_order_id;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_pedido'); END IF;

  SELECT COALESCE(array_agg(public._talao_norm(CASE WHEN status IN ('replaced','added') THEN COALESCE(actual_name, original_name) ELSE original_name END)), '{}')
    INTO v_nomes
    FROM public.order_purchase_items_v2 WHERE order_id = p_order_id AND status IN ('purchased','replaced','added');

  FOR v_item IN SELECT original_name FROM public.order_purchase_items_v2
                 WHERE order_id = p_order_id AND status = 'purchased' LOOP
    v_best := 0;
    FOR v_line IN SELECT * FROM jsonb_array_elements(v_lines) LOOP
      CONTINUE WHEN public._talao_e_saco(v_line->>'name') OR public._talao_e_deposito(v_line->>'name');
      v_sim := greatest(extensions.similarity(public._talao_norm(v_item.original_name), public._talao_norm(v_line->>'name')),
                        extensions.word_similarity(public._talao_norm(v_line->>'name'), public._talao_norm(v_item.original_name)));
      IF v_sim > v_best THEN v_best := v_sim; END IF;
    END LOOP;
    IF v_best < 0.35 THEN v_falta_talao := v_falta_talao || v_item.original_name; END IF;
  END LOOP;

  FOR v_line IN SELECT * FROM jsonb_array_elements(v_lines) LOOP
    IF public._talao_e_saco(v_line->>'name') THEN
      v_sacos := v_sacos + GREATEST(1, COALESCE((v_line->>'qty')::numeric, 1)::int);
      CONTINUE;
    END IF;
    CONTINUE WHEN public._talao_e_deposito(v_line->>'name') OR COALESCE((v_line->>'unit_price_cents')::int, 0) <= 0;
    SELECT COALESCE(max(greatest(extensions.similarity(n, public._talao_norm(v_line->>'name')),
                                 extensions.word_similarity(public._talao_norm(v_line->>'name'), n))), 0)
      INTO v_best FROM unnest(v_nomes) n;
    IF v_best < 0.35 THEN v_fora := v_fora || (v_line->>'name'); END IF;
  END LOOP;

  v_res := jsonb_build_object(
    'ok', true, 'conferido_em', now(),
    'comprado_sem_talao', to_jsonb(v_falta_talao),
    'linhas_fora_do_pedido', to_jsonb(v_fora),
    'sacos_talao', v_sacos, 'sacos_app', v_order.bag_count,
    'sacos_sugeridos', CASE WHEN v_sacos > 0 AND v_sacos <> COALESCE(v_order.bag_count, 0) THEN v_sacos END);

  INSERT INTO public.order_purchase_acerto (order_id, user_id, payment_method, conferencia)
  VALUES (p_order_id, v_order.user_id, v_order.payment_method, v_res)
  ON CONFLICT (order_id) DO UPDATE SET conferencia = EXCLUDED.conferencia, updated_at = now();

  IF array_length(v_falta_talao, 1) > 0 OR array_length(v_fora, 1) > 0
     OR (v_sacos > 0 AND v_sacos <> COALESCE(v_order.bag_count, 0)) THEN
    INSERT INTO public.order_lifecycle_errors (order_id, component, error_message, context)
    VALUES (p_order_id, 'talao.conferencia', 'O talão não bate com o que foi marcado no pedido.', v_res);

    v_msg := 'Talão do pedido ' || left(p_order_id, 8) || ':';
    IF array_length(v_falta_talao, 1) > 0 THEN
      v_msg := v_msg || ' marcado como comprado mas não está no talão: ' || array_to_string(v_falta_talao, ', ') || '.';
    END IF;
    IF array_length(v_fora, 1) > 0 THEN
      v_msg := v_msg || ' No talão e fora do pedido (substituição ou acrescentado?): ' || array_to_string(v_fora, ', ') || '.';
    END IF;
    IF v_sacos > 0 AND v_sacos <> COALESCE(v_order.bag_count, 0) THEN
      v_msg := v_msg || ' O talão tem ' || v_sacos || ' saco(s) e a app ' || COALESCE(v_order.bag_count, 0) || '.';
    END IF;
    v_msg := v_msg || ' Fala com o suporte para acertar.';

    SELECT d.user_id INTO v_driver_uid FROM public.drivers d
     WHERE d.user_id::text = v_order.assigned_driver_id OR d.id::text = v_order.assigned_driver_id LIMIT 1;
    IF v_driver_uid IS NOT NULL THEN
      BEGIN
        PERFORM public._push_in_app_notification(v_driver_uid, 'talao_conferencia', 'Confere o talão', v_msg, p_order_id);
      EXCEPTION WHEN OTHERS THEN RAISE NOTICE 'aviso ao estafeta falhou: %', SQLERRM; END;
    END IF;
  END IF;
  RETURN v_res;
END;
$function$;

CREATE OR REPLACE FUNCTION public.admin_acerto_compra(p_order_id text)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE v jsonb;
BEGIN
  IF NOT public.is_admin() THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  SELECT to_jsonb(a) || jsonb_build_object(
           'payment_intent_id', o.payment_intent_id,
           'stripe_account', o.stripe_account,
           'saldo_livre_cents', (SELECT w.free_balance_cents FROM public.client_wallets w WHERE w.user_id = a.user_id))
    INTO v
    FROM public.order_purchase_acerto a JOIN public.orders o ON o.id = a.order_id
   WHERE a.order_id = p_order_id;
  RETURN v;
END;
$function$;

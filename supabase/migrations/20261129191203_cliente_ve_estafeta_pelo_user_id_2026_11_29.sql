-- 29/11/2026 (Claude.ai): desde 29/10 assigned_driver_id guarda o USER id do estafeta, mas esta função procurava drivers.id;
-- em 13 de 58 pedidos dos últimos 30 dias o cliente recebia "sem estafeta". Passa a procurar pelos dois, preferindo user_id.
CREATE OR REPLACE FUNCTION public.client_get_assigned_driver(p_order_id text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_order record;
  v_driver record;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'auth_required'; END IF;

  SELECT id, user_id, assigned_driver_id, status
  INTO v_order
  FROM orders WHERE id = p_order_id;

  IF v_order IS NULL THEN RAISE EXCEPTION 'order_not_found'; END IF;
  IF v_order.user_id != v_uid THEN RAISE EXCEPTION 'not_your_order'; END IF;
  IF v_order.assigned_driver_id IS NULL THEN
    RETURN jsonb_build_object('success', true, 'driver', null);
  END IF;

  SELECT id, name, phone, vehicle_type, license_plate, photo_url, avg_rating
  INTO v_driver
  FROM drivers
  WHERE user_id::text = v_order.assigned_driver_id::text
     OR id::text = v_order.assigned_driver_id::text
  ORDER BY (user_id::text = v_order.assigned_driver_id::text) DESC
  LIMIT 1;

  IF v_driver IS NULL THEN
    RETURN jsonb_build_object('success', true, 'driver', null);
  END IF;

  RETURN jsonb_build_object(
    'success', true,
    'driver', jsonb_build_object(
      'id', v_driver.id,
      'name', v_driver.name,
      'phone', v_driver.phone,
      'vehicle_type', v_driver.vehicle_type,
      'license_plate', v_driver.license_plate,
      'photo_url', v_driver.photo_url,
      'avg_rating', v_driver.avg_rating
    )
  );
END;
$function$;

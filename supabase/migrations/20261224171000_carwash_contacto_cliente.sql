-- O lavador atribuído vê o nome de quem pediu a lavagem (só enquanto o trabalho decorre).
CREATE OR REPLACE FUNCTION public.carwash_contacto_cliente(p_booking_id uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
  SELECT jsonb_build_object('name',
           COALESCE(NULLIF(u.raw_user_meta_data->>'name', ''), u.raw_user_meta_data->>'full_name'))
    FROM carwash_bookings b
    JOIN washers w ON w.id = b.washer_id
    JOIN auth.users u ON u.id = b.client_user_id
   WHERE b.id = p_booking_id AND w.user_id = auth.uid()
     AND b.status IN ('accepted','on_the_way','picked_up','in_progress','delivering','delivered')
$f$;
REVOKE ALL ON FUNCTION public.carwash_contacto_cliente(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.carwash_contacto_cliente(uuid) TO authenticated;

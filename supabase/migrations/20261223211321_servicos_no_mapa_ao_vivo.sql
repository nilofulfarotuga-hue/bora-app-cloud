-- 23/12/2026 (Danilo, 21:01; autorizado 21:09 e 21:12): ver no painel, ao vivo, os serviços a decorrer (casa, limpeza, lavagem) e onde está o
-- profissional. Guarda-se só a ÚLTIMA posição, só entre "A caminho" e o fim do trabalho; apaga-se quando já não há trabalho.
CREATE TABLE IF NOT EXISTS public.servico_posicoes (
  user_id uuid PRIMARY KEY,
  lat double precision NOT NULL,
  lng double precision NOT NULL,
  updated_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.servico_posicoes ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.servico_posicoes FROM PUBLIC, anon, authenticated;
COMMENT ON TABLE public.servico_posicoes IS 'Última posição do profissional com trabalho a decorrer. Só por funções: servico_posicao_enviar e admin_live_servicos.';

CREATE OR REPLACE FUNCTION public._servico_a_decorrer(p_user uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
  SELECT EXISTS (SELECT 1 FROM casa_pedidos p JOIN casa_profissionais c ON c.id = p.profissional_id
                  WHERE c.user_id = p_user AND p.estado IN ('a_caminho','chegou','em_curso'))
      OR EXISTS (SELECT 1 FROM cleaning_bookings b JOIN cleaners c ON c.id = b.cleaner_id
                  WHERE c.user_id = p_user AND b.status IN ('on_the_way','in_progress'))
      OR EXISTS (SELECT 1 FROM carwash_bookings b JOIN washers w ON w.id = b.washer_id
                  WHERE w.user_id = p_user AND b.status IN ('on_the_way','picked_up','in_progress','delivering'))
$f$;
REVOKE ALL ON FUNCTION public._servico_a_decorrer(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.servico_posicao_enviar(p_lat double precision, p_lng double precision)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'error', 'auth_required'); END IF;
  IF p_lat IS NULL OR p_lng IS NULL OR NOT (p_lat BETWEEN -90 AND 90) OR NOT (p_lng BETWEEN -180 AND 180) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'posicao_invalida');
  END IF;
  DELETE FROM servico_posicoes WHERE updated_at < now() - interval '1 day';
  IF NOT public._servico_a_decorrer(v_uid) THEN
    DELETE FROM servico_posicoes WHERE user_id = v_uid;
    RETURN jsonb_build_object('ok', false, 'error', 'sem_trabalho');
  END IF;
  INSERT INTO servico_posicoes (user_id, lat, lng, updated_at) VALUES (v_uid, p_lat, p_lng, now())
  ON CONFLICT (user_id) DO UPDATE SET lat = EXCLUDED.lat, lng = EXCLUDED.lng, updated_at = now();
  RETURN jsonb_build_object('ok', true);
END $f$;
REVOKE ALL ON FUNCTION public.servico_posicao_enviar(double precision, double precision) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.servico_posicao_enviar(double precision, double precision) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_live_servicos(p_include_test boolean DEFAULT false)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v jsonb;
BEGIN
  PERFORM public._admin_op_guard();
  WITH s AS (
    SELECT 'casa' AS categoria, p.id, p.estado, COALESCE((SELECT x.nome FROM casa_servicos x WHERE x.id = p.servico_id), 'Trabalho') AS servico,
           p.client_user_id, c.user_id AS pro_user_id, c.name AS pro_nome, c.phone AS pro_telefone,
           concat_ws(', ', NULLIF(p.address_street,''), NULLIF(p.address_city,'')) AS morada, p.lat, p.lng,
           p.scheduled_at, p.total_cents, p.payment_method, p.accepted_at, p.on_the_way_at, p.arrived_at, p.started_at,
           p.estado IN ('a_caminho','chegou','em_curso') AS a_decorrer, p.is_test_order, p.created_at
      FROM casa_pedidos p LEFT JOIN casa_profissionais c ON c.id = p.profissional_id
     WHERE p.estado IN ('procura','orcamentos','aceite','a_caminho','chegou','em_curso')
    UNION ALL
    SELECT 'limpeza', b.id, b.status, 'Limpeza', b.client_user_id, c.user_id, c.name, c.phone,
           concat_ws(', ', NULLIF(b.address_street,''), NULLIF(b.address_city,'')), b.lat, b.lng,
           b.scheduled_at, b.total_cents, b.payment_method, b.accepted_at, b.on_the_way_at, NULL, b.started_at,
           b.status IN ('on_the_way','in_progress'), b.is_test_order, b.created_at
      FROM cleaning_bookings b LEFT JOIN cleaners c ON c.id = b.cleaner_id
     WHERE b.status IN ('scheduled','accepted','on_the_way','in_progress')
    UNION ALL
    SELECT 'lavagem', b.id, b.status, 'Lavagem de carro', b.client_user_id, w.user_id, w.name, w.phone,
           concat_ws(', ', NULLIF(b.address_street,''), NULLIF(b.address_city,'')), b.lat, b.lng,
           COALESCE(b.scheduled_at, b.created_at), b.total_cents, b.payment_method, b.accepted_at, b.on_the_way_at, b.picked_up_at, b.started_at,
           b.status IN ('on_the_way','picked_up','in_progress','delivering'), b.is_test_order, b.created_at
      FROM carwash_bookings b LEFT JOIN washers w ON w.id = b.washer_id
     WHERE b.status IN ('scheduled','accepted','on_the_way','picked_up','in_progress','delivering')
  )
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'categoria', s.categoria, 'id', s.id, 'estado', s.estado, 'servico', s.servico,
           'cliente_nome', u.name, 'cliente_telefone', u.phone,
           'pro_user_id', s.pro_user_id, 'pro_nome', s.pro_nome, 'pro_telefone', s.pro_telefone,
           'morada', s.morada, 'lat', s.lat, 'lng', s.lng, 'scheduled_at', s.scheduled_at, 'total_cents', s.total_cents,
           'payment_method', s.payment_method, 'aceite_em', s.accepted_at, 'a_caminho_em', s.on_the_way_at,
           'chegou_em', s.arrived_at, 'comecou_em', s.started_at, 'a_decorrer', s.a_decorrer,
           'pro_lat', o.lat, 'pro_lng', o.lng, 'pro_posicao_em', o.updated_at,
           'distancia_m', CASE WHEN o.lat IS NOT NULL AND s.lat IS NOT NULL AND s.lng IS NOT NULL
                               THEN round((public._haversine_km(o.lat, o.lng, s.lat, s.lng) * 1000)::numeric) END,
           'is_test_order', COALESCE(s.is_test_order, false)) ORDER BY s.a_decorrer DESC, s.scheduled_at), '[]'::jsonb)
    INTO v
    FROM s LEFT JOIN users u ON u.id = s.client_user_id
           LEFT JOIN servico_posicoes o ON o.user_id = s.pro_user_id AND s.a_decorrer
   WHERE (s.a_decorrer OR s.scheduled_at < now() + interval '24 hours')
     AND (p_include_test OR NOT COALESCE(s.is_test_order, false));
  RETURN v;
END $f$;
REVOKE ALL ON FUNCTION public.admin_live_servicos(boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_live_servicos(boolean) TO authenticated;

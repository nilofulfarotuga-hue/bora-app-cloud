-- =============================================================================
-- Viagem: o cálculo da ordem passa a uma função PURA (missão viagem-varios-pedidos-2026-12-03)
-- =============================================================================
-- public._viagem_plano(pedidos, estado, lat, lng) recebe os pedidos como dados e
-- devolve a viagem ordenada. Não lê nem escreve pedidos: a prova das regras corre
-- com pedidos inventados numa transação desfeita (supabase/tests/viagem_plano_test.sql),
-- sem nunca criar um pedido em produção (as travas proíbem — e bem).
-- public._viagem_calcular continua a ser a porta: carrega os pedidos do estafeta,
-- chama o plano e grava a paragem atual (e o em curso da fila, a gémea).
-- Regras: ver 20261203213643_viagem_varios_pedidos.sql (são as mesmas, só mudaram de sítio).
-- =============================================================================

CREATE OR REPLACE FUNCTION public._viagem_plano(p_ped jsonb, p_est jsonb,
                                               p_dlat double precision, p_dlng double precision)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_tol    int := public._viagem_cfg('viagem_atraso_tolerancia_min', 5)::int;
  v_stops  jsonb;
  v_atual  text;
  v_decidido text := 'sistema';
  v_ordem_por text := 'sistema';
  v_regra  text := 'estrada';
  v_ordem_admin text[];
  v_atual_stop jsonb;
  v_urg jsonb; v_pick jsonb; v_entr jsonb; v_entr_rec jsonb; v_entr_resto jsonb;
  v_agend jsonb; v_normal jsonb;
  v_lat double precision; v_lng double precision; v_casas int;
  v_res jsonb; v_res2 jsonb; v_planA jsonb; v_planB jsonb;
  v_atrasado_primeiro boolean := false;
  v_final  jsonb := '[]'::jsonb;
  v_out    jsonb := '[]'::jsonb;
  v_falta  jsonb := '[]'::jsonb;
  s jsonb; v_ped_stop jsonb;
  v_t timestamptz := now(); v_seg int; v_est_flag boolean; v_servico int;
  v_plat double precision; v_plng double precision; v_pcasas int;
  v_ord int := 0;
  v_ok boolean;
  v_chaves text[];
BEGIN
  IF p_ped IS NULL OR p_ped = '{}'::jsonb THEN
    RETURN jsonb_build_object('paragens', '[]'::jsonb, 'atual', NULL, 'decidido_por', 'sistema',
      'ordem_por', 'sistema', 'regra', 'estrada', 'tempos_em_falta', '[]'::jsonb);
  END IF;

  -- Paragens por fazer. grupo: nucleo | urgente | normal | agendado.
  WITH p AS (
    SELECT x.* FROM jsonb_each(p_ped) j,
      jsonb_to_record(j.value) AS x(order_id text, service_type text, restaurant_id text,
        aceite timestamptz, classe int, recolhido boolean, compra boolean, loja text,
        r_morada text, r_lat double precision, r_lng double precision,
        e_morada text, e_lat double precision, e_lng double precision, agendado_para timestamptz)
  )
  SELECT COALESCE(jsonb_agg(x ORDER BY x.primeiro_aceite, x.chave), '[]'::jsonb) INTO v_stops FROM (
    SELECT CASE WHEN bool_or(p.service_type = 'errand') THEN 'F:' || min(p.order_id)
                ELSE 'R:' || COALESCE(min(p.restaurant_id), min(p.order_id)) END AS chave,
           CASE WHEN bool_or(p.service_type = 'errand') THEN 'favor'
                WHEN bool_or(p.compra) THEN 'compra' ELSE 'recolha' END AS tipo,
           min(p.loja) AS loja, min(p.r_morada) AS morada,
           avg(p.r_lat) AS lat, avg(p.r_lng) AS lng,
           jsonb_agg(p.order_id ORDER BY p.aceite, p.order_id) AS pedidos,
           min(p.aceite) AS primeiro_aceite,
           CASE WHEN bool_or(p.classe = 1) THEN 'urgente'
                WHEN bool_or(p.classe = 3) THEN 'normal'
                WHEN bool_and(p.agendado_para IS NOT NULL) THEN 'agendado'
                ELSE 'nucleo' END AS grupo,
           min(p.agendado_para) AS agendado_para,
           false AS recolhido
      FROM p WHERE NOT COALESCE(p.recolhido, false)
     GROUP BY CASE WHEN p.service_type = 'errand' THEN 'F:' || p.order_id
                   ELSE 'R:' || COALESCE(p.restaurant_id, p.order_id) END
    UNION ALL
    SELECT 'E:' || p.order_id, 'entrega', p.loja, p.e_morada, p.e_lat, p.e_lng,
           jsonb_build_array(p.order_id), p.aceite,
           CASE WHEN p.classe = 1 THEN 'urgente' WHEN p.classe = 3 THEN 'normal'
                WHEN p.agendado_para IS NOT NULL THEN 'agendado' ELSE 'nucleo' END,
           p.agendado_para, COALESCE(p.recolhido, false)
      FROM p
  ) x;

  -- Paragem atual guardada (nunca muda sozinha enquanto existir).
  IF p_est->>'paragem_atual' IS NOT NULL AND EXISTS (
       SELECT 1 FROM jsonb_array_elements(v_stops) e WHERE e->>'chave' = p_est->>'paragem_atual') THEN
    v_atual := p_est->>'paragem_atual';
    v_decidido := COALESCE(p_est->>'decidido_por', 'sistema');
  END IF;
  IF jsonb_typeof(p_est->'ordem_admin') = 'array' THEN
    v_ordem_admin := ARRAY(SELECT jsonb_array_elements_text(p_est->'ordem_admin'));
  END IF;
  SELECT e INTO v_atual_stop FROM jsonb_array_elements(v_stops) e WHERE e->>'chave' = v_atual;

  IF v_atual_stop IS NOT NULL THEN
    v_lat := (v_atual_stop->>'lat')::double precision; v_lng := (v_atual_stop->>'lng')::double precision; v_casas := 4;
  ELSE
    v_lat := p_dlat; v_lng := p_dlng; v_casas := 3;
  END IF;

  -- Favor urgente logo a seguir à paragem atual.
  SELECT COALESCE(jsonb_agg(e ORDER BY (e->>'primeiro_aceite')::timestamptz,
                             CASE WHEN e->>'tipo' = 'entrega' THEN 1 ELSE 0 END), '[]'::jsonb)
    INTO v_urg FROM jsonb_array_elements(v_stops) e
   WHERE e->>'grupo' = 'urgente' AND e->>'chave' IS DISTINCT FROM v_atual;
  IF jsonb_array_length(v_urg) > 0 THEN
    v_lat := (v_urg->-1->>'lat')::double precision; v_lng := (v_urg->-1->>'lng')::double precision; v_casas := 4;
  END IF;

  SELECT COALESCE(jsonb_agg(e ORDER BY e->>'chave'), '[]'::jsonb) INTO v_pick
    FROM jsonb_array_elements(v_stops) e
   WHERE e->>'grupo' = 'nucleo' AND e->>'tipo' <> 'entrega' AND e->>'chave' IS DISTINCT FROM v_atual;
  SELECT COALESCE(jsonb_agg(e ORDER BY (e->>'primeiro_aceite')::timestamptz, e->>'chave'), '[]'::jsonb) INTO v_entr
    FROM jsonb_array_elements(v_stops) e
   WHERE e->>'grupo' = 'nucleo' AND e->>'tipo' = 'entrega' AND e->>'chave' IS DISTINCT FROM v_atual;

  -- Regra 3: o primeiro aceite já atrasado → entregas pela ordem de aceitação.
  SELECT now() > (p.value->>'prazo')::timestamptz + make_interval(mins => v_tol)
    INTO v_atrasado_primeiro
    FROM jsonb_each(p_ped) p
   WHERE (p.value->>'classe')::int = 2
   ORDER BY (p.value->>'aceite')::timestamptz, p.key LIMIT 1;
  v_atrasado_primeiro := COALESCE(v_atrasado_primeiro, false);
  IF v_atrasado_primeiro THEN v_regra := 'aceitacao'; END IF;

  -- Plano A: recolhas pela estrada, depois entregas.
  v_res := public._viagem_melhor(v_lat, v_lng, v_casas, v_pick, false);
  v_planA := public._viagem_aplicar(v_pick, v_res->'ordem');
  IF jsonb_array_length(v_planA) > 0 THEN
    v_plat := (v_planA->-1->>'lat')::double precision; v_plng := (v_planA->-1->>'lng')::double precision; v_pcasas := 4;
  ELSE
    v_plat := v_lat; v_plng := v_lng; v_pcasas := v_casas;
  END IF;
  v_res2 := public._viagem_melhor(v_plat, v_plng, v_pcasas, v_entr, v_atrasado_primeiro);
  v_planA := v_planA || public._viagem_aplicar(v_entr, v_res2->'ordem');

  -- Guarda (regra 5): o já recolhido nunca passa do prazo por uma recolha nova.
  SELECT COALESCE(jsonb_agg(e ORDER BY (e->>'primeiro_aceite')::timestamptz), '[]'::jsonb) INTO v_entr_rec
    FROM jsonb_array_elements(v_entr) e WHERE (e->>'recolhido')::boolean;
  IF jsonb_array_length(v_pick) > 0 AND jsonb_array_length(v_entr_rec) > 0 THEN
    v_t := now(); v_ok := true;
    v_plat := v_lat; v_plng := v_lng; v_pcasas := v_casas;
    FOR s IN SELECT value FROM jsonb_array_elements(v_planA) LOOP
      SELECT x.segundos INTO v_seg FROM public._viagem_segundos(v_plat, v_plng,
        (s->>'lat')::double precision, (s->>'lng')::double precision, v_pcasas) x;
      v_t := v_t + make_interval(secs => v_seg
               + CASE s->>'tipo' WHEN 'compra' THEN 600 WHEN 'entrega' THEN 120 ELSE 180 END);
      IF s->>'tipo' = 'entrega' AND (s->>'recolhido')::boolean
         AND v_t > (p_ped->(s->'pedidos'->>0)->>'prazo')::timestamptz THEN
        v_ok := false;
      END IF;
      v_plat := (s->>'lat')::double precision; v_plng := (s->>'lng')::double precision; v_pcasas := 4;
    END LOOP;
    IF NOT v_ok THEN
      v_regra := 'guarda_recolhido';
      v_res := public._viagem_melhor(v_lat, v_lng, v_casas, v_entr_rec, v_atrasado_primeiro);
      v_planB := public._viagem_aplicar(v_entr_rec, v_res->'ordem');
      v_plat := (v_planB->-1->>'lat')::double precision; v_plng := (v_planB->-1->>'lng')::double precision;
      v_res := public._viagem_melhor(v_plat, v_plng, 4, v_pick, false);
      v_planB := v_planB || public._viagem_aplicar(v_pick, v_res->'ordem');
      SELECT COALESCE(jsonb_agg(e ORDER BY (e->>'primeiro_aceite')::timestamptz), '[]'::jsonb) INTO v_entr_resto
        FROM jsonb_array_elements(v_entr) e WHERE NOT (e->>'recolhido')::boolean;
      v_plat := (v_planB->-1->>'lat')::double precision; v_plng := (v_planB->-1->>'lng')::double precision;
      v_res := public._viagem_melhor(v_plat, v_plng, 4, v_entr_resto, v_atrasado_primeiro);
      v_planA := v_planB || public._viagem_aplicar(v_entr_resto, v_res->'ordem');
    END IF;
  END IF;

  -- Agendados pela hora marcada; Favor normal no fim.
  SELECT COALESCE(jsonb_agg(e ORDER BY (e->>'agendado_para')::timestamptz,
                             CASE WHEN e->>'tipo' = 'entrega' THEN 1 ELSE 0 END), '[]'::jsonb)
    INTO v_agend FROM jsonb_array_elements(v_stops) e
   WHERE e->>'grupo' = 'agendado' AND e->>'chave' IS DISTINCT FROM v_atual;
  SELECT COALESCE(jsonb_agg(e ORDER BY (e->>'primeiro_aceite')::timestamptz,
                             CASE WHEN e->>'tipo' = 'entrega' THEN 1 ELSE 0 END), '[]'::jsonb)
    INTO v_normal FROM jsonb_array_elements(v_stops) e
   WHERE e->>'grupo' = 'normal' AND e->>'chave' IS DISTINCT FROM v_atual;

  v_final := CASE WHEN v_atual_stop IS NOT NULL THEN jsonb_build_array(v_atual_stop) ELSE '[]'::jsonb END
             || v_urg || v_planA || v_agend || v_normal;

  -- Ordem do painel: vale se ainda cumprir "recolha antes da entrega".
  IF v_ordem_admin IS NOT NULL AND cardinality(v_ordem_admin) > 0 THEN
    WITH f AS (
      SELECT e, ord,
             COALESCE(array_position(v_ordem_admin, e->>'chave'), 1000 + ord::int) AS pos
        FROM jsonb_array_elements(v_final) WITH ORDINALITY AS t(e, ord)
    )
    SELECT jsonb_agg(f.e ORDER BY (f.e->>'chave' IS NOT DISTINCT FROM v_atual) DESC, f.pos) INTO v_res FROM f;
    v_ok := true; v_chaves := '{}';
    FOR s IN SELECT value FROM jsonb_array_elements(v_res) LOOP
      IF s->>'tipo' = 'entrega' AND NOT (s->>'recolhido')::boolean THEN
        IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v_res) r2
                        WHERE r2->>'tipo' <> 'entrega'
                          AND r2->'pedidos' ? (s->'pedidos'->>0)
                          AND r2->>'chave' = ANY (v_chaves)) THEN
          v_ok := false;
        END IF;
      END IF;
      v_chaves := v_chaves || (s->>'chave');
    END LOOP;
    IF v_ok THEN v_final := v_res; v_ordem_por := 'admin'; v_regra := 'admin'; END IF;
  END IF;

  IF v_atual IS NULL THEN
    v_atual := v_final->0->>'chave';
    v_decidido := 'sistema';
  END IF;

  -- ETA e detalhe de cada paragem.
  v_t := now(); v_plat := p_dlat; v_plng := p_dlng; v_pcasas := 3;
  FOR s IN SELECT value FROM jsonb_array_elements(v_final) LOOP
    v_ord := v_ord + 1;
    SELECT x.segundos, x.estimado INTO v_seg, v_est_flag FROM public._viagem_segundos(v_plat, v_plng,
      (s->>'lat')::double precision, (s->>'lng')::double precision, v_pcasas) x;
    IF v_est_flag AND v_plat IS NOT NULL AND (s->>'lat') IS NOT NULL THEN
      v_falta := v_falta || jsonb_build_array(jsonb_build_object(
        'o', jsonb_build_array(v_plat, v_plng), 'oc', v_pcasas,
        'd', jsonb_build_array((s->>'lat')::double precision, (s->>'lng')::double precision)));
    END IF;
    v_servico := CASE s->>'tipo' WHEN 'compra' THEN 600 WHEN 'entrega' THEN 120 ELSE 180 END;
    v_t := v_t + make_interval(secs => v_seg);
    SELECT COALESCE(jsonb_agg(
             (p_ped->x.oid) - 'r_lat' - 'r_lng' - 'e_lat' - 'e_lng' - 'classe' - 'aceite'
             || jsonb_build_object(
                  'atrasado', now() > ((p_ped->x.oid->>'prazo')::timestamptz + make_interval(mins => v_tol)))
             ORDER BY x.ord), '[]'::jsonb)
      INTO v_ped_stop
      FROM jsonb_array_elements_text(s->'pedidos') WITH ORDINALITY AS x(oid, ord);
    v_out := v_out || jsonb_build_array(jsonb_build_object(
      'ordem', v_ord, 'chave', s->>'chave', 'tipo', s->>'tipo', 'grupo', s->>'grupo',
      'atual', (s->>'chave') = v_atual,
      'loja', s->>'loja', 'morada', s->>'morada',
      'lat', (s->>'lat')::double precision, 'lng', (s->>'lng')::double precision,
      'segundos', v_seg, 'tempo_estimado', v_est_flag, 'eta', v_t,
      'pedidos', v_ped_stop));
    v_t := v_t + make_interval(secs => v_servico);
    v_plat := (s->>'lat')::double precision; v_plng := (s->>'lng')::double precision; v_pcasas := 4;
  END LOOP;

  RETURN jsonb_build_object('paragens', v_out, 'atual', v_atual, 'decidido_por', v_decidido,
    'ordem_por', v_ordem_por, 'regra', v_regra, 'tolerancia_min', v_tol, 'tempos_em_falta', v_falta);
END $$;

-- A porta: carrega os pedidos do estafeta, chama o plano e grava a paragem atual.
CREATE OR REPLACE FUNCTION public._viagem_calcular(p_uid uuid, p_gravar boolean DEFAULT true)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_max    int := public._viagem_cfg('viagem_max_pedidos', 3)::int;
  v_longe  int := public._viagem_cfg('viagem_aviso_longe_m', 150)::int;
  v_dlat double precision; v_dlng double precision;
  v_ped jsonb; v_n_ped int;
  v_est jsonb;
  v_plano jsonb;
  v_oid text;
BEGIN
  IF p_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'erro', 'sem_estafeta'); END IF;
  PERFORM public._viagem_letras(p_uid);

  SELECT d.lat, d.lng INTO v_dlat, v_dlng FROM public.drivers d
   WHERE d.user_id = p_uid ORDER BY d.updated_at DESC NULLS LAST LIMIT 1;

  SELECT COALESCE(jsonb_object_agg(p.order_id, to_jsonb(p)), '{}'::jsonb), count(*)
    INTO v_ped, v_n_ped
    FROM public._viagem_pedidos(p_uid) p;

  IF v_n_ped = 0 THEN
    IF p_gravar THEN
      UPDATE public.viagem_estado SET paragem_atual = NULL, ordem_admin = NULL,
             decidido_por = 'sistema', atualizado_em = now()
       WHERE driver_uid = p_uid AND paragem_atual IS NOT NULL;
    END IF;
    RETURN jsonb_build_object('ok', true, 'driver_uid', p_uid, 'paragens', '[]'::jsonb,
      'pedidos', '[]'::jsonb, 'total_paragens', 0, 'atual', NULL, 'calculado_em', now(),
      'aviso_longe_m', v_longe, 'max_pedidos', v_max);
  END IF;

  SELECT to_jsonb(e) INTO v_est FROM public.viagem_estado e WHERE e.driver_uid = p_uid;
  v_plano := public._viagem_plano(v_ped, COALESCE(v_est, '{}'::jsonb), v_dlat, v_dlng);

  IF p_gravar THEN
    INSERT INTO public.viagem_estado (driver_uid, paragem_atual, decidido_por, atualizado_em)
    VALUES (p_uid, v_plano->>'atual', v_plano->>'decidido_por', now())
    ON CONFLICT (driver_uid) DO UPDATE
      SET paragem_atual = EXCLUDED.paragem_atual,
          decidido_por = EXCLUDED.decidido_por,
          atualizado_em = now()
      WHERE public.viagem_estado.paragem_atual IS DISTINCT FROM EXCLUDED.paragem_atual;
    -- Gémea: o em curso da fila = o primeiro pedido da paragem atual.
    SELECT e->'pedidos'->0->>'order_id' INTO v_oid
      FROM jsonb_array_elements(v_plano->'paragens') e WHERE (e->>'atual')::boolean LIMIT 1;
    IF v_oid IS NOT NULL THEN
      INSERT INTO public.estafeta_pedido_em_curso (driver_uid, order_id, desde)
      VALUES (p_uid, v_oid, now())
      ON CONFLICT (driver_uid) DO UPDATE SET order_id = EXCLUDED.order_id, desde = now()
        WHERE public.estafeta_pedido_em_curso.order_id IS DISTINCT FROM EXCLUDED.order_id;
    END IF;
  END IF;

  RETURN v_plano || jsonb_build_object(
    'ok', true,
    'driver_uid', p_uid,
    'total_paragens', jsonb_array_length(v_plano->'paragens'),
    'pedidos', (SELECT COALESCE(jsonb_agg(jsonb_build_object(
                   'order_id', p.key, 'letra', p.value->>'letra', 'cor', p.value->>'cor',
                   'cliente', p.value->>'cliente', 'codigo', p.value->>'codigo',
                   'status', p.value->>'status') ORDER BY p.value->>'letra'), '[]'::jsonb)
                  FROM jsonb_each(v_ped) p),
    'acima_do_maximo', v_n_ped > v_max,
    'max_pedidos', v_max,
    'aviso_longe_m', v_longe,
    'estafeta_lat', v_dlat, 'estafeta_lng', v_dlng,
    'calculado_em', now());
END $$;

REVOKE ALL ON FUNCTION public._viagem_plano(jsonb, jsonb, double precision, double precision) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._viagem_calcular(uuid, boolean) FROM PUBLIC, anon, authenticated;

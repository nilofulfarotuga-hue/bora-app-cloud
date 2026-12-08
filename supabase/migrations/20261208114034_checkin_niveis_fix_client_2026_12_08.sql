-- Check-in por níveis (08/12/2026): client_checkin_premios() devolve 'pedidos' (válidos, dias,
-- mínimo em produtos, níveis), 'regras_url' e, em cada marco e vale, 'pedidos_precisos' e 'pedidos_faltam'.
-- Aplicada em produção pela Claude.ai por MCP a 08/12/2026 ~11:40; cópia fiel (missão checkin-niveis-2026-12-08).
CREATE OR REPLACE FUNCTION public.client_checkin_premios()
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $function$
DECLARE
  v_uid     uuid := auth.uid();
  v_est     jsonb;
  v_vales   jsonb;
  v_novos   jsonb;
  v_validos integer;
  v_niv     jsonb := public._checkin_niveis();
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'sem_sessao');
  END IF;
  v_est := public._checkin_estado_marcos(v_uid);
  v_validos := public._checkin_pedidos_validos(v_uid);
  v_est := jsonb_set(v_est, '{marcos}', COALESCE((
    SELECT jsonb_agg(m || jsonb_build_object(
             'pedidos_precisos', public._checkin_pedidos_precisos(m ->> 'tipo', (m ->> 'valor_cents')::int),
             'pedidos_faltam', GREATEST(public._checkin_pedidos_precisos(m ->> 'tipo', (m ->> 'valor_cents')::int) - v_validos, 0))
           ORDER BY o)
      FROM jsonb_array_elements(COALESCE(v_est -> 'marcos', '[]'::jsonb)) WITH ORDINALITY AS t(m, o)), '[]'::jsonb));
  SELECT COALESCE(jsonb_agg(public._checkin_vale_json(x) || jsonb_build_object(
             'pedidos_precisos', public._checkin_pedidos_precisos(x.tipo, x.valor_cents),
             'pedidos_faltam', CASE WHEN x.estado = 'a_espera_pedido'
                                    THEN GREATEST(public._checkin_pedidos_precisos(x.tipo, x.valor_cents) - v_validos, 0) ELSE 0 END)
           ORDER BY x.emitido_em DESC), '[]'::jsonb)
    INTO v_vales
    FROM (SELECT * FROM public.checkin_premios_vales y
           WHERE y.user_id = v_uid ORDER BY y.emitido_em DESC LIMIT 60) x;
  SELECT COALESCE(jsonb_agg(z.id), '[]'::jsonb) INTO v_novos
    FROM public.checkin_premios_vales z
   WHERE z.user_id = v_uid AND z.visto_em IS NULL
     AND z.estado IN ('por_usar','guardado','a_espera_pedido');
  RETURN v_est || jsonb_build_object(
    'ok', true,
    'texto', COALESCE(public._checkin_marco_cfg('checkin_marco_texto', 'null'::jsonb) #>> '{}', ''),
    'pedidos', jsonb_build_object(
      'validos', v_validos,
      'dias', (v_niv ->> 'dias')::int,
      'minimo_produtos_cents', (v_niv ->> 'minimo_produtos_cents')::int,
      'niveis', jsonb_build_array(
        jsonb_build_object('nivel', 'pequeno', 'ate_cents', (v_niv ->> 'medio_desde_cents')::int, 'pedidos', (v_niv ->> 'pedidos_pequeno')::int),
        jsonb_build_object('nivel', 'medio', 'desde_cents', (v_niv ->> 'medio_desde_cents')::int, 'ate_cents', (v_niv ->> 'grande_desde_cents')::int, 'pedidos', (v_niv ->> 'pedidos_medio')::int),
        jsonb_build_object('nivel', 'grande', 'desde_cents', (v_niv ->> 'grande_desde_cents')::int, 'pedidos', (v_niv ->> 'pedidos_grande')::int))),
    'regras_url', 'https://boraguarda.com/regras-checkin',
    'vales', v_vales,
    'novos', v_novos);
END;
$function$;

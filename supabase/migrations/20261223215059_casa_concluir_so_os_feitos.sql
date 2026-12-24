-- 23/12/2026 (autorizado pelo Danilo às 21:50): numa visita com vários trabalhos, o profissional marca os que acabou.
-- Só esses fecham e entram na conta; o resto volta a "aceite" para o dia combinado com o cliente.
-- Função nova: casa_avancar fica igual para as apps já instaladas. Não muda preços nem comissões.
CREATE OR REPLACE FUNCTION public.casa_concluir_trabalhos(p_pedido_id uuid, p_feitos uuid[], p_resto_em timestamptz DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE
  c casa_profissionais := public._casa_prof_atual(); b casa_pedidos; r casa_pedidos;
  v_visita uuid[]; v_feitos uuid[]; v_resto uuid[]; v_total int; v_cash int; v_resumo text; v_quando text;
BEGIN
  SELECT * INTO b FROM casa_pedidos WHERE id = p_pedido_id;
  IF b.id IS NULL OR b.profissional_id IS DISTINCT FROM c.id THEN RAISE EXCEPTION 'sem_permissao' USING ERRCODE = '42501'; END IF;
  PERFORM 1 FROM casa_pedidos x
   WHERE COALESCE(x.pedido_origem_id, x.id) = COALESCE(b.pedido_origem_id, b.id) AND x.profissional_id = c.id
   ORDER BY x.id FOR UPDATE;

  SELECT array_agg(x.id) INTO v_visita FROM casa_pedidos x
   WHERE COALESCE(x.pedido_origem_id, x.id) = COALESCE(b.pedido_origem_id, b.id) AND x.profissional_id = c.id
     AND x.estado = 'em_curso';
  SELECT array_agg(i) FILTER (WHERE i = ANY (p_feitos)), array_agg(i) FILTER (WHERE NOT i = ANY (p_feitos))
    INTO v_feitos, v_resto FROM unnest(v_visita) i;
  IF v_feitos IS NULL OR NOT (p_feitos <@ v_visita) THEN RAISE EXCEPTION 'estado_invalido'; END IF;

  IF NOT EXISTS (SELECT 1 FROM casa_pedido_fotos WHERE pedido_id = ANY (v_visita) AND tipo = 'depois') THEN
    RAISE EXCEPTION 'foto_depois_em_falta';
  END IF;
  IF EXISTS (SELECT 1 FROM casa_extras WHERE pedido_id = ANY (v_feitos) AND estado = 'pedido') THEN
    RAISE EXCEPTION 'extra_por_responder';
  END IF;
  IF v_resto IS NOT NULL AND (p_resto_em IS NULL OR p_resto_em <= now() OR p_resto_em > now() + interval '60 days') THEN
    RAISE EXCEPTION 'data_do_resto_invalida';
  END IF;

  FOR r IN SELECT * FROM casa_pedidos WHERE id = ANY (v_feitos) LOOP
    UPDATE casa_pedidos SET estado = 'concluido', done_at = now() WHERE id = r.id;
    PERFORM public._casa_evento(r.id, r.estado, 'concluido', 'handyman',
      jsonb_build_object('junto_com', v_feitos, 'ficou_por_fazer', COALESCE(to_jsonb(v_resto), '[]'::jsonb)));
  END LOOP;
  FOR r IN SELECT * FROM casa_pedidos WHERE id = ANY (v_resto) LOOP
    UPDATE casa_pedidos SET estado = 'aceite', scheduled_at = p_resto_em,
           on_the_way_at = NULL, arrived_at = NULL, started_at = NULL, stuck_alerted_at = NULL,
           -- O aviso abaixo já diz o dia: não repetir logo o lembrete das 24 h.
           reminder_24h_sent_at = CASE WHEN p_resto_em < now() + interval '24 hours' THEN now() END,
           reminder_2h_sent_at = CASE WHEN p_resto_em < now() + interval '2 hours' THEN now() END
     WHERE id = r.id;
    PERFORM public._casa_evento(r.id, r.estado, 'aceite', 'handyman',
      jsonb_build_object('motivo', 'fica para outro dia', 'marcado_para', p_resto_em));
  END LOOP;

  SELECT sum(x.total_cents), COALESCE(sum(x.total_cents) FILTER (WHERE x.payment_method = 'cash'), 0),
         string_agg(COALESCE(s.nome, 'Trabalho') || ' ' || public._casa_euro(x.total_cents), ' + ' ORDER BY x.created_at)
    INTO v_total, v_cash, v_resumo
    FROM casa_pedidos x LEFT JOIN casa_servicos s ON s.id = x.servico_id WHERE x.id = ANY (v_feitos);
  v_quando := CASE WHEN v_resto IS NOT NULL THEN ' O resto fica para ' || to_char(p_resto_em AT TIME ZONE 'Europe/Lisbon', 'DD/MM "às" HH24:MI') || '.' ELSE '' END;

  PERFORM public._casa_notificar(b.client_user_id, 'client', 'casa_status', 'Trabalho terminado',
    CASE WHEN v_cash > 0 THEN 'Total a pagar em dinheiro: ' || public._casa_euro(v_cash) || ' (' || v_resumo || ').'
         ELSE v_resumo || '.' END || v_quando || ' Vê as fotos e confirma na app.', v_feitos[1]);
  PERFORM public._casa_notificar(c.user_id, 'handyman', 'casa_status',
    CASE WHEN v_cash > 0 THEN 'Recebe ' || public._casa_euro(v_cash) || ' em dinheiro' ELSE 'Já está tudo pago na app' END,
    v_resumo || ' = ' || public._casa_euro(v_total)
    || CASE WHEN v_total > v_cash AND v_cash > 0 THEN '. Pago na app: ' || public._casa_euro(v_total - v_cash) ELSE '' END || '.' || v_quando, v_feitos[1]);
  RETURN public._casa_pedido_json(b.id, 'profissional');
END $f$;
REVOKE ALL ON FUNCTION public.casa_concluir_trabalhos(uuid, uuid[], timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.casa_concluir_trabalhos(uuid, uuid[], timestamptz) TO authenticated;

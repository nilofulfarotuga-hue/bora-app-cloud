-- 23/12/2026 (Danilo, 18:05; autorizado 18:08): trabalhos acrescentados na mesma casa são UMA visita: o profissional
-- carrega uma vez em cada passo e, ao finalizar, vê o total a receber com cada trabalho discriminado.
-- Não muda preços nem comissões.
CREATE OR REPLACE FUNCTION public._casa_visita_json(p casa_pedidos)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
  WITH i AS (
    SELECT x.id, x.created_at, x.estado, x.total_cents, x.payment_method,
           COALESCE((SELECT s.nome FROM casa_servicos s WHERE s.id = x.servico_id), 'Trabalho') AS nome
      FROM casa_pedidos x
     WHERE COALESCE(x.pedido_origem_id, x.id) = COALESCE(p.pedido_origem_id, p.id)
       AND x.profissional_id = p.profissional_id
       AND (x.id = p.id
            OR (p.done_at IS NULL AND x.estado IN ('aceite','a_caminho','chegou','em_curso'))
            OR (p.done_at IS NOT NULL AND x.done_at = p.done_at AND x.estado NOT IN ('cancelado','expirado'))))
  SELECT CASE WHEN count(*) < 2 THEN NULL ELSE jsonb_build_object(
           'itens', jsonb_agg(jsonb_build_object('id', id, 'nome', nome, 'estado', estado, 'total_cents', total_cents,
                                                 'em_dinheiro', payment_method = 'cash') ORDER BY created_at),
           'total_cents', sum(total_cents),
           'a_receber_cents', COALESCE(sum(total_cents) FILTER (WHERE payment_method = 'cash'), 0),
           'pago_na_app_cents', COALESCE(sum(total_cents) FILTER (WHERE payment_method <> 'cash'), 0),
           'resumo', string_agg(nome || ' ' || public._casa_euro(total_cents), ' + ' ORDER BY created_at)) END
    FROM i
$f$;
REVOKE ALL ON FUNCTION public._casa_visita_json(casa_pedidos) FROM PUBLIC, anon, authenticated;

DO $m$ DECLARE d text; n text; BEGIN
  d := pg_get_functiondef('public._casa_pedido_json(uuid,text)'::regprocedure);
  n := replace(d, $a$'pedido_origem_id', p.pedido_origem_id,$a$,
                  $a$'pedido_origem_id', p.pedido_origem_id,
    'visita', CASE WHEN p.profissional_id IS NOT NULL THEN public._casa_visita_json(p) END,$a$);
  IF n = d THEN RAISE EXCEPTION '_casa_pedido_json mudou'; END IF;
  EXECUTE n;
END $m$;

CREATE OR REPLACE FUNCTION public.casa_avancar(p_pedido_id uuid, p_para text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE
  c casa_profissionais := public._casa_prof_atual(); b casa_pedidos; v_de text; r casa_pedidos;
  v_ordem text[] := ARRAY['aceite','a_caminho','chegou','em_curso','concluido'];
  v_ids uuid[]; v_vis jsonb; v_n int; v_nome text;
BEGIN
  SELECT * INTO b FROM casa_pedidos WHERE id = p_pedido_id;
  IF b.id IS NULL OR b.profissional_id IS DISTINCT FROM c.id THEN RAISE EXCEPTION 'sem_permissao' USING ERRCODE = '42501'; END IF;
  -- Os trabalhos da mesma visita andam juntos (sempre fechados pela mesma ordem).
  PERFORM 1 FROM casa_pedidos x
   WHERE COALESCE(x.pedido_origem_id, x.id) = COALESCE(b.pedido_origem_id, b.id) AND x.profissional_id = c.id
   ORDER BY x.id FOR UPDATE;
  SELECT * INTO b FROM casa_pedidos WHERE id = p_pedido_id;
  v_de := CASE p_para WHEN 'a_caminho' THEN 'aceite' WHEN 'chegou' THEN 'a_caminho'
                      WHEN 'em_curso' THEN 'chegou' WHEN 'concluido' THEN 'em_curso' END;
  IF v_de IS NULL OR b.estado <> v_de THEN RAISE EXCEPTION 'estado_invalido'; END IF;

  SELECT array_agg(x.id) INTO v_ids FROM casa_pedidos x
   WHERE COALESCE(x.pedido_origem_id, x.id) = COALESCE(b.pedido_origem_id, b.id) AND x.profissional_id = c.id
     AND x.estado IN ('aceite','a_caminho','chegou','em_curso')
     AND array_position(v_ordem, x.estado) < array_position(v_ordem, p_para);

  IF p_para = 'concluido' THEN
    IF NOT EXISTS (SELECT 1 FROM casa_pedido_fotos WHERE pedido_id = ANY (v_ids) AND tipo = 'depois') THEN
      RAISE EXCEPTION 'foto_depois_em_falta';
    END IF;
    IF EXISTS (SELECT 1 FROM casa_extras WHERE pedido_id = ANY (v_ids) AND estado = 'pedido') THEN
      RAISE EXCEPTION 'extra_por_responder';
    END IF;
  END IF;

  FOR r IN SELECT * FROM casa_pedidos WHERE id = ANY (v_ids) LOOP
    UPDATE casa_pedidos SET estado = p_para,
           on_the_way_at = COALESCE(on_the_way_at, now()),
           arrived_at = CASE WHEN p_para IN ('chegou','em_curso','concluido') THEN COALESCE(arrived_at, now()) ELSE arrived_at END,
           started_at = CASE WHEN p_para IN ('em_curso','concluido') THEN COALESCE(started_at, now()) ELSE started_at END,
           done_at = CASE WHEN p_para = 'concluido' THEN now() ELSE done_at END
     WHERE id = r.id;
    PERFORM public._casa_evento(r.id, r.estado, p_para, 'handyman',
      CASE WHEN r.id = b.id THEN '{}'::jsonb ELSE jsonb_build_object('junto_com', b.id) END);
  END LOOP;

  SELECT * INTO b FROM casa_pedidos WHERE id = p_pedido_id;
  v_vis := public._casa_visita_json(b);
  v_n := COALESCE(jsonb_array_length(v_vis -> 'itens'), 1);
  v_nome := CASE WHEN v_n > 1 THEN v_n || ' trabalhos' ELSE COALESCE((SELECT nome FROM casa_servicos WHERE id = b.servico_id), 'Casa') END;

  PERFORM public._casa_notificar(b.client_user_id, 'client', 'casa_status',
    CASE p_para WHEN 'a_caminho' THEN 'O profissional está a caminho' WHEN 'chegou' THEN 'O profissional chegou'
                WHEN 'em_curso' THEN 'O trabalho começou' ELSE 'Trabalho terminado' END,
    CASE WHEN p_para = 'concluido' AND v_n > 1 AND (v_vis ->> 'a_receber_cents')::int > 0
           THEN 'Total a pagar em dinheiro: ' || public._casa_euro((v_vis ->> 'a_receber_cents')::int) || ' (' || (v_vis ->> 'resumo') || '). Vê as fotos e confirma na app.'
         WHEN p_para = 'concluido' THEN 'Vê as fotos e confirma na app se ficou bem.'
         ELSE c.name || ' — ' || v_nome || '.' END,
    b.id);
  IF v_n > 1 AND p_para = 'em_curso' THEN
    PERFORM public._casa_notificar(c.user_id, 'handyman', 'casa_status', 'Começaste os ' || v_n || ' trabalhos desta casa',
      'Finaliza só quando acabares todos: ' || (v_vis ->> 'resumo') || '. Total ' || public._casa_euro((v_vis ->> 'total_cents')::int) || '.', b.id);
  ELSIF v_n > 1 AND p_para = 'concluido' THEN
    PERFORM public._casa_notificar(c.user_id, 'handyman', 'casa_status',
      CASE WHEN (v_vis ->> 'a_receber_cents')::int > 0 THEN 'Recebe ' || public._casa_euro((v_vis ->> 'a_receber_cents')::int) || ' em dinheiro' ELSE 'Já está tudo pago na app' END,
      (v_vis ->> 'resumo') || ' = ' || public._casa_euro((v_vis ->> 'total_cents')::int)
      || CASE WHEN (v_vis ->> 'pago_na_app_cents')::int > 0 THEN '. Pago na app: ' || public._casa_euro((v_vis ->> 'pago_na_app_cents')::int) ELSE '' END || '.', b.id);
  END IF;
  RETURN public._casa_pedido_json(b.id, 'profissional');
END $f$;

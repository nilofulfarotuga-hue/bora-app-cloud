-- 24/12/2026 (ordem do Danilo): o ganho do dia e da semana soma TUDO o que o
-- profissional fez. Lavagem, limpeza e Casa contam quando ELE termina o
-- trabalho, sem esperar a confirmacao do cliente. So o que se mostra: acertos,
-- pagamentos e tokens continuam como estavam.
CREATE OR REPLACE FUNCTION public.meus_ganhos_semana(p_semana date DEFAULT NULL::date, p_user_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_caller  uuid := auth.uid();
  v_uid     uuid;
  v_seg     date;   -- segunda-feira da semana pedida (Lisboa)
  v_atual   date;
  v_ini     timestamptz;
  v_fim     timestamptz;
  v_emp     timestamptz := public.empresa_aberta_em();  -- 04/12/2026: nada de antes da empresa
  v_emp_seg date;
  v_papeis  text[];
  v_tem_drv boolean;
  v_cl_id   uuid;
  v_ws_id   uuid;
  v_casa_id uuid;
  v_out     jsonb;
BEGIN
  IF v_caller IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'auth_required');
  END IF;
  v_uid := COALESCE(p_user_id, v_caller);
  IF v_uid <> v_caller AND NOT public.is_admin() THEN
    RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
  END IF;

  v_atual   := date_trunc('week', now() AT TIME ZONE 'Europe/Lisbon')::date;
  v_seg     := date_trunc('week', COALESCE(p_semana, v_atual)::timestamp)::date;
  v_emp_seg := date_trunc('week', v_emp AT TIME ZONE 'Europe/Lisbon')::date;
  IF v_seg < v_emp_seg THEN v_seg := v_emp_seg; END IF;  -- as setas não recuam para antes da empresa
  v_ini   := GREATEST(v_seg::timestamp AT TIME ZONE 'Europe/Lisbon', v_emp);
  v_fim   := (v_seg + 7)::timestamp AT TIME ZONE 'Europe/Lisbon';

  SELECT COALESCE(array_agg(DISTINCT ur.role), ARRAY[]::text[])
    INTO v_papeis FROM public.user_roles ur WHERE ur.user_id = v_uid;
  v_tem_drv := EXISTS (SELECT 1 FROM public.drivers d WHERE d.user_id = v_uid);
  SELECT c.id INTO v_cl_id   FROM public.cleaners c            WHERE c.user_id = v_uid LIMIT 1;
  SELECT w.id INTO v_ws_id   FROM public.washers w             WHERE w.user_id = v_uid LIMIT 1;
  SELECT p.id INTO v_casa_id FROM public.casa_profissionais p  WHERE p.user_id = v_uid LIMIT 1;

  WITH trab AS (
    -- entregas, compras e corridas (a mesma fonte do extrato)
    SELECT 'entregas'::text AS papel, t.quando, t.descricao, t.ganhou_cents::bigint AS cents,
           COALESCE(t.tokens, 0) AS tokens, COALESCE(t.recebeu_em_mao_cents, 0) AS em_mao,
           true AS conta_trabalho
      FROM public._prestador_trabalhos(v_uid, v_ini) t
     WHERE v_tem_drv AND t.quando < v_fim
    UNION ALL
    SELECT 'limpeza', COALESCE(b.done_at, b.completed_at), 'Limpeza', COALESCE(b.cleaner_earnings_cents, 0)::bigint, 0,
           0, true
      FROM public.cleaning_bookings b
     WHERE v_cl_id IS NOT NULL AND b.cleaner_id = v_cl_id AND b.status IN ('done', 'completed')
       AND COALESCE(b.is_test_order, false) = false
       AND COALESCE(b.done_at, b.completed_at) >= v_ini AND COALESCE(b.done_at, b.completed_at) < v_fim
    UNION ALL
    SELECT 'lavagem', COALESCE(b.delivered_at, b.completed_at), 'Lavagem de carro', COALESCE(b.washer_earnings_cents, 0)::bigint, 0,
           0, true
      FROM public.carwash_bookings b
     WHERE v_ws_id IS NOT NULL AND b.washer_id = v_ws_id AND b.status IN ('delivered', 'completed')
       AND COALESCE(b.delivered_at, b.completed_at) >= v_ini AND COALESCE(b.delivered_at, b.completed_at) < v_fim
    UNION ALL
    SELECT 'casa', COALESCE(p.done_at, p.confirmed_at),
           COALESCE((SELECT s.nome FROM public.casa_servicos s WHERE s.id = p.servico_id), 'Casa e manutenção'),
           COALESCE(p.ganho_cents, 0)::bigint, 0,
           CASE WHEN p.payment_method = 'cash' THEN COALESCE(p.total_cents, 0) ELSE 0 END, true
      FROM public.casa_pedidos p
     WHERE v_casa_id IS NOT NULL AND p.profissional_id = v_casa_id AND p.estado IN ('concluido', 'confirmado')
       AND COALESCE(p.done_at, p.confirmed_at) >= v_ini AND COALESCE(p.done_at, p.confirmed_at) < v_fim
    UNION ALL
    SELECT 'gorjetas', t.paid_at, 'Gorjeta', COALESCE(t.liquido_prestador_cents, 0)::bigint, 0, 0, false
      FROM public.tips t
     WHERE t.provider_user_id = v_uid AND t.status = 'succeeded'
       AND t.paid_at >= v_ini AND t.paid_at < v_fim
  ),
  dias AS (
    SELECT g.d::date AS dia,
           COALESCE(sum(x.cents), 0)::bigint AS cents,
           count(x.papel) FILTER (WHERE x.conta_trabalho)::int AS n
      FROM generate_series(v_seg::timestamp, (v_seg + 6)::timestamp, interval '1 day') g(d)
      LEFT JOIN trab x ON (x.quando AT TIME ZONE 'Europe/Lisbon')::date = g.d::date
     GROUP BY g.d
  ),
  -- os tipos de trabalho em que a pessoa está INSCRITA (lidos das inscrições,
  -- nunca uma lista fixa) + gorjetas só quando houve
  papeis AS (
    SELECT 1 AS ord, 'entregas'::text AS papel, 'Entregas'::text AS titulo
     WHERE v_tem_drv OR v_papeis && ARRAY['driver','delivery']
    UNION ALL SELECT 2, 'limpeza', 'Limpeza'
     WHERE v_cl_id IS NOT NULL OR 'cleaner' = ANY(v_papeis)
    UNION ALL SELECT 3, 'lavagem', 'Lavagem de carros'
     WHERE v_ws_id IS NOT NULL OR 'washer' = ANY(v_papeis)
    UNION ALL SELECT 4, 'casa', 'Casa e manutenção'
     WHERE v_casa_id IS NOT NULL OR 'handyman' = ANY(v_papeis)
    UNION ALL SELECT 5, 'gorjetas', 'Gorjetas'
     WHERE EXISTS (SELECT 1 FROM trab WHERE papel = 'gorjetas')
  )
  SELECT jsonb_build_object(
    'ok', true,
    'user_id', v_uid,
    'semana_inicio', to_char(v_seg, 'YYYY-MM-DD'),
    'semana_fim', to_char(v_seg + 6, 'YYYY-MM-DD'),
    'semana_txt', to_char(v_seg, 'DD/MM') || ' – ' || to_char(v_seg + 6, 'DD/MM'),
    'e_semana_atual', v_seg = v_atual,
    'tem_semana_seguinte', v_seg < v_atual,
    'tem_semana_anterior', v_seg > v_emp_seg,
    'empresa_aberta_em', to_char(v_emp AT TIME ZONE 'Europe/Lisbon', 'YYYY-MM-DD'),
    -- o cartão "Ganhos de hoje" lê daqui: o número do ecrã inicial é a barra de hoje
    'hoje', to_char((now() AT TIME ZONE 'Europe/Lisbon')::date, 'YYYY-MM-DD'),
    'hoje_cents', COALESCE((SELECT d.cents FROM dias d
                             WHERE d.dia = (now() AT TIME ZONE 'Europe/Lisbon')::date), 0),
    'total_cents', (SELECT COALESCE(sum(cents), 0) FROM trab),
    'trabalhos', (SELECT count(*) FROM trab WHERE conta_trabalho),
    'tokens', (SELECT COALESCE(sum(tokens), 0) FROM trab),
    -- tempo online: o servidor não guarda um registo fiável (só is_online e o
    -- heartbeat do momento). Não se inventa: a app mostra só 2 números.
    'online_min', NULL,
    'dias', (SELECT jsonb_agg(jsonb_build_object(
               'dia', to_char(d.dia, 'YYYY-MM-DD'),
               'rotulo', (ARRAY['seg','ter','qua','qui','sex','sáb','dom'])[extract(isodow FROM d.dia)::int],
               'total_cents', d.cents, 'trabalhos', d.n) ORDER BY d.dia) FROM dias d),
    'por_papel', COALESCE((SELECT jsonb_agg(jsonb_build_object(
               'papel', p.papel, 'titulo', p.titulo,
               'total_cents', COALESCE((SELECT sum(x.cents) FROM trab x WHERE x.papel = p.papel), 0),
               'trabalhos', (SELECT count(*) FROM trab x WHERE x.papel = p.papel AND x.conta_trabalho))
               ORDER BY p.ord) FROM papeis p), '[]'::jsonb),
    'lista', COALESCE((SELECT jsonb_agg(jsonb_build_object(
               'papel', x.papel,
               'quando_txt', to_char(x.quando AT TIME ZONE 'Europe/Lisbon', 'DD/MM HH24:MI'),
               'dia', to_char(x.quando AT TIME ZONE 'Europe/Lisbon', 'YYYY-MM-DD'),
               'descricao', left(x.descricao, 80),
               'ganhou_cents', x.cents, 'tokens', x.tokens,
               'recebeu_em_mao_cents', x.em_mao) ORDER BY x.quando DESC) FROM trab x), '[]'::jsonb),
    'bora_mbway', public.bora_mbway_para_cobranca()
  ) INTO v_out;
  RETURN v_out;
END
$function$;

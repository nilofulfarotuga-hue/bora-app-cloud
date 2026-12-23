-- 23/12/2026 — "Falar com o profissional" em todas as categorias + acrescentar serviço ao pedido da Casa.
-- Caso real: cliente da Casa recebeu mensagem do profissional, tocou no aviso e a app procurou o pedido
-- em `orders` (só entregas). Aqui:
-- o telefone do lavador, o aviso das mensagens da lavagem e o "acrescentar serviço" da Casa.

ALTER TABLE public.casa_pedidos ADD COLUMN IF NOT EXISTS pedido_origem_id uuid REFERENCES public.casa_pedidos(id);
CREATE INDEX IF NOT EXISTS ix_casa_pedidos_origem ON public.casa_pedidos (pedido_origem_id) WHERE pedido_origem_id IS NOT NULL;
COMMENT ON COLUMN public.casa_pedidos.pedido_origem_id IS 'Trabalho acrescentado pelo cliente a este pedido (mesma visita, mesmo profissional primeiro).';

-- O profissional do pedido de origem (só enquanto lá está): NULL nos pedidos normais.
CREATE OR REPLACE FUNCTION public._casa_prof_da_origem(p_pedido_id uuid)
RETURNS uuid LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
  SELECT o.profissional_id FROM casa_pedidos f JOIN casa_pedidos o ON o.id = f.pedido_origem_id
   WHERE f.id = p_pedido_id AND o.estado IN ('aceite','a_caminho','chegou','em_curso','concluido')
$f$;

CREATE OR REPLACE FUNCTION public._casa_disponivel(p_prof_id uuid, p_start timestamptz, p_duracao_min integer, p_ignorar uuid DEFAULT NULL::uuid)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE
  v_local timestamp := p_start AT TIME ZONE 'Europe/Lisbon';
  v_fim timestamp := (p_start AT TIME ZONE 'Europe/Lisbon') + make_interval(mins => p_duracao_min);
  v_mesma_visita boolean := p_ignorar IS NOT NULL AND public._casa_prof_da_origem(p_ignorar) = p_prof_id;
BEGIN
  -- Trabalho acrescentado na mesma visita: ele já lá está, é ele que decide se aceita.
  IF NOT COALESCE(v_mesma_visita, false) THEN
    IF v_fim::date > v_local::date THEN RETURN false; END IF;
    IF NOT EXISTS (SELECT 1 FROM casa_disponibilidade d
                    WHERE d.profissional_id = p_prof_id
                      AND d.weekday = EXTRACT(dow FROM v_local)::smallint
                      AND d.start_time <= v_local::time AND d.end_time >= v_fim::time) THEN
      RETURN false;
    END IF;
  END IF;
  RETURN NOT EXISTS (
    SELECT 1 FROM casa_pedidos b
     WHERE b.profissional_id = p_prof_id AND b.id IS DISTINCT FROM p_ignorar
       AND b.estado IN ('aceite','a_caminho','chegou','em_curso')
       AND NOT (COALESCE(v_mesma_visita, false)
                AND b.id = (SELECT pedido_origem_id FROM casa_pedidos WHERE id = p_ignorar))
       AND tstzrange(b.scheduled_at, b.scheduled_at + make_interval(mins => b.duracao_min))
           && tstzrange(p_start, p_start + make_interval(mins => p_duracao_min)));
END $f$;

-- Remendos cirúrgicos nas funções vivas: se o texto esperado não estiver lá, a migração pára.
DO $m$
DECLARE d text; n text;
BEGIN
  d := pg_get_functiondef('public._casa_elegiveis(uuid)'::regprocedure);
  n := replace(d, 'ORDER BY 5 DESC, 4 ASC', 'ORDER BY (c.id = public._casa_prof_da_origem(p_pedido_id)) DESC NULLS LAST, 5 DESC, 4 ASC');
  IF n = d THEN RAISE EXCEPTION '_casa_elegiveis mudou'; END IF;
  EXECUTE n;

  d := pg_get_functiondef('public._casa_proxima_oferta(uuid)'::regprocedure);
  n := replace(d, $a$'casa_offer', 'Novo trabalho Casa',$a$,
    $a$'casa_offer', CASE WHEN e.profissional_id = public._casa_prof_da_origem(b.id) THEN 'O cliente quer mais um trabalho' ELSE 'Novo trabalho Casa' END,$a$);
  IF n = d THEN RAISE EXCEPTION '_casa_proxima_oferta mudou'; END IF;
  EXECUTE n;

  d := pg_get_functiondef('public._casa_pedido_json(uuid,text)'::regprocedure);
  n := replace(d, $a$'pode_contactar', v_contacto,$a$,
    $a$'pode_contactar', v_contacto,
    'pedido_origem_id', p.pedido_origem_id,
    'pode_acrescentar', (p_vista = 'cliente' AND p.pedido_origem_id IS NULL AND p.profissional_id IS NOT NULL
                         AND p.estado IN ('aceite','a_caminho','chegou','em_curso','concluido')),
    'acrescentados', COALESCE((SELECT jsonb_agg(jsonb_build_object('id', a.id, 'estado', a.estado,
                         'servico_nome', (SELECT s.nome FROM casa_servicos s WHERE s.id = a.servico_id),
                         'total_cents', a.total_cents) ORDER BY a.created_at)
                       FROM casa_pedidos a WHERE a.pedido_origem_id = p.id
                        AND (p_vista <> 'profissional' OR a.profissional_id = p.profissional_id)), '[]'::jsonb),$a$);
  IF n = d THEN RAISE EXCEPTION '_casa_pedido_json mudou'; END IF;
  EXECUTE n;
END $m$;

-- O que dá para acrescentar: preço certo e ofícios que ESTE profissional tem aprovados e ligados.
CREATE OR REPLACE FUNCTION public.casa_servicos_para_acrescentar(p_pedido_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE p casa_pedidos;
BEGIN
  SELECT * INTO p FROM casa_pedidos WHERE id = p_pedido_id;
  IF p.id IS NULL OR p.client_user_id IS DISTINCT FROM auth.uid() THEN
    RAISE EXCEPTION 'sem_permissao' USING ERRCODE = '42501';
  END IF;
  RETURN COALESCE((
    SELECT jsonb_agg(jsonb_build_object('id', s.id, 'oficio', s.oficio, 'nome', s.nome, 'descricao', s.descricao,
             'modo', s.modo, 'preco_cents', s.preco_cents, 'unidade', s.unidade, 'min_quantidade', s.min_quantidade,
             'max_quantidade', s.max_quantidade, 'duracao_min', s.duracao_min, 'perguntas', s.perguntas)
             ORDER BY (s.oficio = 'fixacao') DESC, o.ordem, s.ordem)
      FROM casa_servicos s
      JOIN casa_oficios o ON o.codigo = s.oficio AND o.ativo
      JOIN casa_profissional_oficios po ON po.oficio = s.oficio AND po.profissional_id = p.profissional_id
                                       AND po.estado = 'approved' AND po.ligado
     WHERE s.ativo AND s.modo <> 'orcamento' AND s.preco_cents > 0
       AND (o.documento_exigido IS NULL OR EXISTS (SELECT 1 FROM casa_documentos d
             WHERE d.profissional_id = p.profissional_id AND d.tipo = o.documento_exigido AND d.estado = 'approved'
               AND (d.validade IS NULL OR d.validade >= (now() AT TIME ZONE 'Europe/Lisbon')::date)))), '[]'::jsonb);
END $f$;

-- Cria um pedido ligado ao primeiro: preço da tabela, mesma morada, sem segunda deslocação, logo a seguir
-- ao trabalho que já está marcado. Vai primeiro ao mesmo profissional; se recusar, passa a outro.
CREATE OR REPLACE FUNCTION public.casa_acrescentar_servico(
  p_pedido_id uuid, p_servico_id uuid, p_quantidade numeric, p_descricao text, p_respostas jsonb,
  p_payment_method text, p_idempotency_key text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE
  v_uid uuid := auth.uid(); p casa_pedidos; s casa_servicos; v_id uuid; v_qtd numeric; v_preco int;
  v_metodo text := COALESCE(p_payment_method, 'cash'); v_estado text; v_dur int; v_quando timestamptz;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated' USING ERRCODE = '42501'; END IF;
  IF p_idempotency_key IS NOT NULL THEN
    SELECT id INTO v_id FROM casa_pedidos WHERE client_user_id = v_uid AND idempotency_key = p_idempotency_key;
    IF v_id IS NOT NULL THEN RETURN public._casa_pedido_json(v_id, 'cliente'); END IF;
  END IF;
  SELECT * INTO p FROM casa_pedidos WHERE id = p_pedido_id FOR UPDATE;
  IF p.id IS NULL OR p.client_user_id IS DISTINCT FROM v_uid THEN RAISE EXCEPTION 'sem_permissao' USING ERRCODE = '42501'; END IF;
  IF p.pedido_origem_id IS NOT NULL OR p.profissional_id IS NULL
     OR p.estado NOT IN ('aceite','a_caminho','chegou','em_curso','concluido') THEN RAISE EXCEPTION 'estado_invalido'; END IF;
  IF NOT public._casa_visivel() THEN RAISE EXCEPTION 'casa_desligada'; END IF;
  IF NOT p.is_test_order AND NOT public._casa_valores_validos() THEN RAISE EXCEPTION 'valores_por_autorizar'; END IF;

  SELECT sv.* INTO s FROM casa_servicos sv JOIN casa_oficios o ON o.codigo = sv.oficio AND o.ativo
   WHERE sv.id = p_servico_id AND sv.ativo AND sv.modo <> 'orcamento' AND sv.preco_cents > 0;
  IF s.id IS NULL THEN RAISE EXCEPTION 'servico_indisponivel'; END IF;
  v_qtd := COALESCE(p_quantidade, s.min_quantidade);
  IF v_qtd < s.min_quantidade OR v_qtd > s.max_quantidade THEN RAISE EXCEPTION 'quantidade_invalida'; END IF;
  v_preco := round(s.preco_cents * v_qtd)::int;

  IF v_metodo NOT IN ('cash','card','mbway') THEN RAISE EXCEPTION 'metodo_invalido'; END IF;
  IF v_metodo = 'cash' THEN
    IF v_preco > public._casa_int('max_cash_amount_cents', 4000) THEN RAISE EXCEPTION 'dinheiro_acima_do_limite'; END IF;
    v_estado := 'procura';
  ELSE
    IF NOT public._casa_bool('casa_pagamento_app_ativo', false) THEN RAISE EXCEPTION 'pagamento_cartao_indisponivel'; END IF;
    v_estado := 'aguarda_pagamento';
  END IF;
  v_dur := GREATEST(CASE WHEN s.unidade = 'hora' THEN (v_qtd * 60)::int
                         WHEN s.unidade = 'movel' THEN (s.duracao_min * v_qtd)::int ELSE s.duracao_min END, 30);
  SELECT GREATEST(now(), max(x.scheduled_at + make_interval(mins => x.duracao_min))) INTO v_quando
    FROM casa_pedidos x WHERE (x.id = p.id OR x.pedido_origem_id = p.id)
     AND x.estado IN ('aguarda_pagamento','procura','aceite','a_caminho','chegou','em_curso');
  v_quando := COALESCE(v_quando, now());

  INSERT INTO casa_pedidos (client_user_id, servico_id, oficio, modo, quantidade, descricao, respostas,
     address_street, address_city, address_postal, lat, lng, scheduled_at, duracao_min, estado,
     payment_method, payment_status, preco_cents, total_cents, deslocacao_cents, deslocacao_km,
     is_test_order, idempotency_key, pedido_origem_id)
  VALUES (v_uid, s.id, s.oficio, s.modo, v_qtd, left(COALESCE(p_descricao, ''), 2000), COALESCE(p_respostas, '{}'::jsonb),
     p.address_street, p.address_city, p.address_postal, p.lat, p.lng, v_quando, v_dur, v_estado,
     v_metodo, 'unpaid', v_preco, v_preco, 0, p.deslocacao_km, p.is_test_order, p_idempotency_key, p.id)
  RETURNING id INTO v_id;
  PERFORM public._casa_evento(v_id, NULL, v_estado, 'client', jsonb_build_object('acrescentado_a', p.id));
  IF v_estado = 'procura' THEN PERFORM public._casa_proxima_oferta(v_id); END IF;
  RETURN public._casa_pedido_json(v_id, 'cliente');
END $f$;

-- LAVAGEM: nome e telefone do lavador para o cliente (a RLS de `washers` só deixa ler a própria linha,
-- por isso o botão "Ligar" do cliente nunca teve número).
CREATE OR REPLACE FUNCTION public.carwash_contacto_lavador(p_booking_id uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
  SELECT jsonb_build_object('name', w.name, 'photo_url', w.photo_url,
           'phone', CASE WHEN b.status IN ('accepted','on_the_way','picked_up','in_progress','delivering','delivered')
                         THEN NULLIF(w.phone, '') END)
    FROM carwash_bookings b JOIN washers w ON w.id = b.washer_id
   WHERE b.id = p_booking_id AND b.client_user_id = auth.uid()
$f$;

CREATE OR REPLACE FUNCTION public._carwash_chat_push()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE b carwash_bookings; v_to uuid;
BEGIN
  SELECT * INTO b FROM carwash_bookings WHERE id = NEW.booking_id;
  IF b.id IS NULL THEN RETURN NEW; END IF;
  IF NEW.sender_role = 'client' THEN SELECT user_id INTO v_to FROM washers WHERE id = b.washer_id;
  ELSE v_to := b.client_user_id; END IF;
  PERFORM public._carwash_notify_user(v_to, 'carwash_chat', 'Nova mensagem', left(NEW.message, 96), b.id::text);
  RETURN NEW;
EXCEPTION WHEN OTHERS THEN
  INSERT INTO notification_failures (user_id, kind, source, erro) VALUES (v_to, 'carwash_chat', '_carwash_chat_push', SQLERRM);
  RETURN NEW;
END $f$;
DROP TRIGGER IF EXISTS trg_carwash_chat_push ON public.carwash_messages;
CREATE TRIGGER trg_carwash_chat_push AFTER INSERT ON public.carwash_messages
  FOR EACH ROW EXECUTE FUNCTION public._carwash_chat_push();

DO $g$ DECLARE f text; BEGIN
  FOREACH f IN ARRAY ARRAY['casa_servicos_para_acrescentar(uuid)',
    'casa_acrescentar_servico(uuid,uuid,numeric,text,jsonb,text,text)','carwash_contacto_lavador(uuid)'] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%s FROM PUBLIC, anon', f);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%s TO authenticated, service_role', f);
  END LOOP;
  FOREACH f IN ARRAY ARRAY['_casa_prof_da_origem(uuid)','_carwash_chat_push()'] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%s FROM PUBLIC, anon, authenticated', f);
  END LOOP;
END $g$;

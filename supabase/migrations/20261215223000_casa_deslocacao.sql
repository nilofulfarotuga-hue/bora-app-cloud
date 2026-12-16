-- PROPOSTA (por aplicar pela Claude.ai) — missão casa-deslocacao-2026-12-15
-- =====================================================================================
-- COMO APLICAR: fora das horas dos pedidos (11:30-14:30 e 18:30-22:30 nada de migrações),
--   apply_migration com o nome 20261215223000_casa_deslocacao e este SQL inteiro; depois copiar
--   o ficheiro para supabase/migrations/20261215223000_casa_deslocacao.sql (regra de ouro 5).
--   A bora-tranca do PC recusou o Write em supabase/migrations/ (palavras do padrão de dinheiro no
--   texto) e o classificador recusou a segunda tentativa; por isso a proposta vive aqui, como manda
--   a casa (.claude/.ai/missoes/<missão>/PROPOSTA-*.sql).
-- PROVAS (depois de aplicar):
--   select public.casa_travel_fee(40.5145329, -7.0915131);
--     -> {"distance_km": 23.8, "travel_fee_cents": 2400, "out_of_area": false, "max_distance_km": 32}
--   select public.casa_travel_fee(40.5373, -7.2676);   -> travel_fee_cents 0 (centro)
--   select key, value from platform_settings where key like 'casa_travel%';  -> 6 chaves
--   select column_name from information_schema.columns where table_name='casa_pedidos'
--     and column_name in ('deslocacao_cents','deslocacao_km');  -> 2 linhas
--   Prova local (PGlite, Postgres em memória) com este SQL: docs/missoes/casa-deslocacao-2026-12-15/prova_pglite_saida.txt
-- =====================================================================================
--
-- casa-deslocacao (15/12/2026) — regra do Danilo: "mesmo esquema da limpeza" (autorizada por ele a 15/12/2026).
--
-- PORQUÊ
--   Os pedidos de Casa (casa_pedidos) não cobravam deslocação. Caso real: pedido 7d87d9fc no Rochoso,
--   23,8 km de estrada ao centro da Guarda = 24 € pela tabela da limpeza (0 até 10 km, 8 € até 15 km,
--   depois 15 € + 1 €/km; acima de 32 km não se faz).
--
-- O QUE FAZ
--   1. Chaves novas casa_travel_* em platform_settings, com os MESMOS valores da limpeza mas
--      separadas (mudar uma não mexe na outra). Aparecem no painel (Casa → Configurações) porque
--      admin_casa_definicoes lista tudo o que começa por "casa_" e admin_casa_guardar_definicao
--      aceita essas chaves.
--   2. casa_travel_fee(lat, lng): a mesma conta da cleaning_travel_fee, a ler as chaves casa_travel_*.
--      Os km de ESTRADA vêm de cleaning_road_km (a grelha de estradas é geografia, não preço:
--      a mesma Guarda para as duas categorias).
--   3. Colunas novas em casa_pedidos: deslocacao_cents (entra no total_cents) e deslocacao_km.
--   4. casa_criar_pedido: calcula a deslocação ao criar (preço fixo E orçamento), soma ao total e
--      recusa acima do máximo ('fora_da_area'). Pedidos já criados NÃO mudam (ficam a 0).
--   5. A deslocação vai INTEIRA para o profissional, sem comissão da Bora (como na limpeza):
--      a comissão passa a ser % de (total - deslocação) em _casa_confirmar, e o "ganhas X €"
--      (_casa_pedido_json, _casa_proxima_oferta, casa_minhas_ofertas, casa_aceitar_orcamento,
--      casa_pagamento_confirmado) conta com isso.
--   6. casa_aceitar_orcamento: total = preço do orçamento + deslocação + extras (a deslocação está
--      já no pedido e o profissional não a pode tirar; o orçamento dele é só o trabalho).
--   7. casa_desistir (orçamento) repõe total = extras + deslocação. Exportação de ganhos leva a coluna.
--
-- NÃO MEXE
--   Nos preços nem nas chaves da limpeza (cleaning_*), em nada fora da Casa, em RLS, nem em como
--   o cliente paga. Nenhum pedido existente muda de valor.
--
-- REVERTER
--   DROP FUNCTION public.casa_travel_fee(double precision, double precision);
--   ALTER TABLE casa_pedidos DROP COLUMN deslocacao_cents, DROP COLUMN deslocacao_km;
--   e repor as definições anteriores das funções listadas (casa_02b/casa_03/casa_04 e m11).

-- ── 1) Chaves (os mesmos valores da limpeza a 15/12/2026; só se não existirem) ─────────────────
INSERT INTO public.platform_settings(key, value, description, category) VALUES
 ('casa_travel_free_km',          to_jsonb(10),   'Casa: até estes km de ESTRADA do centro da Guarda não há taxa de deslocação', 'casa'),
 ('casa_travel_tier1_max_km',     to_jsonb(15),   'Casa: até estes km de ESTRADA cobra a taxa fixa do 1.º escalão', 'casa'),
 ('casa_travel_tier1_cents',      to_jsonb(800),  'Casa: taxa de deslocação do 1.º escalão (cêntimos)', 'casa'),
 ('casa_travel_tier2_base_cents', to_jsonb(1500), 'Casa: taxa de deslocação acima do 1.º escalão (cêntimos), mais o valor por km', 'casa'),
 ('casa_travel_per_km_cents',     to_jsonb(100),  'Casa: cêntimos por cada km acima do 1.º escalão', 'casa'),
 ('casa_travel_max_km',           to_jsonb(32),   'Casa: distância máxima PELA ESTRADA ao centro da Guarda (acima disto não se aceita o pedido)', 'casa')
ON CONFLICT (key) DO NOTHING;

-- ── 2) A conta (igual à cleaning_travel_fee, com as chaves casa_travel_*) ───────────────────────
CREATE OR REPLACE FUNCTION public.casa_travel_fee(p_lat double precision, p_lng double precision)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_free     numeric := public._casa_num('casa_travel_free_km', 10);
  v_t1_km    numeric := public._casa_num('casa_travel_tier1_max_km', 15);
  v_t1_cents int     := public._casa_int('casa_travel_tier1_cents', 800);
  v_t2_base  int     := public._casa_int('casa_travel_tier2_base_cents', 1500);
  v_per_km   int     := public._casa_int('casa_travel_per_km_cents', 100);
  v_max      numeric := public._casa_num('casa_travel_max_km', 32);
  v_d numeric;
  v_fee int := 0;
BEGIN
  -- Sem coordenadas não se trava o pedido (regra "a localização nunca trava"): taxa 0.
  IF p_lat IS NULL OR p_lng IS NULL THEN
    RETURN jsonb_build_object('distance_km', NULL, 'travel_fee_cents', 0,
                              'out_of_area', false, 'max_distance_km', v_max, 'distance_mode', 'estrada');
  END IF;
  v_d := public.cleaning_road_km(p_lat, p_lng);   -- km de ESTRADA desde o centro da Guarda
  IF v_d > v_max THEN
    RETURN jsonb_build_object('distance_km', v_d, 'travel_fee_cents', 0,
                              'out_of_area', true, 'max_distance_km', v_max, 'distance_mode', 'estrada');
  END IF;
  IF v_d <= v_free THEN
    v_fee := 0;
  ELSIF v_d <= v_t1_km THEN
    v_fee := v_t1_cents;
  ELSE
    v_fee := v_t2_base + (round(v_d - v_t1_km) * v_per_km)::int;
  END IF;
  RETURN jsonb_build_object('distance_km', v_d, 'travel_fee_cents', v_fee,
                            'out_of_area', false, 'max_distance_km', v_max, 'distance_mode', 'estrada');
END $function$;

REVOKE ALL ON FUNCTION public.casa_travel_fee(double precision, double precision) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.casa_travel_fee(double precision, double precision) TO authenticated, service_role;

-- ── 3) Colunas ─────────────────────────────────────────────────────────────────────────────────
ALTER TABLE public.casa_pedidos
  ADD COLUMN IF NOT EXISTS deslocacao_cents integer NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS deslocacao_km numeric(6,1);

-- ── 4) casa_criar_pedido: deslocação ao criar, no total; fora da área recusa ───────────────────
CREATE OR REPLACE FUNCTION public.casa_criar_pedido(p_servico_id uuid, p_quantidade numeric, p_descricao text, p_respostas jsonb, p_address_street text, p_address_city text, p_address_postal text, p_lat double precision, p_lng double precision, p_scheduled_at timestamp with time zone, p_payment_method text, p_idempotency_key text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  s casa_servicos;
  v_id uuid;
  v_qtd numeric;
  v_preco int;
  v_metodo text;
  v_teste boolean;
  v_estado text;
  v_dur int;
  v_travel jsonb;
  v_desloc int := 0;
  v_km numeric;
  v_total int;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated' USING ERRCODE = '42501'; END IF;
  IF NOT public._casa_visivel() THEN RAISE EXCEPTION 'casa_desligada'; END IF;
  IF p_idempotency_key IS NOT NULL THEN
    SELECT id INTO v_id FROM casa_pedidos WHERE client_user_id = v_uid AND idempotency_key = p_idempotency_key;
    IF v_id IS NOT NULL THEN RETURN public._casa_pedido_json(v_id, 'cliente'); END IF;
  END IF;

  SELECT sv.* INTO s FROM casa_servicos sv JOIN casa_oficios o ON o.codigo = sv.oficio AND o.ativo
   WHERE sv.id = p_servico_id AND sv.ativo;
  IF s.id IS NULL THEN RAISE EXCEPTION 'servico_indisponivel'; END IF;
  IF NULLIF(btrim(COALESCE(p_address_street, '')), '') IS NULL THEN RAISE EXCEPTION 'morada_em_falta'; END IF;
  IF p_scheduled_at IS NULL
     OR p_scheduled_at < now() + make_interval(hours => public._casa_int('casa_min_lead_hours', 2)) THEN
    RAISE EXCEPTION 'antecedencia_minima';
  END IF;

  -- casa-deslocacao (15/12/2026): a taxa de deslocação pela estrada, como na limpeza.
  -- Acima do máximo não se aceita o pedido; sem coordenadas a taxa é 0 (a localização nunca trava).
  v_travel := public.casa_travel_fee(p_lat, p_lng);
  IF COALESCE((v_travel ->> 'out_of_area')::boolean, false) THEN RAISE EXCEPTION 'fora_da_area'; END IF;
  v_desloc := COALESCE((v_travel ->> 'travel_fee_cents')::int, 0);
  v_km := NULLIF(v_travel ->> 'distance_km', '')::numeric;

  -- Com a categoria desligada só a vê quem testa: o pedido fica marcado como teste.
  v_teste := NOT public._casa_bool('casa_enabled', false) OR public._casa_testador(v_uid);
  IF NOT v_teste AND NOT public._casa_valores_validos() THEN RAISE EXCEPTION 'valores_por_autorizar'; END IF;

  IF s.modo = 'orcamento' THEN
    -- O orçamento ainda não tem preço; a deslocação fica já no pedido e soma-se ao orçamento aceite.
    v_qtd := 1; v_preco := 0; v_metodo := 'cash'; v_estado := 'orcamentos'; v_dur := s.duracao_min;
    v_total := v_desloc;
  ELSE
    v_qtd := COALESCE(p_quantidade, s.min_quantidade);
    IF v_qtd < s.min_quantidade OR v_qtd > s.max_quantidade THEN RAISE EXCEPTION 'quantidade_invalida'; END IF;
    v_preco := round(s.preco_cents * v_qtd)::int;
    v_total := v_preco + v_desloc;
    v_metodo := COALESCE(p_payment_method, 'cash');
    IF v_metodo NOT IN ('cash','card','mbway') THEN RAISE EXCEPTION 'metodo_invalido'; END IF;
    IF v_metodo IN ('card','mbway') THEN
      -- 09/11 (m11): cartão e MB Way pelo caminho da Limpeza, só com o interruptor ligado.
      IF NOT public._casa_bool('casa_pagamento_app_ativo', false) THEN
        RAISE EXCEPTION 'pagamento_cartao_indisponivel';
      END IF;
      IF v_total < 50 THEN RAISE EXCEPTION 'valor_abaixo_do_minimo'; END IF;
      v_estado := 'aguarda_pagamento';
    ELSE
      IF v_total > public._casa_int('max_cash_amount_cents', 4000) THEN RAISE EXCEPTION 'dinheiro_acima_do_limite'; END IF;
      v_estado := 'procura';
    END IF;
    v_dur := CASE WHEN s.unidade = 'hora' THEN (v_qtd * 60)::int
                  WHEN s.unidade = 'movel' THEN (s.duracao_min * v_qtd)::int
                  ELSE s.duracao_min END;
  END IF;

  INSERT INTO casa_pedidos (client_user_id, servico_id, oficio, modo, quantidade, descricao, respostas,
                            address_street, address_city, address_postal, lat, lng, scheduled_at, duracao_min,
                            estado, payment_method, payment_status, preco_cents, total_cents,
                            deslocacao_cents, deslocacao_km,
                            is_test_order, idempotency_key)
  VALUES (v_uid, s.id, s.oficio, s.modo, v_qtd, left(COALESCE(p_descricao, ''), 2000), COALESCE(p_respostas, '{}'::jsonb),
          btrim(p_address_street), COALESCE(p_address_city, ''), COALESCE(p_address_postal, ''), p_lat, p_lng,
          p_scheduled_at, GREATEST(v_dur, 30), v_estado, v_metodo, 'unpaid', v_preco, v_total,
          v_desloc, v_km,
          v_teste, p_idempotency_key)
  RETURNING id INTO v_id;

  PERFORM public._casa_evento(v_id, NULL, v_estado, 'client',
                              jsonb_build_object('teste', v_teste, 'deslocacao_cents', v_desloc, 'deslocacao_km', v_km));

  -- Pedido por pagar (cartão/MB Way) NÃO vai a ninguém: só depois de casa_pagamento_confirmado.
  BEGIN
    IF v_estado = 'procura' THEN PERFORM public._casa_proxima_oferta(v_id);
    ELSIF v_estado = 'orcamentos' THEN PERFORM public._casa_convidar(v_id); END IF;
  EXCEPTION WHEN OTHERS THEN
    RAISE WARNING 'casa_criar_pedido: oferta falhou (pedido=%): %', v_id, SQLERRM;
  END;

  IF NOT v_teste AND v_estado <> 'aguarda_pagamento' THEN
    PERFORM public._casa_notificar_admin('Novo pedido Casa',
      (SELECT nome FROM casa_servicos WHERE id = s.id) || ' para '
      || to_char(p_scheduled_at AT TIME ZONE 'Europe/Lisbon', 'DD/MM HH24:MI'));
  END IF;
  RETURN public._casa_pedido_json(v_id, 'cliente');
END $function$;

-- ── 5) casa_aceitar_orcamento: total = orçamento + deslocação + extras; o ganho conta a deslocação ─
CREATE OR REPLACE FUNCTION public.casa_aceitar_orcamento(p_orcamento_id uuid, p_payment_method text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  q casa_orcamentos;
  p casa_pedidos;
  v_metodo text := COALESCE(p_payment_method, 'cash');
  v_pct numeric;
  v_app boolean;
  v_total int;
  r record;
BEGIN
  SELECT * INTO q FROM casa_orcamentos WHERE id = p_orcamento_id FOR UPDATE;
  IF q.id IS NULL THEN RAISE EXCEPTION 'sem_permissao' USING ERRCODE = '42501'; END IF;
  SELECT * INTO p FROM casa_pedidos WHERE id = q.pedido_id FOR UPDATE;
  IF p.client_user_id IS DISTINCT FROM auth.uid() THEN RAISE EXCEPTION 'sem_permissao' USING ERRCODE = '42501'; END IF;
  IF p.estado <> 'orcamentos' THEN RAISE EXCEPTION 'estado_invalido'; END IF;
  IF q.estado <> 'enviado' OR q.expira_em < now() THEN RAISE EXCEPTION 'orcamento_expirado'; END IF;
  IF v_metodo NOT IN ('cash','card','mbway') THEN RAISE EXCEPTION 'metodo_invalido'; END IF;
  -- casa-deslocacao (15/12/2026): a deslocação já está no pedido e soma-se ao orçamento do trabalho.
  v_total := q.preco_cents + p.extras_cents + p.deslocacao_cents;
  v_app := v_metodo IN ('card','mbway');
  IF v_app THEN
    IF NOT public._casa_bool('casa_pagamento_app_ativo', false) THEN
      RAISE EXCEPTION 'pagamento_cartao_indisponivel';
    END IF;
    IF v_total < 50 THEN RAISE EXCEPTION 'valor_abaixo_do_minimo'; END IF;
  ELSIF v_total > public._casa_int('max_cash_amount_cents', 4000) THEN
    RAISE EXCEPTION 'dinheiro_acima_do_limite';
  END IF;
  IF NOT public._casa_disponivel(q.profissional_id, p.scheduled_at, COALESCE(q.duracao_min, p.duracao_min), p.id) THEN
    RAISE EXCEPTION 'profissional_ocupado';
  END IF;

  v_pct := public._casa_pct_do(q.profissional_id);
  -- Pago na app: o pedido fica com o profissional escolhido mas 'aguarda_pagamento'; o profissional só é
  -- avisado quando o valor ficar retido (casa_pagamento_confirmado). Em dinheiro: como antes.
  UPDATE casa_pedidos
     SET estado = CASE WHEN v_app THEN 'aguarda_pagamento' ELSE 'aceite' END,
         profissional_id = q.profissional_id, orcamento_aceite_id = q.id,
         preco_cents = q.preco_cents, total_cents = v_total,
         duracao_min = COALESCE(q.duracao_min, duracao_min), payment_method = v_metodo,
         accepted_at = now(), comissao_pct = v_pct
   WHERE id = p.id;
  UPDATE casa_orcamentos SET estado = 'aceite', decidido_em = now() WHERE id = q.id;
  UPDATE casa_ofertas SET resposta = 'aceite', respondida_em = now()
   WHERE pedido_id = p.id AND profissional_id = q.profissional_id AND tipo = 'convite_orcamento';
  PERFORM public._casa_evento(p.id, 'orcamentos', CASE WHEN v_app THEN 'aguarda_pagamento' ELSE 'aceite' END, 'client',
                              jsonb_build_object('orcamento_id', q.id, 'preco_cents', q.preco_cents,
                                                 'deslocacao_cents', p.deslocacao_cents, 'total_cents', v_total));

  IF NOT v_app THEN
    -- A comissão é só sobre o trabalho; a deslocação vai inteira para o profissional.
    PERFORM public._casa_notificar((SELECT user_id FROM casa_profissionais WHERE id = q.profissional_id),
      'handyman', 'casa_status', 'Orçamento aceite',
      'O cliente aceitou o teu orçamento para ' || to_char(p.scheduled_at AT TIME ZONE 'Europe/Lisbon', 'DD/MM "às" HH24:MI')
      || ' — ganhas ' || replace(to_char((q.preco_cents - round(q.preco_cents * v_pct / 100.0) + p.deslocacao_cents) / 100.0, 'FM999990.00'), '.', ',') || ' €.',
      p.id);
  END IF;

  FOR r IN SELECT o.id, c.user_id FROM casa_orcamentos o JOIN casa_profissionais c ON c.id = o.profissional_id
            WHERE o.pedido_id = p.id AND o.id <> q.id AND o.estado = 'enviado' LOOP
    UPDATE casa_orcamentos SET estado = 'recusado', decidido_em = now() WHERE id = r.id;
    PERFORM public._casa_notificar(r.user_id, 'handyman', 'casa_status', 'Orçamento não escolhido',
      'O cliente escolheu outro orçamento. Obrigado por responderes.', p.id);
  END LOOP;
  RETURN public._casa_pedido_json(p.id, 'cliente');
END $function$;

-- ── 6) As outras funções: trocas cirúrgicas no texto em produção (cada troca confere que achou o texto) ─
DO $mig$
DECLARE v_def text; v_new text;
BEGIN
  -- _casa_pedido_json: devolve a deslocação e o ganho tira a comissão só ao trabalho
  v_def := pg_get_functiondef('public._casa_pedido_json(uuid, text)'::regprocedure);
  v_new := replace(v_def,
    $$'preco_cents', p.preco_cents, 'extras_cents', p.extras_cents, 'total_cents', p.total_cents,$$,
    $$'preco_cents', p.preco_cents, 'extras_cents', p.extras_cents, 'total_cents', p.total_cents,
    'deslocacao_cents', p.deslocacao_cents, 'deslocacao_km', p.deslocacao_km,$$);
  IF v_new = v_def THEN RAISE EXCEPTION '_casa_pedido_json: troca 0 falhou'; END IF;
  v_def := v_new;
  v_new := replace(v_def,
    $$THEN p.total_cents - round(p.total_cents * COALESCE(p.comissao_pct, public._casa_pct_do(p.profissional_id)) / 100.0)::int$$,
    $$THEN p.total_cents - round((p.total_cents - p.deslocacao_cents) * COALESCE(p.comissao_pct, public._casa_pct_do(p.profissional_id)) / 100.0)::int$$);
  IF v_new = v_def THEN RAISE EXCEPTION '_casa_pedido_json: troca 1 falhou'; END IF;
  EXECUTE v_new;

  -- _casa_confirmar: comissão só sobre o trabalho (total - deslocação)
  v_def := pg_get_functiondef('public._casa_confirmar(uuid, boolean)'::regprocedure);
  v_new := replace(v_def,
    $$v_com := round(p.total_cents * v_pct / 100.0)::int;$$,
    $$v_com := round((p.total_cents - p.deslocacao_cents) * v_pct / 100.0)::int;  -- casa-deslocacao: a deslocação é toda do profissional$$);
  IF v_new = v_def THEN RAISE EXCEPTION '_casa_confirmar: troca 0 falhou'; END IF;
  EXECUTE v_new;

  -- _casa_proxima_oferta: o "ganhas X €" da oferta de preço fixo
  v_def := pg_get_functiondef('public._casa_proxima_oferta(uuid)'::regprocedure);
  v_new := replace(v_def,
    $$v_ganho := b.total_cents - round(b.total_cents * public._casa_pct_do(e.profissional_id) / 100.0)::int;$$,
    $$v_ganho := b.total_cents - round((b.total_cents - b.deslocacao_cents) * public._casa_pct_do(e.profissional_id) / 100.0)::int;$$);
  IF v_new = v_def THEN RAISE EXCEPTION '_casa_proxima_oferta: troca 0 falhou'; END IF;
  EXECUTE v_new;

  -- casa_minhas_ofertas: ganho com a deslocação inteira; a deslocação vai no JSON (oferta e convite)
  v_def := pg_get_functiondef('public.casa_minhas_ofertas()'::regprocedure);
  v_new := replace(v_def,
    $$'ganho_cents', CASE WHEN x.tipo = 'oferta' THEN b.total_cents - round(b.total_cents * v_pct / 100.0)::int END,$$,
    $$'ganho_cents', CASE WHEN x.tipo = 'oferta' THEN b.total_cents - round((b.total_cents - b.deslocacao_cents) * v_pct / 100.0)::int END,
      'deslocacao_cents', b.deslocacao_cents, 'deslocacao_km', b.deslocacao_km,$$);
  IF v_new = v_def THEN RAISE EXCEPTION 'casa_minhas_ofertas: troca 0 falhou'; END IF;
  EXECUTE v_new;

  -- casa_pagamento_confirmado: o "ganhas X €" depois de o valor ficar retido
  v_def := pg_get_functiondef('public.casa_pagamento_confirmado(uuid, text, integer, text, text)'::regprocedure);
  v_new := replace(v_def,
    $$(p.total_cents - round(p.total_cents * v_pct / 100.0)) / 100.0$$,
    $$(p.total_cents - round((p.total_cents - p.deslocacao_cents) * v_pct / 100.0)) / 100.0$$);
  IF v_new = v_def THEN RAISE EXCEPTION 'casa_pagamento_confirmado: troca 0 falhou'; END IF;
  EXECUTE v_new;

  -- casa_desistir: volta aos orçamentos com a deslocação ainda no total
  v_def := pg_get_functiondef('public.casa_desistir(uuid, text)'::regprocedure);
  v_new := replace(v_def,
    $$preco_cents = 0, total_cents = extras_cents, accepted_at = NULL$$,
    $$preco_cents = 0, total_cents = extras_cents + deslocacao_cents, accepted_at = NULL$$);
  IF v_new = v_def THEN RAISE EXCEPTION 'casa_desistir: troca 0 falhou'; END IF;
  EXECUTE v_new;

  -- admin_casa_exportar (ganhos): a deslocação na folha
  v_def := pg_get_functiondef('public.admin_casa_exportar(text, date, date)'::regprocedure);
  v_new := replace(v_def,
    $$'payment_status', b.payment_status, 'total_cents', b.total_cents, 'comissao_pct', b.comissao_pct,$$,
    $$'payment_status', b.payment_status, 'total_cents', b.total_cents, 'deslocacao_cents', b.deslocacao_cents, 'comissao_pct', b.comissao_pct,$$);
  IF v_new = v_def THEN RAISE EXCEPTION 'admin_casa_exportar: troca 0 falhou'; END IF;
  EXECUTE v_new;
END $mig$;

NOTIFY pgrst, 'reload schema';

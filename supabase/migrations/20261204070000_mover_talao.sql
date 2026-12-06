-- Mover talão de um pedido para outro (missão mover-talao-2026-12-04).
-- Danilo: "Autorizo" 04/12/2026 06:34 — botão como a Glovo faz.
--
-- PORQUÊ: no Fuku Sushi (03/12) o estafeta gravou o talão do sashimi no pedido do
-- nigiri (mesma cliente). A viagem já avisava (viagem_talao_alertas), mas não deixava
-- corrigir.
--
-- O QUE FAZ: passa a linha do talão (order_receipts_v2: foto, valor escrito, leitura do
-- robô) do pedido de ORIGEM para o pedido de DESTINO e volta a fazer as contas dos dois
-- SÓ com as funções que já existem:
--   * destino  -> public.finalizar_talao_nao_parceiro (a de sempre): se a compra ainda
--                 não estava fechada faz o fecho todo (itens do rascunho, sacos, artigo em
--                 falta -> carteira no cartão/MB Way ou desconto no dinheiro, peso, valor
--                 final, reembolso ao estafeta); se já estava fechada só grava o talão e o
--                 valor pago na loja (caminho "segunda tentativa" da mesma função).
--   * origem   -> fica SEM talão (final_purchase_value = NULL). Assim o reembolso ao
--                 estafeta (order_driver_reimbursement) deixa de contar o talão duas
--                 vezes e a entrega fica travada (trg_exige_talao_antes_de_entregar) até
--                 o estafeta tirar o talão certo — outra vez com finalizar_talao_nao_parceiro.
-- O que o CLIENTE paga nunca dependeu do valor do talão (regra de 09/09: o talão é o
-- reembolso do estafeta); vem da lista de itens, sacos e peso de cada pedido, que não
-- mudam. Nenhuma regra de dinheiro nova.
--
-- RECUSA: pedido entregue/cancelado; destino que já tem talão (já saiu com o seu);
-- estafetas diferentes; loja parceira / sem compra; reembolso do talão já pago ou
-- rejeitado; pedido já com lançamentos no livro (ledger_entries / driver_transactions);
-- depósito Volta já acertado pelo talão na origem (não há regra para o desfazer — fica
-- para o painel à mão, reportado ao Danilo).
--
-- Regista quem, quando, porquê e as contas antes/depois em public.talao_movimentos.
-- Idempotente: repetir o mesmo pedido devolve o movimento já feito.
-- Só CREATE / CREATE OR REPLACE (+ ligar a RLS da tabela nova). As funções novas nascem
-- fechadas a anon pelos privilégios por defeito do projeto (só authenticated), e cada
-- uma tem a sua guarda lá dentro.

-- 1. Histórico ----------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.talao_movimentos (
  id                bigserial PRIMARY KEY,
  receipt_id        uuid NOT NULL,
  de_order_id       text NOT NULL,
  para_order_id     text NOT NULL,
  quem              uuid,
  papel             text NOT NULL CHECK (papel IN ('estafeta', 'admin')),
  estafeta_uid      uuid,
  motivo            text NOT NULL,
  valor_talao_cents integer,
  antes             jsonb NOT NULL DEFAULT '{}'::jsonb,
  depois            jsonb NOT NULL DEFAULT '{}'::jsonb,
  fecho             jsonb,
  em                timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS talao_movimentos_de_idx ON public.talao_movimentos (de_order_id);
CREATE INDEX IF NOT EXISTS talao_movimentos_para_idx ON public.talao_movimentos (para_order_id);
CREATE INDEX IF NOT EXISTS talao_movimentos_em_idx ON public.talao_movimentos (em DESC);
-- Só pelas funções (SECURITY DEFINER). Sem políticas = ninguém lê nem escreve diretamente.
ALTER TABLE public.talao_movimentos ENABLE ROW LEVEL SECURITY;

-- 2. As contas de um pedido (o que muda com o talão), para mostrar antes/depois -------
CREATE OR REPLACE FUNCTION public._talao_contas(p_order_id text)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public AS $$
DECLARE
  o record; r record;
BEGIN
  SELECT id, status, payment_method, user_id, assigned_driver_id, is_purchase_finalized,
         final_purchase_value, final_total, total, extra_charge_amount, bag_count, bag_fee
    INTO o FROM public.orders WHERE id = p_order_id;
  IF NOT FOUND THEN RETURN NULL; END IF;
  -- Guarda: só o admin ou o estafeta do pedido.
  IF auth.uid() IS NULL OR NOT (public.is_admin()
       OR public._estafeta_uid_de(o.assigned_driver_id) = auth.uid()) THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;
  SELECT id, driver_typed_total_cents, reimbursement_status, reimbursement_amount_cents
    INTO r FROM public.order_receipts_v2 WHERE order_id = p_order_id;
  RETURN jsonb_build_object(
    'order_id', o.id,
    'status', o.status,
    'pagamento', o.payment_method,
    'compra_fechada', COALESCE(o.is_purchase_finalized, false),
    'valor_compra_cents', CASE WHEN o.final_purchase_value IS NULL THEN NULL
                               ELSE round(o.final_purchase_value * 100)::int END,
    'total_cents', round(COALESCE(o.final_total, o.total, 0) * 100)::int,
    'a_cobrar_dinheiro_cents', CASE WHEN o.payment_method = 'cash'
                                    THEN round(public.order_cash_in_hand(o.id) * 100)::int END,
    'reembolso_estafeta_cents', round(public.order_driver_reimbursement(o.id) * 100)::int,
    'carteira_cliente_cents', (SELECT COALESCE(sum(w.amount_cents), 0)::int FROM public.wallet_transactions w
                                WHERE w.related_order_id = o.id AND w.user_id = o.user_id),
    'cobrar_cartao_cents', round(COALESCE(o.extra_charge_amount, 0) * 100)::int,
    'sacos', o.bag_count,
    'talao', CASE WHEN r.id IS NULL THEN NULL ELSE jsonb_build_object(
               'id', r.id, 'valor_cents', r.driver_typed_total_cents,
               'estado', r.reimbursement_status, 'reembolso_cents', r.reimbursement_amount_cents) END);
END $$;

-- 3. Pode mover? (uma só verdade para a lista da app, o painel e o mover) ------------
-- Devolve {ok, erro, mensagem, papel ('estafeta'|'admin'), estafeta, receipt_id}.
CREATE OR REPLACE FUNCTION public._talao_pode_mover(p_origem text, p_destino text)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_uid uuid := auth.uid();
  o record; d record; r record;
  v_est_o uuid; v_est_d uuid; v_papel text;
  v_parc_o boolean; v_parc_d boolean;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'AUTH_REQUIRED', 'mensagem', 'Sessão expirada. Entra outra vez.');
  END IF;
  IF p_origem IS NULL OR p_destino IS NULL OR p_origem = p_destino THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'MESMO_PEDIDO', 'mensagem', 'Escolhe outro pedido.');
  END IF;
  SELECT id, status, service_type, is_partner_store, restaurant_id, assigned_driver_id,
         deposit_from_receipt_cents, deposit_ajuste_cents
    INTO o FROM public.orders WHERE id = p_origem;
  SELECT id, status, service_type, is_partner_store, restaurant_id, assigned_driver_id
    INTO d FROM public.orders WHERE id = p_destino;
  IF o.id IS NULL OR d.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'PEDIDO_NAO_EXISTE', 'mensagem', 'Pedido não encontrado.');
  END IF;

  v_est_o := public._estafeta_uid_de(o.assigned_driver_id);
  v_est_d := public._estafeta_uid_de(d.assigned_driver_id);
  IF v_est_o IS NOT NULL AND v_est_o = v_uid THEN v_papel := 'estafeta';
  ELSIF public.is_admin() THEN v_papel := 'admin';
  ELSE
    RETURN jsonb_build_object('ok', false, 'erro', 'NAO_E_TEU', 'mensagem', 'Este pedido não é teu.');
  END IF;
  IF v_est_o IS NULL OR v_est_d IS DISTINCT FROM v_est_o THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'ESTAFETAS_DIFERENTES', 'papel', v_papel,
      'mensagem', 'Os dois pedidos têm de estar com o mesmo estafeta.');
  END IF;

  SELECT COALESCE(r2.is_partner, o.is_partner_store, false) INTO v_parc_o
    FROM (SELECT 1) x LEFT JOIN public.restaurants r2 ON r2.id = o.restaurant_id;
  SELECT COALESCE(r2.is_partner, d.is_partner_store, false) INTO v_parc_d
    FROM (SELECT 1) x LEFT JOIN public.restaurants r2 ON r2.id = d.restaurant_id;
  IF v_parc_o OR v_parc_d OR o.service_type NOT IN ('restaurant', 'storeShopping')
     OR d.service_type NOT IN ('restaurant', 'storeShopping') THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'NAO_E_COMPRA', 'papel', v_papel,
      'mensagem', 'Só se movem talões de compras em lojas não parceiras.');
  END IF;

  IF o.status NOT IN ('driverAccepted', 'pickedUp', 'onTheWay')
     OR d.status NOT IN ('driverAccepted', 'pickedUp', 'onTheWay') THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'PEDIDO_FECHADO', 'papel', v_papel,
      'mensagem', 'Um dos pedidos já foi entregue ou cancelado. Já não se move o talão.');
  END IF;

  SELECT id, reimbursement_status INTO r FROM public.order_receipts_v2 WHERE order_id = p_origem;
  IF r.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'ORIGEM_SEM_TALAO', 'papel', v_papel,
      'mensagem', 'Este pedido ainda não tem talão gravado.');
  END IF;
  -- "Só antes de a caminho do destino": o destino ainda não saiu com o seu talão.
  IF EXISTS (SELECT 1 FROM public.order_receipts_v2 WHERE order_id = p_destino) THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'DESTINO_JA_TEM_TALAO', 'papel', v_papel,
      'mensagem', 'Esse pedido já tem o seu talão. Fala com o suporte.');
  END IF;

  IF r.reimbursement_status IN ('admin_paid', 'rejected') THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'DINHEIRO_FECHADO', 'papel', v_papel,
      'mensagem', 'O reembolso deste talão já foi pago ou rejeitado.');
  END IF;
  IF EXISTS (SELECT 1 FROM public.ledger_entries le WHERE le.order_id::text IN (p_origem, p_destino))
     OR EXISTS (SELECT 1 FROM public.driver_transactions dt WHERE dt.order_id::text IN (p_origem, p_destino)) THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'DINHEIRO_FECHADO', 'papel', v_papel,
      'mensagem', 'As contas de um dos pedidos já estão fechadas.');
  END IF;
  -- Depósito Volta acertado pelo talão na origem: não existe regra para o desfazer.
  IF COALESCE(o.deposit_from_receipt_cents, 0) > 0 AND COALESCE(o.deposit_ajuste_cents, 0) > 0 THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'DEPOSITO_VOLTA_NO_TALAO', 'papel', v_papel,
      'mensagem', 'O talão já acertou o depósito das garrafas. Fala com o suporte.');
  END IF;

  RETURN jsonb_build_object('ok', true, 'papel', v_papel, 'estafeta', v_est_o, 'receipt_id', r.id);
END $$;

-- 4. Para onde pode ir o talão (lista da app e do painel) ---------------------------
CREATE OR REPLACE FUNCTION public._talao_destinos(p_origem text)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, extensions AS $$
DECLARE
  v_uid uuid := auth.uid();
  o record; r record; v_est uuid; v_linhas jsonb; v_lista jsonb;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'erro', 'AUTH_REQUIRED'); END IF;
  SELECT id, assigned_driver_id, customer_name, items INTO o FROM public.orders WHERE id = p_origem;
  IF o.id IS NULL THEN RETURN jsonb_build_object('ok', false, 'erro', 'PEDIDO_NAO_EXISTE'); END IF;
  v_est := public._estafeta_uid_de(o.assigned_driver_id);
  IF NOT (v_est = v_uid OR public.is_admin()) THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'NAO_E_TEU');
  END IF;
  SELECT id, driver_typed_total_cents, photo_url, receipt_parsed INTO r
    FROM public.order_receipts_v2 WHERE order_id = p_origem;
  v_linhas := CASE WHEN jsonb_typeof(r.receipt_parsed->'lines') = 'array' THEN r.receipt_parsed->'lines' END;

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'order_id', x.id,
           'letra', (SELECT vp.letra FROM public.viagem_pedidos vp WHERE vp.order_id = x.id AND vp.driver_uid = v_est),
           'cor', (SELECT vp.cor FROM public.viagem_pedidos vp WHERE vp.order_id = x.id AND vp.driver_uid = v_est),
           'cliente', COALESCE(NULLIF(btrim(x.customer_name), ''), 'Cliente'),
           'loja', x.vendor_name,
           'itens_resumo', public._viagem_itens_resumo(x.items),
           'pontos', CASE WHEN v_linhas IS NULL THEN NULL ELSE public._viagem_talao_pontos(x.items, v_linhas) END,
           'pode', (public._talao_pode_mover(p_origem, x.id)->>'ok')::boolean,
           'erro', public._talao_pode_mover(p_origem, x.id)->>'erro',
           'mensagem', public._talao_pode_mover(p_origem, x.id)->>'mensagem')
         ORDER BY (SELECT vp.letra FROM public.viagem_pedidos vp WHERE vp.order_id = x.id AND vp.driver_uid = v_est) NULLS LAST, x.id),
         '[]'::jsonb)
    INTO v_lista
    FROM public.orders x
    JOIN public._fila_pedidos_ativos(v_est) f ON f.id = x.id
   WHERE x.id <> p_origem
     AND x.service_type IN ('restaurant', 'storeShopping')
     AND NOT COALESCE(x.is_partner_store, false);

  RETURN jsonb_build_object('ok', true,
    'origem', jsonb_build_object(
      'order_id', o.id,
      'letra', (SELECT vp.letra FROM public.viagem_pedidos vp WHERE vp.order_id = o.id AND vp.driver_uid = v_est),
      'cliente', COALESCE(NULLIF(btrim(o.customer_name), ''), 'Cliente'),
      'itens_resumo', public._viagem_itens_resumo(o.items),
      'talao_cents', r.driver_typed_total_cents,
      'tem_talao', r.id IS NOT NULL,
      'pontos', CASE WHEN v_linhas IS NULL THEN NULL ELSE public._viagem_talao_pontos(o.items, v_linhas) END),
    'alerta', (SELECT jsonb_build_object('parece_de', a.parece_de, 'pontos', a.pontos)
                 FROM public.viagem_talao_alertas a
                WHERE a.receipt_id = r.id AND a.resolvido_em IS NULL
                ORDER BY a.em DESC LIMIT 1),
    'destinos', v_lista);
END $$;

-- 5. Mover (o trabalho todo, numa só transação) --------------------------------------
CREATE OR REPLACE FUNCTION public._talao_mover(p_origem text, p_destino text, p_motivo text,
                                               p_items jsonb, p_bag_count integer, p_como text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_chk jsonb; v_papel text; v_est uuid;
  r public.order_receipts_v2;
  m public.talao_movimentos;
  v_dest_fechada boolean; v_items jsonb; v_bags integer;
  v_motivo text; v_antes jsonb; v_depois jsonb; v_fecho jsonb;
  v_sub_antes text; v_trocou_sub boolean := false;
  v_letra_o text; v_letra_d text; v_id bigint;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'erro', 'AUTH_REQUIRED'); END IF;
  IF p_como NOT IN ('estafeta', 'admin') THEN RETURN jsonb_build_object('ok', false, 'erro', 'PAPEL_INVALIDO'); END IF;
  IF p_como = 'admin' AND NOT public.is_admin() THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'forbidden');
  END IF;

  -- Os dois pedidos fechados à chave pela mesma ordem (dois toques seguidos esperam).
  PERFORM 1 FROM public.orders WHERE id IN (p_origem, p_destino) ORDER BY id FOR UPDATE;

  -- Idempotência: o mesmo movimento já foi feito.
  IF NOT EXISTS (SELECT 1 FROM public.order_receipts_v2 WHERE order_id = p_origem) THEN
    SELECT * INTO m FROM public.talao_movimentos
     WHERE de_order_id = p_origem AND para_order_id = p_destino ORDER BY id DESC LIMIT 1;
    IF m.id IS NOT NULL AND EXISTS (SELECT 1 FROM public.order_receipts_v2
                                     WHERE id = m.receipt_id AND order_id = p_destino)
       AND (public.is_admin() OR m.estafeta_uid = v_uid) THEN
      RETURN jsonb_build_object('ok', true, 'idempotente', true, 'movimento_id', m.id,
        'receipt_id', m.receipt_id, 'de', p_origem, 'para', p_destino,
        'valor_talao_cents', m.valor_talao_cents,
        'contas', jsonb_build_object('antes', m.antes, 'depois', jsonb_build_object(
          'origem', public._talao_contas(p_origem), 'destino', public._talao_contas(p_destino))));
    END IF;
  END IF;

  v_chk := public._talao_pode_mover(p_origem, p_destino);
  IF NOT COALESCE((v_chk->>'ok')::boolean, false) THEN RETURN v_chk; END IF;
  v_papel := v_chk->>'papel';
  v_est := (v_chk->>'estafeta')::uuid;
  IF p_como = 'estafeta' AND v_papel <> 'estafeta' THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'NAO_E_TEU', 'mensagem', 'Este pedido não é teu.');
  END IF;
  IF p_como = 'admin' THEN v_papel := 'admin'; END IF;

  v_motivo := NULLIF(btrim(COALESCE(p_motivo, '')), '');
  IF v_papel = 'admin' AND (v_motivo IS NULL OR length(v_motivo) < 3) THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'MOTIVO_OBRIGATORIO', 'mensagem', 'Escreva o motivo.');
  END IF;
  v_motivo := COALESCE(v_motivo, 'O estafeta indicou que o talão é do outro pedido');

  SELECT * INTO r FROM public.order_receipts_v2 WHERE order_id = p_origem FOR UPDATE;
  v_antes := jsonb_build_object('origem', public._talao_contas(p_origem),
                                'destino', public._talao_contas(p_destino));
  SELECT COALESCE(is_purchase_finalized, false) INTO v_dest_fechada FROM public.orders WHERE id = p_destino;

  -- Itens do destino para o fecho: os que vieram da app, senão o rascunho da compra
  -- (estafeta_guardar_progresso_compra), senão nenhum ("sem lista: o valor final é o
  -- do talão", regra da própria função). Já fechada: a função ignora itens e sacos.
  IF NOT v_dest_fechada THEN
    IF jsonb_typeof(p_items) = 'array' THEN
      v_items := p_items;
    ELSIF EXISTS (SELECT 1 FROM public.order_purchase_drafts WHERE order_id = p_destino) THEN
      v_items := public._rascunho_compra_itens_fecho(p_destino);
    END IF;
    v_bags := COALESCE(p_bag_count, (SELECT bag_count FROM public.order_purchase_drafts WHERE order_id = p_destino));
  END IF;

  BEGIN
    PERFORM set_config('app.financial_bypass', 'true', true);
    -- a) o talão (e a foto guardada) passam para o destino
    UPDATE public.order_receipts_v2 SET order_id = p_destino WHERE id = r.id;
    UPDATE public.order_receipt_fotos
       SET order_id = p_destino
     WHERE order_id = p_origem
       AND r.photo_url IS NOT NULL
       AND (path = r.photo_url OR r.photo_url LIKE '%' || path);
    -- b) a origem fica sem talão (o reembolso deixa de o contar; a entrega trava até ao talão certo)
    UPDATE public.orders SET final_purchase_value = NULL, catalog_price_gap_cents = NULL WHERE id = p_origem;
    -- c) o destino: o fecho de sempre, em nome do estafeta do pedido
    IF v_est IS DISTINCT FROM v_uid THEN
      v_sub_antes := current_setting('request.jwt.claim.sub', true);
      PERFORM set_config('request.jwt.claim.sub', v_est::text, true);
      v_trocou_sub := true;
    END IF;
    v_fecho := public.finalizar_talao_nao_parceiro(p_destino, r.photo_url, r.driver_typed_total_cents, v_items, v_bags);
    IF v_trocou_sub THEN
      PERFORM set_config('request.jwt.claim.sub', COALESCE(v_sub_antes, ''), true);
      v_trocou_sub := false;
    END IF;
    -- a foto continua a ser a mesma: guarda a hora real em que foi tirada
    UPDATE public.order_receipts_v2
       SET photo_taken_at = r.photo_taken_at,
           reimbursement_admin_notes = concat_ws(' | ', reimbursement_admin_notes,
             'Talão movido do pedido ' || left(p_origem, 8) || ' para ' || left(p_destino, 8)
             || ' (' || v_papel || ', ' || to_char(now() AT TIME ZONE 'Europe/Lisbon', 'DD/MM HH24:MI') || '): ' || v_motivo)
     WHERE id = r.id;
  EXCEPTION WHEN OTHERS THEN
    -- tudo o que estava dentro do bloco é desfeito (incluindo a troca de utilizador)
    RETURN jsonb_build_object('ok', false, 'erro', 'ERRO_AO_FECHAR',
      'mensagem', 'Não foi possível passar o talão: ' || SQLERRM, 'detalhe', SQLERRM);
  END;

  UPDATE public.viagem_talao_alertas SET resolvido_em = now(), resolvido_por = v_uid
   WHERE receipt_id = r.id AND resolvido_em IS NULL;

  v_depois := jsonb_build_object('origem', public._talao_contas(p_origem),
                                 'destino', public._talao_contas(p_destino));
  INSERT INTO public.talao_movimentos (receipt_id, de_order_id, para_order_id, quem, papel, estafeta_uid,
                                       motivo, valor_talao_cents, antes, depois, fecho)
  VALUES (r.id, p_origem, p_destino, v_uid, v_papel, v_est, v_motivo, r.driver_typed_total_cents,
          v_antes, v_depois, v_fecho)
  RETURNING id INTO v_id;

  IF v_papel = 'admin' THEN
    INSERT INTO public.admin_audit_log (admin_id, action, entity_type, entity_id, entity_id_text, details)
    VALUES (v_uid, 'receipt_moved', 'order_receipts_v2', r.id, r.id::text,
            jsonb_build_object('de', p_origem, 'para', p_destino, 'valor_cents', r.driver_typed_total_cents,
                               'motivo', v_motivo, 'movimento_id', v_id));
  END IF;

  -- O estafeta fica a saber que falta o talão certo da origem.
  SELECT letra INTO v_letra_o FROM public.viagem_pedidos WHERE order_id = p_origem AND driver_uid = v_est;
  SELECT letra INTO v_letra_d FROM public.viagem_pedidos WHERE order_id = p_destino AND driver_uid = v_est;
  PERFORM public._push_in_app_notification(v_est, 'viagem_talao',
    'Falta o talão do pedido ' || COALESCE(v_letra_o, left(p_origem, 4)),
    'O talão passou para o pedido ' || COALESCE(v_letra_d, left(p_destino, 4))
      || '. Tira a foto do talão certo do pedido ' || COALESCE(v_letra_o, left(p_origem, 4)) || ' antes de entregar.',
    p_origem);

  RETURN jsonb_build_object('ok', true, 'idempotente', false, 'movimento_id', v_id,
    'receipt_id', r.id, 'de', p_origem, 'para', p_destino,
    'valor_talao_cents', r.driver_typed_total_cents,
    'origem_sem_talao', true,
    'contas', jsonb_build_object('antes', v_antes, 'depois', v_depois),
    'fecho', v_fecho);
END $$;

-- 6. Portas públicas ----------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.estafeta_talao_destinos(p_origem text)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path = public AS $$
  SELECT public._talao_destinos(p_origem);
$$;

CREATE OR REPLACE FUNCTION public.estafeta_mover_talao(p_origem text, p_destino text,
  p_motivo text DEFAULT NULL, p_items jsonb DEFAULT NULL, p_bag_count integer DEFAULT NULL)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path = public AS $$
  SELECT public._talao_mover(p_origem, p_destino, p_motivo, p_items, p_bag_count, 'estafeta');
$$;

CREATE OR REPLACE FUNCTION public.admin_talao_destinos(p_origem text)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path = public AS $$
BEGIN
  IF NOT public.is_admin() THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  RETURN public._talao_destinos(p_origem);
END $$;

CREATE OR REPLACE FUNCTION public.admin_mover_talao(p_origem text, p_destino text, p_motivo text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path = public AS $$
BEGIN
  IF NOT public.is_admin() THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  RETURN public._talao_mover(p_origem, p_destino, p_motivo, NULL, NULL, 'admin');
END $$;

-- Painel: histórico dos talões movidos (mais recentes primeiro).
CREATE OR REPLACE FUNCTION public.admin_talao_movimentos(p_limite integer DEFAULT 100)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public AS $$
BEGIN
  IF NOT public.is_admin() THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  RETURN COALESCE((
    SELECT jsonb_agg(jsonb_build_object(
             'id', m.id, 'receipt_id', m.receipt_id, 'de', m.de_order_id, 'para', m.para_order_id,
             'papel', m.papel, 'motivo', m.motivo, 'valor_talao_cents', m.valor_talao_cents, 'em', m.em,
             'quem_email', (SELECT u.email FROM auth.users u WHERE u.id = m.quem),
             'estafeta', (SELECT d.name FROM public.drivers d WHERE d.user_id = m.estafeta_uid LIMIT 1),
             'cliente_de', (SELECT o.customer_name FROM public.orders o WHERE o.id = m.de_order_id),
             'cliente_para', (SELECT o.customer_name FROM public.orders o WHERE o.id = m.para_order_id),
             'loja', (SELECT o.vendor_name FROM public.orders o WHERE o.id = m.para_order_id),
             'antes', m.antes, 'depois', m.depois)
           ORDER BY m.em DESC)
      FROM (SELECT * FROM public.talao_movimentos ORDER BY em DESC
             LIMIT GREATEST(1, LEAST(COALESCE(p_limite, 100), 500))) m), '[]'::jsonb);
END $$;

GRANT EXECUTE ON FUNCTION public.estafeta_talao_destinos(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.estafeta_mover_talao(text, text, text, jsonb, integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_talao_destinos(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_mover_talao(text, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_talao_movimentos(integer) TO authenticated;

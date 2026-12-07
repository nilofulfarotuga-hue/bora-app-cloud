-- ============================================================================
-- Acerto da compra de mercado (missão acerto-compra-mercado-07-12)
-- Autorização do Danilo: chat claude.ai 07/12/2026 12:35, "autorizo o conserto da compra"
-- (conserto de COMO a conta da compra é feita; não muda preços nem comissões).
--
-- Caso real que mostrou o erro: pedido 5a93c9bc (Continente, cartão). O talão pôs a falta
-- (18,55 €) no saldo sem avisar e o final_total nunca baixou; à parte, cobrar-diferenca-peso
-- cobrou 9,64 € no cartão. Para o cliente: "só acrescentou, não descontou".
--
-- Regra do Danilo: o talão é a verdade; mais barato no talão = preço da app; substituição =
-- talão + margem de não-parceiro; ao peso = peso real; o cliente nunca paga o que não recebeu.
--
-- O que muda:
--  1) finalizar_talao_nao_parceiro: UMA conta líquida
--       acrescentados (com margem) + substituições (talão + margem − preço da app)
--       + peso + diferença de sacos − em falta
--     cartão/MB Way: negativo → devolve a diferença ao saldo livre e avisa; positivo → cobra só
--     o líquido (cartão, interruptor ligado) ou a Bora assume; final_total = valor real final.
--     A conta fica gravada em order_purchase_acerto (recibo do cliente, painel, robô do suporte).
--  2) estafeta_ajustar_peso: cada aviso fala só da sua diferença ("fica mais barato X €").
--  3) talao_conferir_itens: depois da leitura do talão, compara com o pedido (comprado que não
--     está no talão, linha do talão fora do pedido, sacos) → aviso ao estafeta + order_lifecycle_errors.
--  4) Painel: admin_acerto_compra + admin_acerto_devolvido_cartao (tira do saldo o que se
--     devolveu ao cartão pela Edge refund).
-- O prémio do check-in não é mexido aqui: o mínimo só se confere no create_order.
-- ============================================================================

-- PROPOSTA (missão acerto-compra-mercado-07-12, autorização do Danilo 07/12/2026 12:35 "autorizo o conserto da compra").
-- Depende de 20261207130000_acerto_compra_mercado.sql (já aplicada: tabela order_purchase_acerto,
-- _acerto_compra_conta, _acerto_compra_resumo). Testes: supabase/tests/acerto_compra_mercado_test.sql (8/8 ok).
-- Aplicar como está (CREATE OR REPLACE; nada se apaga). A trava do PC recusa: lê o cofre e escreve em wallet_transactions.

-- 2) O fecho do talão com a conta líquida ---------------------------------------------------
CREATE OR REPLACE FUNCTION public.finalizar_talao_nao_parceiro(p_order_id text, p_receipt_photo_url text, p_driver_typed_total_cents integer, p_items jsonb DEFAULT NULL::jsonb, p_bag_count integer DEFAULT NULL::integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'net', 'auth'
AS $function$
DECLARE
  v_uid                 uuid := auth.uid();
  v_order               RECORD;
  v_loja_parceira       boolean;
  v_is_mine             boolean;
  v_item                jsonb;
  v_unavailable_cents   integer := 0;
  v_added_cents         integer := 0;
  v_purchased_cents     integer := 0;
  v_replaced_cents      integer := 0;
  v_replaced_orig_cents integer := 0;
  v_replaced_client_cents integer := 0;
  v_items_delta_cents   integer := 0;
  v_final_value_cents   integer := 0;
  v_reimb_status        text;
  v_url                 text;
  v_key                 text;
  v_total_items         integer := 0;
  v_bag_unit_cents      integer := 10;
  v_bag_count           integer;
  v_bag_fee_cents       integer;
  v_bag_delta_cents     integer := 0;
  v_order_final_total   integer;
  v_is_cash             boolean;
  v_is_restaurant       boolean;
  v_already             boolean;
  v_rows                integer;
  v_items_safe          jsonb;
  v_markup              numeric;
  v_added_client_cents  integer := 0;
  v_weight_delta_cents  integer := 0;
  v_net_cents           integer := 0;
  v_wallet_credit_cents integer := 0;
  v_card_extra_cents    integer := 0;
  v_absorbed_cents      integer := 0;
  v_card_charge_on      boolean := false;
  v_settled_via         text;
  v_cash_due_cents      integer;
  v_premio_cents        integer := 0;  -- 04/11/2026 premio check-in
  v_dep_falta_cents     integer := 0;  -- 09/11/2026 Volta
  v_total_antes_cents   integer;
  v_total_final_cents   integer;
  v_linhas              jsonb := '[]'::jsonb;
  v_resumo              text;
  v_pesos               jsonb;
  v_conta               jsonb;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHENTICATED'; END IF;

  SELECT id, user_id, assigned_driver_id, current_driver_offer_id, service_type,
         is_partner_store, restaurant_id, payment_method, bag_fee, bag_count,
         final_total, total, status, is_purchase_finalized,
         cash_total_due, wallet_applied_cents, tokens_applied_value_cents, menu_credit_applied_cents
    INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'ORDER_NOT_FOUND: %', p_order_id; END IF;

  SELECT r.is_partner INTO v_loja_parceira
    FROM public.restaurants r WHERE r.id = v_order.restaurant_id;
  v_loja_parceira := COALESCE(v_loja_parceira, v_order.is_partner_store, false);
  IF v_loja_parceira THEN RAISE EXCEPTION 'PARTNER_STORE_NO_RECEIPT'; END IF;

  IF v_order.service_type NOT IN ('restaurant', 'storeShopping') THEN
    RAISE EXCEPTION 'WRONG_SERVICE_TYPE: %', v_order.service_type;
  END IF;
  v_is_restaurant := (v_order.service_type = 'restaurant');

  v_is_mine := v_order.assigned_driver_id = v_uid::text
    OR v_order.current_driver_offer_id = v_uid::text
    OR EXISTS (SELECT 1 FROM public.drivers d
                WHERE d.user_id = v_uid AND d.id::text = v_order.assigned_driver_id);
  IF NOT COALESCE(v_is_mine, false) THEN RAISE EXCEPTION 'NOT_ASSIGNED_DRIVER'; END IF;

  IF v_order.status IN ('delivered', 'cancelled', 'rejected') THEN
    RAISE EXCEPTION 'INVALID_STATUS: %', v_order.status;
  END IF;
  IF v_order.status NOT IN ('driverAccepted', 'pickedUp', 'onTheWay') THEN
    RAISE EXCEPTION 'INVALID_STATUS: %', v_order.status;
  END IF;

  IF p_driver_typed_total_cents IS NULL OR p_driver_typed_total_cents <= 0 THEN
    RAISE EXCEPTION 'INVALID_TOTAL: %', p_driver_typed_total_cents;
  END IF;
  IF p_receipt_photo_url IS NULL OR length(trim(p_receipt_photo_url)) = 0 THEN
    RAISE EXCEPTION 'RECEIPT_URL_REQUIRED';
  END IF;
  IF p_bag_count IS NOT NULL AND (p_bag_count < 0 OR p_bag_count > 99) THEN
    RAISE EXCEPTION 'INVALID_BAG_COUNT: % (allowed 0..99)', p_bag_count;
  END IF;

  v_is_cash := (v_order.payment_method = 'cash');
  v_already := COALESCE(v_order.is_purchase_finalized, false);
  v_reimb_status := CASE WHEN v_is_cash THEN 'cash_settled' ELSE 'pending_admin' END;
  v_items_safe := CASE WHEN jsonb_typeof(p_items) = 'array' THEN p_items ELSE '[]'::jsonb END;
  -- 04/11/2026: premio do check-in comprado no balcao — a Bora paga ao estafeta
  SELECT COALESCE(SUM(c.custo_cents * c.quantidade), 0)::int INTO v_premio_cents
    FROM public.checkin_premios_vales c
   WHERE c.pedido_id = p_order_id AND c.tipo = 'produto' AND c.estado = 'usado';
  IF v_is_cash AND v_premio_cents > 0 THEN
    v_reimb_status := 'pending_admin';
  END IF;

  -- 1) O talao (foto + valor escrito). Idempotente: repetir substitui.
  INSERT INTO public.order_receipts_v2 (
    order_id, photo_url, photo_taken_at, driver_typed_total_cents,
    reimbursement_status, reimbursement_amount_cents
  ) VALUES (
    p_order_id, p_receipt_photo_url, now(), p_driver_typed_total_cents,
    v_reimb_status, CASE WHEN v_is_cash AND v_premio_cents > 0 THEN v_premio_cents ELSE p_driver_typed_total_cents END
  )
  ON CONFLICT (order_id) DO UPDATE
    SET photo_url                  = EXCLUDED.photo_url,
        photo_taken_at             = EXCLUDED.photo_taken_at,
        driver_typed_total_cents   = EXCLUDED.driver_typed_total_cents,
        reimbursement_amount_cents = EXCLUDED.reimbursement_amount_cents,
        reimbursement_status       = CASE WHEN public.order_receipts_v2.reimbursement_status IN ('admin_paid','rejected')
                                          THEN public.order_receipts_v2.reimbursement_status
                                          ELSE EXCLUDED.reimbursement_status END;

  PERFORM set_config('app.financial_bypass', 'true', true);

  IF v_already THEN
    -- Ja finalizada antes (segunda tentativa): so o talao e o valor pago na loja
    -- mudam. Os deltas de itens, peso e sacos NAO se aplicam duas vezes.
    UPDATE public.orders
       SET final_purchase_value = p_driver_typed_total_cents / 100.0,
           purchase_flow_version = 2
     WHERE id = p_order_id;
  ELSE
    -- 2) Sacos: mercado paga por saco (definicao); restaurante mantem o do checkout.
    IF v_is_restaurant THEN
      v_bag_count     := COALESCE(v_order.bag_count, 1);
      v_bag_fee_cents := ROUND(COALESCE(v_order.bag_fee, 0.0) * 100)::int;
      v_bag_delta_cents := 0;
    ELSE
      SELECT COALESCE((value::text)::int, 10) INTO v_bag_unit_cents
        FROM public.platform_settings WHERE key = 'bag_fee_supermarket_per_bag_cents';
      v_bag_unit_cents  := COALESCE(v_bag_unit_cents, 10);
      v_bag_count       := COALESCE(p_bag_count, GREATEST(1, COALESCE(v_order.bag_count, 1)));
      v_bag_fee_cents   := v_bag_count * v_bag_unit_cents;
      v_bag_delta_cents := v_bag_fee_cents - ROUND(COALESCE(v_order.bag_fee, 0.0) * 100)::int;
    END IF;

    -- Margem de nao-parceiro (acrescentados e substituicoes: preco do talao + margem).
    SELECT COALESCE((SELECT (value #>> '{}')::numeric FROM public.platform_settings WHERE key = 'non_partner_markup_pct'), 0.15)
      INTO v_markup;
    IF v_markup IS NULL OR v_markup < 0 OR v_markup > 1 THEN v_markup := 0.15; END IF;

    -- 3) Itens.
    IF p_items IS NOT NULL AND jsonb_typeof(p_items) = 'array' THEN
      FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
        INSERT INTO public.order_purchase_items_v2 (
          order_id, original_item_id, original_name, original_price_cents,
          original_qty, status, actual_name, actual_price_cents, actual_qty,
          client_confirmed_at, client_confirmation_message_id
        ) VALUES (
          p_order_id,
          CASE WHEN NULLIF(v_item->>'original_item_id','') ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
            THEN (v_item->>'original_item_id')::uuid ELSE NULL END,
          COALESCE(v_item->>'original_name',''),
          COALESCE((v_item->>'original_price_cents')::integer, 0),
          COALESCE((v_item->>'original_qty')::smallint, 1),
          COALESCE(v_item->>'status','pending'),
          v_item->>'actual_name',
          NULLIF(v_item->>'actual_price_cents','')::integer,
          NULLIF(v_item->>'actual_qty','')::smallint,
          CASE WHEN v_item->>'client_confirmation_message_id' IS NOT NULL THEN now() ELSE NULL END,
          CASE WHEN NULLIF(v_item->>'client_confirmation_message_id','') ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
            THEN (v_item->>'client_confirmation_message_id')::uuid ELSE NULL END
        );
        v_total_items := v_total_items + 1;
        IF v_item->>'status' = 'purchased' THEN
          v_purchased_cents := v_purchased_cents + (COALESCE((v_item->>'original_price_cents')::integer,0) * COALESCE((v_item->>'original_qty')::integer,1));
        END IF;
        IF v_item->>'status' = 'replaced' THEN
          v_replaced_cents := v_replaced_cents
            + COALESCE((v_item->>'actual_price_cents')::integer,(v_item->>'original_price_cents')::integer,0)
            * COALESCE((v_item->>'actual_qty')::integer,(v_item->>'original_qty')::integer,1);
        END IF;
        IF v_item->>'status' = 'added' THEN
          v_added_cents := v_added_cents + (COALESCE((v_item->>'actual_price_cents')::integer,0) * COALESCE((v_item->>'actual_qty')::integer,1));
        END IF;
      END LOOP;
      v_final_value_cents := v_purchased_cents + v_replaced_cents + v_added_cents;
      -- 09/11/2026 Volta: o depósito do que "Não há" volta ao cliente junto com o produto.
      SELECT COALESCE(SUM(COALESCE((oi->>'deposit_cents')::int, 0)), 0)::int INTO v_dep_falta_cents
        FROM jsonb_array_elements(COALESCE((SELECT o.items FROM public.orders o WHERE o.id = p_order_id), '[]'::jsonb)) oi
       WHERE COALESCE((oi->>'deposit_cents')::int, 0) > 0
         AND EXISTS (SELECT 1 FROM jsonb_array_elements(p_items) x
                      WHERE x->>'status' = 'unavailable' AND x->>'original_name' = oi->>'name');
    ELSE
      -- Sem lista de itens: o valor final da compra e' o do talao.
      v_final_value_cents := p_driver_typed_total_cents;
    END IF;

    -- Ajustes de peso (estafeta_ajustar_peso), menos os de produtos marcados "Nao ha".
    SELECT COALESCE(jsonb_agg(jsonb_build_object('nome', a.item_name, 'cents', a.delta_client_cents)), '[]'::jsonb)
      INTO v_pesos
      FROM public.order_weight_adjustments a
     WHERE a.order_id = p_order_id
       AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v_items_safe) x
                        WHERE x->>'original_item_id' = a.product_id AND x->>'status' = 'unavailable');
    SELECT COALESCE((SELECT (value #>> '{}')::boolean FROM public.platform_settings WHERE key = 'weight_adjust_card_charge_enabled'), false)
      INTO v_card_charge_on;

    -- 07/12/2026: A CONTA LIQUIDA, uma so, numa funcao pura (testada sem pedidos):
    -- acrescentados com margem + substituicoes (talao + margem - preco da app) + peso + sacos - em falta.
    v_conta := public._acerto_compra_conta(v_items_safe, v_markup, v_dep_falta_cents, v_pesos,
                                           v_bag_delta_cents, v_order.payment_method, COALESCE(v_card_charge_on, false));
    v_unavailable_cents     := (v_conta->>'falta_cents')::int;
    v_added_client_cents    := (v_conta->>'acrescentado_cents')::int;
    v_replaced_client_cents := (v_conta->>'substituido_cents')::int;  -- ja e a diferenca
    v_weight_delta_cents    := (v_conta->>'peso_cents')::int;
    v_net_cents             := (v_conta->>'liquido_cents')::int;
    v_items_delta_cents     := v_net_cents - v_weight_delta_cents - v_bag_delta_cents;
    v_linhas                := v_conta->'linhas';

    v_total_antes_cents := ROUND(COALESCE(v_order.final_total, v_order.total, 0) * 100)::int;
    v_order_final_total := v_total_antes_cents + v_bag_delta_cents;

    IF v_is_cash THEN
      -- DINHEIRO: desconta/soma na hora do valor a cobrar. Nao credita carteira.
      v_order_final_total := v_total_antes_cents + v_net_cents;
      v_settled_via := 'dinheiro';
      -- 28/10/2026 (caso Divan/Auchan): parte do que o pedido ja dizia (saldo, tokens e
      -- credito de menu ja descontados no create_order) e soma so a conta liquida do talao.
      v_cash_due_cents := COALESCE(
          ROUND(v_order.cash_total_due * 100)::int,
          v_total_antes_cents
            - COALESCE(v_order.wallet_applied_cents, 0)
            - COALESCE(v_order.tokens_applied_value_cents, 0)
            - COALESCE(v_order.menu_credit_applied_cents, 0))
        + v_net_cents;
      IF v_cash_due_cents < 0 THEN
        BEGIN
          PERFORM public.registar_erro_ciclo_pedido(
            p_order_id, 'rpc.finalizar_talao_nao_parceiro',
            'Dinheiro a cobrar ficou negativo: o cliente tem direito a devolucao. Rever no painel.',
            jsonb_build_object('cash_due_cents', v_cash_due_cents));
        EXCEPTION WHEN OTHERS THEN
          RAISE NOTICE 'registar_erro_ciclo_pedido falhou: %', SQLERRM;
        END;
      END IF;
      v_total_final_cents := GREATEST(0, v_order_final_total);
    ELSE
      -- CARTAO/MB WAY (07/12/2026): o cliente ja pagou o total do checkout. Uma conta so;
      -- o caminho (carteira / cartao_pendente / bora_assume / sem_diferenca) vem da funcao pura.
      v_settled_via := v_conta->>'via';
      IF v_settled_via = 'carteira' THEN
        v_wallet_credit_cents := -v_net_cents;
        INSERT INTO public.wallet_transactions (user_id, amount_cents, kind, reason, related_order_id, idempotency_key)
        VALUES (v_order.user_id, v_wallet_credit_cents, 'refund_credit_free', 'storeshopping_v2_acerto_compra', p_order_id, 'v2_acerto_' || p_order_id)
        ON CONFLICT (idempotency_key) DO NOTHING;
        v_total_final_cents := GREATEST(0, v_total_antes_cents + v_net_cents);
      ELSIF v_net_cents > 0 THEN
        IF v_settled_via = 'cartao_pendente' THEN
          v_card_extra_cents := v_net_cents;
        ELSE
          v_absorbed_cents := v_net_cents;
          IF v_net_cents > 5000 THEN
            INSERT INTO public.order_lifecycle_errors (order_id, component, error_message, context)
            VALUES (p_order_id, 'rpc.finalizar_talao_nao_parceiro',
                    'Acerto da compra acima de 50 EUR: nao se cobra sozinho, rever no painel.',
                    jsonb_build_object('liquido_cents', v_net_cents));
          END IF;
        END IF;
        -- cobrado: a Edge soma ao final_total quando a Stripe disser succeeded.
        v_total_final_cents := v_total_antes_cents;
      ELSE
        v_settled_via := 'sem_diferenca';
        v_total_final_cents := v_total_antes_cents;
      END IF;
    END IF;

    UPDATE public.order_weight_adjustments a
       SET settled_via = CASE WHEN EXISTS (SELECT 1 FROM jsonb_array_elements(v_items_safe) x
                                            WHERE x->>'original_item_id' = a.product_id AND x->>'status' = 'unavailable')
                              THEN 'ignorado_nao_ha' ELSE v_settled_via END,
           settled_at  = now(),
           updated_at  = now()
     WHERE a.order_id = p_order_id;

    IF v_dep_falta_cents > 0 THEN
      UPDATE public.orders SET deposit_ajuste_cents = COALESCE(deposit_ajuste_cents, 0) - v_dep_falta_cents
       WHERE id = p_order_id;
    END IF;

    -- 4) Totais do pedido (bypass financeiro so aqui dentro).
    IF v_is_cash THEN
      UPDATE public.orders SET
        bag_count = v_bag_count,
        bag_fee = v_bag_fee_cents / 100.0,
        final_total = v_total_final_cents / 100.0,
        final_purchase_value = p_driver_typed_total_cents / 100.0,
        cash_total_due = GREATEST(0, v_cash_due_cents) / 100.0,
        is_purchase_finalized = true,
        purchase_flow_version = 2
      WHERE id = p_order_id;
    ELSE
      UPDATE public.orders SET
        bag_count = v_bag_count,
        bag_fee = v_bag_fee_cents / 100.0,
        final_total = v_total_final_cents / 100.0,
        final_purchase_value = p_driver_typed_total_cents / 100.0,
        extra_charge_amount = CASE WHEN v_card_extra_cents > 0 THEN v_card_extra_cents / 100.0 ELSE extra_charge_amount END,
        is_purchase_finalized = true,
        purchase_flow_version = 2
      WHERE id = p_order_id;
    END IF;

    -- 5) A conta fica gravada (recibo, painel, robo do suporte) e o cliente e avisado no sino.
    v_resumo := public._acerto_compra_resumo(v_unavailable_cents, v_replaced_client_cents,
      v_added_client_cents, v_weight_delta_cents, v_bag_delta_cents, v_net_cents, v_settled_via, v_cash_due_cents);
    INSERT INTO public.order_purchase_acerto (
      order_id, user_id, payment_method, falta_cents, substituido_cents, acrescentado_cents,
      peso_cents, sacos_cents, liquido_cents, total_antes_cents, total_final_cents,
      devolvido_saldo_cents, cobrar_cartao_cents, bora_assume_cents, dinheiro_a_pagar_cents,
      acerto_via, resumo, linhas)
    VALUES (
      p_order_id, v_order.user_id, v_order.payment_method, v_unavailable_cents,
      v_replaced_client_cents, v_added_client_cents,
      v_weight_delta_cents, v_bag_delta_cents, v_net_cents, v_total_antes_cents, v_total_final_cents,
      v_wallet_credit_cents, v_card_extra_cents, v_absorbed_cents,
      CASE WHEN v_is_cash THEN GREATEST(0, v_cash_due_cents) END,
      v_settled_via, v_resumo, v_linhas)
    ON CONFLICT (order_id) DO NOTHING;

    IF v_order.user_id IS NOT NULL AND (v_net_cents <> 0 OR v_unavailable_cents > 0) THEN
      BEGIN
        PERFORM public._push_in_app_notification(v_order.user_id, 'order_weight_adjusted',
          'Conta final da compra', v_resumo, p_order_id);
      EXCEPTION WHEN OTHERS THEN RAISE NOTICE 'aviso da conta final falhou: %', SQLERRM; END;
    END IF;
  END IF;

  -- 6) Robots: reembolso ao admin (cartao/MB Way), OCR do talao, aviso ao cliente.
  SELECT decrypted_secret INTO v_url FROM vault.decrypted_secrets WHERE name = 'project_url';
  SELECT decrypted_secret INTO v_key FROM vault.decrypted_secrets WHERE name = 'service_role_key';
  IF v_url IS NOT NULL AND v_url <> '' AND v_key IS NOT NULL AND v_key <> '' THEN
    IF v_order.payment_method IN ('card','stripe','mbway') OR v_premio_cents > 0 THEN
      BEGIN
        PERFORM net.http_post(url := v_url || '/functions/v1/notify-admin-reimbursement',
          headers := jsonb_build_object('Authorization','Bearer '||v_key,'Content-Type','application/json'),
          body := jsonb_build_object('order_id',p_order_id,'driver_id',v_order.assigned_driver_id,'amount_cents',CASE WHEN v_is_cash AND v_premio_cents > 0 THEN v_premio_cents ELSE p_driver_typed_total_cents END,'premio_checkin_cents',v_premio_cents));
      EXCEPTION WHEN OTHERS THEN RAISE NOTICE 'notify-admin-reimbursement failed: %', SQLERRM; END;
    END IF;
    BEGIN
      PERFORM net.http_post(url := v_url || '/functions/v1/ocr-receipt',
        headers := jsonb_build_object('Authorization','Bearer '||v_key,'Content-Type','application/json'),
        body := jsonb_build_object('order_id', p_order_id));
    EXCEPTION WHEN OTHERS THEN RAISE NOTICE 'ocr-receipt failed: %', SQLERRM; END;
    IF NOT v_already THEN
      BEGIN
        PERFORM net.http_post(url := v_url || '/functions/v1/notify-purchase-finalized',
          headers := jsonb_build_object('Authorization','Bearer '||v_key,'Content-Type','application/json'),
          body := jsonb_build_object('order_id',p_order_id,'unavailable_credit_cents',v_unavailable_cents,'payment_method',v_order.payment_method));
      EXCEPTION WHEN OTHERS THEN RAISE NOTICE 'notify-purchase-finalized failed: %', SQLERRM; END;
      IF v_card_extra_cents > 0 THEN
        BEGIN
          PERFORM net.http_post(url := v_url || '/functions/v1/cobrar-diferenca-peso',
            headers := jsonb_build_object('Authorization','Bearer '||v_key,'Content-Type','application/json'),
            body := jsonb_build_object('order_id', p_order_id, 'amount_cents', v_card_extra_cents));
        EXCEPTION WHEN OTHERS THEN RAISE NOTICE 'cobrar-diferenca-peso failed: %', SQLERRM; END;
      END IF;
    END IF;
  END IF;

  -- 7) Segue direto para a entrega.
  PERFORM set_config('app.order_transition_source', 'finalizar_talao_nao_parceiro', true);
  UPDATE public.orders SET status = 'onTheWay'
   WHERE id = p_order_id AND status IN ('driverAccepted', 'pickedUp');
  GET DIAGNOSTICS v_rows = ROW_COUNT;

  RETURN jsonb_build_object(
    'ok', true, 'success', true, 'status', 'onTheWay', 'flow_version', 2,
    'idempotent', v_already, 'status_changed', (v_rows = 1),
    'items_recorded', v_total_items,
    'unavailable_credit_cents', CASE WHEN v_is_cash THEN 0 ELSE v_unavailable_cents END,
    'unavailable_discount_cents', CASE WHEN v_is_cash THEN v_unavailable_cents ELSE 0 END,
    'items_delta_cents', v_items_delta_cents,
    'added_total_cents', v_added_cents,
    'added_client_cents', v_added_client_cents,
    'replaced_delta_cents', v_replaced_client_cents,
    'weight_delta_cents', v_weight_delta_cents,
    'bag_delta_cents', v_bag_delta_cents,
    'net_cents', v_net_cents,
    'wallet_credit_cents', v_wallet_credit_cents,
    'weight_wallet_credit_cents', v_wallet_credit_cents,
    'card_extra_cents', v_card_extra_cents,
    'absorbed_cents', v_absorbed_cents,
    'settled_via', v_settled_via,
    'resumo', v_resumo,
    'final_purchase_value_cents', v_final_value_cents,
    'bag_count', v_bag_count, 'bag_fee_cents', v_bag_fee_cents,
    'reimbursement_status', v_reimb_status,
    'premio_checkin_cents', v_premio_cents,
    'payment_method', v_order.payment_method,
    'cash_total_due_cents', CASE
      WHEN v_is_cash AND v_cash_due_cents IS NOT NULL THEN GREATEST(0, v_cash_due_cents)
      WHEN v_is_cash THEN GREATEST(0, COALESCE(ROUND(v_order.cash_total_due * 100)::int,
                                               ROUND(COALESCE(v_order.final_total, v_order.total, 0) * 100)::int))
      ELSE GREATEST(0, COALESCE(v_total_final_cents, ROUND(COALESCE(v_order.final_total, v_order.total, 0) * 100)::int))
    END
  );
END;
$function$;

-- 3) Aviso de peso: cada aviso fala só da sua diferença (caso da banana: o preço desceu e o
--    aviso dizia "vai ser cobrada" porque olhava para a soma do pedido inteiro).
CREATE OR REPLACE FUNCTION public.estafeta_ajustar_peso(p_order_id text, p_product_id text, p_real_base_cents integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'net', 'auth'
AS $function$
DECLARE
  v_uid          uuid := auth.uid();
  v_order        RECORD;
  v_parceira     boolean;
  v_is_mine      boolean;
  v_enabled      boolean;
  v_max_pct      numeric;
  v_item         jsonb;
  v_found        boolean := false;
  v_qty          integer;
  v_price        numeric;
  v_base         numeric;
  v_name         text;
  v_vw           boolean;
  v_est_client   integer;
  v_est_base     integer;
  v_new_client   integer;
  v_delta        integer;
  v_prev_delta   integer;
  v_min          integer;
  v_max          integer;
  v_total_delta  integer;
  v_novo_total   integer;
  v_title        text;
  v_body         text;
  v_url          text;
  v_key          text;
  v_avisado      boolean := false;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHENTICATED'; END IF;

  SELECT COALESCE((SELECT (value #>> '{}')::boolean FROM public.platform_settings WHERE key = 'weight_adjust_enabled'), false)
    INTO v_enabled;
  IF NOT COALESCE(v_enabled, false) THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'desligado');
  END IF;
  SELECT COALESCE((SELECT (value #>> '{}')::numeric FROM public.platform_settings WHERE key = 'weight_adjust_max_pct'), 0.30)
    INTO v_max_pct;
  IF v_max_pct IS NULL OR v_max_pct <= 0 OR v_max_pct >= 1 THEN v_max_pct := 0.30; END IF;

  SELECT id, user_id, assigned_driver_id, current_driver_offer_id, service_type,
         is_partner_store, restaurant_id, payment_method, status, is_purchase_finalized,
         items, total, final_total
    INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'ORDER_NOT_FOUND: %', p_order_id; END IF;

  SELECT r.is_partner INTO v_parceira FROM public.restaurants r WHERE r.id = v_order.restaurant_id;
  IF COALESCE(v_parceira, v_order.is_partner_store, false) THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'loja_parceira');
  END IF;
  IF v_order.service_type NOT IN ('restaurant', 'storeShopping') THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'tipo_de_pedido');
  END IF;

  v_is_mine := v_order.assigned_driver_id = v_uid::text
    OR v_order.current_driver_offer_id = v_uid::text
    OR EXISTS (SELECT 1 FROM public.drivers d WHERE d.user_id = v_uid AND d.id::text = v_order.assigned_driver_id)
    OR public.is_admin();
  IF NOT COALESCE(v_is_mine, false) THEN RAISE EXCEPTION 'NOT_ASSIGNED_DRIVER'; END IF;

  IF v_order.status NOT IN ('driverAccepted', 'pickedUp') OR COALESCE(v_order.is_purchase_finalized, false) THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'compra_ja_fechada');
  END IF;

  SELECT p.variable_weight, p.name INTO v_vw, v_name FROM public.products p WHERE p.id = p_product_id;
  IF NOT COALESCE(v_vw, false) THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'produto_sem_peso_variavel');
  END IF;

  FOR v_item IN SELECT * FROM jsonb_array_elements(COALESCE(v_order.items, '[]'::jsonb)) LOOP
    IF v_item->>'productId' = p_product_id THEN
      v_found := true;
      v_qty   := GREATEST(1, ROUND(COALESCE(NULLIF(v_item->>'quantity', '')::numeric, 1))::int);
      v_price := COALESCE(NULLIF(v_item->>'price', '')::numeric, 0);
      v_base  := COALESCE(NULLIF(v_item->>'basePrice', '')::numeric, v_price);
      v_name  := COALESCE(NULLIF(v_item->>'name', ''), v_name);
      EXIT;
    END IF;
  END LOOP;
  IF NOT v_found THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'produto_fora_do_pedido');
  END IF;

  v_est_client := ROUND(v_price * v_qty * 100)::int;
  v_est_base   := ROUND(v_base  * v_qty * 100)::int;
  IF v_est_client <= 0 OR v_est_base <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'preco_estimado_invalido');
  END IF;
  IF p_real_base_cents IS NULL OR p_real_base_cents <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'valor_invalido');
  END IF;

  v_min := CEIL(v_est_base * (1 - v_max_pct))::int;
  v_max := FLOOR(v_est_base * (1 + v_max_pct))::int;
  IF p_real_base_cents < v_min OR p_real_base_cents > v_max THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'fora_do_limite',
      'estimado_caixa_cents', v_est_base, 'minimo_cents', v_min, 'maximo_cents', v_max);
  END IF;

  -- Mesma margem que a linha já tinha na app (paridade Glovo incluída).
  v_new_client := ROUND(p_real_base_cents::numeric * v_est_client / v_est_base)::int;
  v_delta      := v_new_client - v_est_client;

  SELECT a.delta_client_cents INTO v_prev_delta
    FROM public.order_weight_adjustments a
   WHERE a.order_id = p_order_id AND a.product_id = p_product_id;

  INSERT INTO public.order_weight_adjustments (
    order_id, product_id, item_name, qty, est_base_cents, real_base_cents,
    est_client_cents, new_client_cents, delta_client_cents, driver_user_id, payment_method)
  VALUES (
    p_order_id, p_product_id, v_name, v_qty, v_est_base, p_real_base_cents,
    v_est_client, v_new_client, v_delta, v_uid, v_order.payment_method)
  ON CONFLICT (order_id, product_id) DO UPDATE SET
    real_base_cents    = EXCLUDED.real_base_cents,
    new_client_cents   = EXCLUDED.new_client_cents,
    delta_client_cents = EXCLUDED.delta_client_cents,
    driver_user_id     = EXCLUDED.driver_user_id,
    updated_at         = now();

  SELECT COALESCE(SUM(a.delta_client_cents), 0)::int INTO v_total_delta
    FROM public.order_weight_adjustments a WHERE a.order_id = p_order_id;
  v_novo_total := ROUND(COALESCE(v_order.final_total, v_order.total, 0) * 100)::int + v_total_delta;

  -- Aviso ao cliente (sino da app + push). Só quando o valor muda. Nunca aborta o ajuste.
  IF v_delta <> 0 OR (v_prev_delta IS NOT NULL AND v_prev_delta <> v_delta) THEN
    v_title := 'Preço ajustado ao peso';
    IF lower(COALESCE(v_order.payment_method, 'cash')) IN ('cash', 'dinheiro') THEN
      IF v_delta = 0 THEN
        v_body := format('%s: voltou ao preço previsto, %s. Novo total: %s.',
                         v_name, public._euros_pt(v_new_client), public._euros_pt(v_novo_total));
      ELSE
        v_body := format('%s: passou de %s para %s (peso real). Novo total: %s.',
                         v_name, public._euros_pt(v_est_client), public._euros_pt(v_new_client), public._euros_pt(v_novo_total));
      END IF;
    ELSE
      -- 07/12/2026: cartão/MB Way. Este aviso fala SÓ deste produto; o que se cobra ou devolve
      -- sai da conta final da compra (faltas, substituições, acrescentados, peso e sacos juntos).
      IF v_delta = 0 THEN
        v_body := format('%s: voltou ao preço previsto, %s.', v_name, public._euros_pt(v_new_client));
      ELSIF v_delta < 0 THEN
        v_body := format('%s: passou de %s para %s (peso real). Fica mais barato %s. Entra na conta final da compra, que recebes quando o estafeta fechar o talão.',
                         v_name, public._euros_pt(v_est_client), public._euros_pt(v_new_client), public._euros_pt(-v_delta));
      ELSE
        v_body := format('%s: passou de %s para %s (peso real). Fica mais caro %s. Entra na conta final da compra, que recebes quando o estafeta fechar o talão.',
                         v_name, public._euros_pt(v_est_client), public._euros_pt(v_new_client), public._euros_pt(v_delta));
      END IF;
    END IF;
    BEGIN
      PERFORM public._push_in_app_notification(v_order.user_id, 'order_weight_adjusted', v_title, v_body, p_order_id);
      SELECT decrypted_secret INTO v_url FROM vault.decrypted_secrets WHERE name = 'project_url';
      SELECT decrypted_secret INTO v_key FROM vault.decrypted_secrets WHERE name = 'service_role_key';
      IF v_url IS NOT NULL AND v_url <> '' AND v_key IS NOT NULL AND v_key <> '' AND v_order.user_id IS NOT NULL THEN
        PERFORM net.http_post(url := v_url || '/functions/v1/notify-client',
          headers := jsonb_build_object('Authorization', 'Bearer ' || v_key, 'Content-Type', 'application/json'),
          body := jsonb_build_object('clientId', v_order.user_id::text, 'orderId', p_order_id,
                                     'type', 'order_weight_adjusted', 'title', v_title, 'body', v_body));
      END IF;
      UPDATE public.order_weight_adjustments SET notified_at = now()
       WHERE order_id = p_order_id AND product_id = p_product_id;
      v_avisado := true;
    EXCEPTION WHEN OTHERS THEN
      RAISE NOTICE 'aviso de peso falhou: %', SQLERRM;
    END;
  END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'produto', v_name,
    'qtd', v_qty,
    'estimado_caixa_cents', v_est_base,
    'real_caixa_cents', p_real_base_cents,
    'estimado_cliente_cents', v_est_client,
    'novo_cliente_cents', v_new_client,
    'diferenca_cents', v_delta,
    'diferenca_total_pedido_cents', v_total_delta,
    'novo_total_estimado_cents', v_novo_total,
    'minimo_cents', v_min,
    'maximo_cents', v_max,
    'cliente_avisado', v_avisado
  );
END;
$function$;

-- 5b) Painel: registo do que se devolveu ao cartão (tira do saldo)
CREATE OR REPLACE FUNCTION public.admin_acerto_devolvido_cartao(p_order_id text, p_cents integer, p_refund_id text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  a        RECORD;
  v_saldo  integer;
BEGIN
  IF NOT public.is_admin() THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  SELECT * INTO a FROM public.order_purchase_acerto WHERE order_id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'SEM_ACERTO'; END IF;
  IF p_cents IS NULL OR p_cents <= 0 OR p_cents > a.devolvido_saldo_cents - a.devolvido_cartao_cents THEN
    RAISE EXCEPTION 'VALOR_INVALIDO: max %', a.devolvido_saldo_cents - a.devolvido_cartao_cents;
  END IF;
  IF p_refund_id IS NULL OR p_refund_id !~ '^re_' THEN RAISE EXCEPTION 'REFUND_ID_INVALIDO'; END IF;
  SELECT COALESCE(free_balance_cents, 0) INTO v_saldo FROM public.client_wallets WHERE user_id = a.user_id;
  -- o reembolso já saiu pela Stripe: tira-se do saldo só o que lá está (o resto fica no registo)
  IF COALESCE(v_saldo, 0) > 0 THEN
    INSERT INTO public.wallet_transactions (user_id, amount_cents, kind, reason, related_order_id, related_admin_id, idempotency_key)
    VALUES (a.user_id, -LEAST(p_cents, v_saldo), 'debit', 'acerto_compra_devolvido_cartao', p_order_id, auth.uid(),
            'acerto_cartao_' || p_refund_id)
    ON CONFLICT (idempotency_key) DO NOTHING;
  END IF;
  UPDATE public.order_purchase_acerto
     SET devolvido_cartao_cents = devolvido_cartao_cents + p_cents,
         devolvido_cartao_em = now(), devolvido_cartao_refund = p_refund_id, updated_at = now()
   WHERE order_id = p_order_id;
  INSERT INTO public.admin_audit_log (admin_id, action, entity_type, entity_id_text, details)
  VALUES (auth.uid(), 'acerto_compra_devolvido_cartao', 'order', p_order_id,
          jsonb_build_object('cents', p_cents, 'refund_id', p_refund_id, 'saldo_antes', v_saldo));
  RETURN jsonb_build_object('ok', true, 'saldo_tirado_cents', LEAST(p_cents, COALESCE(v_saldo, 0)));
END;
$function$;

-- B32 · EXCERTOS das duas funções de preço da produção (nunca produção).
-- O miolo marcado ">>> VERBATIM" é copiado LETRA A LETRA da produção (06/12/2026):
--   quote_order_pricing   linhas 252–281 do prosrc (pricing_calculate_loja até à taxa de pedido pequeno)
--   _create_order_core    linhas 513–553 do prosrc (takeaway / pricing_calculate_loja até às parcelas)
-- O resto (ler a entrada, gravar o pedido, devolver o JSON) é reduzido ao que a prova precisa.
-- A PARTE 2 do B32 corre sobre estas funções exatamente como corre na produção.

CREATE OR REPLACE FUNCTION public.quote_order_pricing(p_input jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_user_id UUID := auth.uid();
  v_service_type TEXT;
  v_distance_km NUMERIC;
  v_is_partner_store BOOLEAN;
  v_apartment_delivery BOOLEAN;
  v_subtotal_server NUMERIC;
  v_pricing RECORD;
  v_small_order_fee NUMERIC := 0;
  v_customer_total NUMERIC;
  v_restaurant_id TEXT;
  v_delivery_fee NUMERIC := 0;
  v_service_fee NUMERIC := 0;
  v_platform_commission NUMERIC := 0;
  v_driver_earnings NUMERIC := 0;
  v_bag_fee NUMERIC := 0;
BEGIN
  IF v_user_id IS NULL THEN RAISE EXCEPTION 'AUTH_REQUIRED'; END IF;
  v_service_type       := COALESCE(p_input->>'service_type', '');
  v_distance_km        := COALESCE((p_input->>'distance_km')::NUMERIC, 1);
  v_apartment_delivery := COALESCE((p_input->>'apartment_delivery')::BOOLEAN, FALSE);
  v_restaurant_id      := NULLIF(p_input->>'restaurant_id', '');
  v_subtotal_server    := ROUND(COALESCE((p_input->>'subtotal')::NUMERIC, 0)::numeric, 2);
  SELECT COALESCE(is_partner, FALSE) INTO v_is_partner_store FROM public.restaurants WHERE id = v_restaurant_id;
  v_is_partner_store := COALESCE(v_is_partner_store, FALSE);

  -- >>> VERBATIM (produção, quote_order_pricing linhas 252–281)
    SELECT * INTO v_pricing FROM public.pricing_calculate_loja(
      v_service_type, v_subtotal_server, v_distance_km, v_is_partner_store, v_apartment_delivery, FALSE, 0, v_restaurant_id
    );
    -- 23/11/2026 embalagem da loja só quando a app mostra a linha (como o Volta); app antiga paga o saco normal.
    IF public.e_embalagem_da_loja(v_restaurant_id::text, v_pricing.bag_fee) AND NOT public.app_mostra_embalagem(p_input) THEN
      v_pricing.customer_total := ROUND(v_pricing.customer_total - v_pricing.bag_fee
        + COALESCE((SELECT (value::text)::numeric FROM public.platform_settings WHERE key = 'bag_fee_restaurant_cents'), 30) / 100.0, 2);
      v_pricing.bag_fee := ROUND(COALESCE((SELECT (value::text)::numeric FROM public.platform_settings WHERE key = 'bag_fee_restaurant_cents'), 30) / 100.0, 2);
    END IF;
    DECLARE v_free1 NUMERIC; BEGIN
      v_free1 := public.entrega_gratis_1o_pedido(v_user_id, v_pricing.delivery_fee);
      IF v_free1 > 0 THEN
        v_pricing.delivery_fee := ROUND(v_pricing.delivery_fee - v_free1, 2);
        v_pricing.customer_total := ROUND(v_pricing.customer_total - v_free1, 2);
        v_pricing.platform_commission := ROUND(v_pricing.platform_commission - v_free1, 2);
      END IF;
    END;
    v_delivery_fee        := v_pricing.delivery_fee;
    v_service_fee         := v_pricing.service_fee;
    v_platform_commission := v_pricing.platform_commission;
    v_driver_earnings     := v_pricing.driver_earnings;
    v_bag_fee             := v_pricing.bag_fee;

    -- TAXA DE PEDIDO PEQUENO (2026-08-27). Devolve 0 se o interruptor
    -- small_order_fee_enabled estiver desligado; com a loja, igual ao create_order
    -- (parceiro nao leva taxa).
    v_small_order_fee := COALESCE(
      public.small_order_fee_calc(v_service_type, v_subtotal_server, v_restaurant_id), 0);
    v_customer_total := ROUND((v_pricing.customer_total + v_small_order_fee)::numeric, 2);
  -- <<< VERBATIM

  RETURN jsonb_build_object(
    'service_type', v_service_type, 'subtotal', v_subtotal_server,
    'delivery_fee', v_delivery_fee, 'service_fee', v_service_fee,
    'platform_commission', v_platform_commission, 'driver_earnings', v_driver_earnings,
    'bag_fee', v_bag_fee, 'small_order_fee', v_small_order_fee, 'customer_total', v_customer_total);
END;
$function$;

CREATE OR REPLACE FUNCTION public._create_order_core(p_input jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_user_id            UUID;
  v_service_type       TEXT;
  v_distance_km        NUMERIC;
  v_is_partner_store   BOOLEAN;
  v_apartment_delivery BOOLEAN;
  v_subtotal_server    NUMERIC;
  v_restaurant_id      TEXT;
  v_is_takeaway        BOOLEAN;
  v_bag_count          INTEGER := 0;
  v_pricing            RECORD;
  v_delivery_fee       NUMERIC := 0;
  v_service_fee        NUMERIC := 0;
  v_platform_commission NUMERIC := 0;
  v_driver_earnings    NUMERIC := 0;
  v_customer_total     NUMERIC := 0;
  v_partner_markup     NUMERIC := 0;
  v_bag_fee            NUMERIC := 0;
  v_small_order_fee    NUMERIC := 0;
  v_order_id           TEXT := 'prova-' || substr(md5(random()::text || clock_timestamp()::text), 1, 12);
BEGIN
  v_user_id := auth.uid();
  IF v_user_id IS NULL THEN RAISE EXCEPTION 'AUTH_REQUIRED'; END IF;
  v_service_type       := COALESCE(p_input->>'service_type', '');
  v_distance_km        := COALESCE((p_input->>'distance_km')::NUMERIC, 1);
  v_apartment_delivery := COALESCE((p_input->>'apartment_delivery')::BOOLEAN, FALSE);
  v_restaurant_id      := NULLIF(p_input->>'restaurant_id', '');
  v_is_takeaway        := (v_service_type = 'takeaway');
  v_subtotal_server    := ROUND(COALESCE((p_input->>'subtotal')::NUMERIC, 0)::numeric, 2);
  SELECT COALESCE(is_partner, FALSE) INTO v_is_partner_store FROM public.restaurants WHERE id = v_restaurant_id;
  v_is_partner_store := COALESCE(v_is_partner_store, FALSE);

  -- >>> VERBATIM (produção, _create_order_core linhas 513–553)
  IF v_is_takeaway THEN
    v_delivery_fee        := 0;
    v_service_fee         := 0;
    -- 2026-09-22: percentagens das definicoes (nunca cravadas) e markup
    -- sobre o preco de BALCAO; a comissao e o resto, para somar ao cent.
    v_driver_earnings     := 0;
    v_customer_total      := v_subtotal_server;
    v_partner_markup      := ROUND(public.partner_store_share(v_subtotal_server)
                               * COALESCE((SELECT (value::text)::NUMERIC FROM public.platform_settings
                                            WHERE key = 'partner_hidden_markup_pct'), 0.05), 2);
    v_platform_commission := ROUND(v_subtotal_server
                               - public.partner_store_share(v_subtotal_server)
                               - v_partner_markup, 2);
    v_bag_fee             := 0;
  ELSE
    SELECT * INTO v_pricing FROM public.pricing_calculate_loja(
      v_service_type, v_subtotal_server, v_distance_km,
      v_is_partner_store, v_apartment_delivery, FALSE, v_bag_count, v_restaurant_id
    );
    -- 23/11/2026 embalagem da loja só quando a app mostra a linha (como o Volta); app antiga paga o saco normal.
    IF public.e_embalagem_da_loja(v_restaurant_id::text, v_pricing.bag_fee) AND NOT public.app_mostra_embalagem(p_input) THEN
      v_pricing.customer_total := ROUND(v_pricing.customer_total - v_pricing.bag_fee
        + COALESCE((SELECT (value::text)::numeric FROM public.platform_settings WHERE key = 'bag_fee_restaurant_cents'), 30) / 100.0, 2);
      v_pricing.bag_fee := ROUND(COALESCE((SELECT (value::text)::numeric FROM public.platform_settings WHERE key = 'bag_fee_restaurant_cents'), 30) / 100.0, 2);
    END IF;
    DECLARE v_free1 NUMERIC; BEGIN
      v_free1 := public.entrega_gratis_1o_pedido(v_user_id, v_pricing.delivery_fee);
      IF v_free1 > 0 THEN
        v_pricing.delivery_fee := ROUND(v_pricing.delivery_fee - v_free1, 2);
        v_pricing.customer_total := ROUND(v_pricing.customer_total - v_free1, 2);
        v_pricing.platform_commission := ROUND(v_pricing.platform_commission - v_free1, 2);
      END IF;
    END;
    v_delivery_fee        := v_pricing.delivery_fee;
    v_service_fee         := v_pricing.service_fee;
    v_platform_commission := v_pricing.platform_commission;
    v_driver_earnings     := v_pricing.driver_earnings;
    v_customer_total      := v_pricing.customer_total;
    v_partner_markup      := v_pricing.partner_markup_hidden;
    v_bag_fee             := v_pricing.bag_fee;
  END IF;
  -- <<< VERBATIM

  -- (reduzido) taxa de pedido pequeno no total, como a produção faz a seguir.
  IF NOT v_is_takeaway THEN
    v_small_order_fee := COALESCE(public.small_order_fee_calc(v_service_type, v_subtotal_server, v_restaurant_id), 0);
    v_customer_total := ROUND(v_customer_total + v_small_order_fee, 2);
  END IF;

  INSERT INTO public.orders (id, user_id, status, service_type, subtotal, delivery_fee, service_fee,
    platform_commission, driver_earnings, customer_total, bag_fee, restaurant_id, is_test_order)
  VALUES (v_order_id, v_user_id, 'created', v_service_type, v_subtotal_server, v_delivery_fee, v_service_fee,
    v_platform_commission, v_driver_earnings, v_customer_total, v_bag_fee, v_restaurant_id,
    COALESCE((p_input->>'is_test_order')::boolean, false));

  RETURN jsonb_build_object('order_id', v_order_id, 'subtotal', v_subtotal_server,
    'delivery_fee', v_delivery_fee, 'service_fee', v_service_fee, 'platform_commission', v_platform_commission,
    'driver_earnings', v_driver_earnings, 'bag_fee', v_bag_fee, 'customer_total', v_customer_total);
END;
$function$;

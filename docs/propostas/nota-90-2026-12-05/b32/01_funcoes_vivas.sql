-- B32 · cópias VERBATIM (corpo letra a letra) das funções de preço da produção, lidas por
-- SELECT a 06/12/2026. O correr_prova.sh confere o md5(prosrc) de cada uma com o da produção.
-- O cabeçalho (argumentos, resultado, volatilidade, search_path) também é o da produção.

CREATE OR REPLACE FUNCTION public.partner_store_share(p_subtotal numeric)
RETURNS numeric LANGUAGE sql STABLE SET search_path TO 'public' AS $fn$
  SELECT ROUND(
    p_subtotal
      * (1 - COALESCE((SELECT (value::text)::NUMERIC FROM public.platform_settings
                        WHERE key = 'partner_visible_commission_pct'), 0.10))
      / (1 + COALESCE((SELECT (value::text)::NUMERIC FROM public.platform_settings
                        WHERE key = 'partner_hidden_markup_pct'), 0.05))
  , 2);
$fn$;

CREATE OR REPLACE FUNCTION public._e_farmacia_parceira(p_restaurant_id text)
RETURNS boolean LANGUAGE sql STABLE SET search_path TO 'public' AS $fn$
  SELECT EXISTS (SELECT 1 FROM public.restaurants r
                  WHERE r.id = p_restaurant_id
                    AND r.category = 'pharmacy'
                    AND COALESCE(r.is_partner, false));
$fn$;

CREATE OR REPLACE FUNCTION public.partner_store_share(p_subtotal numeric, p_restaurant_id text)
RETURNS numeric LANGUAGE sql STABLE SET search_path TO 'public' AS $fn$
  SELECT CASE
    -- 23/11/2026 farmácia com markup (Rego, AUTORIZO do Danilo 23/11 13:36): a farmácia recebe o balcão = subtotal / (1 + markup).
    WHEN public._e_farmacia_parceira(p_restaurant_id)
         AND COALESCE((SELECT r.app_markup_pct FROM public.restaurants r WHERE r.id = p_restaurant_id), 0) > 0
      THEN ROUND(p_subtotal / (1 + (SELECT r.app_markup_pct FROM public.restaurants r WHERE r.id = p_restaurant_id)), 2)
    -- 14/11/2026 farmácias: preço ao cliente = preço da Glovo e a farmácia recebe tudo (sem markup oculto).
    WHEN public._e_farmacia_parceira(p_restaurant_id)
      THEN ROUND(p_subtotal, 2)
    WHEN COALESCE((SELECT r.app_markup_pct FROM public.restaurants r WHERE r.id = p_restaurant_id), 0) > 0
      THEN ROUND(p_subtotal / (1 + (SELECT r.app_markup_pct FROM public.restaurants r WHERE r.id = p_restaurant_id)), 2)
    ELSE public.partner_store_share(p_subtotal)
  END;
$fn$;

CREATE OR REPLACE FUNCTION public.embalagem_loja_valor(p_restaurant_id text, p_subtotal numeric)
RETURNS numeric LANGUAGE sql STABLE SET search_path TO 'public', 'pg_temp' AS $fn$
  SELECT ROUND(CASE
           WHEN r.embalagem_cents IS NULL THEN NULL
           WHEN r.embalagem_escalao_cents IS NULL THEN r.embalagem_cents / 100.0
           ELSE r.embalagem_cents
                * GREATEST(1, CEIL(ROUND(COALESCE(p_subtotal, 0) * 100) / r.embalagem_escalao_cents::numeric))
                / 100.0
         END, 2)
    FROM public.restaurants r
   WHERE r.id = p_restaurant_id;
$fn$;

CREATE OR REPLACE FUNCTION public.e_embalagem_da_loja(p_restaurant_id text, p_bag_fee numeric)
RETURNS boolean LANGUAGE sql STABLE SET search_path TO 'public', 'pg_temp' AS $fn$
  SELECT COALESCE(p_bag_fee, 0) > 0 AND EXISTS (
    SELECT 1 FROM public.restaurants x
     WHERE x.id = p_restaurant_id
       AND COALESCE(x.embalagem_cents, 0) > 0
       AND ROUND(p_bag_fee * 100)::int % x.embalagem_cents = 0);
$fn$;

CREATE OR REPLACE FUNCTION public.app_mostra_embalagem(p_input jsonb)
RETURNS boolean LANGUAGE sql IMMUTABLE AS $fn$
  SELECT COALESCE(p_input->>'mostra_embalagem', '') IN ('true', '1');
$fn$;

CREATE OR REPLACE FUNCTION public.entrega_gratis_1o_pedido(p_user uuid, p_delivery_fee numeric)
RETURNS numeric LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $fn$
declare v_base numeric;
begin
  if p_user is null or coalesce(p_delivery_fee,0) <= 0 then return 0; end if;
  if not exists (select 1 from public.campanha_entrega_gratis_1o_pedido c
                  where c.user_id = p_user and now() >= c.ativada_em and now() < c.valido_ate) then return 0; end if;
  if exists (select 1 from public.orders o where o.user_id = p_user and o.status not in ('cancelled','canceled')) then return 0; end if;
  select (value::text)::numeric / 100.0 into v_base from public.platform_settings where key = 'delivery_base_fee_cents';
  v_base := coalesce(v_base, 2.5);
  if p_delivery_fee + 0.0001 < v_base then return 0; end if;
  return v_base;
end $fn$;

CREATE OR REPLACE FUNCTION public.small_order_fee_calc(p_service_type text, p_subtotal numeric, p_restaurant_id text)
RETURNS numeric LANGUAGE plpgsql STABLE SET search_path TO 'public' AS $fn$
DECLARE
  v_enabled   BOOLEAN;
  v_min_cents INTEGER;
  v_fee_cents INTEGER;
BEGIN
  SELECT COALESCE((value::text)::BOOLEAN, false) INTO v_enabled
    FROM public.platform_settings WHERE key = 'small_order_fee_enabled';
  IF COALESCE(v_enabled, false) IS NOT TRUE THEN
    RETURN 0;
  END IF;

  IF p_service_type IS NULL OR p_service_type NOT IN ('restaurant','storeShopping') THEN
    RETURN 0;
  END IF;
  IF p_subtotal IS NULL OR p_subtotal <= 0 THEN
    RETURN 0;
  END IF;

  -- 2026-09-22 (regra do Danilo): loja PARCEIRA nao leva taxa de pedido pequeno.
  -- 14/11/2026 (AUTORIZO do Danilo): as farmácias parceiras levam (min_order_cents / small_order_fee_cents,
  -- com o override por loja).
  IF p_restaurant_id IS NOT NULL AND EXISTS (
       SELECT 1 FROM public.restaurants r
        WHERE r.id = p_restaurant_id AND COALESCE(r.is_partner, false)
          AND COALESCE(r.category, '') <> 'pharmacy'
     ) THEN
    RETURN 0;
  END IF;

  SELECT (value::text)::INTEGER INTO v_min_cents
    FROM public.platform_settings WHERE key = 'min_order_cents';
  SELECT (value::text)::INTEGER INTO v_fee_cents
    FROM public.platform_settings WHERE key = 'small_order_fee_cents';

  IF p_restaurant_id IS NOT NULL THEN
    SELECT COALESCE(r.min_order_cents_override,       v_min_cents),
           COALESCE(r.small_order_fee_cents_override, v_fee_cents)
      INTO v_min_cents, v_fee_cents
      FROM public.restaurants r WHERE r.id = p_restaurant_id;
  END IF;

  IF v_min_cents IS NULL OR v_fee_cents IS NULL
     OR v_min_cents <= 0 OR v_fee_cents <= 0 THEN
    RETURN 0;
  END IF;

  IF ROUND(p_subtotal * 100)::INTEGER >= v_min_cents THEN
    RETURN 0;
  END IF;

  RETURN ROUND(v_fee_cents / 100.0, 2);
END;
$fn$;

CREATE OR REPLACE FUNCTION public.pricing_calculate(p_service_type text, p_subtotal numeric, p_distance_km numeric,
  p_is_partner_store boolean, p_apartment_delivery boolean, p_is_stacked_partner boolean, p_bag_count integer)
RETURNS TABLE(delivery_fee numeric, service_fee numeric, platform_commission numeric, driver_earnings numeric,
              customer_total numeric, partner_markup_hidden numeric, bag_fee numeric)
LANGUAGE plpgsql STABLE SET search_path TO 'public', 'extensions', 'pg_temp' AS $fn$
DECLARE
  v_settings jsonb;
  c_driver_base_pay              NUMERIC;
  c_driver_per_km                NUMERIC;
  c_partner_delivery_base        NUMERIC;
  c_partner_commission_rate      NUMERIC;
  c_partner_service_fee_rate     NUMERIC;
  c_partner_markup_hidden_rate   NUMERIC;
  c_partner_stacking_bonus       NUMERIC;
  c_non_partner_markup_rate      NUMERIC;
  c_non_partner_purchase_fee     NUMERIC;
  c_shopping_driver_bonus        NUMERIC;
  c_driver_profit_share_rate     NUMERIC;
  c_logistics_driver_base_pay    NUMERIC;
  c_logistics_driver_per_km      NUMERIC;
  c_package_base_fee             NUMERIC;
  c_package_base_distance_km     NUMERIC;
  c_package_extra_per_km         NUMERIC;
  c_package_platform_share       NUMERIC;
  c_apartment_surcharge_total    NUMERIC;
  c_apartment_driver_share       NUMERIC;
  c_apartment_platform_share     NUMERIC;
  c_restaurant_bag_fee           NUMERIC;
  c_supermarket_bag_fee_per_bag  NUMERIC;

  v_distance       NUMERIC;
  v_subtotal       NUMERIC;
  v_apt_surcharge  NUMERIC;
  v_apt_driver     NUMERIC;
  v_apt_platform   NUMERIC;
  v_extra_dist     NUMERIC;

  v_delivery_fee          NUMERIC := 0;
  v_service_fee           NUMERIC := 0;
  v_platform_commission   NUMERIC := 0;
  v_driver_earnings       NUMERIC := 0;
  v_partner_markup_hidden NUMERIC := 0;
  v_store_share           NUMERIC := 0;
  v_bag_fee               NUMERIC := 0;

  v_is_partner_order BOOLEAN;
  v_is_package       BOOLEAN;
  v_is_non_partner   BOOLEAN;
BEGIN
  SELECT jsonb_object_agg(key, value) INTO v_settings FROM platform_settings;

  c_driver_base_pay              := ((v_settings->>'driver_base_fee_cents')::NUMERIC) / 100.0;
  c_driver_per_km                := ((v_settings->>'driver_per_km_cents')::NUMERIC) / 100.0;
  c_partner_delivery_base        := ((v_settings->>'delivery_base_fee_cents')::NUMERIC) / 100.0;
  c_partner_commission_rate      := (v_settings->>'partner_visible_commission_pct')::NUMERIC;
  c_partner_service_fee_rate     := (v_settings->>'client_service_fee_pct')::NUMERIC;
  c_partner_markup_hidden_rate   := (v_settings->>'partner_hidden_markup_pct')::NUMERIC;
  c_partner_stacking_bonus       := ((v_settings->>'partner_driver_stacking_bonus_cents')::NUMERIC) / 100.0;
  c_non_partner_markup_rate      := (v_settings->>'non_partner_markup_pct')::NUMERIC;
  c_non_partner_purchase_fee     := ((COALESCE(v_settings->>'non_partner_service_fee_cents', v_settings->>'delivery_base_fee_cents'))::NUMERIC) / 100.0;
  c_shopping_driver_bonus        := ((v_settings->>'driver_surcharge_cents')::NUMERIC) / 100.0;
  c_driver_profit_share_rate     := (v_settings->>'driver_profit_share_pct')::NUMERIC;
  c_logistics_driver_base_pay    := ((v_settings->>'logistics_driver_base_cents')::NUMERIC) / 100.0;
  c_logistics_driver_per_km      := ((v_settings->>'logistics_driver_per_km_cents')::NUMERIC) / 100.0;
  c_package_base_fee             := ((v_settings->>'package_base_fee_cents')::NUMERIC) / 100.0;
  c_package_base_distance_km     := (v_settings->>'delivery_base_distance_km')::NUMERIC;
  c_package_extra_per_km         := ((v_settings->>'delivery_per_km_cents')::NUMERIC) / 100.0;
  c_package_platform_share       := ((v_settings->>'package_platform_share_cents')::NUMERIC) / 100.0;
  c_apartment_surcharge_total    := ((v_settings->>'apartment_surcharge_total_cents')::NUMERIC) / 100.0;
  c_apartment_driver_share       := ((v_settings->>'apartment_driver_share_cents')::NUMERIC) / 100.0;
  c_apartment_platform_share     := ((v_settings->>'apartment_platform_share_cents')::NUMERIC) / 100.0;
  c_restaurant_bag_fee           := ((v_settings->>'bag_fee_restaurant_cents')::NUMERIC) / 100.0;
  c_supermarket_bag_fee_per_bag  := ((v_settings->>'bag_fee_supermarket_per_bag_cents')::NUMERIC) / 100.0;

  v_distance := GREATEST(1.0, COALESCE(p_distance_km, 1.0));
  v_subtotal := GREATEST(0.0, ROUND(COALESCE(p_subtotal, 0.0), 2));

  v_apt_surcharge := CASE WHEN p_apartment_delivery THEN c_apartment_surcharge_total ELSE 0 END;
  v_apt_driver    := CASE WHEN p_apartment_delivery THEN c_apartment_driver_share    ELSE 0 END;
  v_apt_platform  := CASE WHEN p_apartment_delivery THEN c_apartment_platform_share  ELSE 0 END;

  v_is_partner_order := p_is_partner_store AND p_service_type IN ('restaurant','storeShopping');
  v_is_package       := p_service_type IN ('sendPackage','carryGroceries');
  v_is_non_partner   := NOT p_is_partner_store AND p_service_type IN ('restaurant','storeShopping');

  IF v_is_partner_order THEN
    v_extra_dist            := GREATEST(0, v_distance - c_package_base_distance_km);
    v_delivery_fee          := c_partner_delivery_base + (v_extra_dist * c_package_extra_per_km) + v_apt_surcharge;
    v_service_fee           := ROUND(v_subtotal * c_partner_service_fee_rate, 2);
    -- 2026-09-22: markup oculto sobre o preco de BALCAO (o que a loja recebe),
    -- nao sobre o preco do cliente; a comissao e o resto, para somar ao cent.
    v_store_share           := public.partner_store_share(v_subtotal);
    v_partner_markup_hidden := ROUND(v_store_share * c_partner_markup_hidden_rate, 2);
    v_platform_commission   := ROUND(v_subtotal - v_store_share - v_partner_markup_hidden, 2) + v_apt_platform;
    -- 2026-05-16 FIX: stacked = bonus ONLY (was base+km+bonus, mathematically wrong).
    IF p_is_stacked_partner THEN
      v_driver_earnings := ROUND(c_partner_stacking_bonus + v_apt_driver, 2);
    ELSE
      v_driver_earnings := ROUND(c_driver_base_pay + (c_driver_per_km * v_distance) + v_apt_driver, 2);
    END IF;

  ELSIF v_is_non_partner THEN
    v_extra_dist          := GREATEST(0, v_distance - c_package_base_distance_km);
    v_service_fee         := c_non_partner_purchase_fee;
    v_delivery_fee        := c_partner_delivery_base + (v_extra_dist * c_package_extra_per_km) + v_apt_surcharge;
    v_platform_commission := c_non_partner_purchase_fee + v_apt_platform;

    DECLARE
      v_shopping_bonus NUMERIC;
      v_driver_fixed   NUMERIC;
      v_bora_markup    NUMERIC;
      v_bora_gross     NUMERIC;
      v_bora_net       NUMERIC;
    BEGIN
      v_shopping_bonus := CASE WHEN p_service_type = 'storeShopping' THEN c_shopping_driver_bonus ELSE 0 END;
      v_driver_fixed   := ROUND(c_driver_base_pay + v_shopping_bonus + (c_driver_per_km * v_distance) + v_apt_driver, 2);
      v_bora_markup    := ROUND(v_subtotal * c_non_partner_markup_rate, 2);
      v_bora_gross     := v_bora_markup + v_delivery_fee + v_service_fee;
      v_bora_net       := GREATEST(0, v_bora_gross - v_driver_fixed);
      v_driver_earnings := ROUND(v_driver_fixed + ROUND(v_bora_net * c_driver_profit_share_rate, 2), 2);
    END;

  ELSIF v_is_package THEN
    v_extra_dist          := GREATEST(0, v_distance - c_package_base_distance_km);
    v_delivery_fee        := c_package_base_fee + (v_extra_dist * c_package_extra_per_km) + v_apt_surcharge;
    v_platform_commission := c_package_platform_share + v_apt_platform;
    v_driver_earnings     := ROUND(c_logistics_driver_base_pay + (c_logistics_driver_per_km * v_distance) + c_shopping_driver_bonus + v_apt_driver, 2);

  ELSE
    v_delivery_fee        := c_partner_delivery_base + v_apt_surcharge;
    v_platform_commission := ROUND(v_subtotal * c_partner_commission_rate, 2) + v_apt_platform;
    v_driver_earnings     := ROUND(c_driver_base_pay + (c_driver_per_km * v_distance) + v_apt_driver, 2);
  END IF;

  v_bag_fee := CASE
    WHEN p_service_type = 'restaurant' THEN c_restaurant_bag_fee
    WHEN p_service_type = 'storeShopping' THEN c_supermarket_bag_fee_per_bag * GREATEST(1, p_bag_count)
    ELSE 0
  END;

  RETURN QUERY SELECT
    ROUND(v_delivery_fee, 2),
    ROUND(v_service_fee, 2),
    ROUND(v_platform_commission, 2),
    ROUND(v_driver_earnings, 2),
    ROUND(v_subtotal + v_service_fee + v_delivery_fee + v_bag_fee, 2),
    ROUND(v_partner_markup_hidden, 2),
    ROUND(v_bag_fee, 2);
END;
$fn$;

CREATE OR REPLACE FUNCTION public.pricing_calculate_loja(p_service_type text, p_subtotal numeric, p_distance_km numeric,
  p_is_partner_store boolean, p_apartment_delivery boolean, p_is_stacked_partner boolean, p_bag_count integer,
  p_restaurant_id text)
RETURNS TABLE(delivery_fee numeric, service_fee numeric, platform_commission numeric, driver_earnings numeric,
              customer_total numeric, partner_markup_hidden numeric, bag_fee numeric)
LANGUAGE plpgsql STABLE SET search_path TO 'public', 'pg_temp' AS $fn$
DECLARE
  r RECORD;
  s jsonb;
  v_sub NUMERIC;
  v_apt NUMERIC := 0;
  v_apt_driver NUMERIC := 0;
  v_poupado NUMERIC;
  v_fixo NUMERIC;
  v_liquido NUMERIC;
  v_min_parceiro INTEGER;
  v_emb NUMERIC;
  v_markup NUMERIC;
BEGIN
  SELECT * INTO r FROM public.pricing_calculate(p_service_type, p_subtotal, p_distance_km,
    p_is_partner_store, p_apartment_delivery, p_is_stacked_partner, COALESCE(p_bag_count, 0));

  v_sub := GREATEST(0.0, ROUND(COALESCE(p_subtotal, 0.0), 2));

  IF NOT COALESCE(p_is_partner_store, false)
     AND p_service_type IN ('restaurant', 'storeShopping')
     AND p_restaurant_id IS NOT NULL
     AND EXISTS (SELECT 1 FROM public.restaurants x
                  WHERE x.id = p_restaurant_id
                    AND x.free_delivery_min_cents IS NOT NULL
                    AND NOT COALESCE(x.is_partner, false)
                    AND ROUND(v_sub * 100) >= x.free_delivery_min_cents) THEN
    SELECT jsonb_object_agg(key, value) INTO s FROM public.platform_settings;
    IF p_apartment_delivery THEN
      v_apt        := ((s->>'apartment_surcharge_total_cents')::NUMERIC) / 100.0;
      v_apt_driver := ((s->>'apartment_driver_share_cents')::NUMERIC) / 100.0;
    END IF;
    -- só a taxa base (primeiros 4 km) é grátis; km extra e suplemento de apartamento pagam-se
    v_poupado := LEAST(GREATEST(0, r.delivery_fee - COALESCE(v_apt, 0)),
                       COALESCE(((s->>'delivery_base_fee_cents')::NUMERIC) / 100.0, 0));
    v_fixo := ROUND(((s->>'driver_base_fee_cents')::NUMERIC) / 100.0
                  + CASE WHEN p_service_type = 'storeShopping'
                         THEN ((s->>'driver_surcharge_cents')::NUMERIC) / 100.0 ELSE 0 END
                  + ((s->>'driver_per_km_cents')::NUMERIC) / 100.0 * GREATEST(1.0, COALESCE(p_distance_km, 1.0))
                  + COALESCE(v_apt_driver, 0), 2);
    v_liquido := GREATEST(0, ROUND(v_sub * (s->>'non_partner_markup_pct')::NUMERIC, 2)
                           + (r.delivery_fee - v_poupado) + r.service_fee - v_fixo);
    r.driver_earnings := ROUND(v_fixo + ROUND(v_liquido * (s->>'driver_profit_share_pct')::NUMERIC, 2), 2);
    r.delivery_fee    := ROUND(r.delivery_fee - v_poupado, 2);
    r.customer_total  := ROUND(r.customer_total - v_poupado, 2);
  END IF;

  -- 28/10/2026: loja PARCEIRA com entrega grátis a partir de um valor — só a taxa base sai.
  IF COALESCE(p_is_partner_store, false)
     AND NOT COALESCE(p_is_stacked_partner, false)
     AND p_service_type IN ('restaurant', 'storeShopping')
     AND p_restaurant_id IS NOT NULL THEN
    SELECT x.free_delivery_min_cents INTO v_min_parceiro
      FROM public.restaurants x
     WHERE x.id = p_restaurant_id AND COALESCE(x.is_partner, false);
    IF v_min_parceiro IS NOT NULL AND ROUND(v_sub * 100) >= v_min_parceiro THEN
      SELECT jsonb_object_agg(key, value) INTO s FROM public.platform_settings;
      v_poupado := LEAST(GREATEST(r.delivery_fee, 0),
                         COALESCE(((s->>'delivery_base_fee_cents')::NUMERIC) / 100.0, 0));
      r.delivery_fee   := ROUND(r.delivery_fee - v_poupado, 2);
      r.customer_total := ROUND(r.customer_total - v_poupado, 2);
    END IF;
  END IF;

  -- 14/11/2026 farmácias parceiras (AUTORIZO do Danilo 13/11 e 14/11 11:44/11:48): o preço dos produtos é o da
  -- Glovo e vai todo para a farmácia (sem markup oculto nem comissão no pedido). O cliente paga subtotal + taxa
  -- de serviço (pharmacy_service_fee_fixed_cents + client_service_fee_pct do subtotal, numa linha só) + entrega
  -- (a mesma de sempre). Sem saco. A taxa de pedido pequeno soma-se à parte (small_order_fee_calc).
  IF COALESCE(p_is_partner_store, false)
     AND p_service_type IN ('restaurant', 'storeShopping')
     AND public._e_farmacia_parceira(p_restaurant_id) THEN
    SELECT jsonb_object_agg(key, value) INTO s FROM public.platform_settings;
    SELECT COALESCE(x.app_markup_pct, 0) INTO v_markup FROM public.restaurants x WHERE x.id = p_restaurant_id;
    IF v_markup > 0 THEN
      -- 23/11/2026 farmácia com markup (Rego, AUTORIZO do Danilo 23/11 13:36): o markup já vem dentro do preço
      -- do produto (balcão × (1 + markup)) e fica para a Bora; taxa de serviço = só client_service_fee_pct do
      -- subtotal (sem os 0,99 € fixos); sem saco; entrega igual; pedido pequeno à parte, como nas farmácias.
      r.service_fee := ROUND(v_sub * COALESCE((s->>'client_service_fee_pct')::NUMERIC, 0), 2);
      r.partner_markup_hidden := 0;
      r.platform_commission := ROUND(v_sub - ROUND(v_sub / (1 + v_markup), 2), 2)
                             + CASE WHEN COALESCE(p_apartment_delivery, false)
                                    THEN ROUND(COALESCE((s->>'apartment_platform_share_cents')::NUMERIC, 0) / 100.0, 2)
                                    ELSE 0 END;
    ELSE
      r.service_fee := ROUND(COALESCE((s->>'pharmacy_service_fee_fixed_cents')::NUMERIC, 0) / 100.0
                             + v_sub * COALESCE((s->>'client_service_fee_pct')::NUMERIC, 0), 2);
      r.partner_markup_hidden := 0;
      r.platform_commission := CASE WHEN COALESCE(p_apartment_delivery, false)
                                    THEN ROUND(COALESCE((s->>'apartment_platform_share_cents')::NUMERIC, 0) / 100.0, 2)
                                    ELSE 0 END;
    END IF;
    r.bag_fee := 0;
    r.customer_total := ROUND(v_sub + r.service_fee + r.delivery_fee + r.bag_fee, 2);
  END IF;

  -- 23/11/2026 embalagem da loja (AUTORIZO do Danilo 23/11 10:44): em vez do saco, o valor da loja; vai 100 % para a loja.
  IF p_service_type = 'restaurant' AND p_restaurant_id IS NOT NULL THEN
    v_emb := public.embalagem_loja_valor(p_restaurant_id, v_sub);
    IF v_emb IS NOT NULL THEN
      r.customer_total := ROUND(r.customer_total - COALESCE(r.bag_fee, 0) + v_emb, 2);
      r.bag_fee := v_emb;
    END IF;
  END IF;

  RETURN QUERY SELECT r.delivery_fee, r.service_fee, r.platform_commission, r.driver_earnings,
                      r.customer_total, r.partner_markup_hidden, r.bag_fee;
END;
$fn$;

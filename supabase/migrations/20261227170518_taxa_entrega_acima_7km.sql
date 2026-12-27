-- Taxa de entrega acima de 7 km (regra do Danilo de 24/12/2026, autorizada de novo a 27/12/2026 17:01).
-- Lojas e restaurantes, parceiros e não-parceiros. Até 7 km fica tudo igual.
-- Cada km acima de 7: o cliente paga 1,00 €; 0,70 € para o estafeta (no lugar dos 0,20 €/km e fora
-- da partilha dos 30%) e 0,30 € para a Bora. Não mexe em encomendas, Favores, limpeza, casa,
-- lavagem nem TVDE. Voltar atrás: pôr delivery_long_distance_km em 9999.
INSERT INTO public.platform_settings (key, value, category, description, is_secret) VALUES
  ('delivery_long_distance_km', '7', 'delivery', 'Entrega longe: a partir de quantos km vale o preço por km maior', false),
  ('delivery_long_per_km_cents', '100', 'delivery', 'Entrega longe: centavos que o cliente paga por cada km acima do limite', false),
  ('driver_long_per_km_cents', '70', 'drivers', 'Entrega longe: centavos do estafeta por cada km acima do limite (no lugar do valor por km normal)', false)
ON CONFLICT (key) DO NOTHING;

DO $mig$
DECLARE
  d text;
  r record;
  v_n int;
BEGIN
  FOR r IN
    SELECT * FROM (VALUES
      (1, 'pricing_calculate(text,numeric,numeric,boolean,boolean,boolean,integer)', '4bbe20d60f50d642ed109f224fe7ac25'),
      (2, 'pricing_calculate_loja(text,numeric,numeric,boolean,boolean,boolean,integer,text)', '3b6fb14206cd3ef2407a1fb41192ddd7'),
      (3, 'bora_mais_desconto_entrega(uuid,numeric,numeric,numeric,text,boolean,boolean)', 'cdccaf77ceeceb4961a463f0894d1713')
    ) t(ordem, assinatura, md5_esperado) ORDER BY ordem
  LOOP
    IF (SELECT md5(prosrc) FROM pg_proc WHERE oid = ('public.' || r.assinatura)::regprocedure) <> r.md5_esperado THEN
      RAISE EXCEPTION 'FUNCAO_MUDOU: %', r.assinatura;
    END IF;
  END LOOP;

  CREATE TEMP TABLE _troca (f text, ordem int, de text, para text, vezes int) ON COMMIT DROP;
  INSERT INTO _troca VALUES
  ('pricing_calculate(text,numeric,numeric,boolean,boolean,boolean,integer)', 1,
   '  c_supermarket_bag_fee_per_bag  NUMERIC;',
   '  c_supermarket_bag_fee_per_bag  NUMERIC;
  -- 27/12/2026: km acima do limite (entrega longe) têm preço próprio
  c_long_from_km                 NUMERIC;
  c_long_client_per_km           NUMERIC;
  c_long_driver_per_km           NUMERIC;
  v_short_km       NUMERIC;
  v_long_km        NUMERIC;', 1),
  ('pricing_calculate(text,numeric,numeric,boolean,boolean,boolean,integer)', 2,
   '  v_distance := GREATEST(1.0, COALESCE(p_distance_km, 1.0));',
   '  v_distance := GREATEST(1.0, COALESCE(p_distance_km, 1.0));
  c_long_from_km       := COALESCE((v_settings->>''delivery_long_distance_km'')::NUMERIC, 9999);
  c_long_client_per_km := COALESCE((v_settings->>''delivery_long_per_km_cents'')::NUMERIC, 0) / 100.0;
  c_long_driver_per_km := COALESCE((v_settings->>''driver_long_per_km_cents'')::NUMERIC, 0) / 100.0;
  v_short_km := LEAST(v_distance, c_long_from_km);
  v_long_km  := v_distance - v_short_km;', 1),
  ('pricing_calculate(text,numeric,numeric,boolean,boolean,boolean,integer)', 3,
   '  IF v_is_partner_order THEN
    v_extra_dist            := GREATEST(0, v_distance -',
   '  IF v_is_partner_order THEN
    v_extra_dist            := GREATEST(0, v_short_km -', 1),
  ('pricing_calculate(text,numeric,numeric,boolean,boolean,boolean,integer)', 4,
   '  ELSIF v_is_non_partner THEN
    v_extra_dist          := GREATEST(0, v_distance -',
   '  ELSIF v_is_non_partner THEN
    v_extra_dist          := GREATEST(0, v_short_km -', 1),
  ('pricing_calculate(text,numeric,numeric,boolean,boolean,boolean,integer)', 5,
   'c_partner_delivery_base + (v_extra_dist * c_package_extra_per_km) + v_apt_surcharge',
   'c_partner_delivery_base + (v_extra_dist * c_package_extra_per_km) + (v_long_km * c_long_client_per_km) + v_apt_surcharge', 2),
  ('pricing_calculate(text,numeric,numeric,boolean,boolean,boolean,integer)', 6,
   'v_driver_earnings := ROUND(c_driver_base_pay + (c_driver_per_km * v_distance)',
   'v_driver_earnings := ROUND(c_driver_base_pay + (c_driver_per_km * v_short_km) + (c_long_driver_per_km * v_long_km)', 1),
  ('pricing_calculate(text,numeric,numeric,boolean,boolean,boolean,integer)', 7,
   'v_shopping_bonus + (c_driver_per_km * v_distance)',
   'v_shopping_bonus + (c_driver_per_km * v_short_km)', 1),
  ('pricing_calculate(text,numeric,numeric,boolean,boolean,boolean,integer)', 8,
   'v_bora_markup + v_delivery_fee + v_service_fee',
   'v_bora_markup + (v_delivery_fee - v_long_km * c_long_client_per_km) + v_service_fee', 1),
  ('pricing_calculate(text,numeric,numeric,boolean,boolean,boolean,integer)', 9,
   'ROUND(v_bora_net * c_driver_profit_share_rate, 2), 2)',
   'ROUND(v_bora_net * c_driver_profit_share_rate, 2) + (c_long_driver_per_km * v_long_km), 2)', 1),
  ('pricing_calculate_loja(text,numeric,numeric,boolean,boolean,boolean,integer,text)', 1,
   '  v_modo TEXT;
BEGIN',
   '  v_modo TEXT;
  v_curto NUMERIC;
  v_longo NUMERIC;
BEGIN', 1),
  ('pricing_calculate_loja(text,numeric,numeric,boolean,boolean,boolean,integer,text)', 2,
   '    IF p_apartment_delivery THEN
      v_apt        :=',
   '    v_curto := LEAST(GREATEST(1.0, COALESCE(p_distance_km, 1.0)), COALESCE((s->>''delivery_long_distance_km'')::NUMERIC, 9999));
    v_longo := GREATEST(1.0, COALESCE(p_distance_km, 1.0)) - v_curto;
    IF p_apartment_delivery THEN
      v_apt        :=', 1),
  ('pricing_calculate_loja(text,numeric,numeric,boolean,boolean,boolean,integer,text)', 3,
   '/ 100.0 * GREATEST(1.0, COALESCE(p_distance_km, 1.0))',
   '/ 100.0 * v_curto', 1),
  ('pricing_calculate_loja(text,numeric,numeric,boolean,boolean,boolean,integer,text)', 4,
   '+ (r.delivery_fee - v_poupado) + r.service_fee - v_fixo);',
   '+ (r.delivery_fee - v_poupado - v_longo * COALESCE((s->>''delivery_long_per_km_cents'')::NUMERIC, 0) / 100.0)
                           + r.service_fee - v_fixo);', 1),
  ('pricing_calculate_loja(text,numeric,numeric,boolean,boolean,boolean,integer,text)', 5,
   '(s->>''driver_profit_share_pct'')::NUMERIC, 2), 2);',
   '(s->>''driver_profit_share_pct'')::NUMERIC, 2)
                               + v_longo * COALESCE((s->>''driver_long_per_km_cents'')::NUMERIC, 0) / 100.0, 2);', 1),
  ('bora_mais_desconto_entrega(uuid,numeric,numeric,numeric,text,boolean,boolean)', 1,
   '''delivery_per_km_cents'',
',
   '''delivery_per_km_cents'',
                 ''delivery_long_distance_km'', ''delivery_long_per_km_cents'',
', 1),
  ('bora_mais_desconto_entrega(uuid,numeric,numeric,numeric,text,boolean,boolean)', 2,
   'ROUND(GREATEST(0, GREATEST(1.0, COALESCE(p_distance_km, 1.0))
',
   'ROUND(GREATEST(0, LEAST(GREATEST(1.0, COALESCE(p_distance_km, 1.0)), COALESCE((v_s->>''delivery_long_distance_km'')::numeric, 9999))
', 1),
  ('bora_mais_desconto_entrega(uuid,numeric,numeric,numeric,text,boolean,boolean)', 3,
   'COALESCE((v_s->>''delivery_per_km_cents'')::numeric, 50) / 100.0, 2);',
   'COALESCE((v_s->>''delivery_per_km_cents'')::numeric, 50) / 100.0
                   + GREATEST(0, COALESCE(p_distance_km, 1.0) - COALESCE((v_s->>''delivery_long_distance_km'')::numeric, 9999))
                   * COALESCE((v_s->>''delivery_long_per_km_cents'')::numeric, 0) / 100.0, 2);', 1);

  FOR r IN SELECT DISTINCT f FROM _troca LOOP
    d := replace(pg_get_functiondef(('public.' || r.f)::regprocedure), E'\r', '');
    DECLARE t record; BEGIN
      FOR t IN SELECT * FROM _troca WHERE f = r.f ORDER BY ordem LOOP
        v_n := (length(d) - length(replace(d, t.de, ''))) / length(t.de);
        IF v_n <> t.vezes THEN RAISE EXCEPTION 'TROCA_FALHOU: % passo % (achou %)', r.f, t.ordem, v_n; END IF;
        d := replace(d, t.de, t.para);
      END LOOP;
    END;
    EXECUTE d;
  END LOOP;
END
$mig$;

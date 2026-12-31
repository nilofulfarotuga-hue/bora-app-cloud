-- 31/12/2026 · Danilo 16:50: "pode cobrar 1 euro e 69" (só mercados). Restaurantes e lojas sem contrato ficam a 0,99.
-- Desligar: update platform_settings set value='null' where key='market_service_fee_cents' (volta a valer non_partner_service_fee_cents).
insert into public.platform_settings(key, value, category, description, is_secret)
values ('market_service_fee_cents', '169'::jsonb, 'pricing',
 'Taxa de serviço (cents) só dos MERCADOS sem contrato (categoria supermarket). Vazio (null) = usa non_partner_service_fee_cents. Danilo 31/12/2026: 1,69 EUR.', false)
on conflict (key) do update set value = excluded.value, description = excluded.description, updated_at = now();

do $mig$
declare
  d text; ancora text := '  v_sub := GREATEST(0.0, ROUND(COALESCE(p_subtotal, 0.0), 2));'; n int;
begin
  select pg_get_functiondef(p.oid) into strict d from pg_proc p join pg_namespace s on s.oid = p.pronamespace
   where s.nspname = 'public' and p.proname = 'pricing_calculate_loja';
  if d like '%market_service_fee_cents%' then return; end if;
  n := (length(d) - length(replace(d, ancora, ''))) / length(ancora);
  if n <> 1 then raise exception 'ancora encontrada % vezes', n; end if;
  d := replace(d, ancora, ancora || $bloco$

  -- 31/12/2026: taxa de serviço própria dos mercados sem contrato. O ganho do estafeta segue a mesma
  -- fórmula do pricing_calculate (fixo + % do lucro), com a taxa nova.
  IF NOT COALESCE(p_is_partner_store, false)
     AND p_service_type IN ('restaurant', 'storeShopping')
     AND p_restaurant_id IS NOT NULL
     AND EXISTS (SELECT 1 FROM public.restaurants x
                  WHERE x.id = p_restaurant_id AND x.category = 'supermarket' AND NOT COALESCE(x.is_partner, false)) THEN
    DECLARE
      v_taxa_m NUMERIC;
      v_dif    NUMERIC;
      v_km     NUMERIC := GREATEST(1.0, COALESCE(p_distance_km, 1.0));
      v_perto  NUMERIC;
      v_fix_m  NUMERIC;
      v_bruto  NUMERIC;
      v_pct    NUMERIC;
    BEGIN
      SELECT jsonb_object_agg(key, value) INTO s FROM public.platform_settings;
      v_taxa_m := ((s->>'market_service_fee_cents')::NUMERIC) / 100.0;
      IF v_taxa_m IS NOT NULL AND v_taxa_m >= 0 AND v_taxa_m <> r.service_fee THEN
        v_dif := v_taxa_m - r.service_fee;
        v_pct := (s->>'driver_profit_share_pct')::NUMERIC;
        v_perto := v_km;
        IF v_km > COALESCE((s->>'delivery_long_distance_km')::NUMERIC, 9999) THEN
          v_perto := LEAST((s->>'delivery_long_distance_km')::NUMERIC,
                           COALESCE((s->>'delivery_long_counts_from_km')::NUMERIC, (s->>'delivery_long_distance_km')::NUMERIC));
        END IF;
        v_fix_m := ROUND(((s->>'driver_base_fee_cents')::NUMERIC) / 100.0
                 + CASE WHEN p_service_type = 'storeShopping' THEN ((s->>'driver_surcharge_cents')::NUMERIC) / 100.0 ELSE 0 END
                 + ((s->>'driver_per_km_cents')::NUMERIC) / 100.0 * v_perto
                 + CASE WHEN p_apartment_delivery THEN ((s->>'apartment_driver_share_cents')::NUMERIC) / 100.0 ELSE 0 END, 2);
        v_bruto := ROUND(v_sub * (s->>'non_partner_markup_pct')::NUMERIC, 2)
                 + (r.delivery_fee - (v_km - v_perto) * COALESCE((s->>'delivery_long_per_km_cents')::NUMERIC, 0) / 100.0)
                 + r.service_fee;
        r.driver_earnings := ROUND(r.driver_earnings
                 + ROUND(GREATEST(0, v_bruto + v_dif - v_fix_m) * v_pct, 2)
                 - ROUND(GREATEST(0, v_bruto - v_fix_m) * v_pct, 2), 2);
        r.service_fee         := ROUND(v_taxa_m, 2);
        r.platform_commission := ROUND(r.platform_commission + v_dif, 2);
        r.customer_total      := ROUND(r.customer_total + v_dif, 2);
      END IF;
    END;
  END IF;$bloco$);
  execute d;
end $mig$;

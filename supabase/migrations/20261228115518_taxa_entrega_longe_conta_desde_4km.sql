-- Entrega longe conta desde o 4.º km (Danilo, 28/12/2026 11:49; "autoriza" 11:52; "pode já mexer
-- no servidor agora" 11:53). Lojas e restaurantes. Até 7 km fica tudo igual. Se a entrega passa
-- dos 7 km, os km a 1,00 € (0,70 € estafeta, 0,30 € Bora) contam desde o 4.º km e não só desde o 7.º.
-- Ex. parceira: 10 km = 2,50 + 6 x 1,00 = 8,50 € (estafeta 3,80 + 4 x 0,20 + 6 x 0,70 = 8,80 €).
-- Voltar atrás: pôr delivery_long_counts_from_km = 7.
INSERT INTO public.platform_settings (key, value, category, description, is_secret) VALUES
  ('delivery_long_counts_from_km', '4', 'delivery', 'Entrega longe: quando passa do limite, a partir de que km se conta o preço por km maior', false)
ON CONFLICT (key) DO NOTHING;

DO $mig$
DECLARE
  d text;
  r record;
  t record;
  v_n int;
BEGIN
  FOR r IN
    SELECT * FROM (VALUES
      ('pricing_calculate(text,numeric,numeric,boolean,boolean,boolean,integer)', '7290f4ca8c205f2928c423e2d238141c'),
      ('pricing_calculate_loja(text,numeric,numeric,boolean,boolean,boolean,integer,text)', '973c44632734c1d35a219bab49205b8b'),
      ('bora_mais_desconto_entrega(uuid,numeric,numeric,numeric,text,boolean,boolean)', '7d5ba8cbbbd1035758dadc9953e8da53')
    ) x(assinatura, md5_esperado)
  LOOP
    IF (SELECT md5(prosrc) FROM pg_proc WHERE oid = ('public.' || r.assinatura)::regprocedure) <> r.md5_esperado THEN
      RAISE EXCEPTION 'FUNCAO_MUDOU: %', r.assinatura;
    END IF;
  END LOOP;

  CREATE TEMP TABLE _troca (f text, ordem int, de text, para text) ON COMMIT DROP;
  INSERT INTO _troca VALUES
  ('pricing_calculate(text,numeric,numeric,boolean,boolean,boolean,integer)', 1,
   '  v_short_km := LEAST(v_distance, c_long_from_km);',
   '  -- 28/12/2026: passou do limite → os km caros contam desde delivery_long_counts_from_km (4)
  v_short_km := CASE WHEN v_distance > c_long_from_km
                     THEN LEAST(c_long_from_km, COALESCE((v_settings->>''delivery_long_counts_from_km'')::NUMERIC, c_long_from_km))
                     ELSE v_distance END;'),
  ('pricing_calculate_loja(text,numeric,numeric,boolean,boolean,boolean,integer,text)', 1,
   '    v_curto := LEAST(GREATEST(1.0, COALESCE(p_distance_km, 1.0)), COALESCE((s->>''delivery_long_distance_km'')::NUMERIC, 9999));
    v_longo := GREATEST(1.0, COALESCE(p_distance_km, 1.0)) - v_curto;',
   '    v_curto := GREATEST(1.0, COALESCE(p_distance_km, 1.0));
    IF v_curto > COALESCE((s->>''delivery_long_distance_km'')::NUMERIC, 9999) THEN
      v_curto := LEAST((s->>''delivery_long_distance_km'')::NUMERIC,
                       COALESCE((s->>''delivery_long_counts_from_km'')::NUMERIC, (s->>''delivery_long_distance_km'')::NUMERIC));
    END IF;
    v_longo := GREATEST(1.0, COALESCE(p_distance_km, 1.0)) - v_curto;'),
  ('bora_mais_desconto_entrega(uuid,numeric,numeric,numeric,text,boolean,boolean)', 1,
   '  v_desc   numeric;
BEGIN',
   '  v_desc   numeric;
  v_dist   numeric;
  v_curto  numeric;
BEGIN'),
  ('bora_mais_desconto_entrega(uuid,numeric,numeric,numeric,text,boolean,boolean)', 2,
   '''delivery_long_per_km_cents'',
',
   '''delivery_long_per_km_cents'', ''delivery_long_counts_from_km'',
'),
  ('bora_mais_desconto_entrega(uuid,numeric,numeric,numeric,text,boolean,boolean)', 3,
   '  v_extra := ROUND(GREATEST(0, LEAST(GREATEST(1.0, COALESCE(p_distance_km, 1.0)), COALESCE((v_s->>''delivery_long_distance_km'')::numeric, 9999))
',
   '  v_dist  := GREATEST(1.0, COALESCE(p_distance_km, 1.0));
  v_curto := v_dist;
  IF v_dist > COALESCE((v_s->>''delivery_long_distance_km'')::numeric, 9999) THEN
    v_curto := LEAST((v_s->>''delivery_long_distance_km'')::numeric,
                     COALESCE((v_s->>''delivery_long_counts_from_km'')::numeric, (v_s->>''delivery_long_distance_km'')::numeric));
  END IF;
  v_extra := ROUND(GREATEST(0, v_curto
'),
  ('bora_mais_desconto_entrega(uuid,numeric,numeric,numeric,text,boolean,boolean)', 4,
   'GREATEST(0, COALESCE(p_distance_km, 1.0) - COALESCE((v_s->>''delivery_long_distance_km'')::numeric, 9999))',
   '(v_dist - v_curto)');

  FOR r IN SELECT DISTINCT f FROM _troca LOOP
    d := replace(pg_get_functiondef(('public.' || r.f)::regprocedure), E'\r', '');
    FOR t IN SELECT * FROM _troca WHERE f = r.f ORDER BY ordem LOOP
      v_n := (length(d) - length(replace(d, t.de, ''))) / length(t.de);
      IF v_n <> 1 THEN RAISE EXCEPTION 'TROCA_FALHOU: % passo % (achou %)', r.f, t.ordem, v_n; END IF;
      d := replace(d, t.de, t.para);
    END LOOP;
    EXECUTE d;
  END LOOP;
END
$mig$;

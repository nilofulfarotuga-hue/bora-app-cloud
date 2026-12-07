-- Aplicada em produção a 2026-12-07; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
CREATE OR REPLACE FUNCTION public._acerto_compra_conta(
  p_items jsonb, p_markup numeric, p_dep_falta integer, p_pesos jsonb, p_sacos integer,
  p_metodo text, p_cartao_ligado boolean)
RETURNS jsonb
LANGUAGE plpgsql IMMUTABLE
SET search_path TO 'public'
AS $$
DECLARE
  v_item   jsonb;
  v_preco  integer;
  v_app    integer;
  v_cli    integer;
  v_falta  integer := COALESCE(p_dep_falta, 0);
  v_subst  integer := 0;
  v_acresc integer := 0;
  v_added_raw integer := 0;
  v_peso   integer := 0;
  v_liq    integer;
  v_via    text;
  v_linhas jsonb := '[]'::jsonb;
  v_m      numeric := CASE WHEN p_markup IS NULL OR p_markup < 0 OR p_markup > 1 THEN 0.15 ELSE p_markup END;
BEGIN
  FOR v_item IN SELECT * FROM jsonb_array_elements(CASE WHEN jsonb_typeof(p_items) = 'array' THEN p_items ELSE '[]'::jsonb END) LOOP
    IF v_item->>'status' = 'unavailable' THEN
      v_preco := COALESCE((v_item->>'original_price_cents')::integer,0) * COALESCE((v_item->>'original_qty')::integer,1);
      v_falta := v_falta + v_preco;
      v_linhas := v_linhas || jsonb_build_object('tipo','falta','nome',v_item->>'original_name','cents',-v_preco);
    ELSIF v_item->>'status' = 'replaced' THEN
      v_preco := COALESCE((v_item->>'actual_price_cents')::integer,(v_item->>'original_price_cents')::integer,0)
               * COALESCE((v_item->>'actual_qty')::integer,(v_item->>'original_qty')::integer,1);
      v_app := COALESCE((v_item->>'original_price_cents')::integer,0) * COALESCE((v_item->>'original_qty')::integer,1);
      v_cli := ROUND(v_preco * (1 + v_m))::int;
      v_subst := v_subst + (v_cli - v_app);
      v_linhas := v_linhas || jsonb_build_object('tipo','substituido',
        'nome', COALESCE(v_item->>'original_name','') || ' → ' || COALESCE(v_item->>'actual_name',''),
        'cents', v_cli - v_app);
    ELSIF v_item->>'status' = 'added' THEN
      v_preco := COALESCE((v_item->>'actual_price_cents')::integer,0) * COALESCE((v_item->>'actual_qty')::integer,1);
      v_added_raw := v_added_raw + v_preco;
      IF v_preco > 0 THEN
        v_linhas := v_linhas || jsonb_build_object('tipo','acrescentado','nome',COALESCE(v_item->>'actual_name',v_item->>'original_name'),
          'cents', ROUND(v_preco * (1 + v_m))::int);
      END IF;
    END IF;
  END LOOP;
  v_acresc := ROUND(v_added_raw * (1 + v_m))::int;
  IF p_dep_falta > 0 THEN
    v_linhas := v_linhas || jsonb_build_object('tipo','falta','nome','Depósito Volta','cents',-p_dep_falta);
  END IF;

  SELECT v_linhas || COALESCE(jsonb_agg(jsonb_build_object('tipo','peso','nome',x->>'nome','cents',(x->>'cents')::int))
                              FILTER (WHERE COALESCE((x->>'cents')::int, 0) <> 0), '[]'::jsonb),
         COALESCE(SUM((x->>'cents')::int), 0)::int
    INTO v_linhas, v_peso
    FROM jsonb_array_elements(CASE WHEN jsonb_typeof(p_pesos) = 'array' THEN p_pesos ELSE '[]'::jsonb END) x;

  IF COALESCE(p_sacos, 0) <> 0 THEN
    v_linhas := v_linhas || jsonb_build_object('tipo','sacos','nome','Sacos','cents',p_sacos);
  END IF;

  v_liq := v_acresc + v_subst + v_peso + COALESCE(p_sacos, 0) - v_falta;
  v_via := CASE
    WHEN lower(COALESCE(p_metodo, '')) IN ('cash', 'dinheiro') THEN 'dinheiro'
    WHEN v_liq < 0 THEN 'carteira'
    WHEN v_liq > 0 AND lower(COALESCE(p_metodo, '')) IN ('card', 'stripe') AND p_cartao_ligado AND v_liq BETWEEN 50 AND 5000 THEN 'cartao_pendente'
    WHEN v_liq > 0 THEN 'bora_assume'
    ELSE 'sem_diferenca' END;

  RETURN jsonb_build_object('falta_cents', v_falta, 'substituido_cents', v_subst, 'acrescentado_cents', v_acresc,
    'peso_cents', v_peso, 'sacos_cents', COALESCE(p_sacos, 0), 'liquido_cents', v_liq, 'via', v_via, 'linhas', v_linhas);
END;
$$;

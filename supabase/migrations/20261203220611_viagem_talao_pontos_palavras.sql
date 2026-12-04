-- Viagem: nota "este talão é deste pedido?" mais clara (missão viagem-varios-pedidos-2026-12-03, Bloco 3).
-- Medido no caso real do Fuku (03/12): a linha "02 Sashimi TAKE AWAY" dava 0,25 ao sashimi e
-- 0,06 ao nigiri — certo, mas fraco. Regra nova por item: se uma palavra própria do item
-- (5+ letras, fora das genéricas) aparece numa linha do talão, conta 1; senão, a semelhança
-- nos dois sentidos. A nota do pedido é a média dos itens. Uma só conta para o estafeta
-- (viagem_talao_comparar) e para o aviso depois do robô (_viagem_talao_verificar).

CREATE OR REPLACE FUNCTION public._viagem_talao_pontos(p_items jsonb, p_linhas jsonb)
RETURNS numeric LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, extensions AS $$
  WITH linhas AS (
    SELECT public._talao_norm(COALESCE(l->>'name', l #>> '{}')) AS t
      FROM jsonb_array_elements(CASE WHEN jsonb_typeof(p_linhas) = 'array' THEN p_linhas ELSE '[]'::jsonb END) l
  ), palavras_linhas AS (
    SELECT DISTINCT w FROM linhas, regexp_split_to_table(linhas.t, '\s+') w WHERE length(w) >= 5
  ), itens AS (
    SELECT public._talao_norm(i->>'name') AS nome
      FROM jsonb_array_elements(CASE WHEN jsonb_typeof(p_items) = 'array' THEN p_items ELSE '[]'::jsonb END) i
     WHERE COALESCE(i->>'purchaseStatus', '') <> 'unavailable'
  ), nota AS (
    SELECT it.nome,
           CASE WHEN EXISTS (
                  SELECT 1 FROM regexp_split_to_table(it.nome, '\s+') w
                   WHERE length(w) >= 5
                     AND w NOT IN ('menu', 'combo', 'grande', 'medio', 'pequeno', 'normal', 'extra',
                                   'molho', 'bebida', 'unidade', 'unidades', 'away', 'takeaway')
                     AND w IN (SELECT pl.w FROM palavras_linhas pl))
                THEN 1.0
                ELSE COALESCE((SELECT max(greatest(extensions.word_similarity(it.nome, l.t),
                                                   extensions.word_similarity(l.t, it.nome)))
                                 FROM linhas l WHERE length(l.t) > 1), 0)
           END AS n
      FROM itens it
  )
  SELECT round(COALESCE(avg(n), 0)::numeric, 3) FROM nota;
$$;

CREATE OR REPLACE FUNCTION public.viagem_talao_comparar(p_order_id text, p_linhas jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_res jsonb; v_melhor jsonb; v_este jsonb;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'erro', 'auth_required'); END IF;
  IF NOT EXISTS (SELECT 1 FROM public._fila_pedidos_ativos(v_uid) f WHERE f.id = p_order_id) THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'not_your_order');
  END IF;
  SELECT COALESCE(jsonb_agg(jsonb_build_object('order_id', p.order_id, 'letra', p.letra,
           'cliente', p.cliente, 'itens_resumo', p.itens_resumo,
           'pontos', public._viagem_talao_pontos(o.items, p_linhas))
           ORDER BY public._viagem_talao_pontos(o.items, p_linhas) DESC), '[]'::jsonb)
    INTO v_res
    FROM public._viagem_pedidos(v_uid) p JOIN public.orders o ON o.id = p.order_id
   WHERE p.compra AND (NOT p.compra_feita OR p.order_id = p_order_id);
  v_melhor := v_res->0;
  SELECT e INTO v_este FROM jsonb_array_elements(v_res) e WHERE e->>'order_id' = p_order_id;
  RETURN jsonb_build_object('ok', true, 'pedidos', v_res, 'melhor', v_melhor,
    'parece_de_outro', v_melhor IS NOT NULL AND v_melhor->>'order_id' <> p_order_id
                       AND (v_melhor->>'pontos')::numeric >= 0.5
                       AND (v_melhor->>'pontos')::numeric - COALESCE((v_este->>'pontos')::numeric, 0) >= 0.25);
END $$;

REVOKE ALL ON FUNCTION public._viagem_talao_pontos(jsonb, jsonb) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.viagem_talao_comparar(text, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.viagem_talao_comparar(text, jsonb) TO authenticated;

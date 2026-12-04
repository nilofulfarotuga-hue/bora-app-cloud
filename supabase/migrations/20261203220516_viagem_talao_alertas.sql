-- Viagem: o talão lido parece de OUTRO pedido da viagem? (missão viagem-varios-pedidos-2026-12-03, Bloco 3)
-- Depois de o robô do talão (ocr-receipt) ler as linhas, compara-as com os itens dos
-- pedidos do mesmo estafeta (mesma lógica de viagem_talao_comparar). Se outro pedido
-- bate claramente melhor: alerta no painel (viagem_talao_alertas) e aviso ao estafeta.
-- Só avisa: não mexe no talão, no pedido nem em valores (corrigir é no painel).

CREATE TABLE IF NOT EXISTS public.viagem_talao_alertas (
  id          bigserial PRIMARY KEY,
  receipt_id  uuid NOT NULL,
  order_id    text NOT NULL,
  parece_de   text NOT NULL,
  driver_uid  uuid,
  pontos      jsonb NOT NULL DEFAULT '{}'::jsonb,
  resolvido_em timestamptz,
  resolvido_por uuid,
  em          timestamptz NOT NULL DEFAULT now(),
  UNIQUE (receipt_id, parece_de)
);
ALTER TABLE public.viagem_talao_alertas ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.viagem_talao_alertas FROM PUBLIC, anon, authenticated;

-- Pontuação de um conjunto de linhas lidas contra os itens de um pedido (0 a 1).
CREATE OR REPLACE FUNCTION public._viagem_talao_pontos(p_items jsonb, p_linhas jsonb)
RETURNS numeric LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, extensions AS $$
  WITH linhas AS (
    SELECT public._talao_norm(COALESCE(l->>'name', l #>> '{}')) AS t
      FROM jsonb_array_elements(CASE WHEN jsonb_typeof(p_linhas) = 'array' THEN p_linhas ELSE '[]'::jsonb END) l
  ), itens AS (
    SELECT public._talao_norm(i->>'name') AS nome
      FROM jsonb_array_elements(CASE WHEN jsonb_typeof(p_items) = 'array' THEN p_items ELSE '[]'::jsonb END) i
     WHERE COALESCE(i->>'purchaseStatus', '') <> 'unavailable'
  )
  SELECT round(COALESCE(avg(COALESCE((SELECT max(extensions.word_similarity(it.nome, l.t))
                                         FROM linhas l WHERE length(l.t) > 1), 0)), 0)::numeric, 3)
    FROM itens it;
$$;

CREATE OR REPLACE FUNCTION public._viagem_talao_verificar()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_linhas jsonb := NEW.receipt_parsed->'lines';
  o record; v_uid uuid; v_este numeric; c record; v_melhor record; v_letra text; v_letra_outro text;
BEGIN
  -- Nunca trava a gravação do talão.
  BEGIN
    IF jsonb_typeof(v_linhas) <> 'array' OR jsonb_array_length(v_linhas) = 0 THEN RETURN NEW; END IF;
    SELECT id, items, assigned_driver_id, restaurant_id INTO o FROM public.orders WHERE id = NEW.order_id;
    IF NOT FOUND THEN RETURN NEW; END IF;
    v_uid := public._estafeta_uid_de(o.assigned_driver_id);
    IF v_uid IS NULL THEN RETURN NEW; END IF;
    v_este := public._viagem_talao_pontos(o.items, v_linhas);
    -- Os outros pedidos ativos do mesmo estafeta (compras não-parceiras).
    SELECT x.id, public._viagem_talao_pontos(x.items, v_linhas) AS pontos INTO v_melhor
      FROM public.orders x
      JOIN public._fila_pedidos_ativos(v_uid) f ON f.id = x.id
     WHERE x.id <> NEW.order_id
       AND NOT COALESCE(x.is_partner_store, false)
       AND x.service_type IN ('storeShopping', 'restaurant')
     ORDER BY 2 DESC NULLS LAST LIMIT 1;
    IF v_melhor.id IS NULL OR v_melhor.pontos < 0.5 OR v_melhor.pontos - COALESCE(v_este, 0) < 0.25 THEN
      RETURN NEW;
    END IF;
    INSERT INTO public.viagem_talao_alertas (receipt_id, order_id, parece_de, driver_uid, pontos)
    VALUES (NEW.id, NEW.order_id, v_melhor.id, v_uid,
            jsonb_build_object('este', v_este, 'outro', v_melhor.pontos))
    ON CONFLICT (receipt_id, parece_de) DO NOTHING;
    SELECT letra INTO v_letra FROM public.viagem_pedidos WHERE order_id = NEW.order_id;
    SELECT letra INTO v_letra_outro FROM public.viagem_pedidos WHERE order_id = v_melhor.id;
    PERFORM public._push_in_app_notification(v_uid, 'viagem_talao',
      'Confere o talão',
      'O talão que gravaste no pedido ' || COALESCE(v_letra, '') || ' parece ser do pedido '
        || COALESCE(v_letra_outro, '') || '. O suporte vai confirmar.',
      NEW.order_id);
  EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE '_viagem_talao_verificar: %', SQLERRM;
  END;
  RETURN NEW;
END $$;

CREATE OR REPLACE TRIGGER trg_viagem_talao_verificar
  AFTER UPDATE OF receipt_parsed ON public.order_receipts_v2
  FOR EACH ROW EXECUTE FUNCTION public._viagem_talao_verificar();

-- Painel: alertas por resolver e marcar como visto.
CREATE OR REPLACE FUNCTION public.admin_viagem_talao_alertas()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public AS $$
BEGIN
  IF NOT public.is_admin() THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  RETURN COALESCE((
    SELECT jsonb_agg(jsonb_build_object(
             'id', a.id, 'receipt_id', a.receipt_id, 'order_id', a.order_id, 'parece_de', a.parece_de,
             'pontos', a.pontos, 'em', a.em,
             'letra', (SELECT letra FROM public.viagem_pedidos WHERE order_id = a.order_id),
             'letra_outro', (SELECT letra FROM public.viagem_pedidos WHERE order_id = a.parece_de),
             'cliente', (SELECT customer_name FROM public.orders WHERE id = a.order_id),
             'loja', (SELECT vendor_name FROM public.orders WHERE id = a.order_id))
           ORDER BY a.em DESC)
      FROM public.viagem_talao_alertas a WHERE a.resolvido_em IS NULL), '[]'::jsonb);
END $$;

CREATE OR REPLACE FUNCTION public.admin_viagem_talao_alerta_visto(p_id bigint)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public AS $$
BEGIN
  IF NOT public.is_admin() THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  UPDATE public.viagem_talao_alertas SET resolvido_em = now(), resolvido_por = auth.uid() WHERE id = p_id;
  RETURN jsonb_build_object('ok', true);
END $$;

REVOKE ALL ON FUNCTION public._viagem_talao_pontos(jsonb, jsonb) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.admin_viagem_talao_alertas() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_viagem_talao_alerta_visto(bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_viagem_talao_alertas() TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_viagem_talao_alerta_visto(bigint) TO authenticated;

-- 04/12/2026 (pedido do Danilo, ponto 1): o total "Pagar ao balcão" do cartão da oferta, na home do
-- estafeta, passa a somar o prémio do check-in (como a lista de compras já faz). Na oferta o estafeta
-- ainda não está atribuído, por isso esta função SÓ DE LEITURA passa a responder também ao estafeta
-- que tem a oferta (orders.current_driver_offer_id = user_id). Nada muda no que se cobra ou se paga.
CREATE OR REPLACE FUNCTION public.estafeta_premios_do_pedido(p_order_id text)
 RETURNS TABLE(produto_id text, titulo text, quantidade integer, custo_cents integer)
 LANGUAGE plpgsql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_uid  uuid := auth.uid();
  v_ok   boolean := false;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHENTICATED'; END IF;

  SELECT (o.assigned_driver_id = v_uid::text
          OR o.current_driver_offer_id = v_uid::text
          OR EXISTS (SELECT 1 FROM public.drivers d
                      WHERE d.user_id = v_uid AND d.id::text = o.assigned_driver_id))
    INTO v_ok
    FROM public.orders o
   WHERE o.id = p_order_id;

  IF NOT COALESCE(v_ok, false) AND NOT public.is_admin() THEN
    RAISE EXCEPTION 'NOT_ASSIGNED_DRIVER';
  END IF;

  RETURN QUERY
  SELECT c.produto_id, c.titulo, COALESCE(c.quantidade, 1), COALESCE(c.custo_cents, 0)
    FROM public.checkin_premios_vales c
   WHERE c.pedido_id = p_order_id
     AND c.tipo = 'produto'
     AND c.estado = 'usado'
   ORDER BY c.usado_em NULLS LAST, c.id;
END;
$function$;

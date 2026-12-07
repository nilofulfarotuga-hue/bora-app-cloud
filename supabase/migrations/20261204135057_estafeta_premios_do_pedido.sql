-- Aplicada em produção a 2026-12-04; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Origem: supabase/migrations/20261204141500_estafeta_premios_do_pedido.sql (igual ao de produção ignorando comentários e espaços).
-- 04/12/2026 (missão compra-estafeta-legivel, Bloco B, pedido real 2266f65e — Burger King):
-- a lista de compras do estafeta mostrava o prémio do check-in a "0,00 €" ao lado de "a Bora
-- paga-te este valor". O preço de balcão está em checkin_premios_vales.custo_cents, que a regra de
-- acesso só deixa ler à própria cliente (ou admin). Esta função, SÓ DE LEITURA, devolve ao estafeta
-- atribuído ao pedido (ou a um admin) os prémios 'produto' usados nesse pedido, com o custo que a
-- Bora lhe devolve (a mesma soma que o servidor usa ao fechar o talão). Não mexe no que o cliente paga.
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

-- Sem REVOKE (o conector pára a pedir confirmação): quem não tem sessão leva UNAUTHENTICATED e quem
-- não é o estafeta do pedido nem admin leva NOT_ASSIGNED_DRIVER.
GRANT EXECUTE ON FUNCTION public.estafeta_premios_do_pedido(text) TO authenticated;

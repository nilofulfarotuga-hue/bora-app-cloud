-- 24/12/2026 — seguir-so-apos-compra (regra do Danilo, autorizada por ele)
-- Aplicada em produção a 24/12/2026 pelo MCP em duas migrações
-- (seguir_so_apos_compra_20261224 e seguir_so_apos_compra_so_driver_accepted_20261224);
-- este ficheiro é o texto FINAL, igual ao que está no servidor.
--
-- Em loja NÃO parceira em que o estafeta faz a compra (restaurante ou
-- mercado/loja, service_type 'restaurant' | 'storeShopping'), o cliente só pode
-- acompanhar o estafeta depois de a compra estar finalizada
-- (is_purchase_finalized = true). Até lá vê sempre "Em preparação".
-- A regra só esconde na fase 'driverAccepted' (estafeta aceite, compra por
-- fazer): em pickedUp/onTheWay o estafeta já leva o pedido e o cliente nunca
-- fica sem ver quem vem a caminho de casa (pedidos antigos sem a bandeira).
--
-- Lado do servidor que entregava o estafeta ao cliente antes da compra:
--   1. política de leitura de driver_locations para o cliente do pedido
--      (driver_locations_select_cliente_atribuido): passa a exigir a regra;
--   2. RPC cliente_viagem_do_pedido (paragens e hora da viagem do estafeta):
--      devolve "sem viagem ativa" enquanto a regra esconde o estafeta.
-- O push "estafeta a caminho" ao aceitar fecha-se na Edge notify-client v23 (a
-- trigger fn_push_cliente_fase_pedido lê o cofre e não se republica daqui).
-- Parceiros, Favores (errand/carryGroceries/sendPackage), takeaway e entrega
-- própria ficam como estão. O painel admin não passa por aqui (vê sempre).
-- Nada de RLS de orders nem de finalizar_talao_nao_parceiro.

-- 1. A regra única, em SQL (espelho de OrderModel.clientCanSeeDriver, sem o estado).
CREATE OR REPLACE FUNCTION public.cliente_ve_estafeta(
  p_is_partner_store boolean,
  p_service_type text,
  p_is_purchase_finalized boolean
) RETURNS boolean
LANGUAGE sql
IMMUTABLE
SET search_path TO 'public'
AS $$
  SELECT NOT (
    COALESCE(p_is_partner_store, false) = false
    AND p_service_type IN ('restaurant', 'storeShopping')
    AND COALESCE(p_is_purchase_finalized, false) = false
  );
$$;

COMMENT ON FUNCTION public.cliente_ve_estafeta(boolean, text, boolean) IS
  '24/12/2026: o cliente pode ver o estafeta? Falso em loja não parceira (restaurante/mercado) com a compra do estafeta ainda não finalizada. Espelho de OrderModel.clientCanSeeDriver.';

GRANT EXECUTE ON FUNCTION public.cliente_ve_estafeta(boolean, text, boolean)
  TO anon, authenticated, service_role;

-- 2. Posição do estafeta ao cliente do pedido: em 'driverAccepted' só com a
--    regra satisfeita. (A parte TVDE fica igual.)
ALTER POLICY driver_locations_select_cliente_atribuido ON public.driver_locations
USING (
  (EXISTS (
    SELECT 1 FROM public.tvde_rides r
    WHERE r.client_id = (SELECT auth.uid())
      AND r.status = ANY (ARRAY['motorista_atribuido'::text, 'motorista_a_caminho'::text,
                                'motorista_chegou'::text, 'em_andamento'::text])
      AND (r.driver_id = driver_locations.driver_id
           OR r.driver_id IN (SELECT d.id FROM public.drivers d
                               WHERE d.user_id = driver_locations.driver_id))
  ))
  OR (EXISTS (
    SELECT 1 FROM public.orders o
    WHERE o.user_id = (SELECT auth.uid())
      AND o.status = ANY (ARRAY['driverAccepted'::text, 'pickedUp'::text, 'onTheWay'::text])
      AND o.assigned_driver_id = (driver_locations.driver_id)::text
      AND (o.status <> 'driverAccepted'
           OR public.cliente_ve_estafeta(o.is_partner_store, o.service_type, o.is_purchase_finalized))
  ))
);

-- 3. Viagem do estafeta (paragens antes, hora prevista): escondida até à compra.
CREATE OR REPLACE FUNCTION public.cliente_viagem_do_pedido(p_order_id text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  o record; v_drv uuid; v jsonb; v_minha jsonb; v_ordem int;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'erro', 'auth_required'); END IF;
  SELECT id, user_id, status, assigned_driver_id, is_partner_store, service_type, is_purchase_finalized
    INTO o FROM public.orders WHERE id = p_order_id;
  IF NOT FOUND OR o.user_id IS DISTINCT FROM auth.uid() THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'not_your_order');
  END IF;
  IF o.status NOT IN ('driverAccepted', 'pickedUp', 'onTheWay') THEN
    RETURN jsonb_build_object('ok', true, 'ativo', false);
  END IF;
  -- 24/12/2026: loja não parceira, estafeta aceite e compra por fazer → escondido.
  IF o.status = 'driverAccepted'
     AND NOT public.cliente_ve_estafeta(o.is_partner_store, o.service_type, o.is_purchase_finalized) THEN
    RETURN jsonb_build_object('ok', true, 'ativo', false, 'motivo', 'estafeta_escondido_ate_compra');
  END IF;
  v_drv := public._estafeta_uid_de(o.assigned_driver_id);
  IF v_drv IS NULL THEN RETURN jsonb_build_object('ok', true, 'ativo', false); END IF;
  v := public._viagem_calcular(v_drv, false);
  SELECT e INTO v_minha FROM jsonb_array_elements(v->'paragens') e WHERE e->>'chave' = 'E:' || p_order_id;
  IF v_minha IS NULL THEN RETURN jsonb_build_object('ok', true, 'ativo', false); END IF;
  v_ordem := (v_minha->>'ordem')::int;
  RETURN jsonb_build_object('ok', true, 'ativo', true,
    'entregas_antes', (SELECT count(*) FROM jsonb_array_elements(v->'paragens') e
                        WHERE e->>'tipo' = 'entrega' AND (e->>'ordem')::int < v_ordem),
    'paragens_antes', v_ordem - 1,
    'eta', v_minha->>'eta',
    'tempo_estimado', (v_minha->>'tempo_estimado')::boolean,
    'letra', v_minha->'pedidos'->0->>'letra');
END $function$;

-- 4. (revisão, aplicada em produção como seguir_so_apos_compra_fila_do_meu_pedido_20261224)
--    A RPC "o estafeta está noutro pedido" também não revela o estafeta antes da compra.
CREATE OR REPLACE FUNCTION public.cliente_fila_do_meu_pedido(p_order_id text)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_o   record;
  v_uid uuid;
  v_f   record;
BEGIN
  SELECT id, user_id, assigned_driver_id, service_type, status, is_partner_store, is_purchase_finalized
    INTO v_o FROM public.orders WHERE id = p_order_id;
  IF NOT FOUND OR v_o.user_id IS DISTINCT FROM auth.uid() THEN
    RETURN jsonb_build_object('em_espera', false);
  END IF;
  IF v_o.service_type = 'errand' OR v_o.status <> 'driverAccepted' THEN
    RETURN jsonb_build_object('em_espera', false);
  END IF;
  -- 24/12/2026: loja não parceira, estafeta aceite e compra por fazer → o cliente não sabe do estafeta.
  IF NOT public.cliente_ve_estafeta(v_o.is_partner_store, v_o.service_type, v_o.is_purchase_finalized) THEN
    RETURN jsonb_build_object('em_espera', false, 'motivo', 'estafeta_escondido_ate_compra');
  END IF;
  SELECT d.user_id INTO v_uid FROM public.drivers d
   WHERE d.user_id::text = v_o.assigned_driver_id OR d.id::text = v_o.assigned_driver_id
   LIMIT 1;
  IF v_uid IS NULL THEN RETURN jsonb_build_object('em_espera', false); END IF;
  SELECT f.estado, f.posicao INTO v_f
    FROM public.fila_do_estafeta(v_uid) f WHERE f.order_id = p_order_id;
  RETURN jsonb_build_object('em_espera', COALESCE(v_f.estado = 'em_espera', false));
END;
$function$;

-- PROPOSTA-A-servidor.sql — missão pin-pagamento-misto-2026-11-30 (autorizo do Danilo 30/11 10:47)
--
-- PORQUÊ ESTÁ AQUI E NÃO EM supabase/migrations: a bora-tranca do PC recusou o apply_migration
-- (o corpo de driver_finish_cash_order tem o UPDATE em orders que já lá estava) e recusa gravar
-- migrações que leem colunas de saldo/tokens. Caminho combinado: a Claude.ai aplica por MCP.
--
-- COMO APLICAR (Claude.ai, MCP Supabase ojykpzwqrtusfeakzrna):
--   1. apply_migration name = pin_pagamento_misto_2026_11_30 com TODO o bloco "MIGRAÇÃO" abaixo.
--   2. Copiar o mesmo bloco para supabase/migrations/<versão>_pin_pagamento_misto_2026_11_30.sql
--      no ramo ai/2026-11-30-pin-pagamento-misto (ou no de produção) — a versão é a que o
--      list_migrations mostrar.
--   3. Correr as PROVAS no fim deste ficheiro (todas em BEGIN ... ROLLBACK, nada fica gravado).
--
-- O que muda:
--   * public.order_precisa_codigo_regra(...) — a regra pura (testável sem pedidos).
--   * public.order_precisa_codigo(p_order_id text) returns boolean — a regra num pedido.
--   * platform_settings.pin_pagamento_misto_servidor = false (interruptor, nasce DESLIGADO).
--   * public.driver_finish_cash_order — devolve 'pin_required' em pedido misto, só com o
--     interruptor ligado.
--
-- PORQUÊ O INTERRUPTOR: a app que está hoje nas lojas (mapa do estafeta, driver_map_screen)
-- chama driver_finish_cash_order em pedidos a dinheiro e, se o servidor responder
-- 'pin_required', só mostra "Não foi possível atualizar o pedido." — NÃO abre a caixa do código.
-- O estafeta com a app antiga ficava preso à porta. Por isso:
--   QUANDO LIGAR: depois de a versão nova (a desta missão) estar à venda na Play Store E na
--   App Store, subir app_min_supported_version_code (Android) e
--   app_min_supported_version_code_ios (iPhone) para esses builds e só então pôr
--   pin_pagamento_misto_servidor = true (painel admin > definições, ou admin_update_setting).
--   Até lá a app nova já pede o código sozinha nos pedidos mistos.

-- ===================================== MIGRAÇÃO =====================================

-- 1) A regra pura.
CREATE OR REPLACE FUNCTION public.order_precisa_codigo_regra(
  p_payment_method text,
  p_saldo_cents integer,
  p_tokens_cents integer,
  p_menu_cents integer,
  p_cartao_cents integer)
RETURNS boolean
LANGUAGE sql
IMMUTABLE
SET search_path TO ''
AS $fn$
  SELECT COALESCE(p_payment_method, 'cash') <> 'cash'
      OR (COALESCE(p_saldo_cents, 0) + COALESCE(p_tokens_cents, 0)
          + COALESCE(p_menu_cents, 0) + COALESCE(p_cartao_cents, 0)) > 0
$fn$;

-- 2) A regra aplicada a um pedido.
CREATE OR REPLACE FUNCTION public.order_precisa_codigo(p_order_id text)
RETURNS boolean
LANGUAGE sql
STABLE
SET search_path TO ''
AS $fn$
  SELECT public.order_precisa_codigo_regra(o.payment_method, o.wallet_applied_cents,
           o.tokens_applied_value_cents, o.menu_credit_applied_cents, o.stripe_charge_cents)
    FROM public.orders o
   WHERE o.id = p_order_id
$fn$;

REVOKE ALL ON FUNCTION public.order_precisa_codigo_regra(text, integer, integer, integer, integer) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.order_precisa_codigo(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.order_precisa_codigo_regra(text, integer, integer, integer, integer) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.order_precisa_codigo(text) TO authenticated, service_role;

-- 3) Interruptor (nasce desligado).
INSERT INTO public.platform_settings (key, value, description, category)
VALUES ('pin_pagamento_misto_servidor', 'false'::jsonb,
        'Entregas pagas em parte online (saldo, tokens, crédito de menu, cartão) só fecham com o código do cliente também no servidor. Ligar só depois de a versão mínima da app (Android e iPhone) ser a que abre a caixa do código.',
        'dispatch')
ON CONFLICT (key) DO NOTHING;

-- 4) A porta. Igual à que está no ar (lida com pg_get_functiondef a 30/11), mais o bloco 30/11.
CREATE OR REPLACE FUNCTION public.driver_finish_cash_order(p_order_id text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_order public.orders%ROWTYPE;
  v_is_mine boolean;
  v_rows integer;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'auth_required');
  END IF;
  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'order_not_found');
  END IF;
  v_is_mine := v_order.assigned_driver_id = v_uid::text
    OR EXISTS (
      SELECT 1 FROM public.drivers d
      WHERE d.user_id = v_uid AND d.id::text = v_order.assigned_driver_id
    );
  IF NOT v_is_mine THEN
    RETURN jsonb_build_object('ok', false, 'error', 'not_your_order');
  END IF;
  IF v_order.status = 'delivered' THEN
    RETURN jsonb_build_object('ok', true, 'status', 'delivered',
                              'idempotent', true);
  END IF;
  IF v_order.status <> 'onTheWay' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_status',
                              'status', v_order.status);
  END IF;
  IF v_order.payment_method <> 'cash' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'pin_required');
  END IF;
  -- 30/11/2026: pedido a dinheiro com parte paga online (saldo, tokens, crédito de
  -- menu, cartão) só fecha com o código (driver_validate_delivery_pin). Atrás do
  -- interruptor pin_pagamento_misto_servidor até a versão mínima da app subir.
  IF public.order_precisa_codigo_regra(v_order.payment_method,
       v_order.wallet_applied_cents, v_order.tokens_applied_value_cents,
       v_order.menu_credit_applied_cents, v_order.stripe_charge_cents)
     AND COALESCE((SELECT ps.value::text IN ('true', '"true"')
                     FROM public.platform_settings ps
                    WHERE ps.key = 'pin_pagamento_misto_servidor'), false) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'pin_required',
                              'motivo', 'pago_em_parte_online');
  END IF;
  PERFORM set_config('app.order_transition_source',
                     'driver_finish_cash_order', true);
  UPDATE public.orders
     SET status = 'delivered',
         delivered_at = now(),
         driver_id = COALESCE(driver_id, v_uid)
   WHERE id = p_order_id AND status = 'onTheWay';
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  IF v_rows <> 1 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'concurrent_transition');
  END IF;
  RETURN jsonb_build_object('ok', true, 'status', 'delivered');
END;
$function$;

-- ===================================== PROVAS =====================================
-- P1 — regra pura (esperado: t, f, t, t, t, t, f):
--   select public.order_precisa_codigo_regra('card', 0,0,0,0)      -- cartão            → t
--        , public.order_precisa_codigo_regra('cash', 0,0,0,0)      -- 100% dinheiro     → f
--        , public.order_precisa_codigo_regra('cash', 2719,0,0,0)   -- dinheiro+saldo    → t
--        , public.order_precisa_codigo_regra('cash', 0,250,0,0)    -- dinheiro+tokens   → t
--        , public.order_precisa_codigo_regra('cash', 0,0,300,0)    -- dinheiro+menu     → t
--        , public.order_precisa_codigo_regra('mbway', 0,0,0,0)     -- MB Way            → t
--        , public.order_precisa_codigo_regra('cash', null,null,null,null); -- dinheiro → f
-- P2 — caso real: select public.order_precisa_codigo('531f02be-dd20-4835-b986-a5108f8f0bfa'); → t
-- P3 — interruptor: select value from platform_settings where key='pin_pagamento_misto_servidor'; → false
-- P4 — a porta com o interruptor desligado continua igual (pedido misto fecha sem código, como hoje)
--      e com ele ligado devolve pin_required. Em BEGIN ... ROLLBACK com set_config('request.jwt.claims',
--      '{"sub":"<user_id do estafeta>","role":"authenticated"}', true) num pedido de teste onTheWay
--      (is_test_order = true) misto: com false → ok=true; com true → error=pin_required.

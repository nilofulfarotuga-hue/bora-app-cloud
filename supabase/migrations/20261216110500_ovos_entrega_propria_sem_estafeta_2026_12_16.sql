-- APLICADA EM PRODUÇÃO pela Claude.ai via MCP a 16/12/2026 ~11:05 (nome ovos_entrega_propria_sem_estafeta_2026_12_16).
-- Cópia fiel para o repo (regra de ouro 5), escrita pelo Claude Code no PC na missão
-- ovos-entrega-propria-2026-12-16 a partir do que está em produção (pg_get_functiondef).
-- Cópia da versão antiga da função em public.bkp_fn_partner_auto_dispatch_ready_orders_20261216 (1 linha).
--
-- O QUE FAZ
--   1. restaurants.entrega_propria (boolean, default false): a loja entrega ela própria, nunca se chama estafeta.
--      Ligada só nos Ovos Fulfaro (restaurants.id = 'ovos-frescos-guarda').
--   2. partner_auto_dispatch_ready_orders() passa a ignorar os pedidos dessas lojas.
--      Provado: o pedido 9feddd0d (16/12 14:00, Rua dos Amores) continua em 'preparing' e não entra na chamada.

ALTER TABLE public.restaurants
  ADD COLUMN IF NOT EXISTS entrega_propria boolean NOT NULL DEFAULT false;

COMMENT ON COLUMN public.restaurants.entrega_propria IS
  'A loja entrega ela própria (ex.: Ovos Fulfaro): nenhum caminho chama estafeta; o dono marca "a caminho" e "entregue".';

UPDATE public.restaurants SET entrega_propria = true WHERE id = 'ovos-frescos-guarda';

CREATE OR REPLACE FUNCTION public.partner_auto_dispatch_ready_orders()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_min     integer;
  v_ant     integer;
  v_ant_ag  integer;
  v_ant_pr  integer;
  v_order   record;
BEGIN
  SELECT (value::text)::integer INTO v_min
    FROM public.platform_settings
   WHERE key = 'partner_auto_dispatch_after_minutes';
  v_min := COALESCE(v_min, 5);
  IF v_min <= 0 THEN RETURN; END IF;

  SELECT (value::text)::integer INTO v_ant
    FROM public.platform_settings WHERE key = 'dispatch_antecedencia_minutos';
  v_ant := GREATEST(COALESCE(v_ant, 8), 0);
  SELECT (value::text)::integer INTO v_ant_ag
    FROM public.platform_settings WHERE key = 'dispatch_antecedencia_agendado_minutos';
  v_ant_ag := GREATEST(COALESCE(v_ant_ag, 30), 0);
  -- 03/12/2026: agendado de restaurante parceiro chama 15 min antes da hora de PRONTO.
  SELECT (value::text)::integer INTO v_ant_pr
    FROM public.platform_settings WHERE key = 'dispatch_antecedencia_pronto_agendado_minutos';
  v_ant_pr := GREATEST(COALESCE(v_ant_pr, 15), 0);

  FOR v_order IN
    SELECT id
      FROM public.orders
     WHERE status = 'preparing'
       AND COALESCE(is_partner_store, false)
       AND service_type = 'restaurant'
       AND assigned_driver_id IS NULL
       AND driver_id IS NULL
       -- 16/12/2026: lojas com entrega própria (Ovos Fulfaro) nunca chamam estafeta.
       AND restaurant_id NOT IN (SELECT r.id FROM public.restaurants r WHERE r.entrega_propria)
       AND (COALESCE(payment_method, 'cash') = 'cash' OR payment_status IN ('paid', 'authorized'))
       AND now() >= CASE
             WHEN ready_at_promised IS NOT NULL
                  AND (scheduled_for IS NULL OR ready_at_promised > scheduled_for)
                  AND public._loja_nao_comida(restaurant_id)
               THEN ready_at_promised - make_interval(mins => v_ant)
             WHEN scheduled_for IS NOT NULL
                  AND NOT public._loja_nao_comida(restaurant_id)
               THEN COALESCE(public.pedido_agendado_pronto_em(id), scheduled_for)
                    - make_interval(mins => v_ant_pr)
             WHEN scheduled_for IS NOT NULL
               THEN scheduled_for - make_interval(mins => v_ant_ag)
             WHEN prep_time_minutes IS NOT NULL
               THEN COALESCE(accepted_at, status_updated_at)
                    + make_interval(mins => GREATEST(0, prep_time_minutes - v_ant))
             ELSE COALESCE(accepted_at, status_updated_at) + make_interval(mins => v_min)
           END
     ORDER BY COALESCE(accepted_at, status_updated_at)
     LIMIT 50
     FOR UPDATE SKIP LOCKED
  LOOP
    BEGIN
      PERFORM set_config('app.order_transition_source',
                         'partner_auto_dispatch_ready_orders', true);
      UPDATE public.orders SET status = 'callingDriver'
       WHERE id = v_order.id AND status = 'preparing';
    EXCEPTION WHEN OTHERS THEN
      INSERT INTO public.order_lifecycle_errors(
        order_id, component, error_message
      ) VALUES (
        v_order.id, 'partner_auto_dispatch_ready_orders', SQLERRM
      );
    END;
  END LOOP;
END;
$function$;

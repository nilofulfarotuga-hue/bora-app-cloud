-- Aplicada em produção a 2026-12-05; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Origem: supabase/migrations/20261205090000_partner_mais_tempo.sql (igual ao de produção ignorando comentários e espaços).
-- 05/12/2026 (pedido do Danilo 08:19) · APLICADA em produção pela Claude.ai a 05/12.
-- O parceiro aceitou com X minutos e vê que não chega: toca "+2 / +5 / +10 / +15 min" e o
-- estafeta é chamado mais tarde; o cliente é avisado. Nos restaurantes o despacho
-- (partner_auto_dispatch_ready_orders) conta só prep_time_minutes desde accepted_at, por isso é
-- isso que se aumenta (o despacho não muda).
CREATE OR REPLACE FUNCTION public.partner_mais_tempo(p_order_id text, p_minutos integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  o        record;
  v_base   timestamptz;
  v_min    integer;
  v_pronto timestamptz;
  v_novo   timestamptz;
  v_prep   integer;
BEGIN
  IF p_minutos IS NULL OR p_minutos < 1 OR p_minutos > 30 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'minutos_invalidos');
  END IF;
  SELECT id, restaurant_id, status::text AS status, service_type::text AS service_type,
         coalesce(is_partner_store, false) AS parceiro, scheduled_for, prep_time_minutes,
         coalesce(accepted_at, status_updated_at) AS base, ready_at_promised
    INTO o FROM public.orders WHERE id = p_order_id;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'error', 'pedido_nao_encontrado'); END IF;
  IF o.restaurant_id IS NULL OR NOT public._parceiro_pode_loja(o.restaurant_id) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
  END IF;
  IF o.service_type <> 'restaurant' OR NOT o.parceiro THEN
    RETURN jsonb_build_object('ok', false, 'error', 'so_entregas_de_parceiro');
  END IF;
  IF o.status <> 'preparing' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'estafeta_ja_chamado');
  END IF;
  IF o.scheduled_for IS NOT NULL OR public._loja_nao_comida(o.restaurant_id) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'usar_mudar_hora');
  END IF;

  SELECT (value::text)::integer INTO v_min FROM public.platform_settings
   WHERE key = 'partner_auto_dispatch_after_minutes';
  v_base   := o.base;
  v_pronto := v_base + make_interval(mins => coalesce(o.prep_time_minutes, coalesce(v_min, 5)));
  v_novo   := greatest(v_pronto, now()) + make_interval(mins => p_minutos);
  v_prep   := ceil(extract(epoch FROM (v_novo - v_base)) / 60.0)::int;
  IF v_prep > 180 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'tempo_maximo');
  END IF;

  UPDATE public.orders
     SET prep_time_minutes = v_prep,
         ready_at_promised = v_novo
   WHERE id = p_order_id AND status::text = 'preparing';

  PERFORM public._pedido_avisar_cliente(p_order_id, 'pedido_hora_mudou',
    'O restaurante precisa de mais um pouco',
    'O seu pedido fica pronto por volta das ' || to_char(v_novo AT TIME ZONE 'Europe/Lisbon', 'HH24:MI') || '.');

  INSERT INTO public.admin_audit_log (admin_id, action, entity_type, entity_id_text, details)
  VALUES (auth.uid(), 'parceiro_mais_tempo', 'orders', p_order_id,
          jsonb_build_object('mais_min', p_minutos, 'prep_antes', o.prep_time_minutes, 'prep_depois', v_prep));

  RETURN jsonb_build_object('ok', true, 'prep_time_minutes', v_prep, 'ready_at', v_novo,
    'pronto_as', to_char(v_novo AT TIME ZONE 'Europe/Lisbon', 'HH24:MI'));
END
$function$;

REVOKE ALL ON FUNCTION public.partner_mais_tempo(text, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.partner_mais_tempo(text, integer) TO authenticated;

-- 06/12/2026 — Encomendas por telefone (lojas não-parceiras, ex.: Tiago's Pizza)
-- Problema: quando um estafeta aceitava e depois cancelava, driver_cancel_order punha o
-- pedido em 'callingDriver', mas este porteiro devolvia-o a 'preparing' (achava que a
-- loja ainda estava a preparar). Como o estafeta já tinha sido chamado (libertado_em
-- preenchido), o relógio e o botão "chamar estafeta já" já não o soltavam: o pedido
-- ficava preso e não aparecia a nenhum estafeta. Casos: pedido do Vale da Estrela e
-- pedido bf480a7a (Carolina, Tiago's Pizza).
-- Correção: se o pedido já foi libertado uma vez, o porteiro deixa passar.
-- Já aplicada em produção pelo MCP (versão 20261206215530); este ficheiro regista-a no repo.

CREATE OR REPLACE FUNCTION public.fn_orders_encomenda_telefone_porteiro()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  r record; e record; v_base timestamptz;
BEGIN
  IF NEW.status IS DISTINCT FROM 'callingDriver'
     OR (TG_OP = 'UPDATE' AND OLD.status IS NOT DISTINCT FROM 'callingDriver')
     OR NEW.restaurant_id IS NULL
     OR COALESCE(current_setting('app.phone_order_release', true), '') = 'true' THEN
    RETURN NEW;
  END IF;
  SELECT order_by_phone, is_partner, dispatch_delay_minutes, phone_prep_minutes INTO r
    FROM public.restaurants WHERE id = NEW.restaurant_id;
  IF NOT FOUND OR NOT COALESCE(r.order_by_phone, false) OR COALESCE(r.is_partner, false) THEN
    RETURN NEW;
  END IF;
  IF COALESCE(NEW.payment_method, 'cash') IN ('card', 'mbway')
     AND COALESCE(NEW.payment_status, '') NOT IN ('paid', 'authorized') THEN
    RETURN NEW;
  END IF;

  SELECT * INTO e FROM public.encomendas_telefone WHERE order_id = NEW.id;
  IF FOUND THEN
    -- 06/12/2026: pedido já libertado (estafeta já chamado) e um estafeta cancelou:
    -- volta a chamar estafeta, nunca prende outra vez em "preparing".
    IF e.libertado_em IS NOT NULL THEN
      RETURN NEW;
    END IF;
    v_base := COALESCE(e.encomendado_em, NEW.created_at, now());
    IF now() >= COALESCE(public._encomenda_telefone_chama_as(NEW.id),
                         v_base + make_interval(mins => r.dispatch_delay_minutes)) THEN
      UPDATE public.encomendas_telefone SET libertado_em = now()
       WHERE order_id = NEW.id AND libertado_em IS NULL;
      RETURN NEW;
    END IF;
  ELSE
    INSERT INTO public.encomendas_telefone(order_id, restaurant_id)
    VALUES (NEW.id, NEW.restaurant_id) ON CONFLICT (order_id) DO NOTHING;
    IF TG_OP = 'UPDATE' THEN
      PERFORM public._encomenda_telefone_alertar(NEW.id, 1);
    END IF;
  END IF;

  NEW.status := 'preparing';
  NEW.prep_time_minutes := COALESCE(NEW.prep_time_minutes, r.phone_prep_minutes);
  RETURN NEW;
END $function$;

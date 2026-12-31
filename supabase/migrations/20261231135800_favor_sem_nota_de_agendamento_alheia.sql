-- Aplicada a 31/12/2026. Um Favor sem hora marcada nascia com a frase "Pedido AGENDADO para ..."
-- que sobrou do pedido anterior. Só mexe no texto da nota, nunca trava o pedido.
CREATE OR REPLACE FUNCTION public._orders_nota_agendado_alheia()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'public'
AS $function$
BEGIN
  NEW.customer_notes := NULLIF(btrim(regexp_replace(
    NEW.customer_notes,
    '(^|\n)Pedido AGENDADO para [^\n·]*, \d{2}:\d{2}–\d{2}:\d{2}( · )?', '\1', 'g'), E' \n'), '');
  RETURN NEW;
EXCEPTION WHEN OTHERS THEN
  RETURN NEW;
END;
$function$;

CREATE TRIGGER a0z_orders_nota_agendado_alheia
BEFORE INSERT ON public.orders
FOR EACH ROW
WHEN (NEW.service_type = 'errand' AND NEW.scheduled_for IS NULL
      AND NEW.customer_notes LIKE '%Pedido AGENDADO para %')
EXECUTE FUNCTION public._orders_nota_agendado_alheia();

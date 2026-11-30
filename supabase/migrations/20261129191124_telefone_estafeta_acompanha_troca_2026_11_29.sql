-- 29/11/2026 (Claude.ai): bug achado a 26/11 (pedido reatribuído ao Valdemir, o cliente continuava a ver o telefone do estafeta antigo).
-- Causa: driver_accept_offer faz driver_phone = COALESCE(driver_phone, <novo>) e ops_reassign_order não toca no telefone,
-- por isso o telefone do 1.º estafeta ficava agarrado ao pedido. Correção: sempre que o estafeta do pedido muda,
-- o telefone passa a ser o do estafeta novo. Não mexe em estado, dinheiro nem despacho.
CREATE OR REPLACE FUNCTION public.fn_orders_telefone_estafeta_acompanha()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_tel text;
begin
  if new.assigned_driver_id is not null
     and new.assigned_driver_id is distinct from old.assigned_driver_id then
    select d.phone into v_tel
      from public.drivers d
     where d.user_id::text = new.assigned_driver_id
     limit 1;
    if v_tel is not null and btrim(v_tel) <> '' then
      new.driver_phone := v_tel;
    end if;
  end if;
  return new;
exception when others then
  -- nunca partir a atualização do pedido por causa do telefone
  return new;
end;
$function$;

CREATE OR REPLACE TRIGGER trg_zz_orders_telefone_estafeta_acompanha
  BEFORE UPDATE OF assigned_driver_id ON public.orders
  FOR EACH ROW EXECUTE FUNCTION public.fn_orders_telefone_estafeta_acompanha();

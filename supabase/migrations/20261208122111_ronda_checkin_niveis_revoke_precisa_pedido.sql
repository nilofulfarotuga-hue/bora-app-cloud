-- Ronda-2h 08/12/2026: achados 25989 e 25992 da missão checkin-niveis-08-12.
-- 1) Funções internas novas deixam de ser chamáveis por clientes (um cliente com sessão
--    conseguia saber quantos pedidos outro fez). Só as funções do servidor as usam.
-- 2) _checkin_precisa_pedido (só usada no aviso de _checkin_escada_chegou) passa à regra
--    dos níveis quando checkin_niveis_pedidos.ativo = true; desligado, fica a regra antiga.
CREATE TABLE IF NOT EXISTS public.bkp_checkin_precisa_pedido_20261208 AS
  SELECT now() AS guardado_em, 'public._checkin_precisa_pedido(uuid)'::text AS funcao,
         pg_get_functiondef('public._checkin_precisa_pedido(uuid)'::regprocedure) AS definicao;
ALTER TABLE public.bkp_checkin_precisa_pedido_20261208 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.bkp_checkin_precisa_pedido_20261208 FROM anon, authenticated;

REVOKE EXECUTE ON FUNCTION public._checkin_niveis() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public._checkin_pedidos_validos(uuid) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public._checkin_pedidos_precisos(text, integer) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public._checkin_vale_elegivel(uuid, text, integer) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._checkin_precisa_pedido(p_uid uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT public._checkin_cfg_bool('checkin_marco_exige_pedido_pago', true)
     AND CASE
           WHEN coalesce((public._checkin_niveis() ->> 'ativo')::boolean, false)
             THEN public._checkin_pedidos_validos(p_uid) < (public._checkin_niveis() ->> 'pedidos_pequeno')::int
           ELSE NOT public._checkin_teve_pedido_pago(p_uid, public._checkin_cfg_int('checkin_marco_pedido_pago_dias', 30))
         END
$function$;
REVOKE EXECUTE ON FUNCTION public._checkin_precisa_pedido(uuid) FROM PUBLIC, anon, authenticated;

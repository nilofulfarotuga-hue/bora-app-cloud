-- 30/12/2026 (Danilo, 19:12): a Churrasqueira do Mileu nao quer receber do estafeta na recolha.
-- Lojas parceiras nesta lista: em pedido a dinheiro o estafeta paga 0 na loja, cobra ao cliente,
-- entrega o dinheiro a Bora no acerto semanal, e a Bora paga a loja no fecho. As outras ficam iguais.
INSERT INTO public.platform_settings(key, value, description, category)
VALUES ('partner_dinheiro_no_fecho_lojas', '["churrasqueira-do-mileu-guarda"]'::jsonb,
        'Lojas parceiras que NÃO recebem do entregador na retirada: em pedido em dinheiro o entregador só retira, cobra do cliente, e a Bora paga a loja no fechamento semanal. Lista de ids de loja.',
        (SELECT category FROM public.platform_settings WHERE key = 'partner_bag_payout_cents'))
ON CONFLICT (key) DO NOTHING;

CREATE OR REPLACE FUNCTION public._loja_recebe_no_fecho(p_restaurant_id text)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $f$
  SELECT COALESCE((SELECT s.value ? p_restaurant_id FROM public.platform_settings s
                    WHERE s.key = 'partner_dinheiro_no_fecho_lojas' AND jsonb_typeof(s.value) = 'array'), false)
$f$;
REVOKE ALL ON FUNCTION public._loja_recebe_no_fecho(text) FROM PUBLIC, anon, authenticated;

DO $m$
DECLARE d text; n text;
BEGIN
  d := pg_get_functiondef('public._orders_loja_pagamento()'::regprocedure);
  n := replace(d, $a$CASE WHEN NEW.loja_pagamento_estado = 'pagar_loja'
$a$, $a$CASE WHEN NEW.loja_pagamento_estado = 'pagar_loja'
                                  AND NOT public._loja_recebe_no_fecho(NEW.restaurant_id::text) -- 30/12/2026
$a$);
  IF n = d THEN RAISE EXCEPTION 'trecho 1 nao encontrado'; END IF;
  d := n;
  n := replace(d, $a$
       AND NEW.loja_pagar_valor > 0
$a$, $a$
       AND (NEW.loja_pagar_valor > 0 OR public._loja_recebe_no_fecho(NEW.restaurant_id::text)) -- 30/12/2026: fica gravado 0
$a$);
  IF n = d THEN RAISE EXCEPTION 'trecho 2 nao encontrado'; END IF;
  EXECUTE n;
END $m$;

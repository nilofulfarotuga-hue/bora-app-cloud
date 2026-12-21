
-- Ordem do Danilo 21/12 13:56: 1 saco automatico; o parceiro ve o valor com o saco; o estafeta nao mexe em sacos.
do $m$
declare d text; n text;
begin
  d := pg_get_functiondef('public._parceiro_fica_pedido(text)'::regprocedure);
  n := replace(d, 'o.restaurant_id::text)), 2)', 'o.restaurant_id::text))
         + CASE WHEN COALESCE(o.delivered_at, o.created_at) >= ''2026-12-21 00:00:00+00'' THEN public._saco_loja_cents(o.restaurant_id::text, o.bag_count) / 100.0 ELSE 0 END, 2)');
  if n = d then raise exception 'fica: marcador nao encontrado'; end if;
  execute n;

  d := pg_get_functiondef('public.partner_ganhos_resumo(text)'::regprocedure);
  n := replace(d, 'o.restaurant_id::text)) * 100)::int AS c', 'o.restaurant_id::text)) * 100)::int
           + CASE WHEN COALESCE(o.delivered_at, o.created_at) >= ''2026-12-21 00:00:00+00'' THEN public._saco_loja_cents(o.restaurant_id::text, o.bag_count) ELSE 0 END AS c');
  if n = d then raise exception 'ganhos: marcador nao encontrado'; end if;
  execute n;

  d := pg_get_functiondef('public._orders_loja_pagamento()'::regprocedure);
  n := replace(d, 'v_antes_recolha := true;', 'IF NEW.service_type = ''restaurant'' AND COALESCE(NEW.bag_count, 0) = 0
       AND public._saco_loja_cents(NEW.restaurant_id::text, 1) > 0 THEN
      NEW.bag_count := 1;
    END IF;
    v_antes_recolha := true;');
  if n = d then raise exception 'gatilho: marcador nao encontrado'; end if;
  execute n;
end $m$;

-- criada hoje por mim para um botao do estafeta que ja nao vai existir; nada a usa
drop function if exists public.estafeta_sacos_loja(text, integer);

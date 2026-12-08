-- 08/12/2026 — antes de abrir a reserva no cartão a todos (pedido do Danilo 12:36, "é só certificar que tá certo").
-- Achado na verificação final da Claude.ai: o gatilho guard_dispatch_requires_payment (BEFORE UPDATE OF status em orders)
-- recusa passar a 'callingDriver' um pedido de cartão que não esteja 'paid'. Com a reserva, nas lojas NÃO-parceiras o
-- finalize-order-from-intent v18 marca o pedido 'authorized' (valor reservado) e passa-o logo a 'callingDriver'; a
-- cobrança é feita quando o estafeta aceita. Sem esta troca o pedido ficava preso em 'created', sem estafeta
-- (DISPATCH_REQUIRES_PAYMENT). Não muda valores nem quem paga o quê: só deixa o reservado chamar o estafeta.
-- Mesmo molde da 20261208120000: muda só a linha do portão, pelo texto que está NO AR; a linha tem de aparecer
-- exatamente uma vez, senão rebenta e nada muda. Aplicar duas vezes não faz mal. NULL continua a ser recusado.
-- Aplicada em produção pela Claude.ai por MCP a 08/12/2026 12:40 (versão 20261208124054).
DO $migr$
DECLARE
  d text := pg_get_functiondef('public.guard_dispatch_requires_payment()'::regprocedure);
  velho text := $a$and coalesce(new.payment_status,'') <> 'paid'$a$;
  novo text := $b$and coalesce(new.payment_status,'') not in ('paid', 'authorized')$b$;
  vezes int;
BEGIN
  IF position(novo in d) > 0 THEN
    RAISE NOTICE 'guard_dispatch_requires_payment: já aceita reservado';
    RETURN;
  END IF;
  vezes := (length(d) - length(replace(d, velho, ''))) / length(velho);
  IF vezes <> 1 THEN
    RAISE EXCEPTION 'guard_dispatch_requires_payment: a linha do pagamento aparece % vezes (esperado 1); nada foi mudado', vezes;
  END IF;
  EXECUTE replace(d, velho, novo);
END
$migr$;

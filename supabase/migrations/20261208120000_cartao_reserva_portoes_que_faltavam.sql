-- 08/12/2026 — missão cartao-reserva-terminar-2026-12-08 (fluxo e2e_log cartao-reserva-08-12).
-- Pedido do Danilo, 08/12/2026 10:55: "cartão que só cobra quando a loja aceita". NÃO muda preços,
-- comissões, taxas nem valores cobrados: só deixa um pedido com o valor RESERVADO no cartão
-- (payment_status = 'authorized') andar pelos mesmos portões que um pedido pago.
--
-- Porque é preciso (achado na revisão de 08/12, antes de ligar o interruptor):
--   1. enforce_payment_before_preparing (gatilho BEFORE UPDATE em orders) recusa tirar de 'created' um
--      pedido de cartão que não esteja 'paid'. Com a reserva ligada:
--        • não-parceiro: o finalize-order-from-intent v18 marca o pedido 'authorized' e a seguir passa-o a
--          'callingDriver' → PAYMENT_NOT_CONFIRMED → o pedido ficava preso em 'created', sem estafeta;
--        • restaurante parceiro: aceitar ('created' → 'preparing') rebentava, e é aí que se cobra.
--   2. partner_sem_resposta_chamar_estafeta (regra dos 30 minutos: o Bora aceita pela loja) só pegava
--      pedidos 'paid' → um pedido reservado ficava esquecido à espera do parceiro.
--   3. partner_auto_dispatch_ready_orders, partner_mark_ready e admin_loja_marcar_pronto exigiam 'paid'.
--      Normalmente o pedido já está cobrado nesse ponto (cobra-se ao aceitar), mas se a Stripe falhar por
--      momentos o pedido fica 'authorized' até a ronda cobrar; sem isto o parceiro não conseguia marcar
--      pronto e o estafeta não era chamado. Marcar pronto / chamar o estafeta volta a disparar a cobrança
--      (gatilho trg_zz_reserva_cartao_avanca), por isso nada fica por cobrar.
--
-- Mesmo molde da 20261130202921: cada função muda pelo texto que está NO AR (pg_get_functiondef), só na
-- linha do portão; o resto fica byte a byte. A linha tem de aparecer EXATAMENTE uma vez, senão rebenta e
-- nada muda (a função no ar já não é a que se leu a 08/12: ver à mão). Aplicar duas vezes não faz mal.
-- A semântica de NULL fica igual (NOT IN com NULL = NULL, como o <> de antes).
-- Com o interruptor cartao_reserva_ligado desligado não existe nenhum pedido 'authorized', por isso esta
-- migração não muda o comportamento de ninguém.

CREATE OR REPLACE FUNCTION pg_temp._trocar_portao(p_func regprocedure, p_velho text, p_novo text)
RETURNS void
LANGUAGE plpgsql
AS $f$
DECLARE
  d text := pg_get_functiondef(p_func);
  vezes int;
BEGIN
  IF position(p_novo in d) > 0 THEN
    RAISE NOTICE '%: já aceita reservado', p_func;
    RETURN;
  END IF;
  vezes := (length(d) - length(replace(d, p_velho, ''))) / length(p_velho);
  IF vezes <> 1 THEN
    RAISE EXCEPTION '%: a linha do pagamento aparece % vezes (esperado 1); nada foi mudado', p_func, vezes;
  END IF;
  EXECUTE replace(d, p_velho, p_novo);
END
$f$;

-- 1. o gatilho que guarda a saída de 'created'
SELECT pg_temp._trocar_portao('public.enforce_payment_before_preparing()'::regprocedure,
  $a$IF NEW.payment_status <> 'paid' THEN$a$,
  $b$IF NEW.payment_status NOT IN ('paid', 'authorized') THEN$b$);

-- 2. a regra dos 30 minutos (o Bora aceita pelo restaurante parceiro que não respondeu)
SELECT pg_temp._trocar_portao('public.partner_sem_resposta_chamar_estafeta()'::regprocedure,
  $a$(coalesce(o.payment_method, 'cash') = 'cash' or o.payment_status = 'paid')$a$,
  $b$(coalesce(o.payment_method, 'cash') = 'cash' or o.payment_status in ('paid', 'authorized'))$b$);

-- 3. o despacho automático dos pedidos prontos do parceiro
SELECT pg_temp._trocar_portao('public.partner_auto_dispatch_ready_orders()'::regprocedure,
  $a$AND (COALESCE(payment_method, 'cash') = 'cash' OR payment_status = 'paid')$a$,
  $b$AND (COALESCE(payment_method, 'cash') = 'cash' OR payment_status IN ('paid', 'authorized'))$b$);

-- 4. o parceiro marca pronto
SELECT pg_temp._trocar_portao(
  (SELECT p.oid::regprocedure FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname = 'partner_mark_ready'),
  $a$AND v_order.payment_status <> 'paid' THEN$a$,
  $b$AND v_order.payment_status NOT IN ('paid', 'authorized') THEN$b$);

-- 5. o admin marca pronto pela loja
SELECT pg_temp._trocar_portao(
  (SELECT p.oid::regprocedure FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname = 'admin_loja_marcar_pronto'),
  $a$and v_order.payment_status <> 'paid' then$a$,
  $b$and v_order.payment_status not in ('paid', 'authorized') then$b$);

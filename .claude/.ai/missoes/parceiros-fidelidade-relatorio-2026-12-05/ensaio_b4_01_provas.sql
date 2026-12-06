-- Provas do B4 (dinheiro do cartão de fidelidade). Postgres de ensaio, nunca produção.
\set ON_ERROR_STOP 1
\pset format unaligned
\pset tuples_only on
-- Loja de prova limpa, cartão ligado: à 5.ª compra, um prato até 10 €.
INSERT INTO public.restaurants(id, name, user_id, is_partner) VALUES ('loja-b4', 'Loja B4', '00000000-0000-0000-0000-00000000000b', true);
INSERT INTO public.cartao_fidelidade_regras(restaurant_id, ligado, compras_necessarias, premio_tipo, premio_valor_cents)
VALUES ('loja-b4', true, 5, 'prato_ate', 1000);
CREATE FUNCTION pg_temp.premio(p_tipo text, p_valor int, p_pct int) RETURNS uuid LANGUAGE sql AS $$
  INSERT INTO public.cartao_fidelidade_premios(restaurant_id, user_id, regra, premio_texto)
  VALUES ('loja-b4', '00000000-0000-0000-0000-00000000000c',
          jsonb_build_object('premio_tipo', p_tipo, 'premio_valor_cents', p_valor, 'premio_pct', p_pct, 'compras_necessarias', 5),
          public._cartao_fidelidade_premio_texto(p_tipo, p_valor, p_pct)) RETURNING id $$;
CREATE FUNCTION pg_temp.pedido(p_id text, p_metodo text, p_total numeric, p_sub numeric, p_saldo int DEFAULT 0, p_tipo text DEFAULT 'restaurant')
RETURNS jsonb LANGUAGE sql AS $$
  SELECT public._create_order_core(jsonb_build_object('order_id', p_id, 'user_id', '00000000-0000-0000-0000-00000000000c',
    'restaurant_id', 'loja-b4', 'service_type', p_tipo, 'subtotal', p_sub, 'customer_total', p_total,
    'wallet_applied_cents', p_saldo, 'payment_method', p_metodo, 'driver_earnings', 4.00)) $$;
CREATE FUNCTION pg_temp.entregar(p_id text) RETURNS void LANGUAGE sql AS $$
  UPDATE public.orders SET status = 'delivered', delivered_at = now() WHERE id = p_id $$;
CREATE FUNCTION pg_temp.razao(p_id text) RETURNS text LANGUAGE sql AS $$
  SELECT string_agg(user_type || '/' || type || '=' || amount, ' ' ORDER BY user_type, type)
    FROM public.ledger_entries WHERE order_id::text = p_id $$;

-- 1) Interruptor desligado: nada muda (prémio fica à espera).
SELECT pg_temp.premio('prato_ate', 1000, null) IS NOT NULL;
SELECT '1 desligado: cobrar=' || (pg_temp.pedido('00000000-0000-0000-0000-0000000000a0', 'cash', 25, 20)->>'charge_total')
    || ' premios_a_espera=' || (SELECT count(*) FROM public.cartao_fidelidade_premios WHERE restaurant_id='loja-b4' AND estado='ganho');
UPDATE public.platform_settings SET value = 'true'::jsonb WHERE key = 'cartao_fidelidade_desconto_no_pagamento';

-- 2) Cartão no carrinho (quote): mostra o desconto e NÃO gasta o prémio.
SELECT set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000c', false) IS NOT NULL;
SELECT '2 quote: desconto=' || (q->>'cartao_fidelidade_desconto_cents') || ' cobrar=' || (q->>'charge_total')
    || ' premio_ainda=' || (SELECT estado FROM public.cartao_fidelidade_premios WHERE restaurant_id='loja-b4' ORDER BY ganho_em LIMIT 1)
  FROM (SELECT public.quote_order_pricing('{"restaurant_id":"loja-b4","service_type":"restaurant","subtotal":20,"customer_total":25}') q) x;
SELECT set_config('request.jwt.claim.sub', '', false) IS NOT NULL;

-- 3) Pedido COM prémio (dinheiro) e pedido IGUAL sem prémio: a conta de cada um.
SELECT '3 com premio: ' || (pg_temp.pedido('00000000-0000-0000-0000-0000000000a1', 'cash', 25, 20)::text);
SELECT '3 sem premio: ' || (pg_temp.pedido('00000000-0000-0000-0000-0000000000a2', 'cash', 25, 20)::text);
SELECT '3 premio: estado=' || estado || ' desconto=' || desconto_cents || ' pedido=' || right(usado_no_order_id, 2)
  FROM public.cartao_fidelidade_premios WHERE restaurant_id='loja-b4' AND usado_no_order_id IS NOT NULL;
SELECT pg_temp.entregar('00000000-0000-0000-0000-0000000000a1'), pg_temp.entregar('00000000-0000-0000-0000-0000000000a2');
SELECT '3 razao com: ' || pg_temp.razao('00000000-0000-0000-0000-0000000000a1');
SELECT '3 razao sem: ' || pg_temp.razao('00000000-0000-0000-0000-0000000000a2');
-- A conta por pessoa: cliente paga o dinheiro à porta; estafeta fica com o ganho; a loja recebe a parte
-- dela + a linha do cartão; a Bora fica com o que o cliente pagou menos estafeta menos loja.
SELECT '3 ' || o.id_curto || ': cliente_paga=' || o.cliente || ' estafeta_ganha=' || o.estafeta
    || ' loja_recebe=' || o.loja || ' bora_fica=' || (o.cliente - o.estafeta - o.loja)
  FROM (SELECT right(o.id, 2) id_curto, o.cash_total_due cliente, o.driver_earnings estafeta,
               (SELECT SUM(amount) FROM public.ledger_entries le WHERE le.order_id::text = o.id AND le.user_type = 'restaurant') loja
          FROM public.orders o WHERE o.id IN ('00000000-0000-0000-0000-0000000000a1','00000000-0000-0000-0000-0000000000a2')) o
 ORDER BY 1;
-- O estafeta: recebeu menos 10 € à porta e deve menos 10 € à Bora (cash_adjustment), ganho igual.

-- 4) O acerto semanal da loja (função REAL de produção remendada): menos 10 €, linha própria.
SELECT '4 acerto: pedidos=' || (s->>'total_orders') || ' parte_loja=' || (s->>'partner_share')
    || ' cartao=' || (s->>'cartao_fidelidade_total') || ' liquido=' || (s->>'net_balance')
    || ' comissao=' || (s->>'commission_total')
  FROM (SELECT public.compute_partner_weekly_settlement('loja-b4', now(), true) s) x;
SELECT '4 persistido: cartao=' || cartao_fidelidade_total || ' liquido=' || net_balance FROM public.partner_weekly_settlements WHERE partner_id = 'loja-b4';

-- 5) Uso único: o prémio já foi gasto; outro pedido não leva desconto.
SELECT '5 outro pedido: credito=' || (pg_temp.pedido('00000000-0000-0000-0000-0000000000a3', 'card', 25, 20)->>'menu_credit_applied_cents');
DO $$ DECLARE v uuid := pg_temp.premio('prato_ate', 1000, null); BEGIN
  UPDATE public.cartao_fidelidade_premios SET usado_no_order_id = '00000000-0000-0000-0000-0000000000a1' WHERE id = v;
  RAISE EXCEPTION 'devia recusar';
EXCEPTION WHEN unique_violation THEN RAISE NOTICE '5 dois premios no mesmo pedido: recusado OK'; END $$;

-- 6) Nunca acima do total: prémio de 10 € num pedido de 6 € com 5 € de produtos → 5 €; com saldo
--    a cobrir tudo → 0 e o prémio fica para a próxima. (O prémio da prova 5 foi desfeito com o bloco.)
SELECT pg_temp.premio('prato_ate', 1000, null) IS NOT NULL;
SELECT '6 pequeno: ' || (pg_temp.pedido('00000000-0000-0000-0000-0000000000a4', 'card', 6, 5)::text);
SELECT pg_temp.premio('prato_ate', 1000, null) IS NOT NULL;
SELECT '6 saldo cobre tudo: ' || (pg_temp.pedido('00000000-0000-0000-0000-0000000000a5', 'card', 25, 20, 2500)::text)
    || ' premio=' || (SELECT estado FROM public.cartao_fidelidade_premios WHERE restaurant_id='loja-b4' AND estado='ganho' LIMIT 1);

-- 7) Percentagem: 20 % de 20 € de produtos = 4 €. Ir buscar (takeaway) fica de fora.
UPDATE public.cartao_fidelidade_premios SET estado = 'anulado' WHERE restaurant_id='loja-b4' AND estado='ganho';
SELECT pg_temp.premio('desconto_pct', null, 20) IS NOT NULL;
SELECT '7 ir buscar: credito=' || (pg_temp.pedido('00000000-0000-0000-0000-0000000000a6', 'card', 20, 20, 0, 'takeaway')->>'menu_credit_applied_cents');
SELECT '7 percentagem: ' || (pg_temp.pedido('00000000-0000-0000-0000-0000000000a7', 'card', 25, 20)::text);

-- 8) Cancelado: o prémio volta a ficar à espera.
UPDATE public.orders SET status = 'cancelled' WHERE id = '00000000-0000-0000-0000-0000000000a7';
SELECT '8 cancelado: premio=' || estado || ' pedido=' || COALESCE(usado_no_order_id, '-')
  FROM public.cartao_fidelidade_premios WHERE restaurant_id='loja-b4' AND regra->>'premio_tipo' = 'desconto_pct';

-- 9) O remendo é idempotente (2.ª vez não muda nada) e a loja/cliente veem o prémio no pedido.
SELECT '9 loja ve no pedido: ' || public.cartao_fidelidade_premio_do_pedido('00000000-0000-0000-0000-0000000000a1')::text
  FROM (SELECT set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000b', false)) x;
SELECT '9 cliente ve no pedido: ' || (public.cartao_fidelidade_premio_do_pedido('00000000-0000-0000-0000-0000000000a1')->>'desconto_cents')
  FROM (SELECT set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000c', false)) x;
SELECT '9 progresso: ' || public.cartao_fidelidade_progresso('loja-b4')::text;
SELECT set_config('request.jwt.claim.sub', '', false) IS NOT NULL;
SET ROLE anon;
DO $$ BEGIN PERFORM public.cartao_fidelidade_usar_no_pedido('00000000-0000-0000-0000-00000000000c', 'loja-b4', 'x', 100, 100);
  RAISE EXCEPTION 'devia recusar'; EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE '9 anon nao gasta premios OK'; END $$;
RESET ROLE;
SET ROLE authenticated;
DO $$ BEGIN PERFORM public.cartao_fidelidade_usar_no_pedido('00000000-0000-0000-0000-00000000000c', 'loja-b4', 'x', 100, 100);
  RAISE EXCEPTION 'devia recusar'; EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE '9 cliente nao gasta premios direto OK'; END $$;
RESET ROLE;

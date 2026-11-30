-- Provas das migrações da missão cancelar-escolha-reserva-2026-11-30 (base de brincar local).
-- Cada bloco rebenta com a frase do que falhou; no fim escreve "TODAS AS PROVAS PASSARAM".
\set ON_ERROR_STOP on

-- ── B1: o texto do aviso diz o destino certo ────────────────────────────────────────────────────────
DO $$
DECLARE t text;
BEGIN
  t := public._texto_destino_reembolso('card', 'paid', 'carteira', 0, 23.10, 0, 'client');
  IF t <> 'O reembolso fica no teu saldo Bora, já disponível.' THEN RAISE EXCEPTION 'saldo: %', t; END IF;
  t := public._texto_destino_reembolso('card', 'paid', 'meio', 0, 23.10, 0, 'client');
  IF t <> 'O reembolso volta ao teu cartão em 5 a 10 dias úteis.' THEN RAISE EXCEPTION 'cartão: %', t; END IF;
  t := public._texto_destino_reembolso('mbway', 'paid', 'meio', 0, 23.10, 0, 'admin');
  IF t <> 'O reembolso volta ao teu MB Way, normalmente na hora.' THEN RAISE EXCEPTION 'mbway: %', t; END IF;
  -- o erro que o robô disse à Isabel ("MB Way demora 5 a 10 dias") não pode voltar
  IF t LIKE '%dias%' THEN RAISE EXCEPTION 'MB Way não demora dias: %', t; END IF;
  t := public._texto_destino_reembolso('card', 'authorized', NULL, 0, 23.10, 0, 'client');
  IF t NOT LIKE 'O valor estava só reservado no teu cartão%não pagaste nada.' THEN RAISE EXCEPTION 'reservado: %', t; END IF;
  t := public._texto_destino_reembolso('card', 'authorized', NULL, 0, 23.10, 500, 'client');
  IF t NOT LIKE '%O saldo Bora que usaste volta ao teu saldo.' THEN RAISE EXCEPTION 'reservado com saldo: %', t; END IF;
  t := public._texto_destino_reembolso('cash', 'pending', NULL, 0, 10, 0, 'client');
  IF t <> 'Não te foi cobrado nada.' THEN RAISE EXCEPTION 'dinheiro: %', t; END IF;
  t := public._texto_destino_reembolso('mbway', 'pending', NULL, 0, 10, 0, 'client');
  IF t <> 'Não te foi cobrado nada.' THEN RAISE EXCEPTION 'mbway por pagar: %', t; END IF;
  t := public._texto_destino_reembolso('card', 'paid', 'meio', 10, 10, 0, 'client');
  IF t <> 'Nesta fase do pedido já não há reembolso.' THEN RAISE EXCEPTION 'taxa total: %', t; END IF;
  -- sistema cancela (regra de 07/10): volta ao meio, sem escolha
  t := public._texto_destino_reembolso('card', 'paid', NULL, 0, 10, 300, 'system');
  IF t <> 'O reembolso volta ao teu cartão em 5 a 10 dias úteis. A parte paga com saldo volta ao teu saldo Bora.' THEN
    RAISE EXCEPTION 'sistema: %', t; END IF;
  -- cliente cancelou por uma função que ainda não grava a escolha: não se afirma um destino
  t := public._texto_destino_reembolso('card', 'paid', NULL, 0, 10, 0, NULL);
  IF t <> 'O reembolso segue para o destino que escolheste ao cancelar.' THEN RAISE EXCEPTION 'sem escolha gravada: %', t; END IF;
  RAISE NOTICE 'PROVA 1 OK — texto do destino (11 casos)';
END $$;

-- ── B1: o gatilho escreve o aviso com o destino, e a demonstração continua sem aviso ─────────────────
DO $$
DECLARE u uuid := gen_random_uuid(); b text;
BEGIN
  INSERT INTO public.orders (id, user_id, status, payment_status, payment_method, customer_total)
  VALUES ('def452f4-isabel', u, 'callingDriver', 'paid', 'card', 23.10);
  UPDATE public.orders SET refund_destino = 'carteira' WHERE id = 'def452f4-isabel';
  UPDATE public.orders SET status = 'cancelled', cancellation_initiator = 'admin' WHERE id = 'def452f4-isabel';
  SELECT body INTO b FROM public.in_app_notifications WHERE related_id = 'def452f4-isabel';
  IF b IS DISTINCT FROM 'O teu pedido def452f4 foi cancelado. O reembolso fica no teu saldo Bora, já disponível.' THEN
    RAISE EXCEPTION 'aviso com destino: %', b; END IF;
  IF b LIKE '%se aplicável%' THEN RAISE EXCEPTION 'a frase antiga ainda aparece'; END IF;

  INSERT INTO public.orders (id, user_id, status, payment_status, payment_method, is_test_order)
  VALUES ('demo-1', u, 'preparing', 'paid', 'card', true);
  UPDATE public.orders SET status = 'cancelled', cancel_reason = 'Demonstracao concluida' WHERE id = 'demo-1';
  IF EXISTS (SELECT 1 FROM public.in_app_notifications WHERE related_id = 'demo-1') THEN
    RAISE EXCEPTION 'a demonstração não devia mandar aviso'; END IF;

  BEGIN
    UPDATE public.orders SET refund_destino = 'banco' WHERE id = 'def452f4-isabel';
    RAISE EXCEPTION 'devia recusar um destino desconhecido';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  RAISE NOTICE 'PROVA 2 OK — aviso de cancelamento com o destino; demonstração sem aviso; destino só carteira/meio';
END $$;

-- ── B1: alerta de cancelamento parado mais de 10 minutos ────────────────────────────────────────────
DO $$
DECLARE n integer; s text;
BEGIN
  INSERT INTO public.support_pending_actions (action_type, action_payload, proposed_at) VALUES
    ('CANCEL_PRE_PURCHASE', '{"order_id":"def452f4-isabel","reason":"client_request","refund_destination":"carteira"}', now() - interval '65 minutes'),
    ('CANCEL_PRE_PURCHASE', '{"order_id":"recente-0001"}', now() - interval '3 minutes'),
    ('UPDATE_DELIVERY_INSTRUCTIONS', '{"order_id":"outro-000001"}', now() - interval '2 hours');
  INSERT INTO public.support_pending_actions (action_type, action_payload, proposed_at, status) VALUES
    ('CANCEL_PRE_PURCHASE', '{"order_id":"ja-aprovado"}', now() - interval '2 hours', 'executed');
  n := public._cron_alerta_cancelamento_por_aprovar();
  IF n <> 1 THEN RAISE EXCEPTION 'devia avisar 1, avisou %', n; END IF;
  SELECT summary INTO s FROM public.avisos_admin WHERE event_type = 'suporte_cancelamento_por_aprovar';
  IF s NOT LIKE 'Cancelamento à espera de aprovação há 65 min · pedido #def452f4.%saldo Bora.' THEN
    RAISE EXCEPTION 'texto do alerta: %', s; END IF;
  -- segunda volta: não repete o aviso
  n := public._cron_alerta_cancelamento_por_aprovar();
  IF n <> 0 THEN RAISE EXCEPTION 'repetiu o aviso (%).', n; END IF;
  -- 0 minutos = desligado
  UPDATE public.platform_settings SET value = '0' WHERE key = 'suporte_cancelamento_alerta_minutos';
  UPDATE public.support_pending_actions SET alerta_atraso_em = NULL;
  IF public._cron_alerta_cancelamento_por_aprovar() <> 0 THEN RAISE EXCEPTION '0 minutos devia desligar'; END IF;
  UPDATE public.platform_settings SET value = '10' WHERE key = 'suporte_cancelamento_alerta_minutos';
  IF NOT EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'suporte-cancelamento-por-aprovar' AND schedule = '*/2 * * * *') THEN
    RAISE EXCEPTION 'tarefa agendada em falta'; END IF;
  RAISE NOTICE 'PROVA 3 OK — alerta dos 10 minutos: avisa uma vez, só cancelamentos por aprovar';
END $$;

-- ── B2: interruptor nasce desligado ─────────────────────────────────────────────────────────────────
DO $$
BEGIN
  IF (SELECT value #>> '{}' FROM public.platform_settings WHERE key = 'cartao_reserva_ligado') <> 'false' THEN
    RAISE EXCEPTION 'o interruptor tem de nascer desligado'; END IF;
  IF (SELECT value #>> '{}' FROM public.platform_settings WHERE key = 'cartao_reserva_servicos') <> 'restaurant,storeShopping' THEN
    RAISE EXCEPTION 'lista de serviços errada'; END IF;
  RAISE NOTICE 'PROVA 4 OK — cartao_reserva_ligado = false';
END $$;

-- ── B2: o gatilho chama a função certa quando o pedido reservado avança ou morre ────────────────────
DO $$
DECLARE c integer;
  FUNCTION_URL constant text := 'https://exemplo.invalid/functions/v1/capturar-reserva-pedido';
BEGIN
  DELETE FROM net.pedidos;
  -- mercado reservado: a chamar estafeta não cobra; estafeta aceita → cobrar
  INSERT INTO public.orders (id, status, payment_status, payment_method, payment_intent_id, service_type, is_partner_store, reserva_cents)
  VALUES ('r-mercado', 'created', 'authorized', 'card', 'pi_1', 'storeShopping', false, 2310);
  UPDATE public.orders SET status = 'callingDriver' WHERE id = 'r-mercado';
  IF EXISTS (SELECT 1 FROM net.pedidos) THEN RAISE EXCEPTION 'a chamar estafeta não devia cobrar'; END IF;
  UPDATE public.orders SET status = 'driverAccepted' WHERE id = 'r-mercado';
  SELECT count(*) INTO c FROM net.pedidos WHERE url = FUNCTION_URL AND body = '{"acao":"capturar","order_id":"r-mercado"}'
     AND headers->>'Authorization' = 'Bearer chave-de-brincar';
  IF c <> 1 THEN RAISE EXCEPTION 'estafeta aceitou: devia pedir 1 cobrança, pediu %', c; END IF;

  -- restaurante parceiro reservado: aceitar (preparing) → cobrar
  DELETE FROM net.pedidos;
  INSERT INTO public.orders (id, status, payment_status, payment_method, payment_intent_id, service_type, is_partner_store, reserva_cents)
  VALUES ('r-parceiro', 'created', 'authorized', 'card', 'pi_2', 'restaurant', true, 1500);
  UPDATE public.orders SET status = 'preparing' WHERE id = 'r-parceiro';
  IF (SELECT count(*) FROM net.pedidos WHERE body = '{"acao":"capturar","order_id":"r-parceiro"}') <> 1 THEN
    RAISE EXCEPTION 'parceiro aceitou: devia cobrar'; END IF;

  -- mercado em preparing (não parceiro) não cobra
  DELETE FROM net.pedidos;
  INSERT INTO public.orders (id, status, payment_status, payment_method, payment_intent_id, service_type, is_partner_store, reserva_cents)
  VALUES ('r-mercado2', 'created', 'authorized', 'card', 'pi_3', 'storeShopping', false, 900);
  UPDATE public.orders SET status = 'preparing' WHERE id = 'r-mercado2';
  IF EXISTS (SELECT 1 FROM net.pedidos) THEN RAISE EXCEPTION 'mercado em preparing não devia cobrar'; END IF;

  -- cancelar reservado → libertar (mesmo que outra função já tenha mudado o payment_status)
  UPDATE public.orders SET status = 'cancelled' WHERE id = 'r-mercado2';
  IF (SELECT count(*) FROM net.pedidos WHERE body = '{"acao":"libertar","order_id":"r-mercado2"}') <> 1 THEN
    RAISE EXCEPTION 'cancelado: devia libertar'; END IF;
  DELETE FROM net.pedidos;
  INSERT INTO public.orders (id, status, payment_status, payment_method, payment_intent_id, service_type, reserva_cents)
  VALUES ('r-mercado3', 'callingDriver', 'cancelled_no_charge', 'card', 'pi_4', 'storeShopping', 700);
  UPDATE public.orders SET status = 'cancelled' WHERE id = 'r-mercado3';
  IF (SELECT count(*) FROM net.pedidos WHERE body = '{"acao":"libertar","order_id":"r-mercado3"}') <> 1 THEN
    RAISE EXCEPTION 'reserva por tratar com outro payment_status: devia libertar'; END IF;

  -- pedido pago normal (sem reserva): o gatilho não faz nada
  DELETE FROM net.pedidos;
  INSERT INTO public.orders (id, status, payment_status, payment_method, payment_intent_id, service_type)
  VALUES ('normal-1', 'callingDriver', 'paid', 'card', 'pi_5', 'storeShopping');
  UPDATE public.orders SET status = 'driverAccepted' WHERE id = 'normal-1';
  UPDATE public.orders SET status = 'cancelled' WHERE id = 'normal-1';
  IF EXISTS (SELECT 1 FROM net.pedidos) THEN RAISE EXCEPTION 'pedido pago normal não devia chamar nada'; END IF;
  RAISE NOTICE 'PROVA 5 OK — gatilho: cobra quando avança, liberta quando morre, não toca em pedidos normais';
END $$;

-- ── B2: sem o segredo no cofre, a mudança de estado do pedido não rebenta e fica registada ──────────
DO $$
BEGIN
  DELETE FROM vault.decrypted_secrets WHERE name = 'service_role_key';
  INSERT INTO public.orders (id, status, payment_status, payment_method, payment_intent_id, service_type, reserva_cents)
  VALUES ('r-sem-chave', 'callingDriver', 'authorized', 'card', 'pi_6', 'storeShopping', 500);
  UPDATE public.orders SET status = 'driverAccepted' WHERE id = 'r-sem-chave';
  IF (SELECT status FROM public.orders WHERE id = 'r-sem-chave') <> 'driverAccepted' THEN
    RAISE EXCEPTION 'o pedido devia ter avançado na mesma'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.e2e_log WHERE fluxo = 'reserva_cartao' AND passo = 'r-sem-chave' AND estado = 'erro') THEN
    RAISE EXCEPTION 'a falha devia ficar em e2e_log'; END IF;
  INSERT INTO vault.decrypted_secrets VALUES ('service_role_key', 'chave-de-brincar');
  RAISE NOTICE 'PROVA 6 OK — falha a chamar a função não trava o pedido e fica em e2e_log';
END $$;

-- ── B2: a ronda só chama quando há reservas por tratar ──────────────────────────────────────────────
DO $$
DECLARE v bigint;
BEGIN
  DELETE FROM net.pedidos;
  v := public._cron_reserva_cartao_varrer();
  IF v IS NULL OR (SELECT count(*) FROM net.pedidos WHERE body = '{"acao":"varrer"}') <> 1 THEN
    RAISE EXCEPTION 'com reservas por tratar devia chamar a ronda'; END IF;
  UPDATE public.orders SET payment_status = 'paid', reserva_capturada_em = now() WHERE reserva_cents > 0;
  DELETE FROM net.pedidos;
  v := public._cron_reserva_cartao_varrer();
  IF v IS NOT NULL OR EXISTS (SELECT 1 FROM net.pedidos) THEN RAISE EXCEPTION 'sem reservas não devia chamar nada'; END IF;
  IF NOT EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'reserva-cartao-varrer' AND schedule = '*/2 * * * *') THEN
    RAISE EXCEPTION 'tarefa agendada da ronda em falta'; END IF;
  RAISE NOTICE 'PROVA 7 OK — ronda de 2 em 2 minutos só trabalha quando há reservas';
END $$;

-- ── B2: os dois portões aceitam o reservado, e só essa linha mudou ──────────────────────────────────
DO $$
DECLARE d text;
BEGIN
  d := pg_get_functiondef('public.agendados_nao_parceiros_despachar()'::regprocedure);
  IF position($x$payment_status in ('paid', 'authorized')$x$ in d) = 0 THEN RAISE EXCEPTION 'agendados: não aceita reservado'; END IF;
  IF position($x$payment_status = 'paid'$x$ in d) > 0 THEN RAISE EXCEPTION 'agendados: ficou a linha antiga'; END IF;
  d := pg_get_functiondef('public.fn_orders_encomenda_telefone_porteiro()'::regprocedure);
  IF position($x$NOT IN ('paid', 'authorized')$x$ in d) = 0 THEN RAISE EXCEPTION 'porteiro: não aceita reservado'; END IF;
  RAISE NOTICE 'PROVA 8 OK — portões dos pedidos marcados e das lojas por telefone aceitam o reservado';
END $$;

-- ── funções novas fechadas a quem não é o servidor ──────────────────────────────────────────────────
DO $$
DECLARE f text;
BEGIN
  FOREACH f IN ARRAY ARRAY[
    'public._texto_destino_reembolso(text, text, text, numeric, numeric, integer, text)',
    'public._cron_alerta_cancelamento_por_aprovar()',
    'public._reserva_cartao_chamar(text, text)',
    'public._cron_reserva_cartao_varrer()'] LOOP
    IF has_function_privilege('anon', f, 'EXECUTE') OR has_function_privilege('authenticated', f, 'EXECUTE') THEN
      RAISE EXCEPTION 'função aberta a anon/authenticated: %', f; END IF;
    IF NOT has_function_privilege('service_role', f, 'EXECUTE') THEN RAISE EXCEPTION 'servidor sem acesso a %', f; END IF;
  END LOOP;
  RAISE NOTICE 'PROVA 9 OK — funções novas fechadas a anon e authenticated';
END $$;

SELECT 'TODAS AS PROVAS PASSARAM' AS resultado;

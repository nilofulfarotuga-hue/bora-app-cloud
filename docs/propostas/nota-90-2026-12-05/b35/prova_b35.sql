-- B35 · Entrega de vizinhos · prova em ROLLBACK (base local prova_b35, nunca produção).
-- Contas feitas à mão em DINHEIRO.md; aqui cada conta é conferida com RAISE EXCEPTION 'FALHOU …'.
-- Revisão 07/12/2026: checkout só por morada GUARDADA + limite (S14), tetos do dia/mês e de pares
-- por cliente por dia (S12, S13). Cada par usa clientes novos (máximo 1 par por cliente por dia).
-- Moradas (Guarda): loja em 40.5373,-7.2676. Distâncias pela estrada = linha reta × 1,3.
--   M1 40.5400,-7.2676 · M2 40.5420,-7.2676 (222 m em reta de M1 = 289 m pela estrada)
--   M3 40.5430,-7.2676 (333 m em reta de M1 = 433 m pela estrada: longe demais)
\set ON_ERROR_STOP 1
BEGIN;
SET CONSTRAINTS ALL IMMEDIATE;  -- o acerto do saldo (gatilho deferido) corre já, para se ler aqui

CREATE FUNCTION pg_temp.ok(c boolean, msg text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF c IS NOT TRUE THEN RAISE EXCEPTION 'FALHOU: %', msg; END IF;
  RAISE NOTICE 'ok  %', msg;
END $$;
CREATE FUNCTION pg_temp.saldo(u uuid) RETURNS int LANGUAGE sql AS
$$ SELECT coalesce((SELECT free_balance_cents FROM public.client_wallets WHERE user_id = u), 0) $$;
CREATE FUNCTION pg_temp.como(u text) RETURNS void LANGUAGE sql AS
$$ SELECT set_config('request.jwt.claim.sub', u, true) $$;

INSERT INTO auth.users (id) VALUES
 ('c0000000-0000-0000-0000-000000000001'),('c0000000-0000-0000-0000-000000000002'),
 ('c0000000-0000-0000-0000-000000000003'),('c0000000-0000-0000-0000-000000000004'),
 ('c0000000-0000-0000-0000-000000000005'),('c0000000-0000-0000-0000-000000000006'),
 ('c0000000-0000-0000-0000-000000000007'),('c0000000-0000-0000-0000-000000000008'),
 ('c0000000-0000-0000-0000-000000000009'),('c0000000-0000-0000-0000-000000000010'),
 ('c0000000-0000-0000-0000-000000000011'),('c0000000-0000-0000-0000-000000000012'),
 ('c0000000-0000-0000-0000-000000000013'),('c0000000-0000-0000-0000-000000000014'),
 ('c0000000-0000-0000-0000-000000000015'),('c0000000-0000-0000-0000-000000000016'),
 ('c0000000-0000-0000-0000-000000000017'),('c0000000-0000-0000-0000-000000000018'),
 ('a0000000-0000-0000-0000-00000000000a');
-- Moradas guardadas (o checkout só pergunta por uma destas, nunca por coordenadas soltas).
INSERT INTO public.client_addresses (id, user_id, lat, lng) VALUES
 ('ad000000-0000-0000-0000-000000000001','c0000000-0000-0000-0000-000000000001',40.5400,-7.2676),
 ('ad000000-0000-0000-0000-000000000002','c0000000-0000-0000-0000-000000000002',40.5420,-7.2676),
 ('ad000000-0000-0000-0000-000000000006','c0000000-0000-0000-0000-000000000006',40.5430,-7.2676),
 ('ad000000-0000-0000-0000-000000000071','c0000000-0000-0000-0000-000000000007',40.5420,-7.2676),
 ('ad000000-0000-0000-0000-000000000072','c0000000-0000-0000-0000-000000000007',40.5421,-7.2676),
 ('ad000000-0000-0000-0000-000000000073','c0000000-0000-0000-0000-000000000007',40.5422,-7.2676),
 ('ad000000-0000-0000-0000-000000000074','c0000000-0000-0000-0000-000000000007',40.5423,-7.2676);
INSERT INTO public.restaurants VALUES ('loja-1','Loja Um'),('loja-2','Loja Dois'),('loja-3','Loja Três');
-- d1/d2 = user_id dos estafetas (a app vê tudo pelo user_id)

-- ---------------------------------------------------------------------------
-- S0 · DESLIGADO (como nasce): nada muda.
-- ---------------------------------------------------------------------------
DO $$ BEGIN
  PERFORM pg_temp.ok((SELECT value FROM platform_settings WHERE key='feature_entrega_vizinhos') = 'false'::jsonb,
    'S0 interruptor nasce desligado');
  INSERT INTO orders (id,user_id,status,service_type,restaurant_id,delivery_fee,driver_earnings,dropoff_lat,dropoff_lng,created_at)
  VALUES ('A0','c0000000-0000-0000-0000-000000000001','preparing','restaurant','loja-1',2.50,3.80,40.5400,-7.2676, now()-interval '3 min'),
         ('B0','c0000000-0000-0000-0000-000000000002','preparing','restaurant','loja-1',2.50,3.80,40.5420,-7.2676, now());
  PERFORM pg_temp.ok((SELECT count(*) FROM vizinhos_pares) = 0, 'S0 desligado: nenhum par');
  PERFORM pg_temp.como('c0000000-0000-0000-0000-000000000002');
  PERFORM pg_temp.ok(vizinhos_oferta_checkout('loja-1','ad000000-0000-0000-0000-000000000002','restaurant')->>'elegivel' = 'false',
    'S0 desligado: checkout não oferece');
  PERFORM pg_temp.ok(vizinhos_desconto_checkout_cents('loja-1',40.5420,-7.2676,'c0000000-0000-0000-0000-000000000002','restaurant',250) = 0,
    'S0 desligado: desconto 0');
  UPDATE orders SET status='cancelled' WHERE id IN ('A0','B0');
END $$;

-- Painel: quem não é admin não liga; o admin liga (fica na auditoria).
DO $$ DECLARE r jsonb; BEGIN
  PERFORM pg_temp.como('c0000000-0000-0000-0000-000000000001');
  PERFORM pg_temp.ok(admin_vizinhos_configurar(true, null)->>'error' = 'so_admin', 'painel: cliente não consegue ligar');
  PERFORM pg_temp.ok(admin_vizinhos_painel(7)->>'error' = 'so_admin', 'painel: cliente não lê o painel');
  PERFORM pg_temp.como('a0000000-0000-0000-0000-00000000000a');
  PERFORM set_config('prova.admin','1',true);
  r := admin_vizinhos_configurar(null, '{"raio_estrada_m": 5000}'::jsonb);
  PERFORM pg_temp.ok(r->>'error' = 'config_invalida', 'painel: raio de 5 km recusado');
  r := admin_vizinhos_configurar(true, null);
  PERFORM pg_temp.ok((r->>'ligado')::boolean, 'painel: admin liga');
  PERFORM pg_temp.ok((SELECT count(*) FROM admin_audit_log WHERE action='entrega_vizinhos_configurar') = 1,
    'painel: a mudança aceite ficou na auditoria (a recusada não muda nada)');
  PERFORM set_config('prova.admin','',true);
END $$;

-- ---------------------------------------------------------------------------
-- S1 · JUNTOS, sem o encaixe do checkout (B pagou a taxa toda): 2,50 € + 2,50 €.
--      Conta: cada um paga round(250/2)=125; devolve-se 250-125 = 125 a cada um.
-- ---------------------------------------------------------------------------
DO $$ DECLARE r jsonb; BEGIN
  INSERT INTO orders (id,user_id,status,service_type,restaurant_id,delivery_fee,driver_earnings,final_total,dropoff_lat,dropoff_lng,created_at)
  VALUES ('A1','c0000000-0000-0000-0000-000000000001','preparing','restaurant','loja-1',2.50,3.80,14.50,40.5400,-7.2676, now()-interval '6 min');
  -- O 2.º cliente vê a oferta no checkout, sem nada do vizinho.
  PERFORM pg_temp.como('c0000000-0000-0000-0000-000000000002');
  SET LOCAL ROLE authenticated;
  r := vizinhos_oferta_checkout('loja-1','ad000000-0000-0000-0000-000000000002','restaurant');
  RESET ROLE;
  PERFORM pg_temp.ok((r->>'elegivel')::boolean, 'S1 checkout do 2.º: entra na entrega de vizinhos');
  PERFORM pg_temp.ok((SELECT array_agg(k ORDER BY k) FROM jsonb_object_keys(r) k) = ARRAY['elegivel','ligado','ok','parte_que_pagas'],
    'S1 checkout não devolve nada do vizinho (só elegivel/ligado/ok/parte_que_pagas)');
  PERFORM pg_temp.ok(r::text NOT LIKE '%A1%' AND r::text NOT LIKE '%c0000000-0000-0000-0000-000000000001%' AND r::text NOT LIKE '%40.54%',
    'S1 checkout sem id, cliente ou morada do vizinho');
  PERFORM pg_temp.ok(vizinhos_desconto_checkout_cents('loja-1',40.5420,-7.2676,'c0000000-0000-0000-0000-000000000002','restaurant',250) = 125,
    'S1 desconto do checkout seria 1,25 €');
  -- Cliente não lê a tabela dos pares.
  SET LOCAL ROLE authenticated;
  BEGIN
    PERFORM count(*) FROM vizinhos_pares;
    RESET ROLE;
    PERFORM pg_temp.ok(false, 'S1 cliente não pode ler vizinhos_pares');
  EXCEPTION WHEN insufficient_privilege THEN
    RESET ROLE;
    PERFORM pg_temp.ok(true, 'S1 cliente não pode ler vizinhos_pares (permission denied)');
  END;
  INSERT INTO orders (id,user_id,status,service_type,restaurant_id,delivery_fee,driver_earnings,final_total,dropoff_lat,dropoff_lng,created_at)
  VALUES ('B1','c0000000-0000-0000-0000-000000000002','preparing','restaurant','loja-1',2.50,3.80,12.00,40.5420,-7.2676, now());
  PERFORM pg_temp.ok((SELECT count(*) FROM vizinhos_pares WHERE pedido_a='A1' AND pedido_b='B1' AND estado='proposto') = 1,
    'S1 par A1+B1 formado');
  PERFORM pg_temp.ok((SELECT distancia_estrada_m FROM vizinhos_pares WHERE pedido_a='A1') BETWEEN 280 AND 300,
    'S1 distância pela estrada ~289 m (<400)');
  -- A fica pronto, o estafeta d1 aceita.
  UPDATE orders SET status='callingDriver' WHERE id='A1';
  PERFORM pg_temp.ok((SELECT preassigned_driver_id FROM orders WHERE id='A1') IS NULL, 'S1 A1 sem reserva (ninguém aceitou ainda o outro)');
  UPDATE orders SET status='driverAccepted', assigned_driver_id='d1', driver_assigned_at=now() WHERE id='A1';
  -- B fica pronto à mesma hora: a oferta vai primeiro a d1.
  UPDATE orders SET status='callingDriver' WHERE id='B1';
  PERFORM pg_temp.ok((SELECT preassigned_driver_id FROM orders WHERE id='B1') = 'd1', 'S1 B1 reservado para o estafeta de A1');
  PERFORM pg_temp.ok((SELECT current_driver_offer_id FROM orders WHERE id='B1') = 'd1', 'S1 oferta de B1 vai primeiro a d1');
  PERFORM pg_temp.ok((SELECT preassigned_by FROM orders WHERE id='B1') = 'entrega_vizinhos', 'S1 reserva marcada como entrega_vizinhos');
  UPDATE orders SET status='driverAccepted', assigned_driver_id='d1', driver_assigned_at=now() WHERE id='B1';
  UPDATE orders SET status='pickedUp' WHERE id='A1';
  PERFORM pg_temp.ok((SELECT estado FROM vizinhos_pares WHERE pedido_a='A1') = 'proposto', 'S1 só um saiu: ainda não devolve');
  PERFORM pg_temp.ok(pg_temp.saldo('c0000000-0000-0000-0000-000000000001') = 0, 'S1 carteira de c1 ainda 0');
  UPDATE orders SET status='pickedUp' WHERE id='B1';
  PERFORM pg_temp.ok((SELECT estado FROM vizinhos_pares WHERE pedido_a='A1') = 'juntos', 'S1 saíram juntos');
  PERFORM pg_temp.ok(pg_temp.saldo('c0000000-0000-0000-0000-000000000001') = 125, 'S1 c1 recebe 1,25 € na carteira');
  PERFORM pg_temp.ok(pg_temp.saldo('c0000000-0000-0000-0000-000000000002') = 125, 'S1 c2 recebe 1,25 € na carteira');
  PERFORM pg_temp.ok((SELECT devolvido_a_cents + devolvido_b_cents FROM vizinhos_pares WHERE pedido_a='A1') = 250,
    'S1 custo para o Bora 2,50 € (1,25 + 1,25)');
  PERFORM pg_temp.ok((SELECT count(*) FROM wallet_transactions WHERE kind='adjustment'
                       AND idempotency_key LIKE 'vizinhos:%' AND related_order_id IN ('A1','B1')) = 2,
    'S1 duas linhas na carteira, kind adjustment, chave vizinhos:<par>:<pedido>');
  PERFORM pg_temp.ok((SELECT sum(driver_earnings) FROM orders WHERE id IN ('A1','B1')) = 7.60,
    'S1 estafeta continua a ganhar 3,80 € por cada pedido');
  PERFORM pg_temp.ok((SELECT string_agg(body, '|' ORDER BY related_id) FROM prova_avisos WHERE related_id IN ('A1','B1')) =
    'O teu pedido seguiu com outro da mesma loja. Devolvemos 1,25 € à tua carteira.|O teu pedido seguiu com outro da mesma loja. Devolvemos 1,25 € à tua carteira.',
    'S1 aviso na app sem nada do vizinho');
  -- Idempotente: o resto do caminho não paga outra vez.
  UPDATE orders SET status='onTheWay' WHERE id IN ('A1','B1');
  UPDATE orders SET status='delivered' WHERE id IN ('A1','B1');
  PERFORM pg_temp.ok((vizinhos_fechar_par((SELECT id FROM vizinhos_pares WHERE pedido_a='A1'))->>'mexeu')::boolean = false,
    'S1 fechar outra vez não mexe');
  PERFORM pg_temp.ok((wallet_credit_vizinhos('c0000000-0000-0000-0000-000000000001',125,'A1',(SELECT id FROM vizinhos_pares WHERE pedido_a='A1'))->>'already_credited')::boolean,
    'S1 crédito repetido com a mesma chave: já creditado');
  PERFORM pg_temp.ok(pg_temp.saldo('c0000000-0000-0000-0000-000000000001') = 125
                 AND pg_temp.saldo('c0000000-0000-0000-0000-000000000002') = 125, 'S1 saldos continuam 1,25 € (sem duplicar)');
  -- O que cada cliente vê do seu pedido.
  PERFORM pg_temp.como('c0000000-0000-0000-0000-000000000002');
  r := vizinhos_meu_pedido('B1');
  PERFORM pg_temp.ok((r->>'devolvido_cents')::int = 125 AND r::text NOT LIKE '%A1%', 'S1 c2 vê 1,25 € devolvido, sem o pedido do vizinho');
  PERFORM pg_temp.ok(vizinhos_meu_pedido('A1')->>'error' = 'pedido_nao_e_teu', 'S1 c2 não consegue ver o pedido de c1');
END $$;

-- ---------------------------------------------------------------------------
-- S2 · JUNTOS, com o encaixe do checkout (B já pagou metade), taxas ímpares.
--      A 2,95 € (km a mais): paga round(295/2)=148 -> devolve 147.
--      B taxa cheia 3,45 €: desconto 345-173 = 172 no checkout -> paga 1,73 € -> devolve 0.
--      Custo para o Bora: 147 + 172 = 3,19 €.
-- ---------------------------------------------------------------------------
DO $$ DECLARE v_desc int; BEGIN
  INSERT INTO orders (id,user_id,status,service_type,restaurant_id,delivery_fee,driver_earnings,dropoff_lat,dropoff_lng,created_at)
  VALUES ('A2','c0000000-0000-0000-0000-000000000003','preparing','storeShopping','loja-2',2.95,4.00,40.5400,-7.2676, now()-interval '9 min');
  v_desc := vizinhos_desconto_checkout_cents('loja-2',40.5420,-7.2676,'c0000000-0000-0000-0000-000000000004','storeShopping',345);
  PERFORM pg_temp.ok(v_desc = 172, 'S2 desconto do checkout 1,72 € (3,45 - 1,73)');
  INSERT INTO orders (id,user_id,status,service_type,restaurant_id,delivery_fee,driver_earnings,dropoff_lat,dropoff_lng,created_at)
  VALUES ('B2','c0000000-0000-0000-0000-000000000004','preparing','storeShopping','loja-2',(345 - v_desc)/100.0,4.10,40.5420,-7.2676, now());
  PERFORM pg_temp.ok((vizinhos_marcar_desconto_checkout('B2', v_desc)->>'ok')::boolean, 'S2 desconto do checkout registado no par');
  UPDATE orders SET status='callingDriver' WHERE id='B2';
  UPDATE orders SET status='driverAccepted', assigned_driver_id='d2' WHERE id='B2';
  UPDATE orders SET status='callingDriver' WHERE id='A2';
  PERFORM pg_temp.ok((SELECT current_driver_offer_id FROM orders WHERE id='A2') = 'd2', 'S2 funciona nos dois sentidos (A2 oferecido a d2)');
  UPDATE orders SET status='driverAccepted', assigned_driver_id='d2' WHERE id='A2';
  UPDATE orders SET status='pickedUp' WHERE id IN ('A2','B2');
  PERFORM pg_temp.ok((SELECT estado FROM vizinhos_pares WHERE pedido_a='A2') = 'juntos', 'S2 saíram juntos');
  PERFORM pg_temp.ok(pg_temp.saldo('c0000000-0000-0000-0000-000000000003') = 147, 'S2 c3 recebe 1,47 €');
  PERFORM pg_temp.ok(pg_temp.saldo('c0000000-0000-0000-0000-000000000004') = 0, 'S2 c4 já pagou metade no checkout: 0 €');
  PERFORM pg_temp.ok((SELECT devolvido_a_cents + devolvido_b_cents + desconto_b_checkout_cents FROM vizinhos_pares WHERE pedido_a='A2') = 319,
    'S2 custo para o Bora 3,19 € (1,47 devolvido + 1,72 no checkout)');
  PERFORM pg_temp.ok((SELECT count(*) FROM wallet_transactions WHERE related_order_id='B2') = 0, 'S2 nenhuma linha de carteira para B2');
END $$;

-- ---------------------------------------------------------------------------
-- S3..S6, S9 · NÃO juntam.
-- ---------------------------------------------------------------------------
DO $$ BEGIN
  -- S3 longe: 433 m pela estrada.
  INSERT INTO orders (id,user_id,status,service_type,restaurant_id,delivery_fee,dropoff_lat,dropoff_lng,created_at)
  VALUES ('A3','c0000000-0000-0000-0000-000000000005','preparing','restaurant','loja-3',2.50,40.5400,-7.2676, now()-interval '2 min');
  PERFORM pg_temp.como('c0000000-0000-0000-0000-000000000006');
  PERFORM pg_temp.ok(vizinhos_oferta_checkout('loja-3','ad000000-0000-0000-0000-000000000006','restaurant')->>'elegivel' = 'false', 'S3 433 m: checkout não oferece');
  INSERT INTO orders (id,user_id,status,service_type,restaurant_id,delivery_fee,dropoff_lat,dropoff_lng,created_at)
  VALUES ('B3','c0000000-0000-0000-0000-000000000006','preparing','restaurant','loja-3',2.50,40.5430,-7.2676, now());
  PERFORM pg_temp.ok(NOT EXISTS (SELECT 1 FROM vizinhos_pares WHERE pedido_b='B3'), 'S3 433 m pela estrada: não junta');
  UPDATE orders SET status='cancelled' WHERE id IN ('A3','B3');
  -- S4 fora da janela: 11 minutos.
  INSERT INTO orders (id,user_id,status,service_type,restaurant_id,delivery_fee,dropoff_lat,dropoff_lng,created_at)
  VALUES ('A4','c0000000-0000-0000-0000-000000000005','preparing','restaurant','loja-3',2.50,40.5400,-7.2676, now()-interval '11 min'),
         ('B4','c0000000-0000-0000-0000-000000000006','preparing','restaurant','loja-3',2.50,40.5420,-7.2676, now());
  PERFORM pg_temp.ok(NOT EXISTS (SELECT 1 FROM vizinhos_pares WHERE pedido_b='B4'), 'S4 11 minutos depois: não junta');
  UPDATE orders SET status='cancelled' WHERE id IN ('A4','B4');
  -- S5 o mesmo cliente.
  INSERT INTO orders (id,user_id,status,service_type,restaurant_id,delivery_fee,dropoff_lat,dropoff_lng,created_at)
  VALUES ('A5','c0000000-0000-0000-0000-000000000007','preparing','restaurant','loja-3',2.50,40.5400,-7.2676, now()-interval '2 min'),
         ('B5','c0000000-0000-0000-0000-000000000007','preparing','restaurant','loja-3',2.50,40.5420,-7.2676, now());
  PERFORM pg_temp.ok(NOT EXISTS (SELECT 1 FROM vizinhos_pares WHERE pedido_b='B5'), 'S5 o mesmo cliente: não junta');
  UPDATE orders SET status='cancelled' WHERE id IN ('A5','B5');
  -- S6 favor (errand) não junta.
  INSERT INTO orders (id,user_id,status,service_type,restaurant_id,delivery_fee,dropoff_lat,dropoff_lng,created_at)
  VALUES ('A6','c0000000-0000-0000-0000-000000000005','preparing','errand','loja-3',2.50,40.5400,-7.2676, now()-interval '2 min'),
         ('B6','c0000000-0000-0000-0000-000000000006','preparing','errand','loja-3',2.50,40.5420,-7.2676, now());
  PERFORM pg_temp.ok(NOT EXISTS (SELECT 1 FROM vizinhos_pares WHERE pedido_b='B6'), 'S6 favor (errand): não junta');
  UPDATE orders SET status='cancelled' WHERE id IN ('A6','B6');
  -- S9 pedido de teste com pedido real.
  INSERT INTO orders (id,user_id,status,service_type,restaurant_id,delivery_fee,dropoff_lat,dropoff_lng,created_at,is_test_order)
  VALUES ('A9','c0000000-0000-0000-0000-000000000005','preparing','restaurant','loja-3',2.50,40.5400,-7.2676, now()-interval '2 min', true),
         ('B9','c0000000-0000-0000-0000-000000000006','preparing','restaurant','loja-3',2.50,40.5420,-7.2676, now(), false);
  PERFORM pg_temp.ok(NOT EXISTS (SELECT 1 FROM vizinhos_pares WHERE pedido_b='B9'), 'S9 teste com real: não junta');
  UPDATE orders SET status='cancelled' WHERE id IN ('A9','B9');
END $$;

-- ---------------------------------------------------------------------------
-- S7 · prontos a horas diferentes (9 min) -> sem reserva; estafetas diferentes -> separados.
-- S8 · um cancelado -> cancelado.  S10 · um entregue antes de o outro sair -> separados.
-- ---------------------------------------------------------------------------
DO $$ BEGIN
  INSERT INTO orders (id,user_id,status,service_type,restaurant_id,delivery_fee,dropoff_lat,dropoff_lng,created_at)
  VALUES ('A7','c0000000-0000-0000-0000-000000000005','preparing','restaurant','loja-3',2.50,40.5400,-7.2676, now()-interval '8 min'),
         ('B7','c0000000-0000-0000-0000-000000000006','preparing','restaurant','loja-3',2.50,40.5420,-7.2676, now());
  PERFORM pg_temp.ok(EXISTS (SELECT 1 FROM vizinhos_pares WHERE pedido_b='B7'), 'S7 par formado');
  UPDATE orders SET status='callingDriver' WHERE id='A7';
  UPDATE orders SET status='driverAccepted', assigned_driver_id='d1', dispatch_calling_since = now()-interval '9 min' WHERE id='A7';
  UPDATE orders SET status='callingDriver' WHERE id='B7';
  PERFORM pg_temp.ok((SELECT preassigned_driver_id FROM orders WHERE id='B7') IS NULL, 'S7 prontos com 9 min de diferença: sem reserva');
  UPDATE orders SET status='driverAccepted', assigned_driver_id='d2' WHERE id='B7';
  UPDATE orders SET status='pickedUp' WHERE id IN ('A7','B7');
  PERFORM pg_temp.ok((SELECT estado FROM vizinhos_pares WHERE pedido_b='B7') = 'separados', 'S7 estafetas diferentes: separados');
  PERFORM pg_temp.ok((SELECT count(*) FROM wallet_transactions WHERE related_order_id IN ('A7','B7')) = 0, 'S7 nada devolvido');

  INSERT INTO orders (id,user_id,status,service_type,restaurant_id,delivery_fee,dropoff_lat,dropoff_lng,created_at)
  VALUES ('A8','c0000000-0000-0000-0000-000000000008','preparing','restaurant','loja-2',2.50,40.5400,-7.2676, now()-interval '1 min'),
         ('B8','c0000000-0000-0000-0000-000000000009','preparing','restaurant','loja-2',2.50,40.5420,-7.2676, now());
  UPDATE orders SET status='cancelled' WHERE id='B8';
  PERFORM pg_temp.ok((SELECT estado FROM vizinhos_pares WHERE pedido_b='B8') = 'cancelado', 'S8 um cancelado: par cancelado');
  PERFORM pg_temp.ok((SELECT count(*) FROM wallet_transactions WHERE related_order_id IN ('A8','B8')) = 0, 'S8 nada devolvido');
  UPDATE orders SET status='cancelled' WHERE id='A8';

  INSERT INTO orders (id,user_id,status,service_type,restaurant_id,delivery_fee,dropoff_lat,dropoff_lng,created_at)
  VALUES ('A10','c0000000-0000-0000-0000-000000000010','preparing','restaurant','loja-1',2.50,40.5400,-7.2676, now()-interval '1 min'),
         ('B10','c0000000-0000-0000-0000-000000000011','preparing','restaurant','loja-1',2.50,40.5420,-7.2676, now());
  UPDATE orders SET status='driverAccepted', assigned_driver_id='d1' WHERE id='A10';
  UPDATE orders SET status='pickedUp' WHERE id='A10';
  UPDATE orders SET status='delivered' WHERE id='A10';
  PERFORM pg_temp.ok((SELECT estado FROM vizinhos_pares WHERE pedido_b='B10') = 'separados', 'S10 A entregue antes de B sair: separados');
  UPDATE orders SET status='cancelled' WHERE id='B10';
END $$;

-- Desligar a meio não tira o que já foi prometido (par em curso fecha e devolve).
DO $$ BEGIN
  INSERT INTO orders (id,user_id,status,service_type,restaurant_id,delivery_fee,dropoff_lat,dropoff_lng,created_at)
  VALUES ('A11','c0000000-0000-0000-0000-000000000012','preparing','restaurant','loja-2',2.50,40.5400,-7.2676, now()-interval '1 min'),
         ('B11','c0000000-0000-0000-0000-000000000013','preparing','restaurant','loja-2',2.50,40.5420,-7.2676, now());
  UPDATE platform_settings SET value='false'::jsonb WHERE key='feature_entrega_vizinhos';
  UPDATE orders SET status='driverAccepted', assigned_driver_id='d2' WHERE id IN ('A11','B11');
  UPDATE orders SET status='pickedUp' WHERE id IN ('A11','B11');
  PERFORM pg_temp.ok((SELECT devolvido_a_cents + devolvido_b_cents FROM vizinhos_pares WHERE pedido_b='B11') = 250,
    'S11 desligado depois de juntar: cumpre o prometido (1,25 + 1,25)');
END $$;

-- ---------------------------------------------------------------------------
-- S12 · TETO por cliente: c1 já esteve num par hoje (S1) -> não entra noutro (max 1/dia).
--       Trava "duas contas da mesma pessoa a juntar sempre".
-- ---------------------------------------------------------------------------
DO $$ BEGIN
  UPDATE platform_settings SET value='true'::jsonb WHERE key='feature_entrega_vizinhos';
  INSERT INTO orders (id,user_id,status,service_type,restaurant_id,delivery_fee,dropoff_lat,dropoff_lng,created_at)
  VALUES ('A12','c0000000-0000-0000-0000-000000000014','preparing','restaurant','loja-3',2.50,40.5400,-7.2676, now()-interval '1 min');
  PERFORM pg_temp.ok(vizinhos_desconto_checkout_cents('loja-3',40.5420,-7.2676,'c0000000-0000-0000-0000-000000000001','restaurant',250) = 0,
    'S12 c1 já teve 1 par hoje: sem desconto no checkout');
  INSERT INTO orders (id,user_id,status,service_type,restaurant_id,delivery_fee,dropoff_lat,dropoff_lng,created_at)
  VALUES ('B12','c0000000-0000-0000-0000-000000000001','preparing','restaurant','loja-3',2.50,40.5420,-7.2676, now());
  PERFORM pg_temp.ok(NOT EXISTS (SELECT 1 FROM vizinhos_pares WHERE pedido_b='B12' OR pedido_a='A12'),
    'S12 máximo de 1 par por cliente por dia: não junta');
  UPDATE orders SET status='cancelled' WHERE id IN ('A12','B12');
END $$;

-- ---------------------------------------------------------------------------
-- S13 · TETO do dia (1 000 cêntimos por omissão). Gasto até aqui (conta em DINHEIRO.md):
--       S1 250 + S2 319 (147 + 172) + S11 250 = 819 -> faltam 181.
--       Par novo 2,50 + 2,50 juntos: devolveria 125 + 125 = 250 > 181 -> não devolve nada.
-- ---------------------------------------------------------------------------
DO $$ DECLARE r jsonb; BEGIN
  PERFORM pg_temp.ok(_vizinhos_gasto_cents(_vizinhos_inicio_dia()) = 819, 'S13 gasto do dia até aqui 8,19 €');
  PERFORM pg_temp.ok(_vizinhos_restante_cents() = 181, 'S13 falta 1,81 € para o teto do dia (10,00 €)');
  PERFORM pg_temp.ok(vizinhos_desconto_checkout_cents('loja-1',40.5420,-7.2676,'c0000000-0000-0000-0000-000000000016','restaurant',400) = 0,
    'S13 desconto de 2,00 € não cabe nos 1,81 €: checkout sem desconto');
  INSERT INTO orders (id,user_id,status,service_type,restaurant_id,delivery_fee,dropoff_lat,dropoff_lng,created_at)
  VALUES ('A13','c0000000-0000-0000-0000-000000000015','preparing','restaurant','loja-1',2.50,40.5400,-7.2676, now()-interval '1 min'),
         ('B13','c0000000-0000-0000-0000-000000000016','preparing','restaurant','loja-1',2.50,40.5420,-7.2676, now());
  PERFORM pg_temp.ok(EXISTS (SELECT 1 FROM vizinhos_pares WHERE pedido_b='B13'), 'S13 par formado (ainda havia folga)');
  UPDATE orders SET status='driverAccepted', assigned_driver_id='d1' WHERE id IN ('A13','B13');
  UPDATE orders SET status='pickedUp' WHERE id IN ('A13','B13');
  PERFORM pg_temp.ok((SELECT estado = 'juntos' AND devolvido_a_cents = 0 AND devolvido_b_cents = 0 AND motivo LIKE '%teto%'
                        FROM vizinhos_pares WHERE pedido_b='B13'), 'S13 saíram juntos mas o teto não chega: devolve 0 e fica escrito');
  PERFORM pg_temp.ok((SELECT count(*) FROM wallet_transactions WHERE related_order_id IN ('A13','B13')) = 0, 'S13 nenhuma linha de carteira');
  PERFORM pg_temp.ok(_vizinhos_gasto_cents(_vizinhos_inicio_dia()) = 819, 'S13 gasto do dia continua 8,19 € (nunca passa os 10,00 €)');

  -- Painel: tetos editáveis, com limites e auditoria (antes/depois).
  PERFORM pg_temp.como('a0000000-0000-0000-0000-00000000000a');
  PERFORM set_config('prova.admin','1',true);
  r := admin_vizinhos_configurar(null, '{"teto_dia_cents": 20000, "teto_mes_cents": 15000}'::jsonb);
  PERFORM pg_temp.ok(r->>'error' = 'config_invalida', 'painel: teto do dia maior que o do mês recusado');
  r := admin_vizinhos_configurar(null, '{"teto_dia_cents": 12.5}'::jsonb);
  PERFORM pg_temp.ok(r->>'error' = 'config_invalida', 'painel: teto com meio cêntimo recusado');
  r := admin_vizinhos_configurar(null, '{"max_pares_cliente_dia": 50}'::jsonb);
  PERFORM pg_temp.ok(r->>'error' = 'config_invalida', 'painel: 50 pares por cliente por dia recusado');
  r := admin_vizinhos_configurar(null, '{"teto_dia_cents": 0}'::jsonb);
  PERFORM pg_temp.ok((r->'config'->>'teto_dia_cents')::int = 0, 'painel: admin põe o teto do dia a 0');
  PERFORM pg_temp.ok((SELECT (details->'antes'->'config'->>'teto_dia_cents')::int = 1000 AND (details->'config'->>'teto_dia_cents')::int = 0
                        FROM admin_audit_log WHERE action='entrega_vizinhos_configurar' AND details->'config'->>'teto_dia_cents' = '0'),
    'painel: auditoria guarda o antes (10,00 €) e o depois (0)');
  PERFORM set_config('prova.admin','',true);
  -- Teto 0: nem par novo, nem desconto, nem oferta no checkout.
  INSERT INTO orders (id,user_id,status,service_type,restaurant_id,delivery_fee,dropoff_lat,dropoff_lng,created_at)
  VALUES ('A13b','c0000000-0000-0000-0000-000000000017','preparing','restaurant','loja-2',2.50,40.5400,-7.2676, now()-interval '1 min'),
         ('B13b','c0000000-0000-0000-0000-000000000018','preparing','restaurant','loja-2',2.50,40.5420,-7.2676, now());
  PERFORM pg_temp.ok(NOT EXISTS (SELECT 1 FROM vizinhos_pares WHERE pedido_b='B13b'), 'S13 teto 0: não se formam pares');
  PERFORM pg_temp.ok(vizinhos_desconto_checkout_cents('loja-2',40.5420,-7.2676,'c0000000-0000-0000-0000-000000000018','restaurant',250) = 0,
    'S13 teto 0: desconto 0');
  UPDATE orders SET status='cancelled' WHERE id IN ('A13b','B13b');
  PERFORM pg_temp.como('a0000000-0000-0000-0000-00000000000a');
  PERFORM set_config('prova.admin','1',true);
  PERFORM admin_vizinhos_configurar(null, '{"teto_dia_cents": 1000}'::jsonb);
  PERFORM set_config('prova.admin','',true);
END $$;

-- ---------------------------------------------------------------------------
-- S14 · PRIVACIDADE do vizinho no checkout: só a morada GUARDADA do próprio cliente,
--       no máximo 3 moradas diferentes por dia e 10 perguntas por hora.
-- ---------------------------------------------------------------------------
DO $$ DECLARE r jsonb; i int; BEGIN
  PERFORM pg_temp.ok(NOT EXISTS (SELECT 1 FROM pg_proc WHERE proname='vizinhos_oferta_checkout'
                                   AND pg_get_function_identity_arguments(oid) <> 'p_restaurant_id text, p_address_id uuid, p_service_type text'),
    'S14 não existe forma do checkout com coordenadas soltas');
  PERFORM pg_temp.ok(has_function_privilege('authenticated', 'public.vizinhos_oferta_checkout(text,uuid,text)', 'execute')
                 AND NOT has_function_privilege('anon', 'public.vizinhos_oferta_checkout(text,uuid,text)', 'execute'),
    'S14 aberta a authenticated (com morada e limite), fechada a anon');
  PERFORM pg_temp.como('c0000000-0000-0000-0000-000000000007');
  SET LOCAL ROLE authenticated;
  r := vizinhos_oferta_checkout('loja-1','ad000000-0000-0000-0000-000000000001','restaurant');
  RESET ROLE;
  PERFORM pg_temp.ok(r->>'error' = 'morada_nao_e_tua' AND NOT r ? 'elegivel', 'S14 morada de outro cliente: recusada, sem resposta');
  SET LOCAL ROLE authenticated;
  r := vizinhos_oferta_checkout('loja-1','ad000000-0000-0000-0000-000000000071','restaurant');
  PERFORM pg_temp.ok((r->>'ok')::boolean, 'S14 1.ª morada guardada: responde');
  r := vizinhos_oferta_checkout('loja-1','ad000000-0000-0000-0000-000000000072','restaurant');
  PERFORM pg_temp.ok((r->>'ok')::boolean, 'S14 2.ª morada: responde');
  r := vizinhos_oferta_checkout('loja-1','ad000000-0000-0000-0000-000000000073','restaurant');
  PERFORM pg_temp.ok((r->>'ok')::boolean, 'S14 3.ª morada: responde');
  r := vizinhos_oferta_checkout('loja-1','ad000000-0000-0000-0000-000000000074','restaurant');
  PERFORM pg_temp.ok(r->>'error' = 'limite' AND NOT r ? 'elegivel', 'S14 4.ª morada diferente no mesmo dia: limite, sem resposta');
  FOR i IN 4..10 LOOP
    r := vizinhos_oferta_checkout('loja-1','ad000000-0000-0000-0000-000000000071','restaurant');
    IF NOT (r->>'ok')::boolean THEN RESET ROLE; PERFORM pg_temp.ok(false, 'S14 pergunta ' || i || ' devia responder'); END IF;
  END LOOP;
  r := vizinhos_oferta_checkout('loja-1','ad000000-0000-0000-0000-000000000071','restaurant');
  RESET ROLE;
  PERFORM pg_temp.ok(r->>'error' = 'limite' AND NOT r ? 'elegivel', 'S14 11.ª pergunta na mesma hora: limite, sem resposta');
  PERFORM pg_temp.ok((SELECT count(*) FROM vizinhos_oferta_chamadas WHERE user_id='c0000000-0000-0000-0000-000000000007') = 10,
    'S14 ficaram 10 perguntas registadas (as recusadas não contam)');
  SET LOCAL ROLE authenticated;
  BEGIN
    PERFORM count(*) FROM vizinhos_oferta_chamadas;
    RESET ROLE;
    PERFORM pg_temp.ok(false, 'S14 cliente não pode ler vizinhos_oferta_chamadas');
  EXCEPTION WHEN insufficient_privilege THEN
    RESET ROLE;
    PERFORM pg_temp.ok(true, 'S14 cliente não pode ler vizinhos_oferta_chamadas (permission denied)');
  END;
END $$;

-- Painel admin (PT-BR) lê os totais.
DO $$ DECLARE r jsonb; BEGIN
  PERFORM pg_temp.como('a0000000-0000-0000-0000-00000000000a');
  PERFORM set_config('prova.admin','1',true);
  r := admin_vizinhos_painel(7);
  RAISE NOTICE 'painel totais: %', r->'totais';
  PERFORM pg_temp.ok((r->'totais'->>'juntos')::int = 4 AND (r->'totais'->>'separados')::int = 2
                 AND (r->'totais'->>'cancelados')::int = 1, 'painel: 4 juntos (S13 sem devolução pelo teto), 2 separados, 1 cancelado');
  PERFORM pg_temp.ok((r->'gasto'->>'dia_cents')::int = 819 AND (r->'gasto'->>'restante_cents')::int = 181,
    'painel: gasto do dia 8,19 €, faltam 1,81 € para o teto');
  PERFORM pg_temp.ok((r->'totais'->>'devolvido_cents')::int = 250 + 147 + 250 AND (r->'totais'->>'desconto_checkout_cents')::int = 172,
    'painel: devolvido 6,47 € e 1,72 € de desconto no checkout');
  PERFORM pg_temp.ok((r->'pares'->0->>'loja') IS NOT NULL, 'painel: lista dos pares com o nome da loja');
  RAISE NOTICE 'PRONTO B35: 2 pedidos juntos com as contas certas (S1 e S2), em ROLLBACK';
END $$;

-- ---------------------------------------------------------------------------
-- S15 · readyForPickup (loja já marcou pronto, ainda não saiu) conta como "ainda na loja".
-- ---------------------------------------------------------------------------
DO $$ BEGIN
  INSERT INTO auth.users (id) VALUES ('c0000000-0000-0000-0000-000000000019'),('c0000000-0000-0000-0000-000000000020'),
                                     ('c0000000-0000-0000-0000-000000000021'),('c0000000-0000-0000-0000-000000000022');
  INSERT INTO orders (id,user_id,status,service_type,restaurant_id,delivery_fee,driver_earnings,dropoff_lat,dropoff_lng,created_at)
  VALUES ('A15','c0000000-0000-0000-0000-000000000019','readyForPickup','restaurant','loja-3',2.50,3.80,40.5400,-7.2676, now()-interval '2 min');
  PERFORM pg_temp.ok((SELECT pedido_a FROM _vizinhos_procurar_a('loja-3',40.5420,-7.2676,'c0000000-0000-0000-0000-000000000020',
                                                                now(),'restaurant',false,null)) = 'A15',
    'S15 pedido A em readyForPickup ainda pode juntar');
  UPDATE orders SET status='cancelled' WHERE id='A15';
END $$;

-- ---------------------------------------------------------------------------
-- S16 · Se fechar o par rebentar (aqui a carteira rebenta de propósito), o pedido muda de
--       estado na mesma (o estafeta não fica preso) e nada do dinheiro fica a meio.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.wallet_credit_vizinhos(
  p_user_id uuid, p_amount_cents integer, p_order_id text, p_par_id uuid)
RETURNS jsonb LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'prova: a carteira rebentou'; END $$;
DO $$ DECLARE v_par uuid; BEGIN
  INSERT INTO orders (id,user_id,status,service_type,restaurant_id,delivery_fee,driver_earnings,assigned_driver_id,dropoff_lat,dropoff_lng,created_at)
  VALUES ('A16','c0000000-0000-0000-0000-000000000021','driverAccepted','restaurant','loja-3',0.50,3.80,'d3',40.5400,-7.2676, now()-interval '3 min'),
         ('B16','c0000000-0000-0000-0000-000000000022','driverAccepted','restaurant','loja-3',0.50,3.80,'d3',40.5420,-7.2676, now());
  INSERT INTO vizinhos_pares (restaurant_id, pedido_a, pedido_b, distancia_estrada_m)
  VALUES ('loja-3','A16','B16',289) ON CONFLICT DO NOTHING;
  SELECT id INTO v_par FROM vizinhos_pares WHERE pedido_a='A16' AND pedido_b='B16';
  PERFORM pg_temp.ok(v_par IS NOT NULL, 'S16 par A16+B16 em curso');
  UPDATE orders SET status='pickedUp' WHERE id='A16';
  UPDATE orders SET status='pickedUp' WHERE id='B16';
  PERFORM pg_temp.ok((SELECT count(*) FROM orders WHERE id IN ('A16','B16') AND status='pickedUp') = 2,
    'S16 carteira rebentou no fecho, mas os dois pedidos passaram a pickedUp');
  PERFORM pg_temp.ok((SELECT estado FROM vizinhos_pares WHERE id=v_par) = 'proposto',
    'S16 o par fica como estava (proposto), nada a meio');
  PERFORM pg_temp.ok((SELECT count(*) FROM wallet_transactions WHERE related_order_id IN ('A16','B16')) = 0,
    'S16 nenhuma linha de carteira a meio');
END $$;

ROLLBACK;

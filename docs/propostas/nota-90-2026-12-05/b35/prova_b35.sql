-- B35 · Entrega de vizinhos · prova em ROLLBACK (base local prova_b35, nunca produção).
-- Contas feitas à mão em DINHEIRO.md; aqui cada conta é conferida com RAISE EXCEPTION 'FALHOU …'.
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
 ('c0000000-0000-0000-0000-000000000007'),('a0000000-0000-0000-0000-00000000000a');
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
  PERFORM pg_temp.ok(vizinhos_oferta_checkout('loja-1',40.5420,-7.2676,'restaurant')->>'elegivel' = 'false',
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
  r := vizinhos_oferta_checkout('loja-1',40.5420,-7.2676,'restaurant');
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
  PERFORM pg_temp.ok(vizinhos_oferta_checkout('loja-3',40.5430,-7.2676,'restaurant')->>'elegivel' = 'false', 'S3 433 m: checkout não oferece');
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
  VALUES ('A8','c0000000-0000-0000-0000-000000000005','preparing','restaurant','loja-2',2.50,40.5400,-7.2676, now()-interval '1 min'),
         ('B8','c0000000-0000-0000-0000-000000000006','preparing','restaurant','loja-2',2.50,40.5420,-7.2676, now());
  UPDATE orders SET status='cancelled' WHERE id='B8';
  PERFORM pg_temp.ok((SELECT estado FROM vizinhos_pares WHERE pedido_b='B8') = 'cancelado', 'S8 um cancelado: par cancelado');
  PERFORM pg_temp.ok((SELECT count(*) FROM wallet_transactions WHERE related_order_id IN ('A8','B8')) = 0, 'S8 nada devolvido');
  UPDATE orders SET status='cancelled' WHERE id='A8';

  INSERT INTO orders (id,user_id,status,service_type,restaurant_id,delivery_fee,dropoff_lat,dropoff_lng,created_at)
  VALUES ('A10','c0000000-0000-0000-0000-000000000003','preparing','restaurant','loja-1',2.50,40.5400,-7.2676, now()-interval '1 min'),
         ('B10','c0000000-0000-0000-0000-000000000004','preparing','restaurant','loja-1',2.50,40.5420,-7.2676, now());
  UPDATE orders SET status='driverAccepted', assigned_driver_id='d1' WHERE id='A10';
  UPDATE orders SET status='pickedUp' WHERE id='A10';
  UPDATE orders SET status='delivered' WHERE id='A10';
  PERFORM pg_temp.ok((SELECT estado FROM vizinhos_pares WHERE pedido_b='B10') = 'separados', 'S10 A entregue antes de B sair: separados');
  UPDATE orders SET status='cancelled' WHERE id='B10';
END $$;

-- Desligar a meio não tira o que já foi prometido (par em curso fecha e devolve).
DO $$ BEGIN
  INSERT INTO orders (id,user_id,status,service_type,restaurant_id,delivery_fee,dropoff_lat,dropoff_lng,created_at)
  VALUES ('A11','c0000000-0000-0000-0000-000000000005','preparing','restaurant','loja-2',2.50,40.5400,-7.2676, now()-interval '1 min'),
         ('B11','c0000000-0000-0000-0000-000000000006','preparing','restaurant','loja-2',2.50,40.5420,-7.2676, now());
  UPDATE platform_settings SET value='false'::jsonb WHERE key='feature_entrega_vizinhos';
  UPDATE orders SET status='driverAccepted', assigned_driver_id='d2' WHERE id IN ('A11','B11');
  UPDATE orders SET status='pickedUp' WHERE id IN ('A11','B11');
  PERFORM pg_temp.ok((SELECT devolvido_a_cents + devolvido_b_cents FROM vizinhos_pares WHERE pedido_b='B11') = 250,
    'S11 desligado depois de juntar: cumpre o prometido (1,25 + 1,25)');
END $$;

-- Painel admin (PT-BR) lê os totais.
DO $$ DECLARE r jsonb; BEGIN
  PERFORM pg_temp.como('a0000000-0000-0000-0000-00000000000a');
  PERFORM set_config('prova.admin','1',true);
  r := admin_vizinhos_painel(7);
  RAISE NOTICE 'painel totais: %', r->'totais';
  PERFORM pg_temp.ok((r->'totais'->>'juntos')::int = 3 AND (r->'totais'->>'separados')::int = 2
                 AND (r->'totais'->>'cancelados')::int = 1, 'painel: 3 juntos, 2 separados, 1 cancelado');
  PERFORM pg_temp.ok((r->'totais'->>'devolvido_cents')::int = 250 + 147 + 250 AND (r->'totais'->>'desconto_checkout_cents')::int = 172,
    'painel: devolvido 6,47 € e 1,72 € de desconto no checkout');
  PERFORM pg_temp.ok((r->'pares'->0->>'loja') IS NOT NULL, 'painel: lista dos pares com o nome da loja');
  RAISE NOTICE 'PRONTO B35: 2 pedidos juntos com as contas certas (S1 e S2), em ROLLBACK';
END $$;

ROLLBACK;

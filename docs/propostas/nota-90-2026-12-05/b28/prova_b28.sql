-- B28 · afirmações numa sessão, TUDO em ROLLBACK (base local, nunca produção).
-- Cada bloco DO levanta erro se a afirmação falhar (ON_ERROR_STOP pára a prova).
\set ON_ERROR_STOP 1
BEGIN;

-- Estafeta A (com pedido em curso), estafeta B (outro), cliente C.
INSERT INTO auth.users (id) VALUES
  ('aaaaaaaa-0000-0000-0000-00000000000a'), ('bbbbbbbb-0000-0000-0000-00000000000b'),
  ('cccccccc-0000-0000-0000-00000000000c');
INSERT INTO drivers (user_id, name, approval_status) VALUES
  ('aaaaaaaa-0000-0000-0000-00000000000a', 'Estafeta A', 'approved'),
  ('bbbbbbbb-0000-0000-0000-00000000000b', 'Estafeta B', 'approved');
INSERT INTO orders (id, user_id, status, service_type, vendor_name, is_partner_store, payment_method,
                    assigned_driver_id, client_phone, customer_name, customer_notes, dropoff_address,
                    apartment_delivery, bag_count, cash_total_due, deixar_a_porta, has_age_restricted,
                    is_purchase_finalized, is_test_order)
VALUES ('ped-a-1', 'cccccccc-0000-0000-0000-00000000000c', 'onTheWay', 'restaurant', 'Loja Teste', true, 'cash',
        'aaaaaaaa-0000-0000-0000-00000000000a', '+351900000000', 'Cliente Secreto', 'Tocar no 2.º esquerdo',
        'Rua Secreta 1', false, 2, 18.40, true, false, true, true),
       ('ped-a-velho', 'cccccccc-0000-0000-0000-00000000000c', 'delivered', 'restaurant', 'Loja Velha', true, 'card',
        'aaaaaaaa-0000-0000-0000-00000000000a', null, null, null, null, false, 1, null, false, false, true, true);

-- T1 · interruptor nasce desligado, limite 40, robô Haiku de classe 'pessoas'.
DO $$ BEGIN
  IF (SELECT value FROM platform_settings WHERE key = 'feature_ajuda_ia_estafeta') <> 'false'::jsonb THEN
    RAISE EXCEPTION 'T1 interruptor não nasceu false'; END IF;
  IF (SELECT value FROM platform_settings WHERE key = 'ajuda_ia_estafeta_max_dia') <> '40'::jsonb THEN
    RAISE EXCEPTION 'T1 limite não é 40'; END IF;
  IF (SELECT classe FROM ia_robos_regra WHERE robo = 'edge-ajuda-estafeta') <> 'pessoas' THEN
    RAISE EXCEPTION 'T1 robô sem classe pessoas'; END IF;
  IF (SELECT value -> 'edge-ajuda-estafeta' ->> 'modelo' FROM platform_settings WHERE key = 'claude_robos') <> 'claude-haiku-5-5' THEN
    RAISE EXCEPTION 'T1 robô não é Haiku'; END IF;
  IF (SELECT value -> 'edge-suporte' ->> 'modelo' FROM platform_settings WHERE key = 'claude_robos') <> 'claude-sonnet-5-5' THEN
    RAISE EXCEPTION 'T1 mexeu noutro robô'; END IF;
  RAISE NOTICE 'T1 ok: interruptor false, limite 40, edge-ajuda-estafeta = pessoas + claude-haiku-5-5, outros robôs intactos';
END $$;

-- T2 · AS PERGUNTAS REAIS: cada uma tem de cair na regra certa.
DO $$
DECLARE
  r record; v record; v_ok int := 0; v_tot int := 0;
BEGIN
  FOR r IN SELECT * FROM (VALUES
    ('onde deixo o saco?', 'entregar_saco', 'exemplo do Danilo no prompt da missão'),
    ('o cliente não atende', 'cliente_nao_atende', 'exemplo do Danilo no prompt da missão'),
    ('não consigo contato com o estabelecimento', 'loja_fechada', 'suporte da app, estafeta, 26/11/2026'),
    ('quanto ganhei hoje?', 'ganhos', 'suporte da app, estafeta, 05/11/2026'),
    ('A morada do cliente está errada, o que faço?', 'morada_errada', 'chat do pedido, estafeta a confirmar a morada'),
    ('O cliente diz que não sabe o código', 'codigo_entrega', 'viagem de 03/12: código falhou à porta'),
    ('O cliente paga em dinheiro e eu não tenho troco', 'dinheiro_troco', 'pedidos a dinheiro com troco (cartão do troco)'),
    ('Falta um produto no supermercado, o que faço?', 'produto_em_falta', 'compras de mercado ("Não há")'),
    ('Cheguei e a loja está fechada', 'loja_fechada', 'motivo "A loja está fechada" do Reportar problema'),
    ('O pedido tem cerveja, tenho de pedir o cartão de cidadão?', 'maior_18', 'pedidos +18 (missão maiores-18)'),
    ('Estou online mas não recebo pedidos', 'sem_pedidos', 'playbook DRIVER_NO_ORDERS_DIAGNOSTIC do suporte'),
    ('Tive um acidente com a mota', 'acidente', 'segurança do estafeta'),
    ('As compras são muito pesadas, não consigo levar tudo', 'ajuda_carga', 'botão "Preciso de ajuda" (mercados)'),
    ('Quero cancelar a entrega', 'cancelar_entrega', 'botão "Cancelar entrega"')
  ) AS t(pergunta, esperado, fonte)
  LOOP
    v_tot := v_tot + 1;
    SELECT * INTO v FROM ajuda_estafeta_regra_para(r.pergunta);
    IF v.tema IS DISTINCT FROM r.esperado THEN
      RAISE EXCEPTION 'T2 "%" caiu em % (esperado %)', r.pergunta, coalesce(v.tema, 'nenhuma'), r.esperado;
    END IF;
    v_ok := v_ok + 1;
    RAISE NOTICE 'T2 % · "%" -> % (% pts) [%]', v_ok, r.pergunta, v.tema, v.pontos, r.fonte;
    RAISE NOTICE '      resposta: %', v.resposta;
  END LOOP;
  RAISE NOTICE 'T2 ok: % de % perguntas reais na regra certa', v_ok, v_tot;
END $$;

-- T3 · fronteira de palavra e pergunta fora das regras.
DO $$ DECLARE v record; BEGIN
  SELECT * INTO v FROM ajuda_estafeta_regra_para('qual é a capital de França?');
  IF FOUND THEN RAISE EXCEPTION 'T3 pergunta fora das regras caiu em %', v.tema; END IF;
  SELECT * INTO v FROM ajuda_estafeta_regra_para('quero reportar uma coisa');
  IF FOUND THEN RAISE EXCEPTION 'T3 "reportar" bateu em % (fronteira de palavra)', v.tema; END IF;
  SELECT * INTO v FROM ajuda_estafeta_regra_para(NULL);
  IF FOUND THEN RAISE EXCEPTION 'T3 pergunta vazia caiu numa regra'; END IF;
  RAISE NOTICE 'T3 ok: fora das regras = nenhuma; "reportar" não bate em "porta"; vazio = nenhuma';
END $$;

-- T4 · regra desligada no painel deixa de responder.
UPDATE ajuda_estafeta_regras SET ativa = false WHERE tema = 'dinheiro_troco';
DO $$ DECLARE v record; BEGIN
  SELECT * INTO v FROM ajuda_estafeta_regra_para('não tenho troco');
  IF FOUND THEN RAISE EXCEPTION 'T4 regra desligada respondeu'; END IF;
  RAISE NOTICE 'T4 ok: regra desligada não responde';
END $$;
UPDATE ajuda_estafeta_regras SET ativa = true WHERE tema = 'dinheiro_troco';

-- T5 · contexto: sem sessão, não-estafeta, estafeta A (sem dados pessoais do cliente), estafeta B.
DO $$ DECLARE j jsonb; BEGIN
  PERFORM set_config('request.jwt.claim.sub', '', true);
  IF ajuda_estafeta_contexto() ->> 'error' <> 'unauthorized' THEN RAISE EXCEPTION 'T5 sem sessão passou'; END IF;
  PERFORM set_config('request.jwt.claim.sub', 'cccccccc-0000-0000-0000-00000000000c', true);
  IF ajuda_estafeta_contexto() ->> 'error' <> 'nao_e_estafeta' THEN RAISE EXCEPTION 'T5 cliente viu contexto'; END IF;
  PERFORM set_config('request.jwt.claim.sub', 'aaaaaaaa-0000-0000-0000-00000000000a', true);
  j := ajuda_estafeta_contexto();
  IF (j ->> 'tem_pedido')::boolean IS NOT TRUE OR j -> 'pedido' ->> 'id' <> 'ped-a-1' THEN
    RAISE EXCEPTION 'T5 estafeta A não viu o pedido em curso: %', j; END IF;
  IF (j -> 'pedido' ->> 'dinheiro_a_receber_eur')::numeric <> 18.40 OR (j -> 'pedido' ->> 'deixar_a_porta')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION 'T5 contexto incompleto: %', j; END IF;
  IF j::text ~ '(Cliente Secreto|\+351900000000|Rua Secreta)' THEN
    RAISE EXCEPTION 'T5 contexto leva nome/telefone/morada do cliente: %', j; END IF;
  IF ajuda_estafeta_contexto('ped-a-velho') ->> 'tem_pedido' <> 'false' THEN
    RAISE EXCEPTION 'T5 pedido entregue contou como em curso'; END IF;
  PERFORM set_config('request.jwt.claim.sub', 'bbbbbbbb-0000-0000-0000-00000000000b', true);
  IF ajuda_estafeta_contexto('ped-a-1') ->> 'tem_pedido' <> 'false' THEN
    RAISE EXCEPTION 'T5 estafeta B viu o pedido do A'; END IF;
  RAISE NOTICE 'T5 ok: contexto do A = %', j;
END $$;

-- T6 · conversas: o servidor grava (service_role); cada estafeta só lê as suas.
INSERT INTO ajuda_estafeta_conversas (id, driver_user_id, order_id, pergunta, resposta, tema, motor, modelo, custo_usd) VALUES
  ('11111111-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-00000000000a', 'ped-a-1',
   'o cliente não atende', 'Liga-lhe com o botão «Ligar»…', 'cliente_nao_atende', 'claude', 'claude-haiku-5-5', 0.0004),
  ('22222222-0000-0000-0000-000000000002', 'bbbbbbbb-0000-0000-0000-00000000000b', NULL,
   'quanto ganhei hoje?', 'Vês tudo em «Ganhos»…', 'ganhos', 'regras', NULL, 0);
SET LOCAL ROLE authenticated;
DO $$ BEGIN PERFORM set_config('request.jwt.claim.sub', 'aaaaaaaa-0000-0000-0000-00000000000a', true); END $$;
DO $$ BEGIN
  IF (SELECT count(*) FROM ajuda_estafeta_conversas) <> 1 THEN RAISE EXCEPTION 'T6 A vê conversas de outros'; END IF;
  BEGIN
    INSERT INTO ajuda_estafeta_conversas (driver_user_id, pergunta, resposta, motor)
    VALUES ('aaaaaaaa-0000-0000-0000-00000000000a', 'x', 'y', 'regras');
    RAISE EXCEPTION 'T6 estafeta escreveu direto na tabela';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  IF (SELECT count(*) FROM ajuda_estafeta_regras) <> 0 THEN RAISE EXCEPTION 'T6 estafeta lê a tabela das regras sem ser admin'; END IF;
  RAISE NOTICE 'T6 ok: A só vê a sua conversa; não escreve na tabela; regras só pelo servidor/admin';
END $$;

-- T7 · passar a pessoa: abre reclamação com o pedido; repetir não duplica; não é de outro.
DO $$ DECLARE r jsonb; r2 jsonb; c record; BEGIN
  r := ajuda_estafeta_passar_humano('11111111-0000-0000-0000-000000000001', 'Já toquei 3 vezes');
  IF (r ->> 'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION 'T7 não passou: %', r; END IF;
  r2 := ajuda_estafeta_passar_humano('11111111-0000-0000-0000-000000000001', NULL);
  IF r2 ->> 'complaint_id' <> r ->> 'complaint_id' OR (r2 ->> 'ja_estava')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION 'T7 repetir duplicou: % vs %', r, r2; END IF;
  r2 := ajuda_estafeta_passar_humano('22222222-0000-0000-0000-000000000002', NULL);
  IF r2 ->> 'error' <> 'conversa_nao_e_tua' THEN RAISE EXCEPTION 'T7 A passou a conversa do B: %', r2; END IF;
  RESET ROLE;
  SELECT * INTO c FROM complaints WHERE id = (r ->> 'complaint_id')::uuid;
  IF c.category <> 'order_issue' OR c.related_order_id <> 'ped-a-1' OR c.reporter_role <> 'driver'
     OR c.body NOT LIKE '%Já toquei 3 vezes%' THEN
    RAISE EXCEPTION 'T7 reclamação errada: %', row_to_json(c); END IF;
  IF (SELECT count(*) FROM complaints) <> 1 THEN RAISE EXCEPTION 'T7 mais de uma reclamação'; END IF;
  IF NOT (SELECT passou_humano FROM ajuda_estafeta_conversas WHERE id = '11111111-0000-0000-0000-000000000001') THEN
    RAISE EXCEPTION 'T7 conversa não ficou marcada'; END IF;
  RAISE NOTICE 'T7 ok: reclamação % (order_issue, pedido ped-a-1); repetir devolve a mesma; conversa de outro recusada', r ->> 'complaint_id';
END $$;

-- T8 · passar a pessoa SEM pedido (o B): categoria 'other', sem pedido ligado.
SET LOCAL ROLE authenticated;
DO $$ BEGIN PERFORM set_config('request.jwt.claim.sub', 'bbbbbbbb-0000-0000-0000-00000000000b', true); END $$;
DO $$ DECLARE r jsonb; BEGIN
  r := ajuda_estafeta_passar_humano('22222222-0000-0000-0000-000000000002', NULL);
  RESET ROLE;
  IF (SELECT category FROM complaints WHERE id = (r ->> 'complaint_id')::uuid) <> 'other' THEN
    RAISE EXCEPTION 'T8 sem pedido não ficou other'; END IF;
  RAISE NOTICE 'T8 ok: sem pedido -> reclamação "other"';
END $$;

-- T9 · "ajudou?": o próprio grava; outro não.
SET LOCAL ROLE authenticated;
DO $$ BEGIN PERFORM set_config('request.jwt.claim.sub', 'bbbbbbbb-0000-0000-0000-00000000000b', true); END $$;
DO $$ BEGIN
  IF ajuda_estafeta_avaliar('11111111-0000-0000-0000-000000000001', true) ->> 'error' <> 'conversa_nao_e_tua' THEN
    RAISE EXCEPTION 'T9 B avaliou conversa do A'; END IF;
  IF (ajuda_estafeta_avaliar('22222222-0000-0000-0000-000000000002', false) ->> 'ok')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION 'T9 B não avaliou a sua'; END IF;
  RAISE NOTICE 'T9 ok: só o próprio diz se ajudou';
END $$;

-- T10 · painel admin: estafeta barrado; admin vê, configura (valida 1–200), edita regra, audita.
DO $$ DECLARE p jsonb; BEGIN
  IF admin_ajuda_estafeta_painel(7) ->> 'error' <> 'forbidden' THEN RAISE EXCEPTION 'T10 estafeta abriu o painel'; END IF;
  IF admin_ajuda_estafeta_configurar(true, NULL) ->> 'error' <> 'forbidden' THEN RAISE EXCEPTION 'T10 estafeta ligou'; END IF;
  PERFORM set_config('prova.admin', '1', true);
  PERFORM set_config('request.jwt.claim.sub', 'cccccccc-0000-0000-0000-00000000000c', true);
  p := admin_ajuda_estafeta_painel(7);
  IF (p ->> 'ligado')::boolean OR (p -> 'totais' ->> 'perguntas')::int <> 2 OR (p -> 'totais' ->> 'passou_humano')::int <> 2
     OR (p -> 'totais' ->> 'nao_ajudou')::int <> 1 OR jsonb_array_length(p -> 'regras') <> 14
     OR jsonb_array_length(p -> 'ultimas') <> 2 THEN
    RAISE EXCEPTION 'T10 painel errado: %', p; END IF;
  IF admin_ajuda_estafeta_configurar(NULL, 500) ->> 'error' <> 'max_dia_fora_de_1_a_200' THEN RAISE EXCEPTION 'T10 aceitou 500'; END IF;
  IF (admin_ajuda_estafeta_configurar(true, 25) ->> 'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION 'T10 não configurou'; END IF;
  p := admin_ajuda_estafeta_painel(1);
  IF (p ->> 'ligado')::boolean IS NOT TRUE OR (p ->> 'max_dia')::int <> 25 THEN RAISE EXCEPTION 'T10 configuração não ficou: %', p; END IF;
  IF admin_ajuda_estafeta_regra_gravar('Tema Mau!', 'x', NULL, 'resposta curta demais?', false, true, 1) ->> 'error' <> 'tema_invalido' THEN
    RAISE EXCEPTION 'T10 aceitou tema inválido'; END IF;
  IF (admin_ajuda_estafeta_regra_gravar('saco_termico', 'Saco térmico', ARRAY[' Mochila ', 'saco termico', ''],
        'Leva sempre o saco térmico fechado e limpo.', false, true, 15) ->> 'ok')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION 'T10 não gravou regra nova'; END IF;
  IF (SELECT tema FROM ajuda_estafeta_regra_para('esqueci a mochila em casa')) <> 'saco_termico' THEN
    RAISE EXCEPTION 'T10 regra nova não responde'; END IF;
  IF (SELECT count(*) FROM admin_audit_log WHERE action IN ('ajuda_ia_estafeta_configurada', 'ajuda_ia_estafeta_regra_gravada')) <> 2 THEN
    RAISE EXCEPTION 'T10 auditoria em falta'; END IF;
  RAISE NOTICE 'T10 ok: painel barrado ao estafeta; admin vê 2 perguntas/2 a pessoa/1 não ajudou/14 regras; liga e limita 1–200; regra nova responde; 2 linhas de auditoria';
END $$;

ROLLBACK;
\echo '== depois do ROLLBACK (nada ficou):'
SELECT 'conversas=' || (SELECT count(*) FROM ajuda_estafeta_conversas)
    || ' reclamacoes=' || (SELECT count(*) FROM complaints)
    || ' interruptor=' || (SELECT value::text FROM platform_settings WHERE key = 'feature_ajuda_ia_estafeta')
    || ' regras=' || (SELECT count(*) FROM ajuda_estafeta_regras) AS estado;

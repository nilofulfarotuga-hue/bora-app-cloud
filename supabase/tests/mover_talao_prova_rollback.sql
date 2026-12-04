-- Prova do "mover talão" (missão mover-talao-2026-12-04), SEM deixar rasto:
-- cola-se a seguir ao conteúdo da migração 20261204070000_mover_talao.sql e corre tudo
-- numa só transação que acaba em RAISE EXCEPTION -> fica tudo desfeito (funções novas,
-- pedidos de prova, talões, carteira, pedidos à rede do pg_net).
--
-- Pedidos de prova = cópias dos dois pedidos reais do Fuku Sushi de 03/12 (nigiri 2d9cfd27
-- e sashimi accc11c5, mesma cliente, dinheiro), com o estafeta de teste "Rui Teste E2E".
--   C1  Caso Fuku: talão do sashimi (11,65) gravado no nigiri -> mover para o sashimi.
--   C2  Clientes diferentes, cartão: talão do B (14,00) gravado no A -> mover; o B tinha
--       a Sopa Miso em falta no rascunho -> 2,50 voltam à carteira do cliente do B.
--   C3  Painel: o admin move (com motivo) e a sessão volta a ser a do admin.
--   C4  Recusas: entregue, destino já com talão, outro estafeta, sem sessão, sem motivo.
DO $prova$
DECLARE
  v_rui   uuid := '320d716e-0dd8-4c7f-a5e7-009426319efd';  -- "Rui Teste E2E"
  v_outro uuid;                                              -- outro estafeta qualquer
  v_admin uuid;
  v_cli2  uuid := 'b2643287-9e48-4a32-ac46-875e48e2a849';  -- "Teste percurso"
  v_nig   text := '2d9cfd27-9c58-4a63-872c-487badc9d9a4';  -- Fuku T4 Nigiri (base)
  v_sas   text := 'accc11c5-9554-4163-a1f3-fcde6214828c';  -- Fuku T2 Sashimi (base)
  n text := gen_random_uuid()::text;  s text := gen_random_uuid()::text;
  a text := gen_random_uuid()::text;  b text := gen_random_uuid()::text;
  a3 text := gen_random_uuid()::text; b3 text := gen_random_uuid()::text;
  ent text := gen_random_uuid()::text;
  itens_n jsonb := '[{"original_item_id":"fuku-t04","original_name":"T4 Nigiri Misto","original_price_cents":1139,"original_qty":1,"status":"purchased"}]';
  itens_s jsonb := '[{"original_item_id":"fuku-t02","original_name":"T2 Sashimi Salmão, Atum e Peixe Branco","original_price_cents":1340,"original_qty":1,"status":"purchased"}]';
  c1_fecho_errado jsonb; c1_alerta jsonb; c1_destinos jsonb; c1_mover jsonb; c1_repetir jsonb;
  c1_entregar_sem text; c1_talao_certo jsonb; c1_final jsonb;
  c2_mover jsonb; c2_talao_certo jsonb; c2_final jsonb; c2_carteira jsonb;
  c3_sem_motivo jsonb; c3_mover jsonb; c3_uid_depois uuid; c3_audit int;
  c4_entregue jsonb; c4_destino_com_talao jsonb; c4_outro jsonb; c4_anon jsonb;
  v_res jsonb; v_cols text; v_x record;
BEGIN
  SELECT id INTO v_admin FROM auth.users WHERE COALESCE(raw_app_meta_data->>'role', '') = 'admin' LIMIT 1;
  SELECT user_id INTO v_outro FROM public.drivers WHERE user_id <> v_rui AND user_id IS NOT NULL LIMIT 1;

  -- Pedidos de prova (cópias, ainda na loja, por pagar). Só as colunas normais
  -- (a "total" é calculada pela própria tabela).
  SELECT string_agg(quote_ident(column_name), ', ' ORDER BY ordinal_position) INTO v_cols
    FROM information_schema.columns
   WHERE table_schema = 'public' AND table_name = 'orders' AND is_generated = 'NEVER';
  -- A Fuku pode estar fechada à hora da prova: só nesta cópia salta-se a trava da loja fechada.
  PERFORM set_config('app.parceiro_chama_estafeta', 'on', true);
  FOR v_x IN
    SELECT x.*, to_jsonb(o) AS base_j, o.items AS base_items, o.user_id::text AS base_user
      FROM (VALUES (n,  v_nig, 'driverAccepted', 'cash', NULL::uuid, false),
                   (s,  v_sas, 'driverAccepted', 'cash', NULL::uuid, false),
                   (a,  v_nig, 'driverAccepted', 'card', v_cli2,     false),
                   (b,  v_sas, 'driverAccepted', 'card', NULL::uuid, true),
                   (a3, v_nig, 'driverAccepted', 'cash', NULL::uuid, false),
                   (b3, v_sas, 'driverAccepted', 'cash', NULL::uuid, false),
                   (ent, v_sas, 'delivered',     'cash', NULL::uuid, false)) x(id, base, st, pm, cli, miso)
      JOIN public.orders o ON o.id = x.base
  LOOP
    EXECUTE format('INSERT INTO public.orders (%s) SELECT %s FROM jsonb_populate_record(NULL::public.orders, $1)',
                   v_cols, v_cols)
      USING v_x.base_j || jsonb_build_object(
        'id', v_x.id, 'status', v_x.st, 'is_purchase_finalized', false,
        'assigned_driver_id', v_rui::text, 'current_driver_offer_id', NULL,
        'final_purchase_value', NULL, 'purchase_flow_version', NULL, 'catalog_price_gap_cents', NULL,
        'payment_method', v_x.pm, 'user_id', COALESCE(v_x.cli::text, v_x.base_user),
        'items', CASE WHEN v_x.miso THEN v_x.base_items || '[{"name":"Sopa Miso","price":2.5,"quantity":1,"basePrice":2.17,"productId":"prova-miso","purchaseStatus":"pending"}]'::jsonb ELSE v_x.base_items END,
        'delivered_at', NULL, 'created_at', now());
  END LOOP;
  PERFORM set_config('app.parceiro_chama_estafeta', '', true);

  -- Rascunho da compra do B: a Sopa Miso não havia (chave = productId#0).
  INSERT INTO public.order_purchase_drafts (order_id, driver_uid, itens, extras, bag_count)
  VALUES (b, v_rui, '{"prova-miso#0":{"s":"unavailable"}}'::jsonb, '[]'::jsonb, NULL);

  -- Sessão do estafeta Rui.
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_rui, 'role', 'authenticated')::text, true);

  ---------------------------------------------------------------- C1 caso Fuku
  -- O estafeta grava o talão do SASHIMI (11,65) no pedido do NIGIRI.
  c1_fecho_errado := public.finalizar_talao_nao_parceiro(n, 'prova/talao-sashimi.jpg', 1165, itens_n, NULL);
  -- O robô lê o talão: "02 Sashimi TAKE AWAY" -> alerta "parece do outro pedido".
  UPDATE public.order_receipts_v2 SET receipt_parsed = '{"lines":[{"name":"02 Sashimi TAKE AWAY","qty":1,"unit_price_cents":1165}]}'::jsonb
   WHERE order_id = n;
  SELECT jsonb_build_object('parece_de_sashimi', a.parece_de = s, 'pontos', a.pontos) INTO c1_alerta
    FROM public.viagem_talao_alertas a JOIN public.order_receipts_v2 r ON r.id = a.receipt_id
   WHERE r.order_id = n AND a.resolvido_em IS NULL;
  c1_destinos := public.estafeta_talao_destinos(n);
  c1_mover := public.estafeta_mover_talao(n, s, NULL, itens_s, NULL);
  c1_repetir := public.estafeta_mover_talao(n, s, NULL, itens_s, NULL);
  -- O nigiri ficou sem talão: não se entrega até tirar o talão certo.
  BEGIN
    UPDATE public.orders SET status = 'delivered' WHERE id = n;
    c1_entregar_sem := 'ENTREGOU SEM TALÃO (ERRO DA PROVA)';
  EXCEPTION WHEN OTHERS THEN c1_entregar_sem := SQLERRM; END;
  -- O estafeta tira o talão certo do nigiri (9,90): a mesma função de sempre.
  c1_talao_certo := public.finalizar_talao_nao_parceiro(n, 'prova/talao-nigiri.jpg', 990, '[]'::jsonb, NULL);
  c1_final := jsonb_build_object('nigiri', public._talao_contas(n), 'sashimi', public._talao_contas(s));

  ---------------------------------------------------------------- C2 clientes diferentes, cartão
  PERFORM public.finalizar_talao_nao_parceiro(a, 'prova/talao-do-b.jpg', 1400,
    '[{"original_item_id":"fuku-t04","original_name":"T4 Nigiri Misto","original_price_cents":1139,"original_qty":1,"status":"purchased"}]'::jsonb, NULL);
  c2_mover := public.estafeta_mover_talao(a, b);   -- sem itens: usa o rascunho do B
  c2_talao_certo := public.finalizar_talao_nao_parceiro(a, 'prova/talao-do-a.jpg', 990, '[]'::jsonb, NULL);
  c2_final := jsonb_build_object('a', public._talao_contas(a), 'b', public._talao_contas(b));
  SELECT jsonb_agg(jsonb_build_object('pedido', CASE w.related_order_id WHEN a THEN 'A' ELSE 'B' END,
                                      'cliente_certo', w.user_id = (SELECT user_id FROM public.orders WHERE id = w.related_order_id),
                                      'cents', w.amount_cents, 'motivo', w.reason))
    INTO c2_carteira FROM public.wallet_transactions w WHERE w.related_order_id IN (a, b);

  ---------------------------------------------------------------- C3 painel (admin)
  PERFORM public.finalizar_talao_nao_parceiro(a3, 'prova/talao-do-b3.jpg', 1200, itens_n, NULL);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role', 'authenticated')::text, true);
  c3_sem_motivo := public.admin_mover_talao(a3, b3, '');
  c3_mover := public.admin_mover_talao(a3, b3, 'Prova: o robô viu que o talão é do B');
  c3_uid_depois := auth.uid();
  SELECT count(*) INTO c3_audit FROM public.admin_audit_log
   WHERE action = 'receipt_moved' AND details->>'de' = a3 AND admin_id = v_admin;

  ---------------------------------------------------------------- C4 recusas
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_rui, 'role', 'authenticated')::text, true);
  c4_entregue := public.estafeta_mover_talao(ent, s);
  c4_destino_com_talao := public.estafeta_mover_talao(s, n);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_outro, 'role', 'authenticated')::text, true);
  c4_outro := public.estafeta_mover_talao(s, n);
  PERFORM set_config('request.jwt.claims', '', true);
  c4_anon := public.estafeta_mover_talao(s, n);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_rui, 'role', 'authenticated')::text, true);

  v_res := jsonb_build_object(
    'C1_fuku', jsonb_build_object(
      '1_talao_errado_no_nigiri', jsonb_build_object('ok', c1_fecho_errado->'ok', 'status', c1_fecho_errado->'status',
                                                     'reembolso', c1_fecho_errado->'reimbursement_status'),
      '2_alerta', c1_alerta,
      '3_destinos', (SELECT jsonb_agg(jsonb_build_object('e_o_sashimi', d->>'order_id' = s, 'pode', d->'pode', 'pontos', d->'pontos', 'erro', d->'erro'))
                       FROM jsonb_array_elements(c1_destinos->'destinos') d),
      '3_origem_pontos', c1_destinos->'origem'->'pontos',
      '4_mover', jsonb_build_object('ok', c1_mover->'ok', 'erro', c1_mover->'erro', 'mensagem', c1_mover->'mensagem',
                                    'antes', c1_mover->'contas'->'antes', 'depois', c1_mover->'contas'->'depois',
                                    'fecho_destino', c1_mover->'fecho'),
      '5_repetir_idempotente', jsonb_build_object('ok', c1_repetir->'ok', 'idempotente', c1_repetir->'idempotente',
                                                  'mesmo_movimento', c1_repetir->'movimento_id' = c1_mover->'movimento_id'),
      '6_entregar_nigiri_sem_talao', c1_entregar_sem,
      '7_talao_certo_do_nigiri', jsonb_build_object('ok', c1_talao_certo->'ok', 'idempotent', c1_talao_certo->'idempotent'),
      '8_final', c1_final,
      '9_alerta_resolvido', NOT EXISTS (SELECT 1 FROM public.viagem_talao_alertas al
                                          JOIN public.order_receipts_v2 r ON r.id = al.receipt_id
                                         WHERE r.order_id = s AND al.resolvido_em IS NULL),
      '10_historico', (SELECT count(*) FROM public.talao_movimentos WHERE de_order_id = n AND para_order_id = s)),
    'C2_clientes_diferentes_cartao', jsonb_build_object(
      'mover', jsonb_build_object('ok', c2_mover->'ok', 'erro', c2_mover->'erro', 'mensagem', c2_mover->'mensagem',
                                  'antes', c2_mover->'contas'->'antes', 'depois', c2_mover->'contas'->'depois',
                                  'fecho_destino', c2_mover->'fecho'),
      'talao_certo_do_a', c2_talao_certo->'ok',
      'final', c2_final,
      'carteira', c2_carteira),
    'C3_painel', jsonb_build_object(
      'sem_motivo', c3_sem_motivo->'erro',
      'mover', jsonb_build_object('ok', c3_mover->'ok', 'erro', c3_mover->'erro', 'mensagem', c3_mover->'mensagem',
                                  'b3_status', (SELECT status FROM public.orders WHERE id = b3),
                                  'talao_no_b3', EXISTS (SELECT 1 FROM public.order_receipts_v2 WHERE order_id = b3)),
      'sessao_voltou_ao_admin', c3_uid_depois = v_admin,
      'auditoria', c3_audit),
    'C4_recusas', jsonb_build_object(
      'entregue', c4_entregue->'erro',
      'destino_ja_com_talao', c4_destino_com_talao->'erro',
      'outro_estafeta', c4_outro->'erro',
      'sem_sessao', c4_anon->'erro'),
    'md5_funcoes', (SELECT jsonb_object_agg(p.proname, md5(p.prosrc)) FROM pg_proc p
                     JOIN pg_namespace ns ON ns.oid = p.pronamespace
                    WHERE ns.nspname = 'public' AND p.proname IN ('_talao_contas', '_talao_pode_mover',
                          '_talao_destinos', '_talao_mover', 'estafeta_talao_destinos', 'estafeta_mover_talao',
                          'admin_talao_destinos', 'admin_mover_talao', 'admin_talao_movimentos')));

  RAISE EXCEPTION 'PROVA_MOVER_TALAO %', v_res;
END
$prova$;

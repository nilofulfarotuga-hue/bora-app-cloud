-- B22 · afirmações da prova LOCAL. Cada bloco rebenta (ERROR) se a regra falhar.
-- Papéis (JWT de brincar, como o PostgREST os põe):
--   d1 = dono da loja-1 (coluna user_) · d2 = dono da loja-2 (coluna user_id)
--   c1, c2 = clientes que já compraram na loja-1 · c3 = cliente só da loja-2 · anon · admin
-- Cada passo com sessão corre numa transação com
--   set local role authenticated; set local request.jwt.claims = '{"sub": ..., "role": "authenticated"}';
-- O PRONTO (passo 8) corre em ROLLBACK: DO $$ ... RAISE EXCEPTION 'RESULT %' ... $$ — nada fica.
\set ON_ERROR_STOP 1

\echo '== 1. Interruptores nascem DESLIGADOS; limites; RLS ligada'
do $$ begin
  assert (select value from platform_settings where key = 'feature_agradecer_cliente') = 'false'::jsonb, 'agradecer devia nascer false';
  assert (select value from platform_settings where key = 'feature_cupoes_loja') = 'false'::jsonb, 'cupões devia nascer false';
  assert (select value from platform_settings where key = 'cupoes_loja_desconto_no_pagamento') = 'false'::jsonb, 'pagamento devia nascer false';
  assert (select value from platform_settings where key = 'cupoes_loja_max_valor_cents') = '1000'::jsonb, 'máximo 10 €';
  assert (select bool_and(relrowsecurity) from pg_class where oid in ('public.parceiro_agradecimentos'::regclass,
          'public.cupoes_loja'::regclass, 'public.cupoes_loja_clientes'::regclass)), 'RLS desligada';
  raise notice 'OK 1';
end $$;

\echo '== 2. Funções fechadas a anon; as do checkout só service_role; tabelas sem escrita direta'
do $$ declare f text; begin
  foreach f in array array['parceiro_pedidos_para_agradecer(text)', 'parceiro_agradecer_cliente(text,text)',
    'parceiro_cupao_previsto(text,integer)', 'parceiro_criar_cupao(text,text,integer,integer,integer,integer,integer,text)',
    'parceiro_cupoes_da_loja(text)', 'parceiro_desligar_cupao(uuid)', 'admin_cupoes_loja_resumo()'] loop
    assert not has_function_privilege('anon', 'public.' || f, 'execute'), 'anon executa ' || f;
    assert has_function_privilege('authenticated', 'public.' || f, 'execute'), 'authenticated não executa ' || f;
  end loop;
  foreach f in array array['cupao_loja_usar_no_pedido(uuid,text,text,integer,integer)',
    'cupao_loja_desconto_previsto(uuid,text,integer,integer)', '_cupao_loja_no_razao()', '_b22_clientes_da_loja(text,integer)'] loop
    assert not has_function_privilege('anon', 'public.' || f, 'execute'), 'anon executa ' || f;
    assert not has_function_privilege('authenticated', 'public.' || f, 'execute'), 'authenticated executa ' || f;
  end loop;
  assert has_function_privilege('service_role', 'public.cupao_loja_usar_no_pedido(uuid,text,text,integer,integer)', 'execute'), 'service_role sem checkout';
  assert not has_table_privilege('anon', 'public.cupoes_loja_clientes', 'select'), 'anon lê cupões';
  assert not has_table_privilege('authenticated', 'public.cupoes_loja_clientes', 'insert'), 'authenticated insere cupões';
  assert not has_table_privilege('authenticated', 'public.cupoes_loja', 'update'), 'authenticated muda cupões';
  assert not has_table_privilege('authenticated', 'public.parceiro_agradecimentos', 'insert'), 'authenticated insere agradecimentos';
  raise notice 'OK 2';
end $$;

\echo '== 3. Desligado: o dono não agradece nem cria cupões'
begin;
set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-0000000000d1", "role": "authenticated"}';
do $$ declare r jsonb; begin
  r := public.parceiro_agradecer_cliente('11111111-1111-1111-1111-000000000001', 'Obrigado pela preferência!');
  assert r->>'motivo' = 'desligado', 'agradecer desligado: ' || r::text;
  r := public.parceiro_criar_cupao('loja-1', 'valor', 250, null, 0, 30, 14, null);
  assert r->>'motivo' = 'desligado', 'cupão desligado: ' || r::text;
  raise notice 'OK 3 %', r;
end $$;
commit;

update platform_settings set value = 'true'::jsonb where key in ('feature_agradecer_cliente', 'feature_cupoes_loja');

\echo '== 4. AGRADECER: o dono vê os entregues dos últimos 7 dias e agradece uma vez'
begin;
set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-0000000000d1", "role": "authenticated"}';
do $$ declare r jsonb; begin
  r := public.parceiro_pedidos_para_agradecer('loja-1');
  assert (r->>'ok')::boolean, 'lista: ' || r::text;
  assert jsonb_array_length(r->'pedidos') = 1, 'só o pedido de há 2 dias (o de há 20 dias passou o prazo): ' || r::text;
  assert r->'pedidos'->0->>'cliente' = 'Ana', 'só o primeiro nome: ' || r::text;
  r := public.parceiro_agradecer_cliente('11111111-1111-1111-1111-000000000001', '  Obrigado, Ana! Volte sempre.  ');
  assert (r->>'ok')::boolean, 'agradecer: ' || r::text;
  r := public.parceiro_agradecer_cliente('11111111-1111-1111-1111-000000000001', 'Outra vez');
  assert r->>'motivo' = 'ja_agradecido', 'segunda vez: ' || r::text;
  r := public.parceiro_agradecer_cliente('11111111-1111-1111-1111-000000000004', 'Obrigado');
  assert r->>'motivo' = 'nao_entregue', 'cancelado: ' || r::text;
  r := public.parceiro_agradecer_cliente('11111111-1111-1111-1111-000000000002', 'Obrigado');
  assert r->>'motivo' = 'fora_de_prazo', 'há 20 dias: ' || r::text;
  r := public.parceiro_agradecer_cliente('11111111-1111-1111-1111-000000000003', 'Obrigado');
  assert r->>'motivo' = 'sem_permissao', 'pedido de outra loja: ' || r::text;
  r := public.parceiro_agradecer_cliente('11111111-1111-1111-1111-000000000001', 'x');
  assert r->>'motivo' = 'texto_invalido', 'texto curto: ' || r::text;
  assert (public.parceiro_pedidos_para_agradecer('loja-1')->'pedidos'->0->>'agradecido')::boolean, 'devia marcar agradecido';
  raise notice 'OK 4';
end $$;
commit;

\echo '== 5. O cliente recebe a mensagem nas notificações; os outros não'
begin;
set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-0000000000c1", "role": "authenticated"}';
do $$ begin
  assert (select count(*) from in_app_notifications where kind = 'agradecimento_loja'
           and title = 'Mensagem de Tasca da Prova' and body = 'Obrigado, Ana! Volte sempre.') = 1, 'c1 devia ter a mensagem';
  assert (select count(*) from parceiro_agradecimentos) = 1, 'c1 vê o seu agradecimento';
  raise notice 'OK 5a c1: %', (select title || ' — ' || body from in_app_notifications where kind = 'agradecimento_loja');
end $$;
commit;
begin;
set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-0000000000c2", "role": "authenticated"}';
do $$ begin
  assert (select count(*) from in_app_notifications) = 0, 'c2 não devia ver nada';
  assert (select count(*) from parceiro_agradecimentos) = 0, 'c2 não vê agradecimentos dos outros';
  raise notice 'OK 5b';
end $$;
commit;

\echo '== 5c. REVISÃO 06/12: cupões ligados mas desconto no pagamento DESLIGADO -> recusa, sem aviso a ninguém'
begin;
set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-0000000000d1", "role": "authenticated"}';
do $$ declare r jsonb; begin
  r := public.parceiro_criar_cupao('loja-1', 'valor', 250, null, 0, 30, 14, null);
  assert r->>'motivo' = 'pagamento_desligado', 'sem checkout não se promete desconto: ' || r::text;
  raise notice 'OK 5c %', r;
end $$;
commit;
do $$ begin
  assert (select count(*) from cupoes_loja) = 0, 'não devia nascer cupão';
  assert (select count(*) from cupoes_loja_clientes) = 0, 'não devia haver cupões por cliente';
  assert (select count(*) from in_app_notifications where kind = 'cupao_loja') = 0, 'nenhum cliente devia ser avisado';
  raise notice 'OK 5c sem cupão e sem aviso';
end $$;

-- Para provar o resto da criação, liga-se o desconto no pagamento (como ficará depois do
-- "autorizo" + checkout ligado) e volta-se a desligar logo a seguir ao 6b.
update platform_settings set value = 'true'::jsonb where key = 'cupoes_loja_desconto_no_pagamento';

\echo '== 6. CUPÕES: o dono cria um cupão de 2,50 € para quem já comprou (30 dias)'
begin;
set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-0000000000d1", "role": "authenticated"}';
do $$ declare r jsonb; begin
  r := public.parceiro_cupao_previsto('loja-1', 30);
  assert (r->>'clientes')::int = 2, 'c1 e c2 compraram na loja-1: ' || r::text;
  assert (public.parceiro_cupao_previsto('loja-1', 7)->>'clientes')::int = 1, 'nos últimos 7 dias só c1';
  r := public.parceiro_criar_cupao('loja-1', 'valor', 2000, null, 0, 30, 14, null);
  assert r->>'motivo' = 'valor_invalido', '20 € passa o máximo: ' || r::text;
  r := public.parceiro_criar_cupao('loja-1', 'pct', null, 50, 0, 30, 14, null);
  assert r->>'motivo' = 'valor_invalido', '50 % passa o máximo: ' || r::text;
  r := public.parceiro_criar_cupao('loja-1', 'valor', 250, null, 1000, 30, 0, null);
  assert r->>'motivo' = 'dados_invalidos', 'validade 0: ' || r::text;
  r := public.parceiro_criar_cupao('loja-1', 'valor', 250, null, 1000, 30, 14, 'Obrigado por voltar');
  assert (r->>'ok')::boolean and (r->>'destinatarios')::int = 2, 'criar: ' || r::text;
  r := public.parceiro_cupoes_da_loja('loja-1');
  assert jsonb_array_length(r->'cupoes') = 1 and (r->'cupoes'->0->>'enviados')::int = 2, 'lista: ' || r::text;
  assert (select count(*) from cupoes_loja_clientes) = 0, 'a loja NÃO vê quem recebeu';
  assert (select count(*) from cupoes_loja) = 1, 'a loja vê o seu cupão';
  raise notice 'OK 6 %', r->'cupoes'->0;
end $$;
commit;

begin;
set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-0000000000d2", "role": "authenticated"}';
do $$ declare r jsonb; begin
  r := public.parceiro_criar_cupao('loja-1', 'valor', 250, null, 0, 30, 14, null);
  assert r->>'motivo' = 'sem_permissao', 'outro dono criou na loja-1: ' || r::text;
  assert (select count(*) from cupoes_loja) = 0, 'outro dono vê cupões da loja-1';
  raise notice 'OK 6b';
end $$;
commit;

update platform_settings set value = 'false'::jsonb where key = 'cupoes_loja_desconto_no_pagamento';

\echo '== 7. O cliente vê o SEU cupão e o aviso; quem não comprou não'
begin;
set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-0000000000c1", "role": "authenticated"}';
do $$ begin
  assert (select count(*) from cupoes_loja_clientes where estado = 'ativo') = 1, 'c1 devia ter 1 cupão';
  assert (select count(*) from cupoes_loja) = 1, 'c1 vê o cupão que recebeu';
  assert (select count(*) from in_app_notifications where kind = 'cupao_loja') = 1, 'c1 devia ter o aviso';
  raise notice 'OK 7a aviso: %', (select title || ' — ' || body from in_app_notifications where kind = 'cupao_loja');
end $$;
commit;
begin;
set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-0000000000c3", "role": "authenticated"}';
do $$ begin
  assert (select count(*) from cupoes_loja_clientes) = 0, 'c3 não comprou na loja-1';
  assert (select count(*) from cupoes_loja) = 0, 'c3 não vê o cupão';
  raise notice 'OK 7b';
end $$;
commit;

\echo '== 8. Checkout com o interruptor de pagamento DESLIGADO: o cupão não desconta'
do $$ declare r jsonb; begin
  r := public.cupao_loja_usar_no_pedido('00000000-0000-0000-0000-0000000000c1', 'loja-1', 'qualquer', 1400, 1700);
  assert not (r->>'used')::boolean, 'não devia gastar: ' || r::text;
  assert public.cupao_loja_desconto_previsto('00000000-0000-0000-0000-0000000000c1', 'loja-1', 1400, 1700) = 0, 'previsto devia ser 0';
  raise notice 'OK 8 %', r;
end $$;

\echo '== 9. PRONTO (em ROLLBACK): cupão de teste aplicado num pedido de teste, com a linha no acerto'
do $$
declare
  v_pedido text := '22222222-2222-2222-2222-000000000005';
  v_antes jsonb;
  v_depois jsonb;
  r jsonb;
  v_prev int;
begin
  begin
    update platform_settings set value = 'true'::jsonb where key = 'cupoes_loja_desconto_no_pagamento';
    -- Pedido de teste da c1 na loja-1: produtos 14,00 €, total 17,00 €, cartão.
    insert into orders (id, user_id, status, restaurant_id, is_partner_store, order_type, payment_method,
                        payment_status, customer_name, subtotal, total, created_at, is_test_order)
    values (v_pedido, '00000000-0000-0000-0000-0000000000c1', 'created', 'loja-1', true, 'partnerRestaurant',
            'card', 'pending', 'Ana Prova', 14.00, 17.00, now(), false);
    v_antes := public.compute_partner_weekly_settlement('loja-1', now(), false);

    -- Checkout (o que o create_order faz depois do POR-DECIDIR): prevê e gasta.
    v_prev := public.cupao_loja_desconto_previsto('00000000-0000-0000-0000-0000000000c1', 'loja-1', 1400, 1700);
    assert v_prev = 250, 'previsto devia ser 250: ' || v_prev;
    assert public.cupao_loja_desconto_previsto('00000000-0000-0000-0000-0000000000c1', 'loja-1', 900, 1200) = 0,
      'abaixo do mínimo de 10 € não desconta';
    r := public.cupao_loja_usar_no_pedido('00000000-0000-0000-0000-0000000000c1', 'loja-1', v_pedido, 1400, 1700);
    assert (r->>'used')::boolean and (r->>'desconto_cents')::int = 250, 'usar: ' || r::text;
    -- ATENÇÃO (revisão 06/12): o valor cobrado NÃO sai de nenhum create_order/quote — esses
    -- ainda não chamam o cupão (POR-DECIDIR). Aqui o 14,50 é posto À MÃO, a imitar o desenho
    -- do POR-DECIDIR (cupão somado ao crédito de menu: 17,00 − 2,50). O que este passo prova é
    -- o resto: gastar o cupão, a linha no razão e o acerto da loja.
    update orders set menu_credit_applied_cents = 250, final_total = 14.50, payment_status = 'paid',
                      status = 'driverAccepted' where id = v_pedido;
    r := public.cupao_loja_usar_no_pedido('00000000-0000-0000-0000-0000000000c1', 'loja-1', 'outro-pedido', 1400, 1700);
    assert not (r->>'used')::boolean, 'o mesmo cupão não se usa duas vezes: ' || r::text;

    -- Na entrega o post_order_to_ledger (produção, intocado) põe a parte da loja; aqui à mão: 11,20 €.
    insert into ledger_entries (user_id, user_type, order_id, amount, type, reference)
    values ('loja-1', 'restaurant', v_pedido::uuid, 11.20, 'earning', 'order_delivered');
    update orders set status = 'delivered', delivered_at = now() where id = v_pedido;

    assert (select amount from cupoes_loja_razao where order_id = v_pedido) = -2.50,
      'devia haver a linha de -2,50 na cupoes_loja_razao';
    assert (select count(*) from ledger_entries where order_id = v_pedido::uuid and type <> 'earning') = 0,
      'o ledger_entries não recebe linha do cupão (versão sem DROP)';
    update orders set status = 'delivered' where id = v_pedido; -- repetir não duplica
    assert (select count(*) from cupoes_loja_razao where order_id = v_pedido) = 1, 'duplicou';

    v_depois := public.compute_partner_weekly_settlement('loja-1', now(), true);
    assert (v_depois->>'cupoes_loja_total')::numeric = -2.50, 'acerto sem a linha: ' || v_depois::text;
    assert (v_depois->>'net_balance')::numeric = (v_antes->>'net_balance')::numeric + 11.20 - 2.50,
      'líquido devia ser +11,20 − 2,50: ' || v_depois::text;
    assert (v_depois->>'cartao_fidelidade_total')::numeric = 0, 'fidelidade mexida';
    assert (select cupoes_loja_total from partner_weekly_settlements where partner_id = 'loja-1') = -2.50,
      'coluna persistida sem a linha';
    assert (select estado from cupoes_loja_clientes where usado_no_order_id = v_pedido) = 'usado', 'estado';
    assert (select sum(desconto_cents) from cupoes_loja_clientes where estado = 'usado') = 250, 'resumo do descontado';

    raise exception 'RESULT %', jsonb_build_object(
      'pedido', v_pedido, 'desconto_cents', 250, 'cobrado_posto_a_mao', 14.50,
      'razao_cupao_loja', (select amount from cupoes_loja_razao where order_id = v_pedido),
      'acerto_antes', v_antes->'net_balance', 'acerto_depois', v_depois->'net_balance',
      'cupoes_loja_total', v_depois->'cupoes_loja_total', 'direction', v_depois->'direction');
  exception when raise_exception then
    if sqlerrm not like 'RESULT %' then raise; end if;
    raise notice 'OK 9 PRONTO %', sqlerrm;
  end;
end $$;

\echo '== 9b. Depois do ROLLBACK nada ficou'
do $$ begin
  assert (select count(*) from ledger_entries) = 0, 'ficou razão';
  assert (select count(*) from cupoes_loja_razao) = 0, 'ficou razão do cupão';
  assert (select count(*) from partner_weekly_settlements) = 0, 'ficou acerto';
  assert (select count(*) from orders where id = '22222222-2222-2222-2222-000000000005') = 0, 'ficou o pedido de teste';
  assert (select value from platform_settings where key = 'cupoes_loja_desconto_no_pagamento') = 'false'::jsonb, 'ficou ligado';
  assert (select count(*) from cupoes_loja_clientes where estado = 'ativo') = 2, 'os cupões voltaram a ativos';
  raise notice 'OK 9b';
end $$;

\echo '== 10. Pedido cancelado devolve o cupão (em ROLLBACK)'
do $$ declare r jsonb; begin
  begin
    update platform_settings set value = 'true'::jsonb where key = 'cupoes_loja_desconto_no_pagamento';
    insert into orders (id, user_id, status, restaurant_id, is_partner_store, order_type, payment_method, payment_status, subtotal, total)
    values ('22222222-2222-2222-2222-000000000006', '00000000-0000-0000-0000-0000000000c2', 'created', 'loja-1', true,
            'partnerRestaurant', 'card', 'paid', 30.00, 33.00);
    r := public.cupao_loja_usar_no_pedido('00000000-0000-0000-0000-0000000000c2', 'loja-1', '22222222-2222-2222-2222-000000000006', 3000, 3300);
    assert (r->>'used')::boolean, 'usar c2: ' || r::text;
    update orders set status = 'cancelled' where id = '22222222-2222-2222-2222-000000000006';
    assert (select estado from cupoes_loja_clientes where user_id = '00000000-0000-0000-0000-0000000000c2') = 'ativo',
      'o cupão devia voltar';
    assert (select count(*) from ledger_entries) = 0, 'cancelado não põe linha no razão';
    assert (select count(*) from cupoes_loja_razao) = 0, 'cancelado não põe linha no razão do cupão';
    raise exception 'RESULT cancelado devolve o cupão';
  exception when raise_exception then
    if sqlerrm not like 'RESULT %' then raise; end if;
    raise notice 'OK 10 %', sqlerrm;
  end;
end $$;

\echo '== 11. Desligar o cupão: os por usar deixam de valer'
begin;
set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-0000000000d1", "role": "authenticated"}';
do $$ declare r jsonb; begin
  r := public.parceiro_desligar_cupao((select id from cupoes_loja limit 1));
  assert (r->>'ok')::boolean, 'desligar: ' || r::text;
  raise notice 'OK 11a %', r;
end $$;
commit;
do $$ begin
  update platform_settings set value = 'true'::jsonb where key = 'cupoes_loja_desconto_no_pagamento';
  assert (select count(*) from cupoes_loja_clientes where estado = 'anulado') = 2, 'deviam ficar anulados';
  assert public.cupao_loja_desconto_previsto('00000000-0000-0000-0000-0000000000c1', 'loja-1', 1400, 1700) = 0,
    'cupão desligado não desconta';
  update platform_settings set value = 'false'::jsonb where key = 'cupoes_loja_desconto_no_pagamento';
  raise notice 'OK 11b';
end $$;

\echo '== 12. anon não chega a nada; admin vê o resumo; dono não vê o do admin'
begin;
set local role anon;
do $$ begin
  begin
    perform public.parceiro_cupoes_da_loja('loja-1');
    raise exception 'anon executou';
  exception when insufficient_privilege then null;
  end;
  raise notice 'OK 12a anon recusado';
end $$;
commit;
begin;
set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-00000000000a", "role": "authenticated"}';
do $$ declare r jsonb; begin
  r := public.admin_cupoes_loja_resumo();
  assert jsonb_array_length(r->'cupoes') = 1 and (r->>'agradecimentos_30d')::int = 1, 'admin: ' || r::text;
  assert r->'cupoes'->0->>'loja' = 'Tasca da Prova', 'nome da loja';
  assert (select count(*) from cupoes_loja_clientes) = 2, 'admin vê os cupões dos clientes';
  raise notice 'OK 12b admin %', r->'cupoes'->0->>'loja';
end $$;
commit;
begin;
set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-0000000000d1", "role": "authenticated"}';
do $$ begin
  begin
    perform public.admin_cupoes_loja_resumo();
    raise exception 'dono viu o resumo do admin';
  exception when insufficient_privilege then null;
  end;
  raise notice 'OK 12c';
end $$;
commit;

\echo '== 13. O remendo do acerto é aditivo: o que lá estava continua'
do $$ declare d text := pg_get_functiondef('public.compute_partner_weekly_settlement(text,timestamptz,boolean)'::regprocedure); begin
  assert position('v_fidelidade' in d) > 0 and position('embalagem_total' in d) > 0, 'tirou coisas';
  assert (length(d) - length(replace(d, 'v_cupoes_loja numeric := 0', ''))) / length('v_cupoes_loja numeric := 0') = 1,
    'remendo aplicado mais de uma vez';
  assert position('v_embalagem + v_fidelidade + v_cupoes_loja - v_cash_partner' in d) > 0, 'líquido sem o cupão';
  raise notice 'OK 13';
end $$;

\echo '== TUDO OK'

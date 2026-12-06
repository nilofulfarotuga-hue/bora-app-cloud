-- B20 · afirmações da prova LOCAL. Cada bloco rebenta (ERROR) se a regra falhar.
-- Papéis (JWT de brincar, como o PostgREST os põe):
--   d1 = dono de DUAS lojas (loja-1 pela coluna user_, loja-3 pela user_id)
--   d2 = dono da loja-2 · f1 = funcionário SEM dinheiro nem menu · f2 = gerente com tudo
--   c  = cliente · anon · admin
-- Cada passo corre numa transação com
--   set local role authenticated; set local request.jwt.claims = '{"sub": ..., "role": "authenticated"}';
\set ON_ERROR_STOP 1

\echo '== 1. Interruptor nasce DESLIGADO; limite 10; RLS ligada'
do $$ begin
  assert (select value from platform_settings where key = 'feature_equipa_lojas') = 'false'::jsonb, 'interruptor devia nascer false';
  assert (select value from platform_settings where key = 'equipa_max_membros') = '10'::jsonb, 'limite devia ser 10';
  assert (select relrowsecurity from pg_class where oid = 'public.restaurant_members'::regclass), 'RLS desligada';
  raise notice 'OK 1';
end $$;

\echo '== 2. Funções fechadas a anon'
do $$ declare f text; begin
  foreach f in array array['equipa_convidar(text,text,boolean,boolean,boolean)', 'equipa_aceitar(uuid)',
    'equipa_retirar(uuid)', 'equipa_atualizar(uuid,boolean,boolean,boolean)', 'equipa_minhas_lojas()',
    'equipa_meus_convites()', 'equipa_resumo_dinheiro(text,integer)', 'equipa_pode(text,text)', 'equipa_e_dono(text)'] loop
    assert not has_function_privilege('anon', 'public.' || f, 'execute'), 'anon executa ' || f;
    assert has_function_privilege('authenticated', 'public.' || f, 'execute'), 'authenticated não executa ' || f;
  end loop;
  assert not has_table_privilege('anon', 'public.restaurant_members', 'select'), 'anon lê a tabela';
  assert not has_table_privilege('authenticated', 'public.restaurant_members', 'insert'), 'authenticated insere direto';
  assert not has_table_privilege('authenticated', 'public.restaurant_members', 'update'), 'authenticated atualiza direto';
  raise notice 'OK 2';
end $$;

\echo '== 3. Desligado: o dono não consegue convidar'
begin;
set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-0000000000d1", "role": "authenticated"}';
do $$ declare r jsonb; begin
  r := public.equipa_convidar('loja-1', 'funcionario@prova.local', true, false, false);
  assert r->>'motivo' = 'desligado', 'desligado devia recusar: ' || r::text;
  raise notice 'OK 3 %', r;
end $$;
commit;

update platform_settings set value = 'true'::jsonb where key = 'feature_equipa_lojas';

\echo '== 4. Várias lojas: o dono vê as DUAS (user_ e user_id) no "trocar de loja"'
begin;
set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-0000000000d1", "role": "authenticated"}';
do $$ begin
  assert (select array_agg(restaurant_id order by restaurant_id) from equipa_minhas_lojas()) = array['loja-1', 'loja-3'],
    'devia ver loja-1 e loja-3';
  assert (select bool_and(papel = 'dono') from equipa_minhas_lojas()), 'papel devia ser dono';
  raise notice 'OK 4 %', (select string_agg(restaurant_id || ':' || papel, ', ') from equipa_minhas_lojas());
end $$;
commit;

\echo '== 5. O dono convida: funcionário sem dinheiro nem menu; gerente com tudo'
begin;
set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-0000000000d1", "role": "authenticated"}';
do $$ declare r jsonb; begin
  r := public.equipa_convidar('loja-1', '  Funcionario@Prova.local ', true, false, false);
  assert (r->>'ok')::boolean, 'convite f1: ' || r::text;
  r := public.equipa_convidar('loja-1', 'gerente@prova.local', true, true, true);
  assert (r->>'ok')::boolean, 'convite f2: ' || r::text;
  r := public.equipa_convidar('loja-1', 'nao-e-email', true, false, false);
  assert r->>'motivo' = 'email_invalido', 'email inválido passou: ' || r::text;
  r := public.equipa_convidar('loja-1', 'dono@prova.local', true, false, false);
  assert r->>'motivo' = 'e_o_dono', 'o dono convidou-se: ' || r::text;
  assert (select count(*) from restaurant_members) = 2, 'o dono devia ver 2 membros';
  raise notice 'OK 5 email guardado: %', (select string_agg(email, ', ' order by email) from restaurant_members);
end $$;
commit;

\echo '== 6. Outro dono não convida para a loja-1 nem vê a equipa dela'
begin;
set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-0000000000d2", "role": "authenticated"}';
do $$ declare r jsonb; begin
  r := public.equipa_convidar('loja-1', 'intruso@prova.local', true, true, true);
  assert r->>'motivo' = 'sem_permissao', 'outro dono convidou: ' || r::text;
  assert (select count(*) from restaurant_members) = 0, 'outro dono vê a equipa da loja-1';
  raise notice 'OK 6';
end $$;
commit;

\echo '== 7. Só o convidado aceita (o cliente não consegue aceitar o convite dele)'
begin;
set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-00000000000c", "role": "authenticated"}';
do $$ declare r jsonb; v uuid; begin
  select id into v from restaurant_members where email = 'funcionario@prova.local';
  assert v is null, 'o cliente vê o convite de outro';
  r := public.equipa_aceitar((select id from public.restaurant_members limit 1));
  assert r->>'motivo' = 'nao_existe', 'cliente aceitou: ' || r::text;
  raise notice 'OK 7';
end $$;
commit;
-- (o cliente não tem linhas visíveis, por isso o id acima é null: aceitar(null) também recusa)

\echo '== 8. Funcionário e gerente veem o convite e aceitam'
begin;
set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-0000000000f1", "role": "authenticated"}';
do $$ declare r jsonb; v uuid; begin
  select id into v from equipa_meus_convites();
  assert v is not null, 'funcionário não vê o convite';
  r := public.equipa_aceitar(v);
  assert (r->>'ok')::boolean and r->>'restaurant_id' = 'loja-1', 'aceitar f1: ' || r::text;
  raise notice 'OK 8a %', r;
end $$;
commit;
begin;
set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-0000000000f2", "role": "authenticated"}';
do $$ declare r jsonb; begin
  r := public.equipa_aceitar((select id from equipa_meus_convites() limit 1));
  assert (r->>'ok')::boolean, 'aceitar f2: ' || r::text;
  raise notice 'OK 8b %', r;
end $$;
commit;

\echo '== 9. PRONTO: RLS com o JWT do FUNCIONÁRIO SEM acesso ao dinheiro'
begin;
set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-0000000000f1", "role": "authenticated"}';
do $$ declare r jsonb; rd jsonb; n integer; begin
  -- 9a. só vê a SUA linha da equipa (não vê o gerente nem as permissões dele)
  assert (select count(*) from restaurant_members) = 1, 'funcionário vê mais do que a sua linha';
  assert (select email from restaurant_members) = 'funcionario@prova.local', 'linha errada';
  -- 9b. não lê as vendas pela função do dinheiro
  rd := public.equipa_resumo_dinheiro('loja-1', 30);
  assert rd->>'motivo' = 'sem_permissao' and not (rd ? 'vendas'), 'funcionário viu dinheiro: ' || rd::text;
  -- 9c. nem direto na tabela de pedidos (RLS de orders, intocada; políticas
  -- SELECT copiadas de produção — o dono lê, ver 9c-dono abaixo)
  select count(*) into n from orders;
  assert n = 0, 'funcionário lê orders direto';
  -- 9d. não muda as próprias permissões
  r := public.equipa_atualizar((select id from restaurant_members), true, true, true);
  assert r->>'motivo' = 'sem_permissao', 'funcionário deu-se dinheiro: ' || r::text;
  -- 9e. não mexe no menu (sem pode_menu)
  update products set price = 1 where id = 'prato-1';
  get diagnostics n = row_count;
  assert n = 0, 'funcionário sem menu mudou um prato';
  -- 9f. não convida ninguém
  r := public.equipa_convidar('loja-1', 'amigo@prova.local', true, true, true);
  assert r->>'motivo' = 'sem_permissao', 'funcionário convidou: ' || r::text;
  -- 9g. no "trocar de loja" vê a loja-1 como equipa, sem dinheiro
  assert (select papel = 'equipa' and pode_pedidos and not pode_dinheiro and not pode_menu
            from equipa_minhas_lojas() where restaurant_id = 'loja-1'), 'lojas do funcionário erradas';
  raise notice 'OK 9 funcionário: 1 linha, dinheiro=%, orders=%, prato intocado', rd, n;
end $$;
-- 9h. escrever direto na tabela rebenta (sem privilégio)
do $$ begin
  begin
    insert into restaurant_members (restaurant_id, email, pode_dinheiro, estado) values ('loja-1', 'x@prova.local', true, 'ativo');
    raise exception 'FALHOU: funcionário inseriu direto';
  exception when insufficient_privilege then raise notice 'OK 9h insert direto recusado';
  end;
end $$;
commit;
\echo '== 9c-dono. Controlo: com as mesmas políticas, o dono LÊ os pedidos da loja-1'
begin;
set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-0000000000d1", "role": "authenticated"}';
do $$ declare n integer; begin
  select count(*) into n from orders where restaurant_id = 'loja-1';
  assert n = 3, 'o dono devia ler os 3 pedidos da loja-1 (a RLS de brincar não prova nada): ' || n;
  select count(*) into n from orders where restaurant_id = 'loja-2';
  assert n = 0, 'o dono leu pedidos de outra loja';
  raise notice 'OK 9c-dono lê 3 pedidos da loja-1 e 0 da loja-2';
end $$;
commit;
do $$ begin
  assert (select price from products where id = 'prato-1') = 12.5, 'o prato mudou';
  assert (select not pode_dinheiro from restaurant_members where email = 'funcionario@prova.local'), 'permissão mudou';
end $$;

\echo '== 10. Gerente com dinheiro e menu: vê as vendas entregues e muda o prato'
begin;
set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-0000000000f2", "role": "authenticated"}';
do $$ declare r jsonb; n integer; begin
  r := public.equipa_resumo_dinheiro('loja-1', 30);
  assert (r->>'ok')::boolean and (r->>'vendas')::numeric = 32.50 and (r->>'pedidos')::int = 2, 'gerente: ' || r::text;
  update products set name = 'Bacalhau à Brás (grande)' where id = 'prato-1';
  get diagnostics n = row_count;
  assert n = 1, 'gerente com menu não mudou o prato';
  update products set name = 'Roubada' where id = 'prato-2';
  get diagnostics n = row_count;
  assert n = 0, 'gerente mexeu no prato de outra loja';
  raise notice 'OK 10 loja-1: %', r;
  r := public.equipa_resumo_dinheiro('loja-2', 30);
  assert r->>'motivo' = 'sem_permissao', 'gerente viu dinheiro de outra loja';
end $$;
commit;

\echo '== 11. O dono vê o dinheiro das DUAS lojas (user_ e user_id) e atualiza permissões'
begin;
set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-0000000000d1", "role": "authenticated"}';
do $$ declare r jsonb; begin
  r := public.equipa_resumo_dinheiro('loja-1', 30);
  assert (r->>'vendas')::numeric = 32.50, 'dono loja-1: ' || r::text;
  r := public.equipa_resumo_dinheiro('loja-3', 30);
  assert (r->>'ok')::boolean, 'dono pela user_id: ' || r::text;
  r := public.equipa_atualizar((select id from restaurant_members where email = 'funcionario@prova.local'), null, true, null);
  assert (r->>'ok')::boolean, 'atualizar: ' || r::text;
  assert (select pode_menu and not pode_dinheiro from restaurant_members where email = 'funcionario@prova.local'), 'permissões erradas';
  raise notice 'OK 11';
end $$;
commit;

\echo '== 12. Retirar: o dono tira o gerente; ele perde o acesso logo'
begin;
set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-0000000000d1", "role": "authenticated"}';
do $$ declare r jsonb; begin
  r := public.equipa_retirar((select id from restaurant_members where email = 'gerente@prova.local'));
  assert (r->>'ok')::boolean, 'retirar: ' || r::text;
end $$;
commit;
begin;
set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-0000000000f2", "role": "authenticated"}';
do $$ declare r jsonb; begin
  r := public.equipa_resumo_dinheiro('loja-1', 30);
  assert r->>'motivo' = 'sem_permissao', 'retirado ainda vê dinheiro';
  assert not exists (select 1 from equipa_minhas_lojas()), 'retirado ainda tem a loja';
  r := public.equipa_aceitar((select id from restaurant_members limit 1));
  assert r->>'motivo' = 'retirado', 'retirado voltou a aceitar: ' || r::text;
  raise notice 'OK 12';
end $$;
commit;

\echo '== 13. Desligar o interruptor corta o acesso da equipa (o dono continua)'
update platform_settings set value = 'false'::jsonb where key = 'feature_equipa_lojas';
begin;
set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-0000000000f1", "role": "authenticated"}';
do $$ declare n integer; begin
  assert not exists (select 1 from equipa_minhas_lojas()), 'desligado e o funcionário tem a loja';
  update products set price = 2 where id = 'prato-1';
  get diagnostics n = row_count;
  assert n = 0, 'desligado e o funcionário muda o menu';
  raise notice 'OK 13';
end $$;
commit;
begin;
set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-0000000000d1", "role": "authenticated"}';
do $$ begin
  assert (select count(*) from equipa_minhas_lojas()) = 2, 'o dono perdeu as lojas';
  raise notice 'OK 13b dono continua com 2 lojas';
end $$;
commit;

\echo '== 14. anon não chega a nada; admin vê tudo'
begin;
set local role anon;
set local request.jwt.claims = '{"role": "anon"}';
do $$ begin
  begin
    perform public.equipa_minhas_lojas();
    raise exception 'FALHOU: anon executou';
  exception when insufficient_privilege then raise notice 'OK 14a anon recusado';
  end;
end $$;
commit;
begin;
set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-00000000000a", "role": "authenticated"}';
do $$ begin
  assert (select count(*) from restaurant_members) = 2, 'admin devia ver 2';
  raise notice 'OK 14b admin vê %', (select count(*) from restaurant_members);
end $$;
commit;

\echo '== TUDO OK'

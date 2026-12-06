-- nota-90 B19 — afirmações da prova local (corre depois da PROPOSTA aplicada duas vezes).
-- Cada bloco lança erro se a afirmação falhar (ON_ERROR_STOP=1 pára tudo).
\set ON_ERROR_STOP 1

-- 1. Interruptor nasce DESLIGADO e o rodapé existe.
do $$ begin
  assert (select value from public.platform_settings where key = 'feature_talao_cozinha') = 'false'::jsonb,
    'feature_talao_cozinha devia nascer false';
  assert (select value #>> '{}' from public.platform_settings where key = 'talao_cozinha_rodape') = 'Obrigado! Bora',
    'rodapé em falta';
  raise notice 'OK 1: feature_talao_cozinha=false e rodapé presente';
end $$;

-- 2. RLS ligada e funções fechadas a anon.
do $$ begin
  assert (select relrowsecurity from pg_class where oid = 'public.talao_cozinha_registo'::regclass), 'RLS desligada';
  assert not has_function_privilege('anon', 'public.talao_registar_impressao(text,text,text,boolean)', 'execute'),
    'anon pode registar';
  assert not has_function_privilege('anon', 'public.admin_talao_resumo(integer)', 'execute'), 'anon pode ler resumo';
  assert has_function_privilege('authenticated', 'public.talao_registar_impressao(text,text,text,boolean)', 'execute'),
    'authenticated não pode registar';
  assert not has_table_privilege('anon', 'public.talao_cozinha_registo', 'select'), 'anon lê a tabela';
  assert not has_table_privilege('authenticated', 'public.talao_cozinha_registo', 'insert'), 'authenticated escreve direto';
  assert not has_table_privilege('authenticated', 'public.talao_cozinha_registo', 'update'), 'authenticated altera direto';
  assert not has_table_privilege('authenticated', 'public.talao_cozinha_registo', 'delete'), 'authenticated apaga direto';
  assert not has_table_privilege('authenticated', 'public.talao_cozinha_registo', 'truncate'), 'authenticated esvazia';
  assert not has_sequence_privilege('authenticated', 'public.talao_cozinha_registo_id_seq', 'usage'), 'authenticated usa a sequência';
  raise notice 'OK 2: RLS ligada, anon fechado, escrita só pela função';
end $$;

-- 3. Dono da loja A regista impressões da loja dele (pedido, teste, automática).
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select public.talao_registar_impressao('loja-a', 'pedido-a1', 'navegador', true);
select public.talao_registar_impressao('loja-a', null, 'teste', false);
select public.talao_registar_impressao('loja-a', 'pedido-a1', 'ficheiro', false);
do $$ begin
  assert (select count(*) from public.talao_cozinha_registo) = 3, 'dono A devia ver as 3 dele';
  raise notice 'OK 3: dono A registou e vê 3 impressões';
end $$;

-- 4. Dono A NÃO regista na loja B, nem pedido de outra loja, nem via inventada.
do $$ begin
  begin
    perform public.talao_registar_impressao('loja-b', null, 'navegador', false);
    raise exception 'FALHOU: dono A registou na loja B';
  exception when insufficient_privilege then null; end;
  begin
    perform public.talao_registar_impressao('loja-a', 'pedido-b1', 'navegador', false);
    raise exception 'FALHOU: pedido de outra loja aceite';
  exception when insufficient_privilege then null; end;
  begin
    perform public.talao_registar_impressao('loja-a', null, 'pombo-correio', false);
    raise exception 'FALHOU: via inventada aceite';
  exception when invalid_parameter_value then null; end;
  begin
    perform public.admin_talao_resumo(30);
    raise exception 'FALHOU: dono A leu o resumo do admin';
  exception when insufficient_privilege then null; end;
  raise notice 'OK 4: loja alheia, pedido alheio, via inventada e resumo admin recusados';
end $$;

-- 5. Dono B regista uma e só vê a dele (RLS).
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000b2';
select public.talao_registar_impressao('loja-b', 'pedido-b1', 'sistema', false);
do $$ begin
  assert (select count(*) from public.talao_cozinha_registo) = 1, 'dono B devia ver só 1';
  raise notice 'OK 5: dono B vê só a impressão dele';
end $$;

-- 5b. Dono só pela coluna user_ (loja C) também regista e vê a dele.
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c3';
select public.talao_registar_impressao('loja-c', null, 'teste', false);
do $$ begin
  assert (select count(*) from public.talao_cozinha_registo) = 1, 'dono C (user_) devia ver só 1';
  begin
    insert into public.talao_cozinha_registo (restaurant_id, via) values ('loja-c', 'teste');
    raise exception 'FALHOU: insert direto aceite';
  exception when insufficient_privilege then null; end;
  raise notice 'OK 5b: dono pela coluna user_ regista e vê a dele; insert direto recusado';
end $$;

-- 6. Sem sessão: recusado.
reset request.jwt.claim.sub;
do $$ begin
  begin
    perform public.talao_registar_impressao('loja-a', null, 'navegador', false);
    raise exception 'FALHOU: sem sessão registou';
  exception when insufficient_privilege then null; end;
  raise notice 'OK 6: sem sessão recusado';
end $$;

-- 7. Admin vê o resumo por loja com as contas certas.
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000ad';
do $$
declare a record; b record;
begin
  select * into a from public.admin_talao_resumo(30) where restaurant_id = 'loja-a';
  select * into b from public.admin_talao_resumo(30) where restaurant_id = 'loja-b';
  assert a.nome = 'Loja A' and a.impressoes = 3 and a.automaticas = 1 and a.testes = 1, 'resumo loja A errado';
  assert b.impressoes = 1 and b.automaticas = 0 and b.testes = 0, 'resumo loja B errado';
  assert (select count(*) from public.talao_cozinha_registo) = 5, 'admin devia ver as 5';
  raise notice 'OK 7: resumo do admin certo (A: 3 impressões, 1 sozinha, 1 teste; B: 1)';
end $$;
reset role;

-- @@REVERTER@@
do $$ begin
  assert to_regclass('public.talao_cozinha_registo') is null, 'tabela ficou depois de reverter';
  assert to_regprocedure('public.admin_talao_resumo(integer)') is null, 'função ficou depois de reverter';
  assert not exists (select 1 from public.platform_settings where key in ('feature_talao_cozinha', 'talao_cozinha_rodape')),
    'chaves ficaram depois de reverter';
  raise notice 'OK 8: o bloco COMO SE REVERTE apaga tudo o que a PROPOSTA criou';
end $$;
-- @@PROPOSTA@@
do $$ begin
  assert to_regclass('public.talao_cozinha_registo') is not null, 'reaplicar falhou';
  raise notice 'OK 9: a PROPOSTA volta a aplicar-se por cima depois de revertida';
end $$;

-- B17 · afirmações da prova LOCAL. Cada bloco rebenta (ERROR) se a regra falhar.
-- Papéis: serviço (Edge Function), dono da loja-1, outro dono, cliente, anon, admin.
\set ON_ERROR_STOP 1

create or replace function pg_temp.como(p_role text, p_uid text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    json_build_object('role', p_role, 'sub', p_uid)::text, false);
  perform set_config('request.jwt.claim.sub', coalesce(p_uid, ''), false);
  perform set_config('request.jwt.claim.role', p_role, false);
end $$;

\echo '== 1. Interruptor nasce DESLIGADO; ração 20'
do $$ begin
  assert (select value from platform_settings where key = 'feature_menu_ia_descricoes') = 'false'::jsonb, 'interruptor devia nascer false';
  assert (select value from platform_settings where key = 'menu_ia_racao_diaria') = '20'::jsonb, 'ração devia ser 20';
  assert (select classe from ia_robos_regra where robo = 'edge-descricao-menu') = 'pessoas', 'robô sem regra';
  assert (select value ? 'edge-descricao-menu' from platform_settings where key = 'claude_robos'), 'robô fora de claude_robos';
  raise notice 'OK 1';
end $$;

\echo '== 2. Desligado: o serviço não consegue guardar sugestão'
do $$ begin perform pg_temp.como('service_role', null); end $$;
set role service_role;
do $$ declare r jsonb; begin
  r := public.menu_ia_guardar_sugestao('prato-1', 'Texto', '{}', 'claude-haiku-5-5');
  assert (r->>'ok')::boolean = false and r->>'motivo' = 'desligado', 'desligado devia recusar: ' || r::text;
  raise notice 'OK 2 %', r;
end $$;
reset role;

update platform_settings set value = 'true'::jsonb where key = 'feature_menu_ia_descricoes';
do $$ begin perform pg_temp.como('service_role', null); end $$;

\echo '== 3. Ligado: o serviço guarda a sugestão (etiquetas filtradas)'
set role service_role;
do $$ declare r jsonb; begin
  r := public.menu_ia_reservar('prato-1');
  assert (r->>'ok')::boolean and (r->>'usadas')::int = 1, 'reservar falhou: ' || r::text;
  r := public.menu_ia_guardar_sugestao('prato-1',
        '  Bacalhau desfiado com batata palha, ovo e salsa, como se faz em Lisboa.  ',
        array['vegetariano', 'Picante', 'inventada', 'picante'], 'claude-haiku-5-5');
  assert (r->>'ok')::boolean, 'devia guardar: ' || r::text;
  assert r->'etiquetas' = '["picante", "vegetariano"]'::jsonb, 'etiquetas mal filtradas: ' || r::text;
  raise notice 'OK 3 %', r;
end $$;
reset role;

\echo '== 4. PRONTO (parte 1): a SUGERIDA é invisível ao cliente'
do $$ begin perform pg_temp.como('authenticated', '00000000-0000-0000-0000-00000000000c'); end $$;
set role authenticated;
do $$ begin
  assert (select description from products where id = 'prato-1') = 'Bacalhau', 'o prato mudou antes de aprovar';
  assert (select count(*) from menu_ia_sugestoes) = 0, 'o cliente vê sugestões';
  raise notice 'OK 4 cliente vê description=% e 0 sugestões', (select description from products where id = 'prato-1');
end $$;
reset role;
do $$ begin perform pg_temp.como('anon', null); end $$;
set role anon;
do $$ begin
  begin
    perform count(*) from menu_ia_sugestoes;
    raise exception 'anon conseguiu ler menu_ia_sugestoes';
  exception when insufficient_privilege then raise notice 'OK 4b anon sem acesso à tabela'; end;
  begin
    perform public.menu_ia_aprovar(gen_random_uuid(), 'x', '{}');
    raise exception 'anon conseguiu chamar menu_ia_aprovar';
  exception when insufficient_privilege then raise notice 'OK 4c anon sem acesso a menu_ia_aprovar'; end;
  assert (select description from products where id = 'prato-1') = 'Bacalhau', 'anon vê texto sugerido';
end $$;
reset role;

\echo '== 5. Outro dono não vê nem aprova; cliente não guarda sugestões'
do $$ begin perform pg_temp.como('authenticated', '00000000-0000-0000-0000-0000000000d2'); end $$;
set role authenticated;
do $$ declare v uuid := (select id from public.menu_ia_sugestoes limit 1); r jsonb; begin
  assert v is null, 'outro dono vê a sugestão';
  r := public.menu_ia_aprovar((select id from public.menu_ia_sugestoes limit 1), 'x', '{}');
  assert (r->>'ok')::boolean = false, 'outro dono aprovou';
  begin
    perform public.menu_ia_guardar_sugestao('prato-1', 'falso', '{}', 'x');
    raise exception 'authenticated chamou menu_ia_guardar_sugestao';
  exception when insufficient_privilege then raise notice 'OK 5 guardar_sugestao fechado a authenticated'; end;
  begin
    insert into public.menu_ia_sugestoes (product_id, restaurant_id, descricao_sugerida) values ('prato-3', 'loja-2', 'x');
    raise exception 'authenticated inseriu direto';
  exception when insufficient_privilege then raise notice 'OK 5b sem insert direto'; end;
end $$;
reset role;
-- o outro dono não aprova a sugestão da loja-1 (com o id verdadeiro)
do $$ declare v uuid := (select id from public.menu_ia_sugestoes where product_id = 'prato-1' and estado = 'sugerido'); r jsonb; begin
  perform pg_temp.como('authenticated', '00000000-0000-0000-0000-0000000000d2');
  execute 'set local role authenticated';
  r := public.menu_ia_aprovar(v, 'roubado', '{}');
  assert r->>'motivo' = 'nao_e_a_tua_loja', 'outro dono aprovou: ' || r::text;
  raise notice 'OK 5c outro dono recusado: %', r;
end $$;

\echo '== 6. O dono vê a sugestão, corrige e APROVA'
do $$ begin perform pg_temp.como('authenticated', '00000000-0000-0000-0000-0000000000d1'); end $$;
set role authenticated;
do $$ declare v uuid; r jsonb; begin
  select id into v from public.menu_ia_sugestoes where product_id = 'prato-1' and estado = 'sugerido';
  assert v is not null, 'o dono não vê a sugestão';
  assert (public.menu_ia_pode_pedir('loja-1')->>'usadas')::int = 1, 'ração mal contada';
  r := public.menu_ia_aprovar(v, 'Bacalhau desfiado com batata palha, ovo e salsa.', array['picante', 'xpto']);
  assert (r->>'ok')::boolean, 'aprovar falhou: ' || r::text;
  r := public.menu_ia_aprovar(v, 'outra vez', '{}');
  assert r->>'motivo' = 'ja_decidida', 'aprovou duas vezes';
  raise notice 'OK 6';
end $$;
reset role;

\echo '== 7. PRONTO (parte 2): a descrição APROVADA é visível ao cliente; foto intocada'
do $$ begin perform pg_temp.como('authenticated', '00000000-0000-0000-0000-00000000000c'); end $$;
set role authenticated;
do $$ declare p record; begin
  select * into p from products where id = 'prato-1';
  assert p.description = 'Bacalhau desfiado com batata palha, ovo e salsa.', 'cliente não vê a aprovada';
  assert p.diet_tags = array['picante'] and p.diet_tags_source = 'parceiro', 'etiquetas mal gravadas';
  assert p.photo_url = 'https://exemplo/foto-real-1.jpg', 'a foto real mudou';
  raise notice 'OK 7 cliente vê: % %', p.description, p.diet_tags;
end $$;
reset role;

\echo '== 8. Nova sugestão substitui a pendente; rejeitar não muda o prato'
do $$ begin perform pg_temp.como('service_role', null); end $$;
set role service_role;
select (public.menu_ia_reservar('prato-2'))->>'ok' as r1;
select (public.menu_ia_guardar_sugestao('prato-2', 'Alface, tomate e pepino.', array['vegetariano'], 'h'))->>'ok' as s1;
select (public.menu_ia_reservar('prato-2'))->>'ok' as r2;
select (public.menu_ia_guardar_sugestao('prato-2', 'Alface, tomate, pepino e cebola.', array['vegetariano'], 'h'))->>'ok' as s2;
reset role;
do $$ begin perform pg_temp.como('authenticated', '00000000-0000-0000-0000-0000000000d1'); end $$;
set role authenticated;
do $$ declare v uuid; r jsonb; begin
  assert (select count(*) from public.menu_ia_sugestoes where product_id = 'prato-2' and estado = 'sugerido') = 1, 'mais de uma pendente';
  assert (select count(*) from public.menu_ia_sugestoes where product_id = 'prato-2' and estado = 'substituido') = 1, 'a antiga não ficou substituida';
  select id into v from public.menu_ia_sugestoes where product_id = 'prato-2' and estado = 'sugerido';
  r := public.menu_ia_rejeitar(v);
  assert (r->>'ok')::boolean, 'rejeitar falhou';
  assert (select description from products where id = 'prato-2') is null, 'rejeitar mudou o prato';
  raise notice 'OK 8';
end $$;
reset role;

\echo '== 9. Ração: com ração 3, a 4.a chamada do dia é recusada ANTES do Claude'
update platform_settings set value = '3'::jsonb where key = 'menu_ia_racao_diaria';
do $$ begin perform pg_temp.como('service_role', null); end $$;
set role service_role;
do $$ declare r jsonb; begin
  r := public.menu_ia_reservar('prato-2');
  assert (r->>'ok')::boolean = false and r->>'motivo' = 'racao_esgotada', 'ração não travou: ' || r::text;
  raise notice 'OK 9 %', r;
end $$;
reset role;

\echo '== 9b. Chamada que não deu sugestão (IA sem texto / gravar falhou) também gasta a ração'
update platform_settings set value = '4'::jsonb where key = 'menu_ia_racao_diaria';
do $$ begin perform pg_temp.como('service_role', null); end $$;
set role service_role;
do $$ declare r jsonb; n int := (select count(*) from public.menu_ia_sugestoes); begin
  r := public.menu_ia_reservar('prato-2');
  assert (r->>'ok')::boolean and (r->>'usadas')::int = 4, 'reservar falhou: ' || r::text;
  -- (o Claude não devolveu JSON: nada é gravado)
  assert (select count(*) from public.menu_ia_sugestoes) = n, 'gravou sugestão sem querer';
  r := public.menu_ia_reservar('prato-2');
  assert (r->>'ok')::boolean = false and r->>'motivo' = 'racao_esgotada', 'chamada falhada não gastou ração: ' || r::text;
  raise notice 'OK 9b %', r;
end $$;
reset role;

\echo '== 10. Admin vê tudo'
do $$ begin perform pg_temp.como('authenticated', '00000000-0000-0000-0000-00000000000a'); end $$;
set role authenticated;
do $$ begin
  assert (select count(*) from public.menu_ia_sugestoes) = 3, 'admin não vê tudo';
  raise notice 'OK 10 admin vê % sugestões', (select count(*) from public.menu_ia_sugestoes);
end $$;
reset role;

\echo '== 11. Funções: nenhuma aberta a anon; RLS ligada'
do $$ begin
  assert not has_function_privilege('anon', 'public.menu_ia_aprovar(uuid,text,text[])', 'execute'), 'aprovar aberto a anon';
  assert not has_function_privilege('anon', 'public.menu_ia_rejeitar(uuid)', 'execute'), 'rejeitar aberto a anon';
  assert not has_function_privilege('anon', 'public.menu_ia_pode_pedir(text)', 'execute'), 'pode_pedir aberto a anon';
  assert not has_function_privilege('anon', 'public.menu_ia_guardar_sugestao(text,text,text[],text)', 'execute'), 'guardar aberto a anon';
  assert not has_function_privilege('authenticated', 'public.menu_ia_guardar_sugestao(text,text,text[],text)', 'execute'), 'guardar aberto a authenticated';
  assert not has_function_privilege('anon', 'public._menu_ia_dono(text)', 'execute'), '_dono aberto a anon';
  assert not has_function_privilege('anon', 'public.menu_ia_reservar(text)', 'execute'), 'reservar aberto a anon';
  assert not has_function_privilege('authenticated', 'public.menu_ia_reservar(text)', 'execute'), 'reservar aberto a authenticated';
  assert not has_table_privilege('authenticated', 'public.menu_ia_pedidos', 'select'), 'pedidos legíveis por authenticated';
  assert not has_table_privilege('authenticated', 'public.menu_ia_pedidos', 'insert'), 'pedidos graváveis por authenticated';
  assert (select relrowsecurity from pg_class where oid = 'public.menu_ia_pedidos'::regclass), 'RLS desligada em pedidos';
  assert (select relrowsecurity from pg_class where oid = 'public.menu_ia_sugestoes'::regclass), 'RLS desligada';
  raise notice 'OK 11';
end $$;

\echo 'TUDO A PASSAR'

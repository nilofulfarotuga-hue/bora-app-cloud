-- nota-90 B34 — prova LOCAL da proposta (Postgres de usar e deitar fora; NÃO é produção).
-- Correr com 02_correr_prova_local.sh. Qualquer falha pára com erro.
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
create or replace function pg_temp.confere(p_o_que text, p_ok boolean) returns text language plpgsql as $$
begin
  if p_ok is not true then raise exception 'FALHOU: %', p_o_que; end if;
  return 'OK    ' || p_o_que;
end $$;

\echo == aplicar a PROPOSTA (1.ª vez) ==
\i :proposta
\echo == aplicar a PROPOSTA (2.ª vez: tem de dar o mesmo) ==
\i :proposta

select pg_temp.confere('definição que já existia (max=5) não mudou', value = '5'::jsonb) from public.platform_settings where key = 'prato_cidade_max_resultados';
select pg_temp.confere('feature_prato_da_cidade nasce false', value = 'false'::jsonb) from public.platform_settings where key = 'feature_prato_da_cidade';
select pg_temp.confere('nível 2 = 13,00 €', (value ->> '2')::int = 1300) from public.platform_settings where key = 'prato_cidade_nivel_preco_cents';
select pg_temp.confere('uma política em cada tabela, mesmo aplicada 2 vezes', count(*) = 2) from pg_policies where tablename in ('prato_cidade_referencias', 'prato_cidade_pesquisas');
select pg_temp.confere('RLS ligada nas duas tabelas', count(*) = 2) from pg_class where relname in ('prato_cidade_referencias', 'prato_cidade_pesquisas') and relrowsecurity;
select pg_temp.confere('anon sem acesso às tabelas', not has_table_privilege('anon', 'public.prato_cidade_referencias', 'select') and not has_table_privilege('anon', 'public.prato_cidade_pesquisas', 'select'));

\echo == cliente normal não vê nem escreve; admin escreve e lê ==
set role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000000a","role":"authenticated","app_metadata":{"role":"client"}}', false);
do $$ begin
  begin
    insert into public.prato_cidade_referencias (prato, preco_cents) values ('cozido', 1000);
    raise exception 'FALHOU: cliente escreveu uma referência';
  exception when insufficient_privilege then null; end;
end $$;
select pg_temp.confere('cliente não escreve referências', true);
select pg_temp.confere('cliente não lê pesquisas', count(*) = 0) from public.prato_cidade_pesquisas;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000ad","role":"authenticated","app_metadata":{"role":"admin"}}', false);
insert into public.prato_cidade_referencias (prato, preco_cents, restaurante) values ('cozido à portuguesa', 1450, 'Tasca');
select pg_temp.confere('admin escreve e fica quem foi', atualizado_por = '00000000-0000-0000-0000-0000000000ad') from public.prato_cidade_referencias;
reset role;
insert into public.prato_cidade_pesquisas (prato, preco_aprox_cents) values ('cozido à portuguesa', 1450);
set role authenticated;
select pg_temp.confere('admin lê as pesquisas', count(*) = 1) from public.prato_cidade_pesquisas;
reset role;
do $$ begin
  begin
    insert into public.prato_cidade_referencias (prato, preco_cents) values ('cozido', 10);
    raise exception 'FALHOU: aceitou 0,10 €';
  exception when check_violation then null; end;
end $$;
select pg_temp.confere('preço de referência fora dos limites é recusado', true);
delete from public.prato_cidade_referencias;
delete from public.prato_cidade_pesquisas;

\echo == bloco de prova do cabeçalho (rollback) ==
\set ON_ERROR_STOP off
\i :bloco_prova
\set ON_ERROR_STOP on
select pg_temp.confere('o bloco de prova não deixou nada gravado', (select count(*) from public.prato_cidade_referencias) = 0 and (select count(*) from public.prato_cidade_pesquisas) = 0);

\echo == reverter (bloco do cabeçalho) ==
\i :reverter
select pg_temp.confere('reverter tirou as tabelas', to_regclass('public.prato_cidade_referencias') is null and to_regclass('public.prato_cidade_pesquisas') is null);
select pg_temp.confere('reverter tirou as definições', count(*) = 0) from public.platform_settings where key like 'feature_prato%' or key like 'prato_cidade%';
\echo == FIM: todas as verificações passaram ==

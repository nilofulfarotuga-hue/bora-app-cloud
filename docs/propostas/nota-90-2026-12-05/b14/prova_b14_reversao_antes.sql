-- B14 · prova da REVERSÃO, passo 1 (revisor de dinheiro, 05/12/2026):
-- fotografia do esquema ANTES de aplicar a PROPOSTA (funções com o corpo e as
-- permissões, tabelas, restrições e políticas do esquema public).
\set ON_ERROR_STOP on
create schema reversao;
create table reversao.funcoes as
  select p.oid::regprocedure::text as sig, md5(p.prosrc) as corpo, coalesce(p.proacl::text, '') as acl, p.prosecdef
    from pg_proc p where p.pronamespace = 'public'::regnamespace;
create table reversao.tabelas as
  select c.relname::text as nome, c.relrowsecurity
    from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'r';
create table reversao.restricoes as
  select c.conrelid::regclass::text as tabela, c.conname::text as nome, pg_get_constraintdef(c.oid) as def
    from pg_constraint c where c.connamespace = 'public'::regnamespace;
create table reversao.politicas as
  select polrelid::regclass::text as tabela, polname::text as nome from pg_policy;

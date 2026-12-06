-- (Cópia adaptada a 06/12/2026 para a versão SEM APAGAR NADA do B14: o crédito do cartão
--  passa pela função NOVA wallet_credit_gift_card, linha do tipo 'adjustment' com a chave
--  'gift_card:<id>'. A wallet_credit_generic e a restrição dos tipos ficam como em produção.)
-- B14 · prova da REVERSÃO, passo 2: depois de PROPOSTA + reverter_b14.sql o
-- esquema tem de estar IGUAL à fotografia (só sobram as 13 definições, desligadas).
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
do $$
declare
  v text;
begin
  select string_agg(d, ' | ') into v from (
    (select 'função a mais ou diferente: ' || p.oid::regprocedure::text as d
       from pg_proc p
      where p.pronamespace = 'public'::regnamespace
        and not exists (select 1 from reversao.funcoes f
                         where f.sig = p.oid::regprocedure::text and f.corpo = md5(p.prosrc)
                           and f.acl = coalesce(p.proacl::text, '') and f.prosecdef = p.prosecdef))
    union all
    (select 'função em falta: ' || f.sig from reversao.funcoes f
      where not exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace
                           and p.oid::regprocedure::text = f.sig))
    union all
    (select 'tabela a mais: ' || c.relname from pg_class c
      where c.relnamespace = 'public'::regnamespace and c.relkind = 'r'
        and not exists (select 1 from reversao.tabelas t where t.nome = c.relname::text))
    union all
    (select 'restrição diferente: ' || c.conname from pg_constraint c
      where c.connamespace = 'public'::regnamespace
        and not exists (select 1 from reversao.restricoes r
                         where r.tabela = c.conrelid::regclass::text and r.nome = c.conname::text
                           and r.def = pg_get_constraintdef(c.oid)))
    union all
    (select 'restrição em falta: ' || r.nome from reversao.restricoes r
      where not exists (select 1 from pg_constraint c where c.connamespace = 'public'::regnamespace
                           and c.conname::text = r.nome and c.conrelid::regclass::text = r.tabela))
    union all
    (select 'política a mais: ' || polname from pg_policy p
      where not exists (select 1 from reversao.politicas r where r.nome = p.polname::text and r.tabela = p.polrelid::regclass::text))
  ) x;
  if v is not null then
    raise exception 'FALHOU: a reversão não deixou o esquema como estava: %', v;
  end if;
  if exists (select 1 from public.platform_settings
              where key in ('feature_cartao_presente', 'feature_enviar_presente') and value <> 'false'::jsonb) then
    raise exception 'FALHOU: a reversão deixou um interruptor ligado';
  end if;
end $$;
select 'OK  REVERSÃO: funções (corpo e permissões), tabelas, restrições e políticas iguais ao que havia antes da PROPOSTA';
select 'OK  REVERSÃO: wallet_credit_generic nunca mudou (a de 5 parâmetros, só para postgres e service_role): '
       || (select p.oid::regprocedure::text || ' ' || p.proacl::text from pg_proc p
            where p.pronamespace = 'public'::regnamespace and p.proname = 'wallet_credit_generic');
select 'OK  REVERSÃO: os dois interruptores ficam desligados';
drop schema reversao cascade;

-- JÁ APLICADA EM PRODUÇÃO a 07/12/2026 (Claude.ai por MCP, ordem do Danilo "tudo o que for para ficar mais leve tem que fazer").
-- Regras de acesso chamavam auth.uid() uma vez POR LINHA; com (select auth.uid()) o Postgres calcula uma vez por consulta.
-- O significado é exatamente o mesmo (provado: contagens do Valdemir e do anónimo iguais às reais).
-- Cópia das regras antigas em bkp_policies_20261207 (576 linhas) para voltar atrás.
create table if not exists public.bkp_policies_20261207 as
  select schemaname, tablename, policyname, cmd, qual, with_check, now() as guardado_em from pg_policies where schemaname='public';
alter table public.bkp_policies_20261207 enable row level security;

do $$
declare r record; q text; w text; n int := 0;
begin
  for r in select * from pg_policies where schemaname='public' loop
    q := r.qual; w := r.with_check;
    if coalesce(q,'')||coalesce(w,'') !~ 'auth\.(uid|jwt|role)\(\)' then continue; end if;
    q := case when q is null then null else
      replace(replace(replace(replace(replace(replace(replace(replace(replace(q,
        '( SELECT auth.uid() AS uid)','@@U@@'),'( SELECT auth.jwt() AS jwt)','@@J@@'),'( SELECT auth.role() AS role)','@@R@@'),
        'auth.uid()','@@U@@'),'auth.jwt()','@@J@@'),'auth.role()','@@R@@'),
        '@@U@@','(select auth.uid())'),'@@J@@','(select auth.jwt())'),'@@R@@','(select auth.role())') end;
    w := case when w is null then null else
      replace(replace(replace(replace(replace(replace(replace(replace(replace(w,
        '( SELECT auth.uid() AS uid)','@@U@@'),'( SELECT auth.jwt() AS jwt)','@@J@@'),'( SELECT auth.role() AS role)','@@R@@'),
        'auth.uid()','@@U@@'),'auth.jwt()','@@J@@'),'auth.role()','@@R@@'),
        '@@U@@','(select auth.uid())'),'@@J@@','(select auth.jwt())'),'@@R@@','(select auth.role())') end;
    if q is not distinct from r.qual and w is not distinct from r.with_check then continue; end if;
    execute format('alter policy %I on %I.%I', r.policyname, r.schemaname, r.tablename)
      || case when q is not null then ' using ('||q||')' else '' end
      || case when w is not null then ' with check ('||w||')' else '' end;
    n := n + 1;
  end loop;
  raise notice 'regras atualizadas: %', n;
end $$;

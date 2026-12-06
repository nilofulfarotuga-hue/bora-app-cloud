-- Fotografia do esquema public, uma linha por objeto, ordenada (para comparar com diff).
-- Usada pelos correr_prova_b14.sh / correr_prova_b15.sh para provar:
--   (1) aplicar as partes DUAS vezes deixa tudo igual a aplicar UMA vez;
--   (2) as partes novas criam o mesmo que a PROPOSTA de 05/12, tirando as diferenças esperadas.
\pset format unaligned
\pset tuples_only on
select x from (
  select 'funcao ' || p.oid::regprocedure::text || ' corpo=' || md5(p.prosrc) || ' acl=' || coalesce(p.proacl::text, '-')
         || ' secdef=' || p.prosecdef || ' config=' || coalesce(array_to_string(p.proconfig, ','), '-') as x
    from pg_proc p where p.pronamespace = 'public'::regnamespace
  union all
  select 'tabela ' || c.relname || ' rls=' || c.relrowsecurity || ' acl=' || coalesce(c.relacl::text, '-')
    from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'S')
  union all
  select 'coluna ' || c.relname || '.' || a.attname || ' ' || format_type(a.atttypid, a.atttypmod)
         || ' notnull=' || a.attnotnull || ' def=' || coalesce(pg_get_expr(d.adbin, d.adrelid), '-')
    from pg_attribute a join pg_class c on c.oid = a.attrelid
    left join pg_attrdef d on d.adrelid = a.attrelid and d.adnum = a.attnum
   where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and a.attnum > 0 and not a.attisdropped
  union all
  select 'restricao ' || c.conrelid::regclass::text || '.' || c.conname || ' ' || pg_get_constraintdef(c.oid)
    from pg_constraint c where c.connamespace = 'public'::regnamespace
  union all
  select 'indice ' || indexrelid::regclass::text || ' ' || pg_get_indexdef(indexrelid)
    from pg_index i join pg_class c on c.oid = i.indrelid where c.relnamespace = 'public'::regnamespace
  union all
  select 'politica ' || polrelid::regclass::text || '.' || polname || ' cmd=' || polcmd::text || ' roles=' || polroles::text
         || ' using=' || coalesce(pg_get_expr(polqual, polrelid), '-') || ' check=' || coalesce(pg_get_expr(polwithcheck, polrelid), '-')
    from pg_policy
  union all
  select 'gatilho ' || tgrelid::regclass::text || '.' || tgname || ' ' || pg_get_triggerdef(oid)
    from pg_trigger where not tgisinternal
  union all
  select 'definicao ' || key || '=' || value::text from public.platform_settings
  union all
  select 'comentario ' || c.relname || ' ' || md5(coalesce(obj_description(c.oid, 'pg_class'), ''))
    from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'r'
) f order by x;

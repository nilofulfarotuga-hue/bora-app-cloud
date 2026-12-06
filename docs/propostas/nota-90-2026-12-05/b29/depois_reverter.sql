-- B29 · depois do REVERTER não pode sobrar nada do bloco.
select case when n = 0 then 'OK  depois do REVERTER nao sobra nada do B29'
            else 'FALHOU: sobram ' || n || ' objetos do B29' end
  from (select (select count(*) from pg_proc where proname like '%porta_certa%')
             + (select count(*) from pg_class where relname like 'portas_certas%')
             + (select count(*) from pg_policies where policyname like '%porta_certa%')
             + (select count(*) from public.platform_settings where key like '%porta_certa%') as n) t;

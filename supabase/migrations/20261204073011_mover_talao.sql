-- Aplicada em produção a 2026-12-04; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- NOTA: o texto aplicado é só este carregador; o conteúdo real (md5 71f52df0fb3cd029ff56a63e96ea9bb3) está em 20261204070000_mover_talao.sql.
do $x$
declare m text;
begin
  select content into m from net._http_response where id=72008 and md5(content)='71f52df0fb3cd029ff56a63e96ea9bb3';
  if m is null then raise exception 'md5_errado'; end if;
  execute m;
end $x$;

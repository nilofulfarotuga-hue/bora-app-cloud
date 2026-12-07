-- Aplicada em produção a 2026-12-04; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
do $x$
declare r record; n int;
begin
  for r in select id, md5(content) m, content from net._http_response where id in (72682,72683,72684,72685) order by id loop
    if r.m not in ('227a98ccc66999697e8e4da352720852','93b64a59f03c962478c00f758d132dc1','1a79fac061e71c79de87565eff7125ab','806f9dbdf9d0e2fb9ed187242a9d3aee') then raise exception 'md5 % %', r.id, r.m; end if;
    execute r.content;
  end loop;
  -- Revisao das fotos pela Claude.ai (04/12): marca de terceiros na foto (cadeados com o losango TSA/Travel Sentry, fita GIANTOP) -> desligados.
  update public.loja_online_produtos p set ativo = false, destaque = false, atualizado_em = now()
    from public.loja_online_nichos ni
   where ni.id = p.nicho_id and ni.slug in ('viagem-bagagem','bricolage')
     and p.imagens[1] in (
       'https://cf.cjdropshipping.com/b9cd5107-1fe3-4f79-b869-c1b0a3fbf60e.jpg',
       'https://cf.cjdropshipping.com/quick/product/2fb1c4d6-aa2a-45e2-8839-dc02fac25061.jpg',
       'https://cf.cjdropshipping.com/6b669d4b-fd47-48fc-af07-76dd5052516d.jpg');
  get diagnostics n = row_count;
  if n <> 3 then raise exception 'esperava 3 desligados, deu %', n; end if;
end $x$;

-- Aplicada em produção a 2026-12-05; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
do $x$
declare r record; n int;
begin
  for r in select id, md5(content) m, content from net._http_response where id in (76298,76299) order by id loop
    if r.m not in ('357094069ef8e66bb1c7013b94d8b470','da4e6c979e4c203b526797f89a20a626') then raise exception 'md5 % %', r.id, r.m; end if;
    execute r.content;
  end loop;
  -- Revisao das fotos pela Claude.ai (05/12): tesoura com a marca "YINLONGDAO YLD-B0407" na lamina -> desligada.
  update public.loja_online_produtos p set ativo = false, destaque = false, atualizado_em = now()
    from public.loja_online_nichos ni
   where ni.id = p.nicho_id and ni.slug = 'jardim-exterior'
     and p.imagens[1] = 'https://cf.cjdropshipping.com/1621596781987.jpg';
  get diagnostics n = row_count;
  if n <> 1 then raise exception 'esperava 1 desligado, deu %', n; end if;
  if exists (select 1 from public.loja_online_produtos p join public.loja_online_nichos ni on ni.id=p.nicho_id where ni.slug='pequenos-eletrodomesticos' and p.ativo) then
    raise exception 'C14 tem produtos ligados';
  end if;
end $x$;

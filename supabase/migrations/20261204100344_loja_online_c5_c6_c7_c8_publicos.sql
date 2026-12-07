-- Aplicada em produção a 2026-12-04; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
do $x$
declare r record; n int;
begin
  for r in select id, md5(content) m, content from net._http_response where id in (72528,72529,72530,72531) order by id loop
    if r.m not in ('d60091075db3775baf3c8ef061e6a9c2','e45e48036aa21b90f5608afcf1b74f54','f9cf6b6fec7cf686b8bd47102e6f1178','adaf8d6f8a027161a210dda769678422') then raise exception 'md5 %', r.id; end if;
    execute r.content;
  end loop;
  -- Revisao das fotos pela Claude.ai (04/12): marcas ou logotipos de terceiros na foto -> desligados.
  update public.loja_online_produtos p set ativo = false, destaque = false, atualizado_em = now()
    from public.loja_online_nichos ni
   where ni.id = p.nicho_id and ni.slug in ('desporto-fitness','acessorios-carro')
     and p.imagens[1] in (
       'https://cf.cjdropshipping.com/20200302/5986096397700.jpg',
       'https://cf.cjdropshipping.com/20200326/1036420743218.jpg',
       'https://cf.cjdropshipping.com/1618314914089.jpg',
       'https://cf.cjdropshipping.com/1621926439980.jpg',
       'https://cf.cjdropshipping.com/20190915/3016948090450.jpg',
       'https://cf.cjdropshipping.com/1623117289977.jpg',
       'https://cf.cjdropshipping.com/15139584/1121838871_1153586953.400x400.jpg',
       'https://cf.cjdropshipping.com/20200222/2648952552218.jpg');
  get diagnostics n = row_count;
  if n <> 8 then raise exception 'esperava 8 desligados, deu %', n; end if;
end $x$;

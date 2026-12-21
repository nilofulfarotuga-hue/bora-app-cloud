-- 21/12/2026, autorizado pelo Danilo (09:32, "Sim, eu autorizo"): "mais alto no mercado, corrige automaticamente; mais baixo, não".
-- (1) o robô do talão deixa de mudar o preço quando o talão é de OUTRO tamanho (ovos 24 un lidos como 18 un);
-- (2) talão que falhou a leitura é lido outra vez sozinho;
-- (3) ovos cnt-7725153 voltam a 4,93; (4) robô do site: Auchan sem atualizar preços, Continente desligado.
create or replace function public._talao_tamanhos(p text)
returns table(dim text, valor numeric) language sql immutable set search_path to 'public' as $f$
  with n as (select replace(public.f_unaccent(lower(coalesce(p,''))), ',', '.') t),
  multi as (select m[1]::numeric q, m[2]::numeric v, m[3] u from n, regexp_matches(t, '(\d+)\s*[x*]\s*(\d+(?:\.\d+)?)\s*(kg|grs|gr|g|ml|cl|lts|lt|l|m)\M', 'g') m),
  simples as (select m[1]::numeric v, m[2] u from n, regexp_matches(t, '(\d+(?:\.\d+)?)\s*(kg|grs|gr|g|ml|cl|lts|lt|l|m)\M', 'g') m),
  todos as (select v, u from simples union all select v*q, u from multi)
  select case when u in ('kg','grs','gr','g') then 'massa' else 'vol' end,
         v * case when u in ('kg','l','lt','lts') then 1000 when u='cl' then 10 else 1 end from todos
  union all select 'un', case when m[1]='1/2' then 6 else m[1]::numeric*12 end from n, regexp_matches(t, '(1/2|\d+)\s*dz\M', 'g') m
  union all select 'un', m[1]::numeric from n, regexp_matches(t, '(\d+)\s*(?:un|unid|unidades)\M', 'g') m
$f$;

create or replace function public._talao_tamanho_diferente(p_produto text, p_linha text)
returns boolean language sql immutable set search_path to 'public' as $f$
  -- true só com certeza: os dois lados têm a mesma medida e nenhum valor bate (3% de folga).
  select case when coalesce(p_produto,'') ~* '~|aprox' then false else
    exists (select 1 from public._talao_tamanhos(p_produto) a join public._talao_tamanhos(p_linha) b using (dim))
    and not exists (select 1 from public._talao_tamanhos(p_produto) a join public._talao_tamanhos(p_linha) b using (dim)
                     where abs(a.valor-b.valor) <= 0.03*greatest(a.valor,b.valor)) end
$f$;
revoke all on function public._talao_tamanhos(text) from public, anon, authenticated;
revoke all on function public._talao_tamanho_diferente(text,text) from public, anon, authenticated;

do $mig$
declare d text := pg_get_functiondef('public.catalog_price_update_from_receipt(uuid)'::regprocedure); n text; a text; b text;
begin
  if position('_talao_tamanho_diferente' in d) > 0 then return; end if;
  a := '    IF v_new_unit > v_expected AND (v_new_unit - v_expected) / v_expected <= 0.50 THEN';
  b := '    IF v_new_unit > v_expected THEN';
  if (length(d)-length(replace(d,a,'')))/length(a) <> 1 or (length(d)-length(replace(d,b,'')))/length(b) <> 1 then
    raise exception 'texto inesperado em catalog_price_update_from_receipt: nada mudado';
  end if;
  n := replace(d, a, $x$    -- 21/12/2026: talão de outro tamanho nunca muda o preço deste produto
    IF public._talao_tamanho_diferente((SELECT name FROM products WHERE id = v_prod.id), v_m->>'linha')
       OR EXISTS (SELECT 1 FROM jsonb_array_elements(CASE WHEN jsonb_typeof(v_r.receipt_parsed->'alertas_tamanho')='array' THEN v_r.receipt_parsed->'alertas_tamanho' ELSE '[]'::jsonb END) t WHERE t->>'product_id' = v_prod.id::text) THEN
      INSERT INTO catalog_price_updates
        (product_id, restaurant_id, order_id, receipt_id, old_base, new_base, confianca, linha_talao, status, decided_at, decided_by)
      VALUES (v_prod.id, v_prod.restaurant_id::text, v_order.id, p_receipt_id, ROUND(v_prod.price::numeric, 2), v_new_base,
              ROUND((v_m->>'sim')::numeric, 3), v_m->>'linha', 'rejected', now(), 'robot: tamanho diferente');
      v_absurdas := v_absurdas + 1; CONTINUE;
    END IF;

$x$ || a);
  n := replace(n, b, $x$    IF public._talao_tamanho_diferente((SELECT name FROM products WHERE id = v_prod.id), v_lines->v_bidx->>'name')
       OR EXISTS (SELECT 1 FROM jsonb_array_elements(CASE WHEN jsonb_typeof(v_r.receipt_parsed->'alertas_tamanho')='array' THEN v_r.receipt_parsed->'alertas_tamanho' ELSE '[]'::jsonb END) t WHERE t->>'product_id' = v_prod.id::text) THEN
      INSERT INTO catalog_price_updates
        (product_id, restaurant_id, order_id, receipt_id, old_base, new_base, confianca, linha_talao, status, decided_at, decided_by)
      VALUES (v_prod.id, v_prod.restaurant_id::text, v_order.id, p_receipt_id, v_expected, v_new_unit,
              ROUND(v_bsim, 3), v_lines->v_bidx->>'name', 'rejected', now(), 'robot: tamanho diferente');
      v_absurdas := v_absurdas + 1; CONTINUE;
    END IF;

$x$ || b);
  execute n;
end $mig$;

create or replace function public._cron_talao_reler() returns integer
language plpgsql security definer set search_path to 'public' as $f$
declare v_url text; v_key text; r record; n int := 0;
begin
  select decrypted_secret into v_url from vault.decrypted_secrets where name='project_url';
  select decrypted_secret into v_key from vault.decrypted_secrets where name='service_role_key';
  if v_url is null or v_key is null then return 0; end if;
  for r in select order_id from public.order_receipts_v2
            where created_at between now() - interval '70 minutes' and now() - interval '5 minutes'
              and photo_url is not null and (ocr_ran_at is null or ocr_raw_response ? 'error') limit 5 loop
    perform net.http_post(url := v_url || '/functions/v1/ocr-receipt',
      headers := jsonb_build_object('Authorization','Bearer '||v_key,'Content-Type','application/json'),
      body := jsonb_build_object('order_id', r.order_id), timeout_milliseconds := 60000);
    n := n + 1;
  end loop;
  return n;
end $f$;
revoke all on function public._cron_talao_reler() from public, anon, authenticated;
select cron.schedule('talao-reler-falhados', '9,29,49 * * * *', 'select public._cron_talao_reler();');

update public.products set price = 4.93 where id = 'cnt-7725153' and price = 6.19;
update public.catalog_price_updates set status='reverted', decided_at=now(),
  decided_by='claude-ai 21/12 (Danilo autorizou): talão de 24 ovos, produto de 18'
  where product_id='cnt-7725153' and status='applied' and new_base=6.19;

select cron.alter_job(20, active := false);
select cron.alter_job(21, command := replace(command, '"maxUpdates":500', '"maxUpdates":0')) from cron.job where jobid=21;

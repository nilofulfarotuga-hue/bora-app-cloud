-- 21/12/2026. Danilo 09:56 autorizou: repor os 827 preços do Continente que o robô do site baixou (só sobe) e
-- pôr a prateleira certa no ecrã do estafeta. O preço do cliente só muda nos 827.
set local statement_timeout = '110s';
set local lock_timeout = '5s';

create table if not exists public.bkp_precos_repor_20261221 (
  id text primary key, restaurant_id text, name text, price numeric, preco_balcao_real numeric,
  novo numeric, fonte text, copiado_em timestamptz not null default now());
alter table public.bkp_precos_repor_20261221 enable row level security;
revoke all on public.bkp_precos_repor_20261221 from public, anon, authenticated;

with g as (
  select external_id, max(preco_glovo) glovo from public.glovo_precos_continente
   where capturado_em = (select max(capturado_em) from public.glovo_precos_continente) group by 1),
h as (
  select product_id, price, changed_at, lag(price) over (partition by product_id order by changed_at, id) prev
    from public.product_price_history where restaurant_id = 'continente-guarda'),
q as (
  select distinct on (product_id) product_id, prev from h
   where price < prev and extract(hour from changed_at) = 3
     and changed_at::date in ('2026-11-02', '2026-11-09', '2026-11-16')
   order by product_id, changed_at),
c as (
  select p.id, p.restaurant_id::text rid, p.name, p.price::numeric price, p.preco_balcao_real,
         case when g.glovo is not null then 'glovo' else 'preco_anterior' end fonte,
         case when g.glovo is not null
              then floor(g.glovo/1.15*100)/100
                   + case when round((floor(g.glovo/1.15*100)/100 + 0.01)*1.15, 2) <= g.glovo then 0.01 else 0 end
              else q.prev end nb
    from public.products p
    left join g on p.id in ('cnt-' || g.external_id, 'cont-' || g.external_id)
    left join q on q.product_id = p.id
   where p.restaurant_id = 'continente-guarda' and (g.glovo is not null or q.prev is not null))
insert into public.bkp_precos_repor_20261221 (id, restaurant_id, name, price, preco_balcao_real, novo, fonte)
select distinct on (id) id, rid, name, price, preco_balcao_real, nb, fonte from c
 where nb > price and nb / nullif(price, 0) <= 1.5 order by id, nb desc
on conflict (id) do nothing;

do $chk$ declare n int; begin
  select count(*) into n from public.bkp_precos_repor_20261221;
  if n < 700 or n > 830 then raise exception 'contagem inesperada: %', n; end if;
end $chk$;

-- Fila: preço de prateleira conhecido (sem os 3% de 08/09 e sem as subidas para o Glovo de 23 e 26/10).
create table if not exists public.fila_prateleira_20261221 (
  product_id text primary key, preco numeric not null check (preco > 0), ordem int not null, estado text not null default 'espera', feito_em timestamptz);
alter table public.fila_prateleira_20261221 enable row level security;
revoke all on public.fila_prateleira_20261221 from public, anon, authenticated;
create index if not exists fila_prateleira_espera_idx on public.fila_prateleira_20261221 (ordem, product_id) where estado = 'espera';

with bk as (
  select id, price from public.bkp_precos_glovo_continente_20261026
  union all select id, price from public.bkp_precos_glovo_20261023),
rb as (
  select distinct product_id from (
    select product_id, price, changed_at, lag(price) over (partition by product_id order by changed_at, id) prev
      from public.product_price_history where restaurant_id in ('continente-guarda', 'auchan-guarda')) z
   where price <> prev and extract(hour from changed_at) = 3),
c as (
  select p.id, p.restaurant_id::text loja, p.price::numeric price,
         case when rb.product_id is not null then p.price::numeric           -- o robô do site leu a prateleira
              when b.price is not null and abs(b.price - round(a.price*1.03, 2)) <= 0.01 then a.price
              when b.price is not null then b.price
              when abs(p.price - round(a.price*1.03, 2)) <= 0.01 then a.price end s
    from public.products p
    join public.restaurants r on r.id::text = p.restaurant_id::text
    left join public.bkp_products_precos_pre6pct_20260908 a on a.id = p.id and a.price > 0
    left join bk b on b.id = p.id
    left join rb on rb.product_id = p.id
   where not coalesce(r.is_partner, false) and p.restaurant_id::text !~ '^farmacia' and p.is_available
     and not coalesce(p.variable_weight, false)
     and (p.preco_balcao_real is null or p.id = 'mcd-f5cc70bf-0937-487d-9c0c-68b5c605bfd8')
     and not exists (select 1 from public.catalog_price_updates u
                      where u.product_id = p.id and u.status = 'applied' and u.option_item_id is null and u.created_at > '2026-09-08'))
insert into public.fila_prateleira_20261221 (product_id, preco, ordem)
select c.id, c.s, case when k.id is not null or c.loja in ('mcdonalds-guarda', 'burgerking-guarda', 'kfc-guarda', 'pizzahut-guarda') then 0
                       when c.loja = 'continente-guarda' then 1 when c.loja in ('pingodoce-guarda', 'intermarche-guarda', 'auchan-guarda') then 2
                       when c.loja in ('lidl-guarda', 'mercadona-guarda') then 9 else 3 end
  from c left join public.bkp_precos_repor_20261221 k on k.id = c.id
 where c.s > 0 and (c.s < c.price or k.id is not null)
on conflict (product_id) do nothing;

-- McMenu Big Mac: 3,01 era uma leitura partida do talão (o menu vem em 3 linhas).
update public.products p set preco_balcao_real = f.preco, preco_balcao_real_em = now()
  from public.fila_prateleira_20261221 f
 where p.id = 'mcd-f5cc70bf-0937-487d-9c0c-68b5c605bfd8' and f.product_id = p.id;

-- Os 827: cliente sobe, estafeta fica com a prateleira.
update public.products p
   set price = b.novo,
       preco_balcao_real = coalesce(p.preco_balcao_real, case when f.preco < b.novo then f.preco end),
       preco_balcao_real_em = case when p.preco_balcao_real is null and f.preco < b.novo then now() else p.preco_balcao_real_em end
  from public.bkp_precos_repor_20261221 b
  left join public.fila_prateleira_20261221 f on f.product_id = b.id
 where p.id = b.id and p.price < b.novo and p.price = b.price;
update public.fila_prateleira_20261221 set estado = 'feito', feito_em = now()
 where product_id in (select id from public.bkp_precos_repor_20261221) or product_id = 'mcd-f5cc70bf-0937-487d-9c0c-68b5c605bfd8';

-- O resto aos poucos (a app escuta products em tempo real): 200 por minuto, fora das refeições, e pára sozinho.
create or replace function public._fila_prateleira_correr(p_n integer default 200)
returns integer language plpgsql security definer set search_path to 'public' as $$
declare v_t time := (now() at time zone 'Europe/Lisbon')::time; v_ids text[];
begin
  if v_t between '11:20' and '14:35' or v_t between '18:20' and '22:35' then return -1; end if;
  select array_agg(product_id) into v_ids from (
    select product_id from fila_prateleira_20261221 where estado = 'espera' order by ordem, product_id limit least(p_n, 500)) x;
  if v_ids is null then
    perform cron.unschedule('fila-prateleira-20261221');
    return 0;
  end if;
  update products p set preco_balcao_real = f.preco, preco_balcao_real_em = now()
    from fila_prateleira_20261221 f
   where f.product_id = any (v_ids) and p.id = f.product_id and p.preco_balcao_real is null
     and p.preco_balcao_real_em is null and f.preco < p.price;
  update fila_prateleira_20261221 set estado = 'feito', feito_em = now() where product_id = any (v_ids);
  return cardinality(v_ids);
end $$;
revoke all on function public._fila_prateleira_correr(integer) from public, anon, authenticated;
select cron.schedule('fila-prateleira-20261221', '* * * * *', 'select public._fila_prateleira_correr(200)');

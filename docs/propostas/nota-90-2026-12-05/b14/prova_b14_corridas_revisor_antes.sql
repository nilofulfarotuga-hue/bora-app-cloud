-- B14 · corridas do revisor, passo 1: prepara as contas e os cartões.
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
reset role;
insert into auth.users (id, email, raw_app_meta_data)
  select ('22000000-0000-0000-0000-0000000000' || lpad(g::text, 2, '0'))::uuid, 't' || g || '@x.pt', '{}'
    from generate_series(1, 30) g;
-- C4: 6 cartões pagos (comprados por t21), cada um com quem o vai tentar resgatar (t01..t06)
update public.platform_settings set value = '5000000'::jsonb where key = 'cartao_presente_teto_dia_cents';
update public.platform_settings set value = '50'::jsonb where key = 'cartao_presente_compras_dia';
create table prova.rev_c4 as
  select g as i,
         ('22000000-0000-0000-0000-0000000000' || lpad(g::text, 2, '0'))::uuid as resgata,
         prova.cartao_pago('22000000-0000-0000-0000-000000000021', 600 + g, 'pi_rev_c4_' || g) as c
    from generate_series(1, 6) g;
-- C3: a conta t22 vai tentar comprar 8 cartões ao mesmo tempo, com limite de 3
update public.platform_settings set value = '3'::jsonb where key = 'cartao_presente_compras_dia';
-- C2: no teto do dia só cabe MAIS UM cartão de 10,00 € (depois dos 3 de 5,00 € da C3)
update public.platform_settings set value = to_jsonb(prova.soma_dia() + 3 * 500 + 1000) where key = 'cartao_presente_teto_dia_cents';
create table prova.rev_teto as
  select (value #>> '{}')::int as teto, prova.soma_dia() as soma_antes
    from public.platform_settings where key = 'cartao_presente_teto_dia_cents';
select i || ' ' || resgata || ' ' || (c ->> 'id') || ' ' || (c ->> 'codigo') from prova.rev_c4 order by i;

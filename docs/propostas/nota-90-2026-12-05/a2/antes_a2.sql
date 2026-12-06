-- A2 · ANTES da PROPOSTA: a função de produção, tal como está, paga 100 + 100
-- tokens (0,50 € + 0,50 €) em vez de 1000 + 1000. É a contraprova do erro.
-- Também cria o esquema "prova" com os ajudantes que prova_a2.sql usa.
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on

create schema prova;
grant usage on schema prova to anon, authenticated, service_role;

create function prova.u(n int) returns uuid language sql immutable as $$
  select ('00000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid
$$;
create function prova.pessoa(n int, p_nome text, p_tel text) returns void language plpgsql as $$
begin
  insert into auth.users (id, email, raw_user_meta_data)
  values (prova.u(n), 'p' || n || '@prova.local', jsonb_build_object('full_name', p_nome));
  insert into public.users (id, name, email, phone, role)
  values (prova.u(n), p_nome, 'p' || n || '@prova.local', p_tel, 'client');
end $$;
-- um pedido que passa a "entregue" (é o UPDATE que dispara o gatilho)
create function prova.entrega(p_id text, n int, p_total numeric, p_teste boolean default false, p_pag text default 'paid')
returns void language plpgsql as $$
begin
  insert into public.orders (id, user_id, status, payment_method, payment_status, is_test_order, customer_total)
  values (p_id, prova.u(n), 'onTheWay', 'cash', p_pag, p_teste, p_total);
  update public.orders set status = 'delivered', delivered_at = now() where id = p_id;
end $$;
create function prova.tok(n int) returns bigint language sql as $$
  select coalesce(sum(amount), 0) from public.bora_tokens where user_id = prova.u(n) and role = 'client'
$$;
-- corre o SQL e devolve o SQLSTATE (ou SEM_ERRO)
create function prova.estado(p_sql text) returns text language plpgsql as $$
begin
  execute p_sql;
  return 'SEM_ERRO';
exception when others then
  return sqlstate;
end $$;

select prova.pessoa(1, 'Zé Antes', '910000001');
select prova.pessoa(2, 'Amiga Antes', '910000002');
insert into public.referral_codes (user_id, code) values (prova.u(1), 'BORA-ZEA-0001');

select set_config('request.jwt.claim.sub', prova.u(2)::text, false) is not null;
select (public.client_register_with_referral('BORA-ZEA-0001')).status;
select set_config('request.jwt.claim.sub', '', false) is not null;
select prova.entrega('P-ANTES', 2, 25);

do $$ begin
  if prova.tok(1) <> 100 or prova.tok(2) <> 100 then
    raise exception 'a contraprova não reproduziu o erro: % + %', prova.tok(1), prova.tok(2);
  end if;
end $$;
select 'OK  contraprova: num pedido de 25 € a função de produção paga ' || prova.tok(1) || ' + ' || prova.tok(2)
       || ' tokens (0,50 € + 0,50 €), em vez de 1000 + 1000';

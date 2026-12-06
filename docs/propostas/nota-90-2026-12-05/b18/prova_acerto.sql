-- B18 · prova da LINHA NO ACERTO com as funções de acerto substituídas (PARA O DANILO CORRER À MÃO).
-- A trava protege-banco do agente recusa DDL em compute_*_settlement mesmo numa base local, por isso
-- o agente NÃO correu este ficheiro. Corre-se pelo correr_prova_acerto.sh, numa base descartável.
-- Tudo dentro de BEGIN ... ROLLBACK. Prova:
--   a) interruptor destaque_cobrar_no_acerto DESLIGADO: o acerto de cada loja é igual, número a número,
--      ao da função de produção (só aparece a chave nova destaque_bora_total = 0) e o fecho da semana
--      apanha as mesmas lojas;
--   b) LIGADO: a linha "Destaque Bora" = -12,00 entra no saldo (net_balance desce 12,00 exatos), fica
--      gravada em partner_weekly_settlements.destaque_bora_total, e uma loja só com destaque (sem
--      pedidos) também ganha acerto (a dever 5,00).
\set ON_ERROR_STOP 1
begin;

create function pg_temp.igual(p_rotulo text, p_obtido anyelement, p_esperado anyelement) returns void
language plpgsql as $$
begin
  if p_obtido is distinct from p_esperado then
    raise exception 'FALHOU %: obtido=% esperado=%', p_rotulo, p_obtido, p_esperado;
  end if;
  raise notice 'OK %', p_rotulo;
end $$;

insert into auth.users (id, email, raw_app_meta_data) values
  ('00000000-0000-0000-0000-0000000000a1', 'admin@teste', '{"role":"admin"}'),
  ('00000000-0000-0000-0000-0000000000b1', 'dono1@teste', '{}');
insert into public.restaurants (id, name, user_id, approval_status, photo_url) values
  ('loja-teste', 'Loja Teste', '00000000-0000-0000-0000-0000000000b1', 'approved', 'https://fotos/fachada.jpg'),
  ('loja-so-destaque', 'Loja Só Destaque', '00000000-0000-0000-0000-0000000000b1', 'approved', 'https://fotos/so.jpg');

-- Semana com pedidos: 2 entregues por cartão (parte da loja no razão) e 1 a dinheiro levantado na loja.
insert into public.orders (id, user_id, restaurant_id, status, created_at, delivered_at, is_partner_store,
                           subtotal, payment_method, final_total, takeaway_picked_up_at, order_type) values
  ('11111111-1111-1111-1111-111111111111', gen_random_uuid(), 'loja-teste', 'delivered', now() - interval '2 hours', now() - interval '1 hour', true, 20, 'card', 24, null, 'restaurant'),
  ('22222222-2222-2222-2222-222222222222', gen_random_uuid(), 'loja-teste', 'delivered', now() - interval '3 hours', now() - interval '2 hours', true, 30, 'card', 35, null, 'restaurant'),
  ('33333333-3333-3333-3333-333333333333', gen_random_uuid(), 'loja-teste', 'delivered', now() - interval '4 hours', now() - interval '3 hours', true, 10, 'cash', 10, now() - interval '3 hours', 'restaurant');
insert into public.ledger_entries (user_id, user_type, order_id, amount, type, reference) values
  ('loja-teste', 'restaurant', '11111111-1111-1111-1111-111111111111', 17.00, 'earning', 'prova'),
  ('loja-teste', 'restaurant', '22222222-2222-2222-2222-222222222222', 25.50, 'earning', 'prova'),
  ('loja-teste', 'restaurant', '33333333-3333-3333-3333-333333333333',  8.50, 'earning', 'prova');

-- ANTES: funções de produção (carregadas de _producao_funcoes_acerto.sql pelo correr_prova_acerto.sh).
create temp table antes as
  select 'loja-teste'::text as loja, public.compute_partner_weekly_settlement('loja-teste', now(), false) as r
  union all
  select 'loja-so-destaque', public.compute_partner_weekly_settlement('loja-so-destaque', now(), false);
create temp table antes_fecho as select public.close_partner_week_settlements(now()) as n;
-- o fecho grava; tira-se para o "depois" partir do mesmo sítio
delete from public.partner_weekly_settlements;

-- Destaques de teste aprovados pelas funções do bloco: A (categoria, 14 dias, 5 €/sem) e B (página
-- inicial, 30 dias, 7 €/sem) na loja-teste; C (pesquisa, 7 dias, 5 €) na loja sem pedidos.
update public.platform_settings set value = 'true' where key = 'feature_destaque_bora';
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000b1', true);
select public.destaque_pedir('loja-teste', 'categoria', 'restaurantes', 14, (now() at time zone 'Europe/Lisbon')::date, 'https://fotos/fachada.jpg');
select public.destaque_pedir('loja-teste', 'inicio', null, 30, (now() at time zone 'Europe/Lisbon')::date, 'https://fotos/fachada.jpg');
select public.destaque_pedir('loja-so-destaque', 'pesquisa', null, 7, (now() at time zone 'Europe/Lisbon')::date, 'https://fotos/so.jpg');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', true);
select public.admin_destaque_decidir(id, 'aprovar') from public.destaques_bora;
select set_config('request.jwt.claim.sub', '', true);

-- APLICA a PROPOSTA do acerto (dentro desta transação).
\ir ../../../../supabase/migrations/PROPOSTA_20261206_nota90_b18_destaque_acerto.sql

-- a) DESLIGADO
select pg_temp.igual('desligado: acerto da ' || a.loja || ' igual ao de producao',
  public.compute_partner_weekly_settlement(a.loja, now(), false) - 'destaque_bora_total', a.r)
  from antes a;
select pg_temp.igual('desligado: linha destaque = 0',
  (public.compute_partner_weekly_settlement('loja-teste', now(), false) ->> 'destaque_bora_total')::numeric, 0::numeric);
select pg_temp.igual('desligado: o fecho apanha as mesmas lojas',
  public.close_partner_week_settlements(now()), (select n from antes_fecho));
delete from public.partner_weekly_settlements;

-- b) LIGADO
update public.platform_settings set value = 'true' where key = 'destaque_cobrar_no_acerto';
select pg_temp.igual('ligado: linha Destaque Bora da loja-teste = -12,00',
  (public.compute_partner_weekly_settlement('loja-teste', now(), false) ->> 'destaque_bora_total')::numeric, -12.00::numeric);
select pg_temp.igual('ligado: saldo desce 12,00 exatos',
  (public.compute_partner_weekly_settlement('loja-teste', now(), false) ->> 'net_balance')::numeric,
  (select (r ->> 'net_balance')::numeric - 12.00 from antes where loja = 'loja-teste'));
select pg_temp.igual('ligado: o resto do acerto fica igual',
  public.compute_partner_weekly_settlement('loja-teste', now(), false) - 'destaque_bora_total' - 'net_balance' - 'direction',
  (select r - 'net_balance' - 'direction' from antes where loja = 'loja-teste'));
select pg_temp.igual('ligado: o fecho apanha mais 1 loja (so com destaque)',
  public.close_partner_week_settlements(now()), (select n + 1 from antes_fecho));
select pg_temp.igual('linha gravada no acerto da loja-teste',
  (select destaque_bora_total from public.partner_weekly_settlements where partner_id = 'loja-teste'), -12.00::numeric);
select pg_temp.igual('loja so com destaque: deve 5,00 a Bora',
  (select net_balance || '|' || direction from public.partner_weekly_settlements where partner_id = 'loja-so-destaque'),
  '-5.00|partner_pays_bora');

select 'RESULT acerto: desligado=igual_a_producao ligado=-12.00 loja_so_destaque=-5.00' as resultado;
rollback;

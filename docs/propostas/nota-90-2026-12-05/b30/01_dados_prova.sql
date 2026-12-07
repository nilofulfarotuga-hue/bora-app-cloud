-- B30 · dados de brincar para a prova local. Contas feitas à mão em DINHEIRO.md (secção "Prova").
-- Todos os pedidos e movimentos ficam na semana EM CURSO (agora menos 1 minuto), menos a dívida
-- antiga do E1, que é um acerto da semana passada ainda por fechar.

insert into auth.users (id, email, raw_app_meta_data) values
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'admin@prova.local', '{"role":"admin"}'),
  ('11111111-1111-1111-1111-111111111111', 'e1@prova.local', '{}'),
  ('22222222-2222-2222-2222-222222222222', 'e2@prova.local', '{}'),
  ('33333333-3333-3333-3333-333333333333', 'e3@prova.local', '{}'),
  ('44444444-4444-4444-4444-444444444444', 'e4@prova.local', '{}'),
  ('55555555-5555-5555-5555-555555555555', 'e5@prova.local', '{}'),
  ('66666666-6666-6666-6666-666666666666', 'e6@prova.local', '{}'),
  ('99999999-9999-9999-9999-999999999999', 'cliente@prova.local', '{}');

insert into public.drivers (user_id, name, approval_status, is_banned, blocked_for_debt, mbway_phone, iban,
                            stripe_account_id, stripe_payouts_enabled) values
  ('11111111-1111-1111-1111-111111111111', 'E1 Fila',      'approved', false, false, '912000001', 'PT50000000000000000000001', null, null),
  ('22222222-2222-2222-2222-222222222222', 'E2 Pendente',  'pending',  false, false, null, null, null, null),
  ('33333333-3333-3333-3333-333333333333', 'E3 Recusado',  'approved', false, false, '912000003', null, null, null),
  ('44444444-4444-4444-4444-444444444444', 'E4 Semana paga','approved', false, false, '912000004', null, null, null),
  ('55555555-5555-5555-5555-555555555555', 'E5 Stripe ok', 'approved', false, false, null, null, 'acct_e5', true),
  ('66666666-6666-6666-6666-666666666666', 'E6 Stripe falha','approved', false, false, null, null, 'acct_e6', true);

-- E1: 6 entregas + 1 pedido de teste (fora do acerto).
insert into public.orders (id, user_id, status, payment_method, assigned_driver_id, driver_earnings,
                           final_total, cash_total_due, is_partner_store, is_purchase_finalized,
                           final_purchase_value, order_type, delivered_at, is_test_order) values
  ('A', '99999999-9999-9999-9999-999999999999', 'delivered', 'card', '11111111-1111-1111-1111-111111111111',  5.00, 18.00, null,  true, false, null, 'partnerRestaurant', now() - interval '1 minute', false),
  ('B', '99999999-9999-9999-9999-999999999999', 'delivered', 'card', '11111111-1111-1111-1111-111111111111',  7.40, 25.00, null,  true, false, null, 'partnerRestaurant', now() - interval '1 minute', false),
  ('C', '99999999-9999-9999-9999-999999999999', 'delivered', 'cash', '11111111-1111-1111-1111-111111111111',  4.00, 20.00, 20.00, true, false, null, 'partnerRestaurant', now() - interval '1 minute', false),
  ('D', '99999999-9999-9999-9999-999999999999', 'delivered', 'cash', '11111111-1111-1111-1111-111111111111',  4.20,  8.00,  8.00, false, true, 6.00, 'store',            now() - interval '1 minute', false),
  ('E', '99999999-9999-9999-9999-999999999999', 'delivered', 'mbway','11111111-1111-1111-1111-111111111111', 12.00, 40.00, null,  true, false, null, 'partnerRestaurant', now() - interval '1 minute', false),
  ('F', '99999999-9999-9999-9999-999999999999', 'delivered', 'card', '11111111-1111-1111-1111-111111111111', 15.30, 55.00, null,  true, false, null, 'partnerRestaurant', now() - interval '1 minute', false),
  ('T', '99999999-9999-9999-9999-999999999999', 'delivered', 'card', '11111111-1111-1111-1111-111111111111',100.00,200.00, null,  true, false, null, 'partnerRestaurant', now() - interval '1 minute', true),
  -- E3, E4, E5, E6: uma entrega com cartão cada.
  ('G', '99999999-9999-9999-9999-999999999999', 'delivered', 'card', '33333333-3333-3333-3333-333333333333', 15.00, 30.00, null, true, false, null, 'partnerRestaurant', now() - interval '1 minute', false),
  ('H', '99999999-9999-9999-9999-999999999999', 'delivered', 'card', '44444444-4444-4444-4444-444444444444', 12.00, 30.00, null, true, false, null, 'partnerRestaurant', now() - interval '1 minute', false),
  ('I', '99999999-9999-9999-9999-999999999999', 'delivered', 'card', '55555555-5555-5555-5555-555555555555', 11.00, 30.00, null, true, false, null, 'partnerRestaurant', now() - interval '1 minute', false),
  ('J', '99999999-9999-9999-9999-999999999999', 'delivered', 'card', '66666666-6666-6666-6666-666666666666', 10.50, 30.00, null, true, false, null, 'partnerRestaurant', now() - interval '1 minute', false);

-- E1: gorjeta online de 1,50 € (já sem a taxa) e 2,00 € de tokens convertidos.
insert into public.tips (target, order_id, provider_user_id, method, status, paid_at, liquido_prestador_cents)
values ('order', 'A', '11111111-1111-1111-1111-111111111111', 'card', 'succeeded', now() - interval '1 minute', 150);
insert into public.driver_transactions (driver_id, amount, type, status, created_at)
values ('11111111-1111-1111-1111-111111111111', 2.00, 'token_conversion', 'completed', now() - interval '1 minute');

-- E1: acerto da semana passada ainda por fechar em que deve 3,15 € à Bora.
insert into public.driver_weekly_settlements (driver_id, week_start_at, week_end_at, net_balance, direction, status)
select '11111111-1111-1111-1111-111111111111', b.week_start - interval '7 days', b.week_start - interval '1 second',
       -3.15, 'driver_pays_bora', 'pending'
  from public.driver_settlement_week_bounds(now()) b;

-- O acerto de cada estafeta ANTES das PROPOSTAS (a função de produção, tal como está hoje).
create table public.prova_acerto_antes as
select d.user_id, public.compute_driver_settlement(d.user_id, now(), false) as j
  from public.drivers d;

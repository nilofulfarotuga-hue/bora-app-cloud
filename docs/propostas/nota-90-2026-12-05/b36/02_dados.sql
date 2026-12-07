-- B36 · dados de brincar da prova LOCAL (pessoas, lojas, tokens iniciais, 1 pedido entregue).
-- Corre ANTES das PROPOSTA: assim a prova guarda o acerto "antes" e compara com o "depois".
insert into auth.users (id, email, raw_app_meta_data) values
  ('a0000000-0000-4000-8000-000000000001', 'admin@prova.local', '{"role":"admin"}'),
  ('00000000-0000-4000-8000-0000000000d1', 'dono1@prova.local', '{}'),
  ('00000000-0000-4000-8000-0000000000d2', 'dono2@prova.local', '{}'),
  ('00000000-0000-4000-8000-0000000000d9', 'dononp@prova.local', '{}'),
  ('00000000-0000-4000-8000-0000000000e1', 'membro@prova.local', '{}'),
  ('00000000-0000-4000-8000-0000000000c1', 'c1@prova.local', '{}'),
  ('00000000-0000-4000-8000-0000000000c2', 'c2@prova.local', '{}'),
  ('00000000-0000-4000-8000-0000000000c3', 'c3@prova.local', '{}'),
  ('00000000-0000-4000-8000-0000000000c4', 'c4@prova.local', '{}');

insert into public.restaurants (id, name, user_, user_id, is_partner) values
  ('loja-1', 'Pastelaria da Sé', null, '00000000-0000-4000-8000-0000000000d1', true),
  ('loja-2', 'Mercearia do Largo', '00000000-0000-4000-8000-0000000000d2', null, true),
  ('loja-np', 'Loja não parceira', null, '00000000-0000-4000-8000-0000000000d9', false),
  ('loja-base', 'Loja só com pedidos da app', null, '00000000-0000-4000-8000-0000000000d9', true);

-- O membro da equipa da loja-1: aceita pedidos, NÃO vê dinheiro.
insert into public.restaurant_members (restaurant_id, email, user_id, pode_pedidos, pode_menu, pode_dinheiro, estado)
values ('loja-1', 'membro@prova.local', '00000000-0000-4000-8000-0000000000e1', true, false, false, 'ativo');

-- Tokens iniciais (pela função oficial).
select public.add_tokens('00000000-0000-4000-8000-0000000000c1', 'client', 1000, 'prova-semente-c1');
select public.add_tokens('00000000-0000-4000-8000-0000000000c2', 'client', 101, 'prova-semente-c2');
select public.add_tokens('00000000-0000-4000-8000-0000000000c4', 'client', 2000, 'prova-semente-c4');

-- Um pedido da app entregue esta semana na loja-base e na loja-1 (o acerto de antes não pode mudar).
insert into public.orders (id, restaurant_id, user_id, status, delivered_at, subtotal, payment_method, price)
values ('ped-base-1', 'loja-base', '00000000-0000-4000-8000-0000000000c1', 'delivered', now(), 10.00, 'card', 12.00),
       ('ped-loja1-1', 'loja-1', '00000000-0000-4000-8000-0000000000c2', 'delivered', now(), 20.00, 'card', 24.00);
insert into public.ledger_entries (order_id, user_type, type, amount) values
  ('ped-base-1', 'restaurant', 'earning', 9.00),
  ('ped-loja1-1', 'restaurant', 'earning', 18.00);

-- O acerto ANTES das PROPOSTA (corpo de produção), para comparar depois.
create table public._prova_antes as
select r.id as loja, public.compute_partner_weekly_settlement(r.id, now(), false) as res
  from public.restaurants r;

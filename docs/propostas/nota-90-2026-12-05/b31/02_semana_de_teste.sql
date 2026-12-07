-- B31 · a semana de teste: segunda 30/11/2026 00:00 a domingo 06/12/2026 23:59:59 (Lisboa = UTC
-- em dezembro). Estafetas de brincar (user_id = assigned_driver_id), todos com 4,00 € por entrega.
--   A  32 entregas: 15.ª ter 01/12 10:00, 30.ª qui 03/12 12:00; 2 delas a dinheiro (20,00 € cada).
--      + 2 pedidos de TESTE (is_test_order) seg 06:00 que NÃO contam, 1 entrega da semana
--      anterior (dom 29/11 23:30) e 1 pedido cancelado, que também não contam.
--   B  16 entregas: 15.ª seg 30/11 20:00.
--   C  14 entregas: não chega a nenhum degrau.
--   D  31 entregas: 15.ª qua 02/12 09:00, 30.ª sex 04/12 18:00.
--   F  30 entregas: 15.ª ter 01/12 11:00, 30.ª sáb 05/12 10:00.
--   G  30 entregas: 15.ª sáb 05/12 12:00, 30.ª dom 06/12 20:00 (o teto acaba aqui).
--   H  15 entregas: 15.ª dom 06/12 21:00 (teto já esgotado).
--   E  40 entregas, estafeta de DEMONSTRAÇÃO (não conta nem gasta teto).
INSERT INTO public.drivers (user_id, name) VALUES
  ('aaaaaaaa-0000-4000-8000-00000000000a', 'Estafeta A'),
  ('bbbbbbbb-0000-4000-8000-00000000000b', 'Estafeta B'),
  ('cccccccc-0000-4000-8000-00000000000c', 'Estafeta C'),
  ('dddddddd-0000-4000-8000-00000000000d', 'Estafeta D'),
  ('ffffffff-0000-4000-8000-00000000000f', 'Estafeta F'),
  ('99999999-0000-4000-8000-000000000009', 'Estafeta G'),
  ('88888888-0000-4000-8000-000000000008', 'Estafeta H'),
  ('eeeeeeee-0000-4000-8000-00000000000e', 'Estafeta Demo E');

-- ent(estafeta, prefixo, primeira hora, passo, quantas, primeiro k)
CREATE TEMP TABLE _plano (uid text, pre text, ini timestamptz, passo interval, n int, k0 int);
INSERT INTO _plano VALUES
  ('aaaaaaaa-0000-4000-8000-00000000000a', 'A', '2026-11-30 09:00+00', '30 min', 14, 1),
  ('aaaaaaaa-0000-4000-8000-00000000000a', 'A', '2026-12-01 10:00+00', '0',       1, 15),
  ('aaaaaaaa-0000-4000-8000-00000000000a', 'A', '2026-12-02 09:00+00', '30 min', 14, 16),
  ('aaaaaaaa-0000-4000-8000-00000000000a', 'A', '2026-12-03 12:00+00', '0',       1, 30),
  ('aaaaaaaa-0000-4000-8000-00000000000a', 'A', '2026-12-04 10:00+00', '30 min',  2, 31),
  ('bbbbbbbb-0000-4000-8000-00000000000b', 'B', '2026-11-30 07:00+00', '30 min', 14, 1),
  ('bbbbbbbb-0000-4000-8000-00000000000b', 'B', '2026-11-30 20:00+00', '0',       1, 15),
  ('bbbbbbbb-0000-4000-8000-00000000000b', 'B', '2026-12-01 09:00+00', '0',       1, 16),
  ('cccccccc-0000-4000-8000-00000000000c', 'C', '2026-11-30 08:00+00', '30 min', 14, 1),
  ('dddddddd-0000-4000-8000-00000000000d', 'D', '2026-12-01 12:00+00', '30 min', 14, 1),
  ('dddddddd-0000-4000-8000-00000000000d', 'D', '2026-12-02 09:00+00', '0',       1, 15),
  ('dddddddd-0000-4000-8000-00000000000d', 'D', '2026-12-03 13:00+00', '30 min', 14, 16),
  ('dddddddd-0000-4000-8000-00000000000d', 'D', '2026-12-04 18:00+00', '0',       1, 30),
  ('dddddddd-0000-4000-8000-00000000000d', 'D', '2026-12-05 09:00+00', '0',       1, 31),
  ('ffffffff-0000-4000-8000-00000000000f', 'F', '2026-11-30 16:00+00', '20 min', 14, 1),
  ('ffffffff-0000-4000-8000-00000000000f', 'F', '2026-12-01 11:00+00', '0',       1, 15),
  ('ffffffff-0000-4000-8000-00000000000f', 'F', '2026-12-04 08:00+00', '30 min', 14, 16),
  ('ffffffff-0000-4000-8000-00000000000f', 'F', '2026-12-05 10:00+00', '0',       1, 30),
  ('99999999-0000-4000-8000-000000000009', 'G', '2026-12-04 15:00+00', '30 min', 14, 1),
  ('99999999-0000-4000-8000-000000000009', 'G', '2026-12-05 12:00+00', '0',       1, 15),
  ('99999999-0000-4000-8000-000000000009', 'G', '2026-12-06 08:00+00', '30 min', 14, 16),
  ('99999999-0000-4000-8000-000000000009', 'G', '2026-12-06 20:00+00', '0',       1, 30),
  ('88888888-0000-4000-8000-000000000008', 'H', '2026-12-06 07:00+00', '30 min', 14, 1),
  ('88888888-0000-4000-8000-000000000008', 'H', '2026-12-06 21:00+00', '0',       1, 15),
  ('eeeeeeee-0000-4000-8000-00000000000e', 'E', '2026-11-30 06:00+00', '10 min', 40, 1);

INSERT INTO public.orders (id, status, assigned_driver_id, delivered_at, driver_earnings, payment_method, final_total, price)
SELECT p.pre || '-' || lpad((p.k0 + g)::text, 2, '0'), 'delivered', p.uid, p.ini + p.passo * g, 4.00,
       CASE WHEN p.pre = 'A' AND p.k0 + g >= 31 THEN 'cash' ELSE 'card' END,
       CASE WHEN p.pre = 'A' AND p.k0 + g >= 31 THEN 20.00 ELSE 15.00 END, 15.00
  FROM _plano p, generate_series(0, p.n - 1) g;

-- O que NÃO conta: teste, semana anterior, cancelado.
INSERT INTO public.orders (id, status, assigned_driver_id, delivered_at, driver_earnings, payment_method, final_total, price, is_test_order) VALUES
  ('A-teste-1', 'delivered', 'aaaaaaaa-0000-4000-8000-00000000000a', '2026-11-30 06:00+00', 4.00, 'card', 15.00, 15.00, true),
  ('A-teste-2', 'delivered', 'aaaaaaaa-0000-4000-8000-00000000000a', '2026-11-30 06:30+00', 4.00, 'card', 15.00, 15.00, true),
  ('A-antes',   'delivered', 'aaaaaaaa-0000-4000-8000-00000000000a', '2026-11-29 23:30+00', 4.00, 'card', 15.00, 15.00, false),
  ('A-cancel',  'cancelled', 'aaaaaaaa-0000-4000-8000-00000000000a', NULL,                  4.00, 'card', 15.00, 15.00, false);

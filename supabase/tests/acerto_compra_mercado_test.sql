-- Testes do acerto da compra (missão acerto-compra-mercado-07-12).
-- Só leitura: chama a função pura public._acerto_compra_conta (não toca em pedidos nem carteiras).
-- A trava do modo automático recusa criar pedidos de teste, mesmo em transação desfeita, por isso
-- a conta foi separada numa função sem tabelas, que o fecho do talão usa tal e qual.
-- Esperado: todas as linhas com ok = true.
-- Resultado a 07/12/2026 (antes de aplicar, com cópia temporária da função): 9/9 ok.
WITH casos(caso, itens, pesos, sacos, metodo, liq, via) AS (VALUES
 ('so_faltas', '[{"status":"purchased","original_name":"Ovos","original_price_cents":500,"original_qty":1},{"status":"unavailable","original_name":"Azeite","original_price_cents":390,"original_qty":1}]'::jsonb, '[]'::jsonb, 0, 'card', -390, 'carteira'),
 ('so_acrescentados', '[{"status":"added","original_name":"Gelado","original_price_cents":0,"original_qty":1,"actual_name":"Gelado","actual_price_cents":400,"actual_qty":1}]', '[]', 0, 'card', 460, 'cartao_pendente'),
 ('faltas_maior', '[{"status":"unavailable","original_name":"Pescada","original_price_cents":544,"original_qty":2},{"status":"added","actual_name":"Gelado","actual_price_cents":400,"actual_qty":1}]', '[]', 0, 'card', -628, 'carteira'),
 ('acrescentados_maior_mbway', '[{"status":"unavailable","original_name":"Arroz","original_price_cents":100,"original_qty":1},{"status":"added","actual_name":"Gelado","actual_price_cents":400,"actual_qty":1}]', '[]', 20, 'mbway', 380, 'bora_assume'),
 ('substituicao_mais_barata', '[{"status":"replaced","original_name":"Bifes","original_price_cents":547,"original_qty":1,"actual_name":"Peito","actual_price_cents":199,"actual_qty":2}]', '[]', 0, 'card', -89, 'carteira'),
 ('peso_desce_e_sobe', '[]', '[{"nome":"Banana","cents":-12},{"nome":"Frango","cents":20}]', 0, 'card', 8, 'bora_assume'),
 ('peso_sobe_60', '[]', '[{"nome":"Frango","cents":60}]', 0, 'card', 60, 'cartao_pendente'),
 ('dinheiro', '[{"status":"unavailable","original_name":"Azeite","original_price_cents":390,"original_qty":1},{"status":"added","actual_name":"Gelado","actual_price_cents":400,"actual_qty":1}]', '[]', 0, 'cash', 70, 'dinheiro'),
 ('caso_real_5a93c9bc', '[{"status":"unavailable","original_name":"Azeite","original_price_cents":390,"original_qty":1},{"status":"unavailable","original_name":"Pescada","original_price_cents":544,"original_qty":2},{"status":"unavailable","original_name":"Arroz","original_price_cents":174,"original_qty":2},{"status":"unavailable","original_name":"Fiambre","original_price_cents":419,"original_qty":1},{"status":"replaced","original_name":"Bifes","original_price_cents":547,"original_qty":1,"actual_name":"Peito","actual_price_cents":199,"actual_qty":2},{"status":"added","actual_name":"Gelado","actual_price_cents":473,"actual_qty":1},{"status":"added","actual_name":"fiambre dup","actual_price_cents":179,"actual_qty":0}]', '[{"nome":"Banana","cents":8}]', 20, 'card', -1762, 'carteira')
)
SELECT caso, r->>'liquido_cents' AS liquido, r->>'via' AS via,
       ((r->>'liquido_cents')::int = liq AND r->>'via' = via) AS ok,
       public._acerto_compra_resumo((r->>'falta_cents')::int, (r->>'substituido_cents')::int, (r->>'acrescentado_cents')::int,
         (r->>'peso_cents')::int, (r->>'sacos_cents')::int, (r->>'liquido_cents')::int, r->>'via', 5000 + (r->>'liquido_cents')::int) AS resumo
  FROM (SELECT c.*, public._acerto_compra_conta(itens, 0.15, 0, pesos, sacos, metodo, true) AS r FROM casos c) z;

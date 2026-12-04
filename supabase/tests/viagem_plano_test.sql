-- Prova das regras da viagem (missão viagem-varios-pedidos-2026-12-03, Blocos 1 e 5).
-- Corre a função PURA public._viagem_plano com pedidos INVENTADOS (só dados): não lê
-- nem escreve pedidos. Tudo dentro de um DO que acaba em RAISE: nada fica gravado.
-- Cada elemento do RESULT é um cenário com ok=true/false e a ordem das paragens.
DO $$
DECLARE
  v_out jsonb := '[]'::jsonb;
  r jsonb; ped jsonb; ordem text;
  dl constant double precision := 40.5370;
  dg constant double precision := -7.2670;
BEGIN
  -- vp(id, loja, servico, recolhido, compra, classe, aceite há N min, prazo daqui a N min,
  --    recolha lat/lng, entrega lat/lng, letra, cliente)
  CREATE FUNCTION pg_temp.vp(p_id text, p_loja text, p_st text, p_rec boolean, p_compra boolean,
                             p_classe int, p_aceite int, p_prazo int,
                             p_rlat float8, p_rlng float8, p_elat float8, p_elng float8,
                             p_letra text, p_cliente text)
  RETURNS jsonb LANGUAGE sql AS $f$
    SELECT jsonb_build_object('order_id', p_id, 'restaurant_id', p_loja, 'service_type', p_st,
      'recolhido', p_rec, 'compra', p_compra, 'classe', p_classe,
      'aceite', now() - make_interval(mins => p_aceite), 'prazo', now() + make_interval(mins => p_prazo),
      'loja', p_loja, 'r_lat', p_rlat, 'r_lng', p_rlng, 'e_lat', p_elat, 'e_lng', p_elng,
      'letra', p_letra, 'cliente', p_cliente,
      'status', CASE WHEN p_rec THEN 'onTheWay' ELSE 'driverAccepted' END,
      'precisa_codigo', false);
  $f$;

  -- 1. Dois pedidos da MESMA loja parceira (Boom! Burger, 03/12)
  ped := jsonb_build_object(
    'A', pg_temp.vp('A', 'boom', 'restaurant', false, false, 2, 10, 40, 40.5380, -7.2680, 40.5400, -7.2620, 'A', 'Bruna'),
    'B', pg_temp.vp('B', 'boom', 'restaurant', false, false, 2, 9, 40, 40.5380, -7.2680, 40.5480, -7.2550, 'B', 'Luís'));
  r := public._viagem_plano(ped, '{}'::jsonb, dl, dg);
  SELECT string_agg(e->>'chave', ' > ' ORDER BY (e->>'ordem')::int) INTO ordem FROM jsonb_array_elements(r->'paragens') e;
  v_out := v_out || jsonb_build_array(jsonb_build_object('c', '1 mesma loja parceira', 'ordem', ordem,
    'ok', ordem = 'R:boom > E:A > E:B'
          AND jsonb_array_length(r->'paragens'->0->'pedidos') = 2
          AND (r->'paragens'->0->>'atual')::boolean AND NOT (r->'paragens'->1->>'atual')::boolean));

  -- 1b. Já recolhidos os dois: só as entregas, a mais perto primeiro
  ped := jsonb_build_object(
    'A', pg_temp.vp('A', 'boom', 'restaurant', true, false, 2, 10, 40, 40.5380, -7.2680, 40.5400, -7.2620, 'A', 'Bruna'),
    'B', pg_temp.vp('B', 'boom', 'restaurant', true, false, 2, 9, 40, 40.5380, -7.2680, 40.5480, -7.2550, 'B', 'Luís'));
  r := public._viagem_plano(ped, '{}'::jsonb, 40.5380, -7.2680);
  SELECT string_agg(e->>'chave', ' > ' ORDER BY (e->>'ordem')::int) INTO ordem FROM jsonb_array_elements(r->'paragens') e;
  v_out := v_out || jsonb_build_array(jsonb_build_object('c', '1b entregas pela estrada', 'ordem', ordem,
    'ok', ordem = 'E:A > E:B'));

  -- 2. Dois na mesma NÃO-parceira (Fuku) + um mercado (Continente): compras primeiro
  ped := jsonb_build_object(
    'S', pg_temp.vp('S', 'fuku', 'restaurant', false, true, 2, 12, 40, 40.5390, -7.2660, 40.5300, -7.2850, 'A', 'Isabel'),
    'N', pg_temp.vp('N', 'fuku', 'restaurant', false, true, 2, 11, 40, 40.5390, -7.2660, 40.5300, -7.2850, 'B', 'Isabel'),
    'C', pg_temp.vp('C', 'cont', 'storeShopping', false, true, 2, 20, 40, 40.5450, -7.2600, 40.5300, -7.2850, 'C', 'Isabel'));
  r := public._viagem_plano(ped, '{}'::jsonb, dl, dg);
  SELECT string_agg(e->>'chave' || ':' || (e->>'tipo'), ' > ' ORDER BY (e->>'ordem')::int) INTO ordem FROM jsonb_array_elements(r->'paragens') e;
  v_out := v_out || jsonb_build_array(jsonb_build_object('c', '2 nao-parceira + mercado', 'ordem', ordem,
    'ok', (SELECT bool_and(e->>'tipo' = 'compra') FROM jsonb_array_elements(r->'paragens') e WHERE (e->>'ordem')::int <= 2)
          AND (SELECT bool_and(e->>'tipo' = 'entrega') FROM jsonb_array_elements(r->'paragens') e WHERE (e->>'ordem')::int > 2)
          AND jsonb_array_length(r->'paragens') = 5
          AND EXISTS (SELECT 1 FROM jsonb_array_elements(r->'paragens') e
                       WHERE e->>'chave' = 'R:fuku' AND jsonb_array_length(e->'pedidos') = 2)));

  -- 3. Três lojas diferentes, ninguém atrasado: 3 recolhas e depois 3 entregas
  ped := jsonb_build_object(
    'X', pg_temp.vp('X', 'l1', 'restaurant', false, false, 2, 15, 40, 40.5450, -7.2600, 40.5250, -7.2900, 'A', 'Ana'),
    'Y', pg_temp.vp('Y', 'l2', 'restaurant', false, false, 2, 10, 40, 40.5380, -7.2680, 40.5480, -7.2550, 'B', 'Rui'),
    'Z', pg_temp.vp('Z', 'l3', 'restaurant', false, false, 2, 5, 40, 40.5300, -7.2800, 40.5400, -7.2620, 'C', 'Eva'));
  r := public._viagem_plano(ped, '{}'::jsonb, dl, dg);
  SELECT string_agg(e->>'chave', ' > ' ORDER BY (e->>'ordem')::int) INTO ordem FROM jsonb_array_elements(r->'paragens') e;
  v_out := v_out || jsonb_build_array(jsonb_build_object('c', '3 tres lojas pela estrada', 'ordem', ordem, 'regra', r->>'regra',
    'ok', r->>'regra' = 'estrada'
          AND (SELECT bool_and(e->>'tipo' = 'recolha') FROM jsonb_array_elements(r->'paragens') e WHERE (e->>'ordem')::int <= 3)
          AND (SELECT bool_and(e->>'tipo' = 'entrega') FROM jsonb_array_elements(r->'paragens') e WHERE (e->>'ordem')::int > 3)));

  -- 3b. O primeiro aceite (X) já passou do prazo + tolerância: entregas pela aceitação X, Y, Z
  ped := jsonb_set(ped, '{X,prazo}', to_jsonb(now() - interval '30 minutes'));
  r := public._viagem_plano(ped, '{}'::jsonb, dl, dg);
  SELECT string_agg(e->>'chave', ' > ' ORDER BY (e->>'ordem')::int) INTO ordem
    FROM jsonb_array_elements(r->'paragens') e WHERE e->>'tipo' = 'entrega';
  v_out := v_out || jsonb_build_array(jsonb_build_object('c', '3b primeiro atrasado = aceitacao', 'ordem', ordem, 'regra', r->>'regra',
    'ok', r->>'regra' = 'aceitacao' AND ordem = 'E:X > E:Y > E:Z'));

  -- 4. O estafeta escolhe a recolha l3 à mão: fica a atual, à cabeça
  r := public._viagem_plano(ped, '{"paragem_atual":"R:l3","decidido_por":"estafeta"}'::jsonb, dl, dg);
  v_out := v_out || jsonb_build_array(jsonb_build_object('c', '4 escolha do estafeta',
    'ordem', (SELECT string_agg(e->>'chave', ' > ' ORDER BY (e->>'ordem')::int) FROM jsonb_array_elements(r->'paragens') e),
    'ok', r->'paragens'->0->>'chave' = 'R:l3' AND (r->'paragens'->0->>'atual')::boolean
          AND r->>'decidido_por' = 'estafeta'
          AND (SELECT count(*) FROM jsonb_array_elements(r->'paragens') e WHERE (e->>'atual')::boolean) = 1));

  -- 5. Pedido Y cancelado a meio: sai da lista, a atual (l3) continua
  r := public._viagem_plano(ped - 'Y', '{"paragem_atual":"R:l3","decidido_por":"estafeta"}'::jsonb, dl, dg);
  v_out := v_out || jsonb_build_array(jsonb_build_object('c', '5 cancelado a meio',
    'ordem', (SELECT string_agg(e->>'chave', ' > ' ORDER BY (e->>'ordem')::int) FROM jsonb_array_elements(r->'paragens') e),
    'ok', r->'paragens'->0->>'chave' = 'R:l3' AND jsonb_array_length(r->'paragens') = 4
          AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements(r->'paragens') e WHERE e->>'chave' IN ('R:l2', 'E:Y'))));

  -- 6. Pedido novo a meio (entrega de A em curso): a paragem atual não muda
  ped := jsonb_build_object(
    'A', pg_temp.vp('A', 'boom', 'restaurant', true, false, 2, 20, 30, 40.5380, -7.2680, 40.5400, -7.2620, 'A', 'Bruna'),
    'C', pg_temp.vp('C', 'kfc', 'restaurant', false, false, 2, 0, 45, 40.5500, -7.2500, 40.5300, -7.2850, 'B', 'Rita'));
  r := public._viagem_plano(ped, '{"paragem_atual":"E:A","decidido_por":"sistema"}'::jsonb, 40.5385, -7.2675);
  v_out := v_out || jsonb_build_array(jsonb_build_object('c', '6 novo a meio nao troca a atual',
    'ordem', (SELECT string_agg(e->>'chave', ' > ' ORDER BY (e->>'ordem')::int) FROM jsonb_array_elements(r->'paragens') e),
    'ok', r->'paragens'->0->>'chave' = 'E:A' AND (r->'paragens'->0->>'atual')::boolean
          AND jsonb_array_length(r->'paragens') = 3));

  -- 6b. Guarda: A já recolhido com prazo apertado (3 min) e recolha nova longe → entrega A primeiro
  ped := jsonb_set(ped, '{A,prazo}', to_jsonb(now() + interval '3 minutes'));
  r := public._viagem_plano(ped, '{}'::jsonb, 40.5385, -7.2675);
  v_out := v_out || jsonb_build_array(jsonb_build_object('c', '6b guarda do recolhido', 'regra', r->>'regra',
    'ordem', (SELECT string_agg(e->>'chave', ' > ' ORDER BY (e->>'ordem')::int) FROM jsonb_array_elements(r->'paragens') e),
    'ok', r->>'regra' = 'guarda_recolhido' AND r->'paragens'->0->>'chave' = 'E:A'));

  -- 6c. Sem aperto (prazo folgado): recolhas primeiro (regra 2)
  ped := jsonb_set(ped, '{A,prazo}', to_jsonb(now() + interval '90 minutes'));
  r := public._viagem_plano(ped, '{}'::jsonb, 40.5385, -7.2675);
  v_out := v_out || jsonb_build_array(jsonb_build_object('c', '6c folga = recolhas primeiro', 'regra', r->>'regra',
    'ordem', (SELECT string_agg(e->>'chave', ' > ' ORDER BY (e->>'ordem')::int) FROM jsonb_array_elements(r->'paragens') e),
    'ok', r->'paragens'->0->>'chave' = 'R:kfc'));

  -- Favor: urgente logo a seguir à atual; normal no fim
  ped := jsonb_build_object(
    'A', pg_temp.vp('A', 'boom', 'restaurant', false, false, 2, 10, 40, 40.5380, -7.2680, 40.5400, -7.2620, 'A', 'Bruna'),
    'U', pg_temp.vp('U', NULL, 'errand', false, false, 1, 5, 60, 40.5420, -7.2640, 40.5410, -7.2630, 'B', 'Zé'),
    'N', pg_temp.vp('N', NULL, 'errand', false, false, 3, 20, 120, 40.5350, -7.2700, 40.5360, -7.2710, 'C', 'Mia'));
  r := public._viagem_plano(ped, '{"paragem_atual":"R:boom"}'::jsonb, dl, dg);
  SELECT string_agg(e->>'chave', ' > ' ORDER BY (e->>'ordem')::int) INTO ordem FROM jsonb_array_elements(r->'paragens') e;
  v_out := v_out || jsonb_build_array(jsonb_build_object('c', 'favor urgente a seguir, normal no fim', 'ordem', ordem,
    'ok', ordem = 'R:boom > F:U > E:U > E:A > F:N > E:N'));

  -- Ordem do painel que poria uma entrega antes da recolha: ignorada
  r := public._viagem_plano(ped, '{"ordem_admin":["E:A","R:boom"]}'::jsonb, dl, dg);
  v_out := v_out || jsonb_build_array(jsonb_build_object('c', 'admin invalido ignorado', 'ordem_por', r->>'ordem_por',
    'ok', r->>'ordem_por' = 'sistema'));
  r := public._viagem_plano(ped, '{"ordem_admin":["F:N","E:N"]}'::jsonb, dl, dg);
  v_out := v_out || jsonb_build_array(jsonb_build_object('c', 'admin valido manda', 'ordem_por', r->>'ordem_por',
    'ordem', (SELECT string_agg(e->>'chave', ' > ' ORDER BY (e->>'ordem')::int) FROM jsonb_array_elements(r->'paragens') e),
    'ok', r->>'ordem_por' = 'admin' AND r->'paragens'->0->>'chave' = 'F:N'));

  RAISE EXCEPTION 'RESULT %', jsonb_build_object(
    'todos_ok', (SELECT bool_and((x->>'ok')::boolean) FROM jsonb_array_elements(v_out) x),
    'cenarios', v_out)::text;
END $$;

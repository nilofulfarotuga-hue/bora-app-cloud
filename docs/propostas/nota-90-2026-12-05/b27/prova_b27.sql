-- B27 · afirmações numa só sessão, TUDO em ROLLBACK (base local descartável).
-- Cada ASSERT que falhar pára a prova (ON_ERROR_STOP) com a linha que falhou.
\set ON_ERROR_STOP 1
\o /dev/null
BEGIN;

-- Dados de teste (como dono, antes de entrar como utilizador).
INSERT INTO drivers (user_id, name, approval_status, is_banned) VALUES
  ('aaaaaaaa-0000-0000-0000-00000000000a', 'Ana Teste', 'approved', false),
  ('bbbbbbbb-0000-0000-0000-00000000000b', 'Bruno Teste', 'approved', false),
  ('cccccccc-0000-0000-0000-00000000000c', 'Carlos Banido', 'approved', true),
  ('eeeeeeee-0000-0000-0000-00000000000e', 'Eva Pendente', 'pending', false);
INSERT INTO restaurants (id, name, lat, lng) VALUES
  ('loja-1', 'Tasca do Teste', 40.5380, -7.2690),
  ('loja-2', 'Pizzaria Teste', 40.5300, -7.2600);

-- Amanhã em Lisboa e o mesmo dia da semana nas 4 semanas para trás.
CREATE TEMP TABLE t_dia AS SELECT (now() AT TIME ZONE 'Europe/Lisbon')::date + 1 AS amanha;
GRANT SELECT ON t_dia TO authenticated;
INSERT INTO orders (id, created_at, status, restaurant_id, driver_earnings, is_test_order)
SELECT 'O20-' || k,
       (((SELECT amanha FROM t_dia) - 7 * k)::timestamp + time '20:30') AT TIME ZONE 'Europe/Lisbon',
       'delivered', 'loja-1', 3.80 + 0.20 * k, false
  FROM generate_series(1, 4) k;
-- Pedido de TESTE e pedido CANCELADO à mesma hora: não contam.
INSERT INTO orders (id, created_at, status, restaurant_id, driver_earnings, is_test_order) VALUES
  ('O20-teste', (((SELECT amanha FROM t_dia) - 7)::timestamp + time '20:40') AT TIME ZONE 'Europe/Lisbon', 'delivered', 'loja-1', 50, true),
  ('O20-cancel', (((SELECT amanha FROM t_dia) - 7)::timestamp + time '20:45') AT TIME ZONE 'Europe/Lisbon', 'cancelled', 'loja-1', 50, false),
  ('O13-1', (((SELECT amanha FROM t_dia) - 7)::timestamp + time '13:10') AT TIME ZONE 'Europe/Lisbon', 'delivered', 'loja-2', 5.00, false),
  ('O13-2', (((SELECT amanha FROM t_dia) - 14)::timestamp + time '13:20') AT TIME ZONE 'Europe/Lisbon', 'delivered', 'loja-2', 5.00, false);

SET LOCAL ROLE authenticated;

-- T1 · sem sessão
DO $$ BEGIN
  ASSERT (estafeta_agenda_marcar((SELECT amanha FROM t_dia), 12, 15)->>'error') = 'sem_sessao';
  ASSERT (estafeta_agenda_minha()->>'error') = 'sem_sessao';
  ASSERT (estafeta_melhores_horas()->>'error') = 'sem_sessao';
  RAISE NOTICE 'T1 ok: sem sessão recusa marcar, ver e melhores horas';
END $$;

-- T2 · interruptor desligado (nasce false)
SELECT set_config('request.jwt.claim.sub', 'aaaaaaaa-0000-0000-0000-00000000000a', true);
DO $$ BEGIN
  ASSERT (estafeta_agenda_marcar((SELECT amanha FROM t_dia), 12, 15)->>'error') = 'desligado';
  ASSERT (estafeta_melhores_horas()->>'error') = 'desligado';
  ASSERT (estafeta_agenda_minha()->>'ligado')::boolean = false;
  RAISE NOTICE 'T2 ok: desligado recusa marcar e esconde as melhores horas';
END $$;

-- Liga como admin (painel), com auditoria.
SELECT set_config('prova.admin', '1', true);
DO $$ BEGIN
  ASSERT (admin_agenda_configurar(NULL, 20)->>'error') = 'max_dias_fora_de_1_a_14';
  ASSERT (admin_agenda_configurar(true, 3)->>'ok')::boolean;
  RAISE NOTICE 'T3 ok: admin valida 1–14 dias e liga';
END $$;
SELECT set_config('prova.admin', '', true);
RESET ROLE;
DO $$ BEGIN
  ASSERT (SELECT value FROM platform_settings WHERE key = 'feature_agenda_estafeta') = 'true'::jsonb;
  ASSERT (SELECT value FROM platform_settings WHERE key = 'agenda_estafeta_max_dias') = '3'::jsonb;
  ASSERT (SELECT count(*) FROM admin_audit_log WHERE action = 'agenda_estafeta_configurar') = 1;
  RAISE NOTICE 'T3 ok: platform_settings mudou e ficou 1 linha em admin_audit_log';
END $$;
SET LOCAL ROLE authenticated;

-- T4 · quem não é estafeta aprovado não marca
DO $$ BEGIN
  PERFORM set_config('request.jwt.claim.sub', 'cccccccc-0000-0000-0000-00000000000c', true);
  ASSERT (estafeta_agenda_marcar((SELECT amanha FROM t_dia), 12, 15)->>'error') = 'nao_e_estafeta';
  PERFORM set_config('request.jwt.claim.sub', 'eeeeeeee-0000-0000-0000-00000000000e', true);
  ASSERT (estafeta_agenda_marcar((SELECT amanha FROM t_dia), 12, 15)->>'error') = 'nao_e_estafeta';
  PERFORM set_config('request.jwt.claim.sub', 'dddddddd-0000-0000-0000-00000000000d', true); -- cliente
  ASSERT (estafeta_agenda_marcar((SELECT amanha FROM t_dia), 12, 15)->>'error') = 'nao_e_estafeta';
  ASSERT (estafeta_melhores_horas()->>'error') = 'nao_e_estafeta';
  RAISE NOTICE 'T4 ok: banido, pendente e cliente não marcam; cliente não vê melhores horas';
END $$;

-- T5 · Ana marca amanhã das 12 às 15 e mais blocos; as regras
SELECT set_config('request.jwt.claim.sub', 'aaaaaaaa-0000-0000-0000-00000000000a', true);
DO $$
DECLARE d date := (SELECT amanha FROM t_dia); r jsonb;
BEGIN
  r := estafeta_agenda_marcar(d, 12, 15);
  ASSERT (r->>'ok')::boolean, r::text;
  ASSERT (estafeta_agenda_marcar(d, 14, 16)->>'error') = 'sobreposto';
  ASSERT (estafeta_agenda_marcar(d, 11, 13)->>'error') = 'sobreposto';
  ASSERT (estafeta_agenda_marcar(d, 15, 17)->>'ok')::boolean;          -- encostado: vale
  ASSERT (estafeta_agenda_marcar(d, 15, 12)->>'error') = 'horas_invalidas';
  ASSERT (estafeta_agenda_marcar(d, 20, 25)->>'error') = 'horas_invalidas';
  ASSERT (estafeta_agenda_marcar(d - 2, 12, 15)->>'error') = 'dia_fora'; -- ontem
  ASSERT (estafeta_agenda_marcar(d + 3, 12, 15)->>'error') = 'dia_fora'; -- hoje + 4 > 3 dias
  ASSERT (estafeta_agenda_marcar(d + 2, 12, 15)->>'ok')::boolean;        -- hoje + 3: vale
  IF extract(hour FROM (now() AT TIME ZONE 'Europe/Lisbon')) >= 1 THEN
    ASSERT (estafeta_agenda_marcar(d - 1, 0, 1)->>'error') = 'ja_passou';
  END IF;
  ASSERT (estafeta_agenda_marcar(d, 0, 1)->>'ok')::boolean;
  ASSERT (estafeta_agenda_marcar(d, 1, 2)->>'ok')::boolean;
  ASSERT (estafeta_agenda_marcar(d, 3, 4)->>'error') = 'limite_do_dia'; -- 5.º bloco no dia
  ASSERT jsonb_array_length(estafeta_agenda_minha()->'marcacoes') = 5;
  RAISE NOTICE 'T5 ok: marca 12–15; recusa sobreposto, horas erradas, dia fora, já passou e 5.º bloco; encostado vale';
END $$;

-- T6 · RLS: ninguém lê a tabela diretamente (só pelas funções)
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM estafeta_agenda) = 0;
  RAISE NOTICE 'T6 ok: SELECT direto à estafeta_agenda como authenticated devolve 0 linhas (RLS sem políticas)';
END $$;

-- T7 · Bruno marca 13–14; não consegue cancelar a marcação da Ana
SELECT set_config('request.jwt.claim.sub', 'bbbbbbbb-0000-0000-0000-00000000000b', true);
DO $$ BEGIN
  ASSERT (estafeta_agenda_marcar((SELECT amanha FROM t_dia), 13, 14)->>'ok')::boolean;
  ASSERT jsonb_array_length(estafeta_agenda_minha()->'marcacoes') = 1;
  RAISE NOTICE 'T7 ok: Bruno marca 13–14 e só vê a dele';
END $$;
RESET ROLE;
CREATE TEMP TABLE t_ana AS
  SELECT id FROM estafeta_agenda WHERE user_id = 'aaaaaaaa-0000-0000-0000-00000000000a'
   AND dia = (SELECT amanha FROM t_dia) AND hora_inicio = 1;
GRANT SELECT ON t_ana TO authenticated;
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (estafeta_agenda_cancelar((SELECT id FROM t_ana))->>'error') = 'nao_encontrado';
  RAISE NOTICE 'T7 ok: Bruno não cancela a marcação da Ana';
END $$;

-- T8 · o admin vê a cobertura de AMANHÃ (sem dizer o dia)
DO $$ BEGIN
  PERFORM set_config('request.jwt.claim.sub', 'bbbbbbbb-0000-0000-0000-00000000000b', true);
  BEGIN
    PERFORM admin_agenda_cobertura();
    RAISE EXCEPTION 'estafeta não podia ver a cobertura';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  RAISE NOTICE 'T8 ok: estafeta não abre o painel (forbidden)';
END $$;
SELECT set_config('request.jwt.claim.sub', 'aaaaaaaa-0000-0000-0000-00000000000a', true);
SELECT set_config('prova.admin', '1', true);
DO $$
DECLARE c jsonb := admin_agenda_cobertura();

BEGIN
  ASSERT (c->>'dia')::date = (SELECT amanha FROM t_dia), c->>'dia';
  ASSERT (c->>'estafetas_distintos')::int = 2;
  ASSERT (c->'por_hora'->12->>'estafetas')::int = 1;
  ASSERT (c->'por_hora'->13->>'estafetas')::int = 2;
  ASSERT (c->'por_hora'->14->>'estafetas')::int = 1;
  ASSERT (c->'por_hora'->16->>'estafetas')::int = 1;
  ASSERT (c->'por_hora'->17->>'estafetas')::int = 0;
  ASSERT (c->'por_hora'->20->>'procura_media')::numeric = 1.0, c->'por_hora'->20;  -- 4 pedidos / 4 semanas (teste e cancelado fora)
  ASSERT (c->'por_hora'->13->>'procura_media')::numeric = 0.5;
  ASSERT c->'horas_com_procura_sem_estafeta' = '[20]'::jsonb, c->>'horas_com_procura_sem_estafeta';
  ASSERT jsonb_array_length(c->'marcacoes') = 5;
  ASSERT c->'marcacoes'->2->>'estafeta' = 'Ana Teste', c->'marcacoes'->>2;
  RAISE NOTICE 'T8 ok: cobertura de amanhã: 12h=1, 13h=2, 14h=1, 16h=1, 17h=0; procura 20h=1,0 e 13h=0,5; buraco às 20h';
  RAISE NOTICE 'T8 cobertura (resumo): %', jsonb_build_object('dia', c->'dia', 'estafetas', c->'estafetas_distintos', 'buracos', c->'horas_com_procura_sem_estafeta', 'marcacoes', c->'marcacoes');
END $$;
SELECT set_config('prova.admin', '', true);

-- T9 · a Ana cancela o bloco das 15–17: a cobertura das 16h volta a 0
DO $$ DECLARE id15 uuid; BEGIN
  SELECT (m->>'id')::uuid INTO id15 FROM jsonb_array_elements(estafeta_agenda_minha()->'marcacoes') m
   WHERE (m->>'hora_inicio')::int = 15 LIMIT 1;
  ASSERT (estafeta_agenda_cancelar(id15)->>'ok')::boolean;
  ASSERT (estafeta_agenda_cancelar(id15)->>'error') = 'nao_encontrado';
  PERFORM set_config('prova.admin', '1', true);
  ASSERT (admin_agenda_cobertura()->'por_hora'->16->>'estafetas')::int = 0;
  PERFORM set_config('prova.admin', '', true);
  RAISE NOTICE 'T9 ok: cancelar tira da cobertura; cancelar 2 vezes = nao_encontrado';
END $$;

-- T10 · melhores horas e zonas (estafeta aprovado)
DO $$
DECLARE m jsonb := estafeta_melhores_horas(30);
  dow int := extract(isodow FROM (SELECT amanha FROM t_dia))::int;
  h20 jsonb; h13 jsonb;
BEGIN
  ASSERT (m->>'ok')::boolean, m::text;
  SELECT x INTO h20 FROM jsonb_array_elements(m->'horas') x WHERE (x->>'dia_semana')::int = dow AND (x->>'hora')::int = 20;
  SELECT x INTO h13 FROM jsonb_array_elements(m->'horas') x WHERE (x->>'dia_semana')::int = dow AND (x->>'hora')::int = 13;
  ASSERT (h20->>'pedidos')::int = 4, h20::text;
  ASSERT (h20->>'ganho_medio')::numeric = 4.30, h20::text;      -- (4,00+4,20+4,40+4,60)/4
  ASSERT (h13->>'pedidos')::int = 2 AND (h13->>'ganho_medio')::numeric = 5.00, h13::text;
  ASSERT jsonb_array_length(m->'horas') = 2;                     -- teste e cancelado fora
  ASSERT m->'zonas'->0->>'perto_de' = 'Tasca do Teste', m->>'zonas';
  ASSERT (m->'zonas'->0->>'pedidos')::int = 4;
  ASSERT jsonb_array_length(m->'zonas') = 2;
  RAISE NOTICE 'T10 ok: melhores horas: 20h com 4 pedidos e 4,30 EUR de ganho médio; zona 1 perto de Tasca do Teste';
  RAISE NOTICE 'T10 resposta: %', m;
END $$;

-- T11 · desligar no painel: marcações novas recusadas, cancelar continua a funcionar
SELECT set_config('prova.admin', '1', true);
SELECT admin_agenda_configurar(false, NULL);
SELECT set_config('prova.admin', '', true);
DO $$ DECLARE id13 uuid; BEGIN
  ASSERT (estafeta_agenda_marcar((SELECT amanha FROM t_dia), 18, 19)->>'error') = 'desligado';
  SELECT (m->>'id')::uuid INTO id13 FROM jsonb_array_elements(estafeta_agenda_minha()->'marcacoes') m
   WHERE (m->>'hora_inicio')::int = 12 LIMIT 1;
  ASSERT (estafeta_agenda_cancelar(id13)->>'ok')::boolean;
  RAISE NOTICE 'T11 ok: desligado recusa marcar; desmarcar continua possível';
END $$;

-- T12 · dia mais à frente (amanhã+7): a média usa as 4 últimas semanas COMPLETAS,
-- não conta amanhã (futuro, 0 pedidos). Antes dava 0,8 às 20h; agora 1,0.
SELECT set_config('prova.admin', '1', true);
DO $$
DECLARE c jsonb := admin_agenda_cobertura((SELECT amanha FROM t_dia) + 7);
BEGIN
  ASSERT (c->>'dia')::date = (SELECT amanha FROM t_dia) + 7, c->>'dia';
  ASSERT (c->'por_hora'->20->>'procura_media')::numeric = 1.0, c->'por_hora'->20;
  ASSERT (c->'por_hora'->13->>'procura_media')::numeric = 0.5, c->'por_hora'->13;
  RAISE NOTICE 'T12 ok: amanhã+7 usa 4 semanas completas (20h=1,0 e 13h=0,5)';
END $$;
SELECT set_config('prova.admin', '', true);

-- T13 · as auxiliares não são SECURITY DEFINER (não abrem drivers a quem as chame à mão)
RESET ROLE;
DO $$ BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM pg_proc WHERE proname IN
    ('_agenda_estafeta_aprovado', '_agenda_estafeta_ligado', '_agenda_estafeta_max_dias') AND prosecdef);
  ASSERT (SELECT count(*) FROM pg_proc WHERE proname IN
    ('_agenda_estafeta_aprovado', '_agenda_estafeta_ligado', '_agenda_estafeta_max_dias')) = 3;
  RAISE NOTICE 'T13 ok: _agenda_estafeta_aprovado/_ligado/_max_dias sem SECURITY DEFINER';
END $$;

DO $$ BEGIN RAISE NOTICE 'PRONTO B27 (local): todas as afirmações passaram; tudo volta atrás com ROLLBACK'; END $$;
ROLLBACK;

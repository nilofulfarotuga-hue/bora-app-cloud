-- B25 · afirmações numa sessão, tudo em ROLLBACK (Postgres LOCAL, nunca produção).
-- Corre depois de 00_base_local.sql + parte 1 + parte 2 (ver correr_prova.sh).
-- Dois estafetas: A (perto da loja, sem modo casa) e B (um pouco mais longe, a caminho
-- de casa, a norte). "Quem recebe a oferta" = a 1.ª linha livre de
-- dispatch_candidatos_entrega, como o findNextDriver do dispatch-engine.
\set ON_ERROR_STOP on
BEGIN;

INSERT INTO public.orders (id, status, service_type, vendor_name, pickup_lat, pickup_lng, dropoff_lat, dropoff_lng,
                           errand_location_lat, errand_location_lng, restaurant_id) VALUES
  ('N-norte', 'callingDriver', 'restaurant', 'Loja L', 40.5373, -7.2680, 40.5650, -7.2680, NULL, NULL, 'loja-l'),
  ('S-sul',   'callingDriver', 'restaurant', 'Loja L', 40.5373, -7.2680, 40.5100, -7.2680, NULL, NULL, 'loja-l'),
  ('F-favor', 'callingDriver', 'errand',     'Favor',  40.5373, -7.2680, NULL,    NULL,    40.5650, -7.2680, NULL),
  ('X-longe', 'callingDriver', 'restaurant', 'Loja M', 40.5000, -7.2680, 40.5700, -7.2680, NULL, NULL, 'loja-m');

-- Quem recebe a oferta, saltando os já tentados (findNextDriver do dispatch-engine).
CREATE FUNCTION pg_temp.oferta(p_order text, p_tentados uuid[] DEFAULT '{}') RETURNS text LANGUAGE sql AS $$
  SELECT d.name FROM public.dispatch_candidatos_entrega(p_order) c
    JOIN public.drivers d ON d.user_id = c.user_id
   WHERE NOT (c.user_id = ANY(p_tentados)) LIMIT 1 $$;
CREATE FUNCTION pg_temp.lista(p_order text) RETURNS text LANGUAGE sql AS $$
  SELECT string_agg(d.name, ' > ' ORDER BY c.ord) FROM public.dispatch_candidatos_entrega(p_order)
    WITH ORDINALITY c(driver_id, user_id, lat, lng, vehicle_type, dist_km, mesma_loja, ord)
    JOIN public.drivers d ON d.user_id = c.user_id $$;
CREATE FUNCTION pg_temp.como(p_uid text) RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claim.sub', p_uid, true) $$;
CREATE FUNCTION pg_temp.liga(p boolean) RETURNS void LANGUAGE sql AS $$
  UPDATE public.platform_settings SET value = to_jsonb(p) WHERE key = 'feature_caminho_casa' $$;

DO $$
DECLARE
  A constant uuid := 'aaaaaaaa-0000-0000-0000-00000000000a';
  B constant uuid := 'bbbbbbbb-0000-0000-0000-00000000000b';
  r jsonb; v text; n int; t text;
BEGIN
  -- T0 nasce desligado e a ordem é a de hoje
  ASSERT (SELECT value FROM platform_settings WHERE key = 'feature_caminho_casa') = 'false'::jsonb, 'T0 interruptor nasce false';
  ASSERT pg_temp.lista('N-norte') = 'Estafeta A > Estafeta B', 'T0 ordem de hoje: A (mais perto) > B';
  PERFORM pg_temp.como(B::text);
  r := public.estafeta_caminho_casa_marcar(40.5800, -7.2680, 'Casa');
  ASSERT r->>'error' = 'desligado', 'T0 desligado recusa marcar: ' || r::text;
  ASSERT (SELECT count(*) FROM estafeta_caminho_casa) = 0, 'T0 nada gravado';
  RAISE NOTICE 'T0 desligado: lista N = %, marcar = %', pg_temp.lista('N-norte'), r->>'error';

  -- T1 ligado mas ninguém marcou: ordem igual à de hoje
  PERFORM pg_temp.liga(true);
  ASSERT pg_temp.lista('N-norte') = 'Estafeta A > Estafeta B', 'T1 ligado sem destino = ordem de hoje';
  ASSERT pg_temp.lista('S-sul')   = 'Estafeta A > Estafeta B', 'T1 S igual';

  -- T2 B marca casa a norte (1.ª vez do dia)
  r := public.estafeta_caminho_casa_marcar(40.5800, -7.2680, 'Casa');
  ASSERT (r->>'ok')::boolean AND (r->>'restam_hoje')::int = 1, 'T2 marcar ok, resta 1: ' || r::text;
  r := public.estafeta_caminho_casa_estado();
  ASSERT (r->'ativo'->>'destino_nome') = 'Casa' AND (r->>'usadas_hoje')::int = 1
         AND (r->'ativo'->>'faltam_min')::int BETWEEN 89 AND 90, 'T2 estado: ' || r::text;
  RAISE NOTICE 'T2 B marcou casa: %', r::text;

  -- T3 PREFERÊNCIA: pedido para norte vai primeiro ao B; o A continua na lista
  ASSERT pg_temp.lista('N-norte') = 'Estafeta B > Estafeta A', 'T3 N: B primeiro, A continua: ' || pg_temp.lista('N-norte');
  ASSERT pg_temp.oferta('N-norte') = 'Estafeta B', 'T3 oferta N vai ao B';
  -- NUNCA BLOQUEIA: B recusa (fica nos tentados) -> o pedido segue para o A
  ASSERT pg_temp.oferta('N-norte', ARRAY[B]) = 'Estafeta A', 'T3 B recusa -> A recebe';
  -- Pedido para sul (sentido contrário): ordem de sempre e o B continua a recebê-lo se o A recusar
  ASSERT pg_temp.lista('S-sul') = 'Estafeta A > Estafeta B', 'T3 S: ordem de sempre';
  ASSERT pg_temp.oferta('S-sul', ARRAY[A]) = 'Estafeta B', 'T3 S: B não fica bloqueado';
  -- Favor sem dropoff_lat usa o sítio do favor
  ASSERT pg_temp.lista('F-favor') = 'Estafeta B > Estafeta A', 'T3 favor no sentido: B primeiro';
  -- Recolha longe (desvio grande: 3,3 km para trás) -> não conta como "no sentido"
  ASSERT NOT public._caminho_casa_no_sentido(B, 40.5300, -7.2680, 'X-longe'), 'T3 desvio grande = false';
  RAISE NOTICE 'T3 N = % | oferta N = % | B recusa -> % | S = % | favor = %',
    pg_temp.lista('N-norte'), pg_temp.oferta('N-norte'), pg_temp.oferta('N-norte', ARRAY[B]),
    pg_temp.lista('S-sul'), pg_temp.lista('F-favor');
  -- PRIORIDADE PAGA À FRENTE (Danilo 07/12/2026): o A compra prioridade com tokens e o B
  -- continua a caminho de casa no sentido do pedido -> a oferta vai primeiro ao A.
  UPDATE drivers SET priority_until = now() + interval '1 hour' WHERE user_id = A;
  ASSERT pg_temp.lista('N-norte') = 'Estafeta A > Estafeta B', 'T3 prioridade paga à frente do caminho de casa: ' || pg_temp.lista('N-norte');
  ASSERT pg_temp.oferta('N-norte') = 'Estafeta A', 'T3 oferta N vai ao A (prioridade paga)';
  ASSERT pg_temp.oferta('N-norte', ARRAY[A]) = 'Estafeta B', 'T3 A recusa -> B (a caminho de casa) recebe';
  RAISE NOTICE 'T3 A com prioridade paga e B a caminho de casa: N = % | oferta = %',
    pg_temp.lista('N-norte'), pg_temp.oferta('N-norte');
  UPDATE drivers SET priority_until = NULL WHERE user_id = A;
  ASSERT pg_temp.lista('N-norte') = 'Estafeta B > Estafeta A', 'T3 sem prioridade volta: B primeiro';

  -- T4 mesma loja continua acima de tudo: A já leva um pedido da loja L
  INSERT INTO orders (id, status, service_type, restaurant_id, assigned_driver_id, driver_id)
  VALUES ('L-ativo', 'pickedUp', 'restaurant', 'loja-l', A::text, A);
  ASSERT pg_temp.lista('N-norte') = 'Estafeta A > Estafeta B', 'T4 mesma loja ganha ao caminho de casa';
  RAISE NOTICE 'T4 A com pedido da mesma loja: N = %', pg_temp.lista('N-norte');
  DELETE FROM orders WHERE id = 'L-ativo';

  -- T5 trocar destino com o modo ligado não gasta outra vez
  r := public.estafeta_caminho_casa_marcar(40.5790, -7.2690, 'Casa da mãe');
  ASSERT (r->>'trocou_destino')::boolean, 'T5 trocou destino';
  ASSERT (public.estafeta_caminho_casa_estado()->>'usadas_hoje')::int = 1, 'T5 continua 1 usada';

  -- T6 duas vezes por dia: parar, 2.ª vez ok, parar, 3.ª vez recusada
  r := public.estafeta_caminho_casa_parar();
  ASSERT (r->>'parou')::boolean, 'T6 parou';
  ASSERT pg_temp.lista('N-norte') = 'Estafeta A > Estafeta B', 'T6 parado = ordem de sempre';
  r := public.estafeta_caminho_casa_marcar(40.5800, -7.2680, 'Casa');
  ASSERT (r->>'ok')::boolean AND (r->>'restam_hoje')::int = 0, 'T6 2.ª vez ok: ' || r::text;
  PERFORM public.estafeta_caminho_casa_parar();
  r := public.estafeta_caminho_casa_marcar(40.5800, -7.2680, 'Casa');
  ASSERT r->>'error' = 'limite_do_dia', 'T6 3.ª vez recusada: ' || r::text;
  RAISE NOTICE 'T6 3.ª vez no mesmo dia: %', r::text;

  -- T7 expira sozinho: 2.º dia simulado (ativações de ontem não contam)
  UPDATE estafeta_caminho_casa SET ativado_em = ativado_em - interval '1 day';
  r := public.estafeta_caminho_casa_marcar(40.5800, -7.2680, 'Casa');
  ASSERT (r->>'ok')::boolean, 'T7 dia novo volta a poder: ' || r::text;
  ASSERT pg_temp.oferta('N-norte') = 'Estafeta B', 'T7 ativo de novo';
  UPDATE estafeta_caminho_casa SET valido_ate = now() - interval '1 second' WHERE terminado_em IS NULL;
  ASSERT pg_temp.lista('N-norte') = 'Estafeta A > Estafeta B', 'T7 expirado = ordem de sempre';
  ASSERT (public.estafeta_caminho_casa_estado()->'ativo') IS NULL OR
         jsonb_typeof(public.estafeta_caminho_casa_estado()->'ativo') = 'null', 'T7 estado sem ativo';
  UPDATE estafeta_caminho_casa SET valido_ate = now() + interval '30 minutes' WHERE terminado_em IS NULL;

  -- T8 valores estragados nunca partem o despacho
  UPDATE platform_settings SET value = '"abc"'::jsonb WHERE key = 'caminho_casa_avanco_min_km';
  t := pg_temp.lista('N-norte');
  ASSERT t = 'Estafeta A > Estafeta B', 'T8 avanço estragado: sem preferência, sem erro: ' || coalesce(t, 'NULL');
  UPDATE platform_settings SET value = '1'::jsonb WHERE key = 'caminho_casa_avanco_min_km';
  UPDATE platform_settings SET value = '"sim"'::jsonb WHERE key = 'feature_caminho_casa';
  ASSERT pg_temp.lista('N-norte') = 'Estafeta A > Estafeta B', 'T8 interruptor estragado: ordem de sempre';
  PERFORM pg_temp.liga(true);
  ASSERT pg_temp.lista('N-norte') = 'Estafeta B > Estafeta A', 'T8 de volta: B primeiro';
  RAISE NOTICE 'T8 valores estragados: lista N = % (sem erro)', t;

  -- T9 quem não pode
  PERFORM pg_temp.como('');
  ASSERT public.estafeta_caminho_casa_marcar(40.58, -7.268)->>'error' = 'unauthorized', 'T9 sem sessão';
  ASSERT public.estafeta_caminho_casa_estado()->>'error' = 'unauthorized', 'T9 estado sem sessão';
  PERFORM pg_temp.como('99999999-0000-0000-0000-000000000099');
  ASSERT public.estafeta_caminho_casa_marcar(40.58, -7.268)->>'error' = 'nao_e_estafeta', 'T9 não estafeta';
  PERFORM pg_temp.como(A::text);
  ASSERT public.estafeta_caminho_casa_marcar(0, 0)->>'error' = 'destino_invalido', 'T9 0,0';
  ASSERT public.estafeta_caminho_casa_marcar(95, 0)->>'error' = 'destino_invalido', 'T9 lat > 90';
  ASSERT public.estafeta_caminho_casa_marcar(NULL, 0)->>'error' = 'destino_invalido', 'T9 nulo';

  -- T10 painel admin
  BEGIN
    PERFORM public.admin_caminho_casa_painel(7);
    RAISE EXCEPTION 'T10 devia recusar não-admin';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  PERFORM set_config('prova.admin', '1', true);
  r := public.admin_caminho_casa_painel(1);
  ASSERT (r->>'ligado')::boolean AND (r->>'ativos_agora')::int = 1 AND (r->'totais'->>'ativacoes')::int >= 1,
         'T10 painel: ' || r::text;
  ASSERT public.admin_caminho_casa_configurar(p_vezes_dia => 9)->>'error' = 'vezes_fora_de_1_a_5', 'T10 valida vezes';
  ASSERT public.admin_caminho_casa_configurar(p_desvio_max_km => 0.1)->>'error' = 'desvio_fora_de_0_5_a_15', 'T10 valida desvio';
  ASSERT (public.admin_caminho_casa_configurar(p_vezes_dia => 3, p_validade_min => 60)->>'ok')::boolean, 'T10 grava';
  ASSERT (SELECT value FROM platform_settings WHERE key = 'caminho_casa_vezes_dia') = '3'::jsonb, 'T10 vezes = 3';
  ASSERT (SELECT count(*) FROM admin_audit_log WHERE action = 'caminho_casa_configurar') = 1, 'T10 auditado';
  ASSERT (public.admin_caminho_casa_configurar(p_ligado => false)->>'ok')::boolean, 'T10 desliga';
  ASSERT pg_temp.lista('N-norte') = 'Estafeta A > Estafeta B', 'T10 desligado no painel = ordem de sempre';
  RAISE NOTICE 'T10 painel: totais = %, ultimas = %', r->'totais', jsonb_array_length(r->'ultimas');
  PERFORM set_config('prova.admin', '', true);
END $$;

-- T11 RLS: o estafeta não lê nem escreve a tabela diretamente (só pelas funções).
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', 'bbbbbbbb-0000-0000-0000-00000000000b', true);
DO $$
DECLARE n int;
BEGIN
  SELECT count(*) INTO n FROM public.estafeta_caminho_casa;
  ASSERT n = 0, 'T11 RLS: o estafeta não vê linhas diretamente (viu ' || n || ')';
  BEGIN
    INSERT INTO public.estafeta_caminho_casa (user_id, destino_lat, destino_lng, valido_ate)
    VALUES (auth.uid(), 40.6, -7.2, now() + interval '9 hours');
    RAISE EXCEPTION 'T11 devia recusar o INSERT direto';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  RAISE NOTICE 'T11 RLS: leitura direta = % linhas, escrita direta recusada', n;
END $$;
RESET ROLE;

-- T12 a casa do estafeta não se descobre pela função (revisão 07/12/2026).
-- Pior caso de produção: o ACL por defeito do schema public dá EXECUTE a authenticated.
-- B tem o modo ligado (destino 40.58, -7.268) e o interruptor está ligado.
GRANT EXECUTE ON FUNCTION public._caminho_casa_no_sentido(uuid, double precision, double precision, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.dispatch_candidatos_entrega(text) TO authenticated;
SELECT pg_temp.liga(true);
INSERT INTO public.estafeta_caminho_casa (user_id, destino_lat, destino_lng, destino_nome, valido_ate)
VALUES ('bbbbbbbb-0000-0000-0000-00000000000b', 40.58, -7.268, 'Casa', now() + interval '60 minutes');
DO $$
DECLARE n int;
BEGIN
  ASSERT NOT (SELECT p.prosecdef FROM pg_proc p
               WHERE p.oid = 'public._caminho_casa_no_sentido(uuid,double precision,double precision,text)'::regprocedure),
         'T12 _caminho_casa_no_sentido tem de ser SECURITY INVOKER';
  -- Controlo: o mesmo varrimento feito pelo dono responde t e f (o varrimento deteta a casa).
  SELECT count(DISTINCT public._caminho_casa_no_sentido('bbbbbbbb-0000-0000-0000-00000000000b', g / 100.0, -7.268, 'N-norte'))
    INTO n FROM generate_series(4040, 4070) g;
  ASSERT n = 2, 'T12 controlo: o dono devia ver t e f no varrimento (viu ' || n || ' valores)';
END $$;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '99999999-0000-0000-0000-000000000099', true);
DO $$
DECLARE n_true int; n_total int; v_primeiro uuid;
BEGIN
  SELECT count(*) FILTER (WHERE r), count(*) INTO n_true, n_total
    FROM (SELECT public._caminho_casa_no_sentido('bbbbbbbb-0000-0000-0000-00000000000b', g / 100.0, -7.268, 'N-norte') AS r
            FROM generate_series(4040, 4070) g) x;
  ASSERT n_true = 0, 'T12 um cliente chamou a função diretamente e viu true ' || n_true || ' vezes';
  ASSERT NOT public._caminho_casa_no_sentido('bbbbbbbb-0000-0000-0000-00000000000b', 40.5373, -7.268, 'N-norte'),
         'T12 chamada direta no ponto certo também tem de dar false';
  -- Pelo despacho (SECURITY DEFINER do postgres) a preferência continua a funcionar.
  SELECT c.user_id INTO v_primeiro FROM public.dispatch_candidatos_entrega('N-norte') c LIMIT 1;
  ASSERT v_primeiro = 'bbbbbbbb-0000-0000-0000-00000000000b', 'T12 pelo despacho B continua primeiro';
  RAISE NOTICE 'T12 cliente varreu % posições: true = % | pelo despacho o 1.º continua a ser B', n_total, n_true;
END $$;
RESET ROLE;

DO $$ BEGIN RAISE NOTICE 'PRONTO B25: T0-T12 passaram (tudo em ROLLBACK).'; END $$;
ROLLBACK;

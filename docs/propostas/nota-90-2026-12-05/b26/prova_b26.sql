-- B26 · afirmações de uma só sessão (Postgres LOCAL). Tudo o que escreve corre dentro de
-- BEGIN ... ROLLBACK: no fim a base fica como estava. A corrida de dois estafetas ao mesmo
-- tempo está em correr_prova.sh (precisa de duas ligações reais).
\set ON_ERROR_STOP 1
\set QUIET 1

-- T0 · sem sessão (anon): as duas funções recusam.
SET ROLE anon;
DO $$ BEGIN
  PERFORM set_config('request.jwt.claim.sub', '', false);
  IF public.estafeta_pedidos_a_espera()->>'error' IS DISTINCT FROM 'unauthorized' THEN RAISE EXCEPTION 'T0 lista sem sessão'; END IF;
  IF public.estafeta_fico_com_este('P1-perto')->>'error' IS DISTINCT FROM 'unauthorized' THEN RAISE EXCEPTION 'T0 fico sem sessão'; END IF;
  RAISE NOTICE 'OK T0 sem sessão: unauthorized nas duas';
END $$;
RESET ROLE;

-- T1 · interruptor nasce DESLIGADO.
SET ROLE authenticated;
DO $$ BEGIN
  PERFORM set_config('request.jwt.claim.sub', 'aaaaaaaa-0000-0000-0000-00000000000a', false);
  IF (public.estafeta_pedidos_a_espera()->>'ligado')::boolean IS DISTINCT FROM false THEN RAISE EXCEPTION 'T1 lista devia vir desligada'; END IF;
  IF public.estafeta_fico_com_este('P1-perto')->>'error' IS DISTINCT FROM 'desligado' THEN RAISE EXCEPTION 'T1 fico devia recusar'; END IF;
  IF (SELECT status FROM public.orders WHERE id = 'P1-perto') <> 'callingDriver' THEN RAISE EXCEPTION 'T1 mexeu no pedido'; END IF;
  RAISE NOTICE 'OK T1 desligado: lista vazia, fico recusa, pedido intacto';
END $$;
RESET ROLE;

-- Liga o interruptor para o resto da prova (base descartável).
UPDATE public.platform_settings SET value = 'true'::jsonb WHERE key = 'feature_pedidos_a_espera';

SET ROLE authenticated;
-- T2 · a lista do estafeta A (mota, centro da Guarda, raio 5 km).
DO $$
DECLARE r jsonb; ids text[]; p1 jsonb; p2 jsonb; p6 jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', 'aaaaaaaa-0000-0000-0000-00000000000a', false);
  r := public.estafeta_pedidos_a_espera();
  SELECT array_agg(e->>'order_id' ORDER BY n) INTO ids FROM jsonb_array_elements(r->'pedidos') WITH ORDINALITY t(e, n);
  RAISE NOTICE 'T2 lista de A: %', ids;
  -- Fora: P3 (precisa carro), P4 (15 km), P5 (já tem estafeta), P7 (loja demo), E* (ativos).
  IF ids IS DISTINCT FROM ARRAY['P6-favor', 'P1-perto', 'P2-oferta-C'] THEN RAISE EXCEPTION 'T2 lista errada: %', ids; END IF;
  SELECT e INTO p1 FROM jsonb_array_elements(r->'pedidos') e WHERE e->>'order_id' = 'P1-perto';
  SELECT e INTO p2 FROM jsonb_array_elements(r->'pedidos') e WHERE e->>'order_id' = 'P2-oferta-C';
  SELECT e INTO p6 FROM jsonb_array_elements(r->'pedidos') e WHERE e->>'order_id' = 'P6-favor';
  RAISE NOTICE 'T2 P1: %', p1;
  IF (p1->>'ganho')::numeric <> 4.60 OR (p1->>'gorjeta')::numeric <> 1.00 OR (p1->>'paragens')::int <> 2
     OR (p1->>'km_entrega')::numeric <> 2.1 OR (p1->>'km_ate_recolha')::numeric NOT BETWEEN 0.1 AND 0.4
     OR (p1->>'oferecido_a_outro')::boolean OR NOT (p1->>'pode_ficar')::boolean
     OR (p1->>'a_espera_seg')::int NOT BETWEEN 230 AND 260 THEN RAISE EXCEPTION 'T2 P1 errado: %', p1; END IF;
  IF NOT (p2->>'oferecido_a_outro')::boolean OR (p2->>'oferta_faltam_seg')::int NOT BETWEEN 1 AND 40 THEN RAISE EXCEPTION 'T2 P2 errado: %', p2; END IF;
  IF (p6->>'paragens')::int <> 4 THEN RAISE EXCEPTION 'T2 P6 paragens: %', p6; END IF;
  IF (r->>'raio_km')::numeric <> 5 THEN RAISE EXCEPTION 'T2 raio'; END IF;
  RAISE NOTICE 'OK T2 lista: ganho, gorjeta, km, paragens (favor = 4), oferta de outro marcada e no fim';
END $$;

-- T3 · o estafeta C (carro) também vê o pedido que precisa de carro.
DO $$
DECLARE ids text[];
BEGIN
  PERFORM set_config('request.jwt.claim.sub', 'cccccccc-0000-0000-0000-00000000000c', false);
  SELECT array_agg(e->>'order_id') INTO ids FROM jsonb_array_elements(public.estafeta_pedidos_a_espera()->'pedidos') e;
  IF NOT ('P3-carro' = ANY(ids)) THEN RAISE EXCEPTION 'T3 C devia ver P3: %', ids; END IF;
  RAISE NOTICE 'OK T3 carro vê o pedido de carro: %', ids;
END $$;

-- T4 · offline, papel desligado, ocupado, demo.
DO $$
DECLARE r jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', 'dddddddd-0000-0000-0000-00000000000d', false);
  r := public.estafeta_pedidos_a_espera();
  IF (r->>'online')::boolean OR jsonb_array_length(r->'pedidos') <> 0 THEN RAISE EXCEPTION 'T4 offline: %', r; END IF;
  PERFORM set_config('request.jwt.claim.sub', 'ffffffff-0000-0000-0000-00000000000f', false);
  r := public.estafeta_pedidos_a_espera();
  IF (r->>'online')::boolean OR jsonb_array_length(r->'pedidos') <> 0 THEN RAISE EXCEPTION 'T4 papel desligado: %', r; END IF;
  PERFORM set_config('request.jwt.claim.sub', 'eeeeeeee-0000-0000-0000-00000000000e', false);
  r := public.estafeta_pedidos_a_espera();
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(r->'pedidos') e WHERE (e->>'pode_ficar')::boolean) THEN RAISE EXCEPTION 'T4 ocupado pode ficar: %', r; END IF;
  -- Com o modo demonstração ligado para A, A só vê o pedido demo.
  PERFORM set_config('prova.demo_uid', 'aaaaaaaa-0000-0000-0000-00000000000a', false);
  PERFORM set_config('request.jwt.claim.sub', 'aaaaaaaa-0000-0000-0000-00000000000a', false);
  r := public.estafeta_pedidos_a_espera();
  IF (SELECT array_agg(e->>'order_id') FROM jsonb_array_elements(r->'pedidos') e) IS DISTINCT FROM ARRAY['P7-demo'] THEN RAISE EXCEPTION 'T4 demo: %', r; END IF;
  PERFORM set_config('prova.demo_uid', '', false);
  RAISE NOTICE 'OK T4 offline e papel desligado: lista vazia; ocupado: pode_ficar=false; demo só para o estafeta demo';
END $$;

-- T5 · "Fico com este": recusas e sucesso (em ROLLBACK).
BEGIN;
DO $$
DECLARE r jsonb; o record; n int;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', 'bbbbbbbb-0000-0000-0000-00000000000b', false);
  r := public.estafeta_fico_com_este('P2-oferta-C');
  IF r->>'error' IS DISTINCT FROM 'oferecido_a_outro' OR (r->>'faltam_seg')::int NOT BETWEEN 1 AND 40 THEN RAISE EXCEPTION 'T5 oferta de outro: %', r; END IF;
  RAISE NOTICE 'T5 B tenta P2 (oferecido a C): %', r;
  PERFORM set_config('request.jwt.claim.sub', 'eeeeeeee-0000-0000-0000-00000000000e', false);
  IF public.estafeta_fico_com_este('P1-perto')->>'error' IS DISTINCT FROM 'estafeta_ocupado' THEN RAISE EXCEPTION 'T5 ocupado'; END IF;
  PERFORM set_config('request.jwt.claim.sub', 'dddddddd-0000-0000-0000-00000000000d', false);
  IF public.estafeta_fico_com_este('P1-perto')->>'error' IS DISTINCT FROM 'estafeta_offline' THEN RAISE EXCEPTION 'T5 offline'; END IF;
  PERFORM set_config('request.jwt.claim.sub', 'aaaaaaaa-0000-0000-0000-00000000000a', false);
  IF public.estafeta_fico_com_este('P3-carro')->>'error' IS DISTINCT FROM 'precisa_carro' THEN RAISE EXCEPTION 'T5 carro'; END IF;
  IF public.estafeta_fico_com_este('P4-longe')->>'error' IS DISTINCT FROM 'longe_demais' THEN RAISE EXCEPTION 'T5 longe'; END IF;
  IF public.estafeta_fico_com_este('P5-ja-tem')->>'error' IS DISTINCT FROM 'ja_tem_estafeta' THEN RAISE EXCEPTION 'T5 ja tem'; END IF;
  IF public.estafeta_fico_com_este('P7-demo')->>'error' IS DISTINCT FROM 'pedido_indisponivel' THEN RAISE EXCEPTION 'T5 demo'; END IF;
  IF public.estafeta_fico_com_este('nao-existe')->>'error' IS DISTINCT FROM 'pedido_inexistente' THEN RAISE EXCEPTION 'T5 inexistente'; END IF;
  PERFORM set_config('prova.fiscal_bloqueado', 'aaaaaaaa-0000-0000-0000-00000000000a', false);
  IF public.estafeta_fico_com_este('P1-perto')->>'error' IS DISTINCT FROM 'estafeta_sem_nif_atividade' THEN RAISE EXCEPTION 'T5 fiscal'; END IF;
  PERFORM set_config('prova.fiscal_bloqueado', '', false);
  IF (SELECT assigned_driver_id FROM public.orders WHERE id = 'P1-perto') IS NOT NULL THEN RAISE EXCEPTION 'T5 recusa mexeu no pedido'; END IF;

  r := public.estafeta_fico_com_este('P1-perto');
  RAISE NOTICE 'T5 A fica com P1: %', r;
  IF NOT (r->>'ok')::boolean OR r->>'via' <> 'pedidos_a_espera' THEN RAISE EXCEPTION 'T5 sucesso: %', r; END IF;
  SELECT * INTO o FROM public.orders WHERE id = 'P1-perto';
  IF o.status <> 'driverAccepted' OR o.assigned_driver_id <> 'aaaaaaaa-0000-0000-0000-00000000000a'
     OR o.driver_id <> 'aaaaaaaa-0000-0000-0000-00000000000a' OR o.driver_phone <> '911000001'
     OR o.current_driver_offer_id IS NOT NULL OR o.driver_offer_expires_at IS NOT NULL
     OR current_setting('app.order_transition_source', true) <> 'estafeta_fico_com_este' THEN
    RAISE EXCEPTION 'T5 pedido depois de ficar: %', row_to_json(o);
  END IF;
  r := public.estafeta_fico_com_este('P1-perto');
  IF NOT (r->>'idempotent')::boolean THEN RAISE EXCEPTION 'T5 idempotente: %', r; END IF;
  PERFORM set_config('request.jwt.claim.sub', 'bbbbbbbb-0000-0000-0000-00000000000b', false);
  IF public.estafeta_fico_com_este('P1-perto')->>'error' IS DISTINCT FROM 'ja_tem_estafeta' THEN RAISE EXCEPTION 'T5 B depois de A'; END IF;
  -- A RPC oficial do despacho continua igual: C aceita a oferta dele (P2).
  PERFORM set_config('request.jwt.claim.sub', 'cccccccc-0000-0000-0000-00000000000c', false);
  r := public.driver_accept_offer('P2-oferta-C');
  IF NOT (r->>'ok')::boolean THEN RAISE EXCEPTION 'T5 driver_accept_offer: %', r; END IF;
  -- O registo não se lê com sessão de estafeta (RLS sem políticas).
  SELECT count(*) INTO n FROM public.pedidos_a_espera_registo;
  IF n <> 0 THEN RAISE EXCEPTION 'T5 estafeta leu o registo (% linhas)', n; END IF;
  RAISE NOTICE 'OK T5 recusas (oferta de outro, ocupado, offline, carro, longe, já tem, demo, inexistente, NIF) sem mexer no pedido; A fica; repetir = idempotente; B depois = ja_tem_estafeta; driver_accept_offer intacta; registo fechado a estafetas';
END $$;
RESET ROLE;
SELECT 'T5 registo (como postgres): ' || string_agg(resultado, ', ' ORDER BY id) AS registo FROM public.pedidos_a_espera_registo;
ROLLBACK;

-- T6 · painel admin (em ROLLBACK).
BEGIN;
SET LOCAL ROLE authenticated;
DO $$
DECLARE r jsonb; falhou boolean := false;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', 'aaaaaaaa-0000-0000-0000-00000000000a', true);
  BEGIN PERFORM public.admin_pedidos_a_espera_painel(7); EXCEPTION WHEN insufficient_privilege THEN falhou := true; END;
  IF NOT falhou THEN RAISE EXCEPTION 'T6 estafeta abriu o painel admin'; END IF;
  PERFORM set_config('prova.admin', '1', true);
  r := public.admin_pedidos_a_espera_configurar(NULL, 25);
  IF r->>'error' IS DISTINCT FROM 'raio_fora_de_1_a_20' THEN RAISE EXCEPTION 'T6 raio 25: %', r; END IF;
  r := public.admin_pedidos_a_espera_configurar(NULL, 3);
  IF NOT (r->>'ok')::boolean THEN RAISE EXCEPTION 'T6 raio 3: %', r; END IF;
  r := public.admin_pedidos_a_espera_painel(7);
  RAISE NOTICE 'T6 painel: ligado=% raio=% a_espera_agora=%', r->>'ligado', r->>'raio_km', jsonb_array_length(r->'a_espera_agora');
  IF (r->>'raio_km')::numeric <> 3 OR NOT (r->>'ligado')::boolean OR jsonb_array_length(r->'a_espera_agora') <> 6 THEN RAISE EXCEPTION 'T6 painel: %', r; END IF;
  RAISE NOTICE 'OK T6 painel: estafeta barrado, raio validado (1 a 20), gravado e lido de volta';
END $$;
RESET ROLE;
SELECT 'T6 auditoria: ' || action || ' ' || details::text AS auditoria FROM public.admin_audit_log;
ROLLBACK;
SELECT 'T6 depois do ROLLBACK, raio = ' || value::text AS raio FROM public.platform_settings WHERE key = 'pedidos_a_espera_raio_km';

-- T7 · revisão 07/12: um cliente com sessão NÃO lê o GPS/telefone de outro estafeta pela
-- função auxiliar _pedidos_a_espera_estafeta (o PostgREST expõe funções com '_').
-- Montado como em produção: EXECUTE a authenticated (pg_default_acl) e RLS de drivers
-- drivers_select_own (user_id = auth.uid()). Tudo em ROLLBACK.
BEGIN;
GRANT EXECUTE ON FUNCTION public._pedidos_a_espera_estafeta(uuid) TO authenticated;
DO $$ BEGIN
  IF (SELECT prosecdef FROM pg_proc WHERE oid = 'public._pedidos_a_espera_estafeta(uuid)'::regprocedure)
  THEN RAISE EXCEPTION 'T7 _pedidos_a_espera_estafeta não pode ser SECURITY DEFINER'; END IF;
END $$;
SET LOCAL ROLE authenticated;
DO $$ DECLARE n int; BEGIN
  -- Sem RLS em drivers (pior caso): a guarda p_uid = auth.uid() já fecha.
  PERFORM set_config('request.jwt.claim.sub', '99999999-0000-0000-0000-000000000099', true);
  SELECT count(*) INTO n FROM public._pedidos_a_espera_estafeta('aaaaaaaa-0000-0000-0000-00000000000a');
  IF n <> 0 THEN RAISE EXCEPTION 'T7 cliente leu o estafeta A sem RLS (% linhas)', n; END IF;
  PERFORM set_config('request.jwt.claim.sub', 'bbbbbbbb-0000-0000-0000-00000000000b', true);
  SELECT count(*) INTO n FROM public._pedidos_a_espera_estafeta('aaaaaaaa-0000-0000-0000-00000000000a');
  IF n <> 0 THEN RAISE EXCEPTION 'T7 estafeta B leu o estafeta A (% linhas)', n; END IF;
END $$;
RESET ROLE;
ALTER TABLE public.drivers ENABLE ROW LEVEL SECURITY;
CREATE POLICY drivers_select_own ON public.drivers FOR SELECT TO authenticated USING (user_id = auth.uid());
SET LOCAL ROLE authenticated;
DO $$ DECLARE n int; r jsonb; BEGIN
  PERFORM set_config('request.jwt.claim.sub', '99999999-0000-0000-0000-000000000099', true);
  SELECT count(*) INTO n FROM public._pedidos_a_espera_estafeta('aaaaaaaa-0000-0000-0000-00000000000a');
  IF n <> 0 THEN RAISE EXCEPTION 'T7 cliente leu o estafeta A com RLS (% linhas)', n; END IF;
  -- O próprio estafeta continua a ver-se, e a lista (função definer) continua a funcionar.
  PERFORM set_config('request.jwt.claim.sub', 'aaaaaaaa-0000-0000-0000-00000000000a', true);
  SELECT count(*) INTO n FROM public._pedidos_a_espera_estafeta('aaaaaaaa-0000-0000-0000-00000000000a');
  IF n <> 1 THEN RAISE EXCEPTION 'T7 A devia ver a própria linha (% linhas)', n; END IF;
  r := public.estafeta_pedidos_a_espera();
  IF NOT (r->>'ok')::boolean OR jsonb_array_length(r->'pedidos') < 1 THEN RAISE EXCEPTION 'T7 lista de A com RLS: %', r; END IF;
  RAISE NOTICE 'OK T7 cliente e outro estafeta: 0 linhas (sem e com RLS); A vê-se a si e a lista funciona (% pedidos)', jsonb_array_length(r->'pedidos');
END $$;
RESET ROLE;
ROLLBACK;

-- T8 · revisão 07/12: oferta_ocupada (a regra do despacho) e entrega só com a cidade.
-- A tem uma oferta viva noutro pedido (Q-oferta-A, loja-z): não pode ficar com P1 (loja-a)
-- nem com o favor P6. Se a oferta for da MESMA loja de P1, P1 volta a poder; o favor nunca.
-- Tudo em ROLLBACK. (RESET ROLE fora da transação: o ROLLBACK do T5 desfez o RESET de lá.)
RESET ROLE;
BEGIN;
INSERT INTO public.orders (id, status, service_type, vendor_name, pickup_lat, pickup_lng, driver_earnings,
                           distance_km, dispatch_calling_since, current_driver_offer_id, driver_offer_expires_at, restaurant_id)
VALUES ('Q-oferta-A', 'callingDriver', 'restaurant', 'Oferta de A', 40.6360, -7.3930, 4.00, 1.0, now(),
        'aaaaaaaa-0000-0000-0000-00000000000a', now() + interval '30 seconds', 'loja-z');
UPDATE public.orders SET dropoff_city = NULL, dropoff_street = 'Rua do Cliente 12' WHERE id = 'P1-perto';
SET LOCAL ROLE authenticated;
DO $$
DECLARE r jsonb; p1 jsonb; p6 jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', 'aaaaaaaa-0000-0000-0000-00000000000a', true);
  r := public.estafeta_pedidos_a_espera();
  SELECT e INTO p1 FROM jsonb_array_elements(r->'pedidos') e WHERE e->>'order_id' = 'P1-perto';
  SELECT e INTO p6 FROM jsonb_array_elements(r->'pedidos') e WHERE e->>'order_id' = 'P6-favor';
  IF (p1->>'pode_ficar')::boolean OR (p6->>'pode_ficar')::boolean THEN RAISE EXCEPTION 'T8 A com oferta viva pode ficar: % %', p1, p6; END IF;
  IF p1->>'entrega_zona' IS NOT NULL THEN RAISE EXCEPTION 'T8 mostrou a rua do cliente: %', p1; END IF;
  IF public.estafeta_fico_com_este('P1-perto')->>'error' IS DISTINCT FROM 'estafeta_ocupado' THEN RAISE EXCEPTION 'T8 fico P1 com oferta viva'; END IF;
  IF public.estafeta_fico_com_este('P6-favor')->>'error' IS DISTINCT FROM 'estafeta_ocupado' THEN RAISE EXCEPTION 'T8 fico favor com oferta viva'; END IF;
  -- B não tem oferta: pode ficar com P1. E B não consegue perguntar pela oferta de A.
  PERFORM set_config('request.jwt.claim.sub', 'bbbbbbbb-0000-0000-0000-00000000000b', true);
  SELECT e INTO p1 FROM jsonb_array_elements(public.estafeta_pedidos_a_espera()->'pedidos') e WHERE e->>'order_id' = 'P1-perto';
  IF NOT (p1->>'pode_ficar')::boolean THEN RAISE EXCEPTION 'T8 B devia poder ficar: %', p1; END IF;
  IF public._pedidos_a_espera_oferta_ocupada('aaaaaaaa-0000-0000-0000-00000000000a', 'P1-perto') THEN RAISE EXCEPTION 'T8 B leu a oferta de A'; END IF;
  IF (SELECT assigned_driver_id FROM public.orders WHERE id = 'P1-perto') IS NOT NULL THEN RAISE EXCEPTION 'T8 recusa mexeu no pedido'; END IF;
  RAISE NOTICE 'OK T8a oferta viva noutra loja: P1 e favor pode_ficar=false e fico = estafeta_ocupado; B livre; entrega sem rua';
END $$;
RESET ROLE;
UPDATE public.orders SET restaurant_id = 'loja-a' WHERE id = 'Q-oferta-A';
SET LOCAL ROLE authenticated;
DO $$
DECLARE r jsonb; p1 jsonb; p6 jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', 'aaaaaaaa-0000-0000-0000-00000000000a', true);
  r := public.estafeta_pedidos_a_espera();
  SELECT e INTO p1 FROM jsonb_array_elements(r->'pedidos') e WHERE e->>'order_id' = 'P1-perto';
  SELECT e INTO p6 FROM jsonb_array_elements(r->'pedidos') e WHERE e->>'order_id' = 'P6-favor';
  IF NOT (p1->>'pode_ficar')::boolean THEN RAISE EXCEPTION 'T8 mesma loja devia poder: %', p1; END IF;
  IF (p6->>'pode_ficar')::boolean THEN RAISE EXCEPTION 'T8 favor com oferta viva: %', p6; END IF;
  r := public.estafeta_fico_com_este('P1-perto');
  IF NOT (r->>'ok')::boolean THEN RAISE EXCEPTION 'T8 mesma loja fico: %', r; END IF;
  RAISE NOTICE 'OK T8b oferta viva da MESMA loja: P1 pode ficar (como no despacho); o favor continua barrado';
END $$;
RESET ROLE;
ROLLBACK;

-- B23 · afirmações da prova local. Cada bloco ou passa (NOTICE "OK ...") ou rebenta (ON_ERROR_STOP).
\set ON_ERROR_STOP 1
\pset tuples_only on
\pset format unaligned

CREATE OR REPLACE FUNCTION pg_temp.afirma(p_ok boolean, p_nome text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'FALHOU: %', p_nome; END IF;
  RAISE NOTICE 'OK %', p_nome;
END $$;

-- ── As 5 perguntas de teste: o contexto que vai ao modelo tem os números certos ──
DO $$
DECLARE c jsonb := public.partner_assistente_contexto('loja-a'); t text;
BEGIN
  t := c->>'contexto';
  RAISE NOTICE E'--- contexto para o modelo ---\n%\n------------------------------', t;
  PERFORM pg_temp.afirma((c->>'ok')::boolean, 'contexto ok');
  -- P1 "Como correu a semana?"
  PERFORM pg_temp.afirma(position('- Pedidos: 12 (semana antes: 8; variação +50%)' in t) > 0, 'P1 pedidos 12, +50%');
  PERFORM pg_temp.afirma(position('- Vendas: 340,50 €' in t) > 0, 'P1 vendas 340,50 €');
  PERFORM pg_temp.afirma((c#>>'{factos,semana_passada,variacao_pct}')::int = 50, 'P1 variacao_pct = 50');
  -- P2 "Que prato devo pôr em promoção?" (Ramen tem mais vistas mas já está em destaque; Mochi tem 3 vistas)
  PERFORM pg_temp.afirma(position('- Prato para promoção: Temaki salmão (40 vistas, 2 pedidos, conversão 5%)' in t) > 0, 'P2 promoção Temaki salmão 40/2/5%');
  PERFORM pg_temp.afirma(c#>>'{factos,promocao,nome}' = 'Temaki salmão', 'P2 factos.promocao');
  PERFORM pg_temp.afirma(position('[escolhido entre os 15 pratos com mais pedidos]' in t) > 0, 'P2 avisa o limite dos 15 pratos');
  -- P3 "Qual foi o prato mais vendido?"
  PERFORM pg_temp.afirma(position('- Prato mais vendido: Gyoza (9 pedidos)' in t) > 0, 'P3 Gyoza 9');
  -- P4 "A que horas vendo mais?"
  PERFORM pg_temp.afirma(position('- Hora com mais pedidos: 20h (5 pedidos)' in t) > 0, 'P4 20h 5 pedidos');
  -- P5 "Quanto vou receber?" + semana em curso
  PERFORM pg_temp.afirma(position('- Acerto da semana: 120,25 € (o Bora paga à loja)' in t) > 0, 'P5 acerto 120,25 €');
  PERFORM pg_temp.afirma(position(E'SEMANA EM CURSO (01/12 até hoje):\n- Pedidos: 4\n- Vendas: 98,00 €' in t) > 0, 'P5 semana em curso 4 / 98,00 €');
END $$;

-- Admin com sessão também lê o contexto (passa a guarda do duplo, igual à real).
SELECT set_config('request.jwt.claim.sub', '99999999-9999-9999-9999-999999999999', false);
SELECT set_config('prova.admin', '1', false);
SELECT pg_temp.afirma((public.partner_assistente_contexto('loja-a')->>'ok')::boolean, 'admin com sessão lê o contexto');
SELECT set_config('prova.admin', '', false);
SELECT set_config('request.jwt.claim.sub', '', false);

-- Loja que não existe: ok=false, sem rebentar.
SELECT pg_temp.afirma((public.partner_assistente_contexto('nao-existe')->>'ok')::boolean = false, 'loja inexistente -> ok=false');

-- ── Permissões ──
SELECT pg_temp.afirma(NOT has_function_privilege('anon', 'public.partner_assistente_contexto(text,timestamptz)', 'EXECUTE'), 'anon não executa contexto');
SELECT pg_temp.afirma(NOT has_function_privilege('anon', 'public.partner_assistente_pode(text,uuid)', 'EXECUTE'), 'anon não executa pode');
SELECT pg_temp.afirma(NOT has_function_privilege('anon', 'public.partner_assistente_reservar(text,uuid,text,boolean)', 'EXECUTE'), 'anon não executa reservar');
SELECT pg_temp.afirma(NOT has_function_privilege('anon', 'public.admin_assistente_parceiro_resumo(int)', 'EXECUTE'), 'anon não executa resumo admin');
SELECT pg_temp.afirma(NOT has_function_privilege('anon', 'public.admin_assistente_parceiro_configurar(boolean,int)', 'EXECUTE'), 'anon não executa configurar');
SELECT pg_temp.afirma(NOT has_table_privilege('anon', 'public.partner_assistente_perguntas', 'SELECT'), 'anon não lê a tabela');
SELECT pg_temp.afirma((SELECT relrowsecurity FROM pg_class WHERE oid = 'public.partner_assistente_perguntas'::regclass), 'RLS ligada');

-- Parceiro com sessão não chama o contexto direto (só pela Edge Function).
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '11111111-1111-1111-1111-111111111111', false);
DO $$ BEGIN
  PERFORM public.partner_assistente_contexto('loja-a');
  RAISE EXCEPTION 'FALHOU: dono chamou o contexto direto';
EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE 'OK dono não chama o contexto direto (42501)';
END $$;
DO $$ BEGIN
  PERFORM public.admin_assistente_parceiro_resumo(7);
  RAISE EXCEPTION 'FALHOU: não-admin leu o resumo';
EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE 'OK não-admin não lê o resumo admin (42501)';
END $$;
DO $$ BEGIN
  PERFORM public.partner_assistente_reservar('loja-a', '11111111-1111-1111-1111-111111111111', 'x');
  RAISE EXCEPTION 'FALHOU: dono reservou direto';
EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE 'OK dono não reserva direto (42501)';
END $$;
RESET ROLE;
SELECT set_config('request.jwt.claim.sub', '', false);

-- ── Interruptor, dono e ração ──
SELECT pg_temp.afirma((SELECT value FROM public.platform_settings WHERE key = 'feature_assistente_parceiro_ia') = 'false'::jsonb, 'interruptor nasce DESLIGADO');
SELECT pg_temp.afirma(public.partner_assistente_pode('loja-a', '11111111-1111-1111-1111-111111111111')->>'motivo' = 'desligado', 'desligado -> não pode');

UPDATE public.platform_settings SET value = 'true'::jsonb WHERE key = 'feature_assistente_parceiro_ia';
UPDATE public.platform_settings SET value = '2'::jsonb WHERE key = 'assistente_parceiro_racao_diaria';
SELECT pg_temp.afirma((public.partner_assistente_pode('loja-a', '11111111-1111-1111-1111-111111111111')->>'pode')::boolean, 'dono pode com interruptor ligado');
SELECT pg_temp.afirma(public.partner_assistente_pode('loja-a', '22222222-2222-2222-2222-222222222222')->>'motivo' = 'nao_e_a_tua_loja', 'outra pessoa não pode');
SELECT pg_temp.afirma((public.partner_assistente_pode('loja-c', '33333333-3333-3333-3333-333333333333')->>'pode')::boolean, 'dono só por user_id pode');

INSERT INTO public.partner_assistente_perguntas (partner_id, user_id, pergunta, resposta, modelo, custo_usd)
VALUES ('loja-a', '11111111-1111-1111-1111-111111111111', 'Como correu a semana?', '12 pedidos', 'claude-haiku-5-5', 0.0004),
       ('loja-a', '11111111-1111-1111-1111-111111111111', 'Que prato devo pôr em promoção?', 'Temaki salmão', 'claude-haiku-5-5', 0.0005),
       ('loja-b', '22222222-2222-2222-2222-222222222222', 'Como correu?', 'x', 'claude-haiku-5-5', 0.0003);
SELECT pg_temp.afirma(public.partner_assistente_pode('loja-a', '11111111-1111-1111-1111-111111111111')->>'motivo' = 'racao_esgotada', 'ração de 2 esgotada');
SELECT pg_temp.afirma((public.partner_assistente_pode('loja-b', '22222222-2222-2222-2222-222222222222')->>'usadas')::int = 1, 'ração conta por loja');

-- ── Reserva: verificação + registo na mesma transação ──
SELECT pg_temp.afirma(public.partner_assistente_reservar('loja-a', '11111111-1111-1111-1111-111111111111', 'mais uma?')->>'pergunta_id' IS NULL, 'reserva recusada com ração esgotada');
SELECT pg_temp.afirma(public.partner_assistente_reservar('loja-b', '11111111-1111-1111-1111-111111111111', 'da outra?')->>'pergunta_id' IS NULL, 'reserva recusada a quem não é dono');
SELECT pg_temp.afirma((SELECT count(*) FROM public.partner_assistente_perguntas) = 3, 'reservas recusadas não gravam');
SELECT pg_temp.afirma(public.partner_assistente_reservar('loja-c', '33333333-3333-3333-3333-333333333333', 'Como correu?')->>'pergunta_id' IS NOT NULL, 'reserva 1 de 2 (loja-c)');
SELECT pg_temp.afirma((SELECT ok = false AND motivo = 'em_curso' AND pergunta = 'Como correu?' FROM public.partner_assistente_perguntas WHERE partner_id = 'loja-c'), 'reserva nasce em_curso');
SELECT pg_temp.afirma(public.partner_assistente_reservar('loja-c', '33333333-3333-3333-3333-333333333333', 'E agora?')->>'pergunta_id' IS NOT NULL, 'reserva 2 de 2 (loja-c)');
SELECT pg_temp.afirma(public.partner_assistente_reservar('loja-c', '33333333-3333-3333-3333-333333333333', 'E a 3.a?')->>'motivo' = 'racao_esgotada', 'reserva 3 recusada: a reserva conta logo para a ração');
SELECT pg_temp.afirma(public.partner_assistente_reservar('loja-c', '99999999-9999-9999-9999-999999999999', 'teste admin', true)->>'pergunta_id' IS NOT NULL, 'admin passa a ração e o dono, e conta');
DELETE FROM public.partner_assistente_perguntas WHERE partner_id = 'loja-c';

-- ── RLS: cada dono lê só as suas perguntas ──
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '11111111-1111-1111-1111-111111111111', false);
SELECT pg_temp.afirma((SELECT count(*) FROM public.partner_assistente_perguntas) = 2, 'dono A vê só as 2 dele');
SELECT set_config('request.jwt.claim.sub', '22222222-2222-2222-2222-222222222222', false);
SELECT pg_temp.afirma((SELECT count(*) FROM public.partner_assistente_perguntas) = 1, 'dono B vê só a 1 dele');
RESET ROLE;
INSERT INTO public.partner_assistente_perguntas (partner_id, user_id, pergunta)
VALUES ('loja-c', '33333333-3333-3333-3333-333333333333', 'Pergunta loja C');
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '33333333-3333-3333-3333-333333333333', false);
SELECT pg_temp.afirma((SELECT count(*) FROM public.partner_assistente_perguntas) = 1, 'dono só por user_id vê a 1 dele (RLS)');
RESET ROLE;
DELETE FROM public.partner_assistente_perguntas WHERE partner_id = 'loja-c';
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '22222222-2222-2222-2222-222222222222', false);
DO $$ BEGIN
  INSERT INTO public.partner_assistente_perguntas (partner_id, pergunta) VALUES ('loja-b', 'escrever?');
  RAISE EXCEPTION 'FALHOU: dono escreveu direto';
EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE 'OK dono não escreve direto na tabela';
END $$;

-- ── Painel admin ──
SELECT set_config('request.jwt.claim.sub', '99999999-9999-9999-9999-999999999999', false);
SELECT set_config('prova.admin', '1', false);
SELECT pg_temp.afirma((SELECT count(*) FROM public.partner_assistente_perguntas) = 3, 'admin vê as 3');
DO $$
DECLARE r jsonb := public.admin_assistente_parceiro_resumo(7);
BEGIN
  PERFORM pg_temp.afirma((r->>'total')::int = 3, 'resumo admin: 3 perguntas');
  PERFORM pg_temp.afirma((r->>'custo_usd')::numeric = 0.0012, 'resumo admin: custo 0,0012 USD');
  PERFORM pg_temp.afirma(r#>>'{lojas,0,nome}' = 'Sushi Teste' AND (r#>>'{lojas,0,perguntas}')::int = 2, 'resumo admin: loja A no topo com 2');
  PERFORM pg_temp.afirma(jsonb_array_length(r->'ultimas') = 3, 'resumo admin: 3 últimas');
END $$;
RESET ROLE;
SELECT set_config('request.jwt.claim.sub', '99999999-9999-9999-9999-999999999999', false);
SELECT public.admin_assistente_parceiro_configurar(false, 30);
SELECT pg_temp.afirma((SELECT value FROM public.platform_settings WHERE key = 'feature_assistente_parceiro_ia') = 'false'::jsonb, 'admin desliga');
SELECT pg_temp.afirma((SELECT value FROM public.platform_settings WHERE key = 'assistente_parceiro_racao_diaria') = '30'::jsonb, 'admin muda a ração para 30');
SELECT pg_temp.afirma((SELECT count(*) FROM public.admin_audit_log WHERE action = 'assistente_parceiro_configurar') = 1, 'configuração auditada');
DO $$ BEGIN
  PERFORM public.admin_assistente_parceiro_configurar(NULL, 9999);
  RAISE EXCEPTION 'FALHOU: ração absurda aceite';
EXCEPTION WHEN invalid_parameter_value THEN RAISE NOTICE 'OK ração fora de 0..500 recusada';
END $$;

SELECT 'B23: TODAS AS AFIRMACOES PASSARAM' AS resultado;

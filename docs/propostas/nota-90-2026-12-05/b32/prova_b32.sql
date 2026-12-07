-- B32 · prova em ROLLBACK (base local; nunca produção). Contas feitas à mão em DINHEIRO.md.
-- Pessoas: Ana (assina o Bora+), Bruno (não assina), Admin.
-- Lojas:  r-parceiro (restaurante parceiro), r-promo (parceiro com entrega grátis a partir
--         de 10 €), m-mercado (mercado NÃO parceiro, storeShopping).
\set ON_ERROR_STOP on
\pset tuples_only on
\o /dev/null
BEGIN;

CREATE TEMP TABLE prova_falhas (n int);
CREATE OR REPLACE FUNCTION pg_temp.confere(p_nome text, p_obtido anyelement, p_esperado anyelement)
RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_obtido IS NOT DISTINCT FROM p_esperado THEN
    RAISE NOTICE 'OK      %: %', p_nome, p_obtido;
  ELSE
    RAISE NOTICE 'FALHOU  %: obtido % / esperado %', p_nome, p_obtido, p_esperado;
    INSERT INTO prova_falhas VALUES (1);
  END IF;
END $$;
CREATE OR REPLACE FUNCTION pg_temp.como(p_uid text) RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claim.sub', p_uid, true), set_config('prova.admin', '0', true);
$$;

GRANT ALL ON prova_falhas TO PUBLIC;

\echo '--- 0. Interruptor nasce DESLIGADO e ninguém tem desconto'
SELECT pg_temp.confere('feature_bora_mais', (SELECT value::text FROM platform_settings WHERE key = 'feature_bora_mais'), 'false');
SELECT pg_temp.confere('config mensal 4,99 €', (public.bora_mais_config()->>'preco_mensal_cents')::int, 499);
SELECT pg_temp.confere('config anual 49,99 €', (public.bora_mais_config()->>'preco_anual_cents')::int, 4999);
SELECT pg_temp.confere('config mínimo 15 €', (public.bora_mais_config()->>'pedido_minimo_cents')::int, 1500);
SELECT pg_temp.confere('primeiro mês grátis desligado', (public.bora_mais_config()->>'primeiro_mes_gratis')::boolean, false);
SELECT pg_temp.confere('iniciar com interruptor desligado', public.bora_mais_iniciar('a0000000-0000-0000-0000-00000000000a', 'mensal')->>'erro', 'desligado');

\echo '--- 1. Admin liga o Bora+ pelo painel (auditado)'
SELECT pg_temp.como('d0000000-0000-0000-0000-00000000000d');
SELECT set_config('prova.admin', '1', true);
SELECT pg_temp.confere('admin liga', (public.admin_bora_mais_configurar(true, NULL)->>'ligado')::boolean, true);
SELECT pg_temp.confere('linha de auditoria', (SELECT count(*) FROM admin_audit_log WHERE action = 'bora_mais_configurar')::int, 1);
SELECT pg_temp.como('b0000000-0000-0000-0000-00000000000b');
DO $$ BEGIN
  PERFORM public.admin_bora_mais_configurar(false, NULL);
  RAISE NOTICE 'FALHOU  não-admin conseguiu configurar'; INSERT INTO prova_falhas VALUES (1);
EXCEPTION WHEN OTHERS THEN RAISE NOTICE 'OK      não-admin recusado: %', SQLERRM; END $$;

\echo '--- 2. Subscrição de teste da Ana (mensal 4,99 €) — o que a Edge Function faz'
SELECT pg_temp.confere('iniciar plano inválido', public.bora_mais_iniciar('a0000000-0000-0000-0000-00000000000a', 'semanal')->>'erro', 'plano_invalido');
CREATE TEMP TABLE prova_ass AS
  SELECT (public.bora_mais_iniciar('a0000000-0000-0000-0000-00000000000a', 'mensal')->>'id')::uuid AS id;
SELECT pg_temp.confere('nasce por pagar', (SELECT estado FROM bora_mais_assinaturas WHERE id = (SELECT id FROM prova_ass)), 'por_pagar');
SELECT pg_temp.confere('preço gravado', (SELECT preco_cents FROM bora_mais_assinaturas WHERE id = (SELECT id FROM prova_ass)), 499);
-- Por pagar não dá direito a nada.
SELECT pg_temp.confere('por pagar = sem desconto',
  public.bora_mais_desconto_entrega('a0000000-0000-0000-0000-00000000000a', 2.50, 16.00, 3, 'restaurant', false), 0::numeric);
-- A Stripe diz: ativa, período 06/12/2026 → 06/01/2027, fatura paga 4,99 €.
SELECT pg_temp.confere('sincronizar ativa', public.bora_mais_sincronizar((SELECT id FROM prova_ass), jsonb_build_object(
  'stripe_account', 'empresa', 'stripe_customer_id', 'cus_prova', 'stripe_subscription_id', 'sub_prova',
  'stripe_checkout_session_id', 'cs_prova', 'status', 'active',
  'current_period_start', extract(epoch FROM now())::bigint,
  'current_period_end', extract(epoch FROM now() + interval '1 month')::bigint,
  'cancel_at_period_end', false,
  'faturas', jsonb_build_array(jsonb_build_object('id', 'in_prova_1', 'valor_cents', 499,
     'periodo_inicio', extract(epoch FROM now())::bigint, 'periodo_fim', extract(epoch FROM now() + interval '1 month')::bigint))
))->>'estado', 'ativa');
SELECT pg_temp.confere('fatura 4,99 € gravada', (SELECT valor_cents FROM bora_mais_pagamentos WHERE stripe_invoice_id = 'in_prova_1'), 499);
SELECT pg_temp.confere('IVA incluído 23 % = 0,93 €', (SELECT iva_cents FROM bora_mais_pagamentos WHERE stripe_invoice_id = 'in_prova_1'), 93);
-- A mesma fatura outra vez (Stripe repete, app chama 2x): não conta outra vez.
SELECT pg_temp.confere('mesma fatura 2.ª vez = 0 novas', (public.bora_mais_sincronizar((SELECT id FROM prova_ass), jsonb_build_object(
  'status', 'active', 'faturas', jsonb_build_array(jsonb_build_object('id', 'in_prova_1', 'valor_cents', 499))))->>'faturas_novas')::int, 0);
SELECT pg_temp.confere('pagamentos da Ana', (SELECT count(*) FROM bora_mais_pagamentos)::int, 1);
SELECT pg_temp.confere('segunda assinatura recusada', public.bora_mais_iniciar('a0000000-0000-0000-0000-00000000000a', 'anual')->>'erro', 'ja_assinante');

\echo '--- 3. Pedido de 16 € (parceiro, 3 km) da Ana: SEM taxa de entrega; estafeta igual'
SELECT pg_temp.como('a0000000-0000-0000-0000-00000000000a');
CREATE TEMP TABLE prova_q AS SELECT public.quote_order_pricing(
  '{"service_type":"restaurant","restaurant_id":"r-parceiro","subtotal":16.00,"distance_km":3}'::jsonb) AS q;
SELECT pg_temp.confere('quote: entrega', ((SELECT q FROM prova_q)->>'delivery_fee')::numeric, 0.00);
SELECT pg_temp.confere('quote: total', ((SELECT q FROM prova_q)->>'customer_total')::numeric, 17.10);
SELECT pg_temp.confere('quote: estafeta', ((SELECT q FROM prova_q)->>'driver_earnings')::numeric, 4.40);
SELECT pg_temp.confere('quote não deixa marca', COALESCE(NULLIF(current_setting('bora.mais_desconto', true), ''), '(vazia)'), '(vazia)');
CREATE TEMP TABLE prova_o1 AS SELECT public._create_order_core(
  '{"service_type":"restaurant","restaurant_id":"r-parceiro","subtotal":16.00,"distance_km":3}'::jsonb) AS o;
SELECT pg_temp.confere('pedido: entrega', (SELECT delivery_fee FROM orders WHERE id = (SELECT o->>'order_id' FROM prova_o1)), 0.00);
SELECT pg_temp.confere('pedido: total', (SELECT customer_total FROM orders WHERE id = (SELECT o->>'order_id' FROM prova_o1)), 17.10);
SELECT pg_temp.confere('pedido: estafeta 4,40 € (igual)', (SELECT driver_earnings FROM orders WHERE id = (SELECT o->>'order_id' FROM prova_o1)), 4.40);
SELECT pg_temp.confere('pedido: comissão Bora 1,60 − 2,50', (SELECT platform_commission FROM orders WHERE id = (SELECT o->>'order_id' FROM prova_o1)), -0.90);
SELECT pg_temp.confere('benefício registado 2,50 €', (SELECT desconto FROM bora_mais_beneficios WHERE order_id = (SELECT o->>'order_id' FROM prova_o1)), 2.50::numeric(10,2));
SELECT pg_temp.confere('marca gasta depois do pedido', COALESCE(NULLIF(current_setting('bora.mais_desconto', true), ''), '(vazia)'), '(vazia)');

\echo '--- 4. Bruno (sem Bora+), o mesmo pedido: paga a entrega como hoje'
SELECT pg_temp.como('b0000000-0000-0000-0000-00000000000b');
CREATE TEMP TABLE prova_o2 AS SELECT public._create_order_core(
  '{"service_type":"restaurant","restaurant_id":"r-parceiro","subtotal":16.00,"distance_km":3}'::jsonb) AS o;
SELECT pg_temp.confere('Bruno: entrega 2,50', (SELECT delivery_fee FROM orders WHERE id = (SELECT o->>'order_id' FROM prova_o2)), 2.50);
SELECT pg_temp.confere('Bruno: total 19,60', (SELECT customer_total FROM orders WHERE id = (SELECT o->>'order_id' FROM prova_o2)), 19.60);
SELECT pg_temp.confere('Bruno: estafeta 4,40', (SELECT driver_earnings FROM orders WHERE id = (SELECT o->>'order_id' FROM prova_o2)), 4.40);
SELECT pg_temp.confere('Bruno: sem linha de benefício', (SELECT count(*) FROM bora_mais_beneficios WHERE user_id = 'b0000000-0000-0000-0000-00000000000b')::int, 0);

\echo '--- 5. Os casos de fronteira (Ana com Bora+)'
SELECT pg_temp.como('a0000000-0000-0000-0000-00000000000a');
-- 14,99 €: abaixo do mínimo, paga a entrega.
SELECT pg_temp.confere('14,99 €: entrega 2,50', (public.quote_order_pricing(
  '{"service_type":"restaurant","restaurant_id":"r-parceiro","subtotal":14.99,"distance_km":3}'::jsonb)->>'delivery_fee')::numeric, 2.50);
-- 15,00 € certinhos: já tem.
SELECT pg_temp.confere('15,00 €: entrega 0', (public.quote_order_pricing(
  '{"service_type":"restaurant","restaurant_id":"r-parceiro","subtotal":15.00,"distance_km":3}'::jsonb)->>'delivery_fee')::numeric, 0.00);
-- 6,3 km com apartamento: 2,50 + 1,15 (2,3 km) + 1,50 = 5,15; sai só a base → 2,65.
CREATE TEMP TABLE prova_q6 AS SELECT public.quote_order_pricing(
  '{"service_type":"restaurant","restaurant_id":"r-parceiro","subtotal":16.00,"distance_km":6.3,"apartment_delivery":true}'::jsonb) AS q;
SELECT pg_temp.confere('6,3 km + apto: entrega 2,65', ((SELECT q FROM prova_q6)->>'delivery_fee')::numeric, 2.65);
SELECT pg_temp.confere('6,3 km + apto: total 19,75', ((SELECT q FROM prova_q6)->>'customer_total')::numeric, 19.75);
SELECT pg_temp.confere('6,3 km + apto: estafeta 6,06 (igual)', ((SELECT q FROM prova_q6)->>'driver_earnings')::numeric, 6.06);
-- Mercado não parceiro, 20 €, 2 km: o estafeta continua com 5,45 € (a promo da loja baixava-o; o Bora+ não).
CREATE TEMP TABLE prova_qm AS SELECT public.quote_order_pricing(
  '{"service_type":"storeShopping","restaurant_id":"m-mercado","subtotal":20.00,"distance_km":2}'::jsonb) AS q;
SELECT pg_temp.confere('mercado: entrega 0', ((SELECT q FROM prova_qm)->>'delivery_fee')::numeric, 0.00);
SELECT pg_temp.confere('mercado: total 21,09', ((SELECT q FROM prova_qm)->>'customer_total')::numeric, 21.09);
SELECT pg_temp.confere('mercado: estafeta 5,45 (igual)', ((SELECT q FROM prova_qm)->>'driver_earnings')::numeric, 5.45);
SELECT pg_temp.confere('mercado: comissão 0,99 − 2,50', ((SELECT q FROM prova_qm)->>'platform_commission')::numeric, -1.51);
-- Loja com entrega grátis própria (base já saiu): o Bora+ não tira outra vez. 5 km: 3,00 − 2,50 = 0,50.
SELECT pg_temp.confere('promo da loja: entrega 0,50 (sem dupla)', (public.quote_order_pricing(
  '{"service_type":"restaurant","restaurant_id":"r-promo","subtotal":16.00,"distance_km":5}'::jsonb)->>'delivery_fee')::numeric, 0.50);
-- Tipos fora do Bora+ (estafeta de encomendas): nada.
SELECT pg_temp.confere('sendPackage: sem desconto',
  public.bora_mais_desconto_entrega('a0000000-0000-0000-0000-00000000000a', 6.00, 20.00, 3, 'sendPackage', false), 0::numeric);
SELECT pg_temp.confere('takeaway: sem desconto',
  public.bora_mais_desconto_entrega('a0000000-0000-0000-0000-00000000000a', 2.50, 20.00, 3, 'takeaway', false), 0::numeric);

\echo '--- 6. Ana no Perfil (bora_mais_estado)'
SELECT pg_temp.confere('estado: ativa', public.bora_mais_estado()->'assinatura'->>'estado', 'ativa');
SELECT pg_temp.confere('estado: poupado 2,50', (public.bora_mais_estado()->>'poupado')::numeric, 2.50);
SELECT pg_temp.confere('estado: 1 entrega grátis', (public.bora_mais_estado()->>'entregas_gratis')::int, 1);

\echo '--- 7. RLS e permissões (role authenticated)'
SET LOCAL ROLE authenticated;
SELECT pg_temp.confere('Ana vê só a sua assinatura', (SELECT count(*) FROM bora_mais_assinaturas)::int, 1);
SELECT pg_temp.como('b0000000-0000-0000-0000-00000000000b');
SELECT pg_temp.confere('Bruno não vê a da Ana', (SELECT count(*) FROM bora_mais_assinaturas)::int, 0);
SELECT pg_temp.confere('Bruno não vê benefícios da Ana', (SELECT count(*) FROM bora_mais_beneficios)::int, 0);
DO $$ BEGIN
  PERFORM public.bora_mais_iniciar(auth.uid(), 'mensal');
  RAISE NOTICE 'FALHOU  authenticated chamou bora_mais_iniciar'; INSERT INTO prova_falhas VALUES (1);
EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE 'OK      bora_mais_iniciar fechado à app: %', SQLERRM; END $$;
DO $$ BEGIN
  PERFORM public.bora_mais_desconto_entrega(auth.uid(), 2.5, 20, 3, 'restaurant', false, false);
  RAISE NOTICE 'FALHOU  authenticated chamou bora_mais_desconto_entrega'; INSERT INTO prova_falhas VALUES (1);
EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE 'OK      bora_mais_desconto_entrega fechado à app'; END $$;
DO $$ BEGIN
  INSERT INTO bora_mais_assinaturas (user_id, plano, preco_cents, estado, fim_periodo)
  VALUES (auth.uid(), 'mensal', 1, 'ativa', now() + interval '1 year');
  RAISE NOTICE 'FALHOU  app escreveu uma assinatura'; INSERT INTO prova_falhas VALUES (1);
EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE 'OK      app não escreve assinaturas'; END $$;
RESET ROLE;

\echo '--- 8. Cancelamento num toque: fica até ao fim do período e depois paga a entrega'
-- A Stripe diz cancel_at_period_end = true (o que a Edge Function faz ao tocar "Cancelar").
SELECT pg_temp.confere('cancelar → a terminar', public.bora_mais_sincronizar((SELECT id FROM prova_ass), jsonb_build_object(
  'status', 'active', 'cancel_at_period_end', true,
  'current_period_end', extract(epoch FROM now() + interval '1 month')::bigint))->>'estado', 'a_terminar');
SELECT pg_temp.confere('cancelada_em preenchida', (SELECT cancelada_em IS NOT NULL FROM bora_mais_assinaturas WHERE id = (SELECT id FROM prova_ass)), true);
SELECT pg_temp.como('a0000000-0000-0000-0000-00000000000a');
CREATE TEMP TABLE prova_o3 AS SELECT public._create_order_core(
  '{"service_type":"restaurant","restaurant_id":"r-parceiro","subtotal":16.00,"distance_km":3}'::jsonb) AS o;
SELECT pg_temp.confere('a terminar, ainda no período: entrega 0', (SELECT delivery_fee FROM orders WHERE id = (SELECT o->>'order_id' FROM prova_o3)), 0.00);
-- O período pago acaba (simulado: fim_periodo passa para trás).
UPDATE bora_mais_assinaturas SET fim_periodo = now() - interval '1 second' WHERE id = (SELECT id FROM prova_ass);
CREATE TEMP TABLE prova_o4 AS SELECT public._create_order_core(
  '{"service_type":"restaurant","restaurant_id":"r-parceiro","subtotal":16.00,"distance_km":3}'::jsonb) AS o;
SELECT pg_temp.confere('depois do fim: entrega 2,50', (SELECT delivery_fee FROM orders WHERE id = (SELECT o->>'order_id' FROM prova_o4)), 2.50);
SELECT pg_temp.confere('depois do fim: sem benefício', (SELECT count(*) FROM bora_mais_beneficios WHERE order_id = (SELECT o->>'order_id' FROM prova_o4))::int, 0);
SELECT pg_temp.confere('Stripe diz canceled → terminada', public.bora_mais_sincronizar((SELECT id FROM prova_ass),
  '{"status":"canceled","cancel_at_period_end":true}'::jsonb)->>'estado', 'terminada');
SELECT pg_temp.confere('estado no Perfil: sem assinatura', public.bora_mais_estado()->'assinatura', 'null'::jsonb);
SELECT pg_temp.confere('pode voltar a assinar', (public.bora_mais_iniciar('a0000000-0000-0000-0000-00000000000a', 'anual')->>'preco_cents')::int, 4999);

\echo '--- 9. Painel admin: contas do mês'
SELECT pg_temp.como('d0000000-0000-0000-0000-00000000000d');
SELECT set_config('prova.admin', '1', true);
CREATE TEMP TABLE prova_r AS SELECT public.admin_bora_mais_resumo() AS r;
SELECT pg_temp.confere('receita do mês 4,99', ((SELECT r FROM prova_r)->>'receita_mes_cents')::int, 499);
SELECT pg_temp.confere('IVA do mês 0,93', ((SELECT r FROM prova_r)->>'iva_mes_cents')::int, 93);
SELECT pg_temp.confere('custo entregas do mês 5,00 (2 × 2,50)', ((SELECT r FROM prova_r)->>'custo_entregas_mes_cents')::int, 500);
SELECT pg_temp.confere('entregas grátis do mês', ((SELECT r FROM prova_r)->>'entregas_gratis_mes')::int, 2);
SELECT pg_temp.confere('saldo do mês 4,99 − 0,93 − 5,00', ((SELECT r FROM prova_r)->>'saldo_mes_cents')::int, -94);
SELECT pg_temp.confere('lista para exportar (anulada fora)', jsonb_array_length(public.admin_bora_mais_lista()), 2);
DO $$ BEGIN
  PERFORM public.admin_bora_mais_configurar(NULL, '{"preco_mensal_cents": 0}'::jsonb);
  RAISE NOTICE 'FALHOU  preço 0 aceite'; INSERT INTO prova_falhas VALUES (1);
EXCEPTION WHEN OTHERS THEN RAISE NOTICE 'OK      preço 0 recusado: %', SQLERRM; END $$;
SELECT pg_temp.confere('primeiro mês grátis ligado pelo admin', (public.admin_bora_mais_configurar(NULL, '{"primeiro_mes_gratis": true}'::jsonb)->'config'->>'primeiro_mes_gratis')::boolean, true);
SELECT pg_temp.confere('Bruno (nunca teve) ganha 30 dias', (public.bora_mais_iniciar('b0000000-0000-0000-0000-00000000000b', 'mensal')->>'dias_gratis')::int, 30);
SELECT pg_temp.confere('Ana (já teve) não ganha', (public.bora_mais_iniciar('a0000000-0000-0000-0000-00000000000a', 'mensal')->>'dias_gratis')::int, 0);

\echo '--- 9b. Revisão 07/12: pagamento feito no navegador e a app perdeu o regresso (assinatura órfã)'
-- Carla abre o pagamento (a Edge Function grava a sessão da Stripe na linha) e paga no site;
-- a app morre. Ao voltar ao Perfil toca outra vez em "Assinar".
CREATE TEMP TABLE prova_carla AS
  SELECT (public.bora_mais_iniciar('c0000000-0000-0000-0000-00000000000c', 'mensal')->>'id')::uuid AS id;
SELECT public.bora_mais_sincronizar((SELECT id FROM prova_carla),
  '{"stripe_account":"empresa","stripe_customer_id":"cus_carla","stripe_checkout_session_id":"cs_carla_1"}'::jsonb) IS NOT NULL AS sessao_gravada;
SELECT pg_temp.confere('sessão gravada não muda o estado', (SELECT estado FROM bora_mais_assinaturas WHERE id = (SELECT id FROM prova_carla)), 'por_pagar');
SELECT pg_temp.como('c0000000-0000-0000-0000-00000000000c');
SELECT pg_temp.confere('Perfil: por confirmar (a app pede confirmar ao abrir)', (public.bora_mais_estado()->>'por_confirmar')::boolean, true);
-- Sem a Edge Function ler a sessão, a base NUNCA anula a linha nem abre outra.
SELECT pg_temp.confere('2.º iniciar com sessão por conferir: recusa', public.bora_mais_iniciar('c0000000-0000-0000-0000-00000000000c', 'mensal')->>'erro', 'por_conferir');
SELECT pg_temp.confere('a linha paga não foi anulada', (SELECT estado FROM bora_mais_assinaturas WHERE id = (SELECT id FROM prova_carla)), 'por_pagar');
SELECT pg_temp.confere('uma só linha da Carla', (SELECT count(*) FROM bora_mais_assinaturas WHERE user_id = 'c0000000-0000-0000-0000-00000000000c')::int, 1);
SELECT pg_temp.confere('a ronda vai conferir a sessão da Carla',
  EXISTS (SELECT 1 FROM public.bora_mais_por_conferir(1000) WHERE id = (SELECT id FROM prova_carla)), true);
-- A Edge Function (ou a ronda) lê a sessão: paga, subscrição sub_carla ativa, fatura 4,99 €.
SELECT pg_temp.confere('sessão paga → ativa', public.bora_mais_sincronizar((SELECT id FROM prova_carla), jsonb_build_object(
  'stripe_subscription_id', 'sub_carla', 'stripe_checkout_session_id', 'cs_carla_1', 'status', 'active',
  'current_period_start', extract(epoch FROM now())::bigint,
  'current_period_end', extract(epoch FROM now() + interval '1 month')::bigint,
  'faturas', jsonb_build_array(jsonb_build_object('id', 'in_carla_1', 'valor_cents', 499))))->>'estado', 'ativa');
SELECT pg_temp.confere('Carla tem a entrega grátis que pagou',
  public.bora_mais_desconto_entrega('c0000000-0000-0000-0000-00000000000c', 2.50, 16.00, 3, 'restaurant', false), 2.50::numeric);
SELECT pg_temp.confere('e não abre 2.ª assinatura', public.bora_mais_iniciar('c0000000-0000-0000-0000-00000000000c', 'mensal')->>'erro', 'ja_assinante');
SELECT pg_temp.confere('Perfil: Bora+ ativo, nada por confirmar',
  (public.bora_mais_estado()->'assinatura'->>'estado') || '/' || (public.bora_mais_estado()->>'por_confirmar'), 'ativa/false');

-- Dora abre o pagamento e desiste: a sessão expira (lida na Stripe, ou expirada pela Edge
-- Function antes de abrir outra) e só então a linha é anulada.
CREATE TEMP TABLE prova_dora AS
  SELECT (public.bora_mais_iniciar('e0000000-0000-0000-0000-00000000000e', 'mensal')->>'id')::uuid AS id;
SELECT public.bora_mais_sincronizar((SELECT id FROM prova_dora), '{"stripe_checkout_session_id":"cs_dora_1"}'::jsonb) IS NOT NULL AS sessao_gravada;
SELECT pg_temp.confere('sessão expirada → anulada', public.bora_mais_sincronizar((SELECT id FROM prova_dora),
  '{"status":"expired","stripe_checkout_session_id":"cs_dora_1"}'::jsonb)->>'estado', 'anulada');
SELECT pg_temp.confere('anulada sai da ronda', EXISTS (SELECT 1 FROM public.bora_mais_por_conferir(1000) WHERE id = (SELECT id FROM prova_dora)), false);
CREATE TEMP TABLE prova_dora2 AS
  SELECT (public.bora_mais_iniciar('e0000000-0000-0000-0000-00000000000e', 'mensal')->>'id')::uuid AS id;
SELECT pg_temp.confere('depois de expirar pode abrir outra', (SELECT estado FROM bora_mais_assinaturas WHERE id = (SELECT id FROM prova_dora2)), 'por_pagar');
-- Uma linha que nunca chegou à Stripe (sem sessão) continua a ser anulada pelo iniciar.
SELECT pg_temp.confere('sem sessão: o iniciar anula e abre outra', (public.bora_mais_iniciar('e0000000-0000-0000-0000-00000000000e', 'anual')->>'preco_cents')::int, 4999);
SELECT pg_temp.confere('linha sem sessão anulada', (SELECT estado FROM bora_mais_assinaturas WHERE id = (SELECT id FROM prova_dora2)), 'anulada');

-- Pagamento em falta (past_due): a Stripe continua a tentar cobrar a subscrição da Carla.
SELECT pg_temp.confere('past_due → falhou', public.bora_mais_sincronizar((SELECT id FROM prova_carla),
  '{"status":"past_due"}'::jsonb)->>'estado', 'falhou');
SELECT pg_temp.confere('falhou: sem entrega grátis',
  public.bora_mais_desconto_entrega('c0000000-0000-0000-0000-00000000000c', 2.50, 16.00, 3, 'restaurant', false), 0::numeric);
SELECT pg_temp.confere('falhou: a Edge Function encontra-a para cancelar',
  public.bora_mais_da_pessoa('c0000000-0000-0000-0000-00000000000c')->>'estado', 'falhou');
SELECT pg_temp.confere('falhou: o Perfil mostra o pagamento em falta', public.bora_mais_estado()->'assinatura'->>'estado', 'falhou');
SELECT pg_temp.confere('falhou: não abre 2.ª subscrição', public.bora_mais_iniciar('c0000000-0000-0000-0000-00000000000c', 'mensal')->>'erro', 'pagamento_em_falta');
SELECT pg_temp.confere('falhou: a ronda continua a conferir',
  EXISTS (SELECT 1 FROM public.bora_mais_por_conferir(1000) WHERE id = (SELECT id FROM prova_carla)), true);
-- A Carla cancela (a Edge Function cancela já na Stripe e anula as faturas por cobrar).
SELECT pg_temp.confere('cancelada na Stripe → terminada', public.bora_mais_sincronizar((SELECT id FROM prova_carla),
  '{"status":"canceled"}'::jsonb)->>'estado', 'terminada');
SELECT pg_temp.confere('depois de cancelar pode voltar a assinar', (public.bora_mais_iniciar('c0000000-0000-0000-0000-00000000000c', 'mensal')->>'ok')::boolean, true);
SELECT pg_temp.confere('fatura da Carla contada uma vez', (SELECT count(*) FROM bora_mais_pagamentos WHERE stripe_invoice_id = 'in_carla_1')::int, 1);

-- Uma subscrição que acabe numa linha 'anulada' (cartão a pedir confirmação, cancelada) aparece no painel.
CREATE TEMP TABLE prova_eva AS
  SELECT (public.bora_mais_iniciar('f0000000-0000-0000-0000-00000000000f', 'mensal')->>'id')::uuid AS id;
SELECT pg_temp.confere('incomplete → continua por pagar', public.bora_mais_sincronizar((SELECT id FROM prova_eva),
  '{"stripe_subscription_id":"sub_eva","status":"incomplete"}'::jsonb)->>'estado', 'por_pagar');
SELECT pg_temp.confere('incomplete: o iniciar recusa (não abre outra por cima)', public.bora_mais_iniciar('f0000000-0000-0000-0000-00000000000f', 'mensal')->>'erro', 'por_conferir');
SELECT pg_temp.confere('incomplete: a ronda confere', EXISTS (SELECT 1 FROM public.bora_mais_por_conferir(1000) WHERE id = (SELECT id FROM prova_eva)), true);
SELECT pg_temp.confere('incomplete_expired → anulada', public.bora_mais_sincronizar((SELECT id FROM prova_eva),
  '{"status":"incomplete_expired"}'::jsonb)->>'estado', 'anulada');
SELECT pg_temp.como('d0000000-0000-0000-0000-00000000000d');
SELECT set_config('prova.admin', '1', true);
SELECT pg_temp.confere('painel: anulada com subscrição Stripe aparece',
  EXISTS (SELECT 1 FROM jsonb_array_elements(public.admin_bora_mais_lista()) l WHERE l->>'stripe_subscription_id' = 'sub_eva'), true);
SELECT pg_temp.confere('painel: anulada sem Stripe continua fora',
  EXISTS (SELECT 1 FROM jsonb_array_elements(public.admin_bora_mais_lista()) l WHERE l->>'id' = (SELECT id::text FROM prova_dora)), false);

\echo '--- 9c. Revisão 07/12: o painel não conta pedidos cancelados nem faturas devolvidas'
SELECT pg_temp.como('d0000000-0000-0000-0000-00000000000d');
SELECT set_config('prova.admin', '1', true);
CREATE TEMP TABLE prova_r0 AS SELECT public.admin_bora_mais_resumo() AS r;
-- O 1.º pedido grátis da Ana é cancelado: a linha de benefício fica, mas não custou a entrega.
UPDATE orders SET status = 'cancelled' WHERE id = (SELECT o->>'order_id' FROM prova_o1);
-- Outro pedido grátis (o de 'a terminar') foi reembolsado ao cliente.
UPDATE orders SET payment_status = 'refunded' WHERE id = (SELECT o->>'order_id' FROM prova_o3);
-- A fatura da Ana foi reembolsada na Stripe (a ronda lê charge.amount_refunded): 4,99 € devolvidos.
SELECT pg_temp.confere('reembolso: a fatura não conta outra vez',
  (public.bora_mais_sincronizar((SELECT id FROM prova_ass), jsonb_build_object('status', 'canceled',
     'faturas', jsonb_build_array(jsonb_build_object('id', 'in_prova_1', 'valor_cents', 499, 'reembolsado_cents', 499))))->>'faturas_novas')::int, 0);
SELECT pg_temp.confere('reembolso gravado', (SELECT reembolsado_cents FROM bora_mais_pagamentos WHERE stripe_invoice_id = 'in_prova_1'), 499);
SELECT pg_temp.confere('reembolso nunca acima do pago',
  (public.bora_mais_sincronizar((SELECT id FROM prova_ass), jsonb_build_object('status', 'canceled',
     'faturas', jsonb_build_array(jsonb_build_object('id', 'in_prova_1', 'valor_cents', 499, 'reembolsado_cents', 9999)))) IS NOT NULL)
  AND (SELECT reembolsado_cents FROM bora_mais_pagamentos WHERE stripe_invoice_id = 'in_prova_1') = 499, true);
SELECT pg_temp.confere('sem o campo, o reembolso não se apaga',
  (public.bora_mais_sincronizar((SELECT id FROM prova_ass), jsonb_build_object('status', 'canceled',
     'faturas', jsonb_build_array(jsonb_build_object('id', 'in_prova_1', 'valor_cents', 499)))) IS NOT NULL)
  AND (SELECT reembolsado_cents FROM bora_mais_pagamentos WHERE stripe_invoice_id = 'in_prova_1') = 499, true);
CREATE TEMP TABLE prova_r1 AS SELECT public.admin_bora_mais_resumo() AS r;
SELECT pg_temp.confere('custo: menos os 2 pedidos (cancelado e reembolsado) = −5,00',
  ((SELECT r FROM prova_r1)->>'custo_entregas_mes_cents')::int - ((SELECT r FROM prova_r0)->>'custo_entregas_mes_cents')::int, -500);
SELECT pg_temp.confere('entregas grátis: menos 2',
  ((SELECT r FROM prova_r1)->>'entregas_gratis_mes')::int - ((SELECT r FROM prova_r0)->>'entregas_gratis_mes')::int, -2);
SELECT pg_temp.confere('receita: menos 4,99 devolvidos',
  ((SELECT r FROM prova_r1)->>'receita_mes_cents')::int - ((SELECT r FROM prova_r0)->>'receita_mes_cents')::int, -499);
SELECT pg_temp.confere('IVA: menos 0,93',
  ((SELECT r FROM prova_r1)->>'iva_mes_cents')::int - ((SELECT r FROM prova_r0)->>'iva_mes_cents')::int, -93);
SELECT pg_temp.confere('reembolsos do mês 4,99', ((SELECT r FROM prova_r1)->>'reembolsos_mes_cents')::int, 499);
SELECT pg_temp.confere('saldo = receita − IVA − custo',
  ((SELECT r FROM prova_r1)->>'saldo_mes_cents')::int,
  ((SELECT r FROM prova_r1)->>'receita_mes_cents')::int - ((SELECT r FROM prova_r1)->>'iva_mes_cents')::int
    - ((SELECT r FROM prova_r1)->>'custo_entregas_mes_cents')::int);
-- O aviso do stripe-webhook (não tocado) para a cobrança da assinatura deixa de parecer órfão.
INSERT INTO admin_notifications (event_type, severity, entity_type, entity_id, summary, payload, deep_link) VALUES
  ('pagamento_sem_etiqueta', 'high', 'payment_intent', 'pi_bm_1', 'Pagamento de 4.99 € sem pedido nem rascunho (Subscription update)',
   '{"pi":"pi_bm_1","amount":499,"amount_received":499,"description":"Subscription update","customer":"cus_prova","event_type":"payment_intent.succeeded"}', '/admin/orphans'),
  ('pagamento_sem_etiqueta', 'medium', 'payment_intent', 'pi_bm_2', 'Pagamento de 4.99 € payment_failed sem pedido nem rascunho (Subscription cycle)',
   '{"pi":"pi_bm_2","amount":499,"amount_received":0,"description":"Subscription cycle","customer":"cus_prova","event_type":"payment_intent.payment_failed"}', '/admin/orphans'),
  ('pagamento_sem_etiqueta', 'high', 'payment_intent', 'pi_orfao_1', 'Pagamento de 12.00 € sem pedido nem rascunho (Subscription update)',
   '{"pi":"pi_orfao_1","amount":1200,"amount_received":1200,"description":"Subscription update","customer":"cus_desconhecido","event_type":"payment_intent.succeeded"}', '/admin/orphans'),
  ('pagamento_sem_etiqueta', 'high', 'payment_intent', 'pi_orfao_2', 'Pagamento de 9.00 € sem pedido nem rascunho (Pedido Bora)',
   '{"pi":"pi_orfao_2","amount":900,"amount_received":900,"description":"Pedido Bora","customer":"cus_prova","event_type":"payment_intent.succeeded"}', '/admin/orphans');
SELECT pg_temp.confere('cobrança Bora+ reclassificada',
  (SELECT event_type || ' ' || severity || ' ' || COALESCE(deep_link, 'sem-link') FROM admin_notifications WHERE entity_id = 'pi_bm_1'),
  'bora_mais_cobranca low sem-link');
SELECT pg_temp.confere('resumo diz que não é órfão', (SELECT summary FROM admin_notifications WHERE entity_id = 'pi_bm_1'),
  'Bora+: cobrança da assinatura recebida (4,99 €). Não é pagamento órfão: não reembolsar.');
SELECT pg_temp.confere('renovação falhada reclassificada', (SELECT event_type || ' ' || severity || ' ' || summary FROM admin_notifications WHERE entity_id = 'pi_bm_2'),
  'bora_mais_cobranca low Bora+: cobrança da assinatura falhou (4,99 €). Não é pagamento órfão: não reembolsar.');
SELECT pg_temp.confere('cliente que não é do Bora+ continua órfão', (SELECT event_type || ' ' || severity FROM admin_notifications WHERE entity_id = 'pi_orfao_1'),
  'pagamento_sem_etiqueta high');
SELECT pg_temp.confere('pagamento do assinante que não é fatura continua órfão', (SELECT event_type || ' ' || severity || ' ' || deep_link FROM admin_notifications WHERE entity_id = 'pi_orfao_2'),
  'pagamento_sem_etiqueta high /admin/orphans');

\echo '--- 10. Desligado = exatamente o preço de antes'
SELECT public.admin_bora_mais_configurar(false, NULL) IS NOT NULL AS desligado;
UPDATE bora_mais_assinaturas SET estado = 'anulada' WHERE estado = 'por_pagar';
UPDATE bora_mais_assinaturas SET estado = 'ativa', fim_periodo = now() + interval '1 month' WHERE id = (SELECT id FROM prova_ass);
SELECT pg_temp.como('a0000000-0000-0000-0000-00000000000a');
SELECT pg_temp.confere('desligado: igual ao de antes das PROPOSTAS (Ana, 16 €)',
  public.quote_order_pricing('{"service_type":"restaurant","restaurant_id":"r-parceiro","subtotal":16.00,"distance_km":3}'::jsonb),
  (SELECT q FROM prova_antes WHERE caso = 'parceiro16'));
SELECT pg_temp.confere('desligado: igual ao de antes (mercado 20 €)',
  public.quote_order_pricing('{"service_type":"storeShopping","restaurant_id":"m-mercado","subtotal":20.00,"distance_km":2}'::jsonb),
  (SELECT q FROM prova_antes WHERE caso = 'mercado20'));

\o
SELECT CASE WHEN (SELECT count(*) FROM prova_falhas) = 0 THEN 'PRONTO B32: 0 falhas' ELSE 'FALHOU: ' || (SELECT count(*) FROM prova_falhas) END AS resultado;
ROLLBACK;

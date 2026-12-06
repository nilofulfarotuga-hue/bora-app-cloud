-- Ensaio local das PROPOSTAS de 05/12/2026 (Postgres 16 de ensaio, nunca produção).
-- Correr: psql -f ensaio_00_esqueleto.sql; psql -f PROPOSTA_..._relatorio...; psql -f PROPOSTA_..._cartao...; psql -f este.
\set ON_ERROR_STOP 1
\pset format unaligned
\pset tuples_only on
INSERT INTO auth.users(id,email,raw_app_meta_data,raw_user_meta_data) VALUES
 ('00000000-0000-0000-0000-00000000000a','admin@x.pt','{"role":"admin"}','{}'),
 ('00000000-0000-0000-0000-00000000000b','dono@x.pt','{}','{}'),
 ('00000000-0000-0000-0000-00000000000c','cliente@x.pt','{}','{"full_name":"Cliente Um"}'),
 ('00000000-0000-0000-0000-00000000000d','outro@x.pt','{}','{}');
INSERT INTO public.restaurants(id,name,user_id,is_partner,partner_lang,email) VALUES
 ('loja-a','Loja A','00000000-0000-0000-0000-00000000000b',true,'pt','a@loja.pt'),
 ('loja-en','Shop EN',NULL,true,'en','en@loja.pt'),
 ('nao-parceira','Mercado',NULL,false,'pt','');
GRANT SELECT ON ALL TABLES IN SCHEMA public TO authenticated;

CREATE FUNCTION pg_temp.como(uid text) RETURNS void LANGUAGE plpgsql AS $$ BEGIN
  PERFORM set_config('request.jwt.claim.sub', uid, false);
END $$;

-- 1) parceiro liga o cartão (5 compras -> prato até 10 €)
SELECT pg_temp.como('00000000-0000-0000-0000-00000000000b');
SET ROLE authenticated;
SELECT '1 validacao 4 compras: ' || (public.cartao_fidelidade_guardar('loja-a', true, 4, 'prato_ate', 1000, null)->>'error');
SELECT '1 guardar: ligado=' || (r->>'ligado') || ' compras=' || (r->>'compras_necessarias') FROM (SELECT public.cartao_fidelidade_guardar('loja-a', true, 5, 'prato_ate', 1000, null) r) x;
DO $$ BEGIN PERFORM public.cartao_fidelidade_guardar('loja-en', true, 5, 'prato_ate', 1000, null);
  RAISE EXCEPTION 'devia recusar'; EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE '1 outra loja: forbidden OK'; END $$;
RESET ROLE;

-- 2) pedidos: entregue carimba; cancelado, teste, loja-chamou e não-parceira não
INSERT INTO public.orders(id,restaurant_id,user_id,status,is_test_order,is_partner_store,order_type) VALUES
 ('o-entregue','loja-a','00000000-0000-0000-0000-00000000000c','preparing',false,true,'partnerRestaurant'),
 ('o-cancelado','loja-a','00000000-0000-0000-0000-00000000000c','preparing',false,true,'partnerRestaurant'),
 ('o-teste','loja-a','00000000-0000-0000-0000-00000000000c','preparing',true,true,'partnerRestaurant'),
 ('o-loja-chamou','loja-a',NULL,'preparing',false,true,'partnerRestaurant'),
 ('o-nao-parceira','nao-parceira','00000000-0000-0000-0000-00000000000c','preparing',false,false,'nonPartnerPurchase');
UPDATE public.orders SET status='delivered', delivered_at=now() WHERE id IN ('o-entregue','o-teste','o-loja-chamou','o-nao-parceira');
UPDATE public.orders SET status='cancelled' WHERE id='o-cancelado';
UPDATE public.orders SET status='delivered' WHERE id='o-entregue';  -- repetir não carimba 2x
SELECT '2 carimbos por pedido: ' || string_agg(o.id || '=' || (SELECT count(*) FROM public.cartao_fidelidade_carimbos c WHERE c.order_id=o.id), ', ' ORDER BY o.id) FROM public.orders o;

-- 3) cliente: faltam 4
SELECT pg_temp.como('00000000-0000-0000-0000-00000000000c'); SET ROLE authenticated;
SELECT '3 progresso: ' || (public.cartao_fidelidade_progresso('loja-a') - 'premio_tipo' - 'premio_valor_cents' - 'premio_pct')::text;
SELECT '3 loja sem cartao: ' || public.cartao_fidelidade_progresso('loja-en')::text;
RESET ROLE;

-- 4) mais 4 entregas -> prémio ganho, carimbos fechados
INSERT INTO public.orders(id,restaurant_id,user_id,status,is_partner_store,order_type)
SELECT 'o-'||g,'loja-a','00000000-0000-0000-0000-00000000000c','preparing',true,'partnerRestaurant' FROM generate_series(2,5) g;
UPDATE public.orders SET status='delivered', delivered_at=now() WHERE id IN ('o-2','o-3','o-4','o-5');
SELECT '4 premios: ' || count(*) || ' estado=' || max(estado) || ' texto=' || max(premio_texto) || ' com=' || max(ganho_com_order_id) FROM public.cartao_fidelidade_premios;
SELECT '4 carimbos fechados: ' || count(*) FILTER (WHERE premio_id IS NOT NULL) || ' abertos: ' || count(*) FILTER (WHERE premio_id IS NULL) FROM public.cartao_fidelidade_carimbos;
SELECT pg_temp.como('00000000-0000-0000-0000-00000000000c'); SET ROLE authenticated;
SELECT '4 progresso: faltam=' || (p->>'faltam') || ' carimbos=' || (p->>'carimbos') || ' premios_por_usar=' || (p->>'premios_por_usar') FROM (SELECT public.cartao_fidelidade_progresso('loja-a') p) x;
SELECT '4 RLS cliente ve os seus carimbos: ' || count(*) FROM public.cartao_fidelidade_carimbos;
SELECT pg_temp.como('00000000-0000-0000-0000-00000000000d');
SELECT '4 RLS outro cliente ve: ' || count(*) FROM public.cartao_fidelidade_carimbos;
RESET ROLE;

-- 5) pedido seguinte: a loja vê o prémio e marca "oferecido"
INSERT INTO public.orders(id,restaurant_id,user_id,status,is_partner_store,order_type) VALUES ('o-6','loja-a','00000000-0000-0000-0000-00000000000c','created',true,'partnerRestaurant');
SELECT pg_temp.como('00000000-0000-0000-0000-00000000000b'); SET ROLE authenticated;
SELECT '5 no pedido que deu o premio: ' || (public.cartao_fidelidade_premio_do_pedido('o-5')->>'tem_premio');
SELECT '5 no pedido seguinte: ' || (p->>'tem_premio') || ' ' || (p->>'premio_texto') FROM (SELECT public.cartao_fidelidade_premio_do_pedido('o-6') p) x;
SELECT '5 marcar: ' || public.cartao_fidelidade_marcar_oferecido((public.cartao_fidelidade_premio_do_pedido('o-6')->>'premio_id')::uuid, 'o-6')::text;
SELECT '5 depois: ' || (public.cartao_fidelidade_premio_do_pedido('o-6')->>'estado');
RESET ROLE;
SELECT pg_temp.como('00000000-0000-0000-0000-00000000000c'); SET ROLE authenticated;
SELECT '5 cliente premios_por_usar=' || (public.cartao_fidelidade_progresso('loja-a')->>'premios_por_usar');
RESET ROLE;

-- 6) admin vê e desliga; anon não chega
SELECT pg_temp.como('00000000-0000-0000-0000-00000000000a'); SET ROLE authenticated;
SELECT '6 admin lojas: ' || jsonb_path_query_array(public.admin_cartao_fidelidade_lojas(), '$[*] ? (@.ligado == true).nome')::text;
SELECT '6 admin premios: ' || jsonb_array_length(public.admin_cartao_fidelidade_premios('loja-a')->'premios') || ' cliente=' || (public.admin_cartao_fidelidade_premios('loja-a')->'clientes'->0->>'cliente');
SELECT '6 admin desliga: ' || (public.cartao_fidelidade_guardar('loja-a', false, 5, 'prato_ate', 1000, null)->>'ligado');
SELECT '6 auditoria: ' || count(*) FROM public.admin_audit_log WHERE action='cartao_fidelidade_guardar';
RESET ROLE;
SELECT pg_temp.como('00000000-0000-0000-0000-00000000000c');
UPDATE public.orders SET status='delivered', delivered_at=now() WHERE id='o-6';
SELECT '6 desligado nao carimba: ' || count(*) FROM public.cartao_fidelidade_carimbos WHERE order_id='o-6';
SELECT pg_temp.como(''); SET ROLE anon;
DO $$ BEGIN PERFORM public.cartao_fidelidade_progresso('loja-a'); RAISE EXCEPTION 'anon passou';
  EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE '6 anon bloqueado OK'; END $$;
DO $$ BEGIN PERFORM public.partner_weekly_report_data('loja-a', null); RAISE EXCEPTION 'anon passou';
  EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE '6 anon relatorio bloqueado OK'; END $$;
RESET ROLE;

-- 7) relatório: semana passada com 2 pedidos; dono (não admin) não lê; admin lê
INSERT INTO public.products VALUES ('p1','loja-a','Prato Um'),('p2','loja-a','Prato Dois');
INSERT INTO public.orders(id,restaurant_id,user_id,status,is_partner_store,order_type,items,subtotal,delivered_at)
SELECT 'r-'||g,'loja-a','00000000-0000-0000-0000-00000000000c','delivered',true,'partnerRestaurant',
       '[{"productId":"p1","name":"Prato Um","quantity":2},{"productId":"p2","quantity":1}]'::jsonb, 20,
       (SELECT week_start FROM public.driver_settlement_week_bounds(now() - interval '7 days')) + interval '2 days 19 hours'
  FROM generate_series(1,2) g;
INSERT INTO public.product_view_daily SELECT 'p2','loja-a',(now()-interval '6 days')::date, gen_random_uuid() FROM generate_series(1,12);
SELECT pg_temp.como('00000000-0000-0000-0000-00000000000b'); SET ROLE authenticated;
DO $$ BEGIN PERFORM public.partner_weekly_report_data('loja-a', null); RAISE EXCEPTION 'dono leu';
  EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE '7 dono nao le o relatorio de servidor OK'; END $$;
RESET ROLE;
SELECT pg_temp.como('');
SELECT '7 relatorio: ' || (d - 'loja' - 'semana')::text FROM (SELECT public.partner_weekly_report_data('loja-a', null) d) x;
SELECT '7 lojas: ' || string_agg(partner_id, ',') FROM public.partner_weekly_report_lojas();
SELECT pg_temp.como('00000000-0000-0000-0000-00000000000a'); SET ROLE authenticated;
SELECT '7 admin desliga relatorio: ' || public.admin_relatorio_semanal_ligar('loja-en', false)::text;
SELECT '7 admin lista: ' || jsonb_path_query_array(public.admin_relatorio_semanal_lojas()->'lojas', '$[*].ligado')::text;
RESET ROLE;
SELECT '7 cron: ' || jobname || ' ' || schedule FROM cron.job;

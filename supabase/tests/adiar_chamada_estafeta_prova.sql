-- ════════════════════════════════════════════════════════════════════════════
-- PROVA — botões "+5/+10/+15 min" e "Escolher hora" do painel (29/11/2026,
-- missão botao-adiar-chamada-estafeta-2026-11-29).
--
-- Acaba SEMPRE com  ERROR:  RESULT ...  — o erro desfaz tudo: o pedido de
-- teste (dinheiro, Jyosmi Sushi, criado pela mesma create_order da app) não
-- fica e nenhum aviso sai.
--
-- Limite (registado em docs/TRANCAS.md): a app passa o pedido não-parceiro de
-- created a callingDriver com um UPDATE direto em orders, e a tranca recusa
-- esse UPDATE por SQL. Sem isso o porteiro não cria a linha em
-- encomendas_telefone, por isso esta prova só cobre os "não" da função
-- (cliente recusado, pedido que não é de telefone, falta de minutos). O "+10
-- min" com a hora a mudar fica provado no teste de ecrã
-- test/admin/encomendas_telefone_adiar_widget_test.dart e, no servidor, pelo
-- teste que a Claude.ai fez ao criar a função.
--
-- Resultado de 29/11/2026 ~20:00 (Lisboa):
--   status=created | cliente_tenta=so_admin
--   | admin_+10={"ok": false, "motivo": "nao_e_encomenda_por_telefone"}
--   | admin_sem_minutos={"ok": false, "motivo": "falta_minutos_ou_hora"}
--   e depois: select count(*) from orders where id = '<o pedido>' → 0
-- ════════════════════════════════════════════════════════════════════════════
do $p$
declare c uuid := 'da324f7c-8e4b-40e4-9663-0328521732f8'; -- a3cliente@bora.app
  adm uuid; r jsonb; a1 jsonb; a2 jsonb; a3 text; st text;
begin
  select id into adm from auth.users where email = 'nilofulfarotuga@gmail.com';
  perform set_config('request.jwt.claim.sub', c::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', c, 'role', 'authenticated')::text, true);
  r := public.create_order(jsonb_build_object(
    'service_type','restaurant','vendor_name','Jyosmi Sushi','restaurant_id','jyosmi-sushi-guarda','is_partner_store',false,
    'distance_km',3.6,'payment_method','cash','subtotal',8.00,'apartment_delivery',false,'order_type','delivery','bag_count',1,
    'requires_car',false,'wallet_applied_cents',0,'pickup_lat',40.556046,'pickup_lng',-7.2396449,
    'pickup_address','Av. de São Miguel 60, 6300-864 Guarda',
    'dropoff_lat',40.5373,'dropoff_lng',-7.2676,'dropoff_address','Rua de teste, Guarda',
    'customer_name','Teste adiar','client_phone','912345678',
    'items',jsonb_build_array(jsonb_build_object('product_id','jyosmi-ta07','quantity',1,'name','Gyoza Frio','price',8.00)),
    'product_lines',jsonb_build_array(jsonb_build_object('product_id','jyosmi-ta07','quantity',1,'unit_price',8.00,'name','Gyoza Frio'))));
  begin
    perform public.admin_adiar_chamada_estafeta(r->>'order_id', 10); a3 := 'aceitou!';
  exception when others then a3 := sqlerrm; end;
  perform set_config('request.jwt.claim.sub', adm::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', adm, 'role', 'authenticated')::text, true);
  a1 := public.admin_adiar_chamada_estafeta(r->>'order_id', 10);
  a2 := public.admin_adiar_chamada_estafeta(r->>'order_id');
  select status into st from public.orders where id = r->>'order_id';
  raise exception 'RESULT order=% status=% | cliente_tenta=% | admin_+10=% | admin_sem_minutos=%',
    r->>'order_id', st, a3, a1, a2;
end $p$;

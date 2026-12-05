-- A2 · PROVA DO REVISOR DE DINHEIRO (05/12/2026), base local descartável.
-- Corre DEPOIS de prova_a2.sql (usa o esquema "prova" e o estado que ele deixa:
-- interruptor ligado, teto por pessoa 20, teto geral 0, trava 1000).
-- São os casos que a prova do implementador não cobria: fronteiras (mínimo,
-- teto por pessoa com o valor verdadeiro de 20, viragem do mês, teto geral ao
-- cêntimo, prémio 0), dinheiro por cobrar, conta de demonstração e o passo 1
-- da reversão (pausa sem SQL). As corridas em duas ligações estão em
-- corrida_a2.sh; a reversão das funções em REVERTER_a2.sql.
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on

-- regista a pessoa n com um código (como postgres, só com o "sub" do pedido;
-- quem pode chamar o quê já está provado na secção 11 de prova_a2.sql)
create function prova.regista(n int, p_codigo text, p_aparelho text default null) returns text
language plpgsql as $$
declare v jsonb;
begin
  perform set_config('request.jwt.claim.sub', prova.u(n)::text, true);
  v := public.convite_aplicar(p_codigo, p_aparelho, 'link_web');
  perform set_config('request.jwt.claim.sub', '', true);
  return coalesce(v ->> 'ok', '') || '/' || coalesce(v ->> 'motivo', '-');
end $$;
-- início do mês em Lisboa (a mesma conta de _convite_avaliar)
create function prova.mes_ini() returns timestamptz language sql stable as $$
  select date_trunc('month', now() at time zone 'Europe/Lisbon') at time zone 'Europe/Lisbon'
$$;
-- cêntimos pagos este mês em todo o programa (a mesma conta do teto geral)
create function prova.gasto_mes() returns bigint language sql stable as $$
  select coalesce(sum((coalesce(premio_tokens_referrer, 0) + coalesce(premio_tokens_invited, 0))::bigint * 50 / 100), 0)
    from public.referral_invites where reward_paid_at >= prova.mes_ini()
$$;
create function prova.convite_de(n int) returns uuid language sql stable as $$
  select id from public.referral_invites where invited_user_id = prova.u(n) order by created_at desc limit 1
$$;
grant execute on all functions in schema prova to anon, authenticated;

\echo '== R0. as cópias locais das funções oficiais são fiéis (md5 de pg_get_functiondef igual ao de produção, SELECT de 05/12/2026)'
select prova.ok(md5(pg_get_functiondef('public.add_tokens(uuid,text,integer,text)'::regprocedure)) = '4c3bd0cac4f1ddb74a247b4d429b26d3'
            and md5(pg_get_functiondef('public.is_demo_user(uuid)'::regprocedure)) = '8198f810dc5d2e6b91959d5890430872'
            and md5(pg_get_functiondef('public.is_demo_email(text)'::regprocedure)) = '4d306ca390cd63cbdc9a1743f5dc5caa'
            and md5(pg_get_functiondef('public.admin_update_money_setting(text,jsonb,text)'::regprocedure)) = '7fd679cd212b2e2077fb183c731f4d62'
            and md5(pg_get_functiondef('public._admin_op_guard()'::regprocedure)) = '37acf692eb103c50c04ffb262c4fa9ed'
            and md5(pg_get_functiondef('public.log_admin_action(text,text,text,jsonb)'::regprocedure)) = 'b2d7155f196fd5ee39bc032c9a705374'
            and md5(pg_get_functiondef('public.client_get_or_create_referral_code()'::regprocedure)) = '2516d7b056eba8bd447eb20451ff9524'
            and md5(pg_get_functiondef('public.get_setting(text)'::regprocedure)) = '1585b955409ff0018664405f8c3e8d9a',
  'add_tokens, is_demo_user, is_demo_email, admin_update_money_setting, _admin_op_guard, log_admin_action (texto), client_get_or_create_referral_code e get_setting: iguais às de produção, letra a letra');

-- 50 = Sara (convida) · 51 = conta de teste que convida · 52 = Tina (20 amigos)
-- 53 = Vasco (teto geral, pausa) · 30..39 = amigos soltos · 100..120 = amigos da Tina
select prova.pessoa(50, 'Sara Revisora', '915000050');
select prova.pessoa(51, 'Conta De Teste', '915000051');
select prova.pessoa(52, 'Tina Vinte', '915000052');
select prova.pessoa(53, 'Vasco Teto', '915000053');
insert into public.referral_codes (user_id, code) values
  (prova.u(50), 'BORA-REV-0001'), (prova.u(51), 'BORA-REV-0002'),
  (prova.u(52), 'BORA-REV-0003'), (prova.u(53), 'BORA-REV-0004');
select prova.pessoa(n, 'Amigo ' || n, '9160000' || n) from generate_series(30, 39) n;
select prova.pessoa(n, 'Amigo ' || n, '917000' || n) from generate_series(100, 120) n;

\echo '== R1. mínimo do pedido exatamente no limite'
select prova.ok(prova.regista(30, 'BORA-REV-0001', 'aparelho-rev-0000030') = 'true/-', 'o amigo 30 regista-se');
select prova.entrega('R-30', 30, 10.00);
select prova.ok(prova.tok(50) = 1000 and prova.tok(30) = 1000 and prova.conv(30) = 'first_order_done/pago/-',
  'pedido de exatamente 10,00 € (= mínimo de 1000 cêntimos): paga 1000 + 1000 (9,99 € não paga, ver secção 2)');

\echo '== R2. dinheiro por cobrar: em produção um gatilho ANTES marca "paid" na entrega'
-- cópia fiel (pg_get_functiondef, 05/12/2026) de auto_confirm_cod_payment e do gatilho orders_auto_confirm_cod
CREATE OR REPLACE FUNCTION public.auto_confirm_cod_payment()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
BEGIN
  IF NEW.payment_method IN ('cash', 'mbway')
     AND COALESCE(NEW.payment_status, '') IS DISTINCT FROM 'paid'
  THEN
    NEW.payment_status := 'paid';
    RAISE NOTICE 'auto_confirm_cod_payment: order=% method=% payment_status=paid', NEW.id, NEW.payment_method;
  END IF;
  RETURN NEW;
END;
$function$;
CREATE TRIGGER orders_auto_confirm_cod BEFORE UPDATE OF status ON public.orders FOR EACH ROW
  WHEN (((new.status = 'delivered'::text) AND (old.status IS DISTINCT FROM 'delivered'::text) AND (new.payment_method = ANY (ARRAY['cash'::text, 'mbway'::text]))))
  EXECUTE FUNCTION auto_confirm_cod_payment();
set client_min_messages to warning;
select prova.ok(md5(pg_get_functiondef('public.auto_confirm_cod_payment()'::regprocedure)) = '4a0fb61945053046fac3440cd6044a23',
  'a cópia de auto_confirm_cod_payment é igual à de produção, letra a letra');

select prova.ok(prova.regista(31, 'BORA-REV-0001', 'aparelho-rev-0000031') = 'true/-', 'o amigo 31 regista-se');
select prova.entrega('R-31', 31, 15, false, 'pending');
select prova.ok((select payment_status from public.orders where id = 'R-31') = 'paid'
            and prova.tok(31) = 1000 and prova.tok(50) = 2000,
  'pedido em dinheiro, "pending" até à entrega: o gatilho de produção marca-o pago ANTES e o prémio vê-o pago: paga');
select prova.ok(prova.regista(32, 'BORA-REV-0001', 'aparelho-rev-0000032') = 'true/-', 'o amigo 32 regista-se');
insert into public.orders (id, user_id, status, payment_method, payment_status, customer_total)
values ('R-32', prova.u(32), 'onTheWay', 'card', 'pending', 15);
update public.orders set status = 'delivered' where id = 'R-32';
select prova.ok(prova.tok(32) = 0 and prova.tok(50) = 2000 and prova.conv(32) = 'signed_up/-/-',
  'pedido de cartão entregue sem pagamento confirmado: não paga, o convite fica como estava');

\echo '== R3. conta de demonstração ou de teste nunca recebe nem faz receber'
update auth.users set email = 'teste.revisor@bora.app' where id = prova.u(51);
select prova.ok(prova.regista(33, 'BORA-REV-0002', 'aparelho-rev-0000033') = 'true/-', 'o amigo 33 regista-se com o código de uma conta de teste');
select prova.entrega('R-33', 33, 15);
select prova.ok(prova.conv(33) = 'expired/nao_conta/conta_demo' and prova.tok(33) = 0 and prova.tok(51) = 0,
  'quem convida é conta de teste (teste%@bora.app): não conta, ninguém recebe');
update auth.users set email = 'amigo34@boraapp.test' where id = prova.u(34);
select prova.ok(prova.regista(34, 'BORA-REV-0001', 'aparelho-rev-0000034') = 'true/-', 'o amigo 34 (conta @boraapp.test) regista-se');
select prova.entrega('R-34', 34, 15);
select prova.ok(prova.conv(34) = 'expired/nao_conta/conta_demo' and prova.tok(34) = 0 and prova.tok(50) = 2000,
  'o amigo é conta de teste, mesmo com um pedido que não está marcado como teste: não conta, ninguém recebe');

\echo '== R4. teto por pessoa com o valor verdadeiro (20) e a conta do pior caso'
select prova.ok((select value::text from public.platform_settings where key = 'referral_max_pagos_mes_por_pessoa') = '20',
  'o teto por pessoa está no valor com que nasce (20)');
select prova.ok(bool_and(prova.regista(n, 'BORA-REV-0003', 'aparelho-rev-0000' || n) = 'true/-'), '21 amigos da Tina registam-se')
  from generate_series(100, 120) n;
select count(prova.entrega('R-' || n, n, 15)) from generate_series(100, 119) n \gset lixo_
select prova.ok(prova.tok(52) = 20000
            and (select sum(prova.tok(n)) from generate_series(100, 119) n) = 20000
            and (select count(*) from public.referral_invites where referrer_user_id = prova.u(52) and premio_estado = 'pago') = 20,
  'os 20 primeiros pagam: a Tina 20 × 1000 = 20000 tokens (100 €) e os amigos 20 × 1000 (100 €). Pior mês de uma pessoa = 40000 tokens × 0,005 € = 200 €');
select prova.entrega('R-120', 120, 15);
select prova.ok(prova.conv(120) = 'signed_up/a_espera/teto_mensal_pessoa' and prova.tok(120) = 0 and prova.tok(52) = 20000,
  'o 21.º do mês fica À ESPERA: nem mais um token');

\echo '== R5. viragem do mês (Lisboa) na fronteira'
update public.referral_invites set reward_paid_at = prova.mes_ini() where id = prova.convite_de(100);
select prova.como(99, $$select public.admin_convite_reavaliar(prova.convite_de(120))::text$$) as r \gset
select prova.ok((:'r'::jsonb ->> 'motivo') = 'teto_mensal_pessoa' and prova.tok(52) = 20000,
  'um convite pago no 1.º instante do mês (00:00:00 de Lisboa) conta para este mês: o 21.º continua à espera');
update public.referral_invites set reward_paid_at = prova.mes_ini() - interval '1 microsecond' where id = prova.convite_de(100);
select prova.como(99, $$select public.admin_convite_reavaliar(prova.convite_de(120))::text$$) as r \gset
select prova.ok((:'r'::jsonb ->> 'estado') = 'pago' and prova.tok(52) = 21000 and prova.tok(120) = 1000,
  'o mesmo convite pago 1 microssegundo antes da meia-noite é do mês passado: há uma vaga e o que esperava é pago, uma vez');

\echo '== R6. teto geral do mês ao cêntimo'
select prova.gasto_mes() as g \gset
select prova.ok(prova.regista(35, 'BORA-REV-0004', 'aparelho-rev-0000035') = 'true/-'
            and prova.regista(36, 'BORA-REV-0004', 'aparelho-rev-0000036') = 'true/-', 'os amigos 35 e 36 registam-se com o código do Vasco');
select prova.def('referral_teto_global_mes_cents', (:g + 999)::text);
select prova.entrega('R-35', 35, 15);
select prova.ok(prova.conv(35) = 'signed_up/a_espera/teto_global' and prova.tok(35) = 0 and prova.tok(53) = 0,
  'teto geral 1 cêntimo abaixo do que faz falta (gasto + 9,99 €): o prémio de 10,00 € não cabe, fica à espera');
select prova.def('referral_teto_global_mes_cents', (:g + 1000)::text);
select prova.como(99, $$select public.admin_convite_reavaliar(prova.convite_de(35))::text$$) as r \gset
select prova.ok((:'r'::jsonb ->> 'estado') = 'pago' and prova.tok(35) = 1000 and prova.tok(53) = 1000
            and prova.gasto_mes() = :g + 1000,
  'teto geral exatamente igual (gasto + 10,00 €): cabe à justa e paga; o gasto do mês fica igual ao teto');
select prova.entrega('R-36', 36, 15);
select prova.ok(prova.conv(36) = 'signed_up/a_espera/teto_global' and prova.tok(36) = 0 and prova.tok(53) = 1000
            and prova.gasto_mes() = :g + 1000,
  'com o teto cheio ao cêntimo, o seguinte fica à espera e o gasto não passa do teto');
select prova.def('referral_teto_global_mes_cents', '0');
select prova.como(99, $$select public.admin_convite_reavaliar(prova.convite_de(36))::text$$) as r \gset
select prova.ok((:'r'::jsonb ->> 'estado') = 'pago' and prova.tok(36) = 1000 and prova.tok(53) = 2000,
  'teto geral desligado (0): o que esperava é pago, uma vez');

\echo '== R7. reversão, passo 1: pausa sem SQL (teto por pessoa a 0)'
select prova.como(99, $$select public.admin_update_money_setting('referral_max_pagos_mes_por_pessoa', '0'::jsonb, 'pausa de teste')::text$$) as r \gset
select prova.ok((:'r'::jsonb ->> 'ok') = 'true', 'o admin põe o teto por pessoa a 0 pelo caminho do painel (com motivo)');
select prova.ok(prova.regista(37, 'BORA-REV-0004', 'aparelho-rev-0000037') = 'true/-', 'o amigo 37 regista-se');
select prova.entrega('R-37', 37, 15);
select prova.ok(prova.conv(37) = 'signed_up/a_espera/definicao_em_falta' and prova.tok(37) = 0 and prova.tok(53) = 2000
            and (select status from public.orders where id = 'R-37') = 'delivered',
  'em pausa ninguém é pago: o convite fica à espera (não se perde) e a entrega segue');
select prova.como(99, $$select public.admin_update_money_setting('referral_max_pagos_mes_por_pessoa', '20'::jsonb, 'fim da pausa')::text$$) as r \gset
select prova.como(99, $$select public.admin_convite_reavaliar(prova.convite_de(37))::text$$) as r \gset
select prova.ok((:'r'::jsonb ->> 'estado') = 'pago' and prova.tok(37) = 1000 and prova.tok(53) = 3000,
  'reposto o 20, o admin reavalia e o convite é pago, uma vez');

\echo '== R8. valores de fronteira nas definições'
select prova.def('token_value_cents_x100', '5');
select prova.ok(prova.regista(38, 'BORA-REV-0004', 'aparelho-rev-0000038') = 'true/-', 'o amigo 38 regista-se');
select prova.entrega('R-38', 38, 15);
select prova.ok(prova.tok(38) = 1000 and prova.tok(53) = 4000,
  'valor do token escrito 10 vezes mais pequeno (5 em vez de 50; daria 10000 tokens): a trava segura nos 1000 + 1000');
select prova.def('token_value_cents_x100', '50');
select prova.def('referral_invited_reward_cents', '0');
select prova.ok(prova.regista(39, 'BORA-REV-0004', 'aparelho-rev-0000039') = 'true/-', 'o amigo 39 regista-se');
select prova.entrega('R-39', 39, 15);
select prova.ok(prova.tok(39) = 0 and prova.tok(53) = 5000 and prova.conv(39) = 'first_order_done/pago/-'
            and (select premio_tokens_invited = 0 and premio_tokens_referrer = 1000 from public.referral_invites where id = prova.convite_de(39))
            and (select count(*) from public.order_lifecycle_errors where order_id = 'R-39') = 0,
  'prémio do amigo a 0: não se tenta um crédito de 0 tokens (a tabela recusava), paga só quem convida e fica registado 0');
select prova.def('referral_invited_reward_cents', '500');

\echo ''
\echo 'FIM (revisor): todas as afirmações passaram'

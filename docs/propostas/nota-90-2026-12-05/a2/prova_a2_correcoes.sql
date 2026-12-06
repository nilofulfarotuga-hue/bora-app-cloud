-- A2 · PROVA DAS CORREÇÕES DO REVISOR (06/12/2026), base local descartável.
-- Corre DEPOIS de prova_a2.sql, prova_a2_revisor.sql e corrida_a2.sh (usa o
-- esquema "prova" e os ajudantes deles). Prova as três correções de dinheiro:
--   1. EM REVISÃO acima de N convites pagos à mesma pessoa: só paga com
--      "Aprovar" do admin, e a aprovação não fura tetos;
--   2. a MESMA MORADA de entrega (de quem convida ou de outro amigo que já
--      contou) não conta;
--   3. RETIRAR O PRÉMIO quando o pedido do prémio é depois reembolsado ou
--      cancelado, pela função oficial admin_revoke_token_grant.
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on

-- um pedido entregue NUMA MORADA (coordenadas e/ou texto)
create function prova.entrega_em(p_id text, n int, p_total numeric,
                                 p_lat numeric, p_lng numeric, p_mor text) returns void
language plpgsql as $$
begin
  insert into public.orders (id, user_id, status, payment_method, payment_status, is_test_order,
                             customer_total, dropoff_lat, dropoff_lng, dropoff_address)
  values (p_id, prova.u(n), 'onTheWay', 'card', 'paid', false, p_total, p_lat, p_lng, p_mor);
  update public.orders set status = 'delivered', delivered_at = now() where id = p_id;
end $$;
-- tokens que a pessoa ainda pode gastar (créditos não usados)
create function prova.saldo(n int) returns bigint language sql as $$
  select coalesce(sum(amount), 0) from public.bora_tokens
   where user_id = prova.u(n) and role = 'client' and not coalesce(is_used, false)
$$;
grant execute on all functions in schema prova to anon, authenticated;

\echo '== K0. a função oficial que retira tokens é a de produção, letra a letra'
select prova.ok(md5(pg_get_functiondef('public.admin_revoke_token_grant(uuid,text)'::regprocedure)) = '6db74c3adade92ef12d7bd6f742af68a',
  'admin_revoke_token_grant: igual à de produção (md5 de pg_get_functiondef, SELECT de 06/12/2026)');
select prova.ok(prova.como(0, $$select public.admin_convite_aprovar(null, 'x')::text$$) like 'ERRO 42501%'
            and prova.como(0, $$select public.admin_convite_retirar_premio(null, 'x')::text$$) like 'ERRO 42501%',
  'anónimo não chama aprovar nem retirar (42501)');

-- 200 = Zé (convida, revisão) · 201..206 = amigos do Zé
-- 210 = Lia (convida, moradas e retirar) · 211..217 = amigos da Lia
select prova.pessoa(200, 'Zé Revisão', '918000200');
select prova.pessoa(210, 'Lia Morada', '918000210');
insert into public.referral_codes (user_id, code) values
  (prova.u(200), 'BORA-KOR-0001'), (prova.u(210), 'BORA-KOR-0002');
select prova.pessoa(n, 'Amigo ' || n, '918000' || n) from generate_series(201, 206) n;
select prova.pessoa(n, 'Amiga ' || n, '918000' || n) from generate_series(211, 217) n;

\echo '== K1. EM REVISÃO acima de N convites pagos à mesma pessoa'
select prova.def('referral_revisao_acima_de', '2');
select prova.ok(bool_and(prova.regista(n, 'BORA-KOR-0001', 'aparelho-kor-000' || n) = 'true/-'), 'os amigos 201 a 206 do Zé registam-se')
  from generate_series(201, 206) n;
select prova.entrega_em('K-201', 201, 15, null, null, null);
select prova.entrega_em('K-202', 202, 15, null, null, null);
select prova.ok(prova.conv(201) = 'first_order_done/pago/-' and prova.conv(202) = 'first_order_done/pago/-'
            and prova.saldo(200) = 2000,
  'com N = 2, os 2 primeiros convites do Zé pagam sozinhos');
select prova.entrega_em('K-203', 203, 15, null, null, null);
select prova.ok(prova.conv(203) = 'signed_up/revisao/acima_de_n_convites' and prova.tok(203) = 0 and prova.tok(200) = 2000,
  'o 3.º fica EM REVISÃO: nem um token a ninguém');
select prova.ok((prova.como(200, $$select public.convite_meu_estado('aparelho-ze-00000200')::text$$)::jsonb ->> 'a_espera')::int = 1,
  'no ecrã do Zé o convite em revisão aparece como "à espera" (o cliente não vê a palavra revisão)');
select prova.ok(prova.como(200, $$select public.admin_convite_aprovar(prova.convite_de(203), 'aprovado')::text$$) like 'ERRO 42501%',
  'um cliente não aprova (42501)');
select prova.ok(prova.como(99, $$select public.admin_convite_aprovar(prova.convite_de(203), ' ')::text$$) like 'ERRO % motivo_obrigatorio',
  'o admin tem de escrever o motivo');
select prova.como(99, $$select public.admin_convite_reavaliar(prova.convite_de(203))::text$$) as r \gset
select prova.ok((:'r'::jsonb ->> 'estado') = 'revisao' and prova.tok(203) = 0,
  '"Reavaliar" não tira a revisão: continua EM REVISÃO');
select prova.entrega_em('K-203-b', 203, 15, null, null, null);
select prova.ok(prova.conv(203) = 'signed_up/revisao/acima_de_n_convites' and prova.tok(203) = 0,
  'um 2.º pedido entregue do amigo também não paga enquanto está em revisão');
select prova.como(99, $$select public.admin_convite_aprovar(prova.convite_de(203), 'conheço o cliente')::text$$) as r \gset
select prova.ok((:'r'::jsonb ->> 'estado') = 'pago' and prova.tok(203) = 1000 and prova.tok(200) = 3000
            and (select premio_aprovado_at is not null
                   from public.referral_invites where id = prova.convite_de(203))
            and (select count(*) from public.admin_audit_log
                  where action = 'convite_aprovar' and admin_id = prova.u(99)
                    and details ->> 'motivo_admin' = 'conheço o cliente') = 1,
  'o admin aprova com motivo: paga 1000 + 1000 uma vez, fica escrito quem aprovou e fica na auditoria');
select prova.como(99, $$select public.admin_convite_aprovar(prova.convite_de(203), 'outra vez')::text$$) as r \gset
select prova.ok((:'r'::jsonb ->> 'motivo') = 'nao_esta_em_revisao'
            and prova.tok(203) = 1000 and prova.tok(200) = 3000,
  'aprovar outra vez não paga outra vez');
-- a aprovação não fura o teto por pessoa
select prova.entrega_em('K-204', 204, 15, null, null, null);
select prova.ok(prova.conv(204) = 'signed_up/revisao/acima_de_n_convites', 'o 4.º fica em revisão');
select prova.def('referral_max_pagos_mes_por_pessoa', '3');
select prova.como(99, $$select public.admin_convite_aprovar(prova.convite_de(204), 'aprovado com teto cheio')::text$$) as r \gset
select prova.ok((:'r'::jsonb ->> 'motivo') = 'teto_mensal_pessoa' and prova.tok(204) = 0 and prova.tok(200) = 3000,
  'aprovado mas com o teto do mês cheio (3): fica À ESPERA, a aprovação não fura o teto');
select prova.def('referral_max_pagos_mes_por_pessoa', '20');
select prova.como(99, $$select public.admin_convite_reavaliar(prova.convite_de(204))::text$$) as r \gset
select prova.ok((:'r'::jsonb ->> 'estado') = 'pago' and prova.tok(204) = 1000 and prova.tok(200) = 4000,
  'teto reposto (20): reavaliar paga, porque a aprovação ficou guardada');
-- com a revisão desligada (0) volta a pagar sozinho
select prova.def('referral_revisao_acima_de', '0');
select prova.entrega_em('K-205', 205, 15, null, null, null);
select prova.ok(prova.conv(205) = 'first_order_done/pago/-' and prova.tok(205) = 1000,
  'revisão a 0 (desligada): paga sozinho, como antes');
select prova.def('referral_revisao_acima_de', 'null');
select prova.entrega_em('K-206', 206, 15, null, null, null);
select prova.ok(prova.conv(206) = 'signed_up/a_espera/definicao_em_falta' and prova.tok(206) = 0,
  'sem a definição da revisão não paga (fica à espera, como as outras definições)');
select prova.def('referral_revisao_acima_de', '0');

\echo '== K2. a MESMA MORADA de entrega não conta'
select prova.ok(bool_and(prova.regista(n, 'BORA-KOR-0002', 'aparelho-kor-000' || n) = 'true/-'), 'as amigas 211 a 217 da Lia registam-se')
  from generate_series(211, 217) n;
-- a Lia já recebeu pedidos em casa (Guarda)
select prova.entrega_em('K-LIA', 210, 20, 40.537300, -7.267600, 'Rua da Lia, 12, 6300-001 Guarda');
-- ~20 m da casa da Lia
select prova.entrega_em('K-211', 211, 15, 40.537480, -7.267600, 'Rua da Lia, 14, Guarda');
select prova.ok(prova.conv(211) = 'expired/nao_conta/mesma_morada' and prova.tok(211) = 0 and prova.tok(210) = 0,
  'pedido do amigo entregue a ~20 m de onde a Lia recebe: não conta, ninguém recebe');
-- ~550 m: outra casa
select prova.entrega_em('K-212', 212, 15, 40.542300, -7.267600, 'Avenida Longe, 1, Guarda');
select prova.ok(prova.conv(212) = 'first_order_done/pago/-' and prova.tok(212) = 1000 and prova.tok(210) = 1000,
  'pedido a ~550 m: paga 1000 + 1000');
-- ~30 m da casa da amiga 212 (que já contou)
select prova.entrega_em('K-213', 213, 15, 40.542570, -7.267600, 'Avenida Longe, 3, Guarda');
select prova.ok(prova.conv(213) = 'expired/nao_conta/morada_repetida' and prova.tok(213) = 0 and prova.tok(210) = 1000,
  'pedido a ~30 m de onde outro amigo que já contou recebeu o prémio: não conta');
-- sem coordenadas, a mesma morada escrita de outra maneira
select prova.entrega_em('K-214', 214, 15, null, null, 'rua da lia 12 - 6300 001  GUARDA');
select prova.ok(prova.conv(214) = 'expired/nao_conta/mesma_morada' and prova.tok(214) = 0,
  'sem coordenadas, a mesma morada escrita com outras maiúsculas e pontuação: não conta');
select prova.ok(public._convite_mesmo_sitio(null, null, 'Guarda', null, null, 'guarda', 50) = false
            and public._convite_mesmo_sitio(null, null, null, null, null, null, 50) = false
            and public._convite_mesmo_sitio(40.5373, -7.2676, null, 40.5373, -7.2676, null, 0) = false,
  'morada curta demais, sem morada ou verificação a 0: não é "o mesmo sítio"');
-- verificação desligada (0): paga mesmo ao lado
select prova.def('referral_mesma_morada_metros', '0');
select prova.entrega_em('K-215', 215, 15, 40.537310, -7.267600, 'Rua da Lia, 12, Guarda');
select prova.ok(prova.conv(215) = 'first_order_done/pago/-' and prova.tok(215) = 1000 and prova.tok(210) = 2000,
  'com a morada a 0 (não verifica), o mesmo pedido paga');
select prova.def('referral_mesma_morada_metros', '50');

\echo '== K3. RETIRAR O PRÉMIO quando o pedido do prémio é reembolsado ou cancelado'
-- o pedido do prémio da amiga 212 é reembolsado DEPOIS de pago
update public.orders set refund_status = 'refunded', refunded_at = now() where id = 'K-212';
select prova.ok(exists (select 1 from jsonb_array_elements(prova.como(99, $$select public.admin_convites_funil(30)::text$$)::jsonb -> 'a_retirar') a
                         where a ->> 'pedido_id' = 'K-212' and a ->> 'reembolso' = 'refunded'),
  'o funil do admin mostra o convite da 212 na lista "a retirar"');
select prova.ok(prova.como(212, $$select public.admin_convite_retirar_premio(prova.convite_de(212), 'reembolso')::text$$) like 'ERRO 42501%',
  'um cliente não retira prémios (42501)');
select prova.ok(prova.como(99, $$select public.admin_convite_retirar_premio(prova.convite_de(212), '')::text$$) like 'ERRO % motivo_obrigatorio',
  'o admin tem de escrever o motivo');
select prova.saldo(210) as lia_antes, prova.saldo(212) as amiga_antes \gset
select prova.como(99, $$select public.admin_convite_retirar_premio(prova.convite_de(212), 'pedido reembolsado')::text$$) as r \gset
select prova.ok((:'r'::jsonb ->> 'tokens_retirados')::int = 2000 and (:'r'::jsonb ->> 'tokens_ja_gastos')::int = 0
            and prova.saldo(210) = :lia_antes - 1000 and prova.saldo(212) = :amiga_antes - 1000,
  'o admin retira: saem 1000 da Lia e 1000 da amiga (os créditos do convite, nem um token a mais)');
select prova.ok((select count(*) from public.admin_audit_log
                  where action = 'tokens_revoke' and details ->> 'reason' like 'convite %: pedido reembolsado') = 2
            and (select count(*) from public.admin_audit_log where action = 'convite_retirar_premio') = 1,
  'foi pela função oficial (2 linhas "tokens_revoke" na auditoria) e a retirada fica registada');
select prova.como(99, $$select public.admin_convites_funil(30)::text$$) as f \gset
select prova.ok(prova.conv(212) = 'first_order_done/pago/-'
            and (select premio_retirado_at is not null from public.referral_invites where id = prova.convite_de(212))
            and not exists (select 1 from jsonb_array_elements(:'f'::jsonb -> 'a_retirar') a
                             where a ->> 'pedido_id' = 'K-212'),
  'o convite continua "pago" (não volta a pagar), fica marcado como retirado e sai da lista');
select prova.como(99, $$select public.admin_convite_retirar_premio(prova.convite_de(212), 'outra vez')::text$$) as r \gset
select prova.ok((:'r'::jsonb ->> 'motivo') = 'ja_retirado'
            and prova.saldo(210) = :lia_antes - 1000,
  'retirar outra vez não tira mais nada');
select prova.entrega_em('K-212-b', 212, 15, 40.600000, -7.300000, 'Outra Rua, 9, Guarda');
select prova.ok(prova.tok(212) = 1000 and prova.saldo(212) = :amiga_antes - 1000,
  'um pedido novo da amiga 212 não volta a pagar o prémio retirado');
-- o pedido do prémio da 215 é cancelado e a amiga já GASTOU os tokens dela
-- TODOS (a linha inteira usada, sem troco: o caso de gastar o crédito inteiro;
-- o gasto de só uma PARTE, como a produção o faz, está na secção K4)
update public.orders set cancelled_at = now() where id = 'K-215';
update public.bora_tokens set is_used = true, used_at = now()
 where source_order_id = 'referral-inv-' || prova.convite_de(215)::text;
select prova.como(99, $$select public.admin_convite_retirar_premio(prova.convite_de(215), 'pedido cancelado')::text$$) as r \gset
select prova.ok((:'r'::jsonb ->> 'tokens_retirados')::int = 1000 and (:'r'::jsonb ->> 'tokens_ja_gastos')::int = 1000,
  'pedido cancelado com os tokens da amiga já gastos: retira os 1000 da Lia e conta os 1000 gastos para o dono decidir');
select prova.ok((select t -> 'totais' ->> 'retirados' = '2' and (t -> 'totais' ->> 'em_revisao')::int = 0
                   from (select prova.como(99, $$select public.admin_convites_funil(30)::text$$)::jsonb as t) x),
  'o funil conta 2 prémios retirados e 0 em revisão');

\echo '== K4. RETIRAR O PRÉMIO depois de gastar SÓ UMA PARTE, como a produção gasta (2.a ronda do revisor, 06/12/2026)'
-- Em produção gastar parte de um crédito marca a linha INTEIRA como usada e
-- cria uma linha nova com o resto (o "troco"), sem source_order_id. Antes desta
-- correção o retirar contava a linha usada inteira em "gastos" e deixava o
-- troco com quem fez a fraude (1000 gastos lidos, 700 tokens esquecidos).
select prova.ok(md5(pg_get_functiondef('public.consumir_tokens_do_pedido(text)'::regprocedure)) = '78ebd120f60689b965d096de303bb128'
            and md5(pg_get_functiondef('public.consume_tokens(uuid,integer)'::regprocedure)) = 'e60c0f252ad4cf5b1410a5825e18a69a'
            and md5(pg_get_functiondef('public.devolver_tokens_do_pedido(text,text)'::regprocedure)) = '3ecb65b171841390818e81c79f0a8d89'
            and md5(pg_get_functiondef('public.get_user_tokens(uuid)'::regprocedure)) = '90b4588af6b5486860bea576d42ed723',
  'consumir_tokens_do_pedido, consume_tokens, devolver_tokens_do_pedido e get_user_tokens: iguais às de produção (md5, SELECT de 06/12/2026)');
select prova.def('referral_revisao_acima_de', '0');
-- um pedido (ainda por entregar) que usa tokens no valor de p_cent cêntimos
-- (50 cêntimos por 100 tokens: 150 cêntimos = 300 tokens), gasto pelo servidor
create function prova.gasta_no_pedido(p_id text, n int, p_cent int) returns jsonb
language plpgsql as $$
begin
  insert into public.orders (id, user_id, status, payment_method, payment_status, is_test_order,
                             customer_total, tokens_applied_value_cents)
  values (p_id, prova.u(n), 'created', 'card', 'paid', false, 20, p_cent);
  return public.consumir_tokens_do_pedido(p_id);
end $$;
grant execute on function prova.gasta_no_pedido(text, int, int) to anon, authenticated;
-- 220 = Rui (convida) · 221 e 222 = amigas do Rui · 223 = cliente sem convite
select prova.pessoa(220, 'Rui Resto', '918000220');
select prova.pessoa(221, 'Amiga 221', '918000221');
select prova.pessoa(222, 'Amiga 222', '918000222');
insert into public.referral_codes (user_id, code) values (prova.u(220), 'BORA-KOR-0004');
select prova.ok(prova.regista(221, 'BORA-KOR-0004', 'aparelho-kor-0221') = 'true/-'
            and prova.regista(222, 'BORA-KOR-0004', 'aparelho-kor-0222') = 'true/-',
  'as amigas 221 e 222 registam-se com o código do Rui');
select prova.entrega_em('K-221', 221, 20, 40.611000, -7.211000, 'Rua A, 1, Guarda');
select prova.ok(prova.conv(221) = 'first_order_done/pago/-' and prova.saldo(221) = 1000 and prova.saldo(220) = 1000,
  'o 1.o pedido da 221 paga 1000 à amiga e 1000 ao Rui');
-- a amiga gasta 300 num pedido (servidor) e o Rui gasta 400 pela app antiga (consume_tokens)
select (prova.gasta_no_pedido('K-221-g', 221, 150) ->> 'tokens') as g \gset
select prova.como(220, format('select public.consume_tokens(%L::uuid, 400)::text', prova.u(220))) as c \gset
select prova.ok(:'g' = '300' and :'c' = 'true'
            and prova.saldo(221) = 700 and prova.saldo(220) = 600,
  'a amiga gasta 300 (fica com 700) e o Rui gasta 400 (fica com 600), como a produção gasta');
select prova.ok((select count(*) from public.bora_tokens
                  where user_id in (prova.u(220), prova.u(221)) and source_order_id is null and not is_used) = 2
            and (select bool_and(is_used) from public.bora_tokens
                  where source_order_id in ('referral-ref-' || prova.convite_de(221)::text,
                                            'referral-inv-' || prova.convite_de(221)::text)),
  'as duas linhas do prémio ficam marcadas usadas por inteiro e o resto vai para linhas novas sem source_order_id');
update public.orders set refund_status = 'refunded', refunded_at = now() where id = 'K-221';
select prova.como(99, $$select public.admin_convite_retirar_premio(prova.convite_de(221), 'pedido reembolsado')::text$$) as r \gset
\echo :r
select prova.ok((:'r'::jsonb ->> 'tokens_retirados')::int = 1300
            and (:'r'::jsonb ->> 'tokens_ja_gastos')::int = 700
            and (:'r'::jsonb ->> 'tokens_premio')::int = 2000
            and (:'r'::jsonb ->> 'tokens_expirados')::int = 0,
  'retirar: saem os 1300 que sobravam (700 da amiga + 600 do Rui) e o admin lê 700 gastos, não 2000');
select prova.ok(prova.saldo(221) = 0 and prova.saldo(220) = 0,
  'depois de retirar a amiga fica com 0 (antes ficava com 700 = 3,50 euros) e o Rui com 0');
select prova.ok((select count(*) from public.admin_audit_log
                  where action = 'tokens_revoke' and details ->> 'reason' = 'convite ' || prova.convite_de(221)::text || ': pedido reembolsado') = 2,
  'o resto saiu pela função oficial admin_revoke_token_grant (2 linhas "tokens_revoke" na auditoria)');

-- 222: o resto parte-se mais de uma vez e um pedido que gastou o prémio é cancelado (devolução)
select prova.entrega_em('K-222', 222, 20, 40.622000, -7.222000, 'Rua B, 2, Guarda');
select prova.ok(prova.conv(222) = 'first_order_done/pago/-' and prova.saldo(222) = 1000 and prova.saldo(220) = 1000,
  'o 1.o pedido da 222 paga 1000 à amiga e 1000 ao Rui');
select prova.ok((prova.gasta_no_pedido('K-222-g1', 222, 150) ->> 'tokens')::int = 300
            and (prova.gasta_no_pedido('K-222-g2', 222, 100) ->> 'tokens')::int = 200
            and prova.saldo(222) = 500,
  'a amiga gasta 300 e depois 200 (o troco parte-se duas vezes: fica com 500)');
update public.orders set status = 'cancelled', cancelled_at = now() where id = 'K-222-g1';
select prova.ok((public.devolver_tokens_do_pedido('K-222-g1', 'cancelado') ->> 'tokens')::int = 300
            and prova.saldo(222) = 800,
  'o pedido dos 300 é cancelado e a produção devolve-os numa linha nova (fica com 800)');
-- tokens que NÃO são do prémio (check-in) não se tocam
select public.add_tokens(prova.u(222), 'client', 55, 'checkin-k4-222') is not null as checkin \gset
select prova.ok(:'checkin'::boolean and prova.saldo(222) = 855, 'a amiga tem também 55 tokens do check-in (fora do prémio)');
update public.orders set cancelled_at = now() where id = 'K-222';
select prova.como(99, $$select public.admin_convite_retirar_premio(prova.convite_de(222), 'pedido cancelado')::text$$) as r \gset
\echo :r
select prova.ok((:'r'::jsonb ->> 'tokens_retirados')::int = 1800
            and (:'r'::jsonb ->> 'tokens_ja_gastos')::int = 200,
  'retirar: saem 1800 (500 do troco + 300 devolvidos da amiga + 1000 do Rui); gasto mesmo só os 200 do pedido que ficou');
select prova.ok(prova.saldo(222) = 55 and prova.saldo(220) = 0
            and exists (select 1 from public.bora_tokens where source_order_id = 'checkin-k4-222' and not is_used),
  'a amiga fica só com os 55 do check-in (nem um token a mais saiu) e o Rui com 0');
select prova.ok((select premio_retirado_detalhe ->> 'tokens_retirados' from public.referral_invites
                  where id = prova.convite_de(222)) = '1800',
  'o que foi retirado fica escrito no convite, com o valor certo');

\echo ''
\echo 'FIM (correções): todas as afirmações passaram'

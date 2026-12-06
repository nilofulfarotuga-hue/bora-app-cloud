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
select prova.ok((:'r'::jsonb ->> 'tokens_retirados')::int = 2000 and (:'r'::jsonb ->> 'tokens_gastos')::int = 0
            and (:'r'::jsonb ->> 'tokens_por_rever')::int = 0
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
select prova.ok((:'r'::jsonb ->> 'estado') = 'nada_a_retirar' and (:'r'::jsonb ->> 'tokens_retirados_agora')::int = 0
            and (:'r'::jsonb ->> 'tokens_retirados')::int = 2000
            and prova.saldo(210) = :lia_antes - 1000
            and (select count(*) from public.admin_audit_log where action = 'convite_retirar_premio') = 1,
  'retirar outra vez não tira mais nada (nada a retirar, sem nova retirada escrita)');
select prova.entrega_em('K-212-b', 212, 15, 40.600000, -7.300000, 'Outra Rua, 9, Guarda');
select prova.ok(prova.tok(212) = 1000 and prova.saldo(212) = :amiga_antes - 1000,
  'um pedido novo da amiga 212 não volta a pagar o prémio retirado');
-- o pedido do prémio da 215 é cancelado e a linha do prémio da amiga está
-- usada SEM registo em pedido_tokens_gastos (como um gasto da app antiga):
-- não há ligação certa, por isso conta como POR REVER, nunca como gasto (3.a
-- ronda do revisor); o gasto com registo está nas secções K4 e K5
update public.orders set cancelled_at = now() where id = 'K-215';
update public.bora_tokens set is_used = true, used_at = now()
 where source_order_id = 'referral-inv-' || prova.convite_de(215)::text;
select prova.como(99, $$select public.admin_convite_retirar_premio(prova.convite_de(215), 'pedido cancelado')::text$$) as r \gset
select prova.ok((:'r'::jsonb ->> 'tokens_retirados')::int = 1000 and (:'r'::jsonb ->> 'tokens_gastos')::int = 0
            and (:'r'::jsonb ->> 'tokens_por_rever')::int = 1000
            and jsonb_array_length(:'r'::jsonb -> 'por_rever') = 1,
  'pedido cancelado com a linha da amiga usada sem registo: retira os 1000 da Lia e põe os 1000 da amiga POR REVER (lista para o painel)');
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
select prova.ok((:'r'::jsonb ->> 'tokens_retirados')::int = 700
            and (:'r'::jsonb ->> 'tokens_gastos')::int = 300
            and (:'r'::jsonb ->> 'tokens_por_rever')::int = 1000
            and (:'r'::jsonb ->> 'tokens_premio')::int = 2000
            and (:'r'::jsonb ->> 'tokens_expirados')::int = 0,
  'retirar: saem os 700 da amiga (troco com registo do gasto); os 1000 do Rui, gastos pela app antiga SEM registo, ficam POR REVER (nem gastos nem retirados)');
select prova.ok(prova.saldo(221) = 0 and prova.saldo(220) = 600,
  'depois de retirar a amiga fica com 0 e o troco do Rui (600, sem ligação certa ao prémio) não sai sozinho');
select prova.ok((select count(*) from public.admin_audit_log
                  where action = 'tokens_revoke' and details ->> 'reason' = 'convite ' || prova.convite_de(221)::text || ': pedido reembolsado') = 1,
  'o resto saiu pela função oficial admin_revoke_token_grant (1 linha "tokens_revoke" na auditoria)');

-- 222: o resto parte-se mais de uma vez e um pedido que gastou o prémio é cancelado (devolução)
select prova.entrega_em('K-222', 222, 20, 40.622000, -7.222000, 'Rua B, 2, Guarda');
select prova.ok(prova.conv(222) = 'first_order_done/pago/-' and prova.saldo(222) = 1000 and prova.saldo(220) = 1600,
  'o 1.o pedido da 222 paga 1000 à amiga e 1000 ao Rui (que tem ainda os 600 por rever do 1.o convite)');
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
            and (:'r'::jsonb ->> 'tokens_gastos')::int = 200
            and (:'r'::jsonb ->> 'tokens_devolucao_possivel')::int = 200
            and (:'r'::jsonb ->> 'tokens_por_rever')::int = 0,
  'retirar: saem 1800 (500 do troco + 300 devolvidos da amiga + 1000 do Rui); gastos 200 num pedido ainda por fechar (devolução possível)');
select prova.ok(prova.saldo(222) = 55 and prova.saldo(220) = 600
            and exists (select 1 from public.bora_tokens where source_order_id = 'checkin-k4-222' and not is_used),
  'a amiga fica só com os 55 do check-in (nem um token a mais saiu) e o Rui só com os 600 por rever do outro convite');
select prova.ok((select premio_retirado_detalhe ->> 'tokens_retirados' from public.referral_invites
                  where id = prova.convite_de(222)) = '1800',
  'o que foi retirado fica escrito no convite, com o valor certo');

\echo '== K5. RETIRAR SÓ POR LIGAÇÃO CERTA (3.a ronda do revisor de dinheiro, 06/12/2026)'
-- O revisor reproduziu dois casos contra a versão anterior:
--   1. tirava tokens ALHEIOS: em produção o gatilho dos tokens do pedido e o do
--      prémio correm no MESMO UPDATE para 'delivered' (mesmo created_at e
--      expires_at); com o gasto da app antiga (sem registo) o troco da linha do
--      PEDIDO era lido como se fosse do prémio;
--   2. uma devolução DEPOIS de retirar ficava com a pessoa (selo "ja_retirado").
-- Aqui não se cria gatilho nenhum (a tranca recusa CREATE TRIGGER): a entrega e
-- o add_tokens do pedido correm na MESMA transação, como em produção.
create function prova.entrega_com_tokens(p_id text, n int, p_tokens int,
                                         p_lat numeric, p_lng numeric, p_mor text) returns void
language plpgsql as $$
begin
  perform prova.entrega_em(p_id, n, 20, p_lat, p_lng, p_mor);
  perform public.add_tokens(prova.u(n), 'client', p_tokens, p_id);   -- os tokens do pedido, no mesmo instante
end $$;
-- está na lista "a retirar" do funil do admin?
create function prova.na_lista(p_pedido text) returns boolean language sql as $$
  select exists (select 1 from jsonb_array_elements(
                   prova.como(99, 'select public.admin_convites_funil(30)::text')::jsonb -> 'a_retirar') a
                  where a ->> 'pedido_id' = p_pedido)
$$;
-- a conta fecha: prémio = por usar + retirados + gastos + por rever + expirados
create function prova.conta_fecha(r jsonb) returns boolean language sql as $$
  select (r ->> 'tokens_premio')::int = (r ->> 'tokens_por_usar')::int + (r ->> 'tokens_retirados')::int
           + (r ->> 'tokens_gastos')::int + (r ->> 'tokens_por_rever')::int + (r ->> 'tokens_expirados')::int
$$;
grant execute on all functions in schema prova to anon, authenticated;

-- 230 = Ana (convida) · 231 = Bia (caso 1) · 232 = Dora (caso 2) · 233 = Eva (caso C) · 234 = Fábio (caso 1, servidor)
select prova.pessoa(230, 'Ana Convida', '918000230');
select prova.pessoa(n, 'Amiga ' || n, '918000' || n) from generate_series(231, 234) n;
insert into public.referral_codes (user_id, code) values (prova.u(230), 'BORA-KOR-0005');
select prova.ok(bool_and(prova.regista(n, 'BORA-KOR-0005', 'aparelho-kor-0' || n) = 'true/-'),
  'Bia, Dora, Eva e Fábio registam-se com o código da Ana')
  from generate_series(231, 234) n;

\echo '-- K5 caso 1: prémio e tokens do pedido no mesmo instante, gasto pela app antiga (sem registo)'
select prova.entrega_com_tokens('K-231', 231, 60, 40.631000, -7.231000, 'Rua C, 1, Guarda');
select prova.ok(prova.conv(231) = 'first_order_done/pago/-' and prova.saldo(231) = 1060
            and (select count(distinct (created_at, expires_at)) from public.bora_tokens
                  where user_id = prova.u(231) and source_order_id in ('K-231', 'referral-inv-' || prova.convite_de(231)::text)) = 1,
  'a Bia tem 1000 do prémio + 60 do pedido, as duas linhas com o MESMO created_at e expires_at (como em produção)');
select prova.como(231, format('select public.consume_tokens(%L::uuid, 20)::text', prova.u(231))) as c1 \gset
select prova.como(231, format('select public.consume_tokens(%L::uuid, 1010)::text', prova.u(231))) as c2 \gset
select prova.ok(:'c1' = 'true' and :'c2' = 'true' and prova.saldo(231) = 30
            and not exists (select 1 from public.pedido_tokens_gastos where user_id = prova.u(231)),
  'a Bia gasta 20 e depois 1010 pela app antiga (consume_tokens, sem registo): fica com 30');
update public.orders set refund_status = 'refunded', refunded_at = now() where id = 'K-231';
select prova.como(99, $$select public.admin_convite_retirar_premio(prova.convite_de(231), 'pedido reembolsado')::text$$) as r \gset
\echo :r
select prova.ok((:'r'::jsonb ->> 'tokens_retirados')::int = 1000 and (:'r'::jsonb ->> 'tokens_gastos')::int = 0
            and (:'r'::jsonb ->> 'tokens_por_rever')::int = 1000 and prova.conta_fecha(:'r'::jsonb)
            and jsonb_array_length(:'r'::jsonb -> 'por_rever') = 1
            and (:'r'::jsonb -> 'por_rever' -> 0 ->> 'user_id')::uuid = prova.u(231),
  'caso 1: retira só os 1000 da Ana; os 1000 da Bia gastos sem registo ficam POR REVER (1 linha na lista), nem gastos nem retirados');
select prova.ok(prova.saldo(231) = 30,
  'caso 1: a Bia continua com os 30 (a versão anterior tirava 1030, 30 deles alheios)');

\echo '-- K5 caso 1 pelo servidor (com registo): o troco certo sai, o alheio fica'
select prova.entrega_com_tokens('K-234', 234, 60, 40.634000, -7.234000, 'Rua F, 4, Guarda');
select prova.ok((prova.gasta_no_pedido('K-234-g1', 234, 10) ->> 'tokens')::int = 20
            and (prova.gasta_no_pedido('K-234-g2', 234, 505) ->> 'tokens')::int = 1010
            and prova.saldo(234) = 30,
  'o Fábio (1000 do prémio + 60 do pedido, mesmo instante) gasta 20 e depois 1010 pelo servidor: fica com 30');
update public.orders set refund_status = 'refunded', refunded_at = now() where id = 'K-234';
select prova.saldo(234) as fabio_antes \gset
select prova.como(99, $$select public.admin_convite_retirar_premio(prova.convite_de(234), 'pedido reembolsado')::text$$) as r \gset
\echo :r
select prova.ok((:'r'::jsonb ->> 'tokens_por_rever')::int = 0 and prova.conta_fecha(:'r'::jsonb)
            and (:'r'::jsonb ->> 'tokens_retirados')::int - 1000 + (:'r'::jsonb ->> 'tokens_gastos')::int = 1000
            and prova.saldo(234) = :fabio_antes - ((:'r'::jsonb ->> 'tokens_retirados')::int - 1000),
  'caso 1 (servidor): do Fábio sai só o que é do prémio (retirados + gastos = 1000, qualquer que seja a linha que o servidor gastou primeiro), nada por rever');

\echo '-- K5 caso 2: devolução DEPOIS de retirar'
select prova.entrega_em('K-232', 232, 20, 40.632000, -7.232000, 'Rua D, 2, Guarda');
select prova.ok(prova.conv(232) = 'first_order_done/pago/-' and prova.saldo(232) = 1000, 'a Dora recebe os 1000 do prémio');
select prova.ok((prova.gasta_no_pedido('K-232-g', 232, 500) ->> 'tokens')::int = 1000 and prova.saldo(232) = 0,
  'a Dora gasta os 1000 num pedido ainda em curso');
update public.orders set cancelled_at = now() where id = 'K-232';
select prova.como(99, $$select public.admin_convite_retirar_premio(prova.convite_de(232), 'pedido cancelado')::text$$) as r \gset
\echo :r
select prova.ok((:'r'::jsonb ->> 'tokens_retirados_agora')::int = 1000 and (:'r'::jsonb ->> 'tokens_gastos')::int = 1000
            and (:'r'::jsonb ->> 'tokens_devolucao_possivel')::int = 1000 and prova.conta_fecha(:'r'::jsonb),
  'caso 2, 1.a retirada: sai o da Ana; os 1000 da Dora estão gastos num pedido por fechar (devolução possível)');
select prova.ok(prova.na_lista('K-232'),
  'caso 2: retirado, mas continua na lista "a retirar" (há um pedido por fechar que gastou o prémio)');
update public.orders set status = 'cancelled', cancelled_at = now() where id = 'K-232-g';
select prova.ok((public.devolver_tokens_do_pedido('K-232-g', 'cancelado') ->> 'tokens')::int = 1000 and prova.saldo(232) = 1000,
  'caso 2: o pedido é cancelado e a produção devolve os 1000 à Dora numa linha nova');
select prova.ok(prova.na_lista('K-232'), 'caso 2: o convite está na lista "a retirar" (linhas novas por usar)');
select prova.como(99, $$select public.admin_convite_retirar_premio(prova.convite_de(232), 'devolvido depois')::text$$) as r \gset
\echo :r
select prova.ok((:'r'::jsonb ->> 'estado') = 'retirado' and (:'r'::jsonb ->> 'tokens_retirados_agora')::int = 1000
            and (:'r'::jsonb ->> 'tokens_retirados')::int = 2000 and (:'r'::jsonb ->> 'tokens_gastos')::int = 0
            and prova.conta_fecha(:'r'::jsonb) and prova.saldo(232) = 0,
  'caso 2, 2.a retirada: sai a devolução (a Dora fica com 0; antes ficava com 1000 = 5 euros), 2000 retirados no total');
select prova.na_lista('K-232') as nl \gset
select prova.ok(not :'nl'::boolean
            and jsonb_array_length((select premio_retirado_detalhe -> 'historico' from public.referral_invites
                                     where id = prova.convite_de(232))) = 2,
  'caso 2: sai da lista e o histórico guarda as duas retiradas');
select prova.como(99, $$select public.admin_convite_retirar_premio(prova.convite_de(232), 'outra vez')::text$$) as r \gset
select prova.ok((:'r'::jsonb ->> 'estado') = 'nada_a_retirar' and (:'r'::jsonb ->> 'tokens_retirados')::int = 2000
            and jsonb_array_length((select premio_retirado_detalhe -> 'historico' from public.referral_invites
                                     where id = prova.convite_de(232))) = 2,
  'caso 2: uma 3.a chamada não tira nada nem escreve outra retirada (idempotente)');

\echo '-- K5 caso C: gastos parciais com devolução, troco de uma devolução e check-in à parte'
select prova.entrega_em('K-233', 233, 20, 40.633000, -7.233000, 'Rua E, 3, Guarda');
select public.add_tokens(prova.u(233), 'client', 55, 'checkin-k5-233') is not null as checkin \gset
select prova.ok(:'checkin'::boolean and prova.saldo(233) = 1055, 'a Eva tem 1000 do prémio + 55 do check-in');
select prova.ok((prova.gasta_no_pedido('K-233-g1', 233, 150) ->> 'tokens')::int = 300
            and (prova.gasta_no_pedido('K-233-g2', 233, 100) ->> 'tokens')::int = 200
            and prova.saldo(233) = 555,
  'a Eva gasta 300 e 200 (fica com 500 de troco + 55)');
update public.orders set status = 'cancelled', cancelled_at = now() where id = 'K-233-g1';
select prova.ok((public.devolver_tokens_do_pedido('K-233-g1', 'cancelado') ->> 'tokens')::int = 300 and prova.saldo(233) = 855,
  'o pedido dos 300 é cancelado e devolvido (855)');
select prova.ok((prova.gasta_no_pedido('K-233-g3', 233, 350) ->> 'tokens')::int = 700 and prova.saldo(233) = 155,
  'a Eva gasta 700 (o troco de 500 e 200 da devolução: fica um troco de 100 + 55)');
update public.orders set status = 'delivered', delivered_at = now() where id = 'K-233-g3';
update public.orders set refund_status = 'refunded', refunded_at = now() where id = 'K-233';
select prova.como(99, $$select public.admin_convite_retirar_premio(prova.convite_de(233), 'pedido reembolsado')::text$$) as r \gset
\echo :r
select prova.ok((:'r'::jsonb ->> 'tokens_retirados')::int = 1100 and (:'r'::jsonb ->> 'tokens_gastos')::int = 900
            and (:'r'::jsonb ->> 'tokens_devolucao_possivel')::int = 200 and (:'r'::jsonb ->> 'tokens_por_rever')::int = 0
            and prova.conta_fecha(:'r'::jsonb) and prova.saldo(233) = 55,
  'caso C: saem 1000 da Ana + 100 de troco da Eva; 900 gastos (700 entregues + 200 num pedido por fechar); a Eva fica com os 55 do check-in');
select prova.ok(prova.na_lista('K-233'), 'caso C: continua na lista (200 gastos num pedido por fechar)');
update public.orders set status = 'cancelled', cancelled_at = now() where id = 'K-233-g2';
select prova.ok((public.devolver_tokens_do_pedido('K-233-g2', 'cancelado') ->> 'tokens')::int = 200 and prova.saldo(233) = 255,
  'caso C: o pedido dos 200 é cancelado e devolvido (255)');
select prova.como(99, $$select public.admin_convite_retirar_premio(prova.convite_de(233), 'devolvido depois')::text$$) as r \gset
\echo :r
select prova.na_lista('K-233') as nl \gset
select prova.ok((:'r'::jsonb ->> 'tokens_retirados_agora')::int = 200 and (:'r'::jsonb ->> 'tokens_retirados')::int = 1300
            and (:'r'::jsonb ->> 'tokens_gastos')::int = 700 and prova.conta_fecha(:'r'::jsonb)
            and prova.saldo(233) = 55 and not :'nl'::boolean
            and exists (select 1 from public.bora_tokens where source_order_id = 'checkin-k5-233' and not is_used),
  'caso C: a 2.a retirada tira os 200 devolvidos; a Eva fica com os 55 do check-in intactos e o convite sai da lista');
select prova.ok(not exists (select 1 from public.admin_audit_log a
                             join public.bora_tokens t on t.id = (a.details ->> 'token_id')::uuid
                            where a.action = 'tokens_revoke' and t.source_order_id in ('K-231', 'K-234', 'checkin-k5-233')),
  'nenhuma linha de tokens de pedido nem de check-in foi retirada');
select prova.ok(prova.como(233, $$select public._convite_premio_contas(prova.convite_de(233))::text$$) like 'ERRO 42501%'
            and prova.como(0, $$select count(*)::text from public._convite_premio_linhas(prova.convite_de(233))$$) like 'ERRO 42501%',
  'as contas do prémio não se chamam de fora (cliente e anónimo: 42501)');

\echo ''
\echo 'FIM (correções): todas as afirmações passaram'

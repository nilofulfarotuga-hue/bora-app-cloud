-- (Cópia adaptada a 06/12/2026 para a versão SEM APAGAR NADA do B14: o crédito do cartão
--  passa pela função NOVA wallet_credit_gift_card, linha do tipo 'adjustment' com a chave
--  'gift_card:<id>'. A wallet_credit_generic e a restrição dos tipos ficam como em produção.)
-- B14 · casos ACRESCENTADOS pelo revisor de dinheiro (05/12/2026).
-- Corre depois de prova_b14.sql, na mesma base descartável (usa prova.ok,
-- prova.entra e prova.estado de lá). Cada linha "OK ..." é uma afirmação
-- verificada; a primeira que falhar pára tudo com erro.
--   R1 conta de demonstração não compra nem resgata (is_demo_user, a função oficial)
--   R2 fronteiras do valor: exatamente 5,00 € e exatamente 150,00 €
--   R3 fronteira do teto do dia: igual ao teto passa, 1 cêntimo acima não;
--      cartão por pagar conta, cancelado liberta; janela de 24 h ao minuto; teto 0
--   R4 fronteira do limite por conta (24 h ao minuto)
--   R5 fronteira da validade: expira "agora" já não resgata; a 1 minuto ainda sim
--   R6 expirado COM reembolso por decidir: não muda de estado, o admin ainda o fecha
--   R7 a carteira já tem a chave do cartão: não credita outra vez e avisa o admin
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
select '== REVISOR: casos acrescentados na revisao de dinheiro';
reset role;

\set r1    '''11000000-0000-0000-0000-000000000001'''
\set r2    '''11000000-0000-0000-0000-000000000002'''
\set r3    '''11000000-0000-0000-0000-000000000003'''
\set r4    '''11000000-0000-0000-0000-000000000004'''
\set r5    '''11000000-0000-0000-0000-000000000005'''
\set r6    '''11000000-0000-0000-0000-000000000006'''
\set demo  '''11000000-0000-0000-0000-00000000000d'''
\set admin '''40000000-0000-0000-0000-000000000004'''

insert into auth.users (id, email, raw_app_meta_data) values
  (:r1, 'r1@x.pt', '{}'), (:r2, 'r2@x.pt', '{}'), (:r3, 'r3@x.pt', '{}'),
  (:r4, 'r4@x.pt', '{}'), (:r5, 'r5@x.pt', '{}'), (:r6, 'r6@x.pt', '{}'),
  (:demo, 'demo.loja@bora.app', '{}');

-- cria um cartão e deixa-o pago (o que a Edge faz depois de ler a Stripe)
create function prova.cartao_pago(p_comprador uuid, p_valor integer, p_pi text) returns jsonb language plpgsql as $$
declare
  c jsonb;
  r jsonb;
begin
  c := public.cartao_presente_criar(p_comprador, p_valor, 'card');
  if (c ->> 'ok')::boolean is not true then raise exception 'criar falhou: %', c; end if;
  perform public.cartao_presente_ligar_pagamento((c ->> 'id')::uuid, p_pi, 'empresa');
  r := public.cartao_presente_marcar_pago((c ->> 'id')::uuid, p_pi, p_valor);
  if r ->> 'estado' is distinct from 'pago' then raise exception 'pagar falhou: %', r; end if;
  return c;
end $$;
-- soma do que conta para o teto do dia (a mesma conta que cartao_presente_criar faz)
create function prova.soma_dia() returns integer language sql as $$
  select coalesce(sum(valor_cents), 0)::int from public.cartoes_presente
   where estado <> 'cancelado' and criado_em > now() - interval '24 hours'
$$;

update public.platform_settings set value = '5000000'::jsonb where key = 'cartao_presente_teto_dia_cents';
update public.platform_settings set value = '3'::jsonb where key = 'cartao_presente_compras_dia';

-- ── R1 · conta de demonstração ───────────────────────────────────────────────
select prova.ok(public.is_demo_user(:demo) and not public.is_demo_user(:r1),
                'R1 base: is_demo_user (cópia de produção) reconhece demo.loja@bora.app e não uma conta normal');
select prova.ok(public.cartao_presente_criar(:demo, 1000, 'card') ->> 'erro' = 'conta_demonstracao',
                'R1 conta de demonstração NÃO compra cartões');
-- ── R2 · fronteiras do valor (o 1.º cartão é de exatamente 5,00 €) ───────────
select prova.cartao_pago(:r1, 500, 'pi_rev_1') as k1 \gset
select (:'k1'::jsonb ->> 'id') as kid1, (:'k1'::jsonb ->> 'codigo') as kcod1 \gset
select prova.ok((select valor_cents = 500 and estado = 'pago' from public.cartoes_presente where id = :'kid1'::uuid),
                'R2 exatamente 5,00 € (o mínimo): aceite');
select prova.ok((public.cartao_presente_criar(:r1, 15000, 'mbway') ->> 'ok')::boolean,
                'R2 exatamente 150,00 € (o máximo): aceite');
select prova.ok(public.cartao_presente_criar(:r1, 0, 'card') ->> 'erro' = 'valor_invalido'
            and public.cartao_presente_criar(:r1, -500, 'card') ->> 'erro' = 'valor_invalido'
            and public.cartao_presente_criar(:r1, null, 'card') ->> 'erro' = 'valor_invalido',
                'R2 valor 0, negativo ou vazio: recusado');
-- R1 (continua): a conta de demonstração com um código CERTO de um cartão pago
select prova.entra('authenticated', :demo);
select prova.ok(public.cartao_presente_resgatar(:'kcod1') ->> 'erro' = 'conta_demonstracao',
                'R1 conta de demonstração NÃO resgata (nem com o código certo de um cartão pago)');
reset role;
select prova.ok(not exists (select 1 from public.wallet_transactions where user_id = :demo)
            and not exists (select 1 from public.client_wallets where user_id = :demo and free_balance_cents <> 0)
            and (select estado = 'pago' and resgatado_por is null from public.cartoes_presente where id = :'kid1'::uuid),
                'R1 a carteira da conta de demonstração ficou a zero e o cartão continua por resgatar');

-- ── R3 · fronteira do teto do dia ────────────────────────────────────────────
update public.platform_settings set value = to_jsonb(prova.soma_dia() + 1500) where key = 'cartao_presente_teto_dia_cents';
select prova.ok(public.cartao_presente_criar(:r2, 1501, 'card') ->> 'erro' = 'limite_global',
                'R3 faltam 15,00 € para o teto: um cartão de 15,01 € (1 cêntimo acima) é recusado');
select public.cartao_presente_criar(:r2, 1500, 'card') as k2 \gset
select (:'k2'::jsonb ->> 'id') as kid2 \gset
select prova.ok((:'k2'::jsonb ->> 'ok')::boolean
            and prova.soma_dia() = (select (value #>> '{}')::int from public.platform_settings where key = 'cartao_presente_teto_dia_cents'),
                'R3 um cartão de 15,00 € passa: a soma do dia fica IGUAL ao teto (nem um cêntimo acima)');
select prova.ok(public.cartao_presente_criar(:r3, 500, 'card') ->> 'erro' = 'limite_global',
                'R3 teto cheio: nem o cartão mínimo (5,00 €) passa');
select prova.ok((select estado = 'por_pagar' from public.cartoes_presente where id = :'kid2'::uuid),
                'R3 (o cartão que encheu o teto ainda está POR PAGAR: por pagar também conta)');
select prova.ok((public.cartao_presente_marcar_cancelado(:'kid2'::uuid, 'prova do revisor') ->> 'ok')::boolean,
                'R3 esse cartão é cancelado...');
select public.cartao_presente_criar(:r3, 1500, 'card') as k3 \gset
select (:'k3'::jsonb ->> 'id') as kid3 \gset
select prova.ok((:'k3'::jsonb ->> 'ok')::boolean, 'R3 ...e o cancelado liberta o teto: outro de 15,00 € já passa');
update public.cartoes_presente set criado_em = now() - interval '23 hours 59 minutes' where id = :'kid3'::uuid;
select prova.ok(public.cartao_presente_criar(:r4, 500, 'card') ->> 'erro' = 'limite_global',
                'R3 janela de 24 h: um cartão de há 23 h 59 min ainda conta para o teto');
update public.cartoes_presente set criado_em = now() - interval '24 hours 1 minute' where id = :'kid3'::uuid;
select prova.ok((public.cartao_presente_criar(:r4, 1500, 'card') ->> 'ok')::boolean
            and public.cartao_presente_criar(:r4, 500, 'card') ->> 'erro' = 'limite_global',
                'R3 de há 24 h 01 min já não conta: cabem outra vez 15,00 €, e nem mais 5,00 €');
update public.platform_settings set value = '0'::jsonb where key = 'cartao_presente_teto_dia_cents';
select prova.ok(public.cartao_presente_criar(:r6, 500, 'card') ->> 'erro' = 'limite_global',
                'R3 teto do dia a 0: não se vende nada');
update public.platform_settings set value = '-100'::jsonb where key = 'cartao_presente_teto_dia_cents';
select prova.ok(public.cartao_presente_criar(:r6, 500, 'card') ->> 'erro' = 'limite_global',
                'R3 teto do dia negativo (erro de quem configura): vale 0, não se vende nada');

-- ── R4 · fronteira do limite por conta ───────────────────────────────────────
update public.platform_settings set value = '5000000'::jsonb where key = 'cartao_presente_teto_dia_cents';
-- (definição ilegível, erro de quem configura: vale o valor de recurso, 3 por conta)
update public.platform_settings set value = '"abc"'::jsonb where key = 'cartao_presente_compras_dia';
set client_min_messages = error;
select prova.ok((public.cartao_presente_criar(:r6, 15000, 'card') ->> 'ok')::boolean
            and (public.cartao_presente_criar(:r6, 15000, 'card') ->> 'ok')::boolean
            and (public.cartao_presente_criar(:r6, 15000, 'card') ->> 'ok')::boolean,
                'R4 uma conta compra 3 cartões de 150,00 € (450,00 €)');
select prova.ok(public.cartao_presente_criar(:r6, 500, 'card') ->> 'erro' = 'limite_diario',
                'R4 o 4.º em 24 h é recusado, mesmo com a definição ilegível (vale o recurso: 3)');
reset client_min_messages;
update public.platform_settings set value = '3'::jsonb where key = 'cartao_presente_compras_dia';
update public.cartoes_presente set criado_em = now() - interval '23 hours 59 minutes'
 where id = (select id from public.cartoes_presente where comprador_id = :r6 order by criado_em, id limit 1);
select prova.ok(public.cartao_presente_criar(:r6, 500, 'card') ->> 'erro' = 'limite_diario',
                'R4 com o mais antigo a 23 h 59 min: continua recusado');
update public.cartoes_presente set criado_em = now() - interval '24 hours 1 minute'
 where id = (select id from public.cartoes_presente where comprador_id = :r6 order by criado_em, id limit 1);
select prova.ok((public.cartao_presente_criar(:r6, 500, 'card') ->> 'ok')::boolean,
                'R4 com o mais antigo a 24 h 01 min: já pode comprar outro');

-- ── R5 · fronteira da validade ───────────────────────────────────────────────
update public.platform_settings set value = '50'::jsonb where key = 'cartao_presente_compras_dia';
select prova.cartao_pago(:r5, 700, 'pi_rev_5') as k5 \gset
select (:'k5'::jsonb ->> 'id') as kid5, (:'k5'::jsonb ->> 'codigo') as kcod5 \gset
update public.cartoes_presente set expira_em = now() where id = :'kid5'::uuid;
select prova.entra('authenticated', :r2);
select prova.ok(public.cartao_presente_resgatar(:'kcod5') ->> 'erro' = 'expirado',
                'R5 cartão que expira "agora mesmo": já não se resgata');
reset role;
select prova.ok(not exists (select 1 from public.wallet_transactions where user_id = :r2), 'R5 e a carteira não mexeu');
select prova.cartao_pago(:r5, 700, 'pi_rev_6') as k6 \gset
select (:'k6'::jsonb ->> 'id') as kid6, (:'k6'::jsonb ->> 'codigo') as kcod6 \gset
update public.cartoes_presente set expira_em = now() + interval '1 minute' where id = :'kid6'::uuid;
select prova.entra('authenticated', :r2);
select prova.ok((public.cartao_presente_resgatar(:'kcod6') ->> 'ok')::boolean,
                'R5 a 1 minuto de expirar: ainda se resgata');
reset role;
select prova.ok((select free_balance_cents = 700 from public.client_wallets where user_id = :r2)
            and (select count(*) = 1 and sum(amount_cents) = 700 from public.wallet_transactions where user_id = :r2),
                'R5 SELECT na carteira: 700, UMA linha');

-- ── R6 · expirado com reembolso por decidir ──────────────────────────────────
select prova.cartao_pago(:r5, 900, 'pi_rev_7') as k7 \gset
select (:'k7'::jsonb ->> 'id') as kid7, (:'k7'::jsonb ->> 'codigo') as kcod7 \gset
select prova.entra('authenticated', :admin);
select prova.ok((public.admin_cartao_presente_pedir_reembolso(:'kid7'::uuid, 'pedido antes de expirar') ->> 'ok')::boolean,
                'R6 admin pede a devolução de um cartão pago');
reset role;
update public.cartoes_presente set expira_em = now() - interval '1 day' where id = :'kid7'::uuid;
select prova.entra('authenticated', :r2);
select prova.ok(public.cartao_presente_resgatar(:'kcod7') ->> 'erro' = 'expirado', 'R6 passou o prazo: o resgate é recusado');
reset role;
select public.cartao_presente_expirar() \g /dev/null
select prova.ok((select estado = 'pago' and reembolso_pedido_em is not null from public.cartoes_presente where id = :'kid7'::uuid),
                'R6 mas o cartão NÃO muda de estado (nem no resgate nem no cron): a devolução por decidir fica de pé');
select prova.entra('authenticated', :admin);
select prova.ok((public.admin_cartao_presente_fechar_reembolso(:'kid7'::uuid, 're_3REVISOR0001') ->> 'ok')::boolean,
                'R6 e o admin ainda o consegue fechar como devolvido');
reset role;
select prova.ok((select estado = 'reembolsado' from public.cartoes_presente where id = :'kid7'::uuid)
            and not exists (select 1 from public.wallet_transactions where idempotency_key = 'gift_card:' || :'kid7'),
                'R6 fica reembolsado e nunca entrou em carteira nenhuma');

-- ── R7 · a carteira já tem a chave deste cartão ──────────────────────────────
select prova.cartao_pago(:r5, 1100, 'pi_rev_8') as k8 \gset
select (:'k8'::jsonb ->> 'id') as kid8, (:'k8'::jsonb ->> 'codigo') as kcod8 \gset
-- (simulação: uma linha com a chave do cartão aparece na carteira de r3 sem o cartão ter mudado de estado)
select public.wallet_credit_gift_card(:r3, 1100, 'simulação do revisor', 'gift_card:' || :'kid8') \g /dev/null
select prova.entra('authenticated', :r4);
select prova.ok(public.cartao_presente_resgatar(:'kcod8') ->> 'erro' = 'ja_resgatado',
                'R7 a carteira já tem a chave deste cartão: o resgate é recusado');
reset role;
select prova.ok(not exists (select 1 from public.wallet_transactions where user_id = :r4)
            and (select count(*) = 1 from public.wallet_transactions where idempotency_key = 'gift_card:' || :'kid8')
            and (select count(*) = 1 from public.admin_notifications
                  where event_type = 'cartao_presente_por_rever' and entity_id = :'kid8' and severity = 'critical'),
                'R7 nada foi creditado outra vez, e o admin recebeu um aviso crítico');

-- ── contas finais do revisor ─────────────────────────────────────────────────
select prova.ok((select coalesce(sum(amount_cents), 0) from public.wallet_transactions where idempotency_key like 'gift_card:%')
              = (select coalesce(sum(valor_cents), 0) from public.cartoes_presente where estado = 'resgatado') + 1100,
                'CONTAS: o que entrou nas carteiras por cartões = a soma dos cartões resgatados (+ os 11,00 € da simulação R7)');
select prova.ok((select count(*) = count(distinct idempotency_key) from public.wallet_transactions where idempotency_key like 'gift_card:%'),
                'CONTAS: nenhuma chave repetida');
select prova.ok(not exists (select 1 from public.client_wallets w
                             where w.free_balance_cents is distinct from
                                   (select coalesce(sum(t.amount_cents), 0) from public.wallet_transactions t
                                     where t.user_id = w.user_id and t.kind <> all (public.wallet_kinds_fora_do_saldo()))),
                'CONTAS: o saldo de TODAS as carteiras = a soma do seu histórico (o gatilho de produção recalcula no fim)');
select 'B14: PROVA DO REVISOR COMPLETA';

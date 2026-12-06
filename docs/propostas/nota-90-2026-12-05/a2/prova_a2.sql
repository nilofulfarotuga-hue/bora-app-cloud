-- A2 · PROVA no servidor (Postgres 16 local, base descartável).
-- Corre DEPOIS de 00_base_local.sql, de antes_a2.sql e da PROPOSTA aplicada
-- DUAS vezes (ver correr_prova.sh). Cada linha "OK ..." é uma afirmação
-- verificada; a primeira que falhar pára tudo com erro.
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on

-- (o esquema prova e as pessoas 1 e 2 já vêm de antes_a2.sql)
-- Uma chamada que ESCREVE corre primeiro, sozinha (gset guarda a resposta em :r);
-- só depois se confere, noutro comando, para a conferência ver o que ficou escrito.

-- chama uma função como a pessoa n (papel authenticated) ou como anon (n = 0);
-- devolve o resultado em texto, ou "ERRO <sqlstate> <mensagem>"
create function prova.como(n int, p_sql text) returns text language plpgsql as $$
declare v text;
begin
  perform set_config('request.jwt.claim.sub', case when n = 0 then '' else prova.u(n)::text end, true);
  perform set_config('role', case when n = 0 then 'anon' else 'authenticated' end, true);
  execute p_sql into v;
  return v;
exception when others then
  return 'ERRO ' || sqlstate || ' ' || sqlerrm;
end $$;
create function prova.ok(p_cond boolean, p_msg text) returns text language plpgsql as $$
begin
  if p_cond is not true then raise exception 'FALHOU: %', p_msg; end if;
  return 'OK  ' || p_msg;
end $$;
create function prova.conv(n int) returns text language sql as $$
  select coalesce((select status || '/' || coalesce(premio_estado, '-') || '/' || coalesce(premio_motivo, '-')
                     from public.referral_invites where invited_user_id = prova.u(n)
                    order by created_at desc limit 1), 'sem convite')
$$;
create function prova.def(p_key text, p_val text) returns void language sql as $$
  update public.platform_settings set value = p_val::jsonb where key = p_key
$$;
grant execute on all functions in schema prova to anon, authenticated;

-- ── pessoas ─────────────────────────────────────────────────────────────────
-- 10 = Rita (convida) · 11 = André · 12 = Bea · 13 = mesmo telemóvel da Rita
-- 14 = telemóvel de outra conta (15) · 16 = mesmo aparelho da Rita
-- 17, 18, 19 = tetos · 20 = sem telemóvel · 21 = conta antiga
-- 22 = Rui (outro que convida) · 23 = erro forçado · 24 = definição em falta
-- 26 = cliente para o bloco em rollback · 99 = admin
select prova.pessoa(10, 'Rita Santos', '911111111');
select prova.pessoa(11, 'André Lopes', '+351 922 222 222');
select prova.pessoa(12, 'Bea Costa', '933333333');
select prova.pessoa(13, 'Rita Outra', '00351911111111');
select prova.pessoa(14, 'Carlos Dias', '944444444');
select prova.pessoa(15, 'Carlos Antigo', '944 444 444');
select prova.pessoa(16, 'Dora Melo', '955555555');
select prova.pessoa(17, 'Eva Pinto', '966666661');
select prova.pessoa(18, 'Fábio Reis', '966666662');
select prova.pessoa(19, 'Gil Nunes', '966666663');
select prova.pessoa(20, 'Hugo Sem Telemóvel', null);
select prova.pessoa(21, 'Inês Antiga', '966666665');
select prova.pessoa(22, 'Rui Matos', '912222222');
select prova.pessoa(23, 'Joana Erro', '966666667');
select prova.pessoa(24, 'Kiko Falta', '966666668');
select prova.pessoa(99, 'Admin', '910000099');
update auth.users set raw_app_meta_data = '{"role":"admin"}' where id = prova.u(99);
-- códigos fixos para a prova se ler bem
insert into public.referral_codes (user_id, code) values
  (prova.u(10), 'BORA-RIT-0001'), (prova.u(22), 'BORA-RUI-0001');

-- ════════════════════════════════════════════════════════════════════════════
\echo '== 0. o que a PROPOSTA deixou'
select prova.ok((select value = 'false'::jsonb from public.platform_settings where key = 'feature_convite_link'),
  'feature_convite_link nasce DESLIGADO');
select prova.ok((select value::text from public.platform_settings where key = 'referral_max_pagos_mes_por_pessoa') = '20'
            and (select value::text from public.platform_settings where key = 'referral_teto_global_mes_cents') = '0'
            and (select value::text from public.platform_settings where key = 'referral_teto_tokens_por_premio') = '1000',
  'tetos: 20 pagos/mês por pessoa, global sem limite (0), 1000 tokens por prémio');
select prova.ok((select value::text from public.platform_settings where key = 'referral_referrer_reward_cents') = '500'
            and (select value::text from public.platform_settings where key = 'referral_invited_reward_cents') = '500'
            and (select value::text from public.platform_settings where key = 'referral_min_first_order_cents') = '1000',
  'as definições que já existiam não mudaram de valor (500, 500, mínimo 1000)');
select prova.ok((select premio_estado = 'pago' and premio_tokens_referrer = 100 and premio_tokens_invited = 100
                   from public.referral_invites where invited_user_id = prova.u(2)),
  'o convite antigo (pago a 100 + 100 pela função velha) ficou marcado como pago com os tokens que recebeu de facto');
select prova.ok(prova.como(0, 'select public.convite_regras()::text')::jsonb
                  @> '{"ativo": false, "premio_convida_tokens": 1000, "premio_amigo_tokens": 1000, "premio_convida_cents": 500, "premio_amigo_cents": 500, "minimo_cents": 1000, "validade_dias": 30}'::jsonb,
  'convite_regras (aberta a anon): 1000 + 1000 tokens = 5 € + 5 €, mínimo 10 €, validade 30 dias');

\echo '== 1. interruptor desligado'
select prova.ok(prova.como(11, $$select public.convite_aplicar('BORA-RIT-0001', 'aparelho-andre-0001', 'link_web')::text$$)::jsonb
                  = '{"ok": false, "motivo": "desligado"}'::jsonb,
  'desligado: convite_aplicar recusa com o motivo "desligado" (a app usa o caminho antigo)');
select prova.ok(prova.como(0, $$select public.convite_abrir_link('BORA-RIT-0001', 'android')::text$$)::jsonb
                  = '{"ativo": false, "valido": false}'::jsonb
            and (select count(*) from public.link_clicks where origin = 'convite') = 0,
  'desligado: a página pública recebe ativo=false e nenhum clique é contado');

select prova.def('feature_convite_link', 'true');

\echo '== 2. convite -> registo com código -> 1.o pedido entregue -> 1000 + 1000, uma vez'
select prova.como(10, $$select public.convite_meu_estado('aparelho-rita-000001')::text$$) as r \gset
select prova.ok(:'r'::jsonb
                  @> '{"codigo": "BORA-RIT-0001", "amigos_entraram": 0, "tokens_ganhos": 0}'::jsonb
            and (select count(*) from public.referral_aparelhos where user_id = prova.u(10)) = 1,
  'a Rita abre o ecrã Convidar: recebe o código dela e o aparelho fica registado (só a impressão)');
select prova.ok((prova.como(12, $$select public.convite_meu_estado(null)::text$$)::jsonb ->> 'codigo') like 'BORA-BEA-%',
  'quem ainda não tem código recebe um ao abrir o ecrã (pela função oficial de sempre)');
select prova.ok((prova.como(11, $$select public.convite_aplicar(' bora-rit-0001 ', 'aparelho-andre-0001', 'link_web')::text$$)::jsonb ->> 'ok') = 'true',
  'o André cria conta pelo link e o convite fica aplicado (código em minúsculas e com espaços aceita-se)');
select prova.ok(prova.conv(11) = 'signed_up/-/-', 'convite do André: registado, à espera do 1.º pedido');
select prova.ok((select origem = 'link_web' and aparelho_hash is not null and aparelho_hash <> 'aparelho-andre-0001'
                   from public.referral_antifraude a join public.referral_invites i on i.id = a.invite_id
                  where i.invited_user_id = prova.u(11)),
  'fica guardada a origem (link_web) e só a impressão do aparelho, nunca o identificador em claro');

select prova.entrega('P-11-teste', 11, 25, true);
select prova.ok(prova.tok(11) = 0 and prova.tok(10) = 0 and prova.conv(11) = 'signed_up/-/-',
  'pedido de TESTE entregue: não paga');
select prova.entrega('P-11-pequeno', 11, 9.99);
select prova.ok(prova.tok(11) = 0 and prova.tok(10) = 0, 'pedido de 9,99 € (abaixo do mínimo de 10 €): não paga');
select prova.entrega('P-11-naopago', 11, 25, false, 'pending');
select prova.ok(prova.tok(11) = 0 and prova.tok(10) = 0, 'pedido entregue mas não pago: não paga');
insert into public.orders (id, user_id, status, payment_status, customer_total, refund_status, refunded_at)
values ('P-11-reemb', prova.u(11), 'onTheWay', 'paid', 25, 'succeeded', now());
update public.orders set status = 'delivered' where id = 'P-11-reemb';
select prova.ok(prova.tok(11) = 0 and prova.tok(10) = 0, 'pedido reembolsado: não paga');
insert into public.orders (id, user_id, status, payment_status, customer_total) values ('P-11-canc', prova.u(11), 'onTheWay', 'paid', 25);
update public.orders set status = 'cancelled', cancelled_at = now() where id = 'P-11-canc';
select prova.ok(prova.tok(11) = 0 and prova.tok(10) = 0, 'pedido cancelado: não paga');

select prova.entrega('P-11-a', 11, 12.50);
select prova.ok(prova.tok(10) = 1000 and prova.tok(11) = 1000,
  '1.º pedido entregue e pago (12,50 €): a Rita recebe 1000 tokens e o André recebe 1000 tokens');
select prova.ok(prova.conv(11) = 'first_order_done/pago/-'
            and (select premio_tokens_referrer = 1000 and premio_tokens_invited = 1000 and premio_pedido_id = 'P-11-a'
                        and reward_paid_at is not null
                   from public.referral_invites where invited_user_id = prova.u(11)),
  'o convite fica pago, com o pedido e os tokens de cada um');
select prova.ok((select count(*) = 2 and bool_and(expires_at > now() + interval '59 days')
                   from public.bora_tokens where source_order_id like 'referral-%-' ||
                        (select id::text from public.referral_invites where invited_user_id = prova.u(11))),
  'os dois créditos saíram pela add_tokens, com a chave única do convite');
select prova.ok((select invites_sent = 1 and invites_completed = 1 and total_earned_cents = 500
                   from public.referral_codes where user_id = prova.u(10)),
  'contadores da Rita: 1 amigo, 1 primeiro pedido, 5,00 € ganhos');

select prova.entrega('P-11-b', 11, 40);
select prova.ok(prova.tok(10) = 1000 and prova.tok(11) = 1000, '2.º pedido do André: não paga outra vez');
update public.orders set status = 'onTheWay' where id = 'P-11-a';
update public.orders set status = 'delivered' where id = 'P-11-a';
select prova.ok(prova.tok(10) = 1000 and prova.tok(11) = 1000,
  'o mesmo pedido volta a "entregue" (gatilho dispara 2 vezes): não paga outra vez');
select prova.ok((select public._convite_avaliar(id, 'P-11-a') ->> 'motivo' from public.referral_invites where invited_user_id = prova.u(11)) = 'ja_tratado'
            and prova.tok(10) = 1000 and prova.tok(11) = 1000,
  'avaliar à mão o convite já pago: "ja_tratado", nada creditado');

\echo '== 3. recusas no registo'
select prova.ok(prova.como(10, $$select public.convite_aplicar('BORA-RIT-0001', 'aparelho-rita-000001')::text$$)::jsonb
                  = '{"ok": false, "motivo": "proprio_codigo"}'::jsonb,
  'ninguém se convida a si próprio');
select prova.ok(prova.como(11, $$select public.convite_aplicar('BORA-RUI-0001')::text$$)::jsonb
                  = '{"ok": false, "motivo": "ja_tem_convite"}'::jsonb,
  'um convidado só conta uma vez: o André (já pago) não entra com outro código');
select prova.ok(prova.como(12, $$select public.convite_aplicar('BORA-NAO-EXISTE')::text$$)::jsonb
                  = '{"ok": false, "motivo": "codigo_invalido"}'::jsonb
            and prova.como(12, $$select public.convite_aplicar('<script>')::text$$)::jsonb
                  = '{"ok": false, "motivo": "codigo_invalido"}'::jsonb,
  'código que não existe ou sem formato de código: recusado com "codigo_invalido"');
select prova.entrega('P-21-velho', 21, 30);
select prova.ok(prova.como(21, $$select public.convite_aplicar('BORA-RIT-0001')::text$$)::jsonb
                  = '{"ok": false, "motivo": "conta_antiga"}'::jsonb
            and prova.como(21, $$select public.client_register_with_referral('BORA-RIT-0001')::text$$) like 'ERRO % conta_antiga',
  'conta que já tem pedido entregue não é cliente novo: recusada pelos dois caminhos (novo e antigo)');
select prova.ok(prova.como(0, $$select public.convite_aplicar('BORA-RIT-0001')::text$$) like 'ERRO 42501%',
  'sem sessão não se aplica convite (42501)');

\echo '== 4. o mesmo telemóvel e o mesmo aparelho NÃO CONTAM'
select prova.ok((prova.como(13, $$select public.convite_aplicar('BORA-RIT-0001', 'aparelho-treze-00001')::text$$)::jsonb ->> 'ok') = 'true', 'a conta 13 regista-se com o código da Rita');
select prova.entrega('P-13', 13, 20);
select prova.ok(prova.conv(13) = 'expired/nao_conta/mesmo_telemovel' and prova.tok(13) = 0 and prova.tok(10) = 1000,
  'mesmo telemóvel de quem convidou (escrito de outra maneira): não conta, não paga, fica o motivo');
select prova.ok(prova.como(13, $$select public.client_register_with_referral('BORA-RUI-0001')::text$$) like 'ERRO % already_referred'
            and prova.como(13, $$select public.convite_aplicar('BORA-RUI-0001')::text$$)::jsonb = '{"ok": false, "motivo": "ja_tem_convite"}'::jsonb,
  'quem foi recusado não tenta outra vez com outro código (nem pela função antiga)');

select prova.ok((prova.como(14, $$select public.convite_aplicar('BORA-RIT-0001', 'aparelho-catorze-001')::text$$)::jsonb ->> 'ok') = 'true', 'a conta 14 regista-se');
select prova.entrega('P-14', 14, 20);
select prova.ok(prova.conv(14) = 'expired/nao_conta/telemovel_repetido' and prova.tok(14) = 0 and prova.tok(10) = 1000,
  'telemóvel que já é de outra conta: não conta, não paga');

select prova.ok((prova.como(16, $$select public.convite_aplicar('BORA-RIT-0001', 'aparelho-rita-000001')::text$$)::jsonb ->> 'ok') = 'true', 'a conta 16 regista-se no aparelho da Rita');
select prova.entrega('P-16', 16, 20);
select prova.ok(prova.conv(16) = 'expired/nao_conta/mesmo_aparelho' and prova.tok(16) = 0 and prova.tok(10) = 1000,
  'mesmo aparelho de quem convidou: não conta, não paga');

\echo '== 5. teto por pessoa por mês'
select prova.ok((prova.como(12, $$select public.convite_aplicar('BORA-RIT-0001', 'aparelho-bea-0000001', 'link_android')::text$$)::jsonb ->> 'ok') = 'true', 'a Bea regista-se');
select prova.entrega('P-12', 12, 15);
select prova.ok(prova.tok(10) = 2000 and prova.tok(12) = 1000, '2.º convite pago da Rita: 2000 tokens no total, a Bea 1000');
select prova.def('referral_max_pagos_mes_por_pessoa', '2');
select prova.ok((prova.como(17, $$select public.convite_aplicar('BORA-RIT-0001', 'aparelho-eva-0000001', 'link_ios')::text$$)::jsonb ->> 'ok') = 'true', 'a Eva regista-se');
select prova.entrega('P-17', 17, 15);
select prova.ok(prova.conv(17) = 'signed_up/a_espera/teto_mensal_pessoa' and prova.tok(10) = 2000 and prova.tok(17) = 0,
  'teto de 2 pagos por mês atingido: o 3.º fica À ESPERA, ninguém recebe');
select prova.como(10, $$select public.admin_convite_reavaliar((select id from public.referral_invites where invited_user_id = prova.u(17)))::text$$) as r \gset
select prova.ok(:'r' like 'ERRO 42501%',
  'só o admin reavalia (cliente: 42501)');
select prova.como(99, $$select public.admin_convite_reavaliar((select id from public.referral_invites where invited_user_id = prova.u(17)))::text$$) as r \gset
select prova.ok(:'r'::jsonb
                  = '{"estado": "a_espera", "motivo": "teto_mensal_pessoa"}'::jsonb
            and prova.tok(17) = 0,
  'o admin reavalia com o teto ainda cheio: continua à espera (o admin não fura o teto)');
select prova.def('referral_max_pagos_mes_por_pessoa', '20');
select prova.como(99, $$select public.admin_convite_reavaliar((select id from public.referral_invites where invited_user_id = prova.u(17)))::text$$) as r \gset
select prova.ok((:'r'::jsonb ->> 'estado') = 'pago'
            and prova.tok(10) = 3000 and prova.tok(17) = 1000,
  'teto subido para 20 e admin reavalia: paga 1000 + 1000');
select prova.como(99, $$select public.admin_convite_reavaliar((select id from public.referral_invites where invited_user_id = prova.u(17)))::text$$) as r \gset
select prova.ok((:'r'::jsonb ->> 'motivo') = 'ja_tratado'
            and prova.tok(10) = 3000 and prova.tok(17) = 1000,
  'reavaliar outra vez: não paga segunda vez');
select prova.ok((select count(*) from public.admin_audit_log where action = 'convite_reavaliar') = 3,
  'cada reavaliação do admin fica no registo de auditoria');

\echo '== 6. teto global do mês'
select prova.def('referral_teto_global_mes_cents', '3500');
select prova.ok((prova.como(18, $$select public.convite_aplicar('BORA-RIT-0001', 'aparelho-fabio-00001')::text$$)::jsonb ->> 'ok') = 'true', 'o Fábio regista-se');
select prova.entrega('P-18', 18, 15);
select prova.ok(prova.conv(18) = 'signed_up/a_espera/teto_global' and prova.tok(18) = 0 and prova.tok(10) = 3000,
  'teto global de 35 € com 30 € já pagos este mês: o prémio de 10 € não cabe, fica À ESPERA');
select prova.def('referral_teto_global_mes_cents', '0');
select prova.entrega('P-18-b', 18, 15);
select prova.ok(prova.conv(18) = 'first_order_done/pago/-' and prova.tok(18) = 1000 and prova.tok(10) = 4000,
  'sem teto global (0), o pedido seguinte do Fábio paga o convite que estava à espera, uma vez');

\echo '== 7. sem telemóvel e definições em falta ficam à espera'
select prova.ok((prova.como(20, $$select public.convite_aplicar('BORA-RIT-0001', 'aparelho-hugo-000001')::text$$)::jsonb ->> 'ok') = 'true', 'o Hugo regista-se');
select prova.entrega('P-20', 20, 15);
select prova.ok(prova.conv(20) = 'signed_up/a_espera/sem_telemovel' and prova.tok(20) = 0 and prova.tok(10) = 4000,
  'convidado sem telemóvel válido na ficha: à espera, não paga');
update public.users set phone = '966 666 664' where id = prova.u(20);
select prova.como(99, $$select public.admin_convite_reavaliar((select id from public.referral_invites where invited_user_id = prova.u(20)))::text$$) as r \gset
select prova.ok((:'r'::jsonb ->> 'estado') = 'pago'
            and prova.tok(20) = 1000 and prova.tok(10) = 5000,
  'com o telemóvel preenchido, o admin reavalia e paga');

delete from public.platform_settings where key = 'token_value_cents_x100';
select prova.ok((prova.como(24, $$select public.convite_aplicar('BORA-RIT-0001', 'aparelho-kiko-000001')::text$$)::jsonb ->> 'ok') = 'true', 'o Kiko regista-se');
select prova.entrega('P-24', 24, 15);
select prova.ok(prova.conv(24) = 'signed_up/a_espera/definicao_em_falta' and prova.tok(24) = 0 and prova.tok(10) = 5000
            and (select status from public.orders where id = 'P-24') = 'delivered',
  'falta uma definição do valor: a função não inventa números, fica à espera e a entrega segue');
insert into public.platform_settings (key, value, category) values ('token_value_cents_x100', '50', 'tokens');

select prova.def('referral_referrer_reward_cents', '50000');
select prova.como(99, $$select public.admin_convite_reavaliar((select id from public.referral_invites where invited_user_id = prova.u(24)))::text$$) as r \gset
select prova.ok((:'r'::jsonb)
                  = '{"estado": "pago", "tokens_amigo": 1000, "tokens_convida": 1000}'::jsonb
            and prova.tok(10) = 6000,
  'prémio escrito errado (500 € em vez de 5 €): o teto de segurança segura nos 1000 tokens');
select prova.def('referral_referrer_reward_cents', '500');

\echo '== 8. o prémio nunca faz falhar a entrega'
create function prova.rebenta() returns trigger language plpgsql as $$
begin
  if new.user_id = prova.u(23) then raise exception 'falha forçada no crédito do amigo'; end if;
  return new;
end $$;
create trigger rebenta before insert on public.bora_tokens for each row execute function prova.rebenta();
select prova.ok((prova.como(23, $$select public.convite_aplicar('BORA-RIT-0001', 'aparelho-joana-00001')::text$$)::jsonb ->> 'ok') = 'true', 'a Joana regista-se');
select prova.entrega('P-23', 23, 15);
select prova.ok((select status from public.orders where id = 'P-23') = 'delivered',
  'o crédito rebenta a meio, mas o pedido fica ENTREGUE');
select prova.ok(prova.tok(10) = 6000 and prova.tok(23) = 0 and prova.conv(23) = 'signed_up/-/-',
  'nada fica a meio: o crédito da Rita (que já tinha sido feito) é desfeito com o resto');
select prova.ok((select count(*) = 1 and bool_and(error_message like '%falha forçada%' and context ->> 'sqlstate' = 'P0001')
                   from public.order_lifecycle_errors where component = 'referral_reward' and order_id = 'P-23'),
  'o erro fica guardado em order_lifecycle_errors (não se perde num aviso)');
drop trigger rebenta on public.bora_tokens;
select prova.entrega('P-23-b', 23, 15);
select prova.ok(prova.tok(10) = 7000 and prova.tok(23) = 1000 and prova.conv(23) = 'first_order_done/pago/-',
  'corrigida a falha, o pedido seguinte paga, uma vez');

\echo '== 9. chaves únicas (a rede por baixo)'
select prova.ok(prova.estado($$insert into public.referral_invites (referrer_user_id, invited_user_id, status, expires_at)
                               values (prova.u(22), prova.u(11), 'signed_up', now() + interval '1 day')$$) = '23505',
  'um convidado não pode ter dois convites ativos (23505)');
select prova.ok(prova.estado($$insert into public.bora_tokens (user_id, role, amount, expires_at, source_order_id)
                               select prova.u(10), 'client', 1000, now() + interval '1 day', 'referral-ref-' || id::text
                                 from public.referral_invites where invited_user_id = prova.u(11)$$) = '23505',
  'o crédito de um convite não entra duas vezes em bora_tokens (23505)');
select prova.ok(prova.estado($$update public.referral_antifraude set contou = true, telemovel_hash =
                                 (select telemovel_hash from public.referral_antifraude a join public.referral_invites i on i.id = a.invite_id where i.invited_user_id = prova.u(11))
                               where invite_id = (select id from public.referral_invites where invited_user_id = prova.u(13))$$) = '23505',
  'o mesmo telemóvel não conta em dois convites (23505)');

\echo '== 10. cliques no link, sem dados pessoais'
select prova.ok(prova.como(0, $$select public.convite_abrir_link('bora-rit-0001', 'android')::text$$)::jsonb
                  = '{"ativo": true, "valido": true, "codigo": "BORA-RIT-0001", "primeiro_nome": "Rita", "premio_amigo_tokens": 1000, "premio_amigo_cents": 500, "minimo_cents": 1000}'::jsonb,
  'a página pública recebe: código válido, primeiro nome (só "Rita"), 5 € de prémio, mínimo 10 €');
select prova.ok((select count(*) = 1 and bool_and(platform = 'android' and page = '/c/BORA-RIT-0001'
                        and user_agent is null and ip_trunc is null and referrer is null
                        and created_at = date_trunc('day', now() at time zone 'Europe/Lisbon') at time zone 'Europe/Lisbon')
                   from public.link_clicks where origin = 'convite'),
  'o clique fica em link_clicks só com código, plataforma e o DIA: sem IP, sem agente, sem hora');
select prova.ok(prova.como(0, $$select public.convite_abrir_link('BORA-XXX-9999', 'ios')::text$$)::jsonb = '{"ativo": true, "valido": false}'::jsonb
            and (select count(*) from public.link_clicks where origin = 'convite') = 1,
  'código que não existe: valido=false e não conta clique');
select prova.def('referral_cliques_max_dia_por_codigo', '2');
select prova.como(0, $$select public.convite_abrir_link('BORA-RIT-0001', 'ios')::text$$) is not null;
select prova.como(0, $$select public.convite_abrir_link('BORA-RIT-0001', 'computador')::text$$) is not null;
select prova.ok((select count(*) from public.link_clicks where origin = 'convite') = 2,
  'limite de cliques contados por código por dia (2 na prova): o 3.º já não se conta');
select prova.def('referral_cliques_max_dia_por_codigo', '200');

\echo '== 11. quem pode chamar o quê'
select prova.ok(prova.como(11, $$select public._convite_avaliar(gen_random_uuid(), 'x')::text$$) like 'ERRO 42501%'
            and prova.como(0, $$select public._convite_avaliar(gen_random_uuid(), 'x')::text$$) like 'ERRO 42501%'
            and prova.como(11, $$select public._convite_valores()::text$$) like 'ERRO 42501%'
            and prova.como(11, $$select public.add_tokens(auth.uid(), 'client', 1000, 'x')::text$$) like 'ERRO 42501%',
  'cliente e anónimo não chamam a função que paga, nem a que lê os valores, nem a add_tokens (42501)');
select prova.ok(prova.como(0, $$select public.convite_meu_estado(null)::text$$) like 'ERRO 42501%'
            and prova.como(0, $$select public.admin_convites_funil(30)::text$$) like 'ERRO 42501%'
            and prova.como(11, $$select public.admin_convites_funil(30)::text$$) like 'ERRO 42501%',
  'anónimo não lê o estado nem o funil; cliente não lê o funil (42501)');
select prova.ok(prova.como(11, $$select count(*)::text from public.referral_antifraude$$) = '0'
            and prova.como(11, $$select count(*)::text from public.referral_aparelhos$$) = '0'
            and prova.como(99, $$select (count(*) > 0)::text from public.referral_antifraude$$) = 'true',
  'as tabelas do antifraude: o cliente não vê nenhuma linha, o admin vê');

\echo '== 12. o ecrã do cliente e o funil do admin'
select prova.ok(prova.como(10, $$select public.convite_meu_estado('aparelho-rita-000001')::text$$)::jsonb
                  @> '{"codigo": "BORA-RIT-0001", "amigos_entraram": 10, "primeiros_pedidos": 7, "a_espera": 0, "nao_contaram": 3, "tokens_ganhos": 7000}'::jsonb,
  'estado da Rita: 10 amigos entraram, 7 primeiros pedidos pagos, 3 não contaram, 7000 tokens ganhos');
select prova.ok((select t -> 'totais' @> '{"cliques": 2, "contas_criadas": 11, "pagos": 8, "nao_contam": 3, "a_espera": 0, "tokens_pagos": 14200, "cents_pagos": 7100}'::jsonb
                    and (t -> 'mes' ->> 'pagos')::int = 8
                    and jsonb_array_length(t -> 'atencao') = 3
                    and exists (select 1 from jsonb_array_elements(t -> 'por_pessoa') p
                                 where p @> '{"codigo": "BORA-RIT-0001", "cliques": 2, "contas_criadas": 10, "pagos": 7, "nao_contam": 3, "tokens_pagos": 14000}'::jsonb)
                   from (select prova.como(99, $$select public.admin_convites_funil(30)::text$$)::jsonb as t) x),
  'funil do admin: cliques, contas criadas, pagos, não contam e tokens, no total e por pessoa; 3 convites na lista de atenção');
select prova.ok((select total_earned_cents = 3500 and invites_completed = 7 and invites_sent = 10
                   from public.referral_codes where user_id = prova.u(10)),
  'contadores antigos da Rita batem certo: 10 enviados, 7 completos, 35,00 € ganhos');

-- uma cliente a sério, com pedido entregue e sem convite, para o bloco em rollback do fim da PROPOSTA
select prova.pessoa(26, 'Marta Cliente', '966666670');
select prova.entrega('P-26', 26, 18);
select prova.entrega('P-26-teste', 26, 18, true);

\echo ''
\echo 'FIM: todas as afirmações passaram'

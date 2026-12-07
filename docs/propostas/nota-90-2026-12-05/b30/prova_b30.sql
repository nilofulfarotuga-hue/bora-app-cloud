-- B30 · afirmações da prova LOCAL (corre depois de 00_base_local, 01_dados_prova e das 3 partes).
-- Cada "select prova_ok(...)" rebenta a prova se a conta não bater. Os números esperados estão
-- feitos à mão em DINHEIRO.md, secção "Prova".
\set ON_ERROR_STOP on

create or replace function public.prova_ok(p boolean, p_msg text) returns text
language plpgsql as $$
begin
  if p is not true then raise exception 'FALHOU: %', p_msg; end if;
  return 'ok · ' || p_msg;
end $$;
grant execute on function public.prova_ok(boolean, text) to public;

-- Quem chama: estafeta (sub) ou admin (sub + app_metadata.role=admin).
create or replace function public.prova_como(p_uid uuid, p_admin boolean default false) returns void
language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', p_uid::text, false);
  perform set_config('request.jwt.claims',
    case when p_admin then '{"app_metadata":{"role":"admin"},"email":"admin@prova.local"}' else '{}' end, false);
end $$;
grant execute on function public.prova_como(uuid, boolean) to public;

\echo '== 1. Sem levantamentos o acerto fica IGUAL ao de produção (todas as chaves menos a nova)'
select prova_ok(
  (select bool_and((public.compute_driver_settlement(a.user_id, now(), false) - 'levantado_ja') = a.j)
     from public.prova_acerto_antes a),
  'compute_driver_settlement novo = o de produção, para os 6 estafetas');
select prova_ok((select (j->>'net_balance')::numeric from public.prova_acerto_antes
                  where user_id = '11111111-1111-1111-1111-111111111111') = 29.40,
  'E1: líquido da semana = 29,40 € (conta à mão)');

\echo '== 2. Interruptor DESLIGADO (o estado de fábrica): nada acontece'
select prova_ok((select value from public.platform_settings where key = 'feature_levantar_ja') = 'false'::jsonb,
  'feature_levantar_ja nasce false');
select prova_como('11111111-1111-1111-1111-111111111111');
set role authenticated;
select prova_ok(public.levantar_ja_saldo() = '{"ok": true, "ligado": false}'::jsonb, 'saldo: desligado');
select prova_ok(public.levantar_ja_pedir(2000) ->> 'erro' = 'desligado', 'pedir: recusa desligado');
reset role;
select prova_ok((select count(*) from public.payouts) = 0 and (select count(*) from public.ledger_entries) = 0,
  'desligado: nenhum payout e nenhuma linha no ledger');

\echo '== 3. Permissões'
update public.platform_settings set value = 'true'::jsonb where key = 'feature_levantar_ja';
set role anon;
do $$ begin
  perform public.levantar_ja_saldo();
  raise exception 'FALHOU: anon conseguiu chamar levantar_ja_saldo';
exception when insufficient_privilege then null; end $$;
reset role;
set role authenticated;
do $$ begin
  perform public.levantar_ja_stripe_resultado(gen_random_uuid(), true, 'tr_x', null);
  raise exception 'FALHOU: authenticated chamou levantar_ja_stripe_resultado';
exception when insufficient_privilege then null; end $$;
do $$ begin
  perform public._levantar_ja_contas('11111111-1111-1111-1111-111111111111');
  raise exception 'FALHOU: authenticated chamou _levantar_ja_contas';
exception when insufficient_privilege then null; end $$;
do $$ begin
  perform public.admin_levantar_ja_resumo();
  raise exception 'FALHOU: estafeta chamou admin_levantar_ja_resumo';
exception when insufficient_privilege then null; end $$;
do $$ begin
  insert into public.levantamentos_ja (driver_id, payout_id, valor_cents, dia_lisboa, semana_inicio, via, prazo_ate)
  values (auth.uid(), gen_random_uuid(), 100, current_date, now(), 'fila', now());
  raise exception 'FALHOU: estafeta escreveu em levantamentos_ja';
exception when insufficient_privilege then null; end $$;
reset role;
select 'ok · anon, estafeta e funções internas fechados' as permissoes;

\echo '== 4. E1 (fila): saldo e pedidos recusados'
set role authenticated;
create temp table s1 as select public.levantar_ja_saldo() j; grant select on s1 to public;
select prova_ok((select (j->'contas'->>'liquido_semana_cents')::int from s1) = 2940, 'E1 líquido 2940 cent.');
select prova_ok((select (j->'contas'->>'dividas_antigas_cents')::int from s1) = 315, 'E1 dívida antiga 315 cent.');
select prova_ok((select (j->'contas'->>'disponivel_cents')::int from s1) = 2625, 'E1 disponível 2625 cent. (29,40 − 3,15)');
select prova_ok((select j->>'via' from s1) = 'fila', 'E1 vai pela fila (sem Stripe)');
select prova_ok((select j->'bloqueio' from s1) = 'null'::jsonb, 'E1 pode levantar');
select prova_ok(public.levantar_ja_pedir(999) ->> 'erro' = 'abaixo_do_minimo', 'E1 9,99 € < mínimo 10 €');
select prova_ok(public.levantar_ja_pedir(2626) ->> 'erro' = 'acima_do_disponivel', 'E1 26,26 € > disponível');
select prova_como('22222222-2222-2222-2222-222222222222');
select prova_ok(public.levantar_ja_pedir(1000) ->> 'erro' = 'conta_nao_aprovada', 'E2 (pendente) não levanta');
select prova_como('99999999-9999-9999-9999-999999999999');
select prova_ok(public.levantar_ja_saldo() ->> 'erro' = 'nao_e_estafeta', 'cliente não é estafeta');

\echo '== 5. E1 levanta 20,00 € (fila)'
select prova_como('11111111-1111-1111-1111-111111111111');
create temp table p1 as select public.levantar_ja_pedir(2000) j; grant select on p1 to public;
reset role;
select prova_ok((select (j->>'ok')::boolean from p1), 'E1 pedido aceite');
select prova_ok((select j->'levantamento'->>'estado' from p1) = 'na_fila', 'E1 estado na_fila');
select prova_ok((select l.prazo_ate - l.criado_em from public.levantamentos_ja l
                  where l.driver_id = '11111111-1111-1111-1111-111111111111') = interval '24 hours', 'prazo = 24 h');
select prova_ok((select count(*) = 1 and min(amount) = 20.00 and min(status) = 'pending' and min(user_type) = 'driver'
                   from public.payouts where user_id = '11111111-1111-1111-1111-111111111111'),
  'payouts: 1 linha de 20,00 € pending');
select prova_ok((select count(*) = 1 and sum(amount) = -20.00 and min(type) = 'payout'
                        and min(reference) = 'payout:' || (select p.id from public.payouts p
                                                            where p.user_id = '11111111-1111-1111-1111-111111111111')
                   from public.ledger_entries where user_id = '11111111-1111-1111-1111-111111111111'),
  'ledger: −20,00 € tipo payout, referência payout:<id>');
select prova_ok((select balance from public.user_balance_snapshots
                  where user_id = '11111111-1111-1111-1111-111111111111' and user_type = 'driver') = -20.00,
  'saldo do ledger do E1 = −20,00 €');
select prova_ok((select count(*) from public.admin_notifications where event_type = 'levantar_ja_pedido') = 1,
  'painel avisado (1 aviso)');

\echo '== 6. Uma vez por dia e o acerto já desconta'
select prova_como('11111111-1111-1111-1111-111111111111');
set role authenticated;
select prova_ok(public.levantar_ja_pedir(1000) ->> 'erro' = 'ja_levantou_hoje', 'E1 segundo pedido no mesmo dia recusado');
create temp table s2 as select public.levantar_ja_saldo() j; grant select on s2 to public;
select prova_ok((select (j->'contas'->>'levantado_semana_cents')::int from s2) = 2000, 'levantado esta semana 2000');
select prova_ok((select (j->'contas'->>'liquido_semana_cents')::int from s2) = 940, 'líquido 940 (29,40 − 20,00)');
select prova_ok((select (j->'contas'->>'disponivel_cents')::int from s2) = 625, 'disponível 625 (9,40 − 3,15)');
select prova_ok((select j->>'bloqueio' from s2) = 'ja_levantou_hoje', 'bloqueio ja_levantou_hoje');
select prova_ok((select count(*) from public.levantamentos_ja) = 1, 'RLS: o E1 só vê o seu levantamento');
reset role;
select prova_como('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', true);
create temp table a1 as select public.compute_driver_settlement('11111111-1111-1111-1111-111111111111', now(), true) j; grant select on a1 to public;
select prova_ok((select (j->>'net_balance')::numeric = 9.40 and (j->>'levantado_ja')::numeric = 20.00
                        and j->>'direction' = 'bora_pays_driver' from a1),
  'acerto semanal do E1: 9,40 € a pagar, 20,00 € já levantados');
select prova_ok((select net_balance = 9.40 and levantado_ja = 20.00 from public.driver_weekly_settlements s, a1
                  where s.id = (a1.j->>'settlement_id')::uuid), 'acerto gravado com levantado_ja = 20,00');

\echo '== 6b. Acerto já gravado em pending (fecho de segunda), admin recusa: o gravado volta a 29,40'
begin;
select prova_ok((select s.status = 'pending' and s.net_balance = 9.40 from public.driver_weekly_settlements s
                  where s.driver_id = '11111111-1111-1111-1111-111111111111'
                    and s.week_start_at = (select l.semana_inicio from public.levantamentos_ja l
                                            where l.driver_id = '11111111-1111-1111-1111-111111111111')),
  'antes: acerto gravado pending com 9,40 €');
set role authenticated;
select prova_ok((public.admin_levantar_ja_recusar((select id from public.levantamentos_ja
                   where driver_id = '11111111-1111-1111-1111-111111111111'), 'recusa depois do fecho') ->> 'ok')::boolean,
  'admin recusa o levantamento do E1 depois do acerto gravado');
reset role;
select prova_ok((select s.status = 'pending' and s.net_balance = 29.40 and s.levantado_ja = 0
                        and s.direction = 'bora_pays_driver'
                   from public.driver_weekly_settlements s
                  where s.driver_id = '11111111-1111-1111-1111-111111111111'
                    and s.week_start_at = (select l.semana_inicio from public.levantamentos_ja l
                                            where l.driver_id = '11111111-1111-1111-1111-111111111111')),
  'depois: acerto GRAVADO volta a 29,40 € (levantado_ja 0), sem chamar o compute à mão');
rollback;
select prova_ok((select net_balance = 9.40 from public.driver_weekly_settlements s, a1
                  where s.id = (a1.j->>'settlement_id')::uuid), '6b desfeito (rollback): o E1 segue para o pagamento');

\echo '== 7. Admin paga o E1 com comprovativo'
create temp table l1 as select id from public.levantamentos_ja where driver_id = '11111111-1111-1111-1111-111111111111'; grant select on l1 to public;
set role authenticated;
select prova_ok(public.admin_levantar_ja_marcar_pago((select id from l1), 'mbway', ' ') ->> 'erro' = 'comprovativo_em_falta',
  'sem comprovativo não fecha');
select prova_ok((public.admin_levantar_ja_resumo() ->> 'na_fila')::int = 1, 'resumo: 1 na fila');
select prova_ok(jsonb_array_length(public.admin_levantar_ja_listar(null, 30)) = 1, 'lista do admin: 1 linha');
select prova_ok(public.admin_levantar_ja_marcar_pago((select id from l1), 'mbway', 'MBW-123') ->> 'ok' = 'true', 'pago');
select prova_ok(public.admin_levantar_ja_marcar_pago((select id from l1), 'mbway', 'MBW-123') ->> 'erro' = 'estado_pago',
  'pagar duas vezes não dá');
select prova_ok(public.admin_levantar_ja_recusar((select id from l1), 'já pago, tentar recusar') ->> 'erro' = 'estado_pago',
  'recusar um pago não dá');
reset role;
select prova_ok((select status from public.payouts where user_id = '11111111-1111-1111-1111-111111111111') = 'paid',
  'payout do E1 paid');
select prova_ok((select count(*) from public.admin_audit_log where action = 'levantar_ja_pago') = 1, 'auditado');

\echo '== 8. E3: recusado → estorno no ledger e o valor volta ao acerto'
select prova_como('33333333-3333-3333-3333-333333333333');
set role authenticated;
create temp table p3 as select public.levantar_ja_pedir(null) j; grant select on p3 to public;
reset role;
select prova_ok((select (j->'levantamento'->>'valor_cents')::int from p3) = 1500, 'E3 levanta tudo: 15,00 €');
select prova_como('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', true);
set role authenticated;
select prova_ok(public.admin_levantar_ja_recusar(((select j from p3)->'levantamento'->>'id')::uuid, 'abc') ->> 'erro'
                = 'motivo_em_falta', 'recusar sem motivo não dá');
select prova_ok((public.admin_levantar_ja_recusar(((select j from p3)->'levantamento'->>'id')::uuid,
                 'IBAN errado, pedir de novo') ->> 'ok')::boolean, 'admin recusa com motivo');
reset role;
select prova_ok((select estado from public.levantamentos_ja where driver_id = '33333333-3333-3333-3333-333333333333') = 'recusado',
  'E3 recusado');
select prova_ok((select sum(amount) = 0 and count(*) = 2 from public.ledger_entries
                  where user_id = '33333333-3333-3333-3333-333333333333'), 'ledger E3: −15,00 + 15,00 = 0');
select prova_ok((select reference from public.ledger_entries
                  where user_id = '33333333-3333-3333-3333-333333333333' and amount > 0)
                 = 'payout_estorno:' || (select payout_id::text from public.levantamentos_ja
                                         where driver_id = '33333333-3333-3333-3333-333333333333'),
  'estorno com referência payout_estorno:<id>');
select prova_ok((select status from public.payouts where user_id = '33333333-3333-3333-3333-333333333333') = 'failed',
  'payout E3 failed');
select prova_ok((public.compute_driver_settlement('33333333-3333-3333-3333-333333333333', now(), false) ->> 'net_balance')::numeric = 15.00,
  'acerto do E3 volta a 15,00 €');
select prova_como('33333333-3333-3333-3333-333333333333');
set role authenticated;
select prova_ok((public.levantar_ja_pedir(1000) ->> 'ok')::boolean, 'E3 pode pedir de novo no mesmo dia (o recusado não conta)');
reset role;

\echo '== 9. E4: acerto da semana já pago → não se recusa'
select prova_como('44444444-4444-4444-4444-444444444444');
set role authenticated;
create temp table p4 as select public.levantar_ja_pedir(1200) j; grant select on p4 to public;
reset role;
insert into public.driver_weekly_settlements (driver_id, week_start_at, week_end_at, net_balance, direction, status)
select '44444444-4444-4444-4444-444444444444', b.week_start, b.week_end, 0, 'zero', 'paid'
  from public.driver_settlement_week_bounds(now()) b;
select prova_como('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', true);
set role authenticated;
select prova_ok(public.admin_levantar_ja_recusar(((select j from p4)->'levantamento'->>'id')::uuid, 'teste de recusa') ->> 'erro'
                = 'acerto_da_semana_ja_pago', 'E4: recusa bloqueada (o acerto já foi pago com o desconto)');
reset role;

\echo '== 10. Stripe Connect: E5 transfere, E6 falha e cai na fila'
update public.platform_settings set value = 'true'::jsonb where key in ('levantar_ja_stripe_ligado', 'stripe_connect_enabled');
select prova_como('55555555-5555-5555-5555-555555555555');
set role authenticated;
create temp table p5 as select public.levantar_ja_pedir(null) j; grant select on p5 to public;
reset role;
select prova_ok((select j->'levantamento'->>'via' = 'stripe' and j->'levantamento'->>'estado' = 'a_transferir' from p5),
  'E5 via stripe, a_transferir');
set role service_role;
create temp table st5 as select public.levantar_ja_stripe_preparar(((select j from p5)->'levantamento'->>'id')::uuid) j; grant select on st5 to public;
select prova_ok((select (j->>'valor_cents')::int = 1100 and j->>'stripe_account_id' = 'acct_e5'
                        and j->>'idempotency_key' like 'levantar_ja:%' from st5), 'preparar: 1100 cent. para acct_e5');
select prova_ok(public.levantar_ja_stripe_resultado(((select j from p5)->'levantamento'->>'id')::uuid, true, 'tr_123', null) ->> 'estado' = 'pago',
  'E5 pago pela Stripe');
select prova_ok((public.levantar_ja_stripe_resultado(((select j from p5)->'levantamento'->>'id')::uuid, true, 'tr_123', null) ->> 'ok')::boolean,
  'mesmo resultado repetido: nada muda');
reset role;
select prova_ok((select status from public.payouts where user_id = '55555555-5555-5555-5555-555555555555') = 'paid', 'payout E5 paid');
select prova_ok((select comprovativo from public.levantamentos_ja where driver_id = '55555555-5555-5555-5555-555555555555') = 'stripe:tr_123',
  'comprovativo = transferência Stripe');
select prova_como('66666666-6666-6666-6666-666666666666');
set role authenticated;
create temp table p6 as select public.levantar_ja_pedir(1050) j; grant select on p6 to public;
reset role;
set role service_role;
select prova_ok(public.levantar_ja_stripe_resultado(((select j from p6)->'levantamento'->>'id')::uuid, false, null, 'account_closed') ->> 'estado' = 'na_fila',
  'E6: Stripe falhou → fila');
reset role;
select prova_ok((select via = 'fila' and stripe_erro = 'account_closed' from public.levantamentos_ja
                  where driver_id = '66666666-6666-6666-6666-666666666666'), 'E6 na fila com o erro guardado');

\echo '== 11. Totais (conferidos à mão)'
select prova_ok((select sum(amount) from public.ledger_entries) = -(20.00 + 10.00 + 12.00 + 11.00 + 10.50),
  'ledger: soma −63,50 € (E1 20 + E3 10 + E4 12 + E5 11 + E6 10,50; o 1.º do E3 estornado)');
select prova_ok((select sum(amount) from public.payouts where status <> 'failed') = 63.50, 'payouts vivos = 63,50 €');
select prova_ok((select count(*) from public.ledger_entries l
                  where l.type = 'payout' and l.amount < 0
                    and not exists (select 1 from public.payouts p where l.reference = 'payout:' || p.id::text)) = 0,
  'cada linha negativa do ledger tem o seu payout');
select prova_como('11111111-1111-1111-1111-111111111111');
set role authenticated;
select prova_ok((select count(*) from public.levantamentos_ja) = 1, 'RLS: entre 6 levantamentos, o E1 só vê o seu');
reset role;
select prova_ok((select count(*) from public.levantamentos_ja) = 6, 'há 6 levantamentos ao todo');
select 'PROVA B30 COMPLETA' as fim;

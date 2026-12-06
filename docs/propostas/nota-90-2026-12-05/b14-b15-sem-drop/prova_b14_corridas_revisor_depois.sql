-- (Cópia adaptada a 06/12/2026 para a versão SEM APAGAR NADA do B14: o crédito do cartão
--  passa pela função NOVA wallet_credit_gift_card, linha do tipo 'adjustment' com a chave
--  'gift_card:<id>'. A wallet_credit_generic e a restrição dos tipos ficam como em produção.)
-- B14 · corridas do revisor, passo 2: conferir o que ficou na base.
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
reset role;
-- C3 · a mesma conta, 8 compras ao mesmo tempo, limite 3
select prova.ok(:c3 = 3 and (select count(*) = 3 from public.cartoes_presente
                              where comprador_id = '22000000-0000-0000-0000-000000000022' and estado <> 'cancelado'),
                'CORRIDA C3: 8 compras ao mesmo tempo da mesma conta, limite 3 por dia: exatamente 3 aceites');
-- C2 · 10 contas ao mesmo tempo, no teto só cabe um cartão de 10,00 €
select prova.ok(:c2 = 1, 'CORRIDA C2: 10 contas a comprar 10,00 € ao mesmo tempo com espaço para UM no teto: exatamente 1 aceite');
select prova.ok((select prova.soma_dia() = teto from prova.rev_teto),
                'CORRIDA C2: a soma do dia ficou IGUAL ao teto (nem um cêntimo acima): ' || prova.soma_dia()::text);
-- C4 · resgate e pedido de devolução do MESMO cartão ao mesmo tempo (6 cartões)
select prova.ok((select count(*) = 6 and bool_and(
                          (k.estado = 'resgatado' and k.reembolso_pedido_em is null)
                       or (k.estado = 'pago' and k.reembolso_pedido_em is not null and k.resgatado_por is null))
                   from prova.rev_c4 r join public.cartoes_presente k on k.id = (r.c ->> 'id')::uuid),
                'CORRIDA C4: em cada um dos 6 cartões ganhou UM só: ou ficou resgatado, ou ficou com a devolução pedida. Nunca os dois');
select prova.ok((select count(*) from public.wallet_transactions t join prova.rev_c4 r on t.idempotency_key = 'gift_card:' || (r.c ->> 'id'))
              = (select count(*) from prova.rev_c4 r join public.cartoes_presente k on k.id = (r.c ->> 'id')::uuid where k.estado = 'resgatado')
            and :c4_resgates = (select count(*) from prova.rev_c4 r join public.cartoes_presente k on k.id = (r.c ->> 'id')::uuid where k.estado = 'resgatado')
            and :c4_pedidos = (select count(*) from prova.rev_c4 r join public.cartoes_presente k on k.id = (r.c ->> 'id')::uuid where k.reembolso_pedido_em is not null)
            and :c4_resgates + :c4_pedidos = 6,
                'CORRIDA C4: linhas na carteira = cartões resgatados (' || :c4_resgates || '); devoluções pedidas = ' || :c4_pedidos || '; soma 6');
select prova.ok(not exists (select 1 from prova.rev_c4 r join public.cartoes_presente k on k.id = (r.c ->> 'id')::uuid
                             where k.reembolso_pedido_em is not null
                               and exists (select 1 from public.wallet_transactions t where t.idempotency_key = 'gift_card:' || k.id::text)),
                'CORRIDA C4: nenhum cartão com devolução pedida tem linha na carteira (não se paga duas vezes)');
-- C5 · 8 créditos diretos com a MESMA chave ao mesmo tempo (a 2.ª tranca, sozinha)
select prova.ok((select count(*) = 1 and sum(amount_cents) = 700 from public.wallet_transactions where idempotency_key = 'gift_card:corrida-do-revisor')
            and (select free_balance_cents = 700 from public.client_wallets where user_id = '22000000-0000-0000-0000-000000000023'),
                'CORRIDA C5: 8 créditos com a mesma chave ao mesmo tempo: UMA linha, saldo 7,00 € (aceites: ' || :c5_ok || ', já creditado: ' || :c5_ja || ', recusados pela base: ' || :c5_erro || ')');
select prova.ok(:c5_ok = 1 and :c5_ok + :c5_ja + :c5_erro = 8, 'CORRIDA C5: só 1 dos 8 creditou');
-- contas finais
select prova.ok((select count(*) = count(distinct idempotency_key) from public.wallet_transactions where idempotency_key like 'gift_card:%'),
                'CONTAS: nenhuma chave repetida em toda a carteira');
select prova.ok(not exists (select 1 from public.client_wallets w
                             where w.free_balance_cents is distinct from
                                   (select coalesce(sum(t.amount_cents), 0) from public.wallet_transactions t
                                     where t.user_id = w.user_id and t.kind <> all (public.wallet_kinds_fora_do_saldo()))),
                'CONTAS: o saldo de TODAS as carteiras = a soma do seu histórico');
select prova.ok((select coalesce(sum(amount_cents), 0) from public.wallet_transactions where idempotency_key like 'gift_card:%')
              = (select coalesce(sum(valor_cents), 0) from public.cartoes_presente where estado = 'resgatado') + 1100 + 700,
                'CONTAS: carteiras por cartões = soma dos cartões resgatados (+ 11,00 € da simulação R7 + 7,00 € da corrida C5)');
select 'B14: CORRIDAS DO REVISOR COMPLETAS';

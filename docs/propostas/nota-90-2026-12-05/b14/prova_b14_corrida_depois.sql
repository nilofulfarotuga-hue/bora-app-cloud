-- B14 · prova de corrida, passo 2: de 12 resgates ao mesmo tempo só UM creditou.
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
select prova.ok(:certos = 1, 'CORRIDA: de 12 resgates ao mesmo tempo, exatamente 1 foi aceite');
select prova.ok((select count(*) = 1 and sum(amount_cents) = 5000 from public.wallet_transactions
                  where idempotency_key = 'gift_card:' || (select c ->> 'id' from prova.corrida)),
                'CORRIDA: UMA linha de 50,00 € na carteira para este cartão');
select prova.ok((select sum(coalesce(w.free_balance_cents, 0) - a.saldo) = 5000
                   from prova.saldos_antes a left join public.client_wallets w on w.user_id = a.id),
                'CORRIDA: a soma de TODAS as carteiras subiu exatamente 50,00 €');
select prova.ok((select estado = 'resgatado' from public.cartoes_presente
                  where id = (select (c ->> 'id')::uuid from prova.corrida)),
                'CORRIDA: o cartão ficou resgatado');
select 'B14: PROVA DE CORRIDA COMPLETA';

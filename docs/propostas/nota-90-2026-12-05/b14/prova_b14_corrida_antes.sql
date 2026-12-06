-- B14 · prova de corrida, passo 1: um cartão de 50 € pago, por resgatar.
-- Devolve só o código (o correr_prova.sh lança 12 resgates ao mesmo tempo).
\pset format unaligned
\pset tuples_only on
update public.platform_settings set value = '500000'::jsonb where key = 'cartao_presente_teto_dia_cents';
update public.platform_settings set value = '50'::jsonb where key = 'cartao_presente_compras_dia';
create table prova.corrida as
  select public.cartao_presente_criar('f0000000-0000-0000-0000-00000000000f', 5000, 'card') as c;
select public.cartao_presente_ligar_pagamento((c ->> 'id')::uuid, 'pi_prova_corrida', 'empresa') from prova.corrida \g /dev/null
select public.cartao_presente_marcar_pago((c ->> 'id')::uuid, 'pi_prova_corrida', 5000) from prova.corrida \g /dev/null
create table prova.saldos_antes as
  select u.id, coalesce(w.free_balance_cents, 0) as saldo
    from auth.users u left join public.client_wallets w on w.user_id = u.id;
select c ->> 'codigo' from prova.corrida;

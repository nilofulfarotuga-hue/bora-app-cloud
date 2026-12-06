-- B14 · correções de 06/12/2026 (missão nota-90, ramo ai/2026-12-06-nota-90-b14-correcoes).
-- Corre depois de prova_b14.sql e prova_b14_revisor.sql, na mesma base descartável
-- (usa prova.ok, prova.entra, prova.estado e prova.cartao_pago de lá).
--   S1  devolução feita DIRETO na Stripe num cartão por resgatar: a ronda trava-o
--   S2  ... e destravar é recusado; repetir a ronda não abre segundo aviso;
--       fecha-se como devolvido com a referência re_…
--   S3  devolução PARCIAL também trava o cartão inteiro
--   S4  pagamento que não é o do cartão: não mexe em nada
--   S5  nada devolvido: só marca a hora da verificação; o cartão resgata-se
--   S6  caminho normal (pedido no painel, depois devolvido na Stripe): sem aviso
--   S7  contestação DEPOIS de resgatado: aviso crítico, a carteira não mexe
--   S8  expirado/por pagar/motivo inválido
--   S9  contestação fecha com dp_…; uma devolução não fecha com dp_…
--   S10 ninguém de fora chama a função da ronda nem o cron
--   S11 painel: filtro "devolvido_stripe" e campos na ficha
--   S12 cartao_presente_resgate_proprio nasce true e, sem a linha, vale true
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
select '== CORRECOES 06/12: devolucao/contestacao feita direto na Stripe';
reset role;

\set s1    '''12000000-0000-0000-0000-000000000001'''
\set s2    '''12000000-0000-0000-0000-000000000002'''
\set s3    '''12000000-0000-0000-0000-000000000003'''
\set admin '''40000000-0000-0000-0000-000000000004'''

insert into auth.users (id, email, raw_app_meta_data) values
  (:s1, 's1@x.pt', '{}'), (:s2, 's2@x.pt', '{}'), (:s3, 's3@x.pt', '{}');
update public.platform_settings set value = '5000000'::jsonb where key = 'cartao_presente_teto_dia_cents';
update public.platform_settings set value = '50'::jsonb where key = 'cartao_presente_compras_dia';

create function prova.avisos(p_id text) returns integer language sql as $$
  select count(*)::int from public.admin_notifications
   where event_type = 'cartao_presente_devolvido_na_stripe' and entity_id = p_id and severity = 'critical'
$$;
create function prova.linhas_carteira() returns text language sql as $$
  select count(*) || '/' || coalesce(sum(amount_cents), 0) || '/' ||
         (select coalesce(sum(free_balance_cents), 0) from public.client_wallets)
    from public.wallet_transactions
$$;

-- ── S1 · devolvido na Stripe, fora do painel, num cartão por resgatar ────────
select prova.cartao_pago(:s1, 2000, 'pi_s_1') as k1 \gset
select (:'k1'::jsonb ->> 'id') as sid1, (:'k1'::jsonb ->> 'codigo') as scod1 \gset
select prova.linhas_carteira() as carteira_antes \gset
select public.cartao_presente_stripe_devolvido(:'sid1'::uuid, 'pi_s_1', 2000, 'reembolso') as ronda1 \gset
select prova.ok(:'ronda1'::jsonb ->> 'acao' = 'travado' and (:'ronda1'::jsonb ->> 'primeira_vez')::boolean,
                'S1 a ronda viu 20,00 € devolvidos na Stripe num cartão por resgatar: TRAVADO');
select prova.ok((select estado = 'pago' and reembolso_pedido_em is not null and stripe_devolvido_em is not null
                        and stripe_devolvido_cents = 2000 and stripe_devolvido_motivo = 'reembolso'
                        and stripe_verificado_em is not null and reembolso_motivo like 'Stripe: reembolso%'
                   from public.cartoes_presente where id = :'sid1'::uuid),
                'S1 o cartão ficou com a devolução pedida e a marca da Stripe (quanto, porquê, quando)');
select prova.ok(prova.avisos(:'sid1') = 1, 'S1 o painel recebeu UM aviso crítico');
select prova.entra('authenticated', :s2);
select prova.ok(public.cartao_presente_resgatar(:'scod1') ->> 'erro' = 'em_revisao',
                'S1 quem tem o código já NÃO resgata (em_revisao)');
select prova.entra('authenticated', :s1);
select prova.ok(public.cartao_presente_resgatar(:'scod1') ->> 'erro' = 'em_revisao',
                'S1 nem o próprio comprador');
reset role;
select prova.ok(prova.linhas_carteira() = :'carteira_antes',
                'S1 a carteira não mexeu (nenhuma linha, nenhum saldo): ' || :'carteira_antes');
-- o cron diário de expirar não mexe num cartão travado
update public.cartoes_presente set expira_em = now() - interval '1 minute' where id = :'sid1'::uuid;
select public.cartao_presente_expirar() \g /dev/null
select prova.ok((select estado = 'pago' from public.cartoes_presente where id = :'sid1'::uuid),
                'S1 o cron de expirar deixa o cartão travado como está (para o admin o fechar)');

-- ── S2 · destravar recusado; ronda repetida; fechar como devolvido ───────────
select prova.entra('authenticated', :admin);
select prova.ok(public.admin_cartao_presente_cancelar_reembolso(:'sid1'::uuid) ->> 'erro' = 'devolvido_na_stripe',
                'S2 "Destravar" é RECUSADO: a Stripe já devolveu (senão pagava-se duas vezes)');
reset role;
select prova.ok((select reembolso_pedido_em is not null from public.cartoes_presente where id = :'sid1'::uuid),
                'S2 e o cartão continua travado');
select public.cartao_presente_stripe_devolvido(:'sid1'::uuid, 'pi_s_1', 2000, 'reembolso') as ronda1b \gset
select prova.ok(:'ronda1b'::jsonb ->> 'acao' = 'ja_travado' and not (:'ronda1b'::jsonb ->> 'primeira_vez')::boolean
            and prova.avisos(:'sid1') = 1,
                'S2 a ronda seguinte vê o mesmo e NÃO abre segundo aviso');
select prova.entra('authenticated', :admin);
select prova.ok((public.admin_cartao_presente_fechar_reembolso(:'sid1'::uuid, 're_s1devolvido') ->> 'ok')::boolean,
                'S2 o admin fecha como devolvido com a referência re_…');
reset role;
select prova.ok((select estado = 'reembolsado' from public.cartoes_presente where id = :'sid1'::uuid)
            and not exists (select 1 from public.wallet_transactions where idempotency_key = 'gift_card:' || :'sid1'),
                'S2 fica reembolsado e nunca entrou em carteira nenhuma');
select prova.ok(public.cartao_presente_stripe_devolvido(:'sid1'::uuid, 'pi_s_1', 2000, 'reembolso') ->> 'acao' = 'registado'
            and prova.avisos(:'sid1') = 1,
                'S2 já reembolsado: a ronda só regista, sem aviso');

-- ── S3 · devolução parcial ───────────────────────────────────────────────────
select prova.cartao_pago(:s1, 5000, 'pi_s_3') as k3 \gset
select (:'k3'::jsonb ->> 'id') as sid3, (:'k3'::jsonb ->> 'codigo') as scod3 \gset
select public.cartao_presente_stripe_devolvido(:'sid3'::uuid, 'pi_s_3', 100, 'reembolso') as r3 \gset
select prova.ok(:'r3'::jsonb ->> 'acao' = 'travado'
            and (select stripe_devolvido_cents = 100 from public.cartoes_presente where id = :'sid3'::uuid),
                'S3 devolvido só 1,00 € de 50,00 €: o cartão inteiro fica travado (o dono decide)');
select public.cartao_presente_stripe_devolvido(:'sid3'::uuid, 'pi_s_3', 999999, 'reembolso') as r3b \gset
select prova.ok(:'r3b'::jsonb ->> 'ok' = 'true'
            and (select stripe_devolvido_cents = 5000 from public.cartoes_presente where id = :'sid3'::uuid),
                'S3 o valor devolvido registado nunca passa o valor do cartão');
select prova.entra('authenticated', :s2);
select prova.ok(public.cartao_presente_resgatar(:'scod3') ->> 'erro' = 'em_revisao', 'S3 e não se resgata');
reset role;

-- ── S4 · pagamento errado ────────────────────────────────────────────────────
select prova.cartao_pago(:s1, 1000, 'pi_s_4') as k4 \gset
select (:'k4'::jsonb ->> 'id') as sid4, (:'k4'::jsonb ->> 'codigo') as scod4 \gset
select public.cartao_presente_stripe_devolvido(:'sid4'::uuid, 'pi_outro', 1000, 'reembolso') as r4 \gset
select prova.ok(:'r4'::jsonb ->> 'erro' = 'pagamento_errado'
            and (select stripe_devolvido_em is null and reembolso_pedido_em is null and stripe_verificado_em is null
                   from public.cartoes_presente where id = :'sid4'::uuid),
                'S4 pagamento que não é o do cartão: recusado e o cartão não mexe');

-- ── S5 · nada devolvido ──────────────────────────────────────────────────────
select public.cartao_presente_stripe_devolvido(:'sid4'::uuid, 'pi_s_4', 0, null) as r5 \gset
select prova.ok(:'r5'::jsonb ->> 'acao' = 'nada'
            and (select stripe_verificado_em is not null and stripe_devolvido_em is null and reembolso_pedido_em is null
                   from public.cartoes_presente where id = :'sid4'::uuid),
                'S5 nada devolvido: só fica a hora da verificação');
select prova.entra('authenticated', :s2);
select prova.ok((public.cartao_presente_resgatar(:'scod4') ->> 'ok')::boolean,
                'S5 e o cartão continua a resgatar-se normalmente');
reset role;

-- ── S6 · caminho normal: pedido no painel e depois devolvido na Stripe ───────
select prova.cartao_pago(:s1, 1500, 'pi_s_6') as k6 \gset
select (:'k6'::jsonb ->> 'id') as sid6 \gset
select prova.entra('authenticated', :admin);
select public.admin_cartao_presente_pedir_reembolso(:'sid6'::uuid, 'cliente pediu') \g /dev/null
reset role;
select public.cartao_presente_stripe_devolvido(:'sid6'::uuid, 'pi_s_6', 1500, 'reembolso') as r6 \gset
select prova.ok(:'r6'::jsonb ->> 'acao' = 'ja_travado'
            and prova.avisos(:'sid6') = 0
            and (select reembolso_motivo = 'cliente pediu' from public.cartoes_presente where id = :'sid6'::uuid),
                'S6 devolução pedida no painel e feita na Stripe: sem aviso, motivo do admin intacto');

-- ── S7 · contestação depois de resgatado ─────────────────────────────────────
select prova.linhas_carteira() as carteira_s7 \gset
select public.cartao_presente_stripe_devolvido(:'sid4'::uuid, 'pi_s_4', 1000, 'contestacao') as r7 \gset
select prova.ok(:'r7'::jsonb ->> 'acao' = 'ja_resgatado'
            and prova.avisos(:'sid4') = 1,
                'S7 contestação de um cartão JÁ resgatado: aviso crítico ao painel');
select prova.ok(prova.linhas_carteira() = :'carteira_s7'
            and (select estado = 'resgatado' and stripe_devolvido_motivo = 'contestacao' from public.cartoes_presente where id = :'sid4'::uuid),
                'S7 a carteira NÃO mexe (tirar saldo é decisão do dono) e o cartão fica marcado');
select public.cartao_presente_stripe_devolvido(:'sid4'::uuid, 'pi_s_4', 1000, 'reembolso') as r7b \gset
select prova.ok(:'r7b'::jsonb ->> 'ok' = 'true'
            and (select stripe_devolvido_motivo = 'contestacao' from public.cartoes_presente where id = :'sid4'::uuid)
            and prova.avisos(:'sid4') = 1,
                'S7 uma contestação não é apagada por uma leitura seguinte, e não há segundo aviso');

-- ── S8 · estados e motivos que não contam ────────────────────────────────────
select prova.cartao_pago(:s1, 700, 'pi_s_8') as k8 \gset
select (:'k8'::jsonb ->> 'id') as sid8 \gset
update public.cartoes_presente set expira_em = now() - interval '1 minute' where id = :'sid8'::uuid;
select public.cartao_presente_expirar() \g /dev/null
select prova.ok(public.cartao_presente_stripe_devolvido(:'sid8'::uuid, 'pi_s_8', 700, 'reembolso') ->> 'acao' = 'registado'
            and prova.avisos(:'sid8') = 0,
                'S8 cartão expirado: a ronda só regista, sem aviso');
select public.cartao_presente_criar(:s1, 900, 'card') as k9 \gset
select prova.ok(public.cartao_presente_stripe_devolvido((:'k9'::jsonb ->> 'id')::uuid, null, 900, 'reembolso') ->> 'erro' = 'pagamento_errado',
                'S8 cartão por pagar (sem pagamento): recusado');
select public.cartao_presente_ligar_pagamento((:'k9'::jsonb ->> 'id')::uuid, 'pi_s_9', 'empresa') \g /dev/null
select prova.ok(public.cartao_presente_stripe_devolvido((:'k9'::jsonb ->> 'id')::uuid, 'pi_s_9', 900, 'reembolso') ->> 'erro' = 'estado',
                'S8 cartão por pagar (com pagamento): recusado');
select prova.cartao_pago(:s1, 800, 'pi_s_10') as k10 \gset
select (:'k10'::jsonb ->> 'id') as sid10 \gset
select public.cartao_presente_stripe_devolvido(:'sid10'::uuid, 'pi_s_10', 800, 'outra_coisa') as r8 \gset
select prova.ok(:'r8'::jsonb ->> 'erro' = 'motivo_invalido'
            and (select stripe_devolvido_em is null and reembolso_pedido_em is null from public.cartoes_presente where id = :'sid10'::uuid),
                'S8 motivo que não é reembolso nem contestação: recusado sem mexer');

-- ── S9 · referências dp_ (contestação) e re_ ─────────────────────────────────
select prova.ok(public.cartao_presente_stripe_devolvido(:'sid10'::uuid, 'pi_s_10', 800, 'contestacao') ->> 'acao' = 'travado',
                'S9 contestação num cartão por resgatar: TRAVADO');
select prova.entra('authenticated', :admin);
select prova.ok(prova.estado($$select public.admin_cartao_presente_fechar_reembolso('$$ || :'sid3' || $$'::uuid, 'dp_s3contestacao')$$) = 'P0001',
                'S9 uma DEVOLUÇÃO não se fecha com referência de contestação (dp_…)');
select prova.ok((public.admin_cartao_presente_fechar_reembolso(:'sid10'::uuid, 'dp_s10contestacao') ->> 'ok')::boolean,
                'S9 uma CONTESTAÇÃO fecha-se com a referência dp_…');
select prova.ok(prova.estado($$select public.admin_cartao_presente_fechar_reembolso('$$ || :'sid3' || $$'::uuid, 'xx_naovale')$$) = 'P0001',
                'S9 referência que não é re_ nem dp_: recusada');
reset role;

-- ── S10 · permissões ─────────────────────────────────────────────────────────
select prova.entra('authenticated', :s1);
select prova.ok(prova.estado($$select public.cartao_presente_stripe_devolvido('$$ || :'sid3' || $$'::uuid, 'pi_s_3', 0, null)$$) = '42501',
                'S10 um cliente com sessão NÃO chama a função da ronda (42501)');
select prova.ok(prova.estado($$select public.cartao_presente_cron_devolucoes()$$) = '42501',
                'S10 nem o cron');
select prova.entra('anon', null);
select prova.ok(prova.estado($$select public.cartao_presente_stripe_devolvido('$$ || :'sid3' || $$'::uuid, 'pi_s_3', 0, null)$$) = '42501',
                'S10 anónimo também não (42501)');
select prova.entra('authenticated', :admin);
select prova.ok(prova.estado($$select public.cartao_presente_stripe_devolvido('$$ || :'sid3' || $$'::uuid, 'pi_s_3', 0, null)$$) = '42501',
                'S10 nem um admin pelo painel: só o servidor (service_role) que leu a Stripe');
select prova.entra('service_role', null);
select prova.ok(public.cartao_presente_stripe_devolvido(:'sid3'::uuid, 'pi_s_3', 0, null) ->> 'ok' = 'true',
                'S10 o servidor (service_role) chama');
reset role;

-- ── S11 · painel ─────────────────────────────────────────────────────────────
select prova.entra('authenticated', :admin);
select prova.ok((select count(*) from jsonb_array_elements(public.admin_cartoes_presente_listar('devolvido_stripe')) e)
              = (select count(*) from public.cartoes_presente where stripe_devolvido_em is not null)
            and (select bool_and(e ? 'stripe_devolvido_em' and e ->> 'stripe_devolvido_em' is not null)
                   from jsonb_array_elements(public.admin_cartoes_presente_listar('devolvido_stripe')) e),
                'S11 o filtro "Devolvido na Stripe" lista exatamente os cartões marcados');
select prova.ok(public.admin_cartao_presente_ver(:'sid3'::uuid) ->> 'stripe_devolvido_cents' = '5000'
            and public.admin_cartao_presente_ver(:'sid3'::uuid) ->> 'stripe_devolvido_motivo' = 'reembolso',
                'S11 a ficha mostra quanto e porquê');
reset role;

-- ── S12 · cartao_presente_resgate_proprio nasce true ─────────────────────────
select prova.ok((select value = 'true'::jsonb from public.platform_settings where key = 'cartao_presente_resgate_proprio'),
                'S12 cartao_presente_resgate_proprio = true (decisão do dono)');
delete from public.platform_settings where key = 'cartao_presente_resgate_proprio';
select prova.cartao_pago(:s3, 600, 'pi_s_12') as k12 \gset
select prova.entra('authenticated', :s3);
select prova.ok((public.cartao_presente_resgatar(:'k12'::jsonb ->> 'codigo') ->> 'ok')::boolean,
                'S12 sem a linha da definição, vale true: o comprador resgata o próprio cartão');
reset role;
insert into public.platform_settings (key, value, description, category)
values ('cartao_presente_resgate_proprio', 'true'::jsonb, 'reposto pela prova', 'cliente');

-- ── contas ───────────────────────────────────────────────────────────────────
select prova.ok(not exists (select 1 from public.cartoes_presente c
                             where c.stripe_devolvido_em is not null and c.estado = 'pago' and c.reembolso_pedido_em is null),
                'CONTAS: nenhum cartão devolvido na Stripe ficou por resgatar sem trava');
select prova.ok(not exists (select 1 from public.cartoes_presente c
                             join public.wallet_transactions t on t.idempotency_key = 'gift_card:' || c.id::text
                            where c.stripe_devolvido_em is not null and c.resgatado_em is null),
                'CONTAS: nenhum cartão devolvido na Stripe tem linha na carteira sem ter sido resgatado antes');
select 'B14: CORRECOES 06/12 COMPLETAS';

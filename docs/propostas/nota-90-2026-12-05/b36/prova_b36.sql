-- B36 · Moeda da Guarda · afirmações da prova LOCAL (corre depois de 00_base, 01_compute,
-- 02_dados e das 2 PROPOSTA). Cada afirmação certa escreve "OK: ..."; uma errada pára tudo.
-- As contas esperadas estão feitas à mão no DINHEIRO.md (secção "Contas da prova").
\set ON_ERROR_STOP 1
set client_min_messages = notice;

create or replace function public._ok(p boolean, p_txt text) returns void language plpgsql as $$
begin
  if p is distinct from true then raise exception 'FALHOU: %', p_txt; end if;
  raise notice 'OK: %', p_txt;
end $$;
grant execute on function public._ok(boolean, text) to anon, authenticated;

create table public._r (k text primary key, v jsonb);
grant all on public._r to anon, authenticated;

create or replace function public._eu(p uuid) returns void language sql as $$
  select set_config('request.jwt.claim.sub', coalesce(p::text, ''), false);
  select set_config('request.jwt.claims', '', false);
$$;
grant execute on function public._eu(uuid) to anon, authenticated;

-- nomes curtos
\set ADM '''a0000000-0000-4000-8000-000000000001'''
\set D1  '''00000000-0000-4000-8000-0000000000d1'''
\set D2  '''00000000-0000-4000-8000-0000000000d2'''
\set D9  '''00000000-0000-4000-8000-0000000000d9'''
\set M   '''00000000-0000-4000-8000-0000000000e1'''
\set C1  '''00000000-0000-4000-8000-0000000000c1'''
\set C2  '''00000000-0000-4000-8000-0000000000c2'''
\set C3  '''00000000-0000-4000-8000-0000000000c3'''
\set C4  '''00000000-0000-4000-8000-0000000000c4'''

-- ── 0. Esquema: nada existente mudou de nome; interruptor nasce desligado ────────────
select public._ok((select value from public.platform_settings where key = 'feature_moeda_guarda') = 'false'::jsonb,
  'feature_moeda_guarda nasce false');
select public._ok((select count(*) from public.platform_settings where category = 'moeda_guarda') = 8,
  '8 definições da Moeda da Guarda');
select public._ok((select bool_and(relrowsecurity) from pg_class where relname in ('moeda_lojas','moeda_codigos','moeda_movimentos','moeda_eventos')),
  'RLS ligada nas 4 tabelas novas');

-- ── 1. Desligado: ninguém regista ────────────────────────────────────────────────────
set role authenticated;
select public._eu(:C1);
select public._ok(public.moeda_meu_codigo(0)->>'motivo' = 'desligado', 'desligado: cliente não recebe código');
select public._eu(:D1);
select public._ok(public.moeda_parceiro_registar('loja-1', 'ABCDEFGH', 1000)->>'motivo' = 'desligado', 'desligado: loja não regista');
select public._ok(public.moeda_parceiro_aderir('loja-1', true)->>'motivo' = 'desligado', 'desligado: loja não adere');
reset role;

-- Ligar pelo caminho oficial (admin_update_setting, auditado).
set role authenticated;
select public._eu(:ADM);
select public.admin_update_setting('feature_moeda_guarda', 'true'::jsonb);
reset role;
select public._ok((select count(*) from public.admin_audit_log where action = 'platform_setting_updated') = 1, 'ligar o interruptor ficou auditado');

-- ── 2. Adesão ────────────────────────────────────────────────────────────────────────
set role authenticated;
select public._eu(:M);
select public._ok(public.moeda_parceiro_aderir('loja-1', true)->>'motivo' = 'sem_permissao', 'membro sem dinheiro não adere');
select public._eu(:D9);
select public._ok(public.moeda_parceiro_aderir('loja-np', true)->>'motivo' = 'so_lojas_parceiras', 'loja não parceira não adere');
select public._eu(:C1);
insert into public._r select 'cod_antes_adesao', public.moeda_meu_codigo(0);
select public._eu(:M);
select public._ok(public.moeda_parceiro_registar('loja-1', (select v->>'codigo' from public._r where k = 'cod_antes_adesao'), 1000)->>'motivo' = 'loja_nao_aderiu',
  'loja que não aderiu não regista');
select public._eu(:D1);
select public._ok((public.moeda_parceiro_aderir('loja-1', true)->>'ok')::boolean, 'dono da loja-1 adere');
select public._eu(:D2);
select public._ok((public.moeda_parceiro_aderir('loja-2', true)->>'ok')::boolean, 'dono da loja-2 (coluna user_) adere');
reset role;

-- ── 3. Compra 1: C1 tem 1000 tokens (5,00 €), pede 2,00 € de desconto, compra 12,50 € ──
set role authenticated;
select public._eu(:C1);
insert into public._r select 'c1_cod1', public.moeda_meu_codigo(200);
select public._ok((select (v->>'saldo_tokens')::int = 1000 and (v->>'desconto_max_cents')::int = 250
                         and (v->>'desconto_autorizado_cents')::int = 200 and (v->>'codigo') ~ '^[A-Z2-9]{8}$'
                    from public._r where k = 'c1_cod1'),
  'código de C1: saldo 1000, máximo 250 cents (metade de 5,00 €), autorizado 200, 8 letras');
select public._eu(:M);
select public._ok(public.moeda_parceiro_registar('loja-1', 'ZZZZZZZZ', 1250)->>'motivo' = 'codigo_invalido', 'código inventado recusado');
select public._ok(public.moeda_parceiro_registar('loja-1', (select v->>'codigo' from public._r where k = 'c1_cod1'), 0)->>'motivo' = 'valor_invalido', 'valor 0 recusado');
select public._ok(public.moeda_parceiro_registar('loja-1', (select v->>'codigo' from public._r where k = 'c1_cod1'), 20001)->>'motivo' = 'valor_invalido', 'valor acima de 200 € recusado');
-- escrito com espaço e minúsculas: a loja escreve o código como o lê
insert into public._r select 'mov1', public.moeda_parceiro_registar('loja-1',
  lower(substr((select v->>'codigo' from public._r where k = 'c1_cod1'), 1, 4) || ' ' || substr((select v->>'codigo' from public._r where k = 'c1_cod1'), 5)), 1250);
select public._ok((select (v->>'ok')::boolean and (v->>'desconto_cents')::int = 200 and (v->>'tokens_usados')::int = 400
                         and (v->>'a_pagar_cents')::int = 1050 and (v->>'tokens_ganhos')::int = 32
                    from public._r where k = 'mov1'),
  'compra 1: desconto 2,00 € = 400 tokens, paga 10,50 €, ganha ROUND(10,50 x 3) = 32 tokens');
select public._ok(public.moeda_parceiro_registar('loja-1', (select v->>'codigo' from public._r where k = 'c1_cod1'), 1250)->>'motivo' = 'codigo_ja_usado',
  'o mesmo código não serve duas vezes');
select public._eu(:C1);
select public._ok(public.get_user_tokens(:C1) = 632, 'saldo de C1: 1000 - 400 + 32 = 632');
select public._ok((public.moeda_codigo_estado((select (v->>'codigo_id')::uuid from public._r where k = 'c1_cod1'))->>'tokens_ganhos')::int = 32,
  'a app de C1 vê que a compra entrou (32 tokens ganhos)');
reset role;

-- ── 4. Compra 2: C1 só ganha (7,99 €) ──────────────────────────────────────────────────
set role authenticated;
select public._eu(:C1);
insert into public._r select 'c1_cod_velho', public.moeda_meu_codigo(0);
insert into public._r select 'c1_cod2', public.moeda_meu_codigo(0);
select public._eu(:M);
select public._ok(public.moeda_parceiro_registar('loja-1', (select v->>'codigo' from public._r where k = 'c1_cod_velho'), 799)->>'motivo' = 'codigo_expirado',
  'pedir código novo anula o anterior');
insert into public._r select 'mov2', public.moeda_parceiro_registar('loja-1', (select v->>'codigo' from public._r where k = 'c1_cod2'), 799);
select public._ok((select (v->>'tokens_ganhos')::int = 24 and (v->>'desconto_cents')::int = 0 from public._r where k = 'mov2'),
  'compra 2: 7,99 € sem desconto, ROUND(23,97) = 24 tokens');
-- 3.ª compra de C1 na mesma loja no mesmo dia: limite 2
select public._eu(:C1);
insert into public._r select 'c1_cod3', public.moeda_meu_codigo(0);
select public._eu(:M);
select public._ok(public.moeda_parceiro_registar('loja-1', (select v->>'codigo' from public._r where k = 'c1_cod3'), 500)->>'motivo' = 'limite_compras_dia',
  'limite de 2 compras por cliente, loja e dia');
reset role;

-- ── 5. Compra 3: C2 tem 101 tokens, pede 10,00 € → só pode 0,25 € ─────────────────────
set role authenticated;
select public._eu(:C2);
insert into public._r select 'c2_cod', public.moeda_meu_codigo(1000);
select public._ok((select (v->>'desconto_autorizado_cents')::int = 25 from public._r where k = 'c2_cod'),
  'C2 (101 tokens = 0,505 €): metade arredondada para baixo = 0,25 €');
select public._eu(:M);
insert into public._r select 'mov3', public.moeda_parceiro_registar('loja-1', (select v->>'codigo' from public._r where k = 'c2_cod'), 500);
select public._ok((select (v->>'desconto_cents')::int = 25 and (v->>'tokens_usados')::int = 50
                         and (v->>'a_pagar_cents')::int = 475 and (v->>'tokens_ganhos')::int = 14 from public._r where k = 'mov3'),
  'compra 3: desconto 0,25 € = 50 tokens (nunca passa de metade de 101), paga 4,75 €, ganha ROUND(14,25) = 14');
select public._eu(:C2);
select public._ok(public.get_user_tokens(:C2) = 65, 'saldo de C2: 101 - 50 + 14 = 65');
reset role;

-- ── 6. Compra 4: C3 compra 200 € (teto de ganho por dia: 600) e depois na loja-2 ───────
set role authenticated;
select public._eu(:C3);
insert into public._r select 'c3_cod1', public.moeda_meu_codigo(0);
select public._eu(:M);
insert into public._r select 'mov4', public.moeda_parceiro_registar('loja-1', (select v->>'codigo' from public._r where k = 'c3_cod1'), 20000);
select public._ok((select (v->>'tokens_ganhos')::int = 600 from public._r where k = 'mov4'), 'compra 4: 200 € dá 600 tokens (= teto do dia)');
select public._eu(:C3);
insert into public._r select 'c3_cod2', public.moeda_meu_codigo(0);
select public._eu(:D2);
insert into public._r select 'mov5', public.moeda_parceiro_registar('loja-2', (select v->>'codigo' from public._r where k = 'c3_cod2'), 1000);
select public._ok((select (v->>'ok')::boolean and (v->>'tokens_ganhos')::int = 0 from public._r where k = 'mov5'),
  'compra 5 (loja-2): teto diário de ganho atingido, ganha 0');
reset role;

-- ── 7. Compra 6: teto diário da loja-1 (o admin põe 3,00 €) ───────────────────────────
set role authenticated;
select public._eu(:ADM);
select public._ok(public.admin_moeda_loja('loja-np', true, false, null, null)->>'motivo' = 'so_lojas_parceiras', 'o admin também não liga uma loja que não é parceira');
select public._ok(public.admin_moeda_loja('loja-base', true, false, null, null)->>'motivo' = 'loja_nao_aderiu', 'o admin não liga uma loja parceira que não aderiu (não aceitou os termos)');
reset role;
select public._ok(not exists (select 1 from public.moeda_lojas where restaurant_id = 'loja-base'), 'a recusa não criou a loja-base na Moeda');
set role authenticated;
select public._eu(:ADM);
select public._ok((public.admin_moeda_loja('loja-1', true, false, null, 300)->>'ok')::boolean, 'admin muda o teto de desconto da loja-1 para 3,00 €/dia');
select public._eu(:C4);
insert into public._r select 'c4_cod', public.moeda_meu_codigo(600);
select public._ok((select (v->>'desconto_autorizado_cents')::int = 500 from public._r where k = 'c4_cod'), 'C4 (2000 tokens) pode até 5,00 €');
select public._eu(:M);
insert into public._r select 'mov6', public.moeda_parceiro_registar('loja-1', (select v->>'codigo' from public._r where k = 'c4_cod'), 1000);
select public._ok((select (v->>'desconto_cents')::int = 75 and (v->>'tokens_usados')::int = 150
                         and (v->>'a_pagar_cents')::int = 925 and (v->>'tokens_ganhos')::int = 28 from public._r where k = 'mov6'),
  'compra 6: a loja-1 já deu 2,25 € hoje, sobra 0,75 € = 150 tokens; paga 9,25 €, ganha ROUND(27,75) = 28');
select public._eu(:C4);
select public._ok(public.get_user_tokens(:C4) = 1878, 'saldo de C4: 2000 - 150 + 28 = 1878');
reset role;

-- ── 8. O parceiro não usa a própria conta nem lê a dos clientes ───────────────────────
set role authenticated;
select public._eu(:D1);
insert into public._r select 'd1_cod', public.moeda_meu_codigo(0);
select public._eu(:M);
select public._ok(public.moeda_parceiro_registar('loja-1', (select v->>'codigo' from public._r where k = 'd1_cod'), 1000)->>'motivo' = 'conta_da_propria_loja',
  'o membro não regista compras na conta do dono');
insert into public._r select 'm_cod', public.moeda_meu_codigo(0);
select public._eu(:D1);
select public._ok(public.moeda_parceiro_registar('loja-1', (select v->>'codigo' from public._r where k = 'm_cod'), 1000)->>'motivo' = 'conta_da_propria_loja',
  'o dono não regista compras na conta de alguém da equipa');
select public._eu(:M);
do $$ begin
  perform public.get_user_tokens('00000000-0000-4000-8000-0000000000c1');
  raise exception 'FALHOU: o membro leu o saldo do cliente';
exception when insufficient_privilege then raise notice 'OK: a loja não lê o saldo de tokens do cliente';
end $$;
select public._ok((select count(*) from public.moeda_movimentos) = 0, 'a loja não lê a tabela das compras (só pelas funções)');
select public._ok(not (public.moeda_parceiro_estado('loja-1') ? 'saldo_tokens'), 'o estado da loja não traz saldo de nenhum cliente');
select public._ok((public.moeda_parceiro_estado('loja-1')->>'pode_dinheiro')::boolean = false
                  and public.moeda_parceiro_estado('loja-1')->'semana' = 'null'::jsonb
                  and public.moeda_parceiro_estado('loja-1')->'ultimas' = '[]'::jsonb,
  'membro sem dinheiro só vê o dia (sem semana nem lista)');
select public._eu(:C1);
select public._ok((select count(*) from public.moeda_movimentos) = 2, 'o cliente vê as suas 2 compras');
do $$ begin
  perform registado_por from public.moeda_movimentos;
  raise exception 'FALHOU: cliente viu quem da loja registou a compra';
exception when insufficient_privilege then raise notice 'OK: o cliente não vê quem da loja registou a compra';
end $$;
do $$ begin
  perform 1 from public.moeda_eventos;
  raise exception 'FALHOU: cliente leu a auditoria';
exception when insufficient_privilege then raise notice 'OK: o cliente não lê a auditoria';
end $$;
do $$ begin
  perform public.admin_moeda_painel(null, null);
  raise exception 'FALHOU: cliente abriu o painel';
exception when insufficient_privilege then raise notice 'OK: o painel é só do admin';
end $$;
do $$ begin
  perform public._moeda_anular(gen_random_uuid(), 'teste');
  raise exception 'FALHOU: cliente chamou o ajudante de anular';
exception when insufficient_privilege then raise notice 'OK: o ajudante de anular está fechado';
end $$;
reset role;
set role anon;
select public._eu(null);
do $$ begin
  perform public.moeda_meu_codigo(0);
  raise exception 'FALHOU: anon pediu código';
exception when insufficient_privilege then raise notice 'OK: sem sessão não há código (anon fechado)';
end $$;
reset role;

-- ── 9. O que a loja vê na semana (dono) ───────────────────────────────────────────────
set role authenticated;
select public._eu(:D1);
insert into public._r select 'estado_d1', public.moeda_parceiro_estado('loja-1');
reset role;
select public._ok((select (v->'semana'->>'custo_tokens_ganhos_eur')::numeric = 3.49
                         and (v->'semana'->>'desconto_a_receber_eur')::numeric = 3.00
                         and (v->'semana'->>'saldo_eur')::numeric = -0.49
                         and (v->'hoje'->>'compras')::int = 5 from public._r where k = 'estado_d1'),
  'dono da loja-1 vê: paga 3,49 € de tokens (698 x 0,005), recebe 3,00 € de descontos, saldo -0,49 €');

-- ── 10. ACERTO: as duas linhas ────────────────────────────────────────────────────────
select public._eu(null);
insert into public._r select 'acerto_l1', public.compute_partner_weekly_settlement('loja-1', now(), true);
select public._ok((select (v->>'moeda_tokens_ganhos_total')::numeric = -3.49 and (v->>'moeda_tokens_usados_total')::numeric = 3.00
                         and (v->>'net_balance')::numeric = 17.51 and v->>'direction' = 'bora_pays_partner'
                    from public._r where k = 'acerto_l1'),
  'acerto loja-1: 18,00 (pedido da app) - 3,49 (tokens ganhos) + 3,00 (tokens usados) = 17,51 €');
select public._ok((select moeda_tokens_ganhos_total = -3.49 and moeda_tokens_usados_total = 3.00 and net_balance = 17.51
                     from public.partner_weekly_settlements where partner_id = 'loja-1'),
  'a linha gravada no acerto tem as duas colunas certas');
select public._ok((select count(*) from public.moeda_movimentos where restaurant_id = 'loja-1'
                    and settlement_id = (select id from public.partner_weekly_settlements where partner_id = 'loja-1')) = 5,
  'as 5 compras da loja-1 ficam ligadas a este acerto');
insert into public._r select 'acerto_l2', public.compute_partner_weekly_settlement('loja-2', now(), false);
select public._ok((select (v->>'moeda_tokens_ganhos_total')::numeric = 0 and (v->>'moeda_tokens_usados_total')::numeric = 0
                         and (v->>'net_balance')::numeric = 0 from public._r where k = 'acerto_l2'),
  'acerto loja-2: compra sem tokens ganhos nem usados dá 0');
-- Lojas sem compras ao balcão: o acerto é IGUAL ao de antes (corpo de produção), chave a chave.
select public._ok((select bool_and((a.res - 'moeda_tokens_ganhos_total' - 'moeda_tokens_usados_total')
                                    = (public.compute_partner_weekly_settlement(a.loja, now(), false)
                                       - 'moeda_tokens_ganhos_total' - 'moeda_tokens_usados_total'))
                     from public._prova_antes a where a.loja in ('loja-base', 'loja-np')),
  'lojas sem compras ao balcão: acerto igual ao de produção');
select public._ok((select (public.compute_partner_weekly_settlement('loja-1', now(), false)->>'net_balance')::numeric
                          - (res->>'net_balance')::numeric = -0.49 from public._prova_antes where loja = 'loja-1'),
  'loja-1: a única diferença para o acerto de antes é -0,49 € (as duas linhas da moeda)');

-- ── 11. Painel admin ──────────────────────────────────────────────────────────────────
set role authenticated;
select public._eu(:ADM);
insert into public._r select 'painel', public.admin_moeda_painel(null, null);
reset role;
select public._ok((select (v->'totais'->>'compras')::int = 6 and (v->'totais'->>'tokens_ganhos')::int = 698
                         and (v->'totais'->>'tokens_usados')::int = 600 and (v->'totais'->>'bora_paga_lojas_eur')::numeric = 3.00
                         and (v->'totais'->>'lojas_pagam_bora_eur')::numeric = 3.49
                         and jsonb_array_length(v->'movimentos') = 6 and jsonb_array_length(v->'lojas') = 2
                    from public._r where k = 'painel'),
  'painel: 6 compras, 698 tokens ganhos, 600 usados, Bora paga 3,00 € às lojas, lojas pagam 3,49 €');
select public._ok((select (v->'recusas'->>'conta_da_propria_loja')::int = 2 and (v->'recusas'->>'nao_existe')::int = 1
                    from public._r where k = 'painel'),
  'painel conta as recusas por motivo (2 conta própria, 1 código inventado)');

-- ── 12. Anular (só admin) ─────────────────────────────────────────────────────────────
set role authenticated;
select public._eu(:ADM);
select public._ok(public.admin_moeda_anular((select (v->>'movimento_id')::uuid from public._r where k = 'mov1'), 'x')->>'motivo' = 'motivo_obrigatorio',
  'anular pede motivo');
insert into public._r select 'anula1', public.admin_moeda_anular((select (v->>'movimento_id')::uuid from public._r where k = 'mov1'), 'valor errado ao balcão');
select public._ok((select (v->>'ok')::boolean and (v->>'tokens_devolvidos')::int = 400 and (v->>'tokens_retirados')::int = 32 from public._r where k = 'anula1'),
  'anular compra 1: devolve 400 tokens e retira os 32 ganhos');
select public._ok(public.get_user_tokens(:C1) = 1024, 'saldo de C1 depois de anular: 656 - 32 + 400 = 1024');
reset role;
select public._ok((select moeda_tokens_ganhos_total = -3.33 and moeda_tokens_usados_total = 1.00 and net_balance = 15.67
                     from public.partner_weekly_settlements where partner_id = 'loja-1'),
  'anular refaz na hora o acerto pendente já guardado da loja-1: 17,51 → 15,67 € (sem esperar pelo cron)');
set role authenticated;
select public._eu(:ADM);
select public._ok(public.admin_moeda_anular((select (v->>'movimento_id')::uuid from public._r where k = 'mov1'), 'outra vez')->>'motivo' = 'ja_anulado',
  'não se anula duas vezes');
reset role;
-- C3 gasta os 600 tokens ganhos na loja-2; anular a compra 4 já não pode retirá-los
set role authenticated;
select public._eu(:C3);
insert into public._r select 'c3_cod3', public.moeda_meu_codigo(300);
select public._eu(:D2);
insert into public._r select 'mov7', public.moeda_parceiro_registar('loja-2', (select v->>'codigo' from public._r where k = 'c3_cod3'), 1000);
select public._ok((select (v->>'desconto_cents')::int = 150 and (v->>'tokens_usados')::int = 300 and (v->>'tokens_ganhos')::int = 0 from public._r where k = 'mov7'),
  'C3 usa 1,50 € (metade dos 600 tokens) na loja-2; já não ganha (teto do dia)');
select public._eu(:ADM);
select public._ok(public.admin_moeda_anular((select (v->>'movimento_id')::uuid from public._r where k = 'mov4'), 'teste')->>'motivo' = 'tokens_ganhos_ja_gastos',
  'não se anula uma compra cujos tokens ganhos o cliente já gastou');
reset role;
select public._eu(null);
insert into public._r select 'acerto_l1b', public.compute_partner_weekly_settlement('loja-1', now(), true);
select public._ok((select (v->>'moeda_tokens_ganhos_total')::numeric = -3.33 and (v->>'moeda_tokens_usados_total')::numeric = 1.00
                         and (v->>'net_balance')::numeric = 15.67 from public._r where k = 'acerto_l1b'),
  'acerto loja-1 depois de anular: 18,00 - 3,33 (666 tokens) + 1,00 = 15,67 €');
select public._ok((select (public.compute_partner_weekly_settlement('loja-2', now(), false)->>'moeda_tokens_usados_total')::numeric = 1.50),
  'acerto loja-2: o Bora devolve 1,50 € à loja-2');
-- Acerto pago: já não se anula nada dessa semana
update public.partner_weekly_settlements set status = 'paid' where partner_id = 'loja-1';
set role authenticated;
select public._eu(:ADM);
select public._ok(public.admin_moeda_anular((select (v->>'movimento_id')::uuid from public._r where k = 'mov2'), 'teste')->>'motivo' = 'acerto_ja_pago',
  'acerto já pago: não se anula');
reset role;

-- ── 13. Contra adivinhar códigos ──────────────────────────────────────────────────────
update public.platform_settings set value = '3'::jsonb where key = 'moeda_max_codigos_errados_hora';
set role authenticated;
select public._eu(:D2);
select public.moeda_parceiro_registar('loja-2', 'AAAAAAA2', 100);
select public.moeda_parceiro_registar('loja-2', 'AAAAAAA3', 100);
select public.moeda_parceiro_registar('loja-2', 'AAAAAAA4', 100);
select public._ok(public.moeda_parceiro_registar('loja-2', 'AAAAAAA5', 100)->>'motivo' = 'demasiados_codigos_errados',
  'à 4.ª tentativa errada na hora, a pessoa da loja fica bloqueada');
reset role;

-- ── 14. Desligar: deixa de registar, o acerto continua a contar o que houve ──────────
set role authenticated;
select public._eu(:ADM);
select public.admin_update_setting('feature_moeda_guarda', 'false'::jsonb);
select public._eu(:C4);
select public._ok(public.moeda_meu_codigo(0)->>'motivo' = 'desligado', 'desligado outra vez: não há código');
reset role;
select public._eu(null);
select public._ok((public.compute_partner_weekly_settlement('loja-2', now(), false)->>'moeda_tokens_usados_total')::numeric = 1.50,
  'desligado: o acerto continua a pagar o que já foi registado');

-- ── 15. Auditoria e tokens: tudo pelas funções oficiais ───────────────────────────────
select public._ok((select count(*) from public.moeda_eventos where tipo = 'registo') = 7, '7 registos na auditoria');
select public._ok((select count(*) from public.moeda_eventos where tipo = 'anulado') = 1, '1 anulação na auditoria');
select public._ok((select count(*) from public.admin_audit_log where action = 'tokens_revoke') = 1, 'a retirada dos 32 tokens ficou no registo do admin');
select public._ok((select count(*) from public.bora_tokens where source_order_id like 'moeda-guarda-%') = 6,
  'tokens criados pela add_tokens com chave moeda-guarda-*: 5 ganhos (32, 24, 14, 600, 28; as compras com 0 não criam linha) + 1 devolução');
select public._ok((select count(*) from public.bora_tokens where source_order_id like 'moeda-guarda-devolve-%' and amount = 400) = 1,
  'a devolução dos 400 tokens tem chave própria (não se repete)');

drop function public._ok(boolean, text);
\echo FIM-AFIRMACOES

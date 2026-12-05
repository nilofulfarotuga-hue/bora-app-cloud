#!/usr/bin/env bash
# A2 · CORRIDAS (revisor de dinheiro, 05/12/2026): duas ligações psql ao mesmo
# tempo na base LOCAL descartável prova_a2 (nunca em produção). Chamado por
# correr_prova.sh depois de prova_a2.sql e prova_a2_revisor.sql.
#
# Em cada corrida a ligação A entrega um pedido e fica 3 s com a transação
# aberta; a ligação B entra 1 s depois. Um terceiro olhar confirma em
# pg_stat_activity que B está mesmo PARADA à espera de uma tranca (senão a
# prova não provava nada). No fim confere-se o que ficou escrito.
set -euo pipefail

# corre o SQL que vem pela entrada, numa ligação nova
corre() {
  local f; f="$(mktemp)"; cat > "$f"; chmod 644 "$f"
  su postgres -c "psql -X -q -At -v ON_ERROR_STOP=1 -d prova_a2 -f $f"
  local rc=$?; rm -f "$f"; return $rc
}
# quantas ligações da base estão paradas à espera de uma tranca
paradas() {
  su postgres -c "psql -X -q -At -d prova_a2 -c \"select count(*) from pg_stat_activity where datname = 'prova_a2' and wait_event_type = 'Lock'\""
}
# A (pedido $1) segura 3 s; B (pedido $2) entra 1 s depois; devolve quantas estavam paradas aos 2 s
duas_entregas() {
  corre >/dev/null <<SQL &
set client_min_messages to warning;
begin;
update public.orders set status = 'delivered' where id = '$1';
select pg_sleep(3);
commit;
SQL
  local a=$!
  sleep 1
  corre >/dev/null <<SQL &
set client_min_messages to warning;
update public.orders set status = 'delivered' where id = '$2';
SQL
  local b=$!
  sleep 1
  local n; n="$(paradas)"
  wait "$a"; wait "$b"
  echo "$n"
}
exige_parada() {
  if [ "$1" = "1" ]; then echo "OK  $2"; else echo "FALHOU: $2 (ligações paradas: $1)"; exit 1; fi
}

corre <<'SQL'
\pset tuples_only on
-- 70 e 71 convidam · 60..65 amigos das corridas · 80..87 amigos da carga
select prova.pessoa(70, 'Corre Um', '918000070');
select prova.pessoa(71, 'Corre Dois', '918000071');
insert into public.referral_codes (user_id, code) values (prova.u(70), 'BORA-COR-0001'), (prova.u(71), 'BORA-COR-0002');
select prova.pessoa(n, 'Corredor ' || n, '9190000' || n) from generate_series(60, 65) n;
select prova.pessoa(n, 'Carga ' || n, '9190000' || n) from generate_series(80, 87) n;
select prova.ok(bool_and(prova.regista(n, 'BORA-COR-0001', 'aparelho-cor-0000' || n) = 'true/-'), 'corridas: os amigos 60 a 63 registam-se com o código 1')
  from generate_series(60, 63) n;
select prova.ok(prova.regista(64, 'BORA-COR-0002', 'aparelho-cor-000064') = 'true/-', 'corridas: o amigo 64 regista-se com o código 2');
select prova.ok(bool_and(prova.regista(n, 'BORA-COR-0002', 'aparelho-cor-0000' || n) = 'true/-'), 'corridas: os 8 amigos da carga registam-se com o código 2')
  from generate_series(80, 87) n;
-- pedidos pagos, a caminho, à espera de serem entregues
insert into public.orders (id, user_id, status, payment_method, payment_status, customer_total) values
  ('C-60-a', prova.u(60), 'onTheWay', 'card', 'paid', 15), ('C-60-b', prova.u(60), 'onTheWay', 'card', 'paid', 15),
  ('C-61', prova.u(61), 'onTheWay', 'card', 'paid', 15), ('C-62', prova.u(62), 'onTheWay', 'card', 'paid', 15),
  ('C-63', prova.u(63), 'onTheWay', 'card', 'paid', 15), ('C-64', prova.u(64), 'onTheWay', 'card', 'paid', 15);
insert into public.orders (id, user_id, status, payment_method, payment_status, customer_total)
select 'S-' || n, prova.u(n), 'onTheWay', 'card', 'paid', 15 from generate_series(80, 87) n;
SQL

echo "== C1. o MESMO convite em duas ligações (dois pedidos do mesmo amigo entregues ao mesmo tempo)"
n="$(duas_entregas C-60-a C-60-b)"
exige_parada "$n" "a 2.a ligação ficou parada na tranca do convite enquanto a 1.a pagava"
corre <<'SQL'
\pset tuples_only on
select prova.ok(prova.tok(60) = 1000 and prova.tok(70) = 1000
            and (select count(*) from public.bora_tokens where source_order_id like 'referral-%-' || prova.convite_de(60)::text) = 2
            and (select premio_tokens_referrer = 1000 and premio_tokens_invited = 1000 from public.referral_invites where id = prova.convite_de(60))
            and (select invites_completed = 1 and total_earned_cents = 500 from public.referral_codes where user_id = prova.u(70))
            and (select count(*) from public.orders where id in ('C-60-a', 'C-60-b') and status = 'delivered') = 2
            and (select count(*) from public.order_lifecycle_errors where order_id in ('C-60-a', 'C-60-b')) = 0,
  'pagou UMA vez (1000 + 1000, duas linhas de tokens); os dois pedidos ficaram entregues e sem erro registado');
SQL

echo "== C2. dois amigos da mesma pessoa entregues ao mesmo tempo, com UMA vaga no teto por pessoa"
corre <<'SQL'
\pset tuples_only on
select prova.def('referral_max_pagos_mes_por_pessoa', '2');
SQL
n="$(duas_entregas C-61 C-62)"
exige_parada "$n" "a 2.a ligação ficou parada na tranca de quem convida"
corre <<'SQL'
\pset tuples_only on
select prova.ok(prova.tok(70) = 2000 and prova.tok(61) + prova.tok(62) = 1000
            and prova.conv(61) = 'first_order_done/pago/-' and prova.conv(62) = 'signed_up/a_espera/teto_mensal_pessoa'
            and (select count(*) from public.referral_invites where referrer_user_id = prova.u(70) and reward_paid_at is not null) = 2,
  'teto de 2 com 1 já pago: só UM dos dois é pago; o outro fica à espera (não passam os dois pela vaga)');
select prova.def('referral_max_pagos_mes_por_pessoa', '20');
select prova.def('referral_teto_global_mes_cents', (prova.gasto_mes() + 1000)::text);
SQL

echo "== C3. dois amigos de pessoas DIFERENTES ao mesmo tempo, com o teto geral a dar para UM prémio"
n="$(duas_entregas C-63 C-64)"
exige_parada "$n" "a 2.a ligação ficou parada na tranca do teto geral"
corre <<'SQL'
\pset tuples_only on
select prova.ok(prova.conv(63) = 'first_order_done/pago/-' and prova.conv(64) = 'signed_up/a_espera/teto_global'
            and prova.tok(63) = 1000 and prova.tok(64) = 0 and prova.tok(70) = 3000 and prova.tok(71) = 0
            and prova.gasto_mes() = (select (value #>> '{}')::bigint from public.platform_settings where key = 'referral_teto_global_mes_cents'),
  'só UM é pago; o gasto do mês fica exatamente igual ao teto geral, nem um cêntimo acima');
select prova.def('referral_teto_global_mes_cents', '0');
select prova.def('referral_max_pagos_mes_por_pessoa', '3');
SQL

echo "== C4. carga: 8 amigos da mesma pessoa entregues em 8 ligações, teto por pessoa 3"
pids=""
for i in 80 81 82 83 84 85 86 87; do
  corre >/dev/null <<SQL &
set client_min_messages to warning;
begin;
update public.orders set status = 'delivered' where id = 'S-$i';
select pg_sleep(0.4);
commit;
SQL
  pids="$pids $!"
done
for p in $pids; do wait "$p"; done
corre <<'SQL'
\pset tuples_only on
select prova.ok((select count(*) from public.referral_invites where referrer_user_id = prova.u(71) and premio_estado = 'pago') = 3
            and (select count(*) from public.referral_invites where referrer_user_id = prova.u(71) and premio_estado = 'a_espera' and premio_motivo = 'teto_mensal_pessoa') = 5
            and prova.tok(71) = 3000
            and (select sum(prova.tok(n)) from generate_series(80, 87) n) = 3000
            and (select count(*) from public.orders where id like 'S-%' and status = 'delivered') = 8
            and (select count(*) from public.order_lifecycle_errors where order_id like 'S-%') = 0,
  '8 entregas ao mesmo tempo: pagam exatamente 3 (3000 + 3000 tokens), 5 ficam à espera, as 8 entregas passam, nenhum erro');
select prova.def('referral_max_pagos_mes_por_pessoa', '20');
SQL

echo "== C5. a mesma conta a registar-se com dois códigos em duas ligações"
corre >/dev/null <<'SQL' &
begin;
select set_config('request.jwt.claim.sub', prova.u(65)::text, false) is not null;
select public.convite_aplicar('BORA-COR-0001', 'aparelho-cor-000065', 'link_web');
select pg_sleep(3);
commit;
SQL
a=$!
sleep 1
saida_b="$(mktemp)"
corre > "$saida_b" <<'SQL' &
select set_config('request.jwt.claim.sub', prova.u(65)::text, false) is not null;
select public.convite_aplicar('BORA-COR-0002', 'aparelho-cor-000065', 'link_web');
SQL
b=$!
sleep 1
n="$(paradas)"
wait "$a"; wait "$b"
exige_parada "$n" "o 2.o registo ficou parado na chave única 'um convite ativo por convidado'"
if grep -q 'ja_tem_convite' "$saida_b"; then
  echo "OK  o 2.o registo recebeu \"ja_tem_convite\" (não rebentou nem criou segundo convite)"
else
  echo "FALHOU: resposta do 2.o registo: $(cat "$saida_b")"; exit 1
fi
rm -f "$saida_b"
corre <<'SQL'
\pset tuples_only on
select prova.ok((select count(*) from public.referral_invites where invited_user_id = prova.u(65)) = 1
            and (select referrer_user_id = prova.u(70) from public.referral_invites where invited_user_id = prova.u(65)),
  'a conta ficou com UM convite (o primeiro); a segunda pessoa não ganhou um convidado');
SQL

echo "FIM (corridas): todas as afirmações passaram"

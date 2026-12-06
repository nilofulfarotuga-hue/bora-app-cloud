#!/usr/bin/env bash
# B14 · corre a prova no Postgres 16 LOCAL do contentor (nunca em produção).
#   bash docs/propostas/nota-90-2026-12-05/b14/correr_prova.sh > docs/propostas/nota-90-2026-12-05/b14/saida_prova.txt 2>&1
#
# Corrida pelo revisor de dinheiro a 05/12/2026 (a sessão que escreveu o bloco
# não a tinha conseguido correr). A saída dessa corrida está em saida_prova.txt.
#
# O que faz, numa base descartável (prova_b14), por ordem:
#   1. monta a base de brincar (cópias fiéis das funções oficiais de produção);
#   2. REVERSÃO: fotografa o esquema, aplica a PROPOSTA, confirma que o
#      reverter_b14.sql RECUSA correr com um cartão pago por resgatar, tira esse
#      cartão, reverte e compara com a fotografia (tem de ficar igual);
#   3. aplica a PROPOSTA DUAS vezes (prova que é idempotente);
#   4. afirmações do bloco (prova_b14.sql) e as do revisor (prova_b14_revisor.sql);
#   4b. o bloco de PROVA EM ROLLBACK do fim da PROPOSTA, tal como lá está;
#   5. corridas, com ligações psql a sério ao mesmo tempo (portão de partida):
#        - 12 resgates do MESMO cartão, de 3 contas → 1 aceite;
#        - C3: 8 compras da mesma conta com limite 3 → 3 aceites;
#        - C2: 10 contas a comprar com espaço para UM cartão no teto → 1 aceite;
#        - C4: resgate e pedido de devolução do mesmo cartão (6 cartões) → nunca os dois;
#        - C5: 8 créditos diretos com a mesma chave → 1 linha na carteira;
#   6. REVERSÃO com linhas gift_card já na carteira: as tabelas saem, as linhas
#      e a função de 6 parâmetros ficam.
set -euo pipefail
aqui="$(cd "$(dirname "$0")" && pwd)"
raiz="$(cd "$aqui/../../../.." && pwd)"
proposta="$raiz/supabase/migrations/PROPOSTA_20261205_nota90_b14_presente_cartao.sql"
tmp="$(mktemp -d)"
chmod 777 "$tmp"
pg() { su postgres -c "psql -X -q -v ON_ERROR_STOP=1 $*"; }
um() { su postgres -c "psql -X -q -At -v ON_ERROR_STOP=1 -d prova_b14 -c \"$1\""; }
# PORTÃO DE PARTIDA: para a corrida ser a sério, as ligações não podem chegar
# uma de cada vez (abrir uma ligação demora muito mais do que a função). Uma
# ligação "portão" segura um trinco durante 2,5 s; cada concorrente liga-se,
# fica à espera desse trinco e, quando o portão o larga, arrancam TODAS no
# mesmo instante.
portao() {
  su postgres -c "psql -X -q -At -d prova_b14 -c \"select pg_advisory_lock(4242); select pg_sleep(2.5);\"" >/dev/null 2>&1 &
  sleep 0.5
}
# em_paralelo <ficheiro de saída> <uid ou vazio> <papel> <sql>: uma ligação psql própria, em segundo plano
em_paralelo() {
  su postgres -c "psql -X -q -At -d prova_b14 -c \"select set_config('request.jwt.claim.sub', '$2', false); set role $3; select pg_advisory_lock_shared(4242); $4\"" \
    > "$1" 2>&1 &
}
conta() { cat "$tmp"/$1 2>/dev/null | grep -c "$2" || true; }

pg "-d postgres -c 'drop database if exists prova_b14'" >/dev/null
pg "-d postgres -c 'create database prova_b14'" >/dev/null
pg "-d prova_b14" < "$aqui/00_base_local.sql"

echo "== REVERSAO: fotografia, PROPOSTA, reverter, comparar"
pg "-d prova_b14" < "$aqui/prova_b14_reversao_antes.sql"
pg "-d prova_b14" < "$proposta" 2>/dev/null
um "insert into auth.users (id, email) values ('99000000-0000-0000-0000-000000000099', 'reversao@x.pt');
    update public.platform_settings set value = 'true'::jsonb where key = 'feature_cartao_presente';
    select public.cartao_presente_ligar_pagamento((public.cartao_presente_criar('99000000-0000-0000-0000-000000000099', 500, 'card') ->> 'id')::uuid, 'pi_reversao', 'empresa');
    select public.cartao_presente_marcar_pago(id, 'pi_reversao', 500) from public.cartoes_presente;" >/dev/null
if pg "-d prova_b14" < "$aqui/reverter_b14.sql" > "$tmp/trava.txt" 2>&1; then
  echo "FALHOU: o reverter correu com um cartão pago por resgatar"; exit 1
fi
grep -q "REVERTER B14 RECUSADO: há 1 cartões pagos por resgatar (500 cêntimos de clientes)" "$tmp/trava.txt" \
  || { echo "FALHOU: o reverter falhou por outra razão:"; cat "$tmp/trava.txt"; exit 1; }
echo "OK  REVERSÃO: com 1 cartão pago por resgatar (5,00 € de um cliente) o reverter RECUSA correr"
[ "$(um "select count(*) from public.cartoes_presente where estado = 'pago'")" = "1" ] \
  || { echo "FALHOU: a recusa mexeu na tabela"; exit 1; }
echo "OK  REVERSÃO: e não mexeu em nada (o cartão continua lá, pago)"
# (só na base de brincar: tira-se o cartão de teste para poder reverter)
um "delete from public.cartoes_presente; delete from auth.users where id = '99000000-0000-0000-0000-000000000099';" >/dev/null
pg "-d prova_b14" < "$aqui/reverter_b14.sql"
pg "-d prova_b14" < "$aqui/prova_b14_reversao_depois.sql"
echo "== reverter outra vez sem nada para reverter (não rebenta)"
pg "-d prova_b14" < "$aqui/reverter_b14.sql" 2>/dev/null
echo "OK  REVERSÃO: correr o reverter duas vezes não dá erro"

echo "== PROPOSTA, 1.a vez"
pg "-d prova_b14" < "$proposta"
[ "$(um "select value::text from public.platform_settings where key = 'cartao_presente_resgate_proprio'")" = "true" ] \
  || { echo "FALHOU: cartao_presente_resgate_proprio não nasceu true"; exit 1; }
[ "$(um "select value::text from public.platform_settings where key = 'feature_cartao_presente'")" = "false" ] \
  || { echo "FALHOU: o interruptor do cartão-presente não nasceu desligado"; exit 1; }
echo "OK  ACABADA DE APLICAR: cartao_presente_resgate_proprio nasce true (decisão do dono) e feature_cartao_presente nasce false"
echo "== PROPOSTA, 2.a vez (idempotente)"
pg "-d prova_b14" < "$proposta"
echo "== afirmacoes"
pg "-d prova_b14" < "$aqui/prova_b14.sql"
pg "-d prova_b14" < "$aqui/prova_b14_revisor.sql"
pg "-d prova_b14" < "$aqui/prova_b14_correcoes_2026_12_06.sql"

echo "== o bloco de PROVA EM ROLLBACK do fim da PROPOSTA (o que o dono corre em produção)"
# Tira-se o bloco comentado tal como está no ficheiro, trocam-se os três uuid
# (comprador = r1, quem resgata = r3, admin = 40..04) e corre-se: tem de acabar em exceção com
# "RESULT TUDO CERTO" e não deixar NADA escrito.
awk '/^-- do \$prova\$/{f=1} f{sub(/^-- ?/,""); print} /^-- \$prova\$;/{f=0}' "$proposta" > "$tmp/rollback.sql"
sed -i "0,/00000000-0000-0000-0000-000000000000/s//11000000-0000-0000-0000-000000000001/" "$tmp/rollback.sql"
sed -i "0,/00000000-0000-0000-0000-000000000000/s//11000000-0000-0000-0000-000000000003/" "$tmp/rollback.sql"
sed -i "0,/00000000-0000-0000-0000-000000000000/s//40000000-0000-0000-0000-000000000004/" "$tmp/rollback.sql"
grep -q "00000000-0000-0000-0000-000000000000" "$tmp/rollback.sql" && { echo "FALHOU: ficou um uuid por trocar no bloco de prova"; exit 1; }
[ "$(wc -l < "$tmp/rollback.sql")" -gt 30 ] || { echo "FALHOU: não encontrei o bloco de prova em rollback na PROPOSTA"; exit 1; }
contagem="select (select count(*) from public.cartoes_presente) || '/' || (select count(*) from public.wallet_transactions) || '/' || (select count(*) from public.cartao_presente_tentativas) || '/' || (select count(*) from public.admin_notifications) || '/' || (select coalesce(sum(free_balance_cents), 0) from public.client_wallets) || '/' || (select md5(string_agg(key || value::text, ',' order by key)) from public.platform_settings)"
antes_rb="$(um "$contagem")"
if pg "-d prova_b14" < "$tmp/rollback.sql" > "$tmp/rollback.txt" 2>&1; then
  echo "FALHOU: o bloco de prova não acabou em exceção (deixava dados escritos)"; exit 1
fi
grep -o "RESULT .*" "$tmp/rollback.txt" | head -1
grep -q "RESULT TUDO CERTO" "$tmp/rollback.txt" || { echo "FALHOU: o bloco de prova em rollback não deu TUDO CERTO"; cat "$tmp/rollback.txt"; exit 1; }
[ "$(um "$contagem")" = "$antes_rb" ] || { echo "FALHOU: o bloco de prova deixou alguma coisa escrita"; exit 1; }
echo "OK  PROVA EM ROLLBACK: deu TUDO CERTO e não deixou nada escrito (cartões/linhas da carteira/tentativas/avisos/saldos/definições iguais: $antes_rb)"

echo "== corrida: 12 resgates do mesmo cartao ao mesmo tempo"
pg "-d prova_b14" < "$aqui/prova_b14_corrida_antes.sql" > "$tmp/codigo.txt"
codigo="$(tr -d '[:space:]' < "$tmp/codigo.txt")"
contas=(a0000000-0000-0000-0000-00000000000a b0000000-0000-0000-0000-00000000000b c0000000-0000-0000-0000-00000000000c)
portao
for i in $(seq 1 12); do
  uid="${contas[$((i % 3))]}"
  em_paralelo "$tmp/corrida_$i.txt" "$uid" authenticated "select public.cartao_presente_resgatar('$codigo') ->> 'ok';"
done
wait
certos="$(conta 'corrida_*.txt' '^true$')"
echo "resgates aceites em 12 ao mesmo tempo: $certos"
pg "-d prova_b14 -v certos=$certos" < "$aqui/prova_b14_corrida_depois.sql"

echo "== corridas do revisor (C3, C2, C4, C5)"
pg "-d prova_b14" < "$aqui/prova_b14_corridas_revisor_antes.sql" > "$tmp/c4_cartoes.txt"
# C3: a mesma conta (t22), 8 compras de 5,00 € ao mesmo tempo, limite 3 por dia
portao
for i in $(seq 1 8); do
  em_paralelo "$tmp/c3_$i.txt" "" service_role "select public.cartao_presente_criar('22000000-0000-0000-0000-000000000022', 500, 'card') ->> 'ok';"
done
wait
c3="$(conta 'c3_*.txt' '^true$')"
echo "C3 compras aceites em 8 ao mesmo tempo (limite 3): $c3"
# C2: 10 contas diferentes (t07..t16), 10,00 € cada, com espaço para UM no teto do dia
um "update public.platform_settings set value = '50'::jsonb where key = 'cartao_presente_compras_dia';" >/dev/null
portao
for i in $(seq 7 16); do
  uid="22000000-0000-0000-0000-0000000000$(printf '%02d' "$i")"
  em_paralelo "$tmp/c2_$i.txt" "" service_role "select public.cartao_presente_criar('$uid', 1000, 'card') ->> 'ok';"
done
wait
c2="$(conta 'c2_*.txt' '^true$')"
echo "C2 compras aceites em 10 ao mesmo tempo (cabe 1 no teto): $c2"
# C4: para cada um dos 6 cartões pagos, ao mesmo tempo: uma conta resgata e o admin pede a devolução
portao
while read -r i resgata id codigo4; do
  [ -n "$i" ] || continue
  em_paralelo "$tmp/c4_resgate_$i.txt" "$resgata" authenticated "select public.cartao_presente_resgatar('$codigo4') ->> 'ok';"
  em_paralelo "$tmp/c4_pedido_$i.txt" "40000000-0000-0000-0000-000000000004" authenticated "select public.admin_cartao_presente_pedir_reembolso('$id'::uuid, 'corrida do revisor') ->> 'ok';"
done < "$tmp/c4_cartoes.txt"
wait
c4r="$(conta 'c4_resgate_*.txt' '^true$')"
c4p="$(conta 'c4_pedido_*.txt' '^true$')"
echo "C4 em 6 cartões: resgates aceites $c4r, pedidos de devolução aceites $c4p"
# C5: 8 créditos diretos na carteira de t23 com a MESMA chave, ao mesmo tempo
portao
for i in $(seq 1 8); do
  em_paralelo "$tmp/c5_$i.txt" "" service_role "select public.wallet_credit_generic('22000000-0000-0000-0000-000000000023', 700, 'gift_card', 'corrida do revisor', null, 'gift_card:corrida-do-revisor');"
done
wait
c5ok="$(conta 'c5_*.txt' '"credited_cents": 700')"
c5ja="$(conta 'c5_*.txt' 'already_credited')"
c5erro="$(conta 'c5_*.txt' 'ERROR')"
echo "C5 em 8 créditos com a mesma chave: creditou $c5ok, já creditado $c5ja, recusados pela base $c5erro"
pg "-d prova_b14 -v c2=$c2 -v c3=$c3 -v c4_resgates=$c4r -v c4_pedidos=$c4p -v c5_ok=$c5ok -v c5_ja=$c5ja -v c5_erro=$c5erro" \
  < "$aqui/prova_b14_corridas_revisor_depois.sql"

echo "== REVERSAO com linhas gift_card na carteira"
linhas="$(um "select count(*) || ' linhas, ' || sum(amount_cents) || ' cêntimos' from public.wallet_transactions where kind = 'gift_card'")"
# (só na base de brincar: os cartões pagos por resgatar passam a expirados para a trava deixar passar)
um "update public.cartoes_presente set estado = 'expirado', expirado_em = now() where estado = 'pago';" >/dev/null
pg "-d prova_b14" < "$aqui/reverter_b14.sql" 2> "$tmp/reverter2.txt"
grep -q "linhas gift_card na carteira" "$tmp/reverter2.txt" || { echo "FALHOU: o reverter não avisou das linhas gift_card"; cat "$tmp/reverter2.txt"; exit 1; }
[ "$(um "select count(*) from pg_class where relnamespace = 'public'::regnamespace and relname in ('cartoes_presente', 'pedido_presentes', 'cartao_presente_tentativas')")" = "0" ] \
  || { echo "FALHOU: sobraram tabelas"; exit 1; }
[ "$(um "select count(*) from pg_proc where pronamespace = 'public'::regnamespace and (proname like '%presente%' or proname like '\_b14\_%')")" = "0" ] \
  || { echo "FALHOU: sobraram funções do bloco"; exit 1; }
[ "$(um "select count(*) || ' linhas, ' || sum(amount_cents) || ' cêntimos' from public.wallet_transactions where kind = 'gift_card'")" = "$linhas" ] \
  || { echo "FALHOU: a reversão mexeu nas linhas da carteira"; exit 1; }
[ "$(um "select pronargs from pg_proc where pronamespace = 'public'::regnamespace and proname = 'wallet_credit_generic'")" = "6" ] \
  || { echo "FALHOU: a função da carteira devia ter ficado a de 6 parâmetros"; exit 1; }
echo "OK  REVERSÃO com dinheiro já creditado: tabelas e funções do bloco saem; as $linhas gift_card da carteira ficam intactas, com a função de 6 parâmetros e o tipo gift_card"

rm -rf "$tmp"
pg "-d postgres -c 'drop database if exists prova_b14'" >/dev/null
echo "B14: TUDO CORRIDO ATE AO FIM"

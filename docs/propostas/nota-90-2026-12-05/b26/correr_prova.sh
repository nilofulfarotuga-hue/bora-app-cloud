#!/usr/bin/env bash
# B26 · corre a prova no Postgres LOCAL do contentor (nunca em produção).
#   service postgresql start
#   bash docs/propostas/nota-90-2026-12-05/b26/correr_prova.sh | tee docs/propostas/nota-90-2026-12-05/b26/saida_prova.txt
# 1. Cria a base descartável prova_b26, monta a base de brincar e aplica a PROPOSTA DUAS
#    vezes (prova que é idempotente e não precisa de DROP).
# 2. Afirmações de uma sessão (prova_b26.sql, tudo em ROLLBACK).
# 3. A CORRIDA: dois estafetas de teste (A e B), duas ligações reais ao mesmo tempo, a
#    carregar "Fico com este" no mesmo pedido. Só um pode ficar.
set -euo pipefail
aqui="$(cd "$(dirname "$0")" && pwd)"
raiz="$(cd "$aqui/../../../.." && pwd)"
proposta="$raiz/supabase/migrations/PROPOSTA_20261206_nota90_b26_pedidos_a_espera.sql"
pg() { su postgres -c "psql -X -q -v ON_ERROR_STOP=1 $*"; }
q() { su postgres -c "psql -X -At -v ON_ERROR_STOP=1 -d prova_b26 -c \"$1\""; }
A=aaaaaaaa-0000-0000-0000-00000000000a
B=bbbbbbbb-0000-0000-0000-00000000000b

echo "== impressão digital da PROPOSTA (sha256)"
sha256sum "$proposta" | sed "s#$raiz/##"
echo "== DROP/REVOKE na PROPOSTA (tem de ser 0)"
grep -ciE '^\s*(drop|revoke)\b' "$proposta" || true

pg "-d postgres -c 'drop database if exists prova_b26'" >/dev/null
pg "-d postgres -c 'create database prova_b26'" >/dev/null
pg "-d prova_b26" < "$aqui/00_base_local.sql"
echo "== PROPOSTA, 1.a vez"
pg "-d prova_b26" < "$proposta"
echo "== PROPOSTA, 2.a vez (idempotente)"
pg "-d prova_b26" < "$proposta"
echo "== interruptor depois de aplicar: $(q "select value from platform_settings where key='feature_pedidos_a_espera'")"

echo "== afirmações de uma sessão (em ROLLBACK)"
pg "-d prova_b26" < "$aqui/prova_b26.sql" 2>&1 | sed 's/^psql:[^ ]* NOTICE:  /  /'

echo "== CORRIDA: dois estafetas a carregar ao mesmo tempo"
q "update platform_settings set value='true'::jsonb where key='feature_pedidos_a_espera'" >/dev/null

# Uma ligação por estafeta. Acorda à mesma hora (pg_sleep_until), carrega "Fico com este",
# e segura a transação $3 segundos antes de confirmar (0 = corrida pura).
carregar() { # uid pedido segurar acordar
  su postgres -c "psql -X -At -v ON_ERROR_STOP=1 -d prova_b26" <<SQL
begin;
set local role authenticated;
select set_config('request.jwt.claim.sub', '$1', true);
select pg_sleep_until('$4'::timestamptz);
select '$1' || ' ' || coalesce(public.estafeta_fico_com_este('$2')->>'error', 'FICOU') || ' ' || to_char(clock_timestamp(), 'HH24:MI:SS.MS');
select pg_sleep($3);
commit;
SQL
}

falhas=0
for ronda in $(seq 1 20); do
  pedido="R$ronda"
  q "insert into orders (id, status, service_type, vendor_name, pickup_lat, pickup_lng, driver_earnings, distance_km, dispatch_calling_since, restaurant_id) values ('$pedido', 'callingDriver', 'restaurant', 'Corrida', 40.5380, -7.2690, 4.20, 2.0, now(), 'loja-r')" >/dev/null
  segurar=$([ "$ronda" -le 10 ] && echo 0 || echo 0.3)
  acordar="$(date -u -d '+0.8 seconds' '+%Y-%m-%d %H:%M:%S.%N+00')"
  carregar "$A" "$pedido" "$segurar" "$acordar" > "/tmp/b26_a_$ronda" &
  carregar "$B" "$pedido" "$segurar" "$acordar" > "/tmp/b26_b_$ronda" &
  wait
  ficou=$(q "select count(*) from pedidos_a_espera_registo where order_id='$pedido' and resultado='ficou'")
  perdeu=$(q "select count(*) from pedidos_a_espera_registo where order_id='$pedido' and resultado='ja_tem_estafeta'")
  dono=$(q "select coalesce(assigned_driver_id,'ninguém') || ' ' || status from orders where id='$pedido'")
  printf 'ronda %2s (segura %ss): %s | %s | ficou=%s ja_tem_estafeta=%s | pedido: %s\n' \
    "$ronda" "$segurar" "$(grep -E ' [0-9]{2}:[0-9]{2}:' "/tmp/b26_a_$ronda")" "$(grep -E ' [0-9]{2}:[0-9]{2}:' "/tmp/b26_b_$ronda")" "$ficou" "$perdeu" "$dono"
  if [ "$ficou" != 1 ] || [ "$perdeu" != 1 ]; then falhas=$((falhas+1)); fi
  # Entrega feita: o estafeta volta a ficar livre para a ronda seguinte.
  q "update orders set status='delivered' where id='$pedido' and assigned_driver_id is not null" >/dev/null
  rm -f "/tmp/b26_a_$ronda" "/tmp/b26_b_$ronda"
done

echo "== TRINCO: A segura 2 s; B carrega 0,5 s depois e tem de ESPERAR pela tranca"
q "insert into orders (id, status, service_type, vendor_name, pickup_lat, pickup_lng, driver_earnings, distance_km, dispatch_calling_since, restaurant_id) values ('T-trinco', 'callingDriver', 'restaurant', 'Trinco', 40.5380, -7.2690, 4.20, 2.0, now(), 'loja-r')" >/dev/null
t0="$(date -u -d '+0.8 seconds' '+%Y-%m-%d %H:%M:%S.%N+00')"
t1="$(date -u -d "$t0 + 0.5 seconds" '+%Y-%m-%d %H:%M:%S.%N+00')"
carregar "$A" T-trinco 2 "$t0" > /tmp/b26_ta &
carregar "$B" T-trinco 0 "$t1" > /tmp/b26_tb &
wait
echo "  A: $(grep -E ' [0-9]{2}:[0-9]{2}:' /tmp/b26_ta)   (acordou $t0)"
echo "  B: $(grep -E ' [0-9]{2}:[0-9]{2}:' /tmp/b26_tb)   (acordou $t1)"
grep -q 'FICOU' /tmp/b26_ta || falhas=$((falhas+1))
grep -q 'ja_tem_estafeta' /tmp/b26_tb || falhas=$((falhas+1))
rm -f /tmp/b26_ta /tmp/b26_tb

echo "== MESMO estafeta, dois aparelhos: A carrega em dois favores ao mesmo tempo (só um pode ficar)"
q "update orders set status='delivered' where assigned_driver_id='$A' and status in ('driverAccepted','pickedUp','onTheWay')" >/dev/null
for f in F1 F2; do
  q "insert into orders (id, status, service_type, vendor_name, pickup_lat, pickup_lng, driver_earnings, distance_km, dispatch_calling_since) values ('$f', 'callingDriver', 'errand', 'Favor $f', 40.5380, -7.2690, 5.00, 1.0, now())" >/dev/null
done
t0="$(date -u -d '+0.8 seconds' '+%Y-%m-%d %H:%M:%S.%N+00')"
carregar "$A" F1 0.3 "$t0" > /tmp/b26_f1 &
carregar "$A" F2 0.3 "$t0" > /tmp/b26_f2 &
wait
echo "  F1: $(grep -E ' [0-9]{2}:[0-9]{2}:' /tmp/b26_f1)"
echo "  F2: $(grep -E ' [0-9]{2}:[0-9]{2}:' /tmp/b26_f2)"
nf=$(cat /tmp/b26_f1 /tmp/b26_f2 | grep -c ' FICOU ' || true)
no=$(cat /tmp/b26_f1 /tmp/b26_f2 | grep -c ' estafeta_ocupado ' || true)
echo "  ficou=$nf estafeta_ocupado=$no"
if [ "$nf" != 1 ] || [ "$no" != 1 ]; then falhas=$((falhas+1)); fi
rm -f /tmp/b26_f1 /tmp/b26_f2

echo "== painel admin depois da corrida"
q "select set_config('request.jwt.claim.sub','$A',false), set_config('prova.admin','1',false); select admin_pedidos_a_espera_painel(1)->'totais'" | tail -1

echo "== resultado: $falhas falhas em 22 corridas"
[ "$falhas" = 0 ] && echo "PRONTO B26: em todas as corridas só um estafeta ficou com o pedido."
pg "-d postgres -c 'drop database if exists prova_b26'" >/dev/null
[ "$falhas" = 0 ]

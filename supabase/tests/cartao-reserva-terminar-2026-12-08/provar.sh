#!/usr/bin/env bash
# Prova da migração 20261208120000 num Postgres LOCAL (nunca produção).
#   sudo -u postgres bash supabase/tests/cartao-reserva-terminar-2026-12-08/provar.sh
# Monta a base de brincar com o texto NO AR das funções, prova que SEM a migração o pedido reservado
# rebenta no portão, aplica a 20261130202908 (gatilho da reserva) e a migração nova DUAS vezes, e corre
# as provas.
set -euo pipefail
aqui="$(cd "$(dirname "$0")" && pwd)"
mig="$(cd "$aqui/../../migrations" && pwd)"
db="${PROVA_DB:-bora_prova_1208}"
psql -v ON_ERROR_STOP=1 -q -d postgres -c "DROP DATABASE IF EXISTS $db" -c "CREATE DATABASE $db"
p() { psql -v ON_ERROR_STOP=1 -q -d "$db" "$@"; }
p -f "$aqui/00_base_de_brincar.sql"
p -f "$mig/20261130202908_cartao_reserva_cobrar_depois.sql"

# Antes: o pedido reservado não sai de 'created' (é o bloqueador achado a 08/12).
p -c "INSERT INTO orders (id, payment_method, payment_status, is_partner_store, service_type) VALUES ('antes','card','authorized',true,'restaurant')"
if p -c "UPDATE orders SET status='preparing' WHERE id='antes'" 2>/tmp/antes.err; then
  echo "ERRO: sem a migração o portão devia recusar"; exit 1
fi
grep -q PAYMENT_NOT_CONFIRMED /tmp/antes.err && echo "antes da migração: PAYMENT_NOT_CONFIRMED (bloqueador confirmado)"

for volta in 1 2; do
  p -f "$mig/20261208120000_cartao_reserva_portoes_que_faltavam.sql"
  echo "migração aplicada (volta $volta)"
done
p -f "$aqui/10_provas.sql"

#!/usr/bin/env bash
# Prova das migrações da missão cancelar-escolha-reserva-2026-11-30 num Postgres LOCAL (nunca produção).
#
#   PGHOST=/caminho/do/socket PGPORT=54329 PGUSER=postgres bash supabase/tests/cancelar-escolha-reserva-2026-11-30/provar.sh
#
# Cria a base "bora_prova" do zero, monta a base de brincar, cria as DUAS funções reais dos portões
# tiradas das migrações do repo (para o replace ser provado contra o texto verdadeiro), aplica as três
# migrações da missão DUAS vezes (repetir não pode estragar) e corre as provas.
set -euo pipefail
aqui="$(cd "$(dirname "$0")" && pwd)"
raiz="$(cd "$aqui/../../.." && pwd)"
mig="$raiz/supabase/migrations"
db="${PROVA_DB:-bora_prova}"

psql -v ON_ERROR_STOP=1 -q -d postgres -c "DROP DATABASE IF EXISTS $db" -c "CREATE DATABASE $db"
p() { psql -v ON_ERROR_STOP=1 -q -d "$db" "$@"; }

p -f "$aqui/00_base_de_brincar.sql"

# As funções verdadeiras, tal como estão nas migrações (o corpo não é validado ao criar: as tabelas
# que elas leem não precisam de existir aqui).
awk '/^create or replace function public.agendados_nao_parceiros_despachar\(\)/{f=1} f{print} f&&/^\$function\$;?$/&&++n==1{exit}' \
  "$mig/20261108235044_m2_agendado_chamar_pelo_tempo_de_estrada.sql" > /tmp/prova_agendados.sql
awk '/^CREATE OR REPLACE FUNCTION public.fn_orders_encomenda_telefone_porteiro\(\)/{f=1} f{print} f&&/^END \$f\$;$/{exit}' \
  "$mig/20261004110000_lojas_encomenda_por_telefone.sql" > /tmp/prova_porteiro.sql
grep -q "payment_status = 'paid'" /tmp/prova_agendados.sql
grep -q "<> 'paid' THEN" /tmp/prova_porteiro.sql
p -c "SET check_function_bodies = off" -f /tmp/prova_agendados.sql -f /tmp/prova_porteiro.sql

for volta in 1 2; do
  for m in 20261130060000_cancelar_destino_do_reembolso.sql \
           20261130061000_cartao_reserva_cobrar_depois.sql \
           20261130062000_cartao_reserva_portoes_aceitam_reservado.sql; do
    echo "== aplicar ($volta.ª vez) $m"
    p -1 -f "$mig/$m"
  done
done

psql -v ON_ERROR_STOP=1 -d "$db" -f "$aqui/10_provas.sql"

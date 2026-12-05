#!/usr/bin/env bash
# B6 · corre a prova no Postgres 16 LOCAL do contentor (nunca em produção).
#   bash docs/propostas/nota-90-2026-12-05/b6/correr_prova.sh
# Cria a base descartável prova_b6, monta a base de brincar, aplica a PROPOSTA
# DUAS vezes (prova que é idempotente) e corre as afirmações.
set -euo pipefail
aqui="$(cd "$(dirname "$0")" && pwd)"
raiz="$(cd "$aqui/../../../.." && pwd)"
proposta="$raiz/supabase/migrations/PROPOSTA_20261205_nota90_b6_avaliacoes_cliente.sql"
pg() { su postgres -c "psql -X -q -v ON_ERROR_STOP=1 $*"; }
pg "-d postgres -c 'drop database if exists prova_b6'" >/dev/null
pg "-d postgres -c 'create database prova_b6'" >/dev/null
pg "-d prova_b6" < "$aqui/00_base_local.sql"
echo "== PROPOSTA, 1.a vez"
pg "-d prova_b6" < "$proposta"
echo "== PROPOSTA, 2.a vez (idempotente)"
pg "-d prova_b6" < "$proposta"
echo "== afirmacoes"
pg "-d prova_b6" < "$aqui/prova_b6.sql"
pg "-d postgres -c 'drop database if exists prova_b6'" >/dev/null

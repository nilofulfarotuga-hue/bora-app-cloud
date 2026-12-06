#!/usr/bin/env bash
# B21 · corre a prova no Postgres LOCAL do contentor (nunca em produção).
#   service postgresql start
#   bash docs/propostas/nota-90-2026-12-05/b21/correr_prova.sh
# Cria a base descartável prova_b21, monta a base de brincar, aplica a
# PROPOSTA duas vezes (prova que é idempotente) e corre as afirmações.
set -euo pipefail
aqui="$(cd "$(dirname "$0")" && pwd)"
raiz="$(cd "$aqui/../../../.." && pwd)"
proposta="$raiz/supabase/migrations/PROPOSTA_20261206_nota90_b21_horarios_especiais.sql"
pg() { su postgres -c "psql -X -q -v ON_ERROR_STOP=1 $*"; }
pg "-d postgres -c 'drop database if exists prova_b21'" >/dev/null
pg "-d postgres -c 'create database prova_b21'" >/dev/null
pg "-d prova_b21" < "$aqui/00_base_local.sql"
echo "== PROPOSTA, 1.a vez"
pg "-d prova_b21" < "$proposta"
echo "== PROPOSTA, 2.a vez (idempotente)"
pg "-d prova_b21" < "$proposta"
echo "== afirmacoes"
pg "-d prova_b21" < "$aqui/prova_b21.sql"
pg "-d postgres -c 'drop database if exists prova_b21'" >/dev/null

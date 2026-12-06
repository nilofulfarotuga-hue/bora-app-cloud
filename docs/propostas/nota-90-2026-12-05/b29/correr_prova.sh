#!/usr/bin/env bash
# B29 · corre a prova no Postgres 16 LOCAL do contentor (nunca em produção).
#   bash docs/propostas/nota-90-2026-12-05/b29/correr_prova.sh
# Cria a base descartável prova_b29, monta a base de brincar, aplica a PROPOSTA
# DUAS vezes (prova que é idempotente), corre as afirmações (todas dentro de uma
# transação que acaba em ROLLBACK) e depois o REVERTER.
set -euo pipefail
aqui="$(cd "$(dirname "$0")" && pwd)"
raiz="$(cd "$aqui/../../../.." && pwd)"
proposta="$raiz/supabase/migrations/PROPOSTA_20261206_nota90_b29_porta_certa.sql"
pg() { su postgres -c "psql -X -q -v ON_ERROR_STOP=1 $*"; }
pg "-d postgres -c 'drop database if exists prova_b29'" >/dev/null
pg "-d postgres -c 'create database prova_b29'" >/dev/null
pg "-d prova_b29" < "$aqui/00_base_local.sql"
echo "== PROPOSTA, 1.a vez"
pg "-d prova_b29" < "$proposta"
echo "== PROPOSTA, 2.a vez (idempotente)"
pg "-d prova_b29" < "$proposta"
echo "== afirmacoes (em rollback)"
pg "-d prova_b29" < "$aqui/prova_b29.sql"
echo "== REVERTER"
pg "-d prova_b29" < "$aqui/REVERTER_b29.sql"
pg "-d prova_b29 -At" < "$aqui/depois_reverter.sql"
pg "-d postgres -c 'drop database if exists prova_b29'" >/dev/null

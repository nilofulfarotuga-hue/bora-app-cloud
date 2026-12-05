#!/usr/bin/env bash
# B9 · corre a prova no Postgres 16 LOCAL do contentor (nunca em produção).
#   bash docs/propostas/nota-90-2026-12-05/b9/correr_prova.sh
# Cria a base descartável prova_b9, monta a base de brincar, aplica a PROPOSTA,
# grava as escolhas do admin, aplica a PROPOSTA outra vez (prova que é
# idempotente e que não desfaz o que o admin gravou) e corre as afirmações.
set -euo pipefail
aqui="$(cd "$(dirname "$0")" && pwd)"
raiz="$(cd "$aqui/../../../.." && pwd)"
proposta="$raiz/supabase/migrations/PROPOSTA_20261205_nota90_b9_descobrir.sql"
pg() { su postgres -c "psql -X -q -v ON_ERROR_STOP=1 $*"; }
pg "-d postgres -c 'drop database if exists prova_b9'" >/dev/null
pg "-d postgres -c 'create database prova_b9'" >/dev/null
pg "-d prova_b9" < "$aqui/00_base_local.sql"
echo "== PROPOSTA, 1.a vez"
pg "-d prova_b9" < "$proposta"
echo "== escolhas do admin"
pg "-d prova_b9" < "$aqui/01_escolhas_do_admin.sql" >/dev/null
echo "== PROPOSTA, 2.a vez (idempotente)"
pg "-d prova_b9" < "$proposta"
echo "== afirmacoes"
pg "-d prova_b9" < "$aqui/prova_b9.sql"
pg "-d postgres -c 'drop database if exists prova_b9'" >/dev/null

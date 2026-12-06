#!/usr/bin/env bash
# B19 · corre a prova no Postgres 16 LOCAL do contentor (nunca em produção).
#   bash docs/propostas/nota-90-2026-12-05/b19/correr_prova.sh > docs/propostas/nota-90-2026-12-05/b19/saida_prova.txt 2>&1
# Cria a base descartável prova_b19, monta a base de brincar, aplica a PROPOSTA DUAS vezes
# (prova que é idempotente), corre as afirmações, corre o bloco "COMO SE REVERTE" tal como
# está escrito no cabeçalho da PROPOSTA e volta a aplicá-la por cima.
set -euo pipefail
aqui="$(cd "$(dirname "$0")" && pwd)"
raiz="$(cd "$aqui/../../../.." && pwd)"
proposta="$raiz/supabase/migrations/PROPOSTA_20261206_nota90_b19_talao_cozinha.sql"
prova="$aqui/prova_b19.sql"
pg() { su postgres -c "psql -X -q -v ON_ERROR_STOP=1 $*"; }

# As linhas de reverter, tiradas do cabeçalho da PROPOSTA (sem o "--   " da frente).
reverter() {
  sed -n '/^-- COMO SE REVERTE/,/^-- PROVA LOCAL/p' "$proposta" | sed '1d;$d' | sed 's/^--   //; s/^--$//'
}

pg "-d postgres -c 'drop database if exists prova_b19'" >/dev/null
pg "-d postgres -c 'create database prova_b19'" >/dev/null
pg "-d prova_b19" < "$aqui/00_base_local.sql"
echo "== PROPOSTA, 1.a vez"
pg "-d prova_b19" < "$proposta"
echo "== PROPOSTA, 2.a vez (idempotente)"
pg "-d prova_b19" < "$proposta"
echo "== afirmacoes"
{
  sed -n '1,/^-- @@REVERTER@@/p' "$prova"
  reverter
  sed -n '/^-- @@REVERTER@@/,/^-- @@PROPOSTA@@/p' "$prova" | sed '1d'
  cat "$proposta"
  sed -n '/^-- @@PROPOSTA@@/,$p' "$prova" | sed '1d'
} | pg "-d prova_b19"
pg "-d postgres -c 'drop database if exists prova_b19'" >/dev/null
echo "== FIM: tudo a passar"

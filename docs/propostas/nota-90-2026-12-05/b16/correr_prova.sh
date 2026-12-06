#!/usr/bin/env bash
# B16 · corre a prova no Postgres 16 LOCAL do contentor (nunca em produção).
#   service postgresql start
#   bash docs/propostas/nota-90-2026-12-05/b16/correr_prova.sh | tee docs/propostas/nota-90-2026-12-05/b16/saida_prova.txt
# Cria a base descartável prova_b16, monta a base de brincar, mete a amostra
# real da Jyosmi, aplica a PROPOSTA duas vezes (prova que é idempotente) e
# corre as afirmações.
set -euo pipefail
aqui="$(cd "$(dirname "$0")" && pwd)"
raiz="$(cd "$aqui/../../../.." && pwd)"
proposta="$raiz/supabase/migrations/PROPOSTA_20261206_nota90_b16_saude_loja.sql"
pg() { su postgres -c "psql -X -q -v ON_ERROR_STOP=1 $*"; }
pg "-d postgres -c 'drop database if exists prova_b16'" >/dev/null
pg "-d postgres -c 'create database prova_b16'" >/dev/null
pg "-d prova_b16" < "$aqui/00_base_local.sql"
pg "-d prova_b16" < "$aqui/01_amostra_jyosmi.sql"
echo "== PROPOSTA, 1.a vez"
pg "-d prova_b16" < "$proposta"
echo "== PROPOSTA, 2.a vez (idempotente)"
pg "-d prova_b16" < "$proposta"
echo "== afirmacoes"
pg "-d prova_b16" < "$aqui/prova_b16.sql"
pg "-d postgres -c 'drop database if exists prova_b16'" >/dev/null

#!/usr/bin/env bash
# B0.1 · corre a prova no Postgres 16 LOCAL do contentor (nunca em produção).
#   bash docs/propostas/nota-90-2026-12-05/b01/correr_prova.sh
# Cria a base descartável prova_b01, monta a base de brincar, aplica a PROPOSTA
# DUAS vezes (prova que é idempotente) e corre as afirmações.
set -euo pipefail
aqui="$(cd "$(dirname "$0")" && pwd)"
raiz="$(cd "$aqui/../../../.." && pwd)"
proposta="$raiz/supabase/migrations/PROPOSTA_20261205_nota90_b01_visual_v2.sql"
pg() { su postgres -c "psql -X -q -v ON_ERROR_STOP=1 $*"; }
pg "-d postgres -c 'drop database if exists prova_b01'" >/dev/null
pg "-d postgres -c 'create database prova_b01'" >/dev/null
pg "-d prova_b01" < "$aqui/00_base_local.sql"
echo "== PROPOSTA, 1.a vez"
pg "-d prova_b01" < "$proposta"
echo "== PROPOSTA, 2.a vez (idempotente)"
pg "-d prova_b01" < "$proposta"
echo "== afirmacoes"
# a PROPOSTA é lida pelo postgres a partir de uma cópia em /tmp (o utilizador
# postgres não lê a pasta do repositório)
copia="$(mktemp /tmp/prova_b01_XXXXXX.sql)"
cp "$proposta" "$copia" && chmod 644 "$copia"
pg "-d prova_b01 -v proposta=$copia" < "$aqui/prova_b01.sql"
rm -f "$copia"
pg "-d postgres -c 'drop database if exists prova_b01'" >/dev/null

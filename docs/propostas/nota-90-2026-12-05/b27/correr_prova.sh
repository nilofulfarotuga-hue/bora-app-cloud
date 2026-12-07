#!/usr/bin/env bash
# B27 · corre a prova no Postgres LOCAL do contentor (nunca em produção).
#   service postgresql start
#   bash docs/propostas/nota-90-2026-12-05/b27/correr_prova.sh | tee docs/propostas/nota-90-2026-12-05/b27/saida_prova.txt
# 1. Cria a base descartável prova_b27, monta a base de brincar e aplica a PROPOSTA DUAS
#    vezes (prova que é idempotente e não precisa de DROP).
# 2. Afirmações numa sessão (prova_b27.sql, tudo em ROLLBACK).
set -euo pipefail
aqui="$(cd "$(dirname "$0")" && pwd)"
raiz="$(cd "$aqui/../../../.." && pwd)"
proposta="$raiz/supabase/migrations/PROPOSTA_20261206_nota90_b27_agenda_estafeta.sql"
pg() { su postgres -c "psql -X -q -v ON_ERROR_STOP=1 $*"; }
q() { su postgres -c "psql -X -At -v ON_ERROR_STOP=1 -d prova_b27 -c \"$1\""; }

echo "== impressão digital da PROPOSTA (sha256 e md5)"
sha256sum "$proposta" | sed "s#$raiz/##"
md5sum "$proposta" | sed "s#$raiz/##"
echo "== DROP/REVOKE na PROPOSTA (tem de ser 0)"
grep -ciE '^\s*(drop|revoke)\b' "$proposta" || true

pg "-d postgres -c 'drop database if exists prova_b27'" >/dev/null
pg "-d postgres -c 'create database prova_b27'" >/dev/null
pg "-d prova_b27" < "$aqui/00_base_local.sql"
echo "== PROPOSTA, 1.a vez"
pg "-d prova_b27" < "$proposta"
echo "== PROPOSTA, 2.a vez (idempotente)"
pg "-d prova_b27" < "$proposta"
echo "== interruptor depois de aplicar: $(q "select value from platform_settings where key='feature_agenda_estafeta'") · dias à frente: $(q "select value from platform_settings where key='agenda_estafeta_max_dias'")"
echo "== RLS da estafeta_agenda: $(q "select relrowsecurity from pg_class where relname='estafeta_agenda'") · políticas: $(q "select count(*) from pg_policies where tablename='estafeta_agenda'")"

echo "== afirmações (em ROLLBACK)"
pg "-d prova_b27" < "$aqui/prova_b27.sql" 2>&1 | sed 's/^psql:[^ ]* NOTICE:  /  /'

echo "== depois do ROLLBACK: marcações na tabela = $(q "select count(*) from estafeta_agenda") · interruptor = $(q "select value from platform_settings where key='feature_agenda_estafeta'")"
pg "-d postgres -c 'drop database if exists prova_b27'" >/dev/null

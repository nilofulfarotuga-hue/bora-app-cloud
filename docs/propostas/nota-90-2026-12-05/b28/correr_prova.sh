#!/usr/bin/env bash
# B28 · corre a prova no Postgres LOCAL do contentor (nunca em produção).
#   service postgresql start
#   bash docs/propostas/nota-90-2026-12-05/b28/correr_prova.sh | tee docs/propostas/nota-90-2026-12-05/b28/saida_prova.txt
# 1. Cria a base descartável prova_b28, monta a base de brincar e aplica a PROPOSTA DUAS
#    vezes (prova que é idempotente e não precisa de DROP).
# 2. Afirmações numa sessão, tudo em ROLLBACK (prova_b28.sql), com as perguntas reais.
set -euo pipefail
aqui="$(cd "$(dirname "$0")" && pwd)"
raiz="$(cd "$aqui/../../../.." && pwd)"
proposta="$raiz/supabase/migrations/PROPOSTA_20261206_nota90_b28_ajuda_ia_estafeta.sql"
pg() { su postgres -c "psql -X -q -v ON_ERROR_STOP=1 $*"; }
q() { su postgres -c "psql -X -At -v ON_ERROR_STOP=1 -d prova_b28 -c \"$1\""; }

echo "== impressão digital da PROPOSTA (sha256 e md5)"
sha256sum "$proposta" | sed "s#$raiz/##"
md5sum "$proposta" | sed "s#$raiz/##"
echo "== linhas de código que começam por DROP, REVOKE ou ALTER FUNCTION (tem de ser 0)"
grep -v '^\s*--' "$proposta" | grep -ciE '^\s*(drop|revoke|alter function)\b' || true

pg "-d postgres -c 'drop database if exists prova_b28'" >/dev/null
pg "-d postgres -c 'create database prova_b28'" >/dev/null
pg "-d prova_b28" < "$aqui/00_base_local.sql"
echo "== PROPOSTA, 1.a vez"
pg "-d prova_b28" < "$proposta"
echo "== PROPOSTA, 2.a vez (idempotente)"
pg "-d prova_b28" < "$proposta"
echo "== depois de aplicar duas vezes: regras=$(q "select count(*) from ajuda_estafeta_regras") politicas=$(q "select count(*) from pg_policies where tablename like 'ajuda_estafeta_%'") robo_haiku=$(q "select value->'edge-ajuda-estafeta'->>'modelo' from platform_settings where key='claude_robos'") interruptor=$(q "select value from platform_settings where key='feature_ajuda_ia_estafeta'")"

echo "== afirmações numa sessão (em ROLLBACK)"
pg "-d prova_b28" < "$aqui/prova_b28.sql" 2>&1 | sed 's/^psql:[^ ]* NOTICE:  /  /'

pg "-d postgres -c 'drop database prova_b28'" >/dev/null
echo "== fim: base descartável apagada"

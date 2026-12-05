#!/usr/bin/env bash
# nota-90 B12 — corre a prova local da proposta num Postgres de usar e deitar fora.
# Uso: PGHOST=<pasta do socket> PGPORT=<porta> PGUSER=postgres ./02_correr_prova_local.sh
# Nunca apontar isto a produção: o ficheiro 00 cria papéis e esquemas de raiz.
set -euo pipefail
AQUI="$(cd "$(dirname "$0")" && pwd)"
RAIZ="$(cd "$AQUI/../../../../.." && pwd)"
PROPOSTA="$RAIZ/supabase/migrations/PROPOSTA_20261205_nota90_b12_notificacoes_preferencias.sql"
BD="b12_prova_$$"
BLOCO="$(mktemp)"
REVERTER="$(mktemp)"
SAIDA="$(mktemp)"
# o bloco DO $prova$ ... $prova$ vive em comentário no cabeçalho da proposta: tira-se tal e qual
awk '/^--   do \$prova\$/,/^--   end \$prova\$;/' "$PROPOSTA" | sed 's/^--   //' > "$BLOCO"
test -s "$BLOCO" || { echo "FALHOU: não encontrei o bloco de prova no cabeçalho da proposta"; exit 1; }
# o "COMO SE REVERTE" também vive em comentário no cabeçalho: corre-se tal e qual (a tabela fica, como lá diz)
awk '/^--   do \$rev\$/,/^--   delete from public.platform_settings/' "$PROPOSTA" | sed 's/^--   //' > "$REVERTER"
test -s "$REVERTER" || { echo "FALHOU: não encontrei o bloco de reversão no cabeçalho da proposta"; exit 1; }
psql -q -d postgres -c "drop role if exists anon" -c "drop role if exists authenticated" -c "drop role if exists service_role" >/dev/null 2>&1 || true
psql -q -d postgres -c "create database $BD"
limpar() {
  psql -q -d postgres -c "drop database if exists $BD" -c "drop role if exists anon" \
    -c "drop role if exists authenticated" -c "drop role if exists service_role" >/dev/null 2>&1 || true
  rm -f "$BLOCO" "$REVERTER" "$SAIDA"
}
trap limpar EXIT
psql -q -v ON_ERROR_STOP=1 -d "$BD" -f "$AQUI/00_base_local.sql"
psql -q -d "$BD" -v proposta="$PROPOSTA" -v bloco_prova="$BLOCO" -v reverter="$REVERTER" -f "$AQUI/01_prova_local.sql" > "$SAIDA" 2>&1 || { cat "$SAIDA"; exit 1; }
sed "s#$RAIZ/##g; s#psql:$BLOCO#psql:bloco_de_prova_do_cabecalho#g; s#psql:$REVERTER#psql:bloco_de_reversao_do_cabecalho#g" "$SAIDA"
grep -q 'ERROR:  RESULT {.*"veredicto": "PASSA"' "$SAIDA" || { echo "FALHOU: o bloco de prova do cabeçalho não deu PASSA"; exit 1; }
grep -q '== FIM: todas as verificações passaram ==' "$SAIDA" || { echo "FALHOU: a prova não chegou ao fim"; exit 1; }
echo "PROVA LOCAL: $(grep -c -E '^OK|NOTICE:  OK' "$SAIDA") verificações OK, 0 falhas; bloco do cabeçalho = PASSA"

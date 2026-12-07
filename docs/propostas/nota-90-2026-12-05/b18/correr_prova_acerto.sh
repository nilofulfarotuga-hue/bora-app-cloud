#!/usr/bin/env bash
# B18 · prova da linha no acerto COM as funções de acerto substituídas — PARA O DANILO CORRER À MÃO.
# O agente não a corre: a trava protege-banco recusa DDL em compute_*_settlement (mesmo local).
# Base descartável no Postgres LOCAL; nunca toca em produção.
#   service postgresql start
#   bash docs/propostas/nota-90-2026-12-05/b18/correr_prova_acerto.sh
set -euo pipefail
aqui="$(cd "$(dirname "$0")" && pwd)"
raiz="$(cd "$aqui/../../../.." && pwd)"
base=prova_b18_acerto
pg() { su postgres -c "psql -X -q -v ON_ERROR_STOP=1 $*"; }

pg "-d postgres -c 'drop database if exists $base'" >/dev/null
pg "-d postgres -c 'create database $base'" >/dev/null
pg "-d $base" < "$aqui/00_base_local.sql"
pg "-d $base" < "$aqui/_producao_funcoes_acerto.sql"
pg "-d $base" < "$raiz/supabase/migrations/PROPOSTA_20261206_nota90_b18_destaque_bora.sql"
# A linha "\ir .../PROPOSTA_..._destaque_acerto.sql" da prova é trocada pelo próprio ficheiro
# (o psql lê tudo pela entrada; o utilizador postgres não precisa de ler esta pasta).
junto="$(mktemp)"
python3 - "$aqui/prova_acerto.sql" "$raiz/supabase/migrations/PROPOSTA_20261206_nota90_b18_destaque_acerto.sql" "$junto" <<'PY'
import sys
prova, proposta, saida = sys.argv[1:4]
linhas = open(prova, encoding='utf-8').read().split('\n')
alvo = [i for i, l in enumerate(linhas) if l.startswith('\\ir ') and 'destaque_acerto.sql' in l]
assert len(alvo) == 1
linhas[alvo[0]] = open(proposta, encoding='utf-8').read()
open(saida, 'w', encoding='utf-8').write('\n'.join(linhas))
PY
saida="$(pg "-d $base" < "$junto" 2>&1)" || { echo "$saida"; rm -f "$junto"; exit 1; }
rm -f "$junto"
echo "$saida" | grep -E "OK |RESULT|FALHOU"
echo "$saida" | grep -q "RESULT acerto: desligado=igual_a_producao ligado=-12.00 loja_so_destaque=-5.00"
pg "-d postgres -c 'drop database if exists $base'" >/dev/null
echo "FIM: linha do acerto provada (rollback)"

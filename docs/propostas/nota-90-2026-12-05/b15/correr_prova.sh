#!/usr/bin/env bash
# B15 · corre a prova no Postgres 16 LOCAL do contentor (nunca em produção).
#   bash docs/propostas/nota-90-2026-12-05/b15/correr_prova.sh
# 1) Cria a base descartável prova_b15, monta a base de brincar, aplica a PROPOSTA
#    DUAS vezes (prova que é idempotente) e corre as afirmações.
# 2) Numa segunda base limpa, corre o bloco "PROVA EM ROLLBACK" tal como está escrito
#    (comentado) no fim da PROPOSTA e confirma que não deixa nada escrito.
set -euo pipefail
aqui="$(cd "$(dirname "$0")" && pwd)"
raiz="$(cd "$aqui/../../../.." && pwd)"
proposta="$raiz/supabase/migrations/PROPOSTA_20261205_nota90_b15_tempos_justos_garantia.sql"
pg() { su postgres -c "psql -X -q -v ON_ERROR_STOP=1 $*"; }

pg "-d postgres -c 'drop database if exists prova_b15'" >/dev/null
pg "-d postgres -c 'create database prova_b15'" >/dev/null
pg "-d prova_b15" < "$aqui/00_base_local.sql"
echo "== PROPOSTA, 1.a vez"
pg "-d prova_b15" < "$proposta"
echo "== PROPOSTA, 2.a vez (idempotente)"
pg "-d prova_b15" < "$proposta"
echo "== afirmacoes"
pg "-d prova_b15" < "$aqui/prova_b15.sql"
pg "-d postgres -c 'drop database if exists prova_b15'" >/dev/null

echo "== bloco PROVA EM ROLLBACK da PROPOSTA (numa base limpa, interruptores desligados)"
bloco="$(mktemp)"
chmod 644 "$bloco"
sed -n '/^-- do \$prova\$/,/^-- end \$prova\$;/p' "$proposta" | sed 's/^-- \{0,1\}//' > "$bloco"
test -s "$bloco"
pg "-d postgres -c 'drop database if exists prova_b15_rb'" >/dev/null 2>&1
pg "-d postgres -c 'create database prova_b15_rb'" >/dev/null
pg "-d prova_b15_rb" < "$aqui/00_base_local.sql" 2>/dev/null
pg "-d prova_b15_rb" < "$proposta" 2>/dev/null
saida_rb="$(pg "-d prova_b15_rb -v bloco=$bloco" < "$aqui/prova_rollback.sql" 2>&1)"
echo "$saida_rb" | sed "s#$bloco#bloco-da-proposta#"
echo "$saida_rb" | grep -q "RESULT pedidos_na_prova=2 atrasado=pago tokens=200 token_criado=t a_horas=sem linha (certo) segunda_corrida_pagos=0"
pg "-d postgres -c 'drop database if exists prova_b15_rb'" >/dev/null 2>&1
rm -f "$bloco"
echo "FIM: prova completa (afirmacoes + bloco de rollback)"

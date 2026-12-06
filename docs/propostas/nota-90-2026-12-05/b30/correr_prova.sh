#!/usr/bin/env bash
# B30 "Levantar já" · prova no Postgres 16 LOCAL do contentor (nunca em produção).
#   service postgresql start
#   bash docs/propostas/nota-90-2026-12-05/b30/correr_prova.sh
# 1) Base descartável prova_b30: base de brincar + dados + as 3 partes DUAS vezes
#    (prova que são idempotentes) + todas as afirmações (contas feitas à mão em DINHEIRO.md).
# 2) Base descartável prova_b30_rb: base + dados + 3 partes, corre o PROVA_EM_ROLLBACK_b30.sql
#    tal como a Claude.ai o vai correr em produção, e confirma que não ficou nada escrito.
set -euo pipefail
aqui="$(cd "$(dirname "$0")" && pwd)"
raiz="$(cd "$aqui/../../../.." && pwd)"
mig="$raiz/supabase/migrations"
partes=(
  "$mig/PROPOSTA_20261206_nota90_b30_parte1_tabela_definicoes.sql"
  "$mig/PROPOSTA_20261206_nota90_b30_parte2_acerto_desconta.sql"
  "$mig/PROPOSTA_20261206_nota90_b30_parte3_funcoes.sql"
)
pg() { su postgres -c "psql -X -q -v ON_ERROR_STOP=1 $*"; }

pg "-d postgres -c 'drop database if exists prova_b30'" >/dev/null
pg "-d postgres -c 'create database prova_b30'" >/dev/null
pg "-d prova_b30" < "$aqui/00_base_local.sql" >/dev/null
pg "-d prova_b30" < "$aqui/01_dados_prova.sql" >/dev/null
for volta in 1 2; do
  echo "== PROPOSTA (3 partes), ${volta}.a vez"
  for p in "${partes[@]}"; do pg "-d prova_b30" < "$p" >/dev/null; done
done
echo "== afirmacoes"
pg "-d prova_b30 -At" < "$aqui/prova_b30.sql"
pg "-d postgres -c 'drop database if exists prova_b30'" >/dev/null

echo "== PROVA_EM_ROLLBACK_b30.sql (numa base limpa, interruptor desligado)"
pg "-d postgres -c 'drop database if exists prova_b30_rb'" >/dev/null
pg "-d postgres -c 'create database prova_b30_rb'" >/dev/null
pg "-d prova_b30_rb" < "$aqui/00_base_local.sql" >/dev/null
pg "-d prova_b30_rb" < "$aqui/01_dados_prova.sql" >/dev/null
for p in "${partes[@]}"; do pg "-d prova_b30_rb" < "$p" >/dev/null; done
saida_rb="$(su postgres -c "psql -X -q -d prova_b30_rb" < "$aqui/PROVA_EM_ROLLBACK_b30.sql" 2>&1 || true)"
echo "$saida_rb"
echo "$saida_rb" | grep -q "RESULT TUDO CERTO | levantado=10.00 acerto_antes=44.40 acerto_depois=34.40 ledger=-10.00"
depois="$(su postgres -c "psql -X -At -d prova_b30_rb -c \"select (select count(*) from payouts) || '/' || (select count(*) from ledger_entries) || '/' || (select count(*) from levantamentos_ja) || '/' || (select count(*) from driver_transactions) || '/' || (select value::text from platform_settings where key = 'feature_levantar_ja')\"")"
echo "depois do rollback (payouts/ledger/levantamentos/driver_transactions/interruptor): $depois"
test "$depois" = "0/0/0/1/false"
pg "-d postgres -c 'drop database if exists prova_b30_rb'" >/dev/null
echo "FIM: prova completa (afirmacoes + rollback sem deixar nada escrito)"

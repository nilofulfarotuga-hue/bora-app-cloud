#!/usr/bin/env bash
# B33 "Lista mais barata da Guarda" · prova no Postgres 16 LOCAL do contentor (nunca em produção).
#   service postgresql start
#   bash docs/propostas/nota-90-2026-12-05/b33/correr_prova.sh
# 0) contas_a_mao.py refaz as contas SEM base de dados e escreve 01_dados_prova.sql e 02_esperado.sql.
# 1) Base descartável prova_b33: base de brincar + dados + as 2 partes DUAS vezes (idempotentes)
#    + todas as afirmações de prova_b33.sql (números das contas à mão).
# 2) Base descartável prova_b33_rb: base + dados + 2 partes, corre o PROVA_EM_ROLLBACK_b33.sql
#    como a Claude.ai o vai correr em produção e confirma que não ficou nada escrito.
set -euo pipefail
aqui="$(cd "$(dirname "$0")" && pwd)"
raiz="$(cd "$aqui/../../../.." && pwd)"
mig="$raiz/supabase/migrations"
partes=(
  "$mig/PROPOSTA_20261206_nota90_b33_parte1_definicoes_tabelas.sql"
  "$mig/PROPOSTA_20261206_nota90_b33_parte2_funcoes.sql"
)
pg() { su postgres -c "psql -X -q -v ON_ERROR_STOP=1 $*"; }

echo "== contas à mão (sem base de dados)"
python3 "$aqui/contas_a_mao.py" | grep -E "^RESULTADO|^== Cen"

for f in "${partes[@]}"; do
  if grep -qiE '^[^-]*\bdrop\b' "$f"; then echo "FALHOU: DROP em $f"; exit 1; fi
done
echo "== sem DROP nas partes"

pg "-d postgres -c 'drop database if exists prova_b33'" >/dev/null
pg "-d postgres -c 'create database prova_b33'" >/dev/null
pg "-d prova_b33" < "$aqui/00_base_local.sql" >/dev/null
pg "-d prova_b33" < "$aqui/01_dados_prova.sql" >/dev/null
pg "-d prova_b33" < "$aqui/02_esperado.sql" >/dev/null
for volta in 1 2; do
  echo "== PROPOSTA (2 partes), ${volta}.a vez"
  for p in "${partes[@]}"; do pg "-d prova_b33" < "$p" >/dev/null; done
done
echo "== afirmacoes"
pg "-d prova_b33 -At" < "$aqui/prova_b33.sql" | grep -E '^(OK|FIM)'
pg "-d postgres -c 'drop database if exists prova_b33'" >/dev/null

echo "== PROVA_EM_ROLLBACK_b33.sql (numa base limpa, interruptor desligado, como admin)"
pg "-d postgres -c 'drop database if exists prova_b33_rb'" >/dev/null
pg "-d postgres -c 'create database prova_b33_rb'" >/dev/null
pg "-d prova_b33_rb" < "$aqui/00_base_local.sql" >/dev/null
pg "-d prova_b33_rb" < "$aqui/01_dados_prova.sql" >/dev/null
for p in "${partes[@]}"; do pg "-d prova_b33_rb" < "$p" >/dev/null; done
admin=99999999-9999-9999-9999-999999999999
pg "-d prova_b33_rb -c \"insert into auth.users values ('$admin', 'admin@teste.local', '{\\\"role\\\":\\\"admin\\\"}')\"" >/dev/null
bloco="$(mktemp)"; chmod 644 "$bloco"
sed "s/ADMIN_UUID/$admin/" "$aqui/PROVA_EM_ROLLBACK_b33.sql" > "$bloco"
saida_rb="$(su postgres -c "psql -X -q -d prova_b33_rb -f $bloco" 2>&1 || true)"
rm -f "$bloco"
echo "$saida_rb"
echo "$saida_rb" | grep -q "RESULT TUDO CERTO | ms=[0-9]* recomendacao=duas_lojas total=5168 poupanca=367 vs_uma_loja=156"
depois="$(su postgres -c "psql -X -At -d prova_b33_rb -c \"select (select count(*) from lista_barata_comparacoes) || '/' || (select value::text from platform_settings where key = 'feature_lista_mais_barata')\"")"
echo "depois do rollback (comparacoes/interruptor): $depois"
test "$depois" = "0/false"
pg "-d postgres -c 'drop database if exists prova_b33_rb'" >/dev/null
echo "FIM: prova completa (contas à mão + afirmações + rollback sem deixar nada escrito)"

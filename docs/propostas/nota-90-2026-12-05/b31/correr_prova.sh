#!/usr/bin/env bash
# B31 · corre a prova no Postgres LOCAL do contentor (nunca em produção).
#   service postgresql start
#   bash docs/propostas/nota-90-2026-12-05/b31/correr_prova.sh | tee docs/propostas/nota-90-2026-12-05/b31/saida_prova.txt
# 1. Cria a base descartável prova_b31, monta a base de brincar e as cópias verbatim das
#    funções vivas (confere o md5 de cada uma com o md5 lido na produção a 06/12/2026).
# 2. Aplica a PARTE 1 e a PARTE 2 DUAS vezes (prova que é idempotente e não precisa de DROP).
# 3. Simulação de uma semana inteira (prova_b31.sql), TUDO dentro de BEGIN … ROLLBACK.
set -euo pipefail
aqui="$(cd "$(dirname "$0")" && pwd)"
raiz="$(cd "$aqui/../../../.." && pwd)"
p1="$raiz/supabase/migrations/PROPOSTA_20261206_nota90_b31_parte1_metas_semana.sql"
p2="$raiz/supabase/migrations/PROPOSTA_20261206_nota90_b31_parte2_acerto_bonus_meta.sql"
pg() { su postgres -c "psql -X -q -v ON_ERROR_STOP=1 $*"; }
q() { su postgres -c "psql -X -At -v ON_ERROR_STOP=1 -d prova_b31 -c \"$1\""; }

echo "== impressões digitais das PROPOSTAS (sha256)"
sha256sum "$p1" "$p2" | sed "s#$raiz/##"
echo "== linhas de código que começam por DROP (tem de ser 0)"
cat "$p1" "$p2" | grep -v '^\s*--' | grep -ciE '^\s*drop\b' || true

pg "-d postgres -c 'drop database if exists prova_b31'" >/dev/null
pg "-d postgres -c 'create database prova_b31'" >/dev/null
pg "-d prova_b31" < "$aqui/00_base_local.sql"
pg "-d prova_b31" < "$aqui/01_funcoes_vivas.sql"

echo "== md5 das cópias verbatim (local = produção?)"
falhas=0
while read -r fn nargs prod; do
  loc=$(q "select md5(prosrc) from pg_proc where pronamespace='public'::regnamespace and proname='$fn' and pronargs=$nargs")
  if [ "$loc" = "$prod" ]; then r=IGUAL; else r=DIFERENTE; falhas=$((falhas+1)); fi
  echo "  $fn/$nargs local=$loc produção=$prod $r"
done <<'MD5'
compute_driver_settlement 3 583372e58c75d23d98bb1a21eedfb7c4
driver_settlement_week_bounds 1 bdc57f9e5f7c3d5c80090f974438ed0b
driver_settlement_parcelas 7 93ddf50f12469ade25b9e24fb1c8e625
driver_settlement_parcelas 8 0d7d5b81c2f53aef49678d51de31538d
_prestador_semana_em_curso 1 f85f04b61d06c5fa60204f395d2c1861
admin_list_settlements_for_week 1 6d9f7b69f157c857ef3a0fc5a43b5aa5
MD5

echo "== acerto ANTES das propostas (guardado para comparar)"
pg "-d prova_b31" < "$aqui/02_semana_de_teste.sql"
q "create table prova_antes as select u.uid, public.compute_driver_settlement(u.uid, '2026-11-30 12:00+00', false) - 'settlement_id' as r from (select distinct assigned_driver_id::uuid uid from orders) u" >/dev/null

echo "== PARTE 1, 1.a vez";  pg "-d prova_b31" < "$p1"
echo "== PARTE 2, 1.a vez";  pg "-d prova_b31" < "$p2" 2>&1 | sed -E 's/^(psql:[^ ]* )?NOTICE:  /  /'
echo "== PARTE 1, 2.a vez (idempotente)";  pg "-d prova_b31" < "$p1"
echo "== PARTE 2, 2.a vez (idempotente)";  pg "-d prova_b31" < "$p2" 2>&1 | sed -E 's/^(psql:[^ ]* )?NOTICE:  /  /'
echo "== interruptor depois de aplicar: $(q "select value from platform_settings where key='feature_metas_semana'")"
echo "== config depois de aplicar: $(q "select value from platform_settings where key='metas_semana_config'")"

echo "== simulação da semana 30/11–06/12/2026 (em ROLLBACK)"
set +e
pg "-d prova_b31" < "$aqui/prova_b31.sql" 2>&1 | sed -E 's/^(psql:[^ ]* )?NOTICE:  /  /' | tee /tmp/b31_prova.txt
set -e
echo "== depois do ROLLBACK: semanas congeladas=$(q "select count(*) from metas_semana_semanas"), linhas de acerto=$(q "select count(*) from driver_weekly_settlements"), pedidos=$(q "select count(*) from orders")"

if grep -q 'FALHOU' /tmp/b31_prova.txt || ! grep -q 'PRONTO B31' /tmp/b31_prova.txt; then falhas=$((falhas+1)); fi
echo "== resultado: $falhas falhas"
pg "-d postgres -c 'drop database if exists prova_b31'" >/dev/null
[ "$falhas" = 0 ]

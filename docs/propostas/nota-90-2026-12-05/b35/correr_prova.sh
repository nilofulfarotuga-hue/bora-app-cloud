#!/usr/bin/env bash
# B35 · Entrega de vizinhos · corre a prova no Postgres LOCAL do contentor (nunca em produção).
#   service postgresql start
#   bash docs/propostas/nota-90-2026-12-05/b35/correr_prova.sh | tee docs/propostas/nota-90-2026-12-05/b35/saida_prova.txt
# 1. Cria a base descartável prova_b35, monta a base de brincar e as cópias verbatim das
#    funções vivas (confere o md5 de cada uma com o md5 lido na produção a 06/12/2026).
# 2. Aplica a PARTE 1 e a PARTE 2 DUAS vezes (prova que é idempotente e não precisa de DROP).
# 3. Cenários S0–S11 (prova_b35.sql), TUDO dentro de BEGIN … ROLLBACK.
set -euo pipefail
aqui="$(cd "$(dirname "$0")" && pwd)"
raiz="$(cd "$aqui/../../../.." && pwd)"
p1="$raiz/supabase/migrations/PROPOSTA_20261206_nota90_b35_parte1_vizinhos_base.sql"
p2="$raiz/supabase/migrations/PROPOSTA_20261206_nota90_b35_parte2_encaixe_despacho.sql"
pg() { su postgres -c "psql -X -q -v ON_ERROR_STOP=1 $*"; }
q() { su postgres -c "psql -X -At -v ON_ERROR_STOP=1 -d prova_b35 -c \"$1\""; }
saida="$(mktemp)"

echo "== impressões digitais das PROPOSTAS (sha256)"
sha256sum "$p1" "$p2" | sed "s#$raiz/##"
echo "== linhas de código que começam por DROP ou ALTER FUNCTION (tem de ser 0)"
cat "$p1" "$p2" | grep -v '^\s*--' | grep -ciE '^\s*(drop|alter function)\b' || true

pg "-d postgres -c 'drop database if exists prova_b35'" >/dev/null
pg "-d postgres -c 'create database prova_b35'" >/dev/null
pg "-d prova_b35" < "$aqui/00_base_local.sql"
pg "-d prova_b35" < "$aqui/01_funcoes_vivas.sql"

echo "== md5 das cópias verbatim (local = produção?)"
falhas=0
while read -r fn nargs prod; do
  loc=$(q "select string_agg(md5(prosrc), ',' order by md5(prosrc)) from pg_proc where pronamespace='public'::regnamespace and proname='$fn' and pronargs=$nargs")
  if [ "$loc" = "$prod" ]; then r=IGUAL; else r=DIFERENTE; falhas=$((falhas+1)); fi
  echo "  $fn/$nargs local=$loc produção=$prod $r"
done <<'MD5'
_haversine_km 4 2782589cb252c1e4190ab99adb318843,3ecbd0efede5a7ba3e342769a57436d8
wallet_kinds_fora_do_saldo 0 0a6619c0702fc455866485dd8e31548f
wallet_recompute_balance 1 b599378932a8b9f9181b7d46a89abb94
_wallet_tx_before_insert 0 b046d32e589cdc4a95e8cd06b23652cd
_wallet_tx_append_only 0 8f310f0c7e9cc206248cd00be27b8dd3
_wallet_tx_sync_balance 0 6b6ea29b2663480bac82f1af26794d21
_set_dispatch_calling_since 0 02d8554fae0f3dc1b5a73e2a6db95956
MD5

echo "== PARTE 1, 1.a vez";  pg "-d prova_b35" < "$p1"
echo "== PARTE 2, 1.a vez";  pg "-d prova_b35" < "$p2"
echo "== PARTE 1, 2.a vez (idempotente)";  pg "-d prova_b35" < "$p1"
echo "== PARTE 2, 2.a vez (idempotente)";  pg "-d prova_b35" < "$p2"
echo "== interruptor depois de aplicar: $(q "select value from platform_settings where key='feature_entrega_vizinhos'")"
echo "== config depois de aplicar: $(q "select value from platform_settings where key='entrega_vizinhos_config'")"
echo "== gatilhos novos em orders: $(q "select string_agg(tgname, ', ' order by tgname) from pg_trigger where tgrelid='public.orders'::regclass and tgname like '%vizinhos%'")"
echo "== ordem dos gatilhos BEFORE UPDATE OF status (o zx corre antes do zy): $(q "select string_agg(tgname, ' < ' order by tgname) from pg_trigger where tgrelid='public.orders'::regclass and tgname in ('trg_zx_vizinhos_mesmo_estafeta','trg_zy_preassign_to_offer')")"

echo "== cenários S0–S11 (em ROLLBACK)"
set +e
pg "-d prova_b35" < "$aqui/prova_b35.sql" 2>&1 | sed -E 's/^(psql:[^ ]* )?NOTICE:  /  /' | tee "$saida"
set -e
echo "== depois do ROLLBACK: pares=$(q "select count(*) from vizinhos_pares"), linhas de carteira=$(q "select count(*) from wallet_transactions"), pedidos=$(q "select count(*) from orders"), interruptor=$(q "select value from platform_settings where key='feature_entrega_vizinhos'")"

if grep -q 'FALHOU\|ERROR' "$saida" || ! grep -q 'PRONTO B35' "$saida"; then falhas=$((falhas+1)); fi
echo "== resultado: $falhas falhas"
rm -f "$saida"
pg "-d postgres -c 'drop database if exists prova_b35'" >/dev/null
[ "$falhas" = 0 ]

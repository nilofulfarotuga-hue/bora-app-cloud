#!/usr/bin/env bash
# B25 · corre a prova no Postgres LOCAL do contentor (nunca em produção).
#   service postgresql start
#   bash docs/propostas/nota-90-2026-12-05/b25/correr_prova.sh | tee docs/propostas/nota-90-2026-12-05/b25/saida_prova.txt
# 1. Cria a base descartável prova_b25 com o despacho de HOJE (cópia verbatim da produção).
# 2. Mostra a ordem dos candidatos ANTES.
# 3. Confirma que a parte 2 recusa sem a parte 1 (e não muda nada).
# 4. Aplica a parte 1 e a parte 2 DUAS vezes (idempotente, sem apagar nada).
# 5. Afirmações T0-T12 numa sessão, tudo em ROLLBACK (prova_b25.sql).
set -euo pipefail
aqui="$(cd "$(dirname "$0")" && pwd)"
raiz="$(cd "$aqui/../../../.." && pwd)"
p1="$raiz/supabase/migrations/PROPOSTA_20261206_nota90_b25_parte1_caminho_casa.sql"
p2="$raiz/supabase/migrations/PROPOSTA_20261206_nota90_b25_parte2_despacho.sql"
pg() { su postgres -c "psql -X -q -v ON_ERROR_STOP=1 $*"; }
q() { su postgres -c "psql -X -At -v ON_ERROR_STOP=1 -d prova_b25 -c \"$1\""; }

echo "== impressões digitais das PROPOSTAs (sha256)"
sha256sum "$p1" "$p2" | sed "s#$raiz/##"
echo "== linhas de código que começam por apagar/retirar (tem de ser 0)"
for f in "$p1" "$p2"; do
  printf '  %s: %s\n' "$(basename "$f")" "$(grep -v '^\s*--' "$f" | grep -ciE '^\s*(drop|revoke|truncate|alter function)\b' || true)"
done

pg "-d postgres -c 'drop database if exists prova_b25'" >/dev/null
pg "-d postgres -c 'create database prova_b25'" >/dev/null
pg "-d prova_b25" < "$aqui/00_base_local.sql"

echo "== md5 do _dispatch_candidatos_online local (tem de ser igual ao da produção)"
q "select md5(pg_get_functiondef('public._dispatch_candidatos_online(text)'::regprocedure))"

echo "== ANTES (despacho de hoje): pedido para norte"
q "insert into orders (id, status, service_type, pickup_lat, pickup_lng, dropoff_lat, dropoff_lng, restaurant_id) values ('N0', 'callingDriver', 'restaurant', 40.5373, -7.2680, 40.5650, -7.2680, 'loja-l')" >/dev/null
q "select string_agg(d.name, ' > ') from dispatch_candidatos_entrega('N0') c join drivers d on d.user_id = c.user_id"
q "delete from orders where id = 'N0'" >/dev/null

echo "== parte 2 SEM a parte 1: tem de recusar e não mudar nada"
if pg "-d prova_b25" < "$p2" 2>/tmp/b25_p2_sem_p1; then echo "  ERRO: aplicou sem a parte 1"; exit 1; fi
sed 's/^psql:[^ ]* /  /' /tmp/b25_p2_sem_p1; rm -f /tmp/b25_p2_sem_p1
echo "  md5 depois da recusa: $(q "select md5(pg_get_functiondef('public._dispatch_candidatos_online(text)'::regprocedure))")"

for vez in 1 2; do
  echo "== parte 1 + parte 2, ${vez}.a vez"
  pg "-d prova_b25" < "$p1"
  pg "-d prova_b25" < "$p2"
done
echo "== interruptor depois de aplicar: $(q "select value from platform_settings where key='feature_caminho_casa'")"
echo "== valores: $(q "select string_agg(key || '=' || value::text, ', ' order by key) from platform_settings where key like 'caminho_casa_%'")"

echo "== afirmações de uma sessão (em ROLLBACK)"
pg "-d prova_b25" < "$aqui/prova_b25.sql" 2>&1 | sed 's/^psql:[^ ]* NOTICE:  /  /'

echo "== depois do ROLLBACK nada ficou: $(q "select count(*) from estafeta_caminho_casa") ativações, interruptor $(q "select value from platform_settings where key='feature_caminho_casa'")"
pg "-d postgres -c 'drop database if exists prova_b25'" >/dev/null

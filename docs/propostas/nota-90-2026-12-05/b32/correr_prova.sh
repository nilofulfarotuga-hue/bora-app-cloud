#!/usr/bin/env bash
# B32 Bora+ · corre a prova no Postgres LOCAL do contentor (nunca em produção).
#   service postgresql start
#   bash docs/propostas/nota-90-2026-12-05/b32/correr_prova.sh | tee docs/propostas/nota-90-2026-12-05/b32/saida_prova.txt
# 1. Cria a base descartável prova_b32, monta a base de brincar, as cópias verbatim das funções
#    de preço (confere o md5 de cada uma com o lido na produção a 06/12/2026) e os excertos do
#    quote_order_pricing / _create_order_core com o bloco de preço letra a letra.
# 2. Guarda os preços ANTES das propostas.
# 3. Aplica as PARTES 1, 2 e 3 DUAS vezes (idempotente, sem DROP).
# 4. Prova (prova_b32.sql) TODA dentro de BEGIN … ROLLBACK.
set -euo pipefail
aqui="$(cd "$(dirname "$0")" && pwd)"
raiz="$(cd "$aqui/../../../.." && pwd)"
p1="$raiz/supabase/migrations/PROPOSTA_20261206_nota90_b32_parte1_bora_mais.sql"
p2="$raiz/supabase/migrations/PROPOSTA_20261206_nota90_b32_parte2_entrega_gratis.sql"
p3="$raiz/supabase/migrations/PROPOSTA_20261206_nota90_b32_parte3_ronda.sql"
pg() { su postgres -c "psql -X -q -v ON_ERROR_STOP=1 $*"; }
q() { su postgres -c "psql -X -At -v ON_ERROR_STOP=1 -d prova_b32 -c \"$1\""; }
limpa() { sed -E 's/^(psql:[^ ]* )?(NOTICE|WARNING):  /  /'; }

echo "== impressões digitais das PROPOSTAS (sha256)"
sha256sum "$p1" "$p2" "$p3" | sed "s#$raiz/##"
echo "== linhas de código que começam por DROP ou ALTER FUNCTION (tem de ser 0)"
cat "$p1" "$p2" "$p3" | grep -v '^\s*--' | grep -ciE '^\s*(drop|alter function)\b' || true

pg "-d postgres -c 'drop database if exists prova_b32'" >/dev/null
pg "-d postgres -c 'create database prova_b32'" >/dev/null
pg "-d prova_b32" < "$aqui/00_base_local.sql" >/dev/null
pg "-d prova_b32" < "$aqui/01_funcoes_vivas.sql"
pg "-d prova_b32" < "$aqui/02_excertos.sql"

echo "== md5(prosrc) das cópias verbatim (local = produção?)"
falhas=0
while read -r fn nargs prod; do
  loc=$(q "select md5(prosrc) from pg_proc where pronamespace='public'::regnamespace and proname='$fn' and pronargs=$nargs")
  if [ "$loc" = "$prod" ]; then r=IGUAL; else r=DIFERENTE; falhas=$((falhas+1)); fi
  echo "  $fn/$nargs local=$loc produção=$prod $r"
done <<'MD5'
pricing_calculate 7 4bbe20d60f50d642ed109f224fe7ac25
pricing_calculate_loja 8 342414e4504c686db5dfc25d63c81f46
entrega_gratis_1o_pedido 2 49c062926245fbc2c07229ed132925cd
partner_store_share 1 c1cab10cb891b5aadca025851ff0e0df
partner_store_share 2 4b1acaf29a30904b0c8542f5e0bf34bf
_e_farmacia_parceira 1 44004f9a5b7c823900c51c2c9bfd2944
embalagem_loja_valor 2 af007327ba6e19e25edfb4bcebb65674
e_embalagem_da_loja 2 403702908320c8482777b24533a2337c
app_mostra_embalagem 1 c2bda7dc7221e0116cd9df97975f28c6
small_order_fee_calc 3 75af3d42f29dbbdd7fe5a06abf748491
MD5

echo "== preços ANTES das propostas (Ana, guardados para comparar)"
pg "-d prova_b32" <<'SQL'
select set_config('request.jwt.claim.sub', 'a0000000-0000-0000-0000-00000000000a', false);
create table prova_antes as
  select 'parceiro16'::text caso, public.quote_order_pricing('{"service_type":"restaurant","restaurant_id":"r-parceiro","subtotal":16.00,"distance_km":3}'::jsonb) q
  union all
  select 'mercado20', public.quote_order_pricing('{"service_type":"storeShopping","restaurant_id":"m-mercado","subtotal":20.00,"distance_km":2}'::jsonb);
grant select on prova_antes to public;
SQL
q "select caso || ' ' || q::text from prova_antes order by caso"

echo "== PARTE 1, 1.a vez";  pg "-d prova_b32" < "$p1" 2>&1 | limpa
echo "== PARTE 2, 1.a vez";  pg "-d prova_b32" < "$p2" 2>&1 | limpa
echo "== PARTE 3, 1.a vez (sem pg_cron local: só cria a função)";  pg "-d prova_b32" < "$p3" 2>&1 | limpa
echo "== PARTE 1, 2.a vez (idempotente)";  pg "-d prova_b32" < "$p1" 2>&1 | limpa
echo "== PARTE 2, 2.a vez (idempotente)";  pg "-d prova_b32" < "$p2" 2>&1 | limpa
echo "== PARTE 3, 2.a vez (idempotente)";  pg "-d prova_b32" < "$p3" 2>&1 | limpa
echo "== ronda sem assinaturas por conferir não chama nada: $(q "select coalesce(public.bora_mais_cron_conferir()::text, 'nada')")"
echo "== interruptor depois de aplicar: $(q "select value from platform_settings where key='feature_bora_mais'")"
echo "== config depois de aplicar: $(q "select value from platform_settings where key='bora_mais_config'")"
echo "== bora_mais nas funções de preço: $(q "select string_agg(proname || '=' || (strpos(prosrc,'bora_mais_desconto_entrega')>0)::text, ' ' order by proname) from pg_proc where proname in ('quote_order_pricing','_create_order_core')")"
echo "== cópias de segurança: $(q "select count(*) from bkp_b32_funcoes_20261206")"
echo "== gatilho: $(q "select count(*) from pg_trigger where tgname='orders_zz_bora_mais_beneficio'")"
echo "== linha trocada no _create_order_core:"
q "select l from pg_proc, regexp_split_to_table(prosrc, E'\n') l where proname='_create_order_core' and l ~ 'bora_mais|entrega_gratis_1o_pedido|v_subtotal_server, v_distance_km, v_service_type'"

echo "== prova (em ROLLBACK)"
set +e
pg "-d prova_b32" < "$aqui/prova_b32.sql" 2>&1 | limpa | tee /tmp/b32_prova.txt
set -e
echo "== depois do ROLLBACK: assinaturas=$(q "select count(*) from bora_mais_assinaturas"), benefícios=$(q "select count(*) from bora_mais_beneficios"), pedidos=$(q "select count(*) from orders"), interruptor=$(q "select value from platform_settings where key='feature_bora_mais'")"

if grep -q 'FALHOU' /tmp/b32_prova.txt || ! grep -q 'PRONTO B32' /tmp/b32_prova.txt; then falhas=$((falhas+1)); fi
echo "== resultado: $falhas falhas"
pg "-d postgres -c 'drop database if exists prova_b32'" >/dev/null
[ "$falhas" = 0 ]

#!/usr/bin/env bash
# B15 · prova do REVISOR DE DINHEIRO no Postgres 16 LOCAL do contentor (nunca em produção).
#   bash docs/propostas/nota-90-2026-12-05/b15/correr_prova_revisor.sh
# 1) Base descartável prova_b15_rev: base de brincar + PROPOSTA + casos de fronteira
#    (prova_revisor.sql, parte "base").
# 2) A CORRIDA: duas ligações psql chamam a garantia AO MESMO TEMPO sobre os mesmos 6 pedidos
#    atrasados (a primeira fica 3 s com a transação aberta, para a segunda bater mesmo nela),
#    e depois quatro ligações todas juntas sobre 3 atrasados novos, com o teto só com espaço para 1.
# 3) Confere: cada pedido decidido uma vez, tokens = pagamentos, mês exatamente no teto.
set -euo pipefail
aqui="$(cd "$(dirname "$0")" && pwd)"
raiz="$(cd "$aqui/../../../.." && pwd)"
proposta="$raiz/supabase/migrations/PROPOSTA_20261205_nota90_b15_tempos_justos_garantia.sql"
base=prova_b15_rev
pg() { su postgres -c "psql -X -q -v ON_ERROR_STOP=1 $*"; }

pg "-d postgres -c 'drop database if exists $base'" >/dev/null
pg "-d postgres -c 'create database $base'" >/dev/null
pg "-d $base" < "$aqui/00_base_local.sql"
pg "-d $base" < "$proposta"
echo "== casos de fronteira"
pg "-d $base -v parte=base" < "$aqui/prova_revisor.sql"

echo "== CORRIDA: duas ligações ao mesmo tempo"
tmp="$(mktemp -d)"
chmod 755 "$tmp"
# Ligação A: paga e fica 3 s com a transação ABERTA (o trinco continua fechado).
pg "-d $base -At -c \"begin; select 'A ' || public.garantia_pontualidade_processar()::text; select pg_sleep(3); commit;\"" > "$tmp/a.txt" 2>&1 &
pid_a=$!
sleep 1
# Ligação B: chama enquanto a A ainda não fechou. Tem de ESPERAR e não pagar nada outra vez.
inicio=$(date +%s)
pg "-d $base -At -c \"select 'B ' || public.garantia_pontualidade_processar()::text\"" > "$tmp/b.txt" 2>&1
fim=$(date +%s)
wait "$pid_a"
grep -h '^[AB] ' "$tmp/a.txt" "$tmp/b.txt"
echo "a ligação B esperou $((fim - inicio)) s pela A"
grep -q '^A .*"pagos": 4' "$tmp/a.txt"
grep -q '^A .*"vistos": 6' "$tmp/a.txt"
grep -q '^B .*"pagos": 0' "$tmp/b.txt"
grep -q '^B .*"vistos": 0' "$tmp/b.txt"
test $((fim - inicio)) -ge 1

echo "== CORRIDA: quatro ligações todas juntas, 3 atrasados novos e o teto só com espaço para 1"
pg "-d $base -At" <<'SQL'
select prova.definir('garantia_pontualidade_teto_mensal_tokens', to_jsonb((select mes_tokens + 1000 from prova.antes_corrida)));
select count(*) from (select prova.pedido('S-' || i, 30 + i, 20, now() - make_interval(mins => 50 - i)) from generate_series(1, 3) i) x;
SQL
for i in 1 2 3 4; do
  pg "-d $base -At -c \"select 'L$i ' || public.garantia_pontualidade_processar()::text\"" > "$tmp/l$i.txt" 2>&1 &
done
wait
cat "$tmp"/l?.txt
# só UMA das quatro ligações avaliou os 3 pedidos e pagou 1; as outras três não viram nada
test "$(cat "$tmp"/l?.txt | grep -c '"pagos": 1')" = 1
test "$(cat "$tmp"/l?.txt | grep -c '"pagos": 0')" = 3
test "$(cat "$tmp"/l?.txt | grep -c '"vistos": 3')" = 1

echo "== contas depois da corrida"
pg "-d $base -v parte=corrida" < "$aqui/prova_revisor.sql"
pg "-d postgres -c 'drop database if exists $base'" >/dev/null
rm -rf "$tmp"
echo "FIM: prova do revisor completa (fronteiras + corrida)"

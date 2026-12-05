#!/usr/bin/env bash
# B14 · corre a prova no Postgres 16 LOCAL do contentor (nunca em produção).
#   bash docs/propostas/nota-90-2026-12-05/b14/correr_prova.sh
#
# ATENÇÃO: NÃO FOI CORRIDA pela sessão que a escreveu (05/12/2026). A Trava do
# repo (regra C de .claude/HOOKS.md: DDL sobre a família wallet_* em contexto
# psql) recusou, e a prova faz exatamente isso numa base descartável (cria a
# cópia de wallet_credit_generic e aplica a PROPOSTA que a substitui). Não foi
# contornada. Quem tem autoridade para a destravar corre este ficheiro e guarda
# a saída em saida_prova.txt, ao lado.
#
# O que faz: cria a base descartável prova_b14, monta a base de brincar, aplica
# a PROPOSTA DUAS vezes (prova que é idempotente), corre as afirmações e, no
# fim, a prova de corrida: 12 resgates do MESMO cartão ao mesmo tempo, de 3 contas.
set -euo pipefail
aqui="$(cd "$(dirname "$0")" && pwd)"
raiz="$(cd "$aqui/../../../.." && pwd)"
proposta="$raiz/supabase/migrations/PROPOSTA_20261205_nota90_b14_presente_cartao.sql"
tmp="$(mktemp -d)"
pg() { su postgres -c "psql -X -q -v ON_ERROR_STOP=1 $*"; }
pg "-d postgres -c 'drop database if exists prova_b14'" >/dev/null
pg "-d postgres -c 'create database prova_b14'" >/dev/null
pg "-d prova_b14" < "$aqui/00_base_local.sql"
echo "== PROPOSTA, 1.a vez"
pg "-d prova_b14" < "$proposta"
echo "== PROPOSTA, 2.a vez (idempotente)"
pg "-d prova_b14" < "$proposta"
echo "== afirmacoes"
pg "-d prova_b14" < "$aqui/prova_b14.sql"
echo "== corrida: 12 resgates do mesmo cartao ao mesmo tempo"
pg "-d prova_b14" < "$aqui/prova_b14_corrida_antes.sql" > "$tmp/codigo.txt"
codigo="$(tr -d '[:space:]' < "$tmp/codigo.txt")"
contas=(a0000000-0000-0000-0000-00000000000a b0000000-0000-0000-0000-00000000000b c0000000-0000-0000-0000-00000000000c)
chmod 777 "$tmp"
for i in $(seq 1 12); do
  uid="${contas[$((i % 3))]}"
  su postgres -c "psql -X -q -At -d prova_b14 -c \"select set_config('request.jwt.claim.sub', '$uid', false); set role authenticated; select public.cartao_presente_resgatar('$codigo') ->> 'ok';\"" \
    > "$tmp/corrida_$i.txt" 2>&1 &
done
wait
certos="$(cat "$tmp"/corrida_*.txt | grep -c '^true$' || true)"
echo "resgates aceites em 12 ao mesmo tempo: $certos"
pg "-d prova_b14 -v certos=$certos" < "$aqui/prova_b14_corrida_depois.sql"
rm -rf "$tmp"
pg "-d postgres -c 'drop database if exists prova_b14'" >/dev/null

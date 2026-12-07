#!/usr/bin/env bash
# B22 · corre a prova no Postgres 16 LOCAL do contentor (nunca em produção).
#   bash docs/propostas/nota-90-2026-12-05/b22/correr_prova.sh
# Cria a base descartável prova_b22, monta a base de brincar, aplica a PROPOSTA
# duas vezes (prova que é idempotente) e corre as afirmações. Depois prova o
# reverter_b22.sql: reverte, compara com o estado de antes da PROPOSTA (md5 do acerto
# e check do razão iguais) e volta a aplicar a PROPOSTA.
set -euo pipefail
aqui="$(cd "$(dirname "$0")" && pwd)"
raiz="$(cd "$aqui/../../../.." && pwd)"
proposta="$raiz/supabase/migrations/PROPOSTA_20261206_nota90_b22_depois_da_entrega.sql"
pg() { su postgres -c "psql -X -q -v ON_ERROR_STOP=1 $*"; }
pg "-d postgres -c 'drop database if exists prova_b22'" >/dev/null
pg "-d postgres -c 'create database prova_b22'" >/dev/null
pg "-d prova_b22" < "$aqui/00_base_local.sql"
estado() { su postgres -c "psql -X -q -t -A -d prova_b22" <<'SQL'
select 'acerto md5 ' || md5(pg_get_functiondef('public.compute_partner_weekly_settlement(text,timestamptz,boolean)'::regprocedure))
union all select 'check razao ' || pg_get_constraintdef(oid) from pg_constraint where conname = 'ledger_entries_type_check'
union all select 'coluna cupoes_loja_total ' || count(*) from information_schema.columns
 where table_name = 'partner_weekly_settlements' and column_name = 'cupoes_loja_total'
union all select 'gatilho ' || count(*) from pg_trigger where tgname = 'orders_cupao_loja_razao'
union all select 'funcoes b22 ' || count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and (p.proname like '%b22%' or p.proname like '%cupao%' or p.proname like 'parceiro_agradec%'
        or p.proname = 'parceiro_pedidos_para_agradecer' or p.proname like 'parceiro_cupoes%' or p.proname like 'admin_cupoes%');
SQL
}
antes="$(estado)"
echo "== PROPOSTA, 1.a vez"
pg "-d prova_b22" < "$proposta"
echo "== PROPOSTA, 2.a vez (idempotente)"
pg "-d prova_b22" < "$proposta"
echo "== afirmacoes"
pg "-d prova_b22" < "$aqui/prova_b22.sql"
echo "== reverter_b22.sql"
pg "-d prova_b22" < "$aqui/reverter_b22.sql"
depois="$(estado)"
if [ "$antes" != "$depois" ]; then
  echo "REVERTER FALHOU: o estado não voltou ao de antes"; echo "antes:"; echo "$antes"; echo "depois:"; echo "$depois"; exit 1
fi
echo "OK reverter: igual ao de antes da PROPOSTA"
echo "$depois" | sed 's/^/   /'
echo "== PROPOSTA outra vez depois de reverter"
pg "-d prova_b22" < "$proposta"
echo "== TUDO OK"
pg "-d postgres -c 'drop database if exists prova_b22'" >/dev/null

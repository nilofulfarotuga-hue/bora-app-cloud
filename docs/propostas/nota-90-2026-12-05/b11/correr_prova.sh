#!/usr/bin/env bash
# B11 · corre a prova no Postgres 16 LOCAL do contentor (nunca em produção).
#   bash docs/propostas/nota-90-2026-12-05/b11/correr_prova.sh
# Cria a base descartável prova_b11, monta a base de brincar, aplica a PROPOSTA
# DUAS vezes (prova que é idempotente), corre as afirmações, simula o admin a
# desligar o interruptor no painel, aplica a PROPOSTA uma 3.ª vez e confirma que
# a escolha do admin ficou. No fim apaga a base.
set -euo pipefail
aqui="$(cd "$(dirname "$0")" && pwd)"
raiz="$(cd "$aqui/../../../.." && pwd)"
proposta="$raiz/supabase/migrations/PROPOSTA_20261205_nota90_b11_pedido_ecra_bloqueado.sql"
pg() { su postgres -c "psql -X -q -v ON_ERROR_STOP=1 $*"; }
pg "-d postgres -c 'drop database if exists prova_b11'" >/dev/null
pg "-d postgres -c 'create database prova_b11'" >/dev/null
pg "-d prova_b11" < "$aqui/00_base_local.sql"
echo "== PROPOSTA, 1.a vez"
pg "-d prova_b11" < "$proposta"
echo "== PROPOSTA, 2.a vez (idempotente)"
pg "-d prova_b11" < "$proposta"
echo "== afirmacoes"
pg "-d prova_b11 -v tempo_um=true" < "$aqui/prova_b11.sql"
echo "== o admin desliga no painel; PROPOSTA, 3.a vez"
# Só na base descartável: imita o que o painel grava ao desligar.
pg "-d prova_b11 -c \"update public.platform_settings set value = 'false'::jsonb where key = 'feature_pedido_ecra_bloqueado'\""
pg "-d prova_b11" < "$proposta"
echo "== afirmacoes depois de desligado"
pg "-d prova_b11 -v tempo_um=false" < "$aqui/prova_b11.sql"
pg "-d postgres -c 'drop database if exists prova_b11'" >/dev/null
echo "== fim: base prova_b11 apagada"

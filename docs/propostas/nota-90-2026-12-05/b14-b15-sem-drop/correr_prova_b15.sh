#!/usr/bin/env bash
# B15 · versão SEM APAGAR NADA (06/12/2026) · prova no Postgres LOCAL do contentor (nunca em produção).
#   service postgresql start
#   bash docs/propostas/nota-90-2026-12-05/b14-b15-sem-drop/correr_prova_b15.sh > docs/propostas/nota-90-2026-12-05/b14-b15-sem-drop/saida_prova_b15.txt 2>&1
#
# Por ordem:
#   0. as 3 partes não têm DROP e cada REVOKE é de função/tabela criada nas próprias partes;
#   1. REVERSÃO: fotografa o esquema, aplica as 3 partes, corre o REVERTER_b15.sql e compara
#      (tem de ficar igual); reverter outra vez não rebenta;
#   2. aplica as 3 partes DUAS vezes; a fotografia depois da 1.ª e da 2.ª tem de ser igual;
#      os 4 gatilhos existem uma vez só;
#   3. compara com a PROPOSTA de 05/12 aplicada noutra base: TUDO igual (funções, permissões,
#      tabelas, colunas, índices, políticas, gatilhos, definições);
#   4. as afirmações do bloco (b15/prova_b15.sql, sem mudar uma linha);
#   5. a prova do revisor de dinheiro (b15/correr_prova_revisor.sh) com as 3 partes;
#   6. o PROVA_EM_ROLLBACK_b15.sql tal como está: "RESULT TUDO CERTO" e não deixa nada escrito.
set -euo pipefail
aqui="$(cd "$(dirname "$0")" && pwd)"
raiz="$(cd "$aqui/../../../.." && pwd)"
b15="$(cd "$aqui/../b15" && pwd)"
mig="$raiz/supabase/migrations"
partes=(
  "$mig/PROPOSTA_20261206_nota90_b15_parte1_tabelas_promessa.sql"
  "$mig/PROPOSTA_20261206_nota90_b15_parte2_gatilhos_pedido.sql"
  "$mig/PROPOSTA_20261206_nota90_b15_parte3_garantia_painel_crons.sql"
)
antiga="$mig/PROPOSTA_20261205_nota90_b15_tempos_justos_garantia.sql"
tmp="$(mktemp -d)"
chmod 755 "$tmp"
BD=prova_b15s
pg() { su postgres -c "psql -X -q -v ON_ERROR_STOP=1 $*"; }
um() { su postgres -c "psql -X -q -At -v ON_ERROR_STOP=1 -d $BD -c \"$1\""; }
aplicar() { for p in "${partes[@]}"; do pg "-d $1" < "$p"; done; }
nova_base() { pg "-d postgres -c 'drop database if exists $1'" >/dev/null 2>&1; pg "-d postgres -c 'create database $1'" >/dev/null; pg "-d $1" < "$b15/00_base_local.sql"; }

echo "== 0. as partes não apagam nada"
cat "${partes[@]}" > "$tmp/todas.sql"
chmod 644 "$tmp/todas.sql"
if grep -niE '\bdrop\b' "${partes[@]}"; then echo "FALHOU: há DROP nas partes"; exit 1; fi
novos="$(grep -oiE '^create (or replace function|table if not exists) public\.[a-z0-9_]+' "$tmp/todas.sql" | awk '{print $NF}' | sed 's/^public\.//' | sort -u)"
# um REVOKE pode ter várias tabelas e ocupar várias linhas: junta-se a instrução inteira
tr '\n' ' ' < "$tmp/todas.sql" | grep -oiE '\brevoke [^;]*;' | while IFS= read -r inst; do
  for alvo in $(echo "$inst" | sed -E -e 's/ from .*//I' -e 's/\([^)]*\)//g' | grep -oE 'public\.[a-z0-9_]+' | sed 's/^public\.//'); do
    echo "$novos" | grep -qx "$alvo" || { echo "FALHOU: REVOKE de um objeto que não é novo ($alvo): $inst"; exit 1; }
  done
done
echo "OK  0 DROP nas 3 partes; $(grep -ciE '\brevoke\b' "$tmp/todas.sql") REVOKE, todos de funções/tabelas criadas nas próprias partes"

echo "== 1. REVERSAO"
nova_base $BD
pg "-d $BD" < "$aqui/fotografia.sql" > "$tmp/foto0.txt"
aplicar $BD 2>/dev/null
pg "-d $BD" < "$aqui/REVERTER_b15.sql"
pg "-d $BD" < "$aqui/fotografia.sql" > "$tmp/foto_rev.txt"
diff "$tmp/foto0.txt" "$tmp/foto_rev.txt" > "$tmp/rev_diff.txt" || true
# as definições ficam (desligadas), por decisão: tudo o resto tem de ser igual
inesperado="$(grep -E '^[<>]' "$tmp/rev_diff.txt" | grep -vE "^> definicao (feature_tempos_justos|feature_garantia_pontualidade)=false$|^> definicao (tempos_justos_|garantia_pontualidade_)" || true)"
[ -z "$inesperado" ] || { echo "FALHOU: a reversão não deixou o esquema como estava:"; echo "$inesperado"; exit 1; }
echo "OK  REVERSÃO: funções, permissões, tabelas, colunas, índices, políticas e gatilhos iguais ao que havia antes (ficam só as definições, desligadas)"
pg "-d $BD" < "$aqui/REVERTER_b15.sql" 2>/dev/null
echo "OK  REVERSÃO: correr o reverter duas vezes não dá erro"

echo "== 2. partes, 1.a vez e 2.a vez (idempotente)"
nova_base $BD
aplicar $BD
pg "-d $BD" < "$aqui/fotografia.sql" > "$tmp/foto1.txt"
aplicar $BD
pg "-d $BD" < "$aqui/fotografia.sql" > "$tmp/foto2.txt"
diff "$tmp/foto1.txt" "$tmp/foto2.txt" > "$tmp/foto_diff.txt" || { echo "FALHOU: a 2.a aplicação mudou o esquema"; cat "$tmp/foto_diff.txt"; exit 1; }
echo "OK  IDEMPOTENTE: depois da 2.a aplicação o esquema é IGUAL ao da 1.a ($(wc -l < "$tmp/foto1.txt") linhas de fotografia)"
[ "$(um "select count(*) from pg_trigger where tgrelid = 'public.orders'::regclass and tgname like 'zzzzz_pedido_promessa_%'")" = "4" ] \
  || { echo "FALHOU: os 4 gatilhos não estão lá uma vez cada"; exit 1; }
echo "OK  os 4 gatilhos zzzzz_pedido_promessa_* existem, uma vez cada"
[ "$(um "select string_agg(value::text, ',' order by key) from public.platform_settings where key in ('feature_tempos_justos', 'feature_garantia_pontualidade')")" = "false,false" ] \
  || { echo "FALHOU: os interruptores não nasceram desligados"; exit 1; }
echo "OK  feature_tempos_justos e feature_garantia_pontualidade nascem false"

echo "== 3. comparação com a PROPOSTA de 05/12 (noutra base)"
nova_base prova_b15s_antiga
pg "-d prova_b15s_antiga" < "$antiga"
pg "-d prova_b15s_antiga" < "$aqui/fotografia.sql" > "$tmp/foto_antiga.txt"
diff "$tmp/foto_antiga.txt" "$tmp/foto1.txt" > "$tmp/dif_antiga.txt" || { echo "FALHOU: diferente da PROPOSTA de 05/12:"; cat "$tmp/dif_antiga.txt"; exit 1; }
echo "OK  IGUAL à PROPOSTA de 05/12 em tudo ($(wc -l < "$tmp/foto1.txt") linhas: funções com corpo e permissões, tabelas, colunas, restrições, índices, políticas, gatilhos, definições)"
pg "-d postgres -c 'drop database if exists prova_b15s_antiga'" >/dev/null

echo "== 4. afirmacoes do bloco (b15/prova_b15.sql)"
pg "-d $BD" < "$b15/prova_b15.sql"
pg "-d postgres -c 'drop database if exists $BD'" >/dev/null

echo "== 5. prova do revisor de dinheiro, com as 3 partes"
sed -e "s#^aqui=.*#aqui=\"$b15\"#" -e "s#^proposta=.*#proposta=\"$tmp/todas.sql\"#" "$b15/correr_prova_revisor.sh" > "$tmp/revisor.sh"
grep -q "proposta=\"$tmp/todas.sql\"" "$tmp/revisor.sh" || { echo "FALHOU: não consegui apontar a prova do revisor para as partes"; exit 1; }
bash "$tmp/revisor.sh"

echo "== 6. PROVA_EM_ROLLBACK_b15.sql (numa base limpa, interruptores desligados)"
nova_base prova_b15s_rb 2>/dev/null
aplicar prova_b15s_rb 2>/dev/null
cp "$aqui/PROVA_EM_ROLLBACK_b15.sql" "$tmp/bloco.sql"
chmod 644 "$tmp/bloco.sql"
saida_rb="$(pg "-d prova_b15s_rb -v bloco=$tmp/bloco.sql" < "$b15/prova_rollback.sql" 2>&1)"
echo "$saida_rb" | sed "s#$tmp/bloco.sql#PROVA_EM_ROLLBACK_b15.sql#"
echo "$saida_rb" | grep -q "RESULT TUDO CERTO | pedidos_na_prova=2 atrasado=pago tokens=200 token_criado=t a_horas=sem linha (certo) segunda_corrida_pagos=0" \
  || { echo "FALHOU: a prova em rollback não deu TUDO CERTO"; exit 1; }
echo "$saida_rb" | grep -q "^OK  ROLLBACK" || { echo "FALHOU: a prova em rollback deixou alguma coisa escrita"; exit 1; }
pg "-d postgres -c 'drop database if exists prova_b15s_rb'" >/dev/null 2>&1
rm -rf "$tmp"
echo "B15 SEM DROP: TUDO CORRIDO ATE AO FIM"

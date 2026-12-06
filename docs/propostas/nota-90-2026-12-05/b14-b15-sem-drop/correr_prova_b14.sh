#!/usr/bin/env bash
# B14 · versão SEM APAGAR NADA (06/12/2026) · prova no Postgres LOCAL do contentor (nunca em produção).
#   service postgresql start
#   bash docs/propostas/nota-90-2026-12-05/b14-b15-sem-drop/correr_prova_b14.sh > docs/propostas/nota-90-2026-12-05/b14-b15-sem-drop/saida_prova_b14.txt 2>&1
#
# O que faz, numa base descartável (prova_b14s), por ordem:
#   0. confere que as 4 partes não têm DROP e que cada REVOKE é de função/tabela NOVA;
#   1. monta a base de brincar (a mesma do B14: cópias fiéis das funções oficiais de produção)
#      e fotografa a wallet_credit_generic e a restrição dos tipos da carteira;
#   2. REVERSÃO: fotografa o esquema, aplica as 4 partes, confirma que o REVERTER_b14.sql
#      RECUSA correr com um cartão pago por resgatar, tira esse cartão, reverte e compara com a
#      fotografia (tem de ficar igual); reverter outra vez não rebenta;
#   3. aplica as 4 partes DUAS vezes e compara a fotografia do esquema depois da 1.ª e da 2.ª
#      (tem de ser igual: idempotente);
#   4. compara com a PROPOSTA de 05/12 aplicada noutra base: só podem mudar a carteira
#      (wallet_credit_generic fica, a restrição fica, nasce wallet_credit_gift_card) e o corpo
#      de cartao_presente_resgatar (chama a função nova);
#   5. afirmações do bloco (adaptadas), do revisor (adaptadas) e das correções de 06/12;
#   6. o PROVA_EM_ROLLBACK_b14.sql tal como está (o que se corre em produção): "TUDO CERTO" e
#      não deixa nada escrito;
#   7. corridas com ligações psql a sério ao mesmo tempo (12 resgates do mesmo cartão; C3, C2,
#      C4; C5 = 8 créditos com a mesma chave pela wallet_credit_gift_card);
#   8. REVERSÃO com linhas de cartões já na carteira: tabelas e funções saem, as linhas ficam.
set -euo pipefail
aqui="$(cd "$(dirname "$0")" && pwd)"
raiz="$(cd "$aqui/../../../.." && pwd)"
b14="$aqui/../b14"
mig="$raiz/supabase/migrations"
partes=(
  "$mig/PROPOSTA_20261206_nota90_b14_parte1_presente.sql"
  "$mig/PROPOSTA_20261206_nota90_b14_parte2_cartao_tabelas_carteira.sql"
  "$mig/PROPOSTA_20261206_nota90_b14_parte3_cartao_funcoes.sql"
  "$mig/PROPOSTA_20261206_nota90_b14_parte4_crons.sql"
)
antiga="$mig/PROPOSTA_20261205_nota90_b14_presente_cartao.sql"
tmp="$(mktemp -d)"
chmod 777 "$tmp"
BD=prova_b14s
pg() { su postgres -c "psql -X -q -v ON_ERROR_STOP=1 $*"; }
um() { su postgres -c "psql -X -q -At -v ON_ERROR_STOP=1 -d $BD -c \"$1\""; }
aplicar() { for p in "${partes[@]}"; do pg "-d $1" < "$p"; done; }
portao() {
  su postgres -c "psql -X -q -At -d $BD -c \"select pg_advisory_lock(4242); select pg_sleep(2.5);\"" >/dev/null 2>&1 &
  sleep 0.5
}
em_paralelo() {
  su postgres -c "psql -X -q -At -d $BD -c \"select set_config('request.jwt.claim.sub', '$2', false); set role $3; select pg_advisory_lock_shared(4242); $4\"" \
    > "$1" 2>&1 &
}
conta() { cat "$tmp"/$1 2>/dev/null | grep -c "$2" || true; }

echo "== 0. as partes não apagam nada"
cat "${partes[@]}" > "$tmp/todas.sql"
if grep -niE '\bdrop\b' "${partes[@]}"; then echo "FALHOU: há DROP nas partes"; exit 1; fi
novos="$(grep -oiE '^create (or replace function|table if not exists) public\.[a-z0-9_]+' "$tmp/todas.sql" | awk '{print $NF}' | sed 's/^public\.//' | sort -u)"
grep -iE '\brevoke\b' "${partes[@]}" | while IFS= read -r linha; do
  alvo="$(echo "$linha" | sed -E 's/.*revoke all on (function )?public\.([a-z0-9_]+).*/\2/I')"
  echo "$novos" | grep -qx "$alvo" || { echo "FALHOU: REVOKE de um objeto que não é novo: $linha"; exit 1; }
done
echo "OK  0 DROP nas 4 partes; $(grep -ciE '\brevoke\b' "$tmp/todas.sql") REVOKE, todos de funções/tabelas criadas nas próprias partes"
grep -q "wallet_credit_generic(" "${partes[2]}" && { echo "FALHOU: a parte 3 ainda chama a wallet_credit_generic"; exit 1; }
echo "OK  o resgate chama a função nova wallet_credit_gift_card (nenhuma parte chama a wallet_credit_generic)"

for b in $BD prova_b14s_antiga; do pg "-d postgres -c 'drop database if exists $b'" >/dev/null; pg "-d postgres -c 'create database $b'" >/dev/null; done
pg "-d $BD" < "$b14/00_base_local.sql"
um "create schema prova_antes;
    create table prova_antes.generic as select md5(p.prosrc) as corpo, coalesce(p.proacl::text, '') as acl
      from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'wallet_credit_generic';
    create table prova_antes.kind_check as select pg_get_constraintdef(oid) as def from pg_constraint where conname = 'wallet_transactions_kind_check';
    grant usage on schema prova_antes to anon, authenticated, service_role;
    grant select on all tables in schema prova_antes to anon, authenticated, service_role;" >/dev/null

echo "== 2. REVERSAO: fotografia, partes, reverter, comparar"
pg "-d $BD" < "$b14/prova_b14_reversao_antes.sql"
aplicar $BD 2>/dev/null
um "insert into auth.users (id, email) values ('99000000-0000-0000-0000-000000000099', 'reversao@x.pt');
    update public.platform_settings set value = 'true'::jsonb where key = 'feature_cartao_presente';
    select public.cartao_presente_ligar_pagamento((public.cartao_presente_criar('99000000-0000-0000-0000-000000000099', 500, 'card') ->> 'id')::uuid, 'pi_reversao', 'empresa');
    select public.cartao_presente_marcar_pago(id, 'pi_reversao', 500) from public.cartoes_presente;" >/dev/null
if pg "-d $BD" < "$aqui/REVERTER_b14.sql" > "$tmp/trava.txt" 2>&1; then
  echo "FALHOU: o reverter correu com um cartão pago por resgatar"; exit 1
fi
grep -q "REVERTER B14 RECUSADO: há 1 cartões pagos por resgatar (500 cêntimos de clientes)" "$tmp/trava.txt" \
  || { echo "FALHOU: o reverter falhou por outra razão:"; cat "$tmp/trava.txt"; exit 1; }
echo "OK  REVERSÃO: com 1 cartão pago por resgatar (5,00 € de um cliente) o reverter RECUSA correr"
um "delete from public.cartoes_presente; delete from auth.users where id = '99000000-0000-0000-0000-000000000099';" >/dev/null
pg "-d $BD" < "$aqui/REVERTER_b14.sql"
pg "-d $BD" < "$aqui/prova_b14_reversao_depois.sql"
pg "-d $BD" < "$aqui/REVERTER_b14.sql" 2>/dev/null
echo "OK  REVERSÃO: correr o reverter duas vezes não dá erro"

echo "== 3. partes, 1.a vez e 2.a vez (idempotente)"
aplicar $BD
pg "-d $BD" < "$aqui/fotografia.sql" > "$tmp/foto1.txt"
[ "$(um "select value::text from public.platform_settings where key = 'feature_cartao_presente'")" = "false" ] \
  || { echo "FALHOU: o interruptor do cartão-presente não nasceu desligado"; exit 1; }
[ "$(um "select value::text from public.platform_settings where key = 'feature_enviar_presente'")" = "false" ] \
  || { echo "FALHOU: o interruptor do presente não nasceu desligado"; exit 1; }
echo "OK  ACABADA DE APLICAR: feature_cartao_presente e feature_enviar_presente nascem false"
aplicar $BD
pg "-d $BD" < "$aqui/fotografia.sql" > "$tmp/foto2.txt"
diff "$tmp/foto1.txt" "$tmp/foto2.txt" > "$tmp/foto_diff.txt" || { echo "FALHOU: a 2.a aplicação mudou o esquema"; cat "$tmp/foto_diff.txt"; exit 1; }
echo "OK  IDEMPOTENTE: depois da 2.a aplicação o esquema é IGUAL ao da 1.a ($(wc -l < "$tmp/foto1.txt") linhas de fotografia: funções, permissões, tabelas, colunas, restrições, índices, políticas, gatilhos, definições)"

echo "== 4. comparação com a PROPOSTA de 05/12 (noutra base)"
pg "-d prova_b14s_antiga" < "$b14/00_base_local.sql"
pg "-d prova_b14s_antiga" < "$antiga"
pg "-d prova_b14s_antiga" < "$aqui/fotografia.sql" > "$tmp/foto_antiga.txt"
diff "$tmp/foto_antiga.txt" "$tmp/foto1.txt" | grep -E '^[<>]' > "$tmp/dif_antiga.txt" || true
cat "$tmp/dif_antiga.txt"
inesperado="$(grep -vE '^[<>] (funcao (wallet_credit_generic|wallet_credit_gift_card|cartao_presente_resgatar)\(|restricao wallet_transactions\.wallet_transactions_kind_check )' "$tmp/dif_antiga.txt" || true)"
[ -z "$inesperado" ] || { echo "FALHOU: diferenças inesperadas face à PROPOSTA de 05/12:"; echo "$inesperado"; exit 1; }
echo "OK  IGUAL à PROPOSTA de 05/12 em tudo, menos: wallet_credit_generic (fica a de produção), restrição dos tipos (fica a de produção), wallet_credit_gift_card (nova) e cartao_presente_resgatar (chama a nova)"
pg "-d postgres -c 'drop database if exists prova_b14s_antiga'" >/dev/null

echo "== 5. afirmacoes"
pg "-d $BD" < "$aqui/prova_b14.sql"
pg "-d $BD" < "$aqui/prova_b14_revisor.sql"
pg "-d $BD" < "$b14/prova_b14_correcoes_2026_12_06.sql"

echo "== 6. PROVA_EM_ROLLBACK_b14.sql (o que o dono corre em produção)"
cp "$aqui/PROVA_EM_ROLLBACK_b14.sql" "$tmp/rollback.sql"
sed -i "0,/00000000-0000-0000-0000-000000000000/s//11000000-0000-0000-0000-000000000001/" "$tmp/rollback.sql"
sed -i "0,/00000000-0000-0000-0000-000000000000/s//11000000-0000-0000-0000-000000000003/" "$tmp/rollback.sql"
sed -i "0,/00000000-0000-0000-0000-000000000000/s//40000000-0000-0000-0000-000000000004/" "$tmp/rollback.sql"
grep -q "00000000-0000-0000-0000-000000000000" "$tmp/rollback.sql" && { echo "FALHOU: ficou um uuid por trocar"; exit 1; }
contagem="select (select count(*) from public.cartoes_presente) || '/' || (select count(*) from public.wallet_transactions) || '/' || (select count(*) from public.cartao_presente_tentativas) || '/' || (select count(*) from public.admin_notifications) || '/' || (select coalesce(sum(free_balance_cents), 0) from public.client_wallets) || '/' || (select md5(string_agg(key || value::text, ',' order by key)) from public.platform_settings)"
antes_rb="$(um "$contagem")"
if pg "-d $BD" < "$tmp/rollback.sql" > "$tmp/rollback.txt" 2>&1; then
  echo "FALHOU: o bloco de prova não acabou em exceção (deixava dados escritos)"; exit 1
fi
grep -o "RESULT .*" "$tmp/rollback.txt" | head -1
grep -q "RESULT TUDO CERTO" "$tmp/rollback.txt" || { echo "FALHOU: a prova em rollback não deu TUDO CERTO"; cat "$tmp/rollback.txt"; exit 1; }
[ "$(um "$contagem")" = "$antes_rb" ] || { echo "FALHOU: a prova em rollback deixou alguma coisa escrita"; exit 1; }
echo "OK  PROVA EM ROLLBACK: deu TUDO CERTO e não deixou nada escrito (cartões/linhas da carteira/tentativas/avisos/saldos/definições iguais: $antes_rb)"

echo "== 7. corrida: 12 resgates do mesmo cartao ao mesmo tempo"
pg "-d $BD" < "$b14/prova_b14_corrida_antes.sql" > "$tmp/codigo.txt"
codigo="$(tr -d '[:space:]' < "$tmp/codigo.txt")"
contas=(a0000000-0000-0000-0000-00000000000a b0000000-0000-0000-0000-00000000000b c0000000-0000-0000-0000-00000000000c)
portao
for i in $(seq 1 12); do
  uid="${contas[$((i % 3))]}"
  em_paralelo "$tmp/corrida_$i.txt" "$uid" authenticated "select public.cartao_presente_resgatar('$codigo') ->> 'ok';"
done
wait
certos="$(conta 'corrida_*.txt' '^true$')"
echo "resgates aceites em 12 ao mesmo tempo: $certos"
pg "-d $BD -v certos=$certos" < "$b14/prova_b14_corrida_depois.sql"

echo "== corridas do revisor (C3, C2, C4, C5)"
pg "-d $BD" < "$b14/prova_b14_corridas_revisor_antes.sql" > "$tmp/c4_cartoes.txt"
portao
for i in $(seq 1 8); do
  em_paralelo "$tmp/c3_$i.txt" "" service_role "select public.cartao_presente_criar('22000000-0000-0000-0000-000000000022', 500, 'card') ->> 'ok';"
done
wait
c3="$(conta 'c3_*.txt' '^true$')"
echo "C3 compras aceites em 8 ao mesmo tempo (limite 3): $c3"
um "update public.platform_settings set value = '50'::jsonb where key = 'cartao_presente_compras_dia';" >/dev/null
portao
for i in $(seq 7 16); do
  uid="22000000-0000-0000-0000-0000000000$(printf '%02d' "$i")"
  em_paralelo "$tmp/c2_$i.txt" "" service_role "select public.cartao_presente_criar('$uid', 1000, 'card') ->> 'ok';"
done
wait
c2="$(conta 'c2_*.txt' '^true$')"
echo "C2 compras aceites em 10 ao mesmo tempo (cabe 1 no teto): $c2"
portao
while read -r i resgata id codigo4; do
  [ -n "$i" ] || continue
  em_paralelo "$tmp/c4_resgate_$i.txt" "$resgata" authenticated "select public.cartao_presente_resgatar('$codigo4') ->> 'ok';"
  em_paralelo "$tmp/c4_pedido_$i.txt" "40000000-0000-0000-0000-000000000004" authenticated "select public.admin_cartao_presente_pedir_reembolso('$id'::uuid, 'corrida do revisor') ->> 'ok';"
done < "$tmp/c4_cartoes.txt"
wait
c4r="$(conta 'c4_resgate_*.txt' '^true$')"
c4p="$(conta 'c4_pedido_*.txt' '^true$')"
echo "C4 em 6 cartões: resgates aceites $c4r, pedidos de devolução aceites $c4p"
portao
for i in $(seq 1 8); do
  em_paralelo "$tmp/c5_$i.txt" "" service_role "select public.wallet_credit_gift_card('22000000-0000-0000-0000-000000000023', 700, 'corrida do revisor', 'gift_card:corrida-do-revisor');"
done
wait
c5ok="$(conta 'c5_*.txt' '"credited_cents": 700')"
c5ja="$(conta 'c5_*.txt' 'already_credited')"
c5erro="$(conta 'c5_*.txt' 'ERROR')"
echo "C5 em 8 créditos com a mesma chave: creditou $c5ok, já creditado $c5ja, recusados pela base $c5erro"
pg "-d $BD -v c2=$c2 -v c3=$c3 -v c4_resgates=$c4r -v c4_pedidos=$c4p -v c5_ok=$c5ok -v c5_ja=$c5ja -v c5_erro=$c5erro" \
  < "$aqui/prova_b14_corridas_revisor_depois.sql"

echo "== 8. REVERSAO com linhas de cartões na carteira"
linhas="$(um "select count(*) || ' linhas, ' || sum(amount_cents) || ' cêntimos' from public.wallet_transactions where idempotency_key like 'gift_card:%'")"
um "update public.cartoes_presente set estado = 'expirado', expirado_em = now() where estado = 'pago';" >/dev/null
pg "-d $BD" < "$aqui/REVERTER_b14.sql" 2> "$tmp/reverter2.txt"
grep -q "linhas de cartões-presente na carteira" "$tmp/reverter2.txt" || { echo "FALHOU: o reverter não avisou das linhas"; cat "$tmp/reverter2.txt"; exit 1; }
[ "$(um "select count(*) from pg_class where relnamespace = 'public'::regnamespace and relname in ('cartoes_presente', 'pedido_presentes', 'cartao_presente_tentativas')")" = "0" ] \
  || { echo "FALHOU: sobraram tabelas"; exit 1; }
[ "$(um "select count(*) from pg_proc where pronamespace = 'public'::regnamespace and (proname like '%presente%' or proname like '\_b14\_%' or proname = 'wallet_credit_gift_card')")" = "0" ] \
  || { echo "FALHOU: sobraram funções do bloco"; exit 1; }
[ "$(um "select count(*) || ' linhas, ' || sum(amount_cents) || ' cêntimos' from public.wallet_transactions where idempotency_key like 'gift_card:%'")" = "$linhas" ] \
  || { echo "FALHOU: a reversão mexeu nas linhas da carteira"; exit 1; }
[ "$(um "select string_agg(pronargs::text, ',') from pg_proc where pronamespace = 'public'::regnamespace and proname = 'wallet_credit_generic'")" = "5" ] \
  || { echo "FALHOU: a wallet_credit_generic devia continuar a de 5 parâmetros"; exit 1; }
echo "OK  REVERSÃO com dinheiro já creditado: tabelas e funções do bloco saem; as $linhas de cartões na carteira ficam intactas; a wallet_credit_generic continua a de 5 parâmetros"

rm -rf "$tmp"
pg "-d postgres -c 'drop database if exists $BD'" >/dev/null
echo "B14 SEM DROP: TUDO CORRIDO ATE AO FIM"

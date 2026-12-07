#!/usr/bin/env bash
# B38 · corre a prova no Postgres 16 LOCAL do contentor (nunca em produção).
#   service postgresql start
#   bash docs/propostas/nota-90-2026-12-05/b38/correr_prova.sh > docs/propostas/nota-90-2026-12-05/b38/saida_prova.txt 2>&1
#
# O que faz, numa base descartável (prova_b38), por ordem:
#   0. as 3 partes não têm DROP nem REVOKE de coisas que já existem;
#   1. REVERSÃO: fotografa o esquema, aplica as 3 partes, confirma que o REVERTER_b38.sql RECUSA
#      correr com um pedido a meio de pagar, tira-o, reverte e compara com a fotografia;
#   2. aplica as 3 partes DUAS vezes (a 2.ª não muda nada: fotografias iguais);
#   3. afirmações (prova_b38.sql): permissões, montar, cotar à mão, link, página, pagar, sincronizar,
#      RGPD, painel, SMS;
#   4. o PROVA_EM_ROLLBACK_b38.sql (o que o dono corre em produção) dá TUDO CERTO e não deixa nada;
#   5. corrida: 12 toques em "Pagar" ao mesmo tempo no mesmo link → só 1 reserva o pagamento;
#      corrida: 12 sincronizações ao mesmo tempo → 1 só mensagem "pago" por pessoa.
set -euo pipefail
aqui="$(cd "$(dirname "$0")" && pwd)"
raiz="$(cd "$aqui/../../../.." && pwd)"
partes=(
  "$raiz/supabase/migrations/PROPOSTA_20261206_nota90_b38_parte1_tabelas.sql"
  "$raiz/supabase/migrations/PROPOSTA_20261206_nota90_b38_parte2_funcoes.sql"
  "$raiz/supabase/migrations/PROPOSTA_20261206_nota90_b38_parte3_cron.sql"
)
tmp="$(mktemp -d)"
chmod 777 "$tmp"
pg() { su postgres -c "psql -X -q -v ON_ERROR_STOP=1 $*"; }
um() { su postgres -c "psql -X -q -At -v ON_ERROR_STOP=1 -d prova_b38 -c \"$1\""; }
aplicar() { for p in "${partes[@]}"; do pg "-d prova_b38" < "$p"; done; }
foto() { pg "-d prova_b38" < "$aqui/fotografia.sql" > "$1"; }

echo "== 0. as partes não apagam nada"
for p in "${partes[@]}"; do
  if grep -inE '^\s*drop\s' "$p"; then echo "FALHOU: DROP em $(basename "$p")"; exit 1; fi
  # cada REVOKE tem de ser de uma tabela/função/sequência criada no próprio ficheiro
  while read -r alvo; do
    nome="$(echo "$alvo" | sed -E 's/\(.*//')"
    grep -qiE "create (or replace )?(function|table( if not exists)?) $nome\b|create table if not exists ${nome%_id_seq}" "$p" \
      || { echo "FALHOU: REVOKE de coisa que não nasce neste ficheiro: $alvo"; exit 1; }
  done < <(grep -ioE 'revoke all on (function|table|sequence) [a-z0-9_.]+' "$p" | awk '{print $5}')
done
echo "OK  0 DROP e todos os REVOKE são de objetos novos (nas 3 partes)"
md5sum "${partes[@]}" | sed "s#$raiz/##"

pg "-d postgres -c 'drop database if exists prova_b38'" >/dev/null
pg "-d postgres -c 'create database prova_b38'" >/dev/null
pg "-d prova_b38" < "$aqui/00_base_local.sql"

echo "== 1. REVERSÃO"
foto "$tmp/antes.txt"
aplicar
um "update platform_settings set value = 'true'::jsonb where key = 'feature_pedido_telefone';
    insert into pedidos_telefone (telefone_quem_liga, user_id, restaurant_id, estado, payment_intent_id)
    values ('+351912345678', '11000000-0000-0000-0000-000000000001', 'loja-parceira', 'a_pagar', 'pi_rev');" >/dev/null
if pg "-d prova_b38" < "$aqui/REVERTER_b38.sql" > "$tmp/trava.txt" 2>&1; then
  echo "FALHOU: o reverter correu com um pedido a meio de pagar"; exit 1
fi
grep -q "REVERTER B38 RECUSADO: há 1 pedidos por telefone a meio de pagar" "$tmp/trava.txt" \
  || { echo "FALHOU: o reverter falhou por outra razão:"; cat "$tmp/trava.txt"; exit 1; }
[ "$(um "select count(*) from pedidos_telefone")" = "1" ] || { echo "FALHOU: a recusa mexeu na tabela"; exit 1; }
echo "OK  REVERSÃO: com 1 pedido a meio de pagar o reverter RECUSA e não mexe em nada"
um "delete from pedidos_telefone;" >/dev/null
pg "-d prova_b38" < "$aqui/REVERTER_b38.sql"
foto "$tmp/depois_reverter.txt"
diff "$tmp/antes.txt" "$tmp/depois_reverter.txt" || { echo "FALHOU: o reverter não deixou o esquema como estava"; exit 1; }
echo "OK  REVERSÃO: o esquema ficou IGUAL ao de antes ($(wc -l < "$tmp/antes.txt") linhas comparadas)"
pg "-d prova_b38" < "$aqui/REVERTER_b38.sql" 2>/dev/null
echo "OK  REVERSÃO: correr o reverter duas vezes não dá erro"

echo "== 2. as 3 partes, 1.a e 2.a vez"
aplicar
foto "$tmp/uma.txt"
aplicar
foto "$tmp/duas.txt"
diff "$tmp/uma.txt" "$tmp/duas.txt" || { echo "FALHOU: aplicar duas vezes mudou o esquema"; exit 1; }
echo "OK  IDEMPOTENTE: aplicar duas vezes = aplicar uma ($(wc -l < "$tmp/uma.txt") linhas comparadas)"
[ "$(um "select count(*) from platform_settings where key like 'pedido_telefone%' or key = 'feature_pedido_telefone'")" = "9" ] \
  || { echo "FALHOU: não nasceram as 9 definições"; exit 1; }
echo "OK  9 definições, nenhuma repetida"

echo "== 3. afirmações"
if pg "-d prova_b38" < "$aqui/prova_b38.sql" > "$tmp/prova.txt" 2>&1; then
  sed -n 's/^.*NOTICE:  //p' "$tmp/prova.txt"
else
  sed -n 's/^.*NOTICE:  //p' "$tmp/prova.txt"; grep -v NOTICE "$tmp/prova.txt"; echo "FALHOU nas afirmações"; exit 1
fi

echo "== 4. PROVA EM ROLLBACK (o que o dono corre em produção)"
sed "s/00000000-0000-0000-0000-000000000000/12000000-0000-0000-0000-000000000001/" "$aqui/PROVA_EM_ROLLBACK_b38.sql" > "$tmp/rollback.sql"
contagem="select (select count(*) from pedidos_telefone) || '/' || (select count(*) from pedido_telefone_mensagens) || '/' || (select count(*) from orders) || '/' || (select count(*) from payment_drafts) || '/' || (select md5(string_agg(key || value::text, ',' order by key)) from platform_settings)"
um "update platform_settings set value = 'false'::jsonb where key = 'feature_pedido_telefone';" >/dev/null
antes_rb="$(um "$contagem")"
if pg "-d prova_b38" < "$tmp/rollback.sql" > "$tmp/rollback.txt" 2>&1; then
  echo "FALHOU: o bloco de prova não acabou em exceção (deixava dados escritos)"; exit 1
fi
grep -o "RESULT .*" "$tmp/rollback.txt" | head -1
grep -q "RESULT TUDO CERTO" "$tmp/rollback.txt" || { echo "FALHOU: o bloco de prova em rollback não deu TUDO CERTO"; cat "$tmp/rollback.txt"; exit 1; }
[ "$(um "$contagem")" = "$antes_rb" ] || { echo "FALHOU: o bloco de prova deixou alguma coisa escrita"; exit 1; }
echo "OK  PROVA EM ROLLBACK: TUDO CERTO e nada ficou escrito (pedidos/mensagens/orders/rascunhos/definições iguais: $antes_rb)"

echo "== 5. corridas (ligações psql a sério ao mesmo tempo)"
um "update platform_settings set value = 'true'::jsonb where key = 'feature_pedido_telefone';" >/dev/null
id="$(um "select public.pedido_telefone_montar(jsonb_build_object('telefone','964444555','user_id','50000000-0000-0000-0000-000000000005','nome','Corrida','loja_id','loja-parceira','lat',40.54,'lng',-7.265,'itens',jsonb_build_array(jsonb_build_object('product_id','sopa','quantidade',1))))->>'id'")"
um "select public.pedido_telefone_cotar('$id');" >/dev/null
codigo="$(um "select substring(public.pedido_telefone_confirmar('$id', true, 'x', 'familiar', 'Rui', '936000999')->>'url' from 'c=(.*)\$')")"
su postgres -c "psql -X -q -At -d prova_b38 -c \"select pg_advisory_lock(4242); select pg_sleep(2.5);\"" >/dev/null 2>&1 &
sleep 0.5
for i in $(seq 1 12); do
  su postgres -c "psql -X -q -At -d prova_b38 -c \"set role service_role; select pg_advisory_lock_shared(4242); select coalesce(r->>'erro', r->>'ok') from (select public.pedido_telefone_reservar_pagamento('$codigo') r) s;\"" \
    > "$tmp/corrida_$i.txt" 2>&1 &
done
wait
certos="$(cat "$tmp"/corrida_*.txt | grep -c '^true$' || true)"
a_preparar="$(cat "$tmp"/corrida_*.txt | grep -c '^a_preparar$' || true)"
erros="$(cat "$tmp"/corrida_*.txt | grep -ci 'error' || true)"
[ "$certos" = "1" ] && [ "$erros" = "0" ] || { echo "FALHOU corrida: reservas=$certos erros=$erros"; cat "$tmp"/corrida_*.txt; exit 1; }
echo "OK  CORRIDA: 12 toques em \"Pagar\" ao mesmo tempo → 1 reserva o pagamento, os outros ouvem \"a preparar\" ($a_preparar respostas), 0 erros"

# corrida do sincronizar: pago, 12 sincronizações ao mesmo tempo → 1 mensagem "pago" e 1 "pago_familiar"
draft="$(um "select gen_random_uuid()")"
cobrar="$(um "select cobrar_cents from pedidos_telefone where id = '$id'")"
[ "$(um "set role service_role; select public.pedido_telefone_ligar_pagamento('$id', '$draft', 'pi_corrida', 'empresa', $cobrar)->>'ok'")" = "true" ] \
  || { echo "FALHOU: ligar o pagamento da corrida"; exit 1; }
um "insert into payment_drafts (id, payment_intent_id, used_at, order_id) values ('$draft', 'pi_corrida', now(), 'ord-corrida');
    insert into orders (id, status) values ('ord-corrida', 'preparing');" >/dev/null
su postgres -c "psql -X -q -At -d prova_b38 -c \"select pg_advisory_lock(4242); select pg_sleep(2.5);\"" >/dev/null 2>&1 &
sleep 0.5
for i in $(seq 1 12); do
  su postgres -c "psql -X -q -At -d prova_b38 -c \"set role service_role; select pg_advisory_lock_shared(4242); select public.pedido_telefone_sincronizar()->>'pagos';\"" \
    > "$tmp/sinc_$i.txt" 2>&1 &
done
wait
pagos="$(cat "$tmp"/sinc_*.txt | grep -E '^[0-9]+$' | awk '{s+=$1} END {print s+0}')"
erros="$(cat "$tmp"/sinc_*.txt | grep -ci 'error' || true)"
msgs="$(um "select count(*) from pedido_telefone_mensagens where pedido_id = '$id' and tipo in ('pago', 'pago_familiar')")"
[ "$pagos" = "1" ] && [ "$msgs" = "2" ] && [ "$erros" = "0" ] || { echo "FALHOU corrida sincronizar: pagos=$pagos msgs=$msgs erros=$erros"; cat "$tmp"/sinc_*.txt; exit 1; }
echo "OK  CORRIDA: 12 sincronizações ao mesmo tempo → 1 pago, 2 mensagens (uma a quem liga, uma ao familiar), 0 erros"

# 6. as partes puras da Edge (telemóvel, código do link, assinatura da Zadarma) em Node
echo "== 6. lógica da Edge pedido-telefone (Node)"
node --experimental-strip-types --no-warnings "$aqui/prova_logica.mjs" \
  || { echo "FALHOU: prova_logica.mjs"; exit 1; }

echo "== FIM: tudo certo"

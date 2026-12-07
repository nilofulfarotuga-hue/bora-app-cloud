#!/usr/bin/env bash
# B36 · Moeda da Guarda · corre a prova no Postgres 16 LOCAL do contentor (nunca em produção).
#   service postgresql start
#   bash docs/propostas/nota-90-2026-12-05/b36/correr_prova.sh
# 1) Base descartável prova_b36: base de brincar + corpo de PRODUÇÃO do acerto do parceiro
#    (confere o md5 c75aae3e…) + dados; guarda o acerto "antes"; aplica as 2 PROPOSTA DUAS
#    vezes (idempotentes) e corre as afirmações (prova_b36.sql).
# 2) As PROPOSTA não têm DROP nem REVOKE de coisa que já exista.
# 3) A GUARDA da parte 2: com o corpo do acerto mudado, a parte 2 pára e não troca nada.
# 4) PROVA_EM_ROLLBACK_b36.sql (a que se corre em produção depois de aplicar) numa base limpa:
#    acaba em "RESULT TUDO CERTO" e não deixa nada escrito.
# 5) REVERTER_b36.sql volta a pôr o corpo de produção byte a byte (md5 c75aae3e…).
set -euo pipefail
aqui="$(cd "$(dirname "$0")" && pwd)"
raiz="$(cd "$aqui/../../../.." && pwd)"
p1="$raiz/supabase/migrations/PROPOSTA_20261206_nota90_b36_parte1_moeda_guarda.sql"
p2="$raiz/supabase/migrations/PROPOSTA_20261206_nota90_b36_parte2_acerto.sql"
pg() { su postgres -c "psql -X -q -v ON_ERROR_STOP=1 $*"; }
md5_acerto() { su postgres -c "psql -X -At -d $1 -c \"select md5(prosrc) from pg_proc where proname = 'compute_partner_weekly_settlement'\""; }
base_limpa() {
  pg "-d postgres -c 'drop database if exists $1'" >/dev/null 2>&1
  pg "-d postgres -c 'create database $1'" >/dev/null
  pg "-d $1" < "$aqui/00_base_local.sql" >/dev/null 2>&1
  pg "-d $1" < "$aqui/01_compute_producao.sql" >/dev/null
}

echo "== 1. base + corpo de produção"
base_limpa prova_b36
m="$(md5_acerto prova_b36)"; echo "md5 do acerto copiado de produção: $m"
test "$m" = "c75aae3e25447d8577574cc9a964745f"
pg "-d prova_b36" < "$aqui/02_dados.sql" >/dev/null
echo "== PROPOSTA parte 1 e 2, 1.a vez"
pg "-d prova_b36" < "$p1" 2>&1 | grep -v NOTICE || true
pg "-d prova_b36" < "$p2" 2>&1 | grep -v NOTICE || true
echo "== PROPOSTA parte 1 e 2, 2.a vez (idempotente)"
pg "-d prova_b36" < "$p1" 2>&1 | grep -v 'already exists, skipping' || true
pg "-d prova_b36" < "$p2" 2>&1 | grep -v 'already exists, skipping' || true
m="$(md5_acerto prova_b36)"; echo "md5 do acerto depois da parte 2: $m"
test "$m" = "b026ae6f65b24c2f6077df1032c97a58"
echo "== afirmações"
saida="$(pg "-d prova_b36" < "$aqui/prova_b36.sql" 2>&1)"
echo "$saida" | grep -E 'OK:|FALHOU|ERROR|FIM-AFIRMACOES' | sed 's/^psql:[^ ]* NOTICE: */  /; s/^NOTICE: */  /'
echo "$saida" | grep -q FIM-AFIRMACOES
! echo "$saida" | grep -q -E 'FALHOU|ERROR'
echo "afirmações OK: $(echo "$saida" | grep -c 'OK:')"
pg "-d postgres -c 'drop database if exists prova_b36'" >/dev/null 2>&1

echo "== 2. sem DROP nem REVOKE de coisa que já exista"
! grep -n -i 'drop' "$p1" "$p2"   # nem em comentários (o Supabase pede confirmação humana)
for f in "$p1" "$p2"; do
  grep -i -E '^\s*revoke' "$f" | grep -v -E 'moeda' && { echo "REVOKE em objeto que não é novo: $f"; exit 1; } || true
done
echo "OK: 0 vezes a palavra drop; todos os REVOKE são de objetos *moeda* criados nas próprias partes"

echo "== 3. GUARDA: corpo do acerto mudado → parte 2 pára e não troca nada"
base_limpa prova_b36_g
pg "-d prova_b36_g" < "$p1" >/dev/null 2>&1
# simula outra sessão a mexer no acerto: troca um comentário do corpo
sed 's/-- 09\/11\/2026 Volta: depositos/-- OUTRA SESSAO MEXEU: depositos/' "$aqui/01_compute_producao.sql" | pg "-d prova_b36_g" >/dev/null
antes="$(md5_acerto prova_b36_g)"
if pg "-d prova_b36_g" < "$p2" >/dev/null 2>"$aqui/.guarda.err"; then echo "FALHOU: a parte 2 passou com o corpo mudado"; exit 1; fi
grep -o 'B36 parte 2 PARADA[^.]*' "$aqui/.guarda.err" | head -1
rm -f "$aqui/.guarda.err"
test "$(md5_acerto prova_b36_g)" = "$antes"
test -z "$(su postgres -c "psql -X -At -d prova_b36_g -c \"select 1 from information_schema.columns where table_name='partner_weekly_settlements' and column_name like 'moeda_%'\"")"
echo "OK: a parte 2 parou, a função ficou igual e as colunas novas não entraram (tudo ou nada)"
pg "-d postgres -c 'drop database if exists prova_b36_g'" >/dev/null 2>&1

echo "== 4. PROVA_EM_ROLLBACK_b36.sql (a de produção) numa base limpa"
base_limpa prova_b36_rb
pg "-d prova_b36_rb" < "$aqui/02_dados.sql" >/dev/null
pg "-d prova_b36_rb" < "$p1" >/dev/null 2>&1
pg "-d prova_b36_rb" < "$p2" >/dev/null 2>&1
fot() { su postgres -c "psql -X -At -d prova_b36_rb -c \"select (select count(*) from bora_tokens)||'/'||(select count(*) from moeda_movimentos)||'/'||(select count(*) from moeda_lojas)||'/'||(select count(*) from moeda_eventos)||'/'||(select count(*) from admin_audit_log)||'/'||(select value::text from platform_settings where key='feature_moeda_guarda')\""; }
antes="$(fot)"
# troca os 4 uuid/ids de exemplo pelos da base de brincar
sed -e "s/'TROCAR-LOJA'/'loja-1'/" \
    -e "s/'TROCAR-DONO-0000-0000-000000000000'/'00000000-0000-4000-8000-0000000000d1'/" \
    -e "s/'TROCAR-CLIENTE-0000-0000-000000000000'/'00000000-0000-4000-8000-0000000000c3'/" \
    -e "s/'TROCAR-ADMIN-0000-0000-000000000000'/'a0000000-0000-4000-8000-000000000001'/" \
    "$aqui/PROVA_EM_ROLLBACK_b36.sql" > "$aqui/.rb.sql"
saida_rb="$(su postgres -c "psql -X -q -d prova_b36_rb" < "$aqui/.rb.sql" 2>&1 || true)"
rm -f "$aqui/.rb.sql"
echo "$saida_rb" | grep -o 'RESULT .*' | head -1
echo "$saida_rb" | grep -q 'RESULT TUDO CERTO'
depois="$(fot)"
echo "fotografia antes:  $antes"
echo "fotografia depois: $depois"
test "$antes" = "$depois"
echo "OK: o bloco de rollback não deixou nada escrito"

echo "== 5. REVERTER_b36.sql repõe o corpo de produção"
pg "-d prova_b36_rb" < "$aqui/REVERTER_b36.sql" >/dev/null 2>&1
m="$(md5_acerto prova_b36_rb)"; echo "md5 depois de reverter: $m"
test "$m" = "c75aae3e25447d8577574cc9a964745f"
test -z "$(su postgres -c "psql -X -At -d prova_b36_rb -c \"select 1 from pg_proc where proname like '%moeda%'\"")"
echo "OK: corpo de produção reposto e nenhuma função *moeda* ficou"
pg "-d postgres -c 'drop database if exists prova_b36_rb'" >/dev/null 2>&1
echo "FIM: prova completa"

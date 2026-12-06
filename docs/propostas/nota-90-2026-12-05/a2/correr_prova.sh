#!/usr/bin/env bash
# A2 · corre a prova no Postgres 16 LOCAL do contentor (nunca em produção).
#   bash docs/propostas/nota-90-2026-12-05/a2/correr_prova.sh
# Cria a base descartável prova_a2, monta a base de brincar, mostra o erro de
# hoje (antes_a2.sql), aplica a PROPOSTA DUAS vezes (prova que é idempotente),
# corre as afirmações e, no fim, corre o bloco "PROVA EM ROLLBACK" que vai
# comentado no fim da PROPOSTA (tal como o dono o correria) e confirma que não
# deixou nada escrito. O revisor de dinheiro juntou: prova_a2_revisor.sql
# (fronteiras), corrida_a2.sh (duas ligações ao mesmo tempo) e
# reverter_prova_a2.sh (o caminho de volta, REVERTER_a2.sql). As correções do
# revisor (06/12/2026) estão em prova_a2_correcoes.sql.
set -euo pipefail
aqui="$(cd "$(dirname "$0")" && pwd)"
raiz="$(cd "$aqui/../../../.." && pwd)"
proposta="$raiz/supabase/migrations/PROPOSTA_20261205_nota90_a2_convite_link.sql"
pg() { su postgres -c "psql -X -q -v ON_ERROR_STOP=1 $*"; }
conta() { su postgres -c "psql -X -q -At -d prova_a2 -f $aqui/conta_linhas.sql"; }
pg "-d postgres -c 'drop database if exists prova_a2'" >/dev/null
pg "-d postgres -c 'create database prova_a2'" >/dev/null
pg "-d prova_a2" < "$aqui/00_base_local.sql"
echo "== ANTES da PROPOSTA (a função de produção)"
pg "-d prova_a2" < "$aqui/antes_a2.sql"
echo "== PROPOSTA, 1.a vez"
pg "-d prova_a2" < "$proposta"
echo "== PROPOSTA, 2.a vez (idempotente)"
pg "-d prova_a2" < "$proposta"
# ── correções do revisor (06/12/2026): duas definições novas de antifraude.
# Confere os valores com que nascem e põe a REVISÃO a 0 (desligada) para as
# secções de antes, que provam os tetos com 7 e 20 convites pagos à mesma
# pessoa; a revisão é provada ligada em prova_a2_correcoes.sql (secção K1).
echo "== correções: valores com que nascem a revisão (5) e a morada (50 m)"
pg "-d prova_a2" <<'SQL'
do $$ begin
  if (select value::text from public.platform_settings where key = 'referral_revisao_acima_de') is distinct from '5'
     or (select value::text from public.platform_settings where key = 'referral_mesma_morada_metros') is distinct from '50' then
    raise exception 'FALHOU: as definições novas não nascem com 5 e 50';
  end if;
end $$;
update public.platform_settings set value = '0'::jsonb where key = 'referral_revisao_acima_de';
SQL
echo "OK  referral_revisao_acima_de nasce 5 e referral_mesma_morada_metros nasce 50 (a revisão fica a 0 até à secção K1)"
echo "== afirmacoes"
pg "-d prova_a2" < "$aqui/prova_a2.sql"
# ── revisor de dinheiro (05/12/2026): fronteiras, corridas em duas ligações e reversão
echo "== REVISOR: fronteiras, dinheiro por cobrar, conta de demonstração, pausa"
pg "-d prova_a2" < "$aqui/prova_a2_revisor.sql"
echo "== REVISOR: corridas em duas ligações"
bash "$aqui/corrida_a2.sh"
echo "== REVISOR: REVERTER (só as funções) e PROPOSTA outra vez"
bash "$aqui/reverter_prova_a2.sh" funcoes
echo "== CORREÇÕES DO REVISOR (06/12/2026): revisão acima de N, mesma morada, retirar o prémio"
pg "-d prova_a2" < "$aqui/prova_a2_correcoes.sql"
echo "== bloco PROVA EM ROLLBACK do fim da PROPOSTA (descomentado, tal como o dono o correria)"
antes="$(conta)"
bloco="$(mktemp)"
# o bloco está entre "-- do $prova$" e "-- $prova$;": tira-se o "-- " de cada linha
sed -n '/^-- do \$prova\$/,/^-- \$prova\$;/p' "$proposta" | sed 's/^-- \{0,1\}//' > "$bloco"
chmod 644 "$bloco"
su postgres -c "psql -X -q -d prova_a2 -f $bloco" 2>&1 | grep -o 'RESULT.*' || { echo "FALHOU: o bloco não devolveu RESULT"; exit 1; }
rm -f "$bloco"
depois="$(conta)"
if [ "$antes" = "$depois" ]; then
  echo "OK  o bloco em rollback não deixou nada escrito (linhas de tokens/convites/antifraude: $antes antes, $depois depois)"
else
  echo "FALHOU: o bloco deixou dados ($antes -> $depois)"; exit 1
fi
echo "== REVISOR: REVERTER com a parte opcional (tirar tudo)"
bash "$aqui/reverter_prova_a2.sh" tudo
pg "-d postgres -c 'drop database if exists prova_a2'" >/dev/null

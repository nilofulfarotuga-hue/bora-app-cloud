#!/usr/bin/env bash
# A2 · PROVA DA REVERSÃO (revisor de dinheiro, 05/12/2026), na base LOCAL
# descartável prova_a2 (nunca em produção). Chamado por correr_prova.sh.
#   reverter_prova_a2.sh funcoes   repõe as duas funções antigas (REVERTER_a2.sql
#                                  tal como está), prova que o programa volta ao
#                                  que era, aplica outra vez a PROPOSTA e prova
#                                  que volta aos 1000 + 1000
#   reverter_prova_a2.sh tudo      corre o REVERTER com a parte OPCIONAL
#                                  descomentada (tira funções, tabelas, colunas e
#                                  definições novas) e prova que o programa
#                                  antigo continua a registar e a pagar
set -euo pipefail
aqui="$(cd "$(dirname "$0")" && pwd)"
raiz="$(cd "$aqui/../../../.." && pwd)"
proposta="$raiz/supabase/migrations/PROPOSTA_20261205_nota90_a2_convite_link.sql"
reverter="$aqui/REVERTER_a2.sql"

corre() {
  local f; f="$(mktemp)"; cat > "$f"; chmod 644 "$f"
  su postgres -c "psql -X -q -At -v ON_ERROR_STOP=1 -d prova_a2 -f $f"
  local rc=$?; rm -f "$f"; return $rc
}

case "${1:-}" in
funcoes)
  corre < "$reverter"
  corre <<'SQL'
\pset tuples_only on
set client_min_messages to warning;
select prova.ok(md5(pg_get_functiondef('public.fn_referral_reward_on_first_delivery()'::regprocedure)) = '1d08cbedb59c7f9c6c9fb3f3a9eb18fa'
            and md5(pg_get_functiondef('public.client_register_with_referral(text)'::regprocedure)) = '9b23a3eb60c6a5ba6ae06c3e48694e51',
  'REVERTER: as duas funções ficam iguais às de produção de 05/12/2026, letra a letra (md5 de pg_get_functiondef)');
select prova.pessoa(90, 'Volta Atrás', '914000090');
select prova.pessoa(91, 'Amigo Da Volta', '914000091');
insert into public.referral_codes (user_id, code) values (prova.u(90), 'BORA-VOL-0001');
select set_config('request.jwt.claim.sub', prova.u(91)::text, false) is not null;
select (public.client_register_with_referral('BORA-VOL-0001')).status;
select set_config('request.jwt.claim.sub', '', false) is not null;
select prova.entrega('V-91', 91, 15);
select prova.ok(prova.tok(90) = 100 and prova.tok(91) = 100,
  'REVERTER (só as funções): o programa volta ao que era em produção, com o erro conhecido (100 + 100 tokens)');
SQL
  corre < "$proposta" >/dev/null
  corre <<'SQL'
\pset tuples_only on
set client_min_messages to warning;
select prova.ok((select value = 'true'::jsonb from public.platform_settings where key = 'feature_convite_link')
            and (select value::text from public.platform_settings where key = 'referral_max_pagos_mes_por_pessoa') = '20',
  'aplicar outra vez a PROPOSTA não mexe nas definições que já lá estavam (o interruptor continua como o admin o deixou)');
select prova.pessoa(92, 'Amigo Da Ida', '914000092');
select prova.ok(prova.regista(92, 'BORA-VOL-0001', 'aparelho-vol-000092') = 'true/-', 'o amigo 92 regista-se pelo caminho novo');
select prova.entrega('V-92', 92, 15);
select prova.ok(prova.tok(90) = 1100 and prova.tok(92) = 1000 and prova.conv(92) = 'first_order_done/pago/-',
  'PROPOSTA aplicada outra vez depois do REVERTER: volta a pagar 1000 + 1000, com as travas');
SQL
  ;;
tudo)
  completo="$(mktemp)"
  { sed '/^-- INICIO_OPCIONAL/,$d' "$reverter"; sed -n '/^-- INICIO_OPCIONAL/,$p' "$reverter" | sed '1d; s/^-- \{0,1\}//'; } > "$completo"
  chmod 644 "$completo"
  su postgres -c "psql -X -q -At -v ON_ERROR_STOP=1 -d prova_a2 -f $completo"
  rm -f "$completo"
  corre <<'SQL'
\pset tuples_only on
set client_min_messages to warning;
select prova.ok(to_regprocedure('public._convite_avaliar(uuid,text)') is null
            and to_regprocedure('public.convite_aplicar(text,text,text)') is null
            and to_regprocedure('public.convite_regras()') is null
            and to_regprocedure('public.admin_convite_aprovar(uuid,text)') is null
            and to_regprocedure('public.admin_convite_retirar_premio(uuid,text)') is null
            and to_regprocedure('public._convite_premio_linhas(uuid)') is null
            and to_regprocedure('public._convite_premio_contas(uuid)') is null
            and to_regprocedure('public._convite_mesmo_sitio(numeric,numeric,text,numeric,numeric,text,integer)') is null
            and to_regclass('public.referral_antifraude') is null
            and to_regclass('public.referral_aparelhos') is null
            and not exists (select 1 from information_schema.columns
                             where table_schema = 'public' and table_name = 'referral_invites' and column_name like 'premio_%')
            and not exists (select 1 from public.platform_settings
                             where key in ('feature_convite_link', 'referral_max_pagos_mes_por_pessoa',
                                           'referral_teto_global_mes_cents', 'referral_teto_tokens_por_premio',
                                           'referral_cliques_max_dia_por_codigo', 'referral_revisao_acima_de',
                                           'referral_mesma_morada_metros'))
            and (select count(*) from public.platform_settings
                  where key in ('referral_referrer_reward_cents', 'referral_invited_reward_cents',
                                'referral_min_first_order_cents', 'referral_invite_expires_days', 'token_value_cents_x100')) = 5,
  'REVERTER (com a parte opcional): saem as funções, tabelas, colunas e definições novas; as 5 definições antigas ficam');
select prova.pessoa(93, 'Amigo Do Fim', '914000093');
select set_config('request.jwt.claim.sub', prova.u(93)::text, false) is not null;
select (public.client_register_with_referral('BORA-VOL-0001')).status;
select set_config('request.jwt.claim.sub', '', false) is not null;
select prova.entrega('V-93', 93, 15);
select prova.ok(prova.tok(93) = 100 and prova.tok(90) = 1200
            and (select count(*) from public.order_lifecycle_errors where order_id = 'V-93') = 0,
  'sem nada do bloco, o programa antigo continua a registar e a pagar (100 + 100), sem erros: nenhum crédito já dado foi apagado');
SQL
  ;;
*)
  echo "uso: $0 funcoes|tudo"; exit 2 ;;
esac

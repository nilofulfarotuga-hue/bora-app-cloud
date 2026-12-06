#!/usr/bin/env bash
# Fase 3 sem DROP · prova que os remendos do B22 (cupões da loja) e do B18 (Destaque Bora) ao
# compute_partner_weekly_settlement convivem, na ordem de aplicação do PARTES.md (B22 antes do B18),
# e que cada reverter tira só o seu. Postgres LOCAL do contentor, base descartável; nunca produção.
#   service postgresql start
#   bash docs/propostas/nota-90-2026-12-05/fase3-sem-drop/correr_prova_b22_b18_juntos.sh
# Antes (versão com cópia inteira) o B18 aplicado depois do B22 apagava a linha dos cupões do acerto.
set -euo pipefail
aqui="$(cd "$(dirname "$0")" && pwd)"
raiz="$(cd "$aqui/../../../.." && pwd)"
b18="$raiz/docs/propostas/nota-90-2026-12-05/b18"
b22="$raiz/docs/propostas/nota-90-2026-12-05/b22"
mig="$raiz/supabase/migrations"
base=prova_fase3_b22_b18
pg() { su postgres -c "psql -X -q -v ON_ERROR_STOP=1 $*"; }
q() { su postgres -c "psql -X -q -t -A -v ON_ERROR_STOP=1 -d $base -c \"$1\""; }
md5f="select md5(pg_get_functiondef('public.compute_partner_weekly_settlement(text,timestamptz,boolean)'::regprocedure))"
temf="select pg_get_functiondef('public.compute_partner_weekly_settlement(text,timestamptz,boolean)'::regprocedure)"

pg "-d postgres -c 'drop database if exists $base'" >/dev/null
pg "-d postgres -c 'create database $base'" >/dev/null
pg "-d $base" < "$b18/00_base_local.sql"
pg "-d $base" < "$b18/_producao_funcoes_acerto.sql"
prod="$(q "$md5f")"
test "$prod" = "cb2ccd124d2f9c090d017e8cc5ee2d36"
echo "OK base: acerto = producao ($prod)"

# B22, só a parte do razão próprio + remendo (o resto do B22 tem a sua prova).
tmp="$(mktemp)"; chmod 644 "$tmp"
sed -n '/^create table if not exists public.cupoes_loja_razao/,/^grant all on public.cupoes_loja_razao/p' "$mig/PROPOSTA_20261206_nota90_b22_depois_da_entrega.sql" > "$tmp"
sed -n '/^-- 8. Acerto semanal da loja/,$p' "$mig/PROPOSTA_20261206_nota90_b22_depois_da_entrega.sql" >> "$tmp"
grep -q "_remendar" "$tmp"
for i in 1 2; do pg "-d $base" < "$tmp"; done
echo "OK B22 (razao + remendo) aplicado 2 vezes"
pg "-d $base" < "$mig/PROPOSTA_20261206_nota90_b18_destaque_bora.sql"
for i in 1 2; do pg "-d $base" < "$mig/PROPOSTA_20261206_nota90_b18_destaque_acerto.sql"; done
echo "OK B18 (destaque + acerto) aplicado 2 vezes depois do B22"
def="$(q "$temf")"
echo "$def" | grep -q "v_cupoes_loja" || { echo "FALHOU: o B18 apagou o remendo do B22"; exit 1; }
echo "$def" | grep -q "v_destaque" || { echo "FALHOU: falta o remendo do B18"; exit 1; }
echo "OK os dois remendos estao na funcao"

# Conta: pedido entregue com parte da loja 20,00, cupão de 2,50 e destaque de 5,00 → líquido 12,50.
pg "-d $base" <<'SQL'
begin;
insert into public.orders (id, user_id, restaurant_id, status, created_at, delivered_at, is_partner_store,
                           subtotal, payment_method, final_total, order_type)
values ('44444444-4444-4444-4444-444444444444', gen_random_uuid(), 'loja-junta', 'delivered', now() - interval '2 hours', now() - interval '1 hour',
        true, 20, 'card', 22.50, 'restaurant');
insert into public.ledger_entries (user_id, user_type, order_id, amount, type, reference)
values ('loja-junta', 'restaurant', '44444444-4444-4444-4444-444444444444', 20.00, 'earning', 'prova');
insert into public.cupoes_loja_razao (order_id, restaurant_id, cupao_cliente_id, amount)
values ('44444444-4444-4444-4444-444444444444', 'loja-junta', gen_random_uuid(), -2.50);
-- O destaque de 5,00 entra por um _destaque_total_semana fixo (a soma real tem a prova do B18).
update public.platform_settings set value = 'true' where key = 'destaque_cobrar_no_acerto';
create or replace function public._destaque_total_semana(p_partner_id text, p_week_start timestamptz, p_week_end timestamptz)
returns numeric language sql stable as $$ select case when p_partner_id = 'loja-junta' then -5.00 else 0 end $$;
do $$
declare r jsonb := public.compute_partner_weekly_settlement('loja-junta', now(), true);
begin
  if (r->>'cupoes_loja_total')::numeric <> -2.50 then raise exception 'FALHOU cupoes: %', r; end if;
  if (r->>'destaque_bora_total')::numeric <> -5.00 then raise exception 'FALHOU destaque: %', r; end if;
  if (r->>'net_balance')::numeric <> 12.50 then raise exception 'FALHOU liquido: %', r; end if;
  if (select cupoes_loja_total || '|' || destaque_bora_total || '|' || net_balance
        from public.partner_weekly_settlements where partner_id = 'loja-junta') <> '-2.50|-5.00|12.50' then
    raise exception 'FALHOU gravado';
  end if;
  raise notice 'OK conta junta: 20,00 - 2,50 (cupao) - 5,00 (destaque) = 12,50, gravado nas duas colunas';
end $$;
rollback;
SQL

# Reverter só o B18: fica o B22.
pg "-d $base" < "$b18/reverter_acerto.sql"
def="$(q "$temf")"
echo "$def" | grep -q "v_cupoes_loja" || { echo "FALHOU: reverter do B18 levou o B22"; exit 1; }
echo "$def" | grep -q "v_destaque" && { echo "FALHOU: reverter do B18 deixou o B18"; exit 1; }
echo "OK reverter do B18 tira so o B18"
# Reverter só o remendo do B22 (parte 3 do reverter_b22.sql): volta à produção.
tmp2="$(mktemp)"; chmod 644 "$tmp2"
sed -n '/^create or replace function pg_temp._desremendar/,/^]);/p' "$b22/reverter_b22.sql" > "$tmp2"
pg "-d $base" < "$tmp2"
depois="$(q "$md5f")"
test "$depois" = "$prod" || { echo "FALHOU: depois dos dois reverter md5 $depois <> $prod"; exit 1; }
echo "OK depois dos dois reverter o acerto = producao ($depois)"
rm -f "$tmp" "$tmp2"
pg "-d postgres -c 'drop database if exists $base'" >/dev/null
echo "== TUDO OK"

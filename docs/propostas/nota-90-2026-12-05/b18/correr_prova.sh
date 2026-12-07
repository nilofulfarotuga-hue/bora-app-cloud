#!/usr/bin/env bash
# B18 · Destaque Bora · corre a prova no Postgres 16 LOCAL do contentor (nunca em produção).
#   service postgresql start
#   bash docs/propostas/nota-90-2026-12-05/b18/correr_prova.sh
# 1) Confere (em Python, sem base) que _producao_funcoes_acerto.sql é cópia FIEL das duas funções
#    de acerto de produção (md5 de pg_get_functiondef lido a 06/12/2026) e que o remendo por âncoras
#    da PROPOSTA do acerto, simulado sobre essa cópia, só acrescenta linhas (mostra a diferença).
# 2) Base descartável prova_b18: base de brincar + PROPOSTA do destaque DUAS vezes (idempotente)
#    + a definição e a função nova da linha do acerto (_destaque_total_semana), e corre a prova
#    do princípio ao fim dentro de uma transação que acaba em ROLLBACK.
# A substituição das funções de acerto em si NÃO corre aqui (a trava protege-banco recusa DDL em
# compute_*_settlement, mesmo local): ver correr_prova_acerto.sh, para o Danilo correr à mão.
set -euo pipefail
aqui="$(cd "$(dirname "$0")" && pwd)"
raiz="$(cd "$aqui/../../../.." && pwd)"
p_destaque="$raiz/supabase/migrations/PROPOSTA_20261206_nota90_b18_destaque_bora.sql"
p_acerto="$raiz/supabase/migrations/PROPOSTA_20261206_nota90_b18_destaque_acerto.sql"
base=prova_b18
pg() { su postgres -c "psql -X -q -v ON_ERROR_STOP=1 $*"; }

echo "== 1. copias de producao das funcoes de acerto (md5) e diferenca da PROPOSTA"
python3 - "$aqui/_producao_funcoes_acerto.sql" "$p_acerto" <<'PY'
import hashlib, sys, difflib
prod = {'compute_partner_weekly_settlement': 'cb2ccd124d2f9c090d017e8cc5ee2d36',
        'close_partner_week_settlements':    '1f4cda7373be85dedf7761a548b9d310'}
copia = open(sys.argv[1], encoding='utf-8').read()
for bloco in copia.split('$function$;\n')[:2]:
    d = bloco.lstrip('\n') + '$function$\n'
    nome = [k for k in prod if 'public.' + k + '(' in d.split('\n')[0]][0]
    m = hashlib.md5(d.encode()).hexdigest()
    assert m == prod[nome], (nome, m)
    print(f'OK copia fiel de {nome}: md5 {m} = producao')
prop = open(sys.argv[2], encoding='utf-8').read()
# Versão sem DROP: a PROPOSTA já não traz cópia inteira; traz pares (âncora, troca) que só
# ACRESCENTAM. Simula-se aqui o remendo sobre a cópia de produção e mostra-se a diferença.
import re
bloco = prop[prop.index("_remendar_b18('public.compute_partner_weekly_settlement"):]
bloco = bloco[bloco.index('array[') + 6:bloco.index(']);')]
itens, atual = [], []
for tok in re.finditer(r"E'((?:[^']|'')*)'|(\|\|)|(,)", bloco):
    if tok.group(1) is not None:
        atual.append(tok.group(1).replace("''", "'").replace('\\n', '\n'))
    elif tok.group(3):
        itens.append(''.join(atual)); atual = []
itens.append(''.join(atual))
assert len(itens) % 2 == 0, len(itens)
compute = copia.split('$function$;\n')[0]
novo = compute
for i in range(0, len(itens), 2):
    assert novo.count(itens[i]) == 1, ('ancora', i // 2 + 1, novo.count(itens[i]))
    novo = novo.replace(itens[i], itens[i + 1])
dif = [l for l in difflib.unified_diff(compute.splitlines(), novo.splitlines(), lineterm='', n=0)
       if l[:1] in '+-' and not l.startswith(('+++', '---'))]
tiradas = [l for l in dif if l.startswith('-')]
postas = [a[1:] for a in dif if a.startswith('+')]
# Linhas "tiradas" só as que ganham um prefixo novo (mesma linha com acrescento à frente).
for l in tiradas:
    assert any(a.endswith(l[1:].lstrip()) for a in postas), l
assert len(tiradas) == 2, tiradas
print(f'OK remendo do B18: {len(itens) // 2} ancoras, cada uma 1 vez, so acrescenta')
print('Diferenca PROPOSTA - producao (so acrescenta):')
print('\n'.join('   ' + l for l in dif))
PY

echo "== 2. base local descartavel"
pg "-d postgres -c 'drop database if exists $base'" >/dev/null
pg "-d postgres -c 'create database $base'" >/dev/null
pg "-d $base" < "$aqui/00_base_local.sql"
echo "== PROPOSTA do destaque, 1.a vez"
pg "-d $base" < "$p_destaque"
echo "== PROPOSTA do destaque, 2.a vez (idempotente)"
pg "-d $base" < "$p_destaque"
echo "== linha do acerto: definicao destaque_cobrar_no_acerto + funcoes _destaque_total_semana e _destaque_ligar_acerto (da PROPOSTA do acerto)"
linha="$(mktemp)"; chmod 644 "$linha"
sed -n '/^insert into public.platform_settings/,/^on conflict (key) do nothing;/p' "$p_acerto" > "$linha"
sed -n '/^create or replace function public._destaque_total_semana/,/^revoke all on function public._destaque_total_semana/p' "$p_acerto" >> "$linha"
sed -n '/^create or replace function public._destaque_ligar_acerto/,/^revoke all on function public._destaque_ligar_acerto/p' "$p_acerto" >> "$linha"
grep -q "_destaque_ligar_acerto" "$linha"
grep -q "_destaque_total_semana" "$linha"
pg "-d $base" < "$linha"
rm -f "$linha"
echo "== prova ponta a ponta (dentro de BEGIN ... ROLLBACK)"
saida="$(pg "-d $base" < "$aqui/prova_b18.sql" 2>&1)" || { echo "$saida"; exit 1; }
echo "$saida" | sed 's/^psql:[^ ]* NOTICE:  /  /'
echo "$saida" | grep -q "RESULT destaque_teste=ponta_a_ponta linha_acerto_semana=-12.00 metricas=2/1/1 maximo_3=ok"
echo "$saida" | grep -q "ROLLBACK limpo"
test "$(echo "$saida" | grep -c 'FALHOU' || true)" = "0"
pg "-d postgres -c 'drop database if exists $base'" >/dev/null
echo "FIM: prova completa ($(echo "$saida" | grep -c ' OK ') verificacoes OK, rollback limpo)"

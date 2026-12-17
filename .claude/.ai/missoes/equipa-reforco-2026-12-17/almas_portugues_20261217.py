#!/usr/bin/env python3
# 17/12/2026 (equipa-reforco, bloco 1c): o engenheiro respondeu em INGLÊS (despachos 2766 e 2767). Acrescenta a
# cada alma de agente do Hermes (/opt/data/profiles/<agente>/SOUL.md) a regra de responder sempre em português
# de Portugal. Idempotente (marca), com cópia .bak antes de mexer. Corre na VPS, no anfitrião:
#   python3 almas_portugues_20261217.py            -> aplica
#   python3 almas_portugues_20261217.py --ver      -> só diz o que faria
import io, os, sys, shutil, datetime

PERFIS = "/opt/data/profiles"
MARCA = "<!-- regra-portugues-2026-12-17 -->"
SECCAO = """

## Língua (regra fixa, 17/12/2026) %s
Respondo SEMPRE em português de Portugal — no resultado de cada tarefa do despacho, nas respostas ao Emerson,
à Claude.ai e ao fiscal, nos ficheiros que escrevo e nos resumos. Nunca em inglês, mesmo quando a tarefa, o
erro ou a ferramenta vêm em inglês: traduzo. Com o Danilo o Emerson fala em português do Brasil simples; com
clientes, parceiros e estafetas, português de Portugal. Resposta noutra língua conta como tarefa FALHADA.
""" % MARCA


def main():
    so_ver = "--ver" in sys.argv
    hoje = datetime.date.today().strftime("%Y%m%d")
    feitos, ja, sem = [], [], []
    alvos = [(ag, os.path.join(PERFIS, ag, "SOUL.md")) for ag in sorted(os.listdir(PERFIS))]
    alvos.append(("emerson(/opt/data/SOUL.md)", "/opt/data/SOUL.md"))   # a alma principal do Hermes/Emerson
    for ag, p in alvos:
        if not os.path.isfile(p):
            sem.append(ag)
            continue
        t = io.open(p, encoding="utf-8").read()
        if MARCA in t:
            ja.append(ag)
            continue
        if so_ver:
            feitos.append(ag)
            continue
        bak = p + ".bak-portugues-" + hoje
        if not os.path.exists(bak):
            shutil.copy2(p, bak)
        io.open(p, "w", encoding="utf-8", newline="\n").write(t.rstrip() + SECCAO)
        feitos.append(ag)
    print("aplicado" if not so_ver else "faria", len(feitos), ",".join(feitos))
    print("ja tinham", len(ja), ",".join(ja))
    print("sem SOUL.md", len(sem), ",".join(sem))


if __name__ == "__main__":
    main()

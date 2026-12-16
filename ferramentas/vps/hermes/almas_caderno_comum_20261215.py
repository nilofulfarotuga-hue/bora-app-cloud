#!/usr/bin/env python3
# 15/12/2026 (organograma-agentes, bloco 1.2 e 2): acrescenta a cada alma de agente a secao do caderno comum e
# das skills de cargo. Idempotente (marca CADERNO-COMUM-15-12). Copia de seguranca .bak-organograma-20261215.
import io, os, shutil, sys

PERFIS = "/opt/data/profiles"
MARCA = "<!-- CADERNO-COMUM-15-12 -->"
SECCAO = """
%s
## AO ACORDAR — CADERNO COMUM E SKILLS (15/12/2026)

- Antes de qualquer tarefa les /opt/data/CADERNO-COMUM.md: regras-do-danilo, quem-decide-o-que,
  bora-numa-pagina e portaria-danilo. O caderno manda mais do que esta alma.
- As tuas skills de cargo estao em /opt/data/skills-agentes/%s/ (le o SKILL.md primeiro; ali estao o cargo, o
  chefe, o motor, o teto, o substituto e o que nunca fazes). Se fores substituto de alguem, les tambem as dele.
- O Danilo so fala com a Claude.ai: tu nunca lhe escreves. O resultado volta pelo despacho.
"""


def main():
    feitos, saltados = [], []
    for ag in sorted(os.listdir(PERFIS)):
        p = os.path.join(PERFIS, ag, "SOUL.md")
        if not os.path.isfile(p):
            continue
        t = io.open(p, encoding="utf-8").read()
        if MARCA in t:
            saltados.append(ag)
            continue
        bak = p + ".bak-organograma-20261215"
        if not os.path.exists(bak):
            shutil.copy2(p, bak)
        io.open(p, "w", encoding="utf-8", newline="\n").write(t.rstrip() + "\n" + SECCAO % (MARCA, ag))
        feitos.append(ag)
    print("acrescentado:", len(feitos), ",".join(feitos))
    print("ja tinham:", len(saltados), ",".join(saltados))


if __name__ == "__main__":
    sys.exit(main())

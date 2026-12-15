#!/usr/bin/env python3
# Espelho das skills de cargo no livro (missão organograma-agentes-2026-12-15, bloco 8): cada
# /opt/data/skills-agentes/<agente>/ vira a página skill-<agente> em claude_ai_memoria (SKILL.md + referências),
# para quem não lê o repo (Muse, ChatGPT, Claude.ai). Idempotente (upsert por página). Corre no fim de cada missão
# que mude skills, ou à mão: python3 espelho_skills_livro.py
import json, os, sys, urllib.request
sys.path.insert(0, "/opt/data/rotinas")
import despachante as D  # noqa: E402

RAIZ = "/opt/data/skills-agentes"


def main():
    url, chave = D._supa()
    linhas = []
    for ag in sorted(os.listdir(RAIZ)):
        pasta = os.path.join(RAIZ, ag)
        sk = os.path.join(pasta, "SKILL.md")
        if not os.path.isfile(sk):
            continue
        partes = ["# Skill de cargo: %s (espelho de .claude/skills/agentes/%s/, missão organograma-agentes-2026-12-15)\n" % (ag, ag),
                  open(sk, encoding="utf-8").read().strip()]
        for f in sorted(x for x in os.listdir(pasta) if x.endswith(".md") and x != "SKILL.md"):
            partes.append("\n\n---\n## Referência: %s\n\n%s" % (f, open(os.path.join(pasta, f), encoding="utf-8").read().strip()))
        linhas.append({"pagina": "skill-" + ag, "titulo": "Skill de cargo do agente %s" % ag,
                       "conteudo": "\n".join(partes)[:60000], "origem": "claude-code"})
    req = urllib.request.Request(url + "/rest/v1/claude_ai_memoria?on_conflict=pagina", method="POST",
                                 data=json.dumps(linhas).encode(),
                                 headers={"apikey": chave, "Authorization": "Bearer " + chave, "Content-Type": "application/json",
                                          "Prefer": "resolution=merge-duplicates,return=minimal"})
    with urllib.request.urlopen(req, timeout=60) as r:
        print("upsert", r.status, len(linhas), "paginas:", ",".join(l["pagina"] for l in linhas))


if __name__ == "__main__":
    main()

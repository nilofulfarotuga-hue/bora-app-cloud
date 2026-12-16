#!/usr/bin/env python3
# Prova simulada dos 4 casos de substituto (organograma-agentes-2026-12-15, bloco 5). Sem modelo, sem Telegram real.
import os, subprocess, sys
sys.path.insert(0, "/opt/data/rotinas")
import emerson as E  # noqa: E402

FLUXO = "organograma-agentes-2026-12-15"


def log(passo, ok, detalhe):
    E.rest("e2e_log", "POST", {"fluxo": FLUXO, "passo": passo, "estado": "ok" if ok else "falhou",
                               "detalhe": detalhe[:3000], "device": "vps-prova"})
    print(passo, "OK" if ok else "FALHOU", "-", detalhe[:200])


# CASO 1: agente com 3 falhas seguidas -> substituto da tabela, com a pasta de substituto
real_rest = E.rest
def rest_falso(caminho, *a, **k):
    if caminho.startswith("agentes_corridas"):
        return [{"ok": False}, {"ok": False}, {"ok": False}]
    return real_rest(caminho, *a, **k)
E.rest = rest_falso
quem, nota = E.substituto_se_preciso("torre", E.agentes_vivos())
E.rest = real_rest
log("b5-caso1-falha-3x", quem == "atendimento" and "skills-agentes/torre" in nota,
    "torre com 3 corridas falhadas (simulado) -> faz %s; nota: %s" % (quem, nota[:160].replace("\n", " ")))

# CASO 2: Claude.ai sem limite -> relogio liga o modo substituto (Telegram em ensaio), Emerson so responde pelo livro
for f in (E.MODO_SUBSTITUTO, E.MUSE_SEM_LIMITE):
    if os.path.exists(f):
        os.remove(f)
p = subprocess.run(["python3", "/opt/data/rotinas/modo_substituto.py", "--simular", "sem-ronda", "--seco"],
                   capture_output=True, text=True, timeout=120)
nota_em = E.nota_de_modo("emerson")
log("b5-caso2-claude-ai-sem-limite", os.path.exists(E.MODO_SUBSTITUTO) and "quem-decide-o-que" in nota_em,
    "modo_substituto.py --simular sem-ronda --seco: %s | marca=%s | nota do emerson: %s"
    % (p.stdout.strip(), os.path.exists(E.MODO_SUBSTITUTO), nota_em[:150].replace("\n", " ")))

# CASO 3: Claude Code sem limite (mesmo limite) -> engenheiro so consertos pequenos, publicar espera
nota_eng = E.nota_de_modo("engenheiro")
log("b5-caso3-claude-code-sem-limite", "publicar ESPERA" in nota_eng and E.nota_de_modo("torre") == "",
    "com a marca ligada, nota do engenheiro: %s | torre sem nota (operacao segue igual)" % nota_eng[:160].replace("\n", " "))

p2 = subprocess.run(["python3", "/opt/data/rotinas/modo_substituto.py", "--simular", "com-ronda", "--seco"],
                    capture_output=True, text=True, timeout=120)
log("b5-caso2b-claude-ai-voltou", not os.path.exists(E.MODO_SUBSTITUTO),
    "modo_substituto.py --simular com-ronda: %s | marca apagada=%s" % (p2.stdout.strip(), not os.path.exists(E.MODO_SUBSTITUTO)))

# CASO 4: Muse sem limite -> redes e designer so o calendario aprovado
open(E.MUSE_SEM_LIMITE, "w").write("prova")
nr, nd, nt = E.nota_de_modo("redes"), E.nota_de_modo("designer"), E.nota_de_modo("torre")
os.remove(E.MUSE_SEM_LIMITE)
log("b5-caso4-muse-sem-limite", "calendario ja aprovado" in nr and "calendario ja aprovado" in nd and nt == "",
    "com .muse-sem-limite: redes e designer recebem '%s'; torre sem nota; marca apagada no fim" % nr.strip()[:120])

# -*- coding: utf-8 -*-
"""Hermes: auxiliares do config.yaml saem do Gemini gratis e passam para o Haiku pelo porteiro (pedido do Danilo, 04/12/2026 tarde).

Corre DENTRO do contentor do Hermes (hermes-agent-fvnc-hermes-agent-1), como o resumo_perfis.py:
    docker cp patch_auxiliares_haiku_20261204.py hermes-agent-fvnc-hermes-agent-1:/tmp/
    docker exec hermes-agent-fvnc-hermes-agent-1 python3 /tmp/patch_auxiliares_haiku_20261204.py            # so mostra
    docker exec hermes-agent-fvnc-hermes-agent-1 python3 /tmp/patch_auxiliares_haiku_20261204.py --aplicar  # grava
    bash b2_reiniciar.sh                                                                                      # o Hermes le o config ao arrancar
    docker exec hermes-agent-fvnc-hermes-agent-1 python3 /tmp/resumo_perfis.py                              # prova: aux=custom:perfil:claude-so-ronda
Repor: ... patch_auxiliares_haiku_20261204.py --repor (copia .bak-aux-04-12 ao lado).

O que muda, so no bloco `auxiliary:` de /opt/data/config.yaml (compressao, visao, titulos, curator e qualquer outro
auxiliar que la esteja no Gemini): provider custom, base_url do porteiro (Motor Bora) e modelo perfil:claude-so-ronda
(porteiro.py: claude-so-ronda -> claude-haiku-5-5, P3). A linha api_key do Gemini dentro desse auxiliar sai (o porteiro
nao precisa). Tudo o resto do ficheiro fica igual: o script confirma com yaml que so estes campos mudaram; se nao,
nao grava nada. Nao toca nos perfis, no model: principal, no cron nem no OmniRoute.
Nunca imprime chaves.
"""
import os
import re
import shutil
import sys

import yaml

CFG = sys.argv[sys.argv.index("--cfg") + 1] if "--cfg" in sys.argv else "/opt/data/config.yaml"
SUF = ".bak-aux-04-12"
PORTEIRO = "http://172.16.1.1:8792/v1"
MODELO = "perfil:claude-so-ronda"
PEDIDOS = {"compression", "vision", "title_generation", "titles", "title", "curator"}
ALVO = {"provider": "custom", "base_url": PORTEIRO, "model": MODELO}


def e_gemini(v):
    if not isinstance(v, dict):
        return False
    txt = " ".join(str(v.get(k) or "") for k in ("provider", "model", "base_url")).lower()
    return "gemini" in txt or "generativelanguage" in txt or "google" in txt


def trocar(texto):
    """Reescreve so as linhas provider/model/base_url/api_key dos auxiliares no Gemini. Devolve (texto, nomes)."""
    linhas = texto.split("\n")
    d = yaml.safe_load(texto) or {}
    aux = d.get("auxiliary") or {}
    # no Gemini, ou um dos quatro pedidos (compressao, visao, titulos, curator) em "auto" (o auto do Hermes cai no Gemini)
    alvos = {k for k, v in aux.items()
             if e_gemini(v) or (isinstance(v, dict) and k in PEDIDOS
                                and str(v.get("provider") or "auto").lower() == "auto"
                                and not v.get("base_url"))} if isinstance(aux, dict) else set()
    if not alvos:
        return texto, []
    try:
        i0 = next(i for i, l in enumerate(linhas) if re.match(r"^auxiliary:\s*$", l))
    except StopIteration:
        raise SystemExit("bloco auxiliary: nao encontrado no formato esperado - nada gravado")
    fim = next((i for i in range(i0 + 1, len(linhas)) if linhas[i] and not linhas[i].startswith((" ", "#"))), len(linhas))
    out = linhas[:i0 + 1]
    i = i0 + 1
    while i < fim:
        l = linhas[i]
        m = re.match(r"^(\s+)([A-Za-z0-9_\-]+):\s*$", l)
        if m and m.group(2) in alvos:
            ind_pai = len(m.group(1))
            out.append(l)
            j = i + 1
            sub = []
            while j < fim and (not linhas[j].strip() or linhas[j].startswith("#")
                               or (len(linhas[j]) - len(linhas[j].lstrip(" ")) > ind_pai)):
                sub.append(linhas[j])
                j += 1
            ind = next((len(s) - len(s.lstrip(" ")) for s in sub if s.strip() and not s.lstrip().startswith("#")), ind_pai + 2)
            vistos = set()
            novo = []
            for s in sub:
                mm = re.match(r"^(\s+)(provider|model|base_url|api_key):", s)
                if mm and len(mm.group(1)) == ind:
                    chave = mm.group(2)
                    if chave == "api_key":
                        continue
                    novo.append("%s%s: %s" % (" " * ind, chave, ALVO[chave]))
                    vistos.add(chave)
                else:
                    novo.append(s)
            # acrescenta o que faltar logo a seguir ao nome do auxiliar
            falta = ["%s%s: %s" % (" " * ind, k, ALVO[k]) for k in ("provider", "model", "base_url") if k not in vistos]
            out.extend(falta + novo)
            i = j
            continue
        out.append(l)
        i += 1
    out.extend(linhas[fim:])
    return "\n".join(out), sorted(alvos)


def verificar(antes, depois, nomes):
    a = yaml.safe_load(antes) or {}
    b = yaml.safe_load(depois) or {}
    for k in set(a) | set(b):
        if k != "auxiliary" and a.get(k) != b.get(k):
            raise SystemExit("mudou fora do auxiliary (%s) - nada gravado" % k)
    for nome, v in (a.get("auxiliary") or {}).items():
        nv = (b.get("auxiliary") or {}).get(nome)
        if nome not in nomes:
            if nv != v:
                raise SystemExit("mudou o auxiliar %s, que nao era alvo - nada gravado" % nome)
            continue
        esperado = {kk: vv for kk, vv in v.items() if kk not in ("provider", "model", "base_url", "api_key")}
        esperado.update(ALVO)
        if nv != esperado:
            raise SystemExit("auxiliar %s nao ficou como esperado - nada gravado" % nome)


def resumo(texto):
    aux = (yaml.safe_load(texto) or {}).get("auxiliary") or {}
    return {k: "%s:%s" % ((v or {}).get("provider"), (v or {}).get("model")) for k, v in aux.items() if isinstance(v, dict)}


if "--repor" in sys.argv:
    if not os.path.exists(CFG + SUF):
        raise SystemExit("sem copia %s" % (CFG + SUF))
    shutil.copy2(CFG + SUF, CFG)
    print("reposto", CFG)
    sys.exit(0)

antes = open(CFG, encoding="utf-8").read()
depois, nomes = trocar(antes)
print("antes :", resumo(antes))
if not nomes:
    print("nenhum auxiliar no Gemini - nada a fazer")
    sys.exit(0)
verificar(antes, depois, nomes)
print("depois:", resumo(depois))
print("auxiliares trocados:", ", ".join(nomes))
if "--aplicar" not in sys.argv:
    print("(so mostrei; para gravar: --aplicar)")
    sys.exit(0)
if not os.path.exists(CFG + SUF):
    shutil.copy2(CFG, CFG + SUF)
st = os.stat(CFG)
with open(CFG + ".tmp", "w", encoding="utf-8") as fh:
    fh.write(depois)
os.chown(CFG + ".tmp", st.st_uid, st.st_gid)
os.chmod(CFG + ".tmp", st.st_mode & 0o777)
os.replace(CFG + ".tmp", CFG)
print("gravado", CFG, "(copia em", CFG + SUF + "). Falta reiniciar o Hermes: b2_reiniciar.sh")

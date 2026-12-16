#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
batimento_pc.py — a VPS dá o sinal de vida do PC (missão organograma-agentes-2026-12-15, achado no bloco 8).

Porquê: maquinas.pc parou a 13/09/2026 (era o PC antigo, que mandava o sinal). Desde aí o emerson.py via sempre o PC
"desligado" e toda a tarefa dos agentes do PC (designer, estudio, lancamentos) ficava em a-espera-do-pc para sempre.

Como: corre `pc "echo vivo"` (ssh da conta hermes do contentor para a conta hermes do PC, só eco, sem efeito) e, se
responder, grava maquinas.pc.ultima_vez = agora. Com o PC vivo, devolve à fila (estado aberta) as tarefas das
últimas 48 h que estavam em a-espera-do-pc. Cron do host de 5 em 5 minutos.
"""
import datetime, json, subprocess, sys, urllib.request
sys.path.insert(0, "/opt/data/rotinas")
import despachante as D  # noqa: E402

CONTENTOR = "hermes-agent-fvnc-hermes-agent-1"


def rest(caminho, metodo="GET", corpo=None):
    url, chave = D._supa()
    req = urllib.request.Request(url + "/rest/v1/" + caminho, method=metodo,
                                 data=json.dumps(corpo).encode() if corpo is not None else None,
                                 headers={"apikey": chave, "Authorization": "Bearer " + chave,
                                          "Content-Type": "application/json", "Prefer": "return=representation"})
    with urllib.request.urlopen(req, timeout=30) as r:
        t = r.read().decode().strip()
        return json.loads(t) if t else []


def pc_vivo():
    try:
        p = subprocess.run(["docker", "exec", "-u", "hermes", CONTENTOR, "/opt/data/pc", "echo vivo"],
                           capture_output=True, text=True, timeout=40)
        return "vivo" in (p.stdout or "")
    except Exception:  # noqa: BLE001
        return False


def main():
    agora = datetime.datetime.now(datetime.timezone.utc)
    if not pc_vivo():
        print(agora.isoformat(timespec="seconds"), "PC sem resposta; nada mudado")
        return 0
    rest("maquinas?nome=eq.pc", "PATCH", {"ultima_vez": agora.isoformat(),
                                          "nota": "Lenovo 'Danilo' - sinal dado pela VPS (pc echo vivo, batimento_pc.py)"})
    desde = (agora - datetime.timedelta(hours=48)).strftime("%Y-%m-%dT%H:%M:%S")
    voltaram = rest("despacho?estado=eq.a-espera-do-pc&created_at=gte.%s" % desde, "PATCH",
                    {"estado": "aberta", "iniciada_em": None})
    print(agora.isoformat(timespec="seconds"), "PC vivo; maquinas.pc atualizado; voltaram a fila:",
          [x.get("id") for x in voltaram])
    return 0


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
modo_substituto.py — o relogio que ve se a Claude.ai esta sem limite (missao organograma-agentes-2026-12-15, bloco 5).

A Claude.ai e o Claude Code usam o MESMO limite: quando um acaba, o outro tambem. Quem decide que acabou e este
relogio, nunca a propria Claude.ai. Entre as 08h e as 21h de Lisboa, se nao houver ronda da Claude.ai no e2e_log
(fluxo assistente-danilo) nas ultimas 3 horas, liga o modo substituto:
  - cria /opt/data/rotinas/.modo-substituto (o emerson.py passa a falar ao Danilo e as tarefas levam a nota);
  - manda UMA vez ao Danilo pelo Telegram: "A Claude esta sem limite ate <data>. Fala com o Muse ou comigo (Hermes)."
Quando a ronda volta, desliga sozinho (apaga a marca) e regista. Tudo fica no e2e_log, fluxo modo-substituto.

  python3 modo_substituto.py                 uma volta (o cron chama de 15 em 15 min)
  python3 modo_substituto.py --simular sem-ronda|com-ronda [--seco]
        finge a leitura do e2e_log (prova sem esperar 3 h); --seco nao manda Telegram (GRITAR_SECO=1)
"""
import datetime
import json
import os
import subprocess
import sys
import urllib.request

sys.path.insert(0, "/opt/data/rotinas")
import despachante as D  # noqa: E402

MARCA = "/opt/data/rotinas/.modo-substituto"
GRITAR = "/opt/data/scripts/gritar.sh"
HORAS_SEM_RONDA = 3
FLUXO_RONDA = "assistente-danilo"


def rest(caminho, metodo="GET", corpo=None):
    url, chave = D._supa()
    h = {"apikey": chave, "Authorization": "Bearer " + chave, "Content-Type": "application/json",
         "Prefer": "return=representation"}
    req = urllib.request.Request(url + "/rest/v1/" + caminho, method=metodo,
                                 data=json.dumps(corpo).encode() if corpo is not None else None, headers=h)
    with urllib.request.urlopen(req, timeout=30) as r:
        t = r.read().decode().strip()
        return json.loads(t) if t else []


def log(passo, estado, detalhe):
    try:
        rest("e2e_log", "POST", {"fluxo": "modo-substituto", "passo": passo, "estado": estado,
                                 "detalhe": detalhe[:3000], "device": "vps-relogio"})
    except Exception as e:  # noqa: BLE001
        print("e2e_log falhou:", e)


def hora_lisboa():
    try:
        from zoneinfo import ZoneInfo
        return datetime.datetime.now(ZoneInfo("Europe/Lisbon"))
    except Exception:  # noqa: BLE001 - dezembro: Lisboa = UTC
        return datetime.datetime.utcnow()


def ultima_ronda():
    desde = (datetime.datetime.utcnow() - datetime.timedelta(hours=HORAS_SEM_RONDA)).strftime("%Y-%m-%dT%H:%M:%S")
    r = rest("e2e_log?select=id,created_at&fluxo=eq.%s&created_at=gte.%s&order=created_at.desc&limit=1"
             % (FLUXO_RONDA, desde))
    return r[0] if r else None


def avisar(texto, seco):
    env = dict(os.environ)
    if seco:
        env["GRITAR_SECO"] = "1"
    p = subprocess.run([GRITAR, texto], env=env, capture_output=True, text=True, timeout=60)
    return p.returncode, (p.stdout or p.stderr or "").strip()[:300]


def main():
    simular = None
    if "--simular" in sys.argv:
        simular = sys.argv[sys.argv.index("--simular") + 1]
    seco = "--seco" in sys.argv
    agora = hora_lisboa()
    if not simular and not (8 <= agora.hour < 21):
        print("fora do horario 08-21; nada a fazer")
        return 0
    ronda = (None if simular == "sem-ronda" else {"id": "simulada"}) if simular else ultima_ronda()
    ligado = os.path.exists(MARCA)
    sufixo = " [SIMULACAO %s]" % simular if simular else ""
    if ronda is None and not ligado:
        # a hora certa da volta nao se sabe daqui: diz-se a ultima ronda vista, sem inventar a data
        texto = ("A Claude está sem limite até voltar (sem ronda desde há mais de %d h). Fala com o Muse ou comigo "
                 "(Hermes)." % HORAS_SEM_RONDA)
        open(MARCA, "w").write(agora.isoformat())
        rc, saida = avisar(texto, seco)
        log("ligou", "ok" if rc == 0 else "falhou",
            "Sem ronda da Claude.ai (fluxo %s) nas ultimas %d h. Marca %s criada. Telegram rc=%s%s: %s | %s"
            % (FLUXO_RONDA, HORAS_SEM_RONDA, MARCA, rc, " (seco)" if seco else "", texto, saida) + sufixo)
        print("modo substituto LIGADO")
    elif ronda is not None and ligado:
        os.remove(MARCA)
        log("desligou", "ok", "Ronda da Claude.ai encontrada (%s). Marca apagada; o Emerson volta a mandar tudo a "
                              "Claude.ai." % ronda.get("id") + sufixo)
        print("modo substituto DESLIGADO")
    else:
        print("sem mudanca (ligado=%s, ronda=%s)" % (ligado, bool(ronda)))
    return 0


if __name__ == "__main__":
    sys.exit(main())

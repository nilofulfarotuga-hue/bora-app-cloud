#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Fila de notas de voz para a Baileys em modo SO_VOZ (17/12/2026, equipa-reforco 4b).
O servidor do PC chama, por ssh:   python3 /root/whatsapp-bora/voz_fila.py enviar <numero> <id> [espera_s] < nota.ogg
Escreve voz_fila/<id>.ogg + <id>.json, espera pelo <id>.resultado.json que o ligar.js deixa, e imprime-o (uma linha
JSON). Se a porta nao estiver LIGADA, responde logo {"ok": false, "erro": "baileys nao ligada"} sem por nada na fila.
Tambem:  voz_fila.py estado   -> {"ligada": bool, "estado": "...", "so_voz": bool}"""
import json, os, re, sys, time

DIR = "/root/whatsapp-bora"
FILA = os.path.join(DIR, "voz_fila")


def estado():
    try:
        e = open(os.path.join(DIR, "estado.txt"), encoding="utf-8").read().strip()
    except OSError:
        e = ""
    # o estado.txt so se escreve ao ligar; o que manda e o ultimo LIGADO/FECHADO do ligar.log
    ultimo = ""
    try:
        with open(os.path.join(DIR, "ligar.log"), "rb") as f:
            f.seek(0, 2); f.seek(max(0, f.tell() - 200000))
            for linha in f.read().decode("utf-8", "replace").splitlines():
                if linha.endswith(" LIGADO") or " FECHADO " in linha:
                    ultimo = linha
    except OSError:
        pass
    ligada = e.startswith("LIGADO") and (ultimo == "" or ultimo.endswith(" LIGADO"))
    return {"ligada": ligada, "estado": e[:80], "ultimo": ultimo[:80], "so_voz": os.path.exists(os.path.join(DIR, "SO_VOZ"))}


def main():
    if len(sys.argv) < 2 or sys.argv[1] not in ("enviar", "estado"):
        print(json.dumps({"ok": False, "erro": "uso: enviar <numero> <id> [espera_s] < ogg | estado"})); return 2
    if sys.argv[1] == "estado":
        print(json.dumps(estado())); return 0
    numero = re.sub(r"\D", "", sys.argv[2] if len(sys.argv) > 2 else "")
    id_ = re.sub(r"[^\w-]", "", sys.argv[3] if len(sys.argv) > 3 else "")[:64]
    espera = min(float(sys.argv[4]) if len(sys.argv) > 4 else 25, 60)
    dados = sys.stdin.buffer.read()
    if not numero or not id_ or len(dados) < 500:
        print(json.dumps({"ok": False, "erro": "numero, id ou audio em falta"})); return 2
    st = estado()
    if not st["ligada"] or not st["so_voz"]:
        print(json.dumps({"ok": False, "erro": "baileys nao ligada em SO_VOZ", **st})); return 1
    os.makedirs(FILA, exist_ok=True)
    with open(os.path.join(FILA, id_ + ".ogg"), "wb") as f:
        f.write(dados)
    tmp = os.path.join(FILA, id_ + ".json.tmp")
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump({"numero": numero, "id": id_, "criado": time.time()}, f)
    os.replace(tmp, os.path.join(FILA, id_ + ".json"))
    res = os.path.join(FILA, id_ + ".resultado.json")
    fim = time.time() + espera
    while time.time() < fim:
        if os.path.exists(res):
            print(open(res, encoding="utf-8").read().strip()); return 0
        time.sleep(0.5)
    # nao saiu a tempo: tira-se da fila para nao sair depois do texto de reserva
    for ext in (".json", ".ogg"):
        try:
            os.unlink(os.path.join(FILA, id_ + ext))
        except OSError:
            pass
    print(json.dumps({"ok": False, "erro": "sem resultado em %d s (tirado da fila)" % espera})); return 1


if __name__ == "__main__":
    sys.exit(main())

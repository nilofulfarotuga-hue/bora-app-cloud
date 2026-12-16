#!/usr/bin/env python3
# /motor no Telegram do Emerson (missão organograma-agentes-2026-12-15, bloco 9 C).
# Comandos rápidos do Hermes (config.yaml quick_commands, sem passar pelo modelo):
#   /motor          mostra o motor de cada alvo
#   /motor_auto  /motor_haiku  /motor_sonnet  /motor_opus  /motor_fable   mudam o motor do Hermes
# Também pode ser corrido pelo Emerson quando o Danilo diz "muda para Opus":
#   python3 /opt/data/rotinas/motor_cmd.py opus [hermes|dipsy|muse|robos]
# Grava pelo Motor Bora (POST /motor, rede interna), que tem a credencial da base.
import json, sys, urllib.request

BASES = ("http://172.16.1.1:8792", "http://127.0.0.1:8792")
NOMES = {"auto": "automático", "haiku": "Haiku", "sonnet": "Sonnet", "opus": "Opus", "fable": "Fable (nos robôs fica Opus)"}


def ir(metodo, caminho, corpo=None):
    erro = None
    for b in BASES:
        try:
            req = urllib.request.Request(b + caminho, method=metodo, data=json.dumps(corpo).encode() if corpo else None,
                                         headers={"Content-Type": "application/json"})
            return json.load(urllib.request.urlopen(req, timeout=15))
        except Exception as e:  # noqa: BLE001
            erro = e
    raise erro


def main():
    pedido = (sys.argv[1] if len(sys.argv) > 1 else "ver").lower()
    alvo = (sys.argv[2] if len(sys.argv) > 2 else "hermes").lower()
    try:
        if pedido == "ver":
            m = ir("GET", "/motor")
            print("Motores agora: " + ", ".join("%s %s" % (a, NOMES.get(v, v)) for a, v in m.items()) + ".")
            return 0
        r = ir("POST", "/motor", {"alvo": alvo, "motor": pedido, "quem": "danilo-telegram"})
        if r.get("ok"):
            print("Feito: o motor do %s passou a %s." % (alvo, NOMES.get(pedido, pedido)))
            return 0
        print("Não mudei: %s" % r.get("erro"))
        return 1
    except Exception as e:  # noqa: BLE001
        print("Não consegui falar com o Motor Bora: %s" % str(e)[:120])
        return 1


if __name__ == "__main__":
    sys.exit(main())

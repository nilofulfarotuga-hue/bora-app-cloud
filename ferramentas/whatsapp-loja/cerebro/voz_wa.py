# -*- coding: utf-8 -*-
"""voz_wa.py — nota de voz de resposta do WhatsApp da Bora (17/12/2026, missão equipa-reforco, bloco 4b).

Quando a pessoa manda uma nota de voz, a resposta sai em voz. A voz é feita na VPS (/opt/data/voz/falar_wa.py:
Gemini Kore pt-PT, a do atendente de telefone -> edge-tts Raquel -> Piper tugão), pedida por ssh com a chave do PC.
Devolve (bytes_ogg, info) ou (None, erro). Nunca rebenta: se a voz falhar, quem chama manda o texto.
"""
import base64
import json
import os
import subprocess
import time

VPS = "root@srv1786862.hstgr.cloud"
CHAVE = os.path.join(os.path.expanduser("~"), ".ssh", "id_ed25519_vps")
SSH = [p for p in (r"C:\Windows\System32\OpenSSH\ssh.exe", "ssh") if p == "ssh" or os.path.isfile(p)][0]
LIMITE_CHARS = 900          # uma nota de voz curta; o cérebro já escreve curto no modo NOTA_DE_VOZ
_SEM_JANELA = getattr(subprocess, "CREATE_NO_WINDOW", 0)


def sintetizar(texto, timeout=75):
    texto = " ".join((texto or "").split())[:LIMITE_CHARS]
    if not texto:
        return None, "texto vazio"
    if not os.path.isfile(CHAVE):
        return None, "sem chave ssh da VPS neste PC"
    t0 = time.time()
    try:
        r = subprocess.run([SSH, "-i", CHAVE, "-o", "BatchMode=yes", "-o", "ConnectTimeout=15",
                            "-o", "StrictHostKeyChecking=accept-new", VPS, "python3 /opt/data/voz/falar_wa.py"],
                           input=texto.encode("utf-8"), capture_output=True, timeout=timeout, creationflags=_SEM_JANELA)
    except Exception as e:  # noqa: BLE001
        return None, "ssh: %s" % str(e)[:160]
    err = (r.stderr or b"").decode("utf-8", "replace").strip().splitlines()
    info = {}
    for linha in reversed(err):
        if linha.startswith("{"):
            try:
                info = json.loads(linha)
                break
            except ValueError:
                pass
    if r.returncode != 0 or not r.stdout:
        return None, ("falar_wa: " + str(info.get("erro") or (err[-1] if err else "sem saida")))[:240]
    try:
        dados = base64.b64decode(r.stdout)
    except Exception as e:  # noqa: BLE001
        return None, "base64: " + str(e)[:80]
    if len(dados) < 500:
        return None, "audio demasiado pequeno (%d bytes)" % len(dados)
    info["demorou_pc_s"] = round(time.time() - t0, 1)
    return dados, info



def enviar_pela_vps(numero, caminho, id_, espera=25):
    """17/12: nota de voz verdadeira (PTT) pela Baileys da VPS em modo SO_VOZ. Devolve o dict do voz_fila.py."""
    if not os.path.isfile(CHAVE):
        return {"ok": False, "erro": "sem chave ssh da VPS neste PC"}
    try:
        with open(caminho, "rb") as f:
            dados = f.read()
    except OSError as e:
        return {"ok": False, "erro": "ficheiro: %s" % str(e)[:120]}
    try:
        r = subprocess.run([SSH, "-i", CHAVE, "-o", "BatchMode=yes", "-o", "ConnectTimeout=15",
                            "-o", "StrictHostKeyChecking=accept-new", VPS,
                            "python3 /root/whatsapp-bora/voz_fila.py enviar %s %s %d" % (
                                "".join(c for c in str(numero) if c.isdigit()),
                                "".join(c for c in str(id_) if c.isalnum() or c == "-"), int(espera))],
                           input=dados, capture_output=True, timeout=espera + 30, creationflags=_SEM_JANELA)
    except Exception as e:  # noqa: BLE001
        return {"ok": False, "erro": "ssh: %s" % str(e)[:160]}
    saida = (r.stdout or b"").decode("utf-8", "replace").strip().splitlines()
    try:
        return json.loads(saida[-1]) if saida else {"ok": False, "erro": "sem resposta (rc %s)" % r.returncode}
    except ValueError:
        return {"ok": False, "erro": "resposta estranha: " + saida[-1][:120]}

if __name__ == "__main__":
    import sys
    d, i = sintetizar(" ".join(sys.argv[1:]) or "Olá, aqui é a Bora.")
    print(len(d) if d else None, i)

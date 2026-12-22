# -*- coding: utf-8 -*-
"""voz_wa.py — nota de voz de resposta do WhatsApp da Bora (17/12/2026, missão equipa-reforco, bloco 4b).

Quando a pessoa manda uma nota de voz, a resposta sai em voz. A voz é feita na VPS (/opt/data/voz/falar_wa.py:
Gemini Kore pt-PT, a do atendente de telefone -> edge-tts Raquel -> Piper tugão), pedida por ssh com a chave do PC.
22/12/2026 (ordem do Danilo: "tem que ser voz de um humano"): PRIMEIRO a voz humana da Google (Gemini 3.8 TTS, voz portuguesa
pt-pt-assistant-1), feita na Edge whatsapp-voz (a chave da Google fica la). So se falhar vai a VPS, como antes.
Devolve (bytes_ogg, info) ou (None, erro). Nunca rebenta: se a voz falhar, quem chama manda o texto.
"""
import base64
import json
import os
import shutil
import subprocess
import time
import urllib.request

VPS = "root@srv1786862.hstgr.cloud"
CHAVE = os.path.join(os.path.expanduser("~"), ".ssh", "id_ed25519_vps")
SSH = [p for p in (r"C:\Windows\System32\OpenSSH\ssh.exe", "ssh") if p == "ssh" or os.path.isfile(p)][0]
LIMITE_CHARS = 900          # uma nota de voz curta; o cérebro já escreve curto no modo NOTA_DE_VOZ
_SEM_JANELA = getattr(subprocess, "CREATE_NO_WINDOW", 0)


_OPUS = ["-hide_banner", "-loglevel", "error", "-i", "pipe:0", "-ac", "1", "-ar", "48000", "-c:a", "libopus",
         "-b:a", "32k", "-application", "voip", "-f", "ogg", "pipe:1"]


def _para_opus(wav, timeout=25):
    """WAV -> OGG/Opus (o formato das notas de voz). ffmpeg deste PC; se nao houver, o da VPS."""
    tentativas = []
    ff = shutil.which("ffmpeg")
    if ff:
        tentativas.append([ff] + _OPUS)
    if os.path.isfile(CHAVE):
        tentativas.append([SSH, "-i", CHAVE, "-o", "BatchMode=yes", "-o", "ConnectTimeout=15",
                           "-o", "StrictHostKeyChecking=accept-new", VPS, "ffmpeg " + " ".join(_OPUS)])
    erro = "sem ffmpeg"
    for cmd in tentativas:
        try:
            r = subprocess.run(cmd, input=wav, capture_output=True, timeout=timeout, creationflags=_SEM_JANELA)
            if r.returncode == 0 and r.stdout[:4] == b"OggS" and len(r.stdout) > 500:
                return r.stdout, None
            erro = "ffmpeg rc %s: %s" % (r.returncode, (r.stderr or b"").decode("utf-8", "replace")[-120:])
        except Exception as e:  # noqa: BLE001
            erro = "ffmpeg: %s" % str(e)[:120]
    return None, erro


def _google(texto, timeout=45):
    """Voz humana da Google pela Edge whatsapp-voz. Devolve (ogg, info) ou (None, erro)."""
    t0 = time.time()
    try:
        from cerebro import supa
        voz = supa.definicao("wa_voz_google", None)
        corpo = {"acao": "falar", "texto": texto}
        if isinstance(voz, str) and voz:
            corpo["voz"] = voz
        req = urllib.request.Request(supa.URL + "/functions/v1/whatsapp-voz", data=json.dumps(corpo).encode("utf-8"),
                                     method="POST", headers={"Content-Type": "application/json", "apikey": supa.KEY})
        with urllib.request.urlopen(req, timeout=timeout) as r:
            j = json.loads(r.read().decode("utf-8"))
        ogg, erro = _para_opus(base64.b64decode(j["audio_b64"]))
        if not ogg:
            return None, erro
        t = round(time.time() - t0, 1)
        return ogg, {"nivel": "google:%s:%s" % (j.get("modelo"), j.get("voz")), "demorou_pc_s": t}
    except Exception as e:  # noqa: BLE001
        return None, "google: %s: %s" % (type(e).__name__, str(e)[:160])


def sintetizar(texto, timeout=75):
    limpo = " ".join((texto or "").split())[:LIMITE_CHARS]
    if not limpo:
        return None, "texto vazio"
    dados, info = _google(limpo)
    if dados:
        return dados, info
    dados, info2 = _sintetizar_vps(texto, timeout)
    if dados and isinstance(info2, dict):
        info2["nivel"] = "RESERVA %s | %s" % (info2.get("nivel"), str(info)[:200])
        return dados, info2
    return dados, "%s | %s" % (info, info2)


def _sintetizar_vps(texto, timeout=75):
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

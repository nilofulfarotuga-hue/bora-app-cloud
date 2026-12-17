#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""falar_wa.py — texto -> nota de voz (OGG/Opus mono, 48 kHz, 32 kb/s) para o WhatsApp da Bora. Corre na VPS (anfitrião).
Missão equipa-reforco-2026-12-17, bloco 4b. A MESMA voz do atendente de telefone (central.py): feminina, pt-PT.
Cadeia, pela ordem do atendente:
  1) Gemini TTS pt-PT, voz Kore (a do telefone) — só se /root/falar_wa.env tiver GEMINI_TTS_KEY (a Claude.ai cria o
     ficheiro; o Claude Code não pode copiar a chave). Vários modelos: o que der 429 fica de lado 60 s.
  2) edge-tts pt-PT-RaquelNeural (feminina, grátis; a Microsoft às vezes recusa).
  3) Piper pt_PT-tugão (local, sempre responde) passado ao registo feminino do atendente (ffmpeg: tom +40 %, timbre +18 %).
Nunca voz paga nova. O texto não fica guardado: só uma linha de log com tamanhos e nível.

Uso:  python3 falar_wa.py "texto"            -> stdout: base64 do OGG; stderr: uma linha JSON (nivel, bytes, s)
      python3 falar_wa.py --ficheiro saida.ogg "texto"
      echo "texto" | python3 falar_wa.py
"""
import base64, json, os, subprocess, sys, tempfile, time, urllib.request, uuid

VENV = "/opt/data/voz/.venv/bin"
EDGE = os.path.join(VENV, "edge-tts")
PIPER = os.path.join(VENV, "piper")
VOZ_EDGE = "pt-PT-RaquelNeural"
VOZ_PIPER = "/opt/voz/voz/atendente/vozes/pt_PT-tugao-medium.onnx"
ENV_GEMINI = "/root/falar_wa.env"
LOG = "/opt/data/voz/falar_wa.log.jsonl"
PAUSA = "/tmp/falar_wa.gemini-pausa.json"


def _env_gemini():
    if not os.path.isfile(ENV_GEMINI):
        return {}
    d = {}
    for linha in open(ENV_GEMINI, encoding="utf-8"):
        linha = linha.strip()
        if "=" in linha and not linha.startswith("#"):
            k, v = linha.split("=", 1)
            d[k.strip()] = v.strip().strip('"').strip("'")
    return d


def _gemini(texto, base):
    env = _env_gemini()
    chave = env.get("GEMINI_TTS_KEY")
    if not chave:
        raise RuntimeError("sem /root/falar_wa.env com GEMINI_TTS_KEY (a Claude.ai cria)")
    modelos = [m.strip() for m in env.get("VOZ_GEMINI_TTS", "gemini-3.8-flash-lite-tts,gemini-3.8-flash-tts,"
                                          "gemini-3.1-flash-tts-preview,gemini-2.5-flash-preview-tts").split(",") if m.strip()]
    voz = env.get("VOZ_GEMINI_VOZ", "Kore")
    try:
        pausa = json.load(open(PAUSA))
    except Exception:
        pausa = {}
    corpo = json.dumps({"contents": [{"parts": [{"text": texto}]}],
                        "generationConfig": {"responseModalities": ["AUDIO"], "speechConfig": {
                            "languageCode": "pt-PT", "voiceConfig": {"prebuiltVoiceConfig": {"voiceName": voz}}}}}).encode("utf-8")
    erros = []
    for modelo in modelos:
        if time.time() < float(pausa.get(modelo, 0)):
            continue
        req = urllib.request.Request("https://generativelanguage.googleapis.com/v1beta/models/%s:generateContent" % modelo,
                                     data=corpo, headers={"Content-Type": "application/json", "x-goog-api-key": chave})
        try:
            with urllib.request.urlopen(req, timeout=25) as r:
                d = json.loads(r.read().decode("utf-8"))
        except urllib.error.HTTPError as e:
            if e.code == 429:
                pausa[modelo] = time.time() + 60
                try:
                    json.dump(pausa, open(PAUSA, "w"))
                except Exception:
                    pass
            erros.append("%s: %s" % (modelo, e.code))
            continue
        except Exception as e:  # noqa: BLE001
            erros.append("%s: %s" % (modelo, str(e)[:80]))
            continue
        pcm = bytearray()
        for parte in (d.get("candidates") or [{}])[0].get("content", {}).get("parts", []):
            if "inlineData" in parte:
                pcm.extend(base64.b64decode(parte["inlineData"]["data"]))
        if not pcm:
            erros.append("%s: sem audio" % modelo)
            continue
        wav = base + "-gemini.pcm"
        open(wav, "wb").write(bytes(pcm))
        return wav, "s16le-24k", "gemini:" + modelo + ":" + voz
    raise RuntimeError("gemini: " + " | ".join(erros)[-200:])


def _edge(texto, base):
    mp3 = base + ".mp3"
    ft = base + ".txt"
    open(ft, "w", encoding="utf-8").write(texto)
    r = subprocess.run([EDGE, "--voice", VOZ_EDGE, "--file", ft, "--write-media", mp3], capture_output=True, timeout=90)
    if r.returncode != 0 or not os.path.exists(mp3) or os.path.getsize(mp3) < 500:
        raise RuntimeError("edge-tts: " + (r.stderr or b"")[-160:].decode("utf-8", "replace").strip().splitlines()[-1:][0] if r.stderr else "edge-tts: sem audio")
    return mp3, None, "edge-tts:" + VOZ_EDGE


def _piper(texto, base):
    wav = base + ".wav"
    r = subprocess.run([PIPER, "-m", VOZ_PIPER, "-f", wav], input=texto.encode("utf-8"), capture_output=True, timeout=120)
    if r.returncode != 0 or not os.path.exists(wav) or os.path.getsize(wav) < 500:
        raise RuntimeError("piper: " + (r.stderr or b"")[-160:].decode("utf-8", "replace"))
    return wav, "piper", "piper:pt_PT-tugao+feminino"


# O Piper tugão é voz de homem: passa ao MESMO registo feminino que o atendente de telefone usa desde 07/12/2026
# (central.py LOCAL_FILTRO: tom +40 %, timbre +18 %). Nunca sai a voz masculina crua (ordem da Claude.ai 17/12 08:26).
FILTRO_FEMININO = "asetrate={r118},aresample={r},atempo=0.847,rubberband=pitch=1.4:formant=preserved"


def _taxa(wav):
    r = subprocess.run(["ffprobe", "-v", "error", "-show_entries", "stream=sample_rate", "-of", "csv=p=0", wav],
                       capture_output=True, timeout=30)
    return int((r.stdout.decode().strip().splitlines() or ["22050"])[0])


def _ogg(bruto, formato, ogg):
    entrada = ["-f", "s16le", "-ar", "24000", "-ac", "1", "-i", bruto] if formato == "s16le-24k" else ["-i", bruto]
    filtro = []
    if formato == "piper":
        sr = _taxa(bruto)
        filtro = ["-af", FILTRO_FEMININO.format(r118=int(sr * 1.18), r=sr)]
    c = subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y"] + entrada + filtro +
                       ["-ac", "1", "-ar", "48000", "-c:a", "libopus", "-b:a", "32k", "-application", "voip", ogg],
                       capture_output=True, timeout=120)
    if c.returncode != 0 or not os.path.exists(ogg) or os.path.getsize(ogg) < 500:
        raise RuntimeError("ffmpeg: " + (c.stderr or b"")[-160:].decode("utf-8", "replace"))
    return ogg


def _duracao(ogg):
    try:
        r = subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", ogg],
                           capture_output=True, timeout=30)
        return round(float(r.stdout.decode().strip() or 0), 1)
    except Exception:
        return None


def falar(texto, ogg_destino=None):
    texto = " ".join((texto or "").split())
    if not texto:
        raise ValueError("texto vazio")
    tmp = tempfile.mkdtemp(prefix="wa-voz-")
    base = os.path.join(tmp, "v-" + uuid.uuid4().hex[:8])
    erros = []
    t0 = time.time()
    for fn in (_gemini, _edge, _piper):
        try:
            bruto, formato, nivel = fn(texto, base)
            ogg = _ogg(bruto, formato, ogg_destino or base + ".ogg")
            dados = open(ogg, "rb").read()
            linha = {"ts": time.strftime("%Y-%m-%dT%H:%M:%S"), "nivel": nivel, "bytes": len(dados), "s": _duracao(ogg),
                     "chars": len(texto), "demorou_s": round(time.time() - t0, 1), "erros_antes": erros}
            try:
                open(LOG, "a", encoding="utf-8").write(json.dumps(linha, ensure_ascii=False) + "\n")
            except Exception:
                pass
            return dados, linha
        except Exception as e:  # noqa: BLE001
            erros.append(str(e)[:200])
    raise RuntimeError("nenhuma voz serviu: " + " | ".join(erros))


if __name__ == "__main__":
    args = sys.argv[1:]
    destino = None
    if args and args[0] == "--ficheiro":
        destino = args[1]
        args = args[2:]
    texto = " ".join(args) if args else sys.stdin.read()
    try:
        dados, linha = falar(texto, destino)
    except Exception as e:  # noqa: BLE001
        sys.stderr.write(json.dumps({"erro": str(e)[:400]}) + "\n")
        sys.exit(1)
    sys.stderr.write(json.dumps(linha, ensure_ascii=False) + "\n")
    if not destino:
        sys.stdout.write(base64.b64encode(dados).decode())

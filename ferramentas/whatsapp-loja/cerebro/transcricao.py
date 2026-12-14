# -*- coding: utf-8 -*-
"""transcricao.py — ouvir audios e ver imagens, de graca. Cadeia provada nivel a nivel.

Audio:  1) Groq whisper-large-v3-turbo (chave GROQ_API_KEY no cerebro/.env desde 02/09 12:40; gratis, ~1 s)
        2) faster-whisper LOCAL (small se estiver no disco, senao base; int8, CPU; PT)
        3) gemini-3.6-flash com o audio inline (chave em backend/.env)
Imagem: gemini-3.6-flash (visao) com o contexto da ficha.
O texto transcrito entra na conversa como se fosse texto escrito; o bot responde em texto.
"""
import base64
import json
import os
import re
import subprocess
import tempfile
import urllib.request

from . import supa

MODELOS_WHISPER = ("small", "base")
_whisper = {}


def _ffmpeg_para_wav(caminho):
    tmp = tempfile.NamedTemporaryFile(suffix=".wav", delete=False).name
    for exe in ("ffmpeg", r"C:\BoraLocal\BoraStudio\_bin\ffmpeg.exe"):
        try:
            r = subprocess.run([exe, "-y", "-v", "error", "-i", caminho, "-ac", "1", "-ar", "16000", tmp],
                               capture_output=True, timeout=120)
            if r.returncode == 0 and os.path.getsize(tmp) > 1000:
                return tmp
        except Exception:
            continue
    return None


def _whisper_modelo():
    from faster_whisper import WhisperModel
    for nome in MODELOS_WHISPER:
        if nome in _whisper:
            return nome, _whisper[nome]
        try:
            _whisper[nome] = WhisperModel(nome, device="cpu", compute_type="int8", local_files_only=(nome == "small"))
            return nome, _whisper[nome]
        except Exception:
            continue
    _whisper["base"] = WhisperModel("base", device="cpu", compute_type="int8")
    return "base", _whisper["base"]


def _local(caminho, idioma="pt"):
    nome, m = _whisper_modelo()
    wav = _ffmpeg_para_wav(caminho) or caminho
    segs, info = m.transcribe(wav, language=idioma, beam_size=2, vad_filter=True)
    texto = " ".join(s.text.strip() for s in segs).strip()
    return texto, "faster-whisper:" + nome


def _gemini_audio(caminho):
    key = supa.ENV.get("GEMINI_API_KEY") or ""
    if not key:
        raise RuntimeError("sem GEMINI_API_KEY")
    wav = _ffmpeg_para_wav(caminho) or caminho
    mime = "audio/wav" if wav.endswith(".wav") else "audio/ogg"
    corpo = {"contents": [{"role": "user", "parts": [
        {"text": "Transcreve este audio em portugues, palavra por palavra, sem comentarios. Se nao houver fala, responde so: (sem fala)"},
        {"inline_data": {"mime_type": mime, "data": base64.b64encode(open(wav, "rb").read()).decode()}}]}],
        "generationConfig": {"temperature": 0, "maxOutputTokens": 400}}
    req = urllib.request.Request("https://generativelanguage.googleapis.com/v1beta/models/gemini-3.6-flash:generateContent?key=" + key,
                                 data=json.dumps(corpo).encode(), headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=60) as r:
        d = json.loads(r.read())
    parts = (d.get("candidates") or [{}])[0].get("content", {}).get("parts", [])
    return "".join(p.get("text", "") for p in parts).strip(), "gemini-3.6-flash"


UA_BROWSER = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/153.0.0.0 Safari/537.36"


def _groq_audio(caminho, idioma="pt"):
    """Groq whisper-large-v3-turbo pela API compativel com a OpenAI (multipart). O Cloudflare do Groq
    devolve 403/1010 a pedidos sem User-Agent de browser (igual ao Zen)."""
    key = supa.ENV.get("GROQ_API_KEY") or os.environ.get("GROQ_API_KEY") or ""
    if not key:
        raise RuntimeError("sem GROQ_API_KEY")
    wav = _ffmpeg_para_wav(caminho) or caminho
    dados = open(wav, "rb").read()
    limite = "----BoraGroq" + os.urandom(8).hex()

    def campo(nome, valor):
        return ("--%s\r\nContent-Disposition: form-data; name=\"%s\"\r\n\r\n%s\r\n" % (limite, nome, valor)).encode()

    # adendo 2 (08/12): verbose_json traz avg_logprob por segmento. Nota so com ruido (prova b da Claude.ai): o whisper
    # inventou "E ai" com avg_logprob -1,0; fala real deu -0,28 a -0,35. O no_speech_prob do Groq vem sempre a 0.
    corpo = campo("model", "whisper-large-v3-turbo") + campo("language", idioma) + campo("response_format", "verbose_json") + campo("temperature", "0")
    corpo += ("--%s\r\nContent-Disposition: form-data; name=\"file\"; filename=\"audio.wav\"\r\nContent-Type: audio/wav\r\n\r\n" % limite).encode()
    corpo += dados + ("\r\n--%s--\r\n" % limite).encode()
    req = urllib.request.Request("https://api.groq.com/openai/v1/audio/transcriptions", data=corpo,
                                 headers={"Authorization": "Bearer " + key, "Content-Type": "multipart/form-data; boundary=" + limite,
                                          "User-Agent": UA_BROWSER, "Accept": "application/json"})
    with urllib.request.urlopen(req, timeout=60) as r:
        d = json.loads(r.read())
    texto = (d.get("text") or "").strip()
    segs = d.get("segments") or []
    duvidoso = not segs or all(float(s.get("avg_logprob") or 0) < -0.7 or float(s.get("no_speech_prob") or 0) > 0.6 for s in segs)
    return texto, "groq:whisper-large-v3-turbo" + (":duvidoso" if duvidoso or len(texto.split()) <= 3 else "")


def segundos_de_fala(caminho):
    """Segundos de fala segundo o VAD Silero (o do faster-whisper, local, ~0,2 s). None se nao der para medir.
    O webrtcvad conta ruido alto como fala (medido 08/12: 3,2 s de 'fala' numa nota so com ruido); o Silero deu 0,0."""
    try:
        from faster_whisper.audio import decode_audio
        from faster_whisper.vad import VadOptions, get_speech_timestamps
        a = decode_audio(caminho, sampling_rate=16000)
        return sum(x["end"] - x["start"] for x in get_speech_timestamps(a, VadOptions())) / 16000.0
    except Exception:  # noqa: BLE001
        return None


SEM_FALA = "sem-fala"


def transcrever(caminho, idioma="pt"):
    """Devolve (texto, motor, erros). Nunca levanta: se tudo falhar, texto='' e erros diz porque.
    motor == SEM_FALA: a nota nao tem fala que se perceba (so ruido) -> quem chama pede para repetir ou escrever."""
    erros = []
    for fn in (_groq_audio, _local, _gemini_audio):
        try:
            texto, motor = fn(caminho) if fn is _gemini_audio else fn(caminho, idioma)
            if fn is _groq_audio and motor.endswith(":duvidoso"):
                # transcricao curta ou pouco segura: so vale se o VAD Silero ouvir fala de verdade
                fala = segundos_de_fala(caminho)
                if fala is not None and fala < 0.3:
                    erros.append("groq ouviu %r mas o VAD Silero nao ouviu fala (%.1f s)" % (texto[:40], fala))
                    return "", SEM_FALA, erros
                motor = motor[:-len(":duvidoso")]
            if texto:
                return texto, motor, erros
            erros.append(fn.__name__ + ": vazio")
        except Exception as e:  # noqa: BLE001
            erros.append("%s: %s: %s" % (fn.__name__, type(e).__name__, str(e)[:120]))
    return "", None, erros


def limpar_descricao(t):
    """Sem markdown (o cliente nunca ve '**'), espacos normais; uma frase partida a meio ('A imagem e uma **') e
    cortada ate a ultima frase completa."""
    t = re.sub(r"[*_#`]+", "", t or "")
    t = re.sub(r"\s+", " ", t).strip()
    if t and t[-1] not in ".!?…\"'»)":
        corte = max(t.rfind(". "), t.rfind("! "), t.rfind("? "))
        if corte > 20:
            t = t[:corte + 1]
    return t


def ver_imagem(caminho, contexto=""):
    """O que esta na foto, com o contexto da ficha. Devolve (descricao, erro)."""
    key = supa.ENV.get("GEMINI_API_KEY") or ""
    if not key:
        return "", "sem GEMINI_API_KEY"
    ext = os.path.splitext(caminho)[1].lower()
    mime = {"png": "image/png", "webp": "image/webp"}.get(ext.strip("."), "image/jpeg")
    corpo = {"contents": [{"role": "user", "parts": [
        {"text": "Es o atendimento do Bora (delivery na Guarda). Descreve esta imagem em 2 a 4 frases completas, em texto simples "
                 "(sem markdown, sem asteriscos), uteis para responder: e um talao/comprovativo? uma foto de produto ou de loja? "
                 "um print de erro da app? uma reclamacao? publicidade de alguem a vender? Le o texto que estiver escrito. "
                 "Contexto: " + (contexto or "")[:400]},
        {"inline_data": {"mime_type": mime, "data": base64.b64encode(open(caminho, "rb").read()).decode()}}]}],
        # 14/12: com 250 o modelo (que pensa antes de escrever) gastava quase tudo a pensar e a descricao saia
        # cortada ("A imagem é uma **", whatsapp_messages 2297).
        "generationConfig": {"temperature": 0.1, "maxOutputTokens": 2048}}
    try:
        req = urllib.request.Request("https://generativelanguage.googleapis.com/v1beta/models/gemini-3.6-flash:generateContent?key=" + key,
                                     data=json.dumps(corpo).encode(), headers={"Content-Type": "application/json"})
        with urllib.request.urlopen(req, timeout=60) as r:
            d = json.loads(r.read())
        cand = (d.get("candidates") or [{}])[0]
        parts = cand.get("content", {}).get("parts", [])
        texto = limpar_descricao("".join(p.get("text", "") for p in parts if not p.get("thought")))
        if cand.get("finishReason") == "MAX_TOKENS" and texto:
            texto = texto.rstrip(" ,;:") + "…"
        return texto, (None if texto else "descricao vazia (%s)" % cand.get("finishReason"))
    except Exception as e:  # noqa: BLE001
        return "", "%s: %s" % (type(e).__name__, str(e)[:120])


if __name__ == "__main__":
    import sys
    print(transcrever(sys.argv[1]) if len(sys.argv) > 1 else "uso: transcricao.py <audio>")

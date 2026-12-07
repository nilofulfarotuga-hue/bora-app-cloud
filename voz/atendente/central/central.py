"""Central do atendente de voz da Bora (missão atendente-voz-2026-11-25, bloco B2).

Fala o protocolo AudioSocket do Asterisk (TCP, áudio slin 8 kHz mono, 20 ms por pacote):
  ouvir  -> deteção de fala (webrtcvad) -> Groq whisper-large-v3-turbo (pt)
  pensar -> Edge Function voz-cerebro (Claude Opus 5.5; ferramentas e regras lá dentro)
  falar  -> voz da Google (Gemini TTS, pt-PT, sempre a mesma voz feminina) -> ffmpeg -> slin 8 kHz
            (recurso: edge-tts pt-PT Raquel, também feminina; nunca muda para voz de homem)
e grava tudo pela Edge voz-ferramentas (chamada, falas, áudio no bucket privado, resumo, push).

Porquê sem Pipecat: o Pipecat não tem transporte AudioSocket nativo e a VPS tem 1 CPU e pouca RAM;
isto é a mesma cascata em ~400 linhas, sem modelos locais. Uma chamada de cada vez (VOZ_LINHAS).

Ambiente (.env da central, nunca no git): VOZ_SENHA (cabeçalho x-voz-token), GROQ_API_KEY,
SUPABASE_FN (https://<ref>.supabase.co/functions/v1), VOZ_PORTA (9092), VOZ_PASTA_CHAMADORES (/var/voz),
GEMINI_TTS_KEY (chave Google da Bora, copiada de ficheiro para ficheiro na VPS), VOZ_GEMINI_TTS (lista de
modelos separados por vírgula, por ordem de preferência), VOZ_GEMINI_VOZ.
"""

import array
import asyncio
import base64
import io
import math
import json
import logging
import os
import re
import struct
import time
import uuid
import wave

import httpx
import webrtcvad

LOG = logging.getLogger("central")
logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")


def _env(nome: str, padrao: str = "") -> str:
    return os.environ.get(nome, padrao)


FN = _env("SUPABASE_FN", "https://ojykpzwqrtusfeakzrna.supabase.co/functions/v1")
PORTA = int(_env("VOZ_PORTA", "9092"))
PASTA_CHAMADORES = _env("VOZ_PASTA_CHAMADORES", "/var/voz")

TAXA = 8000                 # slin 8 kHz
PACOTE = 320                # 20 ms de 16 bits mono
SILENCIO_FIM_MS = 500       # pausa que fecha uma frase (27/11: 600 -> 500, "demora")
SILENCIO_MUDO_S = 8         # ninguém fala -> o cérebro recebe "[silêncio]"
INTERROMPER_MS = 500        # voz forte da pessoa por cima do atendente que o faz calar (barge-in)
ENERGIA_INTERROMPER = 700   # RMS mínimo (int16) para um pacote contar como voz por cima (o eco é mais fraco)
VOZ_MINIMA_MS = 300         # menos voz do que isto numa "frase" = ruído, não vai ao Whisper
TTS_TIMEOUT_S = 2.5         # cada tentativa de voz tem este tempo máximo; falhou, passa logo à seguinte
# Frases que o Whisper inventa em ruído ou silêncio (português): nunca chegam ao cérebro.
ALUCINACOES = re.compile(
    r"^(obrigad[oa]( por (assistir|ver))?|tchau|legendas?\b.*|.*amara\.org.*|inscreva-se.*|"
    r"subt[ií]tulos.*|m[uú]sica|\W*)$", re.I)
MSG_OCUPADO = ("A linha está ocupada neste momento. Ligue dentro de momentos ou escreva para "
               "suporte arroba boraguarda ponto com. Obrigada.")
MSG_DESLIGADO = ("Olá, ligou para a Bora. De momento não temos atendimento por telefone. "
                 "Escreva para suporte arroba boraguarda ponto com e a equipa responde-lhe por escrito. Obrigada.")
SAUDACAO = ("Olá, está a falar com a assistente virtual da Bora. "
            "A chamada é gravada para qualidade. Em que posso ajudar?")
NAO_GRAVAR = re.compile(r"n[aã]o (quero|aceito).{0,20}grava|sem grava|n[aã]o grave", re.I)
# 07/12/2026 (missão hermes-vps-e-voz-saida): chamadas de SAÍDA. A Bora liga e diz logo quem é e porquê.
SAIDA_ABERTURA_1 = "Olá, fala a assistente virtual da Bora."
SAIDA_ABERTURA = SAIDA_ABERTURA_1 + " A chamada é gravada. {motivo}"
NOTA_SAIDA = ("[Nota da central: esta chamada foi feita PELA Bora (chamada de saída), não foi a pessoa que ligou. "
              "Liguei para {quem}. Motivo: {motivo} A pessoa já ouviu: «{abertura}». Agora ouves a resposta dela e "
              "tratas só deste assunto, em frases curtas. Quando ela confirmar que vai ver ou tratar, agradeces e "
              "despedes-te (termina a chamada). Se não for a pessoa certa ou não puder falar, pedes desculpa e despedes-te.]")
SAIDA_PAUSA_S = float(_env("VOZ_SAIDA_PAUSA_S", "15"))     # de quanto em quanto tempo se vê a fila de saída
SAIDA_TOCAR_S = int(_env("VOZ_SAIDA_TOCAR_S", "30"))      # quanto tempo toca antes de desistir
SAIDA_CALLERID = _env("VOZ_SAIDA_CALLERID", '"Bora" <351308812860>')
AMI_PORTA = int(_env("VOZ_AMI_PORTA", "5038"))
# 27/11/2026 (chamada das 12:30: a pessoa disse só "E..." e a atendente respondeu "Ah, certo. Estou a ouvir"):
# hesitação sozinha não é uma fala. Não responde; junta-a ao que a pessoa disser a seguir.
HESITACAO = re.compile(
    r"^\s*((e|é|eh|ã|ãh|ah|hum+|hm+|uh+|então|olha|pois|bem)\s*(\.\.\.|…))+\s*$"
    r"|^\s*(eh|ãh?|hum+|hm+|uh+|ehm+|err+)\s*[.,!?…]*\s*$", re.I)

# Tipos do AudioSocket.
T_FIM, T_UUID, T_AUDIO, T_ERRO = 0x00, 0x01, 0x10, 0xFF

linhas = asyncio.Semaphore(int(_env("VOZ_LINHAS", "1")))
cache_tts: dict[str, bytes] = {}


async def edge(funcao: str, op: str, dados: dict, timeout: float = 30) -> dict:
    async with httpx.AsyncClient(timeout=timeout) as c:
        r = await c.post(f"{FN}/{funcao}", headers={"x-voz-token": _env("VOZ_SENHA")},
                         json={"op": op, "dados": dados})
        try:
            return r.json()
        except ValueError:
            return {"erro": f"http {r.status_code}"}


def rms(pac: bytes) -> float:
    a = array.array("h", pac[: len(pac) // 2 * 2])
    return math.sqrt(sum(x * x for x in a) / len(a)) if a else 0.0


def voz_ms(pcm: bytes) -> int:
    """Quantos ms de voz a sério (VAD) há neste áudio."""
    vad = webrtcvad.Vad(2)
    n = 0
    for i in range(0, len(pcm) - PACOTE + 1, PACOTE):
        if vad.is_speech(pcm[i:i + PACOTE], TAXA):
            n += 1
    return n * 20


# 27/11/2026 (chamada das 11:42: "sexta-feita" em vez de estafeta, "Josemim" em vez de Jyosmi): o Whisper
# aceita um texto de contexto com as palavras que vão aparecer. Lojas da app e palavras da Bora.
VOCABULARIO = _env("VOZ_WHISPER_PROMPT", (
    "Chamada para a Bora, app de entregas da Guarda. Estafeta, parceiro, Favores, MB Way, tokens, carteira, "
    "registo, pedido, entrega. Lojas: Jyosmi Sushi, Fuku Sushi, Tiago's Pizza, Boom Burger, Goola Açaí, "
    "Sabores de Casa, Doner Kebab, Pôr do Sol, Pizzaria Central, Continente, Pingo Doce, Lidl, Auchan, "
    "Intermarché, Mercadona, McDonald's, Burger King, KFC, Pizza Hut, Farmácia da Sé, Leonidas, Natur House."))


async def ouvir_texto(pcm: bytes) -> str:
    """Groq Whisper (rápido; a chave Groq já existe na VPS). Áudio curto em WAV 8 kHz.
    Ruído e alucinações do Whisper ("Obrigado.", "Legendas…") devolvem "" e não vão ao cérebro."""
    if voz_ms(pcm) < VOZ_MINIMA_MS:
        return ""
    buf = io.BytesIO()
    with wave.open(buf, "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(TAXA); w.writeframes(pcm)
    async with httpx.AsyncClient(timeout=20) as c:
        r = await c.post("https://api.groq.com/openai/v1/audio/transcriptions",
                         headers={"Authorization": "Bearer " + _env("GROQ_API_KEY")},
                         files={"file": ("fala.wav", buf.getvalue(), "audio/wav")},
                         data={"model": "whisper-large-v3-turbo", "language": "pt", "temperature": "0",
                               "response_format": "verbose_json", "prompt": VOCABULARIO[:900]})
        if r.status_code != 200:
            LOG.warning("groq %s %s", r.status_code, r.text[:200])
            return ""
        j = r.json()
    texto = (j.get("text") or "").strip()
    segs = j.get("segments") or []
    if segs:
        sem_fala = max(float(sg.get("no_speech_prob") or 0) for sg in segs)
        confianca = sum(float(sg.get("avg_logprob") or 0) for sg in segs) / len(segs)
        if sem_fala > 0.6 and confianca < -0.4:
            LOG.info("ignorado (sem fala %.2f, conf %.2f): %r", sem_fala, confianca, texto)
            return ""
    if ALUCINACOES.match(texto.strip(" .!?…")):
        LOG.info("ignorado (alucinação): %r", texto)
        return ""
    return texto


VOZ_GOOGLE = {"nome": _env("VOZ_GOOGLE", "")}
# 27/11/2026 (Danilo: "é uma pessoa só que atende", "demora"): a voz principal passa a ser a da Google
# (Gemini TTS em stream). Medido na VPS: 1.º áudio 0,66 s e frase de 6 s pronta em 1,4 s, sem as falhas
# da Microsoft (que obrigavam a trocar para a voz de homem e chegavam a 20 s).
# A mesma voz (Kore) existe em vários modelos de voz da Google e cada modelo tem a sua própria quota por
# minuto. Quando um responde 429 (quota do minuto), fica de lado 60 s e a frase vai logo para o seguinte:
# a pessoa ouve sempre a mesma mulher, sem silêncio. Medido 27/11: 4 modelos respondem com a chave da Bora.
GEMINI_MODELOS = [m.strip() for m in _env(
    "VOZ_GEMINI_TTS",
    "gemini-3.8-flash-lite-tts,gemini-3.8-flash-tts,gemini-3.1-flash-tts-preview,gemini-2.5-flash-preview-tts",
).split(",") if m.strip()]
GEMINI_PAUSA: dict[str, float] = {}  # modelo -> até quando fica de lado (time.monotonic)
GEMINI_VOZ = _env("VOZ_GEMINI_VOZ", "Kore")


async def gemini_pcm(texto: str, modelo: str) -> bytes:
    """Voz da Google pelo Gemini TTS (pt-PT), em stream; devolve slin 8 kHz."""
    chave = _env("GEMINI_TTS_KEY")
    corpo = {"contents": [{"parts": [{"text": texto}]}],
             "generationConfig": {"responseModalities": ["AUDIO"], "speechConfig": {
                 "languageCode": "pt-PT", "voiceConfig": {"prebuiltVoiceConfig": {"voiceName": GEMINI_VOZ}}}}}
    pcm24 = bytearray()
    url = f"https://generativelanguage.googleapis.com/v1beta/models/{modelo}:streamGenerateContent?alt=sse"
    async with httpx.AsyncClient(timeout=httpx.Timeout(10, connect=3)) as c:
        async with c.stream("POST", url, headers={"x-goog-api-key": chave}, json=corpo) as r:
            if r.status_code != 200:
                raise RuntimeError(f"gemini tts {r.status_code} {(await r.aread())[:150]!r}")
            async for linha in r.aiter_lines():
                if not linha.startswith("data:"):
                    continue
                d = json.loads(linha[5:])
                for parte in (d.get("candidates") or [{}])[0].get("content", {}).get("parts", []):
                    if "inlineData" in parte:
                        pcm24.extend(base64.b64decode(parte["inlineData"]["data"]))
    if not pcm24:
        raise RuntimeError("gemini tts sem áudio")
    p = await asyncio.create_subprocess_exec(
        "ffmpeg", "-loglevel", "error", "-f", "s16le", "-ar", "24000", "-ac", "1", "-i", "pipe:0",
        "-f", "s16le", "-ac", "1", "-ar", str(TAXA), "pipe:1",
        stdin=asyncio.subprocess.PIPE, stdout=asyncio.subprocess.PIPE)
    pcm, _ = await p.communicate(bytes(pcm24))
    return pcm


async def google_pcm(texto: str) -> bytes:
    """Google Text-to-Speech (pt-PT) direto em LINEAR16 8 kHz — rápido e estável. Só com GOOGLE_TTS_KEY."""
    chave = _env("GOOGLE_TTS_KEY")
    async with httpx.AsyncClient(timeout=TTS_TIMEOUT_S + 1) as c:
        if not VOZ_GOOGLE["nome"]:
            rv = await c.get("https://texttospeech.googleapis.com/v1/voices", params={"languageCode": "pt-PT", "key": chave})
            nomes = [v["name"] for v in rv.json().get("voices", [])]
            pref = [n for n in nomes if "Chirp3-HD" in n] or [n for n in nomes if "Neural2" in n] or \
                   [n for n in nomes if "Wavenet" in n] or nomes
            VOZ_GOOGLE["nome"] = pref[0] if pref else "pt-PT-Wavenet-A"
            LOG.info("voz Google: %s", VOZ_GOOGLE["nome"])
        r = await c.post("https://texttospeech.googleapis.com/v1/text:synthesize", params={"key": chave}, json={
            "input": {"text": texto},
            "voice": {"languageCode": "pt-PT", "name": VOZ_GOOGLE["nome"]},
            "audioConfig": {"audioEncoding": "LINEAR16", "sampleRateHertz": TAXA}})
        if r.status_code != 200:
            raise RuntimeError(f"google tts {r.status_code} {r.text[:150]}")
        wav = base64.b64decode(r.json()["audioContent"])
    with wave.open(io.BytesIO(wav)) as w:
        return w.readframes(w.getnframes())


async def edge_mp3(texto: str, v: str) -> bytes:
    import edge_tts  # carregado só quando é preciso
    mp3 = bytearray()
    async for parte in edge_tts.Communicate(texto, v).stream():
        if parte["type"] == "audio":
            mp3.extend(parte["data"])
    return bytes(mp3)


async def edge_rapido(texto: str, v: str) -> bytes:
    """Pedido à Microsoft com reforço: se em 1,2 s não chegou, lança um 2.º igual e fica com o primeiro
    que acabar (as falhas ao acaso a partir da VPS deixam de custar segundos). Devolve b"" se nada vier."""
    limite = TTS_TIMEOUT_S + len(texto) / 70
    tarefas = [asyncio.create_task(edge_mp3(texto, v))]
    fim = time.monotonic() + limite
    try:
        feitas, _ = await asyncio.wait(tarefas, timeout=1.2)
        for t in feitas:
            if not t.exception() and t.result():
                return t.result()
        tarefas.append(asyncio.create_task(edge_mp3(texto, v)))
        pendentes = {t for t in tarefas if not t.done()}
        while pendentes and time.monotonic() < fim:
            feitas, pendentes = await asyncio.wait(pendentes, timeout=max(0.05, fim - time.monotonic()),
                                                   return_when=asyncio.FIRST_COMPLETED)
            for t in feitas:
                if not t.exception() and t.result():
                    return t.result()
        return b""
    finally:
        for t in tarefas:
            t.cancel()


# ─── Voz principal: Google Cloud Text-to-Speech (07/12/2026, autorização do Danilo 06:16) ────────────────
# A Gemini TTS ficou sem crédito pré-pago (402) e a Microsoft é lenta demais a partir da VPS: quem ligava não
# ouvia nada. Passa a ser o Cloud TTS do projeto boraapp-d2bea (faturação Google normal, alerta de orçamento
# de 10 €/mês), com uma conta de serviço só para o TTS. A chave vive só no ficheiro de segredos da central
# (VOZ_CLOUD_TTS_CRED, por defeito /run/segredos/google-tts.json, pasta segredos-central/ fora do git).
# Voz: pt-PT feminina, escolhida UMA vez (Chirp3-HD > Neural2 > Wavenet) e fixa até a central reiniciar,
# para a pessoa ouvir sempre a mesma mulher. Sem o ficheiro, nada muda (Gemini e Microsoft como antes).
CLOUD_TTS_CRED = _env("VOZ_CLOUD_TTS_CRED", "/run/segredos/google-tts.json")
CLOUD_TTS = {"voz": _env("VOZ_CLOUD_TTS_VOZ", ""), "acesso": "", "expira": 0.0, "pausa": 0.0}


def cloud_tts_ativo() -> bool:
    return os.path.isfile(CLOUD_TTS_CRED) and CLOUD_TTS["pausa"] <= time.monotonic()


async def cloud_tts_acesso() -> str:
    """Token OAuth da conta de serviço (JWT assinado aqui; renova 5 min antes de expirar)."""
    if CLOUD_TTS["acesso"] and CLOUD_TTS["expira"] > time.time() + 300:
        return CLOUD_TTS["acesso"]
    from google.auth import crypt, jwt  # carregado só quando é preciso
    with open(CLOUD_TTS_CRED) as f:
        info = json.load(f)
    agora = int(time.time())
    afirmacao = jwt.encode(crypt.RSASigner.from_service_account_info(info), {
        "iss": info["client_email"], "aud": info.get("token_uri", "https://oauth2.googleapis.com/token"),
        "scope": "https://www.googleapis.com/auth/cloud-platform", "iat": agora, "exp": agora + 3600})
    async with httpx.AsyncClient(timeout=10) as c:
        r = await c.post(info.get("token_uri", "https://oauth2.googleapis.com/token"), data={
            "grant_type": "urn:ietf:params:oauth:grant-type:jwt-bearer",
            "assertion": afirmacao.decode() if isinstance(afirmacao, bytes) else afirmacao})
    if r.status_code != 200:
        raise RuntimeError(f"cloud tts token {r.status_code} {r.text[:150]}")
    j = r.json()
    CLOUD_TTS["acesso"], CLOUD_TTS["expira"] = j["access_token"], time.time() + int(j.get("expires_in", 3600))
    return CLOUD_TTS["acesso"]


async def cloud_tts_pcm(texto: str) -> bytes:
    """Cloud TTS pt-PT em LINEAR16 8 kHz (o formato do Asterisk), sempre a mesma voz feminina."""
    acesso = await cloud_tts_acesso()
    cab = {"Authorization": f"Bearer {acesso}"}
    async with httpx.AsyncClient(timeout=httpx.Timeout(6, connect=3)) as c:
        if not CLOUD_TTS["voz"]:
            rv = await c.get("https://texttospeech.googleapis.com/v1/voices", params={"languageCode": "pt-PT"}, headers=cab)
            if rv.status_code != 200:
                raise RuntimeError(f"cloud tts vozes {rv.status_code} {rv.text[:150]}")
            fem = [v["name"] for v in rv.json().get("voices", [])
                   if v.get("ssmlGender") == "FEMALE" and "pt-PT" in (v.get("languageCodes") or [])]
            pref = ([n for n in fem if "Chirp3-HD" in n] or [n for n in fem if "Neural2" in n]
                    or [n for n in fem if "Wavenet" in n] or fem)
            if not pref:
                raise RuntimeError("cloud tts sem voz feminina pt-PT")
            CLOUD_TTS["voz"] = pref[0]
            LOG.info("voz Cloud TTS fixada: %s", CLOUD_TTS["voz"])
        r = await c.post("https://texttospeech.googleapis.com/v1/text:synthesize", headers=cab, json={
            "input": {"text": texto},
            "voice": {"languageCode": "pt-PT", "name": CLOUD_TTS["voz"]},
            "audioConfig": {"audioEncoding": "LINEAR16", "sampleRateHertz": TAXA}})
    if r.status_code != 200:
        raise RuntimeError(f"cloud tts {r.status_code} {r.text[:150]}")
    if not CLOUD_TTS.get("aquecido"):
        CLOUD_TTS["aquecido"] = True     # 1.ª frase com o Cloud TTS: as frases fixas fazem-se já com esta voz
        t = asyncio.get_running_loop().create_task(aquecer_frases())
        EM_FUNDO.add(t)
        t.add_done_callback(EM_FUNDO.discard)
    wav = base64.b64decode(r.json()["audioContent"])
    with wave.open(io.BytesIO(wav)) as w:
        return w.readframes(w.getnframes())


# ─── Voz local gratuita: Piper na própria VPS (07/12/2026, continuação 3 da Claude.ai) ───────────────────────
# Enquanto o Cloud TTS espera pela faturação e a Gemini não tem crédito, a atendente não pode ficar muda.
# Piper (offline, CPU) com a voz pt_PT "tugão" (dados CC0) — a única voz de Portugal do Piper, masculina —
# passada a registo feminino no ffmpeg (tom +40 %, timbre +18 %). Medido na VPS: ~1 s por frase curta.
LOCAL_MODELO = _env("VOZ_LOCAL_MODELO", "/vozes/pt_PT-tugao-medium.onnx")
LOCAL_FILTRO = _env("VOZ_LOCAL_FILTRO", "asetrate={r118},aresample={r},atempo=0.847,"
                                         "rubberband=pitch=1.4:formant=preserved,aresample=8000")
LOCAL = {"voz": None, "pausa": 0.0}
LOCAL_TRINCO = asyncio.Lock()        # 1 CPU: uma frase de cada vez


def local_ativo() -> bool:
    return os.path.isfile(LOCAL_MODELO) and LOCAL["pausa"] <= time.monotonic()


def _local_sintetizar(texto: str) -> tuple[bytes, int]:
    if LOCAL["voz"] is None:
        from piper import PiperVoice  # carregado só quando é preciso (~2 s a primeira vez)
        LOCAL["voz"] = PiperVoice.load(LOCAL_MODELO)
        LOG.info("voz local carregada: %s", os.path.basename(LOCAL_MODELO))
    v = LOCAL["voz"]
    return b"".join(c.audio_int16_bytes for c in v.synthesize(texto)), v.config.sample_rate


async def local_pcm(texto: str) -> bytes:
    async with LOCAL_TRINCO:
        cru, taxa = await asyncio.to_thread(_local_sintetizar, texto)
    filtro = LOCAL_FILTRO.format(r=taxa, r118=int(taxa * 1.18))
    p = await asyncio.create_subprocess_exec(
        "ffmpeg", "-loglevel", "error", "-f", "s16le", "-ar", str(taxa), "-ac", "1", "-i", "pipe:0",
        "-af", filtro, "-f", "s16le", "-ac", "1", "pipe:1",
        stdin=asyncio.subprocess.PIPE, stdout=asyncio.subprocess.PIPE)
    pcm, _ = await p.communicate(cru)
    if not pcm:
        raise RuntimeError("voz local sem áudio")
    return pcm


# ─── Escolha da voz (07/12/2026): Cloud TTS → Gemini → voz local → Microsoft ────────────────────────────────
# A MESMA voz do princípio ao fim da chamada: a 1.ª frase de cada chamada fixa o motor (MOTOR_CHAMADA, por
# chamada) e as seguintes usam esse; só se ele falhar se passa ao seguinte (antes isso do que silêncio).
# A cache guarda cada frase por motor, para nunca misturar vozes.
import contextvars  # noqa: E402

MOTOR_CHAMADA: contextvars.ContextVar = contextvars.ContextVar("motor_chamada", default=None)


def _gemini_livre() -> bool:
    if not (_env("VOZ_MOTOR_VOZ") == "google" and _env("GEMINI_TTS_KEY")):
        return False
    agora = time.monotonic()
    return any(GEMINI_PAUSA.get(m, 0) <= agora for m in GEMINI_MODELOS)


def motores_voz() -> list[str]:
    ordem = []
    if cloud_tts_ativo():
        ordem.append("cloud")
    if _gemini_livre():
        ordem.append("gemini")
    if local_ativo():
        ordem.append("local")
    if _env("GOOGLE_TTS_KEY"):
        ordem.append("googlekey")
    ordem.append("microsoft")
    fixo = MOTOR_CHAMADA.get()
    if fixo in ordem:
        ordem.remove(fixo)
        ordem.insert(0, fixo)
    return ordem


def motor_da_voz() -> str:
    return MOTOR_CHAMADA.get() or motores_voz()[0]


def em_cache(voz: str, texto: str) -> bytes | None:
    """Som já feito desta frase com a voz desta chamada (ou com a principal, se a chamada ainda não fixou)."""
    return cache_tts.get(f"{motor_da_voz()}|{voz}|{texto}")


async def _sintetizar(motor: str, texto: str, voz: str) -> bytes:
    if motor == "cloud":
        for tentativa in (1, 2):
            try:
                return await asyncio.wait_for(cloud_tts_pcm(texto), 4 + len(texto) / 60)
            except Exception as e:  # noqa: BLE001 — repete uma vez
                LOG.warning("voz Cloud TTS falhou (tentativa %d): %s", tentativa, repr(e)[:160])
        CLOUD_TTS["pausa"] = time.monotonic() + 60   # 1 min na reserva, depois volta a tentar
        raise RuntimeError("cloud tts falhou 2 vezes")
    if motor == "gemini":
        agora = time.monotonic()
        for modelo in [m for m in GEMINI_MODELOS if GEMINI_PAUSA.get(m, 0) <= agora][:3]:
            try:
                return await asyncio.wait_for(gemini_pcm(texto, modelo), 4 + len(texto) / 40)
            except Exception as e:  # noqa: BLE001 — passa logo ao modelo seguinte (mesma voz)
                quota = "429" in str(e)
                sem_credito = " 402 " in f" {e} "   # pré-pago esgotado: não vale a pena tentar a cada chamada
                GEMINI_PAUSA[modelo] = time.monotonic() + (
                    60 if quota else 1800 if sem_credito else 5 if isinstance(e, asyncio.TimeoutError) else 300)
                LOG.warning("voz Google %s falhou (%s)", modelo,
                            "quota do minuto" if quota else "sem crédito, 30 min de lado" if sem_credito else repr(e)[:120])
        raise RuntimeError("gemini tts sem modelo que responda")
    if motor == "local":
        try:
            return await asyncio.wait_for(local_pcm(texto), 6 + len(texto) / 25)
        except Exception:
            LOCAL["pausa"] = time.monotonic() + 30
            raise
    if motor == "googlekey":
        return await google_pcm(texto)
    return await microsoft_pcm(texto, voz)


async def falar_pcm(texto: str, voz: str) -> bytes:
    """Faz o som de uma frase com a voz desta chamada (ver acima). Frases curtas ficam em cache por motor."""
    ultimo: Exception | None = None
    for motor in motores_voz():
        chave = f"{motor}|{voz}|{texto}"
        if chave in cache_tts:
            pcm = cache_tts[chave]
        else:
            try:
                pcm = await _sintetizar(motor, texto, voz)
            except Exception as e:  # noqa: BLE001 — passa ao motor seguinte
                ultimo = e
                continue
            if len(texto) < 200:
                cache_tts[chave] = pcm
        if MOTOR_CHAMADA.get() is None:
            MOTOR_CHAMADA.set(motor)
        elif MOTOR_CHAMADA.get() != motor:
            LOG.warning("voz da chamada (%s) falhou: esta frase saiu com %s", MOTOR_CHAMADA.get(), motor)
        return pcm
    raise RuntimeError(f"voz sem áudio em nenhum motor: {ultimo!r}"[:300])


# ─── Voz em fluxo (27/11/2026, "ainda tá demorando") ─────────────────────────────────────────────────────
# Antes cada frase só começava a tocar quando a voz dela estava TODA pronta (0,6 a 1,5 s). Agora os
# pedaços da Google passam logo por um ffmpeg em fluxo (24 kHz -> 8 kHz) e começam a tocar ao primeiro
# pedaço (~0,3 s). A frase inteira fica em cache no fim, como antes.
class SemSomAinda(RuntimeError):
    """Falhou antes de sair som: pode tentar-se outro modelo."""


def decimar3(b: bytes) -> bytes:
    """24 kHz -> 8 kHz: média de cada 3 amostras (filtro simples contra o chiado) e fica uma."""
    a = array.array("h", b)
    return array.array("h", ((a[i] + a[i + 1] + a[i + 2]) // 3 for i in range(0, len(a) - 2, 3))).tobytes()


async def gemini_fluxo(texto: str, modelo: str, saida: asyncio.Queue) -> bytes:
    """Os pedaços da Google chegam a partir de ~0,7 s e vão logo para a fila (de 100 em 100 ms de som).
    Sem ffmpeg: o ffmpeg em pipe só soltava o som no fim da frase (medido 27/11)."""
    corpo = {"contents": [{"parts": [{"text": texto}]}],
             "generationConfig": {"responseModalities": ["AUDIO"], "speechConfig": {
                 "languageCode": "pt-PT", "voiceConfig": {"prebuiltVoiceConfig": {"voiceName": GEMINI_VOZ}}}}}
    url = f"https://generativelanguage.googleapis.com/v1beta/models/{modelo}:streamGenerateContent?alt=sse"
    tudo, cru, pronto = bytearray(), b"", bytearray()
    async with httpx.AsyncClient(timeout=httpx.Timeout(10, connect=3)) as c:
        async with c.stream("POST", url, headers={"x-goog-api-key": _env("GEMINI_TTS_KEY")}, json=corpo) as r:
            if r.status_code != 200:
                raise SemSomAinda(f"gemini tts {r.status_code} {(await r.aread())[:150]!r}")
            async for linha in r.aiter_lines():
                if not linha.startswith("data:"):
                    continue
                d = json.loads(linha[5:])
                for parte in (d.get("candidates") or [{}])[0].get("content", {}).get("parts", []):
                    if "inlineData" not in parte:
                        continue
                    cru += base64.b64decode(parte["inlineData"]["data"])
                    n = len(cru) // 6 * 6             # grupos inteiros de 3 amostras de 16 bits
                    pronto.extend(decimar3(cru[:n]))
                    cru = cru[n:]
                    m = len(pronto) // (PACOTE * 5) * (PACOTE * 5)
                    if m:
                        bloco = bytes(pronto[:m])
                        del pronto[:m]
                        tudo.extend(bloco)
                        await saida.put(bloco)
    if pronto:
        tudo.extend(pronto)
        await saida.put(bytes(pronto))
    if not tudo:
        raise SemSomAinda("gemini tts sem áudio")
    return bytes(tudo)


async def microsoft_pcm(texto: str, voz: str) -> bytes:
    mp3 = b""
    for _ in (1, 2):  # sempre a mesma voz (feminina): nunca troca para a do Duarte
        mp3 = await edge_rapido(texto, voz)
        if mp3:
            break
    if not mp3:
        raise RuntimeError("voz sem áudio depois de várias tentativas")
    p = await asyncio.create_subprocess_exec(
        "ffmpeg", "-loglevel", "error", "-i", "pipe:0", "-f", "s16le", "-ac", "1", "-ar", str(TAXA), "pipe:1",
        stdin=asyncio.subprocess.PIPE, stdout=asyncio.subprocess.PIPE)
    pcm, _ = await p.communicate(bytes(mp3))
    return pcm


async def falar_fluxo(frase: str, voz: str, saida: asyncio.Queue):
    """Enche a fila com o som da frase aos pedaços e acaba com None. Mesma voz e mesma rotação de
    modelos do falar_pcm; se a Google falhar toda antes de sair som, usa a voz de reserva inteira."""
    try:
        agora = time.monotonic()
        livres = [m for m in GEMINI_MODELOS if GEMINI_PAUSA.get(m, 0) <= agora]
        for modelo in livres[:3]:
            try:
                pcm = await asyncio.wait_for(gemini_fluxo(frase, modelo, saida), 6 + len(frase) / 30)
                if len(frase) < 200:
                    cache_tts[f"gemini|{voz}|{frase}"] = pcm
                return
            except SemSomAinda as e:
                quota = "429" in str(e)
                GEMINI_PAUSA[modelo] = time.monotonic() + (60 if quota else 300)
                LOG.warning("voz Google %s falhou (%s)", modelo, "quota do minuto" if quota else str(e)[:120])
            except Exception as e:  # noqa: BLE001 — já tinha saído som (ou demorou demais): não repete
                GEMINI_PAUSA[modelo] = time.monotonic() + 5
                LOG.warning("voz Google %s parou a meio: %r", modelo, e)
                return
        try:
            await saida.put(await microsoft_pcm(frase, voz))
        except Exception as e:  # noqa: BLE001
            LOG.warning("frase sem voz: %s", e)
    finally:
        await saida.put(None)


# ─── Palavra-ponte (27/11/2026, ideia do Danilo: "o Gemini vai respondendo sem demora enquanto o Opus
# prepara a resposta") ──────────────────────────────────────────────────────────────────────────────────
# Medido na chamada das 10:43: a 1.ª voz saía 3 a 7 s depois de a pessoa acabar (Opus a pensar + voz da
# frase inteira). Agora, mal chega o texto da pessoa, um modelo rápido (Gemini Flash-Lite, ~0,4 s) escolhe
# a palavra curta que uma rececionista diria logo ("Percebo.", "Muito prazer.") e ela toca já, com o som
# guardado em cache (sem esperar pela voz). Ao mesmo tempo o Opus prepara a resposta a sério e continua
# a seguir. As palavras não dão informação nenhuma (nada de "claro" ou "sim"), para nunca chocarem com o
# que o Opus vai dizer. Se o Gemini não responder a tempo, uma regra simples escolhe.
PONTES = ["Certo.", "Muito bem.", "Percebo.", "Compreendo.", "Muito prazer.", "Obrigada.", "Ótimo.",
          "Lamento imenso.", "Ah, certo."]
PONTE_MODELOS = [m.strip() for m in _env("VOZ_PONTE_MODELOS", "gemini-3.5-flash-lite,gemini-3.1-flash-lite-preview").split(",") if m.strip()]
PONTE_TIMEOUT_S = float(_env("VOZ_PONTE_TIMEOUT_S", "0.9"))
NOTA_PONTE = ("[Nota da central: antes da tua resposta a pessoa já ouviu uma palavra curta de ligação dita por ti "
              "(como «Certo.» ou «Percebo.»). Começa direto no conteúdo, sem palavra de ligação; a tua 1.ª frase "
              "tem no máximo 10 palavras.]")
_FECHO = re.compile(r"\b(obrigad[oa]|adeus|tchau|at[eé] logo|s[oó] isso|mais nada|[eé] tudo|bom dia|boa tarde|boa noite|ol[aá])\b", re.I)
_QUEIXA = re.compile(r"problema|reclama|queix|atras|n[aã]o chegou|errad|fri[oa]|estragad|falt|mal |cancel|devolv|cobra", re.I)
_SIM = re.compile(r"^\s*(sim|pode|ok|okay|est[aá] bem|exato|isso|certo|perfeito|pode ser)\b", re.I)


def ponte_regra(texto: str, ultima: str) -> str:
    if _FECHO.search(texto) and len(texto) < 60:
        return ""
    if _QUEIXA.search(texto):
        p = "Compreendo."
    elif _SIM.match(texto):
        p = "Muito bem."
    else:
        p = "Percebo." if ultima != "Percebo." else "Certo."
    return p if p != ultima else ("Certo." if p != "Certo." else "Ah, certo.")


async def escolher_ponte(texto: str, antes: str, ultima: str) -> str:
    """Devolve a palavra-ponte (ou "" para não dizer nada). Nunca demora mais que PONTE_TIMEOUT_S."""
    if not _env("GEMINI_TTS_KEY") or not PONTE_MODELOS:
        return ponte_regra(texto, ultima)
    lista = " ".join(f"{i + 1} {p}" for i, p in enumerate(PONTES))
    pedido = (f"Ao telefone, a assistente da Bora disse: «{antes[-300:]}»\nA pessoa respondeu: «{texto[:400]}»\n"
              f"Escolhe a palavra curta que uma rececionista diz logo, antes de responder a sério: {lista}; 0 nenhuma.\n"
              "5 só se a pessoa acabou de dizer o nome dela. 6 quando a pessoa deu um dado que lhe pediram (e-mail, "
              "número, confirmação). 4 ou 8 para queixa ou problema. 2 ou 7 quando a pessoa diz que sim ou concorda. "
              "1, 3 ou 9 para perguntas e pedidos. 0 se a pessoa se despede, só cumprimenta, ou não se percebe. "
              f"Não escolhas «{ultima}». Responde só o número.")
    try:
        async with httpx.AsyncClient(timeout=PONTE_TIMEOUT_S) as c:
            r = await asyncio.wait_for(c.post(
                f"https://generativelanguage.googleapis.com/v1beta/models/{PONTE_MODELOS[0]}:generateContent",
                headers={"x-goog-api-key": _env("GEMINI_TTS_KEY")},
                json={"contents": [{"parts": [{"text": pedido}]}],
                      "generationConfig": {"maxOutputTokens": 32, "temperature": 0,
                                           "thinkingConfig": {"thinkingLevel": "minimal"}}}), PONTE_TIMEOUT_S)
        if r.status_code != 200:
            if r.status_code in (400, 404):  # modelo não existe para esta chave: passa ao seguinte
                PONTE_MODELOS.append(PONTE_MODELOS.pop(0))
            raise RuntimeError(f"ponte {r.status_code}")
        cand = (r.json().get("candidates") or [{}])[0]
        resp = "".join(pt.get("text", "") for pt in (cand.get("content") or {}).get("parts", []))
        if not resp:
            raise RuntimeError(f"ponte sem texto ({cand.get('finishReason')})")
        m = re.search(r"\d", resp)
        n = int(m.group()) if m else -1
        if n == 0:
            return ""
        if 1 <= n <= len(PONTES) and PONTES[n - 1] != ultima:
            return PONTES[n - 1]
    except Exception as e:  # noqa: BLE001 — sem Gemini a tempo, a regra escolhe
        LOG.info("ponte por regra (%s)", str(e)[:80] or type(e).__name__)
    return ponte_regra(texto, ultima)


def frases(texto: str) -> list[str]:
    return [p for p in re.split(r"(?<=[.!?])\s+", texto.strip()) if p]


async def falar(ch: "Chamada", texto: str, voz: str) -> tuple[bool, str]:
    """Fala frase a frase: a 1.ª começa logo e a seguinte prepara-se enquanto a outra toca.
    Devolve (interrompido, o que a pessoa chegou a ouvir)."""
    partes = frases(texto) or [texto]
    dito: list[str] = []
    ch.voz_seguida, ch.recente = 0, []
    proxima = asyncio.create_task(falar_pcm(partes[0], voz))
    for i, frase in enumerate(partes):
        try:
            pcm = await proxima
        except Exception as e:  # noqa: BLE001 — uma frase sem voz não derruba a chamada
            LOG.warning("frase sem voz: %s", e)
            pcm = b""
        if i + 1 < len(partes):
            proxima = asyncio.create_task(falar_pcm(partes[i + 1], voz))
        if pcm and await ch.tocar(pcm):
            if i + 1 < len(partes):
                proxima.cancel()
            dito.append(frase + " [interrompido aqui]")
            return True, " ".join(dito)
        dito.append(frase)
    return False, " ".join(dito)


def resto(resposta: str, dito: str) -> str:
    """O que ficou por dizer de uma resposta cortada (a partir da frase interrompida, inclusive)."""
    cortada = "[interrompido aqui]" in dito
    ditas = frases(dito.replace(" [interrompido aqui]", ""))
    n = max(0, len(ditas) - (1 if cortada else 0))
    return " ".join(frases(resposta)[n:])


FIM_FRASE = re.compile(r"[.!?…](?=\s)")


async def cerebro_stream(dados: dict, fila: asyncio.Queue) -> dict:
    """Lê o NDJSON do voz-cerebro (op responder_stream) e mete cada frase completa na fila assim que
    chega. Devolve a linha final ("fim") com a resposta inteira e as mensagens para a conversa."""
    buf, fim, enviou = "", {}, False

    async def soltar(tudo: bool):
        nonlocal buf, enviou
        while True:
            m = FIM_FRASE.search(buf)
            if not m:
                break
            frase, buf = buf[:m.end()].strip(), buf[m.end():]
            if frase:
                await fila.put(frase)
                enviou = True
        if tudo and buf.strip():
            await fila.put(buf.strip())
            enviou = True
            buf = ""

    try:
        async with httpx.AsyncClient(timeout=httpx.Timeout(60, read=45)) as c:
            async with c.stream("POST", f"{FN}/voz-cerebro", headers={"x-voz-token": _env("VOZ_SENHA")},
                                json={"op": "responder_stream", "dados": dados}) as r:
                async for linha in r.aiter_lines():
                    if not linha.strip():
                        continue
                    try:
                        o = json.loads(linha)
                    except ValueError:
                        continue
                    t = o.get("t")
                    if t == "texto":
                        buf += o.get("v", "")
                        await soltar(False)
                    elif t == "pausa":
                        await soltar(True)
                    elif t == "fim":
                        fim = o
                    elif t == "erro":
                        LOG.warning("cérebro (stream): %s", o.get("v"))
        await soltar(True)
    except Exception as e:  # noqa: BLE001 — rede/servidor: a pessoa ouve uma desculpa, a chamada segue
        LOG.warning("cérebro falhou: %s", e)
    if not enviou:
        desculpa = "Peço desculpa, não percebi bem. Pode repetir, por favor?"
        await fila.put(desculpa)
        fim = fim or {"texto": desculpa}
    await fila.put(None)
    return fim


# 27/11/2026 (Danilo: "a Gemini fala percebo, depois o Claude fala percebo de novo"): o Opus às vezes começa
# com uma palavra de ligação mesmo depois da ponte. Se a ponte já tocou, essa palavra sai da 1.ª frase dele
# ("Compreendo, quer retirar…" -> "Quer retirar…"); se a frase era só isso ("Certo."), não se diz.
LIGACAO = re.compile(r"^\s*(certo|percebo|compreendo|entendo|obrigad[ao]|muito bem|[óo]timo|claro|ah,? certo|"
                     r"muito prazer|com certeza|perfeito|est[áa] bem)\s*[,.!…]+\s*", re.I)


def sem_ligacao(frase: str) -> str:
    resto = LIGACAO.sub("", frase, count=1)
    resto = LIGACAO.sub("", resto, count=1)      # "Certo, compreendo, …"
    if re.fullmatch(r"(senhora?|dona|sr\.?|sra\.?)\s+[\wÀ-ÿ'-]+(\s+[\wÀ-ÿ'-]+)?\s*[.!]?\s*", resto, re.I):
        return ""                                # "Obrigada, senhora Maria." -> já disse "Obrigada."
    return (resto[:1].upper() + resto[1:]) if resto else ""


async def pipeline_voz(fila_txt: asyncio.Queue, fila_audio: asyncio.Queue, voz: str,
                       t_ponte: "asyncio.Task | None" = None):
    """Transforma cada frase em som logo que chega (a seguinte prepara-se enquanto a anterior toca)."""
    primeira = True
    while True:
        frase = await fila_txt.get()
        if frase is None:
            await fila_audio.put(None)
            return
        if primeira and t_ponte is not None:
            try:
                ponte = await t_ponte
            except Exception:  # noqa: BLE001
                ponte = ""
            if ponte:
                frase = sem_ligacao(frase)
                if not frase.strip():
                    continue                        # era só "Certo.": a ponte já o disse
        primeira = False
        # Com o Cloud TTS ligado a frase faz-se inteira (≈0,3-0,6 s) com a voz principal; o fluxo da Gemini
        # só se usa quando ela é a voz em serviço.
        if em_cache(voz, frase) is not None or motor_da_voz() != "gemini":
            try:
                pcm = await falar_pcm(frase, voz)
            except Exception as e:  # noqa: BLE001 — uma frase sem voz não derruba a chamada
                LOG.warning("frase sem voz: %s", e)
                pcm = b""
            await fila_audio.put((frase, pcm))
            continue
        # Voz em fluxo: começa já a fazer o som desta frase e passa logo à seguinte (que também começa).
        pedacos: asyncio.Queue = asyncio.Queue()
        tarefa = asyncio.create_task(falar_fluxo(frase, voz, pedacos))
        EM_FUNDO.add(tarefa)
        tarefa.add_done_callback(EM_FUNDO.discard)
        await fila_audio.put((frase, pedacos))


async def tocar_fila(ch: "Chamada", fila_audio: asyncio.Queue) -> tuple[bool, str, float]:
    """Toca as frases pela ordem. Devolve (interrompido, o que a pessoa ouviu, hora da 1.ª voz)."""
    dito: list[str] = []
    t_primeira = 0.0
    ch.voz_seguida, ch.recente = 0, []
    while True:
        item = await fila_audio.get()
        if item is None:
            return False, " ".join(dito), t_primeira
        frase, som = item
        if isinstance(som, asyncio.Queue):    # voz em fluxo: toca cada pedaço mal chega
            tocou = False
            while (pedaco := await som.get()) is not None:
                if not pedaco:
                    continue
                if not t_primeira:
                    t_primeira = time.monotonic()
                tocou = True
                if await ch.tocar(pedaco):
                    dito.append(frase + " [interrompido aqui]")
                    return True, " ".join(dito), t_primeira
            if tocou:
                dito.append(frase)
            continue
        if not som:
            continue
        if not t_primeira:
            t_primeira = time.monotonic()
        if await ch.tocar(som):
            dito.append(frase + " [interrompido aqui]")
            return True, " ".join(dito), t_primeira
        dito.append(frase)


class Chamada:
    def __init__(self, leitor: asyncio.StreamReader, escritor: asyncio.StreamWriter):
        self.r, self.w = leitor, escritor
        self.t0 = time.monotonic()         # a chamada chegou à central (para medir a 1.ª voz)
        self.audio_entrada: asyncio.Queue[bytes] = asyncio.Queue()
        self.gravacao = bytearray()        # linha do tempo da chamada (quem fala, por ordem)
        self.aberta = True
        self.uuid = ""
        self.pre_fala = bytearray()        # o que a pessoa já disse quando interrompeu o atendente
        self.voz_seguida = 0               # contagem de voz por cima, contínua entre frases da mesma fala
        self.recente: list[bytes] = []

    async def ler(self):
        try:
            while self.aberta:
                cab = await self.r.readexactly(3)
                tipo, n = cab[0], struct.unpack(">H", cab[1:])[0]
                corpo = await self.r.readexactly(n) if n else b""
                if tipo == T_AUDIO:
                    await self.audio_entrada.put(corpo)
                elif tipo == T_UUID:
                    self.uuid = str(uuid.UUID(bytes=corpo))
                elif tipo in (T_FIM, T_ERRO):
                    break
        except (asyncio.IncompleteReadError, ConnectionError):
            pass
        self.aberta = False
        await self.audio_entrada.put(b"")

    async def tocar(self, pcm: bytes, interrompivel: bool = True) -> bool:
        """Manda áudio ao Asterisk ao ritmo real (20 ms por pacote) e grava-o na linha do tempo.
        Barge-in: se a pessoa falar por cima (INTERROMPER_MS de voz), o atendente cala-se logo e o que
        ela já disse fica em pre_fala para a frase seguinte. Devolve True se foi interrompido."""
        vad = webrtcvad.Vad(3)
        for i in range(0, len(pcm), PACOTE):
            if not self.aberta:
                return False
            bloco = pcm[i:i + PACOTE].ljust(PACOTE, b"\x00")
            self.w.write(bytes([T_AUDIO]) + struct.pack(">H", len(bloco)) + bloco)
            await self.w.drain()
            self.gravacao.extend(bloco)
            await asyncio.sleep(0.02)
            while not self.audio_entrada.empty():
                pac = self.audio_entrada.get_nowait()
                if not pac:                       # a chamada acabou: devolve o aviso à fila
                    await self.audio_entrada.put(b"")
                    return False
                self.recente = (self.recente + [pac])[-40:]
                fala = len(pac) == PACOTE and rms(pac) >= ENERGIA_INTERROMPER and vad.is_speech(pac, TAXA)
                self.voz_seguida = self.voz_seguida + 1 if fala else max(0, self.voz_seguida - 2)
                if interrompivel and self.voz_seguida * 20 >= INTERROMPER_MS:
                    LOG.info("interrompido pela pessoa (rms %.0f)", rms(pac))
                    self.pre_fala = bytearray(b"".join(self.recente))
                    self.voz_seguida, self.recente = 0, []
                    return True
        return False

    async def ouvir_frase(self, limite_s: float) -> bytes | None:
        """Junta pacotes até haver fala seguida de SILENCIO_FIM_MS de pausa. None = silêncio total."""
        vad = webrtcvad.Vad(2)
        fala, ouviu, pausa_ms = bytearray(self.pre_fala), bool(self.pre_fala), 0
        self.gravacao.extend(self.pre_fala)
        self.pre_fala = bytearray()
        fim = time.monotonic() + limite_s
        while self.aberta:
            try:
                pac = await asyncio.wait_for(self.audio_entrada.get(), timeout=max(0.1, fim - time.monotonic()))
            except asyncio.TimeoutError:
                return bytes(fala) if ouviu else None
            if not pac:
                return bytes(fala) if ouviu else None
            self.gravacao.extend(pac)
            e_fala = len(pac) == PACOTE and vad.is_speech(pac, TAXA)
            if e_fala:
                ouviu, pausa_ms = True, 0
                fala.extend(pac)
            elif ouviu:
                fala.extend(pac)
                pausa_ms += 20
                if pausa_ms >= SILENCIO_FIM_MS:
                    return bytes(fala)
            if not ouviu and time.monotonic() >= fim:
                return None
        return bytes(fala) if ouviu else None

    def desligar(self):
        if self.aberta:
            try:
                self.w.write(bytes([T_FIM, 0, 0]))
            except Exception:
                pass
        self.aberta = False


def chamador_de(uid: str) -> str:
    """O dialplan escreve o número de quem liga em /var/voz/<uuid> antes de ligar à central."""
    try:
        with open(os.path.join(PASTA_CHAMADORES, uid)) as f:
            return f.read().strip()
    except OSError:
        return ""


async def atender(leitor: asyncio.StreamReader, escritor: asyncio.StreamWriter):
    ch = Chamada(leitor, escritor)
    tarefa_ler = asyncio.create_task(ch.ler())
    saida = None
    try:
        await asyncio.sleep(0.2)  # dá tempo ao pacote UUID
        uid = ch.uuid or str(uuid.uuid4())
        telefone = chamador_de(uid)
        # Chamada de SAÍDA (o dialplan saida-bora escreve "saida:<id da fila>:<número>").
        if telefone.startswith("saida:"):
            _, sid, num = (telefone.split(":", 2) + ["", ""])[:3]
            saida, telefone = {"id": sid}, num
        cfg = await edge("voz-ferramentas", "config", {})
        defs = cfg.get("definicoes", {})
        voz = defs.get("voz_voz") or "pt-PT-RaquelNeural"
        if saida is None and defs.get("voz_atendente_ativo") is not True:
            await ch.tocar(await falar_pcm(MSG_DESLIGADO, voz))
            return
        if linhas.locked():
            if saida is None:
                await ch.tocar(await falar_pcm(MSG_OCUPADO, voz))
            else:
                await edge("voz-ferramentas", "saida_estado", {"id": saida["id"], "estado": "falhou",
                                                               "erro": "linha ocupada quando atenderam"})
            return
        async with linhas:
            await conversa(ch, uid, telefone, cfg, voz, defs, saida)
    except Exception:
        LOG.exception("chamada falhou")
    finally:
        ch.desligar()
        tarefa_ler.cancel()
        try:
            escritor.close()
        except Exception:
            pass


async def conversa(ch: Chamada, uid: str, telefone: str, cfg: dict, voz: str, defs: dict, saida: dict | None = None):
    # Enquanto a saudação toca, o cérebro põe o prompt na cache do Claude: a 1.ª resposta sai mais cedo.
    asyncio.create_task(edge("voz-cerebro", "aquecer", {}, timeout=20))
    pedido_abrir = {"telefone": telefone, "sip_call_id": uid, "motor": cfg.get("motor")}
    if saida:
        pedido_abrir["saida_id"] = saida["id"]
    # 07/12/2026: a chamada regista-se no servidor ENQUANTO a 1.ª frase já toca (antes esperava ~1 s calada).
    t_abrir = asyncio.create_task(edge("voz-ferramentas", "abrir", pedido_abrir))
    saudacao = defs.get("voz_saudacao") or SAUDACAO
    nota_saida = ""
    t_inicio = time.monotonic()
    if saida:
        # Numa chamada de saída a Bora fala primeiro: sem voz não há chamada (fica registado, não fica pendurada).
        # 1.ª frase fixa (já em cache) toca logo; o resto (aviso de gravação + motivo) prepara-se enquanto toca.
        try:
            pcm_abertura = await falar_pcm(SAIDA_ABERTURA_1, voz)
        except Exception as e:  # noqa: BLE001
            ab = await t_abrir
            cid = ab.get("chamada_id")
            LOG.warning("saída %s sem voz para a abertura: %s", saida["id"], e)
            await edge("voz-ferramentas", "fechar", {"chamada_id": cid, "estado": "erro", "custo_usd": 0,
                                                     "resumo": "Chamada de saída atendida mas sem voz (TTS falhou).",
                                                     "etiquetas": ["sem_voz"]})
            await edge("voz-ferramentas", "saida_estado", {"id": saida["id"], "estado": "falhou",
                                                           "erro": f"sem voz: {e}"[:300], "chamada_id": cid})
            return
        LOG.info("saída %s: 1.ª voz da abertura pronta %d ms depois de a chamada chegar à central (motor %s)",
                 saida["id"], int((time.monotonic() - ch.t0) * 1000), MOTOR_CHAMADA.get())
        a_tocar = asyncio.create_task(ch.tocar(pcm_abertura, interrompivel=False))
        ab = await t_abrir
        info = ab.get("saida") or {}
        motivo = (info.get("motivo") or "Temos um assunto da Bora para tratar consigo.").strip()
        saudacao = SAIDA_ABERTURA.format(motivo=motivo)
        alvo = f"{info.get('papel') or 'contacto'} {info.get('nome') or ''}".strip()
        nota_saida = NOTA_SAIDA.format(quem=alvo, motivo=motivo, abertura=saudacao)
        LOG.info("chamada de saída %s atendida (%s)", saida["id"], alvo)
        resto_ab = frases(saudacao[len(SAIDA_ABERTURA_1):].strip())
        seguinte = asyncio.create_task(falar_pcm(resto_ab[0], voz)) if resto_ab else None
        await a_tocar
        if seguinte is not None:
            try:
                await ch.tocar(await seguinte, interrompivel=False)       # "A chamada é gravada."
            except Exception as e:  # noqa: BLE001
                LOG.warning("abertura: frase sem voz: %s", e)
            if len(resto_ab) > 1:
                await falar(ch, " ".join(resto_ab[1:]), voz)             # o motivo (pode ser interrompido)
    else:
        pcm_saudacao = await falar_pcm(saudacao, voz)
        LOG.info("entrada: saudação pronta %d ms depois de a chamada chegar à central (motor %s)",
                 int((time.monotonic() - ch.t0) * 1000), MOTOR_CHAMADA.get())
        await ch.tocar(pcm_saudacao)
        ab = await t_abrir
    cid, quem, pedidos = ab.get("chamada_id"), ab.get("quem", {}), ab.get("pedidos", [])
    await edge("voz-ferramentas", "fala", {"chamada_id": cid, "quem": "atendente", "texto": saudacao, "ms": 0})

    mensagens, falas = [], [{"quem": "atendente", "texto": saudacao}]
    custo, escalado, consentiu, primeira_ms = 0.0, False, True, None
    interrompido, ouviu_so, pendente = False, "", ""
    ultima_ponte, disse_antes, texto_pendente = "", saudacao, ""
    max_s = float(defs.get("voz_duracao_max_min") or 15) * 60
    while ch.aberta and time.monotonic() - t_inicio < max_s:
        pcm = await ch.ouvir_frase(SILENCIO_MUDO_S)
        if not ch.aberta:
            break
        t_fala = time.monotonic()
        if pcm is None:
            texto = "[a pessoa não disse nada durante 8 segundos]"
        else:
            texto = await ouvir_texto(pcm)
            if not texto:
                # Ruído ou eco: não vai ao cérebro. Se tinha cortado o atendente a meio, ele continua.
                if interrompido and pendente:
                    LOG.info("interrupção falsa: continua a resposta")
                    interrompido, dito = await falar(ch, pendente, voz)
                    ouviu_so = (ouviu_so.replace(" [interrompido aqui]", "") + " " + dito).strip()
                    pendente = resto(pendente, dito) if interrompido else ""
                    if not interrompido:
                        interrompido, ouviu_so = False, ""
                continue
            if HESITACAO.match(texto):
                LOG.info("hesitação, continua a ouvir: %r", texto)
                texto_pendente = f"{texto_pendente} {texto}".strip()
                continue
        if texto_pendente:                     # a pessoa falou por cima da ponte: junta as duas partes
            texto, texto_pendente = f"{texto_pendente} {texto}", ""
        if NAO_GRAVAR.search(texto):
            consentiu = False
        falas.append({"quem": "cliente", "texto": texto})
        asyncio.create_task(edge("voz-ferramentas", "fala", {"chamada_id": cid, "quem": "cliente", "texto": texto,
                                                             "ms": int((t_fala - t_inicio) * 1000)}))
        # Palavra-ponte: só quando a pessoa disse alguma coisa e o som já está em cache (tocar sem esperar).
        t_ponte = (asyncio.create_task(escolher_ponte(texto, disse_antes, ultima_ponte))
                   if pcm is not None else None)
        # Se a pessoa cortou o atendente, o cérebro sabe até onde ela ouviu (não repete tudo).
        para_cerebro = (f"[A pessoa interrompeu-te; só chegou a ouvir: «{ouviu_so}»] {texto}"
                        if interrompido else texto)
        if t_ponte:
            para_cerebro = f"{para_cerebro}\n{NOTA_PONTE}"
        if nota_saida and not mensagens:       # 1.ª fala da pessoa numa chamada de saída: o cérebro sabe porquê
            para_cerebro = f"{nota_saida}\n{para_cerebro}"
        mensagens.append({"role": "user", "content": para_cerebro})
        # O cérebro responde em stream: cada frase completa vai logo para a voz e é dita enquanto
        # ele ainda escreve a seguinte (ou corre uma ferramenta). Sem frases de espera fixas.
        fila_txt: asyncio.Queue = asyncio.Queue()
        fila_audio: asyncio.Queue = asyncio.Queue(maxsize=3)
        t_cerebro = asyncio.create_task(cerebro_stream({
            "chamada_id": cid, "telefone": telefone, "quem": quem, "pedidos": pedidos,
            "mensagens": mensagens, "custo_acumulado_usd": custo}, fila_txt))
        t_voz = asyncio.create_task(pipeline_voz(fila_txt, fila_audio, voz, t_ponte))
        ponte, t_ponte_som = (await t_ponte) if t_ponte else "", 0.0
        som_ponte = em_cache(voz, ponte) if ponte else None
        if ponte and not som_ponte:
            ponte = ""                        # sem som em cache não se espera pela voz: segue sem ponte
        if ponte:
            ultima_ponte, t_ponte_som = ponte, time.monotonic()
            LOG.info("ponte %r %d ms depois de a pessoa acabar", ponte, int((t_ponte_som - t_fala) * 1000))
            if await ch.tocar(som_ponte):     # a pessoa falou por cima da ponte: cala-se e volta a ouvir
                t_cerebro.cancel(); t_voz.cancel()
                mensagens.pop()
                falas.pop()                   # a fala da pessoa volta junta com o resto, na volta seguinte
                texto_pendente = texto
                interrompido, ouviu_so, pendente = False, "", ""
                continue
        interrompido, ouviu_so, t_primeira = await tocar_fila(ch, fila_audio)
        t_conteudo = t_primeira
        if ponte:
            ouviu_so = f"{ponte} {ouviu_so}".strip()
            t_primeira = t_ponte_som
        if not t_voz.done():
            t_voz.cancel()
        r = await t_cerebro
        if primeira_ms is None and pcm is not None and t_primeira:
            primeira_ms = int((t_primeira - t_fala) * 1000)
        resposta = re.sub(r"\s+", " ", r.get("texto") or "").strip() or "Peço desculpa, pode repetir?"
        custo += float(r.get("custo_usd") or 0)
        escalado = escalado or bool(r.get("escalado"))
        mensagens.extend(r.get("novas_mensagens") or [{"role": "assistant", "content": resposta}])
        pendente = resto(resposta, ouviu_so.removeprefix(ponte).strip()) if interrompido else ""
        dito_total = ouviu_so or f"{ponte} {resposta}".strip()   # o que tocou mesmo (sem a palavra repetida)
        disse_antes = dito_total
        falas.append({"quem": "atendente", "texto": dito_total})
        asyncio.create_task(edge("voz-ferramentas", "fala", {"chamada_id": cid, "quem": "atendente",
                                                             "texto": dito_total,
                                                             "ms": int((time.monotonic() - t_inicio) * 1000)}))
        LOG.info("volta: 1.ª voz %s ms, resposta do Opus %s ms depois de a pessoa acabar",
                 int((t_primeira - t_fala) * 1000) if t_primeira else "-",
                 int((t_conteudo - t_fala) * 1000) if t_conteudo else "-")
        if r.get("terminar") and not interrompido:
            break

    ch.desligar()
    # Áudio (só com consentimento), resumo e fecho — mesmo que a pessoa tenha desligado.
    caminho = None
    if consentiu and ch.gravacao:
        up = await edge("voz-ferramentas", "audio_upload", {"chamada_id": cid, "ext": "wav"})
        if up.get("url"):
            buf = io.BytesIO()
            with wave.open(buf, "wb") as w:
                w.setnchannels(1); w.setsampwidth(2); w.setframerate(TAXA); w.writeframes(bytes(ch.gravacao))
            async with httpx.AsyncClient(timeout=60) as c:
                pr = await c.put(up["url"], content=buf.getvalue(), headers={"Content-Type": "audio/wav"})
                if pr.status_code < 300:
                    caminho = up["caminho"]
    rs = await edge("voz-cerebro", "resumir", {"falas": falas, "escalado": escalado})
    custo += float(rs.get("custo_usd") or 0)
    await edge("voz-ferramentas", "fechar", {
        "chamada_id": cid, "estado": rs.get("estado") or ("escalado" if escalado else "resolvido"),
        "resumo": rs.get("resumo"), "etiquetas": rs.get("etiquetas") or [], "custo_usd": round(custo, 5),
        "audio_path": caminho, "primeira_palavra_ms": primeira_ms, "gravacao_consentida": consentiu})
    LOG.info("chamada %s fechada: %.4f USD, escalado=%s", cid, custo, escalado)
    if saida:
        await edge("voz-ferramentas", "saida_estado", {"id": saida["id"], "estado": "concluida", "chamada_id": cid})
    # 27/11/2026 ("tem que aprender com os erros"): o Opus revê a chamada e escreve lições para as próximas.
    # Corre em fundo: a linha fica livre para a chamada seguinte.
    if cid:
        tarefa = asyncio.create_task(aprender(cid))
        EM_FUNDO.add(tarefa)
        tarefa.add_done_callback(EM_FUNDO.discard)


EM_FUNDO: set = set()


async def aprender(cid: str):
    try:
        r = await edge("voz-cerebro", "aprender", {"chamada_id": cid}, timeout=200)
        LOG.info("aprender %s: nota %s, lições novas %s, reforçadas %s", cid, r.get("nota"),
                 r.get("licoes_novas"), r.get("licoes_reforcadas") or r.get("erro"))
    except Exception as e:  # noqa: BLE001
        LOG.warning("aprender %s falhou: %s", cid, e)


# ─── Chamadas de SAÍDA (07/12/2026) ──────────────────────────────────────────────────────────────────────
# A fila vive na base (voz_chamadas_saida, porta voz_ligar). A central vê-a de SAIDA_PAUSA_S em SAIDA_PAUSA_S
# segundos (só com a linha livre e com a linha de saída configurada no Asterisk) e pede ao Asterisk, pela AMI
# em 127.0.0.1, para ligar. Quando a pessoa atende, o canal entra no dialplan saida-bora e volta à central
# por AudioSocket como uma chamada normal, mas é a central que fala primeiro.
def saida_ligada() -> bool:
    return os.path.exists(os.path.join(PASTA_CHAMADORES, ".saida-ligada"))


async def ami_originate(canal: str, variaveis: dict, contexto: str = "saida-bora", exten: str = "s",
                        tocar_s: int = SAIDA_TOCAR_S) -> tuple[bool, str]:
    """Pede ao Asterisk para ligar (Originate assíncrono) e espera pela resposta da rede.
    Devolve (atendeu, motivo). Reason do Asterisk: 4 atendeu, 5 ocupado, 3 sem resposta, 8 congestão, 1 desligou."""
    r, w = await asyncio.wait_for(asyncio.open_connection("127.0.0.1", AMI_PORTA), 5)
    aid = uuid.uuid4().hex[:12]

    def acao(**campos):
        w.write(("".join(f"{k}: {v}\r\n" for k, v in campos.items()) + "\r\n").encode())

    async def bloco(limite: float) -> dict:
        d = {}
        while True:
            linha = (await asyncio.wait_for(r.readline(), limite)).decode(errors="replace").strip()
            if not linha:
                if d:
                    return d
                continue
            if ":" in linha:
                k, v = linha.split(":", 1)
                d[k.strip()] = v.strip()
    try:
        await asyncio.wait_for(r.readline(), 5)                     # "Asterisk Call Manager/..."
        acao(Action="Login", Username="central", Secret=_env("VOZ_SENHA"), Events="call")
        await w.drain()
        resp = await bloco(5)
        if resp.get("Response") != "Success":
            return False, f"AMI recusou o login: {resp.get('Message', '')}"
        vars_txt = ",".join(f"{k}={v}" for k, v in variaveis.items())
        acao(Action="Originate", ActionID=aid, Channel=canal, Context=contexto, Exten=exten, Priority="1",
             Timeout=str(tocar_s * 1000), CallerID=SAIDA_CALLERID, Variable=vars_txt, Async="true")
        await w.drain()
        fim = time.monotonic() + tocar_s + 20
        while time.monotonic() < fim:
            ev = await bloco(max(1.0, fim - time.monotonic()))
            if ev.get("ActionID") != aid:
                continue
            if ev.get("Response") == "Error":
                return False, f"Originate recusado: {ev.get('Message', '')}"
            if ev.get("Event") == "OriginateResponse":
                if ev.get("Response") == "Success":
                    return True, "atendeu"
                motivos = {"1": "desligou", "3": "sem resposta", "5": "ocupado", "8": "congestionado/recusado pela rede"}
                return False, motivos.get(ev.get("Reason", ""), f"falhou (Reason {ev.get('Reason')})")
        return False, "sem resposta do Asterisk"
    except asyncio.TimeoutError:
        return False, "sem resposta do Asterisk (tempo)"
    finally:
        try:
            acao(Action="Logoff")
            await w.drain()
            w.close()
        except Exception:  # noqa: BLE001
            pass


async def ligar_para(ch_saida: dict):
    """Liga a uma chamada da fila. O resto (conversa, gravação, fecho) acontece no atender()."""
    sid, num = ch_saida["id"], re.sub(r"\D", "", str(ch_saida.get("numero") or ""))
    LOG.info("a ligar (saída %s) para %s…%s: %s", sid, num[:3], num[-3:], (ch_saida.get("motivo") or "")[:80])
    try:
        atendeu, motivo = await ami_originate(f"PJSIP/{num}@zadarma-saida", {"SAIDA_ID": sid, "SAIDA_NUM": num})
    except Exception as e:  # noqa: BLE001
        atendeu, motivo = False, f"erro: {e!r}"[:200]
    if not atendeu:
        estado = "sem_resposta" if motivo in ("sem resposta", "ocupado", "desligou") else "falhou"
        LOG.info("saída %s não atendida: %s", sid, motivo)
        await edge("voz-ferramentas", "saida_estado", {"id": sid, "estado": estado, "erro": motivo})


async def vigia_saida():
    """Vê a fila de saída. Uma chamada de cada vez e só com a linha livre (a VPS tem 1 CPU)."""
    avisou = False
    while True:
        await asyncio.sleep(SAIDA_PAUSA_S)
        if not saida_ligada():
            if not avisou:
                LOG.info("chamadas de saída: linha de saída da Zadarma por configurar (segredos/zadarma); só atendo")
                avisou = True
            continue
        avisou = False
        if linhas.locked():
            continue
        try:
            r = await edge("voz-ferramentas", "saida_proxima", {})
            if r.get("chamada"):
                await ligar_para(r["chamada"])
                await asyncio.sleep(5)   # deixa a chamada atendida chegar à central antes de ver a fila outra vez
        except Exception as e:  # noqa: BLE001
            LOG.warning("vigia de saída: %s", e)


async def vigia_diario():
    """Uma vez por dia: apaga áudios com mais de 90 dias (a Edge faz o trabalho)."""
    while True:
        r = await edge("voz-ferramentas", "limpar_audios", {})
        LOG.info("limpeza de áudios: %s", json.dumps(r)[:200])
        await asyncio.sleep(24 * 3600)


async def aquecer_frases():
    """Deixa em cache as frases curtas que se repetem (a voz da Microsoft falha ao acaso)."""
    voz, frases = "pt-PT-RaquelNeural", [MSG_OCUPADO, MSG_DESLIGADO, "Peço desculpa, não percebi bem. Pode repetir, por favor?"]
    try:
        defs = (await edge("voz-ferramentas", "config", {})).get("definicoes", {})
        voz = defs.get("voz_voz") or voz
        if defs.get("voz_saudacao"):
            frases.insert(0, defs["voz_saudacao"])
    except Exception as e:  # noqa: BLE001
        LOG.warning("sem definições para aquecer: %s", e)
    frases.insert(0, SAUDACAO)
    frases[1:1] = [SAIDA_ABERTURA_1, "A chamada é gravada."]   # abertura das chamadas de saída (07/12/2026)
    frases.extend(PONTES)
    for f in frases:
        try:
            await falar_pcm(f, voz)
        except Exception as e:  # noqa: BLE001
            LOG.warning("sem cache de %r: %s", f[:30], e)
    LOG.info("frases fixas em cache")


async def principal():
    # Só local: o Asterisk está na mesma máquina; ninguém de fora fala com a central.
    servidor = await asyncio.start_server(atender, _env("VOZ_ESCUTA", "127.0.0.1"), PORTA)
    LOG.info("central à escuta em %s", PORTA)
    asyncio.create_task(vigia_diario())
    asyncio.create_task(aquecer_frases())
    asyncio.create_task(vigia_saida())
    async with servidor:
        await servidor.serve_forever()


if __name__ == "__main__":
    asyncio.run(principal())

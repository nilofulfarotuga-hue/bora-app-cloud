#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Vozes do Bora com o Gemini TTS (missão sons-bora-2026-12-05, bloco B9).

Gera 3 takes de "Bora!" e 3 de "Já está!" (voz de mulher, enérgica, a sorrir,
sotaque de Portugal) em WAV 44,1 kHz mono, nesta pasta.

A chave NUNCA fica no repo: lê-se da variável de ambiente GEMINI_API_KEY.

    GEMINI_API_KEY=... python gerar_vozes_gemini.py

Opcional: GEMINI_TTS_MODEL (por omissão gemini-2.5-flash-preview-tts) e
GEMINI_TTS_VOZES (três vozes separadas por vírgula; por omissão Kore,Aoede,Leda).
Precisa do ffmpeg no PATH (passa de 24 kHz para 44,1 kHz).

ESTADO: escrito na nuvem a 05/12/2026 e NÃO corrido (a sessão não tinha a
chave do Gemini). Quem correr confirma o nome do modelo na documentação do
Gemini antes: os nomes dos modelos de voz mudam.
"""
from __future__ import annotations

import base64
import json
import os
import re
import subprocess
import sys
import urllib.request
from pathlib import Path

AQUI = Path(__file__).resolve().parent
MODELO = os.environ.get("GEMINI_TTS_MODEL", "gemini-2.5-flash-preview-tts")
VOZES = [v.strip() for v in os.environ.get("GEMINI_TTS_VOZES", "Kore,Aoede,Leda").split(",") if v.strip()]

FALAS = {
    "bora": "Bora!",
    "ja_esta": "Já está!",
}
ESTILO = (
    "Diz em português de Portugal (sotaque de Lisboa), com voz de mulher jovem, "
    "enérgica, alegre e a sorrir, curta e clara, como num anúncio: "
)


def pedir(chave: str, texto: str, voz: str) -> tuple[bytes, int]:
    """Devolve o áudio PCM 16 bit mono e a taxa de amostragem."""
    url = f"https://generativelanguage.googleapis.com/v1beta/models/{MODELO}:generateContent"
    corpo = {
        "contents": [{"parts": [{"text": ESTILO + texto}]}],
        "generationConfig": {
            "responseModalities": ["AUDIO"],
            "speechConfig": {"voiceConfig": {"prebuiltVoiceConfig": {"voiceName": voz}}},
        },
    }
    pedido = urllib.request.Request(
        url,
        data=json.dumps(corpo).encode("utf-8"),
        headers={"Content-Type": "application/json", "x-goog-api-key": chave},
        method="POST",
    )
    with urllib.request.urlopen(pedido, timeout=120) as resposta:
        dados = json.loads(resposta.read().decode("utf-8"))
    parte = dados["candidates"][0]["content"]["parts"][0]["inlineData"]
    taxa = 24000
    achou = re.search(r"rate=(\d+)", parte.get("mimeType", ""))
    if achou:
        taxa = int(achou.group(1))
    return base64.b64decode(parte["data"]), taxa


def gravar_wav(pcm: bytes, taxa: int, destino: Path) -> None:
    """PCM 16 bit mono na taxa do Gemini → WAV 44,1 kHz mono."""
    subprocess.run(
        ["ffmpeg", "-y", "-loglevel", "error", "-f", "s16le", "-ar", str(taxa), "-ac", "1",
         "-i", "pipe:0", "-ar", "44100", "-ac", "1", "-c:a", "pcm_s16le", str(destino)],
        input=pcm,
        check=True,
    )


def main() -> int:
    chave = os.environ.get("GEMINI_API_KEY", "").strip()
    if not chave:
        print("Falta a variável GEMINI_API_KEY (a chave não se escreve no repo).", file=sys.stderr)
        return 2
    feitos = []
    for nome, texto in FALAS.items():
        for n, voz in enumerate(VOZES[:3], start=1):
            destino = AQUI / f"{nome}_take{n}_{voz.lower()}.wav"
            pcm, taxa = pedir(chave, texto, voz)
            gravar_wav(pcm, taxa, destino)
            feitos.append(destino.name)
            print(f"ok {destino.name} ({len(pcm) / 2 / taxa:.2f} s)")
    print(f"{len(feitos)} ficheiros em {AQUI}")
    return 0


if __name__ == "__main__":
    sys.exit(main())

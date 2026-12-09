# -*- coding: utf-8 -*-
"""central_pc.py (08/12/2026, adendo 2; decisao da Claude.ai as 14:20): a 2.a copia da MESMA central do atendente de
voz (voz/atendente/central/central.py), a correr no PC so para as chamadas de voz do WhatsApp. A central da VPS (o
telefone) nao e tocada.

- Escuta so em 127.0.0.1, porta propria (VOZ_PORTA 9093; a da VPS e 9092).
- Voz: Piper pt_PT tugao local (modelo em C:\\BoraLocal\\ferramentas\\central-voz-pc\\vozes), Microsoft de reserva.
- As chaves (Groq para ouvir, Gemini) vem do mesmo sitio que o cerebro do WhatsApp do PC ja le (cerebro/supa.py);
  nunca se escrevem em ficheiro nenhum.
- Senha da central: a cada arranque gera-se uma senha nova em memoria e grava-se so o sha256 em voz_ferramentas_tokens
  (nome "central-pc-whatsapp"); as anteriores com esse nome ficam desligadas.
Arranca pela tarefa agendada CentralVozWhatsAppBora (como a CerebroWhatsAppBora).
"""
import datetime
import hashlib
import os
import runpy
import secrets
import sys

AQUI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, AQUI)
from cerebro import supa  # noqa: E402

PASTA = os.environ.get("CENTRAL_PC_PASTA", r"C:\BoraLocal\ferramentas\central-voz-pc")
NOME = "central-pc-whatsapp"


def preparar():
    for k_origem, k_destino in (("GROQ_API_KEY", "GROQ_API_KEY"), ("GEMINI_API_KEY", "GEMINI_TTS_KEY")):
        valor = supa.ENV.get(k_origem) or os.environ.get(k_origem)
        if valor and not os.environ.get(k_destino):
            os.environ[k_destino] = valor
    nova = secrets.token_hex(32)
    resumo = hashlib.sha256(nova.encode()).hexdigest()
    supa.update("voz_ferramentas_tokens", {"ativo": False}, nome="eq." + NOME, ativo="is.true")
    supa.insert("voz_ferramentas_tokens", {"hash": resumo, "nome": NOME, "ativo": True}, devolve=False)
    os.environ["VOZ_SENHA"] = nova
    os.environ.setdefault("VOZ_ESCUTA", "127.0.0.1")
    os.environ.setdefault("VOZ_PORTA", "9093")
    os.environ.setdefault("VOZ_LINHAS", "1")
    os.environ["VOZ_SO_ATENDER"] = "1"      # nada de fila de saida nem limpeza diaria: isso e da central da VPS
    os.environ.setdefault("VOZ_LOCAL_MODELO", os.path.join(PASTA, "vozes", "pt_PT-tugao-medium.onnx"))
    os.environ.setdefault("VOZ_PASTA_CHAMADORES", os.path.join(PASTA, "chamadores"))
    os.makedirs(os.environ["VOZ_PASTA_CHAMADORES"], exist_ok=True)
    with open(os.path.join(PASTA, "central-pc.log"), "a", encoding="utf-8") as f:
        f.write("%s arranque porta=%s senha nova registada (sha256 %s...)\n" % (
            datetime.datetime.now().isoformat(timespec="seconds"), os.environ["VOZ_PORTA"], resumo[:8]))


def ja_a_correr(porta=9093):
    """A tarefa agendada repete-se: se a central ja esta a escutar, sai ANTES de gerar senha nova (senao desligava a
    senha da central que esta a correr). 08/12 15:36: NUNCA se liga a porta para ver -- a central atendia essa ligacao
    como uma chamada (6 chamadas falsas de 5 em 5 min, com aviso no Telegram). Tenta-se reservar a porta: se nao der,
    ha quem a esteja a usar."""
    import socket
    s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    if hasattr(socket, "SO_EXCLUSIVEADDRUSE"):
        s.setsockopt(socket.SOL_SOCKET, socket.SO_EXCLUSIVEADDRUSE, 1)
    try:
        s.bind(("127.0.0.1", int(os.environ.get("VOZ_PORTA", porta))))
        return False
    except OSError:
        return True
    finally:
        s.close()


if __name__ == "__main__":
    if ja_a_correr():
        sys.exit(0)
    import logging
    # com pythonw nao ha consola: o registo da central vai para um ficheiro (o basicConfig da central ja nao muda nada)
    logging.basicConfig(filename=os.path.join(PASTA, "central.log"), level=logging.INFO, encoding="utf-8",
                        format="%(asctime)s %(levelname)s %(message)s")
    preparar()
    sys.argv = [os.path.join(PASTA, "central.py")]
    runpy.run_path(sys.argv[0], run_name="__main__")

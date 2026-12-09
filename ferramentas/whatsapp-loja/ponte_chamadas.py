# -*- coding: utf-8 -*-
"""ponte_chamadas.py (08/12/2026, adendo 2): chamadas de VOZ do WhatsApp atendidas pela central do atendente.

A extensao (vigia-whatsapp-bora, chamadas_pagina.js) apanha o som de quem liga na pagina do WhatsApp Web e toca a voz
da central no microfone falso. Esta ponte liga as duas pontas, so em 127.0.0.1:
  WebSocket ws://127.0.0.1:8791  <->  central (AudioSocket TCP 127.0.0.1:VOZ_PORTA, 9093 no PC)
Protocolo do WebSocket:
  1.a mensagem (texto JSON): {"numero": "3519...", "teste": true|false}
  depois: binario = slin 8 kHz 16 bits mono, blocos de 20 ms (320 bytes), nos dois sentidos;
  texto {"fim": true} = a chamada acabou (de qualquer lado).
Antes de ligar, escreve "whatsapp:[teste:]<numero>" em VOZ_PASTA_CHAMADORES/<uuid>: a central le-o como le o numero
do telefone (chamador_de) e marca o registo com sip_call_id "whatsapp-<uuid>".
"""
import asyncio
import datetime
import json
import os
import struct
import uuid

import websockets

PASTA = os.environ.get("CENTRAL_PC_PASTA", r"C:\BoraLocal\ferramentas\central-voz-pc")
CHAMADORES = os.environ.get("VOZ_PASTA_CHAMADORES", os.path.join(PASTA, "chamadores"))
CENTRAL = ("127.0.0.1", int(os.environ.get("VOZ_PORTA", "9093")))
PORTA_WS = int(os.environ.get("PONTE_CHAMADAS_PORTA", "8791"))
T_FIM, T_UUID, T_AUDIO, T_ERRO = 0x00, 0x01, 0x10, 0xFF
LOG = os.path.join(PASTA, "ponte-chamadas.log")


def registar(*a):
    try:
        with open(LOG, "a", encoding="utf-8") as f:
            f.write(datetime.datetime.now().isoformat(timespec="milliseconds") + " " + " ".join(str(x) for x in a) + "\n")
    except OSError:
        pass


async def tratar(ws):
    try:
        primeiro = json.loads(await asyncio.wait_for(ws.recv(), 10))
    except Exception as e:  # noqa: BLE001
        registar("sem cabecalho", e)
        return
    numero = "".join(c for c in str(primeiro.get("numero") or "") if c.isdigit())
    teste = bool(primeiro.get("teste"))
    uid = uuid.uuid4()
    os.makedirs(CHAMADORES, exist_ok=True)
    ficheiro = os.path.join(CHAMADORES, str(uid))
    with open(ficheiro, "w", encoding="utf-8") as f:
        f.write("whatsapp:" + ("teste:" if teste else "") + numero)
    try:
        r, w = await asyncio.open_connection(*CENTRAL)
    except OSError as e:
        registar("central em baixo", e)
        await ws.send(json.dumps({"fim": True, "erro": "central em baixo"}))
        os.remove(ficheiro)
        return
    registar("chamada", uid, numero[-3:], "teste" if teste else "real")
    w.write(bytes([T_UUID]) + struct.pack(">H", 16) + uid.bytes)
    await w.drain()
    n_in = n_out = 0

    async def de_ws():
        nonlocal n_in
        async for m in ws:
            if isinstance(m, (bytes, bytearray)):
                for i in range(0, len(m), 320):
                    bloco = bytes(m[i:i + 320])
                    w.write(bytes([T_AUDIO]) + struct.pack(">H", len(bloco)) + bloco)
                    n_in += 1
                await w.drain()
            elif json.loads(m).get("fim"):
                break
        w.write(bytes([T_FIM, 0, 0]))
        await w.drain()

    async def de_central():
        nonlocal n_out
        while True:
            cab = await r.readexactly(3)
            tipo, n = cab[0], struct.unpack(">H", cab[1:])[0]
            corpo = await r.readexactly(n) if n else b""
            if tipo == T_AUDIO:
                await ws.send(corpo)
                n_out += 1
            elif tipo in (T_FIM, T_ERRO):
                break
        await ws.send(json.dumps({"fim": True}))

    tarefas = [asyncio.create_task(de_ws()), asyncio.create_task(de_central())]
    try:
        await asyncio.wait(tarefas, return_when=asyncio.FIRST_COMPLETED)
    finally:
        for t in tarefas:
            t.cancel()
        try:
            w.close()
        except Exception:  # noqa: BLE001
            pass
        try:
            os.remove(ficheiro)
        except OSError:
            pass
        registar("fim", uid, "blocos recebidos", n_in, "enviados", n_out)


async def principal():
    registar("ponte a ouvir em 127.0.0.1:%d -> central %s:%d" % (PORTA_WS, *CENTRAL))
    async with websockets.serve(tratar, "127.0.0.1", PORTA_WS, max_size=2 ** 20):
        await asyncio.Future()


if __name__ == "__main__":
    import socket
    import sys
    # a tarefa agendada repete-se: ja a correr = sai sem erro. Reserva-se a porta em vez de lhe ligar (ligar abria uma
    # "chamada" vazia; ver central_pc.ja_a_correr, 08/12 15:36).
    s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    if hasattr(socket, "SO_EXCLUSIVEADDRUSE"):
        s.setsockopt(socket.SOL_SOCKET, socket.SO_EXCLUSIVEADDRUSE, 1)
    try:
        s.bind(("127.0.0.1", PORTA_WS))
        ocupada = False
    except OSError:
        ocupada = True
    finally:
        s.close()
    if ocupada:
        sys.exit(0)
    asyncio.run(principal())

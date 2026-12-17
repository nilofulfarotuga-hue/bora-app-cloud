# -*- coding: utf-8 -*-
"""media_storage.py — pôr as notas de voz do WhatsApp (recebidas e enviadas) no Storage do Supabase, para o painel admin as
ouvir (bucket privado whatsapp-audios; o painel pede um link assinado). Missão equipa-reforco-2026-12-17, bloco 7.
media_url passa a ser "storage:whatsapp-audios/<AAAA-MM>/<ficheiro>"; se o envio falhar, fica o caminho local (como antes).
Só corre com a chave de serviço (PC/VPS). Nunca rebenta.
"""
import datetime
import mimetypes
import os
import re
import urllib.request

from . import supa

BUCKET = "whatsapp-audios"


def subir(caminho, mime=None):
    """Devolve 'storage:<bucket>/<path>' ou None."""
    try:
        if not caminho or not os.path.isfile(caminho) or not supa.URL or not supa.KEY:
            return None
        nome = re.sub(r"[^A-Za-z0-9._-]+", "-", os.path.basename(caminho))[:120]
        destino = "%s/%s" % (datetime.datetime.now().strftime("%Y-%m"), nome)
        mime = mime or mimetypes.guess_type(caminho)[0] or ("audio/ogg" if caminho.lower().endswith(".ogg") else "application/octet-stream")
        dados = open(caminho, "rb").read()
        if len(dados) > 20 * 1024 * 1024:
            return None
        req = urllib.request.Request(supa.URL + "/storage/v1/object/%s/%s" % (BUCKET, destino), data=dados, method="POST",
                                     headers={"Authorization": "Bearer " + supa.KEY, "apikey": supa.KEY, "Content-Type": mime,
                                              "x-upsert": "true", "Cache-Control": "3600"})
        with urllib.request.urlopen(req, timeout=60) as r:
            if 200 <= r.status < 300:
                return "storage:%s/%s" % (BUCKET, destino)
    except Exception:  # noqa: BLE001
        return None
    return None

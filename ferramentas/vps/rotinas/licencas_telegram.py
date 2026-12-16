#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
licencas_telegram.py — caixa única de licenças (missão organograma-agentes-2026-12-15, bloco 9 E).

Muse, Hermes, Dipsy, Claude.ai e Claude Code pedem licença para o que é arriscado ou apagar numa linha de
public.licencas (estado pendente). Este script (cron do host, de minuto a minuto) manda cada pedido novo ao chat do
Danilo PELO PORTEIRO (a porta única), com dois botões: Permitir e Negar. Cada botão é uma ligação assinada para o
Córtex (/licenca), que grava a resposta na mesma linha. Dinheiro, preços e comissões NÃO passam por aqui: são só do
Danilo, no botão de dinheiro.

  python3 licencas_telegram.py            uma volta
  python3 licencas_telegram.py --ensaio   decide tudo e não envia (porteiro em ensaio)
"""
import base64, hashlib, hmac, json, sys, urllib.request
sys.path.insert(0, "/opt/data/rotinas")
import despachante as D  # noqa: E402

SEGREDO = "/root/cortex-mcp/licencas.segredo"
CORTEX = "https://cortex.srv1786862.hstgr.cloud"
PORTEIRO = "http://127.0.0.1:8796/o/licencas/bot/sendMessage"
QUEM = {"muse": "o Muse", "hermes": "o Hermes", "dipsy": "o Dipsy", "claude-ai": "a Claude.ai", "claude-code": "o Claude Code"}


def rest(caminho, metodo="GET", corpo=None):
    url, chave = D._supa()
    req = urllib.request.Request(url + "/rest/v1/" + caminho, method=metodo,
                                 data=json.dumps(corpo).encode() if corpo is not None else None,
                                 headers={"apikey": chave, "Authorization": "Bearer " + chave,
                                          "Content-Type": "application/json", "Prefer": "return=representation"})
    with urllib.request.urlopen(req, timeout=30) as r:
        t = r.read().decode().strip()
        return json.loads(t) if t else []


def assinatura(segredo, id_, r):
    d = hmac.new(segredo.encode(), ("%s:%s" % (id_, r)).encode(), hashlib.sha256).digest()
    return base64.urlsafe_b64encode(d).decode().rstrip("=")[:32]


def main():
    ensaio = "--ensaio" in sys.argv
    segredo = open(SEGREDO).read().strip()
    pendentes = rest("licencas?select=id,pedida_por,o_que,porque,da_para_desfazer&estado=eq.pendente"
                     "&telegram_msg_id=is.null&order=id.asc&limit=5")
    for l in pendentes:
        desfaz = {True: "Dá para desfazer.", False: "NÃO dá para desfazer."}.get(l.get("da_para_desfazer"), "")
        texto = ("Pedido de licença %d, de %s:\n%s\n%s%s\nToca em Permitir ou Negar." %
                 (l["id"], QUEM.get(l["pedida_por"], l["pedida_por"]), l["o_que"],
                  ("Porquê: %s\n" % l["porque"]) if l.get("porque") else "", desfaz))
        botoes = {"inline_keyboard": [[
            {"text": "Permitir", "url": "%s/licenca?id=%d&r=sim&s=%s" % (CORTEX, l["id"], assinatura(segredo, l["id"], "sim"))},
            {"text": "Negar", "url": "%s/licenca?id=%d&r=nao&s=%s" % (CORTEX, l["id"], assinatura(segredo, l["id"], "nao"))}]]}
        corpo = {"chat_id": None, "text": texto, "reply_markup": botoes, "nivel": "RESULTADO"}
        # o porteiro so trata como "do Danilo" o chat dele: le-o da propria configuracao do porteiro
        corpo["chat_id"] = CHAT
        if ensaio:
            corpo["ensaio"] = "1"
        req = urllib.request.Request(PORTEIRO, data=json.dumps(corpo).encode(), headers={"Content-Type": "application/json"})
        try:
            with urllib.request.urlopen(req, timeout=60) as r:
                res = json.loads(r.read().decode())
        except urllib.error.HTTPError as e:
            res = json.loads(e.read().decode() or "{}")
        mid = ((res.get("result") or {}).get("message_id")) if isinstance(res.get("result"), dict) else None
        print("licenca", l["id"], "enviada" if res.get("ok") else "FALHOU", "msg", mid, "ensaio" if ensaio else "")
        if res.get("ok") and not ensaio:
            rest("licencas?id=eq.%d" % l["id"], "PATCH", {"telegram_msg_id": str(mid or "enviada")})
    if not pendentes:
        print("sem licencas novas")
    return 0


def _chat():
    sys.path.insert(0, "/opt/data/voz")
    import voz  # noqa: E402  (o porteiro le o chat do Danilo daqui)
    return str(voz.CHAT)


CHAT = _chat()

if __name__ == "__main__":
    sys.exit(main())

# -*- coding: utf-8 -*-
"""vendas.py (16/12/2026, missao vendas-whatsapp) -- o robo VENDE pela conversa.

Antes do cerebro de sempre (voz_cerebro), cada mensagem individual vai a Edge vendas-whatsapp. Ela decide:
  - tratou=true  -> e venda (abertura com menu, loja, produtos, resumo, cadastro, pagamento): os textos dela saem;
  - tratou=false -> nao e venda (pergunta, problema com pedido, interruptor desligado): segue para o voz_cerebro.
Se a Edge falhar ou demorar, segue tambem para o voz_cerebro (o cliente nunca fica sem resposta).
Os avisos depois do pedido (aceite, a caminho, entregue, estrelas, dica da app, lembrete dos 15 min) nao passam
por aqui: nascem na base (vendas_whatsapp_ronda) e saem pela fila whatsapp_saida.
"""
import json
import time
import urllib.error
import urllib.request

from . import supa

TIMEOUT_S = 25


def tratar(numero, msg, papel=None, nome_guardado=None, teste=False, registar=None):
    """Devolve a decisao no formato do agente, ou None quando nao e venda (ou a Edge nao respondeu)."""
    registar = registar or (lambda o: None)
    t0 = time.time()
    corpo = json.dumps({"acao": "mensagem", "numero": numero, "texto": msg, "papel": papel,
                        "nome_guardado": nome_guardado, "teste": bool(teste)}, ensure_ascii=False).encode("utf-8")
    req = urllib.request.Request(supa.URL + "/functions/v1/vendas-whatsapp", data=corpo, method="POST", headers={
        "Content-Type": "application/json", "Authorization": "Bearer " + supa.KEY, "apikey": supa.KEY})
    try:
        with urllib.request.urlopen(req, timeout=TIMEOUT_S) as r:
            j = json.loads(r.read().decode("utf-8") or "{}")
    except urllib.error.HTTPError as e:
        if e.code != 404:   # 404 = a Edge ainda nao esta publicada: calado, segue o cerebro de sempre
            registar({"evento": "vendas-erro", "numero": numero, "http": e.code,
                      "erro": e.read()[:200].decode("utf-8", "replace")})
        return None
    except Exception as e:  # noqa: BLE001
        registar({"evento": "vendas-erro", "numero": numero, "erro": "%s: %s" % (type(e).__name__, str(e)[:200])})
        return None
    if not j.get("tratou") or not j.get("textos"):
        return None
    registar({"evento": "vendas", "numero": numero, "passo": j.get("passo"), "teste": j.get("teste"),
              "segundos": round(time.time() - t0, 1)})
    return {"acao": "responder", "textos": [t for t in j["textos"] if t], "modelo": "vendas-whatsapp",
            "ferramentas": [], "caminho": "vendas-whatsapp:" + str(j.get("passo") or ""),
            "segundos": round(time.time() - t0, 1), "escalado": False}

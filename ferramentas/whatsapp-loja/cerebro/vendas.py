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
import os
import re
import time
import urllib.error
import urllib.request

from . import supa

TIMEOUT_S = 25
# 20/12: em que ponto ficou a venda de cada numero (para o voz_cerebro responder a duvida e voltar ao pedido)
_ULTIMO = {}
_QUEIXA = set()           # numeros cuja ultima mensagem a Edge marcou como queixa (motivo=queixa)
_SUBIU = set()            # ADENDO 3 (20/12): o vendedor nao soube responder e passou ao super cerebro (motivo=subir)
_A_MEIO = {"categoria", "loja", "produtos", "escolher_produto", "quantidade", "mais", "sugestao", "resumo", "mudar", "tirar",
           "cad_nome", "cad_morada", "cad_cp", "cad_contacto", "cad_outro_tel", "cad_email", "cad_nif", "quando", "janela",
           "marcar_hora", "pagamento", "confirmar_dados"}


def ponto(numero):
    """None = a venda pela conversa nao esta ligada para este numero; "a_meio" = ha uma compra aberta; "ligada"."""
    return _ULTIMO.get(str(numero))


RE_QUEIXA = re.compile(r"reclam|reembols|devolvam|cobraram|enganaram|p[ée]ssim|horr[ií]vel|vergonha|inadmiss|"
                       r"\b(veio|vieram|chegou|chegaram|entregaram|mandaram|trouxeram|pedido)\b.*\b(errad|trocad|fri[oa]|abert|estragad|partid|incomplet)|"
                       r"(estou|ainda estou|ja estou) a espera|a espera (ha|desde)|demor\w* (tanto|muito)|tanto tempo|\b(falt(ou|aram)|n[ãa]o (chegou|veio|vieram)|nunca chegou)\b", re.I)
TXT_QUEIXA = ("Peço desculpa pelo que aconteceu 🙏 Já passei isto a uma pessoa da equipa, que te responde aqui.\n"
              "Para adiantar, diz-me o que falhou. Uma fotografia também ajuda.")
TXT_QUEIXA_2 = "Obrigado, juntei isso ao que já passei à equipa. A resposta chega-te por aqui."
TXT_QUEIXA_3 = "Percebo, e tens razão em estar chateado 🙏 A equipa já tem tudo isto e responde-te aqui o mais depressa possível."


def subiu(numero):
    """True quando a ultima mensagem deste numero subiu do vendedor para o super cerebro."""
    return str(numero) in _SUBIU


def queixa(numero, msg):
    """Reclamacao ou dinheiro mal cobrado: regra do Danilo, vai sempre para uma pessoa (nunca o cerebro sozinho)."""
    return str(numero) in _QUEIXA or bool(RE_QUEIXA.search(msg or ""))


def tratar(numero, msg, papel=None, nome_guardado=None, teste=False, registar=None):
    """Devolve a decisao no formato do agente, ou None quando nao e venda (ou a Edge nao respondeu)."""
    registar = registar or (lambda o: None)
    t0 = time.time()
    _ULTIMO.pop(str(numero), None)
    _QUEIXA.discard(str(numero))
    _SUBIU.discard(str(numero))
    corpo = json.dumps({"acao": "mensagem", "numero": numero, "texto": msg, "papel": papel,
                        "nome_guardado": nome_guardado, "teste": bool(teste)}, ensure_ascii=False).encode("utf-8")
    # VENDAS_URL: so para o banco de frases correr o vendedor novo no PC antes de publicar (tests/correr_banco.py --local)
    req = urllib.request.Request(os.environ.get("VENDAS_URL") or supa.URL + "/functions/v1/vendas-whatsapp", data=corpo, method="POST", headers={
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
    if j.get("ok") and j.get("motivo") != "desligado":
        _ULTIMO[str(numero)] = "a_meio" if j.get("passo") in _A_MEIO else "ligada"
    if j.get("motivo") == "queixa":
        _QUEIXA.add(str(numero))
    if j.get("motivo") == "subir":
        _SUBIU.add(str(numero))
    if not j.get("tratou") or not j.get("textos"):
        return None
    registar({"evento": "vendas", "numero": numero, "passo": j.get("passo"), "teste": j.get("teste"),
              "segundos": round(time.time() - t0, 1)})
    return {"acao": "responder", "textos": [t for t in j["textos"] if t], "modelo": "vendas-whatsapp",
            "ferramentas": [], "caminho": "vendas-whatsapp:" + str(j.get("passo") or ""),
            "segundos": round(time.time() - t0, 1), "escalado": False}

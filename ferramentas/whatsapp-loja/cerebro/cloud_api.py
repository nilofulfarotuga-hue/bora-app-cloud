"""Fase B (20/12/2026): o numero da Bora pela API oficial da Meta (Cloud API).

A Edge whatsapp-cloud-webhook guarda cada mensagem em whatsapp_messages (porta 'cloud-api', entrega_estado
'por_responder'). Este fio, dentro do servidor do PC, apanha-as, junta as de cada pessoa que chegaram seguidas
(como a extensao faz), passa-as ao MESMO cerebro (agente.atender, o que passou o banco de 179 frases) e manda as
respostas pela Edge (/enviar), que fala com a Meta e grava a saida.

Sem numero na Cloud API nao chega nada e o fio so le a base de 3 em 3 s. Para o desligar: CEREBRO_CLOUD_API=0.
"""
import json
import os
import threading
import time
import urllib.error
import urllib.request

from . import agente, supa

ESPERA_S = 3          # junta as mensagens que a pessoa manda seguidas
POLL_S = 3
TIMEOUT_ENVIO_S = 30
_ocupados = set()
_lock = threading.Lock()


def _url_enviar():
    return os.environ.get("CLOUD_ENVIAR_URL") or supa.URL + "/functions/v1/whatsapp-cloud-webhook/enviar"


def enviar(numero, textos, decisao=None, modelo=None, teste=False):
    """Manda pela Edge (a Edge guarda a linha de saida). Devolve (ok, resposta)."""
    textos = [t for t in (textos or []) if (t or "").strip()]
    if not textos:
        return True, {"ok": True, "ids": []}
    corpo = json.dumps({"numero": numero, "textos": textos, "decisao": decisao, "modelo": modelo, "teste": teste}).encode("utf-8")
    req = urllib.request.Request(_url_enviar(), data=corpo, method="POST", headers={
        "Content-Type": "application/json", "Authorization": "Bearer " + supa.KEY, "apikey": supa.KEY})
    try:
        with urllib.request.urlopen(req, timeout=TIMEOUT_ENVIO_S) as r:
            return True, json.loads(r.read() or b"{}")
    except urllib.error.HTTPError as e:
        try:
            return False, json.loads(e.read() or b"{}")
        except Exception:  # noqa: BLE001
            return False, {"erro": "HTTP %s" % e.code}
    except Exception as e:  # noqa: BLE001
        return False, {"erro": str(e)[:200]}


def _por_pessoa(linhas, agora=None):
    """Agrupa por numero; so passa quem esta calado ha ESPERA_S (a ultima mensagem e de ha pelo menos 3 s)."""
    agora = agora or time.time()
    grupos = {}
    for l in linhas:
        grupos.setdefault(l["numero"], []).append(l)
    prontos = {}
    for numero, ls in grupos.items():
        ultima = max(_ts(l.get("created_at")) for l in ls)
        if agora - ultima >= ESPERA_S:
            prontos[numero] = sorted(ls, key=lambda l: l["id"])
    return prontos


def _ts(iso):
    try:
        import datetime
        return datetime.datetime.fromisoformat(str(iso).replace("Z", "+00:00")).timestamp()
    except Exception:  # noqa: BLE001
        return 0.0


def tratar_pessoa(numero, linhas, registar, enviar_fn=None):
    """Uma ronda do cerebro para as mensagens novas de uma pessoa. Marca as entradas como tratadas."""
    enviar_fn = enviar_fn or enviar
    ids = [l["id"] for l in linhas]
    filtro = "in.(%s)" % ",".join(str(i) for i in ids)
    # reclamar: so quem ainda esta 'por_responder' (dois fios nunca respondem a mesma)
    supa.update("whatsapp_messages", {"entrega_estado": "a_tratar"}, id=filtro, entrega_estado="eq.por_responder")
    ev = {"numero": numero, "porta": "cloud-api", "msg_ids": [l.get("msg_id") for l in linhas],
          "textos": [l.get("texto") or "" for l in linhas], "ts": linhas[-1].get("ts_whatsapp")}

    def emitir(num, texto, tipo):        # "Um momento, vou confirmar isso" sai logo, antes da resposta
        enviar_fn(num, [texto], decisao="interino:" + tipo)

    dec = agente.atender(ev, registar, emitir=emitir)
    decisao = ((dec.get("acao") or "") + ((":" + dec["caminho"]) if dec.get("caminho") else "")) or None
    ok, r = enviar_fn(numero, dec.get("textos") or [], decisao=decisao, modelo=dec.get("modelo"))
    supa.update("whatsapp_messages", {"entrega_estado": "tratada" if ok else "falhou", "decisao": decisao,
                                      "entrega_erro": None if ok else str(r.get("erro") or "envio")[:200]}, id=filtro)
    registar({"evento": "cloud-api-respondeu" if ok else "cloud-api-envio-falhou", "numero": numero,
              "msgs": len(linhas), "textos": len(dec.get("textos") or []), "acao": dec.get("acao"), "erro": None if ok else r})
    return dec, ok


def ronda(registar):
    linhas = supa.select("whatsapp_messages", select="id,msg_id,numero,texto,ts_whatsapp,created_at",
                         porta="eq.cloud-api", direcao="eq.entrada", entrega_estado="eq.por_responder", order="id", limit="200")
    for numero, ls in _por_pessoa(linhas).items():
        with _lock:
            if numero in _ocupados:
                continue
            _ocupados.add(numero)

        def correr(numero=numero, ls=ls):
            try:
                tratar_pessoa(numero, ls, registar)
            except Exception as e:  # noqa: BLE001
                registar({"evento": "cloud-api-erro", "numero": numero, "erro": str(e)[:200]})
                try:
                    supa.update("whatsapp_messages", {"entrega_estado": "por_responder"},
                                id="in.(%s)" % ",".join(str(l["id"]) for l in ls), entrega_estado="eq.a_tratar")
                except Exception:  # noqa: BLE001
                    pass
            finally:
                with _lock:
                    _ocupados.discard(numero)
        threading.Thread(target=correr, daemon=True).start()


def fio(registar):
    if os.environ.get("CEREBRO_CLOUD_API", "1") == "0":
        registar({"evento": "cloud-api-desligado"})
        return
    registar({"evento": "cloud-api-ligado", "poll_s": POLL_S})
    while True:
        try:
            ronda(registar)
        except Exception as e:  # noqa: BLE001
            registar({"evento": "cloud-api-ronda-erro", "erro": str(e)[:200]})
        time.sleep(POLL_S)

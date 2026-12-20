# -*- coding: utf-8 -*-
"""correr_banco.py (20/12/2026, ADENDO 2 e 3 da missao whatsapp-definitivo).

Corre o banco de frases reais (tests/banco_frases.json) e as candidatas que subiram ao super cerebro
(logs/banco_candidatas.jsonl, so no PC) contra o robo do PC, pelo /prova: decisao completa, nada se envia.
Cada cenario usa um numero de ensaio novo (3519000RRSSS: RR = volta, SSS = cenario), nunca um numero real.

Verde = 0 falhas:
  - nunca silencio (salvo agradecimentos/emojis sozinhos), nunca erro;
  - nunca "diz-me por outras palavras", "nao sei", o nome do dono;
  - nunca a mesma resposta duas vezes seguidas no mesmo cenario;
  - "ja paguei" responde pelo estado real (estes numeros nunca pagaram: nunca "recebemos o pagamento").

Uso: python tests/correr_banco.py [--url http://127.0.0.1:8790] [--so N] [--paralelo 4]
Sai com 0 se verde, 1 se houver falhas. O relatorio completo fica em logs/banco-<hora>.json.
"""
import argparse
import concurrent.futures as cf
import json
import os
import re
import sys
import time
import urllib.error
import urllib.request

AQUI = os.path.dirname(os.path.abspath(__file__))
RAIZ = os.path.dirname(AQUI)
PODE_CALAR = re.compile(r"^\W*(ok|obg|obrigad[oa]|thanks|boa noite|at[ée] amanh[ãa]|kkk+|a?h?ah+( ok)?|👍|😂+|[\W_]+)\W*$", re.I)


def sem_acentos_baixo(t):
    import unicodedata
    return "".join(c for c in unicodedata.normalize("NFD", (t or "").lower()) if unicodedata.category(c) != "Mn")


_LOCAL = {}


def prova_local(numero, msg):
    """O mesmo que o /prova do servidor, mas com o codigo DESTE ramo (cerebro/) e o vendedor local (VENDAS_URL)."""
    import uuid
    ag = _LOCAL["agente"]
    ev = {"numero": numero, "porta": "prova", "nome_guardado": None, "grupo": False,
          "msg_ids": ["prova_" + str(uuid.uuid4())], "textos": [msg], "audios": [], "imagens": []}
    dec = ag.atender(ev, lambda o: None, modo_prova=True)
    ag.registar_mensagens(ev, dec, enviada=False, porta="prova")   # o historico do ensaio, como no /prova
    return dec


def prova(url, numero, msg):
    if _LOCAL:
        t0 = time.time()
        try:
            d = prova_local(numero, msg) or {}
        except Exception as e:  # noqa: BLE001
            d = {"erro": "%s: %s" % (type(e).__name__, str(e)[:150])}
        d["_s"] = round(time.time() - t0, 1)
        return d
    corpo = json.dumps({"numero": numero, "msg": msg, "nome_guardado": None}).encode("utf-8")
    req = urllib.request.Request(url.rstrip("/") + "/prova", data=corpo, headers={"Content-Type": "application/json"})
    t0 = time.time()
    try:
        with urllib.request.urlopen(req, timeout=120) as r:
            d = json.loads(r.read().decode("utf-8") or "{}")
    except urllib.error.HTTPError as e:
        d = {"erro": "http %s" % e.code}
    except Exception as e:  # noqa: BLE001
        d = {"erro": "%s: %s" % (type(e).__name__, str(e)[:150])}
    d["_s"] = round(time.time() - t0, 1)
    return d


def correr_cenario(url, regras, numero, cen):
    proib = [sem_acentos_baixo(p) for p in regras["proibido"]]
    aceites = [sem_acentos_baixo(p) for p in regras["pago_aceites"]]
    pago_proib = [sem_acentos_baixo(p) for p in regras["pago_proibido"]]
    linhas, falhas, anterior = [], [], None
    for k, msg in enumerate(cen["mensagens"]):
        d = prova(url, numero, msg)
        textos = [t for t in (d.get("textos") or []) if t and not t.startswith("[")]
        resp = " / ".join(textos)
        r = sem_acentos_baixo(resp)
        porque = []
        if d.get("erro"):
            porque.append("erro: " + d["erro"])
        elif not textos and not PODE_CALAR.match(msg):
            porque.append("silencio (%s)" % (d.get("acao") or d.get("caminho") or "?"))
        for p in proib:
            if p and p in r:
                porque.append("proibido: " + p)
        if "nao encontrei \"" in r:
            porque.append("pesquisou como produto o que nao e produto")
        if k in cen.get("humano", []) and textos and "equipa" not in r and d.get("caminho") != "queixa":
            porque.append("devia passar a uma pessoa")
        if resp and anterior is not None and r == anterior:
            porque.append("repetida")
        if k in cen.get("pago", []) and textos:
            if any(p in r for p in pago_proib):
                porque.append("acreditou no pagamento")
            elif not any(p in r for p in aceites):
                porque.append("pagamento nao conferido")
        anterior = r if resp else anterior
        linhas.append({"msg": msg, "resposta": resp[:500], "caminho": d.get("caminho"), "s": d.get("_s"), "falhas": porque})
        if porque:
            falhas.append({"cenario": cen["nome"], "msg": msg, "resposta": resp[:300], "falhas": porque})
    return {"nome": cen["nome"], "numero": numero, "linhas": linhas}, falhas


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--url", default="http://127.0.0.1:8790")
    ap.add_argument("--so", type=int, default=0, help="correr so os primeiros N cenarios")
    ap.add_argument("--paralelo", type=int, default=4)
    ap.add_argument("--volta", type=int, default=0, help="00-99; por defeito o minuto do dia")
    ap.add_argument("--local", action="store_true", help="codigo deste ramo + vendedor local (tests/vendas_local.py)")
    a = ap.parse_args()
    if a.local:
        os.environ.setdefault("VENDAS_URL", "http://127.0.0.1:8000")
        sys.path.insert(0, RAIZ)
        from cerebro import agente  # noqa: E402
        _LOCAL["agente"] = agente

    banco = json.load(open(os.path.join(AQUI, "banco_frases.json"), encoding="utf-8"))
    cenarios = list(banco["cenarios"])
    cand = os.path.join(RAIZ, "logs", "banco_candidatas.jsonl")
    if os.path.exists(cand):
        for l in open(cand, encoding="utf-8"):
            try:
                c = json.loads(l)
                cenarios.append({"nome": "candidata " + c.get("em", ""), "mensagens": [c["msg"]]})
            except Exception:  # noqa: BLE001
                pass
    if a.so:
        cenarios = cenarios[:a.so]
    volta = a.volta or (int(time.strftime("%H")) * 60 + int(time.strftime("%M"))) % 100
    total_msgs = sum(len(c["mensagens"]) for c in cenarios)
    print("banco: %d cenarios, %d frases, volta %02d" % (len(cenarios), total_msgs, volta), flush=True)

    t0 = time.time()
    resultados, falhas = [], []
    with cf.ThreadPoolExecutor(max_workers=a.paralelo) as ex:
        futs = {ex.submit(correr_cenario, a.url, banco["regras"], "3519000%02d%03d" % (volta, i), c): c
                for i, c in enumerate(cenarios)}
        for f in cf.as_completed(futs):
            res, fl = f.result()
            resultados.append(res)
            falhas.extend(fl)
            print("  %-45s %s" % (res["nome"][:45], "ok" if not fl else "FALHOU %d" % len(fl)), flush=True)

    os.makedirs(os.path.join(RAIZ, "logs"), exist_ok=True)
    rel = os.path.join(RAIZ, "logs", "banco-%s.json" % time.strftime("%Y%m%d-%H%M"))
    json.dump({"volta": volta, "frases": total_msgs, "falhas": falhas, "cenarios": resultados,
               "segundos": round(time.time() - t0)}, open(rel, "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    print("\nfrases: %d | falhas: %d | %ds | relatorio: %s" % (total_msgs, len(falhas), time.time() - t0, rel))
    for f in falhas:
        print("  - [%s] %r -> %r :: %s" % (f["cenario"], f["msg"], f["resposta"][:160], ", ".join(f["falhas"])))
    sys.exit(0 if not falhas else 1)


if __name__ == "__main__":
    main()

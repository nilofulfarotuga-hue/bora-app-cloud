# -*- coding: utf-8 -*-
"""prova_cloud_local.py (20/12/2026, fase B): prova de ponta a ponta da API oficial SEM numero na Meta.

1. Corre a Edge whatsapp-cloud-webhook DESTE ramo no PC (Deno, porta 8000) com um segredo de ensaio gerado aqui.
   O ambiente monta-se como em vendas_local.py (a chave da base passa so ao processo filho, nunca se imprime).
   Sem WA_CLOUD_TOKEN o /enviar fica em modo de prova: nada sai para a Meta.
2. Manda um aviso igual ao da Meta, assinado, e outro com assinatura errada e sem assinatura (tem de dar 401).
3. Confirma na base a linha de entrada (porta cloud-api, por_responder); o mesmo aviso outra vez nao entra.
4. Passa-a ao cerebro (cloud_api.tratar_pessoa, o mesmo do robo) com o envio pela Edge local; confirma a saida
   gravada e a entrada 'tratada'.
Numero de ensaio 3519000RRSSS; Telegram calado.
"""
import hashlib
import hmac
import json
import os
import secrets
import subprocess
import sys
import time
import urllib.error
import urllib.request

AQUI = os.path.dirname(os.path.abspath(__file__))
RAIZ = os.path.dirname(AQUI)
sys.path.insert(0, RAIZ)
from cerebro import cloud_api, supa, telegram  # noqa: E402

FUNCAO = os.path.normpath(os.path.join(RAIZ, "..", "..", "supabase", "functions", "whatsapp-cloud-webhook"))
LOCAL = "http://127.0.0.1:8000"
SEGREDO_ENSAIO = secrets.token_hex(16)
NUMERO = "3519000%05d" % (int(time.time()) % 100000)
telegram.SILENCIO = True


def post(corpo, assinatura):
    req = urllib.request.Request(LOCAL + "/whatsapp-cloud-webhook", data=corpo, method="POST",
                                 headers={"Content-Type": "application/json", "X-Hub-Signature-256": assinatura})
    try:
        with urllib.request.urlopen(req, timeout=20) as r:
            return r.status, json.loads(r.read() or b"{}")
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read() or b"{}")


def main():
    env = dict(os.environ)
    env["SUPABASE_URL"] = supa.URL
    env["SUPABASE_SECRET_KEYS"] = json.dumps({"default": supa.KEY})
    env["META_APP_SECRET"] = SEGREDO_ENSAIO
    env.pop("WA_CLOUD_TOKEN", None)
    env.pop("WA_CLOUD_PHONE_ID", None)
    deno = subprocess.Popen(["deno", "run", "-A", "--no-check", "index.ts"], cwd=FUNCAO, env=env,
                            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    res = {"numero": NUMERO}
    try:
        time.sleep(6)
        wamid = "wamid.ENSAIO%d" % int(time.time())
        aviso = {"object": "whatsapp_business_account", "entry": [{"id": "WABA", "changes": [{"field": "messages", "value": {
            "messaging_product": "whatsapp", "contacts": [{"wa_id": NUMERO, "profile": {"name": "Ensaio"}}],
            "messages": [{"from": NUMERO, "id": wamid, "timestamp": str(int(time.time())), "type": "text", "text": {"body": "quero ovos"}}]}}]}]}
        corpo = json.dumps(aviso).encode("utf-8")
        boa = "sha256=" + hmac.new(SEGREDO_ENSAIO.encode(), corpo, hashlib.sha256).hexdigest()
        res["assinatura_errada"] = post(corpo, "sha256=" + "0" * 64)[0]
        res["sem_assinatura"] = post(corpo, "")[0]
        res["aviso"] = post(corpo, boa)
        res["repetido"] = post(corpo, boa)
        linhas = supa.select("whatsapp_messages", select="id,msg_id,numero,texto,porta,entrega_estado,created_at,ts_whatsapp", msg_id="eq." + wamid)
        res["entradas_na_base"] = len(linhas)
        res["entrada"] = {k: linhas[0][k] for k in ("porta", "entrega_estado", "texto")} if linhas else None
        os.environ["CLOUD_ENVIAR_URL"] = LOCAL + "/whatsapp-cloud-webhook/enviar"
        t0 = time.time()
        dec, ok = cloud_api.tratar_pessoa(NUMERO, linhas, lambda o: None)
        res["cerebro"] = {"ok": ok, "acao": dec.get("acao"), "caminho": dec.get("caminho"), "segundos": round(time.time() - t0, 1),
                          "textos": [t[:120] for t in dec.get("textos") or []]}
        res["entrada_depois"] = supa.um("whatsapp_messages", select="entrega_estado,decisao", msg_id="eq." + wamid)
        res["saidas"] = supa.select("whatsapp_messages", select="porta,entrega_estado,decisao,texto", numero="eq." + NUMERO,
                                    direcao="eq.saida", order="id")
        for s in res["saidas"]:
            s["texto"] = (s.get("texto") or "")[:80]
    finally:
        deno.terminate()
    print(json.dumps(res, ensure_ascii=False, indent=1))
    passou = (res["assinatura_errada"] == 401 and res["sem_assinatura"] == 401 and res["aviso"][0] == 200
              and res["aviso"][1].get("novas") == 1 and res["repetido"][1].get("novas") == 0 and res["entradas_na_base"] == 1
              and res["cerebro"]["ok"] and res["cerebro"]["textos"] and (res["entrada_depois"] or {}).get("entrega_estado") == "tratada"
              and res["saidas"] and all(s["porta"] == "prova" for s in res["saidas"]))
    print("PROVA_CLOUD_LOCAL", "PASSOU" if passou else "FALHOU")
    return 0 if passou else 1


if __name__ == "__main__":
    sys.exit(main())

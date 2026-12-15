#!/usr/bin/env python3
"""Caça-negócios: 30 negócios de um nicho na Guarda, do Google Maps (ator do Apify), com a marca de quem não tem site.

  python caca_negocios.py "cabeleireiro"                  # caça, vê os sites e guarda em leads_negocios
  python caca_negocios.py "cabeleireiro" --seco           # caça e escreve só o CSV
  python caca_negocios.py "cabeleireiro" --ficheiro x.json --seco   # sem Apify: usa uma resposta guardada

Variáveis de ambiente: APIFY_TOKEN (o da conta grátis) e, para guardar, PROSPECTS_KEY e SUPABASE_ANON_KEY.
Custo: 0,004 USD por negócio no plano grátis (30 = 0,12 USD). Sem extras pagos e com teto de 0,50 USD por corrida.
Nunca envia mensagens a ninguém: só lê dados públicos do negócio e escreve na lista do painel."""
import argparse
import csv
import json
import os
import pathlib
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

sys.stdout.reconfigure(encoding="utf-8", errors="replace")
ATOR = "compass~crawler-google-places"
BASE = "https://ojykpzwqrtusfeakzrna.supabase.co"
REDES = re.compile(r"(^|\.)(facebook|instagram|linktr|wa|whatsapp|tiktok|booksy|fresha|google|ubereats|glovoapp)\.", re.I)
MAXIMO = 30


def pedir(url, corpo=None, cabecalhos=None, tempo=60):
    r = urllib.request.Request(url, data=None if corpo is None else json.dumps(corpo).encode(),
                               headers={"Content-Type": "application/json", "User-Agent": "Mozilla/5.0", **(cabecalhos or {})})
    with urllib.request.urlopen(r, timeout=tempo) as resp:
        return resp.status, resp.read()


def cacar(nicho, limite, token):
    entrada = {"searchStringsArray": [nicho], "locationQuery": "Guarda, Portugal", "maxCrawledPlacesPerSearch": limite,
               "language": "pt-PT", "maxReviews": 0, "maxImages": 0, "maxQuestions": 0, "scrapeContacts": False,
               "maximumLeadsEnrichmentRecords": 0, "scrapeReviewsPersonalData": False}
    q = urllib.parse.urlencode({"timeout": 280, "maxTotalChargeUsd": 0.5, "maxItems": limite})
    _, b = pedir("https://api.apify.com/v2/acts/%s/run-sync-get-dataset-items?%s" % (ATOR, q), entrada,
                 {"Authorization": "Bearer " + token}, 300)
    return json.loads(b)


def estado_site(site):
    """sem_site | so_redes | partido | ok | por_ver (bloqueia robos: ver a mao antes de dizer ao dono que esta partido)."""
    if not site:
        return "sem_site"
    if REDES.search(urllib.parse.urlsplit(site).hostname or ""):
        return "so_redes"
    for tentativa in (1, 2):
        try:
            _, corpo = pedir(site, tempo=20)
            return "ok" if len(corpo) > 500 else "partido"
        except urllib.error.HTTPError as e:
            if e.code in (404, 410) or e.code >= 500 and tentativa == 2:
                return "partido"
            if e.code < 500:
                return "por_ver"
        except Exception as e:  # dominio morto, certificado estragado, sem resposta
            if tentativa == 2:
                return "por_ver" if "timed out" in str(e) else "partido"
        time.sleep(2)
    return "por_ver"


def linha(x, nicho):
    if not x.get("placeId") or not x.get("title") or x.get("permanentlyClosed"):
        return None
    site = (x.get("website") or "").strip()
    return {"place_id": x["placeId"], "nicho": nicho, "nome": x["title"].strip(), "telefone": x.get("phone") or "",
            "morada": x.get("address") or "", "nota": x.get("totalScore"), "avaliacoes": x.get("reviewsCount") or 0,
            "site": site, "site_estado": estado_site(site), "maps_url": x.get("url") or ""}


def main():
    a = argparse.ArgumentParser()
    a.add_argument("nicho")
    a.add_argument("--limite", type=int, default=MAXIMO)
    a.add_argument("--seco", action="store_true")
    a.add_argument("--ficheiro")
    a.add_argument("--saida", default=".")
    o = a.parse_args()
    nicho = o.nicho.strip().lower()
    limite = max(1, min(o.limite, MAXIMO))
    if o.ficheiro:
        bruto = json.load(open(o.ficheiro, encoding="utf-8"))
    else:
        token = os.environ.get("APIFY_TOKEN", "")
        if not token:
            sys.exit("FALTA APIFY_TOKEN: nada foi pedido ao Apify.")
        bruto = cacar(nicho, limite, token)
    linhas = [l for l in (linha(x, nicho) for x in bruto[:limite]) if l]
    if not linhas:
        sys.exit("ZERO negócios: isto é uma falha, não um resultado. Ver o nicho e a corrida no Apify.")
    csv_ = pathlib.Path(o.saida) / ("leads_%s_%s.csv" % (re.sub(r"\W+", "-", nicho), time.strftime("%Y%m%d")))
    with open(csv_, "w", encoding="utf-8-sig", newline="") as f:
        w = csv.DictWriter(f, fieldnames=list(linhas[0]), delimiter=";")
        w.writeheader()
        w.writerows(linhas)
    conta = {}
    for l in linhas:
        conta[l["site_estado"]] = conta.get(l["site_estado"], 0) + 1
    print("%d negócios de %s: %s -> %s" % (len(linhas), nicho, conta, csv_))
    if o.seco:
        return
    chave, anon = os.environ.get("PROSPECTS_KEY", ""), os.environ.get("SUPABASE_ANON_KEY", "")
    if not chave or not anon:
        sys.exit("FALTA PROSPECTS_KEY ou SUPABASE_ANON_KEY: ficou só o CSV.")
    _, b = pedir(BASE + "/rest/v1/rpc/leads_negocios_registar", {"p_chave": chave, "p_linhas": linhas},
                 {"apikey": anon, "Authorization": "Bearer " + anon})
    print("guardados na base:", b.decode())


if __name__ == "__main__":
    main()

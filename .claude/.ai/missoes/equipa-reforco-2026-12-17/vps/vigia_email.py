#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""vigia_email.py — acordar na hora quando chega email à Bora (sem IA, zero tokens). Missão equipa-reforco-2026-12-17, bloco 5.

Corre no anfitrião da VPS de 2 em 2 minutos (systemd timer vigia-email.timer). Lê a caixa boraappbora@gmail.com por IMAP
com a MESMA credencial que o himalaya do Hermes já usa (auth.cmd do /opt/data/.config/himalaya/config.toml; o valor
nunca é escrito em lado nenhum). Para cada email NOVO (UID acima do último visto) aplica um filtro simples:
  - lixo e publicidade (newsletters, "unsubscribe", remetentes noreply de marketing): não acorda ninguém; fica só no log.
  - contabilista (Hugo Carvalho, DC Consultores, fatura, IVA, Finanças/AT, Segurança Social): tarefa no despacho para o
    FINANCEIRO (origem 'evento').
  - Apple, Google (Play/Cloud/Workspace), Meta, Stripe, Supabase, Cloudflare, prazos e avisos de conta: tarefa para o
    ENGENHEIRO; se o assunto tiver palavras de urgência/prazo, aviso ao Danilo pelo porteiro (INFO) no canal já combinado.
  - cliente, parceiro, estafeta (resto do que não é lixo): tarefa para o ATENDIMENTO.
Prova: /opt/data/vigia-email/estado.json (último UID), log /opt/data/vigia-email/vigia.log.jsonl, linhas no despacho.
"""
import email
import email.header
import imaplib
import json
import os
import re
import subprocess
import sys
import time

sys.path.insert(0, "/opt/whatsapp-bora")
from cerebro import supa  # noqa: E402  (chave de serviço só no anfitrião)

CONFIG = "/opt/data/.config/himalaya/config.toml"
CONTA = "boraappbora@gmail.com"
PASTA = "/opt/data/vigia-email"
ESTADO = os.path.join(PASTA, "estado.json")
LOG = os.path.join(PASTA, "vigia.log.jsonl")
PORTEIRO_CLI = "/opt/data/voz/porteiro_cli.py"

RE_LIXO = re.compile(r"unsubscribe|cancelar (a )?subscri|newsletter|promo[çc][ãa]o|oferta especial|desconto|saldos|black friday|"
                     r"list-unsubscribe|no-?reply@(mail\.)?(etsy|uber|bolt|glovo|linkedin|facebookmail|pinterest|tiktok|canva|notion|medium)", re.I)
RE_FINANCEIRO = re.compile(r"hugo|dc ?consultores|contabil|fatura|invoice|recibo|iva|iuc|finan[çc]as|portal das finan|autoridade tribut|"
                           r"seguran[çc]a social|seg-social|\bat\b.*(aviso|notifica)|modelo 22|ies\b|e-?fatura|saf-?t", re.I)
RE_TECNICO = re.compile(r"apple|app store|testflight|google play|play console|google cloud|workspace|meta for business|facebook|"
                        r"instagram|stripe|supabase|cloudflare|hostinger|github|firebase|resend|nos empresas|dom[íi]nio", re.I)
RE_URGENTE = re.compile(r"urgent|urgente|prazo|deadline|action required|a[çc][ãa]o necess|suspens|suspended|expira|expire|"
                        r"rejected|rejeitad|removed|removid|viola[çc]|policy|pol[íi]tica|payment failed|pagamento falhou|"
                        r"declined|recusad|notifica[çc][ãa]o eletr[óo]nica|cita[çc][ãa]o", re.I)


def log(**k):
    k["ts"] = time.strftime("%Y-%m-%dT%H:%M:%S")
    os.makedirs(PASTA, exist_ok=True)
    with open(LOG, "a", encoding="utf-8") as fh:
        fh.write(json.dumps(k, ensure_ascii=False) + "\n")


def senha():
    """A credencial vem do mesmo comando que o himalaya usa (auth.cmd). Nunca se escreve."""
    cmd = None
    conta_ok = False
    for linha in open(CONFIG, encoding="utf-8"):
        s = linha.strip()
        if s.startswith("[accounts."):
            conta_ok = False
        if s.startswith("email") and CONTA in s:
            conta_ok = True
        if conta_ok and s.startswith("backend.auth.cmd"):
            cmd = s.split("=", 1)[1].strip().strip('"')
            break
    if not cmd:
        raise RuntimeError("sem backend.auth.cmd para " + CONTA)
    return subprocess.check_output(cmd, shell=True, timeout=10).decode("utf-8").strip()


def decod(v):
    if not v:
        return ""
    partes = email.header.decode_header(v)
    out = []
    for texto, enc in partes:
        if isinstance(texto, bytes):
            out.append(texto.decode(enc or "utf-8", "replace"))
        else:
            out.append(texto)
    return "".join(out)


def classificar(remetente, assunto, lista_unsub):
    t = (remetente + " " + assunto).lower()
    if lista_unsub or RE_LIXO.search(t):
        return None, None, False
    if RE_FINANCEIRO.search(t):
        return "financeiro", "contabilista/fiscal", bool(RE_URGENTE.search(t))
    if RE_TECNICO.search(t):
        return "engenheiro", "plataforma/conta", bool(RE_URGENTE.search(t))
    return "atendimento", "cliente/parceiro/estafeta", bool(RE_URGENTE.search(t))


def criar_tarefa(para, tema, remetente, assunto, uid, urgente):
    titulo = "Email novo (%s): %s" % (tema, assunto[:90] or "(sem assunto)")
    tarefa = ("Chegou um email à caixa da Bora (%s), UID %s, de %s, assunto \"%s\". Trata do que for teu (responder pela caixa, "
              "pôr no caderno, avisar quem deve). Lê o email pela ferramenta de email (himalaya, conta boraapp, UID %s). "
              "Em português de Portugal. Se for só informação sem nada a fazer, começa por SEM-ACAO: com uma linha."
              % (CONTA, uid, remetente[:120], assunto[:160], uid))
    linha = {"origem": "evento", "para": para, "tipo": "tarefa", "titulo": titulo, "tarefa": tarefa, "prioridade": 30 if urgente else 50}
    r = supa.insert("despacho", linha)
    return (r or [{}])[0].get("id") if isinstance(r, list) else (r or {}).get("id")


def avisar_danilo(remetente, assunto, para):
    texto = ("Email urgente na caixa da Bora, de %s: \"%s\". Já foi para o %s tratar; se precisar de ti, chega pelo botão."
             % (remetente[:80], assunto[:140], para))
    try:
        subprocess.run(["python3", PORTEIRO_CLI, "danilo", "INFO", "--origem", "vigia-email", texto], timeout=30, capture_output=True)
    except Exception as e:  # noqa: BLE001
        log(evento="porteiro-falhou", erro=str(e)[:160])


def main():
    so_ver = "--ver" in sys.argv
    os.makedirs(PASTA, exist_ok=True)
    try:
        estado = json.load(open(ESTADO))
    except Exception:
        estado = {}
    ultimo = int(estado.get("ultimo_uid") or 0)
    pw = senha()
    m = imaplib.IMAP4_SSL("imap.gmail.com", 993)
    m.login(CONTA, pw)
    del pw
    m.select("INBOX", readonly=True)
    if ultimo == 0:
        # primeira corrida: não acorda ninguém com o passado; fica só com o UID mais alto
        typ, dados = m.uid("search", None, "ALL")
        uids = [int(x) for x in (dados[0] or b"").split()]
        estado["ultimo_uid"] = max(uids) if uids else 0
        json.dump(estado, open(ESTADO, "w"))
        log(evento="arranque", ultimo_uid=estado["ultimo_uid"], total=len(uids))
        m.logout()
        return 0
    typ, dados = m.uid("search", None, "UID %d:*" % (ultimo + 1))
    uids = [int(x) for x in (dados[0] or b"").split() if int(x) > ultimo]
    novos, criados, lixo = 0, [], 0
    for uid in sorted(uids):
        typ, msg = m.uid("fetch", str(uid), "(BODY.PEEK[HEADER.FIELDS (FROM SUBJECT LIST-UNSUBSCRIBE DATE)])")
        if typ != "OK" or not msg or not msg[0]:
            continue
        cab = email.message_from_bytes(msg[0][1])
        remetente = decod(cab.get("From"))
        assunto = decod(cab.get("Subject"))
        unsub = bool(cab.get("List-Unsubscribe"))
        para, tema, urgente = classificar(remetente, assunto, unsub)
        novos += 1
        if not para:
            lixo += 1
            log(evento="lixo", uid=uid, de=remetente[:80], assunto=assunto[:100])
            continue
        if so_ver:
            log(evento="criaria", uid=uid, para=para, tema=tema, urgente=urgente, de=remetente[:80], assunto=assunto[:100])
            continue
        tid = criar_tarefa(para, tema, remetente, assunto, uid, urgente)
        criados.append({"uid": uid, "despacho": tid, "para": para, "urgente": urgente})
        log(evento="tarefa", uid=uid, despacho=tid, para=para, tema=tema, urgente=urgente, de=remetente[:80], assunto=assunto[:100])
        if urgente:
            avisar_danilo(remetente, assunto, para)
        estado["ultimo_uid"] = uid
    if uids and not so_ver:
        estado["ultimo_uid"] = max(uids)
    json.dump(estado, open(ESTADO, "w"))
    m.logout()
    log(evento="ronda", novos=novos, criados=len(criados), lixo=lixo, ultimo_uid=estado["ultimo_uid"])
    print(json.dumps({"novos": novos, "criados": criados, "lixo": lixo, "ultimo_uid": estado["ultimo_uid"]}))
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as e:  # noqa: BLE001
        log(evento="erro", erro="%s: %s" % (type(e).__name__, str(e)[:200]))
        print("erro:", type(e).__name__, str(e)[:200])
        sys.exit(1)

#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""robo_vps.py — a porta "api-vps" do robô da página Bora App Guarda (missão robo-facebook-2026-12-14).

Corre na VPS de 2 em 2 minutos (cron com flock). Pela API da Meta, com o token de Página que a VPS já usa para
publicar (META_PAGE_TOKEN em /opt/data/.env):
  - comentários nas publicações da PÁGINA (feed) -> responde por baixo do comentário e lê de volta;
  - Messenger -> só se o token tiver pages_messaging e a app deixar (em modo de desenvolvimento só fala com quem tem
    função na app: a Meta recusa com o erro 10/200/551 e este canal desliga-se sozinho 24 h; vai pelo navegador do PC);
  - Instagram (comentários e mensagens) -> só se a página tiver conta do Instagram associada.
Comentários de GRUPOS não vêm por aqui (a API de Grupos acabou em 2024): vão pelo navegador do PC.

  python3 robo_vps.py --diagnostico   # uma vez: permissões do token, Instagram associado, o que cada canal consegue
  python3 robo_vps.py                 # uma ronda (o cron)
  python3 robo_vps.py --ensaio        # lê e decide, NÃO publica (as saídas ficam 'pendente-envio' com teste=true)

TRAVÃO (houve um bloqueio da conta de programador por chamadas falhadas em série): ao 3.º erro seguido da Meta a
porta pára 60 min e avisa uma vez; erro de token (190) pára até alguém trocar o token; erro de limite (4/17/32/613)
pára 60 min; erro de permissão num canal desliga só esse canal 24 h. O estado vive em ESTADO (json).
"""
import argparse
import datetime
import json
import os
import random
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import nucleo as N  # noqa: E402

PORTA = "api-vps"
GRAPH_VERSAO = os.environ.get("META_GRAPH_VERSION", "v21.0")
GRAPH = "https://graph.facebook.com/" + GRAPH_VERSAO
PAGINA_ID = os.environ.get("META_PAGE_ID", "1230974540107256")   # Bora App Guarda (asset_id do Business Suite)
ESTADO = os.environ.get("ROBO_FB_ESTADO", "/opt/robo-facebook/estado.json")
JANELA_BASE_H = 2          # no 1.º arranque, o que tem mais de 2 h fica como 'base' (não se responde a histórico)
MAX_RESPOSTAS_RONDA = 6
PRAZO_RONDA_S = 105        # o cron corre de 2 em 2 min
ERROS_PARA_TRAVAR = 3
CODIGOS_LIMITE = {4, 17, 32, 613, 80001, 80006}
CODIGOS_PERMISSAO = {10, 200, 230, 551, 2018108, 2018278, 3}


class ErroMeta(Exception):
    def __init__(self, status, corpo):
        self.status = status
        self.corpo = corpo
        err = corpo.get("error", {}) if isinstance(corpo, dict) else {}
        self.codigo = err.get("code")
        self.subcodigo = err.get("error_subcode")
        self.mensagem = err.get("message") or str(corpo)[:200]
        super().__init__("Meta HTTP %s código %s: %s" % (status, self.codigo, self.mensagem))


# --------------------------------------------------------------------------- estado e travão
def ler_estado(caminho=ESTADO):
    try:
        return json.load(open(caminho, encoding="utf-8"))
    except (OSError, ValueError):
        return {}


def gravar_estado(e, caminho=ESTADO):
    os.makedirs(os.path.dirname(caminho), exist_ok=True)
    tmp = caminho + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(e, f, ensure_ascii=False, indent=1)
    os.replace(tmp, caminho)


def _ts():
    return time.time()


class Travao:
    """Conta os erros seguidos da Meta e decide quando parar. Tudo no ficheiro de estado."""

    def __init__(self, estado, sb=None):
        self.e = estado
        self.sb = sb
        self.e.setdefault("erros_seguidos", 0)
        self.e.setdefault("parado_ate", 0)
        self.e.setdefault("canais_off", {})

    def parado(self):
        return _ts() < float(self.e.get("parado_ate") or 0)

    def canal_off(self, canal):
        return _ts() < float(self.e["canais_off"].get(canal, 0))

    def ok(self):
        self.e["erros_seguidos"] = 0

    def erro(self, exc, canal=None):
        """Devolve True se a ronda deve parar já."""
        codigo = getattr(exc, "codigo", None)
        if codigo in CODIGOS_PERMISSAO and canal:
            self.e["canais_off"][canal] = _ts() + 24 * 3600
            self._aviso("canal-%s" % canal, "📘 Robô do Facebook: a Meta recusou o canal %s (código %s: %s). Desliguei este canal "
                        "na API por 24 h; vai pelo navegador do PC." % (canal, codigo, getattr(exc, "mensagem", "")[:200]), "INFO")
            N.e2e(self.sb, "travao-canal-%s" % canal, "bloqueado", str(exc)[:500]) if self.sb else None
            return False
        self.e["erros_seguidos"] = int(self.e.get("erros_seguidos") or 0) + 1
        motivo = None
        if codigo == 190:
            self.e["parado_ate"] = _ts() + 365 * 24 * 3600
            motivo = "token inválido ou expirado (190): parado até trocarem o META_PAGE_TOKEN e apagarem %s" % ESTADO
        elif codigo in CODIGOS_LIMITE:
            self.e["parado_ate"] = _ts() + 3600
            motivo = "limite da Meta (código %s): parado 60 min" % codigo
        elif self.e["erros_seguidos"] >= ERROS_PARA_TRAVAR:
            self.e["parado_ate"] = _ts() + 3600
            motivo = "%d erros seguidos da Meta: parado 60 min" % self.e["erros_seguidos"]
        if motivo:
            self._aviso("travao", "📘 Robô do Facebook TRAVOU: %s. Último erro: %s" % (motivo, str(exc)[:300]), "URGENTE")
            if self.sb:
                N.e2e(self.sb, "travao", "bloqueado", "%s | %s" % (motivo, str(exc)[:400]))
            return True
        return False

    def _aviso(self, chave, texto, nivel):
        # Um aviso por motivo a cada 6 h (sem encher o Telegram).
        avisos = self.e.setdefault("avisos", {})
        if _ts() - float(avisos.get(chave, 0)) < 6 * 3600:
            return
        avisos[chave] = _ts()
        if self.sb:
            N.avisar(self.sb, texto, nivel)


# --------------------------------------------------------------------------- Graph
def ler_token():
    t = os.environ.get("META_PAGE_TOKEN")
    if t:
        return t
    for p in N.ENV_PATHS:
        if not os.path.exists(p):
            continue
        for ln in open(p, encoding="utf-8", errors="replace"):
            m = re.match(r"^\s*(?:export\s+)?META_PAGE_TOKEN\s*=\s*(.*)$", ln.strip())
            if m:
                return m.group(1).strip().strip('"').strip("'")
    return ""


class Graph:
    def __init__(self, token, travao, transporte=None):
        self.token = token
        self.travao = travao
        self._t = transporte or self._http

    @staticmethod
    def _http(metodo, url, dados=None, timeout=25):
        corpo = urllib.parse.urlencode(dados).encode("utf-8") if dados is not None else None
        req = urllib.request.Request(url, data=corpo, method=metodo,
                                     headers={"Content-Type": "application/x-www-form-urlencoded"} if corpo else {})
        try:
            with urllib.request.urlopen(req, timeout=timeout) as r:
                return r.status, json.loads(r.read().decode("utf-8") or "{}")
        except urllib.error.HTTPError as e:
            try:
                return e.code, json.loads(e.read().decode("utf-8") or "{}")
            except ValueError:
                return e.code, {}

    def chamar(self, metodo, caminho, params=None, dados=None, canal=None):
        if self.travao.parado():
            raise ErroMeta(0, {"error": {"code": -1, "message": "travão ligado"}})
        p = dict(params or {})
        if metodo == "GET":
            p["access_token"] = self.token
            url = "%s/%s?%s" % (GRAPH, caminho.lstrip("/"), urllib.parse.urlencode(p, safe="{}(),.:"))
            st, j = self._t("GET", url)
        else:
            d = dict(dados or {})
            d["access_token"] = self.token
            st, j = self._t(metodo, "%s/%s" % (GRAPH, caminho.lstrip("/")), d)
        if st != 200 or (isinstance(j, dict) and "error" in j):
            exc = ErroMeta(st, j)
            self.travao.erro(exc, canal)
            raise exc
        self.travao.ok()
        return j


# --------------------------------------------------------------------------- diagnóstico
PERMISSOES_QUERIDAS = ("pages_read_engagement", "pages_manage_engagement", "pages_messaging", "pages_manage_metadata",
                       "pages_show_list", "instagram_basic", "instagram_manage_comments", "instagram_manage_messages")


def diagnostico(g, sb):
    """Lê (só leitura) o que o token deixa fazer. Pára ao 1.º erro grave (o travão conta)."""
    r = {"pagina": PAGINA_ID, "versao": GRAPH_VERSAO}
    try:
        dbg = g.chamar("GET", "debug_token", {"input_token": g.token}).get("data", {})
        r["token"] = {"tipo": dbg.get("type"), "app_id": dbg.get("app_id"), "aplicacao": dbg.get("application"),
                      "valido": dbg.get("is_valid"), "expira": dbg.get("expires_at"), "perfil": dbg.get("profile_id"),
                      "permissoes": dbg.get("scopes", [])}
        r["falta"] = [p for p in PERMISSOES_QUERIDAS if p not in r["token"]["permissoes"]]
    except ErroMeta as e:
        # Com token de Página o debug_token às vezes pede token de app: regista e segue para a leitura da página.
        r["erro_debug_token"] = str(e)
        if g.travao.parado():
            return r
    try:
        me = g.chamar("GET", PAGINA_ID, {"fields": "id,name,instagram_business_account{id,username},connected_instagram_account{id,username}"})
        r["pagina_nome"] = me.get("name")
        r["instagram"] = me.get("instagram_business_account") or me.get("connected_instagram_account") or None
    except ErroMeta as e:
        r["erro_pagina"] = str(e)
        return r
    # O que cada canal consegue (uma chamada pequena cada; erro de permissão desliga o canal 24 h, sem travar).
    for canal, caminho, params in (
            ("facebook_comentario", PAGINA_ID + "/feed", {"limit": "1", "fields": "id"}),
            ("facebook_messenger", PAGINA_ID + "/conversations", {"platform": "messenger", "limit": "1", "fields": "id"})):
        try:
            g.chamar("GET", caminho, params, canal=canal)
            r.setdefault("canais", {})[canal] = "consegue ler"
        except ErroMeta as e:
            r.setdefault("canais", {})[canal] = "recusado: %s" % str(e)[:200]
    if r.get("instagram"):
        ig = r["instagram"]["id"]
        for canal, caminho, params in (
                ("instagram_comentario", ig + "/media", {"limit": "1", "fields": "id"}),
                ("instagram_dm", PAGINA_ID + "/conversations", {"platform": "instagram", "limit": "1", "fields": "id"})):
            try:
                g.chamar("GET", caminho, params, canal=canal)
                r["canais"][canal] = "consegue ler"
            except ErroMeta as e:
                r["canais"][canal] = "recusado: %s" % str(e)[:200]
    else:
        r.setdefault("canais", {})["instagram"] = "página sem conta do Instagram associada"
    N.e2e(sb, "bloco0-token-meta", "ok" if not r.get("falta") else "info", json.dumps(r, ensure_ascii=False))
    return r


# --------------------------------------------------------------------------- leitura
def _velho(quando, horas):
    try:
        t = datetime.datetime.strptime(quando[:19], "%Y-%m-%dT%H:%M:%S").replace(tzinfo=datetime.timezone.utc)
    except (TypeError, ValueError):
        return False
    return N.agora() - t > datetime.timedelta(hours=horas)


def ler_comentarios_pagina(g):
    """Comentários das 10 publicações mais recentes, sem resposta da página e que não são da página."""
    j = g.chamar("GET", PAGINA_ID + "/feed", {
        "limit": "10",
        "fields": "id,message,permalink_url,created_time,"
                  "comments.limit(50).order(reverse_chronological)"
                  "{id,from,message,created_time,permalink_url,comments.limit(25){from}}"}, canal="facebook_comentario")
    out = []
    for p in j.get("data", []):
        for c in (p.get("comments") or {}).get("data", []):
            de = c.get("from") or {}
            if de.get("id") == PAGINA_ID:
                continue          # a própria página
            if any((x.get("from") or {}).get("id") == PAGINA_ID for x in (c.get("comments") or {}).get("data", [])):
                continue          # já respondido pela página (à mão ou pelo robô)
            out.append({
                "canal": "facebook_comentario", "id_externo": c["id"], "autor": de.get("name"), "autor_id": de.get("id"),
                "texto": c.get("message") or "", "link": c.get("permalink_url") or p.get("permalink_url"),
                "publicacao": (p.get("message") or "")[:500], "recebido_em": c.get("created_time"),
                "fio": N.fio_de("facebook_comentario", publicacao=p["id"], autor=de.get("id") or de.get("name")),
            })
    return out


def ler_conversas(g, plataforma, ig_id=None):
    """Messenger ou Instagram: conversas cuja ÚLTIMA mensagem é da pessoa (sem resposta da página)."""
    canal = "facebook_messenger" if plataforma == "messenger" else "instagram_dm"
    j = g.chamar("GET", PAGINA_ID + "/conversations", {
        "platform": plataforma, "limit": "15",
        "fields": "id,link,updated_time,participants,messages.limit(6){id,from,message,created_time}"}, canal=canal)
    out = []
    for conv in j.get("data", []):
        msgs = (conv.get("messages") or {}).get("data", [])   # mais recente primeiro
        if not msgs:
            continue
        ultima = msgs[0]
        de = ultima.get("from") or {}
        nossos = {PAGINA_ID, ig_id} - {None}
        if de.get("id") in nossos:
            continue
        # Junta as mensagens seguidas da pessoa desde a última resposta da página.
        seguidas = []
        for m in msgs:
            if (m.get("from") or {}).get("id") in nossos:
                break
            seguidas.append(m)
        texto = "\n".join((m.get("message") or "").strip() for m in reversed(seguidas) if (m.get("message") or "").strip())
        out.append({
            "canal": canal, "id_externo": ultima["id"], "autor": de.get("name") or de.get("username"), "autor_id": de.get("id"),
            "texto": texto or ultima.get("message") or "", "link": ("https://business.facebook.com" + conv["link"])
            if str(conv.get("link", "")).startswith("/") else conv.get("link"),
            "recebido_em": ultima.get("created_time"), "fio": N.fio_de(canal, conversa=conv["id"]),
            "detalhe": {"conversa_meta": conv["id"], "psid": de.get("id")},
        })
    return out


def ler_comentarios_instagram(g, ig_id, ig_username):
    j = g.chamar("GET", ig_id + "/media", {
        "limit": "10", "fields": "id,caption,permalink,comments.limit(50){id,text,username,timestamp,from,replies{username}}"},
        canal="instagram_comentario")
    out = []
    for p in j.get("data", []):
        for c in (p.get("comments") or {}).get("data", []):
            if c.get("username") == ig_username:
                continue
            if any(x.get("username") == ig_username for x in (c.get("replies") or {}).get("data", [])):
                continue
            out.append({
                "canal": "instagram_comentario", "id_externo": c["id"], "autor": c.get("username"),
                "autor_id": (c.get("from") or {}).get("id"), "texto": c.get("text") or "", "link": p.get("permalink"),
                "publicacao": (p.get("caption") or "")[:500], "recebido_em": c.get("timestamp"),
                "fio": N.fio_de("instagram_comentario", publicacao=p["id"], autor=c.get("username")),
            })
    return out


# --------------------------------------------------------------------------- envio
def enviar(g, saida, entrada):
    """Publica a resposta e LÊ DE VOLTA. Devolve (confirmado, id_externo)."""
    canal = saida["canal"]
    texto = saida["texto"]
    alvo = (entrada or {}).get("id_externo") or (saida.get("detalhe") or {}).get("id_externo_entrada")
    if canal == "facebook_comentario":
        novo = g.chamar("POST", "%s/comments" % alvo, dados={"message": texto}, canal=canal)
        lido = g.chamar("GET", novo["id"], {"fields": "message"}, canal=canal)
        return (lido.get("message") or "").strip() == texto.strip(), novo["id"]
    if canal == "instagram_comentario":
        novo = g.chamar("POST", "%s/replies" % alvo, dados={"message": texto}, canal=canal)
        lido = g.chamar("GET", novo["id"], {"fields": "text"}, canal=canal)
        return (lido.get("text") or "").strip() == texto.strip(), novo["id"]
    if canal in ("facebook_messenger", "instagram_dm"):
        det = (entrada or {}).get("detalhe") or {}
        psid = det.get("psid") or (entrada or {}).get("autor_id") or saida.get("autor_id")
        if not psid:
            raise ErroMeta(0, {"error": {"code": -2, "message": "sem psid da pessoa"}})
        r = g.chamar("POST", PAGINA_ID + "/messages", dados={
            "recipient": json.dumps({"id": psid}), "messaging_type": "RESPONSE",
            "message": json.dumps({"text": texto}, ensure_ascii=False)}, canal=canal)
        mid = r.get("message_id")
        conv = det.get("conversa_meta")
        if not conv or not mid:
            return False, mid
        j = g.chamar("GET", conv, {"fields": "messages.limit(5){id,message}"}, canal=canal)
        vistos = (j.get("messages") or {}).get("data", [])
        return any(m.get("id") == mid or (m.get("message") or "").strip() == texto.strip() for m in vistos), mid
    raise ErroMeta(0, {"error": {"code": -3, "message": "canal %s não vai pela API" % canal}})


# --------------------------------------------------------------------------- ronda
def ronda(sb, g, estado, ensaio=False):
    t_fim = time.monotonic() + PRAZO_RONDA_S
    defs = N.definicoes(sb)
    resumo = {"lidos": 0, "novos": 0, "base": 0, "decididos": 0, "enviados": 0, "erros": []}
    primeira = not estado.get("base_feita")
    candidatos = []
    leituras = [("facebook_comentario", lambda: ler_comentarios_pagina(g)),
                ("facebook_messenger", lambda: ler_conversas(g, "messenger"))]
    ig = estado.get("instagram") or {}
    if ig.get("id"):
        leituras += [("instagram_comentario", lambda: ler_comentarios_instagram(g, ig["id"], ig.get("username"))),
                     ("instagram_dm", lambda: ler_conversas(g, "instagram", ig["id"]))]
    for canal, ler in leituras:
        if g.travao.parado() or g.travao.canal_off(canal):
            continue
        try:
            candidatos += ler()
        except ErroMeta as e:
            resumo["erros"].append("%s: %s" % (canal, str(e)[:160]))
            if g.travao.parado():
                break
    resumo["lidos"] = len(candidatos)
    for canal in N.CANAIS:
        dos = [c for c in candidatos if c["canal"] == canal]
        conhecidos = N.ja_conhecidos(sb, canal, [c["id_externo"] for c in dos]) if dos else set()
        for c in dos:
            if c["id_externo"] in conhecidos:
                continue
            base = primeira and _velho(c.get("recebido_em"), JANELA_BASE_H)
            c["teste"] = ensaio
            if N.registar_entrada(sb, c, PORTA, estado="base" if base else "novo"):
                resumo["base" if base else "novos"] += 1
    if primeira:
        estado["base_feita"] = N.agora_iso()
    # Decidir (novas e as que ficaram à espera há pouco).
    for ent in N.por_decidir(sb, PORTA):
        if time.monotonic() > t_fim:
            break
        r = N.decidir(sb, ent, PORTA, defs)
        resumo["decididos"] += 1
        if r["estado"] == "erro":
            resumo["erros"].append("cérebro: %s" % r["motivo"])
    # Enviar (as do robô e as que o Danilo escreveu no painel para esta porta).
    if not ensaio:
        enviadas = 0
        for s in N.saidas_pendentes(sb, PORTA):
            if time.monotonic() > t_fim or enviadas >= MAX_RESPOSTAS_RONDA or g.travao.parado():
                break
            if s.get("teste"):
                continue
            if g.travao.canal_off(s["canal"]):
                continue
            ent = N.entrada_de(sb, s)
            try:
                ok, mid = enviar(g, s, ent)
                N.saida_enviada(sb, s, ok, id_externo=mid)
                resumo["enviados"] += 1
                enviadas += 1
                time.sleep(random.uniform(6, 18))   # ritmo humano
            except ErroMeta as e:
                N.saida_enviada(sb, s, False, erro=str(e))
                resumo["erros"].append("envio %s: %s" % (s["id"], str(e)[:160]))
    return resumo


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--diagnostico", action="store_true")
    ap.add_argument("--ensaio", action="store_true")
    a = ap.parse_args()
    sb = N.Supa()
    estado = ler_estado()
    travao = Travao(estado, sb)
    token = ler_token()
    if not token:
        N.e2e(sb, "vps-sem-token", "bloqueado", "META_PAGE_TOKEN não encontrado no ambiente nem nos .env")
        print("sem META_PAGE_TOKEN")
        return 2
    g = Graph(token, travao)
    try:
        if a.diagnostico or not estado.get("diagnostico_em"):
            r = diagnostico(g, sb)
            estado["diagnostico_em"] = N.agora_iso()
            estado["instagram"] = r.get("instagram") or {}
            print(json.dumps(r, ensure_ascii=False, indent=1))
            if a.diagnostico:
                return 0
        if travao.parado():
            print("travão ligado até", datetime.datetime.fromtimestamp(estado["parado_ate"]).isoformat())
            return 0
        r = ronda(sb, g, estado, ensaio=a.ensaio)
        estado["ultima_ronda"] = {"quando": N.agora_iso(), **r}
        linha = "ronda: lidos=%(lidos)s novos=%(novos)s base=%(base)s decididos=%(decididos)s enviados=%(enviados)s" % r
        if r["erros"]:
            linha += " erros=" + " | ".join(r["erros"])[:600]
        if r["novos"] or r["enviados"] or r["erros"] or r["base"]:
            N.e2e(sb, "vps-ronda" + ("-ensaio" if a.ensaio else ""), "erro" if r["erros"] else "ok", linha)
        print(linha)
        return 0
    finally:
        gravar_estado(estado)


if __name__ == "__main__":
    sys.exit(main())

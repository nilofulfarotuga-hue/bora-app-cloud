#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""servidor_facebook.py — a porta "navegador-pc" do robô da página Bora App Guarda (missão robo-facebook-2026-12-14).

Corre no PC do Danilo (127.0.0.1:8793; a 8790 é do WhatsApp, a 8791 das chamadas, a 8792 do Motor Bora). A extensão
vigia-facebook-bora lê a caixa de entrada do Business Suite no Chrome (perfil Default, o da sessão do Facebook) num
separador SÓ dela e manda aqui cada conversa com mensagem nova; daqui segue para o cérebro voz-cerebro (o mesmo do
WhatsApp) e a resposta volta para a extensão escrever. A extensão só diz "enviado" depois de VER a resposta na
conversa (visto=true); sem isso fica 'enviado' e volta a ser conferida.

Endpoints:
  GET  /saude       versão, se o robô está ligado, há quanto tempo a extensão não fala, se a base já foi feita
  POST /evento      {canal, chave, autor, texto, link, grupo, publicacao, contexto:[[papel,texto]], ja_respondido,
                     antigo, teste} -> {acao: responder|nada, saida:{id,texto}?, estado}
  GET  /pendentes   saídas por enviar desta porta (do robô e as que o Danilo escreveu no painel)
  POST /enviado     {id, ok, visto, erro}
  POST /base        {feita: true}  (1.º arranque: o histórico fica como 'base', nunca se responde)
  POST /log         {linha}        POST /e2e {passo, estado, detalhe}
  POST /diagnostico {ecra}         grava o retrato do ecrã em diagnostico-ecra.json (para afinar os seletores)

Arranque: tarefa agendada CerebroFacebookBora (guardiao-facebook.ps1) ao iniciar sessão e de 2 em 2 min se cair.
"""
import datetime
import json
import os
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

AQUI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, AQUI)
import nucleo as N  # noqa: E402

VERSAO = "fb1-2026-12-14"
PORTA_HTTP = int(os.environ.get("ROBO_FB_PORT", "8793"))
PORTA = "navegador-pc"
LOG = os.path.join(AQUI, "robo-facebook-log.jsonl")
ESTADO = os.path.join(AQUI, "estado-pc.json")
DIAG = os.path.join(AQUI, "diagnostico-ecra.json")

_lock = threading.Lock()
_estado = {"ultimo_contacto": 0.0, "base_feita": False}


def registar(obj):
    obj = dict(obj)
    obj["ts"] = datetime.datetime.now().isoformat(timespec="seconds")
    try:
        with _lock, open(LOG, "a", encoding="utf-8") as f:
            f.write(json.dumps(obj, ensure_ascii=False) + "\n")
    except OSError:
        pass


def ler_estado():
    try:
        _estado.update(json.load(open(ESTADO, encoding="utf-8")))
    except (OSError, ValueError):
        pass


def gravar_estado():
    try:
        with open(ESTADO + ".tmp", "w", encoding="utf-8") as f:
            json.dump(_estado, f)
        os.replace(ESTADO + ".tmp", ESTADO)
    except OSError:
        pass


class Robo:
    """A lógica dos endpoints, separada do HTTP (os testes chamam-na direto com um Supabase de brincar)."""

    def __init__(self, sb):
        self.sb = sb
        self._decidir_lock = threading.Lock()

    def evento(self, ev):
        canal = ev.get("canal")
        if canal not in N.CANAIS:
            return {"acao": "nada", "estado": "canal-desconhecido"}
        texto = (ev.get("texto") or "").strip()
        chave = str(ev.get("chave") or ev.get("link") or "")[:200]
        autor = (ev.get("autor") or "").strip()
        if canal in ("facebook_messenger", "instagram_dm"):
            fio = N.fio_de(canal, conversa=chave or autor)
        else:
            fio = N.fio_de(canal, publicacao=chave or ev.get("publicacao"), autor=autor)
        item = {
            "canal": canal, "fio": fio, "id_externo": N.assinatura(canal, chave, autor, texto), "autor": autor,
            "texto": texto, "link": ev.get("link"), "grupo": ev.get("grupo"), "publicacao": ev.get("publicacao"),
            "recebido_em": ev.get("recebido_em"), "teste": bool(ev.get("teste")),
            "detalhe": {"quando_no_ecra": ev.get("quando"), "chave_ecra": chave},
        }
        if ev.get("ja_respondido"):
            estado = "ja-respondido"
        elif ev.get("antigo") or not _estado.get("base_feita"):
            estado = "base"
        else:
            estado = "novo"
        nova = N.registar_entrada(self.sb, item, PORTA, estado=estado)
        if not nova:
            # Já conhecida: se ficou uma saída por enviar (a extensão não confirmou), devolve-a outra vez.
            r = self.sb.get(N.TABELA, {"select": "id,estado", "canal": "eq." + canal, "direcao": "eq.entrada",
                                       "id_externo": "eq." + item["id_externo"]})
            if r:
                pend = self.sb.get(N.TABELA, {"select": "id,texto", "direcao": "eq.saida", "resposta_a": "eq.%s" % r[0]["id"],
                                              "estado": "eq.pendente-envio"})
                if pend:
                    return {"acao": "responder", "saida": pend[0], "estado": "pendente"}
                return {"acao": "nada", "estado": r[0]["estado"]}
            return {"acao": "nada", "estado": "conhecida"}
        registar({"evento": "entrada", "canal": canal, "autor": autor, "estado": estado, "id": nova["id"]})
        if estado != "novo":
            return {"acao": "nada", "estado": estado}
        contexto = [[p, t] for p, t in (ev.get("contexto") or []) if p in ("user", "assistant") and str(t).strip()]
        with self._decidir_lock:
            r = N.decidir(self.sb, nova, PORTA, contexto_ecra=contexto or None)
        registar({"evento": "decisao", "id": nova["id"], "estado": r["estado"], "motivo": r.get("motivo")})
        if r.get("saida"):
            return {"acao": "responder", "saida": {"id": r["saida"]["id"], "texto": r["saida"]["texto"]}, "estado": r["estado"]}
        return {"acao": "nada", "estado": r["estado"], "motivo": r.get("motivo")}

    def pendentes(self):
        out = []
        for s in N.saidas_pendentes(self.sb, PORTA):
            if s.get("teste") and s.get("quem") == "robo":
                continue
            out.append({"id": s["id"], "canal": s["canal"], "texto": s["texto"], "link": s.get("link"),
                        "autor": s.get("autor"), "quem": s.get("quem")})
        return out

    def enviado(self, d):
        r = self.sb.get(N.TABELA, {"select": "*", "id": "eq.%s" % int(d.get("id"))})
        if not r:
            return {"ok": False, "erro": "saida desconhecida"}
        s = r[0]
        if d.get("ok"):
            estado = N.saida_enviada(self.sb, s, bool(d.get("visto")))
        else:
            estado = N.saida_enviada(self.sb, s, False, erro=d.get("erro") or "a extensão não conseguiu enviar")
        registar({"evento": "enviado", "id": s["id"], "estado": estado, "visto": bool(d.get("visto"))})
        return {"ok": True, "estado": estado}


ROBO = None


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def _json(self, obj, code=200):
        corpo = json.dumps(obj, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(corpo)))
        self.end_headers()
        self.wfile.write(corpo)

    def _corpo(self):
        n = int(self.headers.get("Content-Length") or 0)
        if n > 2_000_000:
            raise ValueError("corpo grande demais")
        return json.loads(self.rfile.read(n).decode("utf-8") or "{}") if n else {}

    def _contacto(self):
        _estado["ultimo_contacto"] = time.time()

    def do_GET(self):
        try:
            if self.path.startswith("/saude"):
                defs = N.definicoes(ROBO.sb)
                calada = time.time() - _estado["ultimo_contacto"] if _estado["ultimo_contacto"] else None
                return self._json({"ok": True, "versao": VERSAO, "porta": PORTA, "robo_ligado": defs["ligado"],
                                   "canais": defs["canais"], "base_feita": _estado.get("base_feita"),
                                   "extensao_calada_s": round(calada) if calada is not None else None})
            if self.path.startswith("/pendentes"):
                self._contacto()
                return self._json(ROBO.pendentes())
            return self._json({"erro": "caminho desconhecido"}, 404)
        except Exception as e:  # noqa: BLE001
            registar({"evento": "http-erro", "caminho": self.path, "erro": "%s: %s" % (type(e).__name__, str(e)[:300])})
            return self._json({"erro": str(e)[:300]}, 500)

    def do_POST(self):
        try:
            d = self._corpo()
            self._contacto()
            if self.path.startswith("/evento"):
                return self._json(ROBO.evento(d))
            if self.path.startswith("/enviado"):
                return self._json(ROBO.enviado(d))
            if self.path.startswith("/base"):
                _estado["base_feita"] = bool(d.get("feita", True))
                gravar_estado()
                N.e2e(ROBO.sb, "pc-base-feita", "ok", "1.º arranque da extensão: o que estava no ecrã ficou como 'base'", "pc")
                return self._json({"ok": True})
            if self.path.startswith("/log"):
                registar({"evento": "extensao", "linha": str(d.get("linha"))[:2000]})
                return self._json({"ok": True})
            if self.path.startswith("/e2e"):
                N.e2e(ROBO.sb, str(d.get("passo"))[:80], str(d.get("estado") or "info")[:30], d.get("detalhe"), "pc")
                return self._json({"ok": True})
            if self.path.startswith("/diagnostico"):
                with open(DIAG, "w", encoding="utf-8") as f:
                    json.dump({"quando": N.agora_iso(), "ecra": d.get("ecra")}, f, ensure_ascii=False, indent=1)
                return self._json({"ok": True, "ficheiro": DIAG})
            return self._json({"erro": "caminho desconhecido"}, 404)
        except Exception as e:  # noqa: BLE001
            registar({"evento": "http-erro", "caminho": self.path, "erro": "%s: %s" % (type(e).__name__, str(e)[:300])})
            return self._json({"erro": str(e)[:300]}, 500)


def main():
    global ROBO
    ler_estado()
    ROBO = Robo(N.Supa())
    srv = ThreadingHTTPServer(("127.0.0.1", PORTA_HTTP), Handler)   # bind: se a porta estiver ocupada, falha aqui
    registar({"evento": "arranque", "versao": VERSAO, "porta": PORTA_HTTP})
    try:
        srv.serve_forever()
    finally:
        gravar_estado()


if __name__ == "__main__":
    main()

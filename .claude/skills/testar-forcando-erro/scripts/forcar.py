#!/usr/bin/env python3
"""Conduz a web publicada do Bora por passos, com as GRAVACOES BLOQUEADAS no navegador (nada chega a producao).

  python forcar.py --saida <pasta> PASSO [PASSO ...]
Passos:
  tocar:TEXTO     toca no elemento com esse texto (rola ate o achar; "=TEXTO" pede o texto exato)
  talvez:TEXTO    o mesmo, mas nao e' erro se nao existir
  escrever:VALOR  escreve no campo com o foco (tocar no campo antes); escrever: sozinho deixa vazio
  limpar          apaga o campo com o foco
  voltar          botao de voltar do navegador
  recarregar      recarrega a pagina a meio
  ir:/caminho     abre um caminho da app
  duplo:TEXTO     dois toques seguidos no mesmo botao (duplo envio)
  rolar:PIXEIS    rola o ecra (negativo sobe)
  xy:X,Y          toca numa coordenada
  esperar:SEG     espera
  foto:NOME       captura NOME.png e escreve os textos do ecra
Saida: capturas, registo.json e, no fim, as gravacoes que a app TENTOU fazer (bloqueadas) e os erros de consola."""
import argparse
import json
import pathlib
import re
import sys

from playwright.sync_api import sync_playwright

sys.stdout.reconfigure(encoding="utf-8", errors="replace")
URL = "https://app.boraguarda.com"
# Leituras que sao POST por natureza (RPC/Edge de consulta). Tudo o resto que nao seja GET para o Supabase e' bloqueado.
LEITURA = re.compile(r"/rest/v1/rpc/((get_|list_|search_|is_|has_|check_|calc|quote|my_|public_|nearby)|[a-z_]*(_estado|_config|_regras|_resumo|_ativos|_uso|_disponiveis|_slots|mais_pedidos|_lista|_info|_para_mim|_cliente|_opcoes|_for_store|_promotions|_livres|_maior_18|mais_pedidas|_quote|_quote_at|_ler)(\?|$))", re.I)
TEXTOS = """() => [...document.querySelectorAll('flt-semantics, flt-semantics input, flt-semantics textarea')]
  .map(e => (e.getAttribute('aria-label') || e.value || (e.children.length ? '' : e.innerText) || '').trim())
  .filter(t => t && t.length < 220)"""
ACHAR = """([texto, exato]) => {
  const els = [...document.querySelectorAll('flt-semantics, flt-semantics input, flt-semantics textarea')].filter(e => {
    const t = (e.getAttribute('aria-label') || e.innerText || '').trim();
    return exato ? t === texto : t.toLowerCase().includes(texto.toLowerCase()); });
  const c = els.map(e => e.getBoundingClientRect()).filter(r => r.width > 0 && r.height > 0)
    .sort((a, b) => a.width * a.height - b.width * b.height);
  return c.length ? {x: c[0].x + c[0].width / 2, y: c[0].y + c[0].height / 2} : null; }"""


class Sessao:
    def __init__(self, pw, saida, largura=412, altura=915):
        self.saida = pathlib.Path(saida)
        self.saida.mkdir(parents=True, exist_ok=True)
        self.bloqueadas, self.erros, self.registo = [], [], []
        self.alt = altura
        self.b = pw.chromium.launch()
        self.c = self.b.new_context(viewport={"width": largura, "height": altura}, locale="pt-PT",
                                    timezone_id="Europe/Lisbon")
        self.p = self.c.new_page()
        self.p.on("console", lambda m: self.erros.append(m.text[:300]) if m.type == "error" else None)
        self.p.on("pageerror", lambda e: self.erros.append("EXCECAO " + str(e)[:300]))
        self.p.on("response", lambda r: self.erros.append("HTTP %d %s" % (r.status, r.url.split("?")[0]))
                  if r.status >= 400 and "supabase" in r.url else None)
        self.c.route(re.compile(r"supabase\.co/|stripe\.com/"), self._guarda)

    def _guarda(self, rota):
        q = rota.request
        if q.method in ("GET", "HEAD", "OPTIONS") or LEITURA.search(q.url):
            return rota.continue_()
        self.bloqueadas.append({"metodo": q.method, "url": q.url.split("?")[0], "corpo": (q.post_data or "")[:600]})
        return rota.abort()

    def abrir(self, caminho="/"):
        self.p.goto(URL + caminho, wait_until="load", timeout=90000)
        self.p.wait_for_timeout(15000)
        self._semantica()

    def _semantica(self):
        self.p.evaluate("() => { const e = document.querySelector('flt-semantics-placeholder'); if (e) e.click(); }")
        self.p.wait_for_timeout(1500)

    def textos(self):
        vistos = []
        for t in self.p.evaluate(TEXTOS):
            if t not in vistos:
                vistos.append(t)
        return vistos

    def achar(self, texto):
        exato = texto.startswith("=")
        alvo = texto[1:] if exato else texto
        for _ in range(10):
            c = self.p.evaluate(ACHAR, [alvo, exato])
            if c and 60 < c["y"] < self.alt - 8:
                return c
            self.p.mouse.move(206, 480)
            self.p.mouse.wheel(0, 420 if not c else (c["y"] - self.alt / 2))
            self.p.wait_for_timeout(800)
        return self.p.evaluate(ACHAR, [alvo, exato])

    def passo(self, s):
        op, _, v = s.partition(":")
        ok = True
        if op in ("tocar", "talvez", "duplo"):
            c = self.achar(v)
            ok = bool(c)
            if c:
                self.p.mouse.click(c["x"], c["y"])
                if op == "duplo":
                    self.p.wait_for_timeout(80)
                    self.p.mouse.click(c["x"], c["y"])
                self.p.wait_for_timeout(3000)
        elif op == "escrever":
            self.p.keyboard.type(v, delay=25)
            self.p.wait_for_timeout(600)
        elif op == "limpar":
            self.p.keyboard.press("Control+A")
            self.p.keyboard.press("Delete")
        elif op == "voltar":
            self.p.go_back()
            self.p.wait_for_timeout(3000)
        elif op == "recarregar":
            self.p.reload(wait_until="load")
            self.p.wait_for_timeout(15000)
            self._semantica()
        elif op == "ir":
            self.abrir(v)
        elif op == "rolar":
            self.p.mouse.move(206, 480)
            self.p.mouse.wheel(0, int(v))
            self.p.wait_for_timeout(1200)
        elif op == "xy":
            x, y = v.split(",")
            self.p.mouse.click(float(x), float(y))
            self.p.wait_for_timeout(2500)
        elif op == "esperar":
            self.p.wait_for_timeout(int(float(v) * 1000))
        elif op == "foto":
            self.p.screenshot(path=str(self.saida / (v + ".png")))
            print("FOTO", v, json.dumps(self.textos()[:60], ensure_ascii=False))
        else:
            raise SystemExit("passo desconhecido: " + s)
        self.registo.append({"passo": s, "ok": ok})
        if not ok:
            print("NAO ACHEI" if op != "talvez" else "(nao havia)", v)
        return ok or op == "talvez"

    def fechar(self):
        ignorar = re.compile(r"cloudflareinsights|firebase|google-analytics|ERR_FAILED|Failed to load resource", re.I)
        erros = [e for e in dict.fromkeys(self.erros) if not ignorar.search(e)]
        (self.saida / "registo.json").write_text(json.dumps(
            {"passos": self.registo, "bloqueadas": self.bloqueadas, "erros": erros}, ensure_ascii=False, indent=1), encoding="utf-8")
        print("GRAVACOES TENTADAS (bloqueadas):", len(self.bloqueadas))
        for g in self.bloqueadas:
            print("  ", g["metodo"], g["url"].split(".co")[-1], g["corpo"][:160])
        print("ERROS:", len(erros))
        for e in erros[:12]:
            print("  ", e[:220])
        self.b.close()


def main():
    a = argparse.ArgumentParser()
    a.add_argument("--saida", required=True)
    a.add_argument("--inicio", default="/")
    a.add_argument("passos", nargs="+")
    o = a.parse_args()
    with sync_playwright() as pw:
        s = Sessao(pw, o.saida)
        falhou = False
        try:
            s.abrir(o.inicio)
            for x in o.passos:
                if not s.passo(x):
                    falhou = True
                    s.passo("foto:paragem")
                    break
        finally:
            s.fechar()
    sys.exit(2 if falhou else 0)


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Camada animada (HyperFrames) por cima do corte ffmpeg+whisper: titulo de abertura animado e legendas
com a palavra dita a acender. Desenha no Chrome invisivel do proprio PC, sem GPU, sem rede para a HeyGen
(telemetria desligada), sem custo. Sai um MOV transparente que o editar.py (--animado) poe por cima.

Uso direto:
  python animar.py --legendas pasta/legendas.json --gancho "Frase" --largura 1080 --altura 1920 \
                   --duracao 14.81 --saida pasta/camada-9x16.mov

Precisa do HyperFrames instalado em C:/BoraLocal/ferramentas/hyperframes (npm, por projeto) ou noutra
pasta dada em HYPERFRAMES_DIR. Corre em modo de pouca memoria (1 processo); abaixo de 400 MB livres recusa.
"""
import argparse
import html
import json
import os
import shutil
import subprocess
import sys

if hasattr(sys.stdout, "reconfigure"):
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")

HF_DIR = os.environ.get("HYPERFRAMES_DIR", "C:/BoraLocal/ferramentas/hyperframes")
RAM_MIN_MB = 400  # medido a 15/12: render em --low-memory-mode correu com ~300 MB livres
VERDE, LARANJA = "#16A34A", "#F97316"


def palavras_do_bloco(b):
    """Tempo de cada palavra: usa b['palavras'] se o editar.py o gravou; senao reparte pelo n.o de letras."""
    ps = b["texto"].split()
    pw = b.get("palavras") or []
    if len(pw) == len(ps):  # texto corrigido a mao com o mesmo n.o de palavras: guarda os tempos do whisper
        return [(p, w["i"], w["f"]) for p, w in zip(ps, pw)]
    total = sum(len(p) for p in ps) or 1
    t, out = b["i"], []
    for p in ps:
        d = (b["f"] - b["i"]) * len(p) / total
        out.append((p, t, t + d))
        t += d
    return out


def composicao(blocos, gancho, w, h, dur, gsap_src):
    vertical = h > w
    # 9:16: o fundo da legenda fica pelo menos 672 px acima do fundo (zona segura do Reels/TikTok)
    base_leg = h - (672 if vertical else 110)
    tam_leg = 74 if vertical else 64
    tam_tit = 84 if vertical else 76
    grupos, js = [], []
    for k, b in enumerate(blocos):
        ws = palavras_do_bloco(b)
        # sem espacos entre spans: a margem de cada palavra faz o espaco, e nao some quando a palavra cresce
        spans = "".join('<span class="w" id="w%d_%d">%s</span>' % (k, j, html.escape(p)) for j, (p, _, _) in enumerate(ws))
        grupos.append('<div class="g" id="g%d">%s</div>' % (k, spans))
        ini = max(0.12, b["i"] - 0.05)
        fim = max(ini + 0.3, b["f"])
        js.append('tl.fromTo("#g%d",{opacity:0,y:28,scale:0.94},{opacity:1,y:0,scale:1,duration:0.18,ease:"back.out(2)"},%.3f);'
                  % (k, ini))
        for j, (_, a, z) in enumerate(ws):
            js.append('tl.set("#w%d_%d",{className:"w is-on"},%.3f);tl.set("#w%d_%d",{className:"w is-done"},%.3f);'
                      % (k, j, a, k, j, max(a + 0.05, z)))
        js.append('tl.to("#g%d",{opacity:0,duration:0.1,ease:"power2.in"},%.3f);tl.set("#g%d",{visibility:"hidden"},%.3f);'
                  % (k, fim - 0.1, k, fim))
    titulo = ""
    if gancho:
        titulo = '<div id="tit"><span>%s</span></div>' % html.escape(gancho)
        js.insert(0, 'tl.fromTo("#tit",{opacity:0,y:-60,scale:0.8},{opacity:1,y:0,scale:1,duration:0.45,ease:"back.out(1.8)"},0.1);'
                     'tl.fromTo("#tit span",{backgroundSize:"0%% 100%%"},{backgroundSize:"100%% 100%%",duration:0.4,ease:"power2.out"},0.2);'
                     'tl.to("#tit",{opacity:0,y:-30,duration:0.25,ease:"power2.in"},%.3f);tl.set("#tit",{visibility:"hidden"},%.3f);'
                     % (min(2.75, dur - 0.3), min(3.0, dur)))
    return """<!doctype html>
<html><head><meta charset="utf-8">
<link rel="preconnect" href="https://fonts.googleapis.com">
<link href="https://fonts.googleapis.com/css2?family=Inter:wght@800;900&display=block" rel="stylesheet">
<script src="%(gsap)s"></script>
<style>
html,body{margin:0;background:transparent}
#root{position:relative;width:%(w)dpx;height:%(h)dpx;overflow:hidden;background:transparent;
  font-family:Inter,"Segoe UI",Arial,sans-serif;font-weight:900}
#tit{position:absolute;left:0;right:0;top:%(topo)dpx;text-align:center;opacity:0}
#tit span{display:inline-block;max-width:%(maxw)dpx;padding:22px 40px;border-radius:22px;color:#fff;
  font-size:%(tt)dpx;line-height:1.08;letter-spacing:-1px;
  background:linear-gradient(%(verde)s,%(verde)s) no-repeat left/0%% 100%%;box-shadow:0 10px 0 rgba(0,0,0,.25)}
.g{position:absolute;left:0;right:0;bottom:%(fundo)dpx;text-align:center;padding:0 70px;opacity:0;
  font-size:%(tl)dpx;line-height:1.15;color:#fff;overflow:visible;
  text-shadow:0 0 6px #000,0 4px 0 #000,0 -2px 0 #000,3px 0 0 #000,-3px 0 0 #000}
.w{display:inline-block;transition:none;margin:0 .16em}
.w.is-on{color:%(laranja)s}
.w.is-done{color:#fff}
</style></head>
<body>
<div id="root" data-composition-id="root" data-width="%(w)d" data-height="%(h)d" data-duration="%(dur).3f">
%(titulo)s
%(grupos)s
</div>
<script>
const tl = gsap.timeline({paused:true});
%(js)s
tl.set({}, {}, %(dur).3f);
window.__timelines = window.__timelines || {};
window.__timelines["root"] = tl;
</script>
</body></html>
""" % {"gsap": gsap_src, "w": w, "h": h, "dur": dur, "topo": int(h * (0.11 if vertical else 0.07)),
       "maxw": int(w * 0.84), "tt": tam_tit, "tl": tam_leg, "fundo": h - base_leg, "verde": VERDE,
       "laranja": LARANJA, "titulo": titulo, "grupos": "\n".join(grupos), "js": "\n".join(js)}


def ram_livre_mb():
    try:
        sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
        from editar import ram_livre_mb as r
        return r()
    except Exception:
        return -1


def render(blocos, gancho, w, h, dur, saida, qualidade="looks"):
    livre = ram_livre_mb()
    if 0 <= livre < RAM_MIN_MB:
        sys.exit("ERRO: so ha %d MB de RAM livre; a camada animada pede %d. Fecha algo ou corre sem --animado."
                 % (livre, RAM_MIN_MB))
    hf = os.path.join(HF_DIR, "node_modules", ".bin", "hyperframes.cmd" if os.name == "nt" else "hyperframes")
    if not os.path.exists(hf):
        sys.exit("ERRO: HyperFrames nao esta em %s (npm install hyperframes nessa pasta)" % HF_DIR)
    gsaps = sorted(d for d in os.listdir(os.path.join(HF_DIR, "node_modules/hyperframes/dist/vendor/npm"))
                   if d.startswith("gsap@"))
    proj = os.path.join(os.path.dirname(os.path.abspath(saida)), "hyperframes-%dx%d" % (w, h))
    os.makedirs(proj, exist_ok=True)
    shutil.copy(os.path.join(HF_DIR, "node_modules/hyperframes/dist/vendor/npm", gsaps[-1], "dist/gsap.min.js"),
                os.path.join(proj, "gsap.min.js"))
    with open(os.path.join(proj, "index.html"), "w", encoding="utf-8") as f:
        f.write(composicao(blocos, gancho, w, h, dur, "gsap.min.js"))
    env = dict(os.environ, HYPERFRAMES_NO_TELEMETRY="1", DO_NOT_TRACK="1", HYPERFRAMES_SKIP_SKILLS="1")
    cmd = [hf, "render", proj, "--format", "mov", "-o", os.path.abspath(saida), "--fps", "30", "-q", qualidade,
           "--workers", "1", "--low-memory-mode", "--no-browser-gpu", "--quiet"]
    r = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", errors="replace", env=env,
                       shell=(os.name == "nt"))
    if r.returncode != 0 or not os.path.exists(saida):
        sys.exit("ERRO no HyperFrames (rc=%d):\n%s" % (r.returncode, (r.stderr or r.stdout)[-1500:]))
    return saida


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--legendas", required=True)
    p.add_argument("--gancho", default="")
    p.add_argument("--largura", type=int, default=1080)
    p.add_argument("--altura", type=int, default=1920)
    p.add_argument("--duracao", type=float, required=True)
    p.add_argument("--saida", required=True)
    p.add_argument("--qualidade", default="looks", choices=["draft", "looks", "delivery"])
    a = p.parse_args()
    with open(a.legendas, encoding="utf-8") as f:
        blocos = json.load(f)
    print(render(blocos, a.gancho, a.largura, a.altura, a.duracao, a.saida, a.qualidade))


if __name__ == "__main__":
    main()

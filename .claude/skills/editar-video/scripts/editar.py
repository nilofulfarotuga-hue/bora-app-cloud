#!/usr/bin/env python3
"""Edita um video com fala: corta silencios, legenda (whisper local), muda de plano a cada 2-2,5 s,
gancho nos 3 primeiros segundos, musica baixa e exporta 9:16 e 16:9. Sem GPU, sem rede, sem custo.

Uso:
  python editar.py bruto.mp4 --pasta saida --gancho "Frase curta" [--musica fundo.mp3]
                   [--formatos 9x16,16x9] [--modelo small] [--ritmo 2.4] [--legendas revistas.json]

So precisa de ffmpeg/ffprobe no PATH e do faster-whisper. Nunca altera o ficheiro de entrada.
A 1.a corrida escreve <pasta>/legendas.json: corrigir o texto la e voltar a correr com --legendas.
"""
import argparse
import json
import os
import re
import subprocess
import sys

if hasattr(sys.stdout, "reconfigure"):
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")

AQUI = os.path.dirname(os.path.abspath(__file__))
CORTA = os.path.join(AQUI, "..", "..", "corte-automatico-reels", "scripts", "corta_pausas.py")
TAMANHOS = {"9x16": (1080, 1920), "16x9": (1920, 1080)}
ZOOMS = (0.0, 0.14, 0.05, 0.20)  # quanto se aproxima em cada plano, a rodar
RAM_MIN = {"base": 700, "small": 1200, "medium": 2500}


def run(cmd, cwd=None):
    r = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", errors="replace", cwd=cwd)
    if r.returncode != 0:
        sys.exit("ERRO em %s:\n%s" % (os.path.basename(cmd[0]), (r.stderr or r.stdout)[-1200:]))
    return r


def info(path):
    r = run(["ffprobe", "-v", "error", "-print_format", "json", "-show_format", "-show_streams", path])
    d = json.loads(r.stdout)
    v = next((s for s in d["streams"] if s["codec_type"] == "video"), None)
    if not v:
        sys.exit("ERRO: %s nao tem imagem" % path)
    return {"dur": float(d["format"]["duration"]), "w": v["width"], "h": v["height"],
            "audio": any(s["codec_type"] == "audio" for s in d["streams"])}


def ram_livre_mb():
    if os.name != "nt":
        return -1
    import ctypes

    class M(ctypes.Structure):
        _fields_ = [("l", ctypes.c_ulong), ("p", ctypes.c_ulong)] + [(n, ctypes.c_ulonglong) for n in "abcdefg"]
    m = M()
    m.l = ctypes.sizeof(M)
    ctypes.windll.kernel32.GlobalMemoryStatusEx(ctypes.byref(m))
    return m.b // (1024 * 1024)  # ullAvailPhys


def transcrever(path, modelo, idioma):
    livre = ram_livre_mb()
    if 0 <= livre < RAM_MIN.get(modelo, 1200):
        sys.exit("ERRO: so ha %d MB de RAM livre; o modelo %s pede %d. Fecha algo ou usa --modelo base."
                 % (livre, modelo, RAM_MIN.get(modelo, 1200)))
    from faster_whisper import WhisperModel
    m = WhisperModel(modelo, device="cpu", compute_type="int8", cpu_threads=4)
    segs, _ = m.transcribe(path, language=idioma, word_timestamps=True, vad_filter=True, beam_size=5)
    return [{"t": w.word.strip(), "i": round(w.start, 3), "f": round(w.end, 3)}
            for s in segs for w in (s.words or []) if w.word.strip()]


def agrupar(palavras, max_p=4, max_c=24, max_s=1.8):
    """Blocos curtos de legenda: ate 4 palavras, quebra em pontuacao e em pausas."""
    blocos, cur = [], []
    for w in palavras:
        fecha = bool(re.search(r"[.!?]$", w["t"])) and len(cur) == max_p  # nao deixar a ultima palavra sozinha
        if cur and ((len(cur) >= max_p and not fecha)
                    or len(" ".join(x["t"] for x in cur + [w])) > max_c + (8 if fecha else 0)
                    or w["f"] - cur[0]["i"] > max_s + (0.5 if fecha else 0) or w["i"] - cur[-1]["f"] > 0.35
                    or re.search(r"[.!?,;:]$", cur[-1]["t"])):
            blocos.append(cur)
            cur = []
        cur.append(w)
    if cur:
        blocos.append(cur)
    for k in range(len(blocos) - 1, 0, -1):  # palavra solta que fecha a frase volta para o bloco anterior
        ant, b = blocos[k - 1], blocos[k]
        if (len(b) == 1 and b[0]["i"] - ant[-1]["f"] < 0.35 and not re.search(r"[.!?]$", ant[-1]["t"])
                and len(" ".join(x["t"] for x in ant + b)) <= max_c + 8):
            blocos[k - 1:k + 1] = [ant + b]
    out = [{"i": b[0]["i"], "f": b[-1]["f"], "texto": " ".join(x["t"] for x in b), "palavras": b} for b in blocos]
    for a, b in zip(out, out[1:]):  # sem piscar entre blocos seguidos, sem sobrepor
        a["f"] = b["i"] if b["i"] - a["f"] < 0.35 else a["f"]
    return out


def planos(dur, blocos, ritmo):
    """Mudancas de plano: no maximo `ritmo` s cada, de preferencia no inicio de uma legenda."""
    cortes, t = [0.0], 0.0
    inicios = [b["i"] for b in blocos]
    while dur - t > ritmo:
        cand = [x for x in inicios if t + min(1.4, ritmo * 0.6) <= x <= t + ritmo]
        t = max(cand) if cand else t + ritmo
        cortes.append(round(t, 3))
    if len(cortes) > 1 and dur - cortes[-1] < 0.6:
        cortes.pop()
    return list(zip(cortes, cortes[1:] + [dur]))


def tempo_ass(s):
    c = max(0, int(round(s * 100)))
    return "%d:%02d:%02d.%02d" % (c // 360000, c // 6000 % 60, c // 100 % 60, c % 100)


def limpo(t):
    return t.replace("\\", "").replace("{", "(").replace("}", ")").replace("\n", " ").strip()


def partir(t, n):
    """Parte o gancho em linhas de ate n caracteres."""
    linhas, cur = [], ""
    for p in limpo(t).split():
        if cur and len(cur) + 1 + len(p) > n:
            linhas.append(cur)
            cur = p
        else:
            cur = (cur + " " + p).strip()
    return "\\N".join(linhas + [cur])


def escrever_ass(path, blocos, gancho, w, h, fonte, dur):
    vertical = h > w
    tam, tam_g = (78, 92) if vertical else (62, 76)
    margem = int(h * (0.24 if vertical else 0.08))  # 9:16: acima dos botoes do Instagram/TikTok
    topo = int(h * (0.13 if vertical else 0.07))
    cab = ("[Script Info]\nScriptType: v4.00+\nPlayResX: %d\nPlayResY: %d\nWrapStyle: 0\nScaledBorderAndShadow: yes\n\n"
           "[V4+ Styles]\nFormat: Name, Fontname, Fontsize, PrimaryColour, OutlineColour, BackColour, Bold, BorderStyle, "
           "Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding\n"
           "Style: Leg,%s,%d,&H00FFFFFF,&H00000000,&H80000000,-1,1,5,1,2,80,80,%d,1\n"
           "Style: Gancho,%s,%d,&H00FFFFFF,&H004AA316,&H004AA316,-1,3,14,0,8,70,70,%d,1\n\n"  # fundo verde #16A34A
           "[Events]\nFormat: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\n"
           % (w, h, fonte, tam, margem, fonte, tam_g, topo))
    ev = []
    if gancho:
        ev.append("Dialogue: 1,%s,%s,Gancho,,0,0,0,,%s" % (tempo_ass(0), tempo_ass(min(3.0, dur)),
                                                           partir(gancho, 20 if vertical else 34)))
    for b in blocos:
        ev.append("Dialogue: 0,%s,%s,Leg,,0,0,0,,%s" % (tempo_ass(b["i"]), tempo_ass(b["f"]), limpo(b["texto"])))
    with open(path, "w", encoding="utf-8") as f:
        f.write(cab + "\n".join(ev) + "\n")


def exportar(cortado, meta, formato, cenas, ass, musica, vol, pasta, fps):
    w, h = TAMANHOS[formato]
    fonte_r, alvo_r = meta["w"] / meta["h"], w / h
    perda = 1 - min(fonte_r, alvo_r) / max(fonte_r, alvo_r)
    if perda <= 0.30:  # cabe com um corte pequeno
        base = "[0:v]scale=%d:%d:force_original_aspect_ratio=increase,crop=%d:%d,setsar=1[q]" % (w, h, w, h)
    else:  # orientacao diferente: video inteiro sobre fundo desfocado, nunca cortar a pessoa
        base = ("[0:v]split[a][b];[a]scale=%d:%d:force_original_aspect_ratio=increase,crop=%d:%d,boxblur=24:2,"
                "eq=brightness=-0.12[fundo];[b]scale=%d:%d:force_original_aspect_ratio=decrease[frente];"
                "[fundo][frente]overlay=(W-w)/2:(H-h)/2,setsar=1[q]" % (w // 4 * 4, h // 4 * 4, w, h, w, h))
    z = "1" + "".join("+%.2f*between(in_time,%.3f,%.3f)" % (ZOOMS[i % len(ZOOMS)], a, b - 0.001)
                      for i, (a, b) in enumerate(cenas) if ZOOMS[i % len(ZOOMS)])
    # centro um pouco acima do meio: e' onde costuma estar a cara
    v = ("%s;[q]fps=%d,zoompan=z='%s':x='iw/2-iw/zoom/2':y='(ih-ih/zoom)*0.40':d=1:s=%dx%d:fps=%d,"
         "ass=%s,format=yuv420p[v]" % (base, fps, z, w, h, fps, os.path.basename(ass)))
    cmd = ["ffmpeg", "-hide_banner", "-y", "-i", os.path.abspath(cortado)]
    if musica:
        cmd += ["-stream_loop", "-1", "-i", os.path.abspath(musica)]
        a = ("[0:a]loudnorm=I=-15:TP=-1.5:LRA=11,aresample=48000,asplit[voz][chave];"
             "[1:a]aresample=48000,loudnorm=I=-15:TP=-2,aresample=48000,volume=%gdB[m];"
             "[m][chave]sidechaincompress=threshold=0.03:ratio=6:attack=20:release=350[mb];"
             "[voz][mb]amix=inputs=2:duration=first:normalize=0,alimiter=limit=0.89[a]" % vol)
    else:
        a = "[0:a]loudnorm=I=-15:TP=-1.5:LRA=11,aresample=48000[a]"
    saida = os.path.join(pasta, "final-%s.mp4" % formato)
    run(cmd + ["-filter_complex", v + ";" + a, "-map", "[v]", "-map", "[a]", "-t", "%.3f" % meta["dur"],
               "-c:v", "libx264", "-preset", "veryfast", "-crf", "20", "-threads", "4", "-c:a", "aac", "-b:a", "160k",
               "-movflags", "+faststart", os.path.abspath(saida)], cwd=pasta)
    return saida


def main():
    p = argparse.ArgumentParser()
    p.add_argument("entrada")
    p.add_argument("--pasta", required=True)
    p.add_argument("--gancho", default="")
    p.add_argument("--musica")
    p.add_argument("--volume-musica", type=float, default=-20, help="dB abaixo da voz")
    p.add_argument("--formatos", default="9x16,16x9")
    p.add_argument("--modelo", default="small", choices=["base", "small", "medium"])
    p.add_argument("--idioma", default="pt")
    p.add_argument("--ritmo", type=float, default=2.4)
    p.add_argument("--min-pausa", type=float, default=0.5)
    p.add_argument("--ruido", type=float, default=-35)
    p.add_argument("--fonte", default="Arial")
    p.add_argument("--fps", type=int, default=30)
    p.add_argument("--legendas", help="legendas.json ja revisto (nao volta a transcrever)")
    p.add_argument("--sem-cortes", action="store_true")
    p.add_argument("--animado", action="store_true",
                   help="titulo e legendas animados com o HyperFrames (script animar.py) em vez das legendas simples")
    a = p.parse_args()

    formatos = [f for f in a.formatos.split(",") if f]
    if not set(formatos) <= set(TAMANHOS):
        sys.exit("ERRO: formatos validos: " + ", ".join(TAMANHOS))
    antes = info(a.entrada)
    if not antes["audio"]:
        sys.exit("ERRO: o video nao tem som; esta skill e' para videos com fala")
    os.makedirs(a.pasta, exist_ok=True)

    cortado = os.path.join(a.pasta, "cortado.mp4")
    if a.sem_cortes:
        cortado = a.entrada
    else:
        print(run([sys.executable, "-I", CORTA, a.entrada, cortado, "--min-pausa", str(a.min_pausa),
                   "--ruido", str(a.ruido)]).stdout.strip())
    meta = info(cortado)

    leg = os.path.join(a.pasta, "legendas.json")
    if a.legendas:
        with open(a.legendas, encoding="utf-8") as f:
            blocos = json.load(f)
    else:
        blocos = agrupar(transcrever(cortado, a.modelo, a.idioma))
        with open(leg, "w", encoding="utf-8") as f:
            json.dump(blocos, f, ensure_ascii=False, indent=1)
    if not blocos:
        sys.exit("ERRO: o whisper nao ouviu fala; nada para legendar")

    cenas = planos(meta["dur"], blocos, a.ritmo)
    saidas = []
    for fm in formatos:
        w, h = TAMANHOS[fm]
        ass = os.path.join(a.pasta, "legendas-%s.ass" % fm)
        if a.animado:  # o corte e o som continuam aqui; o texto vem da camada do HyperFrames
            escrever_ass(ass, [], "", w, h, a.fonte, meta["dur"])
        else:
            escrever_ass(ass, blocos, a.gancho, w, h, a.fonte, meta["dur"])
        s = exportar(cortado, meta, fm, cenas, ass, a.musica, a.volume_musica, a.pasta, a.fps)
        if a.animado:
            import animar
            camada = animar.render(blocos, a.gancho, w, h, meta["dur"], os.path.join(a.pasta, "camada-%s.mov" % fm))
            base = os.path.join(a.pasta, "base-%s.mp4" % fm)
            os.replace(s, base)
            run(["ffmpeg", "-hide_banner", "-y", "-i", os.path.abspath(base), "-i", os.path.abspath(camada),
                 "-filter_complex", "[0:v][1:v]overlay=0:0:format=auto,format=yuv420p[v]", "-map", "[v]", "-map", "0:a",
                 "-c:v", "libx264", "-preset", "veryfast", "-crf", "20", "-threads", "4", "-c:a", "copy",
                 "-movflags", "+faststart", os.path.abspath(s)])
        i = info(s)
        if (i["w"], i["h"]) != (w, h) or abs(i["dur"] - meta["dur"]) > 0.3 or not i["audio"]:
            sys.exit("ERRO: %s saiu mal: %s (esperado %dx%d, %.2f s)" % (s, i, w, h, meta["dur"]))
        saidas.append({"ficheiro": s, **i})

    rel = {"entrada": a.entrada, "duracao_antes": round(antes["dur"], 2), "duracao_depois": round(meta["dur"], 2),
           "planos": len(cenas), "plano_mais_longo_s": round(max(b - x for x, b in cenas), 2),
           "legendas": len(blocos), "gancho": a.gancho, "musica": a.musica, "saidas": saidas}
    with open(os.path.join(a.pasta, "relatorio.json"), "w", encoding="utf-8") as f:
        json.dump(rel, f, ensure_ascii=False, indent=1)
    print(json.dumps(rel, ensure_ascii=False, indent=1))


if __name__ == "__main__":
    main()

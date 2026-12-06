"""Toque de chamada do estafeta Bora — versao 3 (instrumentos reais de SoundFont).

Instrumentos: GeneralUser GS v2.0.3 (licenca: uso livre em musica comercial).
Motivo da marca "ti-di-BO-ra" (Re5 Fa#5 | Si5 Sol5) sobre Sol - Mi menor - Do - Re, 120 BPM.
24 s = 12 compassos de 2 s (iPhone aceita < 30 s; Android repete em ciclo sem corte).
"""
import numpy as np
import scipy.signal as ss
import soundfile as sf
import tinysoundfont
import json, sys, os, subprocess
sys.path.insert(0, os.path.dirname(__file__))
from toque2 import (SR, S16, CYCLE, NCYC, sos_f, peaking, shelf_high, compressor, limiter,
                    prep_voz, ducking, reverb, norm, analisar)
import pyloudnorm as pyln

SF2 = os.path.join(os.path.dirname(__file__), 'sf', 'GeneralUser-GS.sf2')
DUR = CYCLE * NCYC
PROG = ['G', 'Em', 'C', 'D']
GUIT = {'G': [55, 59, 62, 67, 71], 'Em': [52, 59, 64, 67, 71], 'C': [55, 60, 64, 67, 72], 'D': [62, 69, 74, 78]}
TRIADE = {'G': [67, 71, 74], 'Em': [64, 67, 71], 'C': [64, 67, 72], 'D': [66, 69, 74]}
D5, Fs5, G5, A5, B5 = 74, 78, 79, 81, 83


def render(events, preset, bank=0, drums=False, gain=1.0):
    """events: lista de (t, nota, velocidade 1-127, duracao s). Devolve mono com a cauda a dar a volta."""
    s = tinysoundfont.Synth(samplerate=SR)
    sid = s.sfload(SF2)
    s.program_select(0, sid, bank, preset, is_drums=drums)
    ev = []
    for (t, k, v, d) in events:
        ev.append((t, 1, k, int(max(1, min(127, v)))))
        ev.append((t + d, 0, k, 0))
    ev.sort(key=lambda e: (e[0], e[1]))
    total = int((DUR + 3.0) * SR)
    out = np.zeros(total * 2, dtype=np.float32)
    cur = 0
    for (t, on, k, v) in ev:
        i = min(total, int(round(t * SR)))
        if i > cur:
            out[cur * 2:i * 2] = np.frombuffer(s.generate(i - cur), dtype=np.float32)
            cur = i
        if on:
            s.noteon(0, k, v)
        else:
            s.noteoff(0, k)
    if cur < total:
        out[cur * 2:] = np.frombuffer(s.generate(total - cur), dtype=np.float32)
    mono = out.reshape(-1, 2).mean(axis=1).astype(np.float64)
    n = int(DUR * SR)
    y = mono[:n].copy()
    tail = mono[n:]
    y[:len(tail)] += tail[:n]
    return gain * y


def fase(c):
    return 'A' if c < 4 else ('B' if c < 8 else 'C')


def motivo(c, com_voz):
    t0 = c * CYCLE; ac = PROG[c % 4]
    final = A5 if ac == 'D' else G5
    notas = [(0, D5, 92, 0.3), (1, Fs5, 102, 0.3), (2, B5, 122, 0.5), (4, final, 112, 0.9)]
    if com_voz:
        notas = notas[:2]
    ev = [(t0 + k * S16, m, v, d) for (k, m, v, d) in notas]
    F = fase(c)
    if F in ('B', 'C') and not com_voz:                      # eco "bo-ra" -> "bora, bora!"
        ev += [(t0 + 8 * S16, B5, 96 if F == 'B' else 108, 0.4), (t0 + 10 * S16, final, 88 if F == 'B' else 100, 0.7)]
    return ev


def strums(c, com_voz, vozes=GUIT, forte=96):
    t0 = c * CYCLE; ac = PROG[c % 4]; F = fase(c)
    ev = []
    def strum(t, vel, up=False, dur=1.6):
        notas = vozes[ac][::-1] if up else vozes[ac]
        for i, m in enumerate(notas):
            ev.append((t + i * 0.011, m, vel - (3 * i if up else 0), dur))
    strum(t0 + 2 * S16, forte - (10 if com_voz else 0))
    if F in ('B', 'C'):
        strum(t0 + 6 * S16, forte - 30, up=True, dur=0.4)
        strum(t0 + 8 * S16, forte - 14, dur=0.8)
        strum(t0 + 11 * S16, forte - 30, up=True, dur=0.4)
    return ev


def percussao_organica(c, com_voz):
    t0 = c * CYCLE; F = fase(c); ev = []
    ev.append((t0 + 2 * S16, 75, 100, 0.2))                   # claves no "BO"
    for k in range(0, 16, 2):                                  # maracas em colcheias
        ev.append((t0 + k * S16, 70, 52 if k % 4 else 66, 0.1))
    if F in ('B', 'C'):
        ev += [(t0 + 2 * S16, 64, 96, 0.3), (t0 + 4 * S16, 63, 84, 0.2), (t0 + 7 * S16, 62, 70, 0.2),
               (t0 + 10 * S16, 64, 90, 0.3), (t0 + 12 * S16, 63, 80, 0.2), (t0 + 14 * S16, 62, 66, 0.2)]
        for k in range(1, 16, 2):
            ev.append((t0 + k * S16, 70, 40, 0.1))
    if F == 'C':
        ev += [(t0 + 4 * S16, 39, 92, 0.2), (t0 + 12 * S16, 39, 92, 0.2)]
        for k in range(0, 16, 2):
            ev.append((t0 + k * S16, 54, 50 if k % 4 else 62, 0.15))
    if c % 4 == 3:                                             # pequena virada no fim da frase
        ev += [(t0 + 12 * S16, 60, 80, 0.2), (t0 + 13 * S16, 61, 74, 0.2), (t0 + 14 * S16, 60, 86, 0.2), (t0 + 15 * S16, 61, 92, 0.2)]
    return ev


def percussao_urbana(c):
    t0 = c * CYCLE; F = fase(c); ev = []
    ev += [(t0 + 0 * S16, 36, 112, 0.2), (t0 + 3 * S16, 36, 90, 0.2), (t0 + 8 * S16, 36, 104, 0.2)]
    if F != 'A':
        ev.append((t0 + 11 * S16, 36, 92, 0.2))
    ev += [(t0 + 4 * S16, 39, 104, 0.2), (t0 + 12 * S16, 39, 104, 0.2), (t0 + 4 * S16, 38, 80, 0.2), (t0 + 12 * S16, 38, 80, 0.2)]
    for k in range(16):
        ev.append((t0 + k * S16, 42, 70 if k % 2 == 0 else 46, 0.1))
    if F == 'C':
        ev.append((t0 + 14 * S16, 46, 70, 0.2))
    return ev


def baixo(c):
    t0 = c * CYCLE; ac = PROG[c % 4]
    raiz = {'G': 43, 'Em': 40, 'C': 48, 'D': 50}[ac]
    return [(t0 + 2 * S16, raiz, 100, 0.35), (t0 + 6 * S16, raiz, 80, 0.2), (t0 + 8 * S16, raiz + 12, 90, 0.3), (t0 + 12 * S16, raiz, 84, 0.3)]


def construir(nome, cfg, voz=None, voz_ciclos=(0, 8), stems=None):
    lead_ev, dob_ev, ac_ev, perc_ev, bx_ev, sino_ev = [], [], [], [], [], []
    for c in range(NCYC):
        cv = voz is not None and c in voz_ciclos
        lead_ev += motivo(c, cv)
        if cfg.get('dobra') is not None:
            dob_ev += [(t, m, v - 30, d) for (t, m, v, d) in motivo(c, cv)]
        if cfg['estilo'] == 'organico':
            ac_ev += strums(c, cv, forte=cfg.get('forca_acordes', 96))
            perc_ev += percussao_organica(c, cv)
        else:
            t0 = c * CYCLE; ac = PROG[c % 4]
            for (k, vel) in ((2, 104), (8, 92)):
                for i, m in enumerate(TRIADE[ac]):
                    ac_ev.append((t0 + k * S16 + i * 0.004, m, vel - (16 if cv else 0), 0.22))
            perc_ev += percussao_urbana(c)
            bx_ev += baixo(c)
        if fase(c) == 'C' and not cv:
            sino_ev.append((c * CYCLE + 2 * S16, B5 + 12, 70, 0.6))
    trilhas = [render(lead_ev, cfg['lead'], gain=cfg.get('g_lead', 1.0))]
    if dob_ev:
        trilhas.append(render(dob_ev, cfg['dobra'], gain=cfg.get('g_dobra', 0.5)))
    trilhas.append(render(ac_ev, cfg['acordes'], gain=cfg.get('g_acordes', 0.6)))
    trilhas.append(render(perc_ev, cfg['kit'], bank=128, drums=True, gain=cfg.get('g_perc', 0.8)))
    if bx_ev:
        trilhas.append(render(bx_ev, 38, gain=cfg.get('g_baixo', 0.5)))
    if sino_ev:
        trilhas.append(render(sino_ev, 9, gain=0.35))
    m = sum(trilhas)
    m = reverb(m, cfg.get('rev', 0.14), 0.32)
    if voz is None:
        return masterizar(m)
    vz = np.zeros(int(DUR * SR) + SR * 3)
    for c in voz_ciclos:
        i = int((c * CYCLE + 2 * S16 - 0.03) * SR); vz[i:i + len(voz)] += voz
    v = vz[:int(DUR * SR)]
    m = m * ducking(v, -8.0)
    v = reverb(v, 0.06, 0.18)
    mm = 0.5 * norm(m)
    y = mm + cfg.get('g_voz', 0.9) * v
    if stems is not None:
        stems['m'] = mm; stems['v'] = cfg.get('g_voz', 0.9) * v
    return masterizar(y)


def masterizar(y, target=-10.0):
    y = sos_f(y, 200, 'high')
    y = peaking(y, 2500, 1.5, 0.9)
    y = shelf_high(y, 8000, -1.5)
    y = compressor(y, -20, 2.0)
    meter = pyln.Meter(SR)
    for _ in range(4):
        y = y * 10 ** ((target - meter.integrated_loudness(y)) / 20)
        y = limiter(y, -1.3)
    n = int(0.003 * SR); y[:n] *= np.linspace(0, 1, n); y[-n:] *= np.linspace(1, 0, n)
    return y


def gravar(y, base):
    sf.write(base + '.wav', y, SR, subtype='PCM_16')
    subprocess.run(['ffmpeg', '-hide_banner', '-loglevel', 'error', '-y', '-i', base + '.wav',
                    '-c:a', 'libmp3lame', '-b:a', '192k', base + '.mp3'], check=True)


OPCOES = {
    '1': dict(estilo='organico', lead=12, dobra=11, g_dobra=0.45, acordes=25, g_acordes=0.5, kit=0, g_perc=0.75),
    '2': dict(estilo='organico', lead=114, dobra=12, g_dobra=0.55, acordes=24, g_acordes=0.5, kit=0, g_perc=0.8),
    '3': dict(estilo='urbano', lead=61, dobra=81, g_dobra=0.25, acordes=62, g_acordes=0.55, kit=25, g_perc=0.8, g_baixo=0.45, g_voz=1.0),
}

if __name__ == '__main__':
    out = sys.argv[1] if len(sys.argv) > 1 else 'saida3'
    os.makedirs(out, exist_ok=True)
    vf = prep_voz('voz/fem_bora.wav'); vm = prep_voz('voz/masc_bora_novo_pedido.wav')
    res = []
    y1 = construir('1', OPCOES['1'], voz=vf); gravar(y1, f'{out}/Opcao 1 - Bora com voz'); res.append(analisar('opcao1', y1))
    y2 = construir('2', OPCOES['2'], voz=None); gravar(y2, f'{out}/Opcao 2 - So musica'); res.append(analisar('opcao2', y2))
    y3 = construir('3', OPCOES['3'], voz=vm); gravar(y3, f'{out}/Opcao 3 - Bora novo pedido'); res.append(analisar('opcao3', y3))
    print(json.dumps(res, ensure_ascii=False))

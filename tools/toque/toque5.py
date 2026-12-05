"""Toque de chamada do estafeta Bora — versao 5 (bloco compacto de 2 s, mais brilho).

Bloco: "ti-di-BO-ra, bo-ra!" em 1,5 s + 0,5 s de respiro. 12 blocos = 24 s.
Voz "Bora!" nos blocos 0, 4 e 8 (0 s, 8 s, 16 s). iPhone < 30 s; Android repete em ciclo.
"""
import numpy as np
import sys, os, json
sys.path.insert(0, os.path.dirname(__file__))
import toque3 as T3
from toque3 import render, gravar, SR
from toque2 import (prep_voz, ducking, reverb, norm, analisar, sos_f, peaking, shelf_high,
                    compressor, limiter)
import pyloudnorm as pyln

UNIT = 2.0
NUNIT = 12
DUR = UNIT * NUNIT
T3.DUR = DUR
S16 = 0.125
D5, Fs5, G5, A5, B5, D6 = 74, 78, 79, 81, 83, 86
ACORDE = {'G': [62, 67, 71, 74], 'Em': [64, 67, 71, 76], 'C': [64, 67, 72, 76], 'D': [62, 66, 69, 74]}
PROG = ['G', 'G', 'Em', 'D', 'G', 'G', 'C', 'D', 'G', 'Em', 'C', 'D']
rng = np.random.default_rng(55)


def hum(t, v, dt=0.008, dv=7):
    return t + float(np.clip(rng.normal(0, dt), -2 * dt, 2 * dt)), int(np.clip(v + rng.normal(0, dv), 30, 127))


def fase(u):
    return 'A' if u < 4 else ('B' if u < 8 else 'C')


def bloco(u, com_voz, voz_longa):
    t0 = u * UNIT; ac = PROG[u]; F = fase(u)
    esc = {'A': 1.0, 'B': 1.04, 'C': 1.08}[F]
    lead, chord, perc, sino = [], [], [], []
    seq = [(0, D5, 82, 0.22), (1, Fs5, 94, 0.22), (2, B5, 120, 0.45), (4, A5 if ac == 'D' else G5, 106, 0.7)]
    if com_voz:
        seq = seq[:2]
    # ligeiro "empurrao" humano nas notas de entrada
    for (k, m, v, d) in seq:
        t, vv = hum(t0 + k * S16 - (0.006 if k < 2 else 0), v * esc)
        lead.append((t, m, vv, d))
    tem_resposta = not (com_voz and voz_longa)
    if tem_resposta:
        fim = A5 if ac == 'D' else G5
        for (k, m, v, d) in ((8, B5, 108, 0.3), (10, fim, 100, 0.9)):
            t, vv = hum(t0 + k * S16, v * esc * (0.88 if com_voz else 1.0))
            lead.append((t, m, vv, d))
    for (k, vel, d) in ((2, 88, 1.2), (8, 72, 1.0)) if tem_resposta else ((2, 80, 1.2),):
        for i, m in enumerate(ACORDE[ac]):
            t, vv = hum(t0 + k * S16 + i * 0.010, vel - (10 if com_voz and k == 2 else 0), 0.003, 4)
            chord.append((t, m, vv, d))
    # percussao de acento
    acentos = [(2, 75, 108), (2, 54, 70), (2, 64, 92)]
    if tem_resposta:
        acentos += [(8, 63, 90), (10, 64, 96), (8, 39, 70 if F == 'A' else 86)]
    if F == 'C':
        acentos += [(k, 54, 54 if k % 4 else 66) for k in range(0, 12, 2)]
    for (k, nota, vel) in acentos:
        t, vv = hum(t0 + k * S16, vel, 0.004, 4)
        perc.append((t, nota, vv, 0.2))
    if u % 4 == 3:                                            # virada antes da voz voltar
        for j, k in enumerate((12, 13, 14, 15)):
            t, vv = hum(t0 + k * S16, 72 + 7 * j, 0.004, 3)
            perc.append((t, 60 + (j % 2), vv, 0.2))
    if not com_voz:
        sino.append((hum(t0 + 2 * S16, 0)[0], B5 + 12, 70 if F != 'A' else 58, 0.5))
    return lead, chord, perc, sino


def construir(cfg, voz=None, voz_blocos=(0, 4, 8), stems=None):
    voz_longa = voz is not None and len(voz) > 1.0 * SR
    L, C, P, S = [], [], [], []
    for u in range(NUNIT):
        cv = voz is not None and u in voz_blocos
        l, c, p, s = bloco(u, cv, voz_longa)
        L += l; C += c; P += p; S += s
    tr = [render(L, cfg['lead'], gain=cfg.get('g_lead', 1.0))]
    for (preset, g, dv) in cfg.get('dobras', []):
        tr.append(render([(t, m, max(30, v - dv), d) for (t, m, v, d) in L], preset, gain=g))
    tr.append(render(C, cfg['acordes'], gain=cfg.get('g_acordes', 0.5)))
    tr.append(render(P, cfg['kit'], bank=128, drums=True, gain=cfg.get('g_perc', 0.85)))
    tr.append(render(S, 9, gain=cfg.get('g_sino', 0.32)))
    m = reverb(sum(tr), cfg.get('rev', 0.18), 0.42, pre=0.018)
    d = int(0.25 * SR); eco = np.zeros_like(m); eco[d:] = m[:-d]; eco[:d] += m[-d:]
    m = m + 0.1 * eco
    if voz is not None:
        vz = np.zeros(int(DUR * SR) + SR * 3)
        for u in voz_blocos:
            i = int((u * UNIT + 2 * S16 - 0.03) * SR); vz[i:i + len(voz)] += voz
        v = vz[:int(DUR * SR)]
        m = m * ducking(v, -9.0)
        v = reverb(v, 0.07, 0.2)
        mm = 0.5 * norm(m)
        y = mm + cfg.get('g_voz', 0.95) * v
        if stems is not None:
            stems['m'] = mm; stems['v'] = cfg.get('g_voz', 0.95) * v
    else:
        y = m
    return masterizar(y, cfg.get('presenca', 2.5))


def masterizar(y, presenca=2.5, target=-10.0):
    y = sos_f(y, 240, 'high')
    y = peaking(y, 3000, presenca, 0.8)
    y = shelf_high(y, 9000, -1.0)
    y = compressor(y, -20, 2.2)
    meter = pyln.Meter(SR)
    for _ in range(4):
        y = y * 10 ** ((target - meter.integrated_loudness(y)) / 20)
        y = limiter(y, -1.3)
    n = int(0.003 * SR); y[:n] *= np.linspace(0, 1, n); y[-n:] *= np.linspace(1, 0, n)
    return y


OPCOES = {
    # marimba + xilofone (ataque brilhante) + vibrafone (corpo), guitarra de aco
    '1': dict(lead=12, dobras=[(13, 0.32, 18), (11, 0.28, 30)], acordes=25, g_acordes=0.45, kit=0, presenca=3.0),
    # steel drum + marimba + xilofone
    '2': dict(lead=114, dobras=[(12, 0.5, 20), (13, 0.25, 22)], acordes=24, g_acordes=0.45, kit=0, presenca=2.0),
    # metais + marimba, kit eletronico
    '3': dict(lead=61, dobras=[(12, 0.5, 18), (13, 0.22, 22)], acordes=62, g_acordes=0.45, kit=25, g_voz=1.05, presenca=2.0),
}

if __name__ == '__main__':
    out = sys.argv[1] if len(sys.argv) > 1 else 'saida5'
    os.makedirs(out, exist_ok=True)
    vf = prep_voz('voz/fem_bora.wav'); vm = prep_voz('voz/masc_bora_novo_pedido.wav')
    res = []
    y1 = construir(OPCOES['1'], voz=vf); gravar(y1, f'{out}/Opcao 1 - Bora com voz'); res.append(analisar('opcao1', y1))
    y2 = construir(OPCOES['2'], voz=None); gravar(y2, f'{out}/Opcao 2 - So musica'); res.append(analisar('opcao2', y2))
    y3 = construir(OPCOES['3'], voz=vm); gravar(y3, f'{out}/Opcao 3 - Bora novo pedido'); res.append(analisar('opcao3', y3))
    print(json.dumps(res, ensure_ascii=False))

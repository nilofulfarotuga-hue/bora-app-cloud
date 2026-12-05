"""Versao 6 — as 3 opcoes finais.

1) "Bora!" voz feminina + marimba/xilofone/vibrafone + guitarra + percussao de mao (organico).
2) So musica: steel drum + marimba + xilofone (tropical), sem voz.
3) Moderno: batida eletronica (bombo, palmas, pratos) + marimba + piano eletrico;
   voz masculina "Bora, novo pedido!" aos 0 e 16 s e "Bora!" aos 8 s (varia para nao cansar).
Bloco de 2 s ("ti-di-BO-ra, bo-ra!" + respiro). 24 s. iPhone < 30 s; Android repete em ciclo.
"""
import numpy as np
import sys, os, json
sys.path.insert(0, os.path.dirname(__file__))
import toque3 as T3
import toque5 as T5
from toque3 import render, gravar, SR
from toque2 import prep_voz, ducking, reverb, norm, analisar

UNIT, NUNIT, S16 = T5.UNIT, T5.NUNIT, T5.S16
DUR = UNIT * NUNIT
T3.DUR = DUR
D5, Fs5, G5, A5, B5 = 74, 78, 79, 81, 83
PROG = T5.PROG
EP = {'G': [62, 67, 71, 74], 'Em': [64, 67, 71, 76], 'C': [64, 67, 72, 76], 'D': [62, 66, 69, 74]}
RAIZ = {'G': 43, 'Em': 40, 'C': 48, 'D': 50}
hum = T5.hum


def bloco_moderno(u, com_voz, voz_longa):
    t0 = u * UNIT; ac = PROG[u]; F = T5.fase(u)
    lead, chord, perc, bx = [], [], [], []
    seq = [(0, D5, 84, 0.22), (1, Fs5, 96, 0.22), (2, B5, 120, 0.45), (4, A5 if ac == 'D' else G5, 106, 0.7)]
    if com_voz:
        seq = seq[:2]
    for (k, m, v, d) in seq:
        t, vv = hum(t0 + k * S16, v); lead.append((t, m, vv, d))
    tem_resp = not (com_voz and voz_longa)
    if tem_resp:
        for (k, m, v, d) in ((8, B5, 104, 0.3), (10, A5 if ac == 'D' else G5, 96, 0.9)):
            t, vv = hum(t0 + k * S16, v * (0.85 if com_voz else 1.0)); lead.append((t, m, vv, d))
    for (k, vel, d) in (((2, 86, 0.9), (8, 70, 0.9)) if tem_resp else ((2, 78, 1.2),)):
        for i, m in enumerate(EP[ac]):
            t, vv = hum(t0 + k * S16 + i * 0.006, vel, 0.003, 4); chord.append((t, m, vv, d))
    # batida: bombo 1 e 3, palmas/caixa 2 e 4 (fase A mais leve), pratos em colcheias
    pat = [(0, 36, 112), (8, 36, 100), (4, 39, 96), (12, 39, 96), (4, 38, 70), (12, 38, 70)]
    if F != 'A':
        pat += [(7, 36, 86)] + [(k, 42, 74 if k % 4 == 0 else 52) for k in range(0, 16, 2)]
    if F == 'C':
        pat += [(k, 42, 40) for k in range(1, 16, 2)] + [(14, 46, 66)]
    if u % 4 == 3:
        pat += [(13, 39, 80), (14, 39, 90), (15, 39, 100)]
    for (k, n, v) in pat:
        t, vv = hum(t0 + k * S16, v, 0.003, 4); perc.append((t, n, vv, 0.2))
    for (k, v, d) in ((2, 100, 0.4), (8, 90, 0.4)):
        t, vv = hum(t0 + k * S16, v, 0.003, 4); bx.append((t, RAIZ[ac] + 12, vv, d))
    return lead, chord, perc, bx


def construir_moderno(vozes, stems=None):
    L, C, P, B = [], [], [], []
    for u in range(NUNIT):
        cv = u in vozes
        longa = cv and len(vozes[u]) > 1.0 * SR
        l, c, p, b = bloco_moderno(u, cv, longa)
        L += l; C += c; P += p; B += b
    tr = [render(L, 12, gain=1.0),
          render([(t, m, max(30, v - 20), d) for (t, m, v, d) in L], 13, gain=0.3),
          render(C, 4, gain=0.55),
          render(P, 25, bank=128, drums=True, gain=0.9),
          render(B, 38, gain=0.45)]
    m = reverb(sum(tr), 0.14, 0.35, pre=0.015)
    vz = np.zeros(int(DUR * SR) + SR * 3)
    for u, clip in vozes.items():
        i = int((u * UNIT + 2 * S16 - 0.03) * SR); vz[i:i + len(clip)] += clip
    v = vz[:int(DUR * SR)]
    m = m * ducking(v, -10.0)
    v = reverb(v, 0.1, 0.22)
    mm = 0.5 * norm(m)
    y = mm + 1.05 * v
    if stems is not None:
        stems['m'] = mm; stems['v'] = v
    return T5.masterizar(y, 2.0)


if __name__ == '__main__':
    out = sys.argv[1] if len(sys.argv) > 1 else 'saida6'
    os.makedirs(out, exist_ok=True)
    vf = prep_voz('voz/fem_bora.wav')
    frase = prep_voz(sys.argv[2] if len(sys.argv) > 2 else 'voz/masc_bora_novo_pedido.wav', fade_ms=120)
    vm_bora = prep_voz('voz/masc_bora.wav')
    res = []
    y1 = T5.construir(T5.OPCOES['1'], voz=vf); gravar(y1, f'{out}/Opcao 1 - Bora com voz'); res.append(analisar('opcao1', y1))
    y2 = T5.construir(T5.OPCOES['2'], voz=None); gravar(y2, f'{out}/Opcao 2 - So musica'); res.append(analisar('opcao2', y2))
    y3 = construir_moderno({0: frase, 4: vm_bora, 8: frase}); gravar(y3, f'{out}/Opcao 3 - Bora novo pedido'); res.append(analisar('opcao3', y3))
    print(json.dumps(res, ensure_ascii=False))

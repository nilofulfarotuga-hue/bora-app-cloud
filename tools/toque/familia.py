"""Familia de sons curtos do Bora (mesmo estilo do toque 2: marimba, vibrafone, xilofone, sinos).

bora_cancelado  - tres notas a descer (Si Sol Re), suave
bora_mensagem   - "plim-plim" de kalimba
bora_pronto     - "ti-di-BO" a subir ate ao Re agudo (vai buscar!)
bora_gorjeta    - moedas: pandeireta + arpejo de sinos + acorde de Sol
bora_aviso      - "ti-di" suave (avisos gerais)
bora_ja_esta    - "ti-di" + voz "Ja esta!" + acorde final (pedido entregue)
"""
import numpy as np
import scipy.signal as ss
import soundfile as sf
import tinysoundfont
import pyloudnorm as pyln
import os, sys, json, subprocess
sys.path.insert(0, os.path.dirname(__file__))
from toque2 import sos_f, peaking, shelf_high, compressor, limiter, prep_voz, norm

SR = 44100
SF2 = os.path.join(os.path.dirname(__file__), 'sf', 'GeneralUser-GS.sf2')
D5, Fs5, G5, A5, B5, D6, Fs6, G6, B6, D7, G7 = 74, 78, 79, 81, 83, 86, 90, 91, 95, 98, 103


def render1(events, preset, dur, bank=0, drums=False, gain=1.0):
    """Render de um so disparo (sem dar a volta), em mono."""
    s = tinysoundfont.Synth(samplerate=SR)
    sid = s.sfload(SF2)
    s.program_select(0, sid, bank, preset, is_drums=drums)
    ev = []
    for (t, k, v, d) in events:
        ev += [(t, 1, k, int(max(1, min(127, v)))), (t + d, 0, k, 0)]
    ev.sort(key=lambda e: (e[0], e[1]))
    total = int(dur * SR); out = np.zeros(total * 2, dtype=np.float32); cur = 0
    for (t, on, k, v) in ev:
        i = min(total, int(round(t * SR)))
        if i > cur:
            out[cur * 2:i * 2] = np.frombuffer(s.generate(i - cur), dtype=np.float32); cur = i
        s.noteon(0, k, v) if on else s.noteoff(0, k)
    if cur < total:
        out[cur * 2:] = np.frombuffer(s.generate(total - cur), dtype=np.float32)
    return gain * out.reshape(-1, 2).mean(axis=1).astype(np.float64)


def sala(y, wet=0.14, decay=0.3):
    n = int(0.8 * SR); t = np.arange(n) / SR; r = np.random.default_rng(3)
    ir = r.standard_normal(n) * np.exp(-t / decay); ir = sos_f(ir, 5000, 'low'); ir[:int(0.015 * SR)] = 0
    ir /= np.sqrt(np.sum(ir ** 2))
    return y + wet * ss.fftconvolve(y, ir)[:len(y)]


def acabar(y, alvo_pico_db=-1.5, presenca=2.5, alvo_lufs=-14.0):
    y = sos_f(y, 220, 'high'); y = peaking(y, 3000, presenca, 0.8); y = shelf_high(y, 9000, -1.0)
    y = compressor(y, -18, 2.0)
    meter = pyln.Meter(SR, block_size=0.2)
    for _ in range(4):
        y = y * 10 ** ((alvo_lufs - meter.integrated_loudness(y)) / 20)
        y = limiter(y, alvo_pico_db - 0.2, look=0.002, rel=0.05)
    up = np.abs(ss.resample_poly(y, 4, 1)).max()
    if up > 10 ** (alvo_pico_db / 20):
        y = y * (10 ** (alvo_pico_db / 20) / up)
    # fim sem estalo
    n = int(0.03 * SR); y[-n:] *= np.cos(np.linspace(0, np.pi / 2, n)) ** 2
    m = int(0.002 * SR); y[:m] *= np.linspace(0, 1, m)
    return y


def cancelado():
    dur = 1.5
    ev = [(0.00, B5, 84, 0.3), (0.15, G5, 78, 0.3), (0.30, D5, 76, 0.9)]
    y = render1(ev, 12, dur) + render1([(t, m, v - 30, d) for (t, m, v, d) in ev], 11, dur, gain=0.5)
    y = sos_f(y, 6500, 'low')                      # mais macio que a chamada
    return acabar(sala(y), presenca=1.0)


def mensagem():
    dur = 0.9
    ev = [(0.00, Fs6, 100, 0.25), (0.09, B6, 108, 0.5)]
    y = render1(ev, 108, dur) + render1([(t, m, v - 35, d) for (t, m, v, d) in ev], 9, dur, gain=0.35)
    return acabar(sala(y, 0.1))


def pronto():
    dur = 1.6
    ev = [(0.00, D5, 86, 0.2), (0.11, Fs5, 94, 0.2), (0.22, B5, 108, 0.3), (0.36, D6, 120, 0.9)]
    y = render1(ev, 12, dur) + render1([(t, m, v - 20, d) for (t, m, v, d) in ev], 13, dur, gain=0.35)
    y += render1([(0.36, 67, 70, 0.9), (0.37, 71, 66, 0.9), (0.38, 74, 66, 0.9)], 11, dur, gain=0.45)
    y += render1([(0.36, D7, 70, 0.6)], 9, dur, gain=0.3)
    y += render1([(0.36, 75, 96, 0.2)], 0, dur, bank=128, drums=True, gain=0.6)   # claves
    return acabar(sala(y))


def gorjeta():
    dur = 1.9
    arp = [(0.00 + i * 0.055, m, 96 + 6 * i, 0.5) for i, m in enumerate((G6, B6, D7, G7))]
    y = render1(arp, 9, dur, gain=0.8)
    y += render1([(0.22, 67, 92, 1.2), (0.23, 71, 88, 1.2), (0.24, 74, 88, 1.2), (0.25, 79, 92, 1.2)], 12, dur, gain=0.7)
    y += render1([(0.22, 67, 70, 1.2), (0.23, 71, 66, 1.2), (0.24, 74, 66, 1.2)], 11, dur, gain=0.4)
    y += render1([(0.00, 54, 90, 0.3), (0.11, 54, 80, 0.3), (0.22, 81, 92, 0.8), (0.22, 69, 70, 0.3)], 0, dur,
                 bank=128, drums=True, gain=0.55)
    return acabar(sala(y, 0.16))


def aviso():
    dur = 1.0
    ev = [(0.00, D5, 92, 0.25), (0.12, Fs5, 104, 0.6)]
    y = render1(ev, 12, dur) + render1([(t, m, v - 28, d) for (t, m, v, d) in ev], 11, dur, gain=0.5)
    return acabar(sala(y), presenca=1.5)


def ja_esta():
    dur = 2.0
    voz = prep_voz('voz/jaesta.wav', fade_ms=60)
    ev = [(0.00, D5, 84, 0.2), (0.11, Fs5, 92, 0.3)]
    m = render1(ev, 12, dur) + render1([(t, n, v - 28, d) for (t, n, v, d) in ev], 11, dur, gain=0.45)
    t_voz = 0.24
    fim = t_voz + len(voz) / SR + 0.02
    acorde = [(fim, G5, 96, 1.0), (fim + 0.01, B5, 92, 1.0), (fim + 0.02, D6, 96, 1.0)]
    m += render1(acorde, 12, dur, gain=0.9) + render1(acorde, 11, dur, gain=0.35)
    m += render1([(fim, G7, 72, 0.6)], 9, dur, gain=0.3)
    m = sala(m)
    v = np.zeros(int(dur * SR)); i = int(t_voz * SR); v[i:i + len(voz)] = voz[:len(v) - i]
    v = sala(v, 0.06, 0.2)
    y = 0.5 * norm(m) + 0.95 * v
    return acabar(y, presenca=2.0)


def formatos(y, base_dir, nome):
    os.makedirs(base_dir, exist_ok=True)
    wav = f'{base_dir}/{nome}.wav'
    sf.write(wav, y, SR, subtype='PCM_16')
    for ext, args in (('ogg', ['-c:a', 'libvorbis', '-q:a', '6']),
                      ('mp3', ['-c:a', 'libmp3lame', '-b:a', '160k']),
                      ('caf', ['-c:a', 'adpcm_ima_qt', '-f', 'caf'])):
        subprocess.run(['ffmpeg', '-hide_banner', '-loglevel', 'error', '-y', '-i', wav, *args,
                        f'{base_dir}/{nome}.{ext}'], check=True)


if __name__ == '__main__':
    out = sys.argv[1] if len(sys.argv) > 1 else 'familia'
    sf.write('voz/jaesta.wav', *sf.read('voz/jaesta_raw.wav')[::-1][::-1]) if not os.path.exists('voz/jaesta.wav') else None
    res = []
    meter = pyln.Meter(SR, block_size=0.2)
    for nome, fn in (('bora_cancelado', cancelado), ('bora_mensagem', mensagem), ('bora_pronto', pronto),
                     ('bora_gorjeta', gorjeta), ('bora_aviso', aviso), ('bora_ja_esta', ja_esta)):
        y = fn()
        formatos(y, out, nome)
        tp = 20 * np.log10(np.abs(ss.resample_poly(y, 4, 1)).max())
        f, P = ss.welch(y, SR, nperseg=4096); tot = P.sum()
        res.append(dict(nome=nome, dur=round(len(y) / SR, 2), pico_db=round(tp, 2),
                        lufs=round(meter.integrated_loudness(y), 1),
                        pct_1k_4k=round(P[(f >= 1000) & (f < 4000)].sum() / tot * 100, 1)))
    print(json.dumps(res, ensure_ascii=False))

"""Toque de chamada do estafeta Bora — versao 2 (mais quente e polida).

Motivo da marca: "ti-di-BO-ra" (Re5 Fa#5 | Si5 Sol5) sobre a sequencia Sol - Mi menor - Do - Re.
Ficheiro de 24 s (12 compassos de 2 s): iPhone aceita < 30 s; Android repete em ciclo.
"""
import numpy as np
import scipy.signal as ss
import soundfile as sf
import pyloudnorm as pyln
import subprocess, json, sys, os
from functools import lru_cache

SR = 44100
S16 = 0.125                # semicolcheia a 120 BPM
CYCLE = 2.0
NCYC = 12                  # 24 s
rng = np.random.default_rng(2026)


def hz(m):
    return 440.0 * 2 ** ((m - 69) / 12.0)


D5, Fs5, G5, A5, B5 = 74, 78, 79, 81, 83
ACORDES = {  # tríades na oitava 4 (audiveis no altifalante do telemovel)
    'G': [67, 71, 74], 'Em': [64, 67, 71], 'C': [64, 67, 72], 'D': [66, 69, 74],
}
PROG = ['G', 'Em', 'C', 'D']


# ---------------------------------------------------------------- filtros
def sos_f(y, f, kind, order=2):
    return ss.sosfilt(ss.butter(order, f, btype=kind, fs=SR, output='sos'), y)


def peaking(y, f0, gain_db, q=1.0):
    A = 10 ** (gain_db / 40); w0 = 2 * np.pi * f0 / SR; al = np.sin(w0) / (2 * q)
    b = np.array([1 + al * A, -2 * np.cos(w0), 1 - al * A]); a = np.array([1 + al / A, -2 * np.cos(w0), 1 - al / A])
    return ss.lfilter(b / a[0], a / a[0], y)


def shelf_high(y, f0, gain_db):
    A = 10 ** (gain_db / 40); w0 = 2 * np.pi * f0 / SR; al = np.sin(w0) / 2 * np.sqrt(2)
    c = np.cos(w0); sA = 2 * np.sqrt(A) * al
    b = np.array([A * ((A + 1) + (A - 1) * c + sA), -2 * A * ((A - 1) + (A + 1) * c), A * ((A + 1) + (A - 1) * c - sA)])
    a = np.array([(A + 1) - (A - 1) * c + sA, 2 * ((A - 1) - (A + 1) * c), (A + 1) - (A - 1) * c - sA])
    return ss.lfilter(b / a[0], a / a[0], y)


def fade_in(y, ms=2.0):
    n = max(1, int(ms / 1000 * SR)); y = y.copy(); y[:n] *= 0.5 - 0.5 * np.cos(np.linspace(0, np.pi, n)); return y


def norm(y):
    return y / (np.abs(y).max() + 1e-12)


# ---------------------------------------------------------- instrumentos
@lru_cache(maxsize=None)
def _ks(midi, var, dur, bright, damp):
    """Karplus-Strong a 4x (afinacao fina) — corda dedilhada tipo cavaquinho."""
    r = np.random.default_rng(1000 + midi * 7 + var)
    OS = 4; sr = SR * OS; f = hz(midi)
    N = int(round(sr / f - 0.5)); n = int(dur * sr)
    exc = r.uniform(-1, 1, N)
    exc = ss.lfilter([1 - bright], [1, -bright], exc)          # palhetada mais macia
    exc = exc - exc.mean()
    x = np.zeros(n); x[:N] = exc
    a = np.zeros(N + 2); a[0] = 1; a[N] = -damp * 0.5; a[N + 1] = -damp * 0.5
    y = ss.lfilter([1.0], a, x)
    y = ss.resample_poly(y, 1, OS)
    y = peaking(y, 520, 3.0, 1.2)        # corpo de madeira
    y = peaking(y, 2400, 2.0, 1.0)       # brilho da corda (corta o ruido da rua)
    return norm(fade_in(y, 1.0))


def ks(f_midi, vel=1.0, dur=1.6, bright=0.55, damp=0.9965, var=None):
    v = int(rng.integers(0, 3)) if var is None else var
    return vel * _ks(int(f_midi), v, dur, bright, damp)


@lru_cache(maxsize=None)
def _marimba(midi, dur, brilho):
    f = hz(midi); n = int(dur * SR); t = np.arange(n) / SR
    tau = 0.55 * (523.0 / f) ** 0.6
    y = np.sin(2 * np.pi * f * t) * np.exp(-t / tau)
    y += 0.30 * np.sin(2 * np.pi * (f + 0.35) * t) * np.exp(-t / (tau * 1.7))        # tubo ressonante
    y += 0.55 * brilho * np.sin(2 * np.pi * 3.99 * f * t) * np.exp(-t / (tau * 0.32))
    if 9.9 * f < SR / 2 - 2000:
        y += 0.12 * brilho * np.sin(2 * np.pi * 9.9 * f * t) * np.exp(-t / (tau * 0.12))
    m = int(0.004 * SR)
    click = np.random.default_rng(midi).standard_normal(m) * np.exp(-np.arange(m) / (0.0012 * SR))
    y[:m] += 0.06 * sos_f(click, 3200, 'low')
    return norm(fade_in(y, 1.5))


def marimba(f_midi, vel=1.0, dur=1.3, brilho=0.6):
    return vel * _marimba(int(f_midi), dur, brilho)


@lru_cache(maxsize=None)
def _glock(midi, dur):
    f = hz(midi); n = int(dur * SR); t = np.arange(n) / SR
    I = 1.1 * np.exp(-t / 0.12)
    y = np.sin(2 * np.pi * f * t + I * np.sin(2 * np.pi * 2.0 * f * t)) * np.exp(-t / 0.45)
    return norm(fade_in(y, 1.0))


def glock(f_midi, vel=1.0, dur=1.2):
    return vel * _glock(int(f_midi), dur)


@lru_cache(maxsize=None)
def _synth(midi, dur, var):
    r = np.random.default_rng(500 + midi + var)
    f = hz(midi); n = int(dur * SR); t = np.arange(n) / SR
    saw = sum(ss.sawtooth(2 * np.pi * f * (1 + d) * t + r.uniform(0, 6.28)) for d in (-0.005, 0.0, 0.0045))
    bright = sos_f(saw, 3800, 'low'); dark = sos_f(saw, 1100, 'low')
    e = np.exp(-t / 0.06)
    y = (bright * e + dark * (1 - e)) * np.exp(-t / 0.2)
    return norm(fade_in(y, 2.0))


def synth(f_midi, vel=1.0, dur=0.8):
    return vel * _synth(int(f_midi), dur, int(rng.integers(0, 3)))


def strum(fn, notas, vel, gap=0.014, **kw):
    out = np.zeros(int(2.0 * SR))
    for k, m in enumerate(notas):
        y = fn(m, vel=vel * (0.8 + 0.1 * k), **kw)
        i = int(k * gap * SR); j = min(len(out), i + len(y)); out[i:j] += y[:j - i]
    return out / len(notas) ** 0.5


# ------------------------------------------------------------- percussao
def tok(vel=1.0):
    n = int(0.12 * SR); t = np.arange(n) / SR
    y = 0.8 * np.sin(2 * np.pi * 1850 * t) * np.exp(-t / 0.022) + 0.6 * np.sin(2 * np.pi * 930 * t) * np.exp(-t / 0.035)
    return vel * norm(fade_in(y, 0.5))


def tom(vel=1.0):
    n = int(0.3 * SR); t = np.arange(n) / SR
    f = 190 + 120 * np.exp(-t / 0.025); ph = 2 * np.pi * np.cumsum(f) / SR
    y = np.sin(ph) * np.exp(-t / 0.11) + 0.35 * np.sin(2 * ph) * np.exp(-t / 0.05)
    return vel * norm(fade_in(y, 0.5))


def clap(vel=1.0):
    n = int(0.25 * SR); t = np.arange(n) / SR; r = np.random.default_rng(7)
    env = sum(np.where(t >= o, np.exp(-(t - o) / 0.006), 0) for o in (0.0, 0.010, 0.021))
    env = env + 0.5 * np.where(t >= 0.03, np.exp(-(t - 0.03) / 0.08), 0)
    y = ss.sosfilt(ss.butter(2, [900, 3800], btype='band', fs=SR, output='sos'), r.standard_normal(n) * env)
    return vel * norm(y)


def shaker(vel=1.0):
    n = int(0.08 * SR); t = np.arange(n) / SR
    env = (1 - np.exp(-t / 0.007)) * np.exp(-t / 0.028)
    y = sos_f(rng.standard_normal(n), 4500, 'high') * env
    return vel * norm(y)


# ------------------------------------------------------------------ mesa
class Pista:
    def __init__(self, dur):
        self.n = int(dur * SR); self.buf = np.zeros(self.n + SR * 3)

    def put(self, t, y, gain=1.0):
        i = int(round(t * SR)); j = min(i + len(y), len(self.buf)); self.buf[i:j] += gain * y[:j - i]

    def out(self, wrap=True):
        y = self.buf[:self.n].copy()
        if wrap:  # a cauda do fim volta ao inicio (ciclo sem corte no Android)
            tail = self.buf[self.n:self.n + SR]
            y[:len(tail)] += tail
        return y


def reverb(y, wet=0.16, decay=0.3, pre=0.012):
    n = int(1.2 * SR); t = np.arange(n) / SR; r = np.random.default_rng(99)
    ir = r.standard_normal(n) * np.exp(-t / decay); ir = sos_f(ir, 5000, 'low'); ir[:int(pre * SR)] = 0
    ir /= np.sqrt(np.sum(ir ** 2))
    # convolucao circular: a cauda do fim entra no inicio (o ficheiro toca em ciclo)
    L = len(y); Y = np.fft.rfft(y, L + n); H = np.fft.rfft(ir, L + n)
    w = np.fft.irfft(Y * H, L + n)
    wl = w[:L].copy(); wl[:n] += w[L:L + n]
    return y + wet * wl


def compressor(y, thr_db=-18, ratio=3.0, att=0.004, rel=0.09):
    env = np.abs(y)
    a_att = np.exp(-1 / (att * SR)); a_rel = np.exp(-1 / (rel * SR))
    # envelope via filtros (rapido): ataque e libertacao
    e1 = ss.lfilter([1 - a_att], [1, -a_att], env)
    e2 = ss.lfilter([1 - a_rel], [1, -a_rel], env)
    e = np.maximum(e1, e2)
    db = 20 * np.log10(e + 1e-9)
    gain_db = -np.maximum(db - thr_db, 0) * (1 - 1 / ratio)
    return y * 10 ** (gain_db / 20)


def limiter(y, ceiling_db=-1.3, look=0.003, rel=0.06):
    """Limitador de pico verdadeiro (mede os picos a 4x)."""
    from scipy.ndimage import maximum_filter1d
    c = 10 ** (ceiling_db / 20); L = int(look * SR)
    up = np.abs(ss.resample_poly(y, 4, 1))
    pk = up[:len(y) * 4].reshape(-1, 4).max(axis=1) if len(up) >= len(y) * 4 else np.abs(y)
    pk = np.maximum(pk, np.abs(y))
    need = maximum_filter1d(np.maximum(pk / c, 1.0), size=2 * L + 1)
    g = 1.0 / need
    a = np.exp(-1 / (rel * SR))
    sm = ss.lfilter([1 - a], [1, -a], g)
    g2 = np.minimum(g, sm)
    g2 = ss.sosfiltfilt(ss.butter(1, 400, fs=SR, output='sos'), g2)
    return y * np.minimum(g2, g)


def master(y, target_lufs=-10.0):
    y = sos_f(y, 220, 'high')
    y = peaking(y, 2600, 1.0, 0.9)
    y = shelf_high(y, 7500, -2.5)
    y = compressor(y, -20, 2.2)
    meter = pyln.Meter(SR)
    for _ in range(4):
        y = y * 10 ** ((target_lufs - meter.integrated_loudness(y)) / 20)
        y = limiter(y, -1.3)
    tp = np.abs(ss.resample_poly(y, 4, 1)).max()
    if tp > 10 ** (-1.0 / 20):
        y *= 10 ** (-1.0 / 20) / tp
    n = int(0.004 * SR); y[:n] *= np.linspace(0, 1, n); y[-n:] *= np.linspace(1, 0, n)
    return y


# ----------------------------------------------------------------- voz
def prep_voz(path, fade_ms=25):
    v, sr = sf.read(path); assert sr == SR
    v = sos_f(v, 140, 'high'); v = peaking(v, 3000, 3.5, 0.8); v = peaking(v, 220, -2.0, 1.0)
    v = compressor(v, -24, 3.0, 0.002, 0.06)
    env = ss.sosfiltfilt(ss.butter(2, 30, fs=SR, output='sos'), np.abs(ss.hilbert(v)))
    on = int(np.argmax(env > 0.12 * env.max()))
    v = v[max(0, on - int(0.01 * SR)):]
    v = fade_in(v, 3); n = int(fade_ms / 1000 * SR); v[-n:] *= np.cos(np.linspace(0, np.pi / 2, n)) ** 1.5
    return norm(v)


def ducking(voz_track, amount_db=-8.0):
    env = ss.sosfiltfilt(ss.butter(2, 10, fs=SR, output='sos'), np.abs(voz_track))
    env = np.clip(env / (env.max() + 1e-9) * 3, 0, 1)
    return 10 ** (amount_db * env / 20)


# ------------------------------------------------------------- arranjo
def fase(c):
    return 'A' if c < 4 else ('B' if c < 8 else 'C')


def motivo_notas(acorde):
    final = A5 if acorde == 'D' else G5
    return [(0, D5, 0.62), (1, Fs5, 0.74), (2, B5, 1.0), (4, final, 0.86)]


def opcao(lead, camada=None, cama=None, voz=None, voz_ciclos=(0, 8), estilo='organico',
          voz_ganho=0.9, stems=None):
    dur = CYCLE * NCYC
    mus = Pista(dur); perc = Pista(dur); vz = Pista(dur)
    for c in range(NCYC):
        t0 = c * CYCLE; F = fase(c); ac = PROG[c % 4]
        com_voz = voz is not None and c in voz_ciclos
        boost = {'A': 1.0, 'B': 1.05, 'C': 1.1}[F]
        notas = motivo_notas(ac)
        for (k, m, v) in notas:
            if com_voz and k >= 2:
                continue          # a voz canta o "BO-ra"
            mus.put(t0 + k * S16, lead(m, vel=v * boost))
            if camada:
                mus.put(t0 + k * S16, camada(m, vel=0.38 * v * boost))
        # cama harmonica: acorde dedilhado no tempo forte (com o BO)
        if cama:
            mus.put(t0 + 2 * S16, strum(cama, ACORDES[ac], 0.5 if not com_voz else 0.42))
            if F in ('B', 'C'):
                mus.put(t0 + 10 * S16, strum(cama, ACORDES[ac], 0.3))
        if com_voz:
            vz.put(t0 + 2 * S16 - 0.03, voz, 1.0)
        # eco "BO-ra" (bora, bora!) nas fases B e C
        voz_longa = com_voz and len(voz) > 0.9 * SR
        if F in ('B', 'C') and not voz_longa:
            ev = 0.5 if F == 'B' else 0.62
            mus.put(t0 + 8 * S16, lead(B5, vel=ev * boost))
            mus.put(t0 + 10 * S16, lead(notas[3][1], vel=0.85 * ev * boost))
        if F == 'C' and not com_voz:
            mus.put(t0 + 2 * S16, glock(B5 + 12, vel=0.22))
        # --- percussao
        if estilo == 'organico':
            perc.put(t0 + 2 * S16, tok(), 0.38)
            perc.put(t0 + 2 * S16, tom(), 0.5)
            if F in ('B', 'C'):
                perc.put(t0 + 10 * S16, tom(), 0.35)
                for k in range(8):
                    perc.put(t0 + k * 2 * S16, shaker(), 0.12 if k % 2 else 0.18)
            if F == 'C':
                perc.put(t0 + 4 * S16, clap(), 0.25); perc.put(t0 + 12 * S16, clap(), 0.25)
        else:
            perc.put(t0 + 0 * S16, tom(), 0.6); perc.put(t0 + 2 * S16, tom(), 0.45); perc.put(t0 + 6 * S16, tom(), 0.4)
            perc.put(t0 + 4 * S16, clap(), 0.45); perc.put(t0 + 12 * S16, clap(), 0.45)
            for k in range(16):
                perc.put(t0 + k * S16, shaker(), 0.16 if k % 2 else 0.09)
            if F == 'C':
                perc.put(t0 + 10 * S16, tom(), 0.45)
    m = reverb(mus.out() + 0.85 * perc.out(), 0.16)
    if voz is None:
        return master(m)
    v = vz.out()
    m = m * ducking(v, -8.0)
    v = reverb(v, 0.07, 0.18)
    mm = 0.55 * norm(m)
    y = mm + voz_ganho * v
    if stems is not None:
        stems['musica'] = mm; stems['voz'] = voz_ganho * v
    return master(y)


def analisar(nome, y):
    meter = pyln.Meter(SR); L = meter.integrated_loudness(y)
    tp = 20 * np.log10(np.abs(ss.resample_poly(y, 4, 1)).max() + 1e-12)
    f, P = ss.welch(y, SR, nperseg=8192); tot = P.sum()
    band = lambda a, b: round(P[(f >= a) & (f < b)].sum() / tot * 100, 1)
    return dict(nome=nome, dur=round(len(y) / SR, 2), lufs=round(L, 1), true_peak_db=round(tp, 2),
                pct_300_1k=band(300, 1000), pct_1k_4k=band(1000, 4000), pct_4k_mais=band(4000, 22050),
                centroide=int((f * P).sum() / tot), salto_no_ciclo=round(float(abs(y[-1] - y[0])), 4))


def gravar(y, base):
    sf.write(base + '.wav', y, SR, subtype='PCM_16')
    subprocess.run(['ffmpeg', '-hide_banner', '-loglevel', 'error', '-y', '-i', base + '.wav',
                    '-c:a', 'libmp3lame', '-b:a', '192k', base + '.mp3'], check=True)


if __name__ == '__main__':
    out = sys.argv[1] if len(sys.argv) > 1 else 'saida2'
    os.makedirs(out, exist_ok=True)
    vf = prep_voz('voz/fem_bora.wav')
    vm = prep_voz('voz/masc_bora_novo_pedido.wav')
    res = []
    y1 = opcao(ks, camada=marimba, cama=lambda m, vel=1.0: ks(m, vel=vel, dur=1.8, bright=0.45), voz=vf)
    gravar(y1, f'{out}/Opcao 1 - Bora com voz'); res.append(analisar('opcao1', y1))
    y2 = opcao(lambda m, vel=1.0: marimba(m, vel=vel, brilho=0.85), camada=lambda m, vel=1.0: glock(m + 12, vel=vel * 0.8),
               cama=lambda m, vel=1.0: marimba(m, vel=vel, brilho=0.4), voz=None)
    gravar(y2, f'{out}/Opcao 2 - So musica'); res.append(analisar('opcao2', y2))
    y3 = opcao(synth, camada=None, cama=lambda m, vel=1.0: synth(m, vel=vel * 0.8), voz=vm, estilo='urbano', voz_ganho=1.1)
    gravar(y3, f'{out}/Opcao 3 - Bora novo pedido'); res.append(analisar('opcao3', y3))
    print(json.dumps(res, indent=0, ensure_ascii=False))

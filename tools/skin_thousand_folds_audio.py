"""Sounds of the AIR skin "Thousand Folds": stiff paper. Creases, snapped fans, pages riffled by the wind.
python tools/skin_thousand_folds_audio.py"""
from skin_audio import *
import audio_synth as A

D4, A4, D5, E5, FS5, A5 = 293.66, 440.0, 587.33, 659.26, 739.99, 880.0


def crease(d=0.07, bright=1.0, body=520):
    """One fold pressed into a stiff sheet: a dry crack with the sheet's own hollow under it."""
    n = filt(white(d), "bp", 2600 * bright, 0.7)
    n = n / np.std(n) * decay(d, d * 0.8, 0.0012)
    b = filt(white(d), "bp", body, 1.6)
    b = b / np.std(b) * decay(d, d * 1.1, 0.002)
    return n + 0.55 * b


def rustle(d, lo=900, hi=3800, grain=95):
    """Paper moving against paper: noise whose loudness is itself a crackle."""
    a = np.maximum(0, wander(d, grain, -0.6, 1.0)) ** 1.5
    n = sweep(white(d), ramp(d, lo, hi), "bp", 0.7)
    return n / np.std(n) * a / (np.sqrt(np.mean(a ** 2)) + 1e-9)


def riffle(d, first, last, n, bright=1.0):
    """The edge of a pad let go under a thumb: clicks that run together (first/last = seconds apart)."""
    b = np.zeros(n_of(d))
    at = 0.0
    for i in range(n):
        k = i / max(n - 1.0, 1.0)
        put(b, crease(0.05, bright * (0.8 + 0.5 * k), 420 + 260 * k), at, 0.55 + 0.45 * np.sin(np.pi * k))
        at += first * (last / first) ** k
        if at > d - 0.05:
            break
    return b


def sheets(d, rate, cut=2200, depth=0.85, clicks=0.25):
    """Sheets beating in a steady wind (loops): every beat has its own slap."""
    t = tt(d)
    r = round(rate * d) / d
    ph = 2 * np.pi * r * t + 0.9 * np.sin(2 * np.pi * t / d) + 0.5 * np.sin(4 * np.pi * t / d)
    a = (0.5 + 0.5 * np.sin(ph)) ** 3
    n = sweep(pink(d), wander(d, 1.0, cut * 0.6, cut * 1.3), "bp", 0.6)
    out = n / np.std(n) * (1 - depth + depth * a)
    for i in range(int(round(r * d))):
        put(out, crease(0.04, A.rng.uniform(0.7, 1.2), A.rng.uniform(380, 700)), (i + 0.25) / r + A.rng.uniform(-0.01, 0.01), clicks * A.rng.uniform(0.4, 1.0), wrap=True)
    return out


def breath(d, a, b, peak=0.35):
    n = sweep(pink(d), ramp(d, a, b), "bp", 0.8)
    return n / np.std(n) * bell_env(d, peak, 1.8)


@variants("snap", 2)
def snap(i):
    d = 0.5
    b = padded(d)
    put(b, riffle(0.16, 0.016, 0.006, 14, 0.9 + 0.1 * i), 0.0, 0.7)
    put(b, crease(0.14, 0.8, 300 + 40 * i), 0.13, 1.7)                  # the fan is open
    put(b, tone(ramp(0.2, 190, 95)) * decay(0.2, 0.2, 0.003), 0.13, 1.0)
    put(b, breath(0.35, 1400, 500), 0.10, 0.45)
    put(b, rustle(0.25, 2600, 1500), 0.20, 0.10)
    return finish_shot(b, d, -17, fade_out=0.1)


@sound("dart.wav")
def dart():
    d = 0.75
    b = padded(d)
    put(b, crease(0.1, 1.0, 420), 0.0, 1.2)
    put(b, crease(0.1, 1.2, 560), 0.045, 1.0)
    put(b, crease(0.12, 0.9, 330), 0.085, 1.4)
    put(b, breath(0.65, 3600, 700, 0.14), 0.03, 1.3)
    put(b, tone(ramp(0.35, 240, 80)) * decay(0.35, 0.3, 0.004), 0.04, 0.9)
    flap = np.sin(2 * np.pi * np.cumsum(ramp(0.5, 62, 30)) / 44100.0) > 0.2        # a sheet trembling in the rush
    put(b, rustle(0.5, 3000, 1200) * flap[:n_of(0.5)] * bell_env(0.5, 0.2, 1.5), 0.08, 0.30)
    return finish_shot(reverb(b, 0.35, 0.10, 5000), d, -15, fade_out=0.15)


@sound("unfold.wav")
def unfold():
    d = 0.55
    b = padded(d)
    for k in range(8):                                     # eight blades, one after another
        put(b, crease(0.07, 0.8 + 0.07 * k, 380 + 45 * k), 0.036 * k, 0.65 + 0.06 * k)
    put(b, breath(0.45, 500, 1900, 0.5), 0.03, 0.7)
    return finish_shot(b, d, -19, fade_out=0.1)


@sound("flutter_loop.ogg")
def flutter_loop():
    return finish_loop(sheets(4.0, 13.0, 1900, 0.75, 0.30), -21)


@sound("fold.wav")
def fold():
    d = 0.4
    b = padded(d)
    for k in range(6):
        put(b, crease(0.06, 1.1 - 0.08 * k, 600 - 50 * k), 0.026 * k, 0.8 - 0.05 * k)
    put(b, crease(0.12, 0.6, 240), 0.17, 1.2)
    return finish_shot(b, d, -21, fade_out=0.1)


@sound("pinwheel.wav")
def pinwheel():
    d = 1.5
    b = padded(d)
    put(b, riffle(1.1, 0.085, 0.018, 34, 0.9), 0.0, 0.75)            # the wheel catches the wind
    put(b, breath(1.3, 380, 2300, 0.5), 0.0, 1.0)
    put(b, crease(0.16, 0.7, 260), 0.0, 1.5)
    put(b, tone(ramp(0.5, 75, 120)) * bell_env(0.5, 0.2, 2), 0.0, 0.8)
    for i, f in enumerate((D4, A4, D5, E5)):
        put(b, note(f, 0.9, 0.35), 0.16 + 0.11 * i, 0.16)
    put(b, rustle(0.9, 1500, 3500) * bell_env(0.9, 0.4, 1.5), 0.3, 0.12)
    return finish_shot(reverb(b, 0.8, 0.16, 5000), d, -16, fade_out=0.4)


@sound("pinwheel_loop.ogg")
def pinwheel_loop():
    d = 5.0
    x = 0.9 * sheets(d, 9.0, 1500, 0.5, 0.35)
    n = sweep(pink(d), wander(d, 0.6, 400, 900), "bp", 0.7)
    return finish_loop(x + 0.7 * n / np.std(n), -22)


@sound("flock.wav")
def flock():
    d = 3.0
    b = padded(d)
    put(b, breath(0.6, 260, 1900, 0.85), 0.0, 0.9)                     # every letter lifts at once ...
    put(b, rustle(0.6, 700, 3000) * np.linspace(0, 1, n_of(0.6)) ** 2, 0.0, 0.45)
    for at, g in ((0.55, 1.8), (0.70, 1.3), (0.83, 1.6)):              # ... and is folded: three great creases
        put(b, crease(0.22, 0.6, 190), at, g)
        put(b, tone(ramp(0.45, 130, 52)) * decay(0.45, 0.45, 0.004), at, 1.0 * g)
    for i in range(46):                                                # the flock takes off
        k = i / 45.0
        put(b, crease(0.05, A.rng.uniform(0.6, 1.3), A.rng.uniform(350, 800)), 0.95 + 1.7 * k ** 1.3 + A.rng.uniform(0, 0.02), 0.75 * (1 - k) ** 0.7)
    put(b, breath(1.9, 1700, 420, 0.15), 0.85, 1.0)
    for i, f in enumerate((D4, A4, D5, FS5, A5)):
        put(b, note(f, 1.9, 0.35), 0.86 + 0.06 * i, 0.26)
    return finish_shot(reverb(b, 1.4, 0.22, 4500), d, -13.6, fade_out=0.8)


@sound("flock_loop.ogg")
def flock_loop():
    d = 6.0
    x = 0.8 * sheets(d, 6.0, 1100, 0.6, 0.30) + 0.5 * sheets(d, 8.5, 1900, 0.8, 0.25) + 0.3 * sheets(d, 11.0, 2600, 0.8, 0.15)
    for k in range(4):                                                 # one of the great cranes passes
        put(x, breath(0.8, 320, 700, 0.4), 1.5 * k + 0.2, 1.2, wrap=True)
        put(x, crease(0.12, 0.5, 220), 1.5 * k + 0.5, 0.6, wrap=True)
    return finish_loop(x, -22)


@sound("pages.ogg")
def pages():
    d = 5.0
    x = sheets(d, 10.0, 1700, 0.6, 0.22)
    return finish_loop(x, -20)


build("thousand_folds")

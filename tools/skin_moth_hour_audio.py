"""Sounds of the AIR skin "Moth Hour": velvet wing beats, dust, and a low hum like a lamp.
python tools/skin_moth_hour_audio.py"""
from skin_audio import *
import audio_synth as A

E2, B2, E3, G3, B3, D4, FS4, B4, E5 = 82.41, 123.47, 164.81, 196.0, 246.94, 293.66, 369.99, 493.88, 659.26


def beat(d=0.3, cut=900, weight=1.0):
    """One beat of a velvet wing: a soft cup of air, no edge to it."""
    n = sweep(pink(d), ramp(d, cut, cut * 0.25), "lp", 1.4)
    n = n / np.std(n) * bell_env(d, 0.18, 2.2)
    low = tone(ramp(d, 105, 52)) * bell_env(d, 0.16, 2.4)
    cloth = filt(white(d), "bp", 1700, 0.8)
    cloth = cloth / np.std(cloth) * bell_env(d, 0.12, 3.5)
    return n + 1.3 * weight * low + 0.22 * cloth


def dust(d, density=60, lo=2600, hi=6800):
    """Scales of a wing falling through lamp light: tiny soft ticks."""
    b = np.zeros(n_of(d))
    for _ in range(int(d * density)):
        f = A.rng.uniform(lo, hi)
        g = tone(np.full(n_of(0.05), f)) * decay(0.05, 0.05, 0.006)
        put(b, g, A.rng.uniform(0, max(d - 0.06, 0.01)) ** 1.0, A.rng.uniform(0.2, 1.0))
    return b


def hum(d, freqs, rate=0.5, buzz=0.35):
    """A lamp with something living in it (loops): slow beating partials and a soft wing buzz."""
    t = tt(d)
    out = np.zeros(len(t))
    for k, f0 in enumerate(freqs):
        for det in (-0.003, 0.004):
            f = round(f0 * (1 + det) * d) / d
            ph = A.rng.uniform(0, 6.28)
            out += sum(np.sin(2 * np.pi * f * m * t + ph * m) / m ** 1.8 for m in range(1, 6)) / (1 + 0.5 * k)
    r = max(1, round(rate * d)) / d
    out = filt(out, "lp", 900, 1) * (0.8 + 0.2 * np.sin(2 * np.pi * r * t))
    f = round(41.2 * d) / d
    b = filt(np.maximum(0, np.sin(2 * np.pi * f * t)) ** 3, "bp", 260, 0.8)
    return out / np.std(out) + buzz * b / np.std(b) * (0.6 + 0.4 * wander(d, 3.0))


def flutter(d, rate, cut=1100, depth=0.8):
    """Air under open wings that tremble (loops)."""
    t = tt(d)
    r = round(rate * d) / d
    a = (0.5 + 0.5 * np.sin(2 * np.pi * r * t + 0.8 * np.sin(2 * np.pi * t / d))) ** 1.6
    n = sweep(pink(d), wander(d, 1.2, cut * 0.6, cut * 1.3), "lp", 1.2)
    return n / np.std(n) * (1 - depth + depth * a)


@variants("wingbeat", 2)
def wingbeat(i):
    d = 0.55
    b = padded(d)
    put(b, beat(0.16, 1300, 0.4), 0.0, 0.45)
    put(b, beat(0.34, 900 + 150 * i, 1.0), 0.09, 1.0)
    put(b, dust(0.4, 45), 0.14, 0.10)
    put(b, note([E3, B2 * 1.5][i - 1 if i else 0], 0.4, 0.3) * np.linspace(1, 0, n_of(0.4)), 0.09, 0.14)
    return finish_shot(b, d, -17, fade_out=0.1)


@sound("blink.wav")
def blink():
    d = 0.75
    b = padded(d)
    put(b, sweep(white(0.10), ramp(0.10, 700, 3200), "bp", 1.0) * np.linspace(0, 1, n_of(0.10)) ** 2, 0.0, 0.5)
    put(b, beat(0.4, 1500, 1.3), 0.08, 1.0)
    put(b, sweep(pink(0.5), ramp(0.5, 2600, 400), "bp", 0.9) * decay(0.5, 0.45, 0.01), 0.09, 1.3)
    put(b, modal([B4, E5 * 1.5, E5 * 2.76], [0.5, 0.35, 0.2], [1.0, 0.5, 0.2], 0.5), 0.09, 0.13)
    put(b, dust(0.5, 60), 0.12, 0.10)
    return finish_shot(reverb(b, 0.4, 0.12, 4000), d, -15, fade_out=0.15)


@sound("open.wav")
def open_():
    d = 0.5
    b = padded(d)
    put(b, sweep(pink(0.4), ramp(0.4, 400, 1900), "bp", 0.8) * bell_env(0.4, 0.45, 2.0), 0.0, 1.0)
    put(b, beat(0.25, 800, 0.8), 0.16, 0.8)
    return finish_shot(b, d, -19, fade_out=0.1)


@sound("flutter_loop.ogg")
def flutter_loop():
    d = 4.0
    return finish_loop(flutter(d, 11.0) + 0.35 * hum(d, [E2, B2], 0.5), -21)


@sound("fold.wav")
def fold():
    d = 0.4
    b = padded(d)
    put(b, beat(0.18, 900, 0.5), 0.0, 0.8)
    put(b, beat(0.16, 650, 0.7), 0.12, 0.7)
    return finish_shot(b, d, -21, fade_out=0.1)


@sound("lamps_up.wav")
def lamps_up():
    d = 1.5
    b = padded(d)
    for i, f in enumerate((E3, B3, D4, FS4, B4)):
        put(b, note(f, 1.1, 0.35), 0.07 * i, 0.22)
    for i in range(9):                                      # the moths come up, faster and faster
        put(b, beat(0.14, 1100 + 90 * i, 0.3), 0.02 + 0.75 * (i / 9.0) ** 0.8, 0.35 - 0.02 * i)
    put(b, sweep(pink(1.1), ramp(1.1, 350, 2400), "bp", 0.9) * bell_env(1.1, 0.5, 1.6), 0.0, 0.8)
    put(b, beat(0.4, 700, 1.4), 0.0, 0.8)
    put(b, dust(1.0, 50), 0.3, 0.08)
    return finish_shot(reverb(b, 0.9, 0.2, 4200), d, -16, fade_out=0.4)


@sound("lamps_loop.ogg")
def lamps_loop():
    d = 5.0
    return finish_loop(0.8 * flutter(d, 14.0, 1400, 0.5) + 0.55 * hum(d, [E3, B3, D4], 0.4, 0.25), -22)


@sound("moth_hour.wav")
def moth_hour():
    d = 3.0
    b = padded(d)
    put(b, sweep(pink(0.5), ramp(0.5, 250, 1700), "bp", 0.9) * np.linspace(0, 1, n_of(0.5)) ** 2, 0.0, 0.7)      # breathes in
    for at, g in ((0.50, 1.6), (1.15, 1.0), (1.75, 0.7)):        # three beats of something very large
        put(b, beat(0.75, 620, 2.0), at, g)
        put(b, drive(tone(ramp(0.6, 82, 41)) * decay(0.6, 0.6, 0.02), 1.6), at + 0.08, 1.1 * g)
    for i, f in enumerate((E2 * 2, B3, E3 * 2, G3 * 2, FS4 * 2)):
        put(b, note(f, 2.2, 0.35), 0.52 + 0.05 * i, 0.26)
    h = hum(2.4, [E2, B2, E3], 0.5)
    put(b, h * bell_env(2.4, 0.35, 1.3), 0.45, 0.35)
    put(b, dust(1.8, 70), 0.7, 0.10)
    return finish_shot(reverb(b, 1.6, 0.25, 3800), d, -13, fade_out=0.8)


@sound("moth_hour_loop.ogg")
def moth_hour_loop():
    d = 6.0
    x = 0.9 * flutter(d, 7.0, 750, 0.5) + 0.5 * hum(d, [E2, B2, E3, G3], 0.33)
    for k in range(4):                                     # the great wings, once every second and a half
        put(x, beat(0.9, 480, 1.6), 1.5 * k + 0.2, 1.1, wrap=True)
    return finish_loop(x, -22)


@sound("hum.ogg")
def hum_loop():
    d = 5.0
    return finish_loop(hum(d, [E2, B2, E3], 0.4, 0.6), -20)


build("moth_hour")

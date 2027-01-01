"""Sounds of the ICE skin "Rose Window": glass, rubbed and struck. python tools/skin_rose_window_audio.py"""
from skin_audio import *
import audio_synth as A

D3, A3, D4, E4, FS4, G4, A4, B4, CS5, D5, E5, FS5, G5, A5, B5, CS6, D6, E6, FS6, A6 = (
    146.83, 220.0, 293.66, 329.63, 369.99, 392.0, 440.0, 493.88, 554.37, 587.33, 659.26, 739.99, 783.99, 880.0, 987.77,
    1108.73, 1174.66, 1318.51, 1479.98, 1760.0)


def rim(f, d, loop=False, trem=5.0, depth=0.18):
    """A wet finger on the rim of a glass: nearly a sine, slow to speak, trembling, with a breath of skin on it."""
    t = tt(d)
    if loop:
        f = round(f * d) / d
        trem = max(1, round(trem * d)) / d
    ph = 2 * np.pi * f * t
    am = 1.0 - depth * (0.5 + 0.5 * np.sin(2 * np.pi * trem * t + f))
    x = (np.sin(ph) + 0.16 * np.sin(2 * ph + 0.4) + 0.07 * np.sin(3 * ph + 1.1)) * am
    return x + filt(pink(d), "bp", min(f * 2, 9000), 6.0) * 0.05


def swell(d, rise, fall):
    t = tt(d)
    return np.clip(t / rise, 0, 1) ** 1.3 * np.clip((d - t) / fall, 0, 1) ** 1.5


def ping(f, d=1.0, hard=1.0):
    """A pane tapped with a nail: the partials of a plate of glass."""
    x = modal([f, f * 2.32, f * 4.25, f * 6.63, f * 9.38], [d, d * 0.55, d * 0.3, 0.12, 0.05],
              [1.0, 0.42, 0.22 * hard, 0.14 * hard, 0.08 * hard], d)
    k = white(0.004) * decay(0.004, 0.003, 0.0002)
    x[:len(k)] += k * 0.12 * hard
    return x


def toll(f, d=2.0):
    """A church bell, far off."""
    return modal([f * 0.5, f, f * 1.19, f * 1.5, f * 2.0, f * 2.51, f * 3.01], [d, d * 0.8, d * 0.6, d * 0.45, d * 0.5, d * 0.25, d * 0.2],
                 [0.55, 0.8, 0.5, 0.3, 0.7, 0.25, 0.2], d)


def voices(freqs, d, vowel=(620, 1150, 2600), loop=True):
    """A small choir singing "ah": saws, a little apart, through three formants."""
    t = tt(d)
    b = np.zeros(len(t))
    for f in freqs:
        for det in (-0.004, 0.0, 0.0045):
            g = f * (1 + det)
            if loop:
                g = round(g * d) / d
            ph = g * t + 0.0025 * g * np.sin(2 * np.pi * round(4.8 * d) / d * t + f + det * 900) / 4.8
            for h in range(1, 14):
                if g * h < 6000:
                    b += np.sin(2 * np.pi * h * ph + h * f) / h
    out = np.zeros(len(t))
    for fc, q, a in zip(vowel, (5.0, 7.0, 8.0), (1.0, 0.6, 0.25)):
        out += filt(b, "bp", fc, q) * a
    return out / (np.std(out) + 1e-9)


@sound("harmonica_loop.ogg")
def harmonica_loop():
    """Four slow chords on the rims of glasses, each melting into the next (16 s, loops)."""
    bar = 4.0
    chords = [(D4, A4, FS5, D6), (B4 / 2, A4, FS5, CS6), (G4, B4, E5, B5), (A3, A4, E5, CS6)]
    b = np.zeros(n_of(bar * 4))
    for i, c in enumerate(chords):
        for k, f in enumerate(c):
            d = bar + 1.6
            put(b, rim(f, d, trem=4.0 + k) * swell(d, 1.3 + 0.15 * k, 1.7), i * bar + 0.10 * k, [0.55, 0.8, 0.6, 0.32][k], True)
    for i, f in enumerate((FS5, E5, A5, FS5, G5, E5, CS5, E5)):          # a voice above them
        put(b, rim(f * 2, 1.6) * swell(1.6, 0.35, 1.0), i * 2.0 + 0.9, 0.16, True)
    return finish_loop(reverb(b, 1.4, 0.3, 5000, True), -21, -4)


@sound("floor_start.wav")
def floor_start():
    d = 0.6
    b = padded(d)
    for i, f in enumerate((A5, D6, FS6)):
        put(b, ping(f, 0.5), i * 0.045, 0.5)
    put(b, rim(A4, 0.55) * swell(0.55, 0.15, 0.35), 0.0, 0.4)
    put(b, sweep(white(0.3), ramp(0.3, 2500, 7000), "bp", 1.5) * bell_env(0.3, 0.3), 0.03, 0.15)
    return finish_shot(reverb(b, 0.6, 0.2), d, -17, fade_out=0.15)


@sound("floor_loop.ogg")
def floor_loop():
    """Blades on glass: a sung hiss, and the panes ticking as they set."""
    d = 3.0
    b = np.zeros(n_of(d))
    notes = (D6, FS6, A6, E6, B5 * 2, A6)
    for i in range(30):
        put(b, ping(notes[(i * 5) % 6] * (2 if i % 4 == 0 else 1), 0.25, 0.7), i * d / 30 + A.rng.uniform(0, 0.03), A.rng.uniform(0.08, 0.26), True)
    b = b / np.std(b)
    b += 0.9 * sweep(white(d), wander(d, 1.0, 4200, 7000), "bp", 2.2)
    b += 0.30 * rim(D5, d, True, 6.0, 0.3) + 0.22 * rim(A5, d, True, 7.0, 0.3)
    return finish_loop(b, -23, -4)


@sound("floor_end.wav")
def floor_end():
    d = 0.7
    b = padded(d)
    for i, f in enumerate((FS6, D6, A5, D5)):
        put(b, ping(f, 0.45, 0.6), i * 0.07, 0.42)
    return finish_shot(reverb(b, 0.6, 0.2), d, -19, fade_out=0.2)


@sound("panes.wav")
def panes():
    """Five pairs of panes slide open one behind the other, and ring."""
    d = 0.95
    b = padded(d)
    fc = np.concatenate([ramp(0.14, 1000, 6000), ramp(0.5, 6000, 1400)])
    put(b, sweep(white(0.64), fc, "bp", 1.0) * bell_env(0.64, 0.2, 1.4), 0.0, 0.9)
    for i, f in enumerate((D5, FS5, A5, CS6, E6)):
        at = 0.02 + i * 0.055
        put(b, filt(white(0.10), "bp", 1500 + 300 * i, 3.0) * bell_env(0.10, 0.4), at, 0.55)               # glass in its groove
        put(b, ping(f, 0.7), at + 0.03, 0.42)
        put(b, ping(f * 2, 0.4, 0.5), at + 0.045, 0.18)
    return finish_shot(reverb(b, 0.7, 0.22, 7000), d, -13, fade_out=0.25)


@sound("windows.wav")
def windows():
    """Stone comes up out of the ice, and five panes are struck like a row of bells."""
    d = 1.4
    b = padded(d)
    put(b, tone(ramp(0.3, 110, 52)) * decay(0.3, 0.3), 0.0, 0.9)
    put(b, sweep(white(0.35), ramp(0.35, 300, 1800), "bp", 0.9) * bell_env(0.35, 0.5), 0.0, 0.7)
    for i, f in enumerate((A4, D5, FS5, A5, D6)):
        put(b, ping(f, 1.2), 0.06 + i * 0.055, 0.55)
        put(b, ping(f * 1.004, 1.2, 0.3), 0.06 + i * 0.055, 0.3)
    put(b, rim(D5, 1.1) * swell(1.1, 0.25, 0.8), 0.15, 0.30)
    return finish_shot(reverb(b, 1.0, 0.25, 6500), d, -13, fade_out=0.35)


@sound("rose.wav")
def rose():
    """The great window in the floor: a bell, then the petals light one after the other."""
    d = 1.9
    b = padded(d)
    put(b, toll(D4, 1.8), 0.0, 0.9)
    put(b, sweep(white(0.8), np.concatenate([ramp(0.35, 500, 4200), ramp(0.45, 4200, 2000)]), "bp", 1.2) * bell_env(0.8, 0.3, 1.5), 0.0, 0.45)
    for i, f in enumerate((A4, D5, E5, FS5, A5, B5, D6, E6, FS6, A6)):
        put(b, ping(f, 0.9, 0.8), 0.10 + i * 0.06, 0.34 - i * 0.012)
    return finish_shot(reverb(b, 1.1, 0.25, 6000), d, -14, fade_out=0.4)


@variants("pane_break", 2)
def pane_break(i):
    d = 1.1
    b = padded(d)
    put(b, white(0.012) * decay(0.012, 0.01, 0.0003), 0.0, 0.8)
    put(b, modal([760 + 90 * i, 1540, 2480, 3900, 6400], [0.3, 0.26, 0.22, 0.16, 0.1], [0.7, 1, 0.8, 0.55, 0.35], 0.4), 0.0, 0.6)
    put(b, crackle(0.85, 110, 2800, 10000, 0.05, density=decay(0.85, 0.9, 0.004)), 0.0, 0.75)
    for k in range(9):
        put(b, ping(A.rng.choice([D6, E6, FS6, A6, B5 * 2, D6 * 2]), 0.4, 0.8), 0.06 + k * 0.055 + A.rng.uniform(0, 0.04), 0.24 * (1 - k / 14))
    return finish_shot(reverb(b, 0.7, 0.2, 7500), d, -13, fade_out=0.3)


@sound("nave.wav")
def nave():
    """A breath of light, the great window gives way, and the whole nave answers."""
    d = 2.8
    b = padded(d)
    for i, f in enumerate((D4, A4, D5, FS5, A5)):
        put(b, rim(f, 0.62) * np.linspace(0, 1, n_of(0.62)) ** 2.0, 0.0, 0.30)
    put(b, sweep(white(0.55), ramp(0.55, 800, 7500), "bp", 1.4) * np.linspace(0, 1, n_of(0.55)) ** 2.5, 0.0, 0.5)
    hit = 0.56
    put(b, white(0.014) * decay(0.014, 0.012, 0.0003), hit, 0.9)
    put(b, crackle(1.3, 150, 2200, 10000, 0.06, density=decay(1.3, 1.2, 0.004)), hit, 0.85)
    put(b, drive(tone(ramp(0.7, 92, 40)) * decay(0.7, 0.6), 2.2), hit, 0.9)
    put(b, toll(D4, 2.1), hit, 0.75)
    put(b, toll(A3, 2.1), hit + 0.02, 0.45)
    ch = voices((D4, A4, D5, FS5), 2.1, loop=False)
    put(b, ch * swell(2.1, 0.12, 1.6), hit, 0.16)
    for i, f in enumerate((D5, A5, FS5, D6, A5, FS6, D6, A6)):
        put(b, ping(f, 0.9), hit + 0.05 + i * 0.075, 0.30)
    return finish_shot(reverb(b, 1.5, 0.28, 5500), d, -12, fade_out=0.5)


@sound("nave_loop.ogg")
def nave_loop():
    """The nave sings: a small choir over the glasses, with a bell and a running figure on the panes (12 s)."""
    bar = 3.0
    d = bar * 4
    chords = [(D4, A4, D5, FS5), (B4 / 2, FS4, D5, FS5), (G4 / 2, G4, B4, D5), (A3, E4, A4, CS5)]
    b = np.zeros(n_of(d))
    for i, c in enumerate(chords):
        v = bar + 0.9
        put(b, voices(c, v, loop=False) * swell(v, 0.7, 0.9), i * bar, 0.30, True)
        for k, f in enumerate(c):
            put(b, rim(f * 2, v) * swell(v, 0.6, 0.9), i * bar, 0.14, True)
        put(b, toll(c[0], 2.2), i * bar, 0.28, True)
        fig = (0, 1, 2, 3, 2, 1, 3, 2, 1, 2, 3, 1)
        for k, n in enumerate(fig):
            put(b, ping(c[n] * (4 if k % 3 == 0 else 2), 0.6, 0.7), (i + k / 12) * bar + A.rng.uniform(0, 0.01), 0.20 + 0.06 * (k % 3 == 0), True)
    b = reverb(b, 1.6, 0.3, 5500, True)
    b = b / np.std(b) + 0.22 * sweep(white(d), wander(d, 0.5, 1200, 3800), "bp", 1.0)
    return finish_loop(b, -20, -3)


@sound("amen.wav")
def amen():
    """Two chords, the last panes fall, and the bell once more."""
    d = 2.4
    b = padded(d)
    put(b, voices((G4 / 2, D4, B4), 0.9, loop=False) * swell(0.9, 0.08, 0.5), 0.0, 0.22)
    put(b, voices((D4, A4, FS4), 1.7, loop=False) * swell(1.7, 0.25, 1.2), 0.5, 0.20)
    for k in range(12):
        put(b, ping(A.rng.choice([D6, E6, FS6, A6, A5, D5 * 4]), 0.5, 0.9), 0.05 + 0.10 * k + A.rng.uniform(0, 0.05), 0.26 * (1 - k / 16))
    put(b, toll(D4, 1.6), 0.55, 0.5)
    return finish_shot(reverb(b, 1.3, 0.28, 5000), d, -16, fade_out=0.5)


if __name__ == "__main__":
    build("rose_window")

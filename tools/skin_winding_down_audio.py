"""Sounds of the ICE skin "Winding Down": a music box. python tools/skin_winding_down_audio.py"""
from skin_audio import *
import audio_synth as A

D5, E5, F5, G5, A5, BB5, CS6, D6, E6, F6, G6, A6 = (587.33, 659.26, 698.46, 783.99, 880.0, 932.33, 1108.73, 1174.66,
                                                    1318.51, 1396.91, 1567.98, 1760.0)


def tine(f, d=1.3, hard=1.0):
    """One tooth of the comb: a nearly pure tone, a far higher one that dies at once, and the pluck."""
    x = modal([f, f * 2.0, f * 6.27, f * 11.2], [d, d * 0.4, 0.16, 0.05], [1.0, 0.13, 0.20 * hard, 0.10 * hard], d)
    k = filt(np.concatenate([white(0.006), np.zeros(4096)]), "hp", 3000, 1)[:n_of(0.006)]
    x[:len(k)] += k * 0.10 * hard
    return x


def click(f=1900, gain=1.0):
    """One tooth of the winding ratchet."""
    return gain * modal([f, f * 1.47, f * 2.3, 420], [0.03, 0.022, 0.015, 0.03], [1, 0.7, 0.5, 0.6], 0.05)


def ratchet(b, t0, t1, n, curve=1.0, gain=0.5):
    for i in range(n):
        at = t0 + (t1 - t0) * (i / (n - 1)) ** curve
        put(b, click(1750 + 260 * (i % 2) + A.rng.uniform(-60, 60)), at, gain * A.rng.uniform(0.7, 1.0))


def motor(d, hz):
    """The fly governor: a soft whirr with the beat of a gear in it (loops)."""
    t = tt(d)
    f = round(hz * d) / d
    w = filt(pink(d), "bp", 1700, 1.4) * (0.55 + 0.45 * np.sin(2 * np.pi * f * t))
    return w / np.std(w)


@sound("tune_loop.ogg")
def tune_loop():
    # eight bars of a little minor waltz, written for this skin
    beat = 0.30
    mel = [(0, D6), (2, A5), (3, F5), (4, G5), (5, A5), (6, BB5), (8, G5), (9, E5), (10, F5), (11, G5), (12, A5), (14, F5), (15, D5),
           (16, E5), (17, F5), (18, CS6), (20, A5), (21, CS6), (22, D6), (23, E6), (24, F6), (26, D6), (27, E6), (28, CS6), (29, A5),
           (30, D6), (33, A5), (34, F5), (36, BB5), (37, A5), (38, G5), (39, CS6), (41, E6), (42, D6), (45, D5), (46, A5)]
    low = [(0, 293.66), (3, 349.23), (6, 392.0), (9, 329.63), (12, 349.23), (15, 293.66), (18, 440.0), (21, 440.0), (24, 293.66),
           (27, 440.0), (30, 349.23), (33, 293.66), (36, 392.0), (39, 440.0), (42, 293.66), (45, 440.0)]
    b = np.zeros(n_of(48 * beat))
    for i, f in mel:
        put(b, tine(f, 1.5), i * beat + A.rng.uniform(0, 0.012), A.rng.uniform(0.75, 1.0), True)
    for i, f in low:
        put(b, tine(f, 1.9, 0.5), i * beat, 0.55, True)
    b = reverb(b, 0.7, 0.2, 5200, True)
    b += motor(len(b) / SR, 9.0) * 0.012
    return finish_loop(b, -21, -3)


@sound("floor_start.wav")
def floor_start():
    d = 0.5
    b = padded(d)
    ratchet(b, 0.0, 0.10, 4, 1.0, 0.5)
    for i, f in enumerate((D5, A5, D6)):
        put(b, tine(f, 0.5), 0.06 + i * 0.05, 0.6)
    put(b, sweep(white(0.3), ramp(0.3, 2500, 7000), "bp", 1.5) * bell_env(0.3, 0.3), 0.05, 0.15)
    return finish_shot(reverb(b, 0.4, 0.15), d, -17, fade_out=0.12)


@sound("floor_loop.ogg")
def floor_loop():
    """Tiles turning over, one after the other, on a whirring drum."""
    d = 3.0
    b = np.zeros(n_of(d))
    for i in range(48):
        at = i * d / 48 + A.rng.uniform(0, 0.012)
        put(b, modal([1500 + 300 * (i % 3), 2900, 4700], [0.05, 0.03, 0.02], [1, 0.6, 0.35], 0.07), at, A.rng.uniform(0.25, 0.6), True)
    for i, f in enumerate((D6, A6, F6, E6, A6, CS6 * 2)):
        put(b, tine(f * 2, 0.5, 0.4), i * 0.5 + 0.1, 0.12, True)
    b = b / np.std(b) + 0.55 * motor(d, 16.0) + 0.35 * sweep(white(d), wander(d, 1.0, 5000, 8000), "bp", 1.6)
    return finish_loop(b, -23, -4)


@sound("floor_end.wav")
def floor_end():
    d = 0.5
    b = padded(d)
    ratchet(b, 0.0, 0.32, 5, 0.7, 0.45)
    put(b, tine(D5, 0.45), 0.05, 0.5)
    put(b, tine(F5, 0.4), 0.17, 0.35)
    return finish_shot(reverb(b, 0.4, 0.15), d, -19, fade_out=0.15)


@sound("pirouette.wav")
def pirouette():
    d = 0.85
    b = padded(d)
    fc = np.concatenate([ramp(0.18, 900, 5200), ramp(0.5, 5200, 1300)])
    put(b, sweep(white(0.68), fc, "bp", 1.1) * bell_env(0.68, 0.2, 1.4) * (0.7 + 0.3 * np.sin(2 * np.pi * 11 * tt(0.68))), 0.0, 1.0)   # satin, turning
    for i, f in enumerate((A5, D6, F6, A6, D6 * 2, F6 * 2)):
        put(b, tine(f, 0.6), 0.02 + i * 0.042, 0.45 - i * 0.03)
    return finish_shot(reverb(b, 0.5, 0.2, 6000), d, -13, fade_out=0.2)


@sound("mirrors.wav")
def mirrors():
    d = 1.1
    b = padded(d)
    for i in range(5):                                                  # five panes swing open and latch
        at = 0.02 + i * 0.065
        put(b, click(1300 + i * 90), at, 0.7)
        put(b, modal([310 + 25 * i, 640, 1120], [0.16, 0.1, 0.07], [1, 0.5, 0.3], 0.2), at, 0.7)
        put(b, modal([2093 + 190 * i, 3400 + 210 * i, 5600], [0.7, 0.45, 0.25], [0.8, 0.5, 0.25], 0.75), at + 0.02, 0.35)
    put(b, tone(ramp(0.25, 130, 62)) * decay(0.25, 0.25), 0.0, 0.8)
    put(b, sweep(white(0.35), ramp(0.35, 600, 4200), "bp", 1.0) * bell_env(0.35, 0.5), 0.0, 0.5)
    return finish_shot(reverb(b, 0.6, 0.2, 6500), d, -13, fade_out=0.25)


@sound("disc.wav")
def disc():
    d = 1.5
    b = padded(d)
    put(b, modal([220, 447, 690, 1290], [0.9, 0.6, 0.4, 0.25], [1, 0.6, 0.45, 0.3], 1.0), 0.0, 0.8)           # a steel disc set down
    fc = np.concatenate([ramp(0.4, 500, 3800), ramp(0.5, 3800, 2200)])
    put(b, sweep(white(0.9), fc, "bp", 1.2) * bell_env(0.9, 0.3, 1.5), 0.02, 0.5)
    for i, f in enumerate((D5, F5, A5, CS6, D6, F6, E6, A6)):
        put(b, tine(f, 0.9), 0.12 + i * 0.085, 0.42)
    return finish_shot(reverb(b, 0.7, 0.2, 6000), d, -14, fade_out=0.3)


@variants("mirror_break", 2)
def mirror_break(i):
    d = 1.0
    b = padded(d)
    put(b, white(0.012) * decay(0.012, 0.01, 0.0003), 0.0, 0.9)
    put(b, modal([880, 1630, 2510, 4100, 6200], [0.3, 0.25, 0.2, 0.15, 0.1], [0.8, 1, 0.8, 0.5, 0.3], 0.35), 0.0, 0.6)
    put(b, crackle(0.8, 120, 2600, 9500, 0.045, density=decay(0.8, 0.9, 0.004)), 0.0, 0.8)
    for k in range(6):
        put(b, tine(A.rng.choice([D6, F6, A6, CS6, E6]) * (2 if k % 2 else 1), 0.4, 0.5), 0.08 + k * 0.07 + A.rng.uniform(0, 0.05), 0.22)
    return finish_shot(reverb(b, 0.5, 0.18, 7000), d, -13, fade_out=0.3)


@sound("wound_up.wav")
def wound_up():
    """The key is wound far too tight, holds for a breath, and lets go."""
    d = 2.3
    b = padded(d)
    ratchet(b, 0.0, 0.52, 17, 0.62, 0.75)
    put(b, filt(tone(ramp(0.55, 90, 210)) + 0.4 * tone(ramp(0.55, 181, 422)), "lp", 1200, 1) * np.linspace(0, 1, n_of(0.55)) ** 2, 0.0, 0.35)
    hit = 0.60
    put(b, modal([130, 262, 419, 838], [0.9, 0.6, 0.3, 0.2], [1, 0.7, 0.5, 0.3], 1.0), hit, 1.0)             # the spring goes
    put(b, drive(tone(ramp(0.6, 98, 44)) * decay(0.6, 0.55), 2.5), hit, 0.9)
    put(b, white(0.008) * decay(0.008, 0.006, 0.0003), hit, 0.5)
    seq = [D5, F5, A5, D6, F6, E6, D6, CS6, E6, G6, F6, A6, D6 * 2, A6, F6, CS6 * 2, D6 * 2]
    for i, f in enumerate(seq):
        put(b, tine(f, 0.9), hit + 0.02 + i * 0.066, 0.5)
    put(b, sweep(white(1.2), ramp(1.2, 6500, 1500), "bp", 1.0) * decay(1.2, 1.0, 0.01), hit, 0.35)
    return finish_shot(reverb(b, 0.9, 0.24, 5500), d, -12, fade_out=0.3)


@sound("wild_loop.ogg")
def wild_loop():
    """The same box, running away with itself."""
    beat = 0.105
    bars = [[D5, A5, D6, F6, D6, A5], [E5, BB5, E6, G6, E6, BB5], [E5, A5, CS6, G6, CS6, A5], [F5, A5, D6, A6, D6, A5],
            [G5, BB5, D6, G6, D6, BB5], [F5, A5, D6, F6, E6, D6], [E5, G5, CS6, E6, G6, E6], [D5, F5, A5, D6, CS6, A5]]
    b = np.zeros(n_of(48 * beat))
    for i, bar in enumerate(bars):
        put(b, tine(bar[0] / 2, 1.0, 0.4), i * 6 * beat, 0.7, True)
        for k, f in enumerate(bar):
            put(b, tine(f, 0.7), (i * 6 + k) * beat + A.rng.uniform(0, 0.008), A.rng.uniform(0.5, 0.8), True)
    b = reverb(b, 0.6, 0.2, 5500, True)
    d = len(b) / SR
    b = b / np.std(b) + 0.4 * motor(d, 22.0)
    return finish_loop(b, -20, -3)


@sound("run_down.wav")
def run_down():
    """Slower, lower, one more click, and nothing."""
    d = 1.9
    b = padded(d)
    at = 0.0
    for i, f in enumerate((D6, A5, F5, E5, D5, CS6 / 2)):
        put(b, tine(f * (1.0 - 0.012 * i), 0.9), at, 0.6)
        put(b, click(1600 - i * 120), at + 0.02, 0.22)
        at += 0.10 + 0.05 * i
    put(b, motor(0.9, 20.0) * np.linspace(1, 0, n_of(0.9)) ** 2, 0.0, 0.10)
    put(b, click(1000), 1.45, 0.6)
    return finish_shot(reverb(b, 0.6, 0.2, 5000), d, -16, fade_out=0.25)


if __name__ == "__main__":
    build("winding_down")

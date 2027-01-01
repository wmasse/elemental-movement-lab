"""Sounds of the WATER skin "Spring Tide": slow swells, glass chimes tuned to one scale, a low tide bell.
python tools/skin_spring_tide_audio.py"""
from skin_audio import *
import audio_synth as A

D = 146.83                                     # everything is tuned to D, lydian: bright and unhurried
SCALE = [1.0, 9 / 8, 5 / 4, 45 / 32, 3 / 2, 5 / 3, 15 / 8, 2.0]


def glass(f, t60, d=None):
    """A thin glass bowl, struck softly."""
    d = d or t60 * 1.2
    x = modal([f, f * 1.003, f * 2.76, f * 5.40], [t60, t60 * 0.9, t60 * 0.45, t60 * 0.2], [1.0, 0.6, 0.28, 0.10], d)
    return x * np.minimum(1, tt(d) / 0.004)


def swell(d, lo=250, hi=1300, rate=0.8):
    x = sweep(pink(d), wander(d, rate, lo, hi), "lp", 1.0)
    return x / np.std(x) * (0.6 + 0.5 * wander(d, 1.4))


def drops(buf, count, t0, t1, gain, lo=500, hi=1500, wrap=False):
    for _ in range(count):
        f = A.rng.uniform(lo, hi)
        put(buf, plip(f, f * A.rng.uniform(1.3, 1.8), A.rng.uniform(0.03, 0.07)), A.rng.uniform(t0, t1), gain * A.rng.uniform(0.4, 1.0), wrap)


def choir(d, f0, parts=(1.0, 1.5, 2.0)):
    """A rubbed glass hum."""
    out = np.zeros(n_of(d))
    for k, p in enumerate(parts):
        for det in (-0.0015, 0.0015):
            x = tone(np.full(n_of(d), f0 * p * (1 + det)))
            out += x[:len(out)] * (0.6 ** k)
    return out / np.std(out)


@sound("moon_cast.wav")
def moon_cast():
    """Swing: the stream leaves the hand, the moons light up along it, it takes hold."""
    d = 0.62
    b = padded(d)
    put(b, sweep(white(0.2), ramp(0.2, 500, 2400), "bp", 0.9) * bell_env(0.2, 0.55, 1.5), 0.0, 0.45)
    for i, k in enumerate((0, 2, 4, 7)):
        put(b, glass(D * 4 * SCALE[k], 0.30), 0.02 + 0.042 * i, 0.26 + 0.06 * i)
    hit = 0.185
    put(b, tone(ramp(0.24, 190, 82)) * decay(0.24, 0.2, 0.002), hit, 1.2)
    put(b, sweep(white(0.16), ramp(0.16, 2600, 500), "bp", 0.8) * decay(0.16, 0.13, 0.001), hit, 0.75)
    drops(b, 6, hit, d - 0.12, 0.2)
    return finish_shot(reverb(b, 0.5, 0.16, 5000), d, -15, fade_out=0.12)


@sound("crescent_cast.wav")
def crescent_cast():
    """Zip: one drawn blade of glass, and the pull."""
    d = 0.55
    b = padded(d)
    put(b, sweep(white(0.17), ramp(0.17, 700, 4200, 0.7), "bp", 1.6) * bell_env(0.17, 0.65, 1.6), 0.0, 0.7)
    put(b, glass(D * 6, 0.45), 0.05, 0.30)
    hit = 0.15
    put(b, tone(ramp(0.2, 230, 96)) * decay(0.2, 0.17, 0.001), hit, 1.2)
    put(b, sweep(white(0.14), ramp(0.14, 3000, 500), "bp", 0.8) * decay(0.14, 0.11, 0.001), hit, 0.9)
    put(b, glass(D * 9, 0.30), hit, 0.22)
    drops(b, 7, hit, d - 0.1, 0.2)
    return finish_shot(reverb(b, 0.4, 0.14, 5000), d, -15, fade_out=0.1)


@sound("swing_loop.ogg")
def swing_loop():
    """Swinging: a long swell and glass humming under load."""
    d = 4.0
    b = 0.8 * swell(d, 300, 1300)
    b = b + 0.30 * choir(d, D * 2) * (0.5 + 0.5 * wander(d, 1.0))
    b = b + 0.35 * choir(d, D, (1.0, 1.5)) * (0.6 + 0.4 * wander(d, 0.7))
    for i, k in enumerate((0, 4, 2, 6, 3, 7)):
        put(b, glass(D * 4 * SCALE[k], 0.5), i * d / 6 + A.rng.uniform(0, 0.2), 0.20, True)
    drops(b, 12, 0, d, 0.3, wrap=True)
    return finish_loop(b, -20)


@sound("zip_loop.ogg")
def zip_loop():
    """Zipping: rushing water, each crescent ringing as he goes through it."""
    d = 3.0
    b = 0.9 * swell(d, 700, 2800, 2.0)
    n = 18
    for i in range(n):
        put(b, sweep(white(0.09), ramp(0.09, 900, 2600), "bp", 1.5) * bell_env(0.09, 0.5, 1.5), i * d / n, 0.9, True)
        if i % 3 == 0:
            put(b, glass(D * 4 * SCALE[(0, 2, 4, 6, 4, 2)[i // 3]], 0.35), i * d / n, 0.28, True)
    put(b, choir(d, D, (1.0, 1.5)) * (0.5 + 0.5 * wander(d, 3.0)), 0.0, 0.22, True)
    drops(b, 22, 0, d, 0.35, 500, 1700, True)
    return finish_loop(b, -19)


@sound("let_go.wav")
def let_go():
    d = 0.42
    b = padded(d)
    put(b, sweep(white(0.2), ramp(0.2, 2200, 700), "bp", 0.9) * bell_env(0.2, 0.25, 1.5), 0.0, 0.6)
    for i, k in enumerate((7, 4, 2)):
        put(b, glass(D * 4 * SCALE[k], 0.22), 0.045 * i, 0.30 * 0.8 ** i)
    drops(b, 7, 0.02, 0.3, 0.3)
    return finish_shot(reverb(b, 0.4, 0.14, 5000), d, -17, fade_out=0.1)


@sound("moonrise.wav")
def moonrise():
    """Geyser: the sea stands up, and the moon rings as it clears the water."""
    d = 1.5
    b = padded(d)
    put(b, drive(tone(ramp(0.6, 118, 40)) * decay(0.6, 0.5, 0.002), 2.2), 0.0, 2.0)
    x = sweep(white(1.2), ramp(1.2, 700, 4200, 0.5), "lp", 0.9)
    put(b, x / np.std(x) * bell_env(1.2, 0.16, 1.5), 0.0, 0.75)
    put(b, white(0.012) * decay(0.012, 0.01, 0.0004), 0.0, 0.7)
    for i, k in enumerate((0, 2, 4, 7)):
        put(b, glass(D * 2 * SCALE[k], 1.0), 0.10 + 0.035 * i, 0.40)
    put(b, swell(0.9, 400, 2000) * bell_env(0.9, 0.35, 1.4), 0.5, 0.28)
    drops(b, 20, 0.3, 1.25, 0.28)
    return finish_shot(reverb(b, 0.8, 0.2, 4500), d, -12, fade_out=0.3)


@sound("still_water.wav")
def still_water():
    d = 1.1
    b = padded(d)
    put(b, swell(0.5, 300, 1200) * bell_env(0.5, 0.2, 1.5), 0.0, 0.35)
    put(b, plip(420, 800, 0.10), 0.02, 0.8)
    put(b, glass(D * 4, 0.9), 0.08, 0.34)
    put(b, glass(D * 6, 0.7), 0.20, 0.20)
    drops(b, 4, 0.1, 0.5, 0.3)
    return finish_shot(reverb(b, 0.9, 0.28, 5000), d, -17, fade_out=0.3)


@sound("lift.wav")
def lift():
    """The water throws him: launches, and the leap in the ultimate."""
    d = 0.7
    b = padded(d)
    put(b, tone(ramp(0.3, 88, 190)) * bell_env(0.3, 0.3, 1.3), 0.0, 1.2)
    x = sweep(white(0.5), ramp(0.5, 600, 3400), "bp", 0.8)
    put(b, x / np.std(x) * bell_env(0.5, 0.3, 1.5), 0.0, 0.55)
    put(b, glass(D * 4 * SCALE[4], 0.45), 0.06, 0.24)
    put(b, glass(D * 8, 0.40), 0.12, 0.18)
    drops(b, 9, 0.08, 0.5, 0.25)
    return finish_shot(reverb(b, 0.5, 0.15, 4500), d, -15, fade_out=0.15)


@sound("spring_tide.wav")
def spring_tide():
    """Ultimate (and the skins page): the sea draws back, the eight moons come out, it all rises."""
    d = 2.9
    b = padded(d)
    put(b, drive(tone(ramp(0.9, 92, 36)) * decay(0.9, 0.8, 0.004), 2.0), 0.0, 1.3)
    put(b, modal([D / 2, D, D * 1.19, D * 1.5, D * 2], [2.0, 1.7, 1.1, 0.9, 0.7], [1.0, 0.8, 0.45, 0.35, 0.25], 2.6), 0.0, 1.0)
    for i in range(8):
        put(b, glass(D * 2 * SCALE[i] * (2 if i > 4 else 1), 1.0), 0.16 + 0.11 * i, 0.20 + 0.035 * i)
    h = choir(2.3, D, (1.0, 1.5, 2.0, 2.8125))
    put(b, h * bell_env(2.3, 0.5, 1.3), 0.2, 0.42)
    x = sweep(white(2.4), ramp(2.4, 400, 3600, 0.8), "lp", 0.9)
    put(b, x / np.std(x) * bell_env(2.4, 0.42, 1.4), 0.1, 0.50)
    drops(b, 24, 0.5, 2.3, 0.22)
    return finish_shot(reverb(b, 1.1, 0.24, 4500), d, -11, fade_out=0.6)


@sound("tide_loop.ogg")
def tide_loop():
    """While the arms are out: the whole sea breathing, a low bell twice."""
    d = 6.0
    b = 0.9 * swell(d, 200, 1100, 0.5)
    b = b + 0.35 * choir(d, D / 2, (1.0, 2.0, 3.0)) * (0.6 + 0.4 * wander(d, 0.5))
    b = b + 0.18 * choir(d, D * 2, (1.0, 1.25)) * wander(d, 0.6)
    for at, k in ((0.3, 1.0), (3.3, 0.75)):
        put(b, modal([D, D * 2.01, D * 2.4, D * 3.0], [2.2, 1.4, 1.0, 0.8], [1.0, 0.5, 0.35, 0.25], 2.4), at, 0.8 * k, True)
    drops(b, 18, 0, d, 0.3, wrap=True)
    return finish_loop(b, -22)


@sound("arm_throw.wav")
def arm_throw():
    """An arm goes out with its moon: a heavy stroke through water, one glass note climbing."""
    d = 0.5
    b = padded(d)
    put(b, sweep(white(0.28), ramp(0.28, 350, 2600, 0.7), "bp", 0.9) * bell_env(0.28, 0.5, 1.5), 0.0, 0.9)
    put(b, tone(ramp(0.25, 85, 170)) * bell_env(0.25, 0.4, 1.3), 0.0, 1.0)
    put(b, glass(D * 4, 0.3), 0.05, 0.25)
    put(b, glass(D * 6, 0.3), 0.12, 0.22)
    drops(b, 5, 0.1, 0.35, 0.2)
    return finish_shot(reverb(b, 0.35, 0.13, 4500), d, -15, fade_out=0.1)


@sound("arm_latch.wav")
def arm_latch():
    """It grips: a deep wet thud, and the moon rings full."""
    d = 0.75
    b = padded(d)
    put(b, drive(tone(ramp(0.3, 150, 52)) * decay(0.3, 0.26, 0.001), 2.0), 0.0, 1.5)
    put(b, sweep(white(0.16), ramp(0.16, 2400, 350), "bp", 0.8) * decay(0.16, 0.13, 0.001), 0.0, 1.0)
    for i, k in enumerate((0, 4, 7)):
        put(b, glass(D * 2 * SCALE[k], 0.6), 0.008 * i, 0.34)
    drops(b, 7, 0.03, 0.45, 0.25)
    return finish_shot(reverb(b, 0.5, 0.16, 4500), d, -14, fade_out=0.15)


@sound("arm_haul.ogg")
def arm_haul():
    """The pull: a strong current, a tight low hum."""
    d = 2.5
    b = 0.9 * swell(d, 450, 2100, 2.0)
    b = b + 0.55 * choir(d, D / 2, (1.0, 2.0, 3.0)) * (0.7 + 0.3 * wander(d, 3.0))
    b = b + 0.14 * choir(d, D * 3, (1.0, 1.25)) * wander(d, 2.0)
    drops(b, 14, 0, d, 0.3, wrap=True)
    return finish_loop(b, -19)


@sound("arm_slam.wav")
def arm_slam():
    """All eight at once: the sea lands."""
    d = 1.2
    b = padded(d)
    put(b, drive(tone(ramp(0.6, 120, 34)) * decay(0.6, 0.5, 0.001), 2.4), 0.0, 2.0)
    x = sweep(white(1.0), ramp(1.0, 4200, 500, 0.6), "lp", 0.8)
    put(b, x / np.std(x) * decay(1.0, 0.6, 0.006), 0.0, 0.7)
    put(b, modal([D, D * 2.01, D * 2.4, D * 3.0], [0.9, 0.7, 0.5, 0.4], [1.0, 0.5, 0.35, 0.25], 1.0), 0.0, 0.6)
    drops(b, 16, 0.15, 0.95, 0.25)
    return finish_shot(reverb(b, 0.6, 0.16, 4000), d, -12, fade_out=0.25)


@sound("orbit.ogg")
def orbit():
    """Worn, moving: eight small moons going round, barely there."""
    d = 4.0
    b = 0.5 * swell(d, 500, 1600)
    b = b + 0.35 * choir(d, D * 2, (1.0, 1.5)) * (0.4 + 0.6 * wander(d, 0.8))
    for i, k in enumerate((0, 1, 2, 3, 4, 5, 6, 7)):
        put(b, glass(D * 8 * SCALE[k], 0.35), i * d / 8, 0.28, True)
    return finish_loop(b, -23)


build("spring_tide")

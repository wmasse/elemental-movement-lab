"""Sounds of the WATER skin "Last Light": iron, wet rope, surf on rock, a foghorn, a bell buoy.
python tools/skin_last_light_audio.py"""
from skin_audio import *
import audio_synth as A


def clink(lo, hi, t60, d=None):
    """One heavy link against another."""
    f = A.rng.uniform(lo, hi)
    d = d or t60 * 1.2
    return modal([f, f * 2.32, f * 3.87, f * 5.11], [t60, t60 * 0.7, t60 * 0.45, t60 * 0.3], [1.0, 0.7, 0.45, 0.25], d)


def surf(d, lo=300, hi=1700, rate=1.2):
    x = sweep(pink(d), wander(d, rate, lo, hi), "lp", 1.0)
    return x / np.std(x) * (0.55 + 0.6 * wander(d, 3.0))


def bubbles(buf, count, t0, t1, gain, lo=300, hi=1100, wrap=False):
    for _ in range(count):
        f = A.rng.uniform(lo, hi)
        put(buf, plip(f, f * A.rng.uniform(1.3, 1.9), A.rng.uniform(0.03, 0.08)), A.rng.uniform(t0, t1), gain * A.rng.uniform(0.4, 1.0), wrap)


def horn(d, f0, rough=0.5):
    """A foghorn: a reed as big as a door."""
    t = tt(d)
    f = f0 * (1.0 - 0.035 * np.exp(-t * 9.0))
    ph = 2 * np.pi * np.cumsum(f) / SR
    out = np.zeros(len(t))
    for det in (0.0, 0.013):
        out += sum(np.sin(ph * k * (1 + det * 0.2) + det * 50 * k) / k ** 0.85 for k in range(1, 16))
    out = np.tanh(out * 0.7) * (1.0 - rough * 0.18 * (1 + np.sin(2 * np.pi * 23 * t)))
    return filt(out, "lp", f0 * 9, 1) + 0.5 * filt(out, "bp", f0 * 4.2, 2.0)


@sound("anchor_throw.wav")
def anchor_throw():
    """Swing: the chain runs out, the anchor bites."""
    d = 0.62
    b = padded(d)
    put(b, sweep(white(0.2), ramp(0.2, 600, 2600), "bp", 1.0) * bell_env(0.2, 0.5, 1.5), 0.0, 0.30)
    at = 0.0
    step = 0.030
    while at < 0.17:                                                   # links over the thumb, faster and faster
        put(b, clink(900, 1700, 0.05), at, 0.30)
        at += step
        step *= 0.86
    hit = 0.185
    put(b, drive(tone(ramp(0.25, 150, 62)) * decay(0.25, 0.22), 2.0), hit, 1.5)
    put(b, clink(310, 330, 0.42), hit, 0.75)
    put(b, white(0.03) * decay(0.03, 0.025, 0.0003), hit, 0.5)
    put(b, surf(0.35, 900, 2600) * decay(0.35, 0.28, 0.004), hit + 0.005, 0.28)
    bubbles(b, 7, hit, d - 0.12, 0.16)
    return finish_shot(reverb(b, 0.4, 0.12, 4000), d, -15, fade_out=0.1)


@sound("kelp_throw.wav")
def kelp_throw():
    """Zip: a wet rope whips out and slaps home."""
    d = 0.55
    b = padded(d)
    put(b, sweep(white(0.16), ramp(0.16, 500, 3600, 0.7), "bp", 1.4) * bell_env(0.16, 0.6, 1.5), 0.0, 0.7)
    hit = 0.15
    put(b, sweep(white(0.14), ramp(0.14, 2200, 350), "bp", 0.8) * decay(0.14, 0.12, 0.001), hit, 1.1)
    put(b, tone(ramp(0.18, 210, 85)) * decay(0.18, 0.16), hit, 1.1)
    put(b, surf(0.35, 500, 1500) * decay(0.35, 0.3, 0.004), hit, 0.25)
    bubbles(b, 9, hit, d - 0.1, 0.22, 250, 800)
    return finish_shot(reverb(b, 0.3, 0.1, 4000), d, -15, fade_out=0.1)


@sound("chain_loop.ogg")
def chain_loop():
    """Swinging: the chain grinds under load, water runs off it."""
    d = 4.0
    b = 0.55 * surf(d, 250, 1100, 1.0)
    grind = filt(white(d), "bp", 520, 3.0) * wander(d, 14.0) ** 2
    b = b + 0.5 * grind / np.std(grind)
    groan = tone(np.full(n_of(d), 82.0) + 0 * tt(d)) * wander(d, 2.0) ** 2
    b = b + 0.45 * groan / np.std(groan)
    for i in range(11):
        put(b, clink(480, 1150, 0.16), (i + A.rng.uniform(-0.3, 0.3)) * d / 11 % d, A.rng.uniform(0.25, 0.7), True)
    bubbles(b, 14, 0, d, 0.35, wrap=True)
    return finish_loop(b, -20)


@sound("reel_loop.ogg")
def reel_loop():
    """Zipping: hand over hand on wet kelp, a rushing stream and a quick ratchet."""
    d = 3.0
    b = 0.8 * surf(d, 700, 2600, 2.0)
    n = 27
    for i in range(n):
        put(b, sweep(white(0.05), ramp(0.05, 1500, 500), "bp", 1.5) * decay(0.05, 0.045, 0.002), i * d / n, 1.1 if i % 3 == 0 else 0.6, True)
    put(b, tone(np.full(n_of(d), 110.0)) * (0.5 + 0.5 * wander(d, 5.0)), 0.0, 0.35, True)
    bubbles(b, 30, 0, d, 0.5, 350, 1400, True)
    return finish_loop(b, -19)


@sound("release.wav")
def release():
    d = 0.42
    b = padded(d)
    put(b, sweep(white(0.2), ramp(0.2, 2400, 700), "bp", 1.0) * bell_env(0.2, 0.25, 1.5), 0.0, 0.5)
    for i, at in enumerate((0.0, 0.045, 0.10, 0.17)):
        put(b, clink(700, 1500, 0.10), at, 0.5 * 0.75 ** i)
    bubbles(b, 7, 0.02, 0.3, 0.3, 400, 1300)
    return finish_shot(reverb(b, 0.35, 0.14, 4500), d, -17, fade_out=0.1)


@sound("breaker.wav")
def breaker():
    """Geyser: a sea breaks on a rock and falls back."""
    d = 1.5
    b = padded(d)
    put(b, white(0.012) * decay(0.012, 0.01, 0.0003), 0.0, 1.0)
    put(b, drive(tone(ramp(0.55, 125, 36)) * decay(0.55, 0.5), 2.6), 0.0, 2.3)
    put(b, rock_grain(160, 420, 0.16), 0.0, 1.0)
    put(b, rock_grain(220, 600, 0.12), 0.05, 0.6)
    x = sweep(white(1.3), ramp(1.3, 5200, 650, 0.6), "lp", 0.8)
    put(b, x / np.std(x) * decay(1.3, 0.95, 0.018), 0.01, 0.75)
    put(b, surf(1.1, 400, 2200) * bell_env(1.1, 0.35, 1.4), 0.35, 0.35)            # it comes down again
    bubbles(b, 26, 0.3, 1.25, 0.30, 300, 1400)
    return finish_shot(reverb(b, 0.7, 0.16, 3800), d, -12, fade_out=0.3)


@sound("pool.wav")
def pool():
    """Puddle: still water, and one far stroke of the bell."""
    d = 1.1
    b = padded(d)
    put(b, surf(0.5, 350, 1300) * bell_env(0.5, 0.2, 1.5), 0.0, 0.4)
    bubbles(b, 8, 0.0, 0.5, 0.5, 300, 900)
    put(b, modal([523.3, 1046.5 * 1.19, 1568, 2217], [0.9, 0.6, 0.4, 0.25], [0.6, 0.35, 0.22, 0.12], 1.0), 0.12, 0.45)
    return finish_shot(reverb(b, 0.8, 0.25, 4500), d, -17, fade_out=0.3)


@sound("foghorn.wav")
def foghorn():
    """Ultimate (and the skins page): the lamp catches, the horn answers, the sea lifts."""
    d = 2.6
    b = padded(d)
    put(b, clink(620, 640, 0.25), 0.0, 0.35)                                       # the switch
    put(b, drive(tone(ramp(0.6, 110, 34)) * decay(0.6, 0.6), 2.4), 0.05, 1.2)
    h = horn(2.0, 87.3)
    env = np.minimum(1, tt(2.0) / 0.06) * np.minimum(1, (2.0 - tt(2.0)) / 0.7) ** 1.5
    put(b, h / np.std(h) * env, 0.06, 0.85)
    h2 = horn(2.0, 130.8, 0.3)
    put(b, h2 / np.std(h2) * env, 0.06, 0.25)
    put(b, surf(2.2, 350, 2400) * bell_env(2.2, 0.3, 1.2), 0.1, 0.38)
    bubbles(b, 18, 0.2, 2.0, 0.3)
    return finish_shot(reverb(b, 1.4, 0.26, 2600), d, -11, fade_out=0.5)


@sound("bell_buoy_loop.ogg")
def bell_buoy_loop():
    d = 8.0
    b = 0.75 * surf(d, 220, 1300, 0.6) * (0.75 + 0.25 * np.sin(2 * np.pi * 0.25 * tt(d)))
    for at, g in ((0.4, 1.0), (1.3, 0.5), (3.1, 0.85), (5.0, 1.0), (5.7, 0.45), (7.1, 0.7)):      # a buoy never keeps time
        bell = modal([392, 784 * 1.2, 1176, 1630, 2110], [2.0, 1.3, 0.9, 0.6, 0.35], [0.8, 0.5, 0.35, 0.25, 0.12], 2.4)
        put(b, bell, at, 1.1 * g, True)
    low = tone(np.full(n_of(d), 55.0)) * (0.6 + 0.4 * wander(d, 0.8))
    b = b + 0.5 * low
    bubbles(b, 24, 0, d, 0.3, wrap=True)
    return finish_loop(b, -19)


@sound("clockwork.ogg")
def clockwork():
    """Always with him when he moves: the lamp's clockwork, and the sea inside the coat."""
    d = 6.0
    b = 0.8 * surf(d, 200, 700, 0.5)
    n = 24
    for i in range(n):
        put(b, clink(1900, 2100, 0.03) if i % 2 == 0 else clink(1450, 1550, 0.03), i * d / n, 0.55 if i % 2 == 0 else 0.35, True)
    return finish_loop(b, -22)


if __name__ == "__main__":
    build("last_light")

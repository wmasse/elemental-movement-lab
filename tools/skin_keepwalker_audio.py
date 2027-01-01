"""Sounds of the EARTH skin "Keepwalker": chains, dressed stone, a gate that means it, and a horn on the wall.
python tools/skin_keepwalker_audio.py"""
from skin_audio import *
import audio_synth as A

G2, D3, G3, B3, D4, G4 = 98.0, 146.83, 196.0, 246.94, 293.66, 392.0


def link(lo=1500, hi=3600, dur=0.05):
    """One chain link against the next: short, metallic, not pretty."""
    f = A.rng.uniform(lo, hi)
    x = modal([f, f * 1.47, f * 2.09, f * 2.83], [dur, dur * 0.8, dur * 0.6, dur * 0.4], [1, 0.8, 0.55, 0.3], dur * 1.6)
    return x + 0.5 * filt(white(dur * 1.6), "bp", f, 1.5) * decay(dur * 1.6, 0.012, 0.0004)


def clank(f=420.0, d=0.5, t60=0.35):
    """Iron bars stopped hard."""
    return modal([f, f * 1.34, f * 1.91, f * 2.76, f * 3.97, f * 5.4], [t60, t60 * 0.8, t60 * 0.65, t60 * 0.5, t60 * 0.3, t60 * 0.2],
                 [1, 0.8, 0.7, 0.45, 0.3, 0.2], d)


def block(size=1.0):
    """A dressed stone set down on another."""
    return rock_grain(190 / size, 620 / size, A.rng.uniform(0.04, 0.08) * size)


def boom(d=0.5, hi=98, lo=44, amount=2.4):
    return drive(tone(ramp(d, hi, lo)) * decay(d, d * 0.9), amount)


def knock(f):
    """Oak: hollow and short."""
    return modal([f, f * 2.2, f * 3.6], [0.12, 0.07, 0.04], [1, 0.45, 0.2], 0.2) + 0.25 * filt(white(0.2), "bp", 900, 1.0) * decay(0.2, 0.03, 0.0005)


def horn(d, f, attack=0.05, bright=1500.0):
    """A horn blown from the wall: brassy, opening as it swells."""
    t = tt(d)
    vib = 1 + 0.004 * np.sin(2 * np.pi * 5.2 * t) * np.minimum(t / 0.5, 1.0) - 0.03 * np.exp(-t * 30)
    ph = 2 * np.pi * np.cumsum(f * vib) / SR
    out = sum(np.sin(ph * k + 0.3 * k) / k ** 0.9 for k in range(1, 15))
    soft = filt(out, "lp", bright * 0.45, 1)
    hard = filt(out, "lp", bright, 1)
    k = np.minimum(t / (attack * 3), 1.0)
    x = soft * (1 - k) + hard * k
    return x / np.std(x) * np.minimum(t / attack, 1.0) * np.clip((d - t) / 0.18, 0, 1)


@variants("raise", 2)
def raise_(i):
    """Courses stacking up, tick tick tick, and the top one seated."""
    d = 0.85
    b = padded(d)
    rise = 0.42
    r = filt(pink(rise + 0.1), "lp", 300, 2) * bell_env(rise + 0.1, 0.75, 1.3)
    put(b, r / np.std(r), 0.0, 0.35)
    n = 9
    for k in range(n):
        at = rise * (k / n) ** 0.9
        put(b, block(1.25 - 0.5 * k / n), at, 0.45 + 0.35 * k / n)
        put(b, filt(white(0.05), "bp", 500 + 90 * k, 1.2) * decay(0.05, 0.03), at, 0.25)
    for k in range(7):
        put(b, link(), rise * A.rng.uniform(0.1, 1.0), 0.07)
    put(b, boom(0.3, 92, 50, 2.0), rise, 1.0)
    put(b, block(1.5), rise, 0.9)
    put(b, knock(A.rng.uniform(165, 190)), rise + 0.015, 0.5)
    put(b, link(1400, 2200, 0.09), rise + 0.07, 0.10)
    return finish_shot(reverb(b, 0.4, 0.13, 3000), d, -14, fade_out=0.08)


@sound("chain_run.wav")
def chain_run():
    """The windlass lets go."""
    d = 0.55
    b = padded(d)
    put(b, clank(520, 0.25, 0.12), 0.0, 0.4)
    at = 0.03
    gap = 0.045
    while at < 0.5:
        put(b, link(1300, 3000, 0.035), at, 0.4)
        at += gap
        gap = max(0.014, gap * 0.88)
    w = sweep(white(0.5), ramp(0.5, 1800, 320), "bp", 0.9) * bell_env(0.5, 0.3, 1.3)
    put(b, w / np.std(w), 0.0, 0.3)
    return finish_shot(b, d, -16, fade_out=0.08)


@sound("gate_fall.ogg")
def gate_fall():
    """Falling: wind through bars, the chain running out (loops)."""
    d = 3.0
    air = sweep(white(d), wander(d, 1.0, 500, 950), "bp", 1.0) * (0.7 + 0.3 * np.sin(2 * np.pi * 18 * tt(d)))
    chain = np.zeros(n_of(d))
    n = 90
    for k in range(n):
        put(chain, link(1300, 2900, 0.03), d * k / n + A.rng.uniform(0, 0.008), A.rng.uniform(0.5, 1.0), True)
    hum = filt(pink(d), "bp", 210, 1.2)
    return finish_loop(hum / np.std(hum) * 0.8 + air / np.std(air) + 0.38 * chain / np.std(chain))


@sound("portcullis.wav")
def portcullis():
    """The gate comes down: points into paving, iron ringing, the courtyard answering."""
    d = 1.6
    b = padded(d)
    put(b, white(0.006) * decay(0.006, 0.005, 0.0002), 0.0, 0.8)
    put(b, boom(0.6, 105, 42, 2.6), 0.0, 1.1)
    put(b, clank(310, 1.1, 0.75), 0.0, 0.42)
    put(b, clank(447, 0.9, 0.45), 0.008, 0.30)
    put(b, sweep(white(0.45), ramp(0.45, 1900, 220), "bp", 0.7) * decay(0.45, 0.3, 0.002), 0.0, 0.6)
    put(b, clank(330, 0.3, 0.16), 0.12, 0.22)                 # it jumps once
    put(b, boom(0.18, 80, 50, 1.6), 0.12, 0.35)
    for _ in range(20):
        at = A.rng.uniform(0.05, 1.0) ** 1.3
        put(b, block(A.rng.uniform(0.7, 1.3)), at, A.rng.uniform(0.10, 0.4) * (1.1 - at))
    for k in range(8):
        put(b, link(1400, 2800, 0.05), 0.2 + 0.07 * k + A.rng.uniform(0, 0.03), 0.10 * (1 - k / 9))
    return finish_shot(reverb(b, 0.7, 0.18, 2800), d, -12, fade_out=0.3)


@variants("knock", 2)
def knock_(i):
    """A blow on the wall that does not get through."""
    d = 0.4
    b = padded(d)
    put(b, filt(white(0.02), "hp", 1300, 2) * decay(0.02, 0.012, 0.0004), 0.0, 0.5)
    put(b, block(1.2), 0.0, 1.0)
    put(b, knock(A.rng.uniform(150, 180)), 0.004, 0.5)
    for _ in range(6):
        put(b, rock_grain(420, 1500, A.rng.uniform(0.015, 0.035)), A.rng.uniform(0.03, 0.28), A.rng.uniform(0.12, 0.3))
    return finish_shot(b, d, -17, fade_out=0.06)


@variants("breach", 2)
def breach(i):
    """Masonry coming down course by course."""
    d = 1.0
    b = padded(d)
    put(b, boom(0.22, 95, 50, 1.6), 0.0, 0.7)
    g = sweep(white(0.8), ramp(0.8, 1400, 420), "bp", 0.7) * decay(0.8, 0.55, 0.01)
    put(b, g / np.std(g), 0.0, 0.2)
    for _ in range(26):
        at = A.rng.uniform(0.0, 0.8) ** 1.25
        put(b, block(A.rng.uniform(0.7, 1.4)), at, A.rng.uniform(0.25, 0.7) * (1 - at * 0.75))
    put(b, knock(210), 0.12, 0.25)
    put(b, knock(160), 0.33, 0.22)
    return finish_shot(b, d, -15, fade_out=0.12)


@sound("horn.wav")
def horn_call():
    """The ultimate: bars fly up, the horn sounds from the wall, and the whole castle takes its first step."""
    d = 2.2
    b = padded(d)
    for k in range(9):
        put(b, link(1300 + 120 * k, 2200 + 150 * k, 0.035), 0.03 * k, 0.16 + 0.02 * k)
    hit = 0.30
    put(b, clank(360, 0.5, 0.3), hit, 0.35)
    put(b, boom(0.6, 98, 42, 2.5), hit, 1.1)
    put(b, white(0.008) * decay(0.008, 0.006, 0.0003), hit, 0.5)
    put(b, horn(0.34, G3, 0.03, 1700), hit, 0.28)
    put(b, horn(0.34, D3, 0.03, 1300), hit, 0.16)
    put(b, horn(1.35, D4, 0.05, 2000), hit + 0.32, 0.28)
    put(b, horn(1.35, G3, 0.06, 1500), hit + 0.32, 0.20)
    put(b, horn(1.35, G2, 0.08, 900), hit + 0.32, 0.20)
    r = filt(pink(1.5), "lp", 260, 2) * decay(1.5, 1.3, 0.02)
    put(b, r / np.std(r), hit, 0.28)
    put(b, boom(0.35, 80, 44, 1.8), hit + 0.62, 0.55)          # the second foot
    for _ in range(14):
        put(b, block(A.rng.uniform(0.8, 1.4)), hit + A.rng.uniform(0.02, 1.1) ** 1.3, A.rng.uniform(0.1, 0.35))
    return finish_shot(reverb(b, 0.9, 0.24, 4000), d, -12, fade_out=0.3)


@sound("march.ogg")
def march():
    """A castle on the march: two great feet, chains swinging, stones being laid under them (loops)."""
    d = 6.0
    t = tt(d)
    roll = filt(pink(d), "bp", 170, 0.8) * (0.7 + 0.3 * wander(d, 1.0))
    feet = np.zeros(n_of(d))
    laid = np.zeros(n_of(d))
    for k in range(16):                     # 160 steps a minute
        at = k * d / 16
        put(feet, boom(0.3, 120 if k % 2 == 0 else 104, 62, 1.8), at, 1.0, True)
        put(feet, block(1.4), at + 0.01, 0.8, True)
        for q in range(3):
            put(laid, block(A.rng.uniform(0.6, 1.0)), at + 0.11 + 0.08 * q + A.rng.uniform(0, 0.02), A.rng.uniform(0.3, 0.8), True)
        for q in range(5):
            put(laid, link(1300, 2900, 0.04), at + 0.16 + 0.03 * q + A.rng.uniform(0, 0.02), 0.16, True)
    return finish_loop(roll / np.std(roll) * 0.7 + 0.9 * feet / np.std(feet) + 0.7 * laid / np.std(laid))


@sound("gates_shut.wav")
def gates_shut():
    d = 1.1
    b = padded(d)
    for k in range(7):
        put(b, link(1300, 2500, 0.04), 0.035 * k, 0.16)
    put(b, boom(0.35, 88, 46, 1.9), 0.26, 0.9)
    put(b, knock(120), 0.26, 0.7)
    put(b, clank(330, 0.6, 0.35), 0.27, 0.22)
    put(b, knock(150), 0.40, 0.22)
    return finish_shot(reverb(b, 0.6, 0.18, 2600), d, -15, fade_out=0.25)


@sound("harness.ogg")
def harness():
    """What he carries: keys, chains, slabs shifting (loops, under his steps)."""
    d = 3.2
    b = np.zeros(n_of(d))
    for k in range(8):
        at = k * d / 8
        for q in range(4):
            put(b, link(1700, 3900, 0.04), at + A.rng.uniform(0, 0.16), A.rng.uniform(0.15, 0.45), True)
        put(b, block(0.9), at + 0.02, 0.45, True)
        put(b, knock(A.rng.uniform(210, 250)), at + 0.06, 0.22, True)
    return finish_loop(b, -22)


if __name__ == "__main__":
    build("keepwalker")

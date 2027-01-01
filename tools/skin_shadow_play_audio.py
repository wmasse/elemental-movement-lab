"""Sounds of the FIRE skin "Shadow Play": a hand drum, wooden clappers, stiff hide flapping in a fire, and
a full house that gasps.   python tools/skin_shadow_play_audio.py"""
from skin_audio import *
import audio_synth as A

E2, B2, E3, G3, A3, B3, D4, E4 = 82.41, 123.47, 164.81, 196.0, 220.0, 246.94, 293.66, 329.63


def drum(f=92.0, d=0.6, slap=0.5):
    """A hand drum: the skin bends down, and the palm is heard on it."""
    b = np.zeros(n_of(d))
    put(b, drive(tone(ramp(d, f * 1.55, f, 0.35)) * decay(d, d * 0.8), 1.8), 0.0, 1.5)
    put(b, modal([f * 1.59, f * 2.14, f * 2.65, f * 3.16], [0.30, 0.22, 0.16, 0.12], [0.5, 0.4, 0.25, 0.2], d), 0.0, 0.6)
    put(b, filt(white(0.05), "bp", 1900, 0.9) * decay(0.05, 0.035, 0.0006), 0.0, slap)
    return b


def clack(f=1150.0, d=0.12):
    """Two pieces of hard wood."""
    b = np.zeros(n_of(d))
    put(b, modal([f, f * 1.52, f * 2.31, f * 3.4], [0.055, 0.04, 0.03, 0.02], [1.0, 0.7, 0.5, 0.3], d), 0.0, 1.0)
    put(b, filt(white(0.006), "hp", 2500, 0.7) * decay(0.006, 0.004, 0.0002), 0.0, 0.8)
    return b


def wrapped(x, parts, d):
    """Lay short sounds into a loop so that their tails run over its end."""
    for s, at, g in parts:
        i = int(at * A.SR) if hasattr(A, "SR") else int(at * n_of(1.0))
        idx = (i + np.arange(len(s))) % len(x)
        x[idx] += s * g
    return x


def flapping(d, rate, cut=1500, grit=0.3):
    """Stiff hide in a hot wind: every flap a small dry slap (loops)."""
    n = round(rate * d)
    x = np.zeros(n_of(d))
    parts = []
    for k in range(n):
        at = (k + A.rng.uniform(-0.18, 0.18)) * d / n
        ln = A.rng.uniform(0.05, 0.09)
        s = filt(white(ln), "bp", cut * A.rng.uniform(0.7, 1.35), 1.1) * decay(ln, ln * 0.6, 0.004)
        parts.append((s / np.std(s), at % d, A.rng.uniform(0.35, 1.0)))
    wrapped(x, parts, d)
    return x / np.std(x)


def fire(d, cut, low=70.0):
    """The lamp behind it all, grown large: soft dark burning with crackle (loops)."""
    body = sweep(pink(d), wander(d, 2.0, cut * 0.6, cut * 1.3), "lp", 1.0)
    body = body / np.std(body) * (0.65 + 0.5 * wander(d, 6.0))
    f = round(low * d) / d
    body += 0.5 * np.sin(2 * np.pi * f * tt(d)) * (0.5 + 0.5 * wander(d, 8.0))
    parts = []
    for k in range(int(14 * d)):
        s = filt(white(0.008), "bp", A.rng.uniform(2200, 5200), 1.5) * decay(0.008, 0.005, 0.0002)
        parts.append((s / np.std(s), A.rng.uniform(0, d), A.rng.uniform(0.1, 0.8)))
    return wrapped(body, parts, d)


def crowd(d, bright=900.0):
    """Many people a little way off (loops): a murmur of vowels."""
    t = tt(d)
    out = np.zeros(len(t))
    for k in range(26):
        f0 = A.rng.uniform(105, 250)
        f = round(f0 * d) / d
        wob = wander(d, A.rng.uniform(1.0, 2.2))
        ph = A.rng.uniform(0, 6.28)
        v = sum(np.sin(2 * np.pi * f * h * t + ph * h + 2.5 * wob) / h ** 0.9 for h in range(1, 9))
        v = filt(v, "bp", A.rng.choice([480.0, 620.0, 780.0, bright]), 2.5)
        out += v / np.std(v) * np.maximum(wander(d, A.rng.uniform(2.5, 5.0)) - 0.35, 0) * A.rng.uniform(0.5, 1.0)
    return out / np.std(out)


def gasp(d=0.7):
    """A whole house breathes in."""
    x = sweep(white(d), ramp(d, 700, 2600, 0.8), "bp", 1.3) * bell_env(d, 0.6, 1.4)
    y = sweep(pink(d), ramp(d, 420, 950), "bp", 2.0) * bell_env(d, 0.55, 1.5)
    return x / np.std(x) * 0.6 + y / np.std(y) * 0.5


def even(x, hard=1.5):
    """Round the tops of the strokes off, so that a loop with drums in it is as loud as one without."""
    x = x / np.std(x)
    return np.tanh(x / hard) * hard


@sound("jet_start.wav")
def jet_start():
    d = 0.6
    b = padded(d)
    put(b, clack(980), 0.0, 0.7)
    put(b, drum(96, 0.5, 0.7), 0.045, 1.2)
    x = fire(0.5, 1300)
    put(b, x / np.std(x) * decay(0.5, 0.5, 0.008), 0.05, 0.55)
    put(b, sweep(white(0.3), ramp(0.3, 4800, 800), "bp", 0.9) * decay(0.3, 0.28, 0.003), 0.05, 0.9)
    return finish_shot(b, d, -13, fade_out=0.1)


@sound("jet_loop.ogg")
def jet_loop():
    d = 4.0
    return finish_loop(even(fire(d, 950, 82.0) + 0.42 * flapping(d, 13, 1300)), -20)


@sound("hover_loop.ogg")
def hover_loop():
    d = 4.0
    x = 0.8 * fire(d, 620, 62.0) + 0.50 * flapping(d, 8, 900)
    parts = [(drum(118, 0.22, 0.3), k * 0.25 + (0.02 if k % 2 else 0.0), 0.9 if k % 4 == 0 else 0.45) for k in range(16)]
    return finish_loop(even(wrapped(x, parts, d), 1.1), -20)


@sound("drum_roll.wav")
def drum_roll():
    """Afterburner: a roll that runs into one big stroke."""
    d = 1.2
    b = padded(d)
    at = 0.0
    for k in range(6):
        put(b, drum(104 + 7 * k, 0.16, 0.8), at, 0.35 + 0.10 * k)
        at += 0.030 - 0.002 * k
    put(b, drum(70, 0.8, 0.8), at, 1.5)
    put(b, clack(860), at, 0.8)
    x = fire(0.95, 1700, 65.0)
    put(b, x / np.std(x) * decay(0.95, 0.9, 0.006), at, 0.6)
    put(b, sweep(white(0.8), ramp(0.8, 900, 5200, 0.6), "bp", 1.1) * decay(0.8, 0.7, 0.01), at, 0.8)
    return finish_shot(reverb(b, 0.5, 0.14, 4000), d, -12, fade_out=0.25)


@sound("burn_loop.ogg")
def burn_loop():
    d = 3.0
    x = fire(d, 1700, 90.0) + 0.55 * flapping(d, 20, 1900)
    parts = [(drum(100, 0.18, 0.5), k * 0.125, 1.0 if k % 4 == 0 else 0.5) for k in range(24)]
    return finish_loop(even(wrapped(x, parts, d), 1.2), -18.5)


@sound("sun_slam.wav")
def sun_slam():
    """The blast: the clappers, the big drum, and the sun rattles on its stick."""
    d = 1.3
    b = padded(d)
    put(b, clack(740, 0.15), 0.0, 1.2)
    put(b, drum(58, 1.0, 1.0), 0.006, 1.9)
    x = fire(1.1, 1500, 60.0)
    put(b, x / np.std(x) * decay(1.1, 0.9, 0.006), 0.01, 0.65)
    put(b, sweep(white(0.7), ramp(0.7, 5600, 700), "bp", 0.9) * decay(0.7, 0.55, 0.003), 0.008, 1.0)
    for k in range(9):
        put(b, clack(1300 + 60 * (k % 3), 0.08), 0.12 + 0.052 * k + 0.002 * k * k, 0.38 * (1 - k / 10))
    return finish_shot(reverb(b, 0.6, 0.16, 3800), d, -11, fade_out=0.3)


@sound("curtain_up.wav")
def curtain_up():
    """The ultimate: three knocks on the boards, the house gasps, and the bird goes up."""
    d = 2.1
    b = padded(d)
    for k, at in enumerate((0.0, 0.11, 0.22)):
        put(b, clack(620, 0.16), at, 0.8 + 0.15 * k)
        put(b, drum(84, 0.2, 0.3), at, 0.6)
    hit = 0.36
    put(b, gasp(0.34), 0.06, 0.16)
    put(b, drum(52, 1.2, 1.0), hit, 2.0)
    put(b, clack(700, 0.15), hit, 0.9)
    x = fire(1.6, 1500, 82.4)
    put(b, x / np.std(x) * decay(1.6, 1.4, 0.006), hit, 0.6)
    put(b, sweep(white(1.2), ramp(1.2, 700, 4800, 0.7), "bp", 1.0) * decay(1.2, 1.0, 0.01), hit, 0.75)
    put(b, chord(1.6, [E2, E3, B3, E4], 1500, 0.04) * decay(1.6, 1.5, 0.03), hit, 0.45)
    for k in range(5):                                                          # wing beats of hide
        s = filt(white(0.16), "bp", 620, 0.9) * bell_env(0.16, 0.3, 1.2)
        put(b, s / np.std(s), hit + 0.22 + 0.24 * k, 0.55 - 0.08 * k)
    return finish_shot(reverb(b, 0.9, 0.2, 4000), d, -11, fade_out=0.35)


@sound("full_house.ogg")
def full_house():
    d = 6.0
    x = 0.55 * crowd(d) + 0.75 * fire(d, 800, 82.4) + 0.35 * flapping(d, 5, 620)
    parts = []
    for bar in range(4):
        for at, g, f in ((0.0, 1.5, 66), (0.375, 0.7, 104), (0.75, 1.1, 82), (1.125, 0.7, 104), (1.3125, 0.55, 118)):
            parts.append((drum(f, 0.4, 0.5), bar * 1.5 + at, g))
    return finish_loop(even(wrapped(x, parts, d), 1.2), -18.5)


@sound("held_breath.wav")
def held_breath():
    """The top of the climb: everybody holds it, one clapper."""
    d = 1.4
    b = padded(d)
    put(b, gasp(0.9), 0.0, 0.30)
    put(b, clack(1050, 0.14), 0.0, 0.7)
    put(b, modal([E4 * 2, B3 * 4.01, E4 * 4.97], [1.2, 0.8, 0.5], [0.5, 0.3, 0.2], 1.3), 0.05, 0.35)
    put(b, clack(1050, 0.14), 0.62, 0.35)
    return finish_shot(reverb(b, 1.0, 0.3, 5000), d, -18, fade_out=0.5)


@sound("swoop.wav")
def swoop():
    d = 1.4
    b = padded(d)
    at = 0.0
    for k in range(11):                                                         # a roll that gets faster
        put(b, drum(88 + 4 * k, 0.16, 0.7), at, 0.45 + 0.05 * k)
        at += 0.125 - 0.0085 * k
    x = fire(1.3, 1700, 65.0)
    put(b, x / np.std(x) * bell_env(1.3, 0.4, 1.0), 0.0, 0.6)
    put(b, sweep(white(1.2), ramp(1.2, 5200, 600), "bp", 1.0) * bell_env(1.2, 0.25, 1.2), 0.0, 1.0)
    return finish_shot(reverb(b, 0.6, 0.15, 4000), d, -12, fade_out=0.3)


@sound("clatter.ogg")
def clatter():
    """Moving: the plates knock against each other, quietly."""
    d = 6.0
    x = 0.45 * flapping(d, 7, 800)
    parts = []
    for k in range(40):
        parts.append((clack(A.rng.uniform(900, 1700), 0.08), (k + A.rng.uniform(-0.3, 0.3)) * d / 40 % d, A.rng.uniform(0.3, 1.2)))
    return finish_loop(even(wrapped(x, parts, d), 0.9), -23)


if __name__ == "__main__":
    build("shadow_play")

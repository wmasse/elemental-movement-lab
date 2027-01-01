"""Sounds of the EARTH skin "Stonebake": crusts that crackle, an iron oven door, a rolling pin and a shop bell.
python tools/skin_stonebake_audio.py"""
from skin_audio import *
import audio_synth as A


def boom(d=0.5, hi=98, lo=44, amount=2.4):
    return drive(tone(ramp(d, hi, lo)) * decay(d, d * 0.9), amount)


def crust(size=1.0):
    """A crust giving way: dry, in a few quick snaps."""
    d = 0.07 * size
    x = np.zeros(n_of(d + 0.05))
    for _ in range(int(3 + 3 * size)):
        g = A.rng.uniform(0.003, 0.010)
        put(x, filt(white(g * 2), "bp", A.rng.uniform(1500, 4200) / size, 1.4) * decay(g * 2, g, 0.0002), A.rng.uniform(0, d), A.rng.uniform(0.4, 1.0))
    return x


def loaf(f):
    """Knuckles on the bottom of a loaf: hollow, soft, short."""
    return modal([f, f * 1.72, f * 2.6], [0.14, 0.07, 0.04], [1, 0.4, 0.18], 0.24) + 0.2 * filt(white(0.24), "bp", 650, 1.0) * decay(0.24, 0.03, 0.001)


def dough(d=0.2, f=130.0):
    """Dough slapped on a board."""
    x = filt(white(d), "lp", 620, 1.5) * decay(d, d * 0.35, 0.002)
    return x / np.std(x) * 0.5 + 1.2 * tone(ramp(d, f * 1.5, f)) * decay(d, d * 0.6, 0.002)


def iron(f=250.0, d=0.8, t60=0.5):
    """A cast plate: low, thick, soon over."""
    return modal([f, f * 1.58, f * 2.24, f * 2.92, f * 4.1], [t60, t60 * 0.7, t60 * 0.5, t60 * 0.35, t60 * 0.2], [1, 0.75, 0.5, 0.35, 0.2], d)


def wood(f=200.0):
    return modal([f, f * 2.3, f * 3.7], [0.11, 0.06, 0.03], [1, 0.4, 0.2], 0.18) + 0.2 * filt(white(0.18), "bp", 1100, 1.0) * decay(0.18, 0.02, 0.0005)


def bell(f, d, bright=1.0):
    """The bell on the counter, struck once."""
    return modal([f, f * 2.0, f * 2.76, f * 4.07, f * 5.43], [d * 0.9, d * 0.6, d * 0.45, d * 0.25, d * 0.14],
                 [1, 0.45 * bright, 0.40 * bright, 0.22 * bright, 0.12 * bright], d)


def breath(d, lo=250, hi=900, peak=0.3):
    """The heat let out of an oven."""
    x = sweep(pink(d), ramp(d, lo, hi), "bp", 0.8) * bell_env(d, peak, 1.5)
    return x / np.std(x)


@variants("prove", 2)
def prove(i):
    """Dough swelling up fast, loaf upon loaf, and the crust singing as it sets."""
    d = 0.85
    b = padded(d)
    rise = 0.40
    put(b, breath(rise + 0.15, 180, 620, 0.7), 0.0, 0.30)
    for k in range(4):
        at = 0.02 + rise * k / 4
        put(b, dough(0.16, 105 + 16 * k), at, 0.75 + 0.1 * k)
        put(b, loaf(165 + 22 * k), at + 0.05, 0.35)
    put(b, boom(0.3, 92, 50, 2.0), rise, 1.0)
    put(b, loaf(A.rng.uniform(150, 170)), rise, 0.8)
    for _ in range(16):
        put(b, crust(A.rng.uniform(0.6, 1.2)), rise + A.rng.uniform(0.0, 0.36), A.rng.uniform(0.12, 0.4))
    return finish_shot(reverb(b, 0.35, 0.10, 3000), d, -14, fade_out=0.08)


@sound("peel_swing.wav")
def peel_swing():
    """The peel comes off its hooks and round."""
    d = 0.55
    b = padded(d)
    put(b, wood(310), 0.0, 0.5)
    put(b, wood(240), 0.05, 0.4)
    w = sweep(white(0.48), ramp(0.48, 420, 1500), "bp", 0.9) * bell_env(0.48, 0.55, 2.0)
    put(b, w / np.std(w), 0.04, 0.45)
    w = filt(pink(0.4), "lp", 260, 2) * bell_env(0.4, 0.6, 1.5)
    put(b, w / np.std(w), 0.08, 0.3)
    return finish_shot(b, d, -16, fade_out=0.08)


@sound("drop.ogg")
def drop():
    """Falling: a big soft weight in the air, flour hissing off it (loops)."""
    d = 3.0
    air = sweep(white(d), wander(d, 1.0, 380, 760), "bp", 0.9) * (0.8 + 0.2 * np.sin(2 * np.pi * 7 * tt(d)))
    hum = filt(pink(d), "bp", 150, 1.2)
    hiss = filt(white(d), "bp", 3600, 0.8) * wander(d, 4.0, 0.2, 1.0)
    return finish_loop(hum / np.std(hum) * 0.9 + air / np.std(air) + 0.16 * hiss / np.std(hiss))


@sound("oven_door.wav")
def oven_door():
    """The slam: a sack's weight of flour, the iron door, and crumbs coming down."""
    d = 1.5
    b = padded(d)
    put(b, white(0.006) * decay(0.006, 0.005, 0.0002), 0.0, 0.6)
    put(b, boom(0.6, 105, 42, 2.6), 0.0, 1.15)
    put(b, dough(0.3, 95), 0.0, 0.8)
    put(b, iron(228, 1.1, 0.60), 0.0, 0.55)
    put(b, iron(341, 0.6, 0.30), 0.006, 0.30)
    puff = sweep(white(0.7), ramp(0.7, 1500, 320), "bp", 0.7) * decay(0.7, 0.45, 0.006)
    put(b, puff, 0.0, 0.6)
    put(b, iron(236, 0.4, 0.22), 0.15, 0.30)                  # the latch jumps and falls home
    put(b, wood(420), 0.17, 0.25)
    for _ in range(22):
        at = A.rng.uniform(0.06, 0.95) ** 1.3
        put(b, crust(A.rng.uniform(0.7, 1.5)), at, A.rng.uniform(0.10, 0.45) * (1.1 - at))
    for k in range(5):
        put(b, loaf(A.rng.uniform(170, 290)), 0.30 + 0.13 * k + A.rng.uniform(0, 0.04), 0.28 * (1 - k / 7))
    return finish_shot(reverb(b, 0.6, 0.15, 2600), d, -12, fade_out=0.3)


@variants("tap", 2)
def tap(i):
    """A knock on a loaf that is done."""
    d = 0.4
    b = padded(d)
    put(b, loaf(A.rng.uniform(175, 215)), 0.0, 1.0)
    put(b, crust(1.3), 0.0, 0.7)
    for _ in range(5):
        put(b, crust(A.rng.uniform(0.5, 0.9)), A.rng.uniform(0.04, 0.26), A.rng.uniform(0.15, 0.4))
    return finish_shot(b, d, -17, fade_out=0.06)


@variants("crumbs", 2)
def crumbs(i):
    """Loaves tumbling and breaking."""
    d = 1.0
    b = padded(d)
    put(b, boom(0.22, 95, 50, 1.6), 0.0, 0.6)
    for k in range(6):
        at = 0.02 + 0.11 * k + A.rng.uniform(0, 0.05)
        put(b, loaf(A.rng.uniform(130, 260)), at, 0.7 * (1 - at * 0.7))
    for _ in range(30):
        at = A.rng.uniform(0.0, 0.8) ** 1.2
        put(b, crust(A.rng.uniform(0.7, 1.7)), at, A.rng.uniform(0.25, 0.8) * (1 - at * 0.8))
    return finish_shot(b, d, -15, fade_out=0.12)


@sound("service_bell.wav")
def service_bell():
    """The ultimate: the shop bell twice, the door flung wide, the fire taking a breath, and the dough lands."""
    d = 2.2
    b = padded(d)
    put(b, bell(1046.5, 0.9), 0.0, 0.16)
    put(b, bell(1046.5, 1.3), 0.15, 0.20)
    hit = 0.34
    put(b, iron(236, 0.9, 0.5), hit, 0.42)
    put(b, boom(0.7, 98, 40, 2.6), hit, 1.15)
    put(b, white(0.008) * decay(0.008, 0.006, 0.0003), hit, 0.4)
    put(b, breath(1.2, 220, 800, 0.22), hit, 0.38)
    for k, f in enumerate([196.0, 246.94, 293.66, 392.0]):    # a warm chord rising with the dough
        m = modal([f, f * 2, f * 3], [1.2, 0.7, 0.4], [1, 0.4, 0.15], 1.5)
        put(b, m * np.minimum(tt(1.5) / 0.05, 1.0), hit + 0.10 + 0.09 * k, 0.15)
    put(b, dough(0.4, 78), hit + 0.50, 0.9)
    put(b, boom(0.4, 80, 42, 1.8), hit + 0.50, 0.6)
    for _ in range(18):
        put(b, crust(A.rng.uniform(0.6, 1.3)), hit + A.rng.uniform(0.3, 1.5), A.rng.uniform(0.08, 0.25))
    return finish_shot(reverb(b, 0.8, 0.2, 4200), d, -12, fade_out=0.3)


@sound("rolling.ogg")
def rolling():
    """The pin on the board, dough folding under, crust singing behind (loops)."""
    d = 6.0
    t = tt(d)
    roll = filt(pink(d), "bp", 120, 0.9) * (0.75 + 0.25 * np.sin(2 * np.pi * 4.0 * t))
    grain = filt(pink(d), "bp", 420, 0.8) * (0.55 + 0.45 * np.sin(2 * np.pi * 4.0 * t + 1.0)) ** 2
    beats = np.zeros(n_of(d))
    crisp = np.zeros(n_of(d))
    for k in range(12):
        at = k * d / 12
        put(beats, dough(0.3, 78 if k % 2 == 0 else 92), at, 1.0, True)
        put(beats, wood(150 if k % 2 == 0 else 176), at + 0.25, 0.35, True)
    for _ in range(110):
        put(crisp, crust(A.rng.uniform(0.5, 1.1)), A.rng.uniform(0, d), A.rng.uniform(0.2, 1.0), True)
    return finish_loop(roll / np.std(roll) * 0.9 + 0.5 * grain / np.std(grain) + 0.75 * beats / np.std(beats) + 0.30 * crisp / np.std(crisp))


@sound("out_of_the_oven.wav")
def out_of_the_oven():
    """The door shut, one last ring."""
    d = 1.1
    b = padded(d)
    put(b, breath(0.3, 700, 250, 0.4), 0.0, 0.25)
    put(b, boom(0.35, 88, 46, 1.9), 0.22, 0.9)
    put(b, iron(240, 0.6, 0.35), 0.22, 0.40)
    put(b, wood(400), 0.30, 0.2)
    put(b, bell(1046.5, 0.7, 0.7), 0.36, 0.13)
    return finish_shot(reverb(b, 0.6, 0.18, 3200), d, -15, fade_out=0.25)


@sound("hearth.ogg")
def hearth():
    """What he carries: a fire that ticks, spoons, a pin on its pegs (loops, under his steps)."""
    d = 3.2
    fire = filt(pink(d), "bp", 300, 0.7) * wander(d, 3.0, 0.5, 1.0)
    b = np.zeros(n_of(d))
    for k in range(8):
        at = k * d / 8
        put(b, wood(A.rng.uniform(300, 380)), at + 0.02, 0.35, True)
        put(b, wood(A.rng.uniform(520, 640)), at + 0.07 + A.rng.uniform(0, 0.03), 0.22, True)
        put(b, loaf(180), at, 0.3, True)
    for _ in range(36):
        put(b, crust(A.rng.uniform(0.4, 0.8)), A.rng.uniform(0, d), A.rng.uniform(0.1, 0.5), True)
    return finish_loop(b / np.std(b) + 0.5 * fire / np.std(fire), -22)


if __name__ == "__main__":
    build("stonebake")

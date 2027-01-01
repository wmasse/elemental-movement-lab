"""Sounds of the FIRE skin "Totality": the world goes quiet, then the sun roars.
python tools/skin_totality_audio.py"""
from skin_audio import *
import audio_synth as A

D2, A2, D3, F3, A3, D4, A4, D5 = 73.42, 110.0, 146.83, 174.61, 220.0, 293.66, 440.0, 587.33


def roar(d, cut, grit=0.5, low=70.0):
    """A huge slow fire: dark noise that rolls over itself, with a growl under it (loops)."""
    body = sweep(pink(d), wander(d, 1.6, cut * 0.55, cut * 1.3), "lp", 2.0)
    body = body / np.std(body) * (0.6 + 0.6 * wander(d, 5.0))
    f = round(low * d) / d
    t = tt(d)
    growl = np.tanh(3.0 * np.sin(2 * np.pi * f * t) * (0.5 + 0.5 * wander(d, 9.0)))
    growl = filt(growl, "lp", 420, 1)
    hiss = filt(white(d), "bp", 3800, 1.0) * wander(d, 11.0) ** 2
    return body + grit * growl / np.std(growl) + 0.16 * hiss / np.std(hiss)


def choir(d, freqs, cut=1400, rate=0.33):
    """Voices far away (loops): detuned partials under a vowel, breathing."""
    t = tt(d)
    out = np.zeros(len(t))
    for f0 in freqs:
        for det in (-0.004, 0.0, 0.005):
            f = round(f0 * (1 + det) * d) / d
            ph = A.rng.uniform(0, 6.28)
            out += sum(np.sin(2 * np.pi * f * k * t + ph * k) / k ** 1.2 for k in range(1, 9))
    v = filt(out, "bp", 620, 2.2) + 0.5 * filt(out, "bp", 1050, 3.0) + 0.3 * filt(out, "lp", 300, 1)
    r = max(1, round(rate * d)) / d
    v = filt(v, "lp", cut, 1) * (0.75 + 0.25 * np.sin(2 * np.pi * r * t))
    return v / np.std(v)


def hushed(d, top=3.0):
    """What is left when everything stops: a thin ring of glass."""
    return modal([D5 * 2, D5 * 3.003, D5 * 4.98], [top, top * 0.7, top * 0.4], [1.0, 0.5, 0.25], d)


@sound("jet_start.wav")
def jet_start():
    d = 0.6
    b = padded(d)
    suck = sweep(white(0.09), ramp(0.09, 3200, 500), "bp", 1.0) * np.linspace(0, 1, n_of(0.09)) ** 2
    put(b, suck, 0.0, 0.35)                                            # a breath in, 10 ms of nothing
    hit = 0.10
    x = roar(0.5, 900)
    put(b, x / np.std(x) * decay(0.5, 0.6, 0.006), hit, 0.8)
    put(b, drive(tone(ramp(0.3, 120, 52)) * decay(0.3, 0.3), 2.2), hit, 2.2)
    put(b, sweep(white(0.4), ramp(0.4, 5200, 700), "bp", 0.9) * decay(0.4, 0.4, 0.002), hit, 1.0)
    return finish_shot(b, d, -13, fade_out=0.1)


@sound("jet_loop.ogg")
def jet_loop():
    d = 4.0
    x = roar(d, 750, 0.6, 73.42) + 0.22 * choir(d, [D3, A3], 1200, 0.5)
    return finish_loop(x, -19)


@sound("hover_loop.ogg")
def hover_loop():
    d = 4.0
    t = tt(d)
    x = roar(d, 480, 0.8, 55.0) * (0.72 + 0.28 * np.sin(2 * np.pi * 7.0 * t) * wander(d, 3.0))
    return finish_loop(x, -20)


@sound("flare.wav")
def flare():
    d = 1.2
    b = padded(d)
    put(b, sweep(white(0.11), ramp(0.11, 6000, 400), "bp", 1.0) * np.linspace(0, 1, n_of(0.11)) ** 2, 0.0, 0.4)
    hit = 0.12
    x = roar(1.0, 1500, 0.5, 65.0)
    put(b, x / np.std(x) * decay(1.0, 1.0, 0.005), hit, 0.75)
    put(b, sweep(white(0.9), ramp(0.9, 900, 6500, 0.6), "bp", 1.1) * decay(0.9, 0.8, 0.01), hit, 1.0)      # the arc whips out
    put(b, drive(tone(ramp(0.5, 140, 45)) * decay(0.5, 0.5), 2.5), hit, 2.2)
    return finish_shot(reverb(b, 0.5, 0.15, 4000), d, -12, fade_out=0.25)


@sound("flare_loop.ogg")
def flare_loop():
    d = 3.0
    x = roar(d, 1700, 0.6, 82.4) + 0.3 * choir(d, [D3, A3, D4], 1800, 0.66)
    return finish_loop(x, -18)


@sound("corona.wav")
def corona():
    """The blast: a blink of silence inside the bang, then the ring runs outward."""
    d = 1.3
    b = padded(d)
    put(b, white(0.010) * decay(0.010, 0.008, 0.0002), 0.0, 1.6)
    put(b, drive(tone(ramp(0.55, 150, 38)) * decay(0.55, 0.6), 2.8), 0.0, 1.6)
    x = roar(1.1, 1100, 0.4, 55.0)
    env = decay(1.1, 1.1, 0.02)
    env[:n_of(0.055)] *= np.linspace(1, 0.05, n_of(0.055))             # everything ducks for a moment
    put(b, x / np.std(x) * env, 0.02, 0.8)
    put(b, sweep(white(0.8), ramp(0.8, 1200, 7000, 0.7), "bp", 1.4) * bell_env(0.8, 0.15, 1.6), 0.07, 1.1)
    put(b, hushed(1.0, 1.4), 0.05, 0.28)
    return finish_shot(reverb(b, 0.7, 0.18, 3500), d, -11, fade_out=0.3)


@sound("first_contact.wav")
def first_contact():
    """The ultimate: one low stroke and the whole world is switched off; a ring of glass; then the roar."""
    d = 2.1
    b = padded(d)
    put(b, drive(tone(ramp(0.10, 90, 50)) * decay(0.10, 0.12), 2.0), 0.0, 0.5)
    put(b, hushed(0.9, 1.6), 0.02, 0.35)
    put(b, sweep(white(0.26), ramp(0.26, 300, 4200, 1.5), "bp", 1.0) * np.linspace(0, 1, n_of(0.26)) ** 3, 0.06, 0.5)
    hit = 0.33
    put(b, white(0.012) * decay(0.012, 0.01, 0.0003), hit, 1.0)
    put(b, drive(tone(ramp(0.9, 110, 36)) * decay(0.9, 0.9), 2.8), hit, 1.7)
    x = roar(1.6, 1300, 0.6, 73.42)
    put(b, x / np.std(x) * decay(1.6, 1.5, 0.006), hit, 0.75)
    put(b, chord(1.6, [D2, D3, A3, D4, F3 * 2], 1700, 0.05) * decay(1.6, 1.6, 0.03), hit, 0.55)          # brass, a long way down
    put(b, sweep(white(1.3), ramp(1.3, 800, 5200, 0.7), "bp", 1.0) * decay(1.3, 1.1, 0.01), hit, 0.7)
    return finish_shot(reverb(b, 1.0, 0.22, 4000), d, -11, fade_out=0.35)


@sound("totality_loop.ogg")
def totality_loop():
    d = 6.0
    x = 0.75 * choir(d, [D3, A3, D4, F3], 1500, 0.33) + 0.9 * roar(d, 700, 0.5, 73.42)
    return finish_loop(x, -18)


@sound("hush.wav")
def hush():
    """The top of the climb: totality. Almost nothing at all."""
    d = 1.4
    b = padded(d)
    put(b, hushed(1.3, 2.2), 0.0, 0.8)
    put(b, modal([A4 * 2, D5 * 2.01, A4 * 4.02], [1.4, 1.1, 0.7], [0.5, 0.4, 0.2], 1.2), 0.10, 0.5)
    put(b, tone(55.0, 1.2) * bell_env(1.2, 0.3), 0.0, 0.35)
    return finish_shot(reverb(b, 1.0, 0.3, 6000), d, -20, fade_out=0.5)


@sound("third_contact.wav")
def third_contact():
    """The light comes back: the dive."""
    d = 1.4
    b = padded(d)
    x = roar(1.3, 1600, 0.6, 65.0)
    put(b, x / np.std(x) * bell_env(1.3, 0.35, 1.0), 0.0, 0.8)
    put(b, sweep(white(1.2), ramp(1.2, 6000, 600), "bp", 1.0) * bell_env(1.2, 0.25, 1.2), 0.0, 1.0)
    put(b, chord(1.3, [D3, A3, D4], 1500, 0.05) * decay(1.3, 1.4, 0.05) * ramp(1.3, 1.0, 0.5), 0.0, 0.4)
    return finish_shot(reverb(b, 0.6, 0.18, 4000), d, -12, fade_out=0.3)


@sound("sun_hum.ogg")
def sun_hum():
    d = 6.0
    x = choir(d, [D3, A3], 900, 0.33) + 0.25 * roar(d, 400, 0.3, 73.42)
    return finish_loop(x, -22)


if __name__ == "__main__":
    build("totality")

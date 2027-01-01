"""Synthesises every sound in assets/audio/ from scratch (numpy + ffmpeg for the .ogg files).
The music (music_*.ogg) has its own script, tools/music_synth.py, which uses the writers here.

    python tools/audio_synth.py                 # rebuild everything
    python tools/audio_synth.py fire_ wind_     # only sounds whose name starts with one of these

Nothing here is sampled or downloaded: each sound is built from noise, sine partials and
envelopes, so all of it is original work released with the project (see THIRD_PARTY_NOTICES).
Every sound has a fixed random seed taken from its name, so a rebuild gives the same file.

To replace a sound with a recording instead, just overwrite the file in assets/audio/ (same
name), or point its line in scripts/audio/sound_table.gd at another file.

Conventions: 44.1 kHz. One-shots are mono 16-bit .wav. Loops are .ogg and are built
circularly (every filter and modulation wraps round), so they repeat without a seam.
"""
import os
import subprocess
import sys
import wave
import zlib

import numpy as np

SR = 44100
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "audio")
rng = np.random.default_rng(0)


# ---------------------------------------------------------------- building blocks

def n_of(d):
    return int(round(d * SR))


def tt(d):
    return np.arange(n_of(d)) / SR


def white(d):
    return rng.standard_normal(n_of(d))


def _gain(kind, f, fc, q):
    f = np.maximum(f, 1e-6)
    if kind == "lp":
        return 1.0 / np.sqrt(1.0 + (f / fc) ** (2 * q))
    if kind == "hp":
        r = (f / fc) ** q
        return r / np.sqrt(1.0 + r * r)
    return 1.0 / np.sqrt(1.0 + (q * (f / fc - fc / f)) ** 2)


def filt(x, kind, fc, q=2.0):
    """Zero-phase filter done in the frequency domain (so it wraps: pad one-shots first).
    kind: lp / hp (q = slope order) or bp (q = sharpness)."""
    X = np.fft.rfft(x)
    f = np.fft.rfftfreq(len(x), 1.0 / SR)
    return np.fft.irfft(X * _gain(kind, f, fc, q), len(x))


def sweep(x, fc, kind="bp", q=2.0, bands=28):
    """A filter whose frequency `fc` (one value per sample) moves: a bank of fixed filters, cross-faded."""
    fc = np.clip(np.broadcast_to(fc, x.shape), 25.0, SR * 0.45)
    lo, hi = fc.min(), fc.max()
    if hi / lo < 1.03:
        return filt(x, kind, float(np.sqrt(lo * hi)), q)
    X = np.fft.rfft(x)
    f = np.fft.rfftfreq(len(x), 1.0 / SR)
    pos = np.log(fc / lo) / np.log(hi / lo) * (bands - 1)
    out = np.zeros(len(x))
    for i, c in enumerate(np.geomspace(lo, hi, bands)):
        w = np.clip(1.0 - np.abs(pos - i), 0.0, 1.0)
        if w.max() > 0.0:
            out += w * np.fft.irfft(X * _gain(kind, f, c, q), len(x))
    return out


def pink(d):
    x = white(d)
    X = np.fft.rfft(x)
    f = np.fft.rfftfreq(len(x), 1.0 / SR)
    X /= np.sqrt(np.maximum(f, 20.0))
    y = np.fft.irfft(X, len(x))
    return y / (np.std(y) + 1e-12)


def wander(d, rate, lo=0.0, hi=1.0):
    """Smooth random curve between lo and hi that wraps round (for loops). rate: wiggles per second."""
    y = filt(white(d), "lp", rate, 3)
    y = (y - y.min()) / (y.max() - y.min() + 1e-12)
    return lo + (hi - lo) * y


def ramp(d, a, b, curve=1.0):
    """a -> b over d seconds. curve > 1 stays near a for longer; for frequencies the move is exponential."""
    k = np.linspace(0.0, 1.0, n_of(d)) ** curve
    if a > 0 and b > 0:
        return a * (b / a) ** k
    return a + (b - a) * k


def tone(freq, d=None, phase=0.0):
    """Sine. `freq` is a number (give d) or one value per sample."""
    if np.isscalar(freq):
        freq = np.full(n_of(d), float(freq))
    return np.sin(2 * np.pi * np.cumsum(freq) / SR + phase)


def loop_phase(freq):
    """Phase of a tone whose pitch drifts (one value per sample), nudged so it completes a whole
    number of cycles: it then meets itself exactly at the loop point."""
    cycles = np.sum(freq) / SR
    return 2 * np.pi * np.cumsum(freq * (round(cycles) / cycles)) / SR


def decay(d, t60, attack=0.002):
    """Fast rise, exponential fall reaching -60 dB after t60 seconds."""
    t = tt(d)
    return np.minimum(t / attack, 1.0) * 10 ** (-3.0 * t / t60)


def bell_env(d, peak=0.3, sharp=2.0):
    """0 -> 1 -> 0 hump with the top at `peak` of the way through."""
    k = np.linspace(0.0, 1.0, n_of(d))
    up = np.clip(k / peak, 0, 1)
    down = np.clip((1 - k) / (1 - peak), 0, 1)
    return (np.minimum(up, down)) ** sharp


def modal(freqs, t60s, amps, d):
    """Struck object: a few sine partials, each dying away at its own rate."""
    t = tt(d)
    out = np.zeros(len(t))
    for f, t60, a in zip(freqs, t60s, amps):
        if f < SR * 0.45:
            out += a * np.sin(2 * np.pi * f * t + rng.uniform(0, 6.28)) * 10 ** (-3.0 * t / t60)
    return out * np.minimum(t / 0.0008, 1.0)


def note(freq, d, bright=1.0):
    """The melodic voice used by every chime in the game (UI, pickups, time trial): a soft glass
    kalimba: sine fundamental, two quieter harmonics that die faster, a tiny struck click."""
    t = tt(d)
    out = np.sin(2 * np.pi * freq * t) * 10 ** (-3.0 * t / (d * 1.1))
    out += 0.32 * bright * np.sin(2 * np.pi * 2 * freq * t) * 10 ** (-3.0 * t / (d * 0.5))
    out += 0.12 * bright * np.sin(2 * np.pi * 3.01 * freq * t) * 10 ** (-3.0 * t / (d * 0.3))
    out += 0.10 * bright * np.sin(2 * np.pi * 5.4 * freq * t) * 10 ** (-3.0 * t / 0.05)
    return out * np.minimum(t / 0.003, 1.0)


def put(buf, x, at, gain=1.0, wrap=False):
    """Mix x into buf starting `at` seconds in. wrap: run round the end (loops)."""
    i = n_of(at)
    if wrap:
        idx = (i + np.arange(len(x))) % len(buf)
        np.add.at(buf, idx, x * gain)
    else:
        if i >= len(buf):
            return
        m = min(len(x), len(buf) - i)
        buf[i:i + m] += x[:m] * gain


def glass_grain(lo, hi, dur):
    f = rng.uniform(lo, hi)
    return modal([f, f * rng.uniform(1.45, 1.62), f * rng.uniform(2.2, 2.9)],
                 [dur, dur * 0.6, dur * 0.35], [1.0, 0.5, 0.3], dur)


def rock_grain(lo, hi, dur):
    f = rng.uniform(lo, hi)
    g = modal([f, f * rng.uniform(1.3, 1.7), f * rng.uniform(2.1, 2.8)], [dur, dur * 0.7, dur * 0.4], [1.0, 0.6, 0.3], dur)
    click = filt(white(dur), "bp", rng.uniform(900, 2600), 1.2) * decay(dur, 0.02)
    return g + 0.5 * click


def plip(f0, f1, dur):
    """One water drop: a short rising chirp."""
    return tone(ramp(dur, f0, f1, 0.6)) * decay(dur, dur, 0.002)


def crackle(d, per_second, lo, hi, grain_dur, wrap=False, density=None):
    """Scatter of tiny glassy ticks. density: optional 0..1 curve over time."""
    n = n_of(d)
    buf = np.zeros(n)
    count = int(per_second * d)
    for _ in range(count):
        at = rng.uniform(0, d)
        if density is not None and rng.uniform() > density[min(n - 1, n_of(at))]:
            continue
        put(buf, glass_grain(lo, hi, rng.uniform(0.5, 1.5) * grain_dur), at, rng.uniform(0.3, 1.0), wrap)
    return buf


def reverb(x, t60=0.8, mix=0.25, bright=5000.0, wrap=False):
    """Simple room: convolution with a burst of decaying noise."""
    ir = white(t60) * 10 ** (-3.0 * tt(t60) / t60)
    ir = filt(np.concatenate([ir, np.zeros(2048)]), "lp", bright, 1)
    ir /= np.sqrt(np.sum(ir ** 2))
    if wrap:
        return x + mix * np.fft.irfft(np.fft.rfft(x) * np.fft.rfft(_fold(ir, len(x))), len(x))
    n = len(x) + len(ir)
    wet = np.fft.irfft(np.fft.rfft(x, n) * np.fft.rfft(ir, n), n)
    return np.concatenate([x, np.zeros(len(ir))]) + mix * wet


def _fold(ir, n):
    out = np.zeros(n)
    np.add.at(out, np.arange(len(ir)) % n, ir)
    return out


def padded(d, tail=0.15):
    """Empty buffer of d seconds plus a little spare so circular filters do not wrap into the start."""
    return np.zeros(n_of(d + tail))


def fit(x, d):
    n = n_of(d)
    return x[:n] if len(x) >= n else np.concatenate([x, np.zeros(n - len(x))])


def drive(x, amount=1.5):
    """Soft saturation: adds weight and keeps peaks under control."""
    return np.tanh(x * amount) / np.tanh(amount)


# ---------------------------------------------------------------- finishing and writing

def _window_rms_max(x, win=0.05):
    w = max(1, n_of(win))
    if len(x) <= w:
        return np.sqrt(np.mean(x ** 2) + 1e-20)
    c = np.cumsum(np.concatenate([[0.0], x ** 2]))
    return np.sqrt(np.max(c[w:] - c[:-w]) / w + 1e-20)


LOW_CUT_SHOT = 40.0    # Hz: below this is rumble no speaker plays; it only eats headroom
LOW_CUT_LOOP = 90.0    # loops run all the time, so they stay out of the bass where the hits live


def finish_shot(x, d, loud_db=-15.0, peak_db=-1.0, fade_out=0.02):
    """Cut the rumble, trim to d, fade the ends, bring the loudest 50 ms to loud_db and keep
    peaks under peak_db."""
    x = fit(filt(np.concatenate([x, np.zeros(n_of(0.2))]), "hp", LOW_CUT_SHOT, 2), d).copy()
    x -= np.mean(x)
    fi, fo = n_of(0.001), n_of(min(fade_out, d * 0.4))
    x[:fi] *= np.linspace(0, 1, fi)
    x[-fo:] *= np.linspace(1, 0, fo) ** 2
    x *= 10 ** (loud_db / 20) / _window_rms_max(x)
    peak = np.max(np.abs(x))
    cap = 10 ** (peak_db / 20)
    if peak > cap:
        x *= cap / peak
    return x


def finish_loop(x, rms_db=-20.0, peak_db=-3.0, low_cut=LOW_CUT_LOOP):
    x = x - np.mean(x, axis=0)
    if x.ndim == 1:
        x = filt(x, "hp", low_cut, 2)
    else:
        x = np.stack([filt(x[:, c], "hp", low_cut, 2) for c in range(x.shape[1])], axis=1)
    x = x * 10 ** (rms_db / 20) / np.sqrt(np.mean(x ** 2) + 1e-20)
    peak = np.max(np.abs(x))
    cap = 10 ** (peak_db / 20)
    if peak > cap:
        x = x * cap / peak
    return x


def write_wav(path, x):
    data = np.clip(x, -1.0, 1.0)
    pcm = (data * 32767.0).astype("<i2")
    ch = 1 if pcm.ndim == 1 else pcm.shape[1]
    with wave.open(path, "wb") as w:
        w.setnchannels(ch)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())


def write_ogg(path, x, quality=5):
    tmp = path + ".tmp.wav"
    write_wav(tmp, x)
    try:
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", tmp, "-c:a", "libvorbis", "-q:a", str(quality),
                        "-map_metadata", "-1", "-bitexact", path], check=True)
    finally:
        os.remove(tmp)


SOUNDS = {}   # file name -> function returning the samples


def sound(name):
    def reg(fn):
        SOUNDS[name] = fn
        return fn
    return reg


def variants(base, count, ext="wav"):
    def reg(fn):
        for i in range(count):
            SOUNDS["%s_%d.%s" % (base, i + 1, ext)] = (lambda i=i: fn(i))
        return fn
    return reg


# ---------------------------------------------------------------- movement

@variants("step_sand", 4)
def step_sand(i):
    d = 0.2
    b = padded(d)
    for k, at in enumerate([0.0, rng.uniform(0.03, 0.045)]):   # heel, then toe
        g = filt(white(0.12), "bp", rng.uniform(1300, 2600), 0.7) * decay(0.12, rng.uniform(0.07, 0.11), 0.004)
        put(b, g, at, 1.0 if k == 0 else 0.6)
    put(b, tone(ramp(0.07, 105, 62)) * decay(0.07, 0.06), 0.0, 0.5)
    return finish_shot(filt(b, "lp", 6500, 2), d, -18)


@variants("step_stone", 4)
def step_stone(i):
    d = 0.18
    b = padded(d)
    put(b, filt(white(0.06), "hp", 900, 2) * decay(0.06, rng.uniform(0.02, 0.035), 0.0008), 0.0, 0.8)
    f = rng.uniform(380, 620)
    put(b, modal([f, f * 1.83, f * 2.9], [0.05, 0.035, 0.02], [1, 0.5, 0.3], 0.08), 0.0, 0.5)
    put(b, tone(ramp(0.08, 150, 85)) * decay(0.08, 0.06), 0.0, 0.8)
    put(b, filt(white(0.05), "bp", rng.uniform(2000, 3500), 1.0) * decay(0.05, 0.03), rng.uniform(0.035, 0.05), 0.3)
    return finish_shot(b, d, -18)


@variants("step_earth", 4)
def step_earth(i):
    d = 0.2
    b = padded(d)
    f = rng.uniform(190, 260)
    put(b, modal([f, f * 1.52, f * 2.41, f * 3.7], [0.09, 0.07, 0.04, 0.02], [1, 0.7, 0.4, 0.2], 0.12), 0.0, 0.9)
    put(b, filt(white(0.05), "bp", rng.uniform(1200, 2200), 1.0) * decay(0.05, 0.025, 0.0008), 0.0, 0.6)
    put(b, tone(ramp(0.09, 120, 60)) * decay(0.09, 0.07), 0.0, 0.7)
    return finish_shot(b, d, -18)


@variants("step_ice", 4)
def step_ice(i):
    d = 0.16
    b = padded(d)
    put(b, glass_grain(1900, 2700, 0.05), 0.0, 0.6)
    put(b, filt(white(0.09), "hp", 4200, 2) * decay(0.09, rng.uniform(0.04, 0.07), 0.002), 0.0, 0.5)
    put(b, tone(ramp(0.05, 170, 110)) * decay(0.05, 0.04), 0.0, 0.5)
    return finish_shot(b, d, -18)


@variants("step_water", 4)
def step_water(i):
    d = 0.3
    b = padded(d)
    n = white(0.25)
    put(b, sweep(n, ramp(0.25, rng.uniform(700, 1000), rng.uniform(2200, 3000)), "bp", 0.9) * decay(0.25, 0.16, 0.004), 0.0, 1.0)
    for _ in range(3):
        f = rng.uniform(380, 700)
        put(b, plip(f, f * rng.uniform(1.6, 2.2), rng.uniform(0.025, 0.045)), rng.uniform(0.02, 0.16), rng.uniform(0.25, 0.5))
    return finish_shot(b, d, -18)


@variants("splash", 2)
def splash(i):
    """Dropping into shallow water: a slap, a sheet of spray thrown up, drops falling back."""
    d = 0.75
    b = padded(d)
    put(b, tone(ramp(0.12, rng.uniform(150, 180), 65)) * decay(0.12, 0.1), 0.0, 0.7)
    put(b, sweep(white(0.5), ramp(0.5, rng.uniform(2400, 3000), 800), "bp", 0.7) * decay(0.5, 0.42, 0.006), 0.0, 1.0)
    for _ in range(14):
        f = rng.uniform(450, 1400)
        put(b, plip(f, f * rng.uniform(1.6, 2.1), rng.uniform(0.02, 0.045)), rng.uniform(0.1, 0.65), rng.uniform(0.12, 0.35))
    return finish_shot(b, d, -16)


@sound("wade_loop.ogg")
def wade_loop():
    """Legs pushing through water: a slow slosh over the same stream the water kit uses."""
    d = 4.0
    t = tt(d)
    slosh = sweep(white(d), wander(d, 1.5, 450, 1100), "bp", 0.9) * (0.45 + 0.55 * np.sin(2 * np.pi * 1.25 * t) ** 2)
    return finish_loop(slosh / np.std(slosh) + 0.5 * _stream(d, 1100, 2200, 6.0))


@variants("jump", 2)
def jump(i):
    d = 0.26
    b = padded(d)
    n = white(0.24)
    put(b, sweep(n, ramp(0.24, 420, rng.uniform(1300, 1700)), "bp", 0.8) * bell_env(0.24, 0.25, 1.6), 0.0, 1.0)
    put(b, filt(white(0.08), "lp", 500, 2) * decay(0.08, 0.06, 0.003), 0.0, 0.8)
    return finish_shot(b, d, -18)


@variants("land_soft", 2)
def land_soft(i):
    d = 0.24
    b = padded(d)
    put(b, tone(ramp(0.14, rng.uniform(105, 125), 55)) * decay(0.14, 0.12), 0.0, 1.0)
    put(b, filt(white(0.1), "lp", 700, 2) * decay(0.1, 0.07, 0.002), 0.0, 0.7)
    put(b, filt(white(0.1), "bp", 2200, 0.8) * decay(0.1, 0.06, 0.003), 0.004, 0.25)
    return finish_shot(b, d, -16)


@variants("land_hard", 2)
def land_hard(i):
    d = 0.55
    b = padded(d)
    put(b, drive(tone(ramp(0.3, rng.uniform(110, 125), 50)) * decay(0.3, 0.26), 2.0), 0.0, 1.0)
    put(b, filt(white(0.02), "hp", 1500, 2) * decay(0.02, 0.012, 0.0005), 0.0, 0.6)
    put(b, sweep(white(0.2), ramp(0.2, 1500, 300), "bp", 0.8) * decay(0.2, 0.14, 0.002), 0.0, 0.7)
    for _ in range(9):   # grit kicked up
        put(b, filt(white(0.03), "bp", rng.uniform(1500, 4000), 1.5) * decay(0.03, 0.02), rng.uniform(0.04, 0.4) ** 1.0, rng.uniform(0.05, 0.2))
    return finish_shot(b, d, -14)


@sound("slide_start.wav")
def slide_start():
    d = 0.32
    b = padded(d)
    n = white(0.3)
    put(b, sweep(n, ramp(0.3, 2200, 800), "bp", 0.7) * decay(0.3, 0.28, 0.006), 0.0, 1.0)
    put(b, filt(white(0.3), "hp", 3500, 2) * decay(0.3, 0.12, 0.003), 0.0, 0.4)
    return finish_shot(b, d, -17)


@sound("slide_loop.ogg")
def slide_loop():
    d = 4.0
    grit = sweep(pink(d), wander(d, 1.5, 650, 1300), "bp", 0.7)
    grit *= 0.7 + 0.3 * wander(d, 9.0)
    hiss = filt(white(d), "hp", 3000, 2) * (0.5 + 0.5 * wander(d, 6.0)) * 0.25
    scratch = np.zeros(n_of(d))
    for _ in range(140):
        put(scratch, filt(white(0.025), "bp", rng.uniform(1500, 5000), 1.5) * decay(0.025, 0.018), rng.uniform(0, d), rng.uniform(0.1, 0.5), True)
    return finish_loop(grit / np.std(grit) + hiss + scratch * 1.2)


@sound("ice_skate_loop.ogg")
def ice_skate_loop():
    d = 4.0
    hiss = sweep(white(d), wander(d, 1.2, 4200, 6500), "bp", 1.0) * (0.7 + 0.3 * wander(d, 5.0))
    edge = sweep(white(d), wander(d, 0.8, 2500, 3200), "bp", 14.0) * (0.3 + 0.7 * wander(d, 2.5))
    low = filt(pink(d), "bp", 500, 0.8) * 0.1
    return finish_loop(hiss / np.std(hiss) + 0.55 * edge / np.std(edge) + low)


@sound("wind_low_loop.ogg")
def wind_low_loop():
    d = 8.0
    body = sweep(pink(d), wander(d, 0.6, 380, 1000), "bp", 0.55) * (0.75 + 0.25 * wander(d, 1.4))
    buffet = filt(pink(d), "bp", 160, 0.9) * (0.4 + 0.6 * wander(d, 3.0))    # air thumping past the ears
    return finish_loop(body / np.std(body) + 0.3 * buffet / np.std(buffet))


@sound("wind_high_loop.ogg")
def wind_high_loop():
    d = 8.0
    rush = sweep(white(d), wander(d, 0.7, 1700, 3800), "bp", 0.8) * (0.7 + 0.3 * wander(d, 2.0))
    whistle = sweep(white(d), wander(d, 0.5, 950, 1350), "bp", 10.0) * wander(d, 1.1) ** 2
    air = filt(white(d), "hp", 6000, 2) * (0.6 + 0.4 * wander(d, 4.0))
    return finish_loop(rush / np.std(rush) + 0.3 * whistle / np.std(whistle) + 0.22 * air / np.std(air))


# ---------------------------------------------------------------- earth

@variants("earth_build", 2)
def earth_build(i):
    d = 0.8
    b = padded(d)
    rise = 0.42
    rumble = filt(pink(rise + 0.1), "lp", 260, 2) * bell_env(rise + 0.1, 0.75, 1.3)
    put(b, rumble / np.std(rumble), 0.0, 0.5)
    grind = sweep(white(rise), ramp(rise, 160, rng.uniform(480, 620)), "bp", 1.2) * bell_env(rise, 0.7, 1.2)
    put(b, grind / np.std(grind), 0.0, 0.35)
    for k in range(16):   # stones knocking together as the columns assemble
        at = rise * (k / 16.0) ** 0.8 + rng.uniform(0, 0.02)
        put(b, rock_grain(220, 900, rng.uniform(0.03, 0.07)), at, rng.uniform(0.15, 0.4))
    # the lock: everything seats at once
    put(b, drive(tone(ramp(0.25, 82, 48)) * decay(0.25, 0.22), 1.8), rise, 1.0)
    f = rng.uniform(170, 200)
    put(b, modal([f, f * 1.71, f * 2.55, f * 3.9], [0.16, 0.11, 0.07, 0.04], [1, 0.7, 0.45, 0.25], 0.2), rise, 0.7)
    put(b, filt(white(0.03), "hp", 1200, 2) * decay(0.03, 0.015, 0.0005), rise, 0.4)
    return finish_shot(reverb(b, 0.35, 0.12, 3000), d, -14)


@sound("earth_slam_start.wav")
def earth_slam_start():
    d = 0.4
    b = padded(d)
    put(b, sweep(white(0.38), ramp(0.38, 1900, 280), "bp", 0.9) * bell_env(0.38, 0.2, 1.3), 0.0, 1.0)
    put(b, tone(ramp(0.3, 210, 75)) * bell_env(0.3, 0.2, 1.0), 0.02, 0.5)
    return finish_shot(b, d, -16)


@sound("earth_slam_loop.ogg")
def earth_slam_loop():
    d = 3.0
    roar = filt(pink(d), "bp", 420, 0.6) * (0.7 + 0.3 * np.sin(2 * np.pi * 18 * tt(d)))
    air = sweep(white(d), wander(d, 1.0, 700, 1300), "bp", 0.8) * (0.6 + 0.4 * wander(d, 4.0))
    return finish_loop(roar / np.std(roar) + 0.5 * air / np.std(air))


@sound("earth_slam_land.wav")
def earth_slam_land():
    d = 1.5
    b = padded(d)
    put(b, drive(tone(ramp(0.6, 98, 44)) * decay(0.6, 0.55), 2.5), 0.0, 1.0)
    put(b, filt(white(0.03), "hp", 1400, 2) * decay(0.03, 0.015, 0.0004), 0.0, 0.7)
    put(b, sweep(white(0.5), ramp(0.5, 1800, 200), "bp", 0.7) * decay(0.5, 0.35, 0.002), 0.0, 0.7)
    rumble = filt(pink(1.0), "lp", 240, 2) * decay(1.0, 0.9, 0.01)
    put(b, rumble / np.std(rumble), 0.0, 0.35)
    for _ in range(26):   # rubble settling
        at = rng.uniform(0.03, 1.0) ** 1.4
        put(b, rock_grain(160, 800, rng.uniform(0.03, 0.08)), at, rng.uniform(0.12, 0.45) * (1.1 - at))
    return finish_shot(reverb(b, 0.6, 0.18, 2500), d, -12)


@variants("earth_crumble", 2)
def earth_crumble(i):
    d = 0.9
    b = padded(d)
    put(b, tone(ramp(0.2, 95, 50)) * decay(0.2, 0.18), 0.0, 0.7)
    gravel = sweep(white(0.7), ramp(0.7, 1700, 500), "bp", 0.7) * decay(0.7, 0.5, 0.01)
    put(b, gravel / np.std(gravel), 0.0, 0.25)
    for _ in range(30):
        at = rng.uniform(0.0, 0.75) ** 1.3
        put(b, rock_grain(170, 950, rng.uniform(0.025, 0.07)), at, rng.uniform(0.2, 0.6) * (1.0 - at * 0.8))
    return finish_shot(b, d, -15)


@variants("earth_chip", 3)
def earth_chip(i):
    """A blow that hurts built rock but does not break it: one crack and a few flakes."""
    d = 0.38
    b = padded(d)
    put(b, filt(white(0.02), "hp", 1300, 2) * decay(0.02, 0.012, 0.0004), 0.0, 0.7)
    put(b, tone(ramp(0.1, rng.uniform(120, 150), 70)) * decay(0.1, 0.09), 0.0, 0.5)
    put(b, rock_grain(260, 520, 0.09), 0.0, 0.9)
    for _ in range(8):
        put(b, rock_grain(420, 1500, rng.uniform(0.015, 0.035)), rng.uniform(0.02, 0.28), rng.uniform(0.12, 0.35))
    return finish_shot(b, d, -17)


# ---------------------------------------------------------------- ice

@sound("ice_trail_start.wav")
def ice_trail_start():
    d = 0.45
    b = padded(d)
    put(b, filt(white(0.3), "hp", 3000, 2) * bell_env(0.3, 0.5, 1.5), 0.0, 0.6)
    put(b, crackle(0.3, 90, 2500, 7000, 0.02, density=np.linspace(0.2, 1, n_of(0.3))), 0.0, 0.5)
    put(b, modal([1850, 2930, 4310], [0.3, 0.22, 0.15], [1, 0.6, 0.4], 0.3), 0.12, 0.45)
    return finish_shot(b, d, -18)


@sound("ice_trail_loop.ogg")
def ice_trail_loop():
    d = 5.0
    ticks = crackle(d, 55, 3000, 8500, 0.018, wrap=True)
    hiss = sweep(white(d), wander(d, 0.8, 5000, 7500), "bp", 1.0) * (0.6 + 0.4 * wander(d, 3.0))
    t = tt(d)
    shimmer = (np.sin(2 * np.pi * 2200 * t) * wander(d, 0.6) + np.sin(2 * np.pi * 3300 * t) * wander(d, 0.9)) * 0.5
    return finish_loop(ticks / (np.std(ticks) + 1e-9) + 0.55 * hiss / np.std(hiss) + 0.12 * shimmer)


@sound("ice_trail_end.wav")
def ice_trail_end():
    d = 0.5
    b = padded(d)
    for k in range(6):
        put(b, glass_grain(5200 - k * 550, 5600 - k * 550, 0.09), 0.05 * k + rng.uniform(0, 0.015), 0.8 - k * 0.1)
    put(b, filt(white(0.3), "hp", 4000, 2) * decay(0.3, 0.2, 0.004), 0.0, 0.3)
    return finish_shot(b, d, -19)


@sound("ice_dash.wav")
def ice_dash():
    d = 0.5
    b = padded(d)
    put(b, sweep(white(0.22), ramp(0.22, 1900, 7500, 0.7), "bp", 1.2) * bell_env(0.22, 0.35, 1.3), 0.0, 1.0)
    put(b, modal([3120, 4710, 6240, 7900], [0.32, 0.25, 0.18, 0.1], [1, 0.7, 0.5, 0.3], 0.35), 0.06, 0.35)
    put(b, filt(white(0.15), "lp", 500, 2) * decay(0.15, 0.1, 0.004), 0.0, 0.5)
    return finish_shot(b, d, -16)


@sound("ice_wall.wav")
def ice_wall():
    d = 0.85
    b = padded(d)
    grow = 0.4
    dens = np.linspace(0.1, 1.0, n_of(grow)) ** 1.5
    put(b, crackle(grow, 160, 1200, 6000, 0.025, density=dens) * np.linspace(0.4, 1, n_of(grow)), 0.0, 0.6)
    put(b, sweep(white(grow), ramp(grow, 900, 5200), "bp", 1.5) * bell_env(grow, 0.8, 1.3), 0.0, 0.5)
    put(b, modal([1320, 1985, 2960, 4420, 6130], [0.4, 0.33, 0.25, 0.18, 0.1], [1, 0.8, 0.6, 0.4, 0.25], 0.42), grow, 0.6)
    put(b, tone(ramp(0.18, 130, 70)) * decay(0.18, 0.15), grow, 0.8)
    put(b, filt(white(0.02), "hp", 2500, 2) * decay(0.02, 0.012, 0.0004), grow, 0.5)
    return finish_shot(reverb(b, 0.3, 0.12, 8000), d, -15)


@sound("ice_sheet.wav")
def ice_sheet():
    d = 0.95
    b = padded(d)
    put(b, sweep(white(0.6), ramp(0.6, 5500, 1800), "bp", 1.0) * bell_env(0.6, 0.25, 1.3), 0.0, 0.7)
    put(b, crackle(0.75, 110, 2000, 7500, 0.03, density=bell_env(0.75, 0.4, 1.0)), 0.05, 0.5)
    put(b, modal([2210, 3320, 4960], [0.4, 0.3, 0.2], [1, 0.6, 0.4], 0.4), 0.45, 0.3)
    return finish_shot(reverb(b, 0.3, 0.12, 8000), d, -17)


@variants("ice_shatter", 2)
def ice_shatter(i):
    d = 0.85
    b = padded(d)
    put(b, white(0.012) * decay(0.012, 0.01, 0.0003), 0.0, 1.0)
    put(b, sweep(white(0.3), ramp(0.3, 6000, 2000), "bp", 0.8) * decay(0.3, 0.2, 0.001), 0.0, 0.5)
    for _ in range(46):
        at = rng.uniform(0.0, 0.7) ** 1.8
        put(b, glass_grain(1500, 9000, rng.uniform(0.03, 0.16)), at, rng.uniform(0.2, 0.8) * (1.0 - at))
    put(b, tone(ramp(0.1, 160, 90)) * decay(0.1, 0.08), 0.0, 0.4)
    return finish_shot(b, d, -15)


def _hiss(d, bubbling):
    h = sweep(white(d), ramp(d, 5200, 3000), "bp", 0.8)
    mod = 0.55 + 0.45 * wander(d, bubbling)
    return h / np.std(h) * mod


@sound("ice_melt.wav")
def ice_melt():
    d = 1.0
    b = padded(d)
    put(b, _hiss(0.8, 25.0) * decay(0.8, 0.7, 0.03), 0.0, 1.0)
    for k in range(4):   # it ends up as a puddle
        f = rng.uniform(420, 800)
        put(b, plip(f, f * 2.0, 0.04), 0.45 + 0.11 * k + rng.uniform(0, 0.03), 0.5)
    return finish_shot(b, d, -18)


@sound("steam_hiss.wav")
def steam_hiss():
    d = 0.8
    b = padded(d)
    put(b, _hiss(0.75, 45.0) * decay(0.75, 0.6, 0.015), 0.0, 1.0)
    put(b, filt(white(0.3), "lp", 600, 2) * decay(0.3, 0.2, 0.01) * (0.5 + 0.5 * wander(0.3, 30.0)), 0.0, 0.5)
    return finish_shot(b, d, -18)


@sound("ice_freeze.wav")
def ice_freeze():
    d = 0.75
    b = padded(d)
    grow = 0.45
    put(b, crackle(grow, 130, 2500, 8000, 0.02, density=np.linspace(0.05, 1, n_of(grow)) ** 2), 0.0, 0.6)
    put(b, filt(white(grow), "hp", 4500, 2) * np.linspace(0, 1, n_of(grow)) ** 2, 0.0, 0.35)
    put(b, modal([2640, 3960, 5280], [0.28, 0.2, 0.14], [1, 0.6, 0.4], 0.3), grow, 0.6)
    return finish_shot(b, d, -17)


@sound("ice_fade.wav")
def ice_fade():
    d = 0.3
    b = padded(d)
    put(b, glass_grain(3800, 4600, 0.12), 0.0, 0.7)
    put(b, glass_grain(5200, 6400, 0.1), 0.06, 0.5)
    put(b, filt(white(0.15), "hp", 6000, 2) * decay(0.15, 0.1, 0.005), 0.0, 0.2)
    return finish_shot(b, d, -22)


# ---------------------------------------------------------------- air

@variants("air_jump", 2)
def air_jump(i):
    d = 0.42
    b = padded(d)
    fc = np.concatenate([ramp(0.14, 480, rng.uniform(2000, 2500)), ramp(0.26, 2300, 850)])
    put(b, sweep(white(0.4), fc, "bp", 0.75) * bell_env(0.4, 0.22, 1.4), 0.0, 1.0)
    put(b, tone(ramp(0.07, 125, 70)) * decay(0.07, 0.06), 0.0, 0.5)
    return finish_shot(b, d, -16)


@sound("air_dash.wav")
def air_dash():
    d = 0.6
    b = padded(d)
    fc = np.concatenate([ramp(0.1, 750, 3600), ramp(0.48, 3600, 1100)])
    put(b, sweep(white(0.58), fc, "bp", 0.8) * bell_env(0.58, 0.14, 1.5), 0.0, 1.0)
    put(b, sweep(white(0.45), ramp(0.45, 1200, 2700), "bp", 12.0) * bell_env(0.45, 0.3, 1.2), 0.0, 0.8)
    put(b, filt(white(0.1), "lp", 400, 2) * decay(0.1, 0.08, 0.003), 0.0, 0.6)
    return finish_shot(b, d, -15)


@sound("air_glide_start.wav")
def air_glide_start():
    d = 0.4
    b = padded(d)
    put(b, filt(white(0.1), "lp", 900, 2) * decay(0.1, 0.07, 0.003), 0.0, 0.9)   # cloth catching the air
    put(b, sweep(white(0.36), ramp(0.36, 600, 1700), "bp", 0.9) * bell_env(0.36, 0.45, 1.3), 0.02, 0.8)
    return finish_shot(b, d, -18)


@sound("air_glide_loop.ogg")
def air_glide_loop():
    d = 6.0
    t = tt(d)
    air = sweep(pink(d), wander(d, 0.5, 700, 1600), "bp", 0.8) * (0.8 + 0.2 * np.sin(2 * np.pi * 6.0 * t) * wander(d, 0.7))
    whistle = sweep(white(d), wander(d, 0.4, 1700, 2200), "bp", 16.0) * wander(d, 0.6) ** 2
    return finish_loop(air / np.std(air) + 0.28 * whistle / np.std(whistle))


@sound("air_glide_end.wav")
def air_glide_end():
    d = 0.3
    b = padded(d)
    put(b, sweep(white(0.28), ramp(0.28, 1600, 500), "bp", 0.9) * decay(0.28, 0.22, 0.01), 0.0, 1.0)
    return finish_shot(b, d, -20)


@sound("air_updraft_cast.wav")
def air_updraft_cast():
    d = 0.85
    b = padded(d)
    t = tt(0.8)
    trem = 0.65 + 0.35 * np.sin(2 * np.pi * np.cumsum(ramp(0.8, 7, 16)) / SR)
    put(b, sweep(white(0.8), ramp(0.8, 300, 2500), "bp", 1.0) * bell_env(0.8, 0.6, 1.2) * trem, 0.0, 1.0)
    put(b, sweep(white(0.8), ramp(0.8, 800, 3200), "bp", 14.0) * bell_env(0.8, 0.7, 1.5), 0.0, 0.7)
    return finish_shot(b, d, -16)


@sound("air_updraft_loop.ogg")
def air_updraft_loop():
    d = 4.0
    t = tt(d)
    col = sweep(white(d), wander(d, 0.75, 700, 1500), "bp", 0.9) * (0.7 + 0.3 * np.sin(2 * np.pi * 3.0 * t))
    low = filt(pink(d), "bp", 350, 0.7) * (0.6 + 0.4 * wander(d, 1.5))
    whistle = sweep(white(d), wander(d, 0.5, 1900, 2600), "bp", 14.0) * wander(d, 1.0)
    return finish_loop(col / np.std(col) + 0.4 * low / np.std(low) + 0.25 * whistle / np.std(whistle))


# ---------------------------------------------------------------- fire

def _pops(buf, count, t0, t1, gain, wrap=False):
    for _ in range(count):
        p = filt(white(0.012), "bp", rng.uniform(1500, 5000), 1.0) * decay(0.012, 0.008, 0.0003)
        put(buf, p, rng.uniform(t0, t1), rng.uniform(0.3, 1.0) * gain, wrap)


@sound("fire_jet_start.wav")
def fire_jet_start():
    d = 0.5
    b = padded(d)
    put(b, sweep(white(0.45), ramp(0.45, 300, 3200, 0.5), "lp", 2) * decay(0.45, 0.4, 0.012), 0.0, 1.0)
    put(b, drive(tone(ramp(0.2, 95, 50)) * decay(0.2, 0.18), 1.8), 0.0, 0.9)
    _pops(b, 8, 0.0, 0.3, 0.5)
    return finish_shot(b, d, -15)


def _jet(d, cut, flutter, roar_hz, hiss):
    body = filt(pink(d), "lp", cut, 2)
    body *= 0.6 + 0.4 * wander(d, flutter)
    t = tt(d)
    ph = loop_phase(roar_hz * (1.0 + 0.03 * (wander(d, 6.0) - 0.5)))
    roar = sum(np.sin(ph * k) / k for k in range(1, 7))
    roar = filt(roar, "lp", 700, 2) * (0.7 + 0.3 * wander(d, 8.0))
    high = filt(white(d), "bp", 4200, 0.9) * (0.5 + 0.5 * wander(d, 12.0))
    return body / np.std(body) + 0.45 * roar / np.std(roar) + hiss * high / np.std(high)


@sound("fire_jet_loop.ogg")
def fire_jet_loop():
    d = 4.0
    x = _jet(d, 2200, 25.0, 98.0, 0.35)
    _pops(x, 30, 0, d, 0.5 * np.std(x) * 4, True)
    return finish_loop(x)


@sound("fire_hover_loop.ogg")
def fire_hover_loop():
    d = 4.0
    x = _jet(d, 1200, 9.0, 82.0, 0.18)
    x *= 0.75 + 0.25 * np.sin(2 * np.pi * 11.0 * tt(d))   # the putter of a thruster holding you up
    return finish_loop(x)


@sound("fire_burn_loop.ogg")
def fire_burn_loop():
    d = 3.0
    x = _jet(d, 3600, 38.0, 131.0, 0.6)
    scream = sweep(white(d), wander(d, 1.5, 1500, 2100), "bp", 8.0) * (0.6 + 0.4 * wander(d, 5.0))
    return finish_loop(x + 0.35 * scream / np.std(scream))


@sound("fire_jet_end.wav")
def fire_jet_end():
    d = 0.42
    b = padded(d)
    put(b, sweep(white(0.4), ramp(0.4, 2200, 180), "lp", 2) * decay(0.4, 0.3, 0.004), 0.0, 1.0)
    _pops(b, 6, 0.05, 0.35, 0.6)
    return finish_shot(b, d, -19)


@sound("fire_burn_start.wav")
def fire_burn_start():
    d = 0.6
    b = padded(d)
    put(b, filt(white(0.08), "hp", 2000, 2) * decay(0.08, 0.06, 0.0006), 0.0, 0.8)
    put(b, sweep(white(0.55), ramp(0.55, 500, 4200, 0.6), "bp", 0.7) * decay(0.55, 0.5, 0.01), 0.0, 1.0)
    ph = 2 * np.pi * np.cumsum(ramp(0.45, 190, 640)) / SR
    saw = sum(np.sin(ph * k) / k for k in range(1, 9))
    put(b, filt(saw, "lp", 2500, 2) * bell_env(0.45, 0.6, 1.2), 0.0, 0.35)
    put(b, drive(tone(ramp(0.25, 100, 45)) * decay(0.25, 0.22), 2.0), 0.0, 0.9)
    return finish_shot(b, d, -14)


def _explosion(d, boom_hz, boom_len, body_len, debris):
    b = padded(d)
    put(b, white(0.01) * decay(0.01, 0.008, 0.0003), 0.0, 1.0)
    put(b, drive(tone(ramp(boom_len, boom_hz, boom_hz * 0.42)) * decay(boom_len, boom_len * 0.9), 3.0), 0.0, 1.0)
    put(b, sweep(white(body_len), ramp(body_len, 4500, 260, 0.6), "lp", 2) * decay(body_len, body_len * 0.8, 0.002), 0.0, 0.9)
    tail = filt(pink(d * 0.8), "lp", 320, 2) * decay(d * 0.8, d * 0.7, 0.02)
    put(b, tail / np.std(tail), 0.02, 0.3)
    _pops(b, debris, 0.05, d * 0.7, 0.35)
    return b


@sound("fire_blast.wav")
def fire_blast():
    d = 1.1
    return finish_shot(reverb(_explosion(d, 105, 0.45, 0.5, 22), 0.5, 0.15, 3500), d, -12)


# ---------------------------------------------------------------- water

@sound("water_cast.wav")
def water_cast():
    d = 0.38
    b = padded(d)
    put(b, sweep(white(0.16), ramp(0.16, 700, 3100), "bp", 1.0) * bell_env(0.16, 0.4, 1.3), 0.0, 0.9)
    put(b, tone(ramp(0.09, 300, 1250, 0.7)) * bell_env(0.09, 0.4, 1.0), 0.02, 0.45)
    for _ in range(5):
        f = rng.uniform(600, 1300)
        put(b, plip(f, f * 1.9, 0.03), rng.uniform(0.1, 0.3), rng.uniform(0.15, 0.35))
    return finish_shot(b, d, -17)


@sound("water_attach.wav")
def water_attach():
    d = 0.32
    b = padded(d)
    put(b, filt(white(0.09), "bp", 1700, 0.7) * decay(0.09, 0.06, 0.001), 0.0, 0.9)
    put(b, tone(ramp(0.09, 720, 300)) * decay(0.09, 0.08), 0.0, 0.7)
    for _ in range(3):
        f = rng.uniform(500, 1000)
        put(b, plip(f, f * 2.0, 0.035), rng.uniform(0.06, 0.2), rng.uniform(0.2, 0.4))
    return finish_shot(b, d, -17)


def _stream(d, lo, hi, bubble_rate):
    s = sweep(white(d), wander(d, 1.0, lo, hi), "bp", 0.9) * (0.45 + 0.55 * wander(d, bubble_rate))
    drops = np.zeros(n_of(d))
    for _ in range(int(9 * d)):
        f = rng.uniform(500, 1500)
        put(drops, plip(f, f * rng.uniform(1.5, 2.2), rng.uniform(0.02, 0.05)), rng.uniform(0, d), rng.uniform(0.2, 0.7), True)
    return s / np.std(s) + 1.6 * drops


@sound("water_swing_loop.ogg")
def water_swing_loop():
    d = 5.0
    ph = loop_phase(138.0 * (1.0 + 0.04 * (wander(d, 1.2) - 0.5)))
    strain = (np.sin(ph) + 0.4 * np.sin(2 * ph) + 0.15 * np.sin(3 * ph)) * (0.5 + 0.5 * wander(d, 1.6))
    return finish_loop(_stream(d, 900, 1700, 7.0) + 0.5 * strain)


@sound("water_zip_loop.ogg")
def water_zip_loop():
    d = 3.0
    x = _stream(d, 1600, 2800, 14.0)
    rush = filt(white(d), "hp", 3500, 2) * (0.6 + 0.4 * wander(d, 9.0))
    return finish_loop(x + 0.35 * rush / np.std(rush))


@sound("water_release.wav")
def water_release():
    d = 0.4
    b = padded(d)
    f = ramp(0.11, 240, 920, 0.6)
    put(b, (tone(f) + 0.4 * tone(f * 2)) * decay(0.11, 0.1, 0.002), 0.0, 0.9)
    put(b, sweep(white(0.25), ramp(0.25, 2600, 1200), "bp", 0.9) * decay(0.25, 0.18, 0.004), 0.03, 0.45)
    for _ in range(4):
        f0 = rng.uniform(600, 1200)
        put(b, plip(f0, f0 * 1.8, 0.03), rng.uniform(0.1, 0.3), rng.uniform(0.15, 0.3))
    return finish_shot(b, d, -18)


@sound("water_geyser.wav")
def water_geyser():
    d = 1.25
    b = padded(d)
    fc = np.concatenate([ramp(0.22, 300, 2600), ramp(0.78, 2600, 1300)])
    put(b, sweep(white(1.0), fc, "bp", 0.75) * decay(1.0, 0.85, 0.02), 0.0, 1.0)
    put(b, drive(tone(ramp(0.3, 78, 42)) * decay(0.3, 0.26), 1.8), 0.0, 0.8)
    put(b, filt(white(1.0), "hp", 4500, 2) * decay(1.0, 0.7, 0.05), 0.0, 0.25)
    for _ in range(24):   # spray falling back
        f0 = rng.uniform(500, 1600)
        put(b, plip(f0, f0 * 1.9, rng.uniform(0.02, 0.045)), rng.uniform(0.3, 1.15), rng.uniform(0.1, 0.3))
    return finish_shot(b, d, -14)


@sound("water_puddle.wav")
def water_puddle():
    d = 0.5
    b = padded(d)
    put(b, sweep(white(0.35), ramp(0.35, 900, 2400), "bp", 0.8) * decay(0.35, 0.25, 0.005), 0.0, 0.9)
    for _ in range(7):
        f0 = rng.uniform(400, 1000)
        put(b, plip(f0, f0 * 2.0, rng.uniform(0.03, 0.05)), rng.uniform(0.02, 0.38), rng.uniform(0.2, 0.5))
    return finish_shot(b, d, -18)


# ---------------------------------------------------------------- chimes: UI, pickups, time trial
# All in D major pentatonic, all played on note(), so the game's "interface voice" is one instrument.

D4, E4, FS4, A4, B4 = 293.66, 329.63, 369.99, 440.0, 493.88
D5, E5, FS5, A5, B5 = 587.33, 659.25, 739.99, 880.0, 987.77
D6, E6, FS6, A6 = 1174.66, 1318.51, 1479.98, 1760.0


def melody(d, notes, rev=0.5, rev_mix=0.18):
    """notes: (start seconds, frequency, length, gain)."""
    b = padded(d, 0.0)
    for at, f, ln, g in notes:
        put(b, note(f, ln), at, g)
    return reverb(b, rev, rev_mix, 7000)


@sound("ui_move.wav")
def ui_move():
    d = 0.07
    b = padded(d)
    put(b, note(A5, 0.06, 0.6), 0.0, 1.0)
    return finish_shot(b, d, -22, fade_out=0.01)


@sound("ui_select.wav")
def ui_select():
    return finish_shot(melody(0.2, [(0.0, A5, 0.1, 0.8), (0.055, D6, 0.16, 1.0)], 0.2, 0.1), 0.24, -18)


@sound("ui_back.wav")
def ui_back():
    return finish_shot(melody(0.2, [(0.0, A5, 0.1, 0.9), (0.055, E5, 0.16, 0.9)], 0.2, 0.1), 0.24, -19)


@sound("pickup_energy.wav")
def pickup_energy():
    return finish_shot(melody(0.35, [(0.0, E6, 0.12, 0.8), (0.06, A6, 0.28, 1.0)], 0.3, 0.15), 0.45, -16)


@sound("pickup_surge.wav")
def pickup_surge():
    x = melody(0.55, [(0.0, D5, 0.12, 0.7), (0.05, A5, 0.12, 0.8), (0.1, D6, 0.14, 0.9), (0.15, FS6, 0.38, 1.0)], 0.3, 0.15)
    put(x, sweep(white(0.35), ramp(0.35, 500, 5000, 0.6), "bp", 0.9) * bell_env(0.35, 0.7, 1.4), 0.0, 0.6)
    return finish_shot(x, 0.65, -15)


@sound("pickup_overcharge.wav")
def pickup_overcharge():
    d = 0.85
    x = melody(d, [(0.0, D5, 0.6, 0.7), (0.0, A5, 0.6, 0.6), (0.18, FS5, 0.5, 0.7), (0.32, D6, 0.5, 0.9), (0.32, A6, 0.5, 0.5)], 0.4, 0.2)
    ph = 2 * np.pi * np.cumsum(ramp(0.5, 73.4, 146.8)) / SR
    buzz = filt(sum(np.sin(ph * k) / k for k in range(1, 12)), "lp", 1800, 2) * bell_env(0.5, 0.75, 1.3)
    put(x, buzz, 0.0, 0.35)
    return finish_shot(x, 0.95, -15)


@sound("pickup_ult.wav")
def pickup_ult():
    d = 0.95
    seq = [(0.0, A5, 0.5, 0.8), (0.07, D6, 0.5, 0.9), (0.14, FS6, 0.5, 0.9), (0.21, A6, 0.7, 1.0), (0.21, D5, 0.7, 0.5)]
    x = melody(d, seq, 0.6, 0.25)
    put(x, crackle(0.6, 50, 5000, 11000, 0.05, density=bell_env(0.6, 0.3, 1.0)), 0.15, 0.12)
    return finish_shot(x, 1.1, -15)


@sound("tt_start.wav")
def tt_start():
    x = melody(0.5, [(0.0, A5, 0.45, 1.0), (0.0, A4, 0.45, 0.6), (0.0, E6, 0.3, 0.35)], 0.35, 0.15)
    put(x, filt(white(0.12), "hp", 2500, 2) * decay(0.12, 0.08, 0.002), 0.0, 0.25)
    return finish_shot(x, 0.6, -14)


@sound("tt_gate.wav")
def tt_gate():
    d = 0.5
    x = melody(d, [(0.0, D6, 0.4, 0.9), (0.0, A6, 0.3, 0.45), (0.0, D5, 0.3, 0.4)], 0.35, 0.18)
    fc = np.concatenate([ramp(0.1, 600, 2600), ramp(0.22, 2600, 900)])   # the ring going past
    put(x, sweep(white(0.32), fc, "bp", 0.8) * bell_env(0.32, 0.3, 1.5), 0.0, 0.55)
    return finish_shot(x, 0.55, -15)


@sound("tt_split_ahead.wav")
def tt_split_ahead():
    return finish_shot(melody(0.45, [(0.0, A5, 0.14, 0.8), (0.09, D6, 0.16, 0.9), (0.18, FS6, 0.3, 1.0)], 0.35, 0.18), 0.55, -16)


@sound("tt_split_behind.wav")
def tt_split_behind():
    return finish_shot(melody(0.45, [(0.0, FS5, 0.16, 0.9), (0.11, E5, 0.18, 0.9), (0.22, B4, 0.3, 1.0)], 0.35, 0.18), 0.55, -17)


@sound("tt_finish.wav")
def tt_finish():
    seq = [(0.0, D5, 0.3, 0.8), (0.1, FS5, 0.3, 0.8), (0.2, A5, 0.3, 0.9), (0.3, D6, 0.9, 1.0),
           (0.3, FS6, 0.9, 0.6), (0.3, A5, 0.9, 0.6), (0.3, D4, 0.9, 0.6)]
    x = melody(1.3, seq, 0.9, 0.25)
    put(x, sweep(white(0.4), ramp(0.4, 800, 6000), "bp", 0.9) * bell_env(0.4, 0.75, 1.4), 0.0, 0.3)
    return finish_shot(x, 1.6, -13)


def _medal(seq, d, sparkle):
    x = melody(d, seq, 0.9, 0.25)
    if sparkle > 0:
        put(x, crackle(d * 0.7, 45, 5000, 11000, 0.06, density=bell_env(d * 0.7, 0.3, 1.0)), d * 0.2, sparkle)
    return x


@sound("tt_medal_gold.wav")
def tt_medal_gold():
    seq = [(0.0, A5, 0.25, 0.8), (0.12, D6, 0.25, 0.9), (0.24, FS6, 0.25, 0.9), (0.36, A6, 1.0, 1.0),
           (0.36, D6, 1.0, 0.7), (0.36, FS5, 1.0, 0.5), (0.36, D4, 1.0, 0.6)]
    return finish_shot(_medal(seq, 1.4, 0.14), 1.7, -13)


@sound("tt_medal_silver.wav")
def tt_medal_silver():
    seq = [(0.0, A5, 0.25, 0.8), (0.13, D6, 0.25, 0.9), (0.26, FS6, 0.9, 1.0), (0.26, A5, 0.9, 0.6), (0.26, D4, 0.9, 0.5)]
    return finish_shot(_medal(seq, 1.2, 0.07), 1.45, -14)


@sound("tt_medal_bronze.wav")
def tt_medal_bronze():
    seq = [(0.0, FS5, 0.25, 0.8), (0.14, A5, 0.8, 1.0), (0.14, D5, 0.8, 0.6), (0.14, D4, 0.8, 0.5)]
    return finish_shot(_medal(seq, 1.0, 0.0), 1.2, -15)


@sound("tt_best.wav")
def tt_best():
    seq = [(0.06 * k, f, 0.5, 0.6 + 0.05 * k) for k, f in enumerate([D5, FS5, A5, B5, D6, FS6, A6])]
    return finish_shot(_medal(seq, 1.1, 0.12), 1.35, -14)


@sound("tt_restart.wav")
def tt_restart():
    d = 0.4
    b = padded(d)
    put(b, sweep(white(0.22), ramp(0.22, 500, 4000, 1.6), "bp", 1.0) * np.linspace(0, 1, n_of(0.22)) ** 2, 0.0, 0.8)
    put(b, note(A5, 0.1, 0.5), 0.22, 0.5)
    put(b, note(D5, 0.16, 0.5), 0.27, 0.6)
    return finish_shot(b, d, -18)


@sound("el_switch.wav")
def el_switch():
    d = 0.5
    b = padded(d)
    put(b, sweep(white(0.3), ramp(0.3, 500, 3000), "bp", 0.9) * bell_env(0.3, 0.6, 1.4), 0.0, 0.7)
    put(b, note(D5, 0.35, 0.8), 0.12, 0.7)
    put(b, note(A5, 0.3, 0.8), 0.12, 0.45)
    return finish_shot(reverb(b, 0.3, 0.15), d, -18)


# ---------------------------------------------------------------- ultimates

@sound("ult_ready.wav")
def ult_ready():
    seq = [(0.0, D5, 0.5, 0.7), (0.09, A5, 0.5, 0.8), (0.18, D6, 0.5, 0.9), (0.27, FS6, 0.9, 1.0), (0.27, A5, 0.9, 0.5), (0.27, D4, 0.9, 0.6)]
    x = melody(1.1, seq, 0.9, 0.28)
    put(x, sweep(white(0.35), ramp(0.35, 1500, 8000), "bp", 1.0) * bell_env(0.35, 0.8, 1.5), 0.0, 0.3)
    return finish_shot(x, 1.4, -14)


def _chord(d, freqs, cut, attack):
    """Soft pad: a few detuned saws per note through a low-pass, slow attack."""
    t = tt(d)
    out = np.zeros(len(t))
    for f in freqs:
        for det in (-0.006, 0.0, 0.007):
            ph = 2 * np.pi * f * (1 + det) * t + rng.uniform(0, 6.28)
            out += sum(np.sin(ph * k) / k for k in range(1, 10))
    out = filt(out, "lp", cut, 2)
    return out / np.std(out) * np.minimum(t / attack, 1.0)


def _ult_start(flavour):
    """Shared shape for the five ultimates: a 0.3 s intake, a hit, then the element blooming out."""
    d = 1.7
    b = padded(d)
    hit = 0.3
    put(b, sweep(white(hit), ramp(hit, 300, 5000, 1.5), "bp", 1.0) * np.linspace(0, 1, n_of(hit)) ** 2.5, 0.0, 0.7)
    put(b, drive(tone(ramp(0.6, 98, 44)) * decay(0.6, 0.55), 2.5), hit, 1.0)
    put(b, white(0.008) * decay(0.008, 0.006, 0.0003), hit, 0.6)
    flavour(b, hit)
    return finish_shot(reverb(b, 0.8, 0.22, 5000), d + 0.3, -12, fade_out=0.15)


@sound("ult_start_earth.wav")
def ult_start_earth():
    def fl(b, hit):
        put(b, modal([98, 147, 233, 311, 466], [1.1, 0.9, 0.6, 0.4, 0.25], [1, 0.8, 0.5, 0.35, 0.2], 1.2), hit, 0.8)   # a stone gong
        r = filt(pink(1.2), "lp", 260, 2) * decay(1.2, 1.1, 0.02)
        put(b, r / np.std(r), hit, 0.35)
        for _ in range(20):
            put(b, rock_grain(150, 700, rng.uniform(0.04, 0.09)), hit + rng.uniform(0.02, 1.0) ** 1.3, rng.uniform(0.1, 0.35))
    return _ult_start(fl)


@sound("ult_start_ice.wav")
def ult_start_ice():
    def fl(b, hit):
        put(b, modal([587, 880, 1175, 1760, 2349, 3520, 4699], [1.2, 1.1, 1.0, 0.8, 0.6, 0.45, 0.3],
                     [1, 0.8, 0.7, 0.5, 0.4, 0.3, 0.2], 1.3), hit, 0.6)
        put(b, crackle(1.0, 90, 2500, 9000, 0.04, density=decay(1.0, 1.2, 0.01)), hit, 0.4)
        put(b, sweep(white(0.8), ramp(0.8, 7000, 2500), "bp", 1.0) * decay(0.8, 0.7, 0.01), hit, 0.35)
    return _ult_start(fl)


@sound("ult_start_air.wav")
def ult_start_air():
    def fl(b, hit):
        fc = np.concatenate([ramp(0.25, 600, 3200), ramp(0.95, 3200, 900)])
        put(b, sweep(white(1.2), fc, "bp", 0.8) * decay(1.2, 1.1, 0.03), hit, 0.9)
        put(b, _chord(1.2, [D4, A4, E5, A5], 2200, 0.08) * decay(1.2, 1.3, 0.05), hit, 0.28)
        put(b, sweep(white(1.0), ramp(1.0, 1400, 2600), "bp", 14.0) * bell_env(1.0, 0.3, 1.2), hit, 0.5)
    return _ult_start(fl)


@sound("ult_start_fire.wav")
def ult_start_fire():
    def fl(b, hit):
        put(b, sweep(white(1.1), ramp(1.1, 4500, 400, 0.6), "lp", 2) * decay(1.1, 1.0, 0.004), hit, 0.9)
        ph = 2 * np.pi * np.cumsum(ramp(0.8, 110, 330)) / SR
        saw = filt(sum(np.sin(ph * k) / k for k in range(1, 10)), "lp", 2200, 2) * bell_env(0.8, 0.5, 1.2)
        put(b, saw, hit, 0.3)
        _pops(b, 30, hit, hit + 1.1, 0.4)
    return _ult_start(fl)


@sound("ult_start_water.wav")
def ult_start_water():
    def fl(b, hit):
        fc = np.concatenate([ramp(0.3, 350, 2400), ramp(0.9, 2400, 700)])
        put(b, sweep(white(1.2), fc, "bp", 0.7) * decay(1.2, 1.1, 0.03), hit, 0.9)   # a wave breaking
        put(b, _chord(1.2, [D4 / 2, A4 / 2, FS4], 900, 0.1) * decay(1.2, 1.3, 0.05), hit, 0.3)
        for _ in range(26):
            f0 = rng.uniform(350, 1400)
            put(b, plip(f0, f0 * 1.9, rng.uniform(0.025, 0.06)), hit + rng.uniform(0.05, 1.15), rng.uniform(0.1, 0.3))
    return _ult_start(fl)


@sound("ult_loop.ogg")
def ult_loop():
    d = 6.0
    t = tt(d)
    drone = np.zeros(len(t))
    for f, a in ((110.0, 0.7), (146.83, 1.0), (146.83 * 1.004, 0.8), (220.0, 0.7), (293.66, 0.45), (440.0, 0.2)):
        f = round(f * d) / d    # whole number of cycles, so the drone meets itself at the loop point
        drone += a * np.sin(2 * np.pi * f * t)
    drone *= 0.75 + 0.25 * np.sin(2 * np.pi * 0.5 * t)
    shimmer = sweep(white(d), wander(d, 0.7, 3500, 6500), "bp", 2.0) * (0.4 + 0.6 * wander(d, 2.0))
    pulse = filt(pink(d), "bp", 500, 1.0) * (0.5 + 0.5 * np.sin(2 * np.pi * 2.0 * t)) ** 2
    return finish_loop(drone / np.std(drone) + 0.3 * shimmer / np.std(shimmer) + 0.35 * pulse / np.std(pulse))


# One loop per element on top of the shared drone above, so each ultimate has its own voice.

@sound("ult_loop_earth.ogg")
def ult_loop_earth():
    """Stone Tide: a rolling rumble with rock knocking and grinding inside it."""
    d = 6.0
    t = tt(d)
    roll = filt(pink(d), "bp", 150, 0.7) * (0.65 + 0.35 * np.sin(2 * np.pi * 3.5 * t) * wander(d, 1.0, 0.4, 1.0))
    grind = sweep(white(d), wander(d, 1.2, 260, 620), "bp", 1.3) * (0.4 + 0.6 * wander(d, 5.0))
    rocks = np.zeros(n_of(d))
    for _ in range(95):
        put(rocks, rock_grain(150, 760, rng.uniform(0.04, 0.1)), rng.uniform(0, d), rng.uniform(0.2, 1.0), True)
    return finish_loop(roll / np.std(roll) + 0.55 * grind / np.std(grind) + 0.65 * rocks / np.std(rocks))


@sound("ult_loop_ice.ogg")
def ult_loop_ice():
    """Whiteout: a thin blizzard wind with crystal ringing in it."""
    d = 7.0
    wind = sweep(white(d), wander(d, 0.5, 1400, 3200), "bp", 1.6) * (0.5 + 0.5 * wander(d, 1.2))
    whistle = sweep(white(d), wander(d, 0.4, 2600, 3600), "bp", 18.0) * wander(d, 0.7)
    bells = np.zeros(n_of(d))
    for _ in range(26):
        f = [1174.66, 1760.0, 2349.32, 2637.02, 3520.0][rng.integers(5)]
        put(bells, modal([f, f * 2.01, f * 3.02], [0.9, 0.5, 0.25], [1, 0.4, 0.2], 1.0), rng.uniform(0, d), rng.uniform(0.25, 0.9), True)
    ticks = crackle(d, 28, 3500, 9000, 0.02, wrap=True)
    return finish_loop(wind / np.std(wind) + 0.35 * whistle / np.std(whistle) + 0.4 * bells / np.std(bells) + 0.3 * ticks / np.std(ticks))


@sound("ult_loop_air.ogg")
def ult_loop_air():
    """Eye of the Storm: a wide roar that turns round you about once a second."""
    d = 6.0
    t = tt(d)
    turn = 0.5 + 0.5 * np.sin(2 * np.pi * 1.0 * t)
    roar = filt(pink(d), "bp", 380, 0.6) * (0.55 + 0.45 * turn)
    sweep_air = sweep(white(d), 700.0 * (1700.0 / 700.0) ** turn, "bp", 1.0) * (0.45 + 0.55 * turn)
    howl = sweep(white(d), wander(d, 0.5, 900, 1350), "bp", 15.0) * (0.3 + 0.7 * wander(d, 0.8))
    return finish_loop(roar / np.std(roar) + 0.7 * sweep_air / np.std(sweep_air) + 0.3 * howl / np.std(howl))


@sound("ult_loop_fire.ogg")
def ult_loop_fire():
    """Phoenix: a rush of flame with wing beats in it."""
    d = 4.0
    t = tt(d)
    x = _jet(d, 2800, 18.0, 110.0, 0.45) * (0.6 + 0.4 * np.sin(2 * np.pi * 2.5 * t) ** 2)
    _pops(x, 46, 0, d, 2.0 * np.std(x), True)
    return finish_loop(x)


@sound("ult_loop_water.ogg")
def ult_loop_water():
    """Eight Arms: a deep surge, like water heaving in a cave, with the stream on top."""
    d = 6.0
    t = tt(d)
    heave = 0.35 + 0.65 * np.sin(2 * np.pi * 0.5 * t) ** 2
    surge = sweep(white(d), 260.0 * (900.0 / 260.0) ** heave, "bp", 0.9) * heave
    return finish_loop(surge / np.std(surge) + 0.55 * _stream(d, 800, 1700, 5.0))


@sound("ult_guard.wav")
def ult_guard():
    """The eight arms snap together into a shield: a wet clap that closes downward."""
    d = 0.6
    b = padded(d)
    put(b, sweep(white(0.14), ramp(0.14, 900, 2800), "bp", 1.0) * bell_env(0.14, 0.8, 1.5), 0.0, 0.7)
    put(b, filt(white(0.1), "bp", 1300, 0.7) * decay(0.1, 0.07, 0.001), 0.12, 0.9)
    put(b, drive(tone(ramp(0.25, 230, 90)) * decay(0.25, 0.22), 1.6), 0.12, 0.9)
    for _ in range(7):
        f = rng.uniform(420, 1000)
        put(b, plip(f, f * 1.8, 0.035), rng.uniform(0.16, 0.5), rng.uniform(0.15, 0.35))
    return finish_shot(b, d, -15)


# Eight Arms, aimed: an arm is thrown, cracks onto its hold, hauls her; the idle arms slam down.

@sound("ult_water_throw.wav")
def ult_water_throw():
    """A heavy arm of water lashed out: a whoosh that opens up and is gone, with a whip at its end."""
    d = 0.46
    b = padded(d)
    w = 0.34
    fc = np.concatenate([ramp(0.12, 420, 2700), ramp(w - 0.12, 2700, 1150)])
    put(b, sweep(white(w), fit(fc, w), "bp", 0.9) * bell_env(w, 0.32, 1.4), 0.0, 1.0)
    put(b, sweep(pink(0.26), ramp(0.26, 260, 620), "bp", 1.0) * bell_env(0.26, 0.3, 1.2), 0.0, 0.55)   # its weight
    put(b, sweep(white(0.07), ramp(0.07, 2600, 5200), "bp", 2.0) * bell_env(0.07, 0.7, 1.6), 0.10, 0.7)
    for _ in range(6):
        f = rng.uniform(600, 1400)
        put(b, plip(f, f * 1.9, 0.03), rng.uniform(0.14, 0.38), rng.uniform(0.1, 0.25))
    return finish_shot(b, d, -16)


@sound("ult_water_latch.wav")
def ult_water_latch():
    """It hits rock and grips: a wet crack, the slap of the pad, and the suckers drawing tight."""
    d = 0.5
    b = padded(d)
    put(b, filt(white(0.05), "hp", 2200, 2) * decay(0.05, 0.03, 0.0005), 0.0, 1.0)
    put(b, filt(white(0.12), "bp", 1250, 0.7) * decay(0.12, 0.085, 0.001), 0.004, 1.0)
    put(b, drive(tone(ramp(0.2, 250, 88)) * decay(0.2, 0.17, 0.001), 1.8), 0.0, 0.9)
    for k in range(3):    # suckers
        f = rng.uniform(620, 900)
        put(b, tone(ramp(0.035, f, f * 0.45)) * decay(0.035, 0.035, 0.001), 0.055 + 0.032 * k, 0.5 - 0.12 * k)
    for _ in range(7):
        f = rng.uniform(500, 1200)
        put(b, plip(f, f * 1.9, 0.035), rng.uniform(0.12, 0.42), rng.uniform(0.1, 0.3))
    return finish_shot(b, d, -14.5)


@sound("ult_water_haul.ogg")
def ult_water_haul():
    """Hauled: the arm stands taut and hums under the load, water rushing along it."""
    d = 4.0
    ph = loop_phase(118.0 * (1.0 + 0.05 * (wander(d, 2.0) - 0.5)))
    hum = (np.sin(ph) + 0.6 * np.sin(2 * ph) + 0.35 * np.sin(3 * ph) + 0.2 * np.sin(5 * ph)) * (0.55 + 0.45 * wander(d, 7.0))
    strain = sweep(white(d), wander(d, 1.5, 430, 680), "bp", 9.0) * (0.3 + 0.7 * wander(d, 4.0))
    rush = filt(white(d), "hp", 3000, 2) * (0.6 + 0.4 * wander(d, 11.0))
    return finish_loop(_stream(d, 1200, 2500, 15.0) + 0.6 * hum / np.std(hum) + 0.5 * strain / np.std(strain) + 0.35 * rush / np.std(rush))


@sound("ult_water_slam.wav")
def ult_water_slam():
    """The idle arms slap the ground together: a deep wet thud, a few hits apart, and the spray."""
    d = 0.95
    b = padded(d)
    put(b, drive(tone(ramp(0.38, 135, 46)) * decay(0.38, 0.34, 0.001), 2.0), 0.0, 1.0)
    for k in range(4):    # not quite at once: they are several
        at = [0.0, 0.018, 0.041, 0.07][k]
        put(b, filt(white(0.14), "bp", rng.uniform(650, 1300), 0.8) * decay(0.14, 0.1, 0.001), at, 0.85 - 0.15 * k)
    put(b, sweep(white(0.75), ramp(0.75, 3200, 900), "bp", 0.8) * decay(0.75, 0.55, 0.02), 0.03, 0.5)
    for _ in range(16):
        f = rng.uniform(450, 1400)
        put(b, plip(f, f * 1.9, rng.uniform(0.025, 0.045)), rng.uniform(0.18, 0.85), rng.uniform(0.1, 0.3))
    return finish_shot(b, d, -13)


# ---------------------------------------------------------------- thrown into the air by your own ability

def _launch(d, lo, hi, thump):
    """Shared shape: a push from below and the air rushing past on the way up."""
    b = padded(d)
    put(b, drive(tone(ramp(0.2, thump, thump * 0.5)) * decay(0.2, 0.17), 1.8), 0.0, 0.8)
    put(b, sweep(white(d), ramp(d, lo, hi, 0.7), "bp", 0.9) * bell_env(d, 0.18, 1.5), 0.0, 1.0)
    return b


@sound("launch_earth.wav")
def launch_earth():
    d = 0.7
    b = _launch(d, 260, 1500, 120)
    f = 185.0
    put(b, modal([f, f * 1.71, f * 2.55], [0.2, 0.13, 0.08], [1, 0.7, 0.4], 0.25), 0.0, 0.7)
    for _ in range(9):   # grit left behind
        put(b, rock_grain(300, 1100, rng.uniform(0.02, 0.05)), rng.uniform(0.03, 0.45), rng.uniform(0.1, 0.3))
    return finish_shot(b, d, -15)


@sound("launch_water.wav")
def launch_water():
    d = 0.75
    b = _launch(d, 420, 2600, 105)
    for k in range(10):   # drops streaming off, rising with you
        f = 420 + 95 * k
        put(b, plip(f, f * 1.9, 0.04), 0.06 + 0.055 * k, 0.35 - 0.02 * k)
    return finish_shot(b, d, -16)


@sound("launch_fire.wav")
def launch_fire():
    d = 0.75
    b = _launch(d, 350, 3000, 110)
    flame = sweep(white(d), ramp(d, 2600, 600), "lp", 2) * decay(d, 0.6, 0.02)
    put(b, flame / np.std(flame), 0.0, 0.25)
    _pops(b, 16, 0.05, 0.6, 0.4)
    return finish_shot(b, d, -15)


@sound("ult_end.wav")
def ult_end():
    d = 0.9
    b = padded(d)
    f = ramp(0.7, 440, 73, 0.7)
    put(b, (tone(f) + 0.4 * tone(f * 1.5)) * decay(0.7, 0.7, 0.01), 0.0, 0.8)
    put(b, sweep(white(0.7), ramp(0.7, 5000, 400), "bp", 0.9) * decay(0.7, 0.6, 0.01), 0.0, 0.7)
    return finish_shot(reverb(b, 0.5, 0.2), d + 0.2, -16, fade_out=0.1)


@sound("ult_fire_apex.wav")
def ult_fire_apex():
    d = 0.6
    b = padded(d)
    put(b, sweep(white(0.5), ramp(0.5, 2500, 7000), "bp", 1.5) * bell_env(0.5, 0.6, 1.3), 0.0, 0.7)
    put(b, _chord(0.5, [A4, E5, A5], 3000, 0.1) * bell_env(0.5, 0.6, 1.0), 0.0, 0.25)
    return finish_shot(b, d, -17)


@sound("ult_fire_dive.wav")
def ult_fire_dive():
    d = 1.0
    b = padded(d)
    put(b, sweep(white(0.95), ramp(0.95, 3800, 700), "bp", 6.0) * np.linspace(0.2, 1, n_of(0.95)) ** 1.5, 0.0, 0.8)
    roar = sweep(pink(0.95), ramp(0.95, 500, 2500), "lp", 2) * np.linspace(0.1, 1, n_of(0.95)) ** 2
    put(b, roar / np.std(roar), 0.0, 0.5)
    return finish_shot(b, d, -14, fade_out=0.03)


@sound("ult_impact.wav")
def ult_impact():
    d = 2.2
    return finish_shot(reverb(_explosion(d, 90, 0.9, 1.0, 50), 1.0, 0.22, 3000), d + 0.3, -11, fade_out=0.2)


# ---------------------------------------------------------------- ambience beds (stereo)

def stereo(make):
    """Two takes of the same recipe (different noise): wide, with nothing that jumps from side to side."""
    a = make()
    c = make()
    return np.stack([a, c], axis=1)


@sound("amb_sunwash.ogg")
def amb_sunwash():
    d = 24.0
    swell = wander(d, 0.12) ** 1.5
    gust = wander(d, 0.2) ** 3

    def side():
        low = sweep(pink(d), wander(d, 0.15, 300, 800), "bp", 0.5) * (0.5 + 0.5 * swell)
        sand = sweep(white(d), wander(d, 0.3, 2800, 4800), "bp", 1.0) * gust    # sand hissing over rock
        return low / np.std(low) + 0.3 * sand / (np.std(sand) + 1e-9)
    return finish_loop(stereo(side), -24)


@sound("amb_duskwater.ogg")
def amb_duskwater():
    d = 24.0
    lap = wander(d, 0.35) ** 2
    t = tt(d)
    chirp_gate = (np.sin(2 * np.pi * 1.5 * t) > 0.55) * wander(d, 0.1) ** 2    # insects, in bursts

    def side():
        water = sweep(pink(d), wander(d, 0.4, 500, 1400), "bp", 0.7) * (0.35 + 0.65 * lap)
        bugs = np.sin(2 * np.pi * rng.uniform(4300, 4700) * t) * (0.5 + 0.5 * np.sin(2 * np.pi * 19 * t)) * chirp_gate
        bugs = filt(bugs, "lp", 6000, 2)
        drips = np.zeros(n_of(d))
        for _ in range(14):
            f0 = rng.uniform(600, 1500)
            put(drips, plip(f0, f0 * 1.9, 0.04), rng.uniform(0, d), rng.uniform(0.3, 0.8), True)
        drips = reverb(drips, 1.2, 0.8, 5000, wrap=True)
        air = filt(pink(d), "bp", 250, 0.6)
        return water / np.std(water) + 0.06 * bugs + 0.9 * drips + 0.4 * air / np.std(air)
    return finish_loop(stereo(side), -24)


@sound("amb_cloudrest.ogg")
def amb_cloudrest():
    d = 24.0
    gust = wander(d, 0.18) ** 1.5

    def side():
        wind = sweep(pink(d), wander(d, 0.25, 450, 1300), "bp", 0.8) * (0.35 + 0.65 * gust)
        whistle = sweep(white(d), wander(d, 0.2, 700, 1100), "bp", 12.0) * gust ** 3
        bells = np.zeros(n_of(d))
        for _ in range(9):    # far-off wind chimes
            f = rng.choice([D5, E5, FS5, A5, B5, D6])
            put(bells, modal([f, f * 2.76, f * 5.4], [2.5, 1.4, 0.6], [1, 0.35, 0.15], 2.6), rng.uniform(0, d), rng.uniform(0.3, 0.8), True)
        bells = reverb(bells, 2.0, 0.9, 4000, wrap=True)
        return wind / np.std(wind) + 0.35 * whistle / (np.std(whistle) + 1e-9) + 0.22 * bells / (np.std(bells) + 1e-9)
    return finish_loop(stereo(side), -24)


# ---------------------------------------------------------------- run

def main():
    global rng
    os.makedirs(OUT, exist_ok=True)
    only = sys.argv[1:]
    for name, fn in SOUNDS.items():
        if only and not any(name.startswith(p) for p in only):
            continue
        rng = np.random.default_rng(zlib.crc32(name.encode()))
        x = fn()
        path = os.path.join(OUT, name)
        if name.endswith(".ogg"):
            write_ogg(path, x, 6 if x.ndim == 2 else 5)
        else:
            write_wav(path, x)
        print("%-26s %6.2f s  peak %5.1f dB" % (name, len(x) / SR, 20 * np.log10(np.max(np.abs(x)) + 1e-12)))


if __name__ == "__main__":
    main()

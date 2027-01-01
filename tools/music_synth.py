"""Composes and renders the game's music: three themes, each as a home-screen loop and an in-game loop.

    python tools/music_synth.py                          # render the game's music, theme B, into assets/audio/
    python tools/music_synth.py b_game                   # only names that start with one of these
    python tools/music_synth.py --unshipped <folder>     # render themes A and C instead, into that folder
    python tools/music_synth.py --preview <folder>       # also write music-option-<theme>.mp3 there
    python tools/music_synth.py --check                  # only the score check, of all six; no audio

The game ships theme B ("Downhill"). A and C were the other candidates: their scores stay here,
their audio does not (MUSIC in scripts/audio/sound_table.gd says which files the game plays).

Like every other sound in the game this is written from scratch with numpy: no samples, no
recordings, no sound libraries, and the tunes were written for this project.

How it is put together:
  instruments   plucked strings, piano, mallets and bells are modal models (each partial of the
                struck or plucked body rings and dies at its own rate); flute and lead are one
                continuous voice per phrase (glide, vibrato, breath); strings and pads are
                detuned band-limited saws through a moving filter; drums are swept sines + noise
  score         notes per track in beats, written below per theme, with played-in timing and velocity
  mix           every track is set to a loudness (so levels mean something), then EQ, pan, reverb
                and echo sends, and a dip on each kick
  master        compression, limiter, loudness target

Everything is circular: note tails, reverb, echo and the master run round the end of the loop
into its start, so the loop has no seam.
"""
import itertools
import os
import subprocess
import sys
import zlib

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from audio_synth import OUT, SR, write_ogg, write_wav   # noqa: E402

HOME_LUFS = -16.0
GAME_LUFS = -18.0          # the in-game mixes are denser, and sit lower still in sound_table.gd
PEAK_DB = -1.5
OGG_QUALITY = 4
rng = np.random.default_rng(0)

NAMES = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}


def midi(name):
    """"F#4" -> 66"""
    step = NAMES[name[0]] + name.count("#") - name[1:].count("b")
    return step + 12 * (int(name.lstrip("ABCDEFG#b")) + 1)


def pc(name):
    return (NAMES[name[0]] + name.count("#") - name[1:].count("b")) % 12


def hz(m):
    return 440.0 * 2 ** ((m - 69) / 12)


def n_of(s):
    return int(round(s * SR))


def db(x):
    return 20 * np.log10(np.maximum(x, 1e-12))


def amp(d):
    return 10 ** (d / 20)


# ---------------------------------------------------------------- filters

def spectrum_gain(x, gain_of_f):
    """Filter a whole (circular) signal by a gain curve over frequency. Mono or stereo."""
    f = np.fft.rfftfreq(len(x), 1 / SR)
    g = gain_of_f(np.maximum(f, 1e-3))
    if x.ndim == 2:
        g = g[:, None]
    return np.fft.irfft(np.fft.rfft(x, axis=0) * g, len(x), axis=0)


def lp(f, fc, order=2):
    return 1 / np.sqrt(1 + (f / fc) ** (2 * order))


def hp(f, fc, order=2):
    return 1 / np.sqrt(1 + (fc / f) ** (2 * order))


def bell(f, fc, gain_db, octaves=1.0):
    return amp(gain_db * np.exp(-0.5 * (np.log2(f / fc) / (octaves / 2)) ** 2))


def shelf(f, fc, gain_db):
    """High shelf; negative gain darkens."""
    return amp(gain_db / (1 + (fc / f) ** 2))


def short(x, gain_of_f, pad=2048):
    """spectrum_gain for a one-shot (padded so that nothing wraps)."""
    y = spectrum_gain(np.concatenate([x, np.zeros(pad)]), gain_of_f)
    return y[:len(x)]


def moving_filter(x, fc, order=2, res=0.0, win=2048):
    """Low-pass whose cutoff moves: fc holds one value per sample. Overlapping windows."""
    hop = win // 4
    pad = np.concatenate([np.zeros(win), x, np.zeros(2 * win)])
    w = np.hanning(win + 1)[:-1]
    count = (len(pad) - win) // hop
    idx = np.arange(win)[None, :] + hop * np.arange(count)[:, None]
    centre = np.clip(hop * np.arange(count) + win // 2 - win, 0, len(x) - 1)
    c = fc[centre][:, None]
    f = np.maximum(np.fft.rfftfreq(win, 1 / SR), 1.0)[None, :]
    g = lp(f, c, order)
    if res:
        g = g * (1 + res * np.exp(-0.5 * (np.log2(f / c) / 0.25) ** 2))
    y = np.fft.irfft(np.fft.rfft(pad[idx] * w, axis=1) * g, win, axis=1) * w
    out = np.zeros(len(pad))
    for k in range(4):                      # frames k, k+4, ... do not overlap: add them in one go
        block = y[k::4].reshape(-1)
        out[k * hop:k * hop + len(block)] += block
    return out[win:win + len(x)] / 1.5


def noise(n):
    return rng.standard_normal(n)


def band_noise(n, lo, hi, order=2):
    return short(noise(n), lambda f: hp(f, lo, order) * lp(f, hi, order))


def wobble(n, rate):
    """Smooth random curve, about -1..1."""
    k = max(4, int(n / SR * rate) + 4)
    return np.interp(np.linspace(0, k - 1, n), np.arange(k), np.clip(noise(k) * 0.5, -1, 1))


def saw(freq, phase):
    """Band-limited saw (polyBLEP). freq: one value per sample."""
    dt = freq / SR
    p = (np.cumsum(dt) + phase) % 1.0
    y = 2 * p - 1
    a = p < dt
    t = p[a] / dt[a]
    y[a] -= t + t - t * t - 1
    b = p > 1 - dt
    t = (p[b] - 1) / dt[b]
    y[b] -= t * t + t + t + 1
    return y


# ---------------------------------------------------------------- struck and plucked instruments
# voice(midi, seconds, velocity 0..1) -> mono samples

def release(x, held, rel):
    """Let go after `held` seconds: fade over rel."""
    n = min(len(x), n_of(held + 4 * rel))
    x = x[:n].copy()
    h = n_of(held)
    if h < n:
        x[h:] *= np.exp(-np.arange(n - h) / (rel * SR))
        m = min(200, n - h)
        x[-m:] *= np.linspace(1, 0, m)
    return x


def partials(rows, seconds):
    """Sum of decaying sines. rows: (frequency, amplitude, t60, phase)."""
    n = n_of(seconds)
    out = np.zeros(n)
    top = max(abs(a) for _, a, _, _ in rows)
    for f, a, t60, ph in rows:
        if f > 16000 or abs(a) < top * 1e-4:
            continue
        m = min(n, n_of(t60 * 1.15))
        t = np.arange(m) / SR
        y = a * np.sin(2 * np.pi * f * t + ph) * np.exp(-6.908 * t / t60)
        tail = min(m, 400)
        y[-tail:] *= np.linspace(1, 0, tail)
        out[:m] += y
    return out


def string(m, held, vel, ring=3.0, pick=0.18, bright=2600.0, stiff=0.00008, rel=0.12, click=0.05, roll=1.1):
    """Plucked string: where it is plucked thins some partials, high ones die first, a harder
    pluck is brighter, and the two planes the string swings in are a hair apart in pitch."""
    f0 = hz(m)
    t0 = ring * (220 / f0) ** 0.35
    fc = bright * (0.45 + 0.9 * vel)
    rows = []
    for k in range(1, 46):
        f = k * f0 * np.sqrt(1 + stiff * k * k)
        if f > 12000:
            break
        a = abs(np.sin(np.pi * k * pick)) / k ** roll * lp(f, fc, 1.5)
        t60 = t0 / (1 + 0.16 * (k - 1) + (f / 3800) ** 2)
        rows.append((f, a * 0.65, t60 * 0.75, 0.0))
        rows.append((f * 1.00045, a * 0.35, t60 * 1.3, rng.uniform(0, 1)))
    x = partials(rows, min(held + 4 * rel, t0 * 1.2, 6.0))
    c = n_of(0.02)
    x[:c] += click * vel * short(noise(c), lambda f: hp(f, 500) * lp(f, 4000)) * np.linspace(1, 0, c) ** 2 * np.max(np.abs(x))
    x[:30] *= np.linspace(0, 1, 30)
    return vel * release(x, held, rel)


def guitar(m, held, vel):
    x = string(m, held, vel, 3.2, 0.17, 3400, rel=0.10, click=0.08, roll=1.0)
    # the wooden body
    return short(x, lambda f: bell(f, 110, 4, 0.5) * bell(f, 215, 4, 0.5) * bell(f, 420, 1, 0.6) * shelf(f, 6000, -4))


def harp(m, held, vel):
    return string(m, held + 1.6, vel, 4.2, 0.31, 3600, stiff=0.00003, rel=0.5, click=0.03, roll=1.1)


def pizz(m, held, vel):
    """Plucked double bass: short, round, and with enough second harmonic for small speakers."""
    x = string(m, min(held, 0.9), vel, 1.9, 0.30, 800, rel=0.13, click=0.05, roll=1.0)
    return np.tanh(1.6 * x / (np.max(np.abs(x)) + 1e-9)) * vel


def piano(m, held, vel):
    """Felt piano: three strings a note, a soft hammer, quick first decay then a long quiet one."""
    f0 = hz(m)
    t0 = 7.0 * (220 / f0) ** 0.55
    fc = (900 + 2000 * vel) * (f0 / 300) ** 0.35
    stiff = 0.00012 * (f0 / 220) ** 1.2
    rows = []
    for k in range(1, 34):
        f = k * f0 * np.sqrt(1 + stiff * k * k)
        if f > 9000:
            break
        a = (0.15 + abs(np.sin(np.pi * k / 8.3))) / k ** 0.9 * lp(f, fc, 1.5)
        t60 = t0 / (1 + 0.13 * (k - 1) + (f / 3500) ** 2)
        for cents, share, slow in ((-0.5, 0.45, 0.4), (0.3, 0.33, 0.55), (0.9, 0.22, 1.2)):
            rows.append((f * 2 ** (cents / 1200), a * share, t60 * slow, rng.uniform(-0.3, 0.3)))
    x = partials(rows, min(held + 0.6, 6.5))
    top = np.max(np.abs(x))
    c = n_of(0.05)
    thump = short(noise(c), lambda f: hp(f, 80) * lp(f, 420, 2)) * np.exp(-np.arange(c) / (0.012 * SR))
    x[:c] += 0.10 * top * thump / (np.max(np.abs(thump)) + 1e-9)
    a = n_of(0.004)
    x[:a] *= np.sin(np.linspace(0, np.pi / 2, a)) ** 2
    return vel * release(x, held + 0.05, 0.16)


def bar_voice(ratios, t60s, amps, hard, thud):
    def voice(m, held, vel):
        f0 = hz(m)
        scale = (330 / f0) ** 0.45
        rows = [(f0 * r, a * (vel ** (0.25 * i * hard)), t * scale, 0.0)
                for i, (r, t, a) in enumerate(zip(ratios, t60s, amps))]
        x = partials(rows, min(6.0, max(t60s) * scale * 1.15))
        c = n_of(0.012)
        x[:c] += thud * vel * short(noise(c), lambda f: hp(f, 250) * lp(f, 2600)) * np.linspace(1, 0, c) ** 2
        x[:24] *= np.linspace(0, 1, 24)
        return x * vel
    return voice


marimba = bar_voice((1, 3.93, 9.3), (1.3, 0.34, 0.10), (1, 0.34, 0.13), 1.3, 0.14)
kalimba = bar_voice((1, 1.9985, 2.997, 5.42, 8.9), (1.9, 0.9, 0.6, 0.28, 0.08), (1, 0.34, 0.16, 0.20, 0.08), 1.1, 0.09)
glock = bar_voice((1, 2.756, 5.404), (2.4, 1.1, 0.3), (1, 0.20, 0.06), 1.5, 0.015)
soft_bell = bar_voice((0.5, 1, 1.5, 2.0, 2.997, 4.1), (3.5, 4.5, 1.6, 2.2, 1.2, 0.5), (0.10, 1, 0.04, 0.24, 0.06, 0.04), 1.2, 0.0)


def synth_pluck(m, held, vel):
    """Detuned saws with a filter that snaps shut."""
    n = n_of(min(held, 0.5) + 0.35)
    t = np.arange(n) / SR
    f = np.full(n, hz(m))
    x = sum(saw(f * 2 ** (c / 1200), rng.uniform()) for c in (-6, 0, 7)) / 3
    fc = 350 + (1500 + 3300 * vel) * np.exp(-t / 0.085) + hz(m) * 1.2
    x = moving_filter(x, fc, 2, 0.5, 1024) * np.exp(-t / 0.20)
    x[:60] *= np.linspace(0, 1, 60)
    return vel * release(x, min(held, 0.5), 0.07)


def synth_bass(m, held, vel):
    n = n_of(held + 0.12)
    t = np.arange(n) / SR
    f0 = hz(m)
    f = np.full(n, f0)
    x = 0.5 * saw(f, 0.0) + 0.5 * saw(f * 1.004, 0.3)
    x = moving_filter(x, 180 + f0 + (500 + 700 * vel) * np.exp(-t / 0.10), 2, 0.4)
    x = np.tanh(1.8 * x) * 0.6 + 0.75 * np.sin(2 * np.pi * f0 * t)
    x *= np.minimum(t / 0.004, 1) * np.exp(-t / 0.9)
    return vel * release(x, held, 0.03)


def sub(m, held, vel):
    """Round bass: a sine with a little warmth, slow edges."""
    n = n_of(held + 0.5)
    t = np.arange(n) / SR
    f0 = hz(m)
    x = np.sin(2 * np.pi * f0 * t) + 0.45 * np.sin(4 * np.pi * f0 * t + 0.5) + 0.20 * np.sin(6 * np.pi * f0 * t) + 0.08 * np.sin(8 * np.pi * f0 * t)
    x *= np.minimum(t / 0.06, 1) * (0.55 + 0.45 * np.exp(-t / 1.2))
    return vel * release(x, held, 0.12)


# ---------------------------------------------------------------- sustained instruments

def ensemble(cut, attack, rel, unison, cents, vib, swell, octave=0.0, shape=None):
    """Section of detuned saw players, each with its own drift and vibrato, spread left to right."""
    def voice(m, held, vel):
        n = n_of(held + rel * 1.8)
        t = np.arange(n) / SR
        f0 = hz(m)
        out = np.zeros((n, 2))
        for i in range(unison):
            spread = (i / (unison - 1)) * 2 - 1
            c = spread * cents + 2.0 * wobble(n, 1.2)
            c = c + vib * np.sin(2 * np.pi * rng.uniform(4.9, 5.7) * t + rng.uniform(0, 6)) * np.minimum(t / 0.8, 1)
            f = f0 * 2 ** (c / 1200)
            y = saw(f, rng.uniform())
            if octave:
                y = y + octave * np.sin(np.pi * np.cumsum(f) / SR * 2 + rng.uniform(0, 6))
            p = spread * 0.85 * (1 if i % 2 else -1)
            out[:, 0] += y * np.sqrt((1 - p) / 2)
            out[:, 1] += y * np.sqrt((1 + p) / 2)
        env = np.minimum(t / attack, 1)
        env = env * env * (3 - 2 * env)
        mid = np.sin(np.pi * np.clip(t / max(held, 0.1), 0, 1))
        fc = cut * (0.6 + 0.5 * vel) * (f0 / 300) ** 0.25 * (0.65 + 0.35 * env + swell * mid)
        for s in range(2):
            out[:, s] = moving_filter(out[:, s], fc, 1.6)
        if shape is not None:
            out = np.stack([short(out[:, s], shape) for s in range(2)], axis=1)
        h = n_of(held)
        fade = np.ones(n)
        k = np.clip((np.arange(n) - h) / (n - h), 0, 1)
        fade = (0.5 + 0.5 * np.cos(np.pi * k)) ** 1.5
        return out * (env * fade * (0.85 + 0.15 * mid) * vel / unison ** 0.5)[:, None]
    return voice


strings = ensemble(2300, 0.45, 0.7, 5, 7, 5, 0.35)
warm_pad = ensemble(900, 1.1, 1.6, 5, 11, 2, 0.5, 0.5)
bright_pad = ensemble(1500, 0.35, 0.8, 5, 12, 2, 0.3, 0.4)
choir = ensemble(2600, 0.9, 1.4, 6, 9, 7, 0.2, 0.3,
                 lambda f: 0.12 + bell(f, 480, 12, 0.7) / 4 + 0.6 * np.exp(-0.5 * (np.log2(f / 900) / 0.3) ** 2)
                 + 0.25 * np.exp(-0.5 * (np.log2(f / 2600) / 0.25) ** 2))


def line(kind):
    """One player, one note at a time: notes that touch are slurred in a single breath.
    Returns render(notes, seconds per beat) -> list of (start second, samples)."""
    def render(notes, spb):
        notes = sorted(notes)
        phrases = [[notes[0]]]
        for nt in notes[1:]:
            last = phrases[-1][-1]
            if nt[0] - (last[0] + last[1]) < 0.06:
                phrases[-1].append(nt)
            else:
                phrases.append([nt])
        return [(ph[0][0] * spb, phrase(ph, spb)) for ph in phrases]

    def phrase(ph, spb):
        t0 = ph[0][0]
        rel = {"flute": 0.16, "cello": 0.35, "lead": 0.22}[kind]
        glide = {"flute": 0.028, "cello": 0.06, "lead": 0.045}[kind]
        attack = {"flute": 0.06, "cello": 0.16, "lead": 0.025}[kind]
        n = n_of((ph[-1][0] + ph[-1][1] - t0) * spb + rel * 3)
        t = np.arange(n) / SR
        pitch = np.zeros(n)
        loud = np.zeros(n)
        vib = np.zeros(n)
        cur = ph[0][2] - (0.35 if kind == "flute" else 0.0)
        for i, (at, dur, m, vel) in enumerate(ph):
            a = n_of((at - t0) * spb)
            b = n if i == len(ph) - 1 else n_of((ph[i + 1][0] - t0) * spb)
            tt = np.arange(b - a) / SR
            k = np.exp(-tt / glide)
            pitch[a:b] = m + (cur - m) * k
            cur = m
            held = dur * spb
            # each note leans in and relaxes; a slurred one only dips
            shape = 0.78 + 0.22 * np.sin(np.pi * np.clip(tt / max(held, 0.05), 0, 1)) ** 0.7
            dip = 1 - (0.22 if i else 0.0) * np.exp(-tt / 0.03)
            loud[a:b] = vel * shape * dip
            vib[a:b] = np.clip((tt - 0.22) / 0.45, 0, 1) * (1 if held > 0.3 else 0.3)
        end = n_of((ph[-1][0] + ph[-1][1] - t0) * spb)
        env = np.minimum(t / attack, 1) ** 1.5
        env[end:] *= np.exp(-np.arange(n - end) / (rel * SR / 2.2))
        env[-300:] *= np.linspace(1, 0, 300)
        sm = n_of(0.012)
        loud = np.convolve(np.concatenate([np.full(sm, loud[0]), loud, np.full(sm, loud[-1])]), np.ones(sm) / sm, "same")[sm:-sm]
        rate = 5.1 + 0.3 * wobble(n, 1.0)
        sway = np.sin(2 * np.pi * np.cumsum(rate) / SR)
        cents = vib * sway * {"flute": 11, "cello": 14, "lead": 12}[kind] + 3 * wobble(n, 2)
        freq = hz(pitch) * 2 ** (cents / 1200)
        ph0 = 2 * np.pi * np.cumsum(freq) / SR
        out = np.zeros(n)
        if kind == "flute":
            level = loud * (1 + 0.10 * vib * np.sin(2 * np.pi * np.cumsum(rate) / SR + 0.8))
            for k, a, tilt in ((1, 1, 0), (2, 0.42, 0.8), (3, 0.20, 1.5), (4, 0.07, 2), (5, 0.035, 2.4), (6, 0.015, 3)):
                out += a * level ** (1 + tilt) * np.sin(k * ph0 + 0.4 * k)
            air = short(noise(n), lambda f: lp(f, 260, 1))
            air /= np.std(air)
            high = band_noise(n, 2500, 7000, 1)
            chiff = np.exp(-t / 0.05)
            out += (0.035 + 0.16 * chiff) * air * np.sin(ph0) * level + (0.006 + 0.02 * chiff) * high / np.std(high) * level
        else:
            voices = (0,) if kind == "cello" else (-5, 0, 6)
            cut = 1300.0 if kind == "cello" else 2300.0
            for c in voices:
                p = ph0 * 2 ** (c / 1200) + rng.uniform(0, 6)
                for k in range(1, 22):
                    top = np.max(freq) * k
                    if top > 9000:
                        break
                    fc = cut * (0.45 + 0.75 * loud)
                    g = lp(freq * k, fc, 1.5)
                    body = 1.0
                    if kind == "cello":
                        body = 0.6 + 0.9 * np.exp(-0.5 * (np.log2(freq * k / 280) / 0.5) ** 2)
                    out += np.sin(k * p) / k * g * body / len(voices)
            out *= loud
        return out * env
    render.is_line = True
    return render


flute, cello, lead = line("flute"), line("cello"), line("lead")


# ---------------------------------------------------------------- drums: voice(hit, seconds, velocity)

def skin(f0, drop, t60, tone=0.35, click=0.3, ratios=(1, 1.59, 2.14, 2.65)):
    """Drum head: modes of a membrane, pitch falling a little after the hit, and the slap."""
    def voice(_m, _held, vel):
        n = n_of(t60 * 1.1)
        t = np.arange(n) / SR
        f = f0 * (1 + drop * vel * np.exp(-t / 0.03)) * rng.uniform(0.99, 1.01)
        p = 2 * np.pi * np.cumsum(f) / SR
        x = np.zeros(n)
        for i, r in enumerate(ratios):
            x += tone ** i * np.sin(r * p) * np.exp(-6.9 * t / (t60 / (1 + 0.9 * i)))
        c = n_of(0.03)
        x[:c] += click * vel * band_noise(c, 300, 3500) * np.exp(-np.arange(c) / (0.006 * SR))
        x[:20] *= np.linspace(0, 1, 20)
        x[-400:] *= np.linspace(1, 0, 400)
        return x * vel
    return voice


frame = skin(78, 0.35, 0.55, 0.28, 0.22)
kick = skin(49, 2.6, 0.42, 0.06, 0.5, (1, 2))
soft_kick = skin(52, 1.0, 0.38, 0.08, 0.15, (1, 2))
tom_lo, tom_mid, tom_hi = skin(92, 0.3, 0.55), skin(128, 0.3, 0.45), skin(172, 0.3, 0.38)


def dust(lo, hi, rise, fall, order=2, grit=0.0):
    """A burst of filtered noise: shakers, brushes, hats."""
    def voice(_m, _held, vel):
        n = n_of(rise + fall * 5)
        t = np.arange(n) / SR
        env = np.where(t < rise, (t / max(rise, 1e-4)) ** 1.5, np.exp(-(t - rise) / fall))
        x = band_noise(n, lo * (0.9 + 0.2 * vel), hi * rng.uniform(0.95, 1.05), order)
        if grit:
            x *= 1 + grit * np.abs(wobble(n, 300))
        x[-100:] *= np.linspace(1, 0, 100)
        return x * env * vel
    return voice


shaker = dust(4200, 10500, 0.022, 0.016, 2, 2.0)
brush = dust(1500, 8000, 0.03, 0.045, 1)
hat = dust(7000, 14000, 0.001, 0.016, 2)
open_hat = dust(6500, 13500, 0.002, 0.09, 2)


def snare(_m, _held, vel):
    n = n_of(0.3)
    t = np.arange(n) / SR
    x = 0.8 * np.sin(2 * np.pi * np.cumsum(185 * (1 + 0.25 * np.exp(-t / 0.015))) / SR) * np.exp(-t / 0.055)
    x += 0.35 * np.sin(2 * np.pi * 331 * t) * np.exp(-t / 0.035)
    x += 0.32 * band_noise(n, 1400, 8500, 1) * np.exp(-t / (0.05 + 0.03 * vel))
    return x * vel


def clap(_m, _held, vel):
    n = n_of(0.35)
    t = np.arange(n) / SR
    env = sum(np.where(t >= d, np.exp(-(t - d) / w), 0) for d, w in ((0, 0.006), (0.011, 0.006), (0.021, 0.007), (0.031, 0.07)))
    return band_noise(n, 900, 5000, 2) * env * vel * 0.5


def rim(_m, _held, vel):
    rows = [(1720, 0.5, 0.05, 0), (815, 1, 0.07, 0), (2610, 0.25, 0.03, 0)]
    return partials(rows, 0.09) * vel


def wood(m, _held, vel):
    f = hz(m)
    return partials([(f, 1, 0.11, 0), (f * 2.42, 0.35, 0.06, 0), (f * 4.1, 0.1, 0.03, 0)], 0.13) * vel


def cymbal(length):
    def voice(_m, _held, vel):
        n = n_of(length)
        t = np.arange(n) / SR
        x = 0.7 * band_noise(n, 5000, 13000, 1) * np.exp(-t / (length * 0.16))
        x += 0.5 * band_noise(n, 1800, 6000, 1) * np.exp(-t / (length * 0.10))
        x *= np.minimum(t / 0.003, 1)
        x[-2000:] *= np.linspace(1, 0, 2000)
        return x * vel
    return voice


crash = cymbal(3.2)


def swell(_m, held, vel):
    """Rising rush of air that ends on the beat it leads to (the note's end)."""
    n = n_of(held)
    k = np.linspace(0, 1, n)
    x = moving_filter(noise(n), 400 * (14 ** k), 1.2) * k ** 2.6
    x[-200:] *= np.linspace(1, 0, 200)
    return x * vel


# ---------------------------------------------------------------- writing the score

def seq(text, start=0.0, vel=0.75, octave=0):
    """"F#5:1.5 E5:.5 r:1" from beat `start`. A note may carry its own accent: "A5:2!" louder, "?" softer."""
    out, at = [], start
    for word in text.split():
        if word == "|":
            assert abs((at - start) / 4 - round((at - start) / 4)) < 1e-6, "bar line off the bar in: " + text
            continue
        name, dur = word.split(":")
        v = vel + 0.12 * dur.count("!") - 0.12 * dur.count("?")
        dur = float(dur.strip("!?"))
        if name != "r":
            out.append((at, dur, midi(name) + 12 * octave, v))
        at += dur
    return out


def hits(pattern, start, bars, step=0.25, m=60, gain=1.0):
    """Drum pattern, a digit per step (velocity 1-9, . = rest), repeated over `bars` bars."""
    pattern = pattern.replace(" ", "")
    size = len(pattern) * step
    out = []
    for r in range(int(round(bars * 4 / size))):
        for i, ch in enumerate(pattern):
            if ch != ".":
                out.append((start + r * size + i * step, step, m, gain * int(ch) / 9))
    return out


def voicings(chords, lo, hi, count):
    """Spread each chord over `count` notes between lo and hi, moving each voice as little as possible."""
    out, prev = [], None
    lo, hi = midi(lo), midi(hi)
    for _bass, tones, _beats in chords:
        pcs = [pc(x) for x in tones.split()]
        top = hi
        cands = [p for p in range(lo, top + 1) if p % 12 in pcs]
        while len(cands) < count:          # too narrow for this chord: reach up
            top += 1
            cands = [p for p in range(lo, top + 1) if p % 12 in pcs]
        best, cost = None, 1e9
        need = set(pcs[:count])
        for c in itertools.combinations(cands, count):
            missing = len(need - set(p % 12 for p in c))
            gaps = np.diff(c)
            s = 40.0 * missing + 3.0 * np.sum(gaps <= 1) + 1.0 * np.sum(gaps == 2) + 0.6 * np.sum(np.maximum(gaps - 7, 0))
            s += 12.0 * sum((y - x) in (1, 13) for x, y in itertools.combinations(c, 2))   # the harsh intervals
            s += 2.5 * (gaps[0] < 3) + 0.05 * abs(np.mean(c) - (lo + hi) / 2)
            if prev is not None:
                s += 0.55 * np.sum(np.abs(np.array(c) - prev))
            if s < cost:
                best, cost = c, s
        prev = np.array(best)
        out.append(best)
    return out


def spans(chords, start):
    """(start beat, beats, bass, tones, index) of each chord."""
    at = start
    for i, (b, tones, beats) in enumerate(chords):
        yield at, beats, b, tones, i
        at += beats


def arp(chords, start, lo, hi, count, pattern, step=0.5, vel=0.55, ring=1.5):
    """Broken chords. pattern: digits index the voicing from the bottom, '.' rests, 'b' is the bass an octave up."""
    out = []
    vs = voicings(chords, lo, hi, count)
    pats = pattern.split("/")
    for at, beats, b, _t, i in spans(chords, start):
        pat = pats[i % len(pats)]
        for k in range(int(round(beats / step))):
            ch = pat[k % len(pat)]
            if ch == ".":
                continue
            m = midi(b) + 12 if ch == "b" else vs[i][min(int(ch), count - 1)]
            accent = 0.16 if k % len(pat) == 0 else (0.05 if k % 2 == 0 else 0.0)
            out.append((at + k * step, min(ring, beats - k * step + 0.2), m, vel + accent))
    return out


def held(chords, start, lo, hi, count, vel=0.6, overlap=0.0):
    vs = voicings(chords, lo, hi, count)
    out = []
    for at, beats, _b, _t, i in spans(chords, start):
        for m in vs[i]:
            out.append((at, beats + overlap, m, vel))
    return out


def strum(chords, start, lo, hi, count, pattern, vel=0.5, step=0.5, length=0.9):
    """Strummed chords: digits are velocity; down on the beat, up (lighter, top strings first) off it."""
    vs = voicings(chords, lo, hi, count)
    out = []
    for at, beats, _b, _t, i in spans(chords, start):
        for k in range(int(round(beats / step))):
            ch = pattern[int(round((at - start) / step) + k) % len(pattern)]
            if ch == ".":
                continue
            up = (k * step) % 1.0 > 0.01
            order = vs[i][::-1][:count - 1] if up else vs[i]
            for j, m in enumerate(order):
                out.append((at + k * step + j * 0.022, length, m, vel * int(ch) / 9 * (1 - 0.06 * j)))
    return out


def bassline(chords, start, rhythm, vel=0.8, octave=0):
    """rhythm: "beat:length:degree ..." per bar, degree r = root, 5 = fifth above (or below), o = octave."""
    out = []
    bars = [r.split() for r in rhythm.split("/")]
    for at, beats, b, tones, _i in spans(chords, start):
        root = midi(b) + 12 * octave
        fifth = root + 7
        if (fifth % 12) not in [pc(x) for x in tones.split()]:
            fifth = root + 12
        elif fifth > 50:
            fifth -= 12
        bar = bars[int(round((at - start) / 4)) % len(bars)]
        for word in bar:
            w, length, deg = word.split(":")
            w = float(w)
            if w >= beats:
                continue
            m = {"r": root, "5": fifth, "o": root + 12}[deg]
            out.append((at + w, float(length), m, vel * (1.0 if w == 0 else 0.86)))
    return out


class Song:
    """A loop of `bars` bars. tracks: name -> (voice, notes, mix settings)."""

    def __init__(self, name, title, bpm, bars, lufs):
        self.name, self.title, self.bpm, self.bars, self.lufs = name, title, bpm, bars, lufs
        self.spb = 60.0 / bpm
        self.n = n_of(bars * 4 * self.spb)
        self.tracks = {}
        self.sections = []        # (name, first bar)
        self.chords = []          # (start beat, beats, bass, tones): for the score check
        self.tension = 0.0

    def section(self, name, bar, chords=None):
        self.sections.append((name, bar))
        if chords:
            at = bar * 4.0
            for b, tones, beats in chords:
                self.chords.append((at, beats, b, tones))
                at += beats
        return bar * 4.0

    def add(self, track, voice, notes, **mix):
        """level: loudness of the track in the mix, dB. pan -1..1. wide: pan by pitch. verb / echo: send, dB.
        duck: dB pushed down on each kick. human: timing spread, s. lag: plays behind the beat, s.
        eq: gain curve over frequency."""
        if track in self.tracks:
            self.tracks[track][1].extend(notes)
        else:
            self.tracks[track] = (voice, list(notes), dict(mix))


# ---------------------------------------------------------------- mixing

def k_weight(f):
    """Loudness weighting of ITU-R BS.1770, as a gain curve."""
    return hp(f, 38, 2) * amp(4.0 / (1 + (1650 / f) ** 4))


def loudness(x):
    """Gated loudness, LUFS. x: stereo."""
    y = spectrum_gain(x, k_weight)
    w = n_of(0.4)
    h = w // 4
    c = np.cumsum(np.concatenate([[0.0], np.sum(y ** 2, axis=1)]))
    at = np.arange(0, len(x) - w, h)
    p = (c[at + w] - c[at]) / w
    l = -0.691 + 10 * np.log10(p + 1e-15)
    keep = l > -70
    if not keep.any():
        return -99.0
    gate = -0.691 + 10 * np.log10(np.mean(p[keep])) - 10
    return -0.691 + 10 * np.log10(np.mean(p[keep & (l > gate)]))


def add_wrapped(buf, x, at):
    n = len(buf)
    i = at % n
    while len(x):
        m = min(len(x), n - i)
        buf[i:i + m] += x[:m]
        x = x[m:]
        i = 0


def hall(t60=2.2, bright=1.0, predelay=0.018):
    """Made-up hall: a few early echoes, then a tail whose highs die first. Left and right differ."""
    n = n_of(t60 * 1.2)
    t = np.arange(n) / SR
    out = np.zeros((n + n_of(predelay), 2))
    bands = ((60, 250, 1.0), (250, 1000, 1.0), (1000, 3500, 0.78 * bright), (3500, 9000, 0.42 * bright))
    for s in range(2):
        tail = np.zeros(n)
        for lo, hi, k in bands:
            b = band_noise(n, lo, hi, 2)
            tail += b / np.std(b) * np.exp(-6.9 * t / (t60 * k)) * (hi / 1000) ** -0.15
        tail *= np.minimum(t / 0.03, 1)
        for _ in range(9):
            tail[n_of(rng.uniform(0.004, 0.06))] += rng.choice([-1, 1]) * rng.uniform(3, 9)
        out[n_of(predelay):, s] = tail
    return out / np.sqrt(np.sum(out ** 2, axis=0))


def convolve_wrapped(x, ir):
    n = len(x)
    out = np.zeros_like(x)
    for s in range(2):
        y = np.zeros(n)
        add_wrapped(y, ir[:, s], 0)
        out[:, s] = np.fft.irfft(np.fft.rfft(x[:, s]) * np.fft.rfft(y), n)
    return out


def dips(n, times, depth_db, back=0.16):
    """Gain curve that drops at each time and breathes back."""
    g = np.zeros(n)
    m = n_of(back * 4)
    shape = np.minimum(np.arange(m) / n_of(0.006), 1) * np.exp(-np.arange(m) / (back * SR))
    for t in times:
        i = n_of(t) % n
        idx = (i + np.arange(m)) % n
        g[idx] = np.maximum(g[idx], shape)
    return amp(-depth_db * g)[:, None]


# How loud each octave usually is in a finished record, dB (falls about 3 dB an octave).
BALANCE = {63: -3, 125: 0, 250: -2, 500: -4, 1000: -7, 2000: -10.5, 4000: -14, 8000: -18}


def balance(x, strength=0.65, most=6.0):
    """Lean the whole mix part of the way towards the usual balance of lows, mids and highs."""
    p = np.sum(np.abs(np.fft.rfft(x, axis=0)) ** 2, axis=1)
    f = np.fft.rfftfreq(len(x), 1 / SR)
    have = np.array([10 * np.log10(np.sum(p[(f >= c / 2 ** 0.5) & (f < c * 2 ** 0.5)]) + 1e-12) for c in BALANCE])
    off = np.array(list(BALANCE.values())) - have
    move = np.clip(strength * (off - np.median(off)), -most, most)
    return spectrum_gain(x, lambda g: amp(np.interp(np.log2(g), np.log2(list(BALANCE)), move)))


def compress(x, threshold_db=-18.0, ratio=2.0, attack=0.02, release_s=0.18):
    """Gentle bus compression. Runs twice round the loop so that start and end agree."""
    b = 64
    n = len(x) // b
    p = np.mean(np.max(np.abs(x[:n * b]), axis=1).reshape(n, b) ** 2, axis=1)
    over = np.maximum(10 * np.log10(p + 1e-12) - threshold_db, 0) * (1 - 1 / ratio)
    ka, kr = np.exp(-b / SR / attack), np.exp(-b / SR / release_s)
    g, env = np.zeros(n), 0.0
    for _ in range(2):
        for i in range(n):
            k = ka if over[i] > env else kr
            env = over[i] + (env - over[i]) * k
            g[i] = env
    curve = np.interp(np.arange(len(x)), np.arange(n) * b + b / 2, g, period=n * b)
    return x * amp(-curve)[:, None]


def limit(x, ceiling_db):
    """Look-ahead limiter: no sample above the ceiling, no abrupt gain step."""
    b = 32
    c = amp(ceiling_db)
    n = len(x) // b + 1
    pad = np.concatenate([np.max(np.abs(x), axis=1), np.zeros(n * b - len(x))]).reshape(n, b).max(axis=1)
    need = np.minimum(1.0, c / (pad + 1e-12))
    w = 6
    low = np.min(np.stack([np.roll(need, k) for k in range(-w, w + 1)]), axis=0)
    g, rel = np.zeros(n), np.exp(-b / SR / 0.08)
    cur = 1.0
    for _ in range(2):
        for i in range(n):
            cur = min(low[i], 1 - (1 - cur) * rel)
            g[i] = cur
    k = np.hanning(2 * w - 1)
    g = np.convolve(np.concatenate([g[-w + 1:], g, g[:w - 1]]), k / k.sum(), "valid")
    curve = np.interp(np.arange(len(x)), np.arange(n) * b + b / 2, g, period=n * b)
    return x * curve[:, None], float(20 * np.log10(g.min()))


def render_track(song, voice, notes, mix):
    """All notes of a track into one stereo loop, with played-in timing and velocity."""
    buf = np.zeros((song.n, 2))
    human, lag = mix.get("human", 0.006), mix.get("lag", 0.0)
    if getattr(voice, "is_line", False):
        played = [(a, d, m, np.clip(v + rng.normal(0, 0.03), 0.1, 1)) for a, d, m, v in notes]
        for at, x in voice(played, song.spb):
            add_wrapped(buf, np.repeat(x[:, None], 2, axis=1) * 0.7071, n_of(at + lag + rng.normal(0, human)))
        return pan(buf, mix.get("pan", 0.0))
    takes = {}
    drift = 0.0
    wide, centre = mix.get("wide", 0.0), np.mean([m for _, _, m, _ in notes])
    for at, d, m, v in sorted(notes):
        v = float(np.clip(v * rng.normal(1, 0.07), 0.08, 1.0))
        q = round(v * 8) / 8 or 0.125
        key = (m, round(d, 2), q)
        have = takes.setdefault(key, [])
        if len(have) < 3:
            have.append(voice(m, d * song.spb, q))
        x = have[rng.integers(len(have))] * (v / q)
        drift = 0.8 * drift + rng.normal(0, human * 0.6)
        when = at * song.spb + lag + drift + rng.normal(0, human * 0.5)
        if x.ndim == 1:
            p = np.clip(mix.get("pan", 0.0) + wide * (m - centre) / 12, -0.9, 0.9)
            x = x[:, None] * np.array([np.cos((p + 1) * np.pi / 4), np.sin((p + 1) * np.pi / 4)])
        add_wrapped(buf, x, n_of(when))
    return buf


def pan(x, p):
    return x * np.array([np.cos((p + 1) * np.pi / 4), np.sin((p + 1) * np.pi / 4)]) * 1.4142


def render(song, stems=None):
    global rng
    dry = np.zeros((song.n, 2))
    wet = np.zeros((song.n, 2))
    echo = np.zeros((song.n, 2))
    kicks = []
    for name, (_v, notes, mix) in song.tracks.items():
        if mix.get("is_kick"):
            kicks += [a * song.spb for a, _, _, v in notes if v > 0.45]
    for name, (voice, notes, mix) in song.tracks.items():
        rng = np.random.default_rng(zlib.crc32((song.name + name).encode()))
        x = render_track(song, voice, notes, mix)
        low = mix.get("low_cut", 30.0)
        eq = mix.get("eq")
        x = spectrum_gain(x, lambda f: hp(f, low) * (eq(f) if eq else 1.0))
        x *= amp(mix["level"] - loudness(x))
        if mix.get("duck") and kicks:
            x *= dips(song.n, kicks, mix["duck"])
        if stems is not None:
            stems[name] = x
        dry += x
        if "verb" in mix:
            wet += x * amp(mix["verb"])
        if "echo" in mix:
            echo += x * amp(mix["echo"])
    rng = np.random.default_rng(zlib.crc32(song.name.encode()))
    # echo: dotted eighths, left then right, each repeat darker
    step = n_of(0.75 * song.spb)
    mono = spectrum_gain(np.mean(echo, axis=1), lambda f: hp(f, 250) * lp(f, 4200, 1))
    for k in range(1, 6):
        mono = spectrum_gain(mono, lambda f: lp(f, 5000, 1))
        side = 0.25 if k % 2 else 0.75
        tap = np.roll(mono, k * step) * 0.52 ** (k - 1)
        pair = np.stack([tap * np.sqrt(1 - side), tap * np.sqrt(side)], axis=1)
        dry += pair
        wet += 0.3 * pair
    wet = spectrum_gain(wet, lambda f: hp(f, 180) * lp(f, 8000, 1))
    dry += convolve_wrapped(wet, hall(song.hall))
    x = spectrum_gain(dry, lambda f: hp(f, 32, 2) * song.tone(f))
    x = balance(x)
    x *= amp(-16 - loudness(x))
    x = compress(x)
    low = 0.0
    for _ in range(3):
        x *= amp(song.lufs - loudness(x))
        x, low = limit(x, PEAK_DB)
    song.limited = low
    return x


# ---------------------------------------------------------------- THEME A "Open Sketchbook"
# D major, plucked strings, mallets, wooden flute, hand drums. The bass walks down under a tune
# built on one idea: a dotted step down, then a leap up to where it did not expect to go.

A_VERSE = [("D2", "D F# A E", 4), ("C#2", "A E C# B", 4), ("B1", "B D F# A", 4), ("G1", "G B D A", 4),
           ("F#2", "D F# A E", 4), ("G2", "G B D A", 4), ("E2", "E G B D", 4), ("A1", "A D E", 2), ("A1", "A C# E", 2)]
A_BRIDGE = [("G1", "G B D A", 4), ("A1", "A C# E B", 4), ("F#1", "F# A C# E", 4), ("B1", "B D F# A", 4),
            ("G1", "G B D A", 4), ("F#1", "D F# A E", 4), ("C2", "C E G D", 4), ("A1", "A D E", 2), ("A1", "A C# E", 2)]
A_INTRO = [("D2", "D F# A E", 4), ("G2", "G B D A", 4), ("D2", "D F# A E", 4), ("G2", "G A D", 2), ("A1", "A C# E", 2)]
A_TAG = [("B1", "B D F# A", 4), ("G1", "G B D A", 4), ("E2", "E G B D", 4), ("A1", "A D E", 4)]

A_TUNE = ("F#5:1.5! E5:.5 A5:1.5! F#5:.5 | E5:2.5 B4:.5? C#5:.5? E5:.5 | F#5:1.5! E5:.5 D5:1 B4:1 | A4:3 r:1 |"
          " F#5:1.5! E5:.5 A5:1.5! B5:.5 | B5:1! A5:.5 G5:1.5 D5:1 | G5:1.5! F#5:.5 E5:1 D5:1 | E5:3 r:1")
A_TUNE_2 = ("F#5:1.5! E5:.5 A5:1.5! F#5:.5 | E5:2 B4:.5? C#5:.5? E5:.5 A5:.5 | F#5:1.5! E5:.5 D5:.5 E5:.5 F#5:1 | D5:1.5 B4:.5 A4:2 |"
            " F#5:1.5! E5:.5 A5:1.5! B5:.5 | D6:1.5! B5:.5 A5:1 G5:1 | B5:1.5! A5:.5 G5:1 E5:1 | D5:1 E5:3")
A_COUNTER = ("F#4:4 | E4:4 | D4:4 | B3:2 D4:2 | F#4:3 A4:1 | G4:2 B4:2 | B4:2 G4:2 | A4:3 r:1")
A_BRIDGE_TUNE = ("D5:1 G5:1 B5:2! | C#6:1.5! B5:.5 A5:2 | A5:1.5! F#5:.5 E5:1 F#5:1 | D5:.5 F#5:.5 B5:2.5! r:.5 |"
                 " B5:1.5! A5:.5 G5:1 D5:1 | A5:1.5! E5:.5 F#5:1 D5:1 | G5:1.5! E5:.5 C5:1 E5:1 | E5:1 D5:1 C#5:1.5 r:.5")
A_BRIDGE_LOW = ("B3:4 | E4:4 | C#4:4 | D4:2 F#4:2 | G4:2 D4:2 | A3:2 D4:2 | E4:2 G4:2 | D4:2 C#4:2")


def theme_a_home():
    s = Song("music_a_home", "Open Sketchbook", 100, 32, HOME_LUFS)
    s.hall, s.tone = 2.3, lambda f: bell(f, 300, -1.5, 1.4) * shelf(f, 6500, 2.0)
    i = s.section("intro", 0, A_INTRO)
    a1 = s.section("A", 4, A_VERSE)
    a2 = s.section("A'", 12, A_VERSE)
    b = s.section("B lift", 20, A_BRIDGE)
    t = s.section("tag", 28, A_TAG)
    hp_mix = dict(level=-25, wide=0.45, verb=-7, echo=-16, human=0.008)
    s.add("harp", harp, arp(A_INTRO, i, "A3", "F#5", 4, "b0123210/b1023121", vel=0.55), **hp_mix)
    s.add("harp", harp, arp(A_VERSE, a1, "A3", "E5", 4, "b.1.3.2./b.2.3.1.", vel=0.42))
    s.add("harp", harp, arp(A_VERSE, a2, "A3", "F#5", 4, "b0213210/b1023120", vel=0.45))
    s.add("harp", harp, arp(A_BRIDGE, b, "B3", "A5", 4, "b0123121/b1232101", vel=0.52))
    s.add("harp", harp, arp(A_TAG, t, "A3", "F#5", 4, "b0123210/b..1.2.3", vel=0.45))
    # the tune: guitar alone, then kalimba on top of it, then flute for the lift
    s.add("guitar", guitar, seq(A_TUNE, a1, 0.72), level=-19.5, pan=-0.12, verb=-11, echo=-19, human=0.011, lag=0.006)
    s.add("guitar", guitar, seq(A_TUNE_2, a2, 0.68))
    s.add("guitar", guitar, seq("F#5:1.5 E5:.5 D5:2 | D5:1.5 B4:.5 A4:2 | G4:1.5 B4:.5 E5:2 | D5:1 E5:3", t, 0.6))
    s.add("kalimba", kalimba, seq("r:4 | r:2 F#5:.5 A5:.5 E5:1 | r:4 | r:2 C#5:.5 E5:.5 A5:1", i, 0.5),
          level=-24.5, pan=0.25, verb=-9, echo=-12, human=0.008)
    s.add("kalimba", kalimba, seq(A_TUNE_2, a2, 0.6))
    s.add("kalimba", kalimba, seq("r:4 | r:2 F#5:.5 A5:.5 D6:1 | r:4 | r:2 A5:1 E5:1", t, 0.45))
    s.add("flute", flute, seq(A_BRIDGE_TUNE, b, 0.72), level=-19, pan=0.08, verb=-8, echo=-18, human=0.01, lag=0.01)
    s.add("cello", cello, seq(A_COUNTER, a2, 0.55), level=-25.5, pan=-0.3, verb=-8, human=0.015)
    s.add("cello", cello, seq(A_BRIDGE_LOW, b, 0.65))
    s.add("strings", strings, held(A_VERSE[4:], a1 + 16, "A3", "E5", 3, 0.35), level=-28.5, verb=-7, human=0.02,
          eq=lambda f: shelf(f, 4000, -3), low_cut=150)
    s.add("strings", strings, held(A_VERSE, a2, "A3", "F#5", 4, 0.45))
    s.add("strings", strings, held(A_BRIDGE, b, "A3", "A5", 4, 0.68))
    s.add("strings", strings, held(A_TAG, t, "A3", "E5", 3, 0.4))
    s.add("bass", pizz, bassline(A_INTRO, i, "0:2:r"), level=-23, verb=-20, human=0.006)
    s.add("bass", pizz, bassline(A_VERSE, a1, "0:1.5:r 2.5:1:5"))
    s.add("bass", pizz, bassline(A_VERSE, a2, "0:1.4:r 1.5:.5:r 2.5:1:5 3.5:.5:r"))
    s.add("bass", pizz, bassline(A_BRIDGE, b, "0:1.4:r 1.5:.5:r 2:1:5 3:.5:r 3.5:.5:o"))
    s.add("bass", pizz, bassline(A_TAG, t, "0:2:r 2.5:1:5"))
    s.add("frame", frame, hits("7.....4.6...3...", a2, 8), level=-25.5, verb=-14, is_kick=True, human=0.006)
    s.add("frame", frame, hits("8.....5.7..3..4.", b, 8))
    s.add("frame", frame, hits("7.........4.....", t, 3))
    s.add("shaker", shaker, hits("3.2.5.2.3.2.5.2.", a1 + 16, 4), level=-33, pan=0.35, verb=-16, human=0.007)
    s.add("shaker", shaker, hits("42325232423252 34", a2, 16))
    s.add("shaker", shaker, hits("3.2.5.2.3.2.5.2.", t, 3))
    s.add("rim", wood, hits("....4.......4..2", b, 8, m=81), level=-32, pan=-0.35, verb=-10)
    s.add("glock", glock, seq("F#6:4 | r:4 | r:2 A6:2 | r:4 | D6:4 | r:2 B6:2 | r:4 | A6:4", a2, 0.4), level=-32, pan=0.4, verb=-4, echo=-8)
    s.add("glock", glock, arp(A_BRIDGE, b, "D6", "B6", 2, "..0...2./....1...", vel=0.35))
    s.add("air", swell, [(b - 4, 4, 60, 0.8), (a2 - 2, 2, 60, 0.5)], level=-34, verb=-10)
    s.add("cymbal", crash, [(b, 1, 60, 0.5)], level=-31, verb=-10, pan=0.15)
    return s


def theme_a_game():
    s = Song("music_a_game", "Open Sketchbook (on the move)", 118, 52, GAME_LUFS)
    s.hall, s.tone = 1.6, lambda f: bell(f, 300, -2.0, 1.4) * bell(f, 3200, -2.0, 1.4) * shelf(f, 7000, 1.5)
    groove = A_INTRO
    g0 = s.section("groove", 0, groove)
    a1 = s.section("fragments", 4, A_VERSE)
    a2 = s.section("A", 12, A_VERSE)
    br = s.section("breather", 20, A_TAG)
    b1 = s.section("B", 24, A_BRIDGE)
    a3 = s.section("A'", 32, A_VERSE)
    dr = s.section("drums", 40, groove)
    b2 = s.section("B lift", 44, A_BRIDGE)
    everything = [(groove, g0), (A_VERSE, a1), (A_VERSE, a2), (A_BRIDGE, b1), (A_VERSE, a3), (groove, dr), (A_BRIDGE, b2)]
    s.add("marimba", marimba, [], level=-25, wide=0.35, verb=-13, human=0.005, pan=-0.1)
    for n, (ch, at) in enumerate(everything):
        s.add("marimba", marimba, arp(ch, at, "A3", "F#5", 4, "0.2.31.2.0.31.2./0.2.13.2.1.3.2.1", 0.25, 0.44 + 0.04 * (n % 2), 0.6))
    s.add("marimba", marimba, arp(A_TAG, br, "A3", "F#5", 4, "0...2...1...3...", 0.25, 0.4, 0.8))
    s.add("strum", guitar, [], level=-26, pan=0.38, verb=-14, human=0.006, low_cut=220)
    for ch, at in everything[1:5] + everything[6:]:
        s.add("strum", guitar, strum(ch, at, "F#3", "A4", 4, "7.47.474", length=0.55))
    s.add("bass", pizz, [], level=-22, human=0.004)
    for ch, at in everything:
        s.add("bass", pizz, bassline(ch, at, "0:.7:r 0.75:.7:r 1.5:.9:5 2.5:.5:r 3:.45:5 3.5:.45:r/0:.7:r 0.75:.7:r 1.5:.9:r 2.5:.5:5 3.5:.45:o"))
    s.add("bass", pizz, bassline(A_TAG, br, "0:2:r 2.5:1:5"))
    # the tune sits an octave lower than at home and comes and goes, out of the way of the effects
    s.add("kalimba", kalimba, seq("F#4:1.5 E4:.5 A4:2 | r:4 | F#4:1.5 E4:.5 D4:2 | r:4 | F#4:1.5 E4:.5 A4:1.5 B4:.5 | B4:2 r:2 | r:4 | r:4", a1, 0.55),
          level=-21.5, pan=0.12, verb=-10, echo=-12, human=0.007)
    s.add("kalimba", kalimba, seq(A_TUNE, a2, 0.66, -1))
    s.add("kalimba", kalimba, [(a, d, m + 12, 0.34) for a, d, m, _v in seq(A_TUNE, a2, 0.66, -1)])
    s.add("kalimba", kalimba, seq(A_TUNE_2, a3, 0.66))
    s.add("lead guitar", guitar, seq(A_TUNE_2, a3, 0.6, -1), level=-24, pan=-0.2, verb=-11, human=0.008)
    s.add("lead guitar", guitar, seq("F#4:1.5 E4:.5 D4:2 | D4:1.5 B3:.5 A3:2 | G3:1.5 B3:.5 E4:2 | D4:1 E4:3", br, 0.6))
    s.add("flute", flute, seq(A_BRIDGE_TUNE, b1, 0.6, -1), level=-22, pan=0.05, verb=-8, echo=-16, human=0.008, lag=0.008)
    s.add("flute", flute, seq(A_BRIDGE_TUNE, b2, 0.74))
    s.add("cello", cello, seq(A_COUNTER, a3, 0.55), level=-26.5, pan=-0.3, verb=-9, human=0.012)
    s.add("cello", cello, seq(A_BRIDGE_LOW, b2, 0.65))
    s.add("strings", strings, held(A_TAG, br, "A3", "E5", 4, 0.5), level=-28.5, verb=-8, human=0.015, duck=2.5, low_cut=160,
          eq=lambda f: shelf(f, 3500, -4))
    for ch, at, v in ((A_BRIDGE, b1, 0.45), (A_VERSE, a3, 0.45), (A_BRIDGE, b2, 0.7)):
        s.add("strings", strings, held(ch, at, "A3", "A5", 4, v))
    beat = "8..3..7.2.7..3../8..3..7.2.7.4.3."
    one, two = beat.split("/")
    s.add("frame", frame, hits(one + two, g0, 20), level=-22.5, verb=-18, is_kick=True, human=0.004)
    s.add("frame", frame, hits("7.........5.....", br, 3))
    s.add("frame", frame, hits(one + two, b1, 28))
    s.add("slap", snare, hits("....5.......6...", a1, 16), level=-27.5, pan=-0.08, verb=-13, human=0.004)
    s.add("slap", snare, hits("....5..1....6..2", b1, 16))
    s.add("slap", snare, hits("....6..2....7.23", b2, 8))
    s.add("shaker", shaker, hits("6324632463246335", g0, 20), level=-31.5, pan=0.3, verb=-18, human=0.004)
    s.add("shaker", shaker, hits("4.2.5.2.4.2.5.2.", br, 4))
    s.add("shaker", shaker, hits("6324632463246335", b1, 28))
    s.add("wood", wood, hits("..4..4....4..3..", g0, 4, m=81), level=-30.5, pan=-0.4, verb=-12)
    s.add("wood", wood, hits("..4..4....4..3..", a3, 20, m=81))
    for name, voice, p, pat in (("tom low", tom_lo, -0.25, "6..5..6..5..6.6."), ("tom mid", tom_mid, 0.1, "..4..4..4..4..45"),
                                ("tom high", tom_hi, 0.35, "...2....3...2..3")):
        s.add(name, voice, hits(pat, dr, 4), level=-28, pan=p, verb=-13, human=0.004)
        fill = {"tom low": "............7.5.", "tom mid": "........6.5...4.", "tom high": "....5.44........"}[name]
        for at in (a2, br, a3, dr, b2 + 32):
            s.add(name, voice, hits(fill, at - 4, 1, gain=0.8))
    s.add("air", swell, [(b1 - 4, 4, 60, 0.7), (b2 - 4, 4, 60, 0.8)], level=-34, verb=-12)
    s.add("cymbal", crash, [(a2, 1, 60, 0.4), (b1, 1, 60, 0.5), (a3, 1, 60, 0.4), (b2, 1, 60, 0.6)], level=-31, verb=-12, pan=0.15)
    return s


# ---------------------------------------------------------------- THEME B "Downhill"
# B minor, synth plucks and bass against real-sounding drums. Everything leans on 3+3+2.

B_VERSE = [("B1", "B D F# E", 4), ("G1", "G B D F#", 4), ("E2", "E G B D", 4), ("F#1", "F# A C# E", 4),
           ("B1", "B D F# A", 4), ("G1", "G B D A", 4), ("E2", "E G B D", 4), ("F#1", "F# A C# E", 4)]
B_LIFT = [("G1", "G B D A", 4), ("A1", "A C# E", 4), ("B1", "B D F# A", 4), ("F#1", "D F# A", 4),
          ("G1", "G B D A", 4), ("A1", "A C# E", 4), ("E2", "E G# B D", 4), ("F#1", "F# B C#", 4)]
B_BREAK = [("B1", "B D F# C#", 4), ("G1", "G B D F#", 4), ("D2", "D F# A E", 4), ("A1", "A C# E B", 4)]

B_TUNE = ("F#5:.75! F#5:.75 E5:.5 D5:.75! E5:1.25 | D5:.75! B4:.75 A4:.5 B4:2 | G5:.75! G5:.75 F#5:.5 E5:.75! D5:1.25 | E5:.75! C#5:.75 A4:.5 C#5:1.5 r:.5 |"
          " F#5:.75! A5:.75 B5:.5! A5:.75 F#5:1.25 | D5:.75! F#5:.75 A5:.5 B5:2! | B5:.75! A5:.75 G5:.5 F#5:.75! E5:1.25 | E5:.75! C#5:.75 E5:.5 F#5:1.5 r:.5")
B_LIFT_TUNE = ("D5:1.5 G5:1.5 B5:1! | C#6:2.5! B5:.5 A5:1 | B5:1.5! F#5:1.5 D5:1 | A5:3! F#5:1 |"
               " G5:1.5 B5:1.5! D6:1 | C#6:1.5! A5:1.5 E5:1 | B5:1.5! G#5:1.5 E5:1 | F#5:3.5! r:.5")
B_SHORT = ("F#5:.75! F#5:.75 E5:.5 D5:2 | r:4 | r:4 | E5:.75! C#5:.75 A4:.5 C#5:1.5 r:.5 | F#5:.75! A5:.75 B5:.5! A5:2 | r:4 | r:4 | r:4")
B_PATTERN = "0.21.30.2.13.02./1.30.21.3.02.13."


def theme_b_home():
    s = Song("music_b_home", "Downhill (waiting at the top)", 116, 40, HOME_LUFS)
    s.hall, s.tone = 2.2, lambda f: bell(f, 280, -2.0, 1.4) * shelf(f, 7000, 1.5)
    i = s.section("intro", 0, B_BREAK)
    i2 = s.section("intro+", 4, B_BREAK)
    a1 = s.section("A", 8, B_VERSE)
    a2 = s.section("A'", 16, B_VERSE)
    b = s.section("B lift", 24, B_LIFT)
    t = s.section("settle", 32, B_VERSE)
    s.add("plucks", synth_pluck, [], level=-25, wide=0.5, verb=-11, echo=-11, human=0.003, duck=3, low_cut=120)
    for ch, at, v in ((B_BREAK, i, 0.3), (B_BREAK, i2, 0.38), (B_VERSE, a1, 0.34), (B_VERSE, a2, 0.44), (B_LIFT, b, 0.5), (B_VERSE, t, 0.34)):
        s.add("plucks", synth_pluck, arp(ch, at, "B3", "F#5", 4, B_PATTERN, 0.25, v, 0.3))
    s.add("pad", bright_pad, [], level=-25, verb=-9, human=0.01, duck=4, low_cut=140, eq=lambda f: shelf(f, 4000, -3))
    for ch, at, v in ((B_BREAK, i, 0.4), (B_BREAK, i2, 0.45), (B_VERSE, a1, 0.4), (B_VERSE, a2, 0.5), (B_LIFT, b, 0.7), (B_VERSE, t, 0.4)):
        s.add("pad", bright_pad, held(ch, at, "F#3", "D5", 4, v))
    s.add("piano", piano, seq(B_TUNE, a1, 0.62), level=-20, pan=-0.08, verb=-10, echo=-15, human=0.007)
    s.add("piano", piano, seq(B_TUNE, a2, 0.6, -1))
    s.add("piano", piano, seq(B_SHORT, t, 0.55))
    s.add("lead", lead, seq(B_TUNE, a2, 0.58), level=-20.8, pan=0.06, verb=-9, echo=-13, human=0.005, eq=lambda f: shelf(f, 4500, -3))
    s.add("lead", lead, seq(B_LIFT_TUNE, b, 0.72))
    s.add("bass", sub, bassline(B_BREAK, i2, "0:3.5:r"), level=-21.5, duck=3)
    for ch, at in ((B_VERSE, a1), (B_VERSE, t)):
        s.add("bass", sub, bassline(ch, at, "0:1.4:r 1.5:1.4:r 3:.9:5"))
    for ch, at in ((B_VERSE, a2), (B_LIFT, b)):
        s.add("bass", sub, bassline(ch, at, "0:.7:r 0.75:.7:r 1.5:.45:o 2:.7:r 2.75:.7:r 3.5:.45:o"))
    s.add("kick", soft_kick, hits("8.........6.....", a1, 8), level=-23, is_kick=True, human=0.002)
    s.add("kick", soft_kick, hits("8.....5...7.....", a2, 16))
    s.add("kick", soft_kick, hits("7.........5.....", t, 7))
    s.add("clap", clap, hits("........7.......", a2, 16), level=-27, verb=-8, human=0.003)
    s.add("rim", rim, hits("...3..4.....3..2", a1, 8), level=-31, pan=-0.3, verb=-9)
    s.add("rim", rim, hits("...3..4.....3..2", t, 8))
    s.add("hat", hat, hits("..4...4...4...42", a1 + 16, 4), level=-32, pan=0.25, human=0.003, verb=-18)
    s.add("hat", hat, hits("4253425342534254", a2, 16))
    s.add("hat", hat, hits("..4...4...4...4.", t, 6))
    s.add("air", swell, [(a1 - 4, 4, 60, 0.5), (b - 4, 4, 60, 0.8)], level=-32, verb=-10)
    s.add("cymbal", crash, [(a2, 1, 60, 0.4), (b, 1, 60, 0.6), (t, 1, 60, 0.4)], level=-30, verb=-10)
    return s


def theme_b_game():
    s = Song("music_b_game", "Downhill", 140, 64, GAME_LUFS)
    s.hall, s.tone = 1.5, lambda f: bell(f, 280, -2.0, 1.4) * bell(f, 3200, -2.0, 1.4) * shelf(f, 7000, 1.0)
    i = s.section("groove", 0, B_VERSE)
    a1 = s.section("A", 8, B_VERSE)
    g1 = s.section("run", 16, B_VERSE)
    b1 = s.section("B", 24, B_LIFT)
    br = s.section("break", 32, B_BREAK + B_BREAK)
    a2 = s.section("A'", 40, B_VERSE)
    b2 = s.section("B lift", 48, B_LIFT)
    g2 = s.section("run out", 56, B_VERSE)
    parts = [(B_VERSE, i, 0.36), (B_VERSE, a1, 0.36), (B_VERSE, g1, 0.46), (B_LIFT, b1, 0.44),
             (B_BREAK + B_BREAK, br, 0.34), (B_VERSE, a2, 0.44), (B_LIFT, b2, 0.52), (B_VERSE, g2, 0.42)]
    s.add("plucks", synth_pluck, [], level=-24, wide=0.5, verb=-14, echo=-13, human=0.002, duck=3, low_cut=130)
    for ch, at, v in parts:
        s.add("plucks", synth_pluck, arp(ch, at, "F#3", "D5", 4, B_PATTERN, 0.25, v, 0.25))
    s.add("pad", bright_pad, [], level=-26.5, verb=-11, human=0.008, duck=5, low_cut=150, eq=lambda f: shelf(f, 3500, -4))
    for ch, at, v in parts[1:]:
        s.add("pad", bright_pad, held(ch, at, "F#3", "D5", 4, v))
    s.add("bass", synth_bass, [], level=-20, human=0.002, duck=4)
    for ch, at, _v in parts[:4] + parts[5:]:
        s.add("bass", synth_bass, bassline(ch, at, "0:.4:r .5:.4:r .75:.4:r 1.5:.4:r 2:.4:r 2.5:.4:o 2.75:.4:r 3.5:.4:5"))
    s.add("bass", synth_bass, bassline(B_BREAK + B_BREAK, br, "0:3:r"))
    s.add("marimba", marimba, seq(B_TUNE, a1, 0.6, -1), level=-22, pan=-0.1, verb=-12, echo=-14, human=0.004)
    s.add("marimba", marimba, seq(B_SHORT, g1, 0.5, -1))
    s.add("marimba", marimba, seq(B_TUNE, a2, 0.66))
    s.add("lead", lead, seq(B_LIFT_TUNE, b1, 0.55, -1), level=-22.5, pan=0.06, verb=-10, echo=-14, human=0.003, eq=lambda f: shelf(f, 4000, -4))
    s.add("lead", lead, seq(B_SHORT, br, 0.45, -1))
    s.add("lead", lead, seq(B_TUNE, a2, 0.5, -1))
    s.add("lead", lead, seq(B_LIFT_TUNE, b2, 0.66))
    s.add("piano", piano, arp(B_BREAK + B_BREAK, br, "D4", "A5", 4, "3.2.1.0.", 0.5, 0.45, 1.5), level=-25, pan=0.2, verb=-8, echo=-12)
    s.add("kick", kick, hits("8.....7.3.8.....8.....7...8..5..", i, 32), level=-21, is_kick=True, human=0.0015)
    s.add("kick", kick, hits("8...............7.........5.....", br, 6))
    s.add("kick", kick, hits("8.....7.3.8.....8.....7...8..5..", a2, 24))
    s.add("snare", snare, hits("....7.......7..2....7..1....7.2.", a1, 24), level=-25, verb=-13, human=0.002)
    s.add("snare", snare, hits("....7.......7..2....7..1....7.2.", a2, 24))
    s.add("clap", clap, hits("....6.......7...", b1, 8), level=-28, verb=-11)
    s.add("clap", clap, hits("....6.......7...", b2, 8))
    s.add("hat", hat, hits("6253625362536254", i + 16, 28), level=-31, pan=0.22, human=0.002)
    s.add("hat", hat, hits("6253625362536254", br + 16, 28))
    s.add("open hat", open_hat, hits("..............5.", a1, 24), level=-33, pan=0.22)
    s.add("open hat", open_hat, hits("..............5.", a2, 24))
    for name, voice, p, pat in (("tom low", tom_lo, -0.3, "....5...4....4.."), ("tom mid", tom_mid, 0.2, "..3....3..3....3")):
        s.add(name, voice, hits(pat, i, 8), level=-28.5, pan=p, verb=-13, human=0.003)
        s.add(name, voice, hits(pat, g1, 8))
        s.add(name, voice, hits(pat, g2, 8))
        fill = {"tom low": "............7.66", "tom mid": "........65.5...."}[name]
        for at in (a1, b1, br, a2, b2, g2):
            s.add(name, voice, hits(fill, at - 4, 1))
    s.add("air", swell, [(b1 - 4, 4, 60, 0.6), (a2 - 8, 8, 60, 0.8), (b2 - 4, 4, 60, 0.7)], level=-32, verb=-12)
    s.add("cymbal", crash, [(at, 1, 60, v) for at, v in ((a1, .4), (b1, .5), (br, .4), (a2, .6), (b2, .6), (g2, .4))], level=-30, verb=-12)
    return s


# ---------------------------------------------------------------- THEME C "Cloud Paper"
# D lydian drifting to D major: felt piano, bells, soft voices, lots of air.

C_A = [("D2", "D F# A C#", 4), ("D2", "D E G# B", 4), ("C#2", "C# E G# B", 4), ("F#1", "F# A C# E", 4),
       ("B1", "B D F# A", 4), ("C#2", "A C# E B", 4), ("G1", "G B D A", 4), ("A1", "A D E B", 4)]
C_B = [("G1", "G B D A", 4), ("F#1", "D F# A E", 4), ("E2", "E G B D", 4), ("B1", "B D F# A", 4),
       ("G1", "G B D A", 4), ("F#1", "D F# A E", 4), ("E2", "E A B", 2), ("E2", "E G# B", 2), ("A1", "A D E", 4)]
C_IN = [("D2", "D F# A E", 4), ("D2", "D E G# B", 4), ("D2", "D F# A E", 4), ("D2", "D E G# B", 4)]
C_OUT = [("G1", "G B D A", 4), ("D2", "D F# A E", 4), ("G1", "G B D A", 4), ("A1", "A D E", 4)]

C_TUNE = ("A5:3! F#5:1 | G#5:2.5 E5:1.5 | B5:2! G#5:1 E5:1 | A5:1 F#5:2.5 r:.5 | D5:1 F#5:1 A5:2! | B5:1 A5:1 E5:2 | G5:1.5! D5:.5 B4:2 | D5:1 E5:2.5 r:.5")
C_TUNE_B = ("B5:2 D6:2! | A5:3 F#5:1 | G5:1.5 E5:.5 B5:2! | F#5:3 r:1 | B5:2! A5:1 D5:1 | A5:2 D6:2! | A5:2 B5:1? G#5:1 | E5:3.5 r:.5")
C_LOW = ("F#4:4 | E4:4 | G#4:2 E4:2 | F#4:4 | D4:4 | E4:4 | D4:4 | E4:4")
C_LOW_B = ("D4:4 | F#4:4 | G4:4 | F#4:4 | D4:4 | F#4:4 | E4:2 G#4:2 | E4:4")


def theme_c_home():
    s = Song("music_c_home", "Cloud Paper", 76, 24, HOME_LUFS)
    s.hall, s.tone = 3.6, lambda f: bell(f, 280, -2.5, 1.5) * shelf(f, 5000, 3.0)
    i = s.section("drift in", 0, C_IN)
    a = s.section("A", 4, C_A)
    b = s.section("B", 12, C_B)
    o = s.section("drift out", 20, C_OUT)
    s.add("pad", warm_pad, [], level=-24.5, verb=-6, human=0.02, low_cut=110)
    for ch, at, v in ((C_IN, i, 0.5), (C_A, a, 0.5), (C_B, b, 0.68), (C_OUT, o, 0.52)):
        s.add("pad", warm_pad, held(ch, at, "F#3", "E5", 4, v))
    s.add("voices", choir, held(C_A[4:], a + 16, "A3", "F#5", 3, 0.4), level=-28, verb=-4, human=0.03, low_cut=200)
    s.add("voices", choir, held(C_B, b, "A3", "A5", 3, 0.6))
    s.add("voices", choir, held(C_OUT, o, "A3", "F#5", 3, 0.4))
    s.add("piano", piano, seq(C_TUNE, a, 0.55), level=-18.5, pan=-0.05, verb=-7, echo=-14, human=0.014)
    s.add("piano", piano, seq(C_TUNE_B, b, 0.6))
    s.add("piano", piano, seq("B4:2 D5:2 | A5:3 r:1 | D5:1 E5:1 B5:2 | E5:3 r:1", o, 0.45))
    s.add("piano low", piano, [], level=-24, pan=0.12, verb=-8, human=0.016)
    for ch, at, v in ((C_A, a, 0.34), (C_B, b, 0.42), (C_OUT, o, 0.3)):
        s.add("piano low", piano, arp(ch, at, "A3", "B4", 3, "b.0.1.2./b.1.2.0.", 0.5, v, 2.0))
    s.add("bells", soft_bell, [], level=-27, wide=0.6, verb=-3, echo=-8, human=0.012)
    s.add("bells", soft_bell, arp(C_IN, i, "D5", "B5", 4, "0.2.3.1./1.3.0...", 0.5, 0.4, 2.0))
    s.add("bells", soft_bell, arp(C_A, a, "D5", "B5", 4, "....3.../......2.", 0.5, 0.3, 2.0))
    s.add("bells", soft_bell, arp(C_B, b, "D5", "D6", 4, "..0.2.3./.1..3.2.", 0.5, 0.36, 2.0))
    s.add("bells", soft_bell, arp(C_OUT, o, "D5", "B5", 4, "0...2.../..1...3.", 0.5, 0.32, 2.0))
    s.add("flute", flute, seq(C_TUNE_B, b, 0.42), level=-26, pan=0.2, verb=-4, echo=-12, human=0.02, lag=0.02)
    s.add("cello", cello, seq(C_LOW, a, 0.45), level=-27.5, pan=-0.25, verb=-6, human=0.02)
    s.add("cello", cello, seq(C_LOW_B, b, 0.6))
    s.add("bass", sub, [], level=-22.5, human=0.008)
    for ch, at, v in ((C_IN, i, 0.5), (C_A, a, 0.7), (C_B, b, 0.8), (C_OUT, o, 0.6)):
        s.add("bass", sub, bassline(ch, at, "0:3.6:r", v))
    s.add("brush", brush, hits("....3.......4...", b, 8), level=-35, pan=0.3, verb=-6)
    s.add("air", swell, [(a - 4, 4, 60, 0.4), (b - 4, 4, 60, 0.7), (b + 12, 4, 60, 0.4)], level=-34, verb=-6)
    return s


def theme_c_game():
    s = Song("music_c_game", "Cloud Paper (airborne)", 96, 44, GAME_LUFS)
    s.hall, s.tone = 2.6, lambda f: bell(f, 280, -2.5, 1.5) * bell(f, 3200, -1.5, 1.4) * shelf(f, 6000, 2.5)
    i = s.section("drift in", 0, C_IN)
    g = s.section("groove", 4, C_A)
    a = s.section("A", 12, C_A)
    b = s.section("B", 20, C_B)
    br = s.section("breather", 28, C_OUT)
    a2 = s.section("A'", 32, C_A)
    o = s.section("drift out", 40, C_OUT)
    parts = [(C_IN, i, 0.42), (C_A, g, 0.42), (C_A, a, 0.46), (C_B, b, 0.6), (C_OUT, br, 0.45), (C_A, a2, 0.52), (C_OUT, o, 0.42)]
    s.add("pad", warm_pad, [], level=-25, verb=-8, human=0.015, duck=3, low_cut=120)
    s.add("bells", soft_bell, [], level=-26.5, wide=0.6, verb=-6, echo=-10, human=0.006)
    s.add("bass", sub, [], level=-21.5, human=0.004, duck=3)
    for ch, at, v in parts:
        s.add("pad", warm_pad, held(ch, at, "F#3", "E5", 4, v))
        s.add("bells", soft_bell, arp(ch, at, "A4", "A5", 4, "0.2.13.2/1.3.02.3", 0.25 if at in (g, a, b, a2) else 0.5, v - 0.08, 1.5))
        s.add("bass", sub, bassline(ch, at, "0:1.4:r 1.5:.9:r 2.5:1.3:5" if at in (g, a, b, a2) else "0:3.6:r"))
    s.add("piano", piano, seq(C_TUNE, a, 0.5, -1), level=-20, pan=-0.05, verb=-9, echo=-13, human=0.009)
    s.add("piano", piano, seq(C_TUNE_B, b, 0.55, -1))
    s.add("piano", piano, seq("B4:2 D5:2 | A4:3 r:1 | D5:1 E5:1 B4:2 | E4:3 r:1", br, 0.42))
    s.add("piano", piano, seq(C_TUNE, a2, 0.55))
    s.add("flute", flute, seq(C_TUNE_B, b, 0.42), level=-26.5, pan=0.2, verb=-5, echo=-12, human=0.012)
    s.add("cello", cello, seq(C_LOW_B, b, 0.55), level=-27.5, pan=-0.25, verb=-7, human=0.014)
    s.add("cello", cello, seq(C_LOW, a2, 0.5))
    s.add("voices", choir, held(C_B, b, "A3", "A5", 3, 0.5), level=-29, verb=-5, human=0.02, low_cut=200)
    s.add("voices", choir, held(C_A, a2, "A3", "F#5", 3, 0.45))
    s.add("kick", soft_kick, hits("7.....5...6.....", g, 24), level=-23.5, is_kick=True, human=0.003)
    s.add("kick", soft_kick, hits("7.....5...6.....", a2, 8))
    s.add("brush", brush, hits("....5.......6..2", a, 16), level=-31, pan=-0.12, verb=-10, human=0.004)
    s.add("brush", brush, hits("....5.......6..2", a2, 8))
    s.add("shaker", shaker, hits("4232523242325233", g, 24), level=-33.5, pan=0.3, verb=-14, human=0.005)
    s.add("shaker", shaker, hits("4232523242325233", a2, 8))
    s.add("air", swell, [(g - 4, 4, 60, 0.4), (b - 4, 4, 60, 0.6), (a2 - 4, 4, 60, 0.6)], level=-34, verb=-8)
    return s


SONGS = {"a_home": theme_a_home, "a_game": theme_a_game, "b_home": theme_b_home, "b_game": theme_b_game,
         "c_home": theme_c_home, "c_game": theme_c_game}
TUNES = ("guitar", "kalimba", "flute", "piano", "lead", "lead guitar", "cello", "glock")
SHIPPED = "b"              # theme letters whose audio belongs in assets/audio/
DRUMS = ("frame", "kick", "slap", "snare", "clap", "rim", "wood", "hat", "open hat", "shaker", "brush", "tom low", "tom mid", "tom high", "air", "cymbal")


def check_score(song):
    """Reads the score, not the audio. Problems: a note outside the loop; two tracks a semitone (or
    a minor ninth) apart for half a beat or more, unless that is the chord's own colour; a long or
    on-the-beat tune note that is neither in the chord nor a friendly tension."""
    bad = []
    total = song.bars * 4
    covered = sum(c[1] for c in song.chords)
    if abs(covered - total) > 1e-6:
        bad.append("chords cover %g of %g beats" % (covered, total))

    def chord_at(b):
        for at, beats, bass, tones in song.chords:
            if at - 1e-6 <= b < at + beats - 1e-6:
                return [pc(x) for x in tones.split()], pc(bass[:-1])
        return [], None
    notes = [(a, d, m, name) for name, (_v, ns, _m) in song.tracks.items() if name not in DRUMS for a, d, m, _vel in ns]
    for a, d, m, name in notes:
        if not 0 <= a < total:
            bad.append("%s: note at beat %g is outside the loop" % (name, a))
        if name in TUNES and (d >= 1 or abs(a % 1) < 1e-6 and d >= 0.5):
            tones, bass = chord_at(a)
            if m % 12 not in tones + [bass] and any((m - t) % 12 == 1 for t in tones):
                bad.append("%s: bar %g, pitch %d rubs against the chord" % (name, a / 4 + 1, m))
    notes.sort()
    for i, (a, d, m, name) in enumerate(notes):
        tones, bass = chord_at(a)
        for a2, d2, m2, name2 in notes[i + 1:]:
            if a2 >= a + d:
                break
            gap = abs(m - m2)
            both = min(a + d, a2 + d2) - a2
            own = m % 12 in tones and m2 % 12 in tones
            if gap in (1, 13) and both >= (1.0 if gap == 13 or not own else 2.0) * (1 if own else 0.5):
                bad.append("bar %.2f: %s %d against %s %d for %.1f beats" % (a2 / 4 + 1, name, m, name2, m2, both))
    return bad


def main():
    args = sys.argv[1:]
    preview = None
    if "--preview" in args:
        i = args.index("--preview")
        preview = args[i + 1]
        del args[i:i + 2]
    out, unshipped = OUT, "--unshipped" in args
    if unshipped:
        i = args.index("--unshipped")
        out = args[i + 1]
        del args[i:i + 2]
        os.makedirs(out, exist_ok=True)
    only_check = "--check" in args
    args = [a for a in args if not a.startswith("--")]
    for name, make in SONGS.items():
        if args and not any(name.startswith(p) for p in args):
            continue
        if not only_check and (name[0] in SHIPPED) == unshipped:
            continue
        song = make()
        bad = check_score(song)
        print("%-14s %-32s %3d bpm  %2d bars  %6.2f s  %4d notes  score: %s" % (
            song.name, song.title, song.bpm, song.bars, song.n / SR,
            sum(len(t[1]) for t in song.tracks.values()), "ok" if not bad else "%d problems" % len(bad)))
        for b in bad[:40]:
            print("    " + b)
        if only_check:
            continue
        x = render(song)
        write_ogg(os.path.join(out, song.name + ".ogg"), x, OGG_QUALITY)
        print("    %.1f LUFS  peak %.1f dB  limiter at most %.1f dB" % (loudness(x), db(np.max(np.abs(x))), song.limited))
        sys.stdout.flush()
    if preview:
        previews(preview, out, [k for k in "abc" if (k in SHIPPED) != unshipped])


def previews(folder, source, themes):
    """One file per theme: the home loop going round into its start, a breath, then the in-game loop."""
    for key in themes:
        parts = []
        for which in ("home", "game"):
            raw = subprocess.run(["ffmpeg", "-v", "error", "-i", os.path.join(source, "music_%s_%s.ogg" % (key, which)),
                                  "-f", "f32le", "-ac", "2", "-"], capture_output=True, check=True).stdout
            x = np.frombuffer(raw, "<f4").reshape(-1, 2).astype(float)
            x = np.concatenate([x, x[:n_of(6.0)]])
            x[-n_of(4.0):] *= np.linspace(1, 0, n_of(4.0))[:, None] ** 2
            parts += [x * amp((HOME_LUFS - GAME_LUFS) if which == "game" else 0) * amp(-2), np.zeros((n_of(1.5), 2))]
        x = np.concatenate(parts[:-1])
        tmp = os.path.join(folder, "music-option-%s.tmp.wav" % key.upper())
        write_wav(tmp, np.clip(x, -0.98, 0.98))
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", tmp, "-c:a", "libmp3lame", "-b:a", "192k", tmp[:-8] + ".mp3"], check=True)
        os.remove(tmp)


if __name__ == "__main__":
    main()

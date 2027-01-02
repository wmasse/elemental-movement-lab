"""Makes the weapon and chest sounds in assets/audio/weapons/ (numpy only, no ffmpeg).

    python tools/weapon_audio.py --raw <folder> [name_prefix ...]     build (all, or some)
    python tools/weapon_audio.py --measure                            measure what is there

A shot is five layers, each doing one job, lined up to the sample:
    transient   the first 3 ms: a recorded shot, its top end, pushed hard (the crack)
    body        3 to 120 ms: one or two recorded shots, squeezed (the size)
    punch       a falling sine with added harmonics, 40 to 190 Hz (the weight; made here, because
                the recordings have almost nothing down there, and heard on small speakers by its harmonics)
    action      metal: slide, bolt, pump (recorded clicks), timed to weapon_view.gd
    tail        the recorded echo of an outdoor range, its level set by us, plus the slaps of canyon walls
then all of it through one soft clipper, so it reads as one event. Every take starts from a
different recorded shot, so the variations are real ones and not one file at five pitches.
The "_far" versions are the same guns from the far microphones: no crack, no sub, mostly canyon.

The recordings are CC0 (public domain); sources are listed in tools/THIRD_PARTY_NOTICES.txt. They
are not in the repository: <folder> holds them as firearm_x/, handgun_reload/, airsoft/, clicks3/,
metal/. Everything else is synthesised with the building blocks of tools/audio_synth.py.
"""
import os
import struct
import sys
import zlib

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import audio_synth as A
from audio_synth import SR, n_of, tt, white, filt, sweep, ramp, tone, decay, modal, put, fit, drive, bell_env

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))      # (no "..": Windows paths end at 260 letters)
OUT = os.path.join(ROOT, "assets", "audio", "weapons")
RAW = ""
LIB = "firearm_x/Prepared SFX Library/"

# When the parts move, seconds after the trigger or the start of the reload.
# The same numbers are in scripts/looks/weapons/weapon_view.gd (CYCLE, BEATS): change both.
CYCLE = {"scatter": (0.34, 0.50), "longshot": (0.42, 0.66)}
RELOAD = {"sidearm": 1.1, "repeater": 1.6, "scatter": 1.7, "longshot": 1.9}      # as scripts/weapons/arsenal.gd


# ---------------------------------------------------------------- recordings

def read_wav(path):
    """Any PCM / float .wav -> (samples x channels, rate)."""
    b = open(path, "rb").read()
    i, fmt, ext, d = 12, None, b"", b""
    while i + 8 <= len(b):
        k, n = b[i:i + 4], struct.unpack("<I", b[i + 4:i + 8])[0]
        if k == b"fmt ":
            fmt, ext = struct.unpack("<HHIIHH", b[i + 8:i + 24]), b[i + 8:i + 8 + n]
        if k == b"data":
            d = b[i + 8:i + 8 + n]
            break
        i += 8 + n + (n & 1)
    tag, ch, sr, _, _, bits = fmt
    if tag == 0xFFFE:
        tag = struct.unpack("<H", ext[24:26])[0]
    w = ch * bits // 8
    d = d[:len(d) // w * w]
    if tag == 3:
        x = np.frombuffer(d, "<f4" if bits == 32 else "<f8").astype(float)
    elif bits == 24:
        a = np.frombuffer(d, "u1").reshape(-1, 3).astype(np.int32)
        x = a[:, 0] | a[:, 1] << 8 | a[:, 2] << 16
        x = np.where(x >= 1 << 23, x - (1 << 24), x) / float(1 << 23)
    elif bits == 32:
        x = np.frombuffer(d, "<i4") / 2.0 ** 31
    else:
        x = np.frombuffer(d, "<i2") / 32768.0
    return x.reshape(-1, ch), sr


_files = {}


def cut(path, ch, at, d, lead=0.0015):
    """d seconds (a multiple of 0.01) of a recording from `at - lead`, at our sample rate. ch -1 = both mixed."""
    if path not in _files:
        _files.clear()                      # one at a time: they are big
        _files[path] = read_wav(os.path.join(RAW, path))
    x, sr = _files[path]
    i = max(0, int((at - lead) * sr))
    n = int(round(d * sr))
    y = x[i:i + n].mean(axis=1) if ch < 0 else x[i:i + n, ch]
    y = np.concatenate([y, np.zeros(n - len(y))])
    if sr != SR:
        m = n_of(d)
        Y = np.fft.rfft(y)[:m // 2 + 1]
        Y = np.concatenate([Y, np.zeros(m // 2 + 1 - len(Y))])
        y = np.fft.irfft(Y, m) * m / n
    k = n_of(0.004)
    y = y.copy()
    y[-k:] *= np.linspace(1, 0, k)
    return y


def onset(x, k=0.3):
    return int(np.argmax(np.abs(x) > k * np.max(np.abs(x))))


def shot(path, ch, at, d):
    """A recorded shot whose first loud sample is at exactly 2 ms, peak 1."""
    x = cut(path, ch, at, d, 0.004)
    i = onset(x)
    x = np.concatenate([x[max(0, i - n_of(0.002)):], np.zeros(i)])
    x = fit(x, d)
    return x / np.max(np.abs(x[:n_of(0.05)]))


def env(d, points):
    """Straight lines in dB between (seconds, dB) points."""
    t = tt(d)
    return 10 ** (np.interp(t, [p[0] for p in points], [p[1] for p in points]) / 20.0)


def level(x, ms=25.0):
    """Smoothed level of x."""
    return np.sqrt(np.maximum(filt(x ** 2, "lp", 1000.0 / ms / 2.0, 1), 1e-12))


def squeeze(x, target_db, how=0.7, ms=20.0):
    """Lifts the quiet part of a recording toward a level, leaving its grain."""
    return x * (10 ** (target_db / 20.0) / level(x, ms)) ** how


def stretch(x, k):
    """Plays x at k times the speed (k > 1: shorter and higher)."""
    n = int(len(x) / k)
    return np.interp(np.arange(n) * k, np.arange(len(x)), x)


def soft(x, drive_by=1.0, knee=0.7):
    """A clipper: straight up to `knee`, then bending over to 1."""
    y = x * drive_by
    a = np.abs(y)
    over = a > knee
    y[over] = np.sign(y[over]) * (knee + (1 - knee) * np.tanh((a[over] - knee) / (1 - knee)))
    return y


def end(x, peak_db=-1.0, fade=0.03, low=32.0):
    """Cut the rumble, fade out, set the peak."""
    n = len(x)
    x = filt(np.concatenate([x, np.zeros(n_of(0.1))]), "hp", low, 2)[:n]
    k = min(n_of(fade), n // 3)
    x[-k:] *= np.linspace(1, 0, k) ** 2
    x[:8] *= np.linspace(0, 1, 8)
    return x * 10 ** (peak_db / 20.0) / np.max(np.abs(x))


# ---------------------------------------------------------------- pieces of metal
# (file, channel, start, length): chosen by measuring every event in the recordings

METAL = {
    "release": ("handgun_reload/reload.wav", -1, 0.100, 0.09),        # magazine catch
    "mag_in": ("handgun_reload/reload.wav", -1, 0.582, 0.17),         # a magazine pushed home
    "slide": ("handgun_reload/reload.wav", -1, 1.036, 0.28),          # a slide let go
    "slam": ("airsoft/gunreload1.wav", -1, 1.268, 0.21),              # heavier, with some body
    "rattle": ("airsoft/gunreload1.wav", -1, 0.100, 0.18),
    "charge": ("airsoft/assaultriflereload1_0.wav", -1, 1.044, 0.36),
    "pump_back": ("airsoft/shotguncock_0.wav", -1, 0.050, 0.15),
    "pump_fwd": ("airsoft/shotguncock_0.wav", -1, 0.205, 0.19),
    "tick": ("clicks3/equipment_clicks3.wav", 0, 5.118, 0.04),
    "click": ("clicks3/equipment_clicks3.wav", 0, 8.004, 0.05),
    "clack": ("clicks3/equipment_clicks3.wav", 0, 9.670, 0.06),
    "cock": ("clicks3/equipment_clicks3.wav", 0, 13.148, 0.30),
    "bolt": ("clicks3/equipment_clicks3.wav", 0, 14.670, 0.24),
    "thunk": ("clicks3/equipment_clicks3.wav", 0, 18.090, 0.12),
    "latch": ("clicks3/equipment_clicks3.wav", 0, 3.272, 0.15),
    "snap": ("clicks3/equipment_clicks3.wav", 0, 20.888, 0.16),
    "clink": ("metal/clink2.wav", 0, 0.036, 0.20),
    "bing": ("metal/bing1.wav", 0, 0.026, 0.60),
    "thud": ("metal/thud3.wav", 0, 0.010, 0.30),
    "thud2": ("metal/thud2.wav", 0, 0.020, 0.40),
}


def metal(name, speed=1.0, low=0.0, top=12000.0):
    """One recorded piece of metal, peak 1. low: a soft knock put under it (our guns are heavier than an
    airsoft one), as a share of its peak."""
    x = cut(*METAL[name], lead=0.0)
    x = filt(np.concatenate([x, np.zeros(n_of(0.03))]), "lp", top, 1)
    x = filt(x, "hp", 180.0, 1)
    if speed != 1.0:
        x = stretch(x, speed)
    x = x / np.max(np.abs(x))
    if low > 0.0:
        i = onset(x, 0.5)
        k = modal([165.0 / speed ** 0.5 * 1.1, 290.0, 455.0], [0.10, 0.07, 0.05], [1.0, 0.5, 0.3], 0.12)
        put(x, k * low / np.max(np.abs(k)), i / SR)
    return x


# ---------------------------------------------------------------- shots

def punch(f0, f1, fall, t60, grit):
    """The weight of a shot: a sine falling from f0 to f1, its harmonics added by bending it."""
    d = t60 * 1.1
    t = tt(d)
    x = np.sin(2 * np.pi * np.cumsum(f1 + (f0 - f1) * np.exp(-t / fall)) / SR + 0.5) * decay(d, t60, 0.0012)
    return np.tanh(x * grit) / np.tanh(grit)


def canyon(x, slaps, d, top=2600.0):
    """Echoes off rock walls: each (seconds, gain) is x again, blurred and duller the later it comes."""
    out = np.zeros(n_of(d))
    for at, g in slaps:
        n = n_of(0.05 + 0.10 * at)
        smear = white(0.05 + 0.10 * at) * np.exp(-np.arange(n) / (n * 0.35))
        smear /= np.sqrt(np.sum(smear ** 2))
        m = len(x) + n
        y = np.fft.irfft(np.fft.rfft(x, m) * np.fft.rfft(smear, m), m)
        y = filt(y, "lp", top / (1.0 + 1.6 * at), 1)
        put(out, y, at, g)
    return out


#   body      (file, channel, time of the shot) for each take
#   second    more recordings mixed under it (gain, highest frequency kept)
#   crack     where the top end of the first milliseconds comes from
#   punch     f0, f1, fall, t60, grit, gain        squeeze  level (dB) the body is held at, over its length
#   push      how hard the sum is driven into the clipper (density)   tone  (Hz, dB) points of its equaliser
#   tail      file, channel, shot, where its echo starts    tail_db  (seconds, dB) line the echo is laid on
#   action    (seconds, piece, speed, gain)        far      the far microphones
GUNS = {
    "sidearm": {
        "d": 0.80,
        "body": [(LIB + "Walther PPQ/X_39P.wav", 0, 1.4079), (LIB + "Walther PPQ/X_39P.wav", 1, 6.4444), (LIB + "Walther PPQ/X_39P.wav", 0, 10.6612),
                 (LIB + "Walther PPQ/X_39P.wav", 1, 1.4069), (LIB + "Walther PPQ/X_39P.wav", 0, 6.4454)],
        "second": [(LIB + "1911/A_42P.wav", 1, 0.9419), (LIB + "1911/A_42P.wav", 1, 5.0021), (LIB + "1911/A_42P.wav", 0, 0.9415),
                   (LIB + "1911/A_42P.wav", 0, 5.0015), (LIB + "1911/A_42P.wav", 1, 0.9419)],
        "second_gain": 0.75, "second_top": 2200.0,
        "crack": 1.5, "hold": [(0, 0), (0.008, -3), (0.03, -11), (0.07, -21), (0.14, -34)],
        "punch": (210.0, 68.0, 0.016, 0.115, 2.0, 0.50), "push": 1.7, "tone": [(180, 0), (900, 2), (3000, 7), (9000, 9)],
        "tail": (LIB + "1911/A_34P.wav", 1, 1.545, 0.13), "tail_db": [(0, -60), (0.02, -25), (0.10, -27), (0.35, -38), (0.75, -56)],
        "slaps": [(0.11, 0.10), (0.21, 0.06), (0.34, 0.035)],
        "action": [(0.030, "click", 1.1, 0.10), (0.078, "clack", 1.0, 0.13)],
        "far": [(LIB + "Walther PPQ/X_31P.wav", 1, 1.0853), (LIB + "Walther PPQ/X_31P.wav", 1, 5.2425), (LIB + "1911/A_34P.wav", 1, 1.545), (LIB + "Walther PPQ/X_31P.wav", 0, 1.0860)],
    },
    "repeater": {
        "d": 0.36,
        "body": [(LIB + "Carl Gustav M45/G_31P.wav", 0, 0.3115), (LIB + "Carl Gustav M45/G_31P.wav", 1, 3.5013), (LIB + "Carl Gustav M45/G_31P.wav", 0, 6.7291),
                 (LIB + "Carl Gustav M45/G_31P.wav", 1, 0.3103), (LIB + "Carl Gustav M45/G_31P.wav", 0, 3.5024), (LIB + "Carl Gustav M45/G_31P.wav", 1, 6.7278)],
        "second": [(LIB + "PPSh/P_30P.wav", 0, 0.9701), (LIB + "PPSh/P_30P.wav", 1, 4.3872), (LIB + "PPSh/P_30P.wav", 0, 8.2438),
                   (LIB + "PPSh/P_30P.wav", 1, 11.4213), (LIB + "PPSh/P_30P.wav", 0, 4.3884), (LIB + "PPSh/P_30P.wav", 1, 8.2426)],
        "second_gain": 0.65, "second_top": 9000.0,
        "crack": 1.2, "hold": [(0, 0), (0.006, -4), (0.022, -12), (0.05, -23), (0.10, -36)],
        "punch": (230.0, 92.0, 0.010, 0.075, 1.8, 0.48), "push": 2.1, "tone": [(150, 1), (700, 1), (3000, 6), (9000, 8)],
        "tail": (LIB + "Carl Gustav M45/G_20P.wav", 1, 0.345, 0.20), "tail_db": [(0, -60), (0.02, -29), (0.08, -32), (0.22, -42), (0.35, -58)],
        "slaps": [(0.10, 0.06), (0.19, 0.03)],
        "action": [(0.020, "tick", 1.2, 0.12), (0.052, "click", 1.25, 0.13)],
        "far": [(LIB + "Carl Gustav M45/G_20P.wav", 1, 0.345), (LIB + "Carl Gustav M45/G_20P.wav", 1, 2.255), (LIB + "Carl Gustav M45/G_20P.wav", 1, 5.265), (LIB + "Carl Gustav M45/G_20P.wav", 0, 0.345)],
    },
    "scatter": {
        "d": 1.30,
        "body": [(LIB + "Nova/O_21P.wav", 0, 0.4312), (LIB + "Mossberg/N_30P.wav", 1, 1.6975), (LIB + "Nova/O_21P.wav", 0, 3.4655),
                 (LIB + "Mossberg/N_30P.wav", 0, 4.9613), (LIB + "Nova/O_21P.wav", 1, 3.4660)],
        "second": [(LIB + "Model 12/K_22P.wav", 0, 0.8422), (LIB + "Model 12/K_22P.wav", 0, 7.4454), (LIB + "Model 12/K_22P.wav", 1, 0.8430),
                   (LIB + "Model 12/K_22P.wav", 1, 7.4462), (LIB + "Model 12/K_22P.wav", 0, 0.8422)],
        "second_gain": 0.9, "second_top": 1600.0,
        "crack": 1.0, "hold": [(0, 0), (0.014, -2), (0.045, -7), (0.10, -15), (0.20, -30)],
        "punch": (150.0, 50.0, 0.026, 0.190, 2.6, 0.34), "push": 2.1, "tone": [(150, 0), (700, 5), (2800, 9), (9000, 10)],
        "tail": (LIB + "Nova/O_17P.wav", 1, 0.6939, 0.30), "tail_db": [(0, -60), (0.03, -20), (0.12, -23), (0.50, -35), (1.25, -56)],
        "slaps": [(0.13, 0.15), (0.24, 0.10), (0.41, 0.06), (0.63, 0.035)],
        "action": [(0.34, "pump_back", 0.92, 0.15), (0.50, "pump_fwd", 0.92, 0.19)],
        "far": [(LIB + "Nova/O_17P.wav", 1, 0.6939), (LIB + "Nova/O_17P.wav", 1, 3.7083), (LIB + "Model 12/K_17P.wav", 1, 0.905), (LIB + "Model 12/K_17P.wav", 1, 7.055)],
    },
    "longshot": {
        "d": 1.70,
        "body": [(LIB + "Mosin Nagant/M_21P.wav", 0, 1.0346), (LIB + "Tikka/W_29P.wav", 1, 0.5773), (LIB + "Mosin Nagant/M_21P.wav", 0, 9.1564),
                 (LIB + "Arisaka/E_25P.wav", 1, 4.0301), (LIB + "Mosin Nagant/M_21P.wav", 0, 14.1382)],
        "second": [(LIB + "AR-15/D_32P.wav", 1, 0.7037), (LIB + "AR-15/D_32P.wav", 0, 0.7055), (LIB + "AR-15/D_32P.wav", 1, 5.6474),
                   (LIB + "AR-15/D_32P.wav", 0, 5.6491), (LIB + "AR-15/D_32P.wav", 1, 0.7037)],
        "second_gain": 0.8, "second_top": 12000.0,
        "crack": 2.0, "hold": [(0, 0), (0.010, -3), (0.035, -10), (0.09, -18), (0.20, -33)],
        "punch": (190.0, 54.0, 0.018, 0.150, 2.8, 0.30), "push": 2.1, "tone": [(150, -1), (700, 5), (2800, 10), (9000, 12)],
        "tail": (LIB + "Mosin Nagant/M_26P.wav", 1, 1.1379, 0.25), "tail_db": [(0, -60), (0.02, -18), (0.15, -22), (0.70, -33), (1.65, -54)],
        "slaps": [(0.15, 0.17), (0.29, 0.12), (0.49, 0.08), (0.78, 0.05), (1.05, 0.03)],
        "action": [(0.42, "bolt", 1.0, 0.10), (0.66, "cock", 1.15, 0.11)],
        "far": [(LIB + "Mosin Nagant/M_26P.wav", 1, 1.1379), (LIB + "Mosin Nagant/M_26P.wav", 1, 6.1049), (LIB + "Mosin Nagant/M_26P.wav", 1, 10.7428), (LIB + "Tikka/W_24P.wav", 1, 0.7546)],
    },
}


def echo_of(g, d):
    """The recorded echo of the range, flattened and then laid on the gun's own line."""
    f, ch, at, skip = g["tail"]
    x = cut(f, ch, at + skip, 1.0, 0.0)
    x = filt(x, "hp", 130.0, 1)
    x = squeeze(x, 0.0, 1.0, 30.0)
    # a recording ends; its echo goes on by running it again backwards, faded over the join
    k = n_of(0.15)
    y = np.concatenate([x[n_of(0.02):-n_of(0.02)], x[n_of(0.02):-n_of(0.02)][::-1]])
    j = len(y) // 2
    y[j - k:j + k] *= 1.0 + 0.3 * np.hanning(2 * k)
    y = fit(y, d)
    # duller the later it is, as air and rock take the top away
    t = tt(d)
    lo = filt(y, "lp", 1100.0, 1)
    mix = np.exp(-t / (d * 0.35))
    return (y * mix + lo * (1 - mix)) * env(d, g["tail_db"])


def tone_eq(x, points):
    """Equaliser: dB at each frequency, straight lines between on a log scale."""
    f = np.maximum(np.fft.rfftfreq(len(x), 1.0 / SR), 20.0)
    g = np.interp(np.log(f), [np.log(p[0]) for p in points], [p[1] for p in points])
    return np.fft.irfft(np.fft.rfft(x) * 10 ** (g / 20.0), len(x))


def near(name, i):
    g = GUNS[name]
    d = g["d"]
    b = shot(*g["body"][i], 0.30)
    s = shot(*g["second"][i], 0.30)
    s = filt(s, "lp", g["second_top"], 1)
    mix = fit(b + g["second_gain"] * s, d)
    # body: the recordings squeezed onto a line of our own, so every take is equally big
    line = env(d, g["hold"])
    body = mix * (line / np.maximum(level(mix, 6.0), 0.004)) ** 0.45 * line ** 0.35
    body = tone_eq(np.concatenate([body, np.zeros(n_of(0.1))]), g["tone"])[:n_of(d)]
    body /= np.max(np.abs(body))
    # crack: the top end of the first 3 ms
    c = filt(mix, "hp", 1800.0, 1) * np.exp(-np.maximum(tt(d) - 0.002, 0) / 0.0028)
    # the microphones lose the very top: put it back as harmonics of what is there
    a = filt(np.tanh(c / np.max(np.abs(c)) * 5.0), "hp", 5000.0, 2)
    c = c / np.max(np.abs(c)) + 0.45 * a / np.max(np.abs(a))
    f0, f1, fall, t60, grit, gain = g["punch"]
    x = body + g["crack"] * c
    put(x, punch(f0, f1, fall, t60, grit), 0.0022, gain)
    x = soft(x, g["push"], 0.55)
    # the clipper flattens the front too: give the first 4 ms back a little
    x *= 1.0 + 0.35 * np.exp(-tt(d) / 0.004)
    # everything after the shot is quieter and goes on top untouched
    dry = fit(mix * env(d, [(0, 0), (0.05, -6), (0.12, -40)]), 0.13)
    x += echo_of(g, d) + canyon(dry, [(t, a * 0.8) for t, a in g["slaps"]], d)
    for at, piece, speed, vol in g["action"]:
        put(x, metal(piece, speed * A.rng.uniform(0.97, 1.03), 0.3), at, vol)
    return end(x, -1.0, 0.06)


def far(name, i):
    """From 50 m and more: the thump and the canyon; the crack has gone into the air."""
    g = GUNS[name]
    big = {"sidearm": 0.9, "repeater": 0.6, "scatter": 1.5, "longshot": 1.9}[name]
    b = shot(*g["far"][i], 0.50)
    d = big
    x = fit(b * env(0.50, [(0, 0), (0.10, -5), (0.25, -16), (0.5, -40)]), d)
    x = filt(x, "lp", 1900.0 if name != "longshot" else 2600.0, 1)
    x = x / np.max(np.abs(x))
    f0, f1, fall, t60, grit, gain = g["punch"]
    put(x, punch(f0 * 0.8, f1 * 1.15, fall, t60 * 1.3, 1.5), 0.004, gain * 0.35)
    x = filt(x, "hp", 75.0, 1)
    tail = echo_of(dict(g, tail_db=[(0, -60), (0.03, -15), (0.2, -19), (d * 0.6, -30), (d, -52)]), d)
    x += filt(tail, "lp", 1500.0, 1) + canyon(fit(x, 0.12), [(0.12, 0.30), (0.26, 0.22), (0.44, 0.14), (0.7, 0.08)], d, 1700.0)
    return end(soft(x, 1.2, 0.6), -2.0, 0.10)


# ---------------------------------------------------------------- handling

def beats(d, parts):
    """parts: (seconds, piece, speed, gain, low)."""
    x = np.zeros(n_of(d))
    for at, piece, speed, gain, low in parts:
        put(x, metal(piece, speed, low), at, gain)
    # a small dry space round it, or it sounds glued on
    x = A.reverb(np.concatenate([x, np.zeros(n_of(0.05))]), 0.16, 0.10, 4500.0)
    return end(soft(fit(x, d), 1.1, 0.7), -3.0, 0.05, 90.0)


def slosh(d, f0, f1):
    """Ink moving in a glass: the one sound that says these are not ordinary guns."""
    x = sweep(white(d), ramp(d, f0, f1), "bp", 5.0) * bell_env(d, 0.35, 1.5)
    for k in range(int(d * 26)):
        put(x, A.plip(A.rng.uniform(380, 800), A.rng.uniform(900, 1700), 0.035), A.rng.uniform(0.0, d * 0.8), 0.25)
    return x / np.max(np.abs(x))


def with_slosh(x, at, d, gain, f0=500.0, f1=1100.0):
    put(x, slosh(d, f0, f1), at, gain)
    return end(x, -3.0, 0.05, 90.0)


# Written out at these lengths; reload() fits them to RELOAD.
WRITTEN = {"sidearm": 1.2, "repeater": 1.7, "scatter": 1.9, "longshot": 2.2}
RELOADS = {
    "sidearm": ([(0.10, "release", 1.0, 0.45, 0.2), (0.20, "rattle", 1.3, 0.22, 0.0), (0.60, "mag_in", 1.0, 0.75, 0.5), (0.95, "slide", 1.0, 0.95, 0.45)], (0.34, 0.24, 0.10)),
    "repeater": ([(0.14, "release", 0.85, 0.50, 0.3), (0.24, "rattle", 1.0, 0.28, 0.0), (0.78, "latch", 0.95, 0.45, 0.3), (0.90, "slam", 0.95, 0.85, 0.6), (1.30, "charge", 1.15, 0.90, 0.4)], (0.46, 0.28, 0.12)),
    "scatter": ([(0.22, "thunk", 1.0, 0.65, 0.5), (0.34, "tick", 0.9, 0.35, 0.0), (0.58, "thunk", 1.06, 0.68, 0.5), (0.70, "tick", 0.95, 0.35, 0.0), (0.94, "thunk", 0.96, 0.72, 0.5), (1.06, "tick", 0.9, 0.38, 0.0),
                 (1.40, "pump_back", 0.90, 0.90, 0.6), (1.56, "pump_fwd", 0.90, 1.00, 0.7)], (0.10, 0.20, 0.06)),
    "longshot": ([(0.16, "bolt", 0.95, 0.60, 0.3), (0.62, "release", 0.80, 0.45, 0.3), (0.74, "rattle", 0.95, 0.24, 0.0), (1.20, "mag_in", 0.85, 0.80, 0.6), (1.70, "cock", 0.95, 0.95, 0.5)], (0.86, 0.26, 0.10)),
}
EQUIPS = {
    "sidearm": (0.42, [(0.03, "rattle", 1.5, 0.22, 0.0), (0.16, "slide", 1.15, 0.90, 0.4)]),
    "repeater": (0.60, [(0.03, "rattle", 1.2, 0.28, 0.0), (0.24, "charge", 1.25, 0.90, 0.45)]),
    "scatter": (0.70, [(0.03, "rattle", 1.0, 0.25, 0.0), (0.22, "pump_back", 0.95, 0.85, 0.6), (0.38, "pump_fwd", 0.95, 1.00, 0.7)]),
    "longshot": (0.80, [(0.03, "rattle", 0.9, 0.28, 0.2), (0.28, "cock", 1.0, 0.95, 0.5)]),
}


def reload(name):
    parts, (at, d, gain) = RELOADS[name]
    k = RELOAD[name] / WRITTEN[name]
    return with_slosh(beats(RELOAD[name], [(p[0] * k,) + p[1:] for p in parts]), at * k, d, gain)


def equip(name):
    d, parts = EQUIPS[name]
    x = beats(d, parts)
    w = sweep(A.pink(0.22), ramp(0.22, 500.0, 1800.0), "bp", 1.2) * bell_env(0.22, 0.6, 1.5)
    put(x, w / np.max(np.abs(w)), 0.0, 0.10)
    return end(x, -3.0, 0.05, 90.0)


def dry(i):
    x = np.zeros(n_of(0.14))
    put(x, metal("click", [1.25, 1.12][i], 0.25), 0.002, 1.0)
    put(x, metal("tick", [1.1, 1.2][i]), 0.030, 0.35)
    return end(x, -4.0, 0.03, 120.0)


# ---------------------------------------------------------------- what a hit tells you
# These sit between 1.5 and 6 kHz with a dry knock under them: clear of the shot's own weight,
# short enough to be counted, and they climb: hit, heavy hit, out.

def splat(d, top):
    x = sweep(white(d), ramp(d, top, top * 0.25), "bp", 1.6) * decay(d, d * 0.9, 0.0006)
    return x / np.max(np.abs(x))


def hit(i):
    d = 0.16
    x = np.zeros(n_of(d))
    p = [1.0, 1.03, 0.97][i]
    put(x, modal([2350.0 * p, 3560.0 * p, 5900.0 * p], [0.075, 0.05, 0.025], [1.0, 0.55, 0.35], 0.10), 0.0, 0.55)
    put(x, metal("clink", 1.5 * p)[:n_of(0.05)] * np.exp(-tt(0.05) / 0.014), 0.0, 0.5)
    put(x, splat(0.07, 5200.0), 0.002, 0.30)
    put(x, modal([310.0, 520.0], [0.05, 0.035], [1.0, 0.5], 0.06), 0.0, 0.45)
    return end(soft(x, 1.5, 0.6), -2.0, 0.04, 120.0)


def hit_heavy(i):
    d = 0.30
    x = np.zeros(n_of(d))
    p = [1.0, 1.03][i]
    put(x, metal("thud", 1.1 * p, 0.6), 0.0, 0.8)
    put(x, modal([1760.0 * p, 2640.0 * p, 4400.0 * p], [0.16, 0.11, 0.05], [1.0, 0.6, 0.35], 0.20), 0.0, 0.55)
    put(x, modal([2350.0 * p, 3520.0 * p], [0.15, 0.09], [1.0, 0.5], 0.18), 0.045, 0.50)
    put(x, splat(0.14, 4200.0), 0.003, 0.35)
    put(x, punch(190.0, 80.0, 0.02, 0.10, 1.8), 0.0, 0.45)
    return end(soft(x, 1.5, 0.6), -1.5, 0.06, 60.0)


def elim():
    """Out: a break, a drop of weight, and two notes going up a fifth, rung on glass."""
    d = 0.95
    x = np.zeros(n_of(d))
    put(x, metal("thud2", 1.0, 0.7), 0.0, 0.7)
    put(x, splat(0.22, 6500.0), 0.0, 0.45)
    put(x, punch(170.0, 52.0, 0.03, 0.26, 2.0), 0.0, 0.75)
    for at, f, g in ((0.050, 1174.7, 0.60), (0.135, 1760.0, 0.75)):
        put(x, modal([f, f * 2.0, f * 2.76, f * 5.4], [0.50, 0.28, 0.16, 0.05], [1.0, 0.35, 0.22, 0.14], 0.60), at, g)
    for k in range(7):                                       # the last of the ink coming down
        put(x, A.plip(A.rng.uniform(1200, 2200), A.rng.uniform(2600, 4200), 0.03), 0.16 + k * 0.045 + A.rng.uniform(0, 0.02), 0.09)
    x = fit(A.reverb(soft(x, 1.3, 0.6), 0.45, 0.16, 5000.0), d)
    return end(x, -1.0, 0.12, 40.0)


def hurt(i):
    """You were hit: low and close, the opposite of the bright hit you give."""
    d = 0.34
    x = np.zeros(n_of(d))
    put(x, punch([150.0, 138.0][i], 58.0, 0.03, 0.20, 2.6), 0.0, 1.0)
    put(x, metal("thud", 0.75, 0.5, 2600.0), 0.0, 0.7)
    put(x, filt(splat(0.20, 1700.0), "lp", 2200.0, 1), 0.002, 0.6)
    return end(soft(x, 1.6, 0.6), -1.5, 0.08, 40.0)


def whiz(i):
    """A shot passing your head: a small crack, then air sliding down in pitch."""
    d = [0.26, 0.30, 0.22, 0.28][i]
    f = [5200.0, 4300.0, 6000.0, 4800.0][i]
    x = sweep(white(d), ramp(d, f, f * 0.24, 0.8), "bp", 3.5) * bell_env(d, 0.16, 1.6)
    x /= np.max(np.abs(x))
    x += 0.35 * tone(ramp(d, f * 0.55, f * 0.16, 0.8)) * bell_env(d, 0.18, 2.5)
    c = white(0.006) * np.exp(-tt(0.006) / 0.0012)
    put(x, filt(np.concatenate([c, np.zeros(400)]), "hp", 2500.0, 1), d * 0.10, 0.5)
    return end(soft(x, 1.2, 0.6), -3.0, 0.05, 300.0)


# ---------------------------------------------------------------- the chests

def chest_hum():
    """A loop (4 s, closes on itself): warm, two low glass notes beating, a slow breath. Quiet by design."""
    d = 4.0
    t = tt(d)
    x = np.zeros(len(t))
    for f, a, r, ph in ((220.0, 1.0, 1, 0.0), (220.5, 0.7, 2, 1.0), (330.0, 0.55, 1, 2.0), (440.25, 0.30, 3, 0.5), (659.25, 0.16, 2, 4.0), (1320.0, 0.05, 3, 1.2)):
        x += a * np.sin(2 * np.pi * f * t + ph) * (0.72 + 0.28 * np.sin(2 * np.pi * r * t / d + ph))
    n = filt(white(d), "bp", 1500.0, 3.0)
    x += 0.10 * n / np.std(n) * (0.5 + 0.5 * np.sin(2 * np.pi * t / d)) ** 2
    return x * 10 ** (-9.0 / 20) / np.max(np.abs(x))


def chest_open():
    d = 1.35
    x = np.zeros(n_of(d))
    put(x, metal("latch", 0.95, 0.5), 0.0, 0.75)
    put(x, metal("snap", 0.90, 0.5), 0.090, 0.60)
    w = sweep(A.pink(0.50), ramp(0.50, 260.0, 2400.0), "bp", 1.3) * bell_env(0.50, 0.55, 1.5)
    put(x, w / np.max(np.abs(w)), 0.10, 0.34)
    put(x, punch(120.0, 58.0, 0.05, 0.26, 1.6), 0.16, 0.50)
    for k, f in enumerate((587.3, 880.0, 1174.7, 1760.0)):     # D A D A: the same two notes the "out" sound uses
        put(x, modal([f, f * 2.0, f * 2.76], [0.75, 0.4, 0.2], [1.0, 0.3, 0.18], 0.85), 0.20 + 0.065 * k, 0.26 + 0.05 * k)
    put(x, metal("thud2", 0.9, 0.5, 3500.0), 0.42, 0.45)       # the lid reaching its stop
    x = fit(A.reverb(x, 0.6, 0.18, 5500.0), d)
    return end(soft(x, 1.1, 0.7), -2.0, 0.20, 45.0)


SOUNDS = {}
for _w in GUNS:
    for _i in range(len(GUNS[_w]["body"])):
        SOUNDS["wpn_%s_fire_%d" % (_w, _i + 1)] = (lambda w=_w, i=_i: near(w, i))
    for _i in range(len(GUNS[_w]["far"])):
        SOUNDS["wpn_%s_fire_far_%d" % (_w, _i + 1)] = (lambda w=_w, i=_i: far(w, i))
    SOUNDS["wpn_%s_reload" % _w] = (lambda w=_w: reload(w))
    SOUNDS["wpn_%s_equip" % _w] = (lambda w=_w: equip(w))
for _n, _f, _c in (("wpn_dry", dry, 2), ("wpn_hit", hit, 3), ("wpn_hit_heavy", hit_heavy, 2), ("wpn_hurt", hurt, 2), ("wpn_whiz", whiz, 4)):
    for _i in range(_c):
        SOUNDS["%s_%d" % (_n, _i + 1)] = (lambda f=_f, i=_i: f(i))
SOUNDS["wpn_elim"] = elim
SOUNDS["chest_open"] = chest_open
SOUNDS["chest_hum"] = chest_hum


# ---------------------------------------------------------------- measuring

def k_weight(x):
    """The ear's weighting used for loudness (ITU-R BS.1770), near enough, in the frequency domain."""
    f = np.fft.rfftfreq(len(x), 1.0 / SR)
    g = (f / 38.0) ** 2 / (1.0 + (f / 38.0) ** 2) * 10 ** (4.0 / 20 * (f / 1700.0) ** 2 / (1.0 + (f / 1700.0) ** 2))
    return np.fft.irfft(np.fft.rfft(x) * g, len(x))


def measure(x):
    db = lambda v: 20 * np.log10(max(float(v), 1e-9))
    p = np.max(np.abs(x))
    top = int(np.argmax(np.abs(x[:n_of(0.06)])))
    near_top = np.abs(x[:top + 1])
    i10 = int(np.argmax(near_top > 0.1 * near_top[-1]))
    k = k_weight(np.concatenate([x, np.zeros(n_of(0.4))]))
    w = n_of(0.05)
    c = np.cumsum(np.concatenate([[0.0], k ** 2]))
    loud = 10 * np.log10(np.max(c[w:] - c[:-w]) / w + 1e-12) - 0.69
    h = x[:n_of(0.06)]
    X = np.abs(np.fft.rfft(h, 8192)) ** 2
    f = np.fft.rfftfreq(8192, 1.0 / SR)
    bands = [100.0 * X[(f >= a) & (f < b)].sum() / (X.sum() + 1e-12) for a, b in ((20, 120), (120, 500), (500, 2000), (2000, 6000), (6000, 20000))]
    m = n_of(0.01)
    e = np.array([np.sqrt(np.mean(x[i:i + m] ** 2)) for i in range(0, len(x) - m, m // 2)])
    tail = [next((i * 0.005 for i in range(int(np.argmax(e)), len(e)) if np.max(e[i:]) < e.max() * 10 ** (-q / 20)), len(x) / SR) for q in (20, 40)]
    return {"s": len(x) / SR, "peak": db(p), "attack_ms": 1000.0 * (top - i10) / SR, "crest": db(p) - db(np.sqrt(np.mean(x[:n_of(0.2)] ** 2))),
            "loud50": loud, "bands": bands, "t20": tail[0], "t40": tail[1], "clip": int(np.sum(np.abs(x) >= 0.999)), "end": db(np.max(np.abs(x[-32:])))}


def report():
    print("%-26s %5s %6s %7s %6s %7s  %-24s %5s %5s" % ("", "s", "peak", "attack", "crest", "loud50", "sub low mid high air %", "-20dB", "-40dB"))
    total = 0
    for n in sorted(os.listdir(OUT)):
        if n.endswith(".wav"):
            x, _ = read_wav(os.path.join(OUT, n))
            total += os.path.getsize(os.path.join(OUT, n))
            m = measure(x[:, 0])
            print("%-26s %5.2f %6.1f %5.2fms %6.1f %7.1f  %-24s %5.2f %5.2f%s" % (n[:-4], m["s"], m["peak"], m["attack_ms"], m["crest"], m["loud50"],
                  " ".join("%3.0f" % b for b in m["bands"]), m["t20"], m["t40"], "  CLIPPED %d" % m["clip"] if m["clip"] else ""))
    print("%.2f MB" % (total / 1048576.0))


def main():
    global RAW
    args = sys.argv[1:]
    if "--measure" not in args:
        if "--raw" not in args:
            sys.exit(__doc__)
        i = args.index("--raw")
        RAW = args[i + 1]
        want = args[:i] + args[i + 2:]
        os.makedirs(OUT, exist_ok=True)
        for name, fn in SOUNDS.items():
            if want and not any(name.startswith(w) for w in want):
                continue
            A.rng = np.random.default_rng(zlib.crc32(name.encode()))
            A.write_wav(os.path.join(OUT, name + ".wav"), fn())
    report()


if __name__ == "__main__":
    main()

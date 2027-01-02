"""The sounds of a blow (scripts/modes/inkshot.gd, melee): a swing through the air and a body hit, three takes each.
Run: python tools/melee_audio.py        (numpy only)"""
import os, wave
import numpy as np
SR = 48000
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "audio", "weapons")


def band(x, lo, hi):
    f = np.fft.rfft(x); q = np.fft.rfftfreq(len(x), 1 / SR)
    return np.fft.irfft(f / (1 + (lo / np.maximum(q, 1)) ** 4) / (1 + (q / hi) ** 4), len(x))


def save(name, x, peak):
    x = x - x.mean()
    x[-480:] *= np.linspace(1, 0, 480)
    x = np.tanh(1.4 * x / np.abs(x).max()); x = x / np.abs(x).max() * peak
    with wave.open(os.path.join(OUT, name), "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR); w.writeframes((x * 32767).astype("<i2").tobytes())


for take in range(3):
    r = np.random.default_rng(70 + take)
    t = np.arange(int(SR * 0.30)) / SR
    mid = 0.105 + 0.008 * take
    swell = np.exp(-((t - mid) / np.where(t < mid, 0.042, 0.065)) ** 2)
    noise = r.standard_normal(len(t))
    low, high = band(noise, 250, 900), band(noise, 900, 3600)
    bright = np.exp(-((t - mid) / 0.035) ** 2)
    save("wpn_melee_%d.wav" % (take + 1), swell * low * 1.1 + bright * high * 1.3, 0.75)
    t = np.arange(int(SR * 0.32)) / SR
    f = 62 + 95 * np.exp(-t / 0.022) + 4 * take
    thud = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t / 0.075)
    noise = r.standard_normal(len(t))
    smack = band(noise, 500, 2600) * np.exp(-t / 0.014)
    cloth = band(r.standard_normal(len(t)), 200, 1100) * np.exp(-np.abs(t - 0.03) / 0.035)
    metal = sum(np.sin(2 * np.pi * q * t + r.uniform(0, 6)) * np.exp(-t / d) for q, d in [(1870 + 40 * take, 0.03), (2930, 0.022), (4410, 0.014)])
    save("wpn_melee_hit_%d.wav" % (take + 1), thud * 1.0 + smack * 1.1 + cloth * 0.5 + metal * 0.10, 0.92)

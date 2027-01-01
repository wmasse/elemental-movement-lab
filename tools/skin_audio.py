"""Shared ending for the sound scripts of the skins (tools/skin_<id>_audio.py).

    from skin_audio import *          # everything of audio_synth.py, and `build`
    @sound("dash.wav")
    def dash(): ... return finish_shot(b, d)
    build("winding_down")             # writes them all into assets/skins/winding_down/

`python tools/skin_<id>_audio.py dash tune` rebuilds only the sounds whose name starts with one of those.
Every sound takes its random seed from its name, so a rebuild gives the same file.
"""
import os
import sys
import zlib

import numpy as np

import audio_synth as A
from audio_synth import *                       # noqa: F401,F403
chord, explosion, pops = A._chord, A._explosion, A._pops

A.SOUNDS.clear()                                # only the skin's own sounds are built
SOUNDS = A.SOUNDS


def build(skin_id):
    out = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "assets", "skins", skin_id)
    os.makedirs(out, exist_ok=True)
    os.chdir(out)                               # short names: Windows has a limit on long ones
    want = [a for a in sys.argv[1:] if not a.startswith("-")]
    for name, fn in A.SOUNDS.items():
        if want and not any(name.startswith(w) for w in want):
            continue
        A.rng = np.random.default_rng(zlib.crc32(name.encode()))
        x = fn()
        (A.write_ogg if name.endswith(".ogg") else A.write_wav)(name, x)
        peak = 20 * np.log10(np.max(np.abs(x)) + 1e-9)
        rms = 20 * np.log10(np.sqrt(np.mean(x ** 2)) + 1e-9)
        print("%-20s %5.2f s  peak %6.1f dB  rms %6.1f dB" % (name, len(x) / SR, peak, rms))

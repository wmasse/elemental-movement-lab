"""Measures every file in assets/audio/ (run it after swapping or adding a sound).

    python tools/audio_check.py <output folder> [--pictures]

Writes report.csv and report.md there: length, channels, peak, loudness (EBU R128 where the
sound is long enough, else the loudest 50 ms), clipped samples, and for loops how clean the
loop point is. --pictures also saves a spectrogram per file. Exit code 1 if anything fails:
clipping, a 3D sound that is not mono, a loop with a click at its seam, over the size budget,
a music file the game does not play (or one it plays that is missing).
Needs numpy and ffmpeg.
"""
import os
import re
import subprocess
import sys

import numpy as np

SR = 44100
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "audio")
BUDGET_MB = 25.0
TABLE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "scripts", "audio", "sound_table.gd")
STEREO_OK = ("amb_", "music_")     # non-positional beds; everything else must be mono


def decode(path):
    info = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "a:0", "-show_entries",
                           "stream=channels,sample_rate", "-of", "csv=p=0", path],
                          capture_output=True, text=True, check=True).stdout.strip().split(",")
    rate, ch = int(info[0]), int(info[1])
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-f", "f32le", "-acodec", "pcm_f32le", "-"],
                         capture_output=True, check=True).stdout
    return np.frombuffer(raw, dtype="<f4").reshape(-1, ch).astype(np.float64), rate


def lufs(path):
    out = subprocess.run(["ffmpeg", "-nostats", "-i", path, "-filter_complex", "ebur128=peak=true", "-f", "null", "-"],
                         capture_output=True, text=True).stderr
    m = re.findall(r"I:\s+(-?[\d.]+) LUFS", out)
    return float(m[-1]) if m else float("nan")


def db(v):
    return 20.0 * np.log10(max(v, 1e-12))


def loudest_window(x, win=0.05):
    w = int(win * SR)
    m = np.mean(x, axis=1)
    if len(m) <= w:
        return db(np.sqrt(np.mean(m ** 2)))
    c = np.cumsum(np.concatenate([[0.0], m ** 2]))
    return db(np.sqrt(np.max(c[w:] - c[:-w]) / w))


def seam(x):
    """How much a loop clicks when it wraps. Two numbers, both ~1 or below when clean:
    the sample step across the seam against the biggest ordinary steps, and the energy above
    8 kHz in a window spanning the seam against the same measure everywhere else."""
    m = np.mean(x, axis=1)
    steps = np.abs(np.diff(m))
    step = abs(m[0] - m[-1]) / (np.percentile(steps, 99.9) + 1e-12)
    n = 1024

    def hf(block):
        spec = np.abs(np.fft.rfft(block * np.hanning(len(block))))
        f = np.fft.rfftfreq(len(block), 1.0 / SR)
        return np.sum(spec[f > 8000] ** 2)
    across = hf(np.concatenate([m[-n:], m[:n]]))
    others = [hf(m[i:i + 2 * n]) for i in range(0, len(m) - 2 * n, n)]
    return step, across / (np.percentile(others, 95) + 1e-20)


def main():
    out_dir = sys.argv[1]
    pictures = "--pictures" in sys.argv
    os.makedirs(out_dir, exist_ok=True)
    rows, problems, total = [], [], 0
    for name in sorted(os.listdir(ROOT)):
        if not name.endswith((".wav", ".ogg")):
            continue
        path = os.path.join(ROOT, name)
        total += os.path.getsize(path)
        x, rate = decode(path)
        ch = x.shape[1]
        peak = db(np.max(np.abs(x)))
        clipped = int(np.sum(np.abs(x) >= 0.999))
        is_loop = name.endswith(".ogg")
        row = {"file": name, "seconds": len(x) / rate, "channels": ch, "peak_db": peak, "lufs": lufs(path),
               "loudest_50ms_db": loudest_window(x), "clipped": clipped, "seam_step": "", "seam_hf": "",
               "kb": os.path.getsize(path) / 1024.0}
        if rate != SR:
            problems.append("%s: sample rate %d" % (name, rate))
        if clipped:
            problems.append("%s: %d clipped samples" % (name, clipped))
        if ch != 1 and not name.startswith(STEREO_OK):
            problems.append("%s: %d channels (3D sounds must be mono)" % (name, ch))
        if is_loop:
            step, hf = seam(x)
            row["seam_step"], row["seam_hf"] = "%.2f" % step, "%.2f" % hf
            if step > 1.5 or hf > 3.0:
                problems.append("%s: loop seam (step %.2f, hf %.2f)" % (name, step, hf))
        else:
            tail = db(np.max(np.abs(x[-32:])))
            if tail > -50.0:
                problems.append("%s: does not end in silence (%.1f dB)" % (name, tail))
        rows.append(row)
        if pictures:
            subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", path, "-lavfi",
                            "showspectrumpic=s=640x240:legend=0:scale=log:fscale=log:drange=90",
                            os.path.join(out_dir, os.path.splitext(name)[0] + ".png")], check=True)
    with open(TABLE, encoding="utf-8") as f:
        played = set(re.findall(r'"(music_\w+\.ogg)"', f.read()))
    there = {r["file"] for r in rows if r["file"].startswith("music_")}
    problems += ["%s: not played by the game (sound_table.gd)" % n for n in sorted(there - played)]
    problems += ["%s: named in sound_table.gd but missing" % n for n in sorted(played - there)]
    if total / 1048576.0 > BUDGET_MB:
        problems.append("total size %.1f MB is over the %.0f MB budget" % (total / 1048576.0, BUDGET_MB))

    cols = ["file", "seconds", "channels", "peak_db", "lufs", "loudest_50ms_db", "clipped", "seam_step", "seam_hf", "kb"]
    with open(os.path.join(out_dir, "report.csv"), "w", encoding="utf-8") as f:
        f.write(",".join(cols) + "\n")
        for r in rows:
            f.write(",".join(("%.2f" % r[c]) if isinstance(r[c], float) else str(r[c]) for c in cols) + "\n")
    with open(os.path.join(out_dir, "report.md"), "w", encoding="utf-8") as f:
        f.write("| " + " | ".join(cols) + " |\n|" + "---|" * len(cols) + "\n")
        for r in rows:
            f.write("| " + " | ".join(("%.1f" % r[c]) if isinstance(r[c], float) else str(r[c]) for c in cols) + " |\n")
        f.write("\n%d files, %.2f MB\n" % (len(rows), total / 1048576.0))
        f.write("\nProblems: %s\n" % ("none" if not problems else ""))
        for p in problems:
            f.write("- %s\n" % p)
    print("%d files, %.2f MB, %d problem(s)" % (len(rows), total / 1048576.0, len(problems)))
    for p in problems:
        print("  " + p)
    sys.exit(1 if problems else 0)


if __name__ == "__main__":
    main()

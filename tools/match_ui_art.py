"""The brush marks of the match HUD (assets/ui/match/*.png), made from noise. Needs numpy only.
Grey is paint density (the HUD tints it), alpha is where paint is.   python tools/match_ui_art.py"""
import struct, zlib, os
import numpy as np

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "ui", "match")
rng = np.random.default_rng(7)


def save(name, grey, alpha):
    g = (np.clip(grey, 0, 1) * 255).astype(np.uint8)
    a = (np.clip(alpha, 0, 1) * 255).astype(np.uint8)
    px = np.dstack([g, g, g, a])
    raw = b"".join(b"\0" + row.tobytes() for row in px)
    def chunk(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
    h, w = g.shape
    with open(os.path.join(OUT, name), "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0))
                + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))


def noise1(n, cells, smooth=True):
    k = rng.random(cells + 2)
    x = np.linspace(0, cells, n, endpoint=False)
    i = x.astype(int); t = x - i
    if smooth: t = t * t * (3 - 2 * t)
    return k[i] * (1 - t) + k[i + 1] * t


def noise2(h, w, ch, cw):
    k = rng.random((ch + 2, cw + 2))
    y = np.linspace(0, ch, h, endpoint=False); x = np.linspace(0, cw, w, endpoint=False)
    yi = y.astype(int); xi = x.astype(int)
    ty = (y - yi)[:, None]; tx = (x - xi)[None, :]
    ty = ty * ty * (3 - 2 * ty); tx = tx * tx * (3 - 2 * tx)
    a = k[np.ix_(yi, xi)] * (1 - tx) + k[np.ix_(yi, xi + 1)] * tx
    b = k[np.ix_(yi + 1, xi)] * (1 - tx) + k[np.ix_(yi + 1, xi + 1)] * tx
    return a * (1 - ty) + b * ty


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def stroke(name, w, h, dry, sheet=False):
    """A flat brush pulled left to right; the last `dry` share of it runs out of paint in streaks."""
    x = np.linspace(0, 1, w)[None, :]
    y = np.linspace(0, 1, h)[:, None]
    top = 0.07 + 0.045 * (noise1(w, 9) - 0.3) + 0.016 * noise1(w, 60)
    bot = 0.93 - 0.045 * (noise1(w, 8) - 0.3) - 0.016 * noise1(w, 55)
    left = 0.012 + 0.012 * noise1(h, 5) + 0.008 * noise1(h, 30)
    d = np.minimum(np.minimum((y - top) * h, (bot - y) * h), (x - left[:, None]) * w)
    bristle = 0.55 * noise1(h, 26) + 0.45 * noise1(h, 70)
    end = 1.0 - dry * (0.1 + 0.9 * bristle)
    right = (end[:, None] - x) * w + 10 * (noise2(h, w, 40, 24) - 0.5)
    if sheet:          # torn paper, not a brush: the right side like the left one, the long sides calmer
        torn = 0.012 + 0.008 * np.roll(left / 0.03, h // 3)
        d = np.minimum(np.minimum((y - (0.5 * top + 0.02)) * h, (0.5 * bot + 0.48 - y) * h), (x - left[:, None]) * w)
        right = (1.0 - torn[:, None] - x) * w
    alpha = smooth(0, 1.8, d) * smooth(0, 1.8 if sheet else 7, right)
    # dry streaks inside the tail
    tail = smooth(1.0 - dry * 1.25, 1.0, x)
    streaks = smooth(0.50, 0.66, 0.7 * noise1(h, 48)[:, None] + 0.3 * noise2(h, w, 50, 10))
    if not sheet:
        alpha *= 1 - tail * streaks
    edge = np.minimum(d, right)
    grey = 1.0 - 0.20 * np.exp(-np.clip(edge, 0, None) / 2.6) - 0.05 * noise2(h, w, 22, 5) - 0.04 * noise2(h, w, 4, 7)
    save(name, grey, alpha)


def blot(name, n, rough, drops):
    y, x = np.mgrid[0:n, 0:n] / (n - 1) * 2 - 1
    ang = (np.arctan2(y, x) / (2 * np.pi)) % 1.0
    k = 720
    def ring(c):
        v = rng.random(c); i = np.arange(k) / k * c; j = i.astype(int); t = i - j; t = t * t * (3 - 2 * t)
        return v[j % c] * (1 - t) + v[(j + 1) % c] * t
    prof = 0.84 - rough * (0.6 * ring(7) + 0.4 * ring(19))
    r = np.hypot(x, y)
    d = (prof[(ang * k).astype(int) % k] - r) * n / 2
    for _ in range(drops):
        a = rng.random() * 2 * np.pi; rr = 0.78 + 0.16 * rng.random(); s = 0.02 + 0.045 * rng.random()
        d = np.maximum(d, (s - np.hypot(x - rr * np.cos(a), y - rr * np.sin(a))) * n / 2)
    grey = 1.0 - 0.22 * np.exp(-np.clip(d, 0, None) / 3.2) - 0.07 * noise2(n, n, 5, 5)
    save(name, grey, smooth(0, 1.8, d))


os.makedirs(OUT, exist_ok=True)
stroke("stroke.png", 768, 128, 0.20)
stroke("stroke_short.png", 384, 128, 0.10)
stroke("sheet.png", 1024, 512, 0.03, sheet=True)
blot("blot.png", 256, 0.06, 0)
blot("splash.png", 256, 0.42, 14)
y, x = np.mgrid[0:256, 0:256] - 127.5
save("disc.png", np.ones((256, 256)), np.clip(126.0 - np.hypot(x, y) + 0.5, 0, 1))      # every dot and round face


def icons():
    """Every mark of scripts/ui/match/icons.gd (MARKS) in white, 8 to a row, CELL px each, out to 1.25 of its radius."""
    import re, ast
    src = open(os.path.join(os.path.dirname(OUT), "..", "..", "scripts", "ui", "match", "icons.gd"), encoding="utf8").read()
    marks = ast.literal_eval("{" + re.search(r"const MARKS := \{(.*?)\n\}", src, re.S).group(1) + "}")
    cell, fine = 128, 4
    n = cell * fine
    py, px = (np.mgrid[0:n, 0:n] + 0.5) / n * 2.5 - 1.25
    sheet_ = np.zeros((cell * -(-len(marks) // 8), cell * 8))
    for i, rows in enumerate(marks.values()):
        on = np.zeros((n, n), bool)
        for row in rows:
            v = np.array(row[1 if row[0] == "f" else 2:], float).reshape(-1, 2)
            if row[0] == "f":
                inside = np.zeros((n, n), bool)
                for (ax, ay), (bx, by) in zip(v, np.roll(v, -1, 0)):
                    if ay != by:
                        inside ^= ((ay > py) != (by > py)) & (px < (bx - ax) * (py - ay) / (by - ay) + ax)
                on |= inside
            for (ax, ay), (bx, by) in zip(v[:-1], v[1:]) if row[0] == "l" else []:
                dx, dy = bx - ax, by - ay
                f = np.clip(((px - ax) * dx + (py - ay) * dy) / (dx * dx + dy * dy), 0, 1)
                on |= np.hypot(px - ax - f * dx, py - ay - f * dy) < row[1] * 0.5
        a = on.reshape(cell, fine, cell, fine).mean((1, 3))
        sheet_[i // 8 * cell:(i // 8 + 1) * cell, i % 8 * cell:(i % 8 + 1) * cell] = a
    save("icons.png", np.ones_like(sheet_), sheet_)


icons()

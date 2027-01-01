"""The knife of the FIRE skin "Shadow Play": flat shapes cut out of hide, as signed distances
(negative = hide, positive = nothing), so that they can be joined, pierced and inset freely.

  from skin_shadow_play_cut import *       (tools/skin_shadow_play_build.py turns shapes into plates)
  python tools/skin_shadow_play_cut.py     writes assets/skins/shadow_play/cuts.png for the effects:
                                           8 drawings of 400 px, 4 across:
        0 flame, first frame   1 flame, second frame   2 feather          3 the long fretted tongue
        4 the sun's face       5 the sun's rays        6 the firebird     7 the rosette of light
  red = outline, green = the holes, blue = the painted inlay; 0.5 = the cut, a whole unit = RANGE
"""
import os
import struct
import sys
import zlib
from math import atan2, cos, pi, radians, sin, sqrt

import numpy as np

RANGE = 0.08


# ------------------------------------------------------------------ shapes: f(x, y) -> distance
def curve(pts, n=8):
    """Smooth line through the points (Catmull-Rom). Points may carry a third number (a radius)."""
    P = [np.array(p, float) for p in pts]
    out = []
    for i in range(len(P) - 1):
        a, b, c, d = P[max(i - 1, 0)], P[i], P[i + 1], P[min(i + 2, len(P) - 1)]
        for k in range(n):
            t = k / n
            out.append(0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t ** 3))
    out.append(P[-1])
    return out


def stroke(pts, n=8):
    """A brush stroke: [(x, y, radius), ...], swelling and thinning along a smooth line."""
    Q = curve(pts, n) if n > 1 else [np.array(p, float) for p in pts]

    def f(x, y):
        best = np.full(np.shape(x), 9.0)
        for a, b in zip(Q, Q[1:]):
            dx, dy = b[0] - a[0], b[1] - a[1]
            L = max(dx * dx + dy * dy, 1e-12)
            t = np.clip(((x - a[0]) * dx + (y - a[1]) * dy) / L, 0, 1)
            best = np.minimum(best, np.hypot(x - a[0] - dx * t, y - a[1] - dy * t) - np.maximum(a[2] + (b[2] - a[2]) * t, 0.0))
        return best
    return f


def poly(pts):
    """A straight-edged shape."""
    P = [np.array(p, float) for p in pts]

    def f(x, y):
        d = np.full(np.shape(x), 9.0)
        inside = np.zeros(np.shape(x), bool)
        for a, b in zip(P, P[1:] + P[:1]):
            ex, ey = b[0] - a[0], b[1] - a[1]
            wx, wy = x - a[0], y - a[1]
            t = np.clip((wx * ex + wy * ey) / max(ex * ex + ey * ey, 1e-12), 0, 1)
            d = np.minimum(d, np.hypot(wx - ex * t, wy - ey * t))
            cross = (a[1] > y) != (b[1] > y)
            with np.errstate(divide="ignore", invalid="ignore"):
                xi = a[0] + (y - a[1]) * ex / (ey if abs(ey) > 1e-12 else 1e-12)
            inside ^= cross & (x < xi)
        return np.where(inside, -d, d)
    return f


def blob(pts, n=8):
    """A smooth closed shape through the points; a point with a third value is a sharp corner."""
    P = [p[:2] for p in pts]
    sharp = [len(p) > 2 for p in pts]
    N = len(P)
    out = []
    for i in range(N):
        b, c = np.array(P[i], float), np.array(P[(i + 1) % N], float)
        a = b - (c - b) * 0.0 if sharp[i] else np.array(P[i - 1], float)
        d = c if sharp[(i + 1) % N] else np.array(P[(i + 2) % N], float)
        for k in range(n):
            t = k / n
            out.append(0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t ** 3))
    return poly(out)


def disc(cx, cy, r):
    return lambda x, y: np.hypot(x - cx, y - cy) - r


def diamond(cx, cy, rx, ry):
    return poly([(cx - rx, cy), (cx, cy - ry), (cx + rx, cy), (cx, cy + ry)])


def drop(x0, y0, x1, y1, r):
    """A teardrop: round at the first point, a tip at the second."""
    return stroke([(x0, y0, r), (x0 + (x1 - x0) * 0.45, y0 + (y1 - y0) * 0.45, r * 0.62), (x1, y1, 0.0)], 1)


def star(cx, cy, r0, r1, n, turn=0.0):
    return poly([(cx + (r1 if k % 2 == 0 else r0) * cos(turn + pi * k / n), cy + (r1 if k % 2 == 0 else r0) * sin(turn + pi * k / n)) for k in range(2 * n)])


def join(*fs):
    return lambda x, y: np.minimum.reduce([f(x, y) for f in fs])


def both(a, b):
    return lambda x, y: np.maximum(a(x, y), b(x, y))


def cut(a, *holes):
    """`a` with holes through it."""
    h = join(*holes)
    return lambda x, y: np.maximum(a(x, y), -h(x, y))


def grow(a, m):
    """Larger by m all round (smaller when m < 0)."""
    return lambda x, y: a(x, y) - m


def mirror(a):
    return lambda x, y: np.minimum(a(x, y), a(-x, y))


def flip(a):
    return lambda x, y: a(-x, y)


def at(a, dx, dy, turn=0.0, size=1.0):
    c, s = cos(-turn), sin(-turn)
    return lambda x, y: a(((x - dx) * c - (y - dy) * s) / size, ((x - dx) * s + (y - dy) * c) / size) * size


def around(a, n):
    """The same cut repeated n times round the middle; `a` is drawn round angle 0 (to the right)."""
    w = 2 * pi / n

    def f(x, y):
        r = np.hypot(x, y)
        t = (np.arctan2(y, x) + w / 2) % w - w / 2
        return a(r * np.cos(t), r * np.sin(t))
    return f


def contours(f, x0, x1, y0, y1, step, tol=0.0007):
    """The outlines of a shape as closed lines [(x, y), ...] (marching squares), thinned out."""
    nx, ny = int((x1 - x0) / step) + 2, int((y1 - y0) / step) + 2
    xs, ys = x0 + np.arange(nx) * step, y0 + np.arange(ny) * step
    X, Y = np.meshgrid(xs, ys)
    D = f(X, Y)
    D = np.where(np.abs(D) < 1e-7, 1e-7, D)
    D[0, :] = D[-1, :] = D[:, 0] = D[:, -1] = np.maximum(1e-4, np.maximum.reduce([D[0].max(), 1e-4]))
    link = {}

    def pt(j0, i0, j1, i1):
        a, b = D[j0, i0], D[j1, i1]
        t = a / (a - b)
        return (round(xs[i0] + (xs[i1] - xs[i0]) * t, 7), round(ys[j0] + (ys[j1] - ys[j0]) * t, 7))
    neg = D < 0
    code = neg[:-1, :-1] * 1 + neg[:-1, 1:] * 2 + neg[1:, 1:] * 4 + neg[1:, :-1] * 8
    E = {0: lambda j, i: pt(j, i, j, i + 1), 1: lambda j, i: pt(j, i + 1, j + 1, i + 1),
         2: lambda j, i: pt(j + 1, i, j + 1, i + 1), 3: lambda j, i: pt(j, i, j + 1, i)}
    T = {1: [(3, 0)], 2: [(0, 1)], 3: [(3, 1)], 4: [(1, 2)], 5: [(3, 0), (1, 2)], 6: [(0, 2)], 7: [(3, 2)], 8: [(2, 3)], 9: [(2, 0)],
         10: [(0, 1), (2, 3)], 11: [(2, 1)], 12: [(1, 3)], 13: [(1, 0)], 14: [(0, 3)]}
    for j, i in zip(*np.nonzero((code > 0) & (code < 15))):
        for a, b in T[int(code[j, i])]:
            link[E[a](j, i)] = E[b](j, i)
    loops = []
    while link:
        s, e = link.popitem()
        line = [s]
        while e != s and e in link:
            line.append(e)
            e = link.pop(e)
        if len(line) > 5:
            loops.append(_thin(line, tol))
    return [l for l in loops if len(l) > 2]


def _thin(line, tol):
    P = np.array(line)
    far = int(np.argmax(np.hypot(*(P - P[0]).T)))
    keep = np.zeros(len(P) + 1, bool)
    Q = np.vstack([P, P[:1]])
    keep[[0, far, len(P)]] = True
    todo = [(0, far), (far, len(P))]
    while todo:
        a, b = todo.pop()
        if b - a < 2:
            continue
        d = Q[b] - Q[a]
        L = max(np.hypot(*d), 1e-9)
        h = np.abs((Q[a + 1:b, 0] - Q[a, 0]) * d[1] - (Q[a + 1:b, 1] - Q[a, 1]) * d[0]) / L
        k = int(np.argmax(h))
        if h[k] > tol:
            m = a + 1 + k
            keep[m] = True
            todo += [(a, m), (m, b)]
    return [tuple(p) for p in Q[:-1][keep[:-1]]]


# ------------------------------------------------------------------ the drawings of the effects
def flame(second):
    """A tongue of fire with hooked side tongues. Foot at y = -1, tip near +1."""
    s = -1.0 if second else 1.0
    k = 0.10 if second else 0.0
    main = stroke([(0, -0.97, 0.10), (0, -0.78, 0.25), (-0.06 * s, -0.48, 0.33), (0.07 * s, -0.12, 0.27), (0.20 * s, 0.22, 0.185),
                   (0.12 * s, 0.52, 0.11), (-0.06 * s, 0.76 - k, 0.055), (-0.20 * s, 0.94 - k, 0.0)])
    a = stroke([(-0.10 * s, -0.66, 0.16), (-0.38 * s, -0.36, 0.145), (-0.52 * s, -0.04 - k, 0.105), (-0.46 * s, 0.22 - k, 0.055), (-0.60 * s, 0.40 - k, 0.0)])
    b = stroke([(0.12 * s, -0.60, 0.15), (0.42 * s, -0.30, 0.13), (0.60 * s, 0.00 + k, 0.10), (0.58 * s, 0.28 + k, 0.060), (0.74 * s, 0.52 + k, 0.0)])
    c = stroke([(-0.02 * s, 0.00, 0.12), (-0.20 * s, 0.24, 0.085), (-0.24 * s, 0.46 + k, 0.045), (-0.38 * s, 0.62 + k, 0.0)])
    d = stroke([(0.18 * s, -0.74, 0.10), (0.48 * s, -0.66 + k, 0.065), (0.70 * s, -0.44 + k, 0.0)])
    e = stroke([(-0.18 * s, -0.78, 0.09), (-0.44 * s, -0.72 - k * 0.5, 0.06), (-0.66 * s, -0.52, 0.0)])
    out = join(main, a, b, c, d, e)
    holes = [stroke([(-0.03 * s, -0.66, 0.0), (-0.16 * s, -0.48, 0.045), (-0.10 * s, -0.24, 0.05), (0.02 * s, -0.16, 0.0)]),        # a comma
             stroke([(0.10 * s, -0.62, 0.0), (0.16 * s, -0.42, 0.055), (0.07 * s, -0.24, 0.045), (0.10 * s, -0.02, 0.0)]),
             drop(0.16 * s, 0.10, 0.20 * s, 0.40, 0.065), drop(0.10 * s, 0.50, 0.00, 0.72 - k, 0.038),
             drop(-0.40 * s, -0.30, -0.53 * s, 0.02 - k, 0.055), drop(-0.50 * s, 0.10 - k, -0.48 * s, 0.24 - k, 0.028),
             drop(0.46 * s, -0.20, 0.59 * s, 0.10 + k, 0.050), drop(0.60 * s, 0.17 + k, 0.62 * s, 0.34 + k, 0.028),
             drop(-0.14 * s, 0.18, -0.24 * s, 0.42, 0.036), disc(0.0, -0.80, 0.055), disc(-0.13 * s, -0.76, 0.030), disc(0.13 * s, -0.76, 0.030)]
    return out, join(*holes), grow(out, -0.085)


def feather():
    """A wing panel: rivet at the foot, pierced eyes up the middle, its end cut like a flame."""
    body = blob([(0, -0.98), (0.17, -0.86), (0.13, -0.66), (0.26, -0.30), (0.34, 0.14), (0.30, 0.42), (0.47, 0.60, 1), (0.24, 0.62), (0.19, 0.76), (0.10, 0.985, 1),
                 (-0.06, 0.76), (-0.14, 0.64), (-0.34, 0.74, 1), (-0.30, 0.48), (-0.33, 0.20), (-0.25, -0.28), (-0.13, -0.66), (-0.17, -0.86)])
    eye = lambda y, w: [both(disc(-0.34 + w, y, 0.34), disc(0.34 - w, y, 0.34))]
    holes = eye(0.16, 0.115) + eye(-0.32, 0.080) + [disc(0, -0.86, 0.06), diamond(0, -0.66, 0.045, 0.07), drop(0.03, 0.56, 0.08, 0.84, 0.050),
             drop(0.20, 0.34, 0.30, 0.56, 0.032), drop(-0.20, 0.36, -0.27, 0.62, 0.032), diamond(0.205, 0.02, 0.030, 0.07), diamond(-0.205, 0.05, 0.030, 0.07),
             diamond(0.16, -0.30, 0.024, 0.055), diamond(-0.16, -0.28, 0.024, 0.055)]
    return body, join(*holes), join(both(disc(-0.55 + 0.20, 0.12, 0.60), disc(0.55 - 0.20, 0.12, 0.60)), both(disc(-0.55 + 0.15, -0.34, 0.58), disc(0.55 - 0.15, -0.34, 0.58)))


def tongue():
    """One endless tongue: a rope of S-curves with a fretted back (the afterburner)."""
    spine = curve([(0, -0.98, 0.15), (0.10, -0.72, 0.25), (-0.10, -0.40, 0.25), (0.11, -0.06, 0.21), (-0.09, 0.26, 0.155), (0.08, 0.54, 0.10), (-0.05, 0.78, 0.05), (0.05, 0.99, 0.0)], 10)
    out = [stroke(spine, 1)]
    holes = []
    for i, (x, y, r) in enumerate(spine):
        if i % 5 == 2 and i < len(spine) - 9:
            sd = 1 if (i // 5) % 2 else -1
            for m in (sd, -sd * 0.72):                     # hooked spurs down both sides
                out.append(stroke([(x + m * r * 0.5, y, r * 0.42), (x + m * (r + 0.13), y + 0.07, r * 0.26), (x + m * (r + 0.20), y + 0.21, 0.0)]))
        if i % 7 == 1 and 2 < i < len(spine) - 6:
            j = min(i + 4, len(spine) - 1)
            holes.append(drop(x, y, spine[j][0], spine[j][1], r * 0.42))
            for m in (-1, 1):
                holes.append(diamond(x + m * r * 0.70, y + 0.16, r * 0.10, r * 0.20))
    o = join(*out)
    return o, join(*holes), grow(o, -0.075)


def sun_face():
    """The sun as the theatre cuts it: horned brows, slit eyes, far too many teeth."""
    face = disc(0, 0, 0.74)
    rim = around(disc(0.845, 0, 0.055), 26)
    out = join(disc(0, 0, 0.93), around(poly([(0.90, -0.105), (1.0, 0), (0.90, 0.105)]), 26))
    eye = blob([(0.10, 0.06, 1), (0.30, 0.17), (0.56, 0.38, 1), (0.50, 0.14), (0.30, 0.03)])
    brow = blob([(0.06, 0.22, 1), (0.28, 0.33), (0.50, 0.56, 1), (0.36, 0.52), (0.18, 0.40)])
    nose = blob([(0.02, 0.03, 1), (0.075, -0.10, 1), (0.02, -0.15, 1)])
    cheek = stroke([(0.44, -0.02, 0.0), (0.60, -0.10, 0.030), (0.62, -0.26, 0.030), (0.52, -0.36, 0.0)])
    grin = blob([(-0.58, -0.10, 1), (-0.34, -0.245), (0, -0.30), (0.34, -0.245), (0.58, -0.10, 1), (0.46, -0.42), (0.20, -0.60), (0, -0.64), (-0.20, -0.60), (-0.46, -0.42)])
    teeth = []
    for k in range(-4, 5):
        x = k * 0.112
        y = -0.30 + 0.55 * x * x
        teeth.append(poly([(x - 0.060, y + 0.06), (x + 0.060, y + 0.06), (x + 0.004, y - 0.135 + 0.10 * abs(x))]))
        x += 0.056
        y = -0.635 + 1.05 * x * x
        teeth.append(poly([(x - 0.056, y - 0.06), (x + 0.056, y - 0.06), (x - 0.004, y + 0.125 - 0.10 * abs(x))]))
    holes = join(mirror(eye), mirror(brow), mirror(nose), mirror(cheek), cut(grin, *teeth), rim, diamond(0, 0.52, 0.055, 0.12), disc(0.0, 0.33, 0.035))
    return out, holes, face


def sun_rays():
    """The ring of rays round it, long and short, leaning like flames."""
    long_ray = stroke([(0.50, 0.0, 0.085), (0.68, 0.035, 0.070), (0.84, 0.01, 0.040), (0.985, -0.06, 0.0)])
    short_ray = stroke([(0.50, 0.0, 0.070), (0.62, 0.02, 0.055), (0.76, -0.03, 0.0)])
    n = 12
    ring = lambda x, y: np.maximum(np.hypot(x, y) - 0.60, 0.40 - np.hypot(x, y))
    out = join(ring, around(long_ray, n), at(around(short_ray, n), 0, 0, pi / n))
    holes = join(around(drop(0.62, 0.025, 0.84, 0.005, 0.030), n), around(diamond(0.505, 0, 0.055, 0.030), 2 * n))
    return out, holes, ring


def bird():
    """The firebird in profile, looking right: crest, hooked beak, scaled neck, a round breast."""
    neck = stroke([(-0.30, -0.66, 0.20), (-0.16, -0.48, 0.27), (-0.14, -0.20, 0.20), (-0.02, 0.06, 0.145), (0.08, 0.28, 0.150), (0.16, 0.42, 0.160)])
    beak = blob([(0.24, 0.53), (0.44, 0.50), (0.66, 0.36), (0.70, 0.16, 1), (0.56, 0.27), (0.40, 0.29), (0.56, 0.17, 1), (0.36, 0.20), (0.22, 0.30)])
    crest = []
    for a, ln in ((88, 0.50), (116, 0.60), (143, 0.58), (168, 0.46)):       # a fan of plumes, each with an eye in it
        c, q = cos(radians(a)), sin(radians(a))
        P = lambda t, b: (0.10 + c * ln * t - q * b, 0.44 + q * ln * t + c * b)
        crest.append((stroke([(*P(0.05, 0), 0.05), (*P(0.45, 0.02), 0.040), (*P(0.72, 0.0), 0.075), (*P(1.02, -0.07), 0.0)]), drop(*P(0.66, 0.0), *P(0.90, -0.035), 0.036)))
    frill = [stroke([(-0.10 - 0.03 * k, 0.16 - 0.20 * k, 0.06), (-0.30 - 0.03 * k, 0.16 - 0.20 * k, 0.045), (-0.46 - 0.02 * k, 0.27 - 0.20 * k, 0.0)]) for k in range(4)]
    spurs = [stroke([(-0.34, -0.72, 0.10), (-0.20 + 0.16 * k, -0.84, 0.055), (-0.16 + 0.20 * k, -0.985, 0.0)]) for k in range(-1, 2)]
    wattle = stroke([(0.24, 0.26, 0.05), (0.32, 0.12, 0.045), (0.26, -0.02, 0.0)])
    out = join(neck, beak, wattle, *[c[0] for c in crest], *frill, *spurs)
    eye = blob([(0.10, 0.42, 1), (0.20, 0.49), (0.33, 0.47, 1), (0.22, 0.38)])
    scales = []
    for j, (cx, cy, w, c) in enumerate([(0.04, 0.24, 0.085, 3), (-0.02, 0.08, 0.10, 3), (-0.08, -0.08, 0.12, 4), (-0.13, -0.24, 0.155, 4), (-0.16, -0.40, 0.19, 5), (-0.20, -0.56, 0.18, 4)]):
        for i in range(c):
            x = cx + w * (2 * i / (c - 1) - 1) * 0.82
            scales.append(both(disc(x, cy, 0.036), lambda px, py, yy=cy: (yy - 0.012) - py))
    holes = join(eye, *scales, drop(0.44, 0.43, 0.63, 0.30, 0.022), *[c[1] for c in crest])
    return out, holes, join(beak, grow(neck, -0.055))


def rosette():
    """The light that falls through a pierced screen: petals, eyes and a laced edge."""
    out = join(disc(0, 0, 0.16), around(both(disc(0.34, 0.24, 0.30), disc(0.34, -0.24, 0.30)), 10), around(stroke([(0.46, 0, 0.055), (0.62, 0.05, 0.065), (0.78, 0.02, 0.035), (0.90, -0.05, 0.0)]), 20),
               lambda x, y: np.abs(np.hypot(x, y) - 0.535) - 0.022, around(disc(0.96, 0, 0.022), 40), disc(0, 0, 0.1))
    holes = join(star(0, 0, 0.045, 0.105, 8), around(both(disc(0.34, 0.27, 0.285), disc(0.34, -0.27, 0.285)), 10), around(drop(0.55, 0.0, 0.76, 0.03, 0.024), 20))
    return out, holes, disc(0, 0, 0.54)


DRAWINGS = [lambda: flame(False), lambda: flame(True), feather, tongue, sun_face, sun_rays, bird, rosette]


def write_png(path, rgb):
    h, w, _ = rgb.shape
    diff = rgb.copy()
    diff[1:] -= rgb[:-1]                            # (each row as the change from the one above: a third of the size)
    raw = b"".join(b"\x02" + diff[j].tobytes() for j in range(h))

    def chunk(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))


def atlas(n=400):
    g = (np.arange(n) + 0.5) / n * 2 - 1
    X, Y = np.meshgrid(g, -g)
    sheet = np.zeros((2 * n, 4 * n, 3), np.uint8)
    for k, d in enumerate(DRAWINGS):
        px = np.stack([np.clip(0.5 - f(X, Y) / (2 * RANGE), 0, 1) for f in d()], -1)
        sheet[(k // 4) * n:(k // 4 + 1) * n, (k % 4) * n:(k % 4 + 1) * n] = np.round(px * 255).astype(np.uint8)
    return sheet


if __name__ == "__main__":
    sheet = atlas()
    here = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "assets", "skins", "shadow_play")
    os.makedirs(here, exist_ok=True)
    write_png(os.path.join(here, "cuts.png"), sheet)
    print("cuts.png %d KB" % (os.path.getsize(os.path.join(here, "cuts.png")) // 1024))
    if len(sys.argv) > 1:              # a look at it: hide, holes, inlay
        s = sheet.astype(float) / 255
        out = np.where(s[..., :1] > 0.5, np.array([[[0.66, 0.16, 0.10]]]), np.array([[[0.90, 0.86, 0.78]]]))
        out = np.where((s[..., 2:] > 0.5) & (s[..., :1] > 0.5), np.array([[[0.97, 0.64, 0.18]]]), out)
        out = np.where((np.abs(s[..., :1] - 0.53) < 0.03) | (np.abs(s[..., 1:2] - 0.48) < 0.025) & (s[..., :1] > 0.5), 0.1, out)
        out = np.where((s[..., 1:2] > 0.5) & (s[..., :1] > 0.5), np.array([[[1.0, 0.95, 0.75]]]), out)
        write_png(sys.argv[1], (out * 255).astype(np.uint8))

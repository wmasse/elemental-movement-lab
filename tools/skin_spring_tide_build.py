# Builds the parts of Sael's legendary skin "Spring Tide" -> assets/skins/spring_tide/spring_tide.glb
#
#   blender.exe --background --python tools/skin_spring_tide_build.py -- [preview_dir] [--noexport]
#
# The one who asks the sea to rise. A round midnight hood ringed like an orrery, a mask with the
# moon's own shadow across it, and behind the shoulders a great pearl crescent that opens toward the
# side he aims from. The moon's phases run round the skirt (full at the middle of the back) and down
# the tabard; pearl sashes, strings of pearls, a tide glass at the hip.
# Loose pieces for scripts/skins/water/spring_tide/rig.gd: crescent, star (hangs from its horn), glass.
# The moons in orbit are made by the rig (they show their phase in a shader).
# Keeps of Sael: covered head, calm oval mask with eyes that open, drop-shaped robe, wide sleeves
# with long tails, sashes, his own hands.
#
# The water skeleton faces the other way from the rest (front = -y here): everything is modelled
# facing +y like the other heroes and turned round at the end (H.turn_around).
import bpy, bmesh, os, sys
from math import sin, cos, pi, radians, sqrt, exp, atan2
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import skin_lib as S
import hero_lib as H
from hero_lib import V, vk, smooth, lerp, Loft, Clay, Surf, Part, Rig, sheet, tube, plate

PAL = {
    "night": "#232c6e",         # the robe
    "night_dk": "#11163f",      # hood, under-layers
    "dusk": "#4a5cb4",          # second blue: linings, inner panels
    "tide": "#86b6f4",          # soft blue: bands, water marks
    "pearl": "#f1edf8",
    "pearl_sh": "#b9bfe0",      # craters, shaded pearl
    "gold": "#e6bd62",
    "moonlit": "#fff3cf",       # the lit part of every painted moon, stars
    "mask_dark": "#2a3170",     # the moon's shadow on the mask
    "eye_moon": "#ffe9a6",
    "skin_sael": "#8f5d44",
}
HEAD_SCALE, HAND_SCALE = 1.16, 1.25      # as on the hero: the eye and finger bones sit there


def w_torso():
    return H.w_z([("pelvis", 0), ("torso", 1.08)], soft=[0, 0.07])


# ------------------------------------------------------------------ small shapes
def face_out(bm, f, want):
    f.normal_update()
    if f.normal.dot(want) < 0:
        f.normal_flip()


def star(part, place, r, mat="moonlit", n=4, inner=0.30, h=0.006, turn=0.0):
    """A faceted star lying on a surface: place(x, y, height) -> point."""
    bm = bmesh.new()
    c = bm.verts.new(place(0, 0, h * 1.6))
    want = (place(0, 0, 1.0) - place(0, 0, 0)).normalized()
    ring = []
    for k in range(n * 2):
        a = pi * k / n + pi / 2 + turn
        q = r if k % 2 == 0 else r * inner
        if n == 4 and k in (2, 6):
            q *= 0.72                         # a little taller than wide
        ring.append(bm.verts.new(place(q * cos(a), q * sin(a), h * 0.35)))
    for k in range(n * 2):
        f = bm.faces.new((c, ring[k], ring[(k + 1) % (n * 2)]))
        f.material_index = H.mi(mat)
        face_out(bm, f, want)
    part.merge(bm, recalc=False)


def patch(part, place, xl, xr, ys, h, mat, cols=4):
    """A strip of surface between x = xl(y) and xr(y)."""
    bm = bmesh.new()
    want = (place(0, 0, 1.0) - place(0, 0, 0)).normalized()
    rows = []
    for y in ys:
        a, b = xl(y), xr(y)
        rows.append([bm.verts.new(place(lerp(a, b, k / cols), y, h)) for k in range(cols + 1)])
    for A, B in zip(rows, rows[1:]):
        for k in range(cols):
            try:
                f = bm.faces.new((A[k], A[k + 1], B[k + 1], B[k]))
            except ValueError:
                continue
            if f.calc_area() < 1e-9:
                bm.faces.remove(f)
                continue
            f.material_index = H.mi(mat)
            face_out(bm, f, want)
    part.merge(bm, recalc=False)


def phase_moon(part, place, r, phase, h=0.0035, rim="gold", lit="moonlit", dark="night_dk", rim_t=None, flip=1):
    """A painted moon: phase 0 new .. 1 full, the lit side toward +x (flip = -1: toward -x)."""
    n = 10
    ys = [r * cos(pi * (k + 0.02) / (n + 0.04)) for k in range(n + 1)]
    half = lambda y: sqrt(max(r * r - y * y, 0.0))
    if phase < 0.99:
        patch(part, place, lambda y: -half(y), half, ys, h * 0.6, dark, cols=4)
    if phase > 0.01:
        t = cos(pi * phase)
        a = lambda y: half(y) * t
        if flip > 0:
            patch(part, place, a, half, ys, h, lit, cols=3)
        else:
            patch(part, place, lambda y: -half(y), lambda y: -a(y), ys, h, lit, cols=3)
    if phase > 0.6:                            # seas on the lit face
        for x, y, q in ((0.30, 0.25, 0.20), (0.12, -0.38, 0.15), (0.55, -0.12, 0.11)):
            x *= flip
            patch(part, lambda X, Y, hh, x=x, y=y: place(X + x * r, Y + y * r, hh), lambda Y, q=q: -sqrt(max((q * r) ** 2 - Y * Y, 0)),
                  lambda Y, q=q: sqrt(max((q * r) ** 2 - Y * Y, 0)), [q * r * cos(pi * k / 8.0) for k in range(9)], h * 1.5, "pearl_sh", cols=2)
    if rim:
        m = 20
        tube(part, [place(r * 1.02 * cos(2 * pi * k / m), r * 1.02 * sin(2 * pi * k / m), h * 0.8) for k in range(m + 1)],
             [rim_t or r * 0.085] * (m + 1), rim, sides=4, steps=1)


def crescent(part, c, e1, e2, R, W, T, a_mid, spread, mats, n=40):
    """A solid crescent in the plane e1, e2: R = radius of its middle line, W / T = half width / half
    thickness at the belly, horns running out to needle points `spread` either side of a_mid."""
    e3 = e1.cross(e2).normalized()
    sec = [(1.0, 0.0), (0.80, 0.62), (0.34, 1.0), (-0.30, 0.94), (-0.78, 0.55), (-1.0, 0.0), (-0.78, -0.55), (-0.30, -0.94), (0.34, -1.0), (0.80, -0.62)]
    bm = bmesh.new()
    rings = []
    for i in range(n + 1):
        t = i / n
        q = sin(pi * t)
        w = W * max(q, 0.0) ** 1.15 + 0.0012
        th = T * max(q, 0.0) ** 0.75 + 0.0012
        a = a_mid + spread * (2 * t - 1)
        d = e1 * cos(a) + e2 * sin(a)
        # the inner edge keeps to a circle of its own, set off toward the opening: a true moon shape
        o = c + d * (R + W * 0.35 * (1 - q))
        rings.append([bm.verts.new(o + d * (w * x) + e3 * (th * y)) for x, y in sec])
    k_ = len(sec)
    for A, B in zip(rings, rings[1:]):
        for k in range(k_):
            f = bm.faces.new((A[k], A[(k + 1) % k_], B[(k + 1) % k_], B[k]))
            f.material_index = H.mi(mats[1] if k in (4, 5) else mats[0])
    bm.faces.new(rings[0][::-1]).material_index = H.mi(mats[0])
    bm.faces.new(rings[-1]).material_index = H.mi(mats[0])
    part.merge(bm)

    def at(t, x, side):                       # a point on its face: t along, x across (-1..1), side +-1
        q = sin(pi * t)
        a = a_mid + spread * (2 * t - 1)
        d = e1 * cos(a) + e2 * sin(a)
        ax = abs(x)
        y = lerp(1.0, 0.62, (ax - 0.34) / 0.46) if ax > 0.34 else 0.98
        return c + d * (R + W * 0.35 * (1 - q) + (W * max(q, 0) ** 1.15) * x) + e3 * (side * (T * max(q, 0) ** 0.75) * y)
    return at, e3


def bead(part, c, r, mat="pearl", sides=7, squash=(1, 1, 1)):
    part.merge(H.ball_bm(c, r, mat, squash=squash, sides=sides))


def build():
    S.begin("water", PAL, "st_")
    H.turn_around()                         # (nothing built yet: this turns the bones into the frame we model in)
    AT = {n: p.copy() for n, p in Rig.at.items()}
    J_HEAD = AT["head"]
    sc = (J_HEAD, HEAD_SCALE)

    def chain_w(prefix, n, soft=0.06):
        names = ["c_%s_%d" % (prefix, i) for i in range(n)]
        p0, p1 = AT[names[0]], AT["c_%s_end" % prefix]
        d = (p1 - p0).normalized()
        L = (p1 - p0).length
        return H.w_chain(names, [i / float(n) for i in range(1, n)], lambda co: H.clamp01((co - p0).dot(d) / L), soft=soft), p0, d, L

    # ======================================================== TORSO: a wrapped robe, pearl at the edges
    H.group("torso")
    body = Clay(voxel=0.011, smooth_iters=6, tris=2000)
    body.loft([vk(0.82, 0.03, 0.03), vk(0.86, 0.118, 0.09, 0.104), vk(0.92, 0.142, 0.1, 0.12),
               vk(1.0, 0.128, 0.092, 0.102), vk(1.08, 0.106, 0.082, 0.080), vk(1.17, 0.115, 0.091, 0.083),
               vk(1.29, 0.14, 0.11, 0.094, y=0.004), vk(1.38, 0.158, 0.116, 0.1, y=0.005),
               vk(1.445, 0.154, 0.1, 0.096), vk(1.49, 0.104, 0.082, 0.086), vk(1.53, 0.055, 0.053, 0.056),
               vk(1.60, 0.048, 0.048, 0.048), vk(1.63, 0.03, 0.03)], "night_dk", sides=20, steps=4)
    for sx in (1, -1):
        body.ball(V(sx * 0.165, 0.0, 1.44), 0.06, "night_dk", squash=(1.0, 0.95, 0.9))
    body.into(Part("torso", w_torso(), line=0.55))
    TS = Surf(body)

    def gap(z):
        return radians(3 + 34 * H.clamp01((z - 1.16) / 0.30) ** 1.2)

    def robe_fn(u, v):
        z = lerp(1.03, 1.475, v)
        g = gap(z)
        return TS.hit(pi / 2 + g + (2 * pi - 2 * g) * u, z, 0.016 + 0.004 * sin(pi * v))
    robe = Part("robe", w_torso(), line=0.6, paint=H.paint_add(
        H.paint_folds(7, 0.24, ztop=1.42, zbot=0.98, phase=0.9), lambda co: 0.2 * smooth(1.18, 1.10, co.z)))
    sheet(robe, robe_fn, 34, 12, "night", "dusk", "pearl", 0.014, V(0, 0, 1.3), relax=1)
    for side in (0.0, 1.0):
        pts = [robe_fn(side, v / 10.0) + V(0, 0.005, 0) for v in range(11)]
        tube(robe, pts, [0.0125] * 11, "pearl", sides=6, steps=2)
        pts = [robe_fn(0.035 if side == 0 else 0.965, v / 10.0) + V(0, 0.004, 0) for v in range(11)]
        tube(robe, pts, [0.0048] * 11, "gold", sides=5, steps=2)
    # in the opening: an inner robe of soft blue, and a star on a fine chain
    for z, r in ((1.44, 0.0052), (1.40, 0.0052)):
        pts = [TS.hit(pi / 2 + radians(a), z - 0.030 * (1 - (a / 40.0) ** 2), 0.007) for a in range(-40, 41, 10)]
        tube(robe, pts, [r] * len(pts), "gold", sides=5, steps=2)
    pc = TS.hit(pi / 2, 1.345, 0.012)
    pend = Part("pendant", w_torso(), line=0.3, ao=0.3)
    star(pend, lambda x, y, h: pc + V(x, h, y), 0.034, "gold", h=0.008)
    bead(pend, pc + V(0, 0.012, 0), 0.0095, "pearl")

    # the belt: gold between two dark cords, a ringed buckle
    obi = Part("obi", w_torso(), line=0.5)
    H.surf_band(obi, TS, 1.078, 0.118, "gold", th=0.020, off=0.008, sides=30, bevel=0.3)
    for z in (1.030, 1.126):
        pts = [TS.hit(a * 2 * pi / 30, z, 0.027) for a in range(31)]
        tube(obi, pts, [0.0125] * 31, "pearl", sides=6, steps=1)
    tw = Part("obi_marks", w_torso(), line=0.0, ao=0.3)
    for k in range(22):                        # a ruler of little strokes, like the scale of an astrolabe
        a = 2 * pi * k / 22
        if abs(((a - pi / 2 + pi) % (2 * pi)) - pi) < 0.35 or abs(((a + pi / 2 + pi) % (2 * pi)) - pi) < 0.40:
            continue
        zz = 0.026 if k % 2 == 0 else 0.014
        tube(tw, [TS.hit(a, 1.078 - zz, 0.0285), TS.hit(a, 1.078 + zz, 0.0285)], [0.0038] * 2, "night_dk", sides=4, steps=1)
    BC = TS.hit(pi / 2, 1.078, 0.034)
    bk = Part("buckle", w_torso(), line=0.35, ao=0.3)
    S.torus(bk, BC, 0.044, 0.0085, "pearl", normal=V(0, 1, 0), sides=24, sec=6)
    phase_moon(bk, lambda x, y, h: BC + V(x, h, y), 0.038, 0.30, h=0.006, rim=None, lit="moonlit", dark="night_dk")

    # ======================================================== BACK: capelet, its stars, the astrolabe on the belt
    H.group("back")
    NW = 9

    def cape_r(a, v):
        back = 0.5 - 0.5 * sin(a)
        return lerp(0.086, 0.298, v ** 0.62), lerp(0.082, lerp(0.168, 0.226, back), v ** 0.8), back

    def cape_fn(u, v):
        a = pi / 2 + radians(20) + (2 * pi - radians(40)) * u
        rx, ry, back = cape_r(a, v)
        lobe = abs(sin(u * NW * pi)) ** 0.75            # swags: round below, a point where two meet
        z = 1.535 - (0.185 + 0.105 * back) * v ** 1.25 - 0.046 * v ** 2 * lobe
        fold = 0.008 * cos(u * NW * 2 * pi) * v
        return V((rx - fold) * cos(a), -0.008 + (ry - fold) * sin(a), z)

    def w_cape(co):
        k = 0.40 * smooth(0.15, 0.30, abs(co.x)) * smooth(1.50, 1.38, co.z)
        return {"torso": 1 - k, "upperarm_" + ("R" if co.x > 0 else "L"): k}
    cape = Part("cape", w_cape, line=0.6, ao=0.6, paint=lambda co: 0.30 * (0.5 + 0.5 * cos((atan2(co.y, co.x) - pi / 2) * 9.0 * 360 / 320.0 + 2.6)) ** 3 * smooth(1.49, 1.30, co.z))
    sheet(cape, cape_fn, NW * 6, 9, "night_dk", "dusk", "pearl", 0.016, V(0, 0, 1.3),
          mat_fn=lambda u, v: "pearl" if v > 0.88 else ("tide" if 0.77 < v < 0.88 else None))

    def on_cape(u0, v0):
        """place() on the capelet round one spot: x to the seen right (from outside), y up."""
        p = cape_fn(u0, v0)
        du = (cape_fn(u0 + 0.01, v0) - cape_fn(u0 - 0.01, v0)).normalized()
        up = (cape_fn(u0, v0 - 0.03) - cape_fn(u0, v0 + 0.03)).normalized()
        n = du.cross(up).normalized()
        if n.dot(V(p.x, p.y, 0.05)) < 0:
            n = -n
        du = up.cross(n).normalized()
        return lambda x, y, h: p + du * x + up * y + n * (h + 0.004)
    cs = Part("cape_stars", w_cape, line=0.0, ao=0.2)
    for u, v, r in ((0.5, 0.50, 0.032), (0.385, 0.57, 0.022), (0.615, 0.57, 0.022), (0.30, 0.42, 0.016), (0.70, 0.42, 0.016), (0.445, 0.30, 0.014), (0.555, 0.30, 0.014),
                    (0.20, 0.55, 0.020), (0.80, 0.55, 0.020), (0.10, 0.50, 0.015), (0.90, 0.50, 0.015)):
        star(cs, on_cape(u, v), r, h=0.004)
    lines = [(0.30, 0.42), (0.385, 0.57), (0.5, 0.50), (0.615, 0.57), (0.70, 0.42)]      # joined up into a constellation
    for (u0, v0), (u1, v1) in zip(lines, lines[1:]):
        pts = [cape_fn(lerp(u0, u1, k / 5.0), lerp(v0, v1, k / 5.0)) for k in range(6)]
        pts = [p + V(p.x, p.y, 0.12).normalized() * 0.004 for p in pts]
        tube(cs, pts, [0.0026] * 6, "gold", sides=4, steps=1)
    cb = Part("cape_beads", w_cape, line=0.25, ao=0.3)
    for k in range(NW + 1):                    # a pearl at every point of the hem
        p = cape_fn(min(max(k / NW, 0.005), 0.995), 0.97)
        bead(cb, p + V(p.x, p.y, 0).normalized() * 0.006 - V(0, 0, 0.010), 0.0135)
    # the collar: a pearl roll round the neck, and a moon clasp
    cl = Part("collar", "torso", line=0.45, ao=0.5)
    pts = [V(0.098 * cos(a), -0.006 + 0.094 * sin(a), 1.520 + 0.014 * sin(a) * -1) for a in [i * 2 * pi / 26 for i in range(27)]]
    tube(cl, pts, [0.0200] * 27, "pearl", sides=8, steps=1)
    CC = V(0, 0.118, 1.482)
    S.torus(cl, CC, 0.030, 0.0065, "gold", normal=V(0, 1, 0.25), sides=20, sec=6)
    bead(cl, CC, 0.027, "pearl", sides=12)
    # the astrolabe: where the sashes start and what the crescent answers to
    AC = TS.hit(-pi / 2, 1.085, 0.048)
    ast = Part("astrolabe", w_torso(), line=0.45, ao=0.5)
    S.lathe(ast, [(0, 0.094), (0.5, 0.100), (1.0, 0.092)], "night_dk", AC + V(0, 0.016, 0), AC + V(0, -0.010, 0), sides=28)
    S.torus(ast, AC + V(0, -0.006, 0), 0.098, 0.0105, "gold", normal=V(0, 1, 0), sides=30, sec=7)
    S.torus(ast, AC + V(0, -0.014, 0), 0.060, 0.0055, "gold", normal=V(0.25, 1, 0.1), sides=24, sec=6)
    for k in range(12):
        a = 2 * pi * k / 12
        d = V(cos(a), 0, sin(a))
        tube(ast, [AC + d * 0.072 + V(0, -0.012, 0), AC + d * (0.086 if k % 3 else 0.092) + V(0, -0.012, 0)], [0.004] * 2, "moonlit" if k % 3 == 0 else "gold", sides=4, steps=1)
    bead(ast, AC + V(0, -0.014, 0), 0.036, "pearl", sides=14)
    bead(ast, AC + V(0.052, -0.022, 0.030), 0.013, "tide", sides=9)

    # ======================================================== HEAD: a round hood in rings, the mask in its own shadow
    H.group("head")
    HC = V(0, 0.012, 1.668)
    ha, hb, hc = 0.096, 0.11, 0.124
    QC, QR = V(0, -0.016, 1.678), (0.131, 0.146, 0.152)
    hood = Clay(voxel=0.010, smooth_iters=5, tris=2400)
    hood.ball(QC, 1.0, "night_dk", squash=QR)
    hood.loft([vk(1.49, 0.082, 0.078), vk(1.54, 0.108, 0.1, y=-0.012), vk(1.62, 0.125, 0.127, y=-0.014)], "night_dk", sides=16, steps=2)
    # the nape: the hood is drawn to a soft point that lies back on the shoulders
    hood.loft([(V(0, -0.07, 1.72), 0.085, 0.07), (V(0, -0.120, 1.63), 0.074, 0.050), (V(0, -0.155, 1.545), 0.046, 0.030), (V(0, -0.172, 1.485), 0.012, 0.010)], "night_dk", sides=12, steps=3, ref=V(1, 0, 0))
    hp = Part("head", "head", line=0.6, scale=sc, paint=lambda co: 0.22 * smooth(1.66, 1.52, co.z))
    hood.into(hp, lambda c: "mask_dark" if (c.y > 0.09 and abs(c.x) < 0.095 and 1.53 < c.z < 1.77) else None)

    def on_hood(az, el, off=0.004):            # az from the front, el up, on the ellipsoid
        d = V(sin(az) * cos(el), cos(az) * cos(el), sin(el))
        return QC + V(d.x * (QR[0] + off), d.y * (QR[1] + off), d.z * (QR[2] + off))
    rings = Part("hood_rings", "head", line=0.3, ao=0.4, scale=sc)
    # a meridian from brow to nape, and an ecliptic crossing it aslant
    pts = []
    for k in range(19):
        a = radians(lerp(38, 200, k / 18.0))
        pts.append(QC + V(0, cos(a) * (QR[1] + 0.005), sin(a) * (QR[2] + 0.005)))
    tube(rings, pts, [0.0070] * 19, "gold", sides=6, steps=1)
    pts = []
    for k in range(25):
        az = radians(lerp(52, 308, k / 24.0))
        pts.append(on_hood(az, radians(20 + 24 * cos(az - radians(215))), 0.005))
    tube(rings, pts, [0.0070] * 25, "gold", sides=6, steps=1)
    for az, el, r in ((180, 52, 0.020), (128, 24, 0.014), (232, 44, 0.017), (92, 12, 0.011), (268, 30, 0.012)):
        bead(rings, on_hood(radians(az), radians(20 + 24 * cos(radians(az - 215))) if az != 180 else radians(64), 0.010), r, "pearl", sides=10)
    hs = Part("hood_stars", "head", line=0.0, ao=0.2, scale=sc)

    def hood_place(az, el):
        p = on_hood(az, el, 0.003)
        q = p - QC
        n = V(q.x / QR[0] ** 2, q.y / QR[1] ** 2, q.z / QR[2] ** 2).normalized()
        e1 = V(0, 0, 1).cross(n).normalized()
        e2 = n.cross(e1)
        return lambda x, y, h: p + e1 * x + e2 * y + n * h
    for az, el, r in ((205, 18, 0.018), (155, 30, 0.014), (172, -4, 0.022), (228, 2, 0.013), (135, -2, 0.013), (110, 48, 0.012), (250, 62, 0.014), (75, 40, 0.010), (285, 52, 0.010)):
        star(hs, hood_place(radians(az), radians(el)), r, h=0.003)

    def face_y(x, z, off):
        arg = 1 - (x / (ha + off)) ** 2 - (z / (hc + off)) ** 2
        y = (hb + off) * sqrt(max(arg, 0.10))
        y += 0.018 * exp(-(x / 0.02) ** 2) * exp(-((z + 0.02) / 0.04) ** 2)
        y += 0.006 * exp(-((z - 0.04) / 0.02) ** 2)
        return y

    def on_face(off):
        return lambda x, z, h: V(HC.x + x, HC.y + face_y(x, z, off) + h, HC.z + z)
    zs = [-0.128, -0.105, -0.06, -0.01, 0.04, 0.08, 0.102]
    ws = [0.01, 0.048, 0.078, 0.09, 0.09, 0.074, 0.04]

    def mask_fn(u, v):
        z = H.catmull(zs, v * 6.0)
        x = (2 * u - 1) * H.catmull(ws, v * 6.0)
        return V(HC.x + x, HC.y + face_y(x, z, 0.012), HC.z + z)
    TERM = 5                                   # columns of 16 that lie in the moon's shadow (his left)
    mask_p = Part("mask", "head", line=0.5, scale=sc)
    sheet(mask_p, mask_fn, 16, 16, "pearl", "mask_dark", "pearl", 0.014, HC, mat_fn=lambda u, v: "mask_dark" if u * 16 < TERM else None)
    marks = Part("mask_marks", "head", line=0.0, ao=0.2, scale=sc)
    # the edge of the shadow, drawn in gold
    tube(marks, [mask_fn(TERM / 16.0, v) + V(0, 0.0012, 0) for v in [0.03 + 0.94 * k / 12.0 for k in range(13)]], [0.0012] + [0.0026] * 11 + [0.0012], "gold", sides=4, steps=1)
    for sx in (1, -1):
        fl = lambda pts: [(sx * x, z) for x, z in (pts if sx > 0 else pts[::-1])]
        lid = [(0.016, 0.022), (0.034, 0.007), (0.054, 0.005), (0.072, 0.017), (0.085, 0.037), (0.07, 0.025), (0.054, 0.017), (0.034, 0.018)]
        plate(marks, fl(lid), on_face(0.0125), 0.003, "night_dk" if sx > 0 else "moonlit", cuts=0)
        t = "R" if sx > 0 else "L"
        ep = Part("mask_eye_" + t, "eye_" + t, line=0.0, ao=0.0, scale=sc)
        plate(ep, fl([(0.02, 0.013), (0.036, 0.032), (0.056, 0.036), (0.076, 0.026), (0.058, 0.012), (0.036, 0.010)]), on_face(0.0118), 0.003, "eye_moon", cuts=0)
        bead(marks, on_face(0.0145)(sx * 0.052, -0.012, 0.0), 0.0042, "gold", sides=7)
        bead(marks, on_face(0.0145)(sx * 0.052, -0.026, 0.0), 0.0030, "gold", sides=6)
    plate(marks, [(-0.013, -0.071), (0.0, -0.077), (0.013, -0.071), (0.0, -0.066)], on_face(0.0125), 0.003, "night_dk", cuts=0)

    def spot(x0, z0, r, mat, h=0.0006):
        patch(marks, lambda x, y, hh: on_face(0.0125)(x0 + x, z0 + y, hh), lambda y: -sqrt(max(r * r - y * y, 0)), lambda y: sqrt(max(r * r - y * y, 0)), [r * cos(pi * k / 8) for k in range(9)], h, mat, cols=2)
    for x0, z0, r in ((0.050, -0.055, 0.013), (0.030, -0.078, 0.007), (0.060, 0.062, 0.009)):      # craters on the lit cheek
        spot(x0, z0, r, "pearl_sh")
    for x0, z0, r in ((-0.058, 0.060, 0.0085), (-0.066, -0.040, 0.0065), (-0.044, -0.070, 0.0070)):
        star(marks, lambda x, y, h, x0=x0, z0=z0: on_face(0.0130)(x0 + x, z0 + y, h), r, "moonlit", h=0.0015)
    cr = Part("brow_moon", "head", line=0.25, ao=0.1, scale=sc)
    BM = on_face(0.016)(0.0, 0.071, 0.0)
    crescent(cr, BM, V(1, 0, 0), V(0, 0.15, 1).normalized(), 0.0165, 0.0075, 0.0045, -pi / 2, radians(128), ("gold", "gold"), n=14)
    bead(cr, BM + V(0, 0.003, 0.004), 0.0068, "pearl")
    # the rim of the hood: a gold ring round the face, pearl inside it
    rim = [mask_fn(0.0, v) + V(-0.013, -0.022, 0) for v in (0.06, 0.25, 0.45, 0.65, 0.85)]
    rim += [mask_fn(u, 1.0) + V(0, -0.018, 0.022) for u in (0.2, 0.5, 0.8)]
    rim += [mask_fn(1.0, v) + V(0.013, -0.022, 0) for v in (0.85, 0.65, 0.45, 0.25, 0.06)]
    rim += [mask_fn(0.5, 0.0) + V(0, -0.016, -0.018)]
    rim += [rim[0]]
    tube(hp, rim, [0.0205] * len(rim), "gold", sides=8, steps=3)
    inner = [HC + (p - HC) * 0.93 + V(0, 0.009, 0) for p in rim]
    tube(hp, inner, [0.0095] * len(rim), "pearl", sides=6, steps=3)
    # rays at the brow, as on a sun dial: five, the middle one a pearl
    for k, a in enumerate((-46, -23, 0, 23, 46)):
        ar = radians(a)
        b = HC + V(0.118 * sin(ar), 0.072 - 0.02 * abs(sin(ar)), 0.118 * cos(ar) + 0.002)
        d = V(sin(ar), -0.10, cos(ar)).normalized()
        ln = 0.058 - 0.014 * abs(k - 2)
        Loft([(b, 0.0095, 0.007), (b + d * ln * 0.45, 0.0075, 0.006), (b + d * ln, 0.0012, 0.0012)], ref=V(0, 1, 0)).build(rings, "gold", sides=6, steps=1)
        bead(rings, b + d * (ln + 0.006), 0.0075 if k == 2 else 0.0055, "pearl", sides=7)

    # ======================================================== the great crescent (loose)
    # centre behind the hood; it opens up and to his right, where the aim point is
    KC = V(0.0, -0.285, 1.690)
    S.piece("crescent", "torso", KC)
    cp = Part("crescent", "torso", line=0.6, ao=0.25, sharp=34.0)
    e1, e2 = V(1, 0, 0), V(0, 0, 1)
    AM = radians(232)
    at, e3 = crescent(cp, KC, e1, e2, 0.335, 0.082, 0.030, AM, radians(138), ("pearl", "gold"), n=56)
    cm = Part("crescent_marks", "torso", line=0.0, ao=0.1)
    for side in (1, -1):
        # a fine gold line that follows the outer edge, craters and stars on the face
        tube(cm, [at(t, 0.52, side) for t in [0.10 + 0.80 * k / 36.0 for k in range(37)]], [0.0012] + [0.0036] * 35 + [0.0012], "gold", sides=4, steps=1)

        def mark(t, x, side=side):
            p = at(t, x, side)
            a = AM + radians(138) * (2 * t - 1)
            d = e1 * cos(a) + e2 * sin(a)
            tg = e3.cross(d) * side
            return lambda X, Y, h: p + tg * X + d * Y + e3 * (side * (h + 0.0018))
        for t, x, r in ((0.43, -0.12, 0.026), (0.545, 0.05, 0.017), (0.50, -0.42, 0.011), (0.64, -0.20, 0.021), (0.36, 0.12, 0.014), (0.70, 0.10, 0.011), (0.29, -0.18, 0.013)):
            pl = mark(t, x)
            patch(cm, pl, lambda y, r=r: -sqrt(max(r * r - y * y, 0)), lambda y, r=r: sqrt(max(r * r - y * y, 0)), [r * cos(pi * k / 10) for k in range(11)], 0.0, "pearl_sh", cols=3)
            patch(cm, lambda X, Y, h, pl=pl, r=r: pl(X + r * 0.16, Y + r * 0.16, h), lambda y, r=r: -sqrt(max(r * r * 0.5 - y * y, 0)), lambda y, r=r: sqrt(max(r * r * 0.5 - y * y, 0)),
                  [r * 0.707 * cos(pi * k / 8) for k in range(9)], 0.0012, "pearl", cols=2)
    # gold caps on the horns, a ring for the star to hang from
    for t0, t1 in ((0.0, 0.12), (0.88, 1.0)):
        ks = [lerp(t0, t1, k / 6.0) for k in range(7)]
        pts = [at(t, 0.0, 1) * 0.5 + at(t, 0.0, -1) * 0.5 for t in ks]
        rad = [0.0045 + 0.082 * sin(pi * t) ** 1.15 * 1.05 for t in ks]
        rad = [min(r, 0.030) for r in rad]
        Loft([(p, r, r * 0.62) for p, r in zip(pts, rad)], ref=e3).build(cp, "gold", sides=8, steps=1)
    HT = at(0.985, 0.0, 1) * 0.5 + at(0.985, 0.0, -1) * 0.5        # the horn at his right
    S.torus(cp, HT + V(0, 0, -0.012), 0.012, 0.0035, "gold", normal=V(0, 1, 0), sides=12, sec=5)
    S.piece("star", "torso", HT + V(0, 0, -0.022))
    sp = Part("star", "torso", line=0.35, ao=0.1)
    q = HT + V(0, 0, -0.022)
    for k in range(4):
        bead(sp, q + V(0, 0, -0.008 - 0.019 * k), 0.0075 if k % 2 else 0.0055, "pearl" if k % 2 else "gold", sides=7)
    SC = q + V(0, 0, -0.122)
    for side in (1, -1):
        star(sp, lambda x, y, h, side=side: SC + V(x * side, h * side, y), 0.052, "gold", h=0.010, inner=0.28)
    bead(sp, SC, 0.0135, "moonlit", sides=9)

    # ======================================================== ARMS
    H.group("arms")
    for sx, tag in ((1, "R"), (-1, "L")):
        SH, EL, WR = AT["upperarm_" + tag], AT["forearm_" + tag], AT["hand_" + tag]
        slope = (WR.x - SH.x) / (SH.z - WR.z)

        def ax(z, SH=SH, slope=slope):
            return SH.x + (SH.z - z) * slope
        w_arm = H.w_z([("forearm_" + tag, 0), ("upperarm_" + tag, EL.z)], soft=0.05)
        arm = Clay(voxel=0.009, smooth_iters=5, tris=1000)
        arm.loft([vk(1.51, 0.02, 0.02, x=ax(1.5)), vk(1.485, 0.056, 0.058, x=ax(1.485)), vk(1.44, 0.067, 0.071, x=ax(1.44)),
                  vk(1.35, 0.060, 0.064, x=ax(1.35)), vk(1.26, 0.052, 0.056, x=ax(1.26)), vk(EL.z, 0.045, 0.048, x=EL.x),
                  vk(1.12, 0.043, 0.046, x=ax(1.12)), vk(1.04, 0.036, 0.038, x=ax(1.04)), vk(0.975, 0.03, 0.032, x=ax(0.975)),
                  vk(0.95, 0.02, 0.02, x=ax(0.95))], "night", sides=14, steps=3)
        arm.into(Part("arm_" + tag, w_arm, line=0.55), lambda c: "night_dk" if c.z < 1.17 else None)
        # a pearl ring and a gold one where the sleeve is sewn in
        for z, r, mt in ((1.335, 0.0085, "gold"), (1.312, 0.0060, "pearl")):
            pts = [V(ax(z) + 0.066 * cos(a), 0.070 * sin(a), z) for a in [i * 2 * pi / 18 for i in range(19)]]
            tube(Part("arm_ring_%s_%d" % (tag, int(z * 1000)), "upperarm_" + tag, line=0.25, ao=0.3), pts, [r] * 19, mt, sides=5, steps=1)

        def sleeve_fn(u, v, ax=ax, sx=sx):
            a = 2 * pi * u
            low = 0.5 - 0.5 * sin(a)
            z = lerp(1.31, 0.995 - 0.135 * low, v)
            r = lerp(0.062, 0.116 + 0.060 * low, v ** 1.25) * (1.0 + 0.040 * sin(a * 5) * v)
            return V(ax(z) + r * cos(a), r * 1.15 * sin(a) - 0.035 * v * low, z)

        def sleeve_w(co, tag=tag, EL=EL):
            up = smooth(EL.z - 0.02, EL.z + 0.06, co.z)
            return {"upperarm_" + tag: up, "forearm_" + tag: 1 - up}
        sl = Part("sleeve_" + tag, sleeve_w, line=0.6, ao=0.6, paint=H.paint_add(
            H.paint_folds(5, 0.28, ztop=1.28, zbot=0.95, centre=V(ax(1.12), 0, 0), phase=0.5), lambda co: 0.16 * smooth(1.16, 1.28, co.z)))
        sheet(sl, sleeve_fn, 22, 12, "night", "dusk", "pearl", 0.014, V(ax(1.12), 0, 1.12), closed_u=True,
              mat_fn=lambda u, v: "pearl" if v > 0.84 else ("gold" if 0.755 < v < 0.84 and False else ("tide" if 0.67 < v < 0.75 else None)))
        g = Part("sleeve_line_" + tag, sleeve_w, line=0.0, ao=0.2)
        tube(g, [sleeve_fn(k / 30.0, 0.80) + (sleeve_fn(k / 30.0, 0.80) - V(ax(1.05), -0.01, 1.05)).normalized() * 0.003 for k in range(31)], [0.0042] * 31, "gold", sides=4, steps=1)
        H.group("cloth")
        wfn, p0, d, L = chain_w("tail" + tag, 4)
        face = V(sx * 0.4, -1, 0).normalized()
        sd = face.cross(d).normalized()

        def tail_fn(u, v, p0=p0, d=d, L=L, sd=sd, face=face):
            w = lerp(0.080, 0.058, v) * (1.0 if v < 0.80 else sqrt(max(1 - ((v - 0.80) / 0.20) ** 2, 0.0)))
            return p0 + d * ((L + 0.06) * v) + sd * ((2 * u - 1) * w) + face * (0.012 * sin(v * 9.0))
        sheet(Part("sleeve_tail_" + tag, wfn, line=0.55, ao=0.35), tail_fn, 6, 18, "night", "dusk", "pearl", 0.012, p0 - face,
              mat_fn=lambda u, v: "pearl" if v > 0.80 else ("tide" if 0.70 < v < 0.76 else None))
        tm = Part("tail_moon_" + tag, wfn, line=0.0, ao=0.1)
        c0 = tail_fn(0.5, 0.52)
        phase_moon(tm, lambda x, y, h, c0=c0, sd=sd, d=d, face=face: c0 + sd * x - d * y + face * (h + 0.003), 0.030, 0.33, flip=sx)
        H.group("arms")
        top = AT["c_tail%s_0" % tag]
        Loft([(top + V(-sx * 0.07, 0.07, 0.12), 0.03, 0.02), (top + V(-sx * 0.02, 0.02, 0.05), 0.06, 0.02), (top + V(0, 0, -0.02), 0.07, 0.016)],
             ref=V(sx * 0.4, -1, 0).normalized()).build(Part("sleeve_join_" + tag, "forearm_" + tag, line=0.55, ao=0.6), "night", sides=8, steps=2)
        H.hand2(tag, WR, sx, "skin_sael", "skin_sael", scale=HAND_SCALE, curl=0.1, thick=0.92, line=0.4, length=1.1, mat_nail="moonlit")
        cu = Part("cuff_" + tag, "forearm_" + tag, line=0.3, ao=0.3)
        for z, r, mt in ((1.030, 0.010, "pearl"), (1.008, 0.0085, "gold"), (0.988, 0.0085, "pearl")):
            tube(cu, [V(ax(z) + 0.040 * cos(a), 0.042 * sin(a), z) for a in [i * 2 * pi / 14 for i in range(15)]], [r] * 15, mt, sides=6, steps=1)

    # ======================================================== LEGS
    H.group("legs")
    for sx, tag in ((1, "R"), (-1, "L")):
        X = AT["shin_" + tag].x
        KZ = AT["shin_" + tag].z
        w_leg = H.w_z([("shin_" + tag, 0), ("thigh_" + tag, KZ)], soft=0.06)
        leg = Clay(voxel=0.01, smooth_iters=5, tris=1500)
        leg.loft([vk(0.99, 0.03, 0.03, x=X), vk(0.95, 0.076, 0.084, x=X), vk(0.88, 0.1, 0.106, 0.11, x=X + sx * 0.004),
                  vk(0.74, 0.094, 0.102, 0.1, x=X + sx * 0.004), vk(0.6, 0.08, 0.088, x=X), vk(0.5, 0.072, 0.078, 0.074, x=X),
                  vk(0.43, 0.073, 0.075, 0.080, x=X), vk(0.39, 0.03, 0.03, x=X)], "night_dk", sides=14, steps=3)
        leg.loft([vk(0.42, 0.03, 0.03, x=X), vk(0.39, 0.056, 0.056, 0.066, x=X), vk(0.29, 0.052, 0.050, 0.064, x=X),
                  vk(0.18, 0.040, 0.042, 0.044, x=X), vk(0.12, 0.038, 0.040, x=X), vk(0.08, 0.02, 0.02, x=X)], "pearl", sides=12, steps=3)
        leg.into(Part("leg_" + tag, w_leg, line=0.6))
        SHL = Loft([vk(0.39, 0.056, 0.056, 0.066, x=X), vk(0.29, 0.052, 0.050, 0.064, x=X), vk(0.18, 0.040, 0.042, 0.044, x=X), vk(0.12, 0.038, 0.040, x=X)])
        gr = Part("greave_" + tag, "shin_" + tag, line=0.25, ao=0.4)
        for z, w, mt in ((0.385, 0.011, "gold"), (0.335, 0.006, "tide"), (0.285, 0.006, "tide"), (0.235, 0.006, "tide"), (0.170, 0.010, "gold")):
            H.loft_band(gr, SHL, z - w, z + w, mt, th=0.006, sides=14, off=0.0)
        kc = V(X, 0.072, 0.392)                   # a small moon at the knee
        phase_moon(gr, lambda x, y, h, kc=kc: kc + V(x, h - 1.5 * x * x, y), 0.027, 0.5, h=0.006, flip=sx, rim_t=0.0045)
        ft = Clay(voxel=0.0075, smooth_iters=4, tris=1000)
        ft.loft([(V(X, -0.088, 0.06), 0.012, 0.012), (V(X, -0.070, 0.066), 0.040, 0.050), (V(X, -0.005, 0.086), 0.048, 0.073, 0.066),
                 (V(X, 0.065, 0.062), 0.054, 0.047, 0.044), (V(X, 0.135, 0.046), 0.055, 0.035, 0.030), (V(X, 0.195, 0.044), 0.040, 0.029, 0.025),
                 (V(X, 0.240, 0.066), 0.020, 0.020), (V(X, 0.250, 0.104), 0.011, 0.011), (V(X, 0.226, 0.130), 0.003, 0.003)],
                "night", sides=14, steps=3, ref=V(0, 0, 1))
        ft.into(Part("foot_" + tag, "foot_" + tag, line=0.6), lambda c: "gold" if c.z < 0.026 else ("pearl" if c.y > 0.232 else None))
        fb = Part("foot_bead_" + tag, "foot_" + tag, line=0.25, ao=0.2)
        bead(fb, V(X, 0.224, 0.136), 0.0125, "pearl")
        fc = V(X, 0.075, 0.110)
        star(fb, lambda x, y, h, fc=fc: fc + V(x, y * 0.93 - h * -0.25, h - y * 0.42), 0.026, "gold", h=0.006)

    # ======================================================== CLOTH: the night over the tide
    H.group("cloth")
    A0, A1, ZS = radians(122), radians(418), 1.015
    order = [7, 6, 5, 4, 3, 2, 1, 0]
    tips = [0.37, 0.32, 0.27, 0.24, 0.24, 0.27, 0.32, 0.37]
    sk, sk_fn = H.drape("skirt", ["c_skirt%d" % k for k in order], "pelvis", A0, A1, ZS, tips,
                        lambda a, v: (V(0, 0, 0), 0.190, 0.156), ("night", "dusk", "pearl", "pearl", "tide"),
                        th=0.018, notch=0.065, point=0.8, flare=0.62, back_shift=0.02, bands=(0.80, 0.865), suffix=["_0", "_1", "_2"],
                        per=6, nv=18, ripple=0.045, line=0.6, ao=0.5, make_bones=False, folds=0.40)

    NU, NVV = 48, 18                         # the cloth's own grid: what lies on it must follow its facets

    def sk_flat(u, v):
        x, y = min(max(u, 0.0), 1.0) * NU, min(max(v, 0.0), 1.0) * NVV
        i, j = min(int(x), NU - 1), min(int(y), NVV - 1)
        f, g = x - i, y - j
        q = lambda a, b: sk_fn(a / NU, b / NVV)
        return (q(i, j) * (1 - f) + q(i + 1, j) * f) * (1 - g) + (q(i, j + 1) * (1 - f) + q(i + 1, j + 1) * f) * g

    def sk_place(u0, z0):
        """place() on the skirt round the spot at u0 and height z0: x to the right as seen from outside."""
        hem = lambda u: sk_fn(u, 1.0).z
        vz = lambda u, z: (ZS - z) / (ZS - hem(u))
        du = sk_fn(u0 + 0.04, vz(u0 + 0.04, z0)) - sk_fn(u0 - 0.04, vz(u0 - 0.04, z0))
        per_u = du.length / 0.08
        n0 = du.cross(V(0, 0, 1)).normalized()
        p = sk_fn(u0, vz(u0, z0))
        n0 = n0 if n0.dot(V(p.x, p.y, 0)) > 0 else -n0
        sgn = 1.0 if V(0, 0, 1).cross(n0).dot(du) > 0 else -1.0
        per_u *= sgn

        def place(x, y, h):
            u = u0 + x / per_u
            q = sk_flat(u, vz(u, z0 + y * 0.96))
            t = sk_flat(u + 0.02, vz(u + 0.02, z0)) - sk_flat(u - 0.02, vz(u - 0.02, z0))
            w = sk_flat(u, vz(u, z0 + 0.04)) - sk_flat(u, vz(u, z0 - 0.04))
            n = t.cross(w).normalized()
            n = n if n.dot(n0) > 0 else -n
            return q + n * (h + 0.0035)
        return place
    # the year's moon round the hem: new at the front, full in the middle of the back
    moons = Part("skirt_moons", sk.wfn, line=0.0, ao=0.25)
    FR = [(0.5, 1.0, 0.072, 1), (0.390, 0.74, 0.050, 1), (0.610, 0.74, 0.050, -1), (0.300, 0.5, 0.042, 1), (0.700, 0.5, 0.042, -1),
          (0.215, 0.30, 0.036, 1), (0.785, 0.30, 0.036, -1)]
    MV = 0.560
    for u, ph, r, fl in FR:
        phase_moon(moons, sk_place(u, MV), r, ph, h=0.0035, flip=fl)
        if ph > 0.99:                             # the full one wears rays
            pl = sk_place(u, MV)
            for k in range(16):
                a = 2 * pi * k / 16
                r0, r1 = r * 1.22, r * (1.50 if k % 2 == 0 else 1.36)
                tube(moons, [pl(r0 * cos(a), r0 * sin(a), 0.002), pl(r1 * cos(a), r1 * sin(a), 0.002)], [0.0042, 0.0012], "gold", sides=4, steps=1)
    lines = Part("skirt_lines", sk.wfn, line=0.0, ao=0.25)

    def on_skirt(u, v, h):
        p = sk_fn(u, v)
        return p + V(p.x, p.y * 1.4, 0.05).normalized() * h
    for z in (0.680, 0.452):
        tube(lines, [sk_place(0.01 + 0.98 * k / 64.0, z)(0, 0, 0.001) for k in range(65)], [0.0038] * 65, "gold", sides=3, steps=1)
    # waves drawn on the pearl hem
    tube(lines, [on_skirt(k / 72.0, 0.930 + 0.015 * sin(k / 72.0 * 2 * pi * 12), 0.003) for k in range(73)], [0.0055] * 73, "tide", sides=3, steps=1)
    ss = Part("skirt_stars", sk.wfn, line=0.0, ao=0.1)
    for u, v, r in ((0.5, 0.30, 0.026), (0.425, 0.20, 0.014), (0.575, 0.20, 0.014), (0.36, 0.34, 0.019), (0.64, 0.34, 0.019), (0.27, 0.24, 0.013), (0.73, 0.24, 0.013),
                    (0.20, 0.36, 0.016), (0.80, 0.36, 0.016), (0.10, 0.26, 0.013), (0.90, 0.26, 0.013), ):
        star(ss, sk_place(u, ZS - 0.74 * v), r, h=0.0035)
    # a short overskirt of two petals at the sides, soft blue edged in pearl: a second tier to the outline
    for sx, uc in ((1, 0.80), (-1, 0.20)):
        def petal(u, v, uc=uc):
            w = 0.125 * (1 - 0.22 * v) * (1.0 if v < 0.70 else sqrt(max(1 - ((v - 0.70) / 0.30) ** 2, 0.0)))
            return on_skirt(uc + (2 * u - 1) * w, 0.015 + 0.395 * v, 0.016 + 0.014 * v)
        sheet(Part("petal_%d" % sx, sk.wfn, line=0.55, ao=0.5, paint=H.paint_folds(16, 0.2, ztop=1.0, zbot=0.75)), petal, 8, 8, "dusk", "night_dk", "pearl", 0.011, V(0, 0, 0.8),
              mat_fn=lambda u, v: "pearl" if v > 0.86 or abs(2 * u - 1) > 0.88 else None)

    # the tabard: pearl, five phases down the middle, a pointed foot
    wfn, p0, d, L = chain_w("tabard", 3)

    def tab_fn(u, v):
        x = (2 * u - 1) * (0.080 - 0.004 * v)
        foot = 0.055 * smooth(0.82, 1.0, v) * (1 - abs(2 * u - 1))
        return p0 + V(0, 0.012, 0.01) + d * ((L + 0.04) * v + foot) + V(x, -0.3 * x * x, 0)
    sheet(Part("tabard", wfn, line=0.55, ao=0.5), tab_fn, 8, 13, "pearl", "dusk", "gold", 0.014, V(0, 0, 0.8),
          mat_fn=lambda u, v: "night" if abs(2 * u - 1) > 0.80 or v > 0.95 else None)
    tp = Part("tabard_moons", wfn, line=0.0, ao=0.2)
    Lt = L + 0.04
    for k, (v, ph, fl) in enumerate(((0.13, 0.0, 1), (0.285, 0.33, 1), (0.46, 1.0, 1), (0.635, 0.33, -1), (0.79, 0.0, 1))):
        c0 = tab_fn(0.5, v)
        r = 0.036 if k == 2 else 0.029
        phase_moon(tp, lambda x, y, h, c0=c0: c0 + V(x, h + 0.003 - 0.3 * x * x, 0) - d * y, r, ph, flip=fl)
    for v in (0.065, 0.875):
        star(tp, lambda x, y, h, c0=tab_fn(0.5, v): c0 + V(x, h + 0.003, 0) - d * y, 0.015, "gold", h=0.004)
    for s in (0.10, 0.90):
        tube(tp, [tab_fn(s, v / 12.0) + V(0, 0.004, 0) for v in range(12)], [0.0036] * 12, "gold", sides=4, steps=1)

    # pearl sashes from the astrolabe: long, a gold band and a crescent at the end
    for tag, flip in (("L", 1), ("R", -1)):
        wfn, p0, d, L = chain_w("obi" + tag, 6)
        face = V(0, -1, -0.3).normalized()
        sd = face.cross(d).normalized()

        away = 1.0 if sd.x * p0.x > 0 else -1.0

        def sash(u, v, away=away, p0=p0, d=d, L=L, sd=sd, face=face, flip=flip):
            e = 2 * u - 1
            w = lerp(0.040, 0.058, v)
            cut = 0.055 * (1 - abs(e)) * smooth(0.85, 1.0, v)          # a swallow-tail
            return p0 + d * ((L + 0.09) * v - cut) + sd * (e * w + away * 0.085 * smooth(0.0, 0.55, v)) + face * (0.013 * sin(v * 9.0) - 0.010 * e * e)
        sheet(Part("sash_" + tag, wfn, line=0.55, ao=0.35, paint=lambda co: 0.0), sash, 4, 24, "pearl", "tide", "pearl", 0.011, p0 - face,
              mat_fn=lambda u, v: "gold" if 0.80 < v < 0.835 or v > 0.965 else ("tide" if 0.845 < v < 0.965 else None))
        sm = Part("sash_moon_" + tag, wfn, line=0.0, ao=0.1)
        for v0, r, ph in ((0.70, 0.030, 0.33), (0.56, 0.022, 0.18)):
            c0 = sash(0.5, v0)
            dr = (sash(0.5, v0 + 0.02) - sash(0.5, v0 - 0.02)).normalized()
            nn = dr.cross(sd).normalized()
            nn = nn if nn.dot(face) > 0 else -nn
            phase_moon(sm, lambda x, y, h, c0=c0, sd=sd, dr=dr, nn=nn: c0 + sd * x - dr * y + nn * (h + 0.0035), r, ph, lit="gold", rim="night", dark="night_dk", flip=flip)
        # strings of pearls from the back of the hood, growing toward the end
        wfn, p0, d, L = chain_w("hood" + tag, 6)
        st = Part("pearls_" + tag, wfn, line=0.22, ao=0.1)
        s, k = 0.0, 0
        while s < L:
            r = lerp(0.0105, 0.0175, s / L)
            big = k % 5 == 4
            bead(st, p0 + d * s + V(0, 0.006, 0), r * (1.25 if big else 1.0), "gold" if big else "pearl", sides=6)
            s += r * 2.15 * (1.15 if big else 1.0)
            k += 1
        c = p0 + d * (L + 0.035)
        for side in (1, -1):
            star(st, lambda x, y, h, c=c, side=side: c + V(x * side, h * side, y), 0.030, "gold", h=0.007)

    # ======================================================== PROP: the tide glass at his left hip (loose)
    H.group("prop")
    hk = Part("hook", "pelvis", line=0.3)
    G0 = V(-0.178, 0.085, 1.040)
    S.torus(hk, G0, 0.016, 0.005, "gold", normal=V(1, 0.3, 0), sides=12, sec=5)
    S.piece("glass", "pelvis", G0)
    gl = Part("glass", "pelvis", line=0.45, ao=0.3)
    GC = G0 + V(-0.030, 0.012, -0.155)
    top, bot = GC + V(0, 0, 0.062), GC - V(0, 0, 0.062)
    tube(gl, [G0, G0 + V(-0.016, 0.004, -0.035), top + V(0, 0, 0.018)], [0.0045] * 3, "gold", sides=5, steps=3)
    S.lathe(gl, [(0, 0.030), (0.15, 0.032), (0.33, 0.024), (0.5, 0.0075), (0.67, 0.024), (0.85, 0.032), (1, 0.030)], "tide", bot, top, sides=14,
            mat_fn=lambda t: "moonlit" if t < 0.30 else ("pearl" if t > 0.72 else None))
    for c, s in ((top, 1), (bot, -1)):
        S.lathe(gl, [(0, 0.036), (0.3, 0.042), (0.7, 0.042), (1, 0.030)], "gold", c - V(0, 0, 0.002 * s), c + V(0, 0, 0.016 * s), sides=16)
    for k in range(3):
        a = 2 * pi * k / 3 + 0.4
        o = V(0.037 * cos(a), 0.037 * sin(a), 0)
        tube(gl, [bot + o, top + o], [0.0042] * 2, "gold", sides=5, steps=1)
    for k in range(4):
        bead(gl, bot + V(0, 0, -0.026 - 0.020 * k), 0.0105 - 0.0014 * k, "pearl" if k % 2 == 0 else "gold", sides=7)
    crescent(gl, bot + V(0, 0, -0.128), V(1, 0, 0), V(0, 0, 1), 0.021, 0.0095, 0.0055, -pi / 2, radians(130), ("gold", "gold"), n=14)

    H.turn_around()
    for g in S.PIECES:
        p = S.PIECES[g]
        S.PIECES[g] = V(-p.x, -p.y, p.z)

    # the crescent and its star move, so they are cut out of the still shadow model and cast their own (rig.gd)
    make = H.finish

    def finish(name, out):
        r = make(name, out)
        sh = bpy.data.objects[name + "_Shadow"]
        bm = bmesh.new()
        bm.from_mesh(sh.data)
        dead = [v for v in bm.verts if v.co.y > 0.243 and v.co.z > 1.24]      # (turned round by now: his back is +y)
        bmesh.ops.delete(bm, geom=dead, context='VERTS')
        bm.to_mesh(sh.data)
        bm.free()
        print("SHADOW without the crescent: %d verts cut" % len(dead))
        return r
    H.finish = finish
    arm = S.finish("spring_tide")
    H.finish = make
    return arm


if __name__ == "__main__":
    build()

# Builds the parts of Odo's legendary skin "Stonebake" -> assets/skins/stonebake/stonebake.glb
#
#   blender.exe --background --python tools/skin_stonebake_build.py -- [preview_dir] [--noexport]
#
# The oven has not gone out in thirty years. A baker cut from sandstone: the same square block of a
# head under a tall puffed cap, flour-white moustache and brows, a scored round loaf on his left
# shoulder and a small plaited one on his right (each on a checked cloth), smock, long apron tied in
# a bow, quilted mitts, and on his back the oven itself, lit, with its chimney and the bread peel.
# Loose pieces turned by scripts/skins/earth/stonebake/rig.gd: toque, door, peel, pin.
# Keeps of Odo: square block head, two unequal shoulders, oversized hands, a heavy tool on the back.
import os, sys, random
import bmesh
from math import sin, cos, pi, radians, sqrt, atan2
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import skin_lib as S
import hero_lib as H
from hero_lib import V, vk, smooth, lerp, Loft, Clay, Surf, Part, sheet, tube, gem, stud, plate

PAL = {
    "stone": "#dba777",         # his own sandstone
    "stone_dk": "#9c6a50",
    "crust": "#cf7c2e",
    "crust_dk": "#87421f",
    "crumb": "#f6dca4",         # where the crust has opened; seeds, piping
    "flour": "#fbf4e4",         # cap, apron, moustache
    "blue": "#5d9cc6",
    "blue_dk": "#2f6690",
    "mitt": "#a84a2e",          # mitts and the bricks of the oven
    "iron": "#45404f",
    "wood": "#b98449",
    "ember": "#ffb63d",
}
rnd = random.Random(8)


# ------------------------------------------------------------------ small helpers
def skin_of(part, fn, nu, nv, mat, cap0=True, cap1=True, centre=None):
    """Closed surface round an axis: fn(u, v) -> point, u round, v along. mat: name or fn(u, v)."""
    bm = bmesh.new()
    R = [[bm.verts.new(fn(i / nu, j / nv)) for i in range(nu)] for j in range(nv + 1)]
    pick = mat if callable(mat) else (lambda u, v: mat)
    for j in range(nv):
        for i in range(nu):
            k = (i + 1) % nu
            bm.faces.new((R[j][i], R[j][k], R[j + 1][k], R[j + 1][i])).material_index = H.mi(pick((i + 0.5) / nu, (j + 0.5) / nv))
    if cap0:
        bm.faces.new(R[0][::-1]).material_index = H.mi(pick(0, 0))
    if cap1:
        bm.faces.new(R[-1]).material_index = H.mi(pick(0, 1))
    part.merge(bm)


def check(nu, nv):
    """Gingham: white, mid blue, dark blue squares."""
    def f(u, v):
        a, b = int(u * nu) % 2, int(v * nv) % 2
        return "blue_dk" if a and b else ("blue" if a or b else "flour")
    return f


class Dome:
    """The top of a loaf: on(x, z, h) -> point; x along, z across (metres), h above the crust."""

    def __init__(self, c, along, up, L, W, T, n=2.2, m=2.2, bend=0.0):
        self.c = c
        self.up = up.normalized()
        self.a = (along - self.up * along.dot(self.up)).normalized()
        self.b = self.up.cross(self.a).normalized()
        self.L, self.W, self.T, self.n, self.m, self.bend = L, W, T, n, m, bend

    def hgt(self, x, z):
        q = abs(x / self.L) ** self.n + abs(z / self.W) ** self.n
        return self.T * max(1.0 - q, 0.0) ** (1.0 / self.m)

    def raw(self, x, z, y):
        y -= self.bend * x * x
        return self.c + self.a * x + self.b * z + self.up * y

    def on(self, x, z, h=0.0):
        e = 0.004
        p = self.raw(x, z, self.hgt(x, z))
        dx = self.raw(x + e, z, self.hgt(x + e, z)) - self.raw(x - e, z, self.hgt(x - e, z))
        dz = self.raw(x, z + e, self.hgt(x, z + e)) - self.raw(x, z - e, self.hgt(x, z - e))
        nn = dx.cross(dz).normalized()
        if nn.dot(self.up) < 0:
            nn = -nn
        return p + nn * h

    def build(self, part, nu=28, nv=12, top="crust", low="crust_dk", under=0.45):
        """The whole loaf: crust darker round the foot and on the very top."""
        def fn(u, v):
            a = 2 * pi * u
            e = lerp(-pi / 2 * 0.98, pi / 2 * 0.98, v)
            r = cos(e) ** (2 / self.m) if cos(e) > 0 else 0.0
            ca, sa = cos(a), sin(a)
            x = self.L * r * H.sgn(ca) * abs(ca) ** (2 / self.n)
            z = self.W * r * H.sgn(sa) * abs(sa) ** (2 / self.n)
            y = self.T * sin(abs(e)) ** (2 / self.m) * (1.0 if e > 0 else -under)
            return self.raw(x, z, y)
        skin_of(part, fn, nu, nv, lambda u, v: low if v < 0.42 else top)

    def cut(self, part, rim, x0, z0, x1, z1, w, bow=0.0):
        """A score that opened in the oven: a pale leaf with a lifted ear of crust along one side."""
        n = 9
        d = V(x1 - x0, z1 - z0, 0)
        ln = d.length
        t, s = d / ln, V(-d.y, d.x, 0) / ln
        up_, lo_ = [], []
        for i in range(n + 1):
            f = i / n
            ww = w * sin(pi * f) ** 0.7
            m = V(x0, z0, 0) + d * f + s * (bow * sin(pi * f))
            up_.append(m + s * ww)
            lo_.append(m - s * ww)
        ring = lo_ + up_[1:-1][::-1]
        plate(part, [(p.x, p.y) for p in ring], lambda x, z, h: self.on(x, z, h), 0.004, "crumb", cuts=1)
        tube(rim, [self.on(p.x, p.y, 0.005) for p in up_], [0.003] + [0.0085] * (n - 1) + [0.003], "crust_dk", sides=6, steps=1)
        tube(rim, [self.on(p.x, p.y, 0.002) for p in lo_], [0.002] + [0.005] * (n - 1) + [0.002], "crust", sides=5, steps=1)


def wheat(part, place, s, mat, grains=4, th=0.004):
    """An ear of wheat: paired grains up a stem; place(x, z, h)."""
    plate(part, [(0.05 * s, -1.0 * s), (0.04 * s, 0.5 * s), (-0.04 * s, 0.5 * s), (-0.05 * s, -1.0 * s)], place, th, mat, cuts=0)

    def grain(cx, cz, a, l, w):
        pts = []
        for k in range(8):
            q = 2 * pi * k / 8
            px, pz = w * cos(q), l * sin(q)
            pts.append((cx + px * cos(a) - pz * sin(a), cz + px * sin(a) + pz * cos(a)))
        plate(part, pts, place, th, mat, cuts=0)
    for i in range(grains):
        z = (-0.25 + 0.30 * i) * s
        for sx in (1, -1):
            grain(sx * 0.20 * s, z, -sx * 0.55, 0.21 * s, 0.095 * s)
    grain(0, (-0.25 + 0.30 * grains) * s, 0, 0.23 * s, 0.10 * s)


def w_torso():
    return H.w_z([("pelvis", 0), ("spine", 1.0), ("chest", 1.2)], soft=[0, 0.05, 0.07])


def build():
    J = S.begin("earth", PAL, "sb_")
    SHO_X, ELB_Z, WRI_Z = J["upperarm_R"].x, J["forearm_R"].z, J["hand_R"].z
    LEG_X, KNEE_Z = J["thigh_R"].x, J["shin_R"].z

    # ======================================================== TORSO: smock and apron bib
    H.group("torso")
    body = Clay(voxel=0.012, smooth_iters=5, tris=2100)
    body.loft([vk(0.80, 0.03, 0.03), vk(0.835, 0.15, 0.115, n=2.5), vk(0.92, 0.212, 0.165, n=2.7),
               vk(1.0, 0.212, 0.166, n=2.6), vk(1.08, 0.228, 0.180, n=2.7), vk(1.17, 0.258, 0.190, 0.176, y=0.004, n=2.9),
               vk(1.26, 0.290, 0.194, 0.184, y=0.008, n=3.0), vk(1.34, 0.300, 0.186, 0.184, y=0.008, n=2.8),
               vk(1.40, 0.255, 0.156, 0.160, n=2.5), vk(1.445, 0.155, 0.12), vk(1.50, 0.088, 0.088),
               vk(1.56, 0.075, 0.075), vk(1.60, 0.03, 0.03)], "blue", sides=24, steps=4)
    for sx in (1, -1):
        body.ball(V(sx * 0.255, 0.0, 1.368), 0.096, "blue", squash=(1.0, 0.95, 0.9))
    trunk = Part("trunk", w_torso(), line=0.6, paint=H.paint_add(
        H.paint_folds(9, 0.30, ztop=1.25, zbot=0.86, phase=0.9), lambda co: 0.28 * smooth(1.12, 1.03, co.z)))
    body.into(trunk, lambda c: "stone" if c.z > 1.465 else ("blue_dk" if c.z < 0.9 else None))
    TS = Surf(body)
    # bib
    bib = Part("bib", w_torso(), line=0.6, paint=lambda co: 0.18 * (0.5 + 0.5 * sin(co.x * 38 + co.z * 9)) ** 3 * smooth(1.34, 1.05, co.z))

    def bib_at(u, v, off=0.016):
        half = lerp(52, 37, smooth(0.15, 1.0, v))
        z = lerp(0.985, 1.345, v) - 0.016 * (2 * u - 1) ** 2 * v
        return TS.hit(radians(90 + half * (1 - 2 * u)), z, off)
    sheet(bib, bib_at, 14, 11, "flour", "crumb", "flour", 0.012, V(0, 0, 1.15), mat_fn=lambda u, v: "blue" if v > 0.91 else None)
    bibm = Part("bib_mark", "chest", line=0.0, ao=0.4)
    c0 = bib_at(0.5, 0.58)
    for sx in (1, -1):          # two ears of wheat, crossed
        a = sx * 0.42

        def pl(x, z, h, a=a, sx=sx):
            px, pz = x * cos(a) - z * sin(a), x * sin(a) + z * cos(a)
            q = TS.hit(pi / 2 - (px) / 0.20, c0.z + pz, 0.018 + h + (0.004 if sx > 0 else 0.0))
            return q
        wheat(bibm, pl, 0.072, "crust", 4, 0.0045)
    # straps: over the shoulders, crossed on the back (the oven sits on the crossing)
    st = Part("straps", "chest", line=0.5, hard=0.002)
    for sx in (1, -1):
        def over(q, sx=sx):
            """Across the top of the shoulder: q degrees from the front (0) over the top (90) to the back (180)."""
            o = V(sx * lerp(0.150, 0.140, q / 180), 0.0, 1.330)
            d = V(0, cos(radians(q)), sin(radians(q)))
            loc, nrm, _, _ = body.bvh.ray_cast(o + d * 0.6, -d, 0.6)
            return loc + nrm * 0.017
        pts = [over(2)] + [over(q) for q in (25, 50, 75, 100, 130, 160)] + [TS.hit(radians(270 + sx * 20), 1.27, 0.016), TS.hit(radians(270 + sx * 6), 1.19, 0.016)]
        Loft([(p, 0.027, 0.010) for p in pts], ref=V(1, 0, 0)).build(st, "flour", sides=8, steps=2)
        stud(st, pts[0] + V(0, 0.014, -0.012), 0.017, "crust", fwd=V(-sx * 0.3, 1, 0.1), h=0.008)
    # the apron string
    belt = Part("belt", w_torso(), line=0.5)
    H.surf_band(belt, TS, 0.995, 0.042, "flour", th=0.016, off=0.014, sides=36, bevel=0.4)

    # neckerchief: rolled gingham with a knot in front
    nk = Part("kerchief", lambda co: {"chest": 1 - 0.3 * smooth(1.46, 1.52, co.z), "head": 0.3 * smooth(1.46, 1.52, co.z)}, line=0.6)

    def nkf(u, v):
        a = 2 * pi * u
        t = 2 * pi * v
        r = 0.034 + 0.005 * sin(a * 9 + 1.0)
        base = V(0.142 * cos(a), 0.128 * sin(a) - 0.002, 1.455 - 0.030 * max(sin(a), 0) ** 2)
        o = V(cos(a), sin(a), 0)
        return base + o * (r * 1.1 * cos(t)) + V(0, 0, 1) * (r * sin(t))
    sheet(nk, nkf, 32, 8, "blue", "blue", "blue", 0.006, V(0, 0, 1.45), closed_u=True, mat_fn=check(32, 8))
    kn = V(0, 0.170, 1.415)
    kp = Part("kerchief_knot", "chest", line=0.55)
    kp.merge(H.ball_bm(kn, 0.030, "blue_dk", squash=(1.05, 0.8, 0.9), sides=12))
    for sx in (1, -1):
        def tail(u, v, sx=sx):
            w = lerp(0.012, 0.050, v ** 0.7)
            d = V(sx * 0.60, 0.10, -0.80)
            s = V(0.80, 0.0, sx * 0.60)
            p = kn + d * (0.015 + 0.105 * v) + s * ((2 * u - 1) * w) + V(0, 0.012 + 0.02 * sin(v * 3.0), 0)
            return p + d * (-0.030 * (abs(2 * u - 1)) * v)
        sheet(kp, tail, 4, 6, "blue", "blue_dk", "blue", 0.010, V(0, 0, 1.38), mat_fn=check(4, 6))

    # ======================================================== HEAD: the sandstone block
    H.group("head")
    hd = Part("head", "head", line=0.6, paint=lambda co: 0.22 * smooth(1.56, 1.49, co.z) + 0.15 * smooth(1.70, 1.75, co.z))
    HL = Loft([vk(1.478, 0.100, 0.100, n=4.0), vk(1.490, 0.126, 0.128, n=5.0), vk(1.535, 0.137, 0.140, n=5.5), vk(1.62, 0.133, 0.135, n=5.5),
               vk(1.71, 0.130, 0.132, n=5.5), vk(1.765, 0.128, 0.130, n=5.0), vk(1.785, 0.10, 0.10, n=4.0)])
    HL.build(hd, "stone", sides=36, steps=2)

    def fy(x, z):
        """Front of the face at (x, z)."""
        t = HL.t_at_z(z)
        lo, hi = 0.02, pi / 2
        for _ in range(18):
            m = (lo + hi) / 2
            if HL.point(t, m).x > abs(x):
                lo = m
            else:
                hi = m
        return HL.point(t, hi).y
    fp = lambda x, z, h: V(x, fy(x, z) + h, z)
    # ears and the chipped corners of a worked block
    ear = Part("ears", "head", line=0.5, hard=0.005)
    for sx in (1, -1):
        plate(ear, [(0.030, -0.040), (0.034, 0.030), (-0.022, 0.036), (-0.026, -0.030)][::int(sx)],
              lambda y, z, h, sx=sx: V(sx * (0.128 + h), -0.005 + y, 1.630 + z), 0.030, "stone", cuts=0)
        plate(ear, [(0.016, -0.022), (0.018, 0.016), (-0.010, 0.020), (-0.012, -0.016)][::int(sx)],
              lambda y, z, h, sx=sx: V(sx * (0.158 + h), -0.003 + y, 1.630 + z), 0.003, "stone_dk", cuts=0)
    mk = Part("face_marks", "head", line=0.0, ao=0.3)
    S.line_on(mk, [(-0.118, 1.600), (-0.096, 1.590), (-0.088, 1.566), (-0.072, 1.556)], 0.0034, "stone_dk", fp, 0.002)
    S.line_on(mk, [(0.110, 1.720), (0.098, 1.700), (0.104, 1.684)], 0.0034, "stone_dk", fp, 0.002)
    for sx in (1, -1):           # cheeks warmed by thirty years of oven door
        plate(mk, [(sx * 0.086 + 0.022 * cos(2 * pi * k / 10), 1.606 + 0.014 * sin(2 * pi * k / 10)) for k in range(10)], fp, 0.002, "crust", cuts=0)
    plate(mk, [(0.030 + 0.026 * cos(2 * pi * k / 8) * (1 if k % 2 else 0.7), 1.728 + 0.011 * sin(2 * pi * k / 8)) for k in range(8)], fp, 0.002, "flour", cuts=0)
    # eyes: a smile in them, the oven behind them
    for sx, tag in ((1, "R"), (-1, "L")):
        fl = lambda pts: [(sx * x, z) for x, z in (pts if sx > 0 else pts[::-1])]
        ec = J["eye_" + tag]

        def arc(w0, lo, hi, n=7, cx=0.056, cz=None):
            cz = ec.z if cz is None else cz
            pts = [(cx + w0 * cos(pi * k / n), cz + lo + (hi - lo) * sin(pi * k / n)) for k in range(n + 1)]
            pts += [(cx - w0 * cos(pi * k / n), cz + lo + 0.0095 * sin(pi * k / n)) for k in range(1, n)]
            return pts
        plate(mk, fl(arc(0.036, -0.021, 0.026)), fp, 0.003, "crust_dk", cuts=0)
        eye = Part("eye_" + tag, "eye_" + tag, line=0.0, ao=0.0)
        plate(eye, fl(arc(0.027, -0.014, 0.018)), lambda x, z, h: fp(x, z, h + 0.004), 0.003, "ember", cuts=0)
        bc = J["brow_" + tag]
        bw = Part("brow_" + tag, "brow_" + tag, line=0.5)
        ps = [fp(sx * x, bc.z + z, 0.012) for x, z in ((0.016, 0.008), (0.045, 0.018), (0.082, 0.014), (0.112, -0.004))]
        tube(bw, ps, [0.0125, 0.0185, 0.0165, 0.006], "flour", sides=8, steps=4)
    # nose: a knob of the same block
    ns = Part("nose", "head", line=0.5)
    nz = Clay(voxel=0.006, smooth_iters=4, tris=500)
    nz.loft([vk(1.668, 0.010, 0.010, y=0.132), vk(1.645, 0.017, 0.020, y=0.138), vk(1.615, 0.025, 0.034, y=0.145), vk(1.592, 0.030, 0.038, y=0.146),
             vk(1.574, 0.016, 0.020, y=0.144)], "stone", sides=12, steps=3)
    nz.into(ns)
    # moustache: two big sweeps of flour-white, tips curled up
    ms = Part("moustache", "head", line=0.55, paint=lambda co: 0.22 * (0.5 + 0.5 * sin(co.x * 120 + co.z * 160)) ** 2)
    for sx in (1, -1):
        ps = [V(sx * x, fy(min(abs(x), 0.125), z) + y, z) for x, y, z in
              ((0.000, 0.016, 1.577), (0.030, 0.022, 1.571), (0.068, 0.020, 1.555), (0.104, 0.018, 1.556), (0.128, 0.020, 1.580), (0.126, 0.024, 1.604))]
        tube(ms, ps, [0.014, 0.0225, 0.0235, 0.0165, 0.009, 0.003], "flour", sides=10, steps=4)
    # a square chin with a tuft
    ch = Part("chin", "head", line=0.5, hard=0.006)
    plate(ch, [(0.058, 1.492), (0.064, 1.520), (-0.064, 1.520), (-0.058, 1.492)], lambda x, z, h: fp(x, z, h - 0.004), 0.018, "stone", cuts=0)
    mc = J["mouth"]
    mo = Part("mouth", "mouth", line=0.0, ao=0.2)
    plate(mo, [(0.030, mc.z - 0.024), (0.036, mc.z - 0.010), (-0.036, mc.z - 0.010), (-0.030, mc.z - 0.024)], lambda x, z, h: fp(x, z, h + 0.001), 0.003, "crust_dk", cuts=0)

    # the cap: checked band on the head, and the puffed crown, which has a life of its own
    cb = Part("cap_band", "head", line=0.6)
    BL = Loft([vk(1.735, 0.139, 0.142, n=4.2), vk(1.770, 0.143, 0.146, n=3.8), vk(1.812, 0.142, 0.146, n=3.2)])
    skin_of(cb, lambda u, v: BL.point(v * 2, 2 * pi * u), 40, 4, check(40, 4))
    H.loft_band(cb, BL, 1.730, 1.744, "flour", th=0.007, sides=40)
    TQ = V(0, -0.002, 1.800)
    S.piece("toque", "head", TQ)
    tq = Part("toque", "head", line=0.6, ao=0.8, paint=lambda co: 0.42 * (0.5 + 0.5 * cos(atan2(co.y, co.x) * 14)) ** 3 * smooth(2.02, 1.82, co.z))
    PR = [(0.136, -0.004), (0.140, 0.030), (0.152, 0.075), (0.196, 0.130), (0.240, 0.185), (0.252, 0.235), (0.222, 0.282), (0.150, 0.312), (0.070, 0.318), (0.010, 0.312)]

    def crown(u, v):
        a = 2 * pi * u
        r = H.catmull([p[0] for p in PR], v * (len(PR) - 1))
        z = H.catmull([p[1] for p in PR], v * (len(PR) - 1))
        pl = 0.055 * cos(14 * a) * smooth(0.02, 0.12, v) * smooth(0.95, 0.35, v)
        lump = 0.050 * sin(3 * a + 0.7) * smooth(0.25, 0.6, v) + 0.03 * sin(5 * a + 2.0) * smooth(0.4, 0.7, v)
        k = smooth(0.15, 0.9, v)
        r *= 1 + pl + lump * smooth(1.0, 0.7, v)
        z += 0.018 * sin(2 * a + 1.0) * smooth(0.3, 0.7, v)
        return TQ + V(r * cos(a) - 0.040 * k, r * sin(a) - 0.030 * k, z - 0.16 * k * (-0.0 + (r * cos(a)) * -0.35 + (r * sin(a)) * -0.25))
    skin_of(tq, crown, 56, 14, "flour", cap0=True)

    # ======================================================== BACK: two loaves for shoulders
    H.group("back")

    def napkin(bone, c, up, r, drop, turn):
        """A checked cloth under the loaf, its corners hanging."""
        p = Part("napkin", bone, line=0.55, ao=0.6)
        up = up.normalized()
        e1 = V(0, 1, 0)
        e1 = (e1 - up * e1.dot(up)).normalized()
        e2 = up.cross(e1).normalized()

        def fn(u, v):
            a = 2 * pi * u
            sq = 1.0 / max(abs(cos(a + turn)), abs(sin(a + turn))) ** 0.9
            rr = r * lerp(0.55, 1.0 + 0.10 * (sq - 1), v)
            d = drop * sq ** 1.6 * max(v - 0.45, 0) ** 1.3 * 1.9
            rr += 0.010 * sin(a * 12) * v
            return c + e1 * (rr * cos(a)) + e2 * (rr * sin(a)) - up * (d + 0.005) + V(0, 0, 0)
        sheet(p, fn, 32, 5, "blue", "blue_dk", "flour", 0.010, c - up * 0.3, closed_u=True, mat_fn=check(32, 5))
    # his left: the big round one, cut crosswise, floured
    ul = V(-sin(radians(30)), 0, cos(radians(30)))
    cl = V(-0.352, -0.004, 1.400)
    napkin("pauldron_L", cl, ul, 0.172, 0.075, 0.35)
    BO = Dome(cl + ul * 0.030, V(0, 1, 0), ul, 0.172, 0.164, 0.122, n=2.1, m=2.0)
    bo = Part("boule", "pauldron_L", line=0.65, paint=lambda co: 0.35 * smooth(0.06, -0.01, (co - cl).dot(ul) - 0.02))
    BO.build(bo, 32, 14, under=0.40)
    bc_ = Part("boule_cuts", "pauldron_L", line=0.0, ao=0.5)
    br_ = Part("boule_ears", "pauldron_L", line=0.35, ao=0.6)
    for k in (-1, 0, 1):
        BO.cut(bc_, br_, -0.146 + 0.022 * abs(k), 0.078 * k - 0.014, 0.146 - 0.022 * abs(k), 0.078 * k + 0.014, 0.024, 0.012 * k)
    fl_ = Part("boule_flour", "pauldron_L", line=0.0, ao=0.5)
    for x, z, s in ((-0.125, 0.045, 0.014), (0.13, -0.035, 0.016), (-0.02, 0.118, 0.013), (0.06, 0.108, 0.010), (-0.13, -0.05, 0.011), (0.03, -0.122, 0.014),
                    (-0.06, -0.110, 0.009), (0.118, 0.064, 0.009)):
        ph = rnd.uniform(0, 6)
        plate(fl_, [(x + s * 1.5 * cos(2 * pi * q / 8) * (1 + 0.3 * sin(q * 2.3 + ph)), z + s * sin(2 * pi * q / 8)) for q in range(8)], BO.on, 0.0025, "flour", cuts=0)
    # his right: a small plait with seeds
    ur = V(sin(radians(34)), 0, cos(radians(34)))
    cr = V(0.345, -0.004, 1.392)
    napkin("pauldron_R", cr + ur * 0.016, ur, 0.168, 0.040, 0.0)
    pt = Part("plait", "pauldron_R", line=0.65)
    er = ur.cross(V(0, 1, 0)).normalized()
    plat = lambda y, x, h: cr + V(0, 1, 0) * y + er * x + ur * h
    for st_ in range(3):
        ps, rs = [], []
        m = 15
        for i in range(m):
            f = 2 * i / (m - 1) - 1
            q = 2 * pi * (f * 0.92 + st_ / 3)
            k = sqrt(max(1 - abs(f) ** 2.6, 0.0))
            ps.append(plat(0.158 * f, 0.056 * k * sin(q), 0.020 + 0.036 * k + 0.030 * k * cos(2 * q)))
            rs.append(0.010 + 0.034 * k)
        tube(pt, ps, rs, "crust", sides=10, steps=2)
    pu = Dome(cr + ur * 0.012, V(0, 1, 0), ur, 0.146, 0.092, 0.050, n=2.2)
    pu.build(pt, 20, 8, top="crust_dk", low="crust_dk")
    sd_ = Part("seeds", "pauldron_R", line=0.0, ao=0.3)
    for i in range(26):
        y, x = rnd.uniform(-0.115, 0.115), rnd.uniform(-0.06, 0.065)
        best = None
        d = -ur
        o = plat(y, x, 0.3)
        for off in (0.0,):
            bmt = pt.bm
            from mathutils.bvhtree import BVHTree
            if i == 0:
                pbvh = BVHTree.FromBMesh(bmt)
            loc, nrm, idx, ds = pbvh.ray_cast(o, d, 0.4)
            if loc is not None:
                best = (loc, nrm)
        if best:
            q = best[1]
            gem(sd_, best[0] + q * 0.001, 0.0042, 0.003, 0.0082, "crumb", fwd=q)

    # ======================================================== PROP: the oven on his back
    H.group("prop")
    YF = -0.362                 # front of the oven (the side the player sees)
    OW, OZ0, OZ1 = 0.205, 1.075, 1.478

    def dome(a, k=1.0):
        """Outline of the oven seen from behind: a = 0..1 from his right foot of it over the top to the left."""
        sp = OZ1 - OW * 0.98
        L1 = (sp - OZ0)
        L2 = pi * OW
        s = a * (2 * L1 + L2)
        if s < L1:
            return V(OW * k, 0, OZ0 + s)
        if s > L1 + L2:
            return V(-OW * k, 0, sp - (s - L1 - L2))
        t = (s - L1) / OW
        return V(OW * k * cos(t), 0, sp + (OW * 0.98) * (0 + (sin(t))) * k)
    ov = Part("oven", "maul", line=0.65, paint=lambda co: 0.25 * (0.5 + 0.5 * sin(co.x * 31 + co.y * 47 + co.z * 23)) ** 4)

    def shell(u, v):
        q = dome(u)
        bul = 1.0 + 0.06 * sin(pi * v)
        c = V(0, 0, 1.24)
        p = c + (q - c) * bul * lerp(0.90, 1.0, smooth(0.0, 0.35, v))
        p.y = lerp(-0.120, YF + 0.022, v)
        return p
    sheet(ov, shell, 28, 7, "stone", "stone_dk", "stone_dk", 0.03, V(0, -0.2, 1.24))
    bkp = Part("oven_back", "maul", line=0.0, hard=0.0)
    plate(bkp, [(dome(i / 24).x * 0.97, dome(i / 24).z) for i in range(25)], lambda x, z, h: V(x, YF + 0.030 - h, z), 0.004, "stone_dk", cuts=0)
    # bare bricks where the plaster has come off, and the ring of bricks round the front
    bk = Part("bricks", "maul", line=0.45, hard=0.004)
    n = 15
    for i in range(n):
        a0, a1 = (i + 0.06) / n, (i + 0.94) / n
        o0, o1 = dome(a0, 1.05), dome(a1, 1.05)
        c = V(0, 0, 1.22)
        inn = lambda q: V(q.x * 0.72, 0, lerp(q.z, 1.24, 0.235) if q.z > 1.24 else q.z)
        key = i == n // 2
        out = 1.10 if key else 1.0
        ring = [(inn(o0).x, inn(o0).z), (o0.x * 1.0, o0.z + (0.02 if key else 0)), (o1.x * 1.0, o1.z + (0.02 if key else 0)), (inn(o1).x, inn(o1).z)]
        m = "crumb" if key else ("mitt" if (i * 7) % 5 else "crust_dk")
        plate(bk, ring, lambda x, z, h: V(x, YF + 0.026 - h, z), 0.050 if key else 0.040, m, cuts=0)
    for (u, v, w) in ((0.20, 0.42, 1), (0.235, 0.62, 1), (0.17, 0.70, 1), (0.80, 0.50, 1), (0.77, 0.30, 1), (0.83, 0.72, 1), (0.42, 0.45, 1), (0.47, 0.62, 1)):
        p = shell(u, v)
        du = (shell(u + 0.01, v) - shell(u - 0.01, v)).normalized()
        dv = (shell(u, v + 0.02) - shell(u, v - 0.02)).normalized()
        nn = du.cross(dv)
        if nn.dot(p - V(0, -0.2, 1.24)) < 0:
            nn = -nn
        plate(bk, [(0.026, -0.018), (0.026, 0.018), (-0.026, 0.018), (-0.026, -0.018)], lambda x, z, h, p=p, du=du, dv=dv, nn=nn: p + dv * x + du * z + nn * h, 0.008, "mitt", cuts=0)
    # hearth shelf
    sf = Part("hearth", "maul", line=0.55, hard=0.006)
    plate(sf, [(0.238, 1.040), (0.238, 1.078), (-0.238, 1.078), (-0.238, 1.040)], lambda x, z, h: V(x, -0.125 - h * 1.0, z), 0.278, "stone_dk", cuts=0)
    for sx in (1, -1):          # its brackets
        plate(sf, [(0.0, 0.0), (0.0, 0.050), (-0.15, 0.050)], lambda y, z, h, sx=sx: V(sx * 0.165 + h - 0.010, -0.19 + y, 0.992 + z), 0.022, "iron", cuts=0)

    # the mouth: dark, fire in it, a loaf inside
    def arch(w, h, seg=7):
        sp = h - w
        return [(w, 0.0)] + [(w * cos(pi * k / (2 * seg)), sp + w * sin(pi * k / (2 * seg))) for k in range(2 * seg + 1)] + [(-w, 0.0)]
    MZ = OZ0 + 0.018
    mouthp = lambda d: (lambda x, z, h: V(x, YF + 0.024 - d - h, MZ + z))
    ho = Part("mouth_hole", "maul", line=0.0, ao=0.0)
    plate(ho, arch(0.120, 0.262), mouthp(0.006), 0.003, "crust_dk", cuts=0)
    plate(ho, arch(0.108, 0.240), mouthp(0.009), 0.002, "ember", cuts=0)
    fr = Part("mouth_fire", "maul", line=0.0, ao=0.0)
    for x, w, h in ((-0.070, 0.030, 0.10), (-0.030, 0.034, 0.145), (0.020, 0.036, 0.120), (0.066, 0.030, 0.155)):
        plate(fr, [(x + w, 0.0), (x + w * 0.72, h * 0.45), (x + 0.3 * w, h), (x - w * 0.35, h * 0.55), (x - w, 0.0)], mouthp(0.0115), 0.002, "crust", cuts=0)
    LI = Dome(V(0, YF + 0.004, MZ + 0.012), V(1, 0, 0), V(0, 0, 1), 0.072, 0.022, 0.060)
    LI.build(fr, 16, 8, top="crust_dk", low="crust_dk")
    fm = Part("mouth_frame", "maul", line=0.35, hard=0.003)
    ai, ao_ = arch(0.118, 0.258), arch(0.138, 0.280)
    for k in range(len(ai) - 1):
        plate(fm, [ai[k], ao_[k], ao_[k + 1], ai[k + 1]], mouthp(0.0), 0.030, "iron", cuts=0)
    plate(fm, [(0.150, -0.016), (0.150, 0.008), (-0.150, 0.008), (-0.150, -0.016)], mouthp(0.0), 0.052, "iron", cuts=0)

    # the door: cast iron, a lit window with bars, hinged on his left
    HG = V(-0.122, YF - 0.016, MZ + 0.120)
    S.piece("door", "maul", HG)
    dr = Part("door", "maul", line=0.5, hard=0.003)
    dp = lambda d: (lambda x, z, h: V(x, YF - 0.012 - d - h, MZ + z))
    door = [(x, z + 0.006) for x, z in arch(0.113, 0.248)]
    win = [(0.062, 0.085), (0.062, 0.130), (0.050, 0.158), (0.028, 0.176), (0.0, 0.182), (-0.028, 0.176), (-0.050, 0.158), (-0.062, 0.130), (-0.062, 0.085)]
    # laid in strips round the window, so that the window is a real hole
    full = door
    plate(dr, [(0.113, 0.006), (0.113, 0.085), (-0.113, 0.085), (-0.113, 0.006)], dp(0), 0.018, "iron", cuts=0)
    a_ = [(x, z) for x, z in door if z >= 0.085]
    a_ = [(0.113, 0.085)] + a_ + [(-0.113, 0.085)]
    for i in range(len(win) - 1):
        f0, f1 = i / (len(win) - 1), (i + 1) / (len(win) - 1)

        def along(f):
            t = f * (len(a_) - 1)
            k = min(int(t), len(a_) - 2)
            return (lerp(a_[k][0], a_[k + 1][0], t - k), lerp(a_[k][1], a_[k + 1][1], t - k))
        plate(dr, [win[i], along(f0), along(f1), win[i + 1]], dp(0), 0.018, "iron", cuts=0)
    dw = Part("door_window", "maul", line=0.0, ao=0.0)
    plate(dw, win, dp(0.002), 0.004, "ember", cuts=0)
    db = Part("door_bars", "maul", line=0.0)
    for x in (-0.031, 0.0, 0.031):
        tube(db, [dp(0.014)(x, 0.082, 0), dp(0.014)(x, 0.182 - 0.5 * x * x / 0.062, 0)], [0.0055, 0.0055], "iron", sides=6, steps=1)
    wheat(db, lambda x, z, h: dp(0.018)(x, 0.044 + z * 1.0, h), 0.001, "ember", 1)
    tube(db, [dp(0.036)(0.040, 0.050, 0), dp(0.040)(0.0, 0.046, 0), dp(0.036)(-0.040, 0.050, 0)], [0.010, 0.011, 0.010], "wood", sides=8, steps=2)
    for x in (-0.040, 0.040):
        tube(db, [dp(0.014)(x, 0.050, 0), dp(0.040)(x, 0.050, 0)], [0.006, 0.006], "iron", sides=6, steps=1)
    for z in (0.045, 0.175):    # hinges
        tube(db, [HG + V(0, 0, z - 0.120 - 0.018), HG + V(0, 0, z - 0.120 + 0.018)], [0.0095, 0.0095], "iron", sides=8, steps=1)
        plate(db, [(-0.055, z - 0.008), (-0.055, z + 0.008), (-0.118, z + 0.010), (-0.118, z - 0.010)], dp(0.016), 0.006, "stone_dk", cuts=0)

    H.group("prop")
    # the chimney: a crooked iron pipe with a hat
    cm = Part("chimney", "maul", line=0.55)
    CP = [V(-0.120, -0.245, 1.40), V(-0.122, -0.247, 1.50), V(-0.132, -0.252, 1.57), V(-0.158, -0.256, 1.635), V(-0.162, -0.256, 1.690)]
    tube(cm, CP, [0.038] * 5, "iron", sides=14, steps=3)
    for k in (1, 3):
        S.torus(cm, CP[k], 0.038, 0.0085, "stone_dk", normal=(CP[min(k + 1, 4)] - CP[k - 1]).normalized(), sides=16, sec=6)
    top = CP[-1] + V(0, 0, 0.030)
    S.lathe(cm, [(0.0, 0.058), (0.18, 0.060), (1.0, 0.006)], "iron", top, top + V(0, 0, 0.050), sides=14)
    for k in range(3):
        a = 2 * pi * k / 3 + 0.4
        tube(cm, [CP[-1] + V(0.030 * cos(a), 0.030 * sin(a), -0.01), top + V(0.030 * cos(a), 0.030 * sin(a), 0.004)], [0.004, 0.004], "iron", sides=5, steps=1)

    # the peel, upright beside the oven: the heavy tool on his back
    PV = V(0.248, -0.262, 1.22)
    lean_ = V(0.15, -0.02, 1).normalized()
    side_ = V(1, 0, -0.15).normalized()
    S.piece("peel", "maul", PV)
    pe = Part("peel", "maul", line=0.6)
    tube(pe, [PV + lean_ * -0.50, PV + lean_ * -0.47, PV + lean_ * 0.0, PV + lean_ * 0.34], [0.014, 0.0185, 0.0165, 0.017], "wood", sides=10, steps=2)
    bl = Part("peel_blade", "maul", line=0.6, hard=0.005)
    out = [(0.020, -0.045), (0.052, -0.020), (0.112, 0.030), (0.128, 0.080), (0.130, 0.250), (0.116, 0.305), (0.078, 0.322)]
    out = out + [(-x, z) for x, z in out[::-1]]
    BC = PV + lean_ * 0.385
    bp = lambda x, z, h: BC + side_ * x + lean_ * z + V(0, -1, 0) * (h - 0.010)
    plate(bl, out, bp, 0.014, "wood", cuts=1)
    bm_ = Part("peel_marks", "maul", line=0.0, ao=0.4)
    for face in (1, -1):        # both faces: the ear of wheat burnt in, flour along the edge
        fpl = (lambda x, z, h: bp(x, z, h + 0.0135)) if face > 0 else (lambda x, z, h: bp(-x, z, -0.0045 - h))
        wheat(bm_, lambda x, z, h: fpl(x, z + 0.150, h), 0.090, "crust_dk", 4, 0.003)
        plate(bm_, [(0.118, 0.262), (0.106, 0.296), (0.074, 0.312), (-0.074, 0.312), (-0.106, 0.296), (-0.118, 0.262), (-0.07, 0.284), (-0.02, 0.272), (0.04, 0.288), (0.08, 0.274)],
              fpl, 0.003, "flour", cuts=0)
    for z in (-0.44, -0.10, 0.30):
        S.torus(bm_, PV + lean_ * z, 0.0175, 0.0065, "blue_dk" if z > -0.2 else "iron", normal=lean_, sides=14, sec=6)
    H.group("prop")
    hk = Part("peel_hooks", "maul", line=0.35)
    for z in (-0.085, 0.145):
        c = PV + lean_ * z
        S.torus(hk, c, 0.026, 0.0075, "iron", normal=lean_, sides=14, sec=6)
        tube(hk, [c + V(-0.022, 0, 0), V(0.195, c.y + 0.01, c.z)], [0.009, 0.010], "iron", sides=6, steps=1)

    # the rolling pin in two loops under the oven; it turns as he goes
    PC = V(0, -0.262, 0.962)
    S.piece("pin", "pelvis", PC)
    pn = Part("pin", "pelvis", line=0.55)
    S.lathe(pn, [(0, 0.030), (0.03, 0.036), (0.97, 0.036), (1.0, 0.030)], "wood", PC - V(0.155, 0, 0), PC + V(0.155, 0, 0), sides=14)
    for sx in (1, -1):
        S.lathe(pn, [(0, 0.011), (0.15, 0.011), (0.3, 0.018), (0.75, 0.020), (0.95, 0.014), (1.0, 0.006)], "mitt", PC + V(sx * 0.150, 0, 0), PC + V(sx * 0.255, 0, 0), sides=12)
    for k in range(3):          # so that one sees it turn
        a = 2 * pi * k / 3
        plate(pn, [(0.135, -0.007), (0.135, 0.007), (-0.135, 0.007), (-0.135, -0.007)],
              lambda x, z, h, a=a: PC + V(x, 0, 0) + V(0, cos(a), sin(a)) * (0.0345 + h) + V(0, -sin(a), cos(a)) * z, 0.0025, "crust_dk", cuts=0)
    H.group("torso")
    lp = Part("pin_loops", "pelvis", line=0.4)
    for sx in (1, -1):
        S.torus(lp, PC + V(sx * 0.105, 0, 0), 0.043, 0.0095, "crust_dk", normal=V(1, 0, 0), sides=18, sec=6)
        tube(lp, [PC + V(sx * 0.105, 0.030, 0.030), V(sx * 0.105, -0.178, 1.000)], [0.011, 0.012], "crust_dk", sides=6, steps=1)

    # ======================================================== ARMS: rolled sleeves, stone, mitts
    H.group("arms")
    for sx, tag in ((1, "R"), (-1, "L")):
        X = sx * SHO_X
        U, L = "upperarm_" + tag, "forearm_" + tag
        w_arm = H.w_z([(L, 0), (U, ELB_Z)], soft=0.045)
        arm = Clay(voxel=0.01, smooth_iters=5, tris=850)
        arm.loft([vk(1.455, 0.04, 0.04, x=X), vk(1.42, 0.112, 0.116, x=X), vk(1.33, 0.130, 0.136, x=X + sx * 0.010),
                  vk(1.24, 0.130, 0.134, x=X + sx * 0.008), vk(1.17, 0.114, 0.118, x=X), vk(1.13, 0.092, 0.096, x=X)], "blue", sides=18, steps=4)
        arm.loft([vk(1.18, 0.05, 0.05, x=X), vk(1.13, 0.084, 0.088, x=X), vk(1.075, 0.084, 0.090, x=X), vk(1.00, 0.092, 0.098, x=X, n=2.4),
                  vk(0.92, 0.084, 0.088, x=X, n=2.4), vk(0.84, 0.062, 0.064, x=X), vk(0.79, 0.03, 0.03, x=X)], "stone", sides=16, steps=4)
        ap = Part("arm_" + tag, w_arm, line=0.6, paint=lambda co: 0.34 * max(0.0, sin(co.z * 70.0 + co.y * 14)) ** 2 * smooth(1.14, 1.20, co.z) * smooth(1.38, 1.30, co.z)
                  + 0.25 * smooth(1.06, 1.11, co.z) * smooth(1.14, 1.12, co.z))
        arm.into(ap)
        # the sleeve rolled up, twice
        for z, r, t in ((1.118, 0.096, 0.021), (1.148, 0.103, 0.019)):
            rl = Part("roll_" + tag, w_arm, line=0.55)

            def rf(u, v, z=z, r=r, t=t):
                a = 2 * pi * u
                q = 2 * pi * v
                o = V(cos(a), sin(a) * 1.04, 0)
                return V(X, 0, z + 0.006 * sin(a * 2 + sx)) + o * (r + t * cos(q)) + V(0, 0, 0.86 * t * sin(q))
            bm = bmesh.new()
            G = [[bm.verts.new(rf(i / 24, j / 8)) for j in range(8)] for i in range(24)]
            for i in range(24):
                for j in range(8):
                    bm.faces.new((G[i][j], G[(i + 1) % 24][j], G[(i + 1) % 24][(j + 1) % 8], G[i][(j + 1) % 8])).material_index = H.mi("flour")
            rl.merge(bm)
        # old tool marks and a dusting of flour on the forearm
        AF = Surf(arm, centre=V(X, 0, 0))
        am = Part("arm_marks_" + tag, L, line=0.0, ao=0.4)
        on = lambda x, z, h: AF.hit(radians(90 if sx > 0 else 90) - sx * x / 0.09, z, h + 0.001)
        S.line_on(am, [(0.03, 1.045), (0.05, 1.015), (0.042, 0.985), (0.064, 0.955)], 0.0036, "stone_dk", on, 0.002)
        S.line_on(am, [(0.17, 1.030), (0.15, 1.000), (0.165, 0.970)], 0.0036, "stone_dk", on, 0.002)
        for a0, z0, s in ((0.10, 1.01, 0.014), (-0.02, 0.975, 0.012), (0.21, 1.045, 0.011)):
            plate(am, [(a0 + s * 1.2 * cos(2 * pi * q / 7), z0 + s * sin(2 * pi * q / 7) * (1 + 0.3 * (q % 2))) for q in range(7)], on, 0.002, "flour", cuts=0)
        # the mitt: one big quilted paddle and a thumb, on the same bones as the hero's fingers
        hp = {k: J[k + "_" + tag] for k in ("fingers_a", "fingers_b", "index_a", "index_b", "thumb_a", "thumb_b", "hand")}
        mc_ = Clay(voxel=0.0068, smooth_iters=4, tris=1700)
        c = lambda z, rx, ry, dx=0.0, y=0.004: (V(X - sx * dx, y, z), rx, ry, ry, 2.5)
        mc_.loft([c(0.865, 0.064, 0.066), c(0.82, 0.062, 0.068), c(0.76, 0.064, 0.086, 0.003, 0.008), c(0.70, 0.064, 0.094, 0.009, 0.010), c(0.64, 0.060, 0.092, 0.016, 0.010),
                  c(0.585, 0.052, 0.080, 0.022, 0.008), c(0.545, 0.036, 0.056, 0.026, 0.006), c(0.528, 0.012, 0.020, 0.028, 0.006)], "mitt", sides=18, steps=4)
        ta, tb = hp["thumb_a"], hp["thumb_b"]
        tt = tb + (tb - ta) * 1.05 + V(0, 0.0, -0.014)
        mc_.capsule(ta + V(0, -0.006, 0.0), tb, 0.038, 0.035, "mitt")
        mc_.capsule(tb, tt, 0.035, 0.030, "mitt")
        KZ, MZ2 = hp["fingers_a"].z, hp["fingers_b"].z
        tdir = (tb - ta).normalized()

        def w_mitt(co, ta=ta, tb=tb, tdir=tdir, tag=tag, KZ=KZ, MZ2=MZ2):
            al = (co - ta).dot(tdir)
            sd = ((co - ta) - tdir * al).length
            th = smooth(0.060, 0.040, sd) * smooth(-0.005, 0.030, al) * smooth(ta.y + 0.012, ta.y + 0.040, co.y)
            a = smooth(KZ + 0.028, KZ - 0.028, co.z)
            b = smooth(MZ2 + 0.022, MZ2 - 0.022, co.z)
            w = {"hand_" + tag: (1 - a) * (1 - th)}
            for nm, k in (("index", 0.42), ("fingers", 0.58)):
                w[nm + "_a_" + tag] = k * a * (1 - b) * (1 - th)
                w[nm + "_b_" + tag] = k * a * b * (1 - th)
            tw = smooth(-0.012, 0.018, (co - tb).dot(tdir))
            w["thumb_a_" + tag] = th * (1 - tw)
            w["thumb_b_" + tag] = th * tw
            return dict(sorted(w.items(), key=lambda kv: -kv[1])[:4])

        def quilt(co):
            p, q = (co.y + co.z) * 78.0, (co.y - co.z) * 78.0
            g = max((0.5 + 0.5 * cos(p)) ** 10, (0.5 + 0.5 * cos(q)) ** 10)
            return 0.52 * g * smooth(0.84, 0.80, co.z) * (1 - smooth(0.085, 0.10, co.y))
        mp = Part("mitt_" + tag, w_mitt, line=0.6, paint=quilt)
        mc_.into(mp)
        # piping along its edge, and a hanging loop
        MS = Surf(mc_, centre=V(X, 0, 0))
        pp = Part("mitt_piping_" + tag, w_mitt, line=0.0)
        # cuff: a checked gauntlet, flaring toward the elbow
        cf = Part("cuff_" + tag, L, line=0.6)

        def cuff(u, v):
            a = 2 * pi * u
            r = lerp(0.078, 0.108, v ** 1.3)
            return V(X + r * cos(a), r * 1.05 * sin(a), lerp(0.835, 0.935, v) + 0.006 * sin(a * 3 + 1) * v)
        sheet(cf, cuff, 24, 6, "blue", "crumb", "flour", 0.014, V(X, 0, 0.88), closed_u=True, mat_fn=check(24, 6))
        for v, m in ((0.0, "flour"), (1.0, "flour")):
            tube(cf, [cuff(k / 24, v) for k in range(25)], [0.0085] * 25, m, sides=6, steps=1)
        S.torus(pp, V(X + sx * 0.068, 0.0, 0.79), 0.018, 0.0055, "crumb", normal=V(0, 1, 0), sides=14, sec=6)

    # ======================================================== LEGS: work trousers, big boots
    H.group("legs")
    for sx, tag in ((1, "R"), (-1, "L")):
        X = sx * LEG_X
        T_, L, F = "thigh_" + tag, "shin_" + tag, "foot_" + tag
        w_leg = H.w_z([(L, 0), (T_, KNEE_Z)], soft=0.055)
        leg = Clay(voxel=0.011, smooth_iters=5, tris=850)
        leg.loft([vk(0.94, 0.03, 0.03, x=X), vk(0.89, 0.099, 0.110, x=X), vk(0.77, 0.116, 0.134, x=X + sx * 0.010), vk(0.63, 0.110, 0.126, x=X + sx * 0.010),
                  vk(0.53, 0.100, 0.112, x=X + sx * 0.004), vk(0.45, 0.099, 0.108, x=X + sx * 0.002), vk(0.38, 0.100, 0.108, x=X + sx * 0.002), vk(0.33, 0.088, 0.094, x=X),
                  vk(0.28, 0.05, 0.05, x=X)], "blue_dk", sides=18, steps=4)
        pp = Part("leg_" + tag, w_leg, line=0.6, paint=lambda co: 0.35 * max(0.0, sin(co.z * 62.0 + co.x * 20)) ** 2 * smooth(0.56, 0.48, co.z))
        leg.into(pp)
        LS = Surf(leg, centre=V(X, 0, 0))
        kp_ = Part("patch_" + tag, w_leg, line=0.35)
        if sx > 0:
            def pf(u, v):
                return LS.hit(radians(90 + 32 * (1 - 2 * u)) , lerp(0.425, 0.560, v), 0.008)
            sheet(kp_, pf, 6, 6, "blue", "blue", "crumb", 0.008, V(X, 0, 0.5), mat_fn=check(6, 6))
        # boot: shaft, turned-down top, strap, sole
        bt = Clay(voxel=0.009, smooth_iters=5, tris=1150)
        bt.loft([vk(0.345, 0.090, 0.098, x=X, n=2.3), vk(0.30, 0.089, 0.098, x=X, n=2.3), vk(0.20, 0.080, 0.090, x=X, n=2.3), vk(0.12, 0.082, 0.096, x=X, n=2.4),
                 vk(0.07, 0.087, 0.110, x=X, n=2.6), vk(0.03, 0.087, 0.11, x=X, n=2.6)], "crust_dk", sides=18, steps=4)
        bt.loft([(V(X, -0.075, 0.075), 0.050, 0.045, 0.045, 2.6), (V(X, 0.02, 0.085), 0.082, 0.062, 0.062, 2.8), (V(X, 0.13, 0.082), 0.092, 0.058, 0.058, 2.8),
                 (V(X, 0.215, 0.076), 0.089, 0.052, 0.050, 2.8), (V(X, 0.268, 0.066), 0.056, 0.034, 0.034, 2.6)], "crust_dk", sides=18, steps=4, ref=V(0, 0, 1))
        bp_ = Part("boot_" + tag, H.w_z([(F, 0), (L, 0.125)], soft=0.035), line=0.6, paint=lambda co: 0.30 * max(0.0, sin(co.z * 85)) ** 2 * smooth(0.10, 0.14, co.z) * smooth(0.24, 0.18, co.z))
        bt.into(bp_)
        so = Part("sole_" + tag, F, line=0.6, hard=0.004)
        SO = Loft([(V(X, 0.088, 0.0), 0.094, 0.192, 0.190, 3.2), (V(X, 0.088, 0.032), 0.097, 0.196, 0.194, 3.2)])
        SO.build(so, "crumb", sides=28, steps=1)
        tc = Part("toecap_" + tag, F, line=0.45)
        TT = Surf(bt, axis=lambda z: V(X, 0.12, z), reach=0.4)
        sheet(tc, lambda u, v: TT.hit(radians(90 + 70 * (1 - 2 * u)), lerp(0.034, 0.100, v) + 0.010 * (1 - (2 * u - 1) ** 2), 0.007), 12, 5, "stone", "stone_dk", "stone_dk", 0.010, V(X, 0.12, 0.06))
        cu = Part("boot_top_" + tag, L, line=0.6)

        def bc2(u, v):
            a = 2 * pi * u
            r = lerp(0.100, 0.111, sin(pi * v) ** 0.5 if 0 < v < 1 else 0.0)
            return V(X + r * 0.985 * cos(a), r * 1.07 * sin(a), lerp(0.272, 0.352, v) - 0.014 * max(sin(a), 0) * (1 - v))
        sheet(cu, bc2, 24, 5, "flour", "crumb", "flour", 0.016, V(X, 0, 0.31), closed_u=True)
        sp_ = Part("boot_strap_" + tag, L, line=0.4)
        BS = Surf(bt, centre=V(X, 0, 0))
        H.surf_band(sp_, BS, 0.170, 0.026, "iron", th=0.010, off=0.0, sides=22)
        sb = BS.hit(radians(90 - sx * 25), 0.170, 0.012)
        gem(sp_, sb, 0.020, 0.010, 0.020, "ember", fwd=V(sx * 0.4, 1, 0))

    # ======================================================== CLOTH: apron, smock tails, bow, towel
    H.group("cloth")
    SUF = ["_0", "_1", "_2"]
    ap, afn = H.drape("apron", ["c_sk6", "c_sk7", "c_tabf", "c_sk0", "c_sk1"], "pelvis", radians(2), radians(178), 1.000,
                      [0.475, 0.450, 0.440, 0.450, 0.475], lambda a, v: (V(0, 0, 0), 0.246, 0.208), ("flour", "crumb", "flour", "flour", "blue"),
                      th=0.014, notch=0.0, point=2.0, flare=0.44, bands=(0.885, 0.93), suffix=SUF, per=6, nv=13, ripple=0.040, line=0.6, ao=0.5, folds=0.30)
    # pocket with the wooden spoons (it follows the apron's own weights)
    pk = Part("pocket", ap.wfn, line=0.5, ao=0.5)
    out_n = lambda a: V(cos(a), sin(a), 0.25).normalized()

    def on_ap(u, v, off):
        q = afn(u, v)
        return q + out_n(atan2(q.y / 0.208, q.x / 0.246)) * off
    U0, U1, V0, V1 = 0.545, 0.745, 0.33, 0.60
    sheet(pk, lambda u, v: on_ap(lerp(U0, U1, u), lerp(V1, V0, v), 0.012 + 0.022 * sin(pi * u) * (0.35 + 0.65 * v)), 8, 6, "crumb", "flour", "blue", 0.010, V(0, 0, 0.8),
          mat_fn=lambda u, v: "blue" if v > 0.84 else None)
    sp = Part("spoons", ap.wfn, line=0.4, ao=0.4)
    for uu, tz, h, mt in ((0.585, -0.05, 0.155, "wood"), (0.645, 0.01, 0.190, "crust"), (0.700, 0.06, 0.145, "wood")):
        b0 = on_ap(uu, 0.44, 0.018)
        t0 = on_ap(uu + tz * 0.35, 0.33, 0.030) + V(0, 0, h - 0.085)
        tube(sp, [b0, lerp(b0, t0, 0.5), t0], [0.0085, 0.008, 0.0085], mt, sides=7, steps=2)
        nn = out_n(atan2(b0.y, b0.x))
        q = V(0, 0, 1).rotation_difference(nn).to_matrix()
        sp.merge(H.ball_bm(t0 + V(0, 0, 0.022), 0.024, mt, squash=(0.9, 1.25, 0.42), sides=12, rot=q))
    # smock tails behind
    H.drape("tails", ["c_sk2", "c_sk3", "c_tabb", "c_sk4", "c_sk5"], "pelvis", radians(176), radians(364), 0.990,
            [0.620, 0.600, 0.590, 0.600, 0.620], lambda a, v: (V(0, 0, 0), 0.232, 0.190), ("blue", "blue_dk", "blue_dk", "flour", "blue_dk"),
            th=0.016, notch=0.10, point=1.6, flare=0.46, bands=(0.80, 0.90), suffix=SUF, per=6, nv=10, ripple=0.045, line=0.6, ao=0.5)
    # the bow of the apron strings
    bw = Part("bow", "c_tabb_0", line=0.6, ao=0.5, paint=lambda co: 0.35 * (0.5 + 0.5 * sin(co.z * 150 + abs(co.x) * 60)) ** 3)
    K = V(0, -0.268, 0.890)
    for sx in (1, -1):
        def loop(u, v, sx=sx):
            # a flattened ring of ribbon: u round the loop, v across its width
            a = 2 * pi * u
            x = 0.088 * (1 - cos(a)) * 0.98
            z = 0.050 * sin(a) * (1 - 0.25 * cos(a)) - 0.16 * x
            y = -0.016 - 0.034 * sin(a * 0.5) ** 2
            w = lerp(0.014, 0.034, sin(a * 0.5) ** 1.2 if sin(a * 0.5) > 0 else 0)
            return K + V(sx * x, y + (v - 0.5) * 2 * w * 0.75, z + (v - 0.5) * 2 * w * 0.25)
        sheet(bw, loop, 16, 2, "flour", "crumb", "flour", 0.010, K + V(sx * 0.09, -0.02, 0))
        # solid cheeks: seen from straight behind a ribbon loop is only an edge
        pts = [K + V(sx * x, -0.030 - 0.020 * sin(pi * t), z) for t, x, z in ((0, 0.012, 0.0), (0.3, 0.06, 0.006), (0.6, 0.115, 0.002), (0.85, 0.160, -0.012), (1, 0.180, -0.022))]
        Loft([(pts[0], 0.016, 0.012), (pts[1], 0.038, 0.020), (pts[2], 0.052, 0.024), (pts[3], 0.040, 0.020), (pts[4], 0.012, 0.008)], ref=V(0, 1, 0)).build(bw, "flour", sides=12, steps=3)
    bw.merge(H.ball_bm(K + V(0, -0.036, 0), 0.030, "flour", squash=(0.95, 0.85, 1.05), sides=12))
    for sx, ln in ((1, 0.345), (-1, 0.300)):
        names = ["c_tabb" + s for s in SUF]
        zt, zb = K.z - 0.010, K.z - ln

        def rib(u, v, sx=sx, ln=ln):
            w = lerp(0.016, 0.040, v ** 0.6)
            x = sx * (0.014 + 0.085 * v) + (2 * u - 1) * w + 0.010 * sin(v * 7 + sx)
            return V(x, K.y - 0.030 - 0.085 * v - 0.014 * sin(v * 6.0) - 0.006, lerp(zt, zb, v) + 0.045 * abs(2 * u - 1) * smooth(0.85, 1.0, v) - 0.03 * sx * (2 * u - 1) * v)
        rb = Part("ribbon", H.w_chain(names, [0.20, 0.62], lambda co, zt=zt, zb=zb: H.clamp01((zt - co.z) / (zt - zb)), soft=0.12), line=0.55, ao=0.5)
        sheet(rb, rib, 4, 10, "flour", "crumb", "flour", 0.012, V(0, 0, 0.75), mat_fn=lambda u, v: "blue" if 0.86 < v < 0.93 else None)
    # the tea towel at his right hip
    KN = J["c_sash_0"]
    tw_names = ["c_sash" + s for s in SUF]
    zt, zb = KN.z + 0.005, 0.600
    tl = Part("towel", H.w_chain(tw_names, [0.33, 0.68], lambda co: H.clamp01((zt - co.z) / (zt - zb)), soft=0.12), line=0.6, ao=0.5)
    sdv, fwv = V(0.88, -0.47, 0), V(0.47, 0.88, 0)

    def towel(u, v):
        w = lerp(0.030, 0.082, smooth(0.0, 0.25, v))
        q = (2 * u - 1)
        c = lerp(KN, J["c_sash_1"], min(v / 0.36, 1)) if v < 0.36 else J["c_sash_1"] + (J["c_sash_2"] - J["c_sash_1"]) * ((v - 0.36) / 0.34)
        return V(c.x, c.y, lerp(zt, zb, v)) + sdv * (q * w) + fwv * (0.046 + 0.013 * sin(q * 7.0)) + V(0.03, 0, 0.012 * q)
    sheet(tl, towel, 8, 18, "blue", "blue_dk", "flour", 0.011, V(0, 0, 0.8), mat_fn=lambda u, v: "flour" if v > 0.95 else check(8, 18)(u, v))

    S.finish("stonebake")


if __name__ == "__main__":
    build()

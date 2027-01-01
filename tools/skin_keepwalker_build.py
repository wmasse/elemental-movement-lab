# Builds the parts of Odo's legendary skin "Keepwalker" -> assets/skins/keepwalker/keepwalker.glb
#
#   blender.exe --background --python tools/skin_keepwalker_build.py -- [preview_dir] [--noexport]
#
# The last castle standing got tired of waiting and walked. A square gatehouse for a head (the gate
# is its face: lit windows behind a portcullis, lintel brows), a tall open turret with the banner on
# his left shoulder and a squat roofed one on his right, twin gate towers on the chest, a surcoat
# with a battlement hem, greaves and bracers built up in courses like little towers, the castle keys
# on his hip, and on his back the gate itself: a drawbridge in its stone frame.
# Loose pieces turned by scripts/skins/earth/keepwalker/rig.gd: bridge, chain_R / chain_L (the back),
# gate (the portcullis on the chest), banner (the pole; the flag is made by the rig).
# Keeps of Odo: square block head, two unequal shoulders, oversized hands, a heavy thing on the back.
import os, sys, random
import bmesh
from math import sin, cos, pi, radians, sqrt, atan2
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import skin_lib as S
import hero_lib as H
from hero_lib import V, vk, smooth, lerp, Loft, Clay, Surf, Part, Rig, sheet, tube, gem, stud, plate

PAL = {
    "granite": "#e8dcc8",       # pale and warm: canyon stone, bleached
    "granite_dk": "#a5897f",    # joints, undersides, deep courses
    "blue": "#2f63d0",
    "blue_dk": "#223a86",
    "gold": "#f3bb3c",
    "gold_dk": "#a9702a",
    "red": "#dc3f38",
    "wood": "#96603c",
    "wood_dk": "#5c3a2a",
    "iron": "#4d4a5e",
    "hollow": "#171321",
    "lamp": "#ffd873",          # the windows are lit
}
HAND_SCALE = 1.5                # as on the hero: the hands must sit where the effects start
rnd = random.Random(5)


# ------------------------------------------------------------------ masonry
def frame_of(ax, ref=None):
    ax = ax.normalized()
    ref = ref or V(0, 1, 0)
    if abs(ax.dot(ref)) > 0.95:
        ref = V(1, 0, 0)
    e1 = ref.cross(ax).normalized()       # (for ax = +z, ref = +y: e1 = +x)
    return e1, ax.cross(e1).normalized(), ax


def ring_shape(rx, ry=None, n=2.0, count=256):
    """Outline u 0..1 -> (x, y, nx, ny), even in length; n > 2 squares it. u = 0 is +x, going round by +y."""
    ry = ry or rx
    pts = []
    for i in range(count):
        a = 2 * pi * i / count
        c, s = cos(a), sin(a)
        pts.append((rx * H.sgn(c) * abs(c) ** (2 / n), ry * H.sgn(s) * abs(s) ** (2 / n)))
    acc = [0.0]
    for i in range(count):
        p, q = pts[i], pts[(i + 1) % count]
        acc.append(acc[-1] + sqrt((p[0] - q[0]) ** 2 + (p[1] - q[1]) ** 2))
    tot = acc[-1]

    def f(u):
        t = (u % 1.0) * tot
        lo = 0
        hi = count
        while hi - lo > 1:
            m = (lo + hi) // 2
            if acc[m] <= t:
                lo = m
            else:
                hi = m
        k = (t - acc[lo]) / max(acc[lo + 1] - acc[lo], 1e-9)
        p, q = pts[lo], pts[(lo + 1) % count]
        x, y = lerp(p[0], q[0], k), lerp(p[1], q[1], k)
        o, w = pts[(lo - 3) % count], pts[(lo + 4) % count]
        dx, dy = w[0] - o[0], w[1] - o[1]
        ln = max(sqrt(dx * dx + dy * dy), 1e-9)
        return x, y, dy / ln, -dx / ln
    return f


class Tower:
    """A wall standing on an outline: at(u, t, off) -> point; t 0..1 from foot to top, prof(t) = scale."""

    def __init__(self, c, ax, h, shape, prof=None, ref=None):
        self.c, self.h, self.shape = c, h, shape
        self.prof = prof or (lambda t: 1.0)
        self.e1, self.e2, self.ax = frame_of(ax, ref)

    def n(self, u):
        x, y, nx, ny = self.shape(u)
        return self.e1 * nx + self.e2 * ny

    def at(self, u, t, off=0.0):
        x, y, nx, ny = self.shape(u)
        k = self.prof(H.clamp01(t))
        return self.c + self.e1 * (x * k + nx * off) + self.e2 * (y * k + ny * off) + self.ax * (self.h * t)

    def core(self, part, mat="granite_dk", sides=32, rings=6, t0=0.0, t1=1.0):
        bm = bmesh.new()
        R = [[bm.verts.new(self.at(i / sides, lerp(t0, t1, j / rings))) for i in range(sides)] for j in range(rings + 1)]
        m = H.mi(mat)
        for j in range(rings):
            for i in range(sides):
                k = (i + 1) % sides
                bm.faces.new((R[j][i], R[j][k], R[j + 1][k], R[j + 1][i])).material_index = m
        bm.faces.new(R[0][::-1]).material_index = m
        bm.faces.new(R[-1]).material_index = m
        part.merge(bm)

    def blocks(self, part, courses, n, mat="granite", d=0.007, t0=0.0, t1=1.0, gap=0.0035, seg=2, skip=None,
               odd=0.10, odd_mat="granite_dk", half=True):
        """Courses of ashlar, each stone a chamfered pillow standing d proud of the core."""
        per = 0.0
        last = self.shape(0.0)
        for i in range(1, 65):
            q = self.shape(i / 64)
            per += sqrt((q[0] - last[0]) ** 2 + (q[1] - last[1]) ** 2)
            last = q
        for j in range(courses):
            a0, a1 = lerp(t0, t1, j / courses), lerp(t0, t1, (j + 1) / courses)
            gt = gap / self.h
            for i in range(n):
                sh = 0.5 if (half and j % 2) else 0.0
                u0, u1 = (i + sh) / n, (i + 1 + sh) / n
                um, tm = (u0 + u1) / 2, (a0 + a1) / 2
                if skip and skip(um % 1.0, tm):
                    continue
                gu = gap / per
                out = d * rnd.uniform(0.75, 1.25)
                ch = min(d * 0.9, 0.006)
                m = odd_mat if rnd.random() < odd else mat
                grid = []
                for (tt, edge_t) in ((a0 + gt, 1), (a0 + gt + ch / self.h, 0), (a1 - gt - ch / self.h, 0), (a1 - gt, 1)):
                    row = []
                    us = [u0 + gu, u0 + gu + ch / per] + [lerp(u0 + gu + ch / per, u1 - gu - ch / per, k / seg) for k in range(1, seg)] + [u1 - gu - ch / per, u1 - gu]
                    for k, u in enumerate(us):
                        side = edge_t or k in (0, len(us) - 1)
                        row.append(self.at(u, tt, -0.002 if side else out))
                    grid.append(row)
                bm = bmesh.new()
                vs = [[bm.verts.new(p) for p in r] for r in grid]
                w = H.mi(m)
                for r in range(3):
                    for k in range(len(vs[0]) - 1):
                        bm.faces.new((vs[r][k], vs[r][k + 1], vs[r + 1][k + 1], vs[r + 1][k])).material_index = w
                bm.normal_update()
                part.merge(bm, recalc=False)

    def crown(self, part, t, h, th, n, mat="granite", fill=0.56, off=0.0, seg=2, phase=0.0, lean=0.0):
        """Merlons: n blocks of height h standing on the outline at height t."""
        for i in range(n):
            u0 = (i + phase) / n
            u1 = u0 + fill / n
            bm = bmesh.new()
            R = []
            for k in range(seg + 1):
                u = lerp(u0, u1, k / seg)
                o = self.at(u, t, off)
                nn = self.n(u)
                R.append([bm.verts.new(p) for p in (o - nn * th, o, o + self.ax * h + nn * lean, o - nn * th + self.ax * h)])
            m = H.mi(mat)
            for k in range(seg):
                for q in range(4):
                    bm.faces.new((R[k][q], R[k][(q + 1) % 4], R[k + 1][(q + 1) % 4], R[k + 1][q])).material_index = m
            bm.faces.new(R[0]).material_index = m
            bm.faces.new(R[-1][::-1]).material_index = m
            part.merge(bm)

    def band(self, part, t, w, th, mat, off=0.0, sides=36, bevel=0.35):
        def fn(a):
            u = a / (2 * pi)
            return self.at(u, t, off), self.n(u)
        H.band(part, fn, mat, w, th, sides=sides, z_dir=self.ax, bevel=bevel)

    def on(self, u, t):
        """place(x, z, h) for plate(): a flat spot on the wall, x sideways, z up, h outward."""
        o, n = self.at(u, t), self.n(u)
        s = n.cross(self.ax).normalized()      # to the right as seen from outside, mirrored so that plates wind right
        return lambda x, z, h: o - s * x + self.ax * z + n * h


def arch(w, h, seg=6, point=1.0):
    """Gate outline, sill at 0: half width w, full height h."""
    sp = h - w * point
    return [(w, 0.0)] + [(w * cos(pi * k / (2 * seg) * 1.0), sp + w * point * sin(pi * k / (2 * seg))) for k in range(2 * seg + 1)][:] + [(-w, 0.0)]


def slit(part, place, w, h, mat="lamp"):
    plate(part, arch(w * 1.7, h * 1.25, 3)[:], lambda x, z, d: place(x, z - h * 0.12, d), 0.005, "granite_dk", cuts=0)
    plate(part, arch(w, h, 3), lambda x, z, d: place(x, z, d + 0.0045), 0.002, mat, cuts=0)


def castle_mark(part, place, s, mat, th=0.006):
    """The badge: a little keep with three merlons and a gate, laid in rectangles."""
    for x0, x1, z0, z1 in ((-0.76, -0.27, -1, 0.02), (0.27, 0.76, -1, 0.02), (-0.76, 0.76, 0.0, 0.34), (-1, 1, 0.32, 0.66),
                           (-1, -0.54, 0.64, 1.02), (-0.24, 0.24, 0.64, 1.02), (0.54, 1, 0.64, 1.02)):
        plate(part, [(x1 * s, z0 * s), (x1 * s, z1 * s), (x0 * s, z1 * s), (x0 * s, z0 * s)], place, th, mat, cuts=0)


def box(part, c, sx, sy, sz, mat, e=None):
    """Box round c; e = (e1, e2, e3) axes."""
    e1, e2, e3 = e or (V(1, 0, 0), V(0, 1, 0), V(0, 0, 1))
    bm = bmesh.new()
    vs = [[[bm.verts.new(c + e1 * (x * sx / 2) + e2 * (y * sy / 2) + e3 * (z * sz / 2)) for z in (-1, 1)] for y in (-1, 1)] for x in (-1, 1)]
    m = H.mi(mat)
    for f in ((vs[0][0][0], vs[0][0][1], vs[0][1][1], vs[0][1][0]), (vs[1][0][0], vs[1][1][0], vs[1][1][1], vs[1][0][1]),
              (vs[0][0][0], vs[1][0][0], vs[1][0][1], vs[0][0][1]), (vs[0][1][0], vs[0][1][1], vs[1][1][1], vs[1][1][0]),
              (vs[0][0][0], vs[0][1][0], vs[1][1][0], vs[1][0][0]), (vs[0][0][1], vs[1][0][1], vs[1][1][1], vs[0][1][1])):
        bm.faces.new(f).material_index = m
    part.merge(bm)


def chain(part, a, b, n, r, mat="iron"):
    """Links from a to b, every second one turned a quarter."""
    d = (b - a).normalized()
    ref = V(1, 0, 0) if abs(d.x) < 0.9 else V(0, 0, 1)
    e1 = ref.cross(d).normalized()
    e2 = d.cross(e1).normalized()
    st = (b - a).length / n
    for i in range(n):
        c = a + d * (st * (i + 0.5))
        s = e1 if i % 2 else e2
        L = st * 0.78
        pts = [c + d * (L * cos(2 * pi * k / 10)) + s * (r * 1.7 * sin(2 * pi * k / 10)) for k in range(11)]
        tube(part, pts, [r * 0.55] * 11, mat, sides=5, steps=1)


def w_torso():
    return H.w_z([("pelvis", 0), ("spine", 1.0), ("chest", 1.2)], soft=[0, 0.05, 0.07])


def build():
    J = S.begin("earth", PAL, "kw_")
    SHO_X, SHO_Z, ELB_Z, WRI_Z = J["upperarm_R"].x, J["upperarm_R"].z, J["forearm_R"].z, J["hand_R"].z
    LEG_X, KNEE_Z = J["thigh_R"].x, J["shin_R"].z

    # ======================================================== TORSO: surcoat and gatehouse
    H.group("torso")
    body = Clay(voxel=0.012, smooth_iters=5, tris=2200)
    body.loft([vk(0.80, 0.03, 0.03), vk(0.835, 0.15, 0.115, n=2.5), vk(0.92, 0.205, 0.155, n=2.8),
               vk(1.0, 0.200, 0.152, n=2.8), vk(1.08, 0.218, 0.164, n=2.9), vk(1.17, 0.256, 0.185, 0.176, y=0.004, n=3.0),
               vk(1.26, 0.294, 0.196, 0.186, y=0.008, n=3.0), vk(1.34, 0.306, 0.19, 0.186, y=0.008, n=2.8),
               vk(1.40, 0.262, 0.16, 0.165, n=2.5), vk(1.445, 0.155, 0.12), vk(1.50, 0.088, 0.088),
               vk(1.56, 0.075, 0.075), vk(1.60, 0.03, 0.03)], "blue", sides=24, steps=4)
    for sx in (1, -1):
        body.ball(V(sx * 0.255, 0.0, 1.368), 0.096, "blue", squash=(1.0, 0.95, 0.9))
    trunk = Part("trunk", w_torso(), line=0.6, paint=H.paint_add(
        H.paint_folds(8, 0.26, ztop=1.2, zbot=0.86, phase=0.4), lambda co: 0.25 * smooth(1.12, 1.03, co.z)))
    body.into(trunk, lambda c: "iron" if c.z > 1.47 or c.z < 0.9 else None)
    TS = Surf(body)
    # seams of the surcoat, gold piping from the collar to the belt on both flanks and the back
    pipe = Part("piping", w_torso(), line=0.0)
    for deg in (28, 152, 212, 328):
        tube(pipe, [TS.hit(radians(deg), z, 0.002) for z in (1.05, 1.12, 1.2, 1.28, 1.34)], [0.005] * 5, "gold", sides=6, steps=2)

    # the collar: a battered stone ring the head stands on
    col = Part("collar", lambda co: {"chest": 1 - 0.35 * smooth(1.47, 1.52, co.z), "head": 0.35 * smooth(1.47, 1.52, co.z)}, line=0.55)
    CT = Tower(V(0, -0.004, 1.385), V(0, 0, 1), 0.105, ring_shape(0.205, 0.165, 2.6), lambda t: lerp(1.0, 0.72, t))
    CT.core(col, sides=36)
    CT.blocks(col, 2, 11, d=0.011, seg=2)
    CT.band(col, 1.0, 0.016, 0.012, "gold", off=-0.004)

    # the gatehouse on the chest: a wall of ashlar, two half towers, the gate between them
    wall = Part("gatehouse", "chest", line=0.55)

    def chest_at(u, t, off=0.0):
        a = radians(90 + 62 * (1 - 2 * u))
        return TS.hit(a, lerp(1.115, 1.372, t), 0.026 + off)
    sheet(wall, lambda u, v: chest_at(u, v), 16, 6, "granite_dk", "granite_dk", "granite_dk", 0.03, V(0, 0, 1.25))

    class Chest(Tower):
        def __init__(self):
            self.h = 0.257
            self.shape = lambda u: (u * 0.52, 0, 0, 1)

        def at(self, u, t, off=0.0):
            return chest_at(1 - u, t, off)
    CH = Chest()
    for j in range(4):          # (an open wall: the courses are laid by hand, half a stone in at each end)
        n = 7
        for i in range(-1, n):
            sh = 0.5 if j % 2 else 0.0
            u0, u1 = max((i + sh) / n, 0.0), min((i + 1 + sh) / n, 1.0)
            if u1 - u0 < 0.03 or 0.36 < (u0 + u1) / 2 < 0.64 and j < 3:
                continue
            one = Chest()
            one.shape = lambda u, a=u0, b=u1: (u * 0.52 * (b - a), 0, 0, 1)
            one.at = lambda u, t, off=0.0, a=u0, b=u1: chest_at(1 - lerp(a, b, u), t, off)
            one.blocks(wall, 1, 1, d=0.009, t0=j / 4, t1=(j + 1) / 4, half=False, odd=0.14)
    G0 = chest_at(0.5, 0.0, 0.006)
    gate_p = lambda x, z, h: V(x, G0.y + h - 0.35 * x * x + 0.10 * z, 1.118 + z)
    gh = Part("gate_hole", "chest", line=0.0, ao=0.25)
    plate(gh, arch(0.068, 0.205), lambda x, z, h: gate_p(x, z, h), 0.004, "hollow", cuts=0)
    plate(gh, arch(0.045, 0.13), lambda x, z, h: gate_p(x, z + 0.004, h + 0.004), 0.002, "lamp", cuts=0)
    ga = Part("gate_arch", "chest", line=0.0, hard=0.003)
    a_out = arch(0.100, 0.245)
    a_in = arch(0.068, 0.205)
    for k in range(len(a_in) - 1):          # voussoirs round the opening
        p0, p1, q0, q1 = a_in[k], a_in[k + 1], a_out[k], a_out[k + 1]
        cen = ((p0[0] + p1[0] + q0[0] + q1[0]) / 4, (p0[1] + p1[1] + q0[1] + q1[1]) / 4)
        sq = lambda p: (cen[0] + (p[0] - cen[0]) * 0.93, cen[1] + (p[1] - cen[1]) * 0.93)
        plate(ga, [sq(p0), sq(q0), sq(q1), sq(p1)], lambda x, z, h: gate_p(x, z, h - 0.004), 0.030, "granite" if k % 2 else "granite_dk", cuts=0)
    for sx in (1, -1):
        tw = Part("half_tower", "chest", line=0.55, hard=0.0)
        b = gate_p(sx * 0.137, 0, 0) + V(0, -0.012, -0.024)
        T = Tower(b, V(0, 0.10, 1), 0.285, ring_shape(0.044))
        T.core(tw, sides=14, rings=2)
        T.blocks(tw, 5, 5, d=0.007, seg=2)
        T.band(tw, 1.0, 0.018, 0.012, "granite_dk", sides=18)
        tm = Part("half_tower_top", "chest", line=0.0, hard=0.002)
        T.crown(tm, 1.03, 0.030, 0.018, 5, off=0.012, seg=1)
        slit(tw, T.on(0.25, 0.48), 0.0065, 0.05)
        # a foot: three stepped courses
        T.band(tw, 0.03, 0.022, 0.014, "granite", sides=18)
    # belt with the castle buckle
    belt = Part("belt", w_torso(), line=0.5)
    H.surf_band(belt, TS, 1.005, 0.070, "gold", th=0.020, off=0.008, sides=32, bevel=0.3)
    H.surf_band(belt, TS, 1.005, 0.026, "gold_dk", th=0.006, off=0.026, sides=32, bevel=0.3)
    BK = TS.hit(pi / 2, 1.005, 0.030)
    bk = Part("buckle", w_torso(), line=0.0, hard=0.003)
    plate(bk, [(0.062, -0.052), (0.062, 0.052), (-0.062, 0.052), (-0.062, -0.052)], lambda x, z, h: BK + V(x, h, z), 0.018, "gold", cuts=0)
    castle_mark(Part("buckle_mark", w_torso(), line=0.0), lambda x, z, h: BK + V(x, h + 0.017, z), 0.034, "blue_dk", 0.004)

    # ======================================================== HEAD: the keep
    H.group("head")
    HC = V(0, 0.002, 1.497)
    HT = Tower(HC, V(0, 0, 1), 0.295, ring_shape(0.128, 0.136, 5.0), lambda t: lerp(1.03, 0.985, t))
    FY = HT.at(0.25, 0.5).y
    keep = Part("keep", "head", line=0.55)
    HT.core(keep, sides=32, rings=2)
    HT.blocks(keep, 4, 9, d=0.011, odd=0.14,
              skip=lambda u, t: abs(u - 0.25) < 0.085 and 0.16 < t < 0.90)
    # corbels and the wall walk, wider than the keep below it
    kt = Part("keep_top", "head", line=0.6, hard=0.003)
    HT.crown(kt, 0.93, 0.040, 0.045, 14, fill=0.55, off=0.024, seg=1)
    TOP = Tower(HC + V(0, 0, 0.308), V(0, 0, 1), 0.058, ring_shape(0.156, 0.164, 5.0))
    TOP.core(kt, "granite_dk", sides=40, rings=1, t0=0.0, t1=0.5)
    wk = Part("keep_walk", "head", line=0.55)
    TOP.core(wk, sides=40, rings=1, t0=0.0, t1=0.55)
    TOP.blocks(wk, 1, 13, d=0.009, t0=-0.05, t1=0.98)
    TOP.band(wk, 0.95, 0.03, 0.006, "granite", off=-0.006, sides=40)
    TOP.crown(kt, 0.98, 0.072, 0.042, 10, fill=0.60, off=0.008, phase=0.20)
    TOP.band(wk, 0.02, 0.014, 0.014, "gold", off=0.004, sides=40)
    # side windows, and the big one behind (what the player looks at)
    wn = Part("keep_windows", "head", line=0.0, ao=0.3)
    for u in (0.0, 0.5):
        slit(wn, HT.on(u, 0.42), 0.010, 0.082)
    for dx in (-0.045, 0.045):
        pl = HT.on(0.75, 0.38)
        slit(wn, lambda x, z, h, dx=dx: pl(x + dx, z, h), 0.0115, 0.092)
    # the gate that is his face
    fp = lambda x, z, h: V(x, FY + 0.002 + h - 0.15 * x * x, z)
    Z0 = 1.560
    hole = Part("face_hole", "head", line=0.0, ao=0.35)
    plate(hole, [(x, Z0 + z) for x, z in arch(0.094, 0.186, 6, 0.85)], fp, 0.008, "hollow", cuts=0)
    fa = Part("face_arch", "head", line=0.0, hard=0.003)
    ai, ao_ = arch(0.094, 0.186, 5, 0.85), arch(0.122, 0.214, 5, 0.85)
    for k in range(len(ai) - 1):
        p0, p1, q0, q1 = ai[k], ai[k + 1], ao_[k], ao_[k + 1]
        cen = ((p0[0] + p1[0] + q0[0] + q1[0]) / 4, (p0[1] + p1[1] + q0[1] + q1[1]) / 4)
        sq = lambda p: (cen[0] + (p[0] - cen[0]) * 0.94, Z0 + cen[1] + (p[1] - cen[1]) * 0.94)
        plate(fa, [sq(p0), sq(q0), sq(q1), sq(p1)], lambda x, z, h: fp(x, z, h - 0.004), 0.034, "granite" if k % 2 == 0 else "granite_dk", cuts=0)
    plate(fa, [(0.020, Z0 + 0.176), (0.028, Z0 + 0.232), (-0.028, Z0 + 0.232), (-0.020, Z0 + 0.176)], lambda x, z, h: fp(x, z, h - 0.004), 0.046, "gold", cuts=0)
    plate(fa, [(0.112, Z0 - 0.022), (0.112, Z0 + 0.002), (-0.112, Z0 + 0.002), (-0.112, Z0 - 0.022)], lambda x, z, h: fp(x, z, h - 0.004), 0.036, "granite", cuts=0)
    for sx, tag in ((1, "R"), (-1, "L")):
        fl = lambda pts: [(sx * x, z) for x, z in (pts if sx > 0 else pts[::-1])]
        ec = J["eye_" + tag]
        eye = Part("eye_" + tag, "eye_" + tag, line=0.0, ao=0.0)
        plate(eye, fl([(0.022, ec.z - 0.014), (0.050, ec.z - 0.018), (0.086, ec.z - 0.004), (0.082, ec.z + 0.014), (0.024, ec.z + 0.008)]),
              lambda x, z, h: fp(x, z, h + 0.009), 0.003, "lamp", cuts=0)
        bc = J["brow_" + tag]
        br = Part("brow_" + tag, "brow_" + tag, line=0.45, hard=0.003)
        plate(br, fl([(0.010, bc.z - 0.017), (0.104, bc.z + 0.000), (0.100, bc.z + 0.024), (0.010, bc.z + 0.010)]),
              lambda x, z, h: fp(x, z, h + 0.016), 0.020, "granite", cuts=0)
    # its portcullis
    fg = Part("face_grate", "head", line=0.0)
    for x in (-0.066, -0.0225, 0.0225, 0.066):
        top = Z0 + 0.118 + 0.05 * (1 - abs(x) / 0.08)
        tube(fg, [fp(x, Z0 + 0.012, 0.013), fp(x, top, 0.013)], [0.0052, 0.0052], "gold", sides=6, steps=1)
        gem(fg, fp(x, Z0 + 0.010, 0.013), 0.010, 0.006, 0.015, "gold")
    for z in (0.050,):
        tube(fg, [fp(-0.092, Z0 + z, 0.013), fp(0.092, Z0 + z, 0.013)], [0.0052, 0.0052], "gold", sides=6, steps=1)
    mc = J["mouth"]
    mo = Part("mouth", "mouth", line=0.0, ao=0.2)
    plate(mo, [(0.052, mc.z - 0.046), (0.046, mc.z - 0.030), (-0.046, mc.z - 0.030), (-0.052, mc.z - 0.046)],
          lambda x, z, h: fp(x, z, h + 0.010), 0.003, "hollow", cuts=0)
    ml = Part("mouth_light", "mouth", line=0.0, ao=0.0)
    plate(ml, [(0.040, mc.z - 0.044), (0.036, mc.z - 0.033), (-0.036, mc.z - 0.033), (-0.040, mc.z - 0.044)],
          lambda x, z, h: fp(x, z, h + 0.0125), 0.002, "lamp", cuts=0)

    # ======================================================== BACK: the two turrets
    H.group("back")
    # his left: the tall one with the banner, open at the top
    def turret(tag, c, ax, r, h, courses, n, roof):
        bone = "pauldron_" + tag
        sh = ring_shape(r)
        T = Tower(c, ax, h, sh, lambda t: 1.0 + 0.16 * (1 - t) ** 3)
        p = Part("turret_" + tag, bone, line=0.6)
        T.core(p, sides=24, rings=3)
        T.blocks(p, courses, n, d=0.009, odd=0.14)
        # corbel table and wall walk
        q = Part("turret_top_" + tag, bone, line=0.6, hard=0.003)
        T.crown(q, 1.0 - 0.030 / h, 0.034, 0.03, n + 3, fill=0.55, off=0.018, seg=1)
        W = Tower(c + T.ax * (h + 0.006), ax, 0.040, ring_shape(r + 0.022))
        w = Part("turret_walk_" + tag, bone, line=0.55)
        W.core(w, sides=28, rings=1, t0=0.0, t1=0.5)
        W.blocks(w, 1, n + 2, d=0.007, t0=0, t1=1.0)
        W.band(w, 0.0, 0.012, 0.012, "gold", off=0.003, sides=28)
        if roof:
            R = Part("roof_" + tag, bone, line=0.6)
            A = c + T.ax * (h + 0.040)
            S.lathe(R, [(0.0, r + 0.046), (0.05, r + 0.048), (0.10, r + 0.030), (0.42, r * 0.66), (0.78, r * 0.26), (1.0, 0.008)],
                    "blue", A, A + T.ax * 0.225, sides=10)
            for k in range(10):           # the lead rolls of the roof
                a = 2 * pi * k / 10
                e1, e2, e3 = frame_of(T.ax, V(1, 0, 0) if abs(T.ax.x) < 0.9 else V(0, 1, 0))
                ring = lambda f, rr: A + T.ax * (0.225 * f) + (e1 * cos(a) + e2 * sin(a)) * rr
                tube(R, [ring(0.09, r + 0.034), ring(0.42, r * 0.66 + 0.004), ring(0.78, r * 0.26 + 0.003)], [0.0055, 0.005, 0.004], "blue_dk", sides=5, steps=1)
            stud(R, A + T.ax * 0.235, 0.020, "gold", fwd=T.ax, h=0.020)
            gem(R, A + T.ax * 0.268, 0.008, 0.008, 0.024, "gold")
        else:
            m = Part("turret_merlons_" + tag, bone, line=0.55, hard=0.004)
            W.crown(m, 0.9, 0.066, 0.034, 7, fill=0.58, off=0.006)
        sl = Part("turret_slits_" + tag, bone, line=0.0, ao=0.3)
        for u in (0.0, 0.25, 0.5, 0.75):
            slit(sl, T.on(u, 0.40), 0.0088, 0.070)
        # the foot: a skirt of stone slabs over the top of the arm
        return T, W

    lt, rt = radians(-17), radians(24)
    TL, WL = turret("L", V(-0.335, -0.004, 1.325), V(sin(lt), 0, cos(lt)), 0.120, 0.285, 4, 8, False)
    TR, WR = turret("R", V(0.335, -0.004, 1.322), V(sin(rt), 0, cos(rt)), 0.128, 0.130, 2, 8, True)
    for sx, tag, tilt in ((1, "R", 70), (-1, "L", 64)):      # a lame of granite below each, with a gold edge
        bn = "pauldron_" + tag
        lm = Part("lame_" + tag, bn, line=0.55)
        ang = sx * radians(tilt)
        ax = V(sin(ang), 0, cos(ang))
        LT = Tower(V(sx * 0.375, 0, 1.318), ax, 0.05, ring_shape(0.156, 0.166, 2.6), lambda t: lerp(1.0, 0.80, t))
        LT.core(lm, "granite", sides=24, rings=2)
        LT.band(lm, 0.0, 0.020, 0.010, "gold", sides=28)
        for k in range(5):
            stud(lm, LT.at((k + 0.5) / 5, 0.55, 0.0), 0.010, "gold", fwd=LT.n((k + 0.5) / 5))

    # the banner pole stands in the tall turret; the flag is the rig's
    P0 = TL.c + TL.ax * 0.24 + V(0.0, -0.02, 0)
    S.piece("banner", "pauldron_L", P0)
    bp = Part("pole", "pauldron_L", line=0.5)
    tube(bp, [P0 - V(0, 0, 0.03), P0 + V(0, 0, 0.27), P0 + V(0, 0, 0.56)], [0.012, 0.011, 0.010], "gold_dk", sides=8, steps=1)
    stud(bp, P0 + V(0, 0, 0.575), 0.020, "gold", fwd=V(0, 0, 1), h=0.020)
    gem(bp, P0 + V(0, 0, 0.612), 0.010, 0.010, 0.028, "gold")
    stud(bp, P0 + V(0, 0, 0.27), 0.016, "gold", fwd=V(0, 0, 1), h=0.008)

    # ======================================================== PROP: the drawbridge on his back
    H.group("prop")
    YB = -0.232
    BW, BZ0, BZ1 = 0.168, 0.985, 1.440
    fr = Part("bridge_frame", "maul", line=0.6, hard=0.004)
    box(fr, V(0, YB + 0.016, (BZ0 + BZ1) / 2 + 0.01), 0.37, 0.034, BZ1 - BZ0 + 0.05, "granite_dk")
    box(fr, V(0, YB + 0.055, (BZ0 + BZ1) / 2 - 0.02), 0.28, 0.075, 0.40, "granite_dk")      # built into his back
    for sx in (1, -1):
        for j in range(6):
            z0 = lerp(BZ0 - 0.02, BZ1 + 0.01, j / 6)
            z1 = lerp(BZ0 - 0.02, BZ1 + 0.01, (j + 1) / 6)
            w = 0.062 if j % 2 else 0.050
            box(fr, V(sx * (BW + 0.004 + w / 2 - 0.006), YB - 0.018, (z0 + z1) / 2), w, 0.060, z1 - z0 - 0.005, "granite" if (j + (sx > 0)) % 4 else "granite_dk")
    box(fr, V(0, YB - 0.020, BZ1 + 0.036), 0.470, 0.078, 0.046, "granite")
    for k in range(5):
        box(fr, V((k - 2) * 0.098, YB - 0.020, BZ1 + 0.083), 0.058, 0.074, 0.052, "granite" if k != 1 else "granite_dk")
    box(fr, V(0, YB - 0.014, BZ0 - 0.036), 0.440, 0.070, 0.034, "granite")
    bh = Part("bridge_hole", "maul", line=0.0, ao=0.2)
    place_b = lambda x, z, h: V(-x, YB - 0.001 - h, z)
    plate(bh, [(x, BZ0 + z) for x, z in arch(0.150, BZ1 - BZ0 - 0.01, 6, 0.5)], place_b, 0.003, "hollow", cuts=0)
    plate(bh, [(x, BZ0 + 0.01 + z) for x, z in arch(0.110, (BZ1 - BZ0) * 0.80, 6, 0.6)], lambda x, z, h: place_b(x, z, h + 0.003), 0.002, "gold_dk", cuts=0)
    plate(bh, [(x, BZ0 + 0.01 + z) for x, z in arch(0.078, (BZ1 - BZ0) * 0.64, 6, 0.6)], lambda x, z, h: place_b(x, z, h + 0.005), 0.002, "lamp", cuts=0)
    # two lanterns on the frame
    for sx in (1, -1):
        c = V(sx * 0.205, YB - 0.066, BZ1 - 0.035)
        lb = Part("lantern", "maul", line=0.0)
        box(lb, c, 0.030, 0.030, 0.042, "lamp")
        box(lb, c + V(0, 0, 0.026), 0.040, 0.040, 0.010, "iron")
        box(lb, c + V(0, 0, -0.025), 0.036, 0.036, 0.008, "iron")
        tube(lb, [c + V(0, 0, 0.03), c + V(0, 0.018, 0.05), c + V(0, 0.040, 0.05)], [0.005] * 3, "iron", sides=5, steps=1)

    HINGE = V(0, YB - 0.030, BZ0 + 0.004)
    S.piece("bridge", "maul", HINGE)
    LEN = 0.432
    br = Part("planks", "maul", line=0.55, hard=0.003)
    for k in range(5):
        x = (k - 2) * 0.0640
        box(br, HINGE + V(x, -0.010, LEN / 2), 0.0615, 0.024, LEN - 0.006 * (k % 2), "wood" if k % 2 == 0 else "wood_dk")
    st = Part("straps", "maul", line=0.0, hard=0.002)
    sd = Part("strap_studs", "maul", line=0.0)
    for z in (0.050, 0.215, 0.380):
        box(st, HINGE + V(0, -0.026, z), 0.330, 0.012, 0.030, "gold")
        for k in range(5):
            stud(sd, HINGE + V((k - 2) * 0.064, -0.033, z), 0.009, "gold_dk", fwd=V(0, -1, 0), h=0.006)
    for sx in (1, -1):
        box(st, HINGE + V(sx * 0.158, -0.018, LEN / 2), 0.014, 0.030, LEN, "gold")
    box(st, HINGE + V(0, -0.018, LEN), 0.330, 0.032, 0.016, "gold")
    bb = lambda x, z, h: HINGE + V(-x, -0.0245 - h, 0.298 + z)
    plate(st, [(0.050, 0.046), (-0.050, 0.046), (-0.050, -0.016), (0.0, -0.058), (0.050, -0.016)], bb, 0.012, "blue", cuts=0)
    castle_mark(Part("bridge_mark", "maul", line=0.0), lambda x, z, h: bb(x, z + 0.004, h + 0.0115), 0.026, "gold", 0.004)
    tube(br, [HINGE + V(-0.165, 0, 0), HINGE + V(0.165, 0, 0)], [0.015, 0.015], "iron", sides=8, steps=1)
    # the lit underside of the bridge (seen when it is down): cross beams
    for z in (0.12, 0.30):
        box(br, HINGE + V(0, 0.006, z), 0.300, 0.014, 0.030, "wood_dk")
    for sx, tag in ((1, "R"), (-1, "L")):       # chains, modelled 0.30 m long: the rig points and shortens them
        A = V(sx * 0.150, YB - 0.055, BZ1 - 0.002)
        S.piece("chain_" + tag, "maul", A)
        cp = Part("chain", "maul", line=0.35)
        chain(cp, A, A + V(0, 0, -0.30), 7, 0.0095, "iron")

    H.group("torso")
    # the chest portcullis: pulled up by the rig (pivot at its top)
    S.piece("gate", "chest", gate_p(0, 0.186, 0.010))
    gp = Part("grate", "chest", line=0.0)
    for x in (-0.045, -0.015, 0.015, 0.045):
        top = 0.160 + 0.03 * (1 - abs(x) / 0.05)
        tube(gp, [gate_p(x, 0.016, 0.013), gate_p(x, top, 0.013)], [0.0048, 0.0048], "gold", sides=6, steps=1)
        gem(gp, gate_p(x, 0.014, 0.013), 0.008, 0.005, 0.014, "gold")
    for z in (0.048, 0.092, 0.136):
        tube(gp, [gate_p(-0.066, z, 0.015), gate_p(0.066, z, 0.015)], [0.0048, 0.0048], "gold", sides=6, steps=1)

    # ======================================================== ARMS
    H.group("arms")
    for sx, tag in ((1, "R"), (-1, "L")):
        X = sx * SHO_X
        U, L = "upperarm_" + tag, "forearm_" + tag
        w_arm = H.w_z([(L, 0), (U, ELB_Z)], soft=0.045)
        arm = Clay(voxel=0.01, smooth_iters=5, tris=900)
        arm.loft([vk(1.455, 0.04, 0.04, x=X), vk(1.42, 0.110, 0.114, x=X), vk(1.33, 0.124, 0.130, x=X + sx * 0.008),
                  vk(1.24, 0.118, 0.122, x=X + sx * 0.006), vk(1.17, 0.100, 0.104, x=X), vk(1.12, 0.088, 0.092, x=X)], "blue", sides=16, steps=4)
        arm.loft([vk(1.16, 0.05, 0.05, x=X), vk(1.13, 0.084, 0.088, x=X), vk(1.085, 0.078, 0.082, x=X), vk(1.02, 0.082, 0.084, x=X),
                  vk(0.90, 0.070, 0.070, x=X), vk(0.80, 0.054, 0.052, x=X), vk(0.77, 0.03, 0.03, x=X)], "iron", sides=14, steps=4)
        ap = Part("arm_" + tag, w_arm, line=0.6, paint=lambda co: 0.30 * max(0.0, sin(co.z * 75.0)) * smooth(1.10, 1.16, co.z) * smooth(1.36, 1.30, co.z))
        arm.into(ap)
        H.loft_band(ap, Loft([vk(1.20, 0.107, 0.111, x=X), vk(1.12, 0.090, 0.094, x=X)]), 1.126, 1.160, "gold", th=0.012, sides=20, off=0.002)
        # the bracer: a tower in courses, battlements at the elbow
        B = Tower(V(X, 0, 0.838), V(0, 0, 1), 0.190, ring_shape(0.092, 0.092, 2.5), lambda t: lerp(1.0, 1.24, t))
        bp_ = Part("bracer_" + tag, L, line=0.6)
        B.core(bp_, sides=20, rings=2)
        B.blocks(bp_, 3, 7, d=0.011, odd=0.16)
        B.band(bp_, 0.02, 0.030, 0.014, "gold", off=0.002, sides=28)
        B.band(bp_, 0.98, 0.026, 0.012, "granite_dk", off=0.002, sides=28)
        bt = Part("bracer_top_" + tag, L, line=0.5, hard=0.003)
        B.crown(bt, 1.04, 0.040, 0.024, 7, fill=0.58, off=0.014, phase=0.22, seg=1)
        bs = Part("bracer_slit_" + tag, L, line=0.0, ao=0.3)
        slit(bs, B.on(0.0 if sx > 0 else 0.5, 0.34), 0.0085, 0.066)
        slit(bs, B.on(0.75, 0.34), 0.0085, 0.066)
        # huge stone hands
        hj, hp = H.hand2(tag, V(X, 0, WRI_Z), sx, "granite", "granite", scale=HAND_SCALE, curl=0.16, thick=1.22, line=0.45, length=0.92)
        kn = Part("knuckles_" + tag, "hand_" + tag, line=0.0, hard=0.002)
        bx = V(X + sx * 0.034, 0.006, WRI_Z - 0.070)          # a plate on the back of the hand with the gold stud
        plate(kn, [(0.045, -0.040), (0.040, 0.040), (-0.040, 0.040), (-0.045, -0.040)],
              lambda a, z, h: bx + V(sx * h, -sx * a, z), 0.014, "granite_dk", cuts=0)
        gem(kn, bx + V(sx * 0.014, 0, 0), 0.018, 0.010, 0.022, "gold", fwd=V(sx, 0, 0))

    # ======================================================== LEGS
    H.group("legs")
    for sx, tag in ((1, "R"), (-1, "L")):
        X = sx * LEG_X
        T_, L, F = "thigh_" + tag, "shin_" + tag, "foot_" + tag
        w_leg = H.w_z([(L, 0), (T_, KNEE_Z)], soft=0.055)
        leg = Clay(voxel=0.011, smooth_iters=5, tris=900)
        leg.loft([vk(0.94, 0.03, 0.03, x=X), vk(0.89, 0.100, 0.106, x=X), vk(0.77, 0.124, 0.130, x=X + sx * 0.008), vk(0.63, 0.116, 0.122, x=X + sx * 0.006),
                  vk(0.53, 0.100, 0.106, x=X), vk(0.47, 0.090, 0.096, x=X), vk(0.40, 0.088, 0.092, x=X), vk(0.25, 0.075, 0.078, x=X),
                  vk(0.10, 0.060, 0.062, x=X), vk(0.05, 0.03, 0.03, x=X)], "blue_dk", sides=16, steps=4)
        lp = Part("leg_" + tag, w_leg, line=0.6, paint=lambda co: 0.3 * smooth(0.62, 0.42, co.z))
        leg.into(lp)
        cu = Part("cuisse_" + tag, T_, line=0.55, hard=0.003)
        plate(cu, [(0.060, -0.085), (0.078, 0.060), (-0.078, 0.060), (-0.060, -0.085), (0.0, -0.115)],
              lambda x, z, h, X=X: V(X + x, 0.118 + h - 3.0 * x * x - 0.10 * abs(z) * 0.3, 0.665 + z), 0.020, "granite", cuts=1)
        for s2 in (1, -1):
            stud(Part("cuisse_stud", T_, line=0.0), V(X + s2 * 0.052, 0.132, 0.698), 0.009, "gold")
        # greave: a battered tower base, built up in courses
        G = Tower(V(X, 0.0, 0.088), V(0, 0, 1), 0.315, ring_shape(0.088, 0.108, 2.8), lambda t: 1.0 + 0.055 * (1 - t) ** 2.2)   # (left and right must not touch: the hull welds points that meet)
        gr = Part("greave_" + tag, L, line=0.6)
        G.core(gr, sides=20, rings=3)
        G.blocks(gr, 4, 7, d=0.012, odd=0.15)
        G.band(gr, 0.97, 0.026, 0.012, "granite_dk", off=0.003, sides=28)
        gt = Part("greave_top_" + tag, L, line=0.5, hard=0.003)
        G.crown(gt, 1.01, 0.040, 0.026, 7, fill=0.58, off=0.015, phase=0.22, seg=1)
        gs = Part("greave_slit_" + tag, L, line=0.0, ao=0.3)
        slit(gs, G.on(0.75, 0.40), 0.0095, 0.085)
        slit(gs, G.on(0.0 if sx > 0 else 0.5, 0.40), 0.0095, 0.085)
        # knee: a gold diamond on a granite boss
        kn = Part("knee_" + tag, H.w_z([(L, 0), (T_, KNEE_Z)], soft=0.02), line=0.5, hard=0.003)
        plate(kn, [(0.060, 0), (0.030, 0.062), (-0.030, 0.062), (-0.060, 0), (-0.030, -0.062), (0.030, -0.062)],
              lambda x, z, h, X=X: V(X + x, 0.092 + h - 4.0 * x * x, KNEE_Z + 0.008 + z), 0.030, "granite", cuts=1)
        gem(kn, V(X, 0.122, KNEE_Z + 0.008), 0.032, 0.016, 0.040, "gold")
        # the foot: three big stones on a plinth
        ft = Part("foot_" + tag, F, line=0.6, hard=0.006)
        SO = Loft([(V(X, 0.07, 0.0), 0.097, 0.220, 0.185, 3.6), (V(X, 0.07, 0.040), 0.101, 0.224, 0.190, 3.6)])
        SO.build(ft, "granite_dk", sides=16, steps=1)
        box(ft, V(X, 0.226, 0.070), 0.160, 0.092, 0.058, "granite")
        box(ft, V(X, 0.130, 0.082), 0.178, 0.090, 0.082, "granite")
        box(ft, V(X, 0.030, 0.094), 0.186, 0.096, 0.106, "granite")
        box(ft, V(X, -0.066, 0.086), 0.170, 0.084, 0.090, "granite")
        for s2 in (1, -1):
            stud(Part("foot_stud", F, line=0.0), V(X + s2 * 0.040, 0.273, 0.072), 0.010, "gold")

    # ======================================================== CLOTH: the surcoat with its battlement hem
    H.group("cloth")
    SUF = ["_0", "_1", "_2"]
    A0, A1 = radians(97), radians(443)
    tips = [0.565, 0.545, 0.525, 0.515, 0.515, 0.525, 0.545, 0.565]
    FL = 0.55
    H.drape("skirt", ["c_sk%d" % k for k in range(8)], "pelvis", A0, A1, 0.992, tips,
            lambda a, v: (V(0, 0, 0), 0.222, 0.176), ("blue", "blue_dk", "gold", "gold", "gold"),
            th=0.020, notch=0.0, point=2.0, flare=FL, back_shift=0.0, bands=(0.90, 0.90), suffix=SUF,
            per=5, nv=12, ripple=0.045, line=0.6, ao=0.5)
    for k in range(8):                      # two dags to a chain
        for s2 in (0.27, 0.77):
            u = (k + s2) / 8
            a = lerp(A0, A1, u)
            zt = lerp(tips[max(k - (1 if s2 < 0.5 else 0), 0)], tips[k], 0.7)
            sc = (1.0 + FL) * (1.0 + 0.045 * sin(u * 8 * 2 * pi + 1.0))
            o = V(0.222 * sc * cos(a), 0.176 * sc * sin(a), tips[k] + 0.016)
            tn = V(-0.222 * sin(a), 0.176 * cos(a), 0).normalized()
            nn = V(tn.y, -tn.x, 0)
            dg = Part("dag", "c_sk%d_2" % k, line=0.5, ao=0.5)
            box(dg, o + V(0, 0, -0.038), 0.060, 0.018, 0.078, "blue", (tn, nn, V(0, 0, 1)))
            box(dg, o + V(0, 0, -0.072), 0.064, 0.022, 0.014, "gold", (tn, nn, V(0, 0, 1)))
    # tassets: slabs of wall hanging from the belt
    for k, w in ((0, 0.9), (1, 1.0), (2, 1.0), (5, 1.0), (6, 1.0), (7, 0.9)):
        a = lerp(A0, A1, (k + 0.5) / 8)
        o = V(0.240 * cos(a), 0.190 * sin(a), 0.965)
        dn = V(0.050 * cos(a), 0.040 * sin(a), -0.165)
        tn = V(-0.240 * sin(a), 0.190 * cos(a), 0).normalized()
        nn = V(cos(a), sin(a), 0.28).normalized()
        ts = Part("tasset", "c_sk%d_0" % k, line=0.55, hard=0.004)
        for j, (f0, f1, ww) in enumerate(((0.0, 0.34, 0.120), (0.37, 0.69, 0.132), (0.72, 1.0, 0.142))):
            c = o + dn * ((f0 + f1) / 2) + nn * (0.016 + 0.004 * j)
            zz = dn.normalized() * -1.0
            box(ts, c, ww * w, 0.024, dn.length * (f1 - f0), "granite" if (j + k) % 3 else "granite_dk", (tn, zz.cross(tn).normalized(), zz))
        stud(Part("tasset_stud", "c_sk%d_0" % k, line=0.0), o + dn * 0.16 + nn * 0.034, 0.011, "gold", fwd=nn)

    def tab(prefix, sign, w0, w1, z1, y0, y1, mat, border, badge):
        def fn(u, v):
            w = lerp(w0, w1, v)
            x = (2 * u - 1) * w
            return V(x, sign * (lerp(y0, y1, v ** 0.85) - 0.3 * x * x), lerp(0.975, z1, v) + 0.075 * abs(2 * u - 1) * smooth(0.90, 1.0, v))
        names = [prefix + s for s in SUF]
        wf = H.w_chain(names, [0.34, 0.67], lambda co: H.clamp01((0.975 - co.z) / (0.975 - z1)), soft=0.12)
        p = Part(prefix, wf, line=0.55, ao=0.5)
        sheet(p, fn, 8, 14, mat, "blue_dk", border, 0.018, V(0, 0, 0.7), mat_fn=lambda u, v: border if (abs(2 * u - 1) > 0.74 or v > 0.93) else None)
        mk = Part(prefix + "_mark", wf, line=0.0, ao=0.4)
        c0 = fn(0.5, badge)
        castle_mark(mk, lambda x, z, h: V(x * sign, 0, z) + V(c0.x, fn(0.5, badge - z / (0.975 - z1)).y + sign * (h + 0.012), c0.z), 0.052, "gold", 0.006)
    tab("c_tabf", 1, 0.090, 0.112, 0.405, 0.236, 0.36, "blue", "gold", 0.60)
    tab("c_tabb", -1, 0.120, 0.150, 0.43, 0.25, 0.385, "red", "gold", 0.62)
    # the castle keys, on a ring at his right hip
    KN = V(J["c_sash_0"].x, J["c_sash_0"].y, J["c_sash_0"].z)
    ks = Part("keys", "c_sash_0", line=0.35)
    S.torus(ks, KN + V(0.012, 0.012, -0.035), 0.036, 0.006, "iron", normal=V(0.5, 1, 0), sides=18, sec=6)
    ks2 = Part("keys2", "c_sash_1", line=0.35)
    for i, (dx, ln) in enumerate(((-0.020, 0.15), (0.010, 0.18), (0.040, 0.14))):
        a = KN + V(dx, 0.030 + 0.012 * i, -0.075)
        b = a + V(dx * 0.3, 0.02, -ln)
        S.torus(ks2, a + V(0, 0, -0.012), 0.019, 0.0062, "gold" if i != 1 else "gold_dk", normal=V(0.4, 1, 0), sides=14, sec=6)
        tube(ks2, [a + V(0, 0, -0.03), b], [0.0072, 0.0068], "gold" if i != 1 else "gold_dk", sides=6, steps=1)
        for q in (0.0, 0.022):
            box(ks2, b + V(0.012, 0, 0.006 + q), 0.026, 0.008, 0.012, "gold" if i != 1 else "gold_dk")

    S.finish("keepwalker")


if __name__ == "__main__":
    build()

# Builds the parts of Wren's legendary skin "Thousand Folds" -> assets/skins/thousand_folds/thousand_folds.glb
#
#   blender.exe --background --python tools/skin_thousand_folds_build.py -- [preview_dir] [--noexport]
#
# A courier folded out of every letter that was never delivered. Everything is a flat sheet with a crease
# in it: a crane mask with three standing spires, a mantle that is the back of an envelope with its wax
# seal, a pleated skirt, a letter unfolding in two long strips behind, a kite's tail for a scarf, and
# sixteen long paper blades along the arms. Airmail stripes wherever a sheet has an edge.
# The blades are one skinned mesh (group "wings") on bones of their own, which the hero does not have:
# scripts/skins/air/thousand_folds/rig.gd gives them a small skeleton and turns them. Here they hang
# straight down from the arm, as the script expects them.
# Keeps of Wren: beaked mask with a crest, tiptoe shoes, very long scarf, sails under the arms (drawn by
# the game, coloured by the rig script).
import bmesh, os, sys
import bpy
from math import sin, cos, pi, radians, sqrt, exp, atan2
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import skin_lib as S
import hero_lib as H
from hero_lib import V, vk, smooth, lerp, Loft, Clay, Surf, Part, sheet, tube, gem, stud, plate

PAL = {
    "paper": "#fffaf0",
    "fold": "#c9cdf0",        # the side of a crease that lies in the shade
    "verm": "#e8402a",
    "verm_dk": "#a62a25",
    "indigo": "#3346a8",
    "indigo_dk": "#1d2660",
    "script": "#6d78bd",      # handwriting
    "stamp": "#f3b63c",
    "night": "#10142e",       # eyes
}
HEAD_SCALE, HAND_SCALE = 1.2, 1.22
SHARP = 16.0                  # degrees: nearly every edge of the paper parts is a crease


def w_torso():
    return H.w_z([("pelvis", 0), ("spine", 1.11), ("chest", 1.3)], soft=[0, 0.06, 0.07])


# ------------------------------------------------------------------ paper
def folded(part, faces, th=0.006, back=None, rim=None):
    """A sheet of paper with creases: faces = [(material, [points])], neighbours share their points.
    It gets a real thickness, so the ink line finds its edges."""
    bm = bmesh.new()
    seen = {}

    def vert(p):
        k = (round(p.x, 5), round(p.y, 5), round(p.z, 5))
        if k not in seen:
            seen[k] = bm.verts.new(p)
        return seen[k]
    for mat, pts in faces:
        f = bm.faces.new([vert(p) for p in pts])
        f.material_index = H.mi(mat)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.normal_update()
    top = bm.verts[:]
    low = {v: bm.verts.new(v.co - v.normal * th) for v in top}
    edge = [e for e in bm.edges if len(e.link_faces) == 1]
    for f in bm.faces[:]:
        g = bm.faces.new([low[v] for v in f.verts][::-1])
        g.material_index = H.mi(back) if back else f.material_index
    for e in edge:
        a, b = e.verts
        g = bm.faces.new((a, b, low[b], low[a]))
        g.material_index = H.mi(rim) if rim else e.link_faces[0].material_index
    part.merge(bm)


def airmail(part, at, n, w, th=0.005, cols=("verm", "paper", "indigo", "paper"), slant=0.9):
    """The striped border of an airmail envelope. at(t, s) -> point: t 0..1 along the edge, s 0..1 across it.
    `slant` leans the stripes, in stripes."""
    def fn(u, v):
        return at(H.clamp01(v + (u - 0.5) * slant / n * (0 if v in (0.0, 1.0) else 1)), u)
    sheet(part, fn, 1, n, cols[0], cols[0], cols[0], th, None, mat_fn=lambda u, v: cols[int(v * n) % len(cols)])


def script(part, place, rows, x0, x1, z0, dz, h=0.0016, t=0.0026, seed=0):
    """Lines of handwriting: short dashes of uneven length. place(x, z, height) -> point."""
    bm = bmesh.new()
    for r in range(rows):
        x = x0
        z = z0 - dz * r
        end = x1 - (0.35 * (x1 - x0) if r == rows - 1 else 0.0)
        k = 0
        while x < end - 0.004:
            ln = (x1 - x0) * (0.14 + 0.20 * abs(sin(seed * 3.1 + r * 7.3 + k * 2.7)))
            b = min(x + ln, end)
            vs = [bm.verts.new(place(px, pz, h)) for px, pz in ((x, z - t), (b, z - t), (b, z + t), (x, z + t))]
            bm.faces.new(vs).material_index = H.mi("script")
            x = b + (x1 - x0) * 0.055
            k += 1
    part.merge(bm, recalc=False)


def spire(part, a, b, w, side, lift, mats, tip_at=0.66, tip="verm", th=0.006, belly=0.42):
    """A kite-shaped fold standing on `a` with its point at `b`: two planes meeting in a ridge.
    side = unit vector across it, lift = how far the ridge stands out (a vector)."""
    m = a.lerp(b, belly)
    t = a.lerp(b, tip_at)
    k = (1 - tip_at) / (1 - belly)
    faces = []
    for s, mat in ((1, mats[0]), (-1, mats[1])):
        e0, e1, e2 = a + side * (s * w * 0.30), m + side * (s * w), t + side * (s * w * k)
        r0, r1, r2 = a + lift * 0.6, m + lift, t + lift * k
        faces += [(mat, [r0, e0, e1, r1]), (mat, [r1, e1, e2, r2]), (tip if s > 0 else tip + ("_dk" if tip in ("verm", "indigo") else ""), [r2, e2, b])]
    folded(part, faces, th)


def build():
    J = S.begin("air", PAL, "tf_")
    HEAD = J["head"]

    # ======================================================== TORSO: a paper jacket crossed over the chest
    H.group("torso")
    body = Clay(voxel=0.011, smooth_iters=4, tris=2600)
    body.loft([vk(0.86, 0.03, 0.03), vk(0.895, 0.112, 0.088, 0.10), vk(0.95, 0.136, 0.10, 0.118), vk(1.02, 0.122, 0.094, 0.10),
               vk(1.10, 0.104, 0.084, 0.082), vk(1.18, 0.104, 0.086, 0.080), vk(1.26, 0.122, 0.098, 0.088), vk(1.34, 0.140, 0.110, 0.097, y=0.004),
               vk(1.41, 0.147, 0.108, 0.1, y=0.005), vk(1.46, 0.130, 0.092, 0.092), vk(1.495, 0.09, 0.076, 0.08), vk(1.53, 0.05, 0.048, 0.052),
               vk(1.60, 0.044, 0.044, 0.046), vk(1.63, 0.03, 0.03)], "indigo_dk", sides=20, steps=4)
    for sx in (1, -1):
        body.ball(V(sx * 0.155, 0.0, 1.432), 0.055, "indigo_dk", squash=(1.0, 0.95, 0.9))
    torso_p = Part("torso", w_torso(), line=0.5)
    body.into(torso_p)
    TS = Surf(body)
    # the jacket: twelve flat panels, every other one in the shade of its crease
    jk = Part("jacket", w_torso(), line=0.5, sharp=SHARP)
    JZ = (1.465, 1.37, 1.255, 1.135, 1.045)

    def jacket_fn(u, v):
        a = 2 * pi * u + pi / 2
        z = H.catmull(JZ, v * 4)
        rad = 0.012 + 0.012 * v
        return TS.hit(a, z, rad + (0.006 if int(round(u * 24)) % 2 else 0.0))
    sheet(jk, jacket_fn, 24, 4, "paper", "fold", "fold", 0.008, V(0, 0, 1.25), closed_u=True,
          mat_fn=lambda u, v: "fold" if int(u * 12 + 0.5) % 3 == 1 else None)
    # the crossed front: a vermilion lining, and the letter's edge running over it from the left shoulder
    fr = Part("front", w_torso(), line=0.35, sharp=SHARP)

    def front(x, z, h):
        return TS.hit(atan2(0.1, x), z, 0.026 + h)
    folded(fr, [("verm", [front(-0.062, 1.462, 0), front(0.062, 1.462, 0), front(0.0, 1.462, 0.010)]),
                ("verm", [front(-0.062, 1.462, 0), front(0.0, 1.462, 0.010), front(0.0, 1.27, 0.004)]),
                ("verm_dk", [front(0.0, 1.462, 0.010), front(0.062, 1.462, 0), front(0.0, 1.27, 0.004)])], 0.005)
    for (x0, x1, h) in ((-0.066, 0.034, 0.008), (0.066, -0.052, 0.013)):
        def lapel(t, s, x0=x0, x1=x1, h=h):
            z = lerp(1.475, 1.092, t)
            x = lerp(x0, x1, t)
            d = 1 if x0 < 0 else -1
            return front(x + d * (s - 0.5) * 0.034, z, h + 0.004 * s)
        airmail(fr, lapel, 15, 0.034)
    # sash: a broad indigo strip, a cord, and a square fold for a knot at the back
    sa = Part("sash", w_torso(), line=0.5, sharp=SHARP)

    def sash_fn(u, v):
        a = 2 * pi * u + pi / 16
        return TS.hit(a, 1.118 - 0.108 * v, 0.030 + 0.006 * sin(pi * v) + 0.004 * (int(round(v * 3)) % 2))
    sheet(sa, sash_fn, 16, 3, "indigo", "indigo_dk", "indigo_dk", 0.010, V(0, 0, 1.06), closed_u=True,
          mat_fn=lambda u, v: "indigo_dk" if 0.33 < v < 0.67 else None)
    H.surf_band(sa, TS, 1.064, 0.014, "verm", th=0.010, off=0.036, sides=16, bevel=0.3)
    kn = Part("knot", "spine", line=0.5, sharp=SHARP)
    K = TS.hit(-pi / 2, 1.066, 0.046)
    for s in (1, -1):                  # a folded bow, its loops standing out like a pinwheel's
        folded(kn, [("verm", [K + V(0, -0.006, 0.012), K + V(s * 0.095, -0.012, 0.062), K + V(s * 0.060, -0.034, 0.008)]),
                    ("verm_dk", [K + V(0, -0.006, 0.012), K + V(s * 0.060, -0.034, 0.008), K + V(s * 0.090, -0.010, -0.040), K + V(0, -0.006, -0.012)])], 0.006)
    folded(kn, [("paper", [K + V(0, -0.030, 0.026), K + V(0.026, -0.022, 0), K + V(0, -0.042, 0)]), ("fold", [K + V(0.026, -0.022, 0), K + V(0, -0.030, -0.026), K + V(0, -0.042, 0)]),
                ("fold", [K + V(0, -0.030, 0.026), K + V(0, -0.042, 0), K + V(-0.026, -0.022, 0)]), ("paper", [K + V(0, -0.042, 0), K + V(0, -0.030, -0.026), K + V(-0.026, -0.022, 0)])], 0.006)
    # a postage stamp over the heart
    st = Part("stamp", "chest", line=0.0, ao=0.4)
    sc_, sz_ = 0.066, 1.345

    def on_st(x, z, h):
        return TS.hit(atan2(0.1, sc_ + x), sz_ + z, 0.022 + h)
    tooth = []
    for (ax, az), (bx, bz) in (((-0.023, -0.029), (0.023, -0.029)), ((0.023, -0.029), (0.023, 0.029)), ((0.023, 0.029), (-0.023, 0.029)), ((-0.023, 0.029), (-0.023, -0.029))):
        for k in range(5):
            f0, f1 = k / 5.0, (k + 0.5) / 5.0
            n_ = V(bz - az, -(bx - ax), 0).normalized() * 0.0035
            tooth += [(lerp(ax, bx, f0), lerp(az, bz, f0)), (lerp(ax, bx, f1) + n_.x, lerp(az, bz, f1) + n_.y)]
    plate(st, tooth, on_st, 0.004, "paper", cuts=0)
    plate(st, [(-0.018, -0.023), (0.018, -0.023), (0.018, 0.023), (-0.018, 0.023)], on_st, 0.0055, "stamp", cuts=0)
    plate(st, [(-0.013, -0.004), (-0.002, -0.014), (0.004, -0.004), (0.015, 0.016), (-0.002, 0.005)], on_st, 0.007, "verm", cuts=0)

    # ======================================================== BACK: the mantle is the back of an envelope
    H.group("back")

    def w_mantle(co):
        k = 0.75 * smooth(1.47, 1.28, co.z)
        f = smooth(-0.04, 0.04, co.y)
        return {"chest": 1 - k, "mantle_B": k * (1 - f), "mantle_F": k * f}

    def cape(x, z, h):
        """A flat-folded surface over the shoulders behind: x -1..1 across, z height."""
        k = smooth(1.50, 1.40, z)
        half = lerp(0.085, 0.222, k) + 0.020 * smooth(1.40, 1.20, z)
        xx = x * half
        y = -0.095 - 0.052 * k - 0.045 * smooth(1.42, 1.20, z) + 0.085 * abs(x) ** 2.2 - h
        return V(xx, y, z + 0.006 * abs(x) * (1 - k))
    env = Part("envelope", w_mantle, line=0.4, ao=0.5, sharp=12.0)
    # the lower sheet: two side flaps folded to the middle, as on the back of every envelope
    top, low = 1.495, 1.175
    for s, m in ((1, "paper"), (-1, "fold")):
        rows = [1.0, 0.72, 0.45, 0.20, 0.0]
        fs = []
        for i in range(4):
            a, b = rows[i], rows[i + 1]
            for z0, z1 in ((top, 1.40), (1.40, 1.30), (1.30, low)):
                fs.append((m, [cape(s * a, z0, 0), cape(s * b, z0, 0), cape(s * b, z1, 0), cape(s * a, z1, 0)]))
        folded(env, fs, 0.008, back="verm")
    for s in (1, -1):
        folded(env, [("fold" if s > 0 else "paper", [cape(s * 1.0, low, 0.005), cape(s * 0.5, low, 0.007), cape(s * 0.5, lerp(low, 1.318, 0.5), 0.010), ]),
                     ("fold" if s > 0 else "paper", [cape(s * 0.5, low, 0.007), cape(0, low, 0.008), cape(0, 1.318, 0.012), cape(s * 0.5, lerp(low, 1.318, 0.5), 0.010)])], 0.005)
    # airmail stripes round its edge
    for s in (1, -1):
        airmail(env, lambda t, q, s=s: cape(s * (1.03 - 0.13 * q), lerp(1.465, low - 0.004, t), 0.014), 11, 0.03)
    airmail(env, lambda t, q: cape(lerp(-1.0, 1.0, t), low - 0.006 + 0.030 * q, 0.016), 17, 0.03)
    # the flap: a great triangle, closed with wax
    fl = Part("flap_env", w_mantle, line=0.35, ao=0.5, sharp=12.0)
    tip = 1.262
    nseg = 4
    for s, m in ((1, "paper"), (-1, "fold")):
        fs = []
        for i in range(nseg):
            a, b = i / float(nseg), (i + 1) / float(nseg)
            za, zb = lerp(tip, 1.475, a), lerp(tip, 1.475, b)
            h0, h1 = 0.026, 0.022
            pa, pb = cape(s * a * 0.93, za, h0), cape(s * b * 0.93, zb, h1)
            ta, tb = cape(s * a * 0.93, 1.497, h1), cape(s * b * 0.93, 1.497, h1)
            fs.append((m, [pa, pb, tb, ta]))
        folded(fl, fs, 0.007, back="verm")
        airmail(fl, lambda t, q, s=s: cape(s * (t * 0.94), lerp(tip, 1.478, t) + 0.030 * q - 0.008, 0.031), 10, 0.03)
    seal = Part("seal", lambda co: {"chest": 0.45, "mantle_B": 0.55}, line=0.5, ao=0.5)
    SP = cape(0, tip + 0.012, 0.036)
    N_ = V(0, -1, 0.10).normalized()
    wob = [0.044 + 0.0035 * sin(k * 2.4) + 0.002 * sin(k * 5.1) for k in range(18)]
    plate(seal, [(wob[k] * cos(2 * pi * k / 18), wob[k] * sin(2 * pi * k / 18)) for k in range(18)][::-1],
          lambda x, z, h: SP + V(x, 0, z) + N_ * h, 0.012, "verm", cuts=0)
    S.torus(seal, SP + N_ * 0.013, 0.031, 0.0045, "verm_dk", normal=N_, sides=20, sec=6)
    plate(seal, [(-0.020, 0.004), (-0.003, -0.016), (0.004, -0.004), (0.020, 0.014), (0.002, 0.008), (-0.006, 0.016)],
          lambda x, z, h: SP + V(x, 0, z) + N_ * (h + 0.012), 0.006, "stamp", cuts=0)          # a crane pressed into it
    # in front: two folded points, like a sailor's collar
    for s in (1, -1):
        c = Part("collar_%d" % s, w_mantle, line=0.5, ao=0.5, sharp=SHARP)
        A, B, C, D = V(s * 0.075, 0.066, 1.512), V(s * 0.198, 0.020, 1.468), V(s * 0.145, 0.116, 1.325), V(s * 0.120, 0.112, 1.44)
        folded(c, [("paper", [A, B, D]), ("fold", [B, C, D]), ("paper", [A, D, C])], 0.008, back="verm")
        E, F = A.lerp(C, 0.04), C.lerp(A, 0.0)
        airmail(c, lambda t, q, E=E, F=F, B=B, s=s: E.lerp(F, t) + (B - A).normalized() * (0.026 * (1 - q) * (1 - 0.55 * t)) + V(0, 0.016, 0.0), 8, 0.02)
        folded(c, [("paper", [V(s * 0.196, 0.022, 1.470), V(s * 0.205, -0.062, 1.462), V(s * 0.085, -0.090, 1.506), V(s * 0.078, 0.060, 1.514)])], 0.008, back="verm")

    # ======================================================== HEAD: a crane
    H.group("head")
    sc = (HEAD, HEAD_SCALE)
    HC = V(0, 0.012, 1.668)
    ha, hb, hc = 0.098, 0.112, 0.122
    hood = Clay(voxel=0.009, smooth_iters=2, tris=900)
    keys = [vk(1.53, 0.046, 0.046), vk(1.565, 0.05, 0.05)]
    for dz in (-0.1, -0.066, -0.02, 0.04, 0.088, 0.112, 0.1215):
        s = sqrt(max(1 - (dz / hc) ** 2, 0.0004))
        keys.append(vk(HC.z + dz, ha * s * 1.02, hb * s, hb * s * 1.06, y=HC.y))
    hood.loft(keys, "indigo_dk", sides=18, steps=3)
    head_p = Part("head", "head", line=0.4, scale=sc)
    hood.into(head_p)
    HS = Surf(hood, centre=V(0, HC.y, 0))
    # the hood: flat panels round the back of the head, meeting in a ridge
    hd = Part("hood", "head", line=0.55, scale=sc, sharp=SHARP)
    HZ = [(0.118, 0.018), (0.085, 0.016), (0.02, 0.020), (-0.055, 0.016), (-0.108, 0.026)]

    def hoodp(a, k):
        dz, off = HZ[k]
        rx, ry = (ha + off), (hb + off)
        s = sqrt(max(1 - (dz / (hc + 0.012)) ** 2, 0.03))
        ridge = 0.016 * exp(-((a + pi / 2) / 0.25) ** 2)
        return V(HC.x + rx * s * cos(a), HC.y + (ry * s + ridge) * sin(a), HC.z + dz + 0.016 * exp(-((a + pi / 2) / 0.5) ** 2) * (1 if k < 1 else 0))
    angs = [radians(x) for x in (22, -8, -38, -66, -90, -114, -142, -172, -202)]
    fs = []
    for k in range(4):
        for i in range(8):
            lit = (i + k) % 2 == 0
            m = ("indigo" if lit else "indigo_dk") if (i in (0, 7) or k == 3) else ("paper" if lit else "fold")
            fs.append((m, [hoodp(angs[i], k), hoodp(angs[i + 1], k), hoodp(angs[i + 1], k + 1), hoodp(angs[i], k + 1)]))
    top_c = V(0, HC.y - 0.01, HC.z + 0.146)
    for i in range(8):
        fs.append(("verm" if i in (3, 4) else "paper" if i % 2 else "fold", [hoodp(angs[i], 0), hoodp(angs[i + 1], 0), top_c]))
    folded(hd, fs, 0.008)
    # behind: a white letter-fold over the indigo, with a red diamond (what the player looks at all day)
    hb_ = Part("hood_back", "head", line=0.45, scale=sc, sharp=SHARP)

    def onb(x, k, h):
        p = hoodp(-pi / 2 + x, k)
        return p + V(x * 0.3, -1, 0).normalized() * h
    L0, L1, M0, M1, MB = onb(-0.72, 1, 0.006), onb(0.72, 1, 0.006), onb(-0.52, 2, 0.008), onb(0.52, 2, 0.008), onb(0, 3, 0.012)
    Cn, Ct = onb(0, 2, 0.016), onb(0, 1, 0.012)
    folded(hb_, [("indigo", [L1, Ct, Cn, M1]), ("indigo_dk", [Ct, L0, M0, Cn]), ("indigo_dk", [M1, Cn, MB]), ("indigo", [Cn, M0, MB])], 0.006)
    gem(hb_, Cn + V(0, -0.002, 0.004), 0.020, 0.010, 0.030, "verm", fwd=V(0, -1, 0.05))

    def face_y(x, z, off):
        arg = 1 - (x / (ha + off)) ** 2 - (z / (hc + off)) ** 2
        y = (hb + off) * sqrt(max(arg, 0.10))
        y += 0.030 * max(0.0, 1 - abs(x) / 0.040) * max(0.0, 1 - abs(z + 0.012) / 0.095)        # the ridge down to the beak
        return y

    def on_face(off):
        return lambda x, z, h: V(HC.x + x, HC.y + face_y(x, z, off) + h, HC.z + z)
    F = on_face(0.014)
    mask_p = Part("mask", "head", line=0.5, scale=sc, sharp=12.0)

    def P(x, z, h=0.0):
        return F(x, z, h)
    for sx in (1, -1):
        a, b = ("paper", "fold") if sx > 0 else ("fold", "paper")

        def Q(x, z, h=0.0, sx=sx):
            return P(sx * x, z, h)
        brow, inner, chin, cheek, temple, side_, crown = Q(0, 0.066, 0.006), Q(0, 0.0, 0.006), Q(0, -0.098), Q(0.060, -0.072), Q(0.098, 0.050), Q(0.098, -0.020), Q(0, 0.106)
        eye_ = Q(0.046, 0.016)
        up = Q(0.058, 0.084)
        folded(mask_p, [(a, [brow, up, eye_]), (a, [up, temple, eye_]), (b, [temple, side_, eye_]), (a, [side_, cheek, eye_]),
                        (b, [cheek, chin, inner, eye_]), (b, [inner, brow, eye_]), ("verm", [crown, up, brow])], 0.010, back="indigo_dk")
    marks = Part("face_marks", "head", line=0.0, ao=0.2, scale=sc)
    for sx in (1, -1):
        for pts, m, h in (([(0.072, -0.008), (0.096, 0.020), (0.092, -0.030)], "indigo", 0.003), ([(0.050, -0.040), (0.078, -0.022), (0.058, -0.066)], "verm", 0.003)):
            plate(marks, [(sx * x, z) for x, z in (pts if sx > 0 else pts[::-1])], F, h, m, cuts=0)
    for sx, tag in ((1, "R"), (-1, "L")):
        c = F(sx * 0.047, 0.018, 0.0)
        # a cut-out eye: an indigo leaf, the dark eye in it on the face's own bone
        ln_ = Part("eye_cut_" + tag, "head", line=0.0, ao=0.2, scale=sc)
        leaf = [(0.012, 0.004), (0.030, -0.014), (0.058, -0.012), (0.090, 0.040), (0.050, 0.046), (0.026, 0.032)]
        plate(ln_, [(sx * x, z) for x, z in (leaf if sx > 0 else leaf[::-1])], F, 0.006, "indigo", cuts=1)
        ep = Part("face_eye_" + tag, "eye_" + tag, line=0.0, ao=0.1, scale=sc)
        leaf2 = [(0.021, 0.006), (0.034, -0.007), (0.056, -0.005), (0.077, 0.031), (0.050, 0.036), (0.030, 0.026)]
        plate(ep, [(sx * x, z) for x, z in (leaf2 if sx > 0 else leaf2[::-1])], F, 0.011, "night", cuts=1)
        g = [(0.050, 0.014), (0.058, 0.012), (0.062, 0.024), (0.052, 0.025)]
        plate(ep, [(sx * x, z) for x, z in (g if sx > 0 else g[::-1])], F, 0.015, "paper", cuts=0)
        bp = Part("face_brow_" + tag, "brow_" + tag, line=0.35, scale=sc, sharp=SHARP)
        b0, b1, b2, b3 = F(sx * 0.014, 0.046, 0.012), F(sx * 0.060, 0.066, 0.020), F(sx * 0.108, 0.082, 0.014), F(sx * 0.066, 0.052, 0.012)
        folded(bp, [("verm", [b0, b1, b3]), ("verm_dk", [b1, b2, b3])], 0.007)
    # the beak: long and straight, four planes, red to a dark tip
    B0 = F(0.0, -0.030, 0.0)
    up = "beak_up" if "beak_up" in J else "head"          # the hero's upper beak lifts when it calls
    y0 = HEAD.y + (B0.y - HEAD.y) * HEAD_SCALE
    def w_beak(co):
        k = smooth(y0 - 0.012, y0 + 0.02, co.y)
        return {"head": 1 - k, up: k} if up != "head" else {"head": 1.0}
    beak = Part("beak", w_beak, line=0.45, scale=sc, sharp=SHARP)
    tipb = B0 + V(0, 0.205, -0.062)
    rt, rl, rr, rb = B0 + V(0, -0.02, 0.040), B0 + V(-0.034, -0.03, -0.004), B0 + V(0.034, -0.03, -0.004), B0 + V(0, -0.02, -0.008)
    mid = 0.62
    mt, ml, mr, mb = [p.lerp(tipb, mid) for p in (rt, rl, rr, rb)]
    wt, wl, wr, wb = [p.lerp(tipb, 0.26) for p in (rt, rl, rr, rb)]
    bm = bmesh.new()
    cols = [[("paper"), ("fold")], [("verm"), ("verm_dk")], [("indigo"), ("indigo_dk")]]
    R_ = [[rt, rr, rb, rl], [wt, wr, wb, wl], [mt, mr, mb, ml]]
    R_ = [[bm.verts.new(p) for p in r] for r in R_]
    vt = bm.verts.new(tipb)
    for k in range(2):
        for i in range(4):
            f = bm.faces.new((R_[k][i], R_[k][(i + 1) % 4], R_[k + 1][(i + 1) % 4], R_[k + 1][i]))
            f.material_index = H.mi(cols[k][0 if i in (0, 1) else 1])
    for i in range(4):
        bm.faces.new((R_[2][i], R_[2][(i + 1) % 4], vt)).material_index = H.mi(cols[2][0 if i in (0, 1) else 1])
    bm.faces.new(R_[0][::-1]).material_index = H.mi("fold")
    beak.merge(bm)
    jaw = Part("beak_lower", "jaw", line=0.4, scale=sc, sharp=SHARP)
    jt = B0 + V(0, 0.158, -0.064)
    j0, j1, j2 = B0 + V(-0.026, -0.02, -0.014), B0 + V(0.026, -0.02, -0.014), B0 + V(0, -0.02, -0.040)
    bm = bmesh.new()
    vs = [bm.verts.new(p) for p in (j0, j1, j2, jt)]
    for idx, m in (((0, 1, 3), "verm_dk"), ((1, 2, 3), "verm"), ((2, 0, 3), "verm_dk"), ((2, 1, 0), "verm_dk")):
        bm.faces.new([vs[i] for i in idx]).material_index = H.mi(m)
    jaw.merge(bm)
    # the crest: three spires, the middle one red and highest
    c1 = J["crest_1"]
    cr = Part("crest", lambda co: {"crest_0": smooth(c1.z + 0.02, c1.z - 0.08, co.z), "crest_1": 1 - smooth(c1.z + 0.02, c1.z - 0.08, co.z)},
              line=0.55, ao=0.5, scale=sc, sharp=SHARP)
    spire(cr, V(0, 0.030, 1.772), V(0, -0.125, 2.055), 0.046, V(1, 0, 0), V(0, -0.016, -0.010), ("verm", "verm_dk"), tip="paper", tip_at=0.74)
    # (and its other face, so it is as full from the front)
    spire(cr, V(0, 0.034, 1.772), V(0, -0.123, 2.050), 0.046, V(1, 0, 0), V(0, 0.022, 0.012), ("verm_dk", "verm"), tip="paper", tip_at=0.74)
    for sx, tag in ((1, "R"), (-1, "L")):
        sp = Part("crest_" + tag, "crest_" + tag, line=0.55, ao=0.5, scale=sc, sharp=SHARP)
        a, b = V(sx * 0.052, 0.020, 1.752), V(sx * 0.158, -0.098, 1.968)
        side = V(0.86, 0.10, -0.42 * sx * sx).normalized() if sx > 0 else V(0.86, -0.10, 0.42).normalized()
        spire(sp, a, b, 0.040, side, V(0, -0.016, -0.006), ("paper", "fold"), tip="indigo", tip_at=0.66)
        spire(sp, a + V(0, 0.004, 0), b + V(0, 0.003, 0), 0.040, side, V(0, 0.020, 0.008), ("fold", "paper"), tip="indigo", tip_at=0.66)
        # cheek folds lying back along the head
        wp = Part("cheek_" + tag, "winglet_" + tag, line=0.45, ao=0.6, scale=sc, sharp=SHARP)
        for dz, ln, m in ((0.022, 0.150, ("paper", "fold")), (-0.030, 0.115, ("verm", "verm_dk"))):
            r = V(sx * 0.100, 0.045, 1.668 + dz)
            spire(wp, r, r + V(sx * 0.045, -ln, dz * 0.9 + 0.012), 0.026, V(0, 0.15, 1).normalized(), V(sx * 0.016, 0, 0), m, tip="indigo" if dz > 0 else "verm", tip_at=0.7)

    # ======================================================== ARMS
    H.group("arms")
    for sx, tag in ((1, "R"), (-1, "L")):
        SH, EL, WR = J["upper_arm_" + tag], J["forearm_" + tag], J["hand_" + tag]
        X = EL.x
        w_arm = H.w_z([("forearm_" + tag, 0), ("upper_arm_" + tag, EL.z)], soft=0.05)
        arm = Clay(voxel=0.009, smooth_iters=4, tris=1300)
        arm.loft([vk(1.50, 0.02, 0.02, x=SH.x), vk(1.475, 0.054, 0.056, x=SH.x), vk(1.43, 0.064, 0.068, x=SH.x + sx * 0.004),
                  vk(1.34, 0.056, 0.060, x=SH.x + sx * 0.008), vk(1.24, 0.045, 0.049, x=X), vk(1.145, 0.042, 0.045, x=X),
                  vk(1.08, 0.043, 0.046, x=X), vk(0.98, 0.037, 0.039, x=X), vk(0.895, 0.030, 0.032, x=X),
                  vk(0.87, 0.02, 0.02, x=X)], "paper", sides=14, steps=3)
        arm_p = Part("arm_" + tag, w_arm, line=0.5, paint=lambda co: 0.30 * exp(-((co.z - 1.145) / 0.03) ** 2) * smooth(-0.02, 0.03, co.y))
        arm.into(arm_p, lambda c: "indigo" if c.z < 0.935 else ("fold" if c.y < -0.012 else None))
        # the shoulder: three paper kites, one under the other
        pad = Part("pad_" + tag, "upper_arm_" + tag, line=0.55, sharp=SHARP)
        O = V(SH.x + sx * 0.006, 0, 1.492)
        for k, (drop, out, dep, mats) in enumerate(((0.205, 0.082, 0.082, ("indigo", "indigo_dk")), (0.145, 0.094, 0.090, ("paper", "fold")), (0.082, 0.098, 0.086, ("verm", "verm_dk")))):
            tp = O + V(0, 0, 0.004 + 0.008 * k)
            ridge = V(SH.x + sx * (out + 0.014), 0, 1.492 - drop * 0.42)
            fr_, bk_ = V(SH.x + sx * out * 0.60, dep, 1.492 - drop * 0.52), V(SH.x + sx * out * 0.60, -dep, 1.492 - drop * 0.52)
            pt = V(SH.x + sx * (out + 0.002), 0, 1.492 - drop)
            folded(pad, [(mats[0], [tp, fr_, ridge]), (mats[1], [tp, ridge, bk_]), (mats[1], [fr_, pt, ridge]), (mats[0], [ridge, pt, bk_])], 0.008, back="verm_dk")
        # bands round the forearm: the address strip
        AL = Loft([vk(1.27, 0.050, 0.054, x=X), vk(1.20, 0.0445, 0.0480, x=X)])
        for z, m in ((1.250, "verm"), (1.228, "indigo")):
            H.loft_band(arm_p, AL, z - 0.007, z + 0.007, m, th=0.006, sides=14, off=0.0)
        # the cuff: a pleated paper bell with a striped hem

        def sleeve_fn(u, v, X=X, sx=sx):
            a = 2 * pi * u
            pl = 1 if int(round(u * 24)) % 2 else -1
            r = lerp(0.046, 0.094, v ** 1.2) + 0.008 * pl * v
            back = 0.5 - 0.5 * sin(a)
            z = lerp(1.170, 1.030 - 0.045 * back, v)
            return V(X + r * cos(a), r * 1.06 * sin(a) - 0.016 * v, z)

        def sleeve_w(co, tag=tag):
            hem = 0.85 * smooth(1.13, 1.05, co.z)
            return {"forearm_" + tag: 1 - hem, "sleeve_" + tag: hem}
        sl = Part("sleeve_" + tag, sleeve_w, line=0.32, ao=0.6, sharp=SHARP)
        sheet(sl, sleeve_fn, 24, 4, "paper", "verm", "indigo", 0.008, V(X, 0, 1.10), closed_u=True,
              mat_fn=lambda u, v: ("verm", "paper", "indigo", "paper")[int(u * 24) % 4] if v > 0.74 else ("fold" if int(u * 24) % 2 else None))
        H.loft_band(arm_p, Loft([vk(1.20, 0.044, 0.047, x=X), vk(1.15, 0.0435, 0.0465, x=X)]), 1.158, 1.180, "verm", th=0.009, sides=14, off=0.002)
        H.loft_band(arm_p, Loft([vk(0.95, 0.0345, 0.0365, x=X), vk(0.89, 0.031, 0.033, x=X)]), 0.898, 0.914, "paper", th=0.008, sides=12, off=0.001)
        H.hand2(tag, WR, sx, "indigo", "indigo", scale=HAND_SCALE, curl=0.1, thick=0.9, line=0.4, length=1.1, tris=800)

    # ======================================================== LEGS
    H.group("legs")
    for sx, tag in ((1, "R"), (-1, "L")):
        KN, TO = J["shin_" + tag], J["toe_" + tag]
        X = KN.x
        w_leg = H.w_z([("shin_" + tag, 0), ("thigh_" + tag, KN.z)], soft=0.06)
        leg = Clay(voxel=0.01, smooth_iters=4, tris=1900)
        leg.loft([vk(1.03, 0.03, 0.03, x=X), vk(0.995, 0.074, 0.082, x=X), vk(0.92, 0.094, 0.100, 0.104, x=X + sx * 0.006),
                  vk(0.78, 0.082, 0.090, 0.088, x=X + sx * 0.006), vk(0.62, 0.063, 0.070, x=X), vk(0.515, 0.053, 0.058, 0.055, x=X),
                  vk(0.44, 0.050, 0.052, 0.058, x=X), vk(0.36, 0.051, 0.048, 0.064, x=X), vk(0.26, 0.043, 0.042, 0.051, x=X),
                  vk(0.16, 0.034, 0.036, 0.037, x=X), vk(0.11, 0.033, 0.035, x=X), vk(0.08, 0.02, 0.02, x=X)], "paper", sides=16, steps=4)
        leg_p = Part("leg_" + tag, w_leg, line=0.55, paint=lambda co, X=X, sx=sx: 0.25 * exp(-((co.z - 0.515) / 0.035) ** 2) * smooth(0.02, -0.03, co.y)
                     + 0.25 * smooth(0.02, -0.05, (co.x - X) * sx) * smooth(0.5, 0.9, co.z))
        leg.into(leg_p, lambda c, X=X, sx=sx: "fold" if (c.x - X) * sx < 0.012 else None)
        LS = Surf(leg, centre=V(X, 0, 0))
        # a white crease down the outside of the trousers
        cz = Part("crease_" + tag, w_leg, line=0.0, ao=0.3)
        out = 0.0 if sx > 0 else pi
        for a0, m, w in ((out - sx * 0.10, "indigo", 0.16), (out + sx * 0.18, "verm", 0.07)):
            zs = [0.90 - 0.056 * i for i in range(9)]
            bm = bmesh.new()
            rows = [[bm.verts.new(LS.hit(a0 + d * w, z, 0.003)) for d in (-0.5, 0.5)] for z in zs]
            for a, b in zip(rows, rows[1:]):
                bm.faces.new((a[0], a[1], b[1], b[0])).material_index = H.mi(m)
            bm.faces.ensure_lookup_table()
            bm.normal_update()
            if bm.faces[0].normal.x * sx < 0:
                bmesh.ops.reverse_faces(bm, faces=bm.faces[:])
            cz.merge(bm, recalc=False)
        # gaiters: folded paper wound up the shin, each turn lapping the one below
        ga = Part("gaiter_" + tag, "shin_" + tag, line=0.45, sharp=SHARP)
        for k, (z0, z1, m0, m1) in enumerate(((0.235, 0.120, "fold", "paper"), (0.330, 0.215, "paper", "fold"), (0.425, 0.310, "fold", "paper"))):
            def wrap(u, v, z0=z0, z1=z1, LS=LS, X=X, k=k):
                a = 2 * pi * u + 0.4
                z = lerp(z0, z1, v) + 0.014 * cos(a + k * 2.0)
                p = LS.hit(a, z, 0.007 + 0.009 * v)
                return p
            sheet(ga, wrap, 10, 1, m0, "fold", "indigo_dk", 0.006, V(X, 0, (z0 + z1) / 2), closed_u=True, mat_fn=lambda u, v, k=k: (("indigo", "indigo_dk") if k == 1 else ("paper", "fold"))[0 if u < 0.5 else 1])
        # the knee: a kite
        kp = Part("knee_" + tag, lambda co, tag=tag: {"shin_" + tag: 0.5, "thigh_" + tag: 0.5}, line=0.5, sharp=SHARP)
        ku, kd, kl, kr, km = LS.hit(pi / 2, 0.600, 0.010), LS.hit(pi / 2, 0.418, 0.014), LS.hit(pi / 2 + 1.0, 0.520, 0.008), LS.hit(pi / 2 - 1.0, 0.520, 0.008), LS.hit(pi / 2, 0.525, 0.032)
        folded(kp, [("paper", [ku, kr, km]), ("fold", [kr, kd, km]), ("paper", [kd, kl, km]), ("fold", [kl, ku, km])], 0.008, back="verm")
        # shoes: a boat fold, red, drawn to a point
        ft = Part("foot_" + tag, lambda co, tag=tag, ty=TO.y: {"foot_" + tag: 1 - smooth(ty - 0.03, ty + 0.03, co.y),
                                                                "toe_" + tag: smooth(ty - 0.03, ty + 0.03, co.y)}, line=0.55, sharp=24.0)
        rings = [(-0.084, 0.030, 0.064, 0.090), (-0.045, 0.040, 0.020, 0.120), (0.015, 0.044, 0.012, 0.126), (0.070, 0.045, 0.010, 0.096), (0.125, 0.042, 0.010, 0.070),
                 (0.180, 0.030, 0.014, 0.056), (0.232, 0.012, 0.030, 0.052)]
        bm = bmesh.new()
        RR = []
        for y, w, z0, z1 in rings:
            zc = lerp(z0, z1, 0.42)
            RR.append([bm.verts.new(V(X + dx, y, z)) for dx, z in ((-w * 0.72, z0), (w * 0.72, z0), (w, zc), (w * 0.42, z1), (-w * 0.42, z1), (-w, zc))])
        for k in range(len(RR) - 1):
            for i in range(6):
                f = bm.faces.new((RR[k][i], RR[k][(i + 1) % 6], RR[k + 1][(i + 1) % 6], RR[k + 1][i]))
                f.material_index = H.mi("indigo_dk" if i == 0 else ("verm" if i in (2, 3) else "verm_dk") if k < 4 else "paper" if i in (2, 3) else "fold")
        bm.faces.new(RR[0][::-1]).material_index = H.mi("verm_dk")
        tp = bm.verts.new(V(X, 0.262, 0.062))
        for i in range(6):
            bm.faces.new((RR[-1][i], RR[-1][(i + 1) % 6], tp)).material_index = H.mi("paper" if i in (2, 3) else "fold")
        ft.merge(bm)
        aw = Part("ankle_wing_" + tag, "foot_" + tag, line=0.45, ao=0.5, sharp=SHARP)          # two small folded wings at the heel
        for dz, ln, m in ((0.055, 0.130, ("paper", "fold")), (0.004, 0.098, ("indigo", "indigo_dk"))):
            r0 = V(X + sx * 0.040, -0.020, 0.100)
            spire(aw, r0, r0 + V(sx * 0.030, -ln, dz + 0.02), 0.022, V(0, 0.2, 1).normalized(), V(sx * 0.014, 0, 0), m, tip="verm", tip_at=0.7)

    # ======================================================== CLOTH
    H.group("cloth")
    # the pleated skirt: it follows the thighs at the sides and the front flap's hinge in the middle
    f0, f1 = J["flap_0"], J["flap_1"]
    PL = 24

    def skirt_w(co):
        v = smooth(1.00, 0.84, co.z)
        a = atan2(co.y, co.x)
        fr_ = smooth(0.30, 0.80, sin(a)) * v
        r = smooth(-0.07, 0.07, co.x)
        k = 0.62 * v * (1 - fr_)
        return {"pelvis": 1 - fr_ - k, "flap_0": fr_, "thigh_R": k * r, "thigh_L": k * (1 - r)}

    def skirt_fn(u, v):
        a = 2 * pi * u
        pl = 1 if int(round(u * PL * 2)) % 2 else -1
        r = lerp(0.140, 0.262, v ** 0.9) + 0.013 * pl * (0.35 + 0.65 * v)
        z = 1.018 - 0.262 * v - 0.030 * v * (0.5 - 0.5 * sin(a)) + 0.010 * pl * v
        return V(r * cos(a), -0.006 + r * 0.90 * sin(a), z)
    sk = Part("skirt", skirt_w, line=0.32, ao=0.6, sharp=SHARP)

    def skirt_m(u, v):
        k = int(u * PL * 2)
        if v > 0.75:
            return ("indigo", "indigo_dk")[k % 2]
        return ("paper", "fold")[k % 2] if (k // 2) % 6 else ("verm", "verm_dk")[k % 2]
    sheet(sk, skirt_fn, PL * 2, 4, "paper", "indigo_dk", "indigo_dk", 0.007, V(0, 0, 0.9), closed_u=True, mat_fn=skirt_m)
    # the front tongue: an addressed letter with its stamp, on the hero's flap joints
    w_flap = lambda co: {"flap_0": 1 - smooth(f1.z + 0.06, f1.z - 0.06, co.z), "flap_1": smooth(f1.z + 0.06, f1.z - 0.06, co.z)}

    def tongue(x, z, h):
        v = (1.040 - z) / 0.38
        return V(f0.x * v + x, 0.150 + 0.075 * v ** 0.8 - 1.2 * x * x + (0.010 if int(v * 3) % 2 else 0.0) * 0 + h, z)
    tg = Part("letter", w_flap, line=0.35, ao=0.5, sharp=SHARP)
    zs = [1.040, 0.940, 0.840, 0.740, 0.690]
    for i in range(3):
        fs = [("paper" if i % 2 == 0 else "fold", [tongue(-0.058, zs[i], 0), tongue(0.0, zs[i], 0.004), tongue(0.0, zs[i + 1], 0.004), tongue(-0.058, zs[i + 1], 0)]),
              ("fold" if i % 2 == 0 else "paper", [tongue(0.0, zs[i], 0.004), tongue(0.058, zs[i], 0), tongue(0.058, zs[i + 1], 0), tongue(0.0, zs[i + 1], 0.004)])]
        folded(tg, fs, 0.008, back="verm")
    folded(tg, [("verm", [tongue(-0.058, 0.740, 0), tongue(0.0, 0.740, 0.004), tongue(0.0, 0.672, 0.004)]), ("verm_dk", [tongue(0.0, 0.740, 0.004), tongue(0.058, 0.740, 0), tongue(0.0, 0.672, 0.004)])], 0.008)
    for s in (1, -1):
        airmail(tg, lambda t, q, s=s: tongue(s * (0.062 - 0.016 * q), lerp(1.02, 0.742, t), 0.010), 13, 0.016)
    script(tg, lambda x, z, h: tongue(x, z, 0.006 + h), 4, -0.036, 0.036, 0.872, 0.022, seed=3)
    plate(tg, [(0.006, 0.915), (0.036, 0.915), (0.036, 0.955), (0.006, 0.955)], tongue, 0.010, "stamp", cuts=0)
    plate(tg, [(0.013, 0.925), (0.022, 0.921), (0.032, 0.946), (0.020, 0.936)], tongue, 0.012, "verm", cuts=0)
    # behind: one long letter coming unfolded, in two strips on the coat-tail chains
    for sx, tag in ((1, "R"), (-1, "L")):
        p0, p1 = J["c_tail_%s_0" % tag], J["c_tail_%s_6" % tag]
        d = (p1 - p0).normalized()
        L = (p1 - p0).length * 7.0 / 6.0 + 0.10
        side = (V(1, 0, 0) - d * d.x).normalized()
        nrm = d.cross(side).normalized()
        if nrm.y > 0:
            nrm = -nrm
        names = ["c_tail_%s_%d" % (tag, i) for i in range(7)]
        tp = Part("tail_" + tag, H.w_chain(names, [i / 7.0 for i in range(1, 7)], lambda co, p0=p0, d=d, L=L: H.clamp01((co - p0).dot(d) / L), soft=0.05),
                  line=0.38, ao=0.45, sharp=10.0)
        NF = 7

        def strip(x, v, h, p0=p0, d=d, side=side, L=L, nrm=nrm, sx=sx):
            k = v * NF
            zig = abs((k % 2.0) - 1.0)                      # an accordion fold: out, in, out
            w = lerp(0.050, 0.074, smooth(0.0, 0.5, v))
            return p0 + V(0, -0.032, -0.05) + d * (L * v) + side * (x * w + sx * 0.022 * v) + nrm * (0.022 * zig + h - 0.02)
        for i in range(NF):
            a, b = i / float(NF), (i + 1) / float(NF)
            m = "paper" if i % 2 == 0 else "fold"
            last = i == NF - 1
            bl, br = (b + (0.05 if last else 0.0)), (b + (0.05 if last else 0.0))
            folded(tp, [(m, [strip(-1, a, 0), strip(0, a, 0), strip(0, b - (0.05 if last else 0), 0), strip(-1, bl, 0)]),
                        (m, [strip(0, a, 0), strip(1, a, 0), strip(1, br, 0), strip(0, b - (0.05 if last else 0), 0)])], 0.007, back="verm" if i % 2 else "verm_dk")
            if 1 <= i < NF - 1:
                script(tp, lambda x, z, h, a=a, b=b: strip(x, lerp(a, b, -z), 0.0015 + h), 3, -0.50, 0.55, -0.26, 0.24, t=0.030, seed=i + (5 if sx > 0 else 0))
        for s in (1, -1):
            airmail(tp, lambda t, q, s=s: strip(s * (1.05 - 0.22 * q), t, 0.004), 28, 0.02, th=0.004)

    # the scarf: a kite's tail. A folded collar round the neck, a long red ribbon, seven bows.
    wr = Part("scarf_wrap", lambda co: {"chest": 0.7, "head": 0.3}, line=0.55, ao=0.5, sharp=SHARP)
    for k, (z, r0, r1, hgt, m) in enumerate(((1.505, 0.112, 0.098, 0.055, ("verm_dk", "verm")), (1.548, 0.098, 0.078, 0.050, ("verm", "verm_dk")))):
        def col(u, v, z=z, r0=r0, r1=r1, hgt=hgt, k=k):
            a = 2 * pi * u + k * pi / 9
            r = lerp(r0, r1, v) + (0.016 * sin(pi * v))
            return V(r * cos(a), -0.008 + r * 0.98 * sin(a), z + hgt * (v - 0.5) - 0.012 * sin(a) + 0.006 * sin(2 * a))
        sheet(wr, col, 9, 2, m[0], "verm_dk", "verm_dk", 0.012, V(0, 0, z), closed_u=True, mat_fn=lambda u, v, m=m: m[int(u * 9 + (v > 0.5)) % 2])
    s0, s13 = J["c_scarf_0"], J["c_scarf_13"]
    d = (s13 - s0).normalized()
    L = (s13 - s0).length * 14.0 / 13.0
    names = ["c_scarf_%d" % i for i in range(14)]
    w_sc = H.w_chain(names, [i / 14.0 for i in range(1, 14)], lambda co: H.clamp01((co - s0).dot(d) / L), soft=0.03)
    nn = d.cross(V(1, 0, 0)).normalized()
    if nn.z < 0:
        nn = -nn
    sp = Part("scarf", w_sc, line=0.5, ao=0.3, sharp=SHARP)

    def scarf_fn(u, v):
        w = 0.043 - 0.012 * v
        return s0 + d * (L * v) + V((2 * u - 1) * w, 0, 0) + nn * (0.012 * (1 - abs(2 * u - 1)))
    sheet(sp, scarf_fn, 2, 56, "verm", "verm_dk", "verm_dk", 0.007, s0 + V(0, 0, -1), mat_fn=lambda u, v: "verm" if u < 0.5 else "verm_dk")
    for k, v in enumerate((0.20, 0.335, 0.465, 0.59, 0.71, 0.825, 0.93)):
        c = s0 + d * (L * v) + nn * 0.010
        w, ln = 0.128 - 0.007 * k, 0.050 - 0.002 * k
        mats = (("paper", "fold"), ("indigo", "indigo_dk"))[k % 2]
        bow = Part("bow_%d" % k, w_sc, line=0.32, ao=0.3, sharp=SHARP)
        for s in (1, -1):                   # two triangles, each creased down its middle, a hair apart from the ribbon
            e = V(s * w, 0, 0)
            folded(bow, [(mats[0], [c + nn * 0.006, c + e - d * ln, c + e * 0.90 + nn * 0.022]), (mats[1], [c + nn * 0.006, c + e * 0.90 + nn * 0.022, c + e + d * ln])], 0.006)
        gem(bow, c + nn * 0.008, 0.018, 0.012, 0.022, "verm" if k % 2 == 0 else "stamp", fwd=nn)
    # the end: a little folded kite
    c0_, c1_ = s0 + d * (L * 0.985), s0 + d * (L * 1.085)
    spire(sp, c0_, c1_, 0.050, V(1, 0, 0), nn * 0.018, ("paper", "fold"), tip="indigo", tip_at=0.72, belly=0.35)

    # ======================================================== THE WINGS: eight blades to an arm
    # (pivot height on the arm, bone, length, half width, which colour its tip has)
    H.group("wings")
    BL = [(0.905, "forearm", 0.560, 0.043, "verm"), (0.945, "forearm", 0.555, 0.045, "indigo"), (0.985, "forearm", 0.535, 0.046, "verm"),
          (1.030, "forearm", 0.505, 0.046, "indigo"), (1.080, "forearm", 0.470, 0.045, "verm"),
          (1.190, "upper_arm", 0.430, 0.044, "indigo"), (1.250, "upper_arm", 0.400, 0.043, "verm"), (1.310, "upper_arm", 0.360, 0.040, "indigo")]
    for sx, tag in ((1, "R"), (-1, "L")):
        for i, (z, bone, ln, w, tipm) in enumerate(BL):
            # (one behind the other, or the outline's weld would sew neighbours together; the rig puts them back)
            pv = V(sx * 0.184, -0.036 - 0.022 * i, z)
            nm = "blade_%s%d" % (tag, i)
            H.Rig.bone(nm, pv, "%s_%s" % (bone, tag))
            p = Part(nm, nm, line=0.28, ao=0.25, sharp=SHARP)

            def B(x, t, h, pv=pv, ln=ln, w=w, sx=sx):
                ridge = 0.013 * (1 - abs(x)) * smooth(0.0, 0.2, t) * (1 - 0.6 * smooth(0.7, 1.0, t))
                return pv + V(sx * x * w, -ridge + h, -ln * t)
            inner = (0.0, 0.16, 0.60, 0.78)
            wid = (0.34, 0.80, 1.0, 0.96)
            fs = []
            for k in range(3):
                col = lambda s, k=k: ("paper" if s > 0 else "fold")
                for s in (1, -1):
                    a, b = inner[k], inner[k + 1]
                    fs.append((col(s), [B(0, a, 0), B(s * wid[k], a, 0), B(s * wid[k + 1], b, 0), B(0, b, 0)]))
            # the tip, cut aslant; a dog-ear folded over where the colour begins
            fs += [(tipm, [B(0, 0.78, 0), B(0.96, 0.78, 0), B(0.62, 0.95, 0), B(0.20, 1.0, 0)]), (tipm + "_dk", [B(-0.96, 0.78, 0), B(0, 0.78, 0), B(0.20, 1.0, 0)])]
            folded(p, fs, 0.005)
            for side in (-1, 1):           # written on, both faces
                script(p, lambda x, q, h, side=side, B=B: B(q * 1.0, x, (side * 0.0022) if side < 0 else 0.0075), 2, 0.22, 0.70, 0.55, 0.32, t=0.045, seed=i * 2 + sx)

    # The blades move, so the still shadow model is made again without them; the rig gives them their own.
    make = H.finish

    def finish(name, out):
        r = make(name, out)
        sh = bpy.data.objects[name + "_Shadow"]
        blades = {g.index for g in sh.vertex_groups if g.name.startswith("blade_")}
        bm = bmesh.new()
        bm.from_mesh(sh.data)
        lay = bm.verts.layers.deform.active
        dead = [v for v in bm.verts if sum(w for k, w in v[lay].items() if k in blades) > 0.5]
        bmesh.ops.delete(bm, geom=dead, context='VERTS')
        bm.to_mesh(sh.data)
        bm.free()
        print("SHADOW without the blades: %d tris (%d vertices cut)" % (sum(len(p.vertices) - 2 for p in sh.data.polygons), len(dead)))
        return r
    H.finish = finish
    return S.finish("thousand_folds")


if __name__ == "__main__":
    build()

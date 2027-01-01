# Builds the parts of Wren's legendary skin "Moth Hour" -> assets/skins/moth_hour/moth_hour.glb
#
#   blender.exe --background --python tools/skin_moth_hour_build.py -- [preview_dir] [--noexport]
#
# A moth of the lamp-lit hours. Four broad wings hang down the back like a cloak when she stands and
# spread when she flies, showing the bright eye spots of the hind pair; comb antennae, a deep fur
# ruff, a banded velvet body, a small lit lamp swinging at the front, luna-moth streamers.
# The wings are loose pieces turned by scripts/skins/air/moth_hour/rig.gd. They are modelled open and
# flat, as in a glass case; the script folds them.
# Keeps of Wren: the beaked mask with a crest (now the antennae), tiptoe shoes, the very long scarf,
# the sails under the arms (drawn by the game, coloured by the rig script).
import bmesh, os, sys
import bpy
from math import sin, cos, pi, radians, sqrt, exp, atan2
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import skin_lib as S
import hero_lib as H
from hero_lib import V, vk, smooth, lerp, Loft, Clay, Surf, Part, sheet, tube, gem, stud, plate

PAL = {
    "plum": "#5a3a86",        # velvet: wings' outer field, sleeves, hood
    "plum_dk": "#33204f",     # legs, gloves, veins
    "lilac": "#b996ea",
    "cream": "#ffe7b8",       # mask, wing bands, body bands
    "fur": "#fff0cc",
    "gold": "#efb02c",
    "lamp": "#ffd468",        # what shines: eye spots, the lamp, the antennae's tips
    "hollow": "#170e26",
}
HEAD_SCALE, HAND_SCALE = 1.2, 1.28


def w_torso():
    return H.w_z([("pelvis", 0), ("spine", 1.11), ("chest", 1.3)], soft=[0, 0.06, 0.07])


def tuft(part, base, d, ln, rad, mat, tip=None, droop=V(0, 0, 0), flat=0.5, sides=5, ref=None):
    """A lock of fur: fat near the root, curling to a point."""
    d = d.normalized()
    pts = [base - d * ln * 0.12, base + d * ln * 0.25, base + d * ln * 0.62 + droop * 0.35, base + d * ln + droop]
    r = [rad * 0.55, rad, rad * 0.72, 0.0008]
    lim = ln * 0.55
    Loft([(p, q, q * flat) for p, q in zip(pts, r)], ref=ref or V(0, 0, 1)).build(
        part, (lambda c: tip if (tip and (c - base).length > lim) else mat), sides=sides, steps=1)


# ------------------------------------------------------------------ one wing
def wing(part, pivot, sx, outline, eye, eye_r, bands, n=60, camber=0.05, th=0.009, scallop=0.012, lobes=9, edge=(0.0, 1.0)):
    """Concentric bands that run from a round eye spot out to the edge of the wing, the same on both faces.
    outline: [(x, z)] round the wing from the pivot, closed, star-shaped as seen from `eye`.
    bands: [(where it ends, material)], 0..1 = inside the eye, 1..2 = from the eye to the edge."""
    m = len(outline)
    loop = []
    for i in range(n):
        t = i * m / float(n)
        k = int(t)
        q = [V(outline[(k + j - 1) % m][0], 0, outline[(k + j - 1) % m][1]) for j in range(4)]
        f = t - k
        p = 0.5 * ((2 * q[1]) + (q[2] - q[0]) * f + (2 * q[0] - 5 * q[1] + 4 * q[2] - q[3]) * f * f + (3 * q[1] - q[0] - 3 * q[2] + q[3]) * f ** 3)
        loop.append(p)
    C = V(eye[0], 0, eye[1])
    for i in range(n):                      # the scalloped outer margin
        u = i / float(n)
        k = smooth(edge[0] - 0.02, edge[0] + 0.05, u) * (1 - smooth(edge[1] - 0.05, edge[1] + 0.02, u))
        d = (loop[i] - C).normalized()
        loop[i] = loop[i] + d * scallop * k * (abs(sin(pi * lobes * (u - edge[0]) / (edge[1] - edge[0]))) * 2 - 1)
    stops = []
    last = 0.0
    for end, mat in bands:
        steps = max(1, int((end - last) / 0.30 + 0.5)) if last >= 1.0 else 1
        for j in range(steps):
            stops.append((last + (end - last) * (j + 1) / steps, mat))
        last = end
    span = max((p - V(0, 0, 0)).length for p in loop)

    def at(i, s):
        d = (loop[i] - C).normalized()
        if s <= 1.0:
            p = C + d * eye_r * s
        else:
            p = (C + d * eye_r).lerp(loop[i], s - 1.0)
            # the pattern's edges are not clean circles: a slow wave along them
            if s < 1.9:
                p = p + d * 0.006 * sin(i * 2 * pi * 13 / n) * smooth(1.15, 1.4, s)
        r = p.length / span
        y = -camber * sin(pi * min(r * 1.05, 1.0)) - 0.5 * camber * (p.z / span) ** 2     # domed, hollow side to the front
        return V(p.x, y, p.z)

    def world(p):
        return V(pivot.x + sx * p.x, pivot.y + p.y, pivot.z + p.z)
    bm = bmesh.new()
    for side in (1, -1):
        rows = []
        for s, mat in stops:
            rim = 1.0 if s < 1.995 else 0.15
            rows.append([bm.verts.new(world(at(i, s) + V(0, side * th * 0.5 * rim, 0))) for i in range(n)])
        c = bm.verts.new(world(at(0, 0.0) + V(0, side * th * 0.5, 0)))
        for i in range(n):
            f = bm.faces.new((c, rows[0][i], rows[0][(i + 1) % n]))
            f.material_index = H.mi(stops[0][1])
        for k in range(1, len(stops)):
            for i in range(n):
                f = bm.faces.new((rows[k - 1][i], rows[k][i], rows[k][(i + 1) % n], rows[k - 1][(i + 1) % n]))
                f.material_index = H.mi(stops[k][1])
        if side == 1:
            first = rows[-1]
        else:
            for i in range(n):
                f = bm.faces.new((first[i], first[(i + 1) % n], rows[-1][(i + 1) % n], rows[-1][i]))
                f.material_index = H.mi(stops[-1][1])
    part.merge(bm)
    return at, world, loop, C


def veins(part, at, world, loop, C, ends, root, r, mat, eye_r, th):
    """Raised ribs from the root to points of the margin, on both faces; they pass round the eye spot."""
    n = len(loop)
    for e in ends:
        i = int(e * n) % n
        tip = C.lerp(loop[i], 0.93)
        for side in (1, -1):
            pts = []
            for k in range(8):
                t = k / 7.0
                p = V(root[0], 0, root[1]).lerp(tip, t)
                d = p - C
                if d.length < eye_r * 1.25:
                    p = C + d.normalized() * eye_r * 1.25
                # find the dome's depth there
                rr = p.length / max((q.length for q in loop))
                y = at.camber(p, rr)
                pts.append(world(V(p.x, y + side * th * 0.55, p.z)))
            tube(part, pts, [r] * 3 + [r * 0.85] * 3 + [r * 0.6, 0.0008], mat, sides=4, steps=1)


def build():
    J = S.begin("air", PAL, "mh_")
    HEAD = J["head"]

    # ======================================================== TORSO: velvet chest, banded body
    H.group("torso")
    body = Clay(voxel=0.010, smooth_iters=4, tris=3600)
    keys = [vk(0.86, 0.03, 0.03), vk(0.895, 0.114, 0.09, 0.104), vk(0.95, 0.140, 0.102, 0.122)]
    BZ = [1.005, 1.060, 1.115, 1.170, 1.225]                    # the body's rolls, like a moth's abdomen
    BR = [(0.131, 0.098, 0.106), (0.114, 0.090, 0.088), (0.106, 0.085, 0.080), (0.110, 0.089, 0.082), (0.121, 0.098, 0.088)]
    for z, (a, b, c) in zip(BZ, BR):
        keys += [vk(z - 0.0265, a - 0.006, b - 0.006, c - 0.006), vk(z, a + 0.009, b + 0.009, c + 0.009)]
    keys += [vk(1.255, 0.122, 0.098, 0.088), vk(1.31, 0.138, 0.110, 0.094, y=0.004), vk(1.38, 0.15, 0.114, 0.1, y=0.005),
             vk(1.44, 0.144, 0.098, 0.096), vk(1.485, 0.1, 0.08, 0.085), vk(1.525, 0.05, 0.048, 0.052),
             vk(1.60, 0.044, 0.044, 0.046), vk(1.63, 0.03, 0.03)]
    body.loft(keys, "plum", sides=22, steps=4)
    for sx in (1, -1):
        body.ball(V(sx * 0.155, 0.0, 1.432), 0.058, "plum", squash=(1.0, 0.95, 0.9))

    def body_mat(c):
        return "plum_dk" if c.z < 1.0 else "plum"
    belly = Part("belly", w_torso(), line=0.45, paint=lambda co: 0.30 * max(0.0, 1 - abs(((co.z - 0.978) / 0.055) % 1.0) * 5) + 0.2 * smooth(0.03, -0.06, co.y))
    for z, (a, b, c), m in zip(BZ, BR, ("plum", "cream", "plum", "lilac", "plum")):
        Loft([vk(z - 0.029, a - 0.010, b - 0.010, c - 0.010), vk(z - 0.018, a + 0.010, b + 0.010, c + 0.010), vk(z, a + 0.017, b + 0.017, c + 0.017),
              vk(z + 0.018, a + 0.010, b + 0.010, c + 0.010), vk(z + 0.029, a - 0.010, b - 0.010, c - 0.010)]).build(belly, m, sides=24, steps=1)
    torso_p = Part("torso", w_torso(), line=0.55, paint=H.paint_add(
        lambda co: 0.30 * max(0.0, 1 - abs(((co.z - 0.978) / 0.055) % 1.0) * 6) * (1.0 if 0.96 < co.z < 1.26 else 0.0),
        lambda co: 0.22 * smooth(0.03, -0.06, co.y)))
    body.into(torso_p, body_mat)
    TS = Surf(body)
    # the girdle: a gold cord and a crescent moon to hang the lamp from
    gird = Part("girdle", w_torso(), line=0.35)
    H.surf_band(gird, TS, 0.984, 0.022, "gold", th=0.012, off=0.004, sides=30, bevel=0.35, tilt=lambda a: 0.010 * sin(a))
    moon = Part("moon", "pelvis", line=0.35, hard=0.002)
    M = TS.hit(pi / 2, 0.995, 0.020)
    pts = []
    for k in range(15):                     # horns up: the outer arc, then the inner one back
        a = radians(158 + 224 * k / 14.0)
        pts.append((0.054 * cos(a), 0.054 * sin(a)))
    for k in range(13):
        a = radians(2 - 184 * k / 12.0)
        pts.append((0.0485 * cos(a), 0.020 + 0.040 * sin(a)))
    plate(moon, pts, lambda x, y, h: V(M.x + x, M.y + h, M.z + y), 0.016, "gold", cuts=0)
    stud(moon, M + V(0, 0.006, 0.022), 0.017, "lamp", h=0.012)
    # a peplum of wing scales over the hips, two rows
    for row, (z, r0, drop, nn, mat, rim) in enumerate(((0.985, 0.138, 0.125, 13, "plum", "lilac"), (0.990, 0.130, 0.070, 13, "lilac", "cream"))):
        sc = Part("scales_%d" % row, "pelvis", line=0.45, ao=0.7)

        def pep(u, v, z=z, r0=r0, drop=drop, nn=nn, row=row):
            a = 2 * pi * u + row * pi / nn
            lob = abs(cos(a * nn / 2.0)) ** 0.55
            f = v * (0.62 + 0.38 * lob)
            r = r0 + 0.006 * row + 0.050 * v
            return V(r * cos(a), -0.008 + r * 0.82 * sin(a), z - drop * f)
        sheet(sc, pep, 52, 4, mat, "plum_dk", rim, 0.009, V(0, 0, z), closed_u=True, mat_fn=lambda u, v, rim=rim: rim if v > 0.78 else None)
    # lacing of gold down the breast, under the ruff
    br = Part("breast", w_torso(), line=0.25)
    for sx in (1, -1):
        tube(br, [TS.hit(pi / 2 - sx * lerp(0.95, 0.10, k / 7.0), lerp(1.42, 1.262, k / 7.0), 0.004) for k in range(8)],
             [0.006] * 7 + [0.003], "gold", sides=6, steps=2)
    stud(br, TS.hit(pi / 2, 1.262, 0.006), 0.016, "lamp", h=0.012)

    # ======================================================== BACK: the fur ruff
    H.group("back")

    def w_ruff(co):
        k = 0.55 * smooth(1.54, 1.36, co.z)
        f = smooth(-0.05, 0.05, co.y)
        return {"chest": 1 - k, "mantle_B": k * (1 - f), "mantle_F": k * f}
    tiers = ((1.395, 0.168, 0.122, 0.145, 22, 0.036, "lilac", "plum", -0.95), (1.438, 0.158, 0.116, 0.135, 21, 0.036, "fur", "lilac", -0.72),
             (1.487, 0.126, 0.100, 0.125, 18, 0.034, "fur", None, -0.42), (1.535, 0.088, 0.082, 0.100, 15, 0.030, "fur", None, -0.05),
             (1.562, 0.062, 0.062, 0.070, 11, 0.024, "fur", None, 0.45))
    under = Clay(voxel=0.011, smooth_iters=5, tris=1100)
    under.loft([vk(1.36, 0.06, 0.05), vk(1.39, 0.160, 0.116, 0.126), vk(1.45, 0.150, 0.112, 0.122), vk(1.51, 0.108, 0.092, 0.096), vk(1.565, 0.07, 0.07),
                vk(1.59, 0.03, 0.03)], "fur", sides=18)
    ruff_in = Part("ruff_in", w_ruff, line=0.3, paint=lambda co: 0.25)
    under.into(ruff_in)
    for k, (z, rx, ry, ln, cnt, rad, mat, tip, slope) in enumerate(tiers):
        ruff = Part("ruff_%d" % k, w_ruff, line=0.38, ao=0.75, vary=0.6, paint=lambda co, z=z: 0.20 * smooth(z - 0.02, z + 0.03, co.z))
        for i in range(cnt):
            a = 2 * pi * (i + 0.5 * (k % 2)) / cnt
            out = V(cos(a), sin(a), 0)
            wob = sin(i * 12.9898 + k * 4.1) * 0.5
            b = V(rx * cos(a), -0.006 + ry * sin(a), z + 0.008 * wob)
            # longer at the breast and between the shoulders
            long = 1.0 + 0.22 * abs(sin(a)) ** 3 + 0.10 * wob
            d = (out + V(0, 0, slope) + V(-sin(a), cos(a), 0) * 0.16 * wob)
            tuft(ruff, b, d, ln * long, rad, mat, tip, droop=V(0, 0, -0.022 + 0.02 * (k == 4)), ref=out)

    # ======================================================== HEAD
    H.group("head")
    sc = (HEAD, HEAD_SCALE)
    HC = V(0, 0.012, 1.668)
    ha, hb, hc = 0.098, 0.112, 0.122
    hood = Clay(voxel=0.009, smooth_iters=4, tris=1500)
    keys = [vk(1.53, 0.046, 0.046), vk(1.565, 0.05, 0.05)]
    for dz in (-0.1, -0.066, -0.02, 0.04, 0.088, 0.112, 0.1215):
        s = sqrt(max(1 - (dz / hc) ** 2, 0.0004))
        keys.append(vk(HC.z + dz, ha * s * 1.05, hb * s, hb * s * 1.10, y=HC.y))
    hood.loft(keys, "plum", sides=18, steps=3)
    head_p = Part("head", "head", line=0.6, scale=sc, paint=lambda co: 0.28 * smooth(1.70, 1.58, co.z))
    hood.into(head_p)

    # what the player looks at all day: a gold moon and a fall of scales on the back of the hood
    HS = Surf(hood, centre=V(0, HC.y, 0))
    bk = Part("hood_back", "head", line=0.28, scale=sc)

    def on_back(x, z, h):
        return HS.hit(-pi / 2 + x / 0.105, HC.z + z, h)
    pts = [(0.046 * cos(a), 0.046 * sin(a)) for a in [radians(158 + 224 * k / 14.0) for k in range(15)]]
    pts += [(0.041 * cos(a), 0.018 + 0.033 * sin(a)) for a in [radians(2 - 184 * k / 12.0) for k in range(13)]]
    plate(bk, [(x, z + 0.006) for x, z in pts], on_back, 0.007, "gold", cuts=0)
    stud(bk, on_back(0, 0.030, 0.002), 0.0135, "lamp", fwd=V(0, -1, 0.1), h=0.009)
    for row, (z, nn) in enumerate(((-0.058, 5), (-0.082, 4))):
        for k in range(nn):
            x = (k - (nn - 1) / 2.0) * 0.034
            p = [(x - 0.016, z + 0.014), (x - 0.013, z - 0.010), (x, z - 0.024), (x + 0.013, z - 0.010), (x + 0.016, z + 0.014)]
            plate(bk, p, on_back, 0.005, "lilac" if row == 0 else "cream", cuts=0)

    def face_y(x, z, off):
        arg = 1 - (x / (ha + off)) ** 2 - (z / (hc + off)) ** 2
        y = (hb + off) * sqrt(max(arg, 0.10))
        y += 0.026 * exp(-(x / 0.026) ** 2) * exp(-((z + 0.026) / 0.050) ** 2)          # the mask swells toward the beak
        y -= 0.010 * exp(-((abs(x) - 0.047) / 0.024) ** 2) * exp(-((z - 0.020) / 0.028) ** 2)       # dished round the eyes, like an owl
        y += 0.010 * exp(-((z - 0.066) / 0.014) ** 2)
        return y

    def on_face(off):
        return lambda x, z, h: V(HC.x + x, HC.y + face_y(x, z, off) + h, HC.z + z)
    mask_p = Part("mask", "head", line=0.5, hard=0.002, scale=sc, sharp=55.0)

    def heart(u):
        """Outline of a heart-shaped owl face: angle 0..1 from the chin round to the chin."""
        a = -pi / 2 + 2 * pi * u
        x = 0.097 * cos(a)
        z = -0.004 + 0.098 * sin(a)
        z -= 0.024 * exp(-(x / 0.022) ** 2) * (1 if z > 0 else 0)          # the dip over the beak
        z -= 0.024 * exp(-(x / 0.040) ** 2) * (1 if z < 0 else 0)          # and the pointed chin
        x *= 1.0 - 0.22 * smooth(-0.02, -0.10, z)
        return x, z

    def mask_fn(u, v):
        x, z = heart(u)
        v = 0.10 + 0.90 * v                 # (never all in one point: a sheet without width has no normal there)
        return on_face(0.010)(x * v, -0.010 + (z + 0.010) * v, 0.0)
    sheet(mask_p, mask_fn, 32, 7, "cream", "plum_dk", "gold", 0.014, HC, closed_u=True,
          mat_fn=lambda u, v: "lilac" if v > 0.86 else None)
    marks = Part("face_marks", "head", line=0.0, ao=0.2, scale=sc)
    for sx in (1, -1):
        for k in range(3):                 # powder marks on the cheek, like little scales
            x0, z0 = 0.040 + 0.016 * k, -0.046 + 0.010 * k
            p = [(x0, z0 + 0.008), (x0 + 0.010, z0 + 0.002), (x0 + 0.004, z0 - 0.016), (x0 - 0.006, z0 - 0.004)]
            plate(marks, [(sx * x, z) for x, z in (p[::-1] if sx > 0 else p)], on_face(0.0105), 0.003, "lilac", cuts=0)
    p = [(0.0, 0.088), (0.012, 0.072), (0.0, 0.050), (-0.012, 0.072)]           # a moon on the brow
    plate(marks, p[::-1], on_face(0.0105), 0.004, "gold", cuts=0)
    for sx, tag in ((1, "R"), (-1, "L")):
        c = on_face(0.008)(sx * 0.046, 0.020, 0.0)
        n_ = V(sx * 0.34, 1, 0.04).normalized()
        rim = Part("eye_rim_" + tag, "head", line=0.3, scale=sc)
        stud(rim, c, 0.041, "plum_dk", fwd=n_, h=0.014)
        S.torus(rim, c + n_ * 0.006, 0.0375, 0.0048, "gold", normal=n_, sides=22, sec=6)
        ep = Part("face_eye_" + tag, "eye_" + tag, line=0.0, ao=0.1, scale=sc)
        stud(ep, c + n_ * 0.010, 0.033, "hollow", fwd=n_, h=0.016)            # a great dark night eye with a lamp in it
        up = V(0, 0, 1)
        side = V(1, 0, 0)
        stud(ep, c + n_ * 0.0235 + up * 0.010 + side * 0.009, 0.0095, "lamp", fwd=n_, h=0.004)
        stud(ep, c + n_ * 0.0235 - up * 0.013 - side * 0.008, 0.0048, "lamp", fwd=n_, h=0.003)
        bp = Part("face_brow_" + tag, "brow_" + tag, line=0.32, scale=sc)
        for k in range(4):                # brows: four short hairs of fur
            x = 0.020 + 0.020 * k
            b = on_face(0.016)(sx * x, 0.066 + 0.006 * k, 0.0)
            tuft(bp, b, V(sx * 0.75, 0.35, 0.55 - 0.05 * k), 0.046 + 0.004 * k, 0.0115, "fur", None, droop=V(0, 0, -0.004), flat=0.7, ref=V(0, 1, 0))
    beak = Part("beak", "head", line=0.45, scale=sc, sharp=60.0)
    B0 = on_face(0.0)(0.0, -0.026, 0.0)
    Loft([(B0 + V(0, -0.02, 0.006), 0.029, 0.028), (B0 + V(0, 0.018, 0.002), 0.027, 0.026), (B0 + V(0, 0.058, -0.014), 0.018, 0.019),
          (B0 + V(0, 0.092, -0.044), 0.0105, 0.011), (B0 + V(0, 0.103, -0.074), 0.0065, 0.007), (B0 + V(0, 0.100, -0.096), 0.0012, 0.0012)],
         ref=V(0, 0, 1)).build(beak, "gold", sides=10, steps=3)
    jaw = Part("beak_lower", "jaw", line=0.4, scale=sc, sharp=60.0)
    Loft([(B0 + V(0, -0.015, -0.018), 0.021, 0.011), (B0 + V(0, 0.022, -0.020), 0.019, 0.011), (B0 + V(0, 0.055, -0.036), 0.012, 0.008),
          (B0 + V(0, 0.080, -0.058), 0.002, 0.002)], ref=V(0, 0, 1)).build(jaw, "gold", sides=8, steps=3)

    # the crest: three locks of fur over the crown, on the hero's two crest joints
    c1 = J["crest_1"]
    cr = Part("crest", lambda co: {"crest_0": smooth(c1.y - 0.05, c1.y + 0.03, co.y), "crest_1": 1 - smooth(c1.y - 0.05, c1.y + 0.03, co.y)},
              line=0.45, ao=0.6, scale=sc)
    for k, (x, ln) in enumerate(((0.0, 0.20), (0.030, 0.16), (-0.030, 0.16), (0.016, 0.13), (-0.016, 0.13))):
        b = V(x, 0.050 - 0.02 * (k > 0) - 0.05 * (k > 2), 1.782 - 0.5 * abs(x))
        tuft(cr, b, V(x * 6, -0.95, 0.62 + 0.35 * (k > 2)), ln, 0.026, "fur", "lilac", droop=V(0, 0, -0.03), flat=0.7, ref=V(0, 0, 1))
    # cheek fur on the winglet joints: it lies back in the wind
    for sx, tag in ((1, "R"), (-1, "L")):
        wp = Part("cheek_" + tag, "winglet_" + tag, line=0.42, ao=0.6, scale=sc)
        r = J["winglet_" + tag]
        r = HEAD + (r - HEAD) / 1.0
        for k, (dz, ln) in enumerate(((0.045, 0.085), (0.010, 0.105), (-0.028, 0.110), (-0.062, 0.095))):
            tuft(wp, V(sx * (0.088 - 0.010 * (k == 3)), 0.030 - 0.004 * k, 1.662 + dz), V(sx * 0.62, -0.72, 0.18 - 0.20 * k), ln, 0.025,
                 "fur" if k % 2 else "lilac", None, droop=V(0, 0, -0.012), flat=0.55, ref=V(sx, 0, 0))

    # the antennae: two tall combs, springing on the side crest joints
    for sx, tag in ((1, "R"), (-1, "L")):
        an = Part("antenna_" + tag, "crest_" + tag, line=0.16, ao=0.1, scale=sc)
        r = J["crest_" + tag]
        r = HEAD + (r - HEAD) / 1.0
        b = V(sx * 0.038, 0.062, 1.768)
        pts = [b + V(0, -0.01, -0.02), b + V(sx * 0.018, 0.010, 0.060), b + V(sx * 0.060, 0.010, 0.142), b + V(sx * 0.122, -0.010, 0.218),
               b + V(sx * 0.196, -0.046, 0.266), b + V(sx * 0.262, -0.090, 0.272)]
        stem = Loft([(p, q, q) for p, q in zip(pts, (0.0120, 0.0110, 0.0098, 0.0085, 0.0066, 0.0030))], ref=V(0, 1, 0))
        stem.build(an, "plum_dk", sides=6, steps=3)
        teeth = 15                           # solid combs with a saw edge: single hairs turn to ink from a few metres away
        for sd in (1, -1):
            def comb(u, v, sd=sd):
                i = int(u * teeth * 2 + 0.5)
                t = 0.95 + 3.95 * u
                c = stem.frame(t)[0]
                tan = (stem.frame(min(t + 0.05, 4.99))[0] - stem.frame(t - 0.05)[0]).normalized()
                ac = tan.cross(V(0, 1, 0)).normalized()
                L = (0.098 * sin(pi * min((u * 14 + 1.8) / 16.0, 1.0)) ** 0.75 + 0.008) * (1.0 if i % 2 else 0.66)
                return c + (ac * sd + tan * 0.70 + V(0, -0.14 * v, 0)) * L * v
            sheet(an, comb, teeth * 2, 2, "gold", "gold", "lamp", 0.008, b + V(sx * 0.1, 0.3, 0.2),
                  mat_fn=lambda u, v: "lamp" if (int(u * teeth * 2) % 4 < 2 or v > 0.6) else "gold")
        stud(head_p, b + V(0, -0.006, -0.012), 0.021, "gold", fwd=V(sx * 0.3, 0.3, 1), h=0.012)

    # ======================================================== ARMS: velvet, a fur cuff, a scaled bell
    H.group("arms")
    for sx, tag in ((1, "R"), (-1, "L")):
        SH, EL, WR = J["upper_arm_" + tag], J["forearm_" + tag], J["hand_" + tag]
        X = EL.x
        w_arm = H.w_z([("forearm_" + tag, 0), ("upper_arm_" + tag, EL.z)], soft=0.05)
        arm = Clay(voxel=0.009, smooth_iters=5, tris=1500)
        arm.loft([vk(1.50, 0.02, 0.02, x=SH.x), vk(1.475, 0.056, 0.058, x=SH.x), vk(1.43, 0.068, 0.072, x=SH.x + sx * 0.004),
                  vk(1.34, 0.060, 0.064, x=SH.x + sx * 0.008), vk(1.24, 0.047, 0.051, x=X), vk(1.145, 0.043, 0.046, x=X),
                  vk(1.08, 0.045, 0.048, x=X), vk(0.98, 0.039, 0.040, x=X), vk(0.895, 0.031, 0.033, x=X),
                  vk(0.87, 0.02, 0.02, x=X)], "plum", sides=14, steps=3)
        arm_p = Part("arm_" + tag, w_arm, line=0.55, paint=lambda co: 0.30 * exp(-((co.z - 1.145) / 0.03) ** 2) * smooth(-0.02, 0.03, co.y)
                     + 0.18 * exp(-((co.z - 1.30) / 0.02) ** 2))
        arm.into(arm_p, lambda c: "plum_dk" if c.z < 1.06 else None)
        # shoulder: a small pad of scales under the ruff
        pad = Part("pad_" + tag, "upper_arm_" + tag, line=0.45)

        def pad_fn(u, v, sx=sx, SH=SH):
            a = radians(-118 + 236 * u)
            lob = abs(cos(pi * 5 * u)) ** 0.6
            z = lerp(1.495, 1.335 + 0.024 * (1 - lob), v)
            r = lerp(0.030, 0.090, v ** 0.55)
            return V(SH.x + sx * (0.006 + r * cos(a)), r * 1.06 * sin(a), z)
        sheet(pad, pad_fn, 20, 5, "lilac", "plum_dk", "cream", 0.011, V(SH.x, 0, 1.38), mat_fn=lambda u, v: "cream" if v > 0.84 else None)
        # two gold threads above the elbow
        AL = Loft([vk(1.27, 0.0515, 0.0555, x=X), vk(1.20, 0.0455, 0.0490, x=X)])
        for z in (1.245, 1.222):
            H.loft_band(arm_p, AL, z - 0.006, z + 0.006, "gold", th=0.006, sides=14, off=0.0)

        # the bell of the sleeve: a small folded wing round the forearm
        def sleeve_fn(u, v, X=X, sx=sx):
            a = 2 * pi * u
            lob = abs(cos(a * 3.5 + 0.3)) ** 0.7
            r = lerp(0.040, 0.098, v ** 1.25)
            back = 0.5 - 0.5 * sin(a)
            z = lerp(1.190, 1.010 - 0.055 * back, v) + 0.030 * v * (1 - lob)
            return V(X + r * cos(a), r * 1.08 * sin(a) - 0.018 * v, z)

        def sleeve_w(co, tag=tag):
            hem = 0.85 * smooth(1.13, 1.04, co.z)
            return {"forearm_" + tag: 1 - hem, "sleeve_" + tag: hem}
        sl = Part("sleeve_" + tag, sleeve_w, line=0.55, ao=0.6, paint=H.paint_folds(7, 0.22, ztop=1.18, zbot=1.00, centre=V(X, 0, 0), phase=0.7))
        sheet(sl, sleeve_fn, 28, 7, "plum", "lilac", "gold", 0.011, V(X, 0, 1.10), closed_u=True,
              mat_fn=lambda u, v: "cream" if v > 0.86 else ("lilac" if v > 0.64 else None))
        H.loft_band(arm_p, Loft([vk(1.20, 0.044, 0.047, x=X), vk(1.16, 0.0435, 0.0465, x=X)]), 1.172, 1.192, "gold", th=0.007, sides=14, off=0.002)
        # a fur bracelet at the wrist
        fb = Part("fur_cuff_" + tag, "forearm_" + tag, line=0.35, ao=0.7)
        for k in range(13):
            a = 2 * pi * k / 13
            o = V(cos(a), sin(a), 0)
            tuft(fb, V(X, 0, 0.925) + o * 0.032, o + V(0, 0, -0.75 if k % 2 else -0.35), 0.046, 0.0145, "fur", None, droop=V(0, 0, -0.006), flat=0.6, ref=o, sides=5)
        H.hand2(tag, WR, sx, "plum_dk", "plum_dk", scale=HAND_SCALE, curl=0.1, thick=0.9, line=0.4, length=1.1)

    # ======================================================== LEGS
    H.group("legs")
    for sx, tag in ((1, "R"), (-1, "L")):
        KN, TO = J["shin_" + tag], J["toe_" + tag]
        X = KN.x
        w_leg = H.w_z([("shin_" + tag, 0), ("thigh_" + tag, KN.z)], soft=0.06)
        leg = Clay(voxel=0.01, smooth_iters=5, tris=2200)
        leg.loft([vk(1.03, 0.03, 0.03, x=X), vk(0.995, 0.076, 0.084, x=X), vk(0.92, 0.098, 0.104, 0.108, x=X + sx * 0.006),
                  vk(0.78, 0.086, 0.094, 0.092, x=X + sx * 0.006), vk(0.62, 0.066, 0.073, x=X), vk(0.515, 0.055, 0.060, 0.057, x=X),
                  vk(0.44, 0.052, 0.054, 0.060, x=X), vk(0.36, 0.053, 0.050, 0.066, x=X), vk(0.26, 0.045, 0.044, 0.053, x=X),
                  vk(0.16, 0.035, 0.037, 0.038, x=X), vk(0.11, 0.034, 0.036, x=X), vk(0.08, 0.02, 0.02, x=X)], "plum_dk", sides=16, steps=4)
        leg_p = Part("leg_" + tag, w_leg, line=0.6, paint=lambda co, X=X, sx=sx: 0.25 * exp(-((co.z - 0.515) / 0.035) ** 2) * smooth(0.02, -0.03, co.y)
                     + 0.25 * smooth(0.02, -0.05, (co.x - X) * sx) * smooth(0.5, 0.9, co.z))
        leg.into(leg_p)
        LS = Surf(leg, centre=V(X, 0, 0))
        # stockings banded like the body, and a line of dust spots down the outside of the thigh
        shin = Part("bands_" + tag, w_leg, line=0.35)
        for z, w, m in ((0.395, 0.052, "lilac"), (0.322, 0.046, "cream"), (0.250, 0.042, "lilac"), (0.184, 0.036, "cream")):
            H.surf_band(shin, LS, z, w, m, th=0.010, sides=20, off=0.000, bevel=0.45)
        sp = Part("spots_" + tag, w_leg, line=0.0, ao=0.3)
        out = 0.0 if sx > 0 else pi
        for k in range(5):
            z = 0.86 - 0.070 * k
            q = LS.hit(out, z, 0.002)
            gem(sp, q, 0.017 - 0.002 * k, 0.005, 0.026 - 0.003 * k, "gold" if k % 2 == 0 else "lilac", fwd=V(sx, 0, 0))
        knee = Part("knee_fur_" + tag, "shin_" + tag, line=0.36, ao=0.7)
        for row, (z, rr, ln, cnt) in enumerate(((0.432, 0.052, 0.070, 15), (0.462, 0.050, 0.060, 13))):
            for k in range(cnt):
                a = 2 * pi * (k + 0.5 * row) / cnt
                o = V(cos(a), sin(a), 0)
                tuft(knee, V(X, -0.003, z) + o * rr, o + V(0, 0, -0.85 if row == 0 else -0.25), ln, 0.019, "fur", "lilac" if row == 0 else None,
                     droop=V(0, 0, -0.010), flat=0.6, ref=o, sides=5)
        ft = Clay(voxel=0.0075, smooth_iters=4, tris=1200)
        ft.loft([(V(X, -0.075, 0.06), 0.012, 0.012), (V(X, -0.06, 0.066), 0.036, 0.046), (V(X, -0.005, 0.082), 0.044, 0.07, 0.066),
                 (V(X, 0.06, 0.06), 0.046, 0.044, 0.044), (V(X, 0.12, 0.04), 0.046, 0.032, 0.03), (V(X, 0.18, 0.034), 0.034, 0.026, 0.024),
                 (V(X, 0.225, 0.040), 0.016, 0.016), (V(X, 0.248, 0.060), 0.003, 0.003)], "plum", sides=14, steps=3, ref=V(0, 0, 1))
        ft_p = Part("foot_" + tag, lambda co, tag=tag, ty=TO.y: {"foot_" + tag: 1 - smooth(ty - 0.03, ty + 0.03, co.y),
                                                                "toe_" + tag: smooth(ty - 0.03, ty + 0.03, co.y)}, line=0.6)
        ft.into(ft_p, lambda c: "gold" if c.y > 0.195 else None)
        ank = Part("ankle_" + tag, "shin_" + tag, line=0.35)
        S.torus(ank, V(X, 0, 0.128), 0.041, 0.008, "gold", normal=V(0, 0, 1), sides=18, sec=6)
        aw = Part("ankle_wing_" + tag, "foot_" + tag, line=0.45, ao=0.5)           # a pair of tiny wings at the heel
        for dz, ln, m in ((0.045, 0.135, "lilac"), (-0.004, 0.105, "cream")):
            r0 = V(X + sx * 0.040, -0.022, 0.098)
            d = V(sx * 0.16, -ln, dz + 0.02)

            def wl(u, v, r0=r0, d=d):
                w = 0.036 * sin(pi * min(v * 0.92 + 0.10, 1.0)) ** 0.7
                return r0 + d * v + V(0, 0, (2 * u - 1) * w) + V(sx * 0.014 * sin(pi * v), 0, 0)
            sheet(aw, wl, 4, 6, m, m, "gold", 0.007, V(X, -0.05, 0.1))

    # ======================================================== CLOTH
    H.group("cloth")
    # front: a wing-shaped tabard, and the lamp on its chain. Both swing on the hero's flap joints.
    f0, f1 = J["flap_0"], J["flap_1"]
    w_flap = lambda co: {"flap_0": 1 - smooth(f1.z + 0.06, f1.z - 0.06, co.z), "flap_1": smooth(f1.z + 0.06, f1.z - 0.06, co.z)}

    def flap_fn(u, v):
        w = 0.030 + 0.052 * sin(pi * min(0.25 + v * 0.72, 1.0)) ** 1.2
        x = (2 * u - 1) * w
        z = lerp(0.990, 0.745, v) + 0.030 * v * abs(2 * u - 1)
        return V(f0.x * v + x, 0.112 + 0.030 * v ** 0.8 - 0.9 * x * x, z)
    fp = Part("tabard", w_flap, line=0.5, ao=0.5)
    sheet(fp, flap_fn, 8, 9, "lilac", "plum_dk", "gold", 0.012, V(0, 0, 0.85), mat_fn=lambda u, v: "plum" if abs(2 * u - 1) < 0.34 else None)
    LP = flap_fn(0.5, 1.0) + V(0, 0.016, -0.004)
    chain = Part("lamp_chain", w_flap, line=0.2)
    for k in range(4):
        S.torus(chain, LP + V(0, 0, -0.010 - 0.016 * k), 0.0085, 0.0028, "gold", normal=V(1, 0, 0) if k % 2 else V(0, 1, 0), sides=10, sec=5, squash=1.1)
    lamp = Part("lamp", "flap_1", line=0.4)
    T = LP + V(0, 0, -0.072)
    S.lathe(lamp, [(0.0, 0.006), (0.25, 0.012), (0.55, 0.034), (0.85, 0.040), (1.0, 0.038)], "gold", T, T + V(0, 0, -0.030), sides=14)
    glass = Part("lamp_glass", "flap_1", line=0.0, ao=0.0)
    S.lathe(glass, [(0.0, 0.026), (0.25, 0.036), (0.55, 0.038), (0.85, 0.030), (1.0, 0.020)], "lamp", T + V(0, 0, -0.030), T + V(0, 0, -0.088), sides=14)
    for k in range(6):
        a = 2 * pi * k / 6
        o = V(cos(a), sin(a), 0)
        tube(lamp, [T + o * r + V(0, 0, z) for r, z in ((0.034, -0.028), (0.0405, -0.048), (0.040, -0.064), (0.026, -0.088))], [0.0036] * 4, "gold", sides=5, steps=2)
    S.lathe(lamp, [(0.0, 0.030), (0.4, 0.030), (0.7, 0.014), (1.0, 0.003)], "gold", T + V(0, 0, -0.086), T + V(0, 0, -0.112), sides=14)

    # behind: two luna-moth streamers on the coat-tail chains, narrow, twisting, with a broad painted end
    for sx, tag in ((1, "R"), (-1, "L")):
        p0, p1 = J["c_tail_%s_0" % tag], J["c_tail_%s_6" % tag]
        d = (p1 - p0).normalized()
        L = (p1 - p0).length * 7.0 / 6.0 + 0.08
        side = (V(1, 0, 0) - d * d.x).normalized()
        nrm = d.cross(side).normalized()

        def tail_fn(u, v, p0=p0, d=d, side=side, L=L, sx=sx, nrm=nrm):
            w = 0.060 - 0.032 * smooth(0.0, 0.55, v) + 0.048 * exp(-((v - 0.86) / 0.105) ** 2)
            w *= sqrt(max(1 - max(0.0, (v - 0.86) / 0.14) ** 2, 0.0004))
            x = (2 * u - 1) * w
            return p0 + V(0, 0, -0.03) + d * (L * v) + side * (x + sx * 0.02 * v) + nrm * (2.0 * x * x + 0.010 * sin(v * 9.0 + sx))
        names = ["c_tail_%s_%d" % (tag, i) for i in range(7)]
        tp = Part("tail_" + tag, H.w_chain(names, [i / 7.0 for i in range(1, 7)], lambda co, p0=p0, d=d, L=L: H.clamp01((co - p0).dot(d) / L), soft=0.05),
                  line=0.55, ao=0.45)
        sheet(tp, tail_fn, 6, 26, "lilac", "plum", "gold", 0.011, V(0, 0.3, 0.8),
              mat_fn=lambda u, v: "plum" if (abs(2 * u - 1) < 0.30 and v < 0.66) else ("cream" if 0.70 < v < 0.745 else None))
        q = tail_fn(0.5, 0.86)
        out = nrm if nrm.y < 0 else -nrm
        for off in (out,):
            stud(tp, q + off * 0.008, 0.034, "gold", fwd=off, h=0.006)
            stud(tp, q + off * 0.013, 0.019, "hollow", fwd=off, h=0.006)

    # the scarf: raw silk, wound once under the fur, then one long streamer ending in an eye spot
    s0, s13 = J["c_scarf_0"], J["c_scarf_13"]
    d = (s13 - s0).normalized()
    L = (s13 - s0).length * 14.0 / 13.0

    def scarf_fn(u, v):
        w = 0.070 - 0.022 * smooth(0.05, 0.6, v) + 0.045 * exp(-((v - 0.90) / 0.07) ** 2)
        w *= sqrt(max(1 - max(0.0, (v - 0.90) / 0.10) ** 2, 0.0004))
        return s0 + d * (L * v) + V((2 * u - 1) * w, 0, 0)
    names = ["c_scarf_%d" % i for i in range(14)]
    sp = Part("scarf", H.w_chain(names, [i / 14.0 for i in range(1, 14)], lambda co: H.clamp01((co - s0).dot(d) / L), soft=0.03), line=0.5, ao=0.3)
    sheet(sp, scarf_fn, 6, 48, "cream", "cream", "gold", 0.011, s0 + V(0, 0, -1),
          mat_fn=lambda u, v: ("plum" if v > 0.815 else ("lilac" if (0.70 < v < 0.80 or 0.60 < v < 0.64) else ("gold" if 0.80 < v else None)))
          if v > 0.55 else None)
    q = scarf_fn(0.5, 0.905)
    nn = d.cross(V(1, 0, 0)).normalized()
    for sgn in (1, -1):
        o = nn * sgn
        base = q + (o * 0.004 if o.z > 0 else o * 0.014)
        stud(sp, base, 0.046, "gold", fwd=o, h=0.006)
        stud(sp, base + o * 0.004, 0.030, "lamp", fwd=o, h=0.006)
        stud(sp, base + o * 0.008, 0.017, "hollow", fwd=o, h=0.006)

    # ======================================================== THE WINGS
    TH = 0.010
    FORE = [(0.0, 0.035), (0.13, 0.150), (0.30, 0.255), (0.48, 0.318), (0.64, 0.322), (0.735, 0.270), (0.705, 0.175), (0.675, 0.080), (0.650, -0.020),
            (0.575, -0.105), (0.440, -0.130), (0.270, -0.115), (0.120, -0.075), (0.0, -0.035)]
    HIND = [(0.0, 0.030), (0.12, 0.085), (0.28, 0.110), (0.43, 0.075), (0.525, -0.020), (0.530, -0.140), (0.470, -0.245), (0.395, -0.320), (0.345, -0.430),
            (0.285, -0.500), (0.245, -0.420), (0.215, -0.320), (0.130, -0.225), (0.045, -0.110)]
    FB = [(0.34, "plum_dk"), (0.66, "lamp"), (0.82, "plum_dk"), (1.0, "gold"), (1.16, "cream"), (1.44, "lilac"), (1.52, "cream"), (1.90, "plum"), (2.0, "lilac")]
    HB = [(0.30, "plum_dk"), (0.72, "lamp"), (0.86, "gold"), (1.0, "plum_dk"), (1.14, "cream"), (1.62, "lilac"), (1.70, "cream"), (1.90, "plum"), (2.0, "gold")]
    for sx, tag in ((1, "R"), (-1, "L")):
        for nm, pv, outl, eye, er, bands, cam, ends, edge, lobes in (
                ("wing_F", V(sx * 0.050, -0.140, 1.420), FORE, (0.430, 0.105), 0.078, FB, 0.055, (0.17, 0.27, 0.36, 0.47, 0.565, 0.645, 0.735, 0.83), (0.38, 0.70), 7),
                ("wing_H", V(sx * 0.045, -0.118, 1.300), HIND, (0.335, -0.085), 0.088, HB, 0.045, (0.13, 0.22, 0.30, 0.385, 0.455, 0.53, 0.71, 0.82), (0.24, 0.56), 7)):
            S.piece(nm + tag, "chest", pv)
            w_ = Part(nm + tag, "chest", line=0.6, ao=0.25)
            span = max(sqrt(x * x + z * z) for x, z in outl)
            at, world, loop, C = wing(w_, pv, sx, outl, eye, er, bands, camber=cam, th=TH, lobes=lobes, edge=edge)

            class At:
                pass
            a_ = At()
            a_.camber = lambda p, rr, cam=cam, span=span: -cam * sin(pi * min(p.length / span * 1.05, 1.0)) - 0.5 * cam * (p.z / span) ** 2
            vn = Part(nm + tag + "_veins", "chest", line=0.0, ao=0.2)
            veins(vn, a_, world, loop, C, ends, (0.01, 0.0), 0.0052, "plum_dk", er, TH)
            # the strong front edge of the forewing
            if nm == "wing_F":
                n = len(loop)
                pts = [world(V(loop[i].x, a_.camber(loop[i], 0), loop[i].z)) for i in range(0, int(n * 0.385), 2)]
                tube(vn, pts, [0.016 - 0.011 * k / (len(pts) - 1) for k in range(len(pts))], "plum_dk", sides=6, steps=1)
            # fur at the root
            for k in range(5):
                dd = V(sx * 1.0, -0.25, 0.55 - 0.32 * k)
                tuft(vn, pv + V(sx * 0.010, -0.012, 0.030 - 0.016 * k), dd, 0.095 - 0.006 * abs(k - 2), 0.020, "cream", None, flat=0.6, ref=V(0, 1, 0))

    # The wings move, so their shadow cannot be in the still shadow model: it is made without them, and the
    # rig script lets the wings cast their own.
    wings = [p for p in Part.all if "wing_" in p.name and p.group.startswith("Rig_")]
    make = H.finish

    def finish(name, out):
        r = make(name, out)
        sh = bpy.data.objects[name + "_Shadow"]
        bm = bmesh.new()
        bm.from_mesh(sh.data)
        # (every wing lies behind this plane and away from the spine, where nothing else of her is except the scarf and tails)
        lay = bm.verts.layers.deform.active
        idx = sh.vertex_groups["chest"].index
        dead = [v for v in bm.verts if v[lay].get(idx, 0.0) > 0.95 and v.co.y < -0.105 and (abs(v.co.x) > 0.17 or v.co.y < -0.13)]
        bmesh.ops.delete(bm, geom=dead, context='VERTS')
        bm.to_mesh(sh.data)
        now = sum(len(f.verts) - 2 for f in bm.faces)
        bm.free()
        dm = sh.modifiers.new("dec", 'DECIMATE')
        dm.ratio = min(1.0, 2600.0 / now)
        others = [md for md in sh.modifiers if md.type == 'ARMATURE']
        arm = others[0].object if others else None
        for md in others:
            sh.modifiers.remove(md)
        bpy.context.view_layer.update()
        H._apply_keep_groups(sh)
        sh.data.name = name + "_Shadow"
        if arm:
            sh.modifiers.new("Armature", 'ARMATURE').object = arm
        print("SHADOW without the wings: %d tris" % sum(len(p.vertices) - 2 for p in sh.data.polygons))
        return r
    H.finish = finish
    return S.finish("moth_hour")


if __name__ == "__main__":
    build()

# Builds the parts of Sael's legendary skin "Last Light" -> assets/skins/last_light/last_light.glb
# and the loose props of its effects (sea rock, anchor) -> assets/skins/last_light/props.glb
#
#   blender.exe --background --python tools/skin_last_light_build.py -- [preview_dir] [--noexport]
#
# The keeper of a drowned lighthouse. The head is the lantern room itself: red roof, brass gallery,
# the lens turning behind the bars, and the calm mask looking out of it. Under it a wide oilskin
# cape and coat with a hem the sea has got into, kelp for sashes, rope for a belt, and the anchor
# he swings by slung across the back. Loose pieces for scripts/skins/water/last_light/rig.gd:
# lamp (turns to the aim), vane (wind), anchor (thrown on a swing), float (hangs from the belt).
# Keeps of Sael: covered head, calm oval mask with eyes that open, drop-shaped robe, wide sleeves
# with long tails, sashes.
#
# The water skeleton faces the other way from the rest (front = -y here): everything is modelled
# facing +y like the other heroes and turned round at the end (H.turn_around).
import bpy, bmesh, os, random, sys
from math import sin, cos, pi, radians, sqrt, exp, atan2
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import skin_lib as S
import hero_lib as H
from hero_lib import V, vk, smooth, lerp, Loft, Clay, Surf, Part, Rig, sheet, tube, gem, stud, plate

PAL = {
    "oilskin": "#f2b122",
    "oilskin_dk": "#b06a14",    # seams, straps, the wet edge above the hem
    "sea_dark": "#15333d",      # under-layers, stripes, painted marks
    "sea_teal": "#23868a",      # hems and linings
    "kelp": "#2f9163",
    "roof_red": "#d23a2b",
    "brass": "#cf9430",
    "iron": "#46556a",
    "rope": "#dcc79c",
    "mask_pearl": "#f2f1e4",    # the mask, whitewash, barnacles
    "lamp": "#fff0a4",
    "skin_drowned": "#cfe6dc",
}
HEAD_SCALE, HAND_SCALE = 1.16, 1.25      # as on the hero: the eye and finger bones sit there
RND = random.Random(5)


def w_torso():
    return H.w_z([("pelvis", 0), ("torso", 1.08)], soft=[0, 0.07])


def rope(part, pts, r, mat="rope", steps=3, turns=9.0, sides=4):
    """Two strands laid round each other along a path."""
    n = len(pts)
    m = (n - 1) * steps
    dense = [H.catmull(pts, k / float(steps)) for k in range(m + 1)]
    L = [0.0]
    for a, b in zip(dense, dense[1:]):
        L.append(L[-1] + (b - a).length)
    for s in range(2):
        out = []
        for k, p in enumerate(dense):
            d = (dense[min(k + 1, m)] - dense[max(k - 1, 0)]).normalized()
            ref = V(0, 0, 1) if abs(d.z) < 0.9 else V(0, 1, 0)
            e1 = ref.cross(d).normalized()
            e2 = d.cross(e1)
            a = L[k] * turns / r * 0.10 + s * pi
            out.append(p + (e1 * cos(a) + e2 * sin(a)) * r * 0.52)
        tube(part, out, [r * 0.62] * len(out), mat, sides=sides, steps=1)


def barnacle(part, c, n, r):
    n = n.normalized()
    S.lathe(part, [(0.0, r), (0.55, r * 0.78), (1.0, r * 0.50), (1.0, r * 0.34), (0.6, r * 0.20)], "mask_pearl", c - n * r * 0.2, c + n * r * 0.95, sides=7)


def barnacles(part, spots):
    for c, n, r in spots:
        barnacle(part, c, n, r)


def link(part, c, d, side, ln, w, t, mat="iron", sides=12, sec=5):
    """One chain link: a long ring, `d` along it, flat across `side`."""
    d = d.normalized()
    side = (side - d * side.dot(d)).normalized()
    nrm = d.cross(side).normalized()
    bm = bmesh.new()
    rings = []
    for i in range(sides):
        a = 2 * pi * i / sides
        ca, sa = cos(a), sin(a)
        o = c + d * (ca * w * 0.5 + (1 if ca > 0 else -1) * (ln - w) * 0.5) + side * (sa * w * 0.5)
        out = (d * ca + side * sa).normalized()
        rings.append([bm.verts.new(o + (out * cos(2 * pi * k / sec) + nrm * sin(2 * pi * k / sec)) * t) for k in range(sec)])
    for i in range(sides):
        A, B = rings[i], rings[(i + 1) % sides]
        for k in range(sec):
            bm.faces.new((A[k], A[(k + 1) % sec], B[(k + 1) % sec], B[k])).material_index = H.mi(mat)
    part.merge(bm)


def chain(part, pts, nrm_of, ln=0.062, w=0.040, t=0.0075, steps=8):
    dense = [H.catmull(pts, k / float(steps)) for k in range((len(pts) - 1) * steps + 1)]
    L = [0.0]
    for a, b in zip(dense, dense[1:]):
        L.append(L[-1] + (b - a).length)
    pitch = ln - 2.6 * t
    n = int(L[-1] / pitch)
    k = 0
    for i in range(n + 1):
        s = min(i * pitch, L[-1] - 1e-5)
        while k < len(L) - 2 and L[k + 1] < s:
            k += 1
        f = (s - L[k]) / max(L[k + 1] - L[k], 1e-6)
        p = dense[k].lerp(dense[k + 1], f)
        d = (dense[k + 1] - dense[k]).normalized()
        nr = nrm_of(p)
        side = nr.cross(d) if i % 2 == 0 else nr + nr.cross(d) * 0.5
        link(part, p, d, side, ln, w, t, sides=10, sec=4)


def anchor_shape(part, top, k=1.0, lean=V(0, 0, -1), side=V(1, 0, 0), fwd=V(0, 1, 0), hang=True):
    """An admiralty anchor hanging from `top`, `lean` = the way the shank points."""
    lean = lean.normalized()
    side = (side - lean * side.dot(lean)).normalized()
    fwd = lean.cross(side).normalized()
    at = lambda x, y, z: top + side * x * k + fwd * y * k + lean * z * k
    S.torus(part, at(0, 0, 0.0), 0.040 * k, 0.0085 * k, "iron", normal=fwd, sides=16, sec=6)
    Loft([(at(0, 0, 0.030), 0.016 * k, 0.016 * k), (at(0, 0, 0.07), 0.020 * k, 0.020 * k), (at(0, 0, 0.30), 0.024 * k, 0.024 * k),
          (at(0, 0, 0.46), 0.030 * k, 0.030 * k), (at(0, 0, 0.50), 0.022 * k, 0.022 * k)], ref=side).build(part, "iron", sides=8, steps=2)
    # the stock: an oak bar with brass bands
    Loft([(at(-0.155, 0, 0.082), 0.012 * k, 0.012 * k), (at(-0.14, 0, 0.082), 0.019 * k, 0.019 * k), (at(0, 0, 0.082), 0.026 * k, 0.026 * k),
          (at(0.14, 0, 0.082), 0.019 * k, 0.019 * k), (at(0.155, 0, 0.082), 0.012 * k, 0.012 * k)], ref=fwd).build(part, "oilskin_dk", sides=8, steps=2)
    for x in (-0.11, -0.035, 0.035, 0.11):
        S.torus(part, at(x, 0, 0.082), (0.023 if abs(x) > 0.1 else 0.027) * k, 0.006 * k, "brass", normal=side, sides=12, sec=5)
    # arms and palms
    for sx in (1, -1):
        pts, rad = [], []
        for i in range(7):
            a = radians(90 - 78 * i / 6.0)
            pts.append(at(sx * 0.215 * cos(a), 0, 0.255 + 0.225 * sin(a)))
            rad.append(lerp(0.030, 0.013, i / 6.0) * k)
        Loft([(p, r, r) for p, r in zip(pts, rad)], ref=fwd).build(part, "iron", sides=8, steps=2)
        tip = at(sx * 0.222, 0, 0.255)
        d = (at(sx * 0.19, 0, 0.16) - at(sx * 0.215, 0, 0.30)).normalized()
        out = side * sx
        # the fluke: a spade with a ridge
        bm = bmesh.new()
        q = [tip + d * 0.085 * k - out * 0.012 * k, tip + d * 0.01 * k + fwd * 0.058 * k - out * 0.012 * k, tip - d * 0.055 * k + fwd * 0.038 * k - out * 0.018 * k,
             tip - d * 0.055 * k - fwd * 0.038 * k - out * 0.018 * k, tip + d * 0.01 * k - fwd * 0.058 * k - out * 0.012 * k]
        vs = [bm.verts.new(p) for p in q]
        c1 = bm.verts.new(tip - out * 0.034 * k)
        c2 = bm.verts.new(tip + out * 0.008 * k)
        for i in range(5):
            bm.faces.new((vs[i], vs[(i + 1) % 5], c1)).material_index = H.mi("iron")
            bm.faces.new((vs[(i + 1) % 5], vs[i], c2)).material_index = H.mi("iron")
        part.merge(bm)
    return at


def build():
    S.begin("water", PAL, "ll_")
    H.turn_around()                         # (nothing built yet: this turns the bones into the frame we model in)
    AT = {n: p.copy() for n, p in Rig.at.items()}
    J_HEAD = AT["head"]

    def chain_w(prefix, n, soft=0.06):
        names = ["c_%s_%d" % (prefix, i) for i in range(n)]
        p0, p1 = AT[names[0]], AT["c_%s_end" % prefix]
        d = (p1 - p0).normalized()
        L = (p1 - p0).length
        return H.w_chain(names, [i / float(n) for i in range(1, n)], lambda co: H.clamp01((co - p0).dot(d) / L), soft=soft), p0, d, L

    # ======================================================== TORSO: a buttoned oilskin
    H.group("torso")
    body = Clay(voxel=0.011, smooth_iters=6, tris=1900)
    body.loft([vk(0.82, 0.03, 0.03), vk(0.86, 0.118, 0.09, 0.104), vk(0.92, 0.142, 0.1, 0.12),
               vk(1.0, 0.130, 0.094, 0.104), vk(1.08, 0.112, 0.088, 0.086), vk(1.17, 0.120, 0.096, 0.088),
               vk(1.29, 0.145, 0.114, 0.098, y=0.004), vk(1.38, 0.160, 0.118, 0.102, y=0.005),
               vk(1.445, 0.156, 0.1, 0.096), vk(1.49, 0.104, 0.082, 0.086), vk(1.53, 0.06, 0.058, 0.060),
               vk(1.60, 0.05, 0.05, 0.05), vk(1.63, 0.03, 0.03)], "sea_dark", sides=20, steps=4)
    for sx in (1, -1):
        body.ball(V(sx * 0.165, 0.0, 1.44), 0.06, "sea_dark", squash=(1.0, 0.95, 0.9))
    body.into(Part("torso", w_torso(), line=0.55))
    TS = Surf(body)

    def coat_fn(u, v):
        z = lerp(1.0, 1.475, v)
        a = pi / 2 + radians(4) + (2 * pi - radians(8)) * u
        return TS.hit(a, z, 0.016 + 0.005 * sin(pi * v))
    coat = Part("coat", w_torso(), line=0.6, paint=H.paint_add(
        H.paint_folds(7, 0.22, ztop=1.42, zbot=0.98, phase=0.9), lambda co: 0.20 * smooth(1.18, 1.10, co.z)))
    sheet(coat, coat_fn, 30, 8, "oilskin", "sea_teal", "oilskin_dk", 0.014, V(0, 0, 1.3), relax=1)
    # the storm flap down the front, and its toggles on rope loops
    flap = Part("flap", w_torso(), line=0.45)
    sheet(flap, lambda u, v: TS.hit(pi / 2 + radians(lerp(-13, 17, u)), lerp(1.03, 1.44, v), 0.032), 6, 9, "oilskin", "oilskin_dk", "oilskin_dk", 0.012, V(0, 0, 1.25))
    tog = Part("toggles", w_torso(), line=0.3, ao=0.5)
    for z in (1.17, 1.245, 1.32):
        c = TS.hit(pi / 2 + radians(2), z, 0.044)
        tube(tog, [c - V(0.032, 0, 0.004), c - V(0.02, -0.004, 0.002), c + V(0.02, 0.004, 0.002), c + V(0.032, 0, 0.004)], [0.005, 0.011, 0.011, 0.005], "brass", sides=7, steps=2)
        rope(tog, [c + V(0.0, 0.006, 0.010), c + V(-0.03, 0.002, 0.012), TS.hit(pi / 2 + radians(26), z, 0.032)], 0.0065, steps=2)
    # the belt: three turns of rope, tied at the front
    belt = Part("rope_belt", w_torso(), line=0.12, ao=0.3)
    for k in range(3):
        pts = [TS.hit(i * 2 * pi / 18, 1.040 + 0.034 * k + 0.010 * sin(i * 2 * pi / 18 * 2 + k), 0.036 - 0.003 * k) for i in range(19)]
        rope(belt, pts, 0.0185, steps=2, turns=8.0)
    kn = TS.hit(pi / 2 - radians(20), 1.07, 0.052)
    S.torus(belt, kn, 0.030, 0.016, "rope", normal=V(0.3, 1, 0.2), sides=14, sec=7)
    belt.merge(H.ball_bm(kn, 0.024, "rope", sides=9))
    rope(belt, [kn, kn + V(0.02, 0.01, -0.06), kn + V(0.026, 0.0, -0.14)], 0.012, steps=3)
    # the anchor's chain worn across the chest
    band = Part("bandolier", w_torso(), line=0.35, ao=0.6)
    pts = []
    for i in range(9):
        f = i / 8.0
        pts.append(TS.hit(pi / 2 - lerp(0.86, -0.95, f), lerp(1.47, 1.11, f), 0.046))
    chain(band, pts, lambda p: V(p.x, p.y, 0).normalized(), ln=0.066, w=0.044, t=0.0085)

    # ======================================================== BACK: the oilskin cape
    H.group("back")

    def cape_r(a, v, k=1.0):
        back = 0.5 - 0.5 * sin(a)
        return (lerp(0.088, 0.318 * k, v ** 0.48), lerp(0.084, lerp(0.170, 0.232, back) * k, v ** 0.75), back)

    def cape_fn(u, v):
        a = pi / 2 + radians(7) + (2 * pi - radians(14)) * u
        rx, ry, back = cape_r(a, v)
        fold = 0.010 * sin(u * 2 * pi * 9) * v
        z = 1.515 - (0.215 + 0.100 * back) * v ** 1.3
        return V((rx + fold) * cos(a), -0.008 + (ry + fold) * sin(a), z)
    def w_cape(co):                     # the flaps over the shoulders go along with the arms a little
        k = 0.42 * smooth(0.15, 0.30, abs(co.x)) * smooth(1.50, 1.38, co.z)
        return {"torso": 1 - k, "upperarm_" + ("R" if co.x > 0 else "L"): k}
    cape = Part("cape", w_cape, line=0.6, ao=0.6, paint=lambda co: 0.34 * (0.5 + 0.5 * cos(atan2(co.y, co.x) * 9 + 1.2)) ** 3 * smooth(1.48, 1.28, co.z))
    sheet(cape, cape_fn, 42, 7, "oilskin", "sea_teal", "oilskin_dk", 0.016, V(0, 0, 1.3),
          mat_fn=lambda u, v: "oilskin_dk" if 0.82 < v < 0.88 else None)
    # the yoke over it: sea green, a scalloped edge like a net thrown round the shoulders
    def yoke_fn(u, v):
        a = 2 * pi * u
        rx, ry, back = cape_r(a, v * 0.50)
        sc = (0.5 + 0.5 * cos(u * 12 * 2 * pi))
        z = 1.530 - (0.215 + 0.100 * back) * (v * 0.50) ** 1.3 - 0.030 * v * v * sc
        return V((rx + 0.016) * cos(a), -0.008 + (ry + 0.016) * sin(a), z)
    yoke = Part("yoke", "torso", line=0.5, ao=0.7)
    sheet(yoke, yoke_fn, 48, 5, "sea_teal", "sea_dark", "rope", 0.011, V(0, 0, 1.3), closed_u=True,
          mat_fn=lambda u, v: "rope" if v > 0.86 else None)
    studs = Part("yoke_floats", "torso", line=0.25, ao=0.4)
    for k in range(12):
        p = yoke_fn(k / 12.0, 0.97)
        studs.merge(H.ball_bm(p + V(p.x, p.y, 0).normalized() * 0.006 - V(0, 0, 0.004), 0.0135, "roof_red" if k % 3 == 0 else "mask_pearl", sides=8))
    neck = Part("neck_coil", "torso", line=0.12, ao=0.3)
    for k, r in enumerate((0.110, 0.104)):
        rope(neck, [V(r * cos(a), -0.004 + r * 0.95 * sin(a), 1.512 + 0.032 * k) for a in [i * 2 * pi / 18 for i in range(19)]], 0.019, steps=2, turns=8.0)
    # barnacles and a starfish on the left shoulder
    bn = Part("barnacles", "torso", line=0.3, ao=0.6)
    for u, v, r in ((0.27, 0.66, 0.020), (0.305, 0.72, 0.015), (0.285, 0.78, 0.012), (0.245, 0.74, 0.013), (0.325, 0.60, 0.011), (0.71, 0.74, 0.016), (0.735, 0.70, 0.011)):
        p = cape_fn(u, v)
        barnacle(bn, p, V(p.x, p.y, 0.15), r)
    star = Part("starfish", "torso", line=0.35, hard=0.002)
    SP = cape_fn(0.765, 0.55)
    SN = V(SP.x, SP.y, 0.20).normalized()
    e1 = V(0, 0, 1).cross(SN).normalized()
    e2 = SN.cross(e1)
    ol = []
    for k in range(10):
        r = 0.056 if k % 2 == 0 else 0.022
        ol.append((r * cos(pi * k / 5 + 0.3), r * sin(pi * k / 5 + 0.3)))
    plate(star, ol, lambda x, y, h: SP + e1 * x + e2 * y + SN * (h + 0.016 - 2.2 * (x * x + y * y)), 0.014, "roof_red", cuts=1)

    # ======================================================== HEAD: the lantern room
    H.group("head")
    ZB, ZT = 1.560, 1.836                 # floor and eave of the lantern room
    RM = 0.166
    base = Part("lantern_base", "head", line=0.5, hard=0.002, sharp=35.0)
    S.lathe(base, [(0, 0.086), (0.25, 0.100), (0.5, 0.124), (0.72, 0.196), (0.80, 0.214), (1.0, 0.214), (1.0, 0.16)], "brass", V(0, 0, 1.470), V(0, 0, ZB - 0.008), sides=24,
            mat_fn=lambda t: "mask_pearl" if t < 0.28 else ("roof_red" if t < 0.6 else None))
    S.lathe(base, [(0, 0.196), (0.3, 0.190), (1.0, 0.178), (1.0, 0.13)], "iron", V(0, 0, ZB - 0.010), V(0, 0, ZB + 0.030), sides=24)
    rail = Part("gallery", "head", line=0.35)
    for k in range(14):
        a = 2 * pi * (k + 0.5) / 14
        p = V(0.206 * cos(a), 0.206 * sin(a), ZB - 0.012)
        tube(rail, [p, p + V(0, 0, 0.058)], [0.0055, 0.0055], "brass", sides=5, steps=1)
        rail.merge(H.ball_bm(p + V(0, 0, 0.061), 0.0105, "brass", sides=6))
    for dz, t in ((0.056, 0.0075), (0.027, 0.0045)):
        S.torus(rail, V(0, 0, ZB - 0.012 + dz), 0.206, t, "brass", normal=V(0, 0, 1), sides=40, sec=6)
    # mullions: none straight ahead, where the mask looks out
    cage = Part("mullions", "head", line=0.4)
    angs = [90 + d for d in (42, 90, 135, 180, 225, 270, 318)]
    for a in angs:
        d = V(cos(radians(a)), sin(radians(a)), 0)
        tube(cage, [d * RM + V(0, 0, ZB + 0.015), d * RM + V(0, 0, ZT + 0.01)], [0.0105, 0.0105], "brass", sides=6, steps=1)
    for z in (ZB + 0.032, ZT - 0.010):
        S.torus(cage, V(0, 0, z), RM, 0.011, "brass", normal=V(0, 0, 1), sides=36, sec=6)
    for i in range(1, 5):                  # the slanting bars of a real lantern, across the back
        a0, a1 = radians(angs[i]), radians(angs[i + 1])
        for up in (0, 1):
            pts = [V(RM * cos(lerp(a0, a1, t / 4.0)), RM * sin(lerp(a0, a1, t / 4.0)), lerp(ZB + 0.035, ZT - 0.012, t / 4.0 if (up + i) % 2 else 1 - t / 4.0)) for t in range(5)]
            if up == 0:
                tube(cage, pts, [0.0055] * 5, "brass", sides=5, steps=1)
    # roof
    def octa(a, r):
        k = (a % (pi / 4)) - pi / 8
        return r * cos(pi / 8) / cos(k)
    RZ = 2.010
    prof = [(0.000, 0.024), (0.12, 0.040), (0.34, 0.086), (0.58, 0.142), (0.80, 0.198), (0.93, 0.236), (1.0, 0.250)]

    def roof_fn(u, v):
        a = 2 * pi * u
        t = v * (len(prof) - 1)
        i = min(int(t), len(prof) - 2)
        f = t - i
        z = lerp(prof[i][0], prof[i + 1][0], f)
        r = octa(a, lerp(prof[i][1], prof[i + 1][1], f))
        return V(r * cos(a), r * sin(a), RZ - (RZ - ZT + 0.012) * z)
    roof = Part("roof", "head", line=0.6, ao=0.6, sharp=24.0, paint=lambda co: 0.22 * smooth(1.90, 1.83, co.z))
    sheet(roof, roof_fn, 16, 12, "roof_red", "sea_dark", "brass", 0.014, V(0, 0, 1.75), closed_u=True,
          mat_fn=lambda u, v: "mask_pearl" if 0.66 < v < 0.76 else None)
    ribs = Part("roof_ribs", "head", line=0.3)
    for k in range(8):
        u = k / 8.0
        pts = [roof_fn(u, v) + V(cos(2 * pi * u), sin(2 * pi * u), 0.6) * 0.003 for v in (0.0, 0.25, 0.5, 0.75, 1.0)]
        tube(ribs, pts, [0.006, 0.0075, 0.0085, 0.0095, 0.0105], "brass", sides=6, steps=2)
        ribs.merge(H.ball_bm(pts[-1], 0.016, "brass", sides=7))
    S.torus(ribs, V(0, 0, ZT - 0.004), 0.205, 0.009, "oilskin_dk", normal=V(0, 0, 1), sides=32, sec=6)
    S.lathe(ribs, [(0, 0.030), (0.2, 0.034), (0.35, 0.022), (0.6, 0.040), (0.8, 0.038), (1.0, 0.012)], "brass", V(0, 0, RZ - 0.012), V(0, 0, RZ + 0.062), sides=12)
    rb = Part("roof_barnacles", "head", line=0.3, ao=0.5)
    for u, v, r in ((0.70, 0.80, 0.019), (0.725, 0.88, 0.014), (0.675, 0.88, 0.012), (0.70, 0.93, 0.010), (0.185, 0.86, 0.013), (0.21, 0.80, 0.010)):
        p = roof_fn(u, v)
        barnacle(rb, p, V(p.x, p.y, 0.25), r)

    # the mask, as on the hero (same place, so his own eye bones open these eyes)
    HC = V(0, 0.012, 1.668)
    ha, hb, hc = 0.096, 0.11, 0.124
    sc = (J_HEAD, HEAD_SCALE)

    def face_y(x, z, off):
        arg = 1 - (x / (ha + off)) ** 2 - (z / (hc + off)) ** 2
        y = (hb + off) * sqrt(max(arg, 0.10))
        y += 0.018 * exp(-(x / 0.02) ** 2) * exp(-((z + 0.02) / 0.04) ** 2)
        y += 0.006 * exp(-((z - 0.04) / 0.02) ** 2)
        return y

    def on_face(off):
        return lambda x, z, h: V(HC.x + x, HC.y + face_y(x, z, off) + h, HC.z + z)
    zs = [-0.122, -0.102, -0.06, -0.01, 0.04, 0.08, 0.104]
    ws = [0.012, 0.046, 0.074, 0.086, 0.087, 0.074, 0.040]

    def mask_fn(u, v):
        z = H.catmull(zs, v * 6.0)
        x = (2 * u - 1) * H.catmull(ws, v * 6.0)
        return V(HC.x + x, HC.y + face_y(x, z, 0.012), HC.z + z)
    mask_p = Part("mask", "head", line=0.5, scale=sc)
    sheet(mask_p, mask_fn, 14, 14, "mask_pearl", "sea_dark", "mask_pearl", 0.014, HC)
    marks = Part("mask_marks", "head", line=0.0, ao=0.2, scale=sc)
    for sx in (1, -1):
        fl = lambda pts: [(sx * x, z) for x, z in (pts if sx > 0 else pts[::-1])]
        plate(marks, fl([(0.016, 0.021), (0.034, 0.007), (0.054, 0.005), (0.072, 0.017), (0.084, 0.036), (0.07, 0.024), (0.054, 0.017), (0.034, 0.018)]), on_face(0.0125), 0.003, "sea_dark", cuts=0)
        ep = Part("mask_eye_" + ("R" if sx > 0 else "L"), "eye_" + ("R" if sx > 0 else "L"), line=0.0, ao=0.0, scale=sc)
        plate(ep, fl([(0.02, 0.013), (0.036, 0.032), (0.056, 0.036), (0.076, 0.026), (0.058, 0.012), (0.036, 0.010)]), on_face(0.0118), 0.003, "lamp", cuts=0)
        # salt-water tracks down the cheeks
        plate(marks, fl([(0.050, 0.000), (0.056, 0.000), (0.060, -0.030), (0.054, -0.060), (0.049, -0.030)]), on_face(0.0125), 0.003, "sea_teal", cuts=0)
        plate(marks, fl([(0.066, 0.006), (0.070, 0.008), (0.072, -0.012), (0.067, -0.030)]), on_face(0.0125), 0.003, "sea_teal", cuts=0)
    plate(marks, [(-0.013, -0.071), (0.0, -0.076), (0.013, -0.071), (0.0, -0.067)], on_face(0.0125), 0.003, "sea_dark", cuts=0)
    crack = [(0.012, 0.100), (0.020, 0.078), (0.012, 0.062), (0.024, 0.046), (0.020, 0.036)]
    S.line_on(marks, crack, 0.0022, "sea_dark", lambda x, z, h: on_face(0.0125)(x, z, h))
    Part("mask_lamp", "head", line=0.3, ao=0.0, scale=sc).merge(H.ball_bm(on_face(0.014)(0.0, 0.066, 0.0), 0.0135, "lamp", squash=(1, 0.6, 1), sides=9))

    # the lens, turning: a drum of glowing glass with a bull's-eye on each side (the front one throws the beam)
    LC = V(0, -0.012, (ZB + ZT) / 2 + 0.008)
    S.piece("lamp", "head", LC)
    core = Part("lamp_core", "head", line=0.0, ao=0.0)
    S.lathe(core, [(0, 0.060), (0.10, 0.088), (0.30, 0.096), (0.70, 0.096), (0.90, 0.088), (1.0, 0.060)], "lamp", LC - V(0, 0, 0.108), LC + V(0, 0, 0.108), sides=20)
    fr = Part("lamp_frame", "head", line=0.3, ao=0.0)
    for s in (1, -1):
        S.lathe(fr, [(0, 0.05), (0.2, 0.086), (0.8, 0.086), (1.0, 0.05)], "brass", LC + V(0, 0, s * 0.104), LC + V(0, 0, s * 0.124), sides=20)
    for k in range(4):
        a = pi / 2 * k + pi / 4
        d = V(cos(a), sin(a), 0)
        tube(fr, [LC + d * 0.097 - V(0, 0, 0.10), LC + d * 0.101, LC + d * 0.097 + V(0, 0, 0.10)], [0.007] * 3, "brass", sides=6, steps=2)
        b = V(cos(pi / 2 * k), sin(pi / 2 * k), 0)
        for r, t, o in ((0.056, 0.0075, 0.094), (0.033, 0.0055, 0.102)):
            S.torus(fr, LC + b * o, r, t, "brass", normal=b, sides=18, sec=5)
    # the weather vane: an arrow and a little fish
    S.piece("vane", "head", V(0, 0, RZ + 0.055))
    vn = Part("vane", "head", line=0.4, hard=0.0015)
    vz = RZ + 0.105
    tube(vn, [V(0, 0, RZ + 0.045), V(0, 0, vz + 0.05)], [0.0075, 0.005], "iron", sides=6, steps=1)
    vn.merge(H.ball_bm(V(0, 0, vz + 0.055), 0.011, "brass", sides=8))
    tube(vn, [V(0, -0.095, vz), V(0, 0.10, vz)], [0.0065, 0.0065], "brass", sides=6, steps=1)
    vplace = lambda x, y, h: V(h - 0.006, x, vz + y)
    plate(vn, [(0.088, -0.030), (0.146, 0.0), (0.088, 0.030)], vplace, 0.012, "brass", cuts=0)
    plate(vn, [(-0.150, -0.036), (-0.118, -0.006), (-0.080, -0.030), (-0.046, 0.0), (-0.080, 0.030), (-0.118, 0.006), (-0.150, 0.036), (-0.138, 0.0)], vplace, 0.012, "roof_red", cuts=0)

    # ======================================================== ARMS
    H.group("arms")
    for sx, tag in ((1, "R"), (-1, "L")):
        SH, EL, WR = AT["upperarm_" + tag], AT["forearm_" + tag], AT["hand_" + tag]
        slope = (WR.x - SH.x) / (SH.z - WR.z)

        def ax(z, SH=SH, slope=slope):
            return SH.x + (SH.z - z) * slope
        w_arm = H.w_z([("forearm_" + tag, 0), ("upperarm_" + tag, EL.z)], soft=0.05)
        arm = Clay(voxel=0.009, smooth_iters=5, tris=1200)
        arm.loft([vk(1.51, 0.02, 0.02, x=ax(1.5)), vk(1.485, 0.056, 0.058, x=ax(1.485)), vk(1.44, 0.067, 0.071, x=ax(1.44)),
                  vk(1.35, 0.060, 0.064, x=ax(1.35)), vk(1.26, 0.052, 0.056, x=ax(1.26)), vk(EL.z, 0.045, 0.048, x=EL.x),
                  vk(1.12, 0.043, 0.046, x=ax(1.12)), vk(1.04, 0.036, 0.038, x=ax(1.04)), vk(0.975, 0.03, 0.032, x=ax(0.975)),
                  vk(0.95, 0.02, 0.02, x=ax(0.95))], "oilskin", sides=14, steps=3)
        arm.into(Part("arm_" + tag, w_arm, line=0.55), lambda c: "sea_dark" if c.z < 1.17 else ("sea_teal" if c.z > 1.40 else None))

        def sleeve_fn(u, v, ax=ax, sx=sx):
            a = 2 * pi * u
            low = 0.5 - 0.5 * sin(a)
            z = lerp(1.31, 1.0 - 0.13 * low, v)
            r = lerp(0.062, 0.110 + 0.055 * low, v ** 1.2) * (1.0 + 0.045 * sin(a * 5) * v)
            return V(ax(z) + r * cos(a), r * 1.15 * sin(a) - 0.035 * v * low, z)

        def sleeve_w(co, tag=tag, EL=EL):
            up = smooth(EL.z - 0.02, EL.z + 0.06, co.z)
            return {"upperarm_" + tag: up, "forearm_" + tag: 1 - up}
        sl = Part("sleeve_" + tag, sleeve_w, line=0.6, ao=0.6, paint=H.paint_add(
            H.paint_folds(5, 0.28, ztop=1.28, zbot=0.95, centre=V(ax(1.12), 0, 0), phase=0.5), lambda co: 0.16 * smooth(1.16, 1.28, co.z)))
        sheet(sl, sleeve_fn, 20, 9, "oilskin", "sea_teal", "sea_teal", 0.014, V(ax(1.12), 0, 1.12), closed_u=True,
              mat_fn=lambda u, v: "sea_teal" if v > 0.86 else ("oilskin_dk" if 0.74 < v < 0.79 else None))
        # the sleeve's tail
        H.group("cloth")
        wfn, p0, d, L = chain_w("tail" + tag, 4)
        face = V(sx * 0.4, -1, 0).normalized()
        sd = face.cross(d).normalized()

        def tail_fn(u, v, p0=p0, d=d, L=L, sd=sd, face=face):
            w = lerp(0.078, 0.056, v) * (1.0 if v < 0.84 else sqrt(max(1 - ((v - 0.84) / 0.16) ** 2, 0.0)))
            return p0 + d * ((L + 0.05) * v) + sd * ((2 * u - 1) * w) + face * (0.012 * sin(v * 9.0))
        sheet(Part("sleeve_tail_" + tag, wfn, line=0.55, ao=0.35), tail_fn, 4, 14, "oilskin", "sea_teal", "oilskin_dk", 0.012, p0 - face,
              mat_fn=lambda u, v: "sea_teal" if v > 0.78 else ("oilskin_dk" if 0.66 < v < 0.72 else None))
        H.group("arms")
        top = AT["c_tail%s_0" % tag]
        Loft([(top + V(-sx * 0.07, 0.07, 0.12), 0.03, 0.02), (top + V(-sx * 0.02, 0.02, 0.05), 0.06, 0.02), (top + V(0, 0, -0.02), 0.07, 0.016)],
             ref=V(sx * 0.4, -1, 0).normalized()).build(Part("sleeve_join_" + tag, "forearm_" + tag, line=0.55, ao=0.6), "oilskin", sides=8, steps=2)
        H.hand2(tag, WR, sx, "skin_drowned", "skin_drowned", scale=HAND_SCALE, curl=0.1, thick=0.92, line=0.4, length=1.1, mat_nail="sea_teal")
        wr = Part("wrist_rope_" + tag, "forearm_" + tag, line=0.1, ao=0.2)
        for k in range(3):
            z = 0.985 + 0.024 * k
            rope(wr, [V(ax(z) + 0.039 * cos(a), 0.041 * sin(a), z) for a in [i * 2 * pi / 10 for i in range(11)]], 0.0115, steps=2, turns=8.0)

    # ======================================================== LEGS: dark trousers in big sea boots
    H.group("legs")
    for sx, tag in ((1, "R"), (-1, "L")):
        X = AT["shin_" + tag].x
        KZ = AT["shin_" + tag].z
        w_leg = H.w_z([("shin_" + tag, 0), ("thigh_" + tag, KZ)], soft=0.06)
        leg = Clay(voxel=0.01, smooth_iters=5, tris=1500)
        leg.loft([vk(0.99, 0.03, 0.03, x=X), vk(0.95, 0.076, 0.084, x=X), vk(0.88, 0.1, 0.106, 0.11, x=X + sx * 0.004),
                  vk(0.74, 0.094, 0.102, 0.1, x=X + sx * 0.004), vk(0.6, 0.08, 0.088, x=X), vk(0.5, 0.07, 0.076, 0.072, x=X),
                  vk(0.43, 0.070, 0.072, 0.076, x=X), vk(0.39, 0.03, 0.03, x=X)], "sea_dark", sides=16, steps=4)
        leg.loft([vk(0.43, 0.03, 0.03, x=X), vk(0.41, 0.070, 0.070, 0.078, x=X), vk(0.30, 0.066, 0.064, 0.078, x=X),
                  vk(0.18, 0.052, 0.054, 0.058, x=X), vk(0.11, 0.050, 0.052, x=X), vk(0.07, 0.03, 0.03, x=X)], "iron", sides=14, steps=4)
        leg.into(Part("leg_" + tag, w_leg, line=0.6, paint=lambda co: 0.25 * exp(-((co.z - 0.17) / 0.02) ** 2) + 0.2 * exp(-((co.z - 0.23) / 0.016) ** 2)))

        def cuff(u, v, X=X):                      # the turned-down boot top
            a = 2 * pi * u
            r = lerp(0.078, 0.104, sin(pi * min(v * 1.2, 1.0) * 0.5))
            return V(X + r * cos(a), -0.004 + r * 1.04 * sin(a), 0.452 - 0.095 * v + 0.010 * sin(a) + 0.006 * sin(a * 6) * v)
        sheet(Part("boot_cuff_" + tag, "shin_" + tag, line=0.5), cuff, 22, 4, "sea_teal", "iron", "sea_teal", 0.013, V(X, 0, 0.40), closed_u=True,
              mat_fn=lambda u, v: "mask_pearl" if 0.5 < v < 0.76 else None)
        ft = Clay(voxel=0.0075, smooth_iters=4, tris=1100)
        ft.loft([(V(X, -0.092, 0.06), 0.014, 0.014), (V(X, -0.072, 0.066), 0.046, 0.054), (V(X, -0.005, 0.086), 0.054, 0.076, 0.068),
                 (V(X, 0.065, 0.064), 0.062, 0.052, 0.046), (V(X, 0.135, 0.054), 0.066, 0.046, 0.036), (V(X, 0.195, 0.052), 0.056, 0.040, 0.032),
                 (V(X, 0.235, 0.050), 0.030, 0.026), (V(X, 0.246, 0.048), 0.006, 0.006)], "iron", sides=14, steps=3, ref=V(0, 0, 1))
        ft.into(Part("foot_" + tag, "foot_" + tag, line=0.6), lambda c: "oilskin_dk" if c.z < 0.030 else None)
        bb = Part("boot_barnacles_" + tag, "foot_" + tag, line=0.3)
        for x, y, z, r in ((0.045 * sx, 0.12, 0.085, 0.013), (0.055 * sx, 0.08, 0.090, 0.010), (0.030 * sx, 0.155, 0.090, 0.009)):
            barnacle(bb, V(X + x, y, z), V(sx * 0.7, 0.1, 0.7), r)

    # ======================================================== CLOTH: the coat's skirt
    H.group("cloth")
    A0, A1, ZS = radians(122), radians(418), 1.015
    order = [7, 6, 5, 4, 3, 2, 1, 0]
    tips = [0.37, 0.32, 0.27, 0.25, 0.25, 0.27, 0.32, 0.37]
    sk, sk_fn = H.drape("skirt", ["c_skirt%d" % k for k in order], "pelvis", A0, A1, ZS, tips,
                        lambda a, v: (V(0, 0, 0), 0.192, 0.158), ("oilskin", "sea_dark", "sea_teal", "sea_teal", "oilskin_dk"),
                        th=0.018, notch=0.07, point=0.8, flare=0.58, back_shift=0.02, bands=(0.76, 0.82), suffix=["_0", "_1", "_2"],
                        per=5, nv=15, ripple=0.06, line=0.6, ao=0.5, make_bones=False, folds=0.44)

    def on_skirt(u, v, h):
        p = sk_fn(u, v)
        return p + V(p.x, p.y * 1.4, 0.05).normalized() * h
    # dark gores let into the coat, narrow at the belt and wide at the hem: the drowned lighthouse's stripes
    for k, uc in enumerate((0.19, 0.40, 0.60, 0.81)):
        def gore(u, v, uc=uc):
            return on_skirt(uc + (2 * u - 1) * lerp(0.016, 0.047, v), lerp(0.02, 0.765, v), 0.0035)
        sheet(Part("gore_%d" % k, sk.wfn, line=0.3, ao=0.4), gore, 3, 12, "sea_dark", "sea_dark", "oilskin_dk", 0.005, V(0, 0, 0.6))
    # foam where the hem has been standing in the sea
    for lv, amp, r in ((0.865, 0.016, 0.0075), (0.925, 0.012, 0.0055)):
        foam = Part("foam_%d" % int(lv * 1000), sk.wfn, line=0.0, ao=0.3)
        pts = [on_skirt(i / 48.0, lv + amp * abs(sin(i / 48.0 * pi * 15)) ** 0.7, 0.003) for i in range(49)]
        tube(foam, pts, [r] * 49, "mask_pearl", sides=4, steps=1)
    hb_ = Part("hem_barnacles", sk.wfn, line=0.3, ao=0.5)
    for u, v, r in ((0.30, 0.83, 0.019), (0.325, 0.87, 0.014), (0.285, 0.89, 0.012), (0.70, 0.90, 0.016), (0.72, 0.86, 0.011), (0.50, 0.90, 0.012), (0.10, 0.88, 0.013)):
        barnacle(hb_, on_skirt(u, v, 0.0), on_skirt(u, v, 1.0) - on_skirt(u, v, 0.0), r)
    # a sewn-on patch
    patch = Part("patch", sk.wfn, line=0.3, ao=0.4)
    sheet(patch, lambda u, v: on_skirt(lerp(0.475, 0.545, u), lerp(0.42, 0.56, v), 0.004), 4, 4, "oilskin_dk", "oilskin_dk", "rope", 0.005, V(0, 0, 0.6))

    # tabard: a tide gauge, whitewash with the depth marked on it
    wfn, p0, d, L = chain_w("tabard", 3)

    def tab_fn(u, v):
        x = (2 * u - 1) * (0.076 + 0.006 * v)
        return p0 + V(0, 0.012, 0.01) + d * ((L + 0.05) * v) + V(x, -0.3 * x * x, 0)
    sheet(Part("tabard", wfn, line=0.55, ao=0.5), tab_fn, 5, 14, "mask_pearl", "sea_teal", "oilskin_dk", 0.014, V(0, 0, 0.8),
          mat_fn=lambda u, v: "sea_teal" if v > 0.72 else None)
    tm = Part("tabard_marks", wfn, line=0.0, ao=0.3)

    def tick(u0, u1, v0, v1, mat):
        q = [tab_fn(u, v) + V(0, 0.004, 0) for u, v in ((u0, v0), (u1, v0), (u1, v1), (u0, v1))]
        bm = bmesh.new()
        f = [bm.verts.new(p) for p in q]
        g = [bm.verts.new(p - V(0, 0.008, 0)) for p in q]
        for ring in ([f[0], f[1], f[2], f[3]], [g[3], g[2], g[1], g[0]], [f[0], g[0], g[1], f[1]], [f[1], g[1], g[2], f[2]], [f[2], g[2], g[3], f[3]], [f[3], g[3], g[0], f[0]]):
            bm.faces.new(ring).material_index = H.mi(mat)
        tm.merge(bm)
    for k in range(9):
        v = 0.16 + 0.062 * k
        tick(0.08, 0.62 if k % 4 == 0 else (0.42 if k % 2 == 0 else 0.30), v, v + 0.018, "roof_red" if k % 4 == 0 else "sea_dark")
    pts = [tab_fn(i / 16.0, 0.725 + 0.014 * sin(i / 16.0 * 2 * pi * 2.5)) + V(0, 0.004, 0) for i in range(17)]
    tube(tm, pts, [0.006] * 17, "mask_pearl", sides=5, steps=1)

    # sashes: two long fronds of kelp from the belt
    for tag, flip in (("L", 1), ("R", -1)):
        wfn, p0, d, L = chain_w("obi" + tag, 6)
        face = V(0, -1, -0.3).normalized()
        sd = face.cross(d).normalized()

        def frond(u, v, p0=p0, d=d, L=L, sd=sd, face=face, flip=flip):
            e = 2 * u - 1
            w = 0.066 * smooth(0.0, 0.12, v + 0.02) * (1.0 - 0.25 * v) * (1.0 if v < 0.80 else sqrt(max(1 - ((v - 0.80) / 0.20) ** 2, 0.0)))
            ruff = abs(e) ** 2 * 0.024 * sin(v * 46 + (1.6 if e > 0 else 0.0))
            return p0 + d * ((L + 0.10) * v) + sd * (e * w * (1 + 0.16 * sin(v * 46 + e))) + face * (0.014 * sin(v * 9.0) + ruff) + sd * (0.014 * sin(v * 7 + flip))
        fp = Part("kelp_" + tag, wfn, line=0.5, ao=0.35)
        sheet(fp, frond, 5, 32, "kelp", "sea_teal", "kelp", 0.008, p0 - face, mat_fn=lambda u, v: "sea_teal" if abs(2 * u - 1) < 0.16 else None)
        bl = Part("kelp_floats_" + tag, wfn, line=0.35, ao=0.3)
        for k, v in enumerate((0.16, 0.34, 0.52, 0.70)):
            s_ = 1 if k % 2 else -1
            q = frond(0.5 + 0.34 * s_, v)
            bl.merge(H.ball_bm(q + face * 0.014, 0.019 - 0.002 * k, "kelp", squash=(0.85, 0.85, 1.3), sides=9))
        # head streamers: two signal lanyards from the gallery, a cork on the end of each
        wfn, p0, d, L = chain_w("hood" + tag, 6)
        st = Part("lanyard_" + tag, wfn, line=0.18, ao=0.1)
        rope(st, [p0 + V(0, 0.02, 0.0) + d * (L * k / 14.0) for k in range(15)], 0.0125, steps=2, turns=7.0)
        c = p0 + d * (L + 0.02)
        S.lathe(st, [(0, 0.008), (0.1, 0.024), (0.5, 0.030), (0.9, 0.024), (1.0, 0.008)], "roof_red", c, c + d * 0.085, sides=10, mat_fn=lambda t: "mask_pearl" if 0.4 < t < 0.6 or t > 0.85 else None)
    wfn, p0, d, L = chain_w("hoodL", 6)
    S.torus(Part("lanyard_ring", "head", line=0.3), V(0, -0.214, 1.562), 0.020, 0.006, "brass", normal=V(1, 0, 0), sides=12, sec=5)

    # ======================================================== PROP: anchor, net float, keys
    H.group("prop")
    keys = Part("keys", "pelvis", line=0.3)
    KC = V(-0.196, 0.075, 0.955)
    rope(keys, [V(-0.150, 0.072, 1.06), KC + V(0.012, 0, 0.04)], 0.008, steps=3)
    S.torus(keys, KC, 0.038, 0.006, "brass", normal=V(1, 0.3, 0), sides=18, sec=5)
    for k, a in enumerate((-0.5, 0.0, 0.55)):
        dd = V(0.10 * (k - 1), sin(a), -cos(a)).normalized()
        b = KC + dd * 0.038
        tube(keys, [b, b + dd * 0.072], [0.0055, 0.0045], "brass" if k != 1 else "iron", sides=6, steps=1)
        S.torus(keys, b + dd * 0.008, 0.012, 0.0045, "brass" if k != 1 else "iron", normal=V(1, 0, 0), sides=10, sec=5)
        side_ = V(0, cos(a), sin(a))
        for q in (0.052, 0.066):
            tube(keys, [b + dd * q, b + dd * q + side_ * 0.018], [0.0045, 0.0045], "brass" if k != 1 else "iron", sides=5, steps=1)

    FC = V(0.215, 0.085, 0.865)
    S.piece("float", "pelvis", V(0.172, 0.075, 1.045))
    fl = Part("float", "pelvis", line=0.5)
    rope(fl, [V(0.165, 0.072, 1.050), V(0.195, 0.080, 1.0), FC + V(0, 0, 0.07)], 0.009, steps=3)
    fl.merge(H.ball_bm(FC, 0.072, "roof_red", squash=(1, 1, 1.12), sides=18))
    S.lathe(fl, [(0, 0.0715), (0.5, 0.0745), (1, 0.0715)], "mask_pearl", FC - V(0, 0, 0.016), FC + V(0, 0, 0.016), sides=20)
    S.lathe(fl, [(0, 0.026), (0.4, 0.024), (1.0, 0.012)], "brass", FC + V(0, 0, 0.070), FC + V(0, 0, 0.098), sides=10)
    for k in range(6):                      # the net it sits in
        a = pi / 3 * k
        for s in (1, -1):
            pts = [FC + V(0.0755 * sin(p) * cos(a + s * p * 0.55), 0.0755 * sin(p) * sin(a + s * p * 0.55), 0.0835 * cos(p)) for p in [0.25 + 2.55 * i / 8.0 for i in range(9)]]
            tube(fl, pts, [0.0032] * 9, "rope", sides=4, steps=1)
    rope(fl, [FC - V(0, 0, 0.075), FC - V(0.004, 0, 0.125), FC - V(0, 0.006, 0.16)], 0.010, steps=3)

    # the anchor, slung across the back; its ring is at the right shoulder
    AP = V(0.120, -0.248, 1.395)
    S.piece("anchor", "torso", AP)
    an = Part("anchor", "torso", line=0.55, sharp=50.0)
    at = anchor_shape(an, AP, 1.12, lean=V(-0.42, -0.10, -1.0), side=V(1, 0, -0.42), fwd=V(0, 1, 0))
    barnacles(an, [(at(0.020, -0.012, 0.36), V(0.6, -0.9, 0), 0.016), (at(0.018, -0.016, 0.40), V(0.5, -0.9, 0), 0.012), (at(-0.022, -0.012, 0.42), V(-0.5, -0.9, 0), 0.011),
                   (at(-0.13, -0.020, 0.43), V(-0.3, -0.9, 0.2), 0.014)])
    # a strip of kelp caught round its shank
    spts = [at(0.030 * cos(t * 1.5), 0.030 * sin(t * 1.5), 0.15 + 0.030 * t) for t in range(9)]
    tube(an, spts, [0.004] + [0.011] * 7 + [0.003], "kelp", sides=5, steps=2, flat=0.5)
    # what carries it: a strap of chain over the right shoulder
    H.group("prop")
    sl_ = Part("anchor_chain", "torso", line=0.35, ao=0.6)
    chain(sl_, [V(0.120, -0.225, 1.445), V(0.128, -0.16, 1.480), V(0.135, -0.07, 1.505), V(0.130, 0.03, 1.495), V(0.115, 0.115, 1.440)],
          lambda p: V(p.x * 0.3, p.y * 1.2, 0.9).normalized(), ln=0.066, w=0.044, t=0.0085)

    H.turn_around()
    for g in S.PIECES:
        p = S.PIECES[g]
        S.PIECES[g] = V(-p.x, -p.y, p.z)

    # The anchor leaves his back when it is thrown, so it cannot be in the still shadow model: it is cut
    # out of it here and casts its own (rig.gd).
    make = H.finish

    def finish(name, out):
        r = make(name, out)
        sh = bpy.data.objects[name + "_Shadow"]
        bm = bmesh.new()
        bm.from_mesh(sh.data)
        lay = bm.verts.layers.deform.active
        idx = sh.vertex_groups["torso"].index
        # (turned round by now: his back is +y. Nothing else of the torso reaches this far back)
        dead = [v for v in bm.verts if v[lay].get(idx, 0.0) > 0.95 and v.co.y > (0.245 if v.co.z > 1.18 else 0.17)]
        bmesh.ops.delete(bm, geom=dead, context='VERTS')
        bm.to_mesh(sh.data)
        bm.free()
        print("SHADOW without the anchor: %d verts cut" % len(dead))
        return r
    H.finish = finish
    arm = S.finish("last_light")
    H.finish = make
    return arm


def props():
    """The loose props of the effects: no bones, one mesh each, origin where the effect puts it."""
    H.reset()
    H.make_materials({"rock": "#4a5f74", "rock_wet": "#223a49", "iron": PAL["iron"], "oilskin_dk": PAL["oilskin_dk"], "brass": PAL["brass"],
                      "barn": PAL["mask_pearl"], "weed": PAL["kelp"]}, "llp_")
    out = []

    def done(name, part):
        ob = part.finish({"root"})
        ob.vertex_groups.clear()
        ob.name = name
        ob.data.name = name
        for a in [a.name for a in ob.data.color_attributes]:
            ob.data.color_attributes.remove(ob.data.color_attributes[a])
        print("PROP", name, sum(len(p.vertices) - 2 for p in ob.data.polygons), "tris")
        out.append(ob)
    # a reef that breaks the surface: a ring of leaning teeth round a hole the spout comes out of
    p = Part("reef", "root", line=0.5, sharp=20.0)
    for k in range(9):
        a = 2 * pi * k / 9 + RND.uniform(-0.16, 0.16)
        r = 0.98 + RND.uniform(-0.10, 0.22)
        h = (1.55, 0.72, 1.12, 0.6, 1.36, 0.82, 1.2, 0.55, 0.95)[k]
        w = 0.30 + 0.12 * h + RND.uniform(-0.03, 0.06)
        d = V(cos(a), sin(a), 0)
        b = d * r
        lean = d * (0.16 * h)
        sd = V(-sin(a), cos(a), 0)
        n = 7
        bm = bmesh.new()
        rings = []
        for lv, (t, s_) in enumerate(((-0.25, 1.12), (0.18, 1.0), (0.52, 0.76), (0.82, 0.42), (1.0, 0.10))):
            ring = []
            for j in range(n):
                th = 2 * pi * j / n + 0.3 * lv
                q = 1.0 + RND.uniform(-0.16, 0.16)
                ring.append(bm.verts.new(b + lean * t + V(0, 0, t * h + RND.uniform(-0.03, 0.03) * (1 if 0 < lv < 4 else 0)) + (sd * cos(th) * w * 0.95 + d * sin(th) * w * 0.66) * s_ * q))
            rings.append(ring)
        for lv in range(4):
            for j in range(n):
                f = bm.faces.new((rings[lv][j], rings[lv][(j + 1) % n], rings[lv + 1][(j + 1) % n], rings[lv + 1][j]))
                f.material_index = H.mi("rock_wet" if lv == 0 else ("rock" if (lv + j) % 5 else "rock_wet"))
        bm.faces.new(rings[-1]).material_index = H.mi("rock")
        bm.faces.new(rings[0][::-1]).material_index = H.mi("rock_wet")
        p.merge(bm)
        for q in range(4):
            th = RND.uniform(0, 2 * pi)
            c = b + lean * 0.3 + V(0, 0, h * RND.uniform(0.18, 0.5)) + (sd * cos(th) * w * 0.84 + d * sin(th) * w * 0.58)
            nn = sd * cos(th) + d * sin(th) + V(0, 0, 0.3)
            S.lathe(p, [(0.0, 0.07), (0.6, 0.05), (1.0, 0.034), (1.0, 0.02), (0.6, 0.012)], "barn", c, c + nn.normalized() * 0.075, sides=6)
    done("reef", p)
    # the anchor at the end of a swing's chain: its crown at the origin, biting along -z (Blender), ring up
    p = Part("anchor", "root", line=0.5, sharp=50.0)
    anchor_shape(p, V(0, 0, 0.98), 2.0, lean=V(0, 0, -1), side=V(1, 0, 0))
    done("anchor", p)
    if not S.NOEXPORT:
        path = os.path.join(S.HERE, "..", "assets", "skins", "last_light", "props.glb")
        H.export(path)


if __name__ == "__main__":
    build()
    props()

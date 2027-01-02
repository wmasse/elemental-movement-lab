# Builds the parts of Vesper's legendary skin "Totality" -> assets/skins/totality/totality.glb
#
#   blender.exe --background --python tools/skin_totality_build.py -- [preview_dir] [--noexport]
#
# The star of an eclipse. A black sun with a white-gold rim and a burning corona stands behind the
# head, the horns are one great crescent, the suit is black with molten gold seams, the long cape is
# night outside and sunset inside. Loose pieces for scripts/skins/fire/totality/rig.gd: the corona
# (turns, flares), a thin orrery ring with its planet (the Orrery set's mark).
# Keeps of Vesper: horns and grin, curled toes, a cape, palms that are nozzles, the acting mask.
import os, sys
from math import sin, cos, pi, radians, sqrt, exp, atan2
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import skin_lib as S
import hero_sides
import hero_lib as H
from hero_lib import V, vk, smooth, lerp, Loft, Clay, Surf, Part, sheet, tube, gem, stud, plate

PAL = {
    "night": "#191623",         # the suit, the disc
    "night_lite": "#37304a",    # panels, soles, the cape's seams
    "gold": "#f0ad2e",
    "gold_dk": "#a5641c",
    "corona": "#ff8a1c",        # burning
    "corona_hot": "#fff0b4",    # the ring of light itself
    "ivory": "#f8eeda",
    "crimson": "#a81f2c",       # the lining, high up
    "dusk": "#e2601f",          # the lining toward the hem
    "hollow": "#0a0810",
}
HEAD_SCALE, HAND_SCALE = 1.2, 1.42          # as on the hero: the nozzles must sit where the flames start


def w_torso():
    return H.w_z([("pelvis", 0), ("spine", 1.09), ("torso", 1.25)], soft=[0, 0.06, 0.07])


def build():
    J = S.begin("fire", PAL, "to_")
    HEAD = J["head"]
    SHX = abs(J["upper_arm_R"].x)

    # ======================================================== TORSO
    H.group("torso")
    body = Clay(voxel=0.011, smooth_iters=6, tris=3000)
    body.loft([vk(0.865, 0.03, 0.03), vk(0.895, 0.118, 0.088, 0.104), vk(0.95, 0.150, 0.102, 0.126),
               vk(1.02, 0.134, 0.096, 0.106), vk(1.09, 0.104, 0.082, 0.08), vk(1.16, 0.116, 0.094, 0.084),
               vk(1.27, 0.152, 0.130, 0.10, y=0.004), vk(1.36, 0.180, 0.145, 0.112, y=0.008),
               vk(1.435, 0.180, 0.120, 0.108, y=0.004), vk(1.485, 0.125, 0.09, 0.096),
               vk(1.525, 0.060, 0.056, 0.06), vk(1.60, 0.052, 0.052, 0.054), vk(1.63, 0.03, 0.03)], "night", sides=20, steps=4)
    for sx in (1, -1):
        body.ball(V(sx * 0.198, 0.0, 1.452), 0.072, "night", squash=(1.0, 0.95, 0.9))
        body.ball(V(sx * 0.085, -0.02, 1.49), 0.06, "night", squash=(1.3, 0.9, 0.55))
        body.ball(V(sx * 0.082, 0.085, 1.37), 0.075, "night", squash=(1.1, 0.6, 0.85))           # chest
    torso_p = Part("torso", w_torso(), line=0.55, paint=H.paint_add(
        lambda co: 0.25 * smooth(1.20, 1.10, co.z), H.paint_folds(6, 0.18, ztop=1.3, zbot=1.0, phase=0.4)))
    body.into(torso_p)
    TS = Surf(body)
    trim = Part("seams", w_torso(), line=0.3)

    def seam(pts, r, mat="gold", steps=2):
        n = len(pts)
        tube(trim, pts, [r * (0.45 if i in (0, n - 1) else 1.0) for i in range(n)], mat, sides=6, steps=steps)

    # a plunging V of gold from the shoulders to the belt, a raised night panel either side of it
    for sd in (1, -1):
        def vline(t, sd=sd, off=0.006):
            z = lerp(1.49, 1.105, t)
            a = pi / 2 - sd * lerp(0.95, 0.05, t ** 0.8)
            return TS.hit(a, z, off)
        seam([vline(i / 9.0) for i in range(10)], 0.0125)

        def panel(u, v, sd=sd):
            z = lerp(1.12, 1.47, v)
            t = (1.49 - z) / 0.385
            a0 = lerp(0.95, 0.05, max(t, 0.0) ** 0.8) + 0.05
            return TS.hit(pi / 2 - sd * lerp(a0, 1.62 + 0.2 * v, u), z + 0.02 * sin(pi * u), 0.011)
        sheet(Part("panel_%d" % sd, w_torso(), line=0.45), panel, 9, 10, "night", "night", "gold", 0.010, V(0, 0, 1.3))
        # ribs of light down the flank
        for k in range(3):
            z = 1.17 + 0.05 * k
            seam([TS.hit(pi / 2 - sd * (0.75 + 0.14 * i), z - 0.02 * i + 0.01 * k, 0.018) for i in range(5)], 0.0065)
    # the emblem: a little eclipse over the heart of the V
    EC = TS.hit(pi / 2, 1.335, 0.016)
    emb = Part("emblem", "torso", line=0.35, hard=0.0015)
    rays = []
    for k in range(24):
        a = 2 * pi * k / 24
        r = (0.088 if (k // 2) % 2 == 0 else 0.070) if k % 2 == 0 else 0.046
        rays.append((r * cos(a), r * sin(a)))
    on_chest = lambda x, y, h: V(EC.x + x, TS.hit(pi / 2 - x / 0.15, EC.z + y, 0.016).y + h, EC.z + y)
    plate(emb, rays, on_chest, 0.026, "gold", cuts=1)
    emb_c = Part("emblem_disc", "torso", line=0.25)
    stud(emb_c, EC + V(0, 0.012, 0), 0.040, "night", h=0.014)
    S.torus(emb_c, EC + V(0, 0.012, 0), 0.040, 0.006, "corona_hot", normal=V(0, 1, 0), sides=20, sec=6)
    # standing collar: two night blades with gold edges, open at the throat
    collar = Part("collar", "torso", line=0.55)

    def collar_fn(u, v):
        a = radians(90 + 40) + radians(360 - 80) * u
        back = 0.5 - 0.5 * cos(2 * pi * u)
        r = 1.0 + 0.45 * v ** 1.3
        h = 0.075 + 0.05 * (1 - back)
        return V(0.098 * r * cos(a), -0.008 + 0.090 * r * sin(a), 1.488 + h * v)
    sheet(collar, collar_fn, 18, 3, "night", "crimson", "gold", 0.012, V(0, 0, 1.6))

    # ---- shoulders. Right: a round gold-rimmed cap. Left: three long spikes, the sun's rays
    pr = Part("cap_R", "torso", line=0.55)
    for sx, tag in ((1, "R"), (-1, "L")):
        C = V(sx * 0.220, 0.0, 1.470)
        A = V(sx * 0.55, 0, 0.84).normalized()
        B = V(sx * 0.84, 0, -0.55).normalized()

        def cap(u, v, C=C, A=A, B=B, grow=1.0 if sx > 0 else 0.92):
            th = radians(-140 + 280 * u)
            ph = radians(4 + 84 * v)
            r = (0.100 + 0.016 * v ** 2) * grow
            return C + (A * cos(ph) + (B * cos(th) + V(0, 1, 0) * sin(th)) * sin(ph)) * r
        sheet(pr, cap, 14, 5, "night_lite" if sx < 0 else "night", "crimson", "gold", 0.013, C)
        stud(pr, C + A * 0.106, 0.026, "gold", fwd=A)
        S.torus(pr, C + A * 0.060, 0.088, 0.0065, "gold", normal=A, sides=22, sec=6)
    sp = Part("spikes", "torso", line=0.55, hard=0.002)
    for k, (ang, ln, yy) in enumerate(((18, 0.24, -0.005), (48, 0.36, -0.02), (76, 0.26, -0.035))):
        d = V(-cos(radians(ang)), -0.10 * k, sin(radians(ang))).normalized()
        b = V(-0.215, yy, 1.480) + d * 0.075
        wd = V(0, 1, 0)
        pts = [b, b + d * ln * 0.3, b + d * ln * 0.7 + V(0.012, 0, 0.01), b + d * ln + V(0.035, 0, 0.02)]
        Loft([(pts[0], 0.022, 0.034), (pts[1], 0.024, 0.038), (pts[2], 0.014, 0.022), (pts[3], 0.001, 0.0015)], ref=wd).build(sp, "night", sides=4, steps=2)
        Loft([(b - d * 0.01, 0.028, 0.042), (b + d * 0.022, 0.028, 0.042)], ref=wd).build(sp, "gold", sides=6, steps=1)
        e = [lerp(pts[0], pts[1], 0.3) + V(0, 0.030, 0), pts[1] + V(0, 0.036, 0), pts[2] + V(0, 0.021, 0), pts[3] + V(0, 0.002, 0)]
        tube(sp, e, [0.004, 0.0055, 0.005, 0.002], "gold", sides=5, steps=2)

    # ---- belt: a gold band with the eclipse for a buckle
    belt = Part("belt", w_torso(), line=0.5)
    H.surf_band(belt, TS, 1.050, 0.062, "gold", th=0.016, off=0.004, sides=28, bevel=0.3)
    H.surf_band(belt, TS, 1.092, 0.016, "gold_dk", th=0.010, off=0.004, sides=28, bevel=0.3)
    H.surf_band(belt, TS, 1.008, 0.016, "gold_dk", th=0.010, off=0.004, sides=28, bevel=0.3)
    BK = TS.hit(pi / 2, 1.050, 0.024)
    stud(belt, BK, 0.046, "night", h=0.018)
    S.torus(belt, BK, 0.047, 0.0085, "corona_hot", normal=V(0, 1, 0), sides=22, sec=6)
    for k in range(7):
        a = radians(90 + (k - 3) * 26)
        if k != 3:
            gem(belt, TS.hit(pi / 2 - radians((k - 3) * 30), 1.050, 0.022), 0.014, 0.010, 0.020, "corona", fwd=V(sin(radians((k - 3) * 30)), cos(radians((k - 3) * 30)), 0))

    # ======================================================== HEAD
    H.group("head")
    sc = (HEAD, HEAD_SCALE)

    def hs(p):
        return HEAD + (p - HEAD) * HEAD_SCALE
    HC = V(0, 0.012, 1.668)
    ha, hb, hc = 0.098, 0.112, 0.125
    head_p = Part("head", "head", line=0.6, scale=sc)
    skull = Clay(voxel=0.009, smooth_iters=4, tris=1000)
    keys = [vk(1.52, 0.05, 0.05), vk(1.56, 0.052, 0.052)]
    for dz in (-0.105, -0.07, -0.02, 0.04, 0.09, 0.115, 0.1245):
        s = sqrt(max(1 - (dz / hc) ** 2, 0.0004))
        keys.append(vk(HC.z + dz, ha * s, hb * s, hb * s * 1.04, y=HC.y))
    skull.loft(keys, "night", sides=16, steps=3)
    skull.into(head_p)

    def face_y(x, z, off):
        arg = 1 - (x / (ha + off)) ** 2 - (z / (hc + off)) ** 2
        y = (hb + off) * sqrt(max(arg, 0.10))
        y += 0.036 * exp(-(x / 0.015) ** 2) * exp(-((z + 0.018) / 0.036) ** 2)          # a long straight nose
        y += 0.012 * exp(-((z - 0.046) / 0.015) ** 2) * (1 - exp(-(x / 0.012) ** 2))
        y += 0.013 * exp(-((abs(x) - 0.058) / 0.020) ** 2) * exp(-((z + 0.012) / 0.026) ** 2)   # high cheekbones
        y -= 0.008 * exp(-((abs(x) - 0.050) / 0.018) ** 2) * exp(-((z + 0.062) / 0.022) ** 2)   # hollow cheeks
        y -= 0.010 * exp(-((abs(x) - 0.046) / 0.024) ** 2) * exp(-((z - 0.022) / 0.016) ** 2)
        y += 0.018 * exp(-((z + 0.115) / 0.04) ** 2)
        return y

    def on_face(off):
        return lambda x, z, h: V(HC.x + x, HC.y + face_y(x, z, off) + h, HC.z + z)

    mask_p = Part("mask", "head", line=0.5, hard=0.0025, scale=sc, sharp=55.0)

    def mask_half(t):
        zs = [-0.162, -0.128, -0.078, -0.022, 0.03, 0.074, 0.100]
        ws = [0.003, 0.034, 0.072, 0.096, 0.108, 0.100, 0.070]
        return H.catmull(zs, t * 6.0), H.catmull(ws, t * 6.0)

    def mask_fn(u, v):
        z, w = mask_half(v)
        x = (2 * u - 1) * w
        return V(HC.x + x, HC.y + face_y(x, z, 0.012), HC.z + z)
    # one side of the face is in shadow: the moon has already taken that much
    sheet(mask_p, mask_fn, 18, 16, "ivory", "night", "gold", 0.016, HC,
          mat_fn=lambda u, v: "gold" if u < 0.10 + 0.20 * abs(2 * v - 1.05) ** 1.5 else None)
    feat = Part("mask_marks", "head", line=0.0, ao=0.3, scale=sc)
    for sx, tag in ((1, "R"), (-1, "L")):
        flip = lambda pts: [(sx * x, z) for x, z in (pts if sx > 0 else pts[::-1])]
        plate(feat, flip([(0.012, 0.010), (0.034, 0.042), (0.092, 0.060), (0.064, 0.018)]), on_face(0.0125), 0.003, "hollow", cuts=1)
        glow = Part("mask_eye_" + tag, "eye_" + tag, line=0.0, ao=0.0, scale=sc)
        plate(glow, flip([(0.032, 0.022), (0.044, 0.040), (0.072, 0.046), (0.055, 0.025)]), on_face(0.0155), 0.003, "corona_hot", cuts=0)
        bp = Part("mask_brow_" + tag, "brow_" + tag, line=0.3, hard=0.0015, scale=sc)
        plate(bp, flip([(0.012, 0.046), (0.016, 0.060), (0.110, 0.094), (0.098, 0.074), (0.044, 0.058)]), on_face(0.017), 0.011, "gold", cuts=1)
        plate(feat, flip([(0.050, -0.006), (0.056, 0.000), (0.062, -0.006), (0.056, -0.050)]), on_face(0.0125), 0.003, "gold", cuts=1)   # a gilt tear
    grin = Part("mask_grin", "mouth", line=0.0, ao=0.3, scale=sc)
    low = [(-0.084, -0.026), (-0.060, -0.074), (-0.028, -0.100), (0.0, -0.107), (0.028, -0.100), (0.060, -0.074), (0.084, -0.026)]
    up = [(0.052, -0.060), (0.026, -0.074), (0.0, -0.078), (-0.026, -0.074), (-0.052, -0.060)]
    plate(grin, low + up, on_face(0.0125), 0.003, "hollow", cuts=1)
    teeth = Part("mask_teeth", "mouth", line=0.0, ao=0.1, scale=sc)
    for x0 in (-0.046, -0.030, -0.014, 0.002, 0.018, 0.034):            # teeth; one is gold
        zt = lambda x: -0.0775 + 6.2 * x * x
        plate(teeth, [(x0 + 0.001, zt(x0) + 0.002), (x0 + 0.006, zt(x0 + 0.006) - 0.0105), (x0 + 0.011, zt(x0 + 0.012) + 0.002)], on_face(0.0145), 0.002, "gold" if x0 == 0.018 else "ivory", cuts=0)

    # the horns: one crescent moon worn on the brow, its points nearly meeting over the head
    horn = Part("horns", "head", line=0.55, scale=sc)
    for sx in (1, -1):
        pts = []
        for k in range(8):
            a = radians(-78 + 138 * k / 7.0)
            pts.append(V(sx * 0.158 * cos(a), 0.070 - 0.02 * k / 7.0, 1.868 + 0.150 * sin(a)))
        rad = [0.040, 0.043, 0.041, 0.036, 0.029, 0.021, 0.012, 0.0015]
        hl = Loft([(p, r, r * 0.85) for p, r in zip(pts, rad)], ref=V(0, 1, 0))
        hl.build(horn, "gold", sides=10, steps=4)
        for t in (1.2, 2.0, 2.8):           # engraved bands
            tube(horn, [hl.point(t, i * 2 * pi / 12, 0.001) for i in range(13)], [0.0045] * 13, "gold_dk", sides=5, steps=1)
    gem(horn, V(0, 0.142, 1.760), 0.020, 0.016, 0.034, "corona_hot")
    S.torus(horn, V(0, 0.128, 1.760), 0.030, 0.008, "gold", normal=V(0, 1, 0.3), sides=18, sec=6, squash=1.4)
    cowl = Part("cowl", "head", line=0.5, scale=sc)       # the hood edge the mask sits in
    pts = [V((ha + 0.022) * cos(a), HC.y + 0.030 - 0.018 * sin(a), HC.z - 0.010 + (hc + 0.020) * sin(a)) for a in [radians(-62 + 304 * i / 24) for i in range(25)]]
    tube(cowl, pts, [0.006] + [0.0125] * 23 + [0.006], "night_lite", sides=7, steps=1)

    # ======================================================== THE BLACK SUN (behind the head)
    H.group("prop")
    DC = V(0, -0.205, 1.775)
    DN = V(0, -1, 0.16).normalized()         # leans back a little
    E1 = V(1, 0, 0)
    E2 = E1.cross(DN).normalized()
    if E2.z < 0:
        E2 = -E2
    R = 0.232
    sun = Part("sun", "head", line=0.6)

    def dish(u, v):
        a = 2 * pi * u
        r = R * v
        return DC + (E1 * cos(a) + E2 * sin(a)) * r + DN * (0.030 * (1 - v * v))
    sheet(sun, dish, 40, 5, "night", "night", "gold", 0.020, DC - DN, closed_u=True)
    S.torus(sun, DC, R + 0.006, 0.015, "corona_hot", normal=DN, sides=44, sec=8)
    S.torus(sun, DC + DN * 0.014, R - 0.024, 0.0045, "gold", normal=DN, sides=40, sec=5)
    # the diamond ring: the last bead of sunlight on the edge
    BD = DC + (E1 * cos(radians(38)) + E2 * sin(radians(38))) * (R + 0.008)
    gem(sun, BD + DN * 0.010, 0.034, 0.030, 0.034, "corona_hot", fwd=DN)
    # craters, just catching the light
    for cx, cy, cr in ((-0.085, 0.045, 0.040), (0.045, -0.085, 0.030), (0.075, 0.070, 0.022), (-0.045, -0.105, 0.018), (-0.01, 0.13, 0.024)):
        h = 0.030 * (1 - (cx * cx + cy * cy) / (R * R))
        S.torus(sun, DC + E1 * cx + E2 * cy + DN * (h + 0.001), cr, 0.0045, "night_lite", normal=DN, sides=16, sec=5)
    # the yoke that carries it
    tube(sun, [V(0, -0.085, 1.60), V(0, -0.15, 1.62), DC - DN * 0.02 + E2 * -0.10], [0.022, 0.018, 0.014], "gold_dk", sides=7, steps=2)

    def flame(part, a, ln, w, curl, mat, r0, back=0.0):
        """One tongue of the corona, standing on the ring."""
        d = E1 * cos(a) + E2 * sin(a)
        s = -E1 * sin(a) + E2 * cos(a)
        b = DC + d * r0 - DN * back
        pts = [b, b + d * ln * 0.28 + s * curl * 0.25, b + d * ln * 0.58 + s * curl * 0.05, b + d * ln * 0.82 - s * curl * 0.55, b + d * ln - s * curl * 1.5]
        rad = [w * 0.8, w, w * 0.72, w * 0.36, 0.001]
        Loft([(p, r_ * 0.40, r_) for p, r_ in zip(pts, rad)], ref=s).build(part, mat, sides=8, steps=3)

    S.piece("corona", "head", DC)
    cor = Part("corona", "head", line=0.45, ao=0.0)
    for k in range(16):
        a = 2 * pi * (k + 0.5) / 16
        big = (1.0, 0.62, 0.86, 0.55)[k % 4]
        flame(cor, a, 0.190 * big, 0.046 * (0.6 + 0.4 * big), 0.034 * (1 if k % 2 else -1), "corona", R + 0.002)
        flame(cor, a + 0.02, 0.100 * big, 0.024, 0.014 * (1 if k % 2 else -1), "corona_hot", R + 0.004, back=-0.012)
    S.piece("orrery", "head", DC)
    orr = Part("orrery", "head", line=0.35)
    S.torus(orr, DC, R + 0.090, 0.0052, "gold", normal=DN, sides=52, sec=5, arc=(0.35, 2 * pi - 0.35))
    orr.merge(H.ball_bm(DC + E1 * (R + 0.090), 0.030, "crimson", sides=12))
    S.torus(orr, DC + E1 * (R + 0.090), 0.042, 0.004, "gold", normal=(DN + E2 * 0.7), sides=18, sec=5)
    orr.merge(H.ball_bm(DC + (E1 * cos(2.4) + E2 * sin(2.4)) * (R + 0.090), 0.014, "corona_hot", sides=8))

    # ======================================================== ARMS
    H.group("arms")
    for sx, tag in ((1, "R"), (-1, "L")):
        X = sx * SHX
        w_arm = H.w_z([("forearm_" + tag, 0), ("upper_arm_" + tag, 1.20)], soft=0.05)
        arm = Clay(voxel=0.009, smooth_iters=5, tris=1500)
        arm.loft([vk(1.525, 0.02, 0.02, x=X), vk(1.50, 0.060, 0.062, x=X), vk(1.45, 0.074, 0.078, x=X + sx * 0.004), vk(1.37, 0.066, 0.071, x=X + sx * 0.004),
                  vk(1.28, 0.052, 0.056, x=X), vk(1.20, 0.047, 0.050, x=X), vk(1.13, 0.053, 0.056, x=X), vk(1.03, 0.043, 0.044, x=X),
                  vk(0.955, 0.035, 0.037, x=X), vk(0.93, 0.02, 0.02, x=X)], "night", sides=16, steps=4)
        arm_p = Part("arm_" + tag, w_arm, line=0.55, paint=lambda co: 0.28 * exp(-((co.z - 1.20) / 0.03) ** 2) * smooth(-0.02, 0.03, co.y)
                     + 0.2 * exp(-((co.z - 1.33) / 0.022) ** 2))
        arm.into(arm_p)
        AS = Surf(arm, centre=V(X, 0, 0))
        at = Part("arm_seam_" + tag, w_arm, line=0.25)
        pts = [AS.hit(pi / 2 - sx * (pi / 2 + 0.25 * sin(k * 0.9)), lerp(1.42, 1.15, k / 7.0), 0.004) for k in range(8)]
        tube(at, pts, [0.003] + [0.0075] * 6 + [0.003], "gold", sides=6, steps=2)
        # cuff: a flared gold gauntlet, sun-ray points toward the elbow
        cf = Part("cuff_" + tag, "forearm_" + tag, line=0.5)

        def cuff(u, v, X=X):
            a = 2 * pi * u
            pk = (0.5 + 0.5 * cos(a * 5)) ** 1.5
            z = lerp(0.968, 1.060 + 0.060 * pk, v)
            r = 0.050 + 0.030 * v ** 1.4
            return V(X + r * cos(a), r * 1.06 * sin(a), z)
        sheet(cf, cuff, 30, 4, "night", "crimson", "gold", 0.011, V(X, 0, 1.0), closed_u=True,
              mat_fn=lambda u, v: "gold" if v > 0.74 else None)
        CL = Loft([vk(1.00, 0.050, 0.053, x=X), vk(0.95, 0.050, 0.053, x=X)])
        H.loft_band(cf, CL, 0.960, 0.992, "gold", th=0.011, sides=18, off=0.002)
        hj, hand_p = H.hand2(tag, J["hand_" + tag].copy(), sx, "night", "night", scale=HAND_SCALE, curl=0.12, thick=1.04, line=0.4)
        hard = Part("handguard_" + tag, "hand_" + tag, line=0.35, hard=0.002)
        kg = hj["knuckle"] + V(sx * 0.02 * HAND_SCALE, 0, 0.04 * HAND_SCALE)
        hard.merge(H.ball_bm(kg, 0.044 * HAND_SCALE, "gold", squash=(0.28, 1.05, 0.85), sides=8))
        noz = Part("nozzle_" + tag, "hand_" + tag, line=0.0, ao=0.0)
        pc = hj["palm"]
        Loft([(pc + V(sx * 0.012, 0, 0), 0.034, 0.034), (pc - V(sx * 0.004, 0, 0), 0.03, 0.03), (pc - V(sx * 0.008, 0, 0), 0.012, 0.012)],
             ref=V(0, 0, 1)).build(noz, "corona_hot", sides=12, steps=1)

    # ======================================================== LEGS
    H.group("legs")
    for sx, tag in ((1, "R"), (-1, "L")):
        X = J["thigh_" + tag].x
        w_leg = H.w_z([("shin_" + tag, 0), ("thigh_" + tag, 0.52)], soft=0.06)
        leg = Clay(voxel=0.01, smooth_iters=5, tris=2200)
        leg.loft([vk(1.03, 0.03, 0.03, x=X), vk(0.995, 0.080, 0.088, x=X), vk(0.92, 0.103, 0.110, 0.114, x=X + sx * 0.006),
                  vk(0.78, 0.092, 0.102, 0.098, x=X + sx * 0.004), vk(0.62, 0.070, 0.077, x=X), vk(0.52, 0.057, 0.065, 0.06, x=X),
                  vk(0.46, 0.056, 0.058, 0.066, x=X), vk(0.40, 0.03, 0.03, x=X)], "night", sides=16, steps=4)
        leg.loft([vk(0.475, 0.04, 0.04, x=X), vk(0.45, 0.076, 0.078, 0.084, x=X), vk(0.36, 0.076, 0.071, 0.097, x=X), vk(0.24, 0.062, 0.061, 0.073, x=X),
                  vk(0.13, 0.053, 0.057, 0.057, x=X), vk(0.07, 0.05, 0.05, x=X)], "night_lite", sides=16, steps=4)
        leg_p = Part("leg_" + tag, w_leg, line=0.6, paint=lambda co, X=X, sx=sx: 0.24 * exp(-((co.z - 0.52) / 0.035) ** 2) * smooth(0.02, -0.03, co.y)
                     + 0.2 * smooth(0.02, -0.05, (co.x - X) * sx) * smooth(0.5, 0.9, co.z) + 0.2 * exp(-((co.z - 0.30) / 0.03) ** 2))
        leg.into(leg_p)
        LS = Surf(leg, centre=V(X, 0, 0))
        st = Part("leg_seam_" + tag, w_leg, line=0.25)
        out = 0.0 if sx > 0 else pi
        for d_, z_a, z_b in ((0.0, 0.97, 0.53), (0.55, 0.90, 0.56)):       # molten seams down the outside of the thigh
            pts = [LS.hit(out + sx * d_ * (1 - 0.6 * k / 7.0) + sx * 0.10 * sin(k * 1.1), lerp(z_a, z_b, k / 7.0), 0.004) for k in range(8)]
            tube(st, pts, [0.003] + [0.0085 if d_ == 0 else 0.0055] * 6 + [0.003], "gold", sides=6, steps=2)
        cuf = Part("bootcuff_" + tag, "shin_" + tag, line=0.55)

        def boot(u, v, X=X):
            a = 2 * pi * u
            pk = (0.5 + 0.5 * cos(a * 5 - pi / 2)) ** 1.5
            front = 0.5 + 0.5 * sin(a)
            h = 0.085 + 0.060 * pk + 0.070 * front ** 2
            r = 0.076 + 0.058 * v ** 1.5
            x = r * cos(a)
            d = -x if X > 0 else x                          # toward the other leg: eased off before the cuffs meet
            room = abs(X) - 0.018
            if d > room:
                x *= (room + 0.006 * (1.0 - exp(-(d - room) / 0.006))) / d
            return V(X + x, -0.006 + r * 1.06 * sin(a), 0.378 + h * v)
        sheet(cuf, boot, 30, 4, "gold", "crimson", "corona_hot", 0.013, V(X, 0, 0.47), closed_u=True,
              mat_fn=lambda u, v: "gold_dk" if v < 0.26 else None)
        # the boot: gold sole line, and the toe curling up into a gold crescent
        ft = Clay(voxel=0.0075, smooth_iters=4, tris=1200)
        ft.loft([(V(X, -0.10, 0.05), 0.014, 0.014), (V(X, -0.082, 0.055), 0.046, 0.052, 0.054), (V(X, -0.012, 0.07), 0.058, 0.08, 0.07),
                 (V(X, 0.075, 0.052), 0.066, 0.054, 0.052), (V(X, 0.165, 0.04), 0.058, 0.04, 0.04), (V(X, 0.235, 0.044), 0.036, 0.03, 0.03),
                 (V(X, 0.270, 0.066), 0.016, 0.016)], "night_lite", sides=14, steps=3, ref=V(0, 0, 1))
        ft.loft([(V(X, 0.18, 0.040), 0.02, 0.02), (V(X, 0.205, 0.043), 0.050, 0.039), (V(X, 0.25, 0.052), 0.036, 0.032), (V(X, 0.292, 0.085), 0.021, 0.021),
                 (V(X, 0.300, 0.128), 0.013, 0.013), (V(X, 0.276, 0.160), 0.003, 0.003)], "gold", sides=12, steps=3, ref=V(0, 0, 1))
        ft.ball(V(X, -0.07, 0.03), 0.042, "gold", squash=(1.0, 1.0, 0.8))
        ft_p = Part("foot_" + tag, "foot_" + tag, line=0.6)
        ft.into(ft_p)
        ank = Part("anklet_" + tag, "shin_" + tag, line=0.4)
        S.torus(ank, V(X, 0, 0.125), 0.060, 0.008, "gold", normal=V(0, 0, 1), sides=20, sec=6, squash=1.05)

    # ======================================================== CAPE
    # from shoulder to shoulder, night outside, sunset inside. It rides the hero's own four cape
    # chains: each spot follows the chain it is nearest to, bending at that chain's own joints.
    H.group("back")
    A0, A1, ZT = radians(150), radians(390), 1.515
    TIPS = [0.62, 0.40, 0.40, 0.66]

    def hem(u):
        x = H.clamp01(u) * 4
        k = min(int(x), 3)
        t = x - k
        up = abs(2 * t - 1) ** 1.5
        if (k == 0 and t < 0.5) or (k == 3 and t > 0.5):
            up *= 0.3
        return TIPS[k] + (ZT - TIPS[k]) * 0.16 * up

    def cape_fn(u, v):
        a = lerp(A0, A1, u)
        zh = hem(u)
        sc_ = 1.0 + 0.30 * v ** 1.1
        k = min(v / 0.10, 1.0)
        sc_ *= 1.0 - 0.36 * (1 - k * k * (3 - 2 * k))
        sc_ *= 1.0 + (0.035 * sin(u * 8 * pi + 1.0) + 0.030 * sin(u * 16 * pi)) * v
        return V(0.262 * sc_ * cos(a), 0.160 * sc_ * sin(a) - 0.05 * v, ZT - v * (ZT - zh))

    order = ["cape_4", "cape_3", "cape_2", "cape_1"]      # from her right round the back to her left
    if J["cape_1a"].x > J["cape_4a"].x:
        order = order[::-1]
    # angle order of the sheet: 150 deg (left front) -> 270 (back) -> 390 (right front)
    order = sorted(["cape_1", "cape_2", "cape_3", "cape_4"], key=lambda n: J[n + "a"].x)

    def w_cape(co):
        a = atan2((co.y + 0.02) / 0.16, co.x / 0.262)
        while a < A0 - 0.5:
            a += 2 * pi
        x = H.clamp01((a - A0) / (A1 - A0)) * 4 - 0.5
        k = max(0, min(int(x) if x > 0 else 0, 2))
        t = smooth(0.15, 0.85, x - k)
        w = {}
        for kk, amt in ((k, 1 - t), (k + 1, t)):
            if amt <= 0:
                continue
            n = order[kk]
            zb, zc = J[n + "b"].z, J[n + "c"].z
            s1 = smooth(zb + 0.07, zb - 0.07, co.z)
            s2 = smooth(zc + 0.07, zc - 0.07, co.z)
            for b_, q in (("a", 1 - s1), ("b", s1 * (1 - s2)), ("c", s1 * s2)):
                w[n + b_] = w.get(n + b_, 0.0) + amt * q
        return w
    cape = Part("cape", w_cape, line=0.6, ao=0.45, paint=lambda co: 0.30 * (0.5 + 0.5 * cos(atan2(co.y, co.x) * 12)) ** 3 * smooth(1.5, 0.8, co.z))
    sheet(cape, cape_fn, 40, 16, "night", "crimson", "gold", 0.014, V(0, 0, 0.9),
          mat_fn=lambda u, v: "night_lite" if 0.86 < v < 0.93 else None)
    # lining panels: the sunset deepens toward the hem
    def lining(u, v):
        p = cape_fn(u, lerp(0.56, 0.985, v))
        return p - V(p.x, p.y + 0.03, 0).normalized() * 0.018
    sheet(Part("lining", w_cape, line=0.0, ao=0.3), lining, 40, 6, "dusk", "dusk", "dusk", 0.003, V(0, 0, 0.9))
    # the night sky on its back: a wide ray of gold stitching and a scatter of stars
    sky = Part("stars", w_cape, line=0.0, ao=0.2)

    def on_cape(u, v, h=0.004):
        p = cape_fn(u, v)
        return p + V(p.x, p.y * 1.6, 0).normalized() * h
    for k, (u0, v1) in enumerate(((0.30, 0.62), (0.40, 0.74), (0.50, 0.80), (0.60, 0.74), (0.70, 0.62))):
        tube(sky, [on_cape(lerp(0.5, u0, 0.35 + 0.65 * t / 6.0), lerp(0.20, v1, t / 6.0)) for t in range(7)], [0.006, 0.0055, 0.005, 0.0045, 0.004, 0.003, 0.001], "gold", sides=5, steps=1)
    for u0, v0, r in ((0.35, 0.34, 9), (0.44, 0.52, 7), (0.57, 0.40, 10), (0.66, 0.55, 8), (0.28, 0.50, 6), (0.50, 0.66, 8), (0.74, 0.36, 7), (0.38, 0.70, 7),
                      (0.62, 0.72, 6), (0.20, 0.30, 7), (0.82, 0.52, 6), (0.24, 0.68, 6), (0.77, 0.68, 6)):
        q = on_cape(u0, v0, 0.003)
        gem(sky, q, 0.0011 * r * 1.3, 0.005, 0.0011 * r * 1.9, "corona_hot" if r > 7 else "gold", fwd=V(q.x, q.y * 1.6, 0))
    yoke = Part("yoke", "torso", line=0.45)          # a gold chain of little moons holds it on, front to back
    pts = [cape_fn(u / 20.0, 0.035) + V(0, 0, 0.012) for u in range(21)]
    tube(yoke, pts, [0.010] * 21, "gold", sides=6, steps=1)
    for sx in (1, -1):
        c = V(sx * 0.150, 0.098, 1.462)
        stud(yoke, c, 0.032, "night", fwd=V(sx * 0.3, 1, 0.2), h=0.014)
        S.torus(yoke, c, 0.032, 0.007, "gold", normal=V(sx * 0.3, 1, 0.2), sides=16, sec=6)
    pts = [V(lerp(-0.14, 0.14, k / 8.0), 0.0, 0) for k in range(9)]
    tube(yoke, [TS.hit(pi / 2 - radians(44) + radians(88) * k / 8.0, 1.455 - 0.040 * sin(pi * k / 8.0), 0.016) for k in range(9)], [0.006] * 9, "gold", sides=5, steps=1)

    # ======================================================== COAT TAILS: short rays below the belt
    H.group("cloth")
    H.drape("tails", ["tail_1", "tail_2", "tail_3", "tail_4"], "pelvis", radians(146), radians(394), 1.04,
            [0.76, 0.60, 0.58, 0.78], lambda a, v: (V(0, 0, 0), 0.160, 0.124),
            ("night", "dusk", "gold", "gold", "night"), th=0.014, notch=0.66, flare=0.35, back_shift=0.02, bands=(0.70, 0.80), per=8, nv=8)

    hero_sides.keep_apart()
    return S.finish("totality")


if __name__ == "__main__":
    build()

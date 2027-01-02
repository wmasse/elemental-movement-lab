# Builds the parts of Ilse's legendary skin "Winding Down" -> assets/skins/winding_down/winding_down.glb
#
#   blender.exe --background --python tools/skin_winding_down_build.py -- [preview_dir] [--noexport]
#
# A music-box dancer whose key is still turning; nobody is turning it. Porcelain body with brass ball
# joints, a cracked painted face with its eyes closed, black laced bodice, pleated ruff, a stiff
# three-layer tutu, black ribbon tails lined with the checkerboard of her dance floor, and the big
# brass key in her back (a loose piece: scripts/skins/ice/winding_down/rig.gd turns it).
# Keeps of Ilse: the tall needle, blades, the frosted leading hand, the long split tails.
import os, sys
from math import sin, cos, pi, radians, sqrt, exp, atan2
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import skin_lib as S
import hero_sides
import hero_lib as H
from hero_lib import V, vk, smooth, lerp, Loft, Clay, Surf, Part, Rig, sheet, tube, gem, stud, plate

PAL = {
    "bone": "#f3ece0",          # glazed porcelain
    "bone_shade": "#d8cbbb",    # bisque: neck, joints' sockets
    "black": "#1d1a26",         # satin
    "black_lite": "#3a3549",    # its sheen: boning, soles
    "mint": "#8fe0c4",
    "mint_hot": "#b6ffe2",      # lit from inside
    "brass": "#d9a13a",
    "brass_dk": "#94642a",
    "blush": "#ee8f93",
    "lips": "#c8394f",
    "paint": "#2a2230",         # painted lines and cracks
    "hollow": "#0b0911",        # what is behind the porcelain
}
HEAD_SCALE, HAND_SCALE = 1.24, 1.32      # as on the hero: the eyes and the hands must sit where hers do


def w_torso():
    return H.w_z([("pelvis", 0), ("spine", 1.09), ("chest", 1.30)], soft=[0, 0.06, 0.07])


def build():
    J = S.begin("ice", PAL, "wd_")
    HEAD = J["head"]
    SHX, SH_Z, EL_Z, WR_Z = J["arm_u_R"].x, J["arm_u_R"].z, J["arm_l_R"].z, J["hand_R"].z
    HIPX, KNEE_Z = J["leg_u_R"].x, J["leg_l_R"].z

    # ======================================================== TORSO
    H.group("torso")
    body = Clay(voxel=0.010, smooth_iters=5, tris=3600)
    body.loft([vk(0.86, 0.03, 0.03), vk(0.90, 0.118, 0.09, 0.106), vk(0.96, 0.142, 0.1, 0.12),
               vk(1.03, 0.122, 0.088, 0.096), vk(1.10, 0.09, 0.072, 0.070), vk(1.18, 0.104, 0.084, 0.078),
               vk(1.28, 0.135, 0.11, 0.094, y=0.004), vk(1.36, 0.152, 0.118, 0.1, y=0.006),
               vk(1.43, 0.155, 0.1, 0.096, y=0.004), vk(1.48, 0.104, 0.078, 0.084), vk(1.52, 0.046, 0.044, 0.048),
               vk(1.60, 0.040, 0.040, 0.042), vk(1.63, 0.03, 0.03)], "bone", sides=22, steps=4)
    for sx in (1, -1):
        body.ball(V(sx * 0.066, 0.078, 1.345), 0.055, "bone", squash=(1.0, 0.75, 0.95))
        body.ball(V(sx * 0.165, 0.0, 1.45), 0.05, "bone", squash=(1.0, 0.95, 0.9))
    torso_p = Part("torso", w_torso(), line=0.55)
    body.into(torso_p)
    TS = Surf(body)
    # collarbones: two painted hairlines
    for sx in (1, -1):
        tube(torso_p, [TS.hit(radians(90 - sx * a), 1.452 + 0.014 * k, 0.001) for k, a in enumerate((16, 34, 52))], [0.003, 0.006, 0.003], "bone_shade", sides=5, steps=2)

    # the bodice: heart neckline in front, low scoop behind (the keyhole plate fills it)
    def top(a):
        f = sin(a)
        x = abs(cos(a))
        if f > 0:
            return 1.355 + 0.045 * exp(-((x - 0.42) / 0.3) ** 2) - 0.012 * exp(-(x / 0.10) ** 2) - 0.02 * smooth(0.75, 1.0, x)
        return 1.345 - 0.02 * (-f)

    def low(a):
        return 1.045 - 0.085 * max(0.0, sin(a)) ** 8 - 0.05 * max(0.0, -sin(a)) ** 8      # basque points

    def bodice_fn(u, v):
        a = 2 * pi * u + pi / 2
        return TS.hit(a, lerp(low(a), top(a), v), 0.012 + 0.004 * sin(pi * v))
    bod = Part("bodice", w_torso(), line=0.6)
    sheet(bod, bodice_fn, 48, 14, "black", "black_lite", "mint", 0.012, V(0, 0, 1.2), closed_u=True, relax=1,
          mat_fn=lambda u, v: "black_lite" if abs(u - 0.5) > 0.465 else None)        # the lighter panel under the lacing
    # boning: raised satin ribs
    for d in (24, 46, 68, 112, 134, 156, -24, -46, -134, -156):
        a = radians(90 + d)
        pts = [TS.hit(a + radians(-d * 0.10) * (1 - t), lerp(low(a) + 0.01, top(a) - 0.008, t), 0.019) for t in (0, .25, .5, .75, 1)]
        tube(bod, pts, [0.004, 0.006, 0.006, 0.006, 0.004], "black_lite", sides=6, steps=2)
    # mint edging on the neckline
    edge = Part("bodice_edge", w_torso(), line=0.4)
    n = 48
    ring = [TS.hit(2 * pi * i / n, top(2 * pi * i / n) + 0.003, 0.02) for i in range(n + 1)]
    tube(edge, ring, [0.0085] * (n + 1), "mint", sides=6, steps=1)
    # the lacing: brass eyelets, crossing mint ribbon and a small bow
    lace = Part("lacing", w_torso(), line=0.35)
    rows = [1.085 + 0.043 * i for i in range(6)]
    for i, z in enumerate(rows):
        for sx in (1, -1):
            stud(lace, TS.hit(radians(90 - sx * 13), z, 0.024), 0.0075, "brass", fwd=V(sx * 0.2, 1, 0), h=0.005)
    for a, b in zip(rows, rows[1:]):
        for sx in (1, -1):
            tube(lace, [TS.hit(radians(90 - sx * 13), a, 0.026), TS.hit(radians(90), (a + b) / 2, 0.033 if sx > 0 else 0.028),
                        TS.hit(radians(90 + sx * 13), b, 0.026)], [0.0055, 0.0055, 0.0055], "mint", sides=6, steps=2, flat=0.6)
    bow = TS.hit(radians(90), 1.325, 0.036)
    for sx in (1, -1):
        tube(lace, [bow, bow + V(sx * 0.03, 0.006, 0.022), bow + V(sx * 0.052, 0.0, 0.006), bow + V(sx * 0.03, 0.004, -0.008), bow],
             [0.005, 0.01, 0.011, 0.01, 0.005], "mint", sides=6, steps=3, flat=0.5)
        tube(lace, [bow, bow + V(sx * 0.014, 0.004, -0.03), bow + V(sx * 0.026, 0.0, -0.06)], [0.005, 0.007, 0.004], "mint", sides=6, steps=2, flat=0.5)
    gem(lace, bow + V(0, 0.01, 0.002), 0.011, 0.008, 0.013, "brass", fwd=V(0, 1, 0))
    # keyhole plate in the back, riveted
    KY = 1.255
    K0 = TS.hit(radians(-90), KY, 0.0)
    kp = Part("keyplate", "chest", line=0.5, hard=0.002)
    S.lathe(kp, [(0, 0.05), (0.55, 0.056), (0.8, 0.05), (0.82, 0.036), (1.0, 0.033)], "brass_dk", K0 + V(0, 0.012, 0), K0 + V(0, -0.045, 0), sides=20,
            mat_fn=lambda t: "brass" if t > 0.5 else None)
    for k in range(6):
        a = 2 * pi * (k + 0.5) / 6
        stud(kp, K0 + V(0.045 * cos(a), -0.021, 0.045 * sin(a)), 0.006, "brass", fwd=V(0, -1, 0), h=0.005)

    # ======================================================== BACK: the ruff, and the key
    H.group("back")
    ruff = Part("ruff", H.w_mix(H.w_one("chest"), H.w_one("head"), lambda co: 0.35 * smooth(1.50, 1.56, co.z)), line=0.5, ao=0.55)
    S.ring_sheet(ruff, 0.052, 0.150, 1.512, ("mint", "mint", "brass"), pleats=17, per=6, rows=3, amp=0.016, droop=0.016, th=0.006, centre=(0, -0.004), phase=0.6)
    S.ring_sheet(ruff, 0.048, 0.168, 1.545, ("bone", "bone_shade", "mint"), pleats=19, per=6, rows=3, amp=0.019, droop=0.01, th=0.007, centre=(0, -0.004))
    H.band(ruff, lambda a: (V(0.05 * cos(a), -0.002 + 0.05 * sin(a), 1.562), V(cos(a), sin(a), 0)), "black", 0.02, 0.008, sides=20)
    gem(ruff, V(0, 0.060, 1.562), 0.013, 0.01, 0.016, "mint_hot")

    P = K0 + V(0, -0.045, 0)
    S.piece("key", "chest", P)
    key = Part("key", "chest", line=0.65, ao=0.5)
    S.lathe(key, [(0, 0.019), (0.12, 0.019), (0.14, 0.026), (0.2, 0.026), (0.22, 0.017), (0.62, 0.014), (0.64, 0.024), (0.72, 0.026), (0.80, 0.018), (1.0, 0.016)],
            "brass", P, P + V(0, -0.155, 0), sides=14, mat_fn=lambda t: "brass_dk" if 0.14 < t < 0.2 else None)
    C = P + V(0, -0.15, 0)
    for sx in (1, -1):      # the two big loops, each with a smaller ring and a mint drop inside
        S.torus(key, C + V(sx * 0.098, 0, 0), 0.074, 0.0175, "brass", normal=V(0, 1, 0), sides=28, sec=10, squash=1.08)
        S.torus(key, C + V(sx * 0.098, 0, 0), 0.052, 0.006, "brass_dk", normal=V(0, 1, 0), sides=24, sec=6, squash=1.08)
        gem(key, C + V(sx * 0.188, 0, 0), 0.02, 0.016, 0.02, "brass", fwd=V(0, -1, 0))
    gem(key, C + V(0, -0.02, 0), 0.03, 0.02, 0.03, "mint_hot", fwd=V(0, -1, 0))
    stud(key, C + V(0, 0, 0.034), 0.017, "brass", fwd=V(0, 0, 1))
    stud(key, C + V(0, 0, -0.034), 0.017, "brass", fwd=V(0, 0, 1))

    # ======================================================== HEAD
    H.group("head")
    sc = (HEAD, HEAD_SCALE)
    HC = V(0, 0.012, 1.672)
    ha, hb, hc = 0.084, 0.10, 0.118
    head_p = Part("head", "head", line=0.55, scale=sc)
    skull = Clay(voxel=0.0075, smooth_iters=4, tris=3000)
    keys = [vk(1.535, 0.036, 0.036), vk(1.57, 0.036, 0.037), vk(1.585, 0.036, 0.04, y=0.004)]
    for dz, kx, ky in ((-0.108, 0.55, 1.10), (-0.085, 0.76, 1.05), (-0.05, 0.93, 1.0), (0.0, 1.0, 1.0), (0.05, 1.0, 1.0), (0.09, 1.0, 1.0), (0.116, 1.0, 1.0)):
        s = sqrt(max(1 - (dz / hc) ** 2, 0.03))
        keys.append(vk(HC.z + dz, ha * (s if dz > 0 else max(s, 0.62)) * kx, hb * (s if dz > 0 else max(s, 0.66)) * ky * 0.97, hb * s * 1.02, y=HC.y))
    skull.loft(keys, "bone", sides=20, steps=3)
    for sx in (1, -1):
        skull.ball(HC + V(sx * 0.04, 0.066, -0.036), 0.032, "bone", squash=(1.05, 0.72, 0.95))       # cheeks
        skull.ball(HC + V(sx * 0.034, 0.075, 0.004), 0.021, "bone", squash=(1.15, 0.72, 0.8))         # closed lids
    skull.loft([(HC + V(0, 0.088, 0.018), 0.007, 0.007), (HC + V(0, 0.101, -0.012), 0.0095, 0.009), (HC + V(0, 0.107, -0.03), 0.0105, 0.009),
                (HC + V(0, 0.096, -0.038), 0.008, 0.005)], "bone", sides=10, steps=3, ref=V(1, 0, 0))    # nose
    skull.ball(HC + V(0, 0.084, -0.062), 0.0165, "bone", squash=(1.25, 0.6, 0.75))                       # mouth
    skull.ball(HC + V(0, 0.070, -0.094), 0.022, "bone", squash=(1.2, 0.8, 0.8))                          # chin
    skull.into(head_p)
    FS = Surf(skull, centre=V(0, HC.y, 0))

    def on(x, z, h):       # a point of the face, seen from the front
        for cl in (skull,):
            loc, nrm, idx, d = cl.bvh.ray_cast(V(x, HC.y + 0.5, HC.z + z), V(0, -1, 0), 1.0)
            if loc is not None:
                return loc + V(nrm.x * 0.4, 1, nrm.z * 0.4).normalized() * h
        return V(x, HC.y, HC.z + z)

    # The eyes are painted shut; in her ultimate and for the last turn of the intro they open
    # (rig.gd): "lids" is the closed line with its lashes, "eye_L/R" the lit eye with a keyhole in it.
    for sx, tag in ((1, "L"), (-1, "R")):
        ex, ez = sx * 0.035, 0.002
        pv = HEAD + (on(ex, ez, 0.0) - HEAD) * HEAD_SCALE
        S.piece("eye_" + tag, "head", pv)
        eye = Part("open_eye_" + tag, "head", line=0.0, ao=0.0, scale=sc)

        def almond(rx, up, down, lift=0.0):        # the outer corner sits higher
            out = []
            for k in range(20):
                a = 2 * pi * k / 20
                c, s = cos(a), sin(a)
                out.append((ex + rx * c, ez + (up if s > 0 else down) * s * (1 - 0.25 * abs(c)) + 0.16 * sx * rx * c + lift))
            return out
        disc = lambda x, z, r, n=18: [(x + r * cos(2 * pi * k / n), z + r * sin(2 * pi * k / n)) for k in range(n)]
        plate(eye, almond(0.0285, 0.0245, 0.0205), on, 0.0036, "hollow", cuts=1)
        plate(eye, almond(0.0235, 0.0190, 0.0160), on, 0.0050, "mint_hot", cuts=1)
        plate(eye, disc(ex, ez + 0.0045, 0.0052, 12), on, 0.0064, "hollow", cuts=0)
        plate(eye, [(ex - 0.0018, ez + 0.004), (ex - 0.0042, ez - 0.0105), (ex + 0.0042, ez - 0.0105), (ex + 0.0018, ez + 0.004)], on, 0.0064, "hollow", cuts=0)
        top = [(ex + 0.0300 * cos(a), ez + 0.0255 * sin(a) * (1 - 0.25 * abs(cos(a))) + 0.16 * sx * 0.03 * cos(a)) for a in [pi * k / 8 for k in range(9)]]
        S.line_on(eye, top, 0.0036, "paint", on, 0.0060)
        for a, ln in ((0.35, 0.020), (0.75, 0.018), (1.15, 0.014)):       # lashes, fanned to the outside
            x, z = ex + sx * 0.030 * cos(a), ez + 0.0255 * sin(a) * (1 - 0.25 * cos(a)) + 0.16 * 0.03 * cos(a)
            S.line_on(eye, [(x, z), (x + sx * ln * 0.5 * cos(a), z + ln * 0.45 * sin(a + 0.2)), (x + sx * ln * cos(a), z + ln * sin(a + 0.35))], 0.0023, "paint", on, 0.0056)
    S.piece("lids", "head", HEAD + (on(0.035, 0.002, 0.0) - HEAD) * HEAD_SCALE)
    lids = Part("lids", "head", line=0.0, ao=0.2, scale=sc)
    H.group("head")
    paint = Part("face_paint", "head", line=0.0, ao=0.2, scale=sc)
    for sx in (1, -1):
        lid = [(sx * (0.012 + 0.0115 * k), 0.002 - 0.0125 * sin(pi * (k + 0.3) / 4.6) + 0.002 * k) for k in range(5)]
        S.line_on(lids, lid, 0.0036, "paint", on, 0.0022)
        for k, (dx, dz) in enumerate(((0.008, -0.017), (0.013, -0.015), (0.017, -0.011), (0.0185, -0.004))):       # lashes
            x, z = lid[1 + min(k, 3)]
            S.line_on(lids, [(x, z), (x + sx * dx * 0.55, z + dz * 0.7), (x + sx * dx, z + dz)], 0.0021, "paint", on, 0.0022)
        S.line_on(paint, [(sx * 0.014, 0.034), (sx * 0.03, 0.045), (sx * 0.05, 0.043), (sx * 0.06, 0.034)], 0.0024, "paint", on, 0.002)      # brow, a little worried
        S.line_on(paint, [(sx * 0.016, 0.014), (sx * 0.034, 0.0215), (sx * 0.054, 0.013)], 0.0016, "mint", on, 0.002)                     # lid paint
        circ = [(sx * 0.047 + 0.0155 * cos(2 * pi * k / 14), -0.034 + 0.0145 * sin(2 * pi * k / 14)) for k in range(14)]
        plate(paint, circ, lambda x, z, h: on(x, z, h * 0.6), 0.002, "blush", cuts=0)
    lipu = [(-0.0125, -0.061), (-0.006, -0.0555), (0.0, -0.058), (0.006, -0.0555), (0.0125, -0.061), (0.0, -0.0635)]
    lipl = [(0.0095, -0.0635), (0.0, -0.0655), (-0.0095, -0.0635), (-0.005, -0.0715), (0.0, -0.073), (0.005, -0.0715)][::-1]
    plate(paint, lipu[::-1], lambda x, z, h: on(x, z, h), 0.0026, "lips", cuts=0)
    plate(paint, lipl[::-1], lambda x, z, h: on(x, z, h), 0.0028, "lips", cuts=0)
    plate(paint, [(-0.005 + 0.0, 0.074), (0.0, 0.064), (0.005, 0.074), (0.0, 0.088)], lambda x, z, h: on(x, z, h), 0.002, "mint", cuts=0)   # forehead mark
    # the cracks: from a missing shard at the left temple down across the closed eye
    hole = [(-0.066, 0.040), (-0.046, 0.046), (-0.038, 0.062), (-0.052, 0.078), (-0.070, 0.066)]
    plate(paint, hole[::-1], lambda x, z, h: on(x, z, h), 0.0024, "hollow", cuts=0)
    plate(paint, [(-0.060, 0.052), (-0.051, 0.054), (-0.050, 0.064), (-0.058, 0.064)], lambda x, z, h: on(x, z, h), 0.0036, "mint_hot", cuts=0)
    for pts in ([(-0.050, 0.046), (-0.044, 0.026), (-0.050, 0.012), (-0.040, -0.010), (-0.046, -0.028), (-0.036, -0.048), (-0.040, -0.066)],
                [(-0.046, -0.028), (-0.058, -0.036), (-0.062, -0.05)], [(-0.044, 0.026), (-0.028, 0.030), (-0.020, 0.024)],
                [(-0.038, 0.062), (-0.018, 0.058), (-0.008, 0.066)]):
        S.line_on(paint, pts, 0.0019, "paint", on, 0.0025)
    # jaw hinge and ears: brass pins
    for sx in (1, -1):
        stud(head_p, HC + V(sx * 0.080, 0.006, -0.036), 0.012, "brass", fwd=V(sx, 0, 0), h=0.007)
        gem(head_p, HC + V(sx * 0.084, 0.008, -0.064), 0.008, 0.006, 0.014, "mint_hot", fwd=V(sx, 0, 0))
    S.torus(head_p, V(0, 0.002, 1.572), 0.038, 0.006, "brass", normal=V(0, 0, 1), sides=20, sec=6)
    # hair: parted in the middle, drawn back tight into a high bun
    hair = Clay(voxel=0.0065, smooth_iters=3, tris=2600)
    hair.ball(HC + V(0, -0.022, 0.012), 0.1, "black", squash=(0.90, 0.95, 1.12))         # the back of the head
    for sx in (1, -1):
        # two smooth wings from the parting, over the temple and the ear, to the nape
        for k in range(6):
            q = k / 5.0
            hair.loft([(HC + V(sx * 0.002, lerp(0.060, -0.02, q), lerp(0.094, 0.120, q)), 0.010, 0.008),
                       (HC + V(sx * 0.044, lerp(0.050, -0.02, q), lerp(0.082, 0.106, q)), 0.017, 0.009),
                       (HC + V(sx * 0.072, lerp(0.031, -0.02, q), lerp(0.046, 0.068, q)), 0.018, 0.010),
                       (HC + V(sx * 0.084, lerp(0.016, -0.03, q), lerp(0.006, 0.02, q)), 0.018, 0.012),
                       (HC + V(sx * 0.072, lerp(-0.022, -0.05, q), lerp(-0.036, -0.03, q)), 0.016, 0.012),
                       (HC + V(sx * 0.03, -0.085, -0.055), 0.014, 0.012)],
                      "black", sides=10, steps=4, ref=V(0, 1, 0))
    hair_p = Part("hair", "head", line=0.6, scale=sc)
    hair.into(hair_p, lambda c: "black" )
    for sx in (1, -1):        # combed strands
        for t in (0.15, 0.4, 0.65, 0.9):
            pts = []
            for q in (0.0, 0.3, 0.6, 1.0):
                a = radians(90 - sx * lerp(18, 150, q))
                loc = None
                o = V(cos(a) * 0.3, HC.y - 0.02 + sin(a) * 0.3, HC.z + lerp(0.10 - 0.05 * t, 0.06 - 0.12 * t, q))
                hit, nrm, idx, d = hair.bvh.ray_cast(o, (V(0, HC.y - 0.02, HC.z + 0.02) - o).normalized(), 1.0)
                if hit is not None:
                    pts.append(hit + nrm * 0.0008)
            if len(pts) >= 3:
                tube(hair_p, pts, [0.0015] + [0.0035] * (len(pts) - 2) + [0.0015], "black_lite", sides=5, steps=3)
    BUN = HC + V(0, -0.052, 0.136)
    bun = Part("bun", "head", line=0.6, scale=sc)
    bcl = Clay(voxel=0.007, smooth_iters=3, tris=1100)
    bcl.ball(BUN, 0.047, "black", squash=(1.05, 1.0, 0.9))
    for k in range(3):
        a = 2 * pi * k / 3
        bcl.capsule(BUN + V(0.03 * cos(a), 0.03 * sin(a), -0.02), BUN + V(0.02 * cos(a + 1.6), 0.02 * sin(a + 1.6), 0.036), 0.02, 0.014, "black")
    bcl.into(bun)
    S.torus(bun, BUN + V(0, 0.008, -0.034), 0.042, 0.0085, "mint", normal=V(0, -0.35, 1), sides=22, sec=7)
    # a small brass music-drum comb in front of the bun, and the mint stone
    for k in range(7):
        a = radians(90 + (k - 3) * 15)
        b0 = BUN + V(0.05 * cos(a), 0.008 + 0.046 * sin(a), -0.028)
        tube(bun, [b0, b0 + V(0.006 * cos(a), 0.006 * sin(a), 0.03 + 0.016 * cos((k - 3) * 0.5))], [0.0055, 0.0035], "brass", sides=6, steps=1)
        stud(bun, b0 + V(0.006 * cos(a), 0.006 * sin(a), 0.032 + 0.016 * cos((k - 3) * 0.5)), 0.006, "brass")
    gem(bun, BUN + V(0, 0.056, -0.012), 0.014, 0.011, 0.02, "mint_hot")

    # ======================================================== ARMS
    H.group("arms")
    for sx, tag in ((1, "R"), (-1, "L")):
        X = sx * SHX
        U, L = "arm_u_" + tag, "arm_l_" + tag
        w_arm = H.w_z([(L, 0), (U, EL_Z)], soft=0.012)              # dolls bend at the joint, not in the skin
        up = Clay(voxel=0.0085, smooth_iters=4, tris=900)
        up.loft([vk(1.505, 0.018, 0.018, x=X), vk(1.49, 0.048, 0.05, x=X), vk(1.45, 0.059, 0.061, x=X), vk(1.37, 0.05, 0.053, x=X),
                 vk(1.28, 0.043, 0.046, x=X), vk(1.225, 0.045, 0.047, x=X), vk(1.212, 0.03, 0.03, x=X)], "bone", sides=14, steps=3)
        up_p = Part("arm_up_" + tag, U, line=0.55)
        up.into(up_p)
        S.torus(up_p, V(X, 0, 1.222), 0.043, 0.0065, "brass", normal=V(0, 0, 1), sides=18, sec=6)
        # shoulder: a brass collar where the arm plugs in
        S.torus(up_p, V(X - sx * 0.030, 0, 1.462), 0.054, 0.008, "brass", normal=V(sx * 0.9, 0, 0.42), sides=20, sec=6)
        el = Part("elbow_" + tag, w_arm, line=0.45)
        el.merge(H.ball_bm(V(X, 0, EL_Z), 0.037, "brass", sides=14))
        lo = Clay(voxel=0.008, smooth_iters=4, tris=900)
        lo.loft([vk(1.162, 0.028, 0.028, x=X), vk(1.152, 0.042, 0.044, x=X), vk(1.11, 0.046, 0.049, x=X), vk(1.03, 0.039, 0.041, x=X),
                 vk(0.955, 0.031, 0.033, x=X), vk(0.93, 0.02, 0.02, x=X)], "bone" if sx > 0 else "black", sides=14, steps=3)
        lo_p = Part("arm_lo_" + tag, L, line=0.55)
        lo.into(lo_p, (lambda c: "mint" if c.z < 1.02 + 0.022 * sin(atan2(c.y, c.x - X) * 3.0 + 1.0) else None) if sx > 0 else None)
        S.torus(lo_p, V(X, 0, 1.153), 0.041, 0.006, "brass" if sx > 0 else "mint", normal=V(0, 0, 1), sides=18, sec=6)
        if sx > 0:
            # the frosted leading arm: ice has grown out of the cracks
            fr = Part("frost", L, line=0.45, ao=0.4, sharp=30.0)
            for b, t, r, m in ((V(0.030, 0.0, 1.00), V(0.095, -0.035, 1.125), 0.024, "mint"), (V(0.026, 0.024, 0.985), V(0.07, 0.065, 1.075), 0.018, "mint_hot"),
                               (V(0.014, -0.032, 0.99), V(0.045, -0.085, 1.07), 0.018, "mint")):
                shard(fr, V(X, 0, 0) + b, V(X, 0, 0) + t, r, m)
            pl = Part("arm_cracks", L, line=0.0, ao=0.2)
            LS = Surf(lo, centre=V(X, 0, 0))
            for pts in ([(20, 1.03), (34, 1.06), (22, 1.085), (40, 1.12)], [(150, 1.02), (138, 1.05), (160, 1.075)]):
                tube(pl, [LS.hit(radians(a), z, 0.0005) for a, z in pts], [0.003] + [0.0035] * (len(pts) - 2) + [0.001], "paint", sides=5, steps=2)
        else:
            # the long satin glove, laced with mint
            LL = Loft([vk(1.152, 0.042, 0.044, x=X), vk(1.11, 0.046, 0.049, x=X), vk(1.03, 0.039, 0.041, x=X), vk(0.955, 0.031, 0.033, x=X)])
            for k in range(3):
                z0 = 1.125 - 0.055 * k
                for s2 in (1, -1):
                    pts = [LL.point(LL.t_at_z(lerp(z0, z0 - 0.05, q)), radians(0 if sx > 0 else 180) + s2 * lerp(-0.5, 0.5, q), 0.004) for q in (0, .33, .66, 1)]
                    tube(lo_p, pts, [0.0035] * 4, "mint", sides=5, steps=1)
            H.loft_band(lo_p, LL, 0.962, 0.980, "mint", th=0.005, sides=14, off=0.001)
        hm = "mint" if sx > 0 else "black"
        hj, hand_p = H.hand2(tag, V(X, 0, WR_Z), sx, hm, hm, scale=HAND_SCALE, curl=0.22, thick=0.86, ao=0.5 if sx > 0 else 1.0, length=1.08)
        S.torus(hand_p, V(X, 0, WR_Z + 0.004), 0.03, 0.007, "brass", normal=V(0, 0, 1), sides=16, sec=6)
        if sx > 0:
            gp = Part("hand_glow", "hand_" + tag, line=0.0, ao=0.0)
            gp.merge(H.ball_bm(hj["palm"] - V(0.004, 0, 0), 0.03, "mint_hot", squash=(0.3, 1, 1)))

    # ======================================================== LEGS
    H.group("legs")
    for sx, tag in ((1, "R"), (-1, "L")):
        X = sx * HIPX
        U, L, F = "leg_u_" + tag, "leg_l_" + tag, "foot_" + tag
        th = Clay(voxel=0.0095, smooth_iters=4, tris=1500)
        th.loft([vk(1.0, 0.03, 0.03, x=X), vk(0.985, 0.07, 0.078, x=X), vk(0.91, 0.088, 0.096, 0.1, x=X + sx * 0.004), vk(0.78, 0.078, 0.086, 0.085, x=X + sx * 0.003),
                 vk(0.66, 0.06, 0.067, x=X), vk(0.60, 0.054, 0.059, x=X), vk(0.588, 0.038, 0.04, x=X)], "bone", sides=16, steps=4)
        th_p = Part("thigh_" + tag, U, line=0.6)
        th.into(th_p)
        TL = Loft([vk(0.985, 0.07, 0.078, x=X), vk(0.91, 0.088, 0.096, 0.1, x=X + sx * 0.004), vk(0.78, 0.078, 0.086, 0.085, x=X + sx * 0.003), vk(0.66, 0.06, 0.067, x=X)])
        H.loft_band(th_p, TL, 0.80, 0.825, "black", th=0.006, sides=20, off=0.001)          # garter
        g = TL.point(TL.t_at_z(0.812), radians(90), 0.01)
        gem(th_p, g, 0.012, 0.008, 0.014, "brass")
        for s2 in (1, -1):
            tube(th_p, [g, g + V(s2 * 0.018, 0.004, 0.012), g + V(s2 * 0.03, 0.0, 0.0), g], [0.004, 0.007, 0.007, 0.004], "black", sides=6, steps=2, flat=0.5)
        S.torus(th_p, V(X, 0, 0.6), 0.055, 0.007, "brass", normal=V(0, 0, 1), sides=20, sec=6, squash=1.08)
        kn = Part("knee_" + tag, H.w_z([(L, 0), (U, KNEE_Z)], soft=0.012), line=0.5)
        kn.merge(H.ball_bm(V(X, 0.004, KNEE_Z), 0.05, "brass", squash=(1, 1.06, 1), sides=16))
        stud(kn, V(X, 0.055, KNEE_Z), 0.017, "brass_dk", h=0.008)
        sh = Clay(voxel=0.0085, smooth_iters=4, tris=1500)
        sh.loft([vk(0.505, 0.03, 0.03, x=X), vk(0.495, 0.052, 0.056, 0.056, x=X), vk(0.43, 0.056, 0.055, 0.07, x=X), vk(0.33, 0.048, 0.049, 0.06, x=X),
                 vk(0.22, 0.037, 0.039, 0.041, x=X), vk(0.17, 0.037, 0.039, x=X), vk(0.14, 0.02, 0.02, x=X)], "bone", sides=16, steps=4)
        sh_p = Part("shin_" + tag, L, line=0.6)
        sh.into(sh_p)
        S.torus(sh_p, V(X, 0, 0.495), 0.052, 0.007, "brass", normal=V(0, 0, 1), sides=20, sec=6, squash=1.05)
        SS = Surf(sh, centre=V(X, 0, 0))
        for s2 in (1, -1):        # pointe-shoe ribbons crossing up the shin
            pts = [SS.hit(radians(90) + s2 * (2 * pi * 1.25 * q), lerp(0.24, 0.445, q), 0.003) for q in [i / 20.0 for i in range(21)]]
            tube(sh_p, pts, [0.0085] * 21, "black", sides=6, steps=1, ref=V(0, 0, 1), flat=0.4)
        b0 = SS.hit(radians(-90), 0.45, 0.01)          # tied in a bow behind
        for s2 in (1, -1):
            tube(sh_p, [b0, b0 + V(s2 * 0.028, -0.006, 0.02), b0 + V(s2 * 0.046, -0.002, 0.0), b0], [0.005, 0.01, 0.01, 0.005], "black", sides=6, steps=2, flat=0.5)
            tube(sh_p, [b0, b0 + V(s2 * 0.014, -0.008, -0.04), b0 + V(s2 * 0.022, -0.004, -0.085)], [0.005, 0.007, 0.004], "black", sides=6, steps=2, flat=0.5)

        # satin boot on a brass blade
        ft = Clay(voxel=0.0075, smooth_iters=4, tris=1300)
        ft.loft([(V(X, -0.085, 0.11), 0.012, 0.012), (V(X, -0.07, 0.115), 0.036, 0.046), (V(X, -0.01, 0.135), 0.045, 0.072, 0.066),
                 (V(X, 0.06, 0.11), 0.046, 0.043, 0.043), (V(X, 0.14, 0.094), 0.038, 0.032, 0.032),
                 (V(X, 0.2, 0.09), 0.026, 0.025, 0.025), (V(X, 0.24, 0.09), 0.018, 0.018, 0.018), (V(X, 0.25, 0.09), 0.006, 0.006)],
                "black", sides=14, steps=3, ref=V(0, 0, 1))
        ft.loft([vk(0.255, 0.03, 0.03, x=X), vk(0.23, 0.045, 0.047, 0.05, x=X), vk(0.16, 0.042, 0.046, 0.048, x=X), vk(0.12, 0.03, 0.03, x=X)], "black", sides=12, steps=2)
        ft_p = Part("foot_" + tag, F, line=0.6)
        ft.into(ft_p, lambda c: "black_lite" if c.y > 0.185 else None)
        H.loft_band(ft_p, Loft([vk(0.245, 0.045, 0.047, 0.05, x=X), vk(0.2, 0.043, 0.046, 0.049, x=X)]), 0.222, 0.240, "mint", th=0.007, sides=16, off=0.002)
        gem(ft_p, V(X, 0.088, 0.157), 0.013, 0.009, 0.016, "mint_hot", fwd=V(0, 0.4, 1))
        H.group("prop")
        bl = Part("blade_" + tag, "blade_" + tag, line=0.55, sharp=30.0)
        prof = [(-0.14, 0.0), (0.19, 0.0), (0.245, 0.016), (0.285, 0.055), (0.290, 0.095), (0.266, 0.116), (0.244, 0.100), (0.262, 0.088), (0.258, 0.064), (0.232, 0.046), (0.18, 0.040), (-0.10, 0.040), (-0.13, 0.03)]
        plate(bl, prof, lambda y, z, h, X=X: V(X + h - 0.006, y, z), 0.012, "brass", cuts=0, rim_mat="brass")
        for y in (-0.05, 0.1):
            S.lathe(bl, [(0, 0.016), (0.25, 0.008), (0.5, 0.013), (0.75, 0.008), (1, 0.018)], "brass_dk", V(X, y, 0.036), V(X, y, 0.098), sides=8)
        H.group("legs")

    # ======================================================== CLOTH: the tutu, the sash bow and the ribbon tails
    H.group("cloth")

    def w_tutu(co):
        # a stiff skirt: the front edge gives a little to a lifted thigh
        r = sqrt(co.x ** 2 + co.y ** 2)
        k = 0.34 * smooth(0.12, 0.30, r) * smooth(-0.05, 0.14, co.y)
        side = smooth(-0.07, 0.07, co.x)
        return {"pelvis": 1 - k, "leg_u_R": k * side, "leg_u_L": k * (1 - side)}
    tu = Part("tutu", w_tutu, line=0.5, ao=0.5)
    Z = 1.018
    S.ring_sheet(tu, 0.10, 0.275, Z - 0.050, ("black", "black_lite", "black"), pleats=26, per=4, rows=4, amp=0.018, scallop=0.02, droop=0.055, th=0.007)
    S.ring_sheet(tu, 0.10, 0.315, Z - 0.024, ("bone", "bone_shade", "bone"), pleats=30, per=4, rows=4, amp=0.016, scallop=0.018, droop=0.035, th=0.007, phase=0.8)
    S.ring_sheet(tu, 0.10, 0.345, Z + 0.002, ("mint", "bone", "brass"), pleats=24, per=5, rows=5, amp=0.013, scallop=0.022, droop=0.022, th=0.008, phase=0.3,
                 mat_fn=lambda u, v: "black" if 0.66 < v < 0.86 else None)
    # brass music notes... pins: every pin of the music drum, round the top layer
    for k in range(24):
        a = 2 * pi * (k + 0.28) / 24
        r = 0.214
        stud(tu, V(r * cos(a), r * sin(a), Z + 0.005), 0.0075, "brass", h=0.008)
    belt = Part("sash", w_torso(), line=0.5)
    H.surf_band(belt, TS, 1.052, 0.042, "black", th=0.016, off=0.008, sides=30, bevel=0.3)
    H.surf_band(belt, TS, 1.052, 0.010, "brass", th=0.005, off=0.024, sides=30, bevel=0.3)
    # a big sash bow under the key
    B0 = TS.hit(radians(-90), 1.050, 0.022)
    bw = Part("sash_bow", "pelvis", line=0.55, ao=0.6)
    for sx in (1, -1):
        def loop(u, v, sx=sx):
            a = 2 * pi * u
            return B0 + V(sx * (0.006 + 0.064 * (1 - cos(a)) * 0.5 * 1.7), -0.012 - 0.03 * (1 - cos(a)) * 0.5 + 0.016 * sin(a), (v - 0.5) * (0.03 + 0.062 * (1 - cos(a)) * 0.5) + 0.014 * (1 - cos(a)))
        sheet(bw, loop, 18, 3, "black", "black_lite", "mint", 0.005, B0 + V(sx * 0.05, -0.02, 0.014), closed_u=True)
    S.lathe(bw, [(0, 0.012), (0.2, 0.022), (0.8, 0.022), (1, 0.012)], "black_lite", B0 + V(0, -0.016, -0.026), B0 + V(0, -0.016, 0.03), sides=10)
    for sx, side in ((1, "R"), (-1, "L")):
        names = ["tail_B%s_%d" % (side, k) for k in range(4)]
        zj = [J[n].z for n in names]
        long = 0.245 if sx < 0 else 0.33            # uneven, like an untied sash

        def fn(u, v, sx=sx, long=long):
            a = radians(lerp(274, 320, u))
            a = a if sx > 0 else pi - a
            z = lerp(1.035, long + 0.11 * abs(2 * u - 0.7) ** 1.4, v)
            t = H.clamp01((1.10 - z) / 0.7)
            rx = 0.125 + 0.13 * t ** 0.7
            ry = 0.105 + 0.19 * t ** 0.75
            return V(rx * cos(a), ry * sin(a) - 0.015 - 0.06 * v * v + 0.012 * sin(u * 2 * pi * 1.5 + v * 2.0) * v, z)
        span = 1.06 - long
        cuts = [(1.06 - zj[k]) / span for k in (1, 2, 3)]
        p = Part("tail_" + side, H.w_chain(names, cuts, lambda co, span=span: H.clamp01((1.06 - co.z) / span), soft=0.07), line=0.6, ao=0.4)

        def mf(u, v):        # the last stretch is the checkerboard of her floor
            if v > 0.965:
                return "brass"
            if v > 0.72:
                return "bone" if (int(u * 6) + int((v - 0.72) / 0.0612)) % 2 == 0 else "black"
            if 0.685 < v:
                return "mint"
            return None
        sheet(p, fn, 12, 24, "black", "black_lite", "mint", 0.010, V(0, 0, 0.8), mat_fn=mf)


def shard(part, base, tip, r, mat, n=4, waist=0.35):
    import bmesh
    d = tip - base
    ax = d.normalized()
    ref = V(0, 1, 0) if abs(ax.y) < 0.9 else V(1, 0, 0)
    e1 = ref.cross(ax).normalized()
    e2 = ax.cross(e1).normalized()
    bm = bmesh.new()
    b0, t0 = bm.verts.new(base), bm.verts.new(tip)
    ring = [bm.verts.new(base + d * waist + (e1 * cos(i * 2 * pi / n) + e2 * sin(i * 2 * pi / n)) * r) for i in range(n)]
    for i in range(n):
        k = (i + 1) % n
        bm.faces.new((b0, ring[k], ring[i])).material_index = H.mi(mat)
        bm.faces.new((ring[i], ring[k], t0)).material_index = H.mi(mat)
    part.merge(bm)


if __name__ == "__main__":
    build()
    hero_sides.keep_apart()
    S.finish("winding_down")

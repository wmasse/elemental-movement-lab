# Builds the FIRE hero ("Vesper Flint, the Encore") and exports assets/characters/fire/fire.glb
#
#   blender.exe --background --python tools/fire_character_build.py -- [preview_dir] [--noexport] [--variant=a|b|c] [--out=file.glb]
#
# Second-generation build (the first skinned one is kept as fire_v1.glb, the rigid doll before
# it as fire_rigid_backup.glb; the old script is in git history). Everything shared with the
# other heroes lives in tools/hero_lib.py: read its header first.
#
# The design: a fire-eater who headlined a travelling carnival. Ringmaster's tailcoat cut into
# flame tongues, a horned ivory stage mask with burning eyes, a mane of flame from the crown,
# big gauntlets with nozzles in the palms, cavalier boots. Shape language: flame points and
# triangles everywhere; value plan: dark legs and undersuit (rest), hot ember coat (middle),
# the brightest yellow kept for edges, eyes, palms and the tips of every tongue.
#
# Pass 3 (seen from behind at game distance, where the player sees her): the mane used to hang
# down over head, collar and coat in the coat's own orange, one blob. Now it fans UP
# and out from the skull like a crown of fire, lighter than anything under it, so the shoulder line, the collar
# and the red cape are free; the coat, the cape and the tails are three values instead of one;
# the right shoulder is the big spiked one; a brass oil flask with a lit window rides the small of
# her back. Cloth, leather, lacquer, horn and flame are materials of their own (names that contain
# the old ones, so a recolour skin that lists "ember" dyes "ember_cloth" too). No joint has moved.
#
# Bone names and the bind pose (arms hanging, bones straight up) are what
# scripts/characters/fire_character.gd expects; new bones (thumbs) are optional there.
import bpy, bmesh, os, sys
from math import sin, cos, pi, radians, sqrt, exp

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import hero_lib as H
import hero_sides
from hero_lib import V, vk, smooth, lerp, Loft, Clay, Surf, Part, Rig, sheet, tube, gem, stud, plate

OUT = os.path.join(HERE, "..", "assets", "characters", "fire", "fire.glb")
argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
NOEXPORT = "--noexport" in argv
PREVIEW = next((a for a in argv if not a.startswith("--")), "")
# --variant= picks the MASK (pass 3; see the head section): a "the Cinder" (shipped), b "the Furnace",
# c "the Hollow". --headgear=b|c are the older headgear studies (top hat / short horns, fuller mane).
MASK = next((a.split("=")[1] for a in argv if a.startswith("--variant=")), "a")
VARIANT = next((a.split("=")[1] for a in argv if a.startswith("--headgear=")), "a")
OUT_OVERRIDE = next((a.split("=", 1)[1] for a in argv if a.startswith("--out=")), "")

PAL = {
    "charcoal": "#211d25",
    "ember": "#f2681c",
    "red": "#a5161d",
    "yellow": "#ffd23c",
    "magenta": "#e2288f",
    "skin": "#93512f",
    "soot": "#3a2624",
    "ivory": "#f1e3c6",
    "yellow_hot": "#ffdf6a",      # eyes and palm nozzles: the same gold, lit from inside
    "ember_cloth": "#dd571c",     # the coat and its tails (plain "ember" = lacquered plates)
    "ember_flame": "#ff9a33",     # the mane: the lightest big shape, at the very top
    "red_cloth": "#8c1822",       # the cape, the coat's back panel, the hem band
    "red_horn": "#b01c22",
    "soot_leather": "#4a322c",    # boots, gauntlets, straps
    "charcoal_cloth": "#2f2934",  # trousers and undersleeves: dark, but not a hole in the picture
}

# joints (bind pose)
J_PELVIS = V(0, 0, 0.98)
J_SPINE = V(0, 0, 1.09)
J_CHEST = V(0, 0, 1.25)
J_HEAD = V(0, 0, 1.535)
HEAD_SCALE = 1.2      # hero proportions: big head, hands and feet read at camera distance
HAND_SCALE = 1.42     # (fire_character.gd has the same number for the palm nozzles)
SHX = 0.232           # shoulder joint, half width
HIPX = 0.095


def w_torso():
    return H.w_z([("pelvis", 0), ("spine", 1.09), ("torso", 1.25)], soft=[0, 0.06, 0.07])


def build():
    H.reset()
    H.make_materials(PAL, "fire_")
    Rig.bone("pelvis", J_PELVIS, None)
    Rig.bone("spine", J_SPINE, "pelvis")
    Rig.bone("torso", J_CHEST, "spine")
    Rig.bone("head", J_HEAD, "torso")

    H.group("torso")
    # ======================================================== TORSO (fused undersuit body)
    body = Clay(voxel=0.011, smooth_iters=6, tris=3200)
    body.loft([vk(0.865, 0.03, 0.03), vk(0.895, 0.118, 0.088, 0.104), vk(0.95, 0.152, 0.102, 0.128),
               vk(1.02, 0.138, 0.096, 0.108), vk(1.09, 0.106, 0.082, 0.08), vk(1.16, 0.116, 0.094, 0.084),
               vk(1.27, 0.150, 0.128, 0.098, y=0.004), vk(1.36, 0.176, 0.142, 0.11, y=0.008),
               vk(1.435, 0.178, 0.118, 0.108, y=0.004), vk(1.485, 0.125, 0.09, 0.096),
               vk(1.525, 0.056, 0.052, 0.058), vk(1.60, 0.048, 0.048, 0.05), vk(1.63, 0.03, 0.03)],
              "charcoal", sides=20, steps=4)
    for sx in (1, -1):
        body.ball(V(sx * 0.198, 0.0, 1.452), 0.072, "charcoal", squash=(1.0, 0.95, 0.9))      # shoulder
        body.ball(V(sx * 0.085, -0.02, 1.49), 0.06, "charcoal", squash=(1.3, 0.9, 0.55))      # trapezius
    torso_p = Part("torso", w_torso(), line=0.55)

    def body_mat(c):
        # bare neck and the deep V of the chest; everything else is the undersuit
        if c.z > 1.515:
            return "skin"
        return "charcoal_cloth"

    body.into(torso_p, body_mat)
    TS = Surf(body)

    # ---- the tailcoat body: stiff short jacket, open in a deep V, lapels turned back
    z0, z1 = 1.075, 1.505

    def gap(z):
        k = H.clamp01((z - 1.10) / 0.40)
        return radians(5 + 34 * k ** 1.25)

    def jacket_fn(u, v):
        z = z0 + (z1 - z0) * v
        # the hem dips to a point at the front edges and sweeps up over the hips
        z += -0.035 * (1 - v) * (exp(-((u - 0.0) / 0.1) ** 2) + exp(-((u - 1.0) / 0.1) ** 2))
        g = gap(z)
        a = pi / 2 + g + (2 * pi - 2 * g) * u
        # padded out over the ribs and the shoulder blades: a wide back over a nipped waist
        pad = 0.018 * smooth(1.18, 1.36, z) * smooth(0.55, -0.1, sin(a)) * (0.5 + 0.5 * abs(cos(a)))
        return TS.hit(a, z, 0.017 + 0.006 * sin(pi * v) + pad)

    coat = Part("coat", w_torso(), line=0.6, paint=H.paint_add(
        H.paint_folds(7, 0.26, ztop=1.42, zbot=1.06, phase=0.6), lambda co: 0.22 * smooth(1.16, 1.07, co.z)))
    # the back panel is its own, darker cloth between two gold seams
    sheet(coat, jacket_fn, 36, 14, "ember_cloth", "red_cloth", "yellow", 0.016, V(0, 0, 1.3), relax=1,
          mat_fn=lambda u, v: "red_cloth" if 13.0 / 36 < u < 23.0 / 36 else None)
    # lapels turned back: a long red blade each side, widest at the collarbone
    for sd in (1, -1):
        def lapel_fn(u, v, sd=sd):
            z = lerp(1.13, 1.50, v)
            g = gap(z)
            wdt = 0.02 + 0.36 * sin(pi * min(v * 1.08, 1.0)) ** 0.8 * (0.35 + 0.65 * v)
            a = pi / 2 + sd * (g + 0.02 + wdt * u)
            return TS.hit(a, z + 0.03 * u * v, 0.036 - 0.008 * u)
        sheet(coat, lapel_fn, 5, 10, "red", "red", "yellow", 0.01, V(0, 0, 1.3))
    # gold piping down both front edges and round the hem
    trim = Part("coat_trim", w_torso(), line=0.3)
    for side in (0.0, 1.0):
        pts = [jacket_fn(side, v / 10.0) + V(0, 0.004, 0) for v in range(11)]
        tube(trim, pts, [0.0105] * 11, "yellow", sides=6, steps=2)
    pts = [jacket_fn(u / 36.0, 0.0) for u in range(37)]
    tube(trim, pts, [0.009] * 37, "yellow", sides=6, steps=1)
    for side in (13.0 / 36, 23.0 / 36):      # the two seams down the back
        pts = [jacket_fn(side, v / 8.0) for v in range(9)]
        tube(trim, pts, [0.007] * 9, "yellow", sides=5, steps=1)
    # frogging: three gold bars each side of the opening, each ending in a stud
    studs = Part("coat_studs", w_torso(), line=0.0, ao=0.2)      # (the pauldron's stud lands here too)
    for k, z in enumerate((1.125, 1.18, 1.235)):
        for sd in (1, -1):
            g = gap(z)
            a0 = pi / 2 + sd * (g + 0.06)
            a1 = pi / 2 + sd * (g + 0.40 + 0.05 * k)
            pts = [TS.hit(lerp(a0, a1, t / 4.0), z + 0.012 * t / 4.0, 0.036) for t in range(5)]
            tube(trim, pts, [0.0075, 0.0085, 0.0085, 0.0085, 0.006], "yellow", sides=5, steps=1, flat=0.6)
            stud(studs, TS.hit(a1, z + 0.012, 0.04), 0.015, "yellow", fwd=V(cos(a1), sin(a1), 0))
    gem(trim, TS.hit(pi / 2, 1.165, 0.016), 0.03, 0.02, 0.046, "magenta")
    # ---- flared high collar with three flame points, standing behind the head
    chest_hard = Part("collar", "torso", line=0.65)

    def collar_fn(u, v):
        a = radians(90 + 62) + radians(360 - 124) * u
        back = 0.5 - 0.5 * cos(2 * pi * u)           # 0 at the front ends, 1 at the back
        peaks = (0.5 + 0.5 * cos(2 * pi * u * 3)) ** 1.6      # three points: ends and centre back
        h = 0.085 + 0.12 * back + 0.10 * peaks * (0.35 + 0.65 * back)
        r = 1.0 + (0.5 + 0.62 * back) * v ** 1.4
        x = 0.128 * r * cos(a)
        y = -0.014 + 0.104 * r * sin(a) - 0.06 * v * back
        return V(x, y, 1.482 + h * v)

    sheet(chest_hard, collar_fn, 24, 5, "red", "yellow", "yellow", 0.014, V(0, 0, 1.62))

    # ---- right shoulder: stiff spiked cap; left shoulder: the cape's clasp and an epaulette roll
    pauld = Part("pauldron", "torso", line=0.6)
    S = V(0.222, 0.0, 1.475)
    A = V(0.5, 0, 0.87).normalized()
    Bv = V(0.87, 0, -0.5).normalized()
    Cv = V(0, 1, 0)

    def pauldron_fn(u, v):
        th = radians(-128 + 256 * u)
        spikes = (0.5 + 0.5 * cos(2 * pi * (u - 0.5) * 3)) ** 1.5
        ph = radians(6) + (radians(66) + radians(30) * spikes) * v
        r = 0.108 + 0.168 * v ** 2 * (0.25 + 0.75 * spikes)
        return S + (A * cos(ph) + (Bv * cos(th) + Cv * sin(th)) * sin(ph)) * r

    sheet(pauld, pauldron_fn, 24, 6, "ember", "red", "yellow", 0.016, S)
    stud(studs, S + A * 0.115, 0.03, "yellow", fwd=A)
    # a second, smaller plate under it: three steps of size from the neck to the sleeve

    def lame_fn(u, v):
        th = radians(-104 + 208 * u)
        spikes = (0.5 + 0.5 * cos(2 * pi * (u - 0.5) * 2)) ** 1.5
        ph = radians(58) + (radians(30) + radians(16) * spikes) * v
        r = 0.112 + 0.05 * v ** 2
        return S + V(0.012, 0, -0.03) + (A * cos(ph) + (Bv * cos(th) + Cv * sin(th)) * sin(ph)) * r

    sheet(pauld, lame_fn, 14, 3, "red", "red", "yellow", 0.012, S)
    clasp = Part("clasp", "torso", line=0.0, ao=0.3)
    Cl = V(-0.165, 0.118, 1.452)
    stud(clasp, Cl, 0.04, "yellow", fwd=V(-0.3, 1, 0.2), h=0.02)
    gem(clasp, Cl + V(-0.008, 0.022, 0.004), 0.02, 0.014, 0.02, "magenta", fwd=V(-0.3, 1, 0.2))

    # ---- waist: a broad sash wrapped twice, knotted on the right hip
    hips_p = Part("sash", w_torso(), line=0.5)
    H.surf_band(hips_p, TS, 1.062, 0.105, "yellow", th=0.016, off=0.004, sides=28, bevel=0.3)
    H.surf_band(hips_p, TS, 1.062, 0.04, "magenta", th=0.008, off=0.02, sides=28, bevel=0.3,
                tilt=lambda a: 0.012 * sin(a))
    KN = V(0.158, 0.04, 1.06)
    hips_p.merge(H.ball_bm(KN, 0.05, "yellow", squash=(0.75, 1.0, 1.0)))
    hips_p.merge(H.ball_bm(KN + V(0.014, 0.01, 0.0), 0.03, "magenta", squash=(0.8, 1.0, 1.2)))

    # ---- the focal prop on her back: the fire-eater's oil flask, a brass drum slung aslant on the
    # small of the back in two straps, clear of the cape's edge (296 degrees) and of the right arm,
    # with a lit window toward the camera
    FA = radians(322)
    FC = TS.hit(FA, 1.150, 0.058)
    fo = V(cos(FA), sin(FA), 0)                                   # outward
    fx = V(-sin(FA) * 0.6, cos(FA) * 0.6, 0.8).normalized()       # along the drum, the stopper end up
    fl = Part("flask", w_torso(), line=0.55, hard=0.003, edge=0.9)
    Loft([(FC - fx * 0.092, 0.02, 0.02), (FC - fx * 0.088, 0.042, 0.042), (FC - fx * 0.074, 0.05, 0.05),
          (FC + fx * 0.074, 0.05, 0.05), (FC + fx * 0.088, 0.042, 0.042), (FC + fx * 0.092, 0.02, 0.02)],
         ref=fo).build(fl, "yellow", sides=14, steps=1)
    Loft([(FC + fx * 0.09, 0.019, 0.019), (FC + fx * 0.108, 0.017, 0.017), (FC + fx * 0.11, 0.026, 0.026),
          (FC + fx * 0.128, 0.022, 0.022)], ref=fo).build(fl, "red", sides=10, steps=1)      # the stopper
    fstr = Part("flask_straps", w_torso(), line=0.35)
    for s_ in (-0.056, 0.056):
        rim = [FC + fx * s_ + (fo * cos(i * 2 * pi / 12) + fx.cross(fo) * sin(i * 2 * pi / 12)) * 0.052 for i in range(13)]
        tube(fstr, rim, [0.0115] * 13, "soot_leather", sides=6, steps=1)
    fwin = Part("flask_window", w_torso(), line=0.0, ao=0.0, edge=0.0)
    fwin.merge(H.ball_bm(FC + fo * 0.030, 0.032, "yellow_hot", sides=10))

    H.group("head")
    # ======================================================== HEAD
    def hs(p):
        return J_HEAD + (p - J_HEAD) * HEAD_SCALE

    head_p = Part("head", "head", line=0.6, scale=(J_HEAD, HEAD_SCALE))
    HC = V(0, 0.012, 1.668)
    ha, hb, hc = 0.098, 0.112, 0.125
    skull = Clay(voxel=0.009, smooth_iters=4, tris=900)
    keys = [vk(1.52, 0.05, 0.05), vk(1.56, 0.052, 0.052)]
    for dz in (-0.105, -0.07, -0.02, 0.04, 0.09, 0.115, 0.1245):
        s = sqrt(max(1 - (dz / hc) ** 2, 0.0004))
        keys.append(vk(HC.z + dz, ha * s, hb * s, hb * s * 1.04, y=HC.y))
    skull.loft(keys, "charcoal", sides=16, steps=3)
    skull.into(head_p)

    # ---- the mask (pass 3): a showman's mask you would not want to meet. Long and narrow, a
    # heavy brow shelf that keeps the eyes in its shade, slits canted down to the nose with the
    # fire showing through, hard cheek planes, a blade of a nose and a pointed chin. No grin.
    #   MASK a "the Cinder":  a thin cruel line of a mouth, a blood-red line from each eye down the cheek
    #   MASK b "the Furnace": a downturned row of fangs with the fire behind them, vents in the cheeks
    #   MASK c "the Hollow":  no mouth at all; the left side is split by cracks the fire shows through
    def seg_d(x, z, ax, az, bx, bz):
        px, pz, dx, dz = x - ax, z - az, bx - ax, bz - az
        t = H.clamp01((px * dx + pz * dz) / (dx * dx + dz * dz))
        return sqrt((px - dx * t) ** 2 + (pz - dz * t) ** 2)

    def tent(d, w):
        return max(0.0, 1.0 - d / w)

    def face_y(x, z, off):
        ax = abs(x)
        arg = 1 - (x / (ha + off)) ** 2 - (z / (hc + off)) ** 2
        y = (hb + off) * sqrt(max(arg, 0.10))
        # nose: a narrow blade from between the brows, hooked at the tip
        y += (0.024 * tent(ax, 0.02) ** 1.3) * smooth(0.06, 0.02, z) * smooth(-0.075, -0.03, z) \
            * (0.6 + 0.4 * smooth(0.03, -0.03, z))
        # brow shelf: overhangs the eyes, heaviest over the inner corners
        y += 0.024 * exp(-((z - 0.055 - 0.16 * ax) / 0.014) ** 2) * (0.55 + 0.45 * exp(-((ax - 0.03) / 0.04) ** 2))
        # eye sockets: cut deep under the shelf
        y -= 0.017 * exp(-((ax - 0.048) / 0.03) ** 2) * exp(-((z - 0.026 - 0.3 * ax) / 0.014) ** 2)
        # cheekbones: a hard ridge from the outer eye down toward the nostril, a flat plane below it
        y += 0.013 * tent(seg_d(ax, z, 0.088, 0.004, 0.034, -0.046), 0.026)
        y -= 0.008 * tent(seg_d(ax, z, 0.07, -0.05, 0.03, -0.085), 0.03)          # hollow cheeks
        # chin: a wedge thrust forward
        y += 0.024 * exp(-((z + 0.14) / 0.045) ** 2) * tent(ax, 0.05)
        return y

    def on_face(off):
        return lambda x, z, h: V(HC.x + x, HC.y + face_y(x, z, off) + h, HC.z + z)

    def mask_paint(co):
        # the wash pools under the brow shelf, in the hollows of the cheeks and toward the chin
        p0 = (co - J_HEAD) / HEAD_SCALE + J_HEAD
        x, z = abs(p0.x - HC.x), p0.z - HC.z
        return (0.5 * exp(-((z - 0.03 - 0.3 * x) / 0.02) ** 2) * smooth(0.0, 0.03, x)
                + 0.32 * tent(seg_d(x, z, 0.07, -0.05, 0.03, -0.085), 0.035)
                + 0.3 * smooth(-0.09, -0.17, z) + 0.22 * smooth(0.07, 0.1, x))

    mask_p = Part("mask", "head", line=0.5, hard=0.0022, scale=(J_HEAD, HEAD_SCALE), sharp=50.0, paint=mask_paint, edge=0.5)

    def mask_half(t):      # half width at height parameter t (0 chin .. 1 brow top)
        zs = [-0.178, -0.14, -0.088, -0.03, 0.028, 0.078, 0.108]
        ws = [0.003, 0.030, 0.064, 0.088, 0.106, 0.098, 0.052]
        return H.catmull(zs, t * 6.0), H.catmull(ws, t * 6.0)

    def mask_fn(u, v):
        z, w = mask_half(v)
        x = (2 * u - 1) * w
        # the upper corners sweep up and back into points
        lift = 0.05 * max(0.0, abs(2 * u - 1) - 0.55) ** 1.5 * smooth(0.45, 0.9, v) * 4.0
        return V(HC.x + x, HC.y + face_y(x, z, 0.012) - 0.03 * lift, HC.z + z + lift * 0.5)

    sheet(mask_p, mask_fn, 28, 26, "ivory", "soot", "ivory", 0.016, HC)
    feat = Part("mask_marks", "head", line=0.0, ao=0.3, scale=(J_HEAD, HEAD_SCALE), edge=0.0)

    def pl(part, pts, off, th, mat, cuts=1):
        area = sum(pts[i][0] * pts[(i + 1) % len(pts)][1] - pts[(i + 1) % len(pts)][0] * pts[i][1] for i in range(len(pts)))
        plate(part, pts if area > 0 else pts[::-1], on_face(off), th, mat, cuts=cuts)

    def strip(part, line, w, off, th, mat):
        """A drawn line on the mask: a thin strip along `line` [(x, z), ...], w = half width (number or list)."""
        n = len(line)
        L, R = [], []
        for i, (x, z) in enumerate(line):
            x0, z0 = line[max(i - 1, 0)]
            x1, z1 = line[min(i + 1, n - 1)]
            dx, dz = x1 - x0, z1 - z0
            ln = sqrt(dx * dx + dz * dz) or 1.0
            ww = w[i] if isinstance(w, (list, tuple)) else w
            L.append((x - dz / ln * ww, z + dx / ln * ww))
            R.append((x + dz / ln * ww, z - dx / ln * ww))
        for i in range(n - 1):
            pl(part, [L[i], L[i + 1], R[i + 1], R[i]], off, th, mat, cuts=0)

    # The face acts (scripts/characters/face.gd): each burning eye and each gold brow blade is a
    # rigid piece on its own bone, and so is the mouth, so they narrow, widen, slant and open.
    for sx, tag in ((1, "R"), (-1, "L")):
        big = 1.18 if MASK == "c" else 1.0      # the Hollow: wider, emptier sockets
        sock = [(0.021, 0.010), (0.040, 0.038 * big), (0.094, 0.062 * big), (0.078, 0.028), (0.044, 0.008)]
        pl(feat, [(sx * x, z) for x, z in sock], 0.0125, 0.003, "charcoal")
        Rig.bone("eye_" + tag, hs(on_face(0.0155)(sx * 0.056, 0.031, 0.0)), "head")
        glow = Part("mask_eye_" + tag, "eye_" + tag, line=0.0, ao=0.0, scale=(J_HEAD, HEAD_SCALE), edge=0.0)
        pupil = [(0.029, 0.016), (0.046, 0.033), (0.084, 0.050), (0.068, 0.028), (0.046, 0.015)]
        if MASK == "c":
            pupil = [(0.042, 0.024), (0.054, 0.037), (0.070, 0.042), (0.060, 0.027)]      # an ember deep in the void
        pl(glow, [(sx * x, z) for x, z in pupil], 0.0155, 0.003, "yellow_hot", cuts=0)
        Rig.bone("brow_" + tag, hs(on_face(0.014)(sx * 0.056, 0.078, 0.0)), "head")
        bp = Part("mask_brow_" + tag, "brow_" + tag, line=0.3, hard=0.0018, scale=(J_HEAD, HEAD_SCALE))
        brow = [(0.008, 0.038), (0.013, 0.066), (0.058, 0.094), (0.116, 0.120), (0.106, 0.092), (0.054, 0.066), (0.024, 0.044)]
        pl(bp, [(sx * x, z) for x, z in brow], 0.017, 0.011, "yellow")
        if MASK == "a":      # a blood line from the lower lid down the cheek, tapering to nothing
            strip(feat, [(sx * 0.060, 0.020), (sx * 0.063, -0.02), (sx * 0.058, -0.06), (sx * 0.046, -0.098)],
                  [0.0062, 0.0052, 0.0036, 0.0008], 0.0125, 0.003, "red")
        elif MASK == "b":    # three vents cut in each cheek
            for k in range(3):
                zc = -0.022 - 0.021 * k
                xo = 0.082 - 0.010 * k
                strip(feat, [(sx * (xo - 0.03), zc - 0.012), (sx * xo, zc + 0.004)], [0.0016, 0.0046], 0.0125, 0.003, "charcoal")
    Rig.bone("mouth", hs(on_face(0.0125)(0.0, -0.066, 0.0)), "head")
    grin = Part("mask_grin", "mouth", line=0.0, ao=0.3, scale=(J_HEAD, HEAD_SCALE), edge=0.0)
    if MASK == "a":
        # a thin, cruel line: flat in the middle, the corners pulled down, a nick for each eye tooth
        # (her right corner lifts a little: a sneer, not a sulk)
        up = [(-0.058, -0.071), (-0.044, -0.0635), (-0.024, -0.0615), (0.0, -0.0625), (0.024, -0.0605), (0.044, -0.061), (0.060, -0.064)]
        lo = [(0.060, -0.064), (0.047, -0.0655), (0.037, -0.0665), (0.031, -0.0805), (0.025, -0.0665), (0.0, -0.0685),
              (-0.025, -0.0675), (-0.031, -0.0815), (-0.037, -0.0675), (-0.047, -0.069)]
        pl(grin, up + lo, 0.0125, 0.003, "charcoal")
    elif MASK == "b":
        # a downturned row of fangs, the furnace glowing behind them
        nt = 7
        top, bot = [], []
        for i in range(2 * nt + 1):
            u = i / (2.0 * nt)
            x = lerp(-0.064, 0.064, u)
            arc = -0.050 - 0.026 * (2 * u - 1) ** 2            # corners down
            tooth = 0.013 * (1.0 - 0.45 * abs(2 * u - 1))
            top.append((x, arc - (tooth if i % 2 else 0.0)))
            bot.append((x, arc - 0.030 + (tooth if (i + 1) % 2 else 0.0) + 0.006 * abs(2 * u - 1)))
        mid = [((t[0] + b_[0]) / 2, (t[1] + b_[1]) / 2) for t, b_ in zip(top, bot)]
        grow = lambda pts, k: [(m[0] + (p_[0] - m[0]) * k + (0.004 if p_[0] > 0.06 else (-0.004 if p_[0] < -0.06 else 0.0)),
                                m[1] + (p_[1] - m[1]) * k) for p_, m in zip(pts, mid)]
        pl(grin, grow(top, 1.35) + grow(bot, 1.35)[::-1], 0.0125, 0.003, "charcoal")
        fire_in = Part("mask_furnace", "mouth", line=0.0, ao=0.0, scale=(J_HEAD, HEAD_SCALE), edge=0.0)
        pl(fire_in, grow(top, 0.8) + grow(bot, 0.8)[::-1], 0.0152, 0.002, "yellow_hot")
    else:
        # the Hollow has no mouth: the mask is split instead, and the fire shows through the cracks
        cr = Part("mask_cracks", "head", line=0.0, ao=0.0, scale=(J_HEAD, HEAD_SCALE), edge=0.0)
        main = [(-0.052, 0.012), (-0.046, -0.014), (-0.058, -0.034), (-0.040, -0.058), (-0.046, -0.082), (-0.026, -0.112), (-0.02, -0.14)]
        strip(cr, main, [0.0015, 0.006, 0.005, 0.0066, 0.0045, 0.0046, 0.001], 0.0125, 0.003, "charcoal")
        strip(cr, main[1:6], [0.0006, 0.0028, 0.0036, 0.0024, 0.0006], 0.0156, 0.002, "yellow_hot")
        for br in ([(-0.058, -0.034), (-0.076, -0.044), (-0.082, -0.06)], [(-0.040, -0.058), (-0.018, -0.066), (-0.006, -0.082)],
                   [(-0.046, -0.082), (-0.06, -0.096)], [(0.03, -0.1), (0.022, -0.122), (0.028, -0.146)]):
            strip(cr, br, [0.0028] + [0.0018] * (len(br) - 2) + [0.0004], 0.0125, 0.003, "charcoal")
        strip(cr, [(-0.040, -0.058), (-0.02, -0.065)], [0.0014, 0.0004], 0.0156, 0.002, "magenta")
    # brow flame: a gold blade up the forehead from between the brows
    blaze = Part("mask_blaze", "head", line=0.3, hard=0.002, scale=(J_HEAD, HEAD_SCALE))
    pl(blaze, [(0.0, 0.050), (0.022, 0.092), (0.012, 0.128), (0.0, 0.196), (-0.012, 0.128), (-0.022, 0.092)],
       0.016, 0.013, "yellow")

    # horns from the temples, sweeping out and up like flame tongues; gold ferrules at the root
    horn = Part("horns", "head", line=0.55, scale=(J_HEAD, HEAD_SCALE))
    big = 1.0 if VARIANT != "b" else 0.0      # variant b: a ringmaster's top hat instead of horns
    hk = 1.0 if VARIANT != "c" else 0.62       # variant c: short horns, a fuller mane
    if VARIANT == "b":
        hat = Part("hat", "head", line=0.6, hard=0.003, scale=(J_HEAD, HEAD_SCALE))
        tilt = V(0.10, -0.12, 1.0).normalized()
        base = V(0.0, 0.0, 1.765)
        e1 = V(1, 0, 0)
        e2 = tilt.cross(e1).normalized()
        e1 = e2.cross(tilt).normalized()
        rows = [(-0.012, 0.185), (0.0, 0.19), (0.008, 0.105), (0.05, 0.098), (0.16, 0.118), (0.175, 0.124), (0.176, 0.02)]
        bmh = bmesh.new()
        rings = []
        for hgt, r in rows:
            rings.append([bmh.verts.new(base + tilt * hgt + (e1 * cos(i * 2 * pi / 16) + e2 * sin(i * 2 * pi / 16)) * r)
                          for i in range(16)])
        for ri, (a_, b_) in enumerate(zip(rings, rings[1:])):
            for i in range(16):
                f = bmh.faces.new((a_[i], a_[(i + 1) % 16], b_[(i + 1) % 16], b_[i]))
                f.material_index = H.mi("yellow" if ri == 2 else "charcoal")
        bmh.faces.new(rings[0][::-1]).material_index = H.mi("red")
        bmh.faces.new(rings[-1]).material_index = H.mi("charcoal")
        hat.merge(bmh)
    for sx in (1, -1):
        if big:
            pts = [V(sx * 0.066, 0.055, 1.742), V(sx * 0.122, 0.064, 1.785), V(sx * 0.168, 0.05, 1.845),
                   V(sx * 0.188, 0.012, 1.915), V(sx * 0.18, -0.03, 1.975), V(sx * 0.16, -0.06, 2.02)]
            pts = [pts[0] + (q - pts[0]) * hk for q in pts]
            rad = [0.049, 0.048, 0.041, 0.030, 0.016, 0.003]
            hl = Loft([(p, r, r) for p, r in zip(pts, rad)])
            hl.build(horn, "red_horn", sides=9, steps=4, t1=2.7)
            hl.build(horn, "yellow", sides=9, steps=4, t0=2.62, off=0.0012)
            tube(horn, [hl.point(0.45, a, 0.004) for a in [i * 2 * pi / 10 for i in range(11)]],
                 [0.008] * 11, "yellow", sides=5, steps=1)

    H.group("prop")
    # the mane: a flame streaming back off the crown. Three licks fused into one shape.
    PJ = [V(0, -0.05, 1.775), V(0, -0.23, 1.85), V(0, -0.41, 1.75)]
    names = ["plume_a", "plume_b", "plume_c"]
    Rig.chain(names, [hs(p) for p in PJ], "head")
    # (how far a point is from the crown, not how far back: the tongues stand up as much as they stream)
    plume_w = H.w_chain(names, [0.36, 0.7], lambda co: H.clamp01(((co - hs(V(0, -0.02, 1.70))).length - 0.17) / 0.46), soft=0.14)
    plume_p = Part("plume", plume_w, line=0.55, ao=0.5, scale=(J_HEAD, HEAD_SCALE))
    mk = 1.0 if VARIANT != "c" else 1.3
    # Each tongue is its own leaf of flame, rooted IN the skull, its tip turned to gold at a clean ring.
    # The first version was one fused lump that lay level behind the head: from the player's camera it
    # came straight at the lens and read as an orange beak with a yellow eye. So nothing points at the
    # camera now: the tongues fan out like a crown, tall in the middle, and the low ones cover the nape.
    def tongue(pts, w, th, tip=0.56):
        """pts: root, belly, neck, tip. w = half width across the fan, th = half thickness."""
        a, b, c, d = pts
        lf = Loft([(a, w * 0.55, th * 0.8), (b, w, th), (c, w * 0.5, th * 0.6), (d, 0.002, 0.002)], ref=V(0, 1, 0.5))
        q0, s_, f_ = lf.frame(3.0 * tip)
        ax = f_.cross(s_)
        ax = ax if ax.dot(d - q0) > 0 else -ax
        lf.build(plume_p, lambda co: "yellow" if (co - q0).dot(ax) > 0 else "ember_flame", sides=10, steps=6)
    plume_p.merge(H.ball_bm(V(0, -0.040, 1.690), 1.0, "ember_flame", squash=(0.108, 0.104, 0.126), sides=18))
    T = lambda *p: [V(*q) for q in p]
    tongue(T((0.0, -0.05, 1.775), (-0.012, -0.125, 1.90), (0.012, -0.185, 2.02), (0.034, -0.215, 2.145)), 0.058 * mk, 0.032)          # the tall one
    tongue(T((0.045, -0.06, 1.765), (0.088, -0.145, 1.865), (0.100, -0.205, 1.955), (0.148, -0.245, 2.045)), 0.050 * mk, 0.030)
    tongue(T((-0.045, -0.06, 1.765), (-0.094, -0.140, 1.855), (-0.118, -0.195, 1.930), (-0.110, -0.235, 2.025)), 0.048 * mk, 0.030)
    tongue(T((0.066, -0.065, 1.72), (0.140, -0.155, 1.775), (0.178, -0.215, 1.825), (0.238, -0.245, 1.905)), 0.044 * mk, 0.028)
    tongue(T((-0.066, -0.065, 1.72), (-0.135, -0.150, 1.765), (-0.180, -0.205, 1.800), (-0.222, -0.240, 1.875)), 0.042 * mk, 0.028)
    # two small ones in front of the fan, off centre, so it has a front and a back layer
    tongue(T((0.020, -0.090, 1.72), (0.040, -0.165, 1.785), (0.036, -0.205, 1.855), (0.064, -0.222, 1.930)), 0.042 * mk, 0.026, 0.62)
    tongue(T((-0.030, -0.095, 1.69), (-0.050, -0.165, 1.735), (-0.066, -0.200, 1.790), (-0.056, -0.218, 1.855)), 0.038 * mk, 0.024, 0.62)

    H.group("arms")
    # ======================================================== ARMS
    for sx, tag in ((1, "R"), (-1, "L")):
        X = sx * SHX
        SH = V(X, 0, 1.455)
        EL = V(X, 0, 1.20)
        WR = V(X, 0, 0.95)
        Rig.bone("upper_arm_" + tag, SH, "torso")
        Rig.bone("forearm_" + tag, EL, "upper_arm_" + tag)
        Rig.bone("hand_" + tag, WR, "forearm_" + tag)

        w_arm = H.w_z([("forearm_" + tag, 0), ("upper_arm_" + tag, 1.20)], soft=0.05)
        arm = Clay(voxel=0.009, smooth_iters=5, tris=1600)
        # coat sleeve: full at the shoulder, caught in above the elbow; tight undersleeve below
        sk = 1.0 if sx > 0 else 0.80      # (the left one lives under the cape: a full puff came through it)
        arm.loft([vk(1.525 if sx > 0 else 1.505, 0.02, 0.02, x=X), vk(1.50 if sx > 0 else 1.482, 0.068 * sk, 0.07 * sk, x=X), vk(1.45, 0.091 * sk, 0.094 * sk, x=X + sx * 0.008 * sk),
                  vk(1.37, 0.088 * sk, 0.092 * sk, x=X + sx * 0.01 * sk), vk(1.30, 0.068, 0.072, x=X + sx * 0.005),
                  vk(1.275, 0.05, 0.052, x=X)], "ember_cloth", sides=14, steps=3)
        arm.loft([vk(1.31, 0.03, 0.03, x=X), vk(1.27, 0.05, 0.053, x=X), vk(1.20, 0.047, 0.05, x=X),
                  vk(1.13, 0.052, 0.055, x=X), vk(1.03, 0.042, 0.043, x=X), vk(0.955, 0.034, 0.036, x=X),
                  vk(0.93, 0.02, 0.02, x=X)], "charcoal_cloth", sides=14, steps=3)
        # sleeve: a soft fold above the elbow band and in the crook of the elbow
        arm_p = Part("arm_" + tag, w_arm, line=0.55, paint=lambda co: 0.3 * exp(-((co.z - 1.325) / 0.022) ** 2)
                     + 0.26 * exp(-((co.z - 1.20) / 0.03) ** 2) * smooth(-0.02, 0.03, co.y) + 0.16 * smooth(1.05, 0.96, co.z))
        arm.into(arm_p)
        # the armhole seam: a rolled welt where the sleeve is set into the coat
        seam_n = V(sx * 0.86, 0, 0.5).normalized()
        e1 = V(0, 1, 0)
        e2 = seam_n.cross(e1).normalized()
        sc_c = V(X - sx * 0.028, 0.002, 1.448)
        pts = [sc_c + (e1 * cos(i * 2 * pi / 16) * 0.09 + e2 * sin(i * 2 * pi / 16) * 0.088) for i in range(17)]
        tube(coat, pts, [0.0125] * 17, "yellow" if sx < 0 else "red", sides=6, steps=1)
        AL = Loft([vk(1.31, 0.066, 0.07, x=X + sx * 0.004), vk(1.27, 0.052, 0.055, x=X)])
        H.loft_band(arm_p, AL, 1.268, 1.302, "yellow", th=0.012, sides=16, off=0.002)

        # bracer: heavy flared cuff, cracked through with ember light
        fa = Part("bracer_" + tag, "forearm_" + tag, line=0.55, hard=0.003)
        BR = Loft([vk(1.125, 0.03, 0.03, x=X), vk(1.12, 0.090, 0.094, x=X), vk(1.075, 0.074, 0.078, x=X),
                   vk(1.00, 0.058, 0.060, x=X), vk(0.965, 0.055, 0.057, x=X), vk(0.96, 0.03, 0.03, x=X)])
        BR.build(fa, "soot_leather", sides=12, steps=2)
        H.loft_band(fa, BR, 1.098, 1.128, "yellow", th=0.008, sides=12, off=0.002)
        H.loft_band(fa, BR, 0.962, 0.982, "yellow", th=0.007, sides=12, off=0.002)
        crack = Part("cracks_" + tag, "forearm_" + tag, line=0.0, ao=0.0)
        for k, (a0, m) in enumerate(((0.3, "ember"), (2.5, "magenta"), (4.4, "ember"))):
            keys = []
            for i in range(6):
                t = 1.45 + 2.3 * i / 5
                a = a0 + (0.34 if i % 2 else -0.24) + 0.1 * i
                r = 0.0095 if 0 < i < 5 else 0.003
                keys.append((BR.point(t, a, 0.003), r, r))
            Loft(keys).build(crack, m, sides=4, steps=1)

        # gauntlet hand: soot leather, ember knuckle guard, the nozzle glowing in the palm
        hj, hand_p = H.hand2(tag, WR, sx, "soot_leather", "soot_leather", scale=HAND_SCALE, curl=0.12, thick=1.04, line=0.4)
        hard = Part("handguard_" + tag, "hand_" + tag, line=0.35, hard=0.002)
        kg = hj["knuckle"] + V(sx * 0.02 * HAND_SCALE, 0, 0.04 * HAND_SCALE)
        hard.merge(H.ball_bm(kg, 0.044 * HAND_SCALE, "ember", squash=(0.28, 1.12, 0.9), sides=8))
        noz = Part("nozzle_" + tag, "hand_" + tag, line=0.0, ao=0.0)
        pc = hj["palm"]
        Loft([(pc + V(sx * 0.012, 0, 0), 0.034, 0.034), (pc - V(sx * 0.004, 0, 0), 0.03, 0.03),
              (pc - V(sx * 0.008, 0, 0), 0.012, 0.012)], ref=V(0, 0, 1)).build(noz, "yellow_hot", sides=10, steps=1)

    H.group("legs")
    # ======================================================== LEGS
    for sx, tag in ((1, "R"), (-1, "L")):
        X = sx * HIPX
        Rig.bone("thigh_" + tag, V(X, 0, 0.955), "pelvis")
        Rig.bone("shin_" + tag, V(X, 0, 0.52), "thigh_" + tag)
        Rig.bone("foot_" + tag, V(X, 0, 0.09), "shin_" + tag)
        w_leg = H.w_z([("shin_" + tag, 0), ("thigh_" + tag, 0.52)], soft=0.06)
        leg = Clay(voxel=0.01, smooth_iters=5, tris=2400)
        leg.loft([vk(1.03, 0.03, 0.03, x=X), vk(0.995, 0.084, 0.09, x=X), vk(0.92, 0.114, 0.116, 0.122, x=X + sx * 0.012),
                  vk(0.78, 0.106, 0.11, 0.108, x=X + sx * 0.01), vk(0.62, 0.079, 0.084, 0.082, x=X + sx * 0.003),
                  vk(0.52, 0.062, 0.068, 0.064, x=X),
                  vk(0.46, 0.058, 0.06, 0.068, x=X), vk(0.40, 0.03, 0.03, x=X)], "charcoal_cloth", sides=16, steps=4)
        # cavalier boot shaft: wide at the top, a strong calf, narrow ankle
        leg.loft([vk(0.475, 0.04, 0.04, x=X), vk(0.45, 0.070, 0.078, 0.086, x=X + sx * 0.006), vk(0.36, 0.080, 0.076, 0.108, x=X + sx * 0.002),
                  vk(0.24, 0.070, 0.066, 0.08, x=X), vk(0.13, 0.055, 0.058, 0.059, x=X), vk(0.07, 0.05, 0.05, x=X)],
                 "soot_leather", sides=16, steps=4)
        leg_p = Part("leg_" + tag, w_leg, line=0.6, paint=lambda co, X=X, sx=sx: 0.24 * exp(-((co.z - 0.52) / 0.035) ** 2)
                     * smooth(0.02, -0.03, co.y) + 0.2 * smooth(0.02, -0.05, (co.x - X) * sx) * smooth(0.5, 0.9, co.z)
                     + 0.2 * exp(-((co.z - 0.30) / 0.03) ** 2) * smooth(-0.02, 0.03, co.y))
        leg.into(leg_p)
        if sx < 0:      # one garter of magenta on the left thigh, for asymmetry
            GL = Loft([vk(0.80, 0.111, 0.114, 0.113, x=X + sx * 0.011), vk(0.72, 0.100, 0.104, 0.102, x=X + sx * 0.008)])
            H.loft_band(leg_p, GL, 0.742, 0.782, "magenta", th=0.012, sides=18, off=0.002)
            stud(leg_p, GL.point(0.5, pi / 2 + 0.5, 0.012), 0.016, "yellow", fwd=V(-0.45, 0.9, 0))

        # boot cuff: flares hard, cut into flame points, rises to guard the knee
        cuff = Part("cuff_" + tag, "shin_" + tag, line=0.6, hard=0.0025)

        def cuff_fn(u, v, X=X, sx=sx):
            a = 2 * pi * u
            pk = (0.5 + 0.5 * cos(a * 4 - pi)) ** 1.4      # four flame points
            front = 0.5 + 0.5 * sin(a)                      # tallest at the front
            h = 0.105 + 0.045 * pk + 0.085 * front ** 2
            r = 0.082 + 0.074 * v ** 1.5 * (0.5 + 0.5 * smooth(0.25, 0.6, front))      # (flat at the back, under the tails)
            x = r * cos(a)
            d = -x if X > 0 else x                          # toward the other leg: eased off before the cuffs meet
            room = abs(X) - 0.018
            if d > room:
                x *= (room + 0.006 * (1.0 - exp(-(d - room) / 0.006))) / d
            return V(X + x, -0.006 + r * 1.06 * sin(a), 0.375 + h * v)

        sheet(cuff, cuff_fn, 20, 4, "ember", "red", "yellow", 0.014, V(X, 0, 0.47), closed_u=True)
        CL = Loft([vk(0.40, 0.087, 0.082, 0.094, x=X, y=-0.006), vk(0.36, 0.088, 0.076, 0.1, x=X)])
        H.loft_band(cuff, CL, 0.362, 0.392, "yellow", th=0.01, sides=18, off=0.002)

        # the boot: heeled, long in the toe, the point curling up like a flame
        ft = Clay(voxel=0.0075, smooth_iters=4, tris=1400)
        ft.loft([(V(X, -0.10, 0.05), 0.014, 0.014), (V(X, -0.082, 0.055), 0.046, 0.052, 0.054),
                 (V(X, -0.012, 0.07), 0.058, 0.08, 0.07), (V(X, 0.075, 0.052), 0.066, 0.054, 0.052),
                 (V(X, 0.165, 0.04), 0.058, 0.04, 0.04), (V(X, 0.235, 0.044), 0.036, 0.03, 0.03),
                 (V(X, 0.285, 0.078), 0.016, 0.016), (V(X, 0.296, 0.118), 0.003, 0.003)],
                "soot_leather", sides=14, steps=3, ref=V(0, 0, 1))
        ft.loft([(V(X, 0.20, 0.04), 0.02, 0.02), (V(X, 0.222, 0.044), 0.046, 0.036), (V(X, 0.25, 0.052), 0.034, 0.03),
                 (V(X, 0.288, 0.08), 0.019, 0.019), (V(X, 0.30, 0.122), 0.004, 0.004)],
                "ember", sides=12, steps=3, ref=V(0, 0, 1))
        ft.ball(V(X, -0.07, 0.03), 0.042, "soot_leather", squash=(1.0, 1.0, 0.8))      # heel block
        ft_p = Part("foot_" + tag, "foot_" + tag, line=0.6)
        ft.into(ft_p)

    H.group("back")
    # ======================================================== CLOTH
    # the half-cape: from the clasp on the left collarbone, over the left shoulder and down the
    # back on a slant, so the coat's back and its sigil stay in view on the right. One cloth,
    # four flame points, each on its own chain.
    def cloth(*a, **k):
        """H.drape with more room over the body, without moving a bone: the chains are laid out on the
        old ellipse (skins are built on them), then the cloth itself is hung on a wider one."""
        room = k.pop("room")
        a = list(a)
        H.drape(*a, **k)
        del Part.all[-1]
        rad = a[7]

        def wide(a_, v):
            c, rx, ry = rad(a_, v)
            e = smooth(0.0, 0.16, v)
            return c, rx + room[0] * e, ry + room[1] * e
        a[7] = wide
        k["top_in"] = k.get("top_in", 0.0) * 0.72
        return H.drape(*a, make_bones=False, **k)

    cloth("cape", ["cape_1", "cape_2", "cape_3", "cape_4"], "torso", radians(138), radians(296), 1.54,
          [1.10, 0.72, 0.58, 1.0], lambda a, v: (V(0, 0, 0), 0.325, 0.185),
          ("red_cloth", "magenta", "yellow", "yellow", "ember_cloth"), th=0.018, notch=0.42, point=1.9, flare=0.2, top_in=0.42,
          back_shift=0.03, bands=(0.82, 0.93), room=(0.03, 0.02))      # (a big plain field of red; the border is narrow)
    H.group("cloth")
    # the coat's tails: one skirt from hip to hip round the back, cut into four long tongues
    cloth("tails", ["tail_1", "tail_2", "tail_3", "tail_4"], "pelvis", radians(146), radians(394), 1.06,
          [0.60, 0.33, 0.27, 0.66], lambda a, v: (V(0, 0, 0), 0.165, 0.128),
          # no gold rim here: the brightest lines belong to the top half of her
          ("ember_cloth", "red_cloth", "red_cloth", "yellow", "red_cloth"), th=0.018, notch=0.55, point=1.9, flare=0.55,
          back_shift=0.04, bands=(0.78, 0.94), room=(0.030, 0.042))

    # sash ends hanging from the knot, with tassels
    for k, (ln, wd, m, yoff) in enumerate(((0.50, 0.085, "yellow", 0.055), (0.38, 0.072, "magenta", 0.0))):
        K = V(0.17, 0.035 + yoff * 0.3, 1.04)

        def sfn(u, v, K=K, ln=ln, wd=wd, yoff=yoff):
            return V(K.x + 0.03 + 0.05 * v + 0.012 * sin(u * pi * 2 + v * 5), K.y + (u - 0.5) * wd * (1 + 0.3 * v) + yoff * v,
                     K.z - ln * v)

        names = ["sash_%da" % (k + 1), "sash_%db" % (k + 1)]
        Rig.bone(names[0], sfn(0.5, 0), "pelvis")
        Rig.bone(names[1], sfn(0.5, 0.5), names[0])
        sp = Part("sash_%d" % (k + 1), H.w_chain(names, [0.5], lambda co, K=K, ln=ln: H.clamp01((K.z - co.z) / ln), soft=0.2),
                  line=0.45, ao=0.5)
        clear = lambda u, v, sfn=sfn: sfn(u, v) + V(0.062 * smooth(0.0, 0.25, v), 0.0, 0.0)      # outside the tails, not through them
        sheet(sp, clear, 3, 10, m, m, m, 0.012, V(0, 0, 0.8))
        e = clear(0.5, 1.0)
        tube(sp, [e + V(0, 0, 0.02), e, e + V(0, 0, -0.03), e + V(0, 0, -0.10), e + V(0, 0, -0.135)],
             [0.012, 0.032, 0.037, 0.022, 0.003], "ember" if m == "yellow" else "yellow", sides=8, steps=2)


if __name__ == "__main__":
    build()
    out = None if NOEXPORT else (OUT_OVERRIDE or OUT)
    hero_sides.keep_apart()
    arm_obj, mesh_obj, hull_obj = H.finish("Fire", out)
    if PREVIEW:
        os.makedirs(PREVIEW, exist_ok=True)
        if "--face" in argv:      # close-ups of the mask
            H.render_previews(PREVIEW, "fire_face_" + MASK, views={"front": (0, 2.6, 1.74), "q": (-1.5, 2.1, 1.80), "side": (-2.6, 0.25, 1.74)},
                              res=(520, 600), target=V(0, 0.05, 1.725), lens=110)
        else:
            H.render_previews(PREVIEW, "fire_" + MASK)

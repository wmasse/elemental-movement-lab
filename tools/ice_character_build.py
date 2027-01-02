# Builds the ICE hero ("Ilse Varn, the Needle") and exports assets/characters/ice/ice.glb
#
#   blender.exe --background --python tools/ice_character_build.py -- [preview_dir] [--noexport] [--variant=a|b|c] [--out=path]
#
# Second-generation build (the first skinned one is kept as ice_v1.glb; its script is in git
# history). Everything shared with the other heroes lives in tools/hero_lib.py.
#
# The design: a struck-off champion speed-skater who fences with frost. Shape language: needles,
# long diagonals and cut facets; nothing round. A fencing jacket closed on a slant, a fin-crested
# racing helm with one lit visor slit, a fur collar thrown over the left shoulder, a cluster of
# ice growing from the right shoulder down to the casting hand (which glows), the other arm
# plain, long coat tails that end in points, greaves with knee spikes, skate blades.
# Value plan (pass 3; it was a near-black blob at game distance): darkest at the feet (leather
# boots, dark suit legs), mid glacier blue coat, pale steel plate on the yoke / bracer / greaves,
# and the lightest values at the top: white fur, ice spires on the right shoulder, the ice crest.
# Seen from behind the identity is: three-bladed crest, white pelt left / ice spires right,
# a pale plate triangle between the shoulder blades, two long swallow-tail points.
#
# Parts: torso, head, arms, legs, cloth (coat tails), back (fur mantle), prop (skate blades).
# Bone names and the bind pose are what scripts/characters/ice_character.gd expects.
import bpy, bmesh, os, sys
from math import sin, cos, pi, radians, sqrt, exp, atan2

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import hero_lib as H
import hero_sides
from hero_lib import V, vk, smooth, lerp, Loft, Clay, Surf, Part, Rig, sheet, tube, gem, stud, plate

OUT = os.path.join(HERE, "..", "assets", "characters", "ice", "ice.glb")
argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
NOEXPORT = "--noexport" in argv
PREVIEW = next((a for a in argv if not a.startswith("--")), "")
VARIANT = next((a.split("=")[1] for a in argv if a.startswith("--variant=")), "a")
OUT_OVERRIDE = next((a.split("=", 1)[1] for a in argv if a.startswith("--out=")), "")

PAL = {
    "navy": "#5e96d6",           # sleeves, collar: mid glacier blue
    "navy_deep": "#2b3276",      # race suit (legs, forearms, neck): dark steel blue
    "navy_lite": "#a4bfe6",      # polished plate: pale steel
    "cyan": "#56ccf2",
    "violet": "#7b6af0",
    "violet_lt": "#b0a3ff",
    "mint": "#a4f5d6",
    "snow": "#f4f9ff",
    "ice": "#cfefff",
    "visor": "#060918",
    "mint_hot": "#c4ffe6",      # the same mint, lit: visor slit, casting hand, blade edges
    # pass 3: one colour was standing in for two substances. The new names CONTAIN the old ones, so
    # a dye that lists "ice_navy_deep" / "ice_cyan" / "ice_ice" still colours them (skins.gd rule 1).
    "navy_deep_leather": "#151c40",      # boots, the plain glove, the belt: the darkest value
    "cyan_ice": "#8fdcf7",               # cut ice (crest root, shoulder spires, arm blade)
    "ice_mask": "#e6f1fb",               # the pale face plate
    # small and dark from behind: the coat's back and tails are now clearly lighter than sleeves and legs
    "navy_coat": "#9cc6ee",
}

J_PELVIS = V(0, 0, 1.00)
J_SPINE = V(0, 0, 1.09)
J_CHEST = V(0, 0, 1.30)
J_HEAD = V(0, 0, 1.545)
SHX, SH_Z, EL_Z, WR_Z = 0.200, 1.455, 1.185, 0.935
HIPX, HIP_Z, KNEE_Z, ANK_Z, BLADE_Z = 0.086, 0.975, 0.545, 0.135, 0.058
HEAD_SCALE = 1.24          # (was 1.16: small at game distance; only the eye bones move with it)
HAND_SCALE = 1.32
TAIL_Z = {"F": (1.095, 0.93, 0.79, 0.665), "B": (1.095, 0.88, 0.68, 0.50)}


def w_torso():
    return H.w_z([("pelvis", 0), ("spine", 1.09), ("chest", 1.30)], soft=[0, 0.06, 0.07])


def shard(part, base, tip, r, mat, n=4, rot=0.0, waist=0.35):
    """A cut crystal: n-sided, widest a little above the base, ending in a point."""
    d = tip - base
    ax = d.normalized()
    ref = V(0, 1, 0) if abs(ax.y) < 0.9 else V(1, 0, 0)
    e1 = ref.cross(ax).normalized()
    e2 = ax.cross(e1).normalized()
    bm = bmesh.new()
    b0 = bm.verts.new(base)
    ring = [bm.verts.new(base + d * waist + (e1 * cos(rot + i * 2 * pi / n) + e2 * sin(rot + i * 2 * pi / n)) * r) for i in range(n)]
    t0 = bm.verts.new(tip)
    m = H.mi(mat)
    for i in range(n):
        k = (i + 1) % n
        bm.faces.new((b0, ring[k], ring[i])).material_index = m
        bm.faces.new((ring[i], ring[k], t0)).material_index = m
    part.merge(bm)


def fin(part, prof, width, mat_lo, mat_hi, n=14, split=0.5):
    """A blade with a wedge section standing on a curve. prof(u) -> (root point, tip point);
    width(u) -> half width at the root. Two-tone: mat_lo at the root, mat_hi toward the edge."""
    bm = bmesh.new()
    rows = []
    for i in range(n + 1):
        u = i / n
        a, b = prof(u)
        w = width(u)
        m = a.lerp(b, split)
        rows.append((bm.verts.new(a + V(w, 0, 0)), bm.verts.new(a - V(w, 0, 0)),
                     bm.verts.new(m + V(w * (1 - split) * 0.9, 0, 0)), bm.verts.new(m - V(w * (1 - split) * 0.9, 0, 0)),
                     bm.verts.new(b)))
    lo, hi = H.mi(mat_lo), H.mi(mat_hi)
    for (r0, l0, rm0, lm0, t0), (r1, l1, rm1, lm1, t1) in zip(rows, rows[1:]):
        bm.faces.new((r0, r1, rm1, rm0)).material_index = lo
        bm.faces.new((l1, l0, lm0, lm1)).material_index = lo
        bm.faces.new((rm0, rm1, t1, t0)).material_index = hi
        bm.faces.new((lm1, lm0, t0, t1)).material_index = hi
    for row in (rows[0], rows[-1]):
        r, l, rm, lm, t = row
        bm.faces.new((r, rm, t, lm, l)).material_index = lo
    for (r0, l0, rm0, lm0, t0), (r1, l1, rm1, lm1, t1) in zip(rows, rows[1:]):
        bm.faces.new((l0, l1, r1, r0)).material_index = lo      # closed underneath, so the normals sort themselves out
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    part.merge(bm)


def skirt(a, z, off=0.0):
    t = H.clamp01((1.10 - z) / 0.7)
    rx = 0.128 + 0.16 * t ** 0.7 + off
    ry = (0.10 + 0.12 * t ** 0.7 if sin(a) >= 0 else 0.102 + 0.21 * t ** 0.75) + off
    return V(rx * cos(a), ry * sin(a) - 0.01 * t, z)


def build():
    H.reset()
    H.make_materials(PAL, "ice_")
    Rig.bone("pelvis", J_PELVIS, None)
    Rig.bone("spine", J_SPINE, "pelvis")
    Rig.bone("chest", J_CHEST, "spine")
    Rig.bone("head", J_HEAD, "chest")

    # ======================================================== TORSO
    H.group("torso")
    body = Clay(voxel=0.011, smooth_iters=6, tris=3000)
    body.loft([vk(0.86, 0.03, 0.03), vk(0.90, 0.122, 0.092, 0.108), vk(0.96, 0.148, 0.104, 0.124),
               vk(1.03, 0.132, 0.094, 0.104), vk(1.10, 0.104, 0.08, 0.078), vk(1.18, 0.116, 0.09, 0.084),
               vk(1.30, 0.146, 0.116, 0.098, y=0.004), vk(1.38, 0.166, 0.124, 0.106, y=0.006),
               vk(1.445, 0.162, 0.104, 0.1, y=0.004), vk(1.49, 0.11, 0.084, 0.09), vk(1.53, 0.052, 0.05, 0.055),
               vk(1.60, 0.046, 0.046, 0.048), vk(1.63, 0.03, 0.03)], "navy_deep", sides=20, steps=4)
    for sx in (1, -1):
        body.ball(V(sx * 0.178, 0.0, 1.452), 0.064, "navy_deep", squash=(1.0, 0.95, 0.9))
        body.ball(V(sx * 0.08, -0.02, 1.49), 0.055, "navy_deep", squash=(1.3, 0.9, 0.55))
    torso_p = Part("torso", w_torso(), line=0.55)
    body.into(torso_p)
    TS = Surf(body)

    # fencing jacket: wraps right over left, the closing edge runs on a slant from the left
    # collarbone to the right hip; a high collar
    z0, z1 = 1.075, 1.515

    def edge(z):      # angle of the closing edge at height z
        return radians(lerp(58, 118, H.clamp01((z - z0) / (z1 - z0))))

    def jacket_fn(u, v):
        z = lerp(z0, z1, v) - 0.05 * (1 - v) * exp(-((u - 0.0) / 0.12) ** 2)      # a point at the hip end of the edge
        a = edge(z) + 2 * pi * u * 1.045                                            # overlaps itself a little
        return TS.hit(a, z, 0.015 + 0.012 * smooth(0.9, 1.0, u) + 0.004 * sin(pi * v))

    coat = Part("coat", w_torso(), line=0.6, paint=H.paint_add(
        H.paint_folds(5, 0.2, ztop=1.44, zbot=1.08, phase=1.1), lambda co: 0.2 * smooth(1.2, 1.10, co.z)))
    sheet(coat, jacket_fn, 40, 14, "navy_coat", "violet", "cyan", 0.014, V(0, 0, 1.3), relax=1)
    trim = Part("coat_trim", w_torso(), line=0.3)
    pts = [jacket_fn(1.0, v / 12.0) for v in range(13)]
    tube(trim, pts, [0.009] * 13, "cyan", sides=6, steps=2)
    # two diamond clasps down the edge
    for v in (0.3, 0.52):      # (a third would sit under the pelt and poke through it)
        c = jacket_fn(0.985, v)
        a = atan2(c.y, c.x)
        gem(trim, c + V(cos(a), sin(a), 0) * 0.012, 0.02, 0.012, 0.03, "violet_lt", fwd=V(cos(a), sin(a), 0))
    # chest chevron: a lighter panel over the right breast, cut like a blade
    chev = Part("chevron", w_torso(), line=0.45, hard=0.002)

    def chev_fn(u, v):
        z = lerp(1.26, 1.46, v)
        a = radians(lerp(8, 52 - 26 * (1 - v), u))
        return TS.hit(a, z + 0.04 * u, 0.036)
    sheet(chev, chev_fn, 6, 5, "navy_lite", "navy_lite", "cyan", 0.01, V(0, 0, 1.3))
    # the yoke: a pale plate between the shoulder blades, cut to a point down the spine. From the
    # player camera this is the big light shape of the upper body.
    yoke = Part("yoke", w_torso(), line=0.5, hard=0.003)

    def yoke_fn(u, v):
        half = radians(84) * (1 - v) ** 0.8 + radians(3.5)
        a = radians(270) + half * (2 * u - 1)
        z = lerp(1.435, 1.13, v) + 0.03 * abs(2 * u - 1) * (1 - v)
        return TS.hit(a, z, 0.038 + 0.012 * (1 - v))
    sheet(yoke, yoke_fn, 16, 8, "ice_mask", "navy_lite", "violet", 0.012, V(0, 0, 1.3))
    for u in (0.16, 0.84):
        c = yoke_fn(u, 0.14)
        d = V(c.x, c.y, 0).normalized()
        stud(yoke, c + d * 0.008, 0.012, "violet", fwd=d, h=0.008)
    # down the middle of it, three cuts of ice growing out of the spine: the back's own detail
    spine = Part("spine_ice", w_torso(), line=0.45, ao=0.4, sharp=30.0, edge=1.0)
    for v, r, ln, mat in ((0.30, 0.034, 0.085, "cyan_ice"), (0.56, 0.027, 0.066, "cyan_ice"), (0.78, 0.019, 0.048, "violet_lt")):
        c = yoke_fn(0.5, v)
        gem(spine, c + V(0, -0.004, 0), r, 0.022, ln * 0.62, mat, fwd=V(0, -1, 0))
    # belt (leather) with a cut-ice buckle
    belt = Part("belt", w_torso(), line=0.5)
    H.surf_band(belt, TS, 1.082, 0.06, "navy_deep_leather", th=0.02, off=0.01, sides=28, bevel=0.3)
    H.surf_band(belt, TS, 1.082, 0.018, "violet", th=0.006, off=0.03, sides=28, bevel=0.3)
    bk = Part("buckle", w_torso(), line=0.4, hard=0.002)
    BK = TS.hit(radians(70), 1.082, 0.036)
    gem(bk, BK, 0.04, 0.02, 0.055, "ice", fwd=V(cos(radians(70)), sin(radians(70)), 0))
    # standing collar, higher at the back, open at the throat
    col = Part("collar", "chest", line=0.55)

    def collar_fn(u, v):
        a = radians(90 + 38) + radians(360 - 76) * u
        back = 0.5 - 0.5 * cos(2 * pi * u)
        h = 0.06 + 0.065 * back
        r = 1.0 + 0.32 * v ** 1.5
        return V(0.086 * r * cos(a), -0.006 + 0.088 * r * sin(a) - 0.02 * v * back, 1.5 + h * v)
    sheet(col, collar_fn, 20, 4, "navy", "violet", "cyan", 0.012, V(0, 0, 1.6))

    # ======================================================== BACK: fur mantle over the left shoulder
    H.group("back")
    fur = Clay(voxel=0.012, smooth_iters=3, tris=2200)
    import random
    rnd = random.Random(5)
    ring = []
    for i in range(15):
        a = radians(118 + 250 * i / 14.0)      # from the front-left, round the back, to the right side
        k = i / 14.0
        big = 0.088 - 0.042 * k                # thick on the left, thin where it ends on the right
        ring.append((V(0.192 * cos(a), -0.014 + 0.145 * sin(a), 1.478 + 0.025 * sin(a) - 0.03 * k), big))
    for (p0, r0), (p1, r1) in zip(ring, ring[1:]):
        fur.capsule(p0, p1, r0, r1, "snow")
    for (p, r) in ring[:11]:
        for _ in range(3):      # tufts
            d = V(rnd.uniform(-1, 1), rnd.uniform(-1, 1), rnd.uniform(-0.8, 0.5)).normalized()
            fur.ball(p + d * r * 0.8, r * 0.55, "snow")
    # the tail of the pelt hangs down the left front
    fur.loft([(ring[0][0], 0.055, 0.045), (ring[0][0] + V(0.0, 0.03, -0.07), 0.046, 0.036), (ring[0][0] + V(0.008, 0.035, -0.14), 0.03, 0.026),
              (ring[0][0] + V(0.014, 0.03, -0.2), 0.006, 0.006)], "snow", sides=10, steps=3, ref=V(0, 1, 0))
    fur_p = Part("fur", "chest", line=0.6, ao=0.6)
    fur.into(fur_p)
    gem(fur_p, ring[0][0] + V(0.0, 0.098, -0.03), 0.030, 0.018, 0.042, "violet", fwd=V(-0.3, 1, 0))

    # ======================================================== HEAD: the racing helm
    H.group("head")

    def hs(p):
        return J_HEAD + (p - J_HEAD) * HEAD_SCALE

    head_p = Part("head", "head", line=0.6, scale=(J_HEAD, HEAD_SCALE))
    HC = V(0, 0.012, 1.672)
    ha, hb, hc = 0.094, 0.11, 0.122
    helm = Clay(voxel=0.009, smooth_iters=4, tris=1500)
    keys = [vk(1.53, 0.046, 0.046), vk(1.565, 0.05, 0.05)]
    for dz in (-0.1, -0.066, -0.02, 0.04, 0.088, 0.112, 0.1215):
        s = sqrt(max(1 - (dz / hc) ** 2, 0.0004))
        keys.append(vk(HC.z + dz, ha * s, hb * s, hb * s * 1.12, y=HC.y))
    helm.loft(keys, "navy", sides=16, steps=3)
    helm.into(head_p, lambda c: "navy_deep" if c.z < HC.z - 0.05 else "navy_lite")      # a pale steel dome
    HS = Surf(helm, centre=V(0, HC.y, 0))
    rim = [HS.hit(radians(150) + radians(240) * (i / 24.0), HC.z - 0.05, 0.004) for i in range(25)]
    tube(head_p, rim, [0.009] * 25, "violet", sides=6, steps=1)      # the seam of the dome, piped

    def face_y(x, z, off):
        arg = 1 - (x / (ha + off)) ** 2 - (z / (hc + off)) ** 2
        y = (hb + off) * sqrt(max(arg, 0.10))
        y += 0.016 * exp(-(x / 0.03) ** 2) * exp(-((z + 0.05) / 0.05) ** 2)      # the helm comes to a keel over nose and chin
        y += 0.010 * exp(-((z - 0.05) / 0.014) ** 2)                               # brow edge over the visor
        return y

    def on_face(off):
        return lambda x, z, h: V(HC.x + x, HC.y + face_y(x, z, off) + h, HC.z + z)

    # face plate: pale, sharp chin, cut away round the eyes
    plate_p = Part("faceplate", "head", line=0.5, hard=0.002, scale=(J_HEAD, HEAD_SCALE), sharp=55.0)
    zs = [-0.145, -0.115, -0.07, -0.02, 0.03, 0.07, 0.1]
    ws = [0.004, 0.034, 0.064, 0.082, 0.094, 0.09, 0.06]

    def mask_fn(u, v):
        z = H.catmull(zs, v * 6.0)
        w = H.catmull(ws, v * 6.0)
        x = (2 * u - 1) * w
        return V(HC.x + x, HC.y + face_y(x, z, 0.01), HC.z + z)
    sheet(plate_p, mask_fn, 14, 14, "ice_mask", "navy_deep", "cyan", 0.014, HC)
    marks = Part("face_marks", "head", line=0.0, ao=0.3, scale=(J_HEAD, HEAD_SCALE))
    glow = Part("face_glow", "head", line=0.0, ao=0.0, scale=(J_HEAD, HEAD_SCALE))
    # the visor: one dark band, swept up at the temples, a lit slit inside it
    vis = [(-0.092, 0.05), (-0.06, 0.012), (-0.02, 0.0), (0.02, 0.0), (0.06, 0.012), (0.092, 0.05), (0.07, 0.046),
           (0.03, 0.036), (-0.03, 0.036), (-0.07, 0.046)]
    plate(marks, vis, on_face(0.0105), 0.003, "visor", cuts=1)
    # The lit slits are her eyes (scripts/characters/face.gd): each on its own bone, so they
    # blink, narrow, widen and track inside the dark band.
    for sx in (1, -1):
        slit = [(0.012, 0.014), (0.05, 0.02), (0.08, 0.04), (0.046, 0.03), (0.012, 0.026)]
        etag = "R" if sx > 0 else "L"
        Rig.bone("eye_" + etag, hs(on_face(0.0135)(sx * 0.044, 0.025, 0.0)), "head")
        eg = Part("face_eye_" + etag, "eye_" + etag, line=0.0, ao=0.0, scale=(J_HEAD, HEAD_SCALE))
        plate(eg, [(sx * x, z) for x, z in (slit if sx > 0 else slit[::-1])], on_face(0.0135), 0.003, "mint_hot", cuts=0)
        # cheek vents: two thin cuts
        for k in (0, 1):
            cut = [(0.04 + 0.012 * k, -0.05 - 0.022 * k), (0.066 + 0.006 * k, -0.034 - 0.022 * k),
                   (0.066 + 0.006 * k, -0.026 - 0.022 * k), (0.04 + 0.012 * k, -0.042 - 0.022 * k)]
            plate(marks, [(sx * x, z) for x, z in (cut if sx > 0 else cut[::-1])], on_face(0.0105), 0.003, "cyan", cuts=0)
    # the crest: a skate blade of ice from the brow over the crown, standing proud at the back
    # Pass 3: it was a 2 cm sheet, a hairline from behind. Now a wedge (wide root, knife edge)
    # that stands much taller at the back, plus two shorter fins swept back and out from the
    # temples: from the player camera the head ends in three blades.
    crest = Part("crest", "head", line=0.6, hard=0.0, scale=(J_HEAD, HEAD_SCALE), sharp=30.0, edge=1.0)
    ck = 1.14 if VARIANT != "b" else 0.55
    # (root y, root z, edge y, edge z) from the brow over the crown to the nape, relative to HC:
    # the edge climbs in one line to a single apex behind the head, then cuts back in (a shark fin)
    prof = [(0.105, 0.050, 0.107, 0.07), (0.07, 0.084, 0.066, 0.136), (0.0, 0.106, -0.006, 0.165), (-0.05, 0.098, -0.08, 0.198),
            (-0.09, 0.074, -0.17, 0.236), (-0.11, 0.046, -0.285, 0.27), (-0.118, 0.030, -0.18, 0.125), (-0.112, -0.046, -0.128, -0.030)]

    def crest_prof(u):
        t = u * (len(prof) - 1)
        i = min(int(t), len(prof) - 2)
        f = t - i
        y0, z0, y1, z1 = [lerp(prof[i][k], prof[i + 1][k], f) for k in range(4)]
        root = V(0, HC.y + y0, HC.z + z0)
        return root, root + (V(0, HC.y + y1, HC.z + z1) - root) * ck
    fin(crest, crest_prof, lambda u: 0.005 + 0.027 * sin(pi * u) ** 0.7, "cyan_ice", "ice", n=14, split=0.4)
    if VARIANT != "b":
        for sx in (1, -1):      # temple fins: low, swept hard back
            shard(crest, HC + V(sx * 0.078, -0.03, 0.035), HC + V(sx * 0.182, -0.225, 0.095), 0.038, "ice", n=4, rot=0.6, waist=0.3)
    # ear discs where the fin's strap would sit
    for sx in (1, -1):
        stud(head_p, HC + V(sx * 0.096, -0.005, -0.005), 0.034, "navy_lite", fwd=V(sx, 0, 0), h=0.016)      # plate
        stud(glow, HC + V(sx * 0.108, -0.005, -0.005), 0.014, "mint_hot", fwd=V(sx, 0, 0), h=0.008)

    # ======================================================== ARMS
    H.group("arms")
    for sx, tag in ((1, "R"), (-1, "L")):
        X = sx * SHX
        Rig.bone("arm_u_" + tag, V(X, 0, SH_Z), "chest")
        Rig.bone("arm_l_" + tag, V(X, 0, EL_Z), "arm_u_" + tag)
        Rig.bone("hand_" + tag, V(X, 0, WR_Z), "arm_l_" + tag)
        w_arm = H.w_z([("arm_l_" + tag, 0), ("arm_u_" + tag, EL_Z)], soft=0.05)
        arm = Clay(voxel=0.009, smooth_iters=5, tris=1500)
        arm.loft([vk(1.52, 0.02, 0.02, x=X), vk(1.495, 0.064, 0.066, x=X), vk(1.45, 0.083, 0.086, x=X + sx * 0.01),
                  vk(1.37, 0.075, 0.078, x=X + sx * 0.01), vk(1.28, 0.057, 0.06, x=X + sx * 0.003), vk(1.185, 0.048, 0.051, x=X),
                  vk(1.12, 0.05, 0.053, x=X), vk(1.03, 0.042, 0.043, x=X), vk(0.955, 0.033, 0.035, x=X),
                  vk(0.93, 0.02, 0.02, x=X)], "navy", sides=14, steps=3)
        arm_p = Part("arm_" + tag, w_arm, line=0.55)
        arm.into(arm_p, (lambda c: "navy_deep" if c.z < 1.122 else None))
        AL = Loft([vk(1.30, 0.061, 0.064, x=X + sx * 0.003), vk(1.24, 0.053, 0.056, x=X)])
        H.loft_band(arm_p, AL, 1.25, 1.278, "violet", th=0.008, sides=14, off=0.001)

        fa = Part("bracer_" + tag, "arm_l_" + tag, line=0.55, hard=0.003)
        if sx > 0:
            # the casting arm: a gauntlet of cut ice, crystals growing back toward the elbow
            BR = Loft([vk(1.135, 0.03, 0.03, x=X), vk(1.13, 0.068, 0.07, x=X), vk(1.05, 0.06, 0.062, x=X),
                       vk(0.975, 0.048, 0.05, x=X), vk(0.955, 0.03, 0.03, x=X)])
            BR.build(fa, "ice", sides=6, steps=1)
            ic = Part("ice_arm", "arm_l_" + tag, line=0.45, ao=0.4, sharp=30.0, edge=1.0)
            # the arm blade: one long fin from the wrist back past the elbow (a duellist's guard)
            shard(ic, V(X + 0.04, -0.02, 1.0), V(X + 0.1, -0.2, 1.33), 0.042, "cyan_ice", n=4, rot=0.78, waist=0.3)
            shard(ic, V(X + 0.04, 0.02, 1.03), V(X + 0.125, 0.03, 1.13), 0.026, "ice")
            shard(ic, V(X + 0.03, -0.035, 0.99), V(X + 0.075, -0.11, 1.06), 0.022, "violet_lt")
            # the shoulder: her focal back prop. A cluster of spires growing up, out and BACK from
            # the right shoulder (the left carries the pelt). The tall ones grow from the chest, so
            # they do not swing through the head when the arm lifts; the low ones ride the arm.
            S0 = V(X + 0.02, 0, 1.47)
            sp = Part("ice_spire", "chest", line=0.55, ao=0.4, sharp=30.0, edge=1.0)
            shard(sp, S0 + V(-0.02, -0.02, -0.04), S0 + V(0.135, -0.12, 0.37), 0.09, "ice", n=5, rot=0.3, waist=0.3)
            shard(sp, S0 + V(-0.05, -0.06, -0.02), S0 + V(-0.03, -0.23, 0.22), 0.05, "cyan_ice", n=4, waist=0.3)
            shard(sp, S0 + V(0.0, -0.07, -0.03), S0 + V(0.13, -0.33, 0.12), 0.06, "violet_lt", n=4, rot=0.5)
            sh = Part("ice_shoulder", "arm_u_" + tag, line=0.5, ao=0.4, sharp=30.0, edge=1.0)
            shard(sh, S0 + V(0.03, -0.02, -0.03), S0 + V(0.285, -0.13, 0.18), 0.066, "ice", n=4, rot=0.2)
            shard(sh, S0 + V(0.02, 0.04, -0.03), S0 + V(0.16, 0.08, 0.085), 0.044, "cyan_ice", n=4)
            shard(sh, S0 + V(0.04, 0.0, -0.04), S0 + V(0.18, -0.02, -0.085), 0.04, "ice", n=4)
        else:
            BR = Loft([vk(1.135, 0.03, 0.03, x=X), vk(1.13, 0.062, 0.065, x=X), vk(1.05, 0.054, 0.056, x=X),
                       vk(0.975, 0.045, 0.047, x=X), vk(0.955, 0.03, 0.03, x=X)])
            BR.build(fa, "navy_lite", sides=10, steps=2)
            H.loft_band(fa, BR, 1.104, 1.13, "violet", th=0.007, sides=12, off=0.002)
            H.loft_band(fa, BR, 0.962, 0.982, "cyan", th=0.006, sides=12, off=0.002)
            # plain shoulder cap under the fur
            cap = Part("cap_L", "arm_u_" + tag, line=0.55, hard=0.003)
            S0 = V(X - 0.012, 0, 1.468)
            A = V(-0.55, 0, 0.83).normalized()
            Bv = V(-0.83, 0, -0.55).normalized()

            def cap_fn(u, v, S0=S0, A=A, Bv=Bv):
                th = radians(-120 + 240 * u)
                ph = radians(6) + radians(70) * v
                r = 0.104 + 0.05 * v ** 2 * (0.5 + 0.5 * cos(th))
                return S0 + (A * cos(ph) + (Bv * cos(th) + V(0, 1, 0) * sin(th)) * sin(ph)) * r
            sheet(cap, cap_fn, 10, 4, "navy_lite", "violet", "cyan", 0.012, S0)

        hm = "mint" if sx > 0 else "navy_deep_leather"
        hj, hand_p = H.hand2(tag, V(X, 0, WR_Z), sx, hm, hm, scale=HAND_SCALE, curl=0.1, thick=0.9,
                             line=0.4, ao=0.5 if sx > 0 else 1.0, length=1.12)
        if sx > 0:
            gp = Part("hand_glow", "hand_" + tag, line=0.0, ao=0.0)
            gp.merge(H.ball_bm(hj["palm"] - V(0.004, 0, 0), 0.03, "mint_hot", squash=(0.3, 1, 1)))

    # ======================================================== LEGS
    H.group("legs")
    for sx, tag in ((1, "R"), (-1, "L")):
        X = sx * HIPX
        Rig.bone("leg_u_" + tag, V(X, 0, HIP_Z), "pelvis")
        Rig.bone("leg_l_" + tag, V(X, 0, KNEE_Z), "leg_u_" + tag)
        Rig.bone("foot_" + tag, V(X, 0, ANK_Z), "leg_l_" + tag)
        Rig.bone("blade_" + tag, V(X, 0, BLADE_Z), "foot_" + tag)
        w_leg = H.w_z([("leg_l_" + tag, 0), ("leg_u_" + tag, KNEE_Z)], soft=0.06)
        leg = Clay(voxel=0.01, smooth_iters=5, tris=2200)
        leg.loft([vk(1.03, 0.03, 0.03, x=X), vk(0.995, 0.078, 0.086, x=X), vk(0.92, 0.1, 0.106, 0.11, x=X + sx * 0.006),
                  vk(0.78, 0.09, 0.098, 0.096, x=X + sx * 0.004), vk(0.64, 0.068, 0.074, x=X), vk(0.545, 0.056, 0.064, 0.058, x=X),
                  vk(0.46, 0.058, 0.056, 0.07, x=X), vk(0.34, 0.05, 0.05, 0.062, x=X), vk(0.22, 0.04, 0.042, 0.044, x=X),
                  vk(0.17, 0.04, 0.042, x=X), vk(0.14, 0.02, 0.02, x=X)], "navy_deep", sides=16, steps=4)
        leg_p = Part("leg_" + tag, w_leg, line=0.6, paint=lambda co: 0.24 * exp(-((co.z - 0.555) / 0.035) ** 2) * smooth(0.02, -0.04, co.y)
                     + 0.2 * exp(-((co.z - 0.94) / 0.03) ** 2))
        leg.into(leg_p)
        # racing stripe down the outside of the thigh
        LL = Loft([vk(0.92, 0.1, 0.106, 0.11, x=X + sx * 0.006), vk(0.78, 0.09, 0.098, 0.096, x=X + sx * 0.004), vk(0.64, 0.068, 0.074, x=X)])
        pts = [LL.point(t / 5.0 * 2.0, 0.0 if sx > 0 else pi, 0.004) for t in range(6)]
        tube(leg_p, pts, [0.016, 0.02, 0.02, 0.018, 0.014, 0.008], "violet", sides=6, steps=2, flat=0.35)

        # greave: a long cut plate on the shin, the knee guard rising to a point
        gr = Part("greave_" + tag, "leg_l_" + tag, line=0.6, hard=0.003, sharp=45.0)

        def greave_fn(u, v, X=X):
            a = radians(90 - 72 + 144 * u)
            edge = abs(2 * u - 1)
            z = lerp(0.2 + 0.05 * edge, 0.53 - 0.06 * edge, v)
            front = max(0.0, cos(a - pi / 2))
            z += 0.15 * v ** 2 * front ** 4          # the knee spike
            r = lerp(0.05, 0.064, v) + 0.01
            ry = r * (1.0 if sin(a) >= 0 else 1.15)
            return V(X + r * cos(a), ry * sin(a) + 0.03 * v ** 2 * front ** 3, z)
        sheet(gr, greave_fn, 10, 6, "cyan", "navy_lite", "ice", 0.012, V(X, 0, 0.37),
              mat_fn=lambda u, v: "navy_lite" if abs(u - 0.5) > 0.22 else None)

        # skate boot
        ft = Clay(voxel=0.0075, smooth_iters=4, tris=1200)
        ft.loft([(V(X, -0.085, 0.11), 0.012, 0.012), (V(X, -0.07, 0.115), 0.04, 0.048), (V(X, -0.01, 0.135), 0.05, 0.075, 0.07),
                 (V(X, 0.06, 0.11), 0.052, 0.046, 0.046), (V(X, 0.14, 0.094), 0.046, 0.034, 0.034),
                 (V(X, 0.2, 0.09), 0.03, 0.026, 0.026), (V(X, 0.235, 0.088), 0.006, 0.006)],
                "navy_deep_leather", sides=14, steps=3, ref=V(0, 0, 1))
        ft.loft([vk(0.26, 0.03, 0.03, x=X), vk(0.23, 0.05, 0.052, 0.056, x=X), vk(0.16, 0.047, 0.05, 0.052, x=X),
                 vk(0.12, 0.03, 0.03, x=X)], "navy_deep_leather", sides=12, steps=2)
        ft_p = Part("foot_" + tag, "foot_" + tag, line=0.6)
        ft.into(ft_p)
        BL = Loft([vk(0.245, 0.05, 0.052, 0.056, x=X), vk(0.2, 0.048, 0.05, 0.053, x=X)])
        H.loft_band(ft_p, BL, 0.216, 0.242, "violet", th=0.008, sides=14, off=0.002)

        # the blade: its own bone (the script folds it away off the ice)
        H.group("prop")
        bl = Part("blade_" + tag, "blade_" + tag, line=0.55, hard=0.0, sharp=30.0)
        prof = [(-0.13, 0.0), (0.19, 0.0), (0.245, 0.02), (0.268, 0.06), (0.235, 0.048), (0.18, 0.048), (0.12, 0.058), (-0.06, 0.058), (-0.115, 0.048)]
        plate(bl, prof if sx < 0 else prof, lambda y, z, h, X=X: V(X + h - 0.006, y, z), 0.012, "mint", cuts=0, rim_mat="ice")
        for y in (-0.05, 0.1):      # stanchions up to the sole
            prism_pts = [V(X, y, 0.05), V(X, y, 0.095)]
            tube(bl, prism_pts, [0.014, 0.018], "navy_lite", sides=6, steps=1)
        H.group("legs")

    # ======================================================== CLOTH: the coat's four tails
    H.group("cloth")
    for key in ("F", "B"):
        for sx, side in ((1, "R"), (-1, "L")):
            name = key + side
            zj = TAIL_Z[key]

            def ang(u, key=key, sx=sx):
                a = radians(lerp(2, 66, u)) if key == "F" else radians(lerp(354, 285, u))      # (pass 3: an open back vent, the dark legs show between the tails)
                return a if sx > 0 else pi - a

            def wide(u, key=key, sx=sx):      # the back tails' cloth: wider than `ang`, same middle (the bones sit there)
                if key == "F":
                    return ang(u, key, sx)
                a = radians(lerp(361, 278, u))
                return a if sx > 0 else pi - a

            def hem(u, key=key):
                if key == "F":      # short in front: the legs show (value separation), one point each
                    return 0.72 - 0.13 * max(0.0, 1 - abs(2 * u - 1.1)) ** 1.2
                # back: a swallow tail. A straight diagonal hem from the hip down to one long point
                # beside the back vent, then a short cut back up to the vent.
                if u < 0.75:
                    return lerp(0.8, 0.32, (u / 0.75) ** 1.1)
                return lerp(0.32, 0.6, (u - 0.75) / 0.25)

            def fn(u, v, wide=wide, hem=hem, key=key):
                z = lerp(1.10, hem(u), v)
                p = skirt(wide(u), z, 0.012 + (0.045 * v if key == "B" else 0.0))      # a flare toward the hem
                if key == "B":
                    p.y -= 0.085 * v * v         # the back tails kick out
                return p

            names = ["tail_%s_%d" % (name, k) for k in range(4)]
            Rig.chain(names, [skirt(ang(0.5), z, 0.012) for z in zj], "pelvis")
            span = 1.10 - (0.50 if key == "F" else 0.31)
            cuts = [(1.10 - zj[k]) / span for k in (1, 2, 3)]
            p = Part("tail_" + name, H.w_chain(names, cuts, lambda co, span=span: H.clamp01((1.10 - co.z) / span), soft=0.07),
                     line=0.6, ao=0.45, paint=H.paint_add(
                         H.paint_folds(9, 0.14, ztop=1.06, zbot=0.3, phase=0.4),
                         lambda co: 0.16 * smooth(0.98, 1.1, co.z) + 0.2 * smooth(0.7, 0.35, co.z)))      # a little darker toward the hem

            def mf(u, v, key=key):
                if v > 0.915:
                    return "ice_mask"
                if key == "B" and 0.8 < v < 0.875:
                    return "violet"
                return None
            sheet(p, fn, 8, 14, "navy_coat", "violet", "cyan", 0.018, V(0, 0, 0.8), mat_fn=mf)


if __name__ == "__main__":
    build()
    out = None if NOEXPORT else (OUT_OVERRIDE or OUT)
    hero_sides.keep_apart()
    H.finish("Ice", out)
    if PREVIEW:
        os.makedirs(PREVIEW, exist_ok=True)
        H.render_previews(PREVIEW, "ice_" + VARIANT)

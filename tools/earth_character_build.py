# Builds the EARTH hero ("Odo Karst, the Keystone") and exports assets/characters/earth/earth.glb
#
#   blender.exe --background --python tools/earth_character_build.py -- [preview_dir] [--noexport] [--variant=a|b|c] [--out=path]
#
# Second-generation build (the first one is kept as earth_v1.glb; its script is in git history).
# Everything shared with the other heroes lives in tools/hero_lib.py: read its header first.
#
# The design: a mason-monk who carries the cliff with him. Shape language: hexagons and
# keystones (the wedge that locks an arch), everything heavy and low. A carved stone mask
# under a rolled cowl, slab pauldrons, hexagonal stone bracers over huge wrapped fists, a
# weighted tabard with a keystone on it, stone-shod feet, the mason's maul across the back.
# Value plan: dark trousers and stone shadows (rest), terracotta robe (middle), cream
# under-robe, ochre trim and the lit teal inlays (accents: eyes, brow, bracers, keystone, maul).
#
# Parts (each its own mesh + outline in the file): torso, head, arms, legs, cloth, prop (maul).
# Bone names and the bind pose (arms hanging, bones straight up) are what
# scripts/characters/earth_character.gd expects.
import bpy, bmesh, os, sys
from math import sin, cos, pi, radians, sqrt, exp, atan2

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import hero_lib as H
import hero_sides
from hero_lib import V, vk, smooth, lerp, Loft, Clay, Surf, Part, Rig, sheet, tube, gem, stud, plate

OUT = os.path.join(HERE, "..", "assets", "characters", "earth", "earth.glb")
argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
NOEXPORT = "--noexport" in argv
PREVIEW = next((a for a in argv if not a.startswith("--")), "")
VARIANT = next((a.split("=")[1] for a in argv if a.startswith("--variant=")), "a")
OUT_OVERRIDE = next((a.split("=", 1)[1] for a in argv if a.startswith("--out=")), "")

# the names are what the skins recolour (scripts/skins/skins.gd): keep them
PAL = {
    "stone_light": "#ecdac6",
    "stone_dark": "#b3948c",
    "robe": "#e09c7c",
    "robe_trim": "#f3d388",
    "under": "#f7ebd3",
    "cowl": "#e7bdba",
    "sash": "#98cbbc",
    "teal": "#7adcd4",
    "wrap": "#f3e8d6",
    "wrap_dark": "#dac8b4",
    "skin": "#c4a08c",
    "trousers": "#ae8375",
    "rope": "#d3b57e",
    "dark": "#614f4f",
    "teal_hot": "#9af2e6",      # the same teal, lit from inside (eyes, inlays)
    # pass 3: two substances that used to borrow a colour. The names still hold the old ones
    # ("rope", "dark"), so a recolour skin that lists those dyes them too.
    "rope_leather": "#a9745c",  # straps, the maul's grip, the baldric
    "dark_metal": "#9a96aa",    # buckles, rivets, the maul's bands
}

J_PELVIS = V(0, 0, 0.93)
J_SPINE = V(0, 0, 1.0)
J_CHEST = V(0, 0, 1.20)
J_HEAD = V(0, 0, 1.47)
HEAD_SCALE = 1.03          # pass 3: a smaller head under wider shoulders (only the face bones moved)
HAND_SCALE = 1.5
HIP_Z, KNEE_Z, ANKLE_Z, LEG_X = 0.86, 0.47, 0.08, 0.105
SHO_X, SHO_Z, ELB_Z, WRI_Z = 0.285, 1.365, 1.085, 0.80
SUF = ["_0", "_1", "_2"]


def w_trunk():
    return H.w_z([("pelvis", 0), ("spine", 1.0), ("chest", 1.2)], soft=[0, 0.05, 0.07])


_JIT = __import__("random").Random(11)


def prism(part, c, axis, r0, r1, h, mat, n=6, rot=0.0, ref=None, squash=1.0, jit=0.0):
    """Hexagonal (n-sided) block: base centre c, growing h along axis, radius r0 -> r1.
    jit: each corner sits that fraction nearer or farther (hand-hewn stone, not a machined nut)."""
    jr = [1.0 + jit * _JIT.uniform(-1.0, 1.0) for _ in range(n)]
    axis = axis.normalized()
    ref = ref or V(0, 1, 0)
    if abs(axis.dot(ref)) > 0.95:
        ref = V(1, 0, 0)
    e1 = ref.cross(axis).normalized()
    e2 = axis.cross(e1).normalized()
    bm = bmesh.new()
    A = [bm.verts.new(c + (e1 * cos(rot + i * 2 * pi / n) + e2 * sin(rot + i * 2 * pi / n) * squash) * r0 * jr[i]) for i in range(n)]
    B = [bm.verts.new(c + axis * h + (e1 * cos(rot + i * 2 * pi / n) + e2 * sin(rot + i * 2 * pi / n) * squash) * r1 * jr[i]) for i in range(n)]
    m = H.mi(mat)
    for i in range(n):
        k = (i + 1) % n
        bm.faces.new((A[i], A[k], B[k], B[i])).material_index = m
    bm.faces.new(A[::-1]).material_index = m
    bm.faces.new(B).material_index = m
    part.merge(bm)


def hexagon(r, rot=pi / 6, kx=1.0, cx=0.0, cz=0.0):
    return [(cx + r * kx * cos(rot + i * pi / 3), cz + r * sin(rot + i * pi / 3)) for i in range(6)]


def build():
    H.reset()
    H.make_materials(PAL, "")
    Rig.bone("pelvis", J_PELVIS, None)
    Rig.bone("spine", J_SPINE, "pelvis")
    Rig.bone("chest", J_CHEST, "spine")
    Rig.bone("head", J_HEAD, "chest")

    # ======================================================== TRUNK: a keystone, widest at the shoulders
    H.group("torso")
    body = Clay(voxel=0.012, smooth_iters=6, tris=3400)
    body.loft([vk(0.80, 0.03, 0.03), vk(0.835, 0.15, 0.115, n=2.5), vk(0.92, 0.212, 0.160, n=2.6),
               vk(1.0, 0.208, 0.158, n=2.6), vk(1.08, 0.222, 0.168, n=2.6), vk(1.17, 0.258, 0.19, 0.18, y=0.006, n=2.7),
               vk(1.26, 0.298, 0.206, 0.19, y=0.012, n=2.7), vk(1.34, 0.312, 0.198, 0.19, y=0.01, n=2.6),
               vk(1.40, 0.268, 0.165, 0.165, n=2.4), vk(1.445, 0.155, 0.12), vk(1.50, 0.088, 0.088),
               vk(1.56, 0.07, 0.07), vk(1.60, 0.03, 0.03)], "robe", sides=22, steps=4)
    for sx in (1, -1):
        body.ball(V(sx * 0.262, 0.0, 1.372), 0.098, "robe", squash=(1.0, 0.95, 0.9))
        body.ball(V(sx * 0.13, -0.03, 1.43), 0.08, "robe", squash=(1.4, 0.95, 0.6))

    def v_open(z):      # half opening angle of the robe's V at height z
        return 1.55 * max(z - 1.12, 0.0)

    def body_mat(c):
        if c.z > 1.50:
            return "skin"
        if c.z < 0.935:
            return "trousers"
        a = atan2(c.y, c.x)
        if c.y > 0 and abs(a - pi / 2) < v_open(c.z) and c.z < 1.47:
            return "under"
        return "robe"

    trunk = Part("trunk", w_trunk(), line=0.6, paint=H.paint_add(
        H.paint_folds(7, 0.24, ztop=1.36, zbot=0.86, phase=0.4), lambda co: 0.2 * smooth(1.10, 1.03, co.z) * smooth(0.96, 1.03, co.z)))
    body.into(trunk, body_mat)
    TS = Surf(body)

    # crossed lapels: broad ochre bands, left over right, down to the sash
    lap = Part("lapels", w_trunk(), line=0.45)
    for sd in (1, -1):
        def lapel_fn(u, v, sd=sd):
            z = lerp(1.055, 1.475, v)
            a = pi / 2 - sd * (v_open(z) - 0.09 + (u - 0.5) * 0.24)
            return TS.hit(a, z, 0.012 + (0.008 if sd < 0 else 0.0))
        sheet(lap, lapel_fn, 3, 12, "robe_trim", "robe_trim", "robe_trim", 0.014, V(0, 0, 1.25))
    # under-robe seam: a line of stone toggles down the cream
    for k, z in enumerate((1.20, 1.27, 1.34)):
        prism(lap, TS.hit(pi / 2, z, 0.002), V(0, 1, 0.1), 0.017, 0.013, 0.012, "stone_dark", rot=pi / 6)

    # the sash: wide sage cloth wrapped twice with rope, a knot on his right hip
    sash = Part("sash", w_trunk(), line=0.5)
    H.surf_band(sash, TS, 1.0, 0.125, "sash", th=0.024, off=0.006, sides=30, bevel=0.3)
    ropes = Part("ropes", w_trunk(), line=0.25)
    for z in (0.972, 1.028):
        pts = [TS.hit(a * 2 * pi / 28, z + 0.008 * sin(a * 2 * pi / 28 + z * 40), 0.034) for a in range(29)]
        tube(ropes, pts, [0.0135] * 29, "rope", sides=6, steps=1)
    KN = TS.hit(radians(62), 1.0, 0.04)
    sash.merge(H.ball_bm(KN, 0.058, "sash", squash=(1.0, 0.8, 1.05)))
    sash.merge(H.ball_bm(KN + V(0.004, 0.02, -0.01), 0.034, "rope", squash=(1.0, 0.8, 1.2)))
    # keystone buckle at the centre front: the wedge that locks the arch
    buckle = Part("buckle", w_trunk(), line=0.5, hard=0.003)
    BK = TS.hit(pi / 2, 1.0, 0.03)
    ks = [(-0.034, -0.05), (0.034, -0.05), (0.056, 0.05), (-0.056, 0.05)]
    plate(buckle, ks, lambda x, z, h: BK + V(x, h, z), 0.022, "stone_light", cuts=0)
    inlay = Part("inlay", w_trunk(), line=0.0, ao=0.0)
    plate(inlay, hexagon(0.02), lambda x, z, h: BK + V(x, 0.022 + h, z + 0.004), 0.004, "teal_hot", cuts=0)

    # leather baldric, right shoulder to left hip: it crosses the maul's handle on the back (an X
    # the player camera sees), with iron rivets and a buckle on the chest
    bald = Part("baldric", w_trunk(), line=0.4)
    fit = Part("fittings", w_trunk(), line=0.35, sharp=40.0, edge=0.8)
    for fr in (1, -1):
        def strap_fn(u, v, fr=fr):
            a = fr * lerp(0.80, 2.80, v)
            z = lerp(1.425, 1.075, v) + (u - 0.5) * 0.078
            return TS.hit(a, z, 0.034 if fr > 0 else 0.02)
        sheet(bald, strap_fn, 2, 14, "rope_leather", "rope_leather", "rope_leather", 0.012, V(0, 0, 1.25))
        for v in ((0.30, 0.44, 0.58, 0.72) if fr < 0 else (0.62, 0.74)):
            c = strap_fn(0.5, v)
            nrm = (c - V(0, 0, c.z)).normalized()
            prism(fit, c + nrm * 0.006, nrm, 0.012, 0.008, 0.008, "dark_metal", ref=V(0, 0, 1))
    BC = TS.hit(1.55, 1.28, 0.046)
    bn = (BC - V(0, 0, BC.z)).normalized()
    prism(fit, BC - bn * 0.004, bn, 0.05, 0.044, 0.014, "dark_metal", n=4, rot=pi / 4 + 0.75, ref=V(0, 0, 1), squash=0.8)
    prism(fit, BC + bn * 0.008, bn, 0.026, 0.022, 0.006, "rope_leather", n=4, rot=pi / 4 + 0.75, ref=V(0, 0, 1), squash=0.8)

    # heavy rolled cowl round the neck: two coils, the upper one gives with the head
    cowl = Clay(voxel=0.012, smooth_iters=5, tris=1900)
    for (rx, ry, z0, dip, r) in ((0.20, 0.162, 1.425, 0.05, 0.062), (0.145, 0.125, 1.49, 0.034, 0.055)):
        pts = [V(rx * cos(a), -0.012 + ry * sin(a), z0 - dip * sin(a)) for a in [i * 2 * pi / 14 for i in range(14)]]
        for i in range(14):
            cowl.capsule(pts[i], pts[(i + 1) % 14], r, r, "cowl")
    cowl_p = Part("cowl", lambda co: {"chest": 1 - 0.5 * smooth(1.45, 1.53, co.z), "head": 0.5 * smooth(1.45, 1.53, co.z)},
                  line=0.6)
    cowl.into(cowl_p)

    # ======================================================== HEAD: hood and the carved mask
    H.group("head")
    head_p = Part("head", "head", line=0.6, scale=(J_HEAD, HEAD_SCALE))
    HC = V(0, 0.012, 1.628)
    ha, hb, hc = 0.112, 0.122, 0.142
    hood = Clay(voxel=0.011, smooth_iters=5, tris=1500)
    hood.ball(V(0, -0.012, 1.64), 1.0, "cowl", squash=(0.132, 0.146, 0.158))
    hood.loft([vk(1.47, 0.07, 0.07), vk(1.53, 0.1, 0.1, y=-0.01), vk(1.60, 0.12, 0.12, y=-0.012)], "cowl", sides=14, steps=2)
    # the hood's point, folded down the back
    hood.loft([(V(0, -0.05, 1.75), 0.08, 0.06), (V(0, -0.13, 1.725), 0.07, 0.055), (V(0, -0.185, 1.66), 0.05, 0.042),
               (V(0, -0.205, 1.585), 0.026, 0.022), (V(0, -0.205, 1.53), 0.004, 0.004)], "cowl", sides=10, steps=3, ref=V(1, 0, 0))
    hood.into(head_p, lambda c: "dark" if (c.y > 0.092 and abs(c.x) < 0.1 and 1.50 < c.z < 1.75) else None)

    def face_y(x, z, off):
        arg = 1 - (x / (ha + off)) ** 2 - (z / (hc + off)) ** 2
        y = (hb + off) * sqrt(max(arg, 0.12))
        ax = abs(x)
        y += 0.030 * exp(-((z - 0.046 + 0.25 * ax * ax / ha) / 0.024) ** 2)                 # heavy brow, sagging outward
        y += 0.010 * smooth(0.06, 0.09, z)                                                   # forehead slab
        y -= 0.012 * exp(-((ax - 0.052) / 0.03) ** 2) * exp(-((z - 0.012) / 0.02) ** 2)     # eye hollows
        y += 0.044 * exp(-(x / 0.021) ** 2) * smooth(-0.085, -0.05, z) * smooth(0.06, -0.02, z)   # long broad nose
        y += 0.010 * exp(-((z + 0.082) / 0.016) ** 2) * max(0.0, 1 - ax / 0.06)            # lips
        y += 0.016 * exp(-((z + 0.125) / 0.035) ** 2)                                        # chin slab
        y += 0.008 * exp(-((ax - 0.07) / 0.025) ** 2) * exp(-((z + 0.03) / 0.03) ** 2)      # cheekbones
        return y

    def on_face(off):
        return lambda x, z, h: V(HC.x + x, HC.y + face_y(x, z, off) + h, HC.z + z)

    mask_p = Part("mask", "head", line=0.5, ao=0.45, hard=0.003, scale=(J_HEAD, HEAD_SCALE), sharp=50.0)
    zs = [-0.152, -0.128, -0.07, -0.01, 0.05, 0.102, 0.138]
    ws = [0.060, 0.088, 0.100, 0.108, 0.114, 0.108, 0.072]

    def mask_fn(u, v):
        z = H.catmull(zs, v * 6.0)
        w = H.catmull(ws, v * 6.0)
        x = (2 * u - 1) * w
        return V(HC.x + x, HC.y + face_y(x, z, 0.012), HC.z + z)

    sheet(mask_p, mask_fn, 16, 16, "stone_light", "stone_dark", "stone_light", 0.022, HC)
    marks = Part("mask_marks", "head", line=0.0, ao=0.3, scale=(J_HEAD, HEAD_SCALE))
    glow = Part("mask_glow", "head", line=0.0, ao=0.0, scale=(J_HEAD, HEAD_SCALE))

    def hs(p):
        return J_HEAD + (p - J_HEAD) * HEAD_SCALE

    # The carved face moves (scripts/characters/face.gd): the light behind each eye, a heavy
    # brow slab over each, and the mouth slit are rigid pieces on their own bones.
    for sx, tag in ((1, "R"), (-1, "L")):
        def flip(pts):
            return [(sx * x, z) for x, z in (pts if sx > 0 else pts[::-1])]
        # eyes: nearly closed, the light of the stone behind them
        plate(marks, flip([(0.02, 0.006), (0.024, 0.026), (0.058, 0.03), (0.09, 0.016), (0.082, 0.0), (0.05, -0.004)]),
              on_face(0.0125), 0.003, "dark", cuts=1)
        Rig.bone("eye_" + tag, hs(on_face(0.0155)(sx * 0.053, 0.013, 0.0)), "head")
        eg = Part("mask_eye_" + tag, "eye_" + tag, line=0.0, ao=0.0, scale=(J_HEAD, HEAD_SCALE))
        plate(eg, flip([(0.03, 0.008), (0.034, 0.018), (0.06, 0.02), (0.078, 0.012), (0.056, 0.005)]),
              on_face(0.0155), 0.003, "teal_hot", cuts=0)
        Rig.bone("brow_" + tag, hs(on_face(0.014)(sx * 0.056, 0.046, 0.0)), "head")
        bw = Part("mask_brow_" + tag, "brow_" + tag, line=0.4, hard=0.002, scale=(J_HEAD, HEAD_SCALE))
        plate(bw, flip([(0.012, 0.037), (0.014, 0.060), (0.100, 0.054), (0.106, 0.036), (0.06, 0.034)]),
              on_face(0.016), 0.014, "stone_dark", cuts=1)
        # carved cheek hexes
        plate(marks, flip(hexagon(0.024, pi / 6, 0.9, 0.07, -0.04)), on_face(0.0125), 0.003, "stone_dark", cuts=1)
        plate(marks, flip(hexagon(0.012, pi / 6, 0.9, 0.07, -0.04)), on_face(0.0155), 0.003, "stone_light", cuts=0)
        # jaw grooves
        plate(marks, flip([(0.036, -0.148), (0.046, -0.148), (0.05, -0.105), (0.04, -0.105)]), on_face(0.0125), 0.003,
              "stone_dark", cuts=0)
    Rig.bone("mouth", hs(on_face(0.0125)(0.0, -0.078, 0.0)), "head")      # the slit opens downward from its upper edge
    mo = Part("mask_mouth", "mouth", line=0.0, ao=0.3, scale=(J_HEAD, HEAD_SCALE))
    plate(mo, [(-0.046, -0.09), (0.046, -0.09), (0.052, -0.078), (-0.052, -0.078)], on_face(0.0125), 0.003, "dark", cuts=1)
    # the old crack, from the brow up the left side
    plate(marks, [(-0.058, 0.138), (-0.05, 0.138), (-0.064, 0.108), (-0.052, 0.09), (-0.068, 0.062), (-0.06, 0.092),
                  (-0.074, 0.11)], on_face(0.0125), 0.003, "dark", cuts=0)
    # brow stone: a teal hex set in a dark collar
    brow = Part("brow", "head", line=0.4, hard=0.002, scale=(J_HEAD, HEAD_SCALE))
    plate(brow, hexagon(0.034, pi / 6, 0.95, 0.0, 0.098), on_face(0.013), 0.008, "stone_dark", cuts=0)
    plate(glow, hexagon(0.021, pi / 6, 0.95, 0.0, 0.098), on_face(0.0225), 0.004, "teal_hot", cuts=0)
    # hood rim rolled round the mask
    pts = [mask_fn(0.0, v) + V(-0.006, -0.03, 0) for v in (0.04, 0.2, 0.4, 0.6, 0.8, 0.97)]
    pts += [mask_fn(u, 1.0) + V(0, -0.028, 0.012) for u in (0.2, 0.4, 0.6, 0.8)]
    pts += [mask_fn(1.0, v) + V(0.006, -0.03, 0) for v in (0.97, 0.8, 0.6, 0.4, 0.2, 0.04)]
    tube(head_p, pts, [0.022] + [0.03] * (len(pts) - 2) + [0.022], "cowl", sides=8, steps=3)

    # ======================================================== ARMS
    H.group("arms")
    for sx, tag in ((1, "R"), (-1, "L")):
        X = sx * SHO_X
        Rig.bone("pauldron_" + tag, V(X, 0, SHO_Z + 0.03), "chest")
        Rig.bone("upperarm_" + tag, V(X, 0, SHO_Z), "chest")
        Rig.bone("forearm_" + tag, V(X, 0, ELB_Z), "upperarm_" + tag)
        Rig.bone("hand_" + tag, V(X, 0, WRI_Z), "forearm_" + tag)
        w_arm = H.w_z([("forearm_" + tag, 0), ("upperarm_" + tag, ELB_Z)], soft=0.045)

        arm = Clay(voxel=0.01, smooth_iters=5, tris=1700)
        arm.loft([vk(1.445, 0.03, 0.03, x=X), vk(1.40, 0.092, 0.096, x=X), vk(1.32, 0.106, 0.112, x=X + sx * 0.008),
                  vk(1.22, 0.092, 0.098, x=X + sx * 0.004), vk(1.14, 0.08, 0.084, x=X), vk(1.085, 0.077, 0.081, x=X),
                  vk(1.04, 0.09, 0.094, x=X), vk(0.95, 0.092, 0.092, x=X), vk(0.86, 0.068, 0.068, x=X),
                  vk(0.80, 0.054, 0.052, x=X), vk(0.77, 0.03, 0.03, x=X)], "skin", sides=14, steps=4)
        # short heavy sleeve
        arm.loft([vk(1.455, 0.04, 0.04, x=X), vk(1.42, 0.112, 0.116, x=X), vk(1.33, 0.126, 0.132, x=X + sx * 0.008),
                  vk(1.262, 0.13, 0.136, x=X + sx * 0.008), vk(1.245, 0.07, 0.07, x=X)], "robe", sides=14, steps=3)
        arm_p = Part("arm_" + tag, w_arm, line=0.6, paint=lambda co: 0.26 * exp(-((co.z - 1.31) / 0.03) ** 2)
                     + 0.22 * exp(-((co.z - 1.085) / 0.03) ** 2) * smooth(-0.02, 0.04, co.y))
        arm.into(arm_p, lambda c: "wrap" if c.z < 1.055 else None)
        SL = Loft([vk(1.30, 0.128, 0.134, x=X + sx * 0.008), vk(1.25, 0.13, 0.136, x=X + sx * 0.008)])
        H.loft_band(arm_p, SL, 1.252, 1.292, "robe_trim", th=0.012, sides=18, off=0.001)

        # pauldron: stacked hexagonal slabs. His right is the big one; the left a single plate
        # bound with rope, so the silhouette leans.
        pd = Part("pauldron_" + tag, "pauldron_" + tag, line=0.7, hard=0.007)
        big = 1.17 if sx > 0 else 0.72          # pass 3: the big one bigger, the small one smaller
        tilt = sx * radians(40)
        base = V(sx * (0.352 if sx > 0 else 0.318), 0, 1.392)
        axis = V(sin(tilt), 0, cos(tilt))
        prism(pd, base - axis * 0.02, axis, 0.235 * big, 0.235 * big, 0.038, "stone_dark", rot=pi / 6, jit=0.05)
        prism(pd, base + axis * 0.018, axis, 0.212 * big, 0.135 * big, 0.092 * big, "stone_light", rot=pi / 6, jit=0.05)
        if sx > 0:
            prism(pd, base + axis * 0.125, axis, 0.122, 0.112, 0.024, "stone_dark", rot=pi / 6, jit=0.04)
            prism(pd, base + axis * 0.149, axis, 0.082, 0.058, 0.034, "stone_light", rot=pi / 6, jit=0.04)
            gl = Part("pauldron_glow", "pauldron_" + tag, line=0.0, ao=0.0)
            prism(gl, base + axis * 0.181, axis, 0.04, 0.035, 0.008, "teal_hot", rot=pi / 6)
            # the neck guard: a hewn block standing on the inner edge, beside the head. From behind
            # it is the right end of his shoulder line (the maul's head is the left end).
            e_in = V(-cos(tilt), 0, sin(tilt))
            up = (axis * 0.72 + e_in * 0.7).normalized()
            P0 = base + axis * 0.06 + e_in * 0.125
            prism(pd, P0, up, 0.118, 0.088, 0.105, "stone_light", rot=pi / 6, jit=0.06, squash=0.85)
            prism(pd, P0 + up * 0.095, up, 0.104, 0.098, 0.03, "stone_dark", rot=pi / 6, jit=0.05, squash=0.85)
        else:
            prism(pd, base + axis * 0.084, axis, 0.085, 0.07, 0.022, "stone_dark", rot=pi / 6, jit=0.04)
        # lower lame over the upper arm, riveted
        tilt2 = sx * radians(76)
        base2 = V(sx * (0.425 if sx > 0 else 0.40), 0, 1.285)
        axis2 = V(sin(tilt2), 0, cos(tilt2))
        prism(pd, base2 - axis2 * 0.016, axis2, 0.165 * big, 0.165 * big, 0.018, "stone_dark", rot=pi / 6, jit=0.04)
        prism(pd, base2, axis2, 0.156 * big, 0.11 * big, 0.044, "stone_light", rot=pi / 6, jit=0.04)
        pf = Part("pauldron_fit_" + tag, "pauldron_" + tag, line=0.3, sharp=40.0, edge=0.8)
        for k in range(6):
            if k % 2 == (0 if sx > 0 else 1):
                continue
            ang = pi / 6 + k * pi / 3 + pi / 6
            e1 = V(0, 1, 0).cross(axis).normalized()
            e2 = axis.cross(e1).normalized()
            c = base + axis * 0.018 + (e1 * cos(ang) + e2 * sin(ang)) * 0.19 * big
            prism(pf, c, axis, 0.016, 0.011, 0.012, "dark_metal")

        # hexagonal stone bracer, rim bands, a lit teal inlay on the outside
        fa = Part("bracer_" + tag, "forearm_" + tag, line=0.6, hard=0.004)
        # pass 3: a gauntlet, not a cuff: wider toward the elbow, a flared top rim, a leather strap
        # with an iron buckle, and a stone knuckle block on the fist
        BR = Loft([vk(1.05, 0.09, 0.09, x=X), vk(1.044, 0.152, 0.152, x=X), vk(0.93, 0.138, 0.138, x=X),
                   vk(0.845, 0.116, 0.116, x=X), vk(0.837, 0.07, 0.07, x=X)])
        BR.build(fa, "stone_light", sides=6, steps=1)
        prism(fa, V(X, 0, 1.0), V(0, 0, 1), 0.168, 0.162, 0.036, "stone_dark", ref=V(0, -1, 0), jit=0.04)
        prism(fa, V(X, 0, 0.842), V(0, 0, 1), 0.128, 0.128, 0.024, "stone_dark", ref=V(0, -1, 0))
        out = V(sx, 0, 0)
        prism(fa, V(X + sx * 0.116, 0, 0.935), out, 0.064, 0.056, 0.014, "stone_dark", rot=pi / 6, ref=V(0, 0, 1))
        fg = Part("bracer_glow_" + tag, "forearm_" + tag, line=0.0, ao=0.0)
        prism(fg, V(X + sx * 0.129, 0, 0.935), out, 0.042, 0.035, 0.008, "teal_hot", rot=pi / 6, ref=V(0, 0, 1))
        fs = Part("bracer_strap_" + tag, "forearm_" + tag, line=0.3)
        H.loft_band(fs, BR, 0.872, 0.898, "rope_leather", th=0.008, sides=6, off=0.002)
        fb = Part("bracer_fit_" + tag, "forearm_" + tag, line=0.3, sharp=40.0, edge=0.8)
        prism(fb, V(X, -0.118, 0.885), V(0, -1, 0), 0.026, 0.022, 0.012, "dark_metal", n=4, rot=pi / 4, ref=V(0, 0, 1))
        kn = Part("knuckle_" + tag, "hand_" + tag, line=0.55, hard=0.004)
        prism(kn, V(X + sx * 0.058, 0.012, 0.702), out, 0.07, 0.058, 0.03, "stone_light", rot=pi / 6, ref=V(0, 0, 1), jit=0.05)
        prism(kn, V(X + sx * 0.05, 0.012, 0.702), out, 0.078, 0.078, 0.012, "stone_dark", rot=pi / 6, ref=V(0, 0, 1))

        # the fist: huge, wrapped to the knuckles
        hj, hand_p = H.hand2(tag, V(X, 0, WRI_Z), sx, "wrap", "skin", scale=HAND_SCALE, curl=0.16, thick=1.22,
                             line=0.45, length=0.92)

    # ======================================================== LEGS
    H.group("legs")
    for sx, tag in ((1, "R"), (-1, "L")):
        X = sx * LEG_X
        Rig.bone("thigh_" + tag, V(X, 0, HIP_Z), "pelvis")
        Rig.bone("shin_" + tag, V(X, 0, KNEE_Z), "thigh_" + tag)
        Rig.bone("foot_" + tag, V(X, 0, ANKLE_Z), "shin_" + tag)
        w_leg = H.w_z([("shin_" + tag, 0), ("thigh_" + tag, KNEE_Z)], soft=0.055)
        leg = Clay(voxel=0.011, smooth_iters=5, tris=1500)      # pass 3: mostly under the robe
        leg.loft([vk(0.94, 0.03, 0.03, x=X), vk(0.89, 0.102, 0.108, x=X), vk(0.77, 0.13, 0.138, x=X + sx * 0.008),
                  vk(0.63, 0.128, 0.134, x=X + sx * 0.006), vk(0.53, 0.114, 0.12, x=X), vk(0.47, 0.102, 0.108, x=X),
                  vk(0.41, 0.112, 0.118, 0.124, x=X), vk(0.365, 0.108, 0.112, 0.118, x=X), vk(0.338, 0.05, 0.05, x=X)],
                 "trousers", sides=16, steps=4)
        leg.loft([vk(0.38, 0.04, 0.04, x=X), vk(0.335, 0.078, 0.082, x=X), vk(0.23, 0.074, 0.076, 0.086, x=X),
                  vk(0.13, 0.062, 0.064, x=X), vk(0.07, 0.058, 0.06, x=X), vk(0.04, 0.03, 0.03, x=X)],
                 "wrap", sides=16, steps=4)
        leg_p = Part("leg_" + tag, w_leg, line=0.6, paint=lambda co: 0.28 * exp(-((co.z - 0.40) / 0.035) ** 2)
                     + 0.2 * exp(-((co.z - 0.47) / 0.04) ** 2) * smooth(0.02, -0.04, co.y) + 0.16 * smooth(0.62, 0.42, co.z))
        leg.into(leg_p)
        SH = Loft([vk(0.335, 0.078, 0.082, x=X), vk(0.23, 0.074, 0.076, 0.086, x=X), vk(0.13, 0.062, 0.064, x=X),
                   vk(0.07, 0.058, 0.06, x=X)])
        for z in (0.29, 0.215, 0.14):
            H.loft_band(leg_p, SH, z - 0.012, z + 0.012, "wrap_dark", th=0.006, sides=14, off=0.0)
        # stone shin guard: a keystone strapped on the front
        sg = Part("shin_guard_" + tag, "shin_" + tag, line=0.55, hard=0.004)
        plate(sg, [(-0.036, -0.1), (0.036, -0.1), (0.062, 0.09), (0.0, 0.125), (-0.062, 0.09)],
              lambda x, z, h, X=X: V(X + x, 0.088 + h - 0.45 * x * x / 0.07, 0.24 + z), 0.026, "stone_light", cuts=1)

        # stone-shod foot: wrapped, on a thick sole, a slab over the toes
        ft = Clay(voxel=0.009, smooth_iters=4, tris=900)
        ft.loft([(V(X, -0.105, 0.055), 0.03, 0.03), (V(X, -0.075, 0.064), 0.06, 0.052), (V(X, 0.0, 0.084), 0.068, 0.072, 0.07),
                 (V(X, 0.085, 0.07), 0.078, 0.052, 0.05), (V(X, 0.17, 0.06), 0.088, 0.042, 0.04),
                 (V(X, 0.235, 0.054), 0.082, 0.034, 0.034), (V(X, 0.268, 0.05), 0.05, 0.024)],
                "wrap", sides=14, steps=3, ref=V(0, 0, 1))
        ft_p = Part("foot_" + tag, "foot_" + tag, line=0.6)
        ft.into(ft_p)
        shoe = Part("shoe_" + tag, "foot_" + tag, line=0.6, hard=0.005)
        SO = Loft([(V(X, 0.07, 0.0), 0.1, 0.215, 0.185, 3.2), (V(X, 0.07, 0.042), 0.104, 0.22, 0.19, 3.2)])
        SO.build(shoe, "stone_dark", sides=12, steps=1)
        prism(shoe, V(X, 0.205, 0.04), V(0, 0.25, 1), 0.098, 0.074, 0.062, "stone_light", rot=pi / 6, ref=V(1, 0, 0), squash=0.86)
        straps = Part("straps_" + tag, "foot_" + tag, line=0.25)
        for y, hgt in ((0.105, 0.128), (0.02, 0.16)):
            pts = [V(X - 0.096, y, 0.03), V(X - 0.08, y, hgt * 0.72), V(X, y, hgt), V(X + 0.08, y, hgt * 0.72), V(X + 0.096, y, 0.03)]
            tube(straps, pts, [0.015] * 5, "rope_leather", sides=6, steps=3, flat=0.6)

    # ======================================================== CLOTH
    H.group("cloth")
    # the robe's skirt: one heavy cloth all the way round, split at the front, hanging on eight
    # chains; an ochre border, cream lining
    tips = [0.535, 0.505, 0.475, 0.455, 0.455, 0.475, 0.505, 0.535]
    H.drape("skirt", ["c_sk%d" % k for k in range(8)], "pelvis", radians(97), radians(443), 0.992, tips,
            lambda a, v: (V(0, 0, 0), 0.226, 0.178), ("robe", "under", "robe_trim", "robe_trim", "robe_trim"),
            th=0.028, notch=0.07, point=2.0, flare=0.6, back_shift=0.0, bands=(0.76, 0.76), suffix=SUF,
            per=5, nv=12, ripple=0.045, line=0.6, ao=0.5)

    # pass 3: stone weights sewn into the hem, one under each chain: the robe hangs like it is loaded
    hb = {n: h for n, h, _ in Rig.bones}
    for k in range(8):
        p1, p2 = hb["c_sk%d_1" % k], hb["c_sk%d_2" % k]
        tip = p2 + (p2 - p1) * 0.92
        rad = V(tip.x, tip.y, 0).normalized()
        wt = Part("hem_weight_%d" % k, "c_sk%d_2" % k, line=0.45, sharp=40.0, edge=0.8)
        prism(wt, tip + rad * 0.03 + V(0, 0, 0.062), V(0, 0, -1), 0.025, 0.034, 0.05, "stone_dark", rot=pi / 6)

    # front tabard: dusty rose, ochre border, weighted with a carved keystone
    def tab(prefix, sign, w0, w1, z1, y0, y1, mat, border, nu=6):
        def fn(u, v):
            w = lerp(w0, w1, v)
            x = (2 * u - 1) * w
            y = lerp(y0, y1, v ** 0.85) - 0.3 * x * x
            z = lerp(0.975, z1, v) + (0.075 * abs(2 * u - 1) if v > 0.99 else 0.0)
            return V(x, sign * y, z)
        names = [prefix + s for s in SUF]
        Rig.chain(names, [fn(0.5, 0.0), fn(0.5, 0.34), fn(0.5, 0.67)], "pelvis")
        p = Part(prefix, H.w_chain(names, [0.34, 0.67], lambda co: H.clamp01((0.975 - co.z) / (0.975 - z1)), soft=0.12),
                 line=0.55, ao=0.5)
        sheet(p, fn, nu, 12, mat, "under", border, 0.018, V(0, 0, 0.7),
              mat_fn=lambda u, v: border if (abs(2 * u - 1) > 0.68 or v > 0.9) else None)
        return fn, names

    tf, tfn = tab("c_tabf", 1, 0.095, 0.125, 0.40, 0.232, 0.36, "cowl", "robe_trim")
    kw = lambda co: {tfn[1]: 0.5, tfn[2]: 0.5}
    kst = Part("keystone", kw, line=0.5, hard=0.004)
    KC = tf(0.5, 0.52)
    ks = [(-0.04, -0.062), (0.04, -0.062), (0.07, 0.062), (-0.07, 0.062)]
    plate(kst, ks, lambda x, z, h: KC + V(x, 0.006 + h, z), 0.024, "stone_light", cuts=0)
    kgl = Part("keystone_glow", kw, line=0.0, ao=0.0)
    plate(kgl, hexagon(0.026), lambda x, z, h: KC + V(x, 0.03 + h, z + 0.006), 0.004, "teal_hot", cuts=0)
    tab("c_tabb", -1, 0.13, 0.165, 0.45, 0.25, 0.385, "robe", "robe_trim")

    # sash tails from the knot
    names = ["c_sash" + s for s in SUF]

    def sash_fn(u, v, k=0):
        return V(KN.x + 0.02 + 0.04 * v + (u - 0.5) * 0.02,
                 KN.y + 0.03 + 0.1 * v ** 0.8 + (u - 0.5) * (0.075 + 0.05 * v) * (1 if k == 0 else 0.8) - 0.05 * k,
                 0.985 - (0.44 - 0.07 * k) * v)
    Rig.chain(names, [sash_fn(0.5, 0.0), sash_fn(0.5, 0.34), sash_fn(0.5, 0.67)], "pelvis")
    sp = Part("c_sash", H.w_chain(names, [0.34, 0.67], lambda co: H.clamp01((0.985 - co.z) / 0.44), soft=0.12), line=0.5, ao=0.5)
    for k in (0, 1):
        sheet(sp, lambda u, v, k=k: sash_fn(u, v, k) + V(0.012 * k, 0, 0), 3, 10, "sash", "sash", "sash", 0.014, V(0, 0, 0.7))

    # scarf tails down the back from the cowl, weighted at the ends with stone beads
    names = ["c_scarf" + s for s in SUF]

    def scarf_fn(u, v, cx=0.1, ln=0.5, w=0.08):
        y = -0.165 - 0.085 * min(1.0, v * 2.2)
        return V(cx + (u - 0.5) * w * (0.85 + 0.5 * v), y - 0.02 * sin(v * 3), 1.44 - ln * v)
    Rig.chain(names, [scarf_fn(0.5, 0.0), scarf_fn(0.5, 0.34), scarf_fn(0.5, 0.67)], "chest")
    sc = Part("c_scarf", H.w_chain(names, [0.34, 0.67], lambda co: H.clamp01((1.44 - co.z) / 0.5), soft=0.12), line=0.5, ao=0.5)
    for cx, ln, w in ((0.125, 0.40, 0.085), (0.04, 0.50, 0.075)):
        sheet(sc, lambda u, v, cx=cx, ln=ln, w=w: scarf_fn(u, v, cx, ln, w), 3, 10, "cowl", "cowl", "cowl", 0.014, V(0, 0, 1.2))
        e = scarf_fn(0.5, 1.0, cx, ln, w)
        prism(sc, e + V(0, 0, 0.012), V(0, 0, -1), 0.03, 0.022, 0.05, "stone_dark", rot=pi / 6)

    # ======================================================== the mason's maul, slung across the back
    H.group("prop")
    Rig.bone("maul", V(0, -0.22, 1.20), "chest")
    # pass 3: the focal prop. A bigger head with a clear hammer outline from behind (a long hewn
    # block, flared striking faces, iron bands), a lit core facing the camera, a thicker wooden
    # haft with an iron socket and pommel and a leather grip.
    ml = Part("maul", "maul", line=0.7, hard=0.007)
    a, b = V(0.305, -0.262, 0.85), V(-0.355, -0.318, 1.56)
    d = (b - a).normalized()
    haft = Part("maul_haft", "maul", line=0.5)
    tube(haft, [a, (a + b) * 0.5, b], [0.031, 0.029, 0.03], "rope", sides=8, steps=2)
    side = V(0, 1, 0).cross(d).normalized()          # the head lies across the handle, in the plane of the back
    back = side.cross(d).normalized()
    if back.y > 0:
        back = -back
    hl = 0.48 if VARIANT != "c" else 0.58
    hr = 0.14 if VARIANT != "c" else 0.16
    prism(ml, b - side * hl / 2, side, hr, hr, hl, "stone_light", rot=pi / 6, ref=back, jit=0.035)
    for s_ in (-1, 1):       # flared striking faces
        prism(ml, b + side * s_ * (hl / 2 - 0.02), side * s_, hr + 0.012, hr + 0.034, 0.075, "stone_dark", rot=pi / 6, ref=back,
              jit=0.04)
    mf = Part("maul_fit", "maul", line=0.4, sharp=40.0, edge=0.9)
    for s_ in (-1, 1):       # iron bands
        prism(mf, b + side * (s_ * 0.135 - 0.018), side, hr + 0.012, hr + 0.012, 0.036, "dark_metal", rot=pi / 6, ref=back)
    prism(mf, b - d * (hr + 0.07), d, 0.05, 0.043, 0.075, "dark_metal", n=8)           # socket under the head
    prism(mf, a - d * 0.045, d, 0.046, 0.05, 0.05, "dark_metal", n=8)                  # pommel cap
    prism(ml, a - d * 0.085, d, 0.036, 0.05, 0.045, "stone_dark", rot=pi / 6)
    mg = Part("maul_glow", "maul", line=0.0, ao=0.0)
    for s_ in (-1, 1):
        prism(mg, b + side * (s_ * (hl / 2 + 0.054)), side * s_, 0.075, 0.062, 0.008, "teal_hot", rot=pi / 6, ref=back)
    # the core: a lit hex in a dark collar on the face that looks back at the camera
    flat = hr * cos(pi / 6)
    prism(ml, b + back * (flat - 0.004), back, 0.086, 0.078, 0.016, "stone_dark", rot=pi / 6, ref=side)
    prism(mg, b + back * (flat + 0.012), back, 0.056, 0.048, 0.008, "teal_hot", rot=pi / 6, ref=side)
    # leather grip on the haft
    lash = Part("maul_lash", "maul", line=0.3)
    for t0, t1 in ((0.10, 0.34), (0.52, 0.60)):
        tube(lash, [a + (b - a) * t0, a + (b - a) * t1], [0.037, 0.037], "rope_leather", sides=8, steps=1)
    for t in (0.10, 0.34, 0.52, 0.60):
        prism(mf, a + (b - a) * t - d * 0.008, d, 0.041, 0.041, 0.016, "dark_metal", n=8)


if __name__ == "__main__":
    build()
    out = None if NOEXPORT else (OUT_OVERRIDE or OUT)
    hero_sides.keep_apart()
    H.finish("Earth", out)
    if PREVIEW:
        os.makedirs(PREVIEW, exist_ok=True)
        with open(os.path.join(PREVIEW, "bones.txt"), "w") as fh:      # to check a pass moved no joint
            for n_, h_, p_ in Rig.bones:
                fh.write("%s %.4f %.4f %.4f %s\n" % (n_, h_.x, h_.y, h_.z, p_))
        H.render_previews(PREVIEW, "earth_" + VARIANT)

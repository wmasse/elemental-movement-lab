# Builds the AIR hero ("Wren", the sky courier) and exports assets/characters/air/air.glb
#
#   blender.exe --background --python tools/air_character_build.py -- [preview_dir] [--noexport] [--variant=a|b|c] [--out=path]
#
# Second-generation build (the first one is kept as air_v1.glb; its script is in git history).
# Everything shared with the other heroes lives in tools/hero_lib.py.
#
# The design: a small, light courier who is half bird. Shape language: feathers, swallow tails
# and long streamers; everything tapers to a point that trails behind. A hooded bird mask with
# flight goggles and a saffron beak, a crest of feathers, a two-tier feather mantle over the
# shoulders, bell sleeves, a swallow-tailed tunic, cropped trousers and wrapped ankles, a message
# tube slung across the back, and the long scarf (the thing you watch from behind).
# Value plan: storm-dark undersuit (rest), lilac tunic and violet cowl (middle), cream / white
# feathers, mask and scarf (light), saffron only on the beak, cords and tips.
#
# Parts: torso, back (feather mantle), head, arms, legs, cloth (tails, flap, scarf), prop (tube).
# The skeleton is the one scripts/characters/air_character.gd already drives: same names, same
# joint positions (BONES below), bones straight up.
import bpy, bmesh, os, sys
from math import sin, cos, pi, radians, sqrt, exp, atan2

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import hero_lib as H
from hero_lib import V, vk, smooth, lerp, Loft, Clay, Surf, Part, Rig, sheet, tube, gem, stud, plate

OUT = os.path.join(HERE, "..", "assets", "characters", "air", "air.glb")
argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
NOEXPORT = "--noexport" in argv
PREVIEW = next((a for a in argv if not a.startswith("--")), "")
VARIANT = next((a.split("=")[1] for a in argv if a.startswith("--variant=")), "a")
OUT_OVERRIDE = next((a.split("=", 1)[1] for a in argv if a.startswith("--out=")), "")

# the names are what the skins recolour (scripts/skins/skins.gd): keep them
PAL = {
    "tunic": "#CBB2F0",
    "cowl": "#8C7FC2",
    "trousers": "#5C5290",
    "under": "#3B3460",
    "mask": "#FBF4E2",
    "wrap": "#F3E8D0",
    "scarf": "#FFF9EC",
    "accent": "#FFB01F",
    "eye": "#1B1828",
    "feather": "#E8DEFB",
    "membrane": "#DCCFF7",      # wingsuit membrane: drawn by the game, which reads this colour
    "strap": "#8A6F5A",          # leather: straps, goggle cups, gloves
    "accent_brass": "#E0AC48",   # metal: goggle rims, buckles, cuffs, tube caps (dyes treat it as "accent")
    "accent_cloth": "#FFB01F",   # saffron cloth and feather tips ("accent" itself is now only the lacquered beak)
}

# (name, parent, joint position): x = his right, y = front, z = up
BONES = [
    ('pelvis', None, (0.0, -0.0, 1.0)),
    ('c_tail_L_0', 'pelvis', (-0.066, -0.1, 1.085)),
    ('c_tail_L_1', 'c_tail_L_0', (-0.078, -0.13, 0.9851)),
    ('c_tail_L_2', 'c_tail_L_1', (-0.09, -0.1599, 0.8852)),
    ('c_tail_L_3', 'c_tail_L_2', (-0.102, -0.1899, 0.7853)),
    ('c_tail_L_4', 'c_tail_L_3', (-0.114, -0.2199, 0.6853)),
    ('c_tail_L_5', 'c_tail_L_4', (-0.1259, -0.2499, 0.5854)),
    ('c_tail_L_6', 'c_tail_L_5', (-0.1379, -0.2798, 0.4855)),
    ('c_tail_R_0', 'pelvis', (0.066, -0.1, 1.085)),
    ('c_tail_R_1', 'c_tail_R_0', (0.078, -0.13, 0.9851)),
    ('c_tail_R_2', 'c_tail_R_1', (0.09, -0.1599, 0.8852)),
    ('c_tail_R_3', 'c_tail_R_2', (0.102, -0.1899, 0.7853)),
    ('c_tail_R_4', 'c_tail_R_3', (0.114, -0.2199, 0.6853)),
    ('c_tail_R_5', 'c_tail_R_4', (0.1259, -0.2499, 0.5854)),
    ('c_tail_R_6', 'c_tail_R_5', (0.1379, -0.2798, 0.4855)),
    ('flap_0', 'pelvis', (-0.02, 0.1, 1.085)),
    ('flap_1', 'flap_0', (-0.02, 0.1215, 0.8725)),
    ('spine', 'pelvis', (0.0, -0.0, 1.11)),
    ('chest', 'spine', (0.0, -0.0, 1.3)),
    ('c_scarf_0', 'chest', (-0.05, -0.135, 1.535)),
    ('c_scarf_1', 'c_scarf_0', (-0.05, -0.2599, 1.4718)),
    ('c_scarf_2', 'c_scarf_1', (-0.05, -0.3849, 1.4087)),
    ('c_scarf_3', 'c_scarf_2', (-0.05, -0.5098, 1.3455)),
    ('c_scarf_4', 'c_scarf_3', (-0.05, -0.6348, 1.2823)),
    ('c_scarf_5', 'c_scarf_4', (-0.05, -0.7597, 1.2191)),
    ('c_scarf_6', 'c_scarf_5', (-0.05, -0.8846, 1.156)),
    ('c_scarf_7', 'c_scarf_6', (-0.05, -1.0096, 1.0928)),
    ('c_scarf_8', 'c_scarf_7', (-0.05, -1.1345, 1.0296)),
    ('c_scarf_9', 'c_scarf_8', (-0.05, -1.2594, 0.9665)),
    ('c_scarf_10', 'c_scarf_9', (-0.05, -1.3844, 0.9033)),
    ('c_scarf_11', 'c_scarf_10', (-0.05, -1.5093, 0.8401)),
    ('c_scarf_12', 'c_scarf_11', (-0.05, -1.6343, 0.777)),
    ('c_scarf_13', 'c_scarf_12', (-0.05, -1.7592, 0.7138)),
    ('head', 'chest', (0.0, -0.0, 1.545)),
    ('crest_0', 'head', (0.0, 0.03, 1.765)),
    ('crest_1', 'crest_0', (0.0, -0.11, 1.876)),
    ('crest_L', 'head', (-0.03, 0.02, 1.755)),
    ('crest_R', 'head', (0.03, 0.02, 1.755)),
    ('winglet_L', 'head', (-0.097, 0.008, 1.662)),
    ('winglet_R', 'head', (0.097, 0.008, 1.662)),
    ('mantle_B', 'chest', (0.0, -0.09, 1.47)),
    ('mantle_F', 'chest', (0.0, 0.085, 1.47)),
    ('upper_arm_L', 'chest', (-0.172, -0.0, 1.435)),
    ('forearm_L', 'upper_arm_L', (-0.184, -0.0, 1.145)),
    ('hand_L', 'forearm_L', (-0.184, -0.0, 0.875)),
    ('sleeve_L', 'forearm_L', (-0.184, -0.0, 1.075)),
    ('upper_arm_R', 'chest', (0.172, -0.0, 1.435)),
    ('forearm_R', 'upper_arm_R', (0.184, -0.0, 1.145)),
    ('hand_R', 'forearm_R', (0.184, -0.0, 0.875)),
    ('sleeve_R', 'forearm_R', (0.184, -0.0, 1.075)),
    ('thigh_L', 'pelvis', (-0.09, -0.0, 0.985)),
    ('shin_L', 'thigh_L', (-0.096, -0.0, 0.515)),
    ('foot_L', 'shin_L', (-0.096, -0.0, 0.09)),
    ('toe_L', 'foot_L', (-0.096, 0.105, 0.026)),
    ('thigh_R', 'pelvis', (0.09, -0.0, 0.985)),
    ('shin_R', 'thigh_R', (0.096, -0.0, 0.515)),
    ('foot_R', 'shin_R', (0.096, -0.0, 0.09)),
    ('toe_R', 'foot_R', (0.096, 0.105, 0.026)),
]
AT = {b[0]: V(*b[2]) for b in BONES}
J_HEAD = AT["head"]
HEAD_SCALE = 1.2
HAND_SCALE = 1.28


def w_torso():
    return H.w_z([("pelvis", 0), ("spine", 1.11), ("chest", 1.3)], soft=[0, 0.06, 0.07])


def chain_w(prefix, n, p0, d, length, soft=0.05):
    names = ["%s_%d" % (prefix, i) for i in range(n)]
    cuts = [i / float(n) for i in range(1, n)]
    return H.w_chain(names, cuts, lambda co: H.clamp01((co - p0).dot(d) / length), soft=soft)


def feather(part, root, tip, width, mat, tip_mat=None, bend=V(0, 0, 0), th=0.012, n=6):
    """A flat quill: widest a third of the way along, ending in a point, lying across `side`."""
    d = tip - root
    ln = d.length
    ax = d / ln
    ref = V(0, 0, 1) if abs(ax.z) < 0.9 else V(0, 1, 0)
    side = ax.cross(ref).normalized()

    def fn(u, v):
        w = width * (0.25 + 0.75 * sin(pi * min(v * 1.25 + 0.12, 1.0)) ** 0.7) * (1 - v ** 2.2)
        return root + d * v + bend * (4 * v * (1 - v)) + side * ((u - 0.5) * 2 * w)
    sheet(part, fn, 2, n, mat, mat, mat, th, None, mat_fn=(lambda u, v: tip_mat if (tip_mat and v > 0.72) else None))


def quill(part, root, tip, width, mat, tip_mat=None, bend=V(0, 0, 0), face=V(0, -1, 0), th=0.011, n=5, tip_at=0.7,
          base_mat=None):
    """A feather whose flat faces `face` (so it reads from that side): a long vane, pointed tip."""
    d = tip - root
    ax = d.normalized()
    side = ax.cross(face).normalized()

    def fn(u, v):
        w = width * (0.3 + 0.7 * sin(pi * min(v * 1.15 + 0.14, 1.0)) ** 0.6) * (1 - v ** 3.5)
        return root + d * v + bend * (4 * v * (1 - v)) + side * ((u - 0.5) * 2 * w)
    sheet(part, fn, 2, n, mat, mat, mat, th, root - face,
          mat_fn=(lambda u, v: tip_mat if (tip_mat and v > tip_at) else (base_mat if (base_mat and v < 0.22) else None)))


def build():
    H.reset()
    H.make_materials(PAL, "")
    for name, parent, pos in BONES:
        Rig.bone(name, V(*pos), parent)

    # ======================================================== TORSO
    H.group("torso")
    body = Clay(voxel=0.011, smooth_iters=6, tris=2800)
    body.loft([vk(0.86, 0.03, 0.03), vk(0.90, 0.116, 0.09, 0.104), vk(0.96, 0.14, 0.1, 0.12),
               vk(1.03, 0.124, 0.09, 0.1), vk(1.11, 0.098, 0.078, 0.076), vk(1.19, 0.11, 0.088, 0.08),
               vk(1.30, 0.136, 0.108, 0.094, y=0.004), vk(1.38, 0.15, 0.114, 0.1, y=0.005),
               vk(1.44, 0.144, 0.098, 0.096), vk(1.485, 0.1, 0.08, 0.085), vk(1.525, 0.05, 0.048, 0.052),
               vk(1.60, 0.044, 0.044, 0.046), vk(1.63, 0.03, 0.03)], "under", sides=20, steps=4)
    for sx in (1, -1):
        body.ball(V(sx * 0.155, 0.0, 1.432), 0.058, "under", squash=(1.0, 0.95, 0.9))
    torso_p = Part("torso", w_torso(), line=0.55)
    body.into(torso_p)
    TS = Surf(body)
    # membrane swatch (hidden inside the chest): the game reads the wingsuit colour from it
    sw = Part("swatch", "chest", line=0.0, ao=0.0)
    sw.merge(H.ball_bm(V(0, 0, 1.36), 0.02, "membrane", sides=6))

    # wrap tunic: crossed at the chest, left over right
    z0, z1 = 1.07, 1.47

    def gap(z):
        return radians(3 + 30 * H.clamp01((z - 1.16) / 0.3) ** 1.3)

    def tunic_fn(u, v):
        z = lerp(z0, z1, v)
        g = gap(z)
        a = pi / 2 + g + (2 * pi - 2 * g) * u
        return TS.hit(a, z, 0.014 + 0.004 * sin(pi * v))
    tun = Part("tunic", w_torso(), line=0.6, paint=H.paint_folds(6, 0.2, ztop=1.42, zbot=0.95, phase=0.3))
    sheet(tun, tunic_fn, 34, 12, "tunic", "cowl", "wrap", 0.014, V(0, 0, 1.3), relax=1)
    for side in (0.0, 1.0):
        pts = [tunic_fn(side, v / 10.0) + V(0, 0.004, 0) for v in range(11)]
        tube(tun, pts, [0.0095] * 11, "wrap", sides=6, steps=2)
    # sash and courier cord, knotted on the left with two saffron tassels
    sash = Part("sash", w_torso(), line=0.5)
    H.surf_band(sash, TS, 1.085, 0.085, "under", th=0.016, off=0.006, sides=26, bevel=0.3)
    cord = Part("cord", w_torso(), line=0.25)
    pts = [TS.hit(a * 2 * pi / 26, 1.085 + 0.012 * sin(a * 2 * pi / 26 * 2), 0.026) for a in range(27)]
    tube(cord, pts, [0.009] * 27, "accent_cloth", sides=6, steps=1)
    KN = TS.hit(radians(128), 1.085, 0.03)
    cord.merge(H.ball_bm(KN, 0.022, "accent_cloth"))
    for k in (0, 1):
        e = KN + V(-0.01 - 0.02 * k, 0.012, -0.1 - 0.04 * k)
        tube(cord, [KN, (KN + e) / 2 + V(-0.01, 0.01, 0), e, e + V(0, 0, -0.05)], [0.006, 0.006, 0.016, 0.003], "accent_cloth", sides=6, steps=2)

    # ======================================================== BACK: the feather mantle (two tiers)
    H.group("back")
    NF = 9

    def mantle(tier, z_top, drop, rx1, ry_f, ry_b, mat, tip, vee=0.06, notch=0.05):
        def fn(u, v):
            a = pi / 2 + radians(22) + (2 * pi - radians(44)) * u
            back = 0.5 - 0.5 * sin(a)
            rx = lerp(0.082, rx1, v ** 0.8)
            ry = lerp(0.078, lerp(ry_f, ry_b, back), v ** 0.8)
            scal = abs(sin(u * NF * pi))               # each lobe is a feather: pointed, not scalloped
            # the back hangs in a V between the shoulder blades (a folded pair of wings), the front stays short
            z = z_top - (drop + vee * back ** 2.2) * v ** 1.25 + notch * v * (1 - scal) * (1 + 0.8 * back) - 0.02 * v
            return V(rx * cos(a), -0.008 + ry * sin(a), z)

        def wfn(co):
            k = H.clamp01((z_top - co.z) / (drop + 0.04 + vee * 0.6)) * 0.75
            b = "mantle_B" if co.y < 0.0 else "mantle_F"
            return {"chest": 1 - k, b: k}
        p = Part("mantle_%d" % tier, wfn, line=0.6, ao=0.6)
        sheet(p, fn, NF * 4, 7, mat, "under", tip, 0.014, V(0, 0, 1.3), mat_fn=lambda u, v: tip if v > 0.74 else None)

    mantle(0, 1.535, 0.19, 0.30, 0.165, 0.225, "cowl", "feather", vee=0.2, notch=0.085)
    mantle(1, 1.55, 0.10, 0.215, 0.135, 0.17, "feather", "scarf", vee=0.07, notch=0.06)
    # clasp: a saffron feather pin at the throat
    cl = Part("clasp", "chest", line=0.35)
    gem(cl, V(0, 0.118, 1.47), 0.022, 0.014, 0.034, "accent_brass")

    # ======================================================== HEAD: hood, goggles, beak
    H.group("head")
    head_p = Part("head", "head", line=0.6, scale=(J_HEAD, HEAD_SCALE))
    HC = V(0, 0.012, 1.668)
    ha, hb, hc = 0.098, 0.112, 0.122
    hood = Clay(voxel=0.009, smooth_iters=4, tris=1500)
    keys = [vk(1.53, 0.046, 0.046), vk(1.565, 0.05, 0.05)]
    for dz in (-0.1, -0.066, -0.02, 0.04, 0.088, 0.112, 0.1215):
        s = sqrt(max(1 - (dz / hc) ** 2, 0.0004))
        keys.append(vk(HC.z + dz, ha * s * 1.04, hb * s, hb * s * 1.1, y=HC.y))
    hood.loft(keys, "cowl", sides=16, steps=3)
    hood.into(head_p)

    def face_y(x, z, off):
        arg = 1 - (x / (ha + off)) ** 2 - (z / (hc + off)) ** 2
        y = (hb + off) * sqrt(max(arg, 0.10))
        y += 0.03 * exp(-(x / 0.03) ** 2) * exp(-((z + 0.03) / 0.045) ** 2)      # the mask swells toward the beak
        return y

    def on_face(off):
        return lambda x, z, h: V(HC.x + x, HC.y + face_y(x, z, off) + h, HC.z + z)

    mask_p = Part("mask", "head", line=0.5, hard=0.002, scale=(J_HEAD, HEAD_SCALE), sharp=55.0)
    zs = [-0.12, -0.095, -0.05, 0.0, 0.045, 0.08, 0.1]
    ws = [0.006, 0.046, 0.078, 0.094, 0.098, 0.086, 0.05]

    def mask_fn(u, v):
        z = H.catmull(zs, v * 6.0)
        w = H.catmull(ws, v * 6.0)
        x = (2 * u - 1) * w
        return V(HC.x + x, HC.y + face_y(x, z, 0.01), HC.z + z)
    sheet(mask_p, mask_fn, 14, 12, "mask", "under", "mask", 0.014, HC)
    # flight goggles: big round lenses in leather rims, a glint on each
    gog = Part("goggles", "head", line=0.4, scale=(J_HEAD, HEAD_SCALE))
    rim_p = Part("goggle_rims", "head", line=0.35, ao=0.35, hard=0.0015, scale=(J_HEAD, HEAD_SCALE), edge=1.0)
    lid_p = Part("goggle_lids", "head", line=0.0, ao=0.0, scale=(J_HEAD, HEAD_SCALE))
    marks = Part("face_marks", "head", line=0.0, ao=0.2, scale=(J_HEAD, HEAD_SCALE))
    def hs(p):
        return J_HEAD + (p - J_HEAD) * HEAD_SCALE

    # The face acts (scripts/characters/face.gd): each dark lens is on its own bone and closes
    # like a shutter inside its rim, a small feather brow sits over each, the lower beak opens.
    for sx in (1, -1):
        c = on_face(0.012)(sx * 0.046, 0.022, 0.0)
        n = V(sx * 0.32, 1, 0.05).normalized()
        etag = "R" if sx > 0 else "L"
        # leather cup, a brass rim standing proud of it, and inside the rim a pale shutter (the
        # "lid"): the dark glass lens in front of it is on the eye bone and closes to a slit, so a
        # squint shows as a wide band of lid above and below a dark line
        stud(gog, c, 0.047, "strap", fwd=n, h=0.016)
        e1 = n.cross(V(0, 0, 1)).normalized()
        e2 = e1.cross(n).normalized()
        H.band(rim_p, (lambda a, c=c, n=n, e1=e1, e2=e2: (c + n * 0.014 + (e1 * cos(a) + e2 * sin(a)) * 0.0375, e1 * cos(a) + e2 * sin(a))),
               "accent_brass", 0.016, 0.0085, sides=14, z_dir=n, bevel=0.4)
        stud(lid_p, c + n * 0.014, 0.039, "feather", fwd=n, h=0.006)
        Rig.bone("eye_" + etag, hs(c + n * 0.02), "head")
        ep = Part("face_eye_" + etag, "eye_" + etag, line=0.0, ao=0.0, scale=(J_HEAD, HEAD_SCALE))
        stud(ep, c + n * 0.02, 0.0325, "eye", fwd=n, h=0.009)
        stud(ep, c + n * 0.028 + V(sx * 0.009, 0, 0.012), 0.009, "scarf", fwd=n, h=0.003)
        Rig.bone("brow_" + etag, hs(on_face(0.02)(sx * 0.05, 0.07, 0.0)), "head")
        bp = Part("face_brow_" + etag, "brow_" + etag, line=0.35, hard=0.002, scale=(J_HEAD, HEAD_SCALE))
        bq = [(0.012, 0.060), (0.020, 0.076), (0.094, 0.082), (0.102, 0.066), (0.05, 0.062)]
        plate(bp, [(sx * x, z) for x, z in (bq if sx > 0 else bq[::-1])], on_face(0.022), 0.011, "tunic", cuts=1)
        pts = [on_face(0.016)(sx * x, 0.022 - 0.02 * (x - 0.08) / 0.03, 0.0) for x in (0.08, 0.095, 0.108)]
        tube(gog, pts, [0.012, 0.012, 0.011], "strap", sides=6, steps=1, flat=0.5)
    # the beak: long, saffron, hooked down
    B0 = on_face(0.0)(0.0, -0.03, 0.0)
    # NEW bone: the upper half lifts as the lower drops (driven by air_character.gd from the face's
    # mouth value), so the open beak reads from the front as well as from the side
    Rig.bone("beak_up", hs(B0 + V(0, -0.005, -0.008)), "head")
    beak = Part("beak", lambda co, y0=hs(B0).y: {"head": 1 - smooth(y0 - 0.012, y0 + 0.02, co.y), "beak_up": smooth(y0 - 0.012, y0 + 0.02, co.y)},
                line=0.5, scale=(J_HEAD, HEAD_SCALE), sharp=60.0)
    bk = 1.0 if VARIANT != "b" else 0.6
    Loft([(B0 + V(0, -0.02, 0.0), 0.034, 0.03), (B0 + V(0, 0.02, -0.004), 0.03, 0.028), (B0 + V(0, 0.065 * bk, -0.022), 0.02, 0.02),
          (B0 + V(0, 0.105 * bk, -0.055), 0.01, 0.011), (B0 + V(0, 0.118 * bk, -0.085), 0.002, 0.002)],
         ref=V(0, 0, 1)).build(beak, "accent", sides=8, steps=3)
    Rig.bone("jaw", hs(B0 + V(0, 0.0, -0.014)), "head")
    jaw = Part("beak_lower", "jaw", line=0.45, scale=(J_HEAD, HEAD_SCALE), sharp=60.0)
    Loft([(B0 + V(0, -0.015, -0.02), 0.027, 0.015), (B0 + V(0, 0.022, -0.026), 0.025, 0.015), (B0 + V(0, 0.062 * bk, -0.043), 0.016, 0.011),
          (B0 + V(0, 0.096 * bk, -0.066), 0.002, 0.002)], ref=V(0, 0, 1)).build(jaw, "accent", sides=8, steps=3)
    # the inside of the mouth: a dark tongue that rides half way between the two halves, so an
    # open beak shows a dark gape instead of the collar behind it
    gape = Part("beak_gape", lambda co: {"head": 0.5, "jaw": 0.5}, line=0.0, ao=0.0, scale=(J_HEAD, HEAD_SCALE))
    Loft([(B0 + V(0, -0.012, -0.018), 0.023, 0.012), (B0 + V(0, 0.03, -0.021), 0.021, 0.012), (B0 + V(0, 0.062 * bk, -0.034), 0.013, 0.009),
          (B0 + V(0, 0.086 * bk, -0.05), 0.002, 0.002)], ref=V(0, 0, 1)).build(gape, "under", sides=6, steps=2)
    sz_ = 0.03
    ss_ = sqrt(1 - (sz_ / hc) ** 2)
    spts = []
    for i in range(13):
        a = radians(200 + 140 * i / 12.0)
        spts.append(V(HC.x + (ha * 1.04 * ss_ + 0.004) * cos(a), HC.y + (hb * 1.1 * ss_ + 0.004) * sin(a), HC.z + sz_ + 0.012 * cos(a) ** 2))
    tube(gog, spts, [0.013] * 13, "strap", sides=6, steps=1, flat=0.45, ref=V(0, 0, 1))
    stud(rim_p, spts[6] + V(0, -0.004, 0), 0.02, "accent_brass", fwd=V(0, -1, 0), h=0.009)
    # cheek feathers painted on the mask
    for sx in (1, -1):
        for k in range(2):
            pts = [(0.05 + 0.014 * k, -0.04 - 0.02 * k), (0.082 + 0.006 * k, -0.018 - 0.022 * k), (0.06 + 0.012 * k, -0.05 - 0.022 * k)]
            plate(marks, [(sx * x, z) for x, z in (pts if sx > 0 else pts[::-1])], on_face(0.0105), 0.003, "tunic", cuts=0)

    # crest: three long quills from the crown, and a fan of winglets at each temple
    hs = 1.0 if VARIANT != "c" else 1.35
    c0, c1 = AT["crest_0"], AT["crest_1"]
    cr = Part("crest", lambda co: {"crest_0": smooth(c1.y - 0.05, c1.y + 0.03, co.y), "crest_1": 1 - smooth(c1.y - 0.05, c1.y + 0.03, co.y)},
              line=0.55, ao=0.5, scale=(J_HEAD, HEAD_SCALE))
    feather(cr, c0 + V(0, 0.01, -0.02), c0 + V(0, -0.50 * hs, 0.25 * hs), 0.054, "feather", "accent_cloth", bend=V(0, 0, 0.10), n=8)
    for sx, tag in ((1, "R"), (-1, "L")):
        p = Part("crest_" + tag, "crest_" + tag, line=0.55, ao=0.5, scale=(J_HEAD, HEAD_SCALE))
        r = AT["crest_" + tag]
        feather(p, r + V(0, 0.0, -0.02), r + V(sx * 0.15 * hs, -0.37 * hs, 0.15 * hs), 0.052, "feather", "tunic", bend=V(sx * 0.03, 0, 0.07), n=7)
        feather(p, r + V(sx * 0.02, -0.01, -0.035), r + V(sx * 0.25 * hs, -0.27 * hs, 0.03 * hs), 0.044, "feather", "cowl", bend=V(sx * 0.04, 0, 0.04), n=6)
        wp = Part("winglet_" + tag, "winglet_" + tag, line=0.55, ao=0.5, scale=(J_HEAD, HEAD_SCALE))
        r = AT["winglet_" + tag] + V(sx * 0.008, 0, 0)
        for k, (dz, ln) in enumerate(((0.075, 0.22), (0.02, 0.29), (-0.04, 0.21))):
            feather(wp, r + V(0, 0.02, dz * 0.25), r + V(sx * (0.06 + 0.025 * k), -ln * hs, dz * hs + 0.02), 0.038, "feather",
                    "cowl" if k != 1 else "accent_cloth", bend=V(sx * 0.03, 0, 0.02), n=5)
        stud(head_p, r + V(sx * 0.004, 0.01, 0.0), 0.026, "strap", fwd=V(sx, 0, 0), h=0.012)

    # ======================================================== ARMS
    H.group("arms")
    for sx, tag in ((1, "R"), (-1, "L")):
        SH, EL, WR, SL = AT["upper_arm_" + tag], AT["forearm_" + tag], AT["hand_" + tag], AT["sleeve_" + tag]
        X = EL.x
        w_arm = H.w_z([("forearm_" + tag, 0), ("upper_arm_" + tag, EL.z)], soft=0.05)
        arm = Clay(voxel=0.009, smooth_iters=5, tris=1400)
        arm.loft([vk(1.50, 0.02, 0.02, x=SH.x), vk(1.475, 0.052, 0.054, x=SH.x), vk(1.43, 0.062, 0.066, x=SH.x + sx * 0.004),
                  vk(1.34, 0.054, 0.058, x=SH.x + sx * 0.008), vk(1.24, 0.046, 0.05, x=X), vk(1.145, 0.042, 0.045, x=X),
                  vk(1.08, 0.044, 0.047, x=X), vk(0.98, 0.038, 0.039, x=X), vk(0.895, 0.03, 0.032, x=X),
                  vk(0.87, 0.02, 0.02, x=X)], "tunic", sides=14, steps=3)
        arm_p = Part("arm_" + tag, w_arm, line=0.55)
        arm.into(arm_p, lambda c: ("wrap" if c.z < 1.0 else "under") if c.z < 1.13 else None)
        AL = Loft([vk(1.08, 0.044, 0.047, x=X), vk(0.98, 0.038, 0.039, x=X), vk(0.895, 0.03, 0.032, x=X)])
        for z in (0.975, 0.93):
            H.loft_band(arm_p, AL, z - 0.008, z + 0.008, "strap" if z > 0.95 else "accent_brass", th=0.005, sides=12, off=0.0)

        # bell sleeve: flares from above the elbow, its hem cut into feather points
        def sleeve_fn(u, v, X=X, sx=sx):
            a = 2 * pi * u
            pk = abs(sin(a * 2.5 + 0.4)) ** 0.8
            r = lerp(0.041, 0.112, v ** 1.15)            # starts inside the arm, under the band: no open mouth at the top
            back = 0.5 - 0.5 * sin(a)
            z = lerp(1.268, 1.09 - 0.05 * back, v) + 0.04 * v * (1 - pk)
            return V(X + r * cos(a), r * 1.1 * sin(a) - 0.02 * v, z)
        def sleeve_w(co, tag=tag):
            up = smooth(1.15, 1.24, co.z)                 # the top of the bell rides the upper arm
            hem = 0.85 * smooth(1.16, 1.05, co.z)
            return {"upper_arm_" + tag: up, "forearm_" + tag: (1 - up) * (1 - hem), "sleeve_" + tag: (1 - up) * hem}
        sl = Part("sleeve_" + tag, sleeve_w, line=0.6, ao=0.6, paint=H.paint_add(
            H.paint_folds(5, 0.22, ztop=1.24, zbot=1.02, centre=V(X, 0, 0), phase=0.7), lambda co: 0.16 * smooth(1.12, 1.24, co.z)))
        sheet(sl, sleeve_fn, 20, 8, "tunic", "cowl", "wrap", 0.013, V(X, 0, 1.12), closed_u=True,
              mat_fn=lambda u, v: "feather" if v > 0.8 else None)
        H.loft_band(arm_p, Loft([vk(1.27, 0.052, 0.056, x=X), vk(1.23, 0.05, 0.054, x=X)]), 1.238, 1.262, "accent_brass", th=0.008, sides=14, off=0.002)

        # the wing: five flight feathers along the back of the forearm, longest at the wrist. Arms
        # down they hang as a folded wing beside the hip (the silhouette from behind); arms out they
        # are the trailing edge of the wing. Their far halves ride the sleeve's spring bone.
        def wing_w(co, tag=tag, X=X):
            far = H.clamp01(((co - V(X, 0, 1.0)).length - 0.1) / 0.3) * 0.7
            return {"forearm_" + tag: 1 - far, "sleeve_" + tag: far}
        wg = Part("wing_" + tag, wing_w, line=0.55, ao=0.4)
        NW = 5
        for i in range(NW):
            f = i / (NW - 1.0)
            root = V(X + sx * 0.022, -0.028, lerp(1.125, 0.945, f))
            tip = root + V(sx * (0.11 + 0.10 * f), -(0.15 + 0.17 * f), -(0.10 + 0.24 * f))
            quill(wg, root, tip, 0.054 + 0.012 * f, "feather", "cowl", bend=V(sx * 0.02, -0.02, 0.0), face=V(sx * 0.55, -0.8, 0.25),
                  n=5, tip_at=0.66, base_mat="tunic")

        hj, hand_p = H.hand2(tag, WR, sx, "strap", "strap", scale=HAND_SCALE, curl=0.1, thick=0.9, line=0.4, length=1.1)

    # ======================================================== LEGS
    H.group("legs")
    for sx, tag in ((1, "R"), (-1, "L")):
        HP, KN_, AN, TO = AT["thigh_" + tag], AT["shin_" + tag], AT["foot_" + tag], AT["toe_" + tag]
        X = KN_.x
        w_leg = H.w_z([("shin_" + tag, 0), ("thigh_" + tag, KN_.z)], soft=0.06)
        leg = Clay(voxel=0.01, smooth_iters=5, tris=2000)
        # cropped trousers, full at the thigh, gathered under the knee
        leg.loft([vk(1.03, 0.03, 0.03, x=X), vk(0.995, 0.076, 0.084, x=X), vk(0.92, 0.1, 0.106, 0.112, x=X + sx * 0.006),
                  vk(0.78, 0.092, 0.1, 0.1, x=X + sx * 0.006), vk(0.62, 0.074, 0.082, x=X), vk(0.515, 0.064, 0.07, 0.068, x=X),
                  vk(0.44, 0.07, 0.072, 0.078, x=X), vk(0.40, 0.062, 0.064, 0.07, x=X), vk(0.38, 0.03, 0.03, x=X)],
                 "trousers", sides=16, steps=4)
        leg.loft([vk(0.42, 0.03, 0.03, x=X), vk(0.39, 0.044, 0.044, 0.054, x=X), vk(0.30, 0.041, 0.04, 0.052, x=X),
                  vk(0.18, 0.032, 0.034, 0.036, x=X), vk(0.12, 0.031, 0.033, x=X), vk(0.08, 0.02, 0.02, x=X)],
                 "wrap", sides=14, steps=4)
        leg_p = Part("leg_" + tag, w_leg, line=0.6)
        leg.into(leg_p)
        SHL = Loft([vk(0.39, 0.044, 0.044, 0.054, x=X), vk(0.30, 0.041, 0.04, 0.052, x=X), vk(0.18, 0.032, 0.034, 0.036, x=X)])
        for z in (0.34, 0.27, 0.2):
            H.loft_band(leg_p, SHL, z - 0.007, z + 0.007, "strap", th=0.005, sides=12, off=0.0)
        H.loft_band(leg_p, Loft([vk(0.44, 0.07, 0.072, 0.078, x=X), vk(0.40, 0.062, 0.064, 0.07, x=X)]), 0.402, 0.43, "accent_brass",
                    th=0.008, sides=14, off=0.001)
        # light shoes, up on the toes: the toe is its own bone
        ft = Clay(voxel=0.0075, smooth_iters=4, tris=1200)
        ft.loft([(V(X, -0.075, 0.06), 0.012, 0.012), (V(X, -0.06, 0.066), 0.036, 0.046), (V(X, -0.005, 0.082), 0.044, 0.07, 0.066),
                 (V(X, 0.06, 0.06), 0.048, 0.044, 0.044), (V(X, 0.12, 0.04), 0.05, 0.032, 0.03), (V(X, 0.18, 0.034), 0.04, 0.026, 0.024),
                 (V(X, 0.225, 0.04), 0.018, 0.016), (V(X, 0.24, 0.062), 0.003, 0.003)],
                "under", sides=14, steps=3, ref=V(0, 0, 1))
        ft_p = Part("foot_" + tag, lambda co, tag=tag, ty=TO.y: {"foot_" + tag: 1 - smooth(ty - 0.03, ty + 0.03, co.y),
                                                                "toe_" + tag: smooth(ty - 0.03, ty + 0.03, co.y)}, line=0.6)
        ft.into(ft_p, lambda c: "accent_cloth" if c.y > 0.2 else ("wrap" if c.z > 0.092 else None))
        # ankle winglet: one small feather each side of the heel
        aw = Part("ankle_wing_" + tag, "foot_" + tag, line=0.5, ao=0.5)
        feather(aw, V(X + sx * 0.04, -0.03, 0.1), V(X + sx * 0.09, -0.23, 0.18), 0.04, "feather", "accent_cloth", bend=V(sx * 0.02, 0, 0.01), n=5)

    # ======================================================== CLOTH
    H.group("cloth")
    # the tunic's front flap: a long tongue between the legs
    f0, f1 = AT["flap_0"], AT["flap_1"]

    def flap_fn(u, v):
        x = (2 * u - 1) * (0.095 - 0.012 * v)
        z = lerp(f0.z + 0.01, 0.63, v) - (0.09 * (1 - abs(2 * u - 1)) if v > 0.99 else 0.0)
        return V(f0.x + x, 0.092 + 0.045 * v ** 0.8 - 0.35 * x * x, z)
    fp = Part("flap", lambda co: {"flap_0": 1 - smooth(f1.z + 0.06, f1.z - 0.06, co.z), "flap_1": smooth(f1.z + 0.06, f1.z - 0.06, co.z)},
              line=0.55, ao=0.5)
    sheet(fp, flap_fn, 6, 10, "tunic", "cowl", "wrap", 0.014, V(0, 0, 0.85),
          mat_fn=lambda u, v: "wrap" if (abs(2 * u - 1) > 0.7 or v > 0.9) else None)
    gem(fp, flap_fn(0.5, 0.72) + V(0, 0.012, 0), 0.024, 0.012, 0.034, "accent_brass")

    # swallow tails: two long feather-shaped coat tails down the back
    for sx, tag in ((1, "R"), (-1, "L")):
        p0, p1 = AT["c_tail_%s_0" % tag], AT["c_tail_%s_6" % tag]
        d = (p1 - p0).normalized()
        L = (p1 - p0).length * 7.0 / 6.0 + 0.1
        side = (V(1, 0, 0) - d * d.x).normalized()
        nrm = d.cross(side).normalized()

        def tail_fn(u, v, p0=p0, d=d, side=side, L=L, sx=sx):
            w = 0.03 + 0.1 * sin(pi * min(v * 1.1 + 0.1, 1.0)) ** 0.8 * (1 - v ** 2.5)
            x = (2 * u - 1) * w
            return p0 + V(0, 0, 0.02) + d * (L * v) + side * (x + sx * 0.02 * v) + nrm * (0.25 * x * x / 0.1)
        tp = Part("tail_" + tag, chain_w("c_tail_" + tag, 7, p0, d, L), line=0.6, ao=0.45)
        sheet(tp, tail_fn, 6, 16, "tunic", "cowl", "wrap", 0.014, V(0, 0.3, 0.8),
              mat_fn=lambda u, v: "accent_cloth" if v > 0.92 else ("trousers" if v > 0.7 else ("cowl" if (abs(u - 0.5) < 0.09 or v > 0.45) else None)))

    # the scarf: wound once round the neck, then one long streamer with a saffron tip
    sc_p = Part("scarf_wrap", lambda co: {"chest": 0.7, "head": 0.3}, line=0.55, ao=0.5)
    ring = Clay(voxel=0.01, smooth_iters=4, tris=900)
    pts = [V(0.092 * cos(a), -0.008 + 0.09 * sin(a), 1.535 - 0.014 * sin(a) + 0.008 * sin(3 * a)) for a in [i * 2 * pi / 12 for i in range(12)]]
    for i in range(12):
        ring.capsule(pts[i], pts[(i + 1) % 12], 0.04, 0.04, "scarf")
    ring.into(sc_p)
    s0, s13 = AT["c_scarf_0"], AT["c_scarf_13"]
    d = (s13 - s0).normalized()
    L = (s13 - s0).length * 14.0 / 13.0

    def scarf_fn(u, v):
        w = 0.066 + 0.03 * smooth(0.25, 1.0, v)                     # a streamer: it widens to a swallow-tailed end
        tipcut = 0.2 * (abs(2 * u - 1) - 0.45) if v > 0.999 else 0.0       # deeply forked end
        return s0 + d * (L * v + tipcut) + V((2 * u - 1) * w, 0, 0)
    sp = Part("scarf", chain_w("c_scarf", 14, s0, d, L, soft=0.03), line=0.55, ao=0.3)
    sheet(sp, scarf_fn, 4, 42, "scarf", "scarf", "scarf", 0.012, s0 + V(0, 0, -1),
          mat_fn=lambda u, v: "accent_cloth" if v > 0.925 else ("cowl" if (0.80 < v < 0.83 or 0.86 < v < 0.89) else None))

    # ======================================================== PROP: the message tube on his back
    H.group("prop")
    tb = Part("tube", "chest", line=0.6, hard=0.003)
    a_, b_ = V(0.17, -0.155, 1.33), V(-0.13, -0.15, 1.05)
    dd = (b_ - a_).normalized()
    Loft([(a_, 0.046, 0.046), (a_ + dd * 0.02, 0.05, 0.05), (b_ - dd * 0.02, 0.05, 0.05), (b_, 0.046, 0.046)]).build(tb, "feather", sides=10, steps=1)
    for t in (0.0, 0.92):
        c = a_ + (b_ - a_) * t
        Loft([(c - dd * 0.012, 0.056, 0.056), (c + dd * 0.04, 0.056, 0.056)]).build(tb, "accent_brass", sides=10, steps=1)
    Loft([(a_ - dd * 0.045, 0.02, 0.02), (a_ - dd * 0.012, 0.05, 0.05)]).build(tb, "strap", sides=10, steps=1)
    st = Part("strap", w_torso(), line=0.45)

    def strap_fn(u, v):
        a = 2 * pi * u + radians(200)
        z = 1.2 + 0.19 * cos(a - radians(20))
        return TS.hit(a, z + (v - 0.5) * 0.04, 0.034)
    sheet(st, strap_fn, 30, 1, "strap", "strap", "strap", 0.01, V(0, 0, 1.25), closed_u=True)
    stud(st, strap_fn(0.47, 0.5) + V(0, 0.008, 0), 0.02, "accent_brass", fwd=V(0.2, 1, 0))


if __name__ == "__main__":
    build()
    out = None if NOEXPORT else (OUT_OVERRIDE or OUT)
    H.finish("Air", out)
    if PREVIEW:
        os.makedirs(PREVIEW, exist_ok=True)
        H.render_previews(PREVIEW, "air_" + VARIANT)

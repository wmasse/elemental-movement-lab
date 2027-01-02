# The two chests: a squat lacquer trunk (tier 1), and a taller gilded one with glass panels (tier 2).
#   blender -b -P tools/weapon_chest_build.py [-- --preview <folder>]    -> assets/weapons/chest_1.glb, chest_2.glb
# Stands on z = 0, its middle at the origin; the front (the latch) looks along +y, Godot's -z.
# Bones: lid (hinge along the back edge), latch, tray (rises with the lid), slot (where the weapon floats).
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from weapon_lib import *

VIEWS = {"front": (0.0, 7.0, 2.2), "corner": (4.6, 4.8, 2.6), "back": (-4.2, -5.2, 2.6)}


def chest(tier):
    rich = tier == 2
    hw, hd, h = (0.46, 0.27, 0.34) if not rich else (0.54, 0.31, 0.42)
    lid = 0.17 if not rich else 0.24
    trim = "steel" if not rich else "brass"
    start([("lid", (0, -hd, h), None), ("latch", (0, hd + 0.01, h), "lid"), ("tray", (0, 0, h - 0.10), None),
           ("slot", (0, 0, h + 0.55), None)])
    # body: five boards, so it is hollow when open
    b = part(hard=0.008, line=0.7)
    slope = lambda y, z: 0.93 + 0.07 * (z / h)                # a little narrower at the foot
    prism(b, [(hd - 0.03, 0.04), (hd, 0.04), (hd, h), (hd - 0.03, h)], hw, "frame", taper=slope)
    prism(b, [(-hd, 0.04), (-hd + 0.03, 0.04), (-hd + 0.03, h), (-hd, h)], hw, "frame", taper=slope)
    prism(b, [(-hd, 0.03), (hd, 0.03), (hd, 0.08), (-hd, 0.08)], hw * 0.93, "frame")
    for s in (-1, 1):
        prism(b, [(-hd, 0.04), (hd, 0.04), (hd, h), (-hd, h)], 0.015, "frame", x=s * (hw - 0.035))
    # feet and corner irons
    c = part(hard=0.005)
    for sx in (-1, 1):
        for sy in (-1, 1):
            box(c, (sx * (hw - 0.07), sy * (hd - 0.042), 0.022), (0.12, 0.10, 0.044), "brass" if rich else "dark")
        box(c, (sx * (hw - 0.17), hd + 0.004, h * 0.5 + 0.02), (0.055, 0.014, h - 0.05), trim)
        box(c, (sx * (hw - 0.17), -hd - 0.004, h * 0.5 + 0.02), (0.055, 0.014, h - 0.05), trim)
    box(c, (0, hd + 0.003, h - 0.018), (hw * 2 - 0.02, 0.012, 0.030), trim)
    # the lid: a rounded side profile
    prof = [(-hd - 0.012, h + 0.004), (hd + 0.012, h + 0.004)]
    n = 7
    for k in range(n + 1):
        a = math.pi * k / n
        prof.append(((hd + 0.012) * math.cos(a), h + 0.04 + (lid - 0.04) * math.sin(a) ** 0.8))
    l = part("lid", hard=0.008, line=0.7)
    prism(l, prof, hw + 0.012, "bone" if not rich else "frame")
    t = part("lid", hard=0.004)
    wide = [(y * 1.03, h + (z - h) * 1.06) for y, z in prof]
    for x in ((-hw + 0.17, hw - 0.17) if not rich else (-hw + 0.14, hw - 0.14)):
        prism(t, wide, 0.0275, trim, x=x)
    # the ink in it: a round window in the front (both), glass flanks and a crest (tier 2)
    w = part(edge=0.0)
    wr = part()
    for bone_mat, r, y1 in (("glass", 0.062 if not rich else 0.078, hd + 0.014),):
        lathe(w, [(hd - 0.004, r), (y1, r), (y1 + 0.010, r * 0.7)], bone_mat, z=h * 0.50, sides=16)
        lathe(wr, [(hd - 0.004, r + 0.016), (y1 - 0.002, r + 0.016)], "brass", z=h * 0.50, sides=16)
    if rich:
        for s in (-1, 1):
            box(w, (s * 0.24, hd + 0.003, h * 0.50), (0.11, 0.012, h * 0.52), "glass")
        cr = part("lid", hard=0.003)
        prism(cr, [(-0.16, h + lid - 0.03), (0.16, h + lid - 0.03), (0.10, h + lid + 0.05), (0.0, h + lid + 0.022), (-0.10, h + lid + 0.05)], 0.014, "brass")
        cg = part("lid", edge=0.0)
        H.gem(cg, V(0, 0, h + lid + 0.060), 0.030, 0.030, 0.050, "glass")
        for s in (-1, 1):                                # wings on the shoulders: the outline says "better"
            prism(cr, [(-0.14, h + 0.05), (0.14, h + 0.05), (0.20, h + lid + 0.06), (0.02, h + lid - 0.02)], 0.012, "brass", x=s * (hw + 0.022))
    la = part("latch", hard=0.003)
    box(la, (0, hd + 0.022, h + 0.012), (0.090, 0.022, 0.095), "brass")
    box(la, (0, hd + 0.034, h - 0.006), (0.022, 0.010, 0.030), "dark")
    # inside: a tray of ink
    tr = part("tray", edge=0.0)
    box(tr, (0, 0, h - 0.10), (hw * 2 - 0.13, hd * 2 - 0.07, 0.03), "glass")
    finish("chest_%d" % tier, views=VIEWS, target=(0, 0, 0.28))


chest(1)
chest(2)

# The sidearm: a compact heavy pistol. Its mark is the hatchet nose, one slanted cut from the muzzle down to the
# chin. In the chin lies the ink: a thick glass barrel, wider than the slide, so that it glows along both flanks even
# from above and behind, where its owner sees it. A skeleton hammer and a brass trigger behind.
# Family marks it shares with the repeater, scatter and longshot: three slanted slots, a steel spear strip along the
# flank, leather with slanted slashes and a brass medallion, a faceted steel muzzle on a brass collar, a steel foot.
#   blender -b -P tools/weapon_sidearm_build.py [-- --preview <folder> [--fast] [--only hero,left,eye]]
# Numbers below are millimetres: y forward, z up, the bore at z 79, the slide closing on the frame at z 61.
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import weapon_lib2 as W
from weapon_lib2 import *


def mm(pts):
    return [tuple(c / 1000.0 for c in p) for p in pts]


def sx(pts, x0, x1):
    return pr_x(mm(pts), x0 / 1000.0, x1 / 1000.0)


def box(x0, x1, y0, y1, z0, z1):
    return sx([(y0, z0), (y1, z0), (y1, z1), (y0, z1)], x0, x1)


def on(sgn, bm):
    """A solid drawn on the right, or its mirror image on the left."""
    return bm if sgn > 0 else mirrored(bm)


TINY = dict(bevel=0, line=0, grid=0)                    # small turned or flat bits: no chamfer, no outline
BORE = 0.079
start([("slide", (0, 0, 0.079), None), ("mag", (0, -0.03, -0.06), None), ("trigger", (0, 0.040, 0.037), None),
       ("hammer", (0, -0.061, 0.063), None), ("muzzle", (0, 0.184, 0.079), None), ("eject", (0.012, 0.038, 0.090), None),
       ("support", (-0.018, 0.004, -0.018), None), ("sight", (0, -0.050, 0.1035), None)],
      pal={"gunmetal": "#454b59", "polymer": "#27282f", "steel": "#a0a9b8", "grip": "#5c3a2c", "brass": "#b47a3a"})

# ---------------------------------------------------------------- the slide
s = form("slide", "gunmetal", mm([(-64, 61), (-66, 70), (-71, 90), (-61, 97), (148, 97), (172, 91), (177, 80), (170, 61)]),
         front=mm(sym([(0, 55), (12.9, 55), (13.4, 79), (13.4, 86), (8.0, 97.2), (8.0, 105), (0, 105)])),
         top=mm(sym([(0, -75), (11.8, -75), (13.6, -58), (13.6, 138), (12.2, 180), (0, 180)])), bevel=0.0005, line=0.3, grad=0.38, grid=0.022, concave=False, clamp=False)
s.round_off(0.0014)
s.cut(lathe_y([(0.060, 0.0106), (0.200, 0.0106)], z=BORE, sides=24))
s.both(sx([(-80, 60), (180, 60), (180, 63.8), (-80, 63.8)], 12.2, 20))                       # the step above the frame
for g in grooves(mm([(-57, 67), (-53.2, 67), (-56.8, 84.5), (-60.6, 84.5)]), (0.0068, 0), 6, 0.0123, 0.02):
    s.both(g)                                                                                # where a hand racks it
for y in (82, 99, 116):                                                                      # three slanted slots: the barrel shows
    s.cut(sx([(y, 70.5), (y + 9.5, 70.5), (y + 15, 87), (y + 5.5, 87)], -20, 20))
s.cut(box(-5.5, 20, 12, 62, 83.4, 110))                                                      # ejection port, right and top
s.cut(box(-4.6, 4.6, -90, -55, 50, 92))                                                      # the hammer's slot
s.cut(box(-2.9, 2.9, -30, 8, 96, 110))                                                       # a sunk line along the top
s.cut(box(-1.5, 1.5, 68, 134, 96, 110))
piece("slide", "brass", box(-1.35, 1.35, 68.2, 133.8, 95.4, 96.8), **TINY)
piece("slide", "dark", box(-5.3, 12.4, 12.2, 61.8, 80, 83.8), **TINY)
piece("slide", "dark", box(-4.4, 4.4, -61, -54.4, 62, 91.5), **TINY)
for sgn in (1, -1):                                                                          # the steel spear
    sp = piece("slide", "steel", on(sgn, sx([(-11, 75.2), (64, 75.2), (74, 78.9), (69, 82.6), (-7.5, 82.6)], 12.4, 14.0)), bevel=0.0004, line=0, grad=0.15, concave=False)
    sp.cut(on(sgn, sx([(50, 74), (51, 74), (53.6, 84), (52.6, 84)], 13.0, 20)))

# sights: a broad black notch with two brass bars, a blade with a brass bead in front
r = form("slide", "gunmetal", mm([(-57, 95), (-55, 102), (-50, 104.5), (-41, 104.5), (-33, 97), (-33, 95)]),
         front=mm(sym([(0, 90), (10.5, 90), (10.5, 100.5), (8.7, 104.9), (0, 104.9)])), bevel=0.0007, line=0.2, grad=0.1, concave=False)
r.cut(pr_y(mm([(-2.1, 99.6), (2.1, 99.6), (2.6, 110), (-2.6, 110)]), -0.07, -0.02))
for x in (-5.9, 5.9):
    piece("slide", "brass", moved(box(x - 1.0, x + 1.0, -0.6, 0.5, -1.9, 1.9), (0, -0.0551, 0.1012), ((1, 0, 0), -16)), **TINY, grad=0)
form("slide", "gunmetal", mm([(138, 95), (141, 104), (148, 104), (160, 92)]), hw=0.0019, bevel=0.0005, line=0.15, grid=0, grad=0.1)
piece("slide", "brass", lathe_ax([(-0.001, 0.0013), (0.0007, 0.0013)], (0, 0.1402, 0.1015), (0, -1, 0.3), 12), **TINY, grad=0)

# ---------------------------------------------------------------- the barrel
piece("root", "steel", lathe_y([(0.060, 0.0088), (0.170, 0.0088)], z=BORE, sides=12), bevel=0, line=0, soft=32, grad=0.35, grid=0)
piece("root", "brass", lathe_y([(0.164, 0.0098), (0.1755, 0.0098), (0.1765, 0.0092), (0.1780, 0.0092)], z=BORE, sides=28), **TINY, soft=35)
c = piece("root", "steel", lathe_y([(0.1772, 0.0108), (0.1870, 0.0108)], z=BORE, sides=8, turn=pi / 8), bevel=0.0012, line=0.25, soft=30, grid=0.010, grad=0.3, concave=False)
c.cut(lathe_y([(0.160, 0.0058), (0.200, 0.0058)], z=BORE, sides=20))
piece("root", "dark", lathe_y([(0.1775, 0.0060), (0.1795, 0.0060)], z=BORE, sides=20), **TINY)
h = piece("root", "steel", pr_y(mm([(-5, 70), (12.3, 70), (12.3, 86.6), (7.6, 96.2), (-5, 96.2)]), 0.013, 0.061), bevel=0.0006, line=0, grad=0.1, concave=False)     # chamber hood
h.cut(box(-10, 20, 23.0, 24.0, 84, 100))
h.cut(box(3.5, 20, 15, 21, 92.4, 100))

# ---------------------------------------------------------------- the frame, and the chin with the ink
f = form("root", "polymer", mm([(-59, 61.2), (-74, 58), (-82, 52.5), (-80, 49.5), (-62, 46), (-44, 36), (-30, 30), (22, 30), (28, 35.5), (62, 35.5), (80, 42), (80, 61.2)]),
         front=mm(sym([(0, 25), (11.8, 25), (13.5, 42), (13.3, 61), (0, 61)])),
         top=mm(sym([(0, -84), (7.5, -84), (12.3, -66), (13.7, -50), (13.7, 90), (0, 90)])), bevel=0.0005, line=0.3, grad=0.3, grid=0.022, concave=False, clamp=False)
f.round_off(0.0013)
f.cut(box(-4.8, 4.8, -90, -52, 51.5, 70))
f.both(sx([(-32, 44.0), (50, 44.0), (49, 45.2), (-32.5, 45.2)], 12.9, 20))      # one drawn line, as on the repeater

INK = 43.5                                              # height of the glass
chin = form("root", "gunmetal", mm([(59, 61.2), (169.9, 61.2), (158.5, 33), (149, 23.5), (78, 23.5), (64, 32), (59, 40)]),
            front=mm(sym([(0, 20), (8.4, 23.5), (13.2, 31), (14.2, 43), (13.6, 61), (0, 61)])),
            top=mm(sym([(0, 50), (14.3, 50), (14.3, 148), (11.4, 176), (0, 176)])), bevel=0.0005, line=0.3, grad=0.34, grid=0.02, concave=False, clamp=False)
chin.round_off(0.0013)
chin.cut(pr_y([(max(min(0.0155 * cos(2 * pi * k / 32), 0.0125), -0.0125), INK / 1000 + 0.0155 * sin(2 * pi * k / 32)) for k in range(32)
               if abs(cos(2 * pi * k / 32)) < 0.9], 0.0735, 0.1535))                         # hollow, without breaking through the walls
chin.cut(sx([(74.5, 31), (140.5, 31), (149.5, 56), (83.5, 56)], -20, 20))
for y in (87, 103, 119):                                                                     # slots along the belly
    chin.cut(box(-4.0, 4.0, y, y + 9, 15, 33))
ink_tube("root", 0.0780, 0.1462, 0.0149, INK / 1000, cap=0.0140, cap_r=0.0133, sides=22)
for sgn in (1, -1):
    for y in (91, 113):                                 # two struts: three slanted panes, like the slots above them
        st = piece("root", "gunmetal", sx([(y, 27), (y + 5.5, 27), (y + 16.5, 57.5), (y + 11, 57.5)], 11, 17), bevel=0.0007, line=0, grid=0, grad=0.2, concave=False, clamp=False)
        st.meet(pr_y(mm([(10, 26), (12.2, 28), (16.4, 37), (16.4, 49), (13.9, 57.5), (10, 57.5)]), 0.08, 0.14))
        if sgn < 0:
            st.bm = mirrored(st.bm)
    for y0, y1 in ((74.5, 78.5), (136.5, 140.5)):      # brass lining at both ends of the window
        b = piece("root", "brass", sx([(y0, 31), (y1, 31), (y1 + 9, 56), (y0 + 9, 56)], 9, 16), bevel=0.0004, line=0, grid=0, grad=0.1, ao=0.6, concave=False, clamp=False)
        b.meet(pr_y(mm([(9, 30), (12.2, 31), (13.6, 41), (13.5, 50), (12.9, 57), (9, 57)]), 0.07, 0.16))
        if sgn < 0:
            b.bm = mirrored(b.bm)
    screw("root", (sgn * 0.0134, 0.1570, 0.0485), 0.0030, (sgn, 0.10, 0))
    screw("root", (sgn * 0.0141, 0.0665, 0.0430), 0.0030, (sgn, 0, 0), turn=0.2)

piece("root", "polymer", bar(mm([(70, 31, 6), (67, 22, 5), (61, 7, 5), (55, 1.5, 5.4), (46, -0.8, 5), (24, -1, 5), (6, 2, 8)]), 0.005, 0.0056),
      bevel=0.0012, line=0.25, grad=0.2, grid=0.02)


# ---------------------------------------------------------------- the grip
def ring(z, back, front, hw, n=22):
    out = []
    mid, half = (back + front) / 2, (front - back) / 2
    for k in range(n):
        a = 2 * pi * k / n
        cx, cy = cos(a), sin(a)
        e = 2 / 2.4
        x = math.copysign(abs(cx) ** e, cx) * hw * (1.0 - 0.10 * max(cy, 0))
        y = math.copysign(abs(cy) ** e, cy) * half
        out.append((x / 1000, (mid + y) / 1000, (z + 0.16 * y) / 1000))
    return out


RINGS = [(42, -46, 23, 12.0), (30, -41, 20, 13.2), (18, -38, 16.5, 14.2), (2, -39, 13, 15.0), (-16, -45, 8.5, 15.2), (-34, -51, 3, 15.2), (-52, -57, -2, 15.6)]
core = Piece("root", "polymer", planar(loft([ring(q[0], q[1], q[2], q[3] - 0.7) for q in RINGS])), bevel=0, line=0.3, grad=0.35, soft=46, grid=0.022, concave=False, clamp=False)
for g in grooves(mm([(-70, 6), (-37.0, 3), (-37.0, 5.0), (-70, 8.0)]), (-0.00150, -0.0054), 9, -0.02, 0.02):                  # ribs of the back strap
    core.cut(g)
panel = [(-30, 28.5), (10, 25), (6, 6), (-3, -26), (-7, -43), (-46, -36), (-41, -14), (-33, 8)]
for sgn in (1, -1):
    w = Piece("root", "grip", planar(loft([ring(q[0], q[1] - 1, q[2] + 1, q[3] + 1.9) for q in RINGS])), bevel=0, line=0, grad=0.3, soft=46, grid=0.02, concave=False, clamp=False)
    w.meet(sx(rounded(panel, 5, 3), 4, 30))
    w.round_off(0.0008)
    w.cut(*[sx([(y - 11, -35), (y - 8.4, -35), (y + 2.6, 8), (y, 8)], x, 30) for y, x in ((-24.5, 15.3), (-18.2, 15.9), (-10.2, 15.9), (-3.9, 15.3))])      # the slashes
    if sgn < 0:
        w.bm = mirrored(w.bm)
    piece("root", "brass", lathe_ax([(0.010, 0.0056), (0.0160, 0.0056), (0.0166, 0.0050)], (0, -0.0115, 0.0175), (sgn, 0, 0), 20), **TINY, soft=30)
    screw("root", (sgn * 0.0165, -0.0115, 0.0175), 0.0032, (sgn, 0, 0), kind="slot", turn=0.7)
Piece("root", "gunmetal", planar(loft([ring(-47, -57.0, -1, 16.2), ring(-54, -61.5, -1.6, 17.2), ring(-58, -63, -2.6, 17.2)])), bevel=0.0009, line=0.25, soft=46, grad=0.2, grid=0.02, clamp=False)

# ---------------------------------------------------------------- the magazine: a steel foot on a brass line
Piece("mag", "steel", planar(loft([ring(-59.9, -62.6, -3.2, 16.4), ring(-64, -64.5, -4.0, 16.4), ring(-67, -64, -7, 15.2)])), bevel=0.0009, line=0.25, soft=46, grad=0.2, grid=0.02, clamp=False)
piece("mag", "brass", planar(loft([ring(-57.6, -61.0, -4.4, 15.6), ring(-60.4, -61.4, -4.8, 15.6)])), **TINY, soft=34)
piece("mag", "gunmetal", sx([(-52, -59), (-14, -53), (6, 24), (-30, 24)], -9.5, 9.5), bevel=0.0012, line=0, grad=0.3, grid=0.02)

# ---------------------------------------------------------------- hammer, trigger, controls
hm = piece("hammer", "steel", sx([(-54, 58), (-51.5, 65), (-60, 75), (-70, 86), (-81, 96), (-93, 98.5), (-96.5, 94), (-88, 86), (-82, 75), (-74, 65), (-68, 57)], -3.7, 3.7),
           bevel=0.0007, line=0.25, grad=0.35, grid=0.02, concave=False, clamp=False)
hm.cut(sx([(-69, 73.5), (-74, 73), (-82, 84.5), (-85.5, 91), (-80.5, 91), (-74.5, 84.5)], -9, 9))
for g in grooves(mm([(-91.4, 101), (-90.9, 97.0), (-89.9, 97.0), (-89.4, 101)]), (0.0031, -0.0005), 3, -0.009, 0.009):
    hm.cut(g)

t = piece("trigger", "brass", bar(mm([(39, 40, 9), (41, 30, 7.5), (39.5, 22, 5.6), (41, 14, 4.2), (45, 8.5, 3.2)]), 0.005, 0.0040), bevel=0.0009, line=0.2, grad=0.3, grid=0.012, concave=False)
t.cut(lathe_x([(-0.01, 0.0017), (0.01, 0.0017)], 0.0402, 0.0285, 12))

for sgn in (1, -1):
    sf = piece("root", "steel", on(sgn, sx([(-60, 51), (-54, 47.5), (-46, 50), (-36, 56), (-38, 59.5), (-52, 57.5)], 11.5, 15.9)), bevel=0.0006, line=0.15, grid=0, grad=0.2, concave=False)     # safety
    sf.cut(*[on(sgn, g) for g in grooves(mm([(-46.8, 62), (-45.4, 48), (-44.4, 48), (-45.8, 62)]), (0.0026, 0.0), 3, 0.0151, 0.02)])
    screw("root", (sgn * 0.0159, -0.0540, 0.0525), 0.0023, (sgn, 0, 0), mat="brass")
    piece("root", "steel", lathe_ax([(0.010, 0.0031), (0.0143, 0.0031), (0.0148, 0.0026)], (0, 0.0545, 0.0500), (sgn, 0, 0), 16), **TINY, soft=30)       # take-down pin
sl = piece("root", "steel", sx([(8, 53), (12, 50.5), (44, 52), (46, 55), (44, 58), (22, 58.5), (14, 60), (7, 59)], -16.0, -12.4), bevel=0.0006, line=0.15, grid=0, grad=0.2, concave=False)      # slide catch, left
sl.cut(*grooves(mm([(9.6, 62), (10.4, 49), (11.4, 49), (10.6, 62)]), (0.0026, 0.0), 3, -0.02, -0.0152))
piece("root", "brass", lathe_ax([(0.011, 0.0042), (0.0160, 0.0042), (0.0166, 0.0036)], (0, 0.0190, 0.0385), (-1, 0, 0), 18), **TINY, soft=30)   # magazine catch

finish("sidearm")
pack("sidearm")
# "eye": from where its owner sees it in first person (EYE in weapon_view.gd), brought closer
studio("sidearm", middle=(0, 0.045, 0.018), length=0.31, views={**W.VIEWS, "eye": ((-0.80, -2.28, 0.74), 75), "nose": ((-0.9, 2.3, -0.15), 80)})

# The repeater: a short automatic. Its mark is the ink wheel, a glass drum caged by three swept spokes that hangs in
# a hooped arch of the receiver; behind it a raked grip and a skeleton stock, in front a wedge nose and a hand stop.
#   blender -b -P tools/weapon_repeater_build.py [-- --preview <folder> [--fast] [--only hero,left,fp]]
# Numbers below are millimetres: y forward, z up, the bore at z 106. Nose to pad: 620.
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


def rake(y, z0, z1, w, k):
    """A slanted slot: starts at y, w wide, leaning k forward for every mm up."""
    d = (z1 - z0) * k
    return [(y, z0), (y + w, z0), (y + w + d, z1), (y + d, z1)]


def disc(r, x0, x1, n=36):
    return lathe_x(mm([(x0, r), (x1, r)]), DY / 1000, DZ / 1000, n)


def arc(r, a0, a1, n):
    return [(DY + r * cos(radians(a0 + (a1 - a0) * k / n)), DZ + r * sin(radians(a0 + (a1 - a0) * k / n))) for k in range(n + 1)]


def both(bone, mat, pts, x0, x1, **kw):
    """The same plate on the right and on the left."""
    piece(bone, mat, sx(pts, x0, x1), **kw)
    piece(bone, mat, sx(pts, -x1, -x0), **kw)


def stud(bone, y, z, x, r, mat="steel", sides=(-1, 1), n=8):
    """A bolt head with a sunk middle on the right and / or left; no boolean, few triangles."""
    for s in sides:
        q = piece(bone, mat, lathe_ax(mm([(-1.5, r), (0.6, r), (1.2, r * 0.82), (1.2, r * 0.52), (0.2, r * 0.45)]),
                                      (s * x / 1000, y / 1000, z / 1000), (s, 0, 0), n), bevel=0, soft=30, grad=0.1, **SMALL)
        q.rub = lambda f: 0.25 < abs(f.normal.x) < 0.93


# ---------------------------------------------------------------- chamfers
# The bevel tool narrows EVERY chamfer of a piece to what its narrowest groove allows. So: big cuts, chamfer(), then the
# fine grooves. The outline is taken before the chamfer. Which faces count as worn edges is decided by their planes.
def _planes(bm):
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.normal_update()
    return [(f.normal.copy(), f.normal.dot(f.calc_center_median())) for f in bm.faces]


def _lies_in(f, planes):
    n, c = f.normal, f.calc_center_median()
    return any(n.dot(m) > 0.9976 and abs(m.dot(c) - d) < 0.00025 for m, d in planes)


def chamfer(p, width):
    """Chamfer p now, width in mm; what is cut afterwards stays crisp."""
    before = _planes(p.bm)
    p.shell = p.bm.copy()
    lim = radians(p.soft)
    es = [e for e in p.bm.edges if len(e.link_faces) == 2 and e.calc_face_angle(0.0) > lim]
    bmesh.ops.bevel(p.bm, geom=es, offset=width / 1000.0, offset_type='OFFSET', segments=1, profile=0.5, affect='EDGES',
                    clamp_overlap=True, material=-1, harden_normals=False)
    bmesh.ops.remove_doubles(p.bm, verts=p.bm.verts[:], dist=0.00002)
    p.bm.normal_update()
    p.cham = [(f.normal.copy(), f.normal.dot(f.calc_center_median())) for f in p.bm.faces if not _lies_in(f, before)]
    p.bevel = 0
    return p


_lib_prepare = W._prepare


def _prepare(p):
    cham, rub, shell = (getattr(p, k, None) for k in ("cham", "rub", "shell"))
    before = _planes(p.bm) if p.bevel > 0 else None
    bm, hull = _lib_prepare(p)
    lay = bm.faces.layers.int["bev"]
    for f in bm.faces:
        edge = bool(cham and _lies_in(f, cham)) or bool(before and not _lies_in(f, before)) or bool(rub and rub(f))
        f[lay] = 1 if edge else 0
    if shell is not None and hull is not None:
        hull.free()
        hull = shell
    return bm, hull


W._prepare = _prepare


def near(c, y, z, r):
    """1 at (y, z) mm in the side view, 0 from r mm on: where soot and hands have been."""
    return 1.0 - smooth(0.25 * r, r, math.hypot(c.y * 1000 - y, c.z * 1000 - z))


BORE = 106
DY, DZ, DR = 140, 32, 64                                # the drum: its axis, its radius
start([("bolt", (0, 0.040, 0.124), None), ("mag", (0, DY / 1000, DZ / 1000), None), ("trigger", (0, 0.048, 0.044), None),
       ("muzzle", (0, 0.402, BORE / 1000), None), ("eject", (0.028, 0.040, 0.124), None), ("support", (-0.014, 0.272, 0.022), None),
       ("sight", (0, -0.038, 0.176), None)], pal={"gunmetal": "#657085", "polymer": "#202128", "steel": "#a6afbe", "grip": "#6b402c"})
SMALL = dict(line=0, grid=0)

# ---------------------------------------------------------------- upper receiver
u = form("root", "gunmetal", mm([(-116, 88), (-88, 57), (222, 57), (236, 62), (236, 137), (206, 151), (-30, 151), (-92, 145), (-116, 129)]),
         front=mm(sym([(0, 50), (20, 50), (24.5, 60), (25.2, 96), (24.2, 130), (13.5, 151), (13.5, 160), (0, 160)])),
         top=mm(sym([(0, -118), (14.5, -118), (25.5, -88), (25.5, 205), (23.0, 236), (0, 236)])), bevel=0, line=0.3, grad=0.42, grid=0.05,
         paint=lambda c, n: 0.45 * near(c, 40, 124, 75) * (c.x > 0.012))
u.cut(disc(68, -40, 40, 44))                                                                 # the arch
u.cut(sx([(2, 110), (76, 110), (83, 117), (83, 137), (9, 137), (2, 130)], 15.5, 40))         # ejection port
u.cut(sx([(26, 118.5), (114, 118.5), (114, 128.5), (26, 128.5)], -40, -19.5))                # the slot of the charging handle
chamfer(u, 1.8)
for k in range(3):                                                                           # vents behind
    u.both(sx(rake(-88 + 13 * k, 108, 127, 6, 0.5), 21.0, 40))
u.both(sx(rake(-17, 50, 104, 1.5, 0.5), 23.6, 40))                                           # panel lines
u.both(sx([(10, 102.8), (78, 102.8), (78, 104.2), (10, 104.2)], 23.8, 40))
u.both(sx([(-3, 62), (54, 62), (61, 74), (71, 95), (13.5, 95)], 23.7, 40))                      # a sunk field for the drum release
u.both(sx([(212, 50), (213.5, 50), (213.5, 160), (212, 160)], 12.0, 40))
u.both(sx([(181, 117), (206, 117), (202, 129), (177, 129)], 22.8, 40))            # a shallow pocket in front
piece("root", "dark", sx([(2.5, 110.5), (82.5, 110.5), (82.5, 136), (2.5, 136)], 2, 15.8), bevel=0, **SMALL)

# right: the lip that throws the shells clear, the port's cover folded down; left: the track of the handle
piece("root", "gunmetal", pr_z(mm([(23, -18), (23, 1), (29.5, 1), (29.5, -3)]), 0.110, 0.1325), bevel=0.0007, wear=1.5, line=0.12, grid=0)
piece("root", "steel", sx([(6, 105), (77, 105), (80, 109.2), (3, 109.2)], 24.0, 26.8), bevel=0.0006, wear=1.3, **SMALL)
piece("root", "steel", sx([(21, 114.4), (119, 114.4), (116, 117.4), (24, 117.4)], -26.6, -24.0), bevel=0.0006, wear=1.3, **SMALL)
# the drum release, both sides: a paddle the trigger finger reaches
for s in (-1, 1):
    piece("root", "steel", bar(mm([(22, 83, 12), (38, 81, 8.5), (53, 74, 7.5), (63, 63, 10)]), 0.008, 0.0021, x=s * 0.0257), bevel=0.0007, wear=1.5, line=0.1, grid=0, grad=0.2)
stud("root", 23, 83, 27.8, 3.2, "brass")

# a steel strake let into each shoulder, and the cap that closes the back
SHOULDER = mm(sym([(0, 60), (26.4, 96), (25.4, 130.6), (14.4, 152.4), (0, 152.4)]))
k = form("root", "steel", mm([(-74, 133.5), (-64, 146), (150, 146), (176, 139.5), (166, 133.5)]), front=SHOULDER, bevel=0.0007, line=0.1, grid=0, grad=0.3)
k.cut(box(-14.5, 14.5, -200, 300, 100, 200))
k.both(sx(rake(-52, 130, 150, 2, 0.5), 10, 40))
k.both(sx(rake(132, 130, 150, 2, 0.5), 10, 40))
e = form("root", "steel", mm([(-121, 92), (-112, 84), (-104, 84), (-104, 133), (-113, 133), (-121, 127)]),
         front=mm(sym([(0, 80), (13, 80), (18.5, 90), (18.5, 126), (12, 135), (0, 135)])), bevel=0.0012, line=0.2, grid=0, grad=0.3)

# the hoop the drum hangs in, and a brass thread round it
hoop = arc(76, 12, 168, 16) + arc(67.5, 168, 12, 16)
h = piece("root", "steel", sx(hoop, -28.2, 28.2), bevel=0.0015, line=0.2, grid=0, grad=0.35, soft=40, wear=1.3)
piece("root", "dark", sx(arc(70, 13, 167, 16) + arc(59.5, 167, 13, 16), -17, 17), bevel=0, **SMALL)                # closes the gap over the drum
both("root", "brass", arc(79.5, 26, 154, 14) + arc(76.5, 154, 26, 14), 22, 26.4, bevel=0, soft=40, **SMALL)

piece("root", "polymer", sx([(62, 40), (75, 40), (76.5, 53), (62, 53)], -14, 14), bevel=0, **SMALL)       # no daylight behind the drum

# cheek plates behind, a stamped line in each
ck = [(-85, 68), (-27, 64), (-12, 96), (-38, 101), (-85, 101)]
for s in (-1, 1):
    p = piece("root", "polymer", sx(ck, 23.5, 27.4) if s > 0 else sx(ck, -27.4, -23.5), bevel=0, line=0.12, grid=0, grad=0.35, wear=0.6)
    chamfer(p, 1.1)
    q = [(-74, 76), (-38, 74), (-30, 92), (-42, 94), (-74, 94)]
    p.cut(sx(q, 26.8, 40) if s > 0 else sx(q, -40, -26.8))
stud("root", -79.5, 96, 27.2, 2.9)
stud("root", -29, 70, 27.2, 2.9)
stud("root", 223, 84, 24.2, 4.2, "brass")

# ---------------------------------------------------------------- lower receiver, trigger, guard
lo = form("root", "polymer", mm([(-98, 68), (-64, 35), (62, 35), (77, 50), (74, 68)]),
          front=mm(sym([(0, 30), (16.5, 30), (21.8, 40), (21.8, 70), (0, 70)])), bevel=0, line=0.25, grad=0.35, grid=0.06, wear=0.6)
chamfer(lo, 1.6)
lo.both(sx([(-42, 52.5), (64, 52.5), (64, 54), (-42, 54)], 20.6, 40))
both("root", "steel", [(y + 2, z) for y, z in [(-9 + 7 * cos(a * pi / 5), 46 + 7 * sin(a * pi / 5)) for a in range(10)]], 21.0, 24.2, bevel=0.0007, **SMALL)
both("root", "brass", [(-9, 50), (16, 48.3), (18, 45.6), (-9, 42)], 23.4, 26.0, bevel=0.0007, **SMALL)
g = piece("root", "polymer", bar(mm([(21, 41, 14), (25, 22, 7.5), (26.5, 6, 6.5), (34, -2, 6), (59, -0.5, 6), (69, 7, 6.5), (74, 24, 7), (76, 44, 11)]), 0.006, 0.0078),
          bevel=0.0016, line=0.2, grid=0, grad=0.2, wear=0.7)
piece("trigger", "brass", bar(mm([(46, 48, 11), (52, 36, 8.5), (51, 25, 6.5), (50, 17, 5.5), (53.5, 9, 4.5)]), 0.006, 0.0046), bevel=0.0012, line=0.1, grid=0, wear=1.5)

# ---------------------------------------------------------------- grip: a shaped body, side scales of leather
SEC = [  # z, front y, back y, half width: a hollow under the guard, two finger swells, a palm swell, a flared foot
    (48, 25, -64, 15.0), (17, 15.5, -49.5, 14.4), (3, 20, -48.5, 15.2), (-13, 14, -51.5, 15.8), (-30, 16, -55, 16.0),
    (-48, 9, -57.5, 15.6), (-74, 3.5, -63, 16.2), (-88, 2.5, -67, 17.2)]


def ring(z, f, b, w, d=0.0, n=14):
    """Cut through the grip: flat sides, a round back, a narrower front."""
    c, r = (f + b) / 2, (f - b) / 2 + d
    out = []
    for k in range(n):
        a = 2 * pi * (k + 0.5) / n
        x, y = sin(a), cos(a)
        e = 0.62
        xx = (abs(x) ** e) * (1 if x > 0 else -1) * (w + d) * (0.90 if y > 0.55 else 1.0)
        yy = (abs(y) ** 0.80) * (1 if y > 0 else -1) * r
        out.append((xx / 1000, (c + yy) / 1000, (z + 0.10 * (c + yy - c)) / 1000))
    return out


gr = piece("root", "polymer", loft([ring(*q) for q in SEC]), bevel=0, soft=62, line=0.28, grid=0, grad=0.42)
SC = [(20, 8, -42), (4, 11, -41), (-13, 6.5, -44), (-30, 8, -47.5), (-48, 2, -50), (-68, -3, -54)]
for s in (-1, 1):
    ol = [(y, z) for z, y, _ in SC] + [(y, z) for z, _, y in SC[::-1]]
    ol = rounded(ol, [4 if i in (0, 5, 6, 11) else 0 for i in range(12)], 2)
    sc = piece("root", "grip", sx(ol, 6, 30) if s > 0 else sx(ol, -30, -6), bevel=0, line=0, grid=0, soft=58, grad=0.40, wear=1.3,
               paint=lambda c, n: -0.25 * near(c, -18, -18, 42))
    sc.meet(loft([ring(z, f, b, w, 1.7) for z, f, b, w in SEC]))
    for k in range(4):                                  # grooves of even depth: each tool is hollowed by the grip's own shape
        q = rake(-93 + 22 * k, -80, 30, 2.6, 0.62)
        tool = sx(q, 6, 40) if s > 0 else sx(q, -40, -6)
        W._boolean(tool, [loft([ring(z, f, b, w, 0.8) for z, f, b, w in SEC])], 'DIFFERENCE')
        sc.cut(tool)
    stud("root", -22, 12, 16.2, 3.2, "brass", (s,))
piece("root", "steel", loft([ring(-85, 2.6, -66.5, 17.0, 0.9), ring(-91, 2.4, -67.8, 17.4, 1.2), ring(-95, 1.0, -67, 16.4, -0.3)]), bevel=0, soft=34, line=0.2, grid=0)

# ---------------------------------------------------------------- rail and sights
teeth, y = [(-64, 148), (-64, 154)], -60
while y < 188:
    teeth += [(y, 154), (y + 1.4, 158.5), (y + 10.6, 158.5), (y + 12, 154)]
    y += 18
teeth += [(198, 154), (203, 148)]
piece("root", "steel", sx(teeth, -10, 10), bevel=0.0009, line=0.12, grid=0, grad=0.55, wear=1.5)
# the line of sight is z 171. Behind: two low wings clamped round the rail, open between them, a brass bar in each
r = form("root", "gunmetal", mm([(-58, 152.5), (-14, 152.5), (-17, 159), (-37, 177), (-54, 177), (-56, 175)]),
         front=mm(sym([(0, 150), (13.5, 150), (13.5, 166), (10.5, 180), (0, 180)])), bevel=0, line=0.2, grid=0, grad=0.2, wear=1.2)
r.cut(pr_y(mm([(-5.2, 163), (5.2, 163), (6.2, 190), (-6.2, 190)]), -0.07, 0.01))
chamfer(r, 1.0)
r.both(sx([(-50, 156), (-25, 156), (-38, 168), (-50, 168)], 12.4, 30))
for s in (-8.8, 8.8):
    piece("root", "brass", box(s - 1.1, s + 1.1, -57.7, -55, 167, 172), bevel=0, grad=0, **SMALL)
# in front: a spine that carries the line of the rail over the nose, two wings, a brass blade
sp = form("root", "gunmetal", mm([(224, 132), (224, 146.5), (302, 143), (327, 131), (327, 124)]), hw=0.0098, bevel=0, line=0.18, grid=0, grad=0.2)
for k in range(2):
    sp.cut(sx(rake(245 + 17 * k, 141, 152, 7, 0.5), -20, 20))
chamfer(sp, 1.3)
for s in (-1, 1):
    w = [(277, 139), (306, 139), (302, 150), (294, 174), (286, 174), (280, 152)]
    piece("root", "gunmetal", sx(w, 6.2, 9.4) if s > 0 else sx(w, -9.4, -6.2), bevel=0.0009, line=0.15, grid=0, grad=0.2, wear=1.3)
piece("root", "brass", sx([(285, 139), (296, 139), (292.5, 171), (288.5, 171)], -1.4, 1.4), bevel=0, grad=0, **SMALL)

# ---------------------------------------------------------------- the nose: a wedge of polymer over the barrel
n = form("root", "polymer", mm([(232, 56), (252, 53), (318, 70), (343, 88), (343, 121), (322, 133), (232, 141)]),
         front=mm(sym([(0, 45), (16, 45), (24.5, 62), (25.6, 92), (24, 122), (13, 142), (13, 150), (0, 150)])),
         top=mm(sym([(0, 228), (26, 228), (26, 262), (19, 343), (0, 343)])), bevel=0, line=0.3, grad=0.40, grid=0.05, wear=0.7)
for k in range(3):
    n.both(sx(rake(250 + 20 * k, 88 + 1.5 * k, 116 - 1.5 * k, 10.5, 0.5), 15.0, 40))
chamfer(n, 2.0)
form("root", "steel", mm([(333, 85), (346.5, 89), (346.5, 120.5), (333, 125)]),            # a steel bezel closes the nose
     front=mm(sym([(0, 80), (11.5, 80), (20.8, 92), (20.8, 115), (11.5, 127), (0, 127)])), bevel=0.0012, line=0.15, grid=0, grad=0.3, wear=1.3)
piece("root", "steel", lathe_y(mm([(236, 13.5), (338, 13.5)]), 0, BORE / 1000, 16), bevel=0, soft=40, **SMALL)      # seen through the vents
piece("root", "steel", lathe_y(mm([(336, 12.2), (350, 12.2), (352, 10.6), (366, 10.6)]), 0, BORE / 1000, 16), bevel=0, soft=40, line=0.15, grid=0)
piece("root", "brass", lathe_y(mm([(344, 14.0), (345.5, 15.0), (350.5, 15.0), (352, 13.8)]), 0, BORE / 1000, 18), bevel=0, soft=30, **SMALL)
b = form("root", "steel", mm([(356, 90), (362, 87), (396, 87), (402, 92), (402, 120), (394, 125), (362, 125), (356, 122)]),
         front=mm(sym([(0, 86), (10, 86), (18, 95), (18, 117), (10, 126), (0, 126)])), bevel=0, line=0.25, grid=0, grad=0.35, wear=1.4,
         paint=lambda c, n: 0.50 * smooth(0.374, 0.404, c.y))
b.cut(lathe_y(mm([(364, 8.2), (420, 8.2)]), 0, BORE / 1000, 12))
for k in range(2):
    b.cut(sx(rake(366 + 13 * k, 97, 115, 6.5, 0.35), -40, 40))
chamfer(b, 1.5)
piece("root", "dark", lathe_y(mm([(363, 8.0), (365, 8.0)]), 0, BORE / 1000, 16), bevel=0, **SMALL)

# the hand stop
f = form("root", "polymer", mm([(237, 64), (314, 71), (306, 52), (293, 32), (285, 10), (282, -12), (274, -20), (253, -20), (245, -12), (243, 8), (246, 30)]),
         front=mm(sym([(0, -24), (10, -24), (13.6, -8), (14.4, 40), (17, 74), (0, 74)])), bevel=0, soft=22, line=0.25, grid=0, grad=0.42, wear=0.8)
chamfer(f, 2.6)
for k in range(4):
    f.both(sx(rake(250, -5 + 11 * k, -1 + 11 * k, 25 + 2.5 * k, 0.9), 12.7, 40))

# ---------------------------------------------------------------- stock: beam, brace, pad
s = form("root", "gunmetal", mm([(-104, 130), (-104, 95), (-140, 101), (-206, 101), (-206, 135), (-150, 135), (-128, 130)]),
         front=mm(sym([(0, 90), (9, 90), (13.2, 99), (13.2, 126), (8, 136), (0, 136)])), bevel=0, line=0.25, grid=0, grad=0.35)
chamfer(s, 1.7)
s.both(sx([(-192, 109), (-136, 109), (-143, 123), (-192, 123)], 10.6, 30))
piece("root", "steel", bar(mm([(-80, 66, 24), (-116, 71, 17), (-150, 52, 12), (-196, 27, 13), (-207, 25, 18)]), 0.013, 0.0085), bevel=0.0018, line=0.22, grid=0, grad=0.25)
hinge = piece("root", "steel", lathe_x(mm([(-12.5, 8.6), (-11.3, 9.8), (11.3, 9.8), (12.5, 8.6)]), -0.110, 0.077, 12), bevel=0, soft=34, line=0.15, grid=0, grad=0.3)
hinge.rub = lambda f: 0.25 < abs(f.normal.x) < 0.93        # the stock folds on this
pd = form("root", "polymer", mm(rounded([(-199, 143), (-214, 147), (-221, 132), (-217, 84), (-221, 18), (-211, 4), (-195, 12), (-199, 42), (-202, 92)], 4, 1)),
          front=mm(sym([(0, 0), (14, 0), (18, 14), (18, 134), (13, 150), (0, 150)])), bevel=0, soft=30, line=0.28, grid=0, grad=0.4, wear=0.6)
chamfer(pd, 2.4)
for k in range(5):
    pd.cut(box(-40, 40, -240, -215.2, 32 + 19 * k, 38 + 19 * k))

# ---------------------------------------------------------------- the ink wheel
rim, N = [], 12
for k in range(N):
    a = 360.0 * k / N
    rim += [(DY + r * cos(radians(a + d)), DZ + r * sin(radians(a + d))) for d, r in ((-10.5, DR), (10.5, DR), (12.2, DR - 4), (17.8, DR - 4))]
w = piece("mag", "polymer", sx(rim, -21, 21), bevel=0.0012, soft=20, line=0.28, grid=0, grad=0.35)
piece("mag", "gunmetal", sx([(DY - 30, DZ + 50), (DY + 24, DZ + 50), (DY + 20, DZ + 67), (DY - 26, DZ + 67)], -13, 13), bevel=0.001, **SMALL)
for s in (-1, 1):
    def lx(prof, sides=30):
        return lathe_x([(s * x / 1000, r / 1000) for x, r in prof], DY / 1000, DZ / 1000, sides)
    piece("mag", "glass", lx([(19, 50.5), (23.2, 48.8), (26.4, 42), (28.6, 32), (29.3, 19)]), bevel=0, soft=40, wear=0, grad=0, ao=0.75, **SMALL)
    seat = piece("mag", "steel", lx([(19, 58.5), (25.4, 58.5), (27.2, 56.5), (27.2, 53.0), (26.6, 51.5)]), bevel=0, soft=30, line=0.15, grid=0, grad=0.3)
    seat.cut(lx([(15, 50.6), (40, 50.6)]))
    seat.rub = lambda f: 0.25 < abs(f.normal.x) < 0.93
    piece("mag", "brass", lx([(20, 50.8), (25.6, 50.8)]), bevel=0, soft=30, **SMALL).cut(lx([(15, 48.9), (40, 48.9)]))
    for j in range(3):                                  # the cage: three swept spokes, broad at the hub
        pts = []
        for k in range(6):
            q = k / 5.0
            r, a = 16 + 40.0 * q, 120 * j + 30 + 42 * q
            pts.append((DY + r * cos(radians(a)), DZ + r * sin(radians(a)), (15.5, 11.5, 8.5, 7.0, 7.5, 10.5)[k]))
        sp = bar(mm(pts), 0.008, 0.0060, x=s * 0.0255)
        piece("mag", "gunmetal", sp, bevel=0.0014, soft=32, line=0.12, grid=0, grad=0.15, wear=1.3)
        a = radians(120 * j + 30 + 42 * 0.93)           # bolted down on the ring
        stud("mag", DY + 53.2 * cos(a), DZ + 53.2 * sin(a), 31.3, 2.2, "brass", (s,), 6)
    hub = piece("mag", "steel", lx([(24, 20), (32.0, 20), (34, 18), (34, 15), (33, 14), (33, 9)], 24), bevel=0, soft=30, line=0.15, grid=0, grad=0.3)
    hub.rub = lambda f: 0.25 < abs(f.normal.x) < 0.93
    for k in range(3):
        a = radians(120 * k + 90)
        hub.cut(lathe_x([(s * 0.0325, 0.0018), (s * 0.040, 0.0018)], (DY + 16.6 * cos(a)) / 1000, (DZ + 16.6 * sin(a)) / 1000, 6))
    nut = piece("mag", "brass", lx([(32, 11.5), (37.4, 11.5)], 6), bevel=0.0010, **SMALL)
    nut.cut(lx([(34, 5.4), (45, 5.4)], 8))

# ---------------------------------------------------------------- what moves on a shot
bo = piece("bolt", "steel", sx([(3, 112), (68, 112), (74, 118), (74, 135), (3, 135)], 8, 21.2), bevel=0.0005, line=0, grid=0, grad=0.2, wear=1.5)
for k in range(3):
    bo.cut(sx(rake(8 + 7.5 * k, 110, 138, 3.0, 0.3), 20.2, 40))
piece("bolt", "brass", sx([(48, 117), (64, 117), (67, 121), (67, 130), (48, 130)], 20.4, 22.2), bevel=0.0005, **SMALL)
piece("bolt", "steel", sx([(90, 120), (110, 120), (110, 127), (90, 127)], -32, -12), bevel=0.0008, **SMALL)
c = form("bolt", "brass", mm([(86, 117.5), (108, 117.5), (112, 123.5), (107, 129.5), (88, 129.5), (84, 124)]),
         top=mm([(-31, 84), (-43, 89), (-44.5, 101), (-39, 110), (-31, 112)]), bevel=0.0011, line=0.12, grid=0, grad=0.25, wear=1.6)
for k in range(3):
    c.cut(box(-50, -41.5, 91 + 4.5 * k, 93 + 4.5 * k, 110, 140))

for p in PIECES:
    if not p.bm.faces:
        print("EMPTY", p.mat, p.bone, PIECES.index(p))
finish("repeater")
pack("repeater")
if "--count" in sys.argv:
    for p in PIECES:
        if p.bm.is_valid:
            print("PIECE", p.mat, p.bone, PIECES.index(p), sum(len(f.verts) - 2 for f in p.bm.faces))
v = dict(W.VIEWS)
v["hero"] = ((-1.45, 1.55, 0.62), 72)
v["hero2"] = ((1.45, 1.35, 0.70), 72)
v["aim"] = ((0, -1.25, 0.211), 38)                       # along the sights
v["close"] = ((1.1, -0.9, 0.75), 110)
v["eye"] = ((-0.35, -0.72, 0.30), 24)
studio("repeater", middle=(0, 0.092, 0.040), length=0.62, views=v, res=(960, 540) if "--cpu" in sys.argv else (1600, 900))

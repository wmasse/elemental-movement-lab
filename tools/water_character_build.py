# Builds the WATER hero ("Sael, the Tide-Walker") and exports assets/characters/water/water.glb
#
#   blender.exe --background --python tools/water_character_build.py -- [--preview <folder>] [--noexport]
#
# Everything is generated from the numbers in this file: lofted, spline-interpolated
# surfaces (no primitive stacking), cloth sheets thickened with Solidify (navy lining on
# the inside), one armature with hand-authored vertex weights. The body bones are posed in
# code by Godot; every bone named c_<chain>_<i> belongs to a cloth chain (coat skirt, tabard,
# sleeve tails, obi sashes, hood streamers) that Godot simulates.
#
# Blender space: Z up, the character faces -Y, feet on z = 0, their LEFT is +X.

import bpy, bmesh, math, sys, os
from mathutils import Vector, Matrix

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
PREVIEW = argv[argv.index("--preview") + 1] if "--preview" in argv else ""
NOEXPORT = "--noexport" in argv
HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.normpath(os.path.join(HERE, "..", "assets", "characters", "water", "water.glb"))

pi = math.pi
sin, cos = math.sin, math.cos

# ------------------------------------------------------------------ palette (sRGB)
PAL = {
    "robe_cobalt":  (0.105, 0.300, 0.800),   # the coat: the big colour
    "hood_deep":    (0.060, 0.125, 0.400),   # hood + mantle: one step deeper
    "under_navy":   (0.050, 0.085, 0.240),   # trousers, obi, under-sleeves
    "lining_navy":  (0.040, 0.065, 0.190),   # inside of every cloth sheet
    "trim_foam":    (0.900, 0.960, 0.945),   # hems, piping, sashes
    "wrap_foam":    (0.780, 0.860, 0.880),   # leg wraps (a touch greyer so they sit back)
    "sash_tide":    (0.360, 0.660, 0.930),   # hood streamers, second blue
    "mask_pearl":   (0.970, 0.945, 0.900),
    "mask_line":    (0.060, 0.140, 0.450),
    "accent_coral": (0.985, 0.430, 0.360),
    "pearl":        (0.985, 0.930, 0.950),
    "skin":         (0.560, 0.365, 0.265),
    "face_shadow":  (0.030, 0.045, 0.120),
}


def lin(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


MATS = {}
for _n, _c in PAL.items():
    m = bpy.data.materials.new(_n)
    rgba = (lin(_c[0]), lin(_c[1]), lin(_c[2]), 1.0)
    m.diffuse_color = rgba
    try:
        m.use_nodes = True
    except Exception:
        pass
    b = m.node_tree.nodes.get("Principled BSDF") if m.node_tree else None
    if b:
        b.inputs["Base Color"].default_value = rgba
        b.inputs["Roughness"].default_value = 1.0
        b.inputs["Metallic"].default_value = 0.0
    m.use_backface_culling = True
    MATS[_n] = m


# ------------------------------------------------------------------ small maths
def smooth(a, b, x):
    if a == b:
        return 0.0 if x < a else 1.0
    t = max(0.0, min(1.0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


def lerp(a, b, t):
    return a + (b - a) * t


class Prof:
    """Catmull-Rom interpolation through keys [(s, v0, v1, ...)], non-uniform in s."""

    def __init__(self, keys):
        self.k = sorted(keys, key=lambda r: r[0])
        self.n = len(self.k[0]) - 1

    def __call__(self, s):
        k = self.k
        if s <= k[0][0]:
            return list(k[0][1:])
        if s >= k[-1][0]:
            return list(k[-1][1:])
        i = 0
        while k[i + 1][0] < s:
            i += 1
        s0, s1 = k[i][0], k[i + 1][0]
        t = (s - s0) / (s1 - s0)
        out = []
        for j in range(1, self.n + 1):
            p0, p1 = k[i][j], k[i + 1][j]
            m0 = (p1 - k[i - 1][j]) / (s1 - k[i - 1][0]) * (s1 - s0) if i > 0 else (p1 - p0)
            m1 = (k[i + 2][j] - p0) / (k[i + 2][0] - s0) * (s1 - s0) if i + 2 < len(k) else (p1 - p0)
            t2, t3 = t * t, t * t * t
            out.append((2 * t3 - 3 * t2 + 1) * p0 + (t3 - 2 * t2 + t) * m0 + (-2 * t3 + 3 * t2) * p1 + (t3 - t2) * m1)
        return out

    @property
    def s0(self):
        return self.k[0][0]

    @property
    def s1(self):
        return self.k[-1][0]


def sgnpow(x, e):
    return math.copysign(abs(x) ** e, x)


def ring_pt(th, rx, ryf, ryb, e=2.0):
    """Superellipse point; th=0 -> +X, th=pi/2 -> +Y (back), -pi/2 -> -Y (front)."""
    c, s = cos(th), sin(th)
    x = rx * sgnpow(c, 2.0 / e)
    y = (ryb if s > 0 else ryf) * sgnpow(s, 2.0 / e)
    return x, y


# ------------------------------------------------------------------ mesh collection
class Part:
    def __init__(self, name, slots, solid=None):
        self.name, self.slots, self.solid = name, slots, solid
        self.v, self.f, self.fm, self.w = [], [], [], []

    def vert(self, p, w):
        self.v.append(Vector(p))
        self.w.append(w)
        return len(self.v) - 1


PARTS = []


def new_part(name, slots, solid=None):
    """solid = (thickness, lining material name) thickens the sheet inward."""
    p = Part(name, slots, solid)
    PARTS.append(p)
    return p


def add_grid(part, fn, nu, nv, wfn, mat, wrap=False, cap0=False, cap1=False, flip=False, mirror=False):
    """fn(u, v) -> point for u, v in 0..1.  wfn(u, v, p) -> {bone: weight}.
    mat is a slot name or fn(u, v) -> slot name (called at face centres)."""
    sx = -1.0 if mirror else 1.0
    cols = nu if wrap else nu + 1
    idx = []
    for j in range(nv + 1):
        row = []
        v = j / nv
        for i in range(cols):
            u = i / nu
            p = Vector(fn(u, v))
            w = wfn(u, v, p)
            p.x *= sx
            row.append(part.vert(p, _mw(w, mirror)))
        idx.append(row)
    fl = flip != mirror

    def face(a, b, c, d, u, v):
        q = [a, b, c, d] if d is not None else [a, b, c]
        if fl:
            q.reverse()
        part.f.append(q)
        part.fm.append(mat(u, v) if callable(mat) else mat)

    for j in range(nv):
        for i in range(nu):
            i2 = (i + 1) % cols if wrap else i + 1
            face(idx[j][i], idx[j + 1][i], idx[j + 1][i2], idx[j][i2], (i + 0.5) / nu, (j + 0.5) / nv)
    for cap, j in ((cap0, 0), (cap1, nv)):
        if not cap:
            continue
        c = Vector((0, 0, 0))
        for i in idx[j]:
            c += part.v[i]
        c /= len(idx[j])
        cp = Vector(c)
        cp.x *= sx
        ci = part.vert(c, _mw(wfn(0.5, j / nv, cp), mirror))
        for i in range(nu if wrap else nu):
            i2 = (i + 1) % cols if wrap else i + 1
            if j == 0:
                face(idx[j][i], idx[j][i2], ci, None, (i + 0.5) / nu, 0.0)
            else:
                face(idx[j][i2], idx[j][i], ci, None, (i + 0.5) / nu, 1.0)


def _mw(w, mirror):
    if not mirror:
        return w
    out = {}
    for k, v in w.items():
        if k.endswith("_L"):
            k = k[:-2] + "_R"
        elif "L_" in k and k.startswith("c_"):
            k = k.replace("L_", "R_", 1)
        out[k] = v
    return out


def tube_fn(prof, xf=None, n_from_th=None):
    """prof keys: (s, cx, cy, cz, rx, ry_front, ry_back, exponent). u goes round, v along."""

    def fn(u, v):
        s = lerp(prof.s0, prof.s1, v)
        cx, cy, cz, rx, ryf, ryb, e = prof(s)
        x, y = ring_pt(2 * pi * u, max(rx, 1e-4), max(ryf, 1e-4), max(ryb, 1e-4), max(e, 1.2))
        p = Vector((cx + x, cy + y, cz))
        return xf(p) if xf else p

    return fn


def chain_w(prefix, n, s, root, soft=0.3):
    """Weights along a chain of n bones for position s in 0..n (bone i covers i..i+1)."""
    if s <= 0:
        return {root: 1.0}
    b = min(int(s), n - 1)
    f = s - b
    cur = "%s_%d" % (prefix, b)
    if f < soft:
        o = 0.5 * (1 - f / soft)
        prev = root if b == 0 else "%s_%d" % (prefix, b - 1)
        return {cur: 1 - o, prev: o}
    if f > 1 - soft and b < n - 1:
        o = 0.5 * (f - (1 - soft)) / soft
        return {cur: 1 - o, "%s_%d" % (prefix, b + 1): o}
    return {cur: 1.0}


def wmix(a, b, t):
    out = {}
    for k, v in a.items():
        out[k] = out.get(k, 0) + v * (1 - t)
    for k, v in b.items():
        out[k] = out.get(k, 0) + v * t
    return out


# ------------------------------------------------------------------ skeleton
BONES = []   # (name, head, tail, parent)
A_POSE = math.radians(20)
SHO = Vector((0.185, 0.0, 1.445))            # left shoulder joint
ARM_DIR = Vector((sin(A_POSE), 0, -cos(A_POSE)))
L_UP, L_FORE, L_HAND = 0.27, 0.25, 0.10
ELB = SHO + ARM_DIR * L_UP
WRI = ELB + ARM_DIR * L_FORE
HIP = Vector((0.088, 0.0, 0.93))
KNEE = Vector((0.092, -0.005, 0.50))
ANK = Vector((0.095, 0.01, 0.095))


def mx(v):
    return Vector((-v.x, v.y, v.z))


def bone(name, head, tail, parent):
    BONES.append((name, Vector(head), Vector(tail), parent))


bone("pelvis", (0, 0, 0.95), (0, 0, 1.08), None)
bone("torso", (0, 0, 1.08), (0, 0, 1.50), "pelvis")
bone("head", (0, 0.005, 1.545), (0, 0.005, 1.75), "torso")
for sfx, m in (("_L", lambda v: Vector(v)), ("_R", mx)):
    bone("upperarm" + sfx, m(SHO), m(ELB), "torso")
    bone("forearm" + sfx, m(ELB), m(WRI), "upperarm" + sfx)
    bone("hand" + sfx, m(WRI), m(WRI + ARM_DIR * L_HAND), "forearm" + sfx)
    bone("thigh" + sfx, m(HIP), m(KNEE), "pelvis")
    bone("shin" + sfx, m(KNEE), m(ANK), "thigh" + sfx)
    bone("foot" + sfx, m(ANK), m(ANK + Vector((0, -0.13, -0.07))), "shin" + sfx)


def chain(name, pts, parent):
    """Cloth chain: bones c_<name>_0.. plus a weightless c_<name>_end marking the tip."""
    for i in range(len(pts) - 1):
        bone("c_%s_%d" % (name, i), pts[i], pts[i + 1], parent if i == 0 else "c_%s_%d" % (name, i - 1))
    d = (pts[-1] - pts[-2]).normalized()
    bone("c_%s_end" % name, pts[-1], pts[-1] + d * 0.04, "c_%s_%d" % (name, len(pts) - 2))


# ------------------------------------------------------------------ BODY
def w_const(b):
    return lambda u, v, p: {b: 1.0}


def w_torso(u, v, p):
    return wmix({"pelvis": 1.0}, {"torso": 1.0}, smooth(1.07, 1.21, p.z))


# torso: (z, cx, cy, cz, rx, ry_front, ry_back, e)
TORSO = Prof([
    (0.86, 0, 0.005, 0.86, 0.080, 0.070, 0.080, 2.0),
    (0.92, 0, 0.005, 0.92, 0.140, 0.100, 0.115, 2.2),
    (0.99, 0, 0.005, 0.99, 0.150, 0.105, 0.118, 2.2),
    (1.09, 0, 0.000, 1.09, 0.122, 0.092, 0.098, 2.1),
    (1.21, 0, 0.000, 1.21, 0.142, 0.108, 0.102, 2.2),
    (1.33, 0, 0.000, 1.33, 0.166, 0.122, 0.108, 2.3),
    (1.42, 0, 0.004, 1.42, 0.172, 0.112, 0.104, 2.3),
    (1.485, 0, 0.008, 1.485, 0.135, 0.088, 0.090, 2.1),
    (1.53, 0, 0.012, 1.53, 0.058, 0.050, 0.054, 2.0),
    (1.60, 0, 0.012, 1.60, 0.048, 0.046, 0.050, 2.0),
])


def torso_surf(z, th, off=0.0):
    cx, cy, cz, rx, ryf, ryb, e = TORSO(z)
    x, y = ring_pt(th, rx + off, ryf + off, ryb + off, e)
    return Vector((cx + x, cy + y, cz))


body = new_part("body", ["robe_cobalt", "under_navy"])
add_grid(body, tube_fn(TORSO), 20, 22, w_torso,
         lambda u, v: "under_navy" if (v < 0.19 or v > 0.9) else "robe_cobalt", wrap=True, cap0=True, cap1=True)

# kimono overlap: one foam line from the left chest down to the right of the obi
trim = new_part("chest_trim", ["trim_foam"])


def strip_fn(path, width, lift):
    """Flat strip lying on a surface. path(v) -> (point, outward normal)."""

    def fn(u, v):
        p, n = path(v)
        p2, _ = path(min(1.0, v + 0.01))
        p1, _ = path(max(0.0, v - 0.01))
        t = (p2 - p1).normalized()
        side = n.cross(t).normalized()
        return p + side * (u - 0.5) * width(v) + n * lift

    return fn


def chest_path(v):
    z = lerp(1.40, 1.165, v)
    th = -pi / 2 + lerp(math.radians(40), math.radians(-34), v ** 0.9)
    p = torso_surf(z, th, 0.0)
    n = (torso_surf(z, th, 0.02) - p).normalized()
    return p, n


add_grid(trim, strip_fn(chest_path, lambda v: 0.020, 0.004), 2, 14, w_torso, "trim_foam")

# obi: wide navy sash band, coral cord, pearl clasp, bow knot at the back
obi = new_part("obi", ["under_navy", "accent_coral", "pearl", "trim_foam"])


def band_fn(z0, z1, off, bulge):
    def fn(u, v):
        z = lerp(z0, z1, v)
        o = off + bulge * sin(pi * v) ** 0.6 - (0.012 if v in (0.0, 1.0) else 0.0)
        return torso_surf(z, 2 * pi * u, o)

    return fn


add_grid(obi, band_fn(1.035, 1.175, 0.008, 0.012), 24, 6, w_torso, "under_navy", wrap=True)
add_grid(obi, band_fn(1.092, 1.118, 0.019, 0.007), 24, 2, w_torso, "accent_coral", wrap=True)


def ball_fn(c, r, sq=(1, 1, 1)):
    def fn(u, v):
        ph = pi * v
        th = 2 * pi * u
        return Vector((c[0] + r * sq[0] * sin(ph) * cos(th), c[1] + r * sq[1] * sin(ph) * sin(th), c[2] + r * sq[2] * cos(ph)))

    return fn


_cl = torso_surf(1.105, -pi / 2 + math.radians(-22), 0.03)
add_grid(obi, ball_fn(_cl, 0.021), 10, 6, w_torso, "pearl", wrap=True)
# bow: knot + two soft loops
KNOT = Vector((0.0, 0.128, 1.105))
add_grid(obi, ball_fn(KNOT, 0.034, (1.0, 0.75, 1.15)), 10, 6, w_const("pelvis"), "trim_foam", wrap=True)
for sgn in (1, -1):
    def loop_fn(u, v, sgn=sgn):
        # a flattened teardrop loop leaning out and up
        t = v
        r = 0.062 * sin(pi * t) ** 0.7 + 0.004
        c = KNOT + Vector((sgn * (0.02 + 0.14 * t), 0.012 + 0.03 * sin(pi * t), 0.045 * sin(pi * t) + 0.02 * t))
        th = 2 * pi * u
        return c + Vector((0, 0.026 * cos(th), r * sin(th)))

    add_grid(obi, loop_fn, 10, 8, w_const("pelvis"), "trim_foam", wrap=True, cap0=True, cap1=True, flip=(sgn > 0))

# ------------------------------------------------------------------ head, mask, hood
HEAD_C = Vector((0.0, 0.0, 1.672))
head = new_part("head", ["face_shadow", "mask_pearl", "mask_line", "accent_coral"])
add_grid(head, ball_fn(HEAD_C, 1.0, (0.094, 0.108, 0.118)), 16, 10, w_const("head"), "face_shadow", wrap=True)

MASK_AX, MASK_AZ, MASK_RY = 0.118, 0.20, 0.134


def mask_surf(x, z, off=0.0):
    q = 1.0 - (x / MASK_AX) ** 2 - ((z - HEAD_C.z) / MASK_AZ) ** 2
    y = -MASK_RY * math.sqrt(max(0.04, q))
    return Vector((x, y - off, z))


def mask_bound(t):
    # teardrop, point at the chin
    x = 0.110 * sin(t) * abs(sin(t / 2)) ** 1.25
    z = -0.108 * cos(t) + (0.0 if cos(t) < 0 else -0.012 * cos(t) ** 3)
    return x, z


def mask_fn(u, v):
    r = lerp(0.06, 1.0, v)
    x, z = mask_bound(2 * pi * u)
    p = mask_surf(x * r, HEAD_C.z + z * r)
    if v == 1.0:
        p.y += 0.006          # roll the rim back a little
    return p


mask = new_part("mask", ["mask_pearl", "mask_pearl"], solid=(0.012, "mask_pearl"))
add_grid(mask, mask_fn, 28, 7, w_const("head"), "mask_pearl", wrap=True, cap0=True, flip=False)


def line_path(v):
    x = lerp(-0.066, 0.066, v)
    z = HEAD_C.z + 0.026 + 0.0125 * sin(pi * x / 0.066) - 0.006 * (x / 0.066) ** 2
    p = mask_surf(x, z)
    n = (mask_surf(x, z, 0.01) - p)
    dx = mask_surf(x + 0.002, z) - mask_surf(x - 0.002, z)
    dz = mask_surf(x, z + 0.002) - mask_surf(x, z - 0.002)
    n = dx.cross(dz).normalized()
    if n.y > 0:
        n = -n
    return p, n


add_grid(head, strip_fn(line_path, lambda v: 0.003 + 0.011 * sin(pi * v) ** 0.55, 0.0035), 2, 26, w_const("head"), "mask_line", flip=False)
# the tide mark: one coral drop under the low end of the line
_tm = mask_surf(0.043, HEAD_C.z - 0.028, 0.002)
add_grid(head, ball_fn(_tm, 1.0, (0.0085, 0.004, 0.014)), 8, 5, w_const("head"), "accent_coral", wrap=True)

# hood: a loft running from the face opening back to a soft drooping point
# keys: (s, y, zc, rx, r_top, r_bottom, rake)   rake pushes the top of the ring forward
HOOD = Prof([
    (0.00, -0.126, 1.664, 0.104, 0.136, 0.142, 0.046),
    (0.10, -0.118, 1.666, 0.118, 0.148, 0.150, 0.036),
    (0.30, -0.060, 1.668, 0.134, 0.158, 0.158, 0.018),
    (0.55, 0.030, 1.666, 0.136, 0.156, 0.160, 0.000),
    (0.75, 0.105, 1.650, 0.116, 0.134, 0.150, 0.000),
    (0.90, 0.170, 1.612, 0.070, 0.080, 0.100, 0.000),
    (1.00, 0.228, 1.555, 0.012, 0.014, 0.016, 0.000),
])


def hood_fn(u, v):
    y, zc, rx, rt, rb, rake = HOOD(v)
    ph = 2 * pi * u
    s = sin(ph)
    # a gentle peak at the crown so the hood is not a ball
    peak = 1.0 + 0.10 * max(0.0, s) ** 6 * (1 - v)
    z = zc + (rt * peak if s > 0 else rb) * sgnpow(s, 0.9)
    x = rx * sgnpow(cos(ph), 0.95)
    return Vector((x, y - rake * s, z))


hood = new_part("hood", ["hood_deep", "trim_foam", "lining_navy", "lining_navy"], solid=(0.014, "lining_navy"))
add_grid(hood, hood_fn, 22, 14, w_const("head"), lambda u, v: "trim_foam" if v < 0.075 else "hood_deep", wrap=True, cap1=True, flip=False)

# mantle: a soft capelet from the neck over the shoulders, dipping to a point front and back
MAN_Z0 = 1.575


def mantle_edge(th):
    s = sin(th)                       # +1 back, -1 front
    side = abs(cos(th))
    z = 1.405 - 0.20 * max(0.0, s) ** 2.6 - 0.10 * max(0.0, -s) ** 5.0 + 0.012 * side
    x, y = ring_pt(th, 0.246, 0.150, 0.180, 2.3)
    return x, y, z


def mantle_fn(u, v):
    th = 2 * pi * u
    ex, ey, ez = mantle_edge(th)
    nx, ny = ring_pt(th, 0.064, 0.060, 0.066, 2.0)
    f = sin(v * pi / 2) ** 0.85                     # spreads fast, then drapes down
    g = v ** 1.7
    # three big soft folds front and back, growing toward the hem
    fold = 1.0 + 0.045 * v * v * cos(6 * th) * abs(sin(th))
    return Vector((lerp(nx, ex, f) * fold, 0.012 + lerp(ny, ey, f) * fold, lerp(MAN_Z0, ez, g)))


def w_mantle(u, v, p):
    w = {"torso": 1.0}
    side = smooth(0.13, 0.22, abs(p.x)) * smooth(0.25, 0.9, v) * 0.55
    if side > 0.01:
        w = wmix(w, {"upperarm_L" if p.x > 0 else "upperarm_R": 1.0}, side)
    return w


mantle = new_part("mantle", ["hood_deep", "trim_foam", "lining_navy", "lining_navy"], solid=(0.014, "lining_navy"))
add_grid(mantle, mantle_fn, 32, 10, w_mantle, lambda u, v: "trim_foam" if v > 0.9 else "hood_deep", wrap=True, flip=False)
# clasp at the throat
_cp = Vector((0.0, -0.075, 1.515))
add_grid(obi, ball_fn(_cp, 0.017, (1, 0.7, 1)), 10, 6, w_const("torso"), "pearl", wrap=True)

# ------------------------------------------------------------------ arms, hands, sleeves
RY_ARM = Matrix.Rotation(-A_POSE, 4, 'Y')


def arm_xf(p):
    """Arm-local (shoulder at the origin, arm along -Z) -> world, LEFT arm."""
    return SHO + (RY_ARM @ Vector(p))


def w_arm(u, v, p):
    d = (Vector(p) - SHO).dot(ARM_DIR)
    return wmix({"upperarm_L": 1.0}, {"forearm_L": 1.0}, smooth(L_UP - 0.045, L_UP + 0.045, d))


def w_hand(u, v, p):
    return {"hand_L": 1.0}


UPPER = Prof([
    (0.00, 0, 0, 0.045, 0.020, 0.020, 0.020, 2),
    (0.08, 0, 0, 0.010, 0.056, 0.056, 0.056, 2),
    (0.40, 0, 0, -0.100, 0.052, 0.053, 0.053, 2),
    (1.00, 0, 0, -0.275, 0.043, 0.044, 0.046, 2),
])
FORE = Prof([
    (0.00, 0, 0, -0.245, 0.040, 0.042, 0.044, 2),
    (0.25, 0, 0, -0.320, 0.041, 0.044, 0.043, 2),
    (0.80, 0, 0, -0.470, 0.027, 0.033, 0.031, 2),
    (1.00, 0, 0, -0.530, 0.022, 0.030, 0.029, 2),
])
# palm: thin in X (faces the thigh), wide in Y; thumb side is the front (-Y)
PALM = Prof([
    (0.00, 0, 0.000, -0.515, 0.021, 0.029, 0.028, 2.4),
    (0.35, 0, -0.002, -0.550, 0.019, 0.040, 0.036, 2.6),
    (0.80, 0, -0.002, -0.595, 0.016, 0.041, 0.038, 2.8),
    (1.00, 0, -0.002, -0.612, 0.010, 0.036, 0.034, 2.6),
])


def finger_fn(base, direction, length, r, curl):
    d = Vector(direction).normalized()
    side = Vector((1, 0, 0))
    fw = d.cross(side).normalized()

    def fn(u, v):
        t = v
        c = Vector(base) + d * length * t + side * (-curl * length * t * t)
        rr = r * (1.0 - 0.35 * t) * (1.0 if t < 0.93 else 0.55)
        th = 2 * pi * u
        return c + side * (rr * 0.85 * cos(th)) + fw * (rr * sin(th))

    return fn


def build_arm(mirror):
    arm = new_part("arm", ["under_navy", "skin", "accent_coral"])
    ax = lambda f: (lambda u, v: arm_xf(f(u, v)))
    add_grid(arm, ax(tube_fn(UPPER)), 12, 10, w_arm, "under_navy", wrap=True, cap0=True, cap1=True, mirror=mirror)
    add_grid(arm, ax(tube_fn(FORE)), 12, 10, w_arm, "skin", wrap=True, cap0=True, cap1=True, mirror=mirror)
    add_grid(arm, ax(tube_fn(PALM)), 14, 8, w_hand, "skin", wrap=True, cap0=True, cap1=True, mirror=mirror)
    # fingers (index .. little) and thumb
    for k, (y, ln, r) in enumerate(((-0.029, 0.070, 0.0105), (-0.010, 0.078, 0.0110), (0.010, 0.072, 0.0105), (0.028, 0.056, 0.0095))):
        add_grid(arm, ax(finger_fn((0.0, y, -0.604), (-0.10, y * 2.2, -1.0), ln, r, 0.28)), 7, 5, w_hand, "skin",
                 wrap=True, cap1=True, mirror=mirror)
    add_grid(arm, ax(finger_fn((0.0, -0.034, -0.548), (-0.25, -0.75, -0.8), 0.062, 0.0125, 0.15)), 7, 5, w_hand, "skin",
             wrap=True, cap1=True, mirror=mirror)

    # coral cord at the wrist
    def brace(u, v):
        th, ph = 2 * pi * u, 2 * pi * v
        R, r = 0.034, 0.0075
        return arm_xf(Vector(((R * 0.82 + r * cos(ph)) * cos(th), (R * 1.0 + r * cos(ph)) * sin(th), -0.505 + r * sin(ph))))

    add_grid(arm, brace, 14, 6, lambda u, v, p: {"forearm_L": 1.0}, "accent_coral", wrap=True, mirror=mirror)

    # bell sleeve: closed over the shoulder, flaring to a wide mouth that hides the hand;
    # the back lip is longer and carries the tail.
    # keys: (s, cx, cy, cz, rx, ryf, ryb, e)
    SL = Prof([
        (0.00, 0.000, 0.000, 0.062, 0.015, 0.015, 0.015, 2),
        (0.07, 0.004, 0.000, 0.040, 0.062, 0.060, 0.060, 2),
        (0.20, 0.004, 0.000, -0.040, 0.076, 0.078, 0.080, 2),
        (0.48, 0.000, 0.004, -0.250, 0.086, 0.096, 0.104, 2),
        (0.78, 0.000, 0.012, -0.470, 0.104, 0.124, 0.150, 2.1),
        (1.00, 0.000, 0.022, -0.620, 0.122, 0.146, 0.196, 2.1),
    ])

    def sleeve(u, v):
        p = tube_fn(SL)(u, v)
        th = 2 * pi * u
        # tilt the mouth: back lip hangs lower, front lip is cut higher
        p.z -= 0.075 * v ** 3 * sin(th)
        # soft folds running down the sleeve
        k = 1.0 + 0.05 * v * v * cos(5 * th + 0.6)
        p.x *= k
        p.y *= k
        return arm_xf(p)

    def w_sleeve(u, v, p):
        return w_arm(u, v, p)

    sl = new_part("sleeve", ["robe_cobalt", "trim_foam", "lining_navy", "lining_navy"], solid=(0.012, "lining_navy"))
    add_grid(sl, sleeve, 18, 12, w_sleeve, lambda u, v: "trim_foam" if v > 0.93 else "robe_cobalt", wrap=True, cap0=True,
             mirror=mirror)

    # tail: the back half of the mouth simply keeps going, narrowing to a rounded petal
    NT, LT = 4, 0.44
    TH0, TH1 = math.radians(8), math.radians(172)
    rim = lambda t: sleeve(lerp(TH0, TH1, t) / (2 * pi), 1.0)
    root = (rim(0.0) + rim(1.0) + 2 * rim(0.5)) / 4

    def tail(u, v):
        r = rim(u)
        k = (1.0 - v ** 1.7) ** 0.62 if v < 1 else 0.0
        k = max(k, 0.04)
        c = root + Vector((0, 0.012 * sin(pi * v), -LT * v))
        q = r - root
        return c + Vector((q.x * k, q.y * k * (1 - 0.5 * v), q.z * (1 - v) ** 2))

    def w_tail(u, v, p):
        return wmix({"forearm_L": 1.0}, chain_w("c_tailL", NT, v * NT, "forearm_L"), smooth(0.0, 0.10, v))

    tl = new_part("sleeve_tail", ["robe_cobalt", "trim_foam", "robe_cobalt", "trim_foam"], solid=(0.010, "robe_cobalt"))
    add_grid(tl, tail, 8, 14, w_tail, lambda u, v: "trim_foam" if v > 0.9 else "robe_cobalt", mirror=mirror, flip=False)
    pts = [root + Vector((0, 0, -LT * i / NT)) for i in range(NT + 1)]
    if mirror:
        chain("tailR", [mx(p) for p in pts], "forearm_R")
    else:
        chain("tailL", pts, "forearm_L")


build_arm(False)
build_arm(True)

# ------------------------------------------------------------------ legs and feet
def leg_axis_xf(a, b):
    """Local (0,0,-s) along a->b, local X stays X-ish."""
    d = (b - a).normalized()
    xa = Vector((1, 0, 0))
    ya = d.cross(xa).normalized() * -1.0
    xa = ya.cross(d).normalized() * -1.0
    L = (b - a).length

    def xf(p):
        return a + xa * p.x + ya * p.y + d * (-p.z)

    return xf, L


def build_leg(mirror):
    leg = new_part("leg", ["under_navy", "wrap_foam", "trim_foam"])
    xf_t, LT = leg_axis_xf(HIP, KNEE)
    xf_s, LS = leg_axis_xf(KNEE, ANK)
    # loose trousers, gathered into the wraps under the knee
    TH = Prof([
        (0.00, 0, 0, 0.050, 0.030, 0.030, 0.030, 2),
        (0.10, 0, 0, 0.000, 0.082, 0.084, 0.090, 2),
        (0.50, 0, 0, -0.220, 0.080, 0.084, 0.086, 2),
        (0.85, 0, 0, -0.400, 0.074, 0.080, 0.078, 2),
        (0.94, 0, 0, -0.470, 0.066, 0.070, 0.068, 2),
        (1.00, 0, 0, -0.515, 0.048, 0.050, 0.050, 2),
    ])

    def w_th(u, v, p):
        d = (Vector(p) - HIP).dot((KNEE - HIP).normalized())
        return wmix({"thigh_L": 1.0}, {"shin_L": 1.0}, smooth(LT - 0.05, LT + 0.05, d))

    add_grid(leg, lambda u, v: xf_t(tube_fn(TH)(u, v)), 12, 10, w_th, "under_navy", wrap=True, cap0=True, cap1=True, mirror=mirror)
    # wrapped shin: calf bulge behind, three raised wrap ridges
    def shin(u, v):
        z = lerp(-0.035, -LS - 0.01, v)
        t = v
        r = lerp(0.054, 0.036, t ** 0.8) + 0.004 * max(0.0, sin(t * pi * 5.0)) ** 2
        calf = 0.016 * sin(pi * min(1.0, t * 1.6)) ** 1.5
        x, y = ring_pt(2 * pi * u, r, r, r + calf, 2)
        return xf_s(Vector((x, y, z)))

    def w_sh(u, v, p):
        return {"shin_L": 1.0}

    add_grid(leg, shin, 12, 14, w_sh, lambda u, v: "trim_foam" if v < 0.07 else "wrap_foam", wrap=True, cap0=True, cap1=True, mirror=mirror)

    # soft wrapped foot: lofted heel -> toe, flat sole
    # keys: (s, y, rx, top, sole_drop, cx)
    FT = Prof([
        (0.00, 0.058, 0.010, 0.030, 0.012, 0.000),
        (0.10, 0.045, 0.034, 0.090, 0.085, 0.000),
        (0.30, 0.005, 0.041, 0.118, 0.095, 0.000),
        (0.50, -0.050, 0.046, 0.074, 0.095, 0.002),
        (0.78, -0.120, 0.047, 0.040, 0.095, 0.004),
        (0.94, -0.165, 0.036, 0.028, 0.090, 0.004),
        (1.00, -0.182, 0.010, 0.014, 0.080, 0.004),
    ])

    def foot(u, v):
        y, rx, top, drop, cx = FT(v)
        ph = 2 * pi * u
        s = sin(ph)
        x = rx * sgnpow(cos(ph), 0.8)
        if s > 0:
            z = top * s ** 0.9 - 0.0
            z = ANK.z - 0.095 + 0.018 + z * 1.0
        else:
            z = ANK.z - 0.095 + 0.018 + 0.018 * sgnpow(s, 0.45)
        return Vector((ANK.x + cx + x, ANK.y + y, max(0.0, z)))

    def w_ft(u, v, p):
        return wmix({"foot_L": 1.0}, {"shin_L": 1.0}, smooth(0.07, 0.13, p.z) * 0.8)

    add_grid(leg, foot, 12, 10, w_ft, lambda u, v: "under_navy" if v > 0.62 else "wrap_foam", wrap=True, cap0=True, cap1=True,
             mirror=mirror, flip=True)


build_leg(False)
build_leg(True)

# ------------------------------------------------------------------ coat skirt
SK_A = math.radians(152)        # the coat wraps from -152 .. +152 degrees measured from the back
SK_ZT = 1.055
N_SK, NB_SK = 8, 3
SK_VR = 0.13                    # v where the chains start (hip line); above this it is pelvis


def skirt_hem_z(a):
    t = abs(a) / SK_A
    return 0.115 + 0.10 * t ** 1.6 + 0.36 * t ** 5


def skirt_fn_av(a, v):
    zh = skirt_hem_z(a)
    z = lerp(SK_ZT, zh, v)
    f = v ** 0.8
    back = cos(a) > 0
    rx = lerp(0.136, 0.300, f)
    ry = lerp(0.104 if not back else 0.108, 0.215 if not back else 0.400, f if not back else v ** 1.15)
    # hips: stay clear of the pelvis
    hip = 0.020 * sin(pi * min(1.0, v / 0.35)) ** 2
    # five big soft folds, deepening toward the hem
    fold = 1.0 + 0.17 * v ** 1.25 * (abs(sin(2.5 * a + 0.35)) ** 0.75 - 0.62) + 0.015 * v ** 2 * cos(11.0 * a + 1.0)
    return Vector(((rx + hip) * sin(a) * fold, 0.004 + (ry + hip) * cos(a) * fold, z))


def skirt_fn(u, v):
    return skirt_fn_av(lerp(-SK_A, SK_A, u), v)


SK_ANG = [lerp(-SK_A, SK_A, (j + 0.5) / N_SK) for j in range(N_SK)]


def w_skirt(u, v, p):
    a = lerp(-SK_A, SK_A, u)
    x = (a - SK_ANG[0]) / (SK_ANG[1] - SK_ANG[0])
    j = max(0, min(N_SK - 2, int(math.floor(x))))
    t = max(0.0, min(1.0, x - j))
    s = (v - SK_VR) / (1.0 - SK_VR) * NB_SK
    wa = chain_w("c_skirt%d" % j, NB_SK, s, "pelvis", 0.35)
    wb = chain_w("c_skirt%d" % (j + 1), NB_SK, s, "pelvis", 0.35)
    return wmix(wa, wb, t)


def skirt_mat(u, v):
    if v > 0.962:
        return "trim_foam"
    if 0.885 < v < 0.923:
        return "trim_foam"
    return "robe_cobalt"


skirt = new_part("skirt", ["robe_cobalt", "trim_foam", "lining_navy", "lining_navy"], solid=(0.012, "lining_navy"))
add_grid(skirt, skirt_fn, 52, 18, w_skirt, skirt_mat, flip=True)
for j in range(N_SK):
    chain("skirt%d" % j, [skirt_fn_av(SK_ANG[j], lerp(SK_VR, 1.0, i / NB_SK)) for i in range(NB_SK + 1)], "pelvis")


# ------------------------------------------------------------------ ribbons: tabard, obi sashes, hood streamers
def ribbon(name, cname, root, direction, length, nb, width, parent, slots, matfn, across=Vector((1, 0, 0)), cup=0.012,
           thick=0.009, wave=0.0, nseg=None, tip=0.10, lining="lining_navy", back=False):
    d = Vector(direction).normalized()
    side = (across - d * across.dot(d)).normalized()
    nrm = side.cross(d).normalized()
    if nrm.y < 0:
        nrm = -nrm

    def fn(u, v):
        s = 2 * u - 1
        w = width(v) * (1.0 if v < 1 - tip else max(0.12, ((1 - v) / tip) ** 0.7))
        c = Vector(root) + d * (length * v) + nrm * (wave * sin(2.2 * pi * v) * v)
        return c + side * (s * w / 2) + nrm * (cup * (1 - s * s))

    def wfn(u, v, p):
        return chain_w("c_" + cname, nb, v * nb, parent, 0.3)

    part = new_part(name, slots + [lining] * len(slots), solid=(thick, lining))
    add_grid(part, fn, 4, nseg or nb * 4, wfn, matfn, flip=back)
    chain(cname, [Vector(root) + d * (length * i / nb) for i in range(nb + 1)], parent)


# front tabard: foam panel from under the obi, coral bead near its pointed end
ribbon("tabard", "tabard", (0.0, -0.118, 1.05), (0, -0.10, -1), 0.55, 3, lambda v: lerp(0.125, 0.105, v), "pelvis",
       ["trim_foam", "robe_cobalt"], lambda u, v: "robe_cobalt" if 0.70 < v < 0.80 else "trim_foam", cup=-0.012, tip=0.16, lining="wrap_foam")
_tb = Vector((0.0, -0.118, 1.05)) + Vector((0, -0.10, -1)).normalized() * 0.55 * 0.87 + Vector((0, -0.012, 0))
bead = new_part("tabard_bead", ["accent_coral"])
add_grid(bead, ball_fn(_tb, 0.016, (1, 0.6, 1.2)), 8, 5, lambda u, v, p: {"c_tabard_2": 1.0}, "accent_coral", wrap=True)

# obi sashes: two long foam tails from the bow, coral ends
for sgn, nm in ((1, "obiL"), (-1, "obiR")):
    ribbon("sash_" + nm, nm, (sgn * 0.022, 0.150, 1.085), (sgn * 0.085, 0.31, -1), 0.90 if sgn > 0 else 0.78, 6,
           lambda v: lerp(0.085, 0.125, v), "pelvis", ["trim_foam", "accent_coral"],
           lambda u, v: "accent_coral" if v > 0.90 else "trim_foam", across=Vector((1, 0, 0)), cup=0.010, wave=0.012, tip=0.03, lining="wrap_foam", back=True)

# hood streamers: two thin tide-blue ribbons from the tip of the hood, pearl-tipped
for sgn, nm in ((1, "hoodL"), (-1, "hoodR")):
    ribbon("streamer_" + nm, nm, (sgn * 0.012, 0.215, 1.560), (sgn * 0.05, 0.10, -1), 0.74 if sgn > 0 else 0.62, 6,
           lambda v: lerp(0.045, 0.072, v), "head", ["sash_tide", "pearl"],
           lambda u, v: "pearl" if v > 0.93 else "sash_tide", cup=0.006, thick=0.007, wave=0.008, tip=0.03, lining="sash_tide", back=True)

# ------------------------------------------------------------------ build Blender objects
for o in list(bpy.data.objects):
    bpy.data.objects.remove(o, do_unlink=True)
scene = bpy.context.scene
col = scene.collection

# armature
arm_data = bpy.data.armatures.new("WaterRig")
arm_obj = bpy.data.objects.new("WaterRig", arm_data)
col.objects.link(arm_obj)
bpy.context.view_layer.objects.active = arm_obj
arm_obj.select_set(True)
bpy.ops.object.mode_set(mode='EDIT')
eb = {}
for name, h, t, parent in BONES:
    b = arm_data.edit_bones.new(name)
    b.head, b.tail = h, t
    b.roll = 0.0
    if parent:
        b.parent = eb[parent]
        b.use_connect = False
    eb[name] = b
bpy.ops.object.mode_set(mode='OBJECT')
BONE_NAMES = set(n for n, _, _, _ in BONES)

objs = []
tri_total = 0
for part in PARTS:
    me = bpy.data.meshes.new(part.name)
    me.from_pydata([tuple(v) for v in part.v], [], part.f)
    for sname in part.slots:
        me.materials.append(MATS[sname])
    for poly, mname in zip(me.polygons, part.fm):
        poly.material_index = part.slots.index(mname)
        poly.use_smooth = True
    me.update()
    ob = bpy.data.objects.new(part.name, me)
    col.objects.link(ob)
    groups = {}
    for vi, w in enumerate(part.w):
        items = sorted(w.items(), key=lambda kv: -kv[1])[:4]
        tot = sum(x for _, x in items)
        assert tot > 0, part.name
        for bn, x in items:
            assert bn in BONE_NAMES, "%s: unknown bone %s" % (part.name, bn)
            if x / tot < 0.002:
                continue
            g = groups.get(bn)
            if g is None:
                g = groups[bn] = ob.vertex_groups.new(name=bn)
            g.add([vi], x / tot, 'REPLACE')
    if part.solid:
        md = ob.modifiers.new("solid", 'SOLIDIFY')
        md.thickness = part.solid[0]
        md.offset = -1.0
        md.material_offset = len(part.slots) // 2
        md.material_offset_rim = 0
        md.use_even_offset = False
        bpy.context.view_layer.objects.active = ob
        for o2 in bpy.context.selected_objects:
            o2.select_set(False)
        ob.select_set(True)
        bpy.ops.object.modifier_apply(modifier=md.name)
    objs.append(ob)

for o2 in bpy.context.selected_objects:
    o2.select_set(False)
for ob in objs:
    ob.select_set(True)
bpy.context.view_layer.objects.active = objs[0]
bpy.ops.object.join()
mesh_obj = bpy.context.view_layer.objects.active
mesh_obj.name = "WaterBody"
mesh_obj.data.name = "WaterBody"
me = mesh_obj.data
# weld the seams of wrapped grids, then crease anything sharper than 60 degrees
bm = bmesh.new()
bm.from_mesh(me)
bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.00005)
bm.to_mesh(me)
bm.free()
me.set_sharp_from_angle(angle=math.radians(62))
me.update()
# drop unused material slots
used = set(p.material_index for p in me.polygons)
tri_total = sum(len(p.vertices) - 2 for p in me.polygons)
md = mesh_obj.modifiers.new("Armature", 'ARMATURE')
md.object = arm_obj
mesh_obj.parent = arm_obj
# every vertex must be weighted
unw = sum(1 for v in me.vertices if len(v.groups) == 0)
print("WATER BUILD: %d verts, %d tris, %d bones, %d unweighted, %d materials" % (len(me.vertices), tri_total, len(BONES), unw, len(me.materials)))
assert unw == 0

if not NOEXPORT:
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=OUT, export_format='GLB', use_selection=False, export_apply=False,
                              export_skins=True, export_def_bones=False, export_animations=False, export_yup=True,
                              export_materials='EXPORT', export_influence_nb=4, export_all_influences=False)
    print("WATER EXPORT:", OUT)

# ------------------------------------------------------------------ previews
if PREVIEW:
    os.makedirs(PREVIEW, exist_ok=True)
    try:
        import gpu
        gpu.init()
    except Exception as e:
        print("gpu.init:", e)
    scene.render.engine = 'BLENDER_WORKBENCH'
    sh = scene.display.shading
    sh.light = 'STUDIO'
    sh.color_type = 'MATERIAL'
    sh.show_object_outline = True
    sh.object_outline_color = (0.03, 0.03, 0.08)
    sh.show_cavity = True
    sh.cavity_type = 'BOTH'
    sh.show_shadows = False
    scene.display.render_aa = '8'
    scene.view_settings.view_transform = 'Standard'
    scene.render.resolution_x, scene.render.resolution_y = 760, 1000
    scene.render.film_transparent = False
    world = bpy.data.worlds.new("w")
    scene.world = world
    world.color = (0.62, 0.70, 0.74)
    cam_d = bpy.data.cameras.new("cam")
    cam_d.type = 'ORTHO'
    cam_d.ortho_scale = 2.15
    cam = bpy.data.objects.new("cam", cam_d)
    col.objects.link(cam)
    scene.camera = cam
    views = {"front": 0, "three_quarter": 35, "side": 90, "back": 180, "back_quarter": 145}
    extra = [a for a in argv if a.startswith("--views=")]
    for vn, ang in views.items():
        a = math.radians(ang)
        tgt = Vector((0, 0, 0.94))
        pos = tgt + Vector((sin(a) * 6, -cos(a) * 6, 0.35))
        cam.location = pos
        cam.rotation_euler = (tgt - pos).to_track_quat('-Z', 'Y').to_euler()
        scene.render.filepath = os.path.join(PREVIEW, vn + ".png")
        bpy.ops.render.render(write_still=True)
    # close-up of the head
    cam_d.ortho_scale = 0.75
    for vn, ang in (("head_front", 15), ("head_side", 80)):
        a = math.radians(ang)
        tgt = Vector((0, 0, 1.58))
        pos = tgt + Vector((sin(a) * 6, -cos(a) * 6, 0.2))
        cam.location = pos
        cam.rotation_euler = (tgt - pos).to_track_quat('-Z', 'Y').to_euler()
        scene.render.filepath = os.path.join(PREVIEW, vn + ".png")
        bpy.ops.render.render(write_still=True)
    # contact sheet of the five turnaround views
    import numpy as np
    tiles = []
    for vn in views:
        im = bpy.data.images.load(os.path.join(PREVIEW, vn + ".png"))
        w, h = im.size
        a = np.array(im.pixels[:], dtype=np.float32).reshape(h, w, 4)[::2, ::2]
        tiles.append(a)
    sheet = np.concatenate(tiles, axis=1)
    out = bpy.data.images.new("sheet", sheet.shape[1], sheet.shape[0])
    out.pixels = sheet.ravel().tolist()
    out.filepath_raw = os.path.join(PREVIEW, "sheet.png")
    out.file_format = 'PNG'
    out.save()
    print("WATER PREVIEW:", PREVIEW)

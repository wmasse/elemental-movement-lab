# Builds the EARTH hero ("Odo Karst, the Keystone") as a segmented figure and exports
# assets/characters/earth/earth.glb.
#
#   blender.exe --background --python tools/earth_character_build.py -- [preview_dir]
#
# Blender space: Z up, the character faces +Y, right hand at +X, feet on z = 0.
# (glTF export turns that into Godot's -Z forward, +X right, +Y up.)
# Every body part is its own object with its origin at the joint, parented in a hierarchy,
# and is posed procedurally by scripts/characters/earth_character.gd.
import bpy, bmesh, math, os, sys
from math import sin, cos, pi, radians
from mathutils import Vector, Matrix

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.normpath(os.path.join(HERE, "..", "assets", "characters", "earth", "earth.glb"))
argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
PREVIEW_DIR = argv[0] if argv else None

# ------------------------------------------------------------------ palette (flat colours)
COLORS = {
    "stone_light": (0.74, 0.57, 0.43),
    "stone_dark": (0.46, 0.30, 0.26),
    "robe": (0.74, 0.33, 0.20),        # terracotta
    "robe_trim": (0.90, 0.66, 0.26),   # ochre
    "under": (0.93, 0.84, 0.66),       # cream under-shirt
    "cowl": (0.80, 0.52, 0.50),        # dusty rose
    "sash": (0.33, 0.60, 0.50),        # sage
    "teal": (0.20, 0.72, 0.66),
    "wrap": (0.90, 0.82, 0.68),
    "wrap_dark": (0.70, 0.58, 0.46),
    "skin": (0.56, 0.36, 0.26),
    "trousers": (0.43, 0.22, 0.17),
    "rope": (0.66, 0.47, 0.22),
    "dark": (0.12, 0.08, 0.08),
}


def reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


MATS = {}


def mat(name):
    if name in MATS:
        return MATS[name]
    m = bpy.data.materials.new(name)
    c = COLORS[name]
    m.diffuse_color = (c[0], c[1], c[2], 1.0)
    try:
        m.use_nodes = True
    except Exception:
        pass
    if m.node_tree:
        for n in m.node_tree.nodes:
            if n.type == "BSDF_PRINCIPLED":
                n.inputs["Base Color"].default_value = (c[0], c[1], c[2], 1.0)
                n.inputs["Roughness"].default_value = 1.0
                n.inputs["Metallic"].default_value = 0.0
    MATS[name] = m
    return m


# ------------------------------------------------------------------ geometry helpers
def lerp(a, b, t):
    return a + (b - a) * t


def interp(x, table):
    """Piecewise linear lookup. table = [(x0, y0), (x1, y1), ...], y may be tuples."""
    if x <= table[0][0]:
        return table[0][1]
    for (x0, y0), (x1, y1) in zip(table, table[1:]):
        if x <= x1:
            t = (x - x0) / (x1 - x0)
            if isinstance(y0, tuple):
                return tuple(lerp(a, b, t) for a, b in zip(y0, y1))
            return lerp(y0, y1, t)
    return table[-1][1]


def gauss(x, c, w):
    return math.exp(-((x - c) / w) ** 2)


def sgnpow(v, e):
    return math.copysign(abs(v) ** e, v)


def ring(c, rx, ry, n=16, p=2.4, axis="Z", front=1.0, back=1.0, start=0.0):
    """Superellipse ring around c. axis Z: in the XY plane. axis Y: in the XZ plane."""
    pts = []
    for i in range(n):
        a = start + 2 * pi * i / n
        u = rx * sgnpow(cos(a), 2 / p)
        v = ry * sgnpow(sin(a), 2 / p)
        v *= front if v > 0 else back
        if axis == "Z":
            pts.append(Vector((c[0] + u, c[1] + v, c[2])))
        elif axis == "Y":
            pts.append(Vector((c[0] + u, c[1], c[2] + v)))
        else:
            pts.append(Vector((c[0], c[1] + u, c[2] + v)))
    return pts


def loft(rings, cap_start=True, cap_end=True, closed=False):
    bm = bmesh.new()
    vr = [[bm.verts.new(p) for p in r] for r in rings]
    n = len(rings[0])
    pairs = list(zip(vr, vr[1:]))
    if closed:
        pairs.append((vr[-1], vr[0]))
    for a, b in pairs:
        for i in range(n):
            j = (i + 1) % n
            bm.faces.new((a[i], a[j], b[j], b[i]))
    if not closed:
        for cap, r in ((cap_start, vr[0]), (cap_end, vr[-1])):
            if cap:
                c = sum((v.co for v in r), Vector()) / n
                cv = bm.verts.new(c)
                for i in range(n):
                    bm.faces.new((r[i], r[(i + 1) % n], cv))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return bm


def zloft(cx, cy, rows, n=10, p=2.4, **kw):
    """rows = [(z, rx, ry[, dy])]"""
    rings = []
    for r in rows:
        dy = r[3] if len(r) > 3 else 0.0
        rings.append(ring((cx, cy + dy, r[0]), r[1], r[2], n=n, p=p, **kw))
    return loft(rings)


def modified(bm, setup):
    """Run modifiers (set up by `setup(obj)`) over a bmesh and return the result."""
    me = bpy.data.meshes.new("tmp")
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new("tmp", me)
    bpy.context.scene.collection.objects.link(ob)
    setup(ob)
    dg = bpy.context.evaluated_depsgraph_get()
    me2 = bpy.data.meshes.new_from_object(ob.evaluated_get(dg))
    out = bmesh.new()
    out.from_mesh(me2)
    bpy.data.objects.remove(ob)
    bpy.data.meshes.remove(me)
    bpy.data.meshes.remove(me2)
    return out


def subsurf(bm, levels=1):
    def setup(ob):
        m = ob.modifiers.new("s", "SUBSURF")
        m.levels = levels
        m.render_levels = levels
    return modified(bm, setup)


def bevel(bm, width=0.006, segments=1):
    def setup(ob):
        m = ob.modifiers.new("b", "BEVEL")
        m.width = width
        m.segments = segments
        m.limit_method = "ANGLE"
        m.angle_limit = radians(25)
    return modified(bm, setup)


def smooth_path(pts, sub=4, closed=False):
    pts = [Vector(p) for p in pts]
    n = len(pts)
    out = []
    segs = n if closed else n - 1
    for i in range(segs):
        if closed:
            p0, p1, p2, p3 = pts[(i - 1) % n], pts[i], pts[(i + 1) % n], pts[(i + 2) % n]
        else:
            p0, p1, p2, p3 = pts[max(i - 1, 0)], pts[i], pts[i + 1], pts[min(i + 2, n - 1)]
        for k in range(sub):
            t = k / sub
            t2, t3 = t * t, t * t * t
            out.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2
                              + (-p0 + 3 * p1 - 3 * p2 + p3) * t3))
    if not closed:
        out.append(pts[-1])
    return out


def _tangents(path, closed):
    n = len(path)
    ts = []
    for i in range(n):
        if closed:
            t = path[(i + 1) % n] - path[(i - 1) % n]
        else:
            t = path[min(i + 1, n - 1)] - path[max(i - 1, 0)]
        ts.append(t.normalized())
    return ts


def tube(pts, radius, n=8, sub=4, closed=False):
    """Round tube along a path. radius may be a function of t (0..1)."""
    path = smooth_path(pts, sub, closed) if sub > 1 else [Vector(p) for p in pts]
    ts = _tangents(path, closed)
    ref = Vector((0, 0, 1)) if abs(ts[0].z) < 0.9 else Vector((1, 0, 0))
    nrm = (ref - ts[0] * ref.dot(ts[0])).normalized()
    rings = []
    for i, (p, t) in enumerate(zip(path, ts)):
        nrm = (nrm - t * nrm.dot(t)).normalized()
        b = t.cross(nrm)
        r = radius(i / max(1, len(path) - 1)) if callable(radius) else radius
        rings.append([p + (nrm * cos(2 * pi * k / n) + b * sin(2 * pi * k / n)) * r for k in range(n)])
    return loft(rings, closed=closed)


def ribbon(pts, width, thick, out_fn, sub=4, embed=0.008, width_fn=None):
    """Flat band along a path. out_fn(p) gives the outward direction at p."""
    path = smooth_path(pts, sub) if sub > 1 else [Vector(p) for p in pts]
    ts = _tangents(path, False)
    rings = []
    for i, (p, t) in enumerate(zip(path, ts)):
        o = Vector(out_fn(p))
        o = (o - t * o.dot(t)).normalized()
        s = t.cross(o).normalized()
        w = width * (width_fn(i / max(1, len(path) - 1)) if width_fn else 1.0) * 0.5
        rings.append([p - s * w - o * embed, p + s * w - o * embed, p + s * w + o * thick, p - s * w + o * thick])
    return loft(rings)


def radial(cx=0.0, cy=0.0):
    def f(p):
        v = Vector((p.x - cx, p.y - cy, 0))
        return v.normalized() if v.length > 1e-6 else Vector((0, 1, 0))
    return f


def sheet(fn, us, vs, thick):
    """Closed thick sheet. fn(u, v, off) -> point; off < 0 is the back side."""
    bm = bmesh.new()
    front = [[bm.verts.new(fn(u, v, 0.0)) for u in us] for v in vs]
    back = [[bm.verts.new(fn(u, v, -thick)) for u in us] for v in vs]
    nu, nv = len(us), len(vs)
    for j in range(nv - 1):
        for i in range(nu - 1):
            bm.faces.new((front[j][i], front[j][i + 1], front[j + 1][i + 1], front[j + 1][i]))
            bm.faces.new((back[j][i], back[j + 1][i], back[j + 1][i + 1], back[j][i + 1]))
    for i in range(nu - 1):
        bm.faces.new((front[0][i], back[0][i], back[0][i + 1], front[0][i + 1]))
        bm.faces.new((front[-1][i], front[-1][i + 1], back[-1][i + 1], back[-1][i]))
    for j in range(nv - 1):
        bm.faces.new((front[j][0], front[j + 1][0], back[j + 1][0], back[j][0]))
        bm.faces.new((front[j][-1], back[j][-1], back[j + 1][-1], front[j + 1][-1]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return bm


def prism(outline_front, outline_back):
    """Closed solid between two matching outlines."""
    return loft([outline_back, outline_front])


def hexprism(r0, r1, h, start=0.0):
    """Hexagonal frustum along +Z from z=0 (radius r0) to z=h (radius r1), at the origin."""
    return loft([ring((0, 0, 0), r0, r0, n=6, p=2, start=start), ring((0, 0, h), r1, r1, n=6, p=2, start=start)])


def place(bm, loc, rot_axis=None, angle=0.0):
    m = Matrix.Translation(Vector(loc))
    if rot_axis:
        m = m @ Matrix.Rotation(angle, 4, rot_axis)
    bm.transform(m)
    return bm


def scaled(bm, center, f):
    c = Vector(center)
    f = Vector(f) if not isinstance(f, (int, float)) else Vector((f, f, f))
    bm.transform(Matrix.Translation(c) @ Matrix.Diagonal((f.x, f.y, f.z, 1.0)) @ Matrix.Translation(-c))
    return bm


def linspace(a, b, n):
    return [lerp(a, b, i / (n - 1)) for i in range(n)]


# ------------------------------------------------------------------ parts
PARTS = {}
TRIS = 0


class Part:
    def __init__(self, name, origin, parent=None):
        self.name = name
        self.origin = Vector(origin)
        self.parent = parent
        self.pieces = []
        self.obj = None
        self.scale = None   # (center, factor) applied to the finished mesh
        PARTS[name] = self

    def add(self, bm, material, smooth=True):
        self.pieces.append((bm, material, smooth))
        return self

    def finish(self):
        global TRIS
        final = bmesh.new()
        names = []
        for bm, material, smooth in self.pieces:
            me = bpy.data.meshes.new("piece")
            bm.to_mesh(me)
            bm.free()
            before = len(final.faces)
            final.from_mesh(me)
            bpy.data.meshes.remove(me)
            final.faces.ensure_lookup_table()
            for f in final.faces[before:]:
                mname = material(f.calc_center_median()) if callable(material) else material
                if mname not in names:
                    names.append(mname)
                f.material_index = names.index(mname)
                f.smooth = smooth
        if self.scale:
            scaled(final, self.scale[0], self.scale[1])
        bmesh.ops.translate(final, verts=final.verts[:], vec=-self.origin)
        bmesh.ops.triangulate(final, faces=final.faces[:])
        TRIS += len(final.faces)
        print('PART', self.name, len(final.faces))
        mesh = bpy.data.meshes.new(self.name)
        final.to_mesh(mesh)
        final.free()
        for nme in names:
            mesh.materials.append(mat(nme))
        ob = bpy.data.objects.new(self.name, mesh)
        bpy.context.scene.collection.objects.link(ob)
        if self.parent:
            ob.parent = self.parent.obj
            ob.location = self.origin - self.parent.origin
        else:
            ob.location = self.origin
        self.obj = ob
        return self


# ------------------------------------------------------------------ dimensions
HIP_Z = 0.86
KNEE_Z = 0.47
ANKLE_Z = 0.08
LEG_X = 0.105
SHO_X = 0.285
SHO_Z = 1.365
ELB_Z = 1.085
WRI_Z = 0.80

TORSO_ROWS = [  # z, rx, ry, dy
    (0.93, 0.150, 0.110, 0.0),
    (0.97, 0.200, 0.150, 0.0),
    (1.05, 0.210, 0.160, 0.0),
    (1.15, 0.245, 0.180, 0.005),
    (1.25, 0.285, 0.200, 0.012),
    (1.33, 0.300, 0.195, 0.010),
    (1.385, 0.280, 0.165, 0.0),
    (1.43, 0.160, 0.120, -0.005),
    (1.47, 0.070, 0.070, -0.005),
]
TORSO_P = 2.7


def torso_front_y(x, z):
    r = interp(z, [(row[0], (row[1], row[2], row[3])) for row in TORSO_ROWS])
    rx, ry, dy = r
    k = min(0.999, abs(x) / rx)
    return dy + ry * (1 - k ** TORSO_P) ** (1 / TORSO_P)


def build():
    root = Part("Earth", (0, 0, 0))
    # tiny hidden marker so the root is a real mesh node with a stable name
    root.add(hexprism(0.01, 0.01, 0.01), "trousers").finish()
    place_root = root

    # ============================================================ PELVIS
    pelvis = Part("Pelvis", (0, 0, 0.93), place_root)
    pelvis.add(subsurf(zloft(0, 0, [(1.00, 0.20, 0.15), (0.92, 0.215, 0.165), (0.84, 0.205, 0.16),
                                    (0.78, 0.14, 0.12)], p=2.6)), "trousers")
    # wide sash, wrapped twice with rope, knotted at the front right
    pelvis.add(subsurf(zloft(0, 0, [(0.945, 0.20, 0.15), (0.955, 0.245, 0.19), (1.0, 0.255, 0.20),
                                    (1.045, 0.245, 0.19), (1.055, 0.20, 0.15)], p=2.6)), "sash")
    for z in (0.982, 1.018):
        pts = [(0.262 * cos(a), 0.207 * sin(a), z) for a in linspace(0, 2 * pi, 17)[:-1]]
        pelvis.add(tube(pts, 0.013, n=5, sub=1, closed=True), "rope")
    knot = (0.085, 0.205, 1.0)
    pelvis.add(subsurf(zloft(knot[0], knot[1], [(0.955, 0.02, 0.015), (0.975, 0.05, 0.035), (1.0, 0.06, 0.042),
                                                (1.025, 0.05, 0.035), (1.045, 0.02, 0.015)], n=8)), "sash")
    pelvis.finish()

    # ============================================================ TORSO
    torso = Part("Torso", (0, 0, 1.0), pelvis)

    torso.add(subsurf(zloft(0, 0, TORSO_ROWS, p=TORSO_P)), "robe")

    # cream under-shirt showing in the V of the wrap robe
    def under_fn(u, v, off):
        z = lerp(1.165, 1.45, v)
        x = u * (z - 1.13) * 0.40
        return Vector((x, torso_front_y(x, z) + 0.001 + off, z))
    torso.add(sheet(under_fn, linspace(-1, 1, 7), linspace(0, 1, 6), 0.02), "under")
    # crossed lapels, broad ochre bands, left over right
    for s in (1, -1):
        pts = []
        for t in linspace(0, 1, 7):
            z = lerp(1.45, 1.05, t)
            x = s * lerp(0.135, -0.085 if s < 0 else -0.06, t)
            pts.append((x, torso_front_y(x, z) + (0.003 if s > 0 else 0.011), z))
        torso.add(ribbon(pts, 0.062, 0.010, radial(), sub=3, embed=0.022), "robe_trim")
    # neck
    torso.add(zloft(0, -0.005, [(1.40, 0.062, 0.062), (1.50, 0.058, 0.058)], n=10, p=2), "skin")
    # heavy rolled cowl around the neck, two coils
    for (rx, ry, z0, dip, r) in ((0.185, 0.150, 1.405, 0.040, 0.050), (0.135, 0.118, 1.455, 0.030, 0.050)):
        pts = []
        for a in linspace(0, 2 * pi, 15)[:-1]:
            pts.append((rx * cos(a), -0.01 + ry * sin(a), z0 - dip * sin(a)))
        torso.add(tube(pts, r, n=7, sub=1, closed=True), "cowl")
    torso.finish()

    # scarf tails down the back
    tails = Part("ScarfTails", (0, -0.15, 1.42), torso)
    for cx, zend, w in ((0.125, 1.02, 0.075), (0.045, 0.93, 0.065)):
        pts = [(cx * 0.6, -0.13, 1.44), (cx * 0.8, -0.215, 1.36), (cx, -0.245, 1.24),
               (cx + 0.01, -0.238, 1.10), (cx + 0.015, -0.245, zend)]
        tails.add(ribbon(pts, w, 0.012, lambda p: (0, -1, 0.0), sub=3, embed=0.006,
                         width_fn=lambda t: 0.8 + 0.45 * t), "cowl")
    tails.finish()

    # ============================================================ HEAD
    head = Part("Head", (0, 0, 1.47), torso)
    # hood
    head.add(subsurf(zloft(0, -0.012, [(1.47, 0.080, 0.085), (1.52, 0.118, 0.124), (1.60, 0.134, 0.144, -0.004),
                                       (1.69, 0.134, 0.146, -0.008), (1.76, 0.112, 0.130, -0.016),
                                       (1.805, 0.060, 0.080, -0.03)], p=2.5)), "cowl")

    # ---- carved stone mask: long, square-jawed, heavy-browed, eyes nearly closed
    MZ0, MH, MR, MY = 1.452, 0.305, 0.128, 0.034

    def mask_hw(v):
        return interp(v, [(0.0, 0.094), (0.14, 0.110), (0.5, 0.122), (0.8, 0.130), (1.0, 0.124)])

    def mask_pt(u, v, off=0.0):
        hw = mask_hw(v)
        ang = u * hw / MR
        au = abs(u)
        bump = 0.0
        vb = v + 0.035 * au * au                                              # brow sags at the outer ends
        bump += 0.030 * gauss(vb, 0.715, 0.045) * (1.0 - 0.2 * au)           # heavy brow
        bump += 0.010 * (1 if v > 0.74 else 0) * min(1.0, (v - 0.74) / 0.05)  # forehead slab
        bump -= 0.008 * gauss(v, 0.61, 0.05) * gauss(au, 0.48, 0.3)          # eye hollows
        if au < 0.24 and 0.30 < v < 0.72:                                      # long nose
            prof = interp(v, [(0.30, 0.0), (0.36, 1.0), (0.44, 0.9), (0.72, 0.35)])
            bump += 0.046 * (1 - au / 0.24) ** 0.8 * prof
        bump += 0.010 * gauss(v, 0.225, 0.03) * max(0.0, 1 - au / 0.6)       # lips
        bump += 0.012 * gauss(v, 0.06, 0.08) * max(0.0, 1 - au / 0.8)         # chin
        bump += 0.007 * gauss(v, 0.42, 0.10) * gauss(au, 0.66, 0.2)          # cheekbones
        d = Vector((sin(ang), cos(ang), 0))
        return Vector((MR * sin(ang), MY + MR * cos(ang), MZ0 + v * MH)) + d * (bump + off)

    us = [-1, -0.82, -0.6, -0.4, -0.24, -0.1, 0, 0.1, 0.24, 0.4, 0.6, 0.82, 1]
    vs = [0, 0.07, 0.14, 0.19, 0.24, 0.30, 0.36, 0.44, 0.53, 0.60, 0.66, 0.715, 0.76, 0.80, 0.9, 1.0]
    head.add(sheet(mask_pt, us, vs, 0.024), "stone_light", smooth=True)

    def decal(uvs, material, off=0.0035, depth=0.006):
        front = [mask_pt(u, v, off) for u, v in uvs]
        back = [mask_pt(u, v, -depth) for u, v in uvs]
        head.add(prism(front, back), material, smooth=False)

    k = MR / MH
    for s in (1, -1):
        top, bot = [], []
        for t in linspace(0, 1, 8):
            u = s * (0.20 + 0.58 * t)
            vc = 0.612 - 0.045 * t * t
            top.append((u, vc + 0.010 + 0.016 * sin(pi * t)))
            bot.append((u, vc - 0.012 - 0.030 * sin(pi * t)))
        decal(top + bot[::-1], "dark")
        # carved cheek hex
        cu, cv, r = 0.66, 0.36, 0.15
        decal([(s * cu + r * cos(a), cv + r * k * sin(a)) for a in linspace(0, 2 * pi, 7)[:-1]], "stone_dark")
        r2 = 0.085
        decal([(s * cu + r2 * cos(a), cv + r2 * k * sin(a)) for a in linspace(0, 2 * pi, 7)[:-1]], "stone_light",
              off=0.006)
    decal([(-0.40, 0.200), (0.40, 0.200), (0.44, 0.170), (-0.44, 0.170)], "dark")          # mouth, level and calm
    decal([(0.60, 1.0), (0.68, 1.0), (0.58, 0.92), (0.66, 0.86), (0.55, 0.80), (0.60, 0.87), (0.50, 0.92)],
          "stone_dark")                                                                      # old crack
    r = 0.17
    decal([(r * cos(a + pi / 6), 0.885 + r * k * sin(a + pi / 6)) for a in linspace(0, 2 * pi, 7)[:-1]], "teal",
          off=0.008)
    r = 0.25
    decal([(r * cos(a + pi / 6), 0.885 + r * k * sin(a + pi / 6)) for a in linspace(0, 2 * pi, 7)[:-1]], "stone_dark",
          off=0.004)
    # hood rim framing the mask
    pts = [mask_pt(-1.0, v, -0.016) for v in linspace(0.02, 0.98, 6)]
    pts += [mask_pt(u, 1.01, -0.016) for u in linspace(-0.8, 0.8, 5)]
    pts += [mask_pt(1.0, v, -0.016) for v in linspace(0.98, 0.02, 6)]
    head.add(tube(pts, 0.024, n=6, sub=1), "cowl")
    head.finish()

    # ============================================================ ARMS
    for s, tag in ((1, "R"), (-1, "L")):
        sx = s * SHO_X
        # pauldron: stacked hexagonal stone plates
        pd = Part("Pauldron_" + tag, (sx, 0, SHO_Z + 0.03), torso)
        tilt = s * radians(38)
        base = Vector((s * 0.325, 0, 1.385))
        axis = Vector((sin(tilt), 0, cos(tilt)))
        pd.add(place(hexprism(0.215, 0.215, 0.030), base - axis * 0.012, "Y", tilt), "stone_dark", smooth=False)
        pd.add(place(bevel(hexprism(0.200, 0.120, 0.085), 0.006), base + axis * 0.018, "Y", tilt), "stone_light",
               smooth=False)
        pd.add(place(hexprism(0.092, 0.084, 0.012), base + axis * 0.103, "Y", tilt), "stone_dark", smooth=False)
        pd.add(place(hexprism(0.056, 0.048, 0.016), base + axis * 0.115, "Y", tilt), "teal", smooth=False)
        # lower lame over the upper arm
        tilt2 = s * radians(74)
        base2 = Vector((s * 0.405, 0, 1.285))
        axis2 = Vector((sin(tilt2), 0, cos(tilt2)))
        pd.add(place(bevel(hexprism(0.150, 0.110, 0.040), 0.005), base2, "Y", tilt2), "stone_light", smooth=False)
        pd.add(place(hexprism(0.158, 0.158, 0.016), base2 - axis2 * 0.016, "Y", tilt2), "stone_dark", smooth=False)
        pd.scale = ((s * 0.31, 0, 1.36), 0.9)
        pd.finish()

        ua = Part("UpperArm_" + tag, (sx, 0, SHO_Z), torso)
        ua.add(subsurf(zloft(sx, 0, [(1.41, 0.05, 0.05), (1.375, 0.090, 0.092), (1.30, 0.096, 0.100),
                                     (1.22, 0.084, 0.088), (1.14, 0.074, 0.078), (1.085, 0.068, 0.070),
                                     (1.05, 0.045, 0.045)], n=10, p=2.2)), "skin")
        # short flared sleeve
        ua.add(subsurf(loft([ring((sx, 0, 1.42), 0.06, 0.06, n=10), ring((sx, 0, 1.40), 0.105, 0.108, n=10),
                             ring((sx, 0, 1.30), 0.116, 0.120, n=10), ring((sx + s * 0.006, 0, 1.215), 0.124, 0.128, n=10),
                             ring((sx + s * 0.006, 0, 1.222), 0.100, 0.104, n=10), ring((sx, 0, 1.30), 0.092, 0.096, n=10)])),
               lambda c: "robe_trim" if c.z < 1.245 else "robe")
        ua.finish()

        fa = Part("Forearm_" + tag, (sx, 0, ELB_Z), ua)
        fa.add(subsurf(zloft(sx, 0, [(1.125, 0.05, 0.05), (1.085, 0.072, 0.074), (1.02, 0.086, 0.090),
                                     (0.93, 0.074, 0.076), (0.85, 0.058, 0.058), (0.80, 0.050, 0.048),
                                     (0.775, 0.036, 0.036)], n=10, p=2.2)),
               lambda c: "skin" if c.z > 1.045 else "wrap")
        # hexagonal stone bracer with rim bands and a teal inlay on the outside
        h30 = pi / 6
        br = loft([ring((sx, 0, 1.030), 0.090, 0.090, n=6, p=2, start=h30),
                   ring((sx, 0, 1.022), 0.122, 0.122, n=6, p=2, start=h30),
                   ring((sx, 0, 0.930), 0.114, 0.114, n=6, p=2, start=h30),
                   ring((sx, 0, 0.848), 0.100, 0.100, n=6, p=2, start=h30),
                   ring((sx, 0, 0.840), 0.070, 0.070, n=6, p=2, start=h30)])
        fa.add(br, "stone_light", smooth=False)
        for (z, r, h) in ((1.000, 0.129, 0.026), (0.848, 0.108, 0.020)):
            fa.add(place(hexprism(r, r, h, start=h30), (sx, 0, z)), "stone_dark", smooth=False)
        ap = 0.116 * cos(h30)
        fa.add(place(hexprism(0.040, 0.034, 0.012, start=h30), (sx + s * (ap - 0.003), 0, 0.935), "Y", s * pi / 2),
               "teal", smooth=False)
        fa.add(place(hexprism(0.054, 0.054, 0.006, start=h30), (sx + s * (ap - 0.004), 0, 0.935), "Y", s * pi / 2),
               "stone_dark", smooth=False)
        fa.scale = ((sx, 0, ELB_Z), (1.13, 1.13, 1.0))
        fa.finish()

        # big wrapped fist
        hd = Part("Hand_" + tag, (sx, 0, WRI_Z), fa)
        hd.add(subsurf(zloft(sx, 0, [(0.815, 0.040, 0.036), (0.785, 0.056, 0.052), (0.74, 0.066, 0.064),
                                     (0.69, 0.070, 0.068), (0.655, 0.066, 0.064), (0.640, 0.058, 0.056)], n=10, p=3.0)),
               lambda c: "wrap" if c.z > 0.71 else "skin")
        for i, fy in enumerate((0.045, 0.015, -0.015, -0.045)):
            ln = 1.0 - 0.06 * abs(i - 1)
            pts = [(sx + s * 0.058, fy, 0.735), (sx + s * 0.076, fy, 0.700), (sx + s * 0.066 * ln, fy, 0.655),
                   (sx + s * 0.020, fy, 0.640), (sx - s * 0.032, fy, 0.655), (sx - s * 0.045, fy, 0.690)]
            hd.add(tube(pts, 0.020, n=5, sub=2), "skin")
        pts = [(sx - s * 0.035, 0.050, 0.765), (sx - s * 0.010, 0.074, 0.730), (sx + s * 0.025, 0.078, 0.690),
               (sx + s * 0.040, 0.070, 0.665)]
        hd.add(tube(pts, lambda t: 0.023 - 0.004 * t, n=5, sub=2), "skin")
        hd.scale = ((sx, 0, WRI_Z), 1.24)
        hd.finish()

    # ============================================================ LEGS
    for s, tag in ((1, "R"), (-1, "L")):
        lx = s * LEG_X
        th = Part("Thigh_" + tag, (lx, 0, HIP_Z), pelvis)
        th.add(subsurf(zloft(lx, 0, [(0.91, 0.07, 0.07), (0.85, 0.108, 0.112), (0.73, 0.124, 0.130),
                                     (0.60, 0.122, 0.128), (0.51, 0.104, 0.108), (0.465, 0.090, 0.092),
                                     (0.43, 0.06, 0.06)], n=10, p=2.3)), "trousers")
        th.finish()

        sh = Part("Shin_" + tag, (lx, 0, KNEE_Z), th)
        sh.add(subsurf(zloft(lx, 0, [(0.505, 0.06, 0.06), (0.47, 0.094, 0.096), (0.41, 0.106, 0.112, -0.006),
                                     (0.355, 0.094, 0.100, -0.006), (0.325, 0.070, 0.074, -0.004),
                                     (0.22, 0.066, 0.070, -0.006), (0.12, 0.056, 0.058), (0.07, 0.052, 0.054),
                                     (0.045, 0.035, 0.035)], n=10, p=2.3)),
               lambda c: "trousers" if c.z > 0.332 else "wrap")
        for z, r in ((0.285, 0.070), (0.215, 0.068), (0.145, 0.060)):
            pts = [(lx + r * cos(a), -0.004 + (r + 0.003) * sin(a), z + s * 0.014 * cos(a + 0.6)) for a in
                   linspace(0, 2 * pi, 11)[:-1]]
            sh.add(tube(pts, 0.006, n=4, sub=1, closed=True), "wrap_dark")
        sh.finish()

        ft = Part("Foot_" + tag, (lx, 0, ANKLE_Z), sh)
        rows = [(-0.090, 0.028, 0.028, 0.052), (-0.065, 0.050, 0.046, 0.064), (0.0, 0.058, 0.058, 0.076),
                (0.07, 0.066, 0.042, 0.064), (0.14, 0.076, 0.032, 0.056), (0.195, 0.074, 0.026, 0.052),
                (0.225, 0.052, 0.017, 0.046)]
        rings = [ring((lx, y, zc), rx, rz, n=10, p=2.6, axis="Y") for (y, rx, rz, zc) in rows]
        ft.add(subsurf(loft(rings)), lambda c: "wrap" if c.y < 0.055 else "skin")
        # thick sandal sole
        sole = loft([ring((lx, 0.065, 0.0), 0.082, 0.170, n=10, p=3.2), ring((lx, 0.065, 0.032), 0.086, 0.176, n=10, p=3.2)])
        ft.add(sole, "stone_dark", smooth=False)
        for y, hgt in ((0.125, 0.094), (0.045, 0.118)):
            pts = [(lx - 0.084, y, 0.022), (lx - 0.070, y, hgt * 0.72), (lx, y, hgt), (lx + 0.070, y, hgt * 0.72),
                   (lx + 0.084, y, 0.022)]
            ft.add(tube(pts, 0.011, n=5, sub=2), "rope")
        ft.scale = ((lx, 0, 0.0), (1.14, 1.12, 1.1))
        ft.finish()

    # ============================================================ ROBE SKIRT (four swinging panels)
    def skirt_fn(a0, a1, shrink=0.0):
        def fn(u, v, off):
            a = lerp(a0, a1, (u + 1) * 0.5)
            rx = lerp(0.228, 0.365, v ** 0.85) - shrink
            ry = lerp(0.180, 0.305, v ** 0.85) - shrink
            wave = 1.0 + 0.035 * v * sin(a * 5.0)
            z = lerp(0.985, 0.515, v)
            d = Vector((cos(a), sin(a), 0))
            return Vector((rx * wave * cos(a), ry * wave * sin(a), z)) + d * off
        return fn

    def skirt_mat(c):
        return "robe_trim" if c.z < 0.565 else "robe"

    us9, vs6 = linspace(-1, 1, 7), linspace(0, 1, 5)
    for name, a0, a1, shrink in (("Skirt_F", radians(22), radians(158), 0.0),
                                 ("Skirt_B", radians(202), radians(338), 0.0),
                                 ("Skirt_R", radians(-40), radians(40), 0.016),
                                 ("Skirt_L", radians(140), radians(220), 0.016)):
        am = (a0 + a1) * 0.5
        origin = (0.228 * cos(am), 0.180 * sin(am), 0.985)
        sk = Part(name, origin, pelvis)
        sk.add(subsurf(sheet(skirt_fn(a0, a1, shrink), us9, vs6, 0.014)), skirt_mat)
        sk.finish()

    # front tabard: dusty rose with ochre border and a teal hex
    def tab_fn(sign, w0, w1, drop):
        def fn(u, v, off):
            w = lerp(w0, w1, v)
            x = u * w
            base = lerp(0.215, 0.335, v ** 0.85)
            y = base - 0.25 * x * x
            z = lerp(0.975, drop, v)
            if v > 0.99:
                z += 0.06 * abs(u)
            return Vector((x, sign * (y + off), z))
        return fn

    tf = Part("Tabard_F", (0, 0.215, 0.975), pelvis)
    tf.add(subsurf(sheet(tab_fn(1, 0.085, 0.110, 0.44), linspace(-1, 1, 7), linspace(0, 1, 6), 0.012)),
           lambda c: "robe_trim" if (abs(c.x) > 0.072 + 0.02 * (0.975 - c.z) or c.z < 0.50) else "cowl")
    tf.add(place(hexprism(0.050, 0.044, 0.010, start=pi / 6), (0, 0.297, 0.70), "X", -pi / 2 - 0.25), "teal",
           smooth=False)
    tf.add(place(hexprism(0.066, 0.066, 0.005, start=pi / 6), (0, 0.297, 0.70), "X", -pi / 2 - 0.25), "robe_trim",
           smooth=False)
    tf.finish()

    tb = Part("Tabard_B", (0, -0.215, 0.975), pelvis)
    tb.add(subsurf(sheet(tab_fn(-1, 0.12, 0.15, 0.47), linspace(-1, 1, 7), linspace(0, 1, 6), 0.012)),
           lambda c: "robe" if (abs(c.x) > 0.10 + 0.03 * (0.975 - c.z) or c.z < 0.53) else "robe_trim")
    tb.add(place(hexprism(0.075, 0.070, 0.008, start=pi / 6), (0, -0.292, 0.72), "X", pi / 2 + 0.25), "robe",
           smooth=False)
    tb.add(place(hexprism(0.042, 0.038, 0.014, start=pi / 6), (0, -0.294, 0.72), "X", pi / 2 + 0.25), "robe_trim",
           smooth=False)
    tb.finish()

    # sash tails hanging from the knot
    st = Part("SashTails", (0.085, 0.215, 0.985), pelvis)
    for dx, zend, w in ((0.03, 0.60, 0.050), (-0.025, 0.53, 0.044)):
        pts = [(0.085, 0.225, 0.985), (0.085 + dx, 0.270, 0.90), (0.09 + dx * 1.6, 0.300, 0.76),
               (0.095 + dx * 2.0, 0.325, zend)]
        st.add(ribbon(pts, w, 0.010, lambda p: (0, 1, 0.25), sub=3, embed=0.004, width_fn=lambda t: 0.85 + 0.4 * t),
               "sash")
    st.finish()

    # mason's maul slung across the back
    ml = Part("Maul", (0.0, -0.22, 1.20), torso)
    a, b = Vector((0.24, -0.235, 0.95)), Vector((-0.235, -0.275, 1.56))
    ml.add(tube([a, (a + b) * 0.5 + Vector((0, -0.01, 0)), b], 0.02, n=6, sub=3), "rope")
    d = (b - a).normalized()
    phi = math.atan2(d.z, -d.x)       # head axis is perpendicular to the handle, in the plane of the back
    axis = Vector((sin(phi), 0, cos(phi)))
    ml.add(place(bevel(hexprism(0.098, 0.098, 0.30, start=pi / 6), 0.007), b - axis * 0.15, "Y", phi),
           "stone_light", smooth=False)
    for off in (-0.125, 0.085):
        ml.add(place(hexprism(0.108, 0.108, 0.04, start=pi / 6), b + axis * off, "Y", phi), "stone_dark",
               smooth=False)
    ml.finish()

# ------------------------------------------------------------------ previews
def render_previews(folder, tag=""):
    os.makedirs(folder, exist_ok=True)
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_WORKBENCH"
    sh = sc.display.shading
    sh.light = "STUDIO"
    sh.color_type = "MATERIAL"
    sh.show_object_outline = True
    sh.object_outline_color = (0.12, 0.07, 0.06)
    sh.show_cavity = True
    sh.show_shadows = False
    sc.render.resolution_x = 560
    sc.render.resolution_y = 800
    sc.render.film_transparent = False
    world = bpy.data.worlds.new("w")
    sc.world = world
    world.color = (0.80, 0.78, 0.74)
    sc.view_settings.view_transform = "Standard"
    cam_data = bpy.data.cameras.new("cam")
    cam_data.lens = 70
    cam = bpy.data.objects.new("cam", cam_data)
    sc.collection.objects.link(cam)
    sc.camera = cam
    target = Vector((0, 0, 0.93))
    views = {"front": (0, 5.4, 1.05), "threeq": (3.3, 4.2, 1.5), "side": (5.4, 0, 1.05), "back": (-2.4, -4.8, 1.5)}
    # relaxed A pose for the previews only
    posed = {}
    for nme, ry in (("UpperArm_R", -0.30), ("UpperArm_L", 0.30)):
        ob = bpy.data.objects[nme]
        posed[ob] = ob.rotation_euler.copy()
        ob.rotation_euler = (0.0, ry, 0.0)
    paths = []
    for nme, loc in views.items():
        cam.location = loc
        cam.rotation_euler = (target - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
        p = os.path.join(folder, "blender_%s%s.png" % (nme, tag))
        sc.render.filepath = p
        bpy.ops.render.render(write_still=True)
        paths.append(p)
    # close-up of the head
    cam.location = (1.0, 1.9, 1.68)
    cam.rotation_euler = (Vector((0, 0, 1.60)) - Vector(cam.location)).to_track_quat("-Z", "Y").to_euler()
    sc.render.filepath = os.path.join(folder, "blender_head%s.png" % tag)
    bpy.ops.render.render(write_still=True)
    paths.append(sc.render.filepath)
    for ob, r in posed.items():
        ob.rotation_euler = r
    # one contact sheet
    try:
        import numpy as np
        imgs = []
        for p in paths:
            im = bpy.data.images.load(p)
            w, h = im.size
            a = np.array(im.pixels[:], dtype=np.float32).reshape(h, w, 4)
            imgs.append(a)
        sheet_px = np.concatenate(imgs, axis=1)
        h, w = sheet_px.shape[0], sheet_px.shape[1]
        out = bpy.data.images.new("sheet", w, h)
        out.pixels = sheet_px.ravel().tolist()
        out.filepath_raw = os.path.join(folder, "blender_sheet%s.png" % tag)
        out.file_format = "PNG"
        out.save()
    except Exception as e:
        print("contact sheet failed:", e)
    bpy.data.objects.remove(cam)


def main():
    reset_scene()
    build()
    print("EARTH TRIS", TRIS, "OBJECTS", len(PARTS))
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", export_apply=True, export_yup=True,
                              export_animations=False)
    print("EXPORTED", OUT)
    if PREVIEW_DIR:
        render_previews(PREVIEW_DIR)
    print("BUILD DONE")


main()

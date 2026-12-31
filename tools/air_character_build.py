# Builds the AIR hero ("Wren", the sky courier) and exports assets/characters/air/air.glb
#
#   blender.exe --background --python tools/air_character_build.py -- [--preview <folder>]
#
# The figure is SEGMENTED: one rigid mesh object per body part, origin at its joint, parented
# in a hierarchy. scripts/characters/air_character.gd poses the parts in code. The long scarf
# tail and the wingsuit membranes are NOT in this file: the game builds them procedurally
# (they have to stretch), reading their colours from the materials "scarf", "accent", "membrane".
#
# All coordinates below are written in GAME space: x = character's right, y = up from the
# ground (feet at 0, crown about 1.76), z = backwards (the character faces -z). to_bl()
# converts to Blender space, and the glTF exporter's +Y-up conversion brings it back.
import bpy, bmesh, sys, os, math
from math import sin, cos, pi
from mathutils import Vector as V

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.normpath(os.path.join(HERE, "..", "assets", "characters", "air", "air.glb"))
argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
PREVIEW = argv[argv.index("--preview") + 1] if "--preview" in argv else ""

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
COL = scene.collection


def to_bl(v):
    return V((v[0], -v[2], v[1]))


# ---------------------------------------------------------------- palette (sRGB hex)
PALETTE = [
    ("tunic", "CBB2F0"),     # storm lilac: the wrap tunic, sleeves, coat tails
    ("cowl", "8C7FC2"),      # violet-grey: hood and feathered mantle
    ("trousers", "5C5290"),  # deep violet-grey: cropped trousers
    ("under", "3B3460"),     # storm dark: undersuit, gloves, shoes, sash
    ("mask", "FBF4E2"),      # pale cream: the bird mask
    ("wrap", "F3E8D0"),      # warm cream: ankle and wrist wraps, trims
    ("scarf", "FFF9EC"),     # lavender white: scarf
    ("accent", "FFB01F"),    # saffron: beak, cord, scarf tips (the one bright accent)
    ("eye", "1B1828"),       # eye band
    ("feather", "E8DEFB"),   # pale lilac: crest feathers, tube
    ("membrane", "DCCFF7"),  # wingsuit membrane (used by the game, see the swatch object)
    ("strap", "8A6F5A"),     # courier strap: muted leather
]
MATS = []
MI = {}


def srgb_to_lin(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


for i, (name, hx) in enumerate(PALETTE):
    rgb = [srgb_to_lin(int(hx[k:k + 2], 16) / 255.0) for k in (0, 2, 4)]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (*rgb, 1.0)
    bsdf.inputs["Roughness"].default_value = 1.0
    m.diffuse_color = (*rgb, 1.0)
    MATS.append(m)
    MI[name] = i


# ---------------------------------------------------------------- modelling toolkit

def ring(c, u, v, vb=None, e=2.0, n=10):
    """Superellipse cross-section: centre c, half-axes u (sideways) and v (front); vb = back half-axis."""
    c, u, v = V(c), V(u), V(v)
    vb = V(vb) if vb is not None else -v
    pts = []
    for i in range(n):
        th = 2 * pi * i / n
        a, b = sin(th), cos(th)
        a2 = math.copysign(abs(a) ** (2 / e), a)
        b2 = math.copysign(abs(b) ** (2 / e), b)
        pts.append(c + u * a2 + (v * b2 if b2 >= 0 else vb * (-b2)))
    return pts


def H(y, rx, rz, x=0.0, z=0.0, rzb=None, e=2.0, n=10, tilt=0.0):
    """Horizontal ring (for parts lofted vertically). tilt lowers the front (m per unit)."""
    return ring((x, y, z), (rx, 0, 0), (0, -tilt * rz, -rz), (0, tilt * (rzb or rz), rzb if rzb else rz), e, n)


def Z(z, rx, ryu, ryd=None, x=0.0, y=0.0, e=2.0, n=10):
    """Ring in the x/y plane (for parts lofted along z: feet, mask)."""
    return ring((x, y, z), (rx, 0, 0), (0, ryu, 0), (0, -(ryd if ryd else ryu), 0), e, n)


def centroid(pts):
    c = V((0, 0, 0))
    for p in pts:
        c += p
    return c / len(pts)


def loft(rings, cap0="fan", cap1="fan", mats="tunic", closed=False, subsurf=1, crease=(),
         solid=0.0, smooth=True, n=None, e=None):
    """Skin a list of point rings into a mesh; returns an evaluated mesh datablock.
    cap0/cap1: None (open), "fan" (close at the ring centre) or a point (close to that tip).
    mats: one material name or one per ring-to-ring segment. crease: ring indices kept sharp."""
    bm = bmesh.new()
    n = len(rings[0])
    vr = [[bm.verts.new(to_bl(p)) for p in r] for r in rings]
    nseg = len(rings) if closed else len(rings) - 1
    if isinstance(mats, str):
        mats = [mats] * nseg
    for k in range(nseg):
        a, b = vr[k], vr[(k + 1) % len(rings)]
        for i in range(n):
            j = (i + 1) % n
            f = bm.faces.new((a[i], a[j], b[j], b[i]))
            f.material_index = MI[mats[k]]
    if not closed:
        for cap, r, pts, mi in ((cap0, vr[0], rings[0], mats[0]), (cap1, vr[-1], rings[-1], mats[-1])):
            if cap is None:
                continue
            tip = bm.verts.new(to_bl(centroid(pts) if isinstance(cap, str) else V(cap)))
            for i in range(n):
                f = bm.faces.new((r[i], r[(i + 1) % n], tip))
                f.material_index = MI[mi]
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    for f in bm.faces:
        f.smooth = smooth
    crease_edges = set()
    bm.edges.index_update()
    for k in crease:
        r = vr[k]
        for i in range(n):
            e = bm.edges.get((r[i], r[(i + 1) % n]))
            if e:
                crease_edges.add(e.index)
    me = bpy.data.meshes.new("tmp")
    bm.to_mesh(me)
    bm.free()
    if crease_edges:
        attr = me.edge_creases_ensure()
        for i in crease_edges:
            attr.data[i].value = 1.0
    return evaluate(me, subsurf, solid)


def evaluate(me, subsurf=1, solid=0.0):
    for m in MATS:
        me.materials.append(m)
    ob = bpy.data.objects.new("tmp", me)
    COL.objects.link(ob)
    if solid > 0.0:
        md = ob.modifiers.new("solid", "SOLIDIFY")
        md.thickness = solid
        md.offset = 0.0
    if subsurf > 0:
        md = ob.modifiers.new("sub", "SUBSURF")
        md.levels = subsurf
        md.render_levels = subsurf
    dg = bpy.context.evaluated_depsgraph_get()
    out = bpy.data.meshes.new_from_object(ob.evaluated_get(dg))
    bpy.data.objects.remove(ob)
    bpy.data.meshes.remove(me)
    return out


def tube(path, radii, ref=(1, 0, 0), n=8, e=2.0, **kw):
    """Sweep a (ru, rv) elliptical section along a path. ru lies along `ref` (projected), which is
    carried along the path so flat blades and ribbons do not twist."""
    path = [V(p) for p in path]
    rings = []
    u_prev = V(ref)
    for i, p in enumerate(path):
        if kw.get("closed"):
            t = path[(i + 1) % len(path)] - path[i - 1]
        else:
            t = path[min(i + 1, len(path) - 1)] - path[max(i - 1, 0)]
        t.normalize()
        u = u_prev - t * u_prev.dot(t)
        u.normalize()
        u_prev = u
        v = t.cross(u)
        ru, rv = radii[i] if isinstance(radii[i], (tuple, list)) else (radii[i], radii[i])
        rings.append(ring(p, u * ru, v * rv, None, e, n))
    return loft(rings, **kw)


def panel(rows, **kw):
    """Open cloth panel from rows of points (each row the same length), thickened with solidify."""
    bm = bmesh.new()
    vr = [[bm.verts.new(to_bl(p)) for p in r] for r in rows]
    mat = MI[kw.pop("mat", "tunic")]
    for k in range(len(rows) - 1):
        for i in range(len(rows[0]) - 1):
            f = bm.faces.new((vr[k][i], vr[k][i + 1], vr[k + 1][i + 1], vr[k + 1][i]))
            f.material_index = mat
            f.smooth = True
    me = bpy.data.meshes.new("tmp")
    bm.to_mesh(me)
    bm.free()
    return evaluate(me, kw.get("subsurf", 1), kw.get("solid", 0.012))


def ellipsoid(c, r, mat, rot_z=0.0, n=8, subsurf=1):
    """Small squashed ball; r = (rx, ry, rz); rot_z tilts it in the x/y plane (radians)."""
    c = V(c)
    ux = V((cos(rot_z), sin(rot_z), 0)) * r[0]
    uy = V((-sin(rot_z), cos(rot_z), 0)) * r[1]
    uz = V((0, 0, r[2]))
    rings = []
    for k in (-0.75, 0.0, 0.75):
        s = math.sqrt(1 - k * k)
        rings.append(ring(c + uz * k, ux * s, uy * s, None, 2.0, n))
    return loft(rings, cap0=c - uz, cap1=c + uz, mats=mat, subsurf=subsurf)


PARTS = {}


def part(name, origin, pieces, parent=None):
    """Merge piece meshes into one object whose origin is the joint `origin` (game space)."""
    origin = V(origin)
    bm = bmesh.new()
    for me in pieces:
        bm.from_mesh(me)
        bpy.data.meshes.remove(me)
    off = to_bl(origin)
    for v in bm.verts:
        v.co -= off
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for m in MATS:
        me.materials.append(m)
    ob = bpy.data.objects.new(name, me)
    COL.objects.link(ob)
    _place(ob, origin, parent)
    return ob


def empty(name, origin, parent):
    ob = bpy.data.objects.new(name, None)
    ob.empty_display_size = 0.03
    COL.objects.link(ob)
    _place(ob, V(origin), parent)
    return ob


def _place(ob, origin, parent):
    PARTS[ob.name] = (ob, origin)
    if parent:
        pob, porigin = PARTS[parent]
        ob.parent = pob
        ob.location = to_bl(origin - porigin)
    else:
        ob.location = to_bl(origin)


def surf(spec, y, th, off=0.0):
    """Point on a vertically lofted body described by (y, rx, rzf, rzb) rows, at height y and
    angle th (0 = front, +90 deg = character's right), pushed out by `off`."""
    for a, b in zip(spec, spec[1:]):
        if a[0] <= y <= b[0]:
            t = (y - a[0]) / (b[0] - a[0])
            rx = a[1] + (b[1] - a[1]) * t
            rzf = a[2] + (b[2] - a[2]) * t
            rzb = a[3] + (b[3] - a[3]) * t
            break
    else:
        row = spec[0] if y < spec[0][0] else spec[-1]
        rx, rzf, rzb = row[1], row[2], row[3]
    s, c = sin(th), cos(th)
    rz = rzf if c >= 0 else rzb
    return V(((rx + off) * s, y, -(rz + off) * c))


def lerp(a, b, t):
    return a + (b - a) * t


# ================================================================ the character
# Joint heights (game space, metres). Lanky: legs are more than half the height.
HIP_Y, KNEE_Y, ANKLE_Y = 0.985, 0.515, 0.09
WAIST_Y, SHOULDER_Y, NECK_Y = 1.11, 1.435, 1.545
SHOULDER_X, HIP_X = 0.172, 0.09
ELBOW_Y, WRIST_Y = 1.145, 0.875

# ---------------------------------------------------------------- pelvis + sash
pieces = [
    loft([H(0.90, 0.06, 0.055), H(0.935, 0.130, 0.098), H(0.99, 0.134, 0.102), H(1.05, 0.122, 0.092),
          H(1.10, 0.108, 0.082)], mats="trousers"),
    # Wide cloth sash that hides the waist joint.
    loft([H(1.045, 0.112, 0.084), H(1.052, 0.134, 0.103), H(1.092, 0.137, 0.105), H(1.132, 0.131, 0.10),
          H(1.140, 0.108, 0.08)], mats="under", n=12, crease=(1, 3)),
    # Saffron cord round the sash (a flat band, thick enough to survive the ink lines),
    # with a knot and two hanging ends on the left hip.
    tube([(0.142 * sin(a), 1.092 + 0.006 * sin(a), -0.110 * cos(a)) for a in [2 * pi * i / 14 for i in range(14)]],
         [(0.016, 0.008)] * 14, ref=(0, 1, 0), n=6, closed=True, mats="accent", subsurf=0),
    ellipsoid((-0.126, 1.088, -0.066), (0.027, 0.03, 0.026), "accent"),
    tube([(-0.130, 1.08, -0.066), (-0.146, 1.02, -0.072), (-0.150, 0.95, -0.068), (-0.150, 0.885, -0.068)],
         [0.011, 0.011, 0.012, 0.02], n=6, mats="accent", subsurf=0),
    tube([(-0.118, 1.08, -0.076), (-0.118, 1.03, -0.092), (-0.114, 0.985, -0.097), (-0.114, 0.93, -0.097)],
         [0.011, 0.011, 0.012, 0.02], n=6, mats="accent", subsurf=0),
]
part("pelvis", (0, 1.0, 0), pieces)

# ---------------------------------------------------------------- torso
# (y, rx, rz front, rz back): lean swimmer's V, narrow waist into broad shoulders.
TORSO = [
    (1.07, 0.098, 0.074, 0.074),
    (1.12, 0.110, 0.084, 0.082),
    (1.22, 0.132, 0.098, 0.094),
    (1.33, 0.160, 0.112, 0.102),
    (1.405, 0.172, 0.104, 0.100),
    (1.455, 0.158, 0.086, 0.088),
    (1.495, 0.072, 0.062, 0.066),
    (1.56, 0.050, 0.050, 0.052),
]
pieces = [
    loft([H(y, rx, rzf, rzb=rzb, e=2.25, n=12) for (y, rx, rzf, rzb) in TORSO],
         mats=["tunic"] * 5 + ["under"] * 2, n=12),
]

# Feathered mantle: a short hooded capelet with a scalloped hem, long at the back and chest,
# cut high over the shoulders so the arms can lift.
NM = 24
mantle = [[], [], [], []]
for j in range(NM):
    th = 2 * pi * j / NM
    s, c = sin(th), cos(th)
    f = abs(c) ** 1.6
    front = c >= 0
    tooth = 1.0 if j % 2 == 1 else 0.0
    mantle[0].append(V((0.058 * s, 1.52, -0.056 * c + 0.004)))
    mantle[1].append(V((0.125 * s, 1.497, -(0.082 if front else 0.086) * c)))
    mantle[2].append(V((0.212 * s, lerp(1.492, 1.44, f), -(0.118 if front else 0.118) * c)))
    y_hem = lerp(1.43, 1.335 if front else 1.235, f)
    grow = 1.0 + 0.045 * tooth
    mantle[3].append(V((0.252 * s * grow, y_hem - 0.06 * tooth * (0.5 + f),
                        -(0.142 if front else 0.150) * c * grow)))
pieces.append(loft(mantle, cap0=None, cap1=None, mats="cowl", subsurf=1, solid=0.014))

# One diagonal wrap band on the tunic front (the robe crosses left over right).
band_a, band_b = [], []
for k in range(7):
    t = k / 6
    y = lerp(1.40, 1.125, t)
    th = lerp(-0.55, 0.95, t)
    band_a.append(surf(TORSO, y, th, 0.006))
    band_b.append(surf(TORSO, y - 0.008, th + lerp(0.42, 0.50, t), 0.006))
pieces.append(panel([band_a, band_b], mat="wrap", solid=0.008, subsurf=1))

# Courier strap across the back with a message tube.
strap_a, strap_b = [], []
for k in range(9):
    t = k / 8
    y = lerp(1.13, 1.40, t)
    th = lerp(pi * 0.5, pi * 1.5, t)   # right hip, across the back, to the left shoulder
    strap_a.append(surf(TORSO, y, th, 0.007))
    strap_b.append(surf(TORSO, y + 0.038, th + 0.03, 0.007))
pieces.append(panel([strap_a, strap_b], mat="strap", solid=0.008, subsurf=1))
tube_c = V((0.02, 1.245, 0.15))
tube_d = V((0.77, 0.62, 0.05)).normalized()
pieces.append(tube([tube_c - tube_d * 0.155, tube_c - tube_d * 0.14, tube_c + tube_d * 0.14, tube_c + tube_d * 0.155],
                   [0.03, 0.038, 0.038, 0.03], ref=(0, 0, 1), n=8, mats="feather", subsurf=1, crease=(1, 2)))
for t in (-0.105, 0.105):
    pieces.append(tube([tube_c + tube_d * (t - 0.014), tube_c + tube_d * (t + 0.014)], [0.042, 0.042],
                       ref=(0, 0, 1), n=8, mats="strap", subsurf=0))

# Scarf, wound twice round the neck, knotted at the nape (the long tail is made in the game).
def scarf_loop(rx, rz, y, tilt, ru, rv, phase=0.0):
    pts = []
    for i in range(12):
        a = 2 * pi * i / 12
        pts.append((rx * sin(a), y - tilt * cos(a + phase), -rz * cos(a) + 0.006))
    return tube(pts, [(ru, rv)] * 12, ref=(0, 1, 0), n=6, closed=True, mats="scarf", subsurf=1)

pieces.append(scarf_loop(0.098, 0.098, 1.512, 0.022, 0.036, 0.034))
pieces.append(scarf_loop(0.082, 0.082, 1.556, -0.008, 0.030, 0.030, 0.6))
pieces.append(ellipsoid((-0.045, 1.535, 0.112), (0.04, 0.034, 0.032), "scarf", rot_z=0.5))
part("torso", (0, WAIST_Y, 0), pieces, "pelvis")
empty("scarf_anchor", (-0.05, 1.535, 0.135), "torso")

# ---------------------------------------------------------------- head: hood, mask, crest
HX, HY, HZ = 0.0, 1.655, 0.008   # skull centre
pieces = [
    # hood
    loft([H(1.545, 0.056, 0.058, z=HZ, n=14), H(1.575, 0.078, 0.084, z=HZ, n=14), H(1.63, 0.093, 0.104, z=HZ, n=14),
          H(1.69, 0.096, 0.108, z=HZ + 0.004, n=14), H(1.738, 0.082, 0.093, z=HZ + 0.008, n=14),
          H(1.765, 0.046, 0.054, z=HZ + 0.012, n=14)],
         cap1=(0, 1.775, HZ + 0.014), mats="cowl", n=12, subsurf=1),
    # mask: a smooth shell, broad at the brow, that draws down into a hooked beak
    loft([Z(-0.020, 0.090, 0.094, 0.090, y=1.662, e=1.95, n=12),
          Z(-0.072, 0.085, 0.092, 0.088, y=1.662, e=1.9, n=12),
          Z(-0.106, 0.060, 0.074, 0.070, y=1.654, e=1.85, n=12),
          Z(-0.136, 0.035, 0.040, 0.038, y=1.630, n=12),
          Z(-0.170, 0.023, 0.021, 0.023, y=1.602, n=12),
          Z(-0.200, 0.014, 0.012, 0.014, y=1.572, n=12)],
         cap0=None, cap1=(0, 1.532, -0.218), mats=["mask", "mask", "mask", "mask", "accent"], n=12, subsurf=2),
]
# Brow peak: the mask rises to a point on the forehead.
pieces.append(tube([(0, 1.70, -0.098), (0, 1.745, -0.082), (0, 1.785, -0.05), (0, 1.80, -0.02)],
                   [(0.045, 0.012), (0.036, 0.012), (0.02, 0.01), (0.006, 0.006)], ref=(1, 0, 0),
                   n=8, mats="mask", subsurf=1))
# Eye band: one dark swept shape per side (kestrel's malar stripe).
for s in (-1, 1):
    pieces.append(tube([(s * 0.017, 1.654, -0.114), (s * 0.047, 1.672, -0.107), (s * 0.076, 1.700, -0.076),
                        (s * 0.092, 1.738, -0.028)],
                       [(0.011, 0.007), (0.031, 0.009), (0.026, 0.009), (0.004, 0.004)], ref=(0, 1, 0),
                       n=8, mats="eye", subsurf=1))
# Crest: three long feathers sweeping up and back from the brow, and a winglet at each temple.
def feather(path, widths, mat_tip="cowl", ref=(1, 0, 0)):
    return tube(path, [(w, 0.008) for w in widths], ref=ref, n=6, cap1=path[-1],
                mats=["feather"] * (len(path) - 2) + [mat_tip], subsurf=1)

pieces.append(feather([(0, 1.765, -0.03), (0, 1.83, 0.02), (0, 1.875, 0.10), (0, 1.885, 0.20), (0, 1.865, 0.30)],
                      [0.022, 0.034, 0.036, 0.026, 0.004], ref=(1, 0, 0)))
for s in (-1, 1):
    pieces.append(feather([(s * 0.03, 1.755, -0.02), (s * 0.05, 1.805, 0.03), (s * 0.075, 1.83, 0.10),
                           (s * 0.095, 1.825, 0.19)], [0.018, 0.028, 0.026, 0.004], ref=(1, 0.3 * s, 0)))
    # temple winglet (courier's wings)
    pieces.append(feather([(s * 0.096, 1.675, -0.01), (s * 0.118, 1.70, 0.05), (s * 0.135, 1.735, 0.13),
                           (s * 0.142, 1.765, 0.215)], [0.022, 0.036, 0.03, 0.004], ref=(0, 1, 0)))
    pieces.append(feather([(s * 0.098, 1.65, -0.005), (s * 0.118, 1.655, 0.05), (s * 0.13, 1.67, 0.11),
                           (s * 0.135, 1.685, 0.165)], [0.018, 0.028, 0.022, 0.004], ref=(0, 1, 0)))
part("head", (0, NECK_Y, 0), pieces, "torso")

# ---------------------------------------------------------------- arms
for s, sn in ((-1, "L"), (1, "R")):
    sx = s * SHOULDER_X
    ex = s * (SHOULDER_X + 0.012)
    # Upper arm: rounded shoulder into a loose sleeve.
    part("upper_arm_" + sn, (sx, SHOULDER_Y, 0), [
        loft([H(1.478, 0.040, 0.040, x=sx), H(SHOULDER_Y, 0.060, 0.060, x=sx), H(1.36, 0.058, 0.060, x=sx + s * 0.004),
              H(1.25, 0.064, 0.068, x=ex), H(ELBOW_Y, 0.068, 0.072, x=ex), H(1.10, 0.046, 0.048, x=ex)],
             cap0=(sx, 1.492, 0), cap1=(ex, 1.085, 0), mats="tunic"),
    ], "torso")
    # Forearm: the sleeve opens into a wide bell with a cream trim; a wrapped wrist shows below it.
    part("forearm_" + sn, (ex, ELBOW_Y, 0), [
        loft([H(1.19, 0.046, 0.048, x=ex), H(ELBOW_Y, 0.068, 0.072, x=ex), H(1.06, 0.078, 0.080, x=ex, rzb=0.092),
              H(0.985, 0.094, 0.090, x=ex, rzb=0.125), H(0.962, 0.100, 0.094, x=ex, rzb=0.135),
              H(0.955, 0.092, 0.086, x=ex, rzb=0.125), H(0.99, 0.040, 0.040, x=ex)],
             cap0=(ex, 1.205, 0), cap1=(ex, 1.0, 0),
             mats=["tunic", "tunic", "tunic", "wrap", "wrap", "under"], crease=(3, 4)),
        loft([H(1.01, 0.036, 0.036, x=ex), H(0.96, 0.037, 0.037, x=ex), H(0.915, 0.034, 0.035, x=ex),
              H(WRIST_Y, 0.031, 0.033, x=ex), H(0.862, 0.024, 0.028, x=ex)], mats="wrap", n=8),
    ], "upper_arm_" + sn)
    # Hand: mitten construction (palm + fused fingers + thumb). The palm faces the body.
    inn = -s
    part("hand_" + sn, (ex, WRIST_Y, 0), [
        loft([H(0.880, 0.018, 0.026, x=ex), H(0.848, 0.019, 0.036, x=ex, z=-0.003),
              H(0.805, 0.018, 0.039, x=ex + inn * 0.003, z=-0.003),
              H(0.762, 0.015, 0.034, x=ex + inn * 0.012, z=-0.002),
              H(0.732, 0.011, 0.024, x=ex + inn * 0.024, z=-0.001)],
             cap1=(ex + inn * 0.03, 0.722, -0.001), mats="under", n=8, e=2.4),
        tube([(ex + inn * 0.004, 0.852, -0.030), (ex + inn * 0.012, 0.822, -0.054), (ex + inn * 0.022, 0.790, -0.062),
              (ex + inn * 0.03, 0.768, -0.058)], [0.014, 0.013, 0.011, 0.007], n=6, mats="under", subsurf=1),
    ], "forearm_" + sn)
    empty("grip_" + sn, (ex + inn * 0.035, 0.775, -0.01), "hand_" + sn)

# ---------------------------------------------------------------- legs
for s, sn in ((-1, "L"), (1, "R")):
    hx = s * HIP_X
    kx = s * (HIP_X + 0.006)
    # Thigh: loose cropped trouser, rounded at hip and knee so the joints never gap.
    part("thigh_" + sn, (hx, HIP_Y, 0), [
        loft([H(1.035, 0.048, 0.055, x=hx), H(HIP_Y, 0.080, 0.094, x=hx), H(0.86, 0.084, 0.102, x=hx),
              H(0.68, 0.080, 0.094, x=kx), H(KNEE_Y, 0.078, 0.088, x=kx), H(0.468, 0.052, 0.058, x=kx)],
             cap0=(hx, 1.05, 0), cap1=(kx, 0.452, 0), mats="trousers"),
    ], "pelvis")
    # Shin: the trouser leg balloons below the knee and is gathered into a cuff over a wrapped calf.
    wraps = [H(0.34, 0.050, 0.054, x=kx, z=0.006)]
    y = 0.31
    r = 0.054
    while y > ANKLE_Y + 0.02:
        wraps.append(H(y, r, r + 0.004, x=kx, z=0.006 * (y - ANKLE_Y) / 0.22, rzb=r + 0.012 * (y - ANKLE_Y) / 0.22))
        wraps.append(H(y - 0.034, r - 0.0065, r - 0.003, x=kx, z=0.006 * (y - ANKLE_Y) / 0.22))
        y -= 0.046
        r -= 0.0030
    wraps.append(H(ANKLE_Y - 0.01, 0.033, 0.035, x=kx))
    part("shin_" + sn, (kx, KNEE_Y, 0), [
        loft([H(0.562, 0.052, 0.058, x=kx), H(KNEE_Y, 0.078, 0.088, x=kx), H(0.44, 0.090, 0.102, x=kx),
              H(0.375, 0.096, 0.112, x=kx), H(0.335, 0.088, 0.100, x=kx), H(0.312, 0.064, 0.070, x=kx),
              H(0.292, 0.060, 0.066, x=kx), H(0.285, 0.046, 0.05, x=kx)],
             cap0=(kx, 0.578, 0), cap1=(kx, 0.30, 0),
             mats=["trousers", "trousers", "trousers", "trousers", "trousers", "under", "under"]),
        loft(wraps, mats="wrap", n=8, subsurf=0),
    ], "thigh_" + sn)
    # Foot: soft shoe from heel to ball; the toe is its own part so they can stand on tiptoe.
    part("foot_" + sn, (kx, ANKLE_Y, 0), [
        loft([Z(0.048, 0.030, 0.040, 0.036, x=kx, y=0.044, e=2.3), Z(0.0, 0.038, 0.062, 0.046, x=kx, y=0.048, e=2.3),
              Z(-0.055, 0.043, 0.036, 0.034, x=kx, y=0.036, e=2.4), Z(-0.105, 0.046, 0.027, 0.025, x=kx, y=0.027, e=2.4)],
             cap0=(kx, 0.04, 0.062), cap1=(kx, 0.027, -0.118), mats="under", n=8),
        # ankle tab: a small wing of cloth at the heel
        tube([(kx, 0.105, 0.03), (kx + s * 0.012, 0.135, 0.075), (kx + s * 0.02, 0.175, 0.12)],
             [(0.03, 0.007), (0.034, 0.007), (0.004, 0.004)], ref=(0, 1, 0.4), n=6, mats="wrap", subsurf=1),
    ], "shin_" + sn)
    part("toe_" + sn, (kx, 0.026, -0.105), [
        loft([Z(-0.092, 0.045, 0.026, 0.024, x=kx, y=0.026, e=2.4), Z(-0.14, 0.043, 0.022, 0.020, x=kx, y=0.022, e=2.4),
              Z(-0.178, 0.032, 0.016, 0.014, x=kx, y=0.016, e=2.3)],
             cap0=(kx, 0.026, -0.08), cap1=(kx, 0.013, -0.198), mats="under", n=8),
    ], "foot_" + sn)

# ---------------------------------------------------------------- front flap (hinged)
# (The two long swallow tails of the coat are cloth simulated by the game, like the scarf.)
rows = []
for k in range(6):
    t = k / 5
    y = lerp(1.085, 0.66, t)
    z = -(0.104 + 0.035 * t)
    w = lerp(0.085, 0.06, t)
    rows.append([V((-0.02 - w, y + 0.11 * t * (1 - 0.3 * t), z + 0.022)), V((-0.02, y, z)),
                 V((-0.02 + w, y - 0.03 * t, z + 0.02))])
part("flap", (-0.02, 1.085, -0.10), [panel(rows, mat="tunic", solid=0.014)], "pelvis")

# Colour swatch so the game can read the membrane colour from the file (hidden in game).
part("swatch", (0, 1.2, 0), [ellipsoid((0, 1.2, 0), (0.01, 0.01, 0.01), "membrane", n=4, subsurf=0)], "pelvis")

tris = 0
for ob, _ in PARTS.values():
    if ob.type == "MESH":
        ob.data.calc_loop_triangles()
        tris += len(ob.data.loop_triangles)
        print("  part", ob.name, len(ob.data.loop_triangles))
print("AIR BUILD parts=%d tris=%d" % (len(PARTS), tris))

os.makedirs(os.path.dirname(OUT), exist_ok=True)
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", export_yup=True, export_apply=True,
                          export_animations=False, export_materials="EXPORT", export_normals=True,
                          export_cameras=False, export_lights=False)
print("AIR EXPORTED", OUT)

# ---------------------------------------------------------------- preview renders
if PREVIEW:
    os.makedirs(PREVIEW, exist_ok=True)
    PARTS["swatch"][0].hide_render = True
    scene.render.engine = "BLENDER_WORKBENCH"
    sh = scene.display.shading
    sh.light = "STUDIO" if "--lit" in argv else "FLAT"
    sh.color_type = "MATERIAL"
    sh.show_object_outline = True
    sh.object_outline_color = (0.08, 0.06, 0.14)
    sh.show_cavity = True
    sh.cavity_type = "BOTH"
    scene.view_settings.view_transform = "Standard"
    scene.render.resolution_x = 700
    scene.render.resolution_y = 1000
    scene.render.film_transparent = False
    world = bpy.data.worlds.new("w")
    scene.world = world
    world.color = (0.62, 0.66, 0.72)
    cam_d = bpy.data.cameras.new("cam")
    cam_d.type = "ORTHO"
    cam = bpy.data.objects.new("cam", cam_d)
    COL.objects.link(cam)
    scene.camera = cam
    views = {"front": (0, 1, 0.0), "side": (1, 0, 0.0), "back": (0, -1, 0.0), "three_quarter": (-0.75, 1, 0.25),
             "back_quarter": (0.7, -1, 0.35)}
    shots = [(n, d, V((0, 0, 0.97)), 2.15) for n, d in views.items()]
    shots.append(("head", (-0.6, 1, 0.1), V((0, 0.05, 1.62)), 0.75))
    shots.append(("head_front", (0, 1, 0.0), V((0, 0.0, 1.6)), 0.75))
    for name, d, target, scale in shots:
        cam_d.ortho_scale = scale
        cam.location = target + V(d).normalized() * 6.0
        cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
        scene.render.filepath = os.path.join(PREVIEW, "bl_%s.png" % name)
        bpy.ops.render.render(write_still=True)
    print("AIR PREVIEWS", PREVIEW)

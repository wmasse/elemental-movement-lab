# Shared kit for the skin build scripts (tools/skin_<id>_build.py). A skin is body parts for a
# hero who already exists: this reads the hero's skeleton out of the hero's .glb, so a skin script
# is only its design, and it always fits the hero as built now.
#
#   import skin_lib as S
#   S.begin("ice", PAL, "wd_")            fresh scene, materials, the hero's bones in Rig / S.J
#   H.group("torso") ... Part(...)        model as in a hero script (tools/hero_lib.py)
#   S.piece("key", "chest", pivot)        everything made next is a loose piece turned by the rig script
#   S.finish("winding_down", keep=[...])  bake, outline, export to assets/skins/<id>/<id>.glb
#
# Options after `--`:  a folder for preview pictures, --noexport
import bpy, bmesh, json, math, os, struct, sys
from math import sin, cos, pi, radians, sqrt, atan2
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import hero_lib as H
from hero_lib import V, Part, Rig

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
NOEXPORT = "--noexport" in argv
PREVIEW = next((a for a in argv if not a.startswith("--")), "")

J = {}              # bone name -> where its joint is (Blender axes: x right, y forward, z up)
HERO = [""]         # "Ice", "Fire", ...
ELEMENT = [""]
_bone = Rig.bone


def _add_bone(name, head, parent):
    if name not in Rig.at:            # (hand2() and drape() make bones the hero already has)
        _bone(name, head, parent)


PIECES = {}         # group name -> pivot


def hero_bones(element):
    """[(bone, joint position, parent)] in parent-first order, read from the hero's .glb."""
    path = os.path.join(HERE, "..", "assets", "characters", element, element + ".glb")
    with open(path, "rb") as f:
        f.read(12)
        ln, _ = struct.unpack("<II", f.read(8))
        g = json.loads(f.read(ln))
    nodes = g["nodes"]
    parent = {}
    for i, n in enumerate(nodes):
        for c in n.get("children", []):
            parent[c] = i
    joints = set(j for s in g["skins"] for j in s["joints"])
    from mathutils import Matrix, Quaternion

    def local(n):
        if "matrix" in n:
            m = n["matrix"]
            return Matrix([m[i::4] for i in range(4)])
        t = Matrix.Translation(Vector(n.get("translation", (0, 0, 0))))
        q = n.get("rotation", (0, 0, 0, 1))
        r = Quaternion((q[3], q[0], q[1], q[2])).to_matrix().to_4x4()
        s = n.get("scale", (1, 1, 1))
        return t @ r @ Matrix.Diagonal((*s, 1.0))

    world = {}

    def wm(i):
        if i not in world:
            world[i] = (wm(parent[i]) @ local(nodes[i])) if i in parent else local(nodes[i])
        return world[i]

    out = []
    done = set()

    def add(i):
        if i in done:
            return
        p = parent.get(i)
        if p in joints:
            add(p)
        done.add(i)
        w = wm(i).translation                       # glTF: y up, -z forward
        out.append((nodes[i]["name"], V(w.x, -w.z, w.y), nodes[p]["name"] if p in joints else None))
    for i in sorted(joints):
        add(i)
    hero = next(n["name"].split("_")[0] for n in nodes if "mesh" in n and "_" in n["name"])
    return hero, out


def begin(element, pal, prefix):
    H.reset()
    Rig.bone = staticmethod(_add_bone)
    PIECES.clear()
    H.make_materials(pal, prefix)
    hero, bones = hero_bones(element)
    HERO[0] = hero
    ELEMENT[0] = element
    for n, p, par in bones:
        Rig.bone(n, p, par)
        J[n] = p
    return J


def piece(name, bone, pivot):
    """Parts made after this call form a loose piece (until the next H.group): one rigid object that
    hangs on `bone` and that the skin's rig script turns about `pivot` (rig.gd: pieces["name"])."""
    g = "Rig_%s__%s" % (name, bone)
    PIECES[g] = pivot.copy()
    H.group(g)
    return bone


def finish(skin_id, hide=()):
    out = None if NOEXPORT else os.path.join(HERE, "..", "assets", "skins", skin_id, skin_id + ".glb")
    arm, _, _ = H.finish(HERO[0], None)
    for g, pivot in PIECES.items():
        for end in ("", "Hull"):
            ob = bpy.data.objects.get("%s_%s%s" % (HERO[0], g, end))
            if ob is None:
                continue
            for md in list(ob.modifiers):
                ob.modifiers.remove(md)
            ob.vertex_groups.clear()
            ob.parent = None
            for v in ob.data.vertices:
                v.co -= pivot
            ob.location = pivot
            ob.name = g + end
            ob.data.name = ob.name
    bpy.context.view_layer.update()
    if out:
        H.export(out)
        print("SIZE %.2f MB" % (os.path.getsize(out) / 1e6))
    if PREVIEW:
        os.makedirs(PREVIEW, exist_ok=True)
        H.render_previews(PREVIEW, skin_id, hide=(HERO[0] + "_Shadow",))
    return arm


# ------------------------------------------------------------------ shapes skins keep needing
def ring_sheet(part, r0, r1, z, mats, pleats=18, per=4, rows=3, amp=0.01, scallop=0.0, droop=0.0, th=0.01,
               centre=(0, 0), oval=1.0, tilt=0.0, mat_fn=None, phase=0.0):
    """A pleated disc with a hole (ruff, tutu, petals): r0 inside, r1 outside, mats = (top, underside, rim)."""
    def fn(u, v):
        a = 2 * pi * u
        r = H.lerp(r0, r1, v) * (1.0 + scallop * v * cos(a * pleats + phase))
        zz = z + amp * v * sin(a * pleats + phase) - droop * v * v + tilt * r * sin(a)
        return V(centre[0] + r * cos(a), centre[1] + r * oval * sin(a), zz)
    H.sheet(part, fn, pleats * per, rows, mats[0], mats[1], mats[2], th, V(centre[0], centre[1], z - 10.0), closed_u=True, mat_fn=mat_fn)


def lathe(part, prof, mat, axis_from, axis_to, sides=16, mat_fn=None):
    """Turned shape: prof = [(distance along the axis 0..1, radius)], from one point to another."""
    d = axis_to - axis_from
    ax = d.normalized()
    ref = V(0, 0, 1) if abs(ax.z) < 0.9 else V(0, 1, 0)
    e1 = ref.cross(ax).normalized()
    e2 = ax.cross(e1).normalized()
    bm = bmesh.new()
    rings = []
    for t, r in prof:
        c = axis_from + d * t
        rings.append([bm.verts.new(c + (e1 * cos(2 * pi * k / sides) + e2 * sin(2 * pi * k / sides)) * max(r, 0.0004)) for k in range(sides)])
    for i in range(len(rings) - 1):
        for k in range(sides):
            f = bm.faces.new((rings[i][k], rings[i][(k + 1) % sides], rings[i + 1][(k + 1) % sides], rings[i + 1][k]))
            m = mat_fn((prof[i][0] + prof[i + 1][0]) / 2) if mat_fn else None
            f.material_index = H.mi(m or mat)
    bm.faces.new(rings[0][::-1]).material_index = H.mi(mat)
    bm.faces.new(rings[-1]).material_index = H.mi(mat)
    part.merge(bm)


def torus(part, c, r, t, mat, normal=None, sides=24, sec=8, squash=1.0, arc=None):
    """Ring of radius r and thickness t round `normal`."""
    n = (normal or V(0, 1, 0)).normalized()
    ref = V(0, 0, 1) if abs(n.z) < 0.9 else V(1, 0, 0)
    e1 = ref.cross(n).normalized()
    e2 = n.cross(e1).normalized()
    a0, a1 = arc or (0.0, 2 * pi)
    closed = arc is None
    bm = bmesh.new()
    rings = []
    cnt = sides if closed else sides + 1
    for i in range(cnt):
        a = a0 + (a1 - a0) * i / sides
        d = e1 * cos(a) + e2 * sin(a) * squash
        o = c + d * r
        dn = d.normalized()
        rings.append([bm.verts.new(o + (dn * cos(2 * pi * k / sec) + n * sin(2 * pi * k / sec)) * t) for k in range(sec)])
    for i in range(sides):
        A, B = rings[i], rings[(i + 1) % cnt]
        for k in range(sec):
            f = bm.faces.new((A[k], A[(k + 1) % sec], B[(k + 1) % sec], B[k]))
            f.material_index = H.mi(mat)
    if not closed:
        for R in (rings[0], rings[-1]):
            bm.faces.new(R).material_index = H.mi(mat)
    part.merge(bm)


def line_on(part, pts, w, mat, place, h=0.002):
    """A painted line (crack, seam, lash) through 2D points [(x, z), ...] on a surface:
    place(x, z, height) -> world point. w = half width, tapering to both ends."""
    n = len(pts)
    left, right = [], []
    for i, (x, z) in enumerate(pts):
        xa, za = pts[max(i - 1, 0)]
        xb, zb = pts[min(i + 1, n - 1)]
        dx, dz = xb - xa, zb - za
        ln = max(math.hypot(dx, dz), 1e-6)
        k = w * (0.35 if i in (0, n - 1) else 1.0)
        left.append((x - dz / ln * k, z + dx / ln * k))
        right.append((x + dz / ln * k, z - dx / ln * k))
    bm = bmesh.new()
    top = [[bm.verts.new(place(x, z, h)) for x, z in side] for side in (left, right)]
    low = [[bm.verts.new(place(x, z, -0.003)) for x, z in side] for side in (left, right)]
    m = H.mi(mat)
    for i in range(n - 1):
        for a, b in ((top[0], top[1]), (low[1], low[0]), (top[1], low[1]), (low[0], top[0])):
            bm.faces.new((a[i], a[i + 1], b[i + 1], b[i])).material_index = m
    bm.faces.new((top[0][0], top[1][0], low[1][0], low[0][0])).material_index = m
    bm.faces.new((top[0][-1], low[0][-1], low[1][-1], top[1][-1])).material_index = m
    part.merge(bm)

# The longshot, "Quill": a long bolt-action. Two blades leave the receiver and close on the barrel like a
# nib; between them, round the barrel, runs the ink. Skeleton stock, big sight, a bolt that really opens.
#   blender -b -P tools/weapon_longshot_build.py [-- --preview <folder> [view,view,...]]   -> assets/weapons/longshot.glb
#
# Lengths here are MILLIMETRES (add() turns them into metres): x = right, y = where it shoots,
# z = up, the middle of the grip at the origin, the bore at z = 96.
#
# How a piece is made: an outline with a width (slab: in two steps, so that it has broad planes), a turned
# piece (lathe) or a grip (loft); cut() takes windows, ports and grooves out of it; add() bevels its edges,
# paints it and hangs it on a bone. Only the middle of a bevel counts as an edge in the vertex colour (see
# hero_lib.py for the channels): a thin worn line, and the planes beside it stay calm.
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import hero_lib as H
from hero_lib import V, bmesh
import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

# neutral greys: the game's shade is blue already, and blue paint under it turns the whole gun navy
PAL = {"frame": "#36363d", "steel_gun": "#71757e", "steel": "#c2c9d4", "brass": "#c98a3a", "bone": "#8b5b40",
       "dark": "#1a1920", "frame_lens": "#4b3f86", "steel_shine": "#e6eef8", "glass": "#38a3e8"}
OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "assets", "weapons", "longshot.glb")
BORE = 96.0
SIGHT = 178.0

H.reset()
H.make_materials(PAL)
H.group("gun")
H.Rig.bone("root", V(0, 0, 0), None)
for name, at in [("bolt", (0, -0.070, 0.096)), ("mag", (0, 0.124, 0.040)), ("trigger", (0, 0.050, 0.050)),
                 ("muzzle", (0, 0.784, 0.096)), ("eject", (0.026, 0.040, 0.106)), ("support", (0, 0.290, 0.030)),
                 ("sight", (0, -0.118, 0.178))]:
    H.Rig.bone(name, V(*at), "root")
mi = H.mi


# ---------------------------------------------------------------- shapes (bmesh, in mm)
def area(pts):
    return 0.5 * sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(pts, pts[1:] + pts[:1]))


def inset(pts, d, thin=None):
    """The outline moved inward by d, corners kept. thin(y) -> share of d, for a piece that runs out into a tip:
    an inset wider than half the piece crosses itself."""
    s = 1.0 if area(pts) > 0 else -1.0
    out = []
    n = len(pts)
    for i in range(n):
        p, q, r = Vector(pts[i - 1]), Vector(pts[i]), Vector(pts[(i + 1) % n])
        a, b = (q - p).normalized(), (r - q).normalized()
        na, nb = Vector((-a.y, a.x)) * s, Vector((-b.y, b.x)) * s
        m = (na + nb)
        m = m / max(m.dot(na), 0.35)
        k = d * (thin(q.x) if thin else 1.0)
        out.append((q.x + m.x * k, q.y + m.y * k))
    return out


def rnd(pts, steps=3):
    """Points with a third number have their corner rounded by that radius."""
    out = []
    n = len(pts)
    for i in range(n):
        q = Vector(pts[i][:2])
        r = pts[i][2] if len(pts[i]) > 2 else 0.0
        if r <= 0:
            out.append((q.x, q.y))
            continue
        p, s = Vector(pts[i - 1][:2]), Vector(pts[(i + 1) % n][:2])
        a, b = (p - q).normalized(), (s - q).normalized()
        half = math.acos(max(-1.0, min(1.0, a.dot(b)))) / 2
        t = min(r / max(math.tan(half), 0.05), (p - q).length * 0.49, (s - q).length * 0.49)
        p0, p1 = q + a * t, q + b * t
        for k in range(steps + 1):
            u = k / steps
            c = p0 * (1 - u) ** 2 + q * 2 * u * (1 - u) + p1 * u * u
            out.append((c.x, c.y))
    return out


def stack(rings, mat, close=True):
    """Skin over rings of points (each the same number), with a cap at both ends."""
    bm = bmesh.new()
    vs = [[bm.verts.new(V(*p)) for p in r] for r in rings]
    n = len(rings[0])
    for a, b in zip(vs, vs[1:]):
        for i in range(n):
            j = (i + 1) % n
            bm.faces.new((a[i], a[j], b[j], b[i]))
    if close:
        bm.faces.new(vs[0][::-1])
        bm.faces.new(vs[-1])
    for f in bm.faces:
        f.material_index = mi(mat)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return bm


def slab(outline, layers, mat, x=0.0, taper=None, thin=None):
    """Side outline [(y, z), ...] with a width. layers = [(inset, half width), ...] from the middle outward:
    [(0, 12), (5, 18)] has a broad facet all round its edge. taper(y, z) scales the width."""
    rings = []
    for s, rows in ((-1, layers[::-1]), (1, layers)):
        for d, w in rows:
            rings.append([(x + s * w * (taper(y, z) if taper else 1.0), y, z) for y, z in (inset(outline, d, thin) if d else outline)])
    return stack(rings, mat)


def across(outline, y0, y1, mat, slant=0.0):
    """Outline [(x, z), ...] as seen from the front, drawn from y0 to y1; slant = mm forward per mm up."""
    return stack([[(x, y + slant * (z - BORE), z) for x, z in outline] for y in (y0, y1)], mat)


def lathe(prof, mat, c=(0.0, BORE), axis="y", sides=16, shape=None, turn=0.0):
    """Turned piece: prof = [(along, radius[, material of the step that ends here]), ...].
    axis y: c = (x, z). axis x: c = (y, z). axis z: c = (x, y). shape(k, along) scales single corners (flutes, knurls)."""
    rings = []
    for st in prof:
        ring = []
        for k in range(sides):
            a = 2 * math.pi * k / sides + turn
            r = st[1] * (shape(k, st[0]) if shape else 1.0)
            u, w = r * math.cos(a), r * math.sin(a)
            ring.append({"y": (c[0] + u, st[0], c[1] + w), "x": (st[0], c[0] + u, c[1] + w), "z": (c[0] + u, c[1] + w, st[0])}[axis])
        rings.append(ring)
    bm = stack(rings, mat)
    bm.faces.ensure_lookup_table()
    for i, st in enumerate(prof[1:]):
        if len(st) > 2:
            for k in range(sides):
                bm.faces[i * sides + k].material_index = mi(st[2])
    if len(prof[-1]) > 2:
        bm.faces[-1].material_index = mi(prof[-1][2])
    return bm


def block(x0, x1, y0, y1, z0, z1, mat="dark", slant=0.0):
    """slant = mm forward per mm up."""
    return stack([[(x, y0 + slant * (z0 - BORE), z0), (x, y1 + slant * (z0 - BORE), z0), (x, y1 + slant * (z1 - BORE), z1),
                   (x, y0 + slant * (z1 - BORE), z1)] for x in (x0, x1)], mat)


def join(*bms):
    out = bms[0]
    for b in bms[1:]:
        me = bpy.data.meshes.new("t")
        b.to_mesh(me)
        b.free()
        out.from_mesh(me)
        bpy.data.meshes.remove(me)
    return out


def obj(bm):
    me = bpy.data.meshes.new("t")
    bm.to_mesh(me)
    bm.free()
    for m in H._MAT_OBJS[:-1]:
        me.materials.append(m)
    ob = bpy.data.objects.new("t", me)
    bpy.context.scene.collection.objects.link(ob)
    return ob


WHOLE = [None, None]


def cut(bm, *tools):
    """Takes the tools out of bm. The new walls keep the tool's material. The outline is drawn round the piece
    as it was before its last cut(): a small groove needs no line, a window goes into a cut() of its own first."""
    WHOLE[1] = bm.copy()
    ob = obj(bm)
    for t in tools:
        tob = obj(t)
        md = ob.modifiers.new("cut", 'BOOLEAN')
        md.operation = 'DIFFERENCE'
        md.solver = 'EXACT'
        md.object = tob
        dg = bpy.context.evaluated_depsgraph_get()
        me = bpy.data.meshes.new_from_object(ob.evaluated_get(dg), depsgraph=dg)
        ob.modifiers.clear()
        bpy.data.objects.remove(tob)
        if len(me.polygons) < 4:          # the solver gives nothing back for an outline that crosses itself
            print("LONGSHOT: A CUT FAILED, left out; line", sys._getframe(1).f_lineno)
            bpy.data.meshes.remove(me)
        else:
            ob.data = me
    out = bmesh.new()
    out.from_mesh(ob.data)
    bpy.data.objects.remove(ob)
    bmesh.ops.remove_doubles(out, verts=out.verts[:], dist=0.02)
    bmesh.ops.dissolve_limit(out, angle_limit=math.radians(0.6), verts=out.verts[:], edges=out.edges[:], delimit={'MATERIAL'})
    WHOLE[0] = out
    return out


# ---------------------------------------------------------------- finishing a piece
SHELLS = []                 # (bmesh, bone, weight): what the outline and the shadow are made of
BURY = [None]               # the gun without its moving parts, to ask what lies inside it


def rubbed(c):
    """0..1, c in mm: where hands and holsters have been. Runs of bright edge, and quiet ones between them."""
    w = math.sin(c.y * 0.071 + 1.3) + 0.7 * math.sin(c.y * 0.173 + c.z * 0.11) + 0.5 * math.sin(c.z * 0.19 + c.x * 0.3)
    return H.smooth(-1.1, 1.5, w)


def plain(bm, simple):
    """bm gets its outline and shadow from a simpler shape."""
    WHOLE[:] = [bm, simple]
    return bm


def add(bm, bone="root", bevel=1.2, line=0.0, edge=1.0, wear=0.6, slices=(), paint=None, limit=27.0, sharp=27.0, where=None, ao=1.0):
    """bevel mm; line = weight of the outline (0 none); edge = strength of the worn line on the bevels, wear =
    how much it comes and goes; slices = [(axis, [places])]: more points, for paint and wear to lie on.
    limit: outer corners sharper than this many degrees get the bevel (where(co) = only there). Every other
    edge sharper than `sharp` is a clean crease: a bevel in a groove costs much and shows nothing."""
    if line > 0:
        sh = WHOLE[1] if WHOLE[0] is bm else bm.copy()
        black = [f for f in sh.faces if f.material_index == mi("dark")]
        if len(black) < len(sh.faces):                       # no line inside a hollow
            bmesh.ops.delete(sh, geom=black, context='FACES')
        bmesh.ops.remove_doubles(sh, verts=sh.verts[:], dist=0.05)
        SHELLS.append((sh, bone, line))
    lay = bm.verts.layers.float.new("worn")
    mov = bm.verts.layers.float.new("mov")
    bev = bm.faces.layers.int.new("bev")
    bm.normal_update()
    black = mi("dark")
    own = any(f.material_index != black for f in bm.faces)
    es = []
    for e in bm.edges:
        if len(e.link_faces) != 2:
            continue
        a = math.degrees(e.calc_face_angle(0))
        wall = own and any(f.material_index == black for f in e.link_faces)
        if bevel > 0 and a > limit and e.is_convex and not wall and (where is None or all(where(v.co) for v in e.verts)):
            es.append(e)
        elif a > sharp:
            e.smooth = False
    if es:
        new = set(bmesh.ops.bevel(bm, geom=es, offset=bevel, offset_type='OFFSET', segments=2, profile=0.5, affect='EDGES',
                                  clamp_overlap=True, loop_slide=True, material=-1, miter_outer='SHARP')["faces"])
        bm.normal_update()
        for f in new:
            f[bev] = 1
        for v in bm.verts:
            if v.link_faces and all(f in new for f in v.link_faces):
                v[lay] = edge
    for axis, places in slices:
        no = V(*[1.0 if "xyz"[i] == axis else 0.0 for i in range(3)])
        for at in places:
            bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], dist=0.01, plane_co=no * at, plane_no=no)
    for v in bm.verts:
        v[mov] = 0.0 if bone == "root" else 1.0
        if v[lay] > 0:
            v[lay] *= 1.0 - wear * (1.0 - rubbed(v.co))
        v.co = v.co * 0.001
    p = H.Part("p%d" % len(H.Part.all), bone, line=line, ao=ao, paint=(lambda co, f=paint: f(co * 1000.0)) if paint else None)
    me = bpy.data.meshes.new("t")
    bm.to_mesh(me)
    bm.free()
    p.add_mesh(me)
    if "--count" in sys.argv:
        print("  %5d tris  line %d  %s" % (sum(len(q.vertices) - 2 for q in me.polygons), bool(line), sys._getframe(1).f_lineno))
    bpy.data.meshes.remove(me)
    return p


ROUND = [V(x, y, z).normalized() for x, y, z in [(1, .13, .21), (-1, .22, .17), (.11, .31, 1), (-.23, .14, -1), (.7, -.4, .9), (-.6, .37, -.8), (.5, .6, -.7)]]


def inside(p):
    """Is this point (m) within a piece of the gun? Going out from there, one leaves more pieces than one enters."""
    n = 0
    for i, d in enumerate(ROUND):
        at, deep = p, 0
        for _ in range(60):
            hit = BURY[0].ray_cast(at, d)
            if hit[0] is None:
                break
            deep += 1 if hit[1].dot(d) > 0 else -1
            at = hit[0] + d * 0.00001
        if deep > 0:
            n += 1
        elif i - n >= 1:
            return False
    return True


def buried(pts, normal, out):
    """A face nobody can ever see: all of it, `out` metres in front of it, lies within other pieces."""
    k = len(pts)
    mid = sum(pts, V(0, 0, 0)) / k
    for p in [mid] + list(pts) + [(pts[i] + pts[i - 1]) / 2 for i in range(k)] + [(q + mid) / 2 for q in pts]:
        if not inside(p + normal * out):
            return False
    return True


def bake(me):
    """Takes the place of hero_lib's: the nooks of a gun are small, and its edges are known already.
    Also throws away what is buried in the gun: a quarter of its triangles."""
    bm = bmesh.new()
    bm.from_mesh(me)
    bm.normal_update()
    tree = BVHTree.FromBMesh(bm)
    dirs = H._hemi_dirs(40)
    whole = sum(d.z for d in dirs)
    far = 0.045
    worn = bm.verts.layers.float["worn"]
    dark = bm.verts.layers.float["dark"]
    mov = bm.verts.layers.float["mov"]
    col = bm.verts.layers.float_color["Col"]
    bm.verts.index_update()
    still = [f for f in bm.faces if f.verts[0][mov] < 0.5]
    BURY[0] = BVHTree.FromPolygons([v.co.copy() for v in bm.verts], [[v.index for v in f.verts] for f in still])
    for v in bm.verts:
        n = v.normal
        occ = 0.0
        if n.length > 1e-6:
            t = n.orthogonal().normalized()
            b = n.cross(t)
            o = v.co + n * 0.0007
            for d in dirs:
                hit = tree.ray_cast(o, t * d.x + b * d.y + n * d.z, far)
                if hit[0] is not None:
                    occ += (1.0 - hit[3] / far) * d.z
        _, g, k, _ = v[col]
        a = 1.0 - (1.0 - H.clamp01((1.0 - occ / whole) * 1.3) ** 1.25) * k          # (* 1.3: a faint shade would only make blotches)
        g = min(g * (1.0 - 0.25 * max(n.z, 0.0) + 0.25 * max(-n.z, 0.0)), 1.0)
        v[col] = (a, g, 1.0 - H.clamp01(v[dark]), 1.0 - 0.6 * v[worn] * (0.3 + 0.7 * a))
    gone = [f for f in still if buried([v.co for v in f.verts], f.normal, 0.0003)]
    print("LONGSHOT: %d of %d faces lie buried" % (len(gone), len(bm.faces)))
    bmesh.ops.delete(bm, geom=gone, context='FACES')
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context='VERTS')
    bm.to_mesh(me)
    bm.free()
    for nm in ("worn", "dark", "vary", "edgek", "mov"):
        if nm in me.attributes:
            me.attributes.remove(me.attributes[nm])


def even(me):
    """Normals: a plane keeps its own up to its very edge (or the hard highlight breaks up into patches on
    it); only the bevel turns. Round pieces are smooth. Nothing is shared across a crease."""
    bev = [0] * len(me.polygons)
    me.attributes["bev"].data.foreach_get("value", bev)
    crease = [e.use_edge_sharp for e in me.edges]
    at = [[] for _ in me.vertices]                            # vertex -> (loop, its two edges, face)
    for p in me.polygons:
        ls = list(p.loop_indices)
        for i, l in enumerate(ls):
            at[me.loops[l].vertex_index].append((l, me.loops[l].edge_index, me.loops[ls[i - 1]].edge_index, p.index))
    out = [(0.0, 0.0, 1.0)] * len(me.loops)
    for rows in at:
        left = list(rows)
        while left:
            fan = [left.pop()]
            i = 0
            while i < len(fan):
                mine = [e for e in fan[i][1:3] if not crease[e]]
                more = [q for q in left if q[1] in mine or q[2] in mine]
                left = [q for q in left if q not in more]
                fan += more
                i += 1
            planes = [q for q in fan if not bev[q[3]]] or fan
            n = V(0, 0, 0)
            for q in planes:
                n += me.polygons[q[3]].normal * me.polygons[q[3]].area
            if n.length < 1e-12:
                n = me.polygons[fan[0][3]].normal.copy()
            n.normalize()
            for q in fan:
                out[q[0]] = tuple(n)
    me.attributes.remove(me.attributes["bev"])
    me.normals_split_custom_set(out)


H.bake_ao = bake


# ---------------------------------------------------------------- paint: 0 = clean, 1 = a deep wash
def down(top, bottom, k=0.5):
    """Darker toward the underside. In a straight line: a curve would show the triangles of a large plane."""
    return lambda c: k * H.clamp01((top - c.z) / (top - bottom))


def both(*fs):
    return lambda c: max(f(c) for f in fs)


def near(y0, y1, k=0.5):
    """Darker toward y1."""
    return lambda c: k * H.smooth(y0, y1, c.y)


def every(a, b, step):
    return [a + step * i for i in range(int((b - a) / step) + 1)]


def ring(y0, y1, r, mat, c=(0.0, BORE), sides=16, crown=0.9, **k):
    """A crowned band round the barrel or the sight."""
    return add(lathe([(y0, r - crown), (y0 + crown, r), (y1 - crown, r), (y1, r - crown)], mat, c=c, sides=sides), bevel=0, sharp=50, **k)


def chip(y0, y1, z0, z1, x, hw, mat, rake=0.0, **k):
    """A small flat piece on the side of the gun."""
    return add(slab([(y0, z0), (y1, z0), (y1 + rake, z1), (y0 + rake, z1)], [(0, hw)], mat, x=x), bevel=0, **k)


def screw(x, y, z, r=3.6, mat="steel", bone="root"):
    """Hexagon socket head on the side of the gun; x's sign is the side."""
    s = 1 if x > 0 else -1
    bm = lathe([(x - s * 1.5, r), (x + s * 1.2, r), (x + s * 1.2, r * 0.52)], mat, c=(y, z), axis="x", sides=6, turn=0.4)
    bm.faces.ensure_lookup_table()
    bm.faces[-1].material_index = mi("dark")
    add(bm, bone, bevel=0)


# ================================================================ THE GUN
# ---- receiver: eight-sided, gunmetal. Cut: the port (right), the way of the bolt handle (right, behind), grooves
rec = slab([(-50, 64), (-68, 84), (-66, 112), (-48, 124), (194, 124), (212, 113), (212, 64)], [(0, 13), (7, 20.5)], "steel_gun")
rec = cut(rec, block(10.5, 40, -90, -34, 84, 140, "steel_gun"))
rec = cut(rec, block(3, 40, 4, 88, 90, 113, slant=0.25), block(4, 10.5, -90, -34, 84, 103),
          *[block(s * 19.6, s * 30, 124, 190, z, z + 2.2) for s in (-1, 1) for z in (95, 104)],
          *[block(-30, -19.6, y, y + 3.0, 88, 108, slant=0.35) for y in (-30, -22, -14)])
add(rec, bevel=1.1, line=0.42, ao=0.3, paint=lambda c: 0.5 * (124 - c.z) / 60 + 0.15 * (c.y + 60) / 270)
# the flank: a darker plate with a raked edge, screwed on
for s in (-1, 1):
    add(slab([(92, 60), (116, 87), (204, 87), (216, 76), (216, 60)], [(0, 3.4)], "frame", x=s * 19.6), bevel=1.0, line=0.25)
    screw(s * 23.0, 128, 77)
    screw(s * 23.0, 200, 77)
# left: a name plate with brass in it, and the safety; right: a wedge behind the port that throws the brass clear
chip(20, 98, 90, 104, -20.6, 1.0, "frame", rake=5)
chip(27, 62, 93.5, 100.5, -21.6, 0.8, "brass", rake=2)
for y in (70, 76, 82, 88):
    chip(y, y + 2.2, 93.5, 100.5, -21.6, 0.5, "steel", rake=2)
add(slab([(-38, 70), (-29, 67), (-14, 77), (-17, 81), (-31, 77)], [(0, 2.0)], "steel", x=-21.8), bevel=0.6)
screw(-23.6, -32, 72, 3.2, "brass")
add(slab([(-16, 90), (-1, 90), (4, 113), (-10, 113)], [(0, 2.6)], "steel_gun", x=20.8, taper=lambda y, z: 0.6 if y < -5 else 1.0), bevel=0.7)
# rail with its teeth
teeth = [(-52, 123), (-52, 129.5)]
for y in every(-46, 190, 17.0):
    teeth += [(y, 129.5), (y + 1, 126.6), (y + 6, 126.6), (y + 7, 129.5)]
teeth += [(206, 129.5), (210, 123)]
add(slab(teeth, [(0, 9.5)], "frame"), bevel=0)

# ---- chassis: the dark spine from the butt to the fore-end; hollowed behind the grip, where the web of the hand sits
add(cut(cut(slab(rnd([(-70, 82), (-120, 82), (-206, 84), (-226, 92, 16), (-346, 104), (-350, -40), (-318, -44, 8), (-292, -26, 20),
                      (-232, 30, 60), (-160, 46, 40), (-88, 56, 20), (-60, 48), (160, 42), (206, 42), (218, 52), (218, 68), (-62, 68)], 2),
                 [(0, 9), (5, 14.5)], "frame", taper=lambda y, z: 1.0 if y > -120 else 1.0 - 0.14 * H.smooth(-120, -220, y)),
            slab(rnd([(-226, 74, 14), (-326, 84, 10), (-328, 6, 8), (-300, -2, 12), (-226, 54, 16)], 2), [(0, 40)], "frame")),
        *[slab([(y, 53), (y + 34, 53), (y + 39, 61), (y + 5, 61)], [(0, 3)], "dark", x=s * 16.0) for s in (-1, 1) for y in (-4, 38)],
        *[block(s * 13.2, s * 30, -196, -104, z, z + 1.8) for s in (-1, 1) for z in (72, 62)]),
    bevel=1.3, line=0.45, limit=45, sharp=34, slices=[("y", [-180, 0])], paint=down(80, 40, 0.4))
# magazine well, a collar that stands out from the spine
well = slab([(86, 66), (82, 36), (164, 30), (164, 66)], [(0, 14), (4, 19.5)], "frame")
add(cut(well, block(-13, 13, 93, 157, 20, 50)), bevel=1.3, line=0.42, limit=45, paint=down(60, 30, 0.35))
for s in (-1, 1):
    screw(s * 19.5, 156, 56, 3.0)
# cheek rest: leather, soft all round, on a brass wheel that sets its height
add(slab(rnd([(-226, 90), (-238, 112, 8), (-260, 117, 16), (-332, 119, 14), (-342, 104)], 3), [(0, 7), (2.5, 12.5), (6, 15.0)], "bone", thin=lambda y: 1.0 - 0.5 * H.smooth(-295, -328, y)),
    bevel=0, sharp=60, line=0.4, slices=[("y", [-290])], paint=both(down(116, 94, 0.5), near(-300, -341, 0.3)))
add(lathe([(-17, 6), (-16, 7), (16, 7), (17, 6)], "brass", c=(-282, 97), axis="x", sides=14, shape=lambda k, a: 0.9 if k % 2 else 1.0), bevel=0)
# butt: brass shim, rubber pad, its ribs
chip(-355, -349, -43, 107, 0, 16, "brass", rake=5)
add(slab([(-353, 108), (-361, 110), (-367, 104), (-368, 40), (-373, -42), (-368, -49), (-357, -49)], [(0, 13), (3, 18)], "dark"),
    bevel=0.9, limit=45, line=0.45, edge=0.4)
for z in every(-32, 88, 15):
    chip(-374, -364, z, z + 7, 0, 15, "dark", rake=0.8)

# ---- grip: leather, swept back, with a swell for the palm and a hollow under the guard
rings = []
for z, y0, y1, w in [(56, -50, 22, 14.0), (44, -49, 17, 15.0), (30, -50, 13, 16.5), (12, -52, 12.0, 18.0), (-8, -57, 8, 18.8),
                     (-32, -64, 2.5, 17.6), (-56, -72, -4, 16.8), (-70, -78, -9, 17.2)]:
    loop = []
    for k in range(16):
        a = 2 * math.pi * k / 16
        c, s = math.cos(a), math.sin(a)
        e = 2 / 2.6
        yy = math.copysign(abs(c) ** e, c)
        loop.append((w * math.copysign(abs(s) ** e, s), (y0 + y1) / 2 + (y1 - y0) / 2 * yy, z + (yy * 5.0 if z < 50 else 0)))
    rings.append(loop)
add(stack(rings, "bone"), bevel=0, sharp=60, line=0.42, paint=both(down(50, -70, 0.35), lambda c: 0.55 * H.smooth(-30, -66, c.y - c.z * 0.25)))
# its steel cap; side plates with raked ribs under the fingers and the palm
add(slab([(-80, -66), (-7, -57), (-9, -68), (-16, -74), (-78, -82), (-84, -76)], [(0, 14), (3, 18.5)], "steel_gun"), bevel=1.0, limit=45, line=0.35)
for s in (-1, 1):
    add(slab([(-40, 32), (-3, 34), (-10, -43), (-54, -47)], [(0, 2.0)], "dark", x=s * 17.6), bevel=0.6, limit=60, edge=0.3)
    for k in range(6):
        z = 23 - k * 12
        lean = (z - 24) * 0.19
        add(slab([(-36 + lean, z - 2), (-7 + lean * 0.55, z + 2), (-7 + lean * 0.55, z + 7.5), (-36 + lean, z + 3.5)], [(0, 2.2), (1.3, 3.6)], "bone", x=s * 17.6),
            bevel=0, paint=down(z + 5, z - 2, 0.4))
    screw(s * 16.0, -19, 42, 3.2, "brass")


# ---- trigger and its guard
def bar(pts, th, hw, mat):
    l, r = [], []
    for i, p in enumerate(pts):
        a, b = Vector(pts[max(i - 1, 0)]), Vector(pts[min(i + 1, len(pts) - 1)])
        n = (b - a).normalized()
        l.append((p[0] - n.y * th / 2, p[1] + n.x * th / 2))
        r.append((p[0] + n.y * th / 2, p[1] - n.x * th / 2))
    return slab(l + r[::-1], [(0, hw)], mat)


add(bar([(12, 27), (22, 15), (36, 9), (66, 10), (80, 18), (88, 34), (90, 46)], 5.0, 7.5, "frame"), bevel=0.9, limit=50, sharp=40, line=0.3)
add(bar([(50, 54), (53, 42), (51, 31), (44, 21)], 5.5, 4.0, "brass"), "trigger", bevel=0.9, limit=50, sharp=40)

# ---- magazine: gunmetal, ribbed, with a foot
mag = slab([(96, 60), (154, 60), (149, 4), (92, 12)], [(0, 9), (3.5, 12.4)], "steel_gun")
add(cut(mag, *[slab([(y, 30), (y + 7, 30), (y + 5.5, 13), (y - 1.5, 13)], [(0, 3)], "dark", x=s * 12.8) for s in (-1, 1) for y in (107, 121, 135)]),
    "mag", bevel=0.9, limit=45, line=0.35, paint=down(34, 6, 0.4))
add(slab([(88, 14), (152, 5), (154, -4), (150, -8), (92, 0), (87, 6)], [(0, 10), (3, 14.5)], "frame"), "mag", bevel=1.0, limit=45, line=0.35)

# ---- the bolt: body (seen in the port), a shroud behind, and the handle. The knob hangs over the trigger, in
# reach of the hand on the grip and clear of its knuckles; it turns up through the notch in the receiver
add(lathe([(-60, 10.2), (84, 10.2), (90, 8.0)], "steel", sides=12), "bolt", bevel=0)
add(lathe([(-62, 10.2), (-62, 13.2), (-92, 13.2), (-94, 11.6), (-100, 11.6), (-102, 13.2), (-118, 12.0), (-124, 8.0)], "steel_gun", sides=16),
    "bolt", bevel=0, line=0.3, sharp=34)
add(lathe([(-129, 3.4), (-128, 4.4), (-120, 4.4)], "brass", sides=10), "bolt", bevel=0, sharp=50)
hand = [((8, -45, 95), 6.4, 7.5), ((20, -46, 91), 5.4, 7.0), ((33, -49, 84), 4.6, 6.0), ((45, -53, 77), 4.4, 5.2), ((54, -56, 72), 4.8, 5.0)]
rings = []
for i, (c, rz, ry) in enumerate(hand):
    a, b = Vector(hand[max(i - 1, 0)][0]), Vector(hand[min(i + 1, len(hand) - 1)][0])
    d = (b - a).normalized()
    u = V(0, 1, 0) - d * d.y
    u.normalize()
    w = d.cross(u)
    rings.append([tuple(Vector(c) + u * ry * math.cos(t * math.pi / 5) + w * rz * math.sin(t * math.pi / 5)) for t in range(10)])
add(stack(rings, "steel"), "bolt", bevel=0, sharp=60, line=0.25)
knob = lathe([(0, 5.0), (2, 7.4), (5, 7.4), (7, 9.5), (14, 12.0), (21, 12.0), (27, 9.6), (30, 5.5)], "brass", c=(0, 0), axis="z", sides=14)
d = V(0.84, -0.20, -0.50).normalized()
knob.transform(Matrix.Translation(V(51.5, -55.2, 73.5)) @ d.to_track_quat('Z', 'Y').to_matrix().to_4x4())
add(knob, "bolt", bevel=0, sharp=40, line=0.3)

# ---- the quill: upper and lower blade, the glass between them, the collar where they close
narrow = lambda y, z: 1.0 - 0.52 * H.smooth(230, 560, y)
add(cut(slab([(200, 123), (322, 121), (480, 112.5), (548, 108), (548, 104), (470, 107), (330, 112), (236, 114), (200, 110)], [(0, 7), (2.6, 12)], "steel_gun", taper=narrow,
             thin=lambda y: 1.0 - 0.7 * H.smooth(330, 530, y)),
        *[slab([(y, 110), (y + 26, 109), (y + 31, 126), (y + 5, 126)], [(0, 3.4)], "dark") for y in (246, 290, 334)]),
    bevel=0.9, limit=45, line=0.4, slices=[("y", [400])], paint=near(330, 540, 0.3))
low = slab(rnd([(200, 70), (212, 44, 10), (236, 38, 16), (316, 42, 30), (440, 66), (520, 84), (548, 88), (548, 92.5), (470, 84), (330, 68), (250, 66, 14), (222, 74), (208, 74)], 2),
           [(0, 10), (4, 16.5)], "frame", taper=narrow, thin=lambda y: 1.0 - 0.72 * H.smooth(320, 510, y))
add(low, bevel=1.2, limit=45, sharp=31, line=0.45, slices=[("y", [380])], paint=both(down(72, 42, 0.35), near(300, 540, 0.25)))
# where the left hand lies: leather let into the lower blade, held by a screw at either end
for s in (-1, 1):
    pad = slab([(234, 46), (318, 50), (338, 58), (324, 61), (246, 60)], [(0, 2.0), (2.2, 3.6)], "bone", x=s * 15.0, taper=lambda y, z: 1.0 - 0.25 * H.smooth(290, 340, y))
    add(cut(pad, *[block(s * 17.2, s * 30, y, y + 2.4, 40, 70, slant=0.5) for y in (268, 282, 296)]), bevel=0, paint=down(64, 46, 0.45))
    screw(s * 18.0, 250, 55, 2.8, "brass")

# the ink: three swellings of glass with the colour turning inside, and the painted glints of the glass on top
GLASS = [(214, 11.0), (218, 13.0), (262, 13.9), (303, 12.9), (312, 12.8), (352, 13.4), (391, 12.3), (400, 12.2), (446, 12.1), (504, 10.3), (512, 8.0)]


def swirl(c):
    a = math.atan2(c.z - BORE, c.x)
    return max(0.95 * H.smooth(0.1, 0.9, math.sin(a + c.y * 0.060)), 0.6 * H.smooth(BORE + 1, BORE - 11, c.z))


add(lathe(GLASS, "glass", sides=18), bevel=0, sharp=70, ao=0.5, slices=[("y", [240, 282, 332, 371, 420, 466, 485])], paint=swirl)


def glint(y0, y1, mid, half):
    """A streak of light on the glass: mid, half = where round the tube and how wide (degrees)."""
    ys = [y0] + [y for y, _ in GLASS if y0 < y < y1] + [y1]
    bm = bmesh.new()
    rows = []
    for y in ys:
        r = next(a[1] + (b[1] - a[1]) * (y - a[0]) / (b[0] - a[0]) for a, b in zip(GLASS, GLASS[1:]) if a[0] <= y <= b[0]) + 0.3
        h = half * (0.45 if y in (y0, y1) else 1.0)
        rows.append([bm.verts.new(V(r * math.cos(math.radians(g)), y, BORE + r * math.sin(math.radians(g)))) for g in (mid - h, mid + h)])
    for a, b in zip(rows, rows[1:]):
        f = bm.faces.new((a[0], a[1], b[1], b[0]))
        f.material_index = mi("steel_shine")
        f.normal_update()
        if f.normal.z < 0:
            f.normal_flip()
    add(bm, bevel=0, ao=0.0)


for g in (38, 142):
    for y0, y1 in ((234, 284), (290, 298), (320, 372), (378, 386), (408, 462), (469, 480)):
        glint(y0, y1, g, 7.0)
add(lathe([(206, 15.5), (212, 17.4), (222, 17.4), (223, 14.8), (229, 14.8), (230, 13.8)], "brass", sides=20,
          shape=lambda k, a: 0.94 if k % 4 == 0 and 211 < a < 222.5 else 1.0), bevel=0, sharp=30)
for y, r in ((304, 14.6), (392, 14.0)):                     # clasps: they hold the glass in the blades
    ring(y, y + 7, r, "brass")
    z = 62 + (y - 300) * 0.14
    add(slab([(y - 12, z), (y - 2, z), (y + 18, 114), (y + 8, 114)], [(0, 3.4)], "steel_gun"), bevel=0)
add(lathe([(500, 11.8), (504, 13.4), (516, 13.4), (517, 12.4), (525, 12.4, "brass"), (526, 14.2), (552, 13.2), (560, 10.4)], "steel", sides=16), bevel=0, sharp=24, line=0.3)

# ---- barrel: fluted, a step, then the split nib
add(plain(lathe([(540, 9.8), (574, 9.8), (580, 9.4), (662, 8.8), (668, 9.2), (700, 9.0)], "steel_gun", sides=24,
                shape=lambda k, a: (0.80 if k % 4 in (1, 2) else 1.0) if 578 < a < 665 else 1.0),
          lathe([(540, 9.8), (700, 9.0)], "steel_gun", sides=12)), bevel=0, line=0.35, sharp=30, paint=near(600, 690, 0.35))
nib = slab([(690, 87), (704, 80), (748, 78), (785, 92), (785, 100), (748, 114), (704, 112), (690, 105)], [(0, 8), (4.5, 13)], "steel")
add(cut(nib, block(-40, 40, 757, 800, 94.9, 97.1), *[block(-40, 40, y, y + 8, 84, 108, slant=0.3) for y in (712, 728, 744)],
        lathe([(700, 4.6), (800, 4.6)], "dark", sides=8)),
    bevel=0.9, limit=45, line=0.38, paint=near(735, 790, 0.75))
ring(683, 693, 10.9, "brass")

# ---- the sight: one mount, leaning forward; eyepiece, tube, saddle with three drums, a wide bell with a raked hood
mount = slab([(-26, 129), (150, 129), (158, 136), (132, 141), (146, 163), (124, 163), (104, 141), (16, 141), (4, 163), (-18, 163), (-10, 141), (-30, 136)],
             [(0, 8), (2.5, 12)], "frame")
add(mount, bevel=1.0, limit=45, line=0.35, paint=down(160, 132, 0.3))
for s in (-1, 1):
    screw(s * 12.0, 60, 135, 3.2)
for y in (-20, 122):
    add(across([(x, SIGHT + z) for x, z in [(-9, -21), (9, -21), (20, -12), (20.5, 10), (10, 21.5), (-10, 21.5), (-20.5, 10), (-20, -12)]], y, y + 26, "steel_gun"), bevel=1.3, line=0.35, limit=50)
    for s in (-1, 1):
        chip(y - 0.5, y + 26.5, SIGHT - 1.5, SIGHT + 1.5, s * 19.6, 1.0, "dark")
        screw(s * 20.3, y + 13, SIGHT + 6.3, 2.6)
tube = lathe([(-106, 15.0), (-117, 18.0, "dark"), (-119, 20.5), (-117, 23.0), (-92, 23.5), (-88, 21.0), (-66, 21.0), (-50, 16.5), (150, 16.5)], "frame", c=(0, SIGHT), sides=22)
add(tube, bevel=0.9, line=0.45, edge=0.8, paint=down(SIGHT + 6, SIGHT - 20, 0.45), limit=34, where=lambda q: q.y < -112)
add(lathe([(-86, 21.6), (-85, 22.8), (-70, 22.8), (-69, 21.6)], "steel_gun", c=(0, SIGHT), sides=20, shape=lambda k, a: 0.955 if k % 2 and -85.5 < a < -69.5 else 1.0), bevel=0, sharp=30)
add(slab([(-83, SIGHT + 5), (-72, SIGHT + 5), (-74, SIGHT + 13), (-81, SIGHT + 13)], [(0, 4.5)], "steel_gun", x=-24), bevel=0.7)
add(lathe([(-106, 15.4), (-108.5, 11.0), (-109.5, 4.0)], "frame_lens", c=(0, SIGHT), sides=16), bevel=0)
bell = lathe([(148, 16.4), (176, 30.0), (184, 31.5), (262, 32.5), (262, 28.5), (212, 27.5, "dark"), (212, 20, "dark")], "frame", c=(0, SIGHT), sides=26)
bell = cut(bell, stack([[(x, 222, SIGHT - 40), (x, 300, SIGHT - 40), (x, 300, SIGHT + 40), (x, 262, SIGHT + 40)] for x in (-60, 60)], "frame"))
WHOLE[1] = bell.copy()
add(bell, bevel=0.9, line=0.45, edge=0.9, paint=down(SIGHT + 10, SIGHT - 34, 0.45), limit=34, sharp=34)
ring(186, 193, 33.2, "brass", c=(0, SIGHT), sides=26)
add(lathe([(212, 27.4), (216, 16.0), (217.5, 4)], "frame_lens", c=(0, SIGHT), sides=20), bevel=0)
add(across([(x, SIGHT + z) for x, z in [(-12, -20), (12, -20), (22, -10), (22, 10), (12, 20), (-12, 20), (-22, 10), (-22, -10)]], 40, 84, "frame"), bevel=1.5, line=0.3, limit=50)
for axis, c, z0, tall, big in (("z", (0, 62), SIGHT + 19, 19, 1.0), ("x", (62, SIGHT), 21, 13, 0.88), ("x", (62, SIGHT), -21, 13, 0.88)):
    s = 1 if z0 > 0 else -1
    top = z0 + s * tall
    i = "xyz".index(axis)
    add(lathe([(z0, 11.5 * big), (z0 + s * 4, 11.5 * big, "brass"), (z0 + s * 4, 13.5 * big), (top, 13.5 * big), (top, 10.0 * big, "steel"), (top + s * 1.5, 9.0 * big, "frame" if axis == "z" else "steel_gun")],
              "steel_gun", c=c, axis=axis, sides=16, shape=lambda k, a, o=z0, t=tall: 0.94 if k % 2 and 3.5 < abs(a - o) < t + 0.5 else 1.0),
        bevel=0.8 if axis == "z" else 0, line=0.3 if axis == "z" else 0, edge=0.8, limit=60, sharp=34, where=lambda q, i=i, t=top: abs(q[i] - t) < 0.01)
    if axis == "z":                                          # the mark the numbers turn past
        chip(46.5, 48.5, SIGHT + 25, SIGHT + 36, 0, 0.9, "steel_shine")

# ================================================================ writing it
arm, body, _ = H.finish("Longshot", None, hull=False, shadow=False)


def low_down(bm, line):
    """What throws the shadow: the big pieces without the sight, whose shadow would lie in scraps on the receiver."""
    return line >= 0.4 and min(v.co.z for v in bm.verts) < 140


def shell(name, pick, grow, flip):
    """One mesh out of the plain pieces, before bevels: a third of the points, and nobody sees the difference."""
    vs, fs, ws, ls = [], [], [], []
    for bm, bone, line in SHELLS:
        if not pick(bm, line):
            continue
        bm.normal_update()
        seen = {}
        for f in bm.faces:
            if bone == "root" and buried([v.co * 0.001 for v in f.verts], f.normal, 0.002):
                continue
            ix = []
            for v in f.verts:
                if v not in seen:
                    seen[v] = len(vs)
                    vs.append(v.co * 0.001 + v.normal * grow)
                    ws.append(bone)
                    ls.append(min(line * (1.0 - 0.25 * max(v.normal.z, 0.0) + 0.3 * max(-v.normal.z, 0.0)), 1.0))
                ix.append(seen[v])
            fs.append(ix[::-1] if flip else ix)
    m2 = bpy.data.meshes.new(name)
    m2.from_pydata(vs, [], fs)
    m2.polygons.foreach_set("use_smooth", [True] * len(fs))
    m2.materials.append(H._MAT_OBJS[-1])
    ob = bpy.data.objects.new(name, m2)
    bpy.context.scene.collection.objects.link(ob)
    for b in sorted(set(ws)):
        ob.vertex_groups.new(name=b).add([i for i, x in enumerate(ws) if x == b], 1.0, 'REPLACE')
    if flip:
        ca = m2.color_attributes.new("Col", 'FLOAT_COLOR', 'POINT')
        ca.data.foreach_set("color", [x for l in ls for x in (1.0, l, 1.0, 1.0)])
        m2.color_attributes.active_color = ca
    return ob


hull = shell("Longshot_gunHull", lambda b, l: True, 0.0, True)
dark = shell("Longshot_Shadow", low_down, -0.003, False)
dec = dark.modifiers.new("dec", 'DECIMATE')
dec.ratio = 0.3
H._apply_keep_groups(dark)
dark.data.name = "Longshot_Shadow"
for ob in (hull, dark):
    ob.modifiers.new("Armature", 'ARMATURE').object = arm
    ob.parent = arm
even(body.data)
body.data.color_attributes.active_color = body.data.color_attributes["Col"]
H.export(OUT)
from weapon_lib2 import pack              # (here, not above: nothing else of that kit is used)
pack("longshot", OUT)
tris = sum(len(p.vertices) - 2 for p in body.data.polygons)
htris = sum(len(p.vertices) - 2 for p in hull.data.polygons)
ys = [v.co.y for v in body.data.vertices]
stris = sum(len(p.vertices) - 2 for p in dark.data.polygons)
print("LONGSHOT: %d tris + %d outline + %d shadow = %d, %.0f KB, %.3f m long" % (tris, htris, stris, tris + htris + stris, os.path.getsize(OUT) / 1024.0, max(ys) - min(ys)))
if tris + htris + stris > 15000 or os.path.getsize(OUT) > 900 * 1024:
    print("LONGSHOT: OVER THE LIMIT (15000 triangles, 900 KB); --count lists the pieces")


# ---------------------------------------------------------------- pictures: the game's wash, in Blender
def preview(folder, which):
    os.makedirs(folder, exist_ok=True)
    sc = bpy.context.scene
    sc.render.engine = next(e for e in ('BLENDER_EEVEE', 'BLENDER_EEVEE_NEXT') if e in sc.render.bl_rna.properties['engine'].enum_items)
    sc.view_settings.view_transform = 'Standard'
    tint = (0.355, 0.406, 0.71, 1)
    for m in body.data.materials:
        nt = m.node_tree
        alb = tuple(next(n for n in nt.nodes if n.type == 'BSDF_PRINCIPLED').inputs['Base Color'].default_value)
        nt.nodes.clear()
        N, L = nt.nodes.new, nt.links.new

        def mix(kind, a, b, f=1.0):
            n = N('ShaderNodeMix')
            n.data_type = 'RGBA'
            n.blend_type = kind
            n.clamp_result = False
            for sock, val in ((n.inputs[0], f), (n.inputs[6], a), (n.inputs[7], b)):
                if hasattr(val, 'links'):
                    L(val, sock)
                else:
                    sock.default_value = val
            return n.outputs[2]

        def calc(op, a, b):
            n = N('ShaderNodeMath')
            n.operation = op
            n.use_clamp = True
            for sock, val in ((n.inputs[0], a), (n.inputs[1], b)):
                if hasattr(val, 'links'):
                    L(val, sock)
                else:
                    sock.default_value = val
            return n.outputs[0]

        def ramp(src, stops):
            r = N('ShaderNodeValToRGB')
            while len(r.color_ramp.elements) < len(stops):
                r.color_ramp.elements.new(0.5)
            for e, (p, v) in zip(r.color_ramp.elements, stops):
                e.position = p
                e.color = (v, v, v, 1)
            L(src, r.inputs[0])
            return r.outputs[0]
        vc = N('ShaderNodeVertexColor')
        vc.layer_name = "Col"
        sep = N('ShaderNodeSeparateColor')
        L(vc.outputs[0], sep.inputs[0])
        ao, pa, ed = sep.outputs[0], sep.outputs[2], vc.outputs[1]
        glass = m.name == "glass"
        col = mix('MULTIPLY', alb, (0.28, 0.30, 0.61, 1), calc('MULTIPLY', calc('SUBTRACT', 1.0, ao), 0.25 if glass else 0.55))
        col = mix('MULTIPLY', col, (0.33, 0.34, 0.64, 1), calc('MULTIPLY', calc('SUBTRACT', 1.0, pa), 0.85))
        d = N('ShaderNodeBsdfDiffuse')
        d.inputs[0].default_value = (1, 1, 1, 1)
        s2 = N('ShaderNodeShaderToRGB')
        L(d.outputs[0], s2.inputs[0])
        lit = calc('SUBTRACT', s2.outputs[0], calc('MULTIPLY', calc('SUBTRACT', 1.0, ao), 0.5))
        lit = ramp(lit, [(0.0, 0.0), (0.05, 0.5), (0.43, 0.5), (0.50, 1.0)])
        out = mix('MULTIPLY', col, mix('MIX', tint, (1, 1, 1, 1), lit))
        g = N('ShaderNodeBsdfAnisotropic') if False else N('ShaderNodeBsdfGlossy')
        g.inputs['Roughness'].default_value = 0.32
        s3 = N('ShaderNodeShaderToRGB')
        L(g.outputs[0], s3.inputs[0])
        k = {"frame": 0.30, "steel_gun": 0.5, "steel": 0.55, "brass": 0.65, "dark": 0.15, "bone": 0.1, "glass": 0.8, "frame_lens": 0.4, "steel_shine": 0.0}[m.name]
        out = mix('ADD', out, mix('MULTIPLY', (1, 1, 1, 1), ramp(s3.outputs[0], [(0.45, 0.0), (0.55, 1.0)])), k * 0.6)
        out = mix('ADD', out, (0.75, 0.72, 0.95, 1) if m.name != "brass" else (1, 0.9, 0.7, 1),
                  calc('MULTIPLY', calc('SUBTRACT', 1.0, ed), 0.7 * (0.6 if m.name in ("frame", "steel_gun", "steel", "brass") else 0.3)))
        if glass:
            out = mix('ADD', out, alb, 0.25)
        em = N('ShaderNodeEmission')
        L(out, em.inputs[0])
        o = N('ShaderNodeOutputMaterial')
        L(em.outputs[0], o.inputs[0])
    ink = H._MAT_OBJS[-1]
    ink.node_tree.nodes.clear()
    e = ink.node_tree.nodes.new('ShaderNodeEmission')
    e.inputs[0].default_value = (0.015, 0.011, 0.047, 1)
    o = ink.node_tree.nodes.new('ShaderNodeOutputMaterial')
    ink.node_tree.links.new(e.outputs[0], o.inputs[0])
    ink.use_backface_culling = True
    cl = hull.data.color_attributes["Col"].data
    nn = [v.normal.copy() for v in hull.data.vertices]
    for v in hull.data.vertices:
        v.co -= nn[v.index] * 0.0032 * 2 * cl[v.index].color[1]
    dark.visible_camera = False                  # as in the game: this copy alone throws the shadow
    body.visible_shadow = False
    hull.visible_shadow = False
    w = bpy.data.worlds.new("w")
    w.use_nodes = True
    bg = next(n for n in w.node_tree.nodes if n.type == 'BACKGROUND')
    bg.inputs[0].default_value = (0.72, 0.70, 0.64, 1)
    lp = w.node_tree.nodes.new('ShaderNodeLightPath')        # paper for the eye, no light from it
    w.node_tree.links.new(lp.outputs[0], bg.inputs[1])
    sc.world = w
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", 'SUN'))
    sun.data.energy = 3.1
    sun.data.angle = 0.0
    sun.rotation_euler = V(0.5, 0.35, -0.8).to_track_quat('-Z', 'Y').to_euler()
    sc.collection.objects.link(sun)
    # light comes from the camera's upper left in every picture: the sun turns with it
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    sc.collection.objects.link(cam)
    sc.camera = cam
    cam.data.clip_start = 0.01
    eye = (-0.25, -0.44, 0.30)
    views = {
        "hero": ((-1.25, 1.10, 0.62), (0, 0.22, 0.055), 62, (1900, 1000)),
        "side": ((3.9, 0.205, 0.07), (0, 0.205, 0.07), 115, (1900, 620)),
        "left": ((-3.9, 0.205, 0.07), (0, 0.205, 0.07), 115, (1900, 620)),
        "first": (eye, (eye[0], 1.0, eye[2]), 18, (1600, 900)),
        "action": ((0.42, -0.30, 0.30), (0, 0.02, 0.09), 50, (1500, 1000)),
        "quill": ((-0.55, 0.62, 0.30), (0, 0.40, 0.09), 50, (1500, 1000)),
        "open": ((0.42, -0.34, 0.34), (0, -0.02, 0.09), 46, (960, 640)),       # the bolt up and back, as weapon_view.gd moves it
        "ink": ((-0.30, 0.42, 0.22), (0, 0.36, 0.09), 50, (960, 540)),
        "rear": ((-0.55, -0.85, 0.42), (0, -0.05, 0.05), 50, (1500, 1000)),
        "far": ((1.6, -3.6, 0.9), (0, 0.2, 0.05), 35, (900, 500)),
        "black": ((3.9, 0.205, 0.07), (0, 0.205, 0.07), 115, (1300, 430)),
    }
    for vn in [v for v in (which or views) if v in views]:
        at, to, lens, res = views[vn]
        cam.location = at
        cam.rotation_euler = (V(*to) - V(*at)).to_track_quat('-Z', 'Y').to_euler()
        cam.data.lens = lens
        q = cam.rotation_euler.to_matrix()
        sun.rotation_euler = (q @ V(0.45, -0.75, -0.62)).to_track_quat('-Z', 'Y').to_euler()
        sc.render.resolution_x, sc.render.resolution_y = (n * 960 // res[0] for n in res)        # small: it runs beside a game
        sc.render.filepath = os.path.join(folder, "longshot_%s.png" % vn)
        if vn == "black":
            for m in body.data.materials:
                nt = m.node_tree
                em = next(n for n in nt.nodes if n.type == 'EMISSION')
                for l in list(em.inputs[0].links):
                    nt.links.remove(l)
                em.inputs[0].default_value = (0, 0, 0, 1)
        b = arm.pose.bones["bolt"]
        rest = b.bone.matrix_local.to_3x3().inverted()
        b.location = rest @ V(0, -0.090 if vn == "open" else 0.0, 0)
        b.rotation_mode = 'QUATERNION'
        b.rotation_quaternion = (1, 0, 0, 0)
        if vn == "open":
            H.pose(arm, [("bolt", (0, -1, 0), math.degrees(1.05))])
        bpy.context.view_layer.update()
        bpy.ops.render.render(write_still=True)


if "--preview" in sys.argv:
    i = sys.argv.index("--preview")
    preview(sys.argv[i + 1], sys.argv[i + 2].split(",") if len(sys.argv) > i + 2 else None)

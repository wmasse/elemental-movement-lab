# Hard-surface kit for the guns (second generation: real bevels, cuts, painted light).
# Used by tools/weapon_<id>_build.py. Needs only Blender; nothing of hero_lib or weapon_lib.
#
#     from weapon_lib2 import *
#     start([("slide", (0, 0, .08), None), ("muzzle", (0, .18, .078), None), ...])   "root" is made here
#     s = form("slide", "gunmetal", side=[(y, z), ...], front=[(x, z), ...])   the meeting of two (or three) drawings
#     s.cut(pr_x([(y, z), ...], -0.02, 0.02))                  panel cuts, ports, grooves: any solid
#     s.add(...)                                               weld another solid on
#     s.bevel = 0.0012                                         every edge over 25 degrees is chamfered
#     screw("root", (0.015, -0.03, 0.05), 0.0035)
#     ink_tube("root", 0.06, 0.15, 0.012, 0.044)
#     finish("sidearm")           bevels, paints, outlines, exports assets/weapons/<id>.glb
#     studio("sidearm")           pictures, when the command line has   -- --preview <folder> [--fast] [--only hero,fp]
#
# Space (Blender): x = right, y = where it shoots, z = up, metres, the middle of the grip at the origin.
# A solid is a closed bmesh. Makers: pr_x (drawn from the side), pr_y (drawn from the front), pr_z (from
# above), lathe_y / lathe_x / lathe_ax, rounded(), bar(). All return a new solid to form, cut or add with.
#
# What finish() paints into vertex colour "Col", per face corner, so that planes stay crisp:
#   R occlusion (rays over AO_DIST), G outline weight (on the Hull), B painted form light (1 none, lower =
#   darker: under-sides, the lower part of each piece, grime in the nooks), A edge wear (lower = worn: bevels
#   only, patchy, more on top, in front and where hands rub).
# Helpers here are shared by four builds: add new ones, do not change what an existing one does.
import bpy, bmesh, math, os, sys, random
from math import sin, cos, pi, radians
from mathutils import Vector, Matrix, noise
from mathutils.bvhtree import BVHTree

OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "assets", "weapons")
PAL = {"steel": "#a7b0bf", "gunmetal": "#3b404c", "polymer": "#2b2a31", "grip": "#4a3029",
       "brass": "#b67d38", "dark": "#0e0d13", "lens": "#1c2733", "glass": "#2f9bea"}
AO_DIST = 0.035
LIMIT_KB, LIMIT_TRIS = 900, 15000

PIECES = []
BONES = []
_MATS = {}
_LAST = {}


def V(x, y, z):
    return Vector((x, y, z))


def clamp01(x):
    return min(max(x, 0.0), 1.0)


def smooth(a, b, x):
    t = clamp01((x - a) / (b - a))
    return t * t * (3 - 2 * t)


def start(bones, pal=None):
    """bones: [(name, (x, y, z), parent or None), ...]. pal: changes to PAL for this gun."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    del PIECES[:]
    del BONES[:]
    _MATS.clear()
    BONES.append(("root", V(0, 0, 0), None))
    for n, at, parent in bones:
        BONES.append((n, V(*at), parent or "root"))
    for n, hexv in {**PAL, **(pal or {})}.items():
        h = hexv.lstrip("#")
        c = [int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4)]
        c = [v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4 for v in c]
        m = bpy.data.materials.new(n)
        m.diffuse_color = (*c, 1.0)
        m.use_nodes = True
        b = next(k for k in m.node_tree.nodes if k.type == 'BSDF_PRINCIPLED')
        b.inputs["Base Color"].default_value = (*c, 1.0)
        b.inputs["Roughness"].default_value = 0.5
        _MATS[n] = m


# ---------------------------------------------------------------- solids
def _hull_of(rings, caps=True):
    """Closed solid through rings of equally many points."""
    bm = bmesh.new()
    vs = [[bm.verts.new(p) for p in r] for r in rings]
    n = len(rings[0])
    for a, b in zip(vs, vs[1:]):
        for i in range(n):
            j = (i + 1) % n
            bm.faces.new((a[i], a[j], b[j], b[i]))
    bm.faces.new(vs[0][::-1])
    bm.faces.new(vs[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return bm


def pr_x(pts, x0, x1):
    """Drawn from the side: [(y, z), ...], from x0 to x1."""
    return _hull_of([[V(x0, y, z) for y, z in pts], [V(x1, y, z) for y, z in pts]])


def pr_y(pts, y0, y1, scale1=1.0, at=(0, 0)):
    """Drawn from the front: [(x, z), ...], from y0 to y1; the far end scaled by scale1 round `at`."""
    e = [(at[0] + (x - at[0]) * scale1, at[1] + (z - at[1]) * scale1) for x, z in pts]
    return _hull_of([[V(x, y0, z) for x, z in pts], [V(x, y1, z) for x, z in e]])


def pr_z(pts, z0, z1):
    """Drawn from above: [(x, y), ...], from z0 to z1."""
    return _hull_of([[V(x, y, z0) for x, y in pts], [V(x, y, z1) for x, y in pts]])


def loft(rings):
    """Through any rings of equally many (x, y, z) points: shaped grips, tapered barrels."""
    return _hull_of([[V(*p) for p in r] for r in rings])


def lathe_ax(prof, origin, axis, sides=24, turn=0.0):
    """Round solid on any axis. prof = [(along, radius), ...]; radius above 0."""
    ax = Vector(axis).normalized()
    u = ax.orthogonal().normalized()
    w = ax.cross(u)
    o = Vector(origin)
    return _hull_of([[o + ax * s + (u * cos(2 * pi * k / sides + turn) + w * sin(2 * pi * k / sides + turn)) * r
                      for k in range(sides)] for s, r in prof])


def lathe_y(prof, x=0.0, z=0.0, sides=24, turn=0.0):
    return lathe_ax(prof, (x, 0, z), (0, 1, 0), sides, turn)


def lathe_x(prof, y=0.0, z=0.0, sides=20, turn=0.0):
    return lathe_ax(prof, (0, y, z), (1, 0, 0), sides, turn)


def bar(pts, th, hw, x=0.0):
    """A flat bar bent along [(y, z) or (y, z, thickness), ...] in the side view: guards, skeleton parts."""
    left, right = [], []
    for i, p in enumerate(pts):
        a, b = pts[max(i - 1, 0)], pts[min(i + 1, len(pts) - 1)]
        d = Vector((b[0] - a[0], b[1] - a[1])).normalized()
        t = (p[2] if len(p) > 2 else th) / 2
        left.append((p[0] - d.y * t, p[1] + d.x * t))
        right.append((p[0] + d.y * t, p[1] - d.x * t))
    return pr_x(left + right[::-1], x - hw, x + hw)


def rounded(pts, r, seg=3):
    """A drawing with its corners rounded: [(a, b), ...] -> [(a, b), ...]. r: one radius or one per corner."""
    out = []
    n = len(pts)
    for i in range(n):
        p = Vector(pts[i])
        a, b = Vector(pts[i - 1]) - p, Vector(pts[(i + 1) % n]) - p
        rr = r[i] if isinstance(r, (list, tuple)) else r
        k = min(rr, a.length * 0.48, b.length * 0.48)
        if k < 1e-6:
            out.append((p.x, p.y))
            continue
        s, e = p + a.normalized() * k, p + b.normalized() * k
        for j in range(seg + 1):
            t = j / seg
            q = s * (1 - t) ** 2 + p * 2 * t * (1 - t) + e * t * t
            out.append((q.x, q.y))
    return out


def grown(pts, d):
    """The same drawing, d larger all round (smaller when negative): inset panels, recess rims."""
    n = len(pts)
    area = sum(pts[i - 1][0] * pts[i][1] - pts[i][0] * pts[i - 1][1] for i in range(n))
    s = 1.0 if area > 0 else -1.0
    out = []
    for i in range(n):
        p, a, b = Vector(pts[i]), Vector(pts[i - 1]), Vector(pts[(i + 1) % n])
        d1, d2 = (p - a).normalized(), (b - p).normalized()
        n1, n2 = Vector((d1.y, -d1.x)) * s, Vector((d2.y, -d2.x)) * s
        m = n1 + n2
        m = m / max(m.length_squared / 2, 0.35)
        out.append((p.x + m.x * d, p.y + m.y * d))
    return out


def moved(bm, by=(0, 0, 0), turn=None, about=(0, 0, 0)):
    """turn = (axis, degrees) about a point, then shifted. Returns the same solid."""
    if turn:
        c = Vector(about)
        bmesh.ops.rotate(bm, verts=bm.verts[:], cent=c, matrix=Matrix.Rotation(radians(turn[1]), 3, Vector(turn[0])))
    bmesh.ops.translate(bm, verts=bm.verts[:], vec=Vector(by))
    return bm


def planar(bm):
    """Split faces that are not flat (a loft of changing sections has many). Without it finish() takes them for
    chamfers and paints them as worn edges. Returns the same solid."""
    bmesh.ops.connect_verts_nonplanar(bm, angle_limit=radians(0.02), faces=bm.faces[:])
    bm.normal_update()
    return bm


def mirrored(bm):
    """A copy on the other side (x -> -x)."""
    b = bm.copy()
    for v in b.verts:
        v.co.x = -v.co.x
    bmesh.ops.reverse_faces(b, faces=b.faces[:])
    return b


def _boolean(bm, others, op):
    """bm (changed in place) with each of others; others are used up."""
    col = bpy.context.scene.collection
    me = bpy.data.meshes.new("a")
    bm.to_mesh(me)
    ob = bpy.data.objects.new("a", me)
    col.objects.link(ob)
    junk = [ob]
    for o in others:
        mo = bpy.data.meshes.new("b")
        o.to_mesh(mo)
        o.free()
        oo = bpy.data.objects.new("b", mo)
        col.objects.link(oo)
        junk.append(oo)
        md = ob.modifiers.new("bool", 'BOOLEAN')
        md.operation = op
        md.solver = 'EXACT'
        md.object = oo
    dg = bpy.context.evaluated_depsgraph_get()
    res = bpy.data.meshes.new_from_object(ob.evaluated_get(dg))
    bm.clear()
    bm.from_mesh(res)
    bpy.data.meshes.remove(res)
    for o in junk:
        m = o.data
        bpy.data.objects.remove(o)
        bpy.data.meshes.remove(m)
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=0.00005)
    bmesh.ops.dissolve_limit(bm, angle_limit=radians(0.5), verts=bm.verts[:], edges=bm.edges[:])
    return bm


class Piece:
    """One solid on one bone in one material, with its own finish."""

    def __init__(self, bone, mat, bm, bevel=0.0010, line=0.25, grid=0.010, wear=1.0, grad=0.30, soft=25.0,
                 paint=None, hull=True, ao=1.0, concave=True, clamp=True):
        self.bone, self.mat, self.bm = bone, mat, bm
        self.bevel = bevel      # chamfer, metres (0 = none)
        self.line = line        # outline weight, 0 = no outline
        self.grid = grid        # the surface is sliced this fine, so that painted light has points to live on (0 = not)
        self.wear = wear        # how worn its edges are
        self.grad = grad        # how much darker its lower end is painted
        self.soft = soft        # degrees: flatter joins than this are shaded round and not chamfered
        self.paint = paint      # fn(point, normal) -> extra darkness 0..1
        self.ao = ao            # how strongly occlusion shows
        self.concave = concave  # False: only corners that stand out are chamfered; shallow grooves then keep a full chamfer
        self.clamp = clamp      # Blender shrinks ALL chamfers of a piece to what its shortest edge allows; False: it does not
        PIECES.append(self)

    def cut(self, *solids):
        _boolean(self.bm, solids, 'DIFFERENCE')
        return self

    def add(self, *solids):
        _boolean(self.bm, solids, 'UNION')
        return self

    def meet(self, *solids):
        _boolean(self.bm, solids, 'INTERSECT')
        return self

    def both(self, solid):
        """Cut a solid and its mirror image."""
        return self.cut(mirrored(solid), solid)

    def round_off(self, width):
        """Chamfer the corners that stand out NOW, before the cuts are made: broad on the silhouette; what is cut
        afterwards gets the finer `bevel` from finish()."""
        bm = self.bm
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
        lay = bm.faces.layers.int.get("bev") or bm.faces.layers.int.new("bev")
        _chamfer(bm, lay, width, self.soft, False, True)
        return self

    def mirror_copy(self):
        q = Piece(self.bone, self.mat, mirrored(self.bm), **self.opts())
        return q

    def opts(self):
        return dict(bevel=self.bevel, line=self.line, grid=self.grid, wear=self.wear, grad=self.grad, soft=self.soft,
                    paint=self.paint, ao=self.ao, concave=self.concave, clamp=self.clamp)


def piece(bone, mat, bm, **kw):
    return Piece(bone, mat, bm, **kw)


def form(bone, mat, side, front=None, top=None, hw=0.02, **kw):
    """Side drawing [(y, z)], met by a front drawing [(x, z)] and / or a top drawing [(x, y)]: a shaped body."""
    wide = max([abs(p[0]) for p in (front or [])] + [abs(p[0]) for p in (top or [])] + [hw if not (front or top) else 0]) + (0.005 if front or top else 0)
    ys, zs = [p[0] for p in side], [p[1] for p in side]
    p = Piece(bone, mat, pr_x(side, -wide, wide), **kw)
    if front:
        p.meet(pr_y(front, min(ys) - 0.01, max(ys) + 0.01))
    if top:
        p.meet(pr_z(top, min(zs) - 0.01, max(zs) + 0.01))
    return p


def sym(half):
    """Half a front / top drawing, [(x >= 0, other), ...] from one end to the other -> the whole outline."""
    return list(half) + [(-x, o) for x, o in reversed(half) if x > 1e-7]


# ---------------------------------------------------------------- ready-made small parts
def screw(bone, at, r=0.0035, out=(1, 0, 0), mat="steel", high=0.0009, slot=True, turn=0.6, kind="hex"):
    """A sunk-head screw: a chamfered head with a hex or slot recess. `at` is on the surface, `out` points away from it."""
    a = Vector(out).normalized()
    p = Piece(bone, mat, lathe_ax([(-0.002, r), (high * 0.5, r), (high, r * 0.84)], at, a, 14), bevel=0, line=0, grid=0, grad=0.1, wear=1.0)
    o = Vector(at)
    if kind == "hex":
        p.cut(lathe_ax([(high - 0.0011, r * 0.48), (high + 0.002, r * 0.48)], o, a, 6, turn))
    elif slot:
        u = a.orthogonal().normalized()
        u = Matrix.Rotation(turn, 3, a) @ u
        w = a.cross(u)
        pts = [o + a * (high - 0.0009) + u * (i * r * 1.2) + w * (j * r * 0.16) for i, j in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
        p.cut(_hull_of([pts, [q + a * 0.003 for q in pts]]))
    return p


def grooves(outline, step, count, x0, x1):
    """A row of the same side-view cut: [(y, z), ...] repeated every `step` = (dy, dz). Returns a list of solids."""
    return [pr_x([(y + step[0] * k, z + step[1] * k) for y, z in outline], x0, x1) for k in range(count)]


def ink_tube(bone, y0, y1, r, z, x=0.0, sides=28, cap=0.010, ribs=0, mat="glass", cap_mat="brass", cap_r=None):
    """THE ink chamber: a glass cylinder along the barrel with turned caps at both ends and thin ribs between.
    Returns (glass, [caps])."""
    g = Piece(bone, mat, lathe_y([(y0 + cap * 0.5, r * 0.92), (y0 + cap * 0.8, r), (y1 - cap * 0.8, r), (y1 - cap * 0.5, r * 0.92)], x, z, sides),
              bevel=0, line=0, grid=0.012, grad=0.0, wear=0, soft=40, ao=0.7)
    k = cap_r or r * 1.10
    caps = []
    for s, y in ((1, y0), (-1, y1)):
        caps.append(Piece(bone, cap_mat, lathe_y([(y, k * 0.80), (y + s * 0.0015, k * 0.95), (y + s * cap * 0.42, k * 0.95), (y + s * cap * 0.46, k * 0.86),
                    (y + s * cap * 0.60, k * 0.86), (y + s * cap * 0.64, k), (y + s * cap * 0.94, k), (y + s * cap, k * 0.95)], x, z, sides),
                    bevel=0, line=0.15, grid=0, soft=40, grad=0.25))
    for i in range(ribs):
        y = y0 + (y1 - y0) * (i + 1) / (ribs + 1)
        caps.append(Piece(bone, cap_mat, lathe_y([(y - 0.0016, r * 1.0), (y - 0.0011, r * 1.06), (y + 0.0011, r * 1.06), (y + 0.0016, r)], x, z, sides),
                          bevel=0, line=0, grid=0, soft=40))
    return g, caps


# ---------------------------------------------------------------- finish
def _chamfer(bm, lay, width, soft, concave, clamp):
    """Chamfer every edge over `soft` degrees that is not already the rim of a chamfer, and mark the new faces.
    Returns how wide they really are."""
    bm.normal_update()
    lim = radians(soft)
    es = [e for e in bm.edges if len(e.link_faces) == 2 and e.calc_face_angle(0.0) > lim and (concave or e.is_convex)
          and not any(f[lay] for f in e.link_faces)]
    if not es:
        return width
    old = [(f.normal.copy(), f.normal.dot(f.verts[0].co)) for f in bm.faces]
    bmesh.ops.bevel(bm, geom=es, offset=width, offset_type='OFFSET', segments=1, profile=0.5, affect='EDGES',
                    clamp_overlap=clamp, material=-1, harden_normals=False)
    bm.normal_update()
    got = []
    for f in bm.faces:                                 # the operator rebuilds the planes too: a chamfer lies in no old plane
        at = f.calc_center_median()
        if not any(n.dot(f.normal) > 0.9995 and abs(n.dot(at) - d) < 0.00003 for n, d in old):
            f[lay] = 1
            got.append(min(e.calc_length() for e in f.edges) / 1.414)
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=0.00002)
    return sorted(got)[len(got) // 2] if got else 0.0


def _prepare(p):
    """Chamfer, slice, mark: returns (mesh bmesh with layer "bev", hull bmesh or None)."""
    bm = p.bm
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    hull = bm.copy() if p.line > 0.0 else None
    lay = bm.faces.layers.int.get("bev") or bm.faces.layers.int.new("bev")
    if p.bevel > 0.0:
        got = _chamfer(bm, lay, p.bevel, p.soft, p.concave, p.clamp)
        if got < p.bevel * 0.5:
            print("  NOTE: %s on %s: chamfers came out %.2f mm instead of %.2f (a short edge holds them back)" % (p.mat, p.bone, got * 1000, p.bevel * 1000))
    if p.grid > 0.0:
        lo = Vector([min(v.co[i] for v in bm.verts) for i in range(3)])
        hi = Vector([max(v.co[i] for v in bm.verts) for i in range(3)])
        for ax in range(3):
            n = int((hi[ax] - lo[ax]) / p.grid)
            no = Vector([1.0 if i == ax else 0.0 for i in range(3)])
            for k in range(1, n + 1):
                co = lo + no * ((hi[ax] - lo[ax]) * k / (n + 1))
                bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=co, plane_no=no, dist=0.00004)
    bm.normal_update()
    return bm, hull


def _corner_normals(bm, soft):
    """Weighted normals: planes stay flat, chamfers bend between them, round things are round."""
    lay = bm.faces.layers.int["bev"]
    keep = cos(radians(max(soft, 50.0)))
    near = cos(radians(soft))
    out = []
    for f in bm.faces:
        for l in f.loops:
            n = Vector()
            for g in l.vert.link_faces:
                d = g.normal.dot(f.normal)
                if f[lay]:
                    if d > keep and not g[lay]:
                        n += g.normal * g.calc_area()
                elif not g[lay] and d > near:
                    n += g.normal * g.calc_area()
            out.append(n.normalized() if n.length > 1e-12 else f.normal.copy())
    return out


def _dirs(n):
    r = []
    for i in range(n):                                 # cosine-weighted, evenly spread
        t = (i + 0.5) / n
        a = i * 2.399963
        r.append(V(math.sqrt(t) * cos(a), math.sqrt(t) * sin(a), math.sqrt(1 - t)))
    return r


def finish(wid, rays=40, seed=3):
    """Everything above becomes <Id>_gun, <Id>_gunHull, <Id>_Shadow on one armature -> assets/weapons/<wid>.glb"""
    name = wid.capitalize()
    col = bpy.context.scene.collection
    arm = bpy.data.armatures.new(name + "Rig")
    rig = bpy.data.objects.new(name + "Rig", arm)
    col.objects.link(rig)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode='EDIT')
    eb = {}
    for n, at, parent in BONES:
        b = arm.edit_bones.new(n)
        b.head, b.tail, b.roll = at, at + V(0, 0, 0.03), 0.0
        if parent:
            b.parent = eb[parent]
        eb[n] = b
    bpy.ops.object.mode_set(mode='OBJECT')

    used = [m for m in _MATS if any(p.mat == m for p in PIECES)]
    done, occ = [], bmesh.new()
    for p in PIECES:
        bm, hull = _prepare(p)
        done.append((p, bm, hull))
        if p.mat != "glass":
            me = bpy.data.meshes.new("t")
            bm.to_mesh(me)
            occ.from_mesh(me)
            bpy.data.meshes.remove(me)
    bvh = BVHTree.FromBMesh(occ)
    dirs = _dirs(rays)
    tot = sum(1.0 for _ in dirs)
    verts, faces, fmat, normals, cols, vbone = [], [], [], [], [], []
    count = []
    for p, bm, hull in done:
        lay = bm.faces.layers.int["bev"]
        nrm = _corner_normals(bm, p.soft)
        base = len(verts)
        bm.verts.index_update()
        z0, z1 = min(v.co.z for v in bm.verts), max(v.co.z for v in bm.verts)
        for v in bm.verts:
            verts.append(v.co.copy())
            vbone.append(p.bone)
        cache = {}
        i = 0
        tris = 0
        for f in bm.faces:
            faces.append([base + v.index for v in f.verts])
            fmat.append(used.index(p.mat))
            tris += len(f.verts) - 2
            mid = f.calc_center_median()
            for l in f.loops:
                n = nrm[i]
                i += 1
                normals.append(n)
                key = (l.vert.index, round(n.x, 2), round(n.y, 2), round(n.z, 2))
                ao = cache.get(key)
                if ao is None:
                    t = n.orthogonal().normalized()
                    b = n.cross(t)
                    # a little inside its own face, so that a corner does not start in the neighbour
                    o = l.vert.co.lerp(mid, 0.06) + n * 0.0005
                    s = 0.0
                    for d in dirs:
                        hit = bvh.ray_cast(o, t * d.x + b * d.y + n * d.z, AO_DIST)
                        if hit[0] is not None:
                            s += 1.0 - 0.8 * hit[3] / AO_DIST
                    ao = cache[key] = clamp01(1.0 - s / tot) ** 1.25
                c = l.vert.co
                h = clamp01((c.z - z0) / max(z1 - z0, 1e-6))
                spot = noise.noise(c * 90.0) * 0.5 + 0.5
                fine = noise.noise(c * 260.0 + V(5, 9, 2)) * 0.5 + 0.5
                wash = noise.noise(c * 28.0 + V(11, 3, 7)) * 0.5 + 0.5
                dark = p.grad * (1.0 - h) ** 1.2 + 0.22 * clamp01(-n.z) + 0.25 * (1.0 - ao) + 0.10 * (wash - 0.5)
                if p.paint:
                    dark += p.paint(c, n)
                if f[lay]:
                    dark *= 0.55
                    up = 0.55 + 0.45 * clamp01(0.5 + 0.5 * n.z + 0.3 * abs(n.y))
                    worn = p.wear * up * (0.40 + 0.75 * smooth(0.38, 0.72, 0.65 * spot + 0.35 * fine)) * (0.35 + 0.65 * ao)
                else:
                    worn = 0.0
                cols.append((1.0 - (1.0 - ao) * p.ao, 0.0, 1.0 - clamp01(dark), 1.0 - 0.62 * clamp01(worn)))
        count.append((p.mat, p.bone, tris))

    def obj(nm, vs, fs):
        me = bpy.data.meshes.new(nm)
        me.from_pydata(vs, [], fs)
        ob = bpy.data.objects.new(nm, me)
        col.objects.link(ob)
        return ob

    def hang(ob, bones):
        for bn in sorted(set(bones)):
            ob.vertex_groups.new(name=bn).add([k for k, b in enumerate(bones) if b == bn], 1.0, 'REPLACE')
        md = ob.modifiers.new("Armature", 'ARMATURE')
        md.object = rig
        ob.parent = rig

    gun = obj(name + "_gun", verts, faces)
    for m in used:
        gun.data.materials.append(_MATS[m])
    gun.data.polygons.foreach_set("material_index", fmat)
    gun.data.polygons.foreach_set("use_smooth", [True] * len(faces))
    ca = gun.data.color_attributes.new("Col", 'FLOAT_COLOR', 'CORNER')
    ca.data.foreach_set("color", [x for c in cols for x in c])
    gun.data.color_attributes.active_color = ca
    gun.data.normals_split_custom_set(normals)
    hang(gun, vbone)

    # the outline: every piece before its chamfers, welded, inside out
    ink = bpy.data.materials.new("ink_hull")
    hv, hf, hb, hw = [], [], [], []
    for p, bm, hull in done:
        if hull is None:
            continue
        bmesh.ops.remove_doubles(hull, verts=hull.verts[:], dist=0.0006)
        bmesh.ops.triangulate(hull, faces=[f for f in hull.faces if len(f.verts) > 4])
        base = len(hv)
        hull.verts.index_update()
        for v in hull.verts:
            hv.append(v.co.copy())
            hb.append(p.bone)
            hw.append(p.line)
        for f in hull.faces:
            hf.append([base + v.index for v in reversed(f.verts)])
    ho = obj(name + "_gunHull", hv, hf)
    ho.data.materials.append(ink)
    ho.data.polygons.foreach_set("use_smooth", [True] * len(hf))
    ca = ho.data.color_attributes.new("Col", 'FLOAT_COLOR', 'POINT')
    ca.data.foreach_set("color", [x for w in hw for x in (1.0, w, 1.0, 1.0)])
    ho.data.color_attributes.active_color = ca
    hang(ho, hb)

    # the shadow: the same, coarse and pulled in
    so = obj(name + "_Shadow", [v for v in hv], [list(reversed(f)) for f in hf])
    so.data.materials.append(ink)
    dm = so.modifiers.new("dec", 'DECIMATE')
    dm.ratio = min(1.0, 500.0 / max(sum(len(f) - 2 for f in hf), 1))
    for bn in sorted(set(hb)):
        so.vertex_groups.new(name=bn).add([k for k, b in enumerate(hb) if b == bn], 1.0, 'REPLACE')
    me = bpy.data.meshes.new_from_object(so.evaluated_get(bpy.context.evaluated_depsgraph_get()))
    so.modifiers.clear()
    so.data = me
    for v in me.vertices:
        v.co = v.co - v.normal * 0.002
    md = so.modifiers.new("Armature", 'ARMATURE')
    md.object = rig
    so.parent = rig

    for o in (gun, ho, so):
        o.data.validate()
    out = os.path.join(OUT, wid + ".glb")
    if "--out" in sys.argv:
        out = os.path.join(sys.argv[sys.argv.index("--out") + 1], wid + ".glb")
    kw = dict(filepath=out, export_format='GLB', use_selection=False, export_apply=False, export_skins=True,
              export_def_bones=False, export_animations=False, export_yup=True, export_materials='EXPORT',
              export_morph=False, export_cameras=False, export_lights=False)
    try:
        bpy.ops.export_scene.gltf(**kw, export_vertex_color='ACTIVE', export_active_vertex_color_when_no_material=True)
    except TypeError:
        bpy.ops.export_scene.gltf(**kw)
    t = sum(c[2] for c in count)
    ht = sum(len(f) - 2 for f in hf)
    by = {}
    for m, b, k in count:
        by[m] = by.get(m, 0) + k
    kb = os.path.getsize(out) / 1024.0
    print("WEAPON %s: %d triangles (+%d outline), %.0f KB, %d surfaces %s%s" % (wid, t, ht, kb, len(used), by,
          "  OVER BUDGET" if kb > LIMIT_KB or t > LIMIT_TRIS else ""))
    _LAST.update(gun=gun, hull=ho, shadow=so, rig=rig)
    return gun


def pack(wid, path=None):
    """After finish(): the same file about a third smaller. Colours and bone weights become bytes, which plain glTF allows;
    places, normals and triangles are not touched. Needs no Blender."""
    import json, struct
    from array import array
    if path is None:
        folder = sys.argv[sys.argv.index("--out") + 1] if "--out" in sys.argv else OUT
        path = os.path.join(folder, wid + ".glb")
    with open(path, "rb") as f:
        d = f.read()
    n = struct.unpack("<I", d[12:16])[0]
    j = json.loads(d[20:20 + n])
    blob = d[28 + n:28 + n + struct.unpack("<I", d[20 + n:24 + n])[0]]
    small = set()
    for m in j["meshes"]:
        for p in m["primitives"]:
            small.update(a for k, a in p["attributes"].items() if k.startswith(("COLOR_", "WEIGHTS_")))
    views = {}
    for i in small:
        a = j["accessors"][i]
        v = j["bufferViews"][a["bufferView"]]
        kind, most = {5126: ("f", 1.0), 5123: ("H", 65535.0)}.get(a["componentType"], (None, 1.0))
        users = sum(1 for b in j["accessors"] if b.get("bufferView") == a["bufferView"])
        if kind is None or a["type"] != "VEC4" or users > 1 or "byteStride" in v or a.get("byteOffset", 0):
            continue
        at = v.get("byteOffset", 0)
        vals = array(kind, blob[at:at + a["count"] * 4 * array(kind).itemsize])
        views[a["bufferView"]] = bytes(min(max(int(x / most * 255.0 + 0.5), 0), 255) for x in vals)
        a["componentType"], a["normalized"] = 5121, True
        a.pop("min", None)
        a.pop("max", None)
    out = bytearray()
    for k, v in enumerate(j["bufferViews"]):
        at = v.get("byteOffset", 0)
        part = views.get(k, blob[at:at + v["byteLength"]])
        v["byteOffset"], v["byteLength"] = len(out), len(part)
        out += part + b"\0" * (-len(part) % 4)
    j["buffers"][0]["byteLength"] = len(out)
    t = json.dumps(j, separators=(",", ":")).encode()
    t += b" " * (-len(t) % 4)
    with open(path, "wb") as f:
        f.write(struct.pack("<III", 0x46546C67, 2, 28 + len(t) + len(out)) + struct.pack("<II", len(t), 0x4E4F534A) + t
                + struct.pack("<II", len(out), 0x004E4942) + out)
    kb = os.path.getsize(path) / 1024.0
    print("PACKED %s: %.0f KB -> %.0f KB%s" % (wid, len(d) / 1024.0, kb, "  OVER BUDGET" if kb > LIMIT_KB else ""))


# ---------------------------------------------------------------- pictures
LOOK = {"steel": (0.95, 0.30), "gunmetal": (0.75, 0.38), "polymer": (0.0, 0.55), "grip": (0.0, 0.72), "brass": (0.95, 0.32),
        "dark": (0.0, 0.8), "lens": (0.4, 0.08), "glass": (0.0, 0.10)}


def _dress_for_studio(ink):
    """Materials that show what the game will make of the vertex colours."""
    for n, m in _MATS.items():
        nt = m.node_tree
        b = next(k for k in nt.nodes if k.type == 'BSDF_PRINCIPLED')
        base = tuple(b.inputs["Base Color"].default_value)
        metal, rough = LOOK.get(n, (0, 0.5))
        b.inputs["Metallic"].default_value = metal
        b.inputs["Roughness"].default_value = rough
        at = nt.nodes.new('ShaderNodeVertexColor')
        at.layer_name = "Col"
        sp = nt.nodes.new('ShaderNodeSeparateColor')
        nt.links.new(at.outputs["Color"], sp.inputs[0])

        def math_(op, a, c):
            k = nt.nodes.new('ShaderNodeMath')
            k.operation = op
            for i, v in enumerate((a, c)):
                if isinstance(v, (int, float)):
                    k.inputs[i].default_value = v
                else:
                    nt.links.new(v, k.inputs[i])
            return k.outputs[0]
        if n == "glass":
            b.inputs["Base Color"].default_value = (*ink, 1)
            b.inputs["Emission Color"].default_value = (*ink, 1)
            b.inputs["Emission Strength"].default_value = 0.55
            b.inputs["Coat Weight"].default_value = 1.0
            continue
        edge = math_('MULTIPLY', math_('SUBTRACT', 1.0, at.outputs["Alpha"]), 1.5)
        shade = math_('MULTIPLY', math_('ADD', 0.15, math_('MULTIPLY', sp.outputs[0], 0.85)), math_('POWER', sp.outputs[2], 1.4))
        mix = nt.nodes.new('ShaderNodeMix')
        mix.data_type = 'RGBA'
        mix.inputs[6].default_value = base
        worn = {"gunmetal": (0.42, 0.45, 0.52), "polymer": (0.15, 0.15, 0.18), "grip": (0.22, 0.13, 0.09),
                "brass": (0.95, 0.70, 0.36), "steel": (0.85, 0.88, 0.95)}.get(n, base[:3])
        mix.inputs[7].default_value = (*worn, 1)
        nt.links.new(edge, mix.inputs[0])
        mul = nt.nodes.new('ShaderNodeMix')
        mul.data_type = 'RGBA'
        mul.blend_type = 'MULTIPLY'
        mul.inputs[0].default_value = 1.0
        nt.links.new(mix.outputs[2], mul.inputs[6])
        nt.links.new(shade, mul.inputs[7])
        nt.links.new(mul.outputs[2], b.inputs["Base Color"])


VIEWS = {   # name: (camera relative to the middle of the gun in lengths of the gun, lens mm)
    "hero": ((-1.55, 1.75, 0.75), 70), "right": ((3.2, 0.0, 0.05), 100), "left": ((-3.2, 0.0, 0.05), 100),
    "back": ((-1.1, -2.0, 1.1), 75), "top": ((-0.01, 0.0, 3.2), 100),
}


def studio(wid, middle=(0, 0.05, 0.03), length=0.25, res=(1600, 900), ink=(0.02, 0.36, 0.85), views=None):
    """Pictures into the --preview folder: hero, left, right, back, top, fp (the player's own view), far (4 m), black."""
    if "--preview" not in sys.argv:
        return
    folder = sys.argv[sys.argv.index("--preview") + 1]
    os.makedirs(folder, exist_ok=True)
    only = sys.argv[sys.argv.index("--only") + 1].split(",") if "--only" in sys.argv else None
    sc = bpy.context.scene
    _LAST["hull"].hide_render = _LAST["shadow"].hide_render = True
    _dress_for_studio(ink)
    sc.render.engine = 'CYCLES'
    sc.cycles.samples = 24 if "--fast" in sys.argv else 72
    sc.cycles.use_denoising = True
    try:
        pr = bpy.context.preferences.addons['cycles'].preferences
        for kind in () if "--cpu" in sys.argv else ('OPTIX', 'CUDA', 'HIP'):        # --cpu: small pictures, graphics card left alone
            try:
                pr.compute_device_type = kind
                pr.get_devices()
                if any(d.type == kind for d in pr.devices):
                    for d in pr.devices:
                        d.use = d.type == kind
                    sc.cycles.device = 'GPU'
                    break
            except TypeError:
                continue
    except Exception as e:
        print("no GPU:", e)
    sc.view_settings.view_transform = 'Standard'
    w = bpy.data.worlds.new("studio")
    sc.world = w
    w.use_nodes = True
    bg = next(k for k in w.node_tree.nodes if k.type == 'BACKGROUND')
    bg.inputs[0].default_value = (0.36, 0.42, 0.50, 1)
    bg.inputs[1].default_value = 0.8
    mid = Vector(middle)
    for at, size, power, colr in (((-2.2, 0.8, 2.6), 1.6, 24, (1, 0.95, 0.88)), ((2.6, 1.0, 2.0), 1.8, 16, (0.85, 0.92, 1)),
                                  ((0.3, -3.0, 1.6), 1.4, 16, (0.9, 0.95, 1)), ((0, 2.6, -0.4), 2.0, 5, (1, 0.85, 0.7))):
        ld = bpy.data.lights.new("l", 'AREA')
        ld.energy, ld.size, ld.color = power * (length / 0.25) ** 2 * 0.065, size * length, colr
        lo = bpy.data.objects.new("l", ld)
        lo.location = mid + Vector(at) * length
        lo.rotation_euler = (mid - lo.location).to_track_quat('-Z', 'Y').to_euler()
        sc.collection.objects.link(lo)
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    cam.data.clip_start = 0.005
    sc.collection.objects.link(cam)
    sc.camera = cam
    sc.render.resolution_x, sc.render.resolution_y = (960, 540) if "--cpu" in sys.argv else res

    def shot(tag, at, look, lens):
        if only and tag not in only:
            return
        cam.location = at
        cam.rotation_euler = (Vector(look) - Vector(at)).to_track_quat('-Z', 'Y').to_euler()
        cam.data.lens = lens
        sc.render.filepath = os.path.join(folder, "%s_%s.png" % (wid, tag))
        bpy.ops.render.render(write_still=True)
    for tag, (at, lens) in (views or VIEWS).items():
        shot(tag, mid + Vector(at) * length, mid, lens)
    eye = V(-0.15, -0.30, 0.16)                          # where the player's own eye is
    shot("fp", eye, eye + V(0.02, 1.0, -0.10), 21)
    shot("far", mid + V(-1.2, -3.6, 1.2), mid, 120)
    sc.view_settings.exposure = 0
    if not only or "black" in only:
        flat = bpy.data.materials.new("flat")
        flat.use_nodes = True
        flat.node_tree.nodes.clear()
        e = flat.node_tree.nodes.new('ShaderNodeEmission')
        e.inputs[0].default_value = (0, 0, 0, 1)
        o = flat.node_tree.nodes.new('ShaderNodeOutputMaterial')
        flat.node_tree.links.new(e.outputs[0], o.inputs[0])
        bpy.context.view_layer.material_override = flat
        bg.inputs[0].default_value = (0.85, 0.85, 0.85, 1)
        bg.inputs[1].default_value = 1.0
        shot("black", mid + V(-3.2, 0, 0.05) * length, mid, 100)
        bpy.context.view_layer.material_override = None

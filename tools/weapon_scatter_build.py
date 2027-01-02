# The scatter: a short pump gun with two barrels side by side that end in one raked, split nose;
# the ink runs in a glass tube under and between the barrels, and the pump rides on it.
#   blender -b -P tools/weapon_scatter_build.py      -> assets/weapons/scatter.glb
#
# How it is made: every solid is the intersection of its side, top and end outlines, cut with booleans,
# then bevelled; the middle line of every bevel is remembered as a worn edge. Faces are sliced so that
# the painted occlusion has points to sit on. The outline mesh is made from the solids before the bevel.
#
# Space: x = right, y = where it shoots, z = up, metres, the middle of the grip at the origin.
# Bones that weapon_view.gd moves: pump (with it the action bars and the bolt), trigger, shell.
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy
import bmesh
from mathutils import Matrix, Vector, noise
from mathutils.bvhtree import BVHTree
import weapon_lib as W
from weapon_lib import H

V = H.V
mi = H.mi
# names decide the shading in weapon_view.gd (it looks for steel, gunmetal, polymer, grip, brass, dark, glass)
W.PAL.clear()
W.PAL.update({
    "gunmetal": "#313744", "polymer": "#1d1c22",         # the housings; the lower half and what a hand touches
    "steel": "#a3abb8", "steel_blue": "#4a5262",         # bright: what moves or wears; blued: the barrels
    "grip_leather": "#5e3a2b", "brass": "#b67d38", "dark": "#17161d", "glass": "#2f9bea"})      # eight surfaces, no more

BX, BZ = 0.0248, 0.1120          # a barrel's middle: sideways, up
TZ = 0.0730                      # the ink tube's middle
SHAPE = []                       # the last carved solid before its small cuts
HULLS = []                       # (mesh before the bevel, bone, line weight)


# ------------------------------------------------------------------ meshes to cut with
def ext(outline, a, b, axis, mat):
    """An outline pushed from a to b along an axis. x: points are (y, z); y: (x, z); z: (x, y)."""
    bm = bmesh.new()
    at = {"x": lambda p, k: V(k, p[0], p[1]), "y": lambda p, k: V(p[0], k, p[1]), "z": lambda p, k: V(p[0], p[1], k)}[axis]
    lo = [bm.verts.new(at(p, a)) for p in outline]
    hi = [bm.verts.new(at(p, b)) for p in outline]
    bm.faces.new(lo)
    bm.faces.new(hi[::-1])
    for i in range(len(lo)):
        j = (i + 1) % len(lo)
        bm.faces.new((lo[i], hi[i], hi[j], lo[j]))
    for f in bm.faces:
        f.material_index = mi(mat)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return bm


def both(half):
    """The right half of an outline [(x, other), ...], top to bottom, closed by its mirror image."""
    return half + [(-x, o) for x, o in reversed(half) if abs(x) > 1e-6]


def block(c, size, mat="dark", tip=0.0, yaw=0.0):
    """A box to cut with; tip = degrees about x (leaning in the side view), yaw about z."""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    m = Matrix.Translation(V(*c)) @ Matrix.Rotation(math.radians(yaw), 4, 'Z') @ Matrix.Rotation(math.radians(tip), 4, 'X') @ Matrix.Diagonal((*size, 1.0))
    bmesh.ops.transform(bm, matrix=m, verts=bm.verts[:])
    for f in bm.faces:
        f.material_index = mi(mat)
    return bm


def turned(prof, x, z, mat, sides=24, axis="y", turn=0.0):
    """Lathe work: prof = [(along, radius[, material]), ...]. axis x: (x, z) are (y, z); z: (x, y)."""
    bm = bmesh.new()
    rings = []
    for s in prof:
        ring = []
        for k in range(sides):
            a = 2 * math.pi * (k + 0.5) / sides + turn
            u, w = s[1] * math.cos(a), s[1] * math.sin(a)
            ring.append(bm.verts.new({"y": (x + u, s[0], z + w), "x": (s[0], x + u, z + w), "z": (x + u, z + w, s[0])}[axis]))
        rings.append(ring)
    for i in range(1, len(rings)):
        for k in range(sides):
            j = (k + 1) % sides
            f = bm.faces.new((rings[i - 1][k], rings[i - 1][j], rings[i][j], rings[i][k]))
            f.material_index = mi(prof[i][2] if len(prof[i]) > 2 else mat)
    bm.faces.new(rings[0]).material_index = mi(mat)
    bm.faces.new(rings[-1][::-1]).material_index = mi(prof[-1][2] if len(prof[-1]) > 2 else mat)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return bm


def to_object(bm):
    me = bpy.data.meshes.new("cut")
    bm.to_mesh(me)
    bm.free()
    for m in H._MAT_OBJS[:-1]:
        me.materials.append(m)
    ob = bpy.data.objects.new("cut", me)
    bpy.context.scene.collection.objects.link(ob)
    return ob


def carve(bm, keep=(), cuts=(), deep=0):
    """bm, cut down to what it shares with each of `keep`, less each of `cuts`.
    The outline mesh leaves the cuts out, but for the first `deep` ones."""
    ob = to_object(bm)
    tools = [(k, 'INTERSECT') for k in keep] + [(c, 'DIFFERENCE') for c in cuts]
    SHAPE.clear()
    for i, (t, op) in enumerate(tools):
        if i == len(keep) + deep:
            SHAPE.append(ob.data.copy())
        bmesh.ops.recalc_face_normals(t, faces=t.faces[:])
        other = to_object(t)
        md = ob.modifiers.new("b", 'BOOLEAN')
        md.operation = op
        md.solver = 'EXACT'
        md.object = other
        bpy.context.view_layer.update()
        new = bpy.data.meshes.new_from_object(ob.evaluated_get(bpy.context.evaluated_depsgraph_get()))
        ob.modifiers.clear()
        ob.data = new
        bpy.data.objects.remove(other)
    out = bmesh.new()
    out.from_mesh(ob.data)
    bpy.data.objects.remove(ob)
    bmesh.ops.remove_doubles(out, verts=out.verts[:], dist=0.00008)
    bmesh.ops.dissolve_limit(out, angle_limit=math.radians(0.8), verts=out.verts[:], edges=out.edges[:], delimit={'MATERIAL'})
    return out


# ------------------------------------------------------------------ a finished piece
def piece(bm, bone="root", bevel=0.0012, line=0.0, step=0.0, zstep=0.0, paint=None, seg=2, angle=24.0, wear=1.0, carved=True):
    """Bevels the outer edges and remembers them, slices the faces, and hands the piece to the kit.
    line: outline weight (0 = none: small parts). paint(co) -> 0..1, a darker wash."""
    if line:
        h = bpy.data.meshes.new("hull")
        bm.to_mesh(h)
        if SHAPE and carved:
            h = SHAPE[0]
        HULLS.append((h, bone, line))
    SHAPE.clear()
    lay = bm.verts.layers.float.new("wear")
    if bevel > 0.0:
        bm.normal_update()
        edges = [e for e in bm.edges if len(e.link_faces) == 2 and e.is_convex and e.calc_face_angle(0.0) > math.radians(angle)
                 and not any(f.material_index in HOLES for f in e.link_faces)]           # the rim of a hole stays crisp
        r = bmesh.ops.bevel(bm, geom=edges, offset=bevel, segments=seg, profile=0.5, affect='EDGES', clamp_overlap=True, material=-1)
        new = set(r["faces"])
        for v in bm.verts:
            if v.link_faces and all(f in new for f in v.link_faces):
                v[lay] = wear
    for st, n in ((step, V(0, 1, 0)), (zstep, V(0, 0, 1))):
        if st > 0.0:
            vals = [v.co.dot(n) for v in bm.verts]
            k = math.floor(min(vals) / st) + 1
            while k * st < max(vals) - 1e-5:
                bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], dist=0.0004, plane_co=n * (k * st), plane_no=n)
                k += 1
    bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4])
    p = H.Part("p%d" % len(H.Part.all), bone, line=0.0, hard=0.0, sharp=40.0, paint=paint, edge=0.0)
    me = bpy.data.meshes.new("t")
    bm.to_mesh(me)
    n_tris = sum(len(q.vertices) - 2 for q in me.polygons)
    bm.free()
    p.add_mesh(me)
    COUNT.append((n_tris, sys._getframe(1).f_lineno))
    return p


COUNT = []
HOLES = (mi("dark"),) if H.MATS else (list(W.PAL).index("dark"),)
_part_finish = H.Part.finish


def _finish_weighted(self, names):
    ob = _part_finish(self, names)
    md = ob.modifiers.new("wn", 'WEIGHTED_NORMAL')
    md.mode = 'FACE_AREA'
    md.weight = 100
    md.keep_sharp = True
    H._apply(ob)
    self.ob = ob
    return ob


H.Part.finish = _finish_weighted


def bake(me):
    """Vertex colour: R occlusion, G line, B painted wash, A worn edge (see scripts/style/wash.gdshaderinc)."""
    bm = bmesh.new()
    bm.from_mesh(me)
    bm.normal_update()
    tree = BVHTree.FromBMesh(bm)
    dirs = H._hemi_dirs(40)
    total = sum(d.z for d in dirs)
    reach = 0.040
    ao = []
    for v in bm.verts:
        n = v.normal
        t = n.orthogonal().normalized()
        b = n.cross(t)
        occ = 0.0
        for d in dirs:
            hit, _, _, dist = tree.ray_cast(v.co + n * 0.0006, t * d.x + b * d.y + n * d.z, reach)
            if hit is not None:
                occ += (1.0 - dist / reach) * d.z
        ao.append(H.clamp01(1.0 - occ / total) ** 1.5)
    wear = bm.verts.layers.float["wear"]
    dark = bm.verts.layers.float["dark"]
    col = me.color_attributes["Col"].data
    poly = [m.name.startswith("polymer") for m in me.materials]
    for v in bm.verts:
        a = ao[v.index]
        # wear comes in patches, more where hands and cases rub: on top, at the ends, never in a nook
        c = v.co
        spot = H.smooth(0.34, 0.68, 0.5 + 0.5 * noise.noise(c * 75.0))
        rub = 0.45 + 0.55 * H.clamp01(0.5 + 0.5 * v.normal.z + 0.35 * abs(v.normal.y))
        w = v[wear] * (0.3 + 0.7 * a) * (0.34 + 0.66 * spot) * rub
        grime = 0.10 * (0.5 + 0.5 * noise.noise(c * 26.0 + V(11, 3, 7))) + 0.22 * (1.0 - a)
        under = 0.28 * H.clamp01(-v.normal.z)              # the belly is in its own shade
        # painted light: a flank falls off towards its foot, and polymer takes little of the sky
        fall = 0.34 * H.smooth(0.3, 0.9, abs(v.normal.x)) * (1.0 - H.smooth(0.035, 0.140, c.z))
        matt = 0.34 if any(poly[f.material_index] for f in v.link_faces) else 0.0
        col[v.index].color = (a, 0.0, 1.0 - H.clamp01(v[dark] + under + grime + fall + matt), 1.0 - H.clamp01(w * 0.9))
    bm.free()
    for nm in ("dark", "vary", "edgek", "wear"):
        if nm in me.attributes:
            me.attributes.remove(me.attributes[nm])


# ------------------------------------------------------------------ small things
def screw(side, y, z, x, r=0.0042, mat="steel_blue"):
    """A hex-socket screw on a flank; side = 1 right, -1 left, x = how far out the surface is."""
    s = side
    piece(turned([(s * (x - 0.002), r), (s * (x + 0.0012), r * 0.92), (s * (x + 0.0012), r * 0.5), (s * (x - 0.0002), r * 0.44, "dark")],
                 y, z, mat, sides=8, axis="x"), bevel=0.0)


def bar(pts, th, hw, mat, bone="root", bevel=0.0012, **kw):
    """A flat bar bent along a path in the side view. th: one thickness or one for every point."""
    left, right = [], []
    for i, (y, z) in enumerate(pts):
        a, b = pts[max(i - 1, 0)], pts[min(i + 1, len(pts) - 1)]
        dy, dz = b[0] - a[0], b[1] - a[1]
        ln = math.hypot(dy, dz)
        t = (th[i] if isinstance(th, (list, tuple)) else th) / 2
        left.append((y - dz / ln * t, z + dy / ln * t))
        right.append((y + dz / ln * t, z - dy / ln * t))
    piece(ext(left + right[::-1], -hw, hw, "x", mat), bone, bevel=bevel, **kw)


def smooth_path(pts, n):
    out = []
    for i in range(n):
        t = i * (len(pts) - 1) / (n - 1)
        out.append((H.catmull([p[0] for p in pts], t), H.catmull([p[1] for p in pts], t)))
    return out


def rings(rows, mat, sides=20):
    """A lofted body from cross-sections [(y, z, half depth, half width, squareness, lean)]; capped."""
    bm = bmesh.new()
    lay = []
    for y, z, d, w, q, lean in rows:
        ring = []
        for k in range(sides):
            a = 2 * math.pi * (k + 0.5) / sides
            c, s = math.cos(a), math.sin(a)
            u = math.copysign(abs(c) ** (2.0 / q), c) * d
            x = math.copysign(abs(s) ** (2.0 / q), s) * w * (1.0 - 0.16 * max(c, 0.0))      # narrower in front
            ring.append(bm.verts.new(V(x, y + u, z + u * lean)))
        lay.append(ring)
    for a, b in zip(lay, lay[1:]):
        for k in range(sides):
            j = (k + 1) % sides
            bm.faces.new((a[k], a[j], b[j], b[k]))
    bm.faces.new(lay[0])
    bm.faces.new(lay[-1][::-1])
    for f in bm.faces:
        f.material_index = mi(mat)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return bm


def low(z0, z1, k=0.5):
    """Painted wash: darker toward z0."""
    return lambda co: k * (1.0 - H.smooth(z0, z1, co.z))


W.start([("pump", (0, 0.275, 0.055), None), ("trigger", (0, 0.046, 0.036), None), ("shell", (0, 0.105, 0.020), None),
         ("muzzle", (0, 0.536, BZ), None), ("eject", (0.040, 0.040, 0.116), None), ("support", (0.003, 0.288, 0.034), None),
         ("sight", (0, -0.0800, 0.1660), None), ("butt", (0, -0.3100, 0.0300), None)])
H.bake_ao = bake

# ================================================================== receiver
# seen from above it is slim at the wrist and flares to carry the two barrels
plan = both([(0.0000, 0.1340), (0.0420, 0.1340), (0.0455, 0.1290), (0.0455, 0.0960), (0.0300, 0.0560), (0.0275, -0.0900), (0.0225, -0.1260), (0.0, -0.1260)])
end_up = both([(0.0, 0.1520), (0.0140, 0.1520), (0.0330, 0.1390), (0.0500, 0.1180), (0.0500, 0.0700), (0.0, 0.0700)])
up = ext([(-0.1260, 0.0810), (-0.1260, 0.1060), (-0.0980, 0.1420), (-0.0800, 0.1470), (0.1000, 0.1510), (0.1340, 0.1400), (0.1340, 0.0810)], -0.06, 0.06, "x", "gunmetal")
upper = carve(up, keep=[ext(plan, 0.0, 0.2, "z", "gunmetal"), ext(end_up, -0.2, 0.2, "y", "gunmetal")], cuts=[
    ext([(0.0790, 0.06), (0.0980, 0.16), (0.20, 0.16), (0.20, 0.06)], -0.08, 0.08, "x", "gunmetal"),           # room for the trunnion
    ext([(-0.0080, 0.0980), (0.0760, 0.0980), (0.0700, 0.1290), (-0.0020, 0.1290)], 0.0120, 0.08, "x", "dark"),       # ejection port
    block((0.045, -0.030, 0.1135), (0.05, 0.056, 0.0070)),                                                        # slot of the bolt handle
    # left flank: one long sunken panel, raked at both ends
    ext([(-0.0820, 0.0960), (0.0520, 0.0960), (0.0610, 0.1180), (-0.0660, 0.1180)], -0.08, -0.0262, "x", "polymer"),
    ext([(-0.0640, 0.1560), (0.0610, 0.1560), (0.0610, 0.1478), (-0.0640, 0.1462)], 0.0125, 0.0165, "x", "dark"),
    ext([(-0.0640, 0.1560), (0.0610, 0.1560), (0.0610, 0.1478), (-0.0640, 0.1462)], -0.0165, -0.0125, "x", "dark"),
    # the rear cap is a part of its own: a raked seam all the way round, and three serrations a side
    ext([(-0.0945, 0.0700), (-0.0928, 0.0700), (-0.0832, 0.1600), (-0.0849, 0.1600)], -0.08, 0.08, "x", "dark"),
    *[ext([(y, 0.0930), (y + 0.0030, 0.0930), (y + 0.0056, 0.1170), (y + 0.0026, 0.1170)], min(s * 0.0236, s * 0.08), max(s * 0.0236, s * 0.08), "x", "dark") for s in (-1, 1) for y in (-0.1160, -0.1090, -0.1020)],
], deep=1)
piece(upper, bevel=0.0017, step=0.045, line=0.28, paint=lambda co: 0.45 * (1.0 - H.smooth(0.080, 0.125, co.z)) + 0.25 * (1.0 - H.smooth(-0.12, 0.0, co.y)))
piece(ext([(-0.1060, 0.0840), (-0.0760, 0.0840), (-0.0700, 0.1440), (-0.0930, 0.1410)], -0.0190, 0.0190, "x", "dark"), bevel=0.0)      # what the seam shows
for s in (-1, 1):
    piece(ext([(-0.0620, 0.1440), (-0.0620, 0.1472), (0.0590, 0.1488), (0.0590, 0.1440)], s * 0.0145 - 0.0015, s * 0.0145 + 0.0015, "x", "brass"), bevel=0.0)
# the trunnion: the steel yoke that takes the barrels, a little proud of the receiver
yoke_plan = both([(0.0, 0.1370), (0.0455, 0.1370), (0.0492, 0.1320), (0.0492, 0.0980), (0.0395, 0.0740), (0.0, 0.0740)])
yoke_end = both([(0.0, 0.1535), (0.0150, 0.1535), (0.0350, 0.1420), (0.0492, 0.1230), (0.0492, 0.0780), (0.0, 0.0780)])
yoke = carve(ext([(0.0825, 0.0825), (0.0955, 0.1520), (0.1050, 0.1535), (0.1370, 0.1440), (0.1370, 0.0825)], -0.06, 0.06, "x", "steel_blue"),
             keep=[ext(yoke_plan, 0.0, 0.2, "z", "steel_blue"), ext(yoke_end, 0.0, 0.2, "y", "steel_blue")],
             cuts=[ext([(y, 0.0900), (y + 0.0052, 0.0900), (y + 0.0115, 0.1200), (y + 0.0063, 0.1200)], s * 0.0430, s * 0.09, "x", "dark") for s in (-1, 1) for y in (0.0960, 0.1060, 0.1160)]
             + [ext(both([(0.0, 0.2), (0.0128, 0.2), (0.0128, 0.1165), (0.0, 0.1165)]), 0.1120, 0.2, "y", "dark")])
piece(yoke, bevel=0.0015, line=0.28, paint=lambda co: 0.35 * (1.0 - H.smooth(0.085, 0.135, co.z)))

plan_lo = both([(0.0000, 0.1300), (0.0395, 0.1300), (0.0425, 0.1250), (0.0425, 0.0950), (0.0280, 0.0550), (0.0255, -0.0900), (0.0205, -0.1200), (0.0, -0.1200)])
end_lo = both([(0.0, 0.0900), (0.0500, 0.0900), (0.0500, 0.0600), (0.0330, 0.0390), (0.0150, 0.0240), (0.0, 0.0240)])
lower = carve(ext([(-0.1200, 0.0790), (0.1300, 0.0790), (0.1300, 0.0480), (0.1180, 0.0330), (0.0860, 0.0300), (0.0160, 0.0310), (-0.0500, 0.0340), (-0.0800, 0.0480), (-0.1200, 0.0560)], -0.06, 0.06, "x", "polymer"),
              keep=[ext(plan_lo, 0.0, 0.2, "z", "polymer"), ext(end_lo, -0.2, 0.2, "y", "polymer")],
              cuts=[block((0, 0.1060, 0.0300), (0.0260, 0.0400, 0.0340)),                                          # where the cartridges go in
                    ext([(-0.0620, 0.0520), (0.0260, 0.0480), (0.0340, 0.0680), (-0.0560, 0.0680)], 0.0235, 0.08, "x", "dark")])
piece(lower, bevel=0.0014, line=0.28, step=0.050, paint=low(0.03, 0.085, 0.35))
# brass side plate, let into the right flank: the one big warm shape
plate = carve(ext([(-0.0600, 0.0532), (0.0250, 0.0493), (0.0322, 0.0668), (-0.0544, 0.0668)], 0.0200, 0.0262, "x", "brass"),
              cuts=[block((0.029, -0.018, 0.0600), (0.008, 0.052, 0.0022), "dark", tip=-1.5)])
piece(plate, bevel=0.0007)
# seam between upper and lower
piece(ext([(-0.1180, 0.0785), (0.1290, 0.0785), (0.1290, 0.0815), (-0.1180, 0.0815)], -0.0200, 0.0200, "x", "dark"), bevel=0.0)
for y, z, xr in ((0.1140, 0.0640, 0.0425), (-0.0980, 0.0670, 0.0250)):
    for s in (-1, 1):
        screw(s, y, z, xr, r=0.0046 if y > 0 else 0.0040)
# safety lever, left
piece(turned([(-0.0240, 0.0060), (-0.0292, 0.0060)], -0.0200, 0.0640, "steel", sides=14, axis="x"), bevel=0.0008)
piece(ext([(-0.0230, 0.0610), (-0.0230, 0.0670), (0.0000, 0.0655), (0.0020, 0.0625), (-0.0020, 0.0605)], -0.0312, -0.0276, "x", "steel"), bevel=0.0009)

# rail and sights
rail = carve(ext([(-0.0820, 0.1440), (-0.0780, 0.1580), (0.0620, 0.1600), (0.0760, 0.1500), (0.0760, 0.1450)], -0.0120, 0.0120, "x", "polymer"),
             keep=[ext(both([(0.0, 0.17), (0.0090, 0.1700), (0.0115, 0.1570), (0.0085, 0.1525), (0.0085, 0.14), (0.0, 0.14)]), -0.2, 0.2, "y", "polymer")],
             cuts=[block((0, -0.042 + 0.0150 * k, 0.1605), (0.04, 0.0062, 0.0070), "dark") for k in range(7)])
piece(rail, bevel=0.0007, seg=1)
sight = carve(ext([(-0.0850, 0.1540), (-0.0800, 0.1700), (-0.0740, 0.1710), (-0.0560, 0.1560)], -0.0115, 0.0115, "x", "steel_blue"),
              cuts=[ext(both([(0.0, 0.20), (0.0120, 0.20), (0.0030, 0.1630), (0.0, 0.1625)]), -0.2, 0.2, "y", "dark")])
piece(sight, bevel=0.0009, seg=1)

# bolt: in the port, and it goes back with the pump
bolt = carve(turned([(0.0060, 0.0155), (0.0720, 0.0155)], 0.0140, 0.1130, "steel", sides=16),
             cuts=[block((0.031, 0.045, 0.1130), (0.010, 0.040, 0.0050), "dark"), block((0.03, 0.014, 0.1240), (0.02, 0.004, 0.02), "dark")])
piece(bolt, "pump", bevel=0.0010)
piece(ext([(0.0000, 0.1105), (0.0090, 0.1105), (0.0070, 0.1165), (-0.0010, 0.1165)], 0.0220, 0.0500, "x", "steel"), "pump", bevel=0.0012)
piece(turned([(0.0440, 0.0052), (0.0530, 0.0062), (0.0545, 0.0050)], 0.0038, 0.1135, "steel", sides=12, axis="x"), "pump", bevel=0.0008, seg=1)

# four cartridges on the left flank
hold = carve(ext([(-0.0560, 0.0835), (0.0420, 0.0835), (0.0440, 0.0955), (-0.0540, 0.0955)], -0.0385, -0.0240, "x", "grip_leather"), cuts=[])
piece(hold, bevel=0.0014)
for k in range(4):
    y = -0.0430 + 0.0245 * k
    piece(turned([(0.0640, 0.0112, "brass"), (0.0665, 0.0112, "brass"), (0.0665, 0.0100, "brass"), (0.0810, 0.0100, "brass"), (0.0810, 0.0094, "polymer"), (0.1132, 0.0094, "polymer"), (0.1150, 0.0078, "polymer"), (0.1150, 0.0050, "polymer"), (0.1134, 0.0046, "polymer")],
                 -0.0390, y, "brass", sides=10, axis="z"), bevel=0.0)
    piece(ext([(y - 0.0118, 0.0842), (y + 0.0118, 0.0842), (y + 0.0118, 0.0948), (y - 0.0118, 0.0948)], -0.0510, -0.0380, "x", "grip_leather"), bevel=0.0024, seg=1)

# ================================================================== barrels, ink, muzzle
for s in (-1, 1):
    piece(turned([(0.1350, 0.0202), (0.1480, 0.0202), (0.1520, 0.0188), (0.4300, 0.0184)], s * BX, BZ, "steel_blue", sides=20),
          bevel=0.0, line=lambda co: 0.26 * H.smooth(0.018, 0.030, abs(co.x)), paint=lambda co: 0.45 * (1.0 - H.smooth(BZ - 0.014, BZ + 0.004, co.z)))
glass = turned([(0.1310, 0.0200), (0.4200, 0.0200)], 0, TZ, "glass", sides=20)
piece(glass, bevel=0.0, step=0.05)
# ... and its keel, which wells up between the barrels and lies on top of them as a broad ridge: this is
# what the player sees of it, from the window in the yoke to the nose
keel = ext(both([(0.0, 0.1320), (0.0062, 0.1320), (0.0105, 0.1290), (0.0055, 0.1190), (0.0045, 0.1150), (0.0045, 0.0850), (0.0, 0.0850)]), 0.1125, 0.4980, "y", "glass")
piece(keel, bevel=0.0, step=0.05)
for y in (0.2250, 0.3300):                                # straps over it
    piece(ext(both([(0.0, 0.1346), (0.0110, 0.1346), (0.0190, 0.1290), (0.0190, 0.1200), (0.0, 0.1200)]), y, y + 0.0065, "y", "steel_blue"), bevel=0.0009, seg=1)
piece(turned([(0.1290, 0.0226), (0.1385, 0.0226)], 0, TZ, "brass", sides=18), bevel=0.0010, seg=1)
# the clamp that ties barrels and tube together, and the tube's front cap
clamp_end = both([(0.0, 0.1335), (0.0340, 0.1335), (0.0458, 0.1230), (0.0458, 0.1010), (0.0265, 0.0720), (0.0210, 0.0540), (0.0120, 0.0470), (0.0, 0.0470)])
clamp = carve(ext([(0.3800, 0.04), (0.3800, 0.14), (0.3960, 0.14), (0.3960, 0.04)], -0.05, 0.05, "x", "steel_blue"), keep=[ext(clamp_end, 0.3, 0.5, "y", "steel_blue")],
              cuts=[block((0, 0.388, 0.1290), (0.0256, 0.03, 0.0250), "dark")])
piece(clamp, bevel=0.0013, line=0.20)
for s in (-1, 1):
    screw(s, 0.3880, 0.1110, 0.0458, r=0.0040, mat="brass")
piece(turned([(0.4060, 0.0226), (0.4200, 0.0226)], 0, TZ, "brass", sides=18), bevel=0.0010, seg=1)

# the nose: one raked block for both muzzles, split down the middle so that the ink shows to the very end
RAKE = 0.34                      # how much further forward it reaches per metre of height
nose_plan = both([(0.0, 0.60), (0.0560, 0.60), (0.0580, 0.5150), (0.0560, 0.4640), (0.0460, 0.4160), (0.0, 0.4160)])
nose_end = both([(0.0, 0.1510), (0.0330, 0.1510), (0.0580, 0.1290), (0.0580, 0.0940), (0.0360, 0.0620), (0.0, 0.0620)])
face = lambda z: 0.5300 + RAKE * (z - BZ)
slit = lambda y, z0, z1: [(y, z0), (y + 0.0076, z0), (y + 0.0076 + (z1 - z0) * RAKE, z1), (y + (z1 - z0) * RAKE, z1)]
# a blued collar, set in, so that the nose reads as a part screwed on
collar = carve(ext([(0.4165, 0.0660), (0.4165, 0.1400), (0.4320, 0.1400), (0.4320, 0.0660)], -0.06, 0.06, "x", "steel_blue"),
               keep=[ext(both([(0.0, 0.1390), (0.0300, 0.1390), (0.0440, 0.1260), (0.0440, 0.0960), (0.0300, 0.0700), (0.0, 0.0700)]), 0.3, 0.5, "y", "steel_blue")])
piece(collar, bevel=0.0012)
nose = carve(ext([(0.4290, 0.0680), (0.4290, 0.1370), (0.4430, 0.1480), (face(0.151) - 0.012, 0.1510), (face(0.144) + 0.002, 0.1440), (face(0.0700), 0.0700), (face(0.0620) - 0.010, 0.0620), (0.4420, 0.0600)], -0.07, 0.07, "x", "gunmetal"),
             keep=[ext(nose_plan, 0.0, 0.2, "z", "gunmetal"), ext(nose_end, 0.3, 0.7, "y", "gunmetal")],
             cuts=[ext([(0.4900, 0.04), (0.5000, 0.17), (0.60, 0.17), (0.60, 0.04)], -0.0045, 0.0045, "x", "polymer")]
             + [turned([(0.4700, 0.0192), (0.5900, 0.0192)], s * BX, BZ, "dark", sides=20) for s in (-1, 1)]
             + [ext([(0.4500, 0.0860), (0.5060, 0.0860), (0.5195, 0.1255), (0.4635, 0.1255)], min(s * 0.0545, s * 0.09), max(s * 0.0545, s * 0.09), "x", "gunmetal") for s in (-1, 1)]
             + [ext(slit(y, 0.0905, 0.1210), s * 0.0450, s * 0.09, "x", "dark") for s in (-1, 1) for y in (0.4570, 0.4725, 0.4880)]
             + [ext([(x0 * s, y - 0.25 * x0), (x1 * s, y - 0.25 * x1), (x1 * s, y + 0.0075 - 0.25 * x1), (x0 * s, y + 0.0075 - 0.25 * x0)], 0.1440, 0.17, "z", "dark") for s in (-1, 1) for x0, x1 in ((0.0110, 0.0330),) for y in (0.4880, 0.5040)], deep=1)
piece(nose, bevel=0.0021, line=0.30, step=0.050, paint=lambda co: 0.55 * H.smooth(0.495, 0.540, co.y))
for s in (-1, 1):
    # the barrels' own crowns, cut to the same rake, a little proud of it
    crown = carve(turned([(0.4800, 0.0196), (0.5800, 0.0196)], s * BX, BZ, "steel", sides=18),
                  cuts=[turned([(0.4700, 0.0160), (0.5900, 0.0160)], s * BX, BZ, "dark", sides=18),
                        ext([(face(0.05) + 0.0025, 0.05), (face(0.17) + 0.0025, 0.17), (0.65, 0.17), (0.65, 0.05)], -0.08, 0.08, "x", "steel")])
    piece(crown, bevel=0.0)
    piece(turned([(0.4700, 0.0164), (0.4830, 0.0164)], s * BX, BZ, "dark", sides=16), bevel=0.0)      # the dark at the end of the bore
# a blued chin under the nose
chin = ext([(0.4360, 0.0600), (0.4480, 0.0500), (0.4880, 0.0500), (0.5000, 0.0640)], -0.0160, 0.0160, "x", "steel_blue")
piece(chin, bevel=0.0016, line=0.22)
piece(ext([(0.4460, 0.1480), (0.4500, 0.1560), (0.4640, 0.1715), (0.4690, 0.1715), (0.4690, 0.1480)], -0.0028, 0.0028, "x", "steel_blue"), bevel=0.0007)
piece(turned([(0.4655, 0.0031), (0.4700, 0.0031)], 0, 0.1690, "brass", sides=12), bevel=0.0004)

# ================================================================== pump
PX = 0.0425
pump_end = both([(0.0, 0.1120), (PX, 0.1120), (PX + 0.0020, 0.0980), (0.0392, 0.0620), (0.0260, 0.0350), (0.0, 0.0320)])
pump = carve(ext([(0.2150, 0.0960), (0.3420, 0.0960), (0.3520, 0.0840), (0.3520, 0.0480), (0.3400, 0.0340), (0.3180, 0.0390), (0.2300, 0.0390), (0.2130, 0.0450), (0.2060, 0.0700)], -0.06, 0.06, "x", "polymer"),
             keep=[ext(pump_end, 0.1, 0.5, "y", "polymer"),
                   ext(both([(0.0, 0.36), (0.0390, 0.36), (0.0445, 0.3440), (0.0445, 0.3300), (0.0405, 0.3140), (0.0405, 0.2360), (0.0440, 0.2200), (0.0440, 0.2120), (0.0400, 0.2000), (0.0, 0.2000)]), 0.0, 0.2, "z", "polymer")],
             cuts=[turned([(0.1, 0.0206), (0.5, 0.0206)], s * BX, BZ, "dark", sides=16) for s in (-1, 1)]
             + [turned([(0.1, 0.0212), (0.5, 0.0212)], 0, TZ, "dark", sides=16), block((0, 0.28, 0.1050), (0.050, 0.3, 0.030), "dark")]
             + [ext([(y, 0.0250), (y + 0.0062, 0.0250), (y + 0.0062, 0.0600), (y + 0.0192, 0.0885), (y + 0.0125, 0.0885), (y, 0.0600)], s * 0.0352, s * 0.09, "x", "dark")
                for s in (-1, 1) for y in (0.2260, 0.2440, 0.2620, 0.2800, 0.2980)]
             )
piece(pump, "pump", bevel=0.0017, line=0.28, step=0.070, paint=low(0.035, 0.09, 0.3))
for s in (-1, 1):
    bar([(0.0460, 0.0590), (0.2150, 0.0590)], 0.0060, 0.0015, "steel", "pump", bevel=0.0)
    q = H.Part.all[-1]
    bmesh.ops.translate(q.bm, vec=V(s * 0.0212, 0, 0), verts=q.bm.verts[:])

# ================================================================== grip, trigger
# (28 to 33 mm wide, 47 deep; with the leather 36 at the palm)
rows = [(-0.0150, 0.0420, 0.0270, 0.0155, 2.6, -0.06), (-0.0160, 0.0250, 0.0255, 0.0152, 2.6, 0.02), (-0.0200, 0.0080, 0.0236, 0.0154, 2.6, 0.10),
        (-0.0265, -0.0120, 0.0236, 0.0164, 2.7, 0.16), (-0.0335, -0.0320, 0.0228, 0.0162, 2.7, 0.18), (-0.0400, -0.0520, 0.0226, 0.0154, 2.7, 0.16), (-0.0455, -0.0700, 0.0240, 0.0156, 2.8, 0.12), (-0.0480, -0.0780, 0.0250, 0.0162, 2.8, 0.10)]
piece(rings(rows, "polymer", sides=16), bevel=0.0, line=0.28, paint=lambda co: 0.35 * (1.0 - H.smooth(0.0, 0.05, abs(co.z + 0.02))))
# leather scales on both sides of the grip, with a raked cut through them
for s in (-1, 1):
    scale = carve(ext([(-0.0330, 0.0200), (0.0000, 0.0220), (-0.0020, 0.0060), (-0.0110, -0.0100), (-0.0240, -0.0620), (-0.0610, -0.0560), (-0.0480, -0.0180)], min(0, s * 0.03), max(0, s * 0.03), "x", "grip_leather"),
                  keep=[rings([(y, z, d * 1.05, w + 0.0019, q, l) for y, z, d, w, q, l in rows[::2] + rows[-1:]], "grip_leather", sides=16)],
                  cuts=[block((s * 0.0200, -0.034, -0.026), (0.0070, 0.07, 0.0020), "dark", tip=-28), block((s * 0.0200, -0.037, -0.036), (0.0070, 0.07, 0.0020), "dark", tip=-28), block((s * 0.0200, -0.031, -0.016), (0.0070, 0.07, 0.0020), "dark", tip=-28)])
    piece(scale, bevel=0.0007, angle=40.0, seg=1)
    screw(s, -0.0190, 0.0120, 0.0170, r=0.0036, mat="brass")
cap = carve(ext([(-0.0760, -0.0750), (-0.0230, -0.0800), (-0.0220, -0.0880), (-0.0780, -0.0840)], -0.0200, 0.0200, "x", "gunmetal"), keep=[ext(both([(0.0, -0.0210), (0.0130, -0.0210), (0.0182, -0.0330), (0.0182, -0.0660), (0.0130, -0.0790), (0.0, -0.0790)]), -0.2, 0.2, "z", "gunmetal")])
piece(cap, bevel=0.0012, line=0.20, seg=1)

bar(smooth_path([(0.0500, 0.0420), (0.0465, 0.0250), (0.0480, 0.0100), (0.0570, 0.0000)], 5), [0.0080, 0.0070, 0.0062, 0.0053, 0.0042], 0.0042, "steel", "trigger", bevel=0.0010, seg=1)
bar([(-0.0060, 0.0110), (0.0280, -0.0065), (0.0620, -0.0080), (0.0780, 0.0020), (0.0830, 0.0340)], [0.0060, 0.0052, 0.0052, 0.0060, 0.0085], 0.0078, "gunmetal", bevel=0.0013, line=0.22)

# ================================================================== stock
end_st = both([(0.0, 0.1200), (0.0080, 0.1200), (0.0175, 0.1080), (0.0175, -0.0450), (0.0090, -0.0560), (0.0, -0.0560)])
stock = carve(ext([(-0.1150, 0.1080), (-0.1500, 0.1120), (-0.2840, 0.1060), (-0.2880, -0.0480), (-0.2700, -0.0510), (-0.1560, 0.0300), (-0.1150, 0.0560)], -0.03, 0.03, "x", "polymer"),
              keep=[ext(end_st, -0.5, 0.0, "y", "polymer")],
              cuts=[ext([(-0.1680, 0.0760), (-0.2600, 0.0720), (-0.2600, 0.0000), (-0.2480, -0.0060), (-0.1760, 0.0440)], -0.05, 0.05, "x", "polymer"),
                    *[ext([(-0.1480, 0.0560), (-0.1300, 0.0630), (-0.1300, 0.0900), (-0.1480, 0.0930)], s * 0.0135, s * 0.05, "x", "dark") for s in (-1, 1)],
                    *[turned([(-0.05, 0.0042), (0.05, 0.0042)], y, z, "dark", sides=10, axis="x") for y, z in ((-0.1800, 0.0270), (-0.1985, 0.0137), (-0.2170, 0.0004))],
                    ext([(-0.2700, -0.0250), (-0.2760, -0.0250), (-0.2760, 0.0000), (-0.2700, 0.0000)], -0.05, 0.05, "x", "dark")], deep=1)
piece(stock, bevel=0.0017, line=0.28, step=0.06, paint=lambda co: 0.4 * (1.0 - H.smooth(-0.05, 0.06, co.z)))
# cheek piece
cheek = carve(ext([(-0.1620, 0.0820), (-0.1560, 0.1165), (-0.2700, 0.1115), (-0.2640, 0.0785)], -0.03, 0.03, "x", "grip_leather"),
              keep=[ext(both([(0.0, 0.1180), (0.0095, 0.1175), (0.0205, 0.1050), (0.0205, 0.0700), (0.0, 0.0700)]), -0.5, 0.0, "y", "grip_leather")],
              cuts=[block((0, -0.2530, 0.1), (0.06, 0.0020, 0.06), "dark", tip=4), block((0, -0.1740, 0.1), (0.06, 0.0020, 0.06), "dark", tip=-4)])
piece(cheek, bevel=0.0018, seg=1)
for s in (-1, 1):
    for y in (-0.1660, -0.2610):
        screw(s, y, 0.0900, 0.0200, r=0.0030, mat="brass")
piece(ext([(-0.2825, 0.1060), (-0.2910, 0.1070), (-0.2950, -0.0500), (-0.2865, -0.0500)], -0.0173, 0.0173, "x", "brass"), bevel=0.0010)
butt = carve(ext([(-0.2905, 0.1100), (-0.3060, 0.1120), (-0.3100, 0.0700), (-0.3090, 0.0200), (-0.3150, -0.0540), (-0.2945, -0.0540)], -0.03, 0.03, "x", "polymer"),
             keep=[ext(both([(0.0, 0.1130), (0.0130, 0.1130), (0.0205, 0.1000), (0.0205, -0.0440), (0.0130, -0.0560), (0.0, -0.0560)]), -0.5, 0.0, "y", "polymer")],
             cuts=[block((0, -0.3140, z), (0.06, 0.0140, 0.0045), "dark") for z in (-0.0280, -0.0100, 0.0080, 0.0260, 0.0440, 0.0620, 0.0800)])
piece(butt, bevel=0.0014, line=0.28, seg=1)
# the steel ring where stock and receiver meet
piece(ext([(-0.1140, 0.0520), (-0.1230, 0.0520), (-0.1230, 0.1120), (-0.1140, 0.1120)], -0.0200, 0.0200, "x", "steel_blue"), bevel=0.0016)

# the cartridge that goes in during a reload (shrunk to nothing until then)
piece(turned([(0.0760, 0.0112), (0.0785, 0.0112), (0.0785, 0.0100), (0.0920, 0.0100), (0.0920, 0.0094, "polymer"), (0.1240, 0.0094, "polymer"), (0.1260, 0.0070, "polymer")], 0, 0.0540, "brass", sides=14), "shell", bevel=0.0)


# ------------------------------------------------------------------ the outline, and out
def outline(arm, name):
    """One inside-out mesh of the big solids as they were before the bevel; weight in vertex colour G."""
    bm = bmesh.new()
    lay = bm.verts.layers.float_color.new("Col")
    bone = bm.verts.layers.int.new("bone")
    names = sorted(set(b for _, b, _ in HULLS))
    for me, b, line in HULLS:
        t = bmesh.new()
        t.from_mesh(me)
        bmesh.ops.remove_doubles(t, verts=t.verts[:], dist=0.0006)
        bmesh.ops.triangulate(t, faces=t.faces[:])
        bmesh.ops.recalc_face_normals(t, faces=t.faces[:])
        vs = [bm.verts.new(v.co) for v in t.verts]
        for v in vs:
            v[lay] = (1.0, line(v.co) if callable(line) else line, 1.0, 1.0)
            v[bone] = names.index(b)
        for f in t.faces:
            bm.faces.new([vs[v.index] for v in reversed(f.verts)]).smooth = True
        t.free()
    which = [v[bone] for v in bm.verts]
    me = bpy.data.meshes.new(name)
    bm.verts.layers.int.remove(bone)
    bm.to_mesh(me)
    bm.free()
    me.materials.append(H._MAT_OBJS[-1])
    me.color_attributes.active_color = me.color_attributes["Col"]
    me.color_attributes.render_color_index = 0        # the exporter takes this one
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    for i, b in enumerate(names):
        ob.vertex_groups.new(name=b).add([k for k, w in enumerate(which) if w == i], 1.0, 'REPLACE')
    md = ob.modifiers.new("Armature", 'ARMATURE')
    md.object = arm
    ob.parent = arm
    return len(me.polygons)


arm, body, _ = H.finish("Scatter", None, hull=False, shadow=True, shadow_tris=420)
n = outline(arm, body.name + "Hull")
out = os.path.join(W.OUT, "scatter.glb")
H.export(out)
import weapon_lib2
weapon_lib2.pack("scatter", out)
tris = sum(len(p.vertices) - 2 for p in body.data.polygons)
by = {}
for k, ln in COUNT:
    by[ln] = by.get(ln, 0) + k
print("TOP PIECES (tris, line):", sorted(((k, ln) for ln, k in by.items()), reverse=True)[:22])
kb = os.path.getsize(out) / 1024.0
print("WEAPON scatter: %d tris + %d outline = %d, %.0f KB, %d surfaces%s" % (tris, n, tris + n, kb, len(set(p.material_index for p in body.data.polygons)),
      "   OVER BUDGET" if tris + n > 15000 or kb > 900 else ""))

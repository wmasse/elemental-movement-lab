# Shared kit for the hero build scripts (tools/<element>_character_build.py).
#
# A hero is ONE skinned mesh on ONE armature plus an outline hull, written to a .glb that
# scripts/characters/figure.gd loads at runtime. The kit holds everything the five builds
# have in common, so a hero script is only its design:
#
#   Rig            bones (all point straight up with zero roll: rest orientation = armature space,
#                  which is what the character scripts' own forward kinematics expect)
#   Clay           organic volumes: overlapping lofts / balls / capsules FUSED into one surface
#                  (voxel remesh + smoothing), the way a sculptor blocks a figure out of primitives
#   Surf           ask a fused volume for a point on its surface (angle round an axis, height,
#                  offset): garments are sheets laid on the body at a fixed distance
#   sheet / band / plate / tube / horn / gem      costume pieces with real thickness;
#                  hard pieces get chamfered edges that catch the ink line and the light
#   hand()         a real hand: palm, thumb, four fingers with fat tips, knuckles
#   Part           geometry that shares one weight function (weights are functions of the bind
#                  position, so layers lying on top of each other always move together)
#   finish()       join, bake per-vertex ambient occlusion and line weight into vertex colour,
#                  build the outline hull (welded, smooth normals, flipped), export
#
# Vertex colour (COLOR_0) of the body mesh:  R = ambient occlusion (1 open, 0 buried)
#                                            G = outline weight (0 none, 0.5 standard, 1 double);
#                                                varied inside a part by finish(): heavier on the
#                                                underside and in the shade, lighter on top
#                                            B = painted wash (1 none, lower = a darker pooled wash:
#                                                cloth folds, gradients; Part(paint=fn) or paint_*())
#                                            A = edge (1 flat, lower = a convex edge: bevels, rims, cut
#                                                corners). The shader draws a lighter line there for
#                                                materials with "edge_light" (worn metal, chipped stone).
#                                                Part(edge=0..1) scales it; default 1 for hard parts.
# The hull mesh ("<Name>Hull", material "ink_hull") carries the same G.
# "<Name>_Shadow" is a small shrunken copy of the whole figure that only casts the shadow
# (one draw per shadow cascade instead of one per surface; scripts/characters/figure.gd).
# Face bones (children of "head", driven by scripts/characters/face.gd; all optional):
#   eye_L / eye_R, brow_L / brow_R, mouth, jaw  -- see face.gd for what each one does.
# Hands (hand2): fingers_a/b_<tag> (middle, ring, little), index_a/b_<tag>, thumb_a/b_<tag>.
#
# Authoring space (Blender): x = character's right, y = forward, z = up, feet at z = 0.
# glTF export turns that into Godot's x right, y up, -z forward.
import bpy, bmesh, math, os, sys, random
from math import sin, cos, pi, radians, sqrt, exp, atan2
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree

MATS = []            # material names in slot order (without prefix)
_MAT_OBJS = []
_PREFIX = ""


def V(x, y, z):
    return Vector((x, y, z))


def sgn(v):
    return 1.0 if v >= 0 else -1.0


def clamp01(x):
    return min(max(x, 0.0), 1.0)


def smooth(a, b, x):
    """0 at a, 1 at b (either order), smoothstep between."""
    t = clamp01((x - a) / (b - a))
    return t * t * (3 - 2 * t)


def lerp(a, b, t):
    return a + (b - a) * t


def catmull(vals, t):
    n = len(vals)
    t = min(max(t, 0.0), n - 1.0)
    i = min(int(t), n - 2)
    f = t - i
    p0 = vals[max(i - 1, 0)]
    p1 = vals[i]
    p2 = vals[i + 1]
    p3 = vals[min(i + 2, n - 1)]
    return 0.5 * ((2 * p1) + (-p0 + p2) * f + (2 * p0 - 5 * p1 + 4 * p2 - p3) * f * f
                  + (-p0 + 3 * p1 - 3 * p2 + p3) * f * f * f)


# ------------------------------------------------------------------ scene / materials
def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    del MATS[:]
    del _MAT_OBJS[:]
    del Part.all[:]
    del GROUPS[:]
    group("body")
    del Rig.bones[:]
    Rig.at.clear()


def srgb_to_lin(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def make_materials(pal, prefix=""):
    """pal: {name: "#rrggbb"} in slot order. Material names are prefix + name: the skins
    (scripts/skins/skins.gd) and the shading table of the character script find them by name."""
    global _PREFIX
    _PREFIX = prefix
    for name, hexv in pal.items():
        h = hexv.lstrip("#")
        rgb = [srgb_to_lin(int(h[i:i + 2], 16) / 255.0) for i in (0, 2, 4)]
        m = bpy.data.materials.new(prefix + name)
        m.diffuse_color = (*rgb, 1.0)
        try:
            m.use_nodes = True
        except Exception:
            pass
        nt = m.node_tree
        if nt is not None:
            bsdf = next((n for n in nt.nodes if n.type == 'BSDF_PRINCIPLED'), None)
            if bsdf is None:
                nt.nodes.clear()
                bsdf = nt.nodes.new('ShaderNodeBsdfPrincipled')
                outn = nt.nodes.new('ShaderNodeOutputMaterial')
                nt.links.new(bsdf.outputs[0], outn.inputs[0])
            bsdf.inputs['Base Color'].default_value = (*rgb, 1.0)
            bsdf.inputs['Roughness'].default_value = 1.0
            bsdf.inputs['Metallic'].default_value = 0.0
        MATS.append(name)
        _MAT_OBJS.append(m)
    ink = bpy.data.materials.new("ink_hull")
    ink.diffuse_color = (0.02, 0.015, 0.04, 1.0)
    _MAT_OBJS.append(ink)


def mi(name):
    return MATS.index(name)


# ------------------------------------------------------------------ skeleton
class Rig:
    bones = []      # (name, head, parent)
    at = {}
    ori = {}        # optional: name -> (bone's up axis, bone's z axis) at rest; default is straight up

    @staticmethod
    def bone(name, head, parent):
        Rig.bones.append((name, head.copy(), parent))
        Rig.at[name] = head.copy()

    @staticmethod
    def chain(names, points, parent):
        for i, (n, p) in enumerate(zip(names, points)):
            Rig.bone(n, p, parent if i == 0 else names[i - 1])


def w_one(name):
    return lambda co: {name: 1.0}


def w_z(stops, soft=0.05):
    """Weights by height. stops = [(bone, z), ...] in ASCENDING z: each bone takes over above
    its z (the first entry's z is ignored: it owns everything below the second).
    soft = half width of each blend (a number, or one per stop)."""
    def f(co):
        w = {}
        rem = 1.0
        for i in range(len(stops) - 1, 0, -1):
            sf = soft[i] if isinstance(soft, (list, tuple)) else soft
            s = smooth(stops[i][1] - sf, stops[i][1] + sf, co.z)
            w[stops[i][0]] = w.get(stops[i][0], 0.0) + rem * s
            rem *= 1 - s
        w[stops[0][0]] = w.get(stops[0][0], 0.0) + rem
        return w
    return f


def w_chain(names, cuts, param, soft=0.09):
    """Weights along a cloth chain. param(co) -> 0..1 down the chain; cuts = where each next
    bone takes over."""
    def f(co):
        v = param(co)
        w = {}
        rem = 1.0
        for i, c in enumerate(cuts):
            s = smooth(c - soft, c + soft, v)
            w[names[i]] = rem * (1 - s)
            rem *= s
        w[names[len(cuts)]] = rem
        return w
    return f


def w_mix(fa, fb, t_fn):
    """Blend two weight functions: t_fn(co) = 0 -> fa, 1 -> fb."""
    def f(co):
        t = clamp01(t_fn(co))
        w = {}
        for k, x in fa(co).items():
            w[k] = w.get(k, 0.0) + x * (1 - t)
        for k, x in fb(co).items():
            w[k] = w.get(k, 0.0) + x * t
        return w
    return f


# ------------------------------------------------------------------ parts
# Every Part belongs to a named GROUP (head, torso, arms, legs, back, prop, cloth ...). Each
# group is exported as its own mesh "<Hero>_<group>" with its own outline "<Hero>_<group>Hull",
# all on the one skeleton, so a skin can hide or replace a whole group. Call group("head")
# before building that section; Parts made afterwards belong to it.
GROUPS = []
_GROUP = ["body"]


def group(name):
    _GROUP[0] = name
    if name not in GROUPS:
        GROUPS.append(name)


class Part:
    """Geometry that shares one weight function.
    line: outline weight (0.5 standard).  ao: how strongly baked occlusion shows (cloth that
    flies should take less).  hard: chamfer + sharp shading (bevel width in metres, 0 = soft).
    scale = (pivot, factor) applied after the weights are worked out."""
    all = []

    def __init__(self, name, wfn, line=0.5, ao=1.0, hard=0.0, scale=None, sharp=None, paint=None, vary=1.0,
                 edge=None):
        self.name = name
        self.wfn = wfn if callable(wfn) else w_one(wfn)
        self.line = line
        self.ao = ao
        self.hard = hard
        self.scale = scale
        self.sharp = sharp      # auto-sharp angle in degrees (None: 180 for soft, 42 for hard)
        self.paint = paint      # fn(co) -> 0..1: how dark the painted wash is there (0 = none)
        self.vary = vary        # how much finish() varies the line weight inside this part
        self.edge = (1.0 if hard > 0.0 else 0.3) if edge is None else edge      # strength of the baked edge line
        self.group = _GROUP[0]
        self.bm = bmesh.new()
        Part.all.append(self)

    def merge(self, tmp, recalc=True):
        if recalc:
            bmesh.ops.recalc_face_normals(tmp, faces=tmp.faces[:])
        me = bpy.data.meshes.new("tmp")
        tmp.to_mesh(me)
        tmp.free()
        self.bm.from_mesh(me)
        bpy.data.meshes.remove(me)

    def add_mesh(self, me):
        self.bm.from_mesh(me)

    def finish(self, bone_names):
        me = bpy.data.meshes.new(self.name)
        self.bm.to_mesh(me)
        self.bm.free()
        for m in _MAT_OBJS[:-1]:
            me.materials.append(m)
        ob = bpy.data.objects.new(self.name, me)
        bpy.context.scene.collection.objects.link(ob)
        if self.hard > 0.0:
            md = ob.modifiers.new("bev", 'BEVEL')
            md.width = self.hard
            md.segments = 2
            md.limit_method = 'ANGLE'
            md.angle_limit = radians(32)
            md.profile = 0.6
            md.miter_outer = 'MITER_ARC'
            _apply(ob)
            me = ob.data
        me.polygons.foreach_set("use_smooth", [True] * len(me.polygons))
        ang = self.sharp if self.sharp is not None else (40.0 if self.hard > 0.0 else 180.0)
        if ang < 179.0:
            try:
                me.set_sharp_from_angle(angle=radians(ang))
            except Exception as e:
                print("set_sharp_from_angle failed:", e)
        # weights from the bind position
        for v in me.vertices:
            w = self.wfn(v.co)
            items = sorted(w.items(), key=lambda kv: -kv[1])[:4]
            tot = sum(x for _, x in items)
            assert tot > 0, self.name
            for bn, x in items:
                assert bn in bone_names, "%s: unknown bone %s" % (self.name, bn)
                if x / tot < 0.004:
                    continue
                g = ob.vertex_groups.get(bn) or ob.vertex_groups.new(name=bn)
                g.add([v.index], x / tot, 'REPLACE')
        dk = me.attributes.new("dark", 'FLOAT', 'POINT')
        if self.paint is not None:
            dk.data.foreach_set("value", [clamp01(self.paint(v.co)) for v in me.vertices])
        vr = me.attributes.new("vary", 'FLOAT', 'POINT')
        vr.data.foreach_set("value", [self.vary] * len(me.vertices))
        ek = me.attributes.new("edgek", 'FLOAT', 'POINT')
        ek.data.foreach_set("value", [self.edge] * len(me.vertices))
        if self.scale:
            pv, k = self.scale
            for v in me.vertices:
                v.co = pv + (v.co - pv) * k
        col = me.color_attributes.new("Col", 'FLOAT_COLOR', 'POINT')
        vals = []
        for v in me.vertices:
            vals.extend((1.0, self.line, self.ao, 1.0))
        col.data.foreach_set("color", vals)
        ga = me.attributes.new("grp", 'INT', 'FACE')
        ga.data.foreach_set("value", [GROUPS.index(self.group)] * len(me.polygons))
        self.ob = ob
        return ob


def paint_grad(z0, z1, amount=0.3, power=1.0):
    """Painted gradient by height: `amount` dark at z0, none at z1 (either order)."""
    return lambda co: amount * (1.0 - smooth(z0, z1, co.z)) ** power


def paint_folds(n, amount=0.3, ztop=1.0, zbot=0.0, centre=(0.0, 0.0), phase=0.0, sharp=2.0, grad=0.0):
    """Painted cloth folds for a garment hanging round the z axis: n soft dark stripes that
    start at ztop and deepen toward zbot, plus an optional overall darkening toward the hem."""
    def f(co):
        a = atan2(co.y - centre[1], co.x - centre[0])
        v = clamp01((ztop - co.z) / max(ztop - zbot, 1e-6))
        st = (0.5 + 0.5 * sin(a * n + phase + 0.8 * sin(a * 2.0 + phase))) ** sharp
        return amount * st * v ** 0.7 + grad * v
    return f


def paint_add(*fns):
    return lambda co: sum(f(co) for f in fns)


def turn_around():
    """Turn everything built so far half a turn about the vertical axis (for a skeleton whose
    front is -y). Call once, after building and before finish()."""
    def flip(co):
        return V(-co.x, -co.y, co.z)
    for i, (n, h, p) in enumerate(Rig.bones):
        Rig.bones[i] = (n, flip(h), p)
        Rig.at[n] = flip(h)
    for p in Part.all:
        for v in p.bm.verts:
            v.co = flip(v.co)
        p.wfn = (lambda co, f=p.wfn: f(flip(co)))
        if p.paint is not None:
            p.paint = (lambda co, f=p.paint: f(flip(co)))
        if p.scale:
            p.scale = (flip(p.scale[0]), p.scale[1])


def _apply_keep_groups(ob):
    """Apply the modifiers of a skinned mesh and keep its vertex groups (weights survive a
    decimate because the groups stay on the object)."""
    dg = bpy.context.evaluated_depsgraph_get()
    ev = ob.evaluated_get(dg)
    me2 = bpy.data.meshes.new_from_object(ev, depsgraph=dg, preserve_all_data_layers=True)
    old = ob.data
    ob.modifiers.clear()
    ob.data = me2
    bpy.data.meshes.remove(old)


def _apply(ob):
    dg = bpy.context.evaluated_depsgraph_get()
    ev = ob.evaluated_get(dg)
    me2 = bpy.data.meshes.new_from_object(ev, depsgraph=dg)
    old = ob.data
    ob.modifiers.clear()
    ob.data = me2
    bpy.data.meshes.remove(old)


# ------------------------------------------------------------------ lofts
class Loft:
    """Tube through key cross-sections, smoothly interpolated (Catmull-Rom).
    key = (centre, rx, rf, rb, n): half-width, front radius, back radius, superellipse power."""

    def __init__(self, keys, ref=None):
        self.c = [k[0] for k in keys]
        self.rx = [k[1] for k in keys]
        self.rf = [k[2] for k in keys]
        self.rb = [(k[3] if len(k) > 3 and k[3] is not None else k[2]) for k in keys]
        self.n = [(k[4] if len(k) > 4 else 2.0) for k in keys]
        self.ref = ref or V(0, 1, 0)
        self.nk = len(keys)

    def frame(self, t):
        c = catmull(self.c, t)
        e = 0.02
        tan = (catmull(self.c, min(t + e, self.nk - 1)) - catmull(self.c, max(t - e, 0)))
        if tan.length < 1e-9:
            tan = V(0, 0, 1)
        tan.normalize()
        s = self.ref.cross(tan)
        if s.length < 1e-6:
            s = V(1, 0, 0)
        s.normalize()
        f = tan.cross(s)
        return c, s, f

    def point(self, t, a, off=0.0):
        c, s, f = self.frame(t)
        rx = max(catmull(self.rx, t), 0.0005) + off
        rf = max(catmull(self.rf, t), 0.0005) + off
        rb = max(catmull(self.rb, t), 0.0005) + off
        n = catmull(self.n, t)
        ca, sa = cos(a), sin(a)
        px = rx * sgn(ca) * abs(ca) ** (2.0 / n)
        py = (rf if sa >= 0 else rb) * sgn(sa) * abs(sa) ** (2.0 / n)
        return c + s * px + f * py

    def t_at_z(self, z):
        lo, hi = 0.0, self.nk - 1.0
        up = self.c[-1].z > self.c[0].z
        for _ in range(40):
            mid = (lo + hi) / 2
            zz = catmull(self.c, mid).z
            if (zz < z) == up:
                lo = mid
            else:
                hi = mid
        return (lo + hi) / 2

    def bm(self, mat=0, sides=14, steps=3, off=0.0, t0=None, t1=None, caps=True):
        bm = bmesh.new()
        t0 = 0.0 if t0 is None else t0
        t1 = self.nk - 1.0 if t1 is None else t1
        nr = max(2, int(round((t1 - t0) * steps)) + 1)
        rings = []
        for i in range(nr):
            t = t0 + (t1 - t0) * i / (nr - 1)
            rings.append([bm.verts.new(self.point(t, 2 * pi * j / sides, off)) for j in range(sides)])
        pick = (lambda c: mi(mat(c))) if callable(mat) else (lambda c: mi(mat) if isinstance(mat, str) else mat)
        for a, b in zip(rings, rings[1:]):
            for j in range(sides):
                k = (j + 1) % sides
                f = bm.faces.new((a[j], a[k], b[k], b[j]))
                f.material_index = pick((a[j].co + a[k].co + b[k].co + b[j].co) / 4)
        if caps:
            for ring, rev in ((rings[0], True), (rings[-1], False)):
                f = bm.faces.new(ring[::-1] if rev else ring)
                f.material_index = pick(ring[0].co)
        return bm

    def build(self, part, mat, sides=14, steps=3, off=0.0, t0=None, t1=None):
        part.merge(self.bm(mat, sides, steps, off, t0, t1))


def vk(z, rx, rf, rb=None, y=0.0, x=0.0, n=2.0):
    return (V(x, y, z), rx, rf, rb, n)


def ball_bm(c, r, mat=0, squash=(1, 1, 1), sides=12, rot=None):
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=sides, v_segments=max(6, sides * 2 // 3), radius=1.0)
    for v in bm.verts:
        p = V(v.co.x * r * squash[0], v.co.y * r * squash[1], v.co.z * r * squash[2])
        if rot is not None:
            p = rot @ p
        v.co = c + p
    m = mi(mat) if isinstance(mat, str) else mat
    for f in bm.faces:
        f.material_index = m
    return bm


def capsule_bm(a, b, ra, rb=None, mat=0, sides=10, flat=1.0, ref=None):
    """Rounded limb segment from a to b; flat < 1 squashes it along the loft's front axis."""
    rb = ra if rb is None else rb
    d = b - a
    ln = d.length
    dn = d / ln
    keys = []
    for k in range(4):
        ang = pi / 2 * k / 3
        keys.append((a - dn * ra * cos(ang) * 0.9, max(ra * sin(ang), 0.0012), max(ra * sin(ang) * flat, 0.0012)))
    for k in range(1, 4):
        f = k / 4.0
        keys.append((a + d * f, lerp(ra, rb, f), lerp(ra, rb, f) * flat))
    for k in range(4):
        ang = pi / 2 * (1 - k / 3)
        keys.append((b + dn * rb * cos(ang) * 0.9, max(rb * sin(ang), 0.0012), max(rb * sin(ang) * flat, 0.0012)))
    if ref is None:
        ref = V(0, 1, 0) if abs(dn.y) < 0.9 else V(1, 0, 0)
    return Loft(keys, ref=ref).bm(mat, sides=sides, steps=2)


# ------------------------------------------------------------------ clay: fused organic volumes
class Clay:
    """Overlapping closed volumes fused into one smooth surface. Each piece keeps its material:
    the fused surface takes the material of the piece it lies on (or mat_fn(co) if given)."""

    def __init__(self, voxel=0.01, smooth_iters=4, smooth_f=0.5, tris=0):
        self.tris = tris       # decimate the fused surface to about this many triangles (0 = keep)
        self.voxel = voxel
        self.smooth_iters = smooth_iters
        self.smooth_f = smooth_f
        self.pieces = []       # (bm)
        self.bvh = None
        self.me = None

    def add(self, bm):
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
        self.pieces.append(bm)
        return self

    def loft(self, keys, mat=0, sides=16, steps=4, ref=None):
        return self.add(Loft(keys, ref=ref).bm(mat, sides=sides, steps=steps))

    def ball(self, c, r, mat=0, squash=(1, 1, 1), rot=None):
        return self.add(ball_bm(c, r, mat, squash, rot=rot))

    def capsule(self, a, b, ra, rb=None, mat=0, flat=1.0, ref=None):
        return self.add(capsule_bm(a, b, ra, rb, mat, flat=flat, ref=ref))

    def fuse(self, mat_fn=None):
        """-> Mesh datablock (not linked) of the fused surface, materials assigned."""
        if self.me is not None:
            return self.me
        src = []
        joined = bmesh.new()
        for bm in self.pieces:
            bm.faces.ensure_lookup_table()
            src.append((BVHTree.FromBMesh(bm), [f.material_index for f in bm.faces]))
            me = bpy.data.meshes.new("piece")
            bm.to_mesh(me)
            joined.from_mesh(me)
            bpy.data.meshes.remove(me)
        me = bpy.data.meshes.new("clay")
        joined.to_mesh(me)
        joined.free()
        ob = bpy.data.objects.new("clay", me)
        bpy.context.scene.collection.objects.link(ob)
        md = ob.modifiers.new("remesh", 'REMESH')
        md.mode = 'VOXEL'
        md.voxel_size = self.voxel
        md.adaptivity = 0.0
        md.use_smooth_shade = True
        if self.smooth_iters > 0:
            sm = ob.modifiers.new("smooth", 'SMOOTH')
            sm.factor = self.smooth_f
            sm.iterations = self.smooth_iters
        _apply(ob)
        if self.tris > 0:
            now = sum(len(p.vertices) - 2 for p in ob.data.polygons)
            if now > self.tris:
                dm = ob.modifiers.new("dec", 'DECIMATE')
                dm.decimate_type = 'COLLAPSE'
                dm.ratio = self.tris / float(now)
                _apply(ob)
        out = ob.data
        bpy.data.objects.remove(ob)
        # materials: nearest source piece
        if len(out.polygons) == 0:
            raise RuntimeError("clay fuse produced nothing (voxel too large?)")
        for p in out.polygons:
            c = p.center
            if mat_fn is not None:
                m = mat_fn(c)
                if m is not None:
                    p.material_index = mi(m) if isinstance(m, str) else m
                    continue
            best = (1e9, 0)
            for bvh, mats in src:
                loc, nrm, idx, dist = bvh.find_nearest(c)
                if loc is not None and dist < best[0]:
                    best = (dist, mats[idx])
            p.material_index = best[1]
        bmt = bmesh.new()
        bmt.from_mesh(out)
        self.bvh = BVHTree.FromBMesh(bmt)
        self._bm = bmt
        self.me = out
        for bm in self.pieces:
            bm.free()
        return out

    def into(self, part, mat_fn=None):
        part.add_mesh(self.fuse(mat_fn))
        return self


class Surf:
    """Query a fused volume (or several) for surface points: cast a ray from outside toward an
    axis. axis(z) -> centre point at that height (default: straight up through `centre`)."""

    def __init__(self, clays, centre=V(0, 0, 0), axis=None, reach=0.8):
        self.clays = clays if isinstance(clays, (list, tuple)) else [clays]
        self.centre = centre
        self.axis = axis
        self.reach = reach

    def hit(self, a, z, off=0.0):
        c = self.axis(z) if self.axis else V(self.centre.x, self.centre.y, z)
        d = V(cos(a), sin(a), 0.0)
        o = c + d * self.reach
        best = None
        for cl in self.clays:
            loc, nrm, idx, dist = cl.bvh.ray_cast(o, -d, self.reach)
            if loc is not None and (best is None or dist < best[2]):
                best = (loc, nrm, dist)
        if best is None:
            return c + d * off
        loc, nrm, dist = best
        # offset mostly along the ray (keeps the sheet's own parametrisation even), a little
        # along the surface normal (keeps the distance true on slopes)
        n = (d * 0.6 + nrm * 0.4)
        n.normalize()
        return loc + n * off

    def r(self, a, z):
        c = self.axis(z) if self.axis else V(self.centre.x, self.centre.y, z)
        p = self.hit(a, z)
        return (p - c).length


# ------------------------------------------------------------------ sheets (cloth, plates)
def sheet(part, fn, nu, nv, mat_out, mat_in=None, mat_rim=None, th=0.012, centre=None, closed_u=False,
          relax=0, mat_fn=None, rim_v=None):
    """Panel with real thickness. fn(u, v) -> point, u and v in 0..1. `centre` is a point on the
    inside so the outer colour faces away from it. mat_fn(u, v) -> material name overrides
    mat_out per face (bands, borders, emblems). relax = smoothing passes over the grid."""
    mat_in = mat_in or mat_out
    mat_rim = mat_rim or mat_out
    P = [[fn(i / nu, j / nv) for j in range(nv + 1)] for i in range(nu + 1)]
    for _ in range(relax):
        Q = [[p.copy() for p in row] for row in P]
        for i in range(nu + 1):
            for j in range(1, nv):
                il = (i - 1) % nu if closed_u else max(i - 1, 0)
                ir = (i + 1) % nu if closed_u else min(i + 1, nu)
                if not closed_u and (i == 0 or i == nu):
                    continue
                Q[i][j] = P[i][j] * 0.5 + (P[il][j] + P[ir][j] + P[i][j - 1] + P[i][j + 1]) * 0.125
        P = Q
    if centre is None:
        centre = sum((p for row in P for p in row), V(0, 0, 0)) / ((nu + 1) * (nv + 1))
    N = [[None] * (nv + 1) for _ in range(nu + 1)]
    vote = 0.0
    for i in range(nu + 1):
        for j in range(nv + 1):
            if closed_u:
                du = P[(i + 1) % nu][j] - P[(i - 1) % nu][j]
            else:
                du = P[min(i + 1, nu)][j] - P[max(i - 1, 0)][j]
            dv = P[i][min(j + 1, nv)] - P[i][max(j - 1, 0)]
            n = du.cross(dv)
            if n.length < 1e-9:
                n = P[i][j] - centre
            n.normalize()
            N[i][j] = n
            vote += n.dot(P[i][j] - centre)
    if vote < 0:
        for row in N:
            for j in range(len(row)):
                row[j] = -row[j]
    bm = bmesh.new()
    nu_v = nu if closed_u else nu + 1
    tf = th if callable(th) else (lambda u, v: th)
    A = [[bm.verts.new(P[i][j]) for j in range(nv + 1)] for i in range(nu_v)]
    B = [[bm.verts.new(P[i][j] - N[i][j] * tf(i / nu, j / nv)) for j in range(nv + 1)] for i in range(nu_v)]

    def quad(vs, want, m):
        try:
            f = bm.faces.new(vs)
        except ValueError:
            return
        f.normal_update()
        if f.normal.dot(want) < 0:
            f.normal_flip()
        f.material_index = mi(m)

    for i in range(nu):
        k = (i + 1) % nu_v
        for j in range(nv):
            n = N[i][j]
            mo = mat_out
            if mat_fn is not None:
                mo = mat_fn((i + 0.5) / nu, (j + 0.5) / nv) or mat_out
            quad((A[i][j], A[k][j], A[k][j + 1], A[i][j + 1]), n, mo)
            quad((B[i][j], B[k][j], B[k][j + 1], B[i][j + 1]), -n, mat_in)
    for i in range(nu):
        k = (i + 1) % nu_v
        for j in (0, nv):
            mid = (A[i][j].co + A[k][j].co) / 2
            inner = (A[i][1 if j == 0 else nv - 1].co + A[k][1 if j == 0 else nv - 1].co) / 2
            quad((A[i][j], A[k][j], B[k][j], B[i][j]), mid - inner, mat_rim)
    if not closed_u:
        for i, i2 in ((0, 1), (nu, nu - 1)):
            for j in range(nv):
                mid = (A[i][j].co + A[i][j + 1].co) / 2
                inner = (A[i2][j].co + A[i2][j + 1].co) / 2
                quad((A[i][j], A[i][j + 1], B[i][j + 1], B[i][j]), mid - inner, mat_rim)
    part.merge(bm, recalc=False)


def drape(name, chains, parent, a0, a1, ztop, tips, radius, mats, th=0.016, notch=0.55, point=1.6,
          flare=0.3, back_shift=0.0, top_in=0.0, cuts=(0.34, 0.67), line=0.6, ao=0.45, per=8, nv=16,
          bands=(0.70, 0.88), ripple=0.03, soft_u=0.35, suffix="abc", wave=0.0, make_bones=True, folds=0.34):
    """ONE continuous cloth (cape, coat skirt) hanging from a ring, its hem cut into flame points:
    one point per bone chain. chains = chain name prefixes, left to right over the angle range
    a0..a1 (radians round the z axis); tips = hem height of each point; between two points the
    hem rises by `notch` (fraction of the length) in a curve of power `point`.
    radius(a, v) -> (centre, rx, ry) of the ellipse the cloth hangs on at v = 0 (top);
    flare widens it toward the hem. mats = (outside, lining, rim, tip colour, band colour).
    Creates the chain bones (<prefix>a, b, c ...) and a Part weighted across neighbouring chains,
    so the chains can swing separately and the cloth still stays in one piece."""
    n = len(chains)
    names = [[c + sfx for sfx in suffix] for c in chains]

    def hem(u):
        x = clamp01(u) * n
        k = min(int(x), n - 1)
        t = x - k
        tip = tips[k]
        up = abs(2 * t - 1) ** point
        # the outer edges of the whole cloth come to a point too, but do not rise
        if (k == 0 and t < 0.5) or (k == n - 1 and t > 0.5):
            up *= 0.35
        return tip + (ztop - tip) * notch * up

    def fn(u, v):
        a = lerp(a0, a1, u)
        zh = hem(u)
        z = ztop - v * (ztop - zh)
        c, rx, ry = radius(a, v)
        sc = 1.0 + flare * v ** 1.2
        if top_in:
            k = min(v / 0.12, 1.0)
            sc *= 1.0 - top_in * (1 - k * k * (3 - 2 * k))
        sc *= 1.0 + ripple * sin(u * n * 2 * pi + 1.0) * v + wave * sin(u * n * pi * 2.0) * v * v
        return V(c.x + rx * sc * cos(a), c.y + ry * sc * sin(a) - back_shift * v, z)

    for k in range(n):
        uc = (k + 0.5) / n
        L = 1.0
        pts = [fn(uc, 0.0)] + [fn(uc, c) for c in cuts]
        if make_bones:      # (False: the bones already exist, e.g. copied from an older skeleton)
            Rig.chain(names[k], pts, parent)

    c0, rx0, ry0 = radius((a0 + a1) / 2, 0.0)

    def wfn(co):
        a = atan2((co.y - c0.y) / ry0, (co.x - c0.x) / rx0)
        while a < a0 - 0.6:
            a += 2 * pi
        while a > a1 + 0.6:
            a -= 2 * pi
        x = clamp01((a - a0) / (a1 - a0)) * n
        k = min(int(x), n - 1)
        t = x - k
        w = {}

        def add(kk, amt):
            if amt <= 0:
                return
            L = ztop - tips[kk]
            v = clamp01((ztop - co.z) / L)
            rem = amt
            for i, c in enumerate(cuts):
                sft = 0.13
                s_ = smooth(c - sft, c + sft, v)
                w[names[kk][i]] = w.get(names[kk][i], 0.0) + rem * (1 - s_)
                rem *= s_
            w[names[kk][len(cuts)]] = w.get(names[kk][len(cuts)], 0.0) + rem

        if t < soft_u and k > 0:
            b = 0.5 - 0.5 * t / soft_u
            add(k - 1, b)
            add(k, 1 - b)
        elif t > 1 - soft_u and k < n - 1:
            b = 0.5 - 0.5 * (1 - t) / soft_u
            add(k + 1, b)
            add(k, 1 - b)
        else:
            add(k, 1.0)
        return w

    def mat_fn(u, v):
        if bands and v > bands[1]:
            return mats[3]
        if bands and v > bands[0]:
            return mats[4]
        return None

    def paint(co):
        # painted folds: a dark stripe down each notch between two points (where the cloth
        # gathers), a fainter one between, deepening toward the hem
        a = atan2((co.y - c0.y) / ry0, (co.x - c0.x) / rx0)
        while a < a0 - 0.6:
            a += 2 * pi
        while a > a1 + 0.6:
            a -= 2 * pi
        u = clamp01((a - a0) / (a1 - a0))
        v = clamp01((ztop - co.z) / max(ztop - min(tips), 1e-6))
        st = (0.5 + 0.5 * cos(u * n * 2 * pi)) ** 3 + 0.45 * (0.5 + 0.5 * cos(u * n * 4 * pi + 2.1)) ** 4
        return folds * (st * (0.25 + 0.75 * v) + 0.25 * (1 - smooth(0.0, 0.16, v)))

    p = Part(name, wfn, line=line, ao=ao, paint=paint if folds > 0 else None)
    ctr = V(c0.x, c0.y, (ztop + min(tips)) / 2)
    sheet(p, fn, per * n, nv, mats[0], mats[1], mats[2], th, ctr, mat_fn=mat_fn)
    return p, fn


def band(part, ring_fn, mat, w, th, sides=20, z_dir=None, bevel=0.35, arc=(0.0, 2 * pi)):
    """A belt / cuff / trim ring with a chamfered rectangular section.
    ring_fn(a) -> (point on the centre line of the band's INNER face, outward direction).
    w = width across (along z_dir, default up), th = how far it stands off."""
    z_dir = z_dir or V(0, 0, 1)
    closed = abs((arc[1] - arc[0]) - 2 * pi) < 1e-6
    n = sides if closed else sides + 1
    c = bevel * min(w, th)
    prof = [(-w / 2, 0.0), (-w / 2, th - c), (-w / 2 + c, th), (w / 2 - c, th), (w / 2, th - c), (w / 2, 0.0)]
    bm = bmesh.new()
    rings = []
    for i in range(n):
        a = arc[0] + (arc[1] - arc[0]) * i / sides
        p, o = ring_fn(a)
        rings.append([bm.verts.new(p + z_dir * s + o * t) for s, t in prof])
    m = mi(mat)
    cnt = sides if closed else sides
    for i in range(cnt):
        a = rings[i]
        b = rings[(i + 1) % n]
        for k in range(len(prof)):
            k2 = (k + 1) % len(prof)
            f = bm.faces.new((a[k], a[k2], b[k2], b[k]))
            f.material_index = m
    if not closed:
        for ring in (rings[0], rings[-1]):
            f = bm.faces.new(ring)
            f.material_index = m
    part.merge(bm)


def loft_band(part, loft, z0, z1, mat, th=0.008, sides=20, off=0.0, bevel=0.35):
    """Band round a Loft between two heights."""
    zc = (z0 + z1) / 2
    t = loft.t_at_z(zc)

    def ring(a):
        p = loft.point(t, a, off)
        c = catmull(loft.c, t)
        o = (p - c)
        o.z = 0
        o.normalize()
        return p, o
    band(part, ring, mat, abs(z1 - z0), th, sides=sides, bevel=bevel)


def surf_band(part, surf, z, w, mat, th=0.008, sides=24, off=0.0, bevel=0.35, tilt=None):
    """Band round a fused volume at height z (tilt(a) -> z offset, for slanted belts)."""
    def ring(a):
        zz = z + (tilt(a) if tilt else 0.0)
        p = surf.hit(a, zz, off)
        return p, V(cos(a), sin(a), 0)
    band(part, ring, mat, w, th, sides=sides, bevel=bevel)


def plate(part, outline, place, th, mat, cuts=1, rim_mat=None):
    """Flat shape cut from `outline` [(x, y), ...] (counter-clockwise), laid on a surface:
    place(x, y, h) -> world point, h = height above the surface. Thickness th."""
    bm = bmesh.new()
    vs = [bm.verts.new(V(x, y, 0)) for x, y in outline]
    f = bm.faces.new(vs)
    res = bmesh.ops.triangulate(bm, faces=[f])
    if cuts:
        bmesh.ops.subdivide_edges(bm, edges=bm.edges[:], cuts=cuts, use_grid_fill=True)
    top = bm.verts[:]
    boundary = [e for e in bm.edges if len(e.link_faces) == 1]
    low = {}
    for v in top:
        low[v] = bm.verts.new(v.co.copy())
    m = mi(mat)
    rm = mi(rim_mat) if rim_mat else m
    for fc in bm.faces[:]:
        fc.material_index = m
        nf = bm.faces.new([low[v] for v in fc.verts][::-1])
        nf.material_index = m
    for e in boundary:
        a, b = e.verts
        nf = bm.faces.new((a, b, low[b], low[a]))
        nf.material_index = rm
    for v in top:
        v.co = place(v.co.x, v.co.y, th)
    for v in low.values():
        v.co = place(v.co.x, v.co.y, -0.004)
    part.merge(bm)


def mirror_outline(pts):
    return pts + [(-x, y) for x, y in reversed(pts) if abs(x) > 1e-6]


def tube(part, pts, rad, mat, sides=8, steps=3, ref=None, flat=1.0):
    """Round tube through points with per-point radius (horns, cords, tassels)."""
    keys = [(p, r, r * flat) for p, r in zip(pts, rad)]
    Loft(keys, ref=ref).build(part, mat, sides=sides, steps=steps)


def gem(part, c, rx, ry, rz, mat, fwd=None):
    """Faceted stud: diamond outline in the plane across `fwd`, pointed along it."""
    fwd = (fwd or V(0, 1, 0)).normalized()
    up = V(0, 0, 1)
    if abs(fwd.dot(up)) > 0.95:
        up = V(0, 1, 0)
    sx = up.cross(fwd).normalized()
    up = fwd.cross(sx).normalized()
    bm = bmesh.new()
    pts = [c + sx * rx, c + up * rz, c - sx * rx, c - up * rz]
    vs = [bm.verts.new(p) for p in pts]
    f0 = bm.verts.new(c + fwd * ry)
    b0 = bm.verts.new(c - fwd * ry)
    for i in range(4):
        for tip in (f0, b0):
            f = bm.faces.new((vs[i], vs[(i + 1) % 4], tip))
            f.material_index = mi(mat)
    part.merge(bm)


def stud(part, c, r, mat, fwd=None, h=None):
    """Round button / rivet (a flattened ball)."""
    fwd = (fwd or V(0, 1, 0)).normalized()
    h = r * 0.6 if h is None else h
    q = V(0, 0, 1).rotation_difference(fwd).to_matrix()
    part.merge(ball_bm(c, r, mat, squash=(1, 1, h / r), sides=10, rot=q))


# ------------------------------------------------------------------ hands
def hand(clay, wrist, sx, mat_palm, mat_fing, scale=1.0, curl=0.25, spread=1.0, thick=1.0, mat_pad=None):
    """Adds a hand to `clay` (fuse with voxel ~0.004). Bind pose: arm hanging, fingers down,
    palm facing the body (toward -sx), thumb forward (+y). `wrist` is the wrist joint, sx = +1
    for the character's right. Returns joint positions for the bones:
    {"knuckle", "mid", "thumb_a", "thumb_b", "palm", "tip"}."""
    s = scale

    def P(x, y, z):      # x toward the body's outside, y forward, z up, relative to the wrist
        return wrist + V(sx * x * s, y * s, z * s)

    pal = V(sx, 0, 0)
    # palm: a rounded slab, thicker at the heel of the thumb
    clay.loft([(P(0, 0.0, 0.012), 0.020 * s * thick, 0.026 * s), (P(0, 0.002, -0.012), 0.022 * s * thick, 0.036 * s),
               (P(-0.002, 0.004, -0.045), 0.023 * s * thick, 0.047 * s), (P(-0.004, 0.004, -0.078), 0.021 * s * thick, 0.049 * s),
               (P(-0.006, 0.004, -0.094), 0.015 * s * thick, 0.042 * s)], mat_palm, sides=14, steps=3)
    clay.ball(P(-0.012, 0.03, -0.04), 0.021 * s, mat_palm, squash=(0.8 * thick, 1.0, 1.35))      # thumb heel
    # fingers: index .. little. (y offset at the knuckle, length, radius)
    fing = ((0.034, 0.078, 0.0115), (0.0115, 0.088, 0.012), (-0.0115, 0.082, 0.0115), (-0.033, 0.066, 0.0105))
    kz = -0.088
    for k, (y, ln, r) in enumerate(fing):
        r *= thick
        a0 = curl * (0.75 + 0.12 * k)            # relaxed: each finger a little more curled
        base = P(-0.006, y, kz + 0.006 - 0.004 * abs(k - 1.2))
        pts = [base]
        ang = 0.0
        d = V(0, 0, -1)
        seg = (0.42, 0.32, 0.26)
        p = base
        for j in range(3):
            ang += a0 * (0.8 if j == 0 else 1.0)
            d = V(-sx * sin(ang), (y / 0.034) * 0.10 * spread, -cos(ang))
            d.normalize()
            p = p + d * ln * seg[j] * s
            pts.append(p)
        rr = [r * s * 1.02, r * s * 0.96, r * s * 0.92, r * s * 1.0]      # fat fingertip
        for j in range(3):
            clay.capsule(pts[j], pts[j + 1], rr[j], rr[j + 1], mat_fing, ref=V(0, 1, 0))
        clay.ball(base + V(sx * 0.006 * s, 0, 0.004 * s), r * s * 1.12, mat_palm)      # knuckle
    # thumb: out of the heel, forward and down, slightly opposed
    t0 = P(-0.008, 0.036, -0.03)
    t1 = P(-0.016, 0.066, -0.062)
    t2 = P(-0.026, 0.078, -0.098)
    clay.capsule(t0, t1, 0.0155 * s * thick, 0.0135 * s * thick, mat_fing)
    clay.capsule(t1, t2, 0.0135 * s * thick, 0.0125 * s * thick, mat_fing)
    if mat_pad:
        clay.ball(P(-0.024, 0.004, -0.05), 0.018 * s, mat_pad, squash=(0.45, 1.25, 1.25))
    return {"knuckle": P(-0.006, 0, kz), "mid": P(-0.012, 0, kz - 0.036), "thumb_a": t0, "thumb_b": t1,
            "palm": P(-0.026, 0.004, -0.05), "tip": P(-0.03, 0, kz - 0.08)}


def w_hand(tag, j, sx, names=None):
    """Weights for a hand built by hand(): wrist -> knuckles -> middle joints, thumb separate.
    names: {"hand", "fa", "fb", "ta", "tb"} bone names (defaults *_<tag>)."""
    nm = {"hand": "hand_" + tag, "fa": "fingers_a_" + tag, "fb": "fingers_b_" + tag,
          "ta": "thumb_a_" + tag, "tb": "thumb_b_" + tag}
    if names:
        nm.update(names)
    kz = j["knuckle"].z
    mz = j["mid"].z
    ta = j["thumb_a"]
    tb = j["thumb_b"]
    tdir = (tb - ta).normalized()

    def f(co):
        # thumb: anything forward of the index knuckle line and along the thumb axis
        along = (co - ta).dot(tdir)
        side = ((co - ta) - tdir * along).length
        thumb = smooth(0.030, 0.018, side) * smooth(-0.012, 0.01, along) * smooth(ta.y - 0.006, ta.y + 0.012, co.y)
        a = smooth(kz + 0.012, kz - 0.012, co.z)
        b = smooth(mz + 0.01, mz - 0.01, co.z)
        w = {nm["hand"]: (1 - a) * (1 - thumb), nm["fa"]: a * (1 - b) * (1 - thumb), nm["fb"]: a * b * (1 - thumb)}
        if thumb > 0:
            tb_w = smooth(-0.008, 0.012, (co - tb).dot(tdir))
            w[nm["ta"]] = thumb * (1 - tb_w)
            w[nm["tb"]] = thumb * tb_w
        return w
    return f


def hand2(tag, wrist, sx, mat_palm, mat_fing, scale=1.0, curl=0.25, spread=1.0, thick=1.0, mat_pad=None,
          mat_nail=None, line=0.4, ao=1.0, voxel=0.0045, tris=1100, parent=None, length=1.0):
    """An articulated hand: fused palm (with knuckles and the heel of the thumb) plus FIVE separate
    digits, so the ink line falls between the fingers and each one reads. Bones (children of
    hand_<tag>, or `parent`): index_a/b_<tag>, fingers_a/b_<tag> (middle, ring and little move
    together), thumb_a/b_<tag>. Bind pose as hand(): arm hanging, fingers down, palm facing the
    body, thumb forward. Returns (joints, palm_part): joints as hand() plus "index_tip".
    length stretches the fingers (1 = chunky hero fingers)."""
    s = scale
    parent = parent or ("hand_" + tag)

    def P(x, y, z):
        return wrist + V(sx * x * s, y * s, z * s)

    clay = Clay(voxel=voxel, smooth_iters=3, tris=tris)
    clay.loft([(P(0, 0.0, 0.012), 0.020 * s * thick, 0.026 * s), (P(0, 0.002, -0.012), 0.022 * s * thick, 0.036 * s),
               (P(-0.002, 0.004, -0.045), 0.023 * s * thick, 0.047 * s), (P(-0.004, 0.004, -0.078), 0.021 * s * thick, 0.049 * s),
               (P(-0.006, 0.004, -0.098), 0.014 * s * thick, 0.043 * s)], mat_palm, sides=14, steps=3)
    clay.ball(P(-0.012, 0.03, -0.04), 0.021 * s, mat_palm, squash=(0.8 * thick, 1.0, 1.35))      # thumb heel
    if mat_pad:
        clay.ball(P(-0.024, 0.004, -0.05), 0.018 * s, mat_pad, squash=(0.45, 1.25, 1.25))
    fing = ((0.0345, 0.078, 0.0106), (0.0118, 0.088, 0.0110), (-0.0112, 0.082, 0.0106), (-0.0330, 0.066, 0.0098))
    kz = -0.088
    for k, (y, ln, r) in enumerate(fing):      # knuckles: part of the palm
        base = P(-0.006, y, kz + 0.006 - 0.004 * abs(k - 1.2))
        clay.ball(base + V(sx * 0.006 * s, 0, 0.006 * s), r * thick * s * 1.12, mat_palm)
    nm = {"ia": "index_a_" + tag, "ib": "index_b_" + tag, "fa": "fingers_a_" + tag, "fb": "fingers_b_" + tag,
          "ta": "thumb_a_" + tag, "tb": "thumb_b_" + tag}
    j_kn = P(-0.006, -0.011, kz)
    j_mid = P(-0.012, -0.011, kz - 0.036 * length)
    i_kn = P(-0.006, 0.0345, kz)
    i_mid = P(-0.012, 0.0345, kz - 0.034 * length)
    t0 = P(-0.008, 0.036, -0.03)
    t1 = P(-0.016, 0.066, -0.062)
    t2 = P(-0.026, 0.080, -0.102)
    Rig.bone(nm["fa"], j_kn, parent)
    Rig.bone(nm["fb"], j_mid, nm["fa"])
    Rig.bone(nm["ia"], i_kn, parent)
    Rig.bone(nm["ib"], i_mid, nm["ia"])
    Rig.bone(nm["ta"], t0, parent)
    Rig.bone(nm["tb"], t1, nm["ta"])
    palm = Part("palm_" + tag, parent, line=line, ao=ao)
    clay.into(palm)

    kzw = j_kn.z
    for k, (y, ln, r) in enumerate(fing):
        r *= thick * s
        ln *= length
        a0 = curl * (0.75 + 0.12 * k)
        base = P(-0.006, y, kz + 0.006 - 0.004 * abs(k - 1.2))
        pts = [base + V(0, 0, 0.022 * s), base]
        ang = 0.0
        p = base
        seg = (0.42, 0.32, 0.26)
        for j in range(3):
            ang += a0 * (0.8 if j == 0 else 1.0)
            d = V(-sx * sin(ang), (y / 0.034) * 0.10 * spread, -cos(ang))
            d.normalize()
            p = p + d * ln * seg[j] * s
            pts.append(p)
        tipd = (pts[-1] - pts[-2]).normalized()
        keys = [(pts[0], r * 0.7, r * 0.7), (pts[1], r * 1.04, r * 1.04), (pts[2], r * 0.97, r * 0.97),
                (pts[3], r * 0.95, r * 0.95), (pts[4] - tipd * r * 0.55, r * 1.03, r * 1.0),
                (pts[4] + tipd * r * 0.28, r * 0.74, r * 0.7), (pts[4] + tipd * r * 0.62, r * 0.18, r * 0.18)]
        a_b, b_b = (nm["ia"], nm["ib"]) if k == 0 else (nm["fa"], nm["fb"])
        mz = pts[2].z      # first finger joint: the second bone takes over below it

        def wf(co, a_b=a_b, b_b=b_b, mz=mz, parent=parent):
            a = smooth(kzw + 0.016 * s, kzw - 0.008 * s, co.z)
            b = smooth(mz + 0.009 * s, mz - 0.009 * s, co.z)
            return {parent: 1 - a, a_b: a * (1 - b), b_b: a * b}

        fp = Part("finger%d_%s" % (k, tag), wf, line=line, ao=ao, vary=0.5)
        bmf = Loft(keys, ref=V(0, 1, 0)).bm(mat_fing, sides=8, steps=3)
        if mat_nail:
            for f in bmf.faces:
                c = f.calc_center_median()
                if (c - pts[4]).length < r * 1.5 and (c - pts[4]).dot(V(sx, 0, 0)) > r * 0.45:
                    f.material_index = mi(mat_nail)
        fp.merge(bmf)
    tdir = (t1 - t0).normalized()
    td2 = (t2 - t1).normalized()
    rt = 0.0142 * s * thick
    keys = [(t0 - tdir * 0.016 * s, rt * 0.7, rt * 0.7), (t0, rt * 1.08, rt * 1.08), (t1, rt * 0.95, rt * 0.95),
            (t2 - td2 * rt * 0.5, rt * 0.98, rt * 0.95), (t2 + td2 * rt * 0.3, rt * 0.7, rt * 0.66),
            (t2 + td2 * rt * 0.62, rt * 0.18, rt * 0.18)]

    def wt(co):
        a = smooth(-0.014 * s, 0.006 * s, (co - t0).dot(tdir))
        b = smooth(-0.008 * s, 0.010 * s, (co - t1).dot(tdir))
        return {parent: 1 - a, nm["ta"]: a * (1 - b), nm["tb"]: a * b}

    tp = Part("thumb_" + tag, wt, line=line, ao=ao, vary=0.5)
    tp.merge(Loft(keys, ref=V(sx, 0, 0)).bm(mat_fing, sides=8, steps=3))
    joints = {"knuckle": P(-0.006, 0, kz), "mid": P(-0.012, 0, kz - 0.036), "thumb_a": t0, "thumb_b": t1,
              "palm": P(-0.026, 0.004, -0.05), "tip": P(-0.03, 0, kz - 0.08 * length), "index_tip": P(-0.02, 0.0345, kz - 0.078 * length)}
    return joints, palm


# ------------------------------------------------------------------ finish: join, bake, hull, export
def _hemi_dirs(n, seed=7):
    rnd = random.Random(seed)
    out = []
    while len(out) < n:
        v = V(rnd.uniform(-1, 1), rnd.uniform(-1, 1), rnd.uniform(0.05, 1))
        if 0.01 < v.length <= 1.0:
            out.append(v.normalized())
    return out


def bake_ao(me, rays=24, dist=0.3, power=1.7, passes=2):
    """Per-vertex ambient occlusion into the R channel of "Col" (scaled by B = part strength)."""
    bm = bmesh.new()
    bm.from_mesh(me)
    bm.normal_update()
    bvh = BVHTree.FromBMesh(bm)
    dirs = _hemi_dirs(rays)
    ao = []
    for v in bm.verts:
        n = v.normal
        if n.length < 1e-6:
            ao.append(1.0)
            continue
        t = n.orthogonal().normalized()
        b = n.cross(t)
        o = v.co + n * 0.004
        occ = 0.0
        for d in dirs:
            w = t * d.x + b * d.y + n * d.z
            loc, nrm, idx, ds = bvh.ray_cast(o, w, dist)
            if loc is not None:
                occ += (1.0 - ds / dist) * d.z
        tot = sum(d.z for d in dirs)
        ao.append(clamp01(1.0 - occ / tot) ** power)
    # convexity: how far a vertex stands proud of its neighbours (bevels, rims, corners)
    conv = []
    for v in bm.verts:
        n = v.normal
        acc = 0.0
        cnt = 0
        for e in v.link_edges:
            d = v.co - e.other_vert(v).co
            if d.length > 1e-7:
                acc += n.dot(d) / d.length
                cnt += 1
        conv.append(smooth(0.10, 0.30, acc / cnt) if cnt else 0.0)
    nxt = []
    for v in bm.verts:
        acc = conv[v.index] * 2.0
        cnt = 2.0
        for e in v.link_edges:
            acc += conv[e.other_vert(v).index]
            cnt += 1.0
        nxt.append(max(acc / cnt, conv[v.index] * 0.8))
    conv = nxt
    for _ in range(passes):
        nxt = []
        for v in bm.verts:
            acc = ao[v.index] * 2.0
            cnt = 2.0
            for e in v.link_edges:
                acc += ao[e.other_vert(v).index]
                cnt += 1.0
            nxt.append(acc / cnt)
        ao = nxt
    bm.free()
    col = me.color_attributes["Col"]
    n = len(me.vertices)
    vals = [0.0] * (n * 4)
    col.data.foreach_get("color", vals)
    dark = [0.0] * n
    vary = [1.0] * n
    if "dark" in me.attributes:
        me.attributes["dark"].data.foreach_get("value", dark)
    if "vary" in me.attributes:
        me.attributes["vary"].data.foreach_get("value", vary)
    edgek = [0.0] * n
    if "edgek" in me.attributes:
        me.attributes["edgek"].data.foreach_get("value", edgek)
    nrm = [0.0] * (n * 3)
    me.vertices.foreach_get("normal", nrm)
    cos_ = [0.0] * (n * 3)
    me.vertices.foreach_get("co", cos_)
    for i in range(n):
        k = vals[i * 4 + 2]
        vals[i * 4] = 1.0 - (1.0 - ao[i]) * k
        vals[i * 4 + 2] = 1.0 - clamp01(dark[i])
        vals[i * 4 + 3] = 1.0 - clamp01(conv[i] * edgek[i]) * (0.35 + 0.65 * ao[i])
        # line weight, the way a brush presses: heavy under a form and in its shade, light on
        # top where the sun is, with a slow wobble along the stroke
        g = vals[i * 4 + 1]
        if g > 0.02:
            nz = nrm[i * 3 + 2]
            x, y, z = cos_[i * 3], cos_[i * 3 + 1], cos_[i * 3 + 2]
            wob = 0.5 * sin(x * 23.0 + z * 17.0) + 0.5 * sin(y * 29.0 - z * 13.0 + 1.7)
            f = 1.0 + (0.42 * max(-nz, 0.0) - 0.30 * max(nz, 0.0) + 0.22 * (1.0 - ao[i]) + 0.10 * wob) * vary[i]
            vals[i * 4 + 1] = min(max(g * f, 0.12), 1.0)
    col.data.foreach_set("color", vals)
    for nm in ("dark", "vary", "edgek"):
        if nm in me.attributes:
            me.attributes.remove(me.attributes[nm])
    return ao


def limit_influences(ob, limit=4):
    """At most `limit` bone weights per vertex, normalised (a decimated or welded mesh can end up
    with more, which glTF cannot carry: the exporter then warns and drops them itself)."""
    for v in ob.data.vertices:
        gs = sorted(((g.group, g.weight) for g in v.groups), key=lambda x: -x[1])
        if not gs:
            continue
        keep = gs[:limit]
        tot = sum(w for _, w in keep) or 1.0
        for gi, w in gs[limit:]:
            ob.vertex_groups[gi].remove([v.index])
        for gi, w in keep:
            ob.vertex_groups[gi].add([v.index], w / tot, 'REPLACE')


def finish(name, out_path=None, hull=True, ao=True, hull_weld=0.0006, shadow=True, shadow_tris=2600):
    """Armature + joined skinned mesh (+ hull). Returns (arm_obj, mesh_obj, hull_obj)."""
    col = bpy.context.scene.collection
    arm_data = bpy.data.armatures.new(name + "Rig")
    arm_obj = bpy.data.objects.new(name + "Rig", arm_data)
    col.objects.link(arm_obj)
    bpy.context.view_layer.objects.active = arm_obj
    arm_obj.select_set(True)
    bpy.ops.object.mode_set(mode='EDIT')
    eb = {}
    for bn, head, parent in Rig.bones:
        b = arm_data.edit_bones.new(bn)
        b.head = head
        b.tail = head + V(0, 0, 0.06)
        b.roll = 0.0
        if bn in Rig.ori:       # a rest orientation some character script depends on
            yv, zv = Rig.ori[bn]
            b.tail = head + V(*yv) * 0.06
            b.align_roll(V(*zv))
        if parent:
            b.parent = eb[parent]
            b.use_connect = False
        eb[bn] = b
    bpy.ops.object.mode_set(mode='OBJECT')
    arm_obj.select_set(False)
    bone_names = set(n for n, _, _ in Rig.bones)

    objs = [p.finish(bone_names) for p in Part.all if len(p.bm.verts) > 0]
    for ob in objs:
        ob.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    mesh_obj = bpy.context.view_layer.objects.active
    mesh_obj.name = name + "Body"
    mesh_obj.data.name = name + "Body"
    me = mesh_obj.data
    me.color_attributes.active_color = me.color_attributes["Col"]
    try:
        me.color_attributes.render_color_index = 0
    except Exception:
        pass
    if ao:
        bake_ao(me)
    unw = sum(1 for v in me.vertices if len(v.groups) == 0)
    assert unw == 0, "%d unweighted vertices" % unw

    tris = sum(len(p.vertices) - 2 for p in me.polygons)
    used = sorted(set(p.material_index for p in me.polygons))
    nverts = len(me.vertices)

    # ---- the shadow caster: the whole figure, decimated and pulled in under the real surface
    shadow_obj = None
    if shadow:
        shadow_obj = mesh_obj.copy()
        shadow_obj.data = me.copy()
        col.objects.link(shadow_obj)
        sme = shadow_obj.data
        bm = bmesh.new()
        bm.from_mesh(sme)
        bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=0.004)
        for f in bm.faces:
            f.material_index = 0
            f.smooth = True
        bm.normal_update()
        for v in bm.verts:
            v.co = v.co - v.normal * 0.006
        bm.to_mesh(sme)
        bm.free()
        now = sum(len(p.vertices) - 2 for p in sme.polygons)
        if now > shadow_tris:
            dm = shadow_obj.modifiers.new("dec", 'DECIMATE')
            dm.decimate_type = 'COLLAPSE'
            dm.ratio = shadow_tris / float(now)
            bpy.context.view_layer.update()
            _apply_keep_groups(shadow_obj)
            sme = shadow_obj.data
        for nm in ("grp",):
            if nm in sme.attributes:
                sme.attributes.remove(sme.attributes[nm])
        while len(sme.color_attributes):
            sme.color_attributes.remove(sme.color_attributes[0])
        sme.materials.clear()
        sme.materials.append(_MAT_OBJS[-1])
        sme.validate()
        limit_influences(shadow_obj)
        shadow_obj.name = name + "_Shadow"
        sme.name = shadow_obj.name
        stris = sum(len(p.vertices) - 2 for p in sme.polygons)
        print("%s shadow proxy: %d tris" % (name, stris))

    # ---- split into the named groups (after the bake, so parts still shade each other)
    gvals = [0] * len(me.polygons)
    me.attributes["grp"].data.foreach_get("value", gvals)
    present = [g for g in range(len(GROUPS)) if g in set(gvals)]
    group_objs = []
    for g in present:
        ob = mesh_obj.copy()
        ob.data = me.copy()
        col.objects.link(ob)
        bm = bmesh.new()
        bm.from_mesh(ob.data)
        lay = bm.faces.layers.int.get("grp")
        dead = [f for f in bm.faces if f[lay] != g]
        if dead:
            bmesh.ops.delete(bm, geom=dead, context='FACES')
        loose = [v for v in bm.verts if not v.link_faces]
        if loose:
            bmesh.ops.delete(bm, geom=loose, context='VERTS')
        bm.to_mesh(ob.data)
        bm.free()
        ob.data.attributes.remove(ob.data.attributes["grp"])
        ob.name = "%s_%s" % (name, GROUPS[g])
        ob.data.name = ob.name
        ob.data.color_attributes.active_color = ob.data.color_attributes["Col"]
        ob.data.validate()
        group_objs.append(ob)
    bpy.data.objects.remove(mesh_obj)
    mesh_obj = group_objs[0]

    hull_objs = []
    htris = 0
    for gob in (group_objs if hull else []):
        hme = gob.data.copy()
        hme.name = gob.name + "Hull"
        hull_obj = bpy.data.objects.new(gob.name + "Hull", hme)
        col.objects.link(hull_obj)
        for g in gob.vertex_groups:
            hull_obj.vertex_groups.new(name=g.name)
        bm = bmesh.new()
        bm.from_mesh(hme)
        cl = bm.verts.layers.float_color.get("Col") or bm.verts.layers.color.get("Col")
        if cl is not None:
            dead = [f for f in bm.faces if all(v[cl][1] < 0.02 for v in f.verts)]
            if dead:
                bmesh.ops.delete(bm, geom=dead, context='FACES')
        bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=hull_weld)
        if len(bm.faces) == 0:
            bm.free()
            bpy.data.objects.remove(hull_obj)
            continue
        for f in bm.faces:
            f.smooth = True
            f.material_index = 0
        for e in bm.edges:
            e.smooth = True
        bmesh.ops.reverse_faces(bm, faces=bm.faces[:])
        bm.to_mesh(hme)
        bm.free()
        hme.materials.clear()
        hme.materials.append(_MAT_OBJS[-1])
        hme.color_attributes.active_color = hme.color_attributes["Col"]
        htris += sum(len(p.vertices) - 2 for p in hme.polygons)
        hull_objs.append(hull_obj)
    hull_obj = hull_objs[0] if hull_objs else None

    for ob in group_objs + hull_objs + ([shadow_obj] if shadow_obj else []):
        for md in list(ob.modifiers):
            ob.modifiers.remove(md)
        md = ob.modifiers.new("Armature", 'ARMATURE')
        md.object = arm_obj
        ob.parent = arm_obj
    print("%s BUILD: %d verts, %d tris (+%d hull), %d bones, %d materials used, groups: %s" % (
        name.upper(), nverts, tris, htris, len(Rig.bones), len(used), ", ".join(GROUPS[g] for g in present)))
    if out_path:
        export(out_path)
    return arm_obj, mesh_obj, hull_obj


def export(out):
    out = os.path.abspath(out)
    os.makedirs(os.path.dirname(out), exist_ok=True)
    kw = dict(filepath=out, export_format='GLB', use_selection=False, export_apply=False,
              export_skins=True, export_def_bones=False, export_animations=False, export_yup=True,
              export_materials='EXPORT', export_influence_nb=4, export_all_influences=False,
              export_morph=False, export_cameras=False, export_lights=False)
    for extra in (dict(export_vertex_color='ACTIVE', export_active_vertex_color_when_no_material=True),
                  dict(export_vertex_color='ACTIVE'), dict(export_colors=True), dict()):
        try:
            bpy.ops.export_scene.gltf(**kw, **extra)
            print("EXPORTED", os.path.basename(out), "with", list(extra.keys()))
            return
        except TypeError as e:
            print("export option not accepted:", e)
    raise RuntimeError("glTF export failed")


# ------------------------------------------------------------------ previews (Blender side)
def pose(arm_obj, rots):
    """rots: [(bone, (ax, ay, az), degrees), ...] in armature axes."""
    from mathutils import Quaternion
    pb = arm_obj.pose.bones
    for name, axis, deg in rots:
        if name not in pb:
            continue
        b = pb[name]
        b.rotation_mode = 'QUATERNION'
        m = b.bone.matrix_local.to_3x3()
        b.rotation_quaternion = (m.inverted() @ Quaternion(axis, radians(deg)).to_matrix() @ m).to_quaternion() @ b.rotation_quaternion
    bpy.context.view_layer.update()


def render_previews(folder, tag, views=None, res=(560, 900), target=None, lens=100, hide=()):
    sc = bpy.context.scene
    sc.render.engine = 'BLENDER_WORKBENCH'
    sh = sc.display.shading
    sh.light = 'STUDIO'
    sh.color_type = 'MATERIAL'
    sh.show_object_outline = True
    sh.object_outline_color = (0.02, 0.02, 0.03)
    sh.show_cavity = True
    sh.cavity_type = 'BOTH'
    sh.show_shadows = False
    try:
        sc.view_settings.view_transform = 'Standard'
    except Exception:
        pass
    if sc.world is None:
        w = bpy.data.worlds.new("w")
        w.color = (0.62, 0.64, 0.66)
        sc.world = w
    sc.render.resolution_x = res[0]
    sc.render.resolution_y = res[1]
    sc.render.film_transparent = False
    for ob in sc.objects:
        if ob.name.endswith("Hull") or ob.name in hide:
            ob.hide_render = True
    cam = sc.objects.get("cam")
    if cam is None:
        cam_d = bpy.data.cameras.new("cam")
        cam = bpy.data.objects.new("cam", cam_d)
        sc.collection.objects.link(cam)
    cam.data.lens = lens
    sc.camera = cam
    target = target or V(0, 0, 0.95)
    views = views or {"front": (0, 6.4, 1.1), "fl": (-4.4, 4.6, 1.5), "side": (-6.4, 0, 1.1),
                      "back": (1.6, -6.2, 1.4), "br": (4.6, -4.4, 1.5)}
    paths = []
    for vn, pos in views.items():
        cam.location = pos
        d = target - Vector(pos)
        cam.rotation_euler = d.to_track_quat('-Z', 'Y').to_euler()
        path = os.path.join(folder, "%s_%s.png" % (tag, vn))
        sc.render.filepath = path
        bpy.ops.render.render(write_still=True)
        paths.append(path)
    try:
        import numpy as np
        imgs = []
        for p in paths:
            im = bpy.data.images.load(p)
            a = np.array(im.pixels[:], dtype=np.float32).reshape(im.size[1], im.size[0], 4)
            imgs.append(a)
            bpy.data.images.remove(im)
        sheet_px = np.concatenate(imgs, axis=1)
        out = bpy.data.images.new("sheet", sheet_px.shape[1], sheet_px.shape[0])
        out.pixels = sheet_px.ravel()
        out.filepath_raw = os.path.join(folder, tag + "_sheet.png")
        out.file_format = 'PNG'
        out.save()
        for p in paths:
            os.remove(p)
        print("SHEET", out.filepath_raw)
    except Exception as e:
        print("contact sheet failed:", e)

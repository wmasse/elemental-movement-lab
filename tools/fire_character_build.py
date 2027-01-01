# Builds the FIRE hero ("Vesper Flint, the Encore") and exports assets/characters/fire/fire.glb
#
#   blender.exe --background --python tools/fire_character_build.py -- [preview_dir] [--noexport]
#
# ONE skinned mesh on ONE armature (the earlier version was a doll of rigid parts; that file is
# kept next to the new one as fire_rigid_backup.glb). Geometry is authored per body region in
# bind pose (arms hanging, feet together); every region has a weight function of position, so
# layers that lie on top of each other (sleeve, arm band, skin) always move together.
#   - elbows, knees, waist and chest are continuous tubes with a smooth blend across the joint
#   - shoulders and hips are ball joints (the limb's rounded end sits inside the body), which
#     keeps arms-overhead poses clean with plain linear blend skinning
#   - hard costume pieces (bracers, boot cuffs, collar, shoulder cap, mask, horns) stay rigid
#   - cape tongues, coat tails, sash ends and the plume are continuous sheets on 2-3 bone chains
#   - each hand has two finger bones (fist / open palm)
# All bones point straight up with zero roll, so a bone's rest orientation is the same as
# armature space; scripts/characters/fire_character.gd poses them in code.
# Authoring space (Blender): x = character's right, y = forward, z = up, feet at z = 0.
# glTF export turns that into Godot's x right, y up, -z forward.
import bpy, bmesh, math, os, sys
from math import sin, cos, pi, radians, sqrt, exp
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "assets", "characters", "fire", "fire.glb")
argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
NOEXPORT = "--noexport" in argv
PREVIEW = next((a for a in argv if not a.startswith("--")), "")

# ------------------------------------------------------------------ palette (sRGB hex)
PAL = {
    "charcoal": "#211d25",
    "ember": "#f2681c",
    "red": "#a5161d",
    "yellow": "#ffd23c",
    "magenta": "#e2288f",
    "skin": "#93512f",
    "soot": "#3a2624",
    "ivory": "#f6ead0",
}
MATS = list(PAL.keys())


def srgb_to_lin(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def make_materials():
    out = []
    for name in MATS:
        h = PAL[name].lstrip("#")
        rgb = [srgb_to_lin(int(h[i:i + 2], 16) / 255.0) for i in (0, 2, 4)]
        m = bpy.data.materials.new("fire_" + name)
        m.diffuse_color = (*rgb, 1.0)
        try:
            m.use_nodes = True
        except Exception:
            pass
        m.roughness = 1.0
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
        else:
            print("WARNING: material has no node tree:", name)
        out.append((m, rgb))
    return out


def V(x, y, z):
    return Vector((x, y, z))


def sgn(v):
    return 1.0 if v >= 0 else -1.0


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


def smooth(a, b, x):
    """0 at a, 1 at b (either order), smoothstep between."""
    t = min(max((x - a) / (b - a), 0.0), 1.0)
    return t * t * (3 - 2 * t)


# ------------------------------------------------------------------ skeleton
BONES = []          # (name, head, parent)
BONE_AT = {}


def bone(name, head, parent):
    BONES.append((name, head.copy(), parent))
    BONE_AT[name] = head.copy()


# joints (bind pose)
J_PELVIS = V(0, 0, 0.98)
J_SPINE = V(0, 0, 1.09)
J_CHEST = V(0, 0, 1.25)
J_HEAD = V(0, 0, 1.535)
HEAD_SCALE = 1.1      # stylised proportions: slightly larger head and hands read better at
HAND_SCALE = 1.15     # camera distance (baked into the mesh and the bone positions)


def w_torso(co):
    s1 = smooth(1.035, 1.145, co.z)
    s2 = smooth(1.19, 1.31, co.z)
    return {"pelvis": 1 - s1, "spine": s1 * (1 - s2), "torso": s1 * s2}


def w_arm(tag):
    def f(co):
        e = smooth(1.245, 1.155, co.z)
        return {"upper_arm_" + tag: 1 - e, "forearm_" + tag: e}
    return f


def w_fingers(tag):
    def f(co):
        a = smooth(0.872, 0.848, co.z)
        b = smooth(0.827, 0.803, co.z)
        return {"hand_" + tag: 1 - a, "fingers_a_" + tag: a * (1 - b), "fingers_b_" + tag: a * b}
    return f


def w_leg(tag):
    def f(co):
        k = smooth(0.58, 0.46, co.z)
        return {"thigh_" + tag: 1 - k, "shin_" + tag: k}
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


# ------------------------------------------------------------------ parts
class Part:
    """A group of geometry that shares one weight function. `bone` is used when wfn is None.
    scale = (pivot, factor) is applied after the weights are worked out."""
    all = []

    def __init__(self, name, bone_name, wfn=None, scale=None):
        self.name = name
        self.bone = bone_name
        self.wfn = wfn
        self.scale = scale
        self.bm = bmesh.new()
        Part.all.append(self)

    def merge(self, tmp, smooth=True):
        bmesh.ops.recalc_face_normals(tmp, faces=tmp.faces[:])
        self.merge_raw(tmp)

    def merge_raw(self, tmp):
        me = bpy.data.meshes.new("tmp")
        tmp.to_mesh(me)
        tmp.free()
        self.bm.from_mesh(me)
        bpy.data.meshes.remove(me)

    def finish(self, mats, bone_names):
        self.bm.verts.ensure_lookup_table()
        weights = []
        for v in self.bm.verts:
            w = self.wfn(v.co) if self.wfn else {self.bone: 1.0}
            weights.append(w)
            if self.scale:
                v.co = self.scale[0] + (v.co - self.scale[0]) * self.scale[1]
        me = bpy.data.meshes.new(self.name)
        self.bm.to_mesh(me)
        self.bm.free()
        for m, _ in mats:
            me.materials.append(m)
        ob = bpy.data.objects.new(self.name, me)
        bpy.context.scene.collection.objects.link(ob)
        groups = {}
        for vi, w in enumerate(weights):
            items = sorted(w.items(), key=lambda kv: -kv[1])[:4]
            tot = sum(x for _, x in items)
            assert tot > 0, self.name
            for bn, x in items:
                assert bn in bone_names, "%s: unknown bone %s" % (self.name, bn)
                if x / tot < 0.002:
                    continue
                g = groups.get(bn)
                if g is None:
                    g = groups[bn] = ob.vertex_groups.new(name=bn)
                g.add([vi], x / tot, 'REPLACE')
        self.ob = ob
        return ob


def mi(name):
    return MATS.index(name)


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

    def build(self, part, mat, sides=14, steps=3, smooth=True, off=0.0, t0=None, t1=None):
        bm = bmesh.new()
        t0 = 0.0 if t0 is None else t0
        t1 = self.nk - 1.0 if t1 is None else t1
        nr = max(2, int(round((t1 - t0) * steps)) + 1)
        rings = []
        for i in range(nr):
            t = t0 + (t1 - t0) * i / (nr - 1)
            rings.append([bm.verts.new(self.point(t, 2 * pi * j / sides, off)) for j in range(sides)])
        # mat may be a function of the face centre (one tube, two colours)
        pick = (lambda c: mi(mat(c))) if callable(mat) else (lambda c: mi(mat))
        for a, b in zip(rings, rings[1:]):
            for j in range(sides):
                k = (j + 1) % sides
                f = bm.faces.new((a[j], a[k], b[k], b[j]))
                f.material_index = pick((a[j].co + a[k].co + b[k].co + b[j].co) / 4)
                f.smooth = smooth
        for ring, rev in ((rings[0], True), (rings[-1], False)):
            f = bm.faces.new(ring[::-1] if rev else ring)
            f.material_index = pick(ring[0].co)
            f.smooth = False
        part.merge(bm)


def vk(z, rx, rf, rb=None, y=0.0, x=0.0, n=2.0):
    return (V(x, y, z), rx, rf, rb, n)


def sheet(part, fn, nu, nv, mat_out, mat_in, mat_rim, th, centre, closed_u=False):
    """Cloth / plate panel with real thickness. fn(u, v) -> point; `centre` is a point on
    the inside so the outer colour faces away from it."""
    P = [[fn(i / nu, j / nv) for j in range(nv + 1)] for i in range(nu + 1)]
    N = [[None] * (nv + 1) for _ in range(nu + 1)]
    vote = 0.0
    for i in range(nu + 1):
        for j in range(nv + 1):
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
    A = [[bm.verts.new(P[i][j]) for j in range(nv + 1)] for i in range(nu_v)]
    B = [[bm.verts.new(P[i][j] - N[i][j] * th) for j in range(nv + 1)] for i in range(nu_v)]

    def quad(vs, want, m, smooth):
        try:
            f = bm.faces.new(vs)
        except ValueError:
            return
        f.normal_update()
        if f.normal.dot(want) < 0:
            f.normal_flip()
        f.material_index = mi(m)
        f.smooth = smooth

    cols = nu if closed_u else nu
    for i in range(cols):
        k = (i + 1) % nu_v
        for j in range(nv):
            n = N[i][j]
            quad((A[i][j], A[k][j], A[k][j + 1], A[i][j + 1]), n, mat_out, True)
            quad((B[i][j], B[k][j], B[k][j + 1], B[i][j + 1]), -n, mat_in, True)
    # rim
    for i in range(cols):
        k = (i + 1) % nu_v
        for j in (0, nv):
            mid = (A[i][j].co + A[k][j].co) / 2
            inner = (A[i][1 if j == 0 else nv - 1].co + A[k][1 if j == 0 else nv - 1].co) / 2
            quad((A[i][j], A[k][j], B[k][j], B[i][j]), mid - inner, mat_rim, False)
    if not closed_u:
        for i, i2 in ((0, 1), (nu, nu - 1)):
            for j in range(nv):
                mid = (A[i][j].co + A[i][j + 1].co) / 2
                inner = (A[i2][j].co + A[i2][j + 1].co) / 2
                quad((A[i][j], A[i][j + 1], B[i][j + 1], B[i][j]), mid - inner, mat_rim, False)
    part.merge_raw(bm)


def gem(part, c, rx, ry, rz, mat):
    bm = bmesh.new()
    pts = [c + V(rx, 0, 0), c + V(0, 0, rz), c + V(-rx, 0, 0), c + V(0, 0, -rz)]
    vs = [bm.verts.new(p) for p in pts]
    f0 = bm.verts.new(c + V(0, ry, 0))
    b0 = bm.verts.new(c + V(0, -ry, 0))
    for i in range(4):
        for tip in (f0, b0):
            f = bm.faces.new((vs[i], vs[(i + 1) % 4], tip))
            f.material_index = mi(mat)
            f.smooth = False
    part.merge(bm)


def ball(part, c, r, mat, sides=10, squash=(1, 1, 1)):
    keys = []
    for k in range(7):
        a = -pi / 2 + pi * k / 6
        rr = max(r * cos(a), 0.002)
        keys.append((c + V(0, 0, r * sin(a) * squash[2]), rr * squash[0], rr * squash[1]))
    Loft(keys).build(part, mat, sides=sides, steps=1)



# ------------------------------------------------------------------ the figure
def build_figure():
    def part(name, bone_name, wfn=None, scale=None):
        return Part(name, bone_name, wfn, scale)

    bone("pelvis", J_PELVIS, None)
    bone("spine", J_SPINE, "pelvis")
    bone("torso", J_CHEST, "spine")
    bone("head", J_HEAD, "torso")

    # ============================ PELVIS + WAIST (one weight field from hips to collarbone)
    pelvis = part("hips", "pelvis", w_torso)
    hips = Loft([vk(0.84, 0.03, 0.03), vk(0.87, 0.105, 0.08, 0.09), vk(0.94, 0.14, 0.095, 0.115),
                 vk(1.02, 0.132, 0.092, 0.10), vk(1.09, 0.118, 0.088, 0.088), vk(1.11, 0.06, 0.05)])
    hips.build(pelvis, "charcoal", sides=16, steps=2)
    # broad sash wrapped twice round the waist, knotted on the right hip
    sash = Loft([vk(1.005, 0.12, 0.085, 0.09), vk(1.01, 0.146, 0.106, 0.112), vk(1.06, 0.138, 0.104, 0.105),
                 vk(1.105, 0.132, 0.102, 0.10), vk(1.11, 0.11, 0.08)])
    sash.build(pelvis, "yellow", sides=16, steps=2)
    band = Loft([vk(1.035, 0.13, 0.09), vk(1.04, 0.151, 0.112, 0.115), vk(1.072, 0.147, 0.111, 0.112), vk(1.077, 0.125, 0.09)])
    band.build(pelvis, "magenta", sides=16, steps=1)
    ball(pelvis, V(0.15, 0.03, 1.055), 0.042, "yellow", squash=(0.8, 1.0, 1.0))

    # ============================ TORSO
    torso = part("torso", "torso", w_torso)
    TL = Loft([vk(1.04, 0.10, 0.07, 0.07), vk(1.08, 0.122, 0.088, 0.086), vk(1.16, 0.135, 0.098, 0.09),
               vk(1.27, 0.178, 0.132, 0.105, y=0.005), vk(1.37, 0.212, 0.158, 0.118, y=0.012),
               vk(1.45, 0.215, 0.135, 0.115, y=0.008), vk(1.50, 0.15, 0.095, 0.10), vk(1.535, 0.062, 0.058, 0.062),
               vk(1.56, 0.05, 0.05)])
    TL.build(torso, "charcoal", sides=18, steps=4)

    # short stiff matador jacket, open in a deep V down the chest
    def gap(z):
        k = min(max((z - 1.10) / 0.40, 0.0), 1.0)
        return radians(7 + 40 * k ** 1.3)

    z0, z1 = 1.105, 1.515

    def vest_fn(u, v):
        z = z0 + (z1 - z0) * v
        g = gap(z)
        a = pi / 2 + g + (2 * pi - 2 * g) * u
        return TL.point(TL.t_at_z(z), a, 0.016)

    sheet(torso, vest_fn, 18, 9, "ember", "red", "yellow", 0.014, V(0, 0, 1.3))
    for side in (1, -1):
        keys = []
        for i in range(9):
            z = z0 + (z1 - 0.02 - z0) * i / 8
            keys.append((TL.point(TL.t_at_z(z), pi / 2 + side * gap(z), 0.02), 0.013, 0.013))
        Loft(keys).build(torso, "yellow", sides=6, steps=2)
    gem(torso, TL.point(TL.t_at_z(1.20), pi / 2, 0.012), 0.03, 0.02, 0.045, "magenta")
    chest = part("chest_hard", "torso")

    # flared high collar with flame-point top edge
    def collar_fn(u, v):
        a = radians(90 + 58) + radians(360 - 116) * u
        back = 0.5 - 0.5 * cos(2 * pi * u)           # 0 at the front ends, 1 at the back
        peaks = 0.5 + 0.5 * cos(2 * pi * u * 5)      # flame points
        h = 0.10 + 0.13 * back + 0.07 * peaks * (0.4 + 0.6 * back)
        r = 1.0 + (0.55 + 0.35 * back) * v ** 1.5
        x = 0.125 * r * cos(a)
        y = -0.012 + 0.10 * r * sin(a) - 0.05 * v * back
        return V(x, y, 1.485 + h * v)

    sheet(chest, collar_fn, 20, 3, "red", "yellow", "yellow", 0.012, V(0, 0, 1.6))

    # right shoulder: stiff spiked cap (matador shoulder reinforcement pushed to a flame)
    S = V(0.215, 0.0, 1.47)
    A = V(0.45, 0, 0.89).normalized()
    Bv = V(0.89, 0, -0.45).normalized()
    Cv = V(0, 1, 0)

    def pauldron_fn(u, v):
        th = radians(-125 + 250 * u)
        spikes = 0.5 + 0.5 * cos(2 * pi * (u - 0.5) * 3)
        ph = radians(8) + (radians(62) + radians(34) * spikes) * v
        r = 0.09 + 0.125 * v ** 2 * (0.3 + 0.7 * spikes)
        return S + (A * cos(ph) + (Bv * cos(th) + Cv * sin(th)) * sin(ph)) * r

    sheet(chest, pauldron_fn, 18, 4, "ember", "red", "yellow", 0.012, S)
    # left shoulder: cape clasp
    ball(chest, V(-0.15, 0.115, 1.455), 0.036, "yellow", squash=(1, 0.6, 1))
    gem(chest, V(-0.15, 0.137, 1.455), 0.018, 0.012, 0.018, "magenta")


    # ============================ HEAD
    head = part("head", "head", scale=(J_HEAD, HEAD_SCALE))
    HC = V(0, 0.012, 1.668)
    ha, hb, hc = 0.098, 0.112, 0.125
    keys = [vk(1.50, 0.045, 0.045), vk(1.55, 0.05, 0.05)]
    for dz in (-0.105, -0.07, -0.02, 0.04, 0.09, 0.115, 0.1245):
        s = sqrt(max(1 - (dz / hc) ** 2, 0.0004))
        keys.append(vk(HC.z + dz, ha * s, hb * s, hb * s, y=HC.y))
    Loft(keys).build(head, "charcoal", sides=14, steps=2)

    def face_y(x, z, off):
        arg = 1 - (x / (ha + off)) ** 2 - (z / (hc + off)) ** 2
        y = (hb + off) * sqrt(max(arg, 0.10))
        y += 0.034 * exp(-(x / 0.017) ** 2) * exp(-((z + 0.012) / 0.038) ** 2)     # long commedia nose
        y += 0.012 * exp(-((z - 0.045) / 0.016) ** 2) * (1 - exp(-(x / 0.012) ** 2))  # brow ridge
        y += 0.016 * exp(-((z + 0.11) / 0.04) ** 2)                                # chin thrust
        return y

    def decal(outline, off, th, mat, cuts=2, smooth=True):
        bm = bmesh.new()
        vs = [bm.verts.new(V(x, 0, z)) for x, z in outline]
        f = bm.faces.new(vs)
        bmesh.ops.triangulate(bm, faces=[f])
        if cuts:
            bmesh.ops.subdivide_edges(bm, edges=bm.edges[:], cuts=cuts, use_grid_fill=True)
        top = bm.verts[:]
        boundary = [e for e in bm.edges if len(e.link_faces) == 1]
        low = {}
        for v in top:
            low[v] = bm.verts.new(V(v.co.x, 0, v.co.z))
        for fc in bm.faces[:]:
            fc.material_index = mi(mat)
            fc.smooth = smooth
            nf = bm.faces.new([low[v] for v in fc.verts][::-1])
            nf.material_index = mi(mat)
        for e in boundary:
            a, b = e.verts
            nf = bm.faces.new((a, b, low[b], low[a]))
            nf.material_index = mi(mat)
            nf.smooth = False
        for v in top:
            x, z = v.co.x, v.co.z
            v.co = V(HC.x + x, HC.y + face_y(x, z, off), HC.z + z)
        for v in low.values():
            x, z = v.co.x, v.co.z
            v.co = V(HC.x + x, HC.y + face_y(x, z, off) - th, HC.z + z)
        head.merge(bm)

    def mirror(pts):
        return pts + [(-x, z) for x, z in reversed(pts) if abs(x) > 1e-6]

    mask_r = [(0.0, -0.150), (0.04, -0.118), (0.078, -0.07), (0.098, -0.02), (0.128, 0.03), (0.150, 0.085),
              (0.106, 0.06), (0.092, 0.098), (0.05, 0.112), (0.0, 0.098)]
    decal(mirror(mask_r), 0.010, 0.018, "ivory", cuts=3)
    for sx in (1, -1):
        eye = [(0.016, 0.014), (0.04, 0.05), (0.082, 0.058), (0.056, 0.022)]
        decal([(sx * x, z) for x, z in (eye if sx > 0 else eye[::-1])], 0.0145, 0.006, "charcoal", cuts=1)
        pupil = [(0.038, 0.027), (0.047, 0.041), (0.062, 0.043), (0.052, 0.029)]
        decal([(sx * x, z) for x, z in (pupil if sx > 0 else pupil[::-1])], 0.018, 0.005, "yellow", cuts=0)
        stripe = [(0.058, 0.0), (0.094, 0.012), (0.074, -0.05)]
        decal([(sx * x, z) for x, z in (stripe if sx > 0 else stripe[::-1])], 0.0145, 0.006, "red", cuts=1)
    grin_low = [(-0.07, -0.038), (-0.05, -0.07), (-0.024, -0.09), (0.0, -0.096), (0.024, -0.09), (0.05, -0.07), (0.07, -0.038)]
    grin_up = [(0.052, -0.054), (0.04, -0.07), (0.026, -0.058), (0.013, -0.078), (0.0, -0.064), (-0.013, -0.078),
               (-0.026, -0.058), (-0.04, -0.07), (-0.052, -0.054)]
    decal(grin_low + grin_up, 0.0145, 0.006, "charcoal", cuts=1)
    decal([(0.0, 0.070), (0.03, 0.098), (0.0, 0.165), (-0.03, 0.098)], 0.016, 0.01, "yellow", cuts=1)

    # horns from the temples, sweeping out and up like flame tongues
    for sx in (1, -1):
        pts = [V(sx * 0.07, 0.06, 1.745), V(sx * 0.125, 0.062, 1.795), V(sx * 0.172, 0.04, 1.86),
               V(sx * 0.182, 0.0, 1.925), V(sx * 0.155, -0.03, 1.975)]
        rad = [0.034, 0.032, 0.025, 0.015, 0.003]
        hl = Loft([(p, r, r) for p, r in zip(pts, rad)])
        hl.build(head, "red", sides=7, steps=3, t1=2.2)
        hl.build(head, "yellow", sides=7, steps=3, t0=2.15, off=0.001)


    # flame plume streaming from the crown: one continuous shape on a three-bone chain
    def hs(p):
        return J_HEAD + (p - J_HEAD) * HEAD_SCALE

    PJ = [V(0, -0.055, 1.775), V(0, -0.22, 1.848), V(0, -0.38, 1.745)]
    names = ["plume_a", "plume_b", "plume_c"]
    for i, n in enumerate(names):
        bone(n, hs(PJ[i]), "head" if i == 0 else names[i - 1])
    plume = part("plume", "plume_a", w_chain(names, [0.38, 0.72], lambda co: min(max((-0.02 - co.y) / 0.5, 0.0), 1.0), soft=0.12),
                 scale=(J_HEAD, HEAD_SCALE))
    main = Loft([(V(0, -0.02, 1.76), 0.02, 0.02), (V(0, -0.09, 1.835), 0.04, 0.055), (V(0, -0.20, 1.85), 0.05, 0.075),
                 (V(0, -0.31, 1.80), 0.045, 0.07), (V(0, -0.43, 1.70), 0.032, 0.05), (V(0, -0.53, 1.60), 0.016, 0.028),
                 (V(0, -0.58, 1.50), 0.002, 0.003)], ref=V(1, 0, 0))
    main.build(plume, "ember", sides=8, steps=4)
    top = Loft([(V(0, -0.05, 1.80), 0.015, 0.02), (V(0, -0.13, 1.895), 0.03, 0.045), (V(0, -0.23, 1.935), 0.028, 0.04),
                (V(0, -0.33, 1.94), 0.012, 0.018), (V(0, -0.38, 1.97), 0.002, 0.003)], ref=V(1, 0, 0))
    top.build(plume, "yellow", sides=7, steps=3)
    low = Loft([(V(0, -0.30, 1.78), 0.02, 0.02), (V(0, -0.36, 1.70), 0.03, 0.04), (V(0, -0.40, 1.60), 0.02, 0.03),
                (V(0, -0.40, 1.50), 0.002, 0.003)], ref=V(1, 0, 0))
    low.build(plume, "magenta", sides=7, steps=3)

    # ============================ ARMS
    for sx, tag in ((1, "R"), (-1, "L")):
        X = sx * 0.222
        SH = V(X, 0, 1.455)
        EL = V(X, 0, 1.20)
        WR = V(X, 0, 0.95)

        def hsc(p, WR=WR):
            return WR + (p - WR) * HAND_SCALE

        bone("upper_arm_" + tag, SH, "torso")
        bone("forearm_" + tag, EL, "upper_arm_" + tag)
        bone("hand_" + tag, WR, "forearm_" + tag)
        bone("fingers_a_" + tag, hsc(V(X - sx * 0.006, 0, 0.86)), "hand_" + tag)
        bone("fingers_b_" + tag, hsc(V(X - sx * 0.014, 0, 0.815)), "fingers_a_" + tag)

        # sleeve and bare forearm are one tube through the elbow
        arm = part("arm_" + tag, "upper_arm_" + tag, w_arm(tag))
        Loft([vk(1.52, 0.02, 0.02, x=X), vk(1.50, 0.058, 0.058, x=X), vk(1.455, 0.068, 0.07, x=X),
              vk(1.36, 0.058, 0.062, x=X + sx * 0.004), vk(1.26, 0.047, 0.049, x=X), vk(1.20, 0.046, 0.048, x=X),
              vk(1.13, 0.05, 0.052, x=X), vk(1.03, 0.04, 0.04, x=X), vk(0.955, 0.03, 0.033, x=X),
              vk(0.94, 0.02, 0.02, x=X)]).build(arm, lambda c: "charcoal" if c.z > 1.222 else "skin", sides=10, steps=4)
        Loft([vk(1.295, 0.04, 0.04, x=X), vk(1.29, 0.058, 0.06, x=X), vk(1.262, 0.056, 0.058, x=X),
              vk(1.257, 0.04, 0.04, x=X)]).build(arm, "yellow", sides=10, steps=1)

        fa = part("bracer_" + tag, "forearm_" + tag)
        # bracer: heavy flared cuff, cracked through with ember light
        BR = Loft([vk(1.115, 0.035, 0.035, x=X), vk(1.11, 0.066, 0.068, x=X), vk(1.07, 0.058, 0.06, x=X),
                   vk(1.00, 0.048, 0.05, x=X), vk(0.962, 0.046, 0.048, x=X), vk(0.957, 0.03, 0.03, x=X)])
        BR.build(fa, "charcoal", sides=12, steps=2)
        Loft([vk(1.125, 0.05, 0.05, x=X), vk(1.12, 0.071, 0.073, x=X), vk(1.104, 0.069, 0.071, x=X),
              vk(1.099, 0.05, 0.05, x=X)]).build(fa, "yellow", sides=12, steps=1)
        for k, (a0, m) in enumerate(((0.3, "ember"), (2.5, "magenta"), (4.4, "ember"))):
            keys = []
            for i in range(6):
                t = 1.25 + 2.6 * i / 5
                a = a0 + (0.32 if i % 2 else -0.22) + 0.1 * i
                keys.append((BR.point(t, a, 0.004), 0.009 if 0 < i < 5 else 0.003, 0.009 if 0 < i < 5 else 0.003))
            Loft(keys).build(fa, m, sides=4, steps=1, smooth=False)

        hand = part("hand_" + tag, "hand_" + tag, scale=(WR, HAND_SCALE))
        fingers = part("fingers_" + tag, "hand_" + tag, w_fingers(tag), scale=(WR, HAND_SCALE))
        # palm faces the body; thumb forward
        Loft([vk(0.965, 0.02, 0.025, x=X), vk(0.94, 0.022, 0.034, x=X), vk(0.90, 0.024, 0.05, x=X - sx * 0.004),
              vk(0.86, 0.022, 0.052, x=X - sx * 0.006), vk(0.845, 0.014, 0.04, x=X - sx * 0.006)]
             ).build(hand, "skin", sides=10, steps=2)
        for y, ln in ((0.036, 0.085), (0.012, 0.095), (-0.012, 0.088), (-0.036, 0.07)):
            keys = [(V(X - sx * 0.006, y * 0.98, 0.872), 0.011, 0.011)]
            for i in range(4):
                f = i / 3.0
                keys.append((V(X - sx * (0.006 + 0.03 * f * f), y * (1 + 0.5 * f), 0.86 - ln * f),
                             0.0125 - 0.004 * f, 0.0125 - 0.004 * f))
            keys.append((keys[-1][0] + V(0, 0, -0.006), 0.003, 0.003))
            Loft(keys).build(fingers, "soot", sides=6, steps=3)
        Loft([(V(X - sx * 0.004, 0.035, 0.925), 0.016, 0.016), (V(X - sx * 0.012, 0.066, 0.905), 0.015, 0.015),
              (V(X - sx * 0.024, 0.09, 0.87), 0.012, 0.012), (V(X - sx * 0.03, 0.098, 0.845), 0.004, 0.004)],
             ref=V(1, 0, 0)).build(hand, "soot", sides=6, steps=2)
        # the nozzle: a glowing disc in the palm
        Loft([(V(X - sx * 0.022, 0.0, 0.895), 0.03, 0.03), (V(X - sx * 0.032, 0.0, 0.895), 0.026, 0.026),
              (V(X - sx * 0.036, 0.0, 0.895), 0.012, 0.012)], ref=V(0, 0, 1)).build(hand, "yellow", sides=8, steps=1)

    # ============================ LEGS
    for sx, tag in ((1, "R"), (-1, "L")):
        X = sx * 0.092
        bone("thigh_" + tag, V(X, 0, 0.955), "pelvis")
        bone("shin_" + tag, V(X, 0, 0.52), "thigh_" + tag)
        bone("foot_" + tag, V(X, 0, 0.09), "shin_" + tag)
        # thigh and shin are one tube through the knee
        leg = part("leg_" + tag, "thigh_" + tag, w_leg(tag))
        Loft([vk(1.02, 0.03, 0.03, x=X), vk(0.99, 0.078, 0.085, x=X), vk(0.92, 0.09, 0.10, 0.098, x=X),
              vk(0.78, 0.08, 0.088, 0.084, x=X), vk(0.62, 0.062, 0.066, x=X), vk(0.52, 0.055, 0.06, 0.06, x=X),
              vk(0.40, 0.055, 0.052, 0.07, x=X), vk(0.24, 0.042, 0.042, 0.046, x=X), vk(0.11, 0.036, 0.038, x=X),
              vk(0.07, 0.03, 0.03, x=X)]).build(leg, "charcoal", sides=12, steps=4)
        # one garter of magenta on the left thigh, for asymmetry
        if sx < 0:
            Loft([vk(0.775, 0.06, 0.06, x=X), vk(0.77, 0.087, 0.094, x=X), vk(0.735, 0.082, 0.089, x=X),
                  vk(0.73, 0.06, 0.06, x=X)]).build(leg, "magenta", sides=12, steps=1)

        sh = part("cuff_" + tag, "shin_" + tag)

        # cavalier boot cuff: flares hard, cut into flame points, rises to guard the knee
        def cuff_fn(u, v, X=X, sx=sx):
            a = 2 * pi * u
            pk = 0.5 + 0.5 * cos(a * 4 - pi)           # four flame points
            front = 0.5 + 0.5 * sin(a)                 # tallest at the front
            h = 0.11 + 0.035 * pk + 0.08 * front ** 2
            r = 0.058 + 0.062 * v ** 1.6
            return V(X + r * cos(a), -0.004 + r * 1.05 * sin(a), 0.33 + h * v)

        sheet(sh, cuff_fn, 16, 3, "ember", "red", "yellow", 0.012, V(X, 0, 0.45), closed_u=True)
        Loft([vk(0.345, 0.03, 0.03, x=X), vk(0.34, 0.064, 0.064, 0.068, x=X), vk(0.315, 0.062, 0.062, 0.066, x=X),
              vk(0.31, 0.03, 0.03, x=X)]).build(sh, "yellow", sides=12, steps=1)

        ft = part("foot_" + tag, "foot_" + tag)
        Loft([(V(X, -0.085, 0.045), 0.012, 0.012), (V(X, -0.07, 0.05), 0.04, 0.05, 0.05),
              (V(X, -0.01, 0.065), 0.052, 0.075, 0.065), (V(X, 0.07, 0.048), 0.058, 0.05, 0.048),
              (V(X, 0.15, 0.036), 0.05, 0.036, 0.036), (V(X, 0.215, 0.04), 0.03, 0.026, 0.026),
              (V(X, 0.26, 0.07), 0.012, 0.012), (V(X, 0.272, 0.10), 0.002, 0.002)],
             ref=V(0, 0, 1)).build(ft, "charcoal", sides=10, steps=2)
        Loft([(V(X, 0.185, 0.038), 0.02, 0.02), (V(X, 0.20, 0.04), 0.04, 0.032), (V(X, 0.225, 0.045), 0.03, 0.027),
              (V(X, 0.262, 0.072), 0.014, 0.014), (V(X, 0.276, 0.105), 0.002, 0.002)],
             ref=V(0, 0, 1)).build(ft, "ember", sides=10, steps=2)

    # ============================ CLOTH: half-cape (left shoulder), coat tails, sash ends
    def tongue(prefix, parent, a0, a1, ztop, ztip, cx, cy, ex, ey, flare, lean, mats, th=0.02, vs=0.42,
               ripple=0.05, back_shift=0.0, top_in=0.0, pw=1.35, cup=0.14):
        L = ztop - ztip
        amid = (a0 + a1) / 2

        def fn(u, v):
            w = 1.0 if v < vs else max(0.03, 1 - ((v - vs) / (1 - vs)) ** pw)
            w *= 1.0 + 0.16 * sin(pi * min(v / max(vs, 0.01), 1.0))
            a = amid + lean * (a1 - a0) * (v * v + 0.25 * sin(v * pi * 2.0) * v) + (u - 0.5) * (a1 - a0) * 1.04 * w
            sc = 1.0 + flare * v ** 1.2
            if top_in:
                k = min(v / 0.12, 1.0)
                sc *= 1.0 - top_in * (1 - k * k * (3 - 2 * k))
            sc *= 1.0 + ripple * sin(u * 2 * pi * 1.5 + a0 * 7) * v
            sc *= 1.0 + cup * (1 - (2 * u - 1) ** 2) * min(v * 2.5, 1.0) * (0.4 + 0.6 * w)
            return V(cx + ex * sc * cos(a), cy + ey * sc * sin(a) - back_shift * v, ztop - v * L)

        cuts = [0.34, 0.67]
        names = [prefix + s for s in "abc"]
        bone(names[0], fn(0.5, 0.0), parent)
        bone(names[1], fn(0.5, cuts[0]), names[0])
        bone(names[2], fn(0.5, cuts[1]), names[1])
        p = part(prefix, names[0], w_chain(names, cuts, lambda co: min(max((ztop - co.z) / L, 0.0), 1.0), soft=0.13))
        ctr = V(cx, cy, (ztop + ztip) / 2)
        sheet(p, fn, 6, 12, mats[0], mats[1], mats[2], th, ctr)

    cape_m = ("red", "magenta", "yellow")
    # four big flame tongues from the left collarbone round the back
    tongue("cape_1", "torso", radians(120), radians(172), 1.535, 1.08, 0, 0.0, 0.315, 0.175, 0.04, -0.25, cape_m, vs=0.15, top_in=0.42, pw=1.15)
    tongue("cape_2", "torso", radians(168), radians(226), 1.545, 0.70, 0, 0.0, 0.32, 0.18, 0.06, -0.3, cape_m, vs=0.14, top_in=0.42, pw=1.1)
    tongue("cape_3", "torso", radians(220), radians(276), 1.545, 0.46, 0, 0.0, 0.32, 0.18, 0.40, 0.4, cape_m, vs=0.14, back_shift=0.05, top_in=0.42, pw=1.1)
    tongue("cape_4", "torso", radians(270), radians(318), 1.535, 0.86, 0, 0.0, 0.315, 0.175, 0.30, 0.5, cape_m, vs=0.14, top_in=0.42, pw=1.15)

    tail_m = ("ember", "red", "yellow")
    tongue("tail_1", "pelvis", radians(150), radians(212), 1.045, 0.60, 0, 0, 0.155, 0.118, 0.45, -0.25, tail_m, vs=0.35)
    tongue("tail_2", "pelvis", radians(206), radians(272), 1.045, 0.36, 0, 0, 0.155, 0.118, 0.60, 0.2, tail_m, vs=0.4, back_shift=0.04)
    tongue("tail_3", "pelvis", radians(268), radians(334), 1.045, 0.30, 0, 0, 0.155, 0.118, 0.60, -0.2, tail_m, vs=0.4, back_shift=0.04)
    tongue("tail_4", "pelvis", radians(328), radians(390), 1.045, 0.66, 0, 0, 0.155, 0.118, 0.45, 0.25, tail_m, vs=0.35)

    # sash ends hanging from the knot, with tassels
    for k, (ln, wd, m, yoff) in enumerate(((0.50, 0.075, "yellow", 0.055), (0.38, 0.065, "magenta", 0.0))):
        K = V(0.165, 0.03 + yoff * 0.3, 1.04)

        def sfn(u, v, K=K, ln=ln, wd=wd, yoff=yoff):
            return V(K.x + 0.03 + 0.05 * v + 0.012 * sin(u * pi * 2 + v * 5), K.y + (u - 0.5) * wd * (1 + 0.3 * v) + yoff * v,
                     K.z - ln * v)

        names = ["sash_%da" % (k + 1), "sash_%db" % (k + 1)]
        bone(names[0], sfn(0.5, 0), "pelvis")
        bone(names[1], sfn(0.5, 0.5), names[0])
        sp = part("sash_%d" % (k + 1), names[0],
                  w_chain(names, [0.5], lambda co, K=K, ln=ln: min(max((K.z - co.z) / ln, 0.0), 1.0), soft=0.2))
        ctr = V(0, 0, 0.8)
        sheet(sp, sfn, 3, 8, m, m, m, 0.01, ctr)
        e = sfn(0.5, 1.0)
        Loft([(e + V(0, 0, 0.02), 0.012, 0.012), (e, 0.03, 0.03), (e + V(0, 0, -0.03), 0.034, 0.034),
              (e + V(0, 0, -0.10), 0.02, 0.02), (e + V(0, 0, -0.13), 0.003, 0.003)]).build(sp, "ember" if m == "yellow" else "yellow", sides=7, steps=2)


def assemble():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    mats = make_materials()
    build_figure()
    col = bpy.context.scene.collection

    arm_data = bpy.data.armatures.new("FireRig")
    arm_obj = bpy.data.objects.new("FireRig", arm_data)
    col.objects.link(arm_obj)
    bpy.context.view_layer.objects.active = arm_obj
    arm_obj.select_set(True)
    bpy.ops.object.mode_set(mode='EDIT')
    eb = {}
    for name, head, parent in BONES:
        b = arm_data.edit_bones.new(name)
        b.head = head
        b.tail = head + V(0, 0, 0.06)
        b.roll = 0.0
        if parent:
            b.parent = eb[parent]
            b.use_connect = False
        eb[name] = b
    bpy.ops.object.mode_set(mode='OBJECT')
    arm_obj.select_set(False)
    bone_names = set(n for n, _, _ in BONES)

    objs = [p.finish(mats, bone_names) for p in Part.all]
    for ob in objs:
        ob.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    mesh_obj = bpy.context.view_layer.objects.active
    mesh_obj.name = "FireBody"
    mesh_obj.data.name = "FireBody"
    me = mesh_obj.data
    md = mesh_obj.modifiers.new("Armature", 'ARMATURE')
    md.object = arm_obj
    mesh_obj.parent = arm_obj
    unw = sum(1 for v in me.vertices if len(v.groups) == 0)
    tris = sum(len(p.vertices) - 2 for p in me.polygons)
    print("FIRE BUILD: %d verts, %d tris, %d bones, %d unweighted" % (len(me.vertices), tris, len(BONES), unw))
    assert unw == 0
    return arm_obj, mesh_obj


def export():
    out = os.path.abspath(OUT)
    os.makedirs(os.path.dirname(out), exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=out, export_format='GLB', use_selection=False, export_apply=False,
                              export_skins=True, export_def_bones=False, export_animations=False, export_yup=True,
                              export_materials='EXPORT', export_influence_nb=4, export_all_influences=False,
                              export_morph=False, export_cameras=False, export_lights=False)
    print("EXPORTED", os.path.relpath(out, HERE))


def pose_test(arm_obj):
    """A stress pose for the preview renders: deep knee and elbow bends, a twist, arm overhead."""
    from mathutils import Quaternion
    pb = arm_obj.pose.bones

    def rot(name, axis, deg):
        b = pb[name]
        b.rotation_mode = 'QUATERNION'
        # bones all share armature axes at rest except that a bone's own Y is armature Z
        m = b.bone.matrix_local.to_3x3()
        b.rotation_quaternion = (m.inverted() @ Quaternion(axis, radians(deg)).to_matrix() @ m).to_quaternion() @ b.rotation_quaternion

    rot("thigh_R", (1, 0, 0), 70)
    rot("shin_R", (1, 0, 0), -110)
    rot("forearm_R", (1, 0, 0), 100)
    rot("upper_arm_L", (0, 1, 0), 150)
    rot("forearm_L", (1, 0, 0), 40)
    rot("spine", (0, 0, 1), 15)
    rot("torso", (0, 0, 1), 15)
    rot("torso", (1, 0, 0), -12)
    rot("fingers_a_R", (0, 1, 0), 70)
    rot("fingers_b_R", (0, 1, 0), 80)
    for n in ("cape_3a", "cape_3b", "cape_3c", "tail_2a", "tail_2b", "tail_2c"):
        rot(n, (1, 0, 0), -22)
    bpy.context.view_layer.update()


def render_previews(folder, tag="fire"):
    sc = bpy.context.scene
    sc.render.engine = 'BLENDER_WORKBENCH'
    sh = sc.display.shading
    sh.light = 'STUDIO'
    sh.color_type = 'MATERIAL'
    sh.show_object_outline = True
    sh.object_outline_color = (0.02, 0.02, 0.03)
    sh.show_cavity = True
    sh.show_shadows = False
    try:
        sc.view_settings.view_transform = 'Standard'
    except Exception:
        pass
    w = bpy.data.worlds.new("w")
    w.color = (0.55, 0.6, 0.62)
    sc.world = w
    sc.render.resolution_x = 520
    sc.render.resolution_y = 860
    sc.render.film_transparent = False
    cam_d = bpy.data.cameras.new("cam")
    cam_d.lens = 100
    cam = bpy.data.objects.new("cam", cam_d)
    sc.collection.objects.link(cam)
    sc.camera = cam
    target = V(0, 0, 0.98)
    views = {"front": (0, 6.2, 1.1), "three_quarter": (-4.2, 4.6, 1.5), "side": (-6.2, 0, 1.1), "back": (1.6, -6.0, 1.4),
             "right": (5.0, 3.6, 1.2)}
    paths = []
    for name, pos in views.items():
        cam.location = pos
        d = target - Vector(pos)
        cam.rotation_euler = d.to_track_quat('-Z', 'Y').to_euler()
        path = os.path.join(folder, "%s_%s.png" % (tag, name))
        sc.render.filepath = path
        bpy.ops.render.render(write_still=True)
        paths.append(path)
    # contact sheet
    try:
        import numpy as np
        imgs = []
        for p in paths:
            im = bpy.data.images.load(p)
            a = np.array(im.pixels[:], dtype=np.float32).reshape(im.size[1], im.size[0], 4)
            imgs.append(a)
        sheet_px = np.concatenate(imgs, axis=1)
        out = bpy.data.images.new("sheet", sheet_px.shape[1], sheet_px.shape[0])
        out.pixels = sheet_px.ravel()
        out.filepath_raw = os.path.join(folder, tag + "_sheet.png")
        out.file_format = 'PNG'
        out.save()
        print("SHEET", out.filepath_raw)
    except Exception as e:
        print("contact sheet failed:", e)



if __name__ == "__main__":
    arm_obj, mesh_obj = assemble()
    if not NOEXPORT:
        export()
    if PREVIEW:
        os.makedirs(PREVIEW, exist_ok=True)
        render_previews(PREVIEW, "fire")
        pose_test(arm_obj)
        render_previews(PREVIEW, "fire_posed")

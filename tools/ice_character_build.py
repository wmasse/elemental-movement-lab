# Builds the ICE hero ("Ilse Varn, the Needle") and exports assets/characters/ice/ice.glb.
#
#   blender.exe --background --python tools/ice_character_build.py -- [--render <dir>] [--pose skate|run|bend]
#                                                                    [--out <file.glb>] [--noexport]
#
# The figure is ONE SKINNED MESH on ONE ARMATURE (it used to be a stack of rigid parts; the
# old model is kept as ice_rigid_backup.glb). Geometry is still authored part by part in the
# rest pose, but every vertex gets hand-written bone weights:
#   - limbs and trunk blend across each joint as a function of rest height only, so tubes that
#     overlap at a joint (thigh/shin, sleeve/cuff, coat/hips) deform together as one solid;
#   - hard pieces (mask, crest, greaves, boots, blades, crystals, fur) ride one bone, or the
#     blend found at their centre, so they never shear;
#   - each coat tail is a 4-bone chain with smooth weights down its length.
# No automatic (bone heat) weights: the model is made of many loose shells and heat weighting
# fails or leaves islands unweighted on exactly that kind of mesh.
# Nothing is baked: scripts/characters/ice_character.gd poses the bones every frame.
# Blender space: +Y is the character's FRONT, +X the character's RIGHT (casting hand), +Z up,
# feet (blade bottoms) at z = 0, total height about 1.84 m. Exported Y-up this becomes
# Godot's "facing -Z, right +X".
#
# Bone names (keep in sync with ice_character.gd):
#   pelvis > spine > chest > head
#   chest > arm_u_R > arm_l_R > hand_R   (and _L)
#   pelvis > leg_u_R > leg_l_R > foot_R > blade_R   (and _L)
#   pelvis > tail_FR_0 > tail_FR_1 > tail_FR_2 > tail_FR_3   (FR, FL, BR, BL)

import bpy, bmesh, math, sys, os
from math import sin, cos, pi, radians
from mathutils import Vector, Matrix

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "assets", "characters", "ice", "ice.glb")
argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
RENDER_DIR = argv[argv.index("--render") + 1] if "--render" in argv else ""
NOEXPORT = "--noexport" in argv
if "--out" in argv:
    OUT = argv[argv.index("--out") + 1]
POSE = argv[argv.index("--pose") + 1] if "--pose" in argv else ""

# ------------------------------------------------------------------ palette (60 navy / 30 cyan+violet / 10 snow+mint)
PAL = {
    "navy":      "#18224f",   # coat
    "navy_deep": "#0d1332",   # undersuit, gloves
    "navy_lite": "#2b3c86",   # coat flap, armour plates
    "cyan":      "#56ccf2",   # glacier cyan: trim, greaves, crest
    "violet":    "#7b6af0",   # arctic violet: lining, sash, cuffs
    "violet_lt": "#b0a3ff",   # pale violet facets
    "mint":      "#a4f5d6",   # mint frost: blades, casting hand, visor glow
    "snow":      "#f4f9ff",   # fur, snow dusting
    "ice":       "#cfefff",   # pale cut ice
    "visor":     "#060918",   # visor slit
}
MATS = list(PAL.keys())
MI = {n: i for i, n in enumerate(MATS)}


def srgb_to_lin(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def make_materials():
    out = []
    for name in MATS:
        h = PAL[name].lstrip("#")
        rgb = [int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4)]
        lin = [srgb_to_lin(c) for c in rgb]
        m = bpy.data.materials.new("ice_" + name)
        m.diffuse_color = (*lin, 1.0)
        try:
            m.use_nodes = True
        except Exception:
            pass
        nt = m.node_tree
        if nt is not None:
            bsdf = next((n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"), None)
            if bsdf is None:
                bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
                outn = next((n for n in nt.nodes if n.type == "OUTPUT_MATERIAL"), None) or nt.nodes.new("ShaderNodeOutputMaterial")
                nt.links.new(bsdf.outputs[0], outn.inputs[0])
            bsdf.inputs["Base Color"].default_value = (*lin, 1.0)
            bsdf.inputs["Roughness"].default_value = 1.0
            bsdf.inputs["Metallic"].default_value = 0.0
        m.use_backface_culling = True
        out.append(m)
    return out


# ------------------------------------------------------------------ small helpers
def sgn(v):
    return 1.0 if v >= 0 else -1.0


def lerp(a, b, t):
    return a + (b - a) * t


def smooth(t):
    t = max(0.0, min(1.0, t))
    return t * t * (3 - 2 * t)


def V(x, y, z):
    return Vector((x, y, z))


def frame_of(d):
    d = d.normalized()
    ref = V(0, 0, 1) if abs(d.z) < 0.9 else V(1, 0, 0)
    u = d.cross(ref).normalized()
    v = d.cross(u).normalized()
    return d, u, v


def mat_of(m):
    return MI[m] if isinstance(m, str) else m


def shade(bm, flat=False, angle=38.0):
    """Smooth faces with sharp creases, or fully faceted."""
    bm.normal_update()
    for f in bm.faces:
        f.smooth = not flat
    if not flat:
        lim = radians(angle)
        for e in bm.edges:
            if len(e.link_faces) == 2:
                e.smooth = e.calc_face_angle(0.0) < lim
    return bm


def close_shell(bm):
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return bm


def loft(rings, mat="navy", matfn=None, cap0=True, cap1=True, tip0=None, tip1=None):
    """Bridge a list of closed rings (lists of Vector, same count). tipN: a point to fan to."""
    bm = bmesh.new()
    n = len(rings[0])
    vr = [[bm.verts.new(p) for p in r] for r in rings]
    for r in range(len(rings) - 1):
        for i in range(n):
            j = (i + 1) % n
            f = bm.faces.new((vr[r][i], vr[r][j], vr[r + 1][j], vr[r + 1][i]))
            f.material_index = mat_of(matfn(r, i) if matfn else mat)
    for ring, tip, cap, r in ((vr[0], tip0, cap0, 0), (vr[-1], tip1, cap1, len(rings) - 2)):
        m = mat_of(matfn(r, 0) if matfn else mat)
        if tip is not None:
            t = bm.verts.new(tip)
            for i in range(n):
                f = bm.faces.new((ring[i], ring[(i + 1) % n], t))
                f.material_index = mat_of(matfn(r, i) if matfn else mat)
        elif cap:
            f = bm.faces.new(ring)
            f.material_index = m
    return close_shell(bm)


def slab(top, bot, matfn_top, mat_bot, mat_rim=None):
    """Closed thin shell from two matching grids [row][col] of Vectors."""
    bm = bmesh.new()
    R, C = len(top), len(top[0])
    vt = [[bm.verts.new(p) for p in row] for row in top]
    vb = [[bm.verts.new(p) for p in row] for row in bot]
    for r in range(R - 1):
        for c in range(C - 1):
            f = bm.faces.new((vt[r][c], vt[r][c + 1], vt[r + 1][c + 1], vt[r + 1][c]))
            f.material_index = mat_of(matfn_top(r, c))
            f = bm.faces.new((vb[r][c], vb[r + 1][c], vb[r + 1][c + 1], vb[r][c + 1]))
            f.material_index = mat_of(mat_bot)
    rim = mat_of(mat_rim if mat_rim is not None else mat_bot)
    border = [(0, c) for c in range(C)] + [(r, C - 1) for r in range(1, R)] + \
             [(R - 1, c) for c in range(C - 2, -1, -1)] + [(r, 0) for r in range(R - 2, 0, -1)]
    for k in range(len(border)):
        a, b = border[k], border[(k + 1) % len(border)]
        f = bm.faces.new((vt[a[0]][a[1]], vt[b[0]][b[1]], vb[b[0]][b[1]], vb[a[0]][a[1]]))
        f.material_index = rim
    return close_shell(bm)


class Tube:
    """A vertical body of revolution-ish shape defined by cross-section rows
    (z, rx, ry_front[, ry_back, cx, cy, p]) and sampled smoothly, so that patches and ribbons
    can be laid exactly on its surface."""

    def __init__(self, rows):
        full = []
        for r in rows:
            r = list(r)
            if len(r) < 3:
                r.append(r[1])
            if len(r) < 4:
                r.append(r[2])
            while len(r) < 6:
                r.append(0.0)
            if len(r) < 7:
                r.append(2.0)
            full.append(r)
        self.rows = sorted(full, key=lambda r: r[0])
        self.z0, self.z1 = self.rows[0][0], self.rows[-1][0]

    def params(self, z):
        rows = self.rows
        z = max(self.z0, min(self.z1, z))
        k = 0
        while k < len(rows) - 2 and z > rows[k + 1][0]:
            k += 1
        a, b = rows[k], rows[k + 1]
        h = b[0] - a[0]
        t = (z - a[0]) / h
        out = []
        for c in range(1, 7):
            def tan(i):
                lo, hi = max(0, i - 1), min(len(rows) - 1, i + 1)
                return (rows[hi][c] - rows[lo][c]) / (rows[hi][0] - rows[lo][0])
            m0, m1 = tan(k) * h, tan(k + 1) * h
            t2, t3 = t * t, t * t * t
            v = (2 * t3 - 3 * t2 + 1) * a[c] + (t3 - 2 * t2 + t) * m0 + (-2 * t3 + 3 * t2) * b[c] + (t3 - t2) * m1
            lo_, hi_ = min(a[c], b[c]), max(a[c], b[c])
            if c in (1, 2, 3, 6):   # radii and exponent must not overshoot
                v = max(lo_, min(hi_, v))
            out.append(v)
        return out

    def point(self, a, z, lift=0.0):
        rx, ryf, ryb, cx, cy, p = self.params(z)
        c, s = cos(a), sin(a)
        e = 2.0 / p
        x = rx * sgn(c) * abs(c) ** e
        y = (ryf if s >= 0 else ryb) * sgn(s) * abs(s) ** e
        P = V(cx + x, cy + y, z)
        if lift:
            P += self.normal(a, z) * lift
        return P

    def normal(self, a, z):
        d = 2e-3
        za, zb = max(self.z0, z - d), min(self.z1, z + d)
        da = self.point(a + d, z) - self.point(a - d, z)
        dz = self.point(a, zb) - self.point(a, za)
        n = da.cross(dz)
        if n.length < 1e-9:
            return V(cos(a), sin(a), 0)
        return n.normalized()

    def mesh(self, n=12, sub=2, mat="navy", matfn=None, zs=None, extra=None):
        """matfn(z, angle) -> material. extra: (z0, z1, step) spans that get additional rings,
        so the surface has enough edge loops to bend smoothly where a joint is."""
        if zs is None:
            zs = []
            for k in range(len(self.rows) - 1):
                for j in range(sub):
                    zs.append(lerp(self.rows[k][0], self.rows[k + 1][0], j / sub))
            zs.append(self.z1)
        if extra:
            for (e0, e1, step) in extra:
                z = e0
                while z <= e1 + 1e-6:
                    if self.z0 < z < self.z1 and min(abs(z - q) for q in zs) > step * 0.45:
                        zs.append(z)
                    z += step
            zs = sorted(zs)
        rings, tip0, tip1 = [], None, None
        for i, z in enumerate(zs):
            pr = self.params(z)
            if max(pr[0], pr[1]) < 0.013 and i in (0, len(zs) - 1):
                if i == 0:
                    tip0 = V(pr[3], pr[4], z)
                else:
                    tip1 = V(pr[3], pr[4], z)
                continue
            rings.append((z, [self.point(2 * pi * k / n, z) for k in range(n)]))
        zz = [r[0] for r in rings]
        fn = None
        if matfn:
            def fn(r, i):
                r = max(0, min(len(zz) - 2, r))
                return matfn((zz[r] + zz[r + 1]) * 0.5, 2 * pi * (i + 0.5) / n)
        return loft([r[1] for r in rings], mat, fn, tip0=tip0, tip1=tip1)

    def patch(self, afn, zfn, nu, nv, lift=0.008, mat="navy_lite", rim=None, liftfn=None, matfn=None, sink=0.006):
        """Raised plate on the surface. afn(u,v)->angle, zfn(u,v)->z, u,v in 0..1."""
        top, bot = [], []
        for j in range(nv + 1):
            v = j / nv
            rt, rb = [], []
            for i in range(nu + 1):
                u = i / nu
                a, z = afn(u, v), zfn(u, v)
                P, N = self.point(a, z), self.normal(a, z)
                rt.append(P + N * (lift + (liftfn(u, v) if liftfn else 0.0)))
                rb.append(P - N * sink)
            top.append(rt)
            bot.append(rb)
        mf = (lambda r, c: matfn((c + 0.5) / nu, (r + 0.5) / nv)) if matfn else (lambda r, c: mat)
        return slab(top, bot, mf, mat, rim if rim else mat)

    def ribbon(self, path, width=0.014, lift=0.011, mat="cyan", sink=0.004):
        """Raised piping along a path of (angle, z) points."""
        top, bot = [], []
        pts = [self.point(a, z) for a, z in path]
        for k, (a, z) in enumerate(path):
            P, N = pts[k], self.normal(a, z)
            T = (pts[min(k + 1, len(pts) - 1)] - pts[max(k - 1, 0)]).normalized()
            S = N.cross(T).normalized() * (width * 0.5)
            top.append([P - S + N * lift * 0.6, P + N * lift, P + S + N * lift * 0.6])
            bot.append([P - S - N * sink, P - N * sink, P + S - N * sink])
        return slab(top, bot, lambda r, c: mat, mat)


def crystal(base, tip, r, n=5, mats=("ice", "cyan", "violet_lt"), waist=0.3, twist=0.0, base_scale=0.6):
    d, u, v = frame_of(tip - base)
    L = (tip - base).length
    r0 = [base + (u * cos(2 * pi * i / n + twist) + v * sin(2 * pi * i / n + twist)) * r * base_scale for i in range(n)]
    r1 = [base + d * L * waist + (u * cos(2 * pi * i / n + twist) + v * sin(2 * pi * i / n + twist)) * r for i in range(n)]
    bm = loft([r0, r1], matfn=lambda rr, i: mats[i % len(mats)], tip1=tip, cap0=True)
    return shade(bm, flat=True)


def tuft(base, d, L, r, mat="snow", n=6, bend=None):
    d, u, v = frame_of(d)
    rings = []
    for t, s in ((0.0, 0.55), (0.28, 1.0), (0.62, 0.72)):
        c = base + d * L * t + (bend * (t * t * L) if bend else V(0, 0, 0))
        rings.append([c + (u * cos(2 * pi * i / n) + v * sin(2 * pi * i / n)) * r * s for i in range(n)])
    tip = base + d * L + (bend * L if bend else V(0, 0, 0))
    return shade(loft(rings, mat, tip1=tip), angle=70)


def puff(c, d, r, L, mat="snow", n=8):
    """Soft rounded lump of fur, elongated along d."""
    d, u, v = frame_of(d)
    rings = []
    for t, k in ((-0.75, 0.55), (-0.3, 0.92), (0.2, 1.0), (0.65, 0.8), (0.95, 0.45)):
        cc = c + d * L * t
        rings.append([cc + (u * cos(2 * pi * i / n) + v * sin(2 * pi * i / n)) * r * k for i in range(n)])
    return shade(loft(rings, mat, tip0=c - d * L * 1.0, tip1=c + d * L * 1.15), angle=80)


def capsule(p0, p1, r0, r1, n=6, mat="navy_deep", flat=False):
    d, u, v = frame_of(p1 - p0)
    def ring(c, r):
        return [c + (u * cos(2 * pi * i / n) + v * sin(2 * pi * i / n)) * r for i in range(n)]
    rings = [ring(p0 - d * r0 * 0.5, r0 * 0.6), ring(p0, r0), ring(p1, r1), ring(p1 + d * r1 * 0.6, r1 * 0.55)]
    return shade(loft(rings, mat), flat=flat, angle=60)


def net_shell(verts, faces, thickness, center, mirror=True):
    """Faceted shell from a hand-written vertex net. faces: (indices..., material).
    Mirrored across x = 0; inner layer is pulled toward `center`."""
    bm = bmesh.new()
    def build(sx):
        outer = [bm.verts.new(V(p[0] * sx, p[1], p[2])) for p in verts]
        inner = []
        for p in verts:
            P = V(p[0] * sx, p[1], p[2])
            inner.append(bm.verts.new(P + (center - P).normalized() * thickness))
        for f in faces:
            idx, m = f[:-1], f[-1]
            try:
                fo = bm.faces.new([outer[i] for i in idx])
                fo.material_index = mat_of(m)
                fi = bm.faces.new([inner[i] for i in reversed(idx)])
                fi.material_index = mat_of("navy_deep")
            except ValueError:
                pass
    build(1.0)
    if mirror:
        build(-1.0)
        bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-5)
    # close the rim
    for e in [e for e in bm.edges if len(e.link_faces) == 1]:
        pass
    close_shell(bm)
    return shade(bm, flat=True)


# ------------------------------------------------------------------ parts
PARTS = {}


class Part:
    """A bucket of geometry in rest-pose world space. `w` on add() says how it is skinned:
    None = per vertex by the part's joint rule (auto_w), "rigid" = the whole piece takes the
    weights found at its centre, "chain:FR" = coat-tail chain, any other string = that bone."""

    def __init__(self, name, joint=None, parent=None):
        self.name = name
        self.bm = bmesh.new()
        self.spans = []
        PARTS[name] = self

    def add(self, bm, mirror=False, w=None):
        if mirror:
            bmesh.ops.scale(bm, vec=(-1, 1, 1), verts=bm.verts[:])
            bmesh.ops.reverse_faces(bm, faces=bm.faces[:])
        tmp = bpy.data.meshes.new("tmp")
        bm.to_mesh(tmp)
        bm.free()
        n0 = len(self.bm.verts)
        self.bm.from_mesh(tmp)
        bpy.data.meshes.remove(tmp)
        self.spans.append((n0, len(self.bm.verts), w))

    def weights(self):
        bm = self.bm
        bm.verts.ensure_lookup_table()
        side = self.name[-1] if self.name[-2:] in ("_R", "_L") else ""
        out = [None] * len(bm.verts)
        for n0, n1, w in self.spans:
            idx = range(n0, n1)
            if n1 <= n0:
                continue
            if w is None:
                for i in idx:
                    out[i] = auto_w(self.name, bm.verts[i].co)
            elif w == "rigid":
                c = Vector((0, 0, 0))
                for i in idx:
                    c += bm.verts[i].co
                ww = auto_w(self.name, c / (n1 - n0))
                for i in idx:
                    out[i] = ww
            elif w.startswith("chain:"):
                for i in idx:
                    out[i] = tail_w(w[6:], bm.verts[i].co)
            else:
                bn = w + ("_" + side if w in SIDED else "")
                for i in idx:
                    out[i] = {bn: 1.0}
        return out

    def build(self, materials):
        bm = self.bm
        wts = self.weights()
        bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4])
        used = sorted({f.material_index for f in bm.faces})
        remap = {m: i for i, m in enumerate(used)}
        for f in bm.faces:
            f.material_index = remap[f.material_index]
        me = bpy.data.meshes.new(self.name)
        bm.to_mesh(me)
        for m in used:
            me.materials.append(materials[m])
        ob = bpy.data.objects.new(self.name, me)
        bpy.context.scene.collection.objects.link(ob)
        groups = {}
        for vi, w in enumerate(wts):
            items = sorted(((b, x) for b, x in w.items() if x > 0.004), key=lambda kv: -kv[1])[:4]
            tot = sum(x for _, x in items)
            assert tot > 0, self.name
            for bn, x in items:
                assert bn in BONE_NAMES, "%s: unknown bone %s" % (self.name, bn)
                g = groups.get(bn)
                if g is None:
                    g = groups[bn] = ob.vertex_groups.new(name=bn)
                g.add([vi], x / tot, "REPLACE")
        self.ob = ob
        return ob


def mirror_pt(p):
    return V(-p.x, p.y, p.z)


# joints (right side; left is mirrored)
J_PELVIS = V(0, 0, 1.00)
J_TORSO = V(0, 0, 1.09)
J_NECK = V(0, 0.0, 1.545)
J_SHOULDER = V(0.200, 0.0, 1.455)
J_ELBOW = V(0.200, 0.0, 1.185)
J_WRIST = V(0.200, 0.0, 0.935)
J_HIP = V(0.086, 0.0, 0.975)
J_KNEE = V(0.086, 0.0, 0.545)
J_ANKLE = V(0.086, 0.0, 0.135)
J_BLADE = V(0.086, 0.0, 0.058)
J_CHEST = V(0, 0, 1.30)

# coat tails: four panels, each a chain of four bones. Joint heights per chain, front / back.
TAIL_NAMES = ("FR", "FL", "BR", "BL")
TAIL_Z = {"F": (1.095, 0.93, 0.79, 0.665), "B": (1.095, 0.88, 0.68, 0.50)}
TAIL_LINKS = 4
SIDED = ("arm_u", "arm_l", "hand", "leg_u", "leg_l", "foot", "blade")


def sstep(z, zc, h):
    """0 below zc - h, 1 above zc + h."""
    return smooth((z - (zc - h)) / (2 * h))


def auto_w(name, P):
    """Bone weights for a vertex of part `name` at rest position P. Every limb hangs straight
    down in the rest pose, so the blend across a joint is a function of height alone, which
    also guarantees that shells overlapping at a joint move together."""
    z = P.z
    sfx = name[-2:] if name[-2:] in ("_R", "_L") else ""
    base = name[:-2] if sfx else name
    if base == "pelvis":
        t = sstep(z, 1.09, 0.055)
        return {"pelvis": 1 - t, "spine": t}
    if base == "torso":
        t1 = sstep(z, 1.09, 0.055)
        t2 = sstep(z, 1.30, 0.085)
        return {"pelvis": 1 - t1, "spine": t1 * (1 - t2), "chest": t1 * t2}
    if base == "head":
        t = sstep(z, 1.558, 0.032)
        return {"chest": 1 - t, "head": t}
    if base == "arm_u":
        e = sstep(z, J_ELBOW.z, 0.045)
        c = sstep(z, 1.485, 0.05) * 0.5
        return {"arm_l" + sfx: 1 - e, "arm_u" + sfx: e * (1 - c), "chest": e * c}
    if base == "arm_l":
        # no blend at the wrist: the hand twists a long way there and a blended ring would
        # wring like a sweet wrapper; the glove simply turns inside the cuff
        e = sstep(z, J_ELBOW.z, 0.045)
        return {"arm_l" + sfx: 1 - e, "arm_u" + sfx: e}
    if base == "hand":
        return {"hand" + sfx: 1.0}
    if base == "leg_u":
        k = sstep(z, J_KNEE.z, 0.055)
        p = sstep(z, 0.965, 0.06) * 0.65
        return {"leg_l" + sfx: 1 - k, "leg_u" + sfx: k * (1 - p), "pelvis": k * p}
    if base == "leg_l":
        k = sstep(z, J_KNEE.z, 0.055)
        a = sstep(z, 0.150, 0.03)
        return {"foot" + sfx: 1 - a, "leg_l" + sfx: a * (1 - k), "leg_u" + sfx: a * k}
    if base == "foot":
        a = sstep(z, 0.168, 0.028)
        return {"foot" + sfx: 1 - a, "leg_l" + sfx: a}
    if base == "blade":
        return {"blade" + sfx: 1.0}
    if base.startswith("tail"):
        return tail_w(name[5:], P)
    raise KeyError(name)


def tail_w(name, P):
    """Weights down a coat-tail chain: hangs off the pelvis under the belt, then link to link."""
    zs = TAIL_Z[name[0]]
    z = P.z
    sh = [1.0] + [0.0] * (TAIL_LINKS - 1)
    for k in range(1, TAIL_LINKS):
        below = (zs[k] - zs[k + 1]) if k + 1 < TAIL_LINKS else (zs[k - 1] - zs[k])
        h = 0.42 * min(zs[k - 1] - zs[k], below)
        t = smooth((zs[k] - z + h) / (2 * h))
        for j in range(k):
            sh[k] += sh[j] * t
            sh[j] *= 1 - t
    p = sstep(z, 1.045, 0.045)
    w = {"pelvis": p}
    for k in range(TAIL_LINKS):
        w["tail_%s_%d" % (name, k)] = sh[k] * (1 - p)
    return w

TORSO = Tube([
    (1.04, 0.112, 0.088, 0.086, 0, 0, 2.2),
    (1.12, 0.114, 0.090, 0.086, 0, 0, 2.2),
    (1.22, 0.138, 0.108, 0.096, 0, 0.002, 2.15),
    (1.33, 0.166, 0.126, 0.106, 0, 0.006, 2.1),
    (1.42, 0.180, 0.120, 0.104, 0, 0.004, 2.05),
    (1.47, 0.158, 0.100, 0.094, 0, 0.0, 2.0),
    (1.515, 0.100, 0.074, 0.074, 0, 0.0, 2.0),
    (1.545, 0.050, 0.050, 0.050, 0, 0.0, 2.0),
])

SKIRT = Tube([
    (0.30, 0.200, 0.158, 0.205, 0, 0, 2.2),
    (0.60, 0.196, 0.156, 0.186, 0, 0, 2.2),
    (0.85, 0.188, 0.148, 0.160, 0, 0, 2.2),
    (1.00, 0.170, 0.132, 0.136, 0, 0, 2.2),
    (1.10, 0.134, 0.102, 0.098, 0, 0, 2.3),
])
TAIL_SPLIT_Z = 0.76


def build_pelvis():
    p = Part("pelvis", J_PELVIS)
    hips = Tube([
        (0.875, 0.02, 0.02),
        (0.90, 0.10, 0.075, 0.085),
        (0.95, 0.146, 0.106, 0.114),
        (1.02, 0.148, 0.110, 0.114),
        (1.10, 0.126, 0.096, 0.092),
        (1.13, 0.10, 0.08, 0.08),
    ])
    p.add(shade(hips.mesh(14, 2, "navy_deep")))
    belt = Tube([
        (1.052, 0.130, 0.100, 0.096, 0, 0, 2.3),
        (1.064, 0.143, 0.111, 0.107, 0, 0, 2.3),
        (1.108, 0.145, 0.113, 0.108, 0, 0, 2.3),
        (1.122, 0.130, 0.100, 0.096, 0, 0, 2.3),
    ])
    p.add(shade(belt.mesh(16, 1, "violet")))
    # sash knot + crystal buckle, off centre toward the casting side
    b = belt.point(radians(74), 1.086)
    n = belt.normal(radians(74), 1.086)
    p.add(crystal(b - n * 0.01, b + n * 0.02, 0.034, n=4, mats=("mint", "ice"), waist=0.5, twist=pi / 4, base_scale=1.0), w="rigid")
    # two short sash ends hanging from the knot
    for k, (ang, L) in enumerate(((84, 0.20), (66, 0.15))):
        top, bot = [], []
        for j in range(5):
            t = j / 4
            z = 1.07 - L * t
            a = radians(ang + (4 if k else -4) * t)
            row_t, row_b = [], []
            for s in (-1, 0, 1):
                aa = a + radians(s * (5.0 - 2.0 * t))
                zz = z - (0.03 * (1 - abs(s)) if j == 4 else 0.0)
                P = SKIRT.point(aa, max(0.31, zz)) if zz < 1.09 else belt.point(aa, zz)
                N = V(cos(aa), sin(aa), 0)
                row_t.append(P + N * (0.024 - 0.006 * t))
                row_b.append(P + N * (0.014 - 0.006 * t))
            top.append(row_t)
            bot.append(row_b)
        # the sash ends lie on the front-right coat tail and ride its chain
        p.add(shade(slab(top, bot, lambda r, c: "violet" if r < 3 else "violet_lt", "violet"), angle=50), w="chain:FR")
    return p


def build_torso():
    p = Part("torso", J_TORSO, "pelvis")
    p.add(shade(TORSO.mesh(18, 3, "navy")))
    # double-breasted flap, closing along a diagonal from the left collar to the right hip
    aR = radians(32)
    def aL(v):
        return radians(lerp(126, 80, v))
    def zf(u, v):
        return lerp(1.462, 1.118, v)
    p.add(shade(TORSO.patch(lambda u, v: lerp(aR, aL(v), u), zf, 8, 8, lift=0.008, mat="navy_lite"), angle=50))
    path = [(aL(v / 12), zf(0, v / 12)) for v in range(13)]
    p.add(shade(TORSO.ribbon(path, 0.016, 0.014, "cyan"), angle=50))
    for v in (0.22, 0.5, 0.78):
        a, z = aL(v) - radians(13), zf(0, v)
        P, N = TORSO.point(a, z), TORSO.normal(a, z)
        p.add(crystal(P, P + N * 0.02, 0.013, n=4, mats=("mint", "ice"), waist=0.45, base_scale=1.0), w="rigid")
    # lighter yoke across the shoulder blades, dipping to a point on the spine
    p.add(shade(TORSO.patch(lambda u, v: radians(lerp(196, 344, u)),
                            lambda u, v: lerp(1.468, 1.40 - 0.10 * (1 - abs(2 * u - 1)) ** 1.2, v),
                            12, 4, lift=0.007, mat="navy_lite"), angle=50))
    p.add(shade(TORSO.ribbon([(radians(lerp(196, 344, k / 16)), 1.40 - 0.10 * (1 - abs(2 * k / 16 - 1)) ** 1.2) for k in range(17)],
                             0.014, 0.013, "cyan"), angle=50))
    # spine piping and a cut-ice emblem between the shoulder blades (the camera sees the back)
    p.add(shade(TORSO.ribbon([(radians(270), lerp(1.47, 1.10, k / 10)) for k in range(11)], 0.014, 0.012, "cyan"), angle=50))
    c = TORSO.point(radians(270), 1.25)
    nb = TORSO.normal(radians(270), 1.25)
    for dx, dz, L, r, tw in ((0, 0.0, 0.0, 0.0, 0),):
        pass
    # emblem: a tall four-point star of thin crystal plates
    for ang, L, w in ((90, 0.11, 0.032), (270, 0.14, 0.034), (0, 0.085, 0.028), (180, 0.085, 0.028)):
        dirv = V(cos(radians(ang)), 0, sin(radians(ang)))
        base = c + nb * 0.004
        tip = base + dirv * L + nb * 0.004
        side = dirv.cross(nb).normalized() * w
        bmx = bmesh.new()
        vs = [bmx.verts.new(q) for q in (base - nb * 0.012, base + side + dirv * L * 0.18, base + nb * 0.016 + dirv * L * 0.2, base - side + dirv * L * 0.18, tip)]
        for idx, m in (((0, 1, 2), "ice"), ((0, 2, 3), "cyan"), ((1, 4, 2), "cyan"), ((2, 4, 3), "ice"), ((0, 3, 4), "navy"), ((0, 4, 1), "navy")):
            f = bmx.faces.new([vs[i] for i in idx])
            f.material_index = MI[m]
        close_shell(bmx)
        p.add(shade(bmx, flat=True), w="rigid")

    # high standing collar: navy outside, violet inside, snow fur on the rim
    def collar_pt(u, v, off):
        a = radians(lerp(122, 418, u))
        rise = sin(pi * u) ** 0.7
        zt = 1.575 + 0.078 * rise
        z = lerp(1.485, zt, v)
        rx = lerp(0.098, 0.128, v ** 0.8) + off
        ry = lerp(0.086, 0.118, v ** 0.8) + off
        cy = lerp(-0.004, -0.022, v) * (0.4 + 0.6 * rise)
        return V(rx * cos(a), cy + ry * sin(a), z)
    NU, NV = 18, 4
    top = [[collar_pt(i / NU, j / NV, 0.007) for i in range(NU + 1)] for j in range(NV + 1)]
    bot = [[collar_pt(i / NU, j / NV, -0.004) for i in range(NU + 1)] for j in range(NV + 1)]
    p.add(shade(slab(top, bot, lambda r, c: "navy", "violet", "violet"), angle=60), w="chest")
    NT = 17
    for k in range(NT):
        u = k / (NT - 1)
        uu = lerp(0.02, 0.98, u)
        P = collar_pt(uu, 1.0, 0.010)
        a = radians(lerp(122, 418, uu))
        out = V(cos(a), sin(a), 0)
        tang = V(-sin(a), cos(a), 0)
        r = (0.041, 0.033, 0.037)[k % 3] * (0.8 if k in (0, NT - 1) else 1.0)
        dz = (0.006, -0.012, 0.0)[k % 3]
        p.add(puff(P + V(0, 0, dz) + out * (0.0, 0.014, 0.006)[k % 3],
                   tang * (1 if k % 2 else -1) + V(0, 0, (0.5, -0.35, 0.1)[k % 3]) + out * 0.3, r, r * 1.3), w="chest")

    # casting shoulder: a cluster of ice shards. other shoulder: a sharp swept violet epaulette.
    s = V(0.178, -0.005, 1.478)
    p.add(crystal(s, s + V(0.085, -0.03, 0.115), 0.036, 5, twist=0.3), w="chest")
    p.add(crystal(s + V(-0.03, 0.02, 0.0), s + V(0.0, 0.05, 0.085), 0.027, 5, mats=("cyan", "ice", "mint")), w="chest")
    p.add(crystal(s + V(0.01, -0.04, -0.005), s + V(0.07, -0.10, 0.05), 0.025, 5, mats=("violet_lt", "ice", "cyan")), w="chest")
    e = V(-0.150, 0.0, 1.487)
    bmx = bmesh.new()
    pts = [e + V(0.03, 0.0, 0.014), e + V(-0.02, 0.075, -0.012), e + V(-0.13, 0.0, 0.004), e + V(-0.02, -0.085, -0.012),
           e + V(-0.055, 0.0, 0.03), e + V(-0.03, 0.0, -0.04)]
    vs = [bmx.verts.new(q) for q in pts]
    for idx, m in (((0, 1, 4), "violet"), ((1, 2, 4), "violet_lt"), ((2, 3, 4), "violet"), ((3, 0, 4), "violet_lt"),
                   ((1, 0, 5), "navy"), ((2, 1, 5), "cyan"), ((3, 2, 5), "cyan"), ((0, 3, 5), "navy")):
        f = bmx.faces.new([vs[i] for i in idx])
        f.material_index = MI[m]
    close_shell(bmx)
    p.add(shade(bmx, flat=True), w="chest")
    return p


def build_head():
    p = Part("head", J_NECK, "torso")
    neck = Tube([(1.50, 0.044, 0.046), (1.62, 0.04, 0.042)])
    p.add(shade(neck.mesh(10, 1, "navy_deep")))
    hood = Tube([
        (1.585, 0.03, 0.035, 0.04, 0, 0.004),
        (1.615, 0.066, 0.076, 0.080, 0, 0.004),
        (1.670, 0.083, 0.092, 0.100, 0, 0.004),
        (1.730, 0.085, 0.094, 0.106, 0, 0.000),
        (1.780, 0.070, 0.080, 0.094, 0, -0.004),
        (1.812, 0.030, 0.036, 0.048, 0, -0.010),
        (1.820, 0.008, 0.008, 0.01, 0, -0.012),
    ])
    p.add(shade(hood.mesh(14, 2, "navy")), w="head")
    # swept-back blade crest: the speed-skater's aero helmet, in cut ice
    st = [(-0.02, 1.775, 0.050, 0.030), (-0.10, 1.785, 0.050, 0.024), (-0.19, 1.805, 0.034, 0.014), (-0.27, 1.83, 0.016, 0.006)]
    rings = [[V(0, y, z + h), V(w, y, z), V(0, y, z - h), V(-w, y, z)] for (y, z, h, w) in st]
    fin = loft(rings, matfn=lambda r, i: ("cyan", "ice", "cyan", "ice")[(i + r) % 4] if i < 2 else ("violet_lt", "cyan")[(i + r) % 2], tip1=V(0, -0.345, 1.86))
    p.add(shade(fin, flat=True), w="head")
    # two small side vanes
    for sx in (1, -1):
        b = V(0.075 * sx, -0.03, 1.735)
        p.add(crystal(b, b + V(0.03 * sx, -0.15, 0.03), 0.02, 4, mats=("cyan", "ice")), w="head")

    # faceted mask, one V-shaped visor slit
    T0, T1 = (0, 0.066, 1.812), (0.052, 0.046, 1.782)
    B0, B1, B2 = (0, 0.110, 1.728), (0.047, 0.101, 1.742), (0.089, 0.052, 1.757)
    S0, S1, S2 = (0, 0.113, 1.706), (0.047, 0.103, 1.717), (0.091, 0.050, 1.731)
    C0, C1, C2 = (0, 0.124, 1.664), (0.052, 0.094, 1.658), (0.083, 0.046, 1.672)
    J1, K0 = (0.040, 0.078, 1.604), (0, 0.096, 1.552)
    def inset(pnt, dz):
        return (pnt[0] * 0.97, pnt[1] - 0.016, pnt[2] + dz)
    verts = [T0, T1, B0, B1, B2, S0, S1, S2, C0, C1, C2, J1, K0,
             inset(B0, -0.004), inset(B1, -0.004), inset(B2, -0.004), inset(S0, 0.004), inset(S1, 0.004), inset(S2, 0.004)]
    iT0, iT1, iB0, iB1, iB2, iS0, iS1, iS2, iC0, iC1, iC2, iJ1, iK0, bB0, bB1, bB2, bS0, bS1, bS2 = range(19)
    faces = [
        (iT0, iB0, iB1, "ice"), (iT0, iB1, iT1, "cyan"), (iT1, iB1, iB2, "violet_lt"),
        (iB0, bB0, bB1, iB1, "navy_deep"), (iB1, bB1, bB2, iB2, "navy_deep"),
        (bS0, iS0, iS1, bS1, "navy_deep"), (bS1, iS1, iS2, bS2, "navy_deep"),
        (bB0, bS0, bS1, bB1, "visor"), (bB1, bS1, bS2, bB2, "visor"),
        (iB2, bB2, bS2, iS2, "navy_deep"),
        (iS0, iC0, iC1, "ice"), (iS0, iC1, iS1, "cyan"), (iS1, iC1, iC2, "ice"), (iS1, iC2, iS2, "violet_lt"),
        (iC0, iK0, iJ1, "cyan"), (iC0, iJ1, iC1, "ice"), (iC1, iJ1, iC2, "cyan"),
    ]
    p.add(net_shell(verts, faces, 0.012, V(0, 0.0, 1.69)), w="head")
    # mint glow sliver deep in the slit
    for sx in (1, -1):
        a0, a1 = V(0.004 * sx, 0.1005, 1.7165), V(0.083 * sx, 0.046, 1.7415)
        m0 = V(0.045 * sx, 0.091, 1.729)
        bmx = bmesh.new()
        hh = V(0, 0, 0.0035)
        vs = [bmx.verts.new(q) for q in (a0 + hh, a0 - hh, m0 - hh, m0 + hh, a1 - hh * 0.4, a1 + hh * 0.4)]
        order = ((0, 1, 2, 3), (3, 2, 4, 5)) if sx > 0 else ((3, 2, 1, 0), (5, 4, 2, 3))
        for idx in order:
            f = bmx.faces.new([vs[i] for i in idx])
            f.material_index = MI["mint"]
        p.add(shade(bmx, flat=True), w="head")
    bmesh.ops.scale(p.bm, vec=(1.1, 1.1, 1.1), space=Matrix.Translation(-J_NECK), verts=p.bm.verts[:])
    return p


def build_arm(side):
    R = side == "R"
    sfx = "_" + side
    mir = not R
    def J(v):
        return v if R else mirror_pt(v)
    X = J_SHOULDER.x
    up = Part("arm_u" + sfx, J(J_SHOULDER), "torso")
    t = Tube([
        (1.165, 0.030, 0.032, 0.032, X),
        (1.185, 0.040, 0.043, 0.043, X),
        (1.28, 0.045, 0.049, 0.049, X),
        (1.38, 0.051, 0.055, 0.055, X),
        (1.44, 0.060, 0.062, 0.062, X - 0.002),
        (1.485, 0.052, 0.054, 0.054, X - 0.008),
        (1.512, 0.034, 0.036, 0.036, X - 0.016),
        (1.524, 0.012, 0.012, 0.012, X - 0.02),
    ])
    up.add(shade(t.mesh(10, 2, "navy", extra=[(1.165, 1.24, 0.016), (1.43, 1.52, 0.02)])), mir)
    up.add(shade(t.ribbon([(0.0, lerp(1.45, 1.21, k / 8)) for k in range(9)], 0.02, 0.009, "violet"), angle=50), mir)
    up.add(shade(t.ribbon([(2 * pi * k / 12, 1.215) for k in range(13)], 0.014, 0.008, "cyan"), angle=50), mir)

    lo = Part("arm_l" + sfx, J(J_ELBOW), "arm_u" + sfx)
    f = Tube([
        (0.925, 0.027, 0.030, 0.030, X),
        (0.945, 0.030, 0.033, 0.033, X),
        (1.00, 0.036, 0.039, 0.039, X),
        (1.10, 0.044, 0.047, 0.047, X),
        (1.19, 0.041, 0.043, 0.043, X),
        (1.213, 0.02, 0.02, 0.02, X),
    ])
    cuff = Tube([
        (0.955, 0.036, 0.039, 0.039, X),
        (0.975, 0.043, 0.046, 0.046, X),
        (1.05, 0.054, 0.057, 0.057, X),
        (1.10, 0.062, 0.064, 0.064, X),
        (1.112, 0.050, 0.052, 0.052, X),
    ])
    if R:
        # the casting arm is frosted over: ice creeping up the sleeve, crystals, snow
        def mf(z, a):
            k = int(a / (2 * pi) * 10)
            return "ice" if z < 1.04 + (0.035 if k % 2 else 0.0) else "navy"
        lo.add(shade(f.mesh(10, 3, matfn=mf, extra=[(1.13, 1.213, 0.016)])))
        lo.add(shade(cuff.mesh(10, 1, matfn=lambda z, a: "mint" if z < 1.0 else "ice")))
        for ang, z, L, r in ((0, 1.07, 0.11, 0.026), (-70, 1.03, 0.085, 0.022), (60, 1.04, 0.075, 0.02), (180, 1.08, 0.06, 0.018), (-140, 1.02, 0.05, 0.016)):
            a = radians(ang)
            b = cuff.point(a, z) - V(cos(a), sin(a), 0) * 0.012
            lo.add(crystal(b, b + V(cos(a) * 0.75, sin(a) * 0.75, 0.75) * L, r, 5, twist=ang), w="rigid")
        for k in range(7):
            a = 2 * pi * (k + 0.5) / 7
            b = cuff.point(a, 1.105)
            lo.add(tuft(b - V(cos(a), sin(a), 0) * 0.015, V(cos(a), sin(a), 0.5), 0.05, 0.026, bend=V(0, 0, -0.3)), w="rigid")
    else:
        lo.add(shade(f.mesh(10, 2, "navy", extra=[(1.13, 1.213, 0.016)])), mir)
        lo.add(shade(cuff.mesh(10, 1, "violet")), mir)
        lo.add(shade(cuff.ribbon([(2 * pi * k / 12, 1.094) for k in range(13)], 0.016, 0.008, "cyan"), angle=50), mir)
        b = cuff.point(0, 1.09)
        lo.add(crystal(b - V(0.01, 0, 0), b + V(0.03, 0, 0.085), 0.024, 4, mats=("cyan", "ice")), mir, w="rigid")

    hand = Part("hand" + sfx, J(J_WRIST), "arm_l" + sfx)
    glove = "mint" if R else "navy_deep"
    tipm = "ice" if R else "violet"
    palm = Tube([
        (0.846, 0.012, 0.030, 0.030, X),
        (0.856, 0.015, 0.038, 0.038, X),
        (0.90, 0.018, 0.040, 0.040, X),
        (0.935, 0.024, 0.030, 0.030, X),
        (0.95, 0.022, 0.026, 0.026, X),
    ])
    hand.add(shade(palm.mesh(10, 2, glove), angle=60), mir)
    curl = radians(12 if R else 50)
    spread = radians(9 if R else 2)
    for k, (yy, L) in enumerate(((0.028, 0.068), (0.0095, 0.076), (-0.009, 0.070), (-0.0275, 0.056))):
        sp = spread * (1.5 - k)
        d1 = V(-sin(curl * 0.5), sin(sp), -1).normalized()
        d2 = V(-sin(curl * 1.6), sin(sp), -cos(curl * 1.6)).normalized()
        p0 = V(X, yy, 0.856)
        p1 = p0 + d1 * L * 0.5
        p2 = p1 + d2 * L * 0.5
        hand.add(capsule(p0, p1, 0.0105, 0.0098, 6, glove), mir)
        hand.add(capsule(p1, p2, 0.0098, 0.0075, 6, tipm), mir)
    t0 = V(X - 0.004, 0.034, 0.915)
    t1 = t0 + V(-0.012, 0.030, -0.034)
    t2 = t1 + V(-0.008, 0.008, -0.034)
    hand.add(capsule(t0, t1, 0.013, 0.011, 6, glove), mir)
    hand.add(capsule(t1, t2, 0.011, 0.0085, 6, tipm), mir)
    if R:
        # frost on the back of the casting hand
        for (dy, dz, L) in ((0.012, 0.905, 0.05), (-0.014, 0.89, 0.04)):
            b = V(X + 0.012, dy, dz)
            hand.add(crystal(b, b + V(0.03, 0, 0.03).normalized() * L, 0.014, 4, mats=("ice", "cyan")), w="hand")
    else:
        b = V(-(X + 0.014), 0.0, 0.90)
        hand.add(crystal(b + V(0.006, 0, 0), b + V(-0.014, 0, 0), 0.026, 4, mats=("violet", "violet_lt"), waist=0.5, base_scale=1.0, twist=pi / 4), w="hand")


def build_leg(side):
    R = side == "R"
    sfx = "_" + side
    mir = not R
    def J(v):
        return v if R else mirror_pt(v)
    X = J_HIP.x
    th = Part("leg_u" + sfx, J(J_HIP), "pelvis")
    t = Tube([
        (0.518, 0.040, 0.042, 0.042, X),
        (0.545, 0.050, 0.053, 0.052, X),
        (0.70, 0.062, 0.068, 0.066, X),
        (0.86, 0.073, 0.080, 0.080, X),
        (0.975, 0.074, 0.078, 0.082, X),
        (1.01, 0.03, 0.03, 0.03, X),
    ])
    th.add(shade(t.mesh(12, 2, "navy_deep", extra=[(0.50, 0.62, 0.018), (0.90, 1.0, 0.03)])), mir)
    # thigh plate, front-outer, with a V-pointed lower edge
    th.add(shade(t.patch(lambda u, v: radians(lerp(-25, 125, u)),
                         lambda u, v: lerp(0.90 - 0.03 * abs(2 * u - 1), 0.66 - 0.07 * (1 - abs(2 * u - 1)) ** 1.3, v),
                         8, 5, lift=0.009, mat="navy_lite"), angle=50), mir)
    th.add(shade(t.ribbon([(radians(lerp(-25, 125, k / 12)), 0.66 - 0.07 * (1 - abs(2 * k / 12 - 1)) ** 1.3) for k in range(13)],
                          0.014, 0.014, "cyan"), angle=50), mir)

    th.add(shade(t.ribbon([(radians(262), lerp(0.88, 0.56, k / 8)) for k in range(9)], 0.022, 0.009, "cyan"), angle=50), mir)

    sh = Part("leg_l" + sfx, J(J_KNEE), "leg_u" + sfx)
    s = Tube([
        (0.11, 0.034, 0.038, 0.038, X),
        (0.16, 0.034, 0.036, 0.038, X),
        (0.30, 0.040, 0.041, 0.047, X),
        (0.44, 0.050, 0.049, 0.062, X),
        (0.545, 0.050, 0.051, 0.051, X),
        (0.572, 0.025, 0.025, 0.025, X),
    ])
    sh.add(shade(s.mesh(12, 2, "navy_deep", extra=[(0.47, 0.572, 0.018)])), mir)
    # greave: a ridged shell over the shin rising into a pointed knee guard
    def ztop(u):
        return 0.50 + 0.105 * (1 - abs(2 * u - 1)) ** 1.6
    sh.add(shade(s.patch(lambda u, v: radians(lerp(5, 175, u)),
                         lambda u, v: lerp(ztop(u), 0.165 + 0.03 * abs(2 * u - 1), v),
                         10, 7, lift=0.009, mat="cyan",
                         liftfn=lambda u, v: 0.016 * (1 - abs(2 * u - 1)) ** 2 + (0.02 * (1 - abs(2 * u - 1)) ** 2 * max(0.0, 1 - v * 4)),
                         matfn=lambda u, v: "ice" if (v < 0.16 or abs(u - 0.5) < 0.101) else "cyan"), angle=28), mir, w="leg_l")
    sh.add(shade(s.ribbon([(2 * pi * k / 12, 0.175) for k in range(13)], 0.02, 0.01, "violet"), angle=50), mir)
    # racing stripe down the back of the calf: the chase camera mostly sees her from behind
    sh.add(shade(s.ribbon([(radians(270), lerp(0.52, 0.19, k / 8)) for k in range(9)], 0.022, 0.009, "cyan"), angle=50), mir)

    ft = Part("foot" + sfx, J(J_ANKLE), "leg_l" + sfx)
    st = [(-0.078, 0.018, 0.090, 0.022), (-0.052, 0.036, 0.105, 0.047), (0.0, 0.041, 0.108, 0.050),
          (0.06, 0.040, 0.092, 0.034), (0.12, 0.034, 0.080, 0.022), (0.17, 0.02, 0.070, 0.012)]
    rings = []
    for (y, w, zc, h) in st:
        ring = []
        for i in range(10):
            a = 2 * pi * i / 10
            c, sn = cos(a), sin(a)
            e = 2.0 / 2.8
            ring.append(V(X + w * sgn(c) * abs(c) ** e, y, zc + h * sgn(sn) * abs(sn) ** e))
        rings.append(ring)
    boot = loft(rings, matfn=lambda r, i: "navy" if r < 3 else "navy_lite", tip1=V(X, 0.205, 0.064))
    ft.add(shade(boot, angle=50), mir, w="foot")
    cuffb = Tube([(0.125, 0.040, 0.044, 0.044, X), (0.15, 0.046, 0.05, 0.05, X), (0.185, 0.05, 0.054, 0.054, X), (0.195, 0.04, 0.042, 0.042, X)])
    ft.add(shade(cuffb.mesh(10, 1, "violet")), mir)

    bl = Part("blade" + sfx, J(J_BLADE), "foot" + sfx)
    prof = [(-0.135, 0.034), (-0.125, 0.004), (-0.10, 0.0), (0.20, 0.0), (0.255, 0.012), (0.30, 0.045), (0.315, 0.08),
            (0.262, 0.05), (0.21, 0.040), (0.13, 0.044), (0.11, 0.062), (0.07, 0.062), (0.05, 0.044),
            (-0.02, 0.044), (-0.04, 0.062), (-0.075, 0.062), (-0.095, 0.044)]
    bm = bmesh.new()
    def tk(z):
        return 0.0025 if z < 0.01 else 0.008
    a_ = [bm.verts.new(V(X + tk(z), y, z)) for (y, z) in prof]
    b_ = [bm.verts.new(V(X - tk(z), y, z)) for (y, z) in prof]
    n = len(prof)
    fa = bm.faces.new(a_)
    fb = bm.faces.new(list(reversed(b_)))
    fa.material_index = fb.material_index = MI["mint"]
    for i in range(n):
        j = (i + 1) % n
        f = bm.faces.new((a_[i], b_[i], b_[j], a_[j]))
        f.material_index = MI["ice"]
    bmesh.ops.triangulate(bm, faces=[fa, fb])
    close_shell(bm)
    bl.add(shade(bm, flat=True), mir, w="blade")


def _hem_back(u):
    if u < 0.62:
        return 0.50 - 0.19 * smooth(u / 0.62)
    return 0.31 + 0.10 * smooth((u - 0.62) / 0.38)


def _hem_front(u):
    return 0.50 + 0.17 * u ** 1.4


TAIL_SPECS = {
    "B": (lambda u, z: radians(lerp(360, 275.5, u)), _hem_back),
    "F": (lambda u, z: radians(lerp(0, lerp(50, 70, smooth((z - 0.5) / 0.6)), u)), _hem_front),
}


def tail_joint(name, k):
    afn = TAIL_SPECS[name[0]][0]
    z = TAIL_Z[name[0]][k]
    P = SKIRT.point(afn(0.5, z), z)
    return mirror_pt(P) if name[1] == "L" else P


def build_tails():
    """Four coat panels, each ONE continuous sheet from the belt to the hem (no seam half way
    down any more), dense enough in rows to curve smoothly along its four-bone chain."""
    NC = 7
    NR = 15
    TH = 0.007
    for key in ("B", "F"):
        afn, hem = TAIL_SPECS[key]
        for side in ("R", "L"):
            name = key + side
            part = Part("tail_" + name)
            top, bot = [], []
            for r in range(NR + 1):
                v = r / NR
                rt, rb = [], []
                for c in range(NC + 1):
                    u = c / NC
                    z = lerp(1.10, hem(u), v)
                    a = afn(u, z)
                    P, N = SKIRT.point(a, z), SKIRT.normal(a, z)
                    # a little flare and curl outward toward the hem
                    fl = 0.012 * max(0.0, (TAIL_SPLIT_Z - z) / 0.4) ** 2 if key == "B" else 0.0
                    rt.append(P + N * (TH + fl))
                    rb.append(P + N * (-TH + fl))
                top.append(rt)
                bot.append(rb)

            def mf(r, c, key=key):
                if r == NR - 1:
                    return "cyan"
                if key == "B" and r >= NR - 5 - (c % 2):
                    return "snow"
                return "navy"
            part.add(shade(slab(top, bot, mf, "violet", "cyan"), angle=55), side == "L", w="chain:" + name)


# ------------------------------------------------------------------ skeleton
BONES = []


def bone(name, head, tail, parent):
    BONES.append((name, Vector(head), Vector(tail), parent))


def define_bones():
    bone("pelvis", J_PELVIS, J_TORSO, None)
    bone("spine", J_TORSO, J_CHEST, "pelvis")
    bone("chest", J_CHEST, J_NECK, "spine")
    bone("head", J_NECK, J_NECK + V(0, 0, 0.22), "chest")
    for side in ("R", "L"):
        m = (lambda v: Vector(v)) if side == "R" else mirror_pt
        sfx = "_" + side
        bone("arm_u" + sfx, m(J_SHOULDER), m(J_ELBOW), "chest")
        bone("arm_l" + sfx, m(J_ELBOW), m(J_WRIST), "arm_u" + sfx)
        bone("hand" + sfx, m(J_WRIST), m(J_WRIST + V(0, 0, -0.09)), "arm_l" + sfx)
        bone("leg_u" + sfx, m(J_HIP), m(J_KNEE), "pelvis")
        bone("leg_l" + sfx, m(J_KNEE), m(J_ANKLE), "leg_u" + sfx)
        bone("foot" + sfx, m(J_ANKLE), m(J_ANKLE + V(0, 0.12, -0.05)), "leg_l" + sfx)
        # points straight forward with no roll so its rest axes are the model axes: the
        # game scales this bone along them to shorten the blade when she is not skating
        bone("blade" + sfx, m(J_BLADE), m(J_BLADE + V(0, 0.12, 0)), "foot" + sfx)
    for name in TAIL_NAMES:
        for k in range(TAIL_LINKS):
            h = tail_joint(name, k)
            if k + 1 < TAIL_LINKS:
                t = tail_joint(name, k + 1)
            else:
                t = h + (h - tail_joint(name, k - 1)).normalized() * 0.16
            bone("tail_%s_%d" % (name, k), h, t, "pelvis" if k == 0 else "tail_%s_%d" % (name, k - 1))


define_bones()
BONE_NAMES = set(b[0] for b in BONES)
ARM = None
BODY = None


# ------------------------------------------------------------------ assemble
def assemble():
    global ARM, BODY
    bpy.ops.wm.read_factory_settings(use_empty=True)
    mats = make_materials()
    build_pelvis()
    build_torso()
    build_head()
    for s in ("R", "L"):
        build_arm(s)
        build_leg(s)
    build_tails()

    arm_data = bpy.data.armatures.new("IceRig")
    ARM = bpy.data.objects.new("IceRig", arm_data)
    bpy.context.scene.collection.objects.link(ARM)
    bpy.context.view_layer.objects.active = ARM
    ARM.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    eb = {}
    for name, h, t, parent in BONES:
        b = arm_data.edit_bones.new(name)
        b.head, b.tail = h, t
        b.roll = 0.0
        if parent:
            b.parent = eb[parent]
            b.use_connect = False
        eb[name] = b
    bpy.ops.object.mode_set(mode="OBJECT")
    ARM.select_set(False)

    obs = [p.build(mats) for p in PARTS.values()]
    for ob in obs:
        ob.select_set(True)
    bpy.context.view_layer.objects.active = obs[0]
    bpy.ops.object.join()
    BODY = bpy.context.view_layer.objects.active
    BODY.name = "IceBody"
    BODY.data.name = "IceBody"
    me = BODY.data
    md = BODY.modifiers.new("Armature", "ARMATURE")
    md.object = ARM
    BODY.parent = ARM
    unw = sum(1 for v in me.vertices if len(v.groups) == 0)
    over = sum(1 for v in me.vertices if len(v.groups) > 4)
    tris = sum(len(f.vertices) - 2 for f in me.polygons)
    print("ICE BUILD: %d verts, %d tris, %d bones, %d unweighted, %d over 4 influences, %d materials"
          % (len(me.vertices), tris, len(BONES), unw, over, len(me.materials)))
    assert unw == 0 and over == 0
    bpy.context.view_layer.update()
    return tris


def export():
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=os.path.abspath(OUT), export_format="GLB", use_selection=False,
                              export_apply=False, export_skins=True, export_def_bones=False,
                              export_animations=False, export_yup=True, export_materials="EXPORT",
                              export_influence_nb=4, export_all_influences=False)
    print("EXPORTED", os.path.relpath(os.path.abspath(OUT), os.path.join(HERE, "..")))


# ------------------------------------------------------------------ preview renders
def apply_pose(pose):
    """Rough test poses so the skinning at the joints and the coat can be judged in Blender.
    Rotations are in degrees about the model axes through the bone's joint, relative to the
    parent (the same convention the game script uses). +x = swing the limb back."""
    drop = 0.0
    R = {}
    if pose == "skate":
        drop = -0.22
        R = {"pelvis": (-30, 0, 0), "spine": (-14, 0, 0), "chest": (-14, 0, 0), "head": (45, 0, 0),
             "leg_u_R": (-62, 0, 0), "leg_l_R": (78, 0, 0), "foot_R": (14, 0, 0),
             "leg_u_L": (10, -42, 0), "leg_l_L": (28, 0, 0), "foot_L": (-6, 0, 0),
             "arm_u_R": (-95, 0, 0), "arm_l_R": (-20, 0, 0), "arm_u_L": (55, 20, 0), "arm_l_L": (-10, -95, 0),
             "tail_FR_0": (-35, 0, 0), "tail_FR_1": (-25, 0, 0), "tail_FL_0": (-5, 0, 0)}
        for n in ("BR", "BL"):
            R.update({"tail_%s_0" % n: (30, 0, 0), "tail_%s_1" % n: (18, 0, 0), "tail_%s_2" % n: (12, 0, 0), "tail_%s_3" % n: (8, 0, 0)})
    elif pose == "run":
        R = {"spine": (-6, 0, 0), "chest": (-6, 0, 0), "leg_u_R": (-45, 0, 0), "leg_l_R": (60, 0, 0),
             "leg_u_L": (25, 0, 0), "leg_l_L": (35, 0, 0), "arm_u_R": (35, 0, 0), "arm_l_R": (-70, 0, 0),
             "arm_u_L": (-30, 0, 0), "arm_l_L": (-70, 0, 0), "tail_FR_0": (-30, 0, 0), "tail_FR_1": (-15, 0, 0)}
        for n in ("BR", "BL"):
            R.update({"tail_%s_0" % n: (20, 0, 0), "tail_%s_1" % n: (14, 0, 0), "tail_%s_2" % n: (10, 0, 0), "tail_%s_3" % n: (6, 0, 0)})
    elif pose == "bend":     # every hinge at a right angle: the worst case for the weights
        R = {"spine": (-25, 0, 0), "chest": (-25, 0, 0), "head": (30, 30, 0),
             "leg_u_R": (-90, 0, 0), "leg_l_R": (110, 0, 0), "leg_u_L": (30, 0, 0), "leg_l_L": (60, 0, 0),
             "arm_u_R": (-90, 0, 0), "arm_l_R": (-100, 0, 0), "hand_R": (-40, 0, 0),
             "arm_u_L": (0, 0, -80), "arm_l_L": (-90, 0, 0), "tail_FR_0": (-70, 0, 0), "tail_FR_1": (-20, 0, 0)}
    from mathutils import Euler
    N = {}
    for name, head, tail, parent in BONES:
        e = R.get(name, (0, 0, 0))
        L = Euler((radians(e[0]), radians(e[1]), radians(e[2])), "XYZ").to_matrix()
        if parent is None:
            N[name] = (L, head + V(0, 0, drop))
        else:
            pb_, po = N[parent]
            ph = next(b[1] for b in BONES if b[0] == parent)
            N[name] = (pb_ @ L, po + pb_ @ (head - ph))
        M = Matrix.Translation(N[name][1]) @ N[name][0].to_4x4() @ Matrix.Translation(-head)
        ARM.pose.bones[name].matrix = M @ ARM.data.bones[name].matrix_local
        bpy.context.view_layer.update()


def render(outdir, tag):
    os.makedirs(outdir, exist_ok=True)
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_WORKBENCH"
    sh = sc.display.shading
    sh.light = "STUDIO"
    sh.color_type = "MATERIAL"
    for k, v in (("show_object_outline", True), ("show_cavity", True), ("show_shadows", False), ("show_specular_highlight", False)):
        if hasattr(sh, k):
            setattr(sh, k, v)
    try:
        sh.object_outline_color = (0.02, 0.02, 0.06)
        sh.cavity_type = "BOTH"
        sh.cavity_ridge_factor = 0.6
        sh.cavity_valley_factor = 1.6
        sh.curvature_ridge_factor = 1.0
        sh.curvature_valley_factor = 2.0
    except Exception as e:
        print("shading opt:", e)
    try:
        sc.display.render_aa = "8"
    except Exception:
        pass
    world = bpy.data.worlds.new("w")
    sc.world = world
    try:
        world.color = (0.55, 0.62, 0.68)
    except Exception:
        pass
    try:
        sc.view_settings.view_transform = "Standard"
    except Exception:
        pass
    W, H = 330, 760
    sc.render.resolution_x, sc.render.resolution_y = W, H
    sc.render.film_transparent = False
    s = sc.render.image_settings
    try:
        s.media_type = "IMAGE"
    except Exception:
        pass
    s.file_format = "PNG"
    cam_data = bpy.data.cameras.new("cam")
    cam_data.lens = 95
    cam = bpy.data.objects.new("cam", cam_data)
    sc.collection.objects.link(cam)
    sc.camera = cam
    target = V(0, 0, 0.93)
    views = [("front", 90), ("threeq", 50), ("side", 0), ("back34", -55), ("back", -90)]
    files = []
    for name, ang in views:
        a = radians(ang)
        pos = target + V(cos(a) * 5.4, sin(a) * 5.4, 0.25)
        cam.location = pos
        d = target - pos
        cam.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
        fp = os.path.join(outdir, "%s_%s.png" % (tag, name))
        sc.render.filepath = fp
        bpy.ops.render.render(write_still=True)
        files.append(fp)
    # contact sheet
    try:
        import numpy as np
        tiles = []
        for fp in files:
            img = bpy.data.images.load(fp)
            w, h = img.size
            arr = np.empty(w * h * 4, dtype=np.float32)
            img.pixels.foreach_get(arr)
            tiles.append(arr.reshape(h, w, 4))
        sheet = np.concatenate(tiles, axis=1)
        out = bpy.data.images.new("sheet", sheet.shape[1], sheet.shape[0])
        out.pixels.foreach_set(sheet.ravel())
        out.filepath_raw = os.path.join(outdir, "%s_sheet.png" % tag)
        out.file_format = "PNG"
        out.save()
        print("SHEET", out.filepath_raw)
    except Exception as e:
        print("sheet failed:", e)


assemble()
if not NOEXPORT:
    export()
if RENDER_DIR:
    if POSE:
        apply_pose(POSE)
    render(RENDER_DIR, POSE if POSE else "rest")

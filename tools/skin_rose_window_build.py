# Builds the parts of Ilse's legendary skin "Rose Window" -> assets/skins/rose_window/rose_window.glb
#
#   blender.exe --background --python tools/skin_rose_window_build.py -- [preview_dir] [--noexport]
#
# The cathedral lake froze over and kept the windows. A coat of leaded panes over midnight velvet, a
# faceted mask that is half clear glass and half coloured, a crown of little arches for a collar, stone
# pinnacles on one shoulder and grown glass on the casting one, and a whole rose window floating
# behind the head. The window is three loose pieces (frame, wheel, heart: the stone and the lead);
# its glass is made by scripts/skins/ice/rose_window/rig.gd, because the panes light up, fly apart and
# come back. PETAL / ROUND / FOIL below are the same numbers as in glass.gd: change both.
# Keeps of Ilse: the tall needle, blades, the frosted leading hand, the long split tails.
import os, sys, random
from math import sin, cos, pi, radians, sqrt, exp, atan2
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy, bmesh
import skin_lib as S
import hero_sides
import hero_lib as H
from hero_lib import V, vk, smooth, lerp, Loft, Clay, Surf, Part, Rig, sheet, tube, gem, stud, plate

PAL = {
    "lead": "#2b2d47",          # the cames between the panes
    "cloth": "#18205a",         # midnight velvet
    "silver": "#cfd8ea",        # tracery: pale stone, tin
    "cobalt": "#2c63ee",
    "violet": "#8250ea",
    "cyan": "#4ccaf6",
    "rose": "#f4508c",
    "gold": "#f0bd4e",
    "pale": "#eaf3ff",          # clear glass
    "hot": "#c6f8ff",           # lit from behind
    "hollow": "#0a0c24",
    "frost": "#a6eaf7",         # the casting hand
}
HEAD_SCALE, HAND_SCALE = 1.24, 1.32      # as on the hero: the eyes and the hands must sit where hers do

HALO = V(0, -0.262, 1.715)                # centre of the window
R_RIM = 0.372


# ------------------------------------------------------------------ leaded glass
def normal_of(fn, u, v, centre):
    e = 0.004
    du = fn(u + e, v) - fn(u - e, v)
    dv = fn(u, min(v + e, 1.0)) - fn(u, max(v - e, 0.0))
    n = du.cross(dv)
    if n.length < 1e-10:
        n = fn(u, v) - centre
    n.normalize()
    return n if n.dot(fn(u, v) - centre) >= 0 else -n


def pane(part, ring, nrm, mat, inset=0.006, h=0.005, bevel=0.005, base=0.001, mid=None):
    """One pane standing a little proud of the lead: ring = its corners in space."""
    c = sum(ring, V(0, 0, 0)) / len(ring)
    nc = sum(nrm, V(0, 0, 0))
    nc.normalize()
    n = len(ring)
    bm = bmesh.new()

    def inner(i, d):       # the corner moved in by d, measured across the edges that meet there
        a, b, p = ring[i - 1], ring[(i + 1) % n], ring[i]
        m0, m1 = nc.cross((p - a).normalized()), nc.cross((b - p).normalized())
        if m0.dot(c - p) < 0:
            m0 = -m0
        if m1.dot(c - p) < 0:
            m1 = -m1
        m = m0 + m1
        if m.length < 1e-6:
            m = m0.copy()
        m.normalize()
        return p + m * min(d / max(m.dot(m0), 0.45), (c - p).length * 0.8)
    lo = [bm.verts.new(inner(i, inset) + nrm[i] * base) for i in range(n)]
    hi = [bm.verts.new(inner(i, inset + bevel) + nrm[i] * h) for i in range(n)]
    cv = bm.verts.new((mid if mid is not None else c) + nc * (h + 0.0015))
    m = H.mi(mat)
    for i in range(n):
        k = (i + 1) % n
        for vs in ((lo[i], lo[k], hi[k], hi[i]), (hi[i], hi[k], cv)):
            f = bm.faces.new(vs)
            f.material_index = m
            f.normal_update()
            if f.normal.dot(nc) < 0:
                f.normal_flip()
    part.merge(bm, recalc=False)


def glaze(part, fn, polys, pick, centre, step=0.045, **kw):
    """Panes laid on a sheet fn(u, v): polys = [[(u, v), ...] or ([(u, v), ...], tag), ...],
    pick(u, v, index, tag) -> material. Long edges get extra corners, so a pane follows the cloth."""
    for i, q in enumerate(polys):
        tag = ""
        if isinstance(q, tuple):
            q, tag = q
        cu = sum(p[0] for p in q) / len(q)
        cv = sum(p[1] for p in q) / len(q)
        mat = pick(cu, cv, i, tag)
        if mat is None:
            continue
        r = []
        for k, a in enumerate(q):
            b = q[(k + 1) % len(q)]
            n = max(1, int((fn(*a) - fn(*b)).length / step + 0.5))
            r += [(lerp(a[0], b[0], t / n), lerp(a[1], b[1], t / n)) for t in range(n)]
        nr = [normal_of(fn, u, min(max(v, 0.002), 0.998), centre) for u, v in r]
        pane(part, [fn(u, v) for u, v in r], nr, mat, mid=fn(cu, cv), **kw)


def lights(a, b, t0, t1, kind):
    """One field of a window, a..b across and t0..t1 down: R plain, X a lozenge in four corners,
    A a pointed light with its two spandrels, V the same upside down, S cut on a slant."""
    m, h = (a + b) / 2, t1 - t0
    tm = (t0 + t1) / 2
    if kind == "X":
        return [([(m, t0), (b, tm), (m, t1), (a, tm)], "gem"), ([(a, t0), (m, t0), (a, tm)], "corner"), ([(m, t0), (b, t0), (b, tm)], "corner"),
                ([(a, tm), (m, t1), (a, t1)], "corner"), ([(b, tm), (b, t1), (m, t1)], "corner")]
    if kind in "AV":
        k = min(0.46 * h, 1.0)
        w = (b - a) / 2
        arc = [(m + w * s * (1 - q ** 1.8), t0 + k * (1 - q)) for s, qs in ((-1, (0, .35, .7, 1)), (1, (.7, .35, 0))) for q in qs]
        left = [(a, t0), (m, t0)] + [(m - w * (1 - q ** 1.8), t0 + k * (1 - q)) for q in (.7, .35, 0)]
        right = [(m, t0), (b, t0)] + [(m + w * (1 - q ** 1.8), t0 + k * (1 - q)) for q in (0, .35, .7)]
        out = [(arc + [(b, t1), (a, t1)], "light"), (left, "corner"), (right, "corner")]
        if kind == "V":
            out = [([(u, t0 + t1 - v) for u, v in q][::-1], tag) for q, tag in out]
        return out
    if kind == "S":
        return [([(a, t0), (b, t0), (b, t0 + h * 0.38), (a, t0 + h * 0.72)], "field"), ([(b, t0 + h * 0.38), (b, t1), (a, t1), (a, t0 + h * 0.72)], "field")]
    return [([(a, t0), (b, t0), (b, t1), (a, t1)], "field")]


def arrows(cols, rows, point=0.35, v0=0.0, v1=1.0, grow=1.0):
    """Cells that point down the cloth, every second column half a step lower. cols = edges in u."""
    out = []
    for c in range(len(cols) - 1):
        a, b = cols[c], cols[c + 1]
        m = (a + b) / 2
        ts = [(k + (0.5 if c % 2 else 0.0)) / rows for k in range(-1, rows + 1)]
        ts = [v0 + (v1 - v0) * (max(t, 0.0) ** grow if t > 0 else t / 1.0) for t in ts]
        p = point * (v1 - v0) / rows
        for t0, t1 in zip(ts, ts[1:]):
            q = [(a, t0), (m, t0 + p), (b, t0), (b, t1), (m, t1 + p), (a, t1)]
            q = [(u, min(max(v, v0), v1)) for u, v in q]
            if max(v for _, v in q) - min(v for _, v in q) < 0.02 * (v1 - v0):
                continue
            # drop points that fell together
            r = [q[0]]
            for s in q[1:]:
                if abs(s[0] - r[-1][0]) + abs(s[1] - r[-1][1]) > 1e-4:
                    r.append(s)
            if max(v for _, v in r) - min(v for _, v in r) > 0.25 * (v1 - v0) / rows:
                out.append(r)
    return out


def h1(i, j=0):
    return (sin(i * 12.9898 + j * 78.233) * 43758.5453) % 1.0


def lancet(w, z0, z1, tip=1.25, n=6):
    """Pointed arch standing on z0, half width w, from the lower left round the top to the lower right."""
    sp = z1 - w * tip
    pts = [(-w, z0), (-w, sp)]
    for k in range(1, n + 1):
        t = k / n
        pts.append((-w * (1 - t ** 1.8), sp + (z1 - sp) * t))
    return pts + [(-x, z) for x, z in reversed(pts[:-1])]


def bar(part, pts, r, mat, flat=1.0, sides=6, ref=None):
    tube(part, pts, [r] * len(pts), mat, sides=sides, steps=1, flat=flat, ref=ref)


def spire(part, base, tip, r, mats, crockets=3):
    """A gothic pinnacle: four-sided shaft, collar, steep spire with little leaves and a ball on top."""
    d = tip - base
    P = lambda t: base + d * t
    S.lathe(part, [(0, r * 0.9), (0.28, r * 0.9), (0.30, r * 1.25), (0.35, r * 1.25), (0.37, r * 0.92), (0.96, r * 0.10)], mats[0], base, tip, sides=6)
    ax = d.normalized()
    e1 = ax.orthogonal().normalized()
    e2 = ax.cross(e1)
    for k in range(crockets):
        t = 0.46 + 0.16 * k
        for q in range(4):
            a = q * pi / 2 + pi / 4
            o = e1 * cos(a) + e2 * sin(a)
            gem(part, P(t) + o * r * (1.05 - 0.85 * (t - 0.37) / 0.6), r * 0.34, r * 0.42, r * 0.5, mats[0], fwd=o + ax * 0.5)
    gem(part, P(0.985), r * 0.5, r * 0.5, r * 0.8, mats[1], fwd=V(0, 1, 0))


def shard(part, base, tip, r, mat, n=5, waist=0.35, rot=0.0):
    d = tip - base
    ax = d.normalized()
    ref = V(0, 1, 0) if abs(ax.y) < 0.9 else V(1, 0, 0)
    e1 = ref.cross(ax).normalized()
    e2 = ax.cross(e1).normalized()
    bm = bmesh.new()
    b0, t0 = bm.verts.new(base), bm.verts.new(tip)
    ring = [bm.verts.new(base + d * waist + (e1 * cos(rot + i * 2 * pi / n) + e2 * sin(rot + i * 2 * pi / n)) * r) for i in range(n)]
    for i in range(n):
        k = (i + 1) % n
        bm.faces.new((b0, ring[k], ring[i])).material_index = H.mi(mat)
        bm.faces.new((ring[i], ring[k], t0)).material_index = H.mi(mat)
    part.merge(bm)


def w_torso():
    return H.w_z([("pelvis", 0), ("spine", 1.09), ("chest", 1.30)], soft=[0, 0.06, 0.07])


# ------------------------------------------------------------------ the window's drawing (see glass.gd)
def polar(r, a, y=0.0):
    return HALO + V(r * sin(a), y, r * cos(a))


def petal(r0, r1, half, n=6, pad=0.0):
    """Outline of a petal round angle 0 as (radius, angle): straight sides, pointed outer end."""
    sp = r0 + (r1 - r0) * 0.52
    pts = [(r0, -half), (sp, -half)]
    for k in range(1, n + 1):
        t = k / n
        pts.append((sp + (r1 - sp) * t, -half * (1 - t ** 1.8)))
    return pts + [(r, -a) for r, a in reversed(pts[:-1])]


PETAL = (0.196, 0.340, radians(13.2))      # twelve
ROUND = (0.326, 0.0200)                    # twelve roundels between their points
FOIL = (0.060, 0.166, radians(26.5))       # six in the heart


def whole(_group):
    """Everything but the arms goes into ONE mesh. This skin uses nearly all its materials on every part, so a mesh
    per hero group was 80 surfaces per wearer, drawn again for every shadow map; this way it is half of that.
    (The arms stay apart: scripts/view/arms.gd shows them alone in first person.)"""
    H.group("torso")


def build():
    J = S.begin("ice", PAL, "rw_")
    HEAD = J["head"]
    SHX, SH_Z, EL_Z, WR_Z = J["arm_u_R"].x, J["arm_u_R"].z, J["arm_l_R"].z, J["hand_R"].z
    HIPX, KNEE_Z = J["leg_u_R"].x, J["leg_l_R"].z
    GLASS = ("cobalt", "violet", "cobalt", "cyan", "cobalt", "violet")

    # ======================================================== TORSO
    whole("torso")
    body = Clay(voxel=0.011, smooth_iters=6, tris=2600)
    body.loft([vk(0.86, 0.03, 0.03), vk(0.90, 0.120, 0.090, 0.106), vk(0.96, 0.143, 0.100, 0.120),
               vk(1.03, 0.122, 0.088, 0.098), vk(1.10, 0.092, 0.074, 0.072), vk(1.18, 0.106, 0.084, 0.080),
               vk(1.30, 0.140, 0.112, 0.096, y=0.004), vk(1.38, 0.160, 0.120, 0.104, y=0.006),
               vk(1.445, 0.156, 0.102, 0.098, y=0.004), vk(1.49, 0.106, 0.080, 0.086), vk(1.53, 0.050, 0.048, 0.052),
               vk(1.60, 0.044, 0.044, 0.046), vk(1.63, 0.03, 0.03)], "cloth", sides=20, steps=4)
    for sx in (1, -1):
        body.ball(V(sx * 0.172, 0.0, 1.450), 0.058, "cloth", squash=(1.0, 0.95, 0.9))
    torso_p = Part("torso", w_torso(), line=0.55)
    body.into(torso_p)
    TS = Surf(body)

    # the glazed bodice: lead under, panes on top, pointing down to the waist
    def bod_fn(u, v):
        a = pi / 2 + 2 * pi * u
        front = max(0.0, sin(a))
        z = lerp(1.462 - 0.05 * front ** 6, 1.085 - 0.050 * front ** 10 - 0.03 * max(0.0, -sin(a)) ** 10, v)
        return TS.hit(a, z, 0.014)
    CT = V(0, 0, 1.25)
    bod = Part("bodice", w_torso(), line=0.6)
    sheet(bod, bod_fn, 48, 10, "lead", "cloth", "silver", 0.012, CT, closed_u=True)
    gl = Part("bodice_glass", w_torso(), line=0.0, sharp=12.0)
    nc = 12
    cols = [(k - 0.5) / nc for k in range(nc + 1)]

    def pick_b(u, v, i, tag):
        c = int(u * nc + 0.5) % nc
        d = min(c, nc - c)                    # columns from the middle of the front
        q = h1(c, int(v * 7))
        if tag == "corner":
            return "violet" if d > 1 else "cobalt"
        if tag == "gem":
            return "cyan"
        if d == 0:
            return "pale" if v < 0.55 else "cyan"
        if d == 1:
            return "cyan" if q > 0.45 else "cobalt"
        if d >= 5:
            return "violet" if q > 0.45 else "cobalt"
        return "cobalt" if q > 0.34 else "violet"
    pol = []
    for c in range(nc):
        d = min(c, nc - c)
        rows_ = {0: [(0.02, 0.60, "V"), (0.60, 0.97, "V")], 1: [(0.02, 0.34, "R"), (0.34, 0.97, "V")]}.get(
            d, [(0.02, 0.26, "R"), (0.26, 0.55, "X"), (0.55, 0.97, "R")] if d % 2 else [(0.02, 0.40, "A"), (0.40, 0.70, "S"), (0.70, 0.97, "V")])
        for t0, t1, kd in rows_:
            pol += lights(cols[c], cols[c + 1], t0, t1, kd)
    glaze(gl, lambda u, v: bod_fn(u % 1.0, v), pol, pick_b, CT, inset=0.0050)
    # a small rose window for a brooch, over the heart of the front
    B0 = TS.hit(radians(90), 1.335, 0.032)
    br = Part("brooch", "chest", line=0.4, hard=0.0)
    S.torus(br, B0, 0.050, 0.0075, "silver", normal=V(0, 1, 0.10), sides=24, sec=6)
    S.lathe(br, [(0, 0.046), (1, 0.046)], "lead", B0 - V(0, 0.014, 0), B0 + V(0, 0.001, 0), sides=20)
    for k in range(8):
        a = 2 * pi * k / 8
        o = V(sin(a), 0, cos(a))
        gem(br, B0 + o * 0.0285 + V(0, 0.004, 0), 0.0095, 0.006, 0.0155, ("rose", "pale")[k % 2], fwd=V(0, 1, 0)) if k % 4 == 0 else \
            stud(br, B0 + o * 0.0285 + V(0, 0.002, 0), 0.0105, ("rose", "pale")[k % 2], fwd=V(0, 1, 0), h=0.007)
    stud(br, B0 + V(0, 0.005, 0), 0.0125, "gold", fwd=V(0, 1, 0), h=0.009)
    for k in range(4):
        a = 2 * pi * k / 4 + pi / 4
        stud(br, B0 + V(sin(a), 0, cos(a)) * 0.058, 0.0075, "gold", fwd=V(0, 1, 0), h=0.008)
    # shoulder yoke and the belt
    H.surf_band(bod, TS, 1.083, 0.030, "silver", th=0.012, off=0.016, sides=36, bevel=0.35, tilt=lambda a: -0.045 * max(0.0, sin(a)) ** 10)
    H.surf_band(bod, TS, 1.055, 0.014, "lead", th=0.010, off=0.012, sides=36, bevel=0.3, tilt=lambda a: -0.048 * max(0.0, sin(a)) ** 10)
    gem(br, TS.hit(radians(90), 1.036, 0.034), 0.022, 0.014, 0.036, "rose", fwd=V(0, 1, 0))
    for k in range(12):
        a = radians(90) + 2 * pi * (k + 0.5) / 12
        stud(br, TS.hit(a, 1.083 - 0.045 * max(0.0, sin(a)) ** 10, 0.029), 0.0075, "gold", fwd=V(cos(a), sin(a), 0), h=0.005)

    # ======================================================== BACK: the collar of arches, shoulder stones, the window
    whole("back")
    col = Part("collar", "chest", line=0.5, ao=0.7)
    n_arch = 9
    CC = V(0, -0.010, 1.495)

    def collar_pt(u, z):      # u 0..1 from the left front round the back to the right front
        a = radians(90 + 42) + radians(360 - 84) * u
        k = H.clamp01(z / 0.15)
        r = 0.083 + 0.050 * k ** 1.4
        return CC + V(r * cos(a), r * 1.02 * sin(a) - 0.014 * k * (0.5 - 0.5 * cos(2 * pi * u)), z)

    for k in range(n_arch):
        uc = (k + 0.5) / n_arch
        back = 0.5 - 0.5 * cos(2 * pi * uc)
        hh = 0.085 + 0.055 * back + 0.012 * (k % 2)
        half = 0.5 / n_arch
        out = lancet(half * 0.94, 0.0, hh, tip=0.055 / (half * 0.94) * 1.0)
        nrm = collar_pt(uc, hh * 0.5) - (CC + V(0, 0, hh * 0.5))
        nrm.z = -0.02
        nrm.normalize()
        ring = [collar_pt(uc + x, z) for x, z in out]
        # a stone frame round a pane, both sides visible
        bar(col, ring, 0.0062, "silver", sides=6)
        cm = collar_pt(uc, hh * 0.45)
        bm = bmesh.new()
        m = H.mi(("cobalt", "cyan", "violet")[k % 3])
        for side in (1, -1):
            vs = [bm.verts.new(p + nrm * 0.0035 * side) for p in ring]
            c = bm.verts.new(cm + nrm * 0.006 * side)
            for i in range(len(vs)):
                f = bm.faces.new((vs[i], vs[(i + 1) % len(vs)], c))
                f.material_index = m
                f.normal_update()
                if f.normal.dot(nrm * side) < 0:
                    f.normal_flip()
        col.merge(bm, recalc=False)
        gem(col, collar_pt(uc, hh + 0.008), 0.0085, 0.0085, 0.015, "gold", fwd=V(0, 1, 0))
    H.band(col, lambda a: (V(0.072 * cos(a), -0.008 + 0.074 * sin(a), 1.492), V(cos(a), sin(a), 0.0)), "silver", 0.024, 0.014, sides=28)

    # left shoulder: three pinnacles on a stone cap.   right shoulder: coloured glass has grown out of it
    for sx, tag in ((-1, "L"), (1, "R")):
        U = "arm_u_" + tag
        S0 = V(sx * (SHX - 0.008), 0, 1.462)
        cap = Part("cap_" + tag, U, line=0.55)
        A = V(sx * 0.50, 0, 0.86).normalized()
        Bv = V(sx * 0.86, 0, -0.50).normalized()

        def cap_fn(u, v, S0=S0, A=A, Bv=Bv):
            th = 2 * pi * u
            ph = radians(9) + radians(66 + 12 * abs(cos(th * 2.5))) * v
            r = 0.084 + 0.022 * v * v
            return S0 + (A * cos(ph) + (Bv * cos(th) + V(0, 1, 0) * sin(th)) * sin(ph)) * r
        sheet(cap, cap_fn, 30, 5, "lead", "cloth", "silver", 0.011, S0, closed_u=True)
        cg = Part("cap_glass_" + tag, U, line=0.0, sharp=12.0)
        polys = []
        for k in range(10):
            a, b = k / 10, (k + 1) / 10
            polys.append([(a, 0.04), (b, 0.04), (b, 0.44), ((a + b) / 2, 0.58), (a, 0.44)])
            polys.append([(a, 0.47), ((a + b) / 2, 0.62), (b, 0.47), (b, 0.95), (a, 0.95)])
        glaze(cg, cap_fn, polys, lambda u, v, i, tag, sx=sx: ("cobalt", "violet", "cyan", "cobalt")[(i * 3 + (i // 2)) % 4], S0, inset=0.0045)
        sp = Part("shoulder_" + tag, U, line=0.5, ao=0.5, sharp=28.0)
        if sx < 0:
            for dx, dy, ln, r, lean in ((-0.030, 0.0, 0.265, 0.030, 0.24), (-0.046, 0.066, 0.165, 0.021, 0.36), (-0.046, -0.068, 0.175, 0.021, 0.36)):
                b = S0 + V(dx, dy, 0.055)
                spire(sp, b, b + V(-lean * ln, dy * 0.5, ln), r, ("silver", "gold"), crockets=0)
                # a pane let into each side of the shaft
                for q in range(4):
                    a = q * pi / 2
                    o = V(cos(a), sin(a), 0)
                    gem(sp, b + V(-lean * ln * 0.17, 0, ln * 0.17) + o * r * 0.84, r * 0.42, r * 0.25, ln * 0.10, ("cobalt", "cyan", "violet", "cyan")[q], fwd=o)
        else:
            for b, t, r, m in ((V(0.0, 0.0, 0.03), V(0.125, -0.02, 0.245), 0.040, "cyan"), (V(0.03, 0.035, 0.02), V(0.160, 0.085, 0.120), 0.032, "violet"),
                               (V(0.01, -0.045, 0.03), V(0.100, -0.135, 0.170), 0.034, "cobalt"), (V(0.04, 0.0, 0.0), V(0.190, 0.0, 0.035), 0.028, "rose"),
                               (V(-0.01, 0.03, 0.04), V(0.030, 0.070, 0.170), 0.022, "pale")):
                shard(sp, S0 + b, S0 + t, r, m)

    # the window: stone frame (stays upright), wheel and heart (turn against each other)
    S.piece("frame", "chest", HALO)
    fr = Part("halo_frame", "chest", line=0.30, ao=0.35)
    S.torus(fr, HALO, R_RIM, 0.0145, "silver", normal=V(0, 1, 0), sides=48, sec=8)
    S.torus(fr, HALO, R_RIM + 0.0005, 0.0065, "gold", normal=V(0, 1, 0), sides=48, sec=6)
    for o in (0.0125, -0.0125):
        S.torus(fr, HALO + V(0, o, 0), R_RIM - 0.006, 0.005, "lead", normal=V(0, 1, 0), sides=48, sec=5)
    for k in range(12):
        a = 2 * pi * k / 12
        up = max(0.0, cos(a))
        ln = 0.036 + 0.085 * up ** 3 * (1.0 if k % 2 == 0 else 0.62)
        b, t = polar(R_RIM + 0.010, a), polar(R_RIM + 0.010 + ln, a)
        if up > 0.3:
            spire(fr, b, t, 0.0135 + 0.004 * up, ("silver", "gold"), crockets=2 if k % 2 == 0 and up > 0.6 else 0)
        else:
            stud(fr, polar(R_RIM + 0.014, a), 0.017, "gold", fwd=V(0, 1, 0), h=0.015)
    for k in range(12):          # cusps between the finials
        a = 2 * pi * (k + 0.5) / 12
        gem(fr, polar(R_RIM + 0.016, a), 0.013, 0.010, 0.014, "silver", fwd=V(0, 1, 0))

    S.piece("wheel", "chest", HALO)
    wh = Part("halo_wheel", "chest", line=0.10, ao=0.35)
    S.torus(wh, HALO, 0.354, 0.0065, "silver", normal=V(0, 1, 0), sides=48, sec=6)
    S.torus(wh, HALO, 0.184, 0.0105, "silver", normal=V(0, 1, 0), sides=40, sec=6)
    for k in range(12):
        ac = 2 * pi * k / 12
        pts = [polar(r, ac + a) for r, a in petal(*PETAL, n=5)]
        bar(wh, pts + [pts[0]], 0.0062, "silver", ref=V(0, 1, 0))
        S.torus(wh, polar(ROUND[0], ac + pi / 12), ROUND[1], 0.0048, "silver", normal=V(0, 1, 0), sides=14, sec=5)
        stud(wh, polar(0.184, ac + pi / 12), 0.0105, "gold", fwd=V(0, -1, 0), h=0.014)

    S.piece("heart", "chest", HALO)
    he = Part("halo_heart", "chest", line=0.10, ao=0.35)
    S.torus(he, HALO, 0.170, 0.0062, "silver", normal=V(0, 1, 0), sides=36, sec=6)
    S.torus(he, HALO, 0.050, 0.0085, "silver", normal=V(0, 1, 0), sides=24, sec=6)
    for k in range(6):
        ac = 2 * pi * k / 6
        pts = [polar(r, ac + a) for r, a in petal(*FOIL, n=5)]
        bar(he, pts + [pts[0]], 0.0058, "silver", ref=V(0, 1, 0))
        stud(he, polar(0.140, ac + pi / 6), 0.0095, "gold", fwd=V(0, -1, 0), h=0.012)
    for s2 in (1, -1):
        gem(he, HALO + V(0, 0.006 * s2, 0), 0.026, 0.024, 0.026, "rose", fwd=V(0, s2, 0))
        gem(he, HALO + V(0, 0.006 * s2, 0), 0.016, 0.030, 0.034, "pale", fwd=V(0, s2, 0))

    # ======================================================== HEAD
    whole("head")
    sc = (HEAD, HEAD_SCALE)
    HC = V(0, 0.012, 1.672)
    skull_p = Part("head", "head", line=0.55, scale=sc)
    cowl = Clay(voxel=0.0085, smooth_iters=4, tris=1500)
    keys = [vk(1.53, 0.043, 0.043), vk(1.565, 0.045, 0.046)]
    for dz in (-0.1, -0.066, -0.02, 0.04, 0.088, 0.112, 0.1215):
        s = sqrt(max(1 - (dz / 0.122) ** 2, 0.0004))
        keys.append(vk(HC.z + dz, 0.089 * s, 0.088 * s, 0.108 * s, y=HC.y))
    cowl.loft(keys, "cloth", sides=16, steps=3)
    cowl.into(skull_p)
    HS = Surf(cowl, centre=V(0, HC.y, 0))

    # the mask: flat facets, each one a pane between lead lines. Right half clear, left half coloured.
    P = {"c0": (0, 0.094, 0.120), "c1": (0, 0.124, 0.062), "c2": (0, 0.112, 0.030), "c3": (0, 0.146, -0.036), "c4": (0, 0.126, -0.050),
         "c5": (0, 0.128, -0.078), "c6": (0, 0.104, -0.156), "t1": (0.050, 0.080, 0.112), "t2": (0.092, 0.020, 0.074), "b1": (0.044, 0.116, 0.054),
         "b2": (0.090, 0.058, 0.060), "e1": (0.017, 0.100, 0.022), "e2": (0.084, 0.060, 0.038), "u1": (0.046, 0.093, 0.006), "k1": (0.060, 0.092, -0.026),
         "k2": (0.094, 0.020, -0.012), "n1": (0.018, 0.118, -0.042), "m1": (0.030, 0.108, -0.080), "j1": (0.060, 0.050, -0.096), "j2": (0.026, 0.086, -0.140)}
    F = [("c0 t1 b1 c1", "violet"), ("t1 t2 b2 b1", "cobalt"), ("c1 b1 e1 c2", "cyan"), ("c2 e1 n1 c3", "cobalt"), ("e1 u1 n1", "cyan"), ("c3 n1 c4", "violet"),
         ("c4 n1 m1 c5", "cyan"), ("u1 k1 n1", "rose"), ("n1 k1 m1", "violet"), ("u1 e2 k1", "cobalt"), ("e2 k2 k1", "violet"), ("b2 t2 k2 e2", "cyan"),
         ("k1 k2 j1", "cobalt"), ("k1 j1 m1", "cyan"), ("m1 j1 j2", "violet"), ("c5 m1 j2 c6", "cobalt")]
    mask = Part("mask", "head", line=0.5, scale=sc, sharp=10.0)
    mgl = Part("mask_glass", "head", line=0.0, ao=0.6, scale=sc, sharp=10.0)
    MC = HC + V(0, -0.02, -0.01)
    for sx in (1, -1):
        def at(k, sx=sx):
            x, y, z = P[k]
            return HC + V(sx * x, y, z)
        for names, colr in F + [("e1 b1 b2 e2 u1", None)]:
            ring = [at(k) for k in names.split()]
            c = sum(ring, V(0, 0, 0)) / len(ring)
            n = V(0, 0, 0)
            for i in range(len(ring)):
                n += (ring[i] - c).cross(ring[(i + 1) % len(ring)] - c)
            n.normalize()
            if n.dot(c - MC) < 0:
                n = -n
            dark = colr is None
            bm = bmesh.new()          # the lead behind it (or the dark of the eye), set back
            vs = [bm.verts.new(p - n * (0.0 if not dark else 0.0)) for p in ring]
            cv = bm.verts.new(c - n * (0.014 if dark else 0.0))
            for i in range(len(vs)):
                f = bm.faces.new((vs[i], vs[(i + 1) % len(vs)], cv))
                f.material_index = H.mi("hollow" if dark else "lead")
                f.normal_update()
                if f.normal.dot(n) < 0:
                    f.normal_flip()
            mask.merge(bm, recalc=False)
            if not dark:
                m = colr if sx < 0 else ("frost" if names in ("c2 e1 n1 c3", "k1 j1 m1", "t1 t2 b2 b1") else "pale")
                if sx > 0 and colr == "rose":
                    m = "rose"
                pane(mgl, ring, [n] * len(ring), m, inset=0.0026, h=0.0035, bevel=0.0025)
        # edge of the mask turned back over the cowl
        edge = [at(k) for k in ("c0", "t1", "t2", "k2", "j1", "j2", "c6")]
        bar(mask, edge, 0.0062, "silver", sides=6)
        # the lit eye on its own bone: a long cut, higher at the outside
        etag = "R" if sx > 0 else "L"
        eye = Part("eye_" + etag, "eye_" + etag, line=0.0, ao=0.0, scale=sc)
        sl = [(0.024, 0.0955, 0.0205), (0.048, 0.0925, 0.0165), (0.078, 0.0655, 0.0385), (0.070, 0.0750, 0.0455), (0.046, 0.0985, 0.0330)]
        bm = bmesh.new()
        vs = [bm.verts.new(HC + V(sx * x, y + 0.002, z)) for x, y, z in sl]
        lo = [bm.verts.new(v.co - V(0, 0.008, 0)) for v in vs]
        bm.faces.new(vs)
        for i in range(len(vs)):
            bm.faces.new((vs[i], vs[(i + 1) % len(vs)], lo[(i + 1) % len(vs)], lo[i]))
        for f in bm.faces:
            f.material_index = H.mi("hot")
        eye.merge(bm)
        # ear roundels
        S.lathe(mask, [(0, 0.030), (0.5, 0.030), (1, 0.024)], "silver", HC + V(sx * 0.080, -0.006, 0.010), HC + V(sx * 0.098, -0.006, 0.010), sides=14)
        stud(mgl, HC + V(sx * 0.098, -0.006, 0.010), 0.018, "violet" if sx > 0 else "rose", fwd=V(sx, 0, 0), h=0.008)
    # a mitre of three lancets over the brow, glass in stone; the middle one is the needle
    mitre = Part("mitre", "head", line=0.5, scale=sc, ao=0.6, sharp=30.0)
    for x0, z0, hh, w, yaw, m in ((0.0, 0.098, 0.165, 0.030, 0.0, "rose"), (0.047, 0.094, 0.100, 0.022, 0.62, "cyan"), (-0.047, 0.094, 0.100, 0.022, -0.62, "cobalt")):
        o = HC + V(x0, 0.088 - abs(x0) * 0.72, z0)
        R = V(cos(yaw), -sin(yaw), 0)
        N = V(sin(yaw), cos(yaw), 0.18).normalized()
        place = lambda x, z, d=0.0, o=o, R=R, N=N: o + R * x + V(0, -0.16 * z, z) + N * d
        ring = [place(x, z) for x, z in lancet(w, -0.01, hh, tip=3.4, n=5)]
        bar(mitre, ring + [ring[0]], 0.0060, "silver")
        bm = bmesh.new()
        for side in (1, -1):
            c = bm.verts.new(place(0, hh * 0.42, 0.008 * side))
            vs = [bm.verts.new(p + N * 0.002 * side) for p in ring]
            for i in range(len(vs)):
                f = bm.faces.new((vs[i], vs[(i + 1) % len(vs)], c))
                f.material_index = H.mi(m)
                f.normal_update()
                if f.normal.dot(N * side) < 0:
                    f.normal_flip()
        mitre.merge(bm, recalc=False)
        gem(mitre, place(0, hh + 0.010), 0.008, 0.008, 0.017, "gold")
    # lead lines over the back of the cowl, drawn together at the top
    for k in range(7):
        a = radians(200 + 140 * k / 6)
        pts = [HS.hit(a, HC.z + z, 0.001) for z in (-0.07, -0.02, 0.04, 0.085, 0.108)]
        tube(skull_p, pts, [0.0035, 0.0045, 0.0045, 0.0040, 0.0030], "silver", sides=5, steps=2, flat=0.6)
    S.torus(skull_p, V(0, 0.002, 1.566), 0.050, 0.0075, "silver", normal=V(0, 0, 1), sides=22, sec=6)

    # ======================================================== ARMS
    H.group("arms")
    for sx, tag in ((1, "R"), (-1, "L")):
        X = sx * SHX
        U, L = "arm_u_" + tag, "arm_l_" + tag
        w_arm = H.w_z([(L, 0), (U, EL_Z)], soft=0.05)
        arm = Clay(voxel=0.009, smooth_iters=5, tris=1200)
        arm.loft([vk(1.52, 0.02, 0.02, x=X), vk(1.495, 0.054, 0.056, x=X), vk(1.45, 0.064, 0.068, x=X), vk(1.37, 0.056, 0.060, x=X),
                  vk(1.28, 0.048, 0.051, x=X), vk(1.185, 0.043, 0.046, x=X), vk(1.12, 0.046, 0.049, x=X), vk(1.03, 0.039, 0.041, x=X),
                  vk(0.955, 0.032, 0.034, x=X), vk(0.93, 0.02, 0.02, x=X)], "cloth", sides=14, steps=3)
        arm_p = Part("arm_" + tag, w_arm, line=0.55)
        arm.into(arm_p)
        AL = Loft([vk(1.38, 0.057, 0.061, x=X), vk(1.28, 0.048, 0.051, x=X), vk(1.23, 0.045, 0.048, x=X)])
        for z in (1.335, 1.300, 1.265):           # slashed sleeve: three thin lead lines
            H.loft_band(arm_p, AL, z - 0.005, z + 0.005, "silver", th=0.005, sides=14, off=0.001)
        fa = Part("bracer_" + tag, L, line=0.55)
        fg = Part("bracer_glass_" + tag, L, line=0.0, sharp=10.0)
        big = 1.0 if sx > 0 else 0.90

        def bf(u, v, X=X, sx=sx, big=big):       # a cuff of panes, its upper edge in points
            a = 2 * pi * u
            z = lerp(1.145 + 0.020 * abs(cos(a * 3)), 0.965, v)
            r = lerp(0.066, 0.043, v ** 0.8) * big
            return V(X + r * cos(a), r * 1.04 * sin(a), z)
        BC = V(X, 0, 1.05)
        sheet(fa, bf, 24, 5, "lead", "cloth", "silver", 0.010, BC, closed_u=True)
        pal = ("cyan", "pale", "frost", "cyan", "violet", "frost") if sx > 0 else ("cobalt", "violet", "cobalt", "cobalt", "cyan", "violet")
        glaze(fg, bf, arrows([k / 6 for k in range(7)], 2, 0.30, 0.02, 0.96), lambda u, v, i, tag, pal=pal: pal[(i * 2 + i // 3) % 6], BC, inset=0.0045)
        BL = Loft([vk(1.0, 0.046 * big, 0.048 * big, x=X), vk(0.95, 0.040 * big, 0.042 * big, x=X)])
        H.loft_band(fa, BL, 0.952, 0.976, "silver", th=0.009, sides=16, off=0.002)
        if sx > 0:          # the casting arm: glass growing back from the wrist
            ic = Part("ice_arm", L, line=0.45, ao=0.4, sharp=25.0)
            for b, t, r, m in ((V(0.045, -0.01, 1.07), V(0.165, -0.055, 1.235), 0.030, "cyan"), (V(0.04, 0.025, 1.03), V(0.125, 0.045, 1.140), 0.022, "frost"),
                               (V(0.03, -0.035, 1.0), V(0.085, -0.105, 1.090), 0.021, "violet")):
                shard(ic, V(X, 0, 0) + b, V(X, 0, 0) + t, r, m)
        hm = "frost" if sx > 0 else "cloth"
        hj, hand_p = H.hand2(tag, V(X, 0, WR_Z), sx, hm, hm, scale=HAND_SCALE, curl=0.1, thick=0.88, ao=0.5 if sx > 0 else 1.0, length=1.12)
        if sx > 0:
            gp = Part("hand_glow", "hand_" + tag, line=0.0, ao=0.0)
            gp.merge(H.ball_bm(hj["palm"] - V(0.004, 0, 0), 0.03, "hot", squash=(0.3, 1, 1)))
        # a lozenge on the back of the hand
        gem(hand_p, V(X + sx * 0.030, 0.006, WR_Z - 0.060), 0.020, 0.008, 0.028, "rose" if sx < 0 else "hot", fwd=V(sx, 0, 0))

    # ======================================================== LEGS
    whole("legs")
    for sx, tag in ((1, "R"), (-1, "L")):
        X = sx * HIPX
        U, L, FT = "leg_u_" + tag, "leg_l_" + tag, "foot_" + tag
        w_leg = H.w_z([(L, 0), (U, KNEE_Z)], soft=0.06)
        leg = Clay(voxel=0.010, smooth_iters=5, tris=1900)
        leg.loft([vk(1.03, 0.03, 0.03, x=X), vk(0.995, 0.074, 0.084, x=X), vk(0.92, 0.092, 0.101, 0.104, x=X + sx * 0.004),
                  vk(0.78, 0.082, 0.091, 0.090, x=X + sx * 0.003), vk(0.64, 0.062, 0.069, x=X), vk(0.545, 0.053, 0.060, 0.056, x=X),
                  vk(0.46, 0.054, 0.053, 0.067, x=X), vk(0.34, 0.046, 0.047, 0.058, x=X), vk(0.22, 0.038, 0.040, 0.042, x=X),
                  vk(0.17, 0.038, 0.040, x=X), vk(0.14, 0.02, 0.02, x=X)], "cloth", sides=16, steps=4)
        leg_p = Part("leg_" + tag, w_leg, line=0.6)
        leg.into(leg_p)
        LG = Surf(leg, centre=V(X, 0, 0))
        LL = Loft([vk(0.92, 0.092, 0.101, 0.104, x=X + sx * 0.004), vk(0.78, 0.082, 0.091, 0.090, x=X + sx * 0.003), vk(0.64, 0.062, 0.069, x=X)])
        # a line of lozenges down the outside of the thigh
        for k in range(5):
            z = 0.885 - 0.056 * k
            p = LL.point(LL.t_at_z(z), 0.0 if sx > 0 else pi, 0.003)
            gem(leg_p, p, 0.016 - 0.0015 * k, 0.007, 0.024 - 0.002 * k, ("cyan", "violet", "cobalt")[k % 3], fwd=V(sx, 0, 0))
        # greave: one tall window on the shin
        gr = Part("greave_" + tag, L, line=0.55)

        def gfn(u, v, X=X):
            a = radians(90 + 78 - 156 * u)
            edge_ = abs(2 * u - 1)
            front = max(0.0, 1 - edge_ * 1.6)
            z = lerp(0.545 + 0.085 * front ** 1.2, 0.195 + 0.03 * edge_, v)
            r = lerp(0.068, 0.049, v ** 0.8) + 0.004
            return V(X + r * cos(a), r * (1.02 if sin(a) >= 0 else 1.2) * sin(a) + 0.022 * (1 - v) ** 2 * front, z)
        GC = V(X, 0, 0.37)
        sheet(gr, gfn, 16, 8, "lead", "cloth", "silver", 0.011, GC)
        gg = Part("greave_glass_" + tag, L, line=0.0, sharp=10.0)
        pal = ("cobalt", "cyan", "violet", "pale")

        def pk(u, v, i, tag):
            if abs(u - 0.5) < 0.12:
                return "pale" if v < 0.3 else ("cyan" if v < 0.72 else "rose")
            return ("cobalt", "violet")[(int(v * 4) + (1 if u > 0.5 else 0)) % 2]
        glaze(gg, gfn, arrows([0.03, 0.31, 0.69, 0.97], 4, 0.3, 0.03, 0.96), pk, GC, inset=0.0045)
        bar(gr, [gfn(0.5 + 0.47 * q, 0.0) for q in (-1, -0.66, -0.33, 0, 0.33, 0.66, 1)], 0.0085, "silver")
        gem(gr, V(X, 0.094, 0.632), 0.011, 0.010, 0.022, "gold", fwd=V(0, 1, 0))
        # boot and blade
        ft = Clay(voxel=0.0075, smooth_iters=4, tris=1100)
        ft.loft([(V(X, -0.085, 0.11), 0.012, 0.012), (V(X, -0.07, 0.115), 0.038, 0.047), (V(X, -0.01, 0.135), 0.047, 0.073, 0.068),
                 (V(X, 0.06, 0.11), 0.048, 0.044, 0.044), (V(X, 0.14, 0.094), 0.040, 0.032, 0.032), (V(X, 0.21, 0.090), 0.024, 0.023, 0.023),
                 (V(X, 0.262, 0.094), 0.006, 0.006)], "cloth", sides=14, steps=3, ref=V(0, 0, 1))
        ft.loft([vk(0.26, 0.03, 0.03, x=X), vk(0.23, 0.047, 0.049, 0.053, x=X), vk(0.16, 0.044, 0.047, 0.050, x=X), vk(0.12, 0.03, 0.03, x=X)],
                "cloth", sides=12, steps=2)
        ft_p = Part("foot_" + tag, FT, line=0.6)
        ft.into(ft_p, lambda c: "silver" if c.y > 0.190 else None)
        H.loft_band(ft_p, Loft([vk(0.245, 0.047, 0.049, 0.053, x=X), vk(0.2, 0.045, 0.047, 0.050, x=X)]), 0.212, 0.240, "silver", th=0.008, sides=16, off=0.002)
        S.torus(ft_p, V(X, 0.192, 0.0915), 0.0285, 0.0065, "gold", normal=V(0, 1, 0), sides=16, sec=5)      # hides the seam of the toe cap
        gem(ft_p, V(X, 0.088, 0.160), 0.016, 0.011, 0.022, "rose", fwd=V(0, 0.45, 1))
        whole("prop")
        bl = Part("blade_" + tag, "blade_" + tag, line=0.5, sharp=30.0)
        prof = [(-0.15, 0.0), (0.19, 0.0), (0.255, 0.018), (0.300, 0.070), (0.262, 0.050), (0.18, 0.040), (-0.12, 0.040)]
        plate(bl, prof, lambda y, z, h, X=X: V(X + h - 0.006, y, z), 0.012, "hot", cuts=0, rim_mat="pale")
        # the blade hangs from two little arches
        for y0, y1 in ((-0.105, 0.015), (0.035, 0.160)):
            pts = [V(X, lerp(y0, y1, k / 8), 0.040 + 0.052 * sin(pi * k / 8) ** 0.7) for k in range(9)]
            bar(bl, pts, 0.0085, "silver", ref=V(1, 0, 0))
        whole("legs")

    # ======================================================== CLOTH: the coat's four tails, leaded from hip to point
    whole("cloth")

    def skirt(a, z, off=0.0):
        t = H.clamp01((1.10 - z) / 0.7)
        rx = 0.126 + 0.19 * t ** 0.75 + off
        ry = (0.10 + 0.13 * t ** 0.7 if sin(a) >= 0 else 0.102 + 0.23 * t ** 0.75) + off
        return V(rx * cos(a), ry * sin(a) - 0.01 * t, z)
    for key in ("F", "B"):
        for sx, side in ((1, "R"), (-1, "L")):
            def ang(u, key=key, sx=sx):
                a = radians(lerp(4, 58, u)) if key == "F" else radians(lerp(362, 273.5, u))
                return a if sx > 0 else pi - a

            def hem(u, key=key):
                if key == "F":
                    return 0.56 - 0.17 * max(0.0, 1 - abs(2 * u - 0.9)) ** 1.1
                return 0.47 - 0.235 * max(0.0, 1 - abs(2 * u - 1.25) / 1.25) ** 1.15

            def fn(u, v, ang=ang, hem=hem, key=key):
                z = lerp(1.085, hem(min(max(u, 0.0), 1.0)), v)
                p = skirt(ang(u), z, 0.016)
                if key == "B":
                    p.y -= 0.05 * v * v
                return p
            names = ["tail_%s%s_%d" % (key, side, k) for k in range(4)]
            zj = [J[n].z for n in names]
            span = 1.085 - (0.39 if key == "F" else 0.235)
            cuts = [(1.085 - zj[k]) / span for k in (1, 2, 3)]
            wf = H.w_chain(names, cuts, lambda co, span=span: H.clamp01((1.085 - co.z) / span), soft=0.07)
            TC = V(0, 0, 0.8)
            p = Part("tail_" + key + side, wf, line=0.6, ao=0.4)
            sheet(p, fn, 12, 20, "lead", "violet", "silver", 0.012, TC)
            g = Part("tail_glass_" + key + side, wf, line=0.0, ao=0.35, sharp=12.0)
            ce = [0.03, 0.35, 0.67, 0.97] if key == "B" else [0.04, 0.5, 0.96]
            plan = (["A.16 R.11 X.15 S.20 R.13 V.25", "R.20 X.15 A.24 R.15 V.26", "A.13 S.20 R.12 X.16 R.12 V.27"] if key == "B"
                    else ["A.22 X.24 R.20 V.34", "R.16 A.30 X.24 V.30"])
            if sx < 0:
                plan = [plan[1], plan[2], plan[0]] if key == "B" else plan[::-1]
            pol = []
            for c, line in enumerate(plan):
                t = 0.012
                for w in line.split():
                    t1 = t + float(w[1:]) * 0.968
                    pol += lights(ce[c], ce[c + 1], t, min(t1, 0.980), w[0])
                    t = t1

            def pick(u, v, i, tag, key=key, sx=sx):
                q = h1(i * 3 + (0 if sx > 0 else 5), 7 if key == "F" else 2)
                # the light falls from the hip to the hem: night blue, violet, cyan, clear
                f = v + (q - 0.5) * 0.20
                if tag == "gem":
                    return "rose" if v > 0.3 else "cyan"
                if tag == "corner":
                    return "violet" if f < 0.34 else ("cobalt" if f < 0.72 else "violet")
                return "cobalt" if f < 0.34 else ("violet" if f < 0.46 else ("cobalt" if f < 0.56 else ("cyan" if f < 0.82 else "pale")))
            glaze(g, fn, pol, pick, TC, inset=0.0058, h=0.0075)
            # silver cords down both edges and a drop at the point
            tipu = 0.45 if key == "F" else 0.625
            edge_p = [fn(0.0, t / 10) for t in range(11)], [fn(1.0, t / 10) for t in range(11)]
            for e in edge_p:
                tube(p, e, [0.0065] * 11, "silver", sides=5, steps=1)
            tip = fn(tipu, 1.0)
            gem(p, tip + V(0, 0, -0.012), 0.012, 0.012, 0.028, "gold", fwd=V(0, 1, 0))


if __name__ == "__main__":
    build()
    make = H.finish

    def finish(name, out):
        """The baked shadow must not hold the window: it floats and turns, and casts its own."""
        r = make(name, None)
        sh = bpy.data.objects[name + "_Shadow"]
        bm = bmesh.new()
        bm.from_mesh(sh.data)
        lay = bm.verts.layers.deform.active
        idx = sh.vertex_groups["chest"].index
        dead = [v for v in bm.verts if v[lay].get(idx, 0.0) > 0.95 and v.co.y < -0.215 and v.co.z > 1.2]
        bmesh.ops.delete(bm, geom=dead, context='VERTS')
        bm.to_mesh(sh.data)
        bm.free()
        print("SHADOW without the window: %d tris" % sum(len(p.vertices) - 2 for p in sh.data.polygons))
        return r
    H.finish = finish
    hero_sides.keep_apart()
    S.finish("rose_window")

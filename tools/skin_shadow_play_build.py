# Builds the parts of Vesper's legendary skin "Shadow Play" -> assets/skins/shadow_play/shadow_play.glb
#
#   blender.exe --background --python tools/skin_shadow_play_build.py -- [preview_dir] [--noexport]
#
# A shadow puppet that got off its strings. Everything they wear is a flat plate of hide with real
# holes in it, riveted where it bends: each plate is rigid and belongs to ONE bone, so the cape, the
# tails and the limbs move like a jointed puppet, not like cloth. Between the shoulder blades sits the
# theatre's sun with a second grin, lit from behind. Loose pieces for scripts/skins/fire/shadow_play/rig.gd:
# the two control rods that still hang from the hands, and the ring of rays round the sun.
# Keeps of Vesper: horns and grin, curled toes, cape and tails, palms that are nozzles, the acting mask.
# The shapes are cut in tools/skin_shadow_play_cut.py.
import bpy, bmesh, os, sys
from math import sin, cos, pi, radians, sqrt, exp, atan2
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import skin_lib as S
import hero_lib as H
from hero_lib import V, vk, smooth, lerp, Loft, Clay, Surf, Part, sheet, tube, gem, stud
import skin_shadow_play_cut as C

PAL = {
    "soot": "#24151d",          # the body under the hide
    "soot_lite": "#47262b",     # soles, seams, bindings
    "amber": "#f09a26",
    "amber_lt": "#ffcb62",      # inlays, rivets
    "ox": "#a8271b",
    "ox_dk": "#611417",         # the cut edge of the hide
    "ivory": "#fbedcd",
    "rod": "#d9a860",           # bamboo
    "lamp": "#ffe9a4",          # the light behind it all
    "hot": "#ff7d16",
    "hollow": "#12080d",
}
HEAD_SCALE, HAND_SCALE = 1.2, 1.42          # as on the hero: the nozzles must sit where the flames start
STEP = 0.0050


def w_torso():
    return H.w_z([("pelvis", 0), ("spine", 1.09), ("torso", 1.25)], soft=[0, 0.06, 0.07])


# ------------------------------------------------------------------ a shape becomes a plate
CAST = []               # (part, outlines, place, height): the same plates, coarse, for the shadow


def hide(part, shape, box, place, th, mat, rim="ox_dk", back=None, step=STEP, bend=0.0, tol=0.0017, bevel=0.0, h0=0.0, under=True, skin=0):
    """Cut `shape` (drawn inside box = x0, x1, y0, y1) out of hide `th` thick and lay it with
    place(x, y, height). bevel only where it is seen close (the mask); under=False leaves the back open
    where nobody can see it; skin=1 or -1: only the front or back face (an inlay lying on another plate). bend = size of the squares it is divided into when it has to follow a curve."""
    loops = C.contours(shape, box[0], box[1], box[2], box[3], step, tol)
    if not loops:
        return
    if part.line > 0.0 and not part.name.startswith(("mask_", "handguard", "rays", "buckle", "head_back", "bracer", "greave", "calf", "cap_", "breast")):
        CAST.append((part.name, part.wfn, part.scale, C.contours(shape, box[0], box[1], box[2], box[3], step * 1.6, 0.0042), place, h0 + th / 2))
    cu = bpy.data.curves.new("cut", 'CURVE')
    cu.dimensions = '2D'
    cu.fill_mode = 'BOTH'
    cu.extrude = th / 2 - bevel
    cu.bevel_depth = bevel
    cu.bevel_resolution = 0
    cu.offset = -bevel
    for lp in loops:
        sp = cu.splines.new('POLY')
        sp.points.add(len(lp) - 1)
        for p, (x, y) in zip(sp.points, lp):
            p.co = (x, y, 0.0, 1.0)
        sp.use_cyclic_u = True
    ob = bpy.data.objects.new("cut", cu)
    bpy.context.scene.collection.objects.link(ob)
    me = bpy.data.meshes.new_from_object(ob.evaluated_get(bpy.context.evaluated_depsgraph_get()))
    bpy.data.objects.remove(ob)
    bpy.data.curves.remove(cu)
    bm = bmesh.new()
    bm.from_mesh(me)
    bpy.data.meshes.remove(me)
    for uv in list(bm.loops.layers.uv):              # (the curve brings some along: they would triple the file)
        bm.loops.layers.uv.remove(uv)
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=0.00005)
    bm.normal_update()
    if skin or not under:
        bmesh.ops.delete(bm, geom=[f for f in bm.faces if (f.normal.z * skin < 0.9 if skin else f.normal.z < -0.9)], context='FACES')
    mf, mb, mr = H.mi(mat), H.mi(back or mat), H.mi(rim)
    for f in bm.faces:
        f.material_index = mf if f.normal.z > 0.9 else (mb if f.normal.z < -0.9 else mr)
    if bend > 0.0:
        for ax, lo, hi in ((0, box[0], box[1]), (1, box[2], box[3])):
            n = V(1, 0, 0) if ax == 0 else V(0, 1, 0)
            for k in range(1, int((hi - lo) / bend) + 1):
                bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=n * (lo + k * bend), plane_no=n)
    a, b = bm.verts, bm.faces
    bmesh.ops.triangulate(bm, faces=[f for f in b if len(f.verts) > 4])
    for v in a:
        v.co = place(v.co.x, v.co.y, h0 + v.co.z + th / 2)
    bm.normal_update()
    # (a mirrored place() turns the faces inside out)
    mx, my = (box[0] + box[1]) / 2, (box[2] + box[3]) / 2
    o = place(mx, my, 0)
    probe, probe2, up = place(mx + 0.01, my, 0) - o, place(mx, my + 0.01, 0) - o, place(mx, my, 0.01) - o
    if probe.cross(probe2).dot(up) < 0:
        bmesh.ops.reverse_faces(bm, faces=bm.faces[:])
    part.merge(bm, recalc=False)


def flat(o, normal, up=None, roll=0.0):
    """place() for a flat plate: x to the right and y up as you look at its face."""
    n = normal.normalized()
    u = (up or V(0, 0, 1))
    u = (u - n * u.dot(n)).normalized()
    r = u.cross(n).normalized()
    if roll:
        u, r = u * cos(roll) - r * sin(roll), r * cos(roll) + u * sin(roll)
    return lambda x, y, h: o + r * x + u * y + n * h


def wrap(surf, a0, k, z0=0.0):
    """place() round a limb: x runs round it (k radians a metre, + = anticlockwise from above), y = height."""
    return lambda x, y, h: surf.hit(a0 + x * k, z0 + y, h)


def rivet(part, place, x, y, h, r=0.016, mat="amber_lt"):
    n = (place(x, y, 0.01) - place(x, y, 0)).normalized()
    stud(part, place(x, y, h), r, mat, fwd=n, h=r * 0.55)


def double(name, w, shape, holes, box, place, mats=("ox", "amber"), inset=0.014, th=0.011, line=0.5, bend=0.0, ao=0.6, step=STEP, h0=0.0, under=None):
    """Two skins of hide, the upper one a little smaller, both pierced right through. Only the lower one
    has a drawn outline; its back is left open when it lies on the body (h0 > 0)."""
    p = Part(name, w, line=line, ao=ao, sharp=70.0)
    hide(p, C.cut(shape, holes), box, place, th, mats[0], bend=bend, step=step, h0=h0, under=(h0 == 0.0) if under is None else under)
    q = Part(name + "_in", w, line=0.0, ao=ao, sharp=70.0)
    hide(q, C.cut(C.grow(shape, -inset), C.grow(holes, 0.007)), box, place, 0.004, mats[1], bend=bend, step=step, h0=h0 + th - 0.0005, tol=0.0020, skin=1)
    return p


def single(name, w, shape, holes, box, place, mats=("ox",), th=0.011, line=0.5, bend=0.0, ao=0.6, h0=0.0, rim="ox_dk", under=None, **_kw):
    """One skin of hide: the quiet plates between the two-coloured ones. Too many small holes and edges
    turn into a leopard skin ten metres away."""
    p = Part(name, w, line=line, ao=ao, sharp=70.0)
    hide(p, C.cut(shape, holes), box, place, th, mats[0], rim=rim, bend=bend, h0=h0, under=(h0 == 0.0) if under is None else under)
    return p


# ------------------------------------------------------------------ shapes of the costume
def sym(half):
    return half + [(-p[0],) + tuple(p[1:]) for p in reversed(half) if abs(p[0]) > 1e-6]


def eye(y, w, h):
    """An upright almond."""
    R = (h * h + w * w) / (2 * w)
    return C.both(C.disc(w - R, y, R), C.disc(R - w, y, R))


def link(w0, w1, L):
    """One link of cape or tail: a shouldered plate with hooked lower corners, rivet at the origin."""
    out = C.blob(sym([(0, 0.042), (w0 * 0.34, 0.034), (w0 * 0.52, -0.012), (w0 * 0.47, -0.05), (lerp(w0, w1, 0.5) * 0.5, -L * 0.55), (w1 * 0.50, -L * 0.82), (w1 * 0.60, -L - 0.012, 1),
                      (w1 * 0.30, -L * 0.96), (w1 * 0.13, -L - 0.030)][0:]))
    e = L * 0.56
    return out, eye(-e, w1 * 0.20, L * 0.29)


def tip(w0, w1, L):
    """The last link: it ends like a flame."""
    out = C.blob([(0, 0.042), (w0 * 0.34, 0.034), (w0 * 0.52, -0.012), (w0 * 0.47, -0.05), (w1 * 0.50, -L * 0.36), (w1 * 0.47, -L * 0.54), (w1 * 0.68, -L * 0.74, 1), (w1 * 0.32, -L * 0.70),
                  (w1 * 0.20, -L * 0.80), (w1 * 0.06, -L, 1), (-w1 * 0.16, -L * 0.78), (-w1 * 0.30, -L * 0.64), (-w1 * 0.62, -L * 0.62, 1), (-w1 * 0.47, -L * 0.48), (-w1 * 0.50, -L * 0.34),
                  (-w0 * 0.47, -0.05), (-w0 * 0.52, -0.012), (-w0 * 0.34, 0.034)])
    return out, C.join(eye(-L * 0.36, w1 * 0.19, L * 0.20), C.drop(w1 * 0.02, -L * 0.64, w1 * 0.05, -L * 0.88, w1 * 0.085))


def build():
    J = S.begin("fire", PAL, "sp_")
    HEAD = J["head"]
    SHX = abs(J["upper_arm_R"].x)

    # ======================================================== TORSO
    H.group("torso")
    body = Clay(voxel=0.011, smooth_iters=6, tris=1700)
    body.loft([vk(0.865, 0.03, 0.03), vk(0.895, 0.114, 0.086, 0.100), vk(0.95, 0.146, 0.098, 0.120),
               vk(1.02, 0.128, 0.092, 0.100), vk(1.09, 0.094, 0.076, 0.074), vk(1.16, 0.106, 0.086, 0.078),
               vk(1.27, 0.146, 0.120, 0.094, y=0.004), vk(1.36, 0.176, 0.134, 0.104, y=0.008),
               vk(1.435, 0.176, 0.112, 0.100, y=0.004), vk(1.485, 0.122, 0.085, 0.092),
               vk(1.525, 0.056, 0.053, 0.056), vk(1.60, 0.048, 0.048, 0.050), vk(1.63, 0.03, 0.03)], "soot", sides=20, steps=4)
    for sx in (1, -1):
        body.ball(V(sx * 0.198, 0.0, 1.452), 0.066, "soot", squash=(1.0, 0.95, 0.9))
        body.ball(V(sx * 0.085, -0.02, 1.49), 0.055, "soot", squash=(1.3, 0.9, 0.55))
    body.into(Part("torso", w_torso(), line=0.55))
    TS = Surf(body)
    front = lambda x, y, h: TS.hit(pi / 2 - x / 0.150, y, h)
    # the breastplate: a shield with a burning star cut through it, over the lamp
    lamp = Part("lamp_front", w_torso(), line=0.0, ao=0.0)
    hide(lamp, C.disc(0, 1.345, 0.072), (-0.1, 0.1, 1.25, 1.44), front, 0.006, "lamp", rim="lamp", bend=0.03, h0=0.002, step=0.008)
    half = [(0, 1.440), (0.050, 1.462), (0.125, 1.500, 1), (0.150, 1.430), (0.190, 1.400, 1), (0.160, 1.335), (0.120, 1.255), (0.125, 1.205, 1), (0.070, 1.195), (0.040, 1.165), (0, 1.105, 1)]
    plate = C.blob(sym(half))
    holes = C.join(C.star(0, 1.345, 0.026, 0.062, 8, pi / 8), C.mirror(C.drop(0.088, 1.405, 0.126, 1.470, 0.015)),
                   eye(1.208, 0.017, 0.042))
    double("breast", w_torso(), plate, holes, (-0.21, 0.21, 1.09, 1.52), front, inset=0.015, th=0.012, bend=0.055, h0=0.010)
    # the belt: a band of oxblood with lozenges, a rayed buckle
    belt = Part("belt", w_torso(), line=0.5)
    H.surf_band(belt, TS, 1.045, 0.056, "ox", th=0.017, off=0.004, sides=28, bevel=0.3)
    H.surf_band(belt, TS, 1.080, 0.014, "amber_lt", th=0.013, off=0.004, sides=28, bevel=0.3)
    H.surf_band(belt, TS, 1.010, 0.014, "amber_lt", th=0.013, off=0.004, sides=28, bevel=0.3)
    for k in range(12):
        a = pi / 2 + 2 * pi * k / 12
        if k:
            gem(belt, TS.hit(a, 1.045, 0.021), 0.019, 0.007, 0.017, "amber", fwd=V(cos(a), sin(a), 0))
    BK = flat(TS.hit(pi / 2, 1.045, 0.020), V(0, 1, 0))
    double("buckle", "pelvis", C.star(0, 0, 0.040, 0.066, 8, pi / 8), C.star(0, 0, 0.011, 0.024, 4), (-0.08, 0.08, -0.08, 0.08), BK, mats=("ox_dk", "amber"), inset=0.008, th=0.010, step=0.0035)
    # tassets: a tongue of hide in front on the hips, one on the outside of each thigh
    o, h = tip(0.120, 0.135, 0.27)
    double("tasset_F", "pelvis", o, h, (-0.12, 0.12, -0.30, 0.06), flat(V(0, TS.hit(pi / 2, 1.0, 0.030).y, 1.012), V(0, 1, 0.10)), mats=("ox", "amber"), th=0.010)
    for sx, tag in ((1, "R"), (-1, "L")):
        o, h = tip(0.115, 0.125, 0.25)
        nrm = V(sx * 0.95, 0.38, 0.14)
        single("tasset_" + tag, "thigh_" + tag, o, h, (-0.12, 0.12, -0.29, 0.06), flat(TS.hit(atan2(0.38, sx * 0.95), 0.985, 0.034) + V(0, 0, 0.005), nrm), th=0.010)

    # ---- the sun between the shoulder blades
    SC = V(0, TS.hit(-pi / 2, 1.385, 0.0).y - 0.040, 1.372)
    SN = V(0, -1, 0.10).normalized()
    sun = flat(SC, SN)
    st = Part("sun_stem", "torso", line=0.3)
    tube(st, [SC + V(0, 0.07, 0), SC - SN * 0.004], [0.060, 0.050], "soot_lite", sides=12, steps=1)
    glow = Part("sun_lamp", "torso", line=0.0, ao=0.0)
    hide(glow, C.disc(0, 0, 0.128), (-0.14, 0.14, -0.14, 0.14), sun, 0.006, "lamp", rim="hot", step=0.012, h0=0.002)
    fo, fh, fi = C.sun_face()
    R = 0.142
    sz = lambda f: C.at(f, 0, 0, 0.0, R)
    face = Part("sun_face", "torso", line=0.45, ao=0.35, sharp=70.0)
    hide(face, C.cut(sz(fo), sz(fh)), (-0.15, 0.15, -0.15, 0.15), sun, 0.010, "ox", step=0.0024, h0=0.010)
    hide(Part("sun_face_in", "torso", line=0.0, ao=0.35, sharp=70.0), C.cut(sz(fi), C.grow(sz(fh), 0.002)), (-0.15, 0.15, -0.15, 0.15), sun, 0.004, "amber", step=0.0024, h0=0.0195, skin=1)
    S.piece("rays", "torso", SC)
    ro, rh, _ri = C.sun_rays()
    RR = 0.232
    rays = Part("rays", "torso", line=0.45, ao=0.2, sharp=70.0)
    hide(rays, C.cut(C.at(ro, 0, 0, 0, RR), C.at(rh, 0, 0, 0, RR)), (-0.24, 0.24, -0.24, 0.24), sun, 0.010, "hot", rim="ox", back="ox", step=0.0035, h0=-0.008, tol=0.0019)

    # ---- shoulders: a cut flame standing on each, the left one taller; a riveted cap on the arm
    H.group("torso")
    for sx, tag, size, lean in ((1, "R", 0.150, 52), (-1, "L", 0.185, 40)):
        fo2, fh2, fi2 = C.flame(sx < 0)
        a = radians(lean)
        pl = flat(V(sx * 0.195, -0.045, 1.500) + V(sx * sin(a), 0, cos(a)) * size * 0.82, V(-sx * 0.18, -1, 0.10), up=V(sx * sin(a), 0, cos(a)))
        f = Part("torch_" + tag, "torso", line=0.5, ao=0.4, sharp=70.0)
        box = (-size * 0.95, size * 0.95, -size * 1.02, size * 1.02)
        g = lambda q, size=size: C.at(q, 0, 0, 0, size)
        hide(f, C.cut(C.grow(g(fo2), 0.003), g(fh2)), box, pl, 0.011, "ox", back="ox", step=0.0036)
        hide(f, C.cut(g(fi2), C.grow(g(fh2), 0.004)), box, pl, 0.004, "amber", step=0.0036, h0=0.0105, skin=1)
        hide(f, C.cut(g(fi2), C.grow(g(fh2), 0.004)), box, pl, 0.004, "amber", step=0.0036, h0=-0.0035, skin=-1)

    # ======================================================== HEAD
    H.group("head")
    sc = (HEAD, HEAD_SCALE)
    HC = V(0, 0.012, 1.668)
    ha, hb, hc = 0.094, 0.108, 0.122
    head_p = Part("head", "head", line=0.6, scale=sc)
    skull = Clay(voxel=0.009, smooth_iters=4, tris=800)
    keys = [vk(1.52, 0.046, 0.046), vk(1.56, 0.050, 0.050)]
    for dz in (-0.105, -0.07, -0.02, 0.04, 0.09, 0.112, 0.1215):
        s = sqrt(max(1 - (dz / hc) ** 2, 0.0004))
        keys.append(vk(HC.z + dz, ha * s, hb * s, hb * s * 1.02, y=HC.y))
    skull.loft(keys, "soot", sides=16, steps=3)
    skull.into(head_p)

    def face_y(x, z, off):
        arg = 1 - (x / (ha * 1.16 + off)) ** 2 - (z / (hc * 1.18 + off)) ** 2
        y = (hb + off) * sqrt(max(arg, 0.06))
        y += 0.030 * exp(-(x / 0.014) ** 2) * exp(-((z + 0.020) / 0.034) ** 2)                  # a blade of a nose
        y += 0.014 * exp(-((abs(x) - 0.062) / 0.020) ** 2) * exp(-((z + 0.006) / 0.022) ** 2)   # cheekbones like knuckles
        y -= 0.012 * exp(-((abs(x) - 0.052) / 0.020) ** 2) * exp(-((z + 0.050) / 0.022) ** 2)   # starved cheeks
        y -= 0.012 * exp(-((abs(x) - 0.046) / 0.024) ** 2) * exp(-((z - 0.026) / 0.018) ** 2)   # deep sockets
        y += 0.020 * exp(-((z + 0.135) / 0.04) ** 2) * exp(-(x / 0.05) ** 2)
        return y
    on_face = lambda off: (lambda x, z, h: V(HC.x + x, HC.y + face_y(x, z, off) + h, HC.z + z))
    MB = (-0.15, 0.15, -0.20, 0.17)
    edge = C.blob(sym([(0, 0.108), (0.030, 0.118), (0.052, 0.158, 1), (0.070, 0.100), (0.100, 0.082), (0.134, 0.092, 1), (0.112, 0.040), (0.103, 0.000), (0.122, -0.026, 1), (0.090, -0.046),
                       (0.072, -0.088), (0.046, -0.128), (0.020, -0.160), (0, -0.196, 1)]))
    socket = C.blob([(0.012, 0.004, 1), (0.036, 0.030), (0.094, 0.066, 1), (0.084, 0.026), (0.050, 0.000)])
    mask = Part("mask", "head", line=0.5, scale=sc, sharp=42.0, ao=0.8)
    mh = C.join(C.mirror(socket), C.mirror(C.drop(0.050, 0.092, 0.060, 0.132, 0.0085)), C.diamond(0, 0.082, 0.010, 0.020), C.mirror(C.diamond(0.108, 0.072, 0.007, 0.011)))
    hide(mask, C.cut(edge, mh), MB, on_face(0.010), 0.013, "ivory", rim="ox", back="hollow", step=0.0032, bend=0.022, tol=0.0008, bevel=0.0026, under=False)
    # oxblood paint cut into it: two gashes under each eye, a forked beard line on the chin
    paint_ = Part("mask_paint", "head", line=0.0, ao=0.3, scale=sc, sharp=42.0)
    marks = C.join(C.mirror(C.join(C.blob([(0.056, -0.012, 1), (0.084, -0.004, 1), (0.080, -0.056, 1)]), C.blob([(0.014, 0.060, 1), (0.036, 0.070, 1), (0.028, 0.104, 1)]),
                   C.blob([(0.012, -0.142, 1), (0.034, -0.132, 1), (0.006, -0.184, 1)]))))
    hide(paint_, marks, MB, on_face(0.0215), 0.0042, "ox", rim="ox", step=0.0026, bend=0.03, tol=0.0008, under=False)
    dark = Part("mask_sockets", "head", line=0.0, ao=0.0, scale=sc)
    hide(dark, C.mirror(C.grow(socket, 0.008)), MB, on_face(0.006), 0.004, "hollow", rim="hollow", step=0.005, bend=0.03, under=False)
    for sx, tag in ((1, "R"), (-1, "L")):
        m = (lambda f: f) if sx > 0 else C.flip
        glow_e = Part("mask_eye_" + tag, "eye_" + tag, line=0.0, ao=0.0, scale=sc)
        lid = C.blob([(0.022, 0.013, 1), (0.046, 0.030), (0.084, 0.055, 1), (0.068, 0.024), (0.044, 0.010)])
        hide(glow_e, m(lid), MB, on_face(0.0125), 0.006, "lamp", rim="hot", step=0.0022, bend=0.02, bevel=0.0010, tol=0.0005)
        brow = Part("mask_brow_" + tag, "brow_" + tag, line=0.35, scale=sc, sharp=42.0)
        bl = C.blob([(0.006, 0.022, 1), (0.018, 0.046), (0.054, 0.072), (0.118, 0.116, 1), (0.100, 0.076), (0.060, 0.046), (0.028, 0.026)])
        hide(brow, m(bl), MB, on_face(0.022), 0.013, "ox", rim="ox_dk", step=0.0030, bend=0.025, tol=0.0007, bevel=0.0025)
    # the grin: it reaches from cheekbone to cheekbone, a fire behind long uneven teeth
    lips = C.blob([(-0.092, -0.018, 1), (-0.060, -0.062), (-0.026, -0.080), (0, -0.084), (0.026, -0.080), (0.060, -0.062), (0.092, -0.018, 1), (0.072, -0.082), (0.040, -0.116), (0, -0.130), (-0.040, -0.116), (-0.072, -0.082)])
    grin = Part("mask_grin", "mouth", line=0.0, ao=0.0, scale=sc)
    hide(grin, C.grow(lips, 0.004), MB, on_face(0.0205), 0.004, "hollow", rim="hollow", step=0.0035, bend=0.03, tol=0.0012, under=False)
    hide(grin, C.grow(lips, -0.0035), MB, on_face(0.0205), 0.003, "hot", rim="hot", step=0.0030, bend=0.03, tol=0.0008, h0=0.0035, under=False)
    teeth = []
    for k in range(-4, 5):
        x = k * 0.0145
        y = -0.083 + 8.0 * x * x
        L = (0.037, 0.030, 0.037, 0.029, 0.024, 0.015)[abs(k)]
        teeth.append(C.poly([(x - 0.0070, y + 0.006), (x + 0.0070, y + 0.006), (x + 0.0012, y - L)]))
        if abs(k) < 4 or k < 0:
            x += 0.00725
            y = -0.1285 + 10.0 * x * x
            teeth.append(C.poly([(x - 0.0068, y - 0.006), (x + 0.0068, y - 0.006), (x - 0.001, y + L * 0.86)]))
    tp = Part("mask_teeth", "mouth", line=0.0, ao=0.1, scale=sc, sharp=42.0)
    hide(tp, C.both(C.join(*teeth), C.grow(lips, 0.002)), MB, on_face(0.0205), 0.0045, "ivory", rim="ivory", step=0.0020, bend=0.04, tol=0.0006, h0=0.004, skin=1)

    # horns: two lyre-shaped cuts, barbed like flames on the outside, a row of drops through each
    horn = C.join(C.stroke([(0.060, 0.058, 0.030), (0.110, 0.108, 0.040), (0.158, 0.182, 0.041), (0.162, 0.266, 0.033), (0.122, 0.340, 0.021), (0.092, 0.404, 0.0)]),
                  C.stroke([(0.160, 0.140, 0.026), (0.212, 0.150, 0.015), (0.246, 0.192, 0.0)]), C.stroke([(0.172, 0.220, 0.024), (0.216, 0.244, 0.013), (0.238, 0.292, 0.0)]),
                  C.stroke([(0.150, 0.300, 0.017), (0.180, 0.330, 0.009), (0.188, 0.370, 0.0)]), C.stroke([(0.126, 0.226, 0.014), (0.096, 0.238, 0.009), (0.078, 0.268, 0.0)]))
    hho = C.join(C.drop(0.104, 0.108, 0.138, 0.152, 0.0150), C.drop(0.163, 0.172, 0.170, 0.226, 0.0165), C.drop(0.160, 0.252, 0.140, 0.300, 0.0140), C.disc(0.074, 0.074, 0.0095), C.drop(0.128, 0.318, 0.108, 0.358, 0.0075))
    HB = (0.02, 0.27, 0.01, 0.42)
    for sx in (1, -1):
        hp = Part("horn_%d" % sx, "head", line=0.5, scale=sc, sharp=70.0, ao=0.5)
        t = 0.24                     # they open forward a little, so that they never turn into a line from the side
        pl = lambda x, y, h, sx=sx: V(sx * (x * cos(t)), 0.020 + x * sin(t) * 1.0 - 0.10 * y + h, HC.z + 0.030 + y)
        hide(hp, C.cut(C.grow(horn, 0.004), hho), HB, pl, 0.013, "ox", rim="ox_dk", step=0.0036)
        for h0, sd in ((0.0125, 1), (-0.0035, -1)):
            hide(hp, C.cut(C.grow(horn, -0.0075), C.grow(hho, 0.005)), HB, pl, 0.004, "amber", step=0.0036, h0=h0, skin=sd)
    # the crown between them: three tongues, the lamp behind the middle one
    crown = C.join(C.stroke([(0, 0.02, 0.048), (0.008, 0.110, 0.036), (-0.010, 0.190, 0.020), (0.010, 0.270, 0.0)]),
                   C.mirror(C.stroke([(0.030, 0.030, 0.034), (0.058, 0.100, 0.022), (0.052, 0.160, 0.011), (0.070, 0.200, 0.0)])))
    ch = C.join(C.drop(0.002, 0.070, 0.002, 0.160, 0.0155), C.mirror(C.drop(0.044, 0.066, 0.056, 0.116, 0.0085)), C.disc(0, 0.032, 0.0095))
    cr = Part("crown", "head", line=0.5, scale=sc, sharp=70.0, ao=0.5)
    pl = lambda x, y, h: V(x, 0.064 - 0.30 * y + h, HC.z + 0.090 + y)
    hide(cr, C.cut(crown, ch), (-0.10, 0.10, -0.04, 0.29), pl, 0.013, "amber_lt", rim="ox", back="amber_lt", step=0.0034)
    # the back of the head: a rosette strapped over the skull
    ro2, rh2, _x = C.rosette()
    ros = C.join(C.star(0, 0, 0.066, 0.094, 12), C.disc(0, 0, 0.074))
    rhl = C.join(C.star(0, 0, 0.012, 0.026, 6), C.around(C.drop(0.040, 0, 0.064, 0, 0.0085), 12))
    bh = Part("head_back", "head", line=0.45, scale=sc, sharp=70.0, ao=0.4)
    hide(Part("head_lamp", "head", line=0.0, ao=0.0, scale=sc), C.disc(0, 0, 0.066), (-0.1, 0.1, -0.1, 0.1), flat(HC + V(0, -0.100, 0.012), V(0, -1, 0.1)), 0.006, "hot", rim="hot", step=0.012)
    hide(bh, C.cut(ros, rhl), (-0.1, 0.1, -0.1, 0.1), flat(HC + V(0, -0.108, 0.012), V(0, -1, 0.1)), 0.011, "ox", rim="ox_dk", step=0.0030)
    # the queue: three riveted plates on the plume's bones, flat side up, so that it is seen from behind
    PA, PB, PC = J["plume_a"], J["plume_b"], J["plume_c"]
    unscale = lambda p: p
    for nm, a, b, w, m in (("plume_a", PA, PB, 0.058, "ox"), ("plume_b", PB, PC, 0.066, "ox"), ("plume_c", PC, PC + (PC - PB) * 0.95 + V(0, -0.03, 0), 0.074, "amber")):
        d = (b - a)
        L = d.length
        n = V(1, 0, 0).cross(d).normalized()
        n = n if n.z > 0 else -n
        o, h = (tip(w, w * 1.25, L * 1.12) if nm == "plume_c" else link(w, w * 1.15, L * 1.02))
        q = Part("queue_" + nm, nm, line=0.45, ao=0.3, sharp=70.0)
        pl2 = flat(a + n * (0.010 if nm == "plume_b" else 0.0), n, up=-d)
        hide(q, C.cut(o, h), (-0.10, 0.10, -L * 1.25, 0.06), pl2, 0.011, m, rim="ox_dk", step=0.0036)
        rivet(q, pl2, 0, 0, 0.012, 0.014)

    # ======================================================== THE RODS (loose: they hang, swing, and fly with the fire)
    H.group("prop")
    for sx, tag in ((1, "R"), (-1, "L")):
        HP = J["hand_" + tag] + V(sx * 0.004, 0.0, -0.085)
        S.piece("rod_" + tag, "hand_" + tag, HP)
        rp = Part("rod_" + tag, "hand_" + tag, line=0.45, ao=0.2)
        N = 6
        LEN = 0.80
        top = 0.10
        for k in range(N):                                # bamboo: a little waist at every node
            z0, z1 = top - (LEN + top) * k / N, top - (LEN + top) * (k + 1) / N
            S.lathe(rp, [(0.0, 0.0155), (0.06, 0.0125), (0.5, 0.0112), (0.94, 0.0125), (1.0, 0.0155)], "rod", HP + V(0, 0, z0), HP + V(0, 0, z1), sides=8)
        S.lathe(rp, [(0, 0.017), (0.1, 0.019), (0.9, 0.019), (1, 0.017)], "ox", HP + V(0, 0, 0.055), HP + V(0, 0, -0.045), sides=8)      # the binding at the grip
        for z in (0.040, 0.005, -0.030):
            S.torus(rp, HP + V(0, 0, z), 0.0195, 0.0035, "soot_lite", normal=V(0, 0, 1), sides=8, sec=4)
        rp.merge(H.ball_bm(HP + V(0, 0, -LEN - 0.020), 0.036, "ox", sides=12))
        S.torus(rp, HP + V(0, 0, -LEN + 0.012), 0.020, 0.008, "amber_lt", normal=V(0, 0, 1), sides=12, sec=6)
        gem(rp, HP + V(0, 0, top + 0.016), 0.018, 0.018, 0.026, "amber_lt")

    # ======================================================== ARMS
    H.group("arms")
    for sx, tag in ((1, "R"), (-1, "L")):
        X = sx * SHX
        w_arm = H.w_z([("forearm_" + tag, 0), ("upper_arm_" + tag, 1.20)], soft=0.045)
        arm = Clay(voxel=0.009, smooth_iters=5, tris=850)
        arm.loft([vk(1.525, 0.02, 0.02, x=X), vk(1.50, 0.056, 0.058, x=X), vk(1.45, 0.068, 0.072, x=X + sx * 0.004), vk(1.37, 0.060, 0.065, x=X + sx * 0.004),
                  vk(1.28, 0.047, 0.051, x=X), vk(1.20, 0.041, 0.044, x=X), vk(1.13, 0.048, 0.051, x=X), vk(1.03, 0.040, 0.042, x=X),
                  vk(0.955, 0.034, 0.036, x=X), vk(0.93, 0.02, 0.02, x=X)], "soot", sides=16, steps=4)
        arm.into(Part("arm_" + tag, w_arm, line=0.55, paint=lambda co: 0.28 * exp(-((co.z - 1.20) / 0.03) ** 2)))
        AS = Surf(arm, centre=V(X, 0, 0))
        out = 0.0 if sx > 0 else pi
        cols = ("ox", "amber")
        # upper arm: a pointed cap with a big eye, wrapped round the outside
        cap = C.blob(sym([(0, 0.058), (0.055, 0.050), (0.098, 0.022), (0.118, -0.040, 1), (0.078, -0.055), (0.056, -0.120), (0.030, -0.150), (0, -0.215, 1)]))
        cho = eye(-0.060, 0.026, 0.066)
        double("cap_" + tag, "upper_arm_" + tag, cap, cho, (-0.13, 0.13, -0.23, 0.07), wrap(AS, out, 1 / 0.070, 1.455), mats=cols, inset=0.012, th=0.011, bend=0.04, h0=0.005)
        # forearm: a bracer, longer at the elbow, laced down the inside
        br = C.blob(sym([(0, 0.075), (0.030, 0.088), (0.060, 0.140, 1), (0.085, 0.075), (0.112, 0.060), (0.110, -0.020), (0.095, -0.062), (0.070, -0.070), (0.035, -0.066), (0, -0.090, 1)]))
        bho = C.join(eye(0.000, 0.022, 0.060), C.mirror(C.drop(0.058, 0.055, 0.062, 0.110, 0.0120)))
        single("bracer_" + tag, "forearm_" + tag, br, bho, (-0.13, 0.13, -0.11, 0.16), wrap(AS, out, 1 / 0.046, 1.055), th=0.010, bend=0.04, h0=0.005)
        cf = Part("cuff_" + tag, "forearm_" + tag, line=0.45)
        CL = Loft([vk(1.00, 0.044, 0.046, x=X), vk(0.95, 0.040, 0.042, x=X)])
        H.loft_band(cf, CL, 0.955, 0.982, "amber_lt", th=0.011, sides=16, off=0.002)
        # the joint: one big rivet through the elbow, like every puppet has
        el = Part("elbow_" + tag, "forearm_" + tag, line=0.45)
        stud(el, V(X + sx * 0.050, -0.006, 1.200), 0.036, "amber_lt", fwd=V(sx, 0, 0), h=0.016)
        stud(el, V(X + sx * 0.062, -0.006, 1.200), 0.016, "ox", fwd=V(sx, 0, 0), h=0.010)
        hj, hand_p = H.hand2(tag, J["hand_" + tag].copy(), sx, "soot", "amber" if sx > 0 else "amber", scale=HAND_SCALE, curl=0.12, thick=1.0, line=0.4)
        hg = Part("handguard_" + tag, "hand_" + tag, line=0.35, sharp=70.0)
        kg = hj["knuckle"] + V(sx * 0.026 * HAND_SCALE, 0, 0.046 * HAND_SCALE)
        hide(hg, C.cut(C.blob(sym([(0, 0.055, 1), (0.034, 0.030), (0.046, -0.012), (0.040, -0.040, 1), (0.018, -0.032), (0, -0.046)])), eye(0.004, 0.011, 0.026)), (-0.06, 0.06, -0.06, 0.07),
             flat(kg, V(sx, 0, 0)), 0.010, "ox", step=0.0035)
        noz = Part("nozzle_" + tag, "hand_" + tag, line=0.0, ao=0.0)
        pc = hj["palm"]
        Loft([(pc + V(sx * 0.012, 0, 0), 0.034, 0.034), (pc - V(sx * 0.004, 0, 0), 0.03, 0.03), (pc - V(sx * 0.008, 0, 0), 0.012, 0.012)],
             ref=V(0, 0, 1)).build(noz, "lamp", sides=12, steps=1)

    # ======================================================== LEGS
    H.group("legs")
    for sx, tag in ((1, "R"), (-1, "L")):
        X = J["thigh_" + tag].x
        w_leg = H.w_z([("shin_" + tag, 0), ("thigh_" + tag, 0.52)], soft=0.055)
        leg = Clay(voxel=0.01, smooth_iters=5, tris=1200)
        leg.loft([vk(1.03, 0.03, 0.03, x=X), vk(0.995, 0.076, 0.084, x=X), vk(0.92, 0.086, 0.100, 0.104, x=X + sx * 0.012),
                  vk(0.78, 0.080, 0.092, 0.088, x=X + sx * 0.008), vk(0.62, 0.062, 0.068, x=X), vk(0.52, 0.050, 0.057, 0.054, x=X),
                  vk(0.44, 0.056, 0.058, 0.066, x=X), vk(0.36, 0.062, 0.060, 0.082, x=X), vk(0.24, 0.050, 0.052, 0.062, x=X),
                  vk(0.13, 0.042, 0.046, 0.046, x=X), vk(0.07, 0.04, 0.04, x=X)], "soot", sides=16, steps=4)
        leg.into(Part("leg_" + tag, w_leg, line=0.6, paint=lambda co, X=X, sx=sx: 0.24 * exp(-((co.z - 0.52) / 0.035) ** 2)))
        LS = Surf(leg, centre=V(X, 0, 0))
        cols = ("ox", "amber")
        fo_ = pi / 2 - sx * 0.35           # front, turned a little outward
        # thigh: one plate in front, one behind
        th_ = C.blob(sym([(0, 0.120, 1), (0.050, 0.098), (0.088, 0.060), (0.092, -0.020), (0.112, -0.060, 1), (0.070, -0.082), (0.040, -0.120), (0, -0.150, 1)]))
        tho = eye(-0.005, 0.030, 0.080)
        double("thigh_" + tag, "thigh_" + tag, th_, tho, (-0.13, 0.13, -0.17, 0.14), wrap(LS, fo_, 1 / 0.085, 0.740), mats=cols, inset=0.012, th=0.011, bend=0.055, h0=0.004)
        single("thighb_" + tag, "thigh_" + tag, th_, tho, (-0.13, 0.13, -0.17, 0.14), wrap(LS, fo_ + pi, 1 / 0.085, 0.730), th=0.011, bend=0.055, h0=0.004)
        # greave in front, calf plate behind, both pointed like flames at the top
        gr = C.blob(sym([(0, 0.205, 1), (0.026, 0.130), (0.052, 0.175, 1), (0.066, 0.090), (0.088, 0.030), (0.078, -0.070), (0.060, -0.145), (0.078, -0.190, 1), (0.030, -0.178), (0, -0.200)]))
        gho = C.join(eye(0.025, 0.024, 0.078), eye(-0.110, 0.016, 0.040))
        single("greave_" + tag, "shin_" + tag, gr, gho, (-0.11, 0.11, -0.21, 0.22), wrap(LS, fo_, 1 / 0.066, 0.315), th=0.011, bend=0.055, h0=0.004)
        ca = C.blob(sym([(0, 0.150, 1), (0.030, 0.110), (0.070, 0.118, 1), (0.078, 0.050), (0.072, -0.050), (0.052, -0.130), (0.024, -0.136), (0, -0.172, 1)]))
        cah = eye(0.010, 0.024, 0.074)
        single("calf_" + tag, "shin_" + tag, ca, cah, (-0.11, 0.11, -0.19, 0.17), wrap(LS, fo_ + pi, 1 / 0.066, 0.300), th=0.011, bend=0.055, h0=0.004)
        kn = Part("knee_" + tag, "shin_" + tag, line=0.45)
        kd = V(cos(fo_), sin(fo_), 0)
        for sd in (1, -1):
            c_ = V(X, 0, 0.520) + V(sd * sx, 0, 0) * (0.054 if sd > 0 else 0.046)
            stud(kn, c_, 0.030, "amber_lt", fwd=V(sd * sx, 0, 0), h=0.012)
        # the shoe: a long flat toe that curls right back on itself
        ft = Clay(voxel=0.0075, smooth_iters=4, tris=650)
        ft.loft([(V(X, -0.10, 0.05), 0.014, 0.014), (V(X, -0.082, 0.055), 0.042, 0.050, 0.052), (V(X, -0.012, 0.07), 0.052, 0.076, 0.068),
                 (V(X, 0.075, 0.050), 0.060, 0.050, 0.050), (V(X, 0.165, 0.038), 0.050, 0.036, 0.038), (V(X, 0.235, 0.044), 0.030, 0.028, 0.028),
                 (V(X, 0.270, 0.066), 0.014, 0.014)], "soot", sides=14, steps=3, ref=V(0, 0, 1))
        ft.ball(V(X, -0.07, 0.03), 0.040, "soot_lite", squash=(1.0, 1.0, 0.8))
        ft.into(Part("foot_" + tag, "foot_" + tag, line=0.6))
        toe = C.join(C.stroke([(-0.115, 0.055, 0.0), (-0.060, 0.052, 0.040), (0.040, 0.048, 0.040), (0.140, 0.040, 0.034), (0.230, 0.050, 0.028), (0.292, 0.096, 0.020), (0.300, 0.156, 0.014), (0.262, 0.194, 0.009), (0.226, 0.176, 0.0)]),
                     C.stroke([(-0.070, 0.070, 0.030), (-0.105, 0.118, 0.016), (-0.150, 0.150, 0.0)]))
        tho2 = C.join(C.drop(0.020, 0.048, -0.050, 0.052, 0.017), C.drop(0.130, 0.042, 0.070, 0.046, 0.016))
        floor = lambda f: (lambda x, y: C.np.maximum(f(x, y), 0.008 - y))
        shoe = Part("shoe_" + tag, "foot_" + tag, line=0.5, ao=0.5, sharp=70.0)
        for sd in (1, -1):                                # the outline of the shoe, twice: one plate on each side of the foot
            pl3 = lambda x, y, h, sd=sd, X=X: V(X + sd * (0.0605 - 0.046 * smooth(0.14, 0.27, x) - 0.010 * smooth(0.0, -0.10, x) + h), x, y)
            hide(shoe, C.cut(floor(toe), tho2), (-0.17, 0.33, -0.01, 0.22), pl3, 0.011, "amber", rim="ox_dk", step=0.0038, bend=0.06, tol=0.0016)
        sole = Part("sole_" + tag, "foot_" + tag, line=0.0)

    # ======================================================== CAPE: two hinged wings of plates, open over the sun
    # Left: the hero's chains cape_3 (inside) and cape_2 (outside). Right: cape_4 and cape_1, which the rig
    # script makes swing as the mirror image of those two (their own place on the hero is somewhere else).
    H.group("back")

    def column(name, bones, top, nrm, widths, tail, cols, turn, mir):
        zs = [top.z, J[bones[1]].z, J[bones[2]].z]
        n = V(-nrm.x, nrm.y, nrm.z) if mir else nrm
        o = V(-top.x, top.y, top.z) if mir else top
        down = V(sin(turn) * (-1 if not mir else 1), 0, -cos(turn))
        for i in range(3):
            z0 = zs[i]
            z1 = zs[i + 1] if i < 2 else tail
            a = o + down * ((top.z - z0) / cos(turn)) + n * (-0.016 * i) + n * 0.0
            L = (z0 - z1) / cos(turn)
            sh, ho = link(widths[i], widths[i + 1], L + 0.012) if i < 2 else tip(widths[i], widths[i + 1], L)
            if mir:
                sh, ho = C.flip(sh), C.flip(ho)
            pl4 = flat(a, n, up=-down)
            m = cols
            p = (double if len(cols) > 1 else single)("%s_%d" % (name, i), bones_w(bones[i]), sh, ho, (-0.20, 0.20, -L * 1.06 - 0.05, 0.06), pl4, mats=m, inset=0.015, th=0.009, ao=0.3)
            rivet(p, pl4, 0, 0, 0.016, 0.019)
    bones_w = lambda b: b
    for mir, inner, outer in ((False, "cape_3", "cape_2"), (True, "cape_4", "cape_1")):
        ref_i, ref_o = ("cape_3", "cape_2")
        # (the right side hangs on its own bones but at the heights of the left: see `heights`)
        save = {k: J[k] for k in J}
        if mir:
            for a, b in ((inner, ref_i), (outer, ref_o)):
                for s_ in "bc":
                    J[a + s_] = V(-save[b + s_].x, save[b + s_].y, save[b + s_].z)
        column("capeI" + ("R" if mir else "L"), [inner + s_ for s_ in "abc"], V(-0.185, -0.118, 1.515), V(-0.28, -1, 0.05), (0.135, 0.185, 0.215, 0.215), 0.560, ("ox", "amber"), 0.02, mir)
        column("capeO" + ("R" if mir else "L"), [outer + s_ for s_ in "abc"], V(-0.262, -0.050, 1.500), V(-0.80, -1, 0.10), (0.115, 0.155, 0.175, 0.185), 0.740, ("ox",), 0.16, mir)
        for k in save:
            J[k] = save[k]

    # ======================================================== TAILS under the belt
    H.group("cloth")
    for k, (nm, x, y, yaw, w, tail) in enumerate((("tail_1", -0.172, -0.030, -1.05, 0.120, 0.600), ("tail_2", -0.082, -0.128, -0.22, 0.140, 0.350),
                                                       ("tail_3", 0.082, -0.128, 0.22, 0.140, 0.320), ("tail_4", 0.172, -0.030, 1.05, 0.120, 0.630))):
        nrm = V(sin(yaw), -cos(yaw), 0.16)
        zs = [1.035, J[nm + "b"].z, J[nm + "c"].z, tail]
        dn = V(nrm.x * 0.16, nrm.y * 0.16, -1).normalized()
        for i in range(3):
            o_ = V(x, y, zs[0]) + dn * ((zs[0] - zs[i]) / -dn.z) - nrm * 0.014 * i
            L = (zs[i] - zs[i + 1]) / -dn.z
            sh, ho = link(w * (1 + 0.16 * i), w * (1.16 + 0.16 * i), L + 0.012) if i < 2 else tip(w * 1.32, w * 1.36, L)
            if k > 1:
                sh, ho = C.flip(sh), C.flip(ho)
            pl5 = flat(o_, nrm, up=-dn)
            p = (double if i == 2 else single)("%s_%d" % (nm, i), nm + "abc"[i], sh, ho, (-0.16, 0.16, -L * 1.06 - 0.05, 0.06), pl5, th=0.009, ao=0.35)
            rivet(p, pl5, 0, 0, 0.016, 0.017)
    # the ticket stubs at the right hip, one for every show they have walked out of
    for nm, ln, w, m, dy in (("sash_1", 0.44, 0.080, "ivory", 0.07), ("sash_2", 0.34, 0.072, "amber_lt", 0.0)):
        A, B = J[nm + "a"], J[nm + "b"]
        for bn, a, b in ((nm + "a", A, B), (nm + "b", B, B + (B - A).normalized() * (ln - (B - A).length))):
            d = b - a
            L = d.length
            r = w * 0.5
            o = C.cut(C.blob(sym([(0, 0.014), (r, 0.014, 1), (r, -L + 0.006, 1), (0, -L + 0.006)])), C.mirror(C.disc(r, -L * 0.5, 0.011)), C.disc(0, 0.0, 0.008))
            hh = C.join(C.star(0, -L * 0.5, 0.010, 0.024, 5, pi / 2), C.both(C.diamond(0, -L * 0.82, 0.018, 0.010), C.disc(0, -L * 0.82, 0.05)))
            pp = Part("ticket_" + bn, bn, line=0.4, ao=0.3, sharp=70.0)
            hide(pp, C.cut(o, hh), (-r - 0.01, r + 0.01, -L - 0.02, 0.03), flat(a, V(1, 0.25, 0.1), up=-d), 0.007, m, rim="ox", step=0.0036)

    # The shadow: the plates as single sheets with their holes (so the light falls through them on the
    # ground as well) and the body thinned out. The rods and the rays move: they cast their own (rig.gd).
    make = H.finish

    def finish(name, out_):
        if "--count" in sys.argv:
            for p in sorted(Part.all, key=lambda p: -sum(len(f.verts) - 2 for f in p.bm.faces)):
                print("PART %-16s %6d tris" % (p.name, sum(len(f.verts) - 2 for f in p.bm.faces)))
        solid = []
        for p in Part.all:
            if p.name in ("torso", "head") or p.name[:-1] in ("arm_", "leg_", "foot_", "palm_"):
                me = bpy.data.meshes.new("s")
                p.bm.to_mesh(me)
                solid.append((p.name, p.wfn, p.scale, me))
        r = make(name, out_)
        old = bpy.data.objects[name + "_Shadow"]
        rig = [md.object for md in old.modifiers if md.type == 'ARMATURE'][0]
        mat, parent = old.data.materials[0], old.parent
        bpy.data.objects.remove(old)
        names = {n for n, _, _ in H.Rig.bones}
        obs = []
        for nm, wfn, scale, me in solid:
            q = Part("cast_" + nm, wfn, scale=scale)
            q.add_mesh(me)
            ob = q.finish(names)
            bpy.context.view_layer.update()
            md = ob.modifiers.new("dec", 'DECIMATE')
            md.ratio = min(1.0, (360 if nm == "torso" else 170) / max(1, sum(len(f.vertices) - 2 for f in ob.data.polygons)))
            H._apply_keep_groups(ob)
            obs.append(ob)
        for nm, wfn, scale, loops, place, h in CAST:
            cu = bpy.data.curves.new("c", 'CURVE')
            cu.dimensions = '2D'
            cu.fill_mode = 'FRONT'
            for lp in loops:
                sp = cu.splines.new('POLY')
                sp.points.add(len(lp) - 1)
                for pt, (x, y) in zip(sp.points, lp):
                    pt.co = (x, y, 0.0, 1.0)
                sp.use_cyclic_u = True
            co = bpy.data.objects.new("c", cu)
            bpy.context.scene.collection.objects.link(co)
            me = bpy.data.meshes.new_from_object(co.evaluated_get(bpy.context.evaluated_depsgraph_get()))
            bpy.data.objects.remove(co)
            bm = bmesh.new()
            bm.from_mesh(me)
            for uv in list(bm.loops.layers.uv):
                bm.loops.layers.uv.remove(uv)
            for v in bm.verts:
                v.co = place(v.co.x, v.co.y, h)
            q = Part("cast_" + nm, wfn, scale=scale)
            q.merge(bm, recalc=False)
            obs.append(q.finish(names))
        bpy.ops.object.select_all(action='DESELECT')
        for ob in obs:
            ob.select_set(True)
        bpy.context.view_layer.objects.active = obs[0]
        bpy.ops.object.join()
        sh = bpy.context.view_layer.objects.active
        sh.select_set(False)
        for at_ in [a_.name for a_ in sh.data.attributes if a_.name in ("Col", "dark", "vary", "edgek", "grp")]:
            sh.data.attributes.remove(sh.data.attributes[at_])
        sh.data.materials.clear()
        sh.data.materials.append(mat)
        H.limit_influences(sh)
        sh.name = sh.data.name = name + "_Shadow"
        # (single sheets: rig.gd turns culling off for them, the sun may stand on either side)
        sh.parent = parent
        sh.modifiers.new("Armature", 'ARMATURE').object = rig
        print("SHADOW: %d tris" % sum(len(f.vertices) - 2 for f in sh.data.polygons))
        return r
    H.finish = finish
    arm = S.finish("shadow_play")
    H.finish = make
    return arm


if __name__ == "__main__":
    build()

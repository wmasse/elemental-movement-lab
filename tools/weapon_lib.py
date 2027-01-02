# Shared kit for the weapon build scripts (tools/weapon_<id>_build.py), on top of hero_lib.
#
# A weapon is a side profile first: that is how it is seen in the hand, so most pieces are
# outlines drawn in the (y, z) plane and given a width. Round things are lathed along y.
# Every piece hangs on a bone ("root" or a moving part); scripts/looks/weapons/weapon_view.gd
# moves the bones. Bones without geometry mark places: muzzle, eject, support (the left hand).
#
# Space (Blender): x = right, y = where it shoots, z = up, metres, the middle of the grip at the
# origin. The glTF export turns that into Godot's x right, y up, -z forward.
#
# Materials, the same five on every weapon so they read as one family:
#   steel  pale blued metal: what moves (slides, bolts, barrels)
#   frame  dark indigo lacquer: what holds it together
#   bone   warm cream: what a hand touches
#   brass  fittings, muzzles, sights
#   glass  the ink, in the player's colour (coloured by weapon_view.gd)
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import hero_lib as H
from hero_lib import V, mi, bmesh

PAL = {"steel": "#aeb6cc", "frame": "#3b3654", "bone": "#efe0c2", "brass": "#dba046",
       "glass": "#38a3e8", "dark": "#1d1a2b"}
OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "assets", "weapons")
LIMIT_KB = 400


def start(bones):
    """bones: [(name, (x, y, z), parent or None), ...]; "root" is made here, at the grip."""
    H.reset()
    H.make_materials(PAL)
    H.group("gun")
    H.Rig.bone("root", V(0, 0, 0), None)
    for name, at, parent in bones:
        H.Rig.bone(name, V(*at), parent or "root")
    # the kit's occlusion is measured for people (30 cm); a weapon's nooks are smaller
    if not hasattr(H, "_people_ao"):
        H._people_ao = H.bake_ao
    H.bake_ao = lambda me: H._people_ao(me, dist=0.07, power=1.4)


def part(bone="root", hard=0.0, line=0.5, edge=None):
    return H.Part("p%d" % len(H.Part.all), bone, line=line, hard=hard, edge=edge)


def prism(p, outline, hw, mat, x=0.0, taper=None):
    """Side profile [(y, z), ...] given a width of 2 * hw round x. taper(y, z) -> factor on hw."""
    bm = bmesh.new()
    sides = []
    for s in (-1.0, 1.0):
        sides.append([bm.verts.new(V(x + s * hw * (taper(y, z) if taper else 1.0), y, z)) for y, z in outline])
    bm.faces.new(sides[0])
    bm.faces.new(sides[1][::-1])
    n = len(outline)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((sides[0][i], sides[1][i], sides[1][j], sides[0][j]))
    for f in bm.faces:
        f.material_index = mi(mat)
    p.merge(bm)


def box(p, c, size, mat):
    """c = centre, size = full (x, y, z)."""
    hy, hz = size[1] / 2, size[2] / 2
    prism(p, [(c[1] - hy, c[2] - hz), (c[1] + hy, c[2] - hz), (c[1] + hy, c[2] + hz), (c[1] - hy, c[2] + hz)],
          size[0] / 2, mat, x=c[0])


def strip(p, pts, th, hw, mat):
    """A flat bar bent along a path in the side view (trigger guards, skeleton stocks)."""
    left, right = [], []
    for i, (y, z) in enumerate(pts):
        a, b = pts[max(i - 1, 0)], pts[min(i + 1, len(pts) - 1)]
        dy, dz = b[0] - a[0], b[1] - a[1]
        ln = max(math.hypot(dy, dz), 1e-6)
        left.append((y - dz / ln * th / 2, z + dy / ln * th / 2))
        right.append((y + dz / ln * th / 2, z - dy / ln * th / 2))
    prism(p, left + right[::-1], hw, mat)


def lathe(p, prof, mat, x=0.0, z=0.0, sides=14, turn=0.0, axis="y"):
    """Round piece. prof = [(along, radius), ...] or [(along, radius, material of the step that ends here)].
    Both ends are capped. axis "y" = along the barrel, "z" = upright (then x, z are the x and y of its middle)."""
    bm = bmesh.new()
    rings = []
    for s in prof:
        ring = []
        for k in range(sides):
            a = 2 * math.pi * k / sides + turn
            u, w = s[1] * math.cos(a), s[1] * math.sin(a)
            ring.append(bm.verts.new(V(x + u, s[0], z + w) if axis == "y" else V(x + u, z + w, s[0])))
        rings.append(ring)
    for i in range(1, len(rings)):
        m = mi(prof[i][2] if len(prof[i]) > 2 else mat)
        for k in range(sides):
            j = (k + 1) % sides
            bm.faces.new((rings[i - 1][k], rings[i - 1][j], rings[i][j], rings[i][k])).material_index = m
    bm.faces.new(rings[0]).material_index = mi(mat)
    bm.faces.new(rings[-1][::-1]).material_index = mi(prof[-1][2] if len(prof[-1]) > 2 else mat)
    p.merge(bm)


def vial(bone, y0, y1, r, z, x=0.0, collar="brass", sides=14, mid=True):
    """A glass tank of ink lying along the barrel, held by a collar at each end."""
    g = part(bone, edge=0.0)
    lathe(g, [(y0 + 0.004, r * 0.8), (y0 + 0.008, r), (y1 - 0.008, r), (y1 - 0.004, r * 0.8)], "glass", x=x, z=z, sides=sides)
    c = part(bone)
    w = 0.012
    for y in ([y0, y1 - w] + ([(y0 + y1 - w) / 2] if mid else [])):
        k = r + (0.003 if y in (y0, y1 - w) else 0.0018)
        lathe(c, [(y, k), (y + w, k)], collar, x=x, z=z, sides=sides)


def trigger(y=0.045, z=0.040, guard=None):
    """The blade on its own bone ("trigger"), and the guard round it."""
    t = part("trigger")
    strip(t, [(y, z + 0.006), (y + 0.004, z - 0.010), (y - 0.002, z - 0.026)], 0.007, 0.005, "brass")
    g = part()
    strip(g, guard or [(y + 0.030, z + 0.004), (y + 0.028, z - 0.022), (y + 0.012, z - 0.038), (y - 0.018, z - 0.036), (y - 0.030, z - 0.022)],
          0.006, 0.008, "frame")


def finish(wid, views=None, target=None):
    out = os.path.join(OUT, wid + ".glb")
    H.finish(wid.capitalize(), out, shadow=True, shadow_tris=420)
    kb = os.path.getsize(out) / 1024.0
    print("WEAPON %s: %.0f KB%s" % (wid, kb, "" if kb <= LIMIT_KB else "  OVER THE LIMIT OF %d KB" % LIMIT_KB))
    if "--preview" in sys.argv:
        folder = sys.argv[sys.argv.index("--preview") + 1]
        os.makedirs(folder, exist_ok=True)
        H.render_previews(folder, wid, views=views or {"right": (2.6, 0.12, 0.10), "left": (-2.6, 0.12, 0.10),
                          "shoulder": (0.55, -1.9, 0.75), "front": (1.1, 2.2, 0.5)},
                          res=(900, 560), target=V(*(target or (0, 0.08, 0.05))), lens=100)
    return kb

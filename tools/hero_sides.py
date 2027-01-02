"""Keeps a hero's two legs from being welded to each other.

hero_lib.finish() welds the outline hull (and, more coarsely, the shadow caster) by distance. Where
the legs touch at rest, a welded vertex ended up shared by both: as soon as the feet parted, its
triangles stretched into a dark wedge from one boot to the other. Called just before H.finish(),
this holds every leg vertex on its own side of the middle, a hair (2.2 mm) away from it.
Model nothing that reaches far over the middle: it would be pressed flat against it."""
from hero_lib import Part, Rig

LEG = ("thigh", "shin", "foot", "toe", "leg_")
GAP = 0.0022


def keep_apart(gap=GAP):
    side = {}
    for name, head, _ in Rig.bones:
        if name.startswith(LEG) and name[-2:] in ("_L", "_R") and abs(head.x) > 0.01:
            side[name] = 1.0 if head.x > 0.0 else -1.0
    moved, far = 0, {}
    for p in Part.all:
        for v in p.bm.verts:
            if abs(v.co.x) > 0.05:
                continue
            lean = sum(x * side.get(bn, 0.0) for bn, x in p.wfn(v.co).items())
            if abs(lean) < 0.5:
                continue
            s = 1.0 if lean > 0.0 else -1.0
            over = gap - v.co.x * s
            if over > 0.0:
                v.co.x = gap * s
                moved += 1
                far[p.name] = max(far.get(p.name, 0.0), over)
    print("BUILD legs kept apart: %d vertices, most: %s" % (moved, ", ".join(
        "%s %.0f mm" % (n, 1000 * d) for n, d in sorted(far.items(), key=lambda kv: -kv[1])[:5])))

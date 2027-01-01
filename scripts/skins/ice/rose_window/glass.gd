extends RefCounted
## "Rose Window": the panes of the window behind her head, as one mesh for the wheel and one for the heart.
## The stone round them comes from tools/skin_rose_window_build.py: PETAL, ROUND and FOIL are the same
## numbers as there, so change both.

const PETAL := [0.196, 0.340, 13.2]      # twelve: inner radius, point, half width in degrees
const ROUND := [0.326, 0.0200]           # twelve: how far out, radius
const FOIL := [0.060, 0.166, 26.5]       # six

const COBALT := Color(0.10, 0.34, 0.98)
const VIOLET := Color(0.50, 0.24, 0.96)
const CYAN := Color(0.22, 0.78, 1.0)
const ROSE := Color(0.98, 0.25, 0.52)
const GOLD := Color(1.0, 0.76, 0.26)
const CLEAR := Color(0.78, 0.96, 1.0)

static var _wheel: ArrayMesh
static var _heart: ArrayMesh


static func wheel() -> ArrayMesh:
	if _wheel == null:
		var st := _begin()
		for k in 12:
			var a := TAU * k / 12.0
			var o := float(k) / 12.0
			# clear at the foot, its own colour, a rose or a clear point
			_petal(st, PETAL, a, o, [CLEAR, [COBALT, CYAN, VIOLET][k % 3], ROSE if k % 3 == 1 else (CYAN if k % 3 == 0 else COBALT)])
			var b := a + PI / 12.0
			_disc(st, Vector2(sin(b), cos(b)) * ROUND[0], ROUND[1], ROSE if k % 2 == 0 else GOLD, o)
		_wheel = st.commit()
	return _wheel


static func heart() -> ArrayMesh:
	if _heart == null:
		var st := _begin()
		for k in 6:
			_petal(st, FOIL, TAU * k / 6.0, float(k) / 6.0, [GOLD, ROSE if k % 2 == 0 else CYAN, VIOLET if k % 2 == 0 else CLEAR])
		_heart = st.commit()
	return _heart


static func _begin() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_custom_format(0, SurfaceTool.CUSTOM_RGBA_FLOAT)
	return st


static func _petal(st: SurfaceTool, d: Array, at: float, ord: float, cols: Array) -> void:
	var r0: float = d[0]
	var r1: float = d[1]
	var half := deg_to_rad(d[2])
	var sp := lerpf(r0, r1, 0.52)
	var w := func(r: float) -> float: return half * (1.0 - pow(clampf((r - sp) / (r1 - sp), 0.0, 1.0), 1.8))
	# foot, body and point; the body is split down the middle into a light and a dark half, like a cut stone
	var cuts := [r0 + 0.003, lerpf(r0, r1, 0.17), lerpf(r0, r1, 0.74), r1 - 0.004]
	for i in 3:
		for half_s in ([-1.0, 1.0] if i == 1 else [0.0]):
			var pts: Array = []
			for s in [-1.0, 1.0]:
				for q in 5:
					var f := q / 4.0 if s < 0.0 else 1.0 - q / 4.0
					var r := lerpf(cuts[i] + 0.0015, cuts[i + 1] - 0.0015, f)
					var wide := maxf(w.call(r) - 0.006 / r, 0.0)
					var x: float = s * wide if half_s == 0.0 else (half_s * wide if s == half_s else half_s * 0.0012 / r)
					pts.append(Vector2(sin(at + x), cos(at + x)) * r)
			var c: Color = cols[i]
			_fan(st, pts, c.lightened(0.16) if half_s < 0.0 else (c.darkened(0.14) if half_s > 0.0 else c), ord)


static func _disc(st: SurfaceTool, c: Vector2, r: float, col: Color, ord: float) -> void:
	var pts: Array = []
	for i in 10:
		pts.append(c + Vector2(cos(TAU * i / 10.0), sin(TAU * i / 10.0)) * (r - 0.002))
	_fan(st, pts, col, ord)


static func _fan(st: SurfaceTool, pts: Array, col: Color, ord: float) -> void:
	var c := Vector2.ZERO
	for p in pts:
		c += p
	c /= pts.size()
	var lin := col.srgb_to_linear()
	var rnd := fposmod(sin(c.x * 127.1 + c.y * 311.7) * 4375.85, 1.0)
	for i in pts.size():
		for v in [[c, 1.0], [pts[i], 0.0], [pts[(i + 1) % pts.size()], 0.0]]:
			st.set_color(lin)
			st.set_uv(Vector2(v[1], ord))
			st.set_custom(0, Color(c.x, c.y, 0.0, rnd))
			st.add_vertex(Vector3(v[0].x, v[0].y, 0.0))

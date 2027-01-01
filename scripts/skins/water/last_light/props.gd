extends RefCounted
## "Last Light": the loose things its effects are made of. Meshes are made once and shared.

const Figure = preload("res://scripts/characters/figure.gd")
const GLB := "res://assets/skins/last_light/props.glb"
const LOOK := {
	"rock": {"gloss": 0.25, "gloss_size": 0.06, "gloss_color": Color(0.7, 0.95, 0.95)},
	"rock_wet": {"gloss": 0.5, "gloss_size": 0.09, "gloss_color": Color(0.6, 0.95, 0.92)},
	"iron": {"gloss": 0.5, "gloss_size": 0.08, "gloss_color": Color(0.75, 0.9, 1.0), "metal": 0.5},
	"brass": {"glow": 0.16, "gloss": 0.7, "gloss_size": 0.1, "gloss_color": Color(1.0, 0.96, 0.75), "metal": 0.7},
	"barn": {"glow": 0.15},
}

static var _meshes := {}


## A fresh node showing one mesh of props.glb ("anchor", "reef") in the painted materials.
static func node(what: String) -> Node3D:
	var all := Figure.load_glb(GLB)
	Figure.dress(all, LOOK, {"fig": false})
	var out := Node3D.new()
	for n in all.find_children("*", "MeshInstance3D", true, false):
		if String(n.name).begins_with(what):
			n.get_parent().remove_child(n)
			n.owner = null
			n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			out.add_child(n)
	all.free()
	return out


## One link of the chain, along z, a little longer than the step between links.
static func link_mesh() -> ArrayMesh:
	if _meshes.has("link"):
		return _meshes["link"]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ln := 0.54
	var w := 0.30
	var r := 0.050
	var at := func(i: int, k: int) -> Array:
		var a := TAU * i / 14.0
		var b := TAU * k / 6.0
		var c := Vector3(sin(a) * w * 0.5, 0.0, cos(a) * w * 0.5 + (1.0 if cos(a) > 0.0 else -1.0) * (ln - w) * 0.5)
		var n := Vector3(sin(a), 0.0, cos(a)) * cos(b) + Vector3.UP * sin(b)
		return [c + n * r, n]
	for i in 14:
		for k in 6:
			_quad(st, at.call(i, k), at.call(i + 1, k), at.call(i + 1, k + 1), at.call(i, k + 1), 0.0)
	_meshes["link"] = st.commit()
	return _meshes["link"]


## One length of kelp: stem, two ruffled leaves, a float.
static func weed_mesh() -> ArrayMesh:
	if _meshes.has("weed"):
		return _meshes["weed"]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var stem := func(i: int, k: int) -> Array:
		var b := TAU * k / 6.0
		var n := Vector3(cos(b), sin(b), 0.0)
		return [n * 0.058 + Vector3(0, 0, -0.34 + 0.17 * i), n]
	for i in 4:
		for k in 6:
			_quad(st, stem.call(i, k), stem.call(i + 1, k), stem.call(i + 1, k + 1), stem.call(i, k + 1), 0.0)
	for side in [1.0, -1.0]:
		var leaf := func(i: int, j: int) -> Array:
			var u := i / 7.0
			var v := j / 2.0 * 2.0 - 1.0
			var wide := 0.155 * sin(PI * clampf(u * 0.92 + 0.08, 0.0, 1.0)) ** 0.7
			var z0 := -0.16 if side > 0.0 else 0.14
			var p := Vector3(side * (0.03 + 0.46 * u), 0.10 * sin(u * 2.6) + 0.045 * absf(v) * sin(u * 15.0 + v), z0 - 0.30 * u * u + v * wide)
			return [p, Vector3(-side * 0.25, 1.0, 0.2 * v).normalized(), Vector2((v + 1.0) * 0.5, u)]
		for i in 7:
			for j in 2:
				_quad(st, leaf.call(i, j), leaf.call(i + 1, j), leaf.call(i + 1, j + 1), leaf.call(i, j + 1), 0.5)
	var ball := func(i: int, j: int) -> Array:
		var th := PI * i / 5.0
		var ph := TAU * j / 7.0
		var n := Vector3(sin(th) * cos(ph), cos(th), sin(th) * sin(ph))
		return [Vector3(0.02, 0.135, 0.02) + n * Vector3(0.075, 0.075, 0.105), n]
	for i in 5:
		for j in 7:
			_quad(st, ball.call(i, j), ball.call(i, j + 1), ball.call(i + 1, j + 1), ball.call(i + 1, j), 1.0)
	_meshes["weed"] = st.commit()
	return _meshes["weed"]


static func _quad(st: SurfaceTool, a: Array, b: Array, c: Array, d: Array, kind: float) -> void:
	var order := [a, b, c, a, c, d]
	if ((b[0] - a[0]) as Vector3).cross(c[0] - a[0]).dot(a[1]) > 0.0:      # front faces wind clockwise
		order = [a, c, b, a, d, c]
	for v in order:
		st.set_normal(v[1])
		st.set_color(Color(kind, 0.0, 0.0))
		st.set_uv(v[2] if v.size() > 2 else Vector2.ZERO)
		st.add_vertex(v[0])

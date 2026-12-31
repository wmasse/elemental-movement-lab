extends RefCounted
## The look of the map pickups: each kind is its own SHAPE and its own COLOUR, so it can be
## told apart at a glance at speed, far away, and by colour-blind players.
##   energy      mint crystal (tall six-sided bipyramid)
##   overcharge  violet core with two crossed orbit rings
##   surge       yellow chevrons (three stacked arrowheads pointing up, readable from any side)
##   ult         pale gold eight-point star
## Solid parts use the shared wash material (so the ink pass outlines them like everything
## else); the halo and the collect burst are two small shaders in this folder. No lights.

const Style = preload("res://scripts/style/style.gd")
const DIR := "res://scripts/looks/pickups/"
const COLORS := {
	"energy": Color(0.3, 0.92, 0.62),
	"overcharge": Color(0.78, 0.36, 0.95),
	"surge": Color(1.0, 0.86, 0.22),
	"ult": Color(1.0, 0.95, 0.72),
}
const DARK := {
	"energy": Color(0.08, 0.5, 0.42),
	"overcharge": Color(0.36, 0.14, 0.62),
	"surge": Color(0.95, 0.5, 0.1),
	"ult": Color(0.98, 0.7, 0.22),
}

static var _meshes := {}
static var _mats := {}
static var _shaders := {}


static func color(kind: String) -> Color:
	return COLORS.get(kind, Color.WHITE)


static func _shader(n: String) -> Shader:
	if not _shaders.has(n):
		_shaders[n] = load(DIR + n + ".gdshader")
	return _shaders[n]


static func _wash(kind: String, dark := false) -> Material:
	var key := kind + ("_d" if dark else "")
	if not _mats.has(key):
		var c: Color = DARK[kind] if dark else COLORS[kind]
		_mats[key] = Style.wash_ex(c, {"glow": 0.55, "local": true, "rim": 0.5, "variation": 0.3})
	return _mats[key]


static func halo_material(kind: String) -> ShaderMaterial:
	var key := kind + "_halo"
	if not _mats.has(key):
		var m := ShaderMaterial.new()
		m.shader = _shader("halo")
		m.set_shader_parameter("color", COLORS[kind])
		_mats[key] = m
	return _mats[key]


## The solid object, centred on its origin, about 1.6 m tall. Returns a Node3D to spin and bob.
static func build(kind: String) -> Node3D:
	var root := Node3D.new()
	match kind:
		"energy":
			_add(root, _bipyramid(6, 0.52, 0.95), _wash(kind))
			var inner := _add(root, _bipyramid(6, 0.3, 1.12), _wash(kind, true))
			inner.rotation.y = PI / 6.0
		"overcharge":
			_add(root, _bipyramid(4, 0.42, 0.58), _wash(kind))
			for i in 2:
				var tm := _torus()
				var ring := _add(root, tm, _wash(kind, true))
				ring.rotation = Vector3(deg_to_rad(62.0 if i == 0 else -62.0), 0.0, deg_to_rad(18.0 if i == 0 else -18.0))
		"surge":
			for i in 2:
				var plate := _add(root, _chevrons(), _wash(kind, i == 1))
				plate.rotation.y = PI * 0.5 * i
		"ult":
			for i in 2:
				var plate := _add(root, _star(8, 0.95, 0.42, 0.16), _wash(kind, i == 1))
				plate.rotation.y = PI * 0.5 * i
			var core := SphereMesh.new()
			core.radius = 0.34
			core.height = 0.68
			core.radial_segments = 12
			core.rings = 6
			_add(root, core, _wash(kind))
	return root


static func halo() -> MeshInstance3D:
	if not _meshes.has("quad"):
		var q := QuadMesh.new()
		q.size = Vector2.ONE
		_meshes["quad"] = q
	var mi := MeshInstance3D.new()
	mi.mesh = _meshes["quad"]
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = 8.0
	return mi


## One-shot collect burst at `pos`.
static func burst(root: Node, pos: Vector3, kind: String, size := 9.0) -> void:
	var m := ShaderMaterial.new()
	m.shader = _shader("burst")
	m.set_shader_parameter("color", COLORS[kind])
	m.set_shader_parameter("size", size)
	m.set_shader_parameter("seed", randf() * 10.0)
	var mi := halo()
	mi.material_override = m
	mi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	root.add_child(mi)
	mi.global_position = pos
	var tw := mi.create_tween()
	tw.tween_method(func(v: float): m.set_shader_parameter("t", v), 0.0, 1.0, 0.5)
	tw.tween_callback(mi.queue_free)


static func _add(root: Node3D, mesh: Mesh, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	return mi


# ---------------------------------------------------------------- meshes (built once, shared)

static func _flat(tris: PackedVector3Array) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(0, tris.size(), 3):
		var n := (tris[i + 2] - tris[i]).cross(tris[i + 1] - tris[i]).normalized()
		for k in 3:
			st.set_normal(n)
			st.add_vertex(tris[i + k])
	return st.commit()


static func _bipyramid(sides: int, radius: float, half: float) -> Mesh:
	var key := "bi%d_%.2f_%.2f" % [sides, radius, half]
	if _meshes.has(key):
		return _meshes[key]
	var t := PackedVector3Array()
	for i in sides:
		var a0 := TAU * i / sides
		var a1 := TAU * (i + 1) / sides
		var p0 := Vector3(cos(a0) * radius, 0, sin(a0) * radius)
		var p1 := Vector3(cos(a1) * radius, 0, sin(a1) * radius)
		t.append_array([Vector3(0, half, 0), p1, p0])
		t.append_array([Vector3(0, -half, 0), p0, p1])
	_meshes[key] = _flat(t)
	return _meshes[key]


static func _torus() -> Mesh:
	if not _meshes.has("torus"):
		var tm := TorusMesh.new()
		tm.inner_radius = 0.72
		tm.outer_radius = 0.9
		tm.rings = 24
		tm.ring_segments = 6
		_meshes["torus"] = tm
	return _meshes["torus"]


## A flat polygon in the XY plane given thickness along Z.
static func _extrude(poly: PackedVector2Array, depth: float, t: PackedVector3Array) -> void:
	var idx := Geometry2D.triangulate_polygon(poly)
	var h := depth * 0.5
	for i in range(0, idx.size(), 3):
		var a := poly[idx[i]]
		var b := poly[idx[i + 1]]
		var c := poly[idx[i + 2]]
		# wind both faces outward whatever the polygon's own winding
		var ccw := (b - a).cross(c - a) > 0.0
		if ccw:
			t.append_array([Vector3(a.x, a.y, h), Vector3(c.x, c.y, h), Vector3(b.x, b.y, h)])
			t.append_array([Vector3(a.x, a.y, -h), Vector3(b.x, b.y, -h), Vector3(c.x, c.y, -h)])
		else:
			t.append_array([Vector3(a.x, a.y, h), Vector3(b.x, b.y, h), Vector3(c.x, c.y, h)])
			t.append_array([Vector3(a.x, a.y, -h), Vector3(c.x, c.y, -h), Vector3(b.x, b.y, -h)])
	var area := 0.0
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		area += a.x * b.y - b.x * a.y
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		if area < 0.0:
			var sw := a
			a = b
			b = sw
		t.append_array([Vector3(a.x, a.y, h), Vector3(b.x, b.y, h), Vector3(b.x, b.y, -h)])
		t.append_array([Vector3(a.x, a.y, h), Vector3(b.x, b.y, -h), Vector3(a.x, a.y, -h)])


static func _chevrons() -> Mesh:
	if _meshes.has("chev"):
		return _meshes["chev"]
	var t := PackedVector3Array()
	for i in 3:
		var y := -0.78 + i * 0.52
		var w := 0.78 - i * 0.09
		var th := 0.3
		var rise := 0.5
		var poly := PackedVector2Array([
			Vector2(-w, y), Vector2(0, y + rise), Vector2(w, y),
			Vector2(w, y + th), Vector2(0, y + rise + th), Vector2(-w, y + th)])
		_extrude(poly, 0.16, t)
	_meshes["chev"] = _flat(t)
	return _meshes["chev"]


static func _star(points: int, r_out: float, r_in: float, depth: float) -> Mesh:
	var key := "star%d" % points
	if _meshes.has(key):
		return _meshes[key]
	var poly := PackedVector2Array()
	for i in points * 2:
		var a := TAU * i / (points * 2) + PI * 0.5
		var r := r_out if i % 2 == 0 else r_in
		if i % 4 == 2:
			r = r_out * 0.72           # every other point shorter: a compass-rose star
		poly.append(Vector2(cos(a), sin(a)) * r)
	var t := PackedVector3Array()
	_extrude(poly, depth, t)
	_meshes[key] = _flat(t)
	return _meshes[key]

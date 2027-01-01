extends Node3D
## "Thousand Folds": what her abilities draw. One node per use; it frees itself, or goes with the
## effect it hangs on.
##   jump(root, feet, vel)        a pleated fan snaps open under her feet and lets its pleats go
##   dash(root, from, dir, speed) a great envelope is thrown open ahead; three paper darts fly with her
##   updraft(visual)              a pinwheel on the ground, two more climbing, letters that fold into cranes
##   storm(cyclone)               letters circle her, fold themselves into cranes, and leave as a flock

const DIR := "res://scripts/skins/air/thousand_folds/"
const AirFx = preload("res://scripts/looks/air/air_fx.gd")
const PLEATS := 32

static var _meshes := {}

var kind := ""
var host                      # the updraft's visual or the cyclone
var mat: ShaderMaterial
var mat2: ShaderMaterial
var mat3: ShaderMaterial
var mi: Node3D
var t := 0.0
var life := 1.0
var size := 1.0
var from := Vector3.ZERO
var to := Vector3.ZERO


# ---------------------------------------------------------------- meshes (shared by everybody)

static func _tri(st: SurfaceTool, col: Color, p: Array, uv: Array, n: Array = []) -> void:
	for i in 3:
		st.set_color(col)
		st.set_uv(uv[i])
		if not n.is_empty():
			st.set_uv2(n[i])
		st.add_vertex(p[i])


## The distance-to-the-edges trick for a loose triangle: UV.x and UV.y are two of its three heights and
## the ink goes where the smaller one is near 0. Two triangles meet in a crease at their third side.
static func _leaf(st: SurfaceTool, tone: float, a: Vector3, b: Vector3, crease: Vector3, g := 0.0, stripe := 0.0) -> void:
	_tri(st, Color(tone, g, stripe), [a, b, crease], [Vector2(1, 0), Vector2(0, 0), Vector2(0.5, 1)])


## A crane: head toward +Y, span along X, wings rise toward +Z. UV2 holds the same corner on the
## flat sheet it is folded from (crane.gdshaderinc).
static func crane_mesh() -> ArrayMesh:
	if _meshes.has("crane"):
		return _meshes["crane"]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# the two wings are the two halves of the square: [folded, flat]
	for sx: float in [1.0, -1.0]:
		var a := [Vector3(0.02 * sx, 0.15, 0.00), Vector2(0.0, 0.5)]
		var m := [Vector3(0.02 * sx, 0.02, 0.09), Vector2(0.0, 0.0)]
		var b := [Vector3(0.02 * sx, -0.15, 0.00), Vector2(0.0, -0.5)]
		var tf := [Vector3(0.66 * sx, 0.10, 0.02), Vector2(0.5 * sx, 0.5)]
		var tm := [Vector3(0.72 * sx, -0.03, 0.05), Vector2(0.5 * sx, 0.0)]
		var tb := [Vector3(0.56 * sx, -0.19, 0.0), Vector2(0.5 * sx, -0.5)]
		for q: Array in [[a, tf, tm, 0.0], [a, tm, m, 0.0], [m, tm, tb, 0.25], [m, tb, b, 0.25]]:
			var p := []
			var uv := []
			var n := []
			for k in 3:
				var f: Vector2 = q[k][1]
				p.append(q[k][0])
				uv.append(Vector2(f.x + 0.5, 0.5 - f.y))
				n.append(f)
			_tri(st, Color(q[3], 1.0, 0.0), p, uv, n)
	# body, neck and tail: in the flat sheet they are its middle crease
	var F := Vector3(0, 0.15, 0.0)
	var B := Vector3(0, -0.15, 0.0)
	var K := Vector3(0, 0.0, -0.11)
	var T := Vector3(0, 0.0, 0.09)
	var N1 := Vector3(0, 0.37, 0.25)
	var bits := [
		[K, F, N1, 0.25], [F, T, N1, 0.0],                                       # neck
		[N1, Vector3(0, 0.33, 0.20), Vector3(0, 0.50, 0.16), 0.5],                # head
		[K, B, Vector3(0, -0.50, 0.22), 0.25], [B, T, Vector3(0, -0.50, 0.22), 0.5],       # tail
		[F, K, B, 0.25]]
	for b: Array in bits:
		for sx: float in [1.0, -1.0]:
			var w := 0.035 * sx
			var p := [b[0] + Vector3(w, 0, 0), b[1] + Vector3(w, 0, 0), b[2]]
			var n := []
			for k in 3:
				n.append(Vector2(0.0, clampf(p[k].y, -0.5, 0.5)))
			_tri(st, Color(b[3], 0.0, 1.0), p, [Vector2(1, 0), Vector2(0, 1), Vector2(0.55, 0.55)], n)
	var mesh := st.commit()
	mesh.custom_aabb = AABB(Vector3(-1, -1, -1), Vector3(2, 2, 2))
	_meshes["crane"] = mesh
	return mesh


static func fan_mesh() -> ArrayMesh:
	if _meshes.has("fan"):
		return _meshes["fan"]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in PLEATS:
		var h0 := float(i % 2)
		var h1 := 1.0 - h0
		for r in 4:
			var v0 := r / 4.0
			var v1 := (r + 1) / 4.0
			var q := [[i, v0, h0], [i, v1, h0], [i + 1, v1, h1], [i, v0, h0], [i + 1, v1, h1], [i + 1, v0, h1]]
			for c: Array in q:
				st.set_uv(Vector2(float(c[0]) / PLEATS, c[1]))
				st.set_uv2(Vector2(i, c[2]))
				var a := TAU * float(c[0]) / PLEATS
				st.add_vertex(Vector3(cos(a), 0, sin(a)) * lerpf(0.1, 1.0, c[1]))
	var mesh := st.commit()
	mesh.custom_aabb = AABB(Vector3(-2, -2, -2), Vector3(4, 4, 4))
	_meshes["fan"] = mesh
	return mesh


static func gate_mesh() -> ArrayMesh:
	if _meshes.has("gate"):
		return _meshes["gate"]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for s in 4:
		var c := Color(s * 0.25, 0, 0)
		# (the corners are placed by the shader; here they only give the box its size)
		_tri(st, c, [Vector3(-1, -1, 0), Vector3(1, -1, 0), Vector3(0, 1, 0)], [Vector2(0, 0), Vector2(1, 0), Vector2(0.5, 1)])
		c.g = 1.0
		_tri(st, c, [Vector3(-1, -1, 0), Vector3(1, -1, 0), Vector3(1, 1, 0)], [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1)])
		_tri(st, c, [Vector3(-1, -1, 0), Vector3(1, 1, 0), Vector3(-1, 1, 0)], [Vector2(0, 0), Vector2(1, 1), Vector2(0, 1)])
	var mesh := st.commit()
	mesh.custom_aabb = AABB(Vector3(-3, -3, -3), Vector3(6, 6, 6))
	_meshes["gate"] = mesh
	return mesh


## Flat pinwheel of radius 1 in XZ: `n` sails from `hub` outward, each a light leaf with its corner
## turned back over it.
static func pinwheel_mesh(n: int, hub: float) -> ArrayMesh:
	var key := "pin%d_%.2f" % [n, hub]
	if _meshes.has(key):
		return _meshes[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tones := [0.0, 0.5, 0.0, 0.75]
	for i in n:
		var a0 := TAU * i / n
		var a1 := TAU * (i + 1.0) / n
		var at := func(a: float, r: float, y: float) -> Vector3:
			return Vector3(cos(a) * r, y, sin(a) * r)
		var g := float(i) / n
		var root0: Vector3 = at.call(a0, hub, 0.0)
		var root1: Vector3 = at.call(a0 + (a1 - a0) * 0.55, hub, 0.0)
		var tip: Vector3 = at.call(a0 + (a1 - a0) * 0.10, 1.0, 0.02)
		var far: Vector3 = at.call(a0 + (a1 - a0) * 0.98, 0.90, 0.16)
		var back: Vector3 = at.call(a0 + (a1 - a0) * 0.86, lerpf(hub, 1.0, 0.40), 0.20)
		_leaf(st, 0.25, root0, tip, root1, g)
		_leaf(st, 0.0, tip, far, root1, g, 1.0)
		_leaf(st, tones[i % 4] if tones[i % 4] > 0.0 else 0.25, far, back, tip.lerp(far, 0.35) + Vector3(0, 0.06, 0), g)
	var mesh := st.commit()
	mesh.custom_aabb = AABB(Vector3(-1.1, -0.6, -1.1), Vector3(2.2, 1.2, 2.2))
	_meshes[key] = mesh
	return mesh


## A paper dart: nose toward -Z, 1 long.
static func dart_mesh() -> ArrayMesh:
	if _meshes.has("dart"):
		return _meshes["dart"]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var nose := Vector3(0, 0, -0.55)
	var tail := Vector3(0, 0, 0.45)
	var keel := Vector3(0, -0.16, 0.42)
	for s: float in [1.0, -1.0]:
		var tipw := Vector3(0.36 * s, 0.07, 0.45)
		var inw := Vector3(0.11 * s, 0.02, 0.45)
		_leaf(st, 0.25, nose, keel, tail)
		_leaf(st, 0.25 if s > 0.0 else 0.0, nose, tail, inw)
		_leaf(st, 0.0 if s > 0.0 else 0.25, nose, tipw, inw, 0.0, 1.0)
		_leaf(st, 0.5, tipw, inw, tipw.lerp(nose, 0.35))
	_meshes["dart"] = st.commit()
	return _meshes["dart"]


## A band standing on edge round the unit circle.
static func band_mesh(h: float) -> ArrayMesh:
	var key := "band%.3f" % h
	if not _meshes.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for i in 72:
			var u0 := i / 72.0
			var u1 := (i + 1) / 72.0
			var a := Vector3(cos(u0 * TAU), h * 0.5, sin(u0 * TAU))
			var b := Vector3(cos(u1 * TAU), h * 0.5, sin(u1 * TAU))
			var d := Vector3(0, -h, 0)
			_tri(st, Color.WHITE, [a, b, b + d], [Vector2(u0, 0), Vector2(u1, 0), Vector2(u1, 1)])
			_tri(st, Color.WHITE, [a, b + d, a + d], [Vector2(u0, 0), Vector2(u1, 1), Vector2(u0, 1)])
		_meshes[key] = st.commit()
	return _meshes[key]


## `count` cranes; where each one is, is worked out in flock.gdshader.
static func flock(count: int) -> MultiMesh:
	var key := "flock%d" % count
	if not _meshes.has(key):
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = crane_mesh()
		mm.instance_count = count
		for i in count:
			mm.set_instance_transform(i, Transform3D.IDENTITY)
			mm.set_instance_custom_data(i, Color(fposmod(i * 0.618, 1.0), 0.78 + 0.30 * fposmod(i * 0.37, 1.0),
				fposmod(i * 0.731, 1.0), 0.8 + 0.4 * fposmod(i * 0.43, 1.0)))
		_meshes[key] = mm
	return _meshes[key]


static func _mat(file: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(DIR + file + ".gdshader")
	return m


static func _node(what: String, secs: float):
	var n = load(DIR + "fx.gd").new()
	n.kind = what
	n.life = secs
	n.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	return n


static func _shape(what: String, secs: float, mesh: Mesh, file: String):
	var n = _node(what, secs)
	n.mat = _mat(file)
	n.mi = AirFx.mesh_node(mesh, n.mat)
	n.mi.extra_cull_margin = 3.0
	n.add_child(n.mi)
	return n


# ---------------------------------------------------------------- the abilities

## A pleated fan lying across `xf`'s Y axis; it opens from +Z.
static func fan(root: Node, xf: Transform3D, size_m: float, secs: float, near := 3.0):
	var n = _shape("fan", secs, fan_mesh(), "fan")
	n.size = size_m
	n.mat.set_shader_parameter("pleats", float(PLEATS))
	n.mat.set_shader_parameter("near", near)
	root.add_child(n)
	n.global_transform = xf
	n._process(0.0)
	return n


## A letter that folds itself into a crane and flies from `a` to `b`.
static func crane(root: Node, a: Vector3, b: Vector3, size_m: float, secs: float, near := 2.0):
	var n = _shape("crane", secs, crane_mesh(), "crane")
	n.size = size_m
	n.from = a
	n.to = b
	n.mat.set_shader_parameter("near", near)
	root.add_child(n)
	n._process(0.0)
	return n


static func jump(root: Node, feet: Vector3, vel: Vector3) -> void:
	var hv := Vector3(vel.x, 0, vel.z)
	var head := hv.normalized() if hv.length() > 1.0 else Vector3.FORWARD
	var right := head.cross(Vector3.UP)
	fan(root, Transform3D(Basis(right, Vector3.UP, -head), feet + Vector3(0, -0.12, 0)), 1.5, 0.75).to = Vector3.UP * 2.4
	var fx = AirFx._spawn(root, Transform3D(Basis(right, Vector3.UP, -head), feet), 0.75)
	fx.add_ring(0.5, 2.5, 0.20, 0.06, 0.5)
	for i in 5:
		var a := TAU * (i + randf() * 0.5) / 5.0
		var d := Vector3(cos(a), 0, sin(a))
		fx.add_puff(d * 0.9 + Vector3(0, -0.1, 0), d * 1.1 + Vector3(0, -0.5, 0), 0.7, 1.4, 0.05 + randf() * 0.04, 0.6)


## The same lay-out as the normal dash (see air_fx.gd): nothing long on the axis, so the chase
## camera flies through an open envelope.
static func dash(root: Node, from_at: Vector3, dir: Vector3, speed: float) -> void:
	dir = dir.normalized()
	var b: Basis = AirFx.facing(dir)
	var reach := clampf(speed * 0.42, 8.0, 14.0)
	var fx = AirFx._spawn(root, Transform3D(b, from_at), 0.9)
	load("res://scripts/gusts.gd").mark(fx, from_at, from_at + dir * reach, 2.6)      # wind for everybody
	var g = _shape("gate", 0.42, gate_mesh(), "gate")
	g.size = 1.18
	root.add_child(g)
	g.global_transform = Transform3D(b * Basis(Vector3.BACK, PI * 0.25), from_at + dir * 2.8)
	g._process(0.0)
	var a0 := randf() * 0.5 - 0.25
	for i in 3:
		var a := a0 + deg_to_rad([20.0, 160.0, 270.0][i])
		var side := b * Vector3(cos(a), sin(a) * 0.85, 0.0)
		var d = _shape("dart", 0.55 + 0.06 * i, dart_mesh(), "dart")
		d.size = 0.95
		d.from = from_at + side * 1.35 + dir * 0.8
		d.to = from_at + side * 2.3 + dir * (reach * 1.15 + 1.5 * i)
		root.add_child(d)
		d.global_transform = Transform3D(AirFx.facing(d.to - d.from) * Basis(Vector3.BACK, -side.dot(b.x) * 0.6), d.from)
		d._process(0.0)
		fx.add_streak(-1 if i == 2 else i, reach * 0.95, 0.20, Vector3(cos(a) * 1.55, sin(a) * 1.3, 0.2), a + PI * 0.5, 0.02 * i, 0.58, 1.0, 0.42, 5.0)
	for i in 5:
		var a := TAU * (i + randf()) / 5.0
		var d := Vector3(cos(a), sin(a) * 0.8, 0)
		fx.add_puff(d * 1.4 + Vector3(0, 0, -2.8 - i), d * 1.0 + Vector3(0, -0.5, -1.0), 0.8, 1.6, 0.05 + 0.03 * i, 0.6)


static func _flock_node(count: int, box: AABB, m: ShaderMaterial) -> MultiMeshInstance3D:
	var mm := MultiMeshInstance3D.new()
	mm.multimesh = flock(count)
	mm.material_override = m
	mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mm.custom_aabb = box
	return mm


static func updraft(holder: Node3D) -> void:
	var visual = holder.get_child(holder.get_child_count() - 1)      # updraft_visual.gd
	# two open pinwheels in the place of the ring gates (they keep the gates' drift and fading)
	for i in visual._hoops.size():
		var h: Dictionary = visual._hoops[i]
		if i >= 2:
			h.mi.mesh = null
			continue
		var m := _mat("pinwheel")
		m.set_shader_parameter("alpha", 0.0)
		m.set_shader_parameter("spin", 1.3 + 0.5 * i)
		h.mi.mesh = pinwheel_mesh(16, 0.66)
		h.mi.material_override = m
		h.mat = m
		h.phase = 0.15 + i * 0.5
		h.rate = 0.13
	var n = _node("column", 1e9)
	n.host = visual
	n.mat2 = _mat("flock")
	n.mat2.set_shader_parameter("radius", visual.radius * 1.02)
	n.mat2.set_shader_parameter("y0", -visual.height * 0.5 + 0.5)
	n.mat2.set_shader_parameter("y1", visual.height * 0.5)
	n.mat2.set_shader_parameter("size", 1.0)
	n.add_child(_flock_node(18, AABB(Vector3(-5, -visual.height * 0.5 - 1.0, -5), Vector3(10, visual.height + 2.0, 10)), n.mat2))
	n.mat = _mat("pinwheel")                                # the one it all comes out of
	n.mat.set_shader_parameter("spin", 2.6)
	n.mat.set_shader_parameter("near", 4.0)
	var wheel: MeshInstance3D = AirFx.mesh_node(pinwheel_mesh(8, 0.06), n.mat)
	wheel.scale = Vector3.ONE * visual.radius * 1.12
	wheel.position.y = -visual.height * 0.5 + 0.22
	n.add_child(wheel)
	visual.add_child(n)
	n._process(0.0)


static func storm(cyclone) -> void:
	# one halo becomes a strip of airmail edge turning round her knees
	var h: Dictionary = cyclone._halos[1]
	h.phase = -0.7
	var m := _mat("band")
	m.set_shader_parameter("alpha", 0.0)
	h.mi.mesh = band_mesh(0.085)
	h.mi.material_override = m
	cyclone._eye_mats.erase(h.mat)
	h.mat = m
	var n = _node("storm", 1e9)
	n.host = cyclone
	# the small ones climb the wall ...
	n.mat2 = _mat("flock")
	n.mat2.set_shader_parameter("radius", cyclone.wall_radius * 1.10)
	n.mat2.set_shader_parameter("y0", -1.9)
	n.mat2.set_shader_parameter("y1", cyclone.top_height + 1.2)
	n.mat2.set_shader_parameter("turns", 1.6)
	n.mat2.set_shader_parameter("rate", 0.13)
	n.mat2.set_shader_parameter("size", 1.05)
	n.mat2.set_shader_parameter("near", 4.5)
	n.add_child(_flock_node(24, AABB(Vector3(-16, -5, -16), Vector3(32, 18, 32)), n.mat2))
	# ... and six great ones keep her company, each from a letter as tall as she is
	n.mat3 = _mat("flock")
	n.mat3.set_shader_parameter("steady", 1.0)
	n.mat3.set_shader_parameter("folded", 0.0)
	n.mat3.set_shader_parameter("radius", cyclone.wall_radius * 1.25)
	n.mat3.set_shader_parameter("y0", -0.4)
	n.mat3.set_shader_parameter("y1", 3.6)
	n.mat3.set_shader_parameter("turns", 1.0)
	n.mat3.set_shader_parameter("rate", 0.16)
	n.mat3.set_shader_parameter("size", 2.0)
	n.mat3.set_shader_parameter("near", 5.0)
	n.add_child(_flock_node(6, AABB(Vector3(-16, -5, -16), Vector3(32, 18, 32)), n.mat3))
	cyclone.add_child(n)
	n._process(0.0)


# ---------------------------------------------------------------- every frame

static func _snap(x: float) -> float:            # quick, with a small overshoot: stiff paper
	x = clampf(x, 0.0, 1.0)
	return 1.0 - pow(1.0 - x, 3.0) * cos(x * 7.0)


func _process(delta: float) -> void:
	t += delta
	if t >= life:
		queue_free()
		return
	var k := t / life
	match kind:
		"fan":
			global_position += to * delta * (1.0 - k)            # the air she pushed off from comes up after her
			mi.scale = Vector3.ONE * size * (0.75 + 0.25 * _snap(t / 0.16))
			mat.set_shader_parameter("open", clampf(_snap(t / 0.17), 0.02, 1.0))
			mat.set_shader_parameter("loose", clampf((k - 0.42) / 0.58, 0.0, 1.0))
		"gate":
			mi.scale = Vector3.ONE * size * (0.80 + 0.20 * _snap(t / 0.10))
			mat.set_shader_parameter("open", smoothstep(0.0, 0.15, t))
			mat.set_shader_parameter("burst", smoothstep(0.60, 1.0, k))
		"dart":
			var go := 1.0 - pow(1.0 - k, 2.0)
			global_position = from.lerp(to, go)
			mi.scale = Vector3.ONE * size * smoothstep(0.0, 0.08, t) * (1.0 - 0.7 * smoothstep(0.7, 1.0, k))
			mi.rotation.z = sin(t * 11.0) * 0.25
			mat.set_shader_parameter("alpha", 1.0 - smoothstep(0.75, 1.0, k))
		"crane":
			var at := from.lerp(to, k * k * (3.0 - 2.0 * k)) + Vector3(0, 0.35 * sin(k * PI), 0)
			var ahead := (to - from).normalized()
			var flat_dir := Vector3(ahead.x, clampf(ahead.y, -0.3, 0.3), ahead.z).normalized()
			var right := flat_dir.cross(Vector3.UP).normalized()
			var bs := Basis(right, flat_dir, right.cross(flat_dir))
			var fold := smoothstep(0.10, 0.42, k)
			global_transform = Transform3D(bs * Basis(Vector3.RIGHT, (1.0 - fold) * 1.5), at)
			mi.scale = Vector3.ONE * size * smoothstep(0.0, 0.08, k) * (1.0 - smoothstep(0.85, 1.0, k))
			mat.set_shader_parameter("fold", fold)
			mat.set_shader_parameter("flap", 0.25 + 0.6 * sin(t * 11.0))
		"column":
			var left := 99.0
			if is_instance_valid(host.structure) and host.structure.get("life") != null:
				left = host.structure.life
			var out := clampf(left, 0.0, 1.0)
			mat2.set_shader_parameter("clock", t + 40.0)
			mat2.set_shader_parameter("reveal", clampf(t / 0.7, 0.0, 1.0))
			mat2.set_shader_parameter("scatter", (1.0 - out) * 0.6)
			mat2.set_shader_parameter("alpha", smoothstep(0.0, 0.5, out))
			mat.set_shader_parameter("grow", clampf(_snap(t / 0.35), 0.01, 1.1) * smoothstep(0.0, 0.5, out))
			mat.set_shader_parameter("alpha", smoothstep(0.0, 0.5, out))
		"storm":
			var e: float = host._end_t
			var rise := clampf(t / 0.7, 0.0, 1.0)
			for m: ShaderMaterial in [mat2, mat3]:
				m.set_shader_parameter("clock", t + 40.0)
				m.set_shader_parameter("reveal", rise)
				m.set_shader_parameter("scatter", e)
				m.set_shader_parameter("alpha", 1.0 - smoothstep(0.55, 1.0, e))
				m.set_shader_parameter("view_clear", host._inside)
			mat3.set_shader_parameter("folded", smoothstep(0.45, 1.25, t))

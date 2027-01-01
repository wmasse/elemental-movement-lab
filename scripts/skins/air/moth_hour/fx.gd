extends Node3D
## "Moth Hour": what her abilities draw. One node per use; it frees itself, or goes with the
## effect it hangs on.
##   jump(root, feet, vel)        a moth of wing dust beats once under her feet
##   dash(root, from, dir, speed) an eye spot blinks open in the air ahead; she goes through it
##   updraft(visual)              moon rings for the ring gates, moths climbing, lamp light below
##   storm(cyclone)               wings as wide as the storm behind her, moths going round

const DIR := "res://scripts/skins/air/moth_hour/"
const AirFx = preload("res://scripts/looks/air/air_fx.gd")

# the outlines of tools/skin_moth_hour_build.py
const FORE := [Vector2(0.0, 0.035), Vector2(0.13, 0.150), Vector2(0.30, 0.255), Vector2(0.48, 0.318), Vector2(0.64, 0.322),
	Vector2(0.735, 0.270), Vector2(0.705, 0.175), Vector2(0.675, 0.080), Vector2(0.650, -0.020), Vector2(0.575, -0.105),
	Vector2(0.440, -0.130), Vector2(0.270, -0.115), Vector2(0.120, -0.075), Vector2(0.0, -0.035)]
const HIND := [Vector2(0.0, 0.030), Vector2(0.12, 0.085), Vector2(0.28, 0.110), Vector2(0.43, 0.075), Vector2(0.525, -0.020),
	Vector2(0.530, -0.140), Vector2(0.470, -0.245), Vector2(0.395, -0.320), Vector2(0.345, -0.430), Vector2(0.285, -0.500),
	Vector2(0.245, -0.420), Vector2(0.215, -0.320), Vector2(0.130, -0.225), Vector2(0.045, -0.110)]
const SPAN := 0.735           # m from the root to the tip of a wing in the mesh

static var _meshes := {}

var kind := ""
var host                      # the updraft's visual or the cyclone
var who                       # the storm's owner
var mat: ShaderMaterial       # wings / eye
var mat2: ShaderMaterial      # moths
var mat3: ShaderMaterial      # pool
var mi: Node3D
var t := 0.0
var life := 1.0
var size := 1.0


# ---------------------------------------------------------------- meshes (shared by everybody)

## A moth seen from above: span along X, head toward +Y, wings rise toward +Z (ghost.gdshader).
static func moth_mesh(fine: bool, body := true) -> ArrayMesh:
	var key := "moth%d%d" % [int(fine), int(body)]
	if _meshes.has(key):
		return _meshes[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 48 if fine else 14
	var rows: Array = [1.0, 1.35, 1.7, 2.0] if fine else [1.0, 2.0]
	for hind in [1, 0]:                          # (the forewings lie over the hind ones)
		var o: Array = HIND if hind == 1 else FORE
		var c := Vector2(0.335, -0.085) if hind == 1 else Vector2(0.430, 0.105)
		var er := 0.088 if hind == 1 else 0.078
		var off := Vector2(0.02, -0.06) if hind == 1 else Vector2(0.02, 0.06)
		var col := Color(float(hind), 0, 0)
		var z := 0.0 if hind == 1 else 0.004
		var loop: Array = []
		for i in n + 1:
			var f := fposmod(float(i) * o.size() / n, o.size())
			var k := int(f)
			var m := o.size()
			loop.append((o[k] as Vector2).cubic_interpolate(o[(k + 1) % m], o[(k - 1 + m) % m], o[(k + 2) % m], f - k))
		for sx: float in [1.0, -1.0]:
			var at := func(i: int, s: float) -> Vector3:
				var d: Vector2 = (loop[i] - c).normalized()
				var p: Vector2 = c + d * er * s if s <= 1.0 else (c + d * er).lerp(loop[i], s - 1.0)
				p += off
				return Vector3(p.x * sx, p.y, z)
			for i in n:
				var u0 := float(i) / n
				var u1 := float(i + 1) / n
				_tri(st, col, [at.call(i, 0.0), at.call(i, rows[0]), at.call(i + 1, rows[0])],
					[Vector2((u0 + u1) * 0.5, 0), Vector2(u0, rows[0]), Vector2(u1, rows[0])])
				for r in rows.size() - 1:
					var a: float = rows[r]
					var b: float = rows[r + 1]
					_tri(st, col, [at.call(i, a), at.call(i, b), at.call(i + 1, b)], [Vector2(u0, a), Vector2(u0, b), Vector2(u1, b)])
					_tri(st, col, [at.call(i, a), at.call(i + 1, b), at.call(i + 1, a)], [Vector2(u0, a), Vector2(u1, b), Vector2(u1, a)])
	# the body, and two antennae
	if body:
		_moth_body(st)
	var mesh := st.commit()
	mesh.custom_aabb = AABB(Vector3(-1, -1, -1), Vector3(2, 2, 2))
	_meshes[key] = mesh
	return mesh


static func _moth_body(st: SurfaceTool) -> void:
	var bc := Color(0, 0, 1)
	var prof := [[0.20, 0.0], [0.15, 0.040], [0.05, 0.052], [-0.10, 0.042], [-0.26, 0.022], [-0.34, 0.0]]
	for k in prof.size() - 1:
		var p0 := Vector3(prof[k][1], prof[k][0], 0.008)
		var p1 := Vector3(prof[k + 1][1], prof[k + 1][0], 0.008)
		var q0 := Vector3(-p0.x, p0.y, p0.z)
		var q1 := Vector3(-p1.x, p1.y, p1.z)
		var uv := [Vector2(0, 1.5), Vector2(0, 1.5), Vector2(0, 1.5)]
		_tri(st, bc, [q0, q1, p1], uv)
		_tri(st, bc, [q0, p1, p0], uv)
	for sx: float in [1.0, -1.0]:
		_tri(st, bc, [Vector3(0.0, 0.17, 0.008), Vector3(0.12 * sx, 0.34, 0.008), Vector3(0.15 * sx, 0.315, 0.008)],
			[Vector2(0, 1.5), Vector2(0, 1.5), Vector2(0, 1.5)])


static func _tri(st: SurfaceTool, col: Color, p: Array, uv: Array) -> void:
	for i in 3:
		st.set_color(col)
		st.set_uv(uv[i])
		st.add_vertex(p[i])


## A band standing on edge round the unit circle (the moon ring).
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


static func quad() -> QuadMesh:
	if not _meshes.has("quad"):
		var q := QuadMesh.new()
		q.size = Vector2.ONE * 2.0
		_meshes["quad"] = q
	return _meshes["quad"]


static func plane() -> PlaneMesh:
	if not _meshes.has("plane"):
		var q := PlaneMesh.new()
		q.size = Vector2.ONE * 2.0
		_meshes["plane"] = q
	return _meshes["plane"]


## `count` small moths; where each one is, is worked out in moths.gdshader.
static func swarm(count: int) -> MultiMesh:
	var key := "swarm%d" % count
	if not _meshes.has(key):
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = moth_mesh(false)
		mm.instance_count = count
		for i in count:
			mm.set_instance_transform(i, Transform3D.IDENTITY)
			mm.set_instance_custom_data(i, Color(fposmod(i * 0.618, 1.0), 0.72 + 0.36 * fposmod(i * 0.37, 1.0),
				fposmod(i * 0.731, 1.0), 0.8 + 0.5 * fposmod(i * 0.43, 1.0)))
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


# ---------------------------------------------------------------- the abilities

## A moth drawn in dust that beats its wings and falls apart. `xf`: X = span, Y = head, Z = up.
static func ghost(root: Node, xf: Transform3D, size_m: float, secs: float, gilt := 0.0, near := 3.0, body := true):
	var n = _node("ghost", secs)
	n.size = size_m / SPAN
	n.mat = _mat("ghost")
	n.mat.set_shader_parameter("gilt", gilt)
	n.mat.set_shader_parameter("near", near)
	n.mi = AirFx.mesh_node(moth_mesh(true, body), n.mat)
	n.mi.extra_cull_margin = 3.0
	n.add_child(n.mi)
	root.add_child(n)
	n.global_transform = xf
	n._process(0.0)
	return n


## An arc of dust swept down by a wing: from above the shoulder, out, and in under the feet.
static func _arc_mesh() -> ArrayMesh:
	if not _meshes.has("arc"):
		var pts := PackedVector3Array()
		var taper := PackedFloat32Array()
		for i in 40:
			var f := i / 39.0
			var a := lerpf(deg_to_rad(62.0), deg_to_rad(-78.0), f)
			var r := lerpf(0.85, 1.25, sin(f * PI))
			pts.append(Vector3(cos(a) * r, sin(a) * r, 0.25 * f))
			taper.append(sin(PI * clampf(f * 0.9 + 0.08, 0.0, 1.0)))
		_meshes["arc"] = AirFx.ribbon_mesh(pts, false, taper)
	return _meshes["arc"]


static func jump(root: Node, feet: Vector3, vel: Vector3) -> void:
	var hv := Vector3(vel.x, 0, vel.z)
	var head := hv.normalized() if hv.length() > 1.0 else Vector3.FORWARD
	var right := head.cross(Vector3.UP)
	ghost(root, Transform3D(Basis(right, head, Vector3.UP), feet + Vector3(0, -0.15, 0)), 1.75, 0.8)
	var fx = AirFx._spawn(root, Transform3D(Basis(right, Vector3.UP, -head), feet + Vector3(0, 0.75, 0)), 0.8)
	for s: float in [1.0, -1.0]:
		for k in 2:
			var m: ShaderMaterial = AirFx.ribbon_mat(0.30 - 0.14 * k)
			var arc: MeshInstance3D = AirFx.mesh_node(_arc_mesh(), m)
			arc.transform = Transform3D(Basis.from_scale(Vector3(s, 1, 1) * (1.0 + 0.35 * k)), Vector3.ZERO)
			arc.visible = false
			fx.add_child(arc)
			fx.items.append({"type": "streak", "mi": arc, "mat": m, "delay": 0.05 * k, "life": 0.55, "alpha": 1.0})
		for k in 2:
			fx.add_puff(Vector3(s * (0.5 + 0.5 * k), -0.8, 0.1), Vector3(s * (0.7 + 0.5 * k), -0.7, 0.2), 0.7, 1.5, 0.04 * k, 0.65)


## The same lay-out as the normal dash (see air_fx.gd): nothing long on the axis, so the
## chase camera flies through an open eye.
static func dash(root: Node, from: Vector3, dir: Vector3, speed: float) -> void:
	dir = dir.normalized()
	var b: Basis = AirFx.facing(dir)
	var reach := clampf(speed * 0.42, 8.0, 14.0)
	var fx = AirFx._spawn(root, Transform3D(b, from), 0.9)
	load("res://scripts/gusts.gd").mark(fx, from, from + dir * reach, 2.6)      # wind for everybody
	var eye = _node("eye", 0.34)
	eye.size = 1.8
	eye.mat = _mat("blink")
	eye.mi = AirFx.mesh_node(quad(), eye.mat)
	eye.add_child(eye.mi)
	root.add_child(eye)
	eye.global_transform = Transform3D(b, from + dir * 2.8)
	eye._process(0.0)
	# the shape she was in, left hanging where she left: wings up and back
	ghost(root, Transform3D(Basis(b.x, dir, b.y), from), 1.35, 0.55, 1.0, 5.0)
	var a0 := randf() * TAU
	for i in 4:
		var a := a0 + TAU * (i + randf() * 0.35) / 4.0
		var rad := 1.7 + randf() * 0.7
		fx.add_streak(i % 3, reach * (0.75 + randf() * 0.3), 0.20, Vector3(cos(a) * rad, sin(a) * rad, 0.4),
			a + PI * 0.5, i * 0.03, 0.55 + randf() * 0.1, 1.0, 0.42, 5.0)
	for i in 5:
		var a := TAU * (i + randf()) / 5.0
		var d := Vector3(cos(a), sin(a) * 0.8, 0)
		fx.add_puff(d * 1.5 + Vector3(0, 0, -2.8 - i), d * 0.9 + Vector3(0, -0.5, -1.0), 0.7, 1.4, 0.03 * i, 0.6)


static func updraft(holder: Node3D) -> void:
	var visual = holder.get_child(holder.get_child_count() - 1)      # updraft_visual.gd
	# two moon rings in the place of the ring gates (they keep the gates' drift and fading)
	for i in visual._hoops.size():
		var h: Dictionary = visual._hoops[i]
		if i >= 2:
			h.mi.mesh = null
			continue
		var m := _mat("moonring")
		m.set_shader_parameter("alpha", 0.0)
		m.set_shader_parameter("aspect", TAU / 0.20)
		m.set_shader_parameter("moons", 16.0)
		h.mi.mesh = band_mesh(0.20)
		h.mi.material_override = m
		h.mat = m
		h.phase = i * 0.5
		h.rate = 0.14
	var n = _node("column", 1e9)
	n.host = visual
	n.mat2 = _mat("moths")
	n.mat2.set_shader_parameter("radius", visual.radius * 0.95)
	n.mat2.set_shader_parameter("y0", -visual.height * 0.5 + 0.4)
	n.mat2.set_shader_parameter("y1", visual.height * 0.5)
	n.mat2.set_shader_parameter("size", 0.62)
	var mm := MultiMeshInstance3D.new()
	mm.multimesh = swarm(22)
	mm.material_override = n.mat2
	mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mm.custom_aabb = AABB(Vector3(-5, -visual.height * 0.5 - 1.0, -5), Vector3(10, visual.height + 2.0, 10))
	n.add_child(mm)
	n.mat3 = _mat("pool")
	var pool: MeshInstance3D = AirFx.mesh_node(plane(), n.mat3)
	pool.scale = Vector3.ONE * visual.radius * 1.35
	pool.position.y = -visual.height * 0.5 + 0.09
	n.add_child(pool)
	visual.add_child(n)
	n._process(0.0)


static func storm(cyclone) -> void:
	# one halo is a moon ring, turning round her knees (at the height of the face it would hide it)
	var h: Dictionary = cyclone._halos[1]
	h.phase = -0.7
	var m := _mat("moonring")
	m.set_shader_parameter("alpha", 0.0)
	m.set_shader_parameter("aspect", TAU / 0.10)
	m.set_shader_parameter("moons", 24.0)
	m.set_shader_parameter("near", 4.5)
	h.mi.mesh = band_mesh(0.10)
	h.mi.material_override = m
	cyclone._eye_mats.erase(h.mat)
	h.mat = m
	var n = _node("storm", 1e9)
	n.host = cyclone
	n.mat2 = _mat("moths")
	n.mat2.set_shader_parameter("radius", cyclone.wall_radius * 1.08)
	n.mat2.set_shader_parameter("y0", -1.8)
	n.mat2.set_shader_parameter("y1", cyclone.top_height + 0.8)
	n.mat2.set_shader_parameter("turns", 1.5)
	n.mat2.set_shader_parameter("size", 0.66)
	n.mat2.set_shader_parameter("near", 6.0)
	var mm := MultiMeshInstance3D.new()
	mm.multimesh = swarm(26)
	mm.material_override = n.mat2
	mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mm.custom_aabb = AABB(Vector3(-8, -4, -8), Vector3(16, 14, 16))
	n.add_child(mm)
	n.mat = _mat("ghost")
	n.mat.render_priority = -1
	n.mat.set_shader_parameter("erode", 1.0)
	n.mat.set_shader_parameter("fill", 0.42)
	n.mat.set_shader_parameter("near", 7.0)
	n.mat.set_shader_parameter("grains", 90.0)
	n.size = cyclone.wall_radius * 1.45 / SPAN
	n.mi = AirFx.mesh_node(moth_mesh(true, false), n.mat)
	n.mi.top_level = true
	n.mi.extra_cull_margin = 10.0
	n.mi.visible = false
	n.add_child(n.mi)
	cyclone.add_child(n)


# ---------------------------------------------------------------- every frame

func _process(delta: float) -> void:
	t += delta
	if t >= life:
		queue_free()
		return
	var k := t / life
	match kind:
		"ghost":
			# one beat: wings high, thrown down, and the dust stays where they stopped
			var o := 1.0 - pow(1.0 - minf(t / 0.20, 1.0), 3.0)
			mi.scale = Vector3.ONE * size * (0.55 + 0.45 * o + 0.12 * k)
			mat.set_shader_parameter("flap", lerpf(1.15, -0.30, o) + 0.10 * sin(k * 6.0))
			mat.set_shader_parameter("erode", clampf((k - 0.25) / 0.75, 0.0, 1.0))
			mat.set_shader_parameter("alpha", 1.0 - smoothstep(0.8, 1.0, k))
		"eye":
			var open := sin(PI * clampf(k * 1.08, 0.0, 1.0))
			mi.scale = Vector3.ONE * size * (0.75 + 0.35 * (1.0 - pow(1.0 - k, 3.0)))
			mat.set_shader_parameter("lid", pow(maxf(open, 0.0), 0.6))
			mat.set_shader_parameter("alpha", 1.0 - smoothstep(0.9, 1.0, k))
		"column":
			var left := 99.0
			if is_instance_valid(host.structure) and host.structure.get("life") != null:
				left = host.structure.life
			var out := clampf(left, 0.0, 1.0)
			mat2.set_shader_parameter("reveal", clampf(t / 0.7, 0.0, 1.0))
			mat2.set_shader_parameter("alpha", out)
			mat3.set_shader_parameter("alpha", out * smoothstep(0.0, 0.4, t))
		"storm":
			_storm(delta)


func _storm(delta: float) -> void:
	var e: float = host._end_t
	var inside: float = host._inside
	var rise := clampf(t / 0.7, 0.0, 1.0)
	mat2.set_shader_parameter("reveal", rise)
	mat2.set_shader_parameter("alpha", 1.0 - smoothstep(0.2, 0.9, e))
	mat2.set_shader_parameter("view_clear", inside)
	if who == null or not is_instance_valid(who):
		who = _owner()
		if who == null:
			return
	# behind her, upright, and as wide as the storm; they turn with her, slowly, and beat slowly
	var back: Vector3 = who.model.global_transform.basis.z
	back = Vector3(back.x, 0, back.z).normalized()
	var want := Basis(Vector3.UP.cross(back), Vector3.UP, back)
	var was := mi.global_transform.basis.orthonormalized()
	var b := want if not mi.visible else was.slerp(want, 1.0 - exp(-4.0 * delta))
	var grow := 1.0 - pow(1.0 - rise, 3.0)
	mi.global_transform = Transform3D(b.scaled(Vector3.ONE * size * (0.35 + 0.65 * grow) * (1.0 + 0.25 * e)),
		host.global_position + Vector3(0, 1.1, 0) + b.z * 0.9)
	mi.visible = true
	mat.set_shader_parameter("flap", -0.15 - 0.30 * sin(t * 2.6))
	mat.set_shader_parameter("erode", maxf(1.0 - rise * 1.1, clampf(e * 1.1, 0.0, 1.0)))
	mat.set_shader_parameter("alpha", lerpf(0.95, 0.50, inside) * (1.0 - smoothstep(0.8, 1.0, e)))
	mat.set_shader_parameter("view_clear", inside)


func _owner():
	var best = null
	var far := 9.0
	for c in get_tree().get_nodes_in_group("players") + host.get_parent().get_children():
		if c is CharacterBody3D and c.get("model") is Node3D:
			var d: float = c.global_position.distance_squared_to(host.global_position)
			if d < far:
				far = d
				best = c
	return best

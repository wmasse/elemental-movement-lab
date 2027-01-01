extends RefCounted
## EARTH effects, in the Line & Wash language: chunky drawn dust, hex chips, a hex-tile
## shock ring with cracks, and a dive shell. Every effect is one mesh and one node, no lights.
## Timing follows anticipation -> pop in the first quarter -> short dissipation.

const Worn = preload("res://scripts/skins/worn.gd")      # the skin these effects wear
const BITS_SHADER := "res://scripts/looks/earth/earth_bits.gdshader"
const SHOCK_SHADER := "res://scripts/looks/earth/earth_shock.gdshader"
const DIVE_SHADER := "res://scripts/looks/earth/earth_dive.gdshader"

const DUST := [Color(0.96, 0.84, 0.66), Color(0.90, 0.72, 0.60), Color(0.93, 0.78, 0.55)]
const CHIP := [Color(0.80, 0.42, 0.27), Color(0.88, 0.63, 0.31), Color(0.83, 0.52, 0.49),
	Color(0.64, 0.30, 0.22), Color(0.42, 0.62, 0.56)]

static var _mats := {}          # skin + shader -> ShaderMaterial
static var _dive_mesh: ArrayMesh
static var _plane: PlaneMesh


static func _mat(shader_path: String) -> ShaderMaterial:
	var key := Worn.tag() + "|" + shader_path
	if not _mats.has(key):
		var m := ShaderMaterial.new()
		m.shader = Worn.shader(shader_path)
		_mats[key] = m
	return _mats[key]


static func _one_of(name: String, normal: Array) -> Color:
	var a: Array = Worn.value(name, normal)
	return a[randi() % a.size()]


static func _tangents(n: Vector3) -> Array:
	var ref := Vector3.UP if absf(n.y) < 0.9 else Vector3.RIGHT
	var x := n.cross(ref).normalized()
	return [x, x.cross(n).normalized()]


static func _basis_up(n: Vector3) -> Basis:
	var t := _tangents(n)
	return Basis(t[0], n, t[0].cross(n).normalized())


# ------------------------------------------------------------------ burst pieces

static func dust(o: Vector3, travel: Vector3, size: float, life: float, delay := 0.0, spin := 0.0) -> Dictionary:
	return {"o": o, "v": travel, "size": size, "shape": 0.0, "col": _one_of("DUST", DUST),
		"grav": -0.15 * size, "spin": spin if spin != 0.0 else randf_range(-0.5, 0.5), "life": life, "delay": delay}


static func chip(o: Vector3, travel: Vector3, size: float, life: float, grav: float, delay := 0.0) -> Dictionary:
	return {"o": o, "v": travel, "size": size, "shape": 1.0, "col": _one_of("CHIP", CHIP),
		"grav": grav, "spin": randf_range(-9.0, 9.0), "life": life, "delay": delay}


## Spawn a set of pieces (see dust() / chip()) as one mesh at `origin`.
static func bits(root: Node, origin: Vector3, parts: Array) -> void:
	if parts.is_empty() or root == null:
		return
	var v := PackedVector3Array()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var col := PackedColorArray()
	var c0 := PackedFloat32Array()
	var c1 := PackedFloat32Array()
	var idx := PackedInt32Array()
	var total := 0.0
	for part in parts:
		var base := v.size()
		var rnd := randf()
		var lin: Color = part.col.srgb_to_linear()
		total = maxf(total, part.life + part.delay)
		for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			v.append(part.o)
			uv.append(corner)
			uv2.append(Vector2(part.size, part.shape))
			col.append(lin)
			c0.append_array([part.v.x, part.v.y, part.v.z, rnd])
			c1.append_array([part.grav, part.spin, part.life, part.delay])
		idx.append_array([base, base + 1, base + 2, base, base + 2, base + 3])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_TEX_UV2] = uv2
	arrays[Mesh.ARRAY_COLOR] = col
	arrays[Mesh.ARRAY_CUSTOM0] = c0
	arrays[Mesh.ARRAY_CUSTOM1] = c1
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {},
		(Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
		| (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT))
	mesh.custom_aabb = AABB(Vector3.ONE * -45.0, Vector3.ONE * 90.0)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _mat(BITS_SHADER)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	mi.set_instance_shader_parameter("t", 0.0)
	root.add_child(mi)
	mi.global_position = origin
	var tw := mi.create_tween()
	tw.tween_method(func(x: float): mi.set_instance_shader_parameter("t", x), 0.0, total, total)
	tw.tween_callback(mi.queue_free)


# ------------------------------------------------------------------ ground mark

## Hex-tile shock ring with cracks, lying on a surface with normal `n`.
static func ground_mark(root: Node, pos: Vector3, n: Vector3, radius: float, life: float, cracks := 1.0) -> void:
	if root == null:
		return
	if _plane == null:
		_plane = PlaneMesh.new()
		_plane.size = Vector2(2.0, 2.0)
	var mi := MeshInstance3D.new()
	mi.mesh = _plane
	mi.material_override = _mat(SHOCK_SHADER)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	mi.set_instance_shader_parameter("t", 0.0)
	mi.set_instance_shader_parameter("radius", radius)
	mi.set_instance_shader_parameter("seed", randf())
	mi.set_instance_shader_parameter("cracks", cracks)
	root.add_child(mi)
	var s := radius * 1.3
	mi.global_transform = Transform3D(_basis_up(n).scaled(Vector3(s, 1.0, s)), pos + n * 0.07)
	var tw := mi.create_tween()
	tw.tween_method(func(x: float): mi.set_instance_shader_parameter("t", x), 0.0, 1.0, life)
	tw.tween_callback(mi.queue_free)


# ------------------------------------------------------------------ kit moments

## The cast itself: hex chips whip from the hand to the spot, so the build reads as thrown.
static func cast(root: Node, hand: Vector3, target: Vector3) -> void:
	if Worn.effect("earth:cast", root, null, [hand, target]):
		return
	var d := target - hand
	var parts := []
	var count := 5
	for i in count:
		var k := float(i) / count
		var jitter := Vector3(randf_range(-0.5, 0.5), randf_range(-0.3, 0.6), randf_range(-0.5, 0.5)) * minf(1.0, d.length() * 0.1)
		parts.append(chip(Vector3.ZERO, d * (1.0 - k * 0.12) + jitter, randf_range(0.14, 0.24), 0.2 + k * 0.05, 0.0, k * 0.05))
	for i in 3:
		var side := Vector3(randf_range(-1, 1), randf_range(0.2, 1), randf_range(-1, 1)).normalized()
		parts.append(dust(side * 0.1, side * 0.55 + d.normalized() * 0.5, randf_range(0.22, 0.34), 0.3))
	bits(root, hand, parts)


## Where a piece erupts from a surface: cracks first, then dust rolling out along the
## surface and chips thrown up along the normal. `spread` stretches it along `along` (ramps).
static func build_burst(root: Node, pos: Vector3, n: Vector3, radius := 1.9, along := Vector3.ZERO, spread := 0.0) -> void:
	if Worn.effect("earth:build", root, null, [pos, n, radius, along, spread]):
		return
	ground_mark(root, pos + along * spread * 0.5, n, radius * 1.5 + spread * 0.25, 0.55, 0.85)
	var t := _tangents(n)
	var parts := []
	var count := 7 if spread == 0.0 else 10
	for i in count:
		var a := (i + randf() * 0.6) * TAU / count
		var out: Vector3 = t[0] * cos(a) + t[1] * sin(a)
		var o: Vector3 = out * radius * randf_range(0.7, 1.0) + n * 0.25 + along * spread * randf()
		parts.append(dust(o, out * randf_range(1.3, 2.6) + n * randf_range(0.2, 0.9),
			randf_range(0.6, 1.05), randf_range(0.5, 0.8), randf_range(0.0, 0.1)))
	for i in 8:
		var a := randf() * TAU
		var out: Vector3 = t[0] * cos(a) + t[1] * sin(a)
		var o: Vector3 = out * radius * 0.8 + along * spread * randf()
		parts.append(chip(o, n * randf_range(2.5, 5.0) + out * randf_range(1.0, 3.2),
			randf_range(0.16, 0.3), randf_range(0.5, 0.75), randf_range(3.0, 6.5), randf_range(0.02, 0.14)))
	bits(root, pos, parts)


## Slam landing: the big ring (sized to the 7 m effect radius), dust thrown outward low
## along the ground, chips popping up.
static func slam_land(root: Node, pos: Vector3, n: Vector3, radius := 7.0) -> void:
	if Worn.effect("earth:slam", root, null, [pos, n, radius]):
		return
	ground_mark(root, pos, n, radius, 0.95, 1.0)
	var t := _tangents(n)
	var parts := []
	var count := 14
	for i in count:
		var a := (i + randf() * 0.5) * TAU / count
		var out: Vector3 = t[0] * cos(a) + t[1] * sin(a)
		parts.append(dust(out * 1.2 + n * 0.4, out * randf_range(3.2, 5.2) + n * randf_range(0.1, 0.8),
			randf_range(0.8, 1.35), randf_range(0.55, 0.9), randf_range(0.0, 0.06)))
	for i in 6:
		var a := randf() * TAU
		var out: Vector3 = t[0] * cos(a) + t[1] * sin(a)
		parts.append(dust(out * 0.5 + n * 0.5, out * 1.2 + n * randf_range(1.2, 2.4), randf_range(0.7, 1.1), randf_range(0.4, 0.6)))
	for i in 14:
		var a := randf() * TAU
		var out: Vector3 = t[0] * cos(a) + t[1] * sin(a)
		parts.append(chip(out * randf_range(0.8, 3.0), n * randf_range(3.0, 6.5) + out * randf_range(1.5, 4.5),
			randf_range(0.18, 0.36), randf_range(0.55, 0.85), randf_range(4.5, 8.5), randf_range(0.0, 0.08)))
	bits(root, pos, parts)


## A piece breaking apart: dust and chips around its volume.
static func crumble_burst(root: Node, xf: Transform3D, size: Vector3) -> void:
	if Worn.effect("earth:crumble", root, null, [xf, size]):
		return
	var parts := []
	var count := 8 if size.y > 2.0 else 12
	for i in count:
		var local := Vector3(randf_range(-0.5, 0.5) * size.x, randf_range(-0.45, 0.45) * size.y, randf_range(-0.5, 0.5) * size.z)
		var out := (xf.basis * Vector3(local.x, 0.0, local.z)).normalized()
		parts.append(dust(xf.basis * local, out * randf_range(0.8, 1.8) + Vector3.UP * randf_range(-0.2, 0.6),
			randf_range(0.7, 1.2), randf_range(0.55, 0.85), randf_range(0.0, 0.22)))
		parts.append(chip(xf.basis * local, out * randf_range(1.5, 3.5) + Vector3.UP * randf_range(1.0, 3.0),
			randf_range(0.18, 0.34), randf_range(0.5, 0.8), randf_range(4.0, 8.0), randf_range(0.0, 0.15)))
	bits(root, xf.origin, parts)


# ------------------------------------------------------------------ slam dive

## Create (once) the dive shell as a child of the player. Drive it with dive_update().
static func dive_attach(p: Node3D) -> MeshInstance3D:
	if _dive_mesh == null:
		_dive_mesh = _lathe([
			Vector2(0.0, -1.9), Vector2(0.5, -1.74), Vector2(0.95, -1.42), Vector2(1.22, -0.95),
			Vector2(1.32, -0.35), Vector2(1.28, 0.4), Vector2(1.2, 1.4), Vector2(1.1, 2.6),
			Vector2(1.0, 4.0), Vector2(0.9, 5.6),
		], 0.2, 4)
	var mi := MeshInstance3D.new()
	mi.name = "EarthDive"
	mi.mesh = _dive_mesh
	mi.material_override = _mat(DIVE_SHADER)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.set_instance_shader_parameter("amount", 0.0)
	mi.visible = false
	p.add_child(mi)
	return mi


## Call every rendered frame. Returns the new `amount` (0..1) to keep between calls.
static func dive_update(mi: MeshInstance3D, active: bool, amount: float, delta: float) -> float:
	if not is_instance_valid(mi):
		return 0.0
	# Snaps on (the dive is short), snaps off the frame it lands.
	amount = minf(1.0, amount + delta * 9.0) if active else 0.0
	mi.visible = amount > 0.0
	if mi.visible:
		mi.set_instance_shader_parameter("amount", amount)
		mi.scale = Vector3(1.0, 0.75 + 0.25 * amount, 1.0)
	return amount


## Surface of revolution from (radius, y) points. UV.y: first `nose_points` points map to
## 0..nose, the rest to nose..1.
static func _lathe(profile: Array, nose: float, nose_points: int) -> ArrayMesh:
	var seg := 28
	var v := PackedVector3Array()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()
	for i in profile.size():
		var pt: Vector2 = profile[i]
		var vv: float
		if i <= nose_points:
			vv = nose * float(i) / nose_points
		else:
			vv = nose + (1.0 - nose) * float(i - nose_points) / (profile.size() - 1 - nose_points)
		for s in seg + 1:
			var a := s * TAU / seg
			v.append(Vector3(cos(a) * pt.x, pt.y, sin(a) * pt.x))
			uv.append(Vector2(float(s) / seg, vv))
	for i in profile.size() - 1:
		for s in seg:
			var a := i * (seg + 1) + s
			var b := a + seg + 1
			idx.append_array([a, b, a + 1, a + 1, b, b + 1])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

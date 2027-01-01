extends Node3D
## AIR effects: one drawn language made of three things.
##   strokes  - tapering brush lines (curled streaks, speed lines, spirals)
##   rings    - ripple rings and ring gates (a stroke bent into a circle)
##   puffs    - small drawn clouds
## All in the storm lilac palette, unlit, no lights, no debris.
## Use the static functions; each makes one short-lived node that animates and frees itself.
##
## References applied: Wind Waker wind lines (a fixed looped curve, a visible window that
## travels along it, staggered timing); League of Legends VFX style guide (one primary shape
## per effect, brightest value at the leading tip and at the first quarter of the life,
## dissolve instead of linger); BotW cloud puffs (erode apart rather than fade).

const PATH := "res://scripts/looks/air/air_fx.gd"
const Worn = preload("res://scripts/skins/worn.gd")      # the skin these effects wear
const RIBBON := preload("res://scripts/looks/air/ribbon.gdshader")
const PUFF := preload("res://scripts/looks/air/puff.gdshader")

const INK := Color(0.37, 0.32, 0.60)

static var _meshes := {}
static var _quad: QuadMesh

var items: Array = []
var age := 0.0
var dur := 1.0


# ------------------------------------------------------------------ meshes

## Zero-width strip along a polyline; the ribbon shader fattens it toward the camera.
## `taper` (optional) is a per-point width multiplier.
static func ribbon_mesh(pts: PackedVector3Array, closed := false, taper := PackedFloat32Array()) -> ArrayMesh:
	var n := pts.size()
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var aabb := AABB(pts[0], Vector3.ZERO)
	for i in n:
		var a := pts[(i - 1 + n) % n] if closed else pts[maxi(i - 1, 0)]
		var b := pts[(i + 1) % n] if closed else pts[mini(i + 1, n - 1)]
		var t := (b - a).normalized()
		var u := float(i) / float(n - 1)
		var w := taper[i] if taper.size() == n else 1.0
		for side in 2:
			verts.append(pts[i])
			norms.append(t)
			uvs.append(Vector2(u, float(side)))
			uv2.append(Vector2(w, 0.0))
		aabb = aabb.expand(pts[i])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_TEX_UV2] = uv2
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLE_STRIP, arr)
	m.custom_aabb = aabb.grow(1.5)
	return m


## Unit circle in the XZ plane (closed stroke).
static func circle_mesh() -> ArrayMesh:
	if not _meshes.has("circle"):
		var pts := PackedVector3Array()
		for i in 73:
			var a := TAU * i / 72.0
			pts.append(Vector3(cos(a), 0.0, sin(a)))
		_meshes["circle"] = ribbon_mesh(pts, true)
	return _meshes["circle"]


## Wind Waker style streak: runs 1 unit along -Z with one loop-the-loop in it.
## variant 0..2 moves the loop; variant 3 ends in an inward curl instead.
static func streak_mesh(variant: int) -> ArrayMesh:
	var key := "streak%d" % variant
	if _meshes.has(key):
		return _meshes[key]
	var pts := PackedVector3Array()
	var n := 160
	if variant < 3:
		var at: float = [0.34, 0.52, 0.68][variant]
		var span := 0.26
		var r: float = [0.085, 0.10, 0.075][variant]
		for i in n:
			var s := float(i) / float(n - 1)
			var z := s
			var y := sin(s * PI) * 0.04
			var k := clampf((s - (at - span * 0.5)) / span, 0.0, 1.0)
			if k > 0.0:
				var ph := k * TAU
				z -= r * sin(ph)
				y += r * (1.0 - cos(ph))
			pts.append(Vector3(0.0, y, -z))
	else:
		# Straight run that rolls up into a shrinking spiral.
		for i in n:
			var s := float(i) / float(n - 1)
			if s < 0.62:
				pts.append(Vector3(0.0, 0.0, -s))
			else:
				var k := (s - 0.62) / 0.38
				var ph := k * TAU * 1.35
				var r := 0.13 * (1.0 - 0.72 * k)
				var c := Vector3(0.0, 0.13, -0.62)
				pts.append(c + Vector3(0.0, -cos(ph) * r, -sin(ph) * r))
	_meshes[key] = ribbon_mesh(pts)
	return _meshes[key]


static func line_mesh() -> ArrayMesh:
	if not _meshes.has("line"):
		_meshes["line"] = ribbon_mesh(PackedVector3Array([Vector3.ZERO, Vector3(0, 0, -0.5), Vector3(0, 0, -1)]))
	return _meshes["line"]


static func quad_mesh() -> QuadMesh:
	if _quad == null:
		_quad = QuadMesh.new()
		_quad.size = Vector2(1, 1)
	return _quad


static func ribbon_mat(width := 0.14) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = Worn.shader(RIBBON)
	m.set_shader_parameter("width", width)
	return m


static func puff_mat(seed_v: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = Worn.shader(PUFF)
	m.set_shader_parameter("seed", seed_v)
	return m


static func mesh_node(mesh: Mesh, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	return mi


## Basis whose -Z points along `dir`.
static func facing(dir: Vector3) -> Basis:
	var up := Vector3.UP
	if absf(dir.normalized().y) > 0.98:
		up = Vector3.RIGHT
	return Basis.looking_at(dir, up)


# ------------------------------------------------------------------ building blocks

static func _spawn(root: Node, xf: Transform3D, life: float):
	var fx = load(PATH).new()
	fx.dur = life
	fx.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	root.add_child(fx)
	fx.global_transform = xf
	return fx


## Expanding ring lying in the node's local XZ plane.
func add_ring(r0: float, r1: float, width: float, delay := 0.0, life := 0.5, offset := Vector3.ZERO,
		breaks := 5.0, alpha := 1.0, near := 2.6) -> void:
	var mat := ribbon_mat(width)
	mat.set_shader_parameter("near_fade", near)
	mat.set_shader_parameter("tip_bright", 0.0)
	mat.set_shader_parameter("soft_head", 0.0001)
	mat.set_shader_parameter("soft_tail", 0.0001)
	mat.set_shader_parameter("dash_count", breaks)
	mat.set_shader_parameter("scroll", randf())
	var mi := mesh_node(circle_mesh(), mat)
	mi.position = offset
	mi.visible = false
	add_child(mi)
	items.append({"type": "ring", "mi": mi, "mat": mat, "delay": delay, "life": life,
		"r0": r0, "r1": r1, "width": width, "alpha": alpha})


## A curled streak that draws itself along local -Z over `length` metres.
func add_streak(variant: int, length: float, width: float, offset: Vector3, roll: float,
		delay := 0.0, life := 0.5, alpha := 1.0, height := 1.0, near := 2.6) -> void:
	var mat := ribbon_mat(width)
	mat.set_shader_parameter("near_fade", near)
	var mi := mesh_node(streak_mesh(variant) if variant >= 0 else line_mesh(), mat)
	mi.transform = Transform3D(Basis(Vector3.FORWARD, roll).scaled(Vector3(length * height, length * height, length)), offset)
	mi.visible = false
	add_child(mi)
	items.append({"type": "streak", "mi": mi, "mat": mat, "delay": delay, "life": life, "alpha": alpha})


## A cloud puff that drifts by `drift` over its life and grows from size0 to size1.
func add_puff(offset: Vector3, drift: Vector3, size0: float, size1: float, delay := 0.0, life := 0.6,
		alpha := 1.0) -> void:
	var mat := puff_mat(randf())
	var mi := mesh_node(quad_mesh(), mat)
	mi.position = offset
	mi.visible = false
	add_child(mi)
	items.append({"type": "puff", "mi": mi, "mat": mat, "delay": delay, "life": life,
		"from": offset, "drift": drift, "s0": size0, "s1": size1, "alpha": alpha})


static func _out(t: float, p := 3.0) -> float:
	return 1.0 - pow(1.0 - clampf(t, 0.0, 1.0), p)


func _process(delta: float) -> void:
	age += delta
	if age >= dur:
		queue_free()
		return
	for it in items:
		var t: float = (age - it.delay) / it.life
		var mi: MeshInstance3D = it.mi
		if t < 0.0 or t >= 1.0:
			mi.visible = false
			continue
		mi.visible = true
		var mat: ShaderMaterial = it.mat
		match it.type:
			"ring":
				# Pops out fast, then coasts; thins and breaks into arcs as it goes.
				var r: float = lerpf(it.r0, it.r1, _out(t, 3.0))
				mi.scale = Vector3.ONE * r
				mat.set_shader_parameter("width", it.width * (1.0 - 0.75 * t * t))
				mat.set_shader_parameter("dash_fill", lerpf(1.25, 0.25, smoothstep(0.25, 1.0, t)))
				mat.set_shader_parameter("alpha", it.alpha * (1.0 - smoothstep(0.7, 1.0, t)))
			"streak":
				# The head runs ahead quickly; the tail follows and eats the stroke.
				var head := _out(t / 0.55, 2.0) * 1.08
				var tail := smoothstep(0.3, 1.0, t) * 1.1
				mat.set_shader_parameter("head", head)
				mat.set_shader_parameter("tail", tail - 0.1)
				mat.set_shader_parameter("soft_tail", 0.3)
				mat.set_shader_parameter("alpha", it.alpha)
			"puff":
				mi.position = it.from + it.drift * _out(t, 2.5)
				mi.scale = Vector3.ONE * lerpf(it.s0, it.s1, _out(t, 2.0))
				mat.set_shader_parameter("t", t)
				mat.set_shader_parameter("alpha", it.alpha)


# ------------------------------------------------------------------ the effects

## Double / triple jump: a ripple ring under the feet and a small burst of cloud puffs.
static func jump(root: Node, feet: Vector3, vel: Vector3) -> void:
	if Worn.effect("air:jump", root, null, [feet, vel]):
		return
	var fx = _spawn(root, Transform3D(Basis.IDENTITY, feet), 0.75)
	fx.add_ring(0.4, 2.8, 0.2, 0.0, 0.55)
	fx.add_ring(0.25, 1.6, 0.11, 0.07, 0.48, Vector3(0, -0.5, 0), 4.0, 0.9)
	var hv := Vector3(vel.x, 0, vel.z) * 0.06
	for i in 5:
		var a := TAU * (i + randf() * 0.5) / 5.0
		var d := Vector3(cos(a), 0, sin(a))
		fx.add_puff(d * 0.45 + Vector3(0, -0.1, 0), d * 1.5 + Vector3(0, -0.6, 0) - hv,
			0.7, 1.35 + randf() * 0.35, randf() * 0.04, 0.5 + randf() * 0.15)


## Gust dash: ring gates just ahead that you burst through, curled streaks alongside the
## path and thin speed lines further out.
## Laid out for the chase camera, which follows 5.5 m behind along the same line about a
## quarter of a second later: the gates are gone before the lens reaches them, and nothing
## long sits on the axis itself, so the strokes pass down the sides of the screen and frame
## the character instead of the camera flying through its own wake.
static func dash(root: Node, from: Vector3, dir: Vector3, speed: float) -> void:
	# (a skin that draws its own dash must still call Gusts.mark: the wake is wind for everybody)
	if Worn.effect("air:dash", root, null, [from, dir, speed]):
		return
	var b := facing(dir)
	var fx = _spawn(root, Transform3D(b, from), 0.9)
	# while it hangs there, the wake is wind for everybody else (see gusts.gd)
	load("res://scripts/gusts.gd").mark(fx, from, from + dir.normalized() * clampf(speed * 0.42, 8.0, 14.0), 2.6)
	# The gates: rings stand in the plane across the dash (ring local Y = dash direction).
	var gate := Node3D.new()
	gate.basis = Basis(Vector3.RIGHT, -PI * 0.5)
	gate.position = Vector3(0, 0, -2.6)
	fx.add_child(gate)
	var keep: Array = fx.items.duplicate()
	fx.add_ring(0.6, 1.75, 0.2, 0.0, 0.3, Vector3.ZERO, 6.0, 1.0, 5.0)
	fx.add_ring(0.45, 1.2, 0.12, 0.04, 0.28, Vector3(0, 1.7, 0), 4.0, 0.95, 5.0)
	fx.add_ring(0.3, 0.8, 0.08, 0.08, 0.26, Vector3(0, 3.4, 0), 3.0, 0.9, 5.0)
	for it in fx.items:
		if not keep.has(it):
			it.mi.reparent(gate, false)
	var reach := clampf(speed * 0.42, 8.0, 14.0)
	var a0 := randf() * TAU
	for i in 4:
		var a := a0 + TAU * (i + randf() * 0.35) / 4.0
		var rad := 1.7 + randf() * 0.7
		fx.add_streak(i % 3, reach * (0.75 + randf() * 0.3), 0.15, Vector3(cos(a) * rad, sin(a) * rad, 0.4),
			a + PI * 0.5, i * 0.03, 0.5 + randf() * 0.1, 1.0, 0.42, 5.0)
	for i in 6:
		var a := TAU * (i + randf()) / 6.0
		var rad := 2.3 + randf() * 1.4
		fx.add_streak(-1, 3.0 + randf() * 3.0, 0.06, Vector3(cos(a) * rad, sin(a) * rad, -2.0 - randf() * 9.0),
			0.0, 0.02 + randf() * 0.16, 0.3, 0.8, 1.0, 5.0)
	for i in 3:
		var a := TAU * (i + randf()) / 3.0
		var d := Vector3(cos(a), sin(a), 0)
		fx.add_puff(d * 1.0 + Vector3(0, 0, -2.6), d * 1.5 + Vector3(0, 0, -1.5), 0.6, 1.1, 0.0, 0.33)


## One loose curled streak left behind in the world (glide, fast movement).
static func wisp(root: Node, pos: Vector3, dir: Vector3, length: float, width := 0.1, alpha := 0.9,
		life := 0.7, roll := INF) -> void:
	var fx = _spawn(root, Transform3D(facing(dir), pos), life)
	if roll == INF:
		roll = randf_range(-0.9, 0.9) + (PI if randf() < 0.3 else 0.0)
	fx.add_streak(3 if randf() < 0.6 else randi() % 3, length, width, Vector3.ZERO,
		roll, 0.0, life, alpha, 1.0, 4.5)

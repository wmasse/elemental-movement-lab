extends Node3D
## "Stonebake": the pieces of its effects that move by themselves. One node per use, frees itself.
##   slam(root, at, up, radius)   the slam: a ring of flour rolls out, and eight rolls are knocked off the tray
##   rolling_pin(wave)          the pin that rolls the way flat in front of the ultimate, and the steam behind

const DIR := "res://scripts/skins/earth/stonebake/"
const SELF := DIR + "fx.gd"
const Bakery = preload("res://scripts/skins/earth/stonebake/bakery.gd")
const Mesher = preload("res://scripts/looks/earth/earth_mesh.gd")
const EarthFx = preload("res://scripts/looks/earth/earth_fx.gd")
const Worn = preload("res://scripts/skins/worn.gd")

const RADIUS := 0.80           # of the pin
const RING_TIME := 0.62

static var _ring: ArrayMesh
static var _ring_mat: ShaderMaterial
static var _rolls := []
static var _pin: ArrayMesh

var kind := ""
var t := 0.0
var skin
var wave
var bits: Array = []
var base := Transform3D.IDENTITY
var _spin := 0.0
var _puff := 0.0
var _flour := 0.0


static func _node(what: String) -> Node3D:
	var n = (load(SELF) as GDScript).new()
	n.kind = what
	n.skin = Worn.cur
	n.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	return n


static func _mi(mesh: Mesh, mat: Material, shadow := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.extra_cull_margin = 3.0
	if not shadow:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


static func _torus() -> ArrayMesh:
	var seg := 220
	var sec := 14
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()
	for i in seg + 1:
		for k in sec + 1:
			v.append(Vector3.ZERO)
			n.append(Vector3.UP)
			uv.append(Vector2(float(i) / seg, float(k) / sec))
	for i in seg:
		for k in sec:
			var a := i * (sec + 1) + k
			idx.append_array([a, a + sec + 1, a + 1, a + 1, a + sec + 1, a + sec + 2])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_NORMAL] = n
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.custom_aabb = AABB(Vector3(-7.5, -1, -7.5), Vector3(15, 4, 15))
	return mesh


## The landing: the floured ground, crumbs, a little dust that stays low (he has to be seen through it), the ring.
static func slam(root: Node, at: Vector3, up: Vector3, radius: float) -> void:
	EarthFx.ground_mark(root, at, up, radius, 0.95, 1.0)
	var b: Basis = load("res://scripts/fx.gd").basis_from_up(up)
	var parts := []
	for i in 9:
		var a := (i + randf() * 0.5) * TAU / 9.0
		var out := b * Vector3(cos(a), 0, sin(a))
		parts.append(EarthFx.dust(out * 2.4 + up * 0.25, out * randf_range(3.0, 4.6) + up * randf_range(0.1, 0.5), randf_range(0.5, 0.85), randf_range(0.5, 0.8), randf_range(0.0, 0.06)))
	for i in 14:
		var a := randf() * TAU
		var out := b * Vector3(cos(a), 0, sin(a))
		parts.append(EarthFx.chip(out * randf_range(1.0, 3.0), up * randf_range(3.0, 6.5) + out * randf_range(2.0, 4.8),
			randf_range(0.18, 0.34), randf_range(0.55, 0.85), randf_range(4.5, 8.5), randf_range(0.0, 0.08)))
	EarthFx.bits(root, at, parts)
	flour_ring(root, at, up)


static func flour_ring(root: Node, at: Vector3, up: Vector3) -> void:
	if _ring == null:
		_ring = _torus()
		_ring_mat = ShaderMaterial.new()
		_ring_mat.shader = load(DIR + "ring.gdshader")
		for i in 2:
			_rolls.append(Bakery.roll(i))
	var g = _node("ring")
	g.top_level = true
	g.add_child(_mi(_ring, _ring_mat, false))
	for i in 8:
		var mi := _mi(_rolls[i % 2], Mesher.material(), false)
		var a := TAU * (i + randf() * 0.6) / 8.0
		mi.set_meta("go", Vector3(cos(a), 0, sin(a)) * randf_range(3.2, 5.0))
		mi.set_meta("hop", randf_range(1.3, 2.3))
		mi.set_meta("turn", Vector3(randf_range(-1, 1), randf_range(-0.3, 0.3), randf_range(-1, 1)).normalized() * randf_range(5.0, 10.0))
		g.add_child(mi)
		g.bits.append(mi)
	root.add_child(g)
	g.base = Transform3D(load("res://scripts/fx.gd").basis_from_up(up), at)
	g.global_transform = g.base
	g._process(0.0)


static func rolling_pin(stone_tide: Node3D) -> void:
	if _pin == null:
		_pin = Bakery.rolling_pin(RADIUS, 3.1)
	var g = _node("pin")
	g.wave = stone_tide
	var mi := _mi(_pin, Mesher.material())
	g.add_child(mi)
	g.bits = [mi]
	stone_tide.add_child(g)


func _process(delta: float) -> void:
	t += delta
	match kind:
		"ring":
			_open()
		"pin":
			_rolling(delta)


func _open() -> void:
	if t > 1.1:
		queue_free()
		return
	var ring: MeshInstance3D = get_child(0)
	ring.visible = t < RING_TIME
	ring.set_instance_shader_parameter("t", clampf(t / RING_TIME, 0.0, 1.0))
	for mi in bits:
		var go: Vector3 = mi.get_meta("go")
		var hop: float = mi.get_meta("hop")
		var x := t / 0.55
		# one high bounce, one low one
		var y := hop * 4.0 * x * (1.0 - x) if x < 1.0 else 0.30 * hop * 4.0 * maxf((x - 1.0) / 0.6 * (1.0 - (x - 1.0) / 0.6), 0.0)
		var out := 1.0 - pow(1.0 - minf(x / 1.6, 1.0), 1.6)
		var size := smoothstep(0.0, 0.10, t) * (1.0 - smoothstep(0.85, 1.08, t))
		var spin: Vector3 = mi.get_meta("turn")
		mi.transform = Transform3D(Basis(spin.normalized(), spin.length() * minf(t, 0.55 + (t - 0.55) * 0.4)).scaled(Vector3.ONE * maxf(size, 0.001)), go * (0.15 + 0.85 * out) + Vector3.UP * (y + 0.18))


func _rolling(delta: float) -> void:
	if wave == null or not is_instance_valid(wave):
		queue_free()
		return
	var a: float = clampf(wave.amount, 0.0, 1.0)
	visible = a > 0.02
	if not visible:
		return
	var v := 0.0
	var alive: bool = wave._p != null and is_instance_valid(wave._p)
	if alive:
		v = Vector2(wave._p.velocity.x, wave._p.velocity.z).length()
	_spin = fposmod(_spin + delta * v / RADIUS, TAU)
	var crest: float = wave._crest
	var nose := 0.9 + maxf(crest * 0.52, 0.45) * 1.35
	var bump := 0.06 * absf(sin(_spin * 1.5)) * clampf(v / 15.0, 0.0, 1.0)
	var at := Vector3(0.0, lerpf(-2.5, RADIUS * 0.92, a) + bump, -(nose + RADIUS * 0.80))
	var tilt := Basis(Vector3.UP, -0.16 * wave._turn) * Basis(Vector3.BACK, 0.03 * sin(t * 5.0))
	bits[0].transform = Transform3D(tilt * Basis(Vector3.RIGHT, -_spin), at)
	# a lens right beside it would see nothing else
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		var c := to_local(cam.global_position) - at
		bits[0].visible = Vector3(maxf(absf(c.x) - 4.0, 0.0), c.y, c.z).length() > 2.0
	if not alive or a < 0.7 or not wave.visible:
		return
	_puff -= delta
	if _puff <= 0.0 and v > 6.0:
		_puff = 0.13
		_steam(v)
	_flour -= delta
	if _flour <= 0.0 and v > 10.0:
		_flour = 0.11
		_dust(v, nose)


## Steam off the fresh crust behind him, where the camera is not.
func _steam(_v: float) -> void:
	var xf: Transform3D = wave.global_transform
	var root: Node = wave._p.get_parent()
	Worn.with(skin, func():
		var parts := []
		for i in 2:
			var s := 1.0 if randf() < 0.5 else -1.0
			parts.append(EarthFx.dust(xf.basis * Vector3(s * randf_range(1.5, 2.4), wave._crest * 0.8, randf_range(3.0, 7.5)), Vector3.UP * randf_range(1.0, 2.0), randf_range(0.3, 0.5), randf_range(0.6, 0.9)))
		EarthFx.bits(root, xf.origin, parts))


## Flour thrown off both ends of the pin.
func _dust(v: float, nose: float) -> void:
	var xf: Transform3D = wave.global_transform
	var root: Node = wave._p.get_parent()
	var fwd := -xf.basis.z
	Worn.with(skin, func():
		var parts := []
		for s in [-1.0, 1.0]:
			var out: Vector3 = xf.basis.x * s
			parts.append(EarthFx.dust(xf.basis * Vector3(s * randf_range(2.6, 3.4), 0.3, -(nose + 0.9)), out * randf_range(1.0, 2.2) + fwd * v * 0.30 + Vector3.UP * randf_range(0.3, 1.0), randf_range(0.5, 0.85), randf_range(0.35, 0.5)))
		EarthFx.bits(root, xf.origin, parts))

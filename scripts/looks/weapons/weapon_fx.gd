extends Node3D
## Everything that flies about when guns go off, for every player at once: tracers, muzzle flashes, ink
## drops, blots, spent shells. One node per scene, made on first use (`of()`); each kind is one
## multimesh, so eight players firing cost the same seven draws as one.
## Called through the static functions of weapon_view.gd.

const DART_SPEED := 620.0         # m/s: the eye reads a line being drawn, the hit itself is instant
const GRAVITY := 17.0

const CREAM := Color(1.0, 0.97, 0.88)
const BRASS := Color(0.86, 0.63, 0.27)

## Per weapon: the line (width of the dart, its length, seconds the thin line stays), and the flash.
## A petal is [degrees off the line of fire, degrees round it, length, width, 0 cream / 1 the player's ink].
const LOOK := {
	"sidearm": {"w": 0.030, "len": 5.0, "stay": 0.10, "light": 1.6, "time": 0.055, "petals": [
		[0.0, 0.0, 0.34, 0.085, 1], [0.0, 0.0, 0.24, 0.050, 0], [58.0, 90.0, 0.17, 0.045, 1], [58.0, 210.0, 0.17, 0.045, 1], [58.0, 330.0, 0.17, 0.045, 1]]},
	"repeater": {"w": 0.022, "len": 4.0, "stay": 0.06, "light": 1.2, "time": 0.040, "petals": [
		[0.0, 0.0, 0.26, 0.070, 1], [0.0, 0.0, 0.18, 0.040, 0], [66.0, 0.0, 0.17, 0.050, 1], [66.0, 120.0, 0.17, 0.050, 1], [66.0, 240.0, 0.17, 0.050, 0]]},
	"scatter": {"w": 0.018, "len": 2.4, "stay": 0.07, "light": 2.6, "time": 0.075, "petals": [
		[0.0, 0.0, 0.46, 0.150, 1], [0.0, 0.0, 0.30, 0.100, 0], [30.0, 30.0, 0.42, 0.085, 1], [30.0, 102.0, 0.38, 0.085, 1],
		[30.0, 174.0, 0.42, 0.085, 1], [30.0, 246.0, 0.38, 0.085, 1], [30.0, 318.0, 0.42, 0.085, 1]]},
	"longshot": {"w": 0.050, "len": 16.0, "stay": 0.28, "light": 2.4, "time": 0.080, "petals": [
		[0.0, 0.0, 0.85, 0.080, 1], [0.0, 0.0, 0.60, 0.045, 0], [82.0, 90.0, 0.40, 0.060, 1], [82.0, 270.0, 0.40, 0.060, 1],
		[82.0, 90.0, 0.26, 0.035, 0], [82.0, 270.0, 0.26, 0.035, 0]]},
}


## A fixed number of copies of one mesh, used in turn.
class Pool:
	var mm := MultiMesh.new()
	var size := 0
	var next := 0
	var life := PackedFloat32Array()      # s left; 0 = free
	var full := PackedFloat32Array()      # s it started with
	var alive := 0

	func setup(host: Node3D, mesh: Mesh, mat: Material, count: int) -> void:
		size = count
		life.resize(count)
		full.resize(count)
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = mesh
		mm.instance_count = count
		for i in count:
			hide_one(i)
		mm.custom_aabb = AABB(Vector3.ONE * -5000.0, Vector3.ONE * 10000.0)
		var n := MultiMeshInstance3D.new()
		n.multimesh = mm
		n.material_override = mat
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		n.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		host.add_child(n)

	func take(seconds: float) -> int:
		var i := next
		next = (next + 1) % size
		if life[i] <= 0.0:
			alive += 1
		life[i] = seconds
		full[i] = seconds
		return i

	func hide_one(i: int) -> void:
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 0.0001), Vector3(0, -4000, 0)))
		mm.set_instance_color(i, Color(0, 0, 0, 0))

	## Time passes for one; false when it is not there (any more).
	func step(i: int, dt: float) -> bool:
		if life[i] <= 0.0:
			return false
		life[i] -= dt
		if life[i] <= 0.0:
			alive -= 1
			hide_one(i)
			return false
		return true


static var _here: Node3D

var _lines := Pool.new()          # two per tracer: even = the thin line, odd = the dart
var _petals := Pool.new()
var _drops := Pool.new()
var _shells := Pool.new()
var _blots := Pool.new()
var _lights: Array[OmniLight3D] = []
var _light_left := PackedFloat32Array()
var _light_next := 0
var _hit_frame := -1
var _hit_n := 0

var _la := PackedVector3Array()
var _ld := PackedVector3Array()
var _lf := PackedFloat32Array()   # length of the whole line
var _lw := PackedFloat32Array()
var _ll := PackedFloat32Array()   # length of the dart
var _lc: Array[Color] = []

var _p_follow: Array = []         # the muzzle a petal hangs on, or null
var _p_at := PackedVector3Array()
var _p_basis: Array[Basis] = []
var _p_size := PackedVector2Array()

var _d_at := PackedVector3Array()
var _d_vel := PackedVector3Array()
var _d_size := PackedFloat32Array()

var _s_at := PackedVector3Array()
var _s_vel := PackedVector3Array()
var _s_axis := PackedVector3Array()

var _b_xf: Array[Transform3D] = []


## The one node for the scene `who` is in; null when it is in none.
static func of(who: Node) -> Node3D:
	if who == null or not is_instance_valid(who) or not who.is_inside_tree():
		return null
	if _here != null and is_instance_valid(_here) and _here.is_inside_tree() and not _here.is_queued_for_deletion():
		return _here
	var tree := who.get_tree()
	var host: Node = tree.current_scene if tree.current_scene != null else tree.root
	_here = load("res://scripts/looks/weapons/weapon_fx.gd").new()
	_here.name = "WeaponFx"
	_here.process_priority = 70         # after the guns (60), or a flash hangs where the muzzle was a frame ago
	host.add_child(_here)
	return _here


static func _flat(see_through: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.disable_fog = true
	m.roughness = 0.0                   # the ink pass leaves it alone (style.gd)
	if see_through:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


## A splash of ink seen from above: an uneven flat star, y up, about 1 m across.
static func _splat_mesh() -> ArrayMesh:
	var reach := [1.0, 0.55, 0.78, 0.50, 1.15, 0.58, 0.70, 0.46, 0.95, 0.60, 1.25, 0.52, 0.80, 0.57]
	var n := reach.size()
	var v := PackedVector3Array()
	var nrm := PackedVector3Array()
	for i in n:
		var a := i * TAU / n
		var b := (i + 1) * TAU / n
		var r0: float = reach[i]
		var r1: float = reach[(i + 1) % n]
		v.append_array([Vector3.ZERO, Vector3(cos(b) * r1, 0, sin(b) * r1) * 0.5, Vector3(cos(a) * r0, 0, sin(a) * r0) * 0.5])
		nrm.append_array([Vector3.UP, Vector3.UP, Vector3.UP])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_NORMAL] = nrm
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


func _init() -> void:
	top_level = true
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var clear := _flat(true)
	var solid := _flat(false)

	var bar := CylinderMesh.new()
	bar.bottom_radius = 0.03
	bar.top_radius = 0.5
	bar.height = 1.0
	bar.radial_segments = 6
	bar.rings = 1
	_lines.setup(self, bar, clear, 128)             # (the thin end is where the shot came from)
	_la.resize(64)
	_ld.resize(64)
	_lf.resize(64)
	_lw.resize(64)
	_ll.resize(64)
	_lc.resize(64)

	var petal := CylinderMesh.new()     # a cone: wide at the muzzle end, a point far out
	petal.top_radius = 0.0
	petal.bottom_radius = 0.5
	petal.height = 1.0
	petal.radial_segments = 6
	petal.rings = 1
	petal.cap_bottom = false
	_petals.setup(self, petal, clear, 96)
	_p_follow.resize(96)
	_p_at.resize(96)
	_p_basis.resize(96)
	_p_size.resize(96)

	var ball := SphereMesh.new()
	ball.radius = 0.5
	ball.height = 1.0
	ball.radial_segments = 8
	ball.rings = 4
	_drops.setup(self, ball, solid, 220)
	_d_at.resize(220)
	_d_vel.resize(220)
	_d_size.resize(220)

	var shell := CylinderMesh.new()
	shell.top_radius = 0.008
	shell.bottom_radius = 0.010
	shell.height = 0.040
	shell.radial_segments = 8
	shell.rings = 1
	_shells.setup(self, shell, solid, 32)
	_s_at.resize(32)
	_s_vel.resize(32)
	_s_axis.resize(32)

	_blots.setup(self, _splat_mesh(), solid, 64)
	_b_xf.resize(64)

	for i in 3:
		var l := OmniLight3D.new()
		l.omni_range = 6.0
		l.shadow_enabled = false
		l.visible = false
		add_child(l)
		_lights.append(l)
	_light_left.resize(3)
	set_process(false)


# ---------------------------------------------------------------- starting things

func tracer(a: Vector3, b: Vector3, id: String, shade: Color) -> void:
	var far := a.distance_to(b)
	if far < 0.3 or not a.is_finite() or not b.is_finite():
		return
	var look: Dictionary = LOOK.get(id, LOOK["sidearm"])
	var stay: float = look["stay"]
	var i := _lines.take(far / DART_SPEED + stay)        # takes the even one ...
	_lines.take(far / DART_SPEED + stay)                 # ... and the odd one after it
	var k := int(i / 2.0)
	_la[k] = a
	_ld[k] = (b - a) / far
	_lf[k] = far
	_lw[k] = look["w"]
	_ll[k] = look["len"]
	_lc[k] = shade
	_draw_line(i, 0.0)
	set_process(true)


## `follow` = the muzzle it hangs on (the shooter moves metres while it burns), or null.
func flash(at: Vector3, dir: Vector3, id: String, shade: Color, follow: Node3D) -> void:
	if dir.length() < 0.01 or not at.is_finite():
		return
	var look: Dictionary = LOOK.get(id, LOOK["sidearm"])
	var size := 1.0
	if follow != null:
		size = follow.global_basis.get_scale().x
		size *= 1.7 if size > 1.0 else 1.25          # third person: metres away from the eye
	var out := Basis.looking_at(dir.normalized(), Vector3.RIGHT if absf(dir.normalized().y) > 0.95 else Vector3.UP)
	if follow != null:
		out = follow.global_basis.orthonormalized().inverse() * out
	var spin := randf() * 40.0 - 20.0
	var petals: Array = look["petals"]
	for p in petals:
		var i := _petals.take(float(look["time"]) * randf_range(0.85, 1.15))
		_p_follow[i] = follow
		_p_at[i] = at
		# a cone stands along +y: lay it along -z, tip it off the line, turn it round the line
		_p_basis[i] = out * Basis(Vector3.BACK, deg_to_rad(float(p[1]) + spin)) * Basis(Vector3.RIGHT, deg_to_rad(float(p[0]))) * Basis(Vector3.RIGHT, -PI * 0.5)
		_p_size[i] = Vector2(float(p[3]), float(p[2]) * randf_range(0.85, 1.15)) * size
		_petals.mm.set_instance_color(i, CREAM if int(p[4]) == 0 else shade.lerp(CREAM, 0.15))
		_draw_petal(i)
	var l := _lights[_light_next]
	_light_left[_light_next] = 0.05
	_light_next = (_light_next + 1) % _lights.size()
	l.light_color = shade.lerp(CREAM, 0.6)
	l.light_energy = look["light"]
	l.global_position = at + dir.normalized() * 0.3
	l.visible = true
	set_process(true)


func drop(at: Vector3, vel: Vector3, size: float, seconds: float, c: Color) -> void:
	var i := _drops.take(seconds)
	_d_at[i] = at
	_d_vel[i] = vel
	_d_size[i] = size
	_drops.mm.set_instance_color(i, c)
	_draw_drop(i)
	set_process(true)


func burst(at: Vector3, normal: Vector3, n: int, speed: float, spread: float, size: float, c: Color, c2: Color) -> void:
	for k in n:
		var d := (normal + Vector3(randf() - 0.5, randf() - 0.35, randf() - 0.5) * 2.0 * spread).normalized()
		drop(at + d * 0.05, d * speed * randf_range(0.4, 1.0), size * randf_range(0.5, 1.3), randf_range(0.18, 0.38), c if k % 3 != 2 else c2)


## How many impacts there have been this frame, this one counted.
func crowd() -> int:
	var now := Engine.get_process_frames()
	if now != _hit_frame:
		_hit_frame = now
		_hit_n = 0
	_hit_n += 1
	return _hit_n


## A hard little star on the spot that was hit.
func spark(at: Vector3, normal: Vector3, n: int, size: float, c: Color) -> void:
	var up := Vector3.RIGHT if absf(normal.y) > 0.95 else Vector3.UP
	var out := Basis.looking_at(normal, up)
	for k in n:
		var i := _petals.take(randf_range(0.05, 0.09))
		_p_follow[i] = null
		_p_at[i] = at
		_p_basis[i] = out * Basis(Vector3.BACK, TAU * (k + randf() * 0.5) / n) * Basis(Vector3.RIGHT, randf_range(0.6, 1.2)) * Basis(Vector3.RIGHT, -PI * 0.5)
		_p_size[i] = Vector2(0.22, randf_range(0.7, 1.2)) * size
		_petals.mm.set_instance_color(i, c)
		_draw_petal(i)
	set_process(true)


func blot(at: Vector3, normal: Vector3, c: Color, size: float, seconds: float) -> void:
	if normal.length() < 0.5:
		return
	var n := normal.normalized()
	var x := n.cross(Vector3.RIGHT if absf(n.x) < 0.9 else Vector3.FORWARD).normalized()
	var i := _blots.take(seconds)
	_b_xf[i] = Transform3D(Basis(x, n, x.cross(n)) * Basis(Vector3.UP, randf() * TAU) * Basis.from_scale(Vector3.ONE * size * randf_range(0.8, 1.25)), at + n * 0.014)
	_blots.mm.set_instance_color(i, c)
	_blots.mm.set_instance_transform(i, _b_xf[i])
	set_process(true)


func shell(at: Vector3, vel: Vector3, axis: Vector3, size: float, c: Color) -> void:
	var i := _shells.take(0.55)
	_s_at[i] = at
	_s_vel[i] = vel
	_s_axis[i] = axis.normalized() * size
	_shells.mm.set_instance_color(i, c)
	set_process(true)


# ---------------------------------------------------------------- every frame, and only while something flies

func _process(delta: float) -> void:
	var dt := minf(delta, 0.05)
	if _lines.alive > 0:
		for i in range(0, _lines.size, 2):
			var on := _lines.step(i, dt)
			_lines.step(i + 1, dt)
			if on:
				_draw_line(i, _lines.full[i] - _lines.life[i])
	if _petals.alive > 0:
		for i in _petals.size:
			if _petals.step(i, dt):
				_draw_petal(i)
			elif _p_follow[i] != null:
				_p_follow[i] = null
	if _drops.alive > 0:
		for i in _drops.size:
			if _drops.step(i, dt):
				_d_vel[i] = (_d_vel[i] + Vector3.DOWN * GRAVITY * dt) * (1.0 - 1.5 * dt)
				_d_at[i] += _d_vel[i] * dt
				_draw_drop(i)
	if _shells.alive > 0:
		for i in _shells.size:
			if _shells.step(i, dt):
				_s_vel[i] += Vector3.DOWN * GRAVITY * 0.7 * dt
				_s_at[i] += _s_vel[i] * dt
				var t := _shells.full[i] - _shells.life[i]
				var s := _s_axis[i].length() * smoothstep(0.0, 0.12, _shells.life[i])
				var b := Basis(Quaternion(Vector3.UP, _s_axis[i].normalized())) * Basis(Vector3.RIGHT, t * 26.0)
				_shells.mm.set_instance_transform(i, Transform3D(b * Basis.from_scale(Vector3.ONE * maxf(s, 0.001)), _s_at[i]))
	if _blots.alive > 0:
		for i in _blots.size:
			if _blots.step(i, dt) and _blots.life[i] < 0.4:
				var xf := _b_xf[i]
				_blots.mm.set_instance_transform(i, Transform3D(xf.basis * Basis.from_scale(Vector3.ONE * maxf(_blots.life[i] / 0.4, 0.01)), xf.origin))
	var lit := false
	for i in _lights.size():
		if _light_left[i] > 0.0:
			_light_left[i] -= dt
			_lights[i].visible = _light_left[i] > 0.0
			lit = lit or _lights[i].visible
	if not lit and _lines.alive + _petals.alive + _drops.alive + _shells.alive + _blots.alive <= 0:
		set_process(false)


## i = the even one of the pair; t = seconds since the shot.
func _draw_line(i: int, t: float) -> void:
	var k := int(i / 2.0)
	var a := _la[k]
	var d := _ld[k]
	var far := _lf[k]
	var w := _lw[k]
	var head := minf(far, maxf(t * DART_SPEED, minf(3.0, far)))       # (something to see on the very first frame)
	var tail := maxf(0.0, t * DART_SPEED - _ll[k])
	var up := Vector3.RIGHT if absf(d.y) > 0.95 else Vector3.UP
	var b := Basis.looking_at(d, up) * Basis(Vector3.RIGHT, -PI * 0.5)      # (the cone stands along +y)
	# it widens with the distance, so it is as thick on the screen far off as near by
	var thick := w / 0.030
	var line := clampf(head * 0.006, 0.012, 0.13) * thick
	# the line that stays a moment, thinning away
	var left := clampf(_lines.life[i] / maxf(_lines.full[i] - far / DART_SPEED, 0.01), 0.0, 1.0)
	_lines.mm.set_instance_transform(i, Transform3D(b * Basis.from_scale(Vector3(line * left + 0.002, maxf(head, 0.01), line * left + 0.002)), a + d * head * 0.5))
	_lines.mm.set_instance_color(i, Color(_lc[k].r, _lc[k].g, _lc[k].b, 0.75 * left))
	# the dart
	if tail >= far:
		_lines.mm.set_instance_color(i + 1, Color(0, 0, 0, 0))
		return
	_lines.mm.set_instance_transform(i + 1, Transform3D(b * Basis.from_scale(Vector3(line * 1.6, maxf(head - tail, 0.01), line * 1.6)), a + d * (head + tail) * 0.5))
	_lines.mm.set_instance_color(i + 1, _lc[k].lerp(CREAM, 0.6))


func _draw_petal(i: int) -> void:
	var k := clampf(_petals.life[i] / maxf(_petals.full[i], 0.001), 0.0, 1.0)
	var at := _p_at[i]
	var b := _p_basis[i]
	var f = _p_follow[i]
	if f != null and is_instance_valid(f) and f.is_inside_tree():
		at = f.global_position
		b = f.global_basis.orthonormalized() * b
	var s := _p_size[i]
	var long := s.y * (0.75 + 0.45 * (1.0 - k))           # jumps out long and collapses in width, as a flame does
	var wide := maxf(s.x * k, 0.001)
	_petals.mm.set_instance_transform(i, Transform3D(b * Basis.from_scale(Vector3(wide, long, wide)), at + b * Vector3(0, long * 0.5, 0)))


func _draw_drop(i: int) -> void:
	var k := clampf(_drops.life[i] / maxf(_drops.full[i], 0.001), 0.0, 1.0)
	var v := _d_vel[i]
	var sp := v.length()
	var y := v / sp if sp > 0.2 else Vector3.UP
	var x := y.cross(Vector3.RIGHT if absf(y.x) < 0.9 else Vector3.FORWARD).normalized()
	var s := maxf(_d_size[i] * smoothstep(0.0, 0.6, k), 0.001)
	_drops.mm.set_instance_transform(i, Transform3D(Basis(x * s, y * s * (1.0 + minf(sp * 0.12, 1.8)), x.cross(y) * s), _d_at[i]))

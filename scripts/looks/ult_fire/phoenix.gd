extends Node3D
## The look of the fire ultimate "Phoenix" (scripts/ultimates/fire.gd decides the movement; this
## node only draws). Everything is in the fire kit's language and reuses its shaders read-only:
##   two flame WINGS  one flat fan mesh each + wing.gdshader (drawn feathers, three nested tones)
##   a TAIL           two crossed fans of the same shader, streaming behind the travel direction
##   three RIBBONS    body + both wingtips, the kit's trail shader (one ImmediateMesh)
##   glow, flashes, hoops, the impact fireball and its flame darts: the kit's halo / ring /
##   fireball / flame shaders; a SCORCH flower on the ground (scorch.gdshader) that cools and fades
## No lights, no particles. About ten meshes while flying; the blast is a one-shot.
##
##   setup(player)                    build
##   launch(feet, on_floor)           the take-off burst
##   apex()                           the flash at the top
##   dive_start(dir)                  the hoop punched through as the dive begins
##   impact(point, normal, radius)    the blast + scorch
##   update(delta, phase, k, dir)     every rendered frame; phase "rise" / "hang" / "dive" / ""
##   release()                        wings burn away; done() turns true when nothing is left

const Fx = preload("res://scripts/fx.gd")
const Worn = preload("res://scripts/skins/worn.gd")      # the skin these effects wear
const FireFx = preload("res://scripts/looks/fire/fire_fx.gd")
const WingShader = preload("res://scripts/looks/ult_fire/wing.gdshader")
const ScorchShader = preload("res://scripts/looks/ult_fire/scorch.gdshader")
const FlameShader = preload("res://scripts/looks/fire/flame.gdshader")
const HaloShader = preload("res://scripts/looks/fire/halo.gdshader")
const BlastShader = preload("res://scripts/looks/ult_fire/blast.gdshader")
const RingShader = preload("res://scripts/looks/fire/ring.gdshader")
const TrailShader = preload("res://scripts/looks/fire/trail.gdshader")
const LinesShader = preload("res://scripts/looks/fire/speedlines.gdshader")

# ---- palette (the fire kit's) ----
# (the constants are the normal look; setup() gives a skin's colours to the variables below)
const COLORS := {
	"CORE_A": Color(1.0, 0.97, 0.80), "CORE_B": Color(1.0, 0.84, 0.30),
	"BODY_A": Color(1.0, 0.60, 0.10), "BODY_B": Color(0.97, 0.30, 0.09),
	"PLASMA_A": Color(0.96, 0.17, 0.52), "PLASMA_B": Color(0.52, 0.10, 0.72),
	"RING_A": Color(0.96, 0.17, 0.52), "RING_B": Color(0.974, 0.4605, 0.688), "RING_C": Color(0.74, 0.135, 0.62),
	"HOOP_A": Color(1.0, 0.60, 0.10), "HOOP_B": Color(1.0, 0.84, 0.30), "HOOP_C": Color(1.0, 0.97, 0.80),
	"HALO_ULT": Color(1.0, 0.45, 0.22), "FLASH_LAUNCH": Color(1.0, 0.8, 0.45), "FLASH_APEX": Color(1.0, 0.8, 0.5),
	"FLASH_IMPACT": Color(1.0, 0.88, 0.62),
}
var CORE_A: Color
var CORE_B: Color
var BODY_A: Color
var BODY_B: Color
var PLASMA_A: Color
var PLASMA_B: Color
var RING_A: Color
var RING_B: Color
var RING_C: Color
var HOOP_A: Color
var HOOP_B: Color
var HOOP_C: Color
var HALO_ULT: Color
var FLASH_LAUNCH: Color
var FLASH_APEX: Color
var FLASH_IMPACT: Color

# ---- sizes ----
const WING_SPAN := 4.4            # m, longest feather
const TAIL_LEN := 4.2             # m
const SCORCH_LIFE := 6.0          # s the mark on the ground lasts
const NEAR_CUT := 8.0             # m: the impact fireball is cut away this close to the camera
const BURN_AWAY := 0.45           # s for the wings to burn away at the end
# Flame shells (same recipe as the kit's flames): radius / length share, tongues, twist, ...
const LAYERS := [
	{"r": 1.0, "l": 1.0, "lobes": 5.0, "twist": 0.7, "base": 0.36, "soft": 0.05, "split": 0.62, "speed": 1.0, "licks": 1.0},
	{"r": 0.70, "l": 0.80, "lobes": 4.0, "twist": -0.5, "base": 0.36, "soft": 0.0, "split": 0.55, "speed": 1.15, "licks": 1.0},
	{"r": 0.42, "l": 0.54, "lobes": 3.0, "twist": 0.4, "base": 0.44, "soft": 0.0, "split": 0.5, "speed": 1.3, "licks": 0.0},
]

static var _grid: ArrayMesh
static var _tube: ArrayMesh
static var _quad: QuadMesh
static var _sphere: SphereMesh
static var _torus: TorusMesh

var p
var skin = null
var _t := 0.0
var _wings: Array = []            # [right, left] MeshInstance3D
var _wing_mats: Array = []
var _tails: Array = []
var _tail_mats: Array = []
var _halo: MeshInstance3D
var _halo_mat: ShaderMaterial
var _lines: MeshInstance3D
var _lines_mat: ShaderMaterial
var _lines_amt := 0.0
var _trail_mi: MeshInstance3D
var _trail_mesh: ImmediateMesh
var _ribbons: Array = [[], [], []]   # body, right tip, left tip: arrays of {pos, age, life, w}
var _f := Vector3.FORWARD            # the bird's frame: forward, up
var _tail_dir := Vector3.DOWN
var _spread := 0.2
var _sweep := 0.2
var _dih := -0.5
var _grow := 0.0
var _streak := 0.0
var _erode := 0.0
var _glow := 0.0
var _hoop_t := 0.0
var _released := false
var _gone := false
var _busy := 0.0                     # seconds until the last one-shot has finished
var _tips := [Vector3.ZERO, Vector3.ZERO]


func setup(player) -> void:
	p = player
	skin = Worn.of(p)
	Worn.recolour(self, COLORS, skin)
	top_level = true
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	global_transform = Transform3D.IDENTITY
	_ensure_meshes()
	_f = p.flat_forward()
	for i in 2:
		var m := FireFx._mat(_sh(WingShader), {"seed": 0.3 + i * 1.7, "span": WING_SPAN, "grow": 0.0, "feathers": 11.0, "cup": 0.28,
				"core_a": CORE_A, "core_b": CORE_B, "body_a": BODY_A, "body_b": BODY_B,
				"plasma_a": PLASMA_A, "plasma_b": PLASMA_B})
		_wings.append(_mesh_node(_grid, m, 3))
		_wing_mats.append(m)
	for i in 2:
		var m2 := FireFx._mat(_sh(WingShader), {"seed": 4.1 + i * 2.3, "span": TAIL_LEN, "grow": 0.0, "feathers": 5.0,
				"a_lead": -PI * 0.5 + 0.3, "a_trail": -PI * 0.5 - 0.3, "a_fold": -PI * 0.5, "inner_len": 1.0,
				"cup": 0.0, "base_len": 0.2, "streak": 1.0, "speed": 1.2, "sym": 1.0,
				"core_a": CORE_A, "core_b": CORE_B, "body_a": BODY_A, "body_b": BODY_B,
				"plasma_a": PLASMA_A, "plasma_b": PLASMA_B})
		_tails.append(_mesh_node(_grid, m2, 2))
		_tail_mats.append(m2)
	_halo_mat = FireFx._mat(_sh(HaloShader), {"col": HALO_ULT, "intensity": 0.0})
	_halo = _mesh_node(_quad, _halo_mat, 0)
	_lines_mat = FireFx._mat(_sh(LinesShader), {"amount": 0.0})
	_lines = _mesh_node(_tube, _lines_mat, 4)
	_lines.visible = false
	_trail_mesh = ImmediateMesh.new()
	_trail_mi = _mesh_node(_trail_mesh, FireFx._mat(_sh(TrailShader), {}), 0)
	_trail_mi.extra_cull_margin = 1000.0
	Worn.made("fire:ult", self, skin)


# ---------------------------------------------------------------- building blocks

func _sh(shader: Shader) -> Shader:
	return Worn.shader(shader, skin)


static func _ensure_meshes() -> void:
	if _grid != null:
		return
	# Flat UV grid: the wing shader places every vertex itself.
	_grid = _uv_grid(40, 10, false)
	_grid.custom_aabb = AABB(Vector3(-7, -7, -7), Vector3(14, 14, 14))
	# Unit tube along +Z (the kit's flame and speed-line shaders rebuild positions from UV).
	_tube = _uv_grid(24, 18, true)
	_quad = QuadMesh.new()
	_quad.size = Vector2(1, 1)
	_sphere = SphereMesh.new()
	_sphere.radius = 1.0
	_sphere.height = 2.0
	_sphere.radial_segments = 96
	_sphere.rings = 48
	_torus = TorusMesh.new()
	_torus.inner_radius = 0.92
	_torus.outer_radius = 1.0
	_torus.rings = 64
	_torus.ring_segments = 8


static func _uv_grid(nu: int, nv: int, tube: bool) -> ArrayMesh:
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	for j in nv + 1:
		var v := float(j) / nv
		for i in nu + 1:
			var u := float(i) / nu
			verts.append(Vector3(cos(u * TAU), sin(u * TAU), v) if tube else Vector3(u, v, 0.0))
			uvs.append(Vector2(u, v))
	for j in nv:
		for i in nu:
			var a := j * (nu + 1) + i
			var b := a + 1
			var c := a + nu + 1
			var d := c + 1
			idx.append_array([a, c, b, b, c, d])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


func _mesh_node(mesh: Mesh, mat: Material, priority := 0, parent: Node = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	if mat is ShaderMaterial:
		mat.render_priority = priority
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = 16.0
	(parent if parent else self).add_child(mi)
	return mi


func _need(secs: float) -> void:
	_busy = maxf(_busy, secs)


# ---------------------------------------------------------------- per frame

func update(delta: float, phase: String, k: float, dir: Vector3) -> void:
	_t += delta
	_busy = maxf(0.0, _busy - delta)
	if p == null or not is_instance_valid(p):
		return
	var centre: Vector3 = p.visual_position()
	var flat: Vector3 = p.flat_forward()
	var vel: Vector3 = p.velocity
	var flying := not _released and not _gone

	if flying:
		# Pose targets for this beat.
		var spread := 1.0
		var sweep := 0.0
		var dih := 0.4
		var streak := 0.0
		var flap := 0.0
		var f_want := flat
		var glow := 0.35
		match phase:
			"rise":
				var e := k * k * (3.0 - 2.0 * k)
				spread = lerpf(0.3, 1.0, e)
				dih = lerpf(-0.75, 0.2, e)          # thrown down at launch, lifting as she climbs
				sweep = 0.25
				flap = sin(_t * 15.0) * 0.3 * (1.0 - e)
				streak = 0.6 * (1.0 - e)
				glow = 0.45
			"hang":
				spread = 1.0
				dih = 0.32
				sweep = 0.22 + 0.3 * sin(k * PI)     # one slow beat of the wings, forward and back
				flap = sin(_t * 8.0) * 0.07
				glow = 0.6
			"dive":
				spread = 0.7
				dih = 0.45
				sweep = 0.95
				flap = sin(_t * 26.0) * 0.035
				streak = 1.0
				f_want = dir
				glow = 0.5
		var a := 1.0 - exp(-11.0 * delta)
		_spread = lerpf(_spread, spread, a)
		_sweep = lerpf(_sweep, sweep, a)
		_dih = lerpf(_dih, dih, a)
		_streak = lerpf(_streak, streak, a)
		_glow = lerpf(_glow, glow, a)
		_grow = move_toward(_grow, 1.0, delta / 0.2)
		if f_want.length() > 0.01:
			_f = _f.slerp(f_want.normalized(), 1.0 - exp(-9.0 * delta)).normalized()
		_place_wings(centre, flat, flap)
		_place_tail(centre, vel, delta)
		_feed_ribbons(centre, phase)
		_update_hoops(delta, phase, centre, dir)
	elif not _gone:
		# Burning away.
		_erode += delta / BURN_AWAY
		_glow = lerpf(_glow, 0.0, 1.0 - exp(-8.0 * delta))
		for m in _wing_mats:
			m.set_shader_parameter("erode", _erode)
		for m in _tail_mats:
			m.set_shader_parameter("erode", _erode)
		_place_wings(centre, flat, 0.0)
		_place_tail(centre, vel, delta)
		if _erode >= 1.0:
			_gone = true
			for w in _wings:
				w.visible = false
			for tl in _tails:
				tl.visible = false
			_halo.visible = false

	# Glow behind her (pushed away from the lens so it never washes over the character).
	var cam := get_viewport().get_camera_3d()
	if cam != null and not _gone:
		var away := (centre - cam.global_position).normalized()
		_halo.global_transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 8.5), centre + away * 1.2 + Vector3.UP * 0.3)
		_halo_mat.set_shader_parameter("intensity", _glow * (0.92 + 0.08 * sin(_t * 31.0)))
	_update_lines(delta, phase == "dive" and flying, centre, vel)
	_update_ribbons(delta)


func _frame_up(flat: Vector3) -> Vector3:
	var u := Vector3.UP - _f * Vector3.UP.dot(_f)
	if u.length() < 0.05:
		u = -flat if _f.y < 0.0 else flat
	return u.normalized()


func _place_wings(centre: Vector3, flat: Vector3, flap: float) -> void:
	var up := _frame_up(flat)
	var right := _f.cross(up).normalized()
	var back := -_f
	var a_lead := lerpf(0.8, 0.5, _streak)
	var a_trail := lerpf(-1.15, -0.55, _streak)
	for i in 2:
		var s := 1.0 if i == 0 else -1.0
		var out := right * s * cos(_sweep) + back * sin(_sweep)
		out = (out * cos(_dih) + up * sin(_dih)).normalized()
		var y := (up - out * up.dot(out)).normalized()
		var z := out.cross(y) * s
		var origin := centre + up * 0.42 + right * s * 0.14 + back * 0.2
		if p.get("view") != null and p.view.on:
			origin += _f * 2.2 + right * s * 1.5 - up * 0.5      # first person: the wings beat at the edges of the view
		var xf := Transform3D(Basis(out, y, z), origin)
		var wing: MeshInstance3D = _wings[i]
		wing.global_transform = xf
		var m: ShaderMaterial = _wing_mats[i]
		m.set_shader_parameter("spread", _spread)
		m.set_shader_parameter("grow", _grow)
		m.set_shader_parameter("flap", flap)
		m.set_shader_parameter("streak", _streak)
		m.set_shader_parameter("a_lead", a_lead)
		m.set_shader_parameter("a_trail", a_trail)
		m.set_shader_parameter("span", WING_SPAN * lerpf(1.0, 1.2, _streak))
		# Where the longest feather ends (for the wingtip ribbons).
		var ang := lerpf(-1.35, lerpf(a_lead, a_trail, 0.15), _spread) + flap
		var r := WING_SPAN * lerpf(1.0, 1.2, _streak) * _grow * 0.9
		_tips[i] = xf * Vector3(cos(ang) * r, sin(ang) * r, 0.2 * r)


func _place_tail(centre: Vector3, vel: Vector3, delta: float) -> void:
	var want := Vector3.DOWN
	if vel.length() > 4.0:
		want = -vel.normalized()
	_tail_dir = _tail_dir.slerp(want, 1.0 - exp(-7.0 * delta)).normalized()
	var up := _frame_up(p.flat_forward())
	var right := _f.cross(up).normalized()
	var x := right - _tail_dir * right.dot(_tail_dir)
	if x.length() < 0.05:
		x = up - _tail_dir * up.dot(_tail_dir)
	x = x.normalized()
	var y := -_tail_dir
	var z := x.cross(y)
	var origin := centre - up * 0.2 + _f * 0.12
	for i in 2:
		var tail: MeshInstance3D = _tails[i]
		tail.global_transform = Transform3D(Basis(x, y, z) if i == 0 else Basis(z, y, -x), origin)
		var m: ShaderMaterial = _tail_mats[i]
		m.set_shader_parameter("grow", _grow * (1.0 if i == 0 else 0.86))
		m.set_shader_parameter("spread", lerpf(0.75, 1.0, _spread))
		m.set_shader_parameter("flap", sin(_t * 6.0 + i * 1.7) * 0.06)


func _update_hoops(delta: float, phase: String, centre: Vector3, dir: Vector3) -> void:
	if phase != "dive":
		_hoop_t = 0.12
		return
	_hoop_t -= delta
	if _hoop_t <= 0.0:
		_hoop_t = 0.14
		_ring(centre - dir * 1.4, dir, 1.0, 4.6, 0.5, RING_A, RING_B, 0.24, 0.035)


func _update_lines(delta: float, on: bool, centre: Vector3, vel: Vector3) -> void:
	var sp := vel.length()
	_lines_amt = lerpf(_lines_amt, clampf((sp - 28.0) / 20.0, 0.0, 1.0) if on else 0.0, 1.0 - exp(-8.0 * delta))
	if _lines_amt < 0.03 or sp < 4.0:
		_lines.visible = false
		return
	_lines.visible = true
	var d := vel / sp
	var bs := FireFx._basis_z(-d)
	var length := 24.0
	_lines.global_transform = Transform3D(Basis(bs.x * 3.4, bs.y * 3.4, bs.z * length), centre + d * length * 0.5)
	_lines_mat.set_shader_parameter("amount", _lines_amt)


# ---------------------------------------------------------------- ribbons

func _feed_ribbons(centre: Vector3, phase: String) -> void:
	if phase != "rise" and phase != "dive":
		return
	var srcs := [centre, _tips[0], _tips[1]]
	var widths := [1.25, 0.42, 0.42]
	var lives := [1.5, 0.9, 0.9]
	for i in 3:
		if i > 0 and phase != "dive":
			continue                      # wingtip ribbons only in the dive (in the climb they read as poles)
		var pts: Array = _ribbons[i]
		var pos: Vector3 = srcs[i]
		if pts.size() >= 2 and pts[-1].pos.distance_to(pos) > 12.0:
			pts.clear()
		if pts.size() < 2:
			pts.append({"pos": pos, "age": 0.0, "life": lives[i], "w": widths[i]})
			pts.append({"pos": pos, "age": 0.0, "life": lives[i], "w": widths[i]})
			continue
		var head: Dictionary = pts[-1]
		head.pos = pos
		head.age = 0.0
		if pts[-2].pos.distance_to(pos) > 0.7:
			pts.append({"pos": pos, "age": 0.0, "life": lives[i], "w": widths[i]})
		if pts.size() > 140:
			pts.pop_front()


func _update_ribbons(delta: float) -> void:
	_trail_mesh.clear_surfaces()
	var cam := get_viewport().get_camera_3d()
	var any := false
	for pts in _ribbons:
		for pt in pts:
			pt.age += delta
		while not pts.is_empty() and pts[0].age > pts[0].life:
			pts.pop_front()
		if pts.size() >= 2:
			any = true
	if not any or cam == null:
		return
	var cpos := cam.global_position
	_trail_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for pts in _ribbons:
		var n: int = pts.size()
		if n < 2:
			continue
		var pl := Vector3.ZERO
		var pr := Vector3.ZERO
		var pa := 0.0
		var pd := 0.0
		var acc := 0.0
		for i in n:
			var a: Vector3 = pts[maxi(i - 1, 0)].pos
			var b: Vector3 = pts[mini(i + 1, n - 1)].pos
			var pos: Vector3 = pts[i].pos
			var side := (b - a).cross(cpos - pos)
			if side.length_squared() < 0.000001:
				side = Vector3.UP
			side = side.normalized() * pts[i].w * 0.5 * clampf(cpos.distance_to(pos) / 16.0, 1.0, 6.0)
			var l := pos - side
			var r := pos + side
			var age: float = clampf(pts[i].age / pts[i].life, 0.0, 1.0)
			if i > 0:
				acc += pos.distance_to(pts[i - 1].pos)
				_tv(pl, Vector2(pa, 0.0), pd)
				_tv(pr, Vector2(pa, 1.0), pd)
				_tv(l, Vector2(age, 0.0), acc)
				_tv(pr, Vector2(pa, 1.0), pd)
				_tv(r, Vector2(age, 1.0), acc)
				_tv(l, Vector2(age, 0.0), acc)
			pl = l
			pr = r
			pa = age
			pd = acc
	_trail_mesh.surface_end()


func _tv(pos: Vector3, uv: Vector2, dist: float) -> void:
	_trail_mesh.surface_set_uv(uv)
	_trail_mesh.surface_set_uv2(Vector2(dist, 0.0))
	_trail_mesh.surface_add_vertex(pos)


# ---------------------------------------------------------------- one-shots

func _ring(pos: Vector3, axis: Vector3, r0: float, r1: float, dur: float, col: Color, col2: Color,
		gaps := 0.0, thin_end := 0.03, priority := 4, thin_start := 0.02) -> void:
	var m := FireFx._mat(_sh(RingShader), {"col": col, "col2": col2, "gaps": gaps, "seed": randf() * 10.0, "alpha": 1.0})
	var mi := _mesh_node(_torus, m, priority)
	mi.global_transform = Transform3D(Fx.basis_from_up(axis.normalized()).scaled(Vector3.ONE * r0), pos)
	var tw := mi.create_tween()
	tw.set_parallel(true)
	tw.tween_property(mi, "scale", Vector3.ONE * r1, dur).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	m.set_shader_parameter("thin", thin_start)
	tw.tween_method(func(v: float) -> void: m.set_shader_parameter("thin", v), thin_start, maxf(thin_end, thin_start), dur)
	tw.tween_method(func(v: float) -> void: m.set_shader_parameter("alpha", v), 1.0, 0.0, dur * 0.45).set_delay(dur * 0.55)
	tw.tween_method(func(v: float) -> void: m.set_shader_parameter("gaps", v), gaps, gaps + 0.45, dur)
	tw.chain().tween_callback(mi.queue_free)
	_need(dur + 0.1)


func _flash(pos: Vector3, size: float, dur: float, col: Color, star := 1.0) -> void:
	var m := FireFx._mat(_sh(HaloShader), {"col": col, "intensity": 1.0, "star": star})
	var mi := _mesh_node(_quad, m, 6)
	mi.global_transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * size * 0.6), pos)
	var tw := mi.create_tween()
	tw.set_parallel(true)
	tw.tween_property(mi, "scale", Vector3.ONE * size, dur).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	tw.tween_method(func(v: float) -> void: m.set_shader_parameter("intensity", v), 1.0, 0.0, dur).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(mi.queue_free)
	_need(dur + 0.1)


## A layered flame tongue (plasma, body, core) from `pos` along `dir`: swells to `length`, then dies.
func _tongue(pos: Vector3, dir: Vector3, length: float, radius: float, rise: float, dur: float, travel := 0.0, delay := 0.0) -> void:
	var root := Node3D.new()
	add_child(root)
	root.global_transform = Transform3D(FireFx._basis_z(dir), pos)
	var cols := [[PLASMA_A, PLASMA_B], [BODY_A, BODY_B], [CORE_A, CORE_B]]
	var tw := root.create_tween()
	tw.set_parallel(true)
	for li in 3:
		var L: Dictionary = LAYERS[li]
		var m := FireFx._mat(_sh(FlameShader), {"seed": randf() * 9.0, "lobes": L.lobes, "twist": L.twist, "base_len": L.base,
				"soft": L.soft, "split": L.split, "alpha": 1.0, "speed": L.speed * 1.2, "licks": L.licks,
				"len": length * L.l, "radius": radius * L.r, "col_a": cols[li][0], "col_b": cols[li][1],
				"power": 0.2 if delay <= 0.0 else 0.0, "wobble": 0.1})
		_mesh_node(_tube, m, 2 + li, root)
		tw.tween_method(func(v: float) -> void: m.set_shader_parameter("power", v), 0.2, 1.0, rise) \
				.set_delay(delay).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
		tw.tween_method(func(v: float) -> void: m.set_shader_parameter("power", v), 1.0, 0.0, dur - rise) \
				.set_delay(delay + rise).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	if travel > 0.0:
		tw.tween_property(root, "global_position", pos + dir * travel, dur).set_delay(delay).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.chain().tween_callback(root.queue_free)
	_need(delay + dur + 0.1)


func launch(feet: Vector3, on_floor: bool) -> void:
	if Worn.effect("fire:ult_start", self, p, [feet, on_floor], skin):
		return
	_flash(feet + Vector3.UP * 0.6, 9.0, 0.2, FLASH_LAUNCH, 1.0)
	var hit: Dictionary = p.ray(feet + Vector3.UP * 0.5, feet + Vector3.DOWN * 5.0)
	if on_floor or not hit.is_empty():
		var at: Vector3 = hit.position if not hit.is_empty() else feet
		var n: Vector3 = hit.normal if not hit.is_empty() else Vector3.UP
		_ring(at + n * 0.2, n, 0.8, 8.0, 0.5, RING_A, RING_B, 0.0, 0.036, 1, 0.02)
		_ring(at + n * 0.2, n, 0.5, 5.0, 0.6, HOOP_A, HOOP_B, 0.2, 0.03, 1)
		var bs := Fx.basis_from_up(n)
		for i in 7:
			var ang := (float(i) + randf() * 0.6) / 7.0 * TAU
			var d: Vector3 = (bs * Vector3(cos(ang), 0.28, sin(ang))).normalized()
			_tongue(at + n * 0.3 + d * 1.0, -d, 2.6, 0.34, 0.1, 0.6, -4.5)


func apex() -> void:
	if Worn.effect("fire:ult_apex", self, p, [], skin):
		return
	var c: Vector3 = p.visual_position()
	var cam := get_viewport().get_camera_3d()
	var away := Vector3.ZERO
	if cam != null:
		away = (c - cam.global_position).normalized() * 1.5
	_flash(c + away + Vector3.UP * 0.4, 20.0, 0.34, FLASH_APEX, 1.0)
	_ring(c, Vector3.UP, 1.5, 9.0, 0.6, RING_A, RING_B, 0.1, 0.036, 4, 0.026)
	_ring(c, Vector3.UP, 1.0, 6.0, 0.7, HOOP_A, HOOP_B, 0.25, 0.034, 4, 0.024)


func dive_start(dir: Vector3) -> void:
	if Worn.effect("fire:ult_dive", self, p, [dir], skin):
		return
	var c: Vector3 = p.visual_position()
	_ring(c - dir * 0.5, dir, 1.2, 7.0, 0.5, HOOP_B, HOOP_C, 0.0, 0.036, 4, 0.024)
	_ring(c - dir * 1.5, dir, 0.8, 5.0, 0.6, RING_A, RING_C, 0.15, 0.034, 4, 0.02)


## The landing: a fireball `radius` across the ground, a pillar of flame, darts, rings and the scorch.
func impact(point: Vector3, normal: Vector3, radius: float) -> void:
	_ensure_meshes()
	if Worn.effect("fire:ult_impact", self, p, [point, normal, radius], skin):
		return
	var up := normal.normalized() if normal.length() > 0.5 else Vector3.UP
	var k := radius / 6.0 * 0.9            # relative to the kit's Blast (a 6 m ring)
	var seed := randf() * 10.0
	var root := Node3D.new()
	add_child(root)
	root.global_transform = Transform3D(Fx.basis_from_up(up).rotated(up, randf() * TAU), point + up * 0.3)

	_flash(point + up * 1.0, radius * 1.9, 0.22, FLASH_IMPACT, 1.0)

	# Three nested shells burst out and are eaten away hottest first: the plasma lingers and curls.
	var shells := [
		[2.45, PLASMA_A, PLASMA_B, 0.46, 0.3, 1.05, 0.3],
		[2.05, BODY_A, BODY_B, 0.5, 0.24, 0.82, 0.4],
		[1.4, CORE_A, CORE_B, 0.4, 0.12, 0.58, 0.4],
	]
	var tw := root.create_tween()
	tw.set_parallel(true)
	for i in shells.size():
		var s: Array = shells[i]
		var m := FireFx._mat(_sh(BlastShader), {"col_a": s[1], "col_b": s[2], "seed": seed + i * 1.9, "spike": 0.1,
				"erode": 0.0, "alpha": 1.0, "rise": 0.0, "swirl": 0.0, "rim": s[6]})
		var mi := _mesh_node(_sphere, m, 2 + i, root)
		var size: float = s[0] * k
		var end: float = s[5]
		mi.scale = Vector3.ONE * size * 0.22
		tw.tween_property(mi, "scale", Vector3.ONE * size, 0.34).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
		tw.tween_property(mi, "scale", Vector3.ONE * size * 1.16, end - 0.34).set_delay(0.34)
		tw.tween_method(func(v: float) -> void: m.set_shader_parameter("spike", v), 0.1, s[3], 0.28).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_method(func(v: float) -> void: m.set_shader_parameter("erode", v), 0.0, 1.02, end - s[4]).set_delay(s[4]).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
		tw.tween_method(func(v: float) -> void: m.set_shader_parameter("rise", v), 0.0, 0.6, end)
		# Whole for the first instant (the impact frame), then it opens round the lens.
		tw.tween_method(func(v: float) -> void: m.set_shader_parameter("near", v), 0.0, NEAR_CUT, 0.1).set_delay(0.07)
		tw.tween_method(func(v: float) -> void: m.set_shader_parameter("swirl", v), 0.0, 2.6, end).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(root.queue_free)
	_need(1.2)

	# The pillar: the phoenix's own flame thrown back up out of the crater.
	# (A beat late: by then the chase camera, right behind her, has passed the spot.)
	_tongue(point + up * 0.4, up, radius * 1.15, radius * 0.15, 0.16, 0.95, 0.0, 0.17)

	# Flame darts flung clear of the ball.
	var bs := root.global_transform.basis
	for i in 12:
		var ang := (float(i) + randf() * 0.7) / 12.0 * TAU
		var elev := randf_range(0.2, 1.0)
		var d: Vector3 = (bs * Vector3(cos(ang) * cos(elev), sin(elev), sin(ang) * cos(elev))).normalized()
		_tongue(point + up * 0.5 + d * radius * 0.22, -d, randf_range(3.2, 5.0), randf_range(0.42, 0.62), 0.08,
				randf_range(0.7, 1.05), -randf_range(radius * 0.55, radius * 0.95))

	# Shock rings out to the edge of the blast.
	_ring(point + up * 0.3, up, 1.5, radius, 0.55, RING_A, RING_B, 0.0, 0.034, 1, 0.012)
	_ring(point + up * 0.3, up, 1.0, radius * 0.72, 0.65, HOOP_A, HOOP_B, 0.2, 0.034, 1, 0.016)
	_ring(point + up * 0.5, up, 2.0, radius * 1.2, 0.9, PLASMA_B, PLASMA_A, 0.3, 0.036, 1, 0.026)

	_scorch(point, up, radius * 0.8, seed)


## A disc draped over whatever is under the blast (terrain and rock, not built pieces).
func _scorch(point: Vector3, up: Vector3, radius: float, seed: float) -> void:
	var space := get_world_3d().direct_space_state
	var bs := Fx.basis_from_up(up)
	var rings := 9
	var segs := 28
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	var centre := _drape(space, point, up, point)
	verts.append(centre)
	uvs.append(Vector2(0.5, 0.5))
	for j in range(1, rings + 1):
		var rr := float(j) / rings
		for i in segs:
			var a := float(i) / segs * TAU
			var q := Vector2(cos(a), sin(a)) * rr
			var at := point + bs * Vector3(q.x * radius, 0.0, q.y * radius)
			verts.append(_drape(space, at, up, centre + bs * Vector3(q.x * radius, 0.0, q.y * radius)))
			uvs.append(Vector2(0.5, 0.5) + q * 0.5)
	for i in segs:
		idx.append_array([0, 1 + i, 1 + (i + 1) % segs])
	for j in range(1, rings):
		var a0 := 1 + (j - 1) * segs
		var b0 := 1 + j * segs
		for i in segs:
			var i2 := (i + 1) % segs
			idx.append_array([a0 + i, b0 + i, a0 + i2, a0 + i2, b0 + i, b0 + i2])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var m := FireFx._mat(_sh(ScorchShader), {"age": 0.0, "seed": seed})
	# It lies on the ground, not on the player: it belongs to the world, so it cools to the end
	# even if this player switches element, respawns or leaves first.
	var mark := Scorch.new()
	mark.mat = m
	mark.top_level = true
	mark.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_mesh_node(mesh, m, -1, mark)
	mark.at = point
	mark.radius = radius
	mark.add_to_group("burning")
	p.get_parent().add_child(mark)
	mark.global_transform = Transform3D.IDENTITY      # the mesh is in world coordinates


## The mark an impact leaves: cools for SCORCH_LIFE seconds and removes itself.
class Scorch extends Node3D:
	var mat: ShaderMaterial
	var age := 0.0
	var at := Vector3.ZERO
	var radius := 1.0
	var out := false

	## Water lands on it: the embers go black at once, it steams and is soon washed away.
	func douse(pos: Vector3, reach: float) -> void:
		if out or pos.distance_to(at) > reach + radius * 0.8:
			return
		out = true
		age = maxf(age, SCORCH_LIFE * 0.72)
		load("res://scripts/looks/water/water_fx.gd").steam(get_parent(), at, radius * 0.7)

	func _process(delta: float) -> void:
		age += delta
		if age >= SCORCH_LIFE:
			queue_free()
		else:
			mat.set_shader_parameter("age", age / SCORCH_LIFE)


## The ground under `at` (looking along -up), lifted a little; built pieces are looked through.
func _drape(space: PhysicsDirectSpaceState3D, at: Vector3, up: Vector3, fallback: Vector3) -> Vector3:
	var q := PhysicsRayQueryParameters3D.create(at + up * 4.0, at - up * 6.0, 1)
	var skip: Array[RID] = [p.get_rid()]
	for attempt in 4:
		q.exclude = skip
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			break
		if hit.collider != null and hit.collider.is_in_group("structure"):
			skip.append(hit.rid)
			continue
		return hit.position + up * 0.09
	return fallback


# ---------------------------------------------------------------- ending

func release() -> void:
	_released = true


func done() -> bool:
	if not _gone or _busy > 0.0:
		return false
	for pts in _ribbons:
		if pts.size() >= 2:
			return false
	return true

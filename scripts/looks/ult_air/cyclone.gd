extends Node3D
## AIR ultimate "Eye of the Storm": the cyclone drawn round the hero.
## Same language as the rest of air (scripts/looks/air/): curled wind strokes, ripple rings,
## cloud puffs, storm lilac, no debris. Laid out as a funnel:
##   - a calm EYE round the hero (nothing but two thin halo rings inside `eye_radius`)
##   - the swirl WALL further out (strokes + a faint streaked body), flaring above her
##   - a TAIL that narrows down to the ground under her and bends behind when she moves
##   - ripple rings and rolling puffs where the tail meets the floor, a crown of puffs on top
## Everything fades close to the lens, so the chase camera (5.5 m behind) looks through the
## near side of the wall and always sees her.
##
## The ult (scripts/ultimates/air.gd) calls follow() every rendered frame, dissipate() at a
## normal end (then keeps calling follow() until done()), and frees the node on a hard end. Origin = centre of the hero.

const AirFx = preload("res://scripts/looks/air/air_fx.gd")
const Worn = preload("res://scripts/skins/worn.gd")      # the skin these effects wear
const WALL := preload("res://scripts/looks/ult_air/wall.gdshader")
const STROKE := preload("res://scripts/looks/ult_air/stroke.gdshader")   # the air ribbon + the eye window

# ---- shape (metres) ----
var wall_radius := 4.2       # swirl wall, level with the hero
var eye_radius := 2.5        # the calm middle: only the halo rings live here
var top_height := 5.0        # how far the funnel reaches above her
var top_flare := 1.35        # radius at the top = wall_radius * this
var base_radius := 1.5       # radius of the tail where it touches the ground
var max_tail := 28.0         # the tail is not drawn further down than this
var tail_lag := 5.0          # how fast the foot of the tail catches up (1/s)
var tail_max_bend := 7.0     # the foot never trails further than this
# ---- timing ----
var grow_time := 0.55        # s: spins out of her at the start
var end_time := 0.9          # s: unravels at the end
var spin_speed := 2.6        # rad/s of the body

const VIEW_NEAR := 9.5    # a camera nearer than this to her is looking out of the storm: the strokes keep to
const VIEW_FAR := 15.0    # the edges of its screen and every other one is left out; beyond this it is all drawn
const NEAR := 8.5         # strokes are invisible within 0.3 x this of the lens, full beyond it
# Wind strokes of the wall round her: radius share, turns, metres climbed, width, cycles/s, spin (rad/s).
const EYE_STROKES := [
	[1.00, 0.55, 3.2, 0.36, 0.34, 2.6],
	[1.12, 0.40, 2.4, 0.30, 0.41, 3.1],
	[0.94, 0.70, 3.8, 0.40, 0.29, 2.2],
	[1.20, 0.45, 2.8, 0.26, 0.47, 3.5],
	[1.05, 0.60, 3.0, 0.34, 0.37, 2.8],
	[0.98, 0.35, 2.0, 0.28, 0.52, 3.3],
	[1.16, 0.65, 3.4, 0.32, 0.31, 2.4],
	[1.08, 0.50, 2.6, 0.24, 0.44, 3.0],
]
# Strokes of the tail below her.
const TAIL_STROKES := [
	[1.00, 0.60, 4.5, 0.34, 0.42, 3.2],
	[1.15, 0.45, 3.5, 0.28, 0.50, 3.8],
	[0.90, 0.75, 5.0, 0.38, 0.36, 2.8],
	[1.10, 0.50, 3.0, 0.26, 0.58, 4.2],
	[1.00, 0.65, 4.0, 0.32, 0.46, 3.5],
	[1.20, 0.40, 3.2, 0.24, 0.54, 4.0],
]
const HALOS := 2
const RIPPLES := 2
const PUFFS := 5
const CROWN := 4

var age := 0.0
var ending := false
var _end_t := 0.0
var _spin := 0.0
var _bottom := -0.9          # ground under her, relative to the origin (negative)
var _has_ground := true
var _foot := Vector3.ZERO    # world position the foot of the tail has reached
var _foot_ok := false
var _bend := Vector2.ZERO

var _eye: Array = []
var _tail: Array = []
var _halos: Array = []
var _ripples: Array = []
var _puffs: Array = []
var _crown: Array = []
var _wall: MeshInstance3D
var _wall_mat: ShaderMaterial
var _eye_mats: Array = []    # materials that need the hero's position for the eye window
var _stroke_mats: Array = [] # the wind strokes (not the halo rings)
var own_view := true         # false on another player's storm: always drawn in full
var _inside := 0.0           # 1: the camera is inside the storm (her own view)

static var _stroke_meshes := {}


## One curled wind stroke: unit radius, winds `turns` while climbing `climb` metres from y = 0,
## thin tail below, fullest two thirds up, a point at the top that hooks inward.
static func _stroke_mesh(turns: float, climb: float) -> ArrayMesh:
	var key := "%.2f/%.1f" % [turns, climb]
	if not _stroke_meshes.has(key):
		var n := 48
		var pts := PackedVector3Array()
		var taper := PackedFloat32Array()
		for k in n:
			var f := float(k) / float(n - 1)
			var a := turns * TAU * (0.35 * f + 0.65 * f * f)
			var r := 1.0 - 0.28 * pow(smoothstep(0.72, 1.0, f), 2.0)
			pts.append(Vector3(cos(a) * r, f * climb, sin(a) * r))
			taper.append(smoothstep(0.0, 0.5, f) * (1.0 - smoothstep(0.82, 1.0, f)))
		_stroke_meshes[key] = AirFx.ribbon_mesh(pts, false, taper)
	return _stroke_meshes[key]


func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF

	var cyl := CylinderMesh.new()
	cyl.top_radius = 1.0
	cyl.bottom_radius = 1.0
	cyl.height = 1.0
	cyl.radial_segments = 40
	cyl.rings = 14
	cyl.cap_top = false
	cyl.cap_bottom = false
	_wall_mat = ShaderMaterial.new()
	_wall_mat.shader = Worn.shader(WALL)
	_wall_mat.set_shader_parameter("near_fade", NEAR + 1.0)
	_wall = AirFx.mesh_node(cyl, _wall_mat)
	_wall.custom_aabb = AABB(Vector3(-16, -max_tail - 2.0, -16), Vector3(32, max_tail + top_height + 4.0, 32))
	add_child(_wall)

	for group in 2:
		var table: Array = EYE_STROKES if group == 0 else TAIL_STROKES
		for i in table.size():
			var d: Array = table[i]
			var mat: ShaderMaterial = AirFx.ribbon_mat(d[3])
			mat.shader = Worn.shader(STROKE)
			_eye_mats.append(mat)
			_stroke_mats.append(mat)
			mat.set_shader_parameter("soft_head", 0.05)
			mat.set_shader_parameter("soft_tail", 0.3)
			mat.set_shader_parameter("tip_bright", 0.6)
			mat.set_shader_parameter("far_boost", 0.03)
			mat.set_shader_parameter("near_fade", NEAR)
			mat.set_shader_parameter("head", 0.0)
			var mi: MeshInstance3D = AirFx.mesh_node(_stroke_mesh(d[1], d[2]), mat)
			mi.extra_cull_margin = 6.0
			add_child(mi)
			var rec := {"mi": mi, "mat": mat, "rf": d[0], "climb": d[2], "rate": d[4] * randf_range(0.9, 1.1),
				"spin": d[5], "phase": fposmod(i * 0.618 + randf() * 0.1, 1.0), "ang": randf() * TAU}
			if group == 0:
				_eye.append(rec)
			else:
				_tail.append(rec)

	# The eye: two thin broken rings turning round her, the calm middle of the storm.
	for i in HALOS:
		var mat: ShaderMaterial = AirFx.ribbon_mat(0.09)
		mat.shader = Worn.shader(STROKE)
		mat.set_shader_parameter("eye_inner", 0.9)
		mat.set_shader_parameter("eye_outer", 1.7)
		_eye_mats.append(mat)
		mat.set_shader_parameter("dash_count", 3.0 + i)
		mat.set_shader_parameter("dash_fill", 0.62)
		mat.set_shader_parameter("soft_head", 0.0001)
		mat.set_shader_parameter("soft_tail", 0.0001)
		mat.set_shader_parameter("tip_bright", 0.0)
		mat.set_shader_parameter("near_fade", 3.2)
		var mi: MeshInstance3D = AirFx.mesh_node(AirFx.circle_mesh(), mat)
		add_child(mi)
		_halos.append({"mi": mi, "mat": mat, "phase": i * 1.7})

	for i in RIPPLES:
		var mat: ShaderMaterial = AirFx.ribbon_mat(0.18)
		mat.set_shader_parameter("dash_count", 5.0)
		mat.set_shader_parameter("soft_head", 0.0001)
		mat.set_shader_parameter("soft_tail", 0.0001)
		mat.set_shader_parameter("tip_bright", 0.0)
		mat.set_shader_parameter("far_boost", 0.03)
		mat.set_shader_parameter("scroll", randf())
		var mi: MeshInstance3D = AirFx.mesh_node(AirFx.circle_mesh(), mat)
		add_child(mi)
		_ripples.append({"mi": mi, "mat": mat, "phase": float(i) / RIPPLES})
	for i in PUFFS:
		var mat: ShaderMaterial = AirFx.puff_mat(randf())
		var mi: MeshInstance3D = AirFx.mesh_node(AirFx.quad_mesh(), mat)
		add_child(mi)
		_puffs.append({"mi": mi, "mat": mat, "phase": float(i) / PUFFS + randf() * 0.1,
			"ang": TAU * i / PUFFS + randf() * 0.5})
	for i in CROWN:
		var mat: ShaderMaterial = AirFx.puff_mat(randf())
		var mi: MeshInstance3D = AirFx.mesh_node(AirFx.quad_mesh(), mat)
		add_child(mi)
		_crown.append({"mi": mi, "mat": mat, "phase": float(i) / CROWN + randf() * 0.15,
			"ang": TAU * i / CROWN + randf()})
	_update(0.0)
	Worn.made("air:ult", self)


## Every rendered frame while the ult runs and while it unravels (it stays round her to the
## end: left behind, the camera would fly through the loose strokes). `centre` = the hero, `ground_y` = world height of
## the ground under her (ignored when has_ground is false: over a void the tail just fades out).
func follow(delta: float, centre: Vector3, ground_y: float, has_ground: bool) -> void:
	if not _foot_ok or _foot.distance_to(centre) > 40.0:
		_foot = centre
		_foot_ok = true
	var f := Vector3(_foot.x, 0, _foot.z).lerp(Vector3(centre.x, 0, centre.z), 1.0 - exp(-tail_lag * delta))
	var lag := Vector3(f.x - centre.x, 0, f.z - centre.z).limit_length(tail_max_bend)
	_foot = Vector3(centre.x + lag.x, ground_y, centre.z + lag.z)
	_has_ground = has_ground
	var want := maxf(ground_y - centre.y, -max_tail) if has_ground else -max_tail
	want = minf(want, -0.9)
	_bottom = want if absf(want - _bottom) > 6.0 else lerpf(_bottom, want, minf(1.0, 14.0 * delta))
	# The bend only shows once there is a tail to bend.
	var tail_k := clampf((-_bottom - 1.5) / 5.0, 0.0, 1.0)
	_bend = Vector2(lag.x, lag.z) * tail_k
	global_position = centre
	_update(delta)


## A normal end: unravel (widen, thin out, strokes eaten from the tail) with a last ring and puffs.
func dissipate() -> void:
	if ending:
		return
	ending = true
	_end_t = 0.0
	var fx = AirFx.new()
	fx.dur = 0.8
	fx.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	get_parent().add_child(fx)
	fx.global_transform = Transform3D(Basis.IDENTITY, global_position)
	fx.add_ring(wall_radius * 0.8, wall_radius * 2.3, 0.2, 0.0, 0.6, Vector3(0, 0.2, 0), 7.0, 0.9, NEAR)
	fx.add_ring(wall_radius * 0.6, wall_radius * 1.7, 0.12, 0.08, 0.55, Vector3(0, 2.6, 0), 5.0, 0.8, NEAR)
	for i in 6:
		var a := TAU * (i + randf() * 0.6) / 6.0
		var d := Vector3(cos(a), 0, sin(a))
		fx.add_puff(d * wall_radius + Vector3(0, randf_range(-0.5, 2.5), 0), d * 3.0 + Vector3(0, 0.8, 0),
			1.6, 2.8, randf() * 0.1, 0.6 + randf() * 0.15)


func done() -> bool:
	return ending and _end_t >= 1.0


## The burst when the ult starts: ripple rings racing out along the ground, rings climbing,
## a wreath of puffs. One short-lived AirFx node; frees itself.
static func burst(root: Node, feet: Vector3, centre: Vector3, radius: float) -> void:
	var fx = AirFx.new()
	fx.dur = 1.0
	fx.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	root.add_child(fx)
	fx.global_transform = Transform3D(Basis.IDENTITY, centre)
	var down := feet.y - centre.y + 0.15
	fx.add_ring(0.8, radius * 2.6, 0.3, 0.0, 0.7, Vector3(0, down, 0), 7.0, 1.0, NEAR)
	fx.add_ring(0.6, radius * 1.7, 0.2, 0.08, 0.6, Vector3(0, down, 0), 5.0, 0.95, NEAR)
	fx.add_ring(0.5, radius * 1.25, 0.16, 0.05, 0.55, Vector3(0, 1.6, 0), 5.0, 0.9, NEAR)
	fx.add_ring(0.4, radius * 1.0, 0.12, 0.12, 0.5, Vector3(0, 3.6, 0), 4.0, 0.85, NEAR)
	for i in 8:
		var a := TAU * (i + randf() * 0.5) / 8.0
		var d := Vector3(cos(a), 0, sin(a))
		fx.add_puff(d * 1.2 + Vector3(0, down + 0.4, 0), d * radius * 1.1 + Vector3(0, 0.5, 0),
			1.0, 2.4 + randf() * 0.6, randf() * 0.06, 0.6 + randf() * 0.2)


func _radius_at(y: float) -> float:
	if y >= 0.0:
		return wall_radius * lerpf(1.0, top_flare, clampf(y / top_height, 0.0, 1.0))
	var k := clampf(y / minf(_bottom, -0.01), 0.0, 1.0)
	return lerpf(wall_radius, _foot_radius(), smoothstep(0.0, 1.0, k))


## The tail only narrows once there is room for one.
func _foot_radius() -> float:
	return lerpf(wall_radius, base_radius, clampf((-_bottom - 0.9) / 7.0, 0.0, 1.0))


func _bend_at(y: float) -> Vector3:
	if y >= 0.0:
		return Vector3.ZERO
	var k := clampf(y / minf(_bottom, -0.01), 0.0, 1.0)
	return Vector3(_bend.x, 0, _bend.y) * k * k


func _stroke(sk: Dictionary, y0: float, y1: float, grow: float, out: float, e: float, show: bool) -> void:
	var mi: MeshInstance3D = sk.mi
	if not show:
		mi.visible = false
		return
	var mat: ShaderMaterial = sk.mat
	var c: float = fposmod(age * sk.rate + sk.phase, 1.0)
	var y: float = lerpf(y0, maxf(y1 - sk.climb * 0.7, y0), c)
	var r: float = _radius_at(y + sk.climb * 0.5) * sk.rf * grow * (1.0 + 0.7 * e)
	mi.visible = true
	mi.transform = Transform3D(Basis(Vector3.UP, -(sk.ang + age * sk.spin)).scaled(Vector3(r, 1.0, r)),
		Vector3(0, y, 0) + _bend_at(y + sk.climb * 0.5))
	mat.set_shader_parameter("head", smoothstep(0.0, 0.16, c) * 1.06)
	mat.set_shader_parameter("tail", maxf(smoothstep(0.72, 1.0, c), e * 1.15) * 1.05 - 0.05)
	mat.set_shader_parameter("alpha", out)


func _update(delta: float) -> void:
	age += delta
	_spin += spin_speed * delta
	if ending:
		_end_t = minf(1.0, _end_t + delta / maxf(end_time, 0.05))
	var e := _end_t
	var ee := 1.0 - pow(1.0 - e, 2.0)
	var rise := clampf(age / maxf(grow_time, 0.05), 0.0, 1.0)
	var grow := lerpf(0.3, 1.0, 1.0 - pow(1.0 - rise, 3.0))
	var out := (1.0 - smoothstep(0.1, 0.85, e)) * smoothstep(0.0, 0.5, rise)
	var tail_len := -_bottom
	var tail_k := clampf((tail_len - 1.5) / 3.0, 0.0, 1.0)

	var eye := global_position + Vector3(0, 0.1, 0)
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	var want_in := 0.0
	if cam != null and own_view:
		want_in = 1.0 - smoothstep(VIEW_NEAR, VIEW_FAR, cam.global_position.distance_to(global_position))
	_inside = want_in if age < 0.1 else lerpf(_inside, want_in, minf(1.0, 6.0 * delta))
	_wall_mat.set_shader_parameter("view_clear", _inside)
	for m in _stroke_mats:
		m.set_shader_parameter("view_clear", _inside)
	var thin := 1.0 - _inside          # every other stroke, puff and ripple is left out of her own view
	_wall_mat.set_shader_parameter("eye_pos", eye)
	for m in _eye_mats:
		m.set_shader_parameter("eye_pos", eye)
	_wall_mat.set_shader_parameter("y_top", top_height)
	_wall_mat.set_shader_parameter("y_bot", _bottom)
	_wall_mat.set_shader_parameter("r_mid", wall_radius * grow * (1.0 + 0.7 * ee))
	_wall_mat.set_shader_parameter("r_top", wall_radius * top_flare * grow * (1.0 + 0.9 * ee))
	_wall_mat.set_shader_parameter("r_bot", _foot_radius() * grow * (1.0 + 0.7 * ee))
	_wall_mat.set_shader_parameter("bend", _bend)
	_wall_mat.set_shader_parameter("spin", _spin)
	_wall_mat.set_shader_parameter("reveal", rise)
	_wall_mat.set_shader_parameter("alpha", out * (1.0 - e))

	for i in _eye.size():
		var k := 1.0 if i % 2 == 0 else thin
		_stroke(_eye[i], maxf(-1.6, _bottom), top_height, grow, out * k, e, k > 0.02)
	for i in _tail.size():
		var k := 1.0 if i % 2 == 0 else thin
		_stroke(_tail[i], _bottom, -1.0, grow, out * tail_k * k, e, tail_k * k > 0.02)

	for h in _halos:
		var mi: MeshInstance3D = h.mi
		var i: float = h.phase
		mi.position = Vector3(0, -0.35 + i * 0.75, 0)
		mi.scale = Vector3.ONE * (eye_radius + i * 0.28) * grow * (1.0 + 1.2 * ee)
		mi.rotation = Vector3(sin(age * 1.1 + i * 3.0) * 0.16, 0.0, cos(age * 0.9 + i * 2.0) * 0.16)
		h.mat.set_shader_parameter("scroll", age * (0.55 if i < 1.0 else -0.4))
		h.mat.set_shader_parameter("alpha", out * 0.9)
		h.mat.set_shader_parameter("dash_fill", lerpf(0.62, 0.2, e))

	var foot := Vector3(_bend.x, _bottom + 0.14, _bend.y)
	var floor_on := _has_ground and tail_len < max_tail - 0.5
	var fr := maxf(_foot_radius(), base_radius) * grow
	for r in _ripples:
		var f := fposmod(age * 0.9 + r.phase, 1.0)
		var mi: MeshInstance3D = r.mi
		mi.visible = floor_on
		mi.position = foot
		mi.scale = Vector3.ONE * fr * lerpf(0.7, 2.1, 1.0 - pow(1.0 - f, 2.0))
		r.mat.set_shader_parameter("width", 0.2 * (1.0 - 0.7 * f))
		r.mat.set_shader_parameter("dash_fill", lerpf(1.25, 0.3, smoothstep(0.3, 1.0, f)))
		r.mat.set_shader_parameter("alpha", (1.0 - smoothstep(0.7, 1.0, f)) * out)
	for p in _puffs:
		var f := fposmod(age * 0.8 + p.phase, 1.0)
		var mi: MeshInstance3D = p.mi
		mi.visible = floor_on
		var a: float = p.ang + age * 1.4
		var rr := fr * lerpf(0.8, 1.9, 1.0 - pow(1.0 - f, 2.0))
		mi.position = foot + Vector3(cos(a) * rr, 0.4 + f * 1.1, sin(a) * rr)
		mi.scale = Vector3.ONE * lerpf(1.3, 2.3, f)
		p.mat.set_shader_parameter("t", f)
		p.mat.set_shader_parameter("alpha", out * thin)
	for p in _crown:
		var f := fposmod(age * 0.5 + p.phase, 1.0)
		var mi: MeshInstance3D = p.mi
		var a: float = p.ang + age * 0.9
		var rr := wall_radius * top_flare * grow * lerpf(0.75, 1.35, 1.0 - pow(1.0 - f, 2.0)) * (1.0 + 0.6 * ee)
		mi.position = Vector3(cos(a) * rr, top_height - 1.6 + f * 1.8, sin(a) * rr)
		mi.scale = Vector3.ONE * lerpf(1.8, 3.2, f)
		mi.visible = rise >= 1.0 and thin > 0.02
		p.mat.set_shader_parameter("t", f)
		p.mat.set_shader_parameter("alpha", out * thin)

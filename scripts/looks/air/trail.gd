extends MeshInstance3D
## AIR: a soft ribbon left behind a moving point (hands while gliding, the body at speed).
## Feed it world positions with push(); it fades its own tail and can be switched off
## smoothly with `on`.
## The ribbon can corkscrew around the direction of travel (a wingtip vortex): seen from
## behind it reads as a spiral, from the side as a wave, never as a straight pole. The curve
## is rebuilt smoothly between samples, so it looks the same at any frame rate.

const AirFx = preload("res://scripts/looks/air/air_fx.gd")

var life := 0.5          # seconds a point stays in the ribbon
var width := 0.12
var strength := 1.0
var on := false
var swirl_radius := 0.0  # corkscrew radius in metres (0 = plain ribbon)
var swirl_speed := 12.0  # radians per second (negative spins the other way)
var swirl_phase := 0.0
var spread0 := 0.3       # share of the radius at the head...
var spread1 := 1.5       # ...and at the tail: the corkscrew opens as it ages

var _pts: Array = []     # [pos, birth time, axis x, axis y]
var _clock := 0.0
var _alpha := 0.0
var _mat: ShaderMaterial
var _im: ImmediateMesh


func _ready() -> void:
	top_level = true
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	global_transform = Transform3D.IDENTITY
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	extra_cull_margin = 4.0
	_im = ImmediateMesh.new()
	mesh = _im
	_mat = AirFx.ribbon_mat(width)
	_mat.set_shader_parameter("tip_bright", 0.0)
	_mat.set_shader_parameter("soft_head", 0.0001)
	_mat.set_shader_parameter("soft_tail", 0.0001)
	_mat.set_shader_parameter("edge", 0.3)
	_mat.set_shader_parameter("max_ang", 0.08)
	_mat.set_shader_parameter("near_fade", 3.2)
	material_override = _mat


## `ax`, `ay`: two unit vectors across the direction of travel (only needed for a corkscrew).
func push(pos: Vector3, delta: float, ax := Vector3.RIGHT, ay := Vector3.UP) -> void:
	_clock += delta
	_alpha = move_toward(_alpha, strength if on else 0.0, delta * (4.0 if on else 2.5))
	if on:
		# A teleport (respawn, checkpoint) must not draw a ribbon across the map.
		if not _pts.is_empty() and (_pts[0][0] as Vector3).distance_squared_to(pos) > 36.0:
			_pts.clear()
		_pts.push_front([pos, _clock, ax, ay])
	while not _pts.is_empty() and _clock - _pts[-1][1] > life:
		_pts.pop_back()
	_im.clear_surfaces()
	visible = _alpha > 0.01 and _pts.size() >= 3
	if not visible:
		if _alpha <= 0.01:
			_pts.clear()
		return
	_mat.set_shader_parameter("alpha", _alpha)
	_mat.set_shader_parameter("width", width)

	# Resample the path at an even, fine time step (Catmull-Rom through the samples).
	var n := _pts.size()
	var wpos := PackedVector3Array()
	var us := PackedFloat32Array()
	var step := 1.0 / 90.0
	for i in n - 1:
		var p0: Vector3 = _pts[maxi(i - 1, 0)][0]
		var p1: Vector3 = _pts[i][0]
		var p2: Vector3 = _pts[i + 1][0]
		var p3: Vector3 = _pts[mini(i + 2, n - 1)][0]
		var t1: float = _pts[i][1]
		var t2: float = _pts[i + 1][1]
		var subs := clampi(int(ceil((t1 - t2) / step)), 1, 24)
		for k in subs:
			var f := float(k) / float(subs)
			var t := lerpf(t1, t2, f)
			var u := clampf((_clock - t) / life, 0.0, 1.0)
			var c := p1.cubic_interpolate(p2, p0, p3, f)
			if swirl_radius > 0.0:
				var ph := t * swirl_speed + swirl_phase
				var ax1: Vector3 = (_pts[i][2] as Vector3).lerp(_pts[i + 1][2], f)
				var ay1: Vector3 = (_pts[i][3] as Vector3).lerp(_pts[i + 1][3], f)
				c += (ax1 * cos(ph) + ay1 * sin(ph)) * swirl_radius * lerpf(spread0, spread1, u)
			wpos.append(c)
			us.append(u)
	var m := wpos.size()
	if m < 3:
		visible = false
		return
	_im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in m:
		var tan := (wpos[mini(i + 1, m - 1)] - wpos[maxi(i - 1, 0)]).normalized()
		var u := us[i]
		# Thin where it leaves the body, fullest a little behind, long taper to nothing.
		var w := smoothstep(0.0, 0.12, u) * pow(1.0 - u, 1.4)
		for side in 2:
			_im.surface_set_normal(tan)
			_im.surface_set_uv(Vector2(u, float(side)))
			_im.surface_set_uv2(Vector2(w, 0.0))
			_im.surface_add_vertex(wpos[i])
	_im.surface_end()

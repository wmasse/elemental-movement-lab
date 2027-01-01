extends Node3D
## The water tendril: a jelly rope from the hand to the anchor.
## Shape = cubic Bezier whose two inner control points hang on damped springs, so the rope
## sags and quivers when slack, pulls straight under load and whips when it is thrown or let go.
## The tube itself is bent in tendril.gdshader; this script only feeds it a few uniforms.

const Fx = preload("res://scripts/fx.gd")
const WaterFx = preload("res://scripts/looks/water/water_fx.gd")

enum { HIDDEN, EXTEND, ATTACHED, RETRACT }

var drops                      # drops.gd pool (optional)
var world: Node                # where one-shot splashes are added
var ray_fn := Callable()       # optional func(a, b) -> Dictionary: world raycast, keeps a slack rope out of walls
var state := HIDDEN
var st_time := 0.0
var ext_dur := 0.15
var zip := false
var hand := Vector3.ZERO
var tip := Vector3.ZERO
var anchor := Vector3.ZERO
var normal := Vector3.UP
var tip_from := Vector3.ZERO

var _o1 := Vector3.ZERO        # spring offsets of the two control points from their rest spots
var _o2 := Vector3.ZERO
var _ov1 := Vector3.ZERO
var _ov2 := Vector3.ZERO
var _prev_r1 := Vector3.ZERO
var _prev_r2 := Vector3.ZERO
var _prev_rv1 := Vector3.ZERO
var _prev_rv2 := Vector3.ZERO
var _has_prev := 0
var _tension := 0.0
var _flow := 0.0
var _wob_t := 0.0
var _quiver := 0.0
var _drip := 0.0
var _p1 := Vector3.ZERO
var _p2 := Vector3.ZERO

var _tube: MeshInstance3D
var _mats: Array = []
var _sucker: MeshInstance3D
var _sucker_mat: ShaderMaterial
var _sucker_k := 0.0
var _strands: Array = []       # thin pale ropes wound round the main one
var _pulse := 0.0
var _cam_dist := 10.0


func _init() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var body := WaterFx.material("tendril", {"outline": 0.0})
	var ink := WaterFx.material("tendril", {"outline": 1.0})
	body.next_pass = ink
	_mats = [body, ink]
	_tube = MeshInstance3D.new()
	_tube.mesh = WaterFx.tube(56, 10)
	_tube.material_override = body
	_tube.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_tube.visible = false
	add_child(_tube)
	# Two thin strands wind round the rope in opposite phase: from the player's end-on view the rope
	# becomes a braid of moving water instead of one slim line.
	for i in 2:
		var sb := WaterFx.material("tendril", {"outline": 0.0, "pale": 0.5 if i == 0 else 0.12, "helix_ph": PI * i})
		var si := WaterFx.material("tendril", {"outline": 1.0, "helix_ph": PI * i})
		sb.next_pass = si
		var smi := MeshInstance3D.new()
		smi.mesh = WaterFx.tube(56, 6)
		smi.material_override = sb
		smi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		smi.visible = false
		add_child(smi)
		_strands.append({"mi": smi, "mats": [sb, si]})
		_mats.append(sb)
		_mats.append(si)
	_sucker_mat = WaterFx.material("splat", {"seed": 0.0})
	_sucker = MeshInstance3D.new()
	_sucker.mesh = WaterFx.flat_quad()
	_sucker.material_override = _sucker_mat
	_sucker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_sucker.visible = false
	add_child(_sucker)


func _param(key: String, value) -> void:
	for m in _mats:
		m.set_shader_parameter(key, value)


## Throw the tendril from `from` to `to`. `n` is the surface normal at the anchor.
func cast(from: Vector3, to: Vector3, n: Vector3, as_zip: bool) -> void:
	state = EXTEND
	st_time = 0.0
	zip = as_zip
	hand = from
	tip = from
	anchor = to
	normal = n
	ext_dur = clampf(from.distance_to(to) / 170.0, 0.09, 0.24)
	_o1 = Vector3.ZERO
	_o2 = Vector3.ZERO
	_ov1 = Vector3.ZERO
	_ov2 = Vector3.ZERO
	_has_prev = 0
	_sucker_k = 0.0
	_sucker.visible = false
	_sucker_mat.set_shader_parameter("seed", randf() * 20.0)


func release() -> void:
	if state == HIDDEN:
		return
	tip_from = tip
	state = RETRACT
	st_time = 0.0
	# let go: the rope springs loose
	var side := (tip - hand).cross(Vector3.UP).normalized()
	_ov1 += (side * randf_range(-1.0, 1.0) + Vector3.UP * 0.6) * 5.0
	_ov2 += (side * randf_range(-1.0, 1.0) + Vector3.UP) * 8.0
	if drops:
		drops.burst(tip, normal, 6, 4.0, 0.8, 0.1)


func _arrive() -> void:
	state = ATTACHED
	st_time = 0.0
	tip = anchor
	_quiver = 1.0
	var chord := anchor - hand
	var side := chord.cross(Vector3.UP)
	if side.length() < 0.01:
		side = Vector3.RIGHT
	side = side.normalized()
	var kick := clampf(chord.length() * 0.35, 1.0, 7.0)
	_ov1 += (side * randf_range(-1.0, 1.0) + Vector3.UP * randf_range(-0.3, 0.8)) * kick
	_ov2 -= (side * randf_range(-1.0, 1.0) + Vector3.UP * randf_range(-0.3, 0.8)) * kick
	_sucker.visible = true
	_sucker.global_transform = Transform3D(Fx.basis_from_up(normal), anchor + normal * 0.04)
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		_cam_dist = cam.global_position.distance_to(anchor)
	var fs := _far_scale()
	_pulse = 0.5
	if is_instance_valid(world):
		WaterFx.ring(world, anchor, normal, (1.7 if not zip else 1.4) * fs, 0.36)
		WaterFx.ring(world, anchor, normal, (2.6 if not zip else 2.1) * fs, 0.5, 0.07)
	if drops:
		drops.burst(anchor + normal * 0.1, normal, 14, 6.5 * sqrt(fs), 0.9, 0.13 * fs)


func bez(t: float) -> Vector3:
	var u := 1.0 - t
	return u * u * u * hand + 3.0 * u * u * t * _p1 + 3.0 * u * t * t * _p2 + t * t * t * tip


func update(delta: float, hand_pos: Vector3, tension: float, as_zip: bool) -> void:
	var dt := clampf(delta, 0.0005, 0.05)
	hand = hand_pos
	st_time += dt
	_update_sucker(dt)
	if state == HIDDEN:
		_show(false)
		return
	zip = as_zip if state == ATTACHED else zip

	var x := 0.0
	var slack := 0.0
	var thick := 1.0
	var wob := 0.0
	match state:
		EXTEND:
			x = minf(st_time / ext_dur, 1.0)
			tip = hand.lerp(anchor, 1.0 - pow(1.0 - x, 2.5))
			slack = 0.1
			if x >= 1.0:
				_arrive()
		ATTACHED:
			tip = anchor
			slack = 1.0 - tension
		RETRACT:
			x = minf(st_time / 0.3, 1.0)
			tip = tip_from.lerp(hand, x * x * (3.0 - 2.0 * x))
			# the freed end falls a little as it is drawn back
			tip += Vector3.DOWN * sin(x * PI) * minf(tip_from.distance_to(hand) * 0.12, 3.0)
			slack = 1.0
			thick = 1.0 - 0.45 * x
			if x >= 1.0:
				state = HIDDEN
				_show(false)
				if drops:
					drops.burst(hand, Vector3.UP, 5, 2.5, 1.0, 0.09)
				return
	_tension = lerpf(_tension, 1.0 - slack, 1.0 - exp(-12.0 * dt))
	var tens := _tension

	var chord := tip - hand
	var length := chord.length()
	var sag := Vector3.DOWN * length * (0.015 + 0.21 * (1.0 - tens))
	var r1 := hand + chord / 3.0 + sag
	var r2 := hand + chord * (2.0 / 3.0) + sag

	# Springs live in the rope's own moving frame: only CHANGES in its motion shake it.
	if state != EXTEND and _has_prev >= 2:
		var rv1 := (r1 - _prev_r1) / dt
		var rv2 := (r2 - _prev_r2) / dt
		_ov1 -= (rv1 - _prev_rv1).limit_length(10.0) * 0.5
		_ov2 -= (rv2 - _prev_rv2).limit_length(10.0) * 0.5
		_prev_rv1 = rv1
		_prev_rv2 = rv2
	elif _has_prev >= 1:
		_prev_rv1 = (r1 - _prev_r1) / dt
		_prev_rv2 = (r2 - _prev_r2) / dt
	_prev_r1 = r1
	_prev_r2 = r2
	_has_prev = mini(_has_prev + 1, 2) if state != EXTEND else 0

	var k := lerpf(34.0, 240.0, tens)
	var damp := lerpf(3.2, 15.0, tens)
	var h := dt * 0.5
	for i in 2:
		_ov1 += (-k * _o1 - damp * _ov1) * h
		_o1 += _ov1 * h
		_ov2 += (-k * _o2 - damp * _ov2) * h
		_o2 += _ov2 * h
	var lim := length * 0.28
	_o1 = _o1.limit_length(lim)
	_o2 = _o2.limit_length(lim)
	_p1 = r1 + _o1
	_p2 = r2 + _o2
	if ray_fn.is_valid() and state != EXTEND and length > 2.0:
		# Visual only: a sagging or whipping rope is held off the rock instead of sinking into it.
		_p1 = _keep_clear(hand + chord / 3.0, _p1)
		_p2 = _keep_clear(hand + chord * (2.0 / 3.0), _p2)

	var c := chord / maxf(length, 0.001)
	var ref := c.cross(Vector3.UP)
	if ref.length() < 0.05:
		ref = c.cross(Vector3.RIGHT)
	ref = ref.normalized()

	_quiver = maxf(0.0, _quiver - dt * 3.5)
	var lscale := minf(1.0, length / 8.0)
	match state:
		EXTEND:
			wob = (0.38 * (1.0 - x) + 0.06) * minf(1.0, length / 5.0)
		ATTACHED:
			wob = (lerpf(0.2, 0.02, tens) + 0.2 * _quiver * _quiver) * lscale
			if zip:
				wob *= 0.5
		RETRACT:
			wob = (0.12 + 0.3 * sin(x * PI)) * lscale
	_wob_t += dt * (1.6 if state == RETRACT else 1.0)
	var flow_speed := 9.0
	if state == RETRACT:
		flow_speed = -24.0
	elif zip:
		flow_speed = 30.0
	_flow += dt * flow_speed

	var approx_len := (length + hand.distance_to(_p1) + _p1.distance_to(_p2) + _p2.distance_to(tip)) * 0.5
	_param("p0", hand)
	_param("p1", _p1)
	_param("p2", _p2)
	_param("p3", tip)
	_param("ref_dir", ref)
	_param("len", approx_len)
	_param("flow", _flow)
	_param("wob_amp", wob)
	_param("wob_t", _wob_t)
	_param("thick", thick)
	_param("zip", 1.0 if zip else 0.0)
	_param("bulge", 0.5 if zip else 0.38)
	_param("bulge_k", 2.0 if zip else 1.15)
	# first person (the hand is right at the lens): a slim rope with close coils, so the anchor stays in sight
	var lens := get_viewport().get_camera_3d()
	var near := lens != null and lens.global_position.distance_to(hand) < 0.9
	_param("lens_fade", Vector2(0.0, 1.2) if near else Vector2(0.8, 5.5))
	_param("ink_min", 0.006 if near else 0.022)
	for mi in 2:
		_mats[mi].set_shader_parameter("r_hand", 0.05 if near else (0.2 if zip else 0.25))
		_mats[mi].set_shader_parameter("r_tip", 0.13 if zip else 0.16)
	# strands: loose coils on a slack rope, drawn in tight under load and when zipping
	# (zipping: wide fast coils the player reels through, the one thing visible past their own body)
	var coil := (0.36 if zip else lerpf(0.38, 0.24, tens)) * thick
	if state == EXTEND:
		coil *= 0.5 + 1.2 * (1.0 - x)
	if near:
		coil *= 0.4
	for i in _strands.size():
		for m in _strands[i].mats:
			m.set_shader_parameter("r_hand", 0.018 if near else (0.085 if i == 0 else 0.07))
			m.set_shader_parameter("r_tip", 0.075 if i == 0 else 0.06)
			m.set_shader_parameter("helix_r", coil * (1.0 if i == 0 else 0.8))
			m.set_shader_parameter("helix_k", 1.5 if zip else 0.62)
			m.set_shader_parameter("pale", (0.5 if i == 0 else 0.12) * (0.5 if zip else 1.0))
	_show(true)
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		_cam_dist = cam.global_position.distance_to(anchor)

	# the grip pulses while it holds: small rings run out from the sucker
	if state == ATTACHED and is_instance_valid(world):
		_pulse -= dt
		if _pulse <= 0.0:
			_pulse = 0.38 if zip else 0.62
			WaterFx.ring(world, anchor, normal, (1.25 if zip else 1.5) * _far_scale(), 0.5)

	# beads of water shed along the rope
	if drops and length > 1.0:
		var rate := 7.0
		if state == RETRACT:
			rate = 70.0
		elif state == EXTEND:
			rate = 40.0
		elif zip:
			rate = 14.0
		_drip += dt * rate
		while _drip >= 1.0:
			_drip -= 1.0
			var t := randf_range(0.08, 0.97)
			var pos := bez(t)
			drops.emit(pos + Vector3(randf_range(-0.1, 0.1), -0.08, randf_range(-0.1, 0.1)),
				Vector3(randf_range(-0.8, 0.8), randf_range(-0.5, 1.2), randf_range(-0.8, 0.8)) + _ov1 * 0.1,
				randf_range(0.05, 0.11), randf_range(0.35, 0.6), randf() * 0.5)


func _show(on: bool) -> void:
	_tube.visible = on
	for st in _strands:
		st.mi.visible = on


## How much bigger the anchor splash is drawn so it still reads from the far end of the rope.
func _far_scale() -> float:
	return clampf(_cam_dist / 16.0, 1.0, 2.2)


func _keep_clear(from: Vector3, to: Vector3) -> Vector3:
	var d := to - from
	var l := d.length()
	if l < 0.05:
		return to
	var dir := d / l
	var hit: Dictionary = ray_fn.call(from, to + dir * 0.9)
	if hit.is_empty():
		return to
	var free: float = from.distance_to(hit.position) - 0.9
	return from + dir * clampf(free, 0.0, l)


func _update_sucker(dt: float) -> void:
	if not _sucker.visible:
		return
	var target := 1.0 if state == ATTACHED else 0.0
	_sucker_k = move_toward(_sucker_k, target, dt * (9.0 if target > 0.5 else 6.0))
	if _sucker_k <= 0.0 and target < 0.5:
		_sucker.visible = false
		return
	# pops out past its size, settles, and breathes under load
	var k := _sucker_k
	var s := k * (1.0 + 0.45 * sin(k * PI)) if target > 0.5 else k
	s *= 1.0 + 0.04 * sin(st_time * 9.0)
	var size := 1.9 * s * _far_scale()
	_sucker.global_transform = Transform3D(Fx.basis_from_up(normal).scaled(Vector3.ONE * size), anchor + normal * 0.04)

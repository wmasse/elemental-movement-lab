extends "res://scripts/skins/rig.gd"
## "Moth Hour": the four wings. They hang down her back like a cloak on the ground, beat once for
## every jump, lie flat back in a dash, and open wide to glide and in the storm. Dust falls from
## them while they move. Home screen: wrapped up asleep, a lamp lights, she opens.

const Figure = preload("res://scripts/characters/figure.gd")
const Style = preload("res://scripts/style/style.gd")
const Worn = preload("res://scripts/skins/worn.gd")
const DIR := "res://scripts/skins/air/moth_hour/"

# droop (down) and sweep (back) of the fore and the hind wings, radians
const CLOAK := [1.22, 0.42, 0.50, 0.62]
const RUN := [1.02, 0.78, 0.36, 0.86]
const OPEN := [-0.06, 0.02, -0.10, 0.06]
const BACK := [0.85, 1.18, 0.30, 1.22]
const AIR := [0.42, 0.45, 0.16, 0.50]
const WRAP := [1.05, -1.05, 0.62, -0.75]

var _now := [1.22, 0.42, 0.50, 0.62]
var _vel := [0.0, 0.0, 0.0, 0.0]
var _beat := 9.0               # s since the last wing beat
var _dash := 9.0
var _own_sail: Material
var _dust: CPUParticles3D
var _opened := false


func start() -> void:
	# the sails under the arms are drawn by the hero's own script, in this material
	_own_sail = character.get("mat_membrane")
	if _own_sail != null:
		character.mat_membrane = Figure.mat(Style.wash_ex(Color(0.45, 0.31, 0.68), {"double_sided": true, "local": true}), skin.figure)
	# the baked shadow has no wings (they would stand still in it): they cast their own
	for k in pieces:
		var mesh: Node = (pieces[k] as Node).get_node_or_null("Mesh")
		if mesh != null:
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_dust = CPUParticles3D.new()
	_dust.amount = 22
	_dust.lifetime = 1.1
	_dust.emitting = false
	_dust.local_coords = false
	_dust.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_dust.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_dust.emission_box_extents = Vector3(0.6, 0.35, 0.12)
	_dust.direction = Vector3.DOWN
	_dust.spread = 50.0
	_dust.gravity = Vector3(0, -0.7, 0)
	_dust.initial_velocity_min = 0.1
	_dust.initial_velocity_max = 0.5
	_dust.scale_amount_min = 0.5
	_dust.scale_amount_max = 1.0
	var fall := Curve.new()
	fall.add_point(Vector2(0, 0.0))
	fall.add_point(Vector2(0.15, 1.0))
	fall.add_point(Vector2(1, 0.0))
	_dust.scale_amount_curve = fall
	var ramp := Gradient.new()
	ramp.set_color(0, skin.LAMP)
	ramp.set_color(1, skin.LILAC)
	_dust.color_initial_ramp = ramp
	var q := QuadMesh.new()
	q.size = Vector2(0.09, 0.09)
	var m := ShaderMaterial.new()
	m.shader = load(DIR + "mote.gdshader")
	q.material = m
	_dust.mesh = q
	_dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_dust.position = Vector3(0, 0.25, 0.25)
	add_child(_dust)


func event(what: String, _args: Array) -> void:
	if what == "jump":
		_beat = 0.0
	elif what == "dash":
		_dash = 0.0


func intro() -> void:
	super()
	_opened = false
	_now = WRAP.duplicate()
	_vel = [0.0, 0.0, 0.0, 0.0]


func move() -> void:
	_beat += delta
	_dash += delta
	var glide: float = character.get("w_glide") if character.get("w_glide") != null else 0.0
	var run := clampf(speed / 9.0, 0.0, 1.0)
	var want := _mix(CLOAK, RUN, run)
	var flutter := 0.0
	if not on_floor and player != null:
		want = _mix(want, AIR, 0.85)
		flutter = 0.10
	want = _mix(want, OPEN, maxf(glide, ult))
	flutter = lerpf(flutter, 0.07, glide)
	var dash_k := smoothstep(0.0, 0.05, _dash) * (1.0 - smoothstep(0.22, 0.45, _dash))
	want = _mix(want, BACK, dash_k)
	var stiff := 90.0
	if _beat < 0.55:            # thrown up, then down hard
		var up := 1.0 - smoothstep(0.06, 0.16, _beat)
		var k := 1.0 - smoothstep(0.30, 0.55, _beat)
		want = _mix(want, [lerpf(0.75, -0.75, up), 0.25, lerpf(0.45, -0.55, up), 0.25], k)
		stiff = 420.0
	# a camera right behind her looks over the wings, not through them
	if player != null and not player.remote:
		var cam := get_viewport().get_camera_3d()
		if cam != null:
			want = _mix(want, CLOAK, 1.0 - smoothstep(1.3, 2.2, cam.global_position.distance_to(character.global_position)))
	var breath := 0.035 * sin(t * 1.7)
	if player == null and intro_t < skin.intro_time:
		want = _intro()
		stiff = 130.0
		breath = 0.0
	var damp := 1.25 * sqrt(stiff)
	var steps := 2
	var h := delta / steps
	for s in steps:
		for i in 4:
			_vel[i] += ((want[i] - _now[i]) * stiff - _vel[i] * damp) * h
			_now[i] += _vel[i] * h
	var f := flutter * sin(t * 21.0) + 0.16 * ult * sin(t * 5.2)
	_wing("wing_F", _now[0] + breath, _now[1] + f)
	_wing("wing_H", _now[2] + breath * 0.6, _now[3] + f * 0.7)
	var busy := glide > 0.3 or ult > 0.3 or _beat < 0.5 or _dash < 0.5 or speed > 11.0 or (player == null and intro_t > 0.9 and intro_t < 2.6)
	_dust.emitting = busy


func _wing(piece: String, droop: float, sweep: float) -> void:
	for side: Array in [["R", 1.0], ["L", -1.0]]:
		var n: Node3D = pieces.get(piece + side[0])
		if n != null:
			var s: float = side[1]
			n.transform = (n.get_meta("rest") as Transform3D) * Transform3D(
				Basis(Vector3.UP, -s * sweep) * Basis(Vector3.BACK, -s * droop), Vector3.ZERO)


func _mix(a: Array, b: Array, k: float) -> Array:
	return [lerpf(a[0], b[0], k), lerpf(a[1], b[1], k), lerpf(a[2], b[2], k), lerpf(a[3], b[3], k)]


func _intro() -> Array:
	var low := 1.0 - smoothstep(0.55, 1.05, intro_t)
	turn_bone("spine", Vector3.RIGHT, -0.30 * low)
	turn_bone("head", Vector3.RIGHT, -0.60 * low + 0.18 * smoothstep(0.9, 1.3, intro_t) * (1.0 - smoothstep(1.8, 2.8, intro_t)))
	var arms := smoothstep(0.85, 1.25, intro_t) * (1.0 - smoothstep(2.2, 3.0, intro_t))
	turn_bone("upper_arm_R", Vector3.BACK, 0.75 * arms)
	turn_bone("upper_arm_L", Vector3.BACK, -0.75 * arms)
	if intro_t > 0.95 and not _opened:
		_opened = true
		var xf: Transform3D = character.global_transform
		var n = load(DIR + "fx.gd").ghost(character, Transform3D(Basis(xf.basis.x.normalized(), Vector3.UP, xf.basis.z.normalized()),
			xf.origin + Vector3(0, 0.55, 0) + xf.basis.z.normalized() * 0.5), 1.75, 1.9, 0.0, 0.5, false)
		n.top_level = true
	if intro_t < 0.8:
		return WRAP
	var shut := smoothstep(2.3, 3.0, intro_t)
	var beat := 0.30 * sin((intro_t - 0.9) * 9.0) * (1.0 - smoothstep(1.0, 2.2, intro_t))
	return _mix([OPEN[0], OPEN[1] + beat, OPEN[2], OPEN[3] + beat], CLOAK, shut)


func _exit_tree() -> void:
	super()
	if _own_sail != null and is_instance_valid(character):
		character.mat_membrane = _own_sail

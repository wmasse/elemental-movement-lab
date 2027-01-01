extends "res://scripts/skins/rig.gd"
## "Stonebake": the tall cap has a will of its own (it lags, leans and squashes), the oven on his back opens
## whenever something is baked and stands open for the whole ultimate, the peel leaps and turns over with it,
## the rolling pin turns as he goes, and the chimney smokes. Home screen: a baker asleep at his oven; the door
## opens, the cap rises like a souffle, and he is up.

const PUFF := "res://scripts/skins/earth/stonebake/puff.gdshader"
const OPEN := 1.95               # radians the oven door opens

var _door := 0.0
var _door_v := 0.0
var _hold := 0.0
var _lean := Vector2.ZERO        # of the cap: x = to his right, y = back
var _lean_v := Vector2.ZERO
var _tall := 1.0
var _tall_v := 0.0
var _last_v := Vector3.ZERO
var _peel := 9.0                 # s since the peel was thrown
var _pin := 0.0
var _steam: CPUParticles3D
var _sparks: CPUParticles3D
var _stride := 0.0

static var _mats := []
static var _quad: QuadMesh


func start() -> void:
	if _mats.is_empty():
		for i in 2:
			var m := ShaderMaterial.new()
			m.shader = load(PUFF)
			m.set_shader_parameter("spark", float(i))
			_mats.append(m)
		_quad = QuadMesh.new()
		_quad.size = Vector2.ONE
	var maul := skel.find_bone("maul")
	if maul < 0:
		return
	var at := BoneAttachment3D.new()
	at.bone_name = "maul"
	skel.add_child(at)
	at.set_meta("rig", true)
	_held = at
	var rest := skel.get_bone_global_rest(maul).affine_inverse()
	_steam = _cloud(at, 7, 1.15, _mats[0])
	_steam.position = rest * Vector3(-0.162, 1.78, 0.256)
	_steam.direction = Vector3(-0.25, 1, 0.25)
	_steam.spread = 12.0
	_steam.initial_velocity_min = 0.45
	_steam.initial_velocity_max = 0.8
	_steam.gravity = Vector3(0.25, 0.35, 0.1)
	_steam.scale_amount_min = 0.12
	_steam.scale_amount_max = 0.20
	_sparks = _cloud(at, 12, 0.55, _mats[1])
	_sparks.position = rest * Vector3(0.0, 1.20, 0.40)
	_sparks.direction = Vector3(0, 0.6, 1)
	_sparks.spread = 38.0
	_sparks.initial_velocity_min = 0.8
	_sparks.initial_velocity_max = 2.0
	_sparks.gravity = Vector3(0, 1.2, 0)
	_sparks.scale_amount_min = 0.04
	_sparks.scale_amount_max = 0.075
	var g := Gradient.new()
	g.set_color(0, Color(1.0, 0.86, 0.45, 1.0))
	g.set_color(1, Color(1.0, 0.42, 0.10, 0.0))
	_sparks.color_ramp = g
	_sparks.emitting = false


var _held: Node3D


func _cloud(at: Node3D, amount: int, life: float, mat: Material) -> CPUParticles3D:
	var c := CPUParticles3D.new()
	c.amount = amount
	c.lifetime = life
	c.local_coords = false
	c.mesh = _quad
	c.material_override = mat
	c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	c.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var grow := Curve.new()
	grow.add_point(Vector2(0, 0.35))
	grow.add_point(Vector2(0.4, 1.0))
	grow.add_point(Vector2(1, 1.15))
	c.scale_amount_curve = grow
	var g := Gradient.new()
	g.set_color(0, Color(1.0, 0.98, 0.93, 1.0))
	g.set_color(1, Color(0.97, 0.91, 0.84, 0.0))
	c.color_ramp = g
	at.add_child(c)
	return c


func _exit_tree() -> void:
	super()
	if _held != null and is_instance_valid(_held):
		_held.queue_free()


func event(what: String, _args: Array) -> void:
	match what:
		"build":
			_hold = 0.50
			_door_v += 9.0
			_peel = 0.0
			_tall_v += 2.2
		"slam":
			_hold = 0.30
			_door_v += 14.0
			_tall_v -= 7.0


func move() -> void:
	_hold = maxf(0.0, _hold - delta)
	_peel += delta
	var home := player == null
	var playing: bool = home and intro_t < skin.intro_time
	var want := clampf(ult + (1.0 if _hold > 0.0 else 0.0), 0.0, 1.0)
	var rise := 1.0
	if playing:
		want = 1.0 if intro_t > 0.85 and intro_t < skin.intro_time - 0.75 else 0.0
		rise = _intro()
	# ---- the oven door: thrown open, swings back, and shuts with a knock
	var pull := 190.0 if want > _door else 75.0
	_door_v += ((want - _door) * pull - _door_v * 13.0) * delta
	_door += _door_v * delta
	if _door < 0.0:
		_door = 0.0
		_door_v = -0.30 * _door_v if _door_v < -0.8 else 0.0
	var rattle := 0.05 * absf(sin(t * 11.0)) * clampf(speed / 12.0, 0.0, 1.0) * (1.0 if on_floor else 0.3)
	turn_piece("door", Vector3.UP, -OPEN * minf(_door, 1.12) - rattle * (1.0 - clampf(_door, 0.0, 1.0)))
	# ---- the cap: a soft weight on a spring, pushed by every change of speed
	var b := character.global_transform.basis.orthonormalized()
	var acc := (velocity - _last_v) / maxf(delta, 0.001)
	_last_v = velocity
	var push := b.inverse() * acc.limit_length(60.0)
	var wind := b.inverse() * velocity
	_stride = fposmod(_stride + delta * (4.0 + speed * 0.75), TAU)
	var run := clampf(speed / 10.0, 0.0, 1.0) * (1.0 if on_floor else 0.0)
	var aim := Vector2(-wind.x, -wind.z) * 0.014
	aim = aim.limit_length(0.34) + Vector2(sin(_stride * 0.5) * 0.06 * run, 0.0)
	_lean_v += ((aim - _lean) * 95.0 - _lean_v * 7.0 - Vector2(push.x, push.z) * 0.10) * delta
	_lean += _lean_v * delta
	_lean = _lean.limit_length(0.5)
	var tall := clampf(1.0 + 0.05 * sin(_stride) * run - clampf(velocity.y, -30.0, 30.0) * 0.006 + 0.10 * ult, 0.7, 1.25) * rise
	_tall_v += ((tall - _tall) * 160.0 - _tall_v * 9.0 - clampf(acc.y, -80.0, 80.0) * 0.05) * delta
	_tall = clampf(_tall + _tall_v * delta, 0.25, 1.45)
	var cap: Node3D = pieces.get("toque")
	if cap != null:
		var wide := 1.0 / sqrt(maxf(_tall, 0.45))
		var turn := Basis(Vector3.BACK, -_lean.x) * Basis(Vector3.RIGHT, _lean.y)
		cap.transform = (cap.get_meta("rest") as Transform3D) * Transform3D(turn * Basis.from_scale(Vector3(lerpf(1.0, wide, 0.6), _tall, lerpf(1.0, wide, 0.6))), Vector3.ZERO)
	# ---- the peel: up out of its hooks, once round, and home
	var peel: Node3D = pieces.get("peel")
	if peel != null:
		var f := clampf(_peel / 0.55, 0.0, 1.0)
		var up := sin(f * PI) * 0.20
		var axis := Vector3(0.15, 1.0, 0.02).normalized()
		var spin := TAU * smoothstep(0.05, 0.85, f) if f < 1.0 else 0.0
		var sway := 0.10 * ult * sin(t * 7.0)
		peel.transform = (peel.get_meta("rest") as Transform3D) * Transform3D(Basis(Vector3.BACK, sway) * Basis(axis, spin), axis * (up + 0.05 * ult))
	# ---- the rolling pin
	_pin = fposmod(_pin + delta * speed * (3.0 if on_floor else 1.0), TAU)
	turn_piece("pin", Vector3.RIGHT, -_pin)
	# ---- smoke and sparks
	if _steam != null:
		_steam.speed_scale = 1.0 + 0.5 * ult
		_steam.scale_amount_max = 0.20 + 0.10 * ult
		_steam.emitting = not playing or intro_t > 0.85
		_sparks.emitting = _door > 0.45 and want > 0.5


## Asleep on his feet, cap fallen in; the oven calls, the cap rises, he shows what he carries, and stands to.
func _intro() -> float:
	var asleep := 1.0 - smoothstep(0.80, 1.20, intro_t)
	var nod := asleep * (0.05 * sin(intro_t * 5.0))
	turn_bone("spine", Vector3.RIGHT, -0.26 * asleep)
	turn_bone("head", Vector3.RIGHT, -0.48 * asleep + nod + 0.14 * smoothstep(1.1, 1.4, intro_t) * (1.0 - smoothstep(2.6, 3.1, intro_t)))
	var proud := smoothstep(1.05, 1.45, intro_t) * (1.0 - smoothstep(2.5, 3.2, intro_t))
	turn_bone("upperarm_R", Vector3.BACK, 0.50 * proud)
	turn_bone("upperarm_L", Vector3.BACK, -0.50 * proud)
	turn_bone("forearm_R", Vector3.RIGHT, 0.9 * proud)
	turn_bone("forearm_L", Vector3.RIGHT, 0.9 * proud)
	var k := smoothstep(0.55, 1.20, intro_t) * (1.0 - smoothstep(2.3, 3.2, intro_t))
	turn_bone("pelvis", Vector3.UP, 2.35 * k)
	if intro_t > 1.35 and intro_t - delta <= 1.35:
		_peel = 0.0
	return lerpf(0.34, 1.0, smoothstep(1.0, 1.25, intro_t))

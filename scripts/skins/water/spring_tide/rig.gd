extends "res://scripts/skins/rig.gd"
## "Spring Tide": the crescent stands behind him like the moon behind a hill. It rocks with his turns,
## leaps when he works the water, and in the ultimate the rest of the moon fills in. Eight small moons,
## new to full, go round him; they stream behind at speed, and the ultimate hands them to its arms.
## The star under the crescent's horn and the tide glass at his hip hang true whatever he does.
## Skins page: he waits bowed in the dark of the month, the crescent rises, the moons come out one by one.
## (This hero's skeleton faces +z, and +x is his left.)

const Worn = preload("res://scripts/skins/worn.gd")
const Moons = preload("res://scripts/skins/water/spring_tide/moons.gd")
const DISC := preload("res://scripts/skins/water/spring_tide/disc.gdshader")

const COUNT := 8
const ORBIT := 0.50            # m

var _orbit: Node3D
var _moons: Array = []         # [MeshInstance3D, size, lag Vector3]
var _spin := 0.0
var _shown := 1.0              # the moons are with him (0: with the arms)
var _pulse := 0.0
var _roll := 0.0
var _roll_v := 0.0
var _nod := 0.0
var _nod_v := 0.0
var _prev := Vector3.ZERO
var _disc: MeshInstance3D
var _disc_mat: ShaderMaterial
var _wax := 0.0
var _hang := {}                # piece -> [direction it hangs in, its speed] (world)
var _seen := ""


func start() -> void:
	for k in ["crescent", "star"]:             # not in the baked shadow: they move
		var n: Node3D = pieces.get(k)
		if n != null and n.get_node_or_null("Mesh") != null:
			n.get_node("Mesh").cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_orbit = Node3D.new()
	_orbit.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	skel.add_child(_orbit)
	for i in COUNT:
		var ph := i / float(COUNT - 1)
		var m := Moons.moon(ph, [1.0, 2.2], 14)
		m.visibility_range_end = 45.0          # (specks by then, and two draws each)
		_orbit.add_child(m)
		_moons.append([m, 0.026 + 0.018 * ph, Vector3.ZERO])
	_disc_mat = ShaderMaterial.new()
	_disc_mat.shader = DISC
	_disc = MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2.ONE * 0.66
	_disc.mesh = q
	_disc.material_override = _disc_mat
	_disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_disc.rotation.y = PI                      # its picture is drawn as seen from behind him
	_disc.visible = false
	if pieces.has("crescent"):
		pieces["crescent"].add_child(_disc)
	for k in ["star", "glass"]:
		_hang[k] = [Vector3.DOWN, Vector3.ZERO]


func _exit_tree() -> void:
	super()
	if is_instance_valid(_orbit):
		_orbit.queue_free()


func event(what: String, _args: Array) -> void:
	if what in ["geyser", "ult_start", "ult_arm"]:
		_pulse = 1.0
		_roll_v += 3.0


func move() -> void:
	var home := player == null
	var plain: bool = not home and Worn.of(player) == null        # "Simple": the arms are plain water, the moons stay with him
	if mode != _seen:
		if mode != "":
			_pulse = maxf(_pulse, 0.7)
			_roll_v += 2.2 if mode == "swing" else -2.6
		_seen = mode
	_pulse = move_toward(_pulse, 0.0, delta * 1.6)
	var inv := skel.global_basis.orthonormalized().inverse()
	var acc := ((velocity - _prev) / maxf(delta, 0.001)).limit_length(45.0)
	_prev = velocity
	var la := inv * acc
	var lv := inv * velocity

	var out := 1.0                             # how far the moons stand out
	var up := 1.0                              # how far the crescent has risen
	var light := 0.0
	if home and intro_t < skin.intro_time:
		var x := intro_t
		up = _intro(x)
		light = smoothstep(1.35, 2.05, x) * (1.0 - smoothstep(2.7, 3.4, x))

	# ---- the crescent
	_roll_v += ((clampf(la.x * 0.012 + lv.x * 0.010, -0.35, 0.35) - _roll) * 55.0 - _roll_v * 6.5) * delta
	_roll += _roll_v * delta
	_nod_v += ((clampf(-la.y * 0.006 - la.z * 0.004, -0.2, 0.2) - _nod) * 60.0 - _nod_v * 7.0) * delta
	_nod += _nod_v * delta
	var cr: Node3D = pieces.get("crescent")
	if cr != null:
		var rest: Transform3D = cr.get_meta("rest")
		var rise := Vector3(0.0, 0.012 * sin(t * 1.4) + 0.020 * ult - 0.62 * (1.0 - up), 0.0)
		var turn := Basis(Vector3.BACK, 0.03 * sin(t * 0.6) + clampf(_roll, -0.6, 0.6) + 2.4 * (1.0 - up)) * Basis(Vector3.RIGHT, clampf(_nod, -0.3, 0.3))
		var size := (1.0 + 0.07 * _pulse + 0.05 * ult) * lerpf(0.45, 1.0, up)
		cr.transform = rest * Transform3D(turn.scaled(Vector3.ONE * size), rise)
		_wax = move_toward(_wax, 1.0 if ult > 0.5 else 0.0, delta * 1.1)
		var ph := maxf(smoothstep(0.0, 1.0, _wax), light)
		_disc.visible = ph > 0.01
		_disc_mat.set_shader_parameter("phase", ph)
		_disc_mat.set_shader_parameter("fade", 0.96 if home else 0.34)
		# the star goes where the horn goes, and hangs straight down from there
		_hangs("star", cr.transform * rest.affine_inverse(), size, acc)
	_hangs("glass", Transform3D.IDENTITY, 1.0, acc)

	# ---- the moons
	var with_arms := ult > 0.3 and not plain
	_shown = move_toward(_shown, 0.0 if with_arms else 1.0, delta * (5.0 if with_arms else 2.2))
	_spin = wrapf(_spin + delta * (0.55 + 0.05 * minf(speed, 30.0) + 3.0 * _pulse), 0.0, TAU)
	var holder := cr.get_parent() as Node3D if cr != null else null
	if holder != null:
		# level in the world, turning with him
		var f := skel.global_basis * Vector3.BACK
		f.y = 0.0
		if f.length() > 0.05:
			_orbit.basis = skel.global_basis.inverse() * Basis.looking_at(-f.normalized(), Vector3.UP)
		_orbit.position = holder.position + holder.basis * Vector3(0.0, 0.40, 0.0)
	var wind := (_orbit.global_basis.orthonormalized().inverse() * velocity) * -0.011
	wind = wind.limit_length(0.34)
	for i in COUNT:
		var mn: MeshInstance3D = _moons[i][0]
		var a := _spin + TAU * i / COUNT
		if home and intro_t < skin.intro_time:
			out = smoothstep(1.15 + 0.13 * i, 1.55 + 0.13 * i, intro_t)
		var rad := ORBIT * (0.25 + 0.75 * out) * (0.35 + 0.65 * _shown) * (1.0 + 0.10 * _pulse) * (1.0 - 0.30 * minf(wind.length() / 0.34, 1.0))
		# a level ring at the shoulders, lower in front: never over the mask
		var at := Vector3(sin(a) * rad, -cos(a) * rad * 0.20 - 0.17 + 0.012 * sin(t * 0.8 + i), cos(a) * rad * 0.94)
		var lag: Vector3 = _moons[i][2]
		lag = lag.lerp(wind * (0.5 + 0.75 * (0.5 - 0.5 * cos(a))), 1.0 - exp(-(4.0 + i * 0.5) * delta))
		_moons[i][2] = lag
		var s: float = _moons[i][1] * out * _shown * (1.0 + 0.35 * _pulse)
		mn.visible = s > 0.002
		mn.transform = Transform3D(Basis(Vector3.UP, t * 0.6).scaled(Vector3.ONE * maxf(s, 0.001)), at + lag)


## A piece that hangs: a stiff little pendulum in the world, whatever way up he is.
func _hangs(piece: String, carry: Transform3D, size: float, acc: Vector3) -> void:
	var n: Node3D = pieces.get(piece)
	if n == null:
		return
	var h: Array = _hang[piece]
	var want := (Vector3.DOWN * 12.0 - acc * 0.14 - velocity * 0.28 + Vector3(sin(t * 0.7), 0.0, cos(t * 0.5)) * 0.14).normalized()
	h[1] += ((want - h[0]) * 50.0 - h[1] * 11.0) * delta
	h[0] = (h[0] + h[1] * delta).normalized()
	var rest: Transform3D = n.get_meta("rest")
	var local: Vector3 = ((n.get_parent() as Node3D).global_basis * rest.basis).orthonormalized().inverse() * h[0]
	if piece == "glass":                       # it hangs against his hip: never through it
		local.x = maxf(local.x, 0.02)
		local = local.normalized()
	if local.dot(Vector3.UP) > 0.995:
		return
	n.transform = Transform3D(rest.basis * Basis(Quaternion(Vector3.DOWN, local)).scaled(Vector3.ONE * size), (carry * rest).origin)


## Gives back how far the crescent has risen.
func _intro(x: float) -> float:
	var up := smoothstep(0.35, 1.65, x)
	var low := 1.0 - smoothstep(0.85, 1.75, x)
	turn_bone("torso", Vector3.RIGHT, 0.24 * low)
	turn_bone("head", Vector3.RIGHT, 0.46 * low - 0.12 * smoothstep(1.5, 2.0, x) * (1.0 - smoothstep(2.7, 3.4, x)))
	# both arms lift the sea
	var lift := smoothstep(0.7, 1.7, x) * (1.0 - smoothstep(2.5, 3.4, x))
	for s in [1.0, -1.0]:
		var tag := "L" if s > 0.0 else "R"
		turn_bone("upperarm_" + tag, Vector3.BACK, s * 0.95 * lift)
		turn_bone("forearm_" + tag, Vector3.BACK, s * (0.45 + 0.06 * sin(x * 5.0)) * lift)
		turn_bone("c_tail%s_0" % tag, Vector3.BACK, -s * 1.35 * lift)       # the sleeves go on hanging down
	return up

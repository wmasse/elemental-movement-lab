extends "res://scripts/skins/rig.gd"
## "Rose Window": the window behind her head. Its stone frame stands still while the wheel and the heart
## turn against each other. The faster she goes the more panes burn; on a dash the panes stand out of the
## lead and snap back; in the ultimate all of them blaze and the window grows. On the home screen she
## kneels in the dark among loose panes, and they fly up and set themselves one by one.

const Glass = preload("res://scripts/skins/ice/rose_window/glass.gd")

var _mat: ShaderMaterial
var _wheel := 0.0
var _heart := 0.0
var _rate := 0.1
var _lit := 0.2
var _dash := 9.0               # s since the last dash
var _slide := 0.0
var _sweep := 0.0
var _start := 9.0              # s since the ultimate began
var _was := false
var _hold: Node3D               # the chest, and how it stands at rest
var _rest := Basis.IDENTITY
var _lean := 0.0


func start() -> void:
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://scripts/skins/ice/rose_window/halo.gdshader")
	for k in ["wheel", "heart"]:
		var n: Node3D = pieces.get(k)
		if n == null:
			continue
		var g := MeshInstance3D.new()
		g.name = "Glass"
		g.mesh = Glass.wheel() if k == "wheel" else Glass.heart()
		g.material_override = _mat
		g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		g.extra_cull_margin = 2.0
		n.add_child(g)
	var b := skel.find_bone("chest")
	if b >= 0 and pieces.get("frame") != null:
		_hold = pieces["frame"].get_parent()
		_rest = skel.get_bone_global_rest(b).basis.inverse()
	# the window was cut out of the baked shadow, because it turns. Its own shadow is the ring and the panes of
	# the wheel, one surface each (the stone itself has nine, and each would be drawn again per shadow map)
	for k in ["frame", "wheel", "heart"]:
		var n: Node3D = pieces.get(k)
		if n == null:
			continue
		for c in ["Mesh", "Hull"]:
			if n.get_node_or_null(c) != null:
				n.get_node(c).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if k == "heart":
			continue
		var sh := MeshInstance3D.new()
		sh.name = "Shade"
		if k == "wheel":
			sh.mesh = Glass.wheel()
		else:
			var ring := TorusMesh.new()
			ring.inner_radius = 0.345
			ring.outer_radius = 0.390
			ring.rings = 24
			ring.ring_segments = 4
			sh.mesh = ring
			sh.rotation.x = PI * 0.5
		var m := StandardMaterial3D.new()
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		sh.material_override = m
		sh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		n.add_child(sh)


func event(what: String, _args: Array) -> void:
	if what == "dash":
		_dash = 0.0


func move() -> void:
	var run := clampf(speed / 30.0, 0.0, 1.0)
	_rate = lerpf(_rate, 0.10 + run * 1.5 + ult * 2.4, 1.0 - exp(-4.0 * delta))
	_wheel = fposmod(_wheel + _rate * delta, TAU)
	_heart = fposmod(_heart - _rate * 1.7 * delta, TAU)
	_sweep = fposmod(_sweep + delta * (0.16 + run * 0.5), 1.0)
	if ult > 0.0 and not _was:
		_start = 0.0
	_was = ult > 0.0
	_start += delta
	_dash += delta

	# out fast, held for a moment, back with a click
	var want := smoothstep(0.0, 0.07, _dash) * (1.0 - smoothstep(0.20, 0.42, _dash))
	_slide = want
	_lit = lerpf(_lit, 0.22 + 0.78 * run, 1.0 - exp(-3.5 * delta))
	var lit := maxf(_lit, want)
	var power := ult
	var size := 1.0 + 0.16 * ult + 0.14 * sin(minf(_start / 0.5, 1.0) * PI) + 0.05 * want
	var together := 1.0
	if player == null:
		var k: float = intro_t / maxf(skin.intro_time, 0.01)
		if k < 1.25:
			together = smoothstep(0.16, 0.66, k)
			lit = smoothstep(0.45, 0.72, k) * (1.0 - smoothstep(1.0, 1.25, k)) + _lit * smoothstep(1.0, 1.25, k)
			power = smoothstep(0.66, 0.74, k) * (1.0 - smoothstep(0.84, 1.15, k))
			size = 1.0 + 0.10 * power
			_wheel = fposmod(_wheel + delta * 3.2 * (1.0 - smoothstep(0.2, 0.9, k)), TAU)
		_intro()

	# it hangs upright in the air however far she leans into her run, so the player sees its face
	if _hold != null:
		var up := (skel.global_basis.inverse() * _hold.global_basis).orthonormalized() * _rest * Vector3.UP
		_lean = lerpf(_lean, atan2(-up.z, up.y) if absf(up.z) + absf(up.y) > 0.01 else 0.0, 1.0 - exp(-14.0 * delta))
	_turn("frame", 0.0, size)
	_turn("wheel", _wheel, size)
	_turn("heart", _heart, size)
	_mat.set_shader_parameter("lit", lit)
	_mat.set_shader_parameter("power", power)
	_mat.set_shader_parameter("together", together)
	_mat.set_shader_parameter("slide", _slide)
	_mat.set_shader_parameter("sweep", _sweep)
	_mat.set_shader_parameter("beat", fposmod(t, TAU * 10.0))


func _turn(piece: String, angle: float, size: float) -> void:
	var n: Node3D = pieces.get(piece)
	if n != null:
		var b := Basis(Vector3.RIGHT, _lean * 0.82) * Basis(Vector3.BACK, angle)
		n.transform = (n.get_meta("rest") as Transform3D) * Transform3D(b.scaled(Vector3.ONE * size), Vector3.ZERO)


## Bowed over her folded hands, then slowly upright while the window fills; at the end she opens the
## frosted hand to the light.
func _intro() -> void:
	if intro_t >= skin.intro_time:
		return
	var k: float = intro_t / skin.intro_time
	var down := 1.0 - smoothstep(0.30, 0.70, k)
	turn_bone("spine", Vector3.RIGHT, -0.50 * down)
	turn_bone("chest", Vector3.RIGHT, -0.22 * down)
	turn_bone("head", Vector3.RIGHT, -0.62 * down + 0.16 * smoothstep(0.62, 0.74, k) * (1.0 - smoothstep(0.84, 1.0, k)))
	for s in [["R", 1.0], ["L", -1.0]]:
		turn_bone("arm_u_" + s[0], Vector3.RIGHT, 0.62 * down)
		turn_bone("arm_l_" + s[0], Vector3.BACK, -0.60 * s[1] * down)
	var lift := smoothstep(0.62, 0.74, k) * (1.0 - smoothstep(0.86, 1.0, k))
	turn_bone("arm_u_R", Vector3.BACK, 0.75 * lift)
	turn_bone("arm_l_R", Vector3.BACK, 0.45 * lift)

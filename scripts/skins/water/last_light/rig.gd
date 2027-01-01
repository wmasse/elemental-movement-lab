extends "res://scripts/skins/rig.gd"
## "Last Light": the lens turns in the lantern room. It looks where he aims while he is at work and
## goes its rounds when he is idle; the ultimate opens it up. The anchor leaves his back while he
## swings by it, the vane minds the wind, the net float swings from the belt.
## Home screen: a dark tower, a flicker, and the light comes round.
## (This hero's skeleton faces +z, and +x is his left: the other heroes are the other way about.)

const Worn = preload("res://scripts/skins/worn.gd")
const BEAM := preload("res://scripts/skins/water/last_light/beam.gdshader")
## Wet oilskin and kelp are heavy: how this skin's cloth differs from the hero's own (the chains of
## water_character.gd, by kind; only the values named here are changed, and only on this wearer).
##   damp: how fast it stops swinging (1/s). wind / wind_max: how soon and how far speed lifts it.
##   grav, bend, stiff: hangs heavier, folds less, keeps its cut further down.
##   flut: the hero's quick ripple, off; a slow sway (SWAY) takes its place.
const CLOTH := {
	"skirt": {"damp": 24.0, "wind": 0.6, "wind_max": 22.0, "grav": 1.2},
	"tabard": {"damp": 24.0, "wind": 0.5, "wind_max": 20.0, "grav": 1.2, "flut": 0.0},
	"tail": {"damp": 36.0, "wind": 0.7, "wind_max": 30.0, "grav": 1.5, "bend": 4.0, "flut": 0.0},
	"obi": {"damp": 40.0, "wind": 0.8, "wind_max": 40.0, "grav": 1.4, "bend": 4.0, "flut": 0.0, "stiff": [900.0, 140.0, 50.0, 30.0, 22.0, 18.0]},
	"hood": {"damp": 40.0, "wind": 0.8, "wind_max": 40.0, "grav": 1.4, "bend": 4.0, "flut": 0.0, "stiff": [600.0, 120.0, 60.0, 40.0, 30.0, 25.0]},
}
const SWAY := 0.10             # m the tips of the long pieces are drawn to and fro, over about 7 s

var _yaw := 0.0
var _power := 0.4
var _busy := 0.0               # s the lens keeps looking where he aims
var _spin := 0.0
var _aimed := 0.0
var _anchor_k := 1.0
var _vane := 0.0
var _vane_v := 0.0
var _swing := Vector2.ZERO     # the float, as two small pendulums
var _swing_v := Vector2.ZERO
var _prev := Vector3.ZERO
var _acc := Vector3.ZERO
var _light: Node3D             # holds the beams: they stay level however far his head is tipped in flight
var _beams: Array = []         # [MeshInstance3D, ShaderMaterial, share of the power]
var _lamp_mats: Array = []     # own copies, so that one keeper's lamp can go dark alone
var _hung := false             # the cloth has been made heavy
var _slow: Array = []          # [chain, its cut]: the long pieces that sway


func start() -> void:
	var an: Node3D = pieces.get("anchor")
	if an != null and an.get_node_or_null("Mesh") != null:       # not in the baked shadow: it comes and goes
		an.get_node("Mesh").cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var lamp: Node3D = pieces.get("lamp")
	if lamp == null:
		return
	_light = Node3D.new()
	lamp.add_child(_light)
	for i in 2:
		var m := ShaderMaterial.new()
		m.shader = BEAM
		var mi := MeshInstance3D.new()
		mi.mesh = _cone(2.9 if i == 0 else 1.5, 0.50 if i == 0 else 0.30)
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.rotation.y = PI * i
		_light.add_child(mi)
		_beams.append([mi, m, 1.0 if i == 0 else 0.6])
	for n in lamp.find_children("Mesh*", "MeshInstance3D", true, false):
		for s in n.mesh.get_surface_count():
			var src = n.get_active_material(s)
			if src is ShaderMaterial and float(src.get_shader_parameter("glow") if src.get_shader_parameter("glow") != null else 0.0) >= 0.9:
				var own: ShaderMaterial = src.duplicate()
				n.set_surface_override_material(s, own)
				_lamp_mats.append([own, own.get_shader_parameter("albedo")])


## Give the hero's cloth chains this skin's weight (once; the hero's own tables stay as they are).
func _hang() -> void:
	if not "chains" in character or character.chains.is_empty():
		return
	_hung = true
	for ch in character.chains:
		if CLOTH.has(ch.kind):
			var k: Dictionary = ch.k.duplicate()
			k.merge(CLOTH[ch.kind], true)
			ch["k"] = k
			ch["ribbon"] = false          # (the hero's ribbons also roll and ripple by the clock)
			if ch.kind in ["obi", "hood"]:
				_slow.append([ch, ch.local.duplicate()])


## A slow sway in place of a flutter: the shape the long pieces are drawn to leans to and fro.
func _sway() -> void:
	for s in _slow:
		var cut: PackedVector3Array = s[1]
		var now := cut.duplicate()
		var ph: float = s[0].phase
		for j in range(1, cut.size()):
			var u := float(j) / (cut.size() - 1)
			now[j] += Vector3(sin(t * 0.9 + ph - u), 0.0, 0.6 * sin(t * 0.7 + ph * 1.3 - u)) * (SWAY * u * u)
		s[0]["local"] = now


func event(what: String, _args: Array) -> void:
	_busy = 2.0
	if what in ["geyser", "ult_start"]:
		_power = 1.0


func move() -> void:
	if not _hung:
		_hang()
	_sway()
	var home := player == null
	var plain: bool = not home and Worn.of(player) == null      # "Simple": no beams, and his water is plain water
	_busy = maxf(0.0, _busy - delta)
	if mode != "" or ult > 0.05 or speed > 11.0:
		_busy = maxf(_busy, 1.2)
	# ---- where the light points
	var lamp: Node3D = pieces.get("lamp")
	var lit := 1.0
	if lamp != null:
		_spin = wrapf(_spin + delta * lerpf(0.85, 3.2, ult), -PI, PI)
		var want := _spin
		if _busy > 0.0 and not home and ult < 0.3:
			var rest: Transform3D = lamp.get_meta("rest")
			var aim: Vector3 = ((lamp.get_parent() as Node3D).global_basis * rest.basis).orthonormalized().inverse() * player.cam_forward()
			want = atan2(aim.x, aim.z)
			_spin = want
		_yaw = lerp_angle(_yaw, want, 1.0 - exp(-(9.0 if ult < 0.3 else 30.0) * delta))
		var goal := 0.42 + 0.14 * clampf(_busy, 0.0, 1.0) + 0.16 * ult
		_power = lerpf(_power, goal, 1.0 - exp(-4.0 * delta))
		if home and intro_t < skin.intro_time:
			lit = _intro()
		turn_piece("lamp", Vector3.UP, _yaw)
		var flat := skel.global_basis.orthonormalized() * Basis(Vector3.UP, _yaw) * Vector3.BACK
		if _busy > 0.0 and not home and ult < 0.3:
			flat = flat.lerp(player.cam_forward(), _aimed)
		_aimed = move_toward(_aimed, 1.0 if _busy > 0.0 else 0.0, delta * 4.0)
		if flat.length() > 0.05:
			_light.basis = lamp.global_basis.orthonormalized().inverse() * Basis.looking_at(-flat.normalized(), Vector3.UP if absf(flat.normalized().y) < 0.99 else Vector3.RIGHT)
		for b in _beams:
			b[1].set_shader_parameter("power", _power * lit * (b[2] if b[2] == 1.0 else b[2] * (1.0 - 0.85 * _aimed)))
			b[0].scale = Vector3(1.0 + 0.15 * ult, 1.0 + 0.15 * ult, 1.0 + 0.5 * ult)
			b[0].visible = lit > 0.02 and not plain
		for m in _lamp_mats:
			m[0].set_shader_parameter("glow", lerpf(0.05, 1.0, lit))
			var c: Color = m[1]
			m[0].set_shader_parameter("albedo", c.lerp(Color(0.16, 0.24, 0.26), 1.0 - lit))
	# ---- the anchor: on his back unless it is at the end of the chain
	var away := mode == "swing" and not plain
	_anchor_k = move_toward(_anchor_k, 0.0 if away else 1.0, delta * (14.0 if away else 3.2))
	var an: Node3D = pieces.get("anchor")
	if an != null:
		an.visible = _anchor_k > 0.02
		turn_piece("anchor", Vector3.BACK, 0.03 * sin(t * 1.3) + 0.5 * (1.0 - _anchor_k), maxf(_anchor_k, 0.02) * (1.0 + 0.25 * sin(PI * _anchor_k) * float(not away)))
	# ---- wind and weight, in his own space
	var inv := skel.global_basis.orthonormalized().inverse()
	var acc := (velocity - _prev) / maxf(delta, 0.001)
	_prev = velocity
	_acc = _acc.lerp(acc.limit_length(40.0), 1.0 - exp(-8.0 * delta))      # (speed changes in steps, 60 a second)
	var wind := inv * (velocity + Vector3(1.6 * sin(t * 0.5), 0.0, 1.6 * cos(t * 0.37)))
	var to := atan2(wind.x, wind.z)
	_vane_v += (angle_difference(_vane, to) * 20.0 - _vane_v * 7.5) * delta
	_vane = wrapf(_vane + clampf(_vane_v, -9.0, 9.0) * delta, -PI, PI)
	turn_piece("vane", Vector3.UP, _vane)
	var pull := (inv * _acc) * 0.018 + (inv * velocity) * 0.012
	var goal2 := Vector2(clampf(pull.z, -0.8, 0.8), clampf(-pull.x, -0.5, 0.15)) + Vector2(0.04 * sin(t * 0.9), 0.02 * sin(t * 0.7))
	_swing_v += ((goal2 - _swing) * 40.0 - _swing_v * 11.0) * delta
	_swing += _swing_v * delta
	_swing = _swing.clamp(Vector2(-1.1, -0.7), Vector2(1.1, 0.25))
	var f: Node3D = pieces.get("float")
	if f != null:
		f.transform = (f.get_meta("rest") as Transform3D) * Transform3D(Basis(Vector3.RIGHT, _swing.x) * Basis(Vector3.BACK, _swing.y), Vector3.ZERO)


## 0.0 dark and bowed; 0.7 a flicker; 1.15 it catches and comes round once; he looks up and lifts a hand.
func _intro() -> float:
	var x := intro_t
	var lit := 0.0
	if x > 0.62:
		lit = 0.55 * float(sin(x * 61.0) > 0.1) * float(x < 1.1)
	lit = maxf(lit, smoothstep(1.12, 1.22, x))
	if lit > 0.5 and x < 2.9:
		_power = maxf(_power, 0.9 * smoothstep(1.1, 1.3, x) * (1.0 - smoothstep(2.3, 2.9, x)))
	_yaw = lerpf(-TAU * 0.9, 0.35, smoothstep(1.1, 2.5, x))         # once round, and it stops on you
	_spin = wrapf(_yaw, -PI, PI)
	var low := 1.0 - smoothstep(0.95, 1.7, x)
	turn_bone("torso", Vector3.RIGHT, 0.26 * low)
	turn_bone("head", Vector3.RIGHT, 0.42 * low - 0.10 * smoothstep(1.5, 1.9, x) * (1.0 - smoothstep(2.5, 3.3, x)))
	var hail := smoothstep(1.5, 2.0, x) * (1.0 - smoothstep(2.6, 3.3, x))
	turn_bone("upperarm_R", Vector3.BACK, -1.15 * hail)
	turn_bone("forearm_R", Vector3.BACK, (-0.95 - 0.22 * sin(x * 9.0)) * hail)
	turn_bone("c_tailR_0", Vector3.BACK, 2.0 * hail)          # the sleeve goes on hanging down
	return lit


static var _cones := {}


static func _cone(length: float, r1: float) -> ArrayMesh:
	var key := "%.2f" % length
	if _cones.has(key):
		return _cones[key]
	var r0 := 0.060
	var z0 := 0.110
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 20
	var m := 5
	for i in m:
		for k in n:
			for q in [[i, k], [i + 1, k], [i + 1, k + 1], [i, k], [i + 1, k + 1], [i, k + 1]]:
				var y := float(q[0]) / m
				var a: float = TAU * q[1] / n
				var d := Vector3(cos(a), sin(a), 0.0)
				st.set_normal((d - Vector3.BACK * (r1 - r0) / length).normalized())
				st.set_uv(Vector2(float(q[1]) / n, y))
				st.add_vertex(d * lerpf(r0, r1, y) + Vector3(0.0, 0.0, z0 + length * y))
	_cones[key] = st.commit()
	return _cones[key]

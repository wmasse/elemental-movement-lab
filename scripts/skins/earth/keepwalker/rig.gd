extends "res://scripts/skins/rig.gd"
## "Keepwalker": the drawbridge on his back comes down on its chains whenever he builds (and stays down for the
## whole ultimate, its gate lit), the portcullis on his chest goes up with it, and the banner on his left
## turret streams against the way he is going. Home screen: a shut castle wakes up.

const FLAG := "res://scripts/skins/earth/keepwalker/flag.gdshader"
const OPEN := 1.02               # radians the bridge drops

var _open := 0.0
var _vel := 0.0
var _hold := 0.0
var _gate := 0.0
var _flag: MeshInstance3D
var _mat: ShaderMaterial
var _yaw := 0.0
var _phase := 0.0
var _wind := 0.2
var _raise := 0.0

static var _cloth: ArrayMesh


func start() -> void:
	var pole: Node3D = pieces.get("banner")
	if pole == null:
		return
	if _cloth == null:
		_cloth = _strip()
	_flag = MeshInstance3D.new()
	_flag.mesh = _cloth
	_mat = ShaderMaterial.new()
	_mat.shader = load(FLAG)
	_flag.material_override = _mat
	_flag.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_flag.extra_cull_margin = 0.5
	pole.add_child(_flag)
	_flag.position = Vector3(0.0, 0.535, 0.0)


## A strip 0.48 long (+z) and 0.24 high, hung from its top corner.
static func _strip() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 12
	for i in n + 1:
		for j in 3:
			st.set_uv(Vector2(float(i) / n, j * 0.5))
			st.set_normal(Vector3.RIGHT)
			st.add_vertex(Vector3(0.0, -0.24 * j * 0.5, 0.012 + 0.48 * i / n))
	for i in n:
		for j in 2:
			var a := i * 3 + j
			for q in [a, a + 3, a + 1, a + 1, a + 3, a + 4]:
				st.add_index(q)
	return st.commit()


func event(what: String, _args: Array) -> void:
	match what:
		"build":
			_hold = 0.55
			_vel += 5.0
		"slam":
			_hold = 0.35
			_vel += 9.0


func move() -> void:
	_hold = maxf(0.0, _hold - delta)
	var want := clampf(ult * 1.0 + (1.0 if _hold > 0.0 else 0.0), 0.0, 1.0)
	var lift := 0.0
	if player == null and intro_t < skin.intro_time:
		want = 1.0 if intro_t > 0.95 and intro_t < skin.intro_time - 0.9 else 0.0
		lift = _intro()
	elif player == null:
		want = 0.0
	# the bridge falls free and is stopped by its chains; it is wound up slowly
	if want > _open:
		_vel += 34.0 * delta
	else:
		_vel = lerpf(_vel, -1.6 if _open > want else 0.0, 1.0 - exp(-10.0 * delta))
	_open += _vel * delta
	if _open > 1.0:
		_open = 1.0
		_vel = -0.28 * _vel if _vel > 0.8 else 0.0
	elif _open < 0.0:
		_open = 0.0
		_vel = 0.0
	# standing and running, the loose bridge knocks a little
	var rattle := 0.030 * absf(sin(t * 9.0)) * clampf(speed / 10.0, 0.0, 1.0) * (1.0 if on_floor else 0.3)
	_bridge(OPEN * _open + rattle * (1.0 - _open))
	_gate = lerpf(_gate, maxf(want, lift), 1.0 - exp(-9.0 * delta))
	var g: Node3D = pieces.get("gate")
	if g != null:
		g.transform = (g.get_meta("rest") as Transform3D) * Transform3D(Basis.IDENTITY.scaled(Vector3(1.0, 1.0 - 0.72 * _gate, 1.0)), Vector3.ZERO)
	_banner()


func _bridge(angle: float) -> void:
	turn_piece("bridge", Vector3.RIGHT, angle)        # (back is +z: the top goes back and down)
	var br: Node3D = pieces.get("bridge")
	if br == null:
		return
	for tag in ["R", "L"]:
		var c: Node3D = pieces.get("chain_" + tag)
		if c == null:
			continue
		var rest: Transform3D = c.get_meta("rest")
		# from the top of the frame to the bridge's far corner
		var tip: Vector3 = br.transform * Vector3(0.158 if tag == "R" else -0.158, 0.40, 0.012)
		var d := rest.affine_inverse() * tip
		var l := maxf(d.length(), 0.05)
		var y := -d / l
		var x := Vector3.RIGHT
		var z := x.cross(y).normalized()
		x = y.cross(z).normalized()
		c.transform = rest * Transform3D(Basis(x, y * (l / 0.30), z), Vector3.ZERO)


func _banner() -> void:
	if _flag == null:
		return
	# the air he feels, seen from the pole
	var pole: Node3D = pieces["banner"]
	var b := pole.global_transform.basis.orthonormalized()
	var air := b.inverse() * (-velocity + Vector3(1.2, 0.0, 0.7))
	var side := Vector2(air.x, air.z).length()
	_wind = lerpf(_wind, clampf(0.16 + side * 0.055 + ult * 0.3, 0.0, 1.0), 1.0 - exp(-4.0 * delta))
	if side > 0.3:
		_yaw = lerp_angle(_yaw, atan2(air.x, air.z), 1.0 - exp(-5.0 * delta))
	_phase = fposmod(_phase + delta * (4.0 + 15.0 * _wind), TAU * 50.0)
	_raise = lerpf(_raise, ult, 1.0 - exp(-5.0 * delta))
	_flag.transform = Transform3D(Basis(Vector3.UP, _yaw).scaled(Vector3.ONE * (1.0 + 0.45 * _raise)), Vector3(0.0, 0.535, 0.0))
	_mat.set_shader_parameter("wind", _wind)
	_mat.set_shader_parameter("phase", _phase)


## A castle with the gates shut, head sunk between the towers; the horn, the gate goes up and the bridge
## comes down, he straightens and stamps, and it is wound up again.
func _intro() -> float:
	var down := 1.0 - smoothstep(0.55, 1.25, intro_t)
	turn_bone("spine", Vector3.RIGHT, -0.34 * down)
	turn_bone("head", Vector3.RIGHT, -0.42 * down + 0.16 * smoothstep(1.2, 1.5, intro_t) * (1.0 - smoothstep(2.3, 2.9, intro_t)))
	turn_bone("upperarm_R", Vector3.BACK, 0.10 * down)
	turn_bone("upperarm_L", Vector3.BACK, -0.10 * down)
	var proud := smoothstep(1.15, 1.45, intro_t) * (1.0 - smoothstep(2.3, 3.0, intro_t))
	turn_bone("upperarm_R", Vector3.BACK, 0.42 * proud)
	turn_bone("upperarm_L", Vector3.BACK, -0.42 * proud)
	turn_bone("forearm_R", Vector3.RIGHT, 0.55 * proud)
	turn_bone("forearm_L", Vector3.RIGHT, 0.55 * proud)
	# a slow half turn, so the bridge is seen coming down, and back to the front
	var k := smoothstep(0.75, 1.45, intro_t) * (1.0 - smoothstep(2.35, 3.25, intro_t))
	turn_bone("pelvis", Vector3.UP, 2.3 * k)
	return proud

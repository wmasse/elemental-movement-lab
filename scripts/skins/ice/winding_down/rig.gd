extends "res://scripts/skins/rig.gd"
## "Winding Down": the key in her back turns with her real speed, a dash is a pirouette, and
## on the home screen she is a doll that has run down and is wound up again.
## Her eyes are painted shut. In the ultimate they snap open: her head turns right round to look
## back at whoever is behind her (so the player sees it too), clicks forward again, and the eyes
## draw two lit ribbons past her face for as long as it runs.

var _key := 0.0
var _rate := 0.0
var _spin := 9.0               # s since the last dash
var _tick := 0.0
var _tilt := 0.0
var _open := 0.0               # the eyes: 0 painted shut, 1 open (a little more when they snap)
var _open_v := 0.0
var _look := 9.0               # s since the ultimate began: the look over her shoulder
var _ran := false
var _trail: MeshInstance3D
var _path := {}                # eye -> [[position, time], ...]

const LOOK := [[0.00, 0.0], [0.10, 0.34], [0.20, 0.70], [0.30, 1.0], [0.95, 1.0], [1.05, 0.52], [1.18, 0.0]]
const TRAIL := 0.34            # s of ribbon behind each eye


func start() -> void:
	_trail = MeshInstance3D.new()
	_trail.mesh = ImmediateMesh.new()
	_trail.top_level = true
	_trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_trail.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var m := ShaderMaterial.new()
	m.shader = load("res://scripts/skins/ice/winding_down/eye_trail.gdshader")
	_trail.material_override = m
	_trail.visible = false
	add_child(_trail)
	_eyes(0.0)


func event(what: String, _args: Array) -> void:
	if what == "dash":
		_spin = 0.0


func move() -> void:
	# turns a second: ticking over at rest, a blur at full speed, wild in the ultimate
	var want := 0.22 + speed * 0.055 + ult * 5.0
	if player == null and intro_t < skin.intro_time:
		want = 2.6 if intro_t > 0.35 and intro_t < 1.5 else 0.15
	_rate = lerpf(_rate, want, 1.0 - exp(-5.0 * delta))
	_key = fposmod(_key + _rate * TAU * delta, TAU)
	# at rest the key moves the way a clockwork does: in little steps
	var step := TAU / 24.0
	var slow := 1.0 - smoothstep(0.5, 1.2, _rate)
	var f := _key / step
	var shown := lerpf(_key, (floorf(f) + smoothstep(0.55, 1.0, f - floorf(f))) * step, slow)
	# (small while she looks back over it, then it springs out again)
	var small := smoothstep(0.0, 0.14, _look) * (1.0 - smoothstep(1.0, 1.16, _look))
	turn_piece("key", Vector3.BACK, -shown, (1.0 + 0.10 * ult * sin(t * 31.0)) * (1.0 - 0.72 * small))

	# a doll's head: it holds still, then clicks over a little
	_tick += delta
	if _tick > 1.1:
		_tick = 0.0
		_tilt = [0.0, 0.07, -0.05, 0.03][randi() % 4]
	if player == null or speed < 1.0:
		turn_bone("head", Vector3.BACK, _tilt)

	# pirouette: one full turn of the whole body
	_spin += delta
	if _spin < 0.5:
		var k := _spin / 0.5
		turn_bone("pelvis", Vector3.UP, TAU * (1.0 - pow(1.0 - k, 2.4)))

	# the look back: her head turns round in clicks, holds, and clicks to the front again
	if ult > 0.0 and not _ran:
		_look = 0.0
	_ran = ult > 0.0
	_look += delta
	if _look < 1.18:
		var turned := 0.0
		for i in LOOK.size() - 1:
			if _look >= LOOK[i][0]:
				turned = lerpf(LOOK[i][1], LOOK[i + 1][1], smoothstep(0.0, 0.7, (_look - LOOK[i][0]) / (LOOK[i + 1][0] - LOOK[i][0])))
		turn_bone("head", Vector3.UP, PI * turned)

	if player == null:
		_intro()
	var awake: bool = (ult > 0.0 and _look > 0.22) if player != null else (intro_t > 1.5 and intro_t < skin.intro_time + 0.5)
	# open with a snap that goes a little too far; shut slowly, like something running down
	if awake:
		_open_v += ((1.0 - _open) * 900.0 - _open_v * 26.0) * delta
		_open = clampf(_open + _open_v * delta, 0.0, 1.35)
	else:
		_open_v = 0.0
		_open = move_toward(_open, 0.0, delta * 4.0)
	_eyes(_open)
	_ribbons(awake and player != null)


func _eyes(open: float) -> void:
	for k in ["eye_L", "eye_R", "lids"]:
		var n: Node3D = pieces.get(k)
		if n == null:
			continue
		var h := open * (1.0 + 0.35 * _gleam()) if k != "lids" else 1.0 - smoothstep(0.0, 0.35, open)
		n.visible = h > 0.02
		n.transform = (n.get_meta("rest") as Transform3D) * Transform3D(Basis.from_scale(Vector3(0.9 + 0.1 * minf(h, 2.0), maxf(h, 0.02), 1.0)), Vector3.ZERO)


## 0..1: how hard the eyes shine just after they snapped open.
func _gleam() -> float:
	return smoothstep(0.20, 0.34, _look) * (1.0 - smoothstep(0.70, 1.05, _look))


## Light drawn by the open eyes: a gleam as they open, and a ribbon from each temple through the
## last places it was.
func _ribbons(on: bool) -> void:
	var im: ImmediateMesh = _trail.mesh
	if not on and _path.is_empty():
		return
	im.clear_surfaces()
	var cam := get_viewport().get_camera_3d()
	var any := false
	for k in ["eye_L", "eye_R"]:
		var n: Node3D = pieces.get(k)
		if n == null or cam == null:
			continue
		var p: Array = _path.get_or_add(k, [])
		if on:
			var out := 0.035 if k == "eye_L" else -0.035
			p.push_front([n.global_transform * Vector3(out * 1.2, 0.004, 0.065), t])
		while not p.is_empty() and (t - p[-1][1] > TRAIL or p[0][0].distance_squared_to(p[-1][0]) > 900.0):
			p.pop_back()
		var shine := _gleam() if on else 0.0
		if shine > 0.01:
			any = true
			_star(im, cam, n.global_position, 0.21 * smoothstep(0.0, 1.0, shine) * (1.0 - smoothstep(0.40, 0.62, _look)) * (1.0 + 0.12 * sin(t * 40.0)))
		if p.size() < 3:
			continue
		any = true
		im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
		for i in p.size():
			var at: Vector3 = p[i][0]
			var along: Vector3 = p[maxi(i - 1, 0)][0] - p[mini(i + 1, p.size() - 1)][0]
			var side := along.cross(cam.global_position - at).normalized()
			var age: float = (t - p[i][1]) / TRAIL
			var w := 0.045 * (1.0 - age) * smoothstep(-0.02, 0.22, age) * minf(_open, 1.0) * lerpf(0.5, 1.0, smoothstep(0.95, 1.2, _look))
			for s in [1.0, -1.0]:
				im.surface_set_uv(Vector2(age, s * 0.5 + 0.5))
				im.surface_add_vertex(at + side * w * s)
		im.surface_end()
	_trail.visible = any
	if not any and not on:
		_path.clear()


## A four-pointed gleam that faces the camera, a little in front of the eye.
func _star(im: ImmediateMesh, cam: Camera3D, at: Vector3, r: float) -> void:
	var b := cam.global_basis
	at += (cam.global_position - at).normalized() * 0.16
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 8:
		var a := TAU * i / 8.0
		var c := TAU * (i + 1) / 8.0
		var ra := r * (1.0 if i % 4 == 0 else (0.62 if i % 2 == 0 else 0.13))
		var rc := r * (1.0 if (i + 1) % 4 == 0 else (0.62 if (i + 1) % 2 == 0 else 0.13))
		for v in [[Vector2.ZERO, 0.5], [Vector2(cos(a), sin(a)) * ra, 0.06 if i % 2 == 0 else 0.22], [Vector2(cos(c), sin(c)) * rc, 0.06 if i % 2 == 1 else 0.22]]:
			im.surface_set_uv(Vector2(0.0, v[1]))
			im.surface_add_vertex(at + b.x * v[0].x + b.y * v[0].y)
	im.surface_end()


## Slumped over, wound up click by click, then one slow turn on the spot.
func _intro() -> void:
	if intro_t >= skin.intro_time:
		return
	var s := floorf(intro_t * 14.0) / 14.0          # jerky, a few pictures a second
	var down := 1.0 - smoothstep(0.45, 1.5, s)
	turn_bone("spine", Vector3.RIGHT, -0.75 * down)
	turn_bone("head", Vector3.RIGHT, -0.7 * down)
	turn_bone("head", Vector3.BACK, 0.35 * down)
	turn_bone("arm_u_R", Vector3.RIGHT, -0.5 * down)
	turn_bone("arm_u_L", Vector3.BACK, -0.25 * down)
	var k := clampf((intro_t - 1.5) / (skin.intro_time - 1.5), 0.0, 1.0)
	turn_bone("pelvis", Vector3.UP, TAU * smoothstep(0.0, 1.0, k))

extends "res://scripts/skins/rig.gd"
## "Thousand Folds": the sixteen paper blades along the arms. On the ground they hang folded behind the
## arms like long sleeves; a jump flicks them open, a dash lays them flat along the body, and in a glide
## and in the storm they fan out one after the other into a crane's wings.
##
## All blades are one skinned mesh. They have bones of their own which the hero lacks, so this builds a
## small Skeleton3D for them (one draw per material instead of one per blade) and sets its bones from
## the arms' pose every frame.

const Figure = preload("res://scripts/characters/figure.gd")
const Style = preload("res://scripts/style/style.gd")
const DIR := "res://scripts/skins/air/thousand_folds/"

const BLADES := 8
const LENGTH := [0.560, 0.555, 0.535, 0.505, 0.470, 0.430, 0.400, 0.360]
# open: angle from "straight on past the hand" toward the trailing edge, degrees
const OPEN := [42.0, 53.0, 64.0, 75.0, 86.0, 92.0, 99.0, 106.0]

static var _binds: Array = []        # [[bone name, rest position], ...] in the order of the mesh's skin

var _own_sail: Material
var _sk: Skeleton3D                  # the blades' skeleton
var _rest: Array = []                # position of each blade's hinge at rest, 0..7 right, 8..15 left
var _bone: PackedInt32Array = []     # its bone in _sk
var _arm: Array = []                 # the hero's bones: [forearm R, upper R, forearm L, upper L]
var _k: PackedFloat32Array = []      # how far each blade is open
var _v: PackedFloat32Array = []
var _jump := 9.0
var _dash := 9.0
var _scraps: CPUParticles3D
var _played := 0


func start() -> void:
	# the sails under the arms are drawn by the hero's own script, in this material
	_own_sail = character.get("mat_membrane")
	if _own_sail != null:
		character.mat_membrane = Figure.mat(Style.wash_ex(Color(0.80, 0.82, 0.97), {"double_sided": true, "local": true, "shade": 0.85}), skin.figure)
	_k.resize(BLADES * 2)
	_v.resize(BLADES * 2)
	_build_blades()
	_build_scraps()


func _build_blades() -> void:
	var mesh: MeshInstance3D = parts.get("Air_wings")
	if mesh == null:
		return
	if _binds.is_empty():
		# the names of the blades' bones: dress.gd has already tied them to the arms
		var scene := Figure.load_glb(skin.glb)
		for n in scene.find_children("*", "MeshInstance3D", true, false):
			if String(n.name) == "Air_wings":
				var sk := n.get_node(n.skeleton) as Skeleton3D
				for i in n.skin.get_bind_count():
					var nm := String(n.skin.get_bind_name(i))
					var b: int = sk.find_bone(nm) if nm != "" else n.skin.get_bind_bone(i)
					_binds.append([sk.get_bone_name(b), sk.get_bone_global_rest(b).origin])
		scene.free()
	_sk = Skeleton3D.new()
	_sk.name = "Blades"
	_sk.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var skn := Skin.new()
	_rest.resize(BLADES * 2)
	_bone.resize(BLADES * 2)
	_sk.add_bone("none")
	for b: Array in _binds:
		var nm: String = b[0]
		var at := 0
		if nm.begins_with("blade_"):
			at = _sk.add_bone(nm)
			var i := int(nm.right(1)) + (BLADES if nm[6] == "L" else 0)
			_rest[i] = Vector3(b[1].x, b[1].y, 0.036)        # (the model has them spread out behind the arm)
			_bone[i] = at
		skn.add_bind(at, Transform3D(Basis.IDENTITY, -(b[1] as Vector3)))
	skel.add_child(_sk)
	for key in ["Air_wings", "Air_wingsHull"]:
		var m: MeshInstance3D = parts.get(key)
		if m != null:
			m.skin = skn
			m.skeleton = m.get_path_to(_sk)
	# their shadow is not in the baked one (it would stand still)
	var hull: MeshInstance3D = parts.get("Air_wingsHull")
	if hull != null:
		var sh := MeshInstance3D.new()
		sh.mesh = hull.mesh
		sh.skin = skn
		var sm := StandardMaterial3D.new()
		sm.cull_mode = BaseMaterial3D.CULL_DISABLED
		sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		sh.material_override = sm
		sh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		sh.extra_cull_margin = 4.0
		_sk.add_child(sh)
		sh.skeleton = NodePath("..")
	for n in ["forearm_R", "upper_arm_R", "forearm_L", "upper_arm_L"]:
		_arm.append(skel.find_bone(n))


func _build_scraps() -> void:
	_scraps = CPUParticles3D.new()
	_scraps.amount = 18
	_scraps.lifetime = 1.2
	_scraps.emitting = false
	_scraps.local_coords = false
	_scraps.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_scraps.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_scraps.emission_box_extents = Vector3(0.7, 0.3, 0.12)
	_scraps.direction = Vector3.DOWN
	_scraps.spread = 60.0
	_scraps.gravity = Vector3(0, -0.9, 0)
	_scraps.initial_velocity_min = 0.1
	_scraps.initial_velocity_max = 0.7
	_scraps.angle_min = 0.0
	_scraps.angle_max = 360.0
	_scraps.angular_velocity_min = -260.0
	_scraps.angular_velocity_max = 260.0
	_scraps.scale_amount_min = 0.5
	_scraps.scale_amount_max = 1.0
	var fall := Curve.new()
	fall.add_point(Vector2(0, 0.0))
	fall.add_point(Vector2(0.12, 1.0))
	fall.add_point(Vector2(0.6, 1.0))
	fall.add_point(Vector2(1, 0.0))
	_scraps.scale_amount_curve = fall
	var ramp := Gradient.new()
	ramp.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
	ramp.set_color(0, skin.PAPER)
	ramp.set_color(1, skin.VERM)
	ramp.set_offset(1, 0.88)
	ramp.add_point(0.74, skin.INDIGO)
	_scraps.color_initial_ramp = ramp
	var q := QuadMesh.new()
	q.size = Vector2(0.085, 0.11)
	var m := ShaderMaterial.new()
	m.shader = load(DIR + "scrap.gdshader")
	q.material = m
	_scraps.mesh = q
	_scraps.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_scraps.position = Vector3(0, 0.25, 0.25)
	add_child(_scraps)


func event(what: String, _args: Array) -> void:
	if what == "jump":
		_jump = 0.0
	elif what == "dash":
		_dash = 0.0


func intro() -> void:
	super()
	_played = 0
	for i in _k.size():
		_k[i] = -0.25
		_v[i] = 0.0


## A blade's frame: pointing along `d`, its back (the side with the ridge) toward `n`.
static func _aim(d: Vector3, n: Vector3) -> Quaternion:
	var y := -d.normalized()
	var z := (n - y * n.dot(y)).normalized()
	return Basis(y.cross(z), y, z).get_rotation_quaternion()


func move() -> void:
	_jump += delta
	_dash += delta
	var glide: float = character.get("w_glide") if character.get("w_glide") != null else 0.0
	var soar: float = character.get("w_soar") if character.get("w_soar") != null else 0.0
	var run := clampf(speed / 14.0, 0.0, 1.0)
	var air := 0.0 if on_floor or player == null else 1.0
	var want := maxf(maxf(glide, ult), 0.75 * soar)
	want = maxf(want, 0.16 * air)
	var flick := smoothstep(0.0, 0.05, _jump) * (1.0 - smoothstep(0.24, 0.50, _jump))
	want = maxf(want, 0.95 * flick)
	var dash_k := smoothstep(0.0, 0.05, _dash) * (1.0 - smoothstep(0.24, 0.48, _dash))
	want *= 1.0 - dash_k
	var flutter := 0.10 * air + 0.06 * run + 0.05 * ult
	if player != null and not player.remote:
		# a camera right behind her looks past the blades, not through them
		var cam := get_viewport().get_camera_3d()
		if cam != null:
			want *= smoothstep(1.3, 2.2, cam.global_position.distance_to(character.global_position))
	if player == null and intro_t < skin.intro_time:
		want = _intro()
	_scraps.emitting = glide > 0.3 or ult > 0.3 or _jump < 0.3 or _dash < 0.5 or speed > 11.0 or (player == null and intro_t > 0.8 and intro_t < 2.2)
	if _sk == null:
		return

	# folded, in the body's own space: down and a little back; further back the faster she runs
	var back := lerpf(0.26, 1.15, run * (1.0 - air)) + 0.20 * air
	back = lerpf(back, 0.10, dash_k)
	for side in 2:
		var sx := 1.0 if side == 0 else -1.0
		var fore: Transform3D = skel.get_bone_global_pose(_arm[side * 2])
		var upper: Transform3D = skel.get_bone_global_pose(_arm[side * 2 + 1])
		var qf := fore.basis.get_rotation_quaternion()
		var qu := upper.basis.get_rotation_quaternion()
		var rf: Vector3 = skel.get_bone_global_rest(_arm[side * 2]).origin
		var ru: Vector3 = skel.get_bone_global_rest(_arm[side * 2 + 1]).origin
		for b in BLADES:
			var i := side * BLADES + b
			# each blade a little slower than the one above it: the fan opens from the shoulder
			var stiff := 420.0 - 30.0 * (BLADES - b)
			var h := delta * 0.5
			for s in 2:
				_v[i] += ((want - _k[i]) * stiff - _v[i] * 1.25 * sqrt(stiff)) * h
				_k[i] += _v[i] * h
			var on_fore := b < 5
			var at: Vector3 = fore * ((_rest[i] as Vector3) - rf) if on_fore else upper * ((_rest[i] as Vector3) - ru)
			var ln: float = LENGTH[b]
			var d := Vector3(sx * (0.16 - 0.03 * b), -1.0, back + 0.05 * b)
			d = d.normalized()
			if on_floor and at.y + d.y * ln < 0.10:
				var dy := clampf((0.10 - at.y) / ln, -1.0, 0.2)        # no blade through the floor in a slide
				d = Vector3(d.x, 0.0, maxf(d.z, 0.2)).normalized() * sqrt(1.0 - dy * dy) + Vector3(0, dy, 0)
			var shut := _aim(d, Vector3(sx * (0.62 - 0.05 * b), 0.25, 0.80))
			var a := deg_to_rad(OPEN[b])
			var open := (qf if on_fore else qu) * _aim(Vector3(-sx * sin(a), -cos(a), 0.10), Vector3(0, 0, 1))
			var q := shut.slerp(open, clampf(_k[i], -0.3, 1.25))
			if flutter > 0.001:
				q = q * Quaternion(Vector3.RIGHT, flutter * (0.5 + 0.5 * _k[i]) * sin(t * 23.0 + b * 1.3 + side))
			at += q * Vector3(0, 0, 0.005 * (BLADES - b))           # they lie on one another
			_sk.set_bone_pose_position(_bone[i], at)
			_sk.set_bone_pose_rotation(_bone[i], q)


## Skins page: shut like a letter, bowed; the fan opens behind her, blade by blade she opens, and
## three cranes fold themselves and go.
func _intro() -> float:
	var low := 1.0 - smoothstep(0.55, 1.05, intro_t)
	turn_bone("spine", Vector3.RIGHT, -0.38 * low)
	turn_bone("head", Vector3.RIGHT, -0.62 * low + 0.20 * smoothstep(0.9, 1.3, intro_t) * (1.0 - smoothstep(1.9, 2.8, intro_t)))
	var arms := smoothstep(0.80, 1.20, intro_t) * (1.0 - smoothstep(2.25, 3.0, intro_t))
	turn_bone("upper_arm_R", Vector3.BACK, 1.10 * arms - 0.20 * low)
	turn_bone("upper_arm_L", Vector3.BACK, -1.10 * arms + 0.20 * low)
	turn_bone("forearm_R", Vector3.RIGHT, 1.1 * low - 0.35 * arms)
	turn_bone("forearm_L", Vector3.RIGHT, 1.1 * low - 0.35 * arms)
	var xf: Transform3D = character.global_transform
	var fw := -xf.basis.z.normalized()
	var rt := xf.basis.x.normalized()
	var fx = load(DIR + "fx.gd")
	if _played == 0 and intro_t > 0.72:
		_played = 1
		var f = fx.fan(character, Transform3D(Basis(rt, -fw, Vector3.DOWN), xf.origin + Vector3(0, 0.15, 0) - fw * 0.6), 1.22, 2.0, 0.5)
		f.top_level = true
	if _played >= 1 and _played < 4 and intro_t > 0.85 + 0.22 * (_played - 1):
		var s: float = [-1.0, 1.0, -0.8][_played - 1]
		var a := xf.origin + rt * s * 0.95 + Vector3(0, -0.55 + 0.25 * _played, 0) + fw * 0.1
		var c = fx.crane(character, a, a + rt * s * 0.9 + Vector3(0, 1.9, 0) - fw * 0.3, 0.5, 1.9, 0.5)
		c.top_level = true
		_played += 1
	if intro_t < 0.78:
		return -0.12
	return 1.0 - smoothstep(2.35, 2.9, intro_t)


func _exit_tree() -> void:
	super()
	if _sk != null and is_instance_valid(_sk):
		_sk.queue_free()
	if _own_sail != null and is_instance_valid(character):
		character.mat_membrane = _own_sail

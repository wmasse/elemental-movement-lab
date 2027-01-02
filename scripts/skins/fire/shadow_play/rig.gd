extends "res://scripts/skins/rig.gd"
## "Shadow Play": the control rods swing from the hands, the rays round the sun on the back turn tooth by
## tooth, and the right half of the cape is worked as the mirror image of the left.
## Home screen: a dead puppet, the lamp goes on, they get up by themselves.

const Worn = preload("res://scripts/skins/worn.gd")
const ROD := 0.86              # m from the hand to the ball at the end

# right cape bones <- the left ones they copy (tools/skin_shadow_play_build.py)
const MIRROR := [["cape_4", "cape_3"], ["cape_1", "cape_2"]]

var _a := 0.0
var _step := 0.0
var _heat := 0.0
var _kick := 0.0
var _dir := {"rod_R": Vector3.DOWN, "rod_L": Vector3.DOWN}
var _vel := {"rod_R": Vector3.ZERO, "rod_L": Vector3.ZERO}
var _last := {}
var _chains := []              # [[left bones], [right bones], parent]


func start() -> void:
	character.set("plume_rest", Vector3(0, -0.2, 1))      # the queue streams back; the hero's crown stands up
	for k in pieces:
		var mesh: Node = (pieces[k] as Node).get_node_or_null("Mesh")
		if mesh != null:
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	# the plates in the shadow model are single sheets: both sides have to cast
	var sh = parts.get("Fire_Shadow")
	if sh != null and sh.material_override != null:
		sh.material_override = sh.material_override.duplicate()
		sh.material_override.cull_mode = BaseMaterial3D.CULL_DISABLED
	for pair in MIRROR:
		var from := []
		var to := []
		for s in "abc":
			from.append(skel.find_bone(pair[1] + s))
			to.append(skel.find_bone(pair[0] + s))
		if -1 in from or -1 in to:
			continue
		_chains.append([from, to])


func event(what: String, _args: Array) -> void:
	if what in ["blast", "ult_impact", "ult_start", "burn"]:
		_kick = 1.0


func move() -> void:
	var want := ult * 0.8
	match mode:
		"jet": want += 0.4
		"hover": want += 0.25
		"burn": want += 0.8
	_kick = maxf(0.0, _kick - delta * 1.8)
	_heat = lerpf(_heat, want, 1.0 - exp(-7.0 * delta))
	if player == null and intro_t < skin.intro_time:
		_intro()
	_cape()
	# twelve clicks a second, never smooth
	_a += delta * (0.35 + 2.6 * _heat + 2.0 * _kick)
	var goal := floorf(_a / 0.1309) * 0.1309
	_step = lerpf(_step, goal, 1.0 - exp(-45.0 * delta))
	turn_piece("rays", Vector3(0.0, 0.1, 1.0).normalized(), _step, 1.0 + 0.16 * minf(_heat, 1.2) + 0.25 * _kick * _kick)
	_rods()


## A limp start; then they pull themselves up in four jerks, throw the arms out and take the bow back.
func _intro() -> void:
	var s := floorf(intro_t * 12.0) / 12.0
	var limp := 1.0
	for at: float in [0.75, 1.0, 1.2, 1.4]:
		if s >= at:
			limp -= 0.25
	var sway := 0.05 * sin(intro_t * 5.0) * limp
	turn_bone("spine", Vector3.RIGHT, -0.50 * limp)
	turn_bone("spine", Vector3.BACK, sway)
	turn_bone("head", Vector3.RIGHT, -0.75 * limp)
	turn_bone("head", Vector3.BACK, 0.30 * limp)
	var arms := clampf((s - 1.35) / 0.2, 0.0, 1.0) * (1.0 - smoothstep(2.3, 3.0, intro_t))
	turn_bone("upper_arm_R", Vector3.BACK, 1.35 * arms + 0.15 * limp)
	turn_bone("upper_arm_L", Vector3.BACK, -1.15 * arms - 0.15 * limp)
	turn_bone("forearm_R", Vector3.BACK, 0.45 * arms)
	turn_bone("forearm_L", Vector3.BACK, -0.45 * arms)
	_heat = maxf(_heat, clampf((intro_t - 0.5) * 5.0, 0.0, 1.0) * (1.0 - smoothstep(2.4, 3.2, intro_t)))
	if absf(intro_t - 1.4) < 0.05:
		_kick = 1.0


## What the left plates do, mirrored: the right ones hang on bones that sit elsewhere on the hero.
func _cape() -> void:
	for c in _chains:
		var from: Array = c[0]
		var to: Array = c[1]
		var pose := Transform3D.IDENTITY
		var rest := Transform3D.IDENTITY
		var above := Transform3D.IDENTITY
		var above_rest := Transform3D.IDENTITY
		for i in 3:
			pose = pose * skel.get_bone_pose(from[i])
			rest = rest * skel.get_bone_rest(from[i])
			var s := (pose * rest.affine_inverse()).orthonormalized()
			var q := s.basis.get_rotation_quaternion()
			q = Quaternion(q.x, -q.y, -q.z, q.w)
			s = Transform3D(Basis(q), Vector3(-s.origin.x, s.origin.y, s.origin.z))
			above_rest = above_rest * skel.get_bone_rest(to[i])
			var now := s * above_rest
			var local := above.affine_inverse() * now
			skel.set_bone_pose_position(to[i], local.origin)
			skel.set_bone_pose_rotation(to[i], local.basis.get_rotation_quaternion())
			above = now


func _rods() -> void:
	# in the ultimate the rods are up there, working the bird (fx.gd), unless this wearer's effects are
	# switched to "Simple" here: then there is no bird
	var away := ult > 0.5 and Worn.of(player) != null
	var floor_y := skel.global_position.y
	for k: String in _dir:
		var n: Node3D = pieces.get(k)
		if n == null:
			continue
		n.visible = not away
		var at: Vector3 = (n.get_parent() as Node3D).global_transform * (n.get_meta("rest") as Transform3D).origin
		var v: Vector3 = (at - _last.get(k, at)) / maxf(delta, 0.001)
		_last[k] = at
		if v.length() > 90.0:
			v = Vector3.ZERO
		# a stick on a string: gravity, the wind of moving, and it knocks about a little
		var pull := Vector3.DOWN * 9.8 - v * 0.55
		if pull.length() > 26.0:
			pull = pull.normalized() * 26.0
		var d: Vector3 = _dir[k]
		var w: Vector3 = _vel[k]
		for i in 2:
			var h := delta * 0.5
			w += (pull * 7.0 - d * pull.dot(d) * 7.0) * h
			w *= exp(-4.5 * h)
			w -= d * w.dot(d)
			if w.length() > 14.0:
				w = w.normalized() * 14.0
			d = (d + w * h).normalized()
		if on_floor:
			var low := (floor_y + 0.05 - at.y) / ROD
			if d.y < low and low < 0.0:
				var flat := Vector3(d.x, 0.0, d.z)
				if flat.length() < 0.05:
					flat = skel.global_basis.x * (1.0 if k == "rod_R" else -1.0) + skel.global_basis.z * 0.5
				d = flat.normalized() * sqrt(maxf(1.0 - low * low, 0.0)) + Vector3.UP * low
				w *= 0.6
		_dir[k] = d
		_vel[k] = w
		var x := skel.global_basis.x.normalized()
		x = (x - d * x.dot(d))
		x = x.normalized() if x.length() > 0.1 else d.cross(Vector3.FORWARD).normalized()
		n.global_transform = Transform3D(Basis(x, -d, x.cross(-d)), at)


func _exit_tree() -> void:
	if is_instance_valid(character):
		character.set("plume_rest", Vector3(0, 0.8, 0.6))
	super()
	if skel != null and is_instance_valid(skel):
		for c in _chains:
			for b in c[1]:
				skel.set_bone_pose_position(b, skel.get_bone_rest(b).origin)

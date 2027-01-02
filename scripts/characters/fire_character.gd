extends Node3D
## FIRE hero: Vesper Flint, "the Encore".
## A fire-eater who headlined a travelling carnival until the finale burned the big top
## down; every fight since has been the comeback show. Chest out, chin up, always playing
## to the back row.
##
## The model (assets/characters/fire/fire.glb, built by tools/fire_character_build.py with
## tools/hero_lib.py) is ONE skinned mesh on one skeleton, plus its ink hull: elbows, knees and
## waist bend as continuous skin, the half-cape and the coat tails are each one cloth cut into
## flame points with a short bone chain per point, and each hand has a thumb and fingers that
## close into a fist. Materials are set up by Figure.dress (baked occlusion, gloss, glow).
## Nothing is baked as animation. Every frame this script
##   1. blends tables of joint angles by state weights (idle, run, air, jet, hover,
##      afterburner, slide, and the Phoenix ultimate's rise / hang / dive),
##   2. adds springs for landing and blast recoil, the acting beats (act.gd: wind-up, strike past
##      the pose, follow-through: tables BEATS) and the aiming pose of the pistol mode (aim.gd),
##   3. leans the whole body along its line of travel and keeps the lower foot on the floor,
##   4. swings the cloth chains as damped pendulums, and
##   5. writes the result to the Skeleton3D.
## The script keeps its own forward kinematics in "joint space": every joint's axes are the
## skeleton's axes at rest (x = character's right, y = up, z = back), whatever orientation
## the bone has in the file.
##
## Joint angles are Vector3(x, y, z) in DEGREES, applied as Rz * Rx * Ry:
##   y  twist about the bone, then
##   x  swing forward(+) / back(-) for limbs; lean back(+) / forward(-) for spine and head
##   z  sideways: +z moves a hanging limb toward the character's right.

const Style = preload("res://scripts/style/style.gd")
const Figure = preload("res://scripts/characters/figure.gd")
const Face = preload("res://scripts/characters/face.gd")
const Act = preload("res://scripts/characters/act.gd")
const Aim = preload("res://scripts/characters/aim.gd")
# The mask acts (scripts/characters/face.gd): burning eyes, gold brow blades, the grin.
const FACE := {"eye_tilt": 9.0, "brow_tilt": 20.0, "brow_raise": 0.017, "eye_look": Vector2(0.007, 0.004),
	"mouth_open": Vector2(1.05, 2.4), "eye_wide": 0.5,
	"expr": {"effort": {"mouth": 0.5, "open": 0.5}, "joy": {"mouth": 1.0, "open": 1.45}, "ult": {"open": 1.6, "mouth": 1.0}}}
# Rendering pass options, see scripts/characters/figure.gd.
const FIGURE := {"shade": 1.25, "sat": 1.05, "lift": 0.22, "rim": 0.4, "rim_color": Color(1.0, 0.62, 0.3)}
const GLB := "res://assets/characters/fire/fire.glb"
# How each material of the model is shaded, found by a piece of its name (Figure.dress).
# The hot colours carry some of their own light so the hero stays readable in shadow.
const SHADE_BASE := {"ao": 1.0, "cam_rim": 0.3, "cam_rim_color": Color(1.0, 0.5, 0.22)}
const SHADE := {
	"yellow_hot": {"glow": 0.9, "ao": 0.0},
	"yellow": {"glow": 0.16, "gloss": 0.6, "gloss_size": 0.08, "gloss_color": Color(1.0, 0.95, 0.75), "metal": 0.9,
		"edge_light": 0.5, "edge_color": Color(1.0, 0.96, 0.8), "bands": 2},
	"magenta": {"glow": 0.28},
	# lacquered plates: hard light, a worn line on the edges
	"ember": {"glow": 0.06, "gloss": 0.4, "gloss_size": 0.1, "gloss_color": Color(1.0, 0.86, 0.6), "bands": 2, "soft": 0.02,
		"edge_light": 0.45, "edge_color": Color(1.0, 0.85, 0.5)},
	"ember_cloth": {"glow": 0.05, "soft": 0.08, "paint_depth": 1.0, "variation": 1.2},
	"ember_flame": {"glow": 0.34, "ao": 0.35, "soft": 0.14},
	"red": {"soft": 0.05},
	"red_cloth": {"soft": 0.08, "paint_depth": 1.0, "variation": 1.2},
	"red_horn": {"gloss": 0.6, "gloss_size": 0.06, "gloss_color": Color(1.0, 0.8, 0.6), "sheen": 0.14, "soft": 0.02},
	"ivory": {"gloss": 0.35, "gloss_size": 0.05, "glow": 0.08, "sheen": 0.1, "paint_depth": 1.0, "ao": 0.8},
	"soot": {"gloss": 0.28, "gloss_size": 0.06, "gloss_color": Color(1.0, 0.62, 0.4)},
	"soot_leather": {"sheen": 0.18, "gloss": 0.16, "gloss_size": 0.2, "gloss_color": Color(1.0, 0.72, 0.5), "variation": 0.9,
		"edge_light": 0.3, "edge_color": Color(1.0, 0.7, 0.5)},
	"charcoal_cloth": {"soft": 0.08, "paint_depth": 1.0},
	"skin": {"terminator": 0.35, "soft": 0.06},
}
## The acting, laid over the pose tables further down (degrees, as there). Per beat:
##   "wind"   the counter pose of the wind-up: she coils away from where the move goes
##   "past"   added while the move is on, and overshot when it starts (act.strike goes past 1)
##   "after"  what keeps going when it lets go
const BEATS := {
	"jet": {   # gathers the fire to her chest in a crouch, then slams both palms back; after: thrown open
		"wind": {"tor": Vector3(-26, 16, 0), "hd": Vector3(12, -10, 0),
			"uaR": Vector3(58, 0, -14), "faR": Vector3(66, 0, 0), "uaL": Vector3(58, 0, 14), "faL": Vector3(66, 0, 0),
			"thR": Vector3(40, 0, 6), "shR": Vector3(-64, 0, 0), "ftR": Vector3(24, 0, 0),
			"thL": Vector3(32, 0, -8), "shL": Vector3(-54, 0, 0), "ftL": Vector3(22, 0, 0)},
		"past": {"tor": Vector3(9, 0, 0), "uaR": Vector3(-14, 0, 12), "uaL": Vector3(-14, 0, -12),
			"thL": Vector3(-10, 0, 0)},
		"after": {"tor": Vector3(-16, 14, 0), "hd": Vector3(-8, 0, 0),
			"uaR": Vector3(46, 0, 30), "faR": Vector3(24, 0, 0), "uaL": Vector3(30, 0, -38), "faL": Vector3(30, 0, 0),
			"thR": Vector3(26, 0, 0), "shR": Vector3(-34, 0, 0), "thL": Vector3(12, 0, 0), "shL": Vector3(-22, 0, 0)},
	},
	"hover": {   # a small dip, palms pulled up to the ribs, then pressed down; after: arms float up
		"wind": {"tor": Vector3(-12, 0, 0), "uaR": Vector3(-26, 0, 8), "faR": Vector3(58, 0, 0),
			"uaL": Vector3(-26, 0, -8), "faL": Vector3(58, 0, 0),
			"thR": Vector3(22, 0, 0), "shR": Vector3(-34, 0, 0), "thL": Vector3(22, 0, 0), "shL": Vector3(-34, 0, 0)},
		"past": {"tor": Vector3(5, 0, 0), "hd": Vector3(4, 0, 0), "uaR": Vector3(0, 0, 10), "uaL": Vector3(0, 0, -10)},
		"after": {"tor": Vector3(6, 0, 0), "uaR": Vector3(0, 0, 36), "uaL": Vector3(0, 0, -36),
			"thR": Vector3(14, 0, 0), "shR": Vector3(-20, 0, 0)},
	},
	"burn": {   # rolled up tight, arms crossed; then one long line; after: bursts open like a curtain call
		"wind": {"tor": Vector3(-34, 0, 0), "hd": Vector3(-44, 0, 0),
			"uaR": Vector3(66, 0, -26), "faR": Vector3(104, 0, 0), "uaL": Vector3(66, 0, 26), "faL": Vector3(104, 0, 0),
			"thR": Vector3(66, 0, 0), "shR": Vector3(-92, 0, 0), "ftR": Vector3(30, 0, 0),
			"thL": Vector3(54, 0, 0), "shL": Vector3(-80, 0, 0), "ftL": Vector3(30, 0, 0)},
		"past": {"tor": Vector3(7, 0, 0), "uaR": Vector3(-8, 0, 8), "uaL": Vector3(-8, 0, -8),
			"thR": Vector3(-5, 0, 0), "thL": Vector3(-5, 0, 0)},
		"after": {"tor": Vector3(18, 0, 0), "hd": Vector3(-14, 0, 0),
			"uaR": Vector3(24, 0, 78), "faR": Vector3(14, 0, 0), "uaL": Vector3(24, 0, -78), "faL": Vector3(14, 0, 0),
			"thR": Vector3(44, 0, 0), "shR": Vector3(-58, 0, 0), "thL": Vector3(-10, 0, 0)},
	},
	"slide": {
		"wind": {"tor": Vector3(-16, -18, 0), "uaL": Vector3(-30, 0, -20), "uaR": Vector3(34, 0, 10)},
		"past": {"tor": Vector3(-5, 4, 0), "uaL": Vector3(0, 0, -12)},
		"after": {"tor": Vector3(-14, 0, 0), "uaR": Vector3(30, 0, 14), "uaL": Vector3(20, 0, -20)},
	},
	# the Phoenix: one long wind-up (the deepest crouch she has), the launch, a held breath at the
	# top with the wings mantled, the stoop, and the landing thrown open to the crowd
	"ult_rise": {
		"wind": {"tor": Vector3(-26, 0, 0), "hd": Vector3(-8, 0, 0), "uaR": Vector3(14, 0, -10), "uaL": Vector3(14, 0, 10),
			"thR": Vector3(48, 0, 12), "shR": Vector3(-58, 0, 0), "ftR": Vector3(52, 0, 0),
			"thL": Vector3(56, 0, -12), "shL": Vector3(-72, 0, 0), "ftL": Vector3(52, 0, 0)},
		"past": {"tor": Vector3(8, 0, 0), "hd": Vector3(6, 0, 0), "uaR": Vector3(0, 0, 12), "uaL": Vector3(0, 0, -12)},
		"after": {"tor": Vector3(8, 0, 0)},
	},
	"ult_hang": {
		"wind": {"uaR": Vector3(0, 0, 26), "uaL": Vector3(0, 0, -26), "tor": Vector3(10, 0, 0)},
		"past": {"uaR": Vector3(-12, 0, 0), "uaL": Vector3(-12, 0, 0)},
		"after": {},
	},
	"ult_dive": {
		"wind": {"tor": Vector3(-14, 0, 0), "uaR": Vector3(20, 0, 62), "faR": Vector3(30, 0, 0),
			"uaL": Vector3(20, 0, -62), "faL": Vector3(30, 0, 0), "thR": Vector3(30, 0, 0), "shR": Vector3(-40, 0, 0)},
		"past": {"uaR": Vector3(-8, 0, -4), "uaL": Vector3(-8, 0, 4), "hd": Vector3(4, 0, 0)},
		"after": {"tor": Vector3(-24, 0, 0), "hd": Vector3(18, 0, 0),
			"uaR": Vector3(30, 0, 66), "faR": Vector3(20, 0, 0), "uaL": Vector3(30, 0, -66), "faL": Vector3(20, 0, 0),
			"thR": Vector3(30, 0, 10), "thL": Vector3(18, 0, -12), "shR": Vector3(-40, 0, 0), "shL": Vector3(-30, 0, 0)},
	},
	# the blast (a one-shot, over anything): the right shoulder is drawn back and the free hand
	# points the way, then the whole side is thrown behind the palm; after: the arm kicks up
	"blast": {
		"wind": {"tor": Vector3(6, -38, 0), "hd": Vector3(0, 26, 0), "uaR": Vector3(-78, 0, 22), "faR": Vector3(84, 0, 0),
			"uaL": Vector3(56, 0, 6), "faL": Vector3(16, 0, 0)},
		"past": {"tor": Vector3(-4, 34, 0), "hd": Vector3(0, -22, 0), "uaL": Vector3(-34, 0, -16), "faL": Vector3(34, 0, 0),
			"thL": Vector3(14, 0, -6), "shL": Vector3(-14, 0, 0), "thR": Vector3(-12, 0, 8)},
		"after": {"uaR": Vector3(34, 0, 12), "faR": Vector3(26, 0, 0), "tor": Vector3(10, -12, 0), "uaL": Vector3(0, 0, -18)},
	},
}
const BEAT_OF := {"jet": "jet", "hover": "hover", "burn": "burn", "slide": "slide",
	"rise": "ult_rise", "hang": "ult_hang", "dive": "ult_dive"}      # state -> beat
const LN2 := 0.69314718
const FEET_Y := -0.9
const HAND_SCALE := 1.42          # baked into the model (tools/fire_character_build.py)
const GROUND_LEAN := 0.66        # radians: the furthest the body line tips while the feet are down
# Joints that may not sink into the floor while she stands on it: key -> radius of the body there.
const GROUND_R := {"hd": 0.15, "pel": 0.14, "uaR": 0.07, "uaL": 0.07, "faR": 0.06, "faL": 0.06,
	"haR": 0.1, "haL": 0.1, "thR": 0.09, "thL": 0.09, "shR": 0.08, "shL": 0.08}
const ULT_REMOTE_NODE := "UltFireRemote"   # scripts/ultimates/fire.gd: another player's Phoenix

const JOINTS := {
	"pel": "pelvis", "hd": "head",
	"uaR": "upper_arm_R", "faR": "forearm_R", "haR": "hand_R",
	"uaL": "upper_arm_L", "faL": "forearm_L", "haL": "hand_L",
	"thR": "thigh_R", "shR": "shin_R", "ftR": "foot_R",
	"thL": "thigh_L", "shL": "shin_L", "ftL": "foot_L",
}
const STATES := ["idle", "run", "air", "jet", "hover", "burn", "slide", "rise", "hang", "dive"]
# How far the fingers are closed in each state, degrees per knuckle: [right, left].
# Fists when she runs, open palms when the hands are nozzles.
const CURL := {
	"idle": [78.0, 22.0], "run": [66.0, 66.0], "air": [14.0, 8.0], "jet": [0.0, 0.0], "hover": [4.0, 4.0],
	"burn": [0.0, 0.0], "slide": [30.0, 12.0], "rise": [6.0, 6.0], "hang": [0.0, 0.0], "dive": [18.0, 18.0],
}

var player
var rig: Node3D
var skel: Skeleton3D
var skel_rel := Transform3D.IDENTITY   # skeleton space -> rig space (constant)
var ok := false

# skeleton (all per instance; nothing static holds a node)
var bi := {}                            # bone name -> index
var par := PackedInt32Array()
var order := PackedInt32Array()         # parents before children
var off := PackedVector3Array()         # joint position relative to the parent joint, at rest
var rest_b: Array[Basis] = []           # bone orientation at rest, skeleton space
var q: Array[Quaternion] = []           # joint rotations this frame (joint space)
var V: Array[Transform3D] = []          # solved joints, skeleton space
var joints := {}                        # pose key -> bone index
var b_spine := -1
var b_chest := -1
var b_fing := [[-1, -1], [-1, -1]]      # [right, left] x [knuckle, middle]
var b_thumb := [[-1, -1], [-1, -1]]     # [right, left] x [root, tip]

var weights := {}
var t := 0.0
var phase := 0.0
var tilt := Quaternion.IDENTITY
var roll := 0.0
var turn_rate := 0.0
var prev_heading := 0.0
var land := 0.0
var land_v := 0.0
var recoil := 0.0
var recoil_v := 0.0
var recoil_dir := Vector3.FORWARD
var prev_on_floor := true
var prev_since := 99.0
var prev_vel := Vector3.ZERO
var accel_s := Vector3.ZERO
var ground_fix := 0.0
var ground_w := 1.0
var chains: Array = []
var plume: Array = []
var plume_rest := Vector3(0, 0.8, 0.6)   # where the crown points at rest, head space (a skin may lay it back)
var flourish := 0.0
var hover_hold := 0.0
var ult_dir := Vector3.UP
var ult_k := 0.0
var face: Face
var squash := 1.0
var act := Act.new()           # the beat of whatever state she is in
var act_blast := Act.new()     # the blast runs on its own clock: it can go off in the middle of any of them
var gun := Aim.new()


static func load_glb(path: String) -> Node3D:
	return Figure.load_glb(path)


func setup(p) -> void:
	player = p
	for s in STATES:
		weights[s] = 1.0 if s == "idle" else 0.0
	act.times = {"jet": {"antic": 0.06}, "hover": {"antic": 0.06, "power": 0.7}, "slide": {"antic": 0.05, "power": 0.7},
			"burn": {"antic": 0.09, "power": 1.15}, "ult_rise": {"antic": 0.17, "power": 1.2},
			"ult_hang": {"antic": 0.08, "power": 0.6}, "ult_dive": {"antic": 0.12, "power": 1.2}}
	rig = Node3D.new()
	add_child(rig)
	var scene := load_glb(GLB)
	if scene == null:
		push_warning("fire_character: could not load " + GLB)
		_fallback()
		return
	rig.add_child(scene)
	scene.position.y = FEET_Y
	var found := scene.find_children("*", "Skeleton3D", true, false)
	if found.is_empty():
		push_warning("fire_character: " + GLB + " has no skeleton")
		scene.queue_free()
		_fallback()
		return
	skel = found[0]
	for a in scene.find_children("*", "AnimationPlayer", true, false):
		a.queue_free()
	_restyle(scene)
	Figure.apply(scene, FIGURE)
	var n: Node = skel
	while n != rig and n != null:
		skel_rel = (n as Node3D).transform * skel_rel
		n = n.get_parent()
	_read_skeleton()
	if not ok:
		push_warning("fire_character: skeleton in " + GLB + " is missing bones")
		return
	_build_chains()
	face = Face.new(skel, FACE)
	_solve()
	_write()


func _fallback() -> void:
	var m := MeshInstance3D.new()
	var cm := CapsuleMesh.new()
	cm.radius = 0.35
	cm.height = 1.8
	m.mesh = cm
	m.material_override = Style.wash(Color(0.95, 0.41, 0.11))
	add_child(m)


func _restyle(scene: Node) -> void:
	Figure.dress(scene, SHADE, SHADE_BASE)


func _read_skeleton() -> void:
	var n := skel.get_bone_count()
	par.resize(n)
	off.resize(n)
	rest_b.resize(n)
	q.resize(n)
	V.resize(n)
	var depth := []
	for i in n:
		bi[skel.get_bone_name(i)] = i
		par[i] = skel.get_bone_parent(i)
		var r := skel.get_bone_global_rest(i)
		rest_b[i] = r.basis.orthonormalized()
		off[i] = r.origin if par[i] < 0 else r.origin - skel.get_bone_global_rest(par[i]).origin
		q[i] = Quaternion.IDENTITY
		V[i] = Transform3D(Basis.IDENTITY, r.origin)
		var d := 0
		var k := par[i]
		while k >= 0:
			d += 1
			k = skel.get_bone_parent(k)
		depth.append([d, i])
	depth.sort()
	for e in depth:
		order.append(e[1])
	ok = true
	for key in JOINTS:
		joints[key] = bi.get(JOINTS[key], -1)
		if joints[key] < 0:
			ok = false
	b_spine = bi.get("spine", -1)
	b_chest = bi.get("torso", -1)
	if b_spine < 0 or b_chest < 0:
		ok = false
	for s in 2:
		var tag: String = ["R", "L"][s]
		b_fing[s] = [bi.get("fingers_a_" + tag, -1), bi.get("fingers_b_" + tag, -1)]
		b_thumb[s] = [bi.get("thumb_a_" + tag, -1), bi.get("thumb_b_" + tag, -1)]


func _build_chains() -> void:
	for nm in ["cape_1", "cape_2", "cape_3", "cape_4", "tail_1", "tail_2", "tail_3", "tail_4", "sash_1", "sash_2"]:
		var bones := PackedInt32Array()
		for sfx in ["a", "b", "c"]:
			if bi.has(nm + sfx):
				bones.append(bi[nm + sfx])
		if bones.size() < 2:
			continue
		var o := Vector3(off[bones[0]].x, 0.0, off[bones[0]].z)
		o = o.normalized() if o.length() > 0.01 else Vector3.BACK
		var z := PackedFloat32Array()
		z.resize(bones.size())
		chains.append({
			"name": nm, "bones": bones, "parent": par[bones[0]], "out": o, "ax": o.cross(Vector3.UP).normalized(),
			"o": z.duplicate(), "ov": z.duplicate(), "s": z.duplicate(), "sv": z.duplicate(),
			"seed": chains.size() * 1.7,
			"f": 2.6 if nm.begins_with("cape") else (3.2 if nm.begins_with("tail") else 3.8),
		})
	for nm in ["plume_a", "plume_b", "plume_c"]:
		if bi.has(nm):
			plume.append({"b": bi[nm], "r": Vector3.ZERO, "v": Vector3.ZERO})


## Forward kinematics in joint space.
func _solve() -> void:
	for b in order:
		var p := par[b]
		var l := Transform3D(Basis(q[b]), off[b])
		V[b] = l if p < 0 else V[p] * l


## Joint space -> bone poses.
func _write() -> void:
	for b in order:
		var g := Transform3D(V[b].basis * rest_b[b], V[b].origin)
		var p := par[b]
		if p >= 0:
			g = Transform3D(V[p].basis * rest_b[p], V[p].origin).affine_inverse() * g
		skel.set_bone_pose_position(b, g.origin)
		skel.set_bone_pose_rotation(b, g.basis.get_rotation_quaternion())


func _world() -> Transform3D:
	return rig.global_transform * skel_rel


func hand_position() -> Vector3:
	if not ok:
		return global_position + Vector3.UP * 0.4
	if gun.holding():
		return gun.palm(1)
	return _world() * (V[joints["haR"]] * (Vector3(-0.03, -0.06, 0.0) * HAND_SCALE))


## Palm nozzles, world space: [left, right]. Used by the fire effects.
func hand_positions() -> Array:
	if not ok:
		return []
	if gun.holding():
		return [gun.palm(0), gun.palm(1)]
	var w := _world()
	return [w * (V[joints["haL"]] * (Vector3(0.03, -0.06, 0.0) * HAND_SCALE)),
			w * (V[joints["haR"]] * (Vector3(-0.03, -0.06, 0.0) * HAND_SCALE))]


## Boot soles, world space: [left, right].
func foot_positions() -> Array:
	if not ok:
		return []
	var w := _world()
	return [w * (V[joints["ftL"]] * Vector3(0, -0.08, -0.06)), w * (V[joints["ftR"]] * Vector3(0, -0.08, -0.06))]


## The pistol mode: a shot of hers went to `point`; hold the aiming pose for `seconds`.
func aim_at(point: Vector3, seconds := 0.7) -> void:
	gun.at(point, seconds)


# ------------------------------------------------------------------ helpers

static func _q(d: Vector3) -> Quaternion:
	return Quaternion(Vector3.BACK, deg_to_rad(d.z)) * Quaternion(Vector3.RIGHT, deg_to_rad(d.x)) \
			* Quaternion(Vector3.UP, deg_to_rad(d.y))


static func _damp(dt: float, halflife: float) -> float:
	return 1.0 - exp(-LN2 * dt / maxf(halflife, 0.0001))


## Damped spring toward `goal` (f in Hz, z = damping ratio). Returns [x, v].
static func _spring(x: float, v: float, goal: float, f: float, z: float, dt: float) -> Array:
	var steps := int(ceil(dt / 0.008))
	var h := dt / maxf(steps, 1)
	var k := (TAU * f) * (TAU * f)
	var d := 2.0 * z * TAU * f
	for i in steps:
		v += (-k * (x - goal) - d * v) * h
		x += v * h
	return [x, v]


static func _add(into: Dictionary, pose: Dictionary, w: float) -> void:
	if w <= 0.0005:
		return
	for k in pose:
		into[k] = into.get(k, Vector3.ZERO) + pose[k] * w


## The same for a weight that may go below zero (a beat that swings past rest).
static func _lay(into: Dictionary, pose: Dictionary, w: float) -> void:
	if absf(w) <= 0.0005:
		return
	for k in pose:
		into[k] = into.get(k, Vector3.ZERO) + pose[k] * w


# ------------------------------------------------------------------ poses

func _idle() -> Dictionary:
	var b := sin(t * 1.7)
	var slow := sin(t * 0.45)
	var f := flourish
	return {
		"pel": Vector3(-3, -6, 6),
		"tor": Vector3(2 + b * 1.2, 12 + slow * 3.0, -9),
		"hd": Vector3(7, -16 + slow * 14.0, 4),
		# right fist planted on the hip, elbow wide
		"uaR": Vector3(-14, 78, 44 + b * 1.5), "faR": Vector3(92, 0, 0), "haR": Vector3(0, 0, -25),
		# left hand loose, now and then rolling a little flame-flick of the wrist
		"uaL": Vector3(6 + f * 14.0, 0, -14 - b - f * 62.0), "faL": Vector3(20 + f * 55.0, -50 * f, 0),
		"haL": Vector3(0, 0, 12 - f * 40.0 * sin(t * 9.0)),
		"thR": Vector3(-3, -4, -7), "shR": Vector3(-2, 0, 0), "ftR": Vector3(4, -10, 1),
		"thL": Vector3(15, 24, -19), "shL": Vector3(-18, 0, 0), "ftL": Vector3(3, 6, 12),
	}


func _run(k: float) -> Dictionary:
	var s := sin(phase)
	var c := cos(phase)
	var amp := lerpf(24.0, 46.0, k)
	var arm := lerpf(24.0, 44.0, k)
	var flexR := maxf(0.0, cos(phase - 0.45))
	var flexL := maxf(0.0, -cos(phase - 0.45))
	return {
		"pel": Vector3(0, 8 * s, -4 * s),
		"tor": Vector3(6, -15 * s, 5 * s),
		"hd": Vector3(6, 7 * s, -2 * s),
		"uaR": Vector3(-arm * s - 8, 18, 26), "faR": Vector3(72 - 18 * s, 0, 0), "haR": Vector3(0, 0, -10),
		"uaL": Vector3(arm * s - 8, -18, -26), "faL": Vector3(72 + 18 * s, 0, 0), "haL": Vector3(0, 0, 10),
		"thR": Vector3(amp * s + 10, 0, -3), "shR": Vector3(-(14 + (58 + 30 * k) * flexR), 0, 0),
		"ftR": Vector3(-28 * maxf(0.0, -s) + 12 * maxf(0.0, s), 0, 0),
		"thL": Vector3(-amp * s + 10, 0, 3), "shL": Vector3(-(14 + (58 + 30 * k) * flexL), 0, 0),
		"ftL": Vector3(-28 * maxf(0.0, s) + 12 * maxf(0.0, -s), 0, 0),
		"_c": Vector3(0, absf(c), 0),
	}


func _air(vy: float) -> Dictionary:
	var r := clampf(vy / 5.0, -1.0, 1.0)
	var up := maxf(r, 0.0)
	var dn := maxf(-r, 0.0)
	var mid := 1.0 - up - dn
	var out := {}
	# rising: one knee driven up, the other leg long, one arm thrown to the gallery
	_add(out, {
		"tor": Vector3(8, -8, 0), "hd": Vector3(12, 0, 0),
		"uaL": Vector3(158, 0, 28), "faL": Vector3(14, 0, 0), "haL": Vector3(0, 0, -20),
		"uaR": Vector3(-38, 0, 32), "faR": Vector3(30, 0, 0), "haR": Vector3(0, 0, 40),
		"thR": Vector3(62, 0, 0), "shR": Vector3(-95, 0, 0), "ftR": Vector3(-35, 0, 0),
		"thL": Vector3(-20, 0, 0), "shL": Vector3(-8, 0, 0), "ftL": Vector3(-45, 0, 0),
	}, up)
	# apex: tucked, still holding the flourish
	_add(out, {
		"tor": Vector3(6, -6, 0), "hd": Vector3(2, 0, 0),
		"uaL": Vector3(25, 0, -140), "faL": Vector3(35, 0, 0), "haL": Vector3(0, 0, -20),
		"uaR": Vector3(-30, 0, 48), "faR": Vector3(45, 0, 0), "haR": Vector3(0, 0, 30),
		"thR": Vector3(52, 0, 6), "shR": Vector3(-88, 0, 0), "ftR": Vector3(-25, 0, 0),
		"thL": Vector3(14, 0, -8), "shL": Vector3(-55, 0, 0), "ftL": Vector3(-30, 0, 0),
	}, mid)
	# falling: arms thrown up in a V like a curtain call, legs reaching for the floor
	_add(out, {
		"tor": Vector3(-6, 0, 0), "hd": Vector3(-12, 0, 0),
		"uaL": Vector3(10, 0, -132), "faL": Vector3(38, 0, 0), "haL": Vector3(0, 0, 25),
		"uaR": Vector3(10, 0, 132), "faR": Vector3(38, 0, 0), "haR": Vector3(0, 0, -25),
		"thR": Vector3(34, 0, 12), "shR": Vector3(-52, 0, 0), "ftR": Vector3(-20, 0, 0),
		"thL": Vector3(6, 0, -14), "shL": Vector3(-20, 0, 0), "ftL": Vector3(-28, 0, 0),
	}, dn)
	return out


func _jet() -> Dictionary:
	var fl := sin(t * 11.0)
	var f2 := sin(t * 7.3 + 1.0)
	return {
		"pel": Vector3(0, 0, 0),
		"tor": Vector3(10, 0, f2 * 1.5), "hd": Vector3(42, 0, 0),
		# both palms thrust back and down like rocket nozzles, one knee drawn up (so that from
		# behind it is a flying figure, not a standing one)
		"uaR": Vector3(-36 + fl * 1.5, 0, 38 + f2 * 2.0), "faR": Vector3(8, 0, 0), "haR": Vector3(0, 0, 68),
		"uaL": Vector3(-36 - fl * 1.5, 0, -38 - f2 * 2.0), "faL": Vector3(8, 0, 0), "haL": Vector3(0, 0, -68),
		"thR": Vector3(26 + fl * 2.0, 0, 14), "shR": Vector3(-66 - fl * 3.0, 0, 0), "ftR": Vector3(-46, 0, 0),
		"thL": Vector3(-4 - fl * 2.0, 0, -5), "shL": Vector3(-26 + fl * 3.0, 0, 0), "ftL": Vector3(-58, 0, 0),
	}


func _hover() -> Dictionary:
	var a := sin(t * 2.3)
	var b := sin(t * 3.1 + 0.7)
	return {
		"pel": Vector3(0, 0, b * 2.0),
		"tor": Vector3(6 + a * 2.0, 0, -b * 3.0), "hd": Vector3(4, b * 5.0, 0),
		# standing on nothing: one knee up and turned out, the other leg long with a pointed toe,
		# palms down and wide, correcting against the wobble
		"uaR": Vector3(-8 + a * 5.0, 0, 56 + b * 9.0), "faR": Vector3(16, 0, 0), "haR": Vector3(0, 0, 40 - b * 8.0),
		"uaL": Vector3(-8 - a * 5.0, 0, -56 + b * 9.0), "faL": Vector3(16, 0, 0), "haL": Vector3(0, 0, -40 - b * 8.0),
		"thR": Vector3(52 + a * 3.0, 0, 26), "shR": Vector3(-96, 0, 0), "ftR": Vector3(-26 + b * 6.0, 0, 0),
		"thL": Vector3(-4 - a * 3.0, 0, -5), "shL": Vector3(-8, 0, 0), "ftL": Vector3(-44 - b * 6.0, 0, 0),
	}


func _burn() -> Dictionary:
	return {
		"tor": Vector3(4, 0, 0), "hd": Vector3(55, 0, 0),
		"uaR": Vector3(-16, 0, 9), "faR": Vector3(2, 0, 0), "haR": Vector3(0, 0, 25),
		"uaL": Vector3(-16, 0, -9), "faL": Vector3(2, 0, 0), "haL": Vector3(0, 0, -25),
		"thR": Vector3(-4, 0, 1), "shR": Vector3(-3, 0, 0), "ftR": Vector3(-68, 0, 0),
		"thL": Vector3(-4, 0, -1), "shL": Vector3(-3, 0, 0), "ftL": Vector3(-68, 0, 0),
	}


func _slide() -> Dictionary:
	# a low showman's slide: lead leg long, trailing leg folded, one hand skimming the floor
	return {
		"tor": Vector3(-22, 16, 0), "hd": Vector3(-14, -12, 0),
		"uaR": Vector3(-55, 0, 28), "faR": Vector3(20, 0, 0), "haR": Vector3(0, 0, 40),
		"uaL": Vector3(35, 0, -75), "faL": Vector3(35, 0, 0),
		"thR": Vector3(78, 0, 6), "shR": Vector3(-6, 0, 0), "ftR": Vector3(-10, 0, 0),
		"thL": Vector3(28, 0, -14), "shL": Vector3(-118, 0, 0), "ftL": Vector3(-30, 0, 0),
	}


# ---- Phoenix (the ultimate): climb, hang at the top, head-first dive

func _rise(k: float) -> Dictionary:
	# launched out of a tight wrap, she opens like a curtain call on the way up
	var o := smoothstep(0.05, 0.75, k)
	var fl := sin(t * 9.0)
	var out := {}
	_add(out, {   # wrapped: arms crossed on the chest, chin down, knees together
		"tor": Vector3(-10, 0, 0), "hd": Vector3(-14, 0, 0),
		"uaR": Vector3(46, 0, -16), "faR": Vector3(118, 0, 0), "haR": Vector3(0, 0, 10),
		"uaL": Vector3(46, 0, 16), "faL": Vector3(118, 0, 0), "haL": Vector3(0, 0, -10),
		"thR": Vector3(34, 0, 2), "shR": Vector3(-62, 0, 0), "ftR": Vector3(-50, 0, 0),
		"thL": Vector3(22, 0, -2), "shL": Vector3(-44, 0, 0), "ftL": Vector3(-50, 0, 0),
	}, 1.0 - o)
	_add(out, {   # open: chest to the sky, arms thrown wide and high, one knee drawn up
		"tor": Vector3(20, 0, fl * 1.0), "hd": Vector3(26, 0, 0),
		"uaR": Vector3(-18, 0, 118 + fl * 2.0), "faR": Vector3(16, 0, 0), "haR": Vector3(0, 0, -24),
		"uaL": Vector3(-18, 0, -118 - fl * 2.0), "faL": Vector3(16, 0, 0), "haL": Vector3(0, 0, 24),
		"thR": Vector3(48, 0, 4), "shR": Vector3(-82, 0, 0), "ftR": Vector3(-58, 0, 0),
		"thL": Vector3(-12, 0, -3), "shL": Vector3(-10, 0, 0), "ftL": Vector3(-62, 0, 0),
	}, o)
	return out


func _hang(k: float) -> Dictionary:
	# the top of the arc: held wide for a beat, then she folds to go over the top
	var c := smoothstep(0.35, 1.0, k)
	var out := {}
	_add(out, {
		"tor": Vector3(24, 0, 0), "hd": Vector3(30, 0, 0),
		"uaR": Vector3(-24, 0, 104), "faR": Vector3(10, 0, 0), "haR": Vector3(0, 0, -30),
		"uaL": Vector3(-24, 0, -104), "faL": Vector3(10, 0, 0), "haL": Vector3(0, 0, 30),
		"thR": Vector3(20, 0, 5), "shR": Vector3(-40, 0, 0), "ftR": Vector3(-60, 0, 0),
		"thL": Vector3(-16, 0, -5), "shL": Vector3(-14, 0, 0), "ftL": Vector3(-60, 0, 0),
	}, 1.0 - c)
	_add(out, {
		"tor": Vector3(-26, 0, 0), "hd": Vector3(-22, 0, 0),
		"uaR": Vector3(30, 0, 40), "faR": Vector3(80, 0, 0), "haR": Vector3(0, 0, 0),
		"uaL": Vector3(30, 0, -40), "faL": Vector3(80, 0, 0), "haL": Vector3(0, 0, 0),
		"thR": Vector3(84, 0, 4), "shR": Vector3(-112, 0, 0), "ftR": Vector3(-40, 0, 0),
		"thL": Vector3(70, 0, -4), "shL": Vector3(-100, 0, 0), "ftL": Vector3(-40, 0, 0),
	}, c)
	return out


func _dive(k: float) -> Dictionary:
	# a falcon's stoop: head leading, arms swept back as the wing roots, legs one long line
	var fl := sin(t * 13.0)
	var sweep := lerpf(46.0, 24.0, k)
	return {
		"tor": Vector3(12, 0, 0), "hd": Vector3(50, 0, 0),
		"uaR": Vector3(-26 + fl, 0, sweep), "faR": Vector3(4, 0, 0), "haR": Vector3(0, 0, 30),
		"uaL": Vector3(-26 - fl, 0, -sweep), "faL": Vector3(4, 0, 0), "haL": Vector3(0, 0, -30),
		"thR": Vector3(-8 + fl * 1.5, 0, 2), "shR": Vector3(-6, 0, 0), "ftR": Vector3(-68, 0, 0),
		"thL": Vector3(-2 - fl * 1.5, 0, -2), "shL": Vector3(-14, 0, 0), "ftL": Vector3(-68, 0, 0),
	}


# ------------------------------------------------------------------ per-frame

func animate(delta: float, state: Dictionary) -> void:
	if not ok:
		return
	var dt := clampf(delta, 0.0001, 0.05)
	t += dt
	gun.step(dt, self, state.get("aim", -global_basis.z))
	var vel: Vector3 = state.get("velocity", Vector3.ZERO)
	var on_floor: bool = state.get("on_floor", true)
	var mode: String = state.get("mode", "")
	var since: float = state.get("since_cast", 99.0)
	var inv := global_basis.orthonormalized().inverse()
	var lv: Vector3 = inv * vel
	var hspeed := Vector2(vel.x, vel.z).length()

	# ---- Phoenix: this machine's own ultimate reports through the state; another player's
	# is read from the node their events create on the body (scripts/looks/ult_fire/remote.gd)
	var ult_phase := str(state.get("ult_phase", ""))
	if ult_phase != "":
		var d = state.get("ult_dir", Vector3.UP)
		if d is Vector3 and d.length() > 0.5:
			ult_dir = d.normalized()
		ult_k = float(state.get("ult_k", 0.0))
	elif player != null and is_instance_valid(player) and player.get("remote") == true:
		var rn = player.get_node_or_null(ULT_REMOTE_NODE)
		if rn != null and rn.get("phase") is String and rn.get("phase") != "":
			ult_phase = rn.get("phase")
			var d2 = rn.get("_dir")
			ult_dir = d2.normalized() if (d2 is Vector3 and d2.length() > 0.5 and ult_phase == "dive") else Vector3.UP
			var ph_t = rn.get("_phase_t")
			var pt := float(ph_t) if ph_t is float else 0.5
			ult_k = clampf(pt / (0.1 if ult_phase == "hang" else 0.45), 0.0, 1.0)

	# ---- which state are we in
	hover_hold = 0.45 if mode == "hover" else hover_hold - dt
	var cur := "idle"
	if ult_phase == "rise" or ult_phase == "hang" or ult_phase == "dive":
		cur = ult_phase
	elif mode == "burn":
		cur = "burn"
	elif mode == "jet":
		cur = "jet"
	elif mode == "hover" or (hover_hold > 0.0 and not on_floor):
		cur = "hover"
	elif not on_floor and float(state.get("air_time", 0.0)) > 0.06:
		cur = "air"
	elif state.get("sliding", false):
		cur = "slide"
	elif hspeed > 0.8:
		cur = "run"
	var blend := 0.07 if cur in ["jet", "burn", "air", "dive"] else 0.1
	var total := 0.0
	for s in STATES:
		weights[s] = lerpf(weights[s], 1.0 if s == cur else 0.0, _damp(dt, blend))
		total += weights[s]
	for s in STATES:
		weights[s] /= total

	# ---- run phase from distance travelled, so feet do not skate
	var k := clampf(hspeed / 11.0, 0.0, 1.0)
	var stride := lerpf(1.5, 4.2, k)
	if on_floor:
		phase = fmod(phase + hspeed * dt / stride * TAU, TAU)

	# ---- events: take-off, landing and blast
	if on_floor and not prev_on_floor:
		land_v += clampf(-prev_vel.y / 9.0, 0.6, 1.7) * 21.0
	elif prev_on_floor and not on_floor and vel.y > 2.0:
		land_v -= 7.0                      # push off: a stretch up through the toes
	if since < prev_since - 0.05 and since < 0.3:
		recoil_v += 34.0
		act_blast.pulse("blast", 0.05, 1.0, 0.16)
		var tgt: Vector3 = state.get("target", Vector3.ZERO)
		var dirw: Vector3 = state.get("aim", Vector3.FORWARD)
		if tgt != Vector3.ZERO and tgt.distance_to(global_position) < 30.0:
			dirw = (tgt - global_position).normalized()
		recoil_dir = inv * dirw
	prev_on_floor = on_floor
	prev_since = since
	var sp := _spring(land, land_v, 0.0, 1.7, 0.55, dt)
	land = sp[0]
	land_v = sp[1]
	sp = _spring(recoil, recoil_v, 0.0, 2.6, 0.62, dt)
	recoil = sp[0]
	recoil_v = sp[1]

	# idle flourish: every so often the left hand rolls a showy little flick
	var fl_goal := 1.0 if (fmod(t, 6.5) > 5.2 and cur == "idle") else 0.0
	flourish = lerpf(flourish, fl_goal, _damp(dt, 0.14))

	act.update(dt, BEAT_OF.get(cur, ""), cur == "idle")
	act_blast.update(dt, "")

	# ---- blend the pose tables
	var pose := {}
	_add(pose, _idle(), weights["idle"])
	_add(pose, _run(k), weights["run"])
	_add(pose, _air(vel.y), weights["air"])
	_add(pose, _jet(), weights["jet"])
	_add(pose, _hover(), weights["hover"])
	_add(pose, _burn(), weights["burn"])
	_add(pose, _slide(), weights["slide"])
	_add(pose, _rise(ult_k), weights["rise"])
	_add(pose, _hang(ult_k), weights["hang"])
	_add(pose, _dive(ult_k), weights["dive"])
	var curl := [0.0, 0.0]
	for s in STATES:
		curl[0] += CURL[s][0] * weights[s]
		curl[1] += CURL[s][1] * weights[s]
	curl[1] = lerpf(curl[1], 4.0, flourish)

	# idle: the weight moves from one leg to the other every few seconds
	act.weight_shift(pose, {"pel": "pel", "tor": "tor", "hd": "hd", "thR": "thR", "thL": "thL"}, 4.5 * weights["idle"])
	# the beat of the state she is in. What is added while it is on fades with the state's own
	# weight, so going from one move straight into another does not jump.
	var bt: Dictionary = BEATS.get(act.key, {})
	if not bt.is_empty():
		_lay(pose, bt["wind"], act.antic)
		_lay(pose, bt["after"], act.follow)
	for s in BEAT_OF:
		if weights[s] > 0.001:
			_lay(pose, BEATS[BEAT_OF[s]]["past"], weights[s] * (act.strike + maxf(act.strike - 1.0, 0.0) * 2.0))

	# landing: deep showman's crouch with the arms flared, then a rebound up onto the toes
	var cr := clampf(land, -0.35, 1.15)
	if absf(cr) > 0.001:
		_add(pose, {
			"tor": Vector3(-24, 0, 0), "hd": Vector3(20, 0, 0),
			"thR": Vector3(62, 0, 10), "shR": Vector3(-108, 0, 0), "ftR": Vector3(44, 0, 0),
			"thL": Vector3(50, 0, -12), "shL": Vector3(-96, 0, 0), "ftL": Vector3(44, 0, 0),
			"uaR": Vector3(-25, 0, 58), "faR": Vector3(-20, 0, 0), "haR": Vector3(0, 0, 30),
			"uaL": Vector3(-25, 0, -58), "faL": Vector3(-20, 0, 0), "haL": Vector3(0, 0, -30),
		}, cr)
		curl[0] = lerpf(curl[0], 8.0, clampf(cr, 0.0, 1.0))
		curl[1] = lerpf(curl[1], 8.0, clampf(cr, 0.0, 1.0))

	# blast: the right arm is flung at the target and the body is thrown the other way
	var rc := clampf(recoil, -0.3, 1.2)
	if absf(rc) > 0.001:
		var pitch := rad_to_deg(asin(clampf(recoil_dir.y, -1.0, 1.0)))
		var cur_ua: Vector3 = pose.get("uaR", Vector3.ZERO)
		var cur_fa: Vector3 = pose.get("faR", Vector3.ZERO)
		var cur_ha: Vector3 = pose.get("haR", Vector3.ZERO)
		var w := clampf(rc, 0.0, 1.0)
		pose["uaR"] = cur_ua.lerp(Vector3(90.0 + pitch, 0, 8), w)
		pose["faR"] = cur_fa.lerp(Vector3(6, 0, 0), w)
		pose["haR"] = cur_ha.lerp(Vector3(-70, 0, 0), w)
		curl[0] = lerpf(curl[0], -6.0, w)
		_add(pose, {"tor": Vector3(14, -22, 0), "hd": Vector3(-8, 14, 0), "uaL": Vector3(-30, 0, -40)}, rc)
	if act_blast.key != "":
		var bb: Dictionary = BEATS["blast"]
		_lay(pose, bb["wind"], act_blast.antic)
		_lay(pose, bb["past"], act_blast.strike)
		_lay(pose, bb["after"], act_blast.follow)

	# the head leads a turn, the chest follows it
	var lead: float = clampf(turn_rate * 7.0, -20.0, 20.0) * (1.0 - weights["idle"])
	pose["hd"] = (pose.get("hd", Vector3.ZERO) as Vector3) + Vector3(0, lead, 0)
	pose["tor"] = (pose.get("tor", Vector3.ZERO) as Vector3) + Vector3(0, lead * 0.35, 0)
	for key in JOINTS:
		q[joints[key]] = _q(pose.get(key, Vector3.ZERO))
	# the torso's bend is shared between the waist and the chest, so it curves
	var qt := _q(pose.get("tor", Vector3.ZERO))
	q[b_spine] = Quaternion.IDENTITY.slerp(qt, 0.45)
	q[b_chest] = q[b_spine].inverse() * qt
	var gw: float = gun.k * (1.0 - 0.85 * (weights["rise"] + weights["hang"] + weights["dive"]))
	# hands (face.gd writes the finger bones): fists when she runs, palms thrown open when they
	# are nozzles, the index lifted a little whenever a hand is showing off
	if face != null:
		var show: float = weights["idle"] * flourish + weights["air"] * 0.6
		face.hands([lerpf(curl[0] - 4.0, 34.0, gw), lerpf(curl[0] + 2.0, 82.0, gw), lerpf(curl[0] * 0.5, 40.0, gw)],
				gun.left_grip if gun.hands[0] > 0.5 else [curl[1] - 4.0 - 14.0 * show, curl[1] + 2.0 + 10.0 * show, curl[1] * 0.5])
	_solve()

	# ---- whole-body line: which way is "up" for the body
	var acc := (vel - prev_vel) / dt
	prev_vel = vel
	accel_s = accel_s.lerp(inv * acc, _damp(dt, 0.12))
	var aimw: Vector3 = state.get("aim", Vector3.FORWARD)
	var fly: Vector3 = vel + aimw * 9.0
	fly = (inv * fly).normalized() if fly.length() > 0.01 else Vector3.UP
	var ah := Vector3(accel_s.x, 0.0, accel_s.z)
	var lean := ah * 0.007
	if lean.length() > 0.28:
		lean = lean.normalized() * 0.28
	var up := Vector3.ZERO
	up += (Vector3.UP + lean * 0.6) * weights["idle"]
	up += (Vector3(0, 1, 0) + Vector3(lv.x, 0, lv.z) * 0.022 + lean) * weights["run"]
	up += (Vector3.UP + Vector3(lv.x, 0, lv.z) * 0.012) * weights["air"]
	up += fly.lerp(Vector3.UP, 0.12) * weights["jet"]
	up += (Vector3.UP + Vector3(lv.x, 0, lv.z) * 0.03 + lean * 0.8
			+ Vector3(sin(t * 1.9) * 0.05, 0, sin(t * 2.7 + 1.0) * 0.05)) * weights["hover"]
	up += fly * weights["burn"]
	up += Vector3(0, 0.84, 0.54) * weights["slide"]
	up += Vector3(0, 1.0, 0.1) * weights["rise"]
	# over the top: she tips forward out of the hang so the dive starts head first
	up += Vector3(0, 1.0, -0.9 * smoothstep(0.4, 1.0, ult_k)).normalized() * weights["hang"]
	var dive_up: Vector3 = inv * ult_dir
	if dive_up.y > -0.2 and Vector2(dive_up.x, dive_up.z).length() < 0.05:
		dive_up = Vector3(0, -1, -0.2).normalized()
	up += dive_up * weights["dive"]
	up -= Vector3(recoil_dir.x, recoil_dir.y * 0.3, recoil_dir.z) * rc * 0.45
	if up.length() < 0.05:
		up = Vector3.UP
	up = up.normalized()
	# Feet on the floor: she can lean into the jet, but not lie down in (or under) the ground.
	# Without this a jet or afterburner lit while standing tipped the figure prone through the floor.
	if on_floor:
		var flat := Vector3(up.x, 0.0, up.z)
		var lim := Vector3.UP
		if flat.length() > 0.001:
			lim = (Vector3.UP * cos(GROUND_LEAN) + flat.normalized() * sin(GROUND_LEAN))
		if up.dot(Vector3.UP) < cos(GROUND_LEAN):
			up = lim
	var goal: Quaternion
	if up.dot(Vector3.UP) < -0.985:
		goal = Quaternion(Vector3.RIGHT, -PI * 0.97)
	else:
		goal = Quaternion(Vector3.UP, up)
	var tilt_hl: float = lerpf(0.085, 0.05, weights["dive"])
	tilt = tilt.slerp(goal, _damp(dt, tilt_hl)).normalized()

	# bank into turns (roll about the body's long axis when flying, lean when upright)
	var heading := atan2(-vel.x, -vel.z)
	var rate := 0.0
	if hspeed > 2.0:
		rate = clampf(angle_difference(prev_heading, heading) / dt, -4.0, 4.0)
	prev_heading = heading
	turn_rate = lerpf(turn_rate, rate, _damp(dt, 0.15))
	var prone: float = weights["jet"] + weights["burn"] + weights["dive"]
	roll = -turn_rate * 0.22 * prone
	var side_lean := Quaternion(Vector3.BACK, turn_rate * 0.07 * (1.0 - prone) * clampf(hspeed / 10.0, 0.0, 1.0))
	rig.quaternion = side_lean * tilt * Quaternion(Vector3.UP, roll)
	if gw > 0.002:
		_aim_pose(gw)

	# ---- keep the lower foot on the floor (hip-shot idle, crouches, leaning runs)
	rig.position = Vector3.ZERO
	var to_char := rig.transform * skel_rel
	var low := 1e9
	for key in ["ftR", "ftL"]:
		var rel: Transform3D = to_char * V[joints[key]]
		for pt in [Vector3(0, -0.09, -0.21), Vector3(0, -0.09, 0.07), Vector3(0, -0.09, -0.05)]:
			low = minf(low, (rel * pt).y)
	# ... and nothing else below it either: the lowest of the other joints (each with the
	# radius of the body around it) lifts the figure at once, where the feet settle softly.
	var low_all := low
	for key in GROUND_R:
		var bone: int = joints.get(key, -1)
		if bone >= 0:
			low_all = minf(low_all, (to_char * V[bone].origin).y - float(GROUND_R[key]))
	for sd in 2:                    # fingertips (the hands are big)
		if b_fing[sd][1] >= 0:
			low_all = minf(low_all, (to_char * V[b_fing[sd][1]].origin).y - 0.14)
	for key in ["ftR", "ftL"]:      # toe tip and heel of the boot, for a pointed foot
		var rel2: Transform3D = to_char * V[joints[key]]
		for pt in [Vector3(0, -0.09, -0.3), Vector3(0.05, -0.09, -0.27), Vector3(-0.05, -0.09, -0.27), Vector3(0, -0.09, 0.11)]:
			low_all = minf(low_all, (rel2 * pt).y)
	ground_w = lerpf(ground_w, 1.0 if on_floor else 0.0, _damp(dt, 0.06))
	ground_fix = lerpf(ground_fix, FEET_Y - low, _damp(dt, 0.025))
	var hop: float = pose.get("_c", Vector3.ZERO).y * 0.05 * k
	rig.position.y = ground_fix * ground_w + hop * ground_w
	# nothing goes into the floor, standing on it or hovering a hand's width above it
	var gap := 0.0 if on_floor else Figure.floor_gap(player, FEET_Y)
	if gap < 1.4:
		rig.position.y = maxf(rig.position.y, FEET_Y - low_all - gap)
	# squash and stretch: the whole figure compresses into a landing and stretches off the floor
	var sq_goal: float = 1.0 - 0.09 * clampf(land, -0.5, 1.15) + 0.05 * clampf(vel.y / 14.0, -0.6, 1.0) * (1.0 - ground_w)
	squash = lerpf(squash, sq_goal, _damp(dt, 0.03))
	var sq := clampf(squash * act.stretch * lerpf(1.0, act_blast.stretch, 0.6), 0.84, 1.14)
	rig.scale = Vector3(1.0 / sqrt(sq), sq, 1.0 / sqrt(sq))
	rig.position.y += FEET_Y * (1.0 - sq) * ground_w

	_cloth(dt, vel, pose)
	_solve()
	_write()
	gun.hold(dt, self, skel, state)
	if face != null:
		# a performer: the afterburner and the Phoenix are her favourite parts
		face.update(dt, state, {"joy": clampf(weights["burn"] * 0.75 + weights["hover"] * 0.3 + flourish * 0.5, 0.0, 1.0),
				"effort": clampf(weights["jet"] * 0.5 + absf(rc), 0.0, 1.0),
				"ult": weights["rise"] + weights["hang"] + weights["dive"]})


## The pistol arm, the chest and the eyes onto the line of fire, by weight `w`, over the solved pose.
func _aim_pose(w: float) -> void:
	var d: Vector3 = (rig.global_basis.orthonormalized() * skel_rel.basis.orthonormalized()).inverse() * gun.dir
	q[b_chest] = q[b_chest] * Quaternion(Vector3.UP, gun.twist(d) * w)
	_solve()
	var ua: int = joints["uaR"]
	var hd: int = joints["hd"]
	var in_arm: Vector3 = V[par[ua]].basis.inverse() * d
	var in_neck: Vector3 = V[par[hd]].basis.inverse() * d
	q[ua] = q[ua].normalized().slerp(Aim.arm(in_arm, 0.12), w)
	q[joints["faR"]] = q[joints["faR"]].normalized().slerp(Quaternion(Vector3.RIGHT, 0.2 + 0.25 * gun.kick), w)
	q[joints["haR"]] = q[joints["haR"]].normalized().slerp(Quaternion.IDENTITY, w)
	q[hd] = q[hd].normalized().slerp(Aim.gaze(in_neck), w * 0.85)
	_solve()


func _cloth(dt: float, vel: Vector3, pose: Dictionary) -> void:
	var wind := -vel * 0.085
	var wl := wind.length()
	if wl > 5.0:
		wind *= 5.0 / wl
		wl = 5.0
	var wb := _world().basis.orthonormalized()
	var th_back := maxf(0.0, maxf(-(pose.get("thR", Vector3.ZERO) as Vector3).x, -(pose.get("thL", Vector3.ZERO) as Vector3).x))
	var arm_out := maxf(0.0, -(pose.get("uaL", Vector3.ZERO) as Vector3).z)
	for c in chains:
		var bones: PackedInt32Array = c["bones"]
		var pb: Basis = wb * V[c["parent"]].basis
		var sd: float = c["seed"]
		var flut := Vector3(sin(t * 6.1 + sd), sin(t * 4.3 + sd * 2.0) * 0.5, cos(t * 5.2 + sd * 1.3)) * (0.05 + 0.16 * wl)
		var d: Vector3 = pb.inverse() * (Vector3.DOWN + wind + flut)
		d = d.normalized()
		var o: Vector3 = c["out"]
		var ax: Vector3 = c["ax"]
		var tan := -ax
		var go := atan2(d.dot(o), -d.y)
		var gs := clampf(atan2(d.dot(tan), -d.y), -1.0, 1.0)
		var nm: String = c["name"]
		var mn := 0.0
		if nm == "tail_2" or nm == "tail_3":
			mn = deg_to_rad(th_back) * 0.85
		elif nm == "cape_1" or nm == "cape_2":
			mn = deg_to_rad(maxf(0.0, arm_out - 14.0)) * 0.9
		var free := go
		# wind from in front wraps cloth on the far side against the body: let it stream instead
		if go < mn:
			gs = clampf(gs * 1.2, -1.0, 1.0)
			go = mn + minf(wl * 0.12, 0.5)
		go = clampf(go, mn, 2.7)
		free = clampf(free, -0.35, 2.7)
		var f: float = c["f"]
		var co: PackedFloat32Array = c["o"]
		var cov: PackedFloat32Array = c["ov"]
		var cs: PackedFloat32Array = c["s"]
		var csv: PackedFloat32Array = c["sv"]
		# first link: hangs from the body and may not pass through it
		var sp := _spring(co[0], cov[0], go, f, 0.45, dt)
		co[0] = maxf(sp[0], mn - 0.05)
		cov[0] = sp[1]
		sp = _spring(cs[0], csv[0], gs, f, 0.45, dt)
		cs[0] = sp[0]
		csv[0] = sp[1]
		q[bones[0]] = Quaternion(ax, co[0]) * Quaternion(o, cs[0])
		# later links trail the ones above, softer each time, and curl a little further
		var sum_o := co[0]
		var sum_s := cs[0]
		var n := bones.size()
		for i in range(1, n):
			var fi := f * (0.86 - 0.14 * i)
			var curl_i := 0.25 / float(n - 1)
			# a wave runs down the cloth like a flame licking: bigger toward the tip and in wind
			var wave := (0.06 + 0.12 * minf(wl, 1.6)) * i
			var g_o: float = (free - sum_o) + maxf(free, 0.0) * curl_i + sin(t * 8.0 + sd - i * 1.3) * wave
			var g_s: float = (gs - sum_s) * 1.1 + cos(t * 6.4 + sd - i * 1.3) * wave * 0.7
			sp = _spring(co[i], cov[i], g_o, fi, 0.38, dt)
			co[i] = clampf(sp[0], -1.2, 1.6)
			cov[i] = sp[1]
			sp = _spring(cs[i], csv[i], g_s, fi, 0.38, dt)
			cs[i] = clampf(sp[0], -1.0, 1.0)
			csv[i] = sp[1]
			q[bones[i]] = Quaternion(ax, co[i]) * Quaternion(o, cs[i])
			sum_o += co[i]
			sum_s += cs[i]
		c["o"] = co
		c["ov"] = cov
		c["s"] = cs
		c["sv"] = csv

	# plume: a crown of fire standing up off the skull; wind and gravity bend it, each link later
	if not plume.is_empty():
		var rest := plume_rest.normalized()
		var hb: Basis = wb * V[joints["hd"]].basis
		var pull: Vector3 = hb.inverse() * (wind * 0.9 + Vector3.DOWN * 0.3
				+ Vector3(sin(t * 5.0), cos(t * 6.3), 0) * (0.06 + 0.12 * wl))
		var d2 := (rest + pull * 0.6).normalized()
		var arc := Quaternion(rest, d2) if rest.dot(d2) > -0.99 else Quaternion(Vector3.RIGHT, PI * 0.95)
		var rv := Vector3.ZERO
		if arc.get_angle() > 0.0001:
			rv = arc.get_axis() * minf(arc.get_angle(), 1.0)      # (further and it lies down on the collar)
		var share := 1.15 / float(plume.size())
		for i in plume.size():
			var e: Dictionary = plume[i]
			var goal: Vector3 = rv * share
			if i > 0:
				goal += rv * share - plume[i - 1]["r"]
			var r: Vector3 = e["r"]
			var v: Vector3 = e["v"]
			for ax_i in 3:
				var s2 := _spring(r[ax_i], v[ax_i], goal[ax_i], 3.0 - i * 0.55, 0.4, dt)
				r[ax_i] = s2[0]
				v[ax_i] = s2[1]
			if r.length() > 1.6:
				r = r.normalized() * 1.6
			e["r"] = r
			e["v"] = v
			q[e["b"]] = Quaternion(r.normalized(), r.length()) if r.length() > 0.0001 else Quaternion.IDENTITY

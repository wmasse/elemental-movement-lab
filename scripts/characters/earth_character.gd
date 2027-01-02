extends Node3D
## EARTH hero: Odo Karst, "the Keystone".
## A mason-monk who spent thirty years re-laying the same canyon wall each time the cliff shook
## it down; when the cliff finally took the monastery, he took the cliff with him.
## Patient, dry, unhurried. Never wastes a step, and never takes one back.
##
## The model is assets/characters/earth/earth.glb (built by tools/earth_character_build.py with
## tools/hero_lib.py): named parts (torso, head, arms, legs, cloth, prop), each with its own ink
## hull, all skinned to one skeleton. Materials are set up by Figure.dress. Nothing is baked. Every frame this script blends a few
## hand-written poses (stand / run, air, slide, slam dive, Stone Tide surf) by smoothed weights,
## layers landing, cast and look overlays on top, solves the legs with two-bone IK to foot
## targets, swings the cloth chains (robe skirt, tabards, sash and scarf tails) as damped
## springs that the knees push out of the way, and writes the result to the Skeleton3D.
## Skeleton space: x = his right, y up, -z = his front, feet on y = 0. All bones share one
## rest orientation, so a joint is posed with a plain rotation in its parent's frame.

const Style = preload("res://scripts/style/style.gd")
# Rendering pass options, see scripts/characters/figure.gd.
const FIGURE := {"shade": 1.4, "sat": 1.3, "val": 0.95}
const Figure = preload("res://scripts/characters/figure.gd")
const Face = preload("res://scripts/characters/face.gd")
const Act = preload("res://scripts/characters/act.gd")
const Aim = preload("res://scripts/characters/aim.gd")
# The carved mask moves (scripts/characters/face.gd). A patient man: small, slow, heavy-browed.
const FACE := {"eye_tilt": 7.0, "brow_tilt": 12.0, "brow_raise": 0.011, "eye_look": Vector2(0.008, 0.003),
	"mouth_open": Vector2(1.0, 3.2), "eye_wide": 0.9, "eye_min": 0.16,
	"expr": {"effort": {"mouth": 0.55, "open": 0.7, "raise": -1.0}, "joy": {"mouth": 0.5, "open": 1.5, "raise": 0.8},
		"ult": {"mouth": 1.0, "open": 1.7, "raise": -0.8}, "focus": {"open": 0.85}}}
# Every colour and shading choice of the figure lives here. SHADE is found by a piece of the
# material's name in the model (Figure.dress); ACCENT is the lit teal of the stone inlays.
const ACCENT := Color(0.35, 0.95, 0.86)
const SHADE_BASE := {"ao": 1.0, "cam_rim": 0.22, "cam_rim_color": Color(1.0, 0.86, 0.62)}
# One row per substance, so stone, cloth, leather, metal and skin differ by more than colour:
# stone = hard two-tone, speckled, a pale chipped line on every hewn edge; cloth = wide soft bands
# and painted folds, no highlight; leather = a broad dull sheen; metal = a dark reflection and a
# small hard glint; skin = a warm band where the light turns; teal = lit from inside.
const SHADE := {
	"teal_hot": {"glow": 0.95, "ao": 0.0},
	"teal": {"glow": 0.25},
	"stone": {"grain": 1.0, "edge_light": 0.5, "edge_color": Color(1.0, 0.96, 0.86), "soft": 0.018, "bands": 2,
		"variation": 1.3},
	"stone_light": {"grain": 0.85, "edge_light": 0.55, "edge_color": Color(1.0, 0.98, 0.92), "soft": 0.018, "bands": 2,
		"variation": 1.3, "glow": 0.06},
	"robe": {"soft": 0.09, "paint_depth": 1.0, "variation": 0.8},
	"cowl": {"soft": 0.09, "paint_depth": 1.0, "variation": 0.8},
	"sash": {"soft": 0.08, "paint_depth": 1.0, "variation": 0.8},
	"trousers": {"soft": 0.09, "paint_depth": 1.0, "variation": 0.7},
	"wrap": {"soft": 0.07, "paint_depth": 1.0, "variation": 0.9},
	"under": {"soft": 0.09, "paint_depth": 1.0, "glow": 0.06},
	"robe_trim": {"soft": 0.06, "gloss": 0.14, "gloss_size": 0.1, "gloss_color": Color(1.0, 0.97, 0.8)},
	"rope": {"soft": 0.05, "variation": 1.1},
	"leather": {"sheen": 0.22, "gloss": 0.16, "gloss_size": 0.2, "gloss_color": Color(1.0, 0.9, 0.78), "soft": 0.04,
		"variation": 0.9},
	"metal": {"bands": 2, "soft": 0.012, "metal": 0.9, "gloss": 0.6, "gloss_size": 0.08, "edge_light": 0.5},
	"skin": {"terminator": 0.35, "soft": 0.06},
}
# ---- acting (scripts/characters/act.gd). A cast is a pulse, the dive and the surf are held keys.
# Every table: a_ = the wind-up (a COUNTER pose: sink and coil away from the move), s_ = the move
# itself (the beat overshoots it, holds, lets go), f_ = what keeps going after release.
# Angles in radians in the rig's own pose keys; feet and pelvis in metres.
const ACT_TIMES := {"cast": {"antic": 0.12, "hold": 0.40}, "slam": {"antic": 0.09}, "ult_tide": {"antic": 0.2}}
# Pillar: a stomp, then both arms heave the rock up out of the ground, back arched, arms in a V
# clear of the shoulders (that V is what the player camera sees from behind).
const CAST_RAISE := {
	"a_pel": Vector3(0.0, -0.19, 0.05), "a_prot": Vector3(-0.10, 0.0, 0.0), "a_tor": Vector3(-0.62, 0.0, 0.0),
	"a_head": Vector3(0.30, 0.0, 0.0), "a_fR": Vector3(0.05, 0.30, -0.04), "a_fL": Vector3(-0.03, 0.0, 0.0),
	"a_uaR": Vector3(-0.60, 0.0, 0.85), "a_uaL": Vector3(-0.60, 0.0, -0.85), "a_elR": 1.25, "a_elL": 1.25,
	"s_pel": Vector3(0.0, -0.09, -0.03), "s_prot": Vector3(0.12, 0.0, 0.0), "s_tor": Vector3(0.40, 0.0, 0.0),
	"s_head": Vector3(0.12, 0.0, 0.0), "s_fR": Vector3(0.15, 0.0, -0.10), "s_fL": Vector3(-0.11, 0.0, 0.07),
	"s_uaR": Vector3(2.50, 0.0, 0.66), "s_uaL": Vector3(2.42, 0.0, -0.72), "s_elR": 0.30, "s_elL": 0.38,
	"f_pel": Vector3(0.0, -0.07, 0.0), "f_tor": Vector3(-0.26, 0.0, 0.0), "f_ua": Vector3(-0.30, 0.0, 0.10), "f_el": 0.30,
	"yaw": 0.40, "twist": 0.0,
}
# Ramp: he rips it up and throws it forward: coiled low to the right, then the whole shoulder
# line turns and tilts, the right fist goes high, the left arm is flung wide as the counterweight,
# the left foot lunges.
const CAST_HURL := {
	"a_pel": Vector3(0.03, -0.18, 0.07), "a_prot": Vector3(-0.08, -0.20, 0.0), "a_tor": Vector3(-0.45, -0.60, -0.22),
	"a_head": Vector3(0.25, 0.45, 0.0), "a_fR": Vector3(0.06, 0.0, 0.10), "a_fL": Vector3(-0.02, 0.12, -0.05),
	"a_uaR": Vector3(-0.75, 0.0, 0.60), "a_uaL": Vector3(0.55, 0.0, 0.40), "a_elR": 1.05, "a_elL": 1.30,
	"s_pel": Vector3(-0.02, -0.15, -0.10), "s_prot": Vector3(0.0, 0.12, 0.0), "s_tor": Vector3(0.16, 0.34, 0.18),
	"s_head": Vector3(0.10, -0.30, -0.12), "s_fR": Vector3(0.12, 0.0, 0.16), "s_fL": Vector3(-0.09, 0.0, -0.27),
	"s_uaR": Vector3(2.40, 0.0, 0.50), "s_uaL": Vector3(-0.40, 0.0, -1.32), "s_elR": 0.25, "s_elL": 0.30,
	"f_pel": Vector3(0.0, -0.06, 0.0), "f_tor": Vector3(-0.22, 0.12, 0.0), "f_ua": Vector3(-0.32, 0.0, 0.08), "f_el": 0.30,
	"yaw": 0.40, "twist": 0.0,
}
# Stone Tide: down on the ground with both fists, then up onto the wave with the arms thrown wide
# (the s_ part is only the overshoot here: the surf stance itself is _pose_surf).
const ULT_RISE := {
	"a_pel": Vector3(0.0, -0.30, 0.06), "a_prot": Vector3(-0.12, 0.0, 0.0), "a_tor": Vector3(-0.72, 0.0, 0.0),
	"a_head": Vector3(0.40, 0.0, 0.0), "a_fR": Vector3(0.10, 0.0, 0.0), "a_fL": Vector3(-0.10, 0.0, 0.0),
	"a_uaR": Vector3(0.80, 0.0, 0.32), "a_uaL": Vector3(0.80, 0.0, -0.32), "a_elR": 0.15, "a_elL": 0.15,
	"s_pel": Vector3(0.0, 0.10, 0.0), "s_prot": Vector3(0.10, 0.0, 0.0), "s_tor": Vector3(0.30, 0.0, 0.0),
	"s_head": Vector3(0.10, 0.0, 0.0), "s_fR": Vector3.ZERO, "s_fL": Vector3.ZERO,
	"s_uaR": Vector3(2.2, 0.0, 1.0), "s_uaL": Vector3(2.2, 0.0, -1.0), "s_elR": 0.2, "s_elL": 0.2,
	"f_pel": Vector3(0.0, -0.08, 0.0), "f_tor": Vector3(-0.25, 0.0, 0.0), "f_ua": Vector3(-0.25, 0.0, 0.10), "f_el": 0.25,
	"yaw": 0.0, "twist": 0.0,
}
# floor guard: points of the boots and fists that must not pass below the ground (bone space)
const FOOT_PTS := [Vector3(0, -0.08, -0.31), Vector3(0.07, -0.08, -0.26), Vector3(-0.07, -0.08, -0.26), Vector3(0, -0.08, 0.13)]
const GLB := "res://assets/characters/earth/earth.glb"
const ANKLE := 0.08          # ankle height above the sole
const SIDES := ["R", "L"]
const BODY := ["pelvis", "spine", "chest", "head", "maul", "pauldron_R", "pauldron_L", "upperarm_R", "upperarm_L",
	"forearm_R", "forearm_L", "hand_R", "hand_L", "thigh_R", "thigh_L", "shin_R", "shin_L", "foot_R", "foot_L"]
const LINK_SHARE := [0.50, 0.32, 0.30]   # how a chain's swing is spread over its links
const LINK_STIFF := [1.0, 0.62, 0.40]    # lower links are looser: they lag and whip

var player
var pivot: Node3D            # rotates the whole body around the capsule centre (slam dive, surf bank)
var rig: Node3D              # model root, feet at y = 0
var skel: Skeleton3D
var ok := false

# ---- skeleton
var bi := {}                          # bone name -> index
var par := PackedInt32Array()
var rest_basis: Array[Basis] = []     # global rest orientation
var off := PackedVector3Array()       # rest joint position relative to the parent joint
var M: Array[Basis] = []              # this frame: joint rotation in skeleton space
var J := PackedVector3Array()         # this frame: joint position in skeleton space
var G: Array[Transform3D] = []        # this frame: bone global pose

# ---- animation state
var t := 0.0
var phase := 0.0             # run cycle, 0..1 (right foot strikes at 0, left at 0.5)
var amp := 0.0               # how much "run" there is, 0 = standing
var earthy := 0.0            # 1 while charging over built earth
var w_air := 0.0
var w_slide := 0.0
var w_slam := 0.0
var w_surf := 0.0
var surf_lean := 0.0
var surf_speed := 0.0
var surf_brake := 0.0
var last_heading := 0.0
var air_k := 0.5             # 1 rising, 0 falling
var land := 0.0              # landing crouch, driven as a spring
var land_vel := 0.0
var slam_land := 0.0         # extra "fist into the ground" after a slam
var was_floor := true
var was_slam := false
var last_vy := 0.0
var look_yaw := 0.0
var look_pitch := 0.0
var cast_yaw := 0.0
var cloth := []              # spring chains
var bounce := 0.0            # pauldron / maul bounce spring
var bounce_vel := 0.0
var leg_pts := PackedVector3Array()   # knees and raised feet in pelvis space: the cloth keeps clear of them
var l1 := 0.39
var l2 := 0.39
var grounded := true          # feet on the ground this frame (not the surf wave, not the air)
var face: Face
var squash := 1.0
var w_cast := 0.0
var act := Act.new()
var gun := Aim.new()           # the pistol mode's aiming pose
var prev_cast := 99.0
var cast_on := false
var cast_kind := 0            # 0 = raise (pillar), 1 = hurl (ramp)
var lag_x := 0.0              # where the maul and pauldrons think the chest is (they arrive late)
var lag_xv := 0.0
var lag_z := 0.0
var lag_zv := 0.0
var lag_dx := 0.0             # this frame: how far behind they are (pitch, roll)
var lag_dz := 0.0


static func load_glb(path: String) -> Node3D:
	return Figure.load_glb(path)


func setup(p) -> void:
	player = p
	pivot = Node3D.new()
	add_child(pivot)
	var scene := load_glb(GLB)
	if scene == null:
		push_warning("earth character: could not load " + GLB)
		return
	rig = scene
	rig.position = Vector3(0, -0.9, 0)
	pivot.add_child(rig)
	for a in rig.find_children("*", "AnimationPlayer", true, false):
		a.queue_free()
	Figure.dress(rig, SHADE, SHADE_BASE)
	Figure.apply(rig, FIGURE)
	for mi in rig.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).extra_cull_margin = 3.0   # the pose leaves the rest-pose bounds
	var found := rig.find_children("*", "Skeleton3D", true, false)
	if found.is_empty():
		push_warning("earth character: no skeleton in " + GLB)
		return
	skel = found[0]
	var n := skel.get_bone_count()
	par.resize(n)
	rest_basis.resize(n)
	off.resize(n)
	M.resize(n)
	J.resize(n)
	G.resize(n)
	for i in n:
		bi[skel.get_bone_name(i)] = i
		par[i] = skel.get_bone_parent(i)
		var r := skel.get_bone_global_rest(i)
		rest_basis[i] = r.basis.orthonormalized()
		off[i] = r.origin if par[i] < 0 else r.origin - skel.get_bone_global_rest(par[i]).origin
		M[i] = Basis.IDENTITY
		J[i] = r.origin
		G[i] = r
	for need in BODY:
		if not bi.has(need):
			push_warning("earth character: missing bone " + need)
			return
	l1 = off[bi["shin_R"]].length()
	l2 = off[bi["foot_R"]].length()
	# prefix, stiffness, damping, drag gain, clearance the legs need, follows the chest lean
	for k in 8:
		_cloth("c_sk%d" % k, 95.0, 6.0, 0.028, 0.135)
	_cloth("c_tabf", 60.0, 3.6, 0.040, 0.165)
	_cloth("c_tabb", 60.0, 3.6, 0.040, 0.165)
	_cloth("c_sash", 42.0, 2.6, 0.055, 0.185)
	_cloth("c_scarf", 46.0, 2.8, 0.050, -1.0)
	face = Face.new(skel, FACE)
	act.times = ACT_TIMES
	ok = true
	animate(0.0, {})


func _cloth(prefix: String, k: float, d: float, drag: float, clear: float) -> void:
	var bones := PackedInt32Array()
	while bi.has("%s_%d" % [prefix, bones.size()]):
		bones.append(bi["%s_%d" % [prefix, bones.size()]])
	if bones.is_empty():
		return
	var root := skel.get_bone_global_rest(par[bones[0]]).origin
	var p0 := skel.get_bone_global_rest(bones[0]).origin
	var p1 := skel.get_bone_global_rest(bones[bones.size() - 1]).origin
	var o := Vector2(p1.x - p0.x, p1.z - p0.z)
	if o.length() < 0.005:
		o = Vector2(p0.x - root.x, p0.z - root.z)
	o = o.normalized()
	var a: Array[Vector2] = []
	var v: Array[Vector2] = []
	for i in bones.size():
		a.append(Vector2.ZERO)
		v.append(Vector2.ZERO)
	cloth.append({"bones": bones, "k": k, "d": d, "drag": drag, "clear": clear, "a": a, "v": v,
		"dir": o,                                    # outward, in the skeleton's xz plane
		"out": Vector2(-o.y, o.x),                   # the (pitch, roll) that swings the chain outward
		"r0": Vector2(p0.x - root.x, p0.z - root.z).length(),
		"y0": p0.y - root.y,
		"flare": atan2(Vector2(p1.x - p0.x, p1.z - p0.z).length(), maxf(p0.y - p1.y, 0.01)),
		"seed": atan2(o.y, o.x) + float(cloth.size()) * (0.0 if prefix.begins_with("c_sk") else 1.7)})


func hand_position() -> Vector3:
	if gun.holding() and ok:
		return gun.palm(1)
	if ok:
		var h: int = bi["hand_R"]
		return skel.global_transform * (J[h] + M[h] * Vector3(0, -0.13, 0))
	return global_position + Vector3.UP * 0.4


## The pistol mode: a shot of this player went to `point`; hold the aiming pose for `seconds`.
func aim_at(point: Vector3, seconds := 0.7) -> void:
	gun.at(point, seconds)


# ============================================================================ poses
# A pose is a Dictionary of floats / Vector3s. Feet are sole positions in rig space
# (x right, y up from the ground, z back; the character faces -z).

static func _blend(acc: Dictionary, pose: Dictionary, w: float) -> void:
	if w <= 0.0001:
		return
	for k in pose:
		if acc.has(k):
			acc[k] += pose[k] * w
		else:
			acc[k] = pose[k] * w


static func _ease(x: float) -> float:
	x = clampf(x, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)


static func _bell(x: float, c: float, w: float) -> float:
	var d := (x - c) / w
	return exp(-d * d)


func _pose_loco() -> Dictionary:
	var a := amp
	var an := clampf(a, 0.0, 1.0)
	var c := cos(TAU * phase)
	var p := {}
	var stance := lerpf(0.5, 0.38, an)
	var reach_f := 0.36 * a
	var reach_b := 0.42 * a
	var lift := 0.24 * a
	var width := lerpf(0.185, 0.12, an)
	for i in 2:
		var s := 1.0 if i == 0 else -1.0
		var tag: String = SIDES[i]
		var ph := fposmod(phase + (0.0 if i == 0 else 0.5), 1.0)
		var z: float
		var y := 0.0
		var pitch: float
		if ph < stance:
			var k := ph / stance
			z = lerpf(-reach_f, reach_b, k)
			pitch = lerpf(0.30, -0.55, _ease(k * 1.15)) * an
			y = maxf(0.0, -pitch) * 0.10
		else:
			var k := (ph - stance) / (1.0 - stance)
			z = lerpf(reach_b, -reach_f, _ease(k))
			y = lift * pow(sin(PI * k), 0.8) + 0.10 * a * sin(PI * clampf(k * 1.7, 0.0, 1.0))
			pitch = lerpf(-0.95, 0.30, _ease(k)) * an
		# standing: feet planted wide, right foot a touch back, toes out
		var idle_z := 0.045 * s - 0.01
		# the leg that carries nothing rests a little forward and turned out
		var free := maxf(0.0, -s * act.shift) * (1.0 - an)
		p["foot_" + tag] = Vector3(s * (width + 0.02 * free), y, z + (idle_z - 0.05 * free) * (1.0 - an))
		p["fpitch_" + tag] = pitch
		p["fyaw_" + tag] = -s * (lerpf(0.26, 0.05, an) + 0.16 * free)
	var breath := sin(t * 1.5)
	var bob := -0.035 - 0.02 * an - 0.055 * a * cos(2.0 * TAU * (phase - 0.085))
	var lean := 0.03 + 0.20 * an + 0.10 * maxf(a - 1.0, 0.0) + 0.16 * earthy * an
	# standing: the weight sits on one leg and moves over every few seconds (act.shift, + = his right).
	# The carrying hip goes out and up, the shoulder line tilts against it, the head stays level;
	# the big pauldron side hangs a little lower and forward, so he is never symmetric.
	var st := 1.0 - an
	var shift := act.shift * st
	p["pelvis_pos"] = Vector3(0.042 * shift, bob - 0.012 * absf(shift) + 0.004 * breath * st, 0.02 * an)
	p["pelvis_rot"] = Vector3(-lean, 0.16 * a * c + 0.05 * shift, -0.07 * a * cos(TAU * (phase - 0.09)) + 0.055 * shift)
	p["torso_rot"] = Vector3(-0.06 * an - 0.10 * earthy * an + 0.022 * breath * st + 0.03 * a * cos(2.0 * TAU * (phase - 0.14)),
			-0.36 * a * c * (1.0 - 0.5 * earthy) + (0.07 - 0.09 * shift) * st, 0.05 * a * cos(TAU * (phase - 0.09)) - (0.035 + 0.085 * shift) * st)
	p["head_rot"] = Vector3(lean * 0.75 + 0.05 * a * cos(2.0 * TAU * (phase - 0.2)) - 0.01 * breath, 0.20 * a * c - 0.05 * st,
			0.045 * shift + 0.02 * st)
	# arms: opposite the legs, fists up, heavy; left a little lazier so the two sides differ
	var swing_r := -c
	var swing_l := cos(TAU * (phase + 0.03))
	var run_r := Vector3(0.15 + 0.80 * a * swing_r, 0.0, 0.26)
	var run_l := Vector3(0.15 + 0.68 * a * swing_l, 0.0, -0.26)
	var el_r := 1.25 + 0.45 * swing_r
	var el_l := 1.20 + 0.40 * swing_l
	# charging over built earth: shoulders down, fists trailing behind like a bull
	var ch := earthy * an
	run_r = run_r.lerp(Vector3(-0.75 + 0.12 * swing_r, 0.0, 0.42), ch)
	run_l = run_l.lerp(Vector3(-0.75 + 0.12 * swing_l, 0.0, -0.42), ch)
	el_r = lerpf(el_r, 0.55, ch)
	el_l = lerpf(el_l, 0.55, ch)
	var idle_r := Vector3(0.06 + 0.012 * breath, 0.0, 0.25 + 0.012 * breath)
	var idle_l := Vector3(0.04 + 0.012 * breath, 0.0, -0.25 - 0.012 * breath)
	p["ua_R"] = idle_r.lerp(run_r, an)
	p["ua_L"] = idle_l.lerp(run_l, an)
	p["el_R"] = lerpf(0.38, el_r, an)
	p["el_L"] = lerpf(0.34, el_l, an)
	# wrists trail the swing a touch, so the big fists have weight
	p["hand_R"] = Vector3(-0.22 * an * swing_r, 0.0, 0.0)
	p["hand_L"] = Vector3(-0.22 * an * swing_l, 0.0, 0.0)
	p["breath"] = breath * (1.0 - an)
	return p


func _pose_air() -> Dictionary:
	var k := air_k
	var p := {}
	var sway := sin(t * 5.0) * 0.03
	# rising: one knee driven up; falling: legs wide and braced for the ground
	p["foot_R"] = Vector3(0.14, 0.44, -0.26).lerp(Vector3(0.27, 0.24, -0.22 + sway), 1.0 - k)
	p["foot_L"] = Vector3(-0.13, 0.10, 0.32).lerp(Vector3(-0.27, 0.15, 0.06 - sway), 1.0 - k)
	p["fpitch_R"] = lerpf(-0.5, 0.15, 1.0 - k)
	p["fpitch_L"] = lerpf(-0.9, 0.05, 1.0 - k)
	p["fyaw_R"] = -0.15
	p["fyaw_L"] = 0.15
	p["pelvis_pos"] = Vector3(0.0, lerpf(0.0, 0.04, k), 0.0)
	p["pelvis_rot"] = Vector3(lerpf(0.10, -0.14, k), 0.0, 0.0)
	p["torso_rot"] = Vector3(lerpf(0.10, -0.10, k), 0.0, 0.0)
	p["head_rot"] = Vector3(lerpf(-0.30, 0.10, k), 0.0, 0.0)
	p["ua_R"] = Vector3(0.25, 0.0, 1.20).lerp(Vector3(1.0, 0.0, 0.45), k)
	p["ua_L"] = Vector3(0.25, 0.0, -1.20).lerp(Vector3(0.5, 0.0, -0.55), k)
	p["el_R"] = lerpf(0.55, 1.2, k)
	p["el_L"] = lerpf(0.55, 0.9, k)
	p["hand_R"] = Vector3.ZERO
	p["hand_L"] = Vector3.ZERO
	return p


func _pose_slide() -> Dictionary:
	var p := {}
	var w := sin(t * 9.0) * 0.012
	p["foot_R"] = Vector3(0.11, 0.07, -0.66)
	p["foot_L"] = Vector3(-0.20, 0.02, -0.16)
	p["fpitch_R"] = 0.55
	p["fpitch_L"] = 0.0
	p["fyaw_R"] = -0.1
	p["fyaw_L"] = 0.35
	p["pelvis_pos"] = Vector3(0.0, -0.50 + w, 0.16)
	p["pelvis_rot"] = Vector3(0.62, 0.0, 0.10)
	p["torso_rot"] = Vector3(-0.42, 0.20, -0.06)
	p["head_rot"] = Vector3(-0.22, -0.15, 0.0)
	p["ua_R"] = Vector3(-0.95, 0.0, 0.55)
	p["ua_L"] = Vector3(1.05, 0.0, -0.35)
	p["el_R"] = 0.25
	p["el_L"] = 0.85
	p["hand_R"] = Vector3.ZERO
	p["hand_L"] = Vector3.ZERO
	return p


func _pose_slam() -> Dictionary:
	var p := {}
	var sh := sin(t * 38.0) * 0.012
	p["root_x"] = -2.25
	p["foot_R"] = Vector3(0.22, 0.50, -0.20)
	p["foot_L"] = Vector3(-0.24, 0.34, 0.10)
	p["fpitch_R"] = -0.9
	p["fpitch_L"] = -0.9
	p["fyaw_R"] = -0.1
	p["fyaw_L"] = 0.1
	p["pelvis_pos"] = Vector3(0.0, 0.0, 0.0)
	p["pelvis_rot"] = Vector3(0.0, -0.25, 0.0)
	p["torso_rot"] = Vector3(-0.10 + sh, -0.40, 0.0)
	p["head_rot"] = Vector3(0.55, 0.45, 0.0)
	p["ua_R"] = Vector3(2.85, 0.0, 0.10)       # right fist leads, straight down the dive
	p["ua_L"] = Vector3(2.45, 0.0, -0.30)      # the left right behind it: a two-fisted hammer blow
	p["el_R"] = 0.12
	p["el_L"] = 0.55
	p["hand_R"] = Vector3.ZERO
	p["hand_L"] = Vector3.ZERO
	return p


## Stone Tide: riding the rock wave side-on like a surfer, lead (left) foot forward, knees deep,
## arms wide for balance. `surf_lean` banks into turns, `surf_brake` sits back on the rear foot.
func _pose_surf() -> Dictionary:
	var p := {}
	var ln := surf_lean
	var br := surf_brake
	var sp := clampf(surf_speed, 0.0, 1.5)
	var wob := sin(t * 3.1) * 0.5 + sin(t * 5.3 + 1.0) * 0.5     # never quite still on moving rock
	var chop := sin(t * 11.0) * 0.012 * sp
	p["root_x"] = -0.05 * sp + 0.20 * br
	p["root_z"] = -0.24 * ln
	p["foot_L"] = Vector3(-0.09, 0.0, -0.37 - 0.03 * br)
	p["foot_R"] = Vector3(0.11, 0.0, 0.40)
	p["fpitch_L"] = 0.10 * br
	p["fpitch_R"] = 0.0
	p["fyaw_L"] = -0.62
	p["fyaw_R"] = -1.05
	p["pelvis_pos"] = Vector3(0.02 * ln, -0.25 - 0.05 * sp - 0.05 * br + chop + 0.012 * wob, 0.03 + 0.10 * br)
	p["pelvis_rot"] = Vector3(-0.10 - 0.10 * ln, -0.72, 0.05 - 0.08 * br)
	p["torso_rot"] = Vector3(-0.14 - 0.16 * ln + 0.03 * wob, -0.16 + 0.05 * wob, 0.10 + 0.06 * sp - 0.22 * br)
	p["head_rot"] = Vector3(0.10, 0.74, -0.06 - 0.05 * sp + 0.10 * br)
	# lead arm reaches down the line, rear arm out and up as the counterweight
	p["ua_L"] = Vector3(0.12 + 0.05 * wob, 0.0, -1.05 - 0.18 * ln - 0.25 * br)
	p["ua_R"] = Vector3(-0.28 - 0.05 * wob, 0.0, 1.42 - 0.22 * ln + 0.30 * br)     # rear arm high: the counterweight
	p["el_L"] = 0.34 + 0.25 * br
	p["el_R"] = 0.72 - 0.2 * br
	p["hand_R"] = Vector3(0.0, 0.0, -0.2)
	p["hand_L"] = Vector3(0.0, 0.0, 0.25)
	return p


# ============================================================================ per frame
func animate(delta: float, state: Dictionary) -> void:
	if not ok:
		return
	var dt := clampf(delta, 0.0, 0.05)
	t += dt
	gun.step(dt, self, state.get("aim", -global_basis.z))
	var vel: Vector3 = state.get("velocity", Vector3.ZERO)
	var on_floor: bool = state.get("on_floor", true)
	var sliding: bool = state.get("sliding", false)
	var mode: String = state.get("mode", "")
	var surface: String = state.get("surface", "ground")
	var since_cast: float = state.get("since_cast", 99.0)
	var aim: Vector3 = state.get("aim", -global_basis.z)
	var hspeed := Vector2(vel.x, vel.z).length()
	var slam := mode == "slam"
	# Stone Tide. The local player reports the ride itself; a remote copy only has the mode.
	var surf: bool = state.get("ult_surf", mode == "tide")
	var heading := atan2(-vel.x, -vel.z) if hspeed > 1.0 else last_heading
	var turn := wrapf(heading - last_heading, -PI, PI) / maxf(dt, 0.001)
	last_heading = heading
	var lean_t: float = state.get("ult_lean", clampf(-turn * 0.7, -1.0, 1.0))
	surf_lean = _approach(surf_lean, lean_t if surf else 0.0, 7.0, dt)
	surf_speed = _approach(surf_speed, float(state.get("ult_speed", hspeed / 32.0)), 6.0, dt)
	surf_brake = _approach(surf_brake, 1.0 if (surf and state.get("ult_brake", false)) else 0.0, 7.0, dt)
	if surf:
		on_floor = true          # he stands on the wave even where the capsule is off the ground

	# ---- landing
	if on_floor and not was_floor:
		var hit := clampf(-last_vy / 22.0, 0.25, 1.3)
		if was_slam:
			hit = 1.1
			slam_land = 1.4          # above 1 = the held beat before he starts to get up
			bounce_vel -= 4.0
		land_vel += hit * 16.0
		bounce_vel -= hit * 3.0
	was_floor = on_floor
	was_slam = slam or (was_slam and not on_floor)
	last_vy = vel.y
	# critically damped-ish spring back to standing
	land_vel += (-land * 120.0 - land_vel * 15.0) * dt
	land = clampf(land + land_vel * dt, -0.2, 1.6)
	slam_land = maxf(0.0, slam_land - dt * 2.6)

	# ---- acting beats
	if since_cast < prev_cast - 0.001 and since_cast < 0.3 and not surf and not slam:
		cast_kind = _cast_kind(state)
		var tp: Vector3 = state.get("target", global_position - global_basis.z * 5.0)
		var td := tp - global_position
		var f0 := -global_basis.z
		cast_yaw = clampf(wrapf(atan2(-td.x, -td.z) - atan2(-f0.x, -f0.z), -PI, PI), -1.2, 1.2)
		cast_on = true
		act.update(0.0, "")      # let go of the last cast, so this one starts its own beat
	prev_cast = since_cast
	# (a cast is held as a key for its wind-up + hold rather than sent as act.pulse(): a pulse
	# loses its key during the wind-up)
	if since_cast > 0.52 or surf or slam:
		cast_on = false
	act.update(dt, "slam" if slam else ("ult_tide" if surf else ("cast" if cast_on else "")),
			on_floor and hspeed < 0.4 and not surf and not slam)
	var ak := act.key
	# ---- weights
	var airborne := not on_floor and float(state.get("air_time", 0.0)) > 0.04
	w_slam = _approach(w_slam, 1.0 if slam else 0.0, 22.0 if slam else 16.0, dt)
	w_surf = _approach(w_surf, 1.0 if surf else 0.0, 9.0, dt)
	w_slide = _approach(w_slide, 1.0 if (sliding and on_floor and not surf) else 0.0, 12.0, dt)
	w_air = _approach(w_air, 1.0 if airborne else 0.0, 20.0, dt)
	air_k = _approach(air_k, clampf(vel.y / 8.0 * 0.5 + 0.5, 0.0, 1.0), 14.0, dt)
	earthy = _approach(earthy, 1.0 if (surface == "earth" and on_floor) else 0.0, 6.0, dt)
	var amp_target := clampf(hspeed / 8.5, 0.0, 1.0) + clampf((hspeed - 8.5) / 30.0, 0.0, 0.3)
	if not on_floor:
		amp_target = minf(amp_target, 0.6)
	amp = _approach(amp, amp_target, 9.0, dt)

	# ---- gait clock: honest foot speed when slow, a heavy capped cadence when fast
	var stride := maxf(0.78 * maxf(amp, 0.15), 0.05)
	var cadence := minf(lerpf(0.5, 0.38, clampf(amp, 0.0, 1.0)) * hspeed / stride, 1.15 + 0.135 * hspeed)
	cadence = minf(cadence, 3.5)
	if hspeed < 0.3:
		# settle onto a planted pose instead of freezing mid-stride
		var settle := roundf(phase * 2.0) / 2.0
		phase = lerpf(phase, settle, minf(1.0, 6.0 * dt))
	else:
		var before := fposmod(phase * 2.0, 1.0)
		phase = fposmod(phase + cadence * dt, 1.0)
		if fposmod(phase * 2.0, 1.0) < before and on_floor and w_slide < 0.5 and w_surf < 0.5:
			bounce_vel -= 1.6 * amp       # footfall: armour jolts

	# ---- blend base poses
	# the dive waits for its wind-up (he rears back with both fists up first)
	var ws := w_slam * (clampf(act.strike, 0.0, 1.0) if (ak == "slam" and slam) else 1.0)
	var wu := w_surf * (1.0 - ws)
	var wl := w_slide * (1.0 - ws) * (1.0 - wu)
	var wa := w_air * (1.0 - ws) * (1.0 - wu) * (1.0 - wl)
	var wg := maxf(0.0, 1.0 - ws - wu - wl - wa)
	var P := {}
	_blend(P, _pose_loco(), wg)
	_blend(P, _pose_air(), wa)
	_blend(P, _pose_slide(), wl)
	_blend(P, _pose_slam(), ws)
	_blend(P, _pose_surf(), wu)

	# ---- overlays
	var fwd := -global_basis.z
	var aim_flat := Vector2(aim.x, aim.z)
	var want_yaw := 0.0
	if aim_flat.length() > 0.01:
		want_yaw = clampf(wrapf(atan2(-aim.x, -aim.z) - atan2(-fwd.x, -fwd.z), -PI, PI), -1.15, 1.15)
	look_yaw = _approach(look_yaw, want_yaw * (1.0 - ws), 8.0, dt)
	look_pitch = _approach(look_pitch, clampf(aim.y, -0.6, 0.6) * 0.5 * (1.0 - ws), 8.0, dt)
	P["head_rot"] = P["head_rot"] + Vector3(look_pitch, look_yaw * 0.6, 0.0)
	P["torso_rot"] = P["torso_rot"] + Vector3(0.0, look_yaw * 0.22, 0.0)

	# landing crouch
	if absf(land) > 0.001:
		P["pelvis_pos"] += Vector3(0.0, -0.30 * land, 0.03 * land)
		P["torso_rot"] += Vector3(-0.36 * land, 0.0, 0.0)
		P["head_rot"] += Vector3(0.30 * land, 0.0, 0.0)
		P["ua_R"] += Vector3(0.10, 0.0, 0.38) * land
		P["ua_L"] += Vector3(0.10, 0.0, -0.38) * land
		P["el_R"] += 0.25 * land
		P["el_L"] += 0.25 * land
	if slam_land > 0.001:
		# both fists driven into the ground from a wide, deep squat; held a beat, then he gets up
		var k := _ease(minf(slam_land, 1.0))
		P["foot_R"] = P["foot_R"].lerp(Vector3(0.30, 0.0, -0.10), k)
		P["foot_L"] = P["foot_L"].lerp(Vector3(-0.29, 0.0, 0.08), k)
		P["fpitch_R"] = lerpf(P["fpitch_R"], 0.0, k)
		P["fpitch_L"] = lerpf(P["fpitch_L"], 0.0, k)
		P["pelvis_pos"] += Vector3(0.0, -0.22, 0.05) * k
		P["pelvis_rot"] += Vector3(-0.15, 0.0, 0.0) * k
		P["torso_rot"] += Vector3(-0.50, -0.12, 0.0) * k
		P["head_rot"] += Vector3(0.35, 0.0, 0.0) * k
		P["ua_R"] = P["ua_R"].lerp(Vector3(0.95, 0.0, 0.42), k)
		P["ua_L"] = P["ua_L"].lerp(Vector3(0.80, 0.0, -0.48), k)
		P["el_R"] = lerpf(P["el_R"], 0.12, k)
		P["el_L"] = lerpf(P["el_L"], 0.22, k)

	# ---- abilities: wind-up, strike past the pose, a held beat, a heavy settle (tables at the top)
	var gk := (1.0 - wa) * (1.0 - ws) * (1.0 - wl)
	var stomp := 0.0
	if ak == "cast":
		var D: Dictionary = CAST_HURL if cast_kind == 1 else CAST_RAISE
		var g := gk * (1.0 - wu)
		_act_pose(P, D, act.antic, act.strike, act.follow, g, g * (1.0 - clampf(amp, 0.0, 1.0)))
		var s1 := clampf(act.strike, 0.0, 1.0)
		P["pelvis_rot"] += Vector3(0.0, cast_yaw * 0.30 * s1, 0.0)
		P["torso_rot"] += Vector3(0.0, cast_yaw * 0.45 * s1, 0.0)
		P["head_rot"] += Vector3(0.0, cast_yaw * 0.2 * s1, 0.0)
		# the stomp lands as the strike starts: the whole body drops for a beat
		stomp = _bell(act.age, 0.155, 0.045) * g
		P["pelvis_pos"] += Vector3(0.0, -0.13 * stomp, 0.0)
		if act.age >= 0.13 and act.age - dt * Act.debug_speed < 0.13:
			bounce_vel -= 4.0
	elif ak == "slam":
		# in the air: rear back, knees up, both fists behind the head
		var an2 := act.antic
		P["root_x"] = P.get("root_x", 0.0) + 0.45 * an2
		P["ua_R"] = P["ua_R"].lerp(Vector3(3.0, 0.0, 0.55), an2)
		P["ua_L"] = P["ua_L"].lerp(Vector3(3.0, 0.0, -0.55), an2)
		P["el_R"] = lerpf(P["el_R"], 1.7, an2)
		P["el_L"] = lerpf(P["el_L"], 1.7, an2)
		P["foot_R"] += Vector3(0.05, 0.16, -0.10) * an2
		P["foot_L"] += Vector3(-0.05, 0.16, -0.10) * an2
		P["torso_rot"] += Vector3(0.35, 0.0, 0.0) * an2
	elif ak == "ult_tide":
		# only the overshoot of the rise: the stance is the surf pose
		var pop := clampf((act.strike - 1.0) * 4.0, 0.0, 1.0) * (1.0 if surf else 0.0)
		_act_pose(P, ULT_RISE, act.antic, pop, act.follow, gk, gk * (1.0 - wu))

	grounded = on_floor and not surf
	_apply(P, dt, vel)
	gun.hold(dt, self, skel, state)

	# squash and stretch: a heavy man compresses into a landing and a stomp
	var sq_goal := 1.0 - 0.07 * clampf(land, -0.3, 1.4) + 0.035 * clampf(vel.y / 12.0, -0.6, 1.0) * wa \
			- 0.07 * stomp - 0.05 * _ease(minf(slam_land, 1.0))
	squash = _approach(squash, sq_goal, 26.0, dt)
	var sq := clampf(squash * act.stretch, 0.82, 1.14)
	rig.scale = Vector3(1.0 / sqrt(sq), sq, 1.0 / sqrt(sq))

	# hands and face (scripts/characters/face.gd)
	if face != null:
		var casting := since_cast < 0.75
		w_cast = _approach(w_cast, 1.0 if casting else 0.0, 14.0, dt)
		var fist := clampf(amp * 0.9 + ws + wl * 0.5, 0.0, 1.0) * (1.0 - w_cast)
		var open := clampf(wa * 0.7 + wu, 0.0, 1.0) * (1.0 - w_cast)
		var mix := {"fist": fist + 0.001, "splay": open, "claw": w_cast * 1.2,
				"grip": maxf(0.0, 1.0 - fist - open - w_cast)}
		face.hands([34.0, 82.0, 40.0] if gun.k > 0.4 else mix, gun.left_grip if gun.hands[0] > 0.5 else mix)
		face.update(dt, state, {"effort": clampf(ws + w_cast * (1.0 - clampf(since_cast / 0.75, 0.0, 1.0)) + slam_land
				+ (act.antic if ak != "" else 0.0), 0.0, 1.0),
				"ult": wu})


static func _approach(a: float, b: float, rate: float, dt: float) -> float:
	return lerpf(a, b, 1.0 - exp(-rate * dt))


## Which build the cast that just started was: 0 = pillar (raise), 1 = ramp (hurl). The kit only
## reports "a cast" (since_cast, target), so: state["cast"] when some kit sets it, else the newest
## earth piece in the world, else a ramp when the target is far ahead.
func _cast_kind(state: Dictionary) -> int:
	var named := str(state.get("cast", ""))
	if named != "":
		return 1 if named == "ramp" else 0
	if player != null and is_instance_valid(player):
		var root = player.get("structures_root")
		if root != null and is_instance_valid(root):
			var n: int = root.get_child_count()
			for i in range(n - 1, maxi(n - 4, -1), -1):
				var kind = root.get_child(i).get("kind")
				if kind == "ramp":
					return 1
				if kind == "pillar":
					return 0
	var tp: Vector3 = state.get("target", global_position)
	return 1 if Vector2(tp.x - global_position.x, tp.z - global_position.z).length() > 4.0 else 0


## Lay one acting table over the pose: `an` wind-up, `s` strike (may pass 1: the overshoot),
## `f` follow-through; `g` scales what needs the ground under him, `fk` the foot moves.
func _act_pose(P: Dictionary, D: Dictionary, an: float, s: float, f: float, g: float, fk: float) -> void:
	var s1 := clampf(s, 0.0, 1.1)
	var a1 := clampf(an, 0.0, 1.0)
	P["pelvis_pos"] += (D["a_pel"] * an + D["s_pel"] * s + D["f_pel"] * f) * g
	P["pelvis_rot"] += D["a_prot"] * an + D["s_prot"] * s
	P["torso_rot"] += D["a_tor"] * an + D["s_tor"] * s + D["f_tor"] * f
	P["head_rot"] += D["a_head"] * an + D["s_head"] * s
	P["foot_R"] += (D["a_fR"] * an + D["s_fR"] * s1) * fk
	P["foot_L"] += (D["a_fL"] * an + D["s_fL"] * s1) * fk
	P["fpitch_R"] += 0.35 * an * fk * signf(D["a_fR"].y)
	P["fpitch_L"] += 0.35 * an * fk * signf(D["a_fL"].y)
	var fu: Vector3 = D["f_ua"]
	var ur: Vector3 = P["ua_R"].lerp(D["a_uaR"], a1)
	P["ua_R"] = ur + (D["s_uaR"] - ur) * s + fu * f
	var ul: Vector3 = P["ua_L"].lerp(D["a_uaL"], a1)
	P["ua_L"] = ul + (D["s_uaL"] - ul) * s + Vector3(fu.x, 0.0, -fu.z) * f
	var er: float = lerpf(P["el_R"], D["a_elR"], a1)
	P["el_R"] = er + (float(D["s_elR"]) - er) * s1 + float(D["f_el"]) * f
	var el: float = lerpf(P["el_L"], D["a_elL"], a1)
	P["el_L"] = el + (float(D["s_elL"]) - el) * s1 + float(D["f_el"]) * f


## Pose one bone: `r` is its rotation in the parent joint's frame, `extra` shifts the joint.
## Parents must be set before children.
func _bone(b: int, r: Basis, extra := Vector3.ZERO) -> void:
	var q := par[b]
	if q < 0:
		M[b] = r
		J[b] = off[b] + extra
		G[b] = Transform3D(r * rest_basis[b], J[b])
		skel.set_bone_pose_position(b, J[b])
		skel.set_bone_pose_rotation(b, G[b].basis.get_rotation_quaternion())
		return
	M[b] = M[q] * r
	J[b] = J[q] + M[q] * (off[b] + extra)
	G[b] = Transform3D(M[b] * rest_basis[b], J[b])
	var loc := G[q].affine_inverse() * G[b]
	skel.set_bone_pose_position(b, loc.origin)
	skel.set_bone_pose_rotation(b, loc.basis.get_rotation_quaternion())


static func _toward(r: Basis, to: Quaternion, w: float) -> Basis:
	return Basis(r.get_rotation_quaternion().slerp(to, clampf(w, 0.0, 1.0)))


func _apply(P: Dictionary, dt: float, vel: Vector3) -> void:
	pivot.rotation = Vector3(P.get("root_x", 0.0), 0.0, P.get("root_z", 0.0))

	var bp := Basis.from_euler(P["pelvis_rot"])
	_bone(bi["pelvis"], bp, P["pelvis_pos"])
	# the trunk bends over two joints (waist, then ribs) so the robe twists instead of hinging
	var tr: Vector3 = P["torso_rot"]
	_bone(bi["spine"], Basis.from_euler(tr * 0.45))
	# pistol mode: the chest turns onto the line of fire, then the eyes and the right arm (below)
	var aimed: float = gun.k * (1.0 - 0.8 * w_slam)
	var aim_d := Vector3.FORWARD
	var chest_r := Basis.from_euler(tr * 0.55)
	if aimed > 0.002:
		aim_d = skel.global_basis.orthonormalized().inverse() * gun.dir
		chest_r = chest_r * Basis(Vector3.UP, gun.twist(bp.inverse() * aim_d) * aimed)
	_bone(bi["chest"], chest_r)
	var head_r := Basis.from_euler(P["head_rot"])
	if aimed > 0.002:
		head_r = _toward(head_r, Aim.gaze(M[par[bi["head"]]].inverse() * aim_d), aimed * 0.85)
	_bone(bi["head"], head_r)

	# ---- armour bounce (pauldrons, maul)
	bounce_vel += (-bounce * 260.0 - bounce_vel * 14.0) * dt
	bounce = clampf(bounce + bounce_vel * dt, -0.4, 0.4)
	var breath: float = P.get("breath", 0.0)
	# the maul and the plates are heavy: they learn late where the chest went, and swing past
	var tilt_x: float = P["pelvis_rot"].x + tr.x + P.get("root_x", 0.0) * 0.3
	var tilt_z: float = P["pelvis_rot"].z + tr.z + tr.y * 0.5
	lag_xv += ((tilt_x - lag_x) * 150.0 - lag_xv * 11.0) * dt
	lag_x += lag_xv * dt
	lag_zv += ((tilt_z - lag_z) * 150.0 - lag_zv * 11.0) * dt
	lag_z += lag_zv * dt
	lag_dx = clampf(lag_x - tilt_x, -0.12, 0.5)
	lag_dz = clampf(lag_z - tilt_z, -0.3, 0.3)

	# ---- arms
	for tag in SIDES:
		var s := 1.0 if tag == "R" else -1.0
		var ua: Vector3 = P["ua_" + tag]
		# the plate rides the shoulder: follows the arm part of the way, and jolts on footfalls
		var lift := clampf(absf(ua.x), 0.0, 2.6) * 0.20 + clampf(absf(ua.z), 0.0, 1.5) * 0.28
		var pr := Vector3(ua.x * 0.14 + lag_dx * 0.35, 0.0, s * (lift * 0.55 + bounce * 0.5) + lag_dz * 0.3)
		var po := Vector3(-s * lift * 0.035, lift * 0.045 + bounce * 0.02 + 0.006 * breath, 0.0)
		_bone(bi["pauldron_" + tag], Basis.from_euler(pr), po)
		var b_ua: int = bi["upperarm_" + tag]
		var ua_r := Basis.from_euler(ua)
		var fa_r := Basis.from_euler(Vector3(maxf(P["el_" + tag], 0.0), 0.0, 0.0))
		var ha_r := Basis.from_euler(P["hand_" + tag])
		if tag == "R" and aimed > 0.002:
			ua_r = _toward(ua_r, Aim.arm(M[par[b_ua]].inverse() * aim_d, 0.12), aimed)
			fa_r = _toward(fa_r, Quaternion(Vector3.RIGHT, 0.2 + 0.18 * gun.kick), aimed)
			ha_r = _toward(ha_r, Quaternion.IDENTITY, aimed)
		_bone(b_ua, ua_r, Vector3(0.0, 0.004 * breath, 0.0))
		_bone(bi["forearm_" + tag], fa_r)
		_bone(bi["hand_" + tag], ha_r)
	_bone(bi["maul"], Basis.from_euler(Vector3(bounce * 0.25 + lag_dx * 0.7, 0.0, bounce * 0.5 + lag_dz * 0.55)))

	# ---- legs: two-bone IK from the hip to each foot target
	leg_pts.clear()
	var pelvis_pos: Vector3 = J[bi["pelvis"]]
	for tag in SIDES:
		var b_th: int = bi["thigh_" + tag]
		var b_sh: int = bi["shin_" + tag]
		var b_ft: int = bi["foot_" + tag]
		var hip_local: Vector3 = off[b_th]
		var hip: Vector3 = pelvis_pos + bp * hip_local
		var sole: Vector3 = P["foot_" + tag]
		var ankle := Vector3(sole.x, maxf(sole.y, 0.0) + ANKLE, sole.z)
		var v: Vector3 = bp.inverse() * (ankle - hip)
		var d := clampf(v.length(), 0.12, l1 + l2 - 0.002)
		var dir := v.normalized()
		var knee_in := acos(clampf((l1 * l1 + l2 * l2 - d * d) / (2.0 * l1 * l2), -1.0, 1.0))
		var alpha := acos(clampf((l1 * l1 + d * d - l2 * l2) / (2.0 * l1 * d), -1.0, 1.0))
		var theta := asin(clampf(-dir.z, -1.0, 1.0))
		var phi := atan2(dir.x, -dir.y)
		var bt := Basis(Vector3.BACK, phi) * Basis(Vector3.RIGHT, theta + alpha)
		var bs := Basis(Vector3.RIGHT, -(PI - knee_in))
		_bone(b_th, bt)
		_bone(b_sh, bs)
		var want := Basis.from_euler(Vector3(P["fpitch_" + tag], P["fyaw_" + tag], 0.0))
		_bone(b_ft, M[b_sh].inverse() * want)
		# what the cloth has to clear, in pelvis space
		var knee: Vector3 = hip_local + bt * off[b_sh]
		var foot: Vector3 = knee + bt * bs * off[b_ft]
		leg_pts.append(knee)
		leg_pts.append(hip_local.lerp(knee, 0.55))
		if foot.y > -0.62:
			leg_pts.append(foot)

	# ---- floor guard: no boot toe, heel or fist below the ground while he stands on it
	var lift := 0.0
	if grounded:
		var low := 0.0
		var pb := pivot.basis
		for tag in SIDES:
			var b_f: int = bi["foot_" + tag]
			for pt in FOOT_PTS:
				low = minf(low, (pb * (J[b_f] + M[b_f] * pt + Vector3(0, -0.9, 0))).y + 0.9)
			var b_h: int = bi["hand_" + tag]
			low = minf(low, (pb * (J[b_h] + M[b_h] * Vector3(0, -0.16, 0) + Vector3(0, -0.9, 0))).y + 0.9 - 0.1)
		lift = -low
	rig.position.y = -0.9 + lift

	_cloth_step(dt, vel, P)


func _cloth_step(dt: float, vel: Vector3, P: Dictionary) -> void:
	# velocity in the body's own frame, so cloth trails behind whatever way the body is moving / tumbling
	var lv: Vector3 = skel.global_basis.orthonormalized().inverse() * vel
	var lean: float = P["pelvis_rot"].x
	var chest_lean: float = lean + float(P["torso_rot"].x)
	var steps := 2 if dt > 0.012 else 1
	var h := dt / float(steps)
	var flare := clampf(-lv.y * 0.055, -0.15, 1.0)
	for c in cloth:
		var out: Vector2 = c["out"]
		var drag: float = c["drag"]
		# drag saturates, so a 30 m/s surf streams the cloth back without folding it flat
		var dz := drag * lv.z
		var dx := -drag * lv.x
		var target := Vector2(dz / (1.0 + 0.9 * absf(dz)), dx / (1.0 + 1.1 * absf(dx)))
		target += out * flare
		var from_chest: bool = c["clear"] < 0.0
		target.x -= (chest_lean if from_chest else lean) * 0.85       # hang plumb while the body leans
		target.x += 0.05 * amp * sin(2.0 * TAU * phase + c["seed"])
		target.y += 0.03 * amp * sin(TAU * phase + c["seed"])
		# how far this chain must swing out to clear the legs
		var need := 0.0
		if not from_chest:
			var dir: Vector2 = c["dir"]
			for q in leg_pts:
				var o := q.x * dir.x + q.z * dir.y + float(c["clear"])
				var down := maxf(float(c["y0"]) - q.y, 0.08)
				need = maxf(need, atan2(o - float(c["r0"]), down) - float(c["flare"]))
			need = minf(need, 1.6)
		var a: Array[Vector2] = c["a"]
		var v: Array[Vector2] = c["v"]
		var bones: PackedInt32Array = c["bones"]
		for i in bones.size():
			var li := mini(i, 2)
			var tg: Vector2 = target * LINK_SHARE[li]
			if i > 0 and need > 0.0:
				tg -= out * need * 0.2           # past the knee the cloth drapes back down
			var ai := a[i]
			var vi := v[i]
			var k: float = float(c["k"]) * LINK_STIFF[li]
			for s in steps:
				vi += (tg - ai) * k * h
				vi *= exp(-float(c["d"]) * h)
				ai += vi * h
			if i == 0 and need > 0.0:
				var sw := ai.dot(out)
				if sw < need:                    # cloth cannot pass through a knee
					ai += out * (need - sw)
					vi -= out * minf(vi.dot(out), 0.0)
			ai.x = clampf(ai.x, -1.7, 1.7)
			ai.y = clampf(ai.y, -1.3, 1.3)
			a[i] = ai
			v[i] = vi
			_bone(bones[i], Basis.from_euler(Vector3(ai.x, 0.0, ai.y)))

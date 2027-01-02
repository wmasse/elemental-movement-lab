extends Node3D
## ICE hero: Ilse Varn, "the Needle".
## A disgraced champion speed-skater from a frozen canal city who was struck from the record
## for racing on ice nobody else could see; now she duels on roads she freezes herself.
## Personality: precise, economical, never wastes a motion. One hand stays folded behind her
## back like a fencer's; the frosted hand does all the work.
##
## The model (assets/characters/ice/ice.glb, built by tools/ice_character_build.py with
## tools/hero_lib.py) is named parts (torso, back, head, arms, legs, prop, cloth), each with its
## own ink hull, all skinned to one skeleton (the earlier stack of rigid parts is kept next to it as
## ice_rigid_backup.glb). Nothing is baked. Every frame this script
##   1. blends hand-written poses (idle, run, air, skate, slide, plus the lunge, hockey stop,
##      cast flick and Whiteout tuck layered on top) by smoothed weights. A pose is a set of
##      IK targets and joint angles, not bone rotations, so blends stay natural;
##   2. solves legs and arms with two-bone IK and the trunk with forward kinematics, in rig
##      space (origin on the ground between the feet, -Z forward, +X right);
##   3. drives each coat tail, a chain of four bones, with damped springs so the cloth
##      streams, lags and settles behind the motion and never cuts through the thighs;
##   4. writes the result to the Skeleton3D.

const Style = preload("res://scripts/style/style.gd")
# Rendering pass options, see scripts/characters/figure.gd.
# (pass 3: the suit colours themselves are mid values now, so "lift" only has to keep the leather
# from going black)
const FIGURE := {"shade": 1.05, "lift": 0.24, "rim": 0.55, "rim_color": Color(0.5, 0.86, 1.0)}
const Figure = preload("res://scripts/characters/figure.gd")
const Face = preload("res://scripts/characters/face.gd")
const Act = preload("res://scripts/characters/act.gd")
const Aim = preload("res://scripts/characters/aim.gd")
# Her face is a visor: the two lit slits are the eyes (scripts/characters/face.gd). Cool and
# exact: they narrow to lines at speed and flare in the Whiteout.
const FACE := {"eye_tilt": 5.0, "eye_look": Vector2(0.007, 0.002), "eye_wide": 0.45, "eye_min": 0.14,
	"expr": {"focus": {"open": 0.55, "tilt": 0.7}, "effort": {"open": 0.5, "tilt": 1.0}, "joy": {"open": 1.6},
		"ult": {"open": 1.8, "tilt": 0.6}}}
const GLB := "res://assets/characters/ice/ice.glb"
# Every colour and shading choice of the figure lives here. SHADE is found by a piece of the
# material's name in the model (Figure.dress): the ice parts take a cold rim, the mint glows.
const SHADE_BASE := {"ao": 1.0, "cam_rim": 0.3, "cam_rim_color": Color(0.55, 0.88, 1.0)}
# Five substances, each shaded its own way: cut ice (deep middle, pale rim, hard glint, lit edges),
# polished plate (two hard tones, bright edge), coat cloth (soft, painted folds), the tight race
# suit, leather (broad soft sheen), and the lacquered mask.
const SHADE := {
	"mint_hot": {"glow": 0.95, "ao": 0.0},
	"mint": {"glow": 0.4, "ao": 0.4},
	"visor": {"shade": 0.0},
	"_ice": {"ice": 0.9, "gloss": 0.8, "gloss_size": 0.05, "edge_light": 0.6, "rim": 0.35, "glow": 0.12, "bands": 2, "soft": 0.015},
	"cyan_ice": {"ice": 0.9, "gloss": 0.8, "gloss_size": 0.05, "edge_light": 0.6, "rim": 0.35, "glow": 0.08, "bands": 2, "soft": 0.015},
	"violet_lt": {"ice": 0.8, "gloss": 0.7, "gloss_size": 0.05, "edge_light": 0.55, "rim": 0.35, "bands": 2, "soft": 0.015},
	"ice_mask": {"sheen": 0.2, "gloss": 0.35, "gloss_size": 0.1, "soft": 0.05, "edge_light": 0.3},
	"cyan": {"rim": 0.3, "gloss": 0.3, "gloss_size": 0.08},
	"violet": {"soft": 0.08},
	"snow": {"bands": 2, "soft": 0.1, "glow": 0.1},
	"navy": {"soft": 0.085, "paint_depth": 1.0},
	"navy_coat": {"soft": 0.085, "paint_depth": 0.85, "glow": 0.03},
	"navy_deep": {"soft": 0.05, "sheen": 0.1},
	"navy_deep_leather": {"sheen": 0.18, "gloss": 0.15, "gloss_size": 0.2, "variation": 0.9},
	"navy_lite": {"bands": 2, "soft": 0.012, "metal": 0.9, "gloss": 0.6, "gloss_size": 0.08, "edge_light": 0.5,
		"gloss_color": Color(0.8, 0.92, 1.0)},
}

# rest skeleton, in rig space (origin on the ground between the feet, -Z forward, +X right)
const PELVIS := Vector3(0, 1.0, 0)
const SHOULDER_OFF := Vector3(0.2, 0.365, 0)   # waist joint -> right shoulder (rest pose)
const CHEST_OFF := Vector3(0, 0.21, 0)         # waist joint -> chest joint
const THIGH := 0.43
const SHIN := 0.41
const UPPER := 0.27
const FORE := 0.25
const ANKLE := 0.135                           # ankle height when the blade is flat on the ground
const FLOOR_PTS := [Vector3(0, -0.058, -0.27), Vector3(0, -0.058, 0.13), Vector3(0, -0.058, -0.19)]   # blade, in its bone
const TAILS := ["FR", "FL", "BR", "BL"]
const TAIL_LINKS := 4
const BODY := ["pelvis", "spine", "chest", "head", "arm_u_R", "arm_l_R", "hand_R", "arm_u_L", "arm_l_L", "hand_L",
	"leg_u_R", "leg_l_R", "foot_R", "blade_R", "leg_u_L", "leg_l_L", "foot_L", "blade_L"]
const TAIL_N := {
	"FR": Vector3(0.3, 0, -0.95), "FL": Vector3(-0.3, 0, -0.95),
	"BR": Vector3(0.5, 0, 0.87), "BL": Vector3(-0.5, 0, 0.87),
}

# No static template node: a Node held in a static is never freed and crashed the exported
# build on exit (heap corruption). The glb is small, so it is simply loaded per instance.

var player
var rig: Node3D
var skel: Skeleton3D
var ok := false

# skeleton, all in rig space
var bi := {}                            # bone name -> index
var order := PackedInt32Array()         # bone indices, parents first
var bparent := PackedInt32Array()
var brest: Array[Basis] = []            # rest orientation of the bone
var boff: Array[Vector3] = []           # joint position relative to the parent's joint, at rest
var L: Array[Basis] = []                # this frame: rotation relative to the parent (model axes)
var N: Array[Transform3D] = []          # this frame: joint frame (rest = identity basis at the joint)
var G: Array[Transform3D] = []          # this frame: bone pose
var bscale := {}                        # bone index -> scale along the model axes
var ix := {}                            # "R"/"L" -> {part -> bone index}
var tail_ix := {}                       # tail name -> [bone index per link]
var skel_inv := Transform3D.IDENTITY    # rig space -> skeleton space

# animation state
var t := 0.0
var w := {"idle": 1.0, "run": 0.0, "air": 0.0, "skate": 0.0, "slide": 0.0}
var run_phase := 0.0
var skate_phase := 0.0
var push := 0.0          # 0 = coasting on two feet, 1 = stroking
var trail := 0.0         # casting arm forward
var guard := 0.0         # hockey-stop pose after the wall
var dash := 0.0          # lunge after the skate dash
var cast := 0.0          # flick after the sheet
var guard_t := 9.0       # seconds since each of those fired
var dash_t := 9.0
var cast_t := 9.0
var tuck := 0.0          # Whiteout: deep full-speed tuck
var tuck_speed := 0.0
var turn := 0.0          # -1..1, how hard she is carving (+ = left)
var guard_side := 1.0
var last_since := 99.0
var last_target := Vector3.ZERO
var cast_dir := Vector3.FORWARD
var heading := 0.0
var have_heading := false
var bank := 0.0
var bank_v := 0.0
var lean := 0.0
var lean_v := 0.0
var squash := 0.0
var squash_v := 0.0
var prev_vel := Vector3.ZERO
var was_floor := true
var floor_n := Vector3.UP
var blade := 0.0
var head_yaw := 0.0
var tail_a := {}         # per tail: [angle, velocity] per link, then [sway, sway velocity]
var thigh_dir := {"R": Vector3.DOWN, "L": Vector3.DOWN}
var face: Face
# Acting beats (scripts/characters/act.gd). `act` carries the three one-shots (wall, dash, sheet),
# `act2` the two held actions (laying the path, the Whiteout). Both are driven from the anim
# state only, so a remote copy acts the same.
var gun := Aim.new()     # the pistol mode's aiming pose (scripts/characters/aim.gd)
var act := Act.new()
var act2 := Act.new()
var sel_wall := 0.0      # which one-shot pose the beat belongs to (smoothed selectors)
var sel_dash := 0.0
var sel_sheet := 0.0
var sel_trail := 0.0
var tail_kick := 0.0     # the coat tails are thrown out by a strike, then fall back late
var rig_rot := Basis.IDENTITY


static func _load_glb(path: String) -> Node3D:
	return Figure.load_glb(path)


func setup(p) -> void:
	player = p
	rig = Node3D.new()
	rig.position = Vector3(0, -0.9, 0)
	add_child(rig)
	var model: Node3D = _load_glb(GLB)
	if model == null:
		push_warning("ice character: could not load " + GLB)
		_fallback()
		return
	rig.add_child(model)
	var found := model.find_children("*", "Skeleton3D", true, false)
	if found.is_empty():
		push_warning("ice character: no skeleton in " + GLB)
		_fallback()
		return
	skel = found[0]
	for a in model.find_children("*", "AnimationPlayer", true, false):
		a.queue_free()
	Figure.dress(model, SHADE, SHADE_BASE)
	Figure.apply(model, FIGURE)
	if not _read_skeleton():
		_fallback()
		return
	for k: String in TAILS:
		var st := []
		st.resize(TAIL_LINKS * 2 + 2)
		st.fill(0.0)
		tail_a[k] = st
	face = Face.new(skel, FACE)
	act.times = {"dash": {"antic": 0.06, "power": 1.1}, "sheet": {"antic": 0.08}}
	act2.times = {"ult": {"antic": 0.3, "power": 1.2}}
	ok = true
	animate(0.016, {"velocity": Vector3.ZERO, "on_floor": true, "surface": "ground", "mode": "",
		"since_cast": 99.0, "target": Vector3.ZERO, "aim": Vector3.FORWARD, "wish_dir": Vector3.ZERO,
		"sliding": false, "air_time": 0.0})


## Something is wrong with the model file: show a stand-in instead of an invisible player.
func _fallback() -> void:
	var mi := MeshInstance3D.new()
	var cm := CapsuleMesh.new()
	cm.radius = 0.3
	cm.height = 1.8
	mi.mesh = cm
	mi.material_override = Style.wash(Color(0.1, 0.13, 0.31))
	add_child(mi)


func _read_skeleton() -> bool:
	var count := skel.get_bone_count()
	# skeleton space -> rig space, from the local transforms in between (not from global
	# transforms: a remote player's body may not be placed yet when its character is built)
	var to_rig := Transform3D.IDENTITY
	var nd: Node = skel
	while nd != null and nd != rig:
		if nd is Node3D:
			to_rig = (nd as Node3D).transform * to_rig
		nd = nd.get_parent()
	skel_inv = to_rig.affine_inverse()
	bparent.resize(count)
	brest.resize(count)
	boff.resize(count)
	L.resize(count)
	N.resize(count)
	G.resize(count)
	var joint: Array[Vector3] = []
	joint.resize(count)
	var depth := []
	for i in count:
		bi[skel.get_bone_name(i)] = i
		bparent[i] = skel.get_bone_parent(i)
		var r: Transform3D = to_rig * skel.get_bone_global_rest(i)
		brest[i] = r.basis.orthonormalized()
		joint[i] = r.origin
		L[i] = Basis.IDENTITY
		N[i] = Transform3D(Basis.IDENTITY, r.origin)
		G[i] = Transform3D(brest[i], r.origin)
		var d := 0
		var q := bparent[i]
		while q >= 0:
			d += 1
			q = skel.get_bone_parent(q)
		depth.append([d, i])
	depth.sort()
	order.resize(count)
	for k in count:
		order[k] = depth[k][1]
	for i in count:
		boff[i] = joint[i] - joint[bparent[i]] if bparent[i] >= 0 else joint[i]
	var need: Array = BODY.duplicate()
	for k: String in TAILS:
		for s in TAIL_LINKS:
			need.append("tail_%s_%d" % [k, s])
	for nm: String in need:
		if not bi.has(nm):
			push_warning("ice character: missing bone " + nm)
			return false
	for side: String in ["R", "L"]:
		var d := {}
		for part: String in ["arm_u", "arm_l", "hand", "leg_u", "leg_l", "foot", "blade"]:
			d[part] = bi[part + "_" + side]
		ix[side] = d
	for k: String in TAILS:
		var links := []
		for s in TAIL_LINKS:
			links.append(bi["tail_%s_%d" % [k, s]])
		tail_ix[k] = links
	return true


func hand_position() -> Vector3:
	if not ok:
		return global_position + Vector3.UP * 0.4
	if gun.holding():
		return gun.palm(1)
	var h: Transform3D = N[bi["hand_R"]]
	return rig.global_transform * (h * Vector3(0, -0.07, 0))


## The pistol mode: a shot of this player went to `point`; hold the aiming pose for `seconds`.
func aim_at(point: Vector3, seconds := 0.7) -> void:
	gun.at(point, seconds)


# ------------------------------------------------------------------ poses
# A pose is a Dictionary of Vector3:
#   pp pelvis offset, pr pelvis euler, cr chest euler, hr head euler, rg rig (yaw in y, roll in z)
#   fr/fl ankle targets (rig space), frr/flr foot euler (x pitch: toe up +, y yaw)
#   kr/kl knee pole, ar/al hand targets (chest space, from the waist joint), er/el elbow pole
#   arr/alr hand euler (local to the forearm)

func _base() -> Dictionary:
	return {
		"pp": Vector3(0, -0.02, 0), "pr": Vector3.ZERO, "cr": Vector3.ZERO, "hr": Vector3.ZERO, "rg": Vector3.ZERO,
		"fr": Vector3(0.09, ANKLE, 0), "fl": Vector3(-0.09, ANKLE, 0), "frr": Vector3.ZERO, "flr": Vector3.ZERO,
		"kr": Vector3(0.12, 0, -1), "kl": Vector3(-0.12, 0, -1),
		"ar": Vector3(0.24, -0.13, -0.03), "al": Vector3(-0.03, 0.04, 0.160),
		"er": Vector3(0.5, -0.1, 1), "el": Vector3(-1, -0.5, 0.5),
		"arr": Vector3.ZERO, "alr": Vector3(0.3, 0, 0),
	}


## Chest-space hand target from an offset from the shoulder given in rig space.
func _reach(p: Dictionary, side: float, off: Vector3) -> Vector3:
	var gt := Basis.from_euler(p["pr"]) * Basis.from_euler(p["cr"])
	return Vector3(SHOULDER_OFF.x * side, SHOULDER_OFF.y, 0) + gt.inverse() * off


func _pose_idle() -> Dictionary:
	var p := _base()
	var br := sin(t * 1.7)
	var sway := sin(t * 0.6)
	p["pp"] = Vector3(-0.022 + sway * 0.006, -0.035 + br * 0.004, 0.012)
	p["pr"] = Vector3(0.02, 0.2, -0.035)
	p["cr"] = Vector3(0.03 - br * 0.012, -0.12, 0.05)
	p["hr"] = Vector3(-0.04, -0.08, -0.03)
	# fencer's feet: front foot at the opponent, rear foot turned out
	p["fr"] = Vector3(0.075, ANKLE, -0.13)
	p["fl"] = Vector3(-0.115, ANKLE, 0.085)
	p["frr"] = Vector3(0, -0.05, 0)
	p["flr"] = Vector3(0, 0.95, 0)
	p["kl"] = Vector3(-0.8, 0, -0.6)
	p["ar"] = Vector3(0.3, -0.105 + br * 0.004, -0.09)       # the frosted hand held clear of the coat, like a foil at rest
	p["er"] = Vector3(0.8, -0.2, 1)
	p["arr"] = Vector3(0.15, 0, -0.1)
	# a duellist's lean onto the front foot, and the weight moving from one leg to the other
	# every few seconds: hips slide and drop toward the carrying leg, shoulders tilt against it
	var sh := act.shift
	p["pp"] += Vector3(0.034 * sh, -0.014 * absf(sh), -0.025)
	p["pr"] += Vector3(-0.05, 0.05 * sh, -0.07 * sh)
	p["cr"] += Vector3(-0.07, -0.06 * sh, 0.12 * sh)
	p["hr"] += Vector3(0.09, 0.05 * sh, -0.05 * sh)
	return p


func _leg_run(ph: float, side: float, stride: float, lift: float) -> Array:
	# returns [ankle target, foot pitch]
	var z: float
	var y := 0.0
	var pitch := 0.0
	if ph < 0.38:
		var s := ph / 0.38
		z = lerpf(-stride * 0.5, stride * 0.55, s)
		pitch = lerpf(0.25, -0.45, smoothstep(0.2, 1.0, s))
		y = 0.03 * smoothstep(0.6, 1.0, s)
	else:
		var s := (ph - 0.38) / 0.62
		var e := s * s * (3.0 - 2.0 * s)
		z = lerpf(stride * 0.55, -stride * 0.5, e)
		y = 0.03 + sin(s * PI) * lift + sin(clampf(s * 2.2, 0.0, 1.0) * PI) * lift * 0.9
		pitch = lerpf(-0.9, 0.25, smoothstep(0.15, 0.9, s))
	return [Vector3(0.075 * side, ANKLE + y, z - 0.02), pitch]


func _pose_run(speed: float) -> Dictionary:
	var p := _base()
	var k := clampf(speed / 9.0, 0.0, 1.6)
	var stride := clampf(0.16 + speed * 0.062, 0.16, 0.86)
	var lift := 0.05 + 0.11 * minf(k, 1.0)
	var a := run_phase * TAU
	var r := _leg_run(fposmod(run_phase, 1.0), 1.0, stride, lift)
	var l := _leg_run(fposmod(run_phase + 0.5, 1.0), -1.0, stride, lift)
	p["fr"] = r[0]
	p["fl"] = l[0]
	p["frr"] = Vector3(r[1], 0, 0)
	p["flr"] = Vector3(l[1], 0, 0)
	p["pp"] = Vector3(sin(a) * 0.012, -0.05 - 0.035 * k + cos(a * 2.0 + 0.6) * 0.022 * minf(k, 1.0), -0.03 * k)
	p["pr"] = Vector3(-0.10 - 0.13 * minf(k, 1.2), sin(a) * 0.16 * minf(k, 1.0), sin(a) * 0.04)
	p["cr"] = Vector3(-0.07 - 0.07 * minf(k, 1.0), -sin(a) * 0.30 * minf(k, 1.0), 0)
	p["hr"] = Vector3(0.16 + 0.16 * minf(k, 1.0), sin(a) * 0.1, 0)
	# the right arm drives like a sprinter's, cutting forward as the left leg lands;
	# the left never leaves the small of the back
	var sw := -sin(a + 0.25)
	p["ar"] = _reach(p, 1.0, Vector3(0.09 + 0.03 * sw, -0.29 + 0.17 * maxf(sw, 0.0) + 0.05 * maxf(-sw, 0.0), (-0.36 * sw - 0.03) * (0.45 + 0.55 * minf(k, 1.0))))
	p["er"] = Vector3(0.5, -0.3, 1)
	p["arr"] = Vector3(0.2, 0, 0)
	return p


func _pose_air(vy: float) -> Dictionary:
	var rise := smoothstep(-5.0, 3.0, vy)
	var p := _base()
	# rising: a skater's jump, one knee driven up, the other leg trailing long, arms cut tight.
	# falling: open up, legs split and reaching for the ice.
	p["pp"] = Vector3(0, 0.02, 0)
	p["pr"] = Vector3(lerpf(0.10, -0.22, rise), lerpf(0.0, 0.15, rise), 0)
	p["cr"] = Vector3(lerpf(0.06, -0.10, rise), lerpf(0.0, -0.25, rise), 0)
	p["hr"] = Vector3(lerpf(-0.28, 0.16, rise), 0, 0)
	p["fr"] = Vector3(0.10, lerpf(0.36, 0.60, rise), lerpf(-0.24, -0.27, rise))
	p["fl"] = Vector3(-0.12, lerpf(0.20, 0.24, rise), lerpf(0.22, 0.42, rise))
	p["frr"] = Vector3(lerpf(0.1, -0.55, rise), 0, 0)
	p["flr"] = Vector3(lerpf(-0.35, -1.0, rise), 0, 0)
	p["ar"] = _reach(p, 1.0, Vector3(lerpf(0.42, 0.10, rise), lerpf(-0.04, -0.08, rise), lerpf(-0.12, -0.40, rise)))
	p["er"] = Vector3(0.7, -0.5, 0.6)
	p["arr"] = Vector3(0.2, 0, lerpf(1.2, 0.3, rise))
	p["al"] = p["al"].lerp(_reach(p, -1.0, Vector3(-0.42, -0.08, 0.06)), 1.0 - rise)
	p["el"] = Vector3(-1, -0.5, 0.5).lerp(Vector3(-0.6, -0.6, 0.7), 1.0 - rise)
	p["alr"] = Vector3(0.3, 0, 0) * rise
	return p


func _skate_key(s: float) -> Array:
	# one leg of the stroke, for the RIGHT leg: [x, lift, z, yaw, pitch]
	# glide under the body -> push out to the side and back -> lift, tuck behind, swing under
	var keys := [
		[0.00, 0.045, 0.0, -0.13, 0.0, 0.0],
		[0.42, 0.095, 0.0, 0.00, 0.10, 0.0],
		[0.70, 0.52, 0.0, 0.26, 0.42, -0.05],
		[0.79, 0.44, 0.11, 0.42, 0.35, -0.55],
		[0.91, 0.13, 0.17, 0.27, 0.10, -0.7],
		[1.00, 0.045, 0.0, -0.13, 0.0, 0.0],
	]
	for i in keys.size() - 1:
		var a: Array = keys[i]
		var b: Array = keys[i + 1]
		if s <= b[0]:
			var u: float = (s - a[0]) / (b[0] - a[0])
			u = u * u * (3.0 - 2.0 * u)
			return [lerpf(a[1], b[1], u), lerpf(a[2], b[2], u), lerpf(a[3], b[3], u), lerpf(a[4], b[4], u), lerpf(a[5], b[5], u)]
	return [0.045, 0.0, -0.13, 0.0, 0.0]


func _pose_skate(speed: float, aim: Vector3) -> Dictionary:
	var p := _base()
	var depth := smoothstep(0.5, 9.0, speed)             # how low she sits
	depth = lerpf(depth, 1.0, tuck) + 0.3 * tuck           # Whiteout: lower than she ever cruises
	var a := skate_phase * TAU
	var st := lerpf(push * (0.35 + 0.65 * minf(depth, 1.0)), 1.0, tuck)
	var kr := _skate_key(fposmod(skate_phase, 1.0))
	var kl := _skate_key(fposmod(skate_phase + 0.5, 1.0))
	var glide_r := Vector3(0.105, 0, -0.07)
	var glide_l := Vector3(-0.105, 0, 0.05)
	var reach := 1.0 + 0.16 * tuck                         # longer push in the tuck
	var fr := glide_r.lerp(Vector3(kr[0] * reach, kr[1], kr[2]), st)
	var fl := glide_l.lerp(Vector3(-kl[0] * reach, kl[1], kl[2]), st)
	p["fr"] = fr + Vector3(0, ANKLE, 0)
	p["fl"] = fl + Vector3(0, ANKLE, 0)
	p["frr"] = Vector3(kr[4] * st, -kr[3] * st, 0)
	p["flr"] = Vector3(kl[4] * st, kl[3] * st, 0)
	# the weight goes fully over the gliding blade, edge to edge: hips across, the whole body
	# tipped over that skate (rig roll), head kept level. Coasting keeps a slow, small version.
	var sway := sin(a + 0.25) * 0.125 * st + sin(t * 1.5) * 0.04 * (1.0 - st)
	p["rg"] = Vector3(0, 0, -sway * 0.75)
	p["pp"] = Vector3(sway, lerpf(-0.07, -0.205, depth) + cos(a * 2.0) * 0.022 * st, lerpf(0.0, 0.07, depth))
	p["pr"] = Vector3(lerpf(-0.12, -0.56, depth), sin(a) * 0.13 * st, -sin(a + 0.25) * 0.09 * st)
	p["cr"] = Vector3(lerpf(-0.08, -0.42, depth), -sin(a) * 0.2 * st, sin(a + 0.25) * 0.05 * st)
	p["hr"] = Vector3(lerpf(0.15, 0.78, depth), sin(a) * 0.05 * st - turn * 0.3, sway * 0.7)
	p["kr"] = Vector3(0.04, 0, -1)
	p["kl"] = Vector3(-0.04, 0, -1)
	# both hands folded on the back when cruising (long-track style)
	p["al"] = Vector3(-0.035, 0.06, 0.160)
	p["el"] = Vector3(-1, -0.3, 0.6)
	var back_r := Vector3(0.045, 0.045, 0.13)
	# laying the path: the frosted hand reaches out ahead and low, following the aim
	var pit := clampf(aim.y, -0.6, 0.6)
	var tr := trail * (1.0 - tuck)
	# (the hand is held out to the right of the body line and the chest opens toward it, so the
	# glowing hand shows from the camera behind her instead of hiding in front of the torso)
	p["cr"] += Vector3(0.1, 0.3, -0.1) * tr
	var fwd := _reach(p, 1.0, Vector3(0.3, -0.13 + pit * 0.3, -0.42).normalized() * 0.5)
	p["ar"] = back_r.lerp(fwd, tr)
	p["er"] = Vector3(1, -0.3, 0.6).lerp(Vector3(0.9, -0.6, 0.2), tr)
	p["arr"] = Vector3(0.3, 0, 0).lerp(Vector3(0.35, 0, 1.3), tr)
	if tuck > 0.001:
		# sprint: the frosted arm swings like a pendulum across the body, in time with the
		# strokes (forward as the right leg pushes), while the other hand stays on her back
		var sw := sin(a + 2.2)
		var e := sw * 0.5 + 0.5
		e = e * e * (3.0 - 2.0 * e)
		var front := _reach(p, 1.0, Vector3(-0.17, -0.27, -0.36))
		var rear := _reach(p, 1.0, Vector3(0.13, 0.10, 0.44))
		var low := _reach(p, 1.0, Vector3(0.1, -0.46, 0.04))
		var q0 := rear.lerp(low, e)
		var q1 := low.lerp(front, e)
		p["ar"] = (p["ar"] as Vector3).lerp(q0.lerp(q1, e), tuck)
		p["er"] = (p["er"] as Vector3).lerp(Vector3(0.9, 0.1, 0.8).lerp(Vector3(0.9, -0.5, 0.5), e), tuck)
		p["arr"] = (p["arr"] as Vector3).lerp(Vector3(0.25, 0, 0.2), tuck)
	# carving: the inside hand drops toward the ice, the way a short-track skater rides a corner
	var carve := smoothstep(0.22, 0.85, absf(turn))
	if carve > 0.001:
		if turn > 0.0:
			p["al"] = (p["al"] as Vector3).lerp(_reach(p, -1.0, Vector3(-0.27, -0.42, -0.16)), carve)
			p["el"] = (p["el"] as Vector3).lerp(Vector3(-1, 0.1, 0.5), carve)
			p["alr"] = (p["alr"] as Vector3).lerp(Vector3(0.1, 0, 0), carve)
		else:
			var c2 := carve * (1.0 - 0.75 * tr)
			p["ar"] = (p["ar"] as Vector3).lerp(_reach(p, 1.0, Vector3(0.27, -0.42, -0.16)), c2)
			p["er"] = (p["er"] as Vector3).lerp(Vector3(1, 0.1, 0.5), c2)
			p["arr"] = (p["arr"] as Vector3).lerp(Vector3(0.1, 0, 0), c2)
	return p


func _pose_slide() -> Dictionary:
	var p := _base()
	p["pp"] = Vector3(-0.03, -0.56, 0.16)
	p["pr"] = Vector3(0.42, 0.25, 0.1)
	p["cr"] = Vector3(-0.35, -0.3, -0.05)
	p["hr"] = Vector3(-0.05, 0.05, 0)
	p["fr"] = Vector3(0.10, ANKLE + 0.03, -0.66)
	p["frr"] = Vector3(0.2, 0.1, 0)
	p["fl"] = Vector3(-0.17, ANKLE + 0.02, -0.12)
	p["flr"] = Vector3(-0.1, 0.5, 0)
	p["kl"] = Vector3(-0.7, 0.3, -1)
	p["ar"] = _reach(p, 1.0, Vector3(0.1, -0.02, -0.46))
	p["er"] = Vector3(0.8, -0.6, 0.3)
	p["arr"] = Vector3(0.3, 0, 1.2)
	p["al"] = _reach(p, -1.0, Vector3(-0.2, -0.36, 0.26))
	p["el"] = Vector3(-0.8, 0.2, 1)
	p["alr"] = Vector3(-0.6, 0, 0)
	return p


## Hockey stop: hips snap side-on to the travel, both blades biting, casting palm thrust at the wall.
func _pose_guard() -> Dictionary:
	var p := _base()
	var s := guard_side
	p["rg"] = Vector3(0, 1.25 * s, 0)
	p["pp"] = Vector3(-0.08 * s, -0.20, 0)
	p["pr"] = Vector3(-0.2, 0.0, 0.22 * s)
	p["cr"] = Vector3(-0.1, -0.35 * s, -0.1 * s)
	p["hr"] = Vector3(0.2, -0.75 * s, 0)
	p["fr"] = Vector3(0.30, ANKLE, -0.02)
	p["fl"] = Vector3(-0.24, ANKLE, 0.03)
	p["frr"] = Vector3(0, -0.12, 0)
	p["flr"] = Vector3(0, 0.12, 0)
	var to_wall := Vector3(s, 0.12, -0.25).normalized()
	p["ar"] = _reach(p, 1.0, to_wall * 0.5)
	p["er"] = Vector3(0.2, -1, 0.5)
	p["arr"] = Vector3(-0.9, 0, 0.0)
	p["al"] = _reach(p, -1.0, Vector3(-0.3 * s - 0.1, -0.2, 0.2))
	p["el"] = Vector3(-0.8, -0.3, 0.8)
	p["alr"] = Vector3.ZERO
	return p


## Fencing lunge on skates: front knee loaded, rear leg dead straight, blade hand a spear.
func _pose_dash() -> Dictionary:
	var p := _base()
	p["pp"] = Vector3(0, -0.33, -0.10)
	p["pr"] = Vector3(-0.62, 0, 0)
	p["cr"] = Vector3(-0.3, -0.25, 0)
	p["hr"] = Vector3(0.8, 0.15, 0)
	p["fr"] = Vector3(0.07, ANKLE, -0.42)
	p["fl"] = Vector3(-0.12, ANKLE + 0.05, 0.70)
	p["flr"] = Vector3(-0.5, 0.4, 0)
	p["ar"] = _reach(p, 1.0, Vector3(-0.05, -0.12, -0.51))
	p["er"] = Vector3(0.8, -0.6, 0.2)
	p["arr"] = Vector3(0.1, 0, 0.3)
	p["al"] = _reach(p, -1.0, Vector3(-0.1, 0.16, 0.46))
	p["el"] = Vector3(-0.8, 0.5, 0.3)
	p["alr"] = Vector3.ZERO
	return p


static func _mix(acc: Dictionary, p: Dictionary, wt: float) -> void:
	if wt <= 0.0001:
		return
	for k in p:
		acc[k] = acc.get(k, Vector3.ZERO) + p[k] * wt


static func _blend(a: Dictionary, b: Dictionary, wt: float) -> Dictionary:
	if wt <= 0.0001:
		return a
	var o := {}
	for k in a:
		o[k] = a[k].lerp(b[k], wt)
	return o


# ------------------------------------------------------------------ maths

## Two-bone IK for a limb that hangs along -Y. Returns [upper basis (in the space of the
## inputs), lower local basis]. The middle joint points toward `pole`.
static func _ik(root: Vector3, target: Vector3, pole: Vector3, l1: float, l2: float, elbow: bool) -> Array:
	var tv := target - root
	var d := clampf(tv.length(), 0.06, l1 + l2 - 0.003)
	var y := -tv.normalized()
	var zh := pole if elbow else -pole
	var x := y.cross(zh)
	if x.length() < 0.001:
		x = y.cross(Vector3(0.3, 0.2, 1))
	x = x.normalized()
	var z := x.cross(y)
	var b := Basis(x, y, z)
	var a1 := acos(clampf((l1 * l1 + d * d - l2 * l2) / (2.0 * l1 * d), -1.0, 1.0))
	var flex := PI - acos(clampf((l1 * l1 + l2 * l2 - d * d) / (2.0 * l1 * l2), -1.0, 1.0))
	var s := -1.0 if elbow else 1.0
	return [b * Basis(Vector3.RIGHT, a1 * s), Basis(Vector3.RIGHT, -flex * s)]


## Damped spring toward a target (semi-implicit, stable at any frame rate we will see).
static func _spring(x: float, v: float, target: float, hz: float, zeta: float, dt: float) -> Vector2:
	var om := TAU * hz
	var steps := maxi(1, ceili(dt / 0.012))
	var h := dt / steps
	for i in steps:
		v += (om * om * (target - x) - 2.0 * zeta * om * v) * h
		x += v * h
	return Vector2(x, v)


static func _approach(cur: float, target: float, rate: float, dt: float) -> float:
	return lerpf(cur, target, 1.0 - exp(-rate * dt))


# ------------------------------------------------------------------ per frame
func animate(delta: float, state: Dictionary) -> void:
	if not ok:
		return
	var dt := clampf(delta, 0.0005, 0.05)
	t += dt
	gun.step(dt, self, state.get("aim", -global_basis.z))
	var vel: Vector3 = state.get("velocity", Vector3.ZERO)
	var hv := Vector3(vel.x, 0, vel.z)
	var speed := hv.length()
	var on_floor: bool = state.get("on_floor", true)
	var surface: String = state.get("surface", "ground")
	var mode: String = state.get("mode", "")
	var since: float = state.get("since_cast", 99.0)
	var target: Vector3 = state.get("target", Vector3.ZERO)
	var aim: Vector3 = state.get("aim", Vector3.FORWARD)
	var wish: Vector3 = state.get("wish_dir", Vector3.ZERO)
	var sliding: bool = state.get("sliding", false)
	var air_time: float = state.get("air_time", 0.0)
	var trailing := mode == "trail"
	var gb := global_transform.basis.orthonormalized()
	var lv := gb.inverse() * vel            # velocity in the character's frame

	# ---- which instant ability just fired?
	guard_t += dt
	dash_t += dt
	cast_t += dt
	if since < last_since - 0.05 or (since < 0.1 and last_since > 0.5):
		if target.distance_to(last_target) > 0.01:
			var to := target - global_position
			if Vector2(to.x, to.z).length() < 7.0 and to.y > -0.6:
				guard_t = 0.0
				guard_side = 1.0
			else:
				cast_t = 0.0
				cast_dir = (gb.inverse() * to).normalized()
		else:
			dash_t = 0.0
		last_target = target
	last_since = since
	var whiteout: bool = state.get("ult_whiteout", false)
	# The beat: a short wind-up (the counter pose, added further down), then the pose shoots past
	# its mark, settles and holds, and the follow-through rings out after it.
	# (the one-shots are fed as short held keys: the most recent of the three while its pose lasts)
	var one := ""
	var one_t := 9.0
	if guard_t < 0.42:
		one = "wall"
		one_t = guard_t
	if dash_t < 0.30 and dash_t < one_t:
		one = "dash"
		one_t = dash_t
	if cast_t < 0.30 and cast_t < one_t:
		one = "sheet"
	act.update(dt, one, on_floor and speed < 0.4 and not trailing and not whiteout)
	act2.update(dt, "ult" if whiteout else ("trail" if trailing else ""), false)
	var beat: float = clampf(act.strike, -0.1, 1.2)
	sel_wall = _approach(sel_wall, 1.0 if act.key == "wall" else 0.0, 30.0, dt)
	sel_dash = _approach(sel_dash, 1.0 if act.key == "dash" else 0.0, 30.0, dt)
	sel_sheet = _approach(sel_sheet, 1.0 if act.key == "sheet" else 0.0, 30.0, dt)
	guard = sel_wall * beat
	dash = sel_dash * beat
	cast = sel_sheet * beat
	tuck_speed = _approach(tuck_speed, float(state.get("ult_whiteout_speed", 0.0)) if whiteout else 0.0, 6.0, dt)
	tuck = _approach(tuck, (0.55 + 0.45 * tuck_speed) if whiteout and on_floor else 0.0, 4.5, dt)

	# ---- base weights
	var skating := trailing or (on_floor and (surface == "ice" or whiteout))
	var tw := {"idle": 0.0, "run": 0.0, "air": 0.0, "skate": 0.0, "slide": 0.0}
	if sliding and on_floor:
		tw["slide"] = 1.0
	elif skating:
		tw["skate"] = 1.0
	elif not on_floor and air_time > 0.07:
		tw["air"] = 1.0
	else:
		var r := smoothstep(0.4, 2.2, speed)
		tw["run"] = r
		tw["idle"] = 1.0 - r
	var sum := 0.0
	for k in w:
		var rate := 9.0
		if k == "air" or k == "slide":
			rate = 13.0
		w[k] = _approach(w[k], tw[k], rate, dt)
		sum += w[k]
	for k in w:
		w[k] /= maxf(sum, 0.001)

	push = _approach(push, 1.0 if (trailing or whiteout or wish != Vector3.ZERO) else 0.0, 3.5, dt)
	sel_trail = _approach(sel_trail, 1.0 if trailing else 0.0, 12.0, dt)
	trail = sel_trail * (clampf(act2.strike, 0.0, 1.18) if act2.key == "trail" else 1.0)
	blade = _approach(blade, 1.0 if skating else 0.0, 6.0, dt)

	# ---- phases
	run_phase = fposmod(run_phase + dt * clampf(0.75 + speed * 0.135, 0.0, 2.5), 1.0)
	skate_phase = fposmod(skate_phase + dt * (0.5 + 0.3 * clampf(speed / 20.0, 0.0, 1.0)) * (0.4 + 0.6 * push) * (1.0 + 0.45 * tuck), 1.0)

	# ---- pose
	var acc := {}
	_mix(acc, _pose_idle(), w["idle"])
	_mix(acc, _pose_run(speed), w["run"])
	_mix(acc, _pose_air(vel.y), w["air"])
	_mix(acc, _pose_skate(speed, aim), w["skate"])
	_mix(acc, _pose_slide(), w["slide"])
	var p: Dictionary = acc
	p = _blend(p, _pose_dash(), _over(dash))
	p = _blend(p, _pose_guard(), _over(guard))
	if absf(cast) > 0.001:
		# the sheet: not a flick of the wrist any more. She drops into a wide stance and throws the
		# frost out and down at the spot, chest turning behind the arm.
		var c := _over(cast)
		p["cr"] += Vector3(-0.24, clampf(-cast_dir.x, -0.5, 0.5) + 0.42, -0.08) * c
		p["pr"] += Vector3(-0.12, 0.22, 0) * c
		p["pp"] += Vector3(0.03, -0.16, -0.05) * c
		p["fr"] += Vector3(0.11, 0, -0.2) * c
		p["fl"] += Vector3(-0.1, 0, 0.17) * c
		p["hr"] += Vector3(0.16, -0.2, 0) * c
		p["ar"] = p["ar"].lerp(_reach(p, 1.0, (cast_dir + Vector3(0.5, 0.05, 0)).normalized() * 0.5), c)
		p["er"] = p["er"].lerp(Vector3(0.6, -1, 0.4), c)
		p["arr"] = p["arr"].lerp(Vector3(-0.7, 0, 0), c)
	_beats(p)

	# ---- whole-body dynamics: bank into turns, lean with acceleration, landing squash
	var om := 0.0
	if speed > 2.0:
		var hd := atan2(-hv.x, -hv.z)
		if have_heading:
			om = clampf(wrapf(hd - heading, -PI, PI) / dt, -6.0, 6.0)
		heading = hd
		have_heading = true
	else:
		have_heading = false
	var grounded: float = 1.0 - w["air"]
	var bank_t: float = clampf(atan(speed * om / 9.8), -0.62, 0.62) * (0.45 + 0.55 * w["skate"]) * grounded
	var bs := _spring(bank, bank_v, bank_t, 1.6, 0.75, dt)
	bank = bs.x
	bank_v = bs.y
	turn = clampf(bank / 0.42, -1.0, 1.0) * w["skate"]
	var acc_f := clampf((lv.z - prev_vel.z) / dt, -60.0, 60.0)      # negative = speeding up
	var ls := _spring(lean, lean_v, clampf(acc_f * 0.006, -0.22, 0.22) * grounded, 2.2, 0.6, dt)
	lean = ls.x
	lean_v = ls.y
	prev_vel = lv
	if on_floor and not was_floor and vel.y < 1.0:
		squash_v -= clampf(-prev_fall, 0.0, 22.0) * 0.11      # landing: sink, then spring back
	elif was_floor and not on_floor and vel.y > 2.0:
		squash_v += 0.7                                        # take-off: stretch up out of the crouch
	was_floor = on_floor
	prev_fall = vel.y if not on_floor else prev_fall
	var ss := _spring(squash, squash_v, 0.0, 2.6, 0.5, dt)
	squash = clampf(ss.x, -0.3, 0.08)
	squash_v = ss.y

	# stand square on slopes (ice paths climb and dive)
	var fn := Vector3.UP
	if on_floor and player != null and player.has_method("get_floor_normal"):
		fn = gb.inverse() * player.get_floor_normal()
	floor_n = floor_n.lerp(fn, 1.0 - exp(-10.0 * dt)).normalized()
	var tilt := Basis.IDENTITY
	var ax := Vector3.UP.cross(floor_n)
	if ax.length() > 0.001:
		tilt = Basis(ax.normalized(), asin(clampf(ax.length(), 0.0, 1.0)) * 0.85)
	var rgv: Vector3 = p["rg"]
	rig_rot = tilt * Basis(Vector3.UP, rgv.y) * Basis(Vector3.BACK, bank + rgv.z) * Basis(Vector3.RIGHT, lean)
	# squash and stretch of the beats: shorter in the wind-up, longer through the strike (volume kept)
	var stv: float = clampf(act.stretch * act2.stretch, 0.9, 1.1)
	var wide := 1.0 / sqrt(stv)
	rig.basis = rig_rot * Basis.from_scale(Vector3(wide, stv, wide))
	tail_kick = 0.5 * clampf(act.strike, 0.0, 1.25) * float(act.key != "") + 0.4 * clampf(act2.strike - 0.4, 0.0, 0.8) * act2.follow

	# ---- pistol mode: the chest and the right arm onto the line of fire (the head further down)
	var gw: float = gun.k
	var gun_d := Vector3.FORWARD
	if gw > 0.002:
		gun_d = (gb * rig_rot).inverse() * gun.dir
		p["cr"] += Vector3(0, gun.twist(gun_d) * gw, 0)
		p["ar"] = (p["ar"] as Vector3).lerp(_reach(p, 1.0, gun_d * (0.49 - 0.07 * gun.kick)), gw)
		p["er"] = (p["er"] as Vector3).lerp(Vector3(0.5, -1, 0.3), gw)
		p["arr"] = (p["arr"] as Vector3).lerp(Vector3.ZERO, gw)

	# ---- skeleton
	var pb := Basis.from_euler(p["pr"])
	var ppos: Vector3 = PELVIS + p["pp"] + Vector3(0, squash, 0)
	var cb := Basis.from_euler(p["cr"])
	# the bend of the trunk is shared by two joints, so the coat curves instead of hinging
	var half := Basis(Quaternion.IDENTITY.slerp(cb.get_rotation_quaternion(), 0.5))
	var i_spine: int = bi["spine"]
	var i_chest: int = bi["chest"]
	L[i_spine] = half
	L[i_chest] = half
	# the head keeps an eye on where the camera aims
	var la := gb.inverse() * aim
	var yaw_t := clampf(atan2(-la.x, -la.z), -1.0, 1.0) * (0.55 if speed < 3.0 else 0.25)
	head_yaw = _approach(head_yaw, yaw_t, 6.0, dt)
	var hrv: Vector3 = p["hr"]
	L[bi["head"]] = Basis.from_euler(hrv + Vector3(0, head_yaw, 0))

	var gt := pb * cb
	if gw > 0.002:
		var look_q := Basis.from_euler(hrv + Vector3(0, head_yaw, 0)).get_rotation_quaternion()
		L[bi["head"]] = Basis(look_q.slerp(Aim.gaze(gt.inverse() * gun_d), gw * 0.85))
	var sb := pb * half
	var sp_o: Vector3 = ppos + pb * boff[i_spine]
	var ch_o: Vector3 = sp_o + sb * boff[i_chest]
	for side: String in ["R", "L"]:
		var sg := 1.0 if side == "R" else -1.0
		var lo: String = side.to_lower()
		var b: Dictionary = ix[side]
		# leg
		var hip: Vector3 = ppos + pb * boff[b["leg_u"]]
		var ft: Vector3 = p["f" + lo]
		ft.y = maxf(ft.y, ANKLE)
		var ik := _ik(hip, ft, p["k" + lo], THIGH, SHIN, false)
		var g1: Basis = ik[0]
		var thigh_local := pb.inverse() * g1
		L[b["leg_u"]] = thigh_local
		L[b["leg_l"]] = ik[1]
		var fe: Vector3 = p["f" + lo + "r"]
		var fb := Basis(Vector3.UP, fe.y) * Basis(Vector3.RIGHT, fe.x)
		L[b["foot"]] = (g1 * (ik[1] as Basis)).inverse() * fb
		bscale[b["blade"]] = Vector3(1, lerpf(0.75, 1.0, blade), lerpf(0.66, 1.0, blade))
		thigh_dir[side] = thigh_local * Vector3.DOWN
		# arm: targets are given in the frame of a rigid torso hinged at the waist; map them
		# onto the real, curved one (low points ride the waist, high points the chest)
		var sh: Vector3 = ch_o + gt * boff[b["arm_u"]]
		var av: Vector3 = p["a" + lo]
		var ht: Vector3 = (sp_o + sb * av).lerp(ch_o + gt * (av - CHEST_OFF), smoothstep(0.1, 0.32, av.y))
		var ika := _ik(sh, ht, gt * (p["e" + lo] as Vector3), UPPER, FORE, true)
		L[b["arm_u"]] = gt.inverse() * (ika[0] as Basis)
		L[b["arm_l"]] = ika[1]
		var he: Vector3 = p["a" + lo + "r"]
		L[b["hand"]] = Basis.from_euler(Vector3(he.x, he.z * sg, he.y * sg))

	_tails(dt, pb, lv)
	_write(Transform3D(pb, ppos))
	if face != null:
		# a skater's hands: flat blades cutting the air at speed, the casting hand thrown open
		var sk: float = clampf(w["skate"] + tuck, 0.0, 1.0)
		var thrown: float = clampf(cast + guard, 0.0, 1.0)
		var run: float = w["run"] * (1.0 - sk)
		var rest: float = maxf(0.0, 1.0 - sk - run)
		var dz: float = maxf(dash, 0.0)
		var cast_hand := {"splay": thrown * 2.0 + act.antic + act2.antic, "blade": sk * (1.0 - thrown), "fist": (run * 0.8 + dz) * (1.0 - thrown), "relax": rest + 0.001}
		face.hands([34.0, 82.0, 40.0] if gw > 0.4 else cast_hand,
				{"blade": sk + maxf(guard, 0.0), "fist": run * 0.8 + dz, "relax": rest + 0.001} if gun.hands[0] < 0.5 else gun.left_grip)
		face.update(dt, state, {"effort": clampf(cast + guard + dash, 0.0, 1.0), "ult": clampf(tuck * 1.6, 0.0, 1.0)})
	# floor guard: no blade tip, heel or hand below the ground while she stands on it (the rig
	# leans and banks round the capsule's foot, which can push the low side under)
	var lift := 0.0
	if on_floor:
		var low := 0.0
		for side: String in ["R", "L"]:
			var bl: Transform3D = N[ix[side]["blade"]]
			for pt: Vector3 in FLOOR_PTS:
				low = minf(low, (rig_rot * (bl * pt)).y)
			low = minf(low, (rig_rot * (N[ix[side]["hand"]] * Vector3(0, -0.2, 0))).y - 0.04)
		lift = -low
	rig.position.y = -0.9 + lift
	gun.hold(dt, self, skel, state)


## Past-the-mark weight for a pose blend: eased in below 1, and whatever the beat overshoots on top.
static func _over(x: float) -> float:
	return smoothstep(0.0, 1.0, x) + maxf(x - 1.0, 0.0)


## Wind-up and follow-through of every ability, added on top of the blended pose.
## Wind-up = the COUNTER pose: she coils away from where the move is about to go (chest turned
## against it, weight back or up, the casting hand drawn behind her). Follow-through = what keeps
## going after the move lets go (the arm swings on, the chest over-rotates, she rises).
func _beats(p: Dictionary) -> void:
	var an := act.antic
	var fo := act.follow
	if an > 0.001 or absf(fo) > 0.001:
		match act.key:
			"wall":
				var s := guard_side
				p["rg"] += Vector3(0, -0.4 * s, 0) * an
				p["cr"] += Vector3(0.14, -0.55 * s, 0.1 * s) * an + Vector3(-0.1, 0.32 * s, 0) * fo
				p["pp"] += Vector3(0.05 * s, 0.05, 0.09) * an + Vector3(0, 0.05, 0) * fo
				p["ar"] = (p["ar"] as Vector3).lerp(_reach(p, 1.0, Vector3(0.16, -0.06, 0.34)), an) + Vector3(0.14, -0.14, 0.12) * fo
				p["hr"] += Vector3(-0.1, 0.3 * s, 0) * an
			"dash":
				p["pp"] += Vector3(0, -0.11, 0.13) * an + Vector3(0, 0.07, 0.03) * fo
				p["pr"] += Vector3(0.3, 0, 0) * an
				p["cr"] += Vector3(0.12, 0.45, 0) * an + Vector3(0.24, -0.15, 0) * fo
				p["ar"] = (p["ar"] as Vector3).lerp(_reach(p, 1.0, Vector3(0.14, -0.12, 0.33)), an) + Vector3(0.12, -0.12, 0.28) * fo
				p["hr"] += Vector3(-0.2, 0, 0) * an + Vector3(-0.15, 0, 0) * fo
			"sheet":
				p["pp"] += Vector3(-0.03, 0.06, 0.07) * an + Vector3(0, -0.04, 0) * fo
				p["cr"] += Vector3(0.16, -0.6, 0.1) * an + Vector3(-0.1, 0.36, 0) * fo
				p["ar"] = (p["ar"] as Vector3).lerp(_reach(p, 1.0, Vector3(0.26, 0.3, 0.22)), an) + Vector3(-0.26, -0.2, 0.0) * fo
				p["er"] = (p["er"] as Vector3).lerp(Vector3(1, 0.2, 0.6), an)
				p["hr"] += Vector3(-0.12, 0.25, 0) * an
	var an2 := act2.antic
	var fo2 := act2.follow
	var ov2 := maxf(act2.strike - 1.0, 0.0)
	if an2 > 0.001 or absf(fo2) > 0.001 or ov2 > 0.001:
		if act2.key == "trail":
			p["pp"] += Vector3(0, 0.05, 0.05) * an2 + Vector3(0, -0.13, -0.03) * ov2
			p["cr"] += Vector3(0.16, -0.45, 0) * an2 + Vector3(-0.2, 0.12, 0) * ov2 + Vector3(0.12, -0.22, 0) * fo2
			p["ar"] = (p["ar"] as Vector3).lerp(_reach(p, 1.0, Vector3(0.2, -0.02, 0.34)), an2) + Vector3(0.16, -0.1, 0.3) * fo2
			p["hr"] += Vector3(-0.15, 0.2, 0) * an2
		elif act2.key == "ult":
			# the Whiteout: she stands tall and throws both arms wide, then drops into the tuck
			p["pp"] += Vector3(0, 0.1, 0.05) * an2 + Vector3(0, -0.1, 0) * ov2 + Vector3(0, 0.06, 0) * fo2
			p["pr"] += Vector3(0.12, 0, 0) * an2
			p["cr"] += Vector3(0.3, 0, 0) * an2 + Vector3(-0.15, 0, 0) * ov2 + Vector3(0.22, 0, 0) * fo2
			p["hr"] += Vector3(-0.35, 0, 0) * an2 + Vector3(-0.2, 0, 0) * fo2
			p["ar"] = (p["ar"] as Vector3).lerp(_reach(p, 1.0, Vector3(0.4, 0.22, 0.06)), an2) + Vector3(0.18, 0.0, 0.1) * fo2
			p["al"] = (p["al"] as Vector3).lerp(_reach(p, -1.0, Vector3(-0.4, 0.22, 0.06)), an2)
			p["er"] = (p["er"] as Vector3).lerp(Vector3(1, -0.4, 0.6), an2)
			p["el"] = (p["el"] as Vector3).lerp(Vector3(-1, -0.4, 0.6), an2)


## Forward kinematics over the whole skeleton, then hand the poses to the Skeleton3D.
func _write(root: Transform3D) -> void:
	for i in order:
		var pa := bparent[i]
		if pa < 0:
			N[i] = root
		else:
			var pn: Transform3D = N[pa]
			N[i] = Transform3D(pn.basis * L[i], pn.origin + pn.basis * boff[i])
		G[i] = Transform3D(N[i].basis * brest[i], N[i].origin)
		var loc: Transform3D = (skel_inv * G[i]) if pa < 0 else (G[pa].affine_inverse() * G[i])
		skel.set_bone_pose_position(i, loc.origin)
		skel.set_bone_pose_rotation(i, loc.basis.get_rotation_quaternion())
	for i: int in bscale:
		# scale along the model axes, expressed along the bone's own (axis-aligned) rest axes
		var m: Basis = brest[i].inverse() * Basis.from_scale(bscale[i]) * brest[i]
		skel.set_bone_pose_scale(i, Vector3(absf(m.x.x), absf(m.y.y), absf(m.z.z)))


var prev_fall := 0.0


## Coat tails: each panel is a four-link chain on damped springs. The root link is blown back
## by the airflow and is never allowed to pass through the thigh in front of it; each link
## after that chases the same pull a little later and a little more loosely than the one
## above, so a change of speed travels down the cloth as a wave and the hem arrives last.
func _tails(dt: float, pb: Basis, lv: Vector3) -> void:
	var world_to_pelvis := (rig_rot * pb).inverse()
	var wind := -lv * 0.085
	wind.y *= 0.6
	var pull := world_to_pelvis * (Vector3.DOWN + wind)
	var mag := clampf(wind.length(), 0.0, 2.5)
	for k: String in TAILS:
		var nv: Vector3 = (TAIL_N[k] as Vector3).normalized()
		var axis := nv.cross(Vector3.UP).normalized()
		var st: Array = tail_a[k]
		var links: Array = tail_ix[k]
		var want := atan2(pull.dot(nv), -pull.y)
		if not k.begins_with("F"):
			want += tail_kick
		var side: String = "R" if k.ends_with("R") else "L"
		var td: Vector3 = thigh_dir[side]
		var need := atan2(td.dot(nv), -td.y)
		var front: bool = k.begins_with("F")
		var lo: float = maxf(0.0, need + (0.16 if front else 0.05)) if need > 0.08 else 0.0
		if not front:
			# the other leg can kick back into a rear tail too
			var od: Vector3 = thigh_dir["L" if side == "R" else "R"]
			lo = maxf(lo, (atan2(od.dot(nv), -od.y) - 0.25))
		var tgt: float = clampf(want, lo, 1.75)
		var s1 := _spring(st[0], st[1], tgt, 2.3, 0.5, dt)
		st[0] = s1.x
		st[1] = s1.y
		if st[0] < lo:
			st[0] = lo
			st[1] = maxf(st[1], 0.0)
		var cum: float = st[0]
		var swing: float = st[1]       # how fast the cloth above this link is turning
		var ph := float(TAILS.find(k)) * 1.9
		for j in range(1, TAIL_LINKS):
			var f := float(j) / float(TAIL_LINKS - 1)
			# cloth hangs: the further down, the more of gravity and the less of the wind it keeps
			var hang := want * (1.0 - 0.22 * f) - (0.10 * f if front else 0.0)
			var flut := sin(t * (7.0 + mag * 2.0) + ph - f * 2.4) * (0.04 + 0.07 * f) * minf(mag, 1.6)
			# inertia: when the cloth above whips round, this link is left behind for a moment
			var tj: float = clampf((hang - cum) * 0.75, -0.55, 0.6) + flut - clampf(swing * 0.05, -0.45, 0.45)
			if front:
				tj = maxf(tj, -0.12 - 0.1 * f)       # do not fold back into the shin
			elif j == TAIL_LINKS - 1:
				tj += 0.16 * minf(mag, 1.6)          # the hem kicks up in the slipstream
			var sj := _spring(st[j * 2], st[j * 2 + 1], tj, 2.0 - 0.55 * f, 0.42 - 0.08 * f, dt)
			st[j * 2] = clampf(sj.x, -0.7, 0.95)
			st[j * 2 + 1] = sj.y
			cum += st[j * 2]
			swing += st[j * 2 + 1]
			L[links[j]] = Basis(axis, st[j * 2])
		var sw_t := clampf(atan2(pull.dot(axis), -pull.y) * 0.5, -0.45, 0.45)
		var sn := TAIL_LINKS * 2
		var s3 := _spring(st[sn], st[sn + 1], sw_t, 1.8, 0.45, dt)
		st[sn] = s3.x
		st[sn + 1] = s3.y
		L[links[0]] = Basis(axis, st[0]) * Basis(nv, -st[sn])

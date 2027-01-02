extends Node3D
## WATER hero: Sael, the Tide-Walker.
## "A ferry-pilgrim who stepped off the last drowned lighthouse and has followed the tide
##  ever since. Never hurries, never arrives late."
##
## The model is assets/characters/water/water.glb (built by tools/water_character_build.py with
## tools/hero_lib.py): named parts (torso, back, head, arms, legs, cloth, prop), each with its own
## ink hull, all skinned to one skeleton. Nothing is baked. Every frame this script
##   1. blends a handful of hand-written poses (idle, glide-run, rise, fall, swing, zip,
##      geyser spiral, slide, landing roll) into joint angles and foot targets,
##   2. solves the body with its own forward kinematics + two-bone leg IK,
##   3. simulates the coat skirt, tabard, sleeve tails, obi sashes and hood streamers as
##      point chains in world space (so they trail, lag and settle on their own),
##   4. writes all of it to the Skeleton3D.
## Skeleton space: +Y up, +Z is the character's FRONT, +X is their LEFT (the rig node is
## turned half a turn so the front ends up on the game's -Z).

const Style = preload("res://scripts/style/style.gd")
const Figure = preload("res://scripts/characters/figure.gd")
const Face = preload("res://scripts/characters/face.gd")
const Act = preload("res://scripts/characters/act.gd")
const Aim = preload("res://scripts/characters/aim.gd")
# A sleeping mask (scripts/characters/face.gd): the eyes are shut at rest and open, lit, when
# he works the water; in the Maelstrom they stand wide.
const FACE := {"rest_open": 0.0, "eye_min": 0.03, "eye_wide": 1.0, "eye_tilt": 13.0, "eye_look": Vector2(0.004, 0.002),
	# effort: the lids part (half). joy: open. the Maelstrom: stood wide (1.8 x the modelled eye, and slanted): the
	# one face that cannot be mistaken for the others.
	"expr": {"effort": {"open": 0.5, "tilt": 0.3}, "joy": {"open": 0.85, "tilt": -0.2}, "focus": {"open": 0.0}, "impact": {"open": 0.0},
		"ult": {"open": 1.8, "tilt": 1.0}}}
# Rendering pass options, see scripts/characters/figure.gd.
const FIGURE := {"shade": 1.3, "sat": 1.05, "lift": 0.2}
const GLB := "res://assets/characters/water/water.glb"
# Every colour and shading choice of the figure lives here. SHADE is found by a piece of the
# material's name in the model (Figure.dress). The linings are always in their own shadow and the
# camera looks straight up the coat on every swing: they keep a shallow shadow so they stay blue.
const SHADE_BASE := {"ao": 1.0, "cam_rim": 0.3, "cam_rim_color": Color(0.6, 0.85, 1.0)}
const SHADE := {
	"mask_pearl": {"shade": 0.5, "glow": 0.1},
	"lining": {"shade": 0.5},
	"accent": {"glow": 0.3, "gloss": 0.5, "gloss_size": 0.1},
	"pearl": {"glow": 0.15, "gloss": 0.8, "gloss_size": 0.1},
	"pearl_hot": {"glow": 0.95, "shade": 0.0},
	"eye_tide": {"glow": 0.95, "shade": 0.0, "ao": 0.0},
	"trim_foam": {"shade": 0.7},
	"wrap_foam": {"shade": 0.85, "soft": 0.07},
	"sash_tide": {"glow": 0.1},
	# what things are made of: heavy wool (soft steps, painted folds), leather (a broad sheen), old
	# iron (two hard tones, a worn edge), skin (warm where the light turns)
	"sash_tide_cloth": {"soft": 0.08, "glow": 0.03, "paint_depth": 1.0, "variation": 1.1},
	"robe_cobalt": {"soft": 0.08, "paint_depth": 1.0, "variation": 1.1},
	"hood_deep": {"soft": 0.08},
	"hood_deep_cloth": {"soft": 0.08, "paint_depth": 1.0, "rim": 0.25},
	"hood_deep_iron": {"bands": 2, "soft": 0.014, "metal": 0.8, "gloss": 0.55, "gloss_size": 0.08, "edge_light": 0.5,
		"gloss_color": Color(0.8, 0.92, 1.0)},
	"under_navy": {"soft": 0.06},
	"under_navy_leather": {"sheen": 0.18, "gloss": 0.15, "gloss_size": 0.2, "gloss_color": Color(0.7, 0.84, 1.0), "variation": 0.9},
	"skin": {"terminator": 0.35, "soft": 0.06},
}

# ---- pose vector layout
const RX := 0; const RY := 1; const RZ := 2          # root offset (m)
const RPITCH := 3; const RROLL := 4; const RYAW := 5   # root rotation
const SPITCH := 6; const SROLL := 7; const SYAW := 8   # spine (torso relative to pelvis)
const HPITCH := 9; const HROLL := 10; const HYAW := 11 # head
const LEGF := 12                                       # 0 = feet in world (planted), 1 = feet ride with the pelvis
const SIDE := 13                                       # start of the per-side blocks
const A_SW := 0; const A_AB := 1; const A_TW := 2; const ELB := 3; const WR := 4
const F_X := 5; const F_Y := 6; const F_Z := 7; const F_P := 8
const BLOCK := 9
const NP := SIDE + BLOCK * 2

# ---- tuning
const CLOTH_GRAVITY := 15.0
const KINDS := {
	# Pass 3 (owner: "too much flapping"): the robe is heavy wet cloth. It trails, lags and settles;
	# it does not ripple. Skins read and override these per chain (ch.k), so the key names stay.
	# stiff: spring toward the tailored shape per link (1/s^2). wind: drag from moving through air
	# (up to wind_max, m/s^2: how flat it streams at speed). damp: how fast a swing dies (1/s; about
	# 12 is one soft overshoot for these lengths). bend: keeps a chain straight (adds whip: keep low).
	# flut: quick travelling ripple (0 = none). sway: slow drift at rest (m/s^2 at the tip).
	"skirt":  {"stiff": [1800.0, 650.0, 240.0], "wind": 0.9, "wind_max": 15.0, "damp": 14.0, "col": "lower", "grav": 1.15, "bend": 0.0, "flut": 0.0, "sway": 0.0},
	"tabard": {"stiff": [900.0, 300.0, 120.0], "wind": 0.7, "wind_max": 14.0, "damp": 18.0, "col": "lower", "grav": 1.2, "bend": 1.5, "flut": 0.0, "sway": 0.0},
	# (the tail keeps its cut only at the sleeve; below that it is weight on a string, so it hangs
	# plumb from a bent arm instead of holding the arm's angle and wrapping the hand)
	"tail":   {"stiff": [900.0, 90.0, 24.0, 12.0], "wind": 0.8, "wind_max": 30.0, "damp": 16.0, "col": "arms", "grav": 1.5, "bend": 2.0, "flut": 0.0, "sway": 0.8},
	"obi":    {"stiff": [900.0, 120.0, 36.0, 18.0, 12.0, 10.0], "wind": 0.8, "wind_max": 36.0, "damp": 16.0, "col": "back", "grav": 1.3, "bend": 2.5, "flut": 0.0, "sway": 2.2},
	"hood":   {"stiff": [600.0, 70.0, 24.0, 12.0, 8.0, 6.0], "wind": 0.8, "wind_max": 36.0, "damp": 16.0, "col": "upper", "grav": 1.2, "bend": 2.0, "flut": 0.0, "sway": 2.2},
}
# Ribbons used to roll along their length all the time; now only this much (0 = they lie flat).
const RIBBON_ROLL := 0.0
# Fastest a piece of cloth may move against the thing it hangs from (m/s). A crash from 50 m/s to
# nothing used to leave the cloth with all of that speed: it went round its root like a bolas.
const CLOTH_VMAX := 7.0
# Air holds cloth harder the faster she goes: extra damping per m/s of her speed (1/s per m/s). At
# 40 m/s the long pieces lie along the wind and stay there instead of circling it.
const CLOTH_AIR := 0.7
# [from, to (m/s^2), share]: how much of a sudden change of her speed the cloth simply goes along with.
const CLOTH_KICK := [40.0, 160.0, 0.88]

var player
var rig: Node3D
var skel: Skeleton3D
var ready_ok := false

# skeleton data
var bi := {}
var parent := PackedInt32Array()
var rest: Array[Transform3D] = []
var rest_inv: Array[Transform3D] = []
var G: Array[Transform3D] = []
var acc: Array[Basis] = []
var order := PackedInt32Array()
var driven := PackedByteArray()

var b_pelvis := -1
var b_torso := -1
var b_head := -1
var b_ua := [-1, -1]
var b_fa := [-1, -1]
var b_hand := [-1, -1]
var b_thigh := [-1, -1]
var b_shin := [-1, -1]
var b_foot := [-1, -1]
var len_thigh := 0.43
var len_shin := 0.4

# cloth
var chains: Array = []
var skirt_links: Array = []    # [chain a, chain b, level, rest length]
var cloth_ready := false
var flutter := 0.0
var cloth_bv := Vector3.ZERO
var prev_xf := Transform3D.IDENTITY
var pel_w := Transform3D.IDENTITY      # pelvis in the world at the end of the last cloth step
var col_sets := {}

# animation state
var xf := Transform3D.IDENTITY         # skeleton -> world this frame
var t := 0.0
var run_phase := 0.0
var w := {"ground": 1.0, "air": 0.0, "swing": 0.0, "zip": 0.0, "geyser": 0.0, "slide": 0.0}
var run_w := 0.0
var rise_w := 0.5
var prev_vel := Vector3.ZERO
var prev_on_floor := true
var prev_since := 99.0
var accel_s := Vector3.ZERO
var up_x := Vector3.UP                 # spring-lagged body "up" (world)
var up_v := Vector3.ZERO
var crouch := 0.0
var crouch_v := 0.0
var roll_t := 1.0
var geyser_t := 9.0
var cast_side := 1                     # 0 = left hand, 1 = right hand
var aim_w := [0.0, 0.0]
var aim_dir := Vector3.UP              # world direction the casting arm reaches along (smoothed)
var prev_mode := ""
var hand_world := Vector3.ZERO
var have_hand := false
var face: Face
var floor_gap := 0.0
# acting (scripts/characters/act.gd): wind-up, strike, follow-through for the three abilities and the
# ultimate; a second beat for every haul of the ultimate's arms; the idle weight shift
var gun := Aim.new()                  # the pistol mode's aiming pose (scripts/characters/aim.gd)
var act := Act.new()
var act_haul := Act.new()
var ult_w := 0.0                       # the ultimate is running (eased)
var grip_w := 0.0                      # she is being hauled (eased)
var guard_w := 0.0
var prev_grip := 0.0
var haul_side := 1
var squash := 1.0


# ================================================================= setup

static func load_glb(path: String) -> Node3D:
	return Figure.load_glb(path)


func setup(p) -> void:
	player = p
	var scene := load_glb(GLB)
	if scene == null:
		push_warning("water_character: could not load " + GLB)
		_fallback()
		return
	rig = Node3D.new()
	rig.position = Vector3(0, -0.9, 0)
	rig.rotation.y = PI
	add_child(rig)
	rig.add_child(scene)
	var found := scene.find_children("*", "Skeleton3D", true, false)
	if found.is_empty():
		_fallback()
		return
	skel = found[0]
	for a in scene.find_children("*", "AnimationPlayer", true, false):
		a.queue_free()
	_restyle(scene)
	Figure.apply(scene, FIGURE)
	_read_skeleton()
	_build_chains()
	face = Face.new(skel, FACE)
	# calm: he winds up a little longer than the others and follows through for longer
	act.times = {"swing": {"antic": 0.11}, "zip": {"antic": 0.10}, "geyser": {"antic": 0.10, "power": 1.15}, "ult": {"antic": 0.22, "power": 1.2}}
	ready_ok = b_pelvis >= 0
	if ready_ok:
		_pose_body(_pose_idle(), 0.0)
		_write_bones()


func _fallback() -> void:
	var mi := MeshInstance3D.new()
	var cm := CapsuleMesh.new()
	cm.radius = 0.35
	cm.height = 1.8
	mi.mesh = cm
	mi.material_override = Style.wash(Color(0.1, 0.3, 0.8))
	add_child(mi)


func _restyle(root: Node) -> void:
	Figure.dress(root, SHADE, SHADE_BASE)
	for n in root.find_children("*", "MeshInstance3D", true, false):
		(n as MeshInstance3D).extra_cull_margin = 4.0     # sashes trail far outside the rest-pose bounds


func _read_skeleton() -> void:
	var n := skel.get_bone_count()
	parent.resize(n)
	rest.resize(n)
	rest_inv.resize(n)
	G.resize(n)
	acc.resize(n)
	driven.resize(n)
	var depth := []
	for i in n:
		bi[skel.get_bone_name(i)] = i
		parent[i] = skel.get_bone_parent(i)
		rest[i] = skel.get_bone_global_rest(i)
		rest[i].basis = rest[i].basis.orthonormalized()
		rest_inv[i] = rest[i].affine_inverse()
		G[i] = rest[i]
		acc[i] = Basis.IDENTITY
		driven[i] = 0
		var d := 0
		var q := parent[i]
		while q >= 0:
			d += 1
			q = skel.get_bone_parent(q)
		depth.append([d, i])
	depth.sort()
	for e in depth:
		order.append(e[1])
	b_pelvis = bi.get("pelvis", -1)
	b_torso = bi.get("torso", -1)
	b_head = bi.get("head", -1)
	var sfx := ["_L", "_R"]
	for s in 2:
		b_ua[s] = bi.get("upperarm" + sfx[s], -1)
		b_fa[s] = bi.get("forearm" + sfx[s], -1)
		b_hand[s] = bi.get("hand" + sfx[s], -1)
		b_thigh[s] = bi.get("thigh" + sfx[s], -1)
		b_shin[s] = bi.get("shin" + sfx[s], -1)
		b_foot[s] = bi.get("foot" + sfx[s], -1)
	for b in [b_pelvis, b_torso, b_head]:
		if b < 0:
			b_pelvis = -1
			return
		driven[b] = 1
	for s in 2:
		for b in [b_ua[s], b_fa[s], b_hand[s], b_thigh[s], b_shin[s], b_foot[s]]:
			if b < 0:
				b_pelvis = -1
				return
			driven[b] = 1
	len_thigh = rest[b_thigh[0]].origin.distance_to(rest[b_shin[0]].origin)
	len_shin = rest[b_shin[0]].origin.distance_to(rest[b_foot[0]].origin)


func _build_chains() -> void:
	# chains are bones named c_<name>_<i>, ending in c_<name>_end
	var names := {}
	for bn in bi:
		var s: String = bn
		if s.begins_with("c_") and s.ends_with("_end"):
			names[s.substr(2, s.length() - 6)] = true
	var keys := names.keys()
	keys.sort()
	for nm in keys:
		var bones := PackedInt32Array()
		var i := 0
		while bi.has("c_%s_%d" % [nm, i]):
			bones.append(bi["c_%s_%d" % [nm, i]])
			i += 1
		if bones.is_empty():
			continue
		var kind := "obi"
		for k in KINDS:
			if nm.begins_with(k):
				kind = k
		var anchor := parent[bones[0]]
		var pts := PackedVector3Array()
		for b in bones:
			pts.append(rest[b].origin)
		pts.append(rest[bi["c_%s_end" % nm]].origin)
		var local := PackedVector3Array()
		var lens := PackedFloat32Array()
		for j in pts.size():
			local.append(rest_inv[anchor] * pts[j])
			if j > 0:
				lens.append(pts[j].distance_to(pts[j - 1]))
		var ch := {
			"name": nm, "kind": kind, "bones": bones, "anchor": anchor, "local": local, "len": lens,
			"pos": PackedVector3Array(), "vel": PackedVector3Array(), "k": KINDS[kind],
			"phase": float(chains.size()) * 1.7, "ribbon": kind == "obi" or kind == "hood",
		}
		ch.pos.resize(pts.size())
		ch.vel.resize(pts.size())
		for b in bones:
			driven[b] = 1
		chains.append(ch)
	# sideways links between neighbouring skirt chains keep the coat one piece
	var sk := []
	for ch in chains:
		if ch.kind == "skirt":
			sk.append(ch)
	for j in sk.size() - 1:
		var a: Dictionary = sk[j]
		var b: Dictionary = sk[j + 1]
		for lv in range(1, mini(a.local.size(), b.local.size())):
			var d: float = (rest[a.anchor] * a.local[lv]).distance_to(rest[b.anchor] * b.local[lv])
			skirt_links.append([a, b, lv, d])


# ================================================================= poses

func _zero() -> PackedFloat32Array:
	var p := PackedFloat32Array()
	p.resize(NP)
	p.fill(0.0)
	return p


func _arm(p: PackedFloat32Array, s: int, sw: float, ab: float, elb: float, tw := 0.0, wr := 0.0) -> void:
	var o := SIDE + BLOCK * s
	p[o + A_SW] = sw
	p[o + A_AB] = ab
	p[o + ELB] = elb
	p[o + A_TW] = tw
	p[o + WR] = wr


func _foot(p: PackedFloat32Array, s: int, x: float, y: float, z: float, pitch: float) -> void:
	var o := SIDE + BLOCK * s
	p[o + F_X] = x
	p[o + F_Y] = y
	p[o + F_Z] = z
	p[o + F_P] = pitch


func _pose_idle() -> PackedFloat32Array:
	var p := _zero()
	var s1 := sin(t * 0.62)           # slow tidal sway
	var br := sin(t * 1.25)           # breath
	p[RX] = 0.016 * s1
	p[RY] = -0.012 + 0.005 * br
	p[RROLL] = -0.018 * s1
	p[SROLL] = 0.030 * s1
	p[SPITCH] = 0.02 + 0.012 * br
	p[SYAW] = 0.03 * sin(t * 0.41)
	p[HROLL] = -0.035 * sin(t * 0.62 + 0.6)
	p[HPITCH] = 0.03 - 0.01 * br
	# hands rest low and a little forward, hidden in the sleeves
	_arm(p, 0, 0.16 + 0.02 * br, -0.23 + 0.015 * s1, 0.34, 0.0, 0.1)
	_arm(p, 1, 0.20 + 0.02 * br, -0.23 - 0.015 * s1, 0.40, 0.0, 0.1)
	_foot(p, 0, 0.015, 0.0, 0.03, 0.0)
	_foot(p, 1, 0.010, 0.0, -0.04, 0.0)
	return p


func _pose_run(speed: float) -> PackedFloat32Array:
	var p := _zero()
	var k := clampf(speed / 9.0, 0.0, 1.8)
	var k1 := minf(k, 1.0)
	var ph := run_phase
	var lean := 0.06 + 0.16 * minf(k, 1.5)
	p[RPITCH] = lean
	p[RY] = -(0.015 + 0.03 * k1) + 0.022 * k1 * cos(2.0 * ph + 0.7)
	p[RYAW] = -0.10 * k1 * sin(ph)
	p[RROLL] = 0.03 * k1 * sin(ph)
	p[SYAW] = 0.17 * k1 * sin(ph)
	p[SPITCH] = 0.05
	p[HYAW] = -0.07 * k1 * sin(ph)
	p[HPITCH] = -lean * 0.85
	# gliding run: the arms trail back and low so the sleeves stream; only a small counter-swing
	for s in 2:
		var sg := 1.0 if s == 0 else -1.0
		var sw := -0.42 * k1 - 0.16 * k1 * sg * sin(ph) + 0.12 * (1.0 - k1)
		_arm(p, s, sw, 0.02 + 0.22 * k1, 0.30 + 0.10 * k1, 0.0, 0.25)
	var period := _run_period(speed)
	var stance := clampf(0.72 / maxf(speed * period, 0.01), 0.14, 0.5)
	var half := minf(speed * stance * period * 0.5, 0.40)
	var lift := 0.07 + 0.17 * k1
	for s in 2:
		var c := fposmod(ph / TAU + (0.0 if s == 0 else 0.5), 1.0)
		var z: float
		var y := 0.0
		var pitch: float
		if c < stance:
			var u := c / stance
			z = half * (1.0 - 2.0 * u)
			pitch = lerpf(-0.22, 0.45, u) * k1
		else:
			var u2 := (c - stance) / (1.0 - stance)
			var e := u2 * u2 * (3.0 - 2.0 * u2)
			z = half * (-1.0 + 2.0 * e)
			y = lift * pow(sin(PI * u2), 0.75) + 0.10 * k1 * sin(PI * minf(1.0, u2 * 1.8)) * (1.0 - u2)
			pitch = lerpf(0.85, -0.22, e) * k1
		_foot(p, s, 0.0, y, z + 0.04 * k1, pitch)
	return p


func _run_period(speed: float) -> float:
	return lerpf(0.95, 0.60, clampf(speed / 10.0, 0.0, 1.0))


func _pose_rise() -> PackedFloat32Array:
	var p := _zero()
	p[RPITCH] = 0.06
	p[SPITCH] = -0.08
	p[HPITCH] = -0.10
	p[LEGF] = 1.0
	_arm(p, 0, -0.35, 0.30, 0.25, 0.0, 0.3)
	_arm(p, 1, -0.20, 0.42, 0.20, 0.0, 0.3)
	_foot(p, 0, 0.0, 0.30, 0.20, 0.55)
	_foot(p, 1, 0.0, 0.03, -0.14, 0.80)
	return p


func _pose_fall() -> PackedFloat32Array:
	var p := _zero()
	var sway := sin(t * 2.3)
	p[RPITCH] = 0.10
	p[SPITCH] = 0.04
	p[HPITCH] = 0.16
	p[LEGF] = 1.0
	# arms float up and out, the sleeves act like a parachute
	_arm(p, 0, 0.18, 0.95 + 0.06 * sway, 0.40, 0.0, -0.2)
	_arm(p, 1, 0.10, 1.05 - 0.06 * sway, 0.34, 0.0, -0.2)
	_foot(p, 0, 0.02, 0.14, 0.12, 0.45)
	_foot(p, 1, 0.02, 0.07, -0.10, 0.55)
	return p


func _pose_swing(vel_s: Vector3) -> PackedFloat32Array:
	var p := _zero()
	var speed := vel_s.length()
	var asc := smoothstep(-7.0, 7.0, vel_s.y)            # 0 on the way down, 1 on the way up
	var tuck := (1.0 - smoothstep(9.0, 20.0, speed)) * smoothstep(0.2, 0.8, asc)
	p[SPITCH] = lerpf(-0.16, 0.10, asc) + 0.25 * tuck
	p[HPITCH] = -0.22
	p[LEGF] = 1.0
	# legs trail on the way down, sweep through and kick forward on the way up, tuck at the top
	var z := lerpf(-0.42, 0.44, asc)
	var y := lerpf(0.10, 0.20, asc) + 0.26 * tuck
	_foot(p, 0, 0.01, y + 0.10, z + 0.16, lerpf(0.9, 0.2, asc))
	_foot(p, 1, 0.01, y, z - 0.14, lerpf(0.9, 0.3, asc))
	p[RPITCH] = lerpf(-0.30, 0.25, asc)        # arch back on the drop, pike forward on the rise
	# the free arm trails behind and out, like a counterweight
	for s in 2:
		_arm(p, s, lerpf(-0.85, -0.2, asc), 0.60, 0.35, 0.0, 0.3)
	return p


func _pose_zip() -> PackedFloat32Array:
	var p := _zero()
	p[SPITCH] = -0.06
	p[HPITCH] = -0.55
	p[LEGF] = 1.0
	_arm(p, 0, 0.0, 2.6, 0.1)
	_arm(p, 1, 0.0, 2.6, 0.1)
	_foot(p, 0, -0.03, 0.03, -0.03, 1.0)
	_foot(p, 1, -0.03, 0.00, -0.10, 1.0)
	return p


func _pose_geyser() -> PackedFloat32Array:
	var p := _zero()
	p[SPITCH] = -0.12
	p[HPITCH] = -0.28
	p[SROLL] = 0.10
	p[LEGF] = 1.0
	_arm(p, 0, 0.30, 2.45, 0.95, 0.0, -0.4)      # one hand high
	_arm(p, 1, 0.75, 0.35, 1.05, 0.0, 0.3)      # one low and behind: a spiral
	_foot(p, 0, 0.0, 0.34, 0.18, 0.7)
	_foot(p, 1, 0.0, 0.02, -0.08, 1.0)
	return p


func _pose_slide() -> PackedFloat32Array:
	var p := _zero()
	p[RY] = -0.40
	p[RPITCH] = -0.42
	p[SPITCH] = 0.30
	p[HPITCH] = 0.15
	_arm(p, 0, -0.45, 0.55, 0.3)
	_arm(p, 1, -0.30, 0.70, 0.3)
	_foot(p, 0, 0.03, 0.0, 0.52, -0.25)
	_foot(p, 1, 0.06, 0.0, 0.16, 0.0)
	return p


func _pose_tuck() -> PackedFloat32Array:
	var p := _zero()
	p[RY] = -0.36
	p[SPITCH] = 0.65
	p[HPITCH] = 0.5
	p[LEGF] = 1.0
	_arm(p, 0, 0.75, 0.25, 1.5)
	_arm(p, 1, 0.75, 0.25, 1.5)
	_foot(p, 0, 0.02, 0.40, 0.14, 0.2)
	_foot(p, 1, 0.02, 0.38, 0.08, 0.2)
	return p


static func _mix(a: PackedFloat32Array, b: PackedFloat32Array, k: float) -> PackedFloat32Array:
	if k <= 0.0:
		return a
	if k >= 1.0:
		return b
	var o := PackedFloat32Array()
	o.resize(a.size())
	for i in a.size():
		o[i] = a[i] + (b[i] - a[i]) * k
	return o


static func _add(into: PackedFloat32Array, b: PackedFloat32Array, k: float) -> void:
	if k <= 0.0001:
		return
	for i in into.size():
		into[i] += b[i] * k


static func _ease(x: float, target: float, halflife: float, dt: float) -> float:
	return lerpf(x, target, 1.0 - exp(-0.6931 * dt / maxf(halflife, 0.0001)))


# ================================================================= per frame

func animate(delta: float, state: Dictionary) -> void:
	if not ready_ok:
		return
	var dt := clampf(delta, 0.0001, 0.05)
	t += dt
	gun.step(dt, self, state.get("aim", -global_basis.z))
	xf = skel.get_global_transform_interpolated()
	var inv_b := xf.basis.inverse()

	var vel: Vector3 = state.get("velocity", Vector3.ZERO)
	var on_floor: bool = state.get("on_floor", true)
	var mode: String = state.get("mode", "")
	var target: Vector3 = state.get("target", Vector3.ZERO)
	var since: float = state.get("since_cast", 99.0)
	var sliding: bool = state.get("sliding", false)
	var aim: Vector3 = state.get("aim", -xf.basis.z)
	var vel_s := inv_b * vel
	var hspeed := Vector2(vel.x, vel.z).length()

	# ---- events
	geyser_t += dt
	if mode == "" and ((since < prev_since - 0.01 and vel.y > 6.0) or (vel.y > 15.0 and vel.y - prev_vel.y > 7.0)):
		geyser_t = 0.0
	prev_since = since
	if on_floor and not prev_on_floor:
		var impact := -prev_vel.y
		if impact > 4.0:
			crouch_v -= clampf(impact * 0.16, 0.6, 3.2)
		if impact > 13.0 and hspeed > 6.0 and mode == "" and not sliding:
			roll_t = 0.0
	if mode != prev_mode:
		if mode == "swing":
			cast_side = 0 if gun.holding() or (inv_b * (target - xf.origin)).x >= 0.0 else 1      # (the right hand has the gun)
	prev_mode = mode
	prev_on_floor = on_floor

	# ---- which pose family is active
	var geyser_on := geyser_t < 0.95 and mode == "" and not on_floor and vel.y > 0.5
	var want := {"ground": 0.0, "air": 0.0, "swing": 0.0, "zip": 0.0, "geyser": 0.0, "slide": 0.0}
	if mode == "swing":
		want.swing = 1.0
	elif mode == "zip":
		want.zip = 1.0
	elif geyser_on:
		want.geyser = 1.0
	elif on_floor:
		if sliding:
			want.slide = 1.0
		else:
			want.ground = 1.0
	else:
		want.air = 1.0
	var total := 0.0
	for k in w:
		w[k] = _ease(w[k], want[k], 0.075, dt)
		total += w[k]
	for k in w:
		w[k] /= total
	run_w = _ease(run_w, smoothstep(0.4, 3.5, hspeed), 0.09, dt)
	rise_w = _ease(rise_w, smoothstep(-4.0, 4.0, vel.y), 0.10, dt)
	run_phase = fposmod(run_phase + TAU * dt / _run_period(hspeed) * (0.35 + 0.65 * smoothstep(0.0, 4.0, hspeed)), TAU)

	# ---- blend
	var p := _zero()
	if w.ground > 0.001:
		_add(p, _mix(_pose_idle(), _pose_run(hspeed), run_w), w.ground)
	if w.air > 0.001:
		_add(p, _mix(_pose_fall(), _pose_rise(), rise_w), w.air)
	if w.swing > 0.001:
		_add(p, _pose_swing(vel_s), w.swing)
	if w.zip > 0.001:
		_add(p, _pose_zip(), w.zip)
	if w.geyser > 0.001:
		_add(p, _pose_geyser(), w.geyser)
	if w.slide > 0.001:
		_add(p, _pose_slide(), w.slide)

	# ---- landing: a soft dip, or a forward roll when coming in hard and fast
	var ck := 120.0
	crouch_v += (-crouch * ck - crouch_v * 2.0 * 0.75 * sqrt(ck)) * dt
	crouch += crouch_v * dt
	crouch = clampf(crouch, -0.42, 0.06)
	p[RY] += crouch * (1.0 - p[LEGF])
	p[SPITCH] += -crouch * 0.9
	p[HPITCH] += crouch * 0.4
	for s in 2:
		p[SIDE + BLOCK * s + A_AB] += -crouch * 0.9
		p[SIDE + BLOCK * s + A_SW] += -crouch * 0.8
	var roll_pitch := 0.0
	if roll_t < 1.0:
		roll_t = minf(1.0, roll_t + dt / 0.52)
		if not on_floor or mode != "":
			roll_t = 1.0
		var e := roll_t * roll_t * (3.0 - 2.0 * roll_t)
		roll_pitch = TAU * e
		p = _mix(p, _pose_tuck(), sin(PI * roll_t))

	_acting(p, dt, state, on_floor and not sliding and hspeed < 0.5 and mode == "", geyser_on, vel)

	# ---- lean into acceleration (follow-through for the whole body)
	var a_world := (vel - prev_vel) / dt
	var vel_before := prev_vel
	prev_vel = vel
	var a_s := inv_b * Vector3(a_world.x, 0.0, a_world.z)
	a_s = a_s.limit_length(40.0)
	accel_s = accel_s.lerp(a_s, 1.0 - exp(-0.6931 * dt / 0.14))
	var lean_k: float = w.ground * 1.0 + w.air * 0.6
	p[RROLL] += clampf(-accel_s.x * 0.010, -0.28, 0.28) * lean_k
	p[RPITCH] += clampf(accel_s.z * 0.007, -0.22, 0.22) * lean_k

	# ---- head follows the camera a little
	var aim_s := inv_b * aim
	var look: float = (1.0 - w.zip) * (1.0 - sin(PI * roll_t))
	p[HYAW] += clampf(atan2(aim_s.x, aim_s.z), -0.9, 0.9) * 0.55 * look * (1.0 if aim_s.z > -0.2 else 0.0)
	p[HPITCH] += clampf(-asin(clampf(aim_s.y, -1.0, 1.0)), -0.6, 0.6) * 0.35 * look

	# ---- body hangs from / streams toward the anchor: lagged like a pendulum
	var to_anchor := target - (xf.origin + Vector3(0, 1.3, 0))
	var want_up := Vector3.UP
	var dir := Vector3.UP
	if to_anchor.length() > 0.5:
		dir = to_anchor.normalized()
	if w.swing + w.zip > 0.001:
		want_up = Vector3.UP.lerp(dir, w.swing * 0.72 + w.zip * 0.94).normalized()
	if ult_w > 0.01 and vel.length() > 6.0 and not on_floor:
		# the Eight Arms: she lies along her way when she is hauled, half way when she coasts
		want_up = want_up.lerp(vel.normalized(), ult_w * smoothstep(10.0, 38.0, vel.length()) * (0.38 + 0.3 * grip_w)).normalized()
	var f := 2.1 if mode != "zip" else 3.2
	var kk := pow(TAU * f, 2.0)
	var cc := 2.0 * 0.6 * TAU * f
	up_v += ((want_up - up_x) * kk - up_v * cc) * dt
	up_x += up_v * dt
	if up_x.length() < 0.2:
		up_x = Vector3.UP
	up_x = up_x.normalized()
	var up_s := (inv_b * up_x).normalized()
	var tilt := Basis.IDENTITY
	if up_s.dot(Vector3.UP) < 0.99999:
		tilt = Basis(_arc(Vector3.UP, up_s))

	# geyser: two rising turns that ease out
	var spin := 0.0
	if geyser_t < 1.0:
		var g := geyser_t / 1.0
		spin = TAU * 2.0 * (1.0 - pow(1.0 - g, 2.2))
	p[RYAW] += spin

	# ---- pistol mode: the chest and the eyes onto the line of fire (the arm just below). The pistol
	# is in the casting hand; on a rope that hand is holding it, so there only the body turns.
	var gw: float = gun.k * (1.0 - 0.6 * ult_w) * (1.0 - sin(PI * roll_t))
	if gw > 0.002:
		var gun_s := inv_b.orthonormalized() * gun.dir
		var gy := atan2(gun_s.x, gun_s.z) * smoothstep(0.05, 0.3, Vector2(gun_s.x, gun_s.z).length())
		var tw := clampf(gy * 0.4, -0.5, 0.5) + (0.25 if cast_side == 1 else -0.25)
		if gun.holding():
			tw = gun.twist(Vector3(-gun_s.x, gun_s.y, -gun_s.z))      # (this skeleton faces +z)
		p[SYAW] += tw * gw
		p[HYAW] += (clampf(gy, -1.2, 1.2) * 0.45 - tw) * gw
		p[HPITCH] += clampf(-asin(clampf(gun_s.y, -1.0, 1.0)), -0.6, 0.6) * 0.4 * gw

	# ---- casting arm reaches along the tendril
	var want_aim := [0.0, 0.0]
	if mode == "swing":
		want_aim[cast_side] = 1.0
	elif mode == "zip":
		want_aim = [1.0, 1.0]
	var haul_k := clampf(act_haul.strike, 0.0, 1.0) * ult_w * (1.0 - guard_w)
	if haul_k > 0.01 and mode == "":
		want_aim[haul_side] = 0.9 * haul_k
		aim_dir = aim_dir.lerp(aim.normalized(), 1.0 - exp(-0.6931 * dt / 0.05)).normalized()
	for s in 2:
		aim_w[s] = _ease(aim_w[s], want_aim[s], 0.06, dt)
	if mode != "":
		aim_dir = aim_dir.lerp(dir, 1.0 - exp(-0.6931 * dt / 0.05)).normalized()
	elif gw > 0.002 and not gun.holding():
		aim_w[cast_side] = maxf(aim_w[cast_side], gw)
		aim_dir = gun.dir
	var aim_dir_s := (inv_b * aim_dir).normalized()

	_pose_body(p, roll_pitch, tilt, aim_dir_s)
	floor_gap = 0.0 if on_floor else Figure.floor_gap(player, -0.9, 2.0)
	_cloth(dt, on_floor, vel, vel_before)
	_write_bones()
	_floor_guard(on_floor)
	gun.sleeve = 0.62                     # the wide sleeves would swallow the gun
	gun.hold(dt, self, skel, state, 0 if mode != "" else -1)
	if face != null:
		# hands: soft and cupped at rest, the casting hand thrown open, both closed on the rope
		var hp := [null, null]
		for s in 2:
			var cast_k: float = aim_w[s]
			var hold: float = w["swing"] * cast_k
			hp[s] = {"grip": hold * 1.5, "splay": cast_k * (1.0 - w["swing"]) * 1.5 + w["geyser"], "fist": run_w * 0.35,
					"cup": maxf(0.0, 1.0 - cast_k - run_w * 0.35) + 0.001}
		if gw > 0.4:
			hp[1 if gun.holding() else cast_side] = [34.0, 82.0, 40.0]
		if gun.hands[0] > 0.5:
			hp[0] = gun.left_grip
		face.hands(hp[1], hp[0])
		face.update(dt, state, {"effort": clampf(maxf(aim_w[0], aim_w[1]) + w["geyser"], 0.0, 1.0) * (1.0 - ult_w), "ult": ult_w})
	prev_xf = xf
	hand_world = xf * (G[b_hand[cast_side]] * Vector3(0, 0.085, 0))
	have_hand = true


## Acting: what the body adds on top of the blended pose. Everything here is read from the anim
## state, so another player's Sael acts the same. Nothing here changes how anything plays.
func _acting(p: PackedFloat32Array, dt: float, state: Dictionary, idle: bool, geyser_on: bool, vel: Vector3) -> void:
	var mode: String = state.get("mode", "")
	var ult_on: bool = str(state.get("ult", "")) == "water"
	var key := ""
	if mode == "swing" or mode == "zip":
		key = mode
	elif geyser_on:
		key = "geyser"
	elif ult_on:
		key = "ult"
	act.update(dt, key, idle)
	ult_w = _ease(ult_w, 1.0 if ult_on else 0.0, 0.12, dt)
	var grip := float(state.get("ult_grip", 0.0)) if ult_on else 0.0
	grip_w = _ease(grip_w, grip, 0.07, dt)
	guard_w = _ease(guard_w, 1.0 if (ult_on and bool(state.get("ult_guard", false))) else 0.0, 0.07, dt)
	if grip > 0.12 and prev_grip <= 0.12:
		haul_side = 1 - haul_side
		act_haul.pulse("haul", 0.09, 1.0, 0.32)
	prev_grip = grip
	act_haul.update(dt, "", false)
	var L := SIDE
	var R := SIDE + BLOCK

	# ---- idle: the weight sits on one leg and moves over every few seconds; the robe hides the knee,
	# so it is the hip line, the shoulder line against it and the free foot that show it
	var sh: float = act.shift * w.ground * (1.0 - run_w)
	if absf(sh) > 0.002:
		p[RX] += -0.034 * sh
		p[RY] += -0.014 * absf(sh)
		p[RROLL] += -0.055 * sh
		p[SROLL] += 0.095 * sh
		p[SYAW] += 0.06 * sh
		p[HROLL] += -0.03 * sh
		p[HYAW] += -0.05 * sh
		var free := L if sh > 0.0 else R          # + = weight on his right: the left foot is free
		p[free + F_Z] += 0.06 * absf(sh)
		p[free + F_X] += 0.02 * absf(sh)
		p[free + F_P] += 0.16 * absf(sh)
		p[free + A_AB] += 0.05 * absf(sh)
		p[(R if free == L else L) + A_SW] += -0.05 * absf(sh)

	var A := act.antic
	var S := act.strike
	var O := S - clampf(S, 0.0, 1.0)            # the part past the pose (and the dip under it after)
	var F := act.follow
	var cs := 1.0 if cast_side == 0 else -1.0   # + = the left hand casts
	var c := L if cast_side == 0 else R
	var o := R if cast_side == 0 else L
	match act.key:
		"swing":
			# wind-up: the casting shoulder draws back and down, the body sinks and coils away
			p[RY] += -0.07 * A
			p[SPITCH] += 0.20 * A
			p[SYAW] += -cs * 0.50 * A
			p[RROLL] += -cs * 0.08 * A
			p[HYAW] += cs * 0.25 * A
			p[c + A_SW] += -0.95 * A
			p[c + ELB] += 0.9 * A
			p[o + A_SW] += 0.45 * A
			p[o + A_AB] += 0.25 * A
			# the rope takes: the chest is pulled through past the pose, legs and free arm left behind
			p[SYAW] += cs * 0.55 * O
			p[SPITCH] += -0.45 * O
			p[o + A_SW] += -0.8 * O
			p[o + A_AB] += 0.5 * O
			p[L + F_Z] += -0.22 * O
			p[R + F_Z] += -0.22 * O
			# let go: the chest opens, both arms sweep up and out, knees come up, then all of it settles
			p[SPITCH] += -0.26 * F
			p[RPITCH] += 0.16 * F
			p[HPITCH] += -0.12 * F
			for q in [L, R]:
				p[q + A_AB] += 0.75 * F
				p[q + A_SW] += 0.45 * F
				p[q + ELB] += -0.15 * F
				p[q + F_Y] += 0.12 * F
			p[SROLL] += cs * 0.12 * F
		"zip":
			# wind-up: gathers himself: hands to the chest, knees up, back rounded
			p[SPITCH] += 0.32 * A
			p[HPITCH] += 0.2 * A
			for q in [L, R]:
				p[q + A_AB] += -1.5 * A
				p[q + ELB] += 1.3 * A
				p[q + A_SW] += 0.5 * A
				p[q + F_Y] += 0.16 * A
				p[q + F_Z] += 0.1 * A
			# the line bites: he is drawn out long past the pose, toes pointed, one leg trailing
			p[SPITCH] += -0.30 * O
			p[HPITCH] += -0.25 * O
			p[L + F_Z] += -0.25 * O
			p[R + F_Z] += -0.12 * O
			p[L + F_Y] += -0.05 * O
			# arrival: the arms are thrown back and wide, the chest comes up, a knee tucks
			p[SPITCH] += -0.24 * F
			p[RPITCH] += -0.14 * F
			p[SROLL] += 0.10 * F
			for q in [L, R]:
				p[q + A_AB] += 0.85 * F
				p[q + A_SW] += -0.7 * F
			p[L + F_Y] += 0.2 * F
			p[L + F_Z] += 0.16 * F
		"geyser":
			# wind-up: folds down over the water before it throws him
			p[RY] += -0.12 * A
			p[SPITCH] += 0.38 * A
			p[HPITCH] += 0.25 * A
			for q in [L, R]:
				p[q + A_AB] += -0.7 * A
				p[q + ELB] += 0.5 * A
				p[q + F_Y] += 0.1 * A
			# thrown: the spiral opens further than it holds, the back arches
			p[SPITCH] += -0.40 * O
			p[SROLL] += 0.25 * O
			p[L + A_AB] += 0.5 * O
			p[R + A_AB] += 0.8 * O
			p[R + ELB] += -0.6 * O
			p[L + F_Y] += 0.15 * O
			# the top of it: arms float out level, the chest stays open, legs hang long
			p[SPITCH] += -0.20 * F
			p[HPITCH] += -0.15 * F
			for q in [L, R]:
				p[q + A_AB] += 0.9 * F
				p[q + ELB] += -0.2 * F
				p[q + F_Y] += -0.05 * F
		"ult":
			# the Eight Arms come out of his back. Wind-up: he bows right over, arms crossed on the chest.
			p[RY] += -0.16 * A * (1.0 - p[LEGF])
			p[SPITCH] += 0.55 * A
			p[HPITCH] += 0.40 * A
			for q in [L, R]:
				p[q + A_SW] += 0.75 * A
				p[q + A_AB] += -0.45 * A
				p[q + ELB] += 1.35 * A
			# ... then he is thrown open: chest and head up, arms wide and back, and he holds it
			p[SPITCH] += -0.16 * S - 0.55 * O
			p[HPITCH] += -0.10 * S - 0.30 * O
			p[RPITCH] += -0.25 * O
			for q in [L, R]:
				p[q + A_AB] += 0.50 * S + 1.1 * O
				p[q + A_SW] += -0.18 * S - 0.7 * O
				p[q + ELB] += 0.10 * S - 0.3 * O
				p[q + WR] += -0.3 * S
			# the end of it: the arms let go, he sags forward and gathers himself
			p[SPITCH] += 0.28 * F
			p[HPITCH] += 0.18 * F
			for q in [L, R]:
				p[q + A_AB] += -0.25 * F
				p[q + ELB] += 0.4 * F

	# ---- every haul of the ultimate: the throwing arm cocks back, is thrown along the line (it is
	# aimed in animate()), the other arm and the legs are left behind; then it rings out
	if ult_w > 0.01:
		var hA := act_haul.antic * ult_w
		var hS := act_haul.strike * ult_w
		var hO := (act_haul.strike - clampf(act_haul.strike, 0.0, 1.0)) * ult_w
		var hF := act_haul.follow * ult_w
		var hs := 1.0 if haul_side == 0 else -1.0
		var hc := L if haul_side == 0 else R
		var ho := R if haul_side == 0 else L
		p[hc + A_SW] += -1.0 * hA
		p[hc + ELB] += 0.9 * hA
		p[SYAW] += -hs * 0.5 * hA + hs * 0.35 * hS + hs * 0.5 * hO
		p[SPITCH] += 0.16 * hA - 0.12 * hS - 0.35 * hO + 0.2 * hF
		p[RPITCH] += -0.12 * hA + 0.10 * hS
		p[SROLL] += hs * 0.14 * hS
		p[ho + A_SW] += 0.3 * hA - 0.75 * hS - 0.5 * hO + 0.5 * hF
		p[ho + A_AB] += 0.25 * hS + 0.4 * hO
		p[hc + A_AB] += 0.5 * hF
		p[L + F_Z] += -0.16 * grip_w * ult_w - 0.2 * hO
		p[R + F_Z] += -0.10 * grip_w * ult_w - 0.2 * hO
		p[ho + F_Y] += 0.10 * hF
		# guard: both forearms crossed in front of the mask
		if guard_w > 0.01:
			for q in [L, R]:
				p[q + A_SW] += 1.05 * guard_w
				p[q + A_AB] += -0.35 * guard_w
				p[q + ELB] += 1.25 * guard_w
			p[SPITCH] += 0.14 * guard_w
			p[HPITCH] += 0.12 * guard_w
	# squash and stretch of the whole figure (from the feet), never more than a tenth
	var st := 1.0 + (act.stretch - 1.0) * 0.85 + (act_haul.stretch - 1.0) * 0.7 * ult_w
	squash = clampf(st, 0.9, 1.1)


static func _arc(a: Vector3, b: Vector3) -> Quaternion:
	var d := a.dot(b)
	if d > 0.999999:
		return Quaternion.IDENTITY
	if d < -0.99999:
		var ax := a.cross(Vector3.RIGHT)
		if ax.length() < 0.01:
			ax = a.cross(Vector3.FORWARD)
		return Quaternion(ax.normalized(), PI)
	return Quaternion(a, b)


func _fk(b: int, d: Basis) -> void:
	var q := parent[b]
	acc[b] = acc[q] * d
	G[b] = Transform3D(acc[b] * rest[b].basis, G[q] * (rest_inv[q] * rest[b].origin))


func _aim(b: int, base_acc: Basis, dir: Vector3, origin: Vector3, weight := 1.0) -> void:
	var base := base_acc * rest[b].basis
	var out := Basis(_arc(base.y.normalized(), dir)) * base
	if weight < 0.999:
		out = Basis(base.get_rotation_quaternion().slerp(out.get_rotation_quaternion(), weight))
	G[b] = Transform3D(out, origin)
	acc[b] = out * rest[b].basis.inverse()


func _pose_body(p: PackedFloat32Array, roll_pitch: float, tilt := Basis.IDENTITY, aim_dir_s := Vector3.UP) -> void:
	# root
	var dr := tilt * Basis(Vector3.UP, p[RYAW]) * Basis(Vector3.RIGHT, p[RPITCH] + roll_pitch) * Basis(Vector3.BACK, p[RROLL])
	acc[b_pelvis] = dr
	G[b_pelvis] = Transform3D(dr * rest[b_pelvis].basis, rest[b_pelvis].origin + Vector3(p[RX], p[RY], p[RZ]))
	_fk(b_torso, Basis(Vector3.UP, p[SYAW]) * Basis(Vector3.RIGHT, p[SPITCH]) * Basis(Vector3.BACK, p[SROLL]))
	_fk(b_head, Basis(Vector3.UP, p[HYAW]) * Basis(Vector3.RIGHT, p[HPITCH]) * Basis(Vector3.BACK, p[HROLL]))

	for s in 2:
		var o := SIDE + BLOCK * s
		var sg := 1.0 if s == 0 else -1.0
		# arm
		var d_ua := Basis(Vector3.BACK, sg * p[o + A_AB]) * Basis(Vector3.RIGHT, -p[o + A_SW]) * Basis(Vector3.UP, sg * p[o + A_TW])
		_fk(b_ua[s], d_ua)
		var aw: float = aim_w[s]
		if aw > 0.002:
			var base_acc: Basis = acc[b_torso]
			var bq := (base_acc * rest[b_ua[s]].basis)
			var want := Basis(_arc(bq.y.normalized(), aim_dir_s)) * bq
			var cur := G[b_ua[s]].basis
			var out := Basis(cur.get_rotation_quaternion().slerp(want.get_rotation_quaternion(), aw))
			G[b_ua[s]].basis = out
			acc[b_ua[s]] = out * rest[b_ua[s]].basis.inverse()
		_fk(b_fa[s], Basis(Vector3.RIGHT, -p[o + ELB] * (1.0 - 0.85 * aw)))
		_fk(b_hand[s], Basis(Vector3.RIGHT, -p[o + WR] * (1.0 - aw)))

		# leg: two-bone IK to a foot target
		var hip := G[b_pelvis] * (rest_inv[b_pelvis] * rest[b_thigh[s]].origin)
		var ankle_rest := rest[b_foot[s]].origin + Vector3(sg * p[o + F_X], p[o + F_Y], p[o + F_Z])
		var tg_ground := ankle_rest
		var tg_air := G[b_pelvis] * (rest_inv[b_pelvis] * ankle_rest)
		var follow := clampf(p[LEGF], 0.0, 1.0)
		var tg := tg_ground.lerp(tg_air, follow)
		var d := tg - hip
		var maxd := (len_thigh + len_shin) * 0.995
		var dist := clampf(d.length(), 0.28, maxd)
		var n := d.normalized()
		var hint := (acc[b_pelvis] * Vector3(sg * 0.12, 0.0, 1.0)).normalized()
		var hp := hint - n * hint.dot(n)
		if hp.length() < 0.01:
			hp = Vector3.BACK
		hp = hp.normalized()
		var ca := clampf((len_thigh * len_thigh + dist * dist - len_shin * len_shin) / (2.0 * len_thigh * dist), -1.0, 1.0)
		var sa := sqrt(1.0 - ca * ca)
		var tdir := n * ca + hp * sa
		var knee := hip + tdir * len_thigh
		var ank := hip + n * dist
		_aim(b_thigh[s], acc[b_pelvis], tdir, hip)
		_aim(b_shin[s], acc[b_thigh[s]], (ank - knee).normalized(), knee)
		var flat := Basis(Vector3.UP, p[RYAW] * 0.0) * Basis(Vector3.RIGHT, p[o + F_P])
		var hang: Basis = acc[b_shin[s]] * Basis(Vector3.RIGHT, p[o + F_P] * 0.6)
		var fa := Basis(flat.get_rotation_quaternion().slerp(hang.get_rotation_quaternion(), follow))
		acc[b_foot[s]] = fa
		G[b_foot[s]] = Transform3D(fa * rest[b_foot[s]].basis, ank)


# ================================================================= cloth

func _spheres() -> void:
	# world-space collision balls, rebuilt from the posed body each frame
	var lower := []
	var core := []
	var back := []
	var upper := []
	var pel := G[b_pelvis]
	var tor := G[b_torso]
	var c_pel := xf * (pel.origin + pel.basis.y * 0.0)
	var c_chest := xf * (tor.origin + acc[b_torso] * Vector3(0, 0.24, 0))
	var c_head := xf * (G[b_head].origin + acc[b_head] * Vector3(0, 0.13, 0))
	lower.append([c_pel, 0.165])
	for s in 2:
		var hipw := xf * G[b_thigh[s]].origin
		var kneew := xf * G[b_shin[s]].origin
		var ankw := xf * G[b_foot[s]].origin
		lower.append([hipw.lerp(kneew, 0.5), 0.105])
		lower.append([kneew, 0.092])
		lower.append([kneew.lerp(ankw, 0.5), 0.078])
		lower.append([ankw, 0.07])
	core.append([c_pel, 0.19])
	core.append([c_chest, 0.19])
	back.append([c_pel, 0.20])
	back.append([c_chest, 0.19])
	upper.append([c_head, 0.175])
	upper.append([c_chest, 0.205])
	upper.append([c_pel, 0.20])
	# sleeve tails keep clear of the body and of both hands and forearms
	var arms := core.duplicate()
	for s in 2:
		var hw: Vector3 = xf * (G[b_hand[s]] * Vector3(0, 0.07, 0))
		arms.append([hw, 0.085])
		arms.append([(xf * G[b_fa[s]].origin).lerp(xf * G[b_hand[s]].origin, 0.6), 0.07])
	col_sets = {"lower": lower, "core": core, "back": back, "upper": upper, "arms": arms}


func _cloth(dt: float, on_floor: bool, body_vel := Vector3.ZERO, body_vel_before := Vector3.ZERO) -> void:
	if chains.is_empty():
		return
	var moved := xf.origin.distance_to(prev_xf.origin)
	if cloth_ready and moved <= 4.0:
		# A short teleport, a network correction or a stalled frame: the body covered ground the
		# clamped step cannot account for. Carry the cloth over that part as it hangs, or the
		# coat reads it as a gale and turns inside out (see Figure.cloth_carry).
		var carry := Figure.cloth_carry(xf.origin - prev_xf.origin, body_vel, body_vel_before, dt)
		if carry != Vector3.ZERO:
			for ch in chains:
				for j in ch.pos.size():
					ch.pos[j] += carry
				var aw: Transform3D = ch.aw
				aw.origin += carry
				ch["aw"] = aw
			pel_w.origin += carry
			prev_xf.origin += carry
	if not cloth_ready or moved > 4.0:
		# first frame or a teleport: drop everything into its tailored shape
		for ch in chains:
			var a: Transform3D = xf * G[ch.anchor]
			for j in ch.pos.size():
				ch.pos[j] = a * ch.local[j]
				ch.vel[j] = Vector3.ZERO
			ch["aw"] = a
		pel_w = xf * Transform3D(acc[b_pelvis], G[b_pelvis].origin)
		cloth_ready = true
		_cloth_to_bones()
		return
	_spheres()
	var steps := clampi(ceili(dt / 0.011), 1, 4)
	var h := dt / steps
	var floor_y := (xf.origin.y - floor_gap + 0.025) if floor_gap < 1.9 else -1e9
	var body_v := (xf.origin - prev_xf.origin) / dt
	var bsp := body_v.length()
	# A kick (an arm of the ultimate snapping taut, a wall, a fling) changes her speed by metres a
	# second inside one frame. Heavy cloth goes with most of that and only the rest swings it:
	# ordinary starts and stops (under CLOTH_KICK[0] m/s^2) are left whole for the follow-through.
	var kv := body_v - cloth_bv
	cloth_bv = body_v
	var kick := smoothstep(CLOTH_KICK[0], CLOTH_KICK[1], kv.length() / dt) * CLOTH_KICK[2]
	if kick > 0.001:
		kv *= kick
		for ch in chains:
			var cv: PackedVector3Array = ch.vel
			for j in range(1, cv.size()):
				cv[j] += kv
			ch.vel = cv
	flutter = _ease(flutter, clampf(bsp / 9.0, 0.0, 1.3), 0.2, dt)
	var side_w := Vector3.RIGHT
	if bsp > 0.5:
		side_w = body_v.cross(Vector3.UP)
		side_w = side_w.normalized() if side_w.length() > 0.05 else Vector3.RIGHT
	var pel_now := xf * Transform3D(acc[b_pelvis], G[b_pelvis].origin)
	var still := 1.0 - smoothstep(0.5, 3.0, bsp)
	var sway_x := xf.basis.x.normalized()
	var sway_z := xf.basis.z.normalized()
	for st in steps:
		var k := float(st + 1) / steps
		# Each part the cloth hangs from sweeps from where it was last frame to where the new
		# pose puts it, spread over the steps. (Snapping to the new pose in the first step
		# turns a big pose change in one long frame into a whip.)
		var pel_xf := pel_w.interpolate_with(pel_now, k)
		var pel_inv := pel_xf.affine_inverse()
		for ch in chains:
			var a_now: Transform3D = xf * G[ch.anchor]
			var a: Transform3D = (ch.aw as Transform3D).interpolate_with(a_now, k)
			if st == steps - 1:
				ch["aw"] = a_now
			var kd: Dictionary = ch.k
			var pos: PackedVector3Array = ch.pos
			var vel: PackedVector3Array = ch.vel
			var local: PackedVector3Array = ch.local
			var lens: PackedFloat32Array = ch.len
			var stiff: Array = kd.stiff
			var cols: Array = col_sets[kd.col]
			var grav: float = CLOTH_GRAVITY * kd.grav
			var wind: float = kd.wind
			var wmax: float = kd.wind_max
			var damp: float = 1.0 - exp(-(kd.damp + bsp * CLOTH_AIR) * h)
			var bend: float = 1.0 - exp(-kd.bend * h)
			var flut: float = kd.flut * flutter
			# at rest the long pieces drift slowly, as if the air round him were water
			var sway: float = float(kd.get("sway", 0.0)) * still
			var cph: float = ch.phase
			var cone: bool = ch.kind == "obi"
			var root_step := a * local[0] - pos[0]       # how far the root travels in this step
			var root_v := root_step / h
			pos[0] = a * local[0]
			for j in range(1, pos.size()):
				var v := vel[j]
				# moving through still air pushes the cloth back; capped so it never goes fully flat
				var drag := (-v * wind).limit_length(wmax)
				v += (Vector3(0, -grav, 0) + drag) * h
				if sway > 0.001:
					v += (sway_x * sin(t * 0.8 + cph) + sway_z * (0.6 * sin(t * 0.53 + cph * 1.3))) * (sway * h * float(j) / pos.size())
				if flut > 0.01:
					# a travelling ripple, so ribbons wave instead of trailing as rods
					var wv := sin(t * 8.0 - j * 0.9 + cph)
					v += (side_w * wv + Vector3.UP * (0.6 * cos(t * 6.0 - j * 0.7 + cph))) * (flut * 5.0 * h * float(j) / pos.size())
				# spring toward the tailored shape (strong near the body, loose at the tip)
				var sk: float = stiff[mini(j - 1, stiff.size() - 1)]
				# (measured against where the point would be had it travelled with the root: at 40 m/s the
				# root is a third of a metre on each step, and the spring used to read that as an error)
				v += (a * local[j] - pos[j] - root_step) * minf(sk * h, 0.5 / h)
				var q := pos[j] + v * h
				if j >= 2 and bend > 0.0:
					q = q.lerp(pos[j - 1] * 2.0 - pos[j - 2], bend * 0.5)
				# length
				var prevp := pos[j - 1]
				var dv := q - prevp
				var dl := dv.length()
				if dl > 0.0001:
					q = prevp + dv * (lens[j - 1] / dl)
				# body
				for c in cols:
					var cp: Vector3 = c[0]
					var cr: float = c[1] + 0.02
					var off := q - cp
					var ol := off.length_squared()
					if ol < cr * cr and ol > 0.000001:
						q = cp + off * (cr / sqrt(ol))
				if cone:
					# sashes lie on the coat: keep them outside a cone standing in for the skirt
					var lp := pel_inv * q
					var hh := -lp.y
					if hh > -0.1 and hh < 0.9:
						var rmin := lerpf(0.13, 0.41, clampf((hh + 0.1) / 0.9, 0.0, 1.0))
						if lp.z > 0.0:
							rmin *= 0.65
						var ex := lp.x / 0.72        # the coat is narrower side to side
						var rr := sqrt(ex * ex + lp.z * lp.z)
						if rr < rmin and rr > 0.001:
							lp.x *= lerpf(1.0, rmin / rr, 0.35)
							lp.z *= rmin / rr
							q = pel_xf * lp
				if q.y < floor_y:
					q.y = floor_y
				v = (q - pos[j]) / h
				v = v.lerp(body_v, damp)
				var rv := v - root_v
				var rl := rv.length()
				if rl > CLOTH_VMAX:
					v = root_v + rv * (CLOTH_VMAX / rl)
				vel[j] = v
				pos[j] = q
			ch.pos = pos
			ch.vel = vel
		# the coat stays one garment: neighbours keep their spacing
		for l in skirt_links:
			var ca: Dictionary = l[0]
			var cb: Dictionary = l[1]
			var lv: int = l[2]
			var rl: float = l[3]
			var pa: Vector3 = ca.pos[lv]
			var pb: Vector3 = cb.pos[lv]
			var d := pb - pa
			var dl := d.length()
			if dl < 0.0001:
				continue
			var tgt := clampf(dl, rl * 0.7, rl * 1.2)
			if tgt != dl:
				var corr := d * (0.5 * (dl - tgt) / dl)
				ca.pos[lv] = pa + corr
				cb.pos[lv] = pb - corr
				ca.vel[lv] += corr / h       # (the speed has to know, or the two fight every step)
				cb.vel[lv] -= corr / h
	pel_w = pel_now
	_cloth_to_bones()


func _cloth_to_bones() -> void:
	var inv := xf.affine_inverse()
	for ch in chains:
		var bones: PackedInt32Array = ch.bones
		var base_acc: Basis = acc[ch.anchor]
		var pos: PackedVector3Array = ch.pos
		var prev_dir := Vector3.ZERO
		for j in bones.size():
			var b := bones[j]
			var p0 := inv * pos[j]
			var p1 := inv * pos[j + 1]
			var d := p1 - p0
			if d.length() < 0.0001:
				d = prev_dir if prev_dir != Vector3.ZERO else Vector3.DOWN
			d = d.normalized()
			prev_dir = d
			var base := base_acc * rest[b].basis
			var ob := Basis(_arc(base.y.normalized(), d)) * base
			if ch.ribbon:
				# ribbons roll along their length when they fly, so a face always shows
				var tw: float = RIBBON_ROLL * flutter * (0.12 * j + 0.35 * sin(t * 5.0 - j * 0.8 + ch.phase)) * (1.0 if int(ch.phase * 10.0) % 2 == 0 else -1.0)
				ob = Basis(d, tw) * ob
			G[b] = Transform3D(ob, p0)


## No pose may put a shoe or a hand through the ground the body stands on: lift the whole
## figure by however far the lowest of them would sink. Points are offsets from the joint in the
## skeleton's rest frame (front is +Z): shoe prow, ball, heel; fingertips.
const FOOT_PTS := [Vector3(0, -0.07, 0.21), Vector3(0, -0.08, 0.1), Vector3(0, -0.06, -0.08)]
const HAND_PTS := [Vector3(0, -0.13, 0.0)]
func _floor_guard(on_floor: bool) -> void:
	var lift := 0.0
	if on_floor:
		var low := 1e9
		for s in 2:
			for pt: Vector3 in FOOT_PTS:
				low = minf(low, (rig.basis * (G[b_foot[s]] * (rest_inv[b_foot[s]] * (rest[b_foot[s]].origin + pt)))).y)
			for pt: Vector3 in HAND_PTS:
				low = minf(low, (rig.basis * (G[b_hand[s]] * (rest_inv[b_hand[s]] * (rest[b_hand[s]].origin + pt)))).y)
		lift = clampf(-low, 0.0, 0.5)
	rig.position.y = -0.9 + lift
	var sq := 1.0 / sqrt(squash)
	rig.scale = Vector3(sq, squash, sq)


func _write_bones() -> void:
	for b in order:
		if driven[b] == 0:
			# end markers ride along with their parent
			var q0 := parent[b]
			if q0 >= 0:
				G[b] = G[q0] * (rest_inv[q0] * rest[b])
			continue
		var q := parent[b]
		var loc := G[b] if q < 0 else G[q].affine_inverse() * G[b]
		skel.set_bone_pose_position(b, loc.origin)
		skel.set_bone_pose_rotation(b, loc.basis.get_rotation_quaternion())


## The pistol mode: a shot of this player went to `point`; hold the aiming pose for `seconds`.
func aim_at(point: Vector3, seconds := 0.7) -> void:
	gun.at(point, seconds)


## World position of the casting hand (the one reaching for the anchor).
func hand_position() -> Vector3:
	if not ready_ok or not have_hand:
		return global_position + Vector3(0, 0.4, 0)
	if gun.holding():
		return gun.palm(0 if gun.on_rope else 1)
	# follow this frame's interpolated body even if animate() has not run yet
	return hand_world + (skel.get_global_transform_interpolated().origin - xf.origin)

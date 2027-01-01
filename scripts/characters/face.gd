extends RefCounted
## Faces and hands for the five hero rigs: the part of the acting that is the same for all of them.
##
##     const Face = preload("res://scripts/characters/face.gd")
##     face = Face.new(skel, {...})          once, after the model is loaded
##     face.hands("fist", {"open": 0.7, "relax": 0.3})      any time: right, left
##     face.update(dt, state, {"effort": 1.0})              every frame, AFTER the rig has written
##                                                          its own bone poses
##
## The heroes wear masks and helmets, so a face is a few rigid pieces on their own bones
## (children of "head", built by tools/*_character_build.py): the lit eye shapes, brow plates,
## a mouth opening, a jaw. This script moves, turns and scales those bones; nothing is baked.
## Every bone is optional: a model without them (an old file, a skin's replacement head) just
## gets no face animation.
##
## What drives it (all read from the player's anim state, so remote players act the same):
##   blink            every few seconds, sometimes twice
##   look             the eyes lead toward where the camera aims; standing still they wander
##   effort           an ability was just cast, or one is being held: brows down, eyes narrowed
##   joy              a big launch (thrown upward or suddenly much faster): eyes wide, brows up
##   focus            travelling fast: a slight squint
##   impact           a hard landing: eyes squeezed shut for a moment, then wide
##   ult              the ultimate is running: the fiercest face the mask has
## The rig can push any of these itself through `extra` ({"effort": 0..1, "joy": ..., "ult": ...,
## "calm": 0..1 (damps everything), "look": Vector2}).
##
## Config keys (all optional):
##   "eyes": [left, right] bone names ("eye_L", "eye_R")     "brows": ["brow_L", "brow_R"]
##   "mouth": "mouth"      "jaw": "jaw"
##   "rest_open": 1.0      how open the eyes are at rest (0 = a sleeping mask that opens on effort)
##   "eye_min": 0.1        height of a shut eye (fraction)      "eye_wide": 0.35  extra height when wide
##   "eye_look": Vector2(0.006, 0.004)   how far an eye travels (m)
##   "eye_tilt": 12.0      degrees the eyes slant when fierce    "brow_tilt": 16.0
##   "brow_raise": 0.012   metres                                "jaw_open": 16.0 degrees
##   "mouth_rest": Vector2(1, 1)   "mouth_open": Vector2(1.1, 1.8)   scale of the mouth piece
##   "expr": {"effort": {"open": 0.6, ...}}   per-hero changes to the table below
##
## Hands: bones index_a/b_<tag>, fingers_a/b_<tag>, thumb_a/b_<tag> (tools/hero_lib.py hand2).
## A pose is [index, other fingers, thumb] in degrees per knuckle; see HAND.

const LN2 := 0.69314718

## Named hand poses: [index curl, middle-ring-little curl, thumb fold], degrees per knuckle.
const HAND := {
	"relax": [16.0, 26.0, 10.0],
	"open": [2.0, 5.0, -4.0],
	"splay": [-8.0, -6.0, -16.0],
	"fist": [84.0, 88.0, 46.0],
	"grip": [58.0, 66.0, 30.0],
	"claw": [40.0, 46.0, 14.0],
	"point": [2.0, 84.0, 44.0],
	"blade": [0.0, 2.0, 22.0],
	"cup": [26.0, 34.0, 4.0],
}

## What each expression asks of the face. open: eye height (1 = the modelled shape),
## raise / tilt: brows (-1 .. 1; tilt + = fierce, inner ends down), mouth: 0 shut .. 1 open.
const EXPR := {
	"effort": {"open": 0.62, "raise": -0.7, "tilt": 0.8, "mouth": 0.3},
	"joy": {"open": 1.45, "raise": 1.0, "tilt": -0.25, "mouth": 1.0},
	"focus": {"open": 0.78, "raise": -0.3, "tilt": 0.45, "mouth": 0.0},
	"impact": {"open": 0.0, "raise": -1.0, "tilt": 0.3, "mouth": 0.15},
	"ult": {"open": 1.35, "raise": -0.45, "tilt": 1.0, "mouth": 0.85},
}

## Dev: forces expression weights on every face (tools: {"joy": 1.0}); empty in the game.
static var debug := {}
## Dev: switches all face and hand animation off (cost checks).
static var enabled := true

var skel: Skeleton3D
var cfg := {}
var ok := false

var _eyes: Array = []      # [{i, gp, g, side}]
var _brows: Array = []
var _mouth := {}
var _jaw := {}
var _fing := {}            # tag -> {"ia","ib","fa","fb","ta","tb": bone record, "curl": float sign, "thumb": float sign}
var _expr := {}

# state
var t := 0.0
var _blink_in := 2.0
var _blink_t := 9.0
var _blink_twice := false
var _glance_in := 2.5
var _glance_left := 0.0
var _glance := Vector2.ZERO
var _look := Vector2.ZERO
var _prev_since := 99.0
var _prev_floor := true
var _prev_vel := Vector3.ZERO
var _speed_s := 0.0
var w := {"effort": 0.0, "joy": 0.0, "focus": 0.0, "impact": 0.0, "ult": 0.0}
var _pulse := {"effort": 0.0, "joy": 0.0, "impact": 0.0}
# springs: value, velocity
var _ch := {"open": [1.0, 0.0], "raise": [0.0, 0.0], "tilt": [0.0, 0.0], "mouth": [0.0, 0.0]}
var _hand_goal := {}       # tag -> [i, f, t]
var _hand_now := {}
var _far := false
var _far_in := 0


func _init(skeleton: Skeleton3D = null, config := {}) -> void:
	skel = skeleton
	cfg = config
	if skel == null:
		return
	for k in EXPR:
		_expr[k] = (EXPR[k] as Dictionary).duplicate()
	var ov: Dictionary = cfg.get("expr", {})
	for k in ov:
		if _expr.has(k):
			(_expr[k] as Dictionary).merge(ov[k], true)
	var en: Array = cfg.get("eyes", ["eye_L", "eye_R"])
	for nm in en:
		var r := _rec(nm)
		if not r.is_empty():
			_eyes.append(r)
	var bn: Array = cfg.get("brows", ["brow_L", "brow_R"])
	for nm in bn:
		var r2 := _rec(nm)
		if not r2.is_empty():
			_brows.append(r2)
	_mouth = _rec(cfg.get("mouth", "mouth"))
	_jaw = _rec(cfg.get("jaw", "jaw"))
	for tag in cfg.get("hand_tags", ["R", "L"]):
		var h := {}
		for key in [["ia", "index_a_"], ["ib", "index_b_"], ["fa", "fingers_a_"], ["fb", "fingers_b_"],
				["ta", "thumb_a_"], ["tb", "thumb_b_"]]:
			var r3 := _rec(key[1] + tag)
			if not r3.is_empty():
				h[key[0]] = r3
		if h.is_empty():
			continue
		var any: Dictionary = h.values()[0]
		var hx: float = any["g"].origin.x
		h["curl"] = -signf(hx) if absf(hx) > 0.001 else 1.0
		var tz := -1.0
		if h.has("ta") and h.has("fa"):
			tz = signf(h["ta"]["g"].origin.z - h["fa"]["g"].origin.z)
		h["thumb"] = -signf(hx) * tz
		_fing[tag] = h
		_hand_goal[tag] = HAND["relax"].duplicate()
		_hand_now[tag] = HAND["relax"].duplicate()
	_ch["open"][0] = float(cfg.get("rest_open", 1.0))
	_blink_in = randf_range(1.0, 4.0)
	ok = not (_eyes.is_empty() and _brows.is_empty() and _mouth.is_empty() and _jaw.is_empty() and _fing.is_empty())


func has_face() -> bool:
	return not (_eyes.is_empty() and _brows.is_empty() and _mouth.is_empty() and _jaw.is_empty())


func has_hands() -> bool:
	return not _fing.is_empty()


func _rec(nm: String) -> Dictionary:
	var i := skel.find_bone(nm)
	if i < 0:
		return {}
	var g := skel.get_bone_global_rest(i)
	var p := skel.get_bone_parent(i)
	var gp := skel.get_bone_global_rest(p) if p >= 0 else Transform3D.IDENTITY
	var side := 0.0
	if absf(g.origin.x - gp.origin.x) > 0.004:
		side = signf(g.origin.x - gp.origin.x)
	return {"i": i, "g": g, "gpi": gp.affine_inverse(), "side": side}


static func _damp(dt: float, halflife: float) -> float:
	return 1.0 - exp(-LN2 * dt / maxf(halflife, 0.0001))


static func _spring(s: Array, goal: float, f: float, z: float, dt: float) -> void:
	var steps := int(ceil(dt / 0.008))
	var h := dt / maxf(steps, 1)
	var k := (TAU * f) * (TAU * f)
	var d := 2.0 * z * TAU * f
	var x: float = s[0]
	var v: float = s[1]
	for i in steps:
		v += (-k * (x - goal) - d * v) * h
		x += v * h
	s[0] = x
	s[1] = v


## Set the hand poses to move toward. Each argument is a pose name, a {name: weight} mix, or
## an [index, fingers, thumb] array in degrees. null leaves that hand as it is.
func hands(right = null, left = null) -> void:
	for pair in [["R", right], ["L", left]]:
		var tag: String = pair[0]
		if pair[1] == null or not _hand_goal.has(tag):
			continue
		_hand_goal[tag] = pose_of(pair[1])


static func pose_of(v) -> Array:
	if v is Array:
		return [float(v[0]), float(v[1]), float(v[2])]
	if v is String:
		return (HAND.get(v, HAND["relax"]) as Array).duplicate()
	var out := [0.0, 0.0, 0.0]
	var tot := 0.0
	if v is Dictionary:
		for k in v:
			var p: Array = HAND.get(k, HAND["relax"])
			var wt := float(v[k])
			tot += wt
			for j in 3:
				out[j] += float(p[j]) * wt
	if tot > 0.0001:
		for j in 3:
			out[j] /= tot
		return out
	return (HAND["relax"] as Array).duplicate()


func update(delta: float, state: Dictionary, extra := {}) -> void:
	if not ok or not enabled or skel == null or not is_instance_valid(skel):
		return
	# nobody can read a face from across the map: far figures are left as the rig posed them
	_far_in -= 1
	if _far_in <= 0:
		_far_in = 20
		var cam := skel.get_viewport().get_camera_3d() if skel.is_inside_tree() else null
		_far = cam != null and cam.global_position.distance_squared_to(skel.global_position) > 30.0 * 30.0
	if _far:
		return
	var dt := clampf(delta, 0.0001, 0.05)
	t += dt
	_hands(dt)
	if not has_face():
		return
	var vel: Vector3 = state.get("velocity", Vector3.ZERO)
	var on_floor: bool = state.get("on_floor", true)
	var since: float = float(state.get("since_cast", 99.0))
	var mode := str(state.get("mode", ""))
	var speed := vel.length()
	var calm := clampf(float(extra.get("calm", 0.0)), 0.0, 1.0)

	# ---- events
	if since < _prev_since - 0.05 and since < 0.3:
		_pulse["effort"] = 1.0
	_prev_since = since
	if on_floor and not _prev_floor and _prev_vel.y < -9.0:
		_pulse["impact"] = clampf(-_prev_vel.y / 16.0, 0.6, 1.0)
	_prev_floor = on_floor
	var gain := speed - _speed_s
	if (vel.y > 8.5 and _prev_vel.y < 6.0) or gain > 7.0:
		_pulse["joy"] = 1.0
	_speed_s = lerpf(_speed_s, speed, _damp(dt, 0.18))
	_prev_vel = vel
	_pulse["effort"] = maxf(_pulse["effort"] - dt / 0.55, 0.0)
	_pulse["impact"] = maxf(_pulse["impact"] - dt / 0.22, 0.0)
	_pulse["joy"] = maxf(_pulse["joy"] - dt / 1.1, 0.0)

	var ult_on := str(state.get("ult", "")) != "" or str(state.get("ult_phase", "")) != ""
	var goal := {
		"effort": maxf(smoothstep(0.0, 0.35, _pulse["effort"]), 0.45 if (mode != "" and mode != "idle") else 0.0),
		"joy": smoothstep(0.0, 0.5, _pulse["joy"]),
		"focus": smoothstep(13.0, 24.0, speed) * 0.8,
		"impact": smoothstep(0.0, 0.3, _pulse["impact"]),
		"ult": 1.0 if ult_on else 0.0,
	}
	for k in goal:
		var g: float = goal[k]
		if extra.has(k):
			g = maxf(g, float(extra[k]))
		if not debug.is_empty():
			g = float(debug.get(k, 0.0))
		g *= 1.0 - calm
		w[k] = lerpf(w[k], g, _damp(dt, 0.05 if g > w[k] else 0.16))

	# ---- blend the expressions over the resting face (strongest last)
	var rest_open := float(cfg.get("rest_open", 1.0))
	var tgt := {"open": rest_open, "raise": 0.0, "tilt": 0.0, "mouth": 0.0}
	for k in ["focus", "effort", "joy", "ult", "impact"]:
		var wk: float = w[k]
		if wk <= 0.001:
			continue
		var e: Dictionary = _expr[k]
		for c in tgt:
			tgt[c] = lerpf(tgt[c], float(e.get(c, tgt[c])), wk)
	# breathing life: the brows drift a hair
	tgt["raise"] += 0.06 * sin(t * 0.9) * (1.0 - calm)
	for c in _ch:
		_spring(_ch[c], tgt[c], 5.5 if c != "open" else 7.5, 0.5, dt)

	# ---- blink
	var blink := 0.0
	_blink_in -= dt
	_blink_t += dt
	if _blink_in <= 0.0 and w["ult"] < 0.5 and w["impact"] < 0.2:
		_blink_t = 0.0
		_blink_twice = randf() < 0.22
		_blink_in = randf_range(2.2, 5.5)
	if _blink_t < 0.16:
		blink = 1.0 - absf(_blink_t - 0.06) / (0.06 if _blink_t < 0.06 else 0.1)
	elif _blink_twice and _blink_t > 0.26:
		_blink_twice = false
		_blink_t = 0.0
	blink = clampf(blink, 0.0, 1.0)

	# ---- look: toward the aim, with idle glances
	var look := Vector2.ZERO
	if extra.has("look"):
		look = extra["look"]
	else:
		var aim: Vector3 = state.get("aim", Vector3.ZERO)
		if aim.length() > 0.1:
			var hb := skel.global_transform.basis.orthonormalized()
			if not _eyes.is_empty():
				hb = (skel.global_transform * skel.get_bone_global_pose(skel.get_bone_parent(_eyes[0]["i"]))).basis.orthonormalized()
			var la: Vector3 = hb.inverse() * aim.normalized()
			look = Vector2(clampf(la.x * 1.6, -1.0, 1.0), clampf(la.y * 1.6, -1.0, 1.0))
		if speed < 0.6 and w["effort"] < 0.1:
			_glance_in -= dt
			if _glance_in <= 0.0:
				_glance_in = randf_range(2.4, 5.0)
				_glance_left = randf_range(0.7, 1.5)
				_glance = Vector2(randf_range(-1.0, 1.0), randf_range(-0.35, 0.45))
		else:
			_glance_left = 0.0
		_glance_left -= dt
		if _glance_left > 0.0:
			look = _glance
	_look = _look.lerp(look, _damp(dt, 0.045))

	_write(blink, rest_open)


func _write(blink: float, rest_open: float) -> void:
	var open: float = _ch["open"][0]
	var emin := float(cfg.get("eye_min", 0.1))
	var wide := float(cfg.get("eye_wide", 0.35))
	var lookv: Vector2 = cfg.get("eye_look", Vector2(0.006, 0.004))
	var etilt := deg_to_rad(float(cfg.get("eye_tilt", 12.0)))
	var tilt: float = clampf(_ch["tilt"][0], -1.3, 1.3)
	var raise: float = clampf(_ch["raise"][0], -1.4, 1.4)
	# an eye that is shut at rest has no lid to blink with
	var o := clampf(open, 0.0, 1.8) * (1.0 - blink * (1.0 if rest_open > 0.3 else 0.0))
	var sy := lerpf(emin, 1.0, clampf(o, 0.0, 1.0)) + maxf(o - 1.0, 0.0) * wide
	var sx := 1.0 + maxf(o - 1.0, 0.0) * wide * 0.45 + (1.0 - clampf(o, 0.0, 1.0)) * 0.06
	for e in _eyes:
		var rot := Basis(Vector3.BACK, etilt * tilt * e["side"])
		_pose(e, rot * Basis.from_scale(Vector3(sx, sy, 1.0)),
				Vector3(_look.x * lookv.x, _look.y * lookv.y - (1.0 - clampf(o, 0.0, 1.0)) * float(cfg.get("eye_drop", 0.0)), 0.0))
	var btilt := deg_to_rad(float(cfg.get("brow_tilt", 16.0)))
	var braise := float(cfg.get("brow_raise", 0.012))
	for b in _brows:
		_pose(b, Basis(Vector3.BACK, btilt * tilt * b["side"]), Vector3(0.0, braise * raise - braise * 0.5 * blink, 0.0))
	var m: float = clampf(_ch["mouth"][0], -0.2, 1.4)
	if not _mouth.is_empty():
		var m0: Vector2 = cfg.get("mouth_rest", Vector2.ONE)
		var m1: Vector2 = cfg.get("mouth_open", Vector2(1.1, 1.8))
		var sc := m0.lerp(m1, m)
		_pose(_mouth, Basis.from_scale(Vector3(maxf(sc.x, 0.05), maxf(sc.y, 0.05), 1.0)), Vector3.ZERO)
	if not _jaw.is_empty():
		_pose(_jaw, Basis(Vector3.RIGHT, deg_to_rad(float(cfg.get("jaw_open", 16.0))) * maxf(m, 0.0) * float(cfg.get("jaw_sign", 1.0))), Vector3.ZERO)


## Pose one bone: `basis` and `offset` are in the skeleton's own axes (x right, y up, z back),
## about the bone's origin, relative to its rest.
func _pose(r: Dictionary, basis: Basis, offset: Vector3) -> void:
	var g: Transform3D = r["g"]
	var local: Transform3D = r["gpi"] * Transform3D(basis * g.basis, g.origin + offset)
	skel.set_bone_pose_position(r["i"], local.origin)
	skel.set_bone_pose_rotation(r["i"], local.basis.get_rotation_quaternion())
	skel.set_bone_pose_scale(r["i"], local.basis.get_scale())


func _hands(dt: float) -> void:
	var k := _damp(dt, 0.055)
	for tag in _fing:
		var h: Dictionary = _fing[tag]
		var now: Array = _hand_now[tag]
		var goal: Array = _hand_goal[tag]
		for j in 3:
			now[j] = lerpf(now[j], goal[j], k)
		var cs: float = h["curl"]
		var ts: float = h["thumb"]
		var idx := deg_to_rad(now[0])
		var fin := deg_to_rad(now[1])
		var th := deg_to_rad(now[2])
		if h.has("ia"):
			_pose(h["ia"], Basis(Vector3.BACK, cs * idx * 0.9), Vector3.ZERO)
		if h.has("ib"):
			_pose(h["ib"], Basis(Vector3.BACK, cs * idx), Vector3.ZERO)
		if h.has("fa"):
			_pose(h["fa"], Basis(Vector3.BACK, cs * fin * 0.9), Vector3.ZERO)
		if h.has("fb"):
			_pose(h["fb"], Basis(Vector3.BACK, cs * fin), Vector3.ZERO)
		if h.has("ta"):
			_pose(h["ta"], Basis(Vector3.UP, ts * th) * Basis(Vector3.BACK, cs * th * 0.35), Vector3.ZERO)
		if h.has("tb"):
			_pose(h["tb"], Basis(Vector3.UP, ts * th * 0.9) * Basis(Vector3.BACK, cs * th * 0.6), Vector3.ZERO)

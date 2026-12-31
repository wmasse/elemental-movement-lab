extends Node3D
## EARTH hero: Odo Karst, "the Keystone".
## A mason-monk who spent thirty years re-laying the same canyon wall each time the cliff shook
## it down; when the cliff finally took the monastery, he took the cliff with him.
## Patient, dry, unhurried. Never wastes a step, and never takes one back.
##
## The model is a segmented figure built by tools/earth_character_build.py (Blender) and
## loaded at runtime. Everything here is procedural: legs are two-bone IK to foot targets,
## arms and spine are FK, cloth panels are damped springs, and whole poses are blended by
## smoothed weights so nothing pops.

const Style = preload("res://scripts/style/style.gd")
# Rendering pass options, see scripts/characters/figure.gd.
const FIGURE := {"shade": 1.4, "sat": 1.3, "val": 0.95}
const Figure = preload("res://scripts/characters/figure.gd")
const GLB := "res://assets/characters/earth/earth.glb"
const ANKLE := 0.08          # ankle height above the sole
const SIDES := ["R", "L"]

var player
var pivot: Node3D            # rotates the whole body around the capsule centre (slam dive)
var rig: Node3D              # model root, feet at y = 0
var n := {}                  # part name -> Node3D
var rest := {}               # part name -> rest Transform3D (local)
var ok := false

# ---- animation state
var t := 0.0
var phase := 0.0             # run cycle, 0..1 (right foot strikes at 0, left at 0.5)
var amp := 0.0               # how much "run" there is, 0 = standing
var earthy := 0.0            # 1 while charging over built earth
var w_air := 0.0
var w_slide := 0.0
var w_slam := 0.0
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
var cloth := []              # spring panels
var bounce := 0.0            # pauldron / maul bounce spring
var bounce_vel := 0.0
var knee_fwd := 0.0          # how far the legs push the front / back skirt this frame
var knee_back := 0.0
var l1 := 0.39
var l2 := 0.39


static func load_glb(path: String) -> Node3D:
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	if doc.append_from_file(ProjectSettings.globalize_path(path), st) != OK:
		return null
	return doc.generate_scene(st)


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
	Style.restyle(rig)
	Figure.apply(rig, FIGURE)
	for c in rig.find_children("*", "Node3D", true, false):
		n[String(c.name)] = c
		rest[String(c.name)] = (c as Node3D).transform
	for need in ["Pelvis", "Torso", "Head", "UpperArm_R", "UpperArm_L", "Forearm_R", "Forearm_L", "Hand_R",
			"Hand_L", "Thigh_R", "Thigh_L", "Shin_R", "Shin_L", "Foot_R", "Foot_L"]:
		if not n.has(need):
			push_warning("earth character: missing part " + need)
			return
	l1 = rest["Shin_R"].origin.length()
	l2 = rest["Foot_R"].origin.length()
	# name, stiffness, damping, drag gain, outward direction (x = pitch sign, z = roll sign), leg push
	_cloth("Skirt_F", 95.0, 6.0, 0.030, Vector2(1, 0), 1)
	_cloth("Skirt_B", 95.0, 6.0, 0.030, Vector2(-1, 0), -1)
	_cloth("Skirt_R", 95.0, 6.0, 0.024, Vector2(0, 1), 0)
	_cloth("Skirt_L", 95.0, 6.0, 0.024, Vector2(0, -1), 0)
	_cloth("Tabard_F", 60.0, 3.6, 0.040, Vector2(1, 0), 1)
	_cloth("Tabard_B", 60.0, 3.6, 0.040, Vector2(-1, 0), -1)
	_cloth("SashTails", 42.0, 2.6, 0.055, Vector2(1, 0.2), 1)
	_cloth("ScarfTails", 46.0, 2.8, 0.050, Vector2(-1, 0), 0)
	ok = true
	animate(0.0, {})


func _cloth(nm: String, k: float, d: float, drag: float, out: Vector2, push: int) -> void:
	if n.has(nm):
		cloth.append({"node": n[nm], "name": nm, "k": k, "d": d, "drag": drag, "out": out, "push": push,
			"a": Vector2.ZERO, "v": Vector2.ZERO, "seed": float(cloth.size()) * 1.7})


func hand_position() -> Vector3:
	if ok:
		return (n["Hand_R"] as Node3D).global_transform * Vector3(0, -0.13, 0)
	return global_position + Vector3.UP * 0.4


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
		p["foot_" + tag] = Vector3(s * width, y, z + idle_z * (1.0 - an))
		p["fpitch_" + tag] = pitch
		p["fyaw_" + tag] = -s * lerpf(0.26, 0.05, an)
	var breath := sin(t * 1.5)
	var bob := -0.035 - 0.02 * an - 0.055 * a * cos(2.0 * TAU * (phase - 0.085))
	var lean := 0.03 + 0.20 * an + 0.10 * maxf(a - 1.0, 0.0) + 0.16 * earthy * an
	p["pelvis_pos"] = Vector3(0.0, bob + 0.004 * breath * (1.0 - an), 0.02 * an)
	p["pelvis_rot"] = Vector3(-lean, 0.16 * a * c, -0.07 * a * cos(TAU * (phase - 0.09)))
	p["torso_rot"] = Vector3(-0.06 * an - 0.10 * earthy * an + 0.018 * breath * (1.0 - an) + 0.03 * a * cos(2.0 * TAU * (phase - 0.14)),
			-0.36 * a * c * (1.0 - 0.5 * earthy), 0.05 * a * cos(TAU * (phase - 0.09)))
	p["head_rot"] = Vector3(lean * 0.75 + 0.05 * a * cos(2.0 * TAU * (phase - 0.2)) - 0.01 * breath, 0.20 * a * c, 0.0)
	p["torso_scale"] = 0.012 * breath * (1.0 - an)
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
	p["hand_R"] = Vector3(0.0, 0.0, 0.0)
	p["hand_L"] = Vector3(0.0, 0.0, 0.0)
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
	p["torso_scale"] = 0.0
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
	p["torso_scale"] = 0.0
	return p


func _pose_slam() -> Dictionary:
	var p := {}
	var sh := sin(t * 38.0) * 0.012
	p["root_x"] = -2.25
	p["foot_R"] = Vector3(0.15, 0.50, -0.20)
	p["foot_L"] = Vector3(-0.15, 0.40, 0.02)
	p["fpitch_R"] = -0.9
	p["fpitch_L"] = -0.9
	p["fyaw_R"] = -0.1
	p["fyaw_L"] = 0.1
	p["pelvis_pos"] = Vector3(0.0, 0.0, 0.0)
	p["pelvis_rot"] = Vector3(0.0, -0.25, 0.0)
	p["torso_rot"] = Vector3(-0.10 + sh, -0.40, 0.0)
	p["head_rot"] = Vector3(0.55, 0.45, 0.0)
	p["ua_R"] = Vector3(2.85, 0.0, 0.10)       # right fist leads, straight down the dive
	p["ua_L"] = Vector3(-0.70, 0.0, -0.60)     # left cocked back
	p["el_R"] = 0.12
	p["el_L"] = 1.70
	p["hand_R"] = Vector3.ZERO
	p["hand_L"] = Vector3.ZERO
	p["torso_scale"] = 0.0
	return p


# ============================================================================ per frame
func animate(delta: float, state: Dictionary) -> void:
	if not ok:
		return
	var dt := clampf(delta, 0.0, 0.05)
	t += dt
	var vel: Vector3 = state.get("velocity", Vector3.ZERO)
	var on_floor: bool = state.get("on_floor", true)
	var sliding: bool = state.get("sliding", false)
	var mode: String = state.get("mode", "")
	var surface: String = state.get("surface", "ground")
	var since_cast: float = state.get("since_cast", 99.0)
	var aim: Vector3 = state.get("aim", -global_basis.z)
	var hspeed := Vector2(vel.x, vel.z).length()
	var slam := mode == "slam"

	# ---- landing
	if on_floor and not was_floor:
		var hit := clampf(-last_vy / 22.0, 0.25, 1.3)
		if was_slam:
			hit = 1.1
			slam_land = 1.0
		land_vel += hit * 16.0
		bounce_vel -= hit * 3.0
	was_floor = on_floor
	was_slam = slam or (was_slam and not on_floor)
	last_vy = vel.y
	# critically damped-ish spring back to standing
	land_vel += (-land * 120.0 - land_vel * 15.0) * dt
	land = clampf(land + land_vel * dt, -0.2, 1.6)
	slam_land = maxf(0.0, slam_land - dt * 2.6)

	# ---- weights
	var airborne := not on_floor and float(state.get("air_time", 0.0)) > 0.04
	w_slam = _approach(w_slam, 1.0 if slam else 0.0, 22.0 if slam else 16.0, dt)
	w_slide = _approach(w_slide, 1.0 if (sliding and on_floor) else 0.0, 12.0, dt)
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
		if fposmod(phase * 2.0, 1.0) < before and on_floor and w_slide < 0.5:
			bounce_vel -= 1.6 * amp       # footfall: armour jolts

	# ---- blend base poses
	var ws := w_slam
	var wl := w_slide * (1.0 - ws)
	var wa := w_air * (1.0 - ws) * (1.0 - wl)
	var wg := maxf(0.0, 1.0 - ws - wl - wa)
	var P := {}
	_blend(P, _pose_loco(), wg)
	_blend(P, _pose_air(), wa)
	_blend(P, _pose_slide(), wl)
	_blend(P, _pose_slam(), ws)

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
		# right fist driven into the ground
		var k := _ease(slam_land)
		P["ua_R"] += Vector3(0.75, 0.0, -0.25) * k
		P["el_R"] += -0.3 * k
		P["torso_rot"] += Vector3(-0.2, -0.3, 0.0) * k
		P["ua_L"] += Vector3(-0.7, 0.0, -0.3) * k

	# cast: a short wind-down, a stomp, and both fists heaved up to pull the rock out of the ground
	if since_cast < 0.75:
		var c := since_cast
		var heave := _ease(c / 0.13) * (1.0 - _ease((c - 0.30) / 0.42))
		var wind := _bell(c, 0.025, 0.035)
		var stomp_up := _bell(c, 0.045, 0.04)
		var stomp_hit := _bell(c, 0.16, 0.07)
		if c < 0.02:
			var tp: Vector3 = state.get("target", global_position + fwd * 5.0)
			var d := tp - global_position
			cast_yaw = clampf(wrapf(atan2(-d.x, -d.z) - atan2(-fwd.x, -fwd.z), -PI, PI), -1.2, 1.2)
		var grounded := (1.0 - wa) * (1.0 - ws) * (1.0 - wl)
		P["foot_R"] += Vector3(0.04, 0.26 * stomp_up, -0.16 * heave) * grounded
		P["fpitch_R"] += 0.3 * stomp_up * grounded
		P["pelvis_pos"] += Vector3(0.0, (-0.13 * stomp_hit - 0.05 * heave) * grounded, -0.04 * heave)
		P["pelvis_rot"] += Vector3(0.10 * heave, cast_yaw * 0.30 * heave, 0.0)
		P["torso_rot"] += Vector3(0.22 * heave - 0.25 * wind, cast_yaw * 0.50 * heave, 0.0)
		P["head_rot"] += Vector3(0.15 * heave, cast_yaw * 0.2 * heave, 0.0)
		var up := 2.25 * heave - 0.5 * wind
		P["ua_R"] = P["ua_R"].lerp(Vector3(up, 0.0, 0.34), maxf(heave, wind))
		P["ua_L"] = P["ua_L"].lerp(Vector3(up * 0.92, 0.0, -0.34), maxf(heave, wind))
		P["el_R"] = lerpf(P["el_R"], 0.75 - 0.3 * heave, maxf(heave, wind))
		P["el_L"] = lerpf(P["el_L"], 0.85 - 0.3 * heave, maxf(heave, wind))
		if c < 0.2 and c + dt >= 0.2:
			bounce_vel -= 2.5

	_apply(P, dt, vel)


static func _approach(a: float, b: float, rate: float, dt: float) -> float:
	return lerpf(a, b, 1.0 - exp(-rate * dt))


func _apply(P: Dictionary, dt: float, vel: Vector3) -> void:
	pivot.rotation.x = P.get("root_x", 0.0)

	var pelvis: Node3D = n["Pelvis"]
	var bp := Basis.from_euler(P["pelvis_rot"])
	pelvis.transform = Transform3D(bp, rest["Pelvis"].origin + P["pelvis_pos"])
	var torso: Node3D = n["Torso"]
	var sc: float = P.get("torso_scale", 0.0)
	torso.transform = Transform3D(Basis.from_euler(P["torso_rot"]) * Basis.from_scale(Vector3(1.0 + sc, 1.0, 1.0 + sc * 1.6)),
			rest["Torso"].origin)
	(n["Head"] as Node3D).transform = Transform3D(Basis.from_euler(P["head_rot"]) * Basis.from_scale(
			Vector3(1.0 / (1.0 + sc), 1.0, 1.0 / (1.0 + sc * 1.6))), rest["Head"].origin)

	# ---- armour bounce (pauldrons, maul)
	bounce_vel += (-bounce * 260.0 - bounce_vel * 14.0) * dt
	bounce = clampf(bounce + bounce_vel * dt, -0.4, 0.4)

	# ---- arms
	for tag in SIDES:
		var s := 1.0 if tag == "R" else -1.0
		var ua: Vector3 = P["ua_" + tag]
		(n["UpperArm_" + tag] as Node3D).transform = Transform3D(Basis.from_euler(ua), rest["UpperArm_" + tag].origin)
		(n["Forearm_" + tag] as Node3D).transform = Transform3D(Basis.from_euler(Vector3(maxf(P["el_" + tag], 0.0), 0.0, 0.0)),
				rest["Forearm_" + tag].origin)
		(n["Hand_" + tag] as Node3D).transform = Transform3D(Basis.from_euler(P["hand_" + tag]), rest["Hand_" + tag].origin)
		if n.has("Pauldron_" + tag):
			# the plate rides the shoulder: follows the arm part of the way, and jolts on footfalls
			var lift := clampf(absf(ua.x), 0.0, 2.6) * 0.20 + clampf(absf(ua.z), 0.0, 1.5) * 0.28
			var pr := Vector3(ua.x * 0.14, 0.0, s * (lift * 0.55 + bounce * 0.5))
			var po := Vector3(-s * lift * 0.035, lift * 0.045 + bounce * 0.02, 0.0)
			(n["Pauldron_" + tag] as Node3D).transform = Transform3D(Basis.from_euler(pr), rest["Pauldron_" + tag].origin + po)
	if n.has("Maul"):
		(n["Maul"] as Node3D).transform = Transform3D(Basis.from_euler(Vector3(bounce * 0.25, 0.0, bounce * 0.5)),
				rest["Maul"].origin)

	# ---- legs: two-bone IK from the hip to each foot target
	knee_fwd = 0.0
	knee_back = 0.0
	for tag in SIDES:
		var hip_local: Vector3 = rest["Thigh_" + tag].origin
		var hip: Vector3 = pelvis.position + bp * hip_local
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
		(n["Thigh_" + tag] as Node3D).transform = Transform3D(bt, hip_local)
		(n["Shin_" + tag] as Node3D).transform = Transform3D(bs, rest["Shin_" + tag].origin)
		var want := Basis.from_euler(Vector3(P["fpitch_" + tag], P["fyaw_" + tag], 0.0))
		(n["Foot_" + tag] as Node3D).transform = Transform3D((bp * bt * bs).inverse() * want, rest["Foot_" + tag].origin)
		# how far this leg pushes the skirt out (in pelvis space; hinge is ~0.055 above the pelvis origin)
		var knee: Vector3 = hip_local + bt * rest["Shin_" + tag].origin
		var foot: Vector3 = knee + bt * bs * rest["Foot_" + tag].origin
		knee_fwd = maxf(knee_fwd, _push(-knee.z + 0.14, knee.y))
		knee_back = maxf(knee_back, _push(knee.z + 0.13, knee.y))
		if foot.y > -0.62:
			knee_back = maxf(knee_back, _push(foot.z + 0.10, foot.y))
			knee_fwd = maxf(knee_fwd, _push(-foot.z + 0.10, foot.y))

	_cloth_step(dt, vel, P)


## Angle a hanging panel must swing out to clear a point `out` metres from the body axis, `y` below the pelvis.
static func _push(out: float, y: float) -> float:
	var down := maxf(0.055 - y, 0.08)
	return maxf(0.0, atan2(out - 0.18, down) - 0.26)


func _cloth_step(dt: float, vel: Vector3, P: Dictionary) -> void:
	# velocity in the body's own frame, so cloth trails behind whatever way the body is moving / tumbling
	var lv: Vector3 = rig.global_basis.inverse() * vel
	var lean: float = P["pelvis_rot"].x
	var steps := 2 if dt > 0.012 else 1
	var h := dt / float(steps)
	for c in cloth:
		var out: Vector2 = c["out"]
		var drag: float = c["drag"]
		var flare := clampf(-lv.y * 0.045, -0.15, 1.0)
		var target := Vector2(clampf(drag * lv.z, -1.0, 1.0), clampf(-drag * lv.x, -0.8, 0.8))
		target += out * flare
		target.x -= lean * 0.85                      # hang plumb while the hips lean
		target.x += 0.05 * amp * sin(2.0 * TAU * phase + c["seed"])
		target.y += 0.03 * amp * sin(TAU * phase + c["seed"])
		if c["name"] == "ScarfTails":
			target.x -= float(P["torso_rot"].x) * 0.8
		var a: Vector2 = c["a"]
		var v: Vector2 = c["v"]
		for i in steps:
			v += (target - a) * c["k"] * h
			v *= exp(-c["d"] * h)
			a += v * h
		# legs push the panels out; cloth cannot pass through a knee
		var push: int = c["push"]
		if push > 0 and a.x < knee_fwd:
			a.x = knee_fwd
			v.x = maxf(v.x, 0.0)
		elif push < 0 and a.x > -knee_back:
			a.x = -knee_back
			v.x = minf(v.x, 0.0)
		a.x = clampf(a.x, -1.7, 1.7)
		a.y = clampf(a.y, -1.2, 1.2)
		c["a"] = a
		c["v"] = v
		var node: Node3D = c["node"]
		node.transform = Transform3D(Basis.from_euler(Vector3(a.x, 0.0, a.y)), rest[c["name"]].origin)

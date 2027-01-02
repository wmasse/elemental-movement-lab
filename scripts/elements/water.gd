extends "res://scripts/elements/base.gd"
## WATER: tendrils. Look-steered swing, zip to anything, geyser off the ground.
##
## The swing is NOT a true pendulum. The rope only acts in the vertical plane you are
## looking along (so it gives you the dip and rise but never drags you sideways), and
## your horizontal velocity is turned toward the camera every tick. You go where you look.

# ---- anchor picking ----
var tendril_range := 48.0        # max reach of a tendril (m)
var anchor_min_above := 2.0      # crosshair hit must be this far above you to be used for a swing as-is
var assist_yaws := [0.0, 18.0, -18.0, 38.0, -38.0, 62.0, -62.0]  # aim-assist cone: degrees left/right of look
var assist_pitches := [30.0, 45.0, 60.0, 75.0, 15.0]             # aim-assist cone: degrees above the horizon
var assist_ideal_pitch := 45.0   # assist prefers anchors about this high up (deg)
var assist_ideal_dist := 22.0    # assist prefers anchors about this far away (m)

# ---- swing: rope ----
var rope_reel_frac := 0.85       # rope reels in to this fraction of its starting length
var rope_reel_speed := 9.0       # how fast the rope reels in (m/s)
var rope_min := 4.0              # rope never gets shorter than this (m)
var rope_stiffness := 14.0       # how fast outward speed is bent into the arc (1/s). Higher = harder rope
var rope_spring := 30.0          # pull-back per metre of rope stretch (m/s^2 per m)
var rope_max_stretch := 4.0      # stretch beyond this adds no extra pull (keeps the pull gentle)
var side_pull := 0.15            # 0 = rope never pulls you sideways, 1 = true pendulum
var swing_gravity := 1.0         # gravity multiplier while swinging

# ---- swing: steering and speed ----
var steer_rate := 4.5            # how fast your heading turns toward where you look (1/s)
var swing_accel := 16.0          # forward push along the look direction (m/s^2)
var swing_max_speed := 34.0      # push stops adding speed here (m/s)
var overspeed_drag := 10.0       # how fast speed above the cap bleeds off while swinging (m/s^2)
var swing_pump := 9.0            # extra push from WASD while swinging (m/s^2)
var swing_lean := 0.5            # A / D bend the heading this much toward that side (0.5 = 27 degrees)
var swing_brake := 30.0          # pressing back while swinging slows you by this (m/s^2) instead of pushing on
var attach_hop := 5.0            # upward pop when you attach while standing on the ground (m/s)

# ---- swing: staying off the ground ----
var ground_clearance := 2.5      # keep feet at least this far above the floor (m)
var ground_lift := 90.0          # how hard the rope hauls you up when too low (m/s^2)
var ground_lift_speed := 5.0     # upward speed asked for per metre below the clearance (1/s)

# ---- swing: release ----
var release_fwd := 4.0           # forward speed added on release (m/s)
var release_up := 5.0            # upward speed added on release, scaled by how much you are rising (m/s)
var release_fwd_cap := 39.0      # forward boost never pushes you past this (m/s)
var release_slick := 1.0         # seconds of low ground friction after a fling lands
var fling_window := 4.0          # a landing within this long after release counts as a fling landing (s)
var auto_release_behind := 0.6   # auto-release when the anchor is this far behind (0 = overhead, 1 = straight behind)
var auto_release_close := 2.5    # auto-release when this close to the anchor (m)
var min_swing_time := 0.25       # no auto-release during the first moments of a swing (s)

# ---- zip ----
var zip_speed := 40.0            # top speed while reeling in (m/s)
var zip_blend := 6.0             # how fast velocity blends toward the anchor (1/s): ~0.2 s to 63%, ~0.7 s to 95%
var zip_stop_dist := 3.5         # let go this close to the anchor (m)
var zip_hop := 5.0               # upward pop when the zip ends (m/s)
var zip_exit_keep := 0.65         # fraction of zip speed kept when you arrive
var zip_ledge_reach := 3.0       # zip aimed at a wall this close under its top edge goes for the edge instead (m); 0 = off
var zip_ledge_clear := 1.0       # the arrival pop carries your feet this far above that edge (m)
var zip_ledge_push := 5.0        # speed onto the top once your feet are above the edge (m/s)

# ---- geyser ----
var geyser_speed := 21.0         # upward launch speed (m/s)

# ---- energy ----
var attach_cost := 8.0
var swing_drain := 5.0           # per second
var zip_drain := 10.0            # per second
var geyser_cost := 32.0

var geyser_wait := 1.5           # s between two geysers (not during the ultimate): enough to hang, not to climb for ever
var surge_speed := 30.0          # the sidestep: m/s along the keys, at once ...
var surge_hop := 7.0             # ... m/s up: a metre off the ground
var surge_wait := 1.0
var surge_cost := 20.0

var geyser_cd := 0.0
var mode := 0  # 0 none, 1 swing, 2 zip
var anchor := Vector3.ZERO
var rope_len := 0.0
var rope_target := 0.0
var mode_time := 0.0
var since_fling := 99.0
var ledge_y := NAN               # zip only: height of the top edge the zip is going for (NAN = a plain zip)
var ledge_in := Vector3.ZERO     # zip only: horizontal direction from that edge onto the top
var mantle_left := 0.0           # seconds left in which the arrival pop may still carry you onto the top
var fx  # res://scripts/looks/water/kit_fx.gd: tendril, droplets, geyser, spray


func title() -> String:
	return "WATER"


func help() -> Array:
	return [
		"LMB (hold) Tendril swing: auto-latches up ahead. Look where you want to go. Let go on the way up to fling",
		"RMB (hold) Tendril zip: reel yourself to what you aim at, pop off with your speed",
		"Q / Shift  Geyser: a water spout throws you upward. With A, D or S held it throws you that way, low and fast",
	]


func enter() -> void:
	fx = load("res://scripts/looks/water/kit_fx.gd").new()
	fx.setup(p)
	p.add_child(fx)


func exit() -> void:
	mode = 0
	if is_instance_valid(fx):
		fx.queue_free()


func vis() -> Dictionary:
	return {"mode": ["", "swing", "zip"][mode], "since_cast": since_cast, "target": anchor}


func gravity_scale() -> float:
	return swing_gravity if mode == 1 else 1.0


func on_land(_vel: Vector3) -> void:
	if since_fling < fling_window:
		p.no_friction = maxf(p.no_friction, release_slick)
		since_fling = 99.0


# ---------------------------------------------------------------- anchor picking

## Returns {"ok": bool, "pos": Vector3}. For a swing, a crosshair hit is only used
## directly when it is above you; otherwise a cone of rays up and ahead is searched.
func _find_anchor(for_swing: bool) -> Dictionary:
	var origin: Vector3 = p.global_position
	var aim: Dictionary = p.aim_ray(tendril_range)
	if not aim.is_empty():
		var ap: Vector3 = aim.position
		if not for_swing or ap.y - origin.y >= anchor_min_above:
			return {"ok": true, "pos": ap}

	var fwd: Vector3 = p.flat_forward()
	var start := origin + Vector3.UP * 0.5
	var best_score := -INF
	var best := Vector3.ZERO
	for yaw_deg: float in assist_yaws:
		var flat := fwd.rotated(Vector3.UP, deg_to_rad(yaw_deg))
		for pitch_deg: float in assist_pitches:
			var pr := deg_to_rad(pitch_deg)
			var dir := flat * cos(pr) + Vector3.UP * sin(pr)
			var hit: Dictionary = p.ray(start, start + dir * tendril_range)
			if hit.is_empty():
				continue
			var hp: Vector3 = hit.position
			if hp.y - origin.y < anchor_min_above:
				continue
			var dist := hp.distance_to(origin)
			if dist < rope_min:
				continue
			var score := 1.0
			score -= absf(pitch_deg - assist_ideal_pitch) / 90.0
			score -= absf(yaw_deg) / 90.0
			score -= absf(dist - assist_ideal_dist) / tendril_range
			if score > best_score:
				best_score = score
				best = hp
	if best_score > -INF:
		return {"ok": true, "pos": best}
	if not aim.is_empty() and not for_swing:
		# Zip can go to a low point; a swing needs something above you.
		return {"ok": true, "pos": aim.position}
	return {"ok": false, "pos": Vector3.ZERO}


func _attach(new_mode: int) -> void:
	var found := _find_anchor(new_mode == 1)
	if not found.ok or not p.spend(attach_cost):
		return
	mode = new_mode
	mode_time = 0.0
	anchor = found.pos
	ledge_y = NAN
	if mode == 2 and zip_ledge_reach > 0.0:
		_find_ledge()
	if is_instance_valid(fx):
		fx.cast(anchor, mode == 2)
	if mode != 1:
		return

	# Start with the rope exactly as long as it is now, so attaching never yanks.
	var pos: Vector3 = p.global_position
	rope_len = (pos - _plane_anchor()).length()
	rope_target = maxf(rope_len * rope_reel_frac, rope_min)
	# Size the rope so the bottom of the arc clears the floor below us.
	var floor_hit: Dictionary = p.ray(pos, pos + Vector3.DOWN * 80.0)
	if not floor_hit.is_empty():
		var fp: Vector3 = floor_hit.position
		var room: float = anchor.y - (fp.y + p.HALF_HEIGHT + ground_clearance)
		rope_target = clampf(room, rope_min, rope_target)
	if p.is_on_floor():
		p.velocity.y = maxf(p.velocity.y, attach_hop)


## Zip aimed at a wall just under its top: move the anchor to the outer edge of that top, so
## the rope pulls you to the lip (not under it) and the arrival pop can set you down on top.
func _find_ledge() -> void:
	var aim: Dictionary = p.aim_ray(tendril_range)
	if aim.is_empty() or aim.position.distance_to(anchor) > 0.05 or absf(aim.normal.y) > 0.6:
		return
	var out := Vector3(aim.normal.x, 0, aim.normal.z).normalized()
	var ap: Vector3 = aim.position
	# a standable top within reach above the aim point, just inside the wall face?
	var top: Dictionary = p.ray(ap - out * 0.5 + Vector3.UP * zip_ledge_reach, ap - out * 0.5)
	if top.is_empty() or top.normal.y < 0.7:
		return
	var y: float = top.position.y
	# headroom on top for a body
	if not p.ray(top.position + Vector3.UP * 0.1, top.position + Vector3.UP * 2.2).is_empty():
		return
	# the top may stick out past the face (a lip): walk outward to its outer edge
	var edge := 0.0
	for i in range(1, 7):
		var q: Vector3 = ap + out * (i * 0.4)
		var h: Dictionary = p.ray(Vector3(q.x, y + 0.5, q.z), Vector3(q.x, y - 0.5, q.z))
		if h.is_empty() or h.normal.y < 0.7:
			break
		edge = i * 0.4
	anchor = Vector3(ap.x, y, ap.z) + out * (edge + 0.15)
	ledge_y = y
	ledge_in = -out


func _release() -> void:
	if mode == 1:
		var hv: Vector3 = p.hv()
		var sp := hv.length()
		if sp > 0.5:
			var add := clampf(release_fwd_cap - sp, 0.0, release_fwd)
			p.set_hv(hv * ((sp + add) / sp))
		# Letting go while rising gives the full upward kick; while falling, almost none.
		p.velocity.y += release_up * clampf(inverse_lerp(-4.0, 6.0, p.velocity.y), 0.0, 1.0)
	if mode != 0:
		since_fling = 0.0
		p.no_friction = maxf(p.no_friction, 0.3)
		if is_instance_valid(fx):
			fx.release()
	mode = 0


# ---------------------------------------------------------------- per tick

func physics(delta: float) -> void:
	since_fling += delta
	geyser_cd -= delta
	if mantle_left > 0.0:
		mantle_left -= delta
		if p.is_on_floor() or mode != 0 or is_nan(ledge_y):
			mantle_left = 0.0
		elif p.feet().y > ledge_y + 0.05:
			# feet are above the edge: step onto the top
			var on: float = p.velocity.dot(ledge_in)
			if on < zip_ledge_push:
				p.velocity += ledge_in * (zip_ledge_push - on)
			mantle_left = 0.0
			since_fling = 99.0    # a landing on the ledge grips: no fling slide off the far side
			p.no_friction = 0.0
	if Input.is_action_just_pressed("ability_1"):
		_attach(1)
	elif Input.is_action_just_pressed("ability_2"):
		_attach(2)

	if mode == 1:
		if not Input.is_action_pressed("ability_1") or not p.drain(swing_drain * delta):
			_release()
		else:
			_swing(delta)
	elif mode == 2:
		if not Input.is_action_pressed("ability_2") or not p.drain(zip_drain * delta):
			_release()
		else:
			_zip(delta)

	var in_ult: bool = p.ult != null and p.ult.is_active()      # (there the geyser is what it always was)
	var side: bool = sidestep() and not in_ult
	if Input.is_action_just_pressed("ability_3") and (geyser_cd <= 0.0 or in_ult) \
			and p.spend(surge_cost if side else geyser_cost):
		geyser_cd = surge_wait if side else geyser_wait
		if side:
			p.set_hv(p.wish_dir * maxf(p.hv().length(), surge_speed))
			p.velocity.y = maxf(p.velocity.y, surge_hop)
			p.boost(0.7)
		else:
			p.velocity.y = maxf(p.velocity.y, geyser_speed)
		var g = p.ray(p.global_position, p.global_position + Vector3.DOWN * 6.0)
		if not g.is_empty() and g.normal.y > 0.7 and not g.collider.is_in_group("water"):
			Fx.puddle(p.structures_root, g.position)
		if not g.is_empty():
			Fx.soak(p.get_tree(), g.position, 2.6)     # built earth it falls on gets slick
		if is_instance_valid(fx):
			if g.is_empty():
				fx.geyser(p.feet() + Vector3.DOWN * 3.0, false)
			else:
				fx.geyser(g.position, g.normal.y > 0.7)
		if g.is_empty():
			p.fx_event("geyser", [p.feet() + Vector3.DOWN * 3.0, false])
		else:
			p.fx_event("geyser", [g.position, g.normal.y > 0.7])


## The anchor as the rope physics sees it: slid sideways into the vertical plane we
## are looking along, so the rope gives an arc without pulling us off our line.
func _plane_anchor() -> Vector3:
	var fwd: Vector3 = p.flat_forward()
	var right := fwd.cross(Vector3.UP)
	var pos: Vector3 = p.global_position
	var to: Vector3 = anchor - pos
	return anchor - right * to.dot(right) * (1.0 - side_pull)


func _swing(delta: float) -> void:
	mode_time += delta
	var pos: Vector3 = p.global_position
	var fwd: Vector3 = p.flat_forward()
	var to: Vector3 = anchor - pos
	var dist := to.length()

	# Auto-release: swung well past the anchor, or right on top of it.
	if dist < auto_release_close:
		_release()
		return
	if mode_time > min_swing_time and (to / dist).dot(fwd) < -auto_release_behind:
		_release()
		return

	var v: Vector3 = p.velocity
	p.no_friction = maxf(p.no_friction, 0.2)
	p.steer_lock = 0.1   # the swing steers by where you look

	# 1. Steer: turn the horizontal velocity toward where the camera looks, keeping speed.
	var hv := Vector3(v.x, 0, v.z)
	var sp := hv.length()
	if sp > 0.5:
		var side: Vector3 = fwd.cross(Vector3.UP)
		var toward: Vector3 = (fwd + side * p.wish_dir.dot(side) * swing_lean).normalized()
		var ang := hv.signed_angle_to(toward, Vector3.UP)
		hv = hv.rotated(Vector3.UP, ang * (1.0 - exp(-steer_rate * delta)))
	# 2. Push along the look direction until the cap, plus a little from WASD.
	var along := hv.dot(fwd)
	var wish: Vector3 = p.wish_dir
	if p.pushing(hv) < p.brake_dot:
		hv = hv.move_toward(Vector3.ZERO, swing_brake * delta)
	elif along < swing_max_speed:
		hv += fwd * minf(swing_accel * delta, swing_max_speed - along)
	if wish != Vector3.ZERO and hv.length() < swing_max_speed:
		hv += wish * swing_pump * delta
	v.x = hv.x
	v.z = hv.z

	# 3. Rope: when taut, bend outward motion into the arc without losing speed,
	#    and pull back softly on any stretch. Never a hard position snap.
	rope_len = move_toward(rope_len, rope_target, rope_reel_speed * delta)
	var off: Vector3 = pos - _plane_anchor()
	var d := off.length()
	if d > rope_len and d > 0.01:
		var r := off / d
		var vr := v.dot(r)
		if vr > 0.0:
			var speed := v.length()
			var tangent := v - r * vr
			if tangent.length() > 0.1:
				tangent = tangent.normalized() * speed
			v = v.lerp(tangent, 1.0 - exp(-rope_stiffness * delta))
		v -= r * minf(d - rope_len, rope_max_stretch) * rope_spring * delta

	# 4. Soft speed cap: bleed off anything above the cap, never clamp.
	var total := v.length()
	if total > swing_max_speed:
		v *= move_toward(total, swing_max_speed, overspeed_drag * delta) / total

	# 5. Stay off the floor: haul up and shorten the rope when the arc gets too low.
	var down: Dictionary = p.ray(pos, pos + Vector3.DOWN * (p.HALF_HEIGHT + ground_clearance))
	if not down.is_empty():
		var dp: Vector3 = down.position
		var deficit: float = ground_clearance - (pos.y - p.HALF_HEIGHT - dp.y)
		if deficit > 0.0:
			var want := deficit * ground_lift_speed
			if v.y < want:
				v.y = move_toward(v.y, want, ground_lift * delta)
			rope_len = maxf(rope_min, rope_len - rope_reel_speed * 2.0 * delta)
			rope_target = minf(rope_target, rope_len)

	p.velocity = v


func _zip(delta: float) -> void:
	mode_time += delta
	p.steer_lock = 0.1   # the zip pulls you along the rope
	var to: Vector3 = anchor - p.global_position
	var dist := to.length()
	var real: Vector3 = p.get_real_velocity()
	var blocked := mode_time > 0.4 and real.length() < 2.0
	if dist < zip_stop_dist or blocked:
		# Arrive with momentum and a small hop so you can chain or mantle.
		var v: Vector3 = p.velocity
		if not blocked:
			v *= zip_exit_keep
		v.y = maxf(v.y, 0.0) + zip_hop
		var rise: float = ledge_y - p.feet().y if not is_nan(ledge_y) else -99.0
		if rise > -0.5 and rise < 8.0:
			# Going for a top edge: leave the rope on an arc that puts your feet over the edge
			# and about a metre onto the top, instead of popping up the wall and sliding back.
			# The wall takes your speed toward it on the way up, so the push onto the top is
			# given when your feet pass the edge (see physics()).
			var g: float = maxf(p.gravity, 1.0)
			v = Vector3(v.x * 0.3, sqrt(2.0 * g * (maxf(rise, 0.0) + zip_ledge_clear)), v.z * 0.3)
			mantle_left = 1.2
		p.velocity = v
		_release()
		return
	p.velocity = p.velocity.lerp(to / dist * zip_speed, 1.0 - exp(-zip_blend * delta))


func frame(delta: float) -> void:
	if not is_instance_valid(fx):
		return
	# Visual only: how taut the rope is (1 = under load, 0 = slack), read from the swing state.
	var tension := 1.0
	if mode == 1:
		var d: float = (p.global_position - _plane_anchor()).length()
		tension = clampf((d - rope_len) / 1.5 + 1.0, 0.0, 1.0)
	fx.update(delta, tension, mode == 2)

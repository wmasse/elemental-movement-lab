extends "res://scripts/ultimates/base.gd"
## FIRE ultimate: "PHOENIX". One shot, three beats:
##
##   RISE   wings of flame unfurl and she is thrown straight up, to `rise_height` above where she
##          stood (less under a ceiling: a ray looks up every tick and the climb stops below rock)
##          ... leaning along the keys she holds, so the climb is not a straight line to aim at
##   HANG   a tenth of a second at the top, only to turn over
##   DIVE   a burning dive steered by where you LOOK: the travel direction swings toward the aim at
##          `dive_turn`, the speed ramps to `dive_speed`. It always points at least `dive_min_angle`
##          below the horizon and lasts at most `dive_max_time`, so it cannot be flown level or
##          out of the world: left alone it becomes an ordinary fall with (capped) momentum
##   IMPACT the first thing she hits: a big blast (melts ice, boils puddles, chips or breaks built
##          earth) and the dive speed turns into speed ALONG the ground, the way her keys point,
##          friction off for a moment, with a full tank
##
## All of it takes one to two seconds. Her flames stop shots from the launch to the landing
## (blocks()), except from someone close enough to stand in them. Space in the dive pulls out of it.
## A dive with nothing under it turns back toward where she launched, so it cannot end in the void.
##
## Everything is closed-loop: this file writes p.velocity itself every tick of the three phases
## (after the kit has run), so nothing the kit or gravity adds can build up. Fuel is free
## (hold_energy). The normal fire kit keeps working but cannot fight the ult: LMB jet, Space hover,
## RMB blast and the afterburner only add to a velocity that is replaced on the same tick; their
## flames still draw, and the RMB blast still hits structures.
## Pressing X again (after ult_system.cancel_after) drops out early: no blast, capped momentum.
##
## Other players: the diver's machine sends one-shot events through p.fx_event ("ult_start",
## "ult_apex", "ult_dive", "ult_impact", "ult_end", and "ult_now" for a newcomer); on every other machine remote_fx() (static,
## below) turns them into the same look on that player's remote body (scripts/looks/ult_fire/
## remote.gd). The `mirror` copy the framework makes there (scripts/ultimates/remote.gd) draws nothing:
## it only answers blocks() for that machine's shots. Movement and melted / broken structures already travel through the normal channels.

const Look = preload("res://scripts/looks/ult_fire/phoenix.gd")
const Remote = preload("res://scripts/looks/ult_fire/remote.gd")
const REMOTE_NODE := "UltFireRemote"
const Fx = preload("res://scripts/fx.gd")

enum { RISE, HANG, DIVE, OVER }
const PHASE_NAMES := ["rise", "hang", "dive", ""]

# ---- RISE ----
var rise_height := 14.0           # m above the launch point
var rise_speed := 55.0            # m/s: fastest climb
var rise_accel := 320.0           # m/s^2: how hard the launch kicks in
var rise_ease := 14.0              # 1/s: climb speed asked for per metre left to go (the slow-down into the apex)
var rise_min_speed := 10.0         # m/s: slowest climb, so the last metre does not take forever
var rise_max_time := 0.9          # s: the climb is over by then whatever happened
var rise_carry := 16.0            # m/s of the horizontal speed she had that is kept at launch...
var rise_lean := 16.0             # ...m/s along the keys she holds during it...
var rise_drag := 60.0             # ...and how fast the one turns into the other (m/s^2)
var ceiling_margin := 1.6         # m kept between her head and any rock or built piece above

# ---- HANG ----
var hang_time := 0.1              # s at the apex before the dive
var hang_drift := 1.2             # m/s she keeps floating up during it

# ---- DIVE ----
var dive_speed_start := 45.0      # m/s the dive begins at
var dive_speed := 65.0            # m/s top dive speed (the body's terminal_speed is 90)
var dive_accel := 55.0            # m/s^2
var dive_turn := 5.0              # rad/s: how fast the dive swings round to where you look
var dive_min_angle := 22.0        # deg below the horizon the dive always keeps
var dive_max_time := 2.0          # s: after this it is an ordinary fall
var graze_angle := 14.0           # deg: touching a wall at less than this just slides along it (no blast)

# ---- IMPACT ----
var blast_radius := 14.0          # m: ice melts, puddles boil, built earth is chipped
var blast_chip := 160.0            # damage to built earth in the whole radius (a pillar has 150)
var core_radius := 6.0            # m: inside this, built earth takes blast_core on top
var blast_core := 100.0
var exit_keep := 0.5              # share of the dive speed that becomes ground speed
var exit_min := 24.0              # m/s: ...never less than this
var exit_cap := 32.0              # m/s: ...never more than this
var exit_slick := 0.6             # s without ground friction afterwards, so the speed carries
var exit_up_cap := 12.0           # m/s: most upward speed handed over (landing on a steep slope must not fling her)
var wall_keep := 0.6              # share of that speed kept when the dive ends on a wall instead of the floor
var wall_kick := 5.0              # m/s pushed off the wall

# ---- flames that stop shots, and the way out ----
var guard_radius := 1.5           # m round her body
var pull_out_speed := 26.0        # m/s along her way when Space ends the dive ...
var pull_out_up := 5.0            # ... and up
var void_probe := 90.0            # m: a dive that would meet nothing within this...
var void_time := 0.2              # ...for this long (s) turns back to where she launched
var void_back := 20.0             # m/s back...
var void_up := 14.0               # ...and up

# ---- camera ----
var dive_fov := 10.0              # degrees of extra field of view at full dive speed
var rise_fov := 5.0               # ...and during the launch

var mirror := false                # on another player's copy (see the top): only blocks()
var phase := RISE
var look_fx                        # scripts/looks/ult_fire/phoenix.gd
var apex_height := 0.0             # measured: metres climbed (for tests / tuning)
var top_dive_speed := 0.0          # measured
var exit_speed := 0.0              # measured: ground speed handed over at impact (0 = no impact)
var impact_point := Vector3.ZERO
var _phase_t := 0.0
var _start_y := 0.0
var _top_y := 0.0
var _vy := 0.0
var _hv := Vector3.ZERO
var _dir := Vector3.DOWN
var _speed := 0.0
var _fov := 0.0
var _ended := false
var _heat_t := 0.0
var _start := Vector3.ZERO
var _void_t := 0.0


func title() -> String:
	return "PHOENIX"


func help() -> String:
	return "X  Phoenix: launch on wings of flame that stop shots, then dive where you look. Space pulls out of the dive"


func duration() -> float:
	return rise_max_time + hang_time + dive_max_time


func can_start() -> bool:
	return p.el_name == "fire"


func start() -> void:
	mirror = p.get("remote") == true
	if mirror:
		return
	phase = RISE
	_start = p.global_position
	_phase_t = 0.0
	_start_y = p.global_position.y
	_top_y = _start_y + rise_height
	_vy = clampf(p.velocity.y, 0.0, rise_speed)
	_hv = p.hv().limit_length(rise_carry)
	_dir = Vector3.UP
	_look_up()
	look_fx = Look.new()
	p.add_child(look_fx)
	look_fx.setup(p)
	look_fx.launch(p.feet(), p.is_on_floor())
	p.fx_event("ult_start", [p.feet(), p.is_on_floor()])


## Someone joined while she is in the air (ult_system.gd asks a few times over the first two
## seconds, until the newcomer knows this player): where the flight is right now. Everyone who
## already shows it ignores this.
func announce() -> void:
	if phase != OVER and not mirror:
		p.fx_event("ult_now", [phase, _phase_t, _dir])


func end(clean: bool) -> void:
	if mirror:
		return
	if _ended:
		if not clean and is_instance_valid(look_fx):
			look_fx.queue_free()
		return
	_ended = true
	if phase != OVER and is_instance_valid(p):
		# Dropped out early (X again, the timer, an element switch): never leave launch or dive
		# speed uncapped.
		var v: Vector3 = p.velocity
		if phase == RISE or phase == HANG:
			v.y = minf(v.y, 10.0)
		p.velocity = v.limit_length(exit_cap)
	if phase != OVER and is_instance_valid(p):
		p.fx_event("ult_end", [])      # (after an impact the others already know)
	phase = OVER
	if is_instance_valid(look_fx):
		if clean:
			look_fx.release()
		else:
			look_fx.queue_free()


func lingering() -> bool:
	return is_instance_valid(look_fx) and not look_fx.done()


## For the character: "ult_phase" is "rise" / "hang" / "dive"; "ult_dir" is the unit travel
## direction (straight up while rising); "ult_k" runs 0..1 through the current phase.
func anim_state() -> Dictionary:
	if mirror:
		return {}       # (the character reads the copy's flight from UltFireRemote)
	return {"ult_phase": PHASE_NAMES[phase], "ult_dir": _dir, "ult_k": _phase_k()}


func fov_kick() -> float:
	return _fov


## Do the flames stop something travelling from `from` to `to`? For as long as she flies. On another
## player's machine the flight is the one drawn there, so what stops a shot is what the shooter sees.
func blocks(from: Vector3, to: Vector3) -> bool:
	if not is_instance_valid(p):
		return false
	if mirror:
		var bird = p.get_node_or_null(REMOTE_NODE)
		if bird == null or bird.phase == "":
			return false
	elif not active or phase == OVER:
		return false
	var at: Vector3 = p.visual_position()
	var low := at - Vector3.UP * 0.5
	var high := at + Vector3.UP * 0.5
	if from.distance_to(Geometry3D.get_closest_point_to_segment(from, low, high)) <= guard_radius:
		return false                     # from inside the flames
	var near := Geometry3D.get_closest_points_between_segments(from, to, low, high)
	return near[0].distance_to(near[1]) <= guard_radius


func _phase_k() -> float:
	match phase:
		RISE:
			return clampf((p.global_position.y - _start_y) / maxf(_top_y - _start_y, 0.5), 0.0, 1.0)
		HANG:
			return clampf(_phase_t / maxf(hang_time, 0.01), 0.0, 1.0)
		DIVE:
			return clampf((_speed - dive_speed_start) / maxf(dive_speed - dive_speed_start, 0.01), 0.0, 1.0)
	return 0.0


# ---------------------------------------------------------------- physics

func physics(delta: float) -> void:
	if mirror or phase == OVER:
		return
	hold_energy()
	_phase_t += delta
	p.steer_lock = maxf(p.steer_lock, 0.1)       # no free air steering under the ult's own control
	p.no_friction = maxf(p.no_friction, 0.15)
	match phase:
		RISE:
			_rise(delta)
		HANG:
			_hang(delta)
		DIVE:
			_dive(delta)


## Lower the top of the climb to stay under whatever is overhead (rock, arches, built pieces).
func _look_up() -> void:
	var pos: Vector3 = p.global_position
	var want := _top_y - pos.y
	if want <= 0.0:
		return
	var hit: Dictionary = p.ray(pos, pos + Vector3.UP * (want + p.HALF_HEIGHT + ceiling_margin + 0.5))
	if not hit.is_empty():
		var hp: Vector3 = hit.position
		_top_y = minf(_top_y, hp.y - p.HALF_HEIGHT - ceiling_margin)


func _rise(delta: float) -> void:
	_look_up()
	var pos: Vector3 = p.global_position
	var left := _top_y - pos.y
	var bumped: bool = p.is_on_ceiling()
	if left <= 0.25 or bumped or _phase_t >= rise_max_time:
		apex_height = pos.y - _start_y
		_set_phase(HANG)
		_vy = minf(_vy, hang_drift) if not bumped else 0.0
		p.velocity = _hv + Vector3.UP * _vy
		if is_instance_valid(look_fx):
			look_fx.apex()
		p.fx_event("ult_apex", [])
		return
	var want := clampf(left * rise_ease, rise_min_speed, rise_speed)
	_vy = move_toward(_vy, want, rise_accel * delta)
	_hv = _hv.move_toward(p.wish_dir * rise_lean, rise_drag * delta)
	p.velocity = _hv + Vector3.UP * _vy


func _hang(delta: float) -> void:
	_vy = move_toward(_vy, 0.0, 4.0 * delta)
	_hv = _hv.move_toward(p.wish_dir * rise_lean, rise_drag * delta)
	p.velocity = _hv + Vector3.UP * _vy
	apex_height = maxf(apex_height, p.global_position.y - _start_y)
	if _phase_t >= hang_time:
		_set_phase(DIVE)
		_dir = _keep_down(p.cam_forward())
		_speed = dive_speed_start
		p.velocity = _dir * _speed
		if is_instance_valid(look_fx):
			look_fx.dive_start(_dir)
		p.fx_event("ult_dive", [_dir])


func _dive(delta: float) -> void:
	# The body has just moved with last tick's dive velocity: did it hit something?
	var n := Vector3.ZERO
	var at := Vector3.ZERO
	if p.is_on_floor():
		n = p.get_floor_normal()
		at = p.feet()
	elif _phase_t > 0.05:
		var sin_graze := sin(deg_to_rad(graze_angle))
		for i in p.get_slide_collision_count():
			var c: KinematicCollision3D = p.get_slide_collision(i)
			var cn: Vector3 = c.get_normal()
			if -_dir.dot(cn) > sin_graze:
				n = cn
				at = c.get_position()
				break
	if n != Vector3.ZERO:
		_impact(at, n)
		return
	if Input.is_action_just_pressed("jump"):
		var on := Vector3(_dir.x, 0.0, _dir.z)
		on = on.normalized() if on.length() > 0.25 else p.flat_forward()
		_leave(on * pull_out_speed + Vector3.UP * pull_out_up)
		return
	var ahead: Vector3 = p.global_position
	_void_t = _void_t + delta if p.ray(ahead, ahead + _dir * void_probe).is_empty() else 0.0
	if _void_t >= void_time:
		var back := _start - ahead
		back.y = 0.0
		_leave(back.limit_length(1.0) * void_back + Vector3.UP * void_up)
		return
	if _phase_t >= dive_max_time:
		finish()                       # end(true) caps the speed: an ordinary fall from here
		return
	var want := _keep_down(p.cam_forward())
	var ang := _dir.angle_to(want)
	if ang > 0.0001:
		_dir = _dir.slerp(want, minf(1.0, dive_turn * delta / ang)).normalized()
	_dir = _keep_down(_dir)
	_speed = move_toward(_speed, dive_speed, dive_accel * delta)
	top_dive_speed = maxf(top_dive_speed, _speed)
	_heat_t += delta
	if _heat_t >= 0.05:
		# she burns her way through whatever ice and water she passes
		var at_p: Vector3 = p.global_position
		Fx.heat(p.get_tree(), at_p, at_p - _dir * 4.0, 3.5, 12.0 * _heat_t)
		_heat_t = 0.0
	p.velocity = _dir * _speed


## Out of the dive without a landing, at this speed and with a full tank.
func _leave(v: Vector3) -> void:
	p.velocity = v
	_energy_was = p.max_energy
	finish()


## `d` turned down, if needed, until it points at least dive_min_angle below the horizon.
func _keep_down(d: Vector3) -> Vector3:
	var a := deg_to_rad(dive_min_angle)
	if d.y <= -sin(a):
		return d.normalized()
	var flat := Vector3(d.x, 0.0, d.z)
	if flat.length() < 0.001:
		flat = p.flat_forward()
	return (flat.normalized() * cos(a) + Vector3.DOWN * sin(a)).normalized()


func _impact(at: Vector3, n: Vector3) -> void:
	impact_point = at
	var tree: SceneTree = p.get_tree()
	# Built earth near the middle takes the extra first (earth only: a second fire hit on ice
	# would boil away the puddle its melting has just left); then everything in the radius.
	for st in tree.get_nodes_in_group("structure"):
		if is_instance_valid(st) and st.element == "earth" \
				and st.global_position.distance_to(at) <= core_radius + st.reach:
			st.hit(blast_core, "fire")
	Fx.damage_radius(tree, at, blast_radius, blast_chip, "fire")
	if is_instance_valid(look_fx):
		look_fx.impact(at, n, blast_radius)
	p.fx_event("ult_impact", [at, n, blast_radius])

	# The dive speed becomes speed along the ground, in the direction she was travelling
	# (a near-vertical dive goes where she is looking).
	var sp := clampf(_speed * exit_keep, exit_min, exit_cap)
	var flat := Vector3(_dir.x, 0.0, _dir.z)
	if flat.length() < 0.25:
		flat = p.flat_forward()
	flat = flat.normalized()
	var v: Vector3
	if n.y > 0.5:
		if p.wish_dir != Vector3.ZERO:
			flat = p.wish_dir           # she leaves the crater the way the keys say
		var along := flat.slide(n)
		v = (along.normalized() if along.length() > 0.01 else flat) * sp
	else:
		# A wall: carry on along it, pushed clear of it; head-on, bounce back off it.
		var along2 := _dir.slide(n)
		if along2.length() > 0.3:
			v = along2.normalized() * sp * wall_keep + n * wall_kick
		else:
			v = n * sp * 0.4 + Vector3.UP * 6.0
	v.y = minf(v.y, exit_up_cap)
	p.velocity = v
	exit_speed = v.length()
	p.no_friction = maxf(p.no_friction, exit_slick)
	phase = OVER
	_energy_was = p.max_energy           # the landing refuels her (release_energy() hands this back)
	finish()


func _set_phase(ph: int) -> void:
	phase = ph
	_phase_t = 0.0


# ---------------------------------------------------------------- visuals

func frame(delta: float) -> void:
	if mirror:
		return
	var want := 0.0
	if active:
		if phase == DIVE:
			want = dive_fov * clampf(_speed / dive_speed, 0.0, 1.0)
		elif phase == RISE:
			want = rise_fov * clampf(_vy / rise_speed, 0.0, 1.0)
	_fov = lerpf(_fov, want, 1.0 - exp(-8.0 * delta))
	if is_instance_valid(look_fx):
		look_fx.update(delta, PHASE_NAMES[phase] if active else "", _phase_k() if active else 0.0, _dir)


# ---------------------------------------------------------------- other players (multiplayer)

## Show another player's Phoenix on their remote body. Called by the ult framework
## (scripts/ultimates/remote.gd fx()) with the events above as they arrive from that player's
## machine. The framework's own "ult_on" / "ult_off" only make the `mirror` copy that answers blocks():
## the look is driven by these events, not by a second ult object. Arguments come from another machine, so they are checked; anything malformed or
## out of order is ignored. Returns true when the event was one of ours.
static func remote_fx(body, what: String, a: Array) -> bool:
	if body == null or not is_instance_valid(body) or not what.begins_with("ult_"):
		return false
	var node = body.get_node_or_null(REMOTE_NODE)
	match what:
		"ult_start":
			if a.size() != 2 or typeof(a[0]) != TYPE_VECTOR3 or typeof(a[1]) != TYPE_BOOL or not a[0].is_finite():
				return false
			if node != null:
				node._free_all()
				node.name = REMOTE_NODE + "Old"
			node = Remote.new()
			node.name = REMOTE_NODE
			body.add_child(node)
			node.begin(body, a[0], a[1])
			return true
		"ult_now":
			if a.size() != 3 or typeof(a[0]) != TYPE_INT or a[0] < RISE or a[0] > DIVE \
					or typeof(a[1]) != TYPE_FLOAT or not is_finite(a[1]) \
					or typeof(a[2]) != TYPE_VECTOR3 or not a[2].is_finite() or a[2].length() < 0.5:
				return false
			if node == null and body.el_name == "fire":
				node = Remote.new()
				node.name = REMOTE_NODE
				body.add_child(node)
				node.join(body, PHASE_NAMES[a[0]], clampf(a[1], 0.0, 5.0), a[2].normalized())
			return true
		"ult_apex", "ult_end":
			if a.size() != 0:
				return false
		"ult_dive":
			if a.size() != 1 or typeof(a[0]) != TYPE_VECTOR3 or not a[0].is_finite() or a[0].length() < 0.5:
				return false
		"ult_impact":
			if a.size() != 3 or typeof(a[0]) != TYPE_VECTOR3 or typeof(a[1]) != TYPE_VECTOR3 \
					or typeof(a[2]) != TYPE_FLOAT or not a[0].is_finite() or not a[1].is_finite() \
					or not is_finite(a[2]):
				return false
		_:
			return false
	if node == null and (what == "ult_apex" or what == "ult_dive"):
		# Joined in the middle of this Phoenix (its "ult_start" was before our time): show the
		# rest of the flight instead of a plain figure falling out of the sky.
		node = Remote.new()
		node.name = REMOTE_NODE
		body.add_child(node)
		node.begin(body, body.global_position - Vector3(0, 0.9, 0), false)
	if node != null:
		node.event(what, a)
	return true

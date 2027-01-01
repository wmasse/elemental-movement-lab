extends "res://scripts/ultimates/base.gd"
## WATER ultimate: "EIGHT ARMS". Eight octopus arms grow from Sael's back and CARRY her: she
## hangs low between the arms that are planted, and every bit of speed comes from their pulls.
##
## How it moves (one closed-loop velocity controller, scaled by how many arms are holding):
##   - The arms plant on real surfaces within `reach`: the ground ahead, walls, arches, builds.
##     They work in two alternating groups of four on a beat (`beat` seconds): a group is thrown
##     ahead, grips, and hauls; the body surges (`speed_hi`), glides and sags (`speed_lo`) until
##     the other group lands. An arm lets go when its hold has passed behind its place in the
##     stride, is out of reach or out of sight, and waits cocked for its group's next beat.
##   - WASD steers with full authority: the target velocity is always where the keys point
##     (camera-relative), sideways drift is cancelled hard, releasing the keys stops her.
##   - Her height comes from the holds: over ground she hangs `stand` m above it (dipping on
##     every pull); over a gap she hangs between the holds on either side; against a wall the
##     arms climb it (push into it, or look up and press W) and carry her over the top.
##   - Nothing in reach = no grip = ordinary falling. The arms never fly her: she cannot rise
##     above what they hold. Space is a LEAP (the arms shove off; they catch what they can reach
##     again on the way down). Ctrl / C presses her flat to the ground.
## Her normal kit stays: swing and zip cost nothing and are stronger while the arms are out.
##
## Three feels to try: set STYLE below, or start the game with `-- --waterult=stride|scramble|swing`.
##
## Guard (hook for a future mode, no combat here): hold RMB while not zipping, or V. All but
## `guard_keep` arms fan into a shield in front of her; `shield` is an Area3D other code can
## query, and blocks(from, to) says whether a segment is stopped by the shield or by an arm.
##
## Other players' machines run a second copy of this object on her remote body (mirror mode):
## the same arms plant by the same rules round that body, steered by its velocity.

const Arms = preload("res://scripts/looks/ult_water/arms.gd")

const N := 8
enum { FREE, THROW, HOLD, GUARD }
const SHIELD_LAYER := 1 << 8      # physics layer 9: "ultimate shields" (nothing collides with it by default)

# ---- THE FEEL: which variant (the owner's choice) ----
const STYLE_STRIDE := "stride"        # heavy octopus stride: four arms land, she surges and sags (default)
const STYLE_SCRAMBLE := "scramble"    # fast scramble: short quick steps, nearly even speed, very low
const STYLE_SWING := "swing"          # swing-biased: long arms go for walls and arches and she swings under them
const STYLE := STYLE_STRIDE
const STYLES := {
	"stride": {},
	"scramble": {"beat": 0.15, "speed_lo": 24.0, "speed_hi": 29.0, "stand": 0.7, "bob": 0.12, "reach": 7.0,
		"pull_accel": 60.0, "glide_decel": 20.0, "fov_pull": 0.6, "side_scale": 0.85},
	"swing": {"beat": 0.3, "speed_lo": 16.0, "speed_hi": 27.0, "reach": 9.0, "reach_high": 17.0, "high_bias": 1.0,
		"pendulum": true, "stand": 1.2, "leap_up": 14.0},
}

# ---- how long ----
var ult_duration := 10.0          # s

# ---- the stride ----
var reach := 9.0                  # m: how far an arm reaches for a hold
var reach_high := 0.0             # m: extra-long reach for holds overhead (swing style), 0 = same as reach
var high_bias := 0.0              # 1: front and middle arms look for overhead holds first (swing style)
var pendulum := false             # swing style: hanging under overhead holds with no ground below, she swings
var beat := 0.28                  # s between one group of arms landing and the other
var speed_hi := 27.0              # m/s just after a pull
var speed_lo := 16.0              # m/s she has sagged to by the time the next group lands
var pull_accel := 85.0            # m/s^2 while the arms haul (at full grip)
var glide_decel := 26.0           # m/s^2 she loses between pulls
var drive_fade := 0.9             # the pull fades over this share of the beat
var steer_accel := 95.0           # m/s^2 cancelling sideways drift: the turn authority
var brake_accel := 48.0           # m/s^2 to a stop when no key is held
var side_scale := 1.0             # how wide the arms plant (1 = wide octopus stance)
var hold_slack := 1.1             # an arm keeps its hold until it is this many times its reach away
var throw_min := 0.07             # s: shortest / longest flight of an arm to its hold
var throw_max := 0.15
var tip_speed := 70.0             # m/s: how fast an arm flies to its hold
var grip_full := 2.0              # arms holding for full strength
var guard_speed_mult := 0.55      # movement speed while the shield is up
var end_slick := 0.6              # s of low ground friction after the ult ends (momentum carries)
var fov_pull := 1.6               # deg of FOV kick on each pull

# ---- her height ----
var stand := 1.05                 # m: feet above the ground under her (she hangs between the arms)
var crouch := 0.25                # m: the same while Ctrl / C is held
var bob := 0.28                   # m: she dips this much on each pull
var floor_reach := 2.6            # m below the hang height that still counts as ground under her
var height_gain := 8.0            # 1/s: vertical speed asked for per metre off the wanted height
var rise_max := 12.0              # m/s the arms lift her at most
var sink_max := 10.0              # m/s they let her down at most
var lift_accel := 85.0            # m/s^2
var climb_speed := 13.0           # m/s up (or down) a wall
var climb_latch := 0.5             # s she stays in the climb after last touching the wall (rounding an overhang)
var ledge_out := 7.0              # m/s she is pushed out from under an overhang, to go round its lip
var above_wall_hold := 0.6        # m: she can be hauled this far above a hold on a wall or ceiling
var gap_sag := 0.5                # m: over a gap she hangs this far below the level of her holds
var ceiling_gain := 4.0           # 1/s: upward speed allowed per metre of room left under what the holds allow
var max_speed := 40.0             # m/s: anything above this bleeds off
var overspeed_drag := 16.0        # m/s^2

# ---- the leap ----
var leap_up := 12.0               # m/s
var leap_forward := 5.0           # m/s added along the keys
var leap_cooldown := 0.7          # s
var leap_free := 0.45             # s the arms stay off after a leap (at most; they grab again once she is falling)

# ---- swing style ----
var swing_pump := 16.0            # m/s^2 along the keys while swinging
var swing_reel := 3.0             # m/s the holding arms shorten while she swings (W held)
var swing_max := 32.0             # m/s

# ---- her normal kit while the arms are out (multipliers / replacements on scripts/elements/water.gd) ----
var kit_free := {"attach_cost": 0.0, "swing_drain": 0.0, "zip_drain": 0.0}
var kit_scale := {"swing_accel": 1.7, "swing_max_speed": 1.3, "zip_speed": 1.25, "zip_blend": 1.5,
	"rope_reel_speed": 1.6, "release_fwd_cap": 1.3}

# ---- guard ----
var guard_keep := 3               # arms that keep holding while the rest shield
var shield_dist := 2.1            # m in front of her
var shield_radius := 1.9          # m
var arm_block_radius := 0.45      # m: a free arm stops things passing this close to it

# Where each arm plants in the stride, as [share of the sweep ahead of her, metres to the side]:
# front pair, mid-front pair, mid-rear pair, rear pair (even = left, odd = right).
const PLANT := [[1.0, 1.5], [1.0, 1.5], [0.86, 3.3], [0.86, 3.3], [0.7, 3.5], [0.7, 3.5], [0.55, 1.9], [0.55, 1.9]]
const GROUP := [0, 1, 1, 0, 0, 1, 1, 0]        # diagonal groups, like a trot
const REST_ANGLE := [25.0, 25.0, 70.0, 70.0, 115.0, 115.0, 160.0, 160.0]   # deg off forward, standing still
const REST_RADIUS := 3.1

var arms                           # scripts/looks/ult_water/arms.gd
var shield: Area3D
var guarding := false
var grip := 0.0
var style := STYLE
var drive := 0.0                   # 1 just after a pull, fading over the beat
var holding := 0
var _state := PackedInt32Array()
var _anchor := PackedVector3Array()
var _normal := PackedVector3Array()
var _timer := PackedFloat32Array()
var _rope := PackedFloat32Array()      # swing style: length of each hold when it was taken
var _fwd := Vector3.FORWARD            # horizontal direction of travel the stride is laid out along
var _moving := false
var _beat_t := 0.0
var _group := 0
var _los_i := 0
var _climb_t := 0.0
var _ledge_t := 0.0
var _wall_n := Vector3.ZERO           # the wall she is pressed against (zero: none)
var _leap_cd := 0.0
var _leap_t := 0.0                     # > 0: in a leap, arms off
var _pulse := 0.0                      # for the FOV kick and the dip
var _ended := false
var mirror := false                # running on another player's copy (multiplayer): arms only, no control


func title() -> String:
	return "EIGHT ARMS"


func help() -> String:
	return "X  Eight Arms: octopus arms carry you. WASD to stride, push into a wall to climb it, Space leaps, Ctrl lies flat, RMB or V to shield"


func duration() -> float:
	return ult_duration


func can_start() -> bool:
	return p.el_name == "water"


func start() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--waterult="):
			style = a.substr(11)
	if STYLES.has(style):
		var st: Dictionary = STYLES[style]
		for k in st:
			set(k, st[k])
	_state.resize(N)
	_anchor.resize(N)
	_normal.resize(N)
	_timer.resize(N)
	_rope.resize(N)
	for i in N:
		_state[i] = FREE
		_timer[i] = 0.1 + 0.02 * i     # the first throws come right after the burst
	_beat_t = 0.12
	_fwd = p.flat_forward()
	arms = Arms.new()
	arms.setup(p)
	p.add_child(arms)
	arms.burst()
	mirror = p.get("remote") == true
	if mirror:
		return            # another player's copy: only the arms are drawn, nothing is changed
	override_kit(kit_free)
	scale_kit(kit_scale)

	shield = Area3D.new()
	shield.name = "UltShield"
	shield.collision_layer = SHIELD_LAYER
	shield.collision_mask = 0
	shield.monitoring = false
	shield.monitorable = false
	shield.set_meta("owner_player", p)
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = shield_radius
	cyl.height = 0.5
	cs.shape = cyl
	cs.rotation.x = PI * 0.5          # flat face toward -Z (forward)
	shield.add_child(cs)
	shield.top_level = true
	p.add_child(shield)
	# standing on the ground: a small hop so the arms have room to take her weight
	if p.is_on_floor():
		p.velocity.y = maxf(p.velocity.y, 4.5)


func end(clean: bool) -> void:
	if _ended:
		if not clean and is_instance_valid(arms):
			arms.queue_free()
		return
	_ended = true
	restore_all()
	if is_instance_valid(shield):
		shield.queue_free()
	guarding = false
	if is_instance_valid(arms):
		if clean:
			arms.retract()
			if not mirror:
				p.no_friction = maxf(p.no_friction, end_slick)
		else:
			arms.queue_free()


func lingering() -> bool:
	return is_instance_valid(arms) and not arms.done()


func anim_state() -> Dictionary:
	return {"ult_guard": guarding, "ult_grip": grip}


func fov_kick() -> float:
	return fov_pull * _pulse * clampf(p.velocity.length() / speed_hi, 0.0, 1.0)


# ---------------------------------------------------------------- physics

func physics(delta: float) -> void:
	_leap_cd -= delta
	_leap_t -= delta
	_pulse = maxf(0.0, _pulse - delta * 3.5)
	var pos: Vector3 = p.global_position
	if mirror:
		# another player's arms: laid out along where that body is going
		var rv: Vector3 = p.velocity
		var rh := Vector3(rv.x, 0.0, rv.z)
		_moving = rh.length() > 2.5 or absf(rv.y) > 3.0
		if rh.length() > 2.5:
			_fwd = rh.normalized()
		var rising: bool = rv.y > 3.0 and rh.length() < 6.0
		_wall_n = Vector3.ZERO
		if rising:
			# going up with hardly any way on: that body is climbing whatever stands in front of it
			var face: Vector3 = p.model.global_transform.basis * Vector3.FORWARD
			var wh: Dictionary = p.ray(pos, pos + face * 2.5)
			if not wh.is_empty() and absf(wh.normal.y) < 0.5:
				_wall_n = Vector3(wh.normal.x, 0.0, wh.normal.z).normalized()
		_update_arms(delta, pos, rv.normalized() if rv.length() > 2.5 else Vector3.ZERO, rising)
		return
	var kit = p.el
	var kit_mode: int = kit.mode if "mode" in kit else 0
	var want_guard: bool = Input.is_action_pressed("ult_guard") \
			or (Input.is_action_pressed("ability_2") and kit_mode != 2)
	_set_guard(want_guard)

	# ---- what the player asks for ----
	var look: Vector3 = p.cam_forward()
	var right: Vector3 = p.flat_forward().cross(Vector3.UP)
	var iv := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var wish3 := look * -iv.y + right * iv.x
	var has_input := wish3.length() > 0.05
	var amount := minf(iv.length(), 1.0)
	var wish_n := wish3.normalized() if has_input else Vector3.ZERO
	var wish_h := Vector3(wish3.x, 0.0, wish3.z)
	if wish_h.length() > 0.05:
		wish_h = wish_h.normalized()
		_fwd = wish_h
	else:
		wish_h = Vector3.ZERO
	_moving = has_input
	# pushing into a wall, or looking up it: the arms climb
	var blocked := false
	_climb_t -= delta
	if has_input and p.is_on_wall():
		var wn: Vector3 = p.get_wall_normal()
		if wn.dot(wish_h) < -0.45 and absf(wn.y) < 0.5:
			_climb_t = climb_latch
			_wall_n = Vector3(wn.x, 0.0, wn.z).normalized()
	if not has_input or _climb_t <= 0.0 or _wall_n.dot(wish_h) > -0.2:
		_climb_t = 0.0
		_wall_n = Vector3.ZERO
	else:
		blocked = true        # still on that wall (a moment off it, rounding a ledge, does not end the climb)
	var under_ledge: bool = blocked and p.is_on_ceiling()
	var climb_intent := has_input and (blocked or wish_n.y > 0.3)

	_update_arms(delta, pos, wish_n, climb_intent)

	var wall_hold := false
	var y_max := -INF              # how high the holds can carry her (body centre)
	var hold_y := 0.0              # mean height of the holds
	var stand_now := crouch if Input.is_action_pressed("slide") else stand
	for i in N:
		if _state[i] == HOLD:
			var a: Vector3 = _anchor[i]
			hold_y += a.y
			if _normal[i].y > 0.6:
				y_max = maxf(y_max, a.y + p.HALF_HEIGHT + stand + 0.4)
			else:
				wall_hold = true
				y_max = maxf(y_max, a.y + above_wall_hold)
	grip = clampf(holding / grip_full, 0.0, 1.0)
	if holding > 0:
		hold_y /= holding

	if kit_mode != 0:
		return            # swinging or zipping: her own rope does the work (boosted, see kit_scale)
	if grip <= 0.0:
		return            # nothing to hold: ordinary falling

	var v: Vector3 = p.velocity

	# ---- the leap: every arm shoves off ----
	if Input.is_action_just_pressed("jump") and _leap_cd <= 0.0:
		_leap_cd = leap_cooldown
		_leap_t = leap_free
		v.y = maxf(v.y, leap_up)
		v += wish_h * leap_forward
		for i in N:
			if _state[i] == HOLD or _state[i] == THROW:
				_state[i] = FREE
				_timer[i] = 0.0
				arms.let_go(i)
		holding = 0
		grip = 0.0
		arms.pull(1.0)
		p.velocity = v
		return

	var floor_y := _floor_y(pos, v)
	var on_ground := not is_nan(floor_y)

	# ---- swing style: hanging under overhead holds with nothing below, she is a pendulum ----
	if pendulum and wall_hold and not on_ground and not climb_intent:
		_swing(delta, pos, wish_h, has_input)
		return

	# ---- along the ground (or the wall): speed comes from the pulls ----
	drive = maxf(0.0, drive - delta / maxf(beat * drive_fade, 0.05))
	var speed := lerpf(speed_lo, speed_hi, drive) * amount * (guard_speed_mult if guarding else 1.0)
	var hv := Vector3(v.x, 0.0, v.z)
	var climbing := climb_intent and y_max > pos.y + 0.3
	if has_input and wish_h != Vector3.ZERO:
		var want := speed
		if climbing and wish_n.y > 0.3:
			want *= Vector3(wish_n.x, 0.0, wish_n.z).length()     # looking up a wall: most of the pull goes upward
		var along := hv.dot(wish_h)
		var side := hv - wish_h * along
		side = side.move_toward(Vector3.ZERO, steer_accel * grip * delta)
		if along < want:
			along = minf(along + (pull_accel if along >= 0.0 else brake_accel + pull_accel) * grip * delta, want)
		else:
			along = maxf(along - glide_decel * delta, want)
		hv = wish_h * along + side
	else:
		hv = hv.move_toward(Vector3.ZERO, brake_accel * grip * delta)
	if under_ledge:
		_ledge_t = 0.25
	_ledge_t -= delta
	if _ledge_t > 0.0 and blocked:
		hv = _wall_n * ledge_out          # under an overhang: out from the wall, to go round its lip
	v.x = hv.x
	v.z = hv.z

	# ---- height: she hangs from what the arms hold ----
	var vy := 0.0
	var dip := bob * _pulse
	if on_ground:
		var ty: float = floor_y + p.HALF_HEIGHT + stand_now - dip
		vy = clampf((ty - pos.y) * height_gain, -sink_max, rise_max)
		if climbing:
			vy = maxf(vy, climb_speed * (maxf(wish_n.y, 0.0) if not blocked else 1.0))
	elif wall_hold:
		if climbing:
			vy = climb_speed * (1.0 if blocked else wish_n.y)
		elif has_input:
			vy = climb_speed * minf(wish_n.y, 0.0)       # looking down a wall: she is let down it
	else:
		# holds on the ground only and none of it under her: she hangs across the gap
		var ty2: float = hold_y + p.HALF_HEIGHT + stand_now - gap_sag
		vy = clampf((ty2 - pos.y) * height_gain, -sink_max, rise_max)
	vy = minf(vy, maxf((y_max - pos.y) * ceiling_gain, -sink_max))
	v.y = move_toward(v.y, vy, lift_accel * grip * delta)
	if not p.is_on_floor():
		v.y += p.gravity * kit.gravity_scale() * grip * delta     # the arms carry her weight

	var total := v.length()
	if total > max_speed:
		v *= move_toward(total, max_speed, overspeed_drag * delta) / total
	p.velocity = v
	p.no_friction = maxf(p.no_friction, 0.2)
	p.steer_lock = maxf(p.steer_lock, 0.1)


## Height of the ground she hangs over (NAN: none within reach). Also read a little ahead, so a
## rising slope, a step or a low build lifts her before she meets it.
func _floor_y(pos: Vector3, v: Vector3) -> float:
	var depth: float = p.HALF_HEIGHT + stand + floor_reach
	var best := NAN
	var hit: Dictionary = p.ray(pos, pos + Vector3.DOWN * depth)
	if not hit.is_empty() and hit.normal.y > 0.35:
		best = hit.position.y
	var ahead := Vector3(v.x, 0.0, v.z) * 0.14
	if ahead.length() > 0.8:
		var top := pos + Vector3.UP * 1.2
		if p.ray(pos, top).is_empty() and p.ray(top, top + ahead).is_empty():
			var h2: Dictionary = p.ray(top + ahead, top + ahead + Vector3.DOWN * (depth + 1.2))
			if not h2.is_empty() and h2.normal.y > 0.35:
				var y2: float = h2.position.y
				if is_nan(best) or y2 > best:
					best = y2
	return best


## Swing style: she hangs from her highest holds like a weight on ropes. Gravity acts, the ropes
## only stop her moving away, W pumps along the keys and reels the arms in a little.
func _swing(delta: float, pos: Vector3, wish_h: Vector3, has_input: bool) -> void:
	var v: Vector3 = p.velocity
	if has_input:
		v += wish_h * swing_pump * delta
	for i in N:
		if _state[i] != HOLD or _normal[i].y > 0.6:
			continue
		if has_input:
			_rope[i] = maxf(_rope[i] - swing_reel * delta, 2.0)
		var to: Vector3 = _anchor[i] - pos
		var d := to.length()
		if d > _rope[i] and d > 0.01:
			var n := to / d
			var out := v.dot(n)
			if out < 0.0:
				v -= n * out                       # taut: no moving further away
			v += n * minf((d - _rope[i]) * 12.0, 20.0) * delta * 10.0
	var total := v.length()
	if total > swing_max:
		v *= swing_max / total
	p.velocity = v
	p.steer_lock = maxf(p.steer_lock, 0.1)


func _set_guard(on: bool) -> void:
	if on == guarding:
		return
	guarding = on
	if not mirror:
		p.fx_event("ult_guard", [on])      # other players see the shield (scripts/ultimates/remote.gd)
	if is_instance_valid(shield):
		shield.monitorable = on
	if not on:
		for i in N:
			if _state[i] == GUARD:
				_state[i] = FREE
				_timer[i] = 0.0
				arms.guard(i, false)


# ---------------------------------------------------------------- the arms

## Sweep of one arm's hold along the ground at the current speed: where it plants ahead of her
## minus where it lets go behind.
func _sweep() -> float:
	var sp: float = maxf(Vector3(p.velocity.x, 0.0, p.velocity.z).length(), speed_lo * 0.6)
	return clampf(0.65 * sp * 2.0 * beat, 2.5, reach * 0.85)


func _update_arms(delta: float, pos: Vector3, wish_n: Vector3, climb_intent: bool) -> void:
	var fwd := _fwd
	var rgt := fwd.cross(Vector3.UP)
	var sweep := _sweep()
	var landed := false
	holding = 0
	var busy := 0
	for i in N:
		_timer[i] -= delta
		if _state[i] == THROW and _timer[i] <= 0.0:
			_state[i] = HOLD
			_rope[i] = maxf(pos.distance_to(_anchor[i]), 2.0)
			landed = true
		if _state[i] == HOLD:
			holding += 1
		if _state[i] == HOLD or _state[i] == THROW:
			busy += 1
	if landed:
		# a group has gripped: this is the pull
		drive = 1.0
		_pulse = 1.0
		arms.pull(1.0)

	# Guard: the arms with the worst holds leave them and join the shield.
	if guarding:
		var keep := 0
		for i in N:
			if _state[i] == HOLD or _state[i] == THROW:
				keep += 1
				if keep > guard_keep:
					if _state[i] == HOLD:
						holding -= 1
					busy -= 1
					_state[i] = GUARD
					arms.guard(i, true)
			elif _state[i] == FREE and keep >= guard_keep:
				_state[i] = GUARD
				arms.guard(i, true)

	# ---- letting go ----
	_los_i = (_los_i + 1) % N
	for i in N:
		if _state[i] != HOLD:
			continue
		var to: Vector3 = _anchor[i] - pos
		var d := to.length()
		var far := reach_high if (reach_high > reach and _normal[i].y < 0.6) else reach
		var let := d > far * hold_slack
		if not let and i == _los_i and d > 1.0:
			# line of sight: an arm does not hold round a corner
			let = not p.ray(pos, pos + to * ((d - 0.5) / d)).is_empty()
		if not let and _moving and holding > 1:
			if _normal[i].y > 0.6 or not climb_intent:
				# spent: the hold has passed behind this arm's place in the stride
				var along := to.dot(fwd)
				var line: float = sweep * (PLANT[i][0] - 1.0)
				if pendulum and _normal[i].y < 0.6:
					line = -far * 0.45
				let = along < line or absf(to.dot(rgt)) > reach * 0.85
			else:
				# climbing: each pair keeps its hold above a level of its own (front pair highest)
				let = to.y < 2.6 - 1.3 * (i >> 1)
		if let:
			_state[i] = FREE
			_timer[i] = 0.05
			holding -= 1
			busy -= 1
			arms.let_go(i)

	# ---- the beat: one group is thrown at new holds ----
	if _leap_t > 0.0 and p.velocity.y > 1.0:
		return            # in a leap: arms off until she is coming down
	_beat_t -= delta
	var tick := false
	if _beat_t <= 0.0:
		_beat_t = beat * (1.0 if _moving else 1.5)
		_group = 1 - _group
		tick = true
	var urgent := 1 if busy < 2 else 0      # hardly holding anything: take a hold at once, beat or not
	for k in N:
		var i := (k * 3 + _group) % N       # walk the arms in a mixed order
		if _state[i] != FREE or _timer[i] > 0.0:
			continue
		var mine: bool = tick and GROUP[i] == _group
		if not mine:
			if urgent <= 0:
				continue
			urgent -= 1
		var found := _find_hold(i, pos, fwd, rgt, sweep, wish_n, climb_intent)
		if found.is_empty():
			_timer[i] = 0.06
			continue
		_anchor[i] = found.position
		_normal[i] = found.normal
		var travel := clampf(pos.distance_to(found.position) / tip_speed, throw_min, throw_max)
		_state[i] = THROW
		_timer[i] = travel + 0.012 * (i >> 1)       # the pairs land a beat apart, not as one slap
		busy += 1
		arms.latch(i, found.position, found.normal, _timer[i])


## A new hold for arm i, or {} when nothing is in reach.
##   moving    its place in the stride ahead of her: the ground there (a slope, a step, a build,
##             the far side of a gap), or whatever wall stands in the way, higher up for the
##             front arms; nothing below at all: a wall or arch to the side
##   climbing  up the wall first
##   still     its place on a ring round her
func _find_hold(i: int, pos: Vector3, fwd: Vector3, rgt: Vector3, sweep: float, wish_n: Vector3, climb_intent: bool) -> Dictionary:
	var side := -1.0 if i % 2 == 0 else 1.0
	var pair := i >> 1
	var chest := pos + Vector3.UP * 0.2
	var flat_to: Vector3
	if _moving:
		# aimed at where its place will be when the arm lands, and measured from where she will be
		var lead: Vector3 = (p.velocity * 0.13).limit_length(4.0)
		lead.y = 0.0
		flat_to = fwd * (sweep * PLANT[i][0]) + rgt * (side * PLANT[i][1] * side_scale) + lead
		pos += lead
	else:
		var ang := deg_to_rad(REST_ANGLE[i]) * -side
		flat_to = p.flat_forward().rotated(Vector3.UP, ang) * REST_RADIUS
	var dist := flat_to.length()
	var dir := flat_to / maxf(dist, 0.01)
	# pressed against a wall: straight up it, each pair to its own height, spread sideways; above
	# its top, onto the top
	if _wall_n != Vector3.ZERO:
		var h: float = [5.5, 4.0, 2.4, 0.9][pair]
		var along_wall: Vector3 = _wall_n.cross(Vector3.UP) * (side * [1.1, 2.6, 3.0, 1.6][pair])
		var from: Vector3 = chest + Vector3.UP * h + along_wall + _wall_n * 0.3
		if not p.ray(chest, from).is_empty():
			# an overhang above her: round its lip, from further out
			var out2 := chest + _wall_n * 2.6
			from += _wall_n * 2.6
			if not p.ray(chest, out2).is_empty() or not p.ray(out2, from).is_empty():
				from = Vector3.INF
		if from != Vector3.INF:
			var hc: Dictionary = p.ray(from, from - _wall_n * 5.5)
			if _ok(hc, pos, reach):
				return hc
			if hc.is_empty():
				var over2: Vector3 = from - _wall_n * 2.2
				var ht: Dictionary = p.ray(over2, over2 + Vector3.DOWN * (h + 1.0))
				if _ok(ht, pos, reach):
					return ht
	# overhead first (climbing, or the swing style): up along her heading, fanned out by pair
	if (climb_intent or high_bias > 0.0) and pair < 3:
		var far := reach_high if reach_high > reach else reach
		var pitch := deg_to_rad([62.0, 40.0, 22.0][pair])
		var up_dir := (dir * cos(pitch) + Vector3.UP * sin(pitch)).normalized()
		var hu: Dictionary = p.ray(chest, chest + up_dir * far)
		if _ok(hu, pos, far):
			return hu
		if climb_intent and hu.is_empty():
			# the wall ends below that: reach over its top
			var over := chest + up_dir * minf(far, reach * 0.8)
			var ho: Dictionary = p.ray(over, over + Vector3.DOWN * reach * 0.8)
			if _ok(ho, pos, reach):
				return ho
	# something standing in the way of its place in the stride
	var hw: Dictionary = p.ray(chest, chest + dir * (dist + 0.8))
	if not hw.is_empty():
		if _ok(hw, pos, reach):
			return hw
		dist = 0.0        # right against it: only the holds to the side are left
	# the ground at its place
	var top := chest + dir * dist + Vector3.UP * 0.8
	var depth: float = p.HALF_HEIGHT + stand + 4.5
	if dist > 0.0:
		var hg: Dictionary = p.ray(top, top + Vector3.DOWN * depth)
		if _ok(hg, pos, reach):
			return hg
	if not _moving:
		return {}
	# nothing below its place (a gap, a cliff): the far side, for the front arms ...
	if pair == 0 and dist > 0.0:
		var far_top := chest + dir * (reach * 0.82) + Vector3.UP * 0.8
		if p.ray(top, far_top).is_empty():
			var hf: Dictionary = p.ray(far_top, far_top + Vector3.DOWN * depth)
			if _ok(hf, pos, reach * 1.02):
				return hf
	# ... or a wall or arch to its side
	var out := (fwd * 0.45 + rgt * side * 0.85 + Vector3.UP * 0.3).normalized()
	var hs: Dictionary = p.ray(chest, chest + out * reach)
	if _ok(hs, pos, reach):
		return hs
	# ... or the ground beside her
	var near := chest + rgt * (side * 2.4) - fwd * (0.6 * pair) + Vector3.UP * 0.8
	if p.ray(chest, near).is_empty():
		var hn: Dictionary = p.ray(near, near + Vector3.DOWN * depth)
		if _ok(hn, pos, reach):
			return hn
	return {}


func _ok(hit: Dictionary, pos: Vector3, far: float) -> bool:
	if hit.is_empty():
		return false
	var d: float = pos.distance_to(hit.position)
	return d > 1.1 and d <= far


# ---------------------------------------------------------------- visuals

func frame(delta: float) -> void:
	if not is_instance_valid(arms):
		return
	var look: Vector3 = p.cam_forward()
	var centre: Vector3 = p.visual_position() + Vector3.UP * 0.3 + look * shield_dist
	arms.guard_on = guarding
	arms.move_dir = _fwd
	arms.moving = move_toward(arms.moving, 1.0 if (_moving and active) else 0.0, delta * 5.0)
	arms.update(delta, look, centre)
	if is_instance_valid(shield) and guarding:
		shield.global_transform = Transform3D(Basis.looking_at(look, Vector3.UP), centre)


# ---------------------------------------------------------------- blocking (hook for future modes)

## Is something travelling in a straight line from `from` to `to` stopped by the arms?
## Shield up: the disc in front of her. Otherwise: any arm that is not holding rock.
func blocks(from: Vector3, to: Vector3) -> bool:
	if not active or not is_instance_valid(arms):
		return false
	if guarding:
		var look: Vector3 = p.cam_forward()
		var centre: Vector3 = p.global_position + Vector3.UP * 0.3 + look * shield_dist
		var da := (from - centre).dot(look)
		var db := (to - centre).dot(look)
		if (da > 0.0) != (db > 0.0) and absf(da - db) > 0.0001:
			var hit := from.lerp(to, da / (da - db))
			if hit.distance_to(centre) <= shield_radius:
				return true
	for i in N:
		if _state[i] == HOLD or _state[i] == THROW:
			continue
		var seg: Array = arms.segment(i)
		if seg.is_empty():
			continue
		var pts := Geometry3D.get_closest_points_between_segments(from, to, seg[0], seg[1])
		if pts[0].distance_to(pts[1]) < arm_block_radius:
			return true
	return false

extends "res://scripts/ultimates/base.gd"
## WATER ultimate: "EIGHT ARMS". Eight water arms burst from Sael's back and carry her.
##
## The arms work on their own: each has a home direction (four reach up and ahead, four reach
## down like legs) and keeps a grip on whatever rock is there, stepping to a new hold when its
## old one has fallen too far out of line: the "step when the foot is too far from home" rule
## of procedural spider legs, with holds picked AHEAD of the body (velocity lead) so she is
## pulled, not dragged. No IK, no per-arm forces: the arms only decide HOW MUCH GRIP she has.
##
## Movement is one closed-loop velocity controller scaled by that grip, so it cannot yo-yo,
## launch her or wedge her:
##   W / S        hauled along (or back from) where you LOOK, up and down included
##   A / D        sideways          Space  up          Ctrl / C  down (lets you touch the ground)
##   no keys      she hangs where she is, held up by the arms
## Target speed, acceleration and total speed are all capped; with no hold in reach (open sky)
## there is no grip and plain gravity takes over until the legs find the ground again.
## Her normal kit stays: swing and zip cost nothing and are stronger while the arms are out.
##
## Guard (hook for a future mode, no combat here): hold RMB while not zipping, or V. All but
## `guard_keep` arms fan into a shield in front of her; `shield` is an Area3D other code can
## query, and blocks(from, to) says whether a segment is stopped by the shield or by an arm.

const Arms = preload("res://scripts/looks/ult_water/arms.gd")

const N := 8
enum { FREE, THROW, HOLD, GUARD }
const SHIELD_LAYER := 1 << 8      # physics layer 9: "ultimate shields" (nothing collides with it by default)

# ---- how long ----
var ult_duration := 10.0          # s

# ---- the arms: reach and stepping ----
var reach_up := 26.0              # m: how far an upper arm throws to find a hold
var reach_leg := 8.0              # m: how far a leg reaches down (this is what limits hover height over open ground)
var hold_slack := 1.25            # an arm keeps its hold until it is this many times its reach away
var step_angle_up := 72.0         # deg: an upper arm steps when its hold is this far off its home direction
var step_angle_leg := 58.0        # deg: same for a leg
var min_hold_dist := 1.6          # m: holds nearer than this are let go (she has arrived)
var lead_time := 0.22             # s: new holds are looked for this far ahead of the body
var tip_speed := 110.0            # m/s: how fast an arm flies to its hold
var throw_min := 0.06             # s: shortest / longest flight of an arm
var throw_max := 0.2
var arms_per_tick := 2            # arms that may re-think their hold each physics tick (bounds the ray casts)
var min_grip_arms := 3            # an arm only steps by choice while at least this many others are holding
var trail_max := 2.5              # m: when moving, a hold this far behind the body is let go (keeps arms out of the chase camera)
var rear_fold := 0.45             # at full speed the rear legs' home swings forward to this fraction of its angle
var grip_full := 3.0              # arms holding for full strength

# ---- being carried ----
var run_speed := 30.0             # m/s the arms haul her at (normal water tops out near this only mid-swing)
var run_accel := 46.0             # m/s^2 at full grip
var brake_accel := 30.0           # m/s^2 when no key is held (coming to a hang)
var rise_speed := 14.0            # m/s on Space / Ctrl
var max_speed := 42.0             # m/s: anything above this bleeds off
var overspeed_drag := 16.0        # m/s^2
var clearance := 2.4              # m: feet are kept this far above the ground
var lift_speed := 5.0             # upward speed asked for per metre below the clearance (1/s)
var lift_accel := 80.0            # m/s^2: how hard the legs push up
var look_ahead := 0.25            # s: ground is also checked this far ahead, so slopes are climbed early
var crest_over := 3.0             # m: she can be hauled this far above her highest hold on a wall or ceiling...
var stand_height := 6.0           # ...and this far above a hold on the floor (legs at full stretch). Limits height.
var ceiling_gain := 3.0           # upward speed allowed per metre of headroom left under that limit (1/s)
var guard_speed_mult := 0.55      # movement speed while the shield is up
var end_slick := 0.6              # s of low ground friction after the ult ends (momentum carries)

# ---- her normal kit while the arms are out (multipliers / replacements on scripts/elements/water.gd) ----
var kit_free := {"attach_cost": 0.0, "swing_drain": 0.0, "zip_drain": 0.0}
var kit_scale := {"swing_accel": 1.7, "swing_max_speed": 1.3, "zip_speed": 1.25, "zip_blend": 1.5,
	"rope_reel_speed": 1.6, "release_fwd_cap": 1.3}

# ---- guard ----
var guard_keep := 3               # arms that keep holding while the rest shield
var shield_dist := 2.1            # m in front of her
var shield_radius := 1.9          # m
var arm_block_radius := 0.45      # m: a free arm stops things passing this close to it

# home directions: [yaw deg (left/right of look), pitch deg, is_leg]
var slots := [
	[24.0, 46.0, false], [-24.0, 46.0, false], [64.0, 26.0, false], [-64.0, 26.0, false],
	[32.0, -56.0, true], [-32.0, -56.0, true], [118.0, -62.0, true], [-118.0, -62.0, true],
]

var arms                           # scripts/looks/ult_water/arms.gd
var shield: Area3D
var guarding := false
var grip := 0.0
var _state := PackedInt32Array()
var _anchor := PackedVector3Array()
var _normal := PackedVector3Array()
var _timer := PackedFloat32Array()
var _reach := PackedFloat32Array()     # how far each current hold may get from the body
var _next := 0
var _ended := false
var mirror := false                # running on another player's copy (multiplayer): arms only, no control


func title() -> String:
	return "EIGHT ARMS"


func help() -> String:
	return "X  Eight Arms: water arms carry you where you look. WASD + Space / Ctrl to move, RMB or V to shield"


func duration() -> float:
	return ult_duration


func can_start() -> bool:
	return p.el_name == "water"


func start() -> void:
	_state.resize(N)
	_anchor.resize(N)
	_normal.resize(N)
	_timer.resize(N)
	_reach.resize(N)
	for i in N:
		_state[i] = FREE
		_timer[i] = 0.12 + i * 0.03   # the first throws come out in a stagger, right after the burst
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
	# standing on the ground: a small hop so the legs have room to plant
	if p.is_on_floor():
		p.velocity.y = maxf(p.velocity.y, 6.0)


func end(clean: bool) -> void:
	if _ended:
		if not clean and is_instance_valid(arms):
			arms.queue_free()
		return
	_ended = true
	restore_kit()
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


# ---------------------------------------------------------------- physics

func physics(delta: float) -> void:
	if mirror:
		_update_arms(delta)     # the copy finds its own holds around that player's body
		return
	var kit = p.el
	var kit_mode: int = kit.mode if "mode" in kit else 0
	var want_guard: bool = Input.is_action_pressed("ult_guard") \
			or (Input.is_action_pressed("ability_2") and kit_mode != 2)
	_set_guard(want_guard)
	_update_arms(delta)

	var holding := 0
	var ceiling := -INF            # how high the current holds can carry her
	for i in N:
		if _state[i] == HOLD:
			holding += 1
			var n: Vector3 = _normal[i]
			var a: Vector3 = _anchor[i]
			ceiling = maxf(ceiling, a.y + (stand_height if n.y > 0.6 else crest_over))
	grip = clampf(holding / grip_full, 0.0, 1.0)

	if kit_mode != 0:
		return            # swinging or zipping: her own rope does the work (boosted, see kit_scale)
	if grip <= 0.0:
		return            # nothing to hold: ordinary falling

	var v: Vector3 = p.velocity
	var look: Vector3 = p.cam_forward()
	var right: Vector3 = p.flat_forward().cross(Vector3.UP)
	var iv := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var dir := look * -iv.y + right * iv.x
	var down_held := Input.is_action_pressed("slide")
	if Input.is_action_pressed("jump"):
		dir += Vector3.UP * (rise_speed / run_speed)
	if down_held:
		dir += Vector3.DOWN * (rise_speed / run_speed)
	var has_input := dir.length() > 0.05
	dir = dir.limit_length(1.0)

	# The arms carry her weight.
	if not p.is_on_floor():
		v.y += p.gravity * kit.gravity_scale() * grip * delta

	var speed := run_speed * (guard_speed_mult if guarding else 1.0)
	var target := dir * speed
	# Arms can only haul her toward what they hold: the nearer she is to the top of her
	# holds, the less upward speed she may ask for (this is the height limit).
	var allow := clampf((ceiling - p.global_position.y) * ceiling_gain, 0.0, run_speed)
	target.y = minf(target.y, allow)
	var dv := target - v
	var accel := brake_accel
	if has_input:
		accel = run_accel
		var dn := dir.normalized()
		var along := v.dot(dn)
		if along > target.length():
			dv -= dn * dv.dot(dn)      # already faster than the arms pull: never brake a fling
	v += dv.limit_length(accel * grip * delta)

	# Stay off the ground (also a little ahead, so a rising slope lifts her before she hits it).
	if not down_held:
		var pos: Vector3 = p.global_position
		var deficit := _deficit(pos)
		var ahead := Vector3(v.x, 0, v.z) * look_ahead
		if ahead.length() > 1.0:
			deficit = maxf(deficit, _deficit(pos + ahead))
		if deficit > 0.0:
			var want := minf(deficit * lift_speed, minf(rise_speed, allow + 4.0))
			if v.y < want:
				v.y = move_toward(v.y, want, lift_accel * grip * delta)

	var total := v.length()
	if total > max_speed:
		v *= move_toward(total, max_speed, overspeed_drag * delta) / total
	p.velocity = v
	p.no_friction = maxf(p.no_friction, 0.2)


## How far below the wanted clearance the feet would be at `at` (<= 0: fine).
func _deficit(at: Vector3) -> float:
	var top := at + Vector3.UP * 1.0
	var hit: Dictionary = p.ray(top, at + Vector3.DOWN * (p.HALF_HEIGHT + clearance))
	if hit.is_empty():
		return 0.0
	var hp: Vector3 = hit.position
	return clearance - (p.global_position.y - p.HALF_HEIGHT - hp.y)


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
				_timer[i] = 0.05 * i
				arms.guard(i, false)


func _slot_dir(i: int, flat: Vector3, pitch_override := 999.0) -> Vector3:
	var s: Array = slots[i]
	var yaw: float = s[0]
	if absf(yaw) > 90.0:
		yaw *= lerpf(1.0, rear_fold, clampf(p.velocity.length() / run_speed, 0.0, 1.0))
	var f := flat.rotated(Vector3.UP, deg_to_rad(-yaw))
	var pr := deg_to_rad(s[1] if pitch_override > 900.0 else pitch_override)
	return (f * cos(pr) + Vector3.UP * sin(pr)).normalized()


func _update_arms(delta: float) -> void:
	var pos: Vector3 = p.global_position
	var flat: Vector3 = p.flat_forward()
	var holding := 0
	for i in N:
		_timer[i] -= delta
		if _state[i] == THROW and _timer[i] <= 0.0:
			_state[i] = HOLD
		if _state[i] == HOLD:
			holding += 1

	# Guard: the arms with the worst holds leave them and join the shield.
	if guarding:
		var keep := 0
		for i in N:
			if _state[i] == HOLD or _state[i] == THROW:
				keep += 1
				if keep > guard_keep:
					_state[i] = GUARD
					arms.guard(i, true)
			elif _state[i] == FREE and keep >= guard_keep:
				_state[i] = GUARD
				arms.guard(i, true)

	for k in arms_per_tick:
		var i := _next
		_next = (_next + 1) % N
		var leg: bool = slots[i][2]
		var reach := reach_leg if leg else reach_up
		if _state[i] == GUARD:
			continue
		if _state[i] == HOLD:
			var to: Vector3 = _anchor[i] - pos
			var d := to.length()
			var must := d > _reach[i] * hold_slack
			if not must and d > 0.5:
				# line of sight: an arm does not hold round a corner
				var los: Dictionary = p.ray(pos, pos + to * ((d - 0.4) / d))
				must = not los.is_empty()
			var may := false
			if not must and holding > min_grip_arms:
				var sp: float = p.velocity.length()
				if d < min_hold_dist:
					may = true
				elif sp > 6.0 and to.dot(p.velocity / sp) < -trail_max:
					may = true
				else:
					var home := _slot_dir(i, flat)
					if leg and to.y > -0.5:
						may = true
					else:
						var lim := step_angle_leg if leg else step_angle_up
						may = rad_to_deg((to / d).angle_to(home)) > lim
					# an upper arm that had to settle for the ground goes back up when it can
			if must or may:
				_state[i] = FREE
				_timer[i] = 0.0
				holding -= 1
				arms.let_go(i)
		if _state[i] == FREE and _timer[i] <= 0.0:
			var found := _find_hold(i, pos, flat, leg, reach)
			if found.is_empty():
				_timer[i] = 0.08
			else:
				_anchor[i] = found.position
				_normal[i] = found.normal
				# a hold on the floor is a leg, whichever arm took it: it cannot be stood on from far above
				_reach[i] = reach if found.normal.y < 0.6 else minf(reach, reach_leg * 1.3)
				var travel := clampf(pos.distance_to(found.position) / tip_speed, throw_min, throw_max)
				_state[i] = THROW
				_timer[i] = travel
				arms.latch(i, found.position, found.normal, travel)


## A new hold for arm i: along its home direction from where the body is about to be; a couple of
## nearby tries; and for an upper arm with nothing overhead, the ground ahead like a leg.
func _find_hold(i: int, pos: Vector3, flat: Vector3, leg: bool, reach: float) -> Dictionary:
	var v: Vector3 = p.velocity
	var origin := pos + (v * lead_time).limit_length(6.0)
	# do not look from inside a wall we are about to hit
	var blocked: Dictionary = p.ray(pos, origin)
	if not blocked.is_empty():
		origin = pos
	var home := _slot_dir(i, flat)
	for attempt in 3:
		var dir := home
		if attempt > 0:
			dir = (home + Vector3(randf_range(-1, 1), randf_range(-0.6, 0.6), randf_range(-1, 1)) * 0.35).normalized()
		var hit: Dictionary = p.ray(origin, origin + dir * reach)
		if not hit.is_empty() and pos.distance_to(hit.position) > min_hold_dist * 1.3:
			return hit
	if not leg:
		# nothing overhead: plant on the floor ahead instead
		var dir2 := _slot_dir(i, flat, -40.0)
		var hit2: Dictionary = p.ray(origin, origin + dir2 * reach_leg * 1.3)
		if not hit2.is_empty() and pos.distance_to(hit2.position) > min_hold_dist * 1.3:
			return hit2
	return {}


# ---------------------------------------------------------------- visuals

func frame(delta: float) -> void:
	if not is_instance_valid(arms):
		return
	var look: Vector3 = p.cam_forward()
	var centre: Vector3 = p.visual_position() + Vector3.UP * 0.3 + look * shield_dist
	arms.guard_on = guarding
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


## Convenience for point tests (an explosion centre, a ball): inside the shield disc or touching a free arm.
func blocks_point(point: Vector3) -> bool:
	return blocks(point, point + Vector3(0.001, 0, 0)) or (guarding
			and point.distance_to(p.global_position + Vector3.UP * 0.3 + p.cam_forward() * shield_dist) < shield_radius)

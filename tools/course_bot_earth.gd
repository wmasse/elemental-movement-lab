extends "res://tools/course_bot.gd"
## EARTH on the course: run, with jump-and-slam bursts on the straights; where the gate's
## floor is above, raise a ramp toward it and chain more ramps from its top, or (when it is
## too steep for ramps) ride a pillar up first. Stuck against something: ride a pillar over it.

var top := 15.0
var ride := 0               # ticks left of a pillar ride (nothing else is decided meanwhile)
var slam_wait := 0
var built := 0              # tick of the last build

# Duskwater legs where the general policy below (a straight line to the gate, build when its
# floor is above) is not how the kit is played there; it ramps into the temple's walls, and cuts
# the corners of the deck and falls off it. Each is written out as the route a person takes:
#   8   the low stack to the shrine on the Stepped Temple: three walls of 4.5, 4 and 3.5 m with
#       terraces too short for a ramp to clear the next wall. Ride a pillar at the foot of the
#       first wall, then chain ramps from its top over the upper tiers, each ramp aimed at the
#       earth underfoot (aimed ahead, it would be laid on the terrace below).
#   13  the block stair to the west deck (24 m up): stack pillars beside the deck, hop onto it,
#       run along it.
#   14  along the deck to the fallen span, then down the span.
# Steps, done in order (a last number is the lowest the feet may be: lower means it fell, and
# the route starts again):
#   ["stop", point]            run there and stand still
#   ["stack", feet_y, facing]  ride pillars up on the spot until the feet are that high
#   ["chain", aim, floor_y]    chain ramps toward `aim` until standing on the floor at that height
#   ["hop", point, min_y]      run at the point, jumping the gap on the way
#   ["run", point, min_y]      run to the point
const ROUTES := {
	8: [["stop", Vector3(25.5, 0, 90)], ["stack", 6.0, Vector3(0, 0, 100)], ["chain", Vector3(0, 0, 100), 13.0]],
	13: [["stop", Vector3(-115.5, 0, -63)], ["stack", 23.5, Vector3(-108, 0, -70.5)],
		["hop", Vector3(-108, 0, -70.5), 23.0], ["run", Vector3(-74, 0, -70), 23.0]],
	14: [["run", Vector3(-30.5, 0, -69.5), 23.0]],
}
var on_duskwater: bool = load("res://scripts/world/maps.gd").current_id() == "duskwater"
var step_i := 0


func leg_started() -> void:
	step_i = 0


func element() -> String:
	return "earth"


func unstick(n: int) -> void:
	if on_duskwater and ROUTES.has(tgt):
		_again()
	if n % 2 == 1 and p.is_on_floor():
		_pillar()
	else:
		back_off(n)


func _pillar() -> void:
	p.pitch = -1.42
	release("move_forward")
	release("slide")
	poke("ability_1", 3)
	ride = 75
	built = tick_n


func drive() -> void:
	var at: Vector3 = p.global_position
	var g := goal()
	var flat_left := hdist(at, g)
	var climb: float = pass_y[tgt] - at.y
	var req := climb / maxf(flat_left - 3.0, 1.0)      # slope still needed to get onto the gate's floor
	ride -= 1
	slam_wait -= 1
	if ride > 0:
		state = "pillar ride"
		if on_duskwater and ROUTES.has(tgt):
			busy()                  # a ride the route asked for is not being stuck
		if ride < 50 and p.is_on_floor():
			ride = 0
		return
	if on_duskwater and ROUTES.has(tgt):
		_follow(ROUTES[tgt], at, g)
		return
	if not p.is_on_floor():
		state = "air"
		press("move_forward")
		face(carrot(10.0))
		# the slam: dive at the top of a hop, land as a burst of speed
		if slam_wait == 1 and p.air_time > 0.25 and p.energy >= 25.0 and under_me() < 4.0:
			poke("ability_3", 3)
		return
	var on_earth := _earth_at(at)      # (p.surface is a tick late after a landing)
	var c := carrot(10.0)
	# the ground itself rises toward the gate (stairs, a slope): no need to build
	var ahead := route_at(minf(route_s() + 8.0, route_len))
	var natural: bool = ground_y(ahead.x, ahead.z, at.y + 6.0) - feet_y() >= req * 8.0 * 0.7 - 0.2
	var must_build: bool = climb > 1.2 and flat_left < climb / 0.36 + 8.0 and not (natural and not on_earth)
	if on_earth and climb > 1.2:
		# high on its own earth, the gate still above and nothing to run on ahead: bridge on from
		# here instead of jumping off and starting again from the bottom
		var q := at + Vector3(g.x - at.x, 0, g.z - at.z).normalized() * 5.0
		must_build = must_build or ground_y(q.x, q.z, at.y + 3.0) < feet_y() - 2.5
	if not must_build:
		state = "run"
		var want := ground_drive(top, climb < -1.0 or on_earth)
		if on_earth and edge_ahead(1.5) and yaw_err(c) < 0.5:
			poke("jump", 12)      # off the end of a ramp toward the gate
		if want >= top - 0.5 and yaw_err(c) < 0.15 and p.energy > 60.0 and air_ahead(4.0, 30.0) < 4.5 \
				and hspeed() > 8.0 and hspeed() < 18.0 and slam_wait < -20 and not on_earth and climb < 1.0:
			poke("jump", 12)
			slam_wait = 18
		return
	# building upward
	release("slide")
	if req > 0.40 or flat_left < 9.0:
		# too steep (or too close) for a ramp: stop and ride a pillar straight up
		state = "pillar"
		release("move_forward")
		face(g, -1.42, 9.0)
		if hspeed() < 2.5 and p.pitch < -1.3 and tick_n - built > 30:
			_pillar()
		return
	state = "ramp"
	face(g, 0.0 if on_earth else -0.5, 9.0)
	if on_earth and yaw_err(g) > 0.25:
		release("move_forward")       # a pillar top is small: turn first, then go
		return
	press("move_forward")
	if yaw_err(g) > 0.25 or tick_n - built < 14:
		return
	# earth still under the next steps? then keep running up it; otherwise lay the next ramp
	var probe: Vector3 = at + p.flat_forward() * 3.2
	var hit := ray(probe + Vector3.UP * 2.5, probe + Vector3.DOWN * 1.5)
	if hit.is_empty() or not hit.collider.is_in_group("earth"):
		poke("ability_2", 3)
		built = tick_n


func _follow(steps: Array, at: Vector3, g: Vector3) -> void:
	release("slide")
	var fy := feet_y()
	var on_floor: bool = p.is_on_floor()
	if step_i >= steps.size():
		state = "to the gate"
		face(g)
		press("move_forward")
		return
	var st: Array = steps[step_i]
	if on_floor and st[-1] is float and st[0] != "chain" and st[0] != "stack" and fy < st[-1]:
		_again()                    # fell off the route
		return
	match st[0]:
		"stop":
			var d := hdist(at, st[1])
			if d > 1.0 or not on_floor:
				state = "to the spot"
				busy()
				face(st[1])
				if hspeed() > maxf(3.0, d * 2.0) and yaw_err(st[1]) < 1.0:
					release("move_forward")
				else:
					press("move_forward")
				hop_low_walls()
				return
			release("move_forward")
			step_i += 1
		"stack":
			if not on_floor:
				return
			if fy >= st[1] - 0.5:
				step_i += 1
				return
			state = "pillar"
			busy()
			release("move_forward")
			face(st[2], -1.42, 9.0)
			if hspeed() < 2.5 and p.pitch < -1.3 and yaw_err(st[2]) < 0.1 and tick_n - built > 30:
				_pillar()
		"hop":
			state = "hop"
			face(st[1])
			press("move_forward")
			if on_floor and yaw_err(st[1]) < 0.3 and (hspeed() > 7.0 or edge_ahead(1.0)):
				poke("jump", 12)
			if on_floor and hdist(at, st[1]) < 3.5:
				step_i += 1
		"run":
			state = "run on"
			face(st[1])
			press("move_forward")
			hop_low_walls()
			if hdist(at, st[1]) < 2.5:
				step_i += 1
		"chain":
			if not on_floor:
				state = "air"
				press("move_forward")
				face(st[1])
				return
			if not _earth_at(at):
				# off the chain: on the floor it was built to reach, or fallen short of it
				if fy >= st[2] - 1.0:
					step_i += 1
				else:
					_again()
				return
			# on the pillar top or a ramp: run while there is earth ahead, lay the next ramp before it ends
			state = "ramp chain"
			face(st[1], -1.0, 9.0)
			var fwd: Vector3 = p.flat_forward()
			if _earth_at(at + fwd * 5.0) or fy > st[2] + 0.6:
				press("move_forward")      # (above the floor: off the end of the ramp onto it)
				return
			if yaw_err(st[1]) < 0.12 and p.pitch < -0.9 and tick_n - built >= 14:
				poke("ability_2", 3)
				built = tick_n
			if _earth_at(at + fwd * 2.0):
				press("move_forward")
			else:
				release("move_forward")     # never off the pillar before the ramp is there


## Start the route again from its first step, with the earth of the failed try cleared away
## (the clear-builds key), so the first spot is free to stand on.
func _again() -> void:
	step_i = 0
	poke("clear_builds", 3)


func _earth_at(q: Vector3) -> bool:
	var hit := ray(q + Vector3.UP * 3.5, q + Vector3.DOWN * 2.5)
	return not hit.is_empty() and hit.collider.is_in_group("earth")

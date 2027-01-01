extends "res://tools/course_bot.gd"
## ICE on the course: skate a self-laid ice road. On the ground it lays road when the bar is
## full and runs while it refills; where the route leaves the ground or climbs it waits for
## enough bar, then draws the road through the air along the route (the road climbs at most
## about 24 degrees, so it starts climbing early for a high gate). If the bar runs low in
## mid-air it drops an ice wall across its own road to stop on it, refills standing there,
## and carries on.

const CLIMB := 0.40          # rise per metre the road is planned with (the kit allows about 0.48)
var top := 10.0
var hold_until := 0          # standing on the road behind a stop-wall until this tick
var jam := 0                 # ticks spent on the road without moving
var held := 0                # ticks the road button has been down without a road
var braked := -999           # tick of the last wall put up to stop a glide before a refill


## How far above the line of sight the kit lays the road (nothing in first person).
func tilt() -> float:
	return 0.0 if p.view and p.view.on else 0.2


func element() -> String:
	return "ice"


func leg_started() -> void:
	hold_until = mini(hold_until, tick_n)


## Height the road must have at distance s along this leg to still reach the floor of the gate
## AFTER the one ahead, climbing all the way.
func _next_need(s: float, next_leg: float, nxt: int) -> float:
	return floor_y[nxt] + 0.45 - CLIMB * maxf(route_len - s + next_leg - 4.0, 0.0)


func drive() -> void:
	var at: Vector3 = p.global_position
	var g := goal()
	var kit = p.el
	var s := route_s()
	var flat_left := hdist(at, g)
	var climb: float = pass_y[tgt] - at.y
	var c := carrot(12.0)
	# the route leaves the ground ahead, or the gate is above and it is time to start climbing
	var elevated: bool = air_ahead(3.0, 14.0) > 3.0 or (climb > 1.2 and flat_left < climb / CLIMB + 12.0)
	# the gate after this one may be so high that the climb to it has to begin before this one
	var nxt := (tgt + 1) % gates.size()
	var next_leg := hdist(g, gates[nxt])
	var early: bool = _next_need(s, next_leg, nxt) > feet_y() + 1.0
	elevated = elevated or early
	if tick_n < hold_until:
		# stopped against the wall on the road: stand and refill until the wall has melted
		state = "refill on the road"
		release("move_back")
		busy()
		release("ability_1")
		press("move_forward")      # lean on the wall: a steep road slides back otherwise
		release("slide")
		face(c, -tilt(), 3.0)
		if not p.is_on_floor() and p.air_time > 0.4:
			hold_until = 0
		return
	if kit.trailing:
		state = "road"
		press("ability_1")
		press("move_forward")
		release("slide")
		# into a bend faster than the road can curve: dab the brake (pressing back while skating)
		var fast: bool = hspeed() > corner_speed(26.0, 13.0, 30.0) + 2.0 or (yaw_err(c) > 0.7 and hspeed() > 15.0)
		if fast and p.is_on_floor() and (remaining() > 15.0 or goal().y - at.y < 3.0):
			release("move_forward")
			press("move_back")
		else:
			release("move_back")
		# where the road should be 9 m on: under the route, not under the ground, and high
		# enough already for the climb that is left
		var a := route_at(minf(s + 9.0, route_len))
		var want_y: float = maxf(a.y - 0.6, ground_y(a.x, a.z, a.y + 0.5) + 0.1)
		if route_len - s < 16.0:
			want_y = maxf(want_y, (g.y - 1.2) if air_gate(tgt) else (floor_y[tgt] + 0.45))
		want_y = maxf(want_y, need_y(s + 9.0, CLIMB) + 0.45)
		want_y = maxf(want_y, minf(_next_need(s + 9.0, next_leg, nxt), g.y + 3.2))
		var slope := clampf(atan2(want_y - kit.head.y, 5.0), -0.45, 0.45)
		# the kit tilts the road 0.2 rad above where the camera looks
		turn(heading_to(c), slope - tilt(), 2.0, 3.0)
		# jammed against something on the road: let go and hop over it
		jam = jam + 1 if hspeed() < 1.5 else 0
		if jam > 30:
			jam = 0
			release("ability_1")
			poke("jump", 12)
			return
		var high: bool = under_me() > 2.5
		if not high and not elevated and p.energy < 40.0:
			release("ability_1")       # back on the ground with a low bar: run and refill
		elif not high and early and p.energy < minf(1.45 * (flat_left + next_leg), 88.0):
			release("ability_1")       # the long climb starts here: stop and fill the bar first
		elif (high or elevated) and p.energy < minf(27.0, 1.4 * flat_left + 6.0) and p.is_on_floor():
			# low bar in mid-air, and not enough to finish: wall across the road, stop on it, refill
			release("ability_1")
			poke("ability_2")
			hold_until = tick_n + 375
		return
	release("move_back")
	if Input.is_action_pressed("ability_1"):
		# down but no road: either just pressed (the game reads a press one tick later), or the
		# road ended under a held button, and then it has to be let go and pressed afresh
		held += 1
		if held > 4:
			release("ability_1")
		return
	held = 0
	if elevated:
		# bar for the whole stretch to the gate (and on to the next floor, if this gate hangs in the air)
		var stretch := flat_left
		if early:
			stretch += next_leg
		elif air_gate(tgt):
			stretch += minf(next_leg, 30.0)
		var need := minf(1.45 * stretch + 30.0, 118.0)
		if p.is_on_floor() and p.energy < need:
			state = "refill"
			busy()
			release("move_forward")
			release("slide")
			face(c, -tilt())
			# Still gliding on the end of its own road, away from where the course goes next:
			# ice does not brake by itself and the glide would end over the edge of the ledge.
			# The kit's brake is the ice wall (ahead of the glide, so not in the way afterwards).
			var glide: Vector3 = p.hv()
			if p.surface == "ice" and glide.length() > 8.0 and p.energy >= 20.0 and tick_n > braked + 120 \
					and glide.normalized().dot(Vector3(c.x - at.x, 0, c.z - at.z).normalized()) < -0.2:
				braked = tick_n
				poke("ability_2")
			return
		# too close under a high gate for the road to climb to it: back away along the way in first
		var room := climb / (CLIMB + 0.04) + 4.0
		if climb > 1.2 and flat_left < room and p.is_on_floor():
			state = "back for a run-up"
			var away := Vector3(at.x - g.x, 0, at.z - g.z).normalized()
			var spot := Vector3(g.x, at.y, g.z) + away * (room + 6.0)
			face(spot, -tilt(), 8.0)
			press("move_forward")
			hop_low_walls()
			return
		state = "start road"
		face(c, -tilt(), 8.0)
		press("move_forward")
		if yaw_err(c) < 0.3 and p.energy >= 30.0:
			press("ability_1")
		return
	state = "run"
	var want := ground_drive(top)
	# no road for speed where the bar is about to be needed whole for a long climb
	var saving: bool = floor_y[nxt] - floor_y[tgt] > 0.35 * next_leg
	if not saving and want >= top - 0.5 and yaw_err(c) < 0.2 and p.energy > 100.0 and p.is_on_floor():
		press("ability_1")

extends "res://tools/course_bot.gd"
## EARTH on the course: run, with jump-and-slam bursts on the straights; where the gate's
## floor is above, raise a ramp toward it and chain more ramps from its top, or (when it is
## too steep for ramps) ride a pillar up first. Stuck against something: ride a pillar over it.

var top := 15.0
var ride := 0               # ticks left of a pillar ride (nothing else is decided meanwhile)
var slam_wait := 0
var built := 0              # tick of the last build


func element() -> String:
	return "earth"


func unstick(n: int) -> void:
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
		if ride < 50 and p.is_on_floor():
			ride = 0
		return
	if not p.is_on_floor():
		state = "air"
		press("move_forward")
		face(carrot(10.0))
		# the slam: dive at the top of a hop, land as a burst of speed
		if slam_wait == 1 and p.air_time > 0.25 and p.energy >= 25.0 and under_me() < 4.0:
			poke("ability_3", 3)
		return
	var on_earth: bool = p.surface == "earth"
	var c := carrot(10.0)
	# the ground itself rises toward the gate (stairs, a slope): no need to build
	var ahead := route_at(minf(route_s() + 8.0, route_len))
	var natural: bool = ground_y(ahead.x, ahead.z, at.y + 6.0) - feet_y() >= req * 8.0 * 0.7 - 0.2
	var must_build: bool = climb > 1.2 and flat_left < climb / 0.36 + 8.0 and not (natural and not on_earth)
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
	press("move_forward")
	if yaw_err(g) > 0.25 or tick_n - built < 14:
		return
	# earth still under the next steps? then keep running up it; otherwise lay the next ramp
	var probe: Vector3 = at + p.flat_forward() * 3.2
	var hit := ray(probe + Vector3.UP * 2.5, probe + Vector3.DOWN * 1.5)
	if hit.is_empty() or not hit.collider.is_in_group("earth"):
		poke("ability_2", 3)
		built = tick_n

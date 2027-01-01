extends "res://tools/course_bot.gd"
## FIRE on the course. The tank only refills on the ground, so the bot plans in hops between
## places it can stand: on the ground it runs, and where the route is straight it lights the
## jet for a moment and slides on the speed; where the route leaves the ground or climbs it
## waits until the tank covers the flight to the next floor, flies there, and lands if the
## tank will not cover the flight after that.

var cruise := 24.0        # flying speed (m/s)
var boost_to := 30.0      # ground burst: jet until this speed, then slide
var takeoff := 0
var boosting := false
var debt := 0.0          # change of velocity still owed by the jet (m/s)
var burn_t := 0.0        # how long the current burn has lasted


func element() -> String:
	return "fire"


## Tank needed to fly `dist` metres and climb `rise` (the jet only cancels a fifth of gravity,
## so level flight costs about 20 a second).
func _cost(dist: float, rise: float) -> float:
	return 15.0 + 20.0 * dist / cruise + 2.6 * maxf(rise, 0.0)


## Tank needed from gate `i` to the first gate after it that has a floor to land on.
func _cost_after(i: int) -> float:
	var n := gates.size()
	var total := 0.0
	var k := i
	for step in 3:
		var j := (k + 1) % n
		total += _cost(hdist(gates[k], gates[j]), pass_y[j] - pass_y[k])
		if not air_gate(j):
			break
		k = j
	return total


func drive() -> void:
	var at: Vector3 = p.global_position
	var g := goal()
	var flat_left := hdist(at, g)
	var climb := maxf(pass_y[tgt] - at.y, 0.0)
	# the route leaves the ground ahead, or the gate is higher than this floor
	var need_air := air_ahead(4.0, 16.0) > 4.5 or (climb > 1.5 and flat_left < 14.0 + climb * 2.0)
	var want := _cost(flat_left, climb) + (_cost_after(tgt) if air_gate(tgt) else 0.0)
	want = minf(want, 124.0)
	takeoff -= 1
	if p.is_on_floor() and takeoff <= 0:
		if need_air:
			boosting = false
			release("ability_1")
			if p.energy < want:
				# not enough in the tank for what is ahead: stop here and let it refill
				state = "refill"
				busy()
				release("move_forward")
				release("slide")
				face(carrot(12.0))
			else:
				state = "take off"
				face(carrot(12.0))
				press("move_forward")
				if yaw_err(carrot(12.0)) < 0.5 or flat_left < 10.0:
					poke("jump", 10)
					takeoff = 8
			return
		# floor all the way for now: run, and on a straight burn for a moment and slide on it
		var hs := hspeed()
		var target := ground_drive(boost_to)
		var straight: bool = target >= boost_to - 1.0 and yaw_err(carrot(14.0)) < 0.15 and air_ahead(4.0, 28.0) < 4.5
		if boosting:
			if hs >= boost_to or not straight or p.energy < 40.0:
				boosting = false
		elif straight and hs < 17.0 and p.energy > 75.0:
			boosting = true
		if boosting:
			state = "burst"
			p.pitch = move_toward(p.pitch, -0.04, 4.0 * DT)
			press("ability_1")
			press("slide")
		else:
			state = "run"
			release("ability_1")
		return
	boosting = false
	release("slide")
	press("move_forward")
	if p.energy <= 1.0:
		state = "fall"
		release("ability_1")
		face(carrot(12.0))
		return
	var v: Vector3 = p.velocity
	# come down at this gate when the tank will not cover the flight after it
	var stop_here: bool = not air_gate(tgt) and p.energy - _cost(flat_left, climb) + 12.0 < minf(_cost_after(tgt), 124.0)
	var speed := cruise
	var aim: Vector3
	if stop_here and flat_left < 30.0:
		speed = clampf(flat_left * 1.1, 5.0, cruise)
		aim = clear_aim(stand(tgt) + Vector3.UP * (0.3 + 0.12 * flat_left))
		state = "land at gate"
	elif p.energy < want and under_me() < 8.0 and (not need_air or route_s() < 12.0):
		# low tank over a floor (the one the route follows, or the gate just passed): set down
		# here, killing the speed, and refill
		state = "set down"
		aim = at + Vector3.DOWN * 3.0 - Vector3(v.x, 0, v.z) * 0.4
		speed = 7.0
	else:
		aim = clear_aim(fly_point(clampf(v.length() * 0.6, 8.0, 18.0), 1.0))
		if flat_left < 40.0:
			speed = corner_speed(cruise, 14.0, 12.0)
		state = "fly"
	var want_v: Vector3 = (aim - at).normalized() * speed
	# thrust needed: fix the velocity error, and carry the share of gravity the jet does not cancel
	var acc: Vector3 = (want_v - v) * 2.2 + Vector3.UP * p.gravity * 0.8
	var look := acc.normalized()
	turn(atan2(-look.x, -look.z), asin(clampf(look.y, -1.0, 1.0)), 12.0, 12.0)
	# The jet has no throttle, so it is feathered: lit in short burns that add up to the change
	# of velocity the correction asks for (a fresh burn pushes at 30 m/s^2 and spools up to 72).
	debt = minf(debt + acc.length() * DT, 12.0)
	if burn_t > 0.0 and debt > 0.0:
		burn_t += DT
	elif debt > 5.0:
		burn_t = DT
	else:
		burn_t = 0.0
	if burn_t > 0.0:
		debt -= lerpf(30.0, 72.0, clampf(burn_t / 0.6, 0.0, 1.0)) * DT
		press("ability_1")
	else:
		release("ability_1")

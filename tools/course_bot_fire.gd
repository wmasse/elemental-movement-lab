extends "res://tools/course_bot.gd"
## FIRE on the course: run and slide while the tank refills (it only refills on the ground),
## then jump and jet along the route in one burn, easing off above cruise speed.

var cruise := 30.0        # the jet is let go above this speed and lit again below it (m/s)
var flying := false


func element() -> String:
	return "fire"


func leg_started() -> void:
	flying = flying and not p.is_on_floor()


func drive() -> void:
	var at: Vector3 = p.global_position
	var sp: float = p.velocity.length()
	var c := carrot(clampf(sp * 0.7, 12.0, 26.0))
	press("move_forward")
	if p.is_on_floor():
		state = "run"
		flying = false
		release("ability_1")
		face(c)
		if hspeed() > 12.0:
			press("slide")
		else:
			release("slide")
		hop_low_walls()
		# enough in the tank for the climb ahead (16 m/s of climb costs 28 a second) plus a stretch of flight
		var climb := maxf(goal().y - at.y, 0.0)
		if p.energy >= minf(122.0, 45.0 + 2.2 * climb) and yaw_err(c) < 0.6:
			pulse("jump", 10)
			flying = true
	else:
		release("slide")
		if flying and p.energy > 1.0:
			state = "jet"
			var lead := clampf(sp * 0.7, 12.0, 26.0)
			fly_aim(clear_aim(fly_point(lead)), 1.2, 6.0, 0.22)
			# below the route the burn goes on whatever the speed: height first
			if sp < cruise - 4.0 or at.y < route_at(route_s()).y - 0.5 or p.velocity.y < -6.0:
				press("ability_1")
			elif sp > cruise:
				release("ability_1")
		else:
			state = "fall"
			flying = false
			release("ability_1")
			face(c)

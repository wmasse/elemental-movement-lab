extends "res://tools/course_bot.gd"
## AIR on the course: hop along the ground with a gust dash when the bar is full; across gaps
## jump, double and triple jump and glide; for a floor well above, raise an updraft at the
## feet, ride it up and jump, dash and glide across from the top of it.

var top := 16.0             # ground speed it eases toward with hops and dashes
var draft := Vector3.ZERO   # foot of the updraft being ridden
var draft_until := 0


func element() -> String:
	return "air"


## Ground on the way in, 7 to 18 m short of the gate, with open sky above it.
func _launch_spot() -> Vector3:
	var at: Vector3 = p.global_position
	for d in [11.0, 15.0, 19.0, 7.0, 24.0]:
		var q := route_at(maxf(route_len - float(d), 0.0))
		var gy := ground_y(q.x, q.z, at.y + 1.0)
		if gy > -900.0 and gy < at.y + 1.0 and ray(Vector3(q.x, gy + 1.0, q.z), Vector3(q.x, gy + 45.0, q.z)).is_empty():
			return Vector3(q.x, gy + 0.9, q.z)
	return at


func drive() -> void:
	var at: Vector3 = p.global_position
	var g := goal()
	var flat_left := hdist(at, g)
	var land_y: float = pass_y[tgt] + 0.4
	var climb := land_y - at.y
	var kit = p.el
	var riding: bool = tick_n < draft_until and hdist(at, draft) < 4.5 and at.y < draft.y + 25.0
	var need_air: bool = air_ahead(4.0, 16.0) > 4.5 or (climb > 1.5 and flat_left < 16.0 + climb * 2.0)
	if riding:
		# in the column: let it carry, drift toward the gate near the top
		state = "updraft"
		busy()
		release("ability_2")
		release("slide")
		face(g, 0.2)
		if at.y > minf(land_y + 2.0, draft.y + 21.0):
			press("move_forward")
			draft_until = 0
		else:
			release("move_forward")
			if p.is_on_floor():
				poke("jump", 10)
		return
	if p.is_on_floor():
		release("ability_2")
		if climb > 9.0 and flat_left < 30.0:
			# a floor well above and close: go to open ground short of it, stand still and raise
			# an updraft under the feet
			busy()
			release("slide")
			var spot := _launch_spot()
			if hdist(at, spot) > 1.6:
				state = "to the launch spot"
				face(spot, -0.2, 9.0)
				if yaw_err(spot) < 0.4:
					press("move_forward")
				else:
					release("move_forward")
				hop_low_walls()
				return
			state = "raise updraft"
			release("move_forward")
			turn(heading_to(g), -1.42, 8.0, 8.0)
			if hspeed() < 2.0 and p.pitch < -1.3 and p.energy >= 40.0:
				poke("ability_3", 3)
				draft = Vector3(at.x, at.y - 0.9, at.z)
				draft_until = tick_n + 400
			return
		state = "run"
		var want := ground_drive(top, need_air)
		var c := carrot(12.0)
		if yaw_err(c) < 0.6 and (need_air or hspeed() > 7.0):
			poke("jump", 12)
		# gust along the ground on a straight with a full bar
		if want >= top - 0.5 and yaw_err(c) < 0.12 and p.energy > 100.0 and hspeed() < 15.0 and not need_air:
			p.pitch = 0.1
			poke("ability_1", 3)
		return
	# in the air
	release("slide")
	press("move_forward")
	var c2 := carrot(12.0)
	# height to spare over what a glide from here to the gate loses (it sinks 1 m in 6)
	var spare := at.y - land_y - flat_left / 5.5
	var pitch := -0.1
	if spare < 0.0 and p.velocity.y < 1.5 and kit.jumps_left > 0 and p.energy >= 5.0:
		state = "air jump"
		poke("jump", 3)
	elif spare < -1.0 and p.velocity.y < 0.5 and kit.jumps_left <= 0 and kit.dashes_left > 0 \
			and kit.dash_cd <= 0.0 and p.energy >= 25.0 and yaw_err(c2) < 0.3:
		# out of jumps and still short: gust up and forward
		state = "dash up"
		pitch = clampf(atan2(-spare + 2.0, minf(flat_left, 18.0)), 0.3, 1.0)
		p.pitch = pitch
		poke("ability_1", 3)
	# glide whenever falling with no height to waste; drop freely when there is plenty
	if p.velocity.y < -1.0 and spare < 4.0 and p.energy > 2.0:
		state = "glide"
		press("ability_2")
	else:
		release("ability_2")
		if state == "run" or state == "glide":
			state = "air"
	turn(heading_to(c2), pitch, 7.0, 6.0)

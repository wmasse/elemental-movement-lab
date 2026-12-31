extends "res://tools/clips/clip_base.gd"
## AIR showcase: sprint up the Needle's spiral staircase of floating islands on jumps, air jumps
## and gust dashes; then leap off the top island, glide, dash through the North Gate, drop an
## updraft on the plaza and ride it into a last dash.

const G := 26.0

var hop_log := ""


func run() -> void:
	await tick(20)
	await shot_stairs()
	await shot_glide()
	await done()


func isle(i: int) -> Vector3:
	var a: Array = world._islands
	return a[clampi(i, 0, a.size() - 1)] + Vector3(0, 0.9, 0)


## Where the current ballistic arc comes down to height y, or INF if it never gets there.
func fall_time(y: float) -> float:
	var vy: float = p.velocity.y
	var disc := vy * vy + 2.0 * G * (pos().y - y)
	if disc < 0.0:
		return INF
	return (vy + sqrt(disc)) / G


## Metres the current arc lands short of (positive) or beyond (negative) the target.
func short_of(target: Vector3) -> float:
	var t := fall_time(target.y)
	var to := Vector3(target.x - pos().x, 0, target.z - pos().z)
	if t == INF:
		return to.length()
	var land: Vector3 = pos() + p.hv() * t
	var d := to.normalized()
	return to.length() - Vector3(land.x - pos().x, 0, land.z - pos().z).dot(d)


## Look direction that throws a body at `speed` onto the target (low arc). False if out of range.
func aim_ballistic(target: Vector3, speed: float) -> bool:
	var to := Vector3(target.x - pos().x, 0, target.z - pos().z)
	var d := to.length()
	var h := target.y - pos().y
	var s2 := speed * speed
	var disc := s2 * s2 - G * (G * d * d + 2.0 * h * s2)
	var ang := 0.75
	var ok := disc >= 0.0
	if ok:
		ang = atan((s2 - sqrt(disc)) / (G * d))
	p.yaw = atan2(-to.x, -to.z)
	p.pitch = clampf(ang, -1.2, 1.2)
	return ok


## One leap from the floor to a target point. Jump, then either a gust dash thrown exactly onto
## the target, or (use_dash false / bar low) air jumps that swing the momentum round to it.
func hop(target: Vector3, use_dash := true) -> void:
	press("move_forward")
	var guard := 0
	while not p.is_on_floor() and guard < 120:
		guard += 1
		turn_to(target, -0.1, 8.0, 3.0)
		await tick()
	p.yaw = heading_to(target)
	p.pitch = -0.1
	pulse("jump", 2)
	await tick(3)
	var want_dash: bool = use_dash and p.energy >= 45.0
	var wait := 0
	guard = 0
	while guard < 240:
		guard += 1
		var sh := short_of(target)
		var dist := hdist(pos(), target)
		var off: float = 0.0
		if p.hv().length() > 1.0:
			off = absf(p.hv().normalized().signed_angle_to(Vector3(target.x - pos().x, 0, target.z - pos().z).normalized(), Vector3.UP))
		if wait > 0:
			wait -= 1
		elif want_dash and p.el.dashes_left > 0 and p.el.dash_cd <= 0.0 and dist > 7.0:
			var sp: float = maxf(p.velocity.length() + 5.0, p.el.dash_speed)
			if aim_ballistic(target, sp):
				await tick()
				aim_ballistic(target, maxf(p.velocity.length() + 5.0, p.el.dash_speed))
				pulse("ability_1", 2)
				note("dash")
				want_dash = false
				wait = 12
			elif p.el.jumps_left > 0:
				p.yaw = heading_to(target)
				pulse("jump", 2)
				note("air jump (for reach)")
				wait = 9
			else:
				pulse("ability_1", 2)
				note("dash (max range)")
				want_dash = false
				wait = 12
		elif not want_dash and p.el.jumps_left > 0 and p.energy >= 8.0 and dist > 5.0 \
				and ((sh > 2.0 and p.velocity.y < 4.0) or off > 0.3):
			p.yaw = heading_to(target)
			pulse("jump", 2)
			note("air jump")
			wait = 9
		if wait < 7:
			turn_to(target, -0.12, 6.0, 4.0)
		await tick()
		if p.is_on_floor():
			break
	if hdist(pos(), target) > 8.0 or absf(pos().y - target.y) > 3.0:
		fail("hop missed target by %.1f m (y %.1f vs %.1f)" % [hdist(pos(), target), pos().y, target.y])


func shot_stairs() -> void:
	var start := ground(-36.0, -72.0)
	await setup("air", start, heading_to_from(start, isle(0)), -0.1)
	press("move_forward")
	await tick(24)
	begin_take()
	hl_begin("air_stairs")
	var seq := [0, 2, 4, 6, 8, 10, 12]
	for k in seq.size():
		if k == 2:
			# tracking shot from outside the spiral for two leaps (the Needle behind)
			follow(Vector3(-11.0, 0.5, -4.0), true, 58.0, 0.05, 3.5, Vector3(0, 1.2, 0))
		if k == 4:
			chase()
		await hop(isle(seq[k]), true)
		note("landed isle %d" % seq[k])
	# leave the last island on a jump so the shot ends in the air
	p.yaw = heading_to(isle(14))
	pulse("jump", 2)
	await tick(4)
	pulse("jump", 2)
	for i in 16:
		turn_to(isle(14), 0.0, 4.0, 2.0)
		await tick()
	hl_end("air_stairs")
	end_take()
	release_all()


func shot_glide() -> void:
	var gate := Vector3(0.0, 12.5, -62.0)
	var turn_pt := Vector3(-3.0, 25.0, -90.0)
	var draft := ground(0.0, -44.0, 0.0)
	var top := isle(24)
	var s0: Vector3 = top + (top - turn_pt).normalized() * Vector3(1, 0, 1) * 6.0
	await setup("air", s0, heading_to_from(s0, turn_pt), -0.1)
	follow(Vector3(6.5, 1.5, -5.0), true, 60.0, 0.05, 4.0)
	press("move_forward")
	# sprint off the top island: jump, gust dash, open the glide
	await until(func(): return hdist(pos(), top) > 3.5 and hdist(pos(), s0) > 6.0, 2.0,
		func(): turn_to(turn_pt, -0.1, 5.0, 2.0))
	begin_take()
	hl_begin("air_glide")
	await tick(10)
	pulse("jump", 2)
	await tick(8)
	for i in 3:
		aim_at(turn_pt + Vector3(0, 3.0, 0))
		await tick()
	pulse("ability_1", 2)
	note("dash off the top")
	await tick(6)
	press("ability_2")
	note("glide")
	await until(func(): return hdist(pos(), turn_pt) < 6.0 or pos().x > turn_pt.x, 6.0,
		func(): turn_to(turn_pt, -0.08, 3.0, 2.0))
	# bank: second gust dash, thrown through the North Gate
	chase()
	release("ability_2")
	for i in 5:
		aim_ballistic(gate, maxf(p.velocity.length() + 5.0, p.el.dash_speed))
		await tick()
	pulse("ability_1", 2)
	note("dash at the gate")
	await until(func(): return pos().z > gate.z - 6.0, 2.0, func(): turn_to(gate, -0.1, 4.0, 3.0))
	press("ability_2")
	# drop an updraft on the ground dead ahead on the flight line and fly into it
	var hd: Vector3 = p.hv().normalized()
	var spot: Vector3 = pos() + hd * 17.0
	draft = ground(spot.x, spot.z, 0.0)
	for i in 6:
		aim_at(draft)
		await tick()
	pulse("ability_3", 2)
	note("updraft")
	await until(func(): return p.velocity.y > 9.0 or hdist(pos(), draft) > 30.0, 2.5,
		func(): turn(atan2(-hd.x, -hd.z), -0.15, 5.0, 3.0))
	if p.velocity.y < 9.0:
		fail("updraft did not lift")
	note("lifted")
	release("ability_2")
	await until(func(): return p.velocity.y < 5.0, 1.5, func(): turn(PI, 0.1, 4.0, 2.0))
	pulse("jump", 2)
	note("air jump")
	for i in 30:
		turn(PI, 0.1, 2.0, 1.0)
		await tick()
	hl_end("air_glide")
	end_take()
	release_all()


func heading_to_from(a: Vector3, b: Vector3) -> float:
	var d := b - a
	return atan2(-d.x, -d.z)

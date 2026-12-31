extends "res://tools/clips/clip_base.gd"
## EARTH showcase: the builder. Ramp launch -> slam speed burst -> ramp -> slam bounce ->
## slam -> pillar launch -> slam; then a self-built stair of ramps and a pillar launch over
## the North Gate, slamming down behind it.


func run() -> void:
	await tick(20)
	await shot_chain()
	await shot_stair()
	await done()


func airborne(min_y := 0.0) -> bool:
	return not p.is_on_floor() and p.feet().y > min_y


## Wait for the top of the current arc.
func apex(max_s := 3.0) -> void:
	await until(func(): return not p.is_on_floor() and p.velocity.y < 1.5, max_s)


func land(max_s := 3.0) -> bool:
	return await until(func(): return p.is_on_floor(), max_s)


func shot_chain() -> void:
	var x := -10.0
	await setup("earth", ground(x, 99.0), 0.0, -0.22)
	press("move_forward")
	await tick(34)
	press("slide")
	await tick(4)
	# ramp 1: raise it ahead and run up it
	pulse("ability_2")
	note("ramp")
	await tick(6)
	release("slide")
	await tick(22)
	begin_take()
	hl_begin("earth_chain")
	if not await until(func(): return airborne(2.0), 3.0):
		fail("ramp 1 never launched")
	await apex()
	pulse("ability_3")
	note("slam")
	await land()
	note("slam dash")
	# ramp 2 at slam-dash speed
	await tick(5)
	pulse("ability_2")
	note("ramp")
	if not await until(func(): return airborne(2.5), 3.0):
		fail("ramp 2 never launched")
	await apex()
	press("jump")
	pulse("ability_3")
	note("slam, bounce")
	await land()
	await tick(3)
	release("jump")
	await apex()
	pulse("ability_3")
	note("slam")
	await land()
	note("slam dash")
	# pillar launch: flick down, Space + pillar under the feet
	follow(Vector3(7.5, 1.0, -5.0), true, 60.0, 0.1, 4.0, Vector3(0, 2.0, 0))
	for i in 5:
		turn(0.0, -0.75, 3.0, 9.0)
		await tick()
	press("jump")
	pulse("ability_1")
	note("pillar launch")
	await tick(5)
	release("jump")
	if not await until(func(): return airborne(5.0), 2.0, func(): turn(0.0, -0.2, 3.0, 4.0)):
		fail("pillar did not launch")
	await tick(20)
	chase()
	await apex()
	pulse("ability_3")
	note("slam")
	await land()
	note("slam dash")
	await tick(5)
	pulse("ability_2")
	note("ramp")
	await until(func(): return airborne(2.5), 3.0)
	await tick(16)
	hl_end("earth_chain")
	end_take()
	release_all()


func shot_stair() -> void:
	await setup("earth", ground(0.0, 14.0), 0.0, -0.22)
	press("move_forward")
	await tick(30)
	begin_take()
	hl_begin("earth_stair")
	# a stair of ramps: each new one is raised on the slope of the last
	var built := 0
	var last_build_z := 999.0
	pulse("ability_2")
	built = 1
	last_build_z = pos().z
	note("ramp 1")
	while built < 6:
		var ok := await until(func(): return p.is_on_floor() and p.surface == "earth" and pos().z < last_build_z - 8.5, 3.0,
			func(): turn(0.0, 0.05, 2.0, 2.0))
		if not ok:
			fail("stair stalled at ramp %d" % built)
			break
		pulse("ability_2")
		built += 1
		last_build_z = pos().z
		note("ramp %d" % built)
		if built == 3:
			# step out to the side: the whole built stair in frame
			follow(Vector3(17.0, -2.0, 9.0), false, 52.0, 0.0, 5.0, Vector3(0, 0.5, -3.0))
	# top of the stair: pillar launch
	await until(func(): return p.is_on_floor() and pos().z < last_build_z - 9.0, 3.0)
	for i in 4:
		turn(0.0, -0.8, 3.0, 12.0)
		await tick()
	press("jump")
	pulse("ability_1")
	note("pillar launch")
	await tick(5)
	release("jump")
	await tick(26)
	chase()
	await until(func(): return pos().z < -66.0 or (airborne() and p.velocity.y < -3.0), 3.0,
		func(): turn(0.0, -0.35, 3.0, 3.0))
	pulse("ability_3")
	note("slam")
	await land()
	note("slam dash")
	await tick(34)
	hl_end("earth_stair")
	end_take()
	release_all()

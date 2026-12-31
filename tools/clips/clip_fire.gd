extends "res://tools/clips/clip_base.gd"
## FIRE showcase: rocket-jump blast, spooling jet through the North Gate, afterburner climb;
## then an afterburner charge up the Great Dune, off the crest, jet through the dune arch.


func run() -> void:
	await tick(20)
	await shot_gate()
	await shot_dive()
	await shot_dune()
	await done()


func shot_gate() -> void:
	var gate := Vector3(0, 12.0, -62.0)
	await setup("fire", ground(0.0, 26.0), 0.0, -0.1)
	press("move_forward")
	await tick(34)
	press("slide")
	follow(Vector3(6.0, 0.7, -10.0), true, 58.0, 0.05, 5.0, Vector3(0, 1.6, 0))
	await tick(4)
	begin_take()
	hl_begin("fire_rocket_jump")
	await tick(16)
	# flick down, blast the ground by the feet: rocket jump
	for i in 5:
		turn(0.0, -0.9, 6.0, 12.0)
		await tick()
	pulse("ability_2", 3)
	note("blast")
	release("slide")
	# flick back up, then spool the jet at the gate
	for i in 7:
		turn(0.0, 0.35, 6.0, 12.0)
		await tick()
	press("ability_1")
	for i in 16:
		fly_aim(gate, 1.0, 9.0, 0.25)
		await tick()
	chase()
	var ok := await until(func(): return pos().z < gate.z + 14.0 or p.energy < 44.0, 4.0,
		func(): fly_aim(gate + Vector3(0, 0, -30.0 if pos().z < gate.z + 30.0 else 0.0), 1.2, 4.0, 0.3))
	if not ok:
		fail("never reached the gate")
	note("gate")
	release("ability_1")
	# through the arch on momentum, then light the afterburner into a climb
	await until(func(): return pos().z < gate.z - 4.0, 1.5, func(): turn(-0.32, 0.6, 4.0, 2.5))
	pulse("ability_3", 3)
	note("afterburner")
	for i in 62:
		turn(-0.3, 0.75, 0.6, 0.8)
		await tick()
	hl_end("fire_rocket_jump")
	end_take()
	release_all()


func shot_dune() -> void:
	var a := dune(47.0)
	var b := dune(70.0)
	var crest := dune(100.0)
	await setup("fire", a, heading_to_from(a, b), 0.0)
	press("move_forward")
	await tick(30)
	press("slide")
	await tick(6)
	begin_take()
	hl_begin("fire_dune")
	# afterburner locked along the slope
	var up_slope := (crest - pos()).normalized()
	p.yaw = atan2(-up_slope.x, -up_slope.z)
	p.pitch = asin(up_slope.y) + 0.06
	await tick(2)
	pulse("ability_3", 3)
	note("afterburner up the dune")
	follow(Vector3(-5.5, 1.2, -3.0), true, 60.0, 0.08, 5.0)
	await until(func(): return hdist(pos(), crest) < 14.0, 3.0,
		func(): turn_to(dune(118.0), 0.0, 2.0, 1.0))
	chase()
	note("crest")
	# off the crest: jet through the dune arch and down the chute
	var arch := dune(135.0, 9.0)
	var far := dune(200.0, 5.0)
	await until(func(): return not p.is_on_floor(), 1.0)
	release("slide")
	press("ability_1")
	await until(func(): return hdist(pos(), arch) < 8.0 or p.energy < 30.0, 2.5,
		func(): fly_aim(arch if hdist(pos(), arch) > 20.0 else far, 1.2, 4.0, 0.1))
	note("arch")
	chase()
	await until(func(): return p.energy < 32.0 or hdist(pos(), far) < 25.0, 2.5,
		func(): fly_aim(far, 1.2, 4.0, 0.1))
	release("ability_1")
	note("jet off")
	press("slide")
	await until(func(): return p.is_on_floor(), 3.0, func(): turn_to(dune(250.0), -0.15, 2.0, 1.0))
	note("landed")
	for i in 34:
		turn_to(dune(262.0), -0.12, 1.5, 1.0)
		await tick()
	hl_end("fire_dune")
	end_take()
	release_all()


func heading_to_from(a: Vector3, b: Vector3) -> float:
	var d := b - a
	return atan2(-d.x, -d.z)


## Off the West Mesa rim, jet dive through the West Gate arch, skim the plaza, afterburner out.
func shot_dive() -> void:
	var arch := Vector3(-46.0, 10.5, 7.0)
	var plaza := Vector3(6.0, 3.2, 0.0)
	await setup("fire", Vector3(-79.0, 31.2, 7.0), -PI * 0.5, -0.1)
	fixed(Vector3(-31.0, 1.4, 11.5), 36.0, 0.0, 10.0, Vector3(0, -2.0, 0))
	press("move_forward")
	await tick(34)
	press("slide")
	await until(func(): return pos().x > -68.5, 2.0)
	begin_take()
	hl_begin("fire_dive")
	await until(func(): return not p.is_on_floor() and pos().x > -64.5, 2.5, func(): turn(-PI * 0.5, -0.2, 3.0, 2.0))
	note("off the rim")
	release("slide")
	for i in 5:
		aim_at(arch)
		await tick()
	press("ability_1")
	await until(func(): return pos().x > arch.x - 6.0, 2.5, func(): turn(-PI * 0.5, -0.25, 4.0, 6.0))
	note("through the west gate")
	# pull out of the dive on the hover flames and the jet, then skim the plaza
	press("jump")
	await until(func(): return p.velocity.y > -4.0 or p.is_on_floor(), 2.0, func(): turn(-PI * 0.5, 0.85, 4.0, 7.0))
	release("jump")
	note("pulled out")
	chase()
	await until(func(): return pos().x > plaza.x - 8.0 or p.energy < 44.0, 3.0,
		func(): fly_aim(plaza, 1.5, 5.0, 0.3))
	release("ability_1")
	note("plaza")
	for i in 6:
		turn(-PI * 0.5 + 0.22, 0.5, 4.0, 5.0)
		await tick()
	pulse("ability_3", 3)
	note("afterburner")
	for i in 50:
		turn(-PI * 0.5 + 0.22, 0.55, 1.0, 1.0)
		await tick()
	hl_end("fire_dive")
	end_take()
	release_all()

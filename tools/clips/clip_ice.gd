extends "res://tools/clips/clip_base.gd"
## ICE showcase: skate the Great Dune chute on a self-laid ice road, dash under the dune arch,
## draw the road up into a ramp and fly off it; then dash through the North Gate, carve a
## U-turn round its leg on a drawn ribbon and hockey-stop into an ice wall.


func run() -> void:
	await tick(20)
	await shot_chute()
	await shot_gate()
	await done()


## Distance along the dune centre line nearest to the player (coarse search).
func dune_s() -> float:
	var best := 0.0
	var bd := 1e9
	var s := 60.0
	while s <= 268.0:
		var d := hdist(pos(), dune(s))
		if d < bd:
			bd = d
			best = s
		s += 2.0
	return best


func shot_chute() -> void:
	var a := dune(101.0)
	var b := dune(120.0)
	var d0 := b - a
	await setup("ice", a, atan2(-d0.x, -d0.z), -0.3)
	press("move_forward")
	await tick(30)
	press("slide")
	await tick(14)
	begin_take()
	hl_begin("ice_chute")
	# freeze a road down the chute and ride it
	press("ability_1")
	release("slide")
	note("ice path")
	var dashed := false
	var guard := 0
	while guard < 600:
		guard += 1
		var s := dune_s()
		if s > 196.0 or p.energy < 30.0:
			break
		turn_to(dune(s + 22.0), -0.42, 2.5, 1.5)
		if not dashed and s > 127.0:
			pulse("ability_3")
			dashed = true
			note("dash")
		await tick()
	# draw the road up into a ramp and leave it
	note("ramp up")
	follow(Vector3(-6.5, 0.8, -5.0), true, 62.0, 0.1, 4.0, Vector3(0, 1.2, 0))
	var s1 := dune_s()
	await until(func(): return p.energy < 6.0 or pos().y > dune(dune_s()).y + 7.0, 2.5,
		func(): turn_to(dune(s1 + 60.0), 0.5, 2.0, 2.5))
	release("ability_1")
	note("off the ramp")
	await until(func(): return not p.is_on_floor(), 1.5)
	await tick(40)
	hl_end("ice_chute")
	end_take()
	release_all()


func shot_gate() -> void:
	var c := Vector3(17.0, 0.0, -62.0)   # east leg of the North Gate
	var r := 12.5
	var x0 := c.x - r
	await setup("ice", ground(x0, -10.0), 0.0, -0.3)
	press("move_forward")
	await tick(30)
	press("slide")
	await until(func(): return pos().z < -34.0, 3.0)
	begin_take()
	hl_begin("ice_gate")
	press("ability_1")
	release("slide")
	note("ice path")
	await tick(12)
	pulse("ability_3")
	note("dash")
	await until(func(): return pos().z < c.z + 3.0, 3.0, func(): turn(0.0, -0.3, 2.0, 1.0))
	note("gate: climbing carve")
	# through the arch, then a rising right-hand carve on the drawn ribbon
	var guard := 0
	while guard < 55 and p.energy > 26.0:
		guard += 1
		turn(-0.25, 0.3, 0.35, 1.5)
		await tick()
	note("out of the turn")
	release("ability_1")
	# hockey stop: wall across the line of travel
	await tick(10)
	pulse("ability_2")
	note("ice wall")
	await tick(34)
	hl_end("ice_gate")
	end_take()
	release_all()

extends "res://tools/clips/clip_base.gd"
## How fast a slide on ice gets (on the ice hero's own road, and over a rink for another hero), and what earth's
## rampart is: three blocks, a low middle to shoot over, nobody caught in it, and how many pieces may stand.
##   godot --headless --fixed-fps 60 --path <project> -- --greybox --nomode --nopickups --run=res://tools/slide_build_check.gd

const Fx = preload("res://scripts/fx.gd")
const LANE := Vector3(110, 0.95, 120)
var bad := 0


func say(ok: bool, what: String, got = "") -> void:
	bad += 0 if ok else 1
	print("SB %s %s   %s" % ["OK  " if ok else "FAIL", what, str(got)])


func run() -> void:
	await tick(30)
	# the ice hero: the road held, and a slide on it
	p.set_element("ice")
	p.global_position = LANE
	p.velocity = Vector3.ZERO
	p.yaw = 0.0
	p.pitch = -0.08
	await tick(20)
	p.energy = 9999.0
	Input.action_press("move_forward")
	Input.action_press("ability_1")
	await tick(40)
	var skate: float = p.hv().length()
	Input.action_press("slide")
	var best := 0.0
	var off := 0
	var t60 := -1
	for i in 150:
		p.energy = 9999.0
		await tick(1)
		best = maxf(best, p.hv().length())
		if t60 < 0 and p.hv().length() > 55.0:
			t60 = i
		off += 1 if p.surface != "ice" else 0
	print("SB      road: skating %.1f m/s, slide best %.1f, 55 m/s after %d ticks, off the ice %d of 150 ticks" % [skate, best, t60, off])
	say(best > 55.0, "the ice hero's slide on ice is far faster than skating", best)
	say(off < 15, "the road keeps up with the slide", off)
	for a in ["move_forward", "ability_1", "slide"]:
		Input.action_release(a)
	await tick(30)
	# another hero over ice somebody else made
	p.set_element("air")
	p.clear_structures() if p.has_method("clear_structures") else null
	for s in p.structures_root.get_children():
		s.queue_free()
	await tick(5)
	p.global_position = LANE
	p.velocity = Vector3.ZERO
	Fx.box_structure(p.structures_root, Transform3D(Basis.IDENTITY, LANE + Vector3(0, -0.9, -60)), Vector3(12, 0.4, 130), "ice", 500.0, -1.0, "sheet")
	await tick(10)
	p.global_position = LANE + Vector3(0, 0.4, 0)
	Input.action_press("move_forward")
	await tick(40)
	Input.action_press("slide")
	best = 0.0
	for i in 90:
		await tick(1)
		best = maxf(best, p.hv().length())
	say(best > 36.0 and best < 50.0, "anybody's slide on ice is fast", best)
	for a in ["move_forward", "slide"]:
		Input.action_release(a)
	for s in p.structures_root.get_children():
		s.queue_free()
	await tick(5)
	# the rampart
	p.set_element("earth")
	p.global_position = LANE
	p.velocity = Vector3.ZERO
	p.yaw = 0.0
	p.pitch = -0.25
	await tick(30)
	p.energy = 9999.0
	for look in [-0.25, 0.3, -1.3]:
		for s in p.structures_root.get_children():
			s.queue_free()
		await tick(40)
		p.global_position = LANE
		p.velocity = Vector3.ZERO
		p.pitch = look
		await tick(10)
		Input.action_press("ability_2")
		await tick(3)
		Input.action_release("ability_2")
		await tick(40)
		var tops: Array = []
		for s in p.structures_root.get_children():
			if s.get("kind") == "pillar" and not s.dying:
				tops.append(snappedf(s.global_position.y + s.size.y * 0.5 - p.feet().y, 0.1))
		say(tops.size() == 3, "a rampart is three blocks (looking %.2f)" % look, tops)
		say(p.global_position.distance_to(LANE) < 0.6, "...and leaves its builder where they stood", p.global_position - LANE)
		if tops.size() == 3:
			var mid: Node3D = p.structures_root.get_children().filter(func(s): return s.get("kind") == "pillar")[0]
			say(p.ray(p.global_position + Vector3.UP * 0.9, Vector3(mid.global_position.x, p.global_position.y + 0.9, mid.global_position.z - 8.0)).is_empty(), "...that can be looked over in the middle")
	# several in a row stand together
	for s in p.structures_root.get_children():
		s.queue_free()
	await tick(40)
	p.pitch = -0.25
	for i in 4:
		p.yaw = i * PI * 0.5
		await tick(30)
		Input.action_press("ability_2")
		await tick(3)
		Input.action_release("ability_2")
		await tick(20)
	var n: int = p.structures_root.get_children().filter(func(s): return s.get("kind") == "pillar" and not s.dying).size()
	say(n >= 9, "ramparts on several sides stand together", n)
	print("SB DONE %d failed" % bad)
	finish()

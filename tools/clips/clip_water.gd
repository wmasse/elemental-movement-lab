extends "res://tools/clips/clip_base.gd"
## WATER showcase: a tendril swing chain from spire to spire across the basin, then a geyser
## launch into a zip up to the North Gate arch and a swing-fling off the far side.

var release_vy := 2.0
var extra_anchors: Array = []   # more swing points for pick_anchor(), same form as world._spires
var zip_let_go := 18.0
var swings := 0
var failed_presses := 0


func run() -> void:
	await tick(20)
	await shot_chain()
	await shot_gate()
	await shot_dune()
	await done()


func wmode() -> int:
	return int(p.el.get("mode"))


func spires() -> Array:
	if world != null and world.get("_spires") != null:
		return world._spires
	return []


## Best spire to latch on to for a swing along `heading` (flat unit vector): ahead of us, tall
## enough, about 24 m away. Returns Vector3.INF when nothing is in reach.
func pick_anchor(heading: Vector3, min_d := 10.0, max_d := 44.0, cone := 60.0) -> Vector3:
	var best := Vector3.INF
	var best_score := 1e9
	for s in spires() + extra_anchors:
		var d := Vector3(s.x - pos().x, 0, s.z - pos().z)
		var dist := d.length()
		if dist < min_d or dist > max_d or s.y < pos().y + 9.0:
			continue
		var ang := rad_to_deg(d.angle_to(heading))
		if ang > cone:
			continue
		var score := absf(dist - 26.0) + ang * 0.35
		if score < best_score:
			best_score = score
			# a point on the rock a few metres under its top, on our side of it
			best = Vector3(s.x, minf(s.y - 5.0, pos().y + 24.0), s.z) - d.normalized() * 1.0
	return best


## Swing from spire to spire through the waypoints. Holds the tendril, looks where it wants to
## go, lets go on the way up once the anchor is behind, then latches on to the next spire.
func swing_route(way: Array, max_s: float, cams: Callable = Callable()) -> void:
	var wi := 0
	var holding := false
	var pressed_at := -99
	var since_rel := 99
	var n := int(max_s * 60.0)
	var i := 0
	while i < n and wi < way.size():
		var goal: Vector3 = way[wi]
		var to_goal := Vector3(goal.x - pos().x, 0, goal.z - pos().z)
		if to_goal.length() < 14.0:
			wi += 1
			note("waypoint %d" % wi)
			continue
		var heading := to_goal.normalized()
		var hyaw := atan2(-heading.x, -heading.z)
		if cams.is_valid():
			cams.call(wi)
		if holding:
			if i - pressed_at == 2:
				if wmode() == 1:
					swings += 1
					note("swing %d" % swings)
				else:
					failed_presses += 1
					note("no anchor")
			if wmode() == 1:
				var to: Vector3 = p.el.anchor - pos()
				if i - pressed_at > 20 and p.velocity.y > release_vy and to.dot(p.flat_forward()) < 0.0:
					release("ability_1")
					holding = false
					since_rel = 0
					note("fling")
			elif i - pressed_at >= 2:
				release("ability_1")
				holding = false
				since_rel = 0
			turn(hyaw, 0.12, 2.6, 2.0)
		else:
			since_rel += 1
			turn(hyaw, 0.12, 2.6, 2.0)
			var low: bool = p.velocity.y < 3.0 or p.is_on_floor()
			if since_rel > 10 and low and p.energy >= 14.0:
				var a := pick_anchor(heading)
				if a != Vector3.INF:
					# flick the crosshair onto the rock, click, then look back down the route
					for k in 4:
						var before_y: float = p.yaw
						aim_at(a)
						if k < 3:
							p.yaw = lerp_angle(before_y, p.yaw, 0.5)
						await tick()
						i += 1
					aim_at(a)
					press("ability_1")
					holding = true
					pressed_at = i
				elif since_rel > 40:
					press("ability_1")   # nothing picked: let the game's own aim assist find one
					holding = true
					pressed_at = i
		await tick()
		i += 1
	release("ability_1")


func shot_chain() -> void:
	var way := [Vector3(62, 0, 37), Vector3(34, 0, 50), Vector3(2, 0, 52), Vector3(-36, 0, 54),
		Vector3(-70, 0, 80)]
	var start := ground(106.0, 30.0)
	await setup("water", start, heading_between(start, way[0]), 0.1)
	press("move_forward")
	await tick(20)
	begin_take()
	hl_begin("water_swing_chain")
	await swing_route(way, 9.0)
	hl_end("water_swing_chain")
	end_take()
	release_all()


## Put the crosshair on rock near `target`: tries the point itself, then lower down the same
## spire (leaning spires are not where their tip is). True when the crosshair ray hits something
## within tendril range close to the point.
func aim_on_rock(target: Vector3, near := 7.0) -> bool:
	for drop in [0.0, 4.0, 8.0, 13.0]:
		var t: Vector3 = target - Vector3(0, drop, 0)
		aim_at(t)
		await tick()
		aim_at(t)
		await tick()
		var hit: Dictionary = p.aim_ray(p.el.tendril_range)
		if not hit.is_empty() and hdist(hit.position, t) < near:
			return true
	return false


## Zip toward `target` and let go `let_go` metres short of it, keeping the reel-in speed.
func zip_fling(target: Vector3, let_go: float) -> bool:
	if not await aim_on_rock(target):
		note("zip target not in the crosshair")
		return false
	press("ability_2")
	await tick(3)
	note("zip mode=%d dist=%.0f" % [wmode(), pos().distance_to(p.el.anchor)])
	if wmode() != 2:
		release("ability_2")
		return false
	await until(func(): return wmode() != 2 or pos().distance_to(p.el.anchor) < let_go, 4.0)
	release("ability_2")
	note("zip let go")
	return true


## Geyser off the plaza floor, zip at the North Gate arch and let go early to be flung under it,
## then swing out round the spires beyond.
func shot_gate() -> void:
	var apex := Vector3(0.0, 25.0, -62.0)
	var start := ground(-9.0, -10.0)
	await setup("water", start, heading_between(start, apex), 0.0)
	fixed(Vector3(-14.5, 1.4, -31.5), 70.0, 0.1, 8.0, Vector3(0, 1.6, 0))
	press("move_forward")
	await tick(40)
	begin_take()
	hl_begin("water_geyser_zip")
	await tick(14)
	pulse("ability_3", 3)
	note("geyser")
	await tick(4)
	await until(func(): return p.velocity.y < 9.0, 2.0, func(): turn_to(apex, 0.5, 3.0, 3.0))
	if not await zip_fling(apex, zip_let_go):
		fail("zip to the arch did not attach")
	note("through the gate")
	chase()
	# under the arch on the zip's speed, then swing out round the spires beyond it
	await swing_route([Vector3(-6, 0, -98), Vector3(-34, 0, -110)], 5.0)
	hl_end("water_geyser_zip")
	end_take()
	release_all()


func nearest_spire(x: float, z: float) -> Vector3:
	var out := Vector3(x, 34.0, z)
	var best := 1e9
	for sp in spires():
		var d := hdist(sp, Vector3(x, 0, z))
		if d < best:
			best = d
			out = sp
	return out


## Slide off the crest of the Great Dune, catch the arch over the chute with a tendril, and
## swing on down the chute from spire to spire.
func shot_dune() -> void:
	var start := dune(97.0)
	var arch := dune(135.0, 0.0)
	var leg_y := 0.0
	if world != null:
		leg_y = world.height_at(arch.x + 30.0, arch.z)
	extra_anchors = [Vector3(arch.x, leg_y + 46.0 + 2.5, arch.z)]
	await setup("water", start, heading_between(start, dune(120.0)), 0.0)
	press("move_forward")
	await tick(24)
	press("slide")
	await tick(20)
	release("slide")
	begin_take()
	hl_begin("water_dune")
	# low angle from behind for the catch on the arch, back to the chase camera at the first fling
	follow(Vector3(4.5, 0.3, 8.5), true, 72.0, 0.08, 6.0, Vector3(0, 3.6, 0))
	await swing_route([dune(150.0), dune(185.0), dune(215.0), dune(240.0)], 9.0, func(_wi):
		if cam_mode != CAM_CHASE and swings >= 1 and wmode() != 1 and pos().distance_to(dune(100.0)) > 30.0:
			chase())
	hl_end("water_dune")
	end_take()
	extra_anchors = []
	release_all()


func heading_between(a: Vector3, b: Vector3) -> float:
	var d := b - a
	return atan2(-d.x, -d.z)

extends "res://scripts/modes/mode_base.gd"
## KEYSTONE (prototype). One heavy stone ball, two rings on the ground, two sides.
##
##   - Nobody can pick the stone up. It moves when you run INTO it (your speed is your kick:
##     a hit at 30 m/s sends it flying, a walk barely nudges it) and when the terrain moves it:
##       ice under it      it slides almost without friction (lay it a road)
##       puddle, mud       it bogs down (flood the other side's road)
##       rock              a pillar or ramp coming up under it throws it; walls and pillars block it
##       updraft, geyser   lift it
##       fire blast, earth slam, gust dash, ice dash   shove it away from the hero
##     Melting the ice road or shattering a wall works as it always does.
##   - The stone in the other side's ring is a goal. First to 5, or most when the clock runs out.
##   - The host deals the sides when a round starts, and they stay; whoever joins later goes to the
##     smaller side. Alone you just practise.
##
## The host simulates the stone (a rigid body that collides with the map and everything built) and
## tells the others where it is 20 times a second; they draw it. Shoves from abilities are worked
## out on the host from the ability effects it is told about anyway.

const BALL_R := 1.3
const MASS := 40.0
const GOAL_R := 5.5
const HALF := 30.0                # m from the middle to each ring
const GOALS_TO_WIN := 5
const KICK := 0.95                # share of the closing speed a body passes on
const KICK_EVERY := 0.18          # s between kicks by the same body
const SIDE_COL := [Color(1.0, 0.72, 0.2), Color(0.55, 0.5, 1.0)]
const SIDE_NAME := ["SUN", "DUSK"]

var axis := Vector3.RIGHT
var goals: Array = []             # ring centres: side 0 defends goals[0] and scores in goals[1]
var side_score := [0, 0]
var sides := {}                   # player id -> 0 / 1, dealt by the host
var ball: RigidBody3D             # host only
var ball_view: Node3D             # every machine
var ball_pos := Vector3.ZERO
var ball_vel := Vector3.ZERO
var _send_n := 0
var _kick_cd := {}
var _reset_in := 0.0
var _wired := {}
var _still := 0.0


func _init() -> void:
	mode_id = "keystone"
	title = "KEYSTONE"
	rules = [
		"Get the stone into the other side's ring. Nobody can carry it.",
		"Run into it: your speed is your kick. Or let the terrain do it:",
		"ice makes it slide, mud stops it, rock throws it, updrafts and geysers lift it.",
	]
	round_time = 240.0


func setup() -> void:
	centre = flat_spot(HALF + 4.0)
	# along whichever of the two directions is more level
	var best := 1e9
	for d: Vector3 in [Vector3.RIGHT, Vector3.BACK, Vector3(1, 0, 1).normalized(), Vector3(1, 0, -1).normalized()]:
		var a := ground_at(centre + d * HALF, 20.0)
		var b := ground_at(centre - d * HALF, 20.0)
		var cost := absf(a.y - centre.y) + absf(b.y - centre.y)
		if cost < best:
			best = cost
			axis = d
	goals = [ground_at(centre - axis * HALF, 20.0), ground_at(centre + axis * HALF, 20.0)]
	for i in 2:
		var node := ring_node(GOAL_R, SIDE_COL[i], 34.0, 0.35)
		node.global_position = goals[i] + Vector3.UP * 0.3
	_make_view()
	ball_pos = centre + Vector3.UP * (BALL_R + 0.2)
	print("GM keystone field at ", centre, " axis ", axis)


func _make_view() -> void:
	ball_view = Node3D.new()
	add_child(ball_view)
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = BALL_R
	sm.height = BALL_R * 2.0
	mi.mesh = sm
	# bands, so that it is seen to roll
	var img := Image.create(64, 32, false, Image.FORMAT_RGB8)
	for y in 32:
		for x in 64:
			var band := (x / 8) % 2 == 0
			var c := Color(0.78, 0.72, 0.62) if band else Color(0.5, 0.45, 0.42)
			if y < 3 or y > 28:
				c = Color(1.0, 0.84, 0.28)
			img.set_pixel(x, y, c)
	var m := StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.roughness = 0.9
	mi.material_override = m
	ball_view.add_child(mi)
	var hull := MeshInstance3D.new()
	hull.mesh = sm
	var hm := flat_mat(INK)
	hm.cull_mode = BaseMaterial3D.CULL_FRONT
	hm.grow = true
	hm.grow_amount = 0.07
	hull.material_override = hm
	hull.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ball_view.add_child(hull)


func _make_ball() -> void:
	if ball != null and is_instance_valid(ball):
		return
	ball = RigidBody3D.new()
	ball.mass = MASS
	ball.collision_layer = 8          # the heroes pass through it: they shove it by rule, not by bumping
	ball.collision_mask = 1
	ball.continuous_cd = true
	ball.can_sleep = false
	ball.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var pm := PhysicsMaterial.new()
	pm.bounce = 0.35
	pm.friction = 0.9
	ball.physics_material_override = pm
	var cs := CollisionShape3D.new()
	var sh := SphereShape3D.new()
	sh.radius = BALL_R
	cs.shape = sh
	ball.add_child(cs)
	add_child(ball)
	ball.global_position = ball_pos


func side_of(id: int) -> int:
	return int(sides.get(id, maxi(ids.find(id), 0) % 2))


## Host: a side for everybody who has none. (It used to follow from the place in the player list,
## so one player joining or leaving could swap the sides of the others in the middle of a round.)
func _deal(fresh: bool) -> void:
	if fresh:
		sides = {}
	for id in sides.keys():
		if not ids.has(id):
			sides.erase(id)
	for id in ids:
		if not sides.has(id):
			var n := [sides.values().count(0), sides.values().count(1)]
			sides[id] = 0 if n[0] <= n[1] else 1
			scores[id] = float(side_score[sides[id]])


## Where a player starts, and comes back to after a fall: their own half, facing the middle.
func respawn_spot() -> Dictionary:
	if not is_setup:
		return {}
	var side := side_of(my_id())
	var row := 0
	for id in ids:
		if id == my_id():
			break
		if side_of(id) == side:
			row += 1
	var sgn := -1.0 if side == 0 else 1.0
	var at := centre + axis * sgn * 16.0 + axis.cross(Vector3.UP) * (row * 4.0 - 2.0)
	var look := -axis * sgn
	return {"position": ground_at(at, 20.0) + Vector3.UP, "yaw": atan2(-look.x, -look.z)}


func on_phase(now: String, _old: String) -> void:
	if now == "count":
		if is_host():
			side_score = [0, 0]
			_deal(true)
			_make_ball()
			_put_ball()
		var spot := respawn_spot()
		place(spot["position"], spot["yaw"])
	if now == "over" and is_host() and ball != null:
		ball.linear_velocity = Vector3.ZERO


func _put_ball() -> void:
	ball.global_position = centre + Vector3.UP * (BALL_R + 3.0)
	ball.linear_velocity = Vector3.ZERO
	ball.angular_velocity = Vector3.ZERO
	_reset_in = 0.0
	_still = 0.0


func limit_reached() -> bool:
	return side_score[0] >= GOALS_TO_WIN or side_score[1] >= GOALS_TO_WIN


func _shove(v: Vector3) -> void:
	ball.apply_central_impulse(v * MASS)


func host_tick(delta: float) -> void:
	if ball == null or not is_instance_valid(ball):
		_make_ball()
	_deal(false)
	_wire()
	var at := ball.global_position
	if _reset_in > 0.0:
		_reset_in -= delta
		if _reset_in <= 0.0:
			_put_ball()
		return
	# what it rolls on
	var under: Dictionary = player.get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(at, at + Vector3.DOWN * (BALL_R + 0.35), 1))
	var damp := 0.08
	if not under.is_empty():
		var col = under.collider
		damp = 0.5
		if col.is_in_group("ice"):
			damp = 0.02
		elif col.is_in_group("water") or col.is_in_group("mud") or (col.is_in_group("earth") and col.wet > 0.0):
			damp = 2.6
	ball.linear_damp = damp
	ball.angular_damp = damp
	# rising air
	for u in player.structures_root.get_children():
		if u is Area3D and not u.is_queued_for_deletion():
			var d: Vector3 = at - u.global_position
			if Vector2(d.x, d.z).length() < 3.2 and d.y > -1.0 and d.y < 24.0:
				ball.apply_central_force(Vector3.UP * MASS * 44.0)
	# bodies running into it
	for id in ids:
		var b = body_of(id)
		if b == null:
			continue
		_kick_cd[id] = float(_kick_cd.get(id, 0.0)) - delta
		var d: Vector3 = at - b.global_position
		if d.length() < BALL_R + 1.1 and _kick_cd[id] <= 0.0:
			var n := d.normalized()
			var closing: float = (b.velocity - ball.linear_velocity).dot(n)
			if closing > 1.0:
				_kick_cd[id] = KICK_EVERY
				_shove(n * closing * KICK + Vector3.UP * closing * 0.18)
	# goals, and a stone that got away
	for i in 2:
		var g: Vector3 = goals[i]
		if Vector2(at.x - g.x, at.z - g.z).length() < GOAL_R and absf(at.y - g.y) < 5.0:
			var scorer := 1 - i
			side_score[scorer] += 1
			for id in ids:
				scores[id] = float(side_score[side_of(id)])
			event("goal", [scorer, side_score[0], side_score[1]])
			_reset_in = 2.5
			return
	if at.y < centre.y - 30.0 or Vector2(at.x - centre.x, at.z - centre.z).length() > HALF + 45.0:
		event("lost", [])
		_reset_in = 1.0


## Ability effects of every player (the local one and the copies of the others), on the host.
func _wire() -> void:
	for id in ids:
		var b = body_of(id)
		if b != null and not _wired.has(b.get_instance_id()):
			_wired[b.get_instance_id()] = true
			b.fx_fired.connect(_on_ability.bind(b))


func _on_ability(what: String, a: Array, b) -> void:
	if phase != "play" or not is_host() or ball == null or _reset_in > 0.0 or not is_instance_valid(b):
		return
	var at := ball.global_position
	match [String(b.el_name), what]:
		["fire", "blast"]:
			if a.size() >= 1 and a[0] is Vector3 and a[0].distance_to(at) < 9.0:
				var d: Vector3 = at - a[0]
				_shove((d.normalized() + Vector3.UP * 0.3) * 20.0 * (1.0 - d.length() / 9.0))
		["earth", "slam"]:
			if a.size() >= 1 and a[0] is Vector3 and a[0].distance_to(at) < 8.0:
				var d: Vector3 = at - a[0]
				_shove((Vector3(d.x, 0, d.z).normalized() + Vector3.UP * 0.7) * 13.0)
		["earth", "build"]:
			if a.size() >= 2 and a[0] is Vector3 and a[1] is Vector3:
				var d: Vector3 = at - a[0]
				if Vector2(d.x, d.z).length() < 3.2 and d.y > -1.0 and d.y < 4.0:
					_shove(Vector3.UP * 12.0 + a[1] * 3.0 + Vector3(d.x, 0, d.z) * 1.5)
		["air", "dash"]:
			if a.size() >= 2 and a[0] is Vector3 and a[1] is Vector3:
				var near := Geometry3D.get_closest_point_to_segment(at, a[0], a[0] + a[1].normalized() * 10.0)
				if near.distance_to(at) < 4.0:
					_shove(a[1].normalized() * 15.0 + Vector3.UP * 2.0)
		["air", "jump"]:
			if a.size() >= 1 and a[0] is Vector3 and a[0].distance_to(at) < 5.0:
				_shove((at - a[0]).normalized() * 8.0)
		["ice", "dash"]:
			if a.size() >= 1 and a[0] is Vector3 and b.global_position.distance_to(at) < 4.5:
				_shove(a[0].normalized() * 12.0)
		["water", "geyser"]:
			if a.size() >= 1 and a[0] is Vector3:
				var d: Vector3 = at - a[0]
				if Vector2(d.x, d.z).length() < 3.8 and d.y > -2.0 and d.y < 8.0:
					_shove(Vector3.UP * 16.0)


func on_event(what: String, a: Array) -> void:
	if what == "goal" and a.size() == 3:
		side_score = [int(a[1]), int(a[2])]
		var mine: bool = a[0] == side_of(my_id())
		flash("GOAL FOR %s" % SIDE_NAME[a[0]], SIDE_COL[a[0]])
		if mine:
			give_ult(25.0)
	elif what == "lost":
		flash("STONE LOST: BACK TO THE MIDDLE")


func local_tick(delta: float) -> void:
	if is_host() and ball != null and is_instance_valid(ball):
		ball_pos = ball.global_position
		ball_vel = ball.linear_velocity
		ball_view.global_position = ball_pos
		ball_view.quaternion = ball.quaternion
		_send_n += 1
		if _send_n % 3 == 0:
			link.send("b", [ball_pos, ball_vel])
	elif ball_view != null:
		# a guest: coast on the last velocity, ease onto the last position told
		ball_pos += ball_vel * delta
		var cur := ball_view.global_position
		var to := cur.lerp(ball_pos, 0.35)
		var moved := to - cur
		if moved.length() > 0.001:
			var ax := Vector3.UP.cross(moved.normalized())
			if ax.length() > 0.01:
				ball_view.rotate(ax.normalized(), moved.length() / BALL_R)
		ball_view.global_position = to


func on_msg(from: int, what: String, a: Array) -> void:
	if what == "b" and from == 1 and not is_host() and a.size() == 2 and a[0] is Vector3 and a[1] is Vector3:
		if a[0].distance_to(ball_pos) > 12.0 and ball_view != null:
			ball_view.global_position = a[0]       # it was put back: do not slide it across the field
		ball_pos = a[0]
		ball_vel = a[1]


func pack_extra() -> Array:
	var who := []
	for id in ids:
		who.append(side_of(id))
	return [side_score[0], side_score[1], who]


func unpack_extra(a: Array) -> void:
	if a.size() == 3 and a[2] is Array and a[2].size() == ids.size():
		side_score = [int(a[0]), int(a[1])]
		sides = {}
		for i in ids.size():
			sides[ids[i]] = clampi(int(a[2][i]), 0, 1)


func score_text(id: int) -> String:
	return "%s %d" % [SIDE_NAME[side_of(id)], side_score[side_of(id)]]


func shade_of(id: int) -> Color:
	return SIDE_COL[side_of(id)]


func winner_text() -> String:
	if side_score[0] == side_score[1]:
		return "A DRAW"
	return "%s WINS" % SIDE_NAME[0 if side_score[0] > side_score[1] else 1]


func hud_hint() -> String:
	var s := side_of(my_id())
	return "%s %d  :  %d %s   ·   you are %s · first to %d" % [SIDE_NAME[0], side_score[0], side_score[1], SIDE_NAME[1], SIDE_NAME[s], GOALS_TO_WIN]


func markers() -> Array:
	if goals.is_empty():
		return []
	var s := side_of(my_id())
	return [[ball_view.global_position + Vector3.UP * 1.6, PAPER, "STONE"],
		[goals[1 - s] + Vector3.UP * 3.0, SIDE_COL[s], "SCORE HERE"],
		[goals[s] + Vector3.UP * 3.0, SIDE_COL[1 - s], "DEFEND"]]


func log_extra() -> String:
	return "goals=%s ball=%s" % [str(side_score), str(ball_pos.snapped(Vector3.ONE * 0.1))]

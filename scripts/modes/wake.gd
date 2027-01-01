extends "res://scripts/modes/mode_base.gd"
## WAKE (prototype). Follow the leader, with five different bodies.
##
##   - The round is a set of short LEGS (40 s). Each leg one player LEADS and the rest CHASE.
##   - The leader just moves. Every 14 m of travel a ring is left hanging where they were.
##   - The chasers must pass through the rings, in order, before each one fades (10 s after it
##     was left). +1 to the chaser for every ring taken; +1 to the leader for every ring a chaser
##     lets fade (shared between the chasers when there are several).
##   - So the leader wants a line their own hero finds easy and the chaser's hero finds hard (a
##     triple jump to a ledge, a swing under a beam, a skate across a gap on ice that melts behind
##     them) and may wreck the way behind: a wall across the line, mud on the landing, the ice
##     road shattered. The chaser answers with their own kit: build up to it, melt through it.
##   - A leader who stops (no ring for 4 s) hands every chaser a point.
##   - Everyone who was there at the start leads the same number of legs (somebody who joins later
##     chases until the next round; the legs of somebody who leaves are dropped). Most points wins.
##   - Nobody casts in the rest before a leg, and everyone starts it from the same place.
##   - Alone, a ghost leads along the map's course so the mode can be tried.
##
## The leader's machine says where the rings are; each chaser's machine says which it took or
## missed; the host keeps the score.

const LEG := 40.0
const REST := 4.0
const RING_GAP := 14.0            # m the leader travels between rings
const RING_MIN_T := 0.7           # s, at least, between rings
const RING_LIFE := 10.0
const RING_R := 2.7               # drawn
const TAKE_R := 4.6               # counts
const STALL := 4.0
const GHOST_SPEED := 17.0

var leg := -1
var leader := -1                  # peer id; 0 = the ghost
var go := false                   # false = the few seconds of rest before a leg
var leg_left := 0.0
var legs_total := 4
var leads := {}                   # host: who was there at the start -> legs led so far
var leg_time := LEG            # --leg=S shortens it for tests

var rings: Array = []             # {idx, pos, born (msec), node}
var next_idx := 0                 # chaser: the ring to take next
var dropped := 0                  # leader: rings left this leg
var taken := {}                   # id -> rings taken this round
var lost := {}                    # id -> rings missed this round
var _last_ring_pos := Vector3.INF
var _last_ring_t := 0.0
var _prev := Vector3.ZERO
var _have_prev := false
var _stall := 0.0
var _seen_leg := -1
var _seen_go := false
var _ghost_path: Array = []
var _ghost_s := 0.0
var _ghost_node: MeshInstance3D
var _last_leader := -1           # host: who led the leg before this one
var _pool: Array = []


func _init() -> void:
	mode_id = "wake"
	title = "WAKE"
	rules = [
		"One leads, the rest chase. The leader leaves a ring every 14 m.",
		"Chasers: fly through the rings in order before they fade. +1 each.",
		"Leader: +1 for every ring they miss. Pick a hard line, wreck the way behind you.",
	]


func setup() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--leg="):
			leg_time = maxf(4.0, float(a.substr(6)))
	centre = ground_at(player.spawn, 60.0)
	if world != null and world.has_method("course_points"):
		for p in world.course_points():
			if p is Vector3:
				_ghost_path.append(p)
	if _ghost_path.size() < 2:
		for k in 8:
			_ghost_path.append(centre + Vector3(cos(k * TAU / 8.0) * 28.0, 5.0 + 3.0 * (k % 2), sin(k * TAU / 8.0) * 28.0))


func on_phase(now: String, _old: String) -> void:
	if now == "count" and is_host():
		var n := ids.size()
		legs_total = 3 if n == 1 else (4 if n == 2 else n)
		round_time = legs_total * (leg_time + REST)
	if now == "play":
		taken = {}
		lost = {}
		if is_host():
			leg = -1
			leader = -1
			go = false
			leads = {}
			for id in ids:
				leads[id] = 0
			time_left = legs_total * (leg_time + REST)
	if now != "play":
		_clear_rings()
		_seen_leg = -1


## Host: who leads next = whoever has led least, in the order of the player list.
func _next_leader() -> int:
	if ids.size() < 2:
		return 0
	var best: int = ids[0]
	for id in ids:
		if leads.has(id) and int(leads[id]) < int(leads.get(best, 1000)):
			best = id
	return best


func lead_name() -> String:
	return "THE GHOST" if leader == 0 else name_of(leader).to_upper()


func host_tick(delta: float) -> void:
	# a practice round alone ends when somebody joins, a real one when nobody is left to play
	if (leads.size() < 2) != (ids.size() < 2):
		time_left = 0.0
		return
	if leads.size() > 1:
		# somebody left: their legs are dropped, and so is the one they were leading
		var still := 0
		for id in ids:
			if leads.has(id):
				still += maxi((2 if leads.size() == 2 else 1) - int(leads[id]), 0)
		var now_total := leg + 1 + still
		if now_total != legs_total:
			time_left += (now_total - legs_total) * (leg_time + REST)
			legs_total = now_total
		if leader > 0 and not ids.has(leader):
			time_left = still * (leg_time + REST) - 0.01
			if still == 0:
				return
	var total := legs_total * (leg_time + REST)
	var el := clampf(total - time_left, 0.0, total - 0.01)
	var l := int(el / (leg_time + REST))
	var within := el - l * (leg_time + REST)
	if l != leg:
		leg = l
		_last_leader = leader
		leader = _next_leader()
		if leads.has(leader):
			leads[leader] += 1
		_stall = 0.0
		_ghost_s = 0.0
	go = within >= REST
	leg_left = leg_time + REST - within
	if not go:
		return
	if leader == 0:
		_ghost(delta)
	_stall += delta
	if _stall >= STALL and leader != 0:
		_stall = 0.0
		for id in ids:
			if id != leader:
				add_score(id, 1.0)
		event("stall", [])


## Solo: a ghost that flies the map's course and leaves the rings.
func _ghost(delta: float) -> void:
	_ghost_s += GHOST_SPEED * delta
	var s := _ghost_s
	var n := _ghost_path.size()
	var i := 0
	var guard := 0
	while guard < 200:
		guard += 1
		var a: Vector3 = _ghost_path[i % n]
		var b: Vector3 = _ghost_path[(i + 1) % n]
		var d := a.distance_to(b)
		if d < 0.01:
			i += 1                    # two course points in one place (a course that closes on itself)
			continue
		if s <= d:
			var at := a.lerp(b, s / d)
			_show_ghost(at)
			if _last_ring_pos == Vector3.INF or at.distance_to(_last_ring_pos) >= RING_GAP:
				_host_ring(at)
			return
		s -= d
		i += 1


func _show_ghost(at: Vector3) -> void:
	if _ghost_node == null:
		_ghost_node = MeshInstance3D.new()
		var ball := SphereMesh.new()
		ball.radius = 0.6
		ball.height = 1.2
		_ghost_node.mesh = ball
		_ghost_node.material_override = flat_mat(GOLD)
		_ghost_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_ghost_node)
	if not _ghost_node.visible or _ghost_node.global_position.distance_to(at) > 5.0:
		_ghost_node.visible = true
		_ghost_node.global_position = at
		_ghost_node.reset_physics_interpolation()
	_ghost_node.global_position = at


func _host_ring(at: Vector3) -> void:
	_last_ring_pos = at
	_stall = 0.0
	event("ring", [leg, dropped, at])
	dropped += 1


func casting_held() -> bool:
	return phase == "play" and not go


## Where this player starts the leg: the chasers in a row, the leader a few metres ahead.
func _start_line() -> Vector3:
	var i := maxi(ids.find(my_id()), 0)
	return ground_at(centre + Vector3(i * 3.0 - 3.0, 0, -6.0 if leader == my_id() else 0.0), 20.0) + Vector3.UP


func local_tick(delta: float) -> void:
	if _ghost_node != null and (phase != "play" or not go or leader != 0):
		_ghost_node.visible = false
	if phase != "play":
		return
	if leg != _seen_leg or go != _seen_go:
		if leg != _seen_leg:
			_clear_rings()
		_seen_leg = leg
		_seen_go = go
		if go:
			var line := _start_line()
			if player.global_position.distance_to(line) > 3.0:
				place(line, 0.0)          # no head start taken in the rest
				_have_prev = false
			flash("YOU LEAD: LEAVE THEM BEHIND" if leader == my_id() else "CHASE %s" % lead_name())
		elif leg >= 0:
			# everyone starts a leg from the same place
			var lead := leader == my_id()
			place(_start_line(), 0.0)
			_have_prev = false
			flash("LEG %d OF %d · %s" % [leg + 1, legs_total, "YOU LEAD" if lead else "%s LEADS" % lead_name()])
	var pos: Vector3 = player.global_position
	if go and leader == my_id():
		_last_ring_t += delta
		if _last_ring_pos == Vector3.INF or (pos.distance_to(_last_ring_pos) >= RING_GAP and _last_ring_t >= RING_MIN_T):
			_last_ring_pos = pos
			_last_ring_t = 0.0
			claim("ring", [leg, pos])
	elif leader != my_id():
		_chase(pos)
	_prev = pos
	_have_prev = true
	_show_rings()


func _chase(pos: Vector3) -> void:
	var now := Time.get_ticks_msec()
	if not rings.is_empty() and rings[0].idx > next_idx:
		next_idx = rings[0].idx       # joined in the middle of a leg: start at the oldest ring there is
	for r in rings:          # oldest first: after a hitch several can have faded, and each one counts
		if r.idx != next_idx:
			continue
		var a: Vector3 = _prev if _have_prev and _prev.distance_to(pos) < 20.0 else pos
		if Geometry3D.get_closest_point_to_segment(r.pos, a, pos).distance_to(r.pos) <= TAKE_R:
			next_idx += 1
			flash("+1", Color(0.6, 1.0, 0.6))
			give_ult(3.0)
			claim("hit", [leg, r.idx])
		elif now - r.born > RING_LIFE * 1000.0:
			next_idx += 1
			flash("RING FADED", Color(1.0, 0.5, 0.4))
			claim("miss", [leg, r.idx])
		else:
			return


func on_claim(from: int, what: String, a: Array) -> void:
	if phase != "play" or a.size() != 2 or not (a[0] is int):
		return
	var led_by := leader
	if a[0] == leg - 1 and not go and what != "ring":
		led_by = _last_leader          # taken or missed in the last moment of the leg that just ended
	elif a[0] != leg:
		return
	match what:
		"ring":
			if from == leader and go and a[1] is Vector3 and a[1].is_finite():
				_host_ring(a[1])
		"hit":
			if from != led_by:
				add_score(from, 1.0)
				taken[from] = int(taken.get(from, 0)) + 1
		"miss":
			if from != led_by:
				lost[from] = int(lost.get(from, 0)) + 1
				if led_by > 0 and ids.has(led_by):
					add_score(led_by, 1.0 / maxf(ids.size() - 1, 1.0))
					event("missed", [led_by])


func on_event(what: String, a: Array) -> void:
	match what:
		"ring":
			if a.size() == 3 and a[0] is int and a[1] is int and a[2] is Vector3:
				if a[0] != _seen_leg and not is_host():
					return
				var node: Node3D = _pool.pop_back() if not _pool.is_empty() else _new_ring()
				node.visible = true
				node.global_position = a[2]
				rings.append({"idx": a[1], "pos": a[2], "born": Time.get_ticks_msec(), "node": node})
				if leader == my_id() and not is_host():
					dropped = a[1] + 1
		"stall":
			flash("LEADER STALLED" + ("" if leader == my_id() else "  +1"), Color(1.0, 0.5, 0.4) if leader == my_id() else Color(0.6, 1.0, 0.6))
		"missed":
			if a.size() == 1 and a[0] == my_id():
				flash("THEY MISSED ONE", Color(0.6, 1.0, 0.6))
				give_ult(3.0)


func _new_ring() -> Node3D:
	var node := ring_node(RING_R, GOLD, 0.0, 0.2)
	node.get_node("Ring").rotation.x = PI * 0.5       # upright
	return node


func _clear_rings() -> void:
	for r in rings:
		r.node.visible = false
		_pool.append(r.node)
	rings.clear()
	next_idx = 0
	dropped = 0
	_last_ring_pos = Vector3.INF
	_last_ring_t = 0.0


func _show_rings() -> void:
	var now := Time.get_ticks_msec()
	var cam := get_viewport().get_camera_3d()
	var i := 0
	while i < rings.size():
		var r: Dictionary = rings[i]
		var age: float = (now - r.born) / 1000.0
		var done: bool = age > RING_LIFE + 0.5 or (leader != my_id() and r.idx < next_idx)
		if done:
			r.node.visible = false
			_pool.append(r.node)
			rings.remove_at(i)
			continue
		var mine_next: bool = leader != my_id() and r.idx == next_idx
		var left := clampf(1.0 - age / RING_LIFE, 0.0, 1.0)
		var c := GOLD if mine_next else Color(1.0, 0.95, 0.8, 0.35)
		if mine_next and left < 0.3 and int(now / 120.0) % 2 == 0:
			c = Color(1.0, 0.4, 0.3)
		tint(r.node, c)
		r.node.scale = Vector3.ONE * (1.15 if mine_next else 0.8)
		if cam != null:
			var to: Vector3 = cam.global_position - r.node.global_position
			to.y = 0.0
			if to.length() > 0.5:
				r.node.rotation.y = atan2(to.x, to.z)
		i += 1


func pack_extra() -> Array:
	var t := []
	var m := []
	for id in ids:
		t.append(int(taken.get(id, 0)))
		m.append(int(lost.get(id, 0)))
	return [leg, leader, go, leg_left, legs_total, t, m]


func unpack_extra(a: Array) -> void:
	if a.size() != 7 or not (a[0] is int) or not (a[1] is int) or not (a[2] is bool) or not (a[5] is Array) or not (a[6] is Array):
		return
	leg = a[0]
	leader = a[1]
	go = a[2]
	leg_left = float(a[3])
	legs_total = int(a[4])
	if a[5].size() == ids.size() and a[6].size() == ids.size():
		for i in ids.size():
			taken[ids[i]] = int(a[5][i])
			lost[ids[i]] = int(a[6][i])


func hud_hint() -> String:
	var t := maxf(leg_left - (0.0 if go else leg_time), 0.0)
	if not go:
		return "LEG %d OF %d · %s · starts in %d" % [leg + 1, legs_total,
			"YOU LEAD" if leader == my_id() else "%s LEADS" % lead_name(), int(ceil(t))]
	if leader == my_id():
		return "YOU LEAD · %d s left · rings left behind %d" % [int(ceil(leg_left)), dropped]
	for r in rings:
		if r.idx == next_idx:
			var left: float = RING_LIFE - (Time.get_ticks_msec() - r.born) / 1000.0
			return "CHASE · %d s left in the leg · next ring fades in %.1f s" % [int(ceil(leg_left)), maxf(left, 0.0)]
	return "CHASE · %d s left in the leg · waiting for the next ring" % int(ceil(leg_left))


func markers() -> Array:
	if leader == my_id() or not go:
		return []
	for r in rings:
		if r.idx == next_idx:
			return [[r.pos, GOLD, "RING"]]
	return []


func score_text(id: int) -> String:
	return "%.1f" % float(scores.get(id, 0.0)) if ids.size() > 2 else "%d" % int(round(float(scores.get(id, 0.0))))


func log_extra() -> String:
	return "leg=%d leader=%d go=%s taken=%s lost=%s" % [leg, leader, str(go), str(taken), str(lost)]

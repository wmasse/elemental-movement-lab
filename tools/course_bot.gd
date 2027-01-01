extends "res://tools/clips/clip_base.gd"
## Course bot: runs the loaded map's time-trial course gate to gate with one element's kit,
## through the real player and real inputs (look angles + Input actions, one decision per
## physics tick), with normal energy. It is not a fast player; it proves each leg can be done
## with that kit and measures a time. The per-element driving is in tools/course_bot_<el>.gd.
##
##   godot --headless --fixed-fps 60 --path <project> -- --run=res://tools/course_bot_<el>.gd \
##         --map=<id> [--nopickups] [--bot-log] [--bot-legs=3,4] [--bot-shots=<folder>]
##
## Output (every line starts with "BOT"):
##   BOT start ...          the restart spot: facing error to gate 0 and what is in the way
##   BOT leg a->b ...       reached or not, time, lowest energy, deaths, rescues, stuck events
##   BOT RESULT ...         lap time as the mode measured it, and whether the run was clean
## A leg that is not reached in LEG_LIMIT seconds (or after three deaths) is logged as FAILED
## and the bot is placed on that gate so the rest of the course still gets tested; a death
## (fell off the map) puts it back at the last gate it passed. Either makes the lap not clean.
## --bot-legs=a,b runs only the legs that END at those gates, each from a standing start at
## the gate before. --bot-shots (windowed run) saves a picture from the player camera when a
## leg fails or the bot gets stuck. --bot-set=name=value,... changes numbers of the player for the
## run (what does this setting cost?), --bot-nudge=M starts M metres to the side: a lap is one
## sample of a bot that bumps into things, so compare several nudges before blaming a change.

const LEG_LIMIT := 75.0       # seconds allowed per leg
const RUN_LIMIT := 1200.0     # seconds allowed for the whole run
const STUCK_AFTER := 6.0      # seconds without getting 2 m closer = one stuck event

var mode
var gates: Array = []         # gate centres
var floor_y: Array = []       # height of the floor under each gate
var pass_y: Array = []        # lowest the body's centre can be and still go through each gate
var tgt := 0                  # index of the gate being chased
var prev_gate := -1           # the gate the leg started from (-1: the restart spot)
var route: Array = []         # polyline from there to gates[tgt]
var route_len := 0.0
var verbose := false
var shots_dir := ""
var only_legs: Array = []

var leg_tick0 := 0
var leg_emin := 0.0
var leg_deaths := 0
var leg_stuck := 0
var leg_rescue0 := 0
var leg_best := 0.0
var leg_best_tick := 0
var legs: Array = []
var assists := 0
var deaths := 0
var last_pos := Vector3.ZERO
var state := ""               # free text set by the element policy, for the log
var escape_until := 0         # while tick_n is below this the bot backs away instead of driving
var escape_to := Vector3.ZERO
var _busy_ticks := 0
var _detour := Vector3.ZERO
var _detour_until := 0


## The element this bot plays. Overridden.
func element() -> String:
	return "earth"


## One decision per physics tick. Overridden.
func drive() -> void:
	pass


## Called when no progress was made for STUCK_AFTER seconds; `n` counts up within a leg.
func unstick(n: int) -> void:
	back_off(n)


## A key tap: pressed now and let go `n` ticks later, but only if it is not already held, so
## asking again every tick gives separate presses instead of one endless one.
func poke(a: String, n := 3) -> void:
	if not Input.is_action_pressed(a):
		pulse(a, n)


## A policy calls this while it is standing still on purpose (refilling, riding something up),
## so the wait is not counted as being stuck. Capped: a wait that never ends still shows up.
func busy() -> void:
	if _busy_ticks < 900:
		_busy_ticks += 1
		leg_best_tick += 1


## Called whenever a new leg starts (after a gate, a death or an assist).
func leg_started() -> void:
	pass


# ---------------------------------------------------------------- the run

func tick(n := 1) -> void:
	for i in n:
		# the camera rig normally follows once per rendered frame: keep aim rays on this tick's look
		p.pivot.global_position = p.global_position + Vector3(0, 0.7, 0)
		p.pivot.rotation = Vector3(p.pitch, p.yaw, 0)
		await super.tick()


func run() -> void:
	mode = main.mode
	for a in OS.get_cmdline_user_args():
		if a == "--bot-log":
			verbose = true
		if a.begins_with("--bot-shots="):
			shots_dir = a.substr(12)
		if a.begins_with("--bot-legs="):
			for s in a.substr(11).split(","):
				only_legs.append(int(s))
	await tick(40)
	if mode == null or mode.points.size() < 2:
		print("BOT no course")
		finish()
		return
	p.set_element(element())
	p.infinite_energy = false
	await tick(5)
	mode.restart()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--bot-set="):
			for kv in a.substr(10).split(","):
				p.set(kv.get_slice("=", 0), float(kv.get_slice("=", 1)))
		if a.begins_with("--bot-nudge="):
			p.global_position.x += float(a.substr(12))
	await tick(30)
	gates = mode.points
	for g in gates:
		var f := ray(g, g + Vector3.DOWN * 14.0)
		floor_y.append(f.position.y if not f.is_empty() else g.y - 1.5)
		# standing under the ring counts when the ring is low enough; otherwise it is a gate in the air
		pass_y.append(maxf(floor_y[-1] + 0.9, g.y - 3.0))
	var map_id: String = load("res://scripts/world/maps.gd").current_id()
	var pick := "off" if "--nopickups" in OS.get_cmdline_user_args() else "on"
	print("BOT begin map=%s el=%s pickups=%s gates=%d length=%.0f medals=%s" % [map_id, element(), pick,
		gates.size(), mode.course_length, str(mode.medal_times)])
	_check_start()
	if only_legs.is_empty():
		await _lap()
	else:
		await _single_legs()
	var clean := assists == 0 and deaths == 0
	var failed := 0
	for l in legs:
		if not l.reached:
			failed += 1
	print("BOT RESULT map=%s el=%s pickups=%s finished=%s time=%.2f clean=%s failed_legs=%d deaths=%d stuck=%d rescues=%d" % [
		map_id, element(), pick, mode.state == 2, mode.time, clean, failed, deaths, _sum("stuck"), _sum("rescues")])
	release_all()
	await tick(2)
	finish()


func _sum(key: String) -> int:
	var t := 0
	for l in legs:
		t += int(l[key])
	return t


func _lap() -> void:
	var seen: int = mode.passes
	_begin_leg()
	var total := 0
	while mode.state != 2 and total < int(RUN_LIMIT * 60.0):
		total += 1
		if mode.passes != seen:
			seen = mode.passes
			_end_leg(true)
			if mode.state == 2:
				break
			_begin_leg()
		if await _watch():
			seen = mode.passes
			if mode.state == 2:
				break
			_begin_leg()
		_step()
		_trace()
		await tick()


## Each requested leg on its own: standing at the gate before it, full energy, clock running.
func _single_legs() -> void:
	for g in only_legs:
		var n := gates.size()
		var from: int = (int(g) - 1 + n) % n
		release_all()
		p.end_abilities()
		load("res://scripts/fx.gd").clear_builds(p.structures_root)
		teleport(stand(from))
		mode.state = 1
		mode.passes = from + 1 if g != 0 else n
		mode.run_element = p.el_name
		mode.splits = []
		mode.splits.resize(mode.passes)
		mode.splits.fill(0.0)
		mode.time = 0.0
		mode._prev_pos = p.global_position
		mode._refresh_gates()
		var d: Vector3 = gates[g] - gates[from]
		p.yaw = atan2(-d.x, -d.z)
		p.energy = p.max_energy
		await tick(20)
		var seen: int = mode.passes
		_begin_leg()
		while mode.passes == seen:
			if await _watch():
				break
			_step()
			_trace()
			await tick()
		if mode.passes != seen:
			_end_leg(true)


func _step() -> void:
	if tick_n >= escape_until:
		drive()
		return
	# backing out of a dead end: everything let go, walk (and hop) to a spot behind and to the side
	state = "back off"
	for a in ["ability_1", "ability_2", "ability_3", "ability_4", "slide"]:
		release(a)
	face(escape_to, -0.1, 9.0)
	press("move_forward")
	if p.is_on_floor() and tick_n % 30 == 0:
		poke("jump", 12)


## Walk away from the gate for a moment, to one side then the other, further each time.
func back_off(n: int) -> void:
	var at: Vector3 = p.global_position
	var away := Vector3(at.x - goal().x, 0, at.z - goal().z)
	away = away.normalized() if away.length() > 0.5 else -p.flat_forward()
	away = away.rotated(Vector3.UP, (0.9 if n % 2 == 0 else -0.9))
	escape_to = at + away * (8.0 + 3.0 * n)
	escape_until = tick_n + 70 + 15 * n


func _check_start() -> void:
	var st: Vector3 = p.global_position
	var g0: Vector3 = gates[0]
	var err := rad_to_deg(yaw_err(g0))
	var blocked := []
	for h in [-0.5, 0.0, 0.6]:
		var a: Vector3 = st + Vector3.UP * float(h)
		var b: Vector3 = Vector3(g0.x, a.y, g0.z)
		var hit := ray(a, b)
		if not hit.is_empty() and hit.normal.y < 0.75:
			blocked.append("%.1f m ahead at %.1f m above the feet" % [a.distance_to(hit.position), float(h) + 0.9])
	print("BOT start spot=%s on_floor=%s facing_error=%.0f deg to gate 0 at %.1f m, run-up %s" % [
		str(st.snapped(Vector3.ONE * 0.1)), p.is_on_floor(), err, hdist(st, g0),
		"clear" if blocked.is_empty() else "BLOCKED " + "; ".join(blocked)])


func _begin_leg() -> void:
	tgt = mode.next_gate()
	prev_gate = -1 if mode.state != 1 else (tgt - 1 + gates.size()) % gates.size()
	var a: Vector3 = p.global_position if prev_gate < 0 else gates[prev_gate]
	_plan(a, gates[tgt])
	leg_tick0 = tick_n
	leg_emin = p.energy
	leg_deaths = 0
	leg_stuck = 0
	leg_rescue0 = p.rescues
	leg_best = remaining()
	leg_best_tick = tick_n
	_busy_ticks = 0
	last_pos = p.global_position
	leg_started()


func _end_leg(reached: bool) -> void:
	var t := (tick_n - leg_tick0) * DT
	if reached and mode.splits.size() >= 2 and prev_gate >= 0 and only_legs.is_empty():
		t = mode.splits[-1] - mode.splits[-2]
	var rec := {"from": prev_gate, "to": tgt, "reached": reached, "time": t, "emin": leg_emin,
		"deaths": leg_deaths, "stuck": leg_stuck, "rescues": p.rescues - leg_rescue0}
	legs.append(rec)
	print("BOT leg %s->%d %s time=%.2f energy_min=%.0f deaths=%d rescues=%d stuck=%d len=%.0f rise=%.1f" % [
		"start" if prev_gate < 0 else str(prev_gate), tgt, "reached" if reached else "FAILED", t, leg_emin,
		leg_deaths, rec.rescues, leg_stuck, route_len, route[-1].y - route[0].y])


## Deaths, stuck events and the per-leg time limit. Returns true when it moved the bot past
## the gate (the leg was given up), so the caller starts the next one.
func _watch() -> bool:
	var at: Vector3 = p.global_position
	leg_emin = minf(leg_emin, p.energy)
	# a respawn: back at the spawn point, or at the last gate passed while the clock runs
	if last_pos.distance_to(at) > 8.0 and p.velocity.length() < 2.0:
		deaths += 1
		leg_deaths += 1
		print("BOT   death on leg ->%d: last seen at %s (%s)" % [tgt, str(last_pos.snapped(Vector3.ONE * 0.1)), state])
		await _snap("death")
		release_all()
		p.end_abilities()
		teleport(mode.start_position() if prev_gate < 0 else stand(prev_gate))
		await tick(2)
		leg_best = remaining()
		leg_best_tick = tick_n
		leg_started()
	last_pos = p.global_position
	var rem := remaining()
	if rem < leg_best - 2.0:
		leg_best = rem
		leg_best_tick = tick_n
	elif (tick_n - leg_best_tick) * DT > STUCK_AFTER:
		leg_stuck += 1
		leg_best = rem
		leg_best_tick = tick_n
		print("BOT   stuck on leg ->%d at %s, %.1f m from the gate (%s)" % [tgt, str(at.snapped(Vector3.ONE * 0.1)), rem, state])
		await _snap("stuck")
		unstick(leg_stuck)
	if (tick_n - leg_tick0) * DT > LEG_LIMIT or leg_deaths >= 3:
		_end_leg(false)
		await _snap("failed")
		assists += 1
		release_all()
		p.end_abilities()
		teleport(gates[tgt])
		await tick(3)
		return true
	return false


func _snap(what: String) -> void:
	if shots_dir == "" or DisplayServer.get_name() == "headless":
		return
	await shot("%s/%s_gate%02d_%s_%d.png" % [shots_dir, element(), tgt, what, tick_n])


func _trace() -> void:
	if verbose and tick_n % 20 == 0:
		print("BOT   t=%6.2f ->%d pos=(%6.1f,%5.1f,%6.1f) hs=%4.1f vy=%5.1f floor=%s surf=%s en=%3.0f rem=%5.1f s=%4.1f/%4.1f %s" % [
			(tick_n - leg_tick0) * DT, tgt, p.global_position.x, p.global_position.y, p.global_position.z,
			hspeed(), p.velocity.y, "Y" if p.is_on_floor() else "n", p.surface, p.energy, remaining(),
			route_s(), route_len, state])


# ---------------------------------------------------------------- the route

## Polyline from a to b. Straight when the line is clear; otherwise one waypoint to the side
## of, or above, whatever is in the way (the same search the map's own gate check uses).
func _plan(a: Vector3, b: Vector3) -> void:
	route = [a, b]
	if not ray(a, b).is_empty():
		var side := (b - a).cross(Vector3.UP).normalized()
		var found := false
		for o in [Vector3.UP * 4.0, side * 6.0, -side * 6.0, Vector3.UP * 8.0, side * 12.0, -side * 12.0,
				Vector3.UP * 14.0, Vector3.UP * 22.0]:
			for t in [0.5, 0.25, 0.75]:
				var m: Vector3 = a.lerp(b, float(t)) + o
				if not found and ray(a, m).is_empty() and ray(m, b).is_empty() and ray(m, m + Vector3.DOWN * 0.9).is_empty():
					route = [a, m, b]
					found = true
	route_len = 0.0
	for i in route.size() - 1:
		route_len += hdist(route[i], route[i + 1])


## Distance along the route (measured on the map, heights ignored) of the point nearest the player.
func route_s() -> float:
	var at := Vector2(p.global_position.x, p.global_position.z)
	var best := 0.0
	var best_d := INF
	var acc := 0.0
	for i in route.size() - 1:
		var a := Vector2(route[i].x, route[i].z)
		var b := Vector2(route[i + 1].x, route[i + 1].z)
		var l := a.distance_to(b)
		var t := clampf((at - a).dot(b - a) / maxf(l * l, 0.0001), 0.0, 1.0)
		var d := at.distance_to(a.lerp(b, t))
		if d < best_d:
			best_d = d
			best = acc + l * t
		acc += l
	return best


func route_at(s: float) -> Vector3:
	var acc := 0.0
	for i in route.size() - 1:
		var l := hdist(route[i], route[i + 1])
		if s <= acc + l or i == route.size() - 2:
			return route[i].lerp(route[i + 1], clampf((s - acc) / maxf(l, 0.0001), 0.0, 1.0))
		acc += l
	return route[-1]


## The point to steer at: `lead` metres further along the route than the player.
func carrot(lead: float) -> Vector3:
	return route_at(minf(route_s() + lead, route_len))


func goal() -> Vector3:
	return gates[tgt]


## Where a body stands under gate i.
func stand(i: int) -> Vector3:
	return Vector3(gates[i].x, floor_y[i] + 0.95, gates[i].z)


func remaining() -> float:
	return p.global_position.distance_to(gates[tgt])


func ray(a: Vector3, b: Vector3) -> Dictionary:
	return p.ray(a, b)


## Height of the first solid thing under (x, z) looking down from `from_y`; -999 when nothing.
func ground_y(x: float, z: float, from_y: float) -> float:
	var hit := ray(Vector3(x, from_y, z), Vector3(x, from_y - 300.0, z))
	return hit.position.y if not hit.is_empty() else -999.0


## Metres of air under the body (40 when there is nothing close).
func under_me() -> float:
	var at: Vector3 = p.global_position
	var hit := ray(at, at + Vector3.DOWN * 40.0)
	return at.y - 0.9 - hit.position.y if not hit.is_empty() else 40.0


## True when gate i cannot be taken from its floor (the ring hangs in the air).
func air_gate(i: int) -> bool:
	return pass_y[i] > floor_y[i] + 1.0


func feet_y() -> float:
	return p.global_position.y - 0.9


## How far above the ground the route runs at distance s along it.
func route_clearance(s: float) -> float:
	var q := route_at(s)
	return q.y - ground_y(q.x, q.z, q.y + 0.5)


## Height a climber limited to `slope` (rise per metre) must already have at distance s along
## the route to still get onto the floor of the gate ahead.
func need_y(s: float, slope: float, margin := 4.0) -> float:
	return floor_y[tgt] - slope * maxf(route_len - s - margin, 0.0)


# ---------------------------------------------------------------- shared driving

## Look toward a point on the map (heading only) at a hand-on-mouse rate, with a set pitch.
func face(target: Vector3, pitch := -0.12, rate := 7.0) -> void:
	turn(heading_to(target), pitch, rate, 4.0)


## Angle (radians) between this leg and the next one: how hard the turn at the gate is.
func turn_after_gate() -> float:
	var a: Vector3 = route[-2]
	var b: Vector3 = gates[tgt]
	var c: Vector3 = gates[(tgt + 1) % gates.size()]
	return absf(Vector2(b.x - a.x, b.z - a.z).angle_to(Vector2(c.x - b.x, c.z - b.z)))


## Speed to carry now so the turn at the gate can still be made: `top` on the straight, down
## toward `slow` close to a sharp corner.
func corner_speed(top: float, slow := 11.0, brake := 18.0) -> float:
	var v_gate := lerpf(top, slow, clampf((turn_after_gate() - 0.3) / 0.9, 0.0, 1.0))
	var left := maxf(hdist(p.global_position, goal()) - 5.0, 0.0)
	return minf(top, sqrt(v_gate * v_gate + 2.0 * brake * left))


## The floor ends within the next moment of travel (a drop of more than `drop` metres).
func edge_ahead(drop := 3.0) -> bool:
	var v: Vector3 = p.hv()
	if v.length() < 1.0:
		return false
	var at: Vector3 = p.global_position + v.normalized() * (1.2 + v.length() * 0.3)
	return ground_y(at.x, at.z, p.global_position.y + 0.5) < feet_y() - drop


## Running on the ground, shared by every element: steer at the route, slide to keep speed
## that a kit gave, ease off for corners, and never run off an edge the route does not take.
## `may_drop` is for legs that do go over an edge here. Returns the speed it is aiming for.
func ground_drive(top: float, may_drop := false) -> float:
	var hs := hspeed()
	var c := carrot(clampf(hs * 0.6, 6.0, 16.0))
	face(c)
	var want := corner_speed(top)
	var off := yaw_err(c)
	if not may_drop and edge_ahead():
		want = minf(want, 2.5 if off > 0.5 else 6.0)
	if hs > want + 3.0 or (off > 1.0 and hs > 9.0):
		release("move_forward")
		release("slide")
	else:
		press("move_forward")
		if hs > 12.5 and off < 0.35:
			press("slide")
		else:
			release("slide")
	hop_low_walls()
	return want


## Something solid and steep right in front of the feet, lower than a jump? Then hop it.
func hop_low_walls() -> bool:
	if not p.is_on_floor():
		return false
	var v: Vector3 = p.hv()
	var dir: Vector3 = v.normalized() if v.length() > 1.0 else p.flat_forward()
	var at: Vector3 = p.global_position
	var reach := 1.4 + v.length() * 0.18
	var low := ray(at + Vector3.DOWN * 0.45, at + Vector3.DOWN * 0.45 + dir * reach)
	if low.is_empty() or low.normal.y > 0.72:
		return false
	var high := ray(at + Vector3.UP * 1.5, at + Vector3.UP * 1.5 + dir * (reach + 0.8))
	if high.is_empty():
		poke("jump", 12)
		return true
	return false


## Aim point for a flyer following the route: the carrot, raised or lowered by how far the
## body is under or over the route where it is now.
func fly_point(lead: float, above := 0.8) -> Vector3:
	var s := route_s()
	var c := route_at(minf(s + lead, route_len))
	var err: float = route_at(s).y + above - p.global_position.y
	return c + Vector3.UP * (above + clampf(err * 0.9, -5.0, 9.0))


## Where to fly so as not to fly into a wall: the wanted point if the way to it is clear,
## otherwise a waypoint from which it is (beside, above or behind whatever is in the way).
## A chosen waypoint is kept until it is reached or the straight way opens up.
func clear_aim(target: Vector3) -> Vector3:
	var at: Vector3 = p.global_position
	if ray(at, target).is_empty():
		_detour_until = 0
		return target
	if tick_n < _detour_until and at.distance_to(_detour) > 2.0:
		return _detour
	var to := target - at
	var flat := Vector3(to.x, 0, to.z)
	flat = flat.normalized() if flat.length() > 0.05 else p.flat_forward()
	var right := flat.cross(Vector3.UP)
	for reach in [6.0, 12.0, 20.0, 30.0]:
		for c in [[0.0, 0.6], [0.0, 1.2], [0.8, 0.3], [-0.8, 0.3], [0.0, 1.57], [1.57, 0.0], [-1.57, 0.0],
				[1.57, 0.7], [-1.57, 0.7], [2.4, 0.2], [-2.4, 0.2], [3.14, 0.3]]:
			var f: Vector3 = (flat * cos(float(c[0])) + right * sin(float(c[0]))).normalized()
			var m: Vector3 = at + (f * cos(float(c[1])) + Vector3.UP * sin(float(c[1]))) * float(reach)
			if ray(at, m).is_empty() and ray(m, target).is_empty():
				_detour = m
				_detour_until = tick_n + 90
				return m
	return target


## The most the route stands clear of the ground between `from` and `to` metres ahead.
func air_ahead(from: float, to: float) -> float:
	var s := route_s()
	var worst := 0.0
	var d := from
	while d <= to:
		if s + d <= route_len:
			worst = maxf(worst, route_clearance(s + d))
		d += 4.0
	return worst

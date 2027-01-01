extends Node
## Scripted playtester. Drives the real player with Input.action_press / release the way a
## person would chain inputs, samples the body every physics tick, and prints metrics.
##
## Run:  godot --headless --path <project> -- --playtest
## Optional user args:
##   --only=base,earth,ice,air,fire,water,cross,traverse,builds   run a subset
##   (builds = built-structure robustness; it picks its sites for whichever map is loaded,
##    so run it WITHOUT --greybox as well: that is where slopes, overhangs and rock walls are)
##   --pt-speed=N     simulate N x faster than real time (default 8, delta stays 1/60)
##   --map=sunwash|duskwater|cloudrest   which map (a game option; builds works on all three)
##   --nopickups      (a game option) no map pickups: a Surge pickup on the lane spoils speed numbers
##   --builds-parts=drops,respawn,foreign,discs,kits,fuzz   parts of the builds group (default all):
##        drops    a grid over the whole map: drop onto it, bury the body under it, throw it at it
##        respawn  respawn in the middle of each kit's ability: nothing may stay active
##        foreign  another player's pieces rising under / into / onto you (no help from your kit)
##        discs    flat rinks and puddles appearing through the body, and a rink cast on an earth ramp
##        kits     earth, ice and water building under yourself at every site
##        fuzz     random inputs for 20 s per kit per site
##   --builds-site=<name>  --builds-quick  --builds-fuzz-els=earth,ice  --drops-fine
##   --fire-exploits-only  --ice-turns-only  --water-zip-only   just those new cases
##
## Every line of output starts with "PT |" so it is easy to grep.

const DT := 1.0 / 60.0
const LANE := Vector3(110, 0.95, 120)  # long empty flat runway, heading -Z (yaw 0)
const LANE_LONG := Vector3(110, 0.95, 146)  # same lane from the very edge: 295 m of floor ahead
const ACTIONS := ["move_forward", "move_back", "move_left", "move_right", "jump", "slide",
	"ability_1", "ability_2", "ability_3", "ability_4"]

var main
var p
var tag := ""
var sc := ""
var pulses := {}
var all_flags: Array = []

# per-scenario trackers
var tr_max_speed := 0.0
var tr_min_y := 99.0
var tr_stuck := 0
var tr_max_stuck := 0
var tr_embed := 0
var tr_max_embed := 0
var tr_off_map := false
var tr_under := 0        # ticks spent below the terrain or inside solid rock
var tr_shove := 0.0      # biggest one-tick position jump that velocity does not explain (m)
var tr_prev := Vector3.ZERO
var tr_prev_ok := false
var tr_prev_speed := 0.0
var tr_place := 0.0      # biggest move the player's own built-ground safety code made in one tick (m)
var tr_rescues := 0
var debug := OS.has_environment("PT_DEBUG")


func _ready() -> void:
	main = get_parent()
	p = main.player
	var k := 8
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--pt-speed="):
			k = maxi(1, int(a.substr(11)))
	# More ticks per real second, same 1/60 s step: ticks * scale keeps delta constant.
	Engine.physics_ticks_per_second = 60 * k
	Engine.time_scale = float(k)
	Engine.max_physics_steps_per_frame = 32
	_run.call_deferred()


func _run() -> void:
	var only: Array = []
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = Array(a.substr(7).split(","))
	await tick(30)
	print("PT | meta | physics delta=", get_physics_process_delta_time(), " tps=", Engine.physics_ticks_per_second)
	_dump_versions()
	for g in ["base", "earth", "ice", "air", "fire", "water", "cross", "traverse", "builds"]:
		if only.is_empty() or g in only:
			tag = g
			await call("_t_" + g)
	print("PT | FLAGS | count=", all_flags.size())
	for f in all_flags:
		print("PT | FLAG | ", f)
	print("PLAYTEST DONE")
	get_tree().quit()


func _dump_versions() -> void:
	for n in ["player"] + Array(p.ORDER):
		var path := "res://scripts/player.gd" if n == "player" else "res://scripts/elements/%s.gd" % n
		var txt := FileAccess.get_file_as_string(path)
		var obj = p if n == "player" else p.ELEMENT_SCRIPTS[n].new()
		var vals := []
		for pr in obj.get_script().get_script_property_list():
			if pr.type == TYPE_FLOAT or pr.type == TYPE_INT:
				if pr.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
					vals.append("%s=%s" % [pr.name, str(obj.get(pr.name))])
		print("PT | version | ", n, " md5=", txt.md5_text().substr(0, 8), " bytes=", txt.length(),
			" mtime=", Time.get_datetime_string_from_unix_time(FileAccess.get_modified_time(path)),
			" | ", " ".join(vals))


# ---------------------------------------------------------------- plumbing

func tick(n := 1) -> void:
	for i in n:
		for a in pulses.keys():
			pulses[a] -= 1
			if pulses[a] <= 0:
				Input.action_release(a)
				pulses.erase(a)
		_sync_camera()
		await get_tree().physics_frame
		_sample()


## The game updates the camera rig once per rendered frame. Headless at 8x there can be
## several physics ticks per frame, so do the same update here every tick; otherwise
## aim rays lag behind the look angles the script just set.
func _sync_camera() -> void:
	p.pivot.global_position = p.global_position + Vector3(0, 0.7, 0)
	p.pivot.rotation = Vector3(p.pitch, p.yaw, 0)


func _sample() -> void:
	var v: Vector3 = p.velocity
	tr_max_speed = maxf(tr_max_speed, v.length())
	var gp: Vector3 = p.global_position
	if absf(gp.x) < 149.0 and absf(gp.z) < 149.0:
		tr_min_y = minf(tr_min_y, gp.y)
	else:
		tr_off_map = true
	if Input.is_action_pressed("move_forward") and p.get_real_velocity().length() < 0.5:
		tr_stuck += 1
		tr_max_stuck = maxi(tr_max_stuck, tr_stuck)
	else:
		tr_stuck = 0
	if under_map():
		tr_under += 1
	var sp_now: float = v.length()
	if tr_prev_ok:
		var allowed := maxf(sp_now, tr_prev_speed) * DT * 1.5 + 0.6
		var moved := gp.distance_to(tr_prev)
		var resc: int = int(p.get("rescues")) if p.get("rescues") != null else 0
		if resc != tr_rescues:
			# the body's own safety code moved it (carried up / stepped out of a built piece)
			tr_place = maxf(tr_place, moved - maxf(sp_now, tr_prev_speed) * DT)
			if moved > 2.0:
				dbg("placed %.1f m: %s -> %s" % [moved, _fmt(tr_prev), _fmt(gp)])
		elif moved > allowed:
			tr_shove = maxf(tr_shove, moved)
			dbg("moved %.1f m in a tick: %s -> %s (rescues %d)" % [moved, _fmt(tr_prev), _fmt(gp), resc])
		tr_rescues = resc
	if debug and tag == "traverse" and sc == "base_run" and Engine.get_physics_frames() % 20 == 0:
		dbg("pos=%s v=%s real=%s floor=%s surf=%s rescues=%s nofr=%.2f structs=%d" % [_fmt(gp), _fmt(v), _fmt(p.get_real_velocity()), p.is_on_floor(), p.surface, str(p.get("rescues")), p.no_friction, p.structures_root.get_child_count()])
	tr_prev = gp
	tr_prev_ok = true
	tr_prev_speed = sp_now
	if _embedded():
		tr_embed += 1
		tr_max_embed = maxi(tr_max_embed, tr_embed)
	else:
		tr_embed = 0


## True when the player's centre is well inside a built box (tunnelled / trapped).
func _embedded() -> bool:
	for s in p.structures_root.get_children():
		if not (s is StaticBody3D) or s.get("dying"):
			continue
		var cs = s.get_child(0)
		if not (cs is CollisionShape3D) or not (cs.shape is BoxShape3D):
			continue
		var l: Vector3 = s.global_transform.affine_inverse() * p.global_position
		var h: Vector3 = cs.shape.size * 0.5 - Vector3.ONE * 0.25
		if absf(l.x) < h.x and absf(l.y) < h.y and absf(l.z) < h.z:
			return true
	return false


func begin(n: String) -> void:
	sc = n
	tr_max_speed = 0.0
	tr_min_y = 99.0
	tr_stuck = 0
	tr_max_stuck = 0
	tr_embed = 0
	tr_max_embed = 0
	tr_off_map = false
	tr_under = 0
	tr_shove = 0.0
	tr_place = 0.0
	tr_prev_ok = false


## Height of the terrain under a point: the map's height field, or the grey-box floor.
func ground_y(x: float, z: float) -> float:
	if main.world != null and main.world.has_method("height_at"):
		return main.world.height_at(x, z)
	return 0.0


## True when the body is below the terrain surface or inside solid rock: the first surface
## straight above it is one seen from behind.
func under_map() -> bool:
	var gp: Vector3 = p.global_position
	if main.world == null:
		return absf(gp.x) < 149.0 and absf(gp.z) < 149.0 and p.feet().y < -0.5
	return _under_at(gp)


func _under_at(gp: Vector3) -> bool:
	var space: PhysicsDirectSpaceState3D = p.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(gp, gp + Vector3.UP * 300.0, 1)
	q.exclude = [p.get_rid()]
	var back := space.intersect_ray(q)
	if not back.is_empty() and not back.collider.is_in_group("structure"):
		q.hit_back_faces = false
		var front := space.intersect_ray(q)
		if front.is_empty() or front.position.y > back.position.y + 0.05:
			# a rock shelf seen from underneath looks the same; under a shelf there is ground
			# facing up below us, under the terrain there is not
			var dq := PhysicsRayQueryParameters3D.create(gp, gp + Vector3.DOWN * 400.0, 1)
			dq.exclude = [p.get_rid()]
			var lo := space.intersect_ray(dq)
			while not lo.is_empty() and lo.collider.is_in_group("structure"):
				dq.exclude = dq.exclude + [lo.rid]
				lo = space.intersect_ray(dq)
			if lo.is_empty():
				return true
			dq.hit_back_faces = false
			var lof := space.intersect_ray(dq)
			if lof.is_empty() or lof.position.y < lo.position.y - 0.05:
				return true
	return _in_rock_at(gp)


## Inside solid rock: the first surface in at least three of four horizontal directions is seen from behind.
func _in_rock_at(gp: Vector3) -> bool:
	var space: PhysicsDirectSpaceState3D = p.get_world_3d().direct_space_state
	var behind := 0
	for dir in [Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK]:
		var q := PhysicsRayQueryParameters3D.create(gp, gp + dir * 400.0, 1)
		q.exclude = [p.get_rid()]
		var back := space.intersect_ray(q)
		if back.is_empty() or back.collider.is_in_group("structure"):
			continue
		q.hit_back_faces = false
		var front := space.intersect_ray(q)
		if front.is_empty() or front.position.distance_to(gp) > back.position.distance_to(gp) + 0.05:
			behind += 1   # the nearest surface this way is seen from behind
	# Three of four is enough: rocks overlap, so from inside one you can see the face of another.
	return behind >= 3


func dbg(msg: String) -> void:
	if debug:
		print("   dbg ", sc, ": ", msg)


func _fmt(v) -> String:
	if v is float:
		return "%.2f" % v
	if v is Vector3:
		return "(%.1f,%.1f,%.1f)" % [v.x, v.y, v.z]
	if v is Array:
		var parts := []
		for x in v:
			parts.append(_fmt(x))
		return "[" + ",".join(parts) + "]"
	return str(v)


func out(d: Dictionary) -> void:
	var parts := []
	for k in d:
		parts.append("%s=%s" % [k, _fmt(d[k])])
	var fl := []
	if tr_max_speed > 60.0:
		fl.append("FLING(%.0f m/s)" % tr_max_speed)
	if tr_min_y < 0.4:
		fl.append("BELOW_FLOOR(y=%.2f)" % tr_min_y)
	if tr_max_stuck > 30:
		fl.append("STUCK(%.1fs)" % (tr_max_stuck * DT))
	if tr_max_embed > 40:
		fl.append("EMBEDDED(%.1fs)" % (tr_max_embed * DT))
	if tr_under > 2:
		fl.append("UNDER_MAP(%d ticks)" % tr_under)
	if tr_shove > 0.0:
		fl.append("SHOVED(%.1f m in a tick)" % tr_shove)
	if tr_place > 3.0:
		fl.append("BIG_PLACE(%.1f m in a tick)" % tr_place)
	var line := "%s | %s | %s | peak=%.1f" % [tag, sc, " ".join(parts), tr_max_speed]
	if tr_off_map:
		line += " | (left the 300 m floor: numbers after that point are void)"
	if not fl.is_empty():
		line += " | !! " + " ".join(fl)
		all_flags.append("%s/%s: %s" % [tag, sc, " ".join(fl)])
	print("PT | ", line)


func press(a: String) -> void:
	Input.action_press(a)


func release(a: String) -> void:
	Input.action_release(a)


func release_all() -> void:
	pulses.clear()
	for a in ACTIONS:
		if InputMap.has_action(a):
			Input.action_release(a)


## The ice rink sheet moved from RMB to its own key when the ice wall was added.
func sheet_action() -> String:
	return "ability_4" if InputMap.has_action("ability_4") else "ability_2"


## Non-blocking tap: pressed now, released after n ticks.
func pulse(a: String, n := 3) -> void:
	Input.action_press(a)
	pulses[a] = n


func tap(a: String, n := 3) -> void:
	Input.action_press(a)
	await tick(n)
	Input.action_release(a)


func teleport(pos: Vector3, yaw := 0.0) -> void:
	p.global_position = pos
	p.velocity = Vector3.ZERO
	p.yaw = yaw
	p.reset_physics_interpolation()
	tr_prev_ok = false


func reset(el: String, pos := Vector3(0, 0.95, 0), yaw := 0.0, infinite := false, settle := 20) -> void:
	release_all()
	for c in p.structures_root.get_children():
		c.queue_free()
	await tick(2)
	# A time trial that a test started by running through the first gate restarts the run (and
	# puts the body back on the start line) when the element changes. Not during a test.
	var tt = main.get("mode")
	if tt != null and tt.get("state") != null and int(tt.state) != 0:
		tt.state = 0   # IDLE
	p.set_element(el)
	p.infinite_energy = infinite
	p.energy = p.max_energy
	p.regen_wait = 0.0
	p.no_friction = 0.0
	p.slide_cd = 0.0
	p.sliding = false
	p.jump_buffer = 0.0
	teleport(pos, yaw)
	p.pitch = -0.25
	for i in settle:
		await tick()
		if debug and p.global_position.distance_to(pos) > 30.0:
			print("   dbg RESET undone at settle tick ", i, ": wanted ", pos, " now ", p.global_position, " yaw ", p.yaw, " rescues ", p.get("rescues"), " el ", el)
			break
	p.energy = p.max_energy


## Point the crosshair at a world position (accounts for the over-shoulder camera).
func look_at_point(target: Vector3) -> void:
	for i in 5:
		var origin: Vector3 = p.global_position + Vector3(0, 0.7, 0) \
			+ Basis(Vector3.UP, p.yaw) * Basis(Vector3.RIGHT, p.pitch) * Vector3(0.7, 0.3, 0)
		var d: Vector3 = (target - origin).normalized()
		p.yaw = atan2(-d.x, -d.z)
		p.pitch = clampf(asin(d.y), -1.45, 1.3)


func hspeed() -> float:
	return p.hv().length()


func hdist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func count_group(g: String) -> int:
	var n := 0
	for s in get_tree().get_nodes_in_group(g):
		if is_instance_valid(s) and not s.is_queued_for_deletion() and not s.get("dying"):
			n += 1
	return n


## Follow the body from now until it lands (or max_s). Absolute feet height for apex.
func track_air(max_s := 12.0) -> Dictionary:
	var start: Vector3 = p.global_position
	var apex: float = p.feet().y
	var n := 0
	var left := false
	var air := 0
	while n < int(max_s * 60):
		await tick()
		n += 1
		apex = maxf(apex, p.feet().y)
		if not p.is_on_floor():
			left = true
			air += 1
		elif left:
			break
		elif n > 30:
			break
	return {"apex": apex, "air": air * DT, "dist": hdist(p.global_position, start),
		"end_y": p.feet().y, "end_hs": hspeed()}


# ================================================================ BASE

func _t_base() -> void:
	# "air" kit has no passive changes to run speed, so it stands in for the bare body.
	await reset("air", LANE)
	begin("run")
	press("move_forward")
	var t95 := -1.0
	var top := 0.0
	for i in 120:
		await tick()
		top = maxf(top, hspeed())
		if t95 < 0.0 and hspeed() >= 0.95 * p.run_speed:
			t95 = (i + 1) * DT
	var a: Vector3 = p.global_position
	release("move_forward")
	var n := 0
	while hspeed() > 0.3 and n < 180:
		await tick()
		n += 1
	out({"top": top, "t_to_95pct": t95, "stop_time": n * DT, "stop_dist": hdist(a, p.global_position)})

	await reset("air", LANE)
	begin("jump_standing")
	pulse("jump")
	var r := await track_air()
	out({"apex": r.apex, "air": r.air, "expect_apex": p.jump_speed * p.jump_speed / (2.0 * p.gravity)})

	await reset("air", LANE)
	begin("jump_running")
	press("move_forward")
	await tick(60)
	pulse("jump")
	r = await track_air()
	out({"apex": r.apex, "air": r.air, "dist": r.dist})

	await reset("air", LANE)
	begin("slide_flat")
	press("move_forward")
	await tick(60)
	a = p.global_position
	press("slide")
	var peak := 0.0
	var s1 := 0.0
	var s2 := 0.0
	n = 0
	while n < 900:
		await tick()
		n += 1
		peak = maxf(peak, hspeed())
		if n == 60:
			s1 = hspeed()
		if n == 120:
			s2 = hspeed()
		if not p.sliding:
			break
	out({"entry": p.run_speed, "peak": peak, "at_1s": s1, "at_2s": s2, "slide_time": n * DT,
		"slide_dist": hdist(a, p.global_position)})

	await reset("air", LANE)
	begin("slide_flat_release_W")
	press("move_forward")
	await tick(60)
	a = p.global_position
	release("move_forward")
	press("slide")
	peak = 0.0
	n = 0
	while n < 900:
		await tick()
		n += 1
		peak = maxf(peak, hspeed())
		if n == 60:
			s1 = hspeed()
		if not p.sliding:
			break
	out({"peak": peak, "at_1s": s1, "slide_time": n * DT, "slide_dist": hdist(a, p.global_position)})

	for sloppy in [0, 6]:
		await reset("air", LANE)
		begin("slide_hop_%dtick_ground" % (sloppy + 1))
		press("move_forward")
		await tick(60)
		press("slide")
		a = p.global_position
		var ground := 0
		var sp3 := 0.0
		var hop_peak := 0.0
		for i in 480:
			if p.is_on_floor():
				ground += 1
				if ground > sloppy:
					pulse("jump", 2)
			else:
				ground = 0
			await tick()
			hop_peak = maxf(hop_peak, hspeed())
			if i == 180:
				sp3 = hspeed()
		out({"speed_3s": sp3, "speed_8s": hspeed(), "peak": hop_peak,
			"avg_8s": hdist(a, p.global_position) / 8.0})

	# The long downhill: start at the top, slide down.
	await reset("air", Vector3(55, 12.5, 78), 0.0)
	begin("slide_downhill")
	press("move_forward")
	await tick(30)
	press("slide")
	var exit_speed := 0.0
	var dpeak := 0.0
	n = 0
	var dfloor := 0
	var dslide := 0
	while n < 600 and p.global_position.z > 37.0:
		await tick()
		n += 1
		dpeak = maxf(dpeak, hspeed())
		if p.is_on_floor():
			dfloor += 1
		if p.sliding:
			dslide += 1
		if n % 20 == 0 and OS.has_environment("PT_DEBUG"):
			print("   dbg z=%.1f y=%.2f hs=%.2f floor=%s sliding=%s n=%s surf=%s" % [p.global_position.z, p.global_position.y, hspeed(), p.is_on_floor(), p.sliding, p.get_floor_normal(), p.surface])
	exit_speed = hspeed()
	await tick(120)
	out({"time_down": n * DT, "exit_speed": exit_speed, "peak": dpeak, "2s_after": hspeed(),
		"on_floor_pct": 100.0 * dfloor / maxi(n, 1), "sliding_pct": 100.0 * dslide / maxi(n, 1)})


# ================================================================ EARTH

func _newest_structure():
	var c = p.structures_root.get_child_count()
	if c == 0:
		return null
	return p.structures_root.get_child(c - 1)


func _earth_pillar_case(label: String, pitch: float, moving: int, jump_mode: int) -> void:
	await reset("earth", LANE)
	begin(label)
	if moving > 0:
		press("move_forward")
		await tick(45)
	p.pitch = pitch
	await tick(3)
	if jump_mode == 2:
		press("jump")
		await tick(6)
	elif jump_mode == 3:
		press("jump")
		await tick(70)
	elif jump_mode == 1:
		press("jump")
	var e0: float = p.energy
	var start: Vector3 = p.global_position
	pulse("ability_1", 3)
	if moving == 1:
		release("move_forward")
	await tick(2)
	var vy0: float = p.velocity.y
	var cost: float = e0 - p.energy
	var s = _newest_structure()
	var r := await track_air()
	release("jump")
	await tick(40)
	var top := -1.0
	var lat := -1.0
	if s != null and is_instance_valid(s):
		top = s.global_position.y + 3.0
		lat = hdist(s.global_position, p.global_position)
	var on_top: bool = p.is_on_floor() and absf(p.feet().y - top) < 0.3
	out({"launch_vy": vy0, "apex": r.apex, "air": r.air, "pillar_top": top, "feet_end": p.feet().y,
		"on_top": on_top, "off_centre": lat, "drift": hdist(start, p.global_position), "cost": cost})


func _earth_wall_case(label: String, jump_first: bool, hold_space: bool) -> void:
	# Tower at (30,-30), south face at z=-27. Stand beside it and aim at the wall by our feet.
	await reset("earth", Vector3(30, 0.95, -25.4), 0.0)
	begin(label)
	look_at_point(Vector3(30.0, 0.8, -27.0))
	await tick(3)
	if hold_space:
		press("jump")
		await tick(70)
	if jump_first:
		pulse("jump", 3)
		await tick(6)
		look_at_point(Vector3(30.0, 1.6, -27.0))
		await tick(2)
		look_at_point(Vector3(30.0, 1.6, -27.0))
	var start: Vector3 = p.global_position
	pulse("ability_1", 3)
	await tick(2)
	var v0: float = hspeed()
	var s1 := 0.0
	for i in 150:
		await tick()
		if i == 29:
			s1 = hspeed()
	release("jump")
	var pos25: Vector3 = p.global_position
	var emb := tr_max_embed
	# Can we walk away afterwards?
	p.yaw = PI  # face +Z, away from the tower
	press("move_forward")
	var b: Vector3 = p.global_position
	await tick(60)
	out({"launch_speed": v0, "speed_0.5s": s1, "dist_2.5s": hdist(start, p.global_position),
		"pos_2.5s": pos25, "ticks_inside_pillar": emb, "walk_1s_after": hdist(b, p.global_position)})


func _earth_ramp_case(label: String, approach: String, jump_at_lip: bool) -> void:
	await reset("earth", LANE)
	begin(label)
	press("move_forward")
	await tick(60)
	if approach == "slide":
		press("slide")
		await tick(6)
	elif approach == "slam":
		pulse("jump", 3)
		await tick(20)
		pulse("ability_3", 3)
		var g := 0
		while not p.is_on_floor() and g < 120:
			await tick()
			g += 1
		await tick(2)
	var entry := hspeed()
	p.pitch = -0.25
	var start: Vector3 = p.global_position
	pulse("ability_2", 3)
	# run until we are on the ramp
	var n := 0
	while n < 240 and not (p.is_on_floor() and p.surface == "earth"):
		await tick()
		n += 1
	var t_reach := n * DT
	var on_ramp_min := 99.0
	var on_ramp_max := 0.0
	var lip_v := Vector3.ZERO
	var ramp_climb_vy := 0.0
	n = 0
	var jumped := false
	while n < 240:
		var before: Vector3 = p.velocity
		var s = _newest_structure()
		if jump_at_lip and not jumped and s != null:
			# press jump in the last metre and a half of the ramp
			var l: Vector3 = s.global_transform.affine_inverse() * p.global_position
			if l.z < -3.6:
				pulse("jump", 3)
				jumped = true
		await tick()
		n += 1
		dbg("y=%.2f floor=%s vel=%s real=%s n=%s" % [p.feet().y, p.is_on_floor(), _fmt(p.velocity), _fmt(p.get_real_velocity()), _fmt(p.get_floor_normal())])
		ramp_climb_vy = maxf(ramp_climb_vy, p.get_real_velocity().y)
		if p.is_on_floor():
			on_ramp_min = minf(on_ramp_min, hspeed())
			on_ramp_max = maxf(on_ramp_max, hspeed())
		else:
			lip_v = p.velocity
			break
	var t_on := n * DT
	var lip_pos: Vector3 = p.global_position
	var r := await track_air()
	out({"entry_speed": entry, "t_to_ramp": t_reach, "t_on_ramp": t_on, "ramp_hs_min": on_ramp_min,
		"ramp_hs_max": on_ramp_max, "climb_vy_on_ramp": ramp_climb_vy, "lip_hs": Vector2(lip_v.x, lip_v.z).length(), "lip_vy": lip_v.y,
		"apex": r.apex, "air": r.air, "flight_dist": hdist(lip_pos, p.global_position),
		"total_dist": hdist(start, p.global_position), "land_hs": r.end_hs})


func _t_earth() -> void:
	# --- pillar under the feet, tap (the "small lift")
	await _earth_pillar_case("pillar_feet_lookdown", -1.4, 0, 0)
	await _earth_pillar_case("pillar_feet_pitch-1.0", -1.0, 0, 0)
	await _earth_pillar_case("pillar_feet_pitch-0.9", -0.9, 0, 0)
	await _earth_pillar_case("pillar_feet_pitch-0.8", -0.8, 0, 0)
	await _earth_pillar_case("pillar_feet_pitch-0.7", -0.7, 0, 0)
	await _earth_pillar_case("pillar_feet_pitch-0.5", -0.5, 0, 0)
	await _earth_pillar_case("pillar_running_releaseW", -1.2, 1, 0)
	await _earth_pillar_case("pillar_running_keepW", -1.2, 2, 0)
	# --- with Space
	await _earth_pillar_case("pillar_space_same_tick", -1.4, 0, 1)
	await _earth_pillar_case("pillar_space_0.1s_before", -1.4, 0, 2)
	await _earth_pillar_case("pillar_space_held_long", -1.4, 0, 3)
	await _earth_pillar_case("pillar_space_held_running", -1.2, 2, 3)

	# --- stacking pillars to climb, finite energy
	await reset("earth", LANE)
	begin("pillar_climb_12s_finite")
	p.pitch = -1.4
	var built := 0
	var h4 := 0.0
	for i in 720:
		if p.is_on_floor() and p.energy >= 30.0 and not pulses.has("ability_1") and i % 10 == 0:
			pulse("ability_1", 3)
			built += 1
		await tick()
		if i == 240:
			h4 = p.feet().y
	out({"pillars": built, "height_4s": h4, "height_12s": p.feet().y, "on_floor": p.is_on_floor()})

	# --- wall pillar
	await _earth_wall_case("wall_pillar_grounded", false, false)
	await _earth_wall_case("wall_pillar_after_jump", true, false)
	await _earth_wall_case("wall_pillar_space_held", false, true)

	# --- ramp
	await _earth_ramp_case("ramp_run", "run", false)
	await _earth_ramp_case("ramp_run_jump_at_lip", "run", true)
	await _earth_ramp_case("ramp_slide", "slide", false)
	await _earth_ramp_case("ramp_slam_dash", "slam", false)

	# --- where the ramp lands for different look pitches (control)
	for pit in [0.3, -0.1, -0.25, -0.6, -1.2]:
		await reset("earth", LANE)
		begin("ramp_placement_pitch%.2f" % pit)
		p.pitch = pit
		await tick(3)
		var y0: float = p.feet().y
		pulse("ability_2", 3)
		await tick(40)
		var s = _newest_structure()
		var base_dist := -1.0
		if s != null:
			var base: Vector3 = s.global_transform * Vector3(0, 0, 5.0)
			base_dist = hdist(base, p.global_position)
		out({"ramp_base_ahead": base_dist, "feet_dy": p.feet().y - y0, "surface": p.surface,
			"on_floor": p.is_on_floor(), "built": s != null})

	# --- slam
	for mode in ["dash_noW", "dash_W", "bounce"]:
		await reset("earth", LANE)
		begin("slam_" + mode)
		if mode == "dash_W":
			press("move_forward")
			await tick(40)
		pulse("jump", 3)
		await tick(20)
		var h0: float = p.feet().y
		pulse("ability_3", 3)
		if mode == "bounce":
			press("jump")
		var g := 0
		while not p.is_on_floor() and g < 120:
			await tick()
			g += 1
		var a: Vector3 = p.global_position
		var v0 := hspeed()
		if mode == "bounce":
			var r := await track_air()
			out({"from_h": h0, "fall_time": g * DT, "bounce_apex": r.apex, "air": r.air, "dist": r.dist})
		else:
			var s06 := 0.0
			var s10 := 0.0
			for i in 120:
				await tick()
				if i == 35:
					s06 = hspeed()
				if i == 59:
					s10 = hspeed()
			out({"from_h": h0, "fall_time": g * DT, "dash_speed": v0, "at_0.6s": s06, "at_1s": s10,
				"dist_2s": hdist(a, p.global_position)})

	# --- running on built earth: stand at the foot of a ramp and run up it
	await reset("earth", LANE)
	begin("built_earth_run_speed")
	p.pitch = -1.0
	pulse("ability_2", 3)
	await tick(30)
	press("move_forward")
	var top := 0.0
	var real_top := 0.0
	for i in 90:
		await tick()
		if p.is_on_floor() and p.surface == "earth":
			top = maxf(top, hspeed())
			real_top = maxf(real_top, p.get_real_velocity().length())
	out({"velocity_hs_on_earth": top, "real_speed_on_earth": real_top, "ground_run": p.run_speed})


# ================================================================ ICE

func _ice_run(label: String, pitch: float, w: bool, infinite: bool, max_s: float) -> void:
	await reset("ice", LANE, 0.0, infinite)
	begin(label)
	p.pitch = pitch
	await tick(2)
	var start: Vector3 = p.global_position
	press("ability_1")
	if w:
		press("move_forward")
	var t19 := -1.0
	var top := 0.0
	var on_ice := 0
	var airborne := 0
	var n := 0
	var y1 := 0.0
	var min_after2 := 99.0
	while n < int(max_s * 60):
		await tick()
		n += 1
		top = maxf(top, hspeed())
		if t19 < 0.0 and hspeed() >= 19.0:
			t19 = n * DT
		if p.is_on_floor() and p.surface == "ice":
			on_ice += 1
		if not p.is_on_floor():
			airborne += 1
		if n == 60:
			y1 = p.feet().y
		if n > 120:
			min_after2 = minf(min_after2, hspeed())
		if n > 3 and not p.el.trailing:
			break
	var t_end := n * DT
	var d := hdist(start, p.global_position)
	var h: float = p.feet().y
	var hs_end := hspeed()
	var climb_rate := 0.0
	if n > 60:
		climb_rate = (h - y1) / ((n - 60) * DT)
	# keep holding for a moment after the bar runs dry, like a player would
	var s05 := 0.0
	for i in 90:
		await tick()
		if i == 29:
			s05 = hspeed()
	out({"t_to_19": t19, "top_hs": top, "held_s": t_end, "dist": d, "height": h, "climb_mps": climb_rate,
		"on_ice_pct": 100.0 * on_ice / n, "air_pct": 100.0 * airborne / n, "min_hs_after_2s": min_after2,
		"hs_at_end": hs_end, "hs_0.5s_later": s05, "hs_1.5s_later": hspeed(), "energy": p.energy})


func _ice_turn(label: String, deg_per_s: float, w: bool, dash := false) -> void:
	await reset("ice", LANE, 0.0, true)
	begin(label)
	press("ability_1")
	if w:
		press("move_forward")
	await tick(150)
	if dash:
		# skate dash just before the turn: enter it at about 30 m/s
		pulse("ability_3", 2)
		await tick(6)
	var entry := hspeed()
	var steps := int(90.0 / deg_per_s * 60.0)
	var on_ice := 0
	var total := 0
	var min_hs := 99.0
	var a: Vector3 = p.global_position
	for i in steps:
		p.yaw += deg_to_rad(deg_per_s) * DT
		await tick()
		if i % 6 == 0:
			dbg("pos=%s hv=%s floor=%s surf=%s trailing=%s head=%s yaw=%.2f" % [_fmt(p.global_position), _fmt(p.hv()), p.is_on_floor(), p.surface, p.el.trailing, _fmt(p.el.head), p.yaw])
		total += 1
		if p.is_on_floor() and p.surface == "ice":
			on_ice += 1
		min_hs = minf(min_hs, hspeed())
	for i in 90:
		await tick()
		total += 1
		if p.is_on_floor() and p.surface == "ice":
			on_ice += 1
		min_hs = minf(min_hs, hspeed())
	# how well does the velocity follow the new heading 1.5 s after the turn finished?
	var f: Vector3 = p.flat_forward()
	var hv: Vector3 = p.hv()
	var err := 0.0
	if hv.length() > 0.5:
		err = rad_to_deg(hv.angle_to(f))
	out({"entry_hs": entry, "on_ice_pct": 100.0 * on_ice / total, "min_hs": min_hs, "end_hs": hspeed(),
		"heading_err_deg": err, "feet_y": p.feet().y, "displacement": hdist(a, p.global_position)})


## Steering a climbing road by looking: weave left and right while the climb steepens and eases.
## The joints of a banked, twisting road are small lips; none may stop the skater (dead_stops).
func _ice_weave(label: String, dps: float, period_s: float) -> void:
	await reset("ice", LANE, 0.0, true)
	begin(label)
	press("ability_1")
	press("move_forward")
	await tick(90)
	var y0: float = p.feet().y
	var on_ice := 0
	var stops := 0
	var min_hs := 99.0
	var prev := hspeed()
	var total := 480
	for i in total:
		var ph := TAU * i * DT / period_s
		p.yaw += deg_to_rad(dps) * cos(ph) * DT
		p.pitch = 0.05 + 0.25 * sin(ph * 1.7)      # the kit adds 0.2: between level and the steepest climb
		await tick()
		var hs := hspeed()
		if prev - hs > 7.0:
			stops += 1
		prev = hs
		min_hs = minf(min_hs, hs)
		if p.is_on_floor() and p.surface == "ice":
			on_ice += 1
	out({"dead_stops": stops, "min_hs": min_hs, "end_hs": hspeed(), "on_ice_pct": 100.0 * on_ice / total,
		"height_gained": p.feet().y - y0})


func _t_ice() -> void:
	if "--ice-turns-only" in OS.get_cmdline_user_args():
		for w in [[40.0, 3.0], [60.0, 2.0], [60.0, 3.0], [90.0, 2.0]]:
			await _ice_weave("climb_weave_%ddps_%ds" % [int(w[0]), int(w[1])], w[0], w[1])
		for rate in [45.0, 90.0, 180.0]:
			await _ice_turn("turn_90deg_at_%ddps_W" % int(rate), rate, true)
			await _ice_turn("turn_90deg_at_%ddps_noW" % int(rate), rate, false)
			await _ice_turn("turn_90deg_at_%ddps_W_dash30" % int(rate), rate, true, true)
		return
	await _ice_run("path_flat_noW_infinite", -0.25, false, true, 6.0)
	await _ice_run("path_flat_W_infinite", -0.25, true, true, 6.0)
	await _ice_run("path_flat_W_one_bar", -0.25, true, false, 30.0)
	await _ice_run("path_climb_gentle_W_one_bar", 0.1, true, false, 30.0)
	await _ice_run("path_climb_max_W_one_bar", 0.5, true, false, 30.0)
	await _ice_run("path_climb_max_noW_one_bar", 0.5, false, false, 30.0)
	await _ice_run("path_climb_max_W_infinite_10s", 0.5, true, true, 10.0)

	# climb then dive
	await reset("ice", LANE, 0.0, true)
	begin("path_climb_then_dive")
	p.pitch = 0.5
	press("ability_1")
	press("move_forward")
	await tick(240)
	var h_top: float = p.feet().y
	p.pitch = -0.9
	var top := 0.0
	var on_ice := 0
	var air := 0
	var n := 0
	while n < 600 and p.feet().y > 0.5:
		await tick()
		n += 1
		if debug and n < 45:
			var cols := []
			for ci in p.get_slide_collision_count():
				var c = p.get_slide_collision(ci)
				var o = c.get_collider()
				cols.append("n=%s at=%s body_pos=%s body_fwd=%s" % [_fmt(c.get_normal()), _fmt(c.get_position()), _fmt(o.global_position), _fmt(-o.global_transform.basis.z)])
			dbg("t=%d pos=%s vel=%s floor=%s wall=%s head=%s dir=%s | %s" % [n, _fmt(p.global_position), _fmt(p.velocity), p.is_on_floor(), p.is_on_wall(), _fmt(p.el.head), _fmt(p.el.dir), " ; ".join(cols)])
		top = maxf(top, hspeed())
		if p.is_on_floor() and p.surface == "ice":
			on_ice += 1
		if not p.is_on_floor():
			air += 1
	var hs_ground := hspeed()
	await tick(60)
	out({"height_reached": h_top, "dive_time": n * DT, "dive_top_hs": top, "on_ice_pct": 100.0 * on_ice / maxi(n, 1),
		"air_pct": 100.0 * air / maxi(n, 1), "hs_at_ground": hs_ground, "hs_1s_later": hspeed()})

	# a player climbs, then eases the mouse to level off / dive / climb harder (0.3 s mouse move)
	for case in [["climb_then_level_off", 0.5, -0.25], ["climb_then_dive_eased", 0.5, -0.9],
			["gentle_climb_then_level", 0.1, -0.25], ["level_then_climb", -0.25, 0.5],
			["dive_then_level", -0.9, -0.25]]:
		await reset("ice", LANE, 0.0, true)
		begin("path_" + case[0])
		if case[0] == "dive_then_level":
			teleport(LANE + Vector3(0, 40, 0))
		p.pitch = case[1]
		press("ability_1")
		press("move_forward")
		await tick(150)
		var y_a: float = p.feet().y
		var stuck_t := 0
		var first_stuck := -1.0
		var min_hs := 99.0
		var airt := 0
		for i in 240:
			if i < 18:
				p.pitch = lerpf(case[1], case[2], (i + 1) / 18.0)
			await tick()
			min_hs = minf(min_hs, hspeed())
			if not p.is_on_floor():
				airt += 1
			if p.get_real_velocity().length() < 0.5:
				stuck_t += 1
				if first_stuck < 0.0:
					first_stuck = i * DT
		out({"feet_before": y_a, "feet_4s_later": p.feet().y, "min_hs": min_hs, "stuck_s": stuck_t * DT,
			"stuck_began_at": first_stuck, "air_pct": 100.0 * airt / 240.0, "end_hs": hspeed()})

	# start in mid-air after a jump
	await reset("ice", LANE, 0.0, true)
	begin("path_started_mid_jump")
	press("move_forward")
	await tick(40)
	pulse("jump", 3)
	await tick(14)
	var hj: float = p.feet().y
	press("ability_1")
	on_ice = 0
	for i in 120:
		await tick()
		if p.is_on_floor() and p.surface == "ice":
			on_ice += 1
	out({"feet_when_pressed": hj, "feet_2s_later": p.feet().y, "on_ice_pct": 100.0 * on_ice / 120.0, "hs": hspeed()})

	# falling fast (teleported to 45 m): does the path catch you?
	for pit in [-0.25, -0.9]:
		await reset("ice", LANE, 0.0, true)
		begin("path_catch_while_falling_pitch%.2f" % pit)
		teleport(LANE + Vector3(0, 45, 0))
		p.pitch = pit
		await tick(50)
		var vy_press: float = p.velocity.y
		var y_press: float = p.feet().y
		press("ability_1")
		var caught_y := -1.0
		for i in 240:
			await tick()
			if caught_y < 0.0 and p.is_on_floor():
				caught_y = p.feet().y
		out({"vy_when_pressed": vy_press, "feet_when_pressed": y_press, "caught_at_feet_y": caught_y,
			"feet_4s_later": p.feet().y})

	for rate in [45.0, 90.0, 180.0]:
		await _ice_turn("turn_90deg_at_%ddps_W" % int(rate), rate, true)
		await _ice_turn("turn_90deg_at_%ddps_noW" % int(rate), rate, false)
		await _ice_turn("turn_90deg_at_%ddps_W_dash30" % int(rate), rate, true, true)
	if "--ice-turns-only" in OS.get_cmdline_user_args():
		return
	for w in [[40.0, 3.0], [60.0, 2.0], [60.0, 3.0], [90.0, 2.0]]:
		await _ice_weave("climb_weave_%ddps_%ds" % [int(w[0]), int(w[1])], w[0], w[1])

	# rink sheet from a run
	await reset("ice", LANE)
	begin("sheet_from_run")
	press("move_forward")
	await tick(60)
	p.pitch = -0.25
	pulse(sheet_action(), 3)
	var t_ice := 0
	var peak := 0.0
	var exit_hs := 0.0
	var was := false
	n = 0
	while n < 300:
		await tick()
		n += 1
		var on: bool = p.is_on_floor() and p.surface == "ice"
		if on:
			t_ice += 1
			peak = maxf(peak, hspeed())
			was = true
		elif was:
			exit_hs = hspeed()
			break
	await tick(30)
	out({"time_on_sheet": t_ice * DT, "peak_hs": peak, "exit_hs": exit_hs, "hs_0.5s_after": hspeed(), "cost": 35})

	# ice wall as a brake (only if the kit has it)
	if p.ELEMENT_SCRIPTS["ice"].new().has_method("_wall"):
		for mode in ["skating_20", "after_dash", "standing"]:
			await reset("ice", LANE, 0.0, true)
			begin("wall_brake_" + mode)
			if mode != "standing":
				press("ability_1")
				press("move_forward")
				await tick(150)
				if mode == "after_dash":
					pulse("ability_3", 3)
					await tick(10)
			var v_in := hspeed()
			var a0: Vector3 = p.global_position
			release("move_forward")
			release("ability_1")
			pulse("ability_2", 3)
			var t_stop := -1.0
			var bounce := 0.0
			for i in 120:
				await tick()
				if t_stop < 0.0 and hspeed() < 1.0:
					t_stop = i * DT
				if i > 2:
					bounce = maxf(bounce, -p.hv().dot(Vector3(0, 0, -1)))
			out({"speed_in": v_in, "stopped_after": t_stop, "travel": hdist(a0, p.global_position),
				"hs_2s_later": hspeed(), "max_backward_speed": bounce, "feet_y": p.feet().y,
				"past_wall": (a0.z - p.global_position.z) > 4.6})

	# dash
	for where in ["ground", "air"]:
		await reset("ice", LANE)
		begin("dash_" + where)
		press("move_forward")
		await tick(40)
		if where == "air":
			pulse("jump", 3)
			await tick(6)
		var a: Vector3 = p.global_position
		pulse("ability_3", 3)
		await tick(2)
		var v0 := hspeed()
		var s08 := 0.0
		var s12 := 0.0
		for i in 120:
			await tick()
			if i == 47:
				s08 = hspeed()
			if i == 71:
				s12 = hspeed()
		out({"dash_hs": v0, "at_0.8s": s08, "at_1.2s": s12, "dist_2s": hdist(a, p.global_position)})

	for inf in [false, true]:
		for surf in ["ground", "icepath"]:
			await reset("ice", LANE, 0.0, inf)
			begin("dash_spam_%s_%s" % [surf, "infinite" if inf else "one_bar"])
			press("move_forward")
			if surf == "icepath":
				press("ability_1")
			await tick(40)
			var a2: Vector3 = p.global_position
			var dashes := 0
			var pk := 0.0
			for i in 360:
				if i % 31 == 0:
					pulse("ability_3", 3)
				await tick()
				pk = maxf(pk, hspeed())
			out({"peak_hs": pk, "end_hs": hspeed(), "dist_6s": hdist(a2, p.global_position), "energy": p.energy})


# ================================================================ AIR

func _t_air() -> void:
	for mash in [false, true]:
		await reset("air", LANE)
		begin("jump_chain_" + ("mashed" if mash else "at_apex"))
		pulse("jump", 3)
		var apex := 0.0
		var used := 0
		var since := 0
		var air := 0
		for i in 600:
			await tick()
			since += 1
			apex = maxf(apex, p.feet().y)
			if not p.is_on_floor():
				air += 1
			if i > 5 and p.is_on_floor():
				break
			var ready: bool = (since >= 9) if mash else (p.velocity.y <= 0.3)
			if used < 2 and i > 4 and ready and not pulses.has("jump"):
				pulse("jump", 3)
				used += 1
				since = 0
		out({"apex": apex, "air": air * DT, "energy_left": p.energy})

	for where in ["ground_level", "air_level", "ground_up", "ground_45"]:
		await reset("air", LANE)
		begin("dash_" + where)
		p.pitch = 0.0
		if where == "ground_up":
			p.pitch = 1.3
		if where == "ground_45":
			p.pitch = 0.78
		if where == "air_level":
			pulse("jump", 3)
			await tick(22)
		var a: Vector3 = p.global_position
		pulse("ability_1", 3)
		await tick(2)
		var v0: float = p.velocity.length()
		var s05 := 0.0
		var s10 := 0.0
		var d10 := 0.0
		var apex := 0.0
		var landed := -1
		for i in 240:
			await tick()
			apex = maxf(apex, p.feet().y)
			if i == 29:
				s05 = p.velocity.length()
			if i == 59:
				s10 = p.velocity.length()
				d10 = hdist(a, p.global_position)
			if landed < 0 and i > 3 and p.is_on_floor():
				landed = i
		out({"dash_speed": v0, "at_0.5s": s05, "at_1s": s10, "dist_1s": d10, "apex": apex,
			"landed_s": landed * DT, "dist_total": hdist(a, p.global_position)})

	# dash chain, level, from a jump, one bar
	await reset("air", LANE)
	begin("dash_chain_level_one_bar")
	p.pitch = 0.08
	pulse("jump", 3)
	await tick(10)
	var a2: Vector3 = p.global_position
	var pk := 0.0
	var dashes := 0
	var n := 0
	while n < 600:
		if n % 22 == 0 and p.energy >= 25.0:
			pulse("ability_1", 3)
			dashes += 1
		await tick()
		n += 1
		pk = maxf(pk, p.velocity.length())
		if n > 20 and p.is_on_floor():
			break
	out({"dashes": dashes, "peak": pk, "aloft": n * DT, "dist": hdist(a2, p.global_position)})

	# best height on one bar: jump, then dash straight up on cooldown, air jumps at the end
	await reset("air", LANE)
	begin("max_height_one_bar_no_regen_wait")
	p.pitch = 1.3
	pulse("jump", 3)
	await tick(4)
	var apex2 := 0.0
	dashes = 0
	n = 0
	var jumps := 0
	while n < 900:
		if n % 22 == 0 and dashes < 5 and p.energy >= 25.0:
			pulse("ability_1", 3)
			dashes += 1
		elif dashes >= 5 and jumps < 2 and p.velocity.y < 0.3 and p.energy >= 10.0 and not pulses.has("jump"):
			pulse("jump", 3)
			jumps += 1
		await tick()
		n += 1
		apex2 = maxf(apex2, p.feet().y)
		if n > 20 and p.is_on_floor():
			break
	out({"dashes": dashes, "air_jumps": jumps, "apex": apex2, "aloft": n * DT})

	# pulsing dash-up at the pace energy regenerates: can you climb forever?
	await reset("air", LANE)
	begin("dash_up_at_regen_pace_30s")
	p.pitch = 1.3
	pulse("jump", 3)
	await tick(4)
	var h10 := 0.0
	var h20 := 0.0
	var touched := false
	var hmax := 0.0
	for i in 1800:
		if p.energy >= 25.0 and not pulses.has("ability_1") and i % 22 == 0:
			pulse("ability_1", 3)
		await tick()
		hmax = maxf(hmax, p.feet().y)
		if i == 600:
			h10 = p.feet().y
		if i == 1200:
			h20 = p.feet().y
		if i > 30 and p.is_on_floor():
			touched = true
	out({"height_10s": h10, "height_20s": h20, "height_30s": p.feet().y, "max": hmax, "touched_ground": touched})

	# arriving with an empty bar and still holding glide: does it still slow the fall?
	await reset("air", LANE)
	begin("glide_empty_bar_from_60m")
	teleport(LANE + Vector3(0, 60, 0))
	p.energy = 0.0
	p.regen_wait = 0.7
	press("ability_2")
	n = 0
	var gstart: Vector3 = p.global_position
	while n < 3600:
		await tick()
		n += 1
		if p.is_on_floor():
			break
	out({"fall_time": n * DT, "avg_fall_mps": 60.0 / (n * DT), "dist": hdist(gstart, p.global_position),
		"land_vy_note": "freefall from 60 m takes ~2.2 s"})

	# glide from a 30 m drop (teleported), full bar
	await reset("air", LANE_LONG)
	begin("glide_from_30m")
	teleport(LANE_LONG + Vector3(0, 30, 0))
	await tick(2)
	press("ability_2")
	var start: Vector3 = p.global_position
	var bar_out := -1
	var bar_pos := Vector3.ZERO
	n = 0
	while n < 3600:
		await tick()
		n += 1
		if bar_out < 0 and p.energy <= 0.01:
			bar_out = n
			bar_pos = p.global_position
		if p.is_on_floor():
			break
	var ratio: float = hdist(start, p.global_position) / maxf(0.01, start.y - p.global_position.y)
	out({"aloft": n * DT, "dist": hdist(start, p.global_position), "glide_ratio": ratio,
		"sink_mps": (start.y - p.global_position.y) / (n * DT), "fwd_mps": hdist(start, p.global_position) / (n * DT),
		"energy_left": p.energy, "bar_would_last_s": p.max_energy / 8.0})

	# same drop without gliding, for comparison
	await reset("air", LANE)
	begin("freefall_from_60m")
	teleport(LANE + Vector3(0, 60, 0))
	n = 0
	while n < 3600:
		await tick()
		n += 1
		if p.is_on_floor():
			break
	out({"fall_time": n * DT})

	# updraft
	for combo in [false, true]:
		await reset("air", LANE)
		begin("updraft_" + ("plus_jumps_dash" if combo else "just_stand"))
		p.pitch = -1.4
		pulse("ability_3", 3)
		var hm := 0.0
		var t_top := 0.0
		var did := 0
		for i in 600:
			await tick()
			if p.feet().y > hm:
				hm = p.feet().y
				t_top = i * DT
			if combo and i > 30 and p.velocity.y < 1.0 and p.feet().y > 20.0 and did < 3 and not pulses.has("jump") and not pulses.has("ability_1"):
				if did < 2:
					pulse("jump", 3)
				else:
					p.pitch = 1.3
					pulse("ability_1", 3)
				did += 1
		out({"max_height": hm, "t_at_max": t_top, "feet_10s": p.feet().y, "on_floor_10s": p.is_on_floor(), "cost": 35})

	# longest time off the ground from flat ground on one bar: jumps then glide
	await reset("air", LANE_LONG)
	begin("time_aloft_one_bar_jumps_glide")
	press("move_forward")
	await tick(30)
	pulse("jump", 3)
	var a3: Vector3 = p.global_position
	var used := 0
	n = 0
	while n < 3600:
		await tick()
		n += 1
		if used < 2 and n > 5 and p.velocity.y <= 0.3 and not pulses.has("jump"):
			pulse("jump", 3)
			used += 1
		if used >= 2 and p.velocity.y < 0.0:
			press("ability_2")
		if n > 10 and (p.is_on_floor() or tr_off_map):
			break
	out({"aloft": n * DT, "dist": hdist(a3, p.global_position), "energy": p.energy, "still_airborne": not p.is_on_floor()})


# ================================================================ FIRE

func _fire_jet(label: String, pitch: float, w: bool) -> void:
	await reset("fire", LANE_LONG)
	begin(label)
	p.pitch = pitch
	await tick(2)
	var start: Vector3 = p.global_position
	press("ability_1")
	if w:
		press("move_forward")
	var t30 := -1.0
	var top := 0.0
	var n := 0
	while n < 900 and p.energy > 0.01:
		await tick()
		n += 1
		top = maxf(top, p.velocity.length())
		if t30 < 0.0 and p.velocity.length() >= 30.0:
			t30 = n * DT
	var bar_t := n * DT
	var bar_d := hdist(start, p.global_position)
	var bar_h: float = p.feet().y
	var bar_speed: float = p.velocity.length()
	var apex := bar_h
	var s05 := 0.0
	var land := -1
	var regen_started := -1
	var full := -1
	var stop_d := -1.0
	for i in 1200:
		await tick()
		if tr_off_map:
			break
		apex = maxf(apex, p.feet().y)
		if i == 29:
			s05 = p.velocity.length()
		if land < 0 and p.is_on_floor():
			land = i
		if land >= 0 and stop_d < 0.0 and hspeed() <= p.run_speed + 0.5:
			stop_d = hdist(start, p.global_position)
		if full < 0 and p.energy >= p.max_energy - 0.01:
			full = i
			break
	out({"t_to_30": t30, "top": top, "bar_lasted": bar_t, "dist_at_bar_out": bar_d, "height_at_bar_out": bar_h,
		"speed_at_bar_out": bar_speed, "apex": apex, "speed_0.5s_later": s05, "landed_after": land * DT,
		"bar_full_after": full * DT, "dist_when_back_to_run_speed": stop_d})


## Fire's known ways to get more speed than intended. Each prints the top speed reached.
func _fire_exploits() -> void:
	# (1) tapping the jet: every re-ignition used to give the full ignition kick for one tick of fuel
	for gap in [1, 3, 8]:
		await reset("fire", LANE)
		begin("jet_tap_every_%d_ticks_3s" % (gap + 1))
		p.pitch = 0.0
		var e0: float = p.energy
		var top := 0.0
		for i in 180:
			if i % (gap + 1) == 0:
				press("ability_1")
			else:
				release("ability_1")
			await tick()
			top = maxf(top, p.velocity.length())
		release("ability_1")
		out({"top_speed": top, "energy_used": e0 - p.energy, "dist": p.global_position.distance_to(LANE)})
	# (2) afterburner stacking: burn, then blast behind you, then jet, all in the same direction
	for combo in ["burn_only", "burn_then_jet", "burn_blast_back", "burn_blast_jet", "slidehop_burn_blast_jet"]:
		await reset("fire", LANE, 0.0, true)
		begin("stack_" + combo)
		p.pitch = 0.0
		var top := 0.0
		if combo.begins_with("slidehop"):
			press("move_forward")
			await tick(40)
			press("slide")
			press("jump")
			await tick(60)
			release("slide")
			release("jump")
		pulse("ability_3", 2)
		await tick(3)
		if combo.contains("jet"):
			press("ability_1")
		for i in 150:
			if combo.contains("blast") and i % 31 == 10:
				# look back and down, blast, look forward again: the classic rocket boost
				var y0: float = p.yaw
				p.yaw = y0 + PI
				p.pitch = -0.5
				pulse("ability_2", 2)
				await tick(2)
				p.yaw = y0
				p.pitch = 0.0
			if i % 55 == 54:
				pulse("ability_3", 2)
			await tick()
			top = maxf(top, p.velocity.length())
		release_all()
		out({"top_speed": top})
	# (3) flipping the aim 180 degrees while jetting: the thrust used to swing over the top
	for start_pitch in [0.0, 0.3]:
		await reset("fire", LANE + Vector3(0, 30, 0), 0.0, true)
		begin("jet_aim_flip_180_pitch_%.1f" % start_pitch)
		p.pitch = start_pitch
		press("ability_1")
		await tick(60)
		var y_before: float = p.global_position.y
		var vy_peak := -99.0
		var vy_low := 99.0
		p.yaw += PI
		for i in 90:
			await tick()
			vy_peak = maxf(vy_peak, p.velocity.y)
			vy_low = minf(vy_low, p.velocity.y)
		release("ability_1")
		out({"vy_peak_during_turn": vy_peak, "vy_low_during_turn": vy_low, "height_change": p.global_position.y - y_before,
			"hs_after": p.hv().length()})


func _t_fire() -> void:
	await _fire_exploits()
	if "--fire-exploits-only" in OS.get_cmdline_user_args():
		return
	await _fire_jet("jet_level_ground", 0.0, false)
	await _fire_jet("jet_level_ground_W", 0.0, true)
	await _fire_jet("jet_pitch_0.3", 0.3, false)
	await _fire_jet("jet_pitch_0.8", 0.8, false)
	await _fire_jet("jet_straight_up", 1.3, false)

	# hover: jump and hold Space until the bar is gone
	await reset("fire", LANE)
	begin("hover_hold_space_one_bar")
	press("jump")
	var n := 0
	var vy_max := 0.0
	while n < 3600 and p.energy > 0.01:
		await tick()
		n += 1
		vy_max = maxf(vy_max, p.velocity.y)
	var bar_t := n * DT
	var bar_h: float = p.feet().y
	var apex := bar_h
	var e_air_min := 999.0
	var m := 0
	while m < 1200:
		await tick()
		m += 1
		apex = maxf(apex, p.feet().y)
		if p.is_on_floor():
			break
		e_air_min = minf(e_air_min, p.energy)
	var e_land: float = p.energy
	var full := 0
	release("jump")
	while full < 1200 and p.energy < p.max_energy - 0.01:
		await tick()
		full += 1
	out({"bar_lasted": bar_t, "height_at_bar_out": bar_h, "apex": apex, "max_rise_mps": vy_max,
		"fall_time_after": m * DT, "energy_on_landing": e_land, "refill_time_on_ground": full * DT})

	# blast
	for mode in ["ground_look_down", "jump_then_look_down", "jump_chain_look_down_one_bar",
			"ground_level_look", "run_look_back_45down", "wall_in_front"]:
		if mode == "wall_in_front":
			await reset("fire", Vector3(30, 0.95, -25.4), 0.0)
		else:
			await reset("fire", LANE)
		begin("blast_" + mode)
		var a: Vector3 = p.global_position
		match mode:
			"ground_look_down":
				p.pitch = -1.4
			"jump_then_look_down", "jump_chain_look_down_one_bar":
				p.pitch = -1.4
				pulse("jump", 3)
				await tick(4)
			"ground_level_look", "wall_in_front":
				p.pitch = 0.0
			"run_look_back_45down":
				press("move_forward")
				await tick(40)
				release("move_forward")
				p.yaw += PI
				p.pitch = -0.78
				a = p.global_position
		await tick(2)
		pulse("ability_2", 3)
		await tick(2)
		var v0: Vector3 = p.velocity
		var ap := 0.0
		var blasts := 1
		var landed := -1
		var d1 := 0.0
		for i in 600:
			if mode == "jump_chain_look_down_one_bar" and i > 0 and i % 31 == 0 and p.energy >= 30.0:
				pulse("ability_2", 3)
				blasts += 1
			await tick()
			ap = maxf(ap, p.feet().y)
			if i == 59:
				d1 = hdist(a, p.global_position)
			if i > 5 and p.is_on_floor() and landed < 0:
				landed = i
				if mode != "ground_level_look" and mode != "run_look_back_45down" and mode != "wall_in_front":
					break
		out({"v_after": v0, "apex": ap, "blasts": blasts, "landed_s": landed * DT, "hdist_1s": d1,
			"hdist_total": hdist(a, p.global_position), "energy": p.energy})

	# afterburner
	for mode in ["ground_level", "air_level", "ground_up", "ground_45"]:
		await reset("fire", LANE)
		begin("afterburner_" + mode)
		p.pitch = 0.0
		if mode == "ground_up":
			p.pitch = 1.3
		if mode == "ground_45":
			p.pitch = 0.78
		if mode == "air_level":
			pulse("jump", 3)
			await tick(20)
		var a: Vector3 = p.global_position
		pulse("ability_3", 3)
		var ap := 0.0
		var s_end := 0.0
		var s2 := 0.0
		var d2 := 0.0
		var landed := -1
		for i in 600:
			await tick()
			ap = maxf(ap, p.feet().y)
			if i == 54:
				s_end = p.velocity.length()
			if i == 119:
				s2 = p.velocity.length()
				d2 = hdist(a, p.global_position)
			if i > 60 and p.is_on_floor() and landed < 0:
				landed = i
				if i >= 119:
					break
		out({"speed_at_burn_end": s_end, "speed_2s": s2, "dist_2s": d2, "apex": ap, "landed_s": landed * DT,
			"dist_total": hdist(a, p.global_position)})

	# everything at once for height: jump, blast down, afterburner up, then hover on what is left
	await reset("fire", LANE)
	begin("max_height_combo_one_bar")
	p.pitch = -1.4
	pulse("jump", 3)
	await tick(4)
	pulse("ability_2", 3)
	await tick(6)
	p.pitch = 1.3
	pulse("ability_3", 3)
	await tick(56)
	press("jump")
	var apx := 0.0
	n = 0
	while n < 3600:
		await tick()
		n += 1
		apx = maxf(apx, p.feet().y)
		if n > 30 and p.is_on_floor():
			break
	out({"apex": apx, "aloft": n * DT, "energy_on_landing": p.energy})

	# stranded check: empty the bar high up, land on a floating platform, see what you can do
	await reset("fire", LANE)
	begin("empty_bar_in_air_then_abilities")
	p.pitch = 1.3
	press("ability_1")
	while p.energy > 0.01:
		await tick()
	release("ability_1")
	await tick(30)
	var e_before: float = p.energy
	var vy_b: float = p.velocity.y
	pulse("ability_2", 3)
	await tick(2)
	var blast_did: bool = absf(p.velocity.y - vy_b) > 5.0
	press("jump")
	await tick(30)
	var hover_did: bool = p.velocity.y > vy_b
	release("jump")
	out({"energy_in_air": e_before, "blast_worked": blast_did, "hover_worked": hover_did,
		"note": "no fuel and no regen until touchdown"})


# ================================================================ WATER

func _wmode() -> int:
	var m = p.el.get("mode")
	return -1 if m == null else int(m)


func _wanchor() -> Vector3:
	var a = p.el.get("anchor")
	return Vector3.ZERO if a == null else a


func _water_attach_grid() -> void:
	var spots := {
		"spawn": Vector3(0, 0.95, 0),
		"near_ramps": Vector3(15, 0.95, -15),
		"open_west": Vector3(-20, 0.95, 10),
		"between_towers": Vector3(40, 0.95, -45),
		"canyon": Vector3(-65, 0.95, 50),
		"under_spiral": Vector3(44, 0.95, 4),
		"under_beam": Vector3(5, 0.95, -52),
		"open_south": Vector3(0, 0.95, 40),
		"far_corner": Vector3(-100, 0.95, 100),
		"empty_lane": LANE,
	}
	var tot_good := 0
	var tot_junk := 0
	var tot := 0
	for name in spots:
		for pit in [-0.25, 0.35]:
			var good := 0
			var junk := 0
			var none := 0
			var hsum := 0.0
			var dsum := 0.0
			for yi in 8:
				release_all()
				p.set_element("water")
				p.infinite_energy = true
				teleport(spots[name], yi * TAU / 8.0)
				p.pitch = pit
				await tick(8)
				press("ability_1")
				await tick(2)
				var m := _wmode()
				if m == 1:
					var an := _wanchor()
					var dy: float = an.y - p.global_position.y
					if dy >= 2.0:
						good += 1
						hsum += dy
						dsum += an.distance_to(p.global_position)
					else:
						junk += 1
				else:
					none += 1
				release("ability_1")
				await tick(2)
			tot_good += good
			tot_junk += junk
			tot += 8
			begin("attach_%s_pitch%.2f" % [name, pit])
			out({"good_of_8": good, "ground_anchor": junk, "no_attach": none,
				"avg_anchor_up": hsum / maxi(good, 1), "avg_anchor_dist": dsum / maxi(good, 1)})
	begin("attach_overall")
	out({"good": tot_good, "ground_or_low_anchor": tot_junk, "none": tot - tot_good - tot_junk, "of": tot,
		"good_pct": 100.0 * tot_good / tot})


func _water_swing_route(label: String, start: Vector3, yaw: float, infinite: bool, secs: float, pitch: float) -> void:
	await reset("water", start, yaw, infinite)
	begin(label)
	p.pitch = pitch
	press("move_forward")
	var attaches := 0
	var fails := 0
	var junk := 0
	var ground_ticks := 0
	var rel := []
	var since_rel := 99
	var holding := false
	var pressed_at := -99
	var hmax := 0.0
	var sum := 0.0
	var steps := int(secs * 60)
	var smin_air := 99.0
	var out_of_energy := -1.0
	for i in steps:
		var m := _wmode()
		if holding:
			if i - pressed_at == 2:
				if m == 1:
					attaches += 1
					if _wanchor().y - p.global_position.y < 2.0:
						junk += 1
				else:
					fails += 1
			if m == 1:
				var to: Vector3 = _wanchor() - p.global_position
				if i - pressed_at > 20 and p.velocity.y > 2.0 and to.dot(p.flat_forward()) < 0.0:
					rel.append(p.velocity.length())
					release("ability_1")
					holding = false
					since_rel = 0
			elif i - pressed_at >= 2:
				if i - pressed_at > 4:
					rel.append(p.velocity.length())
				release("ability_1")
				holding = false
				since_rel = 0
		else:
			since_rel += 1
			if since_rel > 14:
				press("ability_1")
				holding = true
				pressed_at = i
		await tick()
		hmax = maxf(hmax, p.feet().y)
		sum += p.velocity.length()
		if p.is_on_floor():
			ground_ticks += 1
		else:
			smin_air = minf(smin_air, p.velocity.length())
		if out_of_energy < 0.0 and p.energy < 10.0:
			out_of_energy = i * DT
	var d: Vector3 = p.global_position - start
	var fwd := Vector3(-sin(yaw), 0, -cos(yaw))
	out({"swings": attaches, "failed_presses": fails, "low_anchor": junk, "release_speeds": rel.slice(0, 6),
		"avg_speed": sum / steps, "progress_along_look": d.dot(fwd), "sideways": absf(d.dot(fwd.cross(Vector3.UP))),
		"max_height": hmax, "ground_pct": 100.0 * ground_ticks / steps, "energy": p.energy,
		"bar_low_at": out_of_energy})


## A player who knows the map: flick the crosshair onto the next tower, click, then look
## where they want to go; let go on the way up; repeat round a loop of towers.
func _water_circuit(label: String, infinite: bool, secs: float) -> void:
	var towers := [[30, -30, 30], [-35, -25, 36], [42, 22, 24], [-30, 42, 40], [0, -70, 46],
		[65, -62, 32], [-75, -10, 30], [-70, -70, 50], [80, 10, 38], [10, 75, 34]]
	var route := [Vector3(30, 0, -30), Vector3(65, 0, -62), Vector3(0, 0, -70), Vector3(-35, 0, -25),
		Vector3(-30, 0, 42), Vector3(42, 0, 22)]
	await reset("water", Vector3(0, 0.95, 0), 0.0, infinite)
	begin(label)
	press("move_forward")
	var wi := 0
	var laps := 0
	var attaches := 0
	var fails := 0
	var assisted := 0
	var ground := 0
	var hits := 0
	var sum := 0.0
	var hmax := 0.0
	var rel := []
	var holding := false
	var pressed_at := -99
	var since_rel := 99
	var prev_speed := 0.0
	var steps := int(secs * 60)
	var dry := 0
	var i := 0
	while i < steps:
		var pos: Vector3 = p.global_position
		var goal: Vector3 = route[wi]
		var to_goal := Vector3(goal.x - pos.x, 0, goal.z - pos.z)
		if to_goal.length() < 16.0:
			wi = (wi + 1) % route.size()
			if wi == 0:
				laps += 1
			continue
		# pass 8 m to the side of the tower instead of flying into it
		var side := to_goal.normalized().cross(Vector3.UP)
		var aim: Vector3 = to_goal + side * 8.0
		var heading := atan2(-aim.x, -aim.z)
		var m := _wmode()
		if holding:
			if i - pressed_at == 2:
				if m == 1:
					attaches += 1
				else:
					fails += 1
			if m == 1:
				var to: Vector3 = _wanchor() - pos
				if i - pressed_at > 20 and p.velocity.y > 2.0 and to.dot(p.flat_forward()) < 0.0:
					rel.append(p.velocity.length())
					release("ability_1")
					holding = false
					since_rel = 0
			elif i - pressed_at >= 2:
				if i - pressed_at > 4:
					rel.append(p.velocity.length())
				release("ability_1")
				holding = false
				since_rel = 0
			p.yaw = heading
			p.pitch = 0.1
		else:
			since_rel += 1
			p.yaw = heading
			p.pitch = 0.1
			if since_rel > 12 and p.energy >= 12.0:
				# choose a tower ahead to latch on to
				var best := -1
				var best_score := 999.0
				for ti in towers.size():
					var t = towers[ti]
					var d := Vector3(t[0] - pos.x, 0, t[1] - pos.z)
					var dist := d.length()
					if dist < 9.0 or dist > 42.0 or t[2] < pos.y + 8.0:
						continue
					var ang: float = rad_to_deg(d.angle_to(aim))
					if ang > 65.0:
						continue
					var score: float = absf(dist - 24.0) + ang * 0.3
					if score < best_score:
						best_score = score
						best = ti
				if best >= 0:
					var t = towers[best]
					var d := Vector3(t[0] - pos.x, 0, t[1] - pos.z)
					var face: Vector3 = Vector3(t[0], 0, t[1]) - d.normalized() * 2.0
					face.y = minf(t[2] - 1.5, pos.y + 22.0)
					look_at_point(face)
					await tick(2)
					i += 2
					look_at_point(face)
				else:
					assisted += 1
				press("ability_1")
				holding = true
				pressed_at = i
			elif p.energy < 12.0:
				dry += 1
		await tick()
		i += 1
		var spd: float = p.velocity.length()
		if prev_speed - spd > 10.0:
			hits += 1
		prev_speed = spd
		sum += spd
		hmax = maxf(hmax, p.feet().y)
		if p.is_on_floor():
			ground += 1
	out({"avg_speed": sum / steps, "swings": attaches, "failed_presses": fails, "presses_with_no_tower_in_reach": assisted,
		"release_speeds": rel.slice(0, 8), "waypoints": laps * route.size() + wi, "hard_hits": hits,
		"ground_pct": 100.0 * ground / steps, "dry_bar_pct": 100.0 * dry / steps, "max_height": hmax, "energy": p.energy})


## Zip up to a high ledge and see where it ends; then the same with a geyser the moment it ends.
## Target: the top edge of the grey-box tower at (30,-30), or on a real map the highest thing
## found near the start.
func _water_zip_top() -> void:
	var from := Vector3(10, 0.95, -10)
	var target := Vector3(27.0, 29.0, -28.5)
	var top_y := 29.0
	if main.world != null:
		# survey: tallest top within 60 m of the spawn, stand 28 m away from it on the ground
		var best := -1e9
		var sp: Vector3 = p.spawn
		for ix in range(-12, 13):
			for iz in range(-12, 13):
				var t := _top_hit(sp.x + ix * 5.0, sp.z + iz * 5.0)
				if not t.is_empty() and t.normal.y > 0.7 and t.position.y > best:
					best = t.position.y
					target = t.position
		top_y = best
		var back: Vector3 = sp - target
		back.y = 0.0
		back = back.normalized()
		var stand := _top_hit(target.x + back.x * 28.0, target.z + back.z * 28.0)
		from = (stand.position if not stand.is_empty() else sp) + Vector3(0, 0.95, 0)
		# aim just below the lip on the near side
		var lip: Dictionary = p.ray(from + Vector3.UP * (top_y - from.y - 0.8), target + Vector3.DOWN * 0.8)
		if not lip.is_empty():
			target = lip.position
	for mode in ["hold", "hold_W", "hold_then_geyser", "hold_then_jump"]:
		await reset("water", from, 0.0)
		begin("zip_to_top_" + mode)
		look_at_point(target)
		await tick(8)
		look_at_point(target)
		var a: Vector3 = p.global_position
		press("ability_2")
		if mode == "hold_W":
			press("move_forward")
		await tick(2)
		var attached := _wmode() == 2
		var an := _wanchor()
		var n := 0
		while n < 600 and _wmode() == 2:
			await tick()
			n += 1
		var end_pos: Vector3 = p.global_position
		var v_exit: Vector3 = p.velocity
		var e_exit: float = p.energy
		release("ability_2")
		release("move_forward")
		if mode == "hold_then_geyser":
			pulse("ability_3", 2)
		if mode == "hold_then_jump":
			pulse("jump", 3)
		var hm: float = p.feet().y
		var vy_max := -99.0
		for i in 240:
			await tick()
			hm = maxf(hm, p.feet().y)
			vy_max = maxf(vy_max, p.velocity.y)
			if i % 6 == 0 and i < 90:
				dbg("pos=%s v=%s floor=%s" % [_fmt(p.global_position), _fmt(p.velocity), p.is_on_floor()])
		out({"attached": attached, "anchor": an, "anchor_below_top": top_y - an.y, "zip_time": n * DT,
			"short_of_anchor": end_pos.distance_to(an), "end_feet_below_top": top_y - (end_pos.y - 0.9),
			"exit_v": v_exit, "energy_at_exit": e_exit, "vy_max_after": vy_max,
			"apex_above_end": hm - (end_pos.y - 0.9), "max_feet_vs_top": hm - top_y,
			"on_top": p.is_on_floor() and p.feet().y > top_y - 0.5})


func _t_water() -> void:
	if "--water-zip-only" in OS.get_cmdline_user_args():
		await _water_zip_top()
		return
	if p.el == null or p.ELEMENT_SCRIPTS["water"].new().get("mode") == null:
		print("PT | water | kit has no 'mode' variable any more: swing/zip tests cannot read its state")
	await _water_attach_grid()

	for yi in 8:
		await _water_swing_route("swing_from_spawn_yaw%d_one_bar" % (yi * 45), Vector3(0, 0.95, 0),
			yi * TAU / 8.0, false, 12.0, 0.15)
	await _water_swing_route("swing_from_spawn_yaw0_infinite", Vector3(0, 0.95, 0), 0.0, true, 12.0, 0.15)
	await _water_swing_route("swing_from_spawn_yaw315_infinite", Vector3(0, 0.95, 0), 7 * TAU / 8.0, true, 12.0, 0.15)
	await _water_swing_route("swing_lookflat_yaw0_one_bar", Vector3(0, 0.95, 0), 0.0, false, 12.0, -0.25)
	await _water_swing_route("swing_empty_lane_one_bar", LANE, 0.0, false, 8.0, -0.25)

	# steering test: attach, then turn the camera 90 degrees mid-swing, see if the body follows
	for turn in [30.0, 60.0]:
		await reset("water", Vector3(40, 0.95, -45), PI, true)
		begin("swing_steer_%ddeg_midswing" % int(turn))
		p.pitch = 0.3
		press("move_forward")
		press("ability_1")
		await tick(45)
		var m0 := _wmode()
		var an0 := _wanchor()
		var sp0: float = p.velocity.length()
		p.yaw += deg_to_rad(turn)
		var followed := -1.0
		var released := -1.0
		for i in 120:
			await tick()
			var hv: Vector3 = p.hv()
			if followed < 0.0 and hv.length() > 1.0 and rad_to_deg(hv.angle_to(p.flat_forward())) < 10.0:
				followed = i * DT
			if released < 0.0 and _wmode() != 1:
				released = i * DT
		out({"attached": m0 == 1, "anchor": an0, "speed_at_turn": sp0, "time_to_within_10deg": followed,
			"auto_released_after": released, "speed_2s_later": p.velocity.length(), "feet_y": p.feet().y})

	await _water_circuit("tower_circuit_aimed_one_bar_25s", false, 25.0)
	await _water_circuit("tower_circuit_aimed_infinite_25s", true, 25.0)

	await _water_zip_top()

	# zip to the top edge of the tower at (30,-30) from the ground
	for w in ["none", "W", "S_after_pop"]:
		await reset("water", Vector3(10, 0.95, -10), 0.0)
		begin("zip_to_tower_top_edge_" + w)
		look_at_point(Vector3(27.0, 29.0, -28.5))
		await tick(8)
		look_at_point(Vector3(27.0, 29.0, -28.5))
		var a: Vector3 = p.global_position
		press("ability_2")
		if w == "W":
			press("move_forward")
		await tick(2)
		var attached := _wmode() == 2
		var an := _wanchor()
		var n := 0
		var top := 0.0
		while n < 600 and _wmode() == 2:
			await tick()
			n += 1
			top = maxf(top, p.velocity.length())
		var v_exit: Vector3 = p.velocity
		var hm := 0.0
		if w == "S_after_pop":
			press("move_back")
		for i in 240:
			await tick()
			hm = maxf(hm, p.feet().y)
			if w == "S_after_pop" and p.is_on_floor():
				release("move_back")
		out({"attached": attached, "anchor": an, "zip_time": n * DT, "zip_dist": a.distance_to(an), "top": top,
			"exit_v": v_exit, "max_feet_y": hm, "feet_4s_later": p.feet().y,
			"on_tower_top": p.is_on_floor() and p.feet().y > 29.0, "energy": p.energy})

	# zip along the ground as a horizontal dash
	await reset("water", LANE)
	begin("zip_ground_25m_ahead")
	p.pitch = -0.075
	await tick(6)
	var a2: Vector3 = p.global_position
	press("ability_2")
	press("move_forward")
	await tick(2)
	var an2 := _wanchor()
	var n2 := 0
	var top2 := 0.0
	while n2 < 600 and _wmode() == 2:
		await tick()
		n2 += 1
		top2 = maxf(top2, p.velocity.length())
	var ex := hspeed()
	await tick(60)
	out({"anchor_dist": a2.distance_to(an2), "zip_time": n2 * DT, "top": top2, "exit_hs": ex,
		"hs_1s_later": hspeed(), "dist": hdist(a2, p.global_position), "energy_used": p.max_energy - p.energy})

	# geyser
	await reset("water", LANE)
	begin("geyser_ground")
	pulse("ability_3", 3)
	var r := await track_air()
	out({"apex": r.apex, "air": r.air, "puddles": count_group("water")})

	await reset("water", LANE)
	begin("geyser_chain_from_jump_one_bar")
	pulse("jump", 3)
	var gap := 0.0
	var used := 0
	var n3 := 0
	while n3 < 900:
		await tick()
		n3 += 1
		gap = maxf(gap, p.feet().y)
		if n3 > 5 and p.velocity.y <= 0.3 and p.energy >= 35.0 and not pulses.has("ability_3") and not p.is_on_floor():
			pulse("ability_3", 3)
			used += 1
		if n3 > 10 and p.is_on_floor():
			break
	out({"geysers": used, "apex": gap, "aloft": n3 * DT})

	# running across a puddle
	await reset("water", LANE)
	begin("run_on_puddle")
	pulse("ability_3", 3)
	await track_air()
	teleport(LANE + Vector3(0, 0, 6))
	await tick(10)
	press("move_forward")
	var on_w := 0
	var pk := 0.0
	for i in 150:
		await tick()
		if p.surface == "water":
			on_w += 1
			pk = maxf(pk, hspeed())
	out({"time_on_puddle": on_w * DT, "peak_hs_on_puddle": pk, "run_speed": p.run_speed})


# ================================================================ CROSS-ELEMENT

func _t_cross() -> void:
	# fire blast on an ice path
	await reset("ice", LANE, 0.0, true)
	begin("fire_blast_on_ice_path")
	press("ability_1")
	await tick(90)
	release("ability_1")
	await tick(60)
	var ice0 := count_group("ice")
	p.set_element("fire")
	p.pitch = -1.3
	await tick(3)
	pulse("ability_2", 3)
	await tick(40)
	out({"ice_before": ice0, "ice_after": count_group("ice"), "puddles": count_group("water")})

	# ice sheet on a geyser puddle
	await reset("water", LANE, 0.0, true)
	begin("ice_sheet_on_puddle")
	pulse("ability_3", 3)
	await track_air()
	var w0 := count_group("water")
	p.set_element("ice")
	p.pitch = -1.3
	await tick(3)
	pulse(sheet_action(), 3)
	await tick(10)
	out({"puddles_before": w0, "puddles_after": count_group("water"), "ice_pieces": count_group("ice")})

	# earth pillar on an ice path
	await reset("ice", LANE, 0.0, true)
	begin("earth_pillar_on_ice_path")
	press("ability_1")
	await tick(90)
	release("ability_1")
	await tick(60)
	ice0 = count_group("ice")
	p.set_element("earth")
	p.pitch = -1.3
	await tick(3)
	pulse("ability_1", 3)
	await tick(40)
	out({"ice_before": ice0, "ice_after": count_group("ice"), "feet_y": p.feet().y})

	# earth slam on an ice sheet
	await reset("ice", LANE, 0.0, true)
	begin("earth_slam_on_ice_sheet")
	p.pitch = -1.3
	pulse(sheet_action(), 3)
	await tick(10)
	ice0 = count_group("ice")
	p.set_element("earth")
	pulse("jump", 3)
	await tick(20)
	pulse("ability_3", 3)
	await tick(40)
	out({"ice_before": ice0, "ice_after": count_group("ice")})

	# fire blasts needed to destroy an earth pillar
	await reset("earth", LANE, 0.0, true)
	begin("fire_blasts_to_break_pillar")
	p.pitch = -0.25
	pulse("ability_1", 3)
	await tick(40)
	p.set_element("fire")
	var s = _newest_structure()
	teleport(s.global_position + Vector3(0, -2.0, 4.0), 0.0)
	p.pitch = 0.0
	await tick(20)
	var blasts := 0
	while blasts < 8 and count_group("earth") > 0:
		teleport(s.global_position + Vector3(0, -2.0, 4.0), 0.0)
		await tick(4)
		pulse("ability_2", 3)
		blasts += 1
		await tick(40)
	out({"blasts": blasts, "earth_left": count_group("earth")})

	# fire jet across a puddle / ice sheet: skimming blast does it melt what you stand on?
	await reset("ice", LANE, 0.0, true)
	begin("fire_blast_while_standing_on_sheet")
	p.pitch = -1.3
	pulse(sheet_action(), 3)
	await tick(10)
	p.set_element("fire")
	pulse("ability_2", 3)
	await tick(40)
	out({"ice_after": count_group("ice"), "puddles": count_group("water")})


# ================================================================ TRAVERSE (200 m dash, one bar, regen on)

func _traverse(label: String, el: String, policy: String) -> void:
	await reset(el, LANE)
	begin(label)
	p.pitch = -0.25
	press("move_forward")
	var n := 0
	var peak := 0.0
	var e_min := 999.0
	var ground := 0
	var jet_on := false
	var since := 99
	while n < 2400 and p.global_position.z > LANE.z - 200.0:
		var floor: bool = p.is_on_floor()
		match policy:
			"run":
				pass
			"slide_hop":
				press("slide")
				if floor:
					pulse("jump", 2)
			"earth_slam":
				# jump, slam at the top of the hop, hop while the bar refills
				press("slide")
				if floor:
					pulse("jump", 2)
				elif p.air_time > 0.28 and p.energy >= 25.0 and hspeed() < 22.0 and not p.el.slamming:
					pulse("ability_3", 2)
			"ice_path", "ice_path_dash", "ice_path_hop_when_dry":
				since += 1
				if not p.el.trailing and since > 4 and (p.energy > 60.0 or n == 0):
					release("ability_1")
					await tick()
					n += 1
					press("ability_1")
					since = 0
				if policy == "ice_path_dash" and n % 40 == 5 and p.energy > 40.0:
					pulse("ability_3", 2)
				if policy == "ice_path_hop_when_dry":
					if p.el.trailing:
						release("slide")
					else:
						press("slide")
						if floor:
							pulse("jump", 2)
			"ice_dash_hop":
				press("slide")
				if floor:
					pulse("jump", 2)
				if p.energy >= 20.0 and n % 32 == 3:
					pulse("ability_3", 2)
			"air_dash_hop":
				p.pitch = 0.1
				press("slide")
				if floor:
					pulse("jump", 2)
				elif p.energy >= 25.0 and n % 23 == 3:
					pulse("ability_1", 2)
			"fire_jet_hop":
				p.pitch = 0.12
				press("slide")
				if floor and not jet_on:
					pulse("jump", 2)
				if not jet_on and p.energy >= 100.0:
					jet_on = true
					press("ability_1")
				elif jet_on and p.energy <= 0.01:
					jet_on = false
					release("ability_1")
			"water_zip_ground":
				p.pitch = -0.075
				since += 1
				if _wmode() != 2 and since > 6 and p.energy > 25.0:
					release("ability_2")
					await tick()
					n += 1
					press("ability_2")
					since = 0
				press("slide")
				if floor and _wmode() != 2:
					pulse("jump", 2)
		await tick()
		n += 1
		peak = maxf(peak, hspeed())
		e_min = minf(e_min, p.energy)
	var d: float = LANE.z - p.global_position.z
	out({"time_200m": n * DT, "avg_mps": d / (n * DT), "peak_hs": peak, "energy_min": e_min, "covered": d})


func _t_traverse() -> void:
	await _traverse("base_run", "air", "run")
	await _traverse("base_slide_hop", "air", "slide_hop")
	await _traverse("earth_run", "earth", "run")
	await _traverse("earth_jump_slam_hop", "earth", "earth_slam")
	await _traverse("ice_path_W", "ice", "ice_path")
	await _traverse("ice_path_W_dash", "ice", "ice_path_dash")
	await _traverse("ice_path_W_then_slide_hop_while_dry", "ice", "ice_path_hop_when_dry")
	await _traverse("ice_dash_slide_hop", "ice", "ice_dash_hop")
	await _traverse("air_dash_slide_hop", "air", "air_dash_hop")
	await _traverse("fire_jet_slide_hop", "fire", "fire_jet_hop")
	await _traverse("water_zip_ground_hop", "water", "water_zip_ground")


# ================================================================ BUILDS (built ground must never glitch the body)
#
# Every way a built piece can overlap, squash, shove, launch, wedge or bury the player:
# scripted cases plus seeded random mashing, at a flat spot, a slope, a rock wall, under an
# overhang and in a narrow canyon. Each line reports
#   under     ticks below the terrain or inside rock          (must be 0)
#   shove     biggest one-tick position jump velocity does not explain, in metres (must be 0)
#   embed     longest run of ticks with the body's centre inside a built box
#   peak      top speed, to catch absurd launches
#   free      metres walked in the second after the case ended (0 = wedged)

var b_site := Vector3.ZERO
var b_rescues0 := 0   # player.rescues when the case began: how often the safety code had to act

## Standing spots for whichever map is loaded: name -> [position, yaw that faces the nearest wall].
## The grey box has a fixed table; real maps are surveyed with rays, so any map works:
##   flat      level ground near the spawn          slope     walkable incline (12-38 degrees)
##   wall      beside a near-vertical rock face     overhang  ground with a ceiling 2.5-9 m above
##   edge      2 m from a drop of 12 m or more      slot      walls close on two opposite sides
var _site_cache := {}

func _sites() -> Dictionary:
	if not _site_cache.is_empty():
		return _site_cache
	var d := {}
	if main.world == null:
		d["flat"] = [Vector3(0, 0.95, 6), 0.0]
		d["slope"] = [Vector3(0, 3.2, -24), 0.0]
		d["wall"] = [Vector3(30, 0.95, -25.6), 0.0]
		d["overhang"] = [Vector3(48, 0.95, 0), 0.0]
		d["slot"] = [Vector3(-65, 0.95, 50), PI * 0.5]
		_site_cache = d
		return d
	var sp: Vector3 = p.spawn
	# survey points: rings around the spawn first, so sites are as close to the start as the map allows
	var pts: Array = []
	for r in [8.0, 20.0, 34.0, 50.0, 68.0, 88.0, 110.0, 132.0]:
		var n := int(maxf(8.0, r * 0.7))
		for k in n:
			var a: float = TAU * k / n + r * 0.13
			pts.append(Vector2(sp.x + cos(a) * r, sp.z + sin(a) * r))
	for q in pts:
		var top := _top_hit(q.x, q.y)
		if top.is_empty():
			continue
		var g: Vector3 = top.position
		var nrm: Vector3 = top.normal
		var stand := g + Vector3(0, 0.95, 0)
		if not d.has("flat") and nrm.y > 0.998 and _clear_around(stand, 5.0):
			d["flat"] = [stand, 0.0]
		if not d.has("slope") and nrm.y > 0.79 and nrm.y < 0.975 and _clear_around(stand, 3.0):
			d["slope"] = [stand, atan2(nrm.x, nrm.z)]   # faces uphill
		# walls: a near-vertical face 1.2-5 m away at body height
		var walls := []
		for k in 8:
			var a := TAU * k / 8.0
			var dir := Vector3(cos(a), 0, sin(a))
			var h: Dictionary = p.ray(stand, stand + dir * 5.0)
			if not h.is_empty() and absf(h.normal.y) < 0.35 and stand.distance_to(h.position) > 1.2:
				walls.append([k, h.position, dir])
		if not walls.is_empty() and nrm.y > 0.9:
			var w0: Array = walls[0]
			var dir0: Vector3 = w0[2]
			if not d.has("wall"):
				d["wall"] = [Vector3(w0[1]) - dir0 * 1.3, atan2(-dir0.x, -dir0.z)]
			if not d.has("slot"):
				for w1 in walls:
					if (int(w1[0]) + 4) % 8 == int(w0[0]):
						d["slot"] = [stand, atan2(-dir0.x, -dir0.z)]
		# overhang: something solid 2.5-9 m above a place you can stand, found below the top surface
		if not d.has("overhang"):
			var q2 := PhysicsRayQueryParameters3D.create(g + Vector3.DOWN * 0.3, g + Vector3.DOWN * 40.0, 1)
			q2.hit_back_faces = false
			var space: PhysicsDirectSpaceState3D = p.get_world_3d().direct_space_state
			var low := space.intersect_ray(q2)
			if not low.is_empty() and low.normal.y > 0.9:
				var lp: Vector3 = low.position + Vector3(0, 0.95, 0)
				var ceil: Dictionary = p.ray(lp, lp + Vector3.UP * 9.0)
				if not ceil.is_empty() and ceil.position.y - low.position.y > 2.5 and not _under_at(lp):
					d["overhang"] = [lp, 0.0]
		# edge: ground here, a drop of 12 m or more (or nothing at all) a few metres further out
		if not d.has("edge") and nrm.y > 0.9:
			for k in 8:
				var a := TAU * k / 8.0
				var dir := Vector3(cos(a), 0, sin(a))
				var far := _top_hit(g.x + dir.x * 6.0, g.z + dir.z * 6.0)
				if far.is_empty() or far.position.y < g.y - 12.0:
					# walk the gap in: stand 2 m before the last solid metre
					var last := 0.0
					for m in 12:
						var t := _top_hit(g.x + dir.x * m * 0.5, g.z + dir.z * m * 0.5)
						if t.is_empty() or t.position.y < g.y - 3.0:
							break
						last = m * 0.5
					var e := g + dir * maxf(last - 2.0, 0.0)
					var et := _top_hit(e.x, e.z)
					if not et.is_empty():
						d["edge"] = [et.position + Vector3(0, 0.95, 0), atan2(-dir.x, -dir.z)]
					break
	if not d.has("flat"):
		d["flat"] = [sp, 0.0]
	_site_cache = d
	for k in d:
		print("PT | builds | site | ", k, " pos=", _fmt(d[k][0]), " yaw=", _fmt(float(d[k][1])))
	return d


## Topmost solid surface under (x, z), ignoring built pieces. Empty when there is none.
func _top_hit(x: float, z: float) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(Vector3(x, 400.0, z), Vector3(x, -120.0, z), 1)
	q.hit_back_faces = false
	q.exclude = [p.get_rid()]
	return p.get_world_3d().direct_space_state.intersect_ray(q)


func _clear_around(pos: Vector3, r: float) -> bool:
	for k in 8:
		var a := TAU * k / 8.0
		if not p.ray(pos, pos + Vector3(cos(a), 0, sin(a)) * r).is_empty():
			return false
	return p.ray(pos, pos + Vector3.UP * 30.0).is_empty()


func _on_ground(x: float, z: float) -> Vector3:
	return Vector3(x, ground_y(x, z) + 0.95, z)


func _b_begin(label: String, el: String, site: String, infinite := true, yaw_off := 0.0) -> void:
	var s: Array = _sites().get(site, _sites()["flat"])
	b_site = s[0]
	await reset(el, s[0], s[1] + yaw_off, infinite, 25)
	begin("%s@%s" % [label, site])
	b_rescues0 = int(p.get("rescues")) if p.get("rescues") != null else 0


func _b_end(extra := {}) -> void:
	release_all()
	await tick(30)
	# Can we still walk? Try all four directions and keep the best: a wall on one side is fine.
	var best := 0.0
	for i in 4:
		var a: Vector3 = p.global_position
		p.yaw += PI * 0.5
		press("move_forward")
		await tick(60)
		release("move_forward")
		best = maxf(best, a.distance_to(p.global_position))
		if best > 3.0:
			break
	if best < 1.0 and debug:
		for s in p.structures_root.get_children():
			if s is Node3D and s.global_position.distance_to(p.global_position) < 6.0:
				print("   dbg wedged near: ", s.get("kind"), " rel=", s.global_position - p.global_position, " dying=", s.get("dying"), " floor=", p.is_on_floor(), " surf=", p.surface)
	var d := {"under": tr_under, "shove": tr_shove, "placed": tr_place, "embed": tr_max_embed, "free": best,
		"feet_above_ground": p.feet().y - ground_y(p.global_position.x, p.global_position.z),
		"rescues": int(p.get("rescues")) - b_rescues0 if p.get("rescues") != null else -1}
	d.merge(extra)
	if tr_max_embed > 12 and tr_max_embed <= 40:
		all_flags.append("%s/%s: EMBEDDED(%d ticks)" % [tag, sc, tr_max_embed])
	if best < 1.0:
		all_flags.append("%s/%s: WEDGED (walked %.2f m in 1 s)" % [tag, sc, best])
	out(d)


func _b_earth(site: String) -> void:
	# pillar under yourself: tap, and with Space
	for sp in [false, true]:
		await _b_begin("pillar_under_self" + ("_space" if sp else ""), "earth", site)
		p.pitch = -1.3
		if sp:
			press("jump")
		pulse("ability_1", 2)
		await tick(150)
		await _b_end()
	# spam: one pillar every 6 ticks for 3 s without moving the aim (they stack under you)
	await _b_begin("pillar_spam_under_self", "earth", site)
	p.pitch = -1.3
	for i in 30:
		pulse("ability_1", 2)
		await tick(6)
	await tick(90)
	await _b_end({"builds": p.structures_root.get_child_count()})
	# pillar at your feet while running, sliding, and at slam-dash speed
	for how in ["run", "slide", "slamdash"]:
		await _b_begin("pillar_feet_" + how, "earth", site)
		press("move_forward")
		await tick(30)
		if how == "slide":
			press("slide")
			await tick(10)
		if how == "slamdash":
			pulse("jump", 2)
			await tick(18)
			pulse("ability_3", 2)
			await tick(12)
		p.pitch = -1.0
		await tick(2)
		pulse("ability_1", 2)
		await tick(120)
		await _b_end()
	# pillar from mid-air, just above the ground
	await _b_begin("pillar_midair_low", "earth", site)
	pulse("jump", 2)
	await tick(8)
	p.pitch = -1.3
	await tick(1)
	pulse("ability_1", 2)
	await tick(120)
	await _b_end()
	# pillar a couple of metres ahead, then run straight into it while it rises
	await _b_begin("pillar_ahead_run_into", "earth", site)
	p.pitch = -0.45
	press("move_forward")
	await tick(20)
	pulse("ability_1", 2)
	await tick(120)
	await _b_end()
	# ramp: at your own feet, a little ahead, and mid-air; then run / slide / dash into it as it rises
	for pit in [-1.3, -0.6, -0.25]:
		for how in ["stand", "run", "slide", "jump"]:
			await _b_begin("ramp_pitch%.2f_%s" % [pit, how], "earth", site)
			p.pitch = pit
			if how != "stand":
				press("move_forward")
				await tick(25)
			if how == "slide":
				press("slide")
				await tick(6)
			if how == "jump":
				pulse("jump", 2)
				await tick(10)
			pulse("ability_2", 2)
			press("move_forward")
			await tick(120)
			await _b_end()
	# ramp spam while running forward: a new ramp every 8 ticks (earth's builds are nearly free)
	await _b_begin("ramp_spam_running", "earth", site)
	press("move_forward")
	for i in 40:
		p.pitch = -0.5 + 0.35 * sin(i * 0.9)
		pulse("ability_2", 2)
		if i % 5 == 4:
			pulse("jump", 2)
		await tick(8)
	await _b_end({"builds": p.structures_root.get_child_count()})
	# pieces built into each other: ramp, then a pillar through it under your feet, then a ramp on that
	await _b_begin("ramp_pillar_ramp_stacked", "earth", site)
	p.pitch = -0.9
	pulse("ability_2", 2)
	await tick(30)
	press("move_forward")
	await tick(30)
	release("move_forward")
	p.pitch = -1.3
	pulse("ability_1", 2)
	await tick(80)
	p.pitch = -0.9
	pulse("ability_2", 2)
	await tick(30)
	press("move_forward")
	await tick(90)
	await _b_end()
	# the piece you stand on is removed under you (expiry / broken by someone)
	await _b_begin("pillar_removed_under_you", "earth", site)
	p.pitch = -1.3
	pulse("ability_1", 2)
	await tick(100)
	for s in p.structures_root.get_children():
		if s.has_method("destroy"):
			s.destroy(false)
	await tick(120)
	await _b_end()
	# pillar out of the nearest wall / whatever you look at, at body height and at head height
	for pit in [0.0, 0.5, 1.2]:
		for jump_first in [false, true]:
			await _b_begin("pillar_look_pitch%.1f%s" % [pit, "_jump" if jump_first else ""], "earth", site)
			p.pitch = pit
			if jump_first:
				pulse("jump", 2)
				await tick(8)
			pulse("ability_1", 2)
			await tick(150)
			await _b_end()
	# ride a pillar up into whatever is overhead, again and again
	await _b_begin("pillar_stack_into_ceiling", "earth", site)
	p.pitch = -1.3
	press("jump")
	for i in 8:
		pulse("ability_1", 2)
		await tick(45)
	release("jump")
	# now look straight up and grow pillars DOWN at ourselves from whatever is above
	p.pitch = 1.3
	for i in 4:
		pulse("ability_1", 2)
		await tick(40)
	await _b_end()


## Flat discs (ice rinks, puddles) appearing through the body: a level rink cast while you stand
## on a slope or a ramp cuts through you. Run with --builds-parts=discs (also part of the default).
func _b_discs(site: String) -> void:
	var FxS = load("res://scripts/fx.gd")
	var root = p.structures_root
	# (a) a disc placed straight through the body at several heights, standing / running / in the air
	for how in ["stand", "run", "air"]:
		for c in [["rink", 0.25, 7.0, 0.1], ["rink", 0.7, 7.0, 0.1], ["rink", 1.2, 7.0, 0.1], ["rink", 1.7, 7.0, 0.1],
				["puddle", 0.5, 2.6, 0.06], ["puddle", 1.3, 2.6, 0.06]]:
			await _b_begin("disc_%s_%.1fm_above_feet_%s" % [c[0], c[1], how], "air", site)
			if how != "stand":
				press("move_forward")
				await tick(25)
			if how == "air":
				press("jump")
				await tick(8)
			var y0: float = p.feet().y
			var gy: float = y0
			var lowest := 99.0
			var g: Dictionary = p.ray(p.global_position, p.global_position + Vector3.DOWN * 30.0)
			if not g.is_empty():
				gy = g.position.y
			FxS.disc_structure(root, p.feet() + Vector3.UP * float(c[1]), float(c[2]), float(c[3]),
				"ice" if c[0] == "rink" else "water", 16.0, "sheet" if c[0] == "rink" else "puddle")
			for i in 90:
				await tick()
				lowest = minf(lowest, p.feet().y - gy)
			release_all()
			print("PT | builds | disc_detail | ", sc, " lowest_feet_vs_ground_at_cast=", _fmt(lowest))
			await _b_end()
	# (b) the real thing: stand part-way up an earth ramp, switch to ice, cast the rink at the ramp
	for pit in [-0.25, -0.6, -1.2, 0.1]:
		await _b_begin("rink_cast_on_earth_ramp_pitch%.2f" % pit, "earth", site)
		p.pitch = -0.25
		pulse("ability_2", 3)
		await tick(30)
		press("move_forward")
		var up0: float = p.feet().y
		for i in 90:
			await tick()
			if p.surface == "earth" and p.feet().y > up0 + 0.8:
				break
		release("move_forward")
		await tick(12)
		var on_ramp: bool = p.surface == "earth"
		p.set_element("ice")
		p.energy = p.max_energy
		p.pitch = pit
		await tick(3)
		var g2: Dictionary = p.ray(p.global_position, p.global_position + Vector3.DOWN * 30.0)
		var gy2: float = g2.position.y if not g2.is_empty() else p.feet().y
		var low2 := 99.0
		pulse(sheet_action(), 3)
		for i in 90:
			await tick()
			low2 = minf(low2, p.feet().y - gy2)
		print("PT | builds | disc_detail | ", sc, " on_ramp=", on_ramp, " lowest_feet_vs_ramp_at_cast=", _fmt(low2))
		await _b_end()


func _b_ice(site: String) -> void:
	# path: start it standing, sliding, mid-air, looking steeply down, looking steeply up, facing the wall
	for c in [["stand", -0.25], ["down", -1.2], ["up", 1.0], ["slide", -0.25], ["midair", -0.25], ["midair_down", -1.2]]:
		await _b_begin("path_" + c[0], "ice", site)
		p.pitch = c[1]
		if c[0] == "slide":
			press("move_forward")
			await tick(25)
			press("slide")
			await tick(8)
		if String(c[0]).begins_with("midair"):
			pulse("jump", 2)
			await tick(10)
		press("ability_1")
		press("move_forward")
		await tick(150)
		await _b_end()
	# path with the aim whipped around while holding it
	await _b_begin("path_whip_aim", "ice", site)
	press("ability_1")
	press("move_forward")
	for i in 240:
		p.yaw += 0.09 * sin(i * 0.05)
		p.pitch = -0.25 + 0.9 * sin(i * 0.11)
		await tick()
	await _b_end()
	# path re-started every few ticks (new pieces on top of old ones under the feet)
	await _b_begin("path_restart_spam", "ice", site)
	press("move_forward")
	for i in 40:
		release("ability_1")
		await tick(1)
		press("ability_1")
		p.pitch = -0.6 + 0.5 * sin(i * 0.7)
		if i % 7 == 3:
			pulse("jump", 2)
		await tick(5)
	await _b_end()
	# wall: standing, running, after a dash, in the air, backing up, and five at once
	for how in ["stand", "run", "dash", "air", "back", "spam5"]:
		await _b_begin("wall_" + how, "ice", site)
		if how in ["run", "dash", "air"]:
			press("move_forward")
			await tick(25)
		if how == "dash":
			pulse("ability_3", 2)
			await tick(4)
		if how == "air":
			pulse("jump", 2)
			await tick(10)
		if how == "back":
			press("move_back")
			await tick(25)
		pulse("ability_2", 2)
		if how == "spam5":
			for i in 4:
				await tick(4)
				p.yaw += 0.8
				pulse("ability_2", 2)
		await tick(120)
		await _b_end()
	# rink under yourself, standing and moving
	for how in ["stand", "run"]:
		await _b_begin("sheet_under_self_" + how, "ice", site)
		p.pitch = -1.3
		if how == "run":
			press("move_forward")
			await tick(25)
		pulse(sheet_action(), 2)
		await tick(120)
		await _b_end()


func _b_water(site: String) -> void:
	await _b_begin("geyser_x3", "water", site)
	for i in 3:
		pulse("ability_3", 2)
		await tick(50)
	await tick(100)
	await _b_end()
	# stand in a puddle and have it frozen under you
	await _b_begin("puddle_frozen_under_you", "water", site)
	pulse("ability_3", 2)
	await tick(120)
	p.set_element("ice")
	p.infinite_energy = true
	p.pitch = -1.3
	pulse(sheet_action(), 2)
	await tick(90)
	await _b_end()


## Seeded random mashing: every build and movement key, aim swinging everywhere, held near the site.
func _b_fuzz(el: String, site: String, secs: float, sd: int) -> void:
	await _b_begin("fuzz_s%d_%s" % [sd, el], el, site)
	var rng := RandomNumberGenerator.new()
	rng.seed = sd * 7919 + el.hash() % 1000
	var acts := ["ability_1", "ability_2", "ability_3", "ability_4", "jump", "slide"]
	var moves := ["move_forward", "move_forward", "move_forward", "move_back", "move_left", "move_right"]
	var n := int(secs * 60)
	var pk := 0.0
	var worst_h := 0.0
	for i in n:
		if i % 9 == 0:
			p.pitch = rng.randf_range(-1.4, 0.9) if rng.randf() < 0.7 else -1.3
			p.yaw += rng.randf_range(-0.8, 0.8)
		if i % 20 == 0:
			for m in moves:
				release(m)
			if rng.randf() < 0.85:
				press(moves[rng.randi() % moves.size()])
		if rng.randf() < 0.2:
			var a: String = acts[rng.randi() % acts.size()]
			if InputMap.has_action(a):
				pulse(a, rng.randi_range(2, 40))
		# drifted away: turn back toward the site so the whole run stays in the interesting spot
		var off: Vector3 = b_site - p.global_position
		if Vector2(off.x, off.z).length() > 22.0:
			p.yaw = atan2(-off.x, -off.z)
			press("move_forward")
		await tick()
		pk = maxf(pk, p.velocity.length())
		worst_h = maxf(worst_h, p.feet().y - ground_y(p.global_position.x, p.global_position.z))
	await _b_end({"max_speed": pk, "max_height": worst_h, "builds": p.structures_root.get_child_count()})


## Respawning mid-ability must end the ability (a rope must not stretch back to the old anchor).
func _b_respawn() -> void:
	var setups := {
		"earth": ["jump", "ability_3"], "ice": ["ability_1"], "air": ["jump", "ability_2"],
		"fire": ["ability_3"], "water": ["ability_1"],
	}
	for el in setups:
		await _b_begin("respawn_mid_ability_" + el, el, "overhang" if el == "water" else "flat")
		p.pitch = 0.6 if el == "water" else -0.2
		for a in setups[el]:
			if a == "jump":
				pulse("jump", 2)
				await tick(14)
			else:
				press(a)
		await tick(12)
		var k = p.el
		var before := {"earth": k.get("slamming"), "ice": k.get("trailing"), "air": k.get("gliding"),
			"fire": k.get("burn_left"), "water": k.get("mode")}
		p.respawn()
		tr_prev_ok = false
		release_all()
		await tick(3)
		k = p.el
		var after := {"earth": k.get("slamming"), "ice": k.get("trailing"), "air": k.get("gliding"),
			"fire": k.get("burn_left"), "water": k.get("mode")}
		var clean: bool = not after[el] if after[el] is bool else float(after[el]) <= 0.0
		if not clean:
			all_flags.append("builds/%s: ability still active after respawn" % sc)
		await _b_end({"state_before": before[el], "state_after": after[el], "clean": clean,
			"dist_from_spawn": p.global_position.distance_to(p.spawn)})


## Someone else's build (online, it simply appears in your world and rises): no launch, no
## collision exception, nothing from your own kit to help. Only the body's own safety code.
func _b_foreign(site: String) -> void:
	var FxS = load("res://scripts/fx.gd")
	var root = p.structures_root
	for how in ["stand", "run", "slide", "air"]:
		for kind in ["pillar_under", "pillar_under_edge", "pillar_side", "pillar_from_above", "ramp_through",
				"ice_wall_on", "ice_board_on", "ice_board_tilted", "pillar_x3_stack"]:
			await _b_begin("foreign_%s_%s" % [kind, how], "air", site)
			if how != "stand":
				press("move_forward")
				await tick(25)
			if how == "slide":
				press("slide")
				await tick(6)
			if how == "air":
				press("jump")
				await tick(10)
			var c: Vector3 = p.global_position
			var ft: Vector3 = p.feet()
			var fwd: Vector3 = p.flat_forward()
			var side: Vector3 = fwd.cross(Vector3.UP)
			match kind:
				"pillar_under", "pillar_under_edge", "pillar_x3_stack":
					var n := 3 if kind == "pillar_x3_stack" else 1
					for i in n:
						var off: Vector3 = side * (1.45 if kind == "pillar_under_edge" else 0.0) + fwd * (p.hv().length() * 0.1)
						var b: Vector3 = p.feet() + off
						var st = FxS.box_structure(root, Transform3D(Basis.IDENTITY, b + Vector3.DOWN * 3.0),
							Vector3(3.2, 6.0, 3.2), "earth", 150.0, -1.0, "pillar")
						FxS.rise(st, b + Vector3.UP * 3.0, 0.22)
						if n > 1:
							await tick(8)
				"pillar_side":
					var bs: Basis = FxS.basis_from_up(side)
					var st = FxS.box_structure(root, Transform3D(bs, c - side * 7.0),
						Vector3(3.2, 6.0, 3.2), "earth", 150.0, -1.0, "pillar")
					FxS.rise(st, c - side * 1.0, 0.22)
				"pillar_from_above":
					var bs: Basis = FxS.basis_from_up(Vector3.DOWN)
					var st = FxS.box_structure(root, Transform3D(bs, c + Vector3.UP * 9.0),
						Vector3(3.2, 6.0, 3.2), "earth", 150.0, -1.0, "pillar")
					FxS.rise(st, ft + Vector3.UP * 3.0, 0.22)
				"ramp_through":
					var bs := Basis.looking_at(fwd, Vector3.UP) * Basis(Vector3.RIGHT, deg_to_rad(24.0))
					var st = FxS.box_structure(root, Transform3D(bs, c + fwd * 1.0 + Vector3.DOWN * 3.0),
						Vector3(4.5, 0.6, 10.0), "earth", 150.0, -1.0, "ramp")
					FxS.rise(st, c + fwd * 1.0, 0.18)
				"ice_wall_on":
					FxS.box_structure(root, Transform3D(Basis.looking_at(fwd, Vector3.UP), c + Vector3.UP * 1.5),
						Vector3(7.0, 5.0, 0.8), "ice", 1.0, 6.0, "wall")
				"ice_board_on":
					FxS.box_structure(root, Transform3D(Basis.looking_at(fwd, Vector3.UP), c),
						Vector3(4.0, 0.3, 2.4), "ice", 1.0, 9.0, "path")
				"ice_board_tilted":
					var bs := Basis.looking_at(fwd, Vector3.UP) * Basis(Vector3.RIGHT, 0.45)
					FxS.box_structure(root, Transform3D(bs, c + Vector3.UP * 0.3), Vector3(4.0, 0.3, 2.4), "ice", 1.0, 9.0, "path")
			await tick(90)
			await _b_end()


## Whole-map check of the ground itself: drop the body onto a grid of points, and bury it
## under each one to see the safety net bring it back. Works on any map.
func _b_drops() -> void:
	await reset("air", p.spawn)
	begin("map_drops_and_burials")
	var tested := 0
	var void_pts := 0
	var bad_drop := []
	var bad_bury := []
	var step := 30.0
	if "--drops-fine" in OS.get_cmdline_user_args():
		step = 12.0
	var x := -150.0
	while x <= 150.0:
		var z := -150.0
		while z <= 150.0:
			var top := _top_hit(x, z)
			if top.is_empty() or top.normal.y < 0.5:
				void_pts += 1
				z += step
				continue
			tested += 1
			var g: Vector3 = top.position
			# (a) drop from 6 m above: must come to rest on top, never below
			teleport(g + Vector3(0, 6.95, 0))
			var under := 0
			for i in 100:
				await tick()
				if under_map():
					under += 1
			# a steep spot can slide the body away; only judge "below" by the under-map test
			if under > 0:
				bad_drop.append("(%.0f,%.0f) under %d ticks, feet %.1f vs top %.1f" % [x, z, under, p.feet().y, g.y])
			# (b) buried 2.5 m under the surface: must be back above it within half a second
			teleport(g + Vector3(0, -2.5, 0))
			await tick(40)
			if under_map():
				bad_bury.append("(%.0f,%.0f) still under: feet %.1f vs top %.1f" % [x, z, p.feet().y, g.y])
			elif absf(p.global_position.x - x) < 1.5 and absf(p.global_position.z - z) < 1.5 and p.feet().y < g.y - 0.4:
				# Below the top but not flagged: either open air under a bridge or ledge (fine), or
				# a sealed pocket the tests cannot see. Tell them apart by trying to get away.
				var far := 0.0
				var start: Vector3 = p.global_position
				for k in 4:
					p.yaw = k * PI * 0.5
					press("move_forward")
					for i in 90:
						if i % 30 == 0:
							pulse("jump", 12)
						await tick()
					release("move_forward")
					far = maxf(far, start.distance_to(p.global_position))
					if far > 8.0:
						break
				if far <= 8.0:
					bad_bury.append("(%.0f,%.0f) sealed in: feet %.1f vs top %.1f, got %.1f m away" % [x, z, start.y - 0.9, g.y, far])
			# (c) thrown hard at the ground from just above: must not punch through
			teleport(g + Vector3(0, 2.0, 0))
			p.velocity = Vector3(12, -88, 5)
			under = 0
			for i in 40:
				await tick()
				if under_map():
					under += 1
			if under > 0:
				bad_drop.append("(%.0f,%.0f) punched through at 88 m/s" % [x, z])
			z += step
		x += step
	teleport(p.spawn)
	await tick(5)
	tr_under = 0
	tr_shove = 0.0
	if not bad_drop.is_empty():
		all_flags.append("builds/%s: %d drops ended under the map" % [sc, bad_drop.size()])
	if not bad_bury.is_empty():
		all_flags.append("builds/%s: %d burials not rescued" % [sc, bad_bury.size()])
	out({"points": tested, "no_ground": void_pts, "drops_under": bad_drop.size(), "burials_not_rescued": bad_bury.size(),
		"first_bad": (bad_drop + bad_bury).slice(0, 6)})


## Options: --builds-parts=drops,respawn,foreign,discs,kits,fuzz (default: all)
##          --builds-site=<flat|slope|wall|edge|overhang|slot>   --builds-quick (one fuzz seed)
##          --builds-fuzz-els=earth,ice (default: all five)
## Older switches still work: --builds-drops-only, --builds-foreign-only, --builds-fuzz-only.
func _t_builds() -> void:
	var args := OS.get_cmdline_user_args()
	var parts := ["drops", "respawn", "foreign", "discs", "kits", "fuzz"]
	var fuzz_els := ["earth", "ice", "water", "fire", "air"]
	var sites: Array = _sites().keys()
	var quick := "--builds-quick" in args
	for a in args:
		if a.begins_with("--builds-parts="):
			parts = Array(a.substr(15).split(","))
		if a.begins_with("--builds-fuzz-els="):
			fuzz_els = Array(a.substr(18).split(","))
		if a.begins_with("--builds-site="):
			sites = [a.substr(14)]
	if "--builds-drops-only" in args:
		parts = ["drops"]
	if "--builds-foreign-only" in args:
		parts = ["foreign"]
	if "--builds-fuzz-only" in args:
		parts = ["fuzz"]
		fuzz_els = ["earth", "ice"]
	if "drops" in parts:
		await _b_drops()
	if "respawn" in parts:
		await _b_respawn()
	if "foreign" in parts:
		for site in sites:
			await _b_foreign(site)
	if "discs" in parts:
		for site in sites:
			await _b_discs(site)
	if "kits" in parts:
		for site in sites:
			await _b_earth(site)
			await _b_ice(site)
			await _b_water(site)
	if "fuzz" in parts:
		for site in sites:
			for el in fuzz_els:
				for sd in ([1] if quick else [1, 2, 3]):
					await _b_fuzz(el, site, 20.0, sd)
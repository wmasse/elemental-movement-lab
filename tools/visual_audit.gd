extends "res://scripts/dev/capture.gd"
## Visual audit: systematic screenshots from the PLAYER camera, for looking for rendering defects.
## Run windowed (headless draws nothing):
##   godot --path . -- --run=res://tools/visual_audit.gd --va=map,heroes --va-out=<folder> [--map=duskwater]
## Menus (home screen, then Play, then the pause menu):
##   godot --path . -- --home --run=res://tools/visual_audit.gd --va-out=<folder> --hometheme=a
## Tutorial prompt and finish card:
##   godot --path . -- --tutorial=earth --run=res://tools/visual_audit.gd --va=tutorial --va-out=<folder>
## Options after "--":
##   --va=<groups>        map heroes builds pickups trial hud skins tutorial spot   (comma separated)
##   --va-spot=x,y,z,yaw_deg,pitch_deg[,hero][;...]   the views of the "spot" group
##   --va-out=<folder>    where the PNGs go (default user://visual_audit)
##   --va-size=1600x900   window size; "full" = fullscreen at the display's size
##   --va-els=fire,water  only these heroes
##   --va-lite            fewer shots per hero (abilities held + ultimate loop only)
##   --va-tag=<text>      prefix for every file name
## The project window opens maximised, so the size is always set from here.

const Fx = preload("res://scripts/fx.gd")
const IceLook = preload("res://scripts/looks/ice_look.gd")
const Skins = preload("res://scripts/skins/skins.gd")
const ELS := ["earth", "ice", "air", "fire", "water"]
const KEYS := ["ability_1", "ability_2", "ability_3", "ability_4", "jump", "slide", "ultimate",
	"move_forward", "move_back", "move_left", "move_right"]

static var phase := 0

var out := "user://visual_audit"
var groups: Array = []
var els: Array = ELS
var lite := false
var tag := ""
var site := Vector3.ZERO
var keep_help_closed := true
var _hud


func arg(prefix: String, fallback: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with(prefix):
			return a.substr(prefix.length())
	return fallback


func _process(_d: float) -> void:
	if main == null or main.get("player") == null:
		return
	if _hud == null:
		for c in main.get_children():
			if c.get("help_until") != null:
				_hud = c
	if _hud != null and keep_help_closed:
		_hud.help_until = 0.0
		_hud.help_open = false


func snap(name: String) -> void:
	await shot("%s/%s%s.png" % [out, tag, name])


func release_all() -> void:
	for a in KEYS:
		if InputMap.has_action(a):
			Input.action_release(a)


func ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


## Freeze the body in the air (the camera still follows): for views from places with no floor.
func hang(on: bool) -> void:
	player().set_physics_process(not on)
	if on:
		player().velocity = Vector3.ZERO


func clear_builds() -> void:
	for c in player().structures_root.get_children():
		c.queue_free()
	player().end_abilities()


func place(pos: Vector3, yaw: float, pitch: float, settle := 0.35) -> void:
	release_all()
	teleport(pos)
	look(yaw, pitch)
	player().energy = player().max_energy
	player_camera()
	await wait(settle)


func ground_at(x: float, z: float):
	var hit: Dictionary = player().ray(Vector3(x, 400.0, z), Vector3(x, -300.0, z))
	return null if hit.is_empty() else hit.position


## Camera angles so the crosshair points from a body at `from` to `target`.
func aim(from: Vector3, target: Vector3) -> void:
	var d := (target - (from + Vector3(0, 0.7, 0))).normalized()
	look(atan2(-d.x, -d.z), clampf(asin(clampf(d.y, -1.0, 1.0)), -1.4, 1.3))


func key(k: Key, times := 1) -> void:
	for i in times:
		for down in [true, false]:
			var e := InputEventKey.new()
			e.keycode = k
			e.physical_keycode = k
			e.pressed = down
			Input.parse_input_event(e)
			await wait(0.06)
		await wait(0.12)


func run() -> void:
	out = arg("--va-out=", out)
	tag = arg("--va-tag=", "")
	lite = "--va-lite" in OS.get_cmdline_user_args()
	var g := arg("--va=", "")
	groups = Array(g.split(",")) if g != "" else []
	var e := arg("--va-els=", "")
	if e != "":
		els = Array(e.split(","))
	DirAccess.make_dir_recursive_absolute(out)
	var size := arg("--va-size=", "1600x900").split("x")
	if size[0] == "full":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_size(Vector2i(int(size[0]), int(size[1])))
		DisplayServer.window_set_position(Vector2i(20, 40))
	await wait(0.5)
	print("VA viewport ", get_viewport().get_visible_rect().size)

	if main.get_node_or_null("Home") != null:
		await g_home()
		return
	if phase == 1:
		await g_game_menu()
		finish()
		return

	await wait(1.0)
	site = _find_site()
	print("VA site ", site, " spawn ", player().spawn)
	if "tutorial" in groups:
		await g_tutorial()
	if "spot" in groups:
		await g_spot()
	if "map" in groups:
		await g_map()
	if "hud" in groups:
		await g_hud()
	if "trial" in groups:
		await g_trial()
	if "heroes" in groups:
		await g_heroes()
	if "builds" in groups:
		await g_builds()
	if "pickups" in groups:
		await g_pickups()
	if "skins" in groups:
		await g_skins()
	release_all()
	finish()


## The flattest open spot near the spawn point (same search as tools/interaction_grid.gd).
func _find_site() -> Vector3:
	var p = player()
	var origin: Vector3 = p.spawn
	var best := origin
	var best_score := INF
	for ring in 14:
		for k in 12:
			var ang := k * TAU / 12.0
			var c := origin + Vector3(cos(ang), 0, sin(ang)) * (ring * 7.0)
			var lo := INF
			var hi := -INF
			var ok := true
			for s in [Vector3.ZERO, Vector3(9, 0, 0), Vector3(-9, 0, 0), Vector3(0, 0, 9), Vector3(0, 0, -9),
					Vector3(5, 0, 5), Vector3(-5, 0, 5), Vector3(5, 0, -5), Vector3(-5, 0, -5),
					Vector3(0, 0, -16), Vector3(0, 0, 14)]:
				var top: Vector3 = c + s + Vector3.UP * 60.0
				var hit: Dictionary = p.ray(top, top + Vector3.DOWN * 140.0)
				if hit.is_empty() or hit.normal.y < 0.97 or top.y - hit.position.y < 40.0:
					ok = false
					break
				lo = minf(lo, hit.position.y)
				hi = maxf(hi, hit.position.y)
			if not ok:
				continue
			var score := (hi - lo) * 10.0 + ring
			if score < best_score:
				best_score = score
				var h: Dictionary = p.ray(c + Vector3.UP * 60.0, c + Vector3.DOWN * 80.0)
				best = h.position
		if best_score < 3.0:
			break
	return best


# ---------------------------------------------------------------- single views

## --va-spot=x,y,z,yaw_deg,pitch_deg[,el][;x,y,z,...]   the body hangs at each place
func g_spot() -> void:
	var i := 0
	for spec in arg("--va-spot=", "").split(";", false):
		var v := spec.split(",")
		if v.size() < 5:
			continue
		if v.size() > 5 and player().el_name != v[5]:
			player().set_element(v[5])
			await wait(0.8)
		hang(true)
		await place(Vector3(float(v[0]), float(v[1]), float(v[2])), deg_to_rad(float(v[3])), deg_to_rad(float(v[4])), 0.6)
		await snap("spot_%02d" % i)
		i += 1
	hang(false)


# ---------------------------------------------------------------- maps

func g_map() -> void:
	var p = player()
	var sp: Vector3 = p.spawn
	await place(sp, 0.0, -0.05, 0.6)
	for i in 4:
		look(i * PI * 0.5, -0.05)
		await wait(0.3)
		await snap("map_spawn_yaw%d" % i)
	look(0.0, 1.25)
	await wait(0.3)
	await snap("map_spawn_up")
	look(0.0, -1.2)
	await wait(0.3)
	await snap("map_spawn_down")

	# Along the course: in front of every second gate, looking at it and back the way we came.
	var pts: Array = main.mode.points if main.mode != null else []
	var nrm: Array = main.mode.normals if main.mode != null else []
	for i in range(0, pts.size(), 2):
		var at: Vector3 = pts[i] - nrm[i] * 14.0
		var g = ground_at(at.x, at.z)
		var on_ground: bool = g != null and absf(g.y - pts[i].y) < 12.0
		if on_ground:
			at = g + Vector3.UP * 1.0
		hang(not on_ground)
		await place(at, 0.0, 0.0, 0.1)
		aim(at, pts[i])
		await wait(0.35)
		await snap("map_gate%02d" % i)
		look(p.yaw + PI, 0.0)
		await wait(0.3)
		await snap("map_gate%02d_back" % i)
	hang(false)

	# From high up.
	hang(true)
	for h in [70.0, 160.0]:
		await place(sp + Vector3.UP * h, 0.0, -0.35, 0.3)
		for i in 4:
			look(i * PI * 0.5 + 0.4, -0.35 if h < 100.0 else -0.6)
			await wait(0.3)
			await snap("map_high%d_yaw%d" % [int(h), i])
	look(0.0, -1.4)
	await wait(0.3)
	await snap("map_high_down")
	hang(false)

	# Scan the ground: the lowest places and the far edges of the floor.
	var hits: Array = []
	for xi in range(-14, 15):
		for zi in range(-14, 15):
			var gg = ground_at(sp.x + xi * 20.0, sp.z + zi * 20.0)
			if gg != null:
				hits.append(gg)
	hits.sort_custom(func(a, b): return a.y < b.y)
	var low: Array = []
	for h in hits:
		var far := true
		for l in low:
			if Vector2(l.x - h.x, l.z - h.z).length() < 60.0:
				far = false
		if far:
			low.append(h)
		if low.size() >= 4:
			break
	for i in low.size():
		var at: Vector3 = low[i] + Vector3.UP * 1.0
		await place(at, 0.0, 0.1, 0.3)
		aim(at, Vector3(sp.x, at.y + 12.0, sp.z))
		await wait(0.35)
		await snap("map_low%d_in" % i)
		look(p.yaw + PI, 0.05)
		await wait(0.3)
		await snap("map_low%d_out" % i)
		look(p.yaw + PI * 0.5, 0.6)
		await wait(0.3)
		await snap("map_low%d_up" % i)
	for k in 8:
		var dir := Vector3(cos(k * TAU / 8.0), 0, sin(k * TAU / 8.0))
		var best = null
		var best_d := 0.0
		for h in hits:
			var rel: Vector3 = h - sp
			rel.y = 0.0
			if rel.length() > best_d and rel.normalized().dot(dir) > 0.93:
				best_d = rel.length()
				best = h
		if best == null:
			continue
		var at: Vector3 = best + Vector3.UP * 1.0
		await place(at, 0.0, 0.0, 0.3)
		aim(at, at + dir * 50.0 + Vector3.UP * 2.0)
		await wait(0.35)
		await snap("map_edge%d_out" % k)
		look(p.yaw + PI, 0.0)
		await wait(0.3)
		await snap("map_edge%d_in" % k)
	await place(sp, 0.0, -0.05, 0.2)


# ---------------------------------------------------------------- heroes

## A direction from the spawn point in which something tall is in rope range (for water).
func _anchor_view() -> Array:
	var p = player()
	for pitch in [0.35, 0.55, 0.2]:
		for k in 16:
			var yaw := k * TAU / 16.0
			var d := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch) * Vector3.FORWARD
			var from: Vector3 = p.spawn + Vector3.UP * 1.5
			var hit: Dictionary = p.ray(from, from + d * 42.0)
			if not hit.is_empty() and hit.position.distance_to(from) > 14.0:
				return [yaw, pitch]
	return [0.0, 0.3]


func _home_pos(el: String) -> Array:
	if el == "water":
		var v := _anchor_view()
		return [player().spawn + Vector3.UP * 0.2, v[0], v[1]]
	return [site + Vector3(0, 1.0, 6.0), 0.0, -0.2]


func g_heroes() -> void:
	var p = player()
	for el in els:
		p.set_element(el)
		p.infinite_energy = true
		await wait(0.9)
		var hp := _home_pos(el)
		var flat_pos: Vector3 = site + Vector3(0, 1.0, 6.0)
		if not lite:
			clear_builds()
			await place(flat_pos, 0.0, -0.15, 0.8)
			await snap("hero_%s_idle" % el)
			Input.action_press("move_forward")
			await wait(0.9)
			await snap("hero_%s_run" % el)
			Input.action_press("slide")
			await wait(0.35)
			await snap("hero_%s_slide" % el)
			release_all()
			await place(flat_pos + Vector3(0, 0, -14), 0.0, -0.15, 0.3)
			Input.action_press("move_back")
			await wait(0.8)
			await snap("hero_%s_runback" % el)
			release_all()
			await place(flat_pos, 0.0, -0.15, 0.3)
			await tap("jump", 0.1)
			await wait(0.25)
			await snap("hero_%s_air" % el)
			await wait(0.45)
			await snap("hero_%s_fall" % el)
		for a in ([1, 2, 3, 4] if el == "ice" else [1, 2, 3]):
			var act := "ability_%d" % a
			clear_builds()
			await place(hp[0], hp[1], hp[2], 0.4)
			Input.action_press(act)
			if el == "ice" and a == 1:
				Input.action_press("move_forward")
			await wait(0.2)
			if not lite:
				await snap("hero_%s_a%d_0" % [el, a])
			await wait(0.5)
			await snap("hero_%s_a%d_1" % [el, a])
			release_all()
			await wait(0.6)
			if not lite:
				await snap("hero_%s_a%d_2after" % [el, a])
			# in the air
			clear_builds()
			await place(hp[0], hp[1], hp[2], 0.3)
			await tap("jump", 0.1)
			await wait(0.22)
			Input.action_press(act)
			await wait(0.25)
			if not lite:
				await snap("hero_%s_a%d_air0" % [el, a])
			await wait(0.5)
			await snap("hero_%s_a%d_air1" % [el, a])
			release_all()
			await wait(0.5)
		# the ultimate: start, loop, end, and what is left afterwards
		clear_builds()
		await place(flat_pos, 0.0, -0.1, 0.8)
		p.ult.charge = 100.0
		await wait(0.1)
		Input.action_press("ultimate")
		await wait(0.1)
		Input.action_release("ultimate")
		if not lite:
			await snap("hero_%s_ult_start0" % el)
			await wait(0.3)
			await snap("hero_%s_ult_start1" % el)
		await wait(1.1)
		await snap("hero_%s_ult_loop0" % el)
		Input.action_press("move_forward")
		if el == "ice":
			Input.action_press("ability_1")
		await wait(1.3)
		await snap("hero_%s_ult_loop1" % el)
		if p.ult.ult != null:
			p.ult.ult.time_left = 0.05
		await wait(0.12)
		await snap("hero_%s_ult_end0" % el)
		await wait(0.4)
		if not lite:
			await snap("hero_%s_ult_end1" % el)
		release_all()
		await wait(1.5)
		await snap("hero_%s_ult_end2" % el)
		await wait(4.0)
		if not lite:
			await snap("hero_%s_ult_after" % el)
		if p.ult.is_active():
			p.ult.end_ult(false)
		clear_builds()
		await wait(0.3)


# ---------------------------------------------------------------- builds

func _build(kind: String) -> Node:
	var root: Node3D = player().structures_root
	var o := site
	var up := Vector3.UP
	match kind:
		"pillar":
			var s = Fx.box_structure(root, Transform3D(Basis.IDENTITY, o - up * 3.0),
				Vector3(3.2, 6.0, 3.2), "earth", 150.0, -1.0, "pillar")
			Fx.rise(s, o + up * 3.0, 0.22)
			return s
		"ramp":
			var foot := o + Vector3(0, 0, 3.0)
			var bs := Basis.looking_at(Vector3.FORWARD, up) * Basis(Vector3.RIGHT, deg_to_rad(24.0))
			var slope: Vector3 = bs * Vector3.FORWARD
			var center := foot + slope * 5.0 - bs.y * 0.3 - up * 0.15
			var s = Fx.box_structure(root, Transform3D(bs, center - up * 3.0),
				Vector3(4.5, 0.6, 10.0), "earth", 150.0, -1.0, "ramp")
			Fx.rise(s, center, 0.18)
			return s
		"path":
			var head := o + Vector3(0, 0.06, 4.0)
			var chain = null
			var last = null
			for i in 4:
				var nh := head + Vector3.FORWARD * 2.0
				var bs := Basis.looking_at(Vector3.FORWARD, up)
				var center := (head + nh) * 0.5 - bs.y * 0.15
				chain = IceLook.path_next(chain, Transform3D(bs, nh), Transform3D(bs, center), 2.0, 0.1)
				last = Fx.box_structure(root, Transform3D(bs, center), Vector3(4.0, 0.3, 2.4), "ice", 1.0, 30.0, "path")
				IceLook.path_done()
				head = nh
			return last
		"wall":
			var bs := Basis.looking_at(Vector3.FORWARD, up)
			return Fx.box_structure(root, Transform3D(bs, o + up * 1.5), Vector3(7.0, 5.0, 0.8), "ice", 1.0, 30.0, "wall")
		"sheet":
			return Fx.disc_structure(root, o + up * 0.04, 7.0, 0.1, "ice", 30.0, "sheet")
		"frozen":
			var s = Fx.puddle(root, o)
			s.hit(0.0, "ice")
			return s
		"puddle":
			return Fx.puddle(root, o)
		"updraft":
			Fx.updraft(root, o)
			return root.get_child(root.get_child_count() - 1)
	return null


func _far_spot(target: Vector3, dist: float, up: float) -> Vector3:
	for k in 8:
		var dir := Vector3(sin(k * TAU / 8.0), 0, cos(k * TAU / 8.0))
		var pos := target + dir * dist + Vector3.UP * up
		var hit: Dictionary = player().ray(pos, target + Vector3.UP * 4.0)
		if hit.is_empty() or hit.position.distance_to(target) < 9.0:
			var under: Dictionary = player().ray(pos + Vector3.UP * 0.5, pos + Vector3.DOWN * 0.5)
			if under.is_empty():
				return pos
	return target + Vector3(0, up + 10.0, dist)


func g_builds() -> void:
	var p = player()
	p.set_element("earth")
	await wait(0.5)
	for kind in ["pillar", "ramp", "path", "wall", "sheet", "frozen", "puddle", "updraft"]:
		clear_builds()
		await ticks(3)
		hang(false)
		await place(site + Vector3(0, 1.0, 9.0), 0.0, -0.1, 0.1)
		var s = _build(kind)
		await wait(0.12)
		await snap("build_%s_rise" % kind)
		await wait(0.9)
		await snap("build_%s_close" % kind)
		await place(site + Vector3(0, 1.0, 4.2), 0.0, -0.45, 0.4)
		await snap("build_%s_verynear" % kind)
		var far := _far_spot(site, 60.0, 5.0)
		hang(true)
		await place(far, 0.0, 0.0, 0.1)
		aim(far, site + Vector3.UP * 2.0)
		await wait(0.4)
		await snap("build_%s_60m" % kind)
		if s != null and is_instance_valid(s) and s.has_method("destroy"):
			hang(false)
			await place(site + Vector3(0, 1.0, 9.0), 0.0, -0.1, 0.3)
			s.destroy(kind in ["path", "wall", "sheet", "frozen"])
			await wait(0.15)
			await snap("build_%s_break0" % kind)
			await wait(0.4)
			await snap("build_%s_break1" % kind)
	hang(false)
	clear_builds()


# ---------------------------------------------------------------- pickups

func g_pickups() -> void:
	var p = player()
	var pk = p.ult.pickups
	if pk == null or pk.items.is_empty():
		print("VA no pickups")
		return
	var seen := {}
	for it in pk.items:
		if seen.has(it.kind):
			continue
		seen[it.kind] = true
		var c: Vector3 = it.pos
		hang(true)
		for d in [7.0, 60.0]:
			var at := _far_spot(c - Vector3.UP * 3.0, d, 3.5 if d < 10.0 else 8.0)
			await place(at, 0.0, 0.0, 0.1)
			aim(at, c)
			await wait(0.4)
			await snap("pickup_%s_%dm" % [it.kind, int(d)])
		# taken: the ghost that regrows
		var at2 := _far_spot(c - Vector3.UP * 3.0, 7.0, 3.5)
		it.left = pk.respawn[it.kind] * 0.5
		await place(at2, 0.0, 0.0, 0.1)
		aim(at2, c)
		await wait(0.4)
		await snap("pickup_%s_ghost" % it.kind)
		it.left = 0.0
		# flying through it
		hang(false)
		teleport(c + Vector3(0, 0.5, 12))
		look(0.0, 0.0)
		await get_tree().physics_frame
		for k in 50:
			p.velocity = Vector3(0, 0, -28)
			await get_tree().physics_frame
			if it.left > 0.0:
				break
		await snap("pickup_%s_collect0" % it.kind)
		await wait(0.12)
		await snap("pickup_%s_collect1" % it.kind)
		await wait(0.6)
		await snap("pickup_%s_collect2" % it.kind)
	hang(false)
	pk.reset_all()


# ---------------------------------------------------------------- time trial

func _cross_gates(pause_at: Array, label: String, slow := 0.0) -> void:
	var mode = main.mode
	var p = player()
	var guard := 0
	while mode.state == mode.RUNNING and guard < 200:
		guard += 1
		var gi: int = mode.next_gate()
		var c: Vector3 = mode.points[gi]
		var n: Vector3 = mode.normals[gi]
		teleport(c - n * 3.0)
		look(atan2(-n.x, -n.z), 0.0)
		await ticks(2)
		teleport(c + n * 3.0)
		await ticks(2)
		if slow > 0.0:
			await wait(slow)
		if guard in pause_at:
			await wait(0.25)
			await snap("trial_%s_split%d" % [label, guard])


func g_trial() -> void:
	var mode = main.mode
	var p = player()
	if mode == null:
		return
	p.set_element("air")
	p.infinite_energy = false
	await wait(0.6)
	for run_i in 3:
		hang(false)
		var label: String = ["first", "practice", "slower"][run_i]
		p.infinite_energy = run_i == 1
		mode.restart()
		await wait(0.8)
		if run_i == 0:
			await snap("trial_start")
		Input.action_press("move_forward")
		var t := 0.0
		while mode.state != mode.RUNNING and t < 5.0:
			await get_tree().physics_frame
			t += 1.0 / 60.0
		await wait(0.15)
		if run_i == 0:
			await snap("trial_go")
		release_all()
		hang(true)
		await _cross_gates([1, 2] if run_i == 0 else [1], label, 0.0 if run_i < 2 else 0.12)
		hang(false)
		await wait(0.35)
		await snap("trial_%s_finish0" % label)
		await wait(1.0)
		await snap("trial_%s_finish1" % label)
		if run_i == 0:
			await wait(2.5)
			await snap("trial_%s_finish2" % label)
	p.infinite_energy = false
	mode.restart()
	await wait(0.4)


# ---------------------------------------------------------------- HUD

func g_hud() -> void:
	var p = player()
	keep_help_closed = false
	for el in els:
		p.set_element(el)
		await place(p.spawn, 0.0, -0.1, 0.2)
		await wait(0.3)
		if _hud != null:
			_hud.help_open = true
		p.ult.charge = 63.0
		await wait(1.2)
		await snap("hud_help_%s" % el)
	p.ult.charge = 100.0
	await wait(0.8)
	await snap("hud_help_ultready")
	if _hud != null:
		_hud.help_open = false
		_hud.help_until = 0.0
	keep_help_closed = true
	await wait(0.8)
	await snap("hud_plain_ultready")
	p.ult.charge = 20.0


# ---------------------------------------------------------------- skins

func g_skins() -> void:
	var p = player()
	var keeper = main.get_node_or_null("Skins")
	if keeper == null:
		print("VA no skin keeper")
		return
	for el in els:
		var n: int = Skins.list(el).size()
		for i in n:
			keeper._forced = i
			p.set_element(el)
			p.infinite_energy = true
			clear_builds()
			await place(site + Vector3(0, 1.0, 6.0), 0.0, -0.15, 1.3)
			await snap("skin_%s_%d_back" % [el, i])
			# the same hero from the front (detached camera: the player camera never sees the face)
			var pp: Vector3 = p.global_position
			free_camera(pp + Vector3(1.2, 0.5, -3.4), pp + Vector3(0, 0.1, 0), 50.0)
			await wait(0.15)
			await snap("skin_%s_%d_front" % [el, i])
			player_camera()
			Input.action_press("move_forward")
			await wait(0.8)
			await snap("skin_%s_%d_run" % [el, i])
			Input.action_press("ability_1")
			await wait(0.5)
			await snap("skin_%s_%d_a1" % [el, i])
			release_all()
			await wait(0.4)
			p.ult.charge = 100.0
			await wait(0.1)
			await tap("ultimate", 0.1)
			await wait(1.0)
			await snap("skin_%s_%d_ult" % [el, i])
			if p.ult.is_active():
				p.ult.end_ult(false)
			await wait(0.5)
	keeper._forced = 0


# ---------------------------------------------------------------- tutorial

func g_tutorial() -> void:
	var t = main.get_node_or_null("Tutorial")
	if t == null:
		print("VA no tutorial running")
		return
	keep_help_closed = false
	await wait(1.5)
	var i := 0
	while not t.is_finished() and i < 30:
		await snap("tutorial_step%02d" % i)
		t._finish_step(i % 3 != 0)
		await wait(0.5)
		if t.at == i:      # a "done" step cheers first, then moves on by itself
			await snap("tutorial_step%02d_done" % i)
			var w := 0.0
			while t.at == i and w < 4.0:
				await wait(0.1)
				w += 0.1
		i += 1
	await wait(1.2)
	await snap("tutorial_card")
	await wait(1.5)
	await snap("tutorial_card_later")


# ---------------------------------------------------------------- menus

func home():
	return main.get_node_or_null("Home")


func focus_text() -> String:
	var f := get_viewport().gui_get_focus_owner()
	if f == null:
		return "<none>"
	return (f.text if f is Button and f.text != "" else String(f.name)) + " " + f.get_class()


func goto_item(label: String) -> bool:
	for tries in 24:
		var f := get_viewport().gui_get_focus_owner()
		if f is Button and f.text == label:
			return true
		await key(KEY_RIGHT if (tries % 5) != 4 and home().th["menu"] == "block" else KEY_DOWN)
	print("VA !! could not reach ", label, ", focus is ", focus_text())
	return false


func g_home() -> void:
	await wait(2.5)
	print("VA home focus=", focus_text())
	await snap("home_main")
	if await goto_item("HERO"):
		await key(KEY_ENTER)
		await wait(0.6)
		for i in 5:
			await wait(0.5)
			await snap("home_hero_%s" % home().element)
			await key(KEY_DOWN)
		await key(KEY_ESCAPE)
	if await goto_item("MAP"):
		await key(KEY_ENTER)
		await wait(0.5)
		await snap("home_map")
		await key(KEY_DOWN)
		await wait(0.3)
		await snap("home_map_2")
		await key(KEY_UP)
		await key(KEY_ESCAPE)
	if await goto_item("PLAY TOGETHER"):
		await key(KEY_ENTER)
		await wait(0.5)
		await snap("home_together")
		await key(KEY_ESCAPE)
	if await goto_item("SKINS"):
		await key(KEY_ENTER)
		await wait(0.6)
		for h in 5:
			var el: String = home().element
			for i in Skins.list(el).size():
				await wait(0.5)
				await snap("home_skin_%s_%d" % [el, i])
				await key(KEY_DOWN)
			# focus is on BACK now: down to "<", right to ">", enter = next hero
			await key(KEY_DOWN)
			await key(KEY_RIGHT)
			await key(KEY_ENTER)
			await wait(0.4)
		await key(KEY_ESCAPE)
		await wait(0.3)
		if home().page != "main" and home().page != "":
			await key(KEY_ESCAPE)
	if await goto_item("SETTINGS"):
		await key(KEY_ENTER)
		await wait(0.5)
		for tb in 4:
			await snap("home_settings_%d" % tb)
			await key(KEY_DOWN, 3)
			await snap("home_settings_%d_row3" % tb)
			await key(KEY_UP, 3)
			await key(KEY_RIGHT)
		await key(KEY_ESCAPE)
	if await goto_item("CONTROLS"):
		await key(KEY_ENTER)
		await wait(0.5)
		await snap("home_controls")
		await key(KEY_DOWN, 6)
		await snap("home_controls_down6")
		await key(KEY_DOWN, 14)
		await snap("home_controls_down20")
		await key(KEY_ESCAPE)
	if await goto_item("PLAY"):
		await snap("home_main_play_focus")
		phase = 1
		await key(KEY_ENTER)      # the scene reloads; run() starts again in the game
		return
	finish()


func g_game_menu() -> void:
	keep_help_closed = false
	await wait(2.5)
	await snap("game_start")
	await wait(8.0)
	await snap("game_after10s")
	await key(KEY_ESCAPE)
	await wait(0.4)
	await snap("pause")
	await key(KEY_DOWN)
	await snap("pause_focus2")
	await key(KEY_ENTER)
	await wait(0.4)
	for tb in 4:
		await snap("pause_settings_%d" % tb)
		await key(KEY_RIGHT)
	await key(KEY_ESCAPE)
	await key(KEY_DOWN)
	await key(KEY_ENTER)
	await wait(0.4)
	await snap("pause_controls")
	await key(KEY_DOWN, 8)
	await snap("pause_controls_down8")
	await key(KEY_ESCAPE)
	await key(KEY_ESCAPE)
	await wait(0.4)

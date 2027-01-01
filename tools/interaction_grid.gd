extends "res://scripts/dev/capture.gd"
## Element interaction grid. For every acting element A and every thing an element B can leave
## in the world, this builds B's piece on a flat spot of the real map, switches to A, and then
## walks / slides / lands on it and uses each of A's abilities at it, on it and from above it.
## Every step is written to <out>/grid.json (one record per step) and printed as a "GRID |" line.
##
## Headless (physics and script errors only):
##   godot --headless --path . -- --run=res://tools/interaction_grid.gd --nomode --nopickups
## Windowed (also saves two player-camera screenshots per ability step):
##   godot --path . --resolution 960x540 -- --run=res://tools/interaction_grid.gd --nomode --nopickups
## Options after "--":
##   --grid-out=<folder>      where grid.json and the screenshots go (default user://interaction_grid)
##   --grid-a=earth,fire      only these acting elements
##   --grid-b=pillar,puddle   only these targets (pillar ramp path wall sheet frozen updraft none puddle)
##   --grid-speed=3           run the game N times faster (same 1/60 s physics step)
##   --grid-stacks            only the stacked / timing scenarios (see _stacks())
##   --grid-nostacks          skip them
##   --grid-rules             only the agreed rules between elements (see _rules()): one PASS / FAIL
##                            row each, and when windowed a set of shots per rule (rule_<name>_<n>.png)
##   --grid-rule=melt,mud     ...only these
##   --grid-site=flat|slope|ledge   where on the map (default flat): "slope" is an open 12-25
##                            degree hillside, "ledge" a flat spot with a drop of 3 m or more
##                            6 m ahead (the side every step faces and moves toward)
##   --grid-ults              only the ultimates: each of the five (X) against every target, begun
##                            beside it ("ult_at") and standing on / in it ("ult_on"), plus each
##                            one cut short by a respawn, an element switch and a clear-builds.
##                            --grid-a picks the ultimates, --grid-b the targets. No --ultready needed.

const Fx = preload("res://scripts/fx.gd")
const IceLook = preload("res://scripts/looks/ice_look.gd")

const ELEMENTS := ["earth", "ice", "air", "fire", "water"]
# [element, kind]. "frozen" is a puddle that ice froze. Fire builds nothing: "none" checks that
# switching away from a burning fire kit leaves nothing behind.
const TARGETS := [
	["earth", "pillar"], ["earth", "ramp"],
	["ice", "path"], ["ice", "wall"], ["ice", "sheet"], ["ice", "frozen"],
	["air", "updraft"], ["fire", "none"], ["water", "puddle"],
	["water", "mud"], ["earth", "wetramp"],
]
# Per acting element: [step name, where the player starts: "near" / "on" / "above"].
const ACTIONS := {
	"earth": [["pillar_at", "near"], ["ramp_at", "near"], ["pillar_under", "on"], ["slam_onto", "above"]],
	"ice": [["path_through", "near"], ["wall_at", "near"], ["sheet_at", "near"], ["sheet_under", "on"], ["dash_at", "near"]],
	"air": [["dash_at", "near"], ["updraft_at", "near"], ["updraft_under", "on"], ["glide_onto", "above"], ["jumps_on", "on"]],
	"fire": [["blast_at", "near"], ["blast_feet", "on"], ["jet_at", "near"], ["hover_on", "on"], ["burn_at", "near"]],
	"water": [["swing_at", "near"], ["zip_at", "near"], ["geyser_on", "on"]],
}
const MOVES := [["walk", "near"], ["slide", "near"], ["land", "above"]]
const KEYS := ["ability_1", "ability_2", "ability_3", "ability_4", "jump", "slide",
	"move_forward", "move_back", "move_left", "move_right", "ultimate", "ult_guard"]
# Numbers on the player body an ultimate may change while it runs and must put back.
const BODY_TUNING := ["gravity", "run_speed", "jump_speed", "ground_accel", "ground_friction", "air_accel",
	"slide_friction", "ice_speed", "ice_accel", "ice_friction", "ice_carve", "earth_speed", "air_steer",
	"ground_steer", "steer_max_rate", "step_height", "terminal_speed", "max_energy", "energy_regen",
	"infinite_energy", "collision_layer", "collision_mask", "floor_snap_length", "cam_fov", "cam_arm"]
# Kit variables that are state (timers, flags, counters), not tuning.
const KIT_STATE := ["since_cast", "build_wait", "ride_wait", "dash_cd", "blast_cd", "jet_off", "mode_time",
	"since_fling", "ledge_y", "rope_len", "rope_target", "jumps_left", "mantle_left",
	"dash_wind", "wind_t", "draught", "fan_over", "wind_left", "storm_t", "water_left"]

var out_dir := "user://interaction_grid"
var only_a: Array = []
var only_b: Array = []
var only_rules: Array = []
var rule_fails := 0
var rule_shots := {}
var speed := 1
var headless := false
var trace := false          # --grid-trace: print the body's position whenever the safety net moves it
var site_kind := "flat"
var p
var site := Vector3.ZERO
var tg := {}
var records: Array = []
var _hud

# what is watched every physics tick while a step runs
var _watch := false
var _w := {}


func _ready() -> void:
	process_physics_priority = 1000   # after the player has moved
	super._ready()


func _process(_d: float) -> void:
	if _hud == null and main != null:
		for c in main.get_children():
			if c.get("help_until") != null:
				_hud = c
	if _hud != null:
		_hud.help_until = 0.0
		_hud.help_open = false


func _physics_process(_d: float) -> void:
	if not _watch or p == null:
		return
	var v: Vector3 = p.velocity
	var pos: Vector3 = p.global_position
	if is_nan(v.x) or is_nan(v.y) or is_nan(v.z) or is_nan(pos.x) or is_nan(pos.y) or is_nan(pos.z) \
			or is_inf(v.length()) or is_inf(pos.length()):
		_w.nan = true
		return
	_w.max_speed = maxf(_w.max_speed, v.length())
	_w.max_up = maxf(_w.max_up, v.y)
	_w.max_h = maxf(_w.max_h, pos.y - p.HALF_HEIGHT - site.y)
	_w.min_h = minf(_w.min_h, pos.y - p.HALF_HEIGHT - site.y)
	if p.is_on_floor() and not _w.surfaces.has(p.surface):
		_w.surfaces.append(p.surface)
	if trace and p.rescues != _w.get("r_seen", p.rescues):
		var where := ""
		for c in p.structures_root.get_children():
			if c is Node3D:
				where += " %s@%s" % [c.get("kind"), _r(c.global_position - site)]
		print("GRID TRACE | rescue #", p.rescues, " body at ", _r(pos - site), " yaw ", snappedf(p.yaw, 0.01),
			" pitch ", snappedf(p.pitch, 0.01), " pieces", where)
	_w["r_seen"] = p.rescues
	if p.under_ticks > 0:
		_w["under"] = int(_w.get("under", 0)) + 1
	if p.ult != null and p.ult.ult != null:
		_w["ult_ticks"] = int(_w.get("ult_ticks", 0)) + 1


func ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func release_all() -> void:
	for a in KEYS:
		if InputMap.has_action(a):
			Input.action_release(a)


func press(action: String, n := 2) -> void:
	Input.action_press(action)
	await ticks(n)
	Input.action_release(action)


# ---------------------------------------------------------------- setup

func run() -> void:
	var stacks_only := false
	var no_stacks := false
	var ults_only := false
	var rules_only := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--grid-out="):
			out_dir = a.substr(11)
		elif a.begins_with("--grid-a="):
			only_a = Array(a.substr(9).split(","))
		elif a.begins_with("--grid-b="):
			only_b = Array(a.substr(9).split(","))
		elif a.begins_with("--grid-speed="):
			speed = maxi(1, int(a.substr(13)))
		elif a == "--grid-trace":
			trace = true
		elif a == "--grid-stacks":
			stacks_only = true
		elif a == "--grid-nostacks":
			no_stacks = true
		elif a == "--grid-rules":
			rules_only = true
		elif a.begins_with("--grid-rule="):
			rules_only = true
			only_rules = Array(a.substr(12).split(","))
		elif a == "--grid-ults":
			ults_only = true
		elif a.begins_with("--grid-site="):
			site_kind = a.substr(12)
	headless = DisplayServer.get_name() == "headless"
	DirAccess.make_dir_recursive_absolute(out_dir)
	Engine.physics_ticks_per_second = 60 * speed
	Engine.time_scale = float(speed)
	Engine.max_physics_steps_per_frame = 8 * speed
	p = player()
	await ticks(40)
	site = _find_site() if site_kind == "flat" else _find_rough_site(site_kind)
	print("GRID | site ", site, " (", site_kind, ") ground 6 m ahead ", snappedf(_ground(site.x, site.z - 6.0) - site.y, 0.01),
		", 6 m behind ", snappedf(_ground(site.x, site.z + 6.0) - site.y, 0.01))

	if rules_only:
		await _rules()
		_save()
		release_all()
		print("GRID | rules done, ", rule_fails, " failed")
		finish()
		return
	if ults_only:
		await _ults()
		_save()
		release_all()
		print("GRID | done, ", records.size(), " records")
		finish()
		return
	if not stacks_only:
		for t in TARGETS:
			if not only_b.is_empty() and not t[1] in only_b:
				continue
			for a in ELEMENTS:
				if not only_a.is_empty() and not a in only_a:
					continue
				await _case(a, t)
				_save()
	if not no_stacks:
		await _stacks()
		_save()
	release_all()
	print("GRID | done, ", records.size(), " records")
	finish()


## The flattest open spot near the spawn point: ground within 0.2 m over a 9 m radius, open sky.
func _find_site() -> Vector3:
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


## A slope or a ledge near the spawn point (see --grid-site). Every step faces -Z: the slope
## may run any way, the ledge's drop is on the -Z side. Falls back to the flat site.
func _find_rough_site(kind: String) -> Vector3:
	var origin: Vector3 = p.spawn
	for ring in range(1, 40):
		for k in 16:
			var ang := k * TAU / 16.0
			var c := origin + Vector3(cos(ang), 0, sin(ang)) * (ring * 5.0)
			var hit: Dictionary = p.ray(c + Vector3.UP * 60.0, c + Vector3.DOWN * 80.0)
			if hit.is_empty() or hit.collider.is_in_group("structure") or c.y + 60.0 - hit.position.y < 30.0:
				continue
			var ok := true
			if kind == "slope":
				for s in [Vector3.ZERO, Vector3(5, 0, 0), Vector3(-5, 0, 0), Vector3(0, 0, 6), Vector3(0, 0, -6)]:
					var h2: Dictionary = p.ray(c + s + Vector3.UP * 60.0, c + s + Vector3.DOWN * 80.0)
					if h2.is_empty() or h2.normal.y > 0.978 or h2.normal.y < 0.9:
						ok = false
			else:
				for s in [Vector3.ZERO, Vector3(3, 0, 0), Vector3(-3, 0, 0), Vector3(0, 0, 6), Vector3(0, 0, 3)]:
					var h3: Dictionary = p.ray(c + s + Vector3.UP * 60.0, c + s + Vector3.DOWN * 80.0)
					if h3.is_empty() or h3.normal.y < 0.97 or absf(h3.position.y - hit.position.y) > 0.4:
						ok = false
				var far: Dictionary = p.ray(c + Vector3(0, 60, -6), c + Vector3(0, -80, -6))
				if not far.is_empty() and far.position.y > hit.position.y - 3.0:
					ok = false
			# the run-up side (walk and slide start up to 10 m behind) must be open ground too,
			# not a rock or the far edge of a deck
			for back in [8.0, 10.0, 12.0]:
				var hb: Dictionary = p.ray(c + Vector3(0, 60, back), c + Vector3(0, -80, back))
				if hb.is_empty() or absf(hb.position.y - hit.position.y) > (6.0 if kind == "slope" else 0.6):
					ok = false
			if ok:
				return hit.position
	print("GRID | no ", kind, " site found: using the flat one")
	return _find_site()


func _ground(x: float, z: float) -> float:
	var hit: Dictionary = p.ray(Vector3(x, site.y + 30.0, z), Vector3(x, site.y - 30.0, z))
	return site.y if hit.is_empty() else float(hit.position.y)


func _clear() -> void:
	release_all()
	for c in p.structures_root.get_children():
		c.queue_free()
	p.end_abilities()
	await ticks(3)


func _put(pos: Vector3, yaw: float, pitch: float) -> void:
	p.end_abilities()
	p.global_position = pos
	p.velocity = Vector3.ZERO
	p.yaw = yaw
	p.pitch = pitch
	p.energy = p.max_energy
	p.reset_physics_interpolation()


## Turn the camera so the crosshair ray (player.aim_ray) goes through `point`, then let the
## camera rig catch up (it turns on rendered frames, and the ray starts at the camera).
func _aim(point: Vector3) -> void:
	for i in 4:
		var rot := Basis(Vector3.UP, p.yaw) * Basis(Vector3.RIGHT, p.pitch)
		var start: Vector3 = p.global_position + Vector3(0, 0.7, 0) + rot * Vector3(0.7, 0.3, 0)
		var d := point - start
		if d.length() < 0.01:
			break
		d = d.normalized()
		p.yaw = atan2(-d.x, -d.z)
		p.pitch = clampf(asin(clampf(d.y, -1.0, 1.0)), -1.45, 1.3)
	await _settle_camera()


func _look_down() -> void:
	p.pitch = -1.25
	await _settle_camera()


func _settle_camera() -> void:
	for i in 3:
		await get_tree().process_frame
	await get_tree().physics_frame


## Build the target piece the way its kit does (same sizes, lifetimes, rise), facing -Z from the
## site. Fills `tg`: node, aim (point to aim abilities at), near / on (where the player stands).
func _build(t: Array) -> void:
	var root: Node3D = p.structures_root
	var o := site
	var up := Vector3.UP
	tg = {"el": t[0], "kind": t[1], "node": null, "aim": o, "high": o + up * 3.0,
		"near": o + Vector3(0, 0.95, 4.5), "on": o + up * 0.95}
	match t[1]:
		"pillar":
			var s = Fx.box_structure(root, Transform3D(Basis.IDENTITY, o - up * 3.0),
				Vector3(3.2, 6.0, 3.2), "earth", 150.0, -1.0, "pillar")
			Fx.rise(s, o + up * 3.0, 0.22)
			tg.node = s
			tg.aim = o + Vector3(0, 1.5, 1.6)
			tg.high = o + Vector3(0, 5.0, 1.6)
			tg.near = o + Vector3(0, 0.95, 5.6)
			tg.on = o + up * 6.95
		"ramp", "wetramp":
			var foot := o + Vector3(0, 0, 3.0)
			var bs := Basis.looking_at(Vector3.FORWARD, up) * Basis(Vector3.RIGHT, deg_to_rad(24.0))
			var slope: Vector3 = bs * Vector3.FORWARD
			var center := foot + slope * 5.0 - bs.y * 0.3 - up * 0.15
			var s = Fx.box_structure(root, Transform3D(bs, center - up * 3.0),
				Vector3(4.5, 0.6, 10.0), "earth", 150.0, -1.0, "ramp")
			Fx.rise(s, center, 0.18)
			tg.node = s
			tg.aim = foot + slope * 2.5
			tg.high = foot + slope * 9.0
			tg.near = foot + Vector3(0, 0.95, 2.5)
			tg.on = center + bs.y * 0.3 + up * 1.0
			if t[1] == "wetramp":
				s.soak(s.WET_TIME)
		"path":
			# four pieces, laid like ice.gd _extend() does on level ground
			var head := o + Vector3(0, 0.06, 4.0)
			var chain = null
			for i in 4:
				var nh := head + Vector3.FORWARD * 2.0
				var bs := Basis.looking_at(Vector3.FORWARD, up)
				var center := (head + nh) * 0.5 - bs.y * 0.15
				chain = IceLook.path_next(chain, Transform3D(bs, nh), Transform3D(bs, center), 2.0, 0.1)
				var s = Fx.box_structure(root, Transform3D(bs, center), Vector3(4.0, 0.3, 2.4), "ice", 1.0, 9.0, "path")
				IceLook.path_done()
				if i == 1:
					tg.node = s
				head = nh
			tg.aim = o + Vector3(0, 0.06, 1.0)
			tg.near = o + Vector3(0, 0.95, 5.5)
			tg.on = o + Vector3(0, 1.05, 1.0)
		"wall":
			var bs := Basis.looking_at(Vector3.FORWARD, up)
			tg.node = Fx.box_structure(root, Transform3D(bs, o + up * 1.5), Vector3(7.0, 5.0, 0.8), "ice", 1.0, 6.0, "wall")
			tg.aim = o + Vector3(0, 1.5, 0.4)
			tg.high = o + Vector3(0, 3.6, 0.4)
			tg.near = o + Vector3(0, 0.95, 4.4)
			tg.on = o + up * 4.95
		"sheet":
			tg.node = Fx.disc_structure(root, o + up * 0.04, 7.0, 0.1, "ice", 16.0, "sheet")
			tg.aim = o + Vector3(0, 0.09, 5.0)
			tg.near = o + Vector3(0, 0.95, 9.0)
			tg.on = o + up * 1.05
		"frozen":
			var s = Fx.puddle(root, o)
			s.hit(0.0, "ice")
			tg.node = s
			tg.aim = o + Vector3(0, 0.06, 1.6)
			tg.near = o + Vector3(0, 0.95, 5.6)
			tg.on = o + up * 1.02
		"puddle", "mud":
			tg.node = Fx.puddle(root, o)
			if t[1] == "mud":
				tg.node.turn_to_mud()
			tg.aim = o + Vector3(0, 0.06, 1.6)
			tg.near = o + Vector3(0, 0.95, 5.6)
			tg.on = o + up * 1.02
		"updraft":
			Fx.updraft(root, o)
			tg.node = root.get_child(root.get_child_count() - 1)
			tg.aim = o
			tg.high = o + up * 6.0
			tg.near = o + Vector3(0, 0.95, 4.5)
			tg.on = o + up * 0.95
	await ticks(40)


func _state(n) -> String:
	if tg.get("kind", "") == "none" and n == null:
		return "none"
	if n == null or not is_instance_valid(n) or n.is_queued_for_deletion():
		return "gone"
	if n.get("dying") == null:
		return "updraft life=%.1f" % n.life
	if n.dying:
		return "dying"
	return "%s:%s hp=%d" % [n.element, n.kind, int(n.hp)]


func _builds() -> Dictionary:
	var d := {}
	for c in p.structures_root.get_children():
		if c.is_queued_for_deletion():
			continue
		var key := "air:updraft"
		if c.get("dying") != null:
			if c.dying:
				continue
			key = "%s:%s" % [c.element, c.kind]
		d[key] = int(d.get(key, 0)) + 1
	return d


func _inside() -> String:
	for h in p._overlaps(p.global_position):
		var c = h.collider
		if c != null and is_instance_valid(c) and c.is_in_group("structure") and not c.get("dying"):
			return "%s:%s" % [c.element, c.kind]
	return ""


func _shot_name(a: String, act: String, n: int) -> String:
	return "%s/%s__%s_%s__%s_%d.png" % [out_dir, a, tg.el, tg.kind, act, n]


func _shot(path: String) -> void:
	if headless:
		return
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(path)


# ---------------------------------------------------------------- one case

func _case(a: String, t: Array) -> void:
	print("GRID CASE | ", a, " on ", t[0], ":", t[1])
	await _clear()
	p.set_element("earth")      # the earth kit keeps no node of its own: a clean baseline
	await ticks(4)
	var before_main := _ids(main)
	var before_player := _ids(p)
	# Be element B first, then switch: a kit must not leave anything running when it is put away.
	_put(site + Vector3(0, 0.95, 8.0), 0.0, -0.25)
	p.set_element(t[0])
	await ticks(10)
	if t[1] == "none":
		Input.action_press("ability_1")
		await ticks(25)
		await press("ability_2")
		await ticks(6)
	p.set_element(a)
	release_all()
	await ticks(10)
	for step in MOVES + ACTIONS[a]:
		await _step(a, t, step[0], step[1])
	# What is still in the scene a few seconds after everything was cleared?
	await _clear()
	p.set_element("earth")
	await ticks(200)
	var left := _new_nodes(main, before_main) + _new_nodes(p, before_player)
	var rec := {"a": a, "b_el": t[0], "b_kind": t[1], "action": "leftovers", "left": left}
	records.append(rec)
	print("GRID | ", a, " | ", t[0], ":", t[1], " | leftovers | ", left)


func _ids(n: Node) -> Dictionary:
	var d := {}
	for c in n.get_children():
		d[c.get_instance_id()] = true
	return d


func _new_nodes(n: Node, before: Dictionary) -> Array:
	var res := []
	for c in n.get_children():
		if before.has(c.get_instance_id()) or c.is_queued_for_deletion():
			continue
		var sc = c.get_script()
		res.append("%s(%s)" % [c.name, sc.resource_path.get_file() if sc != null else c.get_class()])
	return res


func _step(a: String, t: Array, act: String, where: String) -> void:
	await _clear()
	await _build(t)
	var start: Vector3 = tg.near
	if where == "on":
		start = tg.on
	elif where == "above":
		start = tg.on + Vector3.UP * 7.0
	if where == "near" and site_kind != "flat":
		start.y = _ground(start.x, start.z) + 0.95
	_put(start, 0.0, -0.25)
	if where != "above":
		await ticks(8)
	var ult_pre := _ult_before() if act.begins_with("ult_") else {}
	var before := _state(tg.node)
	var builds0 := _builds()
	var rescues0: int = p.rescues
	_w = {"max_speed": 0.0, "max_up": 0.0, "max_h": -99.0, "min_h": 99.0, "nan": false, "surfaces": []}
	_watch = true
	var shots := act != "walk" and act != "slide" and act != "land" and not act.begins_with("ult_")
	await _do(a, act)
	if shots:
		await ticks(8)
		await _shot(_shot_name(a, act, 0))
		await ticks(34)
		await _shot(_shot_name(a, act, 1))
		await ticks(30)
	else:
		await ticks(20)
	release_all()
	await ticks(6)
	_watch = false
	var rec := {
		"a": a, "b_el": t[0], "b_kind": t[1], "action": act, "where": where,
		"before": before, "after": _state(tg.node),
		"builds_before": builds0, "builds_after": _builds(),
		"pos": _r(p.global_position - site), "vel": _r(p.velocity),
		"on_floor": p.is_on_floor(), "surface": p.surface, "surfaces": _w.surfaces,
		"max_speed": snappedf(_w.max_speed, 0.1), "max_up": snappedf(_w.max_up, 0.1),
		"max_h": snappedf(_w.max_h, 0.1), "min_h": snappedf(_w.min_h, 0.01),
		"nan": _w.nan, "rescues": p.rescues - rescues0, "inside": _inside(),
		"cast_at": _r(p.el.vis_target - site),      # where the kit says its last ability went
	}
	# Can the body still move? Back off and hop.
	var p0: Vector3 = p.global_position
	Input.action_press("move_back")
	await press("jump", 3)
	await ticks(32)
	Input.action_release("move_back")
	rec["stuck"] = p.global_position.distance_to(p0) < 0.4
	var flags := ""
	if act.begins_with("ult_"):
		rec.merge(_ult_after(ult_pre))
		flags += rec.ult_flags
	if rec.nan:
		flags += " NAN"
	if rec.stuck:
		flags += " STUCK"
	if rec.inside != "":
		flags += " INSIDE(" + rec.inside + ")"
	if (rec.min_h < -0.35 and site_kind == "flat" and not act.begins_with("ult_")) or int(_w.get("under", 0)) > 0:
		flags += " BELOW_GROUND"
	if rec.max_speed > 70.0:
		flags += " FAST"
	if rec.rescues > 0:
		flags += " rescues=%d" % rec.rescues
	rec["flags"] = flags.strip_edges()
	records.append(rec)
	print("GRID | %s | %s:%s | %s | %s -> %s | builds %s -> %s | surf %s%s | pos %s v %s maxv %.1f maxh %.1f cast %s |%s" % [
		a, t[0], t[1], act, before, rec.after, builds0, rec.builds_after, rec.surfaces,
		"" if rec.on_floor else " (air)", rec.pos, rec.vel, rec.max_speed, rec.max_h, rec.cast_at, flags])


func _r(v: Vector3) -> Array:
	return [snappedf(v.x, 0.01), snappedf(v.y, 0.01), snappedf(v.z, 0.01)]


func _do(a: String, act: String) -> void:
	match act:
		"walk":
			p.global_position += Vector3(0, 0, 2.0)
			if site_kind != "flat":
				p.global_position.y = _ground(p.global_position.x, p.global_position.z) + 0.95
			Input.action_press("move_forward")
			await ticks(150)
		"slide":
			p.global_position += Vector3(0, 0, 4.0)
			if site_kind != "flat":
				p.global_position.y = _ground(p.global_position.x, p.global_position.z) + 0.95
			Input.action_press("move_forward")
			await ticks(40)
			Input.action_press("slide")
			await ticks(100)
		"land":
			await ticks(110)
		# ---- earth
		"pillar_at":
			await _aim(tg.aim)
			await press("ability_1")
		"ramp_at":
			await _aim(tg.aim)
			await press("ability_2")
		"pillar_under":
			await _look_down()
			await press("ability_1")
		"slam_onto":
			await ticks(3)
			await press("ability_3")
		# ---- ice
		"path_through":
			Input.action_press("move_forward")
			Input.action_press("ability_1")
			await ticks(45)
		"wall_at":
			await press("ability_2")
		"sheet_at":
			await _aim(tg.aim)
			await press("ability_4")
		"sheet_under":
			await _look_down()
			await press("ability_4")
		# ---- air
		"updraft_at":
			await _aim(tg.aim)
			await press("ability_3")
		"updraft_under":
			await _look_down()
			await press("ability_3")
		"glide_onto":
			await ticks(3)
			Input.action_press("ability_2")
		"jumps_on":
			for i in 3:
				await press("jump", 3)
				await ticks(12)
		# ---- fire
		"blast_at":
			await _aim(tg.aim)
			await press("ability_2")
		"blast_feet":
			await _look_down()
			await press("ability_2")
		"jet_at":
			await _aim(tg.aim)
			Input.action_press("ability_1")
		"hover_on":
			await press("jump", 3)
			await ticks(16)
			Input.action_press("jump")
		"burn_at":
			await _aim(tg.aim)
			await press("ability_3")
		# ---- water
		"swing_at":
			await _aim(tg.high)
			Input.action_press("ability_1")
		"zip_at":
			await _aim(tg.aim)
			Input.action_press("ability_2")
		"geyser_on":
			await press("ability_3")
		# ---- ultimates (see _ults())
		"ult_at", "ult_on", "ult_respawn", "ult_switch", "ult_clear":
			await _ult_drive(a, act)
		# ---- shared name: ice dash / air gust
		"dash_at":
			await _aim(tg.aim)
			if a == "ice":
				Input.action_press("move_forward")
				await press("ability_3")
			else:
				await press("ability_1")


func _save() -> void:
	var f := FileAccess.open(out_dir + "/grid.json", FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(records, "\t"))
		f.close()


# ---------------------------------------------------------------- stacked and timing scenarios

func _note(name: String, text: String) -> void:
	records.append({"a": "stack", "action": name, "note": text})
	print("GRID STACK | ", name, " | ", text)


func _cam_side(target: Vector3) -> void:
	if not headless:
		free_camera(target + Vector3(7.0, 4.0, 9.0), target, 60.0)


func _stacks() -> void:
	var root: Node3D = p.structures_root
	var o := site
	var up := Vector3.UP

	# 1. A puddle (and a rink, and an updraft) on top of a pillar that is then broken.
	print("GRID CASE | stack pillar_top")
	await _clear()
	p.set_element("earth")
	_put(o + Vector3(0, 0.95, 12.0), 0.0, 0.1)
	await _build(["earth", "pillar"])
	var pillar = tg.node
	var pud = Fx.puddle(root, o + up * 6.0)
	var rink = Fx.disc_structure(root, o + up * 6.04 + Vector3(0.0, 0.1, 0.0), 2.0, 0.1, "ice", 16.0, "sheet")
	await ticks(30)
	_cam_side(o + up * 5.0)
	await _shot(out_dir + "/stack_pillar_top_0.png")
	pillar.destroy(false)
	await ticks(90)
	await _shot(out_dir + "/stack_pillar_top_1.png")
	_note("pillar_top", "after the pillar broke: puddle %s, rink %s" % [_state(pud), _state(rink)])

	# 2. An ice path on an earth ramp, melted by a fire blast: where does the puddle go?
	print("GRID CASE | stack ramp_melt")
	await _clear()
	await _build(["earth", "ramp"])
	var ramp = tg.node
	var bs: Basis = ramp.global_transform.basis
	var on_ramp: Vector3 = ramp.global_position + bs.y * 0.45
	var piece = Fx.box_structure(root, Transform3D(bs, on_ramp), Vector3(4.0, 0.3, 2.4), "ice", 1.0, 9.0, "path")
	await ticks(20)
	Fx.damage_radius(get_tree(), on_ramp, 6.0, 60.0, "fire")
	await ticks(50)
	_cam_side(on_ramp)
	await _shot(out_dir + "/stack_ramp_melt.png")
	var found := "no puddle"
	for w in get_tree().get_nodes_in_group("water"):
		if not w.dying:
			found = "puddle at height %.2f above the ramp surface under it, tilt %.2f" % [
				w.global_position.y - on_ramp.y, w.global_transform.basis.y.angle_to(bs.y)]
	_note("ramp_melt", "ice piece %s, ramp %s, %s" % [_state(piece), _state(ramp), found])

	# 3. Freeze against expiry: a puddle frozen in its last tick, in the tick it expires, and
	#    while it is already drying up.
	print("GRID CASE | stack freeze_expiry")
	for lead in [3, 1, 0, -1, -6]:
		await _clear()
		var s = Fx.puddle(root, o)
		await ticks(5)
		s.age = s.lifetime - lead / 60.0 - 0.001
		if lead < 0:
			await ticks(-lead)     # it has expired and is shrinking away
		Fx.damage_radius(get_tree(), o, 7.0, 0.0, "ice")
		var st0 := _state(s)
		await ticks(3)
		var st1 := _state(s)
		await ticks(40)
		_note("freeze_expiry lead=%d" % lead, "right after the freeze: %s; 3 ticks on: %s; 0.7 s on: %s; pieces %s" % [
			st0, st1, _state(s), _builds()])
	# ... and the other way round: boiled in the tick it freezes.
	await _clear()
	var s2 = Fx.puddle(root, o)
	await ticks(5)
	Fx.damage_radius(get_tree(), o, 7.0, 0.0, "ice")
	Fx.damage_radius(get_tree(), o, 6.0, 60.0, "fire")
	await ticks(40)
	_note("freeze_then_fire", "frozen and blasted in one tick: %s; pieces %s" % [_state(s2), _builds()])
	await _clear()
	s2 = Fx.puddle(root, o)
	await ticks(5)
	Fx.damage_radius(get_tree(), o, 6.0, 60.0, "fire")
	Fx.damage_radius(get_tree(), o, 7.0, 0.0, "ice")
	await ticks(40)
	_note("fire_then_freeze", "blasted and frozen in one tick: %s; pieces %s" % [_state(s2), _builds()])

	# 4. Earth pieces broken right after they are built (their build effect is still running).
	print("GRID CASE | stack early_break")
	for kind in ["ramp", "pillar"]:
		for delay in [0, 2, 8, 20]:
			await _clear()
			_put(o + Vector3(0, 0.95, 12.0), 0.0, 0.0)
			var before := _ids(main)
			# _build() waits 40 ticks; here the piece must break sooner, so build it inline
			var s
			if kind == "ramp":
				var rb := Basis.looking_at(Vector3.FORWARD, up) * Basis(Vector3.RIGHT, deg_to_rad(24.0))
				s = Fx.box_structure(root, Transform3D(rb, o + up * 1.0 - up * 3.0), Vector3(4.5, 0.6, 10.0), "earth", 150.0, -1.0, "ramp")
				Fx.rise(s, o + up * 1.0, 0.18)
			else:
				s = Fx.box_structure(root, Transform3D(Basis.IDENTITY, o - up * 3.0), Vector3(3.2, 6.0, 3.2), "earth", 150.0, -1.0, "pillar")
				Fx.rise(s, o + up * 3.0, 0.22)
			await ticks(delay)
			if delay == 0:
				s.queue_free()      # cleared in the tick it was built (restart, clear builds)
			else:
				s.destroy(false)
			await ticks(120)
			_note("early_break %s +%d" % [kind, delay], "left in scene: %s" % [_new_nodes(main, before)])

	# 5. A rink cast over a puddle, and a second rink over the first: do the layers fight?
	print("GRID CASE | stack rink_over_puddle")
	await _clear()
	p.set_element("ice")
	_put(o + Vector3(0, 0.95, 6.0), 0.0, -0.25)
	Fx.puddle(root, o)
	await ticks(40)
	await _aim(o)
	await press("ability_4")
	await ticks(60)
	player_camera()
	await _shot(out_dir + "/stack_rink_over_puddle.png")
	_note("rink_over_puddle", "pieces %s" % [_builds()])
	p.energy = p.max_energy
	await press("ability_4")
	await ticks(60)
	await _shot(out_dir + "/stack_rink_over_rink.png")
	_note("rink_over_rink", "pieces %s" % [_builds()])

	# 6. Geyser on ice, then freeze it, then melt the lot.
	print("GRID CASE | stack geyser_on_ice")
	await _clear()
	p.set_element("water")
	Fx.disc_structure(root, o + up * 0.04, 7.0, 0.1, "ice", 16.0, "sheet")
	_put(o + up * 1.05, 0.0, -0.25)
	await ticks(20)
	await press("ability_3")
	await ticks(90)
	_note("geyser_on_ice", "pieces %s, standing on %s" % [_builds(), p.surface])
	await _shot(out_dir + "/stack_geyser_on_ice.png")
	Fx.damage_radius(get_tree(), o, 6.0, 60.0, "fire")
	await ticks(40)
	await _shot(out_dir + "/stack_geyser_on_ice_melted.png")
	_note("geyser_on_ice melted", "pieces %s" % [_builds()])

	# 7. Every kit put away in the middle of its held ability, ten times: nothing may pile up.
	print("GRID CASE | stack switch_mid_ability")
	await _clear()
	var base_main: int = main.get_child_count()
	var base_player: int = p.get_child_count()
	for round in 2:
		for e in ELEMENTS:
			_put(o + Vector3(0, 0.95, 6.0), 0.0, 0.3)
			p.set_element(e)
			await ticks(4)
			Input.action_press("ability_1")
			Input.action_press("move_forward")
			await ticks(20)
			await press("ability_3")
			await ticks(6)
			release_all()
	p.set_element("earth")
	await _clear()
	await ticks(240)
	_note("switch_mid_ability", "children of main %d -> %d, of the player %d -> %d" % [
		base_main, main.get_child_count(), base_player, p.get_child_count()])
	await _clear()


# ---------------------------------------------------------------- ultimates

## Every ultimate against every target: begun beside the piece and driven at / over / through
## it, and begun while standing on (or in) it. Then each one cut short three ways.
func _ults() -> void:
	p.ult.always_ready = true
	p.ult.charge = 100.0
	for u in ELEMENTS:
		if not only_a.is_empty() and not u in only_a:
			continue
		for t in TARGETS:
			if not only_b.is_empty() and not t[1] in only_b:
				continue
			print("GRID CASE | ult ", u, " on ", t[0], ":", t[1])
			await _clear()
			p.set_element("earth")
			await ticks(4)
			var before_main := _ids(main)
			var before_player := _ids(p)
			var orphans0 := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
			p.set_element(u)
			await ticks(6)
			for step in [["ult_at", "near"], ["ult_on", "on"]]:
				await _step(u, t, step[0], step[1])
			if t[1] == "pillar" or t[1] == "none":
				for cut in ["ult_respawn", "ult_switch", "ult_clear"]:
					p.set_element(u)
					await _step(u, t, cut, "near")
			await _clear()
			p.set_element("earth")
			await ticks(240)
			var left := _new_nodes(main, before_main) + _new_nodes(p, before_player)
			var orphans := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) - orphans0
			records.append({"a": u, "b_el": t[0], "b_kind": t[1], "action": "ult_leftovers", "left": left, "orphans": orphans})
			print("GRID | ult ", u, " | ", t[0], ":", t[1], " | leftovers | ", left, " | orphan nodes ", orphans)
			_save()


func _ult_before() -> Dictionary:
	var d := {"body": {}, "kit": {}, "el": p.el_name, "fov": p.cam.fov}
	for k in BODY_TUNING:
		d.body[k] = p.get(k)
	for prop in p.el.get_property_list():
		if prop.usage & PROPERTY_USAGE_SCRIPT_VARIABLE != 0:
			var v = p.el.get(prop.name)
			if v is float or v is int or v is bool:
				d.kit[prop.name] = v
	return d


## After an ultimate step: is it really over, and did it put everything back?
func _ult_after(pre: Dictionary) -> Dictionary:
	var f := ""
	var changed := []
	for k in pre.body:
		if p.get(k) != pre.body[k] and not (k == "run_speed" and pre.el != p.el_name):
			changed.append("%s %s -> %s" % [k, str(pre.body[k]), str(p.get(k))])
	# the kit's own numbers (its timers and flags are state, not tuning: see KIT_STATE)
	if pre.el == p.el_name:
		for k in pre.kit:
			if p.el.get(k) != pre.kit[k] and not k in KIT_STATE and not k.begins_with("_"):
				changed.append("kit.%s %s -> %s" % [k, str(pre.kit[k]), str(p.el.get(k))])
	var active: bool = p.ult.ult != null
	var lingering: int = p.ult._linger.size()
	if active:
		f += " ULT_STILL_ON"
	if lingering > 0:
		f += " LINGERING=%d" % lingering
	if not changed.is_empty():
		f += " NOT_RESTORED(" + ", ".join(changed) + ")"
	if int(_w.get("ult_ticks", 0)) == 0:
		f += " ULT_NEVER_RAN"
	if int(_w.get("under", 0)) > 0:
		f += " UNDER_MAP_TICKS=%d" % int(_w.under)
	return {"ult_flags": f, "ult_ticks": int(_w.get("ult_ticks", 0)), "ult_changed": changed,
		"fov_after": snappedf(p.cam.fov, 0.1), "energy": snappedf(p.energy, 0.1)}


func _ult_wait_end(max_ticks: int) -> void:
	for i in max_ticks:
		if p.ult.ult == null and p.ult._linger.is_empty():
			return
		await ticks(1)


## Start the ultimate (X) and play it at the target the way a person would.
func _ult_drive(u: String, act: String) -> void:
	var on_it := act == "ult_on"
	if on_it and u == "fire":
		await _look_down()
	elif on_it:
		await _aim(tg.aim + Vector3(0, 0.5, -6.0))
	else:
		await _aim(tg.aim)
	await press("ultimate", 3)
	if act != "ult_at" and act != "ult_on":
		# cut short after three quarters of a second, in the middle of everything
		Input.action_press("move_forward")
		if u == "fire":
			await ticks(100)          # in the dive
		else:
			await ticks(45)
		await _shot(_shot_name(u, act, 0))
		match act:
			"ult_respawn":
				await press("respawn", 2)
			"ult_switch":
				p.set_element("air" if u != "air" else "earth")
			"ult_clear":
				await press("clear_builds", 2)
		await ticks(40)
		await _shot(_shot_name(u, act, 1))
		if act == "ult_clear":
			release_all()
			await _ult_wait_end(900)
		return
	match u:
		"earth":
			# surf at it and through it, brake, come about and ride back across the ridge
			await ticks(50)
			await _shot(_shot_name(u, act, 0))
			Input.action_press("move_back")
			await ticks(25)
			Input.action_release("move_back")
			p.yaw += PI
			await ticks(120)
			await _shot(_shot_name(u, act, 1))
			p.yaw += PI * 0.5
			await ticks(60)
			Input.action_press("jump")          # thrown off the crest as it ends
		"ice":
			# the run lays itself: skate through the target, loop back over it twice
			Input.action_press("move_forward")
			await ticks(45)
			await _shot(_shot_name(u, act, 0))
			for i in 3:
				p.yaw += PI * 0.75
				await ticks(70)
				if i == 0:
					await press("ability_3")    # dash on the run
				if i == 1:
					await _shot(_shot_name(u, act, 1))
		"air":
			Input.action_press("move_forward")
			await ticks(50)
			await press("ability_1")            # gust dash at / through it
			await ticks(20)
			await _shot(_shot_name(u, act, 0))
			Input.action_press("jump")          # rise
			await ticks(60)
			Input.action_release("jump")
			Input.action_release("move_forward")
			await _aim(tg.aim)
			Input.action_press("slide")         # sink back onto it
			await ticks(120)
			Input.action_release("slide")
			await _shot(_shot_name(u, act, 1))
			await press("ability_3")            # an updraft from inside the cyclone
			await ticks(30)
			for i in 4:
				await press("jump", 3)
				await ticks(10)
		"fire":
			# rise and hang, then dive at the piece
			await ticks(70)
			await _shot(_shot_name(u, act, 0))
			if on_it:
				await _look_down()
			else:
				await _aim(tg.aim)
			for i in 300:
				if p.ult.ult == null:
					break
				if i % 10 == 0 and not on_it:
					await _aim(tg.aim)
				else:
					await ticks(1)
			await ticks(6)
			await _shot(_shot_name(u, act, 1))
		"water":
			Input.action_press("move_forward")
			await ticks(80)
			Input.action_release("move_forward")
			await _shot(_shot_name(u, act, 0))
			Input.action_press("ult_guard")     # shield up, on / against the piece
			await ticks(50)
			await _shot(_shot_name(u, act, 1))
			Input.action_release("ult_guard")
			await _aim(tg.high)
			Input.action_press("ability_1")     # swing from it
			await ticks(70)
			Input.action_release("ability_1")
			await _aim(tg.aim)
			Input.action_press("ability_2")     # zip to it
			await ticks(60)
			Input.action_release("ability_2")
			Input.action_press("slide")         # down to the ground
			await ticks(60)
			Input.action_release("slide")
			await press("ability_3")            # geyser with the arms out
	await _ult_wait_end(900)
	release_all()


# ---------------------------------------------------------------- the rules between elements

const RULES := ["pillar", "ramp", "melt", "phoenix", "dry", "fan", "water", "drape", "recast", "mud", "douse", "support"]


func _rules() -> void:
	# (not exactly on a seam between ground blocks: a ray along a seam can slip through)
	site += Vector3(0.31, 0.0, 0.23)
	site.y = _ground(site.x, site.z)
	for r in RULES:
		if only_rules.is_empty() or r in only_rules:
			print("GRID CASE | rule ", r)
			await _clear()
			await call("_rule_" + r)
			player_camera()
			_save()


func _check(rule: String, what: String, ok: bool, detail: String) -> void:
	if not ok:
		rule_fails += 1
	records.append({"a": "rule", "action": rule, "what": what, "ok": ok, "note": detail})
	print("GRID RULE | %s | %s | %s | %s" % ["PASS" if ok else "FAIL", rule, what, detail])


## Picture number n of a rule, from `from` (relative to what it looks at).
func _rule_shot(rule: String, at: Vector3, from: Vector3, fov := 55.0) -> void:
	if headless:
		return
	var n: int = rule_shots.get(rule, 0)
	rule_shots[rule] = n + 1
	free_camera(at + from, at, fov)
	await get_tree().process_frame
	await get_tree().process_frame
	await _shot("%s/rule_%s_%d.png" % [out_dir, rule, n])
	player_camera()


func _alive(group: String, kind := "") -> Array:
	return get_tree().get_nodes_in_group(group).filter(func(s):
		return not s.is_queued_for_deletion() and s.get("dying") != true and (kind == "" or s.kind == kind))


func _stand(el: String, back: float) -> void:
	p.set_element(el)
	var z := site.z + back
	_put(Vector3(site.x, _ground(site.x, z) + 0.95, z), 0.0, -0.2)
	await ticks(14)
	p.energy = p.max_energy


func _wall() -> Node3D:
	var w = Fx.box_structure(p.structures_root, Transform3D(Basis.IDENTITY, site + Vector3.UP * 1.5),
		Vector3(7.0, 5.0, 0.8), "ice", 1.0, 30.0, "wall")
	return w


## How far the foot of a built rock is from the ground under it (0 = stands on it).
func _foot_gap(s: Node3D) -> float:
	var foot: Vector3 = s.global_position - s.global_transform.basis.y * s.size.y * 0.5
	if s.kind == "ramp":
		foot = s.global_transform * Vector3(0, s.size.y * 0.5, s.size.z * 0.5)
	var q := PhysicsRayQueryParameters3D.create(foot + Vector3.UP * 3.0, foot + Vector3.DOWN * 20.0, 1)
	q.exclude = [s.get_rid()]
	var hit: Dictionary = get_viewport().world_3d.direct_space_state.intersect_ray(q)
	return INF if hit.is_empty() else foot.y - hit.position.y


## a, b: rock through ice shatters it and stands on the ground.
func _rule_pillar() -> void:
	await _rock("pillar", "ability_1")


func _rule_ramp() -> void:
	await _rock("ramp", "ability_2")


func _rock(rule: String, action: String) -> void:
	for over in ["wall", "rink", "path"]:
		await _clear()
		await _stand("earth", 9.0)
		var ice: Array = []
		match over:
			"wall":
				ice = [_wall()]
			"rink":
				ice = [Fx.disc_structure(p.structures_root, site + Vector3.UP * 0.04, 7.0, 0.1, "ice", 30.0, "sheet")]
			"path":
				await _build(["ice", "path"])
				ice = [tg.node]
		await ticks(40)
		await _aim(site + Vector3.UP * (1.6 if over == "wall" else 0.1))
		if over != "path":
			await _rule_shot(rule, site + Vector3.UP * 1.5, Vector3(9, 4, 9))
		await press(action)
		await ticks(4)
		if over == "wall":
			await _rule_shot(rule, site + Vector3.UP * 1.5, Vector3(9, 4, 9))
		await ticks(40)
		if over != "path":
			await _rule_shot(rule, site + Vector3.UP * 1.5, Vector3(9, 4, 9))
		var rocks := _alive("earth", rule)
		var left := ice.filter(func(i): return is_instance_valid(i) and not i.dying).size()
		var gap := INF if rocks.is_empty() else _foot_gap(rocks[0])
		_check(rule, over, left == 0 and rocks.size() == 1 and absf(gap) < 0.5,
			"ice left %d, rocks %d, foot %.2f m from the ground" % [left, rocks.size(), gap])


## c: every flame melts.
func _rule_melt() -> void:
	# the jet along a rink: a track, not the whole rink
	var rink = await _rink(6.0)
	p.set_element("fire")
	_put(site + Vector3(0, 1.15, 6.0), 0.0, 0.0)
	await ticks(2)
	Input.action_press("ability_1")
	await ticks(36)
	release_all()
	await _rule_shot("melt", site, Vector3(5, 9, 9))
	await ticks(10)
	var left := _ice_left(rink)
	_check("melt", "jet across a rink", left > 0.3 and left < 0.97, "ice left %.2f" % left)
	# hover over one spot
	rink = await _rink(6.0)
	await _hover_hop(site + Vector3(0, 1.05, 0.0), "melt")
	left = _ice_left(rink)
	await _rule_shot("melt", site, Vector3(5, 9, 9))
	_check("melt", "hover on a rink", left < 0.995 and left > 0.3, "ice left %.2f, puddles %d" % [left, _alive("water").size()])
	# afterburner
	rink = await _rink(6.0)
	p.set_element("fire")
	_put(site + Vector3(0, 1.15, 5.0), 0.0, 0.0)
	await ticks(2)
	await press("ability_3")
	await ticks(50)
	left = _ice_left(rink)
	_check("melt", "afterburner across a rink", left < 0.97, "ice left %.2f" % left)
	# blast takes a bite
	rink = await _rink(6.0)
	await _stand("fire", 9.0)
	await _aim(site + Vector3(0, 0.05, 3.0))
	await press("ability_2")
	await ticks(30)
	left = _ice_left(rink)
	await _rule_shot("melt", site, Vector3(5, 9, 9))
	_check("melt", "blast on a rink", left < 0.97, "ice left %.2f" % left)
	# a puddle under the hover boils away
	await _clear()
	var pud = Fx.puddle(p.structures_root, site)
	await ticks(50)
	var hops := 0
	while hops < 6 and is_instance_valid(pud) and not pud.dying:
		await _hover_hop(site + Vector3(0, 1.0, 0.0), "melt" if hops == 0 else "")
		hops += 1
	_check("melt", "hover boils a puddle", hops < 4, "gone after %d hovers" % hops)
	# walls and paths
	for what in ["wall", "path"]:
		await _clear()
		await _build(["ice", what])
		hops = 0
		while hops < 6 and is_instance_valid(tg.node) and not tg.node.dying:
			await _hover_hop(tg.on, "")
			hops += 1
		_check("melt", "hover on a " + what, hops < 4, "gone after %d hovers" % hops)


## Jump, then hold jump: the hover as it is really used, for about half a second.
func _hover_hop(from: Vector3, rule: String) -> void:
	p.set_element("fire")
	_put(from, 0.0, 0.0)
	await ticks(6)
	await press("jump", 3)
	await ticks(14)
	Input.action_press("jump")
	await ticks(16)
	if rule != "":
		await _rule_shot(rule, site, Vector3(5, 5, 8))
	await ticks(14)
	Input.action_release("jump")


func _rink(_r0: float) -> Node3D:
	await _clear()
	var s = Fx.disc_structure(p.structures_root, site + Vector3.UP * 0.04, 7.0, 0.1, "ice", 30.0, "sheet")
	await ticks(50)
	return s


func _ice_left(rink) -> float:
	if not is_instance_valid(rink) or rink.dying:
		return 0.0
	return rink.Drape.left_of(rink.mesh_data, rink.mask) if not rink.mask.is_empty() else 1.0


func _phoenix_at(at: Vector3) -> void:
	p.ult.always_ready = true
	p.ult.charge = 100.0
	await _stand("fire", 11.0)
	await _aim(at)
	await press("ultimate", 3)
	await ticks(70)
	for i in 300:
		if p.ult.ult == null:
			break
		if i % 10 == 0:
			await _aim(at)
		else:
			await ticks(1)


func _rule_phoenix() -> void:
	var rink = await _rink(6.0)
	var far = Fx.puddle(p.structures_root, site + Vector3(8.5, 0, 0))
	await _rule_shot("phoenix", site, Vector3(8, 10, 14))
	await _phoenix_at(site)
	await ticks(12)
	await _rule_shot("phoenix", site, Vector3(8, 10, 14))
	await ticks(60)
	await _rule_shot("phoenix", site, Vector3(8, 10, 14))
	_check("phoenix", "dive into a rink", _ice_left(rink) < 0.2, "ice left %.2f" % _ice_left(rink))
	_check("phoenix", "puddle 8.5 m away", not is_instance_valid(far) or far.dying, _state(far))
	await _ult_wait_end(900)


## d: wind dries water.
func _rule_dry() -> void:
	await _clear()
	var pud = Fx.puddle(p.structures_root, site)
	await ticks(50)
	await _rule_shot("dry", site, Vector3(3, 4, 6))
	var passes := 0
	while passes < 8 and is_instance_valid(pud) and not pud.dying:
		await _stand("air", 4.0)
		await press("ability_1")
		await ticks(10)
		if passes == 0:
			await ticks(12)
			await _rule_shot("dry", site, Vector3(3, 4, 6))
		await ticks(20)
		passes += 1
		print("GRID | dash ", passes, " dry ", pud.dry if is_instance_valid(pud) else 1.0)
		p.el.dash_cd = 0.0
	_check("dry", "gusts over a puddle", passes >= 2 and passes <= 5, "gone after %d passes" % passes)
	await _clear()
	pud = Fx.puddle(p.structures_root, site)
	await ticks(50)
	Fx.updraft(p.structures_root, site)
	var t := 0
	while t < 400 and is_instance_valid(pud) and not pud.dying:
		await ticks(1)
		t += 1
		if t == 70:
			await _rule_shot("dry", site, Vector3(3, 4, 6))
	_check("dry", "updraft on a puddle", t > 30 and t < 400, "gone after %.2f s" % (t / 60.0))
	await ticks(30)
	# the Eye of the Storm, hovering over it
	await _clear()
	pud = Fx.puddle(p.structures_root, site)
	await ticks(50)
	p.ult.always_ready = true
	p.ult.charge = 100.0
	p.set_element("air")
	_put(site + Vector3.UP * 1.0, 0.0, 0.0)
	await ticks(4)
	await press("ultimate", 3)
	t = 0
	while t < 400 and is_instance_valid(pud) and not pud.dying:
		await ticks(1)
		t += 1
	_check("dry", "Eye of the Storm over a puddle", t > 30 and t < 400 and p.ult.ult != null, "gone after %.2f s" % (t / 60.0))
	p.ult.end_ult(false)
	await ticks(30)
	_check("dry", "no mud after wind", _alive("mud").is_empty(), "mud pieces %d" % _alive("mud").size())
	await _rule_shot("dry", site, Vector3(3, 4, 6))


## Gap between a piece and the ground under it, sampled over the whole piece: [lowest, highest, samples].
func _gaps(s: Node3D) -> Array:
	var space := get_viewport().world_3d.direct_space_state
	var lo := INF
	var hi := -INF
	var n := 0
	for i in 24:
		for k in range(1, 9):
			var ang := i * TAU / 24.0
			var at: Vector3 = s.global_transform * (Vector3(cos(ang), 0, sin(ang)) * s.size.x * 0.5 * k / 8.0)
			var q := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 4.0, at + Vector3.DOWN * 6.0, 1)
			q.hit_back_faces = false
			var skip: Array[RID] = []
			for g in _alive("ice") + _alive("water") + _alive("mud"):
				if g != s:
					skip.append(g.get_rid())
			q.exclude = skip
			q.from += Vector3(0.013, 0, 0.007)     # (not exactly along a seam between triangles)
			q.to += Vector3(0.013, 0, 0.007)
			var on: Dictionary = space.intersect_ray(q)
			if on.is_empty() or on.collider != s:
				continue
			q.exclude = skip + [s.get_rid()]
			var under: Dictionary = space.intersect_ray(q)
			var gap: float = 99.0 if under.is_empty() else on.position.y - under.position.y
			lo = minf(lo, gap)
			hi = maxf(hi, gap)
			n += 1
	return [lo, hi, n]


## e: rinks and puddles follow the ground, whatever it is.
func _rule_drape() -> void:
	var keep := site
	for where in ["flat", "slope", "ledge"]:
		site = _find_site() if where == "flat" else _find_rough_site(where)
		for what in ["sheet", "puddle"]:
			await _clear()
			_put(site + Vector3(0, 3, 12), 0.0, 0.0)
			# on a ledge, lay it so that part of it would hang over
			var at := site + (Vector3(0, 0, -1.5) if where == "ledge" else Vector3.ZERO)
			at.y = _ground(at.x, at.z)
			var s
			if what == "sheet":
				s = Fx.disc_structure(p.structures_root, at + Vector3.UP * 0.04, 7.0, 0.1, "ice", 30.0, "sheet")
			else:
				s = Fx.puddle(p.structures_root, at)
			await ticks(50)
			var g := _gaps(s)
			await _rule_shot("drape", at, Vector3(9, 5, 9) if what == "sheet" else Vector3(4, 2.5, 4))
			_check("drape", "%s on %s" % [what, where], g[2] > 20 and g[0] > -0.02 and g[1] < 0.35,
				"%.2f to %.2f m above the ground at %d points, tilt %.0f deg" % [g[0], g[1], g[2],
				rad_to_deg(s.global_transform.basis.y.angle_to(Vector3.UP))])
	site = keep


## f: one rink, renewed.
func _rule_recast() -> void:
	await _clear()
	await _stand("ice", 9.0)
	await _aim(site)
	await press("ability_4")
	await ticks(60)
	var first := _alive("ice", "sheet")
	if first.is_empty():
		_check("recast", "first cast", false, "no rink")
		return
	var s = first[0]
	Fx.heat(get_tree(), site + Vector3(2, 0.1, 0), site + Vector3(-2, 0.1, 0), 2.0, 2.0)
	s.age = 13.5
	await ticks(5)
	var before := _ice_left(s)
	await _rule_shot("recast", site, Vector3(6, 8, 10))
	p.energy = p.max_energy
	await _aim(site)
	await press("ability_4")
	await ticks(8)
	await _rule_shot("recast", site, Vector3(6, 8, 10))
	await ticks(40)
	await _rule_shot("recast", site, Vector3(6, 8, 10))
	var now := _alive("ice", "sheet")
	_check("recast", "same spot", now.size() == 1 and now[0] == s and s.age < 2.0 and _ice_left(s) > 0.99,
		"rinks %d at %s, age %.1f of %.0f s, ice %.2f -> %.2f" % [now.size(), now.map(func(r): return _r(r.global_position - site)),
		s.age, s.lifetime, before, _ice_left(s)])
	# half beside it: a second rink, and the first gives way where they overlap
	var side := site + Vector3(6.0, 0, 0)
	side.y = _ground(side.x, side.z)
	p.energy = p.max_energy
	await _aim(side)
	await press("ability_4")
	await ticks(60)
	await _rule_shot("recast", site + Vector3(3, 0, 0), Vector3(6, 10, 12))
	_check("recast", "overlapping", _alive("ice", "sheet").size() == 2 and _ice_left(s) < 0.95,
		"rinks %d, first keeps %.2f" % [_alive("ice", "sheet").size(), _ice_left(s)])


## g: water on earth is slick, and dries.
func _rule_mud() -> void:
	await _clear()
	var pud = Fx.puddle(p.structures_root, site)
	await ticks(50)
	await _rule_shot("mud", site, Vector3(3, 4, 6))
	pud.age = pud.lifetime - 0.02
	await ticks(6)
	var became: bool = is_instance_valid(pud) and pud.element == "mud"
	await ticks(40)
	await _rule_shot("mud", site, Vector3(3, 4, 6))
	_check("mud", "a dried puddle leaves mud", became, _state(pud))
	if became:
		p.set_element("earth")
		_put(site + Vector3.UP * 0.97, 0.0, 0.0)
		await ticks(10)
		_check("mud", "standing on it counts as mud", p.muddy, "surface %s" % p.surface)
		pud.age = pud.lifetime * 0.75
		await ticks(20)
		await _rule_shot("mud", site, Vector3(3, 4, 6))
		pud.age = pud.lifetime - 0.02
		await ticks(40)
		_check("mud", "it goes", _alive("mud").is_empty(), "left %d" % _alive("mud").size())
	# how far you slide on a wet pillar top against a dry one
	var slid := []
	for wet in [false, true]:
		await _clear()
		await _build(["earth", "pillar"])
		p.set_element("water")
		_put(tg.on, 0.0, 0.0)
		await ticks(20)
		if wet:
			await press("ability_3")       # the geyser throws you up and soaks the rock
			await ticks(20)
			await _rule_shot("mud", site + Vector3.UP * 5.0, Vector3(4, 4, 6))
			_put(tg.on, 0.0, 0.0)
			await ticks(20)
		if wet:
			for w in get_tree().get_nodes_in_group("water"):
				w.queue_free()          # the geyser's own puddle: this row is about the wet rock
			await ticks(3)
		p.velocity = Vector3(0, 0, -4.0)
		var z0: float = p.global_position.z
		await ticks(20)
		slid.append(z0 - p.global_position.z)
		if wet:
			_check("mud", "geyser wets built earth", tg.node.wet > 5.0, "wet %.1f s" % tg.node.wet)
			tg.node.wet = 1.0
			await ticks(70)
			_check("mud", "built earth dries", tg.node.wet == 0.0, "wet %.1f s" % tg.node.wet)
			await _rule_shot("mud", site + Vector3.UP * 5.0, Vector3(4, 4, 6))
	# a wet ramp beside a dry one, close up
	await _clear()
	await _build(["earth", "wetramp"])
	Fx.rise(Fx.box_structure(p.structures_root, tg.node.global_transform.translated(Vector3(5.5, -3.0, 0)),
		Vector3(4.5, 0.6, 10.0), "earth", 150.0, -1.0, "ramp"), tg.node.global_position + Vector3(5.5, 0, 0), 0.18)
	await ticks(60)
	await _rule_shot("mud", site + Vector3(2.7, 1.5, 0), Vector3(2, 5, 9))
	_check("mud", "let go at 4 m/s: no glide", slid[1] <= slid[0] * 1.02, "dry rock %.2f m, wet rock %.2f m" % slid)
	# the same moves on dry ground and on a field of mud
	var run := {}
	for mud in [false, true]:
		await _clear()
		if mud:
			Fx.disc_structure(p.structures_root, site + Vector3.UP * 0.03, 16.0, 0.06, "water", 60.0, "puddle").turn_to_mud()
		p.set_element("earth")
		_put(site + Vector3(0.7, 0.98, 10), 0.0, 0.0)
		await ticks(10)
		var got := {}
		Input.action_press("move_forward")
		var n := 0
		var off := 0
		while n < 90:
			await ticks(1)
			n += 1
			off += int(p.muddy != mud)
			if not got.has("start") and p.hv().length() > 5.0:
				got["start"] = n / 60.0
		got["top"] = p.hv().length()
		got["off"] = off
		# a quarter turn: how long until you go where you steer?
		Input.action_release("move_forward")
		Input.action_press("move_right")
		n = 0
		while n < 120 and p.hv().normalized().dot(Vector3.RIGHT) < 0.95:
			await ticks(1)
			n += 1
		got["turn"] = n / 60.0
		release_all()
		for how in ["coast", "push", "slide"]:
			_put(site + Vector3(0.7, 0.98, 12), 0.0, 0.0)
			await ticks(10)
			p.velocity = Vector3(0, 0, -14.0)
			if how != "coast":
				Input.action_press("move_forward")
			if how == "slide":
				Input.action_press("slide")
			await ticks(36)
			got[how] = p.hv().length()
			got["muddy"] = p.muddy
			release_all()
		run[mud] = got
	var d: Dictionary = run[false]
	var m: Dictionary = run[true]
	_check("mud", "top speed", m.muddy and m.top / d.top > 0.68 and m.top / d.top < 0.77, "dry %.1f m/s, mud %.1f m/s; ticks on the wrong ground %d / %d" % [d.top, m.top, d.off, m.off])
	_check("mud", "slow to start and to turn", m.start > d.start * 1.5 and m.turn > d.turn * 1.5,
		"to 5 m/s: dry %.2f s, mud %.2f s; quarter turn: dry %.2f s, mud %.2f s" % [d.start, m.get("start", 9.0), d.turn, m.turn])
	_check("mud", "14 m/s dies faster", m.coast <= d.coast + 0.05 and m.push < d.push and m.slide < d.slide,
		"after 0.6 s: let go %.1f / %.1f, pushing on %.1f / %.1f, sliding %.1f / %.1f (dry / mud)" % [d.coast, m.coast, d.push, m.push, d.slide, m.slide])


## g: water puts out what burns.
func _rule_douse() -> void:
	await _clear()
	await _phoenix_at(site)
	await ticks(30)
	var marks := get_tree().get_nodes_in_group("burning").filter(func(n): return "out" in n)
	await _rule_shot("douse", site, Vector3(5, 7, 9))
	await _ult_wait_end(900)
	p.set_element("water")
	_put(site + Vector3.UP * 0.97, 0.0, 0.0)
	await ticks(14)
	await press("ability_3")
	await ticks(14)
	await _rule_shot("douse", site, Vector3(5, 7, 9))
	await ticks(60)
	await _rule_shot("douse", site, Vector3(5, 7, 9))
	var out := marks.filter(func(n): return not is_instance_valid(n) or n.out).size()
	_check("douse", "geyser on a scorch mark", marks.size() > 0 and out == marks.size(), "marks %d, out %d" % [marks.size(), out])


## h: no rink stays in the air.
func _rule_support() -> void:
	await _clear()
	await _build(["earth", "pillar"])
	var rink = Fx.disc_structure(p.structures_root, site + Vector3.UP * 6.04, 7.0, 0.1, "ice", 30.0, "sheet")
	await ticks(40)
	var g := _gaps(rink)
	_check("support", "rink on a pillar top ends at its edge", g[2] > 5 and g[1] < 0.35, "%.2f to %.2f m above the rock" % [g[0], g[1]])
	await _rule_shot("support", site + Vector3.UP * 4.0, Vector3(7, 5, 9))
	p.set_element("earth")
	_put(site + Vector3(4, 1, 12), 0.0, 0.0)
	tg.node.destroy(false)
	await ticks(5)
	await _rule_shot("support", site + Vector3.UP * 4.0, Vector3(7, 5, 9))
	await ticks(40)
	await _rule_shot("support", site + Vector3.UP * 4.0, Vector3(7, 5, 9))
	_check("support", "the pillar breaks", not is_instance_valid(rink) or rink.dying, _state(rink))
	# a rink on the ground does not care about a pillar beside it
	await _clear()
	await _build(["earth", "pillar"])
	var low = Fx.disc_structure(p.structures_root, site + Vector3(0, 0.04, 5.0), 7.0, 0.1, "ice", 30.0, "sheet")
	await ticks(20)
	tg.node.destroy(false)
	await ticks(40)
	_check("support", "rink on the ground beside it stays", is_instance_valid(low) and not low.dying, _state(low))
	# cleared (the C key) instead of broken
	await _clear()
	await _build(["earth", "pillar"])
	rink = Fx.disc_structure(p.structures_root, site + Vector3.UP * 6.04, 7.0, 0.1, "ice", 30.0, "sheet")
	await ticks(20)
	tg.node.queue_free()
	await ticks(40)
	_check("support", "the pillar is cleared", not is_instance_valid(rink) or rink.dying, _state(rink))


## Water slows fire: every kind of water, what does not count, how long it lasts, what it costs.
func _rule_water() -> void:
	const Waters := preload("res://scripts/waters.gd")
	const Gusts := preload("res://scripts/gusts.gd")
	const Remote := preload("res://scripts/ultimates/remote.gd")
	var w: float = p.el.WATER_ON_FIRE if p.el_name == "fire" else 0.62
	p.set_element("fire")
	# a dry place well above any sea, then a puddle on it
	await _clear()
	await _build(["earth", "pillar"])
	p.set_element("fire")
	var top: Vector3 = tg.on
	_put(top, 0.0, 0.0)
	await ticks(40)
	var dry: float = p.el.draught
	tg.node.soak(8.0)
	await ticks(4)
	var wet_rock: float = p.el.draught
	_check("water", "dry rock and wet rock do not count", dry == 1.0 and wet_rock == 1.0, "dry %.2f, wet rock %.2f" % [dry, wet_rock])
	tg.node.wet = 0.0
	var pud = Fx.puddle(p.structures_root, top + Vector3.DOWN * 0.95)
	await ticks(3)
	var got := [p.el.draught]
	for h in [1.0, 2.5]:
		_put(top + Vector3.UP * h, 0.0, 0.0)
		p.el.water_left = 0.0
		await ticks(2)
		got.append(p.el.draught)
	_check("water", "puddle", is_equal_approx(got[0], w) and is_equal_approx(got[1], w) and got[2] == 1.0,
		"standing in it %.2f, 1 m over it %.2f, 2.5 m over it %.2f" % got)
	_put(top, 0.0, 0.0)
	await ticks(3)
	pud.turn_to_mud()
	var n := 0
	while n < 120 and p.el.draught < 1.0:
		await ticks(1)
		n += 1
	_check("water", "lasts a moment; mud does not count", absf(n / 60.0 - 0.5) < 0.06, "%.2f s after the puddle became mud" % (n / 60.0))
	# another player's geyser, arms and guard: a remote body, as in an online game
	await _clear()
	var other = main.net._peer(9001)["body"]
	other.set_element("water")
	other.visible = true
	var high := site + Vector3.UP * 30.0
	other.global_position = high + Vector3(0, 4, 0)
	_put(high + Vector3(0.5, 2.0, 0), 0.0, 0.0)
	await ticks(2)
	dry = p.el.draught
	other.el.fx.geyser(high, false)
	n = 0
	while n < 20 and p.el.draught == 1.0:        # (the spout takes a moment to rise)
		p.velocity = Vector3.ZERO
		await ticks(1)
		n += 1
	var what: String = Waters.on(p)
	_check("water", "another player's geyser", dry == 1.0 and is_equal_approx(p.el.draught, w) and what == "geyser", "before %.2f, in it %.2f (%s)" % [dry, p.el.draught, what])
	await ticks(90)
	Remote.fx(other, "water", "ult_on", [6.0])
	other.yaw = 0.0
	other.pitch = 0.0
	other.global_position = high + Vector3(0, 4, 0)
	var seen := {}
	var free_air := 0
	for i in 90:
		p.velocity = Vector3.ZERO
		p.global_position = other.global_position + Vector3(1.6 if i % 2 == 0 else -1.6, 0.2, 1.6)
		if i >= 60:
			p.global_position = other.global_position + Vector3(0, 9.0, 0)
		await ticks(1)
		var t := Waters.on(p)
		if i < 60:
			seen[t] = true
		elif t != "":
			free_air += 1
	_check("water", "arms of another player's Eight Arms", seen.has("arms") and free_air == 0, "touched %s, 9 m away %d ticks" % [seen.keys(), free_air])
	Remote.fx(other, "water", "ult_guard", [true])
	await ticks(20)
	p.global_position = other.global_position + Vector3(0, 0.3, 0) + other.cam_forward() * 2.1
	await ticks(1)
	what = Waters.on(p)
	_check("water", "guard of another player", what == "guard" and p.el.draught < 1.0, "%s, %.2f" % [what, p.el.draught])
	Remote.fx(other, "water", "ult_off", [false])
	main.net._remove_peer(9001)
	# the map's own water
	await _clear()
	var id: String = Waters.Maps.current_id()
	if Waters.Table.MAP_WATER.has(id):
		var sea: Dictionary = Waters.Table.MAP_WATER[id]
		var spot := Vector3.INF
		for i in 400:
			var c := Vector3(sea.at.x, 0, sea.at.y) if sea.has("at") else Vector3((i % 20) * 9.0 - 90.0, 0, (i / 20) * 9.0 - 90.0)
			if sea.has("at"):
				c += Vector3(i % 5 - 2, 0, (i / 5) % 5 - 2) * 2.0
			var hit: Dictionary = p.ray(Vector3(c.x, 60, c.z), Vector3(c.x, -20, c.z))
			if hit.is_empty() or hit.position.y <= sea.y + 0.05:
				spot = Vector3(c.x, maxf(hit.position.y if not hit.is_empty() else sea.y, sea.y - 0.9), c.z)
				break
		_put(spot + Vector3.UP * 0.95, 0.0, 0.0)
		await ticks(3)
		got = [p.el.draught]
		for h in [1.0, 3.0]:
			_put(Vector3(spot.x, sea.y + 0.9 + h, spot.z), 0.0, 0.0)
			p.el.water_left = 0.0
			await ticks(2)
			got.append(p.el.draught)
		await _rule_shot("water", spot, Vector3(4, 2, 6))
		var deck = Fx.box_structure(p.structures_root, Transform3D(Basis.IDENTITY, Vector3(spot.x, sea.y + 0.3, spot.z)), Vector3(4, 0.3, 4), "ice", 1.0, 20.0, "path")
		_put(Vector3(spot.x, sea.y + 1.4, spot.z), 0.0, 0.0)
		p.el.water_left = 0.0
		await ticks(2)
		got.append(p.el.draught)
		deck.queue_free()
		_check("water", "the map's own water", is_equal_approx(got[0], w) and is_equal_approx(got[1], w) and got[2] == 1.0 and got[3] == 1.0,
			"in it %.2f, 1 m over it %.2f, 3 m over it %.2f, on ice over it %.2f" % got)
	else:
		_check("water", "the map has no water of its own", true, id)
	# high and level: thrust and top speed, and what it adds up to with a gust
	var fly := {}
	high = site + Vector3.UP * 130.0
	for mode in ["dry", "water", "both"]:
		await _clear()
		p.set_element("fire")
		p.infinite_energy = true
		var made := []
		if mode != "dry":
			var spout := Node3D.new()
			main.add_child(spout)
			Waters.mark(spout, high + Vector3(0, 0, 20), high + Vector3(0, 0, -400), 60.0)
			made.append(spout)
		if mode == "both":
			var wind := Node3D.new()
			main.add_child(wind)
			Gusts.mark(wind, high + Vector3(0, 0, 20), high + Vector3(0, 0, -400), 60.0)
			made.append(wind)
		_put(high, 0.0, 0.06)
		Input.action_press("ability_1")
		await ticks(30)
		var a: float = p.velocity.length()
		if not headless:
			free_camera(p.global_position + Vector3(4.2, 0.6, 1.6), p.global_position + Vector3(0, 0, 1.6), 55.0)
			await get_tree().process_frame
			free_camera(p.global_position + Vector3(4.2, 0.6, 1.6), p.global_position + Vector3(0, 0, 1.6), 55.0)
			await _shot("%s/water_on_fire_%s.png" % [out_dir, mode])
			player_camera()
		await ticks(60)
		if not headless:
			for i in 3:
				await _shot("%s/water_on_fire_%s_play%d.png" % [out_dir, mode, i])
				await ticks(5)
		await ticks(60)
		var b: float = p.velocity.length()
		var k: float = p.el.draught
		made.map(func(x): x.queue_free())
		await ticks(120)
		fly[mode] = [a, b, p.velocity.length(), k]
		release_all()
	p.infinite_energy = false
	var full: float = fly.dry[1]
	_check("water", "flying through it", absf(fly.water[1] / full - w) < 0.08 and absf(fly.water[2] / full - 1.0) < 0.05,
		"speed after 0.5 s / top / 2 s after it ends: dry %.1f %.1f %.1f, water %.1f %.1f %.1f" % (fly.dry.slice(0, 3) + fly.water.slice(0, 3)))
	_check("water", "wind and water multiply", is_equal_approx(fly.both[3], w * 1.3) and absf(fly.both[1] / full - w * 1.3) < 0.08,
		"x%.3f, top %.1f" % [fly.both[3], fly.both[1]])


## d2: wind feeds the flames (or blows them down): the real volumes, then a long placed gust to
## measure thrust and top speed, in both modes of fire.gd AIR_ON_FIRE.
func _rule_fan() -> void:
	const Gusts := preload("res://scripts/gusts.gd")
	const AirFx := preload("res://scripts/looks/air/air_fx.gd")
	await _clear()
	p.set_element("fire")
	_put(site + Vector3.UP * 2.0, 0.0, 0.0)
	await ticks(2)
	var calm: float = p.el.draught
	Fx.updraft(p.structures_root, site)
	await ticks(2)
	var up: float = p.el.draught
	_put(site + Vector3(6, 2, 0), 0.0, 0.0)
	var after := 0
	while after < 120 and p.el.draught > 1.0:
		await ticks(1)
		after += 1
	_check("fan", "updraft", calm == 1.0 and up > 1.0 and absf(after / 60.0 - 0.5) < 0.06, "before %.2f, in it %.2f, lasts %.2f s after it" % [calm, up, after / 60.0])
	await _clear()
	_put(site + Vector3.UP * 2.0, 0.0, 0.0)
	AirFx.dash(main, site + Vector3(0, 2, 4), Vector3.FORWARD, 25.0)
	await ticks(2)
	up = p.el.draught
	await ticks(70)
	await ticks(36)
	_check("fan", "wake of a gust dash", up > 1.0 and p.el.draught == 1.0, "in it %.2f, when it has died down %.2f" % [up, p.el.draught])
	var storm = load("res://scripts/ultimates/air.gd").make_area(main, null, 4.5, 12.0)
	storm.global_position = site + Vector3.UP * 5.0
	_put(site + Vector3(2, 3, 0), 0.0, 0.0)
	await ticks(2)
	up = p.el.draught
	storm.queue_free()
	await ticks(36)
	_check("fan", "another player's Eye of the Storm", up > 1.0 and p.el.draught == 1.0, "in it %.2f, after %.2f" % [up, p.el.draught])
	# high over the site, level flight: [speed after 0.5 s, top speed, 1.5 s after the gust ends]
	var got := {}
	var high := site + Vector3.UP * 130.0
	for mode in ["calm", "fan", "dim"]:
		await _clear()
		p.set_element("fire")
		p.infinite_energy = true
		p.el.air_mode = "dim" if mode == "dim" else "fan"
		var wind: Node3D = null
		if mode != "calm":
			wind = Node3D.new()
			main.add_child(wind)
			Gusts.mark(wind, high + Vector3(0, 0, 20), high + Vector3(0, 0, -400), 60.0)
		_put(high, 0.0, 0.06)
		Input.action_press("ability_1")
		await ticks(30)
		var a: float = p.velocity.length()
		if not headless:
			free_camera(p.global_position + Vector3(4.2, 0.6, 1.6), p.global_position + Vector3(0, 0, 1.6), 55.0)
			await get_tree().process_frame
			free_camera(p.global_position + Vector3(4.2, 0.6, 1.6), p.global_position + Vector3(0, 0, 1.6), 55.0)
			await _shot("%s/air_on_fire_%s.png" % [out_dir, mode])
			player_camera()
		await ticks(60)
		if not headless:
			await _shot("%s/air_on_fire_%s_play.png" % [out_dir, mode])
		await ticks(60)
		var b: float = p.velocity.length()
		if wind != null:
			wind.queue_free()
		await ticks(90)
		got[mode] = [a, b, p.velocity.length()]
		release_all()
	p.infinite_energy = false
	p.el.air_mode = p.el.AIR_ON_FIRE
	var c: float = got.calm[1]
	var text := "speed after 0.5 s / top / 1.5 s after it ends: calm %.1f %.1f %.1f, fan %.1f %.1f %.1f, dim %.1f %.1f %.1f" % (got.calm + got.fan + got.dim)
	_check("fan", "fan: faster", absf(got.fan[1] / c - 1.3) < 0.08 and absf(got.fan[2] / c - 1.0) < 0.05, text)
	_check("fan", "dim: slower", absf(got.dim[1] / c - 0.62) < 0.08, "")
	# a real pass through an updraft at full speed: what is it worth?
	var ends := []
	for with_it in [false, true]:
		await _clear()
		p.set_element("fire")
		p.infinite_energy = true
		if with_it:
			Fx.updraft(p.structures_root, site)
		_put(site + Vector3(0, 6, 12), 0.0, 0.05)
		p.velocity = Vector3(0, 0, -30)
		Input.action_press("ability_1")
		var best := 0.0
		for i in 45:
			await ticks(1)
			best = maxf(best, p.velocity.length())
			if p.global_position.z < site.z - 3.2:
				break
		ends.append(best)
		release_all()
	p.infinite_energy = false
	_check("fan", "flying through an updraft", ends[1] > ends[0], "fastest %.1f without, %.1f with" % ends)

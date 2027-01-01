extends Node
## Time trial: an ordered course of ring gates. Free roam until you pass the start gate,
## which starts the clock. Splits at every gate, finish back at the start gate (loop course)
## or at the last gate. Backspace (or Delete) restarts instantly, with no countdown: the clock
## only starts when you go through the start gate, so a retry costs nothing.
## One best time per element, per course, saved to user://best_times.json.
##
## main.gd sets `player` and `world` before adding this node. The HUD (scripts/hud.gd) reads
## the public state below; nothing here ever blocks movement or the test hotkeys.
##
## Optional hooks on the world script (all optional, all checked with has_method):
##   course_points() -> Array[Vector3]   gate centres, in order
##   course_is_loop() -> bool            default true: the finish is the start gate again
##   course_medals() -> Dictionary       element -> [gold, silver, bronze] in seconds
##                                       (or one Array for everybody)
##
## Falling off or respawning during a run puts the player back at the last gate passed, facing
## the next one, standing still, with the clock still running (last_gate_spot).

enum { IDLE, RUNNING, FINISHED }

signal restarted            # the run was restarted (pickups.gd: the host's puts them back)
const RING_RADIUS := 3.25      # drawn ring, centre of the tube (6.5 m across)
const TRIGGER_RADIUS := 4.7    # generous: clipping the ring still counts
const NEAR_RADIUS := 2.6       # being this close to the centre counts even without crossing
const START_BACK := 9.0        # restart puts you this far behind the start gate
const MEDALS := ["gold", "silver", "bronze"]
const INK := Color(0.13, 0.11, 0.16)
const BRIGHT := Color(1.0, 0.84, 0.28)
const BRIGHT_HI := Color(1.0, 0.97, 0.78)
const SOON := Color(1.0, 0.93, 0.74)
const DIM := Color(0.8, 0.8, 0.86)

var player
var world

# ---- public state, read by the HUD ----
var state := IDLE
var points: Array[Vector3] = []
var normals: Array[Vector3] = []
var loop := true
var passes := 0            # gate passes made this run (the start gate is pass 1)
var total_passes := 0      # passes in a full run
var time := 0.0
var splits: Array = []     # run time at each pass; splits[0] is 0.0 (the start)
var practice := false      # infinite energy was on during the run: not saved
var run_element := ""
var split_delta := 0.0     # last split against the best run (negative = ahead)
var split_has_delta := false
var split_time := 0.0
var split_stamp := -100000 # msec tick of the last split, for the HUD flash
var result := {}           # set at the finish: time, element, new_best, prev_best, medal, practice
var result_stamp := -100000
var notice := ""
var notice_stamp := -100000
var medal_times: Array:    # gold, silver, bronze for the hero of this run
	get: return medals_for(run_element if state != IDLE and run_element != "" else String(player.el_name))
var _medals := {}          # element -> [gold, silver, bronze]; "" = every element without its own
var course_id := ""
var course_length := 0.0

var best := {}             # element -> {"time": float, "splits": Array}
var _all_best := {}        # course_id -> best
var _save_path := "user://best_times.json"

var _armed := true          # false right after a finish until the player leaves the start gate
var _gates: Array = []     # per gate: {root, frame, ring, outline, disc}
var _beam: MeshInstance3D
var _prev_pos := Vector3.ZERO
var _have_prev := false
var _clock := 0.0


func _ready() -> void:
	if not InputMap.has_action("restart_run"):
		InputMap.add_action("restart_run")
		for k in [KEY_BACKSPACE, KEY_DELETE]:
			var ev := InputEventKey.new()
			ev.physical_keycode = k
			InputMap.action_add_event("restart_run", ev)
	# Automated runs (capture scripts, self test) keep their own file so they never touch real bests.
	if player != null and player.get("dev_mode"):
		_save_path = "user://best_times_dev.json"
	_build_course()
	_load_best()
	_refresh_gates()
	if player != null:
		player.set("checkpoint", last_gate_spot)


# ---------------------------------------------------------------- course

func _build_course() -> void:
	var src: Array = []
	var from_world := false
	if world != null and world.has_method("course_points"):
		for p in world.course_points():
			if p is Vector3:
				src.append(p)
		from_world = src.size() >= 2
	if not from_world:
		src = _fallback_points()
	if world != null and from_world and world.has_method("course_is_loop"):
		loop = bool(world.course_is_loop())
	points.clear()
	for p in src:
		points.append(p)
	var n := points.size()
	loop = loop and n >= 3
	total_passes = n + 1 if loop else n

	course_length = 0.0
	for i in n - 1:
		course_length += points[i].distance_to(points[i + 1])
	if loop:
		course_length += points[n - 1].distance_to(points[0])
	_medals = {"": [course_length / 20.0, course_length / 14.0, course_length / 9.0]}
	if world != null and from_world and world.has_method("course_medals"):
		var m = world.course_medals()
		if m is Array and m.size() >= 3:
			_medals = {"": m}
		elif m is Dictionary:
			_medals.merge(m, true)

	# Bests belong to one exact course: if the map's course changes, old times do not carry over.
	var h := 0
	for p in points:
		h = hash([h, roundi(p.x), roundi(p.y), roundi(p.z)])
	course_id = "%s_%d_%x" % ["world" if from_world else "greybox", n, h & 0xffffff]

	normals.clear()
	for i in n:
		var a: Vector3 = points[(i - 1 + n) % n] if (loop or i > 0) else points[i]
		var b: Vector3 = points[(i + 1) % n] if (loop or i < n - 1) else points[i]
		var d := b - a
		var flat := Vector3(d.x, 0, d.z)
		# Upright ring facing along the route, unless the route is nearly vertical here.
		if flat.length() > 0.35 * d.length() and flat.length() > 0.01:
			d = flat
		if d.length() < 0.01:
			d = Vector3.FORWARD
		normals.append(d.normalized())

	var holder := Node3D.new()
	holder.name = "Gates"
	add_child(holder)
	var torus := TorusMesh.new()
	torus.inner_radius = RING_RADIUS - 0.24
	torus.outer_radius = RING_RADIUS + 0.24
	torus.rings = 48
	torus.ring_segments = 10
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * (RING_RADIUS * 2.0)
	for i in n:
		var root := Node3D.new()
		root.position = points[i]
		holder.add_child(root)
		var frame := Node3D.new()
		var nrm: Vector3 = normals[i]
		var up := Vector3.UP if absf(nrm.y) < 0.9 else Vector3.FORWARD
		frame.basis = Basis.looking_at(nrm, up)
		root.add_child(frame)

		var ring := MeshInstance3D.new()
		ring.mesh = torus
		ring.rotation.x = PI * 0.5
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var rm := _flat(BRIGHT)
		rm.render_priority = 1  # always over its ink outline, whatever the view angle
		ring.material_override = rm
		frame.add_child(ring)
		var outline := MeshInstance3D.new()
		outline.mesh = torus
		outline.rotation.x = PI * 0.5
		outline.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var om := _flat(INK)
		om.cull_mode = BaseMaterial3D.CULL_FRONT
		om.grow = true
		om.grow_amount = 0.11
		outline.material_override = om
		frame.add_child(outline)

		var disc := MeshInstance3D.new()
		disc.mesh = quad
		disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var dm := ShaderMaterial.new()
		dm.shader = _disc_shader()
		disc.material_override = dm
		frame.add_child(disc)
		_gates.append({"root": root, "frame": frame, "ring": ring, "outline": outline, "disc": disc})

	_beam = MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.15
	cyl.bottom_radius = 0.6
	cyl.height = 110.0
	cyl.radial_segments = 8
	cyl.rings = 1
	cyl.cap_top = false
	cyl.cap_bottom = false
	_beam.mesh = cyl
	_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var bm := ShaderMaterial.new()
	bm.shader = _beam_shader()
	_beam.material_override = bm
	holder.add_child(_beam)


## Course for the old grey test level (--greybox): up the launch ramp, round the towers,
## over the first spiral platform, down the long slope, through the canyon and home.
func _fallback_points() -> Array:
	return [
		Vector3(0, 3.6, -9),      # start, on the ground in front of spawn
		Vector3(0, 8.0, -39),     # off the launch ramp
		Vector3(22, 6.0, -60),    # under the high beam
		Vector3(48, 11.0, 0),     # over the first spiral platform
		Vector3(55, 15.0, 80),    # top of the long downhill
		Vector3(55, 4.5, 30),     # bottom of the downhill, carrying speed
		Vector3(-12, 6.0, 52),    # across the open floor
		Vector3(-65, 6.0, 80),    # into the canyon
		Vector3(-65, 6.0, 20),    # out of the canyon
		Vector3(-8, 4.5, 26),     # lined up for the start gate again
	]


func _flat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.disable_fog = true
	return m


func _disc_shader() -> Shader:
	var s := Shader.new()
	s.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled, shadows_disabled;
uniform vec4 col : source_color = vec4(1.0, 0.84, 0.28, 1.0);
uniform vec4 ink : source_color = vec4(0.13, 0.11, 0.16, 1.0);
uniform float strength = 1.0;
uniform float spin = 0.0;
uniform float finish = 0.0;
void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float r = length(p);
	float a = atan(p.y, p.x) + spin;
	// thin wash across the opening
	float wash = (1.0 - smoothstep(0.86, 0.9, r)) * 0.10;
	// rotating drawn dashes just inside the ring
	float dash = step(0.5, fract(a * 12.0 / 6.2831853));
	float band = smoothstep(0.70, 0.715, r) * (1.0 - smoothstep(0.80, 0.815, r));
	float inkband = smoothstep(0.685, 0.70, r) * (1.0 - smoothstep(0.815, 0.83, r));
	// chequers on the finish gate
	float chk = mod(floor(a * 24.0 / 6.2831853) + floor(r * 20.0), 2.0);
	dash = mix(dash, chk, finish);
	vec3 c = mix(ink.rgb, col.rgb, band);
	float alpha = max(wash, inkband * dash * 0.9);
	c = mix(col.rgb, c, step(wash + 0.001, alpha));
	ALBEDO = c;
	ALPHA = alpha * strength;
}
"""
	return s


func _beam_shader() -> Shader:
	var s := Shader.new()
	s.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled, shadows_disabled, depth_draw_never;
uniform vec4 col : source_color = vec4(1.0, 0.84, 0.28, 1.0);
uniform float pulse = 0.0;
void fragment() {
	float h = clamp(1.0 - UV.y * 2.0, 0.0, 1.0);   // side UVs use the top half: 0 at the gate, 1 at the top
	float bands = 0.75 + 0.25 * step(0.5, fract(h * 22.0 - TIME * 0.6));
	ALBEDO = mix(col.rgb, vec3(1.0, 0.98, 0.86), pulse * 0.5);
	// strong from far away (where it is needed), thin when you are right at the gate
	float far = smoothstep(10.0, 60.0, length(VERTEX));
	ALPHA = (1.0 - h) * (1.0 - h) * mix(0.3, 0.85, far) * bands;
}
"""
	return s


# ---------------------------------------------------------------- run logic

func _physics_process(delta: float) -> void:
	if player == null or points.is_empty():
		return
	if Input.is_action_just_pressed("restart_run"):
		restart()
		return

	var pos: Vector3 = player.global_position
	if state == RUNNING:
		time += delta
		if player.el_name != run_element:
			restart("ELEMENT CHANGED · RUN RESTARTED")
			return
		if player.infinite_energy:
			practice = true

	# After a finish, the start gate only re-arms once you have moved clear of it,
	# so the finish card is not wiped by an instant new run.
	if not _armed and pos.distance_to(points[0]) > TRIGGER_RADIUS + 4.0:
		_armed = true
	if _have_prev and (state == RUNNING or _armed):
		var gi := next_gate()
		var t := _crossing(_prev_pos, pos, gi)
		if t >= 0.0:
			_pass_gate(delta * (1.0 - t))
	_prev_pos = pos
	_have_prev = true


## Fraction along a -> b at which the player went through gate `gi`, or -1.
func _crossing(a: Vector3, b: Vector3, gi: int) -> float:
	var c: Vector3 = points[gi]
	var n: Vector3 = normals[gi]
	if a.distance_to(b) < 40.0:   # longer than that in one tick is a teleport, not flying
		var da := (a - c).dot(n)
		var db := (b - c).dot(n)
		if da * db <= 0.0 and absf(da - db) > 0.00001:
			var t := da / (da - db)
			if a.lerp(b, t).distance_to(c) <= TRIGGER_RADIUS:
				return t
	if b.distance_to(c) <= NEAR_RADIUS:
		return 1.0
	return -1.0


## `over` is how long ago within this tick the gate was actually crossed.
func _pass_gate(over: float) -> void:
	if state != RUNNING:
		# Start gate: the clock starts here.
		state = RUNNING
		time = over
		passes = 1
		splits = [0.0]
		practice = bool(player.infinite_energy)
		run_element = player.el_name
		result = {}
		split_has_delta = false
		split_time = 0.0
		split_stamp = -100000
		notice = "GO"
		notice_stamp = Time.get_ticks_msec()
		_refresh_gates()
		return

	var t := maxf(time - over, 0.0)
	passes += 1
	splits.append(t)
	split_time = t
	split_stamp = Time.get_ticks_msec()
	split_has_delta = false
	var b = best.get(run_element)
	if b != null and b.has("splits") and b["splits"].size() == total_passes:
		split_delta = t - float(b["splits"][passes - 1])
		split_has_delta = true
	if passes >= total_passes:
		_finish(t)
	_refresh_gates()


func _finish(t: float) -> void:
	state = FINISHED
	_armed = false
	time = t
	var prev := best_time(run_element)
	var new_best := not practice and (prev < 0.0 or t < prev)
	result = {
		"time": t, "element": run_element, "new_best": new_best, "prev_best": prev,
		"medal": medal_for(t, run_element), "practice": practice,
	}
	result_stamp = Time.get_ticks_msec()
	if new_best:
		best[run_element] = {"time": t, "splits": splits.duplicate()}
		_save_best()


## Back to the start gate, standing still, builds cleared, clock armed. Always available.
func restart(why := "") -> void:
	state = IDLE
	_armed = true
	time = 0.0
	passes = 0
	splits = []
	practice = false
	result = {}
	split_stamp = -100000
	notice = why
	notice_stamp = Time.get_ticks_msec() if why != "" else -100000
	restarted.emit()
	if player != null:
		if player.structures_root:
			load("res://scripts/fx.gd").clear_builds(player.structures_root)
		# Let the kit drop whatever it was doing (a rope, a burn) without rebuilding the character.
		if player.el != null:
			player.el.exit()
			player.el.enter()
		var st := start_position()
		player.global_position = st
		player.velocity = Vector3.ZERO
		player.energy = player.max_energy
		player.reset_physics_interpolation()
		if not points.is_empty():
			var n: Vector3 = normals[0]
			player.yaw = atan2(-n.x, -n.z)
			player.pitch = -0.12
		_prev_pos = st
		_have_prev = true
	_refresh_gates()


## player.respawn() asks here: the ground under the last gate passed, facing the next gate.
## {} (the ordinary spawn point) when no run is on.
func last_gate_spot() -> Dictionary:
	if state != RUNNING:
		return {}
	var c: Vector3 = points[(passes - 1) % points.size()]
	var hit: Dictionary = player.ray(c, c + Vector3.DOWN * 40.0)
	var at: Vector3 = c if hit.is_empty() else hit.position + Vector3.UP * 0.95
	var d := target_position() - at
	_have_prev = false         # the jump back is not a flight through a gate
	return {"position": at, "yaw": atan2(-d.x, -d.z)}


## Where a restart puts the player: on the ground a few metres before the start gate.
func start_position() -> Vector3:
	if points.is_empty():
		return player.spawn
	var c: Vector3 = points[0]
	var n: Vector3 = normals[0]
	var back := c - Vector3(n.x, 0, n.z).normalized() * START_BACK
	var hit: Dictionary = player.ray(back + Vector3.UP * 1.5, back + Vector3.DOWN * 80.0)
	if hit.is_empty():
		return back
	return hit.position + Vector3.UP * 0.95


# ---------------------------------------------------------------- queries for the HUD

## Index of the gate to fly through next.
func next_gate() -> int:
	if state != RUNNING:
		return 0
	return passes % points.size()


func after_gate() -> int:
	if state != RUNNING:
		return 1 % points.size()
	if passes + 1 >= total_passes:
		return -1
	return (passes + 1) % points.size()


func target_position() -> Vector3:
	return points[next_gate()]


func next_is_finish() -> bool:
	return state == RUNNING and passes == total_passes - 1


## Best time for an element on this course, or -1.
func best_time(element: String) -> float:
	var b = best.get(element)
	if b == null:
		return -1.0
	return float(b["time"])


## [gold, silver, bronze] in seconds for one hero on this course.
func medals_for(element: String) -> Array:
	return _medals.get(element, _medals.get("", [30.0, 45.0, 70.0]))


## "gold", "silver", "bronze" or "" for a hero's time (negative = no time).
func medal_for(t: float, element: String) -> String:
	if t < 0.0:
		return ""
	var times := medals_for(element)
	for i in 3:
		if t <= times[i]:
			return MEDALS[i]
	return ""


## The next medal up from a time: {"name", "time"}, or {} when gold is already held.
func next_medal(t: float, element: String) -> Dictionary:
	var have := MEDALS.find(medal_for(t, element))
	if have == 0:
		return {}
	var i := 2 if have < 0 else have - 1
	return {"name": MEDALS[i], "time": medals_for(element)[i]}


# ---------------------------------------------------------------- best times on disk

func _load_best() -> void:
	_all_best = {}
	best = {}
	if not FileAccess.file_exists(_save_path):
		return
	var f := FileAccess.open(_save_path, FileAccess.READ)
	if f == null:
		return
	var data = JSON.parse_string(f.get_as_text())
	if data is Dictionary:
		_all_best = data
		var mine = _all_best.get(course_id)
		if mine is Dictionary:
			for k in mine:
				var e = mine[k]
				if e is Dictionary and e.has("time"):
					best[k] = e


func _save_best() -> void:
	_all_best[course_id] = best
	var f := FileAccess.open(_save_path, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(_all_best, "\t"))


# ---------------------------------------------------------------- gate visuals

func _refresh_gates() -> void:
	var nxt := next_gate()
	var aft := after_gate()
	for i in _gates.size():
		var g: Dictionary = _gates[i]
		var role := "dim"
		if i == nxt:
			role = "next"
		elif i == aft:
			role = "after"
		var ring_m: StandardMaterial3D = g["ring"].material_override
		var out_m: StandardMaterial3D = g["outline"].material_override
		var disc_m: ShaderMaterial = g["disc"].material_override
		g["frame"].scale = Vector3.ONE
		match role:
			"next":
				ring_m.albedo_color = BRIGHT
				out_m.albedo_color = INK
				disc_m.set_shader_parameter("strength", 1.0)
				disc_m.set_shader_parameter("col", BRIGHT)
				disc_m.set_shader_parameter("finish", 1.0 if next_is_finish() else 0.0)
			"after":
				ring_m.albedo_color = Color(SOON.r, SOON.g, SOON.b, 0.5)
				out_m.albedo_color = Color(INK.r, INK.g, INK.b, 0.4)
				disc_m.set_shader_parameter("strength", 0.0)
			_:
				ring_m.albedo_color = Color(DIM.r, DIM.g, DIM.b, 0.2)
				out_m.albedo_color = Color(INK.r, INK.g, INK.b, 0.16)
				disc_m.set_shader_parameter("strength", 0.0)
		g["disc"].visible = role == "next"
	if _beam and not points.is_empty():
		_beam.position = points[nxt] + Vector3.UP * (RING_RADIUS + 0.3 + 55.0)


## A dim ring (passed, or not due yet) fades out when the camera is within a few metres of it,
## so it does not hang across the view.
func _fade_near_rings() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var nxt := next_gate()
	var aft := after_gate()
	for i in _gates.size():
		var see := 1.0
		if i != nxt and i != aft:
			var local: Vector3 = cam.global_position - points[i]
			var through := local.dot(normals[i])
			var out := (local - normals[i] * through).length()
			var d := Vector2(out - RING_RADIUS, through).length()     # to the ring itself
			see = smoothstep(1.5, 6.0, d)
		var g: Dictionary = _gates[i]
		g["ring"].transparency = 1.0 - see
		g["outline"].transparency = 1.0 - see
		g["outline"].visible = see > 0.6      # its shell draws as a solid ink band when half faded


func _process(delta: float) -> void:
	if _gates.is_empty():
		return
	_fade_near_rings()
	_clock += delta
	var g: Dictionary = _gates[next_gate()]
	var beat := 0.5 + 0.5 * sin(_clock * 5.0)
	g["frame"].scale = Vector3.ONE * (1.0 + 0.035 * beat)
	var ring_m: StandardMaterial3D = g["ring"].material_override
	ring_m.albedo_color = BRIGHT.lerp(BRIGHT_HI, beat * 0.7)
	var disc_m: ShaderMaterial = g["disc"].material_override
	disc_m.set_shader_parameter("spin", _clock * 0.9)
	var bm: ShaderMaterial = _beam.material_override
	bm.set_shader_parameter("pulse", beat)

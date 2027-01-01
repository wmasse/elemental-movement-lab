extends Node3D
## Map pickups: floating power-ups along the course. Mode-agnostic: it only needs a player
## and (optionally) a world. Started by scripts/ultimates/ult_system.gd; `-- --nopickups` turns it off.
##
## WHERE they go (works on any map, no map edits needed):
##   the placer walks world.course_points() gate to gate and puts
##     - "line" pickups on the racing line near the ground (energy, some surge), and
##     - "sky" pickups well above and to one side of it (overcharge, ult): rewards for the
##       aerial route, the way racing games put the strong item on the risky line.
##   Every spot is checked against the collision world (clear sphere, not inside a solid,
##   standing room below a line pickup); a spot that fails is nudged or dropped.
##
## Collecting: fly through it. The radius grows with your speed and the test is swept along
## the path you travelled this tick, so a fast player cannot tunnel past one.
## Each respawns after its own time, showing a dashed ghost ring that fills while it regrows.
## reset_all() puts everything back (time-trial restart).
##
## Online the pickups are shared: a take is sent to everyone (scripts/ultimates/ult_system.gd,
## set_taken / taken_by_other), a newcomer is told which are gone, and only the HOST restarting
## its run puts them all back for everybody. State per pickup is just `left` (seconds until it
## is back, 0 = available).

signal collected(index: int, kind: String)

const Look = preload("res://scripts/looks/pickups/pickup_look.gd")
const NetHook = preload("res://scripts/net/hook.gd")
const FADE_FROM := 2.8            # m from the camera: a pickup starts to fade
const FADE_GONE := 1.4            # and is invisible this close

# ---- tuning ----
var respawn := {"energy": 12.0, "surge": 16.0, "overcharge": 25.0, "ult": 45.0}   # s
var collect_radius := 2.6         # m at a standstill (generous: brushing it counts)
var collect_per_speed := 0.06     # extra metres of radius per m/s of player speed (30 m/s -> +1.8 m)
var line_height := 1.7            # m above the ground for a "line" pickup
var line_max_drop := 10.0         # if the racing line is higher than this above the ground, the pickup stays on the line
var sky_height := 9.0             # m above the racing line for a "sky" pickup
var sky_side := 5.0               # m to the side of the line
var per_metres := 42.0            # one pickup slot per this many metres of course
var min_spacing := 12.0           # m between pickups
var gate_clear := 8.0             # m kept free around every gate
var clear_radius := 1.5           # m of open air required round a pickup
var far_from := 16.0              # m: beyond this a pickup is drawn larger so it still reads
var far_max := 2.6                # largest distance scale
# what goes where: the pattern repeats along the course
var line_pattern := ["energy", "surge", "energy", "energy", "surge"]
var sky_pattern := ["overcharge", "energy", "ult", "overcharge", "surge"]

var player
var world
var items: Array = []             # {kind, pos, left, node, body, halo, phase, pop}
var placed := false
var _prev := Vector3.ZERO
var _have_prev := false
var _wait := 3
var _t := 0.0
var _mode                         # the time trial, once found: its restarts reset a shared world
var _was_guest := false


func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF


func _physics_process(delta: float) -> void:
	if player == null:
		return
	if not placed:
		# the map's collision needs a couple of physics frames before it can be queried
		_wait -= 1
		if _wait <= 0:
			_place()
			placed = true
		return
	_share()
	var pos: Vector3 = player.global_position
	var r: float = collect_radius + player.velocity.length() * collect_per_speed
	var a := _prev if _have_prev and _prev.distance_to(pos) < 12.0 else pos
	for i in items.size():
		var it: Dictionary = items[i]
		if it.left > 0.0:
			it.left -= delta
			if it.left <= 0.0:
				it.left = 0.0
				it.pop = 1.0
			continue
		var c: Vector3 = it.pos
		var near := Geometry3D.get_closest_point_to_segment(c, a, pos)
		if near.distance_to(c) <= r:
			_take(i)
	_prev = pos
	_have_prev = true


func _share() -> void:
	var net = NetHook.inst
	var guest: bool = net != null and is_instance_valid(net) and net.online and not net.hosting
	if guest and not _was_guest:
		reset_all()          # what was taken while playing alone; the host's list follows
	_was_guest = guest
	if _mode == null:
		_mode = get_parent().get("mode")
		if _mode != null and _mode.has_signal("restarted"):
			_mode.restarted.connect(_on_run_restarted)


## Solo restarts are handled by ult_system.gd. Online a guest's restart changes nothing.
func _on_run_restarted() -> void:
	var net = NetHook.inst
	if net == null or not is_instance_valid(net) or not net.online or not net.hosting:
		return
	reset_all()
	var list := []
	for i in items.size():
		list.append(i)
		list.append(0.0)
	player.fx_event("ult_picks", list)


func _take(i: int) -> void:
	var it: Dictionary = items[i]
	it.left = respawn.get(it.kind, 15.0)
	Look.burst(self, it.pos, it.kind, 9.0)
	var buffs = player.ult.buffs if player.get("ult") != null else null
	if buffs != null:
		buffs.apply(it.kind)
	collected.emit(i, it.kind)


## Multiplayer hook: someone else took pickup i; it will be back in `seconds`.
func set_taken(i: int, seconds: float) -> void:
	if i >= 0 and i < items.size():
		items[i].left = maxf(seconds, 0.0)


## Multiplayer: another player just collected pickup i (same burst, no buff for us).
func taken_by_other(i: int, seconds: float) -> void:
	if i < 0 or i >= items.size():
		return
	if items[i].left <= 0.0:
		Look.burst(self, items[i].pos, items[i].kind, 9.0)
	items[i].left = maxf(seconds, 0.1)


## Index of the pickup at `pos` (maps are built the same on every machine, so normally `hint`).
func index_at(pos: Vector3, hint := -1) -> int:
	if hint >= 0 and hint < items.size() and items[hint].pos.distance_to(pos) < 1.0:
		return hint
	for i in items.size():
		if items[i].pos.distance_to(pos) < 1.0:
			return i
	return -1


func reset_all() -> void:
	for it in items:
		it.left = 0.0
		it.pop = 0.0
	_have_prev = false


func _process(delta: float) -> void:
	_t += delta
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var cp := cam.global_position
	for it: Dictionary in items:
		var node: Node3D = it.node
		var body: Node3D = it.body
		var halo: MeshInstance3D = it.halo
		var taken: bool = it.left > 0.0
		var d := cp.distance_to(it.pos)
		var far := clampf(d / far_from, 1.0, far_max)
		it.pop = maxf(0.0, it.pop - delta * 2.5)
		body.visible = not taken
		var ph: float = _t + it.phase
		if not taken:
			var s: float = far * (1.0 + 0.5 * sin(it.pop * PI) * it.pop)
			body.scale = Vector3.ONE * s
			body.position = Vector3(0, sin(ph * 1.7) * 0.22, 0)
			body.rotation.y = ph * (1.3 if it.kind != "surge" else 0.8)
			if it.kind == "overcharge":
				body.rotation.x = sin(ph * 0.9) * 0.25
		halo.set_instance_shader_parameter("ghost", 1.0 if taken else 0.0)
		halo.set_instance_shader_parameter("progress", 1.0 - it.left / maxf(respawn.get(it.kind, 15.0), 0.01) if taken else 0.0)
		halo.set_instance_shader_parameter("pulse", ph)
		halo.set_instance_shader_parameter("size", (3.3 if it.kind != "ult" else 3.9) * far)
		# fade out close to the camera, so one never fills the view
		var see := smoothstep(FADE_GONE, FADE_FROM, d)
		halo.transparency = 1.0 - see
		for m in body.find_children("*", "GeometryInstance3D", true, false):
			m.transparency = 1.0 - see
		node.visible = d < 420.0 and see > 0.01


# ---------------------------------------------------------------- placement

func _spawn(kind: String, pos: Vector3) -> void:
	var node := Node3D.new()
	add_child(node)
	node.global_position = pos
	var body := Look.build(kind)
	node.add_child(body)
	var halo := Look.halo()
	halo.material_override = Look.halo_material(kind)
	node.add_child(halo)
	items.append({"kind": kind, "pos": pos, "left": 0.0, "node": node, "body": body, "halo": halo,
		"phase": randf() * 20.0, "pop": 0.0})


func _place() -> void:
	var gates: Array = []
	var loop := true
	if world != null and world.has_method("course_points"):
		for g in world.course_points():
			if g is Vector3:
				gates.append(g)
		if world.has_method("course_is_loop"):
			loop = bool(world.course_is_loop())
	else:
		# no map API (the grey test level): use the mode's own gates if there is a mode
		var root := get_parent()
		var mode = root.get("mode") if root != null else null
		if mode != null and mode.get("points") != null:
			for g in mode.points:
				gates.append(g)
			loop = bool(mode.get("loop"))

	if gates.size() >= 2:
		var n := gates.size()
		var segs := n if loop else n - 1
		var li := 0
		var si := 0
		var slot := 0
		for i in segs:
			var a: Vector3 = gates[i]
			var b: Vector3 = gates[(i + 1) % n]
			var length := a.distance_to(b)
			var count := clampi(int(round(length / per_metres)), 0, 3)
			if count == 0 and length > 22.0:
				count = 1
			var flat := Vector3(b.x - a.x, 0, b.z - a.z)
			var side := flat.normalized().cross(Vector3.UP) if flat.length() > 0.5 else Vector3.RIGHT
			for c in count:
				var f := (c + 0.5) / count
				var on_line := a.lerp(b, f)
				# alternate: two on the line, then one in the sky
				var sky := slot % 3 == 2
				slot += 1
				var pos := Vector3.ZERO
				var ok := false
				if sky:
					var sgn := 1.0 if si % 2 == 0 else -1.0
					for attempt in 4:
						pos = _above_ground(on_line + side * sgn * sky_side * (1.0 - 0.5 * attempt), sky_height + 2.0 * attempt)
						sgn = -sgn
						if _valid(pos, gates):
							ok = true
							break
					if ok:
						_spawn(sky_pattern[si % sky_pattern.size()], pos)
						si += 1
				else:
					for attempt in 4:
						var probe := on_line + side * (attempt * 2.5 * (1.0 if attempt % 2 == 0 else -1.0))
						pos = _on_line(probe)
						if _valid(pos, gates):
							ok = true
							break
					if ok:
						_spawn(line_pattern[li % line_pattern.size()], pos)
						li += 1
	print("PICKUPS placed: ", items.size())


## A racing-line spot: just above the ground under the line, or on the line itself when the
## line is high in the air (gates on floating islands).
func _on_line(at: Vector3) -> Vector3:
	var from := at
	if _inside(from) or not _sphere_free(from, 0.5):
		# the straight line between two gates cuts through rock here: come down from the sky instead
		from = Vector3(at.x, at.y + 150.0, at.z)
	var hit := _ray(from, from + Vector3.DOWN * 400.0)
	if hit.is_empty():
		return at
	var g: Vector3 = hit.position
	if from.y - g.y > line_max_drop and from == at:
		return at
	return g + Vector3.UP * line_height


## A sky spot: `up` metres above the line, but never less than that above the ground under it.
func _above_ground(at: Vector3, up: float) -> Vector3:
	var top := Vector3(at.x, at.y + 150.0, at.z)
	var hit := _ray(top, top + Vector3.DOWN * 400.0)
	var y := at.y + up
	if not hit.is_empty():
		y = maxf(y, hit.position.y + up)
	return Vector3(at.x, y, at.z)


func _valid(pos: Vector3, gates: Array) -> bool:
	for g: Vector3 in gates:
		if g.distance_to(pos) < gate_clear:
			return false
	for it in items:
		if it.pos.distance_to(pos) < min_spacing:
			return false
	return _clear(pos)


## Open air: nothing within clear_radius, and not inside a closed solid.
func _clear(pos: Vector3) -> bool:
	return _sphere_free(pos, clear_radius) and not _inside(pos)


func _sphere_free(pos: Vector3, radius: float) -> bool:
	var shape := SphereShape3D.new()
	shape.radius = radius
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.transform = Transform3D(Basis.IDENTITY, pos)
	q.collision_mask = 1
	return get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()


## Inside a solid? Map rock is one-sided triangle soup: a ray meets its faces from outside only.
## So a point is inside when it can be reached from neither the sky nor ... precisely: a ray
## coming DOWN from the sky is stopped before the point (there is a surface above it), while a
## ray going UP from the point meets nothing (that surface is seen from behind). Under an arch
## both rays are stopped (open air with a roof); in the open neither is. Also checked sideways.
func _inside(pos: Vector3) -> bool:
	for dir: Vector3 in [Vector3.UP, Vector3(1, 0.35, 0).normalized(), Vector3(-0.5, 0.35, 0.8).normalized()]:
		var far := pos + dir * 600.0
		var inward := _ray(far, pos)
		var outward := _ray(pos, far)
		if not inward.is_empty() and outward.is_empty():
			return true
	return false


func _ray(a: Vector3, b: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(a, b, 1)
	q.hit_back_faces = false
	return get_world_3d().direct_space_state.intersect_ray(q)

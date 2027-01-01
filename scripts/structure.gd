extends StaticBody3D
## Anything a player builds: earth pillars and ramps, ice paths and sheets, water puddles.
## Elements react to each other here:
##   fire  -> melts ice into a puddle, boils puddles away, chips earth, bakes mud dry
##   earth -> pillars, ramps and slams shatter ice, slams crack earth
##   ice   -> freezes puddles into ice; a rink cast on a rink renews it
##   water -> makes built earth slick for a while; a puddle on the ground dries into mud
##   air   -> dries puddles, mud and wet earth
##
## Two kinds of state change. Sudden ones go through hit() and destroy(). Gradual ones (melting,
## drying, getting wet) go through heat(), wind() and soak(): the machine whose player caused it
## works it out and tells the others (NetHook.changed -> apply_change), and whoever joins later
## gets it with the piece (net_state).

signal destroyed(melted: bool)  # emitted once when the piece starts to break or melt

const NetHook = preload("res://scripts/net/hook.gd")   # multiplayer bridge; does nothing in solo play
const Drape = preload("res://scripts/looks/drape.gd")

# ---- gradual changes ----
const MELT_TAIL := 2.6         # s a path piece or wall still has when a flame has only just caught it
const RINK_END := 0.14         # share of a rink's ice left at which the rest goes too
const MUD_TIME := 10.0         # s the mud stays after a puddle has dried up by itself
const WET_TIME := 14.0         # s built earth stays slick after water hit it
const WET_FADE := 5.0          # ...of which it visibly dries over the last

var element := "earth"
var kind := ""
var size := Vector3.ONE
var hp := 100.0
var lifetime := -1.0
var reach := 1.0
var age := 0.0
var dying := false

var ground := PackedByteArray()   # how the piece lies on the ground (drape.gd); empty = a level disc or a box
var mesh_data: Array = []         # the grid it is drawn and stood on with
var mask := PackedByteArray()     # rinks: how far each point of that grid has melted
var melt := 0.0                   # path pieces and walls: 0 whole .. 1 gone
var dry := 0.0                    # puddles and mud: 0 full .. 1 gone
var blown := false                # ...dried by wind (no steam)
var wet := 0.0                    # built earth: seconds it stays slick
var heated_here := false          # this machine's player melts it, so this machine makes the melt water
var _pools := 0                   # puddles left in this rink's melted parts so far
var _puff_t := 0.0
var _support_due := false


func _ready() -> void:
	add_to_group("structure")
	add_to_group(element)


func _exit_tree() -> void:
	if not dying and is_queued_for_deletion():
		NetHook.freed(self)
		_drop_rinks()


func _physics_process(delta: float) -> void:
	if lifetime > 0.0 and not dying:
		age += delta
		if age >= lifetime:
			if element == "water" and not ground.is_empty() and Drape.on_earth(ground) and dry < 0.5:
				turn_to_mud()
			else:
				destroy(melt > 0.0)
	if wet > 0.0:
		wet = maxf(0.0, wet - delta)
		_show_wet()
	_puff_t -= delta


func hit(amount: float, by: String) -> void:
	if dying:
		return
	match element:
		"ice":
			if by == "fire":
				destroy(true)
			elif by == "earth" or by == "slam":
				destroy(false)
		"water":
			if by == "fire":
				destroy(false)
			elif by == "ice":
				freeze()
		"mud":
			if by == "fire":
				destroy(false)
		"earth":
			if by == "fire" or by == "slam":
				hp -= amount
				if hp <= 0.0:
					destroy(false)
				else:
					NetHook.damaged(self)


func freeze() -> void:
	NetHook.froze(self)
	var fx = load("res://scripts/fx.gd")
	remove_from_group(element)
	element = "ice"
	add_to_group("ice")
	age = 0.0
	lifetime = 20.0
	kind = "sheet"
	dry = 0.0
	set_meta("net_extra", ground)
	_lay_mesh()
	var v := get_node_or_null("Visual")
	if v:
		v.free()
	fx.build_visual(self, "ice", "sheet", size)


## A puddle that dried up by itself leaves the ground under it slick for a while. The same piece
## goes on as mud, on every machine by itself, like the drying.
func turn_to_mud() -> void:
	remove_from_group(element)
	element = "mud"
	kind = "mud"
	add_to_group("mud")
	age = 0.0
	lifetime = MUD_TIME
	var v := get_node_or_null("Visual")
	if v:
		v.free()
	load("res://scripts/fx.gd").build_visual(self, "mud", "mud", size)


## Work out the grid of a piece that lies on the ground, and its collision from the same grid.
## Called before the visual is built (the looks draw `mesh_data`).
func _lay_mesh() -> void:
	if ground.is_empty():
		return
	var r := size.x * 0.5
	var at := transform.origin if not is_inside_tree() else global_position
	var what := "sheet" if kind == "sheet" else ("mud" if Drape.on_earth(ground) else "water")
	var lift := size.y * 0.5 + (0.005 if kind == "sheet" else 0.0)
	mesh_data = Drape.arrays(ground, r, what, Drape.seed_of(at), lift)
	if kind == "sheet":
		mask.resize(mesh_data[Mesh.ARRAY_VERTEX].size())
		mask.fill(0)
	else:
		mask.clear()
	_lay_collision(what)


func _lay_collision(what: String) -> void:
	var cs: CollisionShape3D = get_child(0)
	if not (cs.shape is ConcavePolygonShape3D):
		cs.shape = ConcavePolygonShape3D.new()
	cs.shape.set_faces(Drape.faces(mesh_data, what, size.x * 0.5))


func destroy(leave_puddle := false) -> void:
	if dying:
		return
	dying = true
	NetHook.destroyed(self, leave_puddle)
	_settle_puddles()
	_drop_rinks()
	for c in get_children():
		if c is CollisionShape3D:
			c.set_deferred("disabled", true)
	# Online, only the player who melted the piece makes the puddle; it then appears for everyone.
	if leave_puddle and not NetHook.applying() and (melt <= 0.0 or heated_here):
		_try_puddle(global_position)
	destroyed.emit(leave_puddle)
	var t := create_tween()
	t.tween_property(self, "scale", Vector3.ONE * 0.01, 0.25)
	t.tween_callback(queue_free)


## Water cannot hang in the air. A puddle lying on this piece (a geyser on a pillar top or on
## an ice path in the sky, melt water on a ramp) sinks onto whatever is just under the piece,
## or drains away when there is nothing there. Runs on every machine when the piece breaks.
func _settle_puddles() -> void:
	if element == "water" or not is_inside_tree():
		return
	var space := get_world_3d().direct_space_state
	for w in get_tree().get_nodes_in_group("water"):
		if w == self or w.get("dying") != false \
				or w.global_position.distance_to(global_position) > reach + w.reach + 1.0:
			continue
		var from: Vector3 = w.global_position
		var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 0.6, 1)
		q.exclude = [w.get_rid()]
		var res := space.intersect_ray(q)
		if res.is_empty() or res.collider != self:
			continue   # it does not rest on this piece
		q.exclude = [w.get_rid(), get_rid()]
		q.to = from + Vector3.DOWN * 1.0
		res = space.intersect_ray(q)
		if not res.is_empty() and res.normal.y >= 0.7 and not res.collider.is_in_group("water") \
				and w.lie_again([get_rid()]):
			pass
		else:
			w.age = maxf(w.age, w.lifetime)   # counts as dried up: no steam, nothing sent online
			w.destroy(false)


func _try_puddle(at: Vector3) -> void:
	var q := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.5, at + Vector3.DOWN * 3.0, 1)
	var skip: Array[RID] = [get_rid()]
	for m in get_tree().get_nodes_in_group("mud"):
		skip.append(m.get_rid())
	q.exclude = skip
	var res := get_world_3d().direct_space_state.intersect_ray(q)
	if res.is_empty() or res.normal.y < 0.7:
		return
	var col = res.collider
	if col.is_in_group("ice") or col.is_in_group("water"):
		return
	for w in get_tree().get_nodes_in_group("water"):
		if w.global_position.distance_to(res.position) < 2.0:
			return
	if col.has_method("soak"):
		col.soak(WET_TIME)
	load("res://scripts/fx.gd").puddle(get_parent(), res.position)


# ------------------------------------------------------------------ gradual changes

## Shortest distance from the stretch a..b to this piece's box (or disc).
func gap_to(a: Vector3, b: Vector3) -> float:
	var inv := global_transform.affine_inverse()
	var half := size * 0.5
	var la := inv * a
	var lb := inv * b
	var disc := kind in ["sheet", "puddle", "mud", "disc"]
	var best := INF
	for i in 6:
		var l := la.lerp(lb, i / 5.0)
		var c := l.clamp(-half, half)
		if disc:
			var flat := Vector2(l.x, l.z).limit_length(half.x)
			c = Vector3(flat.x, clampf(l.y, -0.6, 0.6) if not ground.is_empty() else c.y, flat.y)
		best = minf(best, l.distance_to(c))
	return best


## A flame from `a` to `b` plays on this piece. `dose` is 1 for "enough to melt it right there".
func heat(a: Vector3, b: Vector3, radius: float, dose: float) -> void:
	if dying:
		return
	if element == "ice" and not mask.is_empty():
		var inv := global_transform.affine_inverse()
		var left := _burn(inv * a, inv * b, radius, dose)
		if left < 0.0:
			return
		heated_here = true
		NetHook.changed(self, "heat", [inv * a, inv * b, radius, dose])
		if left < RINK_END:
			destroy(true)
			return
		# melt water gathers in the hole; at most two pools per rink
		if left < 0.8 - 0.35 * _pools and _pools < 2:
			var flat: Vector3 = inv * ((a + b) * 0.5)
			flat = Vector3(flat.x, 0.0, flat.z).limit_length(size.x * 0.3)
			_pools += 1
			_try_puddle(global_transform * flat)
		return
	var k := minf(1.0, 1.6 * (1.0 - gap_to(a, b) / radius))
	if k <= 0.0:
		return
	match element:
		"ice":
			heated_here = true
			_set_melt(melt + dose * k)
			NetHook.changed(self, "melt", [melt])
			if melt >= 1.0:
				destroy(true)
		"water", "mud":
			_set_dry(dry + dose * k * 0.8, false)
			NetHook.changed(self, "dry", [dry, false])
			if dry >= 1.0:
				destroy(false)
		"earth":
			if wet > 0.0:
				wet = maxf(0.0, wet - dose * k * WET_TIME * 0.6)
				_puff()
				NetHook.changed(self, "wet", [wet])


## Moving air over this piece. `local`: every machine has the same wind and works it out itself
## (an updraft), so nothing is sent.
func wind(a: Vector3, b: Vector3, radius: float, dose: float, local := false) -> void:
	if dying or element == "ice" or (element == "earth" and wet <= 0.0):
		return
	if gap_to(a, b) > radius:
		return
	if element == "earth":
		wet = maxf(0.0, wet - dose * WET_TIME)
		if not local:
			NetHook.changed(self, "wet", [wet])
		return
	if not local:
		NetHook.changed(self, "dry", [minf(dry + dose, 1.0), true])
	_set_dry(dry + dose, true)


## Water on built earth: slick until it has dried.
func soak(seconds: float) -> void:
	if dying or element != "earth":
		return
	wet = maxf(wet, seconds)
	_show_wet()
	NetHook.changed(self, "wet", [wet])


## A rink cast on this rink: whole again, with its full time. `quiet`: joined late, no flash.
func renew(seconds: float) -> void:
	if dying or element != "ice" or kind != "sheet":
		return
	age = 0.0
	lifetime = seconds
	_pools = 0
	if not ground.is_empty():
		_lay_mesh()
	var look = load("res://scripts/looks/ice_look.gd")
	look.sheet_mesh_changed(self)
	look.sheet_renewed(self)
	NetHook.changed(self, "renew", [seconds])


## Newer ice `over` lies here now: this rink melts away under it, a puddle is part of it. Every
## machine does this by itself (see Fx._make_room), so nothing is sent.
func give_way(over: Node3D) -> void:
	var r: float = over.size.x * 0.5
	var to := over.global_position - global_position
	if absf(to.dot(global_transform.basis.y)) > 1.5 or to.length() > r + size.x * 0.5:
		return
	var gone := false
	if mask.is_empty():
		gone = to.length() < r * 0.8
	else:
		var verts: PackedVector3Array = mesh_data[Mesh.ARRAY_VERTEX]
		var rel := over.global_transform.affine_inverse() * global_transform
		for i in verts.size():
			if over.covers(rel * verts[i]):
				mask[i] = 255
		_show_melt()
		gone = Drape.left_of(mesh_data, mask) < 0.2
	if gone:
		blown = true                 # (no steam)
		age = maxf(age, lifetime)
		destroy(false)


## Is this point (in the piece's own space) on the piece?
func covers(l: Vector3) -> bool:
	if absf(l.y) > 1.5 or ground.is_empty():
		return false
	var g := Drape.grid_of(size.x * 0.5)
	var s := int(round(fposmod(atan2(l.z, l.x), TAU) / TAU * g.x)) % g.x
	var reach_s := ground[2 + s * (1 + g.y)] / Drape.REACH_Q * Drape.outer_of(size.x * 0.5)
	return Vector2(l.x, l.z).length() < minf(reach_s, size.x * 0.5) - 1.1


## A change another player's machine made to this piece (checked: it comes from outside).
func apply_change(what: String, a: Array) -> void:
	if dying:
		return
	match what:
		"heat":
			if a.size() == 4 and a[0] is Vector3 and a[1] is Vector3 and a[2] is float and a[3] is float \
					and a[0].is_finite() and a[1].is_finite() and not mask.is_empty():
				_burn(a[0], a[1], clampf(a[2], 0.1, 40.0), clampf(a[3], 0.0, 5.0))
		"melt":
			if a.size() == 1 and a[0] is float and element == "ice" and a[0] > melt:
				_set_melt(a[0])
		"dry":
			if a.size() == 2 and a[0] is float and a[1] is bool and element in ["water", "mud"]:
				_set_dry(maxf(dry, a[0]), a[1])
		"wet":
			if a.size() == 1 and a[0] is float and element == "earth":
				wet = clampf(a[0], 0.0, 60.0)
				_show_wet()
		"renew":
			if a.size() == 1 and a[0] is float:
				renew(clampf(a[0], 0.1, 60.0))
		"lay":
			if a.size() == 2 and a[0] is Transform3D and a[0].is_finite() and Drape.valid(a[1], size.x * 0.5):
				_lie(a[0], a[1])


## The gradual state for somebody who joins now, or null when there is none.
func net_state():
	var melted := PackedByteArray()
	for v in mask:
		if v > 0:
			melted = mask
			break
	if melted.is_empty() and melt <= 0.0 and dry <= 0.0 and wet <= 0.0:
		return null
	return [melted, melt, dry, wet]


func set_net_state(a) -> void:
	if not (a is Array) or a.size() != 4 or not (a[0] is PackedByteArray) or not (a[1] is float) \
			or not (a[2] is float) or not (a[3] is float):
		return
	if not mask.is_empty() and a[0].size() == mask.size():
		mask = a[0]
		_show_melt()
	melt = clampf(a[1], 0.0, 1.0)     # (the time it has left was sent with the piece)
	dry = clampf(a[2], 0.0, 0.99)
	if element == "earth":
		wet = clampf(a[3], 0.0, 60.0)
		_show_wet()


func _burn(a: Vector3, b: Vector3, radius: float, dose: float) -> float:
	var before := mask.duplicate()
	var left := Drape.burn(mesh_data, mask, a, b, radius, dose)
	if left < 0.0:
		return left
	var cut := false
	for i in mask.size():
		if (before[i] >= 140) != (mask[i] >= 140):
			cut = true
			break
	_show_melt(cut)
	# drops and steam where the flame meets the ice
	var near: Vector3 = (a + b) * 0.5
	near = Vector3(near.x, 0.1, near.z)
	var flat := Vector2(near.x, near.z).limit_length(size.x * 0.45)
	_puff(global_transform * Vector3(flat.x, 0.1, flat.y), minf(radius, 2.5))
	return left


func _show_melt(cut := true) -> void:
	var cols: PackedColorArray = mesh_data[Mesh.ARRAY_COLOR]
	for i in cols.size():
		cols[i].g = mask[i] / 255.0
	mesh_data[Mesh.ARRAY_COLOR] = cols
	load("res://scripts/looks/ice_look.gd").sheet_mesh_changed(self)
	if cut:
		_lay_collision("sheet")


func _set_melt(v: float) -> void:
	melt = clampf(v, 0.0, 1.0)
	# The looks already show the end of a piece's life (pale, wet, thinning): melting brings it on.
	age = maxf(age, lifetime - MELT_TAIL * (1.0 - melt) - 0.02) if lifetime > 0.0 else age
	load("res://scripts/looks/ice_look.gd").time_left_changed(self)
	_puff()


func _set_dry(v: float, by_wind: bool) -> void:
	dry = clampf(v, 0.0, 1.0)
	blown = by_wind
	if blown:
		_puff(global_position, size.x * 0.4)
		if dry >= 1.0:
			age = maxf(age, lifetime)    # dried up: gone quietly, on every machine by itself
			destroy(false)
	elif dry < 1.0:
		_puff()


func _show_wet() -> void:
	var k := clampf(wet / WET_FADE, 0.0, 1.0)
	if absf(k - float(get_meta("wet_shown", 0.0))) < 0.02 and k != 0.0 and k != 1.0:
		return
	if k == float(get_meta("wet_shown", 0.0)):
		return
	set_meta("wet_shown", k)
	var rock := get_node_or_null("Visual/Rock")
	if rock != null:
		rock.set_instance_shader_parameter("wet", k)


## The bit of steam, drops or spray that says something is happening; a few a second at most.
func _puff(at := Vector3.INF, spread := 1.0) -> void:
	if _puff_t > 0.0 or not is_inside_tree():
		return
	_puff_t = 0.16
	if at == Vector3.INF:
		at = global_position
		spread = minf(size.x * 0.4, 2.0)
	var holder: Node = get_parent().get_parent() if get_parent().get_parent() != null else get_parent()
	load("res://scripts/looks/reactions.gd").puff(holder, self, at, spread)


# ------------------------------------------------------------------ what a rink rests on

## This piece is going: rinks that lay on it must not stay in the air. Decided by the machine
## that broke it; the others are told (or, when it ran out its time, each does it itself).
func _drop_rinks() -> void:
	if NetHook.applying() or not is_inside_tree() or element in ["water", "mud"] or kind == "sheet":
		return
	for s in get_tree().get_nodes_in_group("ice"):
		if s == self or s.get("kind") != "sheet" or s.dying or s._support_due or s.is_queued_for_deletion() \
				or s.global_position.distance_to(global_position) > reach + s.reach + 1.0:
			continue
		s._support_due = true
		s._check_support.call_deferred(get_rid())


func _check_support(gone: RID) -> void:
	_support_due = false
	if dying or not is_inside_tree() or is_queued_for_deletion():
		return
	var r := size.x * 0.5
	var laid := Drape.lay(get_parent(), global_position, r, size.y * 0.4, [gone], 0.5)
	if laid.is_empty():
		destroy(false)              # nothing under its middle any more
		return
	if not ground.is_empty() and not _shorter(laid.ground):
		return                      # it did not rest on that piece
	if ground.is_empty() or laid.xf.basis.y.angle_to(global_transform.basis.y) > 0.25 or _reach_of(laid.ground) < _reach_of(ground) * 0.5:
		destroy(false)              # most of it hung in the air: it breaks up
		return
	_lie(laid.xf, laid.ground)          # only an edge lost its footing: that edge goes
	NetHook.changed(self, "lay", [laid.xf, laid.ground])


## Does the ground end sooner anywhere than it did when this piece was laid?
func _shorter(now: PackedByteArray) -> bool:
	var grid := Drape.grid_of(size.x * 0.5)
	for s in grid.x:
		var i := 2 + s * (1 + grid.y)
		if now[i] < ground[i] - 6:
			return true
	return false


## Sum of the spokes: how much ground a piece covers.
func _reach_of(g: PackedByteArray) -> float:
	var grid := Drape.grid_of(size.x * 0.5)
	var sum := 0.0
	for s in grid.x:
		var k := g[2 + s * (1 + grid.y)] / Drape.REACH_Q
		sum += k * k
	return sum


## Lie on the ground again from where it is now (a puddle whose pillar broke). False: no ground.
func lie_again(gone: Array) -> bool:
	var laid := Drape.lay(get_parent(), global_position, size.x * 0.5, size.y * 0.5, gone, 1.2)
	if laid.is_empty():
		return false
	_lie(laid.xf, laid.ground)
	return true


func _lie(xf: Transform3D, bytes: PackedByteArray) -> void:
	var old := mask.duplicate()
	ground = bytes
	set_meta("net_extra", ground)
	global_transform = xf
	_lay_mesh()
	if kind == "sheet":
		if old.size() == mask.size():
			mask = old
		_show_melt()
	else:
		var v := get_node_or_null("Visual")
		if v:
			v.free()
		load("res://scripts/fx.gd").build_visual(self, element, kind, size)
	reset_physics_interpolation()

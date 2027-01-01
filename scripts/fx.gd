extends RefCounted
## Shared helpers: element colours, built structures.

const StructureScript = preload("res://scripts/structure.gd")
const UpdraftScript = preload("res://scripts/updraft.gd")
const NetHook = preload("res://scripts/net/hook.gd")   # multiplayer bridge; does nothing in solo play
const Drape = preload("res://scripts/looks/drape.gd")
const Gusts = preload("res://scripts/gusts.gd")
const Worn = preload("res://scripts/skins/worn.gd")

const COLORS := {
	"earth": Color(0.56, 0.41, 0.26),
	"ice": Color(0.62, 0.9, 1.0),
	"air": Color(0.85, 0.97, 0.92),
	"fire": Color(1.0, 0.45, 0.1),
	"water": Color(0.15, 0.45, 0.95),
	"mud": Color(0.34, 0.22, 0.15),      # wet ground a puddle leaves (not an element: see structure.gd)
}
const ALPHA := {"earth": 1.0, "ice": 0.8, "air": 0.3, "fire": 0.9, "water": 0.6, "mud": 0.8}
const MAX_STRUCTURES := 220

## Optional visual data for the piece about to be built, sent to other players with it
## (the ice kit uses it so remote ice paths join up like local ones). Cleared on use.
static var build_extra = null


static func mat(color: Color, alpha := 1.0, glow := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(color.r, color.g, color.b, alpha)
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = glow
	return m


## A basis whose Y axis points along `n` (for building things out of walls).
static func basis_from_up(n: Vector3) -> Basis:
	var ref := Vector3.FORWARD
	if absf(n.dot(ref)) > 0.9:
		ref = Vector3.RIGHT
	var x := n.cross(ref).normalized()
	var z := x.cross(n).normalized()
	return Basis(x, n, z)


## The look script for an element, if one exists: res://scripts/looks/<element>_look.gd
static func look_for(element: String):
	var path := "res://scripts/looks/%s_look.gd" % element
	if ResourceLoader.exists(path):
		return load(path)
	return null


## Builds the visible part of a structure under a child node called "Visual".
## An element's look script can take over by implementing:
##   static func structure_visual(visual: Node3D, structure: Node3D, kind: String, size: Vector3) -> bool
## (return true when handled). `size` is the full box extents; for discs it is
## (diameter, height, diameter). Local origin is the centre of the collision shape.
static func build_visual(s: Node3D, element: String, kind: String, size: Vector3) -> void:
	var v := Node3D.new()
	v.name = "Visual"
	s.add_child(v)
	# A piece is drawn in its builder's skin, now and whenever it is redrawn.
	var was = Worn.cur
	Worn.cur = Worn.for_piece(s, element)
	var look = look_for(element)
	var drawn: bool = look != null and look.has_method("structure_visual") and look.structure_visual(v, s, kind, size)
	if drawn:
		Worn.made(element + ":" + kind, v)
	Worn.cur = was
	if drawn:
		return
	var mi := MeshInstance3D.new()
	if kind in ["sheet", "puddle", "disc", "updraft"]:
		var cm := CylinderMesh.new()
		cm.top_radius = size.x * 0.5
		cm.bottom_radius = size.x * 0.5
		cm.height = size.y
		mi.mesh = cm
	else:
		var bm := BoxMesh.new()
		bm.size = size
		mi.mesh = bm
	if kind == "updraft":
		var m := mat(COLORS["air"], 0.14, 0.4)
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		mi.material_override = m
	else:
		mi.material_override = mat(COLORS[element], ALPHA[element])
	v.add_child(mi)


static func _finish(root: Node, s: Node3D, xf: Transform3D) -> void:
	# Placed BEFORE it enters the tree. A body that enters at the world origin and is moved
	# afterwards is still at the origin for the physics engine until the next tick, so a player
	# standing there (the spawn point) was "inside" every piece built anywhere that tick and the
	# built-ground safety in player.gd moved them onto it or broke the piece.
	if root is Node3D and root.is_inside_tree():
		s.transform = (root as Node3D).global_transform.affine_inverse() * xf
	else:
		s.transform = xf
	root.add_child(s)
	s.global_transform = xf
	s.reset_physics_interpolation()
	NetHook.built(s, xf, build_extra)
	build_extra = null
	# Online, only the machine that built the piece trims the oldest one (everyone is told).
	if root.get_child_count() > MAX_STRUCTURES and not NetHook.applying():
		# The oldest piece that is not already on its way out (so fast building cannot outrun the cap).
		for oldest in root.get_children():
			if oldest.has_method("destroy") and not oldest.dying:
				oldest.destroy(false)
				break


## kind: what the piece is, so looks can style it ("pillar", "ramp", "path", "wall", ...).
static func box_structure(root: Node, xf: Transform3D, size: Vector3, element: String,
		hp := 100.0, lifetime := -1.0, kind := "box"):
	var s = StructureScript.new()
	s.element = element
	s.kind = kind
	s.size = size
	s.hp = hp
	s.lifetime = lifetime
	s.reach = size.length() * 0.5
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	s.add_child(cs)
	build_visual(s, element, kind, size)
	_finish(root, s, xf)
	return s


## Rinks, puddles and mud lie on the ground under `pos` and follow its shape (drape.gd).
## `laid`: [Transform3D, bytes] when another machine has measured the ground already.
static func disc_structure(root: Node, pos: Vector3, radius: float, height: float,
		element: String, lifetime := -1.0, kind := "disc", laid = null):
	var s = StructureScript.new()
	s.element = element
	s.kind = kind
	s.size = Vector3(radius * 2.0, height, radius * 2.0)
	s.lifetime = lifetime
	s.reach = radius
	var cs := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = radius
	shape.height = height
	cs.shape = shape
	s.add_child(cs)
	var xf := Transform3D(Basis.IDENTITY, pos)
	if kind in ["sheet", "puddle", "mud"]:
		if laid != null:
			xf = laid[0]
			if Drape.valid(laid[1], radius):
				s.ground = laid[1]
		elif root is Node3D:
			var found := Drape.lay(root, pos, radius, height * (0.4 if kind == "sheet" else 0.5))
			if not found.is_empty():
				xf = found.xf
				s.ground = found.ground
		if not s.ground.is_empty():
			s.transform = xf
			s._lay_mesh()
			build_extra = s.ground      # the others get the measured ground, not just the spot
	build_visual(s, element, kind, s.size)
	_finish(root, s, xf)
	_make_room(s)
	return s


## One layer of water or ice at a time: where a new rink lies, older rinks give way; a new
## puddle takes the place of mud and cools what was burning there. Every machine does this by
## itself when the piece appears.
static func _make_room(s: Node3D) -> void:
	if not s.is_inside_tree():
		return
	var at := s.global_position
	if s.kind == "puddle":
		douse(s.get_tree(), at, s.reach + 0.5)
		for m in s.get_tree().get_nodes_in_group("mud"):
			if m != s and not m.dying and m.global_position.distance_to(at) < s.reach:
				m.age = m.lifetime
	elif s.kind == "sheet" and not s.ground.is_empty():
		# (a moment later, when the new ice has grown over the place)
		var sid := s.get_instance_id()
		s.create_tween().tween_callback(func(): _yield_to(sid)).set_delay(0.35)


static func _yield_to(sid: int) -> void:
	var s = instance_from_id(sid)
	if s == null or s.dying or not s.is_inside_tree():
		return
	for o in s.get_tree().get_nodes_in_group("ice") + s.get_tree().get_nodes_in_group("water"):
		if o == s or o.dying or o.get_index() > s.get_index():
			continue
		if o.kind in ["sheet", "puddle"]:
			# the newer sheet is drawn a hair above the older one, which still reaches in under its rim
			if o.kind == "sheet" and s.global_position.distance_to(o.global_position) < s.reach + o.reach:
				var mine = s.get_node_or_null("Visual")
				var under = o.get_node_or_null("Visual")
				if mine != null and under != null:
					mine.position.y = maxf(mine.position.y, under.position.y + 0.02)
			if not s.has_meta("joined"):
				o.give_way(s)


static func puddle(root: Node, pos: Vector3, radius := 2.6):
	return disc_structure(root, pos + Vector3.UP * 0.03, radius, 0.06, "water", 25.0, "puddle")


static func updraft(root: Node, pos: Vector3) -> void:
	var a = UpdraftScript.new()
	a.collision_layer = 0
	a.collision_mask = 2
	var cs := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = 3.0
	shape.height = 24.0
	cs.shape = shape
	cs.position = Vector3(0, 12, 0)
	a.add_child(cs)
	# Visual origin is the base of the column; it is 6 m wide and 24 m tall.
	build_visual(a, "air", "updraft", Vector3(6.0, 24.0, 6.0))
	a.get_node("Visual").position = Vector3(0, 12, 0)
	root.add_child(a)
	a.global_position = pos
	Gusts.mark(a, pos, pos + Vector3.UP * 24.0, 3.0)      # fans a fire player's flames
	NetHook.built(a, Transform3D(Basis.IDENTITY, pos))


## Slide a freshly built piece into place (earth rising out of the ground).
static func rise(s: Node3D, to: Vector3, dur: float) -> void:
	NetHook.rising(s, to, dur)
	# Moved on physics ticks, in step with the bodies it can touch: at a low frame rate an
	# idle-time tween would jump the piece metres at once, straight through a player.
	s.create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS).tween_property(s, "global_position", to, dur)


## Remove built pieces. Solo: all of them. In an online game: only the ones you built.
static func clear_builds(root: Node) -> void:
	for c in root.get_children():
		if not NetHook.keeps(c):
			c.queue_free()


## Hit every built structure near a point. `by` is fire / earth / slam / ice.
## Fire is heat: it takes the ice and water it reaches, and only bites a piece out of a rink.
static func damage_radius(tree: SceneTree, pos: Vector3, radius: float, amount: float, by: String) -> void:
	for s in tree.get_nodes_in_group("structure"):
		if not is_instance_valid(s):
			continue
		if by == "fire" and s.element != "earth":
			if s.element == "ice" and not s.mask.is_empty():
				s.heat(pos, pos, radius, 2.4)
			elif s.gap_to(pos, pos) <= radius:
				s.hit(amount, by)
			continue
		if s.global_position.distance_to(pos) <= radius + s.reach:
			s.hit(amount, by)
			if by == "fire" and s.wet > 0.0:
				s.heat(pos, pos, radius, 2.0)


## A flame from `a` to `b` for a moment: melts ice, boils water, bakes mud. See structure.gd.
static func heat(tree: SceneTree, a: Vector3, b: Vector3, radius: float, dose: float) -> void:
	for s in _along(tree, a, b, radius):
		s.heat(a, b, radius, dose)


## Moving air from `a` to `b`: dries puddles, mud and wet earth.
static func wind(tree: SceneTree, a: Vector3, b: Vector3, radius: float, dose: float, local := false) -> void:
	for s in _along(tree, a, b, radius):
		s.wind(a, b, radius, dose, local)


static func _along(tree: SceneTree, a: Vector3, b: Vector3, radius: float) -> Array:
	var out := []
	var mid := (a + b) * 0.5
	var far := a.distance_to(b) * 0.5 + radius + 0.5
	for s in tree.get_nodes_in_group("structure"):
		if not s.dying and s.global_position.distance_to(mid) <= far + s.reach \
				and (s.element != "earth" or s.wet > 0.0):
			out.append(s)
	return out


## Water lands at `pos`: built earth there gets slick.
static func soak(tree: SceneTree, pos: Vector3, radius: float) -> void:
	for s in tree.get_nodes_in_group("earth"):
		if not s.dying and s.gap_to(pos, pos) <= radius:
			s.soak(s.WET_TIME)


## ...and whatever still burns there goes out: scorch marks and the flames trailing behind a
## fire player. Drawing only, so every machine does it when it shows the water.
static func douse(tree: SceneTree, pos: Vector3, radius: float) -> void:
	for f in tree.get_nodes_in_group("burning"):
		f.douse(pos, radius)


## Rising rock breaks the ice it comes up through: everything the finished piece (a box, `xf` its
## resting place) touches. `foot`: for a ramp, the height its columns stand on.
static func shatter_ice(root: Node3D, xf: Transform3D, size: Vector3, foot := NAN) -> void:
	var q := PhysicsShapeQueryParameters3D.new()
	var half := size * 0.5 + Vector3.ONE * 0.15
	var pts := PackedVector3Array()
	for i in 8:
		var c := Vector3(half.x if i & 1 else -half.x, half.y if i & 2 else -half.y, half.z if i & 4 else -half.z)
		var w := xf * c
		if not is_nan(foot) and not i & 2:
			w.y = minf(w.y, foot - 0.3)     # the columns under it reach the ground
		pts.append(w)
	var sh := ConvexPolygonShape3D.new()
	sh.points = pts
	q.shape = sh
	q.collision_mask = 1
	for h in root.get_world_3d().direct_space_state.intersect_shape(q, 64):
		if h.collider != null and h.collider.is_in_group("ice"):
			h.collider.hit(999.0, "earth")


## Ray that looks straight through built ice (rock grows from the ground under it).
static func ray_past_ice(root: Node3D, a: Vector3, b: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(a, b, 1)
	var skip: Array[RID] = []
	for i in 40:
		var hit := root.get_world_3d().direct_space_state.intersect_ray(q)
		if hit.is_empty() or not hit.collider.is_in_group("ice"):
			return hit
		skip.append(hit.rid)
		q.exclude = skip
	return {}

extends RefCounted
## Shared helpers: element colours, built structures, simple placeholder effects.

const StructureScript = preload("res://scripts/structure.gd")
const UpdraftScript = preload("res://scripts/updraft.gd")
const NetHook = preload("res://scripts/net/hook.gd")   # multiplayer bridge; does nothing in solo play

const COLORS := {
	"earth": Color(0.56, 0.41, 0.26),
	"ice": Color(0.62, 0.9, 1.0),
	"air": Color(0.85, 0.97, 0.92),
	"fire": Color(1.0, 0.45, 0.1),
	"water": Color(0.15, 0.45, 0.95),
}
const ALPHA := {"earth": 1.0, "ice": 0.8, "air": 0.3, "fire": 0.9, "water": 0.6}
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
	var look = look_for(element)
	if look != null and look.has_method("structure_visual") and look.structure_visual(v, s, kind, size):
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


static func disc_structure(root: Node, pos: Vector3, radius: float, height: float,
		element: String, lifetime := -1.0, kind := "disc"):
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
	build_visual(s, element, kind, s.size)
	_finish(root, s, Transform3D(Basis.IDENTITY, pos))
	return s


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
static func damage_radius(tree: SceneTree, pos: Vector3, radius: float, amount: float, by: String) -> void:
	for s in tree.get_nodes_in_group("structure"):
		if is_instance_valid(s) and s.global_position.distance_to(pos) <= radius + s.reach:
			s.hit(amount, by)


## Expanding, fading ball. Stand-in for every particle effect for now.
static func puff(root: Node, pos: Vector3, color: Color, size := 1.0, life := 0.35) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = SphereMesh.new()
	var m := mat(color, 0.7, 1.5)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	mi.global_position = pos
	mi.scale = Vector3.ONE * size * 0.4
	mi.reset_physics_interpolation()
	var t := mi.create_tween()
	t.set_parallel(true)
	t.tween_property(mi, "scale", Vector3.ONE * size, life)
	t.tween_property(m, "albedo_color:a", 0.0, life)
	t.chain().tween_callback(mi.queue_free)


## Flat expanding shockwave ring.
static func ring(root: Node, pos: Vector3, color: Color, radius := 7.0) -> void:
	var mi := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.height = 0.15
	mi.mesh = mesh
	var m := mat(color, 0.6, 1.0)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	mi.global_position = pos + Vector3.UP * 0.1
	mi.reset_physics_interpolation()
	var t := mi.create_tween()
	t.set_parallel(true)
	t.tween_property(mi, "scale", Vector3(radius * 2.0, 1.0, radius * 2.0), 0.3)
	t.tween_property(m, "albedo_color:a", 0.0, 0.3)
	t.chain().tween_callback(mi.queue_free)


## Stretch a unit-length box mesh (long axis = Z) between two points.
static func stretch_between(mi: MeshInstance3D, a: Vector3, b: Vector3) -> void:
	var d := b - a
	var length := d.length()
	if length < 0.01:
		return
	var up := Vector3.UP
	if absf(d.normalized().y) > 0.99:
		up = Vector3.RIGHT
	var bs := Basis.looking_at(d, up)
	mi.global_transform = Transform3D(Basis(bs.x, bs.y, bs.z * length), (a + b) * 0.5)

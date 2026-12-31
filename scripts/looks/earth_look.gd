extends RefCounted
## EARTH look: every pillar and ramp is a cluster of uneven hexagonal columns
## (terracotta canyon palette), one generated mesh per piece. Pieces assemble with a
## staggered rise-overshoot-settle and crumble into chunks when destroyed.

const Mesher = preload("res://scripts/looks/earth/earth_mesh.gd")
const EarthFx = preload("res://scripts/looks/earth/earth_fx.gd")

const BUILD_TIME := {"pillar": 0.46, "ramp": 0.5}
const RISE := {"pillar": 2.2, "ramp": 1.1}
const CRUMBLE_TIME := 0.75

static var _count := 0


static func structure_visual(visual: Node3D, structure: Node3D, kind: String, size: Vector3) -> bool:
	if kind != "pillar" and kind != "ramp":
		return false
	var mi := MeshInstance3D.new()
	mi.name = "Rock"
	mi.material_override = Mesher.material()
	mi.extra_cull_margin = 9.0
	mi.set_instance_shader_parameter("build", 0.0)
	mi.set_instance_shader_parameter("crumble", 0.0)
	mi.set_instance_shader_parameter("rise", RISE[kind])
	visual.add_child(mi)
	_count += 1
	var variant := _count
	# The piece is placed in the world right after this call, and the ramp needs to know
	# which way is down, so the mesh is chosen at the end of the frame.
	(func(): _finish(structure, mi, kind, size, variant)).call_deferred()
	structure.connect("destroyed", func(_melted): _crumble(visual, structure, mi, size), CONNECT_ONE_SHOT)
	return true


static func _finish(structure: Node3D, mi: MeshInstance3D, kind: String, size: Vector3, variant: int) -> void:
	if not is_instance_valid(mi) or not is_instance_valid(structure) or not mi.is_inside_tree():
		return
	if kind == "ramp":
		var up_local: Vector3 = structure.global_transform.basis.orthonormalized().inverse() * Vector3.UP
		mi.mesh = Mesher.ramp_mesh(size, up_local, variant)
	else:
		mi.mesh = Mesher.pillar_mesh(size, variant)
		# Quarter turns keep the cluster inside the square footprint and add variety.
		mi.rotation.y = (variant / Mesher.VARIANTS % 4) * PI * 0.5
	var tw := mi.create_tween()
	tw.tween_method(func(x: float): mi.set_instance_shader_parameter("build", x), 0.0, 1.0, BUILD_TIME[kind])


## Columns break into chunks that tip outward, drop and shrink, instead of the default
## whole-piece shrink. The visual is moved out of the dying structure so it can outlive it.
static func _crumble(visual: Node3D, structure: Node3D, mi: MeshInstance3D, size: Vector3) -> void:
	if not is_instance_valid(visual) or not is_instance_valid(structure) or not visual.is_inside_tree():
		return
	var holder: Node = structure.get_parent()
	if holder != null and holder.get_parent() != null:
		holder = holder.get_parent()     # beside "Structures", so the piece count is not inflated
	if holder == null:
		return
	var xf := visual.global_transform
	visual.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	structure.remove_child(visual)
	holder.add_child(visual)
	visual.global_transform = xf
	EarthFx.crumble_burst(holder, xf, size)
	if not is_instance_valid(mi):
		visual.queue_free()
		return
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.set_instance_shader_parameter("build", 1.0)
	var tw := visual.create_tween()
	tw.tween_method(func(x: float): mi.set_instance_shader_parameter("crumble", x), 0.0, 1.0, CRUMBLE_TIME)
	tw.tween_callback(visual.queue_free)

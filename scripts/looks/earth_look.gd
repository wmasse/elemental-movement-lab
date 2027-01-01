extends RefCounted
## EARTH look: every pillar and ramp is a cluster of uneven hexagonal columns
## (terracotta canyon palette), one generated mesh per piece. Pieces assemble with a
## staggered rise-overshoot-settle and crumble into chunks when destroyed.

const Mesher = preload("res://scripts/looks/earth/earth_mesh.gd")
const EarthFx = preload("res://scripts/looks/earth/earth_fx.gd")

const Worn = preload("res://scripts/skins/worn.gd")      # the skin these effects wear

const BUILD_TIME := {"pillar": 0.46, "ramp": 0.5}
const RISE := {"pillar": 2.2, "ramp": 1.1}
const CRUMBLE_TIME := 0.75
const RAMP_RISE_GUESS := 3.0   # how far below its place the kit starts a ramp (checked after)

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
	# The callbacks below hold node ids, not nodes: a piece can be cleared before they run,
	# and a lambda that captured a node which has been freed logs an error when it is called.
	var sid := structure.get_instance_id()
	var mid := mi.get_instance_id()
	var vid := visual.get_instance_id()
	var skin = Worn.cur                     # (somebody else may be acting by then)
	(func(): Worn.with(skin, func(): _finish(sid, mid, kind, size, variant))).call_deferred()
	structure.connect("destroyed", func(_melted): Worn.with(skin, func(): _crumble(vid, sid, mid, size)), CONNECT_ONE_SHOT)
	return true


static func _finish(sid: int, mid: int, kind: String, size: Vector3, variant: int) -> void:
	var structure := instance_from_id(sid) as Node3D
	var mi := instance_from_id(mid) as MeshInstance3D
	if mi == null or structure == null or not mi.is_inside_tree():
		return
	var skin = Worn.cur
	var up_local: Vector3 = structure.global_transform.basis.orthonormalized().inverse() * Vector3.UP
	if kind == "ramp":
		# The piece is still below its resting place (it rises there); guess where it will
		# stop so the columns can be made long enough to stand on the ground under them.
		var rest: Vector3 = structure.global_position + Vector3.UP * RAMP_RISE_GUESS
		mi.mesh = Mesher.ramp_mesh(size, up_local, variant, _ramp_base(structure, size, rest))
	else:
		mi.mesh = Mesher.pillar_mesh(size, variant)
		# Quarter turns keep the cluster inside the square footprint and add variety.
		mi.rotation.y = (variant / Mesher.VARIANTS % 4) * PI * 0.5
	var tw := mi.create_tween()
	tw.tween_method(func(x: float): mi.set_instance_shader_parameter("build", x), 0.0, 1.0, BUILD_TIME[kind])
	if kind == "ramp":
		# Once it has settled, check the guess against where it really is.
		tw.tween_callback(func():
			var st := instance_from_id(sid) as Node3D    # gone if the ramp crumbled while assembling
			if st == null or st.dying or not st.is_inside_tree():
				return
			var was = Worn.cur
			Worn.cur = skin
			var mesh := Mesher.ramp_mesh(size, up_local, variant, _ramp_base(st, size, st.global_position))
			Worn.cur = was
			if mesh != mi.mesh:
				mi.mesh = mesh)


## How far below the ramp's foot its columns must reach to stand on whatever is under the
## ramp (terrain, a ledge, other builds). `rest` is the ramp's centre once it has risen.
static func _ramp_base(structure: Node3D, size: Vector3, rest: Vector3) -> float:
	var world := structure.get_world_3d()
	if world == null:
		return 0.9
	var space := world.direct_space_state
	if space == null:
		return 0.9
	var bs := structure.global_transform.basis.orthonormalized()
	var low_y := rest.y + size.y * 0.5 * bs.y.y - absf(bs.z.y) * size.z * 0.5
	var need := 0.9
	for ix in [-1.0, 0.0, 1.0]:
		for iz in [-1.0, -0.33, 0.33, 1.0]:
			var top: Vector3 = rest + bs * Vector3(ix * size.x * 0.5, size.y * 0.5, iz * size.z * 0.5)
			var q := PhysicsRayQueryParameters3D.create(top + Vector3.UP * 3.0, top + Vector3.DOWN * 40.0, 1)
			q.exclude = [structure.get_rid()]
			var hit := space.intersect_ray(q)
			if hit.is_empty():
				need = maxf(need, 8.0)      # nothing below: hang a good length of rock
			else:
				need = maxf(need, low_y - hit.position.y + 0.6)
	return minf(need, 40.0)


## Columns break into chunks that tip outward, drop and shrink, instead of the default
## whole-piece shrink. The visual is moved out of the dying structure so it can outlive it.
static func _crumble(vid: int, sid: int, mid: int, size: Vector3) -> void:
	var visual := instance_from_id(vid) as Node3D
	var structure := instance_from_id(sid) as Node3D
	var mi := instance_from_id(mid) as MeshInstance3D
	if visual == null or structure == null or not visual.is_inside_tree():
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
	if mi == null:
		visual.queue_free()
		return
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.set_instance_shader_parameter("build", 1.0)
	var tw := visual.create_tween()
	tw.tween_method(func(x: float): mi.set_instance_shader_parameter("crumble", x), 0.0, 1.0, CRUMBLE_TIME)
	tw.tween_callback(visual.queue_free)

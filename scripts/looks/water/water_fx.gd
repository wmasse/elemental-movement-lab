extends RefCounted
## Shared pieces of the water kit's look: shader cache, one-shot splash rings, steam, geyser.

const DIR := "res://scripts/looks/water/"

static var _shaders := {}
static var _meshes := {}


static func shader(name: String) -> Shader:
	if not _shaders.has(name):
		_shaders[name] = load(DIR + name + ".gdshader")
	return _shaders[name]


static func material(name: String, params := {}) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = shader(name)
	for k in params:
		m.set_shader_parameter(k, params[k])
	return m


## A basis whose Y axis points along `n`.
static func basis_up(n: Vector3) -> Basis:
	var ref := Vector3.FORWARD
	if absf(n.dot(ref)) > 0.9:
		ref = Vector3.RIGHT
	var x := n.cross(ref).normalized()
	var z := x.cross(n).normalized()
	return Basis(x, n, z)


## Unit quad lying in the XZ plane, facing +Y.
static func flat_quad() -> Mesh:
	if not _meshes.has("flat"):
		var pm := PlaneMesh.new()
		pm.size = Vector2.ONE
		_meshes["flat"] = pm
	return _meshes["flat"]


## Tube lattice for shaders that shape it themselves: UV.x runs around, UV.y along.
static func tube(rings: int, sides: int) -> ArrayMesh:
	var key := "tube%d_%d" % [rings, sides]
	if _meshes.has(key):
		return _meshes[key]
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	for i in rings + 1:
		for j in sides + 1:
			verts.append(Vector3.ZERO)
			uvs.append(Vector2(float(j) / sides, float(i) / rings))
	for i in rings:
		for j in sides:
			var a := i * (sides + 1) + j
			var b := a + sides + 1
			idx.append_array([a, b, a + 1, a + 1, b, b + 1])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	mesh.custom_aabb = AABB(Vector3.ONE * -5000.0, Vector3.ONE * 10000.0)
	_meshes[key] = mesh
	return mesh


static func _fx_node(root: Node, mesh: Mesh, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	root.add_child(mi)
	return mi


## Drawn splash ring lying on a surface; grows to `radius` and breaks up.
static func ring(root: Node, pos: Vector3, normal: Vector3, radius: float, life := 0.4, delay := 0.0) -> void:
	var mat := material("ring", {"t": 0.0, "seed": randf() * 20.0})
	var mi := _fx_node(root, flat_quad(), mat)
	mi.global_transform = Transform3D(basis_up(normal).scaled(Vector3.ONE * radius * 2.0), pos + normal * 0.05)
	var tw := mi.create_tween()
	if delay > 0.0:
		mi.visible = false
		tw.tween_interval(delay)
		tw.tween_callback(mi.show)
	tw.tween_method(func(v: float): mat.set_shader_parameter("t", v), 0.0, 1.0, life)
	tw.tween_callback(mi.queue_free)


## Rising drawn steam wisps (a puddle boiled away). One node.
static func steam(root: Node, pos: Vector3, radius: float) -> void:
	var count := 7
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	var qm := QuadMesh.new()
	qm.size = Vector2(1.0, 2.2)
	mm.mesh = qm
	mm.instance_count = count
	for i in count:
		var a := TAU * (float(i) / count) + randf() * 0.6
		var d := radius * sqrt(randf()) * 0.75
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(cos(a) * d, 0.0, sin(a) * d)))
		mm.set_instance_custom_data(i, Color(randf(), randf(), 0.0, 0.0))
	mm.custom_aabb = AABB(Vector3(-radius - 2.0, -1.0, -radius - 2.0), Vector3(radius * 2.0 + 4.0, 9.0, radius * 2.0 + 4.0))
	var mat := material("steam", {"t": 0.0, "rise": 3.2})
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	root.add_child(mmi)
	mmi.global_position = pos
	var tw := mmi.create_tween()
	tw.tween_method(func(v: float): mat.set_shader_parameter("t", v), 0.0, 1.0, 1.5)
	tw.tween_callback(mmi.queue_free)

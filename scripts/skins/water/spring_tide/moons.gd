extends RefCounted
## "Spring Tide": the moons its figure and its effects are made of. Meshes are made once and shared.

const DIR := "res://scripts/skins/water/spring_tide/"

static var _meshes := {}


static func sphere(segments := 20) -> Mesh:
	var key := "s%d" % segments
	if not _meshes.has(key):
		var m := SphereMesh.new()
		m.radius = 1.0
		m.height = 2.0
		m.radial_segments = segments
		m.rings = segments / 2
		_meshes[key] = m
	return _meshes[key]


## A moon of radius 1: scale it. near = [m where it is gone, m where it is whole] from the eye.
static func moon(phase: float, near := [0.0, 0.001], segments := 20) -> MeshInstance3D:
	var body := ShaderMaterial.new()
	body.shader = load(DIR + "moon.gdshader")
	var ink := ShaderMaterial.new()
	ink.shader = body.shader
	ink.set_shader_parameter("outline", 1.0)
	body.next_pass = ink
	for m in [body, ink]:
		m.set_shader_parameter("near0", near[0])
		m.set_shader_parameter("near1", near[1])
	body.set_shader_parameter("phase", phase)
	var mi := MeshInstance3D.new()
	mi.mesh = sphere(segments)
	mi.material_override = body
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


static func set_phase(mi: MeshInstance3D, phase: float) -> void:
	mi.material_override.set_shader_parameter("phase", phase)


static func set_fade(mi: MeshInstance3D, fade: float) -> void:
	mi.material_override.set_shader_parameter("fade", fade)
	mi.material_override.next_pass.set_shader_parameter("fade", fade)


## A crescent collar round the z axis, its horns open upward (y): what a zip is strung with.
static func collar() -> ArrayMesh:
	if _meshes.has("collar"):
		return _meshes["collar"]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 22
	var sec := [[1.0, 0.0], [0.30, 1.0], [-1.0, 0.0], [0.30, -1.0]]
	var at := func(i: int, k: int) -> Vector3:
		var t := float(i) / n
		var q := pow(maxf(sin(PI * t), 0.0), 1.1)
		var a := -PI * 0.5 + 2.45 * (2.0 * t - 1.0)
		var d := Vector3(cos(a), sin(a), 0.0)
		var s: Array = sec[k % 4]
		return d * (0.30 + 0.03 * (1.0 - q) + (0.088 * q + 0.002) * s[0]) + Vector3(0, 0, (0.034 * q + 0.002) * s[1])
	for i in n:
		for k in 4:
			var q := [at.call(i, k), at.call(i + 1, k), at.call(i + 1, k + 1), at.call(i, k + 1)]
			var nrm: Vector3 = (q[1] - q[0]).cross(q[3] - q[0]).normalized()
			if nrm.length() < 0.5:
				nrm = (q[2] - q[1]).cross(q[3] - q[2]).normalized()
			var mid: Vector3 = (q[0] + q[1] + q[2] + q[3]) * 0.25
			var c: Vector3 = (at.call(i, 0) + at.call(i, 2)) * 0.5
			var flip := nrm.dot(mid - c) < 0.0
			if flip:
				nrm = -nrm
			for j in ([0, 1, 2, 0, 2, 3] if flip else [0, 2, 1, 0, 3, 2]):
				st.set_normal(nrm)
				st.set_color(Color(1.0 if k in [1, 2] else 0.0, 0.0, 0.0))      # the inner edge is gold
				st.add_vertex(q[j])
	_meshes["collar"] = st.commit()
	return _meshes["collar"]

extends Node3D
## "Rose Window": the pieces of its effects that are not particles. One node per use, frees itself.
##   doors(root, p, dir)   the leaves of coloured glass that slide apart as she dashes through
##   great(root, p, dir)   the great window she goes through when Whiteout begins

const DIR := "res://scripts/skins/ice/rose_window/"
const SELF := DIR + "fx.gd"
const PAIRS := 5
const HW := 1.25
const TALL := 2.7

static var _leaves: ArrayMesh

var mat: ShaderMaterial
var mi: MeshInstance3D
var t := 0.0
var life := 0.9
var kind := ""
var vel := Vector3.ZERO


static func _node(what: String, shader: String, seconds: float) -> Node3D:
	var n = (load(SELF) as GDScript).new()
	n.kind = what
	n.life = seconds
	n.top_level = true
	n.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	n.mi = MeshInstance3D.new()
	n.mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.mat = ShaderMaterial.new()
	n.mat.shader = preload("res://scripts/skins/worn.gd").shader(DIR + shader)
	n.mi.material_override = n.mat
	n.add_child(n.mi)
	return n


## Five pairs of half windows one behind the other along -Z.
static func _doors() -> ArrayMesh:
	if _leaves != null:
		return _leaves
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in PAIRS:
		var z := 1.2 - i * 1.9
		for s in [-1.0, 1.0]:
			for q in [[0, 0], [1, 0], [1, 1], [0, 0], [1, 1], [0, 1]]:
				var v := Vector2(q[0] * HW, q[1] * TALL)
				st.set_uv(v)
				st.set_uv2(Vector2(s, i))
				st.add_vertex(Vector3(v.x * s, v.y, z))
	_leaves = st.commit()
	_leaves.custom_aabb = AABB(Vector3(-4, -1, -9), Vector3(8, 5, 12))
	return _leaves


static func doors(root: Node, body, dir: Vector3) -> void:
	var n = _node("doors", "leaf.gdshader", 0.95)
	n.mi.mesh = _doors()
	n.mat.set_shader_parameter("leaf_w", HW)
	n.mat.set_shader_parameter("leaf_h", TALL)
	root.add_child(n)
	var d := dir.normalized()
	n.global_transform = Transform3D(Basis.looking_at(d, Vector3.UP if absf(d.y) < 0.95 else Vector3.RIGHT), body.feet() - Vector3.UP * 0.1)


static func great(root: Node, body, dir: Vector3) -> void:
	var n = _node("great", "great.gdshader", 0.6)
	var q := QuadMesh.new()
	q.size = Vector2(8.0, 8.0)
	n.mi.mesh = q
	n.vel = body.velocity
	root.add_child(n)
	var d := dir.normalized()
	n.global_transform = Transform3D(Basis.looking_at(d, Vector3.UP if absf(d.y) < 0.95 else Vector3.RIGHT), body.feet() + Vector3.UP * 1.5 + d * 2.2)


func _process(delta: float) -> void:
	t += delta
	if t >= life:
		queue_free()
		return
	match kind:
		"doors":
			mat.set_shader_parameter("t", t)
		"great":
			var k := t / life
			# it keeps ahead of her until it has lit, then it lets her through
			global_position += vel * delta * (1.0 - smoothstep(0.15, 0.55, k))
			mat.set_shader_parameter("t", k)
			mat.set_shader_parameter("spin", t * 0.5)

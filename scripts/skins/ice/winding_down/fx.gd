extends Node3D
## "Winding Down": the pieces of its effects that are not particles. One node per use, frees itself.
##   pirouette(root, p, dir)   the ribbon that winds round her on a dash, and a clockwork rose under it
##   rose(parent, p)           the big one that turns under her for as long as Whiteout runs

const DIR := "res://scripts/skins/ice/winding_down/"
const SELF := DIR + "fx.gd"

static var _ribbon: ArrayMesh

var p
var mat: ShaderMaterial
var mi: MeshInstance3D
var t := 0.0
var life := 0.75
var kind := ""
var _turn := 0.0
var _whiteout


static func _node(what: String, body) -> Node3D:
	var n = (load(SELF) as GDScript).new()
	n.kind = what
	n.p = body
	n.top_level = true
	n.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	n.mi = MeshInstance3D.new()
	n.mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.mat = ShaderMaterial.new()
	n.mi.material_override = n.mat
	n.add_child(n.mi)
	return n


## A ribbon wound three times round a spindle along -Z, widest in the middle.
static func _ribbon_mesh() -> ArrayMesh:
	if _ribbon != null:
		return _ribbon
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 120
	for i in n + 1:
		var u := float(i) / n
		var a := u * TAU * 3.0
		var r := 0.55 + 0.75 * sin(u * PI) + 0.12 * sin(a * 2.0 + 1.0)
		var c := Vector3(cos(a) * r, sin(a) * r * 0.92, 2.2 - u * 5.2)
		for k in 2:
			st.set_uv(Vector2(u, float(k)))
			st.add_vertex(c + Vector3(cos(a) * 0.05, sin(a) * 0.05, 0.19) * (float(k) * 2.0 - 1.0))
	for i in n:
		var b := i * 2
		for q in [b, b + 1, b + 2, b + 2, b + 1, b + 3]:
			st.add_index(q)
	_ribbon = st.commit()
	return _ribbon


static func pirouette(root: Node, body, dir: Vector3) -> void:
	var n = _node("ribbon", body)
	n.life = 0.7
	n.mat.shader = load(DIR + "ribbon.gdshader")
	n.mi.mesh = _ribbon_mesh()
	root.add_child(n)
	var d := dir.normalized()
	n.global_transform = Transform3D(Basis.looking_at(d, Vector3.UP if absf(d.y) < 0.95 else Vector3.RIGHT), body.visual_position())
	var g = _node("flash", body)
	g.life = 0.55
	g._make_rose(2.4)
	root.add_child(g)
	g.global_position = body.feet() + Vector3.UP * 0.07


static func rose(whiteout: Node, body) -> void:
	var n = _node("rose", body)
	n.life = 1e9
	n._whiteout = whiteout
	n._make_rose(5.2)
	whiteout.add_child(n)


func _make_rose(radius: float) -> void:
	var pm := PlaneMesh.new()
	pm.size = Vector2.ONE * radius * 2.0
	mi.mesh = pm
	mat.shader = load(DIR + "disc.gdshader")
	mat.render_priority = 2
	mat.set_shader_parameter("open", 0.0)


func _process(delta: float) -> void:
	t += delta
	if t >= life or p == null or not is_instance_valid(p):
		queue_free()
		return
	var k := t / life
	match kind:
		"ribbon":
			# it travels with her for a moment, then hangs in the air
			global_position = global_position.lerp(p.visual_position(), 1.0 - exp(-14.0 * (1.0 - k) * delta * (1.0 if k < 0.55 else 0.0)))
			rotate_object_local(Vector3.FORWARD, delta * 9.0 * (1.0 - k))
			mat.set_shader_parameter("t", k)
		"flash":
			_turn += delta * 7.0
			mat.set_shader_parameter("turn", _turn)
			mat.set_shader_parameter("open", 1.0 - pow(1.0 - minf(k * 1.6, 1.0), 3.0))
			mat.set_shader_parameter("strength", 1.0 - k * k)
		"rose":
			_turn += delta * (1.2 + 0.05 * p.velocity.length())
			var want: float = _whiteout._k if is_instance_valid(_whiteout) else 0.0
			var near := 1.0 if p.velocity.y < 6.0 else 0.4
			global_position = p.visual_position() + Vector3.DOWN * 0.78
			mat.set_shader_parameter("turn", _turn)
			mat.set_shader_parameter("open", 1.0 - pow(1.0 - clampf(t * 1.8, 0.0, 1.0), 3.0))
			mat.set_shader_parameter("strength", want * 0.75 * near)

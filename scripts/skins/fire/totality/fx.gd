extends Node3D
## "Totality": the eclipses. One node per use; it frees itself (or goes with the effect it hangs on).
##   pop(root, at, size, life)          one that opens, burns and is eaten away (blast, apex, impact)
##   ground(root, at, up, radius, life) a ring of corona racing outward over the ground
##   hoop(root, at, axis, size, life)   one they fly out of (afterburner)
##   behind(phoenix, p)                 the one that stands behind them for the whole ultimate

const DIR := "res://scripts/skins/fire/totality/"

static var _quad: QuadMesh
static var _plane: PlaneMesh

var kind := ""
var p
var bird
var mat: ShaderMaterial
var mi: MeshInstance3D
var t := 0.0
var life := 1.0
var size := 1.0
var _open := 0.0


static func _make(what: String, root: Node, quad: Mesh) -> Node3D:
	var n = (load(DIR + "fx.gd") as GDScript).new()
	n.kind = what
	n.top_level = true
	n.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	n.mi = MeshInstance3D.new()
	n.mi.mesh = quad
	n.mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.mi.extra_cull_margin = 8.0
	n.mat = ShaderMaterial.new()
	n.mat.shader = load(DIR + "eclipse.gdshader")
	n.mat.set_shader_parameter("seed", randf() * 9.0)
	n.mi.material_override = n.mat
	n.add_child(n.mi)
	root.add_child(n)
	return n


static func _meshes() -> void:
	if _quad == null:
		_quad = QuadMesh.new()
		_quad.size = Vector2.ONE * 2.0
		_plane = PlaneMesh.new()
		_plane.size = Vector2.ONE * 2.0


static func pop(root: Node, at: Vector3, size_m: float, secs: float, priority := 5) -> Node3D:
	_meshes()
	var n = _make("pop", root, _quad)
	n.size = size_m
	n.life = secs
	n.mat.render_priority = priority
	n.global_position = at
	n._process(0.0)
	return n


static func ground(root: Node, at: Vector3, up: Vector3, radius: float, secs: float) -> void:
	_meshes()
	var n = _make("ground", root, _plane)
	n.size = radius
	n.life = secs
	n.mat.render_priority = 1
	n.mat.set_shader_parameter("face", 0.0)
	n.mat.set_shader_parameter("inside", 0.0)
	n.mat.set_shader_parameter("tongues", 22.0)
	n.global_transform = Transform3D(load("res://scripts/fx.gd").basis_from_up(up), at + up * 0.14)
	n._process(0.0)


static func hoop(root: Node, at: Vector3, axis: Vector3, size_m: float, secs: float) -> void:
	_meshes()
	var n = _make("pop", root, _plane)
	n.size = size_m
	n.life = secs
	n.mat.render_priority = 1
	n.mat.set_shader_parameter("face", 0.0)
	n.mat.set_shader_parameter("inside", 0.0)
	n.global_transform = Transform3D(load("res://scripts/fx.gd").basis_from_up(axis.normalized()), at)
	n._process(0.0)


static func behind(phoenix: Node, body) -> void:
	_meshes()
	var n = _make("behind", phoenix, _quad)
	n.p = body
	n.bird = phoenix
	n.life = 1e9
	n.mat.render_priority = 1
	n.mat.set_shader_parameter("tongues", 19.0)
	n._process(0.0)


func _process(delta: float) -> void:
	t += delta
	if t >= life:
		queue_free()
		return
	var k := t / life
	match kind:
		"pop":
			var o := 1.0 - pow(1.0 - minf(t / 0.16, 1.0), 4.0)
			mi.scale = Vector3.ONE * size * (0.25 + 0.75 * o + 0.12 * k)
			mat.set_shader_parameter("disc", 0.50 - 0.06 * o)
			mat.set_shader_parameter("reach", 0.25 + 0.75 * o)
			mat.set_shader_parameter("bead", maxf(0.0, 1.4 - t * 6.0))
			mat.set_shader_parameter("turn", k * 0.10)
			mat.set_shader_parameter("erode", clampf((k - 0.45) / 0.55, 0.0, 1.0) * 1.02)
		"ground":
			var o := 1.0 - pow(1.0 - minf(k / 0.6, 1.0), 3.0)
			mi.scale = Vector3.ONE * size * (0.2 + 0.85 * o)
			mat.set_shader_parameter("disc", 0.45 + 0.27 * o)
			mat.set_shader_parameter("turn", k * 0.06)
			mat.set_shader_parameter("erode", clampf((k - 0.35) / 0.65, 0.0, 1.0) * 1.02)
		"behind":
			if p == null or not is_instance_valid(p) or bird == null or not is_instance_valid(bird):
				queue_free()
				return
			_open = move_toward(_open, 1.0, delta / 0.45)
			var o := 1.0 - pow(1.0 - _open, 3.0)
			var c: Vector3 = p.visual_position()
			var cam := get_viewport().get_camera_3d()
			var mine: bool = not bool(p.get("remote"))
			if cam != null:
				c += (c - cam.global_position).normalized() * 1.5
			global_position = c + Vector3.UP * 0.35
			mi.scale = Vector3.ONE * 3.3 * (0.2 + 0.8 * o)
			mat.set_shader_parameter("disc", 0.44)
			mat.set_shader_parameter("reach", 0.7 + 0.3 * o)
			# the wearer has to see where they are going: for them the moon is only a shadow on the sky
			mat.set_shader_parameter("inside", lerpf(1.0, 0.5, clampf((t - 0.5) * 3.0, 0.0, 1.0)) if mine else 1.0)
			mat.set_shader_parameter("bead", maxf(0.0, 1.6 - absf(t - 0.5) * 4.0))
			mat.set_shader_parameter("turn", t * 0.03)
			mat.set_shader_parameter("erode", clampf(bird._erode, 0.0, 1.0) * 1.02)
			if bird._gone:
				visible = false

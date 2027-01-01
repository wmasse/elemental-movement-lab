extends Node3D
## "Shadow Play": the cards on sticks. One node per use; it frees itself (or goes with what it hangs on).
##   sun(root, at, size, life, face)     the grinning sun with its rays turning in steps (blast, impact)
##   rays(root, at, size, life, axis)    only the rays: one to fly out of (axis) or round them (apex)
##   light(root, at, up, radius, life)   the light that falls through a rosette, racing over the ground
##   bird(phoenix, p)                    the firebird's head above them and the two rods that work the wings

const DIR := "res://scripts/skins/fire/shadow_play/"

static var _quad: QuadMesh
static var _plane: PlaneMesh
static var _stick: CylinderMesh

var kind := ""
var p
var bird_fx
var t := 0.0
var life := 1.0
var size := 1.0
var wide := 0.0                # m: how far from the lens the sun stays away
var cards: Array[MeshInstance3D] = []
var mats: Array[ShaderMaterial] = []
var rods: Array[MeshInstance3D] = []
var _spin := 1.0
var _flip := 1.0
var _turned := 1.0
var _roll := 0.0


static func _make(what: String, root: Node) -> Node3D:
	if _quad == null:
		_quad = QuadMesh.new()
		_quad.size = Vector2.ONE * 2.0
		_plane = PlaneMesh.new()
		_plane.size = Vector2.ONE * 2.0
		_stick = CylinderMesh.new()
		_stick.top_radius = 1.0
		_stick.bottom_radius = 1.0
		_stick.height = 1.0
		_stick.radial_segments = 6
		_stick.rings = 0
	var n = (load(DIR + "fx.gd") as GDScript).new()
	n.kind = what
	n.top_level = true
	n.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	n._spin = 1.0 if randf() < 0.5 else -1.0
	root.add_child(n)
	return n


func _card(cell: int, mesh: Mesh, priority: int, with := {}) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = 10.0
	var m := ShaderMaterial.new()
	m.shader = load(DIR + "card.gdshader")
	m.render_priority = priority
	m.set_shader_parameter("cell", float(cell))
	m.set_shader_parameter("seed", randf() * 9.0)
	for k in with:
		m.set_shader_parameter(k, with[k])
	mi.material_override = m
	add_child(mi)
	cards.append(mi)
	mats.append(m)
	return mi


static func sun(root: Node, at: Vector3, size_m: float, secs: float, near := 6.0) -> Node3D:
	var n = _make("sun", root)
	n.size = size_m
	n.wide = near
	n.life = secs
	n.global_position = at
	n._card(5, _quad, 5, {"see": 0.0, "near_to": near, "near_from": near * 0.5, "hide": Color(0.55, 0.09, 0.06)})
	n._card(4, _quad, 6, {"near_to": near, "near_from": near * 0.5})
	n._process(0.0)
	return n


static func rays(root: Node, at: Vector3, size_m: float, secs: float, axis := Vector3.ZERO) -> void:
	var n = _make("rays", root)
	n.size = size_m
	n.life = secs
	n.global_position = at
	if axis.length() > 0.5:
		n._card(5, _plane, 2, {"face": 0.0, "near_from": 1.0, "near_to": 3.5})
		n.global_basis = load("res://scripts/fx.gd").basis_from_up(axis.normalized())
	else:
		n._card(5, _quad, 1)
	n._process(0.0)


static func light(root: Node, at: Vector3, up: Vector3, radius: float, secs: float) -> void:
	var n = _make("light", root)
	n.size = radius
	n.life = secs
	n.global_transform = Transform3D(load("res://scripts/fx.gd").basis_from_up(up), at + up * 0.16)
	n._card(7, _plane, 1, {"face": 0.0, "hide": Color(0.70, 0.15, 0.06), "near_from": 1.0, "near_to": 3.0})
	n._card(5, _plane, 0, {"face": 0.0, "near_from": 1.0, "near_to": 3.0})
	n._process(0.0)


static func bird(phoenix: Node, body) -> void:
	var n = _make("bird", phoenix)
	n.p = body
	n.bird_fx = phoenix
	n.life = 1e9
	n._card(6, _quad, 2, {"near_from": 1.0, "near_to": 2.5})
	for i in 3:
		var mi := MeshInstance3D.new()
		mi.mesh = _stick
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = Color(0.30, 0.13, 0.07)
		mi.material_override = m
		n.add_child(mi)
		n.rods.append(mi)
	n._process(0.0)


func _all(what: String, v) -> void:
	for m in mats:
		m.set_shader_parameter(what, v)


## Eight pictures a second, like somebody turning it by hand.
func _steps(rate: float) -> float:
	return floor(t * 12.0) / 12.0 * rate * _spin


func _process(delta: float) -> void:
	t += delta
	if t >= life:
		queue_free()
		return
	var k := t / life
	match kind:
		"sun":
			var o := 1.0 - pow(1.0 - minf(t / 0.14, 1.0), 4.0)
			var shake := 1.0 + 0.05 * sin(floor(t * 14.0) * 2.4) * (1.0 - k)
			cards[0].scale = Vector3.ONE * size * (0.30 + 0.70 * o + 0.18 * k)
			cards[1].scale = Vector3.ONE * size * 0.56 * (0.15 + 0.85 * o) * shake
			mats[0].set_shader_parameter("roll", _steps(1.5))
			if wide > 7.0:        # whole for the first instant, then it opens round the lens that flies through it
				var gap := smoothstep(0.10, 0.20, t)
				_all("near_from", lerpf(0.1, wide * 0.5, gap))
				_all("near_to", lerpf(0.3, wide, gap))
			mats[1].set_shader_parameter("roll", 0.10 * sin(floor(t * 12.0) * 1.9) * (1.0 - k))
			mats[1].set_shader_parameter("squash", 1.0 if t > 0.10 else t / 0.10)
			mats[0].set_shader_parameter("erode", clampf((k - 0.42) / 0.58, 0.0, 1.0) * 0.95)
			mats[1].set_shader_parameter("erode", clampf((k - 0.55) / 0.45, 0.0, 1.0) * 0.95)
		"rays":
			var o := 1.0 - pow(1.0 - minf(k / 0.45, 1.0), 3.0)
			cards[0].scale = Vector3.ONE * size * (0.25 + 0.75 * o)
			_all("roll", _steps(2.2))
			_all("erode", clampf((k - 0.35) / 0.65, 0.0, 1.0) * 0.95)
		"light":
			var o := 1.0 - pow(1.0 - minf(k / 0.55, 1.0), 3.0)
			cards[0].scale = Vector3.ONE * size * (0.15 + 0.62 * o)
			cards[1].scale = Vector3.ONE * size * (0.15 + 0.90 * o)
			mats[0].set_shader_parameter("roll", _steps(0.8))
			mats[1].set_shader_parameter("roll", -_steps(0.5))
			_all("erode", clampf((k - 0.40) / 0.60, 0.0, 1.0) * 0.95)
		"bird":
			_fly(delta)


func _fly(delta: float) -> void:
	if p == null or not is_instance_valid(p) or bird_fx == null or not is_instance_valid(bird_fx):
		queue_free()
		return
	if bird_fx._gone:
		visible = false
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var mine: bool = not bool(p.get("remote"))
	var c: Vector3 = p.visual_position()
	var b := cam.global_basis.orthonormalized()
	var f: Vector3 = bird_fx._f
	# the beak looks where they are going, as far as a flat card can: left or right, up or down
	var sx := f.dot(b.x)
	if absf(sx) > 0.18:
		_flip = signf(sx)
	_turned = move_toward(_turned, _flip, delta * 12.0)
	_roll = lerpf(_roll, clampf(f.dot(b.y), -1.0, 1.0) * 0.75, 1.0 - exp(-10.0 * delta))
	var o := 1.0 - pow(1.0 - clampf(t / 0.3, 0.0, 1.0), 3.0)
	var away := (c - cam.global_position).normalized()
	var big := 1.15 if mine else 1.9
	# above them as the camera sees it (the wearer looks down a lot), and for the wearer a little to the
	# left: the point they aim at is on the right
	var at := c + away * 0.8 + b.y * (1.40 + big * 0.55) - b.x * (0.75 if mine else 0.0)
	cards[0].global_position = at
	cards[0].scale = Vector3.ONE * big * (0.15 + 0.85 * o)
	mats[0].set_shader_parameter("flip", _flip)
	mats[0].set_shader_parameter("squash", maxf(absf(_turned), 0.06))
	mats[0].set_shader_parameter("roll", _roll * _flip + 0.05 * sin(floor(t * 8.0) * 1.7))
	mats[0].set_shader_parameter("erode", clampf(bird_fx._erode, 0.0, 1.0) * 0.95)
	# the rods: from the hands to the middle of each wing, and one that holds the head
	var hands := []
	var ch = p.character
	if ch != null and is_instance_valid(ch) and ch.has_method("hand_positions"):
		hands = ch.hand_positions()
	for i in 3:
		var from: Vector3 = c + Vector3.UP * 0.5
		var to := at
		if i < 2:
			if hands.size() < 2:
				rods[i].visible = false
				continue
			from = hands[1 - i]
			to = c.lerp(bird_fx._tips[i], 0.62)
		_rod(rods[i], from, to, 0.022)
		rods[i].visible = bird_fx._erode < 0.4 and bird_fx._grow > 0.4


func _rod(mi: MeshInstance3D, a: Vector3, z: Vector3, r: float) -> void:
	var d := z - a
	var l := d.length()
	if l < 0.05:
		return
	var y := d / l
	var x := y.cross(Vector3.RIGHT if absf(y.x) < 0.9 else Vector3.UP).normalized()
	mi.global_transform = Transform3D(Basis(x * r, y * l, x.cross(y) * r), a + d * 0.5)

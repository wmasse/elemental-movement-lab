extends Node3D
## "Keepwalker": the pieces of its effects that move by themselves. One node per use, frees itself.
##   portcullis(root, at, up)   the slam: a round grate crashes down round him, shakes, and sinks away
##   gatehouse(wave)            the two towers and the gate that stamp along in front of the ultimate

const DIR := "res://scripts/skins/earth/keepwalker/"
const SELF := DIR + "fx.gd"
const Mason = preload("res://scripts/skins/earth/keepwalker/mason.gd")
const Mesher = preload("res://scripts/looks/earth/earth_mesh.gd")
const EarthFx = preload("res://scripts/looks/earth/earth_fx.gd")
const Worn = preload("res://scripts/skins/worn.gd")

const STRIDE := 9.0            # m of travel to a pair of steps

static var _grate: ArrayMesh
static var _tower := {}
static var _gate: ArrayMesh

var kind := ""
var t := 0.0
var skin
var wave
var bits: Array = []           # [MeshInstance3D right, left, gate]
var up := Vector3.UP
var base := Transform3D.IDENTITY
var _walk := 0.0
var _foot := 0


static func _node(what: String) -> Node3D:
	var n = (load(SELF) as GDScript).new()
	n.kind = what
	n.skin = Worn.cur
	n.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	return n


static func _mi(mesh: Mesh, shadow := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = Mesher.material()
	mi.extra_cull_margin = 3.0
	if not shadow:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


static func portcullis(root: Node, at: Vector3, n: Vector3) -> void:
	if _grate == null:
		_grate = Mason.grate(2.35, 1.5)
	var g = _node("grate")
	g.top_level = true
	g.up = n
	var mi := _mi(_grate, false)
	mi.set_instance_shader_parameter("near", 3.6)      # the chase camera looks over it, never through a bar
	g.add_child(mi)
	g.bits = [mi]
	root.add_child(g)
	g.base = Transform3D(load("res://scripts/fx.gd").basis_from_up(n), at)
	g._process(0.0)


static func gatehouse(stone_tide: Node3D) -> void:
	if _gate == null:
		_gate = Mason.prow_gate()
		_tower = {1.0: Mason.prow_tower(1.0), -1.0: Mason.prow_tower(-1.0)}
	var g = _node("prow")
	g.wave = stone_tide
	for s in [1.0, -1.0]:
		var mi := _mi(_tower[s])
		g.add_child(mi)
		g.bits.append(mi)
	var gate := _mi(_gate)
	g.add_child(gate)
	g.bits.append(gate)
	stone_tide.add_child(g)


func _process(delta: float) -> void:
	t += delta
	match kind:
		"grate":
			_drop()
		"prow":
			_stamp(delta)


func _drop() -> void:
	if t > 0.85:
		queue_free()
		return
	var y := 0.0
	if t < 0.07:
		y = 2.4 * (1.0 - pow(t / 0.07, 2.0))
	elif t < 0.45:
		y = 0.16 * absf(sin((t - 0.07) * 24.0)) * exp(-(t - 0.07) * 11.0)
	else:
		y = -2.0 * pow((t - 0.45) / 0.40, 2.0)
	var shake := 0.05 * exp(-t * 9.0) * sin(t * 90.0)
	global_transform = base * Transform3D(Basis(Vector3.FORWARD, shake), Vector3.UP * (y - 0.12))


func _stamp(delta: float) -> void:
	if wave == null or not is_instance_valid(wave):
		queue_free()
		return
	var a: float = clampf(wave.amount, 0.0, 1.0)
	visible = a > 0.02
	if not visible:
		return
	var v := 0.0
	if wave._p != null and is_instance_valid(wave._p):
		v = Vector2(wave._p.velocity.x, wave._p.velocity.z).length()
	_walk += delta * v / STRIDE * TAU
	# left, right, left: each tower is a foot
	for i in 2:
		var s := 1.0 if i == 0 else -1.0
		var ph := _walk + (0.0 if i == 0 else PI)
		var lift := pow(maxf(sin(ph), 0.0), 0.8) * clampf(v / 12.0, 0.0, 1.0)
		var mi: MeshInstance3D = bits[i]
		var y: float = lerpf(-3.0, wave._crest + 0.95, a) + 0.55 * lift
		mi.transform = Transform3D(Basis(Vector3.RIGHT, -0.10 * lift) * Basis(Vector3.BACK, -s * 0.035 * sin(ph)), Vector3(s * 3.05, y, -3.7 - 0.55 * lift * cos(ph)))
	# a lens right beside a tower would see nothing else: that tower steps out of the picture
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		for i in 2:
			bits[i].visible = (to_local(cam.global_position) - bits[i].position).length() > 4.2
	var gate: MeshInstance3D = bits[2]
	gate.position = Vector3(0.0, lerpf(-3.0, wave._crest - 0.10, a) + 0.10 * absf(cos(_walk)), -3.75)
	# dust where a foot comes down
	var step := int(floor(_walk / PI))
	if step != _foot:
		_foot = step
		if a > 0.7 and v > 8.0 and wave.visible:
			_thud(1.0 if step % 2 == 0 else -1.0, v)


func _thud(s: float, v: float) -> void:
	var root: Node = wave._p.get_parent()
	var xf: Transform3D = wave.global_transform
	var at := xf * Vector3(s * 3.05, 0.1, -3.7)
	var fwd := -xf.basis.z
	Worn.with(skin, func():
		var parts := []
		for i in 5:
			var out := (xf.basis.x * s * randf_range(0.2, 1.0) + fwd * randf_range(-0.4, 0.8)).normalized()
			parts.append(EarthFx.dust(out * 0.9 + Vector3.UP * 0.2, out * randf_range(1.2, 2.2) + fwd * v * 0.35 + Vector3.UP * randf_range(0.3, 0.9),
				randf_range(0.5, 0.8), randf_range(0.35, 0.5)))
		EarthFx.bits(root, at, parts))

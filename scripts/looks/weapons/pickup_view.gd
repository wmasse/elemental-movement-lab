extends Node3D
## A gun lying on the map, made by weapon_view.gd: WeaponView.pickup("scatter", 1). The very model you get, big,
## turning slowly over a small stone with a ring of light; tier 2 has a gold ring and a taller beam.
## It stands on its origin. open() = taken: the gun is gone and the ring dark. close() = it is back.

const View = "res://scripts/looks/weapons/weapon_view.gd"
const Style = preload("res://scripts/style/style.gd")
const COLOUR := [Color(0.35, 0.78, 1.0), Color(1.0, 0.72, 0.18)]
const SIZE := {"sidearm": 3.0, "repeater": 2.6, "scatter": 2.2, "longshot": 2.0}
const HIGH := 1.25
const SEEN := 110.0

var _gun: Node3D
var _turn := Node3D.new()
var _ring: MeshInstance3D
var _beam: MeshInstance3D
var _light: StandardMaterial3D
var _shine: StandardMaterial3D
var _full := 1.0
var _goal := 1.0
var _t := randf() * 6.0


func build(weapon: String, tier: int) -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var c: Color = COLOUR[clampi(tier, 1, 2) - 1]
	add_child(_turn)
	_gun = load(View).make(weapon, c)
	_turn.add_child(_gun)
	_gun.scale = Vector3.ONE * float(SIZE[weapon])
	# it turns round its middle, not round the grip
	_gun.position = Vector3(0, 0, -float(_gun.muzzle.position.z) * 0.42 * float(SIZE[weapon]))
	_gun.rotation.z = 0.12
	var stone := CylinderMesh.new()
	stone.top_radius = 0.62
	stone.bottom_radius = 0.78
	stone.height = 0.22
	stone.radial_segments = 8
	_add(stone, Style.wash_ex(Color(0.30, 0.26, 0.40), {"local": true}), 0.11)
	_light = _flat(c)
	var ring := TorusMesh.new()
	ring.inner_radius = 0.60
	ring.outer_radius = 0.74
	ring.rings = 24
	ring.ring_segments = 6
	_ring = _add(ring, _light, 0.24)
	_shine = _flat(Color(c, 0.16))
	_shine.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_shine.cull_mode = BaseMaterial3D.CULL_DISABLED
	var beam := CylinderMesh.new()
	beam.top_radius = 0.10
	beam.bottom_radius = 0.5
	beam.height = 5.0 if tier < 2 else 11.0
	beam.cap_top = false
	beam.cap_bottom = false
	beam.radial_segments = 12
	_beam = _add(beam, _shine, 0.3 + beam.height * 0.5)
	_place()


func _flat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c
	return m


func _add(mesh: Mesh, mat: Material, y: float) -> MeshInstance3D:
	var n := MeshInstance3D.new()
	n.mesh = mesh
	n.material_override = mat
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.position.y = y
	add_child(n)
	return n


func open() -> void:
	_goal = 0.0
	_beam.visible = false
	_light.albedo_color = Color(0.25, 0.22, 0.32)


func close() -> void:
	_goal = 1.0
	_beam.visible = true
	_light.albedo_color = Color(_shine.albedo_color, 1.0)


func _process(delta: float) -> void:
	_t += delta
	var cam := get_viewport().get_camera_3d()
	if _full == _goal and (cam == null or cam.global_position.distance_to(global_position) > SEEN):
		return
	_full = move_toward(_full, _goal, delta * (7.0 if _goal < 0.5 else 3.0))
	_place()


func _place() -> void:
	_turn.visible = _full > 0.01
	_turn.scale = Vector3.ONE * maxf(_full, 0.01)
	_turn.rotation.y = _t * 1.1
	_turn.position.y = HIGH + sin(_t * 1.9) * 0.09

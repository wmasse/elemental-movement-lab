extends Node3D
## "Spring Tide": what is strung on the tendril. Hangs on the water kit and follows its tendril, which
## goes on doing all the work (tendril.gd).
##   swing  a slim silver stream with moons on it, new at his hand and full at the hold
##   zip    crescent collars, turning, that he is drawn through
## and a full moon that rises where it holds on. Counted from the far end, so they stand still in the
## world while he moves.

const DIR := "res://scripts/skins/water/spring_tide/"
const Moons = preload("res://scripts/skins/water/spring_tide/moons.gd")
const PITCH := 1.7
const PITCH_ZIP := 1.05
const MOST := 64
const GOLD := Color(0.93, 0.74, 0.34)

var tendril
var _beads: MultiMeshInstance3D
var _collars: MultiMeshInstance3D
var _moon: MeshInstance3D
var _k := 0.0                  # how far the moon at the hold has risen
var _power := 0.0


func _init() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF


func _ready() -> void:
	process_priority = 5
	# the second strand is a thread of gold
	var m: ShaderMaterial = tendril._strands[1].mats[0]
	for c in ["c_deep", "c_mid", "c_light"]:
		m.set_shader_parameter(c, GOLD if c != "c_light" else Color(1.0, 0.90, 0.62))
	_beads = _line(Moons.sphere(14), PITCH, 0.0)
	_collars = _line(Moons.collar(), PITCH_ZIP, 1.0)
	_moon = Moons.moon(1.0, [1.2, 3.0], 24)
	_moon.visible = false
	add_child(_moon)


func _line(mesh: Mesh, pitch: float, collar: float) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = MOST
	for i in MOST:
		mm.set_instance_transform(i, Transform3D.IDENTITY)
	mm.custom_aabb = AABB(Vector3.ONE * -5000.0, Vector3.ONE * 10000.0)
	var body := ShaderMaterial.new()
	body.shader = load(DIR + "beads.gdshader")
	var ink := ShaderMaterial.new()
	ink.shader = body.shader
	for m in [body, ink]:
		m.set_shader_parameter("pitch", pitch)
		m.set_shader_parameter("collar", collar)
	ink.set_shader_parameter("outline", 1.0)
	body.next_pass = ink
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = body
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visible = false
	add_child(mi)
	mi.set_meta("mats", [body, ink])
	return mi


func _process(d: float) -> void:
	if not is_instance_valid(tendril):
		return
	var on: bool = tendril.state != tendril.HIDDEN
	var zip: bool = tendril.zip
	_beads.visible = on and not zip
	_collars.visible = on and zip
	var held: bool = tendril.state == tendril.ATTACHED
	if held and _k <= 0.0:
		_power = 1.0
	_k = move_toward(_k, 1.0 if held else 0.0, d * (5.0 if held else 7.0))
	_power = move_toward(_power, 0.0, d * 2.2)
	_moon.visible = _k > 0.01
	if not on:
		return
	for i in 2:
		tendril._mats[i].set_shader_parameter("r_hand", 0.10)
		tendril._mats[i].set_shader_parameter("r_tip", 0.085)
	for m in tendril._strands[0].mats:
		m.set_shader_parameter("r_hand", 0.045)
		m.set_shader_parameter("r_tip", 0.04)
	for m in tendril._strands[1].mats:
		m.set_shader_parameter("r_hand", 0.040)
		m.set_shader_parameter("r_tip", 0.036)
		if zip:
			m.set_shader_parameter("helix_k", 0.8)
	if zip:
		for m in tendril._strands[0].mats:
			m.set_shader_parameter("helix_k", 0.8)
	var total := 0.0
	var was: Vector3 = tendril.hand
	for i in range(1, 13):
		var at: Vector3 = tendril.bez(i / 12.0)
		total += was.distance_to(at)
		was = at
	var far: float = tendril._far_scale()
	var r := (0.50 if zip else 0.58) * far
	var e := 1.0 - pow(1.0 - _k, 3.0)
	_moon.transform = Transform3D(Basis(Vector3.UP, tendril.st_time * 0.7).scaled(Vector3.ONE * r * maxf(e * (1.0 + 0.25 * sin(PI * _k)), 0.01)), tendril.tip + tendril.normal * r * 0.55 * e)
	Moons.set_phase(_moon, clampf(tendril.st_time * 3.5, 0.0, 1.0) if held else 1.0)
	var line: MultiMeshInstance3D = _collars if zip else _beads
	var end: float = r * 1.5 * e
	line.multimesh.visible_instance_count = clampi(int(ceil((total - end) / (PITCH_ZIP if zip else PITCH))), 0, MOST)
	for m in line.get_meta("mats"):
		m.set_shader_parameter("p0", tendril.hand)
		m.set_shader_parameter("p1", tendril._p1)
		m.set_shader_parameter("p2", tendril._p2)
		m.set_shader_parameter("p3", tendril.tip)
		m.set_shader_parameter("len", maxf(total, 0.05))
		m.set_shader_parameter("end_gap", minf(end, total * 0.9))
		m.set_shader_parameter("power", _power)

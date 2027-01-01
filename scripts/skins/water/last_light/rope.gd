extends Node3D
## "Last Light": what the keeper throws. Hangs on the water kit and follows its tendril, which goes on
## doing all the work (tendril.gd: the curve, the whip, the landing); only its thick tube is taken away.
##   swing  the anchor on its chain, with a thin thread of water still wound round it
##   zip    a line of kelp
## Links and kelp are counted from the far end, so they stand still in the world while he moves.

const DIR := "res://scripts/skins/water/last_light/"
const Props = preload("res://scripts/skins/water/last_light/props.gd")
const LINK := 0.40             # m from one link to the next
const WEED := 0.62
const MOST := 150

var tendril
var _chain: MultiMeshInstance3D
var _weed: MultiMeshInstance3D
var _mats: Array = []
var _anchor: Node3D
var _way := Vector3.UP


func _init() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF


func _ready() -> void:
	process_priority = 5
	tendril._tube.mesh = null
	tendril._strands[1].mi.mesh = null      # one thread of water is enough beside the iron
	_chain = _line(Props.link_mesh(), LINK, 0.0)
	_weed = _line(Props.weed_mesh(), WEED, 1.0)
	_anchor = Props.node("anchor")
	_anchor.visible = false
	add_child(_anchor)


func _line(mesh: Mesh, pitch: float, kelp: float) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = MOST
	for i in MOST:
		mm.set_instance_transform(i, Transform3D.IDENTITY)      # (they start out as all zeros: nothing drawn)
	mm.custom_aabb = AABB(Vector3.ONE * -5000.0, Vector3.ONE * 10000.0)
	var body := ShaderMaterial.new()
	body.shader = load(DIR + "rope.gdshader")
	var ink := ShaderMaterial.new()
	ink.shader = body.shader
	for m in [body, ink]:
		m.set_shader_parameter("pitch", pitch)
		m.set_shader_parameter("kelp", kelp)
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


func _process(_d: float) -> void:
	if not is_instance_valid(tendril):
		return
	var on: bool = tendril.state != tendril.HIDDEN
	var zip: bool = tendril.zip
	_chain.visible = on and not zip
	_weed.visible = on and zip
	_anchor.visible = on and not zip
	if not on:
		return
	for m in tendril._strands[0].mats:
		m.set_shader_parameter("r_hand", 0.050)
		m.set_shader_parameter("r_tip", 0.045)
		if zip:
			m.set_shader_parameter("helix_k", 0.8)      # longer turns: the tight ones show corners
	# length along the curve, and the way it arrives at the far end
	var n := 12
	var total := 0.0
	var was: Vector3 = tendril.hand
	for i in range(1, n + 1):
		var at: Vector3 = tendril.bez(float(i) / n)
		total += was.distance_to(at)
		was = at
	var back: Vector3 = tendril.bez(0.93) - tendril.tip
	if back.length() > 0.01:
		_way = back.normalized()
	var far: float = tendril._far_scale()
	var end := 0.0
	if not zip:
		end = 1.30 * far
		var side := _way.cross(Vector3.UP)
		if side.length() < 0.05:
			side = Vector3.RIGHT
		side = side.normalized()
		var k := clampf(total / 2.0, 0.05, 1.0) * 1.33 * far
		_anchor.global_transform = Transform3D(Basis(side, _way, side.cross(_way)).scaled(Vector3.ONE * k), tendril.tip)
	var line: MultiMeshInstance3D = _weed if zip else _chain
	line.multimesh.visible_instance_count = clampi(int(ceil((total - end) / (WEED if zip else LINK))), 0, MOST)
	for m in line.get_meta("mats"):
		m.set_shader_parameter("p0", tendril.hand)
		m.set_shader_parameter("p1", tendril._p1)
		m.set_shader_parameter("p2", tendril._p2)
		m.set_shader_parameter("p3", tendril.tip)
		m.set_shader_parameter("len", maxf(total, 0.05))
		m.set_shader_parameter("end_gap", minf(end, total * 0.9))

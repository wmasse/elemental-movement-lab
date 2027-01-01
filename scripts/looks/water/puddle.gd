extends Node3D
## Visual of a water puddle: spreads out when it appears, dries up near the end of its
## life, and leaves steam if it was boiled away.

const WaterFx = preload("res://scripts/looks/water/water_fx.gd")

const SPREAD := 0.55
const DRY_TIME := 3.0

var structure
var radius := 2.6
var _mat: ShaderMaterial
var _t := 0.0
var _seeded := false
var _last_dry := -1.0


func setup(s, size: Vector3) -> void:
	structure = s
	radius = size.x * 0.5
	_mat = WaterFx.material("puddle", {"grow": 0.02, "dry": 0.0})
	var mi := MeshInstance3D.new()
	mi.mesh = WaterFx.flat_quad()
	mi.material_override = _mat
	mi.scale = Vector3(size.x * 1.2, 1.0, size.z * 1.2)
	mi.position.y = size.y * 0.5 + 0.012
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	if s.has_signal("destroyed"):
		s.destroyed.connect(_on_destroyed)


func _process(delta: float) -> void:
	if not _seeded:
		_seeded = true
		var gp := global_position
		_mat.set_shader_parameter("seed", fmod(absf(gp.x * 1.37 + gp.z * 2.11 + gp.y), 50.0))
	if _t < SPREAD:
		_t += delta
		var x := minf(_t / SPREAD, 1.0)
		# spreads fast, overshoots a touch, settles
		var e := 1.0 - pow(1.0 - x, 3.0)
		_mat.set_shader_parameter("grow", e * (1.0 + 0.07 * sin(x * PI)))
	if is_instance_valid(structure) and structure.lifetime > 0.0:
		var left: float = structure.lifetime - structure.age
		var dry := clampf(1.0 - left / DRY_TIME, 0.0, 1.0)
		dry = dry * dry
		if dry != _last_dry:
			_last_dry = dry
			_mat.set_shader_parameter("dry", dry)


func _on_destroyed(_melted: bool) -> void:
	if not is_instance_valid(structure) or not structure.is_inside_tree():
		return
	var natural: bool = structure.lifetime > 0.0 and structure.age >= structure.lifetime - 0.05
	if natural:
		return
	# boiled away. The steam goes beside "Structures", not inside it: in there it counted as a
	# built piece (toward the piece cap) and the sound code took it for a new updraft.
	var holder: Node = structure.get_parent()
	if holder.get_parent() != null:
		holder = holder.get_parent()
	WaterFx.steam(holder,structure.global_position, radius * (1.0 - _last_dry * 0.8 if _last_dry > 0.0 else 1.0))

extends Node3D
## Water spout: rises under the player (its crown chases their feet), holds, then the
## sheet opens into holes and falls apart as droplets. Frees itself.

const WaterFx = preload("res://scripts/looks/water/water_fx.gd")

const RISE := 0.16
const HOLD := 0.42
const END := 0.95

var player
var drops
var grounded := true
var _age := 0.0
var _height := 2.0
var _mats: Array = []
var _acc := 0.0
var _burst_done := false


func _init() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var sd := randf() * 10.0
	var body := WaterFx.material("geyser", {"outline": 0.0, "seed": sd})
	var ink := WaterFx.material("geyser", {"outline": 1.0, "seed": sd})
	body.next_pass = ink
	_mats = [body, ink]
	var mi := MeshInstance3D.new()
	mi.mesh = WaterFx.tube(30, 18)
	mi.material_override = body
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _param(key: String, value) -> void:
	for m in _mats:
		m.set_shader_parameter(key, value)


func _ready() -> void:
	_param("taper_base", 0.0 if grounded else 1.0)
	_update(0.0)


func _process(delta: float) -> void:
	_update(minf(delta, 0.05))


func _update(dt: float) -> void:
	_age += dt
	if _age >= END:
		queue_free()
		return
	var base := global_position
	var target := 4.0
	if is_instance_valid(player):
		target = clampf(player.visual_position().y - 0.9 - base.y + 0.2, 1.6, 9.5)
	var dissolve := 0.0
	if _age < HOLD:
		_height = lerpf(_height, target, 1.0 - exp(-30.0 * dt)) if _age > RISE else target
		var x := clampf(_age / RISE, 0.0, 1.0)
		var e := 1.0 - pow(1.0 - x, 3.0)
		_param("height", maxf(0.3, _height * e))
		_param("radius", 0.62 * (0.75 + 0.25 * e) * (1.0 + 0.35 * sin(x * PI)))
	else:
		var x := (_age - HOLD) / (END - HOLD)
		dissolve = x
		_param("height", _height * (1.0 - 0.3 * x * x))
		_param("radius", 0.62)
	_param("dissolve", dissolve)
	load("res://scripts/waters.gd").mark(self, base, base + Vector3.UP * _height, 1.2)   # it dims a fire player's flames

	if not is_instance_valid(drops):
		return
	var top := base + Vector3.UP * _height
	if _age < HOLD:
		# foam and spray thrown off the crown
		_acc += dt * 55.0
		while _acc >= 1.0:
			_acc -= 1.0
			var a := randf() * TAU
			var out := Vector3(cos(a), 0.0, sin(a))
			drops.emit(top + out * 0.6 + Vector3.UP * randf_range(-0.4, 0.2),
				out * randf_range(2.0, 5.5) + Vector3.UP * randf_range(2.0, 7.0),
				randf_range(0.08, 0.2), randf_range(0.4, 0.75), randf() * 0.8)
	elif not _burst_done:
		_burst_done = true
		# the column breaks: beads all along it fall away
		for i in 34:
			var a := randf() * TAU
			var out := Vector3(cos(a), 0.0, sin(a))
			var hgt := randf() * _height
			drops.emit(base + Vector3.UP * hgt + out * 0.45,
				out * randf_range(0.8, 3.5) + Vector3.UP * randf_range(-1.0, 4.0),
				randf_range(0.1, 0.24), randf_range(0.45, 0.85), randf() * 0.5)

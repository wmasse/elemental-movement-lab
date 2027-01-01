extends Node3D
## "Spring Tide": the full moon a geyser lifts under him. Child of the geyser (which frees itself after
## 0.95 s): it comes up in the crown of the water, and wanes to nothing as the column falls apart.

const Moons = preload("res://scripts/skins/water/spring_tide/moons.gd")
const R := 0.82

var _t := 0.0
var _moon: MeshInstance3D


func _ready() -> void:
	_moon = Moons.moon(1.0, [1.5, 3.2], 28)
	add_child(_moon)
	_process(0.0)


func _process(d: float) -> void:
	_t += d
	var g := get_parent()
	var up := smoothstep(0.0, 0.16, _t)
	var gone := clampf((_t - 0.46) / 0.44, 0.0, 1.0)
	var r := R * (0.35 + 0.65 * up) * (1.0 - 0.45 * gone * gone)
	_moon.transform = Transform3D(Basis(Vector3.UP, _t * 2.2).scaled(Vector3.ONE * r), Vector3.UP * (float(g._height) * up - 0.84 + 0.9 * gone))
	Moons.set_phase(_moon, lerpf(0.35, 1.0, smoothstep(0.02, 0.20, _t)) * (1.0 - gone))
	Moons.set_fade(_moon, 1.0 - smoothstep(0.75, 1.0, gone))

extends Node3D
## "Last Light": the rocks a geyser on the ground breaks over. Child of the geyser (which frees itself
## after 0.95 s): they shove up through the floor, stand while it holds, and go down with the water.

const Props = preload("res://scripts/skins/water/last_light/props.gd")

var _t := 0.0
var _rocks: Node3D


func _ready() -> void:
	_rocks = Props.node("reef")
	_rocks.rotation.y = randf() * TAU
	add_child(_rocks)
	_process(0.0)


func _process(d: float) -> void:
	_t += d
	var x := minf(_t / 0.13, 1.0)
	var up := 1.0 - pow(1.0 - x, 3.0)
	up += 0.12 * sin(PI * clampf((_t - 0.10) / 0.16, 0.0, 1.0))
	up *= 1.0 - smoothstep(0.55, 0.92, _t)
	_rocks.position.y = lerpf(-1.9, 0.0, up)
	_rocks.scale = Vector3(0.85 + 0.15 * up, 1.0, 0.85 + 0.15 * up)

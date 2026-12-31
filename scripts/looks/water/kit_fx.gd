extends Node3D
## Everything the water kit shows while it is the active element: the tendril, its
## droplets, the geyser and the spray trail. scripts/elements/water.gd only calls
## cast / release / geyser / update.

const WaterFx = preload("res://scripts/looks/water/water_fx.gd")
const Tendril = preload("res://scripts/looks/water/tendril.gd")
const Drops = preload("res://scripts/looks/water/drops.gd")
const Geyser = preload("res://scripts/looks/water/geyser.gd")

const SPRAY_FROM := 13.0       # speed (m/s) where the spray trail starts

var p
var tendril
var drops
var _spray := 0.0


func setup(player) -> void:
	p = player
	top_level = true
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	drops = Drops.new()
	add_child(drops)
	tendril = Tendril.new()
	tendril.drops = drops
	add_child(tendril)


func _ready() -> void:
	global_transform = Transform3D.IDENTITY


## Throw the tendril at a world point the kit just attached to.
func cast(anchor: Vector3, zip: bool) -> void:
	var hand: Vector3 = p.hand_position()
	var dir := (anchor - hand).normalized()
	var n := -dir
	var hit: Dictionary = p.ray(anchor - dir * 0.6, anchor + dir * 0.6)
	if not hit.is_empty():
		n = hit.normal
	tendril.world = p.get_parent()
	tendril.cast(hand, anchor, n, zip)


func release() -> void:
	tendril.release()


## Spout under the player. `base` is the ground point (or a point below the feet in mid-air).
func geyser(base: Vector3, grounded: bool) -> void:
	var root: Node = p.get_parent()
	var g = Geyser.new()
	g.player = p
	g.drops = drops
	g.grounded = grounded
	root.add_child(g)
	g.global_position = base
	if grounded:
		WaterFx.ring(root, base, Vector3.UP, 3.4, 0.5)
		WaterFx.ring(root, base, Vector3.UP, 2.2, 0.45, 0.12)
	drops.burst(base + Vector3.UP * 0.3, Vector3.UP, 16, 8.0, 1.1, 0.16)


func update(delta: float, tension: float, zip: bool) -> void:
	tendril.update(delta, p.hand_position(), tension, zip)
	# light spray off a fast-moving waterbender
	var v: Vector3 = p.velocity
	var sp := v.length()
	if sp > SPRAY_FROM:
		_spray += delta * clampf((sp - SPRAY_FROM) * 1.8, 0.0, 36.0)
		var at: Vector3 = p.visual_position()
		var back := -v / sp
		while _spray >= 1.0:
			_spray -= 1.0
			var off := Vector3(randf_range(-0.35, 0.35), randf_range(-0.85, 0.3), randf_range(-0.35, 0.35))
			drops.emit(at + off + back * 0.3,
				v * randf_range(0.25, 0.55) + Vector3(randf_range(-1.5, 1.5), randf_range(0.5, 2.5), randf_range(-1.5, 1.5)),
				randf_range(0.06, 0.15), randf_range(0.35, 0.6), randf_range(0.3, 1.0))
	else:
		_spray = 0.0

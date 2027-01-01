extends Node3D
## Everything the water kit shows while it is the active element: the tendril, its
## droplets, the geyser and the spray trail. scripts/elements/water.gd only calls
## cast / release / geyser / update.

const WaterFx = preload("res://scripts/looks/water/water_fx.gd")
const Tendril = preload("res://scripts/looks/water/tendril.gd")
const Drops = preload("res://scripts/looks/water/drops.gd")
const Geyser = preload("res://scripts/looks/water/geyser.gd")
const Wake = preload("res://scripts/looks/water/wake.gd")
const Worn = preload("res://scripts/skins/worn.gd")      # the skin these effects wear

const SPRAY_FROM := 13.0       # speed (m/s) where the spray trail starts

var p
var tendril
var drops
var wake
var _spray := 0.0
var _last_at := Vector3.ZERO


func setup(player) -> void:
	p = player
	top_level = true
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	drops = Drops.new()
	add_child(drops)
	tendril = Tendril.new()
	tendril.drops = drops
	add_child(tendril)
	wake = Wake.new()
	add_child(wake)
	Worn.made("water:kit", self, Worn.of(p))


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
	tendril.ray_fn = p.ray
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
	Worn.made("water:geyser", g, Worn.of(p))
	if grounded:
		WaterFx.ring(root, base, Vector3.UP, 3.4, 0.5)
		WaterFx.ring(root, base, Vector3.UP, 2.2, 0.45, 0.12)
	# (runs for the local player and for the copies of others alike, like all of this file)
	load("res://scripts/fx.gd").douse(get_tree(), base, 4.0)
	drops.burst(base + Vector3.UP * 0.3, Vector3.UP, 16, 8.0, 1.1, 0.16)


func update(delta: float, tension: float, zip: bool) -> void:
	tendril.update(delta, p.hand_position(), tension, zip)
	# Spray off a fast-moving waterbender: two fans of beads thrown out to the sides (a wake the chase
	# camera sees on both sides of the body) plus a few off the hands and hem.
	var v: Vector3 = p.velocity
	var sp := v.length()
	if sp > SPRAY_FROM:
		var amt := clampf((sp - SPRAY_FROM) / 14.0, 0.0, 1.0)
		_spray += delta * lerpf(14.0, 80.0, amt)
		var at: Vector3 = p.visual_position()
		var fwd := v / sp
		var side := fwd.cross(Vector3.UP)
		if side.length() < 0.1:
			side = Vector3.RIGHT
		side = side.normalized()
		var up := side.cross(fwd)
		var hand: Vector3 = p.hand_position()
		while _spray >= 1.0:
			_spray -= 1.0
			var sgn := 1.0 if randf() < 0.5 else -1.0
			var from := at + side * sgn * randf_range(0.25, 0.5) + up * randf_range(-0.8, 0.35)
			if randf() < 0.25:
				from = hand + Vector3(randf_range(-0.1, 0.1), randf_range(-0.1, 0.1), randf_range(-0.1, 0.1))
			# carried along with most of the player's speed, so the beads peel away sideways
			# instead of flying straight back into the lens
			var vel := v * randf_range(0.62, 0.9) + side * sgn * randf_range(1.5, 5.0) * (0.6 + amt) \
					+ up * randf_range(-0.5, 3.2)
			drops.emit(from, vel, randf_range(0.07, 0.14) * (0.8 + 0.4 * amt), randf_range(0.4, 0.75), randf_range(0.25, 1.0))
	else:
		_spray = 0.0
	var here: Vector3 = p.visual_position()
	if here.distance_to(_last_at) > 6.0:
		wake.clear()               # respawn / teleport: do not smear a ribbon across the map
	_last_at = here
	var wk := clampf((sp - SPRAY_FROM) / 12.0, 0.0, 1.0)
	if tendril.state != 0:
		wk = 0.0                   # on the rope the tendril is the star (and an arc throws the fins about)
	wake.update(delta, here, v, wk)

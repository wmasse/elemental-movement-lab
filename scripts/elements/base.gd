extends RefCounted
## Base class for an element kit. `p` is the player body.

const Fx = preload("res://scripts/fx.gd")

var p

# What the kit is doing right now, for characters and effects to read (see vis()).
var vis_mode := ""            # e.g. "slam", "trail", "glide", "jet", "hover", "burn", "swing", "zip"
var since_cast := 99.0        # seconds since the last instant ability was used
var vis_target := Vector3.ZERO  # world point the last ability was aimed at / is attached to


func title() -> String:
	return ""


## One line per ability, shown on the HUD.
func help() -> Array:
	return []


func color() -> Color:
	return Fx.COLORS[title().to_lower()]


func enter() -> void:
	pass


func exit() -> void:
	pass


func gravity_scale() -> float:
	return 1.0


## State for animation and effects. Keys: mode, since_cast, target.
func vis() -> Dictionary:
	return {"mode": vis_mode, "since_cast": since_cast, "target": vis_target}


## Whether energy may recharge right now.
func can_regen() -> bool:
	return true


## The kit is carrying the player over ice right now, so ice should not slow them down.
func skating() -> bool:
	return false


## Jump pressed in mid-air. Return true if the kit used it.
func air_jump() -> bool:
	return false


## Runs every physics tick after base movement, before the body moves.
func physics(_delta: float) -> void:
	pass


## The body just touched the floor. `vel` is the velocity it hit with.
func on_land(_vel: Vector3) -> void:
	pass


## Runs every rendered frame, for visuals.
func frame(_delta: float) -> void:
	pass

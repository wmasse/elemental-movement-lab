extends RefCounted
## Tiny bridge between the core game files and the multiplayer code in scripts/net/net.gd.
## Core files (fx.gd, structure.gd, updraft.gd, player.gd) only ever call these static
## functions. With no Net node, or when playing solo, every one of them does nothing
## (apart from giving built pieces an id), so single-player behaves exactly as before.

static var inst = null   # the Net node (scripts/net/net.gd), set by that node itself

# These survive a scene reload (changing map reloads the scene):
static var menu_seen := false   # the launch menu has been shown once already
static var rejoin := ""         # address to join again right after the reload
static var rejoin_name := ""


static func _ok() -> bool:
	return inst != null and is_instance_valid(inst)


## True while a change that came from another player is being applied locally.
static func applying() -> bool:
	return _ok() and inst.applying


## A structure or updraft was just added to the world. `extra` is optional visual data.
static func built(s: Node, xf: Transform3D, extra = null) -> void:
	if _ok():
		inst.on_built(s, xf, extra)


## A structure is about to be tweened into place (earth pieces rising out of the ground).
static func rising(s: Node, to: Vector3, dur: float) -> void:
	if _ok():
		inst.on_rise(s, to, dur)


static func destroyed(s: Node, melted: bool) -> void:
	if _ok():
		inst.on_destroyed(s, melted)


static func froze(s: Node) -> void:
	if _ok():
		inst.on_froze(s)


static func damaged(s: Node) -> void:
	if _ok():
		inst.on_damaged(s)


## A gradual change of a piece (melting, drying, getting wet: structure.gd apply_change).
static func changed(s: Node, what: String, args: Array) -> void:
	if _ok():
		inst.on_changed(s, what, args)


## A built piece left the tree without going through destroy() (cleared, restart, ...).
static func freed(s: Node) -> void:
	if _ok():
		inst.on_freed(s)


## When clearing builds: true for pieces that belong to another player in an online game.
static func keeps(s: Node) -> bool:
	return _ok() and inst.keeps(s)


## A one-shot ability effect of the local player, for the other players to see.
static func fx(p: Node, what: String, args: Array) -> void:
	if _ok():
		inst.on_fx(p, what, args)

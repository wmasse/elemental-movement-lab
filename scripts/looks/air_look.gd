extends RefCounted
## AIR look. The only built piece air has is the updraft column; everything else
## (jump ripples, dash gates, glide ribbons) lives in scripts/looks/air/air_fx.gd.

const UpdraftVisual = preload("res://scripts/looks/air/updraft_visual.gd")


static func structure_visual(visual: Node3D, structure: Node3D, kind: String, size: Vector3) -> bool:
	if kind != "updraft":
		return false
	var v = UpdraftVisual.new()
	v.setup(structure, size)
	visual.add_child(v)
	return true

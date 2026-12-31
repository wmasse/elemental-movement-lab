extends RefCounted
## Look of everything built by WATER. Effects for the kit itself live in res://scripts/looks/water/.

const Puddle = preload("res://scripts/looks/water/puddle.gd")


static func structure_visual(visual: Node3D, structure: Node3D, kind: String, size: Vector3) -> bool:
	if kind != "puddle":
		return false
	var pd = Puddle.new()
	visual.add_child(pd)
	pd.setup(structure, size)
	return true

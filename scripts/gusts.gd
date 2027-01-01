extends RefCounted
## Where the air is moving: updrafts, the wake a gust dash leaves, and the Eye of the Storm.
## All three exist on every machine (built or mirrored there), so every machine can tell by
## itself who stands in the wind and nothing extra is sent.
## A node that blows is in the group "wind" and carries the meta "wind": [from, to, radius].


static func mark(n: Node3D, from: Vector3, to: Vector3, radius: float) -> void:
	n.set_meta("wind", [from, to, radius])
	n.add_to_group("wind")


## The direction of the wind a player is in, or ZERO. Your own cyclone does not count.
static func on(body: Node3D) -> Vector3:
	if body == null or not body.is_inside_tree():
		return Vector3.ZERO
	var at := body.global_position
	for n in body.get_tree().get_nodes_in_group("wind"):
		if n.is_queued_for_deletion():
			continue
		var w: Array = n.get_meta("wind")
		if at.distance_to(Geometry3D.get_closest_point_to_segment(at, w[0], w[1])) <= w[2]:
			return (w[1] - w[0]).normalized()
	# (the cyclone moves with its player and is made by scripts/ultimates/air.gd)
	for n in body.get_parent().get_children():
		if n is Area3D and "owner_body" in n and n.owner_body != body:
			var sh = n.get_child(0).shape if n.get_child_count() > 0 else null
			var off: Vector3 = at - n.global_position
			if sh is CylinderShape3D and absf(off.y) <= sh.height * 0.5 and Vector2(off.x, off.z).length() <= sh.radius:
				return Vector3(-off.z, 0.0, off.x).normalized() if absf(off.x) + absf(off.z) > 0.01 else Vector3.UP
	return Vector3.ZERO

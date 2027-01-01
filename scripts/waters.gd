extends RefCounted
## Where there is water that dims a fire player's flames: puddles, a map's own water, a water
## player's geyser, and the arms and guard of the water ultimate. All of it exists on every
## machine (built or mirrored there), so every machine can tell by itself who touches it and
## nothing extra is sent. The sister of gusts.gd.
## A spout is in the group "spout" and carries the meta "spout": [from, to, radius].
## Mud, wet rock, steam, a water player's tendrils and loose droplets do not count.

const Table = preload("res://scripts/audio/sound_table.gd")
const Maps = preload("res://scripts/world/maps.gd")

const LOW := 1.2            # m: feet this low over a puddle or the sea still count as "through the water"
const EDGE := 0.35          # m: and this far past the edge of a puddle
const ARM := 0.9            # m from the body's middle to the middle of an arm
const SURFACE := 0.08       # m: ground this far above a map's water is still under it


static func mark(n: Node3D, from: Vector3, to: Vector3, radius: float) -> void:
	n.set_meta("spout", [from, to, radius])
	n.add_to_group("spout")


## What water the player touches: "puddle", "map", "geyser", "arms", "guard", or "" when dry.
static func on(body) -> String:
	if body == null or not body.is_inside_tree():
		return ""
	var at: Vector3 = body.global_position
	var feet: Vector3 = body.feet()
	for s in body.get_tree().get_nodes_in_group("water"):
		if not s.dying and s.gap_to(feet, feet + Vector3.DOWN * LOW) <= EDGE:
			return "puddle"
	for n in body.get_tree().get_nodes_in_group("spout"):
		var w: Array = n.get_meta("spout")
		if not n.is_queued_for_deletion() \
				and at.distance_to(Geometry3D.get_closest_point_to_segment(at, w[0], w[1])) <= w[2]:
			return "geyser"
	for other in body.get_parent().get_children():
		if other != body and "el_name" in other and other.el_name == "water":
			var touched := _ult(other, at)
			if touched != "":
				return touched
	return "map" if _map_water(body, at, feet) else ""


## The ult of a water player: the real one here, or the copy remote.gd runs on a remote body.
static func _ult(other, at: Vector3) -> String:
	var host = other.get_node_or_null("UltMirror") if other.remote else other.ult
	var u = host.ult if host != null else null
	if u == null or not u.active or not is_instance_valid(u.get("arms")):
		return ""
	if u.guarding and at.distance_to(other.global_position + Vector3.UP * 0.3 + other.cam_forward() * u.shield_dist) <= u.shield_radius:
		return "guard"
	if at.distance_to(other.global_position) > u.reach + 6.0:
		return ""
	for i in u.N:
		if u.arms.segment(i).is_empty():
			continue
		var pts = u.arms._arms[i].pts      # the arm's centre line, root to tip
		for k in range(1, pts.size()):
			if at.distance_to(Geometry3D.get_closest_point_to_segment(at, pts[k - 1], pts[k])) <= ARM:
				return "arms"
	return ""


static func _map_water(body, at: Vector3, feet: Vector3) -> bool:
	var w: Dictionary = Table.MAP_WATER.get(Maps.current_id(), {})
	if w.is_empty() or feet.y > float(w.y) + LOW:
		return false
	if w.has("r") and Vector2(at.x, at.z).distance_to(w.at) >= float(w.r):
		return false
	# dry ground, ice or a build between the feet and the water keeps them dry
	var hit: Dictionary = body.ray(at, Vector3(at.x, float(w.y) + SURFACE, at.z)) if at.y > float(w.y) + SURFACE else {}
	return hit.is_empty()

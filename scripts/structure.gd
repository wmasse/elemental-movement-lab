extends StaticBody3D
## Anything a player builds: earth pillars and ramps, ice paths and sheets, water puddles.
## Elements react to each other here:
##   fire  -> melts ice into a puddle, boils puddles away, chips earth
##   earth -> pillars and slams shatter ice, slams crack earth
##   ice   -> freezes puddles into ice

signal destroyed(melted: bool)  # emitted once when the piece starts to break or melt

const NetHook = preload("res://scripts/net/hook.gd")   # multiplayer bridge; does nothing in solo play

var element := "earth"
var kind := ""
var size := Vector3.ONE
var hp := 100.0
var lifetime := -1.0
var reach := 1.0
var age := 0.0
var dying := false


func _ready() -> void:
	add_to_group("structure")
	add_to_group(element)


func _exit_tree() -> void:
	if not dying and is_queued_for_deletion():
		NetHook.freed(self)


func _physics_process(delta: float) -> void:
	if lifetime > 0.0 and not dying:
		age += delta
		if age >= lifetime:
			destroy(false)


func hit(amount: float, by: String) -> void:
	if dying:
		return
	match element:
		"ice":
			if by == "fire":
				destroy(true)
			elif by == "earth" or by == "slam":
				destroy(false)
		"water":
			if by == "fire":
				destroy(false)
			elif by == "ice":
				freeze()
		"earth":
			if by == "fire" or by == "slam":
				hp -= amount
				if hp <= 0.0:
					destroy(false)
				else:
					NetHook.damaged(self)


func freeze() -> void:
	NetHook.froze(self)
	var fx = load("res://scripts/fx.gd")
	remove_from_group(element)
	element = "ice"
	add_to_group("ice")
	age = 0.0
	lifetime = 20.0
	kind = "sheet"
	var v := get_node_or_null("Visual")
	if v:
		v.free()
	fx.build_visual(self, "ice", "sheet", size)


func destroy(leave_puddle := false) -> void:
	if dying:
		return
	dying = true
	NetHook.destroyed(self, leave_puddle)
	_settle_puddles()
	for c in get_children():
		if c is CollisionShape3D:
			c.set_deferred("disabled", true)
	# Online, only the player who melted the piece makes the puddle; it then appears for everyone.
	if leave_puddle and not NetHook.applying():
		_try_puddle()
	destroyed.emit(leave_puddle)
	var t := create_tween()
	t.tween_property(self, "scale", Vector3.ONE * 0.01, 0.25)
	t.tween_callback(queue_free)


## Water cannot hang in the air. A puddle lying on this piece (a geyser on a pillar top or on
## an ice path in the sky, melt water on a ramp) sinks onto whatever is just under the piece,
## or drains away when there is nothing there. Runs on every machine when the piece breaks.
func _settle_puddles() -> void:
	if element == "water" or not is_inside_tree():
		return
	var space := get_world_3d().direct_space_state
	for w in get_tree().get_nodes_in_group("water"):
		if w == self or w.get("dying") != false \
				or w.global_position.distance_to(global_position) > reach + w.reach + 1.0:
			continue
		var from: Vector3 = w.global_position
		var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 0.6, 1)
		q.exclude = [w.get_rid()]
		var res := space.intersect_ray(q)
		if res.is_empty() or res.collider != self:
			continue   # it does not rest on this piece
		q.exclude = [w.get_rid(), get_rid()]
		q.to = from + Vector3.DOWN * 1.0
		res = space.intersect_ray(q)
		if not res.is_empty() and res.normal.y >= 0.7 and not res.collider.is_in_group("water"):
			w.global_position.y = res.position.y + 0.03
			w.reset_physics_interpolation()
		else:
			w.age = maxf(w.age, w.lifetime)   # counts as dried up: no steam, nothing sent online
			w.destroy(false)


func _try_puddle() -> void:
	var q := PhysicsRayQueryParameters3D.create(
		global_position + Vector3.UP * 0.5, global_position + Vector3.DOWN * 3.0, 1)
	q.exclude = [get_rid()]
	var res := get_world_3d().direct_space_state.intersect_ray(q)
	if res.is_empty() or res.normal.y < 0.7:
		return
	var col = res.collider
	if col.is_in_group("ice") or col.is_in_group("water"):
		return
	for w in get_tree().get_nodes_in_group("water"):
		if w.global_position.distance_to(res.position) < 2.0:
			return
	load("res://scripts/fx.gd").puddle(get_parent(), res.position)

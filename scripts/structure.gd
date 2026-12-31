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

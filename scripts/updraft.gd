extends Area3D
## A column of rising air. Lifts any body that has apply_lift().

const NetHook = preload("res://scripts/net/hook.gd")   # multiplayer bridge; does nothing in solo play

var life := 8.0


func _exit_tree() -> void:
	if is_queued_for_deletion():
		NetHook.freed(self)


func _physics_process(delta: float) -> void:
	life -= delta
	if life <= 0.0:
		queue_free()
		return
	for b in get_overlapping_bodies():
		if b.has_method("apply_lift"):
			b.apply_lift(delta)

extends Area3D
## A column of rising air. Lifts any body that has apply_lift().

var life := 8.0


func _physics_process(delta: float) -> void:
	life -= delta
	if life <= 0.0:
		queue_free()
		return
	for b in get_overlapping_bodies():
		if b.has_method("apply_lift"):
			b.apply_lift(delta)

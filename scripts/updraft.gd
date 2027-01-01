extends Area3D
## A column of rising air. Lifts any body that has apply_lift().

const NetHook = preload("res://scripts/net/hook.gd")   # multiplayer bridge; does nothing in solo play

const Fx = preload("res://scripts/fx.gd")

var life := 8.0
var dry_t := 0.0


func _exit_tree() -> void:
	if is_queued_for_deletion():
		NetHook.freed(self)


func _physics_process(delta: float) -> void:
	life -= delta
	if life <= 0.0:
		queue_free()
		return
	dry_t -= delta
	if dry_t <= 0.0:
		# Dries what it stands on in about two seconds. The same column blows on every machine.
		dry_t = 0.25
		Fx.wind(get_tree(), global_position, global_position + Vector3.UP * 2.0, 2.6, 0.13, true)
	for b in get_overlapping_bodies():
		if b.has_method("apply_lift"):
			b.apply_lift(delta)

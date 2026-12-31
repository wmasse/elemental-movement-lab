extends "res://scripts/elements/base.gd"
## FIRE: raw thrust. Jets, a hover, and explosions that throw you.
## All visuals live in scripts/looks/fire/fire_fx.gd, which reads this kit's state every frame.

const FireFx = preload("res://scripts/looks/fire/fire_fx.gd")

var jet_thrust_min := 30.0   # thrust the moment you ignite
var jet_thrust := 72.0       # thrust once the jet has spooled up
var jet_spool := 0.6         # seconds to reach full thrust
var jet_kick := 7.0          # instant shove on ignition
var jet_turn := 2.8          # how fast the thrust swings round to where you look (lower = heavier, less controlled)
var jet_lift := 0.2         # share of gravity the jet cancels
var jet_max := 44.0
var hover_lift := 16.0
var hover_max_rise := 7.0
var blast_force := 19.0
var burn_thrust := 38.0
var burn_time := 0.9

var blast_cd := 0.0
var burn_left := 0.0
var burn_dir := Vector3.FORWARD
var puff_t := 0.0
var jet_time := 0.0
var jet_dir := Vector3.FORWARD
var fx   # FireFx node: flames, ribbon, blast, afterburner hoops


func title() -> String:
	return "FIRE"


func help() -> Array:
	return [
		"LMB (hold)   Jet: thrust in the direction you look",
		"Space (hold) Hover: in the air, hold to rise on your flames. Fuel only refills on the ground",
		"RMB          Blast: explosion at close range that throws you away from it (aim at your feet to rocket-jump)",
		"Q / Shift    Afterburner: a huge burst locked to the direction you were looking",
	]


func enter() -> void:
	fx = FireFx.new()
	p.get_parent().add_child(fx)
	fx.setup(p, self)


func exit() -> void:
	burn_left = 0.0
	if fx != null and is_instance_valid(fx):
		fx.queue_free()
	fx = null


func frame(delta: float) -> void:
	if fx != null and is_instance_valid(fx):
		fx.update(delta)


## Fuel only comes back on the ground, so you cannot hover forever.
func can_regen() -> bool:
	return p.is_on_floor()


func physics(delta: float) -> void:
	blast_cd -= delta
	puff_t -= delta
	var flame := false
	vis_mode = ""

	if Input.is_action_pressed("ability_1") and p.drain(28.0 * delta):
		var look = p.cam_forward()
		if jet_time <= 0.0:
			# Ignition: the thrust starts where you look and shoves you.
			jet_dir = look
			p.velocity += look * jet_kick
		# The thrust has weight: it swings toward your aim instead of snapping to it.
		jet_dir = jet_dir.slerp(look, minf(1.0, jet_turn * delta)).normalized()
		jet_time += delta
		var power = lerpf(jet_thrust_min, jet_thrust, clampf(jet_time / jet_spool, 0.0, 1.0))
		if p.velocity.dot(jet_dir) < jet_max:
			p.velocity += jet_dir * power * delta
		if not p.is_on_floor():
			p.velocity.y += p.gravity * jet_lift * delta
		flame = true
		vis_mode = "jet"
	else:
		jet_time = 0.0

	if Input.is_action_pressed("jump") and not p.is_on_floor() and p.air_time > 0.25 \
			and p.velocity.y < hover_max_rise and p.drain(36.0 * delta):
		p.velocity.y += (p.gravity + hover_lift) * delta
		flame = true
		vis_mode = "hover"

	if Input.is_action_just_pressed("ability_2") and blast_cd <= 0.0 and p.spend(30.0):
		blast_cd = 0.5
		since_cast = 0.0
		p.no_friction = 0.5
		var res = p.aim_ray(5.0)
		var point: Vector3 = p.global_position + p.cam_forward() * 4.0
		if not res.is_empty():
			point = res.position
		var away: Vector3 = (p.global_position - point).normalized()
		# Blasting the ground by your feet is a rocket jump: go mostly straight up,
		# whatever the over-the-shoulder camera did to the aim point.
		var flat_off := Vector3(point.x - p.global_position.x, 0, point.z - p.global_position.z)
		if p.is_on_floor() and flat_off.length() < 3.0 and point.y < p.global_position.y:
			away = Vector3.UP.lerp(away, 0.25).normalized()
		p.velocity += away * blast_force
		if away.y > 0.3:
			p.velocity.y = maxf(p.velocity.y, away.y * blast_force)
		Fx.damage_radius(p.get_tree(), point, 6.0, 60.0, "fire")
		vis_target = point
		if fx != null and is_instance_valid(fx):
			fx.blast(point, res.normal if not res.is_empty() else Vector3.ZERO)
		p.fx_event("blast", [point, res.normal if not res.is_empty() else Vector3.ZERO])

	if Input.is_action_just_pressed("ability_3") and burn_left <= 0.0 and p.spend(40.0):
		burn_left = burn_time
		burn_dir = p.cam_forward()
	if burn_left > 0.0:
		burn_left -= delta
		p.velocity += burn_dir * burn_thrust * delta
		if not p.is_on_floor():
			p.velocity.y += p.gravity * delta
		flame = true
		vis_mode = "burn"

	if flame:
		p.no_friction = 0.15

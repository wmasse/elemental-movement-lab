extends "res://scripts/elements/base.gd"
## FIRE: raw thrust. Jets, a hover, and explosions that throw you.
## All visuals live in scripts/looks/fire/fire_fx.gd, which reads this kit's state every frame.

const FireFx = preload("res://scripts/looks/fire/fire_fx.gd")
const Gusts = preload("res://scripts/gusts.gd")
const Waters = preload("res://scripts/waters.gd")

var jet_thrust_min := 30.0   # thrust the moment you ignite
var jet_thrust := 72.0       # thrust once the jet has spooled up
var jet_spool := 0.6         # seconds to reach full thrust
var jet_kick := 7.0          # instant shove on ignition
var jet_kick_rest := 0.7     # seconds the jet must have been off for a full kick (tapping the jet gives almost none)
var jet_turn := 2.8          # how fast the thrust swings round to where you look (lower = heavier, less controlled)
var jet_grip := 1.6          # the flight path bends toward the thrust at least this fast (rad/s), so old sideways speed never drags you along
var jet_lift := 0.2         # share of gravity the jet cancels
var jet_max := 44.0           # the jet never pushes your total speed past this; above it, thrust only turns you
var jet_climb_max := 16.0    # fastest the jet can lift you (m/s): one full tank straight up is about the height of the Needle
var burn_max := 58.0         # the afterburner may overshoot jet_max, up to this
var blast_max := 66.0        # a blast may overshoot that again, up to this: the fastest fire can throw itself
var hover_lift := 16.0
var hover_max_rise := 7.0
var blast_force := 19.0
var burn_thrust := 38.0
var burn_time := 0.9

var blast_cd := 0.0
var burn_left := 0.0
var burn_dir := Vector3.FORWARD
var burn_held := false       # the keys were already against the burn when it was lit
var jet_brake := 0.25        # share of the thrust left while you press against your travel (then you slow down)
var jet_time := 0.0
var jet_off := 9.0           # seconds since the jet last burned
var jet_dir := Vector3.FORWARD
# What air does to fire. "fan": wind feeds the flames, you fly faster while you are in it.
# "dim": it blows them flat, you fly slower. AIR_STRENGTH multiplies thrust and top speed.
const AIR_ON_FIRE := "fan"
const AIR_STRENGTH := {"fan": 1.3, "dim": 0.62}
var air_mode := AIR_ON_FIRE  # (a variable only so that the test tool can show both)
var air_linger := 0.5        # s a fanned flame keeps burning high after the gust
var wind_left := 0.0         # ...of which this much is left
# What water does to fire (waters.gd says what counts): it multiplies thrust and top speed.
# In wind and water at once both apply.
const WATER_ON_FIRE := 0.62
var water_linger := 0.5      # s the flames stay low after you left the water
var water_left := 0.0        # ...of which this much is left
var draught := 1.0           # the multiplier right now: 1 out of wind and water
var fan_over := false        # still faster than the flames can push, from a gust just left: that bleeds off
var heat_rate := {"jet": 5.0, "hover": 5.0, "burn": 9.0}   # melting per second in the flame (1 = that spot of ice is gone)
var heat_reach := {"jet": 4.5, "hover": 6.0, "burn": 6.0}  # how far the flame reaches behind / below you (m)
var heat_wide := {"jet": 1.8, "hover": 1.6, "burn": 2.4}   # and how far to its sides
const HEAT_EVERY := 6        # physics ticks between two looks at what the flame touches
var heat_ticks := {}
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
	var flame := false
	vis_mode = ""
	_feel_wind(delta)

	if Input.is_action_pressed("ability_1") and p.drain(28.0 * delta):
		var look = p.cam_forward()
		if jet_time <= 0.0:
			# Ignition: the thrust starts where you look and shoves you.
			jet_dir = look
			# The kick is for a fresh ignition. It scales with how long the jet was off and
			# never lifts you past the jet's own top speed (tapping used to reach 90 m/s).
			var k0: float = p.velocity.length()
			p.velocity += look * jet_kick * clampf(jet_off / jet_kick_rest, 0.0, 1.0)
			var k1: float = p.velocity.length()
			if k1 > jet_max and k1 > k0:
				p.velocity *= maxf(k0, jet_max) / k1
		jet_off = 0.0
		# The thrust has weight: it swings toward your aim instead of snapping to it. Heading
		# and tilt turn separately, so flipping the aim right round swings the thrust round the
		# horizon (a straight swing between opposite directions went over the top or underneath).
		var tj := minf(1.0, jet_turn * delta)
		var yaw_j := lerp_angle(atan2(jet_dir.x, jet_dir.z), atan2(look.x, look.z), tj)
		var pit_j := lerpf(asin(clampf(jet_dir.y, -1.0, 1.0)), asin(clampf(look.y, -1.0, 1.0)), tj)
		if absf(jet_dir.y) > 0.999:
			yaw_j = atan2(look.x, look.z)   # pointing straight up or down has no heading of its own
		jet_dir = Vector3(sin(yaw_j) * cos(pit_j), sin(pit_j), cos(yaw_j) * cos(pit_j))
		jet_time += delta
		var power = lerpf(jet_thrust_min, jet_thrust, clampf(jet_time / jet_spool, 0.0, 1.0)) * draught
		# Pressing against your travel: the jet throttles down and you brake.
		var fv: Vector3 = p.hv()
		if p.pushing(fv) < p.brake_dot and fv.dot(jet_dir) > 0.0:
			power *= jet_brake
			p.set_hv(fv.move_toward(Vector3.ZERO, p.air_brake * delta))
		var sp0: float = p.velocity.length()
		var vy0: float = p.velocity.y
		var off: float = p.velocity.angle_to(jet_dir) if sp0 > 1.0 else 0.0
		if off > 0.01 and off < 3.1:
			p.velocity = p.velocity.slerp(jet_dir * sp0, minf(1.0, jet_grip * delta / off))
		var top := jet_max * draught
		if p.velocity.dot(jet_dir) < top:
			p.velocity += jet_dir * power * delta
		if not p.is_on_floor():
			p.velocity.y += p.gravity * jet_lift * delta
		# Climb limit: thrust cannot raise the climb rate past jet_climb_max.
		if p.velocity.y > jet_climb_max and p.velocity.y > vy0:
			p.velocity.y = maxf(vy0, jet_climb_max)
		# Total speed limit: turning must not stack old speed on top of new (it used to reach 130 m/s).
		var sp1: float = p.velocity.length()
		if sp1 > top and sp1 > sp0:
			p.velocity *= maxf(sp0, top) / sp1
		flame = true
		vis_mode = "jet"
	else:
		jet_time = 0.0
		jet_off += delta

	if Input.is_action_pressed("jump") and not p.is_on_floor() and p.air_time > 0.25 \
			and p.velocity.y < hover_max_rise * draught and p.drain(36.0 * delta):
		p.velocity.y += (p.gravity + hover_lift * draught) * delta
		flame = true
		vis_mode = "hover"

	if Input.is_action_just_pressed("ability_2") and blast_cd <= 0.0 and p.spend(30.0):
		blast_cd = 0.5
		fan_over = false     # a blast has its own limit
		since_cast = 0.0
		p.boost(0.5)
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
		var bl0: float = p.velocity.length()
		p.velocity += away * blast_force
		if away.y > 0.3:
			p.velocity.y = maxf(p.velocity.y, away.y * blast_force)
		var bl1: float = p.velocity.length()
		if bl1 > blast_max and bl1 > bl0:
			p.velocity *= maxf(bl0, blast_max) / bl1
		Fx.damage_radius(p.get_tree(), point, 6.0, 60.0, "fire")
		vis_target = point
		if fx != null and is_instance_valid(fx):
			fx.blast(point, res.normal if not res.is_empty() else Vector3.ZERO)
		p.fx_event("blast", [point, res.normal if not res.is_empty() else Vector3.ZERO])

	if Input.is_action_just_pressed("ability_3") and burn_left <= 0.0 and p.spend(40.0):
		burn_left = burn_time
		burn_dir = p.cam_forward()
		burn_held = p.wish_dir.dot(burn_dir) < p.brake_dot
	# Pressing against the burn puts it out.
	if burn_left > 0.0:
		var against: bool = p.wish_dir.dot(burn_dir) < p.brake_dot
		if against and not burn_held:
			burn_left = 0.0
		burn_held = burn_held and against
	if burn_left > 0.0:
		burn_left -= delta
		var b0: float = p.velocity.length()
		p.velocity += burn_dir * burn_thrust * draught * delta
		if not p.is_on_floor():
			p.velocity.y += p.gravity * delta
		var b1: float = p.velocity.length()
		if b1 > burn_max * draught and b1 > b0:
			p.velocity *= maxf(b0, burn_max * draught) / b1
		flame = true
		vis_mode = "burn"

	_melt(delta)
	if flame:
		p.boost(0.15)
		p.steer_lock = 0.1   # the flames do the steering: no free air control while thrusting


## In somebody's wind (gusts.gd) the flames push harder, or less (AIR_ON_FIRE); in water
## (waters.gd) less. Fanned
## flames burn on for air_linger after it; speed above what the flames can hold by themselves then runs out
## over about a second.
func _feel_wind(delta: float) -> void:
	if Gusts.on(p) != Vector3.ZERO:
		wind_left = air_linger if air_mode == "fan" else 0.0
		draught = AIR_STRENGTH[air_mode]
	else:
		draught = AIR_STRENGTH[air_mode] if wind_left > 0.0 else 1.0
		wind_left -= delta
	water_left = water_linger if Waters.on(p) != "" else water_left - delta
	if water_left > 0.0:
		draught *= WATER_ON_FIRE
	var thrusting: bool = jet_time > 0.0 or burn_left > 0.0
	if draught > 1.0:
		fan_over = thrusting or fan_over
		return
	var top := (burn_max if burn_left > 0.0 else jet_max) * draught
	var v: float = p.velocity.length()
	if (fan_over or (draught < 1.0 and thrusting)) and v > top:
		p.velocity *= move_toward(v, top, (14.0 if draught == 1.0 else 45.0) * delta) / v
	else:
		fan_over = false


## The flames are hot: what they pass over melts, boils and dries. A pass along a rink leaves a
## track; only staying on it takes the whole rink. Jet and afterburner flames trail behind the
## thrust, hover flames point down.
func _melt(delta: float) -> void:
	var on := {
		"jet": -jet_dir if jet_time > 0.0 else Vector3.ZERO,
		"hover": Vector3.DOWN if vis_mode == "hover" else Vector3.ZERO,
		"burn": -burn_dir if burn_left > 0.0 else Vector3.ZERO,
	}
	for k in on:
		if on[k] == Vector3.ZERO:
			heat_ticks[k] = 0
			continue
		heat_ticks[k] = int(heat_ticks.get(k, 0)) + 1
		if heat_ticks[k] >= HEAT_EVERY:
			heat_ticks[k] = 0
			var from: Vector3 = p.global_position
			Fx.heat(p.get_tree(), from, from + on[k] * heat_reach[k], heat_wide[k], heat_rate[k] * delta * HEAT_EVERY)

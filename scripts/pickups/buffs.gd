extends RefCounted
## What pickups DO to the player. Owned and ticked by the ult system node (player.ult.buffs).
## Everything is undone exactly when it runs out, on respawn and on a run restart (clear()).
##
##   apply("energy")      the energy bar is filled
##   apply("overcharge")  for overcharge_time: a bigger bar that refills faster and never waits
##   apply("surge")       an instant shove along your travel direction, then for surge_time the
##                        ground cannot slow you (so the speed survives a landing) and the view widens
##   apply("ult")         a chunk of ultimate charge
## HUD: active() lists what is running: [{"id", "label", "left", "frac", "color"}].

const COLORS := {
	"energy": Color(0.3, 0.92, 0.62),
	"overcharge": Color(0.78, 0.36, 0.95),
	"surge": Color(1.0, 0.86, 0.22),
	"ult": Color(1.0, 0.97, 0.86),
}

# ---- tuning ----
var overcharge_time := 8.0        # s
var overcharge_bar := 1.5         # bar size multiplier while overcharged
var overcharge_regen := 2.5       # regen multiplier while overcharged
var surge_time := 3.0             # s the ground stays slick and the speed is held
var surge_add := 10.0             # m/s added along your travel direction
var surge_cap := 44.0             # the shove never takes you past this (m/s)
var surge_hold := 6.0             # m/s^2: gentle push that keeps the boosted speed while it lasts
var surge_fov := 9.0              # degrees of extra FOV at the moment of the pickup, fading out
var ult_chunk := 25.0             # percent of an ult per ult pickup

var p
var sys
var overcharge_left := 0.0
var surge_left := 0.0
var surge_speed := 0.0            # horizontal speed the surge tries to hold
var _base_max := 0.0
var _base_regen := 0.0
var _fov := 0.0
var stamp := -100000              # msec tick of the last pickup (HUD pop)
var last := ""


func apply(kind: String) -> void:
	stamp = Time.get_ticks_msec()
	last = kind
	match kind:
		"energy":
			p.energy = p.max_energy
			p.regen_wait = 0.0
		"overcharge":
			if overcharge_left <= 0.0:
				_base_max = p.max_energy
				_base_regen = p.energy_regen
				p.max_energy = _base_max * overcharge_bar
				p.energy_regen = _base_regen * overcharge_regen
			overcharge_left = overcharge_time
			p.energy = p.max_energy
		"surge":
			var hv: Vector3 = p.hv()
			var sp := hv.length()
			var dir: Vector3 = hv / sp if sp > 1.0 else p.flat_forward()
			var add := clampf(surge_cap - sp, 0.0, surge_add)
			p.set_hv(dir * (sp + add))
			surge_speed = sp + add
			surge_left = surge_time
			_fov = surge_fov
		"ult":
			if sys != null:
				sys.add_charge(ult_chunk)


func clear() -> void:
	if overcharge_left > 0.0:
		_end_overcharge()
	overcharge_left = 0.0
	surge_left = 0.0
	_fov = 0.0


func _end_overcharge() -> void:
	# Put back exactly what was taken, unless someone else changed the numbers meanwhile.
	if is_equal_approx(p.max_energy, _base_max * overcharge_bar):
		p.max_energy = _base_max
	if is_equal_approx(p.energy_regen, _base_regen * overcharge_regen):
		p.energy_regen = _base_regen
	p.energy = minf(p.energy, p.max_energy)


func physics(delta: float) -> void:
	if overcharge_left > 0.0:
		overcharge_left -= delta
		p.regen_wait = minf(p.regen_wait, 0.0)
		if overcharge_left <= 0.0:
			_end_overcharge()
	if surge_left > 0.0:
		surge_left -= delta
		p.no_friction = maxf(p.no_friction, 0.25)
		var hv: Vector3 = p.hv()
		var sp := hv.length()
		if sp > 1.0 and sp < surge_speed:
			p.set_hv(hv * (minf(sp + surge_hold * delta, surge_speed) / sp))


func frame(delta: float) -> void:
	_fov = move_toward(_fov, 0.0, delta * surge_fov / maxf(surge_time, 0.1))


func fov_kick() -> float:
	return _fov


func active() -> Array:
	var out := []
	if overcharge_left > 0.0:
		out.append({"id": "overcharge", "label": "OVERCHARGE", "left": overcharge_left,
			"frac": overcharge_left / overcharge_time, "color": COLORS["overcharge"]})
	if surge_left > 0.0:
		out.append({"id": "surge", "label": "SURGE", "left": surge_left,
			"frac": surge_left / surge_time, "color": COLORS["surge"]})
	return out

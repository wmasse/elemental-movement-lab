extends RefCounted
## Base class for an element's ULTIMATE. One file per element: scripts/ultimates/<element>.gd
## (found by name, so adding a new one needs no change anywhere else).
##
## The framework (scripts/ultimates/ult_system.gd, a child node of the player) owns the charge,
## the key, the timer and the lifetime of this object:
##   can_start()      asked when the key is pressed with a full charge
##   start()          the ult begins: `time_left` has been set to duration()
##   physics(delta)   every physics tick while active, AFTER the body has moved
##   frame(delta)     every rendered frame while active (and while lingering, see below)
##   end(clean)       the ult is over. clean = false means "right now" (respawn, element switch,
##                    run restart): drop everything without a goodbye animation
##   lingering()      return true after end() for as long as visuals still need frame() calls
##                    (a retract animation); the framework frees the object when it turns false
## Read-only for everyone else: is_active(), time_left, elapsed, duration().

var p                      # the player body (scripts/player.gd)
var sys                    # the ult system node that owns this object
var active := false
var time_left := 0.0
var elapsed := 0.0


## Name shown on the HUD while it runs.
func title() -> String:
	return "ULTIMATE"


## One line for the controls list.
func help() -> String:
	return ""


## Seconds the ult lasts. The framework ends it when time_left reaches 0;
## an ult can also call finish() itself (a one-shot such as a dive that has landed).
func duration() -> float:
	return 8.0


func can_start() -> bool:
	return true


func start() -> void:
	pass


func physics(_delta: float) -> void:
	pass


func frame(_delta: float) -> void:
	pass


func end(_clean: bool) -> void:
	pass


func lingering() -> bool:
	return false


func is_active() -> bool:
	return active


## Extra keys for the character's animation state (see ult_system.add_state).
func anim_state() -> Dictionary:
	return {}


## Ask the framework to end this ult now, with its normal goodbye.
func finish() -> void:
	if active and sys != null:
		sys.end_ult(true)


## Degrees added to the camera FOV this frame (the framework applies it without touching
## the player's own FOV smoothing).
func fov_kick() -> float:
	return 0.0


# ---------------------------------------------------------------- helpers for ults

## Temporarily change tunables on the element kit (p.el) or on the player body (p). Everything
## is put back by restore_all(), which the framework also calls after end(), so an ult can
## never leave a changed number behind. Unknown names are skipped, so a kit can be retuned or
## a variable renamed without breaking the ult.
var _saved: Array = []            # [object, name, old value]


func override_kit(values: Dictionary) -> void:
	_override(p.el, values, false)


## Multiply numeric tunables instead of replacing them.
func scale_kit(factors: Dictionary) -> void:
	_override(p.el, factors, true)


func override_player(values: Dictionary) -> void:
	_override(p, values, false)


func scale_player(factors: Dictionary) -> void:
	_override(p, factors, true)


func _override(obj, values: Dictionary, as_factor: bool) -> void:
	for k in values:
		if not (k in obj):
			continue
		var dup := false
		for e in _saved:
			if e[0] == obj and e[1] == k:
				dup = true
		if dup:
			continue                    # already overridden: keep the first saved value
		var cur = obj.get(k)
		if as_factor:
			if not (cur is float or cur is int):
				continue
			_saved.append([obj, k, cur])
			obj.set(k, cur * values[k])
		else:
			_saved.append([obj, k, cur])
			obj.set(k, values[k])


func restore_kit() -> void:
	restore_all()


func restore_all() -> void:
	for i in range(_saved.size() - 1, -1, -1):
		var e: Array = _saved[i]
		if is_instance_valid(e[0]) or e[0] is RefCounted:
			e[0].set(e[1], e[2])
	_saved.clear()
	release_energy()


## "Abilities are free during the ult" without touching the kits (their costs are written
## inline) and without the infinite-energy cheat (which would mark a time-trial run as
## practice): call hold_energy() every physics tick; the bar stays full, and the energy the
## player had when the ult began is given back by release_energy() / restore_all().
var _energy_was := -1.0


func hold_energy() -> void:
	if _energy_was < 0.0:
		_energy_was = p.energy
	p.energy = p.max_energy
	p.regen_wait = 0.0


func release_energy() -> void:
	if _energy_was >= 0.0:
		p.energy = minf(_energy_was, p.max_energy)
		_energy_was = -1.0

extends Node
## The Phoenix as OTHER players see it. A child of a remote player's body (scripts/player.gd with
## remote = true): it owns one phoenix.gd look and feeds it from what every machine already has
## about that body (position, velocity, facing) plus the few one-shot events the diver's machine
## sends through p.fx_event (see scripts/ultimates/fire.gd, remote_fx()):
##   ult_start [feet, on_floor]   ult_apex []   ult_dive [dir]
##   ult_impact [point, normal, radius]   ult_end []
##   ult_now [phase, seconds into it, dir]   for someone who joined in the middle: see join()
## It never touches movement or structures (those arrive through the normal channels), and it
## frees itself: when the look has finished, when the body stops being fire or is teleported
## (respawn), or after MAX_LIFE whatever happened (a lost "end" can never leave wings behind).

const Look = preload("res://scripts/looks/ult_fire/phoenix.gd")

const MAX_LIFE := 14.0            # s: hard limit on how long one of these may exist
const MAX_FLIGHT := 6.5           # s: the flight part is over by then even with no end event
const JUMP := 12.0               # m: moving further than this in one frame (beyond what the ult can fly) is a teleport
const MAX_SPEED := 70.0          # m/s: a little over the fastest the ult moves
const RISE_TIME := 0.45            # s the climb takes (only used to time the wings unfurling)
const HANG_TIME := 0.1
const DIVE_FROM := 45.0           # m/s: dive speed range, for how swept the wings are
const DIVE_TO := 65.0

var p
var look
var phase := "rise"
var _t := 0.0
var _phase_t := 0.0
var _dir := Vector3.UP
var _last := Vector3.ZERO
var _over := false
var _clock := 0
var _seen := false                # the body has been put where that player is (see puppet.gd)


func begin(body, feet: Vector3, on_floor: bool) -> void:
	p = body
	_last = p.global_position
	_clock = Time.get_ticks_usec()
	look = Look.new()
	p.add_child(look)
	look.setup(p)
	look.launch(feet, on_floor)


## Joined in the middle of the flight: the bird as it is by now, without the burst of the launch.
func join(body, ph: String, seconds: float, dir: Vector3) -> void:
	p = body
	_last = p.global_position
	_clock = Time.get_ticks_usec()
	look = Look.new()
	p.add_child(look)
	look.setup(p)
	phase = ph
	_phase_t = seconds
	_t = seconds
	_dir = dir


func event(what: String, a: Array) -> void:
	if _over or not is_instance_valid(look):
		return
	match what:
		"ult_apex":
			_go("hang")
			look.apex()
		"ult_dive":
			_go("dive")
			_dir = a[0]
			look.dive_start(_dir)
		"ult_impact":
			look.impact(a[0], a[1], clampf(a[2], 1.0, 40.0))
			stop()
		"ult_end":
			stop()


func stop() -> void:
	if _over:
		return
	_over = true
	phase = ""
	if is_instance_valid(look):
		look.release()


func _go(ph: String) -> void:
	phase = ph
	_phase_t = 0.0


func _process(delta: float) -> void:
	_t += delta
	_phase_t += delta
	if p == null or not is_instance_valid(p) or not is_instance_valid(look):
		queue_free()
		return
	var pos: Vector3 = p.global_position
	var vel: Vector3 = p.velocity
	if not _seen:
		_seen = p.visible             # (just joined: the step to where that player is, is not a teleport)
		_last = pos
	var moved := pos.distance_to(_last)
	# A leap straight along the flight is the connection catching up after a stall, not a respawn.
	var caught_up := not _over and moved < 60.0 and vel.length() > 20.0 \
			and (pos - _last).dot(vel) > 0.9 * moved * vel.length()
	_last = pos
	# Not a phoenix any more: element switched, teleported (respawn), or far too long. The
	# allowance is the ult's own top speed over this frame, so a long frame (a hitch on this
	# machine while the bird is moving at 60 m/s) is never mistaken for a teleport.
	# Measured on the real clock: the copied body is placed by real time, while `delta` is
	# clamped by the engine after a long frame.
	var now := Time.get_ticks_usec()
	var real := maxf(delta, float(now - _clock) / 1000000.0)
	_clock = now
	if p.el_name != "fire" or (moved > JUMP + MAX_SPEED * real * 1.5 and not caught_up) or _t > MAX_LIFE:
		_free_all()
		return
	if not _over and _t > MAX_FLIGHT:
		stop()
	var k := 0.0
	match phase:
		"rise":
			k = clampf(_phase_t / RISE_TIME, 0.0, 1.0)
			_dir = Vector3.UP
		"hang":
			k = clampf(_phase_t / HANG_TIME, 0.0, 1.0)
		"dive":
			var sp := vel.length()
			if sp > 5.0:
				_dir = vel / sp
			k = clampf((sp - DIVE_FROM) / (DIVE_TO - DIVE_FROM), 0.0, 1.0)
	look.update(delta, phase, k, _dir)
	if _over and look.done():
		_free_all()


func _free_all() -> void:
	if is_instance_valid(look):
		look.queue_free()
	queue_free()

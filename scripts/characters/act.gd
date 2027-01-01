extends RefCounted
## Acting beats shared by the five hero rigs: the timing that turns "a pose blends in" into
## "a body does something": wind-up, strike past the pose, settle, follow-through, plus squash and
## stretch and the idle weight shift.
##
##     const Act = preload("res://scripts/characters/act.gd")
##     var act := Act.new()
##     act.update(dt, key, idle)      every frame. key = the ability / ultimate in play ("" = none);
##                                    a new key starts a beat by itself. idle = standing still.
##     act.pulse("blast")             a cast that has no held state (a one-shot)
##
## What a rig reads afterwards (all plain floats, so remote players act the same from the state):
##   antic    0..1   the wind-up: up at once, gone by the time the strike lands. Add the COUNTER
##                   pose (coil away from where the move goes, sink, shoulders turn) times this.
##   strike   0..~1.25..1   the pose itself: shoots past 1, comes back, holds while the key is held,
##                   falls (with a small swing below 0) after it. Multiply the ability pose by it.
##   follow   1..0   after the action ends: the part of the body that keeps going. Add a "carry
##                   on" pose (arm swings through, chest keeps turning) times this.
##   stretch  ~0.9..1.12   body length: shorter in the wind-up, longer through the strike. Multiply
##                   it into the rig's own squash (y by stretch, x and z by 1 / sqrt(stretch)).
##   shift    -1..1  idle: which leg carries the weight (+ = the character's right). Moves over
##                   every few seconds with a settle. Hips go toward it, shoulders tilt against it.
##   breath   -1..1  slow breathing
##   key      the action the values belong to (it stays through the follow-through)
##   age      seconds since it started
##
## Timings (research: even one frame of wind-up reads; overshoot the extreme by a frame or two and
## hold it; ultimates get a longer wind-up): ability wind-up 0.07 s, ultimate 0.16 s
## (keys that begin with "ult"), or pass your own to pulse() / set `times`.

const LN2 := 0.69314718

var antic := 0.0
var strike := 0.0
var follow := 0.0
var stretch := 1.0
var shift := 0.0
var breath := 0.0
var key := ""
var age := 99.0
## Per-key overrides: {"slam": {"antic": 0.12, "power": 1.4, "hold": 0.3}}
var times := {}
## Dev: scales time for the review sheets (1 = normal).
static var debug_speed := 1.0

var _cur := ""
var _held := false
var _a_time := 0.07
var _hold := 0.18
var _power := 1.0
var _s := 0.0
var _sv := 0.0
var _f := 0.0
var _fv := 0.0
var _st := 1.0
var _sh := 0.0
var _shv := 0.0
var _sh_goal := 0.0
var _sh_in := 1.5
var _t := 0.0
var _kicked := true


func pulse(name: String, antic_time := -1.0, power := 1.0, hold := 0.18) -> void:
	_begin(name, antic_time, power, hold)
	_held = false


func _begin(name: String, antic_time: float, power: float, hold: float) -> void:
	var o: Dictionary = times.get(name, {})
	key = name
	age = 0.0
	_a_time = float(o.get("antic", antic_time if antic_time > 0.0 else (0.16 if name.begins_with("ult") else 0.07)))
	_power = float(o.get("power", power))
	_hold = float(o.get("hold", hold))
	_kicked = false


func update(delta: float, cur := "", idle := false) -> void:
	var dt := clampf(delta, 0.0001, 0.05) * debug_speed
	_t += dt
	if cur != _cur:
		if cur != "":
			_begin(cur, -1.0, 1.0, 0.18)
			_held = true
		else:
			_held = false
		_cur = cur
	age += dt
	# wind-up: there at once, gone as the strike lands
	var u := age / maxf(_a_time, 0.001)
	antic = (smoothstep(0.0, 0.22, u) * (1.0 - smoothstep(0.6, 1.15, u))) * _power if u < 1.2 else 0.0
	# strike: a spring chasing 1, so it overshoots and settles; released, it falls back
	var on := key != "" and age >= _a_time * 0.6 and (_held or age < _a_time + _hold)
	var was := _s
	var f := 5.2 if on else 3.4
	var z := 0.42 if on else 0.55
	var steps := int(ceil(dt / 0.008))
	var h := dt / maxf(steps, 1)
	var k := (TAU * f) * (TAU * f)
	var d := 2.0 * z * TAU * f
	var goal := 1.0 if on else 0.0
	for i in steps:
		_sv += (-k * (_s - goal) - d * _sv) * h
		_s += _sv * h
	strike = _s
	# follow-through: kicked when the action lets go, rings out
	if not on and not _kicked and age > _a_time:
		_kicked = true
		_fv += 9.0 * _power * clampf(was, 0.0, 1.0)
	var kf := (TAU * 2.1) * (TAU * 2.1)
	var df := 2.0 * 0.5 * TAU * 2.1
	for i in steps:
		_fv += (-kf * _f - df * _fv) * h
		_f += _fv * h
	follow = _f
	if not on and age > _a_time + _hold and absf(_s) < 0.01 and absf(_sv) < 0.05 and absf(_f) < 0.01 and absf(_fv) < 0.05 and not _held:
		key = ""
	# squash and stretch: down into the wind-up, long through the strike
	var goal_st := 1.0 - 0.085 * antic + 0.11 * clampf(_sv / 14.0, -0.5, 1.0) * _power
	_st = lerpf(_st, goal_st, 1.0 - exp(-LN2 * dt / 0.022))
	stretch = clampf(_st, 0.86, 1.14)
	# idle weight shift
	if idle:
		_sh_in -= dt
		if _sh_in <= 0.0:
			_sh_in = randf_range(3.5, 7.5)
			_sh_goal = (-1.0 if _sh_goal > 0.0 else 1.0) * randf_range(0.65, 1.0)
	else:
		_sh_goal = 0.0
		_sh_in = minf(_sh_in, 1.2)
	var ks := (TAU * 0.95) * (TAU * 0.95)
	var ds := 2.0 * 0.62 * TAU * 0.95
	for i in steps:
		_shv += (-ks * (_sh - _sh_goal) - ds * _shv) * h
		_sh += _shv * h
	shift = _sh
	breath = sin(_t * 1.55)


## The usual way to use the beat on a pose table: `pose` gets `counter` in the wind-up, `action`
## at strike strength and `carry` as follow-through. Poses are {joint key: Vector3 degrees}.
func apply(pose: Dictionary, action: Dictionary, counter := {}, carry := {}) -> void:
	for k2 in action:
		pose[k2] = pose.get(k2, Vector3.ZERO) + action[k2] * strike
	for k2 in counter:
		pose[k2] = pose.get(k2, Vector3.ZERO) + counter[k2] * antic
	for k2 in carry:
		pose[k2] = pose.get(k2, Vector3.ZERO) + carry[k2] * follow


## Idle weight shift as pose offsets for the usual joints (pelvis, torso, head, thighs): hips
## slide and drop toward the carrying leg, the shoulder line tilts against them, the head stays
## level. `amount` in degrees (about 5 reads without swaying). Keys are the rig's own joint keys.
func weight_shift(pose: Dictionary, keys := {"pel": "pel", "tor": "tor", "hd": "hd", "thR": "thR", "thL": "thL"}, amount := 5.0) -> void:
	var s := shift * amount
	var b := breath
	_add(pose, keys.get("pel", ""), Vector3(0, 0, -s))
	_add(pose, keys.get("tor", ""), Vector3(b * 0.9, s * 0.6, s * 1.5))
	_add(pose, keys.get("hd", ""), Vector3(-b * 0.5, -s * 0.5, -s * 0.6))
	_add(pose, keys.get("thR", ""), Vector3(0, 0, s * 0.9))
	_add(pose, keys.get("thL", ""), Vector3(0, 0, s * 0.9))


static func _add(pose: Dictionary, k2: String, v: Vector3) -> void:
	if k2 != "":
		pose[k2] = pose.get(k2, Vector3.ZERO) + v

extends "res://scripts/skins/rig.gd"
## "Winding Down": the key in her back turns with her real speed, a dash is a pirouette, and
## on the home screen she is a doll that has run down and is wound up again.

var _key := 0.0
var _rate := 0.0
var _spin := 9.0               # s since the last dash
var _tick := 0.0
var _tilt := 0.0


func event(what: String, _args: Array) -> void:
	if what == "dash":
		_spin = 0.0


func move() -> void:
	# turns a second: ticking over at rest, a blur at full speed, wild in the ultimate
	var want := 0.22 + speed * 0.055 + ult * 5.0
	if player == null and intro_t < skin.intro_time:
		want = 2.6 if intro_t > 0.35 and intro_t < 1.5 else 0.15
	_rate = lerpf(_rate, want, 1.0 - exp(-5.0 * delta))
	_key = fposmod(_key + _rate * TAU * delta, TAU)
	# at rest the key moves the way a clockwork does: in little steps
	var step := TAU / 24.0
	var slow := 1.0 - smoothstep(0.5, 1.2, _rate)
	var f := _key / step
	var shown := lerpf(_key, (floorf(f) + smoothstep(0.55, 1.0, f - floorf(f))) * step, slow)
	turn_piece("key", Vector3.BACK, -shown, 1.0 + 0.10 * ult * sin(t * 31.0))

	# a doll's head: it holds still, then clicks over a little
	_tick += delta
	if _tick > 1.1:
		_tick = 0.0
		_tilt = [0.0, 0.07, -0.05, 0.03][randi() % 4]
	if player == null or speed < 1.0:
		turn_bone("head", Vector3.BACK, _tilt)

	# pirouette: one full turn of the whole body
	_spin += delta
	if _spin < 0.5:
		var k := _spin / 0.5
		turn_bone("pelvis", Vector3.UP, TAU * (1.0 - pow(1.0 - k, 2.4)))

	if player == null:
		_intro()


## Slumped over, wound up click by click, then one slow turn on the spot.
func _intro() -> void:
	if intro_t >= skin.intro_time:
		return
	var s := floorf(intro_t * 14.0) / 14.0          # jerky, a few pictures a second
	var down := 1.0 - smoothstep(0.45, 1.5, s)
	turn_bone("spine", Vector3.RIGHT, -0.75 * down)
	turn_bone("head", Vector3.RIGHT, -0.7 * down)
	turn_bone("head", Vector3.BACK, 0.35 * down)
	turn_bone("arm_u_R", Vector3.RIGHT, -0.5 * down)
	turn_bone("arm_u_L", Vector3.BACK, -0.25 * down)
	var k := clampf((intro_t - 1.5) / (skin.intro_time - 1.5), 0.0, 1.0)
	turn_bone("pelvis", Vector3.UP, TAU * smoothstep(0.0, 1.0, k))

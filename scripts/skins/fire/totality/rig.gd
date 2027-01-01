extends "res://scripts/skins/rig.gd"
## "Totality": the corona behind the head turns slowly and flares with the fire; the little planet
## runs round it. Home screen: the black sun slides up behind them and lights.

var _a := 0.0
var _b := 0.0
var _flare := 0.0
var _kick := 0.0


func event(what: String, _args: Array) -> void:
	if what in ["blast", "ult_impact", "ult_start", "burn"]:
		_kick = 1.0


func move() -> void:
	var want := ult * 0.55
	match mode:
		"jet": want += 0.28
		"hover": want += 0.14
		"burn": want += 0.5
	_kick = maxf(0.0, _kick - delta * 1.8)
	_flare = lerpf(_flare, want, 1.0 - exp(-7.0 * delta))
	_a += delta * (0.25 + 2.2 * _flare)
	_b += delta * (0.9 + 1.6 * _flare)
	var breath := 0.025 * sin(t * 2.3) + 0.035 * _flare * sin(t * 23.0)
	var size := 1.0 + breath + 0.35 * _flare + 0.40 * _kick * _kick
	var turn := _a
	if player == null and intro_t < skin.intro_time:
		# a dead black disc ... first contact ... and the ring catches all at once
		var k := clampf((intro_t - 0.9) / 0.5, 0.0, 1.0)
		size *= 0.62 + 0.38 * k + 0.55 * k * maxf(0.0, 1.0 - (intro_t - 0.9) * 1.1)
		turn += TAU * 0.5 * pow(1.0 - clampf((intro_t - 0.9) / 1.6, 0.0, 1.0), 3.0)
		var low := 1.0 - smoothstep(0.5, 1.15, intro_t)
		turn_bone("spine", Vector3.RIGHT, -0.28 * low)
		turn_bone("head", Vector3.RIGHT, -0.55 * low + 0.20 * k * (1.0 - smoothstep(1.6, 2.6, intro_t)))
		var arms := smoothstep(0.8, 1.2, intro_t) * (1.0 - smoothstep(2.0, 2.8, intro_t))
		turn_bone("upper_arm_R", Vector3.BACK, 1.1 * arms)
		turn_bone("upper_arm_L", Vector3.BACK, -1.1 * arms)
	_spin("corona", turn, size)
	_spin("orrery", -_b, 1.0 + 0.5 * (size - 1.0))


## Round the disc's own axis (it leans back a little: tools/skin_totality_build.py DN).
func _spin(piece: String, angle: float, size: float) -> void:
	turn_piece(piece, Vector3(0.0, 0.16, 1.0).normalized(), angle, size)

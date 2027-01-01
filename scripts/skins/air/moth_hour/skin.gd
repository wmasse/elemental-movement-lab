extends "res://scripts/skins/skin.gd"
## AIR, legendary: "Moth Hour". Every lamp in the city leans a little when she passes.

const DIR := "res://scripts/skins/air/moth_hour/"
const ART := "res://assets/skins/moth_hour/"

const PLUM := Color(0.33, 0.20, 0.54)
const INK := Color(0.16, 0.08, 0.28)
const LILAC := Color(0.71, 0.56, 0.95)
const CREAM := Color(1.0, 0.95, 0.80)
const GOLD := Color(0.95, 0.64, 0.14)
const LAMP := Color(1.0, 0.82, 0.40)


func _init() -> void:
	note = "Every lamp in the city leans a little when she passes."
	swatch = [PLUM, CREAM, GOLD]
	tint = LAMP
	glb = ART + "moth_hour.glb"
	replaces = ["torso", "head", "arms", "legs", "back", "prop", "cloth"]
	rig = DIR + "rig.gd"
	shade_base = {"ao": 1.0, "cam_rim": 0.36, "cam_rim_color": Color(1.0, 0.84, 0.58)}
	shade = {
		"plum": {"glow": 0.10, "gloss": 0.15, "gloss_size": 0.06, "gloss_color": Color(0.75, 0.62, 1.0)},
		"plum_dk": {"glow": 0.06, "gloss": 0.15, "gloss_size": 0.06, "gloss_color": Color(0.62, 0.50, 0.95)},
		"lilac": {"glow": 0.14},
		"cream": {"glow": 0.34},
		"fur": {"glow": 0.34},
		"gold": {"glow": 0.22, "gloss": 0.7, "gloss_size": 0.1, "gloss_color": Color(1.0, 0.96, 0.8), "metal": 0.7},
		"lamp": {"glow": 0.85, "ao": 0.0},
		"hollow": {"shade": 0.0},
	}
	figure = {"shade": 1.1, "sat": 1.05, "lift": 0.16, "rim": 0.4, "rim_color": Color(1.0, 0.86, 0.62)}

	palette_in = {
		"ribbon": {"core": LAMP, "body": LILAC, "ink": INK},
		"stroke": {"core": LAMP, "body": LILAC, "ink": INK},
		"wall": {"core": LAMP, "body": PLUM.lerp(LILAC, 0.45), "ink": INK},
		"column": {"tint": Color(1.0, 0.84, 0.56)},
	}
	for n in ["ribbon", "puff", "stroke"]:
		shaders[n] = DIR + n + ".gdshader"

	sounds = {
		"air_jump": {"f": ART + "wingbeat_%d.wav", "n": 2, "vol": -6.0},
		"air_dash": {"f": ART + "blink.wav", "vol": -5.0},
		"air_glide_start": {"f": ART + "open.wav", "vol": -9.0},
		"air_glide_loop": {"f": ART + "flutter_loop.ogg", "vol": -9.0},
		"air_glide_end": {"f": ART + "fold.wav", "vol": -12.0},
		"air_updraft_cast": {"f": ART + "lamps_up.wav", "vol": -6.0},
		"air_updraft_loop": {"f": ART + "lamps_loop.ogg", "vol": -9.0},
		"ult_start_air": {"f": ART + "moth_hour.wav", "vol": -1.0},
		"ult_loop_air": {"f": ART + "moth_hour_loop.ogg", "vol": -8.0},
	}
	motion = {"f": ART + "hum.ogg", "vol": -20.0, "from": 4.0, "full": 30.0, "slow": 0.9, "fast": 1.2, "ult": 0.8}
	intro_sound = "ult_start_air"
	intro_time = 3.2
	previews = [["WING BEAT", ART + "card_jump.png"], ["BLINK", ART + "card_gust.png"], ["MOTH GLIDE", ART + "card_glide.png"],
		["LAMPLIGHT", ART + "card_updraft.png"], ["EYE OF THE STORM", ART + "card_ult.png"]]


func effect(what: String, root, _p, args: Array) -> bool:
	match what:
		"air:jump":
			load(DIR + "fx.gd").jump(root, args[0], args[1])
			return true
		"air:dash":
			load(DIR + "fx.gd").dash(root, args[0], args[1], args[2])
			return true
	return false


func made(what: String, node: Node3D) -> void:
	match what:
		"air:updraft":
			load(DIR + "fx.gd").updraft(node)
		"air:ult":
			load(DIR + "fx.gd").storm(node)

extends "res://scripts/skins/skin.gd"
## AIR, legendary: "Thousand Folds". Folded from every letter that was never delivered.

const DIR := "res://scripts/skins/air/thousand_folds/"
const ART := "res://assets/skins/thousand_folds/"

const PAPER := Color(1.0, 0.985, 0.95)
const FOLD := Color(0.76, 0.78, 0.95)
const VERM := Color(0.91, 0.25, 0.16)
const INDIGO := Color(0.20, 0.27, 0.66)
const INK := Color(0.10, 0.12, 0.34)


func _init() -> void:
	note = "Folded from every letter that was never delivered."
	swatch = [PAPER, VERM, INDIGO]
	tint = FOLD
	glb = ART + "thousand_folds.glb"
	replaces = ["torso", "head", "arms", "legs", "back", "prop", "cloth"]
	rig = DIR + "rig.gd"
	shade_base = {"ao": 1.0, "cam_rim": 0.20, "cam_rim_color": Color(0.90, 0.92, 1.0)}
	shade = {
		"paper": {"shade": 0.85, "glow": 0.10},
		"fold": {"shade": 0.85, "glow": 0.06},
		"verm": {"glow": 0.10},
		"indigo": {"glow": 0.05},
		"stamp": {"glow": 0.15},
		"night": {"gloss": 0.9, "gloss_size": 0.12, "gloss_color": Color(0.8, 0.85, 1.0)},
	}
	figure = {"shade": 1.15, "sat": 1.08}

	palette_in = {
		"ribbon": {"core": PAPER, "body": Color(0.84, 0.86, 0.98), "ink": INK},
		"stroke": {"core": PAPER, "body": Color(0.84, 0.86, 0.98), "ink": INK},
		"wall": {"core": PAPER, "body": Color(0.66, 0.70, 0.95), "ink": INDIGO},
		"column": {"tint": Color(0.82, 0.85, 1.0)},
	}
	for n in ["ribbon", "puff", "stroke"]:
		shaders[n] = DIR + n + ".gdshader"

	sounds = {
		"air_jump": {"f": ART + "snap_%d.wav", "n": 2, "vol": -6.0},
		"air_dash": {"f": ART + "dart.wav", "vol": -5.0},
		"air_glide_start": {"f": ART + "unfold.wav", "vol": -9.0},
		"air_glide_loop": {"f": ART + "flutter_loop.ogg", "vol": -9.0},
		"air_glide_end": {"f": ART + "fold.wav", "vol": -12.0},
		"air_updraft_cast": {"f": ART + "pinwheel.wav", "vol": -6.0},
		"air_updraft_loop": {"f": ART + "pinwheel_loop.ogg", "vol": -9.0},
		"ult_start_air": {"f": ART + "flock.wav", "vol": -1.5},
		"ult_loop_air": {"f": ART + "flock_loop.ogg", "vol": -8.0},
	}
	motion = {"f": ART + "pages.ogg", "vol": -20.0, "from": 4.0, "full": 30.0, "slow": 0.9, "fast": 1.25, "ult": 1.0}
	intro_sound = "ult_start_air"
	intro_time = 3.2
	previews = [["PAPER FAN", ART + "card_jump.png"], ["SPECIAL DELIVERY", ART + "card_gust.png"], ["UNFOLDED", ART + "card_glide.png"],
		["PINWHEEL", ART + "card_updraft.png"], ["EYE OF THE STORM", ART + "card_ult.png"]]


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

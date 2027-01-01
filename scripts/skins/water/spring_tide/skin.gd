extends "res://scripts/skins/skin.gd"
## WATER, legendary: "Spring Tide". The sea only ever rose because Sael asked it to.

const DIR := "res://scripts/skins/water/spring_tide/"
const ART := "res://assets/skins/spring_tide/"
const WaterFx = preload("res://scripts/looks/water/water_fx.gd")

const NIGHT := Color(0.137, 0.173, 0.431)
const PEARL := Color(0.945, 0.929, 0.973)
const GOLD := Color(0.96, 0.80, 0.44)
const DEEP := Color(0.13, 0.18, 0.50)
const SILVER := Color(0.36, 0.53, 0.92)
const PALE := Color(0.76, 0.86, 1.0)
const FOAM := Color(1.0, 0.98, 0.94)
const INK := Color(0.045, 0.05, 0.18)


func _init() -> void:
	note = "The sea only ever rose because Sael asked it to."
	swatch = [NIGHT, PEARL, GOLD]
	tint = PALE
	glb = ART + "spring_tide.glb"
	replaces = ["torso", "head", "arms", "legs", "back", "prop", "cloth"]
	rig = DIR + "rig.gd"
	shade_base = {"ao": 1.0, "cam_rim": 0.35, "cam_rim_color": Color(0.70, 0.80, 1.0)}
	shade = {
		"night": {"glow": 0.06, "gloss": 0.25, "gloss_size": 0.07, "gloss_color": Color(0.62, 0.72, 1.0)},
		"night_dk": {"glow": 0.06, "gloss": 0.35, "gloss_size": 0.07, "gloss_color": Color(0.55, 0.66, 1.0)},
		"dusk": {"shade": 0.6, "glow": 0.08},
		"tide": {"glow": 0.12},
		"pearl": {"shade": 0.6, "glow": 0.14, "gloss": 0.5, "gloss_size": 0.09, "gloss_color": Color(1.0, 0.95, 0.90)},
		"pearl_sh": {"glow": 0.10},
		"gold": {"glow": 0.18, "gloss": 0.7, "gloss_size": 0.1, "gloss_color": Color(1.0, 0.98, 0.82), "metal": 0.6},
		"moonlit": {"glow": 0.60, "shade": 0.3, "ao": 0.3},
		"mask_dark": {"glow": 0.12},
		"eye_moon": {"glow": 0.95, "shade": 0.0, "ao": 0.0},
		"skin_sael": {"glow": 0.05},
	}
	figure = {"shade": 1.15, "sat": 1.05, "lift": 0.20, "rim": 0.45, "rim_color": Color(0.80, 0.88, 1.0)}

	# silver water with moonlight on it
	palette = {"c_deep": DEEP, "c_mid": SILVER, "c_light": PALE, "c_foam": FOAM, "c_ink": INK, "c_sky": GOLD, "c_belly": Color(0.90, 0.92, 1.0)}
	palette_in = {"mud": {"c_sky": Color(0.66, 0.70, 0.80), "c_ink": Color(0.16, 0.085, 0.10)}}      # wet ground stays wet ground
	for n in ["geyser", "puddle", "ring", "splat", "arm", "mantle", "shield"]:
		shaders[n] = DIR + n + ".gdshader"

	sounds = {
		"water_cast": {"f": ART + "moon_cast.wav", "vol": -9.0},
		"water_attach": {"f": ART + "crescent_cast.wav", "vol": -10.5},
		"water_swing_loop": {"f": ART + "swing_loop.ogg", "vol": -9.5},
		"water_zip_loop": {"f": ART + "zip_loop.ogg", "vol": -7.5},
		"water_release": {"f": ART + "let_go.wav", "vol": -9.0},
		"water_geyser": {"f": ART + "moonrise.wav", "vol": -9.0},
		"water_puddle": {"f": ART + "still_water.wav", "vol": -11.5},
		"launch_water": {"f": ART + "lift.wav", "vol": -9.0},
		"ult_start_water": {"f": ART + "spring_tide.wav", "vol": -1.5},
		"ult_water_throw": {"f": ART + "arm_throw.wav", "vol": -6.5},
		"ult_water_latch": {"f": ART + "arm_latch.wav", "vol": -4.5},
		"ult_water_haul": {"f": ART + "arm_haul.ogg", "vol": -9.0},
		"ult_water_slam": {"f": ART + "arm_slam.wav", "vol": -10.0},
		"ult_loop_water": {"f": ART + "tide_loop.ogg", "vol": -5.5},
	}
	motion = {"f": ART + "orbit.ogg", "vol": -21.0, "from": 4.0, "full": 32.0, "slow": 0.9, "fast": 1.15, "ult": 1.0}
	intro_sound = "ult_start_water"
	intro_time = 3.6
	previews = [["MOON LINE", ART + "card_swing.png"], ["CRESCENT PULL", ART + "card_zip.png"], ["MOONRISE", ART + "card_geyser.png"],
		["STILL WATER", ART + "card_puddle.png"], ["EIGHT ARMS", ART + "card_ult.png"]]


func made(what: String, node: Node3D) -> void:
	match what:
		"water:kit":
			var r = load(DIR + "line.gd").new()
			r.tendril = node.tendril
			node.add_child(r)
		"water:geyser":
			for n in node.get_children():
				if n is MeshInstance3D:
					n.mesh = WaterFx.tube(40, 48)      # finer: the cup has petals
			node.add_child(load(DIR + "rise.gd").new())
		"water:ult":
			if "_arms" in node:
				node.add_child(load(DIR + "ult.gd").new())

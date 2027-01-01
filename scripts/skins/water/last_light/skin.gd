extends "res://scripts/skins/skin.gd"
## WATER, legendary: "Last Light". The lighthouse went under in a storm. The keeper never left.

const DIR := "res://scripts/skins/water/last_light/"
const WaterFx = preload("res://scripts/looks/water/water_fx.gd")
const ART := "res://assets/skins/last_light/"

const OILSKIN := Color(0.949, 0.694, 0.133)
const SEA := Color(0.10, 0.50, 0.54)
const SEA_DEEP := Color(0.045, 0.21, 0.27)
const SEA_LIGHT := Color(0.42, 0.83, 0.76)
const FOAM := Color(0.97, 0.97, 0.88)
const LAMP := Color(1.0, 0.90, 0.52)
const INK := Color(0.025, 0.085, 0.12)
const ROOF := Color(0.824, 0.227, 0.169)


func _init() -> void:
	note = "The lighthouse went under in a storm. The keeper never left his post."
	swatch = [OILSKIN, SEA, ROOF]
	tint = LAMP
	glb = ART + "last_light.glb"
	replaces = ["torso", "head", "arms", "legs", "back", "prop", "cloth"]
	rig = DIR + "rig.gd"
	shade_base = {"ao": 1.0, "cam_rim": 0.35, "cam_rim_color": Color(0.72, 0.95, 0.88)}
	shade = {
		"oilskin": {"gloss": 0.55, "gloss_size": 0.09, "gloss_color": Color(1.0, 0.98, 0.82), "glow": 0.06},
		"oilskin_dk": {"gloss": 0.3, "gloss_size": 0.08, "gloss_color": Color(1.0, 0.85, 0.5)},
		"sea_dark": {"gloss": 0.35, "gloss_size": 0.07, "gloss_color": Color(0.5, 0.85, 0.85), "glow": 0.06},
		"sea_teal": {"glow": 0.12},
		"kelp": {"gloss": 0.5, "gloss_size": 0.1, "gloss_color": Color(0.75, 1.0, 0.72), "glow": 0.10},
		"roof_red": {"gloss": 0.45, "gloss_size": 0.08, "glow": 0.10},
		"brass": {"glow": 0.16, "gloss": 0.7, "gloss_size": 0.1, "gloss_color": Color(1.0, 0.96, 0.75), "metal": 0.7},
		"iron": {"gloss": 0.5, "gloss_size": 0.08, "gloss_color": Color(0.75, 0.9, 1.0), "metal": 0.5},
		"mask_pearl": {"gloss": 0.4, "gloss_size": 0.07, "glow": 0.25},
		"lamp": {"glow": 1.0, "ao": 0.0},
		"skin_drowned": {"glow": 0.16},
	}
	figure = {"shade": 1.1, "sat": 1.0, "lift": 0.18, "rim": 0.45, "rim_color": Color(1.0, 0.90, 0.58)}

	# a green northern sea with lamplight in it
	palette = {"c_deep": SEA_DEEP, "c_mid": SEA, "c_light": SEA_LIGHT, "c_foam": FOAM, "c_ink": INK, "c_sky": LAMP, "c_belly": Color(0.90, 0.94, 0.74)}
	palette_in = {"mud": {"c_sky": Color(0.66, 0.70, 0.80), "c_ink": Color(0.16, 0.085, 0.10)}}      # wet ground stays wet ground
	for n in ["geyser", "puddle", "ring", "splat"]:
		shaders[n] = DIR + n + ".gdshader"

	sounds = {
		"water_cast": {"f": ART + "anchor_throw.wav", "vol": -9.0},
		"water_attach": {"f": ART + "kelp_throw.wav", "vol": -9.0},
		"water_swing_loop": {"f": ART + "chain_loop.ogg", "vol": -13.0},
		"water_zip_loop": {"f": ART + "reel_loop.ogg", "vol": -10.5},
		"water_release": {"f": ART + "release.wav", "vol": -9.0},
		"water_geyser": {"f": ART + "breaker.wav", "vol": -6.0},
		"water_puddle": {"f": ART + "pool.wav", "vol": -10.0},
		"ult_start_water": {"f": ART + "foghorn.wav", "vol": -5.0},
		"ult_loop_water": {"f": ART + "bell_buoy_loop.ogg", "vol": -11.0},
		"ult_water_throw": {"f": ART + "anchor_throw.wav", "vol": -8.0},
		"ult_water_haul": {"f": ART + "chain_loop.ogg", "vol": -9.0},
	}
	motion = {"f": ART + "clockwork.ogg", "vol": -20.0, "from": 4.0, "full": 32.0, "slow": 0.8, "fast": 1.3, "ult": 1.1}
	intro_sound = "ult_start_water"
	intro_time = 3.4
	previews = [["ANCHOR SWING", ART + "card_swing.png"], ["KELP LINE", ART + "card_zip.png"], ["BREAKER", ART + "card_geyser.png"],
		["LAMPLIT POOL", ART + "card_puddle.png"], ["EIGHT ARMS", ART + "card_ult.png"]]


func made(what: String, node: Node3D) -> void:
	match what:
		"water:kit":
			var r = load(DIR + "rope.gd").new()
			r.tendril = node.tendril
			node.add_child(r)
		"water:geyser":
			if node.grounded:
				node.add_child(load(DIR + "reef.gd").new())
			for n in node.get_children():
				if n is MeshInstance3D:
					n.mesh = WaterFx.tube(34, 48)      # finer: the crown has fingers
		"water:ult":
			load(DIR + "ult.gd").dress(node)

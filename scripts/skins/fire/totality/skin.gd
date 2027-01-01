extends "res://scripts/skins/skin.gd"
## FIRE, legendary: "Totality". For four minutes the whole world looks up. Finally, a proper audience.

const DIR := "res://scripts/skins/fire/totality/"
const ART := "res://assets/skins/totality/"

const NIGHT := Color(0.085, 0.07, 0.125)
const NIGHT_LITE := Color(0.17, 0.13, 0.23)
const GOLD := Color(1.0, 0.73, 0.20)
const LIGHT := Color(1.0, 0.94, 0.70)
const FLAME := Color(1.0, 0.45, 0.07)
const CRIMSON := Color(0.70, 0.12, 0.13)


func _init() -> void:
	note = "For four minutes the whole world looks up. Finally, a proper audience."
	swatch = [NIGHT, GOLD, FLAME]
	tint = GOLD
	glb = ART + "totality.glb"
	replaces = ["torso", "head", "arms", "legs", "back", "prop", "cloth"]
	rig = DIR + "rig.gd"
	shade_base = {"ao": 1.0, "cam_rim": 0.42, "cam_rim_color": Color(1.0, 0.62, 0.25)}
	shade = {
		"night": {"gloss": 0.35, "gloss_size": 0.07, "gloss_color": Color(0.62, 0.58, 0.9), "glow": 0.05},
		"night_lite": {"gloss": 0.35, "gloss_size": 0.07, "gloss_color": Color(0.7, 0.64, 0.95), "glow": 0.06},
		"gold": {"glow": 0.22, "gloss": 0.75, "gloss_size": 0.1, "gloss_color": Color(1.0, 0.97, 0.8), "metal": 0.8},
		"gold_dk": {"glow": 0.08, "gloss": 0.5, "gloss_size": 0.1, "gloss_color": Color(1.0, 0.85, 0.5)},
		"corona": {"glow": 0.85, "ao": 0.0},
		"corona_hot": {"glow": 1.0, "ao": 0.0},
		"ivory": {"gloss": 0.35, "gloss_size": 0.07, "glow": 0.25},
		"crimson": {"glow": 0.12},
		"dusk": {"glow": 0.30},
		"hollow": {"shade": 0.0},
	}
	figure = {"shade": 1.1, "sat": 1.0, "lift": 0.22, "rim": 0.5, "rim_color": Color(1.0, 0.66, 0.28)}

	# fire turned inside out: black at the core, a line of light, and orange outside, so that it is
	# still a flame against dark ground
	colors = {
		"CORE_A": Color(0.05, 0.04, 0.08), "CORE_B": NIGHT, "BODY_A": NIGHT, "BODY_B": NIGHT_LITE,
		"PLASMA_A": GOLD, "PLASMA_B": FLAME,
		"LOW_CORE_A": Color(0.10, 0.05, 0.07), "LOW_CORE_B": Color(0.16, 0.06, 0.07), "LOW_BODY_A": Color(0.16, 0.06, 0.07),
		"LOW_BODY_B": Color(0.24, 0.07, 0.07), "LOW_PLASMA_A": Color(0.85, 0.28, 0.08), "LOW_PLASMA_B": CRIMSON,
		"RING_A": GOLD, "RING_B": LIGHT, "RING_C": FLAME, "HOOP_A": GOLD, "HOOP_B": LIGHT, "HOOP_C": GOLD, "FAN_A": LIGHT, "FAN_B": GOLD, "HALO": Color(0.42, 0.17, 0.03), "HALO_LOW": Color(0.8, 0.14, 0.08),
		"HALO_ULT": Color(0.72, 0.32, 0.08), "FLASH_IGNITE": LIGHT, "FLASH_BURN": LIGHT, "FLASH_BLAST": LIGHT,
		"FLASH_LAUNCH": LIGHT, "FLASH_APEX": LIGHT, "FLASH_IMPACT": LIGHT,
	}
	palette_in = {
		"trail": {"c0": NIGHT, "c1": LIGHT, "c2": GOLD, "c3": FLAME},
		"speedlines": {"col": LIGHT, "col2": FLAME},
		"ripple": {"col_core": LIGHT, "col_a": GOLD, "col_b": FLAME},
		"scorch": {"col_core": LIGHT, "col_a": GOLD, "col_b": FLAME, "col_c": CRIMSON, "char_col": NIGHT},
	}
	for n in ["flame", "fireball", "blast", "wing"]:
		shaders[n] = DIR + n + ".gdshader"

	sounds = {
		"fire_jet_start": {"f": ART + "jet_start.wav", "vol": -6.0},
		"fire_jet_loop": {"f": ART + "jet_loop.ogg", "vol": -7.0},
		"fire_hover_loop": {"f": ART + "hover_loop.ogg", "vol": -8.0},
		"fire_burn_start": {"f": ART + "flare.wav", "vol": -4.0},
		"fire_burn_loop": {"f": ART + "flare_loop.ogg", "vol": -6.0},
		"fire_blast": {"f": ART + "corona.wav", "vol": -2.0},
		"ult_start_fire": {"f": ART + "first_contact.wav", "vol": -1.0},
		"ult_loop_fire": {"f": ART + "totality_loop.ogg", "vol": -8.0},
		"ult_fire_apex": {"f": ART + "hush.wav", "vol": -5.0},
		"ult_fire_dive": {"f": ART + "third_contact.wav", "vol": -4.0},
	}
	motion = {"f": ART + "sun_hum.ogg", "vol": -19.0, "from": 4.0, "full": 40.0, "slow": 0.85, "fast": 1.25, "ult": 0.75}
	intro_sound = "ult_start_fire"
	previews = [["JET", ART + "card_jet.png"], ["HOVER", ART + "card_hover.png"], ["CORONA BLAST", ART + "card_blast.png"],
		["SOLAR FLARE", ART + "card_burn.png"], ["PHOENIX ECLIPSE", ART + "card_ult.png"]]
	intro_time = 3.0


func effect(what: String, fx, p, args: Array) -> bool:
	var F = load(DIR + "fx.gd")
	match what:
		"fire:blast":              # [point, normal]: an eclipse goes off, and its corona runs out over the ground
			var up: Vector3 = args[1] if args[1].length() > 0.5 else Vector3.UP
			F.pop(fx, args[0] + up * 1.8, 3.9, 0.75, 6)
			F.ground(fx, args[0], up, 6.0, 0.7)
			fx._flash(args[0] + up * 1.8, 8.0, 0.14, colors["FLASH_BLAST"], 1.0)
			for i in 8:
				var a := TAU * (i + randf() * 0.6) / 8.0
				var d: Vector3 = (load("res://scripts/fx.gd").basis_from_up(up) * Vector3(cos(a), randf_range(0.35, 1.1), sin(a))).normalized()
				fx._dart(args[0] + up * 0.6 + d * 1.6, d, randf_range(4.0, 6.0), randf_range(0.6, 0.9), randf_range(0.8, 1.3))
			return true
		"fire:burn":               # [point, direction]: the flare leaves a burning ring behind
			F.hoop(fx, args[0] + args[1] * 1.5, args[1], 3.0, 0.55)
			return false
		"fire:ult_start":          # [feet, on the floor]
			F.behind(fx, p)
			return false
		"fire:ult_apex":
			var c: Vector3 = p.visual_position()
			var sun = F.pop(fx, c + Vector3.UP * 0.3, 6.5, 0.7, 0)
			sun.mat.set_shader_parameter("inside", 0.0)      # (they are choosing where to dive)
			return false
		"fire:ult_impact":         # [point, normal, radius]
			var n: Vector3 = args[1].normalized() if args[1].length() > 0.5 else Vector3.UP
			F.ground(fx, args[0], n, args[2] * 1.05, 1.1)
			var sun = F.pop(fx, args[0] + n * args[2] * 0.75, args[2] * 0.72, 1.5, 7)
			sun.life = 1.5
			return false
	return false

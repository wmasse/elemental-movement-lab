extends "res://scripts/skins/skin.gd"
## FIRE, legendary: "Shadow Play". Cut from hide, lit from behind, and off the strings since Tuesday.

const DIR := "res://scripts/skins/fire/shadow_play/"
const ART := "res://assets/skins/shadow_play/"

const SOOT := Color(0.14, 0.08, 0.11)
const OX := Color(0.66, 0.13, 0.08)
const OX_DK := Color(0.36, 0.06, 0.07)
const AMBER := Color(1.0, 0.62, 0.15)
const HOT := Color(1.0, 0.46, 0.09)
const LIGHT := Color(1.0, 0.94, 0.70)

var _keep := []               # the shaders, with the drawings already in them


func _init() -> void:
	note = "Cut from hide, lit from behind, and off the strings since Tuesday."
	swatch = [SOOT, OX, AMBER]
	tint = AMBER
	glb = ART + "shadow_play.glb"
	replaces = ["torso", "head", "arms", "legs", "back", "prop", "cloth"]
	rig = DIR + "rig.gd"
	shade_base = {"ao": 1.0, "cam_rim": 0.40, "cam_rim_color": Color(1.0, 0.60, 0.22)}
	shade = {
		"soot": {"gloss": 0.30, "gloss_size": 0.07, "gloss_color": Color(0.85, 0.50, 0.42), "glow": 0.05},
		"soot_lite": {"gloss": 0.25, "gloss_size": 0.07, "gloss_color": Color(0.9, 0.55, 0.4), "glow": 0.06},
		"amber": {"glow": 0.30, "gloss": 0.35, "gloss_size": 0.10, "gloss_color": Color(1.0, 0.92, 0.66)},
		"amber_lt": {"glow": 0.34, "gloss": 0.55, "gloss_size": 0.10, "gloss_color": Color(1.0, 0.97, 0.82)},
		"ox": {"glow": 0.20, "gloss": 0.30, "gloss_size": 0.08, "gloss_color": Color(1.0, 0.62, 0.45)},
		"ox_dk": {"glow": 0.10},
		"ivory": {"glow": 0.26, "gloss": 0.35, "gloss_size": 0.07},
		"rod": {"glow": 0.14, "gloss": 0.35, "gloss_size": 0.07},
		"lamp": {"glow": 1.0, "ao": 0.0},
		"hot": {"glow": 0.95, "ao": 0.0},
		"hollow": {"shade": 0.0},
	}
	figure = {"shade": 1.1, "sat": 1.0, "lift": 0.20, "rim": 0.45, "rim_color": Color(1.0, 0.62, 0.25)}

	colors = {
		"CORE_A": Color(1.0, 0.96, 0.74), "CORE_B": Color(1.0, 0.80, 0.34), "BODY_A": AMBER, "BODY_B": HOT,
		"PLASMA_A": OX, "PLASMA_B": OX_DK,
		"LOW_CORE_A": Color(0.95, 0.50, 0.16), "LOW_CORE_B": Color(0.80, 0.28, 0.08), "LOW_BODY_A": Color(0.62, 0.17, 0.07),
		"LOW_BODY_B": Color(0.44, 0.08, 0.06), "LOW_PLASMA_A": Color(0.34, 0.06, 0.06), "LOW_PLASMA_B": Color(0.20, 0.04, 0.05),
		"RING_A": OX, "RING_B": AMBER, "RING_C": OX_DK, "HOOP_A": HOT, "HOOP_B": LIGHT, "HOOP_C": AMBER,
		"FAN_A": LIGHT, "FAN_B": AMBER, "HALO": Color(0.95, 0.42, 0.12), "HALO_LOW": Color(0.7, 0.12, 0.06),
		"HALO_ULT": Color(0.95, 0.45, 0.13), "FLASH_IGNITE": LIGHT, "FLASH_BURN": LIGHT, "FLASH_BLAST": LIGHT,
		"FLASH_LAUNCH": LIGHT, "FLASH_APEX": LIGHT, "FLASH_IMPACT": LIGHT,
	}
	# (only for shaders that are not our own: a recoloured copy loses its #include and its drawings)
	palette_in = {
		"speedlines": {"col": LIGHT, "col2": HOT},
	}
	var drawings: Texture2D = load(ART + "cuts.png")
	for n in ["flame", "wing", "ring", "trail", "ripple", "scorch", "card"]:
		var sh: Shader = load(DIR + n + ".gdshader")
		sh.set_default_texture_parameter("cuts", drawings)
		_keep.append(sh)
		if n != "card":
			shaders[n] = DIR + n + ".gdshader"

	sounds = {
		"fire_jet_start": {"f": ART + "jet_start.wav", "vol": -6.0},
		"fire_jet_loop": {"f": ART + "jet_loop.ogg", "vol": -7.0},
		"fire_hover_loop": {"f": ART + "hover_loop.ogg", "vol": -8.0},
		"fire_burn_start": {"f": ART + "drum_roll.wav", "vol": -4.0},
		"fire_burn_loop": {"f": ART + "burn_loop.ogg", "vol": -6.0},
		"fire_blast": {"f": ART + "sun_slam.wav", "vol": -2.0},
		"ult_start_fire": {"f": ART + "curtain_up.wav", "vol": -1.0},
		"ult_loop_fire": {"f": ART + "full_house.ogg", "vol": -8.0},
		"ult_fire_apex": {"f": ART + "held_breath.wav", "vol": -6.0},
		"ult_fire_dive": {"f": ART + "swoop.wav", "vol": -4.0},
	}
	motion = {"f": ART + "clatter.ogg", "vol": -19.0, "from": 4.0, "full": 40.0, "slow": 0.85, "fast": 1.25, "ult": 0.9}
	intro_sound = "ult_start_fire"
	previews = [["JET", ART + "card_jet.png"], ["HOVER", ART + "card_hover.png"], ["SUN SLAM", ART + "card_blast.png"],
		["AFTERBURNER", ART + "card_burn.png"], ["THE FIREBIRD", ART + "card_ult.png"]]
	intro_time = 3.2


func effect(what: String, fx, p, args: Array) -> bool:
	var F = load(DIR + "fx.gd")
	match what:
		"fire:ignite":             # [pos, dir]
			fx._flash(args[0], 2.2, 0.14, colors["FLASH_IGNITE"], 1.0)
			F.rays(fx, args[0] - args[1] * 0.4, 1.5, 0.30, args[1])
			return true
		"fire:burn":               # [pos, dir]: they burst out through the rays of the sun
			fx._flash(args[0] - args[1] * 0.6, 4.5, 0.18, colors["FLASH_BURN"], 1.0)
			F.rays(fx, args[0] + args[1] * 1.0, 3.6, 0.60, args[1])
			fx._ring(args[0] - args[1] * 1.4, args[1], 0.4, 2.6, 0.5, colors["RING_A"], colors["RING_B"], 0.0, 0.02)
			return true
		"fire:blast":              # [point, normal]
			var up: Vector3 = args[1] if args[1].length() > 0.5 else Vector3.UP
			fx._flash(args[0] + up * 1.4, 7.0, 0.13, colors["FLASH_BLAST"], 1.0)
			F.sun(fx, args[0] + up * 2.0, 3.1, 0.85)
			F.light(fx, args[0], up, 6.0, 0.80)
			var bs: Basis = load("res://scripts/fx.gd").basis_from_up(up)
			for i in 7:
				var a := TAU * (i + randf() * 0.5) / 7.0
				var d: Vector3 = (bs * Vector3(cos(a), randf_range(0.30, 0.9), sin(a))).normalized()
				fx._dart(args[0] + up * 0.5 + d * 1.6, d, randf_range(3.8, 5.6), randf_range(0.6, 0.9), randf_range(0.8, 1.25))
			return true
		"fire:ult_start":          # [feet, on the floor]: the bird goes up on its rods
			F.bird(fx, p)
			fx._flash(args[0] + Vector3.UP * 0.6, 8.0, 0.18, colors["FLASH_LAUNCH"], 1.0)
			var hit: Dictionary = p.ray(args[0] + Vector3.UP * 0.5, args[0] + Vector3.DOWN * 5.0)
			if args[1] or not hit.is_empty():
				var at: Vector3 = hit.position if not hit.is_empty() else args[0]
				var n: Vector3 = hit.normal if not hit.is_empty() else Vector3.UP
				F.light(fx, at, n, 8.0, 0.95)
				fx._need(1.0)
				var bs: Basis = load("res://scripts/fx.gd").basis_from_up(n)
				for i in 8:
					var d: Vector3 = (bs * Vector3(cos(TAU * i / 8.0), 0.0, sin(TAU * i / 8.0))).normalized()
					fx._tongue(at + n * 0.1 + d * 2.4, (n + d * 0.35).normalized(), 2.6, 0.34, 0.1, 0.65)
			return true
		"fire:ult_apex":
			var c: Vector3 = p.visual_position()
			var cam: Camera3D = fx.get_viewport().get_camera_3d()
			var away := Vector3.ZERO if cam == null else (c - cam.global_position).normalized() * 2.5
			fx._flash(c + away, 14.0, 0.28, colors["FLASH_APEX"], 1.0)
			F.rays(fx, c + away + Vector3.UP * 0.3, 6.5, 0.95)
			fx._need(1.0)
			return true
		"fire:ult_dive":           # [dir]
			var c: Vector3 = p.visual_position()
			F.rays(fx, c + args[0] * 1.0, 5.5, 0.60, args[0])
			fx._ring(c - args[0] * 1.5, args[0], 0.8, 5.0, 0.6, colors["RING_A"], colors["RING_B"], 0.0, 0.02)
			fx._need(0.8)
			return true
		"fire:ult_impact":         # [point, normal, radius]: the sun of the whole theatre comes down
			var n: Vector3 = args[1].normalized() if args[1].length() > 0.5 else Vector3.UP
			var r: float = args[2]
			fx._flash(args[0] + n, r * 1.7, 0.2, colors["FLASH_IMPACT"], 1.0)
			F.sun(fx, args[0] + n * r * 0.46, r * 0.66, 1.6, 9.0)
			F.light(fx, args[0] + n * 0.1, n, r, 1.25)
			var bs: Basis = load("res://scripts/fx.gd").basis_from_up(n)
			for i in 11:
				var a := TAU * (i + randf() * 0.4) / 11.0
				var d: Vector3 = (bs * Vector3(cos(a), 0.0, sin(a))).normalized()
				fx._tongue(args[0] + n * 0.1 + d * r * randf_range(0.55, 0.72), (n + d * 0.5).normalized(), randf_range(3.4, 5.2), 0.5, 0.1,
						randf_range(0.8, 1.15), 0.0, 0.04 * (i % 3))
			fx._scorch(args[0], n, r * 0.85, randf() * 6.0)
			fx._need(1.7)
			return true
	return false

extends "res://scripts/skins/skin.gd"
## EARTH, legendary: "Stonebake". The oven has not gone out in thirty years.

const DIR := "res://scripts/skins/earth/stonebake/"
const ART := "res://assets/skins/stonebake/"
const Bakery = preload("res://scripts/skins/earth/stonebake/bakery.gd")

const CRUST := Color(0.81, 0.49, 0.18)
const FLOUR := Color(0.98, 0.96, 0.89)
const BLUE := Color(0.29, 0.56, 0.82)


func _init() -> void:
	note = "The oven has not gone out in thirty years."
	swatch = [CRUST, FLOUR, BLUE]
	tint = Color(0.95, 0.62, 0.24)
	glb = ART + "stonebake.glb"
	replaces = ["torso", "head", "arms", "legs", "back", "prop", "cloth"]
	rig = DIR + "rig.gd"
	shade_base = {"ao": 1.0, "cam_rim": 0.20, "cam_rim_color": Color(1.0, 0.90, 0.72)}
	shade = {
		"stone": {"glow": 0.05, "gloss": 0.10, "gloss_size": 0.05, "gloss_color": Color(1.0, 0.95, 0.85)},
		"stone_dk": {"glow": 0.03},
		"crust": {"glow": 0.06, "gloss": 0.55, "gloss_size": 0.10, "gloss_color": Color(1.0, 0.86, 0.56), "rim": 0.25},
		"crust_dk": {"glow": 0.04, "gloss": 0.30, "gloss_size": 0.07, "gloss_color": Color(1.0, 0.76, 0.48)},
		"crumb": {"glow": 0.10},
		"flour": {"glow": 0.06, "rim": 0.10},
		"blue": {"glow": 0.06, "rim": 0.15},
		"blue_dk": {"glow": 0.06},
		"mitt": {"glow": 0.06, "gloss": 0.15, "gloss_size": 0.06, "gloss_color": Color(1.0, 0.80, 0.65)},
		"iron": {"gloss": 0.5, "gloss_size": 0.07, "gloss_color": Color(0.82, 0.80, 0.92)},
		"wood": {"gloss": 0.15, "gloss_size": 0.05},
		"ember": {"glow": 1.0, "ao": 0.0},
	}
	figure = {"shade": 1.2, "sat": 1.10, "val": 1.0, "lift": 0.05}

	# what flies about: crusts and rolls, a few of them still bits of baking stone; the dust is flour
	values = {
		"CHIP": [Color(0.84, 0.52, 0.22), Color(0.72, 0.38, 0.16), Color(0.93, 0.68, 0.34), Color(0.84, 0.52, 0.22), Color(0.72, 0.33, 0.20)],
		"DUST": [Color(1.0, 0.97, 0.90), Color(0.98, 0.93, 0.84), Color(0.96, 0.89, 0.77)],
	}
	for n in ["earth_rock", "earth_bits", "earth_shock", "earth_dive", "wave"]:
		shaders[n] = DIR + n + ".gdshader"

	sounds = {
		"earth_build": {"f": ART + "prove_%d.wav", "n": 2, "vol": -5.0},
		"earth_slam_start": {"f": ART + "peel_swing.wav", "vol": -7.0},
		"earth_slam_loop": {"f": ART + "drop.ogg", "vol": -9.0},
		"earth_slam_land": {"f": ART + "oven_door.wav", "vol": -1.0},
		"earth_chip": {"f": ART + "tap_%d.wav", "n": 2, "vol": -8.0},
		"earth_crumble": {"f": ART + "crumbs_%d.wav", "n": 2, "vol": -8.0},
		"ult_start_earth": {"f": ART + "service_bell.wav", "vol": -1.0},
		"ult_loop_earth": {"f": ART + "rolling.ogg", "vol": -4.0},
		"ult_end": {"f": ART + "out_of_the_oven.wav", "vol": -8.0},
	}
	# the fire in the oven, and what hangs on him, quicker the faster he goes
	motion = {"f": ART + "hearth.ogg", "vol": -21.0, "from": 2.5, "full": 30.0, "slow": 0.9, "fast": 1.3, "ult": 1.2}
	intro_sound = "ult_start_earth"
	previews = [["STACKED LOAVES", ART + "card_pillar.png"], ["PLANK LOAF", ART + "card_ramp.png"], ["FLOUR RING", ART + "card_slam.png"],
		["STONE TIDE", ART + "card_ult.png"]]
	intro_time = 3.6


func mesh(what: String, size: Vector3, variant: int) -> Mesh:
	if what != "earth_pillar":
		return null
	# the ultimate's pieces are wider than a pillar: they are lengths of one long loaf
	return Bakery.batch(size, variant) if size.x > 3.6 else Bakery.pillar(size, variant)


func ramp_mesh(size: Vector3, up: Vector3, base: float, variant: int) -> ArrayMesh:
	return Bakery.ramp(size, up, base, variant)


func effect(what: String, fx, _p, args: Array) -> bool:
	if what == "earth:slam":              # [point, normal, radius]
		load(DIR + "fx.gd").slam(fx, args[0], args[1], args[2])
		return true
	return false


func made(what: String, node: Node3D) -> void:
	match what:
		"earth:ult":
			node._mi.mesh = _tide()
			load(DIR + "fx.gd").rolling_pin(node)
		"earth:pillar":
			# pillars are given a quarter turn for variety at the end of the frame; the long loaf has to stay in line
			if node.get_parent().get("size") != null and node.get_parent().size.x > 3.6:
				(func(id):
					var n = instance_from_id(id)
					if n != null:
						for c in n.get_children():
							if c is MeshInstance3D:
								c.rotation.y = 0.0).call_deferred(node.get_instance_id())


static var _dough: ArrayMesh


static func _tide() -> ArrayMesh:
	if _dough == null:
		_dough = Bakery.tide()
	return _dough

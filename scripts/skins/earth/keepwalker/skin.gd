extends "res://scripts/skins/skin.gd"
## EARTH, legendary: "Keepwalker". The last castle standing got tired of waiting and walked.

const DIR := "res://scripts/skins/earth/keepwalker/"
const ART := "res://assets/skins/keepwalker/"
const Mason = preload("res://scripts/skins/earth/keepwalker/mason.gd")

const GRANITE := Color(0.92, 0.86, 0.76)
const BLUE := Color(0.19, 0.40, 0.84)
const GOLD := Color(0.95, 0.73, 0.24)


func _init() -> void:
	note = "The last castle standing got tired of waiting and walked."
	swatch = [GRANITE, BLUE, GOLD]
	tint = GOLD
	glb = ART + "keepwalker.glb"
	replaces = ["torso", "head", "arms", "legs", "back", "prop", "cloth"]
	rig = DIR + "rig.gd"
	shade_base = {"ao": 1.0, "cam_rim": 0.24, "cam_rim_color": Color(1.0, 0.90, 0.70)}
	shade = {
		"granite": {"glow": 0.05, "gloss": 0.12, "gloss_size": 0.05, "gloss_color": Color(1.0, 0.98, 0.92)},
		"granite_dk": {"glow": 0.03},
		"blue": {"glow": 0.08, "rim": 0.25},
		"blue_dk": {"glow": 0.06},
		"gold": {"gloss": 0.8, "gloss_size": 0.1, "gloss_color": Color(1.0, 0.97, 0.78), "rim": 0.3, "glow": 0.08},
		"gold_dk": {"gloss": 0.5, "gloss_size": 0.09, "gloss_color": Color(1.0, 0.86, 0.55)},
		"iron": {"gloss": 0.5, "gloss_size": 0.07, "gloss_color": Color(0.80, 0.82, 1.0)},
		"wood": {"gloss": 0.15, "gloss_size": 0.05},
		"lamp": {"glow": 1.0, "ao": 0.0},
		"hollow": {"shade": 0.0},
	}
	figure = {"shade": 1.25, "sat": 1.12, "val": 1.0, "lift": 0.06}

	# what flies about: cut stones in granite, a few of them still canyon rock; dust the colour of lime mortar
	values = {
		"CHIP": [Color(0.94, 0.87, 0.76), Color(0.72, 0.58, 0.53), Color(0.91, 0.76, 0.55), Color(0.80, 0.45, 0.30), Color(0.94, 0.87, 0.76)],
		"DUST": [Color(0.97, 0.90, 0.78), Color(0.93, 0.80, 0.66), Color(0.92, 0.82, 0.74)],
	}
	for n in ["earth_rock", "earth_bits", "earth_shock", "earth_dive", "wave"]:
		shaders[n] = DIR + n + ".gdshader"

	sounds = {
		"earth_build": {"f": ART + "raise_%d.wav", "n": 2, "vol": -5.0},
		"earth_slam_start": {"f": ART + "chain_run.wav", "vol": -7.0},
		"earth_slam_loop": {"f": ART + "gate_fall.ogg", "vol": -9.0},
		"earth_slam_land": {"f": ART + "portcullis.wav", "vol": -1.0},
		"earth_chip": {"f": ART + "knock_%d.wav", "n": 2, "vol": -8.0},
		"earth_crumble": {"f": ART + "breach_%d.wav", "n": 2, "vol": -8.0},
		"ult_start_earth": {"f": ART + "horn.wav", "vol": -2.0},
		"ult_loop_earth": {"f": ART + "march.ogg", "vol": -7.0},
		"ult_end": {"f": ART + "gates_shut.wav", "vol": -6.0},
	}
	# armour, keys and chains, quicker the faster he goes
	motion = {"f": ART + "harness.ogg", "vol": -21.0, "from": 2.5, "full": 30.0, "slow": 0.85, "fast": 1.35, "ult": 1.2}
	intro_sound = "ult_start_earth"
	previews = [["TOWER", ART + "card_pillar.png"], ["DRAWBRIDGE", ART + "card_ramp.png"], ["PORTCULLIS", ART + "card_slam.png"],
		["STONE TIDE", ART + "card_ult.png"]]
	intro_time = 3.4


func mesh(what: String, size: Vector3, variant: int) -> Mesh:
	if what != "earth_pillar":
		return null
	# the ultimate's pieces are wider than a pillar: they are lengths of one wall
	return Mason.wall(size, variant) if size.x > 3.6 else Mason.pillar(size, variant)


func ramp_mesh(size: Vector3, up: Vector3, base: float, variant: int) -> ArrayMesh:
	return Mason.ramp(size, up, base, variant)


func effect(what: String, fx, _p, args: Array) -> bool:
	if what == "earth:slam":              # [point, normal, radius]: the paving and the stones are the kit's own, in this skin's drawing
		load(DIR + "fx.gd").portcullis(fx, args[0], args[1])
	return false


func made(what: String, node: Node3D) -> void:
	match what:
		"earth:ult":
			node._mi.mesh = _walk(node._period, node.rear, node.half_width)
			load(DIR + "fx.gd").gatehouse(node)
		"earth:pillar":
			# pillars are given a quarter turn for variety at the end of the frame; a wall has to stay in line
			if node.get_parent().get("size") != null and node.get_parent().size.x > 3.6:
				(func(id): 
					var n = instance_from_id(id)
					if n != null:
						for c in n.get_children():
							if c is MeshInstance3D:
								c.rotation.y = 0.0).call_deferred(node.get_instance_id())


static var _walks := {}


static func _walk(period: float, rear: float, half_width: float) -> ArrayMesh:
	var k := "%.2f_%.2f_%.2f" % [period, rear, half_width]
	if not _walks.has(k):
		_walks[k] = Mason.wave(period, rear, half_width)
	return _walks[k]

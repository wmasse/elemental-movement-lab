extends "res://scripts/world/shared/map_kit.gd"
## The map "Cloudrest Monastery": a mountaintop above a sea of cloud. Everything is about
## height: three terraces stepping up to a pagoda, a gorge to dive into, giant flat-topped
## trees to hop across, and a long drop off every edge (falling into the cloud respawns you).
##
## Layout (x = east, z = south; the player spawns at the origin facing north, -Z):
##   the Court        (0, 0)           paved circle, radius 31, y 0, five stone lanterns
##   terraces         north of z -45   tops y 11 / 24 / 38, each a 13 m wall, joined by stairs
##                                     at (0,-34) (-28,-62) (-10,-90)
##   the Pagoda       (0, -132)        five roofs on the top terrace, finial at y ~107;
##                                     open ground storey you can run through
##   the Gorge        x ~ -80, z -38 .. 104   20 m wide between the Shoulder (top y 26) and
##                                     the West Wall (top y 32); floor falls 17 m to the
##                                     south; two rope bridges and a chockstone across the top
##   the Grove        x 55 .. 135, z -45 .. 85   eight giant trees, 36-56 m, with flat
##                                     crowns and lower pads to stand on; a fallen trunk ramp
##   south slope      z 40 .. 140      falls 22 m to a promontory: gate frame, chortens, pines
##   edges            about 150 m out the ground breaks away into cloud (y -36)
## Public: spawn_point(), course_points(), course_is_loop(), course_medals(), height_at(x, z).

const SUN_DIR := Vector3(0.5, 0.7, 0.5)
const HORIZON := Color(0.88, 0.91, 0.93)
const ZENITH := Color(0.36, 0.48, 0.70)
const CLOUD_Y := -36.0
const PAGODA := Vector2(0, -132)
const T_TOPS := [11.0, 24.0, 38.0]
const STORY := 6.4

const P_WALL := [[0.0, 1.03], [0.1, 1.0], [1.0, 0.93]]
const P_CRAG := [[0.0, 1.3], [0.2, 1.0], [0.55, 0.8], [0.8, 0.5], [1.0, 0.22]]
const P_PEAK := [[0.0, 1.35], [0.25, 0.86], [0.55, 0.52], [0.8, 0.26], [1.0, 0.05]]
const P_CANOPY := [[0.0, 0.1], [0.3, 0.55], [0.65, 0.9], [0.88, 1.0], [1.0, 0.93]]
const P_DZONG := [[0.0, 1.0], [1.0, 0.88]]
const P_PIER := [[0.0, 1.1], [0.12, 1.0], [1.0, 1.0]]
const P_CHOCK := [[0.0, 0.7], [0.4, 1.0], [1.0, 0.85]]

var _trees: Array = []      # [Vector2 centre, height, crown radius]
var _pines: Array = []
var _tufts: Array = []
var _boulders: Array = []
var _gorge: Array = []      # centre line of the gorge, north to south (Vector2)


func spawn_point() -> Vector3:
	return Vector3(0, 2, 0)


func course_points() -> Array:
	return [
		_gate(6, -12),                      # 0  start: across the Court
		Vector3(0, 14.9, -47),              # 1  top of the first stair
		Vector3(-28, 27.9, -77),            # 2  top of the second
		Vector3(-10, 41.9, -105),           # 3  top of the third, in front of the Pagoda
		Vector3(-62, 26.5, -86),            # 4  off the top terrace, out over the west
		_gate(-80, -36),                    # 5  down into the mouth of the Gorge
		_gate(-80, 30),                     # 6  under the rope bridges
		_gate(-80, 92),                     # 7  out of the south end
		_gate(-22, 124),                    # 8  through the gate frame on the promontory
		_gate(40, 112),                     # 9  along the cliff edge
		Vector3(90, _hc(90, 66) + 3.9, 66), # 10 into the Grove
		Vector3(93.5, 14.4, 10),            # 11 up the fallen trunk to the first pad
		Vector3(72, 16.4, -30),             # 12 across to the second
		_gate(38, 2),                       # 13 back down into the Court
	]


## Gold, silver, bronze for each hero, from the best clean lap of their own bot (tools/course_bot_*.gd,
## six laps each: earth 77, ice 89, air 40, fire 71, water 52 s). Bronze is 1.35 times that, silver
## 1.05 times, gold 0.85: it asks for a better line than the bot finds.
func course_medals() -> Dictionary:
	return {
		"earth": [65.0, 81.0, 104.0],
		"ice": [76.0, 93.0, 120.0],
		"air": [34.0, 42.0, 54.0],
		"fire": [60.0, 75.0, 96.0],
		"water": [44.0, 55.0, 70.0],
	}


func _ready() -> void:
	var t0 := Time.get_ticks_msec()
	_rng.seed = 20270102
	_noise.seed = 23
	_noise.frequency = 0.011
	_noise.fractal_octaves = 2
	HAZE = Color(0.84, 0.87, 0.92)
	FAR_MIX = [0.0, 0.14, 0.24]
	PAL = {
		"rock_d": Color(0.44, 0.42, 0.46), "rock": Color(0.58, 0.55, 0.55),
		"grass_d": Color(0.42, 0.50, 0.38), "grass": Color(0.53, 0.60, 0.42),
		"pave": Color(0.78, 0.75, 0.70), "inlay": Color(0.58, 0.55, 0.56), "inlay_l": Color(0.88, 0.85, 0.78),
		# strata of the mountain: taupe, umber, pale lichen grey
		"r0": Color(0.62, 0.58, 0.56), "r1": Color(0.50, 0.46, 0.47), "r2": Color(0.70, 0.67, 0.63),
		"r3": Color(0.39, 0.37, 0.42), "r4": Color(0.56, 0.56, 0.52), "rcap": Color(0.50, 0.58, 0.41),
		# whitewashed walls: white, lacquer band, dark window band
		"w0": Color(0.90, 0.87, 0.80), "w1": Color(0.50, 0.25, 0.26), "w2": Color(0.26, 0.23, 0.28),
		"wcap": Color(0.80, 0.77, 0.72),
		# far peaks: blue-grey rock under snow
		"p0": Color(0.50, 0.54, 0.64), "p1": Color(0.42, 0.46, 0.58), "p2": Color(0.95, 0.96, 0.98),
		"pcap": Color(0.95, 0.96, 0.98),
		# foliage
		"l0": Color(0.24, 0.40, 0.34), "l1": Color(0.31, 0.47, 0.36), "lcap": Color(0.38, 0.54, 0.38),
		"pine": Color(0.20, 0.35, 0.33), "pine_l": Color(0.27, 0.43, 0.36),
		"bark": Color(0.46, 0.36, 0.34), "wood": Color(0.60, 0.48, 0.40),
		"roof": Color(0.25, 0.36, 0.41), "lacquer": Color(0.52, 0.25, 0.26), "gold": Color(0.84, 0.68, 0.34),
		"glow": Color(1.0, 0.88, 0.58), "stone": Color(0.70, 0.68, 0.66), "stone_d": Color(0.52, 0.50, 0.52),
		"rope": Color(0.36, 0.30, 0.30), "stream": Color(0.55, 0.74, 0.74),
		"flag0": Color(0.82, 0.70, 0.40), "flag1": Color(0.92, 0.90, 0.84), "flag2": Color(0.56, 0.30, 0.30),
		"flag3": Color(0.36, 0.52, 0.50), "flag4": Color(0.40, 0.46, 0.62),
		"cloud": Color(0.97, 0.96, 0.95),
	}
	MATS["glow"] = Style.wash(PAL["glow"], 1.0, 1.0)
	for i in 5:
		MATS["flag%d" % i] = Style.wash_ex(PAL["flag%d" % i], {"double_sided": true})
	_add_bands("r", [4.2, 1.1, 3.0, 5.4, 1.3, 2.4, 4.8, 0.9, 3.6], [0, 3, 2, 1, 3, 4, 0, 3, 2],
		[0.0, 0.3, 0.5, -0.4, 0.3], -80.0)
	_add_bands("w", [2.6, 0.9, 1.5, 1.4], [0, 2, 0, 1], [0.0, -0.14, 0.22], 0.0)
	_add_bands("l", [2.4, 2.0], [0, 1], [0.0, 0.4], -20.0)
	_add_bands("p", [16.0, 6.0, 22.0, 8.0], [0, 1, 0, 1], [0.0, 0.0, 0.0], -80.0, 150.0)
	var py: PackedFloat32Array = _bands["p"]["y"]
	var pc: PackedInt32Array = _bands["p"]["c"]
	py.append(150.0)
	pc.append(2)
	_bands["p"]["y"] = py
	_bands["p"]["c"] = pc

	_env({
		"sky": "res://scripts/world/cloudrest/sky.gdshader",
		"sun_dir": SUN_DIR,
		"sun_color": Color(1.0, 0.98, 0.93),
		"sun_energy": 1.0,
		"shadow_dist": 300.0,
		"ambient": Color(0.76, 0.80, 0.90),
		"haze_horizon": HORIZON,
		"haze_zenith": ZENITH,
		"haze": [0.0009, 90.0, 0.5],
		"shadow_tint": Color(0.60, 0.66, 0.86),
	})

	_gorge_line()
	_build_heightfield(200, 3.0, ["rock_d", "rock", "grass_d", "grass", "pave"],
		[-1e9, 0.2, 0.4, 0.6, 0.85, 1e9])
	_build_court()
	_build_terraces()
	_build_pagoda()
	_build_gorge()
	_build_grove()
	_build_south()
	_build_rim()
	_build_far()
	_build_clouds()
	_scatter_props()

	_commit("ground", false)
	_commit("decal", false)
	_commit("rock", true)
	_commit("veg", true)
	_commit("far", false)
	_body("Ground", _col_ground)
	_body("Rocks", _col_rock)
	print("Cloudrest built in ", Time.get_ticks_msec() - t0, " ms: ", _col_rock.size() / 3,
		" rock tris, ", _col_ground.size() / 3, " ground tris, ", _anchors.size(), " anchors")


# ------------------------------------------------------------------ terrain

## How far out you are, as a fraction of the mountaintop's edge (1 = the brink).
func _edge(x: float, z: float) -> float:
	var d := pow(pow(absf(x) / 152.0, 4.0) + pow(absf(z) / 152.0, 4.0), 0.25)
	return d + 0.05 * _noise.get_noise_2d(x * 1.3, z * 1.3)


func _h(x: float, z: float) -> float:
	var r := sqrt(x * x + z * z)
	var roll := sin(x * 0.033 + 1.1) * cos(z * 0.029 - 0.3) * 1.2 + sin((x + z) * 0.05) * 0.5
	var h := roll * smoothstep(36.0, 70.0, r)
	h -= 7.0 * smoothstep(48.0, 135.0, x)
	h -= 22.0 * smoothstep(38.0, 122.0, z)
	var e := smoothstep(1.0, 1.22, _edge(x, z))
	return lerpf(h, -82.0, e)


func _tone(x: float, z: float) -> float:
	var r := sqrt(x * x + z * z)
	if r < 31.0:
		return 0.95
	var e := _edge(x, z)
	var slope := Vector2(_h(x + 1.5, z) - _h(x - 1.5, z), _h(x, z + 1.5) - _h(x, z - 1.5)).length() / 3.0
	var n := _noise.get_noise_2d(x * 2.0 + 9.0, z * 2.0)
	if e > 0.99 or slope > 0.75:
		return 0.1 + 0.25 * float(n > 0.0)
	# the gorge floor is bare rock and scree
	if x > -96.0 and x < -64.0 and z > -40.0 and z < 106.0:
		return 0.3 + 0.2 * float(n > 0.1)
	return 0.62 + 0.5 * n


# ------------------------------------------------------------------ small parts

func _lantern(x: float, z: float, s := 1.0) -> void:
	var b := Vector3(x, height_at(x, z) - 0.3, z)
	_lathe("stone_d", b, [[0.0, 2.3 * s], [0.9 * s, 2.0 * s], [1.2 * s, 1.1 * s]], 6)
	_lathe("stone", b, [[1.2 * s, 0.85 * s], [5.0 * s, 0.75 * s]], 6)
	_lathe("stone_d", b, [[5.0 * s, 1.2 * s], [5.3 * s, 2.1 * s], [5.8 * s, 2.1 * s]], 6)
	_lathe("glow", b, [[5.8 * s, 1.3 * s], [7.5 * s, 1.3 * s]], 6, {"rot": PI / 6.0})
	_lathe("roof", b, [[7.5 * s, 3.0 * s], [7.9 * s, 2.8 * s], [9.0 * s, 0.7 * s], [10.0 * s, 0.0]], 6)
	_feet.append(Vector3(x, z, 2.6 * s))
	_anchors.append(Vector3(x, b.y + 10.0 * s, z))


func _pine(x: float, z: float, height: float) -> void:
	var b := Vector3(x, height_at(x, z) - 0.4, z)
	var rot := _rng.randf() * TAU
	_lathe("bark", b, [[0.0, height * 0.045], [height * 0.34, height * 0.03]], 6, {"rot": rot})
	var key := "pine" if _rng.randf() < 0.6 else "pine_l"
	var tiers := 3
	for i in tiers:
		var y0 := height * (0.26 + 0.24 * i)
		var y1 := height * (0.56 + 0.22 * i)
		var rad := height * (0.24 - 0.055 * i)
		_lathe(key, b, [[y0, rad], [y1, rad * 0.25 if i < tiers - 1 else 0.0]], 7, {"rot": rot + i * 0.4})
	_feet.append(Vector3(x, z, 2.2))
	_anchors.append(Vector3(x, b.y + height, z))
	_pines.append(Vector2(x, z))


## Stair lines across a ramp slab, so it reads as a flight of steps.
func _steps(a: Vector3, b: Vector3, width: float) -> void:
	var f := (b - a).normalized()
	var r := f.cross(Vector3.UP).normalized()
	var u := r.cross(f).normalized()
	var buf := _buf("decal", "inlay")
	var d := 1.2
	var total := a.distance_to(b)
	while d < total - 0.5:
		var c := a + f * d + u * 0.04
		_quad(buf, c - r * width * 0.5 - f * 0.11, c + r * width * 0.5 - f * 0.11, c + r * width * 0.5 + f * 0.11,
			c - r * width * 0.5 + f * 0.11, u, false)
		d += 1.5


func _stair(a: Vector3, b: Vector3, width: float) -> void:
	_slab("stone", a, b, width, 9.0, {"top": "pave"})
	_steps(a, b, width - 1.4)
	var f := (b - a).normalized()
	var r := f.cross(Vector3.UP).normalized()
	for sg in [-1.0, 1.0]:
		# low side walls ("stringers"), drawn but not in the way
		_slab("stone_d", a + r * sg * (width * 0.5 - 0.35) + Vector3.UP * 0.5, b + r * sg * (width * 0.5 - 0.35) + Vector3.UP * 0.5,
			0.7, 0.5, {"collide": false})


func _dzong(c: Vector2, hx: float, hz: float, stories: int, rot := 0.0) -> void:
	var y0 := height_at(c.x, c.y) - 0.2
	_rock(_rect(c, hx, hz, rot), y0, y0 + 0.2 + STORY * stories, P_DZONG, 6.0,
		{"pal": "w", "rel": true, "ledge": 1.0, "cap": "wcap", "plat": true})
	_feet.append(Vector3(c.x, c.y, maxf(hx, hz) * 1.2))
	_anchors.append(Vector3(c.x, y0 + STORY * stories, c.y))


func _flag_line(a: Vector3, b: Vector3) -> void:
	var path: Array = []
	var radii: Array = []
	var n := 10
	var sag := a.distance_to(b) * 0.06
	for i in n + 1:
		var u := float(i) / n
		path.append(a.lerp(b, u) - Vector3.UP * sag * sin(u * PI))
		radii.append(0.05)
	_tube(path, radii, 3, Vector3.UP, {"key": "rope", "collide": false, "group": "veg", "rough": 0.0})
	var along := (b - a)
	along.y = 0.0
	along = along.normalized()
	var count := int(a.distance_to(b) / 1.1)
	for i in count:
		var u := (i + 0.5) / count
		var p := a.lerp(b, u) - Vector3.UP * sag * sin(u * PI)
		var buf := _buf("veg", "flag%d" % (i % 5))
		_emit(buf, p - along * 0.4, p + along * 0.4, p - Vector3.UP * 0.95 + along * _rng.randf_range(-0.2, 0.2),
			Vector3(-along.z, 0, along.x), false)


# ------------------------------------------------------------------ the Court

func _build_court() -> void:
	_flat_ring("inlay", 29.6, 30.6, 0.05)
	_flat_ring("inlay_l", 30.6, 31.2, 0.05)
	_flat_ring("inlay", 14.0, 14.4, 0.05)
	_flat_ring("inlay", 0.0, 1.2, 0.06, 24)
	# an eight-spoked wheel inlaid in the paving
	var buf := _buf("decal", "inlay_l")
	for i in 8:
		var a := TAU * i / 8.0 + PI / 8.0
		var d := Vector3(cos(a), 0, sin(a))
		var s := Vector3(-d.z, 0, d.x)
		_quad(buf, d * 2.0 - s * 0.45 + Vector3.UP * 0.05, d * 2.0 + s * 0.45 + Vector3.UP * 0.05,
			d * 14.0 + s * 0.9 + Vector3.UP * 0.05, d * 14.0 - s * 0.9 + Vector3.UP * 0.05, Vector3.UP, false)
	var tops: Array = []
	for i in 5:
		var a := -PI * 0.5 + TAU * (i + 0.5) / 5.0
		_lantern(cos(a) * 33.5, sin(a) * 33.5)
		tops.append(Vector3(cos(a) * 33.5, 9.6, sin(a) * 33.5))
	for i in 5:
		if i != 4:      # not across the stair to the terraces
			_flag_line(tops[i], tops[(i + 1) % 5])


# ------------------------------------------------------------------ the terraces

func _build_terraces() -> void:
	var polys := [
		PackedVector2Array([Vector2(-66, -46), Vector2(-30, -44), Vector2(30, -44), Vector2(66, -46),
			Vector2(76, -80), Vector2(80, -165), Vector2(-80, -165), Vector2(-76, -80)]),
		PackedVector2Array([Vector2(-50, -74), Vector2(50, -74), Vector2(56, -100), Vector2(60, -165),
			Vector2(-60, -165), Vector2(-56, -100)]),
		PackedVector2Array([Vector2(-32, -102), Vector2(32, -102), Vector2(36, -125), Vector2(38, -165),
			Vector2(-38, -165), Vector2(-36, -125)]),
	]
	for i in 3:
		_rock(polys[i], -30.0, T_TOPS[i], P_WALL, 10.0,
			{"ledge": 0.5, "cap": "pave" if i == 2 else "rcap", "plat": true, "wob": 0.0})
	for f in [Vector3(-40, -100, 40), Vector3(40, -100, 40), Vector3(0, -130, 40), Vector3(0, -70, 30)]:
		_feet.append(f)
	_stair(Vector3(0, -0.4, -21.0), Vector3(0, T_TOPS[0], -45.6), 9.0)
	_stair(Vector3(-28, T_TOPS[0], -50.0), Vector3(-28, T_TOPS[1], -75.6), 8.0)
	_stair(Vector3(-10, T_TOPS[1], -78.5), Vector3(-10, T_TOPS[2], -103.6), 8.0)
	# lanterns at the head of every stair and on the terrace corners
	for p in [Vector2(-9, -50), Vector2(9, -50), Vector2(-37, -79), Vector2(-19, -79), Vector2(-19, -107),
			Vector2(-1, -107), Vector2(58, -52), Vector2(-58, -52), Vector2(44, -80), Vector2(26, -108)]:
		_lantern(p.x, p.y, 0.8)
	# monastery buildings: whitewash, a dark window band and a lacquer band under each roof line
	_dzong(Vector2(44, -62), 13.0, 7.5, 1, 0.04)
	_dzong(Vector2(50, -63), 6.0, 6.0, 2, 0.04)
	_dzong(Vector2(-52, -64), 8.0, 7.0, 1, -0.06)
	_dzong(Vector2(36, -92), 9.0, 7.0, 2, 0.0)
	_dzong(Vector2(26, -90), 5.0, 5.0, 1, 0.0)
	for p in [Vector2(20, -58), Vector2(66, -72), Vector2(-40, -54), Vector2(46, -104), Vector2(-44, -110),
			Vector2(-50, -132), Vector2(50, -138), Vector2(70, -110), Vector2(-70, -124), Vector2(28, -70)]:
		_pine(p.x, p.y, _rng.randf_range(15.0, 23.0))
	# the mountain's own face behind the monastery, so nothing is ever behind the Pagoda but rock and sky
	_rock(_blob(Vector2(0, -215), 150.0, 52.0, 0.0, 12, 0.1), -60.0, 72.0, P_CRAG, 60.0, {"ledge": 1.0, "cap": "r2"})
	_rock(_blob(Vector2(-105, -200), 60.0, 40.0, 0.3, 9, 0.12), -60.0, 50.0, P_CRAG, 40.0, {"ledge": 1.0, "cap": "r2"})
	_rock(_blob(Vector2(112, -196), 56.0, 38.0, -0.3, 9, 0.12), -60.0, 44.0, P_CRAG, 36.0, {"ledge": 1.0, "cap": "r2"})


# ------------------------------------------------------------------ the Pagoda

func _build_pagoda() -> void:
	var c := PAGODA
	var y: float = T_TOPS[2]
	for sx in [-9.0, 9.0]:
		for sz in [-9.0, 9.0]:
			_rock(_rect(c + Vector2(sx, sz), 2.6, 2.6), y, y + 10.0, P_PIER, 2.6,
				{"pal": "w", "rel": true, "ledge": 1.0, "cap": "wcap"})
	_feet.append(Vector3(c.x, c.y, 16.0))
	y += 10.0
	_box("lacquer", Vector3(c.x, y + 0.6, c.y), Vector3(25.0, 1.2, 25.0), {"top": "wood"})
	y += 1.2
	var bw := 9.0
	for i in 5:
		var nw := bw - 1.5
		# the roof below this storey: wide flat eaves you can land on
		var q := sqrt(2.0)
		_lathe("roof", Vector3(c.x, y, c.y), [[0.0, (bw + 5.0) * q], [0.45, (bw + 4.8) * q], [1.7, (bw + 1.4) * q],
			[2.6, (bw + 0.2) * q]], 4, {"rot": PI * 0.25})
		# gold tips on the eave corners
		for k in 4:
			var a := PI * 0.25 + TAU * k / 4.0
			_lathe("gold", Vector3(c.x + cos(a) * (bw + 5.0) * q, y + 0.2, c.y + sin(a) * (bw + 5.0) * q),
				[[0.0, 0.5], [1.6, 0.0]], 4, {"collide": false})
		y += 2.6
		_rock(_rect(c, bw, bw), y, y + STORY, P_DZONG, 2.0, {"pal": "w", "rel": true, "ledge": 1.0, "cap": "wcap"})
		y += STORY
		bw = nw
	var q2 := sqrt(2.0)
	_lathe("roof", Vector3(c.x, y, c.y), [[0.0, (bw + 5.5) * q2], [0.45, (bw + 5.3) * q2], [2.4, (bw + 0.6) * q2],
		[5.4, 1.2]], 4, {"rot": PI * 0.25})
	_lathe("gold", Vector3(c.x, y + 5.2, c.y), [[0.0, 1.5], [1.4, 0.5], [3.4, 0.9], [4.4, 0.35], [8.5, 0.0]], 6)
	_anchors.append(Vector3(c.x, y + 5.0, c.y))
	for p in [Vector2(-22, -116), Vector2(22, -116)]:
		_lantern(p.x, p.y, 1.0)


# ------------------------------------------------------------------ the Gorge

func _gorge_line() -> void:
	var z := -40.0
	while z <= 112.0:
		_gorge.append(Vector2(-80.0 + 5.5 * sin((z - 20.0) / 34.0), z))
		z += 6.5


func _build_gorge() -> void:
	var gap := 10.0
	var east := PackedVector2Array()
	var west := PackedVector2Array()
	var ne := 0
	for p: Vector2 in _gorge:
		# rough, not ruled: every station of the wall steps in or out a little
		if p.y <= 98.0:
			east.append(p + Vector2(gap + _rng.randf_range(-0.3, 1.5), _rng.randf_range(-1.0, 1.0)))
			ne += 1
		west.append(p - Vector2(gap + _rng.randf_range(-0.3, 1.5), _rng.randf_range(-1.0, 1.0)))
	for i in range(ne - 1, -1, -1):
		var p: Vector2 = _gorge[i]
		var endk := 1.0 - 0.45 * float(i == 0 or i == ne - 1)
		east.append(Vector2(lerpf(p.x + gap, -44.0 + _rng.randf_range(-2.0, 2.0), endk), p.y))
	for i in range(_gorge.size() - 1, -1, -1):
		var p: Vector2 = _gorge[i]
		var endk := 1.0 - 0.45 * float(i == 0 or i == _gorge.size() - 1)
		west.append(Vector2(lerpf(p.x - gap, -143.0 + _rng.randf_range(-3.0, 3.0), endk), p.y))
	_rock(east, -40.0, 26.0, P_WALL, 10.0, {"ledge": 1.1, "plat": true})
	_rock(west, -40.0, 32.0, P_WALL, 10.0, {"ledge": 1.1, "plat": true})
	for f in [Vector3(-55, -20, 14), Vector3(-55, 20, 14), Vector3(-55, 60, 14), Vector3(-118, -20, 26),
			Vector3(-118, 30, 26), Vector3(-118, 80, 26)]:
		_feet.append(f)
	# a stream down the middle of the floor
	var buf := _buf("decal", "stream")
	for i in _gorge.size() - 1:
		var a: Vector2 = _gorge[i]
		var b: Vector2 = _gorge[i + 1]
		var wa := 1.3 + 0.5 * sin(i * 1.7)
		var wb := 1.3 + 0.5 * sin((i + 1) * 1.7)
		_quad(buf, Vector3(a.x - wa, _h(a.x, a.y) + 0.06, a.y), Vector3(a.x + wa, _h(a.x, a.y) + 0.06, a.y),
			Vector3(b.x + wb, _h(b.x, b.y) + 0.06, b.y), Vector3(b.x - wb, _h(b.x, b.y) + 0.06, b.y), Vector3.UP, false)
	# rope bridges and a chockstone across the top: things to swing under
	for z: float in [14.0, 66.0]:
		var gx := -80.0 + 5.5 * sin((z - 20.0) / 34.0)
		_bridge(Vector3(gx + gap + 1.5, 26.0, z), Vector3(gx - gap - 1.5, 32.0, z + 3.0), 2.8)
	var cz := -12.0
	var cx := -80.0 + 5.5 * sin((cz - 20.0) / 34.0)
	_rock(_blob(Vector2(cx, cz), 12.5, 3.4, 0.08, 7, 0.1), 21.0, 27.0, P_CHOCK, 2.0, {"ledge": 0.3, "cap": "r2"})
	# shelves jutting from the walls at different heights: steps for a climber, lips to launch from
	var side := 1.0
	for sh in [[-28.0, 9.0], [2.0, 15.0], [34.0, 8.0], [50.0, 17.0], [84.0, 7.0], [96.0, 14.0]]:
		var sz: float = sh[0]
		var sx := -80.0 + 5.5 * sin((sz - 20.0) / 34.0) + side * (gap + 0.5)
		var gy := _h(sx, sz)
		if side > 0.0 and sz > 94.0:
			side = -side
			continue
		_rock(_blob(Vector2(sx, sz), 4.6, 6.5, 0.0, 7, 0.1), gy + sh[1] - 2.6, gy + sh[1], P_CHOCK, 1.6,
			{"ledge": 0.3, "cap": "r2"})
		side = -side
	# a hermitage and pines on the West Wall, pines on the Shoulder
	_dzong(Vector2(-122, 44), 7.0, 6.0, 1, 0.2)
	for p in [Vector2(-112, 4), Vector2(-128, 84), Vector2(-104, 58), Vector2(-56, 30), Vector2(-54, 78),
			Vector2(-58, -22), Vector2(-124, -24)]:
		_pine(p.x, p.y, _rng.randf_range(14.0, 20.0))


## A sagging plank bridge with rope rails from a to b.
func _bridge(a: Vector3, b: Vector3, width: float) -> void:
	var n := 9
	var sag := 1.6
	var pts: Array = []
	for i in n + 1:
		var u := float(i) / n
		pts.append(a.lerp(b, u) - Vector3.UP * sag * sin(u * PI))
	for i in n:
		_slab("wood", pts[i], pts[i + 1], width, 0.3)
	var f := (b - a)
	f.y = 0.0
	f = f.normalized()
	var r := Vector3(-f.z, 0, f.x)
	for sg in [-1.0, 1.0]:
		var path: Array = []
		var radii: Array = []
		for p: Vector3 in pts:
			path.append(p + r * sg * width * 0.5 + Vector3.UP * 1.3)
			radii.append(0.09)
		_tube(path, radii, 4, Vector3.UP, {"key": "rope", "collide": false, "rough": 0.0})
		for e: Vector3 in [a, b]:
			_box("bark", e + r * sg * width * 0.5 + Vector3.UP * 0.9, Vector3(0.4, 2.6, 0.4), {"collide": false})
	_anchors.append((a + b) * 0.5)


# ------------------------------------------------------------------ the Grove

func _tree(x: float, z: float, height: float, crown: float, pads: Array) -> void:
	var gy := height_at(x, z)
	var base := Vector3(x, gy - 2.0, z)
	var tr := crown * 0.3
	var hh := height - gy + 2.0
	_lathe("bark", base, [[0.0, tr * 1.7], [2.5, tr * 1.25], [6.0, tr], [hh * 0.6, tr * 0.8], [hh * 0.9, tr * 0.62]],
		9, {"rot": _rng.randf() * TAU})
	_rock(_blob(Vector2(x, z), crown, crown * 0.9, _rng.randf() * TAU, 10, 0.08), height - crown * 0.5, height,
		P_CANOPY, crown, {"pal": "l", "ledge": 1.0, "plat": true, "bottom": true})
	_feet.append(Vector3(x, z, tr * 2.2))
	_anchors.append(Vector3(x, height, z))
	_trees.append([Vector2(x, z), height, crown])
	# lower pads on short boughs: [angle, top y, radius]
	for pd in pads:
		var ang: float = pd[0]
		var py: float = pd[1]
		var pr: float = pd[2]
		var pc := Vector2(x, z) + Vector2.from_angle(ang) * (tr * 0.6 + pr)
		_rock(_blob(pc, pr, pr * 0.9, _rng.randf() * TAU, 9, 0.08), py - pr * 0.45, py, P_CANOPY, pr,
			{"pal": "l", "ledge": 1.0, "plat": true, "bottom": true})
		_tube([Vector3(x, py - pr * 0.7, z), Vector3(pc.x, py - pr * 0.3, pc.y)], [tr * 0.4, tr * 0.25], 6,
			Vector3.UP, {"key": "bark", "rough": 0.05})


func _build_grove() -> void:
	_tree(78, 62, 44.0, 14.0, [[2.6, 16.0, 6.0]])
	_tree(108, 44, 52.0, 15.0, [[3.6, 24.0, 6.5]])
	_tree(104, 8, 48.0, 14.0, [[PI, 10.5, 8.0], [1.2, 30.0, 6.0]])
	_tree(128, 6, 40.0, 12.0, [[2.2, 20.0, 5.5]])
	_tree(72, -42, 50.0, 14.0, [[PI * 0.5, 12.5, 8.0], [5.2, 30.0, 6.0]])
	_tree(114, -40, 56.0, 15.0, [[3.3, 26.0, 6.5]])
	_tree(130, 78, 46.0, 13.0, [[4.1, 18.0, 6.0]])
	_tree(58, 20, 36.0, 11.0, [[0.4, 17.0, 5.5]])
	# a fallen trunk, hewn flat on top: the ramp from the forest floor up to the first pad
	var a := Vector3(89, height_at(89, 52) - 0.6, 52)
	var b := Vector3(94.5, 10.5, 14.0)
	_slab("bark", a, b, 4.6, 2.2, {"top": "wood"})
	_feet.append(Vector3(89, 52, 4.0))
	_feet.append(Vector3(92, 32, 4.0))
	# prayer flags strung between the crowns
	_flag_line(Vector3(78, 37, 62), Vector3(104, 41, 8))
	_flag_line(Vector3(104, 41, 8), Vector3(72, 43, -42))
	_flag_line(Vector3(108, 45, 44), Vector3(130, 39, 78))


# ------------------------------------------------------------------ the south slope

func _build_south() -> void:
	# the gate frame the course runs through: two posts and two beams
	var g := Vector2(-22, 124)
	var gy := height_at(g.x, g.y)
	for sg in [-1.0, 1.0]:
		_lathe("lacquer", Vector3(g.x, gy - 0.5, g.y + sg * 5.6), [[0.0, 0.9], [0.8, 0.62], [11.0, 0.5]], 8)
		_lathe("stone_d", Vector3(g.x, gy - 0.5, g.y + sg * 5.6), [[0.0, 1.3], [1.1, 1.1]], 8)
		_feet.append(Vector3(g.x, g.y + sg * 5.6, 1.4))
	_box("lacquer", Vector3(g.x, gy + 8.9, g.y), Vector3(0.7, 0.8, 13.0))
	_box("roof", Vector3(g.x, gy + 10.8, g.y), Vector3(1.5, 0.7, 16.5))
	_box("lacquer", Vector3(g.x, gy + 10.2, g.y), Vector3(1.0, 0.6, 15.0))
	_anchors.append(Vector3(g.x, gy + 11.0, g.y))
	# chortens along the brink
	for p in [Vector2(-60, 132), Vector2(8, 138), Vector2(22, 134), Vector2(64, 128), Vector2(104, 112)]:
		_chorten(p.x, p.y)
	for p in [Vector2(-40, 104), Vector2(-4, 104), Vector2(18, 92), Vector2(60, 100), Vector2(-28, 142),
			Vector2(84, 130), Vector2(32, 60), Vector2(-20, 60), Vector2(120, 118), Vector2(52, 142)]:
		_pine(p.x, p.y, _rng.randf_range(16.0, 24.0))
	_lantern(-22, 108, 0.8)
	_lantern(-22, 140, 0.8)


func _chorten(x: float, z: float) -> void:
	var b := Vector3(x, height_at(x, z) - 0.4, z)
	_lathe("stone", b, [[0.0, 3.0], [1.0, 3.0], [1.0, 2.3], [1.9, 2.3]], 4, {"rot": PI * 0.25})
	_lathe("w0", b, [[1.9, 1.5], [2.6, 2.2], [3.8, 2.2], [4.6, 1.2]], 8)
	_lathe("gold", b, [[4.6, 0.7], [5.2, 0.8], [7.8, 0.15], [8.6, 0.0]], 6)
	_feet.append(Vector3(x, z, 3.2))
	_anchors.append(Vector3(x, b.y + 8.6, z))


# ------------------------------------------------------------------ rim, backdrop, cloud

func _build_rim() -> void:
	# Crags on the brink: they frame the views and catch you on most of the edge.
	for c in [[158, -70, 20, 30, 0.2, 40], [162, 40, 18, 34, -0.1, 30], [150, 130, 24, 22, 0.8, 26],
			[-150, 138, 22, 26, -0.7, 34], [-166, -90, 20, 36, 0.1, 46], [100, 162, 26, 16, 0.1, 18],
			[-96, 160, 24, 15, -0.1, 20], [166, -140, 26, 30, 0.4, 52], [-160, -150, 26, 30, -0.4, 50]]:
		var cc := Vector2(c[0], c[1])
		_rock(_blob(cc, c[2], c[3], c[4], 9, 0.12), -70.0, c[5], P_CRAG, 18.0, {"ledge": 1.0, "cap": "r2"})
		_feet.append(Vector3(cc.x, cc.y, 24.0))
	# a pinnacle standing off the south edge with a shrine on it, reached by a rope bridge
	_rock(_blob(Vector2(40, 186), 9.0, 8.0, 0.2, 9, 0.08), -70.0, -16.0, P_WALL, 6.0, {"ledge": 0.8, "cap": "rcap", "plat": true})
	_bridge(Vector3(38.5, height_at(38.5, 151.0), 151.0), Vector3(39.5, -16.0, 178.5), 2.8)
	_lantern(42, 188, 0.9)


func _build_far() -> void:
	# Peaks standing out of the cloud. No collision; colours pre-mixed a little toward the
	# haze (the Style haze stacks on top, so only a little).
	for i in 13:
		var a := TAU * i / 13.0 + _rng.randf_range(-0.12, 0.12)
		var r := _rng.randf_range(520.0, 860.0)
		var c := Vector2(cos(a), sin(a)) * r
		if c.y < -380.0 and absf(c.x) < 300.0:
			continue
		var rad := _rng.randf_range(110.0, 210.0)
		var ph := _rng.randf_range(170.0, 330.0)
		var lean := Vector2.from_angle(_rng.randf() * TAU) * rad * 0.35
		_rock(_blob(c, rad, rad * _rng.randf_range(0.6, 0.9), _rng.randf() * TAU, 9, 0.2),
			-80.0, ph, P_PEAK, rad * 0.8, {"far": 2, "pal": "p", "wob": 0.0, "ledge": 0.0, "lean": lean})
		var c2 := c + Vector2.from_angle(a + PI * 0.5) * rad * _rng.randf_range(0.6, 0.9)
		_rock(_blob(c2, rad * 0.7, rad * 0.5, _rng.randf() * TAU, 8, 0.2),
			-80.0, ph * _rng.randf_range(0.5, 0.75), P_PEAK, rad * 0.55, {"far": 2, "pal": "p", "wob": 0.0, "ledge": 0.0, "lean": -lean * 0.6})
	for i in 7:
		var a := TAU * i / 7.0 + _rng.randf_range(-0.2, 0.2)
		var r := _rng.randf_range(330.0, 430.0)
		var c := Vector2(cos(a), sin(a)) * r
		if c.y < -200.0:
			continue
		var rad := _rng.randf_range(40.0, 70.0)
		_rock(_blob(c, rad, rad * _rng.randf_range(0.6, 0.9), _rng.randf() * TAU, 8, 0.14),
			-80.0, _rng.randf_range(30.0, 110.0), P_CRAG, rad * 0.8, {"far": 1, "pal": "r", "wob": 0.0})
	# The Mother peak, due north behind the Pagoda: the shape you steer by.
	_rock(_blob(Vector2(-30, -720), 330.0, 200.0, 0.1, 11, 0.16), -80.0, 520.0, P_PEAK, 270.0,
		{"far": 2, "pal": "p", "wob": 0.0, "ledge": 0.0, "lean": Vector2(70, 0)})
	_rock(_blob(Vector2(260, -640), 200.0, 150.0, 0.5, 9, 0.1), -80.0, 330.0, P_PEAK, 160.0,
		{"far": 2, "pal": "p", "wob": 0.0, "ledge": 0.0})
	_rock(_blob(Vector2(-330, -600), 190.0, 140.0, -0.3, 9, 0.1), -80.0, 280.0, P_PEAK, 150.0,
		{"far": 2, "pal": "p", "wob": 0.0, "ledge": 0.0})


func _build_clouds() -> void:
	var o := 3200.0
	var vs := PackedVector3Array([Vector3(-o, CLOUD_Y, -o), Vector3(o, CLOUD_Y, -o), Vector3(o, CLOUD_Y, o),
		Vector3(-o, CLOUD_Y, -o), Vector3(o, CLOUD_Y, o), Vector3(-o, CLOUD_Y, o)])
	var ns := PackedVector3Array()
	for i in 6:
		ns.append(Vector3.UP)
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = vs
	arr[Mesh.ARRAY_NORMAL] = ns
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://scripts/world/cloudrest/clouds.gdshader")
	var mi := MeshInstance3D.new()
	mi.name = "CloudSea"
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	# billows standing up out of the sheet, drawn with an outline like everything else
	var puff := SphereMesh.new()
	puff.radius = 1.0
	puff.height = 1.5
	puff.radial_segments = 10
	puff.rings = 5
	var xf: Array = []
	for i in 46:
		var a := _rng.randf() * TAU
		var r := _rng.randf_range(215.0, 620.0)
		var c := Vector3(cos(a) * r, CLOUD_Y - 3.0, sin(a) * r)
		var s := _rng.randf_range(16.0, 30.0) * (1.0 + r / 500.0)
		for j in _rng.randi_range(3, 5):
			var off := Vector3(_rng.randf_range(-1.3, 1.3), _rng.randf_range(-0.1, 0.25), _rng.randf_range(-0.9, 0.9)) * s
			var sc := s * _rng.randf_range(0.6, 1.1)
			xf.append(Transform3D(Basis().scaled(Vector3(sc * 1.35, sc * 0.62, sc)), c + off))
	_multimesh("CloudPuffs", puff, Style.wash_ex(PAL["cloud"], {"variation": 0.3, "soft": 0.12}), xf)


# ------------------------------------------------------------------ props (MultiMesh, no collision)

func _scatter_props() -> void:
	for i in 1500:
		var x := _rng.randf_range(-150.0, 150.0)
		var z := _rng.randf_range(-150.0, 150.0)
		if x * x + z * z < 34.0 * 34.0 or _edge(x, z) > 0.97:
			continue
		if z < -40.0 and absf(x) < 82.0:
			# on a terrace: only the two grassy ones
			var ty := height_at(x, z)
			if ty > 30.0 or ty < 5.0:
				continue
			_tufts.append(Vector3(x, ty, z))
			continue
		if _tone(x, z) < 0.55:
			continue
		var y := height_at(x, z)
		if absf(y - _h(x, z)) > 0.1:
			continue
		_tufts.append(Vector3(x, y, z))
	for f in _feet:
		if f.z > 20.0:
			continue
		for i in int(clampf(f.z * 0.8, 2.0, 8.0)):
			var a := _rng.randf() * TAU
			var d: float = f.z * _rng.randf_range(0.9, 1.3) + 0.5
			var p := Vector3(f.x + cos(a) * d, 0.0, f.y + sin(a) * d)
			if p.x * p.x + p.z * p.z < 33.0 * 33.0 or _edge(p.x, p.z) > 0.98:
				continue
			p.y = height_at(p.x, p.z)
			for t in _trees:
				if Vector2(p.x, p.z).distance_to(t[0]) < t[2] + 9.0:
					p.y = _h(p.x, p.z)      # under a crown or a pad: stay on the forest floor
			_boulders.append(p)
	# scree along the gorge floor
	for i in 40:
		var gp: Vector2 = _gorge[_rng.randi_range(0, _gorge.size() - 1)]
		var sx := gp.x + _rng.randf_range(4.0, 8.5) * (1.0 if _rng.randf() < 0.5 else -1.0)
		_boulders.append(Vector3(sx, _h(sx, gp.y), gp.y + _rng.randf_range(-3.0, 3.0)))

	var rock := SphereMesh.new()
	rock.radius = 0.5
	rock.height = 0.8
	rock.radial_segments = 6
	rock.rings = 2
	var xf: Array = []
	var xf2: Array = []
	for p in _boulders:
		var s := _rng.randf_range(0.5, 1.9)
		var b := Basis().rotated(Vector3.UP, _rng.randf() * TAU).rotated(Vector3.RIGHT, _rng.randf_range(-0.3, 0.3))
		b = b.scaled(Vector3(s * _rng.randf_range(0.8, 1.4), s * 0.75, s))
		(xf if _rng.randf() < 0.55 else xf2).append(Transform3D(b, p + Vector3.UP * 0.1 * s))
	_multimesh("Boulders", rock, Style.wash(PAL["r0"]), xf)
	_multimesh("BouldersDark", rock, Style.wash(PAL["r1"]), xf2)

	xf = []
	for p in _tufts:
		for j in _rng.randi_range(1, 3):
			var s := _rng.randf_range(0.8, 1.8)
			var o := Vector3(_rng.randf_range(-0.7, 0.7), 0, _rng.randf_range(-0.7, 0.7))
			xf.append(Transform3D(Basis().rotated(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s, s)), p + o))
	_multimesh("Tufts", _tuft_mesh(), Style.wash(PAL["pine_l"]), xf)

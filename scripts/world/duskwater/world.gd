extends "res://scripts/world/shared/map_kit.gd"
## The map "Duskwater Ruins": a drowned city at dusk. A mirror-flat sheet of tidewater (you
## run ON it: it is a centimetre deep) with ivory ruins standing in it under a low sun.
##
## Layout (x = east, z = south; the player spawns at the origin facing north, -Z):
##   the Quay          (0, 0)          round paved island, top y 1, radius 18
##   Great Aqueduct    z = -70         deck y 24, 18 m arches, x -244 .. 244, with a broken
##                                     48 m gap straight ahead of the spawn (x -24 .. 24)
##   fallen span       (-34,-24) up to the deck at (-29,-66): a 28 degree ramp
##   the Beacon        (40, -125)      77 m lighthouse on a rock, balconies at y 30 / 54 / 75
##   Sunken Colonnade  x -116 / -94, z -36 .. 68   two rows of 28 m columns with lintels
##   block stair       (-112,-46) (-116,-54) (-123,-62)   6 / 12 / 18 m, up to the west deck
##   Stepped Temple    (0, 100)        three tiers to y 13, ramp on the north face, shrine on top
##   the Stacks        x 45 .. 130, z -25 .. 95   natural sea stacks, 10-36 m, and a sea arch
##   open lagoon       between the Quay and the Temple: nothing but water, for long lines
##   anchors           lone columns, ruined towers and stacks about every 30 m elsewhere
## Public: spawn_point(), course_points(), course_is_loop(), course_medals(), height_at(x, z).

const SUN_DIR := Vector3(-0.75, 0.38, 0.55)
const HORIZON := Color(0.97, 0.80, 0.66)
const ZENITH := Color(0.30, 0.34, 0.54)
const AQ_Z := -70.0
const AQ_HZ := 3.5
const DECK := 24.0
const SPRING := 11.5
const BAY := 23.0
const LIGHT := Vector2(40, -125)
const TEMPLE := Vector2(0, 100)
const RAMP_A := Vector3(-34, -0.6, -24.0)
const RAMP_B := Vector3(-29, 24.0, -66.3)
# islands: x, z, radius, height
const ISLES := [[0, 100, 54, 3.2], [40, -125, 34, 4.5], [96, -106, 20, 0.9], [-66, 122, 24, 2.4],
	[100, 60, 30, 0.7], [-138, 96, 20, 1.6]]

const P_PIER := [[0.0, 1.12], [0.12, 1.0], [1.0, 1.0]]
const P_TIER := [[0.0, 1.05], [0.15, 1.0], [1.0, 0.985]]
const P_COL := [[0.0, 1.38], [0.03, 1.32], [0.05, 1.06], [0.5, 1.0], [1.0, 0.86]]
const P_LH := [[0.0, 1.14], [0.04, 1.02], [0.08, 1.0], [0.4, 0.80], [0.95, 0.62], [1.0, 0.62]]
const P_CORBEL := [[0.0, 0.62], [0.5, 0.9], [0.75, 1.0], [1.0, 1.0]]
const P_TOWER := [[0.0, 1.1], [0.08, 1.0], [0.9, 0.95], [1.0, 0.93]]
const P_STACK := [[0.0, 1.32], [0.08, 1.06], [0.5, 0.9], [0.84, 0.86], [0.93, 1.0], [1.0, 0.97]]
const P_SPIRE := [[0.0, 1.4], [0.07, 1.08], [0.3, 0.86], [0.6, 0.63], [0.85, 0.43], [1.0, 0.24]]
const P_HOODOO := [[0.0, 1.35], [0.1, 0.95], [0.3, 0.7], [0.44, 0.82], [0.6, 0.55], [0.72, 0.64],
	[0.8, 0.5], [0.83, 1.02], [0.93, 1.08], [1.0, 0.78]]
const P_MESA := [[0.0, 1.22], [0.06, 1.1], [0.16, 1.02], [0.6, 0.98], [1.0, 0.94]]

var _mids: Array = []       # x of every aqueduct arch centre
var _cypress: Array = []
var _tufts: Array = []
var _boulders: Array = []


func spawn_point() -> Vector3:
	return Vector3(0, 3, 0)


func course_points() -> Array:
	var rt := 0.5
	var ramp := RAMP_A.lerp(RAMP_B, rt)
	return [
		_gate(0, -12),                      # 0  start: across the Quay, north
		Vector3(0, 4.2, AQ_Z),              # 1  through the broken gap of the aqueduct
		Vector3(40, 33.9, -111),            # 2  the Beacon's first balcony
		Vector3(80, DECK + 3.9, AQ_Z),     # 3  down onto the east deck
		Vector3(120, DECK + 3.9, AQ_Z),    # 4  along it
		Vector3(116, 13, -14),              # 5  off the deck, through the sea arch
		Vector3(92, 27.9, 36),             # 6  top of the big stack
		Vector3(48, 17.9, 72),             # 7  the low stack
		Vector3(0, 16.9, 100),             # 8  through the shrine on the temple
		_gate(-86, 100),                    # 9  a long line down its west side, over the water
		Vector3(-105, 3.9, 62),            # 10 into the colonnade
		Vector3(-105, 3.9, 10),            # 11 down the middle of it
		Vector3(-116, 15.9, -54.5),         # 12 up the block stair
		Vector3(-70, DECK + 3.9, AQ_Z),    # 13 the west deck
		ramp + Vector3(0, 4.3, 0),          # 14 down the fallen span
		Vector3(-40, 3.9, 4),              # 15 past the Quay
		Vector3(-10, 3.9, 30),             # 16 round the south of the Quay, back to the start
	]


## Gold, silver, bronze for each hero, from the best clean lap of their own bot (tools/course_bot_*.gd,
## six laps each: earth 115, ice 119, air 61, fire 97, water 87 s). Bronze is 1.35 times that, silver
## 1.05 times, gold 0.85: it asks for a better line than the bot finds.
func course_medals() -> Dictionary:
	return {
		"earth": [98.0, 121.0, 155.0],
		"ice": [101.0, 125.0, 161.0],
		"air": [52.0, 64.0, 82.0],
		"fire": [82.0, 102.0, 131.0],
		"water": [74.0, 91.0, 117.0],
	}


func _ready() -> void:
	var t0 := Time.get_ticks_msec()
	_rng.seed = 20270101
	_noise.seed = 11
	_noise.frequency = 0.011
	_noise.fractal_octaves = 2
	HAZE = Color(0.80, 0.70, 0.72)
	FAR_MIX = [0.0, 0.34, 0.56]
	PAL = {
		"sand_w": Color(0.58, 0.54, 0.52), "sand": Color(0.80, 0.73, 0.63),
		"grass_d": Color(0.40, 0.49, 0.40), "grass": Color(0.51, 0.59, 0.43),
		"s0": Color(0.87, 0.83, 0.75), "s1": Color(0.68, 0.64, 0.62), "s2": Color(0.80, 0.74, 0.66),
		"s3": Color(0.32, 0.35, 0.38), "s4": Color(0.45, 0.53, 0.45), "scap": Color(0.88, 0.85, 0.78),
		"pave": Color(0.85, 0.81, 0.75), "inlay": Color(0.60, 0.58, 0.62), "inlay_l": Color(0.93, 0.90, 0.83),
		"k0": Color(0.60, 0.54, 0.54), "k1": Color(0.49, 0.44, 0.48), "k2": Color(0.68, 0.61, 0.58),
		"k3": Color(0.35, 0.34, 0.40), "k4": Color(0.44, 0.51, 0.46), "kcap": Color(0.51, 0.59, 0.43),
		"cypress": Color(0.19, 0.32, 0.31), "cypress_l": Color(0.27, 0.41, 0.36),
		"trunk": Color(0.42, 0.34, 0.34), "brass": Color(0.78, 0.62, 0.34),
		"glow": Color(1.0, 0.86, 0.52), "dark": Color(0.23, 0.21, 0.30),
	}
	MATS["glow"] = Style.wash(PAL["glow"], 1.0, 1.0)
	# masonry: courses with thin string courses that stick out; natural rock: strata
	_add_bands("s", [2.6, 0.45, 2.3, 2.9, 0.45, 2.0, 3.2, 0.5], [0, 1, 2, 0, 1, 2, 0, 1],
		[0.0, -0.22, 0.12, 0.1, 0.05], 1.6)
	_add_bands("k", [3.0, 0.9, 2.4, 4.2, 1.1, 2.6, 3.4], [0, 3, 2, 1, 3, 0, 2],
		[0.0, 0.3, 0.5, -0.35, 0.2], 1.6)
	for pre in ["s", "k"]:
		# the tide line, the same on everything: a dark wet band, then an algae band
		var bd: Dictionary = _bands[pre]
		var ys: PackedFloat32Array = bd["y"]
		var cs: PackedInt32Array = bd["c"]
		ys.insert(0, 0.75)
		ys.insert(0, -16.0)
		cs.insert(0, 4)
		cs.insert(0, 3)
		bd["y"] = ys
		bd["c"] = cs

	_env({
		"sky": "res://scripts/world/duskwater/sky.gdshader",
		"sun_dir": SUN_DIR,
		"sun_color": Color(1.0, 0.84, 0.66),
		"sun_energy": 1.1,
		"shadow_dist": 300.0,
		"haze_horizon": HORIZON.lerp(HAZE, 0.5),
		"haze_zenith": ZENITH,
		"haze": [0.0009, 90.0, 0.5],
		"shadow_tint": Color(0.56, 0.63, 0.80),
	})

	_build_heightfield(200, 3.0, ["sand_w", "sand", "grass_d", "grass"], [-1e9, 0.25, 0.5, 0.75, 1e9], -0.02)
	# the sea floor carries on far past the grid so nobody ever runs off an edge
	var e := 300.0
	var o := 3000.0
	for q in [[-o, -o, o, -e], [-o, e, o, o], [-o, -e, -e, e], [e, -e, o, e]]:
		var a := Vector3(q[0], 0, q[1])
		var b := Vector3(q[2], 0, q[1])
		var c := Vector3(q[2], 0, q[3])
		var d := Vector3(q[0], 0, q[3])
		_col_ground.append_array([a, b, c, a, c, d])

	_build_quay()
	_build_aqueduct()
	_build_beacon()
	_build_temple()
	_build_colonnade()
	_build_stacks()
	_build_anchors()
	_build_far()
	_build_water()
	_scatter_props()

	_commit("ground", false)
	_commit("decal", false)
	_commit("rock", true)
	_commit("far", false)
	_body("Ground", _col_ground)
	_body("Rocks", _col_rock)
	print("Duskwater built in ", Time.get_ticks_msec() - t0, " ms: ", _col_rock.size() / 3,
		" rock tris, ", _col_ground.size() / 3, " ground tris, ", _anchors.size(), " anchors")


# ------------------------------------------------------------------ terrain

func _h(x: float, z: float) -> float:
	var h := -1.2
	for isl in ISLES:
		var dx: float = x - isl[0]
		var dz: float = z - isl[1]
		var r: float = isl[2]
		if absf(dx) > r * 1.3 or absf(dz) > r * 1.3:
			continue
		r *= 1.0 + 0.2 * _noise.get_noise_2d(x * 1.6, z * 1.6)
		var t := clampf(1.0 - sqrt(dx * dx + dz * dz) / r, 0.0, 1.0)
		h = maxf(h, -1.2 + (isl[3] + 1.2) * pow(smoothstep(0.0, 1.0, t), 1.3))
	return h


func _hc(x: float, z: float) -> float:
	return maxf(_h(x, z), 0.0)


func _tone(x: float, z: float) -> float:
	var h := _h(x, z)
	if h < 0.9:
		return clampf(0.2 + h * 0.3, 0.0, 0.47)
	return 0.63 + 0.5 * _noise.get_noise_2d(x * 2.2 + 40.0, z * 2.2)


# ------------------------------------------------------------------ the Quay

func _build_quay() -> void:
	_rock(_ngon(Vector2.ZERO, 18.0, 24), -2.0, 1.0, [[0.0, 1.3], [0.6, 1.28], [1.0, 1.0]], 18.0,
		{"pal": "s", "wob": 0.0, "ledge": 0.0, "cap": "pave", "plat": true})
	_feet.append(Vector3(0, 0, 23.5))
	_flat_ring("inlay", 16.6, 17.2, 1.03)
	_flat_ring("inlay", 9.6, 9.95, 1.03)
	_flat_ring("inlay", 0.0, 1.0, 1.04, 24)
	# compass rose: four long points and four short
	var buf := _buf("decal", "inlay_l")
	var buf2 := _buf("decal", "inlay")
	var star: Array = []
	for i in 16:
		var a := -PI * 0.5 + TAU * i / 16.0
		var r := 2.2
		if i % 4 == 0:
			r = 15.0
		elif i % 2 == 0:
			r = 9.0
		star.append(Vector3(cos(a) * r, 1.035, sin(a) * r))
	for i in 16:
		_emit(buf if i % 2 == 0 else buf2, Vector3(0, 1.035, 0), star[i], star[(i + 1) % 16], Vector3.UP, false)
	# lamp posts, lit for the evening
	for i in 6:
		var a := deg_to_rad(30.0 + 60.0 * i)
		var p := Vector3(cos(a) * 16.4, 1.0, sin(a) * 16.4)
		_box("dark", p + Vector3(0, 1.7, 0), Vector3(0.28, 3.4, 0.28), {"collide": false})
		_box("glow", p + Vector3(0, 3.8, 0), Vector3(0.7, 0.8, 0.7), {"collide": false})
		_lathe("brass", p + Vector3(0, 4.2, 0), [[0.0, 0.7], [0.5, 0.0]], 4, {"collide": false, "rot": PI * 0.25})
	# the obelisk: on the outside of the last bend
	_obelisk(Vector2(-30, 37), 22.0)


func _obelisk(c: Vector2, height: float) -> void:
	_rock(_rect(c, 1.7, 1.7, 0.3), -2.0, height, [[0.0, 1.5], [0.06, 1.45], [0.08, 1.0], [1.0, 0.62]], 1.7,
		{"pal": "s", "wob": 0.0, "ledge": 0.3, "cap": "s1"})
	_lathe("brass", Vector3(c.x, height, c.y), [[0.0, 1.05], [2.4, 0.0]], 4, {"rot": 0.3 + PI * 0.25})
	_feet.append(Vector3(c.x, c.y, 3.0))
	_anchors.append(Vector3(c.x, height, c.y))


# ------------------------------------------------------------------ the Great Aqueduct

## Underside of the masonry at x: the arch curve inside a bay, flat over a pier.
func _aq_bot(x: float) -> float:
	for m in _mids:
		var d: float = absf(x - m)
		if d < 9.0:
			return SPRING + sqrt(81.0 - d * d)
	return SPRING


## One continuous run of arcade from x0 to x1 (x0 < x1). `tops` maps x -> deck height there
## (lower near a broken end).
func _arcade(x0: float, x1: float, broken_lo: bool, broken_hi: bool) -> void:
	var xs: Array = [x0]
	var x := x0
	while x < x1 - 0.01:
		var step := 1.5
		# land exactly on pier edges so the arch curve is not cut through
		for m in _mids:
			for edge in [m - 9.0, m + 9.0]:
				if edge > x + 0.01 and edge < x + step - 0.01:
					step = edge - x
		x = minf(x + step, x1)
		xs.append(x)
	var n := xs.size() - 1
	var tops: Array = []
	for i in n:
		var xm: float = (xs[i] + xs[i + 1]) * 0.5
		var top := DECK
		for pair in [[broken_lo, xm - x0], [broken_hi, x1 - xm]]:
			if pair[0]:
				if pair[1] < 1.6:
					top = minf(top, DECK - 2.6)
				elif pair[1] < 3.2:
					top = minf(top, DECK - 1.2)
		tops.append(top)
	var courses := [15.0, 18.2, 21.2, 99.0]
	var keys := ["s2", "s0", "s2", "s0"]
	var offs := [0.0, 0.14, 0.0, 0.14]
	for i in n:
		var xl: float = xs[i]
		var xr: float = xs[i + 1]
		var bl := _aq_bot(xl + 0.001)
		var br := _aq_bot(xr - 0.001)
		var top: float = tops[i]
		var arch := bl > SPRING + 0.01 or br > SPRING + 0.01
		for sg in [-1.0, 1.0]:
			var out := Vector3(0, 0, sg)
			var pl := bl
			var pr := br
			var poff := 0.0
			var first := true
			var levels: Array = []
			if arch:
				levels.append([minf(bl + 1.1, top), minf(br + 1.1, top), "s1", 0.22])
			for j in courses.size():
				levels.append([minf(maxf(courses[j], bl + (1.1 if arch else 0.0)), top),
					minf(maxf(courses[j], br + (1.1 if arch else 0.0)), top), keys[j], offs[j]])
			for lv in levels:
				var zf: float = AQ_Z + sg * (AQ_HZ + lv[3])
				if lv[0] > pl + 0.001 or lv[1] > pr + 0.001:
					_quad(_buf("rock", lv[2]), Vector3(xl, pl, zf), Vector3(xr, pr, zf),
						Vector3(xr, lv[1], zf), Vector3(xl, lv[0], zf), out, true)
					if not first and absf(poff - lv[3]) > 0.001:
						# the little shelf where one course steps out from the next
						var zp: float = AQ_Z + sg * (AQ_HZ + poff)
						_quad(_buf("rock", lv[2]), Vector3(xl, pl, zp), Vector3(xr, pr, zp),
							Vector3(xr, pr, zf), Vector3(xl, pl, zf),
							Vector3.UP if poff > lv[3] else Vector3.DOWN, false)
					first = false
					poff = lv[3]
				pl = maxf(pl, lv[0])
				pr = maxf(pr, lv[1])
		var z0 := AQ_Z - AQ_HZ - 0.22
		var z1 := AQ_Z + AQ_HZ + 0.22
		if arch:
			_quad(_buf("rock", "s2"), Vector3(xl, bl, z0), Vector3(xr, br, z0), Vector3(xr, br, z1),
				Vector3(xl, bl, z1), Vector3(_aq_mid(xl) - (xl + xr) * 0.5, -3.0, 0.0), true)
		z0 = AQ_Z - AQ_HZ - 0.14
		z1 = AQ_Z + AQ_HZ + 0.14
		_quad(_buf("rock", "pave"), Vector3(xl, top, z0), Vector3(xr, top, z0), Vector3(xr, top, z1),
			Vector3(xl, top, z1), Vector3.UP, true)
		# end faces and the steps of a broken end
		var lo: float = tops[i - 1] if i > 0 else -1e9
		if lo < top - 0.01:
			_quad(_buf("rock", "s2"), Vector3(xl, maxf(lo, bl), z0), Vector3(xl, maxf(lo, bl), z1),
				Vector3(xl, top, z1), Vector3(xl, top, z0), Vector3.LEFT, true)
		var hi: float = tops[i + 1] if i < n - 1 else -1e9
		if hi < top - 0.01:
			_quad(_buf("rock", "s2"), Vector3(xr, maxf(hi, br), z0), Vector3(xr, maxf(hi, br), z1),
				Vector3(xr, top, z1), Vector3(xr, top, z0), Vector3.RIGHT, true)
	# cornice under the deck edge
	var cx0 := x0 + (3.4 if broken_lo else 0.0)
	var cx1 := x1 - (3.4 if broken_hi else 0.0)
	for sg in [-1.0, 1.0]:
		_box("s1", Vector3((cx0 + cx1) * 0.5, DECK - 1.25, AQ_Z + sg * (AQ_HZ + 0.34)),
			Vector3(cx1 - cx0, 0.55, 0.5), {"collide": false})
	# paving joints and a low kerb, so the deck is not one blank strip
	var jx := cx0 + 2.0
	while jx < cx1 - 1.0:
		_quad(_buf("decal", "inlay"), Vector3(jx - 0.1, DECK + 0.03, AQ_Z - 3.0), Vector3(jx + 0.1, DECK + 0.03, AQ_Z - 3.0),
			Vector3(jx + 0.1, DECK + 0.03, AQ_Z + 3.0), Vector3(jx - 0.1, DECK + 0.03, AQ_Z + 3.0), Vector3.UP, false)
		jx += BAY * 0.25
	for sg in [-1.0, 1.0]:
		_box("s1", Vector3((cx0 + cx1) * 0.5, DECK + 0.12, AQ_Z + sg * (AQ_HZ - 0.12)),
			Vector3(cx1 - cx0, 0.24, 0.5), {"collide": false})
	_plats.append({"poly": _rect(Vector2((cx0 + cx1) * 0.5, AQ_Z), (cx1 - cx0) * 0.5, AQ_HZ + 0.1), "y": DECK,
		"box": Rect2(cx0, AQ_Z - AQ_HZ - 0.1, cx1 - cx0, AQ_HZ * 2.0 + 0.2)})


func _aq_mid(x: float) -> float:
	var best := 0.0
	var bd := 1e9
	for m in _mids:
		if absf(x - m) < bd:
			bd = absf(x - m)
			best = m
	return best


func _build_aqueduct() -> void:
	var piers: Array = []
	for k in 10:
		piers.append(34.5 + BAY * k)
	for sg in [-1.0, 1.0]:
		_mids.append(sg * 23.0)                       # the broken bays either side of the gap
		for k in 9:
			_mids.append(sg * (46.0 + BAY * k))
	for sg in [-1.0, 1.0]:
		for px in piers:
			var c := Vector2(px * sg, AQ_Z)
			_rock(_rect(c, 2.5, AQ_HZ), -3.0, SPRING, P_PIER, 2.5, {"pal": "s", "wob": 0.0, "ledge": 0.6, "cap": "s1"})
			_box("s1", Vector3(c.x, SPRING - 0.3, c.y), Vector3(5.7, 0.6, AQ_HZ * 2.0 + 0.9), {"collide": false})
			_feet.append(Vector3(c.x, c.y, 4.2))
			_anchors.append(Vector3(c.x, DECK, c.y))
		# the piers that fell: stumps either side of the centre lane, and blocks in the water
		var st := Vector2(11.5 * sg, AQ_Z)
		_rock(_rect(st, 2.5, AQ_HZ, 0.05 * sg), -3.0, 4.6 if sg > 0.0 else 3.2, P_PIER, 2.5,
			{"pal": "s", "wob": 0.0, "ledge": 0.6, "cap": "s2"})
		_feet.append(Vector3(st.x, st.y, 4.2))
	_arcade(-244.0, -24.0, false, true)
	_arcade(24.0, 244.0, true, false)
	for bl in [[17.5, -62.0, 0.5, 0.25], [20.0, -78.5, -0.4, -0.2], [-18.0, -77.0, 0.9, 0.3],
			[-19.5, -61.5, -0.2, -0.28], [27.0, -58.0, 1.3, 0.18]]:
		var bas := Basis(Vector3.UP, bl[2]) * Basis(Vector3(1, 0, 0.3).normalized(), bl[3])
		_box("s2", Vector3(bl[0], 0.5, bl[1]), Vector3(4.4, 2.6, 3.0), {"basis": bas, "top": "s0"})
		_feet.append(Vector3(bl[0], bl[1], 2.6))

	# the fallen span: a length of deck lying from the water up to the west stub
	_slab("s2", RAMP_A, RAMP_B, 7.5, 1.6, {"top": "pave"})
	for t in [0.36, 0.7]:
		var p := RAMP_A.lerp(RAMP_B, t)
		_rock(_rect(Vector2(p.x, p.z), 2.3, 2.8, 0.1), -3.0, p.y - 2.4, P_PIER, 2.3,
			{"pal": "s", "wob": 0.0, "ledge": 0.6, "cap": "s1"})
		_feet.append(Vector3(p.x, p.z, 4.0))
	_feet.append(Vector3(RAMP_A.x, RAMP_A.z, 4.5))


# ------------------------------------------------------------------ the Beacon

func _build_beacon() -> void:
	var c := LIGHT
	var y0 := 1.0
	var y1 := 74.0
	_rock(_ngon(c, 11.0, 8, PI / 8.0), y0, y1, P_LH, 11.0, {"pal": "s", "wob": 0.0, "ledge": 0.7, "cap": "pave"})
	_feet.append(Vector3(c.x, c.y, 13.0))
	_anchors.append(Vector3(c.x, y1, c.y))
	for b in [[30.0, 17.0], [54.0, 12.0], [75.0, 9.5]]:
		_rock(_ngon(c, b[1], 12), b[0] - 2.4, b[0], P_CORBEL, b[1],
			{"pal": "s", "wob": 0.0, "ledge": 0.4, "cap": "pave", "plat": true})
	# window slots spiralling up
	var k := 0
	for wy in [10.0, 19.0, 37.0, 44.0, 62.0, 68.0]:
		var a := PI * 0.25 * (k * 3 + 1)
		var t: float = (wy - y0) / (y1 - y0)
		var r := 11.0 * cos(PI / 8.0) - 11.0 * (1.0 - _prof(P_LH, t)) - 0.25
		_box("dark", Vector3(c.x + cos(a) * r, wy, c.y + sin(a) * r), Vector3(1.5, 2.8, 1.0),
			{"yaw": PI * 0.5 - a, "collide": false})
		k += 1
	# lantern room: posts, a glowing core and a brass cap
	var top := 75.0
	for i in 6:
		var a := TAU * i / 6.0
		_box("dark", Vector3(c.x + cos(a) * 4.6, top + 2.6, c.y + sin(a) * 4.6), Vector3(0.5, 5.2, 0.5),
			{"yaw": -a})
	_lathe("glow", Vector3(c.x, top, c.y), [[0.3, 0.0], [1.0, 1.9], [2.6, 2.5], [4.3, 1.9], [5.0, 0.0]], 8,
		{"collide": false})
	_lathe("brass", Vector3(c.x, top + 5.2, c.y), [[0.0, 6.4], [0.5, 6.2], [3.6, 2.3], [5.6, 0.6], [8.5, 0.0]], 8)
	# broken towers stepping up toward the first balcony from the aqueduct gap
	for s in [[15.0, -90.0, 9.0], [25.0, -100.0, 16.0], [33.0, -107.5, 23.0]]:
		var sc := Vector2(s[0], s[1])
		_rock(_rect(sc, 3.0, 3.0, 0.4), -3.0, s[2], P_TOWER, 3.0,
			{"pal": "s", "wob": 0.0, "ledge": 0.6, "cap": "s2", "plat": true})
		_feet.append(Vector3(sc.x, sc.y, 4.4))
	for i in 7:
		var a := 0.5 + TAU * i / 7.0
		_cypress.append(Vector3(c.x + cos(a) * (19.0 + 4.0 * (i % 2)), 0.0, c.y + sin(a) * (19.0 + 4.0 * (i % 2))))


# ------------------------------------------------------------------ the Stepped Temple

func _column(c: Vector2, y0: float, height: float, radius: float, capital: bool) -> void:
	_rock(_ngon(c, radius, 10, _rng.randf() * TAU), y0, height, P_COL, radius,
		{"pal": "s", "wob": 0.0, "ledge": 0.35, "cap": "s1"})
	if capital:
		_box("s1", Vector3(c.x, height + 0.6, c.y), Vector3(radius * 2.4, 1.2, radius * 2.4))
	_anchors.append(Vector3(c.x, height, c.y))


func _build_temple() -> void:
	var c := TEMPLE
	var tiers := [[22.0, 17.0, 0.0, 5.5], [16.0, 12.5, 5.5, 9.5], [11.0, 9.0, 9.5, 13.0]]
	for t in tiers:
		_rock(_rect(c, t[0], t[1]), t[2], t[3], P_TIER, 6.0,
			{"pal": "s", "wob": 0.0, "ledge": 0.8, "cap": "pave", "plat": true})
	_feet.append(Vector3(c.x - 10.0, c.y, 20.0))
	_feet.append(Vector3(c.x + 10.0, c.y, 20.0))
	# the ramp up the north face, toward the Quay
	var z0 := c.y - 34.0
	_slab("s2", Vector3(0, _hc(0, z0) - 0.5, z0), Vector3(0, 13.0, c.y - 8.8), 8.0, 1.4, {"top": "pave"})
	# shrine: four columns and what is left of the roof beams
	for sx in [-8.5, 8.5]:
		for sz in [-6.5, 6.5]:
			_column(c + Vector2(sx, sz), 13.0, 22.5, 1.25, true)
	for sz in [-6.5, 6.5]:
		_box("s0", Vector3(c.x, 24.5, c.y + sz), Vector3(20.5, 1.6, 2.4), {"top": "s2"})
	_box("s2", Vector3(c.x - 8.5, 24.5, c.y), Vector3(2.4, 1.6, 15.4), {"top": "s0"})
	_box("s0", Vector3(c.x + 3.0, 26.0, c.y + 6.5), Vector3(9.0, 1.4, 2.0), {"basis": Basis(Vector3.BACK, 0.1)})
	for i in 11:
		var a := TAU * i / 11.0 + 0.2
		var r := 31.0 + 7.0 * (i % 3)
		var p := c + Vector2(cos(a) * r, sin(a) * r * 0.85)
		if absf(p.x) < 9.0 and p.y < c.y:
			continue
		_cypress.append(Vector3(p.x, 0.0, p.y))


# ------------------------------------------------------------------ the Sunken Colonnade

func _build_colonnade() -> void:
	var zs: Array = []
	var z := -36.0
	while z <= 68.5:
		zs.append(z)
		z += 13.0
	var whole := {}
	for row in [-116.0, -94.0]:
		for i in zs.size():
			var broken := _rng.randf() < 0.2 and i > 0
			var height := _rng.randf_range(8.0, 15.0) if broken else 28.0
			_column(Vector2(row, zs[i]), -2.0, height, 1.9, not broken)
			_feet.append(Vector3(row, zs[i], 2.8))
			whole[Vector2(row, i)] = not broken
		for i in zs.size() - 1:
			if whole[Vector2(row, i)] and whole[Vector2(row, i + 1)] and _rng.randf() < 0.7:
				_box("s0", Vector3(row, 30.0, (zs[i] + zs[i + 1]) * 0.5), Vector3(3.0, 1.6, 16.6), {"top": "s2"})
	var beams := 0
	for i in zs.size():
		if beams < 4 and i % 2 == 1 and whole[Vector2(-116.0, i)] and whole[Vector2(-94.0, i)]:
			_box("s2", Vector3(-105.0, 30.1, zs[i]), Vector3(25.6, 1.7, 3.0), {"top": "s0"})
			beams += 1
	# the block stair from the colonnade's north end up to the west deck
	for s in [[-112.0, -46.0, 6.0], [-116.0, -54.5, 12.0], [-123.0, -62.0, 18.0]]:
		_rock(_rect(Vector2(s[0], s[1]), 4.0, 3.8, 0.06), -3.0, s[2], P_TIER, 4.0,
			{"pal": "s", "wob": 0.0, "ledge": 0.7, "cap": "pave", "plat": true})
		_feet.append(Vector3(s[0], s[1], 5.6))


# ------------------------------------------------------------------ the Stacks

func _stack(x: float, z: float, height: float, radius: float, prof: Array, o := {}) -> void:
	var opts := {"pal": "k", "wob": _rng.randf_range(-0.2, 0.2), "ledge": clampf(radius / 6.0, 0.3, 1.0),
		"wobble": radius * 0.1, "cap": "kcap"}
	opts.merge(o, true)
	_rock(_blob(Vector2(x, z), radius, radius * _rng.randf_range(0.8, 1.0), _rng.randf() * TAU, 8, 0.12),
		-3.0, height, prof, radius, opts)
	if opts.get("far", 0) == 0:
		_feet.append(Vector3(x, z, radius * 1.4))
		_anchors.append(Vector3(x, height, z))


func _build_stacks() -> void:
	_stack(48, 72, 14.0, 8.0, P_STACK, {"plat": true, "wobble": 0.0})
	_stack(92, 36, 24.0, 8.5, P_STACK, {"plat": true, "wobble": 0.0})
	_stack(70, 50, 19.0, 5.0, P_STACK, {"plat": true})
	_stack(113, 62, 30.0, 6.0, P_HOODOO)
	_stack(130, 30, 36.0, 6.5, P_SPIRE)
	_stack(68, 93, 10.0, 5.0, P_STACK, {"plat": true})
	_stack(100, 84, 22.0, 5.0, P_HOODOO)
	_stack(70, 14, 26.0, 5.0, P_SPIRE)
	_stack(136, -40, 30.0, 5.5, P_HOODOO)
	# the sea arch
	var a := Vector2(128, -3)
	var b := Vector2(104, -25)
	var path: Array = []
	var radii: Array = []
	var n := 18
	for i in n + 1:
		var u := float(i) / n
		var th := PI * u
		var cs := cos(th)
		var hf := 0.5 - 0.5 * signf(cs) * pow(absf(cs), 0.72)
		var p := a.lerp(b, hf)
		path.append(Vector3(p.x, -2.5 + 28.5 * pow(sin(th), 0.55), p.y))
		radii.append(lerpf(4.0, 2.4, pow(sin(th), 0.8)))
	var along := (b - a).normalized()
	_tube(path, radii, 7, Vector3(-along.y, 0, along.x), {"flat": 0.8, "pal": "k"})
	for p in [a, b]:
		_rock(_blob(p, 6.4, 5.4, _rng.randf() * TAU, 7, 0.12), -3.0, 11.0, P_SPIRE, 6.0, {"pal": "k", "ledge": 0.6})
		_feet.append(Vector3(p.x, p.y, 8.5))
	_anchors.append(Vector3(116, 26, -14))


# ------------------------------------------------------------------ anchors

func _free(x: float, z: float, rad: float, route: Array) -> bool:
	if absf(x) > 146.0 or absf(z) > 146.0:
		return false
	if x * x + z * z < 33.0 * 33.0:
		return false
	if _route_dist(Vector2(x, z), route) < 11.0 + rad:
		return false
	if absf(z - AQ_Z) < 11.0:
		return false
	if x > -124.0 and x < -86.0 and z > -70.0 and z < 76.0:
		return false       # the colonnade lane and its stair
	if x > -44.0 and x < -20.0 and z > -70.0 and z < -14.0:
		return false       # the fallen span
	if x > -14.0 and x < 44.0 and z > 24.0 and z < 62.0:
		return false       # the open lagoon stays open
	if Vector2(x, z).distance_to(TEMPLE) < 40.0 or Vector2(x, z).distance_to(LIGHT) < 27.0:
		return false
	for f in _feet:
		if Vector2(x - f.x, z - f.y).length() < f.z + rad + 6.0:
			return false
	return true


func _build_anchors() -> void:
	var route := course_points()
	var cands: Array = []
	for row in range(-8, 9):
		for col in range(-8, 9):
			cands.append(Vector2(col * 21.0 + (10.5 if row % 2 != 0 else 0.0) + _rng.randf_range(-4.0, 4.0),
				row * 18.5 + _rng.randf_range(-4.0, 4.0)))
	for i in range(cands.size() - 1, 0, -1):
		var k := _rng.randi_range(0, i)
		var tmp: Vector2 = cands[i]
		cands[i] = cands[k]
		cands[k] = tmp
	var placed: Array = []
	for an in _anchors:
		placed.append(Vector2(an.x, an.z))
	for cand: Vector2 in cands:
		if not _free(cand.x, cand.y, 4.0, route):
			continue
		var near := false
		for q in placed:
			if q.distance_to(cand) < 27.0:
				near = true
				break
		if near:
			continue
		placed.append(cand)
		var roll := _rng.randf()
		if cand.x > 36.0 and roll < 0.6:
			var prof: Array = [P_SPIRE, P_HOODOO, P_STACK][_rng.randi_range(0, 2)]
			_stack(cand.x, cand.y, _rng.randf_range(16.0, 34.0), _rng.randf_range(3.6, 5.2), prof)
		elif roll < 0.45:
			var sc := cand
			var height := _rng.randf_range(15.0, 30.0)
			_rock(_rect(sc, 3.2, 3.2, _rng.randf() * TAU), -3.0, height, P_TOWER, 3.2,
				{"pal": "s", "wob": 0.0, "ledge": 0.6, "cap": "s2", "plat": true})
			# a broken corner standing higher than the floor it once held
			var cr := sc + Vector2(1.7, 1.7).rotated(_rng.randf() * TAU)
			_rock(_rect(cr, 1.3, 1.3, 0.2), height - 0.5, height + _rng.randf_range(3.0, 7.0), P_TOWER, 1.3,
				{"pal": "s", "wob": 0.0, "ledge": 0.3, "cap": "s1"})
			_feet.append(Vector3(sc.x, sc.y, 4.8))
			_anchors.append(Vector3(sc.x, height, sc.y))
		else:
			var pair := _rng.randf() < 0.4
			var height := _rng.randf_range(18.0, 28.0)
			_column(cand, -2.0, height, 1.8, true)
			_feet.append(Vector3(cand.x, cand.y, 2.7))
			if pair:
				var off := Vector2.from_angle(_rng.randf() * TAU) * 11.0
				var c2 := cand + off
				if _free(c2.x, c2.y, 2.0, route):
					_column(c2, -2.0, height, 1.8, true)
					_feet.append(Vector3(c2.x, c2.y, 2.7))
					var mid := (cand + c2) * 0.5
					_box("s0", Vector3(mid.x, height + 2.0, mid.y), Vector3(3.0, 1.6, 15.0),
						{"yaw": atan2(off.x, off.y), "top": "s2"})


# ------------------------------------------------------------------ backdrop

func _build_far() -> void:
	# No collision out here; colours pre-mixed toward the dusk haze (not far: the Style haze
	# stacks on top, and a vista must not go white).
	for i in 15:
		var a := TAU * i / 15.0 + _rng.randf_range(-0.15, 0.15)
		var r := _rng.randf_range(330.0, 470.0)
		var c := Vector2(cos(a), sin(a)) * r
		if absf(c.y - AQ_Z) < 40.0:
			continue
		var rad := _rng.randf_range(9.0, 26.0)
		var prof: Array = [P_SPIRE, P_HOODOO, P_STACK][i % 3]
		_rock(_blob(c, rad, rad * _rng.randf_range(0.7, 1.0), _rng.randf() * TAU, 8, 0.12),
			-3.0, _rng.randf_range(30.0, 85.0), prof, rad * 0.7, {"far": 1, "pal": "k", "wob": 0.0})
	for i in 14:
		var a := TAU * i / 14.0 + _rng.randf_range(-0.2, 0.2)
		var r := _rng.randf_range(560.0, 820.0)
		var c := Vector2(cos(a), sin(a)) * r
		if c.y < -420.0 and absf(c.x + 40.0) < 260.0:
			continue
		var rad := _rng.randf_range(50.0, 120.0)
		_rock(_blob(c, rad, rad * _rng.randf_range(0.35, 0.6), a + PI * 0.5, 9, 0.12),
			-3.0, _rng.randf_range(18.0, 46.0), P_MESA, rad * 0.5, {"far": 2, "pal": "k", "wob": 0.0})
	# The drowned citadel, due north behind the Beacon: the one shape you can see from everywhere.
	_rock(_blob(Vector2(-60, -700), 190.0, 110.0, 0.1, 10, 0.08), -3.0, 70.0, P_MESA, 60.0, {"far": 2, "pal": "k", "wob": 0.0})
	_rock(_rect(Vector2(-90, -700), 46.0, 40.0, 0.1), 60.0, 150.0, P_TOWER, 30.0, {"far": 2, "pal": "s", "wob": 0.0})
	_rock(_ngon(Vector2(-20, -690), 22.0, 8), 60.0, 245.0, P_LH, 22.0, {"far": 2, "pal": "s", "wob": 0.0})
	_rock(_ngon(Vector2(-150, -705), 16.0, 8), 60.0, 190.0, P_LH, 16.0, {"far": 2, "pal": "s", "wob": 0.0})
	_rock(_rect(Vector2(40, -705), 30.0, 26.0, -0.1), 60.0, 112.0, P_TOWER, 20.0, {"far": 2, "pal": "s", "wob": 0.0})


# ------------------------------------------------------------------ the water sheet

func _build_water() -> void:
	var n := 150
	var cell := 4.0
	var w := n + 1
	var half := n * cell * 0.5
	var sh := PackedFloat32Array()
	sh.resize(w * w)
	for iz in w:
		for ix in w:
			sh[iz * w + ix] = smoothstep(-1.2, 0.05, _h(ix * cell - half, iz * cell - half))
	var reach := 15.0
	for f in _feet:
		var x0 := maxi(int((f.x - f.z - reach + half) / cell), 0)
		var x1 := mini(int((f.x + f.z + reach + half) / cell) + 1, n)
		var z0 := maxi(int((f.y - f.z - reach + half) / cell), 0)
		var z1 := mini(int((f.y + f.z + reach + half) / cell) + 1, n)
		for iz in range(z0, z1 + 1):
			for ix in range(x0, x1 + 1):
				var d := Vector2(ix * cell - half - f.x, iz * cell - half - f.y).length()
				var v := clampf(1.0 - (d - f.z * 0.72) / reach, 0.0, 1.0)
				if v > sh[iz * w + ix]:
					sh[iz * w + ix] = v
	var vs := PackedVector3Array()
	var ns := PackedVector3Array()
	var cs := PackedColorArray()
	for iz in n:
		for ix in n:
			var idx := [iz * w + ix, iz * w + ix + 1, (iz + 1) * w + ix + 1, (iz + 1) * w + ix]
			var ps := [Vector3(ix * cell - half, 0, iz * cell - half), Vector3((ix + 1) * cell - half, 0, iz * cell - half),
				Vector3((ix + 1) * cell - half, 0, (iz + 1) * cell - half), Vector3(ix * cell - half, 0, (iz + 1) * cell - half)]
			for k in [0, 1, 2, 0, 2, 3]:
				vs.append(ps[k])
				ns.append(Vector3.UP)
				cs.append(Color(sh[idx[k]], 0, 0))
	var o := 3000.0
	for q in [[-o, -o, o, -half], [-o, half, o, o], [-o, -half, -half, half], [half, -half, o, half]]:
		var ps2 := [Vector3(q[0], 0, q[1]), Vector3(q[2], 0, q[1]), Vector3(q[2], 0, q[3]), Vector3(q[0], 0, q[3])]
		for k in [0, 1, 2, 0, 2, 3]:
			vs.append(ps2[k])
			ns.append(Vector3.UP)
			cs.append(Color(0, 0, 0))
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = vs
	arr[Mesh.ARRAY_NORMAL] = ns
	arr[Mesh.ARRAY_COLOR] = cs
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://scripts/world/duskwater/water.gdshader")
	mat.set_shader_parameter("sun_dir", SUN_DIR.normalized())
	var mi := MeshInstance3D.new()
	mi.name = "Water"
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


# ------------------------------------------------------------------ props (MultiMesh, no collision)

func _scatter_props() -> void:
	for i in 700:
		var x := _rng.randf_range(-148.0, 148.0)
		var z := _rng.randf_range(-148.0, 148.0)
		var h := _h(x, z)
		if h < 1.0:
			continue
		if Vector2(x, z).distance_to(TEMPLE) < 26.0 or Vector2(x, z).distance_to(LIGHT) < 13.0:
			continue
		_tufts.append(Vector3(x, h, z))
	for isl in [ISLES[3], ISLES[5]]:
		for i in 4:
			var a: float = TAU * i / 4.0 + isl[0]
			_cypress.append(Vector3(isl[0] + cos(a) * isl[2] * 0.3, 0.0, isl[1] + sin(a) * isl[2] * 0.3))
	for f in _feet:
		if f.z > 12.0:
			continue
		for i in int(clampf(f.z * 0.8, 2.0, 7.0)):
			var a := _rng.randf() * TAU
			var d: float = f.z * _rng.randf_range(0.8, 1.15)
			var p := Vector3(f.x + cos(a) * d, 0.0, f.y + sin(a) * d)
			if p.x * p.x + p.z * p.z < 26.0 * 26.0:
				continue
			p.y = _hc(p.x, p.z)
			_boulders.append(p)

	# cypress: a tall dark flame of a tree
	var cb := Buf.new()
	var sides := 7
	var prof := [[0.0, 0.25], [1.2, 0.3], [1.3, 1.25], [4.0, 1.45], [8.0, 0.95], [11.5, 0.0]]
	for i in prof.size() - 1:
		for k in sides:
			var a0 := TAU * k / sides
			var a1 := TAU * (k + 1) / sides
			var p00 := Vector3(cos(a0) * prof[i][1], prof[i][0], sin(a0) * prof[i][1])
			var p01 := Vector3(cos(a1) * prof[i][1], prof[i][0], sin(a1) * prof[i][1])
			var p10 := Vector3(cos(a0) * prof[i + 1][1], prof[i + 1][0], sin(a0) * prof[i + 1][1])
			var p11 := Vector3(cos(a1) * prof[i + 1][1], prof[i + 1][0], sin(a1) * prof[i + 1][1])
			var out := Vector3(cos((a0 + a1) * 0.5), (prof[i][1] - prof[i + 1][1]) * 0.5, sin((a0 + a1) * 0.5))
			_emit(cb, p00, p01, p11, out, false)
			_emit(cb, p00, p11, p10, out, false)
	var xf: Array = []
	var xf2: Array = []
	for p in _cypress:
		var y := _hc(p.x, p.z)
		if y < 0.6:
			continue
		var s := _rng.randf_range(0.8, 1.35)
		var t := Transform3D(Basis().rotated(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s * _rng.randf_range(0.9, 1.2), s)),
			Vector3(p.x, y - 0.2, p.z))
		(xf if _rng.randf() < 0.6 else xf2).append(t)
	_multimesh("Cypress", _mesh_of(cb), Style.wash(PAL["cypress"]), xf, true)
	_multimesh("CypressLight", _mesh_of(cb), Style.wash(PAL["cypress_l"]), xf2, true)

	var rock := SphereMesh.new()
	rock.radius = 0.5
	rock.height = 0.8
	rock.radial_segments = 6
	rock.rings = 2
	xf = []
	xf2 = []
	for p in _boulders:
		var s := _rng.randf_range(0.6, 2.0)
		var b := Basis().rotated(Vector3.UP, _rng.randf() * TAU).rotated(Vector3.RIGHT, _rng.randf_range(-0.3, 0.3))
		b = b.scaled(Vector3(s * _rng.randf_range(0.8, 1.4), s * 0.75, s))
		(xf if _rng.randf() < 0.55 else xf2).append(Transform3D(b, p + Vector3.UP * 0.05 * s))
	_multimesh("Rubble", rock, Style.wash(PAL["s2"]), xf)
	_multimesh("RubbleDark", rock, Style.wash(PAL["k1"]), xf2)

	xf = []
	for p in _tufts:
		for j in _rng.randi_range(1, 3):
			var s := _rng.randf_range(0.8, 1.8)
			var o := Vector3(_rng.randf_range(-0.7, 0.7), 0, _rng.randf_range(-0.7, 0.7))
			xf.append(Transform3D(Basis().rotated(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s, s)), p + o))
	_multimesh("Tufts", _tuft_mesh(), Style.wash(PAL["cypress_l"]), xf)

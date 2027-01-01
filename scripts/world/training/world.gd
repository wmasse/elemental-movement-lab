extends "res://scripts/world/cloudrest/world.gd"
## The training map, "The Practice Court": a quiet courtyard on a few stone terraces above the
## clouds, early in the morning. Only the tutorials use it (scripts/tutorial/); it is not in the
## map lists. Small parts (lanterns, pines, flags, far peaks, cloud sea) come from Cloudrest.
##
## One walk, one idea per space; the same space fits every hero's way of crossing it
## (x = east, z = south; you start at the south end facing north, -Z):
##   Avenue  (0, 64) y 6     a slope to slide down, then a 5 m channel to leap (1.6 m deep: no harm)
##   Yard    (0, 3) y 0      28 x 42, a tall gate frame across it to swing from
##   Step    z -17           wall up to the Ledge, y 5.5: a pillar ride, a rocket jump, a geyser
##   Ledge   (0, -27) y 5.5
##   High    (1, -49) y 14   8.5 m above the Ledge: too high for a pillar ride, right for a throw
##   Gap     x 16 .. 30      14 m of nothing with a gate frame standing in it; the far side is lower
##   Far     (45, -50) y 12  then a 9 m drop: a place to slam from
##   Lane    (45, -11) y 3   55 m straight, striped every 5 m; ends at a 5.5 m wall
##   Court   (45, 32) y 8.5  a round floor where the tutorial sets down something another hero built
##   Line    five rings from the Court across a gap, through the Yard and the moon gate
##   Circle  (-52, 4) y 0    68 m of raked sand under open sky, with the bell at the far side
##
## The tutorial asks:  station(name) -> {pos, look, r}   prop_spot()   line_points()   fall_y()

const FALL_Y := -14.0              # lower than this and you are put back at your station
const CIRCLE := Vector2(-52, 4)
const CIRCLE_R := 34.0
const COURT := Vector2(45, 32)
const DEEP := -60.0                # the terraces' feet, far down in the cloud

const P_LEAVES := [[0.0, 0.55], [0.2, 0.92], [0.45, 1.0], [0.7, 0.86], [0.88, 0.62], [1.0, 0.36]]
const P_TERRACE := [[0.0, 1.5], [0.3, 1.2], [0.5, 1.0], [1.0, 1.0]]

## name: [where you stand, what you look at, how far off still counts as being there]
const STATIONS := {
	"avenue": [Vector3(0, 6, 67), Vector3(0, 3, 30), 16.0],
	"yard": [Vector3(0, 0, 16), Vector3(0, 3, -17), 14.0],
	"step": [Vector3(0, 0, -13.5), Vector3(0, 1, -30), 14.0],
	"ledge": [Vector3(0, 5.5, -33.5), Vector3(0, 7, -50), 12.0],
	"ledge_back": [Vector3(0, 5.5, -22), Vector3(0, 12, -38), 12.0],
	"high": [Vector3(6, 14, -50), Vector3(45, 20, -50), 12.0],
	"far": [Vector3(45, 12, -47), Vector3(45, 9, -20), 12.0],
	"lane": [Vector3(45, 3, -33), Vector3(45, 3.5, 10), 14.0],
	"lane_end": [Vector3(45, 3, 10), Vector3(45, 4, 30), 12.0],
	"court": [Vector3(45, 8.5, 20), Vector3(45, 8.5, 34), 15.0],
	"line": [Vector3(42, 8.5, 29), Vector3(21.5, 10, 20), 14.0],
	"circle": [Vector3(-40, 0, 4), Vector3(-80, 3, 4), 26.0],
}


func spawn_point() -> Vector3:
	return STATIONS["yard"][0] + Vector3.UP


func course_points() -> Array:
	return []


func course_is_loop() -> bool:
	return false


func station(which: String) -> Dictionary:
	var s: Array = STATIONS.get(which, STATIONS["yard"])
	return {"pos": s[0], "look": s[1], "r": s[2]}


## Where the tutorial puts the piece another element is supposed to have built.
func prop_spot() -> Vector3:
	return Vector3(COURT.x, 8.5, COURT.y)


## The closing run: ring centres, in order.
func line_points() -> Array:
	return [Vector3(21.5, 10.8, 21), Vector3(3, 3.9, 9), Vector3(-15, 3.9, 4), Vector3(-36, 6.8, 4), Vector3(-62, 3.9, 4)]


func fall_y() -> float:
	return FALL_Y


func _h(_x: float, _z: float) -> float:
	return -82.0


func _ready() -> void:
	var t0 := Time.get_ticks_msec()
	_rng.seed = 20270101
	_noise.seed = 5
	HAZE = Color(0.95, 0.86, 0.80)
	FAR_MIX = [0.0, 0.2, 0.34]
	PAL = {
		"pave": Color(0.86, 0.79, 0.70), "pave_d": Color(0.74, 0.66, 0.60), "sand": Color(0.95, 0.88, 0.76),
		"rake": Color(0.84, 0.75, 0.64), "moss": Color(0.55, 0.62, 0.42),
		"inlay": Color(0.62, 0.53, 0.52), "inlay_l": Color(0.97, 0.92, 0.82),
		# terrace stone: dusty rose, cream, plum
		"r0": Color(0.76, 0.64, 0.60), "r1": Color(0.63, 0.51, 0.52), "r2": Color(0.86, 0.77, 0.69),
		"r3": Color(0.49, 0.40, 0.47), "r4": Color(0.71, 0.62, 0.55), "rcap": Color(0.86, 0.79, 0.70),
		# plaster walls with a dark window band and a teal one
		"w0": Color(0.96, 0.92, 0.84), "w1": Color(0.24, 0.44, 0.46), "w2": Color(0.28, 0.23, 0.30),
		"wcap": Color(0.84, 0.77, 0.69),
		"p0": Color(0.66, 0.60, 0.70), "p1": Color(0.57, 0.52, 0.66), "p2": Color(0.99, 0.95, 0.92), "pcap": Color(0.99, 0.95, 0.92),
		# the maples
		"l0": Color(0.72, 0.28, 0.24), "l1": Color(0.84, 0.39, 0.27), "lcap": Color(0.91, 0.52, 0.32),
		"pine": Color(0.22, 0.38, 0.36), "pine_l": Color(0.30, 0.46, 0.38),
		"bark": Color(0.42, 0.32, 0.34), "wood": Color(0.66, 0.50, 0.40),
		"roof": Color(0.22, 0.40, 0.43), "lacquer": Color(0.74, 0.30, 0.25), "gold": Color(0.87, 0.68, 0.32),
		"bronze": Color(0.52, 0.47, 0.36), "glow": Color(1.0, 0.87, 0.56),
		"stone": Color(0.78, 0.72, 0.68), "stone_d": Color(0.57, 0.51, 0.55), "rope": Color(0.38, 0.30, 0.32),
		"stream": Color(0.52, 0.76, 0.77),
		"flag0": Color(0.84, 0.46, 0.26), "flag1": Color(0.47, 0.78, 0.86), "flag2": Color(0.68, 0.60, 0.88),
		"flag3": Color(0.90, 0.36, 0.32), "flag4": Color(0.26, 0.44, 0.78),
		"cloud": Color(1.0, 0.95, 0.91),
	}
	MATS["glow"] = Style.wash(PAL["glow"], 1.0, 1.0)
	for i in 5:
		MATS["flag%d" % i] = Style.wash_ex(PAL["flag%d" % i], {"double_sided": true})
	_add_bands("r", [3.4, 0.9, 2.6, 4.4, 1.0, 2.2, 3.8], [0, 3, 2, 1, 3, 4, 2], [0.0, 0.3, 0.35, 0.0, 0.2], -80.0)
	_add_bands("w", [2.6, 0.9, 1.5, 1.4], [0, 2, 0, 1], [0.0, -0.14, 0.22], 0.0)
	_add_bands("l", [1.5, 1.3], [0, 1], [0.0, 0.3], -20.0)
	_add_bands("p", [16.0, 6.0, 22.0, 8.0, 400.0], [0, 1, 0, 1, 2], [0.0, 0.0, 0.0], -80.0, 300.0)

	var sun := Vector3(0.62, 0.55, 0.42)
	_env({
		"sky": "res://scripts/world/cloudrest/sky.gdshader",
		"sky_params": {"horizon_col": Color(0.99, 0.87, 0.76), "zenith_col": Color(0.42, 0.60, 0.72),
			"ground_col": Color(0.98, 0.90, 0.85), "cloud_col": Color(1.0, 0.97, 0.94), "sun_col": Color(1.0, 0.95, 0.80)},
		"sun_dir": sun, "sun_color": Color(1.0, 0.95, 0.86), "sun_energy": 1.0, "shadow_dist": 220.0,
		"ambient": Color(0.84, 0.77, 0.86),
		"haze_horizon": Color(0.98, 0.88, 0.80), "haze_zenith": Color(0.42, 0.60, 0.72), "haze": [0.0009, 90.0, 0.5],
		"shadow_tint": Color(0.68, 0.64, 0.86),
	})
	_build_avenue()
	_build_yard()
	_build_heights()
	_build_lane()
	_build_pool_court()
	_build_circle()
	_build_edges()
	_build_far()
	_build_clouds()
	_scatter()

	_commit("decal", false)
	_commit("rock", true)
	_commit("veg", true)
	_commit("far", false)
	_body("Rocks", _col_rock)
	var mist := get_node_or_null("CloudSea") as MeshInstance3D
	if mist != null:
		var m: ShaderMaterial = mist.material_override
		m.set_shader_parameter("lit_col", Color(1.0, 0.96, 0.92))
		m.set_shader_parameter("mid_col", Color(0.97, 0.88, 0.85))
		m.set_shader_parameter("shade_col", Color(0.84, 0.77, 0.86))
	print("Practice Court built in ", Time.get_ticks_msec() - t0, " ms: ", _col_rock.size() / 3, " rock tris")


# ------------------------------------------------------------------ parts

## A flat-topped terrace: x0..x1, z0..z1, top at y.
func _terrace(x0: float, x1: float, z0: float, z1: float, y: float, cap := "pave") -> void:
	_rock(_rect(Vector2((x0 + x1) * 0.5, (z0 + z1) * 0.5), (x1 - x0) * 0.5, (z1 - z0) * 0.5), DEEP, y, P_TERRACE, 9.0,
		{"ledge": 0.5, "cap": cap, "plat": true, "wob": y})


## A flat stripe on the floor from a to b.
func _stripe(key: String, a: Vector3, b: Vector3, width: float) -> void:
	var s := (b - a).cross(Vector3.UP).normalized() * width * 0.5
	var u := Vector3.UP * 0.05
	_quad(_buf("decal", key), a - s + u, a + s + u, b + s + u, b - s + u, Vector3.UP, false)


## The mark on the floor where a lesson starts.
func _mark(which: String) -> void:
	var s: Vector3 = STATIONS[which][0]
	var c := Vector2(s.x, s.z)
	_flat_ring("inlay_l", 1.5, 2.3, s.y + 0.06, 32, c)
	_flat_ring("inlay", 2.3, 2.5, s.y + 0.06, 32, c)
	_flat_ring("inlay", 1.35, 1.5, s.y + 0.06, 32, c)


## Plaster garden wall with a tiled coping.
func _wall_run(a: Vector3, b: Vector3, height: float, thick := 0.7) -> void:
	var d := b - a
	var n := d.length()
	var yaw := atan2(-d.z, d.x)
	var c := (a + b) * 0.5
	_box("stone_d", c + Vector3.UP * 0.2, Vector3(n, 0.5, thick + 0.25), {"yaw": yaw})
	_box("w0", c + Vector3.UP * height * 0.5, Vector3(n, height, thick), {"yaw": yaw})
	_box("roof", c + Vector3.UP * (height + 0.12), Vector3(n + 0.4, 0.3, thick + 0.7), {"yaw": yaw})
	_box("roof", c + Vector3.UP * (height + 0.38), Vector3(n + 0.2, 0.28, thick * 0.6), {"yaw": yaw})


## Low stone kerb along an outer edge: shows the brink without hiding the view.
func _kerb(a: Vector3, b: Vector3) -> void:
	var d := b - a
	var yaw := atan2(-d.z, d.x)
	_box("stone", (a + b) * 0.5 + Vector3.UP * 0.35, Vector3(d.length(), 0.3, 0.55), {"yaw": yaw})
	var n := maxi(int(d.length() / 5.0), 1)
	for i in n + 1:
		_box("stone_d", a.lerp(b, float(i) / n) + Vector3.UP * 0.35, Vector3(0.7, 1.0, 0.7), {"yaw": yaw})


## Lacquered gate frame: two posts, two beams. Tall ones are what the tendril holds on to.
func _frame(a: Vector3, b: Vector3, height: float, s := 1.0) -> void:
	var d := b - a
	d.y = 0.0
	var yaw := atan2(-d.z, d.x)
	var n := d.length()
	for p: Vector3 in [a, b]:
		_lathe("stone_d", p - Vector3.UP * 0.3, [[0.0, 1.5 * s], [1.3 * s, 1.25 * s]], 8)
		_lathe("lacquer", p, [[0.0, 0.85 * s], [height, 0.65 * s]], 8)
		_feet.append(Vector3(p.x, p.z, 1.6 * s))
	var c := (a + b) * 0.5
	c.y = maxf(a.y, b.y)
	_box("lacquer", c + Vector3.UP * height * 0.84, Vector3(n + 1.5 * s, 0.9 * s, 0.7 * s), {"yaw": yaw})
	_box("lacquer", c + Vector3.UP * (height - 0.2 * s), Vector3(n + 5.0 * s, 1.0 * s, 1.1 * s), {"yaw": yaw})
	_box("roof", c + Vector3.UP * (height + 0.55 * s), Vector3(n + 6.6 * s, 0.55 * s, 2.0 * s), {"yaw": yaw})
	_box("gold", c + Vector3.UP * height * 0.92, Vector3(1.6 * s, 1.5 * s, 0.9 * s), {"yaw": yaw, "collide": false})
	_anchors.append(c + Vector3.UP * height)


## A pole with a swallow-tailed banner in one hero's colour.
func _banner(p: Vector3, flag: int, side: Vector3, height := 7.5) -> void:
	_lathe("stone_d", p - Vector3.UP * 0.2, [[0.0, 0.8], [0.7, 0.6]], 6)
	_lathe("bark", p, [[0.0, 0.2], [height, 0.14]], 6)
	_lathe("gold", p + Vector3.UP * height, [[0.0, 0.3], [0.5, 0.0]], 6, {"collide": false})
	var t := p + Vector3.UP * (height - 0.4)
	_box("bark", t + side * 0.9, Vector3(0.14, 0.14, 2.0) if absf(side.z) > 0.5 else Vector3(2.0, 0.14, 0.14), {"collide": false})
	var buf := _buf("veg", "flag%d" % flag)
	var out := side.cross(Vector3.UP)
	var a := t + side * 0.25
	var b := t + side * 1.75
	var dn := Vector3.DOWN
	_quad(buf, a, b, b + dn * 3.4, a + dn * 3.4, out, false)
	_emit(buf, a + dn * 3.4, (a + b) * 0.5 + dn * 3.4, a + dn * 4.4, out, false)
	_emit(buf, b + dn * 3.4, (a + b) * 0.5 + dn * 3.4, b + dn * 4.4, out, false)
	var band := _buf("veg", "flag_band")
	_quad(band, a + dn * 0.5 + out * 0.02, b + dn * 0.5 + out * 0.02, b + dn * 0.9 + out * 0.02, a + dn * 0.9 + out * 0.02, out, false)
	_quad(band, a + dn * 0.5 - out * 0.02, b + dn * 0.5 - out * 0.02, b + dn * 0.9 - out * 0.02, a + dn * 0.9 - out * 0.02, -out, false)


## Maple: short trunk, three rounded clouds of red leaves.
func _maple(x: float, y: float, z: float, height: float, crown: float) -> void:
	var base := Vector3(x, y - 0.3, z)
	var lean := Vector2.from_angle(_rng.randf() * TAU) * crown * 0.3
	_lathe("moss", base, [[0.0, 2.1], [0.55, 1.5], [0.6, 0.0]], 9, {"collide": false})
	_tube([base, base + Vector3(lean.x * 0.2, height * 0.4, lean.y * 0.2), base + Vector3(lean.x, height * 0.75, lean.y)],
		[0.62, 0.42, 0.25], 7, Vector3.RIGHT, {"key": "bark", "rough": 0.1})
	var n := 0
	for q in [[1.0, 0.50, 1.0, 1.0], [-1.5, 0.40, 0.74, 0.66], [0.3, 0.78, 1.22, 0.62]]:    # lean, from, to, size
		var side := Vector2(-lean.y, lean.x) * (0.5 if n == 1 else 0.0)
		var r: float = crown * q[3]
		_rock(_blob(Vector2(x, z) + lean * q[0] + side, r, r * 0.86, _rng.randf() * TAU, 11, 0.1), y + height * q[1], y + height * q[2],
			P_LEAVES, r * 0.95, {"pal": "l", "ledge": 0.5, "group": "veg", "cap": "lcap", "wob": y + height * q[1]})
		n += 1
	_feet.append(Vector3(x, z, 1.6))


## Hipped roof with turned-up eaves over a rectangle.
func _hip_roof(c: Vector3, hx: float, hz: float, rise: float) -> void:
	var ring := func(k: float, y: float, lift: float) -> Array:
		var out: Array = []
		for q in [Vector2(-1, -1), Vector2(0, -1), Vector2(1, -1), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1), Vector2(-1, 1), Vector2(-1, 0)]:
			var corner: bool = q.x != 0.0 and q.y != 0.0
			var inset := (1.0 - k) * hz
			out.append(c + Vector3(q.x * (hx - inset), y + (lift if corner else 0.0), q.y * (hz - inset)))
		return out
	var rings := [ring.call(1.0, 0.0, 0.9), ring.call(1.0, 0.45, 0.9), ring.call(0.6, rise * 0.45, 0.2), ring.call(0.06, rise, 0.0)]
	var buf := _buf("rock", "roof")
	for i in rings.size() - 1:
		for k in 8:
			var k2 := (k + 1) % 8
			var mid: Vector3 = (rings[i][k] + rings[i][k2]) * 0.5
			var out := mid - c
			out.y = 6.0 if i > 0 else 0.0
			_emit(buf, rings[i][k], rings[i][k2], rings[i + 1][k2], out, true)
			_emit(buf, rings[i][k], rings[i + 1][k2], rings[i + 1][k], out, true)
	var under := _buf("rock", "lacquer")
	for k in 8:
		_emit(under, c, rings[0][k], rings[0][(k + 1) % 8], Vector3.DOWN, true)
		_emit(buf, c + Vector3.UP * rise, rings[3][k], rings[3][(k + 1) % 8], Vector3.UP, true)
	_box("gold", c + Vector3.UP * (rise + 0.2), Vector3((hx - hz) * 2.0 + 1.5, 0.5, 0.5))


# ------------------------------------------------------------------ the spaces

func _build_avenue() -> void:
	PAL["flag_band"] = Color(0.98, 0.94, 0.84)
	MATS["flag_band"] = Style.wash_ex(PAL["flag_band"], {"double_sided": true})
	_terrace(-8, 8, 56, 74, 6.0)
	_terrace(-8, 8, 29, 57, 0.0)
	_terrace(-8, 8, 22, 30, -1.6, "stone_d")
	# the slope: long flat treads, drawn only, so it is smooth to slide on
	_slab("stone", Vector3(0, 6.0, 57), Vector3(0, 0.0, 35), 11.0, 5.0, {"top": "pave"})
	_steps(Vector3(0, 6.0, 57), Vector3(0, 0.0, 35), 9.6)
	for sg in [-1.0, 1.0]:
		_slab("stone_d", Vector3(sg * 5.9, 6.5, 57), Vector3(sg * 5.9, 0.5, 35), 0.9, 6.0)
		_kerb(Vector3(sg * 7.4, 6, 57.5), Vector3(sg * 7.4, 6, 73.4))
		_lantern_at(Vector3(sg * 6.2, 6, 60), 0.42)
		_lantern_at(Vector3(sg * 6.3, 0, 31.5), 0.36)
	_kerb(Vector3(-7.4, 6, 73.4), Vector3(7.4, 6, 73.4))
	# the channel: wet stones at the bottom
	_stripe("stream", Vector3(-7.4, -1.6, 26.5), Vector3(7.4, -1.6, 26.5), 4.4)
	_stripe("inlay_l", Vector3(-7, 0, 30.4), Vector3(7, 0, 30.4), 0.8)
	_stripe("inlay_l", Vector3(-7, 0, 23.2), Vector3(7, 0, 23.2), 0.8)
	_mark("avenue")
	_maple(0, 6, 78, 11.0, 6.0)
	_rock(_blob(Vector2(0, 79), 7, 6, 0.0, 9, 0.1), DEEP, 6.0, P_TERRACE, 6.0, {"ledge": 0.5, "cap": "moss", "plat": true})


func _build_yard() -> void:
	_terrace(-14, 14, -19, 24, 0.0)
	# big paving slabs
	for i in range(1, 7):
		_stripe("pave_d", Vector3(-13.4, 0, -17 + i * 6), Vector3(13.4, 0, -17 + i * 6), 0.16)
	for x: float in [-7.0, 7.0]:
		_stripe("pave_d", Vector3(x, 0, -17), Vector3(x, 0, 23.5), 0.16)
	_stripe("inlay_l", Vector3(0, 0, 21.5), Vector3(0, 0, -16.5), 2.2)
	_mark("yard")
	_mark("step")
	_frame(Vector3(-12, 0, -3), Vector3(12, 0, -3), 16.0)
	# the south wall either side of the channel, the east side open where the Line comes in
	_wall_run(Vector3(-13.6, 0, 23.4), Vector3(-8.2, 0, 23.4), 2.6)
	_wall_run(Vector3(8.2, 0, 23.4), Vector3(13.6, 0, 23.4), 2.6)
	_kerb(Vector3(13.4, 0, -16.5), Vector3(13.4, 0, 2.5))
	_moon_gate(-14.4, 4.0, 0.0)
	_wall_run(Vector3(-14.4, 0, -17.0), Vector3(-14.4, 0, -3.4), 2.6)
	_wall_run(Vector3(-14.4, 0, 11.4), Vector3(-14.4, 0, 23.4), 2.6)
	# five banners, one for each of them
	for i in 5:
		_banner(Vector3(-13.0, 0, -14.5 + 2.9 * i) if i < 4 else Vector3(-13.0, 0, 13.4), i, Vector3(0, 0, 1))
	_maple(-10.4, 0, 19.0, 9.0, 4.6)
	_lantern_at(Vector3(10.5, 0, 20.5), 0.4)
	_post(Vector3(10.6, 0, -9))
	_post(Vector3(10.6, 0, -12.5))
	_post(Vector3(8.2, 0, -14.6))


## A garden gate with a round opening, across x. `z` is the middle of the opening.
func _moon_gate(x: float, z: float, y: float) -> void:
	var r := 4.35
	var cy := y + 3.9
	var half := 7.3
	var top := y + 9.6
	var t := 0.6
	var n := 40
	var buf := _buf("rock", "w0")
	var rim := _buf("rock", "stone_d")
	for i in n:
		var a0 := TAU * i / n
		var a1 := TAU * (i + 1) / n
		var d0 := Vector2(cos(a0), sin(a0))
		var d1 := Vector2(cos(a1), sin(a1))
		var ring: Array = []
		for d: Vector2 in [d0, d1]:
			var inner := Vector2(z + d.x * r, maxf(cy + d.y * r, y - 0.3))
			# out along the same direction to the edge of the panel
			var k := minf(half / maxf(absf(d.x), 0.001), (top - cy if d.y > 0.0 else cy - y + 0.3) / maxf(absf(d.y), 0.001))
			ring.append([inner, Vector2(z, cy) + d * k, Vector2(z + d.x * (r + 0.55), maxf(cy + d.y * (r + 0.55), y - 0.3))])
		for sx in [-1.0, 1.0]:
			var o := Vector3(sx, 0, 0)
			_quad(buf, _yz(x + sx * t, ring[0][0]), _yz(x + sx * t, ring[1][0]), _yz(x + sx * t, ring[1][1]), _yz(x + sx * t, ring[0][1]), o, true)
			_quad(rim, _yz(x + sx * (t + 0.12), ring[0][0]), _yz(x + sx * (t + 0.12), ring[1][0]), _yz(x + sx * (t + 0.12), ring[1][2]),
				_yz(x + sx * (t + 0.12), ring[0][2]), o, false)
		_quad(rim, _yz(x - t - 0.12, ring[0][0]), _yz(x + t + 0.12, ring[0][0]), _yz(x + t + 0.12, ring[1][0]), _yz(x - t - 0.12, ring[1][0]),
			Vector3(0, -(d0.y + d1.y), -(d0.x + d1.x)), true)
	for sz in [-1.0, 1.0]:
		_box("stone_d", Vector3(x, (top + y) * 0.5, z + sz * (half + 0.3)), Vector3(t * 2.0 + 0.5, top - y, 0.8))
	_box("lacquer", Vector3(x, top + 0.25, z), Vector3(t * 2.0 + 0.9, 0.5, half * 2.0 + 2.0))
	_box("roof", Vector3(x, top + 0.75, z), Vector3(t * 2.0 + 2.6, 0.5, half * 2.0 + 3.6))
	_box("roof", Vector3(x, top + 1.2, z), Vector3(t * 2.0 + 1.0, 0.45, half * 2.0 + 2.4))
	_box("gold", Vector3(x, top + 1.55, z), Vector3(0.5, 0.3, half * 2.0 + 2.6))
	_anchors.append(Vector3(x, top, z))
	_feet.append(Vector3(x, z - half, 1.5))
	_feet.append(Vector3(x, z + half, 1.5))


func _yz(x: float, p: Vector2) -> Vector3:
	return Vector3(x, p.y, p.x)


## Straw-wrapped practice post.
func _post(p: Vector3) -> void:
	_lathe("bark", p, [[0.0, 0.24], [2.3, 0.2]], 7)
	_lathe("sand", p + Vector3.UP * 0.8, [[0.0, 0.42], [1.0, 0.42]], 8)
	for y in [0.95, 1.3, 1.65]:
		_lathe("rope", p + Vector3.UP * y, [[0.0, 0.45], [0.1, 0.45]], 8, {"collide": false})
	_feet.append(Vector3(p.x, p.z, 0.5))


func _build_heights() -> void:
	_terrace(-14, 14, -40, -18, 5.5, "moss")
	_stripe("pave", Vector3(0, 5.49, -18.3), Vector3(0, 5.49, -38.5), 9.0)
	_stripe("pave", Vector3(-13.6, 5.49, -20.2), Vector3(13.6, 5.49, -20.2), 3.6)
	_terrace(-14, 16, -62, -38, 14.0)
	for x: float in [-4.5, 4.5]:
		_stripe("inlay", Vector3(x, 5.5, -38.0), Vector3(x, 5.5, -22.0), 0.2)
	_stripe("inlay_l", Vector3(-13, 5.5, -19.0), Vector3(13, 5.5, -19.0), 0.7)
	_stripe("inlay_l", Vector3(-13, 14, -39.0), Vector3(13, 14, -39.0), 0.7)
	_stripe("inlay_l", Vector3(15.0, 14, -61), Vector3(15.0, 14, -39), 0.7)
	_mark("ledge")
	_mark("high")
	_kerb(Vector3(-13.4, 5.5, -37), Vector3(-13.4, 5.5, -19.5))
	_kerb(Vector3(-13.4, 14, -61), Vector3(-13.4, 14, -39.5))
	_maple(-10.0, 5.5, -33.5, 8.0, 4.2)
	_lantern_at(Vector3(11.5, 5.5, -34), 0.4)
	_lantern_at(Vector3(13.2, 14, -42), 0.36)
	_lantern_at(Vector3(13.2, 14, -58), 0.36)
	# the practice hall behind it all: what you look at from the first step
	_terrace(-22, 20, -92, -61, 14.0)
	_box("stone_d", Vector3(-1, 14.6, -76), Vector3(34, 1.2, 20))
	_box("w0", Vector3(-1, 19.2, -76), Vector3(28, 8.0, 14))
	_box("w2", Vector3(-1, 18.0, -76), Vector3(28.3, 3.6, 14.3), {"collide": false})
	for i in 8:
		var px := -15.4 + i * (28.8 / 7.0)
		_lathe("lacquer", Vector3(px, 15.2, -67.4), [[0.0, 0.5], [8.0, 0.42]], 8)
		_box("w0", Vector3(px + 2.06, 18.0, -69.0), Vector3(0.5, 3.6, 0.3), {"collide": false})
	_box("lacquer", Vector3(-1, 23.4, -76), Vector3(33, 0.8, 18.6))
	_hip_roof(Vector3(-1, 23.8, -76), 20.0, 12.5, 7.0)
	_box("w0", Vector3(-1, 30.6, -76), Vector3(13, 4.4, 6.0))
	_box("w1", Vector3(-1, 31.2, -76), Vector3(13.2, 1.3, 6.2), {"collide": false})
	_hip_roof(Vector3(-1, 32.6, -76), 10.0, 6.6, 5.0)
	_anchors.append(Vector3(-1, 30, -76))
	_lantern_at(Vector3(-10, 14, -64), 0.5)
	_lantern_at(Vector3(8, 14, -64), 0.5)
	# the gap: a gate frame standing in it on its own rock
	_rock(_blob(Vector2(25, -50), 4.5, 12.5, 0.0, 9, 0.08), DEEP, -6.0, P_TERRACE, 5.0, {"ledge": 0.5, "cap": "moss", "plat": true})
	_frame(Vector3(25, -6, -60), Vector3(25, -6, -40), 36.0, 1.15)


	# and another in the gap on the way home: the first ring hangs in it
	_rock(_blob(Vector2(21.5, 21), 3.6, 12.0, 0.0, 9, 0.08), DEEP, -7.0, P_TERRACE, 5.0, {"ledge": 0.5, "cap": "moss", "plat": true})
	_frame(Vector3(21.5, -7, 11), Vector3(21.5, -7, 31), 31.0, 1.0)


func _build_lane() -> void:
	_terrace(30, 56, -62, -38, 12.0)
	_terrace(37, 53, -40, 20, 3.0)
	_stripe("inlay_l", Vector3(31.0, 12, -61), Vector3(31.0, 12, -39), 0.7)
	_stripe("inlay_l", Vector3(38, 12, -39.0), Vector3(52, 12, -39.0), 0.7)
	_mark("far")
	_mark("lane")
	_mark("lane_end")
	_kerb(Vector3(55.4, 12, -61), Vector3(55.4, 12, -39))
	_kerb(Vector3(31, 12, -61.4), Vector3(55, 12, -61.4))
	_maple(51.5, 12, -57, 9.0, 4.8)
	_lantern_at(Vector3(33.5, 12, -40.8), 0.38)
	# stripes across the lane: they make speed readable
	for i in 9:
		_stripe("pave_d" if i % 2 else "inlay_l", Vector3(39, 3, -27.0 + i * 5), Vector3(51, 3, -27.0 + i * 5), 0.5)
	for sx in [38.6, 51.4]:
		_stripe("inlay", Vector3(sx, 3, -37), Vector3(sx, 3, 15.5), 0.25)
		_kerb(Vector3(37.5 if sx < 45 else 52.5, 3, -37), Vector3(37.5 if sx < 45 else 52.5, 3, 15))
	for i in 4:
		_lantern_at(Vector3(37.9 if i % 2 else 52.1, 3, -30 + i * 14), 0.26)


func _build_pool_court() -> void:
	_rock(_ngon(COURT, 17.0, 8, PI / 8.0), DEEP, 8.5, P_TERRACE, 9.0, {"ledge": 0.5, "cap": "pave", "plat": true, "wob": 8.5})
	# the shallow basin everything is set down in
	_flat_ring("sand", 0.0, 8.0, 8.54, 48, COURT)
	_flat_ring("inlay", 8.0, 8.5, 8.56, 48, COURT)
	_flat_ring("inlay_l", 8.5, 9.3, 8.55, 48, COURT)
	for i in 8:
		var d := Vector2.from_angle(TAU * i / 8.0 + PI / 8.0)
		var a := COURT + d * 9.3
		var b := COURT + d * 15.6
		_stripe("pave_d", Vector3(a.x, 8.5, a.y), Vector3(b.x, 8.5, b.y), 0.16)
	_mark("court")
	# closed on the east and south, open to the lane (north) and to the Line (west)
	for i in [7, 0, 1, 2]:
		var a := COURT + Vector2.from_angle(PI / 8.0 + TAU * (i - 1) / 8.0) * 16.2
		var b := COURT + Vector2.from_angle(PI / 8.0 + TAU * i / 8.0) * 16.2
		if i == 0 or i == 1:
			_wall_run(Vector3(a.x, 8.5, a.y), Vector3(b.x, 8.5, b.y), 2.8)
		else:
			_kerb(Vector3(a.x, 8.5, a.y), Vector3(b.x, 8.5, b.y))
	_maple(57.0, 8.5, 36.5, 8.5, 4.4)
	_lantern_at(Vector3(47.5, 8.5, 46), 0.42)
	_lantern_at(Vector3(33.0, 8.5, 40), 0.36)
	_lantern_at(Vector3(33.0, 8.5, 21.5), 0.36)


func _build_circle() -> void:
	_terrace(-22, -13, -1, 9, 0.0)
	_rock(_ngon(CIRCLE, CIRCLE_R, 28), DEEP, 0.0, P_TERRACE, 9.0, {"ledge": 0.5, "cap": "sand", "plat": true, "wob": 0.0})
	# raked sand: rings round the middle, and round the standing stones
	_flat_ring("pave", 0.0, 4.6, 0.05, 40, CIRCLE)
	_flat_ring("inlay", 4.6, 4.9, 0.06, 40, CIRCLE)
	var r := 6.4
	while r < 27.0:
		_flat_ring("rake", r, r + 0.3, 0.05, 72, CIRCLE)
		r += 1.35
	_flat_ring("inlay", 28.4, 28.8, 0.05, 72, CIRCLE)
	_flat_ring("pave", 28.8, 33.2, 0.05, 72, CIRCLE)
	# five standing stones, each with one hero's banner colour: holds for the tendril and for eight arms
	for i in 5:
		var a := PI + TAU * (i + 0.5) / 5.0
		var c := CIRCLE + Vector2.from_angle(a) * 30.6
		_rock(_blob(c, 1.9, 1.5, a, 7, 0.08), -0.3, 15.0 + 2.0 * (i % 2), [[0.0, 1.15], [0.15, 1.0], [1.0, 0.72]], 1.5,
			{"ledge": 0.25, "cap": "r2"})
		_lathe("flag%d" % i, Vector3(c.x, 8.6, c.y), [[0.0, 1.95], [1.5, 1.9]], 9, {"collide": false})
		_anchors.append(Vector3(c.x, 15.0, c.y))
		_feet.append(Vector3(c.x, c.y, 2.3))
	# the bell
	var b := Vector3(-81.5, 0, 4)
	for sz in [-3.4, 3.4]:
		_lathe("stone_d", b + Vector3(0, -0.2, sz), [[0.0, 1.0], [0.9, 0.8]], 8)
		_lathe("lacquer", b + Vector3(0, 0, sz), [[0.0, 0.48], [7.2, 0.4]], 8)
	_box("lacquer", b + Vector3.UP * 6.6, Vector3(0.7, 0.7, 9.0))
	_hip_roof_z(b + Vector3.UP * 7.3)
	_lathe("bronze", b + Vector3.UP * 2.0, [[0.0, 1.55], [0.35, 1.6], [0.5, 1.4], [2.6, 1.2], [3.4, 0.85], [3.8, 0.0]], 14)
	_lathe("gold", b + Vector3.UP * 2.0, [[1.5, 1.36], [1.9, 1.33]], 14, {"collide": false})
	_lathe("gold", b + Vector3.UP * 5.7, [[0.0, 0.2], [0.8, 0.2]], 6, {"collide": false})
	_feet.append(Vector3(b.x, b.z - 3.4, 1.2))
	_feet.append(Vector3(b.x, b.z + 3.4, 1.2))
	# lanterns either side of the way in, flags between the stones
	_lantern_at(Vector3(-20.5, 0, -2.5), 0.4)
	_lantern_at(Vector3(-20.5, 0, 10.5), 0.4)
	_mark("circle")
	for sg in [-1.0, 1.0]:
		_kerb(Vector3(-18, 0, 4 + sg * 4.6), Vector3(-15.4, 0, 4 + sg * 4.6))


## The bell's little roof, ridge along z.
func _hip_roof_z(c: Vector3) -> void:
	_box("roof", c, Vector3(4.2, 0.4, 11.0))
	_box("roof", c + Vector3.UP * 0.45, Vector3(2.6, 0.5, 9.6))
	_box("gold", c + Vector3.UP * 0.85, Vector3(0.5, 0.35, 9.0))


## Cloudrest's lantern, at a given height.
func _lantern_at(p: Vector3, s: float) -> void:
	_lantern(p.x, p.z, s)
	_anchors.pop_back()


## Rocks with pines around the terraces, so the court sits on a mountain and not on stilts.
func _build_edges() -> void:
	for c in [[-26, -42, 9, 13, 2.0], [-25, -66, 10, 9, 8.0], [-22, 42, 9, 12, -4.0], [22, 52, 8, 9, -6.0], [66, -24, 9, 15, -3.0],
			[68, 14, 7, 10, 2.0], [60, 58, 11, 8, -2.0], [26, -14, 6.5, 8, -9.0], [-58, 48, 13, 8, -5.0], [-60, -42, 15, 8, -2.0],
			[-94, 18, 8, 12, -7.0], [24, -78, 7, 9, 4.0]]:
		var cc := Vector2(c[0], c[1])
		_rock(_blob(cc, c[2], c[3], _rng.randf_range(-0.3, 0.3), 9, 0.14), DEEP, c[4], P_TERRACE, 8.0, {"ledge": 0.8, "cap": "moss", "plat": true})
		for i in 3:
			var q := cc + Vector2(_rng.randf_range(-0.55, 0.55) * c[2], _rng.randf_range(-0.55, 0.55) * c[3])
			_pine(q.x, q.y, _rng.randf_range(7.0, 12.0))
		_boulders.append(Vector3(cc.x + c[2] * 0.6, c[4], cc.y))
	_flag_line(Vector3(12, 15.5, -3), Vector3(13.2, 17.4, -42))
	_flag_line(Vector3(-12, 15.5, -3), Vector3(-10, 18.4, -64))
	_flag_line(Vector3(25, 29.0, -40), Vector3(33.5, 15.6, -40.8))


func _scatter() -> void:
	for f in _feet:
		if f.z > 4.0:
			continue
		for i in 2:
			var a := _rng.randf() * TAU
			var q: Vector2 = Vector2(f.x, f.y) + Vector2.from_angle(a) * (f.z + 0.5)
			var y := height_at(q.x, q.y)
			if y > -20.0:
				_tufts.append(Vector3(q.x, y, q.y))
	var rock := SphereMesh.new()
	rock.radius = 0.5
	rock.height = 0.8
	rock.radial_segments = 6
	rock.rings = 2
	var xf: Array = []
	for p in _boulders:
		for i in 3:
			var s := _rng.randf_range(0.7, 2.0)
			xf.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s * 1.2, s * 0.8, s)),
				p + Vector3(_rng.randf_range(-3, 3), 0.1, _rng.randf_range(-3, 3))))
	_multimesh("Boulders", rock, Style.wash(PAL["r2"]), xf)
	xf = []
	for p in _tufts:
		var s := _rng.randf_range(0.5, 1.0)
		xf.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s, s)), p))
	_multimesh("Tufts", _tuft_mesh(), Style.wash(PAL["pine_l"]), xf)

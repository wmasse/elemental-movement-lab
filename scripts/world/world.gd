extends Node3D
## The map: "Sunwash Basin", a sun-bleached canyon bowl built entirely in code.
##
## Layout (x = east, z = south; the player spawns at the origin facing north, -Z):
##   plaza            (0, 0)         flat inlaid circle, radius 30
##   kicker wedges    (0,-30) (16,-41) and (40,128)
##   North Gate arch  (0,-62)        apex 27 m
##   The Needle       (-80,-75)      72 m spire with a 25-island spiral staircase around it
##   Slot canyon      x ~ -100, z 64 .. -28, cut through the West Mesa (30 m walls)
##   Oasis            (-55, 95)      shallow pool with palms
##   Salt flats       x -40..50, z 40..110   open and dead flat
##   Great Dune       crest (116,-25) y ~ 25; north ramp up from (109,-125), chute south to (62,124)
##   Table mesa       (48,-128)      flat-topped, 30 m
##   anchor spires    ~33 spires / hoodoos, 24-50 m tall, about 27-35 m apart everywhere else
##   ruins            hex columns on the table mesa top, by the West Gate arch, south of the oasis
##   cloth            element banners on the plaza stones, pennant lines, four kites (no collision)
## Course (20 gates, a loop): plaza -> kicker -> North Gate -> round the table mesa -> up the
## dune's west flank -> crest -> chute -> salt flats -> oasis -> slot canyon (south mouth, east
## bend, west bend) -> the Needle's staircase (islands 4, 9, 14, 19, 24) -> dive -> plaza.
## The layout is drawn from _rng; all later detail (rock slabs, drips, flora, ruins, cloth) from
## _rng2, so adding detail never moves a rock.
## Public: spawn_point(), course_points(), course_is_loop(), course_medals(), height_at(x, z).
## Dev: run with "-- --wstats" to print triangle counts per mesh.

const Style = preload("res://scripts/style/style.gd")

const HORIZON := Color(0.98, 0.89, 0.76)
const ZENITH := Color(0.30, 0.55, 0.72)
# Distance goes cooler and a little lighter, never white: far rock keeps its bands (a pale haze
# on top of pre-hazed colours used to bleach the high views).
const HAZE := Color(0.76, 0.78, 0.90)
# Sun from the south-south-west and fairly high: it looks down the slot canyon (which runs
# north-south) instead of across it, and keeps the oasis out of the mesa's shadow.
const SUN_DIR := Vector3(-0.2, 0.78, 0.6)

const PAL := {
	"sand_w": Color(0.69, 0.58, 0.48),
	"sand_b": Color(0.83, 0.70, 0.54),
	"sand_a": Color(0.90, 0.78, 0.61),
	"sand_c": Color(0.95, 0.86, 0.70),
	"inlay": Color(0.90, 0.81, 0.68),
	"inlay_d": Color(0.70, 0.56, 0.53),
	"r0": Color(0.91, 0.84, 0.73),   # bleached bone
	"r1": Color(0.84, 0.69, 0.59),   # buff
	"r2": Color(0.75, 0.56, 0.53),   # dusty rose
	"r3": Color(0.49, 0.37, 0.42),   # thin dark varnish band
	"r4": Color(0.64, 0.51, 0.56),   # plum grey
	"cap": Color(0.94, 0.88, 0.77),
	"cap_in": Color(0.87, 0.77, 0.63),   # weathered middle of a mesa top; the pale lip stays "cap"
	"sage": Color(0.60, 0.70, 0.54),
	"teal": Color(0.27, 0.52, 0.48),
	"trunk": Color(0.58, 0.45, 0.41),
	"water": Color(0.36, 0.76, 0.72),
	"shore": Color(0.80, 0.90, 0.84),
	"bloom": Color(0.90, 0.47, 0.44),
	"straw": Color(0.80, 0.66, 0.40),
	"ruin": Color(0.93, 0.89, 0.82),
	"ruin_d": Color(0.62, 0.52, 0.55),
	"rope": Color(0.35, 0.27, 0.30),
}
# Cloth colours: one per element, as on the plaza star.
const CLOTH := [Color(0.80, 0.42, 0.27), Color(0.45, 0.82, 0.88), Color(0.70, 0.62, 0.90),
	Color(0.96, 0.62, 0.20), Color(0.20, 0.36, 0.78), Color(0.95, 0.90, 0.80)]
# How far each strata colour is recessed (m). Hard dark bands stick out, soft ones weather back.
const LEDGE := [0.0, 0.28, 0.5, -0.4, 0.34]

const GN := 200
const GS := 3.0
const NEEDLE := Vector2(-80, -75)
const OASIS := Vector2(-55, 95)
const DUNE_P := [Vector2(109, -125), Vector2(114, -72), Vector2(116, -25), Vector2(112, 30),
	Vector2(102, 75), Vector2(84, 108), Vector2(62, 124)]
const DUNE_H := [0.0, 13.0, 27.0, 14.0, 6.5, 1.5, 0.0]

const P_SPIRE := [[0.0, 1.4], [0.07, 1.08], [0.3, 0.86], [0.6, 0.63], [0.85, 0.43], [1.0, 0.24]]
const P_HOODOO := [[0.0, 1.35], [0.1, 0.95], [0.3, 0.7], [0.44, 0.82], [0.6, 0.55], [0.72, 0.64],
	[0.8, 0.5], [0.83, 1.02], [0.93, 1.08], [1.0, 0.78]]
# near spires: three near-vertical tiers with hard shoulders (a weathered pinnacle, not a cone)
const P_PINN := [[0.0, 1.45], [0.05, 1.1], [0.1, 0.96], [0.36, 0.9], [0.41, 0.72], [0.66, 0.66],
	[0.71, 0.49], [0.9, 0.43], [0.94, 0.27], [1.0, 0.2]]
const P_TOWER := [[0.0, 1.35], [0.08, 1.06], [0.5, 0.96], [0.9, 0.89], [1.0, 0.85]]
const P_MESA := [[0.0, 1.22], [0.06, 1.1], [0.16, 1.02], [0.6, 0.98], [1.0, 0.94]]
const P_WALL := [[0.0, 1.03], [0.1, 1.0], [1.0, 0.93]]
const P_ISLE := [[0.0, 0.06], [0.35, 0.42], [0.7, 0.8], [0.9, 1.0], [1.0, 0.96]]


class Buf:
	var v := PackedVector3Array()
	var n := PackedVector3Array()


var _bufs := {}
var _col_rock := PackedVector3Array()
var _col_ground := PackedVector3Array()
var _rng := RandomNumberGenerator.new()
var _rng2 := RandomNumberGenerator.new()   # detail only: never touches the layout's random sequence
var _cloth := Buf.new()
var _cloth_c := PackedColorArray()
var _cloth_uv := PackedVector2Array()
var _noise := FastNoiseLite.new()
var _band_y := PackedFloat32Array()
var _band_c := PackedInt32Array()
var _feet: Array = []      # Vector3(x, z, radius) of every solid rock footprint
var _spires: Array = []    # Vector3(x, top_y, z) of the anchor spires
var _islands: Array = []   # top centres of the spiral islands
var _anchors_extra: Array = []   # arch crowns and other high swing points that are not spires
var _dune_len: Array = []
var _ld := 0.0             # last dune query: signed lateral distance
var _lh := 0.0             # last dune query: ridge height
var _shrubs: Array = []
var _tufts: Array = []
var _boulders: Array = []
var _tufts_extra: Array = []
var _stones: Array = []    # tops of the five plaza standing stones
var _course_xz := PackedVector2Array()


func spawn_point() -> Vector3:
	return Vector3(0, 2, 0)


func height_at(x: float, z: float) -> float:
	return _h(x, z)


## Point on the Great Dune's centre line: s = metres from its north foot (crest ~100, end ~268).
func dune_point(s: float) -> Vector3:
	var p := _dune_point(s, 0.0)
	return Vector3(p.x, _h(p.x, p.y), p.y)


func course_points() -> Array:
	# Every gate sits 1.5 m above something you can stand on, in open air (checked with ray and
	# containment queries by tools/world_capture.gd --gates): never inside or against rock.
	var pts: Array = []
	pts.append(_gate(Vector2(0, -16)))
	pts.append(Vector3(0, 6.3, -36.0))                          # lip of the first kicker
	pts.append(_gate(Vector2(0, -62)))                          # under the North Gate
	pts.append(_gate(Vector2(58, -92)))                         # round the table mesa
	# up the dune's west flank to where its ridge comes clear of the rim wall, then the ride
	for s in [60.0, 100.0, 165.0, 236.0]:
		pts.append(_gate(_dune_point(s, 0.0)))
	pts.append(_gate(Vector2(8, 96)))                           # salt flats, past the lone hoodoo
	pts.append(_gate(Vector2(-52, 80)))                         # oasis shore
	pts.append(_gate(Vector2(-103, 77)))                        # south mouth of the slot canyon
	pts.append(_gate(Vector2(-91.5, 41)))                       # the slot's east bend
	pts.append(_gate(Vector2(-108.5, -5)))                      # the west bend, past the chockstone
	# the Needle's staircase, joined at the island that hangs over the slot's north mouth:
	# every fifth island, so each gate is in plain view of the last and well clear of the rim
	for i in [4, 9, 14, 19, 24]:
		if i < _islands.size():
			pts.append(_islands[i] + Vector3(0, 1.5, 0))
	pts.append(Vector3(-30, 1.5, -36))                          # the dive back down
	pts.append(Vector3(0, 1.5, 8))
	return pts


func _gate(p: Vector2) -> Vector3:
	return Vector3(p.x, _h(p.x, p.y) + 1.5, p.y)


func _ready() -> void:
	var t0 := Time.get_ticks_msec()
	_rng.seed = 20261231
	_rng2.seed = 4242
	_noise.seed = 7
	_noise.frequency = 0.011
	_noise.fractal_octaves = 2
	_make_bands()
	var acc := 0.0
	_dune_len = [0.0]
	for i in DUNE_P.size() - 1:
		acc += (DUNE_P[i + 1] - DUNE_P[i]).length()
		_dune_len.append(acc)

	_build_sky()
	_build_ground()
	_build_plaza()
	_build_landmarks()
	_build_anchors()
	_build_rim()
	_build_far()
	_build_oasis()
	_scatter_props()
	_build_ruins()
	_scatter_flora()
	_build_cloth()

	_commit("ground", false, true)
	_commit("decal", false, false)
	_commit("rock", true, true)
	_commit("rockd", false, false)
	_commit("far", false, false)
	_commit("veg", true, false)
	_commit("water", false, false)
	_commit("prop", true, false)
	_commit_cloth()
	_body("Ground", _col_ground)
	_body("Rocks", _col_rock)
	print("World built in ", Time.get_ticks_msec() - t0, " ms: ",
		_col_rock.size() / 3, " rock tris, ", _col_ground.size() / 3, " ground tris")


# ------------------------------------------------------------------ sky and light

func _build_sky() -> void:
	var sm := ShaderMaterial.new()
	sm.shader = load("res://scripts/world/sky.gdshader")
	sm.set_shader_parameter("horizon_col", HORIZON)
	sm.set_shader_parameter("zenith_col", ZENITH)
	sm.set_shader_parameter("ground_col", PAL["sand_a"].lerp(HAZE, 0.6))
	sm.set_shader_parameter("sun_dir", SUN_DIR.normalized())
	var sky := Sky.new()
	sky.sky_material = sm
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	sky.process_mode = Sky.PROCESS_MODE_QUALITY
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.78, 0.74, 0.88)
	env.ambient_light_energy = 0.55
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment"
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.basis = Basis.looking_at(-SUN_DIR.normalized(), Vector3.UP)
	sun.light_color = Color(1.0, 0.97, 0.9)
	sun.light_energy = 1.0
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 260.0
	sun.directional_shadow_blend_splits = true
	sun.shadow_normal_bias = 1.5
	add_child(sun)

	var style_script: Script = Style
	# Distance haze is drawn by the Style pass: tune it for a 300 m basin with far backdrops.
	for m in style_script.get_script_method_list():
		if m["name"] == "set_sky_colors":
			style_script.call("set_sky_colors", HORIZON.lerp(HAZE, 0.6), ZENITH.lerp(HAZE, 0.3))
		elif m["name"] == "set_haze":
			style_script.call("set_haze", 0.0010, 105.0, 0.62)
		elif m["name"] == "set_shadow_tint":
			# a lighter, warmer violet than the default: sun-bleached rock, not gloomy
			style_script.call("set_shadow_tint", Color(0.74, 0.71, 0.88))


# ------------------------------------------------------------------ mesh plumbing

func _buf(group: String, key: String) -> Buf:
	if not _bufs.has(group):
		_bufs[group] = {}
	var g: Dictionary = _bufs[group]
	if not g.has(key):
		g[key] = Buf.new()
	return g[key]


func _color(key: String) -> Color:
	var parts := key.split("@")
	var c: Color = PAL[parts[0]]
	if parts.size() > 1:
		# Atmospheric perspective baked in: farther = lighter, cooler, less saturated.
		c = c.lerp(HAZE, 0.30 if parts[1] == "1" else 0.52)
	return c


## Flat-shaded triangle. `out` is any vector pointing away from the solid.
func _emit(buf: Buf, a: Vector3, b: Vector3, c: Vector3, out: Vector3, collide: bool) -> void:
	var n := (b - a).cross(c - a)
	if n.length_squared() < 1e-9:
		return
	n = n.normalized()
	if n.dot(out) < 0.0:
		n = -n
		var t := b
		b = c
		c = t
	buf.v.append(a)
	buf.v.append(c)
	buf.v.append(b)
	buf.n.append(n)
	buf.n.append(n)
	buf.n.append(n)
	if collide:
		_col_rock.append(a)
		_col_rock.append(c)
		_col_rock.append(b)


func _commit(group: String, shadows: bool, _unused: bool) -> void:
	if not _bufs.has(group):
		return
	var mesh := ArrayMesh.new()
	for key in _bufs[group]:
		var b: Buf = _bufs[group][key]
		if b.v.is_empty():
			continue
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = b.v
		arr[Mesh.ARRAY_NORMAL] = b.n
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var alpha := 0.82 if key == "water" else 1.0
		mesh.surface_set_material(mesh.get_surface_count() - 1, Style.wash(_color(key), alpha))
	if OS.get_cmdline_user_args().has("--wstats"):
		var tris := 0
		for si in mesh.get_surface_count():
			tris += mesh.surface_get_array_len(si) / 3
		print("World mesh ", group, ": ", tris, " tris, ", mesh.get_surface_count(), " surfaces")
	var mi := MeshInstance3D.new()
	mi.name = "Mesh_" + group
	mi.mesh = mesh
	mi.cast_shadow = (GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	add_child(mi)


func _body(body_name: String, faces: PackedVector3Array) -> void:
	var body := StaticBody3D.new()
	body.name = body_name
	body.collision_layer = 1
	body.collision_mask = 0
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	add_child(body)


# ------------------------------------------------------------------ strata

func _make_bands() -> void:
	var th := [4.0, 1.0, 3.2, 5.5, 1.2, 2.6, 4.6, 0.9, 3.4, 6.0, 1.3, 2.8, 3.6]
	var ci := [1, 3, 2, 0, 3, 4, 1, 3, 2, 0, 4, 2, 1]
	var y := -16.0
	var i := 0
	while y < 300.0:
		_band_y.append(y)
		_band_c.append(ci[i % ci.size()])
		y += th[i % th.size()]
		i += 1


func _band_index(y: float) -> int:
	return clampi(_band_y.bsearch(y) - 1, 0, _band_y.size() - 1)


func _prof(prof: Array, t: float) -> float:
	for i in prof.size() - 1:
		if t <= prof[i + 1][0]:
			var a: float = prof[i][0]
			var b: float = prof[i + 1][0]
			return lerpf(prof[i][1], prof[i + 1][1], (t - a) / maxf(b - a, 0.0001))
	return prof[prof.size() - 1][1]


func _blob(c: Vector2, rx: float, rz: float, rot: float, n: int, jit: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n:
		var a := TAU * (i + _rng.randf_range(-0.3, 0.3) * minf(jit * 6.0, 1.0)) / n
		var r := 1.0 + _rng.randf_range(-jit, jit)
		pts.append(Vector2(cos(a) * rx * r, sin(a) * rz * r).rotated(rot) + c)
	return pts


## A layered rock: the polygon `pts` (x,z) extruded from y0 to y1 in strata bands. `prof` gives
## the outline size (fraction of `size`) against height, so one function makes mesas, spires,
## hoodoos and floating islands. Options: far (0-2), collide, lean (Vector2), ledge, cap, group.
func _rock(pts: PackedVector2Array, y0: float, y1: float, prof: Array, size: float, o := {}) -> void:
	var far: int = o.get("far", 0)
	var group: String = "far" if far > 0 else o.get("group", "rock")
	var suffix := "" if far == 0 else "@%d" % far
	var collide: bool = o.get("collide", far == 0)
	var lean: Vector2 = o.get("lean", Vector2.ZERO)
	var ledge_k: float = o.get("ledge", 1.0)
	var cap_key: String = o.get("cap", "cap")
	var wobble: float = o.get("wobble", 0.0)
	var wob := _rng.randf_range(-0.9, 0.9)
	var n := pts.size()
	var det: float = o.get("detail", 1.0 if far == 0 else 0.0)

	var area := 0.0
	for i in n:
		var p := pts[i]
		var q := pts[(i + 1) % n]
		area += p.x * q.y - q.x * p.y
	var sgn := 1.0 if area > 0.0 else -1.0
	var vn := PackedVector2Array()
	for i in n:
		var e0 := pts[i] - pts[(i - 1 + n) % n]
		var e1 := pts[(i + 1) % n] - pts[i]
		var n0 := Vector2(e0.y, -e0.x).normalized() * sgn
		var n1 := Vector2(e1.y, -e1.x).normalized() * sgn
		var m := n0 + n1
		if m.length() < 0.01:
			m = n0
		m = m.normalized()
		vn.append(m / maxf(0.5, m.dot(n0)))
	var tri := Geometry2D.triangulate_polygon(pts)

	var ys: Array = [y0]
	var bi := _band_index(y0 - wob)
	while bi + 1 < _band_y.size():
		var yb: float = _band_y[bi + 1] + wob
		if yb >= y1 - 0.4:
			break
		if yb > ys[ys.size() - 1] + 0.4:
			ys.append(yb)
		bi += 1
	ys.append(y1)

	# joints that run down a face through several beds
	var cracks: Array = []
	if det > 0.0:
		for i in n:
			var el := pts[i].distance_to(pts[(i + 1) % n])
			var list: Array = []
			if el > 4.0:
				for c in int(el / 8.0 * det + _rng2.randf()):
					var j0 := _rng2.randi_range(0, maxi(ys.size() - 3, 0))
					list.append([_rng2.randf_range(0.1, 0.9), j0, j0 + _rng2.randi_range(2, 5), _rng2.randf_range(-0.012, 0.012)])
			cracks.append(list)

	var span := maxf(y1 - y0, 0.001)
	for j in ys.size() - 1:
		var ya: float = ys[j]
		var yb2: float = ys[j + 1]
		var ta := (ya - y0) / span
		var tb := (yb2 - y0) / span
		var cidx: int = _band_c[_band_index((ya + yb2) * 0.5 - wob)]
		var buf := _buf(group, "r%d%s" % [cidx, suffix])
		var ledge: float = LEDGE[cidx] * ledge_k
		var ia := size * (1.0 - _prof(prof, ta)) + ledge - 0.1 * ledge_k
		var ib := size * (1.0 - _prof(prof, tb)) + ledge + 0.1 * ledge_k
		var ra := PackedVector3Array()
		var rb := PackedVector3Array()
		# each bed sits a little off-centre on the one below: an uneven totem, not a lathe turning
		var sh := Vector2.from_angle(_rng.randf() * TAU) * wobble * _rng.randf() * float(j > 0)
		for i in n:
			var pa := pts[i] - vn[i] * ia + lean * ta * ta + sh
			var pb := pts[i] - vn[i] * ib + lean * tb * tb + sh
			ra.append(Vector3(pa.x, ya, pa.y))
			rb.append(Vector3(pb.x, yb2, pb.y))
		for i in n:
			var i2 := (i + 1) % n
			var e := pts[i2] - pts[i]
			var out := Vector3(e.y, 0.0, -e.x) * sgn
			_emit(buf, ra[i], ra[i2], rb[i2], out, collide)
			_emit(buf, ra[i], rb[i2], rb[i], out, collide)
			if det > 0.0:
				_face_detail(cidx, ra[i], ra[i2], rb[i2], rb[i], out, cracks[i], j, det)
		var last := j == ys.size() - 2
		var top_buf := _buf(group, cap_key + suffix) if last else buf
		for k in range(0, tri.size(), 3):
			_emit(top_buf, rb[tri[k]], rb[tri[k + 1]], rb[tri[k + 2]], Vector3.UP, collide)
			if far == 0:
				_emit(buf, ra[tri[k]], ra[tri[k + 1]], ra[tri[k + 2]], Vector3.DOWN, collide)
		# big flat tops get a darker weathered middle inside a pale lip, so from above a mesa
		# reads as a drawn shape instead of one blank cream slab
		if last and size >= 9.0 and cap_key == "cap":
			var inb := _buf("far" if far > 0 else "decal", "cap_in" + suffix)
			var lip := 2.4 if far == 0 else 5.0
			var inner := PackedVector3Array()
			for i in n:
				var q := pts[i] - vn[i] * (ib + lip) + lean * tb * tb + sh
				inner.append(Vector3(q.x, yb2 + (0.05 if far == 0 else 0.4), q.y))
			for k in range(0, tri.size(), 3):
				_emit(inb, inner[tri[k]], inner[tri[k + 1]], inner[tri[k + 2]], Vector3.UP, false)


## Erosion detail on one bed of one wall face (a, b = bottom corners; c, d = top, c above b).
## Visual only. Three things, largest first: slabs standing a little proud of the face (the ink
## pass draws their edges, which reads as jointing), drip streaks of varnish hanging from the
## bed above, and thin dark joints that carry on through several beds.
func _face_detail(cidx: int, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
		out: Vector3, cracks: Array, j: int, det: float) -> void:
	var w := a.distance_to(b)
	var hgt := d.y - a.y
	if w < 3.2 or hgt < 0.85:
		return
	# the backs of the rim mesas face away from the basin: nobody sees them
	var mid := (a + b + c + d) * 0.25
	if mid.x * mid.x + mid.z * mid.z > 150.0 * 150.0 and out.x * mid.x + out.z * mid.z > 0.0:
		return
	var buf := _buf("rockd", "r%d" % cidx)
	var nrm := (b - a).cross(d - a).normalized()
	if nrm.dot(out) < 0.0:
		nrm = -nrm
	var along := (b - a).normalized()
	var pt := func(u: float, v: float) -> Vector3:
		return a.lerp(b, u).lerp(d.lerp(c, u), v)
	# 1. slabs
	var x := _rng2.randf_range(0.2, 4.0)
	while x < w - 1.8:
		var fw := minf(_rng2.randf_range(1.4, 6.0), w - x - 0.3)
		if _rng2.randf() < 0.45 * det and fw > 1.2 and hgt > 1.1:
			var proud := _rng2.randf_range(0.16, 0.42) * minf(1.0, hgt / 2.0 + 0.4)
			var v0 := 0.0
			var v1 := 1.0
			var r := _rng2.randf()
			if r < 0.28 and hgt > 2.0:
				v1 = _rng2.randf_range(0.45, 0.75)      # broken-off lower block: a small ledge
			elif r < 0.5 and hgt > 2.0:
				v0 = _rng2.randf_range(0.25, 0.5)       # overhanging upper block
			var u0 := x / w
			var u1 := (x + fw) / w
			var bev := minf(0.14, fw * 0.1) / w
			var bv := minf(0.12, hgt * 0.08) / hgt
			var q0: Vector3 = pt.call(u0, v0)
			var q1: Vector3 = pt.call(u1, v0)
			var q2: Vector3 = pt.call(u1, v1)
			var q3: Vector3 = pt.call(u0, v1)
			var off := nrm * proud
			var f0: Vector3 = pt.call(u0 + bev, v0 + bv * float(v0 > 0.0)) + off
			var f1: Vector3 = pt.call(u1 - bev, v0 + bv * float(v0 > 0.0)) + off
			var f2: Vector3 = pt.call(u1 - bev, v1 - bv * float(v1 < 1.0)) + off
			var f3: Vector3 = pt.call(u0 + bev, v1 - bv * float(v1 < 1.0)) + off
			_emit(buf, f0, f1, f2, nrm, false)
			_emit(buf, f0, f2, f3, nrm, false)
			_emit(buf, q0, f0, f3, -along, false)
			_emit(buf, q0, f3, q3, -along, false)
			_emit(buf, q1, f1, f2, along, false)
			_emit(buf, q1, f2, q2, along, false)
			_emit(buf, q3, f3, f2, Vector3.UP, false)
			_emit(buf, q3, f2, q2, Vector3.UP, false)
			_emit(buf, q0, f0, f1, Vector3.DOWN, false)
			_emit(buf, q0, f1, q1, Vector3.DOWN, false)
		x += fw + _rng2.randf_range(0.6, 5.0)
	# 2. varnish drips from the top of the bed (dark on pale rock, pale on dark)
	if cidx != 3 and hgt > 1.6:
		var sbuf := _buf("rockd", "r4" if cidx <= 1 else ("r1" if cidx == 2 else "r2"))
		var lift := nrm * 0.05
		for k in int(w / 10.0 * det + _rng2.randf() * 0.9):
			var u := _rng2.randf_range(0.05, 0.95)
			var sw := _rng2.randf_range(0.1, 0.5) / w
			var ln := _rng2.randf_range(0.3, 1.0)
			var t0: Vector3 = pt.call(clampf(u - sw, 0.0, 1.0), 1.0) + lift
			var t1: Vector3 = pt.call(clampf(u + sw, 0.0, 1.0), 1.0) + lift
			var m0: Vector3 = pt.call(clampf(u - sw * 0.7, 0.0, 1.0), 1.0 - ln * 0.55) + lift
			var m1: Vector3 = pt.call(clampf(u + sw * 0.5, 0.0, 1.0), 1.0 - ln * 0.7) + lift
			var tip: Vector3 = pt.call(clampf(u + sw * _rng2.randf_range(-0.4, 0.4), 0.0, 1.0), 1.0 - ln) + lift
			_emit(sbuf, t0, t1, m1, nrm, false)
			_emit(sbuf, t0, m1, m0, nrm, false)
			_emit(sbuf, m0, m1, tip, nrm, false)
	# 3. joints
	if cidx != 3:
		var cbuf := _buf("rockd", "r3")
		var lift2 := nrm * 0.06
		for cr in cracks:
			if j < cr[1] or j > cr[2]:
				continue
			var u: float = cr[0] + cr[3] * (j - cr[1])
			var hw := (0.07 + 0.05 * float((j - int(cr[1])) % 2)) / w
			var kink := _rng2.randf_range(-0.22, 0.22) / w
			if u < 0.04 or u > 0.96:
				continue
			var p0: Vector3 = pt.call(u - hw, 0.0) + lift2
			var p1: Vector3 = pt.call(u + hw, 0.0) + lift2
			var p2: Vector3 = pt.call(u + kink + hw, 0.5) + lift2
			var p3: Vector3 = pt.call(u + kink - hw, 0.5) + lift2
			var p4: Vector3 = pt.call(u + cr[3] + hw * 0.6, 1.0) + lift2
			var p5: Vector3 = pt.call(u + cr[3] - hw * 0.6, 1.0) + lift2
			_emit(cbuf, p0, p1, p2, nrm, false)
			_emit(cbuf, p0, p2, p3, nrm, false)
			_emit(cbuf, p3, p2, p4, nrm, false)
			_emit(cbuf, p3, p4, p5, nrm, false)


## Triangle whose colour follows the strata it passes through (arches and rock bridges), instead
## of one colour per tube segment.
func _emit_banded(group: String, a: Vector3, b: Vector3, c: Vector3, out: Vector3, collide: bool) -> void:
	var n := (b - a).cross(c - a)
	if n.length_squared() < 1e-9:
		return
	n = n.normalized()
	if n.dot(out) < 0.0:
		n = -n
		var t := b
		b = c
		c = t
	if collide:
		_col_rock.append(a)
		_col_rock.append(c)
		_col_rock.append(b)
	var lo := minf(a.y, minf(b.y, c.y))
	var hi := maxf(a.y, maxf(b.y, c.y))
	var k := _band_index(lo)
	while k < _band_y.size() - 1 and _band_y[k] < hi:
		var poly := [[a, n, a.y], [b, n, b.y], [c, n, c.y]]
		poly = _clip(poly, _band_y[k], true)
		poly = _clip(poly, _band_y[k + 1], false)
		var buf := _buf(group, "r%d" % _band_c[k])
		for q in range(1, poly.size() - 1):
			buf.v.append(poly[0][0])
			buf.v.append(poly[q + 1][0])
			buf.v.append(poly[q][0])
			buf.n.append(n)
			buf.n.append(n)
			buf.n.append(n)
		k += 1


## A swept rock tube (arches, bridges, trunks). `side` is any vector not parallel to the path.
func _tube(path: Array, radii: Array, sides: int, side: Vector3, o := {}) -> void:
	var group: String = o.get("group", "rock")
	var fixed: String = o.get("key", "")
	var collide: bool = o.get("collide", true)
	var flat: float = o.get("flat", 1.0)
	var mult: Array = []
	for k in sides:
		mult.append(_rng.randf_range(0.84, 1.14))
	var rings: Array = []
	var last := path.size() - 1
	for i in path.size():
		var t: Vector3 = (path[mini(i + 1, last)] - path[maxi(i - 1, 0)]).normalized()
		var u := (side - t * side.dot(t)).normalized()
		var v := t.cross(u)
		var ring := PackedVector3Array()
		for k in sides:
			var a := TAU * k / sides
			ring.append(path[i] + (u * cos(a) + v * sin(a) * flat) * radii[i] * mult[k])
		rings.append(ring)
	for i in last:
		var mid: Vector3 = (path[i] + path[i + 1]) * 0.5
		var key := fixed if fixed != "" else "r%d" % _band_c[_band_index(mid.y)]
		var buf := _buf(group, key)
		for k in sides:
			var k2 := (k + 1) % sides
			var a: Vector3 = rings[i][k]
			var b: Vector3 = rings[i][k2]
			var c: Vector3 = rings[i + 1][k2]
			var d: Vector3 = rings[i + 1][k]
			var out := (a + b + c + d) * 0.25 - mid
			if fixed == "":
				_emit_banded(group, a, b, c, out, collide)
				_emit_banded(group, a, c, d, out, collide)
			else:
				_emit(buf, a, b, c, out, collide)
				_emit(buf, a, c, d, out, collide)
	for e in [0, last]:
		var key2 := fixed if fixed != "" else "r%d" % _band_c[_band_index(path[e].y)]
		var buf2 := _buf(group, key2)
		var dir: Vector3 = path[e] - path[1 if e == 0 else last - 1]
		for k in range(1, sides - 1):
			if fixed == "":
				_emit_banded(group, rings[e][0], rings[e][k], rings[e][k + 1], dir, collide)
			else:
				_emit(buf2, rings[e][0], rings[e][k], rings[e][k + 1], dir, collide)


# ------------------------------------------------------------------ ground

func _boxm(x: float, z: float, x0: float, x1: float, z0: float, z1: float, f: float) -> float:
	var dx := maxf(maxf(x0 - x, x - x1), 0.0)
	var dz := maxf(maxf(z0 - z, z - z1), 0.0)
	return 1.0 - smoothstep(0.0, f, sqrt(dx * dx + dz * dz))


func _dune_lin(s: float) -> float:
	s = clampf(s, 0.0, _dune_len[_dune_len.size() - 1])
	for i in DUNE_P.size() - 1:
		if s <= _dune_len[i + 1]:
			return lerpf(DUNE_H[i], DUNE_H[i + 1], (s - _dune_len[i]) / (_dune_len[i + 1] - _dune_len[i]))
	return 0.0


func _dune_point(s: float, off: float) -> Vector2:
	for i in DUNE_P.size() - 1:
		if s <= _dune_len[i + 1] or i == DUNE_P.size() - 2:
			var d: Vector2 = (DUNE_P[i + 1] - DUNE_P[i]).normalized()
			var p: Vector2 = DUNE_P[i] + d * (s - _dune_len[i])
			return p + Vector2(d.y, -d.x) * off      # off > 0 = west of a southbound line
	return DUNE_P[0]


func _dune(x: float, z: float) -> float:
	_lh = 0.0
	_ld = 0.0
	if x < -20.0 or z < -150.0 or z > 150.0:
		return 0.0
	var p := Vector2(x, z)
	var best := 1e9
	var bs := 0.0
	var bd := 0.0
	for i in DUNE_P.size() - 1:
		var a: Vector2 = DUNE_P[i]
		var ab: Vector2 = DUNE_P[i + 1] - a
		var t := clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
		var off := p - (a + ab * t)
		var d2 := off.length_squared()
		if d2 < best:
			best = d2
			bs = _dune_len[i] + ab.length() * t
			bd = signf(ab.x * off.y - ab.y * off.x) * sqrt(d2)
	var hh := (_dune_lin(bs - 8.0) + _dune_lin(bs) + _dune_lin(bs + 8.0)) / 3.0
	if hh < 0.01:
		return 0.0
	var ad := absf(bd)
	var w := maxf(12.0, hh * 1.9)
	var g := 1.0 - smoothstep(8.0, 8.0 + w, ad)
	var k := minf(1.0, hh / 5.0)
	var berm := 1.2 * k * exp(-pow((ad - 9.5) / 2.4, 2.0))
	var dip := -0.5 * k * maxf(0.0, 1.0 - pow(ad / 8.0, 2.0))
	_lh = hh * g
	_ld = bd
	return hh * g + berm + dip


func _h(x: float, z: float) -> float:
	var r := sqrt(x * x + z * z)
	var roll := sin(x * 0.031 + 1.3) * cos(z * 0.027 - 0.4) * 1.1 + sin((x - z) * 0.052) * 0.5
	var m := smoothstep(36.0, 72.0, r) * (1.0 - smoothstep(230.0, 285.0, r))
	m *= 1.0 - _boxm(x, z, -42.0, 52.0, 40.0, 110.0, 16.0)        # salt flats
	m *= 1.0 - _boxm(x, z, -140.0, -64.0, -30.0, 66.0, 14.0)      # canyon mesa
	m *= smoothstep(40.0, 56.0, Vector2(x, z).distance_to(NEEDLE))
	var h := roll * m * 0.9
	h += _dune(x, z)
	var od := Vector2(x, z).distance_to(OASIS)
	h = lerpf(h, -1.25, 1.0 - smoothstep(8.0, 25.0, od))
	return h


func _tone(x: float, z: float) -> float:
	# uses _lh / _ld left behind by the _h() call for the same point
	var t := 0.56 + 0.62 * _noise.get_noise_2d(x * 0.5 + z * 0.3, z * 1.35 - x * 0.2)
	var r := sqrt(x * x + z * z)
	t = lerpf(0.9, t, smoothstep(29.5, 31.5, r))
	t = lerpf(t, 0.86, _boxm(x, z, -42.0, 52.0, 40.0, 110.0, 10.0) * 0.9)
	if _lh > 0.3:
		var side := clampf((absf(_ld) - 8.0) / 5.0, 0.0, 1.0) * signf(_ld)
		t = lerpf(t, 0.58 + 0.32 * side, clampf(_lh / 3.0, 0.0, 1.0))
	var od := Vector2(x, z).distance_to(OASIS)
	t = lerpf(0.05, t, smoothstep(19.0, 27.0, od))
	return t


func _build_ground() -> void:
	var w := GN + 1
	var hs := PackedFloat32Array()
	var ts := PackedFloat32Array()
	hs.resize(w * w)
	ts.resize(w * w)
	var half := GN * GS * 0.5
	for iz in w:
		for ix in w:
			var x := ix * GS - half
			var z := iz * GS - half
			hs[iz * w + ix] = _h(x, z)
			ts[iz * w + ix] = _tone(x, z)
	var ns := PackedVector3Array()
	ns.resize(w * w)
	for iz in w:
		for ix in w:
			var l := hs[iz * w + maxi(ix - 1, 0)]
			var r := hs[iz * w + mini(ix + 1, GN)]
			var u := hs[maxi(iz - 1, 0) * w + ix]
			var d := hs[mini(iz + 1, GN) * w + ix]
			ns[iz * w + ix] = Vector3(l - r, 2.0 * GS, u - d).normalized()

	var keys := ["sand_w", "sand_b", "sand_a", "sand_c"]
	var thr := [-1e9, 0.25, 0.45, 0.72, 1e9]
	var bufs: Array = []
	for k in keys:
		bufs.append(_buf("ground", k))
	_col_ground.resize(GN * GN * 6)
	var ci := 0
	for iz in GN:
		for ix in GN:
			var i00 := iz * w + ix
			var i10 := i00 + 1
			var i01 := i00 + w
			var i11 := i01 + 1
			var p00 := Vector3(ix * GS - half, hs[i00], iz * GS - half)
			var p10 := Vector3(p00.x + GS, hs[i10], p00.z)
			var p01 := Vector3(p00.x, hs[i01], p00.z + GS)
			var p11 := Vector3(p00.x + GS, hs[i11], p00.z + GS)
			# clockwise seen from above = front face up
			for tri in [[p00, p10, p11, i00, i10, i11], [p00, p11, p01, i00, i11, i01]]:
				var a: Vector3 = tri[0]
				var b: Vector3 = tri[1]
				var c: Vector3 = tri[2]
				_col_ground[ci] = a
				_col_ground[ci + 1] = b
				_col_ground[ci + 2] = c
				ci += 3
				var ta := ts[tri[3]]
				var tb := ts[tri[4]]
				var tc := ts[tri[5]]
				var lo := minf(ta, minf(tb, tc))
				var hi := maxf(ta, maxf(tb, tc))
				for k in 4:
					if hi < thr[k] or lo >= thr[k + 1]:
						continue
					var buf: Buf = bufs[k]
					if lo >= thr[k] and hi < thr[k + 1]:
						buf.v.append(a)
						buf.v.append(b)
						buf.v.append(c)
						buf.n.append(ns[tri[3]])
						buf.n.append(ns[tri[4]])
						buf.n.append(ns[tri[5]])
						break
					var poly := [[a, ns[tri[3]], ta], [b, ns[tri[4]], tb], [c, ns[tri[5]], tc]]
					poly = _clip(poly, thr[k], true)
					poly = _clip(poly, thr[k + 1], false)
					for q in range(1, poly.size() - 1):
						buf.v.append(poly[0][0])
						buf.v.append(poly[q][0])
						buf.v.append(poly[q + 1][0])
						buf.n.append(poly[0][1])
						buf.n.append(poly[q][1])
						buf.n.append(poly[q + 1][1])

	# Endless sand beyond the playable square so the horizon never shows an edge.
	var fb := _buf("far", "sand_a@1")
	var o := 2600.0
	var y := -0.6
	for q in [[Vector3(-o, y, -o), Vector3(o, y, -o), Vector3(o, y, o)],
			[Vector3(-o, y, -o), Vector3(o, y, o), Vector3(-o, y, o)]]:
		for p in q:
			fb.v.append(p)
			fb.n.append(Vector3.UP)


## Sutherland-Hodgman against a scalar carried on each vertex ([pos, normal, value]).
func _clip(poly: Array, thr: float, keep_above: bool) -> Array:
	var out: Array = []
	var n := poly.size()
	for i in n:
		var a: Array = poly[i]
		var b: Array = poly[(i + 1) % n]
		var ina: bool = (a[2] >= thr) == keep_above
		var inb: bool = (b[2] >= thr) == keep_above
		if ina:
			out.append(a)
		if ina != inb:
			var t: float = (thr - a[2]) / (b[2] - a[2])
			out.append([a[0].lerp(b[0], t), a[1].lerp(b[1], t).normalized(), thr])
	return out


func _flat_ring(key: String, r0: float, r1: float, y: float, seg := 72, c := Vector2.ZERO, group := "decal") -> void:
	var buf := _buf(group, key)
	for i in seg:
		var a0 := TAU * i / seg
		var a1 := TAU * (i + 1) / seg
		var d0 := Vector3(cos(a0), 0, sin(a0))
		var d1 := Vector3(cos(a1), 0, sin(a1))
		var o := Vector3(c.x, y, c.y)
		_emit(buf, o + d0 * r0, o + d1 * r0, o + d1 * r1, Vector3.UP, false)
		_emit(buf, o + d0 * r0, o + d1 * r1, o + d0 * r1, Vector3.UP, false)


# ------------------------------------------------------------------ features

func _build_plaza() -> void:
	_flat_ring("inlay_d", 29.3, 30.6, 0.04)
	_flat_ring("inlay", 30.6, 31.1, 0.04)
	_flat_ring("inlay_d", 17.4, 17.9, 0.04)
	_flat_ring("inlay_d", 0.0, 1.1, 0.05, 24)
	# Five-pointed star: one point per element.
	var buf := _buf("decal", "inlay")
	var star: Array = []
	for i in 10:
		var a := -PI * 0.5 + TAU * i / 10.0
		var r := 16.0 if i % 2 == 0 else 6.6
		star.append(Vector3(cos(a) * r, 0.04, sin(a) * r))
	for i in 10:
		_emit(buf, Vector3(0, 0.04, 0), star[i], star[(i + 1) % 10], Vector3.UP, false)
	# Standing stones between the star points.
	for i in 5:
		var a := -PI * 0.5 + TAU * (i + 0.5) / 5.0
		var c := Vector2(cos(a), sin(a)) * 33.5
		var top := _rng.randf_range(4.6, 6.2)
		_rock(_blob(c, 1.25, 1.0, a, 6, 0.1), -1.0, top, P_TOWER, 1.1, {"ledge": 0.25, "detail": 0.0})
		_stones.append(Vector3(c.x, top, c.y))
		_feet.append(Vector3(c.x, c.y, 1.5))


func _spire(x: float, z: float, height: float, radius: float, kind: int, o := {}) -> void:
	var prof: Array = [P_PINN, P_HOODOO, P_TOWER][kind]
	var base := _h(x, z)
	var opts := o.duplicate()
	if not opts.has("ledge"):
		opts["ledge"] = clampf(radius / 6.0, 0.25, 1.0)
	if not opts.has("wobble"):
		opts["wobble"] = radius * (0.16 if kind == 1 else 0.1)
	var sides := 7 + _rng.randi_range(0, 2)
	_rock(_blob(Vector2(x, z), radius, radius * _rng.randf_range(0.78, 1.0), _rng.randf() * TAU, sides, 0.13),
		base - 3.0, base + height, prof, radius, opts)
	if opts.get("far", 0) == 0:
		_feet.append(Vector3(x, z, radius * 1.4))


func _arch(a: Vector2, b: Vector2, apex: float, r_base: float, r_top: float) -> void:
	var ya := _h(a.x, a.y)
	var yb := _h(b.x, b.y)
	var path: Array = []
	var radii: Array = []
	var n := 18
	for i in n + 1:
		var u := float(i) / n
		var th := PI * u
		var c := cos(th)
		var hf := 0.5 - 0.5 * signf(c) * pow(absf(c), 0.72)
		var p := a.lerp(b, hf)
		var s := pow(sin(th), 0.55)
		path.append(Vector3(p.x, lerpf(ya, yb, u) - 2.5 + (apex + 2.5) * s, p.y))
		radii.append(lerpf(r_base, r_top, pow(sin(th), 0.8)))
	var along := (b - a).normalized()
	_anchors_extra.append(path[n / 2])
	_tube(path, radii, 7, Vector3(-along.y, 0, along.x), {"flat": 0.8})
	for p in [a, b]:
		_rock(_blob(p, r_base * 1.7, r_base * 1.4, _rng.randf() * TAU, 7, 0.12),
			_h(p.x, p.y) - 3.0, _h(p.x, p.y) + apex * 0.42, P_SPIRE, r_base * 1.6, {"ledge": 0.6})
		_feet.append(Vector3(p.x, p.y, r_base * 2.2))


## A tilted slab of strata: a launch ramp. `dir` is the uphill direction.
func _wedge(c: Vector2, dir: Vector2, length: float, width: float, angle_deg: float) -> void:
	dir = dir.normalized()
	var right := Vector2(-dir.y, dir.x)
	var base := _h(c.x, c.y) - 0.6
	var tn := tan(deg_to_rad(angle_deg))
	var top := base + 0.6 + length * tn
	var p0 := c - dir * length * 0.5
	var v := func(al: float, y: float, sd: float) -> Vector3:
		var q: Vector2 = p0 + dir * al + right * sd * width * 0.5
		return Vector3(q.x, y, q.y)
	var surf := func(al: float) -> float:
		return base + 0.6 + al * tn
	var cap := _buf("rock", "cap")
	_emit(cap, v.call(0.0, surf.call(0.0), -1.0), v.call(0.0, surf.call(0.0), 1.0), v.call(length, top, 1.0), Vector3.UP, true)
	_emit(cap, v.call(0.0, surf.call(0.0), -1.0), v.call(length, top, 1.0), v.call(length, top, -1.0), Vector3.UP, true)
	var bi := _band_index(base)
	var ya := base
	while ya < top:
		var yb: float = minf(_band_y[bi + 1], top)
		var buf := _buf("rock", "r%d" % _band_c[bi])
		var a0 := clampf((ya - base - 0.6) / tn, 0.0, length)
		var a1 := clampf((yb - base - 0.6) / tn, 0.0, length)
		for sd in [-1.0, 1.0]:
			var out: Vector3 = Vector3(right.x, 0, right.y) * sd
			var q0: Vector3 = v.call(a0, ya, sd)
			var q1: Vector3 = v.call(length, ya, sd)
			var q2: Vector3 = v.call(length, yb, sd)
			var q3: Vector3 = v.call(a1, minf(yb, surf.call(a1)), sd)
			_emit(buf, q0, q1, q2, out, true)
			_emit(buf, q0, q2, q3, out, true)
			if a0 <= 0.0:
				var q4: Vector3 = v.call(0.0, minf(yb, surf.call(0.0)), sd)
				_emit(buf, q0, q3, q4, out, true)
		var back := Vector3(dir.x, 0, dir.y)
		_emit(buf, v.call(length, ya, -1.0), v.call(length, ya, 1.0), v.call(length, yb, 1.0), back, true)
		_emit(buf, v.call(length, ya, -1.0), v.call(length, yb, 1.0), v.call(length, yb, -1.0), back, true)
		ya = yb
		bi += 1
	_feet.append(Vector3(c.x, c.y, length * 0.6))


func _build_landmarks() -> void:
	# --- The Needle and its spiral staircase of floating islands
	_spire(NEEDLE.x, NEEDLE.y, 72.0, 10.0, 0)
	var a0 := atan2(75.0, 80.0) - 0.35
	for i in 25:
		var a := a0 + i * 0.47
		var top := 1.2 * (i + 1)
		var rad := 6.3 if i % 2 == 0 else 5.6
		if i == 24:
			rad = 8.5
		var c := NEEDLE + Vector2(cos(a), sin(a)) * (30.0 if i < 24 else 32.0)
		_rock(_blob(c, rad, rad, _rng.randf() * TAU, 9, 0.07), top - rad * 1.25, top, P_ISLE, rad,
			{"ledge": 0.3, "detail": 0.0})
		_islands.append(Vector3(c.x, top, c.y))
		if i % 3 == 1:
			_shrubs.append(Vector3(c.x + rad * 0.55, top, c.y - rad * 0.3))

	# --- West Mesa, split by the slot canyon
	var path: Array = []
	var z := 70.0
	while z >= -34.0:
		path.append(Vector2(-100.0 + 8.5 * sin((z - 18.0) / 46.0 * PI), z))
		z -= 6.5
	var gap := 4.4
	var east := PackedVector2Array()
	var west := PackedVector2Array()
	for p in path:
		east.append(p + Vector2(gap, 0))
		west.append(p - Vector2(gap, 0))
	var n := path.size()
	for i in range(n - 1, -1, -1):
		var p: Vector2 = path[i]
		var endk := 1.0 - 0.5 * float(i == 0 or i == n - 1)
		east.append(Vector2(lerpf(p.x + gap, -62.0 + _rng.randf_range(-2.5, 2.5), endk), p.y))
		west.append(Vector2(lerpf(p.x - gap, -141.0 + _rng.randf_range(-3.0, 3.0), endk), p.y))
	_rock(east, -3.0, 30.0, P_WALL, 10.0, {"ledge": 0.45})
	_rock(west, -3.0, 34.0, P_WALL, 10.0, {"ledge": 0.45})
	_feet.append(Vector3(-100, 18, 52))
	# chockstone bridge wedged across the top of the slot
	_rock(_blob(Vector2(-100, 18), 7.5, 3.0, 0.1, 7, 0.1), 25.0, 30.6, P_TOWER, 2.0, {"ledge": 0.3})

	# --- arches
	_arch(Vector2(-17, -62), Vector2(17, -62), 27.0, 4.6, 2.7)       # North Gate
	_arch(Vector2(-47, -10), Vector2(-45, 24), 22.0, 3.8, 2.3)       # West Gate, toward the mesa wall
	_arch(Vector2(-24, 121), Vector2(8, 117), 24.0, 4.0, 2.4)        # south double arch
	_arch(Vector2(8, 117), Vector2(34, 110), 16.0, 3.4, 2.1)
	var ca := _dune_point(135.0, 30.0)
	var cb := _dune_point(135.0, -30.0)
	_arch(ca, cb, 46.0, 4.6, 2.8)                                    # over the dune chute

	# --- Table mesa and launch wedges
	_rock(_blob(Vector2(48, -128), 38.0, 19.0, 0.08, 10, 0.07), -3.0, 30.0, P_MESA, 16.0)
	for fx in [22.0, 48.0, 74.0]:
		_feet.append(Vector3(fx, -128, 21))
	_wedge(Vector2(0, -30), Vector2(0, -1), 14.0, 8.0, 20.0)
	_wedge(Vector2(16, -41), Vector2(0, -1), 16.0, 8.0, 28.0)
	_wedge(Vector2(40, 128), Vector2(-1, 0.08), 13.0, 8.0, 22.0)

	# --- one lone hoodoo out on the salt flats: a turning post, and the only anchor out there
	_spire(6.0, 74.0, 34.0, 4.6, 1)
	_spires.append(Vector3(6.0, 34.0, 74.0))

	# --- spires flanking the dune chute (anchors to swing down it)
	var side := 1.0
	for s in [30.0, 62.0, 96.0, 170.0, 205.0, 240.0]:
		var p := _dune_point(s, 27.0 * side)
		_spire(p.x, p.y, _rng.randf_range(30.0, 40.0), _rng.randf_range(3.4, 4.4), 1 if side > 0 else 0)
		_spires.append(Vector3(p.x, _h(p.x, p.y) + 32.0, p.y))
		side = -side


func _free(x: float, z: float, rad: float) -> bool:
	if absf(x) > 143.0 or absf(z) > 143.0:
		return false
	if x * x + z * z < 41.0 * 41.0:
		return false
	if _dune(x, z) > 0.6 and absf(_ld) < 23.0:
		return false       # keep the chute itself clear; the dune's flanks may carry rock
	if x > -148.0 and x < -56.0 and z > -40.0 and z < 76.0:
		return false
	if Vector2(x, z).distance_to(OASIS) < 27.0 or Vector2(x, z).distance_to(NEEDLE) < 43.0:
		return false
	if x > -34.0 and x < 44.0 and z > 46.0 and z < 104.0:
		return false
	if x > -12.0 and x < 28.0 and z > -56.0 and z < -18.0:
		return false
	for f in _feet:
		if Vector2(x - f.x, z - f.y).length() < f.z + rad + 6.0:
			return false
	return true


func _build_anchors() -> void:
	# Tall anchors on a jittered hex grid (about 30 m apart) wherever the ground is not reserved
	# for a feature, so a tendril can always reach the next one. Heights grow toward the rim.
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
	for sp in _spires:
		placed.append(Vector2(sp.x, sp.z))
	for cand in cands:
		var x: float = cand.x
		var z: float = cand.y
		if not _free(x, z, 4.0):
			continue
		var near := false
		for q in placed:
			if q.distance_to(cand) < 27.0:
				near = true
				break
		if near:
			continue
		placed.append(cand)
		var rr := sqrt(x * x + z * z)
		var ring := [24.0, 32.0 + rr * 0.14]
		var kind := 0
		var roll := _rng.randf()
		if roll > 0.82:
			kind = 2
		elif roll > 0.5:
			kind = 1
		var height := _rng.randf_range(ring[0], ring[1])
		var radius := _rng.randf_range(3.2, 4.8) + (1.6 if kind == 2 else 0.0)
		var lean := Vector2.ZERO
		if kind == 0 and _rng.randf() < 0.4:
			lean = Vector2.from_angle(_rng.randf() * TAU) * height * 0.16
		_spire(x, z, height, radius, kind, {"lean": lean})
		_spires.append(Vector3(x + lean.x, _h(x, z) + height, z + lean.y))
		# small companions set the tempo at the base (large / medium / small scales)
		for j in _rng.randi_range(0, 2):
			var ca := _rng.randf() * TAU
			var cd := radius + _rng.randf_range(3.0, 6.5)
			var cx := x + cos(ca) * cd
			var cz := z + sin(ca) * cd
			if cx * cx + cz * cz > 48.0 * 48.0 and (_dune(cx, cz) < 0.3 or absf(_ld) > 23.0):
				_spire(cx, cz, _rng.randf_range(5.0, 12.0), _rng.randf_range(1.2, 2.0), 1 if j == 0 else 0)

	print("World anchors: ", _spires.size())
	# Rock bridges between a few neighbouring spire tops: overhangs to swing under.
	var made := 0
	for i in _spires.size():
		if made >= 5:
			break
		for j in range(i + 1, _spires.size()):
			var a: Vector3 = _spires[i]
			var b: Vector3 = _spires[j]
			var d := Vector2(a.x - b.x, a.z - b.z).length()
			if d < 24.0 or d > 38.0 or _rng.randf() < 0.45:
				continue
			var y := minf(a.y, b.y) * 0.8
			var pa := Vector3(a.x, y, a.z)
			var pb := Vector3(b.x, y, b.z)
			var path: Array = []
			var radii: Array = []
			for k in 9:
				var u := k / 8.0
				path.append(pa.lerp(pb, u) + Vector3.UP * sin(u * PI) * 3.0)
				radii.append(1.9 - 0.6 * sin(u * PI))
			_tube(path, radii, 6, Vector3.UP, {"flat": 0.7})
			made += 1
			break


func _build_rim() -> void:
	# The basin wall: a ring of overlapping mesas that keeps the player in and frames the sky.
	var count := 15
	for i in count:
		var a := TAU * (i + 0.3) / count
		var r := 176.0 + _rng.randf_range(-7.0, 9.0)
		var c := Vector2(cos(a), sin(a)) * r
		var height := _rng.randf_range(38.0, 64.0)
		_rock(_blob(c, 30.0 + _rng.randf_range(0.0, 6.0), 52.0, a, 11, 0.1),
			-4.0, height, P_MESA, 22.0)
		# a second, lower terrace in front of some of them: steps the wall down toward the basin
		if i % 3 == 0:
			var c2 := c * 0.86
			if _free(c2.x * 0.95, c2.y * 0.95, 14.0):
				_rock(_blob(c2, 13.0, 22.0, a + 0.3, 8, 0.12), -4.0, height * 0.45, P_MESA, 9.0)
				_feet.append(Vector3(c2.x, c2.y, 20.0))


func _build_far() -> void:
	# Background layers: no collision, colours pre-hazed (lighter and cooler with distance).
	for i in 13:
		var a := TAU * i / 13.0 + _rng.randf_range(-0.15, 0.15)
		var r := _rng.randf_range(270.0, 380.0)
		var c := Vector2(cos(a), sin(a)) * r
		var butte := _rng.randf() < 0.4
		var rad := _rng.randf_range(16.0, 26.0) if butte else _rng.randf_range(40.0, 75.0)
		_rock(_blob(c, rad, rad * _rng.randf_range(0.6, 1.0), _rng.randf() * TAU, 9, 0.1),
			-4.0, _rng.randf_range(55.0, 95.0), P_TOWER if butte else P_MESA, rad * 0.5, {"far": 1})
	for i in 16:
		var a := TAU * i / 16.0 + _rng.randf_range(-0.15, 0.15)
		var r := _rng.randf_range(430.0, 680.0)
		var c := Vector2(cos(a), sin(a)) * r
		if absf(c.x - 30.0) < 170.0 and c.y < -380.0:
			continue
		var rad := _rng.randf_range(50.0, 130.0)
		_rock(_blob(c, rad, rad * _rng.randf_range(0.5, 0.9), _rng.randf() * TAU, 9, 0.1),
			-4.0, _rng.randf_range(70.0, 150.0), P_MESA, rad * 0.45, {"far": 2})
	# The one landmark you can see from everywhere: a split peak due north of the spawn.
	_rock(_blob(Vector2(10, -600), 120.0, 80.0, 0.2, 9, 0.1), -4.0, 250.0, P_SPIRE, 105.0, {"far": 2})
	_rock(_blob(Vector2(105, -610), 70.0, 60.0, 0.5, 8, 0.1), -4.0, 165.0, P_SPIRE, 60.0, {"far": 2})
	_rock(_blob(Vector2(-110, -590), 110.0, 70.0, -0.2, 9, 0.1), -4.0, 90.0, P_MESA, 50.0, {"far": 2})


func _build_oasis() -> void:
	_flat_ring("water", 0.0, 19.2, -0.42, 40, OASIS, "water")
	_flat_ring("shore", 19.0, 19.7, -0.40, 40, OASIS, "decal")
	for i in 9:
		var a := TAU * i / 9.0 + _rng.randf_range(-0.25, 0.25)
		var r := _rng.randf_range(21.0, 27.0)
		var base := OASIS + Vector2(cos(a), sin(a)) * r
		var y := _h(base.x, base.y) - 0.5
		var height := _rng.randf_range(7.0, 11.5)
		var bend := Vector2.from_angle(a + _rng.randf_range(-1.0, 1.0)) * _rng.randf_range(1.0, 3.2)
		var path: Array = []
		var radii: Array = []
		for k in 7:
			var u := k / 6.0
			path.append(Vector3(base.x + bend.x * u * u, y + height * u, base.y + bend.y * u * u))
			radii.append(lerpf(0.42, 0.22, u))
		_tube(path, radii, 6, Vector3(1, 0, 0.3), {"group": "veg", "key": "trunk", "collide": false})
		var crown: Vector3 = path[6]
		var fb := _buf("veg", "teal" if i % 3 else "sage")
		for f in 8:
			var fa := TAU * f / 8.0 + _rng.randf_range(-0.2, 0.2)
			var dir := Vector3(cos(fa), 0, sin(fa))
			var sidev := Vector3(-dir.z, 0, dir.x)
			var flen := _rng.randf_range(3.2, 4.6)
			var prev_c := crown
			var prev_w := 0.15
			for s in range(1, 6):
				var u := s / 5.0
				var c := crown + dir * flen * u + Vector3.UP * (1.5 * sin(u * 2.2) - 2.4 * u * u)
				var wd := 0.75 * sin(u * PI) + 0.04
				for flip in [1.0, -1.0]:
					_emit(fb, prev_c - sidev * prev_w, prev_c + sidev * prev_w, c + sidev * wd, Vector3.UP * flip, false)
					_emit(fb, prev_c - sidev * prev_w, c + sidev * wd, c - sidev * wd, Vector3.UP * flip, false)
				prev_c = c
				prev_w = wd
		_shrubs.append(Vector3(base.x + 1.5, y + 0.5, base.y - 1.0))
		_tufts.append(Vector3(base.x - 1.2, y + 0.5, base.y + 1.4))


# ------------------------------------------------------------------ props (MultiMesh, no collision)

func _scatter_props() -> void:
	# Talus boulders, shrubs and grass hug the feet of the rocks, so running lanes stay clean.
	for f in _feet:
		var count := int(clampf(f.z * 0.9, 3.0, 16.0))
		for i in count:
			var a := _rng.randf() * TAU
			var d: float = f.z * _rng.randf_range(0.85, 1.25) + 0.6
			var x: float = f.x + cos(a) * d
			var z: float = f.y + sin(a) * d
			if x * x + z * z < 33.0 * 33.0 or absf(x) > 150.0 or absf(z) > 150.0:
				continue
			var p := Vector3(x, _h(x, z), z)
			var roll := _rng.randf()
			if roll < 0.4:
				_boulders.append(p)
			elif roll < 0.72:
				_shrubs.append(p)
			else:
				_tufts.append(p)
	for i in 420:
		var x := _rng.randf_range(-148.0, 148.0)
		var z := _rng.randf_range(-148.0, 148.0)
		if x * x + z * z < 40.0 * 40.0 or _dune(x, z) > 0.2:
			continue
		if x > -42.0 and x < 52.0 and z > 40.0 and z < 108.0:
			continue
		if x > -108.0 and x < -92.0 and z > -34.0 and z < 70.0:
			continue
		if _noise.get_noise_2d(x * 2.0, z * 2.0) < 0.05:
			continue
		var p := Vector3(x, _h(x, z), z)
		if _rng.randf() < 0.3:
			_shrubs.append(p)
		else:
			_tufts.append(p)

	var shrub := SphereMesh.new()
	shrub.radius = 0.5
	shrub.height = 0.8
	shrub.radial_segments = 7
	shrub.rings = 3
	var xf: Array = []
	var xf2: Array = []
	for p in _shrubs:
		var target: Array = xf if _rng.randf() < 0.65 else xf2
		for j in _rng.randi_range(2, 4):
			var s := _rng.randf_range(0.7, 1.7)
			var o := Vector3(_rng.randf_range(-0.9, 0.9), 0.15 * s, _rng.randf_range(-0.9, 0.9))
			target.append(Transform3D(Basis().rotated(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s * 0.85, s)), p + o))
	_multimesh("Shrubs", shrub, PAL["sage"], xf)
	_multimesh("ShrubsDark", shrub, PAL["teal"], xf2)

	var rock := SphereMesh.new()
	rock.radius = 0.5
	rock.height = 0.8
	rock.radial_segments = 6
	rock.rings = 2
	xf = []
	xf2 = []
	for p in _boulders:
		var s := _rng.randf_range(0.5, 1.9)
		var b := Basis().rotated(Vector3.UP, _rng.randf() * TAU).rotated(Vector3.RIGHT, _rng.randf_range(-0.3, 0.3))
		b = b.scaled(Vector3(s * _rng.randf_range(0.8, 1.4), s * 0.75, s))
		(xf if _rng.randf() < 0.55 else xf2).append(Transform3D(b, p + Vector3.UP * 0.1 * s))
	_multimesh("Boulders", rock, PAL["r1"], xf)
	_multimesh("BouldersDark", rock, PAL["r4"], xf2)

	# Grass tuft: five thin three-sided blades.
	var tb := Buf.new()
	for k in 5:
		var a := TAU * k / 5.0 + 0.4
		var base := Vector3(cos(a), 0, sin(a)) * 0.16
		var tip := base * 2.6 + Vector3.UP * (0.75 + 0.2 * (k % 2))
		var w := 0.07
		var c0 := base + Vector3(w, 0, 0)
		var c1 := base + Vector3(-w * 0.5, 0, w * 0.87)
		var c2 := base + Vector3(-w * 0.5, 0, -w * 0.87)
		for t in [[c0, c1], [c1, c2], [c2, c0]]:
			var mid: Vector3 = (t[0] + t[1]) * 0.5 - base
			var n: Vector3 = (t[1] - t[0]).cross(tip - t[0])
			if n.dot(mid) < 0.0:
				n = -n
				tb.v.append_array([t[0], t[1], tip])
			else:
				tb.v.append_array([t[0], tip, t[1]])
			n = n.normalized()
			tb.n.append_array([n, n, n])
	var tuft := ArrayMesh.new()
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = tb.v
	arr[Mesh.ARRAY_NORMAL] = tb.n
	tuft.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	xf = []
	for p in _tufts:
		for j in _rng.randi_range(1, 3):
			var s := _rng.randf_range(0.8, 1.8)
			var o := Vector3(_rng.randf_range(-0.7, 0.7), 0, _rng.randf_range(-0.7, 0.7))
			xf.append(Transform3D(Basis().rotated(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s, s)), p + o))
	_multimesh("Tufts", tuft, PAL["teal"].lerp(PAL["sage"], 0.35), xf)


# ------------------------------------------------------------------ second pass: ruins, flora, cloth
# Everything below draws from _rng2 and is placed after the layout exists, so it can never move
# a spire or an arch. Props stay off the racing line (see _lane_ok) and only the stone columns
# have collision.

## True when (x, z) is at least `margin` metres from the course line and from the dune chute.
func _lane_ok(x: float, z: float, margin: float) -> bool:
	if _course_xz.is_empty():
		for p in course_points():
			_course_xz.append(Vector2(p.x, p.z))
	var q := Vector2(x, z)
	var n := _course_xz.size()
	for i in n:
		var a := _course_xz[i]
		var b := _course_xz[(i + 1) % n]
		var ab := b - a
		var t := clampf((q - a).dot(ab) / maxf(ab.length_squared(), 0.001), 0.0, 1.0)
		if q.distance_to(a + ab * t) < margin:
			return false
	if _dune(x, z) > 0.2 and absf(_ld) < 24.0:
		return false
	return true


func _in_rock_foot(x: float, z: float, k: float) -> bool:
	for f in _feet:
		if Vector2(x - f.x, z - f.y).length() < f.z * k:
			return true
	return false


## Upright prism with a flat or tilted top. `tilt` (x, z slope) breaks the top off at an angle.
func _prism(group: String, key: String, c: Vector3, r: float, h: float, sides: int, rot: float,
		collide: bool, tilt := Vector2.ZERO, r_top := -1.0) -> void:
	var buf := _buf(group, key)
	if r_top < 0.0:
		r_top = r
	var lo := PackedVector3Array()
	var hi := PackedVector3Array()
	for k in sides:
		var a := rot + TAU * k / sides
		var d := Vector3(cos(a), 0, sin(a))
		lo.append(c + d * r)
		hi.append(c + d * r_top + Vector3.UP * (h + (d.x * tilt.x + d.z * tilt.y) * r_top))
	var top_c := c + Vector3.UP * h
	for k in sides:
		var k2 := (k + 1) % sides
		var out := (lo[k] + lo[k2]) * 0.5 - c
		_emit(buf, lo[k], lo[k2], hi[k2], out, collide)
		_emit(buf, lo[k], hi[k2], hi[k], out, collide)
		_emit(buf, top_c, hi[k], hi[k2], Vector3.UP, collide)


## A six-sided column of the old builders (the earth kit's hexagons, long weathered).
func _column(x: float, z: float, y: float, h: float, r: float, broken: bool) -> Vector3:
	var rot := _rng2.randf() * TAU
	_prism("prop", "ruin_d", Vector3(x, y - 0.6, z), r * 1.45, 1.0, 6, rot, true)
	var tilt := Vector2.ZERO
	if broken:
		tilt = Vector2.from_angle(_rng2.randf() * TAU) * _rng2.randf_range(0.35, 0.8)
	_prism("prop", "ruin", Vector3(x, y + 0.4, z), r, h - 0.4, 6, rot, true, tilt, r * 0.93)
	# two thin dark drums: the joints between column sections
	for t in [0.36, 0.7]:
		if h * t > 1.2 and (not broken or t < 0.5):
			_prism("prop", "ruin_d", Vector3(x, y + h * t, z), r * 1.02, 0.14, 6, rot, false)
	if not broken:
		_prism("prop", "ruin_d", Vector3(x, y + h, z), r * 1.02, 0.3, 6, rot, true, Vector2.ZERO, r * 1.3)
		_prism("prop", "ruin", Vector3(x, y + h + 0.3, z), r * 1.3, 0.28, 6, rot, true)
		return Vector3(x, y + h + 0.58, z)
	return Vector3(x, y + h, z)


func _lintel(a: Vector3, b: Vector3) -> void:
	var d := (b - a)
	d.y = 0.0
	var side := Vector3(-d.z, 0, d.x).normalized() * 0.55
	var ext := d.normalized() * 0.7
	var buf := _buf("prop", "ruin")
	var p := [a - ext - side, b + ext - side, b + ext + side, a - ext + side]
	var q: Array = []
	for v in p:
		q.append(v + Vector3.UP * 0.7)
	var mid: Vector3 = (a + b) * 0.5 + Vector3.UP * 0.35
	for k in 4:
		var k2 := (k + 1) % 4
		var out: Vector3 = (p[k] + p[k2]) * 0.5 - mid
		_emit(buf, p[k], p[k2], q[k2], out, true)
		_emit(buf, p[k], q[k2], q[k], out, true)
	_emit(buf, q[0], q[1], q[2], Vector3.UP, true)
	_emit(buf, q[0], q[2], q[3], Vector3.UP, true)
	_emit(buf, p[0], p[1], p[2], Vector3.DOWN, true)
	_emit(buf, p[0], p[2], p[3], Vector3.DOWN, true)


func _build_ruins() -> void:
	# 1. A ring on top of the table mesa: something to find for whoever climbs it.
	var tops: Array = []
	for i in 7:
		var a := TAU * i / 7.0 + 0.3
		var broken := i == 2 or i == 5
		tops.append(_column(48.0 + cos(a) * 8.5, -128.0 + sin(a) * 7.0, 30.0,
			3.2 if broken else 5.6, 0.8, broken))
	_lintel(tops[0], tops[1])
	_lintel(tops[3], tops[4])
	_flat_ring("inlay_d", 3.4, 3.9, 30.06, 7, Vector2(48, -128))
	# 2. A short avenue from the plaza to the West Gate arch (10 m wide: room to run through).
	var k := 0
	for xz in [Vector2(-37, 1.5), Vector2(-37, 12.5), Vector2(-42.5, 1.5), Vector2(-42.5, 12.5)]:
		_column(xz.x, xz.y, _h(xz.x, xz.y), 2.2 if k == 1 else 5.0, 0.75, k == 1)
		_feet.append(Vector3(xz.x, xz.y, 1.2))
		k += 1
	# 3. Three columns on the quiet south shore of the oasis.
	k = 0
	for deg in [72.0, 97.0, 121.0]:
		var c := OASIS + Vector2.from_angle(deg_to_rad(deg)) * 30.0
		if not _in_rock_foot(c.x, c.y, 1.0) and _lane_ok(c.x, c.y, 8.0):
			_column(c.x, c.y, _h(c.x, c.y), [5.2, 2.6, 4.4][k], 0.8, k == 1)
			_feet.append(Vector3(c.x, c.y, 1.2))
		k += 1


## Thin three-sided spikes fanned around a centre: grass, agave, ocotillo, reeds.
## Returns [mesh, tips].
func _spike_mesh(count: int, ring_r: float, tip_r: float, tip_h: float, w: float, alt: float) -> Array:
	var tb := Buf.new()
	var tips: Array = []
	for k in count:
		var a := TAU * k / count + 0.4 + _rng2.randf_range(-0.15, 0.15)
		var dir := Vector3(cos(a), 0, sin(a))
		var base := dir * ring_r
		var tip := dir * tip_r * _rng2.randf_range(0.8, 1.15) + Vector3.UP * tip_h * (1.0 - alt * (k % 2))
		tips.append(tip)
		var side := Vector3(-dir.z, 0, dir.x)
		var c0 := base + side * w
		var c1 := base - side * w
		var c2 := base + dir * w * 0.5 + Vector3.UP * w * 0.9
		for t in [[c0, c1], [c1, c2], [c2, c0]]:
			var mid: Vector3 = (t[0] + t[1]) * 0.5 - (c0 + c1 + c2) / 3.0
			var n: Vector3 = (t[1] - t[0]).cross(tip - t[0])
			if n.dot(mid) < 0.0:
				n = -n
				tb.v.append_array([t[0], t[1], tip])
			else:
				tb.v.append_array([t[0], tip, t[1]])
			n = n.normalized()
			tb.n.append_array([n, n, n])
	return [_buf_mesh(tb), tips]


## Small double pyramids at the given points (blossoms, cattail heads).
func _bud_mesh(points: Array, r: float, h: float) -> ArrayMesh:
	var tb := Buf.new()
	for p in points:
		var ring: Array = []
		for k in 4:
			var a := TAU * k / 4.0
			ring.append(p + Vector3(cos(a) * r, 0, sin(a) * r))
		for k in 4:
			for apex in [p + Vector3.UP * h, p - Vector3.UP * h * 0.6]:
				var a0: Vector3 = ring[k]
				var a1: Vector3 = ring[(k + 1) % 4]
				var n: Vector3 = (a1 - a0).cross(apex - a0)
				if n.dot((a0 + a1) * 0.5 - p) < 0.0:
					n = -n
					tb.v.append_array([a0, a1, apex])
				else:
					tb.v.append_array([a0, apex, a1])
				n = n.normalized()
				tb.n.append_array([n, n, n])
	return _buf_mesh(tb)


func _buf_mesh(b: Buf) -> ArrayMesh:
	var m := ArrayMesh.new()
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = b.v
	arr[Mesh.ARRAY_NORMAL] = b.n
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


func _xf(p: Vector3, s: float, squash := 1.0) -> Transform3D:
	return Transform3D(Basis().rotated(Vector3.UP, _rng2.randf() * TAU).scaled(Vector3(s, s * squash, s)), p)


func _scatter_flora() -> void:
	var agave: Array = []
	var barrel: Array = []
	var ocotillo: Array = []
	var bush: Array = []
	var reed: Array = []
	var cairn: Array = []
	for i in 2600:
		var x := _rng2.randf_range(-146.0, 146.0)
		var z := _rng2.randf_range(-146.0, 146.0)
		var roll := _rng2.randf()
		var s := _rng2.randf_range(0.75, 1.5)
		if x * x + z * z < 43.0 * 43.0 or x * x + z * z > 150.0 * 150.0:
			continue
		if x > -148.0 and x < -56.0 and z > -40.0 and z < 76.0:
			continue                                              # the canyon mesa (tops done below)
		if x > -44.0 and x < 54.0 and z > 38.0 and z < 112.0:
			continue                                              # salt flats stay bare
		if Vector2(x, z).distance_to(OASIS) < 21.0 or Vector2(x, z).distance_to(NEEDLE) < 14.0:
			continue
		# plants grow in drifts, not evenly: only where a slow noise is high
		if _noise.get_noise_2d(x * 1.6 + 300.0, z * 1.6 - 120.0) < 0.12:
			continue
		if _in_rock_foot(x, z, 0.98) or not _lane_ok(x, z, 9.0):
			continue
		var p := Vector3(x, _h(x, z), z)
		if roll < 0.34:
			agave.append(_xf(p, s))
		elif roll < 0.52:
			for j in _rng2.randi_range(1, 3):
				var o := Vector3(_rng2.randf_range(-1.0, 1.0), 0, _rng2.randf_range(-1.0, 1.0)) * float(j > 0)
				barrel.append(_xf(p + o + Vector3.UP * 0.3 * s, s * _rng2.randf_range(0.6, 1.0), 1.25))
		elif roll < 0.67:
			ocotillo.append(_xf(p, s))
		else:
			bush.append(_xf(p + Vector3.UP * 0.3 * s, s * 1.1, 0.8))
	# mesa tops: a little life up where the climbers go
	for i in 46:
		var west := i % 2 == 0
		var x := _rng2.randf_range(-134.0, -117.0) if west else _rng2.randf_range(-84.0, -69.0)
		var z := _rng2.randf_range(-18.0, 54.0)
		var p := Vector3(x, 34.0 if west else 30.0, z)
		var r := _rng2.randf()
		if r < 0.4:
			agave.append(_xf(p, _rng2.randf_range(0.8, 1.4)))
		elif r < 0.7:
			bush.append(_xf(p + Vector3.UP * 0.3, _rng2.randf_range(0.8, 1.3), 0.8))
		else:
			_tufts_extra.append(p)
	for i in 14:
		var a := _rng2.randf() * TAU
		var q := Vector2(48, -128) + Vector2(cos(a) * 26.0, sin(a) * 11.0) * sqrt(_rng2.randf())
		if q.distance_to(Vector2(48, -128)) > 11.5:
			(agave if i % 2 == 0 else bush).append(_xf(Vector3(q.x, 30.0 + 0.3 * float(i % 2), q.y), 1.1, 1.0 if i % 2 == 0 else 0.8))
	# reeds round the oasis, leaving the north shore (where the course crosses) open
	for i in 30:
		var a := _rng2.randf() * TAU
		var d := Vector2.from_angle(a)
		if d.dot(Vector2(0.2, -0.98)) > 0.45:
			continue
		var q := OASIS + d * _rng2.randf_range(17.6, 20.4)
		for j in _rng2.randi_range(1, 3):
			reed.append(_xf(Vector3(q.x + _rng2.randf_range(-0.6, 0.6), -0.55, q.y + _rng2.randf_range(-0.6, 0.6)), _rng2.randf_range(0.8, 1.3)))
	# lily pads
	var lb := _buf("decal", "sage")
	for i in 11:
		var a := _rng2.randf() * TAU
		var d := Vector2.from_angle(a)
		if d.dot(Vector2(0.2, -0.98)) > 0.3:
			continue
		var q := OASIS + d * _rng2.randf_range(6.0, 16.0)
		var r := _rng2.randf_range(0.45, 0.95)
		var rot := _rng2.randf() * TAU
		for k2 in 7:        # a disc with one wedge missing
			var a0 := rot + TAU * k2 / 8.0
			var a1 := rot + TAU * (k2 + 1) / 8.0
			_emit(lb, Vector3(q.x, -0.4, q.y), Vector3(q.x + cos(a0) * r, -0.4, q.y + sin(a0) * r),
				Vector3(q.x + cos(a1) * r, -0.4, q.y + sin(a1) * r), Vector3.UP, false)
	# cairns: small trail markers beside the ground gates, on the outside of the line
	var pts := course_points()
	for gi in [3, 7, 8, 10, 18]:
		if gi >= pts.size():
			continue
		var c: Vector3 = pts[gi]
		var dir: Vector3 = (pts[(gi + 1) % pts.size()] - pts[gi - 1])
		var side := Vector3(-dir.z, 0, dir.x).normalized()
		for sgn in [-1.0, 1.0]:
			var q: Vector3 = c + side * sgn * 6.2
			if _in_rock_foot(q.x, q.z, 1.0):
				continue
			var y := _h(q.x, q.z)
			var sz := 0.95
			for k2 in 4:
				var b := Basis().rotated(Vector3.UP, _rng2.randf() * TAU).scaled(Vector3(sz * 1.25, sz * 0.62, sz * 1.1))
				cairn.append(Transform3D(b, Vector3(q.x + _rng2.randf_range(-0.08, 0.08), y + 0.2 * sz, q.z)))
				y += 0.46 * sz
				sz *= 0.76

	var am: Array = _spike_mesh(11, 0.12, 0.85, 0.95, 0.17, 0.45)
	_multimesh("Agave", am[0], PAL["sage"].lerp(PAL["teal"], 0.3), agave)
	var om: Array = _spike_mesh(6, 0.1, 0.95, 3.3, 0.1, 0.25)
	_multimesh("Ocotillo", om[0], PAL["trunk"].lerp(PAL["sage"], 0.45), ocotillo)
	_multimesh("OcotilloBloom", _bud_mesh(om[1], 0.21, 0.6), PAL["bloom"], ocotillo)
	var rm: Array = _spike_mesh(7, 0.2, 0.42, 2.1, 0.085, 0.3)
	_multimesh("Reeds", rm[0], PAL["sage"], reed)
	_multimesh("ReedHeads", _bud_mesh(rm[1].slice(0, 4), 0.07, 0.3), PAL["trunk"], reed)
	var ball := SphereMesh.new()
	ball.radius = 0.5
	ball.height = 1.0
	ball.radial_segments = 8
	ball.rings = 3
	_multimesh("Barrel", ball, PAL["teal"].lerp(PAL["sage"], 0.25), barrel)
	var tops: Array = []
	for t in barrel:
		tops.append(Transform3D(t.basis * 0.3, t.origin + t.basis.y * 0.5))
	_multimesh("BarrelBloom", ball, PAL["bloom"], tops)
	var rough := SphereMesh.new()
	rough.radius = 0.5
	rough.height = 0.9
	rough.radial_segments = 6
	rough.rings = 2
	_multimesh("DryBush", rough, PAL["straw"], bush)
	_multimesh("Cairns", rough, PAL["r4"].lerp(PAL["r1"], 0.4), cairn)
	if not _tufts_extra.is_empty():
		var tm: Array = _spike_mesh(5, 0.16, 0.45, 0.85, 0.07, 0.2)
		var txf: Array = []
		for p in _tufts_extra:
			txf.append(_xf(p, _rng2.randf_range(0.9, 1.7)))
		_multimesh("TuftsHigh", tm[0], PAL["teal"].lerp(PAL["sage"], 0.35), txf)


# ---- cloth: pennant lines, element banners on the plaza stones, kites

func _cloth_tri(a: Vector3, b: Vector3, c: Vector3, col: Color, wa: float, wb: float, wc: float, phase: float) -> void:
	var n := (b - a).cross(c - a)
	if n.length_squared() < 1e-10:
		return
	n = n.normalized()
	_cloth.v.append_array([a, b, c])
	_cloth.n.append_array([n, n, n])
	_cloth_c.append_array([col, col, col])
	_cloth_uv.append_array([Vector2(wa, phase), Vector2(wb, phase), Vector2(wc, phase)])


## Rope as two crossed ribbons. w0 / w1 = how much each end sways.
func _rope(a: Vector3, b: Vector3, w0: float, w1: float, phase: float, width := 0.05) -> void:
	var d := (b - a).normalized()
	var s1 := d.cross(Vector3.UP)
	if s1.length() < 0.05:
		s1 = Vector3.RIGHT
	s1 = s1.normalized() * width
	var s2 := d.cross(s1).normalized() * width
	var col: Color = PAL["rope"]
	for sd in [s1, s2]:
		_cloth_tri(a - sd, a + sd, b + sd, col, w0, w0, w1, phase)
		_cloth_tri(a - sd, b + sd, b - sd, col, w0, w1, w1, phase)


## A line of pennants sagging between a and b. Returns nothing; cloth only, no collision.
func _pennants(a: Vector3, b: Vector3, sag: float, big := 1.0) -> void:
	var length := a.distance_to(b)
	var count := maxi(4, int(length / (1.25 * big)))
	var prev := a
	var phase := _rng2.randf() * TAU
	var d := (b - a)
	d.y = 0.0
	d = d.normalized()
	for i in range(1, count + 1):
		var t := float(i) / count
		var p := a.lerp(b, t) - Vector3.UP * sag * 4.0 * t * (1.0 - t)
		var w := 0.25 * sin(t * PI)
		_rope(prev, p, 0.25 * sin((t - 1.0 / count) * PI), w, phase + t * 9.0)
		if i < count:
			var col: Color = CLOTH[(i - 1) % 5]
			var mid := prev.lerp(p, 0.5)
			var half := prev.distance_to(p) * 0.36
			var dirv := (p - prev).normalized()
			var drop := 1.25 * big * (1.0 if i % 2 == 0 else 0.8)
			_cloth_tri(mid - dirv * half, mid + dirv * half, mid - Vector3.UP * drop,
				col, w, w, w + 1.0, phase + t * 9.0)
		prev = p


func _banner(top: Vector3, col: Color, facing: float) -> void:
	# pole, crossbar and a long two-tailed banner
	_prism("prop", "rope", top - Vector3.UP * 0.4, 0.08, 4.6, 5, 0.0, false)
	var pt := top + Vector3.UP * 4.1
	var side := Vector3(cos(facing), 0, sin(facing))
	_rope(pt, pt + side * 1.25, 0.0, 0.0, 0.0, 0.05)
	var phase := _rng2.randf() * TAU
	var x0 := pt + side * 0.18
	var x1 := pt + side * 1.2
	var rows := 5
	var h := 3.0
	for r in rows:
		var t0 := float(r) / rows
		var t1 := float(r + 1) / rows
		var a := x0 - Vector3.UP * h * t0
		var b := x1 - Vector3.UP * h * t0
		var c := x1 - Vector3.UP * h * t1
		var d := x0 - Vector3.UP * h * t1
		_cloth_tri(a, b, c, col, t0 * 1.3, t0 * 1.3, t1 * 1.3, phase)
		_cloth_tri(a, c, d, col, t0 * 1.3, t1 * 1.3, t1 * 1.3, phase)
	# swallow tail and a pale stripe at the top
	var e0 := x0 - Vector3.UP * h
	var e1 := x1 - Vector3.UP * h
	var em := (e0 + e1) * 0.5
	_cloth_tri(e0, em, e0 - Vector3.UP * 0.8, col, 1.3, 1.3, 1.7, phase)
	_cloth_tri(em, e1, e1 - Vector3.UP * 0.8, col, 1.3, 1.3, 1.7, phase)
	var lift := side.cross(Vector3.UP).normalized() * 0.02
	for sg in [-1.0, 1.0]:
		var o: Vector3 = lift * sg
		_cloth_tri(x0 - Vector3.UP * 0.35 + o, x1 - Vector3.UP * 0.35 + o, x1 - Vector3.UP * 0.6 + o, CLOTH[5], 0.15, 0.15, 0.26, phase)
		_cloth_tri(x0 - Vector3.UP * 0.35 + o, x1 - Vector3.UP * 0.6 + o, x0 - Vector3.UP * 0.6 + o, CLOTH[5], 0.15, 0.26, 0.26, phase)


func _kite(anchor: Vector3, at: Vector3, col: Color, col2: Color) -> void:
	var phase := _rng2.randf() * TAU
	# string, sagging a little
	var prev := anchor
	for i in range(1, 9):
		var t := i / 8.0
		var p := anchor.lerp(at, t) - Vector3.UP * 5.0 * t * (1.0 - t)
		_rope(prev, p, (t - 0.125) * 4.0, t * 4.0, phase, 0.035)
		prev = p
	var away := (at - anchor)
	away.y = 0.0
	away = away.normalized()
	var side := Vector3(-away.z, 0, away.x)
	var up := (Vector3.UP * 0.8 - away * 0.6).normalized()
	var top := at + up * 2.2
	var bot := at - up * 3.0
	var l := at - side * 1.7 + up * 0.5
	var r := at + side * 1.7 + up * 0.5
	var mid := at + up * 0.5
	_cloth_tri(top, l, mid, col, 4.0, 4.0, 4.0, phase)
	_cloth_tri(top, mid, r, col2, 4.0, 4.0, 4.0, phase)
	_cloth_tri(l, bot, mid, col2, 4.0, 4.0, 4.0, phase)
	_cloth_tri(mid, bot, r, col, 4.0, 4.0, 4.0, phase)
	# tail of bows
	var tp := bot
	for i in 5:
		var np := tp - up * 1.5 - away * 0.5 + Vector3.DOWN * 0.5
		_rope(tp, np, 4.0 + i, 5.0 + i, phase, 0.04)
		_cloth_tri(np - side * 0.45 + up * 0.25, np - side * 0.45 - up * 0.25, np, CLOTH[i % 5], 5.0 + i, 5.0 + i, 5.0 + i, phase)
		_cloth_tri(np + side * 0.45 + up * 0.25, np, np + side * 0.45 - up * 0.25, CLOTH[i % 5], 5.0 + i, 5.0 + i, 5.0 + i, phase)
		tp = np


func _build_cloth() -> void:
	# One banner per element on the plaza's standing stones (the star has a point for each).
	for i in _stones.size():
		var st: Vector3 = _stones[i]
		_banner(st, CLOTH[i % 5], atan2(st.z, st.x) + PI * 0.5)
	# Pennants high under the North Gate, well above the gate ring and the kicker's arc.
	_pennants(Vector3(-13.5, 15.5, -62.0), Vector3(13.5, 15.5, -62.0), 2.2, 1.25)
	# The lone hoodoo on the flats, dressed like a festival pole: three lines to pegs on the
	# north side, away from the course line that passes to its south.
	for deg in [205.0, 270.0, 335.0]:
		var d := Vector2.from_angle(deg_to_rad(deg))
		var peg := Vector3(6.0 + d.x * 24.0, 0.0, 74.0 + d.y * 24.0)
		_prism("prop", "rope", peg - Vector3.UP * 0.3, 0.1, 1.5, 5, 0.0, false)
		_pennants(Vector3(6.0 + d.x * 2.6, 27.0, 74.0 + d.y * 2.6), peg + Vector3.UP * 1.1, 1.6, 1.3)
	# Across the mouth of the slot canyon, rim to rim.
	_pennants(Vector3(-114.5, 33.2, 69.0), Vector3(-93.0, 29.4, 69.0), 3.0, 1.3)
	# Kites flown from the high places.
	_kite(Vector3(48, 36, -128), Vector3(70, 84, -112), CLOTH[0], CLOTH[5])
	_kite(Vector3(NEEDLE.x, 72, NEEDLE.y), Vector3(-62, 108, -92), CLOTH[2], CLOTH[1])
	_kite(Vector3(-125, 34, 20), Vector3(-108, 80, 44), CLOTH[3], CLOTH[5])
	_kite(Vector3(6, 34, 74), Vector3(30, 78, 66), CLOTH[4], CLOTH[1])


const CLOTH_SHADER := "
shader_type spatial;
render_mode unshaded, cull_disabled;
// Flat cloth with a two-tone wash and a lazy flap. UV.x = how free that vertex is (0 = tied),
// UV.y = phase. No textures, no lights.
uniform vec3 sun_dir = vec3(-0.2, 0.78, 0.6);
uniform vec3 shade : source_color = vec3(0.74, 0.71, 0.88);
varying float lit;
void vertex() {
	float w = UV.x;
	float ph = UV.y;
	float s = sin(TIME * 2.3 + ph + w * 2.1) + 0.45 * sin(TIME * 5.1 + ph * 1.7 + w * 4.0);
	vec3 n = normalize(NORMAL);
	VERTEX += n * s * min(w, 4.0) * 0.16 + vec3(0.0, 1.0, 0.0) * sin(TIME * 1.3 + ph) * max(w - 3.0, 0.0) * 0.5;
	lit = abs(dot(n, normalize(sun_dir)));
}
void fragment() {
	ALBEDO = COLOR.rgb * mix(shade, vec3(1.0), smoothstep(0.22, 0.3, lit));
}
"


func _commit_cloth() -> void:
	if _cloth.v.is_empty():
		return
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = _cloth.v
	arr[Mesh.ARRAY_NORMAL] = _cloth.n
	arr[Mesh.ARRAY_COLOR] = _cloth_c
	arr[Mesh.ARRAY_TEX_UV] = _cloth_uv
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var sh := Shader.new()
	sh.code = CLOTH_SHADER
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("sun_dir", SUN_DIR.normalized())
	var mi := MeshInstance3D.new()
	mi.name = "Mesh_cloth"
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = 3.0
	add_child(mi)


func _multimesh(node_name: String, mesh: Mesh, color: Color, xforms: Array) -> void:
	if xforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	if OS.get_cmdline_user_args().has("--wstats"):
		print("World multimesh ", node_name, ": ", xforms.size(), " x ", mesh.get_faces().size() / 3, " tris")
	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.material_override = Style.wash(color)
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)


func course_is_loop() -> bool:
	return true


func course_medals() -> Array:
	var pts := course_points()
	var length := 0.0
	for i in pts.size():
		length += pts[i].distance_to(pts[(i + 1) % pts.size()])
	return [snappedf(length / 15.0, 1.0), snappedf(length / 11.0, 1.0), snappedf(length / 7.5, 1.0)]

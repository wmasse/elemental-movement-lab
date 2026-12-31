extends Node3D
## The map: "Sunwash Basin", a sun-bleached canyon bowl built entirely in code.
##
## Layout (x = east, z = south; the player spawns at the origin facing north, -Z):
##   plaza            (0, 0)         flat inlaid circle, radius 30
##   kicker wedges    (0,-30) (16,-40) and (30,127)
##   North Gate arch  (0,-62)        apex 27 m
##   The Needle       (-80,-75)      72 m spire with a 22-island spiral staircase around it
##   Slot canyon      x ~ -100, z 64 .. -28, cut through the West Mesa (30 m walls)
##   Oasis            (-55, 95)      shallow pool with palms
##   Salt flats       x -40..50, z 40..110   open and dead flat
##   Great Dune       crest (102,-25) y ~ 25; north ramp up, long chute south to (50,124)
##   Table mesa       (48,-128)      flat-topped, 30 m
##   anchor spires    rings at r ~ 62 / 102 / 135 around the plaza, 24-50 m tall
## Public: spawn_point(), course_points(), height_at(x, z).

const Style = preload("res://scripts/style/style.gd")

const HORIZON := Color(0.98, 0.89, 0.76)
const ZENITH := Color(0.33, 0.60, 0.72)
const HAZE := Color(0.86, 0.86, 0.90)
const SUN_DIR := Vector3(-0.5, 0.72, 0.48)

const PAL := {
	"sand_w": Color(0.70, 0.60, 0.50),
	"sand_b": Color(0.85, 0.73, 0.58),
	"sand_a": Color(0.91, 0.81, 0.65),
	"sand_c": Color(0.96, 0.89, 0.75),
	"inlay": Color(0.90, 0.81, 0.68),
	"inlay_d": Color(0.70, 0.56, 0.53),
	"r0": Color(0.91, 0.84, 0.73),   # bleached bone
	"r1": Color(0.84, 0.69, 0.59),   # buff
	"r2": Color(0.75, 0.56, 0.53),   # dusty rose
	"r3": Color(0.49, 0.37, 0.42),   # thin dark varnish band
	"r4": Color(0.64, 0.51, 0.56),   # plum grey
	"cap": Color(0.94, 0.88, 0.77),
	"sage": Color(0.60, 0.70, 0.54),
	"teal": Color(0.27, 0.52, 0.48),
	"trunk": Color(0.58, 0.45, 0.41),
	"water": Color(0.36, 0.76, 0.72),
	"shore": Color(0.80, 0.90, 0.84),
}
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
var _noise := FastNoiseLite.new()
var _band_y := PackedFloat32Array()
var _band_c := PackedInt32Array()
var _feet: Array = []      # Vector3(x, z, radius) of every solid rock footprint
var _spires: Array = []    # Vector3(x, top_y, z) of the anchor spires
var _islands: Array = []   # top centres of the spiral islands
var _dune_len: Array = []
var _ld := 0.0             # last dune query: signed lateral distance
var _lh := 0.0             # last dune query: ridge height
var _shrubs: Array = []
var _tufts: Array = []
var _boulders: Array = []


func spawn_point() -> Vector3:
	return Vector3(0, 2, 0)


func height_at(x: float, z: float) -> float:
	return _h(x, z)


## Point on the Great Dune's centre line: s = metres from its north foot (crest ~100, end ~268).
func dune_point(s: float) -> Vector3:
	var p := _dune_point(s, 0.0)
	return Vector3(p.x, _h(p.x, p.y), p.y)


func course_points() -> Array:
	var pts: Array = []
	for p in [Vector2(0, -16), Vector2(0, -62), Vector2(58, -92), _dune_point(14.0, 0.0)]:
		pts.append(Vector3(p.x, _h(p.x, p.y) + 1.5, p.y))
	pts.insert(1, Vector3(0, 6.3, -36.0))                       # lip of the first kicker
	for p in [_dune_point(100.0, 0.0), _dune_point(165.0, 0.0), _dune_point(236.0, 0.0), Vector2(8, 96),
			Vector2(-52, 80), Vector2(-100, 60), Vector2(-100, 18), Vector2(-100, -24)]:
		pts.append(Vector3(p.x, _h(p.x, p.y) + 1.5, p.y))
	if _islands.size() >= 25:
		pts.append(_islands[11] + Vector3(0, 1.5, 0))
		pts.append(_islands[24] + Vector3(0, 1.5, 0))
	pts.append(Vector3(-34, 1.5, -30))
	pts.append(Vector3(0, 1.5, 8))
	return pts


func _ready() -> void:
	var t0 := Time.get_ticks_msec()
	_rng.seed = 20261231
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

	_commit("ground", false, true)
	_commit("decal", false, false)
	_commit("rock", true, true)
	_commit("far", false, false)
	_commit("veg", true, false)
	_commit("water", false, false)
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
			style_script.call("set_sky_colors", HORIZON.lerp(HAZE, 0.35), ZENITH)
		elif m["name"] == "set_haze":
			style_script.call("set_haze", 0.0016, 70.0, 0.8)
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
		c = c.lerp(HAZE, 0.42 if parts[1] == "1" else 0.68)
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


func _commit(group: String, shadows: bool, receive_only_note: bool) -> void:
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
	var wob := _rng.randf_range(-0.9, 0.9)
	var n := pts.size()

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
		for i in n:
			var pa := pts[i] - vn[i] * ia + lean * ta * ta
			var pb := pts[i] - vn[i] * ib + lean * tb * tb
			ra.append(Vector3(pa.x, ya, pa.y))
			rb.append(Vector3(pb.x, yb2, pb.y))
		for i in n:
			var i2 := (i + 1) % n
			var e := pts[i2] - pts[i]
			var out := Vector3(e.y, 0.0, -e.x) * sgn
			_emit(buf, ra[i], ra[i2], rb[i2], out, collide)
			_emit(buf, ra[i], rb[i2], rb[i], out, collide)
		var last := j == ys.size() - 2
		var top_buf := _buf(group, cap_key + suffix) if last else buf
		for k in range(0, tri.size(), 3):
			_emit(top_buf, rb[tri[k]], rb[tri[k + 1]], rb[tri[k + 2]], Vector3.UP, collide)
			if far == 0:
				_emit(buf, ra[tri[k]], ra[tri[k + 1]], ra[tri[k + 2]], Vector3.DOWN, collide)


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
			_emit(buf, a, b, c, out, collide)
			_emit(buf, a, c, d, out, collide)
	for e in [0, last]:
		var key2 := fixed if fixed != "" else "r%d" % _band_c[_band_index(path[e].y)]
		var buf2 := _buf(group, key2)
		var dir: Vector3 = path[e] - path[1 if e == 0 else last - 1]
		for k in range(1, sides - 1):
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
		_rock(_blob(c, 1.25, 1.0, a, 6, 0.1), -1.0, _rng.randf_range(4.6, 6.2), P_TOWER, 1.1, {"ledge": 0.25})
		_feet.append(Vector3(c.x, c.y, 1.5))


func _spire(x: float, z: float, height: float, radius: float, kind: int, o := {}) -> void:
	var prof: Array = [P_SPIRE, P_HOODOO, P_TOWER][kind]
	var base := _h(x, z)
	var opts := o.duplicate()
	if not opts.has("ledge"):
		opts["ledge"] = clampf(radius / 6.0, 0.25, 1.0)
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
			{"ledge": 0.3})
		_islands.append(Vector3(c.x, top, c.y))
		if i % 3 == 1:
			_shrubs.append(Vector3(c.x + rad * 0.55, top, c.y - rad * 0.3))

	# --- West Mesa, split by the slot canyon
	var path: Array = []
	var z := 70.0
	while z >= -34.0:
		path.append(Vector2(-100.0 + 8.5 * sin((z - 18.0) / 46.0 * PI), z))
		z -= 6.5
	var gap := 3.6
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


func _multimesh(node_name: String, mesh: Mesh, color: Color, xforms: Array) -> void:
	if xforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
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

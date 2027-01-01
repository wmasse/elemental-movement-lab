extends Node3D
## Shared plumbing for the code-built maps under scripts/world/<name>/world.gd: triangle
## buffers per colour, one merged mesh per group, one concave collider for rock and one for
## ground, banded "strata" solids, tubes, boxes, lathes, a toned heightfield and props.
## A map `extends` this file, fills PAL / bands in _ready() and implements _h() and _tone().
## Dev: run with "-- --wstats" to print triangle counts per mesh.

const Style = preload("res://scripts/style/style.gd")


class Buf:
	var v := PackedVector3Array()
	var n := PackedVector3Array()


var PAL := {}                       # colour key -> Color
var HAZE := Color(0.86, 0.86, 0.90) # what far backdrop colours are pre-mixed toward
var FAR_MIX := [0.0, 0.3, 0.5]      # how much, for keys ending in @1 / @2
var MATS := {}                      # colour key -> Material (overrides the plain wash)

var _bufs := {}
var _col_rock := PackedVector3Array()
var _col_ground := PackedVector3Array()
var _rng := RandomNumberGenerator.new()
var _noise := FastNoiseLite.new()
var _bands := {}                    # palette prefix -> {"y", "c", "ledge"}
var _feet: Array = []               # Vector3(x, z, radius) of every solid footprint
var _plats: Array = []              # flat tops you can stand on: {"poly", "y", "box"}
var _anchors: Array = []            # Vector3 tops of tall things a tendril can grab


# ------------------------------------------------------------------ public API (same on every map)

func height_at(x: float, z: float) -> float:
	var y := _hc(x, z)
	var p := Vector2(x, z)
	for pl in _plats:
		if pl["y"] > y and pl["box"].has_point(p) and Geometry2D.is_point_in_polygon(p, pl["poly"]):
			y = pl["y"]
	return y


func course_is_loop() -> bool:
	return true


func course_points() -> Array:
	return []


## Gate centre standing on whatever is under (x, z): the whole 6.5 m ring clears the floor.
func _gate(x: float, z: float, lift := 3.9) -> Vector3:
	return Vector3(x, height_at(x, z) + lift, z)


# ------------------------------------------------------------------ terrain hooks

## True terrain height (may dip under a water sheet).
func _h(_x: float, _z: float) -> float:
	return 0.0


## Height you actually stand on.
func _hc(x: float, z: float) -> float:
	return _h(x, z)


## 0..1 tone that picks the ground colour band.
func _tone(_x: float, _z: float) -> float:
	return 0.5


# ------------------------------------------------------------------ sky and light

func _env(o: Dictionary) -> void:
	var sm := ShaderMaterial.new()
	sm.shader = load(o["sky"])
	var params: Dictionary = o.get("sky_params", {})
	for k in params:
		sm.set_shader_parameter(k, params[k])
	var sun_dir: Vector3 = o["sun_dir"]
	sm.set_shader_parameter("sun_dir", sun_dir.normalized())
	var sky := Sky.new()
	sky.sky_material = sm
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	sky.process_mode = Sky.PROCESS_MODE_QUALITY
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = o.get("ambient", Color(0.78, 0.74, 0.88))
	env.ambient_light_energy = 0.55
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment"
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.basis = Basis.looking_at(-sun_dir.normalized(), Vector3.UP)
	sun.light_color = o.get("sun_color", Color(1.0, 0.97, 0.9))
	sun.light_energy = o.get("sun_energy", 1.0)
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = o.get("shadow_dist", 260.0)
	sun.directional_shadow_blend_splits = true
	sun.shadow_normal_bias = 1.5
	add_child(sun)

	var haze: Array = o.get("haze", [0.0013, 70.0, 0.6])
	Style.set_sky_colors(o["haze_horizon"], o["haze_zenith"])
	Style.set_haze(haze[0], haze[1], haze[2])
	Style.set_shadow_tint(o.get("shadow_tint", Color(0.63, 0.67, 0.86)))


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
		c = c.lerp(HAZE, FAR_MIX[int(parts[1])])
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


func _quad(buf: Buf, a: Vector3, b: Vector3, c: Vector3, d: Vector3, out: Vector3, collide: bool) -> void:
	_emit(buf, a, b, c, out, collide)
	_emit(buf, a, c, d, out, collide)


func _commit(group: String, shadows: bool) -> void:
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
		var mat: Material = MATS[key] if MATS.has(key) else Style.wash(_color(key))
		mesh.surface_set_material(mesh.get_surface_count() - 1, mat)
	if mesh.get_surface_count() == 0:
		return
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
	if faces.is_empty():
		return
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

## A colour-band table for _rock(): thicknesses `th` and colour indices `ci` repeat upward
## from y_from; `ledge` is how far each colour index is recessed (m).
func _add_bands(prefix: String, th: Array, ci: Array, ledge: Array, y_from := -16.0, y_to := 320.0) -> void:
	var ys := PackedFloat32Array()
	var cs := PackedInt32Array()
	var y := y_from
	var i := 0
	while y < y_to:
		ys.append(y)
		cs.append(ci[i % ci.size()])
		y += th[i % th.size()]
		i += 1
	_bands[prefix] = {"y": ys, "c": cs, "ledge": ledge}


func _bidx(bd: Dictionary, y: float) -> int:
	var ys: PackedFloat32Array = bd["y"]
	return clampi(ys.bsearch(y) - 1, 0, ys.size() - 1)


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


func _rect(c: Vector2, hx: float, hz: float, rot := 0.0) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for q in [Vector2(-hx, -hz), Vector2(hx, -hz), Vector2(hx, hz), Vector2(-hx, hz)]:
		pts.append(q.rotated(rot) + c)
	return pts


func _ngon(c: Vector2, r: float, n: int, rot := 0.0) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n:
		pts.append(c + Vector2.from_angle(rot + TAU * i / n) * r)
	return pts


## A layered solid: the polygon `pts` (x,z) extruded from y0 to y1 in colour bands. `prof`
## gives the outline size against height (1 = the polygon, less = inset by size * (1 - v)).
## Options: pal (band table prefix), rel (bands measured from y0 instead of the world),
## wob (fixed band offset instead of a random one),
## far (0-2), collide, lean, ledge, cap (top colour key), wobble, group, plat (register the
## flat top for height_at), bottom (emit undersides).
func _rock(pts: PackedVector2Array, y0: float, y1: float, prof: Array, size: float, o := {}) -> void:
	var far: int = o.get("far", 0)
	var group: String = "far" if far > 0 else o.get("group", "rock")
	var suffix := "" if far == 0 else "@%d" % far
	var collide: bool = o.get("collide", far == 0)
	var lean: Vector2 = o.get("lean", Vector2.ZERO)
	var ledge_k: float = o.get("ledge", 1.0)
	var pal: String = o.get("pal", "r")
	var cap_key: String = o.get("cap", pal + "cap")
	var wobble: float = o.get("wobble", 0.0)
	var bottom: bool = o.get("bottom", far == 0)
	var bd: Dictionary = _bands[pal]
	var by: PackedFloat32Array = bd["y"]
	var bc: PackedInt32Array = bd["c"]
	var wob := _rng.randf_range(-0.9, 0.9)
	if o.get("rel", false):
		wob = y0
	elif o.has("wob"):
		wob = o["wob"]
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
	var bi := _bidx(bd, y0 - wob)
	while bi + 1 < by.size():
		var yb: float = by[bi + 1] + wob
		if yb >= y1 - 0.4:
			break
		if yb > ys[ys.size() - 1] + 0.4:
			ys.append(yb)
		bi += 1
	ys.append(y1)

	var span := maxf(y1 - y0, 0.001)
	var rb := PackedVector3Array()
	for j in ys.size() - 1:
		var ya: float = ys[j]
		var yb2: float = ys[j + 1]
		var ta := (ya - y0) / span
		var tb := (yb2 - y0) / span
		var cidx: int = bc[_bidx(bd, (ya + yb2) * 0.5 - wob)]
		var buf := _buf(group, "%s%d%s" % [pal, cidx, suffix])
		var ledge: float = bd["ledge"][cidx] * ledge_k
		var ia := size * (1.0 - _prof(prof, ta)) + ledge - 0.1 * ledge_k
		var ib := size * (1.0 - _prof(prof, tb)) + ledge + 0.1 * ledge_k
		var ra := PackedVector3Array()
		rb = PackedVector3Array()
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
		var last := j == ys.size() - 2
		var top_buf := _buf(group, cap_key + suffix) if last else buf
		for k in range(0, tri.size(), 3):
			_emit(top_buf, rb[tri[k]], rb[tri[k + 1]], rb[tri[k + 2]], Vector3.UP, collide)
			if bottom:
				_emit(buf, ra[tri[k]], ra[tri[k + 1]], ra[tri[k + 2]], Vector3.DOWN, collide)
	if o.get("plat", false) and collide:
		var poly := PackedVector2Array()
		var box := Rect2(rb[0].x, rb[0].z, 0.0, 0.0)
		for p3 in rb:
			poly.append(Vector2(p3.x, p3.z))
			box = box.expand(Vector2(p3.x, p3.z))
		_plats.append({"poly": poly, "y": y1, "box": box})


## A swept tube (arches, bridges, trunks, ropes). `side` is any vector not parallel to the
## path. Options: group, key (one colour; otherwise banded by height with `pal`), collide, flat.
func _tube(path: Array, radii: Array, sides: int, side: Vector3, o := {}) -> void:
	var group: String = o.get("group", "rock")
	var fixed: String = o.get("key", "")
	var collide: bool = o.get("collide", true)
	var flat: float = o.get("flat", 1.0)
	var pal: String = o.get("pal", "r")
	var rough: float = o.get("rough", 0.15)
	var mult: Array = []
	for k in sides:
		mult.append(_rng.randf_range(1.0 - rough, 1.0 + rough))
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
		var key := fixed
		if key == "":
			var bd: Dictionary = _bands[pal]
			key = "%s%d" % [pal, bd["c"][_bidx(bd, mid.y)]]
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
		var key2 := fixed
		if key2 == "":
			var bd2: Dictionary = _bands[pal]
			key2 = "%s%d" % [pal, bd2["c"][_bidx(bd2, path[e].y)]]
		var buf2 := _buf(group, key2)
		var dir: Vector3 = path[e] - path[1 if e == 0 else last - 1]
		for k in range(1, sides - 1):
			_emit(buf2, rings[e][0], rings[e][k], rings[e][k + 1], dir, collide)


## A box. `c` is its centre, `size` its full extents. Options: yaw, basis, group, collide,
## top (a different colour key for the +Y face).
func _box(key: String, c: Vector3, size: Vector3, o := {}) -> void:
	var bas: Basis = o.get("basis", Basis(Vector3.UP, o.get("yaw", 0.0)))
	var group: String = o.get("group", "rock")
	var collide: bool = o.get("collide", true)
	var buf := _buf(group, key)
	var top := _buf(group, o.get("top", key))
	var h := size * 0.5
	var ax := [bas.x, bas.y, bas.z]
	var hh := [h.x, h.y, h.z]
	for a in 3:
		var b := (a + 1) % 3
		var d := (a + 2) % 3
		for s in [-1.0, 1.0]:
			var o3: Vector3 = c + ax[a] * hh[a] * s
			var u: Vector3 = ax[b] * hh[b]
			var w: Vector3 = ax[d] * hh[d]
			_quad(top if (a == 1 and s > 0.0) else buf, o3 - u - w, o3 + u - w, o3 + u + w, o3 - u + w,
				ax[a] * s, collide)


## A sloping slab whose TOP surface runs from `a` to `b` (centre line), `width` wide.
func _slab(key: String, a: Vector3, b: Vector3, width: float, thick: float, o := {}) -> void:
	var f := (b - a).normalized()
	var r := f.cross(Vector3.UP).normalized()
	var u := r.cross(f).normalized()
	var o2 := o.duplicate()
	o2["basis"] = Basis(r, u, -f)
	_box(key, (a + b) * 0.5 - u * thick * 0.5, Vector3(width, thick, a.distance_to(b)), o2)


## A solid of revolution around a vertical axis at `base`. `prof` is [[y, radius], ...] going
## up. Options: group, collide, squash (z scale), rot.
func _lathe(key: String, base: Vector3, prof: Array, sides: int, o := {}) -> void:
	var group: String = o.get("group", "rock")
	var collide: bool = o.get("collide", true)
	var squash: float = o.get("squash", 1.0)
	var rot: float = o.get("rot", 0.0)
	var buf := _buf(group, key)
	var rings: Array = []
	for pr in prof:
		var ring := PackedVector3Array()
		for k in sides:
			var a := rot + TAU * k / sides
			ring.append(base + Vector3(cos(a) * pr[1], pr[0], sin(a) * pr[1] * squash))
		rings.append(ring)
	for i in prof.size() - 1:
		var mid: Vector3 = base + Vector3(0, (prof[i][0] + prof[i + 1][0]) * 0.5, 0)
		for k in sides:
			var k2 := (k + 1) % sides
			var a3: Vector3 = rings[i][k]
			var b3: Vector3 = rings[i][k2]
			var c3: Vector3 = rings[i + 1][k2]
			var d3: Vector3 = rings[i + 1][k]
			var out := (a3 + b3 + c3 + d3) * 0.25 - mid
			if absf(out.x) + absf(out.z) < 0.001:
				out = Vector3.UP if prof[i + 1][1] < prof[i][1] else Vector3.DOWN
			else:
				# a cone's faces point outward and up or down with the slope, never inward
				out.y = (prof[i][1] - prof[i + 1][1]) * 0.5
			_emit(buf, a3, b3, c3, out, collide)
			_emit(buf, a3, c3, d3, out, collide)
	var lastp := prof.size() - 1
	if prof[0][1] > 0.01:
		for k in range(1, sides - 1):
			_emit(buf, rings[0][0], rings[0][k], rings[0][k + 1], Vector3.DOWN, collide)
	if prof[lastp][1] > 0.01:
		for k in range(1, sides - 1):
			_emit(buf, rings[lastp][0], rings[lastp][k], rings[lastp][k + 1], Vector3.UP, collide)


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


# ------------------------------------------------------------------ ground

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


## The terrain: a gn x gn grid of `gs` metre cells centred on the origin, coloured in flat
## bands by _tone() (keys[i] where thr[i] <= tone < thr[i + 1]), colliding at _hc().
## `skip_below`: cells entirely under this height are not drawn (a water sheet hides them).
func _build_heightfield(gn: int, gs: float, keys: Array, thr: Array, skip_below := -1e9) -> void:
	var w := gn + 1
	var hs := PackedFloat32Array()
	var hc := PackedFloat32Array()
	var ts := PackedFloat32Array()
	hs.resize(w * w)
	hc.resize(w * w)
	ts.resize(w * w)
	var half := gn * gs * 0.5
	for iz in w:
		for ix in w:
			var x := ix * gs - half
			var z := iz * gs - half
			hs[iz * w + ix] = _h(x, z)
			hc[iz * w + ix] = _hc(x, z)
			ts[iz * w + ix] = _tone(x, z)
	var ns := PackedVector3Array()
	ns.resize(w * w)
	for iz in w:
		for ix in w:
			var l := hs[iz * w + maxi(ix - 1, 0)]
			var r := hs[iz * w + mini(ix + 1, gn)]
			var u := hs[maxi(iz - 1, 0) * w + ix]
			var d := hs[mini(iz + 1, gn) * w + ix]
			ns[iz * w + ix] = Vector3(l - r, 2.0 * gs, u - d).normalized()

	var bufs: Array = []
	for k in keys:
		bufs.append(_buf("ground", k))
	var nb := keys.size()
	var base := _col_ground.size()
	_col_ground.resize(base + gn * gn * 6)
	var ci := base
	for iz in gn:
		for ix in gn:
			var i00 := iz * w + ix
			var i10 := i00 + 1
			var i01 := i00 + w
			var i11 := i01 + 1
			var x0 := ix * gs - half
			var z0 := iz * gs - half
			# clockwise seen from above = front face up
			for tri in [[i00, i10, i11], [i00, i11, i01]]:
				var ia: int = tri[0]
				var ib: int = tri[1]
				var ic: int = tri[2]
				var xa := x0 + (gs if (ia == i10 or ia == i11) else 0.0)
				var za := z0 + (gs if (ia == i01 or ia == i11) else 0.0)
				var xb := x0 + (gs if (ib == i10 or ib == i11) else 0.0)
				var zb := z0 + (gs if (ib == i01 or ib == i11) else 0.0)
				var xc := x0 + (gs if (ic == i10 or ic == i11) else 0.0)
				var zc := z0 + (gs if (ic == i01 or ic == i11) else 0.0)
				_col_ground[ci] = Vector3(xa, hc[ia], za)
				_col_ground[ci + 1] = Vector3(xb, hc[ib], zb)
				_col_ground[ci + 2] = Vector3(xc, hc[ic], zc)
				ci += 3
				if maxf(hs[ia], maxf(hs[ib], hs[ic])) < skip_below:
					continue
				var a := Vector3(xa, hs[ia], za)
				var b := Vector3(xb, hs[ib], zb)
				var c := Vector3(xc, hs[ic], zc)
				var ta := ts[ia]
				var tb := ts[ib]
				var tc := ts[ic]
				var lo := minf(ta, minf(tb, tc))
				var hi := maxf(ta, maxf(tb, tc))
				for k in nb:
					if hi < thr[k] or lo >= thr[k + 1]:
						continue
					var buf: Buf = bufs[k]
					if lo >= thr[k] and hi < thr[k + 1]:
						buf.v.append(a)
						buf.v.append(b)
						buf.v.append(c)
						buf.n.append(ns[ia])
						buf.n.append(ns[ib])
						buf.n.append(ns[ic])
						break
					var poly := [[a, ns[ia], ta], [b, ns[ib], tb], [c, ns[ic], tc]]
					poly = _clip(poly, thr[k], true)
					poly = _clip(poly, thr[k + 1], false)
					for q in range(1, poly.size() - 1):
						buf.v.append(poly[0][0])
						buf.v.append(poly[q][0])
						buf.v.append(poly[q + 1][0])
						buf.n.append(poly[0][1])
						buf.n.append(poly[q][1])
						buf.n.append(poly[q + 1][1])


# ------------------------------------------------------------------ props

func _multimesh(node_name: String, mesh: Mesh, mat: Material, xforms: Array, shadows := false) -> void:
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
	mmi.material_override = mat
	mmi.cast_shadow = (GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	add_child(mmi)


## A mesh from one buffer of flat triangles (for MultiMesh props built with _emit-style code).
func _mesh_of(b: Buf) -> ArrayMesh:
	var m := ArrayMesh.new()
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = b.v
	arr[Mesh.ARRAY_NORMAL] = b.n
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


## Grass tuft: five thin three-sided blades.
func _tuft_mesh() -> ArrayMesh:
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
	return _mesh_of(tb)


## Distance from p to the polyline through `pts` (x,z of Vector3s), closed.
func _route_dist(p: Vector2, pts: Array) -> float:
	var best := 1e9
	var n := pts.size()
	for i in n:
		var a := Vector2(pts[i].x, pts[i].z)
		var b := Vector2(pts[(i + 1) % n].x, pts[(i + 1) % n].z)
		var ab := b - a
		var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
		best = minf(best, p.distance_to(a + ab * t))
	return best

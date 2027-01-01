extends RefCounted
## "Keepwalker": everything he builds, as real courses of cut stone. Meshes for earth_rock.gdshader of this
## folder (which also draws the joints, planks, iron and cloth):
##   pillar(size, variant)   a round tower on a square foot, its wall walk as wide as the collision box
##   wall(size, variant)     the wider pillars the ultimate leaves behind: lengths of city wall that join up
##   ramp(size, up, base)    a drawbridge: planks on beams, gate posts and chains at the hinge, piers below
##   wave(...)               the wall walk he surfs on (wave.gdshader)
##   prow_tower(), prow_gate()   the gatehouse that walks in front of it
##   grate(...)              the round portcullis of the slam
## Vertex data: COLOR = flat colour (linear), a = assemble delay (hinged parts: share of the swing);
## UV = metres from the middle of the face; UV2 = half width, kind + half height / 4;
## CUSTOM0 = centre of the stone it belongs to, random. Kinds: see the shader.

enum {STONE, CAP, DARK, CLOTH, WOOD, METAL, LAMP}
const HINGE := 10          # added to the kind of everything that swings down with the bridge

const GRANITE := Color(0.93, 0.86, 0.75)
const GRANITE_DK := Color(0.70, 0.57, 0.52)
const SAND := Color(0.93, 0.73, 0.48)
const BRICK := Color(0.80, 0.45, 0.30)       # the foundations stay canyon rock: still Odo's earth
const BRICK_DK := Color(0.63, 0.31, 0.23)
const GOLD := Color(0.95, 0.72, 0.22)
const IRON := Color(0.31, 0.29, 0.38)
const WOOD_A := Color(0.62, 0.39, 0.25)
const WOOD_B := Color(0.49, 0.30, 0.21)
const BLUE := Color(0.17, 0.37, 0.80)
const RED := Color(0.85, 0.22, 0.20)
const LIT := Color(1.0, 0.84, 0.42)
const INK := Color(0.20, 0.13, 0.20)


class Yard:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var cu := PackedFloat32Array()
	var idx := PackedInt32Array()
	var rng := RandomNumberGenerator.new()

	func quad(a: Vector3, b: Vector3, p: Vector3, d: Vector3, out: Vector3, col: Color, kind: float, centre: Vector3, rnd: float) -> void:
		var hw := ((b + p) * 0.5 - (a + d) * 0.5).length() * 0.5      # a b across, a d up
		var hh := ((d + p) * 0.5 - (a + b) * 0.5).length() * 0.5
		var nrm := (b - a).cross(d - a).normalized()
		if nrm.dot(out) < 0.0:
			nrm = -nrm
		var i := v.size()
		var pts := [a, b, p, d]
		var us := [Vector2(-hw, -hh), Vector2(hw, -hh), Vector2(hw, hh), Vector2(-hw, hh)]
		for k in 4:
			v.append(pts[k])
			n.append(nrm)
			c.append(col)
			uv.append(us[k])
			uv2.append(Vector2(hw, kind + minf(hh * 0.25, 0.98)))
			cu.append_array([centre.x, centre.y, centre.z, rnd])
		if (b - a).cross(p - a).dot(nrm) > 0.0:
			idx.append_array([i, i + 2, i + 1, i, i + 3, i + 2])
		else:
			idx.append_array([i, i + 1, i + 2, i, i + 2, i + 3])

	## A stone with the eight corners lo[4] and hi[4] (both going round); hi is its top.
	func stone(lo: Array, hi: Array, col: Color, delay: float, kind := 0.0, top_kind := 1.0, bottom := false) -> void:
		var cen := Vector3.ZERO
		for p in lo + hi:
			cen += p
		cen /= 8.0
		var rnd := rng.randf()
		var l := col.srgb_to_linear()
		l.a = delay
		for k in 4:
			var q := (k + 1) % 4
			quad(lo[k], lo[q], hi[q], hi[k], (lo[k] + lo[q] + hi[q] + hi[k]) * 0.25 - cen, l, kind, cen, rnd)
		var t := (col * 1.06).srgb_to_linear() if top_kind == 1.0 else l
		t.a = delay
		quad(hi[0], hi[1], hi[2], hi[3], (hi[0] + hi[2]) * 0.5 - cen, t, top_kind, cen, rnd)
		if bottom:
			quad(lo[0], lo[1], lo[2], lo[3], (lo[0] + lo[2]) * 0.5 - cen, l, kind, cen, rnd)

	## An upright block: half sizes h round `at`, turned by `b`.
	func block(at: Vector3, h: Vector3, col: Color, delay: float, kind := 0.0, top_kind := 1.0, b := Basis.IDENTITY, bottom := true) -> void:
		var lo := []
		var hi := []
		for q in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			lo.append(at + b * Vector3(q.x * h.x, -h.y, q.y * h.z))
			hi.append(at + b * Vector3(q.x * h.x, h.y, q.y * h.z))
		stone(lo, hi, col, delay, kind, top_kind, bottom)

	## A bar from a to b with a square section (chains, rails, poles).
	func bar(a: Vector3, b: Vector3, r: float, col: Color, da: float, db: float, kind: float, cen = null) -> void:
		var d := (b - a).normalized()
		var x := d.cross(Vector3.UP if absf(d.y) < 0.9 else Vector3.RIGHT).normalized() * r
		var z := d.cross(x).normalized() * r
		var l := col.srgb_to_linear()
		var c0: Vector3 = (a + b) * 0.5 if cen == null else cen
		var o := [x + z, x - z, -x - z, -x + z]
		for k in 4:
			var p: Vector3 = o[k]
			var q: Vector3 = o[(k + 1) % 4]
			var i := v.size()
			quad(a + p, a + q, b + q, b + p, p + q, l, kind, c0, 0.5)
			c[i].a = da
			c[i + 1].a = da
			c[i + 2].a = db
			c[i + 3].a = db

	## Cloth: from `o`, `across` its length away from the pole, `down` its height. Both sides, waves in the shader.
	## shape 0 = a swallow-tailed flag, 1 = a banner hanging from its top edge.
	func cloth(o: Vector3, across: Vector3, down: Vector3, col: Color, delay: float, shape: float, nx := 6, ny := 2, kind := 3.0) -> void:
		var l := col.srgb_to_linear()
		l.a = delay
		var nrm := across.cross(down).normalized()
		var rnd := rng.randf()
		for side in [1.0, -1.0]:
			var i0 := v.size()
			for i in nx + 1:
				for j in ny + 1:
					var s := Vector2(float(i) / nx, float(j) / ny)
					v.append(o + across * s.x + down * s.y)
					n.append(nrm * side)
					c.append(l)
					uv.append(s)
					uv2.append(Vector2(shape, kind))
					cu.append_array([o.x, o.y, o.z, rnd])
			for i in nx:
				for j in ny:
					var a := i0 + i * (ny + 1) + j
					var b := a + ny + 1
					var wind := [a, b, b + 1, a, b + 1, a + 1]
					if (v[b] - v[a]).cross(v[b + 1] - v[a]).dot(nrm * side) > 0.0:
						wind = [a, b + 1, b, a, a + 1, b + 1]
					idx.append_array(wind)

	func commit() -> ArrayMesh:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = v
		arrays[Mesh.ARRAY_NORMAL] = n
		arrays[Mesh.ARRAY_COLOR] = c
		arrays[Mesh.ARRAY_TEX_UV] = uv
		arrays[Mesh.ARRAY_TEX_UV2] = uv2
		arrays[Mesh.ARRAY_CUSTOM0] = cu
		arrays[Mesh.ARRAY_INDEX] = idx
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
		return mesh


static func _stone_col(y: Yard, deep := 0.0) -> Color:
	var r := y.rng.randf()
	var col := GRANITE
	if r < 0.14:
		col = GRANITE_DK
	elif r < 0.30:
		col = SAND
	if y.rng.randf() < deep:
		col = BRICK if y.rng.randf() < 0.7 else BRICK_DK
	var k := y.rng.randf_range(0.93, 1.05)
	return Color(col.r * k, col.g * k, col.b * k)


## Outline between a circle of radius r (sq 0) and a square of half width r (sq 1), at angle a.
static func _edge(a: float, r: float, sq: float) -> Vector3:
	var c := cos(a)
	var s := sin(a)
	var k := lerpf(1.0, 1.0 / maxf(absf(c), absf(s)), sq)
	return Vector3(c * r * k, 0.0, s * r * k)


## One course of stones round an outline.
static func _course(y: Yard, count: int, turn: float, y0: float, y1: float, r0: float, r1: float, sq0: float, sq1: float, depth: float,
		delay: float, deep := 0.0, jut := 0.03, bottom := false) -> void:
	for i in count:
		var a0 := TAU * (i + turn) / count
		var a1 := TAU * (i + 1 + turn) / count
		var out := y.rng.randf_range(0.0, jut)
		var lo := [_edge(a0, r0 + out, sq0), _edge(a1, r0 + out, sq0), _edge(a1, r0 - depth, sq0), _edge(a0, r0 - depth, sq0)]
		var hi := [_edge(a0, r1 + out, sq1), _edge(a1, r1 + out, sq1), _edge(a1, r1 - depth, sq1), _edge(a0, r1 - depth, sq1)]
		for k in 4:
			lo[k].y = y0
			hi[k].y = y1
		y.stone(lo, hi, _stone_col(y, deep), clampf(delay + y.rng.randf() * 0.10, 0.0, 1.0), 0.0, 1.0, bottom)


static func _merlon(y: Yard, at: Vector3, ang: float, w: float, h: float, d: float, delay: float) -> void:
	var b := Basis(Vector3.UP, ang)
	y.block(at + Vector3.UP * h * 0.5, Vector3(w * 0.5, h * 0.5, d * 0.5), _stone_col(y), delay, 0.0, 1.0, b, false)


## A lit arrow slit on a wall: `n` outward.
static func _slit(y: Yard, at: Vector3, n: Vector3, w: float, h: float, delay: float) -> void:
	var s := Vector3.UP.cross(n).normalized()
	var ink := INK.srgb_to_linear()
	ink.a = delay
	var lit := LIT.srgb_to_linear()
	lit.a = delay
	for e in [[w * 1.9, h * 1.16, 0.0, ink, DARK], [w, h, 0.015, lit, LAMP]]:
		var o: Vector3 = at + n * e[2]
		y.quad(o - s * e[0] - Vector3.UP * e[1], o + s * e[0] - Vector3.UP * e[1], o + s * e[0] + Vector3.UP * e[1], o - s * e[0] + Vector3.UP * e[1],
			n, e[3], e[4], at - n * 0.2, 0.5)


static func _flag(y: Yard, foot: Vector3, h: float, dir: Vector3, col: Color, size: Vector2) -> void:
	y.bar(foot, foot + Vector3.UP * h, 0.035, GOLD, 0.85, 0.85, METAL)
	y.block(foot + Vector3.UP * (h + 0.05), Vector3.ONE * 0.075, GOLD, 0.9, METAL, METAL, Basis(Vector3(1, 0, 1).normalized(), 0.8))
	y.cloth(foot + Vector3.UP * (h - 0.06), dir * size.x, Vector3.DOWN * size.y, col, 1.0, 0.0)


# ------------------------------------------------------------------ the tower

static func pillar(size: Vector3, variant: int) -> ArrayMesh:
	var y := Yard.new()
	y.rng.seed = 300 + variant
	var hw := size.x * 0.5
	var top := size.y * 0.5
	var bot := -top
	var dk := INK.srgb_to_linear()
	dk.a = 0.0
	# the heart, so joints never show daylight
	var core := []
	var core_t := []
	for k in 4:
		core.append(Vector3([-1, 1, 1, -1][k] * hw * 0.50, bot - 0.8, [-1, -1, 1, 1][k] * hw * 0.50))
		core_t.append(Vector3(core[k].x, top - 0.25, core[k].z))
	y.stone(core, core_t, GRANITE_DK, 0.72, DARK, CAP)
	# the foot: two square courses of canyon rock, sunk into whatever is under it
	var foot := bot + size.y * 0.14
	_course(y, 8, 0.0, bot - 0.8, bot + size.y * 0.07, hw - 0.04, hw - 0.04, 1.0, 1.0, 0.5, 0.0, 0.9)
	_course(y, 12, 0.5, bot + size.y * 0.07, foot, hw - 0.10, hw - 0.20, 1.0, 0.45, 0.6, 0.05, 0.55)
	# the round body, a little narrower toward the top
	var neck := top - 1.10
	var n := maxi(3, int(round((neck - foot) / 0.60)))
	for j in n:
		var t0 := float(j) / n
		var t1 := float(j + 1) / n
		_course(y, 11, 0.5 * (j % 2) + 0.1, lerpf(foot, neck, t0), lerpf(foot, neck, t1), lerpf(hw * 0.86, hw * 0.79, t0), lerpf(hw * 0.86, hw * 0.79, t1),
			0.0, 0.0, 0.45, 0.10 + 0.50 * t0, 0.30 * (1.0 - t0))
	# a gold string course, then corbels carrying the square wall walk
	for i in 16:
		var a := TAU * i / 16.0
		var b := TAU * (i + 1) / 16.0
		y.bar(_edge(a, hw * 0.83, 0.0) + Vector3.UP * neck, _edge(b, hw * 0.83, 0.0) + Vector3.UP * neck, 0.055, GOLD, 0.62, 0.62, METAL)
	for i in 12:
		var a := TAU * (i + 0.5) / 12.0
		var d := 0.13
		var lo := [_edge(a - d * 0.9, hw * 0.80, 0.0), _edge(a + d * 0.9, hw * 0.80, 0.0), _edge(a + d * 0.9, hw * 0.6, 0.0), _edge(a - d * 0.9, hw * 0.6, 0.0)]
		var hi := [_edge(a - d, hw - 0.05, 0.9), _edge(a + d, hw - 0.05, 0.9), _edge(a + d, hw * 0.6, 0.0), _edge(a - d, hw * 0.6, 0.0)]
		for k in 4:
			lo[k].y = neck + 0.08
			hi[k].y = top - 0.58
		y.stone(lo, hi, _stone_col(y), 0.66)
	_course(y, 12, 0.5, top - 0.58, top, hw - 0.03, hw - 0.01, 0.93, 0.95, 0.55, 0.72, 0.0, 0.03, true)
	# the floor of the wall walk: nine flagstones, flush with what he stands on
	var fl := (hw - 0.5) / 1.5
	for i in 3:
		for k in 3:
			y.block(Vector3((i - 1) * fl * 2.0 / 2.0 * 1.0, top - 0.12, (k - 1) * fl), Vector3(fl * 0.5, 0.12, fl * 0.5),
				SAND if (i + k) % 2 == 0 else GRANITE, 0.75, 0.0, 1.0, Basis.IDENTITY, false)
	for k in 8:
		var a := TAU * k / 8.0
		var p := _edge(a, hw - 0.17, 0.95)
		p.y = top
		_merlon(y, p, 0.0, 0.52, 0.36, 0.52 if k % 2 else 0.34, 0.88) if k % 4 != 0 else _merlon(y, p, PI * 0.5, 0.52, 0.36, 0.34, 0.88)
	for k in 4:
		var a := TAU * k / 4.0 + 0.1
		var o := Vector3(cos(a), 0.0, sin(a))
		_slit(y, o * (hw * 0.845) + Vector3.UP * lerpf(foot, neck, 0.62 if k % 2 else 0.40), o, 0.075, 0.34, 0.5)
	# a banner down one side, the flag on a corner
	var col := RED if variant % 2 == 0 else BLUE
	var o := Vector3(0.0, 0.0, 1.0)
	var at := o * (hw + 0.045) + Vector3(-0.42, top - 0.14, 0.0)
	y.cloth(at, Vector3(0.84, 0.0, 0.0), Vector3.DOWN * minf(2.3, size.y * 0.42), BLUE, 0.9, 1.0, 4, 6)
	y.bar(at + Vector3(-0.08, 0.03, 0.0), at + Vector3(0.92, 0.03, 0.0), 0.035, GOLD, 0.85, 0.85, METAL)
	_flag(y, Vector3(hw - 0.18, top + 0.30, -hw + 0.18), 1.55, Vector3(0.78, 0.0, 0.62).normalized(), col, Vector2(1.15, 0.62))
	return y.commit()


# ------------------------------------------------------------------ the city wall left by the ultimate

static func wall(size: Vector3, variant: int) -> ArrayMesh:
	var y := Yard.new()
	y.rng.seed = 500 + variant
	var hw := size.x * 0.5
	var hz := size.z * 0.5 + 0.02           # (neighbours stand shoulder to shoulder)
	var top := size.y * 0.5
	var bot := -top
	y.block(Vector3(0, -0.25, 0), Vector3(hw - 0.3, top + 0.05, hz - 0.15), GRANITE_DK, 0.72, DARK, CAP)
	var n := maxi(4, int(round(size.y / 0.66)))
	for j in n:
		var y0 := lerpf(bot, top, float(j) / n) - (0.8 if j == 0 else 0.0)
		var y1 := lerpf(bot, top, float(j + 1) / n)
		var deep := 0.85 if j < 2 else (0.25 if j == 2 else 0.0)
		var lap := 0.14 if j < 2 else (0.08 if j == n - 1 else 0.0)        # a footing, and the walk juts out a little
		var d := 0.08 + 0.62 * float(j) / n
		for s in [-1.0, 1.0]:
			var x1: float = hw - 0.14 + lap
			for k in 4 if j % 2 == 0 else 3:
				var wide := 4.0 if j % 2 == 0 else 3.0
				var z0 := lerpf(-hz, hz, k / wide)
				var z1 := lerpf(-hz, hz, (k + 1) / wide)
				var xo := x1 + y.rng.randf_range(0.0, 0.03)
				y.block(Vector3(s * (xo - 0.22), (y0 + y1) * 0.5, (z0 + z1) * 0.5), Vector3(0.22, (y1 - y0) * 0.5, (z1 - z0) * 0.5),
					_stone_col(y, deep), clampf(d + y.rng.randf() * 0.1, 0.0, 1.0), 0.0, 1.0, Basis.IDENTITY, false)
			for k in 2:
				var xo := lerpf(-hw + 0.5, hw - 0.5, (k + 0.5) / 2.0)
				y.block(Vector3(xo, (y0 + y1) * 0.5, s * (hz - 0.2)), Vector3((hw - 0.5) * 0.5, (y1 - y0) * 0.5, 0.2), _stone_col(y, deep), d, 0.0, 1.0, Basis.IDENTITY, false)
	# the walk
	for i in 3:
		for k in 3:
			y.block(Vector3((i - 1) * (hw - 0.45) / 1.5, top - 0.1, (k - 1) * hz / 1.5), Vector3((hw - 0.45) / 3.0, 0.1, hz / 3.0),
				SAND if (i + k) % 2 == 0 else GRANITE, 0.76, 0.0, 1.0, Basis.IDENTITY, false)
	for s in [-1.0, 1.0]:
		for k in 3:
			_merlon(y, Vector3(s * (hw - 0.20), top, lerpf(-hz, hz, (k + 0.5) / 3.0)), PI * 0.5, 0.78, 0.42, 0.36, 0.86)
		y.block(Vector3(s * (hw - 0.03), top - size.y / n - 0.03, 0), Vector3(0.07, 0.055, hz), GOLD, 0.7, METAL, METAL)
		if variant % 3 == 0:            # a buttress with a lit window
			y.block(Vector3(s * (hw - 0.02), bot + size.y * 0.36, 0), Vector3(0.20, size.y * 0.36, 0.42), _stone_col(y, 0.3), 0.5)
		elif variant % 3 == 1:
			y.cloth(Vector3(s * (hw + 0.10), top - size.y / n - 0.10, -0.55), Vector3(0, 0, 1.1), Vector3.DOWN * size.y * 0.44, RED if variant % 2 else BLUE, 0.9, 1.0, 4, 6)
		_slit(y, Vector3(s * (hw - 0.085), top - size.y * 0.42, -1.35), Vector3(s, 0, 0), 0.08, 0.36, 0.6)
		_slit(y, Vector3(s * (hw - 0.085), top - size.y * 0.42, 1.35), Vector3(s, 0, 0), 0.08, 0.36, 0.6)
	var side := 1.0 if variant % 2 == 0 else -1.0
	_flag(y, Vector3(side * (hw - 0.20), top + 0.38, 0.0), 1.9, Vector3(side * 0.35, 0.0, 1.0).normalized(), RED if variant % 2 == 0 else BLUE, Vector2(1.5, 0.78))
	return y.commit()


# ------------------------------------------------------------------ the drawbridge

static func ramp(size: Vector3, up: Vector3, base: float, variant: int) -> ArrayMesh:
	var y := Yard.new()
	y.rng.seed = 700 + variant
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var hz := size.z * 0.5
	var dh := 1.0 if up.z < 0.0 else -1.0             # local z of the low end
	var hk := float(HINGE if dh > 0.0 else HINGE * 2)
	var down := -up
	# the planks, laid across; their tops are the surface he runs on
	var n := 17
	for i in n:
		var z0 := lerpf(-hz, hz, (i + 0.03) / n)
		var z1 := lerpf(-hz, hz, (i + 0.97) / n)
		var col := WOOD_A if i % 2 == 0 else WOOD_B
		col = col * y.rng.randf_range(0.92, 1.08)
		y.block(Vector3(y.rng.randf_range(-0.03, 0.03), hy - 0.09, (z0 + z1) * 0.5), Vector3(hx - 0.10, 0.09, (z1 - z0) * 0.5), col, 1.0, WOOD + hk, WOOD + hk)
	# beams under them, gold-shod edges and straps, studs
	for x in [-hx + 0.55, 0.0, hx - 0.55]:
		y.block(Vector3(x, hy - 0.34, 0), Vector3(0.14, 0.16, hz - 0.1), WOOD_B * 0.9, 1.0, WOOD + hk, WOOD + hk)
	for s in [-1.0, 1.0]:
		y.block(Vector3(s * (hx - 0.06), hy - 0.13, 0), Vector3(0.06, 0.13, hz), GOLD, 1.0, METAL + hk, METAL + hk)
		y.block(Vector3(0, hy - 0.16, s * (hz - 0.05)), Vector3(hx, 0.15, 0.06), IRON, 1.0, METAL + hk, METAL + hk)
	for z in [-0.72, -0.24, 0.24, 0.72]:
		y.block(Vector3(0, hy - 0.085, z * hz), Vector3(hx - 0.12, 0.095, 0.10), GOLD * 0.92, 1.0, METAL + hk, METAL + hk)
		for k in 6:
			y.block(Vector3(lerpf(-hx + 0.4, hx - 0.4, k / 5.0), hy + 0.015, z * hz), Vector3(0.05, 0.02, 0.05), IRON, 1.0, METAL + hk, METAL + hk)
	# the gate at the hinge: two posts with battlements, standing upright in the world
	var fwd := (Vector3(0, 0, -dh) - up * Vector3(0, 0, -dh).dot(up)).normalized()
	var b := Basis(Vector3.RIGHT, up, Vector3.RIGHT.cross(up).normalized())
	for s in [-1.0, 1.0]:
		var at: Vector3 = Vector3(s * (hx - 0.24), hy, dh * (hz - 0.42))
		var low := -minf(base, 3.0) - 0.2
		var c0 := 5
		for j in c0:
			var h0 := lerpf(low, 1.25, float(j) / c0)
			var h1 := lerpf(low, 1.25, float(j + 1) / c0)
			y.block(at + up * (h0 + h1) * 0.5, Vector3(0.24 + 0.02 * (j % 2), (h1 - h0) * 0.5, 0.26 + 0.02 * ((j + 1) % 2)), _stone_col(y, 0.8 if j < 2 else 0.0), 0.1 + 0.12 * j, 0.0, 1.0, b, false)
		y.block(at + up * 1.32, Vector3(0.31, 0.07, 0.33), GRANITE, 0.6, 0.0, 1.0, b)
		for e in [-1.0, 1.0]:
			y.block(at + up * 1.49 + b.z * e * 0.19, Vector3(0.28, 0.10, 0.11), _stone_col(y), 0.7, 0.0, 1.0, b, false)
		_slit_b(y, at + up * 0.72, b.z * -1.0 if b.z.dot(fwd) > 0.0 else b.z, up, 0.06, 0.20, 0.6)
		# the chain from the post to the far third of the bridge
		var a0 := at + up * 1.18 + fwd * 0.28
		var a1 := Vector3(s * (hx - 0.05), hy - 0.02, -dh * hz * 0.10)
		var links := 13
		for k in links:
			var t0 := float(k) / links
			var t1 := float(k + 1.25) / links
			var sag := Vector3.UP * -0.18
			var p0 := a0.lerp(a1, t0) + sag * sin(PI * t0)
			var p1 := a0.lerp(a1, minf(t1, 1.0)) + sag * sin(PI * minf(t1, 1.0))
			var side := Vector3.RIGHT if k % 2 == 0 else (p1 - p0).cross(Vector3.RIGHT).normalized()
			for e in [-1.0, 1.0]:
				y.bar(p0 + side * 0.055 * e, p1 + side * 0.055 * e, 0.026, IRON, t0, minf(t1, 1.0), METAL + hk)
		y.block(a1 + Vector3(0, 0.03, 0), Vector3(0.09, 0.09, 0.09), GOLD, 1.0, METAL + hk, METAL + hk)
	# piers: they always reach the ground
	var foot := Vector3(0.0, hy, hz * dh)
	for f in [0.42, 0.90]:
		var at := Vector3(0, hy - 0.52, dh * lerpf(hz, -hz, f))
		var deep := maxf(0.5, (at - foot).dot(up) + base)
		var cnt := clampi(int(round(deep / 0.62)), 1, 14)
		for j in cnt:
			var h0 := deep * j / cnt
			var h1 := deep * (j + 1) / cnt
			var k := 1.0 + 0.10 * float(j) / maxf(cnt - 1, 1)
			for e in 3 if j % 2 == 0 else 2:
				var m := 3.0 if j % 2 == 0 else 2.0
				var w := (hx - 0.55) * k
				y.block(at + down * (h0 + h1) * 0.5 + Vector3.RIGHT * lerpf(-w, w, (e + 0.5) / m), Vector3(w / m, (h1 - h0) * 0.5, 0.42 * k),
					_stone_col(y, float(j) / cnt), 0.55 - 0.5 * float(j) / cnt, 0.0, 1.0, b, j == cnt - 1)
		y.block(at + up * 0.06, Vector3(hx - 0.35, 0.10, 0.55), GRANITE_DK, 0.6, 0.0, 1.0, b)
	var mesh := y.commit()
	mesh.custom_aabb = mesh.get_aabb().grow(4.0)        # (the swing)
	return mesh


static func _slit_b(y: Yard, at: Vector3, n: Vector3, up: Vector3, w: float, h: float, delay: float) -> void:
	var s := up.cross(n).normalized()
	var lit := LIT.srgb_to_linear()
	lit.a = delay
	var o := at + n * 0.295
	y.quad(o - s * w - up * h, o + s * w - up * h, o + s * w + up * h, o - s * w + up * h, n, lit, LAMP, at, 0.5)


# ------------------------------------------------------------------ the ultimate

## The wall walk under him: cells of `period` / rows metres that slide back and wrap (wave.gdshader).
## Here CUSTOM0 = cell centre x, what it is, cell centre z, random. What: 0 floor, 1 parapet without merlon,
## 2 parapet with one, 3 flag pole, 4 flag.
static func wave(period: float, rear: float, half_width: float) -> ArrayMesh:
	var y := Yard.new()
	y.rng.seed = 900
	var rows := 18
	var dz := period / rows
	var edge := half_width - 0.35
	for j in rows:
		var z := -(rear + (j + 0.5) * dz)
		var across := 5 if j % 2 == 0 else 6
		var w := (edge - 0.3) * 2.0 / across
		for i in across:
			var x := (i - (across - 1) * 0.5) * w
			_cell(y, x, z, w, dz, 0.0, SAND if y.rng.randf() < 0.35 else GRANITE)
		for s in [-1.0, 1.0]:
			_cell(y, s * edge, z, 0.62, dz * (0.72 if j % 2 == 0 else 1.0), 2.0 if j % 2 == 0 else 1.0, GRANITE)
			if j % 6 == (0 if s > 0.0 else 3) :
				_wave_flag(y, s * edge, z, RED if j % 4 < 2 else BLUE)
	var mesh := y.commit()
	mesh.custom_aabb = AABB(Vector3(-half_width - 3.0, -4.0, rear - 1.0), Vector3(half_width * 2.0 + 6.0, 12.0, period - 2.0 * rear))
	return mesh


static func _cell(y: Yard, x: float, z: float, w: float, d: float, what: float, tint: Color) -> void:
	var i := y.v.size()
	var col := tint * y.rng.randf_range(0.93, 1.04)
	y.block(Vector3(x, 0.5, z), Vector3(w * 0.5, 0.5, d * 0.5), col, 1.0, 0.0, 1.0, Basis.IDENTITY, false)
	var rnd := y.rng.randf()
	while i < y.v.size():
		y.cu[i * 4] = x
		y.cu[i * 4 + 1] = what
		y.cu[i * 4 + 2] = z
		y.cu[i * 4 + 3] = rnd
		i += 1


static func _wave_flag(y: Yard, x: float, z: float, col: Color) -> void:
	var i := y.v.size()
	y.bar(Vector3(x, 0, z), Vector3(x, 2.5, z), 0.045, GOLD, 1, 1, METAL)
	var mid := y.v.size()
	y.cloth(Vector3(x, 2.45, z), Vector3(signf(x) * 0.3, 0, 1.55), Vector3.DOWN * 0.85, col, 1.0, 0.0)
	var rnd := y.rng.randf()
	while i < y.v.size():
		y.cu[i * 4] = x
		y.cu[i * 4 + 1] = 3.0 if i < mid else 4.0
		y.cu[i * 4 + 2] = z
		y.cu[i * 4 + 3] = rnd
		i += 1


## One of the two towers that stamp along in front of the wave. Origin at the top of its wall walk.
static func prow_tower(s: float) -> ArrayMesh:
	var y := Yard.new()
	y.rng.seed = 950 + int(s)
	var r := 0.92
	y.block(Vector3(0, -3.0, 0), Vector3(r * 0.66, 2.9, r * 0.66), SAND, 0.0, DARK, CAP)
	for j in 8:
		var y1 := -0.62 - j * 0.58
		_course(y, 9, 0.5 * (j % 2), y1 - 0.58, y1, r * (1.0 + 0.035 * (j + 1)), r * (1.0 + 0.035 * j), 0.0, 0.0, 0.4, 0.0, 0.14 * j)
	_course(y, 10, 0.0, -0.62, 0.0, r + 0.02, r + 0.24, 0.0, 0.0, 0.5, 0.0)
	for i in 14:
		y.bar(_edge(TAU * i / 14.0, r + 0.08, 0.0) + Vector3.UP * -0.62, _edge(TAU * (i + 1) / 14.0, r + 0.08, 0.0) + Vector3.UP * -0.62, 0.06, GOLD, 0, 0, METAL)
	for i in 7:
		var a := TAU * (i + 0.5) / 7.0
		_merlon(y, _edge(a, r + 0.06, 0.0), -a + PI * 0.5, 0.50, 0.40, 0.30, 0.0)
	for k in 3:
		var a := -PI * 0.5 + (k - 1) * 1.1
		var o := Vector3(cos(a), 0, sin(a))
		_slit(y, o * (r * 1.09) + Vector3.UP * -1.5, o, 0.085, 0.36, 0.0)
	_flag(y, Vector3(s * 0.15, 0.0, 0.0), 1.5, Vector3(s * 0.2, 0, 1).normalized(), RED, Vector2(1.35, 0.72))
	return y.commit()


## The gate between them: an arch of stones and the portcullis in it. Origin at the top.
static func prow_gate() -> ArrayMesh:
	var y := Yard.new()
	y.rng.seed = 960
	for i in 5:
		y.block(Vector3((i - 2) * 0.86, -0.28, 0), Vector3(0.43, 0.28, 0.34), _stone_col(y), 0.0)
	for i in 9:
		var a := PI * (i + 0.5) / 9.0
		var b := Basis(Vector3.BACK, a - PI * 0.5)
		y.block(Vector3(cos(a) * 1.45, -1.9 + sin(a) * 1.25, -0.05), Vector3(0.27, 0.30, 0.38), BRICK if i % 2 else SAND, 0.0, 0.0, 1.0, b)
	for s in [-1.0, 1.0]:
		for j in 3:
			y.block(Vector3(s * 1.5, -2.2 - j * 0.55, -0.05), Vector3(0.32, 0.27, 0.38), _stone_col(y, 0.4), 0.0)
	for i in 7:
		var x := (i - 3) * 0.38
		var t := -1.9 + sqrt(maxf(1.5 - x * x, 0.05)) * 0.9
		y.bar(Vector3(x, -3.0, 0), Vector3(x, t, 0), 0.05, GOLD, 0, 0, METAL)
		y.block(Vector3(x, -3.1, 0), Vector3(0.08, 0.16, 0.08), GOLD, 0, METAL, METAL)
	for j in 4:
		y.bar(Vector3(-1.25, -2.8 + j * 0.45, 0), Vector3(1.25, -2.8 + j * 0.45, 0), 0.045, GOLD, 0, 0, METAL)
	return y.commit()


# ------------------------------------------------------------------ the portcullis of the slam

static func grate(radius: float, height: float) -> ArrayMesh:
	var y := Yard.new()
	y.rng.seed = 980
	var n := 18
	for i in n:
		var a := TAU * i / n
		var o := Vector3(cos(a), 0, sin(a)) * radius
		var b := Basis(Vector3.UP, -a)
		y.block(o + Vector3.UP * height * 0.5, Vector3(0.055, height * 0.5, 0.055), IRON, 0.0, METAL, METAL, b)
		var tip := [o + b * Vector3(-0.10, 0.28, -0.10), o + b * Vector3(0.10, 0.28, -0.10), o + b * Vector3(0.10, 0.28, 0.10), o + b * Vector3(-0.10, 0.28, 0.10)]
		y.stone([o, o, o, o].map(func(p): return p - Vector3.UP * 0.3), tip, GOLD, 0.0, METAL, METAL)
		y.block(o + Vector3.UP * height, Vector3(0.09, 0.07, 0.09), GOLD, 0.0, METAL, METAL, b)
		var o2 := Vector3(cos(a + TAU / n), 0, sin(a + TAU / n)) * radius
		for h in [0.42, 0.78]:
			y.bar(o + Vector3.UP * height * h, o2 + Vector3.UP * height * h, 0.05, GOLD if h > 0.5 else IRON, 0.0, 0.0, METAL)
	return y.commit()

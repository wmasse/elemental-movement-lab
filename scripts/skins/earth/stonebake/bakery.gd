extends RefCounted
## "Stonebake": everything he builds, baked. Meshes for earth_rock.gdshader of this folder:
##   pillar(size, variant)   a brick hearth with a stack of loaves on it, the top one flat and square enough to stand on
##   batch(size, variant)    the wider pillars the ultimate leaves behind: buns of one long pull-apart loaf
##   ramp(size, up, base)    a plank loaf on its board, shoved up out of the ground, on brick piers
##   tide()                  the wave of dough he surfs on (wave.gdshader shapes it)
##   rolling_pin()           what flattens the way in front of it
##   roll(variant)           a bread roll, for the slam
## Vertex data, loaves (kind 0): UV = place on the loaf seen from above, -1..1; UV2 = score pattern + half length / 16,
## kind + half width / 16; COLOR = height 0 foot .. 1 top, shade 0..1, flour 0..1, a = delay.
## Everything else: COLOR = flat colour (linear), a = delay; UV = metres from the middle of the face;
## UV2 = half width, kind + half height / 4. CUSTOM0 = centre of the piece, random. Kinds: see the shader.

enum {LOAF, TOP, DARK, STEAM, WOOD, IRON, FIRE, BRICK}
enum {PLAIN, CROSS, SLASH, LEAF, SEEDS}
const SLID := 10          # added to the kind of everything that is shoved up with the ramp (20: the other way)

const BRICK_A := Color(0.74, 0.34, 0.22)
const BRICK_B := Color(0.62, 0.26, 0.18)
const BRICK_C := Color(0.85, 0.52, 0.32)
const SLAB := Color(0.86, 0.66, 0.47)        # baking stone: Odo's own sandstone
const SLAB_DK := Color(0.56, 0.36, 0.28)
const WOOD_A := Color(0.74, 0.52, 0.30)
const WOOD_B := Color(0.60, 0.39, 0.22)
const MITT := Color(0.72, 0.27, 0.17)
const METAL := Color(0.30, 0.27, 0.33)
const LIT := Color(1.0, 0.72, 0.24)
const SOOT := Color(0.22, 0.12, 0.12)


class Board:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var cu := PackedFloat32Array()
	var idx := PackedInt32Array()
	var rng := RandomNumberGenerator.new()

	func put(p: Vector3, nrm: Vector3, col: Color, u: Vector2, u2: Vector2, cen: Vector3, rnd: float) -> void:
		v.append(p)
		n.append(nrm)
		c.append(col)
		uv.append(u)
		uv2.append(u2)
		cu.append_array([cen.x, cen.y, cen.z, rnd])

	# (Godot's front faces wind clockwise)
	func tri(a: int, b: int, d: int, out: Vector3) -> void:
		if (v[b] - v[a]).cross(v[d] - v[a]).dot(out) > 0.0:
			idx.append_array([a, d, b])
		else:
			idx.append_array([a, b, d])

	func quad(a: Vector3, b: Vector3, p: Vector3, d: Vector3, out: Vector3, col: Color, kind: float, cen: Vector3, rnd: float) -> void:
		var hw := ((b + p) * 0.5 - (a + d) * 0.5).length() * 0.5
		var hh := ((d + p) * 0.5 - (a + b) * 0.5).length() * 0.5
		var nrm := (b - a).cross(d - a).normalized()
		if nrm.dot(out) < 0.0:
			nrm = -nrm
		var i := v.size()
		var k := Vector2(hw, kind + minf(hh * 0.25, 0.98))
		put(a, nrm, col, Vector2(-hw, -hh), k, cen, rnd)
		put(b, nrm, col, Vector2(hw, -hh), k, cen, rnd)
		put(p, nrm, col, Vector2(hw, hh), k, cen, rnd)
		put(d, nrm, col, Vector2(-hw, hh), k, cen, rnd)
		tri(i, i + 1, i + 2, nrm)
		tri(i, i + 2, i + 3, nrm)

	## A brick with the eight corners lo[4] and hi[4], both going round; hi is its top.
	func stone(lo: Array, hi: Array, col: Color, delay: float, kind: float, top_kind: float, bottom := false) -> void:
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
		quad(hi[0], hi[1], hi[2], hi[3], (hi[0] + hi[2]) * 0.5 - cen, l, top_kind, cen, rnd)
		if bottom:
			quad(lo[0], lo[1], lo[2], lo[3], (lo[0] + lo[2]) * 0.5 - cen, l, kind, cen, rnd)

	func block(at: Vector3, h: Vector3, col: Color, delay: float, kind := 7.0, top_kind := 1.0, b := Basis.IDENTITY, bottom := true) -> void:
		var lo := []
		var hi := []
		for q in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			lo.append(at + b * Vector3(q.x * h.x, -h.y, q.y * h.z))
			hi.append(at + b * Vector3(q.x * h.x, h.y, q.y * h.z))
		stone(lo, hi, col, delay, kind, top_kind, bottom)

	## A loaf round `at`: half length L along b.x, half width W along b.z, rising `up` and hanging `under`.
	## nn squares its plan, mm flattens its top; `bulge` lifts the crust unevenly.
	func loaf(at: Vector3, b: Basis, L: float, W: float, up: float, under: float, nn: float, mm: float, pattern: int, delay: float,
			flour := 0.3, kind := 0.0, nu := 28, nv := 11, bulge := 0.03) -> void:
		var first := v.size()
		var rnd := rng.randf()
		var shade := rng.randf()
		var ph := rng.randf() * TAU
		var pts := []
		for j in nv + 1:
			var row := []
			# (rows crowd toward the shoulder, where the shape turns)
			var e := lerpf(-PI * 0.5, PI * 0.5, float(j) / nv)
			for i in nu + 1:
				var a := TAU * i / nu
				var r := pow(maxf(cos(e), 0.0), 2.0 / mm)
				var ca := cos(a)
				var sa := sin(a)
				var x := L * r * signf(ca) * pow(absf(ca), 2.0 / nn)
				var z := W * r * signf(sa) * pow(absf(sa), 2.0 / nn)
				var se := pow(absf(sin(e)), 2.0 / mm)
				var y := up * se if e > 0.0 else -under * se
				var lump := 1.0 + bulge * (sin(a * 3.0 + ph) + 0.6 * sin(a * 5.0 + ph * 2.0)) * cos(e)
				row.append(Vector3(x * lump, y, z * lump))
			pts.append(row)
		for j in nv + 1:
			for i in nu + 1:
				var p: Vector3 = pts[j][i]
				var du: Vector3 = pts[j][(i + 1) % nu] - pts[j][(i - 1 + nu) % nu]
				var dv: Vector3 = pts[mini(j + 1, nv)][i] - pts[maxi(j - 1, 0)][i]
				var nrm := dv.cross(du)
				if nrm.length() < 0.00001:
					nrm = Vector3(0, signf(p.y), 0)
				nrm = nrm.normalized()
				if nrm.dot(Vector3(p.x / L, p.y / maxf(up, 0.01), p.z / W)) < 0.0:
					nrm = -nrm
				var h := (p.y + under) / (up + under)
				put(at + b * p, (b * nrm).normalized(), Color(h, shade, flour, delay), Vector2(p.x / L, p.z / W),
					Vector2(pattern + minf(L / 16.0, 0.98), kind + minf(W / 16.0, 0.98)), at, rnd)
		for j in nv:
			for i in nu:
				var q := first + j * (nu + 1) + i
				var out := n[q] + n[q + nu + 2]
				tri(q, q + 1, q + nu + 2, out)
				tri(q, q + nu + 2, q + nu + 1, out)

	## Something turned: `prof` = [x along the axis, radius], round b.x.
	func lathe(at: Vector3, b: Basis, prof: Array, seg: int, col: Color, kind: float, delay := 0.0) -> void:
		var l := col.srgb_to_linear()
		l.a = delay
		var rnd := rng.randf()
		for k in prof.size() - 1:
			var p0: Vector2 = prof[k]
			var p1: Vector2 = prof[k + 1]
			var first := v.size()
			var slope := Vector2(p1.y - p0.y, -(p1.x - p0.x)).normalized() * -1.0
			for i in seg + 1:
				var a := TAU * i / seg
				var o := Vector3(0.0, cos(a), sin(a))
				var nrm := (b * (Vector3.RIGHT * slope.x + o * slope.y)).normalized()
				for p in [p0, p1]:
					put(at + b * (Vector3.RIGHT * p.x + o * p.y), nrm, l, Vector2(p.x, a), Vector2(p.y, kind + 0.9), at, rnd)
			for i in seg:
				var q := first + i * 2
				tri(q, q + 1, q + 3, n[q])
				tri(q, q + 3, q + 2, n[q])

	## A wisp of steam rising `h` from `at`; the shader turns it to the viewer.
	func wisp(at: Vector3, h: float, w: float) -> void:
		var first := v.size()
		var rnd := rng.randf()
		var rows := 10
		for j in rows + 1:
			for s in [-1.0, 1.0]:
				put(at, Vector3.UP, Color(1.0, 0.96, 0.88, 0.9).srgb_to_linear(), Vector2(s, float(j) / rows), Vector2(w, STEAM + h * 0.1), at, rnd)
		for j in rows:
			var q := first + j * 2
			idx.append_array([q, q + 3, q + 1, q, q + 2, q + 3])

	func commit(grow := 0.0) -> ArrayMesh:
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
		mesh.custom_aabb = mesh.get_aabb().grow(grow)
		return mesh


static func _brick_col(y: Board) -> Color:
	var r := y.rng.randf()
	var col := BRICK_A if r < 0.55 else (BRICK_B if r < 0.85 else BRICK_C)
	return col * y.rng.randf_range(0.93, 1.06)


## A square course of bricks, half size r, between two heights. `gap`: half width of an opening in the +z and -z sides.
static func _course(y: Board, r: float, y0: float, y1: float, per: int, half: bool, delay: float, gap := 0.0, depth := 0.34) -> void:
	for side in 4:
		var b := Basis(Vector3.UP, PI * 0.5 * side)
		var w := r * 2.0 / per
		for i in range(-1 if half else 0, per):
			var x0 := maxf(-r + (i + (0.5 if half else 0.0)) * w, -r)
			var x1 := minf(-r + (i + 1 + (0.5 if half else 0.0)) * w, r)
			if side % 2 == 0 and gap > 0.0:
				if x0 > -gap and x1 < gap:
					continue
				if x0 < 0.0 and x1 > -gap and x0 < -gap:
					x1 = -gap
				elif x1 > 0.0 and x0 < gap:
					x0 = gap
			if x1 - x0 < 0.05:
				continue
			var out := y.rng.randf_range(0.0, 0.035)
			y.block(b * Vector3((x0 + x1) * 0.5, (y0 + y1) * 0.5, r - depth * 0.5 + out), Vector3((x1 - x0) * 0.5, (y1 - y0) * 0.5, depth * 0.5),
				_brick_col(y), clampf(delay + y.rng.randf() * 0.08, 0.0, 1.0), BRICK, TOP, b, false)


# ------------------------------------------------------------------ the stack

static func pillar(size: Vector3, variant: int) -> ArrayMesh:
	var y := Board.new()
	y.rng.seed = 410 + variant
	var hw := size.x * 0.5
	var top := size.y * 0.5
	var bot := -top
	# the hearth: bricks round a fire, a slab of baking stone on it
	var hearth := bot + minf(1.15, size.y * 0.25)
	var rows := 4
	var hh := (hearth - bot) / rows
	_course(y, hw - 0.16, bot - 0.9, bot, 4, false, 0.0)
	for j in rows:
		_course(y, hw - 0.17, bot + hh * j, bot + hh * (j + 1), 5, j % 2 == 1, 0.02 + 0.05 * j, [0.62, 0.62, 0.50, 0.0][j])
	var ink := SOOT.srgb_to_linear()
	var lit := LIT.srgb_to_linear()
	lit.a = 0.25
	for s in [-1.0, 1.0]:
		var z: float = s * (hw - 0.46)
		y.quad(Vector3(-0.72, bot, z), Vector3(0.72, bot, z), Vector3(0.72, bot + hh * 3.1, z), Vector3(-0.72, bot + hh * 3.1, z), Vector3(0, 0, s), ink, DARK, Vector3(0, bot, 0), 0.5)
		z += s * 0.03
		y.quad(Vector3(-0.60, bot, z), Vector3(0.60, bot, z), Vector3(0.60, bot + hh * 2.7, z), Vector3(-0.60, bot + hh * 2.7, z), Vector3(0, 0, s), lit, FIRE, Vector3(0, bot, 0), y.rng.randf())
	y.block(Vector3(0, hearth + 0.07, 0), Vector3(hw - 0.06, 0.09, hw - 0.06), SLAB, 0.2, BRICK, TOP)
	# the loaves, big and small by turns, each settling into the one below
	var kinds: Array = [
		[CROSS, SLASH, SEEDS, CROSS], [SLASH, CROSS, LEAF, SLASH], [SEEDS, LEAF, CROSS, LEAF],
		[CROSS, SEEDS, SLASH, CROSS], [LEAF, CROSS, SEEDS, SLASH], [SLASH, SEEDS, CROSS, LEAF]][variant % 6]
	var n := 4
	var y0 := hearth + 0.14
	var step := (top - y0) / n
	for i in n:
		var last := i == n - 1
		var k: int = kinds[i]
		var round_ := k == CROSS or k == SEEDS
		var w: float = hw * ([0.97, 0.90, 0.94, 0.98][i])
		var b := Basis(Vector3.UP, y.rng.randf_range(-0.12, 0.12) + (PI * 0.5 if i % 2 == 1 else 0.0))
		var mid := y0 + step * (i + 0.42)
		var lift := (top - mid) if last else step * 0.72
		var W: float = w if round_ or last else w * 0.86
		if last:
			b = Basis.IDENTITY
		y.loaf(Vector3(0 if last else y.rng.randf_range(-0.05, 0.05), mid, 0), b, w, W, lift, step * 0.50, 3.6 if last else (2.1 if round_ else 2.5),
			3.6 if last else 2.35, k, 0.25 + 0.18 * i, 0.55 if last or k == CROSS else 0.25, LOAF, 36, 14, 0.0 if last else 0.022)
	# wisps of steam from between them
	for i in 3:
		var a := y.rng.randf() * TAU
		y.wisp(Vector3(cos(a) * hw * 1.02, y0 + step * (1.0 + i) - 0.1, sin(a) * hw * 1.02), 1.9, 0.19)
	return y.commit(1.5)


# ------------------------------------------------------------------ the long loaf left by the ultimate

static func batch(size: Vector3, variant: int) -> ArrayMesh:
	var y := Board.new()
	y.rng.seed = 610 + variant
	var hw := size.x * 0.5
	var hz := size.z * 0.5
	var top := size.y * 0.5
	var bot := -top
	# a low wall of oven brick for it to lie on
	for s in [-1.0, 1.0]:
		for j in 2:
			var y0 := bot - 0.7 if j == 0 else bot + 0.35
			var y1 := bot + 0.35 if j == 0 else bot + 0.75
			for i in 3:
				var z0 := lerpf(-hz, hz, (i + (0.0 if j == 0 else 0.0)) / 3.0)
				var z1 := lerpf(-hz, hz, (i + 1) / 3.0)
				y.block(Vector3(s * (hw - 0.30 + 0.05 * (1 - j)), (y0 + y1) * 0.5, (z0 + z1) * 0.5), Vector3(0.24, (y1 - y0) * 0.5, (z1 - z0) * 0.5), _brick_col(y), 0.05, BRICK, TOP, Basis.IDENTITY, false)
	# two buns to a piece, swelling into their neighbours
	var mid := lerpf(bot + 0.5, top, 0.45)
	var pat: Array = [[SLASH, CROSS], [LEAF, SEEDS], [CROSS, SLASH], [SEEDS, LEAF], [SLASH, SLASH], [LEAF, CROSS]][variant % 6]
	for k in 2:
		var z := (k - 0.5) * hz
		y.loaf(Vector3(0, mid, z), Basis(Vector3.UP, PI * 0.5 if pat[k] == SLASH else 0.0) if false else Basis.IDENTITY, hw - 0.03 - 0.07 * k, hz * 0.5 + 0.17, top - mid, mid - bot - 0.2, 3.0, 3.0, pat[k],
			0.15 + 0.3 * k, 0.45 if (variant + k) % 2 == 0 else 0.2, LOAF, 30, 12, 0.012)
	y.wisp(Vector3(hw * 0.75 * (1.0 if variant % 2 else -1.0), top - 0.5, 0.0), 1.9, 0.19)
	return y.commit(1.5)


# ------------------------------------------------------------------ the plank loaf

static func ramp(size: Vector3, up: Vector3, base: float, variant: int) -> ArrayMesh:
	var y := Board.new()
	y.rng.seed = 810 + variant
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var hz := size.z * 0.5
	var dh := 1.0 if up.z < 0.0 else -1.0             # local z of the low end
	var sl := float(SLID if dh > 0.0 else SLID * 2)
	var along := Basis(Vector3(0, 0, 1), Vector3.UP, Vector3(-1, 0, 0))       # (the loaf's length runs up the slope)
	y.loaf(Vector3(0, hy - 0.42, 0), along, hz - 0.02, hx - 0.06, 0.42, 0.40, 7.0, 4.5, SLASH if variant % 2 == 0 else LEAF, 0.0, 0.6, LOAF + sl, 60, 14, 0.0)
	# the board it came on: five planks, two battens, iron nails
	for i in 5:
		var x := (i - 2) * hx * 0.4
		y.block(Vector3(x, hy - 0.90, 0), Vector3(hx * 0.196, 0.075, hz - 0.05 - 0.10 * absf(i - 2)), (WOOD_A if i % 2 == 0 else WOOD_B) * y.rng.randf_range(0.95, 1.05), 0.0, WOOD + sl, WOOD + sl)
	for z in [-0.62, 0.0, 0.62]:
		y.block(Vector3(0, hy - 1.04, z * hz), Vector3(hx - 0.08, 0.075, 0.17), WOOD_B, 0.0, WOOD + sl, WOOD + sl)
	# brick piers: they always reach the ground
	var b := Basis(Vector3.RIGHT, up, Vector3.RIGHT.cross(up).normalized())
	var foot := Vector3(0.0, hy, hz * dh)
	for f in [0.40, 0.88]:
		var at := Vector3(0, hy - 1.14, dh * lerpf(hz, -hz, f))
		var deep := maxf(0.5, (at - foot).dot(up) + base)
		var cnt := clampi(int(round(deep / 0.42)), 1, 20)
		for j in cnt:
			var h0 := deep * j / cnt
			var h1 := deep * (j + 1) / cnt
			var w := (hx - 0.62) * (1.0 + 0.08 * float(j) / maxf(cnt - 1, 1))
			var odd := j % 2 == 1
			var m := 4 if odd else 3
			for e in m:
				y.block(at - up * (h0 + h1) * 0.5 + Vector3.RIGHT * lerpf(-w, w, (e + 0.5) / m) + b.z * y.rng.randf_range(-0.02, 0.02), Vector3(w / m, (h1 - h0) * 0.5, 0.40),
					_brick_col(y), 0.5 - 0.5 * float(j) / cnt, BRICK, TOP, b, j == cnt - 1)
		y.block(at + up * 0.02, Vector3(hx - 0.45, 0.09, 0.52), SLAB, 0.55, BRICK, TOP, b)
	for i in 2:
		y.wisp(Vector3((i * 2 - 1) * (hx - 0.1), hy - 0.25, -dh * hz * (0.25 + 0.45 * i)), 1.7, 0.17)
	return y.commit(4.0)


# ------------------------------------------------------------------ the ultimate

## A plain sheet of points: VERTEX.x = across -1..1, VERTEX.z = along 0 (tail) .. 1 (under the nose).
static func tide() -> ArrayMesh:
	var nx := 40
	var nz := 96
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var idx := PackedInt32Array()
	for j in nz + 1:
		for i in nx + 1:
			v.append(Vector3(float(i) / nx * 2.0 - 1.0, 0.0, float(j) / nz))
			n.append(Vector3.UP)
	for j in nz:
		for i in nx:
			var a := j * (nx + 1) + i
			idx.append_array([a, a + nx + 2, a + 1, a, a + nx + 1, a + nx + 2])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_NORMAL] = n
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.custom_aabb = AABB(Vector3(-7, -5, -9), Vector3(14, 12, 24))
	return mesh


## Lying along x, radius `r`, half length `l`.
static func rolling_pin(r: float, l: float) -> ArrayMesh:
	var y := Board.new()
	y.rng.seed = 990
	var b := Basis.IDENTITY
	y.lathe(Vector3.ZERO, b, [Vector2(-l, 0.02), Vector2(-l, r * 0.80), Vector2(-l + 0.10, r * 0.96), Vector2(-l + 0.30, r)], 28, WOOD_B, WOOD)
	y.lathe(Vector3.ZERO, b, [Vector2(-l + 0.30, r), Vector2(l - 0.30, r)], 28, WOOD_A, WOOD)
	y.lathe(Vector3.ZERO, b, [Vector2(l - 0.30, r), Vector2(l - 0.10, r * 0.96), Vector2(l, r * 0.80), Vector2(l, 0.02)], 28, WOOD_B, WOOD)
	for s in [-1.0, 1.0]:
		var bs := Basis(Vector3.RIGHT * s, Vector3.UP, Vector3.BACK * s)
		y.lathe(bs * Vector3(l, 0, 0), bs, [Vector2(0.0, r * 0.26), Vector2(0.14, r * 0.26)], 16, METAL, IRON)
		y.lathe(bs * Vector3(l + 0.14, 0, 0), bs, [Vector2(0.0, 0.05), Vector2(0.02, r * 0.30), Vector2(0.22, r * 0.38), Vector2(0.62, r * 0.42), Vector2(0.86, r * 0.34), Vector2(0.96, 0.03)], 18, MITT, TOP)
	return y.commit(0.5)


static func roll(variant: int) -> ArrayMesh:
	var y := Board.new()
	y.rng.seed = 1010 + variant
	y.loaf(Vector3.ZERO, Basis.IDENTITY, 0.36 if variant % 2 == 0 else 0.46, 0.34 if variant % 2 == 0 else 0.26, 0.24, 0.16, 2.1, 2.1, CROSS if variant % 2 == 0 else SLASH, 0.0, 0.4, LOAF, 16, 8, 0.02)
	return y.commit(0.2)

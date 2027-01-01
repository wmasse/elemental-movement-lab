extends RefCounted
## Generates the EARTH kit's rock: clusters of uneven hexagonal columns as ONE mesh
## with vertex colours, drawn by earth_rock.gdshader. Meshes are cached in a few
## variants so building a piece costs nothing after the first few.

const Style = preload("res://scripts/style/style.gd")
const Worn = preload("res://scripts/skins/worn.gd")      # the skin these effects wear
const ROCK_SHADER := "res://scripts/looks/earth/earth_rock.gdshader"

const VARIANTS := 6
const INK := Color(0.33, 0.15, 0.14)   # deep shadow rock between the columns
const CREAM := Color(0.96, 0.84, 0.62)
const SAGE := Color(0.46, 0.64, 0.56)
# Terracotta canyon with a bit more colour: [colour, weight]
const PALETTE := [
	[Color(0.80, 0.41, 0.26), 0.40],  # terracotta (dominant)
	[Color(0.63, 0.29, 0.21), 0.22],  # burnt sienna
	[Color(0.87, 0.60, 0.30), 0.20],  # ochre
	[Color(0.80, 0.50, 0.46), 0.18],  # dusty rose
]
# The sage / teal accent lives only in lichen on a few caps and the thin teal stratum the
# shader draws: a whole sage column read as a wrong, green piece.

static var _cache := {}
static var _materials := {}      # skin (worn.gd) -> ShaderMaterial


static func material() -> ShaderMaterial:
	var skin := Worn.tag()
	if not _materials.has(skin):
		# The rock shader reads the style's global uniforms (shadow tint, ink colour);
		# asking Style for any wash makes sure they exist before the shader compiles.
		Style.wash(Color.WHITE)
		var m := ShaderMaterial.new()
		m.shader = Worn.shader(ROCK_SHADER)
		_materials[skin] = m
	return _materials[skin]


static func pillar_mesh(size: Vector3, variant: int) -> ArrayMesh:
	var key := "%sp%s_%d" % [Worn.tag(), size, variant % VARIANTS]
	if not _cache.has(key):
		var own := Worn.mesh("earth_pillar", size, variant % VARIANTS) as ArrayMesh
		_cache[key] = own if own != null else _build_pillar(size, 1000 + variant % VARIANTS)
	return _cache[key]


## `up_local` is world up expressed in the ramp's own space (it is tilted). `base` is how far
## below the ramp's foot the columns reach (so they always stand on the ground under them).
static func ramp_mesh(size: Vector3, up_local: Vector3, variant: int, base := 0.9) -> ArrayMesh:
	base = clampf(snappedf(base, 0.5), 0.5, 40.0)
	var key := "%sr%s_%s_%d_%.1f" % [Worn.tag(), size, up_local.snapped(Vector3.ONE * 0.02), variant % VARIANTS, base]
	if not _cache.has(key):
		var own: ArrayMesh = Worn.cur.ramp_mesh(size, up_local.normalized(), base, variant % VARIANTS) if Worn.cur != null else null
		_cache[key] = own if own != null else _build_ramp(size, up_local.normalized(), 2000 + variant % VARIANTS, base)
	return _cache[key]


# ------------------------------------------------------------------ builder

class Builder:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var cu := PackedFloat32Array()
	var idx := PackedInt32Array()

	func vert(p: Vector3, nrm: Vector3, col: Color, u: Vector2, u2: Vector2, centre: Vector3, rnd: float) -> int:
		v.append(p)
		n.append(nrm)
		c.append(col)
		uv.append(u)
		uv2.append(u2)
		cu.append(centre.x)
		cu.append(centre.y)
		cu.append(centre.z)
		cu.append(rnd)
		return v.size() - 1

	# Godot front faces wind clockwise: flip so the face looks along `outward`.
	func tri(a: int, b: int, d: int, outward: Vector3) -> void:
		if (v[b] - v[a]).cross(v[d] - v[a]).dot(outward) > 0.0:
			idx.append_array([a, d, b])
		else:
			idx.append_array([a, b, d])

	## A chunk of column between two rings of points. `col` alpha carries the assemble delay.
	func prism(top: Array, bot: Array, col: Color, cap_col: Color, up: Vector3, hjit: float,
			rnd: float, kind := 0.0, cap := true) -> void:
		var count := top.size()
		var ct := Vector3.ZERO
		var cb := Vector3.ZERO
		for i in count:
			ct += top[i]
			cb += bot[i]
		ct /= count
		cb /= count
		var centre := (ct + cb) * 0.5
		for i in count:
			var a: Vector3 = top[i]
			var b: Vector3 = top[(i + 1) % count]
			var b2: Vector3 = bot[(i + 1) % count]
			var a2: Vector3 = bot[i]
			var nrm := (b - a).cross(a2 - a).normalized()
			if nrm.dot((a + b) * 0.5 - ct) < 0.0:
				nrm = -nrm
			var w := (b - a).length() * 0.5
			var k := Vector2(w if kind < 1.5 else 99.0, kind)
			var i0 := vert(a, nrm, col, Vector2(-w, a.dot(up) + hjit), k, centre, rnd)
			var i1 := vert(b, nrm, col, Vector2(w, b.dot(up) + hjit), k, centre, rnd)
			var i2 := vert(b2, nrm, col, Vector2(w, b2.dot(up) + hjit), k, centre, rnd)
			var i3 := vert(a2, nrm, col, Vector2(-w, a2.dot(up) + hjit), k, centre, rnd)
			tri(i0, i1, i2, nrm)
			tri(i0, i2, i3, nrm)
		if not cap:
			return
		var cn: Vector3 = (top[1] - top[0]).cross(top[2] - top[0]).normalized()
		if cn.dot(ct - cb) < 0.0:
			cn = -cn
		var apo := 0.0
		for i in count:
			apo += ((top[i] + top[(i + 1) % count]) * 0.5 - ct).length()
		apo /= count
		var ck := Vector2(apo if kind < 1.5 else 99.0, 1.0 if kind < 1.5 else 2.0)
		var hc := ct.dot(up) + hjit
		var ic := vert(ct, cn, cap_col, Vector2(0.0, hc), ck, centre, rnd)
		var first := v.size()
		for i in count:
			vert(top[i], cn, cap_col, Vector2(apo if kind < 1.5 else 0.0, hc), ck, centre, rnd)
		for i in count:
			tri(ic, first + i, first + (i + 1) % count, cn)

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
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {},
			Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
		return mesh


# ------------------------------------------------------------------ helpers

static func _pick(rng: RandomNumberGenerator) -> Color:
	var r := rng.randf()
	var palette: Array = Worn.value("PALETTE", PALETTE)
	var col: Color = palette[0][0]
	for e in palette:
		r -= e[1]
		if r <= 0.0:
			col = e[0]
			break
	var v := rng.randf_range(0.92, 1.07)
	return Color(col.r * v, col.g * v, col.b * v)


static func _lin(col: Color, a: float) -> Color:
	var l := col.srgb_to_linear()
	l.a = a
	return l


## Six slightly irregular corner offsets (x, z) for one column.
static func _hex(rng: RandomNumberGenerator, radius: float) -> Array:
	var pts := []
	var twist := rng.randf_range(-0.09, 0.09)
	for k in 6:
		var a := k * TAU / 6.0 + twist
		var r := radius * rng.randf_range(0.95, 1.04)
		pts.append(Vector2(cos(a) * r, sin(a) * r))
	return pts


# ------------------------------------------------------------------ pillar

static func _build_pillar(size: Vector3, seed_value: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var b := Builder.new()
	var hx := size.x * 0.5
	var hz := size.z * 0.5
	var top_y := size.y * 0.5
	var bot_y := -size.y * 0.5
	var up := Vector3.UP
	var radius := size.x * 0.158
	var dx := radius * 1.5
	var dz := radius * sqrt(3.0)

	# Dark heart, so the gaps between columns read as deep ink rather than holes.
	var core := []
	var core_b := []
	for k in 4:
		var a := k * TAU / 4.0 + PI / 4.0
		var p := Vector3(cos(a) * hx * 0.86, top_y - 1.1, sin(a) * hz * 0.86)
		core.append(p)
		core_b.append(Vector3(p.x, bot_y, p.z))
	var ink := _lin(Worn.color("INK", INK), 0.95)   # rises last, behind the columns
	b.prism(core, core_b, ink, ink, up, 0.0, 0.5, 2.0)

	var cols := int(round(size.x / dx))          # 4 for a 3.2 m pillar
	# One extra file of columns on each x side is a low, broken skirt outside the box.
	for i in range(-1, cols + 1):
		var x := (i - (cols - 1) * 0.5) * dx
		var odd := posmod(i, 2) == 1
		var side_file := i < 0 or i >= cols
		var rows := int(round(size.z / dz)) + (1 if odd else 0)
		for j in rows:
			var z := (j - (rows - 1) * 0.5) * dz
			var outside := absf(z) > hz - 0.05 or side_file
			if side_file and (absf(z) > hz - 0.3 or rng.randf() < 0.45):
				continue
			var cx := x + rng.randf_range(-0.05, 0.05)
			var cz := z + rng.randf_range(-0.05, 0.05)
			var d := maxf(absf(x) / hx, absf(z) / hz)
			var ring := d > 0.6

			var drop := rng.randf_range(0.0, 0.05)
			if outside:
				drop = rng.randf_range(1.8, 4.3)
			elif ring:
				drop = rng.randf_range(0.04, 0.4)
				if rng.randf() < 0.28:
					drop = rng.randf_range(0.7, 1.6)
			var col_top := top_y - drop

			var hex := _hex(rng, radius * (0.9 if outside else 1.0))
			var tint := _pick(rng)
			var cap := tint.lerp(Worn.color("CREAM", CREAM), 0.14)
			if rng.randf() < 0.1:
				cap = cap.lerp(Worn.color("SAGE", SAGE), 0.3)    # lichen on a few tops
			var delay := clampf(d * 0.75 + rng.randf() * 0.25, 0.0, 1.0)
			if outside:
				delay = clampf(0.8 + rng.randf() * 0.2, 0.0, 1.0)
			var side_c := _lin(tint, delay)
			var cap_c := _lin(cap, delay)
			var hjit := rng.randf_range(-0.14, 0.14)
			# A shallow tilt on lowered tops makes them catch the light differently.
			var tilt := Vector2.ZERO
			if drop > 0.3:
				tilt = Vector2(rng.randf_range(-0.22, 0.22), rng.randf_range(-0.22, 0.22))

			var lean := 0.0
			if outside:
				lean = rng.randf_range(0.03, 0.075)
			elif drop > 0.6:
				lean = rng.randf_range(0.0, 0.03)
			# Split the column into stacked chunks (they separate when it crumbles).
			# Bottoms run on below the box so nothing floats where the surface falls away.
			var foot := bot_y - 0.8
			var cuts := [foot]
			var chunks := 2 if (outside or rng.randf() < 0.5) else 3
			for s in chunks - 1:
				cuts.append(lerpf(bot_y + 1.2, col_top - 0.9, (s + rng.randf_range(0.3, 0.7)) / (chunks - 1)))
			cuts.append(col_top)
			# Columns narrow toward the top (basalt, not rods) and end in a chiselled crown:
			# an uneven bevel up to a smaller cap, so every top catches the light in facets.
			var taper := rng.randf_range(0.74, 0.84) if (ring or outside) else rng.randf_range(0.88, 0.93)
			var bev := rng.randf_range(0.2, 0.42) if (ring or outside) else rng.randf_range(0.07, 0.13)
			var inset := []
			var bev_k := []
			for k in 6:
				inset.append(rng.randf_range(0.62, 0.88) if (ring or outside) else rng.randf_range(0.86, 0.93))
				bev_k.append(bev * rng.randf_range(0.55, 1.35))
			var bevel_c := _lin(tint.lerp(cap, 0.55) * 1.04, delay)
			for s in cuts.size() - 1:
				var is_top: bool = s == cuts.size() - 2
				var ring_top := []
				var ring_bot := []
				var ring_cap := []
				for k in 6:
					var o: Vector2 = hex[k]
					var yt: float = cuts[s + 1]
					if is_top:
						yt += o.x * tilt.x + o.y * tilt.y
					var yb: float = cuts[s]
					var st := lerpf(1.0, taper, clampf((yt - bot_y) / (col_top - bot_y), 0.0, 1.0))
					var sb := lerpf(1.0, taper, clampf((yb - bot_y) / (col_top - bot_y), 0.0, 1.0))
					# Skirt and broken columns splay outward as they rise, like an eruption.
					var l_top: float = lean * (yt - bot_y)
					var l_bot: float = lean * maxf(yb - bot_y, 0.0)
					if is_top:
						ring_cap.append(Vector3(cx + o.x * st * inset[k] + x * l_top, yt, cz + o.y * st * inset[k] + z * l_top))
						yt -= bev_k[k]
					ring_top.append(Vector3(cx + o.x * st + x * l_top, yt, cz + o.y * st + z * l_top))
					ring_bot.append(Vector3(cx + o.x * sb + x * l_bot, yb, cz + o.y * sb + z * l_bot))
				var chunk_rnd := rng.randf()
				b.prism(ring_top, ring_bot, side_c, side_c, up, hjit, chunk_rnd, 0.0, not is_top)
				if is_top:
					b.prism(ring_cap, ring_top, bevel_c, cap_c, up, hjit, chunk_rnd)
	return b.commit()


# ------------------------------------------------------------------ ramp

static func _build_ramp(size: Vector3, up: Vector3, seed_value: int, base := 0.9) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var b := Builder.new()
	var hx := size.x * 0.5
	var hz := size.z * 0.5
	var plane_y := size.y * 0.5
	var down := -up
	# Which way is downhill along the slab (local z), and how steep.
	var downhill := 1.0 if up.z < 0.0 else -1.0
	var slope := atan2(absf(up.z), maxf(up.y, 0.01))
	# Treads are flatter than the slope so the surface reads as steps, but stay shallow
	# enough that the runner (who is on the smooth collision slab) never floats far.
	var tread := tan(minf(slope * 0.42, 0.2))
	var low := Vector3(0.0, plane_y, hz * downhill)     # lowest point of the top face

	var radius := size.x * 0.135
	var dx := radius * 1.5
	var dz := radius * sqrt(3.0)
	var cols := int(round(size.x / dx)) + 1
	for i in cols:
		var x := (i - (cols - 1) * 0.5) * dx
		var odd := i % 2 == 1
		var rows := int(round(size.z / dz)) + (0 if odd else 1)
		for j in rows:
			var z := (j - (rows - 1) * 0.5) * dz
			var edge := absf(x) > hx - radius * 0.9
			var cx := x + rng.randf_range(-0.04, 0.04)
			var cz := z + rng.randf_range(-0.04, 0.04)
			var hex := _hex(rng, radius * (0.93 if edge else 1.0))

			var drop := rng.randf_range(0.0, 0.03)
			if edge:
				drop = rng.randf_range(0.05, 0.3)
				if rng.randf() < 0.3:
					drop = rng.randf_range(0.45, 1.0)
			var tint := _pick(rng)
			var cap := tint.lerp(Worn.color("CREAM", CREAM), 0.14)
			if rng.randf() < 0.08:
				cap = cap.lerp(Worn.color("SAGE", SAGE), 0.4)
			# The ramp assembles as a wave running from its foot to its lip.
			var along := clampf((hz - z * downhill) / size.z, 0.0, 1.0)
			var delay := clampf(along * 0.85 + rng.randf() * 0.15, 0.0, 1.0)
			var side_c := _lin(tint, delay)
			var cap_c := _lin(cap, delay)

			var z_low := cz + radius * 0.866 * downhill
			var ring_top := []
			var ring_mid := []
			var ring_bot := []
			# Each tread is a chamfered hex tile: a short bevel up to a slightly smaller cap.
			var bev := rng.randf_range(0.05, 0.1) * (2.2 if edge else 1.0)
			var ins := rng.randf_range(0.84, 0.9) if not edge else rng.randf_range(0.7, 0.84)
			for k in 6:
				var o: Vector2 = hex[k]
				var pz := cz + o.y * ins
				var y := plane_y - drop - absf(z_low - pz) * tread
				ring_top.append(Vector3(cx + o.x * ins, y, pz))
				var p := Vector3(cx + o.x, y, cz + o.y) + down * bev * rng.randf_range(0.7, 1.3)
				ring_mid.append(p)
				var depth := maxf(0.7, (p - low).dot(up) + base)
				ring_bot.append(p + down * depth)
			var hj := rng.randf_range(-0.14, 0.14)
			var rnd := rng.randf()
			b.prism(ring_mid, ring_bot, side_c, side_c, up, hj, rnd, 0.0, false)
			b.prism(ring_top, ring_mid, _lin(tint.lerp(cap, 0.55) * 1.04, delay), cap_c, up, hj, rnd)
	return b.commit()

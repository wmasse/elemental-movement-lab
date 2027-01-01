extends RefCounted
## Look of everything built by ICE: the path ribbon, the crystal wall and the rink.
## Effects for the kit itself (frost breath, dash, shards) live in res://scripts/looks/ice/ice_fx.gd.
##
## Every piece is ONE MeshInstance3D with a material shared by all pieces of its kind;
## per-piece state (when it froze, when it melts) travels in instance shader parameters, so
## nothing runs per piece per frame.

const IceFx = preload("res://scripts/looks/ice/ice_fx.gd")
const Style = preload("res://scripts/style/style.gd")
const Drape = preload("res://scripts/looks/drape.gd")
const Worn = preload("res://scripts/skins/worn.gd")      # the skin these effects wear

const PATH_SHADER := "res://scripts/looks/ice/ice_path.gdshader"
const WALL_SHADER := "res://scripts/looks/ice/ice_wall.gdshader"
const SHEET_SHADER := "res://scripts/looks/ice/ice_sheet.gdshader"

const FAR := 1000000.0
const PIECE_TIME := 0.075     # seconds the freezing tip takes to cross one path piece
const RINGS := 9              # cross-sections per path piece

## Cross-section of the path: x across (collision is +-1.5), y up (0 = the skating surface),
## z = 0 for top-side points, 1 for the belly. A flat lane, a low snow bank on each edge,
## an outer lip, and a faceted keel that only shows where the path hangs in the air.
const PROFILE := [
	Vector3(-1.66, -0.13, 0.0), Vector3(-1.58, 0.04, 0.0), Vector3(-1.43, 0.08, 0.0),
	Vector3(-1.22, 0.012, 0.0), Vector3(-0.62, 0.0, 0.0), Vector3(0.0, 0.0, 0.0),
	Vector3(0.62, 0.0, 0.0), Vector3(1.22, 0.012, 0.0), Vector3(1.43, 0.08, 0.0),
	Vector3(1.58, 0.04, 0.0), Vector3(1.66, -0.13, 0.0),
	Vector3(1.26, -0.36, 1.0), Vector3(0.48, -0.54, 1.0), Vector3(-0.48, -0.54, 1.0),
	Vector3(-1.26, -0.36, 1.0),
]

static var _mats := {}
static var _noise: ImageTexture
static var _profile_n := PackedVector2Array()
static var _wall_meshes := {}
static var _sheet_meshes := {}
static var _pending = null     # set by path_next() for the piece about to be built
static var _rng := RandomNumberGenerator.new()


# ------------------------------------------------------------------ entry point

static func structure_visual(visual: Node3D, structure: Node3D, kind: String, size: Vector3) -> bool:
	match kind:
		"path":
			_path_visual(visual, structure, size)
		"wall":
			_wall_visual(visual, structure, size)
		"sheet":
			_sheet_visual(visual, structure, size)
		_:
			return false
	return true


## Build the shared resources ahead of the first cast (called when the kit is picked).
static func warm_up() -> void:
	_material(PATH_SHADER)
	_material(WALL_SHADER)
	_material(SHEET_SHADER)
	_wall_mesh(Vector3(7.0, 5.0, 0.8), 0)
	_sheet_mesh(7.0)


# ------------------------------------------------------------------ shared resources

static func noise_texture() -> ImageTexture:
	if _noise != null:
		return _noise
	var n := 256
	var chans := []
	var a := FastNoiseLite.new()
	a.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	a.fractal_type = FastNoiseLite.FRACTAL_FBM
	a.fractal_octaves = 3
	a.frequency = 4.0 / n
	a.seed = 11
	chans.append(a.get_seamless_image(n, n).get_data())
	a.seed = 47
	a.frequency = 5.0 / n
	chans.append(a.get_seamless_image(n, n).get_data())
	chans.append(_crack_channel(n))
	var w := FastNoiseLite.new()
	w.noise_type = FastNoiseLite.TYPE_VALUE
	w.fractal_type = FastNoiseLite.FRACTAL_NONE
	w.frequency = 0.45
	w.seed = 3
	chans.append(w.get_seamless_image(n, n).get_data())
	# The noise images are L8 (one byte per pixel); pack the four into RGBA.
	var count := n * n
	var bytes := PackedByteArray()
	bytes.resize(count * 4)
	var r: PackedByteArray = chans[0]
	var g: PackedByteArray = chans[1]
	var b: PackedByteArray = chans[2]
	var al: PackedByteArray = chans[3]
	var step := r.size() / count
	for i in count:
		var o := i * 4
		var s := i * step
		bytes[o] = r[s]
		bytes[o + 1] = g[s]
		bytes[o + 2] = b[s]
		bytes[o + 3] = al[s]
	var img := Image.create_from_data(n, n, false, Image.FORMAT_RGBA8, bytes)
	img.generate_mipmaps()
	_noise = ImageTexture.create_from_image(img)
	return _noise


## Fracture lines for the blue channel: a few long cracks that wander and fork, as real
## ice breaks, instead of a cell net. Each texel holds the distance to the nearest line
## (0 on it, 255 at 4 px or more). Tiles seamlessly.
static func _crack_channel(n: int) -> PackedByteArray:
	var d := PackedByteArray()
	d.resize(n * n)
	d.fill(255)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for i in 8:
		_crack(d, n, rng, Vector2(rng.randf() * n, rng.randf() * n), rng.randf() * TAU, rng.randi_range(6, 11), 2)
	return d


static func _crack(d: PackedByteArray, n: int, rng: RandomNumberGenerator, pos: Vector2, ang: float, segs: int, depth: int) -> void:
	for s in segs:
		var step := Vector2(cos(ang), sin(ang))
		var length := rng.randf_range(10.0, 26.0)
		var t := 0.0
		while t <= length:
			var q := pos + step * t
			var ix := int(floor(q.x))
			var iy := int(floor(q.y))
			for oy in range(-4, 6):
				for ox in range(-4, 6):
					var dist := Vector2(float(ix + ox) + 0.5 - q.x, float(iy + oy) + 0.5 - q.y).length()
					if dist < 4.0:
						var k := posmod(iy + oy, n) * n + posmod(ix + ox, n)
						var v := int(dist * 63.75)
						if v < d[k]:
							d[k] = v
			t += 1.0
		pos += step * length
		if depth > 0 and rng.randf() < 0.4:
			var turn := rng.randf_range(0.55, 1.1) * (1.0 if rng.randf() < 0.5 else -1.0)
			_crack(d, n, rng, pos, ang + turn, rng.randi_range(2, 4), depth - 1)
		ang += rng.randf_range(-0.4, 0.4)


static func _material(shader_path: String) -> ShaderMaterial:
	var key := Worn.tag() + "|" + shader_path
	var m: ShaderMaterial = _mats.get(key)
	if m == null:
		Style._ensure_globals()
		m = ShaderMaterial.new()
		m.shader = Worn.shader(shader_path)
		m.set_shader_parameter("noise_tex", noise_texture())
		_mats[key] = m
	IceFx.get_inst().track_material(m)
	return m


static func _instance(visual: Node3D, mesh: Mesh, mat: Material, shadow: bool) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = (GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	visual.add_child(mi)
	return mi


static func _expire_time(structure: Node3D, clock: float) -> float:
	var life: float = structure.lifetime
	if life <= 0.0:
		return FAR
	return clock + maxf(life - structure.age, 0.0)


# ------------------------------------------------------------------ path

## Called by the kit just before it creates the next path piece. `chain` is whatever this
## returned for the previous piece of the same run (null for the first piece).
##   front: top-centre point and orientation at the leading end of the new piece (world)
##   xform: the transform the piece's body will get (world)
##   clearance: metres of open air under the piece
static func path_next(chain, front: Transform3D, xform: Transform3D, length: float, clearance: float) -> Dictionary:
	var c: float = IceFx.get_inst().clock
	var first: bool = chain == null
	var back: Transform3D
	var b_back: float
	var arc := 0.0
	if first:
		back = Transform3D(front.basis, front.origin + front.basis.z * length)
		b_back = c - PIECE_TIME * 0.15
	else:
		back = chain["front"]
		var pb: float = chain["b_front"]
		var pg: Vector4 = chain["grow"]
		if c > pb:
			# The tip has been waiting at the end of the previous piece: release it from now.
			pg.x += c - pb
			pg.y = c
			pb = c
		pg.z = FAR
		var pmi = chain["mi"]
		if pmi != null and is_instance_valid(pmi):
			pmi.set_instance_shader_parameter("grow", pg)
		b_back = pb
		arc = chain["arc"] + length
	# The tip may never trail the newest piece by more than a moment (you skate on it).
	b_back = minf(b_back, c + 0.03)
	var b_front := maxf(b_back + 0.015, minf(b_back + PIECE_TIME, c + 0.07))
	var inv := xform.affine_inverse()
	var next := {
		"front": front, "b_front": b_front, "arc": arc, "mi": null,
		"grow": Vector4(b_back, b_front, b_front, arc),
		"e_front": 0.0,
	}
	_pending = {
		"back": inv * back, "front": inv * front, "first": first, "clearance": clearance,
		"down": inv.basis * Vector3.DOWN, "chain": next,
		"e_back": -1.0 if first else chain["e_front"],
		"seed": hash(Vector3i(xform.origin * 10.0)),
	}
	return next


## Called by the kit right after the piece was created (clears the hand-over).
static func path_done() -> void:
	_pending = null


static func _path_visual(visual: Node3D, structure: Node3D, size: Vector3) -> void:
	var fx = IceFx.current()
	var c: float = fx.clock
	var e_front := _expire_time(structure, c)
	var pd = _pending
	_pending = null
	var back: Transform3D
	var front: Transform3D
	var first := true
	var clearance := 0.0
	var down := Vector3.DOWN
	var grow := Vector4(-100.0, -99.0, FAR, 0.0)
	var e_back := e_front - 0.3
	if pd != null:
		back = pd["back"]
		front = pd["front"]
		first = pd["first"]
		clearance = pd["clearance"]
		down = pd["down"]
		grow = pd["chain"]["grow"]
		if pd["e_back"] > 0.0:
			e_back = minf(pd["e_back"], e_front - 0.01)
		pd["chain"]["e_front"] = e_front
		_rng.seed = pd["seed"]
	else:
		# Someone else made a lone path piece: a straight slab.
		back = Transform3D(Basis.IDENTITY, Vector3(0, size.y * 0.5, size.z * 0.5))
		front = Transform3D(Basis.IDENTITY, Vector3(0, size.y * 0.5, -size.z * 0.5))
	var airborne := clearance > 0.7
	var mesh := _build_path_mesh(back, front, first, down, clearance if airborne else 0.0, size.x / 3.0)
	var mi := _instance(visual, mesh, _material(PATH_SHADER), airborne)
	mi.set_instance_shader_parameter("grow", grow)
	mi.set_instance_shader_parameter("melt", Vector4(e_back, e_front, FAR, 0.0))
	mi.extra_cull_margin = 1.0
	if pd != null:
		pd["chain"]["mi"] = mi
	structure.destroyed.connect(fx.piece_destroyed.bind(structure, mi, "path"))


static func _profile_normals() -> PackedVector2Array:
	if _profile_n.is_empty():
		var n := PROFILE.size()
		for j in n:
			var a: Vector3 = PROFILE[(j + n - 1) % n]
			var b: Vector3 = PROFILE[j]
			var c: Vector3 = PROFILE[(j + 1) % n]
			var e1 := Vector2(b.x - a.x, b.y - a.y).normalized()
			var e2 := Vector2(c.x - b.x, c.y - b.y).normalized()
			var nn := (Vector2(-e1.y, e1.x) + Vector2(-e2.y, e2.x)).normalized()
			_profile_n.append(nn)
	return _profile_n


## Sweeps the cross-section from the previous piece's leading frame to this piece's, so
## consecutive pieces meet on exactly the same ring of vertices. Mesh data per vertex:
##   UV       x across in half-widths (-1..1, a little more on the outer lip), y 0..1 along
##   CUSTOM0  xyz offset from the centre line (the shader shrinks it to taper the ribbon),
##            w zone: 0 top, 1 belly, 2..3 icicle root..tip
##   CUSTOM1  xyz offset from an icicle's root (zero elsewhere)
static func _build_path_mesh(back: Transform3D, front: Transform3D, taper: bool, down: Vector3, clearance: float, sx: float) -> ArrayMesh:
	var pn := _profile_normals()
	var np := PROFILE.size()
	var p0 := back.origin
	var p1 := front.origin
	var seg_len := maxf(p0.distance_to(p1), 0.01)
	var t0 := -back.basis.z * seg_len
	var t1 := -front.basis.z * seg_len
	var bx := back.basis.x
	var fxv := front.basis.x

	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var c0 := PackedFloat32Array()
	var c1 := PackedFloat32Array()
	var idx := PackedInt32Array()
	var centres := []
	var rights := []
	var ups := []
	var fwds := []

	for r in RINGS:
		var v := float(r) / float(RINGS - 1)
		var v2 := v * v
		var v3 := v2 * v
		var c := p0 * (2.0 * v3 - 3.0 * v2 + 1.0) + t0 * (v3 - 2.0 * v2 + v) + p1 * (-2.0 * v3 + 3.0 * v2) + t1 * (v3 - v2)
		var tan := p0 * (6.0 * v2 - 6.0 * v) + t0 * (3.0 * v2 - 4.0 * v + 1.0) + p1 * (-6.0 * v2 + 6.0 * v) + t1 * (3.0 * v2 - 2.0 * v)
		var fwd := tan.normalized()
		var right := bx.lerp(fxv, v)
		right = (right - fwd * right.dot(fwd)).normalized()
		var up := right.cross(fwd)
		centres.append(c)
		rights.append(right)
		ups.append(up)
		fwds.append(fwd)
		var s := 1.0
		if taper:
			s = sqrt(minf(1.0, (v + 0.015) / 0.7))
		for j in np:
			var pp: Vector3 = PROFILE[j]
			var off := (right * pp.x * sx + up * pp.y) * s
			verts.append(c + off)
			norms.append((right * pn[j].x + up * pn[j].y).normalized())
			uvs.append(Vector2(pp.x / 1.5, v))
			c0.append(off.x)
			c0.append(off.y)
			c0.append(off.z)
			c0.append(pp.z)
			c1.append(0.0)
			c1.append(0.0)
			c1.append(0.0)
			c1.append(0.0)

	for r in RINGS - 1:
		for j in np:
			var a := r * np + j
			var b := r * np + (j + 1) % np
			var c := (r + 1) * np + (j + 1) % np
			var d := (r + 1) * np + j
			idx.append(a)
			idx.append(c)
			idx.append(b)
			idx.append(a)
			idx.append(d)
			idx.append(c)
	# end caps (hidden inside the ribbon at joints, visible when a neighbour is gone)
	var last := (RINGS - 1) * np
	# (fanned from a keel point: every other profile point is visible from it, so no
	# cap triangle pokes out above the snow banks)
	var hub := 12
	for j in np:
		var j2 := (j + 1) % np
		if j == hub or j2 == hub:
			continue
		idx.append(hub)
		idx.append(j)
		idx.append(j2)
		idx.append(last + hub)
		idx.append(last + j2)
		idx.append(last + j)

	# icicles under spans that hang in the air
	if clearance > 0.7:
		var count := _rng.randi_range(3, 7)
		for i in count:
			var v := _rng.randf_range(0.06, 0.94)
			var rf := v * float(RINGS - 1)
			var r0 := mini(int(rf), RINGS - 2)
			var f := rf - float(r0)
			var c: Vector3 = (centres[r0] as Vector3).lerp(centres[r0 + 1], f)
			var right: Vector3 = (rights[r0] as Vector3).lerp(rights[r0 + 1], f).normalized()
			var up: Vector3 = (ups[r0] as Vector3).lerp(ups[r0 + 1], f).normalized()
			var fwd: Vector3 = (fwds[r0] as Vector3).lerp(fwds[r0 + 1], f).normalized()
			var px := _rng.randf_range(-1.3, 1.3)
			if _rng.randf() < 0.6:
				px = signf(px) * _rng.randf_range(0.95, 1.35)   # most hang off the edges
			var ax := absf(px)
			var py := -0.54 if ax <= 0.48 else lerpf(-0.54, -0.36, clampf((ax - 0.48) / 0.78, 0.0, 1.0))
			if ax > 1.26:
				py = lerpf(-0.36, -0.13, (ax - 1.26) / 0.4)
			var drop := minf(_rng.randf_range(0.4, 1.1) * _rng.randf_range(0.7, 2.0), clearance - 0.25)
			if drop < 0.25:
				continue
			var rad := 0.09 + drop * 0.07
			var root := c + right * px * sx + up * (py + 0.06)
			var base := verts.size()
			for k in 5:
				var ang := TAU * float(k) / 5.0 + float(i)
				var ro := (right * cos(ang) + fwd * sin(ang)) * rad
				var pos := root + ro
				verts.append(pos)
				norms.append(ro.normalized())
				uvs.append(Vector2(px / 1.5, v))
				var off := pos - c
				c0.append(off.x)
				c0.append(off.y)
				c0.append(off.z)
				c0.append(2.0)
				c1.append(0.0)
				c1.append(0.0)
				c1.append(0.0)
				c1.append(0.0)
			var tip := root + down * drop + right * _rng.randf_range(-0.04, 0.04)
			verts.append(tip)
			norms.append(down)
			uvs.append(Vector2(px / 1.5, v))
			var toff := tip - c
			c0.append(toff.x)
			c0.append(toff.y)
			c0.append(toff.z)
			c0.append(3.0)
			var dv := tip - root
			c1.append(dv.x)
			c1.append(dv.y)
			c1.append(dv.z)
			c1.append(0.0)
			for k in 5:
				idx.append(base + k)
				idx.append(base + (k + 1) % 5)
				idx.append(base + 5)

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_CUSTOM0] = c0
	arrays[Mesh.ARRAY_CUSTOM1] = c1
	arrays[Mesh.ARRAY_INDEX] = idx
	var flags := (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) \
		| (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
	return mesh


# ------------------------------------------------------------------ wall

static func _wall_visual(visual: Node3D, structure: Node3D, size: Vector3) -> void:
	var fx = IceFx.current()
	var c: float = fx.clock
	var mesh := _wall_mesh(size, randi() % 3)
	var mi := _instance(visual, mesh, _material(WALL_SHADER), true)
	mi.set_instance_shader_parameter("life", Vector4(c, _expire_time(structure, c), FAR, randf()))
	mi.extra_cull_margin = 2.0
	structure.destroyed.connect(fx.piece_destroyed.bind(structure, mi, "wall"))


static func _wall_mesh(size: Vector3, variant: int) -> ArrayMesh:
	var key := "%s%d|%.1f|%.1f|%.1f" % [Worn.tag(), variant, size.x, size.y, size.z]
	var m: ArrayMesh = _wall_meshes.get(key)
	if m == null:
		m = Worn.mesh("ice_wall", size, variant)
		if m == null:
			m = _build_wall_mesh(size, 1000 + variant * 77)
		_wall_meshes[key] = m
	return m


## A row of leaning hexagonal crystals with jagged tips, tallest in the middle, with a
## litter of small crystals around the foot. Per vertex:
##   UV     x 0..1 across its facet, y height in the wall 0..1
##   UV2    x facet width (m), y height above the wall's base (m): the shader grows from this
##   COLOR  r start delay 0..1, g crystal seed, b 1 on tip facets
static func _build_wall_mesh(size: Vector3, seed_value: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var w := size.x
	var h := size.y
	var d := size.z
	var st := {
		"v": PackedVector3Array(), "n": PackedVector3Array(), "uv": PackedVector2Array(),
		"uv2": PackedVector2Array(), "col": PackedColorArray(), "h": h,
	}
	var n_main := maxi(5, int(round(w / 0.8)))
	for i in n_main:
		var t := float(i) / float(n_main - 1)
		var x := lerpf(-w * 0.5 + 0.5, w * 0.5 - 0.5, t) + rng.randf_range(-0.12, 0.12)
		var bell := 1.0 - pow(absf(t - 0.5) * 2.0, 2.0)
		var hh := h * (0.7 + 0.24 * bell + rng.randf_range(-0.07, 0.1))
		if i % 2 == 1:
			hh *= rng.randf_range(0.78, 0.92)     # alternate tall / short for a jagged crown
		hh = minf(hh, h * 1.04)
		var a := rng.randf_range(0.5, 0.72)
		var b := d * rng.randf_range(0.5, 0.62)
		var lean_x := (t - 0.5) * 0.22 + rng.randf_range(-0.05, 0.05)
		var lean_z := rng.randf_range(-0.035, 0.035)
		var z := rng.randf_range(-0.08, 0.08)
		var delay := absf(t - 0.5) * 2.0 * 0.75 + rng.randf_range(0.0, 0.25)
		_add_crystal(st, rng, Vector3(x, -h * 0.5, z), a, b, hh, lean_x, lean_z, delay)
	# small crystals crowding the foot on both faces (the base is about 1 m underground)
	var n_small := maxi(4, int(round(w * 1.3)))
	for i in n_small:
		var x := rng.randf_range(-w * 0.5 + 0.2, w * 0.5 - 0.2)
		var side := -1.0 if i % 2 == 0 else 1.0
		var hh := rng.randf_range(1.9, 3.1)
		var a := rng.randf_range(0.22, 0.36)
		var b := rng.randf_range(0.2, 0.3)
		var z := side * rng.randf_range(0.3, 0.5)
		_add_crystal(st, rng, Vector3(x, -h * 0.5, z), a, b, hh,
			rng.randf_range(-0.2, 0.2) + x / w * 0.25, side * rng.randf_range(0.1, 0.3),
			0.35 + rng.randf_range(0.0, 0.65))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = st["v"]
	arrays[Mesh.ARRAY_NORMAL] = st["n"]
	arrays[Mesh.ARRAY_TEX_UV] = st["uv"]
	arrays[Mesh.ARRAY_TEX_UV2] = st["uv2"]
	arrays[Mesh.ARRAY_COLOR] = st["col"]
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.custom_aabb = AABB(Vector3(-w * 0.5 - 1.5, -h * 0.5, -2.0), Vector3(w + 3.0, h * 1.15, 4.0))
	return mesh


static func _add_crystal(st: Dictionary, rng: RandomNumberGenerator, base: Vector3, a: float, b: float,
		hh: float, lean_x: float, lean_z: float, delay: float) -> void:
	var rot := rng.randf_range(0.0, TAU)
	var sh := rng.randf_range(0.66, 0.84)
	var seed_v := rng.randf()
	var apex := base + Vector3(lean_x * hh + rng.randf_range(-0.35, 0.35) * a, hh, lean_z * hh + rng.randf_range(-0.3, 0.3) * b)
	var lo := []
	var hi := []
	for k in 6:
		var ang := rot + TAU * float(k) / 6.0
		var ex := cos(ang) * a
		var ez := sin(ang) * b
		lo.append(base + Vector3(ex * 1.05, 0.0, ez * 1.05))
		var y := hh * sh * rng.randf_range(0.9, 1.06)
		hi.append(base + Vector3(ex * 0.86 + lean_x * y, y, ez * 0.86 + lean_z * y))
	var axis_mid := base + Vector3(lean_x * hh * 0.5, hh * 0.5, lean_z * hh * 0.5)
	var col := Color(clampf(delay, 0.0, 1.0), seed_v, 0.0, 1.0)
	var tip := Color(col.r, col.g, 1.0, 1.0)
	for k in 6:
		var k2 := (k + 1) % 6
		var l0: Vector3 = lo[k]
		var l1: Vector3 = lo[k2]
		var h0: Vector3 = hi[k]
		var h1: Vector3 = hi[k2]
		var fw := l0.distance_to(l1)
		var out := ((l0 + l1 + h0 + h1) * 0.25 - axis_mid)
		out.y = 0.0
		_tri(st, base.y, l0, l1, h1, Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), fw, col, out)
		_tri(st, base.y, l0, h1, h0, Vector2(0, 0), Vector2(1, 1), Vector2(0, 1), fw, col, out)
		var tw := h0.distance_to(h1)
		_tri(st, base.y, h0, h1, apex, Vector2(0, 0), Vector2(1, 0), Vector2(0.5, 1), tw, tip, out + Vector3(0, 0.3, 0))


static func _tri(st: Dictionary, base_y: float, a: Vector3, b: Vector3, c: Vector3,
		ua: Vector2, ub: Vector2, uc: Vector2, width: float, col: Color, out: Vector3) -> void:
	var n := (c - a).cross(b - a)
	if n.dot(out) < 0.0:
		var tmp := b
		b = c
		c = tmp
		var tu := ub
		ub = uc
		uc = tu
		n = -n
	n = n.normalized()
	var h: float = st["h"]
	var pts := [a, b, c]
	var us := [ua, ub, uc]
	for i in 3:
		var p: Vector3 = pts[i]
		st["v"].append(p)
		st["n"].append(n)
		st["uv"].append(Vector2(us[i].x, (p.y - base_y) / h))
		st["uv2"].append(Vector2(width, p.y - base_y))
		st["col"].append(col)


# ------------------------------------------------------------------ sheet

static func _sheet_visual(visual: Node3D, structure: Node3D, size: Vector3) -> void:
	var fx = IceFx.current()
	var c: float = fx.clock
	var mesh: ArrayMesh
	if structure.mesh_data.is_empty():
		mesh = _sheet_mesh(size.x * 0.5)         # a level rink with no ground to follow
	else:
		mesh = ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, structure.mesh_data)
	var mi := _instance(visual, mesh, _material(SHEET_SHADER), false)
	mi.name = "Ice"
	mi.set_instance_shader_parameter("life", Vector4(c, _expire_time(structure, c), FAR, randf()))
	structure.destroyed.connect(fx.piece_destroyed.bind(structure, mi, "sheet"))


static func _sheet_mesh(radius: float) -> ArrayMesh:
	var key := snappedf(radius, 0.1)
	if not _sheet_meshes.has(key):
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,
			Drape.arrays(PackedByteArray(), radius, "sheet", radius * 3.0, 0.055))
		_sheet_meshes[key] = m
	return _sheet_meshes[key]


static func _piece_mesh(structure: Node3D) -> MeshInstance3D:
	var v := structure.get_node_or_null("Visual")
	if v == null or v.get_child_count() == 0:
		return null
	return v.get_child(0) as MeshInstance3D


## The grid of a rink changed (it melted somewhere, or lies differently): draw it again.
static func sheet_mesh_changed(structure: Node3D) -> void:
	var mi := _piece_mesh(structure)
	if mi == null or structure.mesh_data.is_empty():
		return
	var mesh: ArrayMesh = mi.mesh
	mesh.clear_surfaces()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, structure.mesh_data)


## Cast again: its full time back, and a pale flash as it freezes over.
static func sheet_renewed(structure: Node3D) -> void:
	var mi := _piece_mesh(structure)
	if mi == null:
		return
	var c: float = IceFx.get_inst().clock
	mi.set_instance_shader_parameter("life", Vector4(c - 0.4, _expire_time(structure, c), FAR, randf()))


## A path piece or wall melts: its end comes sooner, and the shaders already draw the end.
static func time_left_changed(structure: Node3D) -> void:
	var mi := _piece_mesh(structure)
	if mi == null:
		return
	var at := _expire_time(structure, IceFx.get_inst().clock)
	if structure.kind == "path":
		var m = mi.get_instance_shader_parameter("melt")
		if m is Vector4:
			mi.set_instance_shader_parameter("melt", Vector4(at - 0.05, at, m.z, m.w))
	elif structure.kind == "wall":
		var l = mi.get_instance_shader_parameter("life")
		if l is Vector4:
			mi.set_instance_shader_parameter("life", Vector4(l.x, at, l.z, l.w))

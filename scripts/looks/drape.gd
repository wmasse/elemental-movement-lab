extends RefCounted
## Rinks, puddles and mud lie ON the ground: instead of a level disc, each one is a thin skin
## that follows whatever is under it (a hillside, a ramp, the top of a pillar) and stops where
## the ground drops away. What you see and what you stand on are the same surface.
##
##   lay()     casts rays round the spot, tilts the piece to the average slope and measures how
##             far the real ground differs from that tilt along each spoke. The result is one
##             small byte array: it is what the other players are sent, so nobody measures twice.
##   arrays()  turns it into mesh data (one polar grid per piece)
##   faces()   the same grid as collision triangles, minus the cells that have melted
##   burn()    melts the grid where a flame touches it (see structure.gd, heat())
##
## Byte layout: [flags (1 = lies on earth, so water turns it to mud), centre height,
## then for every spoke: reach (share of the outer radius), one height per ring].

const QUANT := 0.02          # m per height step (+-2.5 m around the tilted plane)
const REACH_Q := 250.0
const LIP := 0.45            # m the ground may jump between two samples before it counts as an edge
const SLOPE := 0.8           # ...plus this much per metre of distance
const GAP := 0.05            # skin above the ground (m)
const MELTED := 0.55         # melt value at which ice is gone (the sheet shader cuts at the same value)


static func grid_of(radius: float) -> Vector2i:
	return Vector2i(32, 7) if radius > 4.0 else Vector2i(16, 4)


## How far out the ground is measured: the widest the piece is ever drawn.
static func outer_of(radius: float) -> float:
	return radius * (1.12 if radius > 4.0 else 1.3)


static func valid(ground, radius: float) -> bool:
	if typeof(ground) != TYPE_PACKED_BYTE_ARRAY:
		return false
	var g := grid_of(radius)
	return ground.size() == 2 + g.x * (1 + g.y)


# ------------------------------------------------------------------ measuring

## Pieces water and ice do not rest on (they are replaced, or lie beside each other).
static func _skip(tree: SceneTree, also: Array) -> Array[RID]:
	var out: Array[RID] = []
	for g in ["water", "mud", "ice"]:
		for s in tree.get_nodes_in_group(g):
			if s is CollisionObject3D and (g != "ice" or s.get("kind") != "path"):
				out.append(s.get_rid())
	for s in tree.get_nodes_in_group("structure"):
		if s.get("dying") == true and s is CollisionObject3D:
			out.append(s.get_rid())
	for r in also:
		out.append(r)
	return out


## Returns {"xf": Transform3D, "ground": bytes}, or {} when there is no ground under `pos`.
static func lay(root: Node3D, pos: Vector3, radius: float, lift: float, also: Array = [], drop := 1.2) -> Dictionary:
	if root == null or not root.is_inside_tree():
		return {}
	var space := root.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.new()
	q.collision_mask = 1
	q.hit_back_faces = false
	var skip := _skip(root.get_tree(), also)
	q.exclude = skip
	q.from = pos + Vector3.UP * 0.6
	q.to = pos + Vector3.DOWN * drop
	var mid := space.intersect_ray(q)
	if mid.is_empty():
		mid = _beside(space, q)
	if mid.is_empty() or mid.normal.y < 0.6:
		return {}
	var on_ice: bool = mid.collider.is_in_group("ice")
	if not on_ice:
		# ice paths are not ground for a rink on the ground (only for one cast on a path)
		for s in root.get_tree().get_nodes_in_group("ice"):
			if s is CollisionObject3D and s.get("kind") == "path":
				skip.append(s.get_rid())
		q.exclude = skip
	var c: Vector3 = mid.position
	var n := _tilt(space, q, c, mid.normal, radius * 0.6)
	var x := (Vector3.RIGHT - n * n.x).normalized()
	var bs := Basis(x, n, x.cross(n))
	var g := grid_of(radius)
	var outer := outer_of(radius)
	var step := outer / g.y
	var bytes := PackedByteArray()
	bytes.append(0 if on_ice else 1)
	bytes.append(_q(0.0))
	for s in g.x:
		var ang := TAU * float(s) / float(g.x)
		var dir := bs * Vector3(cos(ang), 0.0, sin(ang))
		var hs := PackedFloat32Array([0.0])
		var reach := outer
		for r in range(1, g.y + 1):
			var h := _height(space, q, c + dir * (step * r), n, hs[r - 1], step)
			if is_nan(h):
				# the ground ends between the last sample and this one: find the edge
				var lo := step * (r - 1)
				var hi := step * r
				for i in 4:
					var m := (lo + hi) * 0.5
					if is_nan(_height(space, q, c + dir * m, n, hs[r - 1], m - step * (r - 1))):
						hi = m
					else:
						lo = m
				reach = maxf(lo - 0.04, 0.05)
				break
			hs.append(h)
		if reach < outer:
			# measure this short spoke again, evenly
			hs = PackedFloat32Array([0.0])
			for r in range(1, g.y + 1):
				var d := reach * r / g.y
				var h := _height(space, q, c + dir * d, n, hs[r - 1], reach / g.y)
				hs.append(hs[r - 1] if is_nan(h) else h)
		bytes.append(int(round(reach / outer * REACH_Q)))
		for r in range(1, g.y + 1):
			bytes.append(_q(hs[r]))
	return {"xf": Transform3D(bs, c + n * lift), "ground": bytes, "on": mid.collider}


static func _q(h: float) -> int:
	return clampi(int(round(h / QUANT)) + 127, 0, 254)


static func _height(space: PhysicsDirectSpaceState3D, q: PhysicsRayQueryParameters3D, at: Vector3,
		n: Vector3, prev: float, step: float) -> float:
	var tol := LIP + step * SLOPE
	q.from = at + n * (prev + tol)
	q.to = at + n * (prev - tol)
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		hit = _beside(space, q)
	if hit.is_empty() or hit.normal.dot(n) < 0.5:
		return NAN
	var h: float = (hit.position - at).dot(n)
	return NAN if absf(h) > 2.4 else h


## A ray exactly along the seam between two ground triangles can slip through: look again just
## beside it before calling it the end of the ground.
static func _beside(space: PhysicsDirectSpaceState3D, q: PhysicsRayQueryParameters3D) -> Dictionary:
	var off := Vector3(0.017, 0.0, 0.011)
	q.from += off
	q.to += off
	return space.intersect_ray(q)


## Least-squares slope of the ground within `r` of `c`, ignoring samples past an edge.
static func _tilt(space: PhysicsDirectSpaceState3D, q: PhysicsRayQueryParameters3D, c: Vector3, n0: Vector3, r: float) -> Vector3:
	var sxx := 0.0
	var szz := 0.0
	var sxz := 0.0
	var sxy := 0.0
	var szy := 0.0
	var got := 0
	for i in 12:
		var ang := TAU * float(i) / 12.0
		var d := r * (1.0 if i % 2 == 0 else 0.5)
		var x := cos(ang) * d
		var z := sin(ang) * d
		var guess := -(n0.x * x + n0.z * z) / maxf(n0.y, 0.3)
		q.from = c + Vector3(x, guess + 0.5 + d * 0.5, z)
		q.to = c + Vector3(x, guess - 0.5 - d * 0.5, z)
		var hit := space.intersect_ray(q)
		if hit.is_empty() or hit.normal.y < 0.5:
			continue
		var y: float = hit.position.y - c.y
		sxx += x * x
		szz += z * z
		sxz += x * z
		sxy += x * y
		szy += z * y
		got += 1
	var det := sxx * szz - sxz * sxz
	if got < 4 or absf(det) < 0.001:
		return n0
	var a := (sxy * szz - szy * sxz) / det
	var b := (szy * sxx - sxy * sxz) / det
	var n := Vector3(-a, 1.0, -b).normalized()
	return n if n.y > 0.6 else n0


# ------------------------------------------------------------------ mesh

static func on_earth(ground: PackedByteArray) -> bool:
	return ground.size() > 0 and ground[0] & 1 == 1


## Where spoke `s` starts in the bytes.
static func _spoke(ground: PackedByteArray, g: Vector2i, s: int) -> int:
	return 2 + posmod(s, g.x) * (1 + g.y)


static func _h_at(ground: PackedByteArray, g: Vector2i, o: int, outer: float, d: float) -> float:
	var reach := maxf(ground[o] / REACH_Q * outer, 0.01)
	var f := clampf(d / reach, 0.0, 1.0) * g.y
	var r := mini(int(f), g.y - 1)
	var a := 0.0 if r == 0 else (ground[o + r] - 127) * QUANT
	var b := (ground[o + r + 1] - 127) * QUANT
	return lerpf(a, b, f - r)


## The drawn outline, share of the nominal radius. Worked out from where the piece lies, so it
## is the same on every machine.
static func outline(kind: String, th: float, seed: float) -> float:
	if kind == "sheet":
		return 1.0 + 0.045 * sin(3.0 * th + seed) + 0.035 * sin(5.0 * th + seed * 2.3) + 0.022 * sin(8.0 * th + seed * 0.7)
	if kind == "mud":
		return 1.2 + 0.05 * sin(3.0 * th + seed * 1.3) + 0.035 * sin(7.0 * th + seed)
	return 1.06


static func seed_of(pos: Vector3) -> float:
	return fmod(absf(snappedf(pos.x, 0.01) * 1.37 + snappedf(pos.z, 0.01) * 2.11 + snappedf(pos.y, 0.01)), 50.0)


## Mesh data of a piece. UV = (share of the way out, round), UV2 = (nominal radius, this spoke's
## length in metres), COLOR.r = 1 on the outer lip, COLOR.g = melt (sheets).
## For water and mud UV is the flat drawing the puddle shader expects.
static func arrays(ground: PackedByteArray, radius: float, kind: String, seed: float, y: float, mask := PackedByteArray()) -> Array:
	var g := grid_of(radius)
	var outer := outer_of(radius)
	var fr: Array = rings_of(kind, radius)
	var seg := g.x * 2
	var sheet := kind == "sheet"
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var cols := PackedColorArray()
	var flat := ground.is_empty()
	var round_off := PackedFloat32Array()     # water never fills a corner to its tip
	if not flat and not sheet:
		round_off = _rounded(ground, g, outer)
	for s in seg:
		var th := TAU * float(s) / float(seg)
		var want := radius * outline(kind, th, seed)
		var oa := 0
		var ob := 0
		var reach := want
		if not flat:
			oa = _spoke(ground, g, s / 2)
			ob = oa if s % 2 == 0 else _spoke(ground, g, s / 2 + 1)
			var ra := ground[oa] / REACH_Q * outer
			var rb := ground[ob] / REACH_Q * outer
			if not sheet:
				ra = round_off[s / 2]
				rb = ra if s % 2 == 0 else round_off[(s / 2 + 1) % g.x]
			# between a cut spoke and a whole one, take the short one: nothing hangs over the edge
			reach = minf(want, (ra + rb) * 0.5 if absf(ra - rb) < 0.15 * outer else minf(ra, rb))
		var dir := Vector3(cos(th), 0.0, sin(th))
		for r in fr.size():
			var d: float = fr[r] * reach
			var h := 0.0
			if not flat:
				h = (_h_at(ground, g, oa, outer, d) + _h_at(ground, g, ob, outer, d)) * 0.5
			var lip: bool = sheet and r == fr.size() - 1
			verts.append(Vector3(dir.x * d, h + (y if not lip else -0.06), dir.z * d))
			norms.append(Vector3.UP if not lip else (Vector3.UP * 0.1 + dir).normalized())
			if sheet:
				uvs.append(Vector2(minf(fr[r], 1.0), float(s) / float(seg)))
			else:
				var k: float = fr[r] * outline(kind, th, seed) / 2.4
				uvs.append(Vector2(0.5 + dir.x * k, 0.5 + dir.z * k))
			uv2.append(Vector2(radius, reach))
			var m := 0.0
			if sheet and not mask.is_empty():
				m = mask[s * fr.size() + r] / 255.0
			cols.append(Color(1.0 if lip else 0.0, m, 0.0, 1.0))
	var idx := PackedInt32Array()
	var nr := fr.size()
	for s in seg:
		var s2 := (s + 1) % seg
		for r in nr - 1:
			var a := s * nr + r
			var b := s2 * nr + r
			var c := s2 * nr + r + 1
			var e := s * nr + r + 1
			if r > 0:
				idx.append_array([a, c, b])
			idx.append_array([a, e, c])
	if not flat:
		_smooth(verts, norms, idx, nr, sheet)
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = verts
	out[Mesh.ARRAY_NORMAL] = norms
	out[Mesh.ARRAY_TEX_UV] = uvs
	out[Mesh.ARRAY_TEX_UV2] = uv2
	out[Mesh.ARRAY_COLOR] = cols
	out[Mesh.ARRAY_INDEX] = idx
	return out


## The reach of each spoke, limited by its neighbours and evened out: on a square pillar top a
## puddle comes out round instead of star-shaped.
static func _rounded(ground: PackedByteArray, g: Vector2i, outer: float) -> PackedFloat32Array:
	var low := PackedFloat32Array()
	for s in g.x:
		var m := outer
		for k in [-1, 0, 1]:
			m = minf(m, ground[_spoke(ground, g, s + k)] / REACH_Q * outer)
		low.append(m)
	var out := PackedFloat32Array()
	for s in g.x:
		var mean := (low[posmod(s - 1, g.x)] + low[s] * 2.0 + low[(s + 1) % g.x]) * 0.25
		out.append(minf(mean, ground[_spoke(ground, g, s)] / REACH_Q * outer))
	return out


static func rings_of(kind: String, radius: float) -> Array:
	if kind != "sheet":
		return [0.0, 0.3, 0.6, 0.85, 1.0]
	if radius > 4.0:
		return [0.0, 0.14, 0.28, 0.42, 0.56, 0.7, 0.82, 0.93, 1.0, 1.03]
	return [0.0, 0.3, 0.58, 0.82, 1.0, 1.035]


## Smooth normals, so the slope catches the light as the ground does.
static func _smooth(verts: PackedVector3Array, norms: PackedVector3Array, idx: PackedInt32Array, nr: int, sheet: bool) -> void:
	var acc := PackedVector3Array()
	acc.resize(verts.size())
	for i in range(0, idx.size(), 3):
		var a := verts[idx[i]]
		var n := (verts[idx[i + 2]] - a).cross(verts[idx[i + 1]] - a)
		for k in 3:
			acc[idx[i + k]] += n
	var mid := Vector3.ZERO
	for i in range(0, verts.size(), nr):
		mid += acc[i]
	for i in verts.size():
		if sheet and i % nr == nr - 1:
			continue
		var n := mid if i % nr == 0 else acc[i]
		if n.length_squared() > 0.0000001:
			n = n.normalized()
			norms[i] = n if n.y > 0.0 else -n


## Collision triangles of the mesh data, without the lip and without what has melted.
static func faces(arr: Array, kind: String, radius: float, down := 0.0) -> PackedVector3Array:
	var nr := rings_of(kind, radius).size()
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var col: PackedColorArray = arr[Mesh.ARRAY_COLOR]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var out := PackedVector3Array()
	var sheet := kind == "sheet"
	var off := Vector3(0, down, 0)
	for i in range(0, idx.size(), 3):
		var a := idx[i]
		var b := idx[i + 1]
		var c := idx[i + 2]
		if sheet and (a % nr == nr - 1 or b % nr == nr - 1 or c % nr == nr - 1):
			continue
		if col[a].g + col[b].g + col[c].g > MELTED * 3.0:
			continue
		out.append(v[a] - off)
		out.append(v[b] - off)
		out.append(v[c] - off)
	return out


## Melt the grid along a flame from `a` to `b` (both in the piece's space). `mask` is changed in
## place; returns how much of the ice is left (0..1, by area), or -1 when nothing was touched.
static func burn(arr: Array, mask: PackedByteArray, a: Vector3, b: Vector3, radius: float, dose: float) -> float:
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var ab := b - a
	var len2 := maxf(ab.length_squared(), 0.0001)
	var touched := false
	for i in v.size():
		if mask[i] == 255:
			continue
		var p := v[i]
		var d := p.distance_to(a + ab * clampf((p - a).dot(ab) / len2, 0.0, 1.0))
		if d < radius:
			mask[i] = mini(255, mask[i] + int(ceil(255.0 * dose * minf(1.0, 1.6 * (1.0 - d / radius)))))
			touched = true
	return left_of(arr, mask) if touched else -1.0


static func left_of(arr: Array, mask: PackedByteArray) -> float:
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var full := 0.0
	var left := 0.0
	for i in v.size():
		var w := Vector2(v[i].x, v[i].z).length()    # an outer vertex stands for more ice
		full += w
		if mask[i] < 255.0 * MELTED:
			left += w
	return left / maxf(full, 0.001)

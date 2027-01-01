extends "res://scripts/skins/skin.gd"
## ICE, legendary: "Winding Down". A music-box dancer whose key is still turning. Nobody is turning it.

const DIR := "res://scripts/skins/ice/winding_down/"
const ART := "res://assets/skins/winding_down/"
const NOTE := 7                 # particle kind added by this skin's ice_particles.gdshader

const BRASS := Color(0.86, 0.62, 0.22)
const MINT := Color(0.60, 0.91, 0.79)
const BONE := Color(0.97, 0.945, 0.89)
const BLACK := Color(0.13, 0.11, 0.17)


func _init() -> void:
	note = "A music-box dancer whose key is still turning. Nobody is turning it."
	swatch = [BONE, MINT, BRASS]
	tint = MINT
	glb = ART + "winding_down.glb"
	replaces = ["torso", "head", "arms", "legs", "back", "prop", "cloth"]
	rig = DIR + "rig.gd"
	shade_base = {"ao": 1.0, "cam_rim": 0.3, "cam_rim_color": Color(0.72, 1.0, 0.9)}
	shade = {
		"bone": {"gloss": 0.75, "gloss_size": 0.07, "gloss_color": Color(1.0, 1.0, 1.0), "rim": 0.3, "glow": 0.06},
		"bone_shade": {"gloss": 0.2, "gloss_size": 0.06},
		"black": {"gloss": 0.5, "gloss_size": 0.07, "gloss_color": Color(0.72, 0.78, 0.95)},
		"black_lite": {"gloss": 0.5, "gloss_size": 0.1, "gloss_color": Color(0.8, 0.85, 1.0)},
		"mint": {"glow": 0.12, "rim": 0.25, "gloss": 0.35, "gloss_size": 0.08},
		"mint_hot": {"glow": 0.95, "ao": 0.0},
		"brass": {"gloss": 0.85, "gloss_size": 0.1, "gloss_color": Color(1.0, 0.95, 0.72), "rim": 0.35},
		"brass_dk": {"gloss": 0.5, "gloss_size": 0.08, "gloss_color": Color(1.0, 0.85, 0.55)},
		"paint": {"shade": 0.0},
		"hollow": {"shade": 0.0},
		"lips": {"gloss": 0.5, "gloss_size": 0.1},
	}
	figure = {"shade": 0.95, "lift": 0.28, "rim": 0.45}

	# the ice kit's colour names: what was cyan is mint, violet is brass, the deep blue is black lacquer
	palette = {
		"C_CYAN": Color(0.52, 0.84, 0.73), "C_MINT": Color(0.68, 0.97, 0.85), "C_VIOLET": BRASS,
		"C_DEEP": Color(0.17, 0.145, 0.235), "C_INK": Color(0.08, 0.06, 0.12), "C_FROST": Color(0.90, 0.985, 0.95),
		"C_SNOW": BONE, "C_SNOW_SH": Color(0.70, 0.67, 0.76),
	}
	for n in ["ice_path", "ice_wall", "ice_sheet", "ice_particles", "lane"]:
		shaders[n] = DIR + n + ".gdshader"

	sounds = {
		"ice_trail_loop": {"f": ART + "floor_loop.ogg", "vol": -12.0},
		"ice_trail_start": {"f": ART + "floor_start.wav", "vol": -9.0},
		"ice_trail_end": {"f": ART + "floor_end.wav", "vol": -11.0},
		"ice_dash": {"f": ART + "pirouette.wav", "vol": -6.0},
		"ice_wall": {"f": ART + "mirrors.wav", "vol": -6.0},
		"ice_sheet": {"f": ART + "disc.wav", "vol": -7.0},
		"ice_shatter": {"f": ART + "mirror_break_%d.wav", "n": 2, "vol": -7.0},
		"ult_start_ice": {"f": ART + "wound_up.wav", "vol": -2.0},
		"ult_loop_ice": {"f": ART + "wild_loop.ogg", "vol": -7.0},
		"ult_end": {"f": ART + "run_down.wav", "vol": -6.0},
	}
	# the tune of her box: slow and low when she walks, racing when she flies
	motion = {"f": ART + "tune_loop.ogg", "vol": -15.0, "from": 3.0, "full": 34.0, "slow": 0.62, "fast": 1.45, "ult": 1.9}
	intro_sound = "ult_start_ice"
	previews = [["DANCE FLOOR", ART + "card_path.png"], ["PIROUETTE", ART + "card_dash.png"], ["MIRRORS", ART + "card_wall.png"],
		["MUSIC DISC", ART + "card_sheet.png"], ["WHITEOUT", ART + "card_ult.png"]]
	intro_time = 3.2


func effect(what: String, fx, p, args: Array) -> bool:
	match what:
		"ice:frame":            # [skater state, trailing, flat, delta]: notes come off the floor as she lays it
			if args[1] and randf() < args[3] * 7.0:
				var hv: Vector3 = p.hv()
				var side := hv.cross(Vector3.UP).normalized() * randf_range(-1.3, 1.3)
				fx.emit(NOTE, p.feet() + side + Vector3.UP * 0.3 - hv * 0.04, hv * 0.25 + Vector3.UP * randf_range(1.0, 2.2), randf_range(0.8, 1.3),
					randf_range(0.2, 0.3), 0.3, -0.6, 0.8)
			return false
		"ice:dash":
			_dash(fx, p, args[0])
			return true
		"ice:wall", "ice:sheet":
			var at: Vector3 = args[0]
			for i in 9:
				fx.emit(NOTE, at + Vector3(randf_range(-2.6, 2.6), randf_range(-1.0, 1.6) + (1.0 if what == "ice:sheet" else 0.0), randf_range(-1.6, 1.6)),
					Vector3.UP * randf_range(1.0, 2.6), randf_range(0.7, 1.3), 0.26, 0.38, -0.4, 0.7)
			return false
		"ice:ult_start":
			load(DIR + "fx.gd").rose(args[0], p)
			for i in 20:
				var a := TAU * i / 20.0
				fx.emit(NOTE, p.feet() + Vector3(cos(a), 0.4 + 0.08 * i, sin(a)) * 1.2, p.hv() * 0.7 + Vector3(cos(a + 1.2), 0.7, sin(a + 1.2)) * 5.0,
					randf_range(0.8, 1.3), 0.3, 0.45, 0.0, 1.6)
			return false
	return false


func _dash(fx, p, d: Vector3) -> void:
	var feet: Vector3 = p.feet()
	var hv: Vector3 = p.hv()
	load(DIR + "fx.gd").pirouette(fx.get_parent(), p, d)
	fx.emit(fx.RING, feet + Vector3.UP * 0.08, Vector3.ZERO, 0.36, 1.0, 4.2)
	for i in 8:
		var a := TAU * i / 8.0 + randf() * 0.4
		var o := Vector3(cos(a), 0.0, sin(a))
		fx.emit(NOTE, feet + o * 0.7 + Vector3.UP * randf_range(0.3, 1.5), hv * 0.45 + o * 2.4 + Vector3.UP * randf_range(0.5, 2.0), randf_range(0.5, 0.95),
			0.24, 0.34, -0.3, 1.2)
	for i in 10:
		var side := d.cross(Vector3.UP) * randf_range(-1.5, 1.5)
		fx.emit(fx.STREAK, feet + side + Vector3.UP * randf_range(0.2, 1.7) + d * randf_range(-1.0, 3.0), -d * randf_range(8.0, 18.0),
			randf_range(0.2, 0.34), randf_range(0.04, 0.08), 0.02, 0.0, 0.0, 0.0, d * randf_range(1.4, 3.2))
	for i in 10:
		fx.emit(fx.SHARD, feet + Vector3.UP * 0.15, -d * randf_range(1.0, 5.0) + Vector3(randf_range(-4, 4), randf_range(2.5, 6.0), randf_range(-4, 4)),
			randf_range(0.4, 0.7), randf_range(0.10, 0.2), 0.06, 17.0, 0.4, randf_range(-12.0, 12.0))


# ------------------------------------------------------------------ the folding mirrors

func mesh(what: String, size: Vector3, variant: int) -> Mesh:
	return _mirrors(size, variant) if what == "ice_wall" else null


## Five arched panes hinged into a zigzag. Same data as the normal wall (ice_look.gd
## _build_wall_mesh), with COLOR.b = 0 glass, 0.5 brass, 1 lacquer.
func _mirrors(size: Vector3, variant: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 90 + variant
	var n := maxi(3, int(round(size.x / 1.4)))
	var w := size.x / n
	var base := -size.y * 0.5
	for i in n:
		var t := float(i) / (n - 1)
		var mid := 1.0 - absf(t - 0.5) * 2.0
		var top := base + size.y * (0.80 + 0.17 * mid)
		var fold := size.z * 0.34 * (1.0 if i % 2 == 0 else -1.0)
		var a := Vector3(-size.x * 0.5 + w * i, 0, -fold)
		var b := Vector3(-size.x * 0.5 + w * (i + 1), 0, fold)
		var right := (b - a).normalized()
		var out := right.cross(Vector3.UP).normalized()
		var hw := a.distance_to(b) * 0.5 - 0.02
		var c := (a + b) * 0.5
		var col := Color((1.0 - mid) * 0.8, rng.randf(), 0.0)
		var spring := top - hw          # where the arch begins
		var inner := _arch(hw - 0.13, base + 1.12, spring)
		var outer := _arch(hw, base, spring)
		var place := func(q: Vector2, z: float) -> Vector3: return c + right * q.x + Vector3.UP * q.y + out * z
		for s in [1.0, -1.0]:
			# the pane, set back in its frame
			col.b = 0.0
			var hub := Vector2(0.0, (base + 1.12 + top) * 0.5)
			for k in inner.size():
				var p0: Vector2 = inner[k]
				var p1: Vector2 = inner[(k + 1) % inner.size()]
				_tri(st, [place.call(hub, 0.03 * s), place.call(p0, 0.03 * s), place.call(p1, 0.03 * s)], out * s, col, base,
					[_pane(hub, hw, base, top), _pane(p0, hw, base, top), _pane(p1, hw, base, top)], hw * 2.0)
			# the brass frame's face and the bevel down to the glass; below the pane a lacquered panel
			for k in inner.size():
				var k2 := (k + 1) % inner.size()
				col.b = 1.0 if k == inner.size() - 1 else 0.5
				_quad(st, place.call(outer[k], 0.085 * s), place.call(outer[k2], 0.085 * s), place.call(inner[k2], 0.085 * s), place.call(inner[k], 0.085 * s), out * s, col, base)
				col.b = 0.5
				var cen: Vector3 = place.call(hub, 0.0)
				_quad(st, place.call(inner[k], 0.085 * s), place.call(inner[k2], 0.085 * s), place.call(inner[k2], 0.03 * s), place.call(inner[k], 0.03 * s),
					cen - place.call((inner[k] + inner[k2]) * 0.5, 0.0), col, base)
		col.b = 0.5
		for k in outer.size():          # the outside edge
			var k2 := (k + 1) % outer.size()
			var m2: Vector2 = (outer[k] + outer[k2]) * 0.5
			_quad(st, place.call(outer[k], 0.085), place.call(outer[k2], 0.085), place.call(outer[k2], -0.085), place.call(outer[k], -0.085),
				place.call(m2, 0.0) - place.call(Vector2(0, (base + top) * 0.5), 0.0), col, base)
		var crown := spring + hw * 1.12
		_ball(st, place.call(Vector2(0, crown + 0.08), 0.0), 0.13, col, base)
		_ball(st, place.call(Vector2(0, crown + 0.25), 0.0), 0.06, col, base)
		if i > 0:                       # hinge post with its knobs
			for q in 3:
				if base + 1.4 + q * 1.05 < spring:
					_ball(st, a + Vector3.UP * (base + 1.4 + q * 1.05), 0.10, col, base)
	var mesh := st.commit()
	mesh.custom_aabb = AABB(Vector3(-size.x * 0.5 - 1.0, -size.y * 0.5, -1.5), Vector3(size.x + 2.0, size.y * 1.2, 3.0))
	return mesh


## Outline of an arched panel, counter-clockwise from the lower right; the last edge is the sill.
func _arch(hw: float, low: float, spring: float) -> Array:
	var pts := [Vector2(hw, low)]
	for k in 13:
		var a := PI * k / 12.0
		pts.append(Vector2(cos(a) * hw, spring + sin(a) * hw * 1.12))
	pts.append(Vector2(-hw, low))
	return pts


func _pane(q: Vector2, hw: float, base: float, top: float) -> Vector2:
	return Vector2(q.x / (hw * 2.0) + 0.5, (q.y - base - 1.12) / maxf(top - base - 1.12, 0.1))


func _tri(st: SurfaceTool, v: Array, n: Vector3, col: Color, base: float, uv: Array, width: float) -> void:
	n = n.normalized()
	var order := [0, 1, 2] if (v[1] - v[0]).cross(v[2] - v[0]).dot(n) < 0.0 else [0, 2, 1]
	for i in order:
		st.set_normal(n)
		st.set_color(col)
		st.set_uv(uv[i])
		st.set_uv2(Vector2(width, v[i].y - base))
		st.add_vertex(v[i])


func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3, col: Color, base: float) -> void:
	var uv := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1)]
	_tri(st, [a, b, c], n, col, base, uv, 0.2)
	_tri(st, [a, c, d], n, col, base, uv, 0.2)


func _ball(st: SurfaceTool, c: Vector3, r: float, col: Color, base: float) -> void:
	for i in 4:
		for j in 8:
			var f := func(ii: int, jj: int) -> Vector3:
				var th := PI * ii / 4.0
				var ph := TAU * jj / 8.0
				return Vector3(sin(th) * cos(ph), cos(th), sin(th) * sin(ph)) * r
			var a: Vector3 = f.call(i, j)
			var b: Vector3 = f.call(i, j + 1)
			var d: Vector3 = f.call(i + 1, j)
			var e: Vector3 = f.call(i + 1, j + 1)
			_quad(st, c + a, c + b, c + e, c + d, a + b + d + e, col, base)

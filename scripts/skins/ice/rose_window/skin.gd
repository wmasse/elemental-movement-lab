extends "res://scripts/skins/skin.gd"
## ICE, legendary: "Rose Window". The cathedral lake froze over and kept the windows.

const DIR := "res://scripts/skins/ice/rose_window/"
const ART := "res://assets/skins/rose_window/"
const PANE := 7                 # particle kind added by this skin's ice_particles.gdshader

const COBALT := Color(0.17, 0.39, 0.94)
const VIOLET := Color(0.53, 0.30, 0.94)
const CYAN := Color(0.30, 0.80, 0.98)
const ROSE := Color(0.96, 0.32, 0.57)


func _init() -> void:
	note = "The cathedral lake froze over and kept the windows."
	swatch = [COBALT, CYAN, ROSE]
	tint = CYAN
	glb = ART + "rose_window.glb"
	replaces = ["torso", "head", "arms", "legs", "back", "prop", "cloth"]
	rig = DIR + "rig.gd"
	shade_base = {"ao": 0.9, "cam_rim": 0.3, "cam_rim_color": Color(0.70, 0.90, 1.0)}
	var lit := Color(0.90, 0.98, 1.0)
	shade = {
		"lead": {"gloss": 0.35, "gloss_size": 0.06, "gloss_color": Color(0.6, 0.7, 1.0)},
		"cloth": {"gloss": 0.25, "gloss_size": 0.05, "gloss_color": Color(0.45, 0.55, 1.0)},
		"silver": {"glow": 0.14, "gloss": 0.6, "gloss_size": 0.08, "rim": 0.3, "metal": 0.35},
		"cobalt": {"glow": 0.16, "gloss": 0.8, "gloss_size": 0.10, "gloss_color": lit},
		"violet": {"glow": 0.16, "gloss": 0.8, "gloss_size": 0.10, "gloss_color": lit},
		"cyan": {"glow": 0.20, "gloss": 0.8, "gloss_size": 0.10, "gloss_color": Color.WHITE},
		"rose": {"glow": 0.20, "gloss": 0.8, "gloss_size": 0.10, "gloss_color": Color(1.0, 0.92, 0.96)},
		"gold": {"glow": 0.10, "gloss": 0.8, "gloss_size": 0.10, "gloss_color": Color(1.0, 0.96, 0.75), "metal": 0.5},
		"pale": {"glow": 0.12, "gloss": 0.6, "gloss_size": 0.10},
		"frost": {"glow": 0.22, "rim": 0.3, "gloss": 0.4, "gloss_size": 0.08},
		"hot": {"glow": 0.95, "ao": 0.0},
		"hollow": {"shade": 0.0},
	}
	figure = {"shade": 0.95, "lift": 0.24, "rim": 0.45}

	# the ice kit's colour names
	palette = {
		"C_CYAN": Color(0.27, 0.75, 0.97), "C_MINT": Color(0.68, 0.95, 1.0), "C_VIOLET": Color(0.50, 0.30, 0.92),
		"C_DEEP": Color(0.13, 0.33, 0.90), "C_INK": Color(0.09, 0.08, 0.27), "C_FROST": Color(0.86, 0.97, 1.0),
		"C_SNOW": Color(0.965, 0.98, 1.0), "C_SNOW_SH": Color(0.66, 0.72, 0.97),
	}
	for n in ["ice_path", "ice_wall", "ice_sheet", "ice_particles", "lane", "squall"]:
		shaders[n] = DIR + n + ".gdshader"

	sounds = {
		"ice_trail_loop": {"f": ART + "floor_loop.ogg", "vol": -12.0},
		"ice_trail_start": {"f": ART + "floor_start.wav", "vol": -9.0},
		"ice_trail_end": {"f": ART + "floor_end.wav", "vol": -11.0},
		"ice_dash": {"f": ART + "panes.wav", "vol": -6.0},
		"ice_wall": {"f": ART + "windows.wav", "vol": -6.0},
		"ice_sheet": {"f": ART + "rose.wav", "vol": -7.0},
		"ice_shatter": {"f": ART + "pane_break_%d.wav", "n": 2, "vol": -7.0},
		"ult_start_ice": {"f": ART + "nave.wav", "vol": -2.0},
		"ult_loop_ice": {"f": ART + "nave_loop.ogg", "vol": -7.0},
		"ult_end": {"f": ART + "amen.wav", "vol": -6.0},
	}
	# wet fingers on the rims of glasses: one low chord when she glides, singing when she flies
	motion = {"f": ART + "harmonica_loop.ogg", "vol": -15.0, "from": 3.0, "full": 34.0, "slow": 0.75, "fast": 1.122, "ult": 1.189}
	intro_sound = "ult_start_ice"
	previews = [["GLASS FLOOR", ART + "card_path.png"], ["SLIDING PANES", ART + "card_dash.png"], ["TALL WINDOWS", ART + "card_wall.png"],
		["ROSE WINDOW", ART + "card_sheet.png"], ["WHITEOUT", ART + "card_ult.png"]]
	intro_time = 3.4


func effect(what: String, fx, p, args: Array) -> bool:
	match what:
		"ice:frame":            # [skater state, trailing, flat, delta]: now and then a pane comes off the floor behind her
			if args[1] and randf() < args[3] * 6.0:
				var hv: Vector3 = p.hv()
				var side := hv.cross(Vector3.UP).normalized() * randf_range(-1.3, 1.3)
				fx.emit(PANE, p.feet() + side + Vector3.UP * 0.25 - hv * 0.04, hv * 0.25 + Vector3.UP * randf_range(1.2, 2.6), randf_range(0.7, 1.1),
					randf_range(0.13, 0.2), 0.12, 1.5, 0.8)
			return false
		"ice:dash":
			_dash(fx, p, args[0])
			return true
		"ice:wall", "ice:sheet":
			var at: Vector3 = args[0]
			for i in 10:
				fx.emit(PANE, at + Vector3(randf_range(-2.8, 2.8), randf_range(-1.0, 1.6) + (1.0 if what == "ice:sheet" else 0.0), randf_range(-1.8, 1.8)),
					Vector3(randf_range(-1, 1), randf_range(1.5, 3.4), randf_range(-1, 1)), randf_range(0.7, 1.2), 0.2, 0.14, 4.0, 0.5)
			return false
		"ice:broken":           # [melted, xf, size, kind, n]: whole panes among the chips
			if not args[0]:
				var xf: Transform3D = args[1]
				var sz: Vector3 = args[2]
				for i in 7:
					fx.emit(PANE, xf * Vector3(randf_range(-0.5, 0.5) * sz.x, randf_range(-0.1, 0.5) * sz.y, 0.0),
						Vector3(randf_range(-3, 3), randf_range(1.0, 4.5), randf_range(-3, 3)), randf_range(0.6, 1.0), randf_range(0.18, 0.28), 0.14, 14.0, 0.3)
			return false
		"ice:ult_start":
			_ult_start(fx, p)
			return true
		"ice:ult_end":
			var feet: Vector3 = p.feet()
			var hv: Vector3 = p.hv()
			for i in 26:        # the nave lets go of its glass
				var a := TAU * i / 26.0
				var o := Vector3(cos(a), 0.0, sin(a))
				fx.emit(PANE, feet + o * randf_range(1.2, 3.0) + Vector3.UP * randf_range(1.8, 4.2), hv * 0.6 + o * randf_range(0.5, 3.0), randf_range(0.8, 1.3),
					randf_range(0.2, 0.34), 0.16, 9.0, 0.6)
			return false
	return false


func _dash(fx, p, d: Vector3) -> void:
	var feet: Vector3 = p.feet()
	var hv: Vector3 = p.hv()
	load(DIR + "fx.gd").doors(fx.get_parent(), p, d)
	fx.emit(fx.RING, feet + Vector3.UP * 0.08, Vector3.ZERO, 0.36, 1.0, 4.2)
	var right := d.cross(Vector3.UP).normalized()
	for i in 10:
		var s := 1.0 if i % 2 == 0 else -1.0
		fx.emit(PANE, feet + right * s * randf_range(0.5, 1.1) + Vector3.UP * randf_range(0.3, 1.8) + d * randf_range(0.0, 2.5),
			hv * 0.4 + right * s * randf_range(2.0, 5.0) + Vector3.UP * randf_range(0.5, 2.5), randf_range(0.5, 0.9), randf_range(0.14, 0.24), 0.12, 5.0, 0.9)
	for i in 10:
		var side := right * randf_range(-1.5, 1.5)
		fx.emit(fx.STREAK, feet + side + Vector3.UP * randf_range(0.2, 1.7) + d * randf_range(-1.0, 3.0), -d * randf_range(8.0, 18.0),
			randf_range(0.2, 0.34), randf_range(0.04, 0.08), 0.02, 0.0, 0.0, 0.0, d * randf_range(1.4, 3.2))
	for i in 12:
		fx.emit(fx.SHARD, feet + Vector3.UP * 0.15, -d * randf_range(1.0, 5.0) + Vector3(randf_range(-4, 4), randf_range(2.5, 6.0), randf_range(-4, 4)),
			randf_range(0.4, 0.7), randf_range(0.10, 0.2), 0.06, 17.0, 0.4, randf_range(-12.0, 12.0))


func _ult_start(fx, p) -> void:
	var feet: Vector3 = p.feet()
	var hv: Vector3 = p.hv()
	var d: Vector3 = hv.normalized() if hv.length() > 2.0 else p.flat_forward()
	load(DIR + "fx.gd").great(fx.get_parent(), p, d)
	var right := d.cross(Vector3.UP).normalized()
	var mid := feet + Vector3.UP * 1.5 + d * 2.4 + hv * 0.12
	for i in 30:            # the glass of it, flying outward
		var a := TAU * i / 30.0 + randf() * 0.2
		var o := right * cos(a) + Vector3.UP * sin(a)
		fx.emit(PANE if i % 2 == 0 else fx.SHARD, mid + o * randf_range(0.6, 2.8), hv * 0.75 + o * randf_range(4.0, 9.0) + d * randf_range(0.0, 3.0), randf_range(0.6, 1.0),
			randf_range(0.18, 0.34), 0.14, 7.0, 0.8, randf_range(-8.0, 8.0))
	fx.emit(fx.RING, feet + Vector3.UP * 0.08, hv * 0.5, 0.5, 1.5, 10.0)
	fx.emit(fx.RING, feet + Vector3.UP * 0.1, hv * 0.5, 0.34, 0.8, 5.5)
	for i in 12:
		var a := TAU * i / 12.0
		var o := Vector3(cos(a), 0.0, sin(a))
		fx.emit(fx.PUFF, feet + o * 0.6 + Vector3.UP * 0.2, hv * 0.6 + o * randf_range(5.0, 10.0) + Vector3.UP * randf_range(1.0, 3.0), randf_range(0.45, 0.8),
			0.3, randf_range(0.8, 1.3), 3.0, 2.2, randf_range(-3.0, 3.0))


# ------------------------------------------------------------------ the windows

func mesh(what: String, size: Vector3, variant: int) -> Mesh:
	return _arcade(size, variant) if what == "ice_wall" else null


const GLASS := 0.0
const STONE := 0.5
const RIB := 0.75
const PLINTH := 1.0

var _st: SurfaceTool
var _base := 0.0


## A row of pointed windows between buttresses. Same data as the normal wall (ice_look.gd _build_wall_mesh),
## with COLOR.b = the material and, on glass, UV in metres (see ice_wall.gdshader). The banks of the
## ultimate arrive here too: they are low, and each carries a rib of the nave.
func _arcade(size: Vector3, variant: int) -> ArrayMesh:
	_st = SurfaceTool.new()
	_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_st.set_custom_format(0, SurfaceTool.CUSTOM_RGBA_FLOAT)
	var rng := RandomNumberGenerator.new()
	rng.seed = 300 + variant
	var bank := size.y < 3.2
	var n := maxi(1, int(round(size.x / (1.5 if bank else 1.4))))
	var w := size.x / n
	_base = -size.y * 0.5
	var sill := _base + (1.18 if bank else 1.30)
	var posts: Array = []
	for i in n:
		var t := 0.5 if n == 1 else float(i) / (n - 1)
		var mid := 1.0 - absf(t - 0.5) * 2.0
		var tall := size.y * (0.98 if bank else 0.74 + 0.22 * mid) - (sill - _base)
		var x := -size.x * 0.5 + w * (i + 0.5)
		var col := Color((1.0 - mid) * 0.8, rng.randf(), 0.0)
		_window(Vector3(x, sill, 0), w * 0.5 - 0.13, tall, col, bank)
		posts.append([x - w * 0.5, tall, col])
		posts.append([x + w * 0.5, tall, col])
	# buttresses: as high as the shoulder of their taller neighbour, with a pinnacle
	for i in n + 1:
		var a: Array = posts[maxi(i * 2 - 1, 0)]
		var b: Array = posts[mini(i * 2, posts.size() - 1)]
		var tall := maxf(a[1], b[1]) - (0.30 if bank else 0.55)
		var x := clampf(-size.x * 0.5 + w * i, -size.x * 0.5 + 0.1, size.x * 0.5 - 0.1)
		var c: Color = a[2].lerp(b[2], 0.5)
		c.b = STONE
		var r := 0.095 if bank else 0.15
		var z := 0.17 if bank else 0.27
		_box(Vector3(x, _base, 0), Vector3(r, sill - _base + tall * 0.62, z), c)
		_box(Vector3(x, sill + tall * 0.62, 0), Vector3(r * 0.8, tall * 0.38 - 0.02, z * 0.62), c)
		_spire(Vector3(x, sill + tall - 0.02, 0), r * 0.95, 0.34 if bank else 0.72, c)
	var pc := Color(0.3, 0.5, PLINTH)
	_box(Vector3(0, _base, 0), Vector3(size.x * 0.5 - 0.05, sill - _base, 0.13 if bank else 0.20), pc)
	pc.b = STONE
	_box(Vector3(0, sill - 0.07, 0), Vector3(size.x * 0.5 - 0.02, 0.09, 0.16 if bank else 0.26), pc)
	if bank and size.x > 5.0:
		_rib(0.0)
	var m := _st.commit()
	_st = null
	var up := 9.0 if bank else size.y * 1.35
	m.custom_aabb = AABB(Vector3(-size.x * 0.5 - 1.0, -size.y * 0.5, -5.0 if bank else -1.5), Vector3(size.x + 2.0, up, 10.0 if bank else 3.0))
	return m


func _half(y: float, hw: float, h: float) -> float:
	var sp := h - hw * 1.5
	return hw * (1.0 - pow(clampf((y - sp) / (h - sp), 0.0, 1.0), 1.8))


## One window standing on `at`: glass, a stone arch round it, a mullion and a foiled ring at the top.
func _window(at: Vector3, hw: float, h: float, col: Color, bank: bool) -> void:
	var pts: Array = [Vector2(-hw, 0.0)]
	var sp := h - hw * 1.5
	for i in 8:
		var y := lerpf(sp, h, i / 7.0)
		pts.append(Vector2(-_half(y, hw, h), y))
	for i in range(6, -1, -1):
		var y := lerpf(sp, h, i / 7.0)
		pts.append(Vector2(_half(y, hw, h), y))
	pts.append(Vector2(hw, 0.0))
	col.b = GLASS
	var code := hw + 10.0 * roundf(h * 10.0)
	for s in [1.0, -1.0]:
		var hub := Vector2(0.0, h * 0.45)
		for k in pts.size():
			var a: Vector2 = pts[k]
			var b: Vector2 = pts[(k + 1) % pts.size()]
			_tri([at + Vector3(hub.x, hub.y, 0.02 * s), at + Vector3(a.x, a.y, 0.02 * s), at + Vector3(b.x, b.y, 0.02 * s)], Vector3(0, 0, s), col,
				[hub, a, b], code)
	col.b = STONE
	var fat := 0.055 if bank else 0.085
	var deep := 0.10 if bank else 0.16
	for k in pts.size() - 1:
		_bar(at, pts[k], pts[k + 1], fat, deep, col)
	if not bank:
		_bar(at, Vector2(0, 0), Vector2(0, sp - hw * 0.15), 0.035, 0.08, col)
		# the two lights under the ring end in points of their own
		for s in [-1.0, 1.0]:
			var last := Vector2(0, sp - hw * 0.15)
			for i in 4:
				var f := (i + 1) / 4.0
				var p := Vector2(s * hw * (0.5 * pow(f, 0.6)), sp - hw * 0.15 + hw * 0.36 * f)
				_bar(at, last, p, 0.03, 0.07, col)
				last = p
			for i in 4:
				var f := (i + 1) / 4.0
				var p := Vector2(s * hw * (0.5 + 0.5 * (1.0 - pow(1.0 - f, 1.7))), sp + hw * 0.21 - hw * 0.36 * f)
				_bar(at, last, p, 0.03, 0.07, col)
				last = p
		var c := Vector2(0, sp + hw * 0.58)
		for i in 10:
			var a0 := TAU * i / 10.0
			var a1 := TAU * (i + 1) / 10.0
			_bar(at, c + Vector2(cos(a0), sin(a0)) * hw * 0.33, c + Vector2(cos(a1), sin(a1)) * hw * 0.33, 0.03, 0.07, col)
	_spire(at + Vector3(0, h, 0), 0.055 if bank else 0.085, 0.22 if bank else 0.42, col)


func _bar(at: Vector3, a: Vector2, b: Vector2, fat: float, deep: float, col: Color) -> void:
	var d := (b - a).normalized()
	var n := Vector2(-d.y, d.x) * fat
	a -= d * fat * 0.3
	b += d * fat * 0.3
	var q := [a + n, b + n, b - n, a - n]
	var mid := at + Vector3((a.x + b.x) * 0.5, (a.y + b.y) * 0.5, 0)
	for s in [1.0, -1.0]:
		var v: Array = []
		for p in q:
			v.append(at + Vector3(p.x, p.y, deep * s))
		_quad(v[0], v[1], v[2], v[3], Vector3(0, 0, s), col)
	for k in [0, 2]:
		var p0: Vector2 = q[k]
		var p1: Vector2 = q[k + 1]
		var m3 := at + Vector3((p0.x + p1.x) * 0.5, (p0.y + p1.y) * 0.5, 0) - mid
		_quad(at + Vector3(p0.x, p0.y, deep), at + Vector3(p1.x, p1.y, deep), at + Vector3(p1.x, p1.y, -deep), at + Vector3(p0.x, p0.y, -deep), m3, col)


## A block standing on `at`: half width and half depth in x and z, full height in y.
func _box(at: Vector3, s: Vector3, col: Color) -> void:
	for q in [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]:
		var side := Vector3(q.z, 0, q.x)
		var f := at + Vector3(q.x * s.x, 0, q.z * s.z)
		var o := Vector3(side.x * s.x, 0, side.z * s.z)
		_quad(f - o, f + o, f + o + Vector3.UP * s.y, f - o + Vector3.UP * s.y, q, col)
	var t := at + Vector3.UP * s.y
	_quad(t + Vector3(s.x, 0, s.z), t + Vector3(-s.x, 0, s.z), t + Vector3(-s.x, 0, -s.z), t + Vector3(s.x, 0, -s.z), Vector3.UP, col)


func _spire(at: Vector3, r: float, h: float, col: Color) -> void:
	_box(at, Vector3(r * 1.25, h * 0.12, r * 1.25), col)
	var b := at + Vector3.UP * h * 0.12
	var tip := at + Vector3.UP * h
	for k in 4:
		var a0 := PI * 0.25 + PI * 0.5 * k
		var a1 := a0 + PI * 0.5
		var p0 := b + Vector3(cos(a0), 0, sin(a0)) * r * 1.3
		var p1 := b + Vector3(cos(a1), 0, sin(a1)) * r * 1.3
		_tri([p0, p1, tip], (p0 + p1) * 0.5 - b + Vector3.UP * 0.02, col, [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO], 0.2)


## The rib is only numbers here; the shader bends it over the lane.
func _rib(x: float) -> void:
	var n := 20
	var col := Color(0.55, 0.3, RIB)
	var prof := [[Vector2(-0.10, 0.07), Vector2(0.10, 0.07), Vector2(0, 1)], [Vector2(0.10, 0.07), Vector2(0.06, -0.13), Vector2(1, 0)],
		[Vector2(0.06, -0.13), Vector2(-0.06, -0.13), Vector2(0, -1)], [Vector2(-0.06, -0.13), Vector2(-0.10, 0.07), Vector2(-1, 0)]]
	for i in n:
		for s in prof:
			var v := [[i, s[0]], [i, s[1]], [i + 1, s[1]], [i, s[0]], [i + 1, s[1]], [i + 1, s[0]]]
			for q in v:
				var f := float(q[0]) / n
				var o: Vector2 = q[1] * lerpf(1.25, 0.9, f)
				_st.set_normal(Vector3.UP)
				_st.set_color(col)
				_st.set_uv(Vector2(f, 0))
				_st.set_uv2(Vector2(x, 2.0))
				_st.set_custom(0, Color(o.x, o.y, s[2].x, s[2].y))
				_st.add_vertex(Vector3(x, 0, 0))


func _tri(v: Array, n: Vector3, col: Color, uv: Array, code: float) -> void:
	n = n.normalized()
	var order := [0, 1, 2] if (v[1] - v[0]).cross(v[2] - v[0]).dot(n) < 0.0 else [0, 2, 1]
	for i in order:
		_st.set_normal(n)
		_st.set_color(col)
		_st.set_uv(uv[i])
		_st.set_uv2(Vector2(code, v[i].y - _base))
		_st.set_custom(0, Color(0, 0, 0, 0))
		_st.add_vertex(v[i])


func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3, col: Color) -> void:
	var uv := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1)]
	_tri([a, b, c], n, col, uv, 0.2)
	_tri([a, c, d], n, col, uv, 0.2)

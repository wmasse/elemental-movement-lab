extends Node3D
const AirFx = preload("res://scripts/looks/air/air_fx.gd")
## All of the FIRE kit's visuals: hand and foot flames, glow, flight ribbon, blast, afterburner hoops,
## speed lines and the hover heat ripple. Created by scripts/elements/fire.gd; reads the kit's state
## every rendered frame in update(). Purely visual: nothing here touches movement.
##
## The flames are a few tube meshes with shaders (see flame.gdshader), not particles. Each flame is
## three nested shells drawn in order (magenta plasma, ember body, hot core) so it reads as a cel drawing
## from any angle, including straight down the jet from the chase camera.
##
## Optional hooks on the fire character (scripts/characters/fire_character.gd), used when present:
##   func hand_positions() -> Array   # two world points (left, right)
##   func foot_positions() -> Array   # two world points (left, right)
## Otherwise the single hand_position() is mirrored across the body, and feet are estimated.

const Fx = preload("res://scripts/fx.gd")
const Worn = preload("res://scripts/skins/worn.gd")      # the skin these effects wear
const FlameShader = preload("res://scripts/looks/fire/flame.gdshader")
const HaloShader = preload("res://scripts/looks/fire/halo.gdshader")
const FireballShader = preload("res://scripts/looks/fire/fireball.gdshader")
const RingShader = preload("res://scripts/looks/fire/ring.gdshader")
const TrailShader = preload("res://scripts/looks/fire/trail.gdshader")
const LinesShader = preload("res://scripts/looks/fire/speedlines.gdshader")
const RippleShader = preload("res://scripts/looks/fire/ripple.gdshader")

# ---- palette: classic ember with magenta plasma ----
# (the constants are the normal look; setup() gives a skin's colours to the variables below)
const COLORS := {
	"CORE_A": Color(1.0, 0.97, 0.80), "CORE_B": Color(1.0, 0.84, 0.30),
	"BODY_A": Color(1.0, 0.60, 0.10), "BODY_B": Color(0.97, 0.30, 0.09),
	"PLASMA_A": Color(0.96, 0.17, 0.52), "PLASMA_B": Color(0.52, 0.10, 0.72),
	# Starved flame: everything slides toward a dull red.
	"LOW_CORE_A": Color(1.0, 0.62, 0.18), "LOW_CORE_B": Color(0.95, 0.36, 0.10),
	"LOW_BODY_A": Color(0.86, 0.20, 0.08), "LOW_BODY_B": Color(0.62, 0.08, 0.08),
	"LOW_PLASMA_A": Color(0.52, 0.07, 0.16), "LOW_PLASMA_B": Color(0.33, 0.05, 0.20),
	"RING_A": Color(0.96, 0.17, 0.52), "RING_B": Color(0.974, 0.4605, 0.688),
	"HOOP_A": Color(1.0, 0.60, 0.10), "HOOP_B": Color(1.0, 0.84, 0.30), "HOOP_C": Color(1.0, 0.97, 0.80),
	"FAN_A": Color(1.0, 0.97, 0.80), "FAN_B": Color(1.0, 0.60, 0.10),      # what a fanned flame brightens towards
	"HALO": Color(1.0, 0.42, 0.25), "HALO_LOW": Color(0.8, 0.12, 0.1),
	"FLASH_IGNITE": Color(1.0, 0.78, 0.4), "FLASH_BURN": Color(1.0, 0.7, 0.45), "FLASH_BLAST": Color(1.0, 0.86, 0.6),
}
var CORE_A: Color
var CORE_B: Color
var BODY_A: Color
var BODY_B: Color
var PLASMA_A: Color
var PLASMA_B: Color
var LOW_CORE_A: Color
var LOW_CORE_B: Color
var LOW_BODY_A: Color
var LOW_BODY_B: Color
var LOW_PLASMA_A: Color
var LOW_PLASMA_B: Color
var RING_A: Color
var RING_B: Color
var HOOP_A: Color
var HOOP_B: Color
var HOOP_C: Color
var FAN_A: Color
var FAN_B: Color
var HALO: Color
var HALO_LOW: Color
var FLASH_IGNITE: Color
var FLASH_BURN: Color
var FLASH_BLAST: Color

const FLAME_LEN := 3.3
const FLAME_RADIUS := 0.36
# Per shell: radius and length share, tongue count, twist, where tongues split, soft edge, colour split, alpha, speed.
const LAYERS := [
	{"r": 1.0, "l": 1.0, "lobes": 5.0, "twist": 0.7, "base": 0.36, "soft": 0.05, "split": 0.62, "alpha": 0.94, "speed": 1.0, "licks": 1.0},
	{"r": 0.70, "l": 0.80, "lobes": 4.0, "twist": -0.5, "base": 0.36, "soft": 0.0, "split": 0.55, "alpha": 1.0, "speed": 1.15, "licks": 1.0},
	{"r": 0.42, "l": 0.54, "lobes": 3.0, "twist": 0.4, "base": 0.44, "soft": 0.0, "split": 0.5, "alpha": 1.0, "speed": 1.3, "licks": 0.0},
]

static var _tube: ArrayMesh
static var _quad: QuadMesh
static var _sphere: SphereMesh
static var _torus: TorusMesh
static var _plane: PlaneMesh

var p
var kit
var skin = null               # its look (worn.gd), null = the normal flames
var _em: Array = []
var _wind := Vector3.ZERO     # the wind this player is in (gusts.gd); looked up here too, so copies of
var _wind_t := 0.0            # other players show it without being told
var _wisp_t := 0.0
var _wind_hold := 0.0         # fanned flames burn on this long after the gust (fire.gd air_linger)
var _wet_left := 0.0          # s the flames stay low after water (waters.gd, fire.gd water_linger)
var _wet := 0.0               # 0..1: how far it has put them down
var _steam_t := 0.0
var _gust := 0.0              # 0..1: how far the flames have taken to it
var _t := 0.0
var _kick := 0.0
var _was_jet := false
var _was_burn := false
var _hoop_t := 0.0
var _blast_n := 0

var _trail_mi: MeshInstance3D
var _trail_mesh: ImmediateMesh
var _pts: Array = []       # {pos, age, life, w, brk}
var _trail_on := false

var _lines_mi: MeshInstance3D
var _lines_mat: ShaderMaterial
var _lines_amt := 0.0
var _ripple_mi: MeshInstance3D
var _ripple_mat: ShaderMaterial
var _ripple_amt := 0.0


func setup(player, k) -> void:
	p = player
	kit = k
	skin = Worn.of(p)
	Worn.recolour(self, COLORS, skin)
	top_level = true
	add_to_group("burning")
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_ensure_meshes()
	for i in 4:
		_em.append(_make_emitter(i))

	_trail_mesh = ImmediateMesh.new()
	_trail_mi = _mesh_node(_trail_mesh, _mat(_sh(TrailShader), {}), 0)
	_trail_mi.extra_cull_margin = 1000.0

	_lines_mat = _mat(_sh(LinesShader), {"amount": 0.0})
	_lines_mi = _mesh_node(_tube, _lines_mat, 4)
	_lines_mi.visible = false

	_ripple_mat = _mat(_sh(RippleShader), {"amount": 0.0})
	_ripple_mi = _mesh_node(_plane, _ripple_mat, 0)
	_ripple_mi.visible = false
	Worn.made("fire:kit", self, skin)


# ---------------------------------------------------------------- building blocks

static func _ensure_meshes() -> void:
	if _tube != null:
		return
	# Unit tube along +Z. The flame shader rebuilds positions from UV (x = round, y = along).
	var segs := 24
	var rings := 18
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	for j in rings + 1:
		var v := float(j) / rings
		for i in segs + 1:
			var u := float(i) / segs
			verts.append(Vector3(cos(u * TAU), sin(u * TAU), v))
			uvs.append(Vector2(u, v))
	for j in rings:
		for i in segs:
			var a := j * (segs + 1) + i
			var b := a + 1
			var c := a + segs + 1
			var d := c + 1
			idx.append_array([a, c, b, b, c, d])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_INDEX] = idx
	_tube = ArrayMesh.new()
	_tube.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)

	_quad = QuadMesh.new()
	_quad.size = Vector2(1, 1)
	_sphere = SphereMesh.new()
	_sphere.radius = 1.0
	_sphere.height = 2.0
	_sphere.radial_segments = 96
	_sphere.rings = 48
	_torus = TorusMesh.new()
	_torus.inner_radius = 0.92
	_torus.outer_radius = 1.0
	_torus.rings = 48
	_torus.ring_segments = 8
	_plane = PlaneMesh.new()
	_plane.size = Vector2(1, 1)


static func _mat(shader: Shader, params: Dictionary, priority := 0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = shader
	m.render_priority = priority
	for k in params:
		m.set_shader_parameter(k, params[k])
	return m


func _sh(shader: Shader) -> Shader:
	return Worn.shader(shader, skin)


func _mesh_node(mesh: Mesh, mat: Material, priority := 0, parent: Node = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	if mat is ShaderMaterial:
		mat.render_priority = priority
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = 12.0
	(parent if parent else self).add_child(mi)
	return mi


func _make_emitter(i: int) -> Dictionary:
	var root := Node3D.new()
	add_child(root)
	root.visible = false
	var mats := []
	for li in LAYERS.size():
		var L: Dictionary = LAYERS[li]
		var m := _mat(_sh(FlameShader), {
			"seed": float(i) * 1.37 + float(li) * 0.61 + 0.3,
			"lobes": L.lobes, "twist": L.twist if i % 2 == 0 else -L.twist, "base_len": L.base, "soft": L.soft,
			"split": L.split, "alpha": L.alpha, "speed": L.speed, "licks": L.licks,
		})
		_mesh_node(_tube, m, li + 1, root)
		mats.append(m)
	var hm := _mat(_sh(HaloShader), {"col": HALO, "intensity": 0.0})
	var halo := _mesh_node(_quad, hm, 0)
	halo.visible = false
	return {"root": root, "mats": mats, "halo": halo, "halo_mat": hm, "pw": 0.0,
			"dir": Vector3.DOWN, "tail": Vector3.DOWN, "size": 1.0 if i < 2 else 0.78}


static func _basis_z(dir: Vector3) -> Basis:
	# A basis whose +Z points along `dir`.
	var up := Vector3.UP
	if absf(dir.y) > 0.98:
		up = Vector3.RIGHT
	return Basis.looking_at(-dir, up)


## Where the four flames come from: [left hand, right hand, left foot, right foot], world space.
func _points() -> Array:
	var xf: Transform3D = p.model.get_global_transform_interpolated()
	var ch = p.character
	var hands := []
	var feet := []
	if ch != null and is_instance_valid(ch):
		if ch.has_method("hand_positions"):
			var hs = ch.hand_positions()
			if hs is Array and hs.size() >= 2:
				hands = [hs[0], hs[1]]
		if hands.is_empty() and ch.has_method("hand_position"):
			var h: Vector3 = ch.hand_position()
			var loc: Vector3 = xf.affine_inverse() * h
			if absf(loc.x) < 0.12:
				loc.x = 0.42
			hands = [xf * Vector3(-absf(loc.x), loc.y, loc.z), xf * Vector3(absf(loc.x), loc.y, loc.z)]
		if ch.has_method("foot_positions"):
			var fs = ch.foot_positions()
			if fs is Array and fs.size() >= 2:
				feet = [fs[0], fs[1]]
	if p.get("view") != null and p.view.on:
		hands = p.view.hand_positions()      # first person: the hands in view
	if hands.is_empty():
		hands = [xf * Vector3(-0.52, 0.12, 0.05), xf * Vector3(0.52, 0.12, 0.05)]
	if feet.is_empty():
		feet = [xf * Vector3(-0.17, -0.84, 0.06), xf * Vector3(0.17, -0.84, 0.06)]
	return [hands[0], hands[1], feet[0], feet[1]]


func _gun_hand() -> bool:
	var ch = p.character
	return ch != null and is_instance_valid(ch) and ch.get("gun") != null and ch.gun.holding()


## Flame directions for [left hand, right hand, left foot, right foot] while thrusting along `axis`.
## The flames do not point straight back: the chase camera sits exactly behind the thrust, and a flame
## seen end-on is a ringed disc. Hands fan out sideways and feet out and down, so from behind they
## are long tongues in a V that frame the character instead of covering it.
func _splay(axis: Vector3, hand_out: float, hand_down: float, foot_out: float, foot_down: float) -> Array:
	var right := axis.cross(Vector3.UP)
	if right.length_squared() < 0.01:
		right = p.model.get_global_transform_interpolated().basis.x
	right = right.normalized()
	var down := axis.cross(right).normalized()
	if down.y > 0.0:
		down = -down
	return [
		(-axis - right * hand_out + down * hand_down).normalized(),
		(-axis + right * hand_out + down * hand_down).normalized(),
		(-axis - right * foot_out + down * foot_down).normalized(),
		(-axis + right * foot_out + down * foot_down).normalized(),
	]


# ---------------------------------------------------------------- per frame

func update(delta: float) -> void:
	if p == null or not is_instance_valid(p) or kit == null:
		return
	_t += delta
	var fuel := 1.0
	if not p.infinite_energy:
		fuel = clampf(p.energy / p.max_energy, 0.0, 1.0)
	var low := clampf(1.0 - fuel / 0.38, 0.0, 1.0)

	_wind_t -= delta
	if _wind_t <= 0.0:
		_wind_t = 0.05
		var now: Vector3 = load("res://scripts/gusts.gd").on(p)
		if now != Vector3.ZERO:
			_wind = now
			_wind_hold = kit.air_linger if kit.air_mode == "fan" else 0.0
		elif _wind_hold <= 0.0:
			_wind = Vector3.ZERO
		if kit.Waters.on(p) != "":
			if _wet_left <= 0.0:
				_steam_t = 0.0          # the first touch always hisses
				_hiss(true)
			_wet_left = kit.water_linger
	_wind_hold -= delta
	_wet_left -= delta
	_wet = lerpf(_wet, 1.0 if _wet_left > 0.0 else 0.0, 1.0 - exp(-14.0 * delta))
	_gust = lerpf(_gust, 1.0 if _wind != Vector3.ZERO else 0.0, 1.0 - exp(-14.0 * delta))
	var fan: float = _gust if kit.air_mode == "fan" else 0.0
	var dim: float = maxf(_gust - fan, _wet)
	low = maxf(low, dim * 0.75)     # blown down: small, dark red

	var jet_on: bool = kit.jet_time > 0.0
	var burn_on: bool = kit.burn_left > 0.0
	var hover_on: bool = kit.vis_mode == "hover"
	var pts := _points()
	var centre: Vector3 = p.visual_position()

	if jet_on and not _was_jet:
		_kick = 1.0
		_ignite(pts[0] if _gun_hand() else (pts[0] + pts[1]) * 0.5, kit.jet_dir)
	if burn_on and not _was_burn:
		_burn_start(centre, kit.burn_dir)
		_hoop_t = 0.05
	_was_jet = jet_on
	_was_burn = burn_on
	_kick = maxf(0.0, _kick - delta / 0.3)

	# Target strength and direction for hands (0, 1) and feet (2, 3).
	var hp := 0.0
	var fp := 0.0
	var fd := Vector3.DOWN
	var dirs := [Vector3.DOWN, Vector3.DOWN, Vector3.DOWN, Vector3.DOWN]
	var foot_size := 1.0
	if burn_on:
		hp = 1.5
		fp = 1.3
		dirs = _splay(kit.burn_dir, 0.42, 0.06, 0.2, 0.34)
	else:
		if jet_on:
			var spool := clampf(kit.jet_time / kit.jet_spool, 0.0, 1.0)
			# Ignition overshoots, then the flame grows as the jet spools up.
			hp = lerpf(0.42, 1.0, spool * spool * (3.0 - 2.0 * spool)) + _kick * _kick * 0.6
			fp = 0.4 * spool
			dirs = _splay(kit.jet_dir, 0.58, 0.1, 0.22, 0.3)
		if hover_on:
			# Hover sputters: short, uneven coughs rather than a clean burn.
			var cough := 0.8 + 0.2 * sin(_t * 29.0) * sin(_t * 17.3) - 0.22 * maxf(0.0, sin(_t * 7.1) * sin(_t * 11.7) - 0.55) * 2.2
			fp = 1.0 * cough
			foot_size = 1.3
			fd = (Vector3.DOWN - p.hv() * 0.012).normalized()
			# Feet thrust down and a little apart, so two separate tongues show under the body.
			var rt: Vector3 = p.model.get_global_transform_interpolated().basis.x.normalized()
			dirs[2] = (fd - rt * 0.16).normalized()
			dirs[3] = (fd + rt * 0.16).normalized()
			if not jet_on:
				hp = 0.42 * cough
				dirs[0] = (fd - rt * 0.3).normalized()
				dirs[1] = (fd + rt * 0.3).normalized()
	# A starving flame cuts in and out.
	var starve := 1.0
	if low > 0.0:
		var s := sin(_t * 23.0) * sin(_t * 37.1)
		starve = 1.0 - low * (0.3 + 0.45 * (1.0 if s > 0.35 else 0.0))

	var any := 0.0
	var first: bool = p.get("view") != null and p.view.on      # first person: small flames, they burn right at the lens
	for i in 4:
		var e: Dictionary = _em[i]
		var target := (hp if i < 2 else fp) * starve
		if i == 1 and _gun_hand():
			target = 0.0             # the right hand holds a gun: the left one and the feet push
		var dir: Vector3 = dirs[i]
		var esize: float = e.size * (foot_size if i >= 2 else 1.0) * (1.0 + 0.12 * fan)
		if first:
			esize *= 0.6 if i < 2 else 0.7
		target *= 1.0 + 0.25 * fan - 0.35 * dim
		if dim > 0.01:
			# pressed over sideways, across the way it wants to burn
			var across := _wind.cross(dir)
			across = across.normalized() if across.length() > 0.1 else dir.cross(Vector3.UP).normalized()
			dir = (dir + (across * (1.0 if i % 2 == 0 else -1.0) + Vector3.UP * 0.25) * 1.5 * dim).normalized()
		var rate := 16.0 if target > e.pw else 9.0
		e.pw = lerpf(e.pw, target, 1.0 - exp(-rate * delta))
		any = maxf(any, e.pw)
		var root: Node3D = e.root
		var halo: MeshInstance3D = e.halo
		if e.pw < 0.03:
			root.visible = false
			halo.visible = false
			e.dir = dir
			e.tail = dir
			continue
		if not root.visible:
			e.dir = dir
			e.tail = dir
		# The nozzle direction follows quickly; the tail lags behind it, so the flame bends when you turn.
		e.dir = e.dir.slerp(dir, 1.0 - exp(-22.0 * delta)).normalized()
		e.tail = e.tail.slerp(e.dir, 1.0 - exp(-7.0 * delta)).normalized()
		var bs := _basis_z(e.dir)
		root.visible = true
		root.global_transform = Transform3D(bs, pts[i])
		var bend: Vector3 = (bs.inverse() * (e.tail - e.dir)) * 0.9
		bend.z = 0.0
		var pw: float = e.pw
		var rad: float = FLAME_RADIUS * esize * lerpf(1.0, 0.5, low) * (0.7 + 0.3 * minf(pw, 1.0)) * (1.0 + 0.2 * maxf(pw - 1.0, 0.0))
		var cols := [
			[PLASMA_A.lerp(LOW_PLASMA_A, low), PLASMA_B.lerp(LOW_PLASMA_B, low)],
			[BODY_A.lerp(LOW_BODY_A, low), BODY_B.lerp(LOW_BODY_B, low)],
			[CORE_A.lerp(LOW_CORE_A, low), CORE_B.lerp(LOW_CORE_B, low)],
		]
		for li in 3:
			var m: ShaderMaterial = e.mats[li]
			var L: Dictionary = LAYERS[li]
			m.set_shader_parameter("power", pw)
			m.set_shader_parameter("len", FLAME_LEN * esize * L.l * (1.0 + 0.28 * fan + 0.1 * fan * sin(_t * 31.0 + i * 2.0) - 0.45 * dim))
			m.set_shader_parameter("radius", rad * L.r)
			m.set_shader_parameter("bend", bend)
			m.set_shader_parameter("col_a", cols[li][0].lerp(FAN_A, 0.3 * fan))
			m.set_shader_parameter("col_b", cols[li][1].lerp(FAN_B, 0.3 * fan))
		halo.visible = true
		halo.global_transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * (1.5 + 1.3 * minf(pw, 1.6)) * esize * (1.0 + 0.3 * fan)), pts[i] + e.dir * 0.25)
		e.halo_mat.set_shader_parameter("intensity", (0.22 + 0.2 * minf(pw, 1.5) + (_kick * 0.5 if i < 2 else 0.0)) * (1.0 - low * 0.6))
		e.halo_mat.set_shader_parameter("col", HALO.lerp(HALO_LOW, low))

	# water on the flames: they steam for as long as they burn in it
	_steam_t -= delta
	if _wet_left > 0.0 and any > 0.2 and _steam_t <= 0.0:
		_hiss(false)

	# streaming: strokes of the wind itself drawn in along the flames
	_wisp_t -= delta
	if _gust > 0.5 and any > 0.3 and _wisp_t <= 0.0:
		_wisp_t = 0.07
		var back: Vector3 = (_em[0].dir + _em[1].dir).normalized()
		var around := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)).normalized() * 0.9
		var flow: Vector3 = back if fan > 0.0 and back != Vector3.ZERO else _wind
		if flow != Vector3.ZERO:
			AirFx.wisp(get_parent(), centre + around, flow, 2.6, 0.09, 0.9, 0.35)
	_update_trail(delta, any if (jet_on or burn_on) else 0.0, centre, burn_on)
	_update_hoops(delta, burn_on, centre)
	_update_lines(delta, burn_on, jet_on, centre)
	_update_ripple(delta, hover_on and not burn_on, centre)


## Steam off the flames. The puffs travel with the player and are gone before the chase camera
## reaches them; only at walking pace there is a big cloud round the feet.
func _hiss(first: bool) -> void:
	_steam_t = 0.07
	var v: Vector3 = p.velocity
	if first and v.length() < 8.0:
		load("res://scripts/looks/water/water_fx.gd").steam(get_parent(), p.visual_position() + Vector3.DOWN * 0.8, 0.9)
	var puffs = load("res://scripts/looks/ice/ice_fx.gd").get_inst()
	var pts := _points()
	for i in (8 if first else 2):
		var out := Vector3(randf_range(-1, 1), randf_range(-0.3, 1), randf_range(-1, 1))
		puffs.emit(puffs.PUFF, pts[randi() % 4] + out * 0.15, v * 0.93 + out * 1.2 + Vector3.UP * 1.6,
			randf_range(0.3, 0.5), 0.12, randf_range(0.4, 0.7), 0.0, 1.0, randf_range(-1.5, 1.5), Vector3.ZERO, 1.0)
	load("res://scripts/looks/reactions.gd")._sound(get_parent(), "steam_hiss", p.global_position, 0.4, -8.0)


## Water lands at `pos`: the fire trailing there goes out, flames in it gutter for a moment.
## (called on every machine by Fx.douse)
func douse(pos: Vector3, radius: float) -> void:
	var hit := false
	for pt in _pts:
		if pt.pos.distance_to(pos) < radius + 1.0:
			pt.age = maxf(pt.age, pt.life * 0.8)
			hit = true
	for e in _em:
		if e.pw > 0.1 and e.root.global_position.distance_to(pos) < radius + 1.0:
			e.pw *= 0.15
			hit = true
	if hit:
		load("res://scripts/looks/water/water_fx.gd").steam(get_parent(), pos, radius * 0.6)


# ---------------------------------------------------------------- flight ribbon

func _update_trail(delta: float, any: float, centre: Vector3, burn_on: bool) -> void:
	for pt in _pts:
		pt.age += delta
	while not _pts.is_empty() and _pts[0].age > _pts[0].life:
		_pts.pop_front()
	var on := any > 0.2
	# A respawn, restart or a remote copy snapping to a new place must not draw a ribbon across the map.
	if not _pts.is_empty() and _pts[-1].pos.distance_to(centre) > 5.0 + p.velocity.length() * 0.2:
		_trail_on = false
	var life := 1.7 if burn_on else 1.15
	var width := (0.62 if burn_on else 0.34) * (1.0 + 0.9 * (_gust if kit.air_mode == "fan" else -0.6 * _gust)) * (1.0 - 0.5 * _wet)
	if on:
		if not _trail_on or _pts.size() < 2:
			_pts.append({"pos": centre, "age": 0.0, "life": life, "w": width, "brk": true})
			_pts.append({"pos": centre, "age": 0.0, "life": life, "w": width, "brk": false})
		var head: Dictionary = _pts[-1]
		head.pos = centre
		head.age = 0.0
		head.life = life
		head.w = width
		var prev: Dictionary = _pts[-2]
		if prev.pos.distance_to(centre) > 0.45:
			_pts.append({"pos": centre, "age": 0.0, "life": life, "w": width, "brk": false})
		if _pts.size() > 160:
			_pts.pop_front()
	_trail_on = on

	_trail_mesh.clear_surfaces()
	var n := _pts.size()
	if n < 2:
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var cpos := cam.global_position
	var left := PackedVector3Array()
	var right := PackedVector3Array()
	var dist := PackedFloat32Array()
	left.resize(n)
	right.resize(n)
	dist.resize(n)
	var acc := 0.0
	for i in n:
		var a: Vector3 = _pts[maxi(i - 1, 0)].pos
		var b: Vector3 = _pts[mini(i + 1, n - 1)].pos
		if _pts[i].brk:
			a = _pts[i].pos
		if i + 1 < n and _pts[i + 1].brk:
			b = _pts[i].pos
		var tan := b - a
		var pos: Vector3 = _pts[i].pos
		var side := tan.cross(cpos - pos)
		if side.length_squared() < 0.000001:
			side = Vector3.UP
		# Far away the ribbon is drawn wider, so a flight path still reads across the map.
		side = side.normalized() * _pts[i].w * 0.5 * clampf(cpos.distance_to(pos) / 16.0, 1.0, 7.0)
		left[i] = pos - side
		right[i] = pos + side
		if i > 0 and not _pts[i].brk:
			acc += pos.distance_to(_pts[i - 1].pos)
		dist[i] = acc
	var quads := 0
	for i in range(1, n):
		if not _pts[i].brk:
			quads += 1
	if quads == 0:
		return
	_trail_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(1, n):
		if _pts[i].brk:
			continue
		var a0: float = clampf(_pts[i - 1].age / _pts[i - 1].life, 0.0, 1.0)
		var a1: float = clampf(_pts[i].age / _pts[i].life, 0.0, 1.0)
		var d0 := Vector2(dist[i - 1], 0.0)
		var d1 := Vector2(dist[i], 0.0)
		_tv(left[i - 1], Vector2(a0, 0.0), d0)
		_tv(right[i - 1], Vector2(a0, 1.0), d0)
		_tv(left[i], Vector2(a1, 0.0), d1)
		_tv(right[i - 1], Vector2(a0, 1.0), d0)
		_tv(right[i], Vector2(a1, 1.0), d1)
		_tv(left[i], Vector2(a1, 0.0), d1)
	_trail_mesh.surface_end()


func _tv(pos: Vector3, uv: Vector2, uv2: Vector2) -> void:
	_trail_mesh.surface_set_uv(uv)
	_trail_mesh.surface_set_uv2(uv2)
	_trail_mesh.surface_add_vertex(pos)


# ---------------------------------------------------------------- afterburner extras

func _update_hoops(delta: float, burn_on: bool, centre: Vector3) -> void:
	if not burn_on:
		return
	_hoop_t -= delta
	if _hoop_t <= 0.0:
		_hoop_t = 0.13
		var axis: Vector3 = kit.burn_dir
		_ring(centre - axis * 1.2, axis, 0.75, 2.5, 0.5, RING_A, RING_B, 0.22, 0.03)


func _update_lines(delta: float, burn_on: bool, jet_on: bool, centre: Vector3) -> void:
	var vel: Vector3 = p.velocity
	var sp := vel.length()
	var target := 0.0
	if burn_on:
		target = 1.0
	elif jet_on:
		target = clampf((sp - 36.0) / 12.0, 0.0, 1.0) * 0.3
	_lines_amt = lerpf(_lines_amt, target, 1.0 - exp(-8.0 * delta))
	if _lines_amt < 0.03 or sp < 4.0:
		_lines_mi.visible = false
		return
	_lines_mi.visible = true
	var d := vel / sp
	var bs := _basis_z(-d)
	var length := 20.0
	_lines_mi.global_transform = Transform3D(Basis(bs.x * 3.0, bs.y * 3.0, bs.z * length), centre + d * length * 0.5)
	_lines_mat.set_shader_parameter("amount", _lines_amt)


func _update_ripple(delta: float, hover_on: bool, centre: Vector3) -> void:
	var target := 0.0
	var hit := {}
	if hover_on or _ripple_amt > 0.03:
		hit = p.ray(centre, centre + Vector3.DOWN * 14.0)
		if hover_on and not hit.is_empty():
			var h: float = centre.y - hit.position.y
			target = clampf(1.0 - (h - 2.0) / 12.0, 0.0, 1.0)
	_ripple_amt = lerpf(_ripple_amt, target, 1.0 - exp(-7.0 * delta))
	if _ripple_amt < 0.03 or hit.is_empty():
		_ripple_mi.visible = false
		return
	_ripple_mi.visible = true
	var n: Vector3 = hit.normal
	var size := 7.0
	_ripple_mi.global_transform = Transform3D(Fx.basis_from_up(n).scaled(Vector3(size, 1.0, size)), hit.position + n * 0.06)
	_ripple_mat.set_shader_parameter("amount", _ripple_amt)


# ---------------------------------------------------------------- one-shots

## Expanding hoop. `axis` is the direction it faces; radius grows r0 -> r1 over `dur`.
func _ring(pos: Vector3, axis: Vector3, r0: float, r1: float, dur: float, col: Color, col2: Color,
		gaps := 0.0, thin_end := 0.03, priority := 4) -> void:
	var m := _mat(_sh(RingShader), {"col": col, "col2": col2, "gaps": gaps, "seed": randf() * 10.0, "alpha": 1.0})
	var mi := _mesh_node(_torus, m, priority)
	var bs := Fx.basis_from_up(axis.normalized())
	mi.global_transform = Transform3D(bs.scaled(Vector3.ONE * r0), pos)
	var tw := mi.create_tween()
	tw.set_parallel(true)
	tw.tween_property(mi, "scale", Vector3.ONE * r1, dur).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_method(func(v: float) -> void: m.set_shader_parameter("thin", v), 0.0, thin_end, dur)
	tw.tween_method(func(v: float) -> void: m.set_shader_parameter("alpha", v), 1.0, 0.0, dur * 0.45).set_delay(dur * 0.55)
	tw.tween_method(func(v: float) -> void: m.set_shader_parameter("gaps", v), gaps, gaps + 0.45, dur)
	tw.chain().tween_callback(mi.queue_free)


## Screen-facing flash with a drawn star. Brief on purpose.
func _flash(pos: Vector3, size: float, dur: float, col: Color, star := 1.0) -> void:
	var m := _mat(_sh(HaloShader), {"col": col, "intensity": 1.0, "star": star})
	var mi := _mesh_node(_quad, m, 6)
	mi.global_transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * size * 0.6), pos)
	var tw := mi.create_tween()
	tw.set_parallel(true)
	tw.tween_property(mi, "scale", Vector3.ONE * size, dur).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	tw.tween_method(func(v: float) -> void: m.set_shader_parameter("intensity", v), 1.0, 0.0, dur).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(mi.queue_free)


## A small two-shell flame tongue flung along `dir`, tail trailing, dying as it goes.
func _dart(pos: Vector3, dir: Vector3, dist: float, dur: float, size: float) -> void:
	var root := Node3D.new()
	add_child(root)
	root.global_transform = Transform3D(_basis_z(-dir), pos)
	var tw := root.create_tween()
	tw.set_parallel(true)
	var shells := [[1.0, PLASMA_A, PLASMA_B, 0.05], [0.62, BODY_A, CORE_B, 0.0]]
	for i in 2:
		var sh: Array = shells[i]
		var m := _mat(_sh(FlameShader), {"seed": randf() * 9.0, "lobes": 3.0, "twist": 0.5, "base_len": 0.5, "soft": sh[3],
				"split": 0.55, "alpha": 1.0, "speed": 1.4, "licks": 0.0, "len": 1.9 * size * (1.0 if i == 0 else 0.8),
				"radius": 0.24 * size * sh[0], "col_a": sh[1], "col_b": sh[2], "power": 1.0, "wobble": 0.2})
		_mesh_node(_tube, m, 3 + i, root)
		tw.tween_method(func(v: float) -> void: m.set_shader_parameter("power", v), 1.15, 0.0, dur).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(root, "global_position", pos + dir * dist + Vector3.UP * 0.8, dur).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.chain().tween_callback(root.queue_free)


func _ignite(pos: Vector3, dir: Vector3) -> void:
	if Worn.effect("fire:ignite", self, p, [pos, dir], skin):
		return
	_flash(pos, 2.6, 0.16, FLASH_IGNITE, 1.0)
	_ring(pos - dir * 0.3, dir, 0.3, 1.5, 0.26, HOOP_B, HOOP_C, 0.0, 0.03)


func _burn_start(pos: Vector3, dir: Vector3) -> void:
	if Worn.effect("fire:burn", self, p, [pos, dir], skin):
		return
	_flash(pos - dir * 0.6, 5.0, 0.2, FLASH_BURN, 1.0)
	_ring(pos - dir * 0.8, dir, 0.6, 4.2, 0.42, RING_A, RING_B, 0.0, 0.035)
	_ring(pos - dir * 1.6, dir, 0.4, 2.6, 0.5, HOOP_A, HOOP_B, 0.15, 0.03)


## The Blast ability. `normal` is the surface it went off against, or ZERO in open air.
func blast(point: Vector3, normal := Vector3.ZERO) -> void:
	_ensure_meshes()
	if Worn.effect("fire:blast", self, p, [point, normal], skin):
		return
	_blast_n += 1
	var seed := float(_blast_n) * 0.731 + randf()
	var root := Node3D.new()
	add_child(root)
	var up := normal if normal.length() > 0.5 else Vector3.UP
	root.global_transform = Transform3D(Fx.basis_from_up(up).rotated(up, randf() * TAU), point + up * 0.25)

	# Anticipation: one tight white-hot star, gone in a few frames.
	_flash(point + up * 0.3, 7.0, 0.14, FLASH_BLAST, 1.0)

	# Climax: three nested shells burst out fast and never quite stop; then each is eaten away,
	# hottest first, so the magenta plasma is what lingers and curls.
	var shells := [
		# size, col_a, col_b, spike, erode start, erode end time, alpha
		[2.45, PLASMA_A, PLASMA_B, 0.46, 0.2, 0.74, 1.0, 0.3],
		[2.05, BODY_A, BODY_B, 0.5, 0.16, 0.57, 1.0, 0.4],
		[1.4, CORE_A, CORE_B, 0.4, 0.08, 0.4, 1.0, 0.4],
	]
	var tw := root.create_tween()
	tw.set_parallel(true)
	for i in shells.size():
		var s: Array = shells[i]
		var m := _mat(_sh(FireballShader), {"col_a": s[1], "col_b": s[2], "seed": seed + i * 1.9, "spike": 0.1,
				"erode": 0.0, "alpha": s[6], "rise": 0.0, "swirl": 0.0, "rim": s[7]})
		var mi := _mesh_node(_sphere, m, 2 + i, root)
		if p.get("view") != null and p.view.on:
			s[0] *= clampf(p.cam.global_position.distance_to(point) / 9.0, 0.4, 1.0)      # first person: a near blast does not fill the view
		mi.scale = Vector3.ONE * s[0] * 0.25
		var end: float = s[5]
		tw.tween_property(mi, "scale", Vector3.ONE * s[0], 0.3).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
		tw.tween_property(mi, "scale", Vector3.ONE * s[0] * 1.14, end - 0.3).set_delay(0.3)
		tw.tween_method(func(v: float) -> void: m.set_shader_parameter("spike", v), 0.1, s[3], 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_method(func(v: float) -> void: m.set_shader_parameter("erode", v), 0.0, 1.02, end - s[4]).set_delay(s[4]).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
		tw.tween_method(func(v: float) -> void: m.set_shader_parameter("rise", v), 0.0, 0.55, end)
		# The curl speeds up as it dies instead of slowing down.
		tw.tween_method(func(v: float) -> void: m.set_shader_parameter("swirl", v), 0.0, 2.6, end).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(root.queue_free)

	# Resolution: a handful of flame darts thrown clear of the ball. They are still flying, shrinking,
	# after the shells have been eaten, so the blast ends on drawn shapes instead of scraps.
	for i in 7:
		var ang := (float(i) + randf() * 0.7) / 7.0 * TAU
		var elev := randf_range(0.25, 1.1) if normal.length() > 0.5 else randf_range(-1.2, 1.2)
		var d: Vector3 = (root.global_transform.basis * Vector3(cos(ang) * cos(elev), sin(elev), sin(ang) * cos(elev))).normalized()
		_dart(point + up * 0.3 + d * 1.2, d, randf_range(4.2, 6.4), randf_range(0.62, 0.92), 0.75 + randf() * 0.5)

	# Shock ring out to the 6 m edge of the blast, lying on the surface it hit.
	_ring(point + up * 0.2, up, 1.0, 6.0, 0.42, RING_A, RING_B, 0.0, 0.04, 1)
	_ring(point + up * 0.2, up, 0.6, 4.2, 0.5, HOOP_A, HOOP_B, 0.2, 0.03, 1)

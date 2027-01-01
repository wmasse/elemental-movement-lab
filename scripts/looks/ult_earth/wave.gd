extends Node3D
## STONE TIDE look: the rolling wave of hex columns under the earth hero (see wave.gdshader),
## plus its few one-shot moments (rise, bow chips, the launch surge, the collapse).
## One mesh, one material, no lights. The ult (scripts/ultimates/earth.gd) drives it:
##   setup(player)                         build it (hidden, sunk)
##   update(delta, ground, fwd, normal, clearance, riding, turn)   every rendered frame
##   surge()                               the launch off the crest
##   collapse()                            stop following and sink away; done() when gone

const Mesher = preload("res://scripts/looks/earth/earth_mesh.gd")
const EarthFx = preload("res://scripts/looks/earth/earth_fx.gd")
const Worn = preload("res://scripts/skins/worn.gd")      # the skin these effects wear
const SHADER := "res://scripts/looks/ult_earth/wave.gdshader"

# ---- shape (metres) ----
var hex_radius := 0.55        # column size
var half_width := 4.5         # the wave reaches this far to either side of the hero
var rows := 19                # rows of columns along the travel (field length = rows * 0.953 m at this size)
var rear := -11.5              # the field starts this far behind the hero
var front_len := 5.6          # bow meets the ground this far ahead
var back_len := 10.5           # tail has sunk away this far behind
var rise_rate := 5.5          # 1/s: how fast the wave comes up under her
var sink_rate := 3.2          # 1/s: how fast it sinks when it is let go
var chip_every := 0.07        # s between bow chip bursts while moving fast
var max_crest := 3.4          # m: the columns never stand taller than this, whatever the clearance

var amount := 0.0
var _p
var _mi: MeshInstance3D
var _mat: ShaderMaterial
var _scroll := 0.0
var _period := 13.0
var _last := Vector3.ZERO
var _have_last := false
var _letting_go := false
var _auto := false
var _surge := 0.0
var _chip_t := 0.0
var _crest := 2.0
var _normal := Vector3.UP
var _turn := 0.0

static var _mesh: ArrayMesh
static var _mesh_key := ""


func setup(player) -> void:
	_p = player
	name = "StoneTide"
	top_level = true
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	Mesher.material()             # makes sure the style's global uniforms exist before our shader compiles
	var dz := hex_radius * sqrt(3.0)
	_period = rows * dz
	_mat = ShaderMaterial.new()
	_mat.shader = Worn.shader(SHADER)
	_mat.set_shader_parameter("wave_len", _period)
	_mat.set_shader_parameter("f_min", rear)
	_mat.set_shader_parameter("front_len", front_len)
	_mat.set_shader_parameter("back_len", back_len)
	_mat.set_shader_parameter("half_width", half_width)
	_mat.set_shader_parameter("amount", 0.0)
	_mi = MeshInstance3D.new()
	_mi.mesh = _field_mesh()
	_mi.material_override = _mat
	_mi.extra_cull_margin = 12.0
	add_child(_mi)
	visible = false
	Worn.made("earth:ult", self)


func _field_mesh() -> ArrayMesh:
	var key := "%s%.3f_%.2f_%d_%.2f" % [Worn.tag(), hex_radius, half_width, rows, rear]
	if _mesh != null and _mesh_key == key:
		return _mesh
	var rng := RandomNumberGenerator.new()
	rng.seed = 4711
	var b = Mesher.Builder.new()
	var dx := hex_radius * 1.5
	var dz := hex_radius * sqrt(3.0)
	var n_side := int(floor(half_width / dx))
	for i in range(-n_side, n_side + 1):
		var x := i * dx
		var odd := posmod(i, 2) == 1
		for j in rows:
			var f := rear + (j + (0.5 if odd else 0.0)) * dz
			var tint: Color = Mesher._pick(rng)
			var cap: Color = tint.lerp(Worn.color("CREAM", Mesher.CREAM), 0.16)
			if rng.randf() < 0.1:
				cap = cap.lerp(Worn.color("SAGE", Mesher.SAGE), 0.3)
			var side_c: Color = Mesher._lin(tint, 1.0)
			var bevel_c: Color = Mesher._lin(tint.lerp(cap, 0.55) * 1.04, 1.0)
			var cap_c: Color = Mesher._lin(cap, 1.0)
			var twist := rng.randf_range(-0.09, 0.09)
			var rad := hex_radius * rng.randf_range(0.93, 1.0)
			var inset := rng.randf_range(0.74, 0.86)
			var ring_cap := []
			var ring_sh := []
			var ring_bot := []
			for k in 6:
				var a := k * TAU / 6.0 + twist
				var o := Vector2(cos(a), sin(a)) * rad
				ring_cap.append(Vector3(x + o.x * inset, 1.0, -f + o.y * inset))
				ring_sh.append(Vector3(x + o.x, 0.86, -f + o.y))
				ring_bot.append(Vector3(x + o.x, 0.0, -f + o.y))
			var rnd := rng.randf()
			var hj := rng.randf_range(-0.14, 0.14)
			b.prism(ring_sh, ring_bot, side_c, side_c, Vector3.UP, hj, rnd, 0.0, false)
			b.prism(ring_cap, ring_sh, bevel_c, cap_c, Vector3.UP, hj, rnd)
	_mesh = b.commit()
	_mesh.custom_aabb = AABB(Vector3(-half_width - 3.0, -4.0, -front_len - 6.0),
			Vector3(half_width * 2.0 + 6.0, 12.0, front_len - rear + 12.0))
	_mesh_key = key
	return _mesh


## `ground`: the point on the ground under the hero. `clearance`: how far the feet are above it.
## `riding`: false while the hero is in the air off the wave (it sinks until she lands).
func update(delta: float, ground: Vector3, fwd: Vector3, normal: Vector3, clearance: float,
		riding: bool, turn := 0.0) -> void:
	if _mi == null:
		return
	if _letting_go:
		if not _auto:
			_sink(delta)
		return
	amount = move_toward(amount, 1.0 if riding else 0.0, (rise_rate if riding else sink_rate * 2.0) * delta)
	visible = amount > 0.0
	if _have_last:
		var moved := ground - _last
		moved.y = 0.0
		var step := moved.dot(fwd)
		if absf(step) < 6.0:
			_scroll = fposmod(_scroll + step, _period)
	_last = ground
	_have_last = true
	if riding:
		_crest = lerpf(_crest, clampf(clearance, 0.6, max_crest), minf(1.0, 14.0 * delta))
	_normal = _normal.lerp(normal, minf(1.0, 8.0 * delta)).normalized()
	_turn = lerpf(_turn, turn, minf(1.0, 6.0 * delta))
	# -Z along the travel, +Y along the (smoothed) ground normal.
	var z := -fwd
	var x := _normal.cross(z)
	if x.length() < 0.01:
		return
	x = x.normalized()
	z = x.cross(_normal).normalized()
	global_transform = Transform3D(Basis(x, _normal, z), ground)
	_mat.set_shader_parameter("scroll", _scroll)
	_mat.set_shader_parameter("amount", amount)
	_mat.set_shader_parameter("crest", _crest)
	_mat.set_shader_parameter("turn", _turn)

	# Bow chips: hex chips flicked up and forward off the front of the wave. No dust.
	_chip_t -= delta
	var speed: float = _p.velocity.length() if _p != null else 0.0
	if riding and amount > 0.6 and speed > 12.0 and _chip_t <= 0.0:
		_chip_t = chip_every
		_chips(ground, -z, x, speed, 5)


func _chips(ground: Vector3, fwd: Vector3, right: Vector3, speed: float, count: int) -> void:
	var root: Node = _p.get_parent() if _p != null else null
	if root == null:
		return
	var parts := []
	for i in count:
		var side := randf_range(-1.0, 1.0)
		var o := fwd * randf_range(2.6, 4.2) + right * side * half_width * 0.8 + _normal * randf_range(0.8, _crest * 1.1)
		# debris thrown off the curl, ahead of the wave and faster than it: it arcs out in front and is overtaken
		var life := randf_range(0.45, 0.7)
		var travel := fwd * speed * life * randf_range(1.15, 1.45) + right * side * randf_range(1.0, 3.5) \
				+ Vector3.UP * randf_range(1.5, 5.5)
		parts.append(EarthFx.chip(o, travel, randf_range(0.26, 0.6), life, randf_range(5.0, 9.0)))
	EarthFx.bits(root, ground, parts)


## Rising out of the ground / landing back on it: a crack ring and a crown of chips.
func burst(ground: Vector3, normal: Vector3, radius := 4.5) -> void:
	var root: Node = _p.get_parent() if _p != null else null
	if root == null:
		return
	EarthFx.ground_mark(root, ground, normal, radius, 0.7, 1.0)
	var t: Array = EarthFx._tangents(normal)
	var parts := []
	for i in 14:
		var a := randf() * TAU
		var out: Vector3 = t[0] * cos(a) + t[1] * sin(a)
		parts.append(EarthFx.chip(out * randf_range(1.0, radius * 0.7), normal * randf_range(3.0, 6.5) + out * randf_range(1.5, 4.0),
			randf_range(0.2, 0.4), randf_range(0.5, 0.8), randf_range(4.5, 8.0), randf_range(0.0, 0.08)))
	EarthFx.bits(root, ground, parts)


## The launch: the crest kicks up once as it throws her.
func surge() -> void:
	_surge = 1.0
	if _have_last:
		burst(_last, _normal, 5.0)


## Stop following and sink away. With `auto_free` the node finishes on its own and frees
## itself (used for the copy shown on other players' machines); otherwise keep calling update().
func collapse(auto_free := false) -> void:
	_letting_go = true
	_auto = auto_free


func is_collapsing() -> bool:
	return _letting_go


func _sink(delta: float) -> void:
	amount = maxf(0.0, amount - sink_rate * delta)
	_surge = maxf(0.0, _surge - 2.5 * delta)
	if _mat != null:
		_mat.set_shader_parameter("amount", amount * (1.0 + _surge * 0.5))
	if amount <= 0.0:
		visible = false


func _process(delta: float) -> void:
	if _letting_go and _auto:
		_sink(delta)
		if amount <= 0.0:
			queue_free()


func done() -> bool:
	return _letting_go and amount <= 0.0

extends Node3D
## Look of the ICE ultimate "Whiteout" (scripts/ultimates/ice.gd). Three things, three draw calls:
##   - the squall: snow flakes and gust streaks around the skater (one MultiMesh, placed
##     entirely by squall.gdshader)
##   - the lane sheen: a glowing ribbon over the newest stretch of path (one small mesh,
##     rebuilt when a path piece is laid)
##   - bursts (activation, end, bank hits) through the ice kit's own particle pool
## No lights, nothing per piece.

const IceFx = preload("res://scripts/looks/ice/ice_fx.gd")
const Worn = preload("res://scripts/skins/worn.gd")      # the skin these effects wear

const FLAKES := 240
const BOX := Vector3(11.0, 6.0, 11.0)
const LANE_LIFE := 2.4            # s the sheen stays on a stretch of path
const LANE_MAX := 96              # most points kept

var gust := 7.0                   # m/s the squall blows on its own (so it streams even standing still)
var fade_in := 0.3                # s
var fade_out := 0.6               # s

var p
var _k := 0.0
var _target := 0.0
var _open := 0.0
var _t := 0.0
var _offset := Vector3.ZERO
var _squall: ShaderMaterial
var _lane_mat: ShaderMaterial
var _lane: ImmediateMesh
var _pts: Array = []              # [pos, right, up, half width, born, arc, starts a new strip]
var _dirty := false
var _hit_cd := 0.0


func setup(player) -> void:
	p = player
	top_level = true
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF

	var quad := QuadMesh.new()
	quad.size = Vector2(1, 1)
	_squall = ShaderMaterial.new()
	_squall.shader = Worn.shader("res://scripts/looks/ult_ice/squall.gdshader", Worn.of(p))
	_squall.render_priority = 3
	_squall.set_shader_parameter("box", BOX)
	quad.material = _squall
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = quad
	mm.instance_count = FLAKES
	var rng := RandomNumberGenerator.new()
	rng.seed = 20
	for i in FLAKES:
		mm.set_instance_transform(i, Transform3D.IDENTITY)
		mm.set_instance_custom_data(i, Color(rng.randf(), rng.randf(), rng.randf(), (float(i) + rng.randf()) / float(FLAKES)))
	mm.custom_aabb = AABB(Vector3(-1e5, -1e5, -1e5), Vector3(2e5, 2e5, 2e5))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	_quiet(mmi)
	add_child(mmi)

	_lane = ImmediateMesh.new()
	_lane_mat = ShaderMaterial.new()
	_lane_mat.shader = Worn.shader("res://scripts/looks/ult_ice/lane.gdshader", Worn.of(p))
	_lane_mat.render_priority = 1
	_lane_mat.set_shader_parameter("life", LANE_LIFE)
	var lmi := MeshInstance3D.new()
	lmi.mesh = _lane
	lmi.material_override = _lane_mat
	lmi.custom_aabb = AABB(Vector3(-1e5, -1e5, -1e5), Vector3(2e5, 2e5, 2e5))
	_quiet(lmi)
	add_child(lmi)
	Worn.made("ice:ult", self, Worn.of(p))


func _ready() -> void:
	global_transform = Transform3D.IDENTITY


func _quiet(g: GeometryInstance3D) -> void:
	g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	g.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	g.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF


func _kit():
	return IceFx.get_inst()._for_skin(Worn.of(p))


## The ult begins: a frost shock on the ground, a ring of cold air, snow thrown outward.
func burst() -> void:
	_target = 1.0
	_open = 0.0
	var fx = _kit()
	var feet: Vector3 = p.feet()
	var hv: Vector3 = p.hv()
	if Worn.effect("ice:ult_start", fx, p, [self], fx.skin):
		return
	fx.emit(IceFx.RING, feet + Vector3.UP * 0.08, hv * 0.5, 0.5, 1.5, 10.0)
	fx.emit(IceFx.RING, feet + Vector3.UP * 0.1, hv * 0.5, 0.34, 0.8, 5.5)
	fx.emit(IceFx.RING, feet + Vector3.UP * 1.0, hv * 0.8 + Vector3.UP * 2.0, 0.45, 1.0, 5.0, 0.0, 0.0, 0.0, Vector3.UP, 1.0)
	for i in 22:
		var ang := TAU * float(i) / 22.0 + randf() * 0.2
		var d := Vector3(cos(ang), 0, sin(ang))
		fx.emit(IceFx.PUFF, feet + d * 0.6 + Vector3.UP * 0.2, hv * 0.6 + d * randf_range(5.0, 11.0) + Vector3.UP * randf_range(1.0, 4.0),
			randf_range(0.45, 0.8), 0.3, randf_range(0.8, 1.4), 3.0, 2.2, randf_range(-3.0, 3.0))
	for i in 14:
		var ang := randf() * TAU
		var d := Vector3(cos(ang), 0, sin(ang))
		fx.emit(IceFx.SHARD, feet + Vector3.UP * 0.3, hv * 0.6 + d * randf_range(3.0, 8.0) + Vector3.UP * randf_range(4.0, 9.0),
			randf_range(0.5, 0.85), randf_range(0.16, 0.34), 0.1, 17.0, 0.4, randf_range(-12.0, 12.0))
	for i in 14:
		fx.emit(IceFx.SPARK, feet + Vector3(randf_range(-1.6, 1.6), randf_range(0.2, 2.4), randf_range(-1.6, 1.6)),
			hv * 0.8 + Vector3.UP * randf_range(1.0, 3.0), randf_range(0.3, 0.6), 0.2, 0.42)


## The ult is over: the squall lets go and blows out.
func finish() -> void:
	if _target == 0.0:
		return
	_target = 0.0
	var fx = _kit()
	var feet: Vector3 = p.feet()
	var hv: Vector3 = p.hv()
	if Worn.effect("ice:ult_end", fx, p, [self], fx.skin):
		return
	fx.emit(IceFx.RING, feet + Vector3.UP * 0.9, hv * 0.7, 0.4, 1.2, 6.0, 0.0, 0.0, 0.0,
		hv.normalized() if hv.length() > 3.0 else Vector3.UP, 1.0)
	for i in 16:
		var ang := TAU * float(i) / 16.0
		var d := Vector3(cos(ang), randf_range(0.0, 0.6), sin(ang))
		fx.emit(IceFx.PUFF, feet + Vector3.UP * 0.9 + d * 1.5, hv * 0.55 + d * randf_range(4.0, 9.0),
			randf_range(0.5, 0.85), 0.3, randf_range(0.9, 1.5), 1.0, 2.0, randf_range(-2.0, 2.0), Vector3.ZERO, 1.0)
	for i in 10:
		fx.emit(IceFx.SPARK, feet + Vector3(randf_range(-2.0, 2.0), randf_range(0.2, 2.2), randf_range(-2.0, 2.0)),
			hv * 0.7, randf_range(0.3, 0.6), 0.18, 0.4)


func done() -> bool:
	return _target == 0.0 and _k <= 0.001 and _pts.is_empty()


## A bank turned the skater: spray off the wall.
func bank_hit(pos: Vector3, along: Vector3) -> void:
	if _hit_cd > 0.0:
		return
	_hit_cd = 0.07
	var fx = _kit()
	var hv: Vector3 = p.hv()
	for i in 3:
		fx.emit(IceFx.PUFF, pos + Vector3.UP * randf_range(0.1, 0.7), hv * 0.35 + Vector3.UP * randf_range(2.0, 5.0) + IceFx._rv(1.5),
			randf_range(0.3, 0.5), 0.2, randf_range(0.6, 1.0), 6.0, 2.5, randf_range(-3.0, 3.0))
	fx.emit(IceFx.SPARK, pos + Vector3.UP * randf_range(0.3, 1.0), hv * 0.5, randf_range(0.2, 0.4), 0.16, 0.34)
	fx.emit(IceFx.STREAK, pos + Vector3.UP * 0.5, hv * 0.5, 0.25, 0.1, 0.02, 0.0, 0.0, 0.0, along * 2.5)


## A path piece was laid: its leading edge (top centre), its right and up, its full width.
func lane_point(pos: Vector3, right: Vector3, up: Vector3, width: float, restart: bool) -> void:
	var arc := 0.0
	if not restart and not _pts.is_empty():
		var last: Array = _pts[_pts.size() - 1]
		arc = last[5] + (last[0] as Vector3).distance_to(pos)
	_pts.append([pos + up * 0.06, right, up, width * 0.5 * 0.86, _t, arc, restart])
	if _pts.size() > LANE_MAX:
		_pts.pop_front()
	_dirty = true


func frame(delta: float) -> void:
	_t += delta
	_hit_cd -= delta
	_k = move_toward(_k, _target, delta / (fade_in if _target > 0.0 else fade_out))
	_open = move_toward(_open, 1.0 if _target > 0.0 else 1.9, delta * (3.2 if _target > 0.0 else 1.6))
	# the burst opens the vortex past its size and lets it settle
	var open := _open
	if _target > 0.0:
		var o1 := _open - 1.0
		open = 1.0 + 2.6 * o1 * o1 * o1 + 1.6 * o1 * o1
	var c: Vector3 = p.visual_position()
	var v: Vector3 = p.velocity
	var amb := Vector3(cos(_t * 0.5), -0.2, sin(_t * 0.5)) * gust
	var wind := amb - v
	_offset -= wind * delta
	_offset = Vector3(fposmod(_offset.x, BOX.x * 2.0), fposmod(_offset.y, BOX.y * 2.0), fposmod(_offset.z, BOX.z * 2.0))
	# the box leads the skater a little, so more of the storm is ahead of the camera
	var lead := Vector3(v.x, 0, v.z) * 0.06
	_squall.set_shader_parameter("center", c)
	_squall.set_shader_parameter("offset", _offset + lead)
	_squall.set_shader_parameter("wind", wind)
	_squall.set_shader_parameter("strength", _k)
	_squall.set_shader_parameter("open", open)

	_lane_mat.set_shader_parameter("clock", _t)
	while not _pts.is_empty() and _t - float(_pts[0][4]) > LANE_LIFE:
		_pts.pop_front()
		if not _pts.is_empty():
			_pts[0][6] = true
		_dirty = true
	if _dirty:
		_dirty = false
		_rebuild_lane()


func _rebuild_lane() -> void:
	_lane.clear_surfaces()
	if _pts.size() < 2:
		return
	var any := false
	for i in range(1, _pts.size()):
		var b: Array = _pts[i]
		if b[6]:
			continue
		var a: Array = _pts[i - 1]
		if not any:
			_lane.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
			any = true
		var al: Vector3 = a[0] - a[1] * a[3]
		var ar: Vector3 = a[0] + a[1] * a[3]
		var bl: Vector3 = b[0] - b[1] * b[3]
		var br: Vector3 = b[0] + b[1] * b[3]
		_vert(al, -1.0, a)
		_vert(ar, 1.0, a)
		_vert(br, 1.0, b)
		_vert(al, -1.0, a)
		_vert(br, 1.0, b)
		_vert(bl, -1.0, b)
	if any:
		_lane.surface_end()


func _vert(pos: Vector3, u: float, pt: Array) -> void:
	_lane.surface_set_uv(Vector2(u, pt[5]))
	_lane.surface_set_uv2(Vector2(pt[4], 0.0))
	_lane.surface_add_vertex(pos)

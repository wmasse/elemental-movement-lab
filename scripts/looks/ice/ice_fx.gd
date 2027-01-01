extends Node3D
## ICE effects. One node for the whole game (made on first use):
##   - the clock that the ice structure shaders animate on (freeze-in, melt-out)
##   - a pool of drawn particles in ONE draw call (snow puffs, glints, shards, speed
##     streaks, meltwater drops, frost rings, mist wisps)
##   - per skater (local player or a remote player's copy): two frost-breath streams (the held
##     path stream, and a one-shot for wall / rink) and the skating state, kept in _skaters
##   - what happens when a piece of ice is shattered or melted
## No lights, no per-piece nodes.
##
## Design notes (from the research this was built on): the path edge and shards are the
## primary shapes (bright, crisp); mist is secondary (soft, low contrast). Bursts hit
## their peak in the first quarter of their life and then erode instead of fading. Snow
## shadows are blue-violet, never grey.

const Worn = preload("res://scripts/skins/worn.gd")      # the skin these effects wear
const SELF := "res://scripts/looks/ice/ice_fx.gd"
const MAXP := 380

const PUFF := 0
const SPARK := 1
const SHARD := 2
const STREAK := 3
const DROP := 4
const RING := 5
const WISP := 6

static var _inst: Node3D

var clock := 0.0
var skin = null                # a skin has its own particles: one more of these nodes, a child of the first
var _of_skin := {}             # skin key -> that node

var _mats: Array = []
var _mm: MultiMesh
var _buf := PackedFloat32Array()
var _n := 0
var _pos := PackedVector3Array()
var _vel := PackedVector3Array()
var _axis := PackedVector3Array()
var _age := PackedFloat32Array()
var _life := PackedFloat32Array()
var _s0 := PackedFloat32Array()
var _s1 := PackedFloat32Array()
var _kind := PackedInt32Array()
var _seed := PackedFloat32Array()
var _rot := PackedFloat32Array()
var _rotv := PackedFloat32Array()
var _grav := PackedFloat32Array()
var _drag := PackedFloat32Array()
var _var := PackedFloat32Array()
var _budget := 0

# Per-skater state, keyed by the player body's instance id, so every ice player on screen
# (the local one and any remote copies) has their own breath, spray and dash. Fields:
#   p, breath (two MeshInstance3D streams), breath_k (held stream strength), breath_to,
#   shot_t (one-shot stream timer), shot_to, hand, wake_dist, dash_t, acc_spray, acc_lines, acc_mist
var _skaters := {}
var _strip: ArrayMesh


static func get_inst() -> Node3D:
	if _inst != null and is_instance_valid(_inst):
		return _inst
	_inst = (load(SELF) as GDScript).new()
	_inst.name = "IceFx"
	var tree := Engine.get_main_loop() as SceneTree
	var host: Node = tree.current_scene
	if host == null:
		tree.root.add_child.call_deferred(_inst)
	else:
		host.add_child(_inst)
	return _inst


## The effects of whoever is acting now (worn.gd).
static func current() -> Node3D:
	return get_inst()._for_skin(Worn.cur)


func _for_skin(s):
	if s == skin:
		return self
	if skin != null:
		return get_inst()._for_skin(s)
	if s == null:
		return self
	if not _of_skin.has(s.key):
		var n = (load(SELF) as GDScript).new(s)
		n.clock = clock
		n.set_process(false)       # driven by this one, on the same clock
		add_child(n)
		_of_skin[s.key] = n
	return _of_skin[s.key]


func _init(of_skin = null) -> void:
	skin = of_skin
	top_level = true
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_pos.resize(MAXP)
	_vel.resize(MAXP)
	_axis.resize(MAXP)
	_age.resize(MAXP)
	_life.resize(MAXP)
	_s0.resize(MAXP)
	_s1.resize(MAXP)
	_seed.resize(MAXP)
	_rot.resize(MAXP)
	_rotv.resize(MAXP)
	_grav.resize(MAXP)
	_drag.resize(MAXP)
	_var.resize(MAXP)
	_kind.resize(MAXP)
	_buf.resize(MAXP * 16)

	var quad := QuadMesh.new()
	quad.size = Vector2(2, 2)
	var pm := ShaderMaterial.new()
	pm.shader = Worn.shader("res://scripts/looks/ice/ice_particles.gdshader", skin)
	pm.render_priority = 2
	quad.material = pm
	_mm = MultiMesh.new()
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.use_custom_data = true
	_mm.mesh = quad
	_mm.instance_count = MAXP
	_mm.visible_instance_count = 0
	_mm.custom_aabb = AABB(Vector3(-1e5, -1e5, -1e5), Vector3(2e5, 2e5, 2e5))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = _mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mmi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(mmi)

	_strip = _strip_mesh(22)


## The state of one skater (made on first use; dropped when the body is freed).
func _skater(p) -> Dictionary:
	var id: int = p.get_instance_id()
	if _skaters.has(id):
		return _skaters[id]
	var breath := []
	for i in 2:
		var bm := ShaderMaterial.new()
		bm.shader = Worn.shader("res://scripts/looks/ice/ice_breath.gdshader", skin)
		bm.render_priority = 1
		bm.set_shader_parameter("noise_tex", (load("res://scripts/looks/ice_look.gd") as GDScript).noise_texture())
		var mi := MeshInstance3D.new()
		mi.mesh = _strip
		mi.material_override = bm
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		mi.custom_aabb = AABB(Vector3(-1e5, -1e5, -1e5), Vector3(2e5, 2e5, 2e5))
		mi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		mi.visible = false
		add_child(mi)
		breath.append(mi)
	var st := {"p": p, "breath": breath, "breath_k": 0.0, "breath_to": Vector3.ZERO, "shot_t": 9.0,
		"shot_to": Vector3.ZERO, "hand": Vector3.ZERO, "wake_dist": 0.0, "dash_t": 0.0,
		"acc_spray": 0.0, "acc_lines": 0.0, "acc_mist": 0.0}
	_skaters[id] = st
	return st


func _drop_skater(id: int) -> void:
	var st: Dictionary = _skaters[id]
	for mi in st.breath:
		if is_instance_valid(mi):
			mi.queue_free()
	_skaters.erase(id)


static func _strip_mesh(seg: int) -> ArrayMesh:
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	for i in seg + 1:
		var t := float(i) / float(seg)
		verts.append(Vector3(-1, 0, t))
		uvs.append(Vector2(0, t))
		verts.append(Vector3(1, 0, t))
		uvs.append(Vector2(1, t))
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_TEX_UV] = uvs
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLE_STRIP, arr)
	return m


func track_material(m: ShaderMaterial) -> void:
	if not _mats.has(m):
		_mats.append(m)
		m.set_shader_parameter("clock", clock)


func _process(delta: float) -> void:
	clock += delta
	for m in _mats:
		m.set_shader_parameter("clock", clock)
	_budget = 110
	_update_breath(delta)
	_update_particles(delta)
	for k in _of_skin:
		var n = _of_skin[k]
		n.clock = clock
		n._budget = _budget
		n._update_breath(delta)
		n._update_particles(delta)


# ------------------------------------------------------------------ particles

func emit(kind: int, pos: Vector3, vel: Vector3, life: float, size0: float, size1: float,
		grav := 0.0, drag := 0.0, rotv := 0.0, axis := Vector3.ZERO, variant := 0.0) -> void:
	var i := _n
	if i >= MAXP:
		i = randi() % MAXP    # full: recycle one at random rather than drop the new one
	else:
		_n += 1
	_kind[i] = kind
	_pos[i] = pos
	_vel[i] = vel
	_axis[i] = axis
	_age[i] = 0.0
	_life[i] = maxf(life, 0.02)
	_s0[i] = size0
	_s1[i] = size1
	_seed[i] = randf()
	_rot[i] = randf() * TAU
	_rotv[i] = rotv
	_grav[i] = grav
	_drag[i] = drag
	_var[i] = variant


func _update_particles(delta: float) -> void:
	if _n == 0:
		if _mm.visible_instance_count != 0:
			_mm.visible_instance_count = 0
		return
	var cam := get_viewport().get_camera_3d()
	var right := Vector3.RIGHT
	var up := Vector3.UP
	var cpos := Vector3.ZERO
	if cam != null:
		right = cam.global_basis.x
		up = cam.global_basis.y
		cpos = cam.global_position
	var i := 0
	var b := _buf
	while i < _n:
		var age := _age[i] + delta
		if age >= _life[i]:
			_n -= 1
			var l := _n
			if i != l:
				_kind[i] = _kind[l]
				_pos[i] = _pos[l]
				_vel[i] = _vel[l]
				_axis[i] = _axis[l]
				_age[i] = _age[l]
				_life[i] = _life[l]
				_s0[i] = _s0[l]
				_s1[i] = _s1[l]
				_seed[i] = _seed[l]
				_rot[i] = _rot[l]
				_rotv[i] = _rotv[l]
				_grav[i] = _grav[l]
				_drag[i] = _drag[l]
				_var[i] = _var[l]
			continue
		_age[i] = age
		var f := age / _life[i]
		var v := _vel[i]
		v.y -= _grav[i] * delta
		if _drag[i] > 0.0:
			v *= maxf(0.0, 1.0 - _drag[i] * delta)
		_vel[i] = v
		var p := _pos[i] + v * delta
		_pos[i] = p
		# sizes ease out: most of the growth happens early
		var e := 1.0 - (1.0 - f) * (1.0 - f)
		var size := lerpf(_s0[i], _s1[i], e)
		var kind := _kind[i]
		var x: Vector3
		var y: Vector3
		if kind == RING:
			var n := _axis[i]
			if n == Vector3.ZERO:
				x = Vector3(size, 0, 0)
				y = Vector3(0, 0, size)
			else:   # a ring standing across the direction `n`
				x = n.cross(Vector3.UP).normalized() * size
				y = Vector3.UP * size
		elif kind == STREAK or kind == WISP or kind == DROP:
			var ax := _axis[i]
			if kind == DROP:
				ax = v.normalized() * size * (1.0 + minf(v.length() * 0.12, 1.6))
			x = ax
			var side := ax.cross(p - cpos)
			var sl := side.length()
			y = (side / sl if sl > 0.0001 else up) * size
		else:
			var r := _rot[i] + _rotv[i] * age
			var cr := cos(r) * size
			var sr := sin(r) * size
			x = right * cr + up * sr
			y = up * cr - right * sr
		var z := x.cross(y).normalized()
		var o := i * 16
		b[o] = x.x
		b[o + 1] = y.x
		b[o + 2] = z.x
		b[o + 3] = p.x
		b[o + 4] = x.y
		b[o + 5] = y.y
		b[o + 6] = z.y
		b[o + 7] = p.y
		b[o + 8] = x.z
		b[o + 9] = y.z
		b[o + 10] = z.z
		b[o + 11] = p.z
		b[o + 12] = float(kind)
		b[o + 13] = _seed[i]
		b[o + 14] = f
		b[o + 15] = _var[i]
		i += 1
	_mm.buffer = b
	_mm.visible_instance_count = _n


static func _rv(spread: float) -> Vector3:
	return Vector3(randf_range(-spread, spread), randf_range(-spread, spread), randf_range(-spread, spread))


# ------------------------------------------------------------------ frost breath

func _update_breath(delta: float) -> void:
	for id in _skaters.keys():
		var st: Dictionary = _skaters[id]
		var pl = st.p
		# gone, or no longer ice: stop the held stream, and forget a body that was freed
		if not is_instance_valid(pl):
			_drop_skater(id)
			continue
		if pl.el_name != "ice" or not pl.visible or Worn.of(pl) != skin:
			st.breath_k = 0.0
			st.shot_t = 9.0
		# held stream
		var s0: MeshInstance3D = st.breath[0]
		if st.breath_k > 0.01:
			s0.visible = true
			var near: bool = pl.get("view") != null and pl.view.on      # first person: a thin stream, the way ahead stays clear
			_set_stream(s0, st.hand, st.breath_to, st.breath_k, 0.05 if near else 0.14, 0.4 if near else 1.5)
		else:
			s0.visible = false
		# one-shot (wall, rink): snaps out, peaks in the first quarter, thins away
		var s1: MeshInstance3D = st.breath[1]
		st.shot_t += delta
		var d := 0.34
		if st.shot_t < d:
			var f: float = st.shot_t / d
			var k := minf(f / 0.2, 1.0) * (1.0 - smoothstep(0.35, 1.0, f))
			s1.visible = true
			var near1: bool = pl.get("view") != null and pl.view.on
			_set_stream(s1, st.hand, st.shot_to, k, 0.05 if near1 else 0.16, 0.8 if near1 else 2.0)
		else:
			s1.visible = false


func _set_stream(mi: MeshInstance3D, a: Vector3, c: Vector3, k: float, w0: float, w1: float) -> void:
	var m: ShaderMaterial = mi.material_override
	var dist := a.distance_to(c)
	var b := a.lerp(c, 0.42) + Vector3.UP * (0.55 + dist * 0.09)
	m.set_shader_parameter("pa", a)
	m.set_shader_parameter("pb", b)
	m.set_shader_parameter("pc", c)
	m.set_shader_parameter("strength", k)
	m.set_shader_parameter("clock", clock)
	m.set_shader_parameter("w0", w0)
	m.set_shader_parameter("w1", w1)


# ------------------------------------------------------------------ kit hooks

## Every rendered frame while ICE is the active kit.
##   head: where the path is forming.  flat: its heading.
func kit_frame(p, trailing: bool, head: Vector3, flat: Vector3, delta: float) -> void:
	if Worn.of(p) != skin:
		_for_skin(Worn.of(p)).kit_frame(p, trailing, head, flat, delta)
		return
	var st := _skater(p)
	st.hand = p.hand_position()
	if Worn.effect("ice:frame", self, p, [st, trailing, flat, delta], skin):
		return
	var hv: Vector3 = p.hv()
	var speed := hv.length()
	var feet: Vector3 = p.visual_position() - Vector3(0, 0.9, 0)

	# frost breath into the forming path
	if trailing:
		st.breath_k = minf(1.0, st.breath_k + delta * 9.0)
		var target := head + Vector3.UP * 0.12
		if st.breath_k < 0.2 or st.breath_to.distance_to(target) > 6.0:
			st.breath_to = target
		else:
			st.breath_to = st.breath_to.lerp(target, minf(1.0, 18.0 * delta))
		st.acc_mist += delta * 22.0
		while st.acc_mist >= 1.0:
			st.acc_mist -= 1.0
			var side := flat.cross(Vector3.UP)
			# cold mist rolling off the freshly frozen tip and out over both edges: it travels
			# with the tip for a moment, so from behind it frames the skater instead of
			# vanishing under them
			var sx := randf_range(-1.0, 1.0)
			sx = signf(sx) * (0.5 + absf(sx) * 1.5)
			if p.get("view") != null and p.view.on:
				sx += signf(sx) * 1.3        # first person: along the edges only
			var at: Vector3 = st.breath_to + side * sx - flat * randf_range(0.0, 2.5)
			emit(PUFF, at, Vector3.UP * randf_range(0.3, 1.0) + hv * 0.72 + side * sx * randf_range(0.2, 0.9) + _rv(0.3),
				randf_range(0.5, 0.85), 0.3, randf_range(0.7, 1.2), -0.4, 1.6, randf_range(-1.0, 1.0), Vector3.ZERO, 1.0)
			if randf() < 0.6:
				var t := randf()
				emit(SPARK, st.hand.lerp(st.breath_to, t) + _rv(0.25 + t * 0.6) + Vector3.UP * 0.3, hv * 0.6,
					randf_range(0.2, 0.4), 0.1, 0.2)
	else:
		st.breath_k = maxf(0.0, st.breath_k - delta * 6.0)

	# skating: snow spray off the blades, two scored wake lines, speed lines when really fast
	st.dash_t = maxf(0.0, st.dash_t - delta)
	# (a remote player's copy runs no physics: its floor contact is the replicated one)
	var floored: bool = bool(p.remote_anim.get("on_floor", false)) if p.get("remote") == true else p.is_on_floor()
	var on_ice: bool = floored and p.surface == "ice"
	if on_ice and speed > 6.0:
		var dir := hv / speed
		var side := dir.cross(Vector3.UP)
		st.acc_spray += delta * clampf(speed * 1.7, 0.0, 44.0) * (2.2 if st.dash_t > 0.0 else 1.0)
		while st.acc_spray >= 1.0:
			st.acc_spray -= 1.0
			var sd := -1.0 if randf() < 0.5 else 1.0
			emit(PUFF, feet + side * sd * 0.22 + Vector3.UP * 0.08,
				hv * 0.35 + side * sd * randf_range(0.8, 3.0) + Vector3.UP * randf_range(0.8, 2.6),
				randf_range(0.25, 0.42), 0.1, randf_range(0.28, 0.5), 6.0, 2.0, randf_range(-3.0, 3.0))
		st.wake_dist += speed * delta
		if st.wake_dist > 1.1:
			var half: float = st.wake_dist * 0.5 + 0.1
			st.wake_dist = 0.0
			for sd in [-1.0, 1.0]:
				emit(STREAK, feet + side * sd * 0.2 + Vector3.UP * 0.05 - dir * half, Vector3.ZERO,
					0.7, 0.035, 0.02, 0.0, 0.0, 0.0, dir * half, 1.0)
	if speed > 17.0 or st.dash_t > 0.0:
		var dir2 := hv / maxf(speed, 0.1)
		st.acc_lines += delta * (60.0 if st.dash_t > 0.0 else (speed - 17.0) * 3.0)
		while st.acc_lines >= 1.0:
			st.acc_lines -= 1.0
			var ang := randf() * TAU
			var rad := randf_range(1.1, 2.6)
			var sidev := dir2.cross(Vector3.UP)
			var off := (sidev * cos(ang) + Vector3.UP * absf(sin(ang)) * 0.9) * rad
			var hl := randf_range(1.0, 2.6)
			var fat := 2.2 if st.dash_t > 0.0 else 1.0
			emit(STREAK, feet + Vector3.UP * 0.5 + off + dir2 * randf_range(2.0, 9.0), -hv * 0.25,
				randf_range(0.14, 0.24), randf_range(0.02, 0.045) * fat, 0.012, 0.0, 0.0, 0.0, dir2 * hl * fat)


## The kit was switched away from (or pass no player to stop every held stream).
func kit_stop(p = null) -> void:
	for id in _skaters:
		if p == null or _skaters[id].p == p:
			_skaters[id].breath_k = 0.0
	for k in _of_skin:
		_of_skin[k].kit_stop(p)


## Skate dash: an instant impulse, no wind-up. Everything fires on the first frame.
func dash(p, d: Vector3) -> void:
	if Worn.of(p) != skin:
		_for_skin(Worn.of(p)).dash(p, d)
		return
	var feet: Vector3 = p.feet()
	var side := d.cross(Vector3.UP)
	_skater(p).dash_t = 0.5
	if Worn.effect("ice:dash", self, p, [d], skin):
		_lunge(p)
		return
	# frost shock on the ground, and a second, smaller one a moment behind
	emit(RING, feet + Vector3.UP * 0.07, Vector3.ZERO, 0.38, 1.2, 4.4)
	emit(RING, feet + Vector3.UP * 0.09 - d * 0.6, d * -2.0, 0.26, 0.6, 2.4)
	# a ring of cold air you punch through; it keeps pace for a moment so the camera sees it
	var hv0: Vector3 = p.hv()
	emit(RING, feet + Vector3.UP * 0.9 + d * 1.5, hv0 * 0.85, 0.34, 1.0, 3.8, 0.0, 0.0, 0.0, d, 1.0)
	emit(RING, feet + Vector3.UP * 0.9 + d * 0.2, hv0 * 0.55, 0.4, 0.7, 2.6, 0.0, 0.0, 0.0, d, 1.0)
	# a fan of long speed lines thrown backwards past the camera
	for i in 16:
		var ang := randf() * TAU
		var rad := randf_range(0.5, 2.0)
		var off := (side * cos(ang) + Vector3.UP * (0.25 + absf(sin(ang)))) * rad
		emit(STREAK, feet + Vector3.UP * 0.4 + off + d * randf_range(-1.0, 4.0), -d * randf_range(8.0, 20.0),
			randf_range(0.2, 0.36), randf_range(0.05, 0.1), 0.02, 0.0, 0.0, 0.0, d * randf_range(1.6, 3.8))
	# two long blades of frost carved back along the ground in a V
	for sd in [-1.0, 1.0]:
		# (they start out to the side of the skater and ride along for a moment, so the
		# chase camera sees them as wings instead of losing them behind the body)
		var back: Vector3 = (-d + side * sd * 0.5).normalized()
		emit(STREAK, feet + Vector3.UP * 0.25 + side * sd * 0.75 + back * 3.0, hv0 * 0.6, 0.42, 0.32, 0.06, 0.0, 0.0, 0.0, -back * 3.0)
	# snow kicked up behind, in a V
	for i in 14:
		var sd := -1.0 if i % 2 == 0 else 1.0
		emit(PUFF, feet + Vector3.UP * 0.1 + side * sd * 0.5,
			hv0 * 0.45 - d * randf_range(2.0, 7.0) + side * sd * randf_range(3.0, 8.0) + Vector3.UP * randf_range(1.5, 5.0),
			randf_range(0.35, 0.6), 0.22, randf_range(0.6, 1.1), 7.0, 2.5, randf_range(-3.0, 3.0))
	# ice chips off the blades
	for i in 8:
		var sd := -1.0 if i % 2 == 0 else 1.0
		emit(SHARD, feet + Vector3.UP * 0.15,
			-d * randf_range(1.0, 5.0) + side * sd * randf_range(2.0, 6.0) + Vector3.UP * randf_range(2.5, 6.0),
			randf_range(0.35, 0.6), randf_range(0.12, 0.26), 0.08, 15.0, 0.5, randf_range(-12.0, 12.0))
	for i in 8:
		emit(SPARK, feet + Vector3.UP * randf_range(0.2, 1.4) + _rv(0.9), -d * randf_range(1.0, 4.0),
			randf_range(0.2, 0.45), 0.14, 0.3)
	_lunge(p)


## The camera lunges with you (the player's own smoothing brings it back).
func _lunge(p) -> void:
	if p.cam != null and p.get("remote") != true:
		p.cam.fov = minf(p.cam.fov + 10.0, 112.0)


## Wall: breath snaps to the base line, snow bursts along the foot, glints up the face.
func cast_wall(p, center: Vector3, basis: Basis, width: float, height: float) -> void:
	if Worn.of(p) != skin:
		_for_skin(Worn.of(p)).cast_wall(p, center, basis, width, height)
		return
	var st := _skater(p)
	st.hand = p.hand_position()
	if Worn.effect("ice:wall", self, p, [center, basis, width, height], skin):
		return
	var foot := center - Vector3.UP * (height * 0.5 - 1.0)
	st.shot_to = foot + Vector3.UP * 0.8
	st.shot_t = 0.0
	for i in 12:
		var x := randf_range(-0.5, 0.5) * width
		var sd := -1.0 if i % 2 == 0 else 1.0
		emit(PUFF, foot + basis.x * x + basis.z * sd * 0.5 + Vector3.UP * 0.2,
			basis.z * sd * randf_range(1.0, 3.5) + Vector3.UP * randf_range(0.5, 2.5),
			randf_range(0.4, 0.7), 0.25, randf_range(0.7, 1.1), -0.5, 2.5, randf_range(-2.0, 2.0))
	for i in 10:
		emit(SPARK, foot + basis.x * randf_range(-0.5, 0.5) * width + Vector3.UP * randf_range(0.5, height - 1.0)
			+ basis.z * randf_range(-0.8, 0.8), Vector3.UP * randf_range(1.0, 3.0), randf_range(0.25, 0.55), 0.18, 0.36)
	for i in 6:
		var sd := -1.0 if i % 2 == 0 else 1.0
		emit(SHARD, foot + basis.x * randf_range(-0.5, 0.5) * width + Vector3.UP * 0.3,
			basis.z * sd * randf_range(2.0, 5.0) + Vector3.UP * randf_range(3.0, 7.0),
			randf_range(0.4, 0.65), randf_range(0.12, 0.24), 0.08, 16.0, 0.4, randf_range(-10.0, 10.0))
	emit(RING, foot + Vector3.UP * 0.06, Vector3.ZERO, 0.32, 1.5, width * 0.75)


## Rink: breath snaps to the spot, a frost ring races out with the freeze.
func cast_sheet(p, pos: Vector3, radius: float) -> void:
	if Worn.of(p) != skin:
		_for_skin(Worn.of(p)).cast_sheet(p, pos, radius)
		return
	var st := _skater(p)
	st.hand = p.hand_position()
	if Worn.effect("ice:sheet", self, p, [pos, radius], skin):
		return
	st.shot_to = pos + Vector3.UP * 0.1
	st.shot_t = 0.0
	emit(RING, pos + Vector3.UP * 0.14, Vector3.ZERO, 0.42, radius * 0.2, radius * 1.12)
	for i in 14:
		var ang := randf() * TAU
		var dirv := Vector3(cos(ang), 0, sin(ang))
		var r := randf_range(0.1, 0.5) * radius
		emit(PUFF, pos + dirv * r + Vector3.UP * 0.15, dirv * randf_range(3.0, 8.0) + Vector3.UP * randf_range(0.3, 1.2),
			randf_range(0.4, 0.75), 0.22, randf_range(0.6, 1.1), -0.3, 2.2, randf_range(-2.0, 2.0), Vector3.ZERO, 1.0)
	for i in 12:
		var ang := randf() * TAU
		var r := sqrt(randf()) * radius
		emit(SPARK, pos + Vector3(cos(ang) * r, randf_range(0.2, 1.0), sin(ang) * r), Vector3.UP * randf_range(0.5, 2.0),
			randf_range(0.3, 0.6), 0.16, 0.34)


# ------------------------------------------------------------------ breaking and melting

## Connected to every ice structure's `destroyed` signal.
func piece_destroyed(melted: bool, s, mi, kind: String) -> void:
	if not is_instance_valid(s) or not is_instance_valid(mi):
		return
	var expired: bool = (not melted) and s.lifetime > 0.0 and s.age >= s.lifetime - 0.03
	if expired:
		return   # the shader has already carried it away (melt tail / sinking crystals / retreating edge)
	# Let the shader finish the piece instead of the generic shrink.
	var vis: Node3D = mi.get_parent()
	if vis != null:
		var gt := vis.global_transform
		vis.top_level = true
		vis.global_transform = gt
	var xf: Transform3D = s.global_transform
	var sz: Vector3 = s.size
	if kind == "path":
		var mv = mi.get_instance_shader_parameter("melt")
		if mv is Vector4:
			mv.z = clock
			mv.w = 1.0 if melted else 0.0
			mi.set_instance_shader_parameter("melt", mv)
	else:
		var lv = mi.get_instance_shader_parameter("life")
		if lv is Vector4:
			lv.z = clock
			mi.set_instance_shader_parameter("life", lv)

	var want := 6
	if kind == "wall":
		want = 44
	elif kind == "sheet":
		want = int(clampf(sz.x * 2.0, 8.0, 30.0))
	var n := mini(want, _budget)
	_budget -= n
	if n <= 0:
		return
	if Worn.effect("ice:broken", self, null, [melted, xf, sz, kind, n], skin):
		return
	var up := xf.basis.y
	for i in n:
		var lp: Vector3
		var out: Vector3
		if kind == "wall":
			lp = Vector3(randf_range(-0.5, 0.5) * sz.x, randf_range(-0.3, 0.5) * sz.y, randf_range(-0.3, 0.3))
			out = xf.basis.z * (-1.0 if randf() < 0.5 else 1.0)
		elif kind == "sheet":
			var ang := randf() * TAU
			var r := sqrt(randf()) * sz.x * 0.5
			lp = Vector3(cos(ang) * r, 0.1, sin(ang) * r)
			out = Vector3(cos(ang), 0, sin(ang))
		else:
			lp = Vector3(randf_range(-0.5, 0.5) * sz.x, 0.1, randf_range(-0.5, 0.5) * sz.z)
			out = xf.basis.x * signf(lp.x)
		var wp := xf * lp
		var roll := i % 6
		if melted:
			# melt: the ice lets go as water, with a breath of steam
			if roll < 3 and kind != "sheet":
				emit(DROP, wp, out * randf_range(0.0, 1.2) + Vector3.DOWN * randf_range(0.5, 2.5),
					randf_range(0.45, 0.8), randf_range(0.1, 0.17), 0.08, 13.0)
			elif roll < 5:
				emit(PUFF, wp + Vector3.UP * 0.2, Vector3.UP * randf_range(1.2, 3.0) + _rv(0.6),
					randf_range(0.5, 0.9), 0.2, randf_range(0.6, 1.0), 0.0, 1.2, randf_range(-1.5, 1.5), Vector3.ZERO, 1.0)
			else:
				emit(WISP, wp + Vector3.UP * 0.4, Vector3.UP * randf_range(1.5, 3.0), randf_range(0.5, 0.8),
					0.22, 0.4, 0.0, 0.8, 0.0, Vector3.UP * randf_range(0.5, 0.9))
		else:
			# shatter: chips fly, a small snow burst, a few glints
			if roll < 4:
				var big := 1.6 if kind == "wall" else 1.0
				emit(SHARD, wp, out * randf_range(1.5, 6.0) + Vector3.UP * randf_range(2.0, 7.5) + _rv(1.5),
					randf_range(0.45, 0.85), randf_range(0.2, 0.42) * big, 0.12, 17.0, 0.3, randf_range(-12.0, 12.0))
			elif roll == 4:
				emit(PUFF, wp, out * randf_range(0.5, 2.5) + Vector3.UP * randf_range(0.5, 2.0), randf_range(0.35, 0.6),
					0.25, randf_range(0.6, 1.0), 2.0, 2.5, randf_range(-2.0, 2.0))
			else:
				emit(SPARK, wp + Vector3.UP * randf_range(0.2, 0.8), Vector3.UP * randf_range(0.5, 2.0),
					randf_range(0.25, 0.5), 0.16, 0.32)
	if not melted and kind != "path":
		emit(RING, xf.origin - up * (sz.y * 0.5 - (1.05 if kind == "wall" else 0.2)), Vector3.ZERO, 0.35, 1.0,
			maxf(sz.x * 0.6, 2.5))

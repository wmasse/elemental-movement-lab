extends Node3D
## The look of the water ultimate: eight octopus arms growing from a water mantle on the hero's
## lower back. scripts/ultimates/water.gd decides WHERE each arm holds on and when it lets go;
## this node only draws them.
##
## Each arm is a chain of NP points, closer together toward the tip so the end can curl tight.
## Every frame the chain is given an IDEAL shape for what the arm is doing:
##   holding   up out of the back, over a raised "knuckle", down onto the surface, and the last
##             stretch laid flat along it (the gripping pad, suckers down)
##   reaching  the near part straightens toward the hold while the far part is still rolled up:
##             the bend travels out along the arm, the way an octopus reaches
##   free      cocked up and out (ahead when moving), the end rolled into a spiral
##   guard     fanned onto a ring in front of her
## and every point follows its ideal through a spring, so the arm lags, whips and settles: a
## release peels off and rolls up with follow-through, a hard pull makes every arm shudder.
## arm.gdshader bends one tube per arm along the chain (body + ink hull in one draw).
##
##   setup(player)                     build everything
##   burst()                           the activation splash; arms then unfurl in a stagger
##   latch(i, point, normal, travel, power)   throw arm i at a surface point; it lands after `travel` s.
##                                     power 1: a thrown arm that hauls her (shoots out straight, snaps
##                                     taut, cracks and splashes at the hold); 0: an idle arm bracing
##   lash(i, dir, length)              arm i whips out into the open and comes back (nothing to hold)
##   slam(at, normal, power)           she has landed or leapt: the idle arms slap down
##   let_go(i)                         arm i peels off and goes back to being free
##   guard(i, on)                      arm i joins / leaves the shield fan
##   pull(power)                       the planted arms haul: they go taut and pulse
##   retract()                         all arms draw back in; done() turns true when they are gone
##   update(delta, look, guard_centre) every rendered frame
## Set by the ult every frame: move_dir (unit, the way she is going), moving (0..1), trail (0..1: at
## speed the idle arms stream behind her), strain (0..1: the pull is being wound), guard_on.

const Fx = preload("res://scripts/fx.gd")
const WaterFx = preload("res://scripts/looks/water/water_fx.gd")
const Drops = preload("res://scripts/looks/water/drops.gd")
const DIR := "res://scripts/looks/ult_water/"

enum { OFF, FREE, THROW, HOLD, GUARD, RETRACT }

const N := 8
const Worn = preload("res://scripts/skins/worn.gd")      # the skin these effects wear
const NP := 16                    # points per arm (must match arm.gdshader)
const Q := 0.86                   # each gap between points is this much shorter than the one before
const UNFURL_STEP := 0.05         # s between one arm appearing and the next
const UNFURL_TIME := 0.32         # s for an arm to grow to full size
const RETRACT_TIME := 0.45
const FREE_LEN := 4.6             # m: length of an arm that holds nothing
const PAD_FROM := 0.86            # share of the length after which a holding arm lies on the surface
const NOMINAL_LEN := 6.0          # m: an arm longer than this is stretched thinner

var p
var drops
var world: Node
var move_dir := Vector3.FORWARD
var moving := 0.0
var trail := 0.0
var strain := 0.0
var guard_on := false
var _arms: Array = []
var _t := 0.0
var _retracting := false
var _gone := false
var _mantle: MeshInstance3D
var _mantle_mat: ShaderMaterial
var _mantle_k := 0.0
var _lens: MeshInstance3D
var _lens_mat: ShaderMaterial
var _lens_k := 0.0
var _prev_vel := Vector3.ZERO
var _have_vel := false
var _haul := 0.0

static var SF := PackedFloat32Array()     # share of the arm's length behind each point
static var _tube: ArrayMesh


class Arm:
	var mode := 0
	var tube: MeshInstance3D
	var mat: ShaderMaterial
	var sucker: MeshInstance3D
	var sucker_mat: ShaderMaterial
	var sucker_k := 0.0
	var anchor := Vector3.ZERO
	var normal := Vector3.UP
	var lay := Vector3.FORWARD        # direction the pad lies in on the surface
	var tip_from := Vector3.ZERO
	var travel := 0.1
	var st := 0.0                     # time in the current mode
	var grow := 0.0                   # 0..1 unfurl
	var delay := 0.0
	var ang := 0.0                    # where it sits on the ring round the mantle
	var side := 1.0                   # -1 left, 1 right
	var fore := 0.0                   # 1 front pair .. -1 rear pair
	var seed := 0.0
	var pts := PackedVector3Array()   # drawn chain
	var ideal := PackedVector3Array()
	var off := PackedVector3Array()   # spring offset of each point from its ideal
	var ov := PackedVector3Array()
	var nrm := PackedVector3Array()
	var n0 := Vector3.UP
	var snap := true
	var length := 4.0
	var flow := 0.0
	var tense := 0.0
	var pad := 0.0
	var drip := 0.0
	var peel := 0.0                   # 1 just after letting go, fading
	var power := 0.0                  # 1: thrown to haul her. 0: bracing
	var air := false                  # thrown at nothing: comes straight back
	var pad_from := 0.86              # share of the length after which a holding arm lies on the surface
	var beat := 0.0                   # time to the next ring at the hold of an arm that hauls


func setup(player) -> void:
	p = player
	top_level = true
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	if SF.is_empty():
		SF.resize(NP)
		for i in NP:
			SF[i] = (1.0 - pow(Q, i)) / (1.0 - pow(Q, NP - 1))
	var shader: Shader = Worn.shader(DIR + "arm.gdshader", Worn.of(p))
	drops = Drops.new()
	add_child(drops)
	world = p.get_parent()
	for i in N:
		var a := Arm.new()
		a.mat = ShaderMaterial.new()
		a.mat.shader = shader
		a.mat.set_shader_parameter("q", Q)
		a.tube = MeshInstance3D.new()
		a.tube.mesh = _tube_mesh()
		a.tube.material_override = a.mat
		a.tube.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		a.tube.visible = false
		add_child(a.tube)
		a.sucker_mat = WaterFx.material("splat", {"seed": randf() * 20.0})
		a.sucker = MeshInstance3D.new()
		a.sucker.mesh = WaterFx.flat_quad()
		a.sucker.material_override = a.sucker_mat
		a.sucker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		a.sucker.visible = false
		add_child(a.sucker)
		# Same order as the ult's slots: front L/R, mid-front L/R, mid-rear L/R, rear L/R.
		a.side = -1.0 if i % 2 == 0 else 1.0
		a.fore = [1.0, 0.45, -0.3, -1.0][i >> 1]
		a.ang = [0.42, 1.0, 1.75, 2.55][i >> 1]          # rad from straight up, round the back
		a.seed = randf() * 30.0
		a.delay = i * UNFURL_STEP
		a.pts.resize(NP)
		a.ideal.resize(NP)
		a.off.resize(NP)
		a.ov.resize(NP)
		a.nrm.resize(NP)
		_arms.append(a)
	_mantle_mat = ShaderMaterial.new()
	_mantle_mat.shader = Worn.shader(DIR + "mantle.gdshader", Worn.of(p))
	var mantle_ink := ShaderMaterial.new()
	mantle_ink.shader = _mantle_mat.shader
	mantle_ink.set_shader_parameter("outline", 1.0)
	_mantle_mat.next_pass = mantle_ink
	_mantle = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.5
	sm.height = 1.0
	sm.radial_segments = 20
	sm.rings = 10
	_mantle.mesh = sm
	_mantle.material_override = _mantle_mat
	_mantle.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mantle.visible = false
	add_child(_mantle)
	_lens_mat = ShaderMaterial.new()
	_lens_mat.shader = Worn.shader(DIR + "shield.gdshader", Worn.of(p))
	_lens = MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2.ONE
	_lens.mesh = qm
	_lens.material_override = _lens_mat
	_lens.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_lens.visible = false
	add_child(_lens)
	Worn.made("water:ult", self, Worn.of(p))


## The tube lattice twice over: UV2.x = 0 the body, UV2.x = 1 the ink hull (see arm.gdshader).
static func _tube_mesh() -> ArrayMesh:
	if _tube != null:
		return _tube
	var rings := 60
	var sides := 10
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var idx := PackedInt32Array()
	for shell in 2:
		var base := verts.size()
		for i in rings + 1:
			for j in sides + 1:
				verts.append(Vector3.ZERO)
				uvs.append(Vector2(float(j) / sides, float(i) / rings))
				uv2.append(Vector2(shell, 0.0))
		for i in rings:
			for j in sides:
				var a := base + i * (sides + 1) + j
				var b := a + sides + 1
				idx.append_array([a, b, a + 1, a + 1, b, b + 1])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_TEX_UV2] = uv2
	arr[Mesh.ARRAY_INDEX] = idx
	_tube = ArrayMesh.new()
	_tube.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	_tube.custom_aabb = AABB(Vector3.ONE * -5000.0, Vector3.ONE * 10000.0)
	return _tube


func _ready() -> void:
	global_transform = Transform3D.IDENTITY


## Centre of the mantle the arms grow from: the small of her back.
func root_point() -> Vector3:
	var b: Basis = p.model.global_transform.basis
	if _first():
		return p.visual_position() + b * Vector3(0.0, -0.45, -0.9)     # first person: from below the view
	return p.visual_position() + b * Vector3(0.0, 0.05, 0.3)


## Seen through her own eyes: the arms come round from below and the sides into view.
func _first() -> bool:
	return p.get("view") != null and p.view.on


func _arm_root(a: Arm, centre: Vector3, b: Basis) -> Vector3:
	if _first():
		return centre + b * Vector3(a.side * (0.55 + 0.25 * absf(sin(a.ang))), cos(a.ang) * 0.2 - 0.1, 0.0)
	return centre + b * Vector3(sin(a.ang) * a.side * 0.24, cos(a.ang) * 0.2 - 0.02, 0.1)


func burst() -> void:
	var at: Vector3 = p.visual_position()
	var b: Basis = p.model.global_transform.basis
	_retracting = false
	_gone = false
	for i in N:
		var a: Arm = _arms[i]
		a.mode = FREE
		a.st = 0.0
		a.grow = 0.0
		a.delay = i * UNFURL_STEP
		a.snap = true
		var r := root_point()
		for k in NP:
			a.pts[k] = r
			a.off[k] = Vector3.ZERO
			a.ov[k] = Vector3.ZERO
	if is_instance_valid(world):
		WaterFx.ring(world, root_point() + b * Vector3(0, 0, 0.15), b * Vector3(0, 0, 1), 1.3, 0.3)
		var g: Dictionary = p.ray(at, at + Vector3.DOWN * 6.0)
		if not g.is_empty():
			WaterFx.ring(world, g.position, g.normal, 4.2, 0.55)
			WaterFx.ring(world, g.position, g.normal, 2.6, 0.45, 0.1)
	drops.burst(root_point(), Vector3.UP, 40, 9.0, 1.6, 0.17)


func latch(i: int, point: Vector3, n: Vector3, travel: float, power := 0.0) -> void:
	var a: Arm = _arms[i]
	if a.mode == OFF or a.mode == RETRACT:
		return
	a.power = power
	a.air = false
	a.mode = THROW
	a.st = 0.0
	a.snap = true
	a.tip_from = a.pts[NP - 1]
	a.anchor = point
	a.normal = n
	a.travel = maxf(travel, 0.03)
	# the pad lies on the surface pointing away from her
	var away: Vector3 = point - root_point()
	away -= n * away.dot(n)
	if away.length() < 0.05:
		away = n.cross(Vector3.RIGHT)
	a.lay = away.normalized()
	a.sucker_mat.set_shader_parameter("seed", randf() * 20.0)


## Nothing in reach to hold: the arm whips out along `dir` and comes back.
func lash(i: int, dir: Vector3, length: float) -> void:
	var a: Arm = _arms[i]
	if a.mode == OFF or a.mode == RETRACT:
		return
	a.power = 1.0
	a.air = true
	a.mode = THROW
	a.st = 0.0
	a.snap = true
	a.tip_from = a.pts[NP - 1]
	a.anchor = root_point() + dir * length
	a.normal = -dir
	a.lay = dir
	a.travel = 0.12


## Landing, or a leap: the idle arms slap the ground round her.
func slam(at: Vector3, n: Vector3, power := 1.0) -> void:
	for i in N:
		var a: Arm = _arms[i]
		if a.mode != FREE:
			continue
		for k in NP:
			a.ov[k] += (n * -13.0 + Vector3(randf_range(-1, 1), 0.0, randf_range(-1, 1)) * 3.0) * power * SF[k]
	_haul = maxf(_haul, power)
	if is_instance_valid(world):
		WaterFx.ring(world, at, n, 2.2 + 2.6 * power, 0.45)
		WaterFx.ring(world, at, n, 1.2 + 1.4 * power, 0.35, 0.07)
	drops.burst(at + n * 0.15, n, int(10 + 22 * power), 5.0 + 5.0 * power, 1.3, 0.13)


func let_go(i: int) -> void:
	var a: Arm = _arms[i]
	if a.mode == THROW or a.mode == HOLD or a.mode == GUARD:
		if a.mode == HOLD:
			drops.burst(a.anchor + a.normal * 0.1, a.normal, 5 + int(6 * a.power), 3.5, 0.9, 0.1)
			# peel: the pad comes off the surface tip last, with a flick
			for k in NP:
				a.ov[k] += (a.normal * 5.0 + Vector3.UP * 2.0) * SF[k] * SF[k]
			a.peel = 1.0
		a.mode = FREE
		a.st = 0.0
		a.snap = true


func guard(i: int, on: bool) -> void:
	var a: Arm = _arms[i]
	if on and (a.mode == FREE or a.mode == THROW or a.mode == HOLD):
		a.mode = GUARD
		a.st = 0.0
		a.snap = true
	elif not on and a.mode == GUARD:
		a.mode = FREE
		a.st = 0.0
		a.snap = true


## The planted arms haul her: taut, a pulse down each arm, a shudder through the free ones.
func pull(power := 1.0) -> void:
	_haul = maxf(_haul, power)


func retract() -> void:
	if _retracting:
		return
	_retracting = true
	for i in N:
		var a: Arm = _arms[i]
		if a.mode == OFF:
			continue
		a.mode = RETRACT
		a.st = -i * 0.03
		a.snap = true


func done() -> bool:
	return _gone


## Centre line of arm i for the "does it block" test: [root, tip]. Empty when hidden.
func segment(i: int) -> Array:
	var a: Arm = _arms[i]
	if a.mode == OFF or a.grow < 0.5:
		return []
	return [a.pts[0], a.pts[NP - 1]]


# ---------------------------------------------------------------- ideal shapes

## Fill a.ideal: a cubic Bezier p0..p3 for the first `upto` of the length, then a tail.
## tail 0: rolled into a spiral (`curl` rad per metre at its start, tighter toward the tip)
## tail 1: laid along the surface (a.lay / a.normal) from p3
func _shape(a: Arm, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, upto: float, tail: int,
		curl: float, nref: Vector3) -> void:
	var approx := (p0.distance_to(p3) + p0.distance_to(p1) + p1.distance_to(p2) + p2.distance_to(p3)) * 0.5
	var length := maxf(approx / maxf(upto, 0.05), 0.4)
	a.length = length
	var last := p3
	var dir := (p3 - p2).normalized()
	var axis := Vector3.ZERO
	var started := false
	for k in NP:
		var sf := SF[k]
		if sf <= upto:
			var t := sf / upto
			var u := 1.0 - t
			a.ideal[k] = u * u * u * p0 + 3.0 * u * u * t * p1 + 3.0 * u * t * t * p2 + t * t * t * p3
			continue
		var seg := (sf - maxf(SF[k - 1], upto)) * length
		if tail == 1:
			var x := (sf - upto) * length
			# flat on the surface, the very end lifting a little
			var lift := 0.05 + 0.12 * maxf(0.0, (sf - 0.95) / 0.05)
			a.ideal[k] = p3 + a.lay * x + a.normal * lift
			continue
		if not started:
			started = true
			axis = nref.cross(dir)
			if axis.length() < 0.05:
				axis = dir.cross(Vector3.UP)
			if axis.length() < 0.05:
				axis = dir.cross(Vector3.RIGHT)
			axis = axis.normalized() if axis.length() > 0.0001 else Vector3.RIGHT
		var tight := curl * (1.0 + 2.2 * (sf - upto) / maxf(1.0 - upto, 0.01))
		dir = dir.rotated(axis, minf(tight * seg, 1.3))
		last += dir * seg
		a.ideal[k] = last


func update(delta: float, look: Vector3, guard_centre: Vector3) -> void:
	var dt := clampf(delta, 0.0005, 0.04)
	_t += dt
	var centre := root_point()
	var mb: Basis = p.model.global_transform.basis
	var gright := look.cross(Vector3.UP)
	if gright.length() < 0.05:
		gright = mb.x
	gright = gright.normalized()
	var gup := gright.cross(look).normalized()
	var cam := get_viewport().get_camera_3d()
	var vel: Vector3 = p.velocity
	var acc := Vector3.ZERO
	if _have_vel:
		acc = ((vel - _prev_vel) / dt).limit_length(90.0)
	_prev_vel = vel
	_have_vel = true
	var fwd := move_dir
	var rgt := fwd.cross(Vector3.UP).normalized()
	_haul = maxf(0.0, _haul - dt * 3.2)
	var first := _first()
	var alive := 0
	var grown := 0.0
	for i in N:
		var a: Arm = _arms[i]
		if a.mode == OFF:
			a.tube.visible = false
			_sucker(a, dt, false)
			continue
		alive += 1
		a.st += dt
		a.delay -= dt
		if a.delay <= 0.0 and a.mode != RETRACT:
			a.grow = minf(1.0, a.grow + dt / UNFURL_TIME)
		grown = maxf(grown, a.grow)
		var root := _arm_root(a, centre, mb)
		# the way it leaves the mantle: out to its side and back, fanned round the ring
		var spoke := (mb * Vector3(sin(a.ang) * a.side, cos(a.ang) * 0.9, 0.55)).normalized()
		var w := Vector3(sin(_t * 1.3 + a.seed), sin(_t * 1.7 + a.seed * 1.7), sin(_t * 1.1 + a.seed * 0.6))
		var omega := 10.0
		var zeta := 0.5
		var want_tense := 0.0
		var want_pad := 0.0
		var flow_speed := 2.0
		var shake := 1.0
		var nref := a.n0

		match a.mode:
			FREE:
				# cocked: up and out, ahead of her when she is moving; the end rolled up
				var rest := spoke * 1.5 + Vector3.UP * (1.1 + 0.5 * a.fore) + mb * Vector3(a.side * 1.3, 0.0, -0.4 * a.fore)
				var ready := fwd * (1.3 + 1.5 * a.fore) + rgt * a.side * (2.6 + 0.7 * absf(a.fore)) + Vector3.UP * (0.7 + 0.5 * a.fore)
				# at speed: drawn in and coiled close round her, swept a little back (tight and to the
				# sides: never a wall of water between her and the camera, which is right behind)
				var back := fwd * -(0.45 + 0.25 * absf(a.fore)) + rgt * a.side * (1.05 + 0.35 * absf(a.fore)) \
						+ Vector3.UP * (-0.2 + 0.55 * a.fore)
				var tip := root + rest.lerp(ready, moving).lerp(back, trail) + w * lerpf(0.4, 0.25, trail)
				if first:
					tip += look * lerpf(2.6, 2.2, trail) + gright * a.side * 0.9 - Vector3.UP * 0.5
				var k1 := root + spoke * lerpf(1.1, 0.7, trail) + Vector3.UP * 0.5 * (1.0 - trail)
				var k2 := tip + Vector3.UP * 0.6 * (1.0 - trail) - (tip - root).normalized() * 0.8
				_shape(a, root, k1, k2, tip, lerpf(0.5, 0.64, moving) - 0.14 * trail - 0.12 * a.peel, 0, 1.9 + 1.2 * a.peel + 1.6 * trail, nref)
				a.length = lerpf(FREE_LEN, 2.9, trail)
				omega = 9.0
				zeta = 0.42
				a.peel = maxf(0.0, a.peel - dt * 2.2)
			THROW:
				var x := clampf(a.st / a.travel, 0.0, 1.0)
				var e := 1.0 - pow(1.0 - x, 2.0)
				var arc := 1.0 - 0.8 * a.power          # a thrown arm goes straight as a harpoon
				var lift := (a.normal * (1.1 * sin(PI * x)) + Vector3.UP * (0.5 * sin(PI * x))) * arc
				var tip := a.tip_from.lerp(a.anchor, e) + lift
				var chord := tip - root
				var length := chord.length()
				var k1 := root + spoke.lerp(chord / maxf(length, 0.01), 0.35).normalized() * clampf(length * 0.35, 0.6, 2.8) + Vector3.UP * 0.5
				var k2 := tip + a.normal * minf(length * 0.25, 1.8) - chord * 0.12
				# the bend runs out along the arm: straight behind it, still rolled up ahead of it
				_shape(a, root, k1, k2, tip, lerpf(0.55, 1.0, e), 0, 2.4, nref)
				omega = 30.0
				zeta = 0.8
				flow_speed = 22.0
				shake = 0.3
				if x >= 1.0 and a.air:
					# it found nothing: back it comes, with a flick
					a.mode = FREE
					a.st = 0.0
					a.snap = true
					a.peel = 1.0
					a.air = false
					a.power = 0.0
					drops.burst(a.pts[NP - 1], a.lay, 6, 5.0, 1.0, 0.1)
				elif x >= 1.0:
					a.mode = HOLD
					a.st = 0.0
					a.snap = true
					a.sucker_k = 0.0
					# it snaps taut: a wave cracks along it (harder for an arm that hauls)
					var crack := 1.0 + 2.2 * a.power
					for k in NP:
						a.ov[k] += (a.normal * 2.5 + Vector3(randf_range(-1, 1), randf_range(0, 1), randf_range(-1, 1)) * 1.5) * sin(PI * SF[k]) * crack
					var fs := _far(cam, a.anchor)
					if is_instance_valid(world):
						# suction: one ring slapped out, a smaller one drawn in after it
						WaterFx.ring(world, a.anchor, a.normal, (1.5 + 1.5 * a.power) * fs, 0.32)
						WaterFx.ring(world, a.anchor + a.lay * 0.4, a.normal, (0.8 + 0.6 * a.power) * fs, 0.3, 0.08)
						if a.power > 0.5:
							WaterFx.ring(world, a.anchor, a.normal, 4.2 * fs, 0.5, 0.05)
					drops.burst(a.anchor + a.normal * 0.1, a.normal, 8 + int(18 * a.power), (5.5 + 4.0 * a.power) * sqrt(fs), 0.9 + 0.3 * a.power, 0.12 * fs)
					if a.power > 0.5:
						_haul = 1.0
			HOLD:
				var chord := a.anchor - root
				var length := chord.length()
				var c := chord / maxf(length, 0.01)
				# up out of the back, over a knuckle, down onto the hold
				# (an arm that hauls is drawn tight: hardly any knuckle, straighter the harder it is wound)
				var slack := 1.0 - a.power * (0.72 + 0.2 * strain)
				var rise := clampf(length * 0.26, 0.5, 2.2) * slack
				var k1 := root + spoke.lerp(c, 0.3 + 0.55 * a.power).normalized() * clampf(length * 0.3, 0.6, 2.6 + 5.5 * a.power) + Vector3.UP * rise
				if a.power > 0.0:
					# it leaves over her shoulder, up and to its own side, so from the camera behind
					# her the rope is seen running all the way to its hold and not hidden by her
					var out := c.cross(Vector3.UP)
					if first:
						k1 += gright * a.side * 0.9 - Vector3.UP * rise
					elif out.length() > 0.1:
						k1 += (out.normalized() * a.side * 2.0 + Vector3.UP * 3.2) * a.power * clampf(length / 14.0, 0.25, 1.0) * (1.0 - 0.35 * strain)
					# and the hold itself beats: a ring turned toward the camera, so the place she is
					# being hauled to can be read at any distance
					a.beat -= dt
					if a.beat <= 0.0 and is_instance_valid(world) and cam != null:
						a.beat = 0.24
						var toc := (cam.global_position - a.anchor).normalized()
						WaterFx.ring(world, a.anchor + a.normal * 0.15, a.normal.lerp(toc, 0.75).normalized(), 1.5 * _far(cam, a.anchor), 0.3)
				var k2 := a.anchor + a.normal * clampf(length * 0.22, 0.4, 1.8) * maxf(slack, 0.45) - a.lay * clampf(length * 0.16, 0.3, 1.4)
				a.pad_from = maxf(PAD_FROM, 1.0 - 0.9 / maxf(length, 1.0))
				_shape(a, root, k1, k2, a.anchor, a.pad_from, 1, 0.0, nref)
				omega = 34.0 + 14.0 * a.power
				zeta = 0.75
				want_tense = 1.0
				want_pad = 1.0
				flow_speed = -5.0 - 14.0 * _haul       # the swellings run in toward her: it is hauling
				shake = 0.5
			GUARD:
				var ga := TAU * i / N + _t * 0.7
				var tip := guard_centre + (gright * cos(ga) + gup * sin(ga)) * 1.55
				var k1 := root + spoke * 1.0 + look * 0.4
				var k2 := tip - look * 0.9 + (tip - guard_centre) * 0.5
				_shape(a, root, k1, k2, tip, 0.8, 0, 2.6, (guard_centre - tip).normalized())
				omega = 22.0
				zeta = 0.7
				want_tense = 0.5
				shake = 0.4
			RETRACT:
				var x := clampf(a.st / RETRACT_TIME, 0.0, 1.0)
				var e := x * x * (3.0 - 2.0 * x)
				var tip := root + spoke * 1.2 + Vector3.UP * 0.8
				_shape(a, root, root + spoke * 0.8, tip + Vector3.UP * 0.4, tip, 0.35, 0, 3.4, nref)
				for k in NP:
					a.ideal[k] = a.ideal[k].lerp(root, e)
				a.grow = 1.0 - e
				omega = 20.0
				zeta = 0.8
				flow_speed = -30.0
				if x >= 1.0:
					a.mode = OFF
					a.tube.visible = false
					drops.burst(root, Vector3.UP, 3, 2.5, 1.2, 0.09)
					continue

		# unfurling: the chain grows out of the mantle
		if a.grow < 1.0 and a.mode != RETRACT:
			for k in NP:
				a.ideal[k] = root.lerp(a.ideal[k], a.grow)

		# springs: every point follows its ideal; only CHANGES of her motion shake the arm
		if a.snap:
			a.snap = false
			for k in NP:
				a.off[k] = a.pts[k] - a.ideal[k]
		omega = minf(omega, 0.9 / dt)          # stays stable at low frame rates
		var o2 := omega * omega
		var damp := 2.0 * zeta * omega
		var kick := acc * (-0.022 * shake)
		var held := a.mode == HOLD
		for k in range(1, NP):
			var sf := SF[k]
			var wgt := sf
			var om2 := o2
			if held:
				wgt = sin(PI * minf(sf / a.pad_from, 1.0))
				if sf > a.pad_from:
					# the pad is stuck down: no spring
					a.off[k] = a.off[k] * exp(-26.0 * dt)
					a.ov[k] = Vector3.ZERO
					a.pts[k] = a.ideal[k] + a.off[k]
					continue
			elif a.mode == FREE:
				om2 = o2 * (1.0 - 0.55 * sf)       # the end of a free arm is the loosest: it whips
			var o: Vector3 = a.off[k]
			var v: Vector3 = a.ov[k] + kick * wgt
			v += (-om2 * o - damp * v) * dt
			o += v * dt
			var lim := a.length * (0.12 + 0.5 * sf)
			if o.length_squared() > lim * lim:
				o = o.normalized() * lim
				v *= 0.6
			a.off[k] = o
			a.ov[k] = v
			a.pts[k] = a.ideal[k] + o
		a.pts[0] = root
		a.off[0] = Vector3.ZERO

		# a frame carried along the chain: "top" of the arm at each point (suckers opposite)
		var t0 := (a.pts[1] - a.pts[0]).normalized()
		var n := a.n0 - t0 * a.n0.dot(t0)
		if n.length() < 0.1:
			n = Vector3.UP - t0 * t0.y
			if n.length() < 0.1:
				n = mb.z
		n = n.normalized()
		a.n0 = n
		a.nrm[0] = n
		for k in range(1, NP):
			var tk := a.pts[mini(k + 1, NP - 1)] - a.pts[k - 1]
			var tl := tk.length()
			if tl > 0.0001:
				tk /= tl
				var nn := n - tk * n.dot(tk)
				if nn.length() > 0.05:
					n = nn.normalized()
			a.nrm[k] = n
		# keep the starting "top" drifting toward real up, so the arm never ends belly-up for long
		a.n0 = a.n0.lerp(Vector3.UP, minf(1.0, 2.0 * dt)).normalized()

		a.tense = lerpf(a.tense, want_tense, 1.0 - exp(-10.0 * dt))
		a.pad = lerpf(a.pad, want_pad, 1.0 - exp(-16.0 * dt))
		a.flow += dt * flow_speed
		var m := a.mat
		m.set_shader_parameter("pts", a.pts)
		m.set_shader_parameter("nrm", a.nrm)
		m.set_shader_parameter("len", a.length)
		m.set_shader_parameter("flow", a.flow)
		m.set_shader_parameter("tense", a.tense * (0.4 + 0.6 * maxf(_haul, strain * a.power)))
		m.set_shader_parameter("pad", a.pad)
		m.set_shader_parameter("bulge", 0.16 + 0.3 * a.tense * _haul)
		# an arm that hauls stays a thick rope of water right to the hold: it is what she steers by
		var hauling := a.power if (a.mode == HOLD or a.mode == THROW) else 0.0
		m.set_shader_parameter("thick", a.grow * maxf(clampf(sqrt(NOMINAL_LEN / maxf(a.length, 1.0)), 0.78, 1.12), hauling))
		m.set_shader_parameter("r_tip", lerpf(0.04, 0.2, hauling))
		a.tube.visible = a.grow > 0.01
		_sucker(a, dt, held)

		# beads shed along a working arm
		if a.length > 2.0 and a.mode != GUARD:
			a.drip += dt * (9.0 if a.mode == THROW else 2.0)
			while a.drip >= 1.0:
				a.drip -= 1.0
				var at: Vector3 = a.pts[randi_range(4, NP - 2)]
				drops.emit(at + Vector3(randf_range(-0.1, 0.1), -0.08, randf_range(-0.1, 0.1)),
					Vector3(randf_range(-0.8, 0.8), randf_range(-0.5, 1.2), randf_range(-0.8, 0.8)) + vel * 0.3,
					randf_range(0.05, 0.1), randf_range(0.35, 0.6), randf() * 0.5)
	if _retracting and alive == 0:
		_gone = true

	# the mantle: a bell of water the arms grow out of
	_mantle_k = move_toward(_mantle_k, 0.0 if (_retracting or alive == 0) else grown, dt * 4.0)
	_mantle.visible = _mantle_k > 0.01 and not first
	if _mantle.visible:
		var breathe := 1.0 + 0.05 * sin(_t * 3.1) + 0.1 * _haul
		var sc := Vector3(0.74, 0.66, 0.6) * _mantle_k * breathe
		_mantle.global_transform = Transform3D(mb.orthonormalized().scaled(sc), centre + mb * Vector3(0, 0, 0.08))
		_mantle_mat.set_shader_parameter("t", _t)
		_mantle_mat.next_pass.set_shader_parameter("t", _t)
	# the lens
	_lens_k = move_toward(_lens_k, 1.0 if (guard_on and not _retracting) else 0.0, dt * 5.0)
	_lens.visible = _lens_k > 0.01
	if _lens.visible:
		var e2 := 1.0 - pow(1.0 - _lens_k, 3.0)
		_lens.global_transform = Transform3D(Basis(gright, gup, -look).scaled(Vector3.ONE * 3.9), guard_centre)
		_lens_mat.set_shader_parameter("k", e2)
		_lens_mat.set_shader_parameter("t", _t)


func _far(cam: Camera3D, at: Vector3) -> float:
	if cam == null:
		return 1.0
	return clampf(cam.global_position.distance_to(at) / 16.0, 1.0, 2.2)


func _sucker(a: Arm, dt: float, on: bool) -> void:
	a.sucker_k = move_toward(a.sucker_k, 1.0 if on else 0.0, dt * (9.0 if on else 6.0))
	if a.sucker_k <= 0.0:
		a.sucker.visible = false
		return
	a.sucker.visible = true
	var k := a.sucker_k
	var s := k * (1.0 + 0.45 * sin(k * PI)) if on else k
	var size := (1.7 + 1.0 * a.power) * s * _far(get_viewport().get_camera_3d(), a.anchor)
	a.sucker.global_transform = Transform3D(Fx.basis_from_up(a.normal).scaled(Vector3.ONE * size), a.anchor + a.lay * 0.35 + a.normal * 0.04)

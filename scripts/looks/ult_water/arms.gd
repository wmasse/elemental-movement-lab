extends Node3D
## The look of the water ultimate: eight water arms growing out of the hero's upper back.
## scripts/ultimates/water.gd decides WHERE each arm holds on; this node only draws them:
## one bent tube per arm (arm.gdshader, two passes: body + ink), one sucker splat per arm,
## one shared droplet pool. No lights, no per-frame allocations worth mentioning.
##
##   setup(player)                     build everything
##   burst()                           the activation splash; arms then unfurl in a stagger
##   latch(i, point, normal, travel)   throw arm i at a surface point; it lands after `travel` s
##   let_go(i)                         arm i lets go and goes back to writhing free
##   guard(i, on)                      arm i joins / leaves the shield fan
##   retract()                         all arms draw back in; done() turns true when they are gone
##   update(delta, look, guard_centre) every rendered frame

const Fx = preload("res://scripts/fx.gd")
const WaterFx = preload("res://scripts/looks/water/water_fx.gd")
const Drops = preload("res://scripts/looks/water/drops.gd")
const DIR := "res://scripts/looks/ult_water/"

enum { OFF, FREE, THROW, HOLD, GUARD, RETRACT }

const N := 8
const UNFURL_STEP := 0.055        # s between one arm appearing and the next
const UNFURL_TIME := 0.35         # s for an arm to grow to full size
const RETRACT_TIME := 0.45
const FREE_REACH := 2.7           # m: how far a free arm hangs out from the back

var p
var drops
var world: Node
var _shader: Shader
var _arms: Array = []
var _t := 0.0
var _retracting := false
var _gone := false
var _lens: MeshInstance3D          # the guard: a water lens between the arm tips
var _lens_mat: ShaderMaterial
var _lens_k := 0.0
var guard_on := false


class Arm:
	var mode := 0
	var tube: MeshInstance3D
	var mats: Array = []
	var sucker: MeshInstance3D
	var sucker_mat: ShaderMaterial
	var sucker_k := 0.0
	var tip := Vector3.ZERO
	var tip_from := Vector3.ZERO
	var anchor := Vector3.ZERO
	var normal := Vector3.UP
	var travel := 0.1
	var st := 0.0                 # time in the current mode
	var grow := 0.0               # 0..1 unfurl
	var delay := 0.0
	var out := Vector3.UP         # where it leaves the back, in the hero's frame
	var free_dir := Vector3.UP    # where it idles, in the look frame
	var seed := 0.0
	var o := Vector3.ZERO         # spring offset of the outer control point
	var ov := Vector3.ZERO
	var prev_r := Vector3.ZERO
	var prev_rv := Vector3.ZERO
	var has_prev := 0
	var flow := 0.0
	var tense := 0.0
	var head := 0.0
	var quiver := 0.0
	var drip := 0.0


func setup(player) -> void:
	p = player
	top_level = true
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_shader = load(DIR + "arm.gdshader")
	drops = Drops.new()
	add_child(drops)
	world = p.get_parent()
	for i in N:
		var a := Arm.new()
		var body := ShaderMaterial.new()
		body.shader = _shader
		body.set_shader_parameter("outline", 0.0)
		var ink := ShaderMaterial.new()
		ink.shader = _shader
		ink.set_shader_parameter("outline", 1.0)
		body.next_pass = ink
		a.mats = [body, ink]
		a.tube = MeshInstance3D.new()
		a.tube.mesh = WaterFx.tube(40, 8)
		a.tube.material_override = body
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
		# Leave the back in a ring (hero frame: -Z is forward, so +Z is out of the back).
		var ang := TAU * (i + 0.5) / N
		a.out = Vector3(cos(ang), sin(ang) * 0.85 + 0.25, 0.45).normalized()
		# Idle fan: a crown spread wide to the sides and up, so the body stays in view between them.
		a.free_dir = Vector3(cos(ang) * 1.15, sin(ang) * 0.8 + 0.35, 0.1).normalized()
		a.seed = randf() * 30.0
		a.delay = i * UNFURL_STEP
		_arms.append(a)
	_lens_mat = ShaderMaterial.new()
	_lens_mat.shader = load(DIR + "shield.gdshader")
	_lens = MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2.ONE
	_lens.mesh = qm
	_lens.material_override = _lens_mat
	_lens.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_lens.visible = false
	add_child(_lens)


func _ready() -> void:
	global_transform = Transform3D.IDENTITY


## Where the arms grow from: between the shoulder blades.
func root_point() -> Vector3:
	var b: Basis = p.model.global_transform.basis
	return p.visual_position() + b * Vector3(0.0, 0.42, 0.2)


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
		a.tip = root_point()
		a.has_prev = 0
	if is_instance_valid(world):
		# a ring thrown out behind her back (facing the chase camera) and one on the ground
		WaterFx.ring(world, root_point() + b * Vector3(0, 0, 0.15), b * Vector3(0, 0, 1), 1.3, 0.3)
		var g: Dictionary = p.ray(at, at + Vector3.DOWN * 6.0)
		if not g.is_empty():
			WaterFx.ring(world, g.position, g.normal, 4.2, 0.55)
			WaterFx.ring(world, g.position, g.normal, 2.6, 0.45, 0.1)
	drops.burst(root_point(), Vector3.UP, 40, 9.0, 1.6, 0.17)


func latch(i: int, point: Vector3, n: Vector3, travel: float) -> void:
	var a: Arm = _arms[i]
	if a.mode == OFF or a.mode == RETRACT:
		return
	a.mode = THROW
	a.st = 0.0
	a.tip_from = a.tip
	a.anchor = point
	a.normal = n
	a.travel = maxf(travel, 0.03)
	a.sucker_mat.set_shader_parameter("seed", randf() * 20.0)


func let_go(i: int) -> void:
	var a: Arm = _arms[i]
	if a.mode == THROW or a.mode == HOLD or a.mode == GUARD:
		if a.mode == HOLD:
			drops.burst(a.anchor + a.normal * 0.1, a.normal, 4, 3.5, 0.9, 0.1)
			a.ov += (a.normal + Vector3.UP * 0.5) * 6.0
		a.mode = FREE
		a.st = 0.0


func guard(i: int, on: bool) -> void:
	var a: Arm = _arms[i]
	if on and (a.mode == FREE or a.mode == THROW or a.mode == HOLD):
		a.mode = GUARD
		a.st = 0.0
	elif not on and a.mode == GUARD:
		a.mode = FREE
		a.st = 0.0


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
		a.tip_from = a.tip


func done() -> bool:
	return _gone


## Centre line of arm i for the future "does it block" test: [root, tip]. Empty when hidden.
func segment(i: int) -> Array:
	var a: Arm = _arms[i]
	if a.mode == OFF or a.grow < 0.5:
		return []
	return [root_point(), a.tip]


func update(delta: float, look: Vector3, guard_centre: Vector3) -> void:
	var dt := clampf(delta, 0.0005, 0.05)
	_t += dt
	var root := root_point()
	var mb: Basis = p.model.global_transform.basis
	var flat := Vector3(look.x, 0, look.z)
	if flat.length() < 0.05:
		flat = mb * Vector3.FORWARD
	flat = flat.normalized()
	var lb := Basis(flat.cross(Vector3.UP).normalized(), Vector3.UP, -flat)   # look frame, -Z forward
	var gright := look.cross(Vector3.UP)
	if gright.length() < 0.05:
		gright = lb.x
	gright = gright.normalized()
	var gup := gright.cross(look).normalized()
	var cam := get_viewport().get_camera_3d()
	var vel: Vector3 = p.velocity
	var alive := 0
	for i in N:
		var a: Arm = _arms[i]
		if a.mode == OFF:
			a.tube.visible = false
			_sucker(a, dt, false)
			continue
		alive += 1
		a.st += dt
		if a.st < 0.0:
			pass
		a.delay -= dt
		if a.delay <= 0.0 and a.mode != RETRACT:
			a.grow = minf(1.0, a.grow + dt / UNFURL_TIME)

		var want_head := 0.0
		var want_tense := 0.0
		var wob := 0.12
		var flow_speed := 5.0
		match a.mode:
			FREE:
				# idle: slow figure-eights, each arm on its own clock, swept back a little by speed
				var w := Vector3(sin(_t * 1.3 + a.seed), sin(_t * 1.7 + a.seed * 1.7), sin(_t * 1.1 + a.seed * 0.6))
				var target := root + lb * a.free_dir * FREE_REACH + lb * w * 0.55 - vel * 0.012
				a.tip = a.tip.lerp(target, 1.0 - exp(-9.0 * dt))
				wob = 0.2
			THROW:
				var x := clampf(a.st / a.travel, 0.0, 1.0)
				a.tip = a.tip_from.lerp(a.anchor, 1.0 - pow(1.0 - x, 2.2))
				want_head = x
				wob = 0.25 * (1.0 - x) + 0.04
				flow_speed = 26.0
				if x >= 1.0:
					a.mode = HOLD
					a.st = 0.0
					a.quiver = 1.0
					a.sucker_k = 0.0
					a.ov += (a.normal + Vector3(randf_range(-1, 1), randf_range(-0.3, 0.8), randf_range(-1, 1))) * 4.0
					var fs := _far(cam, a.anchor)
					if is_instance_valid(world):
						WaterFx.ring(world, a.anchor, a.normal, 1.3 * fs, 0.34)
					drops.burst(a.anchor + a.normal * 0.1, a.normal, 7, 5.5 * sqrt(fs), 0.9, 0.11 * fs)
			HOLD:
				a.tip = a.anchor
				want_head = 1.0
				want_tense = 1.0
				wob = 0.03 + 0.18 * a.quiver * a.quiver
				flow_speed = -16.0          # water is drawn in toward the body: it is hauling
			GUARD:
				# shield fan: tips on a ring in front of her, slowly turning
				var ga := TAU * i / N + _t * 0.7
				var target := guard_centre + (gright * cos(ga) + gup * sin(ga)) * 1.55
				a.tip = a.tip.lerp(target, 1.0 - exp(-14.0 * dt))
				wob = 0.06
				want_tense = 0.5
			RETRACT:
				var x := clampf(a.st / RETRACT_TIME, 0.0, 1.0)
				var e := x * x * (3.0 - 2.0 * x)
				a.tip = a.tip_from.lerp(root, e)
				a.grow = 1.0 - e
				wob = 0.25
				flow_speed = -30.0
				if x >= 1.0:
					a.mode = OFF
					a.tube.visible = false
					drops.burst(root, Vector3.UP, 3, 2.5, 1.2, 0.09)
					continue
		a.head = lerpf(a.head, want_head, 1.0 - exp(-14.0 * dt))
		a.tense = lerpf(a.tense, want_tense, 1.0 - exp(-10.0 * dt))
		a.quiver = maxf(0.0, a.quiver - dt * 3.5)
		a.flow += dt * flow_speed

		var tip := root.lerp(a.tip, a.grow) if a.mode != RETRACT else a.tip
		var chord := tip - root
		var length := chord.length()
		var c := chord / maxf(length, 0.001)
		# Leaves the back along its own spoke and arcs round to the target (a limb, not a rope).
		var out_len := clampf(length * 0.34, 0.5, 2.6)
		if a.mode == GUARD:
			out_len = clampf(length * 0.5, 0.5, 1.6)
		var p1 := root + (mb * a.out).lerp(c, 0.25 + 0.4 * a.tense).normalized() * out_len
		# Arrives square on to the surface it grips; a free arm curls at the end instead.
		var r2 := tip - c * length * 0.3
		if a.mode == HOLD or a.mode == THROW:
			r2 = tip + a.normal * minf(length * 0.2, 1.6) - c * length * 0.12
		elif a.mode == GUARD:
			r2 = tip - look * 0.9 + (tip - guard_centre) * 0.5
		else:
			r2 += Vector3.UP * (0.3 * sin(_t * 2.1 + a.seed)) * minf(length, 2.0)
		r2 += Vector3.DOWN * length * 0.05 * (1.0 - a.tense)
		# spring on the outer control point: only CHANGES of motion shake the arm
		if a.has_prev >= 2:
			var rv := (r2 - a.prev_r) / dt
			a.ov -= (rv - a.prev_rv).limit_length(9.0) * 0.45
			a.prev_rv = rv
		elif a.has_prev >= 1:
			a.prev_rv = (r2 - a.prev_r) / dt
		a.prev_r = r2
		a.has_prev = mini(a.has_prev + 1, 2)
		var k := lerpf(40.0, 220.0, a.tense)
		var damp := lerpf(3.6, 14.0, a.tense)
		a.ov += (-k * a.o - damp * a.ov) * dt
		a.o = (a.o + a.ov * dt).limit_length(length * 0.25)
		var p2 := r2 + a.o
		if a.mode == HOLD and length > 3.0:
			# visual only: an arm bends round rock instead of cutting through it
			var mid := root + chord * 0.5
			var hit: Dictionary = p.ray(mid, p2 + (p2 - mid).normalized() * 0.6)
			if not hit.is_empty():
				p2 = hit.position + hit.normal * 0.7

		var ref := c.cross(Vector3.UP)
		if ref.length() < 0.05:
			ref = c.cross(Vector3.RIGHT)
		ref = ref.normalized()
		var approx := (length + root.distance_to(p1) + p1.distance_to(p2) + p2.distance_to(tip)) * 0.5
		for m: ShaderMaterial in a.mats:
			m.set_shader_parameter("p0", root)
			m.set_shader_parameter("p1", p1)
			m.set_shader_parameter("p2", p2)
			m.set_shader_parameter("p3", tip)
			m.set_shader_parameter("ref_dir", ref)
			m.set_shader_parameter("len", approx)
			m.set_shader_parameter("flow", a.flow)
			m.set_shader_parameter("wob_amp", wob * minf(1.0, length / 4.0))
			m.set_shader_parameter("wob_t", _t + a.seed)
			m.set_shader_parameter("thick", a.grow * (0.75 + 0.25 * minf(1.0, length / 3.0)))
			m.set_shader_parameter("head", a.head)
			m.set_shader_parameter("tense", a.tense)
		a.tube.visible = a.grow > 0.01
		_sucker(a, dt, a.mode == HOLD)

		# beads shed along a working arm
		if length > 2.0 and a.mode != GUARD:
			a.drip += dt * (10.0 if a.mode == THROW else 2.5)
			while a.drip >= 1.0:
				a.drip -= 1.0
				var t := randf_range(0.3, 0.97)
				var u := 1.0 - t
				var pos := u * u * u * root + 3.0 * u * u * t * p1 + 3.0 * u * t * t * p2 + t * t * t * tip
				drops.emit(pos + Vector3(randf_range(-0.1, 0.1), -0.08, randf_range(-0.1, 0.1)),
					Vector3(randf_range(-0.8, 0.8), randf_range(-0.5, 1.2), randf_range(-0.8, 0.8)) + vel * 0.3,
					randf_range(0.05, 0.1), randf_range(0.35, 0.6), randf() * 0.5)
	if _retracting and alive == 0:
		_gone = true
	# the lens
	_lens_k = move_toward(_lens_k, 1.0 if (guard_on and not _retracting) else 0.0, dt * 5.0)
	_lens.visible = _lens_k > 0.01
	if _lens.visible:
		var e := 1.0 - pow(1.0 - _lens_k, 3.0)
		_lens.global_transform = Transform3D(Basis(gright, gup, -look).scaled(Vector3.ONE * 3.9), guard_centre)
		_lens_mat.set_shader_parameter("k", e)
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
	var size := 1.5 * s * _far(get_viewport().get_camera_3d(), a.anchor)
	a.sucker.global_transform = Transform3D(Fx.basis_from_up(a.normal).scaled(Vector3.ONE * size), a.anchor + a.normal * 0.04)

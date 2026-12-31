extends MeshInstance3D
## Wake ribbons: two licks of water thrown out to the sides of a fast waterbender, like a bow wave.
## The points are carried along with most of the player's speed (anything simply left behind is past
## the chase camera in a fifth of a second), so the wake opens into a V the player can actually see.

const WaterFx = preload("res://scripts/looks/water/water_fx.gd")

const LIFE := 0.42
const STEP := 0.03
const GRAVITY := 7.0

var _im: ImmediateMesh
var _rib := [[], []]       # per side: Array of {pos, vel, age, w}
var _acc := 0.0


func _init() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	top_level = true
	_im = ImmediateMesh.new()
	mesh = _im
	material_override = WaterFx.material("wake")
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	extra_cull_margin = 1000.0


## `amount` 0..1 = how strong the wake is right now (0 = stop feeding it; what exists plays out).
func update(delta: float, centre: Vector3, vel: Vector3, amount: float) -> void:
	var dt := minf(delta, 0.05)
	for side in 2:
		var pts: Array = _rib[side]
		for pt in pts:
			pt.age += dt
			pt.vel.y -= GRAVITY * dt
			pt.vel *= 1.0 - 1.6 * dt       # water drags: it falls behind, never overtakes the body
			pt.pos += pt.vel * dt
		while not pts.is_empty() and pts[0].age > LIFE:
			pts.pop_front()
	var sp := vel.length()
	if amount > 0.02 and sp > 1.0:
		var fwd := vel / sp
		var out := fwd.cross(Vector3.UP)
		if out.length() < 0.1:
			out = Vector3.RIGHT
		out = out.normalized()
		var up := out.cross(fwd)
		_acc += dt
		var feed := _acc >= STEP
		if feed:
			_acc = 0.0
		for side in 2:
			var sgn := 1.0 if side == 0 else -1.0
			var pts: Array = _rib[side]
			var src := centre + out * sgn * 0.42 + up * -0.15
			var v := vel * 0.9 + out * sgn * lerpf(2.4, 4.6, amount) + up * lerpf(1.0, 2.2, amount)
			if pts.is_empty() or not pts[-1].head:
				# a new strip: its first point does not join whatever was left from before
				pts.append({"pos": src, "vel": v, "age": 0.0, "w": amount, "head": false, "start": true})
				pts.append({"pos": src, "vel": v, "age": 0.0, "w": amount, "head": true, "start": false})
			elif feed:
				pts[-1].head = false
				pts.append({"pos": src, "vel": v, "age": 0.0, "w": amount, "head": true, "start": false})
			# the newest point rides on the body so the ribbon never detaches from it
			var head: Dictionary = pts[-1]
			head.pos = src
			head.vel = v
			head.age = 0.0
			head.w = amount
	else:
		for side in 2:
			var pts: Array = _rib[side]
			if not pts.is_empty():
				pts[-1].head = false
	_build()


func clear() -> void:
	_rib = [[], []]
	_im.clear_surfaces()


func _build() -> void:
	_im.clear_surfaces()
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var cpos := cam.global_position
	var began := false
	for side in 2:
		var pts: Array = _rib[side]
		var n := pts.size()
		if n < 2:
			continue
		var dist := 0.0
		var pl := Vector3.ZERO
		var pr := Vector3.ZERO
		var pa := 0.0
		var pd := 0.0
		for i in range(n - 1, -1, -1):          # from the body back along the ribbon
			var pos: Vector3 = pts[i].pos
			var a: Vector3 = pts[mini(i + 1, n - 1)].pos
			var b: Vector3 = pts[maxi(i - 1, 0)].pos
			var s := (b - a).cross(cpos - pos)
			if s.length_squared() < 0.000001:
				s = Vector3.UP
			var age: float = clampf(pts[i].age / LIFE, 0.0, 1.0)
			s = s.normalized() * (0.1 + 0.1 * float(pts[i].w)) * (0.55 + 0.75 * age)
			var l := pos - s
			var r := pos + s
			if i < n - 1:
				dist += pos.distance_to(pts[i + 1].pos)
				if not pts[i + 1].start:
					if not began:
						_im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
						began = true
					var u0 := Vector2(pd, float(side))
					var u1 := Vector2(dist, float(side))
					_v(pl, Vector2(pa, 0.0), u0)
					_v(pr, Vector2(pa, 1.0), u0)
					_v(l, Vector2(age, 0.0), u1)
					_v(pr, Vector2(pa, 1.0), u0)
					_v(r, Vector2(age, 1.0), u1)
					_v(l, Vector2(age, 0.0), u1)
			pl = l
			pr = r
			pa = age
			pd = dist
	if began:
		_im.surface_end()


func _v(pos: Vector3, uv: Vector2, uv2: Vector2) -> void:
	_im.surface_set_uv(uv)
	_im.surface_set_uv2(uv2)
	_im.surface_add_vertex(pos)

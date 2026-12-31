extends CharacterBody3D
## Third-person character with momentum-preserving movement.
## Each element is a separate kit in scripts/elements/ that plugs into this body.

const Fx = preload("res://scripts/fx.gd")
const NetHook = preload("res://scripts/net/hook.gd")   # multiplayer bridge; does nothing in solo play
const ELEMENT_SCRIPTS := {
	"earth": preload("res://scripts/elements/earth.gd"),
	"ice": preload("res://scripts/elements/ice.gd"),
	"air": preload("res://scripts/elements/air.gd"),
	"fire": preload("res://scripts/elements/fire.gd"),
	"water": preload("res://scripts/elements/water.gd"),
}
const ORDER := ["earth", "ice", "air", "fire", "water"]
const HALF_HEIGHT := 0.9

# ---- base movement tuning (change these to change the feel) ----
var gravity := 26.0
var run_speed := 9.0
var jump_speed := 9.5
var ground_accel := 10.0
var ground_friction := 7.0
var air_accel := 2.0
var slide_friction := 0.25
var slide_boost := 4.0
var ice_speed := 20.0
var ice_accel := 1.0
var ice_friction := 0.45
var ice_carve := 5.0  # how fast your skating direction turns toward your input, keeping speed
var earth_speed := 15.0  # running on built earth (ramps, pillars) is faster than bare ground
var mouse_sens := 0.0025

# ---- built-ground safety (a built piece must never bury, squash or shove you) ----
var terminal_speed := 90.0   # nothing may move the body faster than this (m/s); a 130 m fall reaches ~80
var build_carry_max := 1.2   # a piece growing under you lifts you with it when the lift is at most this (m)
var build_skin := 0.12       # how deep a piece may overlap the body before it counts as "inside" (m)
var rescue_ticks := 3        # ticks below the terrain / inside rock before you are popped back out

# ---- energy ----
var max_energy := 130.0
var energy := 130.0
var energy_regen := 32.0
var regen_wait := 0.0
var infinite_energy := false

# ---- state ----
var structures_root: Node3D
var el
var el_name := ""
var wish_dir := Vector3.ZERO
var air_time := 0.0
var coyote := 0.0
var jump_buffer := 0.0
var sliding := false
var slide_cd := 0.0
var no_friction := 0.0  # kits set this after a boost so the ground does not eat the speed
var surface := "ground"
var yaw := 0.0
var pitch := -0.25
var spawn := Vector3(0, 2, 0)
var last_real := Vector3.ZERO
var recent_up: Array[float] = []  # upward speed over the last few ticks, for ramp launches
var under_ticks := 0              # consecutive ticks spent below the terrain or inside rock
var rescues := 0                  # times the safety net had to act (for tests)
var _probe_shape: CapsuleShape3D  # slightly shrunk body shape for overlap tests

var pivot: Node3D
var arm: SpringArm3D
var cam: Camera3D
var model: Node3D
var body_mat: StandardMaterial3D
var placeholder: Node3D   # capsule stand-in, hidden when an element has a real character
var character: Node3D     # res://scripts/characters/<element>_character.gd, if it exists
var dev_mode := false     # set by main for automated runs: do not grab the mouse

# ---- multiplayer (scripts/net/) ----
var remote := false       # this body is another player's copy: no input, camera, HUD or physics
var puppet                # scripts/net/puppet.gd node that drives a remote copy
var remote_anim := {}     # replicated anim_state() values of a remote copy

# ---- ultimates + pickup buffs (scripts/ultimates/ult_system.gd; null when that file is absent) ----
var ult


func _ready() -> void:
	collision_layer = 0 if remote else 2
	collision_mask = 1
	floor_snap_length = 0.4
	floor_max_angle = deg_to_rad(60.0)
	floor_stop_on_slope = false
	floor_constant_speed = false
	spawn = position

	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.4
	cap.height = HALF_HEIGHT * 2.0
	cs.shape = cap
	add_child(cs)

	# Placeholder body: capsule plus a visor so you can see which way it faces.
	model = Node3D.new()
	add_child(model)
	var mi := MeshInstance3D.new()
	var cm := CapsuleMesh.new()
	cm.radius = 0.4
	cm.height = HALF_HEIGHT * 2.0
	mi.mesh = cm
	body_mat = StandardMaterial3D.new()
	mi.material_override = body_mat
	placeholder = Node3D.new()
	model.add_child(placeholder)
	placeholder.add_child(mi)
	var visor := MeshInstance3D.new()
	var vm := BoxMesh.new()
	vm.size = Vector3(0.5, 0.18, 0.2)
	visor.mesh = vm
	visor.position = Vector3(0, 0.5, -0.35)
	visor.material_override = Fx.mat(Color(0.08, 0.08, 0.1))
	placeholder.add_child(visor)

	# Camera rig lives outside the body's transform and follows it smoothly.
	pivot = Node3D.new()
	pivot.top_level = true
	pivot.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(pivot)
	arm = SpringArm3D.new()
	arm.spring_length = 5.5
	arm.position = Vector3(0.7, 0.3, 0)
	arm.collision_mask = 1
	var probe := SphereShape3D.new()
	probe.radius = 0.25
	arm.shape = probe
	arm.add_excluded_object(get_rid())
	pivot.add_child(arm)
	cam = Camera3D.new()
	cam.fov = 78.0
	cam.far = 800.0
	arm.add_child(cam)
	if remote:
		pivot.process_mode = Node.PROCESS_MODE_DISABLED
	else:
		cam.make_current()

	set_element("earth")
	# Ultimates and pickups hook: one child node, local player only. Guarded: without the
	# file nothing changes, and it does nothing until the ult key is pressed or a pickup is touched.
	if not remote and ResourceLoader.exists("res://scripts/ultimates/ult_system.gd"):
		ult = load("res://scripts/ultimates/ult_system.gd").new()
		ult.name = "Ult"
		ult.p = self
		add_child(ult)
	if not dev_mode and not remote:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func set_element(n: String) -> void:
	if el:
		el.exit()
	el_name = n
	el = ELEMENT_SCRIPTS[n].new()
	el.p = self
	el.enter()
	body_mat.albedo_color = Fx.COLORS[n]
	# Each element can have its own character: a Node3D script with
	#   func setup(player) -> void                       build the visuals as children
	#   func animate(delta: float, state: Dictionary)    called every rendered frame
	#   func hand_position() -> Vector3                  (optional) world point abilities come from
	# Its local origin is the capsule centre: feet at y = -0.9, facing -Z.
	if character:
		character.queue_free()
		character = null
	var cpath := "res://scripts/characters/%s_character.gd" % n
	if ResourceLoader.exists(cpath):
		character = load(cpath).new()
		model.add_child(character)
		character.setup(self)
	placeholder.visible = character == null


func _unhandled_input(e: InputEvent) -> void:
	if remote:
		return
	if e is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		yaw -= e.relative.x * mouse_sens
		pitch = clampf(pitch - e.relative.y * mouse_sens, -1.45, 1.3)
	elif e is InputEventKey and e.pressed and e.keycode == KEY_ESCAPE:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif e is InputEventMouseButton and e.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _process(delta: float) -> void:
	if remote:
		if puppet:
			puppet.frame(delta)
		return
	pivot.global_position = visual_position() + Vector3(0, 0.7, 0)
	pivot.rotation = Vector3(pitch, yaw, 0)
	var target_fov := 78.0 + clampf(velocity.length() / 35.0, 0.0, 1.0) * 22.0
	cam.fov = lerpf(cam.fov, target_fov, minf(1.0, 6.0 * delta))
	el.frame(delta)
	if character:
		character.animate(delta, anim_state())


func _physics_process(delta: float) -> void:
	if remote:
		return
	_hotkeys()
	var on_floor := is_on_floor()

	var iv := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if iv.length() > 0.01:
		wish_dir = (Basis(Vector3.UP, yaw) * Vector3(iv.x, 0, iv.y)).normalized()
	else:
		wish_dir = Vector3.ZERO

	if on_floor:
		air_time = 0.0
		coyote = 0.12
	else:
		air_time += delta
		coyote -= delta
	jump_buffer -= delta
	slide_cd -= delta
	no_friction -= delta
	var jump_pressed := Input.is_action_just_pressed("jump")
	if jump_pressed:
		jump_buffer = 0.12

	var hv := Vector3(velocity.x, 0, velocity.z)
	if on_floor:
		if velocity.y < 0.0:
			velocity.y = 0.0
		_update_surface()
		var want_slide := Input.is_action_pressed("slide") and hv.length() > 4.0
		if want_slide and not sliding and slide_cd <= 0.0 and hv.length() < 16.0:
			hv += hv.normalized() * slide_boost
			slide_cd = 1.0
		sliding = want_slide

		var fr := ground_friction
		var ac := ground_accel
		var mx := run_speed
		var slope := false
		if sliding:
			fr = slide_friction
			ac = 1.0
			slope = true
		elif surface == "ice":
			fr = ice_friction
			ac = ice_accel
			mx = ice_speed
			slope = true
		elif surface == "earth":
			mx = earth_speed
		elif surface == "water":
			fr = 2.0
			ac = 5.0
			mx = 12.0
		if no_friction > 0.0:
			fr = minf(fr, 0.3)
		hv = _friction(hv, fr, delta)
		hv = _accelerate(hv, wish_dir, mx, ac, delta)
		if surface == "ice" and not sliding and wish_dir != Vector3.ZERO:
			hv = hv.lerp(wish_dir * hv.length(), minf(1.0, ice_carve * delta))
		if slope:
			# Gravity pulls you along slopes when sliding or skating.
			var n := get_floor_normal()
			var down := Vector3.DOWN - n * Vector3.DOWN.dot(n)
			hv += Vector3(down.x, 0, down.z) * gravity * delta
	else:
		sliding = false
		velocity.y -= gravity * el.gravity_scale() * delta
		hv = _accelerate(hv, wish_dir, run_speed, air_accel, delta)
	velocity.x = hv.x
	velocity.z = hv.z

	if jump_buffer > 0.0:
		if coyote > 0.0:
			velocity.y = maxf(velocity.y, jump_speed)
			jump_buffer = 0.0
			coyote = 0.0
			sliding = false
		elif jump_pressed and el.air_jump():
			jump_buffer = 0.0

	el.since_cast += delta
	el.physics(delta)

	# Built ground must never bury, squash or shove the body (see "built-ground safety" below).
	_resolve_builds()
	if velocity.length() > terminal_speed:
		velocity = velocity.normalized() * terminal_speed
	var pre := velocity
	var pos_before := global_position
	move_and_slide()
	_safety_net(pos_before)
	var now_floor := is_on_floor()
	if on_floor and not now_floor and velocity.y <= 0.5:
		# Ran off the lip of a ramp: keep the upward speed the slope gave us.
		var ry := maxf(get_real_velocity().y, last_real.y)
		for u in recent_up:
			ry = maxf(ry, u)
		if ry > 1.0:
			velocity.y = ry
	last_real = get_real_velocity()
	recent_up.append(last_real.y if now_floor else 0.0)
	if recent_up.size() > 5:
		recent_up.pop_front()
	if not on_floor and now_floor:
		el.on_land(pre)

	regen_wait -= delta
	if regen_wait <= 0.0 and el.can_regen():
		energy = minf(max_energy, energy + energy_regen * delta)

	var flat := Vector3(velocity.x, 0, velocity.z)
	if flat.length() > 1.0:
		model.rotation.y = lerp_angle(model.rotation.y, atan2(-flat.x, -flat.z), minf(1.0, 12.0 * delta))

	if global_position.y < -40.0:
		respawn()


func _hotkeys() -> void:
	for i in ORDER.size():
		if Input.is_action_just_pressed("el_%d" % (i + 1)) and ORDER[i] != el_name:
			set_element(ORDER[i])
	if Input.is_action_just_pressed("toggle_energy"):
		infinite_energy = not infinite_energy
	if Input.is_action_just_pressed("respawn"):
		respawn()
	if Input.is_action_just_pressed("clear_builds") and structures_root:
		Fx.clear_builds(structures_root)


func _update_surface() -> void:
	surface = "ground"
	var res := ray(global_position, global_position + Vector3.DOWN * (HALF_HEIGHT + 0.4))
	if res.is_empty():
		return
	var col = res.collider
	if col.is_in_group("ice"):
		surface = "ice"
	elif col.is_in_group("water"):
		surface = "water"
	elif col.is_in_group("earth"):
		surface = "earth"


func _friction(v: Vector3, fr: float, delta: float) -> Vector3:
	var sp := v.length()
	if sp < 0.01:
		return Vector3.ZERO
	var drop := maxf(sp, 3.0) * fr * delta
	return v * (maxf(sp - drop, 0.0) / sp)


## Quake-style acceleration: never slows you down for already being fast,
## which is what lets speed from abilities carry.
func _accelerate(v: Vector3, wish: Vector3, wish_speed: float, accel: float, delta: float) -> Vector3:
	if wish == Vector3.ZERO:
		return v
	var add := wish_speed - v.dot(wish)
	if add <= 0.0:
		return v
	return v + wish * minf(accel * wish_speed * delta, add)


# ---------------------------------------------------------------- helpers for element kits

func respawn() -> void:
	end_abilities()
	global_position = spawn
	velocity = Vector3.ZERO
	reset_physics_interpolation()


## Drop whatever the kit is in the middle of (a rope, a burn, a slam, a path, a glide) and
## clear the body's own carried state. Call before moving the body somewhere else by hand.
func end_abilities() -> void:
	if el != null and not remote:
		el.exit()
		el.enter()
	sliding = false
	no_friction = 0.0
	jump_buffer = 0.0
	coyote = 0.0
	under_ticks = 0
	recent_up.clear()
	last_real = Vector3.ZERO
	for b in get_collision_exceptions():
		remove_collision_exception_with(b)


## Everything a character needs to pose itself this frame.
func anim_state() -> Dictionary:
	var st: Dictionary = el.vis()
	st["element"] = el_name
	st["velocity"] = velocity
	st["on_floor"] = is_on_floor()
	st["sliding"] = sliding
	st["surface"] = surface
	st["air_time"] = air_time
	st["wish_dir"] = wish_dir
	st["aim"] = cam_forward()
	st["energy"] = energy / max_energy
	if ult:
		ult.add_state(st)   # ultimates hook: adds "ult", "ult_t", "ult_left" (+ per-ult keys)
	if remote:
		st.merge(remote_anim, true)
	return st


## Kits report one-shot ability effects here so other players see them (scripts/net/).
func fx_event(what: String, args: Array = []) -> void:
	if not remote:
		NetHook.fx(self, what, args)


## World point that abilities should visually come from.
func hand_position() -> Vector3:
	if character and character.has_method("hand_position"):
		return character.hand_position()
	return visual_position() + Vector3.UP * 0.4


func feet() -> Vector3:
	return global_position - Vector3(0, HALF_HEIGHT, 0)


func visual_position() -> Vector3:
	return get_global_transform_interpolated().origin


func cam_forward() -> Vector3:
	return (Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch) * Vector3.FORWARD).normalized()


func flat_forward() -> Vector3:
	return Basis(Vector3.UP, yaw) * Vector3.FORWARD


func hv() -> Vector3:
	return Vector3(velocity.x, 0, velocity.z)


func set_hv(v: Vector3) -> void:
	velocity.x = v.x
	velocity.z = v.z


func ray(a: Vector3, b: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(a, b, 1)
	q.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(q)


## Ray from the crosshair, starting level with the player, out to `dist` metres.
func aim_ray(dist: float) -> Dictionary:
	var fwd := cam_forward()
	var start: Vector3 = cam.global_position + fwd * arm.get_hit_length()
	return ray(start, start + fwd * dist)


func spend(amount: float) -> bool:
	if infinite_energy:
		return true
	if energy < amount:
		return false
	energy -= amount
	regen_wait = 0.7
	return true


## Continuous drain; pass rate * delta. False when the tank is empty.
func drain(amount: float) -> bool:
	if infinite_energy:
		return true
	if energy <= 0.0:
		return false
	energy = maxf(0.0, energy - amount)
	regen_wait = 0.7
	return true


func launch(v: Vector3) -> void:
	if v.y > 0.0:
		velocity.y = maxf(velocity.y, 0.0)
	velocity += v


func apply_lift(delta: float) -> void:
	velocity.y = move_toward(velocity.y, 15.0, 70.0 * delta)


# ---------------------------------------------------------------- built-ground safety
#
# Built pieces (earth pillars and ramps that rise out of the ground, ice boards and walls that
# appear around you, anyone else's builds online) are static bodies that can appear or move INTO
# the player. Left to the physics engine, the body is then pushed out along the shortest way,
# which can be sideways through a wall or down through the terrain. So before the body moves
# each tick, every built box that overlaps it is dealt with here, in this order:
#   1. growing under you: you are carried up on top of it (small lifts only);
#   2. otherwise you are put at the nearest free spot: on top, or out of one of its sides
#      (never downward);
#   3. if there is no free spot at all, the piece would trap you, so it crumbles.
# After the body has moved, _safety_net() checks that it did not end up through a world surface.

func _probe() -> CapsuleShape3D:
	if _probe_shape == null:
		_probe_shape = CapsuleShape3D.new()
		_probe_shape.radius = 0.4 - build_skin
		_probe_shape.height = HALF_HEIGHT * 2.0 - build_skin * 2.0
	return _probe_shape


## Bodies overlapping the (shrunk) player shape if it stood at `pos`.
func _overlaps(pos: Vector3) -> Array:
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = _probe()
	q.transform = Transform3D(Basis.IDENTITY, pos)
	q.collision_mask = 1
	q.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_shape(q, 6)


func _is_free(pos: Vector3, ignore: Array) -> bool:
	for h in _overlaps(pos):
		if not ignore.has(h.collider):
			return false
	return true


func _resolve_builds() -> void:
	var hits := _overlaps(global_position)
	if hits.is_empty():
		return
	var excepted := get_collision_exceptions()
	for h in hits:
		var s = h.collider
		if s == null or not is_instance_valid(s) or not s.is_in_group("structure"):
			continue
		if s.get("dying") or excepted.has(s):
			continue
		var sz = s.get("size")
		if not (sz is Vector3) or not (s.get_child(0) is CollisionShape3D) \
				or not (s.get_child(0).shape is BoxShape3D):
			continue   # rinks and puddles are flat discs: nothing to be inside of
		_leave_box(s, sz, excepted)


## Put the body at the nearest free spot outside the built box `s`, or crumble the box.
func _leave_box(s: Node3D, sz: Vector3, excepted: Array) -> void:
	var xf: Transform3D = s.global_transform
	var inv := xf.affine_inverse()
	var pos := global_position
	var ignore: Array = excepted.duplicate()
	# Candidate 1: straight up onto the box.
	var top := _box_top(inv, xf, sz, pos)
	var up_pos := Vector3(pos.x, top + HALF_HEIGHT + 0.02, pos.z)
	var lift := up_pos.y - pos.y
	if lift <= 0.0:
		return
	if lift <= build_carry_max and _is_free(up_pos, ignore):
		_place(up_pos)
		return
	# Candidates 2..5: out of the nearest side, horizontally.
	var l: Vector3 = inv * pos
	var best := Vector3.ZERO
	var best_d := INF
	for ax in [0, 2]:
		var axis: Vector3 = xf.basis[ax]
		var flat := Vector3(axis.x, 0, axis.z)
		if flat.length() < 0.3:
			continue   # this side of the box faces up or down, not sideways
		flat = flat.normalized()
		for sgn in [1.0, -1.0]:
			var d: float = (sz[ax] * 0.5 - sgn * l[ax]) / maxf(absf(axis.dot(flat)), 0.3) + 0.45
			if d < best_d and d < 6.0:
				var cand: Vector3 = pos + flat * sgn * d
				if _is_free(cand, ignore):
					best_d = d
					best = cand
	if best_d < INF and (best_d <= lift or not _is_free(up_pos, ignore)):
		_place(best)
	elif _is_free(up_pos, ignore):
		_place(up_pos)
	elif s.has_method("destroy"):
		# Nowhere to go: this piece would trap the body, so it breaks instead.
		s.destroy(false)


## World height of the top of an oriented box straight above/below `pos`.
func _box_top(inv: Transform3D, xf: Transform3D, sz: Vector3, pos: Vector3) -> float:
	var start_y: float = xf.origin.y + sz.length()
	var o: Vector3 = inv * Vector3(pos.x, start_y, pos.z)
	var d: Vector3 = inv.basis * Vector3.DOWN
	var t0 := 0.0
	var t1 := INF
	for i in 3:
		var h: float = sz[i] * 0.5
		if absf(d[i]) < 0.00001:
			if absf(o[i]) > h:
				return pos.y - 100.0   # this column misses the box
		else:
			var a: float = (-h - o[i]) / d[i]
			var b: float = (h - o[i]) / d[i]
			t0 = maxf(t0, minf(a, b))
			t1 = minf(t1, maxf(a, b))
	if t0 > t1:
		return pos.y - 100.0
	return start_y - t0


func _place(pos: Vector3) -> void:
	global_position = pos
	velocity.y = maxf(velocity.y, 0.0)
	rescues += 1


## Last resort, after the body has moved: it must not have been pushed through a world surface,
## and must not sit below the terrain or inside rock. Horizontal speed is always kept.
func _safety_net(pos_before: Vector3) -> void:
	var space := get_world_3d().direct_space_state
	var pos := global_position
	# 1. Crossed a surface of the map this tick (only a shove can do that): undo the move.
	if pos.distance_squared_to(pos_before) > 0.0001:
		var q := PhysicsRayQueryParameters3D.create(pos_before, pos, 1)
		q.exclude = [get_rid()]
		q.hit_back_faces = false
		var hit := space.intersect_ray(q)
		if not hit.is_empty() and not hit.collider.is_in_group("structure"):
			global_position = pos_before
			pos = pos_before
			rescues += 1
	# 2. The first surface straight above us is one seen from behind: we are under the ground
	#    or inside rock. Give it a few ticks, then pop out on top of that surface.
	var up := PhysicsRayQueryParameters3D.create(pos, pos + Vector3.UP * 400.0, 1)
	up.exclude = [get_rid()]
	var back := space.intersect_ray(up)
	if back.is_empty() or back.collider.is_in_group("structure"):
		under_ticks = 0
		return
	up.hit_back_faces = false
	var front := space.intersect_ray(up)
	if not front.is_empty() and front.position.y <= back.position.y + 0.05:
		under_ticks = 0   # an ordinary ceiling: an arch, an overhang, a canyon chockstone
		return
	under_ticks += 1
	if under_ticks < rescue_ticks:
		return
	var out: Vector3 = back.position
	for i in 4:
		# keep climbing while the spot above that surface is itself under another one
		up.from = out + Vector3.UP * 0.1
		up.hit_back_faces = true
		var b2 := space.intersect_ray(up)
		if b2.is_empty() or b2.collider.is_in_group("structure"):
			break
		up.hit_back_faces = false
		var f2 := space.intersect_ray(up)
		if not f2.is_empty() and f2.position.y <= b2.position.y + 0.05:
			break
		out = b2.position
	global_position = out + Vector3.UP * (HALF_HEIGHT + 0.1)
	velocity.y = maxf(velocity.y, 0.0)
	under_ticks = 0
	rescues += 1
	reset_physics_interpolation()

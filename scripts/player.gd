extends CharacterBody3D
## Third-person character with momentum-preserving movement.
## Each element is a separate kit in scripts/elements/ that plugs into this body.

const Fx = preload("res://scripts/fx.gd")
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

var pivot: Node3D
var arm: SpringArm3D
var cam: Camera3D
var model: Node3D
var body_mat: StandardMaterial3D
var placeholder: Node3D   # capsule stand-in, hidden when an element has a real character
var character: Node3D     # res://scripts/characters/<element>_character.gd, if it exists
var dev_mode := false     # set by main for automated runs: do not grab the mouse


func _ready() -> void:
	collision_layer = 2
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
	cam.make_current()

	set_element("earth")
	if not dev_mode:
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
	if e is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		yaw -= e.relative.x * mouse_sens
		pitch = clampf(pitch - e.relative.y * mouse_sens, -1.45, 1.3)
	elif e is InputEventKey and e.pressed and e.keycode == KEY_ESCAPE:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif e is InputEventMouseButton and e.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _process(delta: float) -> void:
	pivot.global_position = visual_position() + Vector3(0, 0.7, 0)
	pivot.rotation = Vector3(pitch, yaw, 0)
	var target_fov := 78.0 + clampf(velocity.length() / 35.0, 0.0, 1.0) * 22.0
	cam.fov = lerpf(cam.fov, target_fov, minf(1.0, 6.0 * delta))
	el.frame(delta)
	if character:
		character.animate(delta, anim_state())


func _physics_process(delta: float) -> void:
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

	var pre := velocity
	move_and_slide()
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
		for c in structures_root.get_children():
			c.queue_free()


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
	global_position = spawn
	velocity = Vector3.ZERO
	reset_physics_interpolation()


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
	return st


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

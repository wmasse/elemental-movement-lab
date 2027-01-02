extends CharacterBody3D
## Third-person character with momentum-preserving movement.
## Each element is a separate kit in scripts/elements/ that plugs into this body.

const Fx = preload("res://scripts/fx.gd")
const Worn = preload("res://scripts/skins/worn.gd")      # whose skin the effects wear
const NetHook = preload("res://scripts/net/hook.gd")   # multiplayer bridge; does nothing in solo play
const ELEMENT_SCRIPTS := {
	"earth": preload("res://scripts/elements/earth.gd"),
	"ice": preload("res://scripts/elements/ice.gd"),
	"air": preload("res://scripts/elements/air.gd"),
	"fire": preload("res://scripts/elements/fire.gd"),
	"water": preload("res://scripts/elements/water.gd"),
}
const ORDER := ["earth", "ice", "air", "fire", "water"]

## Sound hook (scripts/audio/): every one-shot ability effect of this body, local or remote.
signal fx_fired(what: String, args: Array)
const HALF_HEIGHT := 0.9

# ---- base movement tuning (change these to change the feel) ----
var gravity := 26.0
var run_speed := 11.0
var jump_speed := 10.5
var ground_accel := 18.0  # tuned for Inkshot: a strafe answers at once
var ground_friction := 7.0
var air_accel := 4.0
var slide_friction := 0.2
var slide_boost := 6.0
var ice_speed := 24.0
var ice_accel := 1.6
var ice_friction := 0.45
var ice_rush := 42.0      # m/s: a slide (Ctrl) on ice runs up to this ...
var ice_rush_own := 68.0  # ... and the ice hero's to this
var ice_rush_push := 48.0 # m/s gained a second
var ice_rush_end := 1.1   # friction of that slide once it has left the ice, until it is an ordinary one again
var ice_carve := 6.5  # how fast your skating direction turns toward your input, keeping speed
var mud_slow := 0.85      # wet earth and mud are heavy: this share of the top speed the ground would allow...
var mud_drag := 7.0      # ...and anything faster, or let go, sinks in (friction; more than dry ground)
var mud_grip := 3.0       # poor traction below that speed: with the weak push you are slow to start...
var mud_accel := 8.0      # ...and slow to turn
var mud_slide := 3.5      # friction of a slide through it (dry ground: slide_friction)
var mud_burst := 1.5      # least friction right after a burst (dry ground: 0.3)
var earth_speed := 17.0  # running on built earth (ramps, pillars) is faster than bare ground
var mouse_sens := 0.0025

# ---- momentum and steering at speed ----
var jump_cut := 1.0          # share of the rise kept when Space is let go early on a ground jump. 1 = off (every jump is full height, as before); 0.5 makes a tap a 0.55 m hop
var carry_friction := 1.0    # ground friction while you are faster than run speed and still pushing that way (normal is ground_friction)
var carry_full_dot := 0.2    # input this close to your travel (1 = exactly, 0 = sideways) keeps the full carry; ...
var carry_min_dot := -0.35    # ... it fades to ordinary friction by here: momentum bleeds only as you steer against it
var land_grace := 0.25        # seconds of no ground friction after a fast landing: jump again inside it and lose nothing
var air_steer := 95.0        # sideways pull (m/s^2) that turns your travel toward your input in the air, keeping speed
var slide_steer := 65.0      # same while sliding (a slide is committed, so less)
var ground_steer := 130.0     # same while running faster than run speed
var steer_max_rate := 7.0    # never turn faster than this (rad/s), however slow you are
var earth_lip_boost := 1.25  # running off the top of built earth multiplies the upward speed the slope gave you
var steer_lock := 0.0        # kits set this (seconds) while they do their own steering: jet, swing, zip

# ---- the player is in command: speed lasts only while it is asked for ----
var release_friction := 7.0 # ground friction with no movement key held: you stop where you let go
var release_wet := 3.0       # same on a puddle
var release_ice := 1.3       # same on ice: you still glide, but the glide runs out
var burst_slick := 0.35       # a burst thrown with no key held still carries you this long (s) before that friction bites
var air_release := 5.0      # braking in the air with no key held (m/s^2) ...
var air_release_rate := 0.3  # ... plus this much per m/s of speed
var air_brake := 45.0        # extra braking in the air while you press against your travel (m/s^2)
var slide_brake := 55.0      # same in a slide
var brake_dot := -0.3        # input this far against your travel counts as braking
var ice_grip_slope := 14.0   # standing still on ice no steeper than this (degrees) does not slide you off
var slide_wait := 0.6        # s between two slide boosts
var slide_boost_below := 20.0   # m/s: a slide adds speed only below this
var coyote_time := 0.18      # s after running off an edge in which a jump still counts
var jump_early := 0.16       # s before landing in which a jump press is kept
var wet_speed := 14.0        # on a puddle: top speed, ...
var wet_accel := 7.0         # ... push, ...
var wet_friction := 1.6      # ... and friction while a key is held
var burst := 0.0             # time left of burst_slick
var checkpoint := Callable() # the game mode sets this: where a respawn puts you (see respawn())
var may_respawn := Callable() # ... and whether you may ask for one right now (a fall always brings you back)

# ---- camera ----
var cam_fov := 78.0          # field of view standing still
var cam_fov_speed := 14.0    # extra field of view at cam_speed_ref and above (was 22: targets shrank as you sped up)
var cam_speed_ref := 35.0    # speed (m/s) at which the speed effects are at full strength
var cam_fov_rate := 4.0      # how fast the field of view eases (1/s); slow on purpose, a snap is uncomfortable
var cam_arm := 3.8           # camera distance standing still (m); the "Camera distance" setting
var cam_arm_speed := 1.0     # extra distance at full speed: the world opens up as you go faster
var cam_side := 0.7          # how far the camera stands to the right (m); ...
var cam_side_gun := 0.95     # ... with a gun in the hands, so that the gun is seen past the shoulder
var cam_side_scope := 0.0    # added while looking through a scope (weapon_view.gd), so that the hands stay out of the lens
var cam_y_follow := 9.0      # how fast the camera follows you vertically (1/s): hops do not bounce the view
var cam_y_max_lag := 1.0     # ...but it never trails more than this (m)

# ---- built-ground safety (a built piece must never bury, squash or shove you) ----
var step_height := 0.55      # a kerb, stair or lip up to this high (m) is walked up instead of stopping you dead; 0 = off
var terminal_speed := 90.0   # nothing may move the body faster than this (m/s); a 130 m fall reaches ~80
var build_carry_max := 1.2   # a piece growing under you lifts you with it when the lift is at most this (m)
var build_exit_max := 2.6    # farthest the body is ever moved to get out of a built piece (m); if that is not enough the piece crumbles
var build_skin := 0.12       # how deep a piece may overlap the body before it counts as "inside" (m)
var rescue_ticks := 3        # ticks below the terrain / inside rock before you are popped back out

# ---- controller (the layout is scripts/input/pad_table.gd; settings.gd writes the first three) ----
var pad_sens := Vector2.ONE  # the player's look sensitivity, sideways and up / down
var pad_invert := false
var pad_deadzone := 0.15     # round dead zone of the right stick (the left one's is in the InputMap)
var pad_outer := 0.95        # tilt that already counts as full: worn sticks never reach 1
var pad_curve := 1.8         # response: 1 = linear, higher = finer aim near the middle
var pad_turn_speed := 230.0  # degrees per second at full tilt, sideways
var pad_pitch_speed := 150.0 # ... and up / down
var pad_turn_boost := 0.5    # extra turn speed while the stick is held hard over to a side ...
var pad_boost_wait := 0.12   # ... after this long (s), easing in over pad_boost_ease
var pad_boost_ease := 0.25
var pad_full_run := 0.9      # left stick tilt for full running speed; less than that walks
var pad_held := 0.0          # how long the stick has been hard over
const AimAssist = preload("res://scripts/input/aim_assist.gd")   # controller only

# ---- energy ----
var max_energy := 240.0
var energy := 240.0
var energy_regen := 70.0
var regen_wait := 0.0
var regen_after_cast := 0.2  # s without refill after an instant ability (was 0.7)
var regen_after_hold := 0.3  # ... and after a held one (jet, swing, path, glide)
var infinite_energy := false
var no_casting := false      # a game mode sets this: spend() and drain() refuse (its countdown, the rest before a leg)

# ---- state ----
var structures_root: Node3D
var el
var el_name := ""
var wish_dir := Vector3.ZERO
var air_time := 0.0
var coyote := 0.0
var jump_buffer := 0.0
var sliding := false
var rushing := false      # in a slide that got its speed from ice
var slide_cd := 0.0
var no_friction := 0.0  # kits set this after a boost so the ground does not eat the speed
var surface := "ground"
var muddy := false      # standing on wet earth or mud (structure.gd): heavy, poor traction
var yaw := 0.0
var pitch := -0.25
var spawn := Vector3(0, 2, 0)
var last_real := Vector3.ZERO
var recent_up: Array[float] = []  # upward speed over the last few ticks, for ramp launches
var jump_rising := false          # in the rising part of a ground jump (for the early-release cut)
var cam_y := 0.0                  # smoothed camera height
var cam_y_ok := false
var net_tick := 0                 # counts ticks, to spread the costlier safety tests out
var solid_ticks := 0              # ticks the body's core has overlapped solid map geometry
var rock_hits := 0                # consecutive "inside rock" results
var under_ticks := 0              # consecutive ticks spent below the terrain or inside rock
var rescues := 0                  # times the safety net had to act (for tests)
var _probe_shape: CapsuleShape3D  # slightly shrunk body shape for overlap tests

var pivot: Node3D
var arm: SpringArm3D
var cam: Camera3D
var model: Node3D
var character: Node3D     # res://scripts/characters/<element>_character.gd
var view                  # scripts/view/first_person.gd: the first-person camera (local player only)
var dev_mode := false     # set by main for automated runs: do not grab the mouse

# ---- multiplayer (scripts/net/) ----
var remote := false       # this body is another player's copy: no input, camera, HUD or physics
var puppet                # scripts/net/puppet.gd node that drives a remote copy
var remote_anim := {}     # replicated anim_state() values of a remote copy

# ---- ultimates (scripts/ultimates/ult_system.gd; null when that file is absent) ----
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

	model = Node3D.new()                 # turns with the body; set_element() puts the character in it
	add_child(model)

	# Camera rig lives outside the body's transform and follows it smoothly.
	pivot = Node3D.new()
	pivot.top_level = true
	pivot.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(pivot)
	arm = SpringArm3D.new()
	arm.spring_length = cam_arm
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
	# Ultimates hook: one child node, local player only. It does
	# nothing until the ult key is pressed.
	if not remote:
		ult = load("res://scripts/ultimates/ult_system.gd").new()
		ult.name = "Ult"
		ult.p = self
		add_child(ult)
		view = load("res://scripts/view/first_person.gd").new()
		view.p = self
		add_child(view)
	if not dev_mode and not remote:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func set_element(n: String) -> void:
	if el:
		el.exit()
	el_name = n
	Worn.act(self)
	el = ELEMENT_SCRIPTS[n].new()
	el.p = self
	el.enter()
	# Each element has its own character: a Node3D script with
	#   func setup(player) -> void                       build the visuals as children
	#   func animate(delta: float, state: Dictionary)    called every rendered frame
	#   func hand_position() -> Vector3                  (optional) world point abilities come from
	# Its local origin is the capsule centre: feet at y = -0.9, facing -Z.
	if character:
		character.queue_free()
	character = load("res://scripts/characters/%s_character.gd" % n).new()
	model.add_child(character)
	character.setup(self)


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


## Right stick: turns the view at a speed (a mouse moves it by a distance, see above).
func _pad_look(delta: float) -> void:
	if not InputMap.has_action("look_left"):
		return
	var v := Input.get_vector("look_left", "look_right", "look_up", "look_down", pad_deadzone)
	if v == Vector2.ZERO:
		pad_held = 0.0
		return
	var tilt := minf(v.length() / pad_outer, 1.0)
	v = v.normalized()
	pad_held = pad_held + delta if tilt >= 0.98 and absf(v.x) > 0.8 else 0.0
	var boost := 1.0 + pad_turn_boost * clampf((pad_held - pad_boost_wait) / pad_boost_ease, 0.0, 1.0)
	v *= pow(tilt, pad_curve) * delta
	var help := AimAssist.look(self)
	if not help.is_empty():
		if tilt < 0.98:
			v *= float(help["slow"])      # friction near a target; a full flick passes straight by
		var to: Vector2 = help["toward"]
		if Vector2(-v.x, v.y * (1.0 if pad_invert else -1.0)).dot(to) > 0.0:      # never against the stick
			to = to.limit_length(float(help["pull"]) * delta)
			yaw += to.x
			pitch = clampf(pitch + to.y, -1.45, 1.3)
	yaw -= v.x * deg_to_rad(pad_turn_speed) * boost * pad_sens.x
	pitch = clampf(pitch - v.y * deg_to_rad(pad_pitch_speed) * pad_sens.y * (-1.0 if pad_invert else 1.0), -1.45, 1.3)


func _process(delta: float) -> void:
	if remote:
		if puppet:
			puppet.frame(delta)
		return
	Worn.act(self)                     # effects made from here on wear this player's skin
	_pad_look(delta)
	if view and view.on:
		view.follow(delta)
	else:
		_chase_camera(delta)
	el.frame(delta)
	if character:
		character.animate(delta, anim_state())


## Third person: follows exactly sideways, a touch softer vertically; no roll, no bob, no shake.
func _chase_camera(delta: float) -> void:
	var vp := visual_position() + Vector3(0, 0.7, 0)
	if not cam_y_ok or absf(cam_y - vp.y) > 6.0:
		cam_y = vp.y
		cam_y_ok = true
	cam_y = lerpf(cam_y, vp.y, minf(1.0, cam_y_follow * delta))
	cam_y = clampf(cam_y, vp.y - cam_y_max_lag, vp.y + cam_y_max_lag)
	pivot.global_position = Vector3(vp.x, cam_y, vp.z)
	pivot.rotation = Vector3(pitch, yaw, 0)
	var fast := clampf(velocity.length() / cam_speed_ref, 0.0, 1.0)
	cam.fov = lerpf(cam.fov, cam_fov + fast * cam_fov_speed, minf(1.0, cam_fov_rate * delta))
	var armed: bool = character != null and character.get("gun") != null and character.gun.holding()
	var out := cam_side
	if armed:
		# the extra step to the side only where there is room; close to a wall it comes in, or the crosshair would
		# lie on that wall instead of on what is ahead
		var from := pivot.global_transform * Vector3(0, arm.position.y, 0)
		var side := cam_side_gun + cam_side_scope
		var wall := ray(from, from + pivot.global_basis.x * (side + 0.3))
		out = side if wall.is_empty() else clampf(from.distance_to(wall["position"]) - 0.3, 0.4, side)
	arm.position.x = lerpf(arm.position.x, out, minf(1.0, (6.0 if out > arm.position.x else 20.0) * delta))
	arm.spring_length = lerpf(arm.spring_length, cam_arm + fast * cam_arm_speed, minf(1.0, cam_fov_rate * delta))


func _physics_process(delta: float) -> void:
	if remote:
		return
	Worn.act(self)
	_hotkeys()
	var on_floor := is_on_floor()

	var iv := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var tilt := clampf(iv.length() / pad_full_run, 0.2, 1.0)   # 1 with keys; a half-tilted stick walks
	if iv.length() > 0.01:
		wish_dir = (Basis(Vector3.UP, yaw) * Vector3(iv.x, 0, iv.y)).normalized()
	else:
		wish_dir = Vector3.ZERO

	if on_floor:
		air_time = 0.0
		coyote = coyote_time
	else:
		air_time += delta
		coyote -= delta
	jump_buffer -= delta
	slide_cd -= delta
	no_friction -= delta
	burst -= delta
	steer_lock -= delta
	var jump_pressed := Input.is_action_just_pressed("jump")
	if jump_pressed:
		jump_buffer = jump_early

	var hv := Vector3(velocity.x, 0, velocity.z)
	if on_floor:
		if velocity.y < 0.0:
			velocity.y = 0.0
		_update_surface()
		var want_slide := Input.is_action_pressed("slide") and hv.length() > 4.0
		if want_slide and not sliding and slide_cd <= 0.0 and hv.length() < slide_boost_below:
			hv += hv.normalized() * slide_boost
			slide_cd = slide_wait
		sliding = want_slide

		var fr := ground_friction
		var ac := ground_accel
		var mx := run_speed
		var slope := false
		var asking := wish_dir != Vector3.ZERO
		if sliding:
			fr = slide_friction
			ac = 1.0
			slope = true
			if surface == "ice":
				fr = 0.03
				rushing = true
			elif hv.length() < 38.0:
				rushing = false
			elif rushing:
				fr = ice_rush_end
		elif surface == "ice":
			fr = ice_friction
			ac = ice_accel
			mx = ice_speed
			slope = true
			if not asking and not el.skating():
				fr = release_ice
		elif surface == "earth":
			mx = earth_speed
		if not asking and not sliding and surface != "ice" and surface != "water":
			fr = release_friction
		elif surface == "water":
			fr = wet_friction if asking else release_wet
			ac = wet_accel
			mx = wet_speed
		# Momentum carry: faster than this surface's top speed and still pushing that way,
		# the ground lets the speed run out instead of grabbing it.
		# The more you steer against it, the more the ground takes.
		var with_it := pushing(hv)
		var keep := smoothstep(carry_min_dot, carry_full_dot, with_it)
		var carrying := not sliding and surface != "ice" and hv.length() > mx + 0.5 and asking and keep > 0.0
		if carrying:
			fr = minf(fr, lerpf(ground_friction, carry_friction, keep))
		# After a burst the ground lets go of you, as long as you go along with it.
		if no_friction > 0.0 and (sliding or surface == "ice" or burst > 0.0):
			fr = minf(fr, 0.3)
		elif no_friction > 0.0 and asking:
			fr = minf(fr, lerpf(fr, 0.3, keep))
		if muddy:
			carrying = false
			if sliding:
				fr = mud_slide
			else:
				mx *= mud_slow
				fr = mud_grip if asking and hv.length() <= mx + 0.5 else mud_drag
				ac = mud_accel
			if no_friction > 0.0 and (sliding or burst > 0.0 or (asking and keep > 0.5)):
				fr = minf(fr, mud_burst)
		hv = _friction(hv, fr, delta)
		if sliding:
			if with_it < brake_dot:
				hv = hv.move_toward(Vector3.ZERO, slide_brake * delta)
			hv = _steer(hv, slide_steer, delta)
			if surface == "ice" and not muddy and with_it >= brake_dot:
				var most := ice_rush_own if el_name == "ice" else ice_rush
				if hv.length() < most:
					hv = hv.normalized() * minf(hv.length() + ice_rush_push * delta, most)
				if asking and steer_lock <= 0.0:
					hv = hv.normalized().slerp(wish_dir, minf(1.0, ice_carve * 0.6 * delta)) * hv.length()
		elif carrying:
			hv = _steer(hv, ground_steer, delta)
		if sliding or surface == "ice":
			tilt = 1.0
		hv = _accelerate(hv, wish_dir, mx * tilt, ac / tilt, delta)   # walking is slower, not weaker
		if surface == "ice" and not sliding and wish_dir != Vector3.ZERO and steer_lock <= 0.0:
			hv = hv.lerp(wish_dir * hv.length(), minf(1.0, ice_carve * delta))
		if slope and not sliding and not asking and hv.length() < 1.0 \
				and get_floor_normal().y > cos(deg_to_rad(ice_grip_slope)):
			slope = false      # standing still: skates hold on a gentle slope
		if slope:
			# Gravity pulls you along slopes when sliding or skating.
			var n := get_floor_normal()
			var down := Vector3.DOWN - n * Vector3.DOWN.dot(n)
			hv += Vector3(down.x, 0, down.z) * gravity * delta
	else:
		sliding = false
		if jump_rising:
			# Variable jump height: only the plain ground jump, never a kit's launch.
			if velocity.y <= 0.0 or velocity.y > jump_speed + 0.5:
				jump_rising = false
			elif not Input.is_action_pressed("jump"):
				velocity.y *= jump_cut
				jump_rising = false
		velocity.y -= gravity * el.gravity_scale() * delta
		if steer_lock <= 0.0 and not (ult and ult.is_active()):
			if pushing(hv) < brake_dot:
				hv = hv.move_toward(Vector3.ZERO, air_brake * delta)
			elif wish_dir == Vector3.ZERO and no_friction <= 0.0:
				hv = hv.move_toward(Vector3.ZERO, (air_release + air_release_rate * hv.length()) * delta)
		hv = _steer(hv, air_steer, delta)
		hv = _accelerate(hv, wish_dir, run_speed, air_accel, delta)
	velocity.x = hv.x
	velocity.z = hv.z

	if jump_buffer > 0.0:
		if coyote > 0.0:
			jump_rising = velocity.y < jump_speed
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
	if on_floor and step_height > 0.0:
		_step_up(pos_before, pre, delta)
	_safety_net(pos_before)
	var now_floor := is_on_floor()
	if on_floor and not now_floor and velocity.y <= 0.5:
		# Ran off the lip of a ramp: keep the upward speed the slope gave us.
		var ry := maxf(get_real_velocity().y, last_real.y)
		for u in recent_up:
			ry = maxf(ry, u)
		if ry > 1.0:
			velocity.y = ry * (earth_lip_boost if surface == "earth" else 1.0)
	last_real = get_real_velocity()
	recent_up.append(last_real.y if now_floor else 0.0)
	if recent_up.size() > 5:
		recent_up.pop_front()
	if not on_floor and now_floor:
		if Vector2(pre.x, pre.z).length() > run_speed + 2.0:
			no_friction = maxf(no_friction, land_grace)
		el.on_land(pre)

	regen_wait -= delta
	if regen_wait <= 0.0:
		energy = minf(max_energy, energy + energy_regen * el.regen_share() * delta)

	var flat := Vector3(velocity.x, 0, velocity.z)
	if flat.length() > 1.0:
		model.rotation.y = lerp_angle(model.rotation.y, atan2(-flat.x, -flat.z), minf(1.0, 12.0 * delta))

	if global_position.y < -40.0:
		respawn()


func _hotkeys() -> void:
	# The hero picked on the home screen stays the hero. 1-5 switch element only for automated
	# runs (--run=, --selftest, --playtest) and with the --devkeys flag: see main.gd.
	if InputMap.has_action("el_1"):
		for i in ORDER.size():
			if Input.is_action_just_pressed("el_%d" % (i + 1)) and ORDER[i] != el_name:
				set_element(ORDER[i])
	if Input.is_action_just_pressed("toggle_energy"):
		infinite_energy = not infinite_energy
	if Input.is_action_just_pressed("respawn") and (not may_respawn.is_valid() or may_respawn.call()):
		respawn()
	if Input.is_action_just_pressed("clear_builds") and structures_root:
		Fx.clear_builds(structures_root)


func _update_surface() -> void:
	surface = "ground"
	muddy = false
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
		muddy = col.wet > 0.0
	elif col.is_in_group("mud"):
		muddy = true


func _friction(v: Vector3, fr: float, delta: float) -> Vector3:
	var sp := v.length()
	if sp < 0.01:
		return Vector3.ZERO
	var drop := maxf(sp, 3.0) * fr * delta
	return v * (maxf(sp - drop, 0.0) / sp)


## Turn the direction of travel toward the input without changing speed. `pull` is the
## sideways acceleration available, so the faster you go the wider the turn. Below run speed
## the ordinary acceleration already turns you; holding back brakes instead of U-turning.
func _steer(v: Vector3, pull: float, delta: float) -> Vector3:
	var sp := v.length()
	if wish_dir == Vector3.ZERO or steer_lock > 0.0 or sp < run_speed:
		return v
	var ang := v.signed_angle_to(wish_dir, Vector3.UP)
	if absf(ang) > 1.9:
		return v
	var step := minf(steer_max_rate, pull / sp) * delta
	return v.rotated(Vector3.UP, clampf(ang, -step, step))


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

## How far the input goes along with travel `v`: 1 = the same way, 0 = sideways, -1 = against.
## 0 when no key is held or the body is hardly moving.
func pushing(v: Vector3) -> float:
	return wish_dir.dot(v.normalized()) if v.length() > 1.0 else 0.0


## Kits call this after a burst (dash, blast, slam): for `t` seconds the ground does not eat the
## speed, while the player goes along with it. Thrown with no key held, it carries for burst_slick.
func boost(t: float) -> void:
	no_friction = t
	burst = minf(t, burst_slick) if wish_dir == Vector3.ZERO else 0.0


## Back to the spawn point, or to the last gate passed while a time trial runs (the mode sets
## `checkpoint`: a call that returns {"position", "yaw"}, or {} for the spawn point).
func respawn() -> void:
	end_abilities()
	global_position = spawn
	velocity = Vector3.ZERO
	var back: Dictionary = checkpoint.call() if checkpoint.is_valid() else {}
	if not back.is_empty():
		global_position = back["position"]
		yaw = back["yaw"]
		pitch = -0.12
	reset_physics_interpolation()


## Drop whatever the kit is in the middle of (a rope, a burn, a slam, a path, a glide) and
## clear the body's own carried state. Call before moving the body somewhere else by hand.
func end_abilities() -> void:
	if el != null and not remote:
		el.exit()
		el.enter()
	sliding = false
	no_friction = 0.0
	burst = 0.0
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
		# Another player's ult runs as a drawing-only copy on this body (scripts/ultimates/remote.gd):
		# give the character the same keys, so the copy is posed like the real one.
		var mirror = get_node_or_null("UltMirror")
		if mirror != null and mirror.get("ult") != null and not mirror.get("ending"):
			st["ult"] = mirror.el_name
			st["ult_t"] = mirror.ult.elapsed
			st["ult_left"] = mirror.ult.time_left
			st.merge(mirror.ult.anim_state(), true)
		st.merge(remote_anim, true)
	return st


## Kits report one-shot ability effects here so other players see them (scripts/net/).
func fx_event(what: String, args: Array = []) -> void:
	fx_fired.emit(what, args)
	if not remote:
		NetHook.fx(self, what, args)


## World point that abilities should visually come from.
func hand_position() -> Vector3:
	if view and view.on:
		return view.hand_position()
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


## `skip`: RIDs the ray passes through as well (a shot through your own ice road, see shot_cover.gd).
func ray(a: Vector3, b: Vector3, skip: Array = []) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(a, b, 1)
	var out: Array[RID] = [get_rid()]
	for r in skip:
		out.append(r)
	q.exclude = out
	return get_world_3d().direct_space_state.intersect_ray(q)


## Ray from the crosshair, starting level with the player, out to `dist` metres.
func aim_ray(dist: float) -> Dictionary:
	var fwd := cam_forward()
	var start: Vector3 = cam.global_position + fwd * arm.get_hit_length()
	return AimAssist.snap(self, start, dist, ray(start, start + fwd * dist))      # a controller's near miss


func spend(amount: float) -> bool:
	if no_casting:
		return false
	if infinite_energy:
		return true
	if energy < amount:
		return false
	energy -= amount
	regen_wait = regen_after_cast
	return true


## Continuous drain; pass rate * delta. False when the tank is empty.
func drain(amount: float) -> bool:
	if no_casting:
		return false
	if infinite_energy:
		return true
	if energy <= 0.0:
		return false
	energy = maxf(0.0, energy - amount)
	regen_wait = regen_after_hold
	return true


func launch(v: Vector3) -> void:
	if v.y > 0.0:
		velocity.y = maxf(velocity.y, 0.0)
	velocity += v


func apply_lift(delta: float) -> void:
	velocity.y = move_toward(velocity.y, 18.0, 90.0 * delta)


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
		if not (sz is Vector3) or not _is_piece(s):
			continue
		# Boxes, and flat discs too: a level rink cast on a slope or a ramp cuts through whoever
		# stands there, and the engine would push them down through the ground. `size` of a disc
		# is its bounding box, which is all the "step on top" arithmetic needs.
		_leave_box(s, sz, excepted)


## A built piece the body can be inside of: a box (pillar, ramp, board, wall) or a disc (rink, puddle).
func _is_piece(c: Node) -> bool:
	if c.get_child_count() == 0 or not (c.get_child(0) is CollisionShape3D):
		return false
	var sh = c.get_child(0).shape
	return sh is BoxShape3D or sh is CylinderShape3D


## Put the body at the nearest free spot outside the built box `s`, or crumble the box.
## `squeezed`: the box presses on the body without being deep enough in it to count as inside
## (see _unsqueeze), so "already free where it stands" is not a way out.
func _leave_box(s: Node3D, sz: Vector3, excepted: Array, squeezed := false) -> void:
	var xf: Transform3D = s.global_transform
	var inv := xf.affine_inverse()
	var pos := global_position
	# 1. Carried: a small step straight up puts us on top of it (and of anything built on it).
	var up = _free_above(pos, build_carry_max, excepted)
	if up != null and not (squeezed and up.y <= pos.y):
		if up.y > pos.y:
			_place(up)
		return
	# 2. Out of the nearest face, horizontally. A pillar growing out of a wall pushes with its
	#    front face this way; one passing beside us nudges us off its side.
	var l: Vector3 = inv * pos
	var best := Vector3.ZERO
	var best_d := INF
	for ax in 3:
		var axis: Vector3 = xf.basis[ax]
		var flat := Vector3(axis.x, 0, axis.z)
		if flat.length() < 0.3:
			continue   # this face of the box looks up or down, not sideways
		flat = flat.normalized()
		for sgn in [1.0, -1.0]:
			var d: float = (sz[ax] * 0.5 - sgn * l[ax]) / maxf(absf(axis.dot(flat)), 0.3) + 0.45
			if d < best_d and d <= build_exit_max:
				var cand: Vector3 = pos + flat * sgn * d
				if _is_free(cand, excepted) and _way_clear(cand):
					best_d = d
					best = cand
	if best_d < INF:
		_place(best)
		return
	# 3. Further up, if that is the only way out.
	up = _free_above(pos, build_exit_max, excepted)
	if up != null and not (squeezed and up.y <= pos.y):
		_place(up)
	elif s.has_method("destroy"):
		# 4. Nowhere to go: this piece would trap the body, so it breaks instead.
		s.destroy(false)


## The lowest free standing spot straight above `pos` on top of the built boxes there, at most
## `max_lift` higher; null when rock or a ceiling is in the way. Returns `pos` itself if already free.
func _free_above(pos: Vector3, max_lift: float, excepted: Array):
	var at := pos
	for i in 6:
		var blocked := false
		var raise := at.y
		for h in _overlaps(at):
			var c = h.collider
			if c == null or excepted.has(c) or c.get("dying"):
				continue
			var sz = c.get("size")
			if not c.is_in_group("structure") or not (sz is Vector3) or not _is_piece(c):
				return null
			blocked = true
			var top := _box_top(c.global_transform.affine_inverse(), c.global_transform, sz, at)
			raise = maxf(raise, top + HALF_HEIGHT + 0.02)
		if not blocked:
			return at if _way_clear(at) else null
		if raise <= at.y + 0.001 or raise - pos.y > max_lift:
			return null
		at = Vector3(pos.x, raise, pos.z)
	return null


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


## Walk up a low step. A capsule stops dead against a kerb (a 0.15 m lip was enough), so when
## the ground move was blocked sideways, try the same move raised by step_height and set down
## again. Only real, walkable ground counts, and speed carries over.
func _step_up(pos_before: Vector3, vel_before: Vector3, delta: float) -> void:
	var want := Vector3(vel_before.x, 0, vel_before.z) * delta
	if want.length() < 0.01 or not is_on_wall():
		return
	var got := global_position - pos_before
	got.y = 0.0
	# Blocked = lost the speed, not "covered little ground": at 20 m/s a tick is 0.4 m, so a lip
	# met late in the tick still stops you dead after most of the distance is already covered.
	var kept := Vector3(velocity.x, 0, velocity.z).dot(want.normalized()) * delta
	if got.dot(want.normalized()) > want.length() * 0.6 and kept > want.length() * 0.6:
		return   # not really blocked
	var xf := global_transform
	if test_move(xf, Vector3.UP * step_height):
		return   # no headroom
	xf.origin += Vector3.UP * step_height
	var fwd := want.normalized() * maxf(want.length(), 0.3)
	var hit := KinematicCollision3D.new()
	if test_move(xf, fwd, hit):
		fwd = hit.get_travel()
		if fwd.length() < 0.05:
			return   # a wall, not a step
	xf.origin += fwd
	var down := KinematicCollision3D.new()
	if not test_move(xf, Vector3.DOWN * step_height, down):
		return   # nothing to stand on up there
	if down.get_normal().y < cos(floor_max_angle):
		return
	xf.origin += down.get_travel()
	if xf.origin.y - global_position.y < 0.03:
		return
	global_position = xf.origin
	velocity = Vector3(vel_before.x, maxf(velocity.y, 0.0), vel_before.z)


## The straight line from here to `to` crosses no surface of the map. Rock is a hollow shell to
## the physics, so a spot inside it looks empty: this is what keeps a move from ending in there.
func _way_clear(to: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(global_position, to, 1)
	q.exclude = [get_rid()]
	var space := get_world_3d().direct_space_state
	for i in 6:
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			return true
		if not hit.collider.is_in_group("structure"):
			return false
		q.exclude = q.exclude + [hit.rid]
	return false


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
	# 2. Under the ground or inside solid rock: give it a few ticks, then go to the nearest
	#    safe ground above.
	net_tick += 1
	if net_tick % 3 == 0:
		# the sideways test costs up to eight rays, so it runs twenty times a second
		rock_hits = rock_hits + 1 if _inside_rock(pos) else 0
	# Also: the core of the body overlapping a solid block of the map (a ruin stone, a beam)
	# for a sixth of a second. Standing, sliding or squeezing past never does that.
	var wedged := false
	if net_tick % 2 == 0:
		for h in _overlaps(pos):
			if h.collider != null and not h.collider.is_in_group("structure"):
				wedged = true
		solid_ticks = solid_ticks + 2 if wedged else 0
		if wedged and _unsqueeze(pos):
			return
	var buried := _below_surface(pos) or rock_hits >= 2
	if buried:
		under_ticks += 1
	elif solid_ticks < 10:
		under_ticks = 0
		return
	if under_ticks < rescue_ticks and solid_ticks < 10:
		return
	solid_ticks = 0
	var spot = _safe_spot_above(pos)
	under_ticks = 0
	rock_hits = 0
	if spot == null:
		# Buried with nothing to stand on above: back to the start. Merely touching a block
		# with no way up is left alone.
		if buried:
			rescues += 1
			respawn()
		return
	rescues += 1
	global_position = spot
	velocity.y = maxf(velocity.y, 0.0)
	reset_physics_interpolation()


## Squeezed: a built piece that overlaps the body by less than build_skin (one grazing the head
## as it passes over) is not "inside" for _resolve_builds, so the engine pushes the body out the
## only way left, down into the ground. Left alone that counts as wedged in the map, and the
## rescue below then puts the body on the nearest free top, which is the top of that piece:
## metres up in one tick. Instead: stand back up on the ground and leave the piece the ordinary
## way (out of its side by at most build_exit_max, or it crumbles). True when it did so.
func _unsqueeze(pos: Vector3) -> bool:
	var up := pos
	var clear := false
	for i in 8:
		up.y += 0.04
		clear = true
		for h in _overlaps(up):
			if h.collider != null and not h.collider.is_in_group("structure"):
				clear = false
		if clear:
			break
	if not clear:
		return false   # deeper in the map than a squeeze does: the rescue below handles it
	var q := PhysicsShapeQueryParameters3D.new()
	var full := CapsuleShape3D.new()
	full.radius = 0.4
	full.height = HALF_HEIGHT * 2.0
	q.shape = full
	q.transform = Transform3D(Basis.IDENTITY, up)
	q.collision_mask = 1
	q.exclude = [get_rid()]
	var excepted := get_collision_exceptions()
	for h in get_world_3d().direct_space_state.intersect_shape(q, 6):
		var s = h.collider
		if s == null or not s.is_in_group("structure") or s.get("dying") or excepted.has(s):
			continue
		var sz = s.get("size")
		if not (sz is Vector3) or not _is_piece(s):
			continue
		global_position = up
		solid_ticks = 0
		_leave_box(s, sz, excepted, true)
		return true
	return false


## Below the terrain (or inside a closed rock): the first surface straight above `pos` is one
## seen from behind, and there is no ground facing up at us underneath.
func _below_surface(pos: Vector3) -> bool:
	var space := get_world_3d().direct_space_state
	var up := PhysicsRayQueryParameters3D.create(pos, pos + Vector3.UP * 400.0, 1)
	up.exclude = [get_rid()]
	var back := space.intersect_ray(up)
	if back.is_empty() or back.collider.is_in_group("structure"):
		return false
	up.hit_back_faces = false
	var front := space.intersect_ray(up)
	if not front.is_empty() and front.position.y <= back.position.y + 0.05:
		return false   # an ordinary ceiling: an arch, an overhang, a canyon chockstone
	# A rock shelf is a single sheet, and from underneath it looks just like the underside of
	# the ground. The difference is below: under a shelf there is ground facing up at us,
	# under the terrain there is nothing (or the inside of something).
	var down := PhysicsRayQueryParameters3D.create(pos, pos + Vector3.DOWN * 400.0, 1)
	down.exclude = [get_rid()]
	var lo := space.intersect_ray(down)
	while not lo.is_empty() and lo.collider.is_in_group("structure"):
		down.exclude = down.exclude + [lo.rid]
		lo = space.intersect_ray(down)
	if lo.is_empty():
		return true
	down.hit_back_faces = false
	var lo_front := space.intersect_ray(down)
	return lo_front.is_empty() or lo_front.position.y < lo.position.y - 0.05


## Inside a solid piece of the map: in at least three of the four horizontal directions the
## first surface is one seen from behind. (Straight up is not enough: rocks have layers inside.)
func _inside_rock(pos: Vector3) -> bool:
	var space := get_world_3d().direct_space_state
	var behind := 0
	for dir in [Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK]:
		var q := PhysicsRayQueryParameters3D.create(pos, pos + dir * 400.0, 1)
		q.exclude = [get_rid()]
		var back := space.intersect_ray(q)
		if back.is_empty() or back.collider.is_in_group("structure"):
			continue
		q.hit_back_faces = false
		var front := space.intersect_ray(q)
		if front.is_empty() or front.position.distance_to(pos) > back.position.distance_to(pos) + 0.05:
			behind += 1   # the nearest surface this way is seen from behind
	# Three of four is enough: rocks overlap, so from inside one you can see the face of another.
	return behind >= 3


## The lowest place straight above `pos` where the body can stand in the open; null if none.
func _safe_spot_above(pos: Vector3):
	var space := get_world_3d().direct_space_state
	var tops: Array = []
	var from_y := pos.y + 400.0
	for i in 10:
		var q := PhysicsRayQueryParameters3D.create(Vector3(pos.x, from_y, pos.z), Vector3(pos.x, pos.y - 0.5, pos.z), 1)
		q.exclude = [get_rid()]
		q.hit_back_faces = false
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			break
		if hit.normal.y > 0.5:
			tops.append(hit.position)
		from_y = hit.position.y - 0.05
		if from_y <= pos.y - 0.5:
			break
	for k in range(tops.size() - 1, -1, -1):
		var spot: Vector3 = tops[k] + Vector3.UP * (HALF_HEIGHT + 0.1)
		if _is_free(spot, []) and not _below_surface(spot) and not _inside_rock(spot):
			return spot
	if not tops.is_empty():
		return tops[0] + Vector3.UP * (HALF_HEIGHT + 0.1)
	return null

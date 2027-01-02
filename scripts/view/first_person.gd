extends Node
## FIRST-PERSON VIEW (prototype): the local player's other camera. A child of the player body
## (player.view); player.gd calls follow() instead of its own camera lines while `on` is true.
## The default is third person. Switch with F5 / D-pad right, Settings > VIDEO > View, or start
## the game with `-- --firstperson`.
##
## What it does:
##   camera     at the eyes, on the body's axis, so it can never be inside a wall the body is not in.
##              The crosshair ray (player.aim_ray) starts at the eyes: what it covers is what is hit.
##   feel       wider view with speed, a small lean into sideways movement and away from walls, a
##              lower eye in a slide, a dip on landing, steps smoothed out. Nothing here ever turns
##              the view away from the crosshair: only roll about the line of sight and small moves
##              of the eye. "First-person motion" scales it (Off / Light / Full); only Full bobs.
##   own body   is put on a render layer of its own that this camera does not see. The sun still
##              does, so the shadow stays, and nothing changes for other players.
##   arms       scripts/view/arms.gd: the hero's own arms (or the skin's) in view, posed by what
##              the kit is doing. Ropes, flames and casts start at these hands.

const Settings = preload("res://scripts/ui/settings/settings.gd")
const Arms = preload("res://scripts/view/arms.gd")
const OWN_LAYER := 1 << 18        # render layer 19: the local player's own figure
const MOTIONS := {"off": 0.0, "light": 0.5, "full": 1.0}

# ---- tuning ----
var eye := 0.72              # eye above the capsule centre (m): 1.62 m over the ground
var eye_forward := 0.08      # ... and this far ahead of the body's axis
var fov_less := 6.0          # degrees (vertical) less than the third-person setting: nothing is between you and the world
var fov_speed := 10.0        # extra at cam_speed_ref and above (third person: 22, which bends the edges too much here)
var fov_kicks := 0.45        # share of other scripts' FOV kicks (a dash) that gets through
var fov_max := 96.0          # never wider than this, whatever adds up
var roll_max := 4.0          # degrees of lean at 20 m/s sideways
var roll_wall := 3.0         # degrees away from a wall you slide along in the air
var roll_slide := 1.5
var roll_rate := 7.0         # 1/s
var slide_drop := 0.45       # eye lowered in a slide (m)
var dip_max := 0.17          # deepest landing dip (m), at 30 m/s of fall
var bob_up := 0.03           # head bob (m), "Full" only
var bob_side := 0.018
var bob_stride := 2.3        # metres per step
var step_lag := 0.22         # the eye trails a kerb, a step or a rise under your feet by at most this (m)

var p                        # the player body
var on := false
var motion := 0.5
var arms: Node3D
var _body_t := 0.0
var _seen                    # the character whose figure was last put on the own layer
var _roll := 0.0
var _low := 0.0
var _dip := 0.0
var _dip_v := 0.0
var _phase := 0.0
var _bob := 0.0
var _y := 0.0
var _y_ok := false
var _fall := 0.0
var _lift := 0.0
var _was_floor := true
var _fov_set := 0.0

static var _flag_read := false
static var _live := false        # the view in use survives a map change (the scene is reloaded)
static var _last_saved := ""     # the setting as last seen: the menu only acts when it changes


func _ready() -> void:
	name = "View"
	if not InputMap.has_action("toggle_view"):
		InputMap.add_action("toggle_view")
		var ev := InputEventKey.new()
		ev.physical_keycode = KEY_F5
		InputMap.action_add_event("toggle_view", ev)
	arms = Arms.new()
	arms.view = self
	arms.visible = false
	p.cam.add_child(arms)
	var want := _live
	if not _flag_read:
		_flag_read = true
		if "--firstperson" in OS.get_cmdline_user_args():
			want = true
			_last_saved = String(Settings.val("view"))
	read_settings()
	if want:
		set_on(true)
		p.pitch = -0.05      # the chase camera starts looking down at the hero; here that is the floor


## settings.gd calls this (apply_player) when a setting changed.
func read_settings() -> void:
	motion = MOTIONS.get(String(Settings.val("view_motion")), 0.5)
	var v := String(Settings.val("view"))
	if v != _last_saved:
		_last_saved = v
		set_on(v == "first")


func _process(_d: float) -> void:
	if Input.is_action_just_pressed("toggle_view"):
		set_on(not on)
		_last_saved = "first" if on else "third"
		Settings.put("view", _last_saved)


func set_on(yes: bool) -> void:
	_live = yes
	if yes == on:
		return
	on = yes
	_y_ok = false
	_roll = 0.0
	_dip = 0.0
	_dip_v = 0.0
	_low = 0.0
	arms.visible = on
	p.cam.cull_mask = 0xFFFFF & ~OWN_LAYER if on else 0xFFFFF
	p.cam.position = Vector3.ZERO
	p.cam.rotation = Vector3.ZERO
	if on:
		p.arm.position = Vector3.ZERO
		p.arm.spring_length = 0.0
		_seen = null
		_fov_set = _fov_goal()
	else:
		p.arm.position = Vector3(0.7, 0.3, 0)
		p.arm.spring_length = p.cam_arm
		p.cam_y_ok = false
		_fov_set = p.cam_fov
	p.cam.fov = _fov_set


func _fov_goal() -> float:
	var fast := clampf(p.velocity.length() / p.cam_speed_ref, 0.0, 1.0)
	return p.cam_fov - fov_less + fast * fov_speed


## Places the camera for this frame (player.gd _process, in place of the third-person lines).
func follow(delta: float) -> void:
	var at: Vector3 = p.visual_position()
	var v: Vector3 = p.velocity
	var fwd: Vector3 = p.flat_forward()
	var right := fwd.cross(Vector3.UP)
	var floor_now: bool = p.is_on_floor()
	var hs := Vector2(v.x, v.z).length()

	# ---- height: the ground's steps are smoothed, flight is followed exactly
	if not _y_ok or absf(_y - at.y) > 2.0:
		_y = at.y
		_y_ok = true
	_y = lerpf(_y, at.y, 1.0 - exp(-(18.0 if floor_now else 40.0) * delta))
	_y = clampf(_y, at.y - step_lag, at.y + step_lag)

	# ---- landing dip: one soft spring, no bounce
	if floor_now and not _was_floor:
		_dip_v -= clampf((-_fall - 6.0) / 24.0, 0.0, 1.0) * dip_max * motion * 24.0
	_was_floor = floor_now
	_fall = v.y if not floor_now else 0.0
	_dip_v += (-_dip * 110.0 - _dip_v * 21.0) * delta
	_dip = clampf(_dip + _dip_v * delta, -dip_max, 0.02)

	# ---- slide, bob
	_low = lerpf(_low, slide_drop if p.sliding else 0.0, 1.0 - exp(-12.0 * delta))
	var bobbing: bool = floor_now and not p.sliding and p.surface != "ice" and hs > 1.0
	_bob = move_toward(_bob, clampf(hs / 9.0, 0.0, 1.0) if bobbing else 0.0, delta * 5.0)
	_phase = fmod(_phase + minf(hs, 14.0) * delta / bob_stride, 2.0)
	var full := clampf((motion - 0.5) * 2.0, 0.0, 1.0) * _bob
	var up := -absf(sin(_phase * PI)) * bob_up * full
	var side := sin(_phase * PI) * bob_side * full

	# ---- lean
	var lean := clampf(v.dot(right) / 20.0, -1.0, 1.0) * roll_max
	if not floor_now and p.is_on_wall():
		lean += clampf(p.get_wall_normal().dot(right), -1.0, 1.0) * roll_wall
	if p.sliding:
		lean += roll_slide
	_roll = lerpf(_roll, clampf(lean, -6.0, 6.0) * motion, 1.0 - exp(-roll_rate * delta))

	# ---- a pillar thrown up under your feet passes through you for a moment: stay above its top
	_lift = maxf(_over_rock(at), lerpf(_lift, 0.0, 1.0 - exp(-7.0 * delta)))

	p.pivot.global_position = Vector3(at.x, _y + eye - _low + _dip + up + _lift, at.z) + fwd * eye_forward + right * side
	p.pivot.rotation = Vector3(p.pitch, p.yaw, 0)
	p.cam.rotation = Vector3(0, 0, deg_to_rad(-_roll))

	# ---- field of view. What others added since last frame (a dash) gets through, smaller.
	var kick: float = p.cam.fov - _fov_set
	if absf(kick) > 0.01:
		_fov_set += kick * fov_kicks
	_fov_set = minf(lerpf(_fov_set, _fov_goal(), 1.0 - exp(-p.cam_fov_rate * delta)), fov_max)
	p.cam.fov = _fov_set

	# ---- own figure: everything the character (or its skin) has added goes on the own layer
	_body_t -= delta
	if _seen != p.character or _body_t <= 0.0:
		_body_t = 0.25
		_seen = p.character
		hide_from_me(p.character)
	hide_from_me(p.get_node_or_null("EarthDive"))      # the slam's shell: from inside it is a blade across the view
	arms.pose(delta)


## How far the eye must go up to clear rock the body is allowed to pass through (earth.gd's pillar ride).
func _over_rock(at: Vector3) -> float:
	var need := 0.0
	for b in p.get_collision_exceptions():
		if b == null or not is_instance_valid(b) or not b.is_in_group("earth"):
			continue
		for c in b.get_children():
			if c is CollisionShape3D and c.shape is BoxShape3D:
				var half: Vector3 = c.shape.size * 0.5
				var l: Vector3 = c.global_transform.affine_inverse() * (at + Vector3.UP * eye)
				if absf(l.x) < half.x + 0.3 and absf(l.z) < half.z + 0.3 and l.y < half.y + 0.55 and l.y > -half.y:
					need = maxf(need, half.y + 0.55 - l.y)
	return minf(need, 2.5)


## This camera does not draw `root` and what is under it; every other camera and the sun's shadow do.
static func hide_from_me(root) -> void:
	if not is_instance_valid(root):
		return
	if root is VisualInstance3D and root.layers != OWN_LAYER:
		root.layers = OWN_LAYER
	for c in root.get_children():
		hide_from_me(c)


## Where abilities visibly come from: the hands in view (right, the casting one, or left when the right has a gun; then both).
func hand_position() -> Vector3:
	return arms.hand(0 if arms.armed() else 1)


func hand_positions() -> Array:
	return [arms.hand(0), arms.hand(1)]

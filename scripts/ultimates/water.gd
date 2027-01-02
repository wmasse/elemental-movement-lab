extends "res://scripts/ultimates/base.gd"
## WATER ultimate: "EIGHT ARMS", aimed. Eight octopus arms grow from Sael's back. Every press of
## LMB THROWS one at the point she is looking at and HAULS her there, hard. Nothing moves her
## unless she throws: the speed is hers.
##
##   LMB (press)   throw an arm where you look (reach `reach`, far past a tendril). It sticks to
##                 anything: rock, ground, builds. Looking at open sky, the nearest surface in a
##                 widening cone catches it, so a press never whiffs while anything is in reach.
##                 The arm shoots out, snaps taut and hauls: a kick at once, then `pull_accel`
##                 up to the pull's speed. It lets go by itself as she passes the hold.
##   chain         every pull aims a little faster than she is already going (`chain_step`, up to
##                 `speed_max`), and nothing slows her between pulls: throw again before landing
##                 and the speed builds. A throw while another arm still holds pulls between the
##                 two for a moment (`overlap`): a slingshot round a corner.
##   LMB (hold)    winds the pull: the longer it is held the harder it hauls (`wind_bonus`); let
##                 go of the button and the arm lets go too and flings her on (`wind_fling`).
##   RMB           every arm lets go now (momentum kept).
##   WASD          steers with full authority: in the air the whole of her speed turns toward the
##                 keys (`air_turn`), S brakes, and during a pull the keys push her sideways.
##   Space         the arms shove off whatever is under or beside her: a leap.
##   V (hold)      guard: the idle arms fold into a shield in front of her.
##   the end       a last fling along her way (`end_fling`).
## Her tendril is put away while the arms are out (the button throws arms); the geyser is free.
##
## Two feels to try: set STYLE below, or start the game with `-- --waterult=yank|sling`.
##   yank   straight hard pulls: her whole velocity is bent onto the line to the hold
##   sling  the arm is an elastic rope being reeled in: sideways speed is kept, so she swings
##          round the hold and when she lets go matters
##
## What grapples in other games taught this (see the sources in the agent report): the throw is
## nearly instant and never fails (Flinthook), velocity is blended onto the pull and not snapped
## (Echo Point Nova), the hold lets go by itself once passed or looked away from and all momentum
## is kept (Apex, Echo Point Nova, Flinthook), walls are vaulted and not hit (Spider-Man), the
## field of view opens with speed.
##
## The arms that are not hauling trail behind her at speed, brace on nearby surfaces when she is
## slow (for looks only: they carry nothing), and slam down when she lands.
##
## Guard (hook for a future mode, no combat here): `shield` is an Area3D other code can query, and
## blocks(from, to) says whether a segment is stopped by the shield or by an idle arm.
##
## Other players' machines run a second copy of this object on her remote body (mirror mode). The
## thrown arms travel as effect events: "ult_arm" [arm, point, normal] and "ult_let" [arm].

const Arms = preload("res://scripts/looks/ult_water/arms.gd")
const Worn = preload("res://scripts/skins/worn.gd")

const N := 8
enum { FREE, THROW, HOLD, GUARD }
const SHIELD_LAYER := 1 << 8      # physics layer 9: "ultimate shields" (nothing collides with it by default)

# ---- THE FEEL: which variant (the owner's choice) ----
const STYLE_YANK := "yank"
const STYLE_SLING := "sling"
const STYLE := STYLE_YANK
const STYLES := {
	"yank": {},
	"sling": {"sling": true, "pull_accel": 80.0, "kick": 6.0, "pass_dist": 3.0, "chain_step": 5.0, "overspeed_drag": 45.0},
}

# ---- how long ----
var ult_duration := 10.0          # s

# ---- the throw ----
var reach := 85.0                 # m: how far an arm is thrown (a tendril reaches 48)
var cooldown := 0.12              # s between throws
var press_buffer := 0.15          # s a press made during the cooldown is remembered
var throw_speed := 300.0          # m/s: how fast the tip flies out
var throw_min := 0.05             # s: shortest / longest flight of the arm to its hold
var throw_max := 0.16
var cone := [4.0, 8.0, 13.0, 19.0, 26.0, 34.0, 44.0]   # deg off the crosshair searched when it is on nothing
var cone_rays := [6, 8, 8, 10, 10, 12, 12]

# ---- the pull ----
var sling := false                # the "sling" variant (see the top)
var kick := 10.0                  # m/s given at once when the arm grips
var pull_accel := 125.0           # m/s^2 toward the hold
var turn_boost := 1.3             # ... and this much more again when the hold is square to her way (turns are as hard as starts)
var look_off := 0.15              # looking further from the hold than this (dot product) lets it go
var speed_base := 38.0            # m/s a pull from a standstill reaches (a swing tops out at 30-34)
var chain_step := 4.5             # m/s a pull adds to the speed she already has
var speed_max := 58.0             # m/s the chain builds to
var overlap := 0.3                # s the previous arm keeps pulling after a new one grips
var pass_dist := 4.0              # m from the hold at which the arm lets go
var hold_off := 1.0               # m off the surface she is hauled to
var hold_time_max := 2.6          # s an arm hauls at most
var pull_steer := 11.0            # m/s sideways the keys ask for during a pull
var wind_delay := 0.18            # s the button must stay down before it winds (a tap is a tap)
var wind_time := 0.55             # s to a full wind
var wind_bonus := 9.0             # m/s a full wind adds to the pull
var wind_fling := 7.0             # m/s a full wind adds along her way when the button is let go
var arrive_keep := 0.96           # share of her speed kept when the hold deflects her (a wall, the ground)
var arrive_push := 4.0            # m/s off that surface
var vault_max := 24.0             # m/s upward at most when a wall throws her over itself
var skim := 1.3                   # m: while hauled she is kept this far above the ground
var guard_speed_mult := 0.75      # pulls are this strong while the shield is up
var sling_reel := 0.6             # sling: the rope shortens at this share of the pull's speed
var sling_lift := 0.55            # sling: share of gravity the arm carries

# ---- between pulls ----
var air_turn := 3.6               # rad/s her speed turns toward the keys in the air
var air_brake := 42.0             # m/s^2 with S
var overspeed_drag := 14.0        # m/s^2 above speed_max + wind_bonus
var slick := 0.25                 # s of low ground friction kept topped up while she runs fast on the ground
var end_fling := 8.0              # m/s along her way when the ult ends
var end_slick := 0.8              # s of low ground friction after it

# ---- the leap ----
var leap_up := 15.0               # m/s
var leap_forward := 6.0           # m/s added along the keys
var leap_cooldown := 0.5          # s
var leap_reach := 2.4             # m: ground this close under her feet can be shoved off

# ---- the idle arms (looks only) ----
var brace_reach := 6.5            # m: an idle arm braces on a surface this near
var brace_below := 24.0           # m/s: above this the idle arms trail instead
var brace_gap := 0.09             # s between one idle arm planting and the next

# ---- her normal kit while the arms are out ----
var kit_off := {"tendril_range": 0.0, "geyser_cost": 0.0, "geyser_speed": 19.0}     # the tendril is put away, the geyser is free
# The body she had when this ult was tuned. player.gd has been retuned for Inkshot since; these
# hold for as long as the ult runs, so it moves exactly as it always did.
var body_was := {
	"run_speed": 9.0, "jump_speed": 9.5, "ground_accel": 14.0, "air_accel": 2.0, "slide_friction": 0.25,
	"slide_boost": 4.0, "slide_wait": 1.0, "slide_boost_below": 16.0, "ice_speed": 20.0, "ice_accel": 1.0,
	"ice_carve": 5.0, "mud_slow": 0.72, "mud_drag": 11.0, "mud_grip": 2.5, "mud_accel": 4.5, "earth_speed": 15.0,
	"carry_friction": 2.2, "carry_full_dot": 0.5, "carry_min_dot": -0.2, "land_grace": 0.1, "air_steer": 60.0,
	"slide_steer": 40.0, "ground_steer": 90.0, "steer_max_rate": 5.0, "release_friction": 10.0, "release_wet": 4.0,
	"burst_slick": 0.2, "air_release": 10.0, "air_release_rate": 0.5, "air_brake": 30.0, "slide_brake": 40.0,
	"coyote_time": 0.12, "jump_early": 0.12, "wet_speed": 12.0, "wet_accel": 5.0, "wet_friction": 2.0,
	"cam_fov_speed": 22.0, "cam_arm_speed": 1.7,
}

# ---- guard ----
var shield_dist := 2.1            # m in front of her
var shield_radius := 1.9          # m
var arm_block_radius := 0.45      # m: an idle arm stops things passing this close to it

var arms                           # scripts/looks/ult_water/arms.gd
var shield: Area3D
var guarding := false
var grip := 0.0                    # 0..1: how hard she is being hauled (animation, HUD)
var style := STYLE
var holding := 0                   # arms hauling right now
var links := 0                     # pulls chained without touching down
var _state := PackedInt32Array()
var _anchor := PackedVector3Array()
var _normal := PackedVector3Array()
var _timer := PackedFloat32Array()     # THROW: flight left. FREE: wait before bracing again
var _pull := PackedByteArray()         # 1: a thrown arm that hauls. 0: an idle arm bracing for looks
var _held := PackedFloat32Array()      # s since it gripped
var _fade := PackedFloat32Array()      # >= 0: a newer arm has gripped, this one lets go when it runs out
var _rope := PackedFloat32Array()      # sling: rope length
var _goal := PackedFloat32Array()      # m/s this pull hauls to
var _cur := -1                         # the newest thrown arm
var _btn := false                      # the button has been down ever since it was thrown
var _btn_t := 0.0
var _wind := 0.0
var _cool := 0.0
var _buffer := 0.0
var _leap_cd := 0.0
var _pulse := 0.0                      # 1 when an arm grips, fading: FOV punch, stretch
var _antic := 0.0                      # 1 when an arm is thrown, fading: the FOV dips before the punch
var _stuck := 0.0
var _los_t := 0.0
var _brace_t := 0.0
var _since_pull := 9.0
var _was_floor := true
var _fall := 0.0
var _pull_dir := Vector3.ZERO          # where she is being hauled (zero: not)
var _stretch := 0.0
var _model_scale := Vector3.ONE
var _face := Vector3.FORWARD           # way she is going (for the idle arms)
var _ended := false
var mirror := false                # running on another player's copy (multiplayer): arms only, no control


func title() -> String:
	return "EIGHT ARMS"


func help() -> String:
	return "X  Eight Arms: LMB throws an arm where you look and hauls you there. Chain throws to build speed, hold LMB to wind the pull, RMB lets go, Space leaps, V shields"


func duration() -> float:
	return ult_duration


func can_start() -> bool:
	return p.el_name == "water"


func start() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--waterult="):
			style = a.substr(11)
	if STYLES.has(style):
		var st: Dictionary = STYLES[style]
		for k in st:
			set(k, st[k])
	_state.resize(N)
	_anchor.resize(N)
	_normal.resize(N)
	_timer.resize(N)
	_pull.resize(N)
	_held.resize(N)
	_fade.resize(N)
	_rope.resize(N)
	_goal.resize(N)
	for i in N:
		_state[i] = FREE
		_timer[i] = 0.45 + 0.05 * i       # the arms unfurl first
		_fade[i] = -1.0
	_face = p.flat_forward()
	arms = Arms.new()
	arms.setup(p)
	p.add_child(arms)
	arms.burst()
	_model_scale = p.model.scale
	mirror = p.get("remote") == true
	if mirror:
		return            # another player's copy: only the arms are drawn, nothing is changed
	var kit = p.el
	if kit.get("mode") != null and kit.mode != 0 and kit.has_method("_release"):
		kit._release()                     # mid-swing: the tendril lets go, her momentum stays
	override_kit(kit_off)
	override_player(body_was)

	shield = Area3D.new()
	shield.name = "UltShield"
	shield.collision_layer = SHIELD_LAYER
	shield.collision_mask = 0
	shield.monitoring = false
	shield.monitorable = false
	shield.set_meta("owner_player", p)
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = shield_radius
	cyl.height = 0.5
	cs.shape = cyl
	cs.rotation.x = PI * 0.5          # flat face toward -Z (forward)
	shield.add_child(cs)
	shield.top_level = true
	p.add_child(shield)
	_was_floor = p.is_on_floor()


func end(clean: bool) -> void:
	if _ended:
		if not clean and is_instance_valid(arms):
			arms.queue_free()
		return
	_ended = true
	restore_all()
	if is_instance_valid(shield):
		shield.queue_free()
	guarding = false
	if is_instance_valid(p) and is_instance_valid(p.model):
		p.model.scale = _model_scale
	if is_instance_valid(arms):
		if clean:
			if not mirror:
				# the last fling: along her way, a little toward where she looks, a little up
				var v: Vector3 = p.velocity
				var look: Vector3 = p.cam_forward()
				var dir := look
				if v.length() > 4.0:
					dir = (v.normalized() * 0.65 + look * 0.35).normalized()
				dir = (dir + Vector3.UP * 0.28).normalized()
				p.velocity = v + dir * end_fling
				p.no_friction = maxf(p.no_friction, end_slick)
				arms.pull(1.0)
				_sound("launch_water", p.global_position, -2.0, 1.0)
				_rumble(0.3, 0.5, 0.2)
			arms.retract()
		else:
			arms.queue_free()


func lingering() -> bool:
	return is_instance_valid(arms) and not arms.done()


func anim_state() -> Dictionary:
	return {"ult_guard": guarding, "ult_grip": grip}


func fov_kick() -> float:
	var sp: float = p.velocity.length()
	return 2.6 * _pulse - 1.6 * _antic + 4.0 * smoothstep(34.0, speed_max, sp)


## For scripted players (tools/ult_water_measure.gd): can an arm be thrown, and how far.
func bot_hint() -> Dictionary:
	return {"ready": _cool <= 0.0 and active, "holding": holding + _flying(), "reach": reach, "links": links}


func _flying() -> int:
	var n := 0
	for i in N:
		if _state[i] == THROW and _pull[i] == 1:
			n += 1
	return n


# ---------------------------------------------------------------- physics

func physics(delta: float) -> void:
	_cool -= delta
	_buffer -= delta
	_leap_cd -= delta
	_brace_t -= delta
	_since_pull += delta
	_pulse = maxf(0.0, _pulse - delta * 3.2)
	_antic = maxf(0.0, _antic - delta * 9.0)
	var pos: Vector3 = p.global_position
	var v: Vector3 = p.velocity
	if v.length() > 2.5:
		_face = v.normalized()
	if mirror:
		_land(delta, pos, v)
		_grip_arrivals(pos)
		_mirror_let_go(delta, pos)
		_brace(delta, pos, v)
		_count()
		return
	_set_guard(Input.is_action_pressed("ult_guard"))
	var look: Vector3 = p.cam_forward()
	var wish: Vector3 = p.wish_dir
	var on_floor: bool = p.is_on_floor()

	# ---- the button: throw, wind, let go ----
	if Input.is_action_just_pressed("ability_1"):
		_buffer = press_buffer
	if _buffer > 0.0 and _cool <= 0.0:
		_buffer = 0.0
		_throw(pos, look)
	if _btn:
		if Input.is_action_pressed("ability_1") and _cur >= 0 and _state[_cur] != FREE and _pull[_cur] == 1:
			_btn_t += delta
			_wind = clampf((_btn_t - wind_delay) / wind_time, 0.0, 1.0)
		else:
			_btn = false
			if _wind > 0.0 and _cur >= 0 and _state[_cur] == HOLD and _pull[_cur] == 1:
				# the button was held and is let go: so is the hold, with a fling along her way
				if v.length() > 1.0:
					v += v.normalized() * wind_fling * _wind
				_let_go(_cur)
				_pulse = maxf(_pulse, 0.6 * _wind)
				_sound("launch_water", pos, -4.0, 1.1)
			_wind = 0.0
	if Input.is_action_just_pressed("ability_2"):
		for i in N:
			if _pull[i] == 1 and (_state[i] == HOLD or _state[i] == THROW):
				_let_go(i)

	# ---- arms landing: the grip ----
	var gripped := _grip_arrivals(pos)
	for i in gripped:
		var to: Vector3 = _target(i) - pos
		var d := to.length()
		var dir := to / maxf(d, 0.01)
		var sp := v.length()
		_goal[i] = minf(maxf(sp, speed_base) + chain_step, maxf(speed_max, sp)) * (guard_speed_mult if guarding else 1.0)
		_rope[i] = d
		var along := v.dot(dir)
		v += dir * clampf(_goal[i] - along, 0.0, kick)
		if on_floor:
			v.y = maxf(v.y, 5.0)         # off the ground, so it cannot hold her back
		links = links + 1 if (_since_pull < 1.5 and not on_floor) else 1
		_pulse = 1.0
		_rumble(0.25 + 0.2 * _speed_k(sp), 0.45 + 0.3 * _speed_k(sp), 0.12)

	# ---- the haul ----
	v = _haul(delta, pos, v, look, wish, on_floor)
	_count()
	grip = move_toward(grip, 1.0 if holding > 0 else 0.0, delta * 8.0)
	if holding > 0:
		_since_pull = 0.0
		arms.pull(0.7 + 0.3 * _wind)

	# ---- between pulls: the keys steer all of her speed ----
	var hv := Vector3(v.x, 0.0, v.z)
	if holding == 0 and not on_floor and wish != Vector3.ZERO and hv.length() > 6.0:
		var ang := hv.signed_angle_to(wish, Vector3.UP)
		if absf(ang) < 2.3:
			hv = hv.rotated(Vector3.UP, clampf(ang, -air_turn * delta, air_turn * delta))
		else:
			hv = hv.move_toward(Vector3.ZERO, air_brake * delta)
		v.x = hv.x
		v.z = hv.z
	if on_floor and hv.length() > 12.0:
		p.no_friction = maxf(p.no_friction, slick)      # the idle arms skate her along: the ground keeps no speed
		if links > 0 and holding == 0 and _since_pull > 0.5:
			links = 0

	# ---- the leap: the arms shove off what is under or beside her ----
	if Input.is_action_just_pressed("jump") and _leap_cd <= 0.0:
		var off := Vector3.ZERO
		if on_floor or not p.ray(pos, pos + Vector3.DOWN * (p.HALF_HEIGHT + leap_reach)).is_empty():
			off = Vector3.UP
		elif p.is_on_wall():
			off = (p.get_wall_normal() * 0.6 + Vector3.UP).normalized()
		if off != Vector3.ZERO:
			_leap_cd = leap_cooldown
			v.y = maxf(v.y, 0.0)
			v += off * leap_up
			if off.y > 0.99:
				v.y = maxf(minf(v.y, leap_up + 6.0), leap_up)
			v += wish * leap_forward
			arms.slam(p.feet(), off, 0.8)
			arms.pull(1.0)
			_sound("ult_water_slam", pos, -4.0, 1.1)
			_pulse = maxf(_pulse, 0.7)
			_sound("launch_water", pos, -3.0, 1.15)
			_rumble(0.25, 0.45, 0.14)

	var total := v.length()
	var cap := speed_max + wind_bonus + 3.0
	if total > cap:
		v *= move_toward(total, cap, overspeed_drag * delta) / total
	p.velocity = v
	_land(delta, pos, v)
	_brace(delta, pos, v)


func _speed_k(sp: float) -> float:
	return clampf((sp - speed_base) / maxf(speed_max - speed_base, 1.0), 0.0, 1.0)


## Where an arm hauls her to: a little off the surface it holds.
func _target(i: int) -> Vector3:
	return _anchor[i] + _normal[i] * hold_off


func _count() -> void:
	holding = 0
	for i in N:
		if _state[i] == HOLD and _pull[i] == 1:
			holding += 1


## Thrown arms whose flight is over take hold. Returns the ones that gripped this tick.
func _grip_arrivals(_pos: Vector3) -> Array:
	var got := []
	for i in N:
		if _state[i] == THROW:
			_timer[i] -= get_physics_dt()
			if _timer[i] <= 0.0:
				_state[i] = HOLD
				_held[i] = 0.0
				_fade[i] = -1.0
				if _pull[i] == 1:
					got.append(i)
					# the arm before it keeps pulling for a moment: the slingshot
					for k in N:
						if k != i and _pull[k] == 1 and _state[k] == HOLD and _fade[k] < 0.0:
							_fade[k] = overlap
					_sound("ult_water_latch", _anchor[i], 0.0, 0.94 + 0.16 * _speed_k(p.velocity.length()))
		elif _state[i] == FREE:
			_timer[i] -= get_physics_dt()
	return got


func get_physics_dt() -> float:
	return 1.0 / float(Engine.physics_ticks_per_second)


## The thrown arms haul. Returns her new velocity.
func _haul(delta: float, pos: Vector3, v: Vector3, look: Vector3, wish: Vector3, on_floor: bool) -> Vector3:
	var sum := Vector3.ZERO
	var goal := 0.0
	var wsum := 0.0
	_los_t -= delta
	var check := _los_t <= 0.0
	if check:
		_los_t = 0.1
	for i in N:
		if _state[i] != HOLD or _pull[i] != 1:
			continue
		_held[i] += delta
		var w := 1.0
		if _fade[i] >= 0.0:
			_fade[i] -= delta
			if _fade[i] <= 0.0:
				_let_go(i)
				continue
			w = _fade[i] / overlap
		var to: Vector3 = _target(i) - pos
		var d := to.length()
		var dir := to / maxf(d, 0.01)
		var sp := v.length()
		var vn := v / maxf(sp, 0.01)
		var tied := i == _cur and _btn and _wind > 0.0      # held on purpose: only the button lets go
		# ---- letting go ----
		var let := false
		var arrived := false
		if d < pass_dist:
			let = true
			arrived = true
		elif _held[i] > hold_time_max:
			let = true
		elif sling:
			if not tied and _held[i] > 0.25 and (vn.dot(dir) < -0.15 or look.dot(dir) < -0.5):
				let = true           # swung past it, or looking away from it
		elif _held[i] > 0.12 and sp > 8.0 and vn.dot(dir) < 0.0:
			let = true               # past it
		elif not tied and _held[i] > 0.15 and look.dot(dir) < look_off:
			let = true               # she has looked away: she is not held to a line she no longer wants
		if not let and check:
			# the hold is gone (a build crumbled), or rock has come between her and it
			var a: Vector3 = _anchor[i]
			var n: Vector3 = _normal[i]
			if p.ray(a + n * 0.4, a - n * 0.4).is_empty():
				let = true
			elif d > 3.0 and not p.ray(pos, pos + to * ((d - 1.2) / d)).is_empty():
				_held[i] += 0.25         # hauled against a corner: not for long
				if p.get_real_velocity().length() < 5.0:
					let = true
					v.y = maxf(v.y, 9.0)     # up and over what she is pressed against
		if let:
			if arrived:
				v = _deflect(i, v, look)
			_let_go(i)
			continue
		sum += dir * w
		goal += (_goal[i] + (wind_bonus * _wind if i == _cur else 0.0)) * w
		wsum += w
		if sling:
			_rope[i] = maxf(_rope[i] - _goal[i] * sling_reel * delta, 2.5)
			if d > _rope[i]:
				var out := -v.dot(dir)
				if out > 0.0:
					# taut: what would carry her away is bent round the hold, speed kept
					var spd := v.length()
					var tang := v + dir * out
					if tang.length() > 0.1:
						v = v.lerp(tang.normalized() * spd, 1.0 - exp(-18.0 * delta))
	_pull_dir = Vector3.ZERO
	if wsum <= 0.0:
		_stuck = 0.0
		return v
	var dirc := sum.normalized()
	goal /= wsum
	_pull_dir = dirc
	var side := wish - dirc * wish.dot(dirc)
	if not on_floor:
		v.y += p.gravity * p.el.gravity_scale() * delta * (sling_lift if sling else 1.0)    # the arm carries her
	if sling:
		if v.dot(dirc) < goal:
			v += dirc * pull_accel * delta
		v += side * pull_steer * 2.5 * delta
		var spd2 := v.length()
		if spd2 > goal + 4.0:
			v *= move_toward(spd2, goal + 4.0, 30.0 * delta) / spd2
	else:
		var off := 1.0 - (v.normalized().dot(dirc) if v.length() > 1.0 else 1.0)
		v = v.move_toward(dirc * goal + side * pull_steer, pull_accel * (1.0 + turn_boost * minf(off, 1.0)) * delta)
	# skim: hauled along the ground she is kept off it
	var down: Dictionary = p.ray(pos, pos + Vector3.DOWN * (p.HALF_HEIGHT + skim))
	if not down.is_empty() and down.normal.y > 0.3:
		var deficit: float = skim - (pos.y - p.HALF_HEIGHT - down.position.y)
		var want := deficit * 6.0
		if v.y < want:
			v.y = move_toward(v.y, want, 110.0 * delta)
	p.no_friction = maxf(p.no_friction, 0.2)
	p.steer_lock = maxf(p.steer_lock, 0.1)
	return v


## She has reached the hold with speed: the surface turns her along itself and not to a stop. A
## wall met head-on throws her where she looks along it, or up and over.
func _deflect(i: int, v: Vector3, look: Vector3) -> Vector3:
	var n: Vector3 = _normal[i]
	var sp := v.length()
	var into := -v.dot(n)
	if sp < 1.0 or into <= 0.0:
		return v
	var t := v + n * into
	if t.length() < sp * 0.5:
		var want := look + Vector3.UP * 0.9
		want -= n * want.dot(n)
		if want.length() < 0.1:
			want = Vector3.UP - n * n.y
		t = want
	if t.length() < 0.01:
		return v
	var out := t.normalized() * sp * arrive_keep + n * arrive_push
	out.y = minf(out.y, maxf(vault_max, v.y))
	return out


func _let_go(i: int) -> void:
	if _state[i] == FREE:
		return
	var was_pull := _pull[i] == 1
	_state[i] = FREE
	_pull[i] = 0
	_fade[i] = -1.0
	_timer[i] = 0.35 if was_pull else randf_range(0.08, 0.2)
	if is_instance_valid(arms):
		arms.let_go(i)
	if was_pull:
		if i == _cur:
			_cur = -1
		if not mirror:
			p.fx_event("ult_let", [i])
			_sound("water_release", p.global_position, -3.0, 1.0)


# ---------------------------------------------------------------- the throw

func _throw(pos: Vector3, look: Vector3) -> void:
	_cool = cooldown
	_antic = 1.0
	var found := _find_hold(pos, look)
	var i := _pick_arm(pos, found.position if found.ok else pos + look * 10.0)
	if i < 0:
		return
	if _state[i] != FREE:
		_let_go(i)
	if not found.ok:
		# nothing anywhere in reach (open sky over the void): the arm lashes out and comes back
		arms.lash(i, look, 26.0)
		_timer[i] = 0.5
		_sound("ult_water_throw", pos, -1.0, 1.1)
		return
	var at: Vector3 = found.position
	_anchor[i] = at
	_normal[i] = found.normal
	_pull[i] = 1
	_state[i] = THROW
	_fade[i] = -1.0
	_timer[i] = clampf(pos.distance_to(at) / throw_speed, throw_min, throw_max)
	_cur = i
	_btn = true
	_btn_t = 0.0
	_wind = 0.0
	arms.latch(i, at, found.normal, _timer[i], 1.0)
	p.fx_event("ult_arm", [i, at, found.normal])
	_sound("ult_water_throw", pos, 0.0, 1.0)


## The arm to throw: an idle one on the side the hold is on, front pairs first.
func _pick_arm(pos: Vector3, at: Vector3) -> int:
	var right: Vector3 = p.flat_forward().cross(Vector3.UP)
	var side := 1 if (at - pos).dot(right) >= 0.0 else 0
	var best := -1
	var best_score := -INF
	for i in N:
		if _pull[i] == 1 and (_state[i] == THROW or _state[i] == HOLD):
			continue
		var score := 0.0
		score += 4.0 if i % 2 == side else 0.0
		score -= float(i >> 1)
		score += 1.0 if _state[i] == FREE else 0.0
		if score > best_score:
			best_score = score
			best = i
	return best


## What the arm catches: what the crosshair is on; failing that the surface nearest to the
## crosshair in a widening cone; failing that anything at all in reach.
func _find_hold(pos: Vector3, look: Vector3) -> Dictionary:
	var aim: Dictionary = p.aim_ray(reach)
	if not aim.is_empty():
		return {"ok": true, "position": aim.position, "normal": aim.normal}
	var eye := pos + Vector3.UP * 0.6
	var right := look.cross(Vector3.UP)
	if right.length() < 0.05:
		right = p.flat_forward().cross(Vector3.UP)
	right = right.normalized()
	var up := right.cross(look).normalized()
	for r in cone.size():
		var ang := deg_to_rad(cone[r])
		var n: int = cone_rays[r]
		var best := {}
		var best_score := -INF
		for k in n:
			var az := TAU * (float(k) + 0.5 * (r % 2)) / float(n)
			var dir := (look * cos(ang) + (right * cos(az) + up * sin(az)) * sin(ang)).normalized()
			var hit: Dictionary = p.ray(eye, eye + dir * reach)
			if hit.is_empty():
				continue
			var d: float = eye.distance_to(hit.position)
			if d < 5.0:
				continue
			# the far ones and the high ones first: they carry her furthest
			var score := minf(d, 50.0) + 14.0 * dir.y
			if score > best_score:
				best_score = score
				best = hit
		if not best.is_empty():
			return {"ok": true, "position": best.position, "normal": best.normal}
	# anything at all: the ground ahead and below, then all round
	var flat: Vector3 = p.flat_forward()
	var nearest := {}
	var nd := INF
	for pitch in [-25.0, -50.0, -80.0, 20.0, 60.0]:
		for yaw in [0.0, 60.0, -60.0, 120.0, -120.0, 180.0]:
			var pr := deg_to_rad(pitch)
			var dir2 := flat.rotated(Vector3.UP, deg_to_rad(yaw)) * cos(pr) + Vector3.UP * sin(pr)
			var h2: Dictionary = p.ray(eye, eye + dir2 * reach)
			if not h2.is_empty():
				var d2: float = eye.distance_to(h2.position) * (1.0 + absf(yaw) / 120.0)
				if d2 < nd:
					nd = d2
					nearest = h2
		if not nearest.is_empty():
			return {"ok": true, "position": nearest.position, "normal": nearest.normal}
	return {"ok": false, "position": Vector3.ZERO, "normal": Vector3.UP}


# ---------------------------------------------------------------- the idle arms (looks only)

## Slow, or standing: the arms that haul nothing brace on what is near, like an octopus at rest.
## They carry no weight and move nothing.
func _brace(_delta: float, pos: Vector3, v: Vector3) -> void:
	var sp := v.length()
	var fwd := Vector3(_face.x, 0.0, _face.z)
	fwd = fwd.normalized() if fwd.length() > 0.1 else p.flat_forward()
	var rgt := fwd.cross(Vector3.UP)
	var moving := sp > 2.5
	# letting go: out of reach, left behind, too fast
	for i in N:
		if _state[i] != HOLD or _pull[i] == 1:
			continue
		var to: Vector3 = _anchor[i] - pos
		if to.length() > brace_reach * 1.15 or sp > brace_below + 4.0 or (moving and to.dot(fwd) < -2.2):
			_let_go(i)
	if guarding:
		# an arm that has finished hauling goes back into the shield
		for i in N:
			if _state[i] == FREE and _timer[i] <= 0.0:
				_state[i] = GUARD
				arms.guard(i, true)
		return
	if sp > brace_below or _brace_t > 0.0:
		return
	for k in N:
		var i := (k * 3 + 1) % N
		if _state[i] != FREE or _timer[i] > 0.0:
			continue
		var side := -1.0 if i % 2 == 0 else 1.0
		var pair := i >> 1
		var lead := v * 0.16
		lead.y = 0.0
		var ahead: float = [2.6, 1.2, -0.4, -1.8][pair] if moving else [2.0, 0.8, -0.8, -2.0][pair]
		var q: Vector3 = pos + lead + fwd * ahead + rgt * side * [1.5, 2.9, 3.1, 1.8][pair]
		var chest := pos + Vector3.UP * 0.2
		var hit := {}
		if p.ray(chest, q + Vector3.UP * 1.0).is_empty():
			hit = p.ray(q + Vector3.UP * 1.0, q + Vector3.DOWN * 4.5)
		if hit.is_empty():
			hit = p.ray(chest, chest + (rgt * side + fwd * 0.3 * ahead + Vector3.UP * 0.25).normalized() * brace_reach)
		if hit.is_empty():
			_timer[i] = 0.25
			continue
		var d: float = pos.distance_to(hit.position)
		if d < 1.3 or d > brace_reach:
			_timer[i] = 0.25
			continue
		_anchor[i] = hit.position
		_normal[i] = hit.normal
		_pull[i] = 0
		_state[i] = THROW
		_timer[i] = clampf(d / 60.0, 0.07, 0.16)
		arms.latch(i, hit.position, hit.normal, _timer[i], 0.0)
		_brace_t = brace_gap
		return


## Landing: every idle arm slams down.
func _land(delta: float, pos: Vector3, v: Vector3) -> void:
	var floor_now: bool
	if mirror:
		floor_now = not p.ray(pos, pos + Vector3.DOWN * (p.HALF_HEIGHT + 0.25)).is_empty()
	else:
		floor_now = p.is_on_floor()
	if floor_now and not _was_floor and _fall > 7.0:
		var k := clampf(_fall / 26.0, 0.35, 1.0)
		var g: Dictionary = p.ray(pos, pos + Vector3.DOWN * (p.HALF_HEIGHT + 1.0))
		arms.slam(g.position if not g.is_empty() else p.feet(), g.normal if not g.is_empty() else Vector3.UP, k)
		_sound("ult_water_slam", pos, lerpf(-7.0, 0.0, k), lerpf(1.12, 0.95, k))
		if not mirror:
			_rumble(0.2 + 0.2 * k, 0.3 + 0.4 * k, 0.16)
			_pulse = maxf(_pulse, 0.5 * k)
	_was_floor = floor_now
	_fall = maxf(-v.y, 0.0) if not floor_now else 0.0
	if delta <= 0.0:
		return


func _set_guard(on: bool) -> void:
	if on == guarding:
		return
	guarding = on
	if not mirror:
		p.fx_event("ult_guard", [on])      # other players see the shield (scripts/ultimates/remote.gd)
	if is_instance_valid(shield):
		shield.monitorable = on
	for i in N:
		if on:
			if _pull[i] == 1 and (_state[i] == HOLD or _state[i] == THROW):
				continue                    # the arms that haul keep hauling
			_state[i] = GUARD
			_pull[i] = 0
			arms.guard(i, true)
		elif _state[i] == GUARD:
			_state[i] = FREE
			_timer[i] = 0.1
			arms.guard(i, false)


# ---------------------------------------------------------------- feedback

func _sound(name: String, at: Vector3, gain_db: float, pitch: float) -> void:
	var root: Node = p.get_parent()
	var audio = root.get_node_or_null("Audio") if root != null else null
	if audio != null and audio.has_method("play"):
		name = Worn.sound(name, Worn.of(p))      # a skin may have its own
		if mirror:
			audio.play(name, at, gain_db - 5.0, pitch)
		else:
			audio.play(name, null, gain_db, pitch)


func _rumble(weak: float, strong: float, seconds: float) -> void:
	if mirror:
		return
	var root: Node = p.get_parent()
	var pad = root.get_node_or_null("Pad") if root != null else null
	if pad != null and pad.has_method("rumble"):
		pad.rumble(weak, strong, seconds)


# ---------------------------------------------------------------- other players' copies

## Effect events of this ult arriving from the player whose copy `body` is (see remote.gd).
## Nothing in `a` is trusted.
static func remote_fx(body, what: String, a: Array) -> bool:
	var h = body.get_node_or_null("UltMirror")
	if h == null or h.get("ult") == null or h.get("ending") == true or not h.ult.has_method("net_arm"):
		return true
	match what:
		"ult_arm":
			if a.size() == 3 and typeof(a[0]) == TYPE_INT and typeof(a[1]) == TYPE_VECTOR3 and typeof(a[2]) == TYPE_VECTOR3 \
					and a[0] >= 0 and a[0] < N and a[1].is_finite() and a[2].is_finite() and a[2].length() > 0.5:
				h.ult.net_arm(a[0], a[1], a[2].normalized())
		"ult_let":
			if a.size() == 1 and typeof(a[0]) == TYPE_INT and a[0] >= 0 and a[0] < N:
				h.ult.net_let(a[0])
	return true


func net_arm(i: int, at: Vector3, n: Vector3) -> void:
	if not mirror or not is_instance_valid(arms):
		return
	var d: float = p.global_position.distance_to(at)
	if d > reach * 1.6:
		return
	if _pull[i] == 1 and _state[i] != FREE and _anchor[i].distance_to(at) < 0.1:
		return                  # told again for somebody who just joined: it holds there already
	if _state[i] != FREE:
		_let_go(i)
	_anchor[i] = at
	_normal[i] = n
	_pull[i] = 1
	_state[i] = THROW
	_timer[i] = clampf(d / throw_speed, throw_min, throw_max)
	arms.latch(i, at, n, _timer[i], 1.0)
	_sound("ult_water_throw", p.global_position, 0.0, 1.0)
	_antic = 1.0


func net_let(i: int) -> void:
	if mirror and _pull[i] == 1:
		_let_go(i)


## A copy lets go by itself too, should the message be lost: passed, or held too long.
func _mirror_let_go(delta: float, pos: Vector3) -> void:
	var any := false
	for i in N:
		if _state[i] == HOLD and _pull[i] == 1:
			_held[i] += delta
			any = true
			if _held[i] > hold_time_max + 1.0 or pos.distance_to(_anchor[i]) < 1.5:
				_let_go(i)
	grip = move_toward(grip, 1.0 if any else 0.0, delta * 8.0)
	_pull_dir = Vector3.ZERO
	if any:
		arms.pull(0.8)
		var sum := Vector3.ZERO
		for i in N:
			if _state[i] == HOLD and _pull[i] == 1:
				sum += (_anchor[i] - pos).normalized()
		_pull_dir = sum.normalized()


## Someone just joined (ult_system.gd calls this for a moment): where the arms hold right now.
func announce() -> void:
	for i in N:
		if _pull[i] == 1 and _state[i] == HOLD:
			p.fx_event("ult_arm", [i, _anchor[i], _normal[i]])


# ---------------------------------------------------------------- visuals

func frame(delta: float) -> void:
	if not is_instance_valid(arms):
		return
	var look: Vector3 = p.cam_forward()
	var centre: Vector3 = p.visual_position() + Vector3.UP * 0.3 + look * shield_dist
	var sp: float = p.velocity.length()
	arms.guard_on = guarding
	arms.move_dir = _face
	arms.moving = move_toward(arms.moving, clampf(sp / 9.0, 0.0, 1.0) if active else 0.0, delta * 5.0)
	arms.trail = move_toward(arms.trail, smoothstep(14.0, 30.0, sp) if active else 0.0, delta * 4.0)
	arms.strain = _wind
	arms.update(delta, look, centre)
	if is_instance_valid(shield) and guarding:
		shield.global_transform = Transform3D(Basis.looking_at(look, Vector3.UP), centre)
	# the stretch: hauled, her body draws out along the pull
	var want := 0.0
	if active and _pull_dir != Vector3.ZERO:
		want = 0.1 + 0.1 * _pulse + 0.06 * _wind
	_stretch = lerpf(_stretch, want, 1.0 - exp(-14.0 * delta))
	if is_instance_valid(p.model):
		if _stretch > 0.003 and _pull_dir != Vector3.ZERO:
			var l: Vector3 = (p.model.global_transform.basis.orthonormalized().inverse() * _pull_dir).abs()
			p.model.scale = _model_scale * (Vector3.ONE + l * _stretch - (Vector3.ONE - l) * _stretch * 0.4)
		else:
			p.model.scale = _model_scale


# ---------------------------------------------------------------- blocking (hook for future modes)

## Is something travelling in a straight line from `from` to `to` stopped by the arms?
## Shield up: the disc in front of her. Otherwise: any arm that is not hauling.
func blocks(from: Vector3, to: Vector3) -> bool:
	if not active or not is_instance_valid(arms):
		return false
	if guarding:
		var look: Vector3 = p.cam_forward()
		var centre: Vector3 = p.global_position + Vector3.UP * 0.3 + look * shield_dist
		var da := (from - centre).dot(look)
		var db := (to - centre).dot(look)
		if (da > 0.0) != (db > 0.0) and absf(da - db) > 0.0001:
			var hit := from.lerp(to, da / (da - db))
			if hit.distance_to(centre) <= shield_radius:
				return true
	for i in N:
		if _pull[i] == 1 and (_state[i] == HOLD or _state[i] == THROW):
			continue
		var seg: Array = arms.segment(i)
		if seg.is_empty():
			continue
		var pts := Geometry3D.get_closest_points_between_segments(from, to, seg[0], seg[1])
		if pts[0].distance_to(pts[1]) < arm_block_radius:
			return true
	return false

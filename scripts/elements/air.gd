extends "res://scripts/elements/base.gd"
## AIR: stay off the ground. Extra jumps, a dash, a glide, and updrafts.

var extra_jumps := 2
var air_jump_speed := 16.5   # each air jump is much bigger than a ground jump (about 5 m)
var air_jump_push := 6.0     # forward speed each air jump adds
var dash_speed := 30.0
var glide_gravity := 0.12
var glide_fall := 2.5
var glide_speed := 20.0

var dash_add := 5.0          # m/s a dash adds when you are already fast ...
var dash_top := 50.0         # ... and it never takes you past this
var dash_wait := 0.3         # s between two dashes
var jump_cost := 5.0
var dash_cost := 22.0
var draft_cost := 40.0
var draft_wait := 4.0        # s between two updrafts: a fresh one stops shots (shot_cover.gd), so not without end
var draft_cd := 0.0

var jumps_left := 2
var air_dashes := 3      # dashes allowed before touching the ground again
var dashes_left := 3
var dash_cd := 0.0
var gliding := false
var dash_wind := 0.0     # seconds the last gust still blows along with you (dries what it passes)
var wind_from := Vector3.ZERO
var wind_t := 0.0
var storm_t := 0.0       # time to the next drying tick of the Eye of the Storm

# ---- visuals only (see scripts/looks/air/) ----
const AirFx = preload("res://scripts/looks/air/air_fx.gd")
const AirTrail = preload("res://scripts/looks/air/trail.gd")
var _trails: Array = []       # [left hand, right hand, body]
var _wisp_t := 0.0
var _glide_mix := 0.0


func title() -> String:
	return "AIR"


func help() -> Array:
	return [
		"Space      Double and triple jump in mid-air",
		"LMB        Gust dash: exactly where you look, or sideways with A, D or S held",
		"RMB (hold) Glide: fall slowly and float where you steer",
		"Q / Shift  Updraft: a column of rising air where you aim. Lasts 8 seconds, and stops shots for the first 2",
	]


func enter() -> void:
	jumps_left = extra_jumps
	for i in 3:
		var t = AirTrail.new()
		p.add_child(t)
		_trails.append(t)
	for i in 2:
		_trails[i].life = 0.9
		_trails[i].width = 0.15
		_trails[i].strength = 0.85
		_trails[i].swirl_radius = 0.3
		_trails[i].swirl_speed = -15.0 if i == 0 else 15.0
		_trails[i].swirl_phase = i * 2.0
	_trails[2].life = 0.22
	_trails[2].width = 0.34
	_trails[2].swirl_radius = 0.5
	_trails[2].swirl_speed = 20.0
	_trails[2].spread0 = 0.7


func exit() -> void:
	for t in _trails:
		if is_instance_valid(t):
			t.queue_free()
	_trails.clear()


## Visuals: glide ribbons off the hands, curled wisps, and a faint wind trail at speed.
func frame(delta: float) -> void:
	if _trails.size() < 3:
		return
	var pos: Vector3 = p.visual_position()
	var vel: Vector3 = p.velocity
	var speed := vel.length()
	var mb: Basis = p.model.global_transform.basis
	var right := mb.x.normalized()
	# Ribbons corkscrew around the direction of travel (see trail.gd).
	var fwd := vel / speed if speed > 1.0 else -mb.z.normalized()
	var ax := fwd.cross(Vector3.UP)
	ax = ax.normalized() if ax.length() > 0.05 else right
	var ay := ax.cross(fwd).normalized()
	# Ribbons are held to about 4.5 m whatever the speed, so they end before the chase camera
	# (5.5 m behind) instead of running into the lens.
	var keep := clampf(4.5 / maxf(speed, 1.0), 0.12, 0.5)
	var fast: bool = speed > 13.0 and not gliding
	_glide_mix = move_toward(_glide_mix, 1.0 if gliding else 0.0, delta * 5.0)
	for i in 2:
		var sgn := -1.0 if i == 0 else 1.0
		_trails[i].on = (gliding and speed > 3.0) or fast
		_trails[i].life = keep
		_trails[i].width = lerpf(0.28, 0.36, _glide_mix)
		_trails[i].strength = lerpf(clampf((speed - 13.0) / 10.0, 0.4, 0.8), 0.9, _glide_mix)
		_trails[i].push(pos + right * sgn * lerpf(0.5, 0.85, _glide_mix) + Vector3(0, lerpf(0.45, 0.35, _glide_mix), 0), delta, ax, ay)
	_trails[2].on = fast
	_trails[2].life = keep
	_trails[2].strength = clampf((speed - 13.0) / 10.0, 0.35, 0.8)
	_trails[2].push(pos + Vector3(0, 0.1, 0), delta, ax, ay)

	# Wind lines: curled streaks left in the world AHEAD and to the sides, so you (and then the
	# camera) fly past them rather than through them.
	_wisp_t -= delta
	if _wisp_t <= 0.0 and speed > 3.0 and (gliding or fast):
		_wisp_t = 0.3 if gliding else 0.2
		var a := randf() * TAU
		var rad := randf_range(1.7, 3.0) if gliding else randf_range(2.4, 3.8)
		var off := (ax * cos(a) + ay * maxf(sin(a), -0.2)) * rad
		AirFx.wisp(p.get_parent(), pos + fwd * speed * 0.3 + off, -fwd, randf_range(2.6, 3.8), 0.15 if gliding else 0.11, 0.9, 0.5, a + PI * 0.5)


func gravity_scale() -> float:
	return glide_gravity if gliding else 1.0


## Holding glide in the air stops the bar refilling, so an empty bar cannot be "pulsed" into a
## glide (it used to refill a sliver, glide a moment, and so fall three times slower than it should).
func can_regen() -> bool:
	return p.is_on_floor() or not Input.is_action_pressed("ability_2")


func air_jump() -> bool:
	if jumps_left <= 0 or not p.spend(jump_cost):
		return false
	jumps_left -= 1
	since_cast = 0.0
	p.velocity.y = air_jump_speed
	# Let an air jump redirect you a bit toward where you're steering.
	if p.wish_dir != Vector3.ZERO:
		var sp = maxf(p.hv().length() + air_jump_push, 8.0)
		p.set_hv(p.hv().lerp(p.wish_dir * sp, 0.8))
	AirFx.jump(p.get_parent(), p.feet(), p.velocity)
	Fx.wind(p.get_tree(), p.feet(), p.feet() + Vector3.DOWN * 1.5, 2.0, 0.3)
	p.fx_event("jump", [p.feet(), p.velocity])
	return true


func on_land(_vel: Vector3) -> void:
	jumps_left = extra_jumps


func physics(delta: float) -> void:
	if p.is_on_floor():
		jumps_left = extra_jumps
		dashes_left = air_dashes
	dash_cd -= delta
	draft_cd -= delta

	if Input.is_action_just_pressed("ability_1") and dash_cd <= 0.0 and dashes_left > 0 and p.spend(dash_cost):
		if not p.is_on_floor():
			dashes_left -= 1
		dash_cd = dash_wait
		since_cast = 0.0
		p.boost(0.7)
		var d = p.cam_forward()
		var sp: float = p.velocity.length()
		var vy: float = p.velocity.y
		p.velocity = d * maxf(sp, clampf(sp + dash_add, dash_speed, maxf(dash_top, dash_speed)))
		if sidestep():
			d = p.wish_dir
			p.velocity = d * maxf(p.hv().length(), dash_speed) + Vector3.UP * clampf(vy, -2.0, 6.0)
		dash_wind = 0.35
		wind_from = p.global_position
		wind_t = 0.1
		AirFx.dash(p.get_parent(), p.global_position, d, p.velocity.length())
		p.fx_event("dash", [p.global_position, d, p.velocity.length()])

	# The gust dries what it passes over: about half a puddle per pass.
	if dash_wind > 0.0:
		dash_wind -= delta
		wind_t -= delta
		if wind_t <= 0.0:
			wind_t = 0.1
			Fx.wind(p.get_tree(), wind_from, p.global_position, 2.4, 0.17)
			wind_from = p.global_position

	# The Eye of the Storm dries what its column stands on, as fast as an updraft does.
	storm_t -= delta
	if storm_t <= 0.0 and p.ult and p.ult.is_active() and p.ult.ult and p.ult.ult.has_method("cyclone_info"):
		storm_t = 0.25
		var eye: Dictionary = p.ult.ult.cyclone_info()
		if eye.active:
			Fx.wind(p.get_tree(), Vector3(eye.pos.x, eye.bottom, eye.pos.z), eye.pos, eye.radius, 0.13)

	var can_glide: bool = gliding or p.infinite_energy or p.energy >= 5.0  # needs a little energy to start
	gliding = Input.is_action_pressed("ability_2") and not p.is_on_floor() and can_glide and p.drain(8.0 * delta)
	vis_mode = "glide" if gliding else ""
	if gliding:
		p.velocity.y = maxf(p.velocity.y, -glide_fall)
		# The glide pushes the way you steer; with no key held you hang there instead of flying off.
		var f = p.wish_dir
		var v = p.hv()
		if f != Vector3.ZERO and v.dot(f) < glide_speed:
			p.set_hv(v + f * 22.0 * delta)

	if Input.is_action_just_pressed("ability_3") and draft_cd <= 0.0:
		var res = p.aim_ray(32.0)
		if res.is_empty():
			res = p.ray(p.global_position, p.global_position + Vector3.DOWN * 40.0)
		if not res.is_empty() and p.spend(draft_cost):
			draft_cd = draft_wait
			Fx.updraft(p.structures_root, res.position)
			since_cast = 0.0
			vis_target = res.position

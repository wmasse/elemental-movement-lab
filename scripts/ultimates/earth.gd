extends "res://scripts/ultimates/base.gd"
## EARTH ultimate: "STONE TIDE". Odo surfs a rolling wave of rock along the ground.
##
## The wave goes where you LOOK (it turns like something heavy: a capped turn rate), A / D
## lean it to the side, S holds it back. It follows the ground: slopes and ledges up to
## `step_height` are climbed, anything taller is a wall the wave breaks against (built earth in
## the way is swallowed, ice is shattered). Off a cliff edge there is no ground to push on, so
## he simply falls with his speed and the wave re-forms when he lands.
## Behind him a wall-high ridge of hex columns is left standing: real earth structures (they
## block, can be climbed, chipped and slammed like any pillar) that crumble after `ridge_life`.
## When it ends his speed carries; hold Space as it ends (or press it in the last
## `launch_window` seconds, or cancel with X while holding Space) to be thrown off the crest.
## Slamming (Q / Shift) dives off the wave and ends it.
##
## Movement is one closed loop: horizontal speed is steered toward `surf_speed`, height toward
## `ride_height` above the ground found by rays under and ahead of him. Both are capped, the
## body's own collision is never switched off, and the ridge only ever appears well behind
## him, so the ult cannot push him under terrain, wedge him or fly him away.

const Wave = preload("res://scripts/looks/ult_earth/wave.gd")
const Fx = preload("res://scripts/fx.gd")
const NetHook = preload("res://scripts/net/hook.gd")
const MIRROR_MODE := "tide"       # p.el.vis_mode while the surf is on
const MIRROR_NODE := "StoneTideMirror"
const MIRROR_REACH := 5.3         # m below the feet a copy looks for ground (ride_height + ground_reach)

# ---- how long ----
var ult_duration := 6.0           # s

# ---- the surf ----
var surf_speed := 34.0            # m/s the wave carries him at (earth runs ~10.5, slam dash is 27)
var start_speed := 14.0           # m/s he has at once when the wave comes up (if he was slower)
var surf_accel := 36.0            # m/s^2 up to surf speed
var brake_speed := 13.0           # m/s while S is held
var brake_accel := 34.0           # m/s^2 slowing down (S, or after being faster than the wave)
var max_speed := 40.0             # m/s: total speed, climbing included, never exceeds this
var steer_rate := 2.4             # rad/s: how fast the wave turns toward where you look (heavy)
var strafe_angle := 45.0          # deg: A / D point the wave this far off the look direction
var ride_height := 2.1            # m: his feet ride this far above the ground, on the crest
var height_gain := 7.0            # 1/s: how hard the height is corrected (vertical speed per metre of error)
var climb_max := 20.0             # m/s: fastest the wave lifts him (steep slopes, ledges)
var sink_max := 16.0              # m/s: fastest it lets him down
var step_height := 2.6            # m: ledges up to this are climbed; taller is a wall
var slope_allow := 1.2            # extra rise accepted per metre ahead (so steep slopes are not mistaken for walls)
var look_ahead := 0.28            # s: the ground is read this far ahead so climbs start early
var ground_reach := 3.2           # m: ground further below the ride height than this is "no ground" (falling)
var swallow_reach := 0.3          # s: built earth this far ahead (at the current speed, at least 3 m) is swallowed
var wall_turn := 7.0              # rad/s: meeting a wall, the wave swings round to run along it
var wall_memory := 0.35           # s the wall is remembered after the last touch (so the steering does not turn back into it)
var stuck_speed := 3.0            # m/s: slower than this against something ...
var corner_time := 0.12           # ... for this long (two walls meeting, a low overhang), the wave swings round and out of it ...
var corner_turn := 14.0           # rad/s of that swing
var corner_hold := 0.45           # s it then keeps to its way out before he steers again
var stuck_time := 0.9             # ... and for this long (no way out at all), the tide breaks: the ult ends cleanly
var ridge_headroom := 0.5         # m of free space needed above a ridge piece: under a build or an arch it is left out
var smash_ahead := 2.5            # m: ice is shattered around a point this far ahead...
var smash_radius := 3.6           # ...within this radius
var fov_extra := 4.0              # deg of extra field of view at full surf speed

# ---- the ridge left behind ----
var ridge_width := 4.0            # m: each piece is this wide and deep (square, like a pillar)
var ridge_height := 4.6           # m above the ground: wall-high
var ridge_spacing := 4.0          # m of travel between pieces (= width: an unbroken wall)
var ridge_gap := 9.5              # m: a piece only rises once he is this far from it (clear of him AND of the chase camera)
var ridge_life := 12.0            # s before a piece crumbles
var ridge_hp := 150.0             # same as a pillar
var ridge_rise := 0.25            # s a piece takes to rise
var ridge_max := 54               # most pieces one ult may raise (6 s at 32 m/s is 48)
var ridge_sink_max := 2.5         # m: on a slope a piece is sunk up to this much so its low side still stands in the ground
var ridge_linger := 1.6           # s after the end during which the last pieces may still rise

# ---- the end ----
var end_slick := 0.7              # s of low ground friction afterwards (momentum carries)
var launch_window := 1.0          # s: Space pressed this late in the ult also launches
var launch_up := 22.0             # m/s upward off the crest
var launch_forward := 6.0         # m/s added along the travel
var launch_speed_cap := 38.0      # m/s: horizontal speed after the launch never exceeds this

var wave                          # scripts/looks/ult_earth/wave.gd
var riding := false               # on the wave (false: in the air off it)
var speed := 0.0                  # m/s the wave is carrying him at
var lean := 0.0                   # -1 (turning left) .. 1 (turning right)
var braking := false
var pieces := 0                   # ridge pieces raised so far
var launched := false
var _dir := Vector3.FORWARD
var _ground := Vector3.ZERO       # last ground point under him
var _normal := Vector3.UP
var _clear := 0.0                 # feet above that ground
var _trail: Array = []            # [ground point, travel dir] waiting to become ridge pieces
var _since := 0.0                 # metres travelled since the last trail point
var _last_pos := Vector3.ZERO
var _jump_at := -99.0
var _tick := 0
var _ended := false
var _no_launch := false
var _linger_t := 0.0
var _was_riding := false
var _fov := 0.0
var _wall_n := Vector3.ZERO
var _wall_t := 0.0
var _stuck_t := 0.0
var _out := Vector3.ZERO          # the way out of a corner
var _out_t := 0.0                 # s left of keeping to it
var corners := 0                  # times it got out of one (for tests)


func title() -> String:
	return "STONE TIDE"


func help() -> String:
	return "X  Stone Tide: surf a wave of rock where you look, raising a ridge behind you. S brakes, hold Space as it ends to launch"


func duration() -> float:
	return ult_duration


func can_start() -> bool:
	return p.el_name == "earth"


func start() -> void:
	var hv: Vector3 = p.hv()
	_dir = p.flat_forward()
	if hv.length() > 6.0 and hv.normalized().dot(_dir) > 0.0:
		_dir = hv.normalized()
	speed = maxf(hv.dot(_dir), start_speed)
	_last_pos = p.global_position
	_since = ridge_spacing            # the first piece stands where the wave came up
	wave = Wave.new()
	wave.setup(p)
	p.add_child(wave)
	var g := _ground_under(p.global_position)
	if not g.is_empty():
		_ground = g.position
		_normal = g.normal
		wave.burst(g.position, g.normal)
	if "slamming" in p.el and p.el.slamming:
		p.el.slamming = false         # a dive turns straight into the surf


func end(clean: bool) -> void:
	if _ended:
		if not clean:
			_trail.clear()
			if is_instance_valid(wave):
				wave.queue_free()
		return
	_ended = true
	if not clean:
		_trail.clear()
		if is_instance_valid(wave):
			wave.queue_free()
		return
	p.no_friction = maxf(p.no_friction, end_slick)
	var want: bool = Input.is_action_pressed("jump") or elapsed - _jump_at <= launch_window
	if want and riding and not _no_launch:
		launched = true
		var hs := minf(maxf(speed + launch_forward, p.hv().length()), maxf(launch_speed_cap, speed))
		p.set_hv(_dir * hs)
		p.velocity.y = maxf(p.velocity.y, launch_up)
		if is_instance_valid(wave):
			wave.surge()
	if is_instance_valid(wave):
		wave.collapse(true)           # sinks and frees itself, whatever happens to this object


func lingering() -> bool:
	if is_instance_valid(wave) and not wave.is_queued_for_deletion() and not wave.done():
		return true
	return not _trail.is_empty() and _linger_t < ridge_linger


func anim_state() -> Dictionary:
	return {"ult_surf": riding, "ult_lean": lean, "ult_speed": clampf(speed / surf_speed, 0.0, 1.5),
		"ult_brake": braking}


func fov_kick() -> float:
	return _fov


# ---------------------------------------------------------------- physics

func physics(delta: float) -> void:
	var kit = p.el
	if "slamming" in kit and kit.slamming:
		_no_launch = true             # the kit's dive takes over
		finish()
		return
	hold_energy()
	# The kit's own "what am I doing" word travels to other players with every update (and to
	# the character as state["mode"]): it is how their machines know to draw the wave (mirror()).
	kit.vis_mode = MIRROR_MODE
	_tick += 1
	if Input.is_action_just_pressed("jump"):
		_jump_at = elapsed

	var pos: Vector3 = p.global_position

	# ---- steering: the wave turns toward the look direction at a capped rate ----
	var want_dir: Vector3 = p.flat_forward()
	var iv := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if absf(iv.x) > 0.1:
		want_dir = want_dir.rotated(Vector3.UP, -iv.x * deg_to_rad(strafe_angle))
	braking = iv.y > 0.5
	_wall_t -= delta
	_out_t -= delta
	if _out_t > 0.0:
		want_dir = _out
	elif _wall_t > 0.0 and want_dir.dot(_wall_n) < 0.0:
		# a wall is there: he can steer along it or away from it, never into it
		var slid := want_dir - _wall_n * want_dir.dot(_wall_n)
		want_dir = slid.normalized() if slid.length() > 0.2 else _dir
	var ang := _dir.signed_angle_to(want_dir, Vector3.UP)
	var turn_step := (corner_turn if _out_t > 0.0 else steer_rate) * delta
	_dir = _dir.rotated(Vector3.UP, clampf(ang, -turn_step, turn_step))
	_dir.y = 0.0
	_dir = _dir.normalized()
	# how hard it is turning right now, as a share of the fastest it can turn
	lean = lerpf(lean, clampf(-ang / maxf(turn_step, 0.0001), -1.0, 1.0), minf(1.0, 8.0 * delta))

	# ---- how fast is he really going (a wall may have stopped him) ----
	# (measured from where the body actually went, so nothing that stops or moves it can fool us)
	var step := pos - _last_pos
	step.y = 0.0
	_last_pos = pos
	var along := maxf(step.dot(_dir) / maxf(delta, 0.001), 0.0)
	if elapsed > 0.2:
		speed = minf(speed, along + 3.0)

	# ---- the ground under him ----
	var g := _ground_under(pos)
	riding = not g.is_empty()
	var v: Vector3 = p.velocity
	if riding:
		_ground = g.position
		_normal = g.normal
		_clear = pos.y - p.HALF_HEIGHT - _ground.y
		var gt := _ground_ahead(pos, _ground.y)
		var target_y: float = gt + p.HALF_HEIGHT + ride_height
		var vy := clampf((target_y - pos.y) * height_gain, -sink_max, climb_max)
		if not p.is_on_floor():
			vy += p.gravity * kit.gravity_scale() * delta    # the body applies gravity before it moves
		v.y = vy
		var target := brake_speed if braking else surf_speed
		speed = move_toward(speed, target, (surf_accel if speed < target else brake_accel) * delta)
		if not _was_riding and elapsed > 0.2 and is_instance_valid(wave):
			wave.burst(_ground, _normal, 4.0)      # landed back on the ground: the wave re-forms
	else:
		_clear = ride_height
	_was_riding = riding

	var hv := _dir * speed
	v.x = hv.x
	v.z = hv.z
	if riding:
		# Never more than max_speed in total: a steep climb takes it out of the forward speed.
		var total := v.length()
		if total > max_speed:
			var room := sqrt(maxf(max_speed * max_speed - v.y * v.y, 16.0))
			v.x = _dir.x * minf(speed, room)
			v.z = _dir.z * minf(speed, room)
	# ---- something solid in the way: wash along it instead of grinding against it ----
	# (a lantern post, a tree, the corner of a wall: the tide parts around it; a wall met
	# square-on still stops it, and steering away is up to him)
	# The tide swings round to run ALONG a wall it meets (toward the side he is looking, or was
	# already heading), keeping its speed; it never grinds to a halt with the camera in the rock.
	if elapsed > 0.2 and p.is_on_wall():
		var wn: Vector3 = p.get_wall_normal()
		wn.y = 0.0
		if wn.length() > 0.3:
			_wall_n = wn.normalized()
			_wall_t = wall_memory
	if _out_t > 0.0:
		speed = maxf(speed, brake_speed)
		v.x = _dir.x * speed
		v.z = _dir.z * speed
	elif _wall_t > 0.0:
		var into := _dir.dot(_wall_n)
		if into < 0.0:
			var tangent := _dir - _wall_n * into
			if tangent.length() < 0.25:
				# met square-on: the side he is looking toward, else the side he was leaning
				tangent = _wall_n.cross(Vector3.UP)
				var pick: float = tangent.dot(p.flat_forward())
				if absf(pick) < 0.1:
					pick = -lean
				if pick < 0.0:
					tangent = -tangent
			_dir = _dir.slerp(tangent.normalized(), minf(1.0, wall_turn * delta))
			_dir.y = 0.0
			_dir = _dir.normalized()
			v.x = _dir.x * maxf(speed, brake_speed)
			v.z = _dir.z * maxf(speed, brake_speed)
			speed = maxf(speed, brake_speed)
	# A corner (two walls meeting: along the one is into the other) or a low overhang is not the end
	# of the ride: the wave swings round and comes out of it. Only with no way out (a pocket in the
	# rock) does the tide break and the ult end cleanly.
	var real_speed := Vector2(step.x, step.z).length() / maxf(delta, 0.001)
	_stuck_t = _stuck_t + delta if (elapsed > 0.4 and real_speed < stuck_speed) else 0.0
	if _stuck_t > corner_time and _out_t <= 0.0:
		_out = _way_out()
		_out_t = corner_hold
		corners += 1
	if _stuck_t > stuck_time:
		p.velocity = v
		_no_launch = true
		finish()
		return
	p.velocity = v
	p.no_friction = maxf(p.no_friction, 0.2)
	p.steer_lock = maxf(p.steer_lock, 0.2)

	# ---- what the wave does to things in its way ----
	if riding and _tick % 2 == 0:
		var front: Vector3 = _ground + _dir * smash_ahead + Vector3.UP * 0.5
		Fx.damage_radius(p.get_tree(), front, smash_radius, 999.0, "earth")     # shatters ice
	if riding:
		_swallow(pos)

	# ---- the ridge ----
	if riding and step.length() < 4.0:
		_since += step.length()
		if _since >= ridge_spacing:
			_since = 0.0
			_trail.append([_ground, _dir])
	_raise_ridge()


## Out of a corner: away from all the walls he touches together; if it is a roof that stops him,
## back the way he came.
func _way_out() -> Vector3:
	var away := Vector3.ZERO
	for i in p.get_slide_collision_count():
		var n: Vector3 = p.get_slide_collision(i).get_normal()
		if absf(n.y) < 0.6:
			n.y = 0.0
			n = n.normalized()
			if away.dot(n) < 0.9:          # (the same wall is often listed twice)
				away += n
	if away.length() < 0.3:
		return -_dir
	return away.normalized()


## The ground straight under him, if it is within reach of the wave.
func _ground_under(pos: Vector3) -> Dictionary:
	var hit := ray_down(p, pos, p.HALF_HEIGHT + ride_height + ground_reach)
	if hit.is_empty() and p.is_on_floor():
		# standing on it: there is ground, whatever the ray says
		return {"position": pos + Vector3.DOWN * p.HALF_HEIGHT, "normal": p.get_floor_normal(), "collider": null}
	if hit.is_empty() or hit.normal.y < 0.2:
		return {}
	return hit


## A ray straight down from `from`. A ray that runs exactly along the seam between two
## triangles of the ground can slip through it (it happens on grid lines such as x = 0), so a
## miss is tried again a hand's width to either side before it counts as "nothing there".
static func ray_down(body, from: Vector3, length: float) -> Dictionary:
	for off in [Vector3.ZERO, Vector3(0.11, 0.0, 0.07), Vector3(-0.09, 0.0, -0.13)]:
		var a: Vector3 = from + off
		var hit: Dictionary = body.ray(a, a + Vector3.DOWN * length)
		if not hit.is_empty():
			hit.position -= off
			return hit
	return {}


## Highest ground on the next stretch of the path that the wave can climb onto.
## Samples go outward; each may be at most a step (plus a slope allowance) above the last, and
## must be in plain sight of him: anything else is a wall, and the body's collision handles it.
func _ground_ahead(pos: Vector3, under: float) -> float:
	var best := under
	var prev := under
	var prev_d := 0.0
	var reach := maxf(speed * look_ahead, 2.5)
	# A steep face standing taller than a step is a wall: nothing beyond it counts.
	var eye := Vector3(pos.x, under + step_height + 0.3, pos.z)
	var wall: Dictionary = p.ray(eye, eye + _dir * reach)
	if not wall.is_empty() and wall.normal.y < 0.5:
		reach = eye.distance_to(wall.position) - 0.6
	for k in [0.35, 0.7, 1.0]:
		var d: float = reach * k
		if d < 0.3:
			break
		var top := Vector3(pos.x + _dir.x * d, maxf(pos.y, prev + p.HALF_HEIGHT) + step_height + 0.5, pos.z + _dir.z * d)
		if not p.ray(pos, top).is_empty():
			break
		var hit: Dictionary = p.ray(top, Vector3(top.x, under - 0.5, top.z))
		if hit.is_empty():
			continue
		var col = hit.collider
		if col != null and col.is_in_group("ice"):
			continue                   # about to be shattered
		var h: float = hit.position.y
		if h - prev > step_height + (d - prev_d) * slope_allow:
			break                      # a wall
		prev = h
		prev_d = d
		best = maxf(best, h)
	return best


## Built earth standing in the way (a pillar, his own ridge) is taken back into the tide: it
## crumbles. Ramps and anything else he can ride up are left alone.
func _swallow(pos: Vector3) -> void:
	var reach := maxf(speed * swallow_reach, 3.0)
	for h in [pos.y, _ground.y + step_height + 0.3, _ground.y + 0.6]:
		var a := Vector3(pos.x, h, pos.z)
		var hit: Dictionary = p.ray(a, a + _dir * reach)
		if hit.is_empty() or hit.normal.y > 0.5:
			continue
		var col = hit.collider
		if col != null and col.is_in_group("structure") and col.is_in_group("earth") and col.has_method("destroy"):
			col.destroy(false)


## Turn waiting trail points into ridge pieces, oldest first, once he is clear of them.
func _raise_ridge() -> void:
	if p.structures_root == null:
		_trail.clear()
		return
	var pos: Vector3 = p.global_position
	while not _trail.is_empty():
		if pieces >= ridge_max:
			_trail.clear()
			return
		var e: Array = _trail[0]
		var at: Vector3 = e[0]
		var flat := Vector3(pos.x - at.x, 0.0, pos.z - at.z)
		if flat.length() < ridge_gap:
			return
		_trail.pop_front()
		_piece(at, e[1])


func _piece(at: Vector3, dir: Vector3) -> void:
	# Stand it on whatever is there NOW (ice he rode over has shattered since).
	var hit: Dictionary = p.ray(at + Vector3.UP * 1.5, at + Vector3.DOWN * 8.0)
	if hit.is_empty() or hit.normal.y < 0.5:
		return
	var col = hit.collider
	if col != null and col.is_in_group("structure"):
		return                         # never stacked on a ramp, a pillar or ice
	if _someone_at(hit.position):
		return                         # never raised under or into a player (anyone's)
	# Something over this spot that the piece would rise into or through (a build that sits
	# above the ground: an ice path, a bridge of ramps; or an arch of the map): left out.
	var over: Dictionary = p.ray(hit.position + Vector3.UP * 0.3, hit.position + Vector3.UP * (ridge_height + ridge_headroom))
	if not over.is_empty():
		return
	var n: Vector3 = hit.normal
	var slope := sqrt(maxf(1.0 - n.y * n.y, 0.0)) / maxf(n.y, 0.3)
	var sink := clampf(snappedf(0.3 + slope * ridge_width * 0.5, 0.5), 0.5, ridge_sink_max)
	var size := Vector3(ridge_width, ridge_height + sink, ridge_width)
	var bs := Basis.looking_at(dir, Vector3.UP)
	var rest: Vector3 = hit.position + Vector3.UP * ((ridge_height - sink) * 0.5)
	var s = Fx.box_structure(p.structures_root, Transform3D(bs, rest - Vector3.UP * (ridge_height + 0.4)),
		size, "earth", ridge_hp, ridge_life, "pillar")
	Fx.rise(s, rest, ridge_rise)
	pieces += 1


## Is any player (this one or, online, anybody else's copy) standing where a ridge piece
## would come up? Such a piece is simply left out: a gap in the ridge, nobody lifted or buried.
func _someone_at(base: Vector3) -> bool:
	var bodies := [p]
	var net = NetHook.inst
	if net != null and is_instance_valid(net) and net.online:
		for id in net.peers:
			bodies.append(net.peers[id]["body"])
	var reach := ridge_width * 0.71 + 0.8
	for b in bodies:
		if b == null or not is_instance_valid(b) or not b.is_inside_tree():
			continue
		var d: Vector3 = b.global_position - base
		if Vector2(d.x, d.z).length() < reach and d.y > -ridge_sink_max - 1.0 and d.y < ridge_height + 1.5:
			return true
	return false


# ---------------------------------------------------------------- visuals

func frame(delta: float) -> void:
	if _ended:
		_linger_t += delta
		if _linger_t < ridge_linger:
			_raise_ridge()
		else:
			_trail.clear()
	var want_fov := fov_extra * clampf(speed / surf_speed, 0.0, 1.0) if active else 0.0
	_fov = lerpf(_fov, want_fov, minf(1.0, 4.0 * delta))
	if not is_instance_valid(wave):
		return
	var vis: Vector3 = p.visual_position()
	var ground := Vector3(vis.x, vis.y - p.HALF_HEIGHT - _clear, vis.z)
	wave.update(delta, ground, _dir, _normal, _clear, riding and active, lean)


# ---------------------------------------------------------------- other players' machines

## Draws the wave under ANOTHER player's body (a scripts/player.gd with remote = true) from
## nothing but what already travels with every network update: the kit's vis_mode ("tide"
## while surfing), the body's position and its velocity. Call it every rendered frame for a
## remote earth body; it creates, drives, sinks and frees its own node (a child of the body,
## so it can never outlive it). The ridge needs nothing: its pieces are ordinary built
## structures and are already shared.
static func mirror(body, delta: float) -> void:
	if body == null or not is_instance_valid(body) or not body.is_inside_tree():
		return
	var w = body.get_node_or_null(MIRROR_NODE)
	var on: bool = body.el != null and body.el_name == "earth" and body.el.vis_mode == MIRROR_MODE
	if w != null and w.is_collapsing():
		w.name = MIRROR_NODE + "Gone"       # finishing on its own; a new surf gets a new wave
		w = null
	if w == null:
		if not on:
			return
		w = Wave.new()
		w.setup(body)
		w.name = MIRROR_NODE
		w.set_meta("dir", Vector3.FORWARD.rotated(Vector3.UP, body.model.rotation.y))
		w.set_meta("clear", 0.0)
		w.set_meta("riding", false)
		body.add_child(w)
	if not on:
		if body.velocity.y > 10.0 and w.get_meta("riding"):
			w.surge()                       # thrown off the crest
		w.collapse(true)
		return
	var reach := MIRROR_REACH
	var pos: Vector3 = body.visual_position()
	var hv := Vector3(body.velocity.x, 0.0, body.velocity.z)
	var dir: Vector3 = w.get_meta("dir")
	if hv.length() > 2.0:
		dir = dir.slerp(hv.normalized(), minf(1.0, 10.0 * delta)).normalized()
		w.set_meta("dir", dir)
	var hit := ray_down(body, pos, body.HALF_HEIGHT + reach)
	var riding: bool = not hit.is_empty() and hit.normal.y > 0.2
	var clear: float = w.get_meta("clear")
	var normal := Vector3.UP
	if riding:
		clear = pos.y - body.HALF_HEIGHT - hit.position.y
		normal = hit.normal
		w.set_meta("clear", clear)
		if not w.get_meta("riding"):
			w.burst(hit.position, normal, 4.0)
	w.set_meta("riding", riding)
	w.update(delta, Vector3(pos.x, pos.y - body.HALF_HEIGHT - clear, pos.z), dir, normal, clear, riding, 0.0)

extends "res://scripts/dev/capture.gd"
## Base for the showcase-clip choreographies (tools/clips/clip_<element>.gd).
##
## A clip is a scripted run that drives the REAL player with REAL inputs (Input.action_press,
## look yaw / pitch), one decision per physics tick, closed loop: steer at the next waypoint,
## fire abilities on conditions (height, speed, distance), never on blind timers alone.
##
## Recorded with Godot's Movie Maker so every frame is rendered and timing is deterministic:
##   godot --path <project> --write-movie <out>.avi --fixed-fps 60 --resolution 1920x1080 \
##         -- --run=res://tools/clips/clip_<el>.gd --nomode --clip-meta=<out>.json
## (tools/record_clips.ps1 does all of it.) The same command with --headless and without
## --write-movie runs the identical choreography in a few seconds for telemetry:
##   add --clip-log to print position / speed / energy four times a second.
##
## The sidecar JSON holds the frame range of the take (the pre-roll before it is trimmed off
## by the encoder) and the highlight ranges used for the montage.

const DT := 1.0 / 60.0
const ACTIONS := ["move_forward", "move_back", "move_left", "move_right", "jump", "slide",
	"ability_1", "ability_2", "ability_3", "ability_4"]

var p
var world
var hud
var frame_n := 0            # rendered frames since this script started (= movie frame index)
var tick_n := 0
var takes: Array = []       # [first_frame, last_frame] of every shot; the rest is trimmed off
var take_start := -1        # >= 0 while a shot is being recorded
var highlights: Array = []  # [name, first_frame, last_frame]
var _hl_open := {}
var events: Array = []      # [frame, text] for the log
var pulses := {}
var meta_path := ""
var log_on := false
var failed := ""

# stats over the take
var st_max_speed := 0.0
var st_sum_speed := 0.0
var st_ticks := 0
var st_min_energy := 999.0
var st_slow_ticks := 0

# cinematic camera
enum { CAM_CHASE, CAM_FOLLOW, CAM_FIXED }
var cam_mode := CAM_CHASE
var cam_offset := Vector3.ZERO     # FOLLOW: offset from the player
var cam_heading_rel := false       # FOLLOW: offset is relative to the travel direction
var cam_look := Vector3(0, 0.6, 0) # point looked at, relative to the player
var cam_lead := 0.0                # look this many seconds ahead along the velocity
var cam_smooth := 6.0
var cam_fov := 62.0
var cam_fixed_pos := Vector3.ZERO
var _cam_pos := Vector3.ZERO
var _cam_aim := Vector3.ZERO
var _cam_heading := Vector3.FORWARD
var _cam_snap := true


func _ready() -> void:
	p = main.player
	world = main.world
	process_priority = 1000   # after the player, so the camera sees this frame's position
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--clip-meta="):
			meta_path = a.substr(12)
		if a == "--clip-log":
			log_on = true
	for c in main.get_children():
		if c.get("help_until") != null and c.get("help_lines") != null:
			hud = c
	run.call_deferred()


func _process(delta: float) -> void:
	frame_n += 1
	if hud != null:
		# Keep the controls list closed; the speed readout and energy bar stay.
		hud.help_until = 0.0
		hud.help_open = false
	_update_camera(delta)


# ---------------------------------------------------------------- ticking and input

func tick(n := 1) -> void:
	for i in n:
		for a in pulses.keys():
			pulses[a] -= 1
			if pulses[a] <= 0:
				Input.action_release(a)
				pulses.erase(a)
		await get_tree().physics_frame
		tick_n += 1
		_sample()


func _sample() -> void:
	if take_start >= 0:
		var sp: float = p.velocity.length()
		st_max_speed = maxf(st_max_speed, sp)
		st_sum_speed += sp
		st_ticks += 1
		st_min_energy = minf(st_min_energy, p.energy)
		if sp < 6.0:
			st_slow_ticks += 1
	if log_on and tick_n % 15 == 0:
		print("CLIP t=%5.2f pos=(%6.1f,%5.1f,%6.1f) hs=%4.1f vy=%5.1f sp=%4.1f floor=%s surf=%s en=%3.0f mode=%s yaw=%.2f pitch=%.2f" % [
			tick_n * DT, p.global_position.x, p.global_position.y, p.global_position.z,
			p.hv().length(), p.velocity.y, p.velocity.length(), "Y" if p.is_on_floor() else "n",
			p.surface, p.energy, str(p.el.vis().mode), p.yaw, p.pitch])


func press(a: String) -> void:
	pulses.erase(a)
	Input.action_press(a)


func release(a: String) -> void:
	pulses.erase(a)
	Input.action_release(a)


## Non-blocking tap: pressed now, released n ticks later.
func pulse(a: String, n := 3) -> void:
	Input.action_press(a)
	pulses[a] = n


func release_all() -> void:
	pulses.clear()
	for a in ACTIONS:
		Input.action_release(a)


## Run ticks until cond.call() is true. Returns false (and notes it) on timeout.
func until(cond: Callable, max_s := 6.0, each: Callable = Callable()) -> bool:
	var n := int(max_s * 60.0)
	for i in n:
		if cond.call():
			return true
		if each.is_valid():
			each.call()
		await tick()
	return cond.call()


func note(text: String) -> void:
	events.append([frame_n, text])
	if log_on:
		print("CLIP   >> f=%d t=%.2f %s  pos=(%.1f,%.1f,%.1f) sp=%.1f en=%.0f" % [frame_n, tick_n * DT, text,
			p.global_position.x, p.global_position.y, p.global_position.z, p.velocity.length(), p.energy])


func fail(text: String) -> void:
	if failed == "":
		failed = text
	note("FAIL " + text)


# ---------------------------------------------------------------- setup helpers

func setup(el: String, pos: Vector3, yaw := 0.0, pitch := -0.2) -> void:
	release_all()
	for c in p.structures_root.get_children():
		c.queue_free()
	await tick(2)
	if p.el_name != el:
		p.set_element(el)
	p.infinite_energy = false
	p.energy = p.max_energy
	p.regen_wait = 0.0
	teleport(pos)
	p.yaw = yaw
	p.pitch = pitch
	chase()
	await tick(10)
	p.energy = p.max_energy


func ground(x: float, z: float, above := 0.95) -> Vector3:
	var y := 0.0
	if world != null and world.has_method("height_at"):
		y = world.height_at(x, z)
	return Vector3(x, y + above, z)


func begin_take() -> void:
	take_start = frame_n
	note("TAKE START")


func end_take() -> void:
	if take_start < 0:
		return
	for k in _hl_open.keys():
		hl_end(k)
	takes.append([take_start, frame_n])
	take_start = -1
	note("TAKE END")


func hl_begin(hl_name: String) -> void:
	_hl_open[hl_name] = frame_n
	note("highlight " + hl_name)


func hl_end(hl_name: String) -> void:
	if _hl_open.has(hl_name):
		highlights.append([hl_name, _hl_open[hl_name], frame_n])
		_hl_open.erase(hl_name)


func done() -> void:
	release_all()
	end_take()
	var frames := 0
	for t in takes:
		frames += t[1] - t[0]
	var avg := st_sum_speed / maxf(1.0, st_ticks)
	print("CLIP RESULT length=%.2fs takes=%s avg_speed=%.1f max_speed=%.1f min_energy=%.0f slow=%.1fs %s" % [
		frames / 60.0, str(takes), avg, st_max_speed, st_min_energy, st_slow_ticks * DT,
		("FAILED: " + failed) if failed != "" else "OK"])
	for h in highlights:
		print("CLIP HL ", h[0], " ", h[1], "..", h[2], " (%.1fs)" % ((h[2] - h[1]) / 60.0))
	if meta_path != "":
		var f := FileAccess.open(meta_path, FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify({"takes": takes, "highlights": highlights, "failed": failed,
				"avg_speed": avg, "max_speed": st_max_speed, "events": events}, "  "))
			f.close()
	await tick(2)
	finish()


# ---------------------------------------------------------------- aiming and steering

func hspeed() -> float:
	return p.hv().length()


func hdist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func pos() -> Vector3:
	return p.global_position


func heading_to(target: Vector3) -> float:
	return heading_between(p.global_position, target)


func heading_between(a: Vector3, b: Vector3) -> float:
	var d := b - a
	return atan2(-d.x, -d.z)


## Point the crosshair exactly at a world position (accounts for the over-shoulder camera).
func aim_at(target: Vector3) -> void:
	for i in 5:
		var origin: Vector3 = p.global_position + Vector3(0, 0.7, 0) \
			+ Basis(Vector3.UP, p.yaw) * Basis(Vector3.RIGHT, p.pitch) * Vector3(0.7, 0.3, 0)
		var d: Vector3 = (target - origin).normalized()
		p.yaw = atan2(-d.x, -d.z)
		p.pitch = clampf(asin(d.y), -1.45, 1.3)


## Turn the look direction toward a heading / pitch at a limited rate (rad/s), like a hand on a mouse.
func turn(yaw_target: float, pitch_target: float, yaw_rate := 3.0, pitch_rate := 2.0) -> void:
	var dy := wrapf(yaw_target - p.yaw, -PI, PI)
	p.yaw += clampf(dy, -yaw_rate * DT, yaw_rate * DT)
	p.pitch = move_toward(p.pitch, clampf(pitch_target, -1.45, 1.3), pitch_rate * DT)


func turn_to(target: Vector3, pitch_target: float, yaw_rate := 3.0, pitch_rate := 2.0) -> void:
	turn(heading_to(target), pitch_target, yaw_rate, pitch_rate)


func yaw_err(target: Vector3) -> float:
	return absf(wrapf(heading_to(target) - p.yaw, -PI, PI))


# ---------------------------------------------------------------- cameras

func chase() -> void:
	cam_mode = CAM_CHASE
	player_camera()


## Camera that travels with the player. `offset` is in world axes, or (right, up, back) of the
## travel direction when heading_rel is true.
func follow(offset: Vector3, heading_rel := false, fov := 62.0, lead := 0.0, smooth := 6.0,
		look := Vector3(0, 0.6, 0)) -> void:
	cam_mode = CAM_FOLLOW
	cam_offset = offset
	cam_heading_rel = heading_rel
	cam_fov = fov
	cam_lead = lead
	cam_smooth = smooth
	cam_look = look
	_cam_snap = true
	_update_camera(0.0)


## Camera standing still in the world, turning to keep the player in frame.
func fixed(at: Vector3, fov := 55.0, lead := 0.0, smooth := 10.0, look := Vector3(0, 0.6, 0)) -> void:
	cam_mode = CAM_FIXED
	cam_fixed_pos = at
	cam_fov = fov
	cam_lead = lead
	cam_smooth = smooth
	cam_look = look
	_cam_snap = true
	_update_camera(0.0)


func _update_camera(delta: float) -> void:
	if cam_mode == CAM_CHASE or p == null:
		return
	var pp: Vector3 = p.visual_position()
	var v: Vector3 = p.velocity
	var flat := Vector3(v.x, 0, v.z)
	if flat.length() > 2.0:
		var h := flat.normalized()
		_cam_heading = h if _cam_snap else _cam_heading.slerp(h, minf(1.0, 3.0 * delta)).normalized()
	var want := cam_fixed_pos
	if cam_mode == CAM_FOLLOW:
		if cam_heading_rel:
			var right := _cam_heading.cross(Vector3.UP).normalized()
			want = pp + right * cam_offset.x + Vector3.UP * cam_offset.y - _cam_heading * cam_offset.z
		else:
			want = pp + cam_offset
	var aim := pp + cam_look + v * cam_lead
	var k := 1.0 if _cam_snap else minf(1.0, cam_smooth * delta)
	if cam_mode == CAM_FIXED:
		_cam_pos = want
	else:
		_cam_pos = _cam_pos.lerp(want, k)
	_cam_aim = _cam_aim.lerp(aim, 1.0 if _cam_snap else minf(1.0, 12.0 * delta))
	_cam_snap = false
	# keep the lens out of the terrain
	if world != null and world.has_method("height_at"):
		_cam_pos.y = maxf(_cam_pos.y, world.height_at(_cam_pos.x, _cam_pos.z) + 0.5)
	if _cam_pos.distance_to(_cam_aim) > 0.2:
		free_camera(_cam_pos, _cam_aim, cam_fov)


## Steer a flight (jet, glide, dash chains) toward a point: look where the velocity needs to go,
## over-correcting for the part of the velocity that is off line. `up` biases the look upward.
func fly_aim(target: Vector3, gain := 1.2, rate := 5.0, up := 0.0) -> void:
	var d: Vector3 = (target - p.global_position).normalized()
	var v: Vector3 = p.velocity
	var look := d
	if v.length() > 8.0:
		look = (d + (d - v.normalized()) * gain).normalized()
	look = (look + Vector3.UP * up).normalized()
	turn(atan2(-look.x, -look.z), asin(clampf(look.y, -1.0, 1.0)), rate, rate)


## Point on the Great Dune's centre line, `off` metres to the side (falls back to a flat guess).
func dune(s: float, above := 0.95) -> Vector3:
	if world != null and world.has_method("dune_point"):
		var d: Vector3 = world.dune_point(s)
		return d + Vector3.UP * above
	return Vector3(114, 10 + above, -72)

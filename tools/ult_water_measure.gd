extends "res://scripts/dev/capture.gd"
## Water: how fast is the normal kit in skilled hands, and how fast is the ultimate? A scripted
## player sets off from the spawn point along four headings, keeps to open ground (it turns away
## from cliffs and drops the way a player who knows the map would), and after 8 s turns 90 degrees.
##   godot --headless --fixed-fps 60 --path . -- --run=res://tools/ult_water_measure.gd --nomode --nopickups
##         --map=<map> --mode=swing|zip|ult [--secs=8] [--heads=0,90,180,270] [--waterult=yank|sling] [--trace]
##   swing  hold LMB to swing from whatever is overhead, let go on the way up; zip along when nothing is
##   zip    zip at the ground far ahead, let go at full speed, again
##   ult    the ultimate, played the way its controls ask (see _ult_bot); --oldult=<file.gd> runs an
##          earlier version of scripts/ultimates/water.gd kept outside the project instead
## Prints "WMEASURE | ..." lines: one per heading and a mean.

var mode := "swing"
var secs := 8.0
var heads := [0.0, 90.0, 180.0, 270.0]
var trace := false
var old_ult := ""
var p
var grabs := 0
var reach_sum := 0.0
var _wait := 0
var _held := ""
var _held_t := 0
var _n := 0
var _yaw := 0.0
var _thrown_yaw := 0.0


func run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--mode="): mode = a.substr(7)
		if a.begins_with("--secs="): secs = float(a.substr(7))
		if a.begins_with("--heads="):
			heads = []
			for s in a.substr(8).split(","):
				heads.append(float(s))
		if a == "--trace": trace = true
		if a.begins_with("--oldult="): old_ult = a.substr(9)
	await wait(1.0)
	p = player()
	p.set_element("water")
	await wait(0.3)
	var sums := [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	var best := 0.0
	for h in heads:
		var r: Array = await _one(h)
		for i in sums.size():
			sums[i] += r[i]
		best = maxf(best, r[0])
	var n := float(heads.size())
	print("WMEASURE | MEAN %s %s: avg %.1f m/s (best heading %.1f), top %.1f, path in %.0f s %.0f m, straight %.0f m, turn 90 deg %.2f s, grabs %.1f, between grabs %.2f s, line reach %.1f m, energy used %.0f" % [
		mode, _map(), sums[0] / n, best, sums[1] / n, secs, sums[2] / n, sums[3] / n, sums[4] / n, sums[5] / n,
		secs / maxf(sums[5] / n, 0.01), sums[6] / maxf(sums[5], 1.0), sums[7] / n])
	finish()


func _map() -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--map="):
			return a.substr(6)
	return "default"


func _tick() -> void:
	await get_tree().physics_frame


func _press(a: String) -> void:
	Input.action_press(a)
	_held = a
	_held_t = 0


func _let() -> void:
	if _held != "":
		Input.action_release(_held)
	_held = ""


func _one(head: float) -> Array:
	_let()
	for a in ["move_forward", "ability_1", "ability_2", "jump"]:
		Input.action_release(a)
	if p.ult.is_active():
		p.ult.end_ult(false)
	p.el.mode = 0
	teleport(p.spawn + Vector3.UP * 0.5)
	look(deg_to_rad(head), 0.0)
	p.energy = p.max_energy
	for i in 30:
		await _tick()
	Input.action_press("move_forward")
	if mode == "ult" and old_ult != "":
		# an earlier version of the ultimate, from a file outside the project (for the comparison)
		var u = load(old_ult).new()
		u.p = p
		u.sys = p.ult
		p.ult.ult = u
		p.ult._el_obj = p.el
		p.ult._el_name = p.el_name
		u.active = true
		u.time_left = u.duration()
		u.start()
	elif mode == "ult":
		p.ult.charge = 100.0
		Input.action_press("ultimate")
		await _tick()
		await _tick()
		Input.action_release("ultimate")
	grabs = 0
	reach_sum = 0.0
	_wait = 0
	_n = 0
	var e0: float = p.energy
	var spent := 0.0
	var e_prev := e0
	var p0: Vector3 = p.global_position
	var prev := p0
	var path := 0.0
	var top := 0.0
	var total := int(secs * 60.0)
	_yaw = deg_to_rad(head)
	while _n < total:
		if _n % 15 == 0:
			_nav()
		_bot(_yaw)
		await _tick()
		_n += 1
		var pp: Vector3 = p.global_position
		var step := pp.distance_to(prev)
		if step > 15.0:
			print("WMEASURE | (teleported / respawned at t=%.2f)" % (_n / 60.0))
		else:
			path += step
		prev = pp
		top = maxf(top, p.velocity.length())
		if p.energy < e_prev:
			spent += e_prev - p.energy
		e_prev = p.energy
		if trace and _n % 12 == 0:
			print("WMEASURE | t=%.2f pos=%s v=%.1f (%s) kit=%d e=%.0f anchor=%s cam=%s" % [_n / 60.0, pp.snapped(Vector3.ONE * 0.1), p.velocity.length(), p.velocity.snapped(Vector3.ONE * 0.1), p.el.mode, p.energy, p.el.anchor, p.cam.global_position])
	var straight := p0.distance_to(prev)
	# ---- the turn: look 90 degrees to the side at speed; how long until she is going that way?
	var sp0: float = p.hv().length()
	var new_yaw := _yaw + (PI * 0.5 if _clear(_yaw + PI * 0.5) >= _clear(_yaw - PI * 0.5) else -PI * 0.5)
	var want := Basis(Vector3.UP, new_yaw) * Vector3.FORWARD
	var turn := 4.0
	for i in 240:
		_bot(new_yaw)
		await _tick()
		_n += 1
		var hv: Vector3 = p.hv()
		if hv.length() > maxf(12.0, sp0 * 0.5) and hv.normalized().dot(want) > 0.94:
			turn = (i + 1) / 60.0
			break
	_let()
	Input.action_release("move_forward")
	print("WMEASURE | %s %s head %3.0f: avg %.1f m/s, top %.1f, path %.0f m, straight %.0f m, turn %.2f s (from %.0f m/s), grabs %d, energy used %.0f" % [
		mode, _map(), head, path / secs, top, path, straight, turn, sp0, grabs, spent])
	return [path / secs, top, path, straight, turn, float(grabs), reach_sum, spent]


## Metres of open way along a heading: nothing standing in it at body height, and ground under it.
func _clear(yaw: float) -> float:
	var dir := Basis(Vector3.UP, yaw) * Vector3.FORWARD
	var from: Vector3 = p.global_position + Vector3.UP * 2.5
	var far := 140.0
	var hit: Dictionary = p.ray(from, from + dir * far)
	if not hit.is_empty() and hit.normal.y < 0.5:
		far = from.distance_to(hit.position)
	var d := 20.0
	while d < far:
		var q := from + dir * d
		var g: Dictionary = p.ray(q + Vector3.UP * 40.0, q + Vector3.DOWN * 45.0)
		if g.is_empty():
			return d - 20.0
		d += 20.0
	return far


## Keep to open ground: the heading with the longest clear way, turning as little as that takes.
func _nav() -> void:
	var best := _yaw
	var best_score := _clear(_yaw)
	if best_score > 110.0:
		return
	for off in [0.35, -0.35, 0.7, -0.7, 1.1, -1.1, 1.6, -1.6, 2.3, -2.3, 3.14]:
		var sc := _clear(_yaw + off) - absf(off) * 22.0
		if sc > best_score + 8.0:
			best_score = sc
			best = _yaw + off
	_yaw = best


func _bot(yaw: float) -> void:
	_wait -= 1
	_held_t += 1
	match mode:
		"swing": _swing_bot(yaw)
		"zip": _zip_bot(yaw)
		"ult": _ult_bot(yaw)


## The normal kit, swinging: look up ahead and hold LMB; once on the rope look along the way; let go
## while rising. Nothing overhead (the cast did not take): zip at the ground far ahead instead.
func _swing_bot(yaw: float) -> void:
	var kit = p.el
	if kit.mode == 1:
		look(yaw, 0.12)
		if kit.mode_time > 0.45 and (p.velocity.y > 3.5 or kit.mode_time > 1.8):
			_let()
			_wait = 8
	elif kit.mode == 2:
		_zip_hold(yaw)
	elif _held != "":
		if _held_t < 3:
			return          # a press takes a tick or two to reach the kit
		var was := _held
		_let()
		if was == "ability_1":
			look(yaw, -0.1)
			_press("ability_2")
		else:
			_wait = 10
	elif _wait <= 0:
		look(yaw, 0.5)
		_press("ability_1")
		_count.call_deferred()


func _zip_bot(yaw: float) -> void:
	var kit = p.el
	if kit.mode == 2:
		_zip_hold(yaw)
	elif _held != "":
		if _held_t >= 3:
			_let()
			_wait = 10
	elif _wait <= 0:
		look(yaw, -0.1 if p.is_on_floor() else -0.22)
		_press("ability_2")
		_count.call_deferred()


func _zip_hold(yaw: float) -> void:
	var kit = p.el
	look(yaw, p.pitch)
	var d: float = p.global_position.distance_to(kit.anchor)
	if p.velocity.length() > 31.5 or kit.mode_time > 1.0 or d < 9.0:
		_let()
		_wait = 6


func _count() -> void:
	# counted one tick later, when the kit has answered the press
	for i in 3:
		await get_tree().physics_frame
	if p.el.mode != 0:
		grabs += 1
		reach_sum += p.global_position.distance_to(p.el.anchor)


## The ultimate. Old automatic arms: W is all there is. New aimed arms: see below.
func _ult_bot(yaw: float) -> void:
	var u = p.ult.ult
	if u == null:
		look(yaw, 0.0)
		return
	if not u.has_method("bot_hint"):
		look(yaw, 0.0)
		return
	# Aimed arms: throw at something far along the heading, a little above the horizon when there
	# is anything there, else the ground far ahead; throw again as soon as the last arm lets go.
	if Input.is_action_pressed("ability_1") and _held_t >= 2:
		_let()
	var hint: Dictionary = u.bot_hint()
	var turned := absf(angle_difference(yaw, _thrown_yaw)) > 0.5
	if _held == "" and _wait <= 0 and hint.ready and (hint.holding == 0 or turned):
		_thrown_yaw = yaw
		var pit := -0.16
		for try in [0.14, 0.05, -0.05, -0.12]:
			look(yaw, try)
			var hit: Dictionary = p.aim_ray(hint.reach)
			if not hit.is_empty() and hit.position.distance_to(p.global_position) > 18.0:
				pit = try
				break
		look(yaw, pit)
		_press("ability_1")
		grabs += 1
		var h2: Dictionary = p.aim_ray(hint.reach)
		if not h2.is_empty():
			reach_sum += h2.position.distance_to(p.global_position)
		_wait = 4
	else:
		look(yaw, p.pitch)

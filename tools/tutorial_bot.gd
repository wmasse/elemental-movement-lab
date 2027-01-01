extends "res://scripts/dev/capture.gd"
## Plays every element's tutorial to the end with simulated input (look angles + Input actions,
## normal energy) and proves that each step can be done, that no step completes by itself while
## the player stands still, and that skipping, the wrong-element prompt and the finish card work.
##
##   godot --headless --fixed-fps 60 --path <project> -- --tutorial=earth --run=res://tools/tutorial_bot.gd
##         [--only=fire,ice]  [--shots=<folder> --size=1600x900]  (windowed, real time, for pictures)
##
## Output: one "TUT ok/FAIL" line per step, then "TUT RESULT".

const LIMIT := 25.0                # seconds allowed per step
const ACTS := ["move_forward", "move_back", "move_left", "move_right", "jump", "slide", "ability_1",
	"ability_2", "ability_3", "ability_4", "ultimate", "tut_skip", "el_1", "el_2", "el_3", "el_4", "el_5"]

var t                              # the tutorial node
var p
var shots := ""
var only: Array = []
var fails := 0
var n_step := 0


func ticks(n := 1) -> void:
	for i in n:
		await get_tree().physics_frame


func off() -> void:
	for a in ACTS:
		Input.action_release(a)


func hit(a: String, n := 3) -> void:
	Input.action_press(a)
	await ticks(n)
	Input.action_release(a)
	await ticks(1)


func check(ok: bool, what: String) -> void:
	print("TUT ", "ok   " if ok else "FAIL ", what)
	if not ok:
		fails += 1


func pic(name: String) -> void:
	if shots != "":
		await shot("%s/%s.png" % [shots, name])


func open_step() -> bool:
	return not t.is_finished() and t.cheer <= 0.0


func land(max_t := 5.0) -> void:
	for i in int(max_t * 60):
		if p.is_on_floor():
			return
		await ticks()


## Go back to open ground between steps, so each step is tried from a plain start.
func home() -> void:
	off()
	for c in p.structures_root.get_children():
		if c.get("element") == "earth" or c is Area3D:
			c.queue_free()         # old pillars and updrafts would get in the way
	teleport(p.spawn)
	look(0.0, -0.2)
	p.energy = p.max_energy
	await ticks(20)


func aim(at: Vector3) -> void:
	for i in 4:                    # the camera is over the shoulder: settle the crosshair on it
		var d: Vector3 = (at - p.cam.global_position).normalized()
		look(atan2(-d.x, -d.z), asin(clampf(d.y, -1.0, 1.0)))
		await get_tree().process_frame
		await get_tree().process_frame


func run() -> void:
	t = main.get_node_or_null("Tutorial")
	p = player()
	if t == null:
		print("TUT FAIL no tutorial node: start with -- --tutorial=earth")
		finish()
		return
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots = a.substr(8)
		if a.begins_with("--size="):       # e.g. --size=1600x900; "full" = the whole screen
			if a.ends_with("full"):
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
			else:
				var wh := a.substr(7).split("x")
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
				DisplayServer.window_set_size(Vector2i(int(wh[0]), int(wh[1])))
		if a.begins_with("--only="):
			only = Array(a.substr(7).split(","))
	check(main.mode == null, "no time trial in the way")
	await wait(1.5)
	check(main.get_node_or_null("Pickups") == null, "no pickups in the way")
	var first := true
	for el in t.Launch.ORDER:
		if not only.is_empty() and not el in only:
			continue
		await home()
		if first:
			t.Launch.set_done("basics", false)
		t.Launch.set_done(el, false)
		t.begin(el, first)
		first = false
		await play(el)
	await extras()
	off()
	print("TUT RESULT steps=%d fails=%d" % [n_step, fails])
	finish()


func play(el: String) -> void:
	var skip_shown := false
	while not t.is_finished():
		var i: int = t.at
		var s: Dictionary = t.step()
		var need: Array = s["need"]
		n_step += 1
		await home()
		# Standing still for a moment must not complete anything.
		await ticks(40)
		var label := "%s %d/%d %s" % [el, i + 1, t.steps.size(), str(need)]
		if t.at != i or t.cheer > 0.0:
			check(false, label + " completed by itself")
			while t.at == i:
				await ticks()
			continue
		await pic("%s_%02d" % [el, i + 1])
		var t0 := Engine.get_physics_frames()
		while t.at == i and open_step() and Engine.get_physics_frames() - t0 < LIMIT * 60:
			await attempt(el, need, s)
			if open_step() and "--bot-log" in OS.get_cmdline_user_args():
				print("TUT try again: %s pos=%s v=%s mode=%s en=%.0f seen=%s held=%s target=%s" % [label,
					p.global_position, p.velocity, t.checks.mode, p.energy, t.checks.seen, t.checks.held, t.target])
			off()
			if open_step() and t.at == i:
				await land()
				p.energy = p.max_energy
				await home()
		var took := (Engine.get_physics_frames() - t0) / 60.0
		var ok: bool = t.at != i or t.cheer > 0.0
		check(ok, "%s  %.1f s" % [label, took])
		if not ok:
			t._finish_step(true)
			continue
		if not skip_shown:
			skip_shown = true
			await ticks(8)
			await pic("%s_done_tick" % el)
		while t.at == i:
			await ticks()
	check(t.Launch.is_done(el), el + " remembered as done")
	for k in 15 * 60:
		if not p.ult.is_active():
			break
		await ticks()
	await home()
	await ticks(30)
	await pic("%s_finish" % el)


## Done, or the attempt has run for `limit` seconds: stop pressing.
func going(limit: float, t0: int) -> bool:
	return open_step() and Engine.get_physics_frames() - t0 < limit * 60


func become(el: String) -> void:
	if p.el_name != el:
		await hit("el_%d" % (t.Launch.ORDER.find(el) + 1))


func attempt(el: String, need: Array, s: Dictionary) -> void:
	var want: String = s.get("el", el)
	if want != "any" and p.el_name != want:
		check(t.wrong_element() and t.say().contains("{el_"), "prompt leads back to " + want)
		await pic("%s_wrong_element" % el)
		await become(want)
		await ticks(5)
	var t0 := Engine.get_physics_frames()
	match need[0]:
		"travel":
			Input.action_press("move_forward")
			while going(5, t0):
				await ticks()
		"slide":
			Input.action_press("move_forward")
			await ticks(30)
			Input.action_press("slide")
			while going(4, t0):
				await ticks()
		"slide_jump":
			Input.action_press("move_forward")
			await ticks(30)
			Input.action_press("slide")
			await ticks(15)
			await hit("jump")
			await ticks(10)
		"stand_on":
			look(0.0, -1.1)
			await ticks(10)
			await hit("ability_1")
			while going(3, t0):
				await ticks()
		"thrown":
			look(0.0, -1.1)
			await ticks(10)
			Input.action_press("jump")
			await ticks(4)
			await hit("ability_1")
			await ticks(20)
		"ramp_off":
			look(0.0, -0.35)
			await ticks(10)
			await hit("ability_2")
			await ticks(15)
			Input.action_press("move_forward")
			while going(4, t0):
				await ticks()
		"element":
			await become(need[1])
			await ticks(3)
		"event":
			match need[1]:
				"slam":
					await hit("jump", 20)
					await hit("ability_3")
					await ticks(60)
				"sheet":
					look(0.0, -0.5)
					await ticks(10)
					await hit("ability_4")
				"dash":
					look(0.0, 0.1)
					await ticks(5)
					await hit("ability_3" if p.el_name == "ice" else "ability_1")
				"geyser":
					await hit("ability_3")
			await ticks(5)
		"shatter":
			await aim(t.target if t.target != null else p.feet())
			await hit("ability_1")
			await ticks(20)
		"skate":
			look(0.0, -0.2)
			Input.action_press("ability_1")
			while going(5, t0):
				await ticks()
		"climb":
			look(0.0, -0.2)
			Input.action_press("ability_1")
			await ticks(50)
			look(0.0, 0.2)
			while going(5, t0):
				await ticks()
		"wall_stop":
			Input.action_press("move_forward")
			await hit("ability_3")
			await ticks(8)
			await hit("ability_2")
			await ticks(60)
		"on_ice":
			look(0.0, -0.4)
			await ticks(10)
			await hit("ability_4")
			Input.action_press("move_forward")
			while going(4, t0):
				await ticks()
		"melt":
			await ticks(20)
			var at = t.target
			if at == null:
				return
			teleport(at + Vector3(0, 1.0, 0))
			look(0.0, -1.0)
			await ticks(15)
			await pic("%s_melt" % el)
			await hit("ability_2")
			await ticks(20)
		"air_jumps":
			await hit("jump")
			for k in 2:
				await ticks(15)
				await hit("jump")
			await ticks(5)
		"glide":
			await hit("jump")
			await ticks(12)
			await hit("jump")
			await ticks(20)
			Input.action_press("ability_2")
			while going(5, t0):
				await ticks()
		"updraft":
			look(0.0, -0.7)
			await ticks(10)
			await hit("ability_3")
			Input.action_press("move_forward")
			while going(5, t0):
				if p.velocity.y > 5.0:
					Input.action_release("move_forward")
				await ticks()
		"throw_glide":
			await become("earth")
			look(0.0, -1.1)
			await ticks(10)
			Input.action_press("jump")
			await ticks(4)
			await hit("ability_1")
			await ticks(15)
			await become("air")
			Input.action_release("jump")
			look(0.0, 0.0)
			Input.action_press("ability_2")
			await ticks(20)
			await pic("air_throw_glide")
			while going(5, t0):
				await ticks()
		"mode":
			match need[1]:
				"jet":
					look(0.0, 0.3)
					Input.action_press("ability_1")
				"hover":
					await hit("jump")
					Input.action_press("jump")
				"burn":
					look(0.0, 0.3)
					await hit("ability_3")
				"swing":
					await swing_ready()
					Input.action_press("ability_1")
			while going(4, t0):
				await ticks()
		"rocket":
			look(0.0, -1.2)
			await ticks(10)
			await hit("ability_2")
			await ticks(10)
		"fling":
			await swing_ready()
			Input.action_press("ability_1")
			await ticks(20)
			while going(6, t0):
				if p.velocity.y > 5.0:
					Input.action_release("ability_1")
				await ticks()
		"zip_arrive":
			await zip_ready()
			Input.action_press("ability_2")
			while going(5, t0):
				await ticks()
		"freeze":
			await ticks(20)
			if t.target == null:
				return
			await aim(t.target)
			await hit("ability_4")
			await ticks(10)
		"ult":
			check(p.ult.is_ready(), "ultimate is filled for the step")
			await hit("ultimate")
			while going(6, t0):
				await ticks()


## A swing needs rock in reach: turn to the on-screen marker and, if that is not enough, run
## toward it, as a player would.
func swing_ready() -> void:
	for k in 20:
		await ticks(14)
		if t.target == null:
			check(false, "the marker shows something to swing from")
			return
		if k == 0:
			await pic("water_marker")
		await aim(t.target)
		await ticks(2)
		if p.el._find_anchor(true).ok:
			print("TUT note: swing anchor %.0f m away after %d looks" % [p.global_position.distance_to(p.el._find_anchor(true).pos), k + 1])
			return
		Input.action_press("move_forward")
		await ticks(20)
		Input.action_release("move_forward")


func zip_ready() -> void:
	for far in 4:
		for k in 32:
			look(TAU * k / 32.0, 0.25)
			await ticks(3)
			var h: Dictionary = p.aim_ray(46.0)
			if not h.is_empty() and h.position.distance_to(p.global_position) > 12.0:
				return
		look(0.0, 0.0)
		Input.action_press("move_forward")
		await ticks(90)
		Input.action_release("move_forward")


## Hint, rebound key, hold-to-skip, card keys.
func extras() -> void:
	await home()
	t.begin("fire", false)
	t.step_time = 20.0
	await ticks(40)
	check(t.hint() != "", "hint appears when a step takes long")
	await pic("fire_hint")
	t.Settings.rebind("ability_1", 0, "k:%d" % KEY_G)
	check(t.key_text("ability_1") == "G", "prompt shows a rebound key")
	await ticks(10)
	await pic("fire_rebound")
	t.Settings.reset_binds()
	await wait(0.2)
	Input.action_press("toggle_help")
	await wait(0.1)
	Input.action_release("toggle_help")
	await wait(0.6)
	check(t.panel.hud.help_open, "the controls list still opens")
	await pic("fire_controls_open")
	await hit("toggle_help")
	await hit("tut_skip", 6)
	check(t.at == 0, "a tap does not skip")
	Input.action_press("tut_skip")
	await ticks(45)
	check(t.at == 1 and t.results[0] == "skipped", "holding skips one step")
	await ticks(60 * 8)
	check(t.is_finished(), "holding on skips to the end")
	check(t.element == "fire", "...and stops at the card")
	Input.action_release("tut_skip")
	await ticks(5)
	var nxt: String = t.next_element()
	await hit("tut_skip")
	await ticks(3)
	check(t.element == nxt and t.at == 0 and p.el_name == nxt, "next hero from the card: " + nxt)

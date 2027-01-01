extends "res://scripts/dev/capture.gd"
## Plays every element's tutorial to the end with simulated input (look angles + Input actions,
## normal energy) and proves that each step can be done, that no step completes by itself while
## the player stands still, and that skipping, the wrong-element prompt and the finish card work.
##
##   godot --headless --fixed-fps 60 --path <project> -- --tutorial=earth --run=res://tools/tutorial_bot.gd
##         [--only=fire,ice]  [--pad=air | --pad=all | --pad=none]  [--shots=<folder> --size=1600x900]  (windowed, real time, for pictures)
##
## Then the same with a controller: joypad events are injected (no controller needed) for the
## elements in --pad (default air), the skip button and the finish card. The card's last button
## leaves for the time trial, so the bot ends in a second scene that checks the normal game is whole.
##
## Output: one "TUT ok/FAIL" line per step, then "TUT RESULT".

const LIMIT := 25.0                # seconds allowed per step
const ACTS := ["move_forward", "move_back", "move_left", "move_right", "jump", "slide", "ability_1",
	"ability_2", "ability_3", "ability_4", "ultimate", "tut_skip", "el_1", "el_2", "el_3", "el_4", "el_5"]

var t                              # the tutorial node
var p
var shots := ""
var only: Array = []
var pad := false                   # press controller buttons instead of actions
var pad_els: Array = ["air"]
var _held := {}                    # controller buttons that are down
static var fails := 0
static var n_step := 0
static var left_by_card := false   # the finish card was used to go to the course


func ticks(n := 1) -> void:
	for i in n:
		await get_tree().physics_frame


## Press / let go of whatever the player would use for an action on the device in use.
func down(a: String) -> void:
	if pad:
		_button(a, true)
	else:
		Input.action_press(a)


func up(a: String) -> void:
	if pad:
		_button(a, false)
	else:
		Input.action_release(a)


func _button(a: String, on: bool) -> void:
	var tok := ""
	var value := 1.0
	if t.Settings.Pad.STICKS.has(a):
		tok = "t:%d" % t.Settings.Pad.STICKS[a][0]
		value = t.Settings.Pad.STICKS[a][1]
	elif t.BUTTONS.has(a):
		tok = t.BUTTONS[a]
	else:
		tok = t.Settings.pad_slots(a)[0]
	if tok == "":
		if on:
			check(false, "no controller button for " + a)
		return
	if on:
		_held[a] = true
	elif not _held.erase(a):
		return
	_send(tok, value if on else 0.0)


func _send(tok: String, value: float) -> void:
	var n := int(tok.substr(2))
	var e: InputEvent
	if tok.begins_with("j:"):
		e = InputEventJoypadButton.new()
		e.button_index = n
		e.pressed = value != 0.0
	else:
		e = InputEventJoypadMotion.new()
		e.axis = n
		e.axis_value = value
	e.device = 0
	Input.parse_input_event(e)


func off() -> void:
	for a in ACTS:
		up(a)


func hit(a: String, n := 3) -> void:
	down(a)
	await ticks(n)
	up(a)
	await ticks(1)


func tag(el: String) -> String:
	return ("pad_" if pad else "") + el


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
	if left_by_card:
		await after_card()
		return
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
		if a.begins_with("--pad="):
			pad_els = Array(a.substr(6).split(","))
	if pad_els == ["all"]:
		pad_els = t.Launch.ORDER.duplicate()
	words()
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
	if pad_els != ["none"]:
		await pad_pass()            # ends by leaving for the course: after_card() prints the result
		return
	result()


func result() -> void:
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
		await pic("%s_%02d" % [tag(el), i + 1])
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
			await pic("%s_done_tick" % tag(el))
		while t.at == i:
			await ticks()
	check(t.Launch.is_done(el), el + " remembered as done")
	for k in 15 * 60:
		if not p.ult.is_active():
			break
		await ticks()
	await home()
	await ticks(30)
	await pic("%s_finish" % tag(el))


## Done, or the attempt has run for `limit` seconds: stop pressing.
func going(limit: float, t0: int) -> bool:
	return open_step() and Engine.get_physics_frames() - t0 < limit * 60


func become(el: String) -> void:
	if pad:                         # a controller has no button per element: go round
		for k in 5:
			if p.el_name != el:
				await hit("el_next")
		return
	if p.el_name != el:
		await hit("el_%d" % (t.Launch.ORDER.find(el) + 1))


func attempt(el: String, need: Array, s: Dictionary) -> void:
	var want: String = s.get("el", el)
	if want != "any" and p.el_name != want:
		check(t.wrong_element() and t.say().contains("{el_cycle}" if pad else "{el_"), "prompt leads back to " + want)
		await pic("%s_wrong_element" % tag(el))
		await become(want)
		await ticks(5)
	var t0 := Engine.get_physics_frames()
	match need[0]:
		"travel":
			down("move_forward")
			while going(5, t0):
				await ticks()
		"slide":
			down("move_forward")
			await ticks(30)
			down("slide")
			while going(4, t0):
				await ticks()
		"slide_jump":
			down("move_forward")
			await ticks(30)
			down("slide")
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
			down("jump")
			await ticks(4)
			await hit("ability_1")
			await ticks(20)
		"ramp_off":
			look(0.0, -0.35)
			await ticks(10)
			await hit("ability_2")
			await ticks(15)
			down("move_forward")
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
			down("ability_1")
			while going(5, t0):
				await ticks()
		"climb":
			look(0.0, -0.2)
			down("ability_1")
			await ticks(50)
			look(0.0, 0.2)
			while going(5, t0):
				await ticks()
		"wall_stop":
			down("move_forward")
			await hit("ability_3")
			await ticks(8)
			await hit("ability_2")
			await ticks(60)
		"on_ice":
			look(0.0, -0.4)
			await ticks(10)
			await hit("ability_4")
			down("move_forward")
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
			down("ability_2")
			while going(5, t0):
				await ticks()
		"updraft":
			look(0.0, -0.7)
			await ticks(10)
			await hit("ability_3")
			down("move_forward")
			while going(5, t0):
				if p.velocity.y > 5.0:
					up("move_forward")
				await ticks()
		"throw_glide":
			await become("earth")
			look(0.0, -1.1)
			await ticks(10)
			down("jump")
			await ticks(4)
			await hit("ability_1")
			await ticks(15)
			await become("air")
			up("jump")
			look(0.0, 0.0)
			down("ability_2")
			await ticks(20)
			await pic(tag("air") + "_throw_glide")
			while going(5, t0):
				await ticks()
		"mode":
			match need[1]:
				"jet":
					look(0.0, 0.3)
					down("ability_1")
				"hover":
					await hit("jump")
					down("jump")
				"burn":
					look(0.0, 0.3)
					await hit("ability_3")
				"swing":
					await swing_ready()
					down("ability_1")
			while going(4, t0):
				await ticks()
		"rocket":
			look(0.0, -1.2)
			await ticks(10)
			await hit("ability_2")
			await ticks(10)
		"fling":
			await swing_ready()
			down("ability_1")
			await ticks(20)
			while going(6, t0):
				if p.velocity.y > 5.0:
					up("ability_1")
				await ticks()
		"zip_arrive":
			await zip_ready()
			down("ability_2")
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
		down("move_forward")
		await ticks(20)
		up("move_forward")


func zip_ready() -> void:
	for far in 4:
		for k in 32:
			look(TAU * k / 32.0, 0.25)
			await ticks(3)
			var h: Dictionary = p.aim_ray(46.0)
			if not h.is_empty() and h.position.distance_to(p.global_position) > 12.0:
				return
		look(0.0, 0.0)
		down("move_forward")
		await ticks(90)
		up("move_forward")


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
	await tap("toggle_help", 0.2)
	check(not t.panel.hud.help_open, "...and closes")
	await hit("tut_skip", 6)
	check(t.at == 0, "a tap does not skip")
	down("tut_skip")
	await ticks(45)
	check(t.at == 1 and t.results[0] == "skipped", "holding skips one step")
	await ticks(60 * 8)
	check(t.is_finished(), "holding on skips to the end")
	check(t.element == "fire", "...and stops at the card")
	up("tut_skip")
	await ticks(5)
	var nxt: String = t.next_element()
	await hit("tut_skip")
	await ticks(3)
	check(t.element == nxt and t.at == 0 and p.el_name == nxt, "next hero from the card: " + nxt)
	# M would load the next map.
	_key(KEY_M)
	await wait(0.3)
	check(is_inside_tree() and main.get_node_or_null("Tutorial") == t, "M does not leave the tutorial")
	check(not t.panel.hud.general.any(func(row): return row[1] == "Restart run"), "no Restart run in the controls list")


func _key(k: Key) -> void:
	for on in [true, false]:
		var e := InputEventKey.new()
		e.keycode = k
		e.physical_keycode = k
		e.pressed = on
		Input.parse_input_event(e)


## Every key cap of every line must name something, on both devices.
func words() -> void:
	var was: bool = t.Settings.pad_mode
	for on_pad in [false, true]:
		t.Settings.pad_mode = on_pad
		var bad := []
		for el in t.Launch.ORDER:
			t.steps = t.Steps.of(el, true)
			t.element = el
			for i in t.steps.size():
				t.at = i
				for line in [t._words("say"), t._words("hint"), t.Steps.SKIP] + t.card_keys():
					for bit in line.split("{").slice(1):
						var cap: String = t.key_text(bit.get_slice("}", 0))
						if cap in ["", "unbound", "-"]:
							bad.append(line)
		check(bad.is_empty(), "every cap has a name, %s %s" % ["controller" if on_pad else "keyboard", bad])
	t.Settings.pad_mode = was
	t.begin("earth", true)


# ---------------------------------------------------------------- controller

func pad_pass() -> void:
	pad = true
	await home()
	t.begin("earth", true)
	check(not t.Settings.pad_mode and t.key_text("jump") == "Space", "keyboard prompts before the controller is touched")
	await hit("jump")
	check(t.Settings.pad_mode and t.key_text("jump") == "A", "prompts change with the first button")
	for el in pad_els:
		t.Launch.set_done(el, false)
		t.begin(el, el == pad_els[0])
		await play(el)
	await home()

	# Hold View to skip. It is also Restart run, which must not reach a running ultimate.
	t.begin("fire", false)
	p.ult.charge = 100.0
	await hit("ultimate")
	check(p.ult.is_active(), "Y starts the ultimate during the steps")
	await hit("tut_skip", 6)
	check(t.at == 0 and p.ult.is_active(), "a tap on View skips nothing and does not end the ultimate")
	down("tut_skip")
	await ticks(45)
	check(t.at == 1, "holding View skips one step")
	await ticks(60 * 6)
	check(t.is_finished() and t.element == "fire", "holding on skips to the card and stops there")
	up("tut_skip")
	await ticks(3)
	if p.ult.is_active():
		p.ult.end_ult(false)
	p.ult.charge = 100.0
	Input.action_press("ultimate")  # the card has taken Y: start it with the key
	await ticks(3)
	Input.action_release("ultimate")
	await ticks(3)
	check(p.ult.is_active() and not t.card_open(), "an ultimate hides the card")
	await hit("tut_play")
	await ticks(3)
	check(is_inside_tree() and t.is_finished(), "Y during an ultimate does not press the hidden card")
	if p.ult.is_active():
		p.ult.end_ult(false)
	await ticks(2)
	check(t.card_open(), "the card is back when it ends")
	await hit("tut_play")
	await ticks(5)
	check(is_inside_tree() and t.is_finished(), "the card ignores a press in its first moment")
	await ticks(40)

	# X = again, and only that.
	t.Fx.puddle(p.structures_root, p.feet())
	await ticks(3)
	var built: int = p.structures_root.get_child_count()
	p.ult.charge = 100.0
	await ticks(2)
	check(not InputMap.event_is_action(t.PadTable.event("j:3"), "ultimate"), "Y is off the ultimate while the card is up")
	await pic("pad_card")
	await hit("tut_again")
	await ticks(3)
	check(t.at == 0 and t.element == "fire", "X plays it again")
	check(built > 0 and p.structures_root.get_child_count() >= built, "...without clearing the builds")
	check(InputMap.event_is_action(t.PadTable.event("j:3"), "ultimate")
		and InputMap.event_is_action(t.PadTable.event("j:2"), "clear_builds"), "Y and X are back after the card")

	# View = next, Y = the course.
	await skip_all()
	var nxt: String = t.next_element()
	await hit("tut_skip")
	await ticks(3)
	check(t.element == nxt and t.at == 0 and p.el_name == nxt, "View goes to the next hero: " + nxt)
	await skip_all()
	p.ult.charge = 100.0
	left_by_card = true
	down("tut_play")                # the scene is replaced and this script with it
	await wait(3.0)                 # only still here if that did not happen
	left_by_card = false
	check(false, "Y leaves for the course")
	result()


func skip_all() -> void:
	down("tut_skip")
	await ticks(60 * 7)
	up("tut_skip")
	await ticks(40)
	check(t.card_open(), "at the card")


## The normal game after the tutorial: everything it borrowed is back.
func after_card() -> void:
	left_by_card = false
	await wait(0.5)
	var Table = load("res://scripts/input/pad_table.gd")
	check(t == null and main.mode != null, "Y leaves for the course")
	check(p.ult == null or not p.ult.is_active(), "...without firing the ultimate")
	for pair in [["restart_run", "j:4"], ["ultimate", "j:3"], ["clear_builds", "j:2"]]:
		check(InputMap.event_is_action(Table.event(pair[1]), pair[0]), "%s has its button back" % pair[0])
	var back := InputEventKey.new()
	back.physical_keycode = KEY_BACKSPACE
	check(InputMap.event_is_action(back, "restart_run"), "restart_run has its key back")
	result()

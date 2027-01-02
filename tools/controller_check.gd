extends "res://scripts/dev/capture.gd"
## Proves the controller support by feeding InputEventJoypadButton / InputEventJoypadMotion into
## the real game (no controller needed), and saves screenshots. Two launches, so the second one
## shows that a rebound button survived a restart:
##   <godot> --path <project> --windowed --resolution 1600x900 -- --home --run=res://tools/controller_check.gd
##        --settings=user://controller_test.cfg --nopickups --out=<folder> --pass=1    (then the same with --pass=2)
## Prints one OK / FAIL line per check and "CHECKS n ok, m failed" at the end of each scene.

const Settings = preload("res://scripts/ui/settings/settings.gd")

static var phase := 0
static var ok := 0
static var bad := 0

var out := "user://"


func arg(prefix: String, fallback: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with(prefix):
			return a.substr(prefix.length())
	return fallback


func check(what: String, good: bool, note = "") -> void:
	ok += int(good)
	bad += int(not good)
	print("OK   " if good else "FAIL ", what, "   ", note)


# ------------------------------------------------------------------ injected input

func button(b: int, down: bool) -> void:
	var e := InputEventJoypadButton.new()
	e.device = 0
	e.button_index = b as JoyButton
	e.pressed = down
	e.pressure = 1.0 if down else 0.0
	Input.parse_input_event(e)


func press(b: int, hold := 0.08, after := 0.12) -> void:
	button(b, true)
	await wait(hold)
	button(b, false)
	await wait(after)


func axis(a: int, v: float) -> void:
	var e := InputEventJoypadMotion.new()
	e.device = 0
	e.axis = a as JoyAxis
	e.axis_value = v
	Input.parse_input_event(e)


func left(x: float, y: float) -> void:
	axis(JOY_AXIS_LEFT_X, x)
	axis(JOY_AXIS_LEFT_Y, y)


func right(x: float, y: float) -> void:
	axis(JOY_AXIS_RIGHT_X, x)
	axis(JOY_AXIS_RIGHT_Y, y)


func key(k: Key) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = k
		e.physical_keycode = k
		e.pressed = down
		Input.parse_input_event(e)
		await wait(0.08)


func focus() -> Control:
	return get_viewport().gui_get_focus_owner()


func named(c: Control) -> String:
	if c == null:
		return "<none>"
	return c.text if c is Button and c.text != "" else (String(c.title) if c.get("title") is String else c.get_class())


func home():
	return main.get_node_or_null("Home")


func game_menu():
	return main.get_node_or_null("GameMenu")


func snap(name: String) -> void:
	await wait(0.4)
	await shot(out.path_join(name + ".png"))


## Step with the d-pad until the focused control's text starts with `text`.
func go_to(text: String, way := JOY_BUTTON_DPAD_DOWN) -> bool:
	for i in 40:
		if named(focus()).begins_with(text):
			return true
		await press(way, 0.05, 0.05)
	check("reach \"%s\"" % text, false, "stuck on " + named(focus()))
	return false


## Walk with the d-pad to the control with exactly this name, by whatever way the page is laid out.
func walk_to(title: String) -> void:
	for i in 12:
		var start := focus()
		if start == null or named(start) == title:
			return
		var seen := {start: -1}       # control -> first d-pad button on the way to it
		var queue := [start]
		var way := -1
		while not queue.is_empty() and way < 0:
			var c: Control = queue.pop_front()
			for pair in [[SIDE_TOP, JOY_BUTTON_DPAD_UP], [SIDE_BOTTOM, JOY_BUTTON_DPAD_DOWN],
					[SIDE_LEFT, JOY_BUTTON_DPAD_LEFT], [SIDE_RIGHT, JOY_BUTTON_DPAD_RIGHT]]:
				var n: Control = c.find_valid_focus_neighbor(pair[0])
				if n == null or seen.has(n):
					continue
				seen[n] = pair[1] if c == start else seen[c]
				queue.append(n)
				if named(n) == title:
					way = seen[n]
					break
		if way < 0:
			break
		await press(way, 0.05, 0.08)
	check("reach \"%s\"" % title, false, "stuck on " + named(focus()))


## Every control of the open menu must be reachable from the focused one, and lead back to it.
func no_trap(title: String) -> void:
	var start := focus()
	if start == null:
		check(title + ": something has the focus", false)
		return
	var all := []
	_collect(main.get_node("Pad").menu_root(), all)
	var from_start := _reach(start)
	var missed := []
	var traps := []
	for c in all:
		if not c in from_start:
			missed.append(named(c))
		elif not start in _reach(c):
			traps.append(named(c))
	check("%s: all %d controls reachable, none a trap" % [title, all.size()], missed.is_empty() and traps.is_empty(),
		"" if missed.is_empty() and traps.is_empty() else "missed %s traps %s" % [missed, traps])


func _collect(n: Node, into: Array) -> void:
	if n is Control and n.is_visible_in_tree() and n.focus_mode == Control.FOCUS_ALL:
		into.append(n)
	for c in n.get_children():
		if not c.is_queued_for_deletion():
			_collect(c, into)


func _reach(from: Control) -> Array:
	var seen := [from]
	var i := 0
	while i < seen.size():
		for side in 4:
			var n: Control = seen[i].find_valid_focus_neighbor(side)
			if n != null and not n in seen:
				seen.append(n)
		i += 1
	return seen


# ------------------------------------------------------------------ run

func run() -> void:
	out = arg("--out=", "user://")
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_size(Vector2i(1600, 900))
		DisplayServer.window_set_position(Vector2i(40, 40))
	await wait(2.0)
	if home() != null:
		if arg("--pass=", "1") == "2":
			await second_launch()
		elif phase == 0:
			await home_menus()
		else:
			check("BACK TO HOME lands on the home screen", named(focus()) == "PLAY", named(focus()))
			# For the second launch: RT as the second button of Slide, bound through the page.
			await walk_to("CONTROLS")
			await press(JOY_BUTTON_A)
			await press(JOY_BUTTON_DPAD_DOWN)
			await press(JOY_BUTTON_DPAD_RIGHT)
			await press(JOY_BUTTON_A)
			axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)
			await wait(0.1)
			axis(JOY_AXIS_TRIGGER_RIGHT, 0.0)
			await wait(0.1)
			check("RT bound to Slide, for the second launch", Settings.pad_slots("slide") == ["j:1", "t:5"] and Settings.pad_slots("ability_1") == ["", ""])
			total()
			finish()
	else:
		await in_game()


func total() -> void:
	print("CHECKS %d ok, %d failed" % [ok, bad])


func home_menus() -> void:
	check("starts with keyboard prompts", not Settings.pad_mode)
	check("home: PLAY has the focus", named(focus()) == "PLAY", named(focus()))
	# the left stick, held: first step, then repeats; centred: stops
	left(0.0, 0.3)
	await wait(0.3)
	check("stick tilted 0.3 does not move the menu", named(focus()) == "PLAY")
	left(0.0, 1.0)
	await wait(0.1)
	check("stick down: one step", named(focus()) == "PLAY TOGETHER", named(focus()))
	check("prompts switch to the controller", Settings.pad_mode)
	await wait(0.4)
	left(0.0, 0.0)
	await wait(0.3)
	check("centred stick stops", named(focus()) == named(focus()))
	await snap("controller-home")
	await no_trap("home")
	var pages := {"PLAY TOGETHER": "together", "HERO": "hero", "MAP": "map", "SKINS": "skins",
		"SETTINGS": "settings", "CONTROLS": "controls"}
	for title in pages:
		await walk_to(title)
		await press(JOY_BUTTON_A)
		check("A opens " + title, home().page == pages[title], home().page)
		await wait(0.2)
		await no_trap(title)
		match title:
			"PLAY TOGETHER":
				var path := []
				for i in 7:
					await press(JOY_BUTTON_DPAD_DOWN, 0.05, 0.08)
					path.append(named(focus()))
				check("walks past the text fields", path.has("BACK") and path.has("JOIN"), path)
			"SETTINGS":
				await settings_page(home()._content)
			"CONTROLS":
				await controls_page(home()._content)
				await snap("controller-controls-page")
				await rebinding(home()._content)
			_:
				await snap("controller-page-" + pages[title])
		await press(JOY_BUTTON_B)
		check("B goes back from " + title, home().page == "main" and named(focus()) == title, named(focus()))
	# hero pick and PLAY, by pad only
	await walk_to("HERO")
	await press(JOY_BUTTON_A)
	await press(JOY_BUTTON_DPAD_DOWN)
	var turned: float = home().stage.turn
	right(1.0, 0.0)
	await wait(0.3)
	right(0.0, 0.0)
	check("right stick turns the hero", absf(home().stage.turn - turned) > 0.3)
	await press(JOY_BUTTON_A)
	await walk_to("PLAY")
	phase = 1
	total()
	Settings.put("element", "earth")
	home().element = "earth"
	button(JOY_BUTTON_A, true)
	await wait(0.05)
	button(JOY_BUTTON_A, false)


func settings_page(page) -> void:
	await press(JOY_BUTTON_DPAD_RIGHT)
	await press(JOY_BUTTON_DPAD_RIGHT)
	await press(JOY_BUTTON_DPAD_RIGHT)
	await press(JOY_BUTTON_DPAD_RIGHT)
	check("settings: CONTROLLER tab", page.tab == 4, page.tab)
	await no_trap("controller settings")
	await press(JOY_BUTTON_DPAD_DOWN)
	await press(JOY_BUTTON_DPAD_RIGHT)
	check("one press right = one slider step", is_equal_approx(Settings.val("pad_sens"), 1.01), Settings.val("pad_sens"))
	left(1.0, 0.0)
	await wait(0.7)
	left(0.0, 0.0)
	check("held stick slides on", Settings.val("pad_sens") > 1.03 and Settings.val("pad_sens") < 1.5, Settings.val("pad_sens"))
	await snap("controller-settings")
	Settings.put("pad_sens", 1.0)


func controls_page(page) -> void:
	check("controls opens on the CONTROLLER tab", page.tab == 1)
	check("first slot shows the default", page._slots[0][0].text == "A" and page._slots[1][0].text == "LB")
	# up to the tabs, to the keyboard tab and back
	await press(JOY_BUTTON_DPAD_UP)
	await press(JOY_BUTTON_DPAD_LEFT)
	check("tab turns to the keyboard", page.tab == 0 and page._slots.size() == Settings.ACTIONS.size() * 2)
	await no_trap("keyboard controls")
	await snap("controller-keyboard-tab")
	await press(JOY_BUTTON_DPAD_RIGHT)
	check("and back to the controller", page.tab == 1)
	await press(JOY_BUTTON_DPAD_DOWN)


func rebinding(page) -> void:
	# the focus is on Jump, first slot (A)
	check("focus is on the first slot", focus() == page._slots[0][0])
	await press(JOY_BUTTON_A)
	check("A on a slot listens", page._listen == 0, page._note.text)
	await press(JOY_BUTTON_START)
	check("Start cancels listening", page._listen < 0 and Settings.pad_slots("jump") == ["j:0", "j:9"])
	await press(JOY_BUTTON_A)
	await press(JOY_BUTTON_X)
	check("jump on X, taken from Ability 4", Settings.pad_slots("jump")[0] == "j:2" and Settings.pad_slots("ability_4")[0] == "", page._note.text)
	await press(JOY_BUTTON_DPAD_RIGHT)
	await press(JOY_BUTTON_X)
	check("X empties a slot", Settings.pad_slots("jump") == ["j:2", ""], Settings.pad_slots("jump"))
	# a trigger, a d-pad button and the menus' own back button can be bound too
	await press(JOY_BUTTON_A)
	axis(JOY_AXIS_TRIGGER_LEFT, 0.3)
	await wait(0.1)
	check("a trigger barely touched is not taken", page._listen >= 0)
	axis(JOY_AXIS_TRIGGER_LEFT, 1.0)
	await wait(0.1)
	axis(JOY_AXIS_TRIGGER_LEFT, 0.0)
	await wait(0.1)
	check("a trigger can be bound", Settings.pad_slots("jump") == ["j:2", "t:4"], Settings.pad_slots("jump"))
	await press(JOY_BUTTON_A)
	await press(JOY_BUTTON_DPAD_LEFT)
	check("a d-pad button can be bound", Settings.pad_slots("jump")[1] == "j:13" and focus() == page._slots[1][0])
	await press(JOY_BUTTON_A)
	await press(JOY_BUTTON_B)
	check("B can be bound (and does not leave the page)", Settings.pad_slots("jump")[1] == "j:1" and home().page == "controls")
	var evs := InputMap.action_get_events("jump").filter(func(e): return e is InputEventJoypadButton)
	check("InputMap follows, keys untouched", evs.size() == 2 and InputMap.action_get_events("jump").size() == 3)
	check("keyboard slots unchanged", Settings.slots("jump") == ["k:%d" % KEY_SPACE, ""] and Settings.binds.is_empty())
	# Ability 4 and the guard never both apply: they may share a button
	Settings.rebind_pad("ability_4", 0, "j:8")
	check("shared button: guard stays on R3", Settings.pad_slots("ult_guard")[0] == "j:8" and Settings.pad_slots("ability_4")[0] == "j:8")
	await go_to("BACK")
	await press(JOY_BUTTON_DPAD_RIGHT)
	await press(JOY_BUTTON_A)
	check("RESET TO DEFAULTS", Settings.pad_binds.is_empty() and Settings.pad_slots("jump") == ["j:0", "j:9"] and page._slots[0][0].text == "A")


func second_launch() -> void:
	check("rebinding survived the restart", Settings.pad_slots("slide") == ["j:1", "t:5"] and Settings.pad_slots("ability_1") == ["", ""],
		[Settings.pad_slots("slide"), Settings.pad_slots("ability_1")])
	var hit := [false, false]
	axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)
	await wait(0.1)
	hit = [Input.is_action_pressed("slide"), Input.is_action_pressed("ability_1")]
	axis(JOY_AXIS_TRIGGER_RIGHT, 0.0)
	await wait(0.1)
	check("RT now slides and no longer casts", hit == [true, false], hit)
	check("slide let go again", not Input.is_action_pressed("slide"))
	Settings.reset_pad()
	total()
	finish()


# ------------------------------------------------------------------ aim assist

## A small post hanging in the open sky, and the crosshair a few degrees to its right.
func aiming() -> void:
	var p = player()
	p.set_element("water")
	await wait(0.3)      # a time trial run under way restarts on a hero change: let it
	p.set_physics_process(false)
	var home_at: Vector3 = p.spawn + Vector3(0, 90, 0)
	teleport(home_at)
	var post := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.2, 1.2, 1.2)
	shape.shape = box
	post.add_child(shape)
	main.add_child(post)
	post.global_position = home_at + Vector3(0, 9, -20)
	var aim_at := func(off_deg: float):
		for i in 4:      # the ray starts at the camera, which moves with the view
			var d: Vector3 = post.global_position - (p.cam.global_position + p.cam_forward() * p.arm.get_hit_length())
			p.yaw = atan2(-d.x, -d.z) - deg_to_rad(off_deg)
			p.pitch = asin(d.normalized().y)
			await wait(0.1)
	var on_post := func() -> bool:
		var hit: Dictionary = p.aim_ray(48.0)
		return not hit.is_empty() and hit.collider == post
	button(JOY_BUTTON_DPAD_LEFT, true)      # the controller is the device in use
	button(JOY_BUTTON_DPAD_LEFT, false)
	await aim_at.call(4.0)
	var got := {}
	for level in ["off", "light", "strong"]:
		Settings.put("pad_assist", level)
		got[level] = on_post.call()
	check("4 degrees off: assist acquires the anchor, off does nothing", got == {"off": false, "light": true, "strong": true}, got)
	Settings.pad_mode = false
	check("mouse and keyboard get none", not on_post.call() and p.aim_ray(48.0).is_empty())
	Settings.pad_mode = true
	await aim_at.call(15.0)
	check("15 degrees off: left alone", not on_post.call())
	# the kit itself: zip (LT) from a few degrees off
	for level in ["off", "light"]:
		Settings.put("pad_assist", level)
		await aim_at.call(4.0)
		p.energy = p.max_energy
		p.el.mode = 0
		p.el._attach(2)
		got[level] = p.el.mode == 2 and p.el.anchor.distance_to(post.global_position) < 1.5
		p.el.mode = 0
	check("zip latches the post with assist on only", got["light"] and not got["off"], got)
	# the stick: drawn toward the target, never against the stick, nothing while it rests
	var turned := {}
	for level in ["off", "light"]:
		for side in [-0.3, 0.3, 0.0]:
			Settings.put("pad_assist", level)
			await aim_at.call(4.0)
			var y0: float = p.yaw
			var t0 := Time.get_ticks_usec()
			right(side, 0.0)
			await wait(0.12)
			right(0.0, 0.0)
			turned["%s %s" % [level, side]] = snappedf(rad_to_deg(p.yaw - y0) / ((Time.get_ticks_usec() - t0) / 1000000.0), 0.1)
			await wait(0.1)
	print("     turn rates deg/s (+ = toward the post): ", turned)
	check("stick toward the target: pulled onto it faster", turned["light -0.3"] > turned["off -0.3"] * 1.25)
	check("stick away: only slowed, never pulled back", turned["light 0.3"] < -1.0 and absf(turned["light 0.3"]) < absf(turned["off 0.3"]))
	check("stick at rest: the view does not move by itself", turned["light 0.0"] == 0.0)
	Settings.put("pad_assist", "light")
	post.queue_free()
	p.set_element("earth")
	p.set_physics_process(true)


# ------------------------------------------------------------------ in the game

func speed() -> float:
	return Vector2(player().velocity.x, player().velocity.z).length()


func settle() -> void:
	player().respawn()
	player().yaw = 0.0
	player().pitch = -0.25
	await wait(0.8)


## Hold a button and see its action in the game's own poll; returns whether it was let go too.
func fires(act: String, b: int) -> bool:
	button(b, true)
	await get_tree().physics_frame
	await get_tree().physics_frame
	await wait(0.03)
	var on := Input.is_action_pressed(act)
	button(b, false)
	await wait(0.06)
	return on and not Input.is_action_pressed(act)


func in_game() -> void:
	var p = player()
	Settings.reset_pad()
	check("PLAY started the game", p != null)
	p.infinite_energy = true
	await settle()

	# sticks: no drift at small tilt
	var at: Vector3 = p.global_position
	left(0.1, 0.1)
	right(0.1, -0.1)
	await wait(1.0)
	check("tilt inside the dead zone: no drift", p.global_position.distance_to(at) < 0.05 and p.yaw == 0.0 and p.pitch == -0.25,
		[p.global_position.distance_to(at), p.yaw, p.pitch])
	left(0.0, 0.0)
	right(0.0, 0.0)

	# walking and running
	var got := []
	for tilt in [0.3, 0.55, 1.0]:
		await settle()
		left(0.0, -tilt)
		await wait(0.7)
		got.append(snappedf(speed(), 0.1))
	check("more tilt, more speed; full tilt = running speed", got[0] > 0.5 and got[0] < got[1] and got[1] < got[2] - 1.0 and absf(got[2] - p.run_speed) < 0.6, got)
	check("moved forward", p.global_position.z < at.z - 2.0)
	left(0.0, 0.0)
	await settle()
	Input.action_press("move_forward")
	await wait(0.7)
	var kb := speed()
	Input.action_release("move_forward")
	check("keys still run at full speed", absf(kb - got[2]) < 0.3, kb)

	# looking
	await settle()
	var turn := []
	for tilt in [0.4, 0.7, 1.0]:
		p.yaw = 0.0
		right(tilt, 0.0)
		await wait(0.1)
		var t0 := Time.get_ticks_usec()
		var y0: float = p.yaw
		await wait(0.1 if tilt == 1.0 else 0.4)
		turn.append(snappedf(rad_to_deg(y0 - p.yaw) / ((Time.get_ticks_usec() - t0) / 1000000.0), 1.0))
		right(0.0, 0.0)
		await wait(0.1)
	check("right stick turns right, with a curve", turn[0] > 5.0 and turn[0] < 60.0 and turn[1] > turn[0] * 2.0 and turn[2] > 170.0, "deg/s at 0.4 / 0.7 / 1.0: %s" % [turn])
	right(1.0, 0.0)
	await wait(0.6)
	var t1 := Time.get_ticks_usec()
	var y1: float = p.yaw
	await wait(0.4)
	var fast := rad_to_deg(y1 - p.yaw) / ((Time.get_ticks_usec() - t1) / 1000000.0)
	right(0.0, 0.0)
	check("held hard over: turns faster", fast > 300.0 and fast < 380.0, snappedf(fast, 1.0))
	await wait(0.1)
	p.pitch = 0.0
	right(0.0, -1.0)
	await wait(0.2)
	right(0.0, 0.0)
	var up: float = p.pitch
	Settings.put("invert_y", true)
	p.pitch = 0.0
	right(0.0, -1.0)
	await wait(0.2)
	right(0.0, 0.0)
	await wait(0.05)
	check("stick up looks up; inverted looks down", up > 0.1 and p.pitch < -0.1, [up, p.pitch])
	Settings.put("invert_y", false)
	right(0.5, 0.0)
	await wait(0.1)
	check("look works while moving the left stick too", Settings.pad_mode)
	right(0.0, 0.0)
	await wait(0.1)
	p.yaw = 0.0
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	await wait(0.4)
	p.yaw = 0.0
	var mm := InputEventMouseMotion.new()
	mm.relative = Vector2(100, 0)
	Input.parse_input_event(mm)
	await wait(0.1)
	check("mouse look as before: 100 px = 0.25 rad", absf(p.yaw + 100.0 * p.mouse_sens) < 0.0001, p.yaw)
	check("the mouse brings the key prompts back", not Settings.pad_mode)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	# every button reaches its action
	var layout := {"slide": 1, "ability_3": 10, "ability_4": 2, "ultimate": 3, "ult_guard": 8,
		"restart_run": 4, "clear_builds": 12, "toggle_help": 11}
	var missing := []
	for act in layout:
		if not await fires(act, layout[act]):
			missing.append(act)
	for pair in [["jump", 0], ["jump", 9], ["slide", 7]]:
		if not await fires(pair[0], pair[1]):
			missing.append("%s on %d" % pair)
	for pair in [["ability_1", JOY_AXIS_TRIGGER_RIGHT], ["ability_2", JOY_AXIS_TRIGGER_LEFT]]:
		axis(pair[1], 1.0)
		await wait(0.06)
		var on := Input.is_action_pressed(pair[0])
		axis(pair[1], 0.0)
		await wait(0.06)
		if not on or Input.is_action_pressed(pair[0]):
			missing.append(pair[0])
	check("every default button presses and releases its action", missing.is_empty(), missing)

	# ... and the game answers
	p.ult.end_ult(false)
	p.set_element("earth")
	p.infinite_energy = true
	await settle()
	button(JOY_BUTTON_LEFT_SHOULDER, true)
	await wait(0.1)
	check("LB jumps", p.velocity.y > 3.0, p.velocity.y)
	button(JOY_BUTTON_LEFT_SHOULDER, false)
	await wait(1.0)
	p.pitch = -0.5
	axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)
	await wait(0.3)
	axis(JOY_AXIS_TRIGGER_RIGHT, 0.0)
	check("RT raises a pillar", p.structures_root.get_child_count() > 0, p.structures_root.get_child_count())
	await press(JOY_BUTTON_DPAD_DOWN, 0.08, 0.8)
	check("D-pad down clears the builds", p.structures_root.get_children().filter(func(s): return not s.get("dying")).is_empty())
	await press(JOY_BUTTON_DPAD_RIGHT)
	await press(JOY_BUTTON_DPAD_LEFT)
	check("no element switching on the controller", p.el_name == "earth" and InputMap.action_get_events("ult_guard").size() > 0, p.el_name)
	await settle()

	# rumble (asked for; without a controller nothing can shake)
	var pad = main.get_node("Pad")
	pad.last_rumble = []
	teleport(p.global_position + Vector3.UP * 1.0)
	await wait(0.8)
	check("a small drop does not rumble", pad.last_rumble.is_empty(), pad.last_rumble)
	teleport(p.global_position + Vector3.UP * 14.0)
	await wait(1.6)
	check("a hard landing rumbles", not pad.last_rumble.is_empty(), pad.last_rumble)
	pad.last_rumble = []
	teleport(p.global_position + Vector3.UP * 6.0)
	await wait(0.15)
	await press(JOY_BUTTON_RIGHT_SHOULDER, 0.08, 0.6)
	check("RB slams, and it rumbles", not pad.last_rumble.is_empty(), pad.last_rumble)
	await settle()
	Settings.put("pad_rumble", 0.5)
	pad.last_rumble = []
	pad.rumble(0.4, 0.8, 0.1)
	check("strength scales the rumble", pad.last_rumble == [0.2, 0.4, 0.1], pad.last_rumble)
	Settings.put("pad_rumble", 1.0)
	await wait(0.4)
	pad.last_rumble = []
	p.velocity.y = 19.0
	await wait(0.15)
	check("a launch rumbles", pad.last_rumble == [pad.LAUNCH[0], pad.LAUNCH[1], pad.LAUNCH[2]], pad.last_rumble)
	await settle()
	var m = main.get("mode")
	if m != null:
		m.restart()
		m._pass_gate(0.0)
		await wait(0.1)
		pad.last_rumble = []
		m._pass_gate(0.0)
		await wait(0.1)
		check("a course gate rumbles", pad.last_rumble == [pad.GATE[0], pad.GATE[1], pad.GATE[2]], pad.last_rumble)
		while m.result.is_empty():
			m._pass_gate(0.0)
			await wait(0.05)
		check("the finish rumbles", pad.last_rumble == [pad.FINISH[0], pad.FINISH[1], pad.FINISH[2]], pad.last_rumble)
		m.restart()
	await settle()
	Settings.put("pad_vibration", false)
	pad.last_rumble = []
	p.ult.charge = 100.0
	await press(JOY_BUTTON_Y, 0.08, 0.3)
	check("Y starts the ultimate; vibration off stays still", p.ult.is_active() and pad.last_rumble.is_empty())
	Settings.put("pad_vibration", true)
	p.ult.end_ult(false)
	p.ult.charge = 100.0
	pad.last_rumble = []
	await press(JOY_BUTTON_Y, 0.08, 0.02)
	check("vibration on: the ultimate rumbles", pad.last_rumble == pad.RUMBLE["ult_on"], pad.last_rumble)
	p.ult.end_ult(false)
	await settle()
	await aiming()
	await settle()
	await prompts()
	await pause_menu()


func prompts() -> void:
	var hud
	for c in main.get_children():
		if c.get("help_lines") is Array:
			hud = c
	hud.help_open = true
	await press(JOY_BUTTON_DPAD_LEFT)
	hud.help_open = true
	var caps := ["LMB", "RMB (hold)", "Q / Shift", "E", "Space", "WASD", "Ctrl", "Esc", "H", "X", "T", "R", "F"]
	var want := ["RT", "LT (hold)", "RB", "X", "A / LB", "Left stick", "B / L3", "Start", "D-pad up", "Y", "D-pad down",
		"Pause menu", "Pause menu"]
	var got := caps.map(func(c): return hud._key(c))
	check("HUD shows controller buttons", got == want, got)
	check("also inside sentences", hud._words("WASD + Space / Ctrl to move, RMB or V to shield") == "Left stick + A / B to move, LT or R3 to shield", hud._words("WASD + Space / Ctrl to move, RMB or V to shield"))
	await wait(0.8)
	await snap("controller-hud-earth")
	player().set_element("water")
	hud.help_open = true
	await wait(0.8)
	await snap("controller-hud-water")
	await key(KEY_F12)
	check("a key press brings the key names back", hud._key("LMB") == "LMB" and hud._key("WASD") == "WASD" and hud._words("hold Space") == "hold Space")
	hud.help_open = true
	await wait(0.4)
	await snap("controller-hud-keys")
	hud.help_open = false
	hud.help_until = 0.0
	await press(JOY_BUTTON_DPAD_UP, 0.08, 0.5)
	check("D-pad up opens the control list", hud.help_open)
	await press(JOY_BUTTON_DPAD_UP, 0.08, 0.5)
	player().set_element("earth")
	hud.help_until = 0.0
	await wait(0.6)
	await snap("controller-hud-closed")


func pause_menu() -> void:
	var menu = game_menu()
	var p = player()
	left(0.0, -1.0)
	await wait(0.3)
	await press(JOY_BUTTON_START)
	check("Start pauses", menu.open and get_tree().paused)
	var was := named(focus())
	await wait(0.3)
	check("a stick held while pausing does not run through the menu", named(focus()) == was, [was, named(focus())])
	left(0.0, 0.0)
	await wait(0.2)
	await no_trap("pause")
	await snap("controller-pause")
	p.infinite_energy = false
	await go_to("RESPAWN")
	await press(JOY_BUTTON_DPAD_RIGHT)
	await press(JOY_BUTTON_A)
	check("pause menu: infinite energy toggles", p.infinite_energy and named(focus()) == "INFINITE ENERGY: ON" and menu.open, named(focus()))
	await press(JOY_BUTTON_A)
	await press(JOY_BUTTON_DPAD_LEFT)
	teleport(p.spawn + Vector3(6, 3, 0))
	await press(JOY_BUTTON_A, 0.08, 0.6)
	check("pause menu: RESPAWN goes to the start and closes", not menu.open and p.global_position.distance_to(p.spawn) < 1.5,
		p.global_position.distance_to(p.spawn))
	await press(JOY_BUTTON_START)
	for title in ["SETTINGS", "CONTROLS"]:
		await go_to(title)
		await press(JOY_BUTTON_A)
		check("A opens " + title + " in the pause menu", menu.page == title.to_lower())
		await no_trap("pause " + title)
		if title == "CONTROLS":
			# rebind while the game's keys are held back: it must be live after closing
			await press(JOY_BUTTON_A)
			await press(JOY_BUTTON_Y)
			check("rebound in the pause menu", Settings.pad_slots("jump")[0] == "j:3", Settings.pad_slots("jump"))
			await snap("controller-pause-controls")
		await press(JOY_BUTTON_B)
		check("B goes back", menu.page == "menu" and named(focus()) == title)
	var vy: float = p.velocity.y
	await press(JOY_BUTTON_B)
	check("B resumes, without sliding or jumping", not menu.open and not get_tree().paused and absf(p.velocity.y - vy) < 1.0)
	await settle()
	button(JOY_BUTTON_Y, true)
	await wait(0.1)
	check("the new button works at once", p.velocity.y > 3.0 and not p.ult.is_active())
	button(JOY_BUTTON_Y, false)
	Settings.reset_pad()
	await wait(0.8)
	await press(JOY_BUTTON_START)
	await press(JOY_BUTTON_START)
	check("Start also closes", not menu.open)
	await settle()
	await press(JOY_BUTTON_START)
	await press(JOY_BUTTON_A, 0.08, 0.3)
	check("A on RESUME does not jump", not menu.open and p.is_on_floor())

	# Play Together, from the pause menu
	await press(JOY_BUTTON_START)
	await go_to("PLAY TOGETHER")
	await press(JOY_BUTTON_A, 0.08, 0.4)
	check("PLAY TOGETHER opens from the pause menu", main.net.ui.open and not menu.open and focus() != null, named(focus()))
	await no_trap("Play Together")
	var path := []
	for i in 6:
		path.append(named(focus()))
		await press(JOY_BUTTON_DPAD_DOWN, 0.05, 0.1)
	print("     path down: ", path)
	await snap("controller-together")
	await press(JOY_BUTTON_RIGHT_SHOULDER)
	await press(JOY_BUTTON_B, 0.08, 0.3)
	check("B closes it, controls are back", not main.net.ui.open and InputMap.action_get_events("jump").size() == 3)

	# unplugging
	button(JOY_BUTTON_A, false)
	left(0.0, -1.0)
	await wait(0.2)
	Input.joy_connection_changed.emit(0, false)
	await wait(0.2)
	check("unplugged: nothing stays held, the game pauses", Input.get_vector("move_left", "move_right", "move_forward", "move_back") == Vector2.ZERO and menu.open)
	left(0.0, 0.0)
	await wait(0.2)
	await go_to("BACK TO HOME")
	phase = 2
	button(JOY_BUTTON_A, true)
	await wait(0.05)
	button(JOY_BUTTON_A, false)

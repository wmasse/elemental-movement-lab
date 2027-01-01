extends "res://tools/controller_check.gd"
## Proves, with injected controller events and real windows:
##   - the on-screen keyboard: types a name and an address on the home screen and joins that host
##   - CHANGE MAP in the pause menu: greyed out online, works offline
##   - after rebinding, every prompt in the game names the new key (and the button on a controller)
## Start a host first (never on the default port), for example:
##   <godot> --headless --path <project> -- --host --port=24985 --noupnp --name=Host
## then:
##   <godot> --path <project> --windowed --resolution 1600x900 -- --home --run=res://tools/menu_gaps_check.gd
##        --settings=user://menu_gaps_test.cfg --nopickups --out=<folder> --join-to=127.0.0.1:24985
## (the settings file is emptied at the end). Same output as controller_check.gd.

const Maps = preload("res://scripts/world/maps.gd")

static var joined := false
static var wanted_map := ""


func osk():
	return main.get_node_or_null("ScreenKeyboard")


## Walk the keys with the d-pad: down / up to the row, right / left to the key, then A.
func type_key(label: String) -> bool:
	var target: Button
	for b in osk().keys:
		if b.text == label:
			target = b
	if target == null:
		check("key " + label, false)
		return false
	for i in 24:
		var at := focus()
		if at == target:
			await press(JOY_BUTTON_A, 0.04, 0.04)
			return true
		var d: Vector2 = target.global_position - at.global_position
		if absf(d.y) > 4.0:
			await press(JOY_BUTTON_DPAD_DOWN if d.y > 0.0 else JOY_BUTTON_DPAD_UP, 0.03, 0.03)
		else:
			await press(JOY_BUTTON_DPAD_RIGHT if d.x > 0.0 else JOY_BUTTON_DPAD_LEFT, 0.03, 0.03)
	check("reach key " + label, false, named(focus()))
	return false


func type_text(t: String) -> void:
	for ch in t:
		await type_key("SPACE" if ch == " " else ch)


func run() -> void:
	out = arg("--out=", "user://")
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_size(Vector2i(1600, 900))
		DisplayServer.window_set_position(Vector2i(60, 60))
	await wait(2.0)
	if home() != null:
		await home_keyboard()
	elif not joined:
		joined = true
		await online()
	elif wanted_map != "" and phase == 1:
		phase = 2
		check("the chosen map is loaded", Maps.current_id() == wanted_map and main.world != null, Maps.current_id())
		check("and the game runs", not get_tree().paused and game_menu() != null and not game_menu().open)
		await in_game_keyboard()
		await rebound()
		Settings.reset_binds()
		Settings.reset_pad()
		total()
		finish()


func home_keyboard() -> void:
	await press(JOY_BUTTON_DPAD_DOWN)
	check("on PLAY TOGETHER", named(focus()) == "PLAY TOGETHER", named(focus()))
	await press(JOY_BUTTON_A)
	await snap("gap-together-pad")
	for i in 8:
		if focus() == home()._name_edit:
			break
		await press(JOY_BUTTON_DPAD_UP)
	check("the name field has the focus", focus() == home()._name_edit)
	# a keyboard user sees no change
	await key(KEY_ENTER)
	check("Enter on a field opens no keyboard", osk() == null)
	home()._name_edit.grab_focus()
	await press(JOY_BUTTON_A)
	check("A opens the keyboard", osk() != null and osk().keys.has(focus()), named(focus()))
	await no_trap("keyboard")
	for i in 20:
		await press(JOY_BUTTON_X, 0.03, 0.03)
	check("X empties the field", home()._name_edit.text == "")
	await press(JOY_BUTTON_Y)
	await type_key("M")
	await press(JOY_BUTTON_Y)
	await type_text("ia 2")
	check("typed a name", home()._name_edit.text == "Mia 2", home()._name_edit.text)
	await snap("gap-osk-name")
	await type_text("0123456789xyz")
	check("the field's length limit holds", home()._name_edit.text.length() == 16, home()._name_edit.text)
	for i in 11:
		await type_key("DELETE")
	await press(JOY_BUTTON_B)
	await wait(0.1)
	check("B closes the keyboard, not the page", osk() == null and home().page == "together" and focus() == home()._name_edit, named(focus()))
	check("the name stayed", home()._name_edit.text == "Mia 2", home()._name_edit.text)
	# a real key closes it and goes to the field
	await press(JOY_BUTTON_A)
	await key(KEY_ESCAPE)
	check("Esc closes only the keyboard", osk() == null and home().page == "together")
	for i in 12:
		if focus() == home()._addr_edit:
			break
		await press(JOY_BUTTON_DPAD_DOWN)
	await press(JOY_BUTTON_A)
	await type_text(arg("--join-to=", "127.0.0.1:24985"))
	check("typed the address", home()._addr_edit.text == arg("--join-to=", "127.0.0.1:24985"), home()._addr_edit.text)
	await snap("gap-osk-address")
	await type_key("DONE")
	await wait(0.1)
	check("DONE closes it", osk() == null and focus() == home()._addr_edit)
	for i in 8:
		if named(focus()) == "JOIN":
			break
		await press(JOY_BUTTON_DPAD_UP)
	total()
	button(JOY_BUTTON_A, true)
	await wait(0.05)
	button(JOY_BUTTON_A, false)


func online() -> void:
	for i in 60:
		if main.net.online:
			break
		await wait(0.25)
	await wait(1.0)
	check("joined the host by controller alone", main.net.online and main.net.peers.size() == 1, main.net.peers.size())
	check("with the typed name", main.net.my_name == "Mia 2", main.net.my_name)
	await press(JOY_BUTTON_START)
	var row: Button
	for b in game_menu().holder.get_children():
		if b is Button and b.text == "CHANGE MAP":
			row = b
	check("CHANGE MAP is greyed out online", row != null and row.disabled)
	await no_trap("pause online")
	await snap("gap-pause-online")
	await press(JOY_BUTTON_B)
	main.net.leave(true)
	await wait(0.5)
	await press(JOY_BUTTON_START)
	await go_to("CHANGE MAP")
	await snap("gap-pause-offline")
	await press(JOY_BUTTON_A)
	check("the map list opens on the current map", game_menu().page == "change map" and named(focus()).to_lower() == Maps.display_name(Maps.current_id()).to_lower(), named(focus()))
	await no_trap("map list")
	await snap("gap-pause-maps")
	await press(JOY_BUTTON_B)
	check("B goes back to the row", game_menu().page == "menu" and named(focus()) == "CHANGE MAP", named(focus()))
	await press(JOY_BUTTON_A)
	await press(JOY_BUTTON_DPAD_DOWN)
	for id in Maps.ids():
		if Maps.display_name(id).to_upper() == named(focus()):
			wanted_map = id
	check("another map is chosen", wanted_map != "" and wanted_map != Maps.current_id(), wanted_map)
	phase = 1
	total()
	button(JOY_BUTTON_A, true)
	await wait(0.05)
	button(JOY_BUTTON_A, false)


func in_game_keyboard() -> void:
	await press(JOY_BUTTON_START)
	await go_to("PLAY TOGETHER")
	await press(JOY_BUTTON_A, 0.08, 0.4)
	var ui = main.net.ui
	for i in 12:
		if focus() == ui.name_edit:
			break
		await press(JOY_BUTTON_DPAD_UP)
	await press(JOY_BUTTON_A)
	check("the keyboard opens in the Play Together menu", osk() != null and focus() != null and osk().keys.has(focus()))
	await wait(1.5)      # the list of found games refreshes underneath
	check("and keeps the focus", osk() != null and osk().keys.has(focus()), named(focus()))
	await type_text("x")
	check("the name is taken over while typing", main.net.my_name.ends_with("x"), main.net.my_name)
	await snap("gap-osk-in-game")
	await press(JOY_BUTTON_B)
	check("B closes only the keyboard", osk() == null and ui.open)
	await press(JOY_BUTTON_B)
	check("B again closes the menu", not ui.open)


func hud():
	for c in main.get_children():
		if c.get("help_lines") is Array:
			return c
	return null


func rebound() -> void:
	Settings.rebind("jump", 0, "k:%d" % KEY_J)
	Settings.rebind("slide", 0, "k:%d" % KEY_K)
	Settings.rebind("slide", 1, "")
	Settings.rebind("ultimate", 0, "m:%d" % MOUSE_BUTTON_XBUTTON1)
	Settings.rebind("toggle_help", 0, "k:%d" % KEY_TAB)
	Settings.rebind("restart_run", 0, "k:%d" % KEY_INSERT)
	Settings.rebind("restart_run", 1, "")
	Settings.rebind("move_back", 0, "k:%d" % KEY_G)
	Settings.rebind("ult_guard", 0, "k:%d" % KEY_B)
	Settings.rebind("toggle_energy", 0, "k:%d" % KEY_P)
	await key(KEY_F12)
	var h = hud()
	print("words: ", h._words("hold Space to rise, Ctrl to sink"), " | ", h._words("S brakes, hold Space as it ends to launch"),
		" | ", h._words("WASD + Space / Ctrl to move, RMB or V to shield"))
	check("sentences follow the keys", h._words("hold Space to rise, Ctrl to sink") == "hold J to rise, K to sink")
	check("untouched keys stay", h._words("RMB or LMB") == "RMB or LMB")
	for mode in ["keys", "pad"]:
		if mode == "pad":
			Settings.rebind_pad("jump", 0, "j:%d" % JOY_BUTTON_X)
			Settings.rebind_pad("jump", 1, "")
			Settings.rebind_pad("ultimate", 0, "j:%d" % JOY_BUTTON_LEFT_SHOULDER)
			await press(JOY_BUTTON_DPAD_LEFT)
			await press(JOY_BUTTON_DPAD_RIGHT)
		for el in ["earth", "air", "water"]:
			player().set_element(el)
			h.help_open = true
			await wait(0.7)
			await snap("gap-rebound-%s-%s" % [mode, el])
		h.help_open = false
		h.help_until = 0.0
		player().ult.charge = 100.0
		if player().get("infinite_energy") != null:
			player().infinite_energy = true
		await wait(0.8)
		await snap("gap-rebound-%s-closed" % mode)
		# the finish card, without running the course
		main.mode.result = {"time": 61.2, "element": "water", "new_best": true, "prev_best": -1.0, "medal": "silver", "practice": false}
		main.mode.result_stamp = Time.get_ticks_msec()
		main.mode.state = main.mode.FINISHED
		await wait(1.6)
		await snap("gap-rebound-%s-finish" % mode)
		main.mode.restart()
		await wait(0.3)

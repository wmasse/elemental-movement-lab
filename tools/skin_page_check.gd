extends "res://scripts/dev/capture.gd"
## Walks the skins page with real key and mouse events and saves pictures of it:
##   godot --path <project> -- --home --run=res://tools/skin_page_check.gd --el=ice --skin=3 --out=<folder> [--all]
## --all goes through every skin of the element and prints how long each took to put on.
## The saved settings are put back at the end.

const Settings = preload("res://scripts/ui/settings/settings.gd")
const Skins = preload("res://scripts/skins/skins.gd")


func arg(name: String, def := "") -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--" + name + "="):
			return a.substr(name.length() + 3)
	return def


func key(k: Key) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = k
		e.physical_keycode = k
		e.pressed = down
		Input.parse_input_event(e)
		await wait(0.05)
	await wait(0.05)


func pad(b: JoyButton) -> void:
	for down in [true, false]:
		var e := InputEventJoypadButton.new()
		e.button_index = b
		e.pressed = down
		e.pressure = 1.0 if down else 0.0
		Input.parse_input_event(e)
		await wait(0.05)
	await wait(0.05)


func mouse(at: Vector2, press := true) -> void:
	var m := InputEventMouseMotion.new()
	m.position = at
	m.global_position = at
	Input.parse_input_event(m)
	await wait(0.1)
	if not press:
		return
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.position = at
		e.global_position = at
		e.pressed = down
		Input.parse_input_event(e)
		await wait(0.06)


func run() -> void:
	get_window().mode = Window.MODE_WINDOWED
	get_window().size = Vector2i(1600, 900)
	await wait(2.0)
	var home = main.get_node("Home")
	var el := arg("el", "ice")
	var want := int(arg("skin", "3"))
	var out := arg("out")
	var was := [Settings.val("element"), Settings.val("skins").duplicate(), Settings.val("skin_choices").duplicate()]
	Settings.set_skin(el, "default")
	home._pick_hero(el)
	home._open("skins")
	await wait(1.0)
	var page = home._content
	var id: String = Skins.list(el)[want]["id"]
	if "--all" in OS.get_cmdline_user_args():
		for i in page.rows.size():
			var t := Time.get_ticks_usec()
			page.rows[i].grab_focus()
			print("WEAR %s %s %.1f ms" % [el, page.ids[i], (Time.get_ticks_usec() - t) / 1000.0])
			await wait(0.6)
			await shot("%s/page_%s_%d.png" % [out, el, i])
	else:
		for i in page.ids.find(id):
			await key(KEY_DOWN)
		print("down: wearing ", Settings.skin_of(el), " expected ", id)
		for i in 4:
			await wait(0.55)
			await shot("%s/page_%s_intro%d.png" % [out, el, i + 1])
		await wait(2.5)
		await pad(JOY_BUTTON_DPAD_RIGHT)
		await pad(JOY_BUTTON_DPAD_RIGHT)
		print("pad right twice: a picture is large: ", page.big != null)
		await wait(0.2)
		await shot("%s/page_%s_big.png" % [out, el])
		await pad(JOY_BUTTON_DPAD_LEFT)
		await pad(JOY_BUTTON_DPAD_LEFT)
		print("pad left twice: back on the row: ", get_viewport().gui_get_focus_owner() == page.rows[page.ids.find(id)], " still ", Settings.skin_of(el))
		await mouse(page.rows[1].get_global_rect().get_center(), false)
		print("mouse over a row does not change it: ", Settings.skin_of(el) == id)
		await mouse(page.rows[1].get_global_rect().get_center())
		print("mouse click puts it on: ", Settings.skin_of(el))
		await wait(0.4)
		await shot("%s/page_%s_dye.png" % [out, el])
		await pad(JOY_BUTTON_B)
		print("B leaves: page = ", home.page)
	Settings.put("skins", was[1])
	Settings.put("skin_choices", was[2])
	Settings.put("element", was[0])
	finish()

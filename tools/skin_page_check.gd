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


var _worst := 0.0
var _sum := 0.0
var _frames := 0


func _process(d: float) -> void:
	_worst = maxf(_worst, d * 1000.0)
	_sum += d * 1000.0
	_frames += 1


## Frame times since the last call, and memory now.
func cost(what: String) -> void:
	print("COST %-22s mean %.2f ms, worst %.1f ms, memory %.1f MB, video memory %.1f MB" % [what, _sum / maxi(_frames, 1), _worst,
		Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0])
	_worst = 0.0
	_sum = 0.0
	_frames = 0


func _clip_state(page) -> String:
	if page.big == null:
		return "no large picture"
	var v: Array = page.big.find_children("*", "VideoStreamPlayer", true, false)
	return "still" if v.is_empty() else "clip %s playing %s at %.2f s" % [v[0].stream.file.get_file(), v[0].is_playing(), v[0].stream_position]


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
		cost("(page, settling)")
		await wait(2.0)
		cost("page, no picture")
		await pad(JOY_BUTTON_DPAD_RIGHT)
		await pad(JOY_BUTTON_DPAD_RIGHT)
		print("pad right twice: a picture is large: ", page.big != null)
		await wait(1.0)
		cost("first clip, started")
		print("pad: ", _clip_state(page))
		await shot("%s/page_%s_big.png" % [out, el])
		await wait(0.3)
		_worst = 0.0
		await wait(3.0)
		print("3 s later (looped): ", _clip_state(page))
		cost("first clip, running")
		await key(KEY_LEFT)
		await key(KEY_DOWN)
		await wait(0.6)
		print("keyboard left, down: ", _clip_state(page))
		cost("another by keyboard")
		var thumbs: Array = []
		for b in page.card.find_children("*", "Button", true, false):
			if b.focus_entered.get_connections().any(func(c): return c["callable"].get_method() == "_show_big"):
				thumbs.append(b)
		for b in thumbs:
			await mouse(b.get_global_rect().get_center(), false)
			await wait(1.3)
			print("mouse over: ", _clip_state(page))
			await wait(3.2)
			cost("  start, run and loop")
			await shot("%s/page_%s_clip%d.png" % [out, el, thumbs.find(b)])
			await wait(0.3)          # (saving the picture is slow, not the page: leave it out)
			_worst = 0.0
			_sum = 0.0
			_frames = 0
		page.rows[page.ids.find(id)].grab_focus()
		await wait(0.5)
		print("left the pictures: ", _clip_state(page))
		cost("after")
		await pad(JOY_BUTTON_DPAD_RIGHT)
		await pad(JOY_BUTTON_DPAD_RIGHT)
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

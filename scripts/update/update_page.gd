extends Control
## The UPDATE page of the home screen: what is new, one button to install it, progress, and after the restart how it
## went. Everything it shows is the state of scripts/update/updater.gd, so it can be laid out again at any moment.
##     page.setup(home) -> the control to focus (or null)
##     page.may_leave() -> Esc / B / BACK: false when the key was used up here (it stopped the download)
## Design size: W x H units.

const Updater = preload("res://scripts/update/updater.gd")
const Hud = preload("res://scripts/hud.gd")
const W := 532.0
const H := 408.0
const NOTES_Y := 82.0

var home
var kit
var up
var _notes: ScrollContainer
var _bar: Control
var _amount: Label
var _buttons: Array = []


func setup(the_home) -> Control:
	home = the_home
	kit = home.kit
	up = Updater.of(get_tree())
	up.changed.connect(_again, CONNECT_DEFERRED)      # a button that changes the state is replaced after its press
	return _build()


func may_leave() -> bool:
	if up.state == "downloading":
		up.cancel()
		return false
	if up.state in ["preparing", "closing"]:
		return false
	if up.state == "checking":
		up.cancel()
	up.read_it()
	return true


func _again() -> void:
	if is_queued_for_deletion() or not is_inside_tree():
		return
	for c in get_children():
		remove_child(c)
		c.queue_free()
	var first := _build()
	if first != null:
		first.grab_focus.call_deferred()


func _build() -> Control:
	_notes = null
	_bar = null
	_amount = null
	_buttons = []
	if not up.result.is_empty():
		if up.result["ok"]:
			_head("UPDATED TO %s" % up.version, "Your settings and progress are as you left them.")
			_lines([{"version": "", "lines": Updater.own_notes(up.version)}])
			_button("CONTINUE", home._back, true)
		else:
			_head("THE UPDATE DID NOT WORK", "You have version %s." % up.version)
			_text(up.result["text"])
			_button("BACK", home._back, true)
			_button("DOWNLOAD BY HAND", _to_github)
		return _row()
	if not up.enabled():
		_head("DEVELOPMENT COPY", "It has no version number, so it does not look for updates.")
		_button("BACK", home._back, true)
		return _row()
	match up.state:
		"checking":
			_head("LOOKING FOR UPDATES ...", "You have version %s." % up.version)
			_button("BACK", home._back)
		"available":
			_head("VERSION %s" % up.found["version"], "You have %s. Friends need the same version to play together." % up.version)
			_lines(up.found["notes"])
			_button("UPDATE  (%d MB)" % ceili(up.found["size"] / 1000000.0), up.start_update, true)
			_button("NOT NOW", home._back)
		"downloading":
			_head("DOWNLOADING %s" % up.found["version"], "The game closes to install it, and opens again by itself.")
			_progress()
			_button("CANCEL", up.cancel, true)
		"preparing":
			_head("GETTING IT READY ...", "Checking the files and keeping your old version safe.")
			_progress()
		"closing":
			_head("CLOSING TO INSTALL ...", "The game opens again by itself, usually within a minute.")
		"error":
			_head("NOT UPDATED", "You have version %s, and it still works." % up.version)
			_text(up.error)
			_button("TRY AGAIN", _retry, true)
			_button("BACK", home._back)
			_button("DOWNLOAD BY HAND", _to_github)
		_:
			_head("YOU HAVE THE NEWEST VERSION", "Version %s." % up.version)
			_button("BACK", home._back, true)
			_button("LOOK AGAIN", up.check.bind(true))
	return _row()


func _retry() -> void:
	if up.failed == "update" and not up.found.is_empty():
		up.start_update()
	else:
		up.check(true)


func _to_github() -> void:
	OS.shell_open(Updater.PAGE)


# ------------------------------------------------------------------ parts

func _head(big: String, small: String) -> void:
	kit.label(self, big, 26, Vector2(0, 0), null, 0.0, kit.slant)
	kit.label(self, small, 14, Vector2(2, 40), kit.ink(0.7), W)


func _text(t: String) -> void:
	kit.label(self, t, 17, Vector2(2, NOTES_Y + 8.0), Hud.BAD.darkened(0.25), W - 8.0)


## What is new, newest version first. Scrolls with the wheel, Page Up / Page Down and the right stick.
func _lines(versions: Array) -> void:
	_notes = ScrollContainer.new()
	_notes.position = Vector2(0, kit.px(NOTES_Y))
	_notes.size = Vector2(kit.px(W), kit.px(H - NOTES_Y - 62.0))
	_notes.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(_notes)
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", int(kit.px(5)))
	_notes.add_child(list)
	for v in versions:
		if versions.size() > 1:
			kit.label(list, "VERSION %s" % v["version"], 15, Vector2.ZERO)
		for t in v["lines"]:
			kit.label(list, str(t), 15, Vector2.ZERO, kit.ink(0.85), W - 26.0)


func _progress() -> void:
	_bar = Control.new()
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar.position = Vector2(0, kit.px(120))
	_bar.size = Vector2(kit.px(W), kit.px(34))
	_bar.draw.connect(_draw_bar)
	add_child(_bar)
	_amount = kit.label(self, "", 15, Vector2(2, 166), kit.ink(0.8))


func _draw_bar() -> void:
	var k := clampf(float(up.got) / maxf(float(up.found.get("size", 1)), 1.0), 0.0, 1.0)
	var wide: float = W - kit.SKEW * 30.0 - 6.0
	kit.poly(_bar, kit.para(0.0, 2.0, wide, 28.0), kit.th["dim"], 0.0)
	if k > 0.01:
		kit.poly(_bar, kit.para(0.0, 2.0, wide * k, 28.0), kit.th["accent"], 0.0)
	kit.poly(_bar, kit.para(0.0, 2.0, wide, 28.0), Color(0, 0, 0, 0), 2.6)


func _button(text: String, fn: Callable, main_one := false) -> void:
	_buttons.append(kit.button(self, text, Vector2.ZERO, Vector2(200, 44) if main_one else Vector2(maxf(120.0, kit.tw(text, 15) + 38.0), 44), fn,
		19 if main_one else 15, "card", home._wash() if main_one else Color(0, 0, 0, 0)))


func _row() -> Control:
	var x := 0.0
	for b in _buttons:
		b.position = Vector2(kit.px(x), kit.px(H - 46.0))
		x += b.size.x / kit.s + 10.0
	if _buttons.is_empty():
		return null
	kit.grid(_buttons, _buttons.size())
	return _buttons[0]


func _process(delta: float) -> void:
	if _bar != null:
		_bar.queue_redraw()
		_amount.text = "%d of %d MB" % [floori(up.got / 1000000.0), ceili(up.found.get("size", 0) / 1000000.0)]
	if _notes != null and InputMap.has_action("look_up"):
		_notes.scroll_vertical += int(Input.get_axis("look_up", "look_down") * 700.0 * kit.s * delta)


func _unhandled_key_input(e: InputEvent) -> void:
	if _notes == null or not e.is_pressed():
		return
	for act in ["ui_page_up", "ui_page_down"]:
		if e.is_action(act):
			_notes.scroll_vertical += int(_notes.size.y * 0.8) * (1 if act == "ui_page_down" else -1)
			get_viewport().set_input_as_handled()

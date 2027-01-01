extends Control
## The settings page (used on the home screen and in the pause menu): three tabs of rows.
## Every change is applied and saved at once (scripts/ui/settings/settings.gd).
##     page.setup(kit, width, {"back": Callable, "theme": Callable(id)})
##     page.first_focus()     the control to focus when the page opens
## Design size: `width` x HEIGHT units.

const Settings = preload("res://scripts/ui/settings/settings.gd")
const Themes = preload("res://scripts/ui/home/themes.gd")
const Row = preload("res://scripts/ui/settings/row.gd")

const HEIGHT := 352.0
const TABS := ["GAME", "VIDEO", "AUDIO"]
const ROW_H := 40.0
const ROW_GAP := 8.0

var kit
var width := 520.0
var calls := {}
var tab := 0
var _tab_buttons: Array = []
var _rows: Array = []
var _back: Button
var _holder: Control


func setup(the_kit, page_width: float, callbacks: Dictionary) -> void:
	kit = the_kit
	width = page_width
	calls = callbacks
	var tw := (width - 2.0 * 10.0) / 3.0
	for i in TABS.size():
		_tab_buttons.append(kit.button(self, TABS[i], Vector2(i * (tw + 10.0), 0), Vector2(tw, 36), _show_tab.bind(i, true), 17, "card"))
	_holder = Control.new()
	_holder.position = Vector2(0, kit.px(52))
	_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_holder)
	_back = kit.button(self, "BACK", Vector2(0, HEIGHT - 40.0), Vector2(180, 40), calls["back"], 19, "card")
	_show_tab(0, false)


func first_focus() -> Control:
	return _tab_buttons[tab]


func _pct(v: float) -> String:
	return "%d%%" % int(round(v * 100.0))


func _row(title: String, kind: String, key: String, opts := {}) -> void:
	var r = Row.new()
	r.position = Vector2(0, kit.px(_rows.size() * (ROW_H + ROW_GAP)))
	r.size = Vector2(kit.px(width), kit.px(ROW_H))
	r.setup(kit, title, kind, Settings.val(key), opts, _changed.bind(key))
	_holder.add_child(r)
	_rows.append(r)


func _changed(v, key: String) -> void:
	Settings.put(key, v)
	if key == "home_theme" and calls.has("theme"):
		calls["theme"].call(v)


func _show_tab(i: int, focus_it: bool) -> void:
	tab = i
	for r in _rows:
		r.queue_free()
	_rows.clear()
	match i:
		0:
			_row("Mouse sensitivity", "slider", "sens", {"lo": 0.2, "hi": 3.0, "step": 0.05,
				"show": func(v): return "%.2fx" % v})
			_row("Invert vertical look", "toggle", "invert_y")
			_row("Field of view", "slider", "fov", {"lo": 60.0, "hi": 110.0, "step": 1.0,
				"show": func(v): return "%d" % int(v)})
			_row("Show frame rate", "toggle", "show_fps")
			var names := []
			for id in Themes.IDS:
				names.append(Themes.theme(id)["name"])
			_row("Home screen look", "choice", "home_theme", {"values": Themes.IDS, "names": names})
		1:
			_row("Window", "choice", "window", {"values": Settings.WINDOW_MODES,
				"names": ["Windowed", "Borderless", "Fullscreen"]})
			_row("Resolution scale", "slider", "res_scale", {"lo": 0.5, "hi": 1.0, "step": 0.05, "show": _pct})
			_row("Vertical sync", "toggle", "vsync")
			var caps := []
			for c in Settings.FPS_CAPS:
				caps.append("Unlimited" if c == 0 else "%d" % c)
			_row("Frame rate limit", "choice", "fps_cap", {"values": Settings.FPS_CAPS, "names": caps})
			_row("Graphics quality", "choice", "quality", {"values": Settings.QUALITIES,
				"names": ["Low", "Medium", "High"]})
		2:
			_row("Master volume", "slider", "vol_master", {"lo": 0.0, "hi": 1.0, "step": 0.05, "show": _pct})
			_row("Effects volume", "slider", "vol_sfx", {"lo": 0.0, "hi": 1.0, "step": 0.05, "show": _pct})
			_row("Music volume", "slider", "vol_music", {"lo": 0.0, "hi": 1.0, "step": 0.05, "show": _pct})
	# Focus order: tabs across the top, then the rows, then BACK.
	var column: Array = [_tab_buttons[tab]]
	column.append_array(_rows)
	column.append(_back)
	kit.chain(column)
	for k in TABS.size():
		var b: Button = _tab_buttons[k]
		b.focus_neighbor_left = b.get_path_to(_tab_buttons[(k - 1 + TABS.size()) % TABS.size()])
		b.focus_neighbor_right = b.get_path_to(_tab_buttons[(k + 1) % TABS.size()])
		b.focus_neighbor_bottom = b.get_path_to(_rows[0])
		b.focus_neighbor_top = b.get_path_to(_back)
		b.disabled = false
		b.add_theme_stylebox_override("normal", kit.box(kit.th["ink"] if k == tab else kit.th["paper"], 2.0, kit.SKEW))
		b.add_theme_stylebox_override("hover", kit.box(kit.th["ink"] if k == tab else kit.th["paper"], 2.0, kit.SKEW))
		b.add_theme_color_override("font_color", kit.th["paper"] if k == tab else kit.th["ink"])
		b.add_theme_color_override("font_hover_color", kit.th["paper"] if k == tab else kit.th["ink"])
	if focus_it:
		_tab_buttons[tab].grab_focus()

extends Control
## The settings page (used on the home screen and in the pause menu): four tabs of rows.
## Every change is applied and saved at once (scripts/ui/settings/settings.gd).
##     page.setup(kit, width, {"back": Callable, "theme": Callable(id)})
##     page.first_focus()     the control to focus when the page opens
## Design size: `width` x HEIGHT units.

const Settings = preload("res://scripts/ui/settings/settings.gd")
const Themes = preload("res://scripts/ui/home/themes.gd")
const Row = preload("res://scripts/ui/settings/row.gd")

const HEIGHT := 352.0
const TABS := ["GAME", "VIDEO", "AUDIO", "CONTROLLER"]
const ROW_H := 40.0
const ROW_GAP := 8.0
const TIGHT_H := 33.0       # the game and controller tabs have six and seven rows: they are packed closer
const TIGHT_GAP := 3.5

var kit
var width := 520.0
var calls := {}
var tab := 0
var _tab_buttons: Array = []
var _rows: Array = []
var _back: Button
var _holder: Control
var _first: Control               # what to focus when the page opens


func setup(the_kit, page_width: float, callbacks: Dictionary) -> void:
	kit = the_kit
	width = page_width
	calls = callbacks
	var tw := (width - (TABS.size() - 1) * 10.0) / TABS.size()
	for i in TABS.size():
		var b: Button = kit.button(self, TABS[i], Vector2(i * (tw + 10.0), 0), Vector2(tw, 36), _show_tab.bind(i), 14, "card")
		b.focus_entered.connect(_show_tab.bind(i))      # moving along the tabs turns the page
		_tab_buttons.append(b)
	_holder = Control.new()
	_holder.position = Vector2(0, kit.px(52))
	_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_holder)
	_back = kit.button(self, "BACK", Vector2(0, HEIGHT - 40.0), Vector2(180, 40), calls["back"], 19, "card")
	var at: Array = calls.get("at", [0, -1])
	_fill(at[0])
	_first = _rows[at[1]] if at[1] >= 0 and at[1] < _rows.size() else _tab_buttons[tab]


func first_focus() -> Control:
	return _first


## Where the player is on this page: [tab, focused row or -1]. The window rows change the
## window, which lays the whole page out again: the caller passes this back as "at".
func place() -> Array:
	return [tab, _rows.find(get_viewport().gui_get_focus_owner())]


func _pct(v: float) -> String:
	return "%d%%" % int(round(v * 100.0))


func _row(title: String, kind: String, key: String, opts := {}) -> void:
	var r = Row.new()
	var tight := tab in [0, 1, 3]
	var h := TIGHT_H if tight else ROW_H
	r.position = Vector2(0, kit.px(_rows.size() * (h + (TIGHT_GAP if tight else ROW_GAP))))
	r.size = Vector2(kit.px(width), kit.px(h))
	r.setup(kit, title, kind, Settings.val(key), opts, _changed.bind(key))
	_holder.add_child(r)
	_rows.append(r)


func _changed(v, key: String) -> void:
	Settings.put(key, v)
	if key == "home_theme":
		Settings.put("home_theme_chosen", true)
	var audio := get_tree().current_scene.get_node_or_null("Audio")
	if audio != null:
		audio.play("ui_move")      # rows are not buttons, so the sound system does not hear them
	var pad := get_tree().current_scene.get_node_or_null("Pad")
	if pad != null and key in ["pad_vibration", "pad_rumble"]:
		pad.rumble(0.3, 0.5, 0.18)      # feel the new strength (nothing while it is off)
	if key == "home_theme" and calls.has("theme"):
		calls["theme"].call(v)


func _show_tab(i: int) -> void:
	if i != tab:
		_fill(i)


func _fill(i: int) -> void:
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
			_row("Camera distance", "slider", "cam_dist", {"lo": 3.0, "hi": 6.5, "step": 0.1,
				"show": func(v): return "%.1f m" % v})
			_row("First-person motion", "choice", "view_motion", {"values": Settings.VIEW_MOTIONS,
				"names": ["Off", "Light", "Full"]})
			_row("Show frame rate", "toggle", "show_fps")
			if calls.has("theme"):      # the home screen only: the pause menu cannot show the change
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
			_row("Other players' skin effects", "choice", "skin_fx", {"values": ["full", "simple"],
				"names": ["Full", "Simple"]})
			_row("View", "choice", "view", {"values": Settings.VIEWS, "names": ["Third person", "First person"]})
		2:
			_row("Master volume", "slider", "vol_master", {"lo": 0.0, "hi": 1.0, "step": 0.05, "show": _pct})
			_row("Effects volume", "slider", "vol_sfx", {"lo": 0.0, "hi": 1.0, "step": 0.05, "show": _pct})
			_row("Music volume", "slider", "vol_music", {"lo": 0.0, "hi": 1.0, "step": 0.05, "show": _pct})
		3:
			var times := func(v): return "%.2fx" % v
			_row("Look sensitivity", "slider", "pad_sens", {"lo": 0.2, "hi": 3.0, "step": 0.05, "show": times})
			_row("Up / down sensitivity", "slider", "pad_sens_y", {"lo": 0.2, "hi": 3.0, "step": 0.05, "show": times})
			_row("Invert vertical look", "toggle", "invert_y")      # the same switch as on the first tab
			_row("Stick dead zone", "slider", "pad_deadzone", {"lo": 0.05, "hi": 0.4, "step": 0.01, "show": _pct})
			_row("Aim assist", "choice", "pad_assist", {"values": Settings.ASSISTS, "names": ["Off", "Light", "Strong"]})
			_row("Vibration", "toggle", "pad_vibration")
			_row("Vibration strength", "slider", "pad_rumble", {"lo": 0.2, "hi": 1.5, "step": 0.05, "show": _pct})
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
		b.add_theme_stylebox_override("normal", kit.box(kit.th["ink"] if k == tab else kit.th["paper"], 2.0, kit.SKEW))
		b.add_theme_stylebox_override("hover", kit.box(kit.th["ink"] if k == tab else kit.th["paper"], 2.0, kit.SKEW))
		b.add_theme_color_override("font_color", kit.th["paper"] if k == tab else kit.th["ink"])
		b.add_theme_color_override("font_hover_color", kit.th["paper"] if k == tab else kit.th["ink"])

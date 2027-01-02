extends Control
## The settings page (used on the home screen and in the pause menu): six tabs of rows.
## Every change is applied and saved at once (scripts/ui/settings/settings.gd).
##     page.setup(kit, width, {"back": Callable, "theme": Callable(id), "update": Callable})    (the last two: home screen)
##     page.first_focus()     the control to focus when the page opens
## Design size: `width` x HEIGHT units.

const Settings = preload("res://scripts/ui/settings/settings.gd")
const Themes = preload("res://scripts/ui/home/themes.gd")
const Row = preload("res://scripts/ui/settings/row.gd")
const Schemes = preload("res://scripts/ui/match/schemes.gd")
const Preview = preload("res://scripts/ui/match/preview.gd")
const Updater = preload("res://scripts/update/updater.gd")

const HEIGHT := 352.0
const TABS := ["SENSITIVITY", "GAME", "VIDEO", "AUDIO", "CONTROLLER", "COLORS"]
const ROW_H := 40.0
const ROW_GAP := 8.0
const TIGHT_H := 33.0       # most tabs have six and seven rows: they are packed closer
const TIGHT_GAP := 3.5

var kit
var width := 520.0
var calls := {}
var tab := 0
var _tab_buttons: Array = []
var _rows: Array = []
var _rows_note: Label
var _preview: Control            # the COLORS tab: what the match looks like in them
var _rows_top := 0.0             # where the rows start, under it
var _version: Control            # the GAME tab: this version, and a button to look for a newer one
var _back: Button
var _holder: Control
var _first: Control               # what to focus when the page opens


func setup(the_kit, page_width: float, callbacks: Dictionary) -> void:
	kit = the_kit
	width = page_width
	calls = callbacks
	# every tab is as wide as its word needs, and what is left is shared out
	var words := 0.0
	for t in TABS:
		words += kit.tw(t, 12)
	var spare := (width - (TABS.size() - 1) * 6.0 - words) / TABS.size()
	var tx := 0.0
	for i in TABS.size():
		var tw: float = kit.tw(TABS[i], 12) + spare
		var b: Button = kit.button(self, TABS[i], Vector2(tx, 0), Vector2(tw, 36), _show_tab.bind(i), 12, "card")
		tx += tw + 6.0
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
	var tight := tab != 3
	var h := TIGHT_H if tight else ROW_H
	r.position = Vector2(0, kit.px(_rows_top + _rows.size() * (h + (TIGHT_GAP if tight else ROW_GAP))))
	r.size = Vector2(kit.px(width), kit.px(h))
	r.setup(kit, title, kind, Settings.val(key), opts, _changed.bind(key))
	_holder.add_child(r)
	_rows.append(r)


func _changed(v, key: String) -> void:
	Settings.put(key, v)
	if key.begins_with("match_"):
		_recolour(key)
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


## The colours have changed: a swatch means the player's own pair, and the other side moves when it got too alike.
func _recolour(key: String) -> void:
	if key in ["match_mine", "match_theirs"]:
		var theirs := Schemes.partner(Settings.val("match_mine"), Settings.val("match_theirs"))
		if theirs != Settings.val("match_theirs"):
			Settings.put("match_theirs", theirs)
		if Settings.val("match_scheme") != "custom":
			Settings.put("match_scheme", "custom")
	if _preview == null or _rows.size() < 4:
		return
	_rows[0].value = Settings.val("match_scheme")
	_rows[3].value = Settings.val("match_theirs")
	for r in _rows:
		r.queue_redraw()
	_rows_note.text = Schemes.line(Settings.val("match_scheme"))
	_preview.queue_redraw()


func _show_tab(i: int) -> void:
	if i != tab:
		_fill(i)


func _fill(i: int) -> void:
	tab = i
	for r in _rows:
		r.queue_free()
	_rows.clear()
	if _rows_note != null:
		_rows_note.queue_free()
		_rows_note = null
	if _preview != null:
		_preview.queue_free()
		_preview = null
	_rows_top = 0.0
	if _version != null:
		_version.queue_free()
		_version = null
	var times := func(v): return "%.2fx" % v
	match i:
		0:
			_row("Mouse sensitivity", "slider", "sens", {"lo": Settings.SENS_LO, "hi": Settings.SENS_HI, "step": 0.01, "typed": true, "show": times})
			_row("Mouse: zoomed in", "slider", "zoom_sens", {"lo": Settings.SENS_LO, "hi": Settings.SENS_HI, "step": 0.01, "typed": true, "show": times})
			_row("Controller sensitivity", "slider", "pad_sens", {"lo": Settings.SENS_LO, "hi": Settings.SENS_HI, "step": 0.01, "typed": true, "show": times})
			_row("Controller: up / down", "slider", "pad_sens_y", {"lo": Settings.SENS_LO, "hi": Settings.SENS_HI, "step": 0.01, "typed": true, "show": times})
			_row("Controller: zoomed in", "slider", "pad_zoom_sens", {"lo": Settings.SENS_LO, "hi": Settings.SENS_HI, "step": 0.01, "typed": true, "show": times})
			_row("Invert vertical look", "toggle", "invert_y")
			var note: Label = kit.label(_holder, "Type a number, or press left / right for 0.01 steps (held, they get bigger). "
				+ "Zoomed in, 1.00x feels the same as without the zoom.", 12, Vector2(4.0, 6 * (TIGHT_H + TIGHT_GAP) + 4.0), kit.ink(0.7), width - 8.0)
			_rows_note = note
		1:
			_row("Field of view", "slider", "fov", {"lo": 60.0, "hi": 110.0, "step": 1.0,
				"show": func(v): return "%d" % int(v)})
			_row("Camera distance", "slider", "cam_dist", {"lo": 3.0, "hi": 6.5, "step": 0.1,
				"show": func(v): return "%.1f m" % v})
			_row("First-person motion", "choice", "view_motion", {"values": Settings.VIEW_MOTIONS,
				"names": ["Off", "Light", "Full"]})
			_row("Show frame rate", "toggle", "show_fps")
			_row("Match display size", "slider", "ui_scale", {"lo": 0.8, "hi": 1.25, "step": 0.05, "show": _pct})
			if calls.has("theme"):      # the home screen only: the pause menu cannot show the change
				var names := []
				for id in Themes.IDS:
					names.append(Themes.theme(id)["name"])
				_row("Home screen look", "choice", "home_theme", {"values": Themes.IDS, "names": names})
			_row("Look for updates at start", "toggle", "update_check")
			var mine := "VERSION %s" % Updater.of(get_tree()).version
			if calls.has("update"):
				_version = kit.button(self, mine + "    CHECK NOW", Vector2(200.0, HEIGHT - 40.0), Vector2(width - 212.0, 40), calls["update"], 14, "card")
			else:      # paused in a game: no downloads there
				_version = kit.label(self, mine + "   (updates are on the home screen)", 12, Vector2(204.0, HEIGHT - 27.0), kit.ink(0.7))
		2:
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
		3:
			_row("Master volume", "slider", "vol_master", {"lo": 0.0, "hi": 1.0, "step": 0.05, "show": _pct})
			_row("Effects volume", "slider", "vol_sfx", {"lo": 0.0, "hi": 1.0, "step": 0.05, "show": _pct})
			_row("Music volume", "slider", "vol_music", {"lo": 0.0, "hi": 1.0, "step": 0.05, "show": _pct})
		4:      # (the first two are on the first tab as well)
			_row("Look sensitivity", "slider", "pad_sens", {"lo": Settings.SENS_LO, "hi": Settings.SENS_HI, "step": 0.01, "typed": true, "show": times})
			_row("Up / down sensitivity", "slider", "pad_sens_y", {"lo": Settings.SENS_LO, "hi": Settings.SENS_HI, "step": 0.01, "typed": true, "show": times})
			_row("Invert vertical look", "toggle", "invert_y")
			_row("Stick dead zone", "slider", "pad_deadzone", {"lo": 0.05, "hi": 0.4, "step": 0.01, "show": _pct})
			_row("Aim assist", "choice", "pad_assist", {"values": Settings.ASSISTS, "names": ["Off", "Light", "Strong"]})
			_row("Vibration", "toggle", "pad_vibration")
			_row("Vibration strength", "slider", "pad_rumble", {"lo": 0.2, "hi": 1.5, "step": 0.05, "show": _pct})
		5:
			_preview = Preview.new()
			_preview.setup(kit.s, width)
			_holder.add_child(_preview)
			_rows_top = Preview.HEIGHT + 7.0
			_row("Match colors", "choice", "match_scheme", {"values": Schemes.ORDER, "names": Schemes.ORDER.map(func(id): return Schemes.title(id))})
			_row("Always my color", "toggle", "match_own")
			var ids := Schemes.SWATCHES.keys()
			var live := func(): return Settings.val("match_scheme") == "custom"
			_row("My side", "swatch", "match_mine", {"ids": ids, "colors": Schemes.SWATCHES, "live": live, "no": func(_id): return false})
			_row("Other side", "swatch", "match_theirs", {"ids": ids, "colors": Schemes.SWATCHES, "live": live,
				"no": func(id): return Schemes.alike(Settings.val("match_mine"), id)})
			_rows_note = kit.label(_holder, Schemes.line(Settings.val("match_scheme")), 12,
				Vector2(4.0, _rows_top + 4 * (TIGHT_H + TIGHT_GAP) + 1.0), kit.ink(0.7), width - 8.0)
	# Focus order: tabs across the top, then the rows, then BACK.
	var column: Array = [_tab_buttons[tab]]
	column.append_array(_rows)
	column.append(_back)
	kit.chain(column)
	_back.focus_neighbor_right = NodePath("")
	if _version is Button:      # beside BACK
		_back.focus_neighbor_right = _back.get_path_to(_version)
		_back.focus_next = _back.focus_neighbor_right
		_version.focus_neighbor_left = _version.get_path_to(_back)
		_version.focus_neighbor_right = NodePath(".")
		_version.focus_neighbor_top = _version.get_path_to(_rows[-1])
		_version.focus_neighbor_bottom = _version.get_path_to(_tab_buttons[tab])
		_version.focus_previous = _version.get_path_to(_back)
		_version.focus_next = _version.get_path_to(_tab_buttons[tab])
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

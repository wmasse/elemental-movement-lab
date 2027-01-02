extends CanvasLayer
## In-game menu layer, added by scripts/ui/home/boot.gd when the game is played (not in
## automated runs):
##   - Esc (Start on a controller) opens the pause menu: resume, settings, controls, play
##     together, change map, back to home, quit.
##     Playing alone, the game really pauses. In a multiplayer game it keeps running (your
##     character must not freeze on everyone's screen), but game keys are held back while
##     the menu is open, the same way the Play Together menu does it.
##   - "Invert vertical look" is applied here: the mouse motion is flipped before the
##     player reads it.
##   - The optional frame rate counter.

const Settings = preload("res://scripts/ui/settings/settings.gd")
const Themes = preload("res://scripts/ui/home/themes.gd")
const Kit = preload("res://scripts/ui/home/kit.gd")
const Boot = preload("res://scripts/ui/home/boot.gd")
const SettingsPage = preload("res://scripts/ui/settings/settings_page.gd")
const ControlsPage = preload("res://scripts/ui/settings/controls_page.gd")
const Hud = preload("res://scripts/hud.gd")
const Maps = preload("res://scripts/world/maps.gd")

var main
var kit
var open := false
var page := "menu"
var canvas: Control
var holder: Control           # the current page's controls
var _content: Control         # settings / controls page, when one is shown
var _panel := Rect2()         # design units
var _size := Vector2.ZERO
var _fps_t := 0.0
var _fps := 0
var _paused_tree := false
var _settings_at := [0, -1]   # settings page: tab and row to come back to after a window change
var _pad_shown := false       # the device the hint was drawn for


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	kit = Kit.new(Themes.theme("a"))
	canvas = Control.new()
	canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.draw.connect(_draw)
	add_child(canvas)


func _exit_tree() -> void:
	# The scene can be reloaded (map change, back to home) while the menu is open.
	if open:
		Settings.release_input()
		if _paused_tree:
			get_tree().paused = false


# ---------------------------------------------------------------- input

func _net_menu_open() -> bool:
	var net = main.net
	return net != null and net.ui != null and net.ui.open


func _input(e: InputEvent) -> void:
	if e is InputEventMouseMotion:
		if not open and Settings.val("invert_y"):
			e.relative.y = -e.relative.y      # the same event object reaches player.gd next
		return
	if e is InputEventJoypadButton and e.pressed:
		# Controller: Start opens and closes the menu, B goes back a page.
		if open and e.button_index in [JOY_BUTTON_START, JOY_BUTTON_B]:
			if e.button_index == JOY_BUTTON_START:
				close_menu()
			else:
				_back()
			get_viewport().set_input_as_handled()
		elif not open and e.button_index == JOY_BUTTON_START and not _net_menu_open():
			open_menu()
			get_viewport().set_input_as_handled()
		return
	if not (e is InputEventKey) or not e.pressed or e.echo:
		return
	if e.keycode == KEY_ESCAPE:
		if open:
			_back()
		elif _net_menu_open():
			return                            # Esc closes that menu (scripts/net/net_ui.gd)
		else:
			open_menu()
		get_viewport().set_input_as_handled()
	elif e.keycode == KEY_F1 and open:
		get_viewport().set_input_as_handled()  # one menu at a time


## While the menu is open no key reaches the game (M would change the map, and so on).
func _unhandled_key_input(_e: InputEvent) -> void:
	if open:
		get_viewport().set_input_as_handled()


func _online() -> bool:
	var net = main.net
	return net != null and (net.online or net.connecting)


func open_menu() -> void:
	if open:
		return
	open = true
	Settings.hold_input()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	canvas.mouse_filter = Control.MOUSE_FILTER_STOP
	_paused_tree = not _online()
	if _paused_tree:
		get_tree().paused = true
	_show("menu")


func close_menu() -> void:
	if not open:
		return
	open = false
	_clear()
	Settings.release_input()
	canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _paused_tree:
		get_tree().paused = false
	if not main.dev:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	canvas.queue_redraw()


func _back() -> void:
	if page == "menu":
		close_menu()
	else:
		_show("menu", page)


# ---------------------------------------------------------------- pages

func _clear() -> void:
	if holder != null:
		holder.queue_free()
		holder = null
	_content = null


func _show(which: String, focus_on := "") -> void:
	_clear()
	page = which
	_size = canvas.size
	kit.s = clampf(_size.y / 720.0, 0.6, 3.0)
	var w: float = _size.x / kit.s
	holder = Control.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(holder)
	var first: Control
	match which:
		"settings":
			_panel = Rect2((w - 580.0) * 0.5, 138.0, 580.0, SettingsPage.HEIGHT + 96.0)
			_content = SettingsPage.new()
			_place(_content, Vector2(_panel.position.x + 24.0, _panel.position.y + 70.0))
			_content.setup(kit, 532.0, {"back": _back, "at": _settings_at})
			first = _content.first_focus()
		"controls":
			_panel = Rect2((w - 764.0) * 0.5, 96.0, 764.0, ControlsPage.HEIGHT + 96.0)
			_content = ControlsPage.new()
			_place(_content, Vector2(_panel.position.x + 24.0, _panel.position.y + 70.0))
			_content.setup(kit, {"back": _back})
			first = _content.first_focus()
		"change map":
			var maps: Array = Maps.ids()
			_panel = Rect2((w - 400.0) * 0.5, 146.0, 400.0, 104.0 + (maps.size() + 1) * 54.0)
			var list: Array = []
			for i in maps.size():
				var here: bool = maps[i] == Maps.current_id()
				var b: Button = kit.button(holder, Maps.display_name(maps[i]).to_upper(), _panel.position + Vector2(44.0, 86.0 + i * 54.0),
					Vector2(300, 44), _to_map.bind(maps[i]), 21, "card", _wash() if here else Color(0, 0, 0, 0))
				list.append(b)
				if here:
					first = b
			list.append(kit.button(holder, "BACK", _panel.position + Vector2(44.0, 86.0 + maps.size() * 54.0), Vector2(300, 44), _back, 21, "card"))
			kit.chain(list)
		_:
			var items := [["RESUME", close_menu], ["SETTINGS", _show.bind("settings")],
				["CONTROLS", _show.bind("controls")], ["BACK TO HOME", _to_home], ["QUIT GAME", _quit]]
			if main.net != null and main.net.ui != null and main.get_node_or_null("Tutorial") == null:
				items.insert(3, ["PLAY TOGETHER", _to_net])      # F1's menu: a controller has no F1
			items.insert(items.size() - 2, ["CHANGE MAP", _show.bind("change map")])      # the M key: same
			# RESPAWN has no key or button of its own: it is here, under RESUME. With a controller the
			# infinite energy is beside it (on a keyboard that is F).
			var extra := 1
			_panel = Rect2((w - 400.0) * 0.5, 120.0, 400.0, 104.0 + (items.size() + extra) * 54.0)
			var buttons: Array = []
			for i in items.size():
				var row := i + (extra if i > 0 else 0)
				var b: Button = kit.button(holder, items[i][0], Vector2(_panel.position.x + 44.0, _panel.position.y + 86.0 + row * 54.0),
					Vector2(300, 44), items[i][1], 21, "card")
				if items[i][0] == "CHANGE MAP" and not _can_change_map():
					b.disabled = true      # online the host's map is everyone's; the tutorials are built on Sunwash
					b.focus_mode = Control.FOCUS_NONE
					continue
				buttons.append(b)
				if focus_on != "" and String(items[i][0]).to_lower() == focus_on:
					first = b
			var energy: Button = null
			var at := _panel.position + Vector2(44.0, 140.0)
			var wide: bool = not Settings.pad_mode
			buttons.insert(1, kit.button(holder, "RESPAWN", at, Vector2(300 if wide else 96, 44), _respawn, 21 if wide else 14, "card"))
			if not wide:
				energy = kit.button(holder, _energy_text(), at + Vector2(102.0, 0), Vector2(198, 44), _toggle_energy, 13, "card")
			kit.chain(buttons)
			if energy != null:
				var left: Button = buttons[1]
				left.focus_neighbor_left = left.get_path_to(energy)
				left.focus_neighbor_right = left.get_path_to(energy)
				energy.focus_neighbor_left = energy.get_path_to(left)
				energy.focus_neighbor_right = energy.get_path_to(left)
				energy.focus_neighbor_top = energy.get_path_to(buttons[0])
				energy.focus_neighbor_bottom = energy.get_path_to(buttons[2])
				energy.pressed.connect(func(): energy.text = _energy_text())
			if first == null:
				first = buttons[0]
	first.grab_focus.call_deferred()
	canvas.queue_redraw()


func _place(c: Control, at: Vector2) -> void:
	c.position = Vector2(kit.px(at.x), kit.px(at.y))
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(c)


func _energy_text() -> String:
	var p = main.player
	return "INFINITE ENERGY: %s" % ("ON" if is_instance_valid(p) and p.infinite_energy else "OFF")


func _toggle_energy() -> void:
	if is_instance_valid(main.player):
		main.player.infinite_energy = not main.player.infinite_energy


## Asked here as well as in player.gd: a respawn the mode refuses must not press the key either, or the
## ultimate would end over it.
func _respawn() -> void:
	var p = main.player
	if is_instance_valid(p) and p.may_respawn.is_valid() and not p.may_respawn.call():
		close_menu()
	else:
		_tap("respawn")


## Close the menu, then press a game action for one tick, as its key would: everything that
## listens for it (the player, the sound, the ultimates) hears it.
func _tap(act: String) -> void:
	close_menu()
	Input.action_press(act)
	await get_tree().physics_frame
	await get_tree().physics_frame
	Input.action_release(act)


func _to_net() -> void:
	close_menu()
	main.net.ui.open_menu()


func _can_change_map() -> bool:
	return not _online() and main.get_node_or_null("Tutorial") == null


func _to_map(id: String) -> void:
	if id == Maps.current_id() and main.world != null:
		close_menu()
	elif _can_change_map():
		Maps.switch_to(get_tree(), id)


func _to_home() -> void:
	var net = main.net
	if net != null and (net.online or net.connecting):
		net.leave(true)
	Boot.go_home(get_tree())


func _quit() -> void:
	get_tree().quit()


# ---------------------------------------------------------------- drawing

func _process(delta: float) -> void:
	if open and _pad_shown != Settings.pad_mode:
		_pad_shown = Settings.pad_mode
		canvas.queue_redraw()
	if open and canvas.size != _size:
		# The window changed size: lay the page out again, at the same tab and row.
		_settings_at = _content.place() if _content != null and _content.has_method("place") else [0, -1]
		_show(page)
		_settings_at = [0, -1]
	if Settings.val("show_fps"):
		_fps_t -= delta
		if _fps_t <= 0.0:
			_fps_t = 0.25
			_fps = int(Engine.get_frames_per_second())
			canvas.queue_redraw()
	elif _fps != 0:
		_fps = 0
		canvas.queue_redraw()


func _wash() -> Color:
	var p = main.player
	if is_instance_valid(p) and Hud.EL.has(p.el_name):
		return Hud.EL[p.el_name][0]
	return Hud.EL["earth"][0]


func _draw() -> void:
	var s := clampf(canvas.size.y / 720.0, 0.6, 3.0)
	if not open:
		kit.s = s
	var w: float = canvas.size.x / kit.s
	if _fps > 0:
		# top-right corner; the online player list moves down to make room (scripts/net/net_ui.gd)
		kit.text(canvas, Vector2(w - 12.0, 21.0), "%d FPS" % _fps, 12, Hud.PAPER, 2, 4.0)
	if not open:
		return
	canvas.draw_rect(Rect2(Vector2.ZERO, canvas.size), kit.ink(0.5))
	var wash := _wash()
	var r := _panel
	canvas.draw_rect(Rect2((r.position + Vector2(8, 8)) * kit.s, r.size * kit.s), Color(wash.r, wash.g, wash.b, 0.9))
	canvas.draw_rect(Rect2(r.position * kit.s, r.size * kit.s), Hud.PAPER)
	canvas.draw_rect(Rect2(r.position * kit.s, r.size * kit.s), kit.ink(), false, 3.0 * kit.s)
	var title: String = {"menu": "PAUSED", "settings": "SETTINGS", "controls": "CONTROLS", "change map": "CHANGE MAP"}[page]
	kit.text(canvas, r.position + Vector2(26.0, 50.0), title, 34, kit.ink(), 0, 0.0, kit.slant)
	var hint := "Esc: back" if page != "menu" else "Esc: resume"
	if Settings.pad_mode:
		hint = hint.replace("Esc: resume", "Start: resume").replace("Esc", "B")
	kit.text(canvas, r.position + Vector2(r.size.x - 22.0, 44.0), hint, 12, kit.ink(0.55), 2)
	if page == "menu" and not _paused_tree:
		# on its own line: next to the hint it ran into the title on this narrow panel
		kit.text(canvas, r.position + Vector2(r.size.x - 22.0, 62.0), "the game keeps running online", 12, kit.ink(0.55), 2)

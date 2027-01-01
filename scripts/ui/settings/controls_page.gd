extends Control
## Key rebinding page (home screen and pause menu). Two tabs, KEYBOARD & MOUSE and CONTROLLER,
## with two slots per action on each; it opens on the tab of the device in use.
##   Enter / click on a slot, then press the key or mouse button it should use.
##   Esc cancels, Delete or Backspace on a slot (while not listening) empties it.
##   Controller: A on a slot, then the button or trigger; Start cancels, X empties a slot.
## A key can only do one thing: binding it here takes it away from the action that had it.
##     page.setup(kit, {"back": Callable})      design size WIDTH x HEIGHT units

const Settings = preload("res://scripts/ui/settings/settings.gd")
const Pad = preload("res://scripts/input/pad_table.gd")
const MouseIcon = preload("res://scripts/ui/home/mouse_icon.gd")

const WIDTH := 716.0
const HEIGHT := 452.0
const TABS := ["KEYBOARD & MOUSE", "CONTROLLER"]
const TOP := 42.0             # where the rows start, under the tabs
const ROW_H := 27.0
const ROW_GAP := 3.5
const LABEL_W := 136.0
const SLOT_W := 99.0
const COL_W := 350.0

var kit
var tab := 0                  # 0 = keys and mouse, 1 = controller
var _tabs: Array = []         # the two tab buttons
var _holder: Control          # the slots of the tab that is open
var _slots: Array = []        # [button, action, slot]
var _listen := -1             # index into _slots while waiting for a key
var _note: MouseIcon.Note      # a Label would print mouse button names as words
var _back: Button
var _reset: Button


func setup(the_kit, callbacks: Dictionary) -> void:
	kit = the_kit
	Settings.learn_defaults()
	for i in TABS.size():
		var b: Button = kit.button(self, TABS[i], Vector2(i * 220.0, 0), Vector2(210, 32), _show_tab.bind(i), 15, "card")
		b.focus_entered.connect(_show_tab.bind(i))      # moving along the tabs turns the page
		_tabs.append(b)
	_note = MouseIcon.Note.new()
	_note.font = kit.font
	_note.fs = kit.fs(13)
	_note.col = kit.ink(0.7)
	_note.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_note.position = Vector2(kit.px(2), kit.px(HEIGHT - 69.0))
	_note.size = Vector2(kit.px(WIDTH - 4.0), kit.px(28))
	add_child(_note)
	_reset = kit.button(self, "RESET TO DEFAULTS", Vector2(200, HEIGHT - 40.0), Vector2(250, 40), _on_reset, 18, "card")
	_back = kit.button(self, "BACK", Vector2(0, HEIGHT - 40.0), Vector2(180, 40), callbacks["back"], 19, "card")
	_fill(1 if Settings.pad_mode else 0)


func _show_tab(i: int) -> void:
	if i != tab:
		_listen = -1
		_fill(i)


func _actions() -> Array:
	return Pad.ACTIONS if tab == 1 else Settings.ACTIONS


func _fill(which: int) -> void:
	tab = which
	if _holder != null:
		_holder.queue_free()
	_holder = Control.new()
	_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_holder)
	_slots.clear()
	var acts := _actions()
	var per_col := int(ceil(acts.size() / 2.0))
	var grid: Array = []
	for r in per_col:
		for col in 2:
			var idx := r + col * per_col
			if idx >= acts.size():
				continue
			var act: String = acts[idx][0]
			var x := col * (COL_W + 16.0)
			var y := TOP + r * (ROW_H + ROW_GAP)
			kit.label(_holder, acts[idx][1], 14, Vector2(x + 2.0, y + 4.0))
			for k in 2:
				var b: Button = kit.button(_holder, "", Vector2(x + LABEL_W + k * (SLOT_W + 8.0), y), Vector2(SLOT_W, ROW_H),
					_start.bind(_slots.size()), 12 if tab == 1 else 13, "card")
				b.gui_input.connect(_slot_input.bind(_slots.size()))
				_slots.append([b, act, k])
				grid.append(b)
	kit.grid(grid, 4)
	# Tabs on top, then the grid; its last line leads down to BACK / RESET, and round to the tabs.
	for b in [_back, _reset]:
		b.focus_neighbor_top = b.get_path_to(grid[grid.size() - 4])
		b.focus_neighbor_bottom = b.get_path_to(_tabs[tab])
	for k in _tabs.size():
		var b: Button = _tabs[k]
		b.focus_neighbor_left = b.get_path_to(_tabs[1 - k])
		b.focus_neighbor_right = b.get_path_to(_tabs[1 - k])
		b.focus_neighbor_bottom = b.get_path_to(grid[0])
		b.focus_neighbor_top = b.get_path_to(_back)
		for st in ["normal", "hover"]:
			b.add_theme_stylebox_override(st, kit.box(kit.th["ink"] if k == tab else kit.th["paper"], 2.0, kit.SKEW))
		for c in ["font_color", "font_hover_color"]:
			b.add_theme_color_override(c, kit.th["paper"] if k == tab else kit.th["ink"])
	_back.focus_neighbor_right = _back.get_path_to(_reset)
	_back.focus_neighbor_left = _back.get_path_to(_reset)
	_reset.focus_neighbor_left = _reset.get_path_to(_back)
	_reset.focus_neighbor_right = _reset.get_path_to(_back)
	for i in 4:
		grid[grid.size() - 4 + i].focus_neighbor_bottom = grid[grid.size() - 4 + i].get_path_to(_back if i < 2 else _reset)
		grid[i].focus_neighbor_top = grid[i].get_path_to(_tabs[tab])
	_refresh()
	_hint()


func first_focus() -> Control:
	return _slots[0][0]


func _hint() -> void:
	if tab == 1:
		_note.text = "%s a slot, then press the new button or trigger.   %s empties a slot.   Left stick moves, right stick looks, Start is the menu." \
			% (["A on", "X"] if Settings.pad_mode else ["Enter or click", "Delete"])
	else:
		_note.text = "Enter or click a slot, then press the new key or mouse button.   Delete empties a slot.   Esc cancels."


func _refresh() -> void:
	for i in _slots.size():
		var e: Array = _slots[i]
		_set_cap(e[0], ("press a button" if tab == 1 else "press a key") if i == _listen else _cap_of(e[1], e[2]))


## A slot's key cap. A mouse button is drawn (the button carries a small canvas for it).
func _set_cap(b: Button, cap: String) -> void:
	var art: Control = b.get_node_or_null("Mouse")
	var mouse := MouseIcon.has(cap)
	b.text = "" if mouse else cap
	if art == null:
		if not mouse:
			return
		art = Control.new()
		art.name = "Mouse"
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		art.set_anchors_preset(Control.PRESET_FULL_RECT)
		art.draw.connect(func():
			var fs: int = kit.fs(15)
			var t: String = art.get_meta("cap", "")
			var w := MouseIcon.width(kit.font, t, fs)
			MouseIcon.draw(art, kit.font, Vector2((art.size.x - w) * 0.5, art.size.y * 0.5 + fs * 0.36), t, fs, kit.ink()))
		b.add_child(art)
	art.visible = mouse
	art.set_meta("cap", cap)
	art.queue_redraw()


func _cap_of(act: String, slot: int) -> String:
	var t: String = (Settings.pad_slots(act) if tab == 1 else Settings.slots(act))[slot]
	return _token_text(t) if t != "" else "-"


func _token_text(t: String) -> String:
	return Pad.text(t) if tab == 1 else Settings.token_text(t)


func _start(i: int) -> void:
	_listen = i
	if tab == 1:
		_note.text = "Press a controller button or trigger for \"%s\".   Start cancels." % _label_of(_slots[i][1])
	else:
		_note.text = "Press a key or mouse button for \"%s\".   Esc cancels." % _label_of(_slots[i][1])
	_refresh()


func _label_of(act: String) -> String:
	for row in _actions():
		if row[0] == act:
			return row[1]
	return act


func _assign(i: int, t: String) -> void:
	var e: Array = _slots[i]
	var lost: String = Settings.rebind_pad(e[1], e[2], t) if tab == 1 else Settings.rebind(e[1], e[2], t)
	_listen = -1
	_refresh()
	if lost != "":
		_note.text = "%s now does \"%s\". It was taken away from \"%s\"." % [_token_text(t), _label_of(e[1]), lost]
	else:
		_hint()


func _on_reset() -> void:
	if tab == 1:
		Settings.reset_pad()
	else:
		Settings.reset_binds()
	_listen = -1
	_refresh()
	_note.text = "Every controller button is back to its default." if tab == 1 else "Every key is back to its default."


func _cancel() -> void:
	_listen = -1
	_refresh()
	_hint()


## While waiting for a key, the very next key or mouse press is the answer: it must not
## reach the menu (or the game) as a normal press.
func _input(e: InputEvent) -> void:
	if _listen < 0 or not is_visible_in_tree():
		return
	if e is InputEventJoypadButton or e is InputEventJoypadMotion:
		get_viewport().set_input_as_handled()
		var t := Pad.token(e)
		if e is InputEventJoypadButton and not e.pressed:
			return
		if tab == 1 and t != "":
			_assign(_listen, t)
		elif e is InputEventJoypadButton:
			_cancel()                 # Start, or a controller button while a key is asked for
	elif e is InputEventKey and e.pressed and not e.echo:
		get_viewport().set_input_as_handled()
		if e.keycode == KEY_ESCAPE:
			_cancel()
		elif tab == 0:
			_assign(_listen, Settings.token(e))
	elif e is InputEventMouseButton and e.pressed and tab == 1:
		_cancel()                     # the click then does what it points at
	elif e is InputEventMouseButton and e.pressed:
		get_viewport().set_input_as_handled()
		_assign(_listen, Settings.token(e))


func _slot_input(e: InputEvent, i: int) -> void:
	if _listen < 0 and e is InputEventKey and e.pressed and not e.echo and e.keycode in [KEY_DELETE, KEY_BACKSPACE]:
		_assign(i, "")
		(_slots[i][0] as Button).accept_event()
	elif _listen < 0 and e is InputEventJoypadButton and e.pressed and e.button_index == JOY_BUTTON_X:
		_assign(i, "")
		(_slots[i][0] as Button).accept_event()

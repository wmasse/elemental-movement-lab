extends Control
## Key rebinding page (home screen and pause menu). Two slots per action.
##   Enter / click on a slot, then press the key or mouse button it should use.
##   Esc cancels, Delete or Backspace on a slot (while not listening) empties it.
## A key can only do one thing: binding it here takes it away from the action that had it.
##     page.setup(kit, {"back": Callable})      design size WIDTH x HEIGHT units

const Settings = preload("res://scripts/ui/settings/settings.gd")

const WIDTH := 716.0
const HEIGHT := 452.0
const ROW_H := 30.0
const LABEL_W := 146.0
const SLOT_W := 94.0
const COL_W := 350.0

var kit
var _slots: Array = []        # [button, action, slot]
var _listen := -1             # index into _slots while waiting for a key
var _note: Label
var _back: Button
var _reset: Button


func setup(the_kit, callbacks: Dictionary) -> void:
	kit = the_kit
	Settings.learn_defaults()
	var per_col := int(ceil(Settings.ACTIONS.size() / 2.0))
	var grid: Array = []
	for r in per_col:
		for col in 2:
			var idx := r + col * per_col
			if idx >= Settings.ACTIONS.size():
				continue
			var act: String = Settings.ACTIONS[idx][0]
			var x := col * (COL_W + 16.0)
			var y := r * (ROW_H + 4.0)
			kit.label(self, Settings.ACTIONS[idx][1], 14, Vector2(x + 2.0, y + 5.0))
			for k in 2:
				var b: Button = kit.button(self, "", Vector2(x + LABEL_W + k * (SLOT_W + 8.0), y), Vector2(SLOT_W, ROW_H),
					_start.bind(_slots.size()), 13, "card")
				b.gui_input.connect(_slot_input.bind(_slots.size()))
				_slots.append([b, act, k])
				grid.append(b)
	var by := per_col * (ROW_H + 4.0) + 12.0
	_note = kit.label(self, "", 13, Vector2(2, by - 4.0), kit.ink(0.7), WIDTH - 4.0)
	_reset = kit.button(self, "RESET TO DEFAULTS", Vector2(200, HEIGHT - 40.0), Vector2(250, 40), _on_reset, 18, "card")
	_back = kit.button(self, "BACK", Vector2(0, HEIGHT - 40.0), Vector2(180, 40), callbacks["back"], 19, "card")
	kit.grid(grid, 4)
	# Bottom row: the grid's last line leads down to BACK / RESET, and back up again.
	for b in [_back, _reset]:
		b.focus_neighbor_top = b.get_path_to(grid[grid.size() - 4])
		b.focus_neighbor_bottom = b.get_path_to(grid[0])
	_back.focus_neighbor_right = _back.get_path_to(_reset)
	_back.focus_neighbor_left = _back.get_path_to(_reset)
	_reset.focus_neighbor_left = _reset.get_path_to(_back)
	_reset.focus_neighbor_right = _reset.get_path_to(_back)
	for i in 4:
		grid[grid.size() - 4 + i].focus_neighbor_bottom = grid[grid.size() - 4 + i].get_path_to(_back if i < 2 else _reset)
		grid[i].focus_neighbor_top = grid[i].get_path_to(_back if i < 2 else _reset)
	_refresh()
	_hint()


func first_focus() -> Control:
	return _slots[0][0]


func listening() -> bool:
	return _listen >= 0


func _hint() -> void:
	_note.text = "Enter or click a slot, then press the new key or mouse button.   Delete empties a slot.   Esc cancels."


func _refresh() -> void:
	for i in _slots.size():
		var e: Array = _slots[i]
		var t: String = Settings.slots(e[1])[e[2]]
		(e[0] as Button).text = "press a key" if i == _listen else (Settings.token_text(t) if t != "" else "-")


func _start(i: int) -> void:
	_listen = i
	_note.text = "Press a key or mouse button for \"%s\".   Esc cancels." % _label_of(_slots[i][1])
	_refresh()


func _label_of(act: String) -> String:
	for row in Settings.ACTIONS:
		if row[0] == act:
			return row[1]
	return act


func _assign(i: int, t: String) -> void:
	var e: Array = _slots[i]
	var lost: String = Settings.rebind(e[1], e[2], t)
	_listen = -1
	_refresh()
	if lost != "":
		_note.text = "%s now does \"%s\". It was taken away from \"%s\"." % [Settings.token_text(t), _label_of(e[1]), lost]
	else:
		_hint()


func _on_reset() -> void:
	Settings.reset_binds()
	_listen = -1
	_refresh()
	_note.text = "Every key is back to its default."


## While waiting for a key, the very next key or mouse press is the answer: it must not
## reach the menu (or the game) as a normal press.
func _input(e: InputEvent) -> void:
	if _listen < 0 or not is_visible_in_tree():
		return
	if e is InputEventKey and e.pressed and not e.echo:
		get_viewport().set_input_as_handled()
		if e.keycode == KEY_ESCAPE:
			_listen = -1
			_refresh()
			_hint()
		else:
			_assign(_listen, Settings.token(e))
	elif e is InputEventMouseButton and e.pressed:
		get_viewport().set_input_as_handled()
		_assign(_listen, Settings.token(e))


func _slot_input(e: InputEvent, i: int) -> void:
	if _listen < 0 and e is InputEventKey and e.pressed and not e.echo and e.keycode in [KEY_DELETE, KEY_BACKSPACE]:
		_assign(i, "")
		(_slots[i][0] as Button).accept_event()

extends CanvasLayer
## On-screen keyboard for a controller: opens over the home screen or the Play Together menu
## when A is pressed on a text field (scripts/input/pad.gd), and types into that field.
## D-pad / left stick: choose a key. A: type it. X: delete. Y: capitals. B, Start or DONE: close.
## The first real key press or mouse use closes it, and the key goes to the field as usual, so
## whoever has a keyboard never meets it.

const Settings = preload("res://scripts/ui/settings/settings.gd")
const Kit = preload("res://scripts/ui/home/kit.gd")
const Hud = preload("res://scripts/hud.gd")

const ROWS := ["1234567890", "qwertyuiop", "asdfghjkl.", "zxcvbnm:-_"]
const COLS := 10
const KEY := Vector2(48, 40)
const GAP := 6.0
const PAD_X := 26.0
const TOP := 92.0                  # the first row, below the title and the text

var kit
var field: LineEdit
var title := ""
var capitals := false
var holder: Control                # the keys: what the controller walks (pad.gd menu_root)
var canvas: Control
var keys: Array = []               # every button, row by row
var _letters: Array = []           # [button, character]
var _size := Vector2.ZERO
var _panel := Rect2()
var _wash := Color.WHITE


func _ready() -> void:
	layer = 40
	process_mode = Node.PROCESS_MODE_ALWAYS
	canvas = Control.new()
	canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	canvas.mouse_filter = Control.MOUSE_FILTER_STOP
	canvas.draw.connect(_draw)
	add_child(canvas)


func open_for(f: LineEdit, theme: Dictionary, wash: Color, what: String) -> void:
	field = f
	title = what
	_wash = wash
	kit = Kit.new(theme)
	field.caret_column = field.text.length()
	_build(0)


func close() -> void:
	if is_queued_for_deletion():
		return
	if is_instance_valid(field) and field.is_visible_in_tree():
		field.grab_focus()
	queue_free()


# ---------------------------------------------------------------- keys

func _build(focus_on: int) -> void:
	if holder != null:
		holder.free()
	_size = canvas.size
	kit.s = clampf(_size.y / 720.0, 0.6, 3.0)
	holder = Control.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(holder)
	var wide := COLS * KEY.x + (COLS - 1) * GAP
	var high := (ROWS.size() + 1) * (KEY.y + GAP)
	_panel = Rect2((_size.x / kit.s - wide) * 0.5 - PAD_X, 330.0, wide + PAD_X * 2.0, TOP + high + 34.0)
	var o := _panel.position + Vector2(PAD_X, TOP)
	keys = []
	_letters = []
	for r in ROWS.size():
		for c in COLS:
			var ch: String = ROWS[r][c]
			var b: Button = kit.button(holder, ch, o + Vector2(c * (KEY.x + GAP), r * (KEY.y + GAP)), KEY, func(): _type(ch), 18, "card")
			_tight(b)
			keys.append(b)
			_letters.append([b, ch])
	# the last row: four wide keys
	var y := ROWS.size() * (KEY.y + GAP)
	var x := 0.0
	for k in [["ABC", 2, _shift], ["SPACE", 3, _type.bind(" ")], ["DELETE", 2, _delete], ["DONE", 3, close]]:
		var w: float = k[1] * (KEY.x + GAP) - GAP
		var b: Button = kit.button(holder, k[0], o + Vector2(x, y), Vector2(w, KEY.y), k[2], 16, "card")
		_tight(b)
		keys.append(b)
		x += w + GAP
	_neighbours()
	_relabel()
	keys[focus_on].grab_focus.call_deferred()
	canvas.queue_redraw()


## Single characters need no side margins, or the glyph is clipped.
func _tight(b: Button) -> void:
	for st in ["normal", "hover", "focus", "pressed", "disabled"]:
		var box: StyleBox = b.get_theme_stylebox(st)
		box.content_margin_left = 0.0
		box.content_margin_right = 0.0


func _neighbours() -> void:
	var n := ROWS.size() * COLS
	kit.grid(keys.slice(0, n), COLS)
	var spans := [[0, 1], [2, 4], [5, 6], [7, 9]]      # the columns above each wide key
	for i in 4:
		var w: Button = keys[n + i]
		var mid: int = [0, 3, 5, 8][i]
		w.focus_neighbor_left = w.get_path_to(keys[n + (i + 3) % 4])
		w.focus_neighbor_right = w.get_path_to(keys[n + (i + 1) % 4])
		w.focus_neighbor_top = w.get_path_to(keys[n - COLS + mid])
		w.focus_neighbor_bottom = w.get_path_to(keys[mid])
		for c in range(spans[i][0], spans[i][1] + 1):
			var above: Button = keys[n - COLS + c]
			above.focus_neighbor_bottom = above.get_path_to(w)
			var top: Button = keys[c]
			top.focus_neighbor_top = top.get_path_to(w)


func _relabel() -> void:
	for l in _letters:
		l[0].text = l[1].to_upper() if capitals else l[1]
	keys[ROWS.size() * COLS].text = "abc" if capitals else "ABC"


func _shift() -> void:
	capitals = not capitals
	_relabel()
	canvas.queue_redraw()


func _type(ch: String) -> void:
	if not is_instance_valid(field) or (field.max_length > 0 and field.text.length() >= field.max_length):
		return
	_set_text(field.text + (ch.to_upper() if capitals else ch))


func _delete() -> void:
	if is_instance_valid(field):
		_set_text(field.text.left(-1) if field.text != "" else "")


func _set_text(t: String) -> void:
	field.text = t
	field.caret_column = t.length()
	field.text_changed.emit(t)          # setting the text does not send it
	canvas.queue_redraw()


# ---------------------------------------------------------------- input

## Added last to the scene, so this sees every event before the menu underneath.
func _input(e: InputEvent) -> void:
	if is_queued_for_deletion():
		return
	if e is InputEventJoypadButton and e.pressed:
		match e.button_index:
			JOY_BUTTON_B, JOY_BUTTON_START:
				close()
			JOY_BUTTON_X:
				_delete()
			JOY_BUTTON_Y:
				_shift()
			_:
				return
		get_viewport().set_input_as_handled()
	elif e is InputEventKey and e.pressed:
		close()                           # a keyboard after all: the key goes on to the field
		if e.keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
	elif e is InputEventMouseButton and e.pressed:
		close()


func _process(_delta: float) -> void:
	if is_queued_for_deletion():
		return
	if not is_instance_valid(field) or not field.is_visible_in_tree() or not Settings.pad_mode:
		close()                           # the menu changed underneath, or the mouse is in use
	elif canvas.size != _size:
		_build(maxi(keys.find(get_viewport().gui_get_focus_owner()), 0))


# ---------------------------------------------------------------- drawing

func _draw() -> void:
	if kit == null or not is_instance_valid(field):
		return
	canvas.draw_rect(Rect2(Vector2.ZERO, canvas.size), kit.ink(0.4))
	var r := _panel
	canvas.draw_rect(Rect2((r.position + Vector2(8, 8)) * kit.s, r.size * kit.s), Color(_wash.r, _wash.g, _wash.b, 0.9))
	canvas.draw_rect(Rect2(r.position * kit.s, r.size * kit.s), Hud.PAPER)
	canvas.draw_rect(Rect2(r.position * kit.s, r.size * kit.s), kit.ink(), false, 3.0 * kit.s)
	kit.text(canvas, r.position + Vector2(PAD_X, 32.0), title, 20, kit.ink(), 0, 0.0, kit.slant)
	kit.text(canvas, r.position + Vector2(r.size.x - PAD_X, 30.0), "%d / %d" % [field.text.length(), field.max_length], 12, kit.ink(0.55), 2)
	# the text so far, with a caret; a long one shows its end
	var line := Rect2(r.position + Vector2(PAD_X, 44.0), Vector2(r.size.x - PAD_X * 2.0, 34.0))
	canvas.draw_rect(Rect2(line.position * kit.s, line.size * kit.s), Color(1, 1, 1, 0.75))
	canvas.draw_rect(Rect2(line.position * kit.s, line.size * kit.s), kit.ink(), false, 2.0 * kit.s)
	var t := field.text
	while t != "" and kit.tw(t, 19) > line.size.x - 28.0:
		t = t.substr(1)
	kit.text(canvas, line.position + Vector2(12.0, 24.0), t, 19, kit.ink())
	var cx: float = line.position.x + 14.0 + kit.tw(t, 19)
	kit.line(canvas, Vector2(cx, line.position.y + 7.0), Vector2(cx, line.position.y + 27.0), kit.ink(), 2.0)
	kit.text(canvas, r.position + Vector2(PAD_X, r.size.y - 14.0), "A: type      X: delete      Y: capitals      B: close", 12, kit.ink(0.6))

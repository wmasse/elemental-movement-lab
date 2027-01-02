extends Control
## One line of the settings page: a name on the left, a value on the right.
## It is a single focus stop: left / right change the value (keyboard, controller d-pad),
## Enter flips a toggle or steps a choice, and the mouse clicks or drags the value.
##   kind "slider": opts {"lo", "hi", "step", "show": Callable(value) -> String}
##                  "typed": true: digits typed on the focused row are a new value (Enter, or leaving the
##                  row, takes it; backspace corrects), and a held arrow speeds up after a while
##   kind "choice": opts {"values": Array, "names": Array of String}
##   kind "toggle": value is a bool
##   kind "swatch": value is an id; opts {"ids": Array, "colors": {id: Color}, "no": Callable(id) -> bool (crossed
##                  out, cannot be taken), "live": Callable() -> bool (false: none of them is in use now)}

var kit
var title := ""
var kind := "toggle"
var value
var opts := {}
var on_change: Callable
var _drag := false
var _typing := ""             # what has been typed so far
var _run := 0                 # steps in a row, while an arrow is held
var _run_at := -1000


func setup(the_kit, row_title: String, row_kind: String, start, row_opts: Dictionary, changed: Callable) -> void:
	kit = the_kit
	title = row_title
	kind = row_kind
	value = start
	opts = row_opts
	on_change = changed
	focus_mode = Control.FOCUS_ALL
	mouse_entered.connect(kit._hover.bind(self))
	focus_entered.connect(queue_redraw)
	focus_exited.connect(_take_typed)
	focus_exited.connect(queue_redraw)
	kit.hold_sides(self)


func _value_x() -> float:
	return size.x * 0.5


func _shown() -> String:
	match kind:
		"toggle":
			return "ON" if value else "OFF"
		"choice":
			var i: int = opts["values"].find(value)
			return opts["names"][maxi(i, 0)]
	return opts["show"].call(value) if _typing == "" else _typing + "_"


## Pixels from one swatch to the next; the first starts at _value_x().
func _swatch_step() -> float:
	return (size.x - _value_x() - kit.px(10)) / opts["ids"].size()


## `anyway`: also when it is the value already (a click on a swatch while another scheme is in use).
func _assign(v, anyway := false) -> void:
	if kind == "slider":
		v = clampf(snappedf(v, opts["step"]), opts["lo"], opts["hi"])
	if v == value and not anyway:
		return
	value = v
	queue_redraw()
	on_change.call(value)


func _step(dir: int) -> void:
	match kind:
		"toggle":
			_assign(not value)
		"choice":
			var vals: Array = opts["values"]
			_assign(vals[(maxi(vals.find(value), 0) + dir + vals.size()) % vals.size()])
		"swatch":
			var ids: Array = opts["ids"]
			var at: int = maxi(ids.find(value), 0)
			for i in ids.size():
				at = (at + dir + ids.size()) % ids.size()
				if not opts["no"].call(ids[at]):
					break
			_assign(ids[at])
		"slider":
			var now := Time.get_ticks_msec()
			_run = _run + 1 if now - _run_at < 200 else 0
			_run_at = now
			_typing = ""
			_assign(value + dir * opts["step"] * (5.0 if opts.get("typed", false) and _run > 8 else 1.0))


## True when the key was part of a number.
func _type(e: InputEventKey) -> bool:
	if not e.pressed or kind != "slider" or not opts.get("typed", false):
		return false
	var c := char(e.unicode) if e.unicode > 0 else ""
	if c == ",":
		c = "."
	if c != "" and c in "0123456789" or (c == "." and not "." in _typing):
		if _typing.length() < 5:
			_typing += c
	elif e.keycode == KEY_BACKSPACE and _typing != "":
		_typing = _typing.left(-1)
	elif e.keycode in [KEY_ENTER, KEY_KP_ENTER] and _typing != "":
		_take_typed()
	else:
		return false
	queue_redraw()
	return true


func _take_typed() -> void:
	var t := _typing
	_typing = ""
	if t.is_valid_float():
		_assign(float(t))


func _track() -> Vector2:      # x start and length of the slider bar, in pixels
	var x0 := _value_x()
	return Vector2(x0, size.x - x0 - kit.px(78))


func _gui_input(e: InputEvent) -> void:
	if e is InputEventKey and _type(e):
		accept_event()
	elif e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		if e.pressed:
			grab_focus()
			if kind == "slider":
				_drag = true
				_slide(e.position.x)
			elif kind == "toggle":
				_step(1)
			elif kind == "swatch":
				var i := int((e.position.x - _value_x()) / _swatch_step())
				if i >= 0 and i < opts["ids"].size() and not opts["no"].call(opts["ids"][i]):
					_assign(opts["ids"][i], true)
			else:
				_step(-1 if e.position.x < (_value_x() + size.x) * 0.5 else 1)
		else:
			_drag = false
		accept_event()
	elif e is InputEventMouseMotion and _drag:
		_slide(e.position.x)
		accept_event()
	elif e.is_action_pressed("ui_left", true):
		_step(-1)
		accept_event()
	elif e.is_action_pressed("ui_right", true):
		_step(1)
		accept_event()
	elif e.is_action_pressed("ui_accept") and kind != "slider":
		_step(1)
		accept_event()


func _slide(x: float) -> void:
	_typing = ""
	var tr := _track()
	var k := clampf((x - tr.x) / maxf(tr.y, 1.0), 0.0, 1.0)
	_assign(lerpf(opts["lo"], opts["hi"], k))


func _draw() -> void:
	var s: float = kit.s
	var h := size.y / s
	var w := size.x / s
	var focused := has_focus()
	var ink: Color = kit.ink()
	var fill: Color = kit.th["accent"] if focused else kit.th["paper"]
	kit.poly(self, kit.para(0.0, 0.0, w - kit.SKEW * h, h), fill, 2.6 if focused else 1.6)
	var base := h * 0.5 + 6.0
	kit.text(self, Vector2(16.0 + kit.SKEW * h * 0.5, base), title, 16, ink)
	if kind == "swatch":
		_draw_swatches(h, focused)
		return
	var shown := _shown()
	if kind == "slider":
		var tr := _track() / s
		var y := h * 0.5
		var k: float = inverse_lerp(opts["lo"], opts["hi"], value)
		kit.line(self, Vector2(tr.x, y), Vector2(tr.x + tr.y, y), kit.ink(0.3), 5.0)
		kit.line(self, Vector2(tr.x, y), Vector2(tr.x + tr.y * k, y), ink, 5.0)
		var kx := tr.x + tr.y * k
		kit.poly(self, kit.para(kx - 7.0, y - 10.0, 9.0, 20.0), kit.th["paper"], 2.0)
		kit.text(self, Vector2(w - 18.0, base), shown, 16, ink, 2)
	else:
		var cx := (_value_x() / s + w) * 0.5 - 6.0
		kit.text(self, Vector2(cx, base), shown, 16, ink, 1)
		if kind == "choice":
			var a: Color = kit.ink(0.9 if focused else 0.4)
			var half: float = maxf(kit.tw(shown, 16) * 0.5 + 22.0, 64.0)
			for dir in [-1.0, 1.0]:
				var tip := Vector2(cx + dir * (half + 8.0), h * 0.5)
				kit.poly(self, PackedVector2Array([tip, tip + Vector2(-dir * 9.0, -7.0), tip + Vector2(-dir * 9.0, 7.0)]), a, 0.0)


func _draw_swatches(h: float, focused: bool) -> void:
	var s: float = kit.s
	var step := _swatch_step() / s
	var live: bool = opts["live"].call()
	for i in opts["ids"].size():
		var id: String = opts["ids"][i]
		var c := Vector2(_value_x() / s + step * (i + 0.5), h * 0.5)
		var on: bool = live and id == value
		var no: bool = opts["no"].call(id)
		var r := 6.0 if no else (11.5 if on else 8.5)
		draw_circle(c * s, (r + (2.5 if on else 1.5)) * s, kit.ink(0.45 if no else 1.0), true, -1.0, true)
		if on:
			draw_circle(c * s, (r + 0.5) * s, kit.th["paper"], true, -1.0, true)
			r -= 2.0
		var col: Color = opts["colors"][id]
		draw_circle(c * s, r * s, col.lerp(kit.th["paper"], 0.6) if no else col, true, -1.0, true)
		if no:
			kit.line(self, c + Vector2(-5, 5), c + Vector2(5, -5), kit.ink(0.8), 1.8)
	if not live and focused:        # where left / right start from
		var x := _value_x() / s + step * (maxi(opts["ids"].find(value), 0) + 0.5)
		kit.poly(self, PackedVector2Array([Vector2(x - 4, h - 2), Vector2(x + 4, h - 2), Vector2(x, h - 6)]), kit.ink(), 0.0)

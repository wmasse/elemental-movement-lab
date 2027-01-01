extends Control
## One line of the settings page: a name on the left, a value on the right.
## It is a single focus stop: left / right change the value (keyboard, controller d-pad),
## Enter flips a toggle or steps a choice, and the mouse clicks or drags the value.
##   kind "slider": opts {"lo", "hi", "step", "show": Callable(value) -> String}
##   kind "choice": opts {"values": Array, "names": Array of String}
##   kind "toggle": value is a bool

var kit
var title := ""
var kind := "toggle"
var value
var opts := {}
var on_change: Callable
var _drag := false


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
	return opts["show"].call(value)


func _assign(v) -> void:
	if kind == "slider":
		v = clampf(snappedf(v, opts["step"]), opts["lo"], opts["hi"])
	if v == value:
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
		"slider":
			_assign(value + dir * opts["step"])


func _track() -> Vector2:      # x start and length of the slider bar, in pixels
	var x0 := _value_x()
	return Vector2(x0, size.x - x0 - kit.px(78))


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		if e.pressed:
			grab_focus()
			if kind == "slider":
				_drag = true
				_slide(e.position.x)
			elif kind == "toggle":
				_step(1)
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

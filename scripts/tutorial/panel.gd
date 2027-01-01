extends CanvasLayer
## The tutorial's prompt, drawn in the HUD / menu language with scripts/ui/home/kit.gd: one
## leaning paper plate bottom-centre, the element's wash behind it, keys as ink caps, one pip
## per step. Also the marker in the world and the finish card. Reads everything from tutorial.gd.
## Design units: 720 high, like the HUD.

const Kit = preload("res://scripts/ui/home/kit.gd")
const Themes = preload("res://scripts/ui/home/themes.gd")
const Hud = preload("res://scripts/hud.gd")
const Steps = preload("res://scripts/tutorial/steps.gd")

# ---- layout: move or resize the prompt here ----
const BOTTOM := 672.0              # lower edge of the plate
const MAX_TEXT := 600.0            # longer prompts go onto a second line
const MIN_W := 380.0
const SIZE_SAY := 20.0
const SIZE_HINT := 14.0
const PAD := 26.0

var t                              # tutorial.gd
var kit
var canvas: Control
var hud
var W := 1280.0
var _pop := 0.0                    # 1 -> 0 when a new step appears
var _shown := -1
var _hint_t := 0.0
var _card_t := 0.0
var _shift := 0.0                  # how far the prompt has moved aside for the controls list


func _ready() -> void:
	layer = 6
	kit = Kit.new(Themes.theme("a"))
	canvas = Control.new()
	canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.draw.connect(_draw)
	add_child(canvas)
	canvas.visible = DisplayServer.get_name() != "headless"


func _process(delta: float) -> void:
	if hud == null:
		for c in t.main.get_children():
			if c.get_script() == Hud:
				hud = c
				hud.general = Hud.GENERAL.filter(func(row): return row[1] != "Restart run")   # no run here
	if hud != null:
		# The controls list opens itself on an element change: not while a prompt is up. H still works.
		hud.help_until = 0.0
	if _shown != t.at:
		_shown = t.at
		_pop = 1.0
	_pop = lerpf(_pop, 0.0, minf(1.0, 10.0 * delta))
	_hint_t = move_toward(_hint_t, 0.0 if t.is_finished() or t.hint() == "" else 1.0, 4.0 * delta)
	var card: bool = t.card_open()
	_card_t = move_toward(_card_t, 1.0 if card else 0.0, 4.0 * delta)
	canvas.queue_redraw()


func _el(el: String) -> Color:
	return Hud.EL[el][0]


# ---------------------------------------------------------------- text with key caps

## "Hold {jump} to hover" -> lines of [is_key, text, x, width], wrapped to `max_w`.
func _flow(text: String, size: float, max_w: float) -> Array:
	var space: float = kit.tw(" ", size)
	var lines: Array = []
	var line: Array = []
	var x := 0.0
	# Each word may have a cap glued to punctuation: "{jump}," stays together.
	for word in text.split(" ", false):
		var bits: Array = []
		var w := 0.0
		var rest := word
		while rest != "":
			var a := rest.find("{")
			var b := rest.find("}")
			if a == 0 and b > 0:
				var cap: String = t.key_text(rest.substr(1, b - 1))
				var cw: float = kit.tw(cap, size * 0.8) + size * 0.95
				bits.append([true, cap, w, cw])
				w += cw
				rest = rest.substr(b + 1)
			else:
				var plain := rest if a < 0 else rest.substr(0, a)
				var pw: float = kit.tw(plain, size)
				bits.append([false, plain, w, pw])
				w += pw
				rest = rest.substr(plain.length())
		if x > 0.0 and x + w > max_w:
			lines.append([line, x - space])
			line = []
			x = 0.0
		for bit in bits:
			bit[2] += x
			line.append(bit)
		x += w + space
	lines.append([line, maxf(x - space, 0.0)])
	return lines


## _flow(), but a prompt that needs two lines gets two of about the same length.
func _wrap(text: String, size: float) -> Array:
	var lines := _flow(text, size, MAX_TEXT)
	if lines.size() == 2:
		var even := _flow(text, size, maxf((lines[0][1] + lines[1][1]) * 0.5 + 40.0, 260.0))
		if even.size() == 2:
			return even
	return lines


## One line of _flow() with its left edge at x and its baseline at y.
func _line(line: Array, x: float, y: float, size: float, col: Color) -> void:
	for bit in line:
		if bit[0]:
			var h := size * 1.22
			var k: float = kit.SKEW * h
			kit.poly(canvas, kit.para(x + bit[2] - k * 0.5 + 2.0, y - size * 0.93, bit[3] - 4.0, h), kit.ink(col.a), 0.0)
			kit.text(canvas, Vector2(x + bit[2] + bit[3] * 0.5, y - size * 0.05), bit[1], size * 0.8,
				Color(Hud.PAPER.r, Hud.PAPER.g, Hud.PAPER.b, col.a), 1)
		else:
			kit.text(canvas, Vector2(x + bit[2], y), bit[1], size, col)


func _widest(lines: Array) -> float:
	var w := 0.0
	for l in lines:
		w = maxf(w, l[1])
	return w


func _lines(lines: Array, cx: float, y: float, step: float, size: float, col: Color) -> float:
	for l in lines:
		_line(l[0], cx - l[1] * 0.5, y, size, col)
		y += step
	return y


# ---------------------------------------------------------------- frame

func _draw() -> void:
	kit.s = clampf(canvas.size.y / 720.0, 0.6, 3.0)
	W = canvas.size.x / kit.s
	if t.is_finished():
		if _card_t > 0.01:
			_draw_card()
		return
	if t.target != null and not t.wrong_element() and t.cheer <= 0.0:
		_draw_marker(t.target)
	_draw_prompt()


## Centre of the prompt: the middle, or beside the controls list while that is open.
func _centre(half_w: float) -> float:
	var cx := W * 0.5
	if hud != null and hud.help_t > 0.02:
		var limit := W - 26.0 - 372.0 - 130.0 - half_w
		cx = lerpf(cx, clampf(limit, half_w + 24.0, cx), hud.help_t)
	return cx


func _draw_prompt() -> void:
	var wash := _el(t.p.el_name)
	var good: bool = t.cheer > 0.0
	var say: Array = _wrap(t.say(), SIZE_SAY)
	var hint: Array = _wrap(t.hint(), SIZE_HINT) if t.hint() != "" else []
	var say_h := say.size() * 28.0
	var hint_h := (hint.size() * 19.0 + 2.0) * _hint_t if not hint.is_empty() else 0.0
	var w := maxf(maxf(_widest(say), _widest(hint)) + PAD * 2.0 + 20.0, MIN_W)
	var h := 20.0 + say_h + hint_h + 30.0
	var cx := _centre(w * 0.5)
	var x: float = cx - w * 0.5 - kit.SKEW * h * 0.5
	var y := BOTTOM - h + _pop * 10.0
	kit.plate(canvas, x, y, w, h, Color(Hud.GOOD.r, Hud.GOOD.g, Hud.GOOD.b, 0.95) if good else Color(wash.r, wash.g, wash.b, 0.9))

	# Tab hanging off the top-left corner: whose tutorial, how far.
	var head := "%s · %d/%d" % [t.element.to_upper(), t.at + 1, t.steps.size()]
	var hw: float = kit.tw(head, 13) + 28.0
	var hx: float = x + kit.SKEW * h + 12.0
	kit.poly(canvas, kit.para(hx, y - 13.0, hw, 21.0), _el(t.element), 2.0)
	kit.text(canvas, Vector2(hx + 16.0, y + 2.5), head, 13, Hud.PAPER, 0, 4.0)

	var ty := y + 36.0
	ty = _lines(say, cx, ty, 28.0, SIZE_SAY, kit.ink())
	if not hint.is_empty():
		_lines(hint, cx, ty - 3.0, 19.0, SIZE_HINT, kit.ink(0.72 * _hint_t))
	if good:
		_tick(Vector2(x + w - 8.0 + kit.SKEW * h * 0.5, y + h * 0.5 - 6.0), 17.0 * (1.0 + 0.5 * maxf(t.cheer / t.CHEER - 0.7, 0.0)))

	# Pips, and the way past.
	var py := y + h - 20.0
	var px: float = x + kit.SKEW * (h - (py - y)) + 18.0
	for i in t.steps.size():
		var r: String = t.results[i]
		var cell: PackedVector2Array = kit.para(px + i * 19.0, py, 14.0, 8.0)
		if r == "done":
			kit.poly(canvas, cell, Hud.GOOD, 1.5)
		elif r == "skipped":
			kit.poly(canvas, cell, kit.ink(0.3), 1.5, kit.ink(0.6))
		else:
			kit.poly(canvas, cell, Hud.PAPER_DIM, 1.5, kit.ink(1.0 if i == t.at else 0.45))
			if i == t.at and t.progress > 0.02:
				kit.poly(canvas, kit.para(px + i * 19.0, py, 14.0 * t.progress, 8.0), Hud.GATE, 0.0)
	var skip: Array = _flow(Steps.SKIP, 12.0, MAX_TEXT)
	var sx: float = x + w + kit.SKEW * (h - (py - y)) - 24.0 - skip[0][1]
	if t.skip_t > 0.0:
		kit.poly(canvas, kit.para(sx - 6.0, py - 4.0, (skip[0][1] + 10.0) * minf(t.skip_t, 1.0), 17.0), Hud.GATE, 0.0)
	_line(skip[0][0], sx, py + 9.0, 12.0, kit.ink(0.75))


func _tick(c: Vector2, r: float) -> void:
	canvas.draw_circle(c * kit.s, r * kit.s, kit.ink(), true, -1.0, true)
	canvas.draw_circle(c * kit.s, (r - 2.2) * kit.s, Hud.GOOD, true, -1.0, true)
	var pts := PackedVector2Array([(c + Vector2(-0.45, 0.02) * r) * kit.s, (c + Vector2(-0.12, 0.38) * r) * kit.s,
		(c + Vector2(0.48, -0.36) * r) * kit.s])
	canvas.draw_polyline(pts, Hud.PAPER, 3.4 * kit.s, true)


# ---------------------------------------------------------------- finish card

func _draw_card() -> void:
	var c := _el(t.element)
	var keys: Array = t.card_keys()
	var flows: Array = []
	var total := 0.0
	for k in keys:
		var f: Array = _flow(k, 15.0, 500.0)
		flows.append(f)
		total += f[0][1]
	var gap := 30.0
	total += gap * (keys.size() - 1)
	var w := maxf(total + 90.0, 520.0)
	var h := 134.0
	var cx := _centre(w * 0.5)
	var x: float = cx - w * 0.5 - kit.SKEW * h * 0.5
	var y := BOTTOM - h + (1.0 - _card_t) * 30.0
	kit.plate(canvas, x, y, w, h, Color(c.r, c.g, c.b, 0.9), null, 7.0)
	var head := "TUTORIAL · %s" % t.element.to_upper()
	var hw: float = kit.tw(head, 15) + 32.0
	var hx: float = x + kit.SKEW * h + 14.0
	kit.poly(canvas, kit.para(hx, y - 14.0, hw, 25.0), c, 2.2)
	kit.text(canvas, Vector2(hx + 19.0, y + 4.0), head, 15, Hud.PAPER, 0, 4.0)
	kit.text(canvas, Vector2(cx + 8.0, y + 50.0), String(t.hero_name()).to_upper() + " IS READY", 30, kit.ink(), 1, 0.0, kit.slant)
	kit.text(canvas, Vector2(cx, y + 76.0), Steps.FINISHED, 15, kit.ink(0.72), 1)
	kit.line(canvas, Vector2(x + 34.0, y + 90.0), Vector2(x + w - 14.0, y + 90.0), kit.ink(0.3), 1.4)
	var kx := cx - total * 0.5 - 6.0
	for f in flows:
		_line(f[0][0], kx, y + 117.0, 15.0, kit.ink())
		kx += f[0][1] + gap


# ---------------------------------------------------------------- marker (the next-gate marker's look)

func _draw_marker(target: Vector3) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var local: Vector3 = cam.global_transform.affine_inverse() * target
	var beat := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.005)
	var margin := 64.0
	var at := Vector2.ZERO
	if local.z < -0.1:
		at = cam.unproject_position(target) / kit.s
		if at.x > margin and at.x < W - margin and at.y > margin and at.y < 720.0 - margin:
			var q := at + Vector2(0, -10.0 - beat * 4.0)
			kit.poly(canvas, PackedVector2Array([q + Vector2(-9, -12), q + Vector2(9, -12), q]), Hud.GATE, 2.0)
			return
	# Off screen: an arrow at the edge, pointing the way.
	var centre := Vector2(W * 0.5, 360.0)
	var dir := (at - centre) if local.z < -0.1 else Vector2(local.x, -local.y)
	dir = dir.normalized() if dir.length() > 0.001 else Vector2.DOWN
	var half := Vector2(W * 0.5 - margin, 360.0 - margin)
	var q := centre + dir * minf(half.x / maxf(absf(dir.x), 0.0001), half.y / maxf(absf(dir.y), 0.0001))
	var side := dir.orthogonal()
	var sz := 17.0 + beat * 3.0
	kit.poly(canvas, PackedVector2Array([q + dir * sz, q - dir * sz * 0.7 + side * sz * 0.85, q - dir * sz * 0.25,
		q - dir * sz * 0.7 - side * sz * 0.85]), Hud.GATE, 2.4)

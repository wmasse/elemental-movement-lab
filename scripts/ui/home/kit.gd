extends RefCounted
## Menu building blocks in the HUD's Line & Wash language (scripts/hud.gd): paper plates
## with ink outlines and one tilt, a misregistered colour wash behind them, one highlight.
## Used by the home screen, the pause menu and the settings pages so they are one family.
##
## Everything is given in 720p design units and built at `s` pixels per unit (text is laid
## out at its real pixel size, so it stays sharp at 1440p and above). When the window
## changes size the owner sets `s` again and rebuilds its page.
##
## Focus: every control made here can take keyboard / controller focus, hovering with the
## mouse moves the same focus (one highlight, never two), and chain() / grid() set explicit
## focus neighbours so a controller's d-pad can walk the menu.

const Hud = preload("res://scripts/hud.gd")
const Settings = preload("res://scripts/ui/settings/settings.gd")
const SKEW: float = Hud.SKEW

var th: Dictionary            # colours, see scripts/ui/home/themes.gd
var s := 1.0
var font: Font
var slant: Font
var hand: Font                # handwriting for pencil notes (falls back to the main font)


func _init(theme: Dictionary) -> void:
	th = theme
	var sf := SystemFont.new()
	sf.font_names = PackedStringArray(["Bahnschrift", "Segoe UI Semibold", "Segoe UI", "Arial"])
	sf.font_weight = 700
	sf.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	sf.multichannel_signed_distance_field = false
	font = sf
	var fv := FontVariation.new()
	fv.base_font = sf
	fv.variation_transform = Transform2D(Vector2(1, 0), Vector2(SKEW, 1), Vector2.ZERO)
	slant = fv
	var hf := SystemFont.new()
	hf.font_names = PackedStringArray(["Ink Free", "Segoe Print", "Comic Sans MS", "Bahnschrift", "Arial"])
	hf.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	hand = hf


func px(v: float) -> float:
	return roundf(v * s)


func fs(size: float) -> int:
	return maxi(6, int(round(size * s)))


func ink(a := 1.0) -> Color:
	var c: Color = th["ink"]
	return Color(c.r, c.g, c.b, a)


# ------------------------------------------------------------------ controls

func box(bg: Color, border := 2.0, skew := 0.0, wash := Color(0, 0, 0, 0)) -> StyleBoxFlat:
	var b := StyleBoxFlat.new()
	b.bg_color = bg
	b.border_color = th["ink"]
	b.set_border_width_all(int(maxf(round(border * s), 1.0)) if border > 0.0 else 0)
	b.skew = Vector2(skew, 0)
	b.anti_aliasing = true
	b.content_margin_left = px(14)
	b.content_margin_right = px(14)
	b.content_margin_top = px(3)
	b.content_margin_bottom = px(3)
	if wash.a > 0.0:
		b.shadow_color = wash
		b.shadow_size = 1
		b.shadow_offset = Vector2(px(4), px(4))
	return b


func label(parent: Control, text: String, size: float, pos: Vector2, col = null, width := 0.0, f: Font = null) -> Label:
	var l := Label.new()
	l.text = text
	l.position = Vector2(px(pos.x), px(pos.y))
	l.add_theme_font_override("font", f if f != null else font)
	l.add_theme_font_size_override("font_size", fs(size))
	l.add_theme_color_override("font_color", col if col != null else th["ink"])
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	if width > 0.0:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size = Vector2(px(width), 0)
		l.size = Vector2(px(width), 0)
	return l


## A menu button. style "" = the theme's ("card" plate or "text" line); wash = the colour
## of the offset plate behind a card.
func button(parent: Control, text: String, pos: Vector2, size: Vector2, fn: Callable, font_size := 20.0,
		style := "", wash := Color(0, 0, 0, 0)) -> Button:
	var b := Button.new()
	b.text = text
	b.position = Vector2(px(pos.x), px(pos.y))
	b.size = Vector2(px(size.x), px(size.y))
	b.clip_text = true
	b.focus_mode = Control.FOCUS_ALL
	b.add_theme_font_override("font", font)
	b.add_theme_font_size_override("font_size", fs(font_size))
	var kind: String = style if style != "" else th["button"]
	var accent: Color = th["accent"]
	if kind == "text":
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		var none := StyleBoxEmpty.new()
		none.content_margin_left = px(14)
		none.content_margin_right = px(14)
		for st in ["normal", "hover", "disabled"]:
			b.add_theme_stylebox_override(st, none)
		b.add_theme_stylebox_override("focus", box(accent, 0.0, SKEW))
		b.add_theme_stylebox_override("pressed", box(th["ink"], 0.0, SKEW))
	else:
		b.add_theme_stylebox_override("normal", box(th["paper"], 2.0, SKEW, wash))
		b.add_theme_stylebox_override("hover", box(th["paper"], 2.0, SKEW, wash))
		b.add_theme_stylebox_override("focus", box(accent, 3.0, SKEW))
		b.add_theme_stylebox_override("pressed", box(th["ink"], 2.0, SKEW))
		b.add_theme_stylebox_override("disabled", box(th["dim"], 2.0, SKEW))
	for c in ["font_color", "font_hover_color", "font_focus_color"]:
		b.add_theme_color_override(c, th["ink"])
	b.add_theme_color_override("font_disabled_color", ink(0.45))
	b.add_theme_color_override("font_pressed_color", th["paper"])
	b.add_theme_color_override("font_hover_pressed_color", th["paper"])
	b.mouse_entered.connect(_hover.bind(b))
	b.pressed.connect(fn)
	parent.add_child(b)
	return b


func _hover(c: Control) -> void:
	# Not while a controller is in use: a page opening under the resting mouse would steal the focus.
	if not (c is BaseButton and c.disabled) and not Settings.pad_mode:
		c.grab_focus()


func edit(parent: Control, text: String, hint: String, pos: Vector2, size: Vector2, max_len: int) -> LineEdit:
	var e := LineEdit.new()
	e.text = text
	e.placeholder_text = hint
	e.position = Vector2(px(pos.x), px(pos.y))
	e.size = Vector2(px(size.x), px(size.y))
	e.max_length = max_len
	e.context_menu_enabled = false
	e.add_theme_font_override("font", font)
	e.add_theme_font_size_override("font_size", fs(17))
	e.add_theme_stylebox_override("normal", box(Color(1, 1, 1, 0.75), 2.0))
	e.add_theme_stylebox_override("focus", box(th["accent"].lerp(Color.WHITE, 0.55), 3.0))
	e.add_theme_color_override("font_color", th["ink"])
	e.add_theme_color_override("font_placeholder_color", ink(0.45))
	e.add_theme_color_override("caret_color", th["ink"])
	e.add_theme_color_override("selection_color", th["accent"])
	e.add_theme_color_override("font_selected_color", th["ink"])
	parent.add_child(e)
	return e


## Up / down neighbours along a list (wrapping), for keyboard and controller.
func chain(list: Array) -> void:
	var n := list.size()
	for i in n:
		var c: Control = list[i]
		var prev: Control = list[(i - 1 + n) % n]
		var next: Control = list[(i + 1) % n]
		c.focus_neighbor_top = c.get_path_to(prev)
		c.focus_neighbor_bottom = c.get_path_to(next)
		c.focus_previous = c.get_path_to(prev)
		c.focus_next = c.get_path_to(next)


## Neighbours for a row-major grid with `cols` columns (wrapping in both directions).
func grid(list: Array, cols: int) -> void:
	var n := list.size()
	var rows := int(ceil(n / float(cols)))
	for i in n:
		var c: Control = list[i]
		var r := i / cols
		var k := i % cols
		var row_len := mini(cols, n - r * cols)
		c.focus_neighbor_left = c.get_path_to(list[r * cols + (k - 1 + row_len) % row_len])
		c.focus_neighbor_right = c.get_path_to(list[r * cols + (k + 1) % row_len])
		var up := ((r - 1 + rows) % rows) * cols + k
		var down := ((r + 1) % rows) * cols + k
		c.focus_neighbor_top = c.get_path_to(list[mini(up, n - 1)])
		c.focus_neighbor_bottom = c.get_path_to(list[mini(down, n - 1)])
		c.focus_previous = c.get_path_to(list[(i - 1 + n) % n])
		c.focus_next = c.get_path_to(list[(i + 1) % n])


## Left / right stay on the control (for rows that use them to change a value).
func hold_sides(c: Control) -> void:
	c.focus_neighbor_left = NodePath(".")
	c.focus_neighbor_right = NodePath(".")


# ------------------------------------------------------------------ drawing (on any CanvasItem)

static func para(x: float, y: float, w: float, h: float, shift := 0.0) -> PackedVector2Array:
	var k := SKEW * h
	return PackedVector2Array([Vector2(x + k + shift, y + shift), Vector2(x + w + k + shift, y + shift),
		Vector2(x + w + shift, y + h + shift), Vector2(x + shift, y + h + shift)])


func poly(ci: CanvasItem, pts: PackedVector2Array, fill: Color, line := 2.2, line_col = null) -> void:
	var p := PackedVector2Array()
	for v in pts:
		p.append(v * s)
	if fill.a > 0.0:
		ci.draw_colored_polygon(p, fill)
	if line > 0.0:
		p.append(p[0])
		p.append(p[1])
		ci.draw_polyline(p, line_col if line_col != null else ink(fill.a if fill.a > 0.0 else 1.0), line * s, true)


## A leaning paper plate with its colour wash slipped out behind it.
func plate(ci: CanvasItem, x: float, y: float, w: float, h: float, wash: Color, fill = null, slip := 5.0) -> void:
	if wash.a > 0.0:
		poly(ci, para(x, y, w, h, slip), wash, 0.0)
	poly(ci, para(x, y, w, h), fill if fill != null else th["paper"], 2.6)


func line(ci: CanvasItem, a: Vector2, b: Vector2, c: Color, w := 2.0) -> void:
	ci.draw_line(a * s, b * s, c, w * s, true)


func tw(t: String, size: float, f: Font = null) -> float:
	return (f if f != null else font).get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs(size)).x / s


func text(ci: CanvasItem, pos: Vector2, t: String, size: float, c: Color, align := 0, outline := 0.0,
		f: Font = null, edge = null) -> void:
	var ff: Font = f if f != null else font
	var p := pos * s
	if align != 0:
		p.x -= ff.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs(size)).x * (0.5 if align == 1 else 1.0)
	if outline > 0.0:
		var e: Color = edge if edge != null else th["ink"]
		ci.draw_string_outline(ff, p, t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs(size), int(round(outline * s)),
			Color(e.r, e.g, e.b, c.a))
	ci.draw_string(ff, p, t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs(size), c)


## The element marks from the HUD badge, simplified to one ink shape each.
func glyph(ci: CanvasItem, el: String, c: Vector2, r: float, fill: Color) -> void:
	match el:
		"earth":
			for k in [[-0.62, 0.15, 0.55], [0.0, -0.3, 0.62], [0.62, 0.3, 0.5]]:
				var p := PackedVector2Array()
				for i in 6:
					var a := TAU * i / 6.0
					p.append(c + Vector2(k[0] * r, k[1] * r) + Vector2(cos(a), sin(a)) * r * k[2])
				poly(ci, p, fill, 1.8)
		"ice":
			for i in 3:
				var d := Vector2.from_angle(PI * i / 3.0 + PI / 2.0)
				line(ci, c - d * r, c + d * r, ink(), 5.6)
			for i in 3:
				var d := Vector2.from_angle(PI * i / 3.0 + PI / 2.0)
				line(ci, c - d * r, c + d * r, fill, 2.8)
		"air":
			var p := PackedVector2Array()
			for i in 34:
				var t := i / 33.0
				var a := -0.4 + t * TAU * 1.55
				p.append((c + Vector2(cos(a), sin(a)) * r * (1.0 - t * 0.82)) * s)
			ci.draw_polyline(p, ink(), 6.4 * s, true)
			ci.draw_polyline(p, fill, 3.4 * s, true)
		"fire":
			var p := PackedVector2Array()
			for q in [[0.0, -1.1], [0.42, -0.45], [0.3, -0.1], [0.72, 0.3], [0.5, 0.9], [0.0, 1.05],
					[-0.55, 0.88], [-0.74, 0.3], [-0.42, -0.2], [-0.1, 0.1], [-0.25, -0.5]]:
				p.append(c + Vector2(q[0], q[1]) * r)
			poly(ci, p, fill, 1.8)
		"water":
			var p := PackedVector2Array()
			p.append(c + Vector2(0, -1.1) * r)
			for i in 13:
				var a := -0.5 + (PI + 1.0) * i / 12.0
				p.append(c + Vector2(0, 0.28 * r) + Vector2(cos(a), sin(a)) * r * 0.74)
			poly(ci, p, fill, 1.8)

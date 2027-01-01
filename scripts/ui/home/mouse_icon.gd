extends RefCounted
## Mouse buttons are shown as small drawn mice (the button filled in), never as words.
## The rest of the game keeps passing around the names Settings gives them ("LMB",
## "Mouse right" ...); the text helpers (Kit.text / Kit.tw, hud.gd _text / _tw, the wrapped
## paragraphs, the Controls page) draw them through here, so a name becomes an icon on screen.
## Everything here works in real pixels: `pos` is the text baseline, `fs` the font size.

const NAMES := [["Mouse left", "left"], ["Mouse right", "right"], ["Mouse mid", "mid"],
	["Wheel up", "up"], ["Wheel down", "down"], ["Mouse 4", "x1"], ["Mouse 5", "x2"],
	["LMB", "left"], ["RMB", "right"], ["MMB", "mid"]]
const H := 1.16            # icon height, in font sizes
const W := 0.88            # icon width, in font sizes
const AIR := 0.10          # space each side

static var _cache := {}    # text -> [[is_icon, String], ...]


static func has(text: String) -> bool:
	if not (text.contains("MB") or text.contains("Mouse ") or text.contains("Wheel ")):
		return false
	var r := runs(text)
	return r.size() > 1 or (r.size() == 1 and r[0][0])


## The text cut into plain runs and icons.
static func runs(text: String) -> Array:
	if _cache.has(text):
		return _cache[text]
	var out := []
	var plain := ""
	var i := 0
	while i < text.length():
		var hit := []
		if i == 0 or not _letter(text.unicode_at(i - 1)):
			for n in NAMES:
				var end: int = i + n[0].length()
				if text.substr(i, n[0].length()) == n[0] and (end >= text.length() or not _letter(text.unicode_at(end))):
					hit = n
					break
		if hit.is_empty():
			plain += text[i]
			i += 1
			continue
		if plain != "":
			out.append([false, plain])
			plain = ""
		out.append([true, hit[1]])
		i += hit[0].length()
	if plain != "":
		out.append([false, plain])
	if _cache.size() > 400:
		_cache.clear()
	_cache[text] = out
	return out


static func _letter(c: int) -> bool:
	return (c >= 48 and c <= 57) or (c >= 65 and c <= 90) or (c >= 97 and c <= 122)


static func icon_width(fs: int) -> float:
	return fs * (W + AIR * 2.0)


static func width(font: Font, text: String, fs: int) -> float:
	if not has(text):
		return font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var w := 0.0
	for r in runs(text):
		w += icon_width(fs) if r[0] else font.get_string_size(r[1], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	return w


## One line, like draw_string (left aligned). outline > 0 draws an edge in `edge` first.
static func draw(ci: CanvasItem, font: Font, pos: Vector2, text: String, fs: int, col: Color, outline := 0,
		edge := Color.BLACK) -> void:
	if not has(text):
		if outline > 0:
			ci.draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, outline, edge)
		ci.draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
		return
	var x := pos.x
	for r in runs(text):
		if r[0]:
			icon(ci, Vector2(x + fs * AIR, pos.y - fs * 0.94), fs, r[1], col, outline, edge)
			x += icon_width(fs)
		else:
			if outline > 0:
				ci.draw_string_outline(font, Vector2(x, pos.y), r[1], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, outline, edge)
			ci.draw_string(font, Vector2(x, pos.y), r[1], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
			x += font.get_string_size(r[1], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x


## A mouse seen from above with its left corner at `at`, the named part filled.
static func icon(ci: CanvasItem, at: Vector2, fs: int, part: String, col: Color, outline := 0,
		edge := Color.BLACK) -> void:
	var w := fs * W
	var h := fs * H
	var line := maxf(fs * 0.09, 1.0)
	var c := at + Vector2(w * 0.5, 0.0)
	var top := h * 0.40          # height of the round nose
	var tail := h * 0.34         # height of the round back
	var body := PackedVector2Array()
	for i in 13:
		var a := PI + PI * i / 12.0
		body.append(c + Vector2(cos(a) * w * 0.5, top + sin(a) * top))
	for i in 13:
		var a := PI * i / 12.0
		body.append(c + Vector2(cos(a) * w * 0.5, h - tail + sin(a) * tail))
	body.append(body[0])
	if outline > 0:
		ci.draw_polyline(body, edge, line + outline, true)
		ci.draw_colored_polygon(body.slice(0, -1), edge)
	var split := h * 0.47        # where the buttons end
	if part in ["left", "right"]:
		var side := -1.0 if part == "left" else 1.0
		var half := PackedVector2Array()
		for i in 7:
			var a := PI * 1.5 + side * PI * 0.5 * i / 6.0
			half.append(c + Vector2(cos(a) * w * 0.5, top + sin(a) * top))
		half.append(c + Vector2(side * w * 0.5, split))
		half.append(c + Vector2(0.0, split))
		ci.draw_colored_polygon(half, col)
	ci.draw_polyline(body, col, line, true)
	ci.draw_line(c + Vector2(-w * 0.5, split), c + Vector2(w * 0.5, split), col, line, true)
	ci.draw_line(c, c + Vector2(0, split), col, line, true)
	# the wheel: a small pill on the centre line, larger and solid when it is the button meant
	var big := part in ["mid", "up", "down"]
	var ww := w * (0.30 if big else 0.14)
	var wh := h * (0.28 if big else 0.18)
	var wheel := Rect2(c + Vector2(-ww * 0.5, h * 0.11), Vector2(ww, wh))
	ci.draw_rect(wheel, col)
	if part in ["up", "down"]:
		var d := -1.0 if part == "up" else 1.0
		var tip := c + Vector2(0, h * 0.72 + d * h * 0.12)
		ci.draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(-w * 0.24, -d * h * 0.2),
			tip + Vector2(w * 0.24, -d * h * 0.2)]), col)
	elif part in ["x1", "x2"]:
		# the side buttons, on the left flank; 4 is the rear one
		var y := split + h * (0.16 if part == "x1" else 0.01)
		ci.draw_rect(Rect2(c + Vector2(-w * 0.62, y), Vector2(w * 0.3, h * 0.14)), col)


# ---------------------------------------------------------------- wrapped paragraphs

## Lines of [[x, is_icon, text, width], ...] for a paragraph holding icons.
static func _wrap(font: Font, text: String, fs: int, max_w: float) -> Array:
	var words := [[]]                        # each word: its runs, glued
	for r in runs(text):
		if r[0]:
			words[-1].append([true, r[1], icon_width(fs)])
			continue
		var bits: PackedStringArray = String(r[1]).split(" ")
		for i in bits.size():
			if i > 0:
				words.append([])
			if bits[i] != "":
				words[-1].append([false, bits[i], font.get_string_size(bits[i], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x])
	var space := font.get_string_size(" ", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var lines := [[]]
	var x := 0.0
	for word in words:
		var w := 0.0
		for run in word:
			w += run[2]
		if x > 0.0 and x + w > max_w:
			lines.append([])
			x = 0.0
		for run in word:
			lines[-1].append([x, run[0], run[1], run[2]])
			x += run[2]
		x += space
	return lines


## Height of the text wrapped at `max_w`, like get_multiline_string_size().y.
static func height(font: Font, text: String, fs: int, max_w: float) -> float:
	if not has(text):
		return font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, max_w, fs).y
	return _wrap(font, text, fs, max_w).size() * font.get_height(fs)


## Like draw_multiline_string: `pos` is the first line's baseline.
static func draw_wrapped(ci: CanvasItem, font: Font, pos: Vector2, text: String, fs: int, max_w: float, col: Color) -> void:
	if not has(text):
		ci.draw_multiline_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, max_w, fs, -1, col)
		return
	var y := pos.y
	for l in _wrap(font, text, fs, max_w):
		for run in l:
			if run[1]:
				icon(ci, Vector2(pos.x + run[0] + fs * AIR, y - fs * 0.94), fs, run[2], col)
			else:
				ci.draw_string(font, Vector2(pos.x + run[0], y), run[2], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
		y += font.get_height(fs)


## A wrapped line of text that may hold icons, used where a Label would print the words.
class Note extends Control:
	const Me = preload("res://scripts/ui/home/mouse_icon.gd")
	var font: Font
	var fs := 13
	var col := Color.BLACK
	var text := "":
		set(v):
			text = v
			queue_redraw()

	func _draw() -> void:
		Me.draw_wrapped(self, font, Vector2(0, font.get_ascent(fs)), text, fs, size.x, col)

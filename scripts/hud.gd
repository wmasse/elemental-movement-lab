extends CanvasLayer
## The game HUD, drawn by hand in the Line & Wash style: paper plates with ink outlines and
## one misregistered wash of the element's colour behind them.
##
## Rules this file keeps (so it stays one visual language):
##   - one tilt for every plate (SKEW), one ink, one paper, and the current element's two colours;
##     green / red are reserved for "ahead / behind"
##   - things that are always there live in the corners (element + energy top-left, speed
##     bottom-left, controls bottom-right, clock top-centre); things that flash for a moment
##     (splits, GO, notices, the finish card) appear near the middle where the eyes already are
##   - everything is drawn in 720p design units and scaled to the window, text included
##
## Reads from the player: el.title(), el.help(), energy, max_energy, infinite_energy, velocity,
## el_name. Reads the time trial (main.mode, scripts/modes/time_trial.gd) if there is one.
## H toggles the control list.

const Fx = preload("res://scripts/fx.gd")
const MouseIcon = preload("res://scripts/ui/home/mouse_icon.gd")

const SKEW := 0.24                         # x shift per unit of height, for every plate
const INK := Color(0.13, 0.11, 0.16)
const PAPER := Color(0.97, 0.94, 0.86)
const PAPER_DIM := Color(0.86, 0.82, 0.74)
const GOOD := Color(0.24, 0.66, 0.36)
const BAD := Color(0.86, 0.26, 0.24)
const GATE := Color(1.0, 0.84, 0.28)
const MEDAL_COL := {
	"gold": Color(0.98, 0.78, 0.22), "silver": Color(0.78, 0.82, 0.86), "bronze": Color(0.82, 0.52, 0.3),
}
# Main colour and accent per element (the brief's palettes, not the placeholder Fx colours).
const EL := {
	"earth": [Color(0.82, 0.43, 0.27), Color(0.36, 0.64, 0.57)],
	"ice": [Color(0.42, 0.8, 0.9), Color(0.62, 0.56, 0.92)],
	"air": [Color(0.7, 0.62, 0.9), Color(0.93, 0.9, 1.0)],
	"fire": [Color(1.0, 0.5, 0.14), Color(0.9, 0.2, 0.55)],
	"water": [Color(0.18, 0.4, 0.9), Color(0.45, 0.74, 1.0)],
}
const ORDER := ["earth", "ice", "air", "fire", "water"]
const KEY_WORDS := ["LMB", "RMB", "Q", "E", "/", "Shift", "Space", "Ctrl", "C", "(hold)", "(tap)"]
const GENERAL := [
	["WASD", "Move"], ["Space", "Jump"], ["Ctrl / C", "Slide"],
	["Backspace", "Restart run"],
	["T", "Clear builds"], ["F", "Infinite energy"],
	["Esc", "Menu"], ["H", "Hide this list"],   # Esc: the pause menu (scripts/ui/home/pause.gd)
	["F1", "Play together"], ["F5", "First / third person"],
]

const GUNS := [["Mouse 4 / G", "Fire"], ["R", "Reload"], ["Mouse 5 / Z", "Zoom (longshot)"]]

var general: Array = GENERAL   # the tutorial takes out what it does not have; 1v1 and 2v2 add the guns
var player
var mode
var canvas: Control
var font: Font
var font_slant: Font
var s := 1.0          # pixels per design unit
var W := 1280.0       # design width of the window (height is always 720)
var _a := 1.0         # alpha applied by every draw helper (for fading whole groups)

var shown_element := ""
var top_speed := 0.0
var help_open := false
var help_until := 0.0
var help_t := 0.0
var help_lines: Array = []
var key_label := Callable()   # front end hook (scripts/ui/home/boot.gd): default key text -> the player's binding
var sentence := Callable()    # same, for key names inside a sentence ("hold Space to rise")
var energy_shown := 1.0
var speed_shown := 0.0
var el_pop := 0.0
var clock := 0.0
var finish_t := 0.0
var _h_was_down := false
var match_mode := false       # 1v1 / 2v2: scripts/ui/match/ draws everything; here only the controls list, when asked for
var help_locked := false      # ...and with a controller not even that: its button holds the scoreboard open
var _ext                # scripts/ultimates/hud_ext.gd: ult meter (made at the first draw)


func _ready() -> void:
	if not InputMap.has_action("toggle_help"):
		InputMap.add_action("toggle_help")
		var ev := InputEventKey.new()
		ev.physical_keycode = KEY_H
		InputMap.action_add_event("toggle_help", ev)

	var sf := SystemFont.new()
	sf.font_names = PackedStringArray(["Bahnschrift", "Segoe UI Semibold", "Segoe UI", "Arial"])
	sf.font_weight = 700
	sf.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	sf.multichannel_signed_distance_field = false
	font = sf
	var fv := FontVariation.new()
	fv.base_font = sf
	fv.variation_transform = Transform2D(Vector2(1, 0), Vector2(SKEW, 1), Vector2.ZERO)
	font_slant = fv

	canvas = Control.new()
	canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.draw.connect(_draw_hud)
	add_child(canvas)
	help_until = 9.0


func _process(delta: float) -> void:
	if player == null or player.el == null:
		return
	if mode == null and get_parent() != null:
		mode = get_parent().get("mode")
		if mode != null and mode.get("mode_id") == "inkshot":
			general = GUNS + GENERAL
	clock += delta

	if shown_element != player.el_name:
		if shown_element != "":
			help_until = clock + 6.0
		shown_element = player.el_name
		help_lines = _parse_help(player.el.help())
		top_speed = 0.0
		el_pop = 1.0
	# Edge-detected by hand so it also works for presses injected by dev scripts.
	var h_down := Input.is_action_pressed("toggle_help")
	var h_hit := h_down and not _h_was_down
	_h_was_down = h_down
	if match_mode:
		help_until = 0.0
		help_open = help_open and not help_locked
	if h_hit and not help_locked:
		if help_open or clock < help_until:
			help_open = false
			help_until = 0.0
		else:
			help_open = true

	var sp: float = player.velocity.length()
	top_speed = maxf(top_speed, sp)
	speed_shown = _lazy(speed_shown, sp, delta, 0.3)
	energy_shown = _lazy(energy_shown, clampf(player.energy / maxf(player.max_energy, 0.001), 0.0, 1.0), delta, 0.35)
	el_pop = _lazy(el_pop, 0.0, delta, 0.14)
	help_t = _lazy(help_t, 1.0 if (help_open or clock < help_until) else 0.0, delta, 0.25)
	var fin: bool = mode != null and mode.state == mode.FINISHED
	finish_t = _lazy(finish_t, 1.0 if fin else 0.0, delta, 0.3 if fin else 0.5)
	canvas.queue_redraw()


## Move a fraction of the way to the target each frame (frame-rate independent).
func _lazy(cur: float, target: float, delta: float, rate: float) -> float:
	return cur + (target - cur) * (1.0 - pow(1.0 - rate, delta * 60.0))


# ---------------------------------------------------------------- drawing helpers (design units)

func _col(c: Color) -> Color:
	return Color(c.r, c.g, c.b, c.a * _a)


func _px(pts: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(pts.size())
	for i in pts.size():
		out[i] = pts[i] * s
	return out


## Filled shape with an ink line round it.
func _shape(pts: PackedVector2Array, fill: Color, line := 2.2, ink := INK) -> void:
	var p := _px(pts)
	if fill.a > 0.0:
		canvas.draw_colored_polygon(p, _col(fill))
	if line > 0.0:
		p.append(p[0])
		p.append(p[1])
		canvas.draw_polyline(p, _col(ink), line * s, true)


## Tilted plate: the top edge leans right by SKEW.
func _para(x: float, y: float, w: float, h: float) -> PackedVector2Array:
	var k := SKEW * h
	return PackedVector2Array([Vector2(x + k, y), Vector2(x + w + k, y), Vector2(x + w, y + h), Vector2(x, y + h)])


func _shift(pts: PackedVector2Array, d: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in pts:
		out.append(p + d)
	return out


## The standard plate: wash slipped a little off its outline, paper, ink.
func _plate(x: float, y: float, w: float, h: float, wash: Color, fill := PAPER, slip := 4.0) -> void:
	var p := _para(x, y, w, h)
	if wash.a > 0.0:
		_shape(_shift(p, Vector2(slip, slip)), wash, 0.0)
	_shape(p, fill)


func _line(a: Vector2, b: Vector2, c: Color, w := 2.0) -> void:
	canvas.draw_line(a * s, b * s, _col(c), w * s, true)


func _circle(c: Vector2, r: float, fill: Color, line := 2.0, ink := INK) -> void:
	if line > 0.0:
		canvas.draw_circle(c * s, (r + line * 0.5) * s, _col(ink), true, -1.0, true)
	canvas.draw_circle(c * s, (r - line * 0.5 if line > 0.0 else r) * s, _col(fill), true, -1.0, true)


func _fs(size: float) -> int:
	return maxi(6, int(round(size * s)))


func _tw(t: String, size: float, f: Font = null) -> float:
	if f == null:
		f = font
	return MouseIcon.width(f, t, _fs(size)) / s


## Text with its baseline at pos. align: 0 left, 1 centre, 2 right. outline > 0 draws an ink edge.
func _text(pos: Vector2, t: String, size: float, c: Color, align := 0, outline := 0.0, f: Font = null, edge := INK) -> void:
	if f == null:
		f = font
	var fs := _fs(size)
	var p := pos * s
	if align != 0:
		var w := MouseIcon.width(f, t, fs)
		p.x -= w * (0.5 if align == 1 else 1.0)
	MouseIcon.draw(canvas, f, p, t, fs, _col(c), int(round(outline * s)), _col(edge))


## Clock digits in fixed cells so the time does not jitter as the numbers change.
func _mono(pos: Vector2, t: String, size: float, c: Color, align := 1, outline := 0.0, f: Font = null) -> void:
	if f == null:
		f = font
	var cell := _tw("0", size, f)
	var thin := cell * 0.5
	var total := 0.0
	for ch in t:
		total += cell if ch.is_valid_int() or ch == "-" or ch == "+" else thin
	var x := pos.x - total * (0.5 if align == 1 else (1.0 if align == 2 else 0.0))
	for ch in t:
		var w := cell if ch.is_valid_int() or ch == "-" or ch == "+" else thin
		_text(Vector2(x + w * 0.5, pos.y), ch, size, c, 1, outline, f)
		x += w


func _fmt(t: float) -> String:
	if t < 0.0:
		return "-:--.--"
	var cs := int(floor(t * 100.0 + 0.0001))
	return "%d:%02d.%02d" % [cs / 6000, (cs / 100) % 60, cs % 100]


func _fmt_delta(d: float) -> String:
	return ("+" if d >= 0.0 else "-") + "%.2f" % absf(d)


func _el_main(n: String) -> Color:
	if EL.has(n):
		return EL[n][0]
	return Fx.COLORS.get(n, Color.WHITE)


func _el_accent(n: String) -> Color:
	if EL.has(n):
		return EL[n][1]
	return _el_main(n).lightened(0.3)


# ---------------------------------------------------------------- frame

func _draw_hud() -> void:
	if player == null or player.el == null:
		return
	var vs := canvas.size
	s = clampf(vs.y / 720.0, 0.6, 3.0)
	W = vs.x / s
	_a = 1.0
	var main_c := _el_main(player.el_name)
	var acc_c := _el_accent(player.el_name)

	if match_mode:
		_match_help(main_c)
		return
	_draw_marker()
	_draw_crosshair()
	_draw_badge(main_c, acc_c)
	# Ult meter, under the energy cells.
	if _ext == null:
		_ext = load("res://scripts/ultimates/hud_ext.gd").new()
	_ext.draw(self, main_c, acc_c)
	_draw_speed(main_c, acc_c)
	if mode != null and not mode.points.is_empty():
		_draw_clock(main_c)
		_draw_flash()
		_draw_finish()
	_draw_help(main_c)
	_a = 1.0


func _match_help(main_c: Color) -> void:
	if help_t < 0.02:
		return
	if _ext == null:
		_ext = load("res://scripts/ultimates/hud_ext.gd").new()
	_ext._help(self, player.ult, player)
	_draw_help(main_c)
	_a = 1.0


func _draw_crosshair() -> void:
	var c := Vector2(W * 0.5, 360.0)
	canvas.draw_circle(c * s, 4.6 * s, _col(INK), true, -1.0, true)
	canvas.draw_circle(c * s, 2.8 * s, _col(PAPER), true, -1.0, true)


# ---------------------------------------------------------------- element badge + energy

func _draw_badge(main_c: Color, acc_c: Color) -> void:
	var c := Vector2(66, 66)
	var r := 38.0 * (1.0 + 0.22 * el_pop)
	# Emblem: a hexagon standing on its point.
	var hexp := PackedVector2Array()
	for i in 6:
		var a := TAU * i / 6.0 + PI / 6.0
		hexp.append(c + Vector2(cos(a), sin(a)) * r)
	_shape(_shift(hexp, Vector2(5, 5)), Color(acc_c.r, acc_c.g, acc_c.b, 0.9), 0.0)
	_shape(hexp, main_c, 2.6)
	_glyph(player.el_name, c, r * 0.56)

	# Name plate.
	var title: String = player.el.title().to_upper()
	var tw := _tw(title, 30)
	var x := 112.0
	_plate(x, 30, tw + 40, 40, Color(main_c.r, main_c.g, main_c.b, 0.85))
	_text(Vector2(x + 26, 61), title, 30, INK)

	# Energy: ten tilted cells.
	var ex := 108.0
	var ey := 82.0
	var cw := 21.0
	var ch := 13.0
	var inf: bool = player.infinite_energy
	var low: bool = not inf and energy_shown < 0.2
	var fillc := main_c
	if inf:
		fillc = acc_c
	elif low:
		fillc = BAD.lerp(PAPER, 0.5 + 0.5 * sin(clock * 12.0))
	for i in 10:
		var f := 1.0 if inf else clampf(energy_shown * 10.0 - i, 0.0, 1.0)
		var cx := ex + i * (cw + 3.0)
		_shape(_para(cx, ey, cw, ch), Color(INK.r, INK.g, INK.b, 0.45), 0.0)
		if f > 0.04:
			_shape(_para(cx, ey, cw * f, ch), fillc, 0.0)
		_shape(_para(cx, ey, cw, ch), Color(0, 0, 0, 0), 1.8)
	var lx := ex + 10 * (cw + 3.0) + 8.0
	if inf:
		_text(Vector2(lx, ey + 12), "INFINITE · " + _key("F"), 13, PAPER, 0, 5.0)
	elif low:
		_text(Vector2(lx, ey + 12), "LOW", 13, PAPER, 0, 5.0, null, BAD.darkened(0.3))


## Small drawn emblem per element, centred on c, about `r` in radius.
func _glyph(n: String, c: Vector2, r: float) -> void:
	match n:
		"earth":
			# three hex columns of different heights
			for k in [[-0.62, 0.15, 0.55], [0.0, -0.3, 0.62], [0.62, 0.3, 0.5]]:
				var p := PackedVector2Array()
				for i in 6:
					var a := TAU * i / 6.0
					p.append(c + Vector2(k[0] * r, k[1] * r) + Vector2(cos(a), sin(a)) * r * k[2])
				_shape(p, PAPER, 1.8)
		"ice":
			for i in 3:
				var d := Vector2.from_angle(PI * i / 3.0 + PI / 2.0)
				_line(c - d * r, c + d * r, INK, 5.6)
			for i in 3:
				var d := Vector2.from_angle(PI * i / 3.0 + PI / 2.0)
				_line(c - d * r, c + d * r, PAPER, 2.8)
				for sgn in [-1.0, 1.0]:
					var tip: Vector2 = c + d * r * 0.62 * sgn
					_line(tip, tip + d.rotated(0.9) * r * 0.32 * sgn, PAPER, 2.2)
					_line(tip, tip + d.rotated(-0.9) * r * 0.32 * sgn, PAPER, 2.2)
		"air":
			var p := PackedVector2Array()
			for i in 34:
				var t := i / 33.0
				var a := -0.4 + t * TAU * 1.55
				p.append((c + Vector2(cos(a), sin(a)) * r * (1.0 - t * 0.82)) * s)
			canvas.draw_polyline(p, _col(INK), 6.4 * s, true)
			canvas.draw_polyline(p, _col(PAPER), 3.4 * s, true)
		"fire":
			var pts := [[0.0, -1.1], [0.42, -0.45], [0.3, -0.1], [0.72, 0.3], [0.5, 0.9], [0.0, 1.05],
				[-0.55, 0.88], [-0.74, 0.3], [-0.42, -0.2], [-0.1, 0.1], [-0.25, -0.5]]
			var p := PackedVector2Array()
			for q in pts:
				p.append(c + Vector2(q[0], q[1]) * r)
			_shape(p, PAPER, 1.8)
			var inner := PackedVector2Array()
			for q in [[0.0, 0.1], [0.3, 0.55], [0.0, 0.85], [-0.3, 0.55]]:
				inner.append(c + Vector2(q[0], q[1]) * r)
			_shape(inner, _el_accent("fire"), 0.0)
		"water":
			var p := PackedVector2Array()
			p.append(c + Vector2(0, -1.1) * r)
			for i in 13:
				var a := -0.5 + (PI + 1.0) * i / 12.0
				p.append(c + Vector2(0, 0.28 * r) + Vector2(cos(a), sin(a)) * r * 0.74)
			_shape(p, PAPER, 1.8)
			_line(c + Vector2(-0.3, 0.3) * r, c + Vector2(-0.1, 0.62) * r, _el_main("water"), 2.4)
		_:
			_circle(c, r * 0.6, PAPER, 1.8)


# ---------------------------------------------------------------- speed

func _draw_speed(main_c: Color, acc_c: Color) -> void:
	var base := Vector2(34, 666)
	var num := "%.1f" % speed_shown
	_mono(base, num, 58, PAPER, 0, 9.0, font_slant)
	var nw := _tw("0", 58, font_slant) * (num.length() - 0.5)
	_text(base + Vector2(nw + 12, 0), "m/s", 20, PAPER, 0, 6.0, font_slant)
	_text(base + Vector2(nw + 14, -26), "TOP %.1f" % top_speed, 13, PAPER, 0, 5.0)
	# Speed ticks: fill up to 36 m/s, then burn in the accent colour.
	var n := 14
	var frac := clampf(speed_shown / 36.0, 0.0, 1.0)
	var over := speed_shown > 36.0
	for i in n:
		var x := base.x + 4.0 + i * 11.0
		var h := 9.0 + i * 0.9
		var lit := (i + 0.5) / n <= frac
		var col := Color(INK.r, INK.g, INK.b, 0.4)
		if lit:
			col = acc_c if over else main_c
		_shape(_para(x, base.y + 12, 6.5, h), col, 1.5 if lit else 0.0)


# ---------------------------------------------------------------- clock, gates, best

func _draw_clock(main_c: Color) -> void:
	var cx := W * 0.5
	var running: bool = mode.state == mode.RUNNING
	var finished: bool = mode.state == mode.FINISHED
	var w := 216.0
	var x := cx - w * 0.5 - SKEW * 23.0
	_plate(x, 18, w, 46, Color(main_c.r, main_c.g, main_c.b, 0.85))
	var tcol := INK if (running or finished) else Color(INK.r, INK.g, INK.b, 0.4)
	_mono(Vector2(cx, 54), _fmt(mode.time), 36, tcol, 1, 0.0, font_slant)

	# Under the clock: where you are in the course, and the time to beat.
	var left := ""
	if running:
		left = "GATE %d/%d" % [mini(mode.passes, mode.total_passes - 1), mode.total_passes - 1]
		if mode.practice:
			left = "PRACTICE"
	elif finished:
		left = "FINISHED"
	else:
		left = "%d GATES" % (mode.total_passes - 1)
	var best_t: float = mode.best_time(player.el_name)
	var right := "BEST " + _fmt(best_t)
	var lw := _tw(left, 14) + 22.0
	var rw := _tw(right, 14) + 22.0 + (16.0 if best_t >= 0.0 else 0.0)
	var y := 70.0
	var lfill := PAPER
	if running and mode.practice:
		lfill = GATE
	_shape(_para(cx - 6.0 - lw, y, lw, 21), lfill, 1.8)
	_text(Vector2(cx - 6.0 - lw + 13, y + 15.5), left, 14, INK)
	_shape(_para(cx + 2.0, y, rw, 21), PAPER, 1.8)
	_text(Vector2(cx + 2.0 + 13, y + 15.5), right, 14, INK)
	var medal: String = mode.medal_for(best_t, player.el_name)
	if best_t >= 0.0:
		var mc: Color = MEDAL_COL.get(medal, Color(0, 0, 0, 0))
		_circle(Vector2(cx + 2.0 + rw - 12, y + 10.5), 5.2, mc if medal != "" else PAPER_DIM, 1.6)

	if not running and not finished:
		var hint := "GO THROUGH THE START GATE TO START THE CLOCK"
		if player.infinite_energy:
			hint = "INFINITE ENERGY IS ON · RUNS ARE PRACTICE AND WILL NOT BE SAVED"
		_text(Vector2(cx, y + 42), hint, 13, GATE if player.infinite_energy else PAPER, 1, 5.0)


## Momentary messages near the eye line: split deltas, GO, notices.
func _draw_flash() -> void:
	var now := Time.get_ticks_msec()
	var cx := W * 0.5
	var y := 164.0
	var age: float = (now - mode.split_stamp) / 1000.0
	if mode.state == mode.RUNNING and age >= 0.0 and age < 2.6:
		_a = clampf((2.6 - age) / 0.4, 0.0, 1.0)
		var pop := 1.0 + 0.35 * exp(-age * 9.0)
		var label := _fmt(mode.split_time)
		var fill := PAPER
		var tc := INK
		if mode.split_has_delta:
			label = _fmt_delta(mode.split_delta)
			fill = GOOD if mode.split_delta <= 0.0 else BAD
			tc = PAPER
		var size := 28.0 * pop
		var w := _tw("0", size, font_slant) * (label.length() + 0.6) + 26.0 * pop
		var h := 38.0 * pop
		_shape(_shift(_para(cx - w * 0.5 - SKEW * h * 0.5, y - h * 0.5, w, h), Vector2(4, 4)), Color(INK.r, INK.g, INK.b, 0.5), 0.0)
		_shape(_para(cx - w * 0.5 - SKEW * h * 0.5, y - h * 0.5, w, h), fill, 2.4)
		_mono(Vector2(cx, y + size * 0.36), label, size, tc, 1, 0.0, font_slant)
		if mode.split_has_delta:
			_text(Vector2(cx, y + h * 0.5 + 17), _fmt(mode.split_time), 14, PAPER, 1, 5.0)
		_a = 1.0
		return
	var nage: float = (now - mode.notice_stamp) / 1000.0
	if mode.notice != "" and nage >= 0.0 and nage < 2.2:
		var is_go: bool = mode.notice == "GO"
		var life := 0.9 if is_go else 2.2
		if nage < life:
			_a = clampf((life - nage) / 0.3, 0.0, 1.0)
			var pop := 1.0 + 0.5 * exp(-nage * 10.0)
			if is_go:
				_text(Vector2(cx, y + 20), "GO", 60 * pop, GATE, 1, 12.0, font_slant)
			else:
				_text(Vector2(cx, y + 8), mode.notice, 20 * pop, PAPER, 1, 7.0)
			_a = 1.0


func _draw_finish() -> void:
	if finish_t < 0.02 or mode.result.is_empty():
		return
	var r: Dictionary = mode.result
	_a = clampf(finish_t * 1.4, 0.0, 1.0)
	var cx := W * 0.5
	var w := 470.0
	var h := 222.0
	var top := 110.0 - (1.0 - finish_t) * 24.0
	var x := cx - w * 0.5 - SKEW * h * 0.5
	var el: String = r["element"]
	var ec := _el_main(el)

	_shape(_shift(_para(x, top, w, h), Vector2(7, 7)), Color(ec.r, ec.g, ec.b, 0.85), 0.0)
	_shape(_para(x, top, w, h), PAPER, 2.8)
	# Header tab hanging off the top-left corner.
	var head := "FINISH · " + el.to_upper()
	var hw := _tw(head, 17) + 34.0
	_shape(_para(x + SKEW * h + 14.0, top - 15, hw, 28), ec, 2.4)
	_text(Vector2(x + SKEW * h + 14.0 + 20, top + 5), head, 17, PAPER, 0, 4.0)

	_mono(Vector2(cx + SKEW * 40.0, top + 76), _fmt(r["time"]), 60, INK, 1, 0.0, font_slant)

	# Verdict line.
	var verdict := ""
	var vfill := PAPER_DIM
	var vtext := INK
	if r["practice"]:
		verdict = "PRACTICE RUN · INFINITE ENERGY · NOT SAVED"
		vfill = GATE
	elif r["new_best"]:
		verdict = "NEW BEST"
		if r["prev_best"] >= 0.0:
			verdict += "   " + _fmt_delta(r["time"] - r["prev_best"])
		vfill = GOOD
		vtext = PAPER
	else:
		verdict = _fmt_delta(r["time"] - r["prev_best"]) + "  OFF YOUR BEST  " + _fmt(r["prev_best"])
		vfill = BAD
		vtext = PAPER
	var vw := _tw(verdict, 16) + 34.0
	var vy := top + 90.0
	var vx := cx + SKEW * 12.0
	_shape(_para(vx - vw * 0.5 - SKEW * 13.0, vy, vw, 26), vfill, 2.0)
	_text(Vector2(vx, vy + 19), verdict, 16, vtext, 1)

	# Medals: the three targets, the earned ones inked in.
	var my := top + 143.0
	var names := ["gold", "silver", "bronze"]
	var targets: Array = mode.medals_for(r["element"])      # each hero has their own
	for i in 3:
		var mx := cx - 140.0 + i * 146.0 - SKEW * 30.0
		var earned: bool = r["time"] <= targets[i]
		var mc: Color = MEDAL_COL[names[i]]
		_circle(Vector2(mx - 34, my), 12.0, mc if earned else Color(mc.r, mc.g, mc.b, 0.22), 2.2,
			INK if earned else Color(INK.r, INK.g, INK.b, 0.35))
		if earned and r["medal"] == names[i]:
			_circle(Vector2(mx - 34, my), 5.0, PAPER, 0.0)
		var lc := INK if earned else Color(INK.r, INK.g, INK.b, 0.5)
		_text(Vector2(mx - 16, my - 2), names[i].to_upper(), 12, lc)
		_mono(Vector2(mx - 16, my + 13), _fmt(targets[i]), 15, lc, 0, 0.0, font_slant)

	# Every element's best on this course.
	var by := top + 186.0
	var lx := x + SKEW * (top + h - by)
	_line(Vector2(lx + 18, by - 17), Vector2(lx + w - 18, by - 17), Color(INK.r, INK.g, INK.b, 0.3), 1.4)
	for i in ORDER.size():
		var n: String = ORDER[i]
		var px := lx + 30.0 + i * 86.0
		var bt: float = mode.best_time(n)
		_circle(Vector2(px, by - 5), 6.0, _el_main(n), 1.8)
		if bt >= 0.0:
			_mono(Vector2(px + 11, by), _fmt(bt), 14, INK, 0, 0.0, font_slant)
		else:
			_text(Vector2(px + 13, by), "no time", 11.5, Color(INK.r, INK.g, INK.b, 0.45))

	# What to chase next, and how to go again.
	var nxt: Dictionary = mode.next_medal(r["time"], r["element"])
	var again := _key("Backspace").to_upper()
	var foot := again + "  ·  GO AGAIN"
	if not nxt.is_empty():
		foot = "%s IS %.2f AWAY   ·   %s TO GO AGAIN" % [String(nxt["name"]).to_upper(), r["time"] - nxt["time"], again]
	_text(Vector2(cx - SKEW * h * 0.5 + 6, top + h - 11), foot, 12.5, Color(INK.r, INK.g, INK.b, 0.75), 1)
	_a = 1.0


# ---------------------------------------------------------------- next-gate marker

func _draw_marker() -> void:
	if mode == null or mode.points.is_empty():
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var target: Vector3 = mode.target_position()
	var dist: float = player.global_position.distance_to(target)
	var local: Vector3 = cam.global_transform.affine_inverse() * target
	var centre := Vector2(W * 0.5, 360.0)
	var margin := 64.0
	var on_screen := false
	var sp := Vector2.ZERO
	if local.z < -0.1:
		sp = cam.unproject_position(target) / s
		on_screen = sp.x > margin and sp.x < W - margin and sp.y > margin and sp.y < 720.0 - margin
	var label := "%d m" % int(round(dist))
	var beat := 0.5 + 0.5 * sin(clock * 5.0)
	if on_screen:
		if dist < 16.0:
			return
		# A small chevron sitting above the gate, with the distance.
		var lift := clampf(3.6 / maxf(-local.z, 1.0) * 620.0, 14.0, 150.0)   # roughly the ring's top edge
		var p := sp + Vector2(0, -lift - 12.0 - beat * 4.0)
		p.y = maxf(p.y, 40.0)
		_shape(PackedVector2Array([p + Vector2(-9, -12), p + Vector2(9, -12), p + Vector2(0, 0)]), GATE, 2.0)
		_text(p + Vector2(0, -19), label, 14, PAPER, 1, 5.0)
		return
	# Off screen: an arrow on the edge of the screen pointing the way.
	var dir := Vector2(local.x, -local.y)
	if local.z < -0.1:
		dir = sp - centre
	if dir.length() < 0.001:
		dir = Vector2.DOWN
	dir = dir.normalized()
	var half := Vector2(W * 0.5 - margin, 360.0 - margin)
	var k := minf(half.x / maxf(absf(dir.x), 0.0001), half.y / maxf(absf(dir.y), 0.0001))
	var p := centre + dir * k
	# Keep the arrow off the corner read-outs: hero plate and bars (top left),
	# the clock and its hint (top middle), the speed read-out (bottom left).
	if p.y < 168.0 and p.x < 430.0:
		p.y = 168.0
	elif p.y < 146.0 and absf(p.x - W * 0.5) < 180.0:
		p.y = 146.0
	elif p.y > 590.0 and p.x < 225.0:
		p.y = 590.0
	var side := dir.orthogonal()
	var sz := 17.0 + beat * 3.0
	var tri := PackedVector2Array([p + dir * sz, p - dir * sz * 0.7 + side * sz * 0.85, p - dir * sz * 0.25, p - dir * sz * 0.7 - side * sz * 0.85])
	_shape(_shift(tri, Vector2(3, 3)), Color(INK.r, INK.g, INK.b, 0.45), 0.0)
	_shape(tri, GATE, 2.4)
	var tp := p - dir * 44.0
	_text(tp + Vector2(0, 5), label, 15, PAPER, 1, 5.0)


# ---------------------------------------------------------------- control list

## "LMB (hold) Jet: thrust in the direction you look" -> ["LMB (hold)", "Jet", "thrust in ..."]
func _parse_help(lines: Array) -> Array:
	var out := []
	for raw in lines:
		var line := String(raw).strip_edges()
		var head := line
		var desc := ""
		var ci := line.find(":")
		if ci >= 0:
			head = line.substr(0, ci).strip_edges()
			desc = line.substr(ci + 1).strip_edges()
		var keys := []
		var name_words := []
		for wd in head.split(" ", false):
			if name_words.is_empty() and wd in KEY_WORDS:
				keys.append(wd)
			else:
				name_words.append(wd)
		if keys.is_empty():
			out.append(["", head, desc])
		else:
			out.append([" ".join(keys), " ".join(name_words), desc])
	return out


func _key(text: String) -> String:
	return key_label.call(text) if key_label.is_valid() else text


func _words(text: String) -> String:
	return sentence.call(text) if sentence.is_valid() else text


func _draw_help(main_c: Color) -> void:
	var right := W - 26.0
	var bottom := 696.0
	# Collapsed: one small tab.
	var tab_a := 1.0 - help_t
	if tab_a > 0.02:
		_a = tab_a
		var label := "CONTROLS"
		var tw := _tw(label, 13)
		var hk := _key("H").get_slice(" / ", 0)
		var kw := maxf(17.0, _tw(hk, 12) + 8.0)
		var w := tw + 35.0 + kw
		var x := right - w
		_shape(_para(x, bottom - 22, w, 22), PAPER, 1.8)
		_shape(_para(x + 5, bottom - 18.5, kw, 15), INK, 0.0)
		_text(Vector2(x + 7.0 + kw * 0.5, bottom - 6.5), hk, 12, PAPER, 1)
		_text(Vector2(x + 15 + kw, bottom - 6), label, 13, INK)
		_a = 1.0
	if help_t < 0.02:
		return

	# Expanded: the element's abilities, then the general keys.
	_a = help_t
	var w := 372.0
	var pad := 16.0
	var text_w := w - pad * 2.0 - 8.0
	var desc_fs := _fs(12.5)
	var heights := []
	var total := 40.0
	for l in help_lines:
		var hh := 20.0
		if l[2] != "":
			hh += MouseIcon.height(font, _words(l[2]), desc_fs, text_w * s) / s + 2.0
		hh += 7.0
		heights.append(hh)
		total += hh
	var gen_rows := int(ceil(general.size() / 2.0))
	total += 10.0 + gen_rows * 18.0 + 10.0
	var top := bottom - total + (1.0 - help_t) * 18.0
	var x := right - w - SKEW * total
	_shape(_shift(_para(x, top, w, total), Vector2(6, 6)), Color(main_c.r, main_c.g, main_c.b, 0.85), 0.0)
	_shape(_para(x, top, w, total), Color(PAPER.r, PAPER.g, PAPER.b, 0.95), 2.4)

	# Rows follow the plate's tilt: each row starts a little further left as it goes down.
	var y := top + 26.0
	var title: String = player.el.title().to_upper() + " · CONTROLS"
	_text(Vector2(_row_x(x, top, total, y) + pad, y), title, 15, main_c.darkened(0.25))
	y += 14.0
	for i in help_lines.size():
		var l: Array = help_lines[i]
		var rx := _row_x(x, top, total, y + 14.0) + pad
		var kx := rx
		if l[0] != "":
			var cap := _key(l[0])
			var kw := _tw(cap, 12) + 14.0
			_shape(_para(kx, y + 1, kw, 17), INK, 0.0)
			_text(Vector2(kx + 9, y + 14), cap, 12, PAPER)
			kx += kw + 12.0
		_text(Vector2(kx, y + 14.5), l[1], 14, INK)
		if l[2] != "":
			var dx := _row_x(x, top, total, y + 34.0) + pad
			MouseIcon.draw_wrapped(canvas, font, Vector2(dx, y + 32.0) * s, _words(l[2]), desc_fs, text_w * s,
				_col(Color(INK.r, INK.g, INK.b, 0.72)))
		y += heights[i]
	y += 4.0
	_line(Vector2(_row_x(x, top, total, y) + pad, y), Vector2(_row_x(x, top, total, y) + w - pad, y), Color(INK.r, INK.g, INK.b, 0.35), 1.4)
	y += 6.0
	for i in general.size():
		var row := i / 2
		var ry := y + row * 18.0
		var gx := _row_x(x, top, total, ry + 12.0) + pad + (i % 2) * (text_w * 0.5 + 6.0)
		var g: Array = general[i]
		var gk := _key(g[0])
		_text(Vector2(gx, ry + 13), gk, 12, INK)
		_text(Vector2(gx + _tw(gk, 12) + 7, ry + 13), g[1], 11.5, Color(INK.r, INK.g, INK.b, 0.68))
	_a = 1.0


## Left edge of a tilted plate at height y.
func _row_x(x: float, top: float, h: float, y: float) -> float:
	return x + SKEW * (top + h - y)

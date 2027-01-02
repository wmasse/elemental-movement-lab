extends RefCounted
## The match HUD's rulebook: type, colour, grid, motion, and the few drawing helpers the look uses.
##
##   TYPE    one family (the game's: Bahnschrift, with fallbacks), in two cuts: NUM / HEAD are condensed and
##           heavy, for numbers and short words; BODY is normal width for names and sentences. Sizes only
##           from the scale below. Words in capitals are tracked out a little, numbers sit in equal cells.
##   GRID    everything is a multiple of 4 units; the screen is always 720 units high.
##   COLOUR  ink and paper do the work. Ink, paper, the accent and the two sides come from the player's scheme
##           (schemes.gd, the same as the ink in the guns and the tracers), red is for harm to you, gold for something won or to be had.
##           Nothing else gets a colour, except a hero's own.
##   MOTION  in: fast, and settling (out_cubic, 0.18 s); a hit or a point: one overshoot (pop); out: a
##           plain fade, 0.25 s. Nothing loops except what needs an answer now (last health, no shots).
##
## Draw calls take design units; `use()` says on which canvas, how many pixels a unit is, and where 0,0 is.

const DISC := preload("res://assets/ui/match/disc.png")      # a dot is a picture: a smooth circle costs ten times as much
const MouseIcon = preload("res://scripts/ui/home/mouse_icon.gd")
const Hud = preload("res://scripts/hud.gd")
const Schemes = preload("res://scripts/ui/match/schemes.gd")

static var INK: Color = Schemes.ink        # these three follow the scheme, see sync()
static var PAPER: Color = Schemes.paper
static var GOLD: Color = Schemes.accent
const BAD := Color(0.960, 0.300, 0.220)
const NEUTRAL := Color(0.62, 0.60, 0.64)

const XS := 11.0
const S := 13.0
const M := 16.0
const L := 20.0
const XL := 28.0
const X2 := 40.0
const X3 := 64.0
const X4 := 96.0

static var num: Font
static var head: Font
static var body: Font

var ci: CanvasItem
var s := 1.0
var at := Vector2.ZERO        # pixels
var alpha := 1.0


## The colours of the scheme in use now.
static func sync() -> void:
	INK = Schemes.ink
	PAPER = Schemes.paper
	GOLD = Schemes.accent


static func fonts() -> void:
	if num != null:
		return
	var base := SystemFont.new()
	base.font_names = PackedStringArray(["Bahnschrift", "Segoe UI Semibold", "Segoe UI", "Arial"])
	base.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	base.multichannel_signed_distance_field = false
	base.generate_mipmaps = false
	num = _cut(base, 700, 80.0)
	head = _cut(base, 700, 84.0)
	body = _cut(base, 600, 92.0)


static func _cut(base: Font, weight: int, width: float) -> Font:
	var f := FontVariation.new()
	f.base_font = base
	var ts := TextServerManager.get_primary_interface()
	f.variation_opentype = {ts.name_to_tag("wght"): weight, ts.name_to_tag("wdth"): width}
	return f


func use(canvas: CanvasItem, scale: float, origin := Vector2.ZERO) -> void:
	ci = canvas
	s = scale
	at = origin
	alpha = 1.0


# ---------------------------------------------------------------- motion

static func out_cubic(t: float) -> float:
	return 1.0 - pow(1.0 - clampf(t, 0.0, 1.0), 3.0)


## 0 -> 1 with one overshoot.
static func pop(t: float) -> float:
	var x := clampf(t, 0.0, 1.0) - 1.0
	return 1.0 + 2.4 * x * x * x + 1.4 * x * x


## In over `a` s, out over `b` s before the end of `life` s.
static func hold(t: float, life: float, a := 0.18, b := 0.25) -> float:
	if t < 0.0 or t >= life:
		return 0.0
	return minf(out_cubic(t / a), clampf((life - t) / b, 0.0, 1.0))


static func fade(c: Color, a: float) -> Color:
	return Color(c.r, c.g, c.b, c.a * a)


# ---------------------------------------------------------------- shapes

func p(v: Vector2) -> Vector2:
	return at + v * s


func c(col: Color) -> Color:
	return Color(col.r, col.g, col.b, col.a * alpha)


func poly(pts: PackedVector2Array, col: Color, smooth := true) -> void:
	if col.a * alpha <= 0.003 or pts.size() < 3:
		return
	var out := PackedVector2Array()
	out.resize(pts.size())
	for i in pts.size():
		out[i] = at + pts[i] * s
	ci.draw_colored_polygon(out, c(col))
	if smooth:          # a hairline of the same colour: filled polygons are not antialiased
		out.append(out[0])
		ci.draw_polyline(out, c(Color(col.r, col.g, col.b, col.a * 0.6)), 1.0, true)


func edge(pts: PackedVector2Array, col: Color, w := 1.5, closed := true) -> void:
	var out := PackedVector2Array()
	for v in pts:
		out.append(at + v * s)
	if closed:
		out.append(out[0])
		out.append(out[1])
	ci.draw_polyline(out, c(col), w * s, true)


func line(a: Vector2, b: Vector2, col: Color, w := 1.5) -> void:
	ci.draw_line(p(a), p(b), c(col), w * s, true)


func disc(m: Vector2, r: float, col: Color) -> void:
	if col.a * alpha <= 0.003:
		return
	var q := r * s * 128.0 / 126.0
	ci.draw_texture_rect(DISC, Rect2(p(m) - Vector2(q, q), Vector2(q, q) * 2.0), false, c(col))


func ring(m: Vector2, r: float, col: Color, w := 2.0, from := 0.0, to := TAU) -> void:
	if to - from < 0.01:
		return
	ci.draw_arc(p(m), r * s, from, to, maxi(6, int(clampf(20.0 + r * s * 0.35, 24.0, 160.0) * (to - from) / TAU)), c(col), w * s, true)


## A picture, or a part of it (`part` in 0..1), tinted. Turned over with `flip`.
func pic(t: Texture2D, r: Rect2, col := Color.WHITE, flip := false, part := Rect2(0, 0, 1, 1)) -> void:
	if t == null or col.a * alpha <= 0.003:
		return
	var sz := t.get_size()
	var src := Rect2(part.position * sz, part.size * sz)
	var dst := Rect2(p(r.position), r.size * s)
	if flip:
		dst.size.x = -dst.size.x          # (the engine keeps the corner and turns the picture over)
	ci.draw_texture_rect_region(t, dst, src, c(col))


## A picture cut to a shape. `r` is where the whole picture would lie.
func cut(t: Texture2D, pts: PackedVector2Array, r: Rect2, col := Color.WHITE, flip := false) -> void:
	if t == null:
		return
	var out := PackedVector2Array()
	var uv := PackedVector2Array()
	for v in pts:
		out.append(p(v))
		var u := (v - r.position) / r.size
		uv.append(Vector2(1.0 - u.x if flip else u.x, u.y))
	ci.draw_colored_polygon(out, c(col), uv, t)


static func round_shape(m: Vector2, r: float, n := 28) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in n:
		out.append(m + Vector2.from_angle(TAU * i / n) * r)
	return out


# ---------------------------------------------------------------- words

func fs(size: float) -> int:
	return maxi(7, roundi(size * s))


func width(t: String, size: float, f: Font = null, track := 0.0) -> float:
	var ff := f if f != null else body
	return MouseIcon.width(ff, t, fs(size)) / s + track * size * maxi(t.length() - 1, 0)


## Words, the baseline at `v`. align 0 left, 1 middle, 2 right. `rim`: an edge of `rim_col`, in units.
func text(v: Vector2, t: String, size: float, col: Color, align := 0, f: Font = null, track := 0.0, rim := 0.0, rim_col := INK) -> void:
	if t == "" or col.a * alpha <= 0.003:
		return
	var ff := f if f != null else body
	var w := width(t, size, ff, track)
	var q := p(v - Vector2(w * 0.5 * align, 0)).round()
	var n := fs(size)
	if track == 0.0:
		MouseIcon.draw(ci, ff, q, t, n, c(col), roundi(rim * s * 2.0), c(rim_col))
		return
	for pass_i in ([0, 1] if rim > 0.0 else [1]):
		var x := q.x
		for i in t.length():
			if pass_i == 0:
				ci.draw_string_outline(ff, Vector2(x, q.y), t[i], HORIZONTAL_ALIGNMENT_LEFT, -1, n, roundi(rim * s * 2.0), c(rim_col))
			else:
				ci.draw_string(ff, Vector2(x, q.y), t[i], HORIZONTAL_ALIGNMENT_LEFT, -1, n, c(col))
			x += ff.get_string_size(t[i], HORIZONTAL_ALIGNMENT_LEFT, -1, n).x + track * size * s


## Words in the middle of `v` (their baseline), `f` times as big as `size`, for what grows or settles: every
## other size of letters would have to be made anew, which is what such a frame costs.
func grown(v: Vector2, t: String, size: float, f: float, col: Color, font: Font = null) -> void:
	var was := at
	at = Vector2.ZERO
	ci.draw_set_transform(was + v * s, 0.0, Vector2(f, f))
	text(Vector2.ZERO, t, size, col, 1, font)
	ci.draw_set_transform(Vector2.ZERO)
	at = was


## Numbers in equal cells, so that a clock does not shake.
func digits(v: Vector2, t: String, size: float, col: Color, align := 1, rim := 0.0, f: Font = null) -> void:
	var ff := f if f != null else num
	var cell := width("0", size, ff)
	var w := 0.0
	for ch in t:
		w += cell if ch.is_valid_int() else cell * 0.5
	var x := v.x - w * 0.5 * align
	for ch in t:
		var k := cell if ch.is_valid_int() else cell * 0.5
		text(Vector2(x + k * 0.5, v.y), ch, size, col, 1, ff, 0.0, rim)
		x += k


## A name that fits in `w` units.
func fit(t: String, size: float, w: float, f: Font = null) -> String:
	if width(t, size, f) <= w:
		return t
	while t.length() > 1 and width(t + "…", size, f) > w:
		t = t.left(-1)
	return t.strip_edges() + "…"


static func clock(t: float) -> String:
	var sec := int(ceil(maxf(t, 0.0)))
	return "%d:%02d" % [sec / 60, sec % 60]


static func hero(el: String) -> Color:
	return Hud.EL[el][0] if Hud.EL.has(el) else NEUTRAL

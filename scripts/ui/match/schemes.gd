extends RefCounted
## THE ONE PLACE for the colours of a 1v1 / 2v2 match: the two sides, the accent, ink and paper. The match
## display, name tags, markers, the ink in the guns, muzzle flashes, tracers and ink marks all ask here.
##
##     Schemes.side(i, my_side)     colour of side i (0 or 1); my_side = mode.my_side(), -1 = watching
##     Schemes.word(i, my_side)     its name, "LIME"
##     Schemes.ink / .paper / .accent
##     Schemes.stamp                goes up when anything changed
##
## Each player's own choice: nothing of it goes over the network, so two players may see different colours
## for the same side. settings.gd calls use() at the start and whenever a match_* setting changes.
## With "always my colour" the player's own side has the first colour; without it side 0 has it, for everyone
## who picked the same scheme.
##
## HOW THE COLOURS WERE PICKED (CIEDE2000 distances): every side colour is 17 or more away from the five
## elements' colours (scripts/hud.gd EL), 22 or more from the red that means harm, 13 or more from what the
## three maps are mostly made of, and ink reads on it at 5.9 : 1 or better. The sides of a scheme are at least
## 56 apart; "High Noon" still 64 for people who see red and green alike, "Mint & Rose" 76 for blue and yellow.

const SCHEMES := {
	"highlighter": {"name": "Highlighter", "line": "The usual lime and pink.", "words": ["LIME", "PINK"],
		"sides": [Color(0.66, 0.92, 0.20), Color(1.0, 0.34, 0.68)], "accent": Color(1.0, 0.80, 0.26),
		"ink": Color(0.098, 0.086, 0.125), "paper": Color(0.975, 0.945, 0.870)},
	"high_noon": {"name": "High Noon", "line": "Made for red-green color blindness.", "words": ["YELLOW", "VIOLET"],
		"sides": [Color(1.0, 0.85, 0.10), Color(0.86, 0.36, 1.0)], "accent": Color(0.25, 0.95, 0.70),
		"ink": Color(0.110, 0.080, 0.170), "paper": Color(0.985, 0.955, 0.890)},
	"mint_rose": {"name": "Mint & Rose", "line": "Made for blue-yellow color blindness.", "words": ["MINT", "ROSE"],
		"sides": [Color(0.12, 0.95, 0.62), Color(1.0, 0.36, 0.64)], "accent": Color(1.0, 0.80, 0.26),
		"ink": Color(0.070, 0.100, 0.140), "paper": Color(0.960, 0.955, 0.900)},
	"absinthe": {"name": "Absinthe", "line": "The strongest contrast between the sides.", "words": ["GREEN", "VIOLET"],
		"sides": [Color(0.45, 1.0, 0.15), Color(0.90, 0.36, 1.0)], "accent": Color(1.0, 0.80, 0.26),
		"ink": Color(0.080, 0.090, 0.110), "paper": Color(0.960, 0.960, 0.880)},
	"sherbet": {"name": "Sherbet", "line": "Softer and lighter, on plum ink.", "words": ["LEMON", "ROSE"],
		"sides": [Color(0.84, 1.0, 0.32), Color(1.0, 0.46, 0.70)], "accent": Color(0.25, 0.92, 0.78),
		"ink": Color(0.150, 0.080, 0.160), "paper": Color(0.990, 0.940, 0.900)},
	"ultraviolet": {"name": "Ultraviolet", "line": "Cool mint and violet on night ink.", "words": ["MINT", "VIOLET"],
		"sides": [Color(0.15, 0.95, 0.72), Color(0.90, 0.38, 1.0)], "accent": Color(1.0, 0.86, 0.25),
		"ink": Color(0.080, 0.070, 0.160), "paper": Color(0.950, 0.945, 0.930)},
}
const ORDER := ["highlighter", "high_noon", "mint_rose", "absinthe", "sherbet", "ultraviolet", "custom"]

## The colours to pick from for "custom", in the order they are shown.
const SWATCHES := {
	"yellow": Color(1.0, 0.83, 0.12), "lemon": Color(0.95, 0.98, 0.15), "lime": Color(0.66, 0.92, 0.20),
	"green": Color(0.30, 0.95, 0.25), "mint": Color(0.12, 0.95, 0.62), "teal": Color(0.10, 0.90, 0.76),
	"violet": Color(0.86, 0.36, 1.0), "magenta": Color(0.98, 0.35, 0.86), "pink": Color(1.0, 0.34, 0.68),
	"rose": Color(1.0, 0.46, 0.62),
}
const ACCENTS := [Color(1.0, 0.80, 0.26), Color(0.25, 0.92, 0.78), Color(0.99, 0.97, 0.92)]
const TOO_ALIKE := 0.25            # in OKLab: a yellow or green against a pink or violet passes, neighbours do not

static var ink: Color = SCHEMES["highlighter"]["ink"]
static var paper: Color = SCHEMES["highlighter"]["paper"]
static var accent: Color = SCHEMES["highlighter"]["accent"]
static var own := true             # the player's side always has the first colour
static var stamp := 0

static var _sides: Array = SCHEMES["highlighter"]["sides"]
static var _words: Array = SCHEMES["highlighter"]["words"]


## The player's settings; anything unknown in them falls back to the first scheme.
static func use(id: String, always_mine: bool, mine: String, theirs: String) -> void:
	own = always_mine
	var s: Dictionary = SCHEMES.get(id, SCHEMES["highlighter"])
	ink = s["ink"]
	paper = s["paper"]
	accent = s["accent"]
	_sides = s["sides"]
	_words = s["words"]
	if id == "custom":
		var a := mine if SWATCHES.has(mine) else "lime"
		var b := partner(a, theirs)
		_sides = [SWATCHES[a], SWATCHES[b]]
		_words = [a.to_upper(), b.to_upper()]
		var best := -1.0
		for c: Color in ACCENTS:
			var d := minf(apart(c, _sides[0]), apart(c, _sides[1]))
			if d > best + 0.02:
				best = d
				accent = c
	stamp += 1


static func _at(i: int, my_side: int) -> int:
	return 1 - i if own and my_side == 1 else i


static func side(i: int, my_side: int) -> Color:
	return _sides[_at(i, my_side)]


static func word(i: int, my_side: int) -> String:
	return _words[_at(i, my_side)]


# ---- picking ----

static func title(id: String) -> String:
	return SCHEMES[id]["name"] if SCHEMES.has(id) else "Custom"


static func line(id: String) -> String:
	return SCHEMES[id]["line"] if SCHEMES.has(id) else "Crossed out: too much like the color of your side."


## May these two swatches not face each other?
static func alike(a: String, b: String) -> bool:
	return apart(SWATCHES[a], SWATCHES[b]) < TOO_ALIKE


## `wanted` when it can be told from `mine`, else the swatch that is farthest from it.
static func partner(mine: String, wanted: String) -> String:
	if SWATCHES.has(wanted) and not alike(mine, wanted):
		return wanted
	var out := "pink"
	var best := -1.0
	for id: String in SWATCHES:
		var d := apart(SWATCHES[mine], SWATCHES[id])
		if d > best:
			best = d
			out = id
	return out


static func apart(a: Color, b: Color) -> float:
	return _oklab(a).distance_to(_oklab(b))


static func _oklab(c: Color) -> Vector3:
	var q := c.srgb_to_linear()
	var l := pow(0.41222147 * q.r + 0.53633254 * q.g + 0.05144599 * q.b, 1.0 / 3.0)
	var m := pow(0.21190350 * q.r + 0.68069955 * q.g + 0.10739696 * q.b, 1.0 / 3.0)
	var s := pow(0.08830246 * q.r + 0.28171884 * q.g + 0.62997870 * q.b, 1.0 / 3.0)
	return Vector3(0.21045426 * l + 0.79361779 * m - 0.00407205 * s,
		1.97799850 * l - 2.42859221 * m + 0.45059371 * s, 0.02590404 * l + 0.78277177 * m - 0.80867577 * s)

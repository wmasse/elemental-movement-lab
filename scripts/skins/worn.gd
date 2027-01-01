extends RefCounted
## The one place effects ask what they should look like. Every look script gets its shaders,
## colours and meshes through here instead of using them directly:
##
##     mat.shader = Worn.shader(RING)               the normal one, this skin's own, or this skin's colours
##     var c: Color = Worn.color("CREAM", CREAM)    a colour constant, unless the skin has its own
##     Worn.recolour(self, {"CORE_A": ...})         the same for a whole set of variables
##     if Worn.effect("ice:dash", self, p, [d]): return
##
## `cur` is the skin whose effects are being made right now. Whoever is about to act says so:
## a player body at the start of its frame (player.gd), the network code before it replays what
## another player did (puppet.gd, net.gd), the home screen for its previews. Effects that live on
## keep their own copy (`_skin = Worn.cur` when they are set up). null = the normal look.

const Registry = preload("res://scripts/skins/registry.gd")

static var cur = null              # a skin.gd object or null
static var simple := false         # setting "Other players' skin effects: Simple"
static var _shaders := {}          # "skin key|shader path" -> Shader


# ---------------------------------------------------------------- whose skin

## The skin a player wears, or null for the default and the plain recolours.
static func skin_of(p):
	if p == null or not is_instance_valid(p):
		return null
	var i := int(p.get_meta("skin", 0))
	if i < 3:
		return null
	return load("res://scripts/skins/skins.gd").skin_at(p.el_name, i, way_of(p))


## The skin this player's EFFECTS are drawn in (null too when others' effects are set to Simple).
static func of(p):
	if simple and p != null and is_instance_valid(p) and p.get("remote") == true:
		return null
	return skin_of(p)


## This player acts now: their effects wear their skin.
static func act(p) -> void:
	cur = of(p)


## Mythic choices, packed into one number: 2 bits per part slot, then 3 bits of colourway.
static func way_of(p) -> int:
	return (int(p.get_meta("skin_parts", 0)) >> 6) & 7


static func parts_of(packed: int) -> Array:
	return [packed & 3, (packed >> 2) & 3, (packed >> 4) & 3]


static func pack_parts(parts: Array, colourway: int) -> int:
	var v := (colourway & 7) << 6
	for i in mini(parts.size(), 3):
		v |= (int(parts[i]) & 3) << (i * 2)
	return v


# ---------------------------------------------------------------- built pieces

const ELS := ["earth", "ice", "air", "fire", "water"]


## A built piece remembers its builder's skin as one number, so it looks the same on every
## screen and when it is redrawn later. 0 = the normal look.
static func piece_code(skin) -> int:
	if skin == null:
		return 0
	return (ELS.find(skin.element) + 1) | (skin.index << 4) | (skin.colourway << 12)


static func from_code(code: int):
	var e := (code & 15) - 1
	if e < 0 or e >= ELS.size():
		return null
	return load("res://scripts/skins/skins.gd").skin_at(ELS[e], (code >> 4) & 0xFF, (code >> 12) & 7)


## The skin a piece is drawn in. Called by Fx.build_visual for a new piece and for a redrawn one.
static func for_piece(s: Node, element: String):
	if not s.has_meta("skin_code"):
		s.set_meta("skin_code", _far if _far >= 0 else (piece_code(cur) if cur != null and cur.element == element else 0))
		if _far >= 0:
			s.set_meta("skin_far", true)
	if simple and s.has_meta("skin_far"):
		return null
	var k = from_code(s.get_meta("skin_code"))
	return k if k != null and k.element == element else null


static var _far := -1          # the code of a piece another machine built, while it is being made here


## net.gd: the next piece was built by somebody else, in the skin with this code.
static func begin_far(code: int) -> void:
	_far = maxi(code, 0)


static func end_far(acting) -> void:
	_far = -1
	cur = acting


## Call `what` as if `skin` were acting (for callbacks that run later).
static func with(skin, what: Callable) -> void:
	var was = cur
	cur = skin
	what.call()
	cur = was


# ---------------------------------------------------------------- what the looks ask

## Any other constant of an effect script (a list of colours ...), from skin.values.
static func value(name: String, normal, skin = cur):
	return normal if skin == null else skin.values.get(name, normal)


static func color(name: String, normal: Color, skin = cur) -> Color:
	return normal if skin == null else skin.colors.get(name, normal)


## Sets variables of `on` named like the keys to the skin's colours, or to the given ones.
static func recolour(on: Object, normal: Dictionary, skin = cur) -> void:
	for k in normal:
		on.set(k, color(k, normal[k], skin))


static func mesh(what: String, size: Vector3, variant: int, skin = cur) -> Mesh:
	return null if skin == null else skin.mesh(what, size, variant)


static func effect(what: String, fx, p, args: Array, skin = cur) -> bool:
	return skin != null and skin.effect(what, fx, p, args)


## An effect that lasts has been built (skin.gd made()).
static func made(what: String, node: Node3D, skin = cur) -> void:
	if skin != null:
		skin.made(what, node)


## Cache key for shared materials and meshes: "" for the normal look.
static func tag(skin = cur) -> String:
	return "" if skin == null else skin.key


## The name to play for a sound: "ice/winding_down:ice_dash" when the skin has its own, else `name`.
static func sound(name: String, skin) -> String:
	return "%s:%s" % [skin.key, name] if skin != null and (skin.sounds.has(name) or name == "motion") else name


## audio.gd: the table entry behind such a name ("motion" is the skin's own loop, skin.motion).
static func sound_entry(full: String, table: Dictionary) -> Dictionary:
	var at := full.find(":")
	var name := full.substr(at + 1)
	var bits := full.substr(0, at).split("/")
	var way := 0
	var id := bits[1]
	if id.contains("#"):
		way = int(id.get_slice("#", 1))
		id = id.get_slice("#", 0)
	var skins = load("res://scripts/skins/skins.gd")
	var skin = skins.skin_at(bits[0], skins.index_of(bits[0], id), way)
	if skin == null:
		return table.get(name, {})
	var d: Dictionary = table.get(name, {}).duplicate()
	if name == "motion":
		d = {"loop": true, "rise": 0.25, "out": 0.6, "reach": 10.0, "far": 60.0}
		d.merge(skin.motion, true)
	else:
		if skin.sounds[name].has("f") and not skin.sounds[name].has("n"):
			d.erase("n")
		d.merge(skin.sounds[name], true)
	return d


## `src`: a Shader or its path. Gives back that shader, the skin's own one in its place
## (skin.shaders), or a copy of it with the skin's colours written over the named ones
## (skin.palette): `const vec3 NAME = vec3(...)` and `uniform ... NAME : source_color = ...`.
static func shader(src, skin = cur) -> Shader:
	var path: String = src if src is String else src.resource_path
	if skin == null:
		return load(path) if src is String else src
	var k: String = skin.key + "|" + path
	if _shaders.has(k):
		return _shaders[k]
	var out: Shader = load(path) if src is String else src
	var stem := path.get_file().get_basename()
	if skin.shaders.has(stem):
		out = load(skin.shaders[stem])
		if out == null:
			push_warning("skin %s: cannot load %s" % [skin.key, skin.shaders[stem]])
			out = load(path)
	# (its own shaders take the palette too, so a colourway works the same everywhere)
	var pal: Dictionary = skin.palette.duplicate()
	pal.merge(skin.palette_in.get(stem, {}), true)
	if not pal.is_empty():
		var code := _painted(_expand(out.code), pal)
		if code != "":
			var s := Shader.new()
			s.code = code
			out = s
	_shaders[k] = out
	return out


## The source with its #include files written out, so constants in them can be changed too.
static func _expand(code: String) -> String:
	if not code.contains("#include"):
		return code
	var lines := code.split("\n")
	for i in lines.size():
		var l := lines[i].strip_edges()
		if l.begins_with("#include"):
			var inc = load(l.get_slice("\"", 1))
			if inc is ShaderInclude:
				lines[i] = _expand(inc.code)
	return "\n".join(lines)


## "" when no colour of the palette is used in this shader.
static func _painted(code: String, pal: Dictionary) -> String:
	var lines := code.split("\n")
	var hit := false
	for i in lines.size():
		var l := lines[i]
		var t := l.strip_edges()
		var is_const := t.begins_with("const vec3 ")
		if not is_const and not (t.begins_with("uniform vec") and t.contains("source_color")):
			continue
		var eq := l.find("=")
		var semi := l.find(";", eq)
		if eq < 0 or semi < 0:
			continue
		var nm := t.get_slice(" ", 2).trim_suffix(":").strip_edges()
		if not pal.has(nm):
			continue
		var c: Color = pal[nm]
		if is_const:
			c = c.srgb_to_linear()       # constants are used as they are; source_color converts
		var v := "vec3(%.5f, %.5f, %.5f)" % [c.r, c.g, c.b]
		if t.begins_with("uniform vec4"):
			v = "vec4(%.5f, %.5f, %.5f, %.5f)" % [c.r, c.g, c.b, c.a]
		lines[i] = l.substr(0, eq + 1) + " " + v + l.substr(semi)
		hit = true
	return "\n".join(lines) if hit else ""

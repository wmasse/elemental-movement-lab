extends RefCounted
## Skin registry: per character, a list of named palettes laid over the finished figure.
##
##     const Skins = preload("res://scripts/skins/skins.gd")
##     Skins.list("fire")                    [{"id", "name", "note", "swatch", ...}, ...]
##     Skins.apply(character, "fire", id)    recolour a built character (after its setup())
##     Skins.index_of(el, id) / id_at(el, i) what goes over the network is the index
##
## A skin never touches the model or the character script. It looks at every wash material
## the figure ended up with (after Style.restyle and Figure.apply) and swaps in a private
## recoloured copy, found by the NAME of the surface's material in the model file:
##   1. "colors": exact name, else the longest listed name contained in the surface's name
##      (so "robe" still matches a rebuilt mesh that calls it "earth_robe")
##   2. names containing one of KEEP (skin, eyes, visor ...) are left alone
##   3. anything else gets the skin's "shift" (hue turn, saturation and value scale), so a
##      surface nobody listed still follows the palette instead of staying behind
## Unknown surfaces, missing names and non-wash materials are never an error.
## apply() can be called again at any time: it restores the originals first, and it only
## looks at surfaces it has not handled yet, so calling it on a timer picks up meshes a
## character creates later (ribbons, trails) at almost no cost.
##
## The first entry is always the default. SKINS holds only these free recolours ("dyes").
## Legendary and mythic skins come after them in list(): they are declared in registry.gd, each
## lives in its own folder, and apply() hands them to dress.gd (see tools/SKIN_PRODUCTION.md).

const Registry = preload("res://scripts/skins/registry.gd")
const Dress = preload("res://scripts/skins/dress.gd")
const DYE := "dye"

const KEEP := ["skin", "eye", "visor", "face", "mask"]

const SKINS := {
	"earth": [
		{"id": "default", "name": "Canyon Mason", "note": "Terracotta, ochre and sage: the wall he kept rebuilding.",
			"swatch": [Color(0.83, 0.5, 0.35), Color(0.91, 0.76, 0.4), Color(0.35, 0.82, 0.78)]},
		{"id": "slate", "name": "Slate Quarry", "note": "Blue-grey quarry stone with amber markers.",
			"swatch": [Color(0.42, 0.5, 0.6), Color(0.93, 0.74, 0.36), Color(0.9, 0.55, 0.32)],
			"shift": [0.55, 0.7, 1.0],
			"colors": {
				"robe": Color(0.42, 0.5, 0.6), "robe_trim": Color(0.93, 0.74, 0.36), "cowl": Color(0.62, 0.68, 0.76),
				"trousers": Color(0.3, 0.35, 0.44), "sash": Color(0.9, 0.55, 0.32), "teal": Color(0.98, 0.72, 0.3),
				"stone_dark": Color(0.45, 0.47, 0.52), "stone_light": Color(0.74, 0.77, 0.8),
				"rope": Color(0.8, 0.7, 0.5), "wrap": Color(0.9, 0.9, 0.88), "wrap_dark": Color(0.7, 0.72, 0.74),
				"under": Color(0.9, 0.9, 0.86), "dark": Color(0.26, 0.28, 0.34),
			}},
		{"id": "moss", "name": "Moss Cloister", "note": "The monastery garden: sage cloth, terracotta sash.",
			"swatch": [Color(0.5, 0.62, 0.4), Color(0.93, 0.84, 0.55), Color(0.85, 0.48, 0.36)],
			"shift": [0.22, 0.85, 1.0],
			"colors": {
				"robe": Color(0.5, 0.62, 0.4), "robe_trim": Color(0.93, 0.84, 0.55), "cowl": Color(0.72, 0.78, 0.58),
				"trousers": Color(0.42, 0.36, 0.28), "sash": Color(0.85, 0.48, 0.36), "teal": Color(0.95, 0.6, 0.45),
				"stone_dark": Color(0.55, 0.52, 0.45), "stone_light": Color(0.8, 0.78, 0.66),
				"rope": Color(0.78, 0.66, 0.42), "wrap": Color(0.92, 0.88, 0.76), "wrap_dark": Color(0.78, 0.74, 0.6),
				"under": Color(0.93, 0.89, 0.76), "dark": Color(0.3, 0.3, 0.24),
			}},
	],
	"ice": [
		{"id": "default", "name": "Canal Champion", "note": "Navy race suit, arctic violet, mint frost.",
			"swatch": [Color(0.11, 0.16, 0.37), Color(0.48, 0.42, 0.94), Color(0.64, 0.96, 0.84)]},
		{"id": "aurora", "name": "Aurora", "note": "Pine-dark suit under northern lights.",
			"swatch": [Color(0.06, 0.24, 0.26), Color(0.92, 0.4, 0.72), Color(0.62, 0.98, 0.6)],
			"shift": [-0.13, 1.0, 1.0],
			"colors": {
				"ice_navy": Color(0.06, 0.24, 0.26), "ice_navy_deep": Color(0.05, 0.2, 0.22),
				"ice_navy_lite": Color(0.1, 0.36, 0.38), "ice_violet": Color(0.92, 0.4, 0.72),
				"ice_violet_lt": Color(1.0, 0.66, 0.86), "ice_mint": Color(0.62, 0.98, 0.6),
				"ice_cyan": Color(0.3, 0.92, 0.78), "ice_ice": Color(0.84, 1.0, 0.94), "ice_snow": Color(0.96, 1.0, 0.98),
			}},
		{"id": "whiteout", "name": "First Frost", "note": "White race suit, cut with racing blue.",
			"swatch": [Color(0.9, 0.94, 1.0), Color(0.14, 0.36, 0.92), Color(0.08, 0.14, 0.42)],
			"shift": [0.0, 0.8, 1.2],
			"colors": {
				"ice_navy": Color(0.9, 0.94, 1.0), "ice_navy_deep": Color(0.34, 0.47, 0.78),
				"ice_navy_lite": Color(0.62, 0.74, 0.95), "ice_violet": Color(0.14, 0.36, 0.92),
				"ice_violet_lt": Color(0.32, 0.6, 1.0), "ice_mint": Color(0.45, 0.88, 1.0),
				"ice_cyan": Color(0.08, 0.14, 0.42), "ice_ice": Color(0.78, 0.92, 1.0), "ice_snow": Color(1.0, 1.0, 1.0),
			}},
	],
	"air": [
		{"id": "default", "name": "Storm Lilac", "note": "Courier lilac with a signal-orange flash.",
			"swatch": [Color(0.77, 0.66, 0.94), Color(0.33, 0.29, 0.56), Color(1.0, 0.65, 0.0)]},
		{"id": "dawn", "name": "Dawn Run", "note": "First delivery of the day: peach, rose and teal.",
			"swatch": [Color(0.98, 0.72, 0.62), Color(0.55, 0.3, 0.42), Color(0.25, 0.78, 0.8)],
			"shift": [0.3, 0.9, 1.0],
			"colors": {
				"tunic": Color(0.98, 0.72, 0.62), "cowl": Color(0.9, 0.5, 0.5), "trousers": Color(0.55, 0.3, 0.42),
				"under": Color(0.36, 0.2, 0.32), "accent": Color(0.25, 0.78, 0.8), "feather": Color(1.0, 0.9, 0.82),
				"membrane": Color(1.0, 0.84, 0.74), "scarf": Color(1.0, 0.97, 0.9), "wrap": Color(0.98, 0.92, 0.82),
				"strap": Color(0.5, 0.34, 0.3),
			}},
		{"id": "squall", "name": "Squall Line", "note": "Rain-grey blues and one stroke of lightning.",
			"swatch": [Color(0.62, 0.72, 0.8), Color(0.22, 0.3, 0.42), Color(1.0, 0.86, 0.25)],
			"shift": [-0.15, 0.6, 1.0],
			"colors": {
				"tunic": Color(0.62, 0.72, 0.8), "cowl": Color(0.38, 0.48, 0.6), "trousers": Color(0.22, 0.3, 0.42),
				"under": Color(0.14, 0.2, 0.3), "accent": Color(1.0, 0.86, 0.25), "feather": Color(0.88, 0.93, 0.98),
				"membrane": Color(0.78, 0.86, 0.94), "scarf": Color(0.95, 0.98, 1.0), "wrap": Color(0.9, 0.93, 0.95),
				"strap": Color(0.36, 0.38, 0.42),
			}},
	],
	"fire": [
		{"id": "default", "name": "Headliner", "note": "Ember, flame yellow and magenta plasma on charcoal.",
			"swatch": [Color(0.95, 0.38, 0.07), Color(1.0, 0.81, 0.2), Color(0.89, 0.12, 0.54)]},
		{"id": "bluefire", "name": "Blue Hour", "note": "The hottest part of the flame.",
			"swatch": [Color(0.1, 0.55, 0.98), Color(0.7, 0.95, 1.0), Color(0.55, 0.3, 0.98)],
			"shift": [0.52, 1.0, 1.0],
			"colors": {
				"fire_ember": Color(0.1, 0.55, 0.98), "fire_red": Color(0.08, 0.16, 0.62),
				"fire_yellow": Color(0.7, 0.95, 1.0), "fire_magenta": Color(0.55, 0.3, 0.98),
				"fire_charcoal": Color(0.16, 0.17, 0.24), "fire_soot": Color(0.13, 0.14, 0.2),
				"fire_ivory": Color(0.93, 0.96, 1.0),
			}},
		{"id": "gala", "name": "Opening Night", "note": "Ivory tails, gold braid, crimson lining.",
			"swatch": [Color(0.95, 0.91, 0.82), Color(0.98, 0.74, 0.18), Color(0.78, 0.1, 0.16)],
			"shift": [0.03, 0.8, 1.1],
			"colors": {
				"fire_charcoal": Color(0.2, 0.11, 0.15), "fire_soot": Color(0.15, 0.09, 0.11),
				"fire_ember": Color(0.95, 0.91, 0.82), "fire_red": Color(0.78, 0.1, 0.16),
				"fire_yellow": Color(0.98, 0.76, 0.2), "fire_magenta": Color(0.86, 0.16, 0.3),
			}},
	],
	"water": [
		{"id": "default", "name": "Tide-Walker", "note": "Cobalt robe, sea foam, one coral bead.",
			"swatch": [Color(0.07, 0.275, 0.8), Color(0.33, 0.65, 0.93), Color(0.985, 0.4, 0.33)]},
		{"id": "lagoon", "name": "Lagoon", "note": "Warm shallows: teal cloth and gold.",
			"swatch": [Color(0.05, 0.55, 0.55), Color(0.55, 0.92, 0.8), Color(1.0, 0.78, 0.25)],
			"shift": [-0.12, 1.0, 1.0],
			"colors": {
				"robe_cobalt": Color(0.05, 0.55, 0.55), "hood_deep": Color(0.03, 0.3, 0.32),
				"under_navy": Color(0.03, 0.18, 0.2), "lining_navy": Color(0.03, 0.15, 0.17),
				"sash_tide": Color(0.55, 0.92, 0.8), "accent_coral": Color(1.0, 0.78, 0.25),
				"trim_foam": Color(0.93, 0.98, 0.92), "wrap_foam": Color(0.8, 0.9, 0.84), "pearl": Color(1.0, 0.95, 0.85),
			}},
		{"id": "abyss", "name": "Night Tide", "note": "Deep water violet with a glow of plankton.",
			"swatch": [Color(0.22, 0.16, 0.55), Color(0.45, 0.85, 1.0), Color(0.4, 0.95, 0.9)],
			"shift": [0.08, 1.0, 0.9],
			"colors": {
				"robe_cobalt": Color(0.22, 0.16, 0.55), "hood_deep": Color(0.12, 0.08, 0.34),
				"under_navy": Color(0.08, 0.06, 0.22), "lining_navy": Color(0.07, 0.05, 0.18),
				"sash_tide": Color(0.45, 0.85, 1.0), "accent_coral": Color(0.4, 0.95, 0.9),
				"trim_foam": Color(0.88, 0.9, 1.0), "wrap_foam": Color(0.74, 0.78, 0.92), "pearl": Color(0.92, 0.9, 1.0),
			}},
	],
}


static var _lists := {}        # element -> SKINS + the registry, in network order
static var _made := {}         # "element|index|colourway" -> skin.gd object, or null


## Every skin of an element, the unfinished ones too (their place is taken): see ready_list().
static func list(element: String) -> Array:
	if not _lists.has(element):
		var all: Array = []
		for e in SKINS.get(element, []):
			var d: Dictionary = e.duplicate()
			d["tier"] = DYE
			d["ready"] = true
			all.append(d)
		for e in Registry.LIST.get(element, []):
			var d: Dictionary = e.duplicate()
			d["ready"] = Registry.exists(element, e["id"])
			d["note"] = ""
			d["swatch"] = [Color.GRAY, Color.DIM_GRAY, Color.WHITE]
			all.append(d)
		_lists[element] = all
		for i in all.size():
			if all[i]["ready"] and all[i]["tier"] != DYE:
				var k = skin_at(element, i)
				if k == null:
					all[i]["ready"] = false
				else:
					all[i]["note"] = k.note
					all[i]["swatch"] = k.swatch
	return _lists[element]


## The skins that can be worn now, for menus.
static func ready_list(element: String) -> Array:
	return list(element).filter(func(e): return e["ready"])


static func index_of(element: String, id: String) -> int:
	var all := list(element)
	for i in all.size():
		if all[i]["id"] == id and all[i]["ready"]:
			return i
	return 0


static func id_at(element: String, index: int) -> String:
	var all := list(element)
	if all.is_empty():
		return "default"
	return all[index if index >= 0 and index < all.size() and all[index]["ready"] else 0]["id"]


static func entry(element: String, id: String) -> Dictionary:
	var all := list(element)
	if all.is_empty():
		return {}
	return all[index_of(element, id)]


## The legendary or mythic skin at a place of list(), in one of its colourways; null for the
## default, the dyes, and anything that is not there.
static func skin_at(element: String, index: int, colourway := 0):
	var first: int = SKINS.get(element, []).size()
	var more: Array = Registry.LIST.get(element, [])
	if index < first or index >= first + more.size():
		return null
	var k := "%s|%d|%d" % [element, index, colourway]
	if not _made.has(k):
		var e: Dictionary = more[index - first]
		var script = load(Registry.script_path(element, e["id"])) if Registry.exists(element, e["id"]) else null
		var skin = null
		if script != null and script.can_instantiate():
			skin = script.new()
			skin.id = e["id"]
			skin.element = element
			skin.title = e["name"]
			skin.tier = e["tier"]
			skin.index = index
			skin.colourway = colourway if colourway < skin.colourways.size() else 0
			skin.key = "%s/%s" % [element, e["id"]] + ("#%d" % skin.colourway if skin.colourway > 0 else "")
			if not skin.colourways.is_empty():
				skin.set_colourway(skin.colourway)
		_made[k] = skin
	return _made[k]


## Put a skin on a built character: the name it goes by in `id`, and for mythics the packed
## choice of parts and colourway (worn.gd pack_parts). Any number of times, on any character.
static func apply(character: Node, element: String, id: String, choice := 0) -> void:
	if character == null or not is_instance_valid(character):
		return
	var skin = skin_at(element, index_of(element, id), (choice >> 6) & 7)
	var wears: String = character.get_meta("skin_wears", "")
	var want: String = skin.key if skin != null else ""
	if wears != want:
		if wears != "":
			Dress.take_off(character)
		_restore(character)
		character.set_meta("skin_wears", want)
		if skin != null:
			Dress.put_on(character, skin)
			character.set_meta("skin_choice", -1)
	if skin == null:
		_dye(character, element, id)
		return
	if not skin.slots.is_empty() and character.get_meta("skin_choice", -1) != choice:
		character.set_meta("skin_choice", choice)
		Dress.choose(character, skin, [choice & 3, (choice >> 2) & 3, (choice >> 4) & 3])
	character.set_meta("skin_id", id)
	if not skin.recolour.is_empty():
		_paint(character, id, skin.recolour)


## Recolour a built character. Safe on any node, any number of times.
static func _dye(character: Node, element: String, id: String) -> void:
	var skin := entry(element, id)
	var plain: bool = skin.is_empty() or not skin.has("colors")
	if character.get_meta("skin_id", "default") != id:
		_restore(character)
		character.set_meta("skin_id", id)
	if plain:
		return
	_paint(character, id, skin)


static func _paint(character: Node, id: String, skin: Dictionary) -> void:
	var worn: Array = character.get_meta("skin_extra", [])
	var cache: Dictionary = character.get_meta("skin_cache", {})
	var nodes := character.find_children("*", "MeshInstance3D", true, false)
	for n in nodes:
		var mi: MeshInstance3D = n
		if mi in worn:
			continue
		var done: Dictionary = mi.get_meta("skin_done", {})
		if mi.material_override != null:
			_slot(mi, -1, mi.material_override, done, skin, id, cache)
		elif mi.mesh != null:
			for i in mi.mesh.get_surface_count():
				_slot(mi, i, mi.get_active_material(i), done, skin, id, cache)
		mi.set_meta("skin_done", done)
	character.set_meta("skin_cache", cache)


## One surface (slot -1 = the node's material_override). `done` maps slot -> [original, ours].
static func _slot(mi: MeshInstance3D, slot: int, cur: Material, done: Dictionary, skin: Dictionary,
		id: String, cache: Dictionary) -> void:
	if done.has(slot) and done[slot][1] == cur:
		return      # still wearing what we put on
	if not (cur is ShaderMaterial) or not (cur.get_shader_parameter("albedo") is Color):
		return
	var key := "%d|%s" % [cur.get_instance_id(), id]
	var out: ShaderMaterial = cache.get(key)
	if out == null:
		out = _recolour(cur, _surface_name(mi, slot), skin)
		cache[key] = out
	done[slot] = [cur, out]
	if slot < 0:
		mi.material_override = out
	else:
		mi.set_surface_override_material(slot, out)


static func _restore(character: Node) -> void:
	for n in character.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n
		var done: Dictionary = mi.get_meta("skin_done", {})
		for slot in done:
			var pair: Array = done[slot]
			if slot < 0:
				if mi.material_override == pair[1]:
					mi.material_override = pair[0]
			elif mi.mesh != null and slot < mi.mesh.get_surface_count() and mi.get_surface_override_material(slot) == pair[1]:
				mi.set_surface_override_material(slot, pair[0])
		mi.remove_meta("skin_done")
	character.remove_meta("skin_cache")


## The name the model file gave this surface's material; falls back to the surface's own
## name, then the node's. Always lower case, possibly "".
static func _surface_name(mi: MeshInstance3D, slot: int) -> String:
	var nm := ""
	if slot >= 0 and mi.mesh != null:
		var src := mi.mesh.surface_get_material(slot)
		if src != null:
			nm = src.resource_name
		if nm == "" and mi.mesh is ArrayMesh:
			nm = (mi.mesh as ArrayMesh).surface_get_name(slot)
	if nm == "":
		nm = String(mi.name)
	return nm.to_lower()


static func _recolour(src: ShaderMaterial, nm: String, skin: Dictionary) -> ShaderMaterial:
	var from: Color = src.get_shader_parameter("albedo")
	var to := _target(from, nm, skin)
	if to == from:
		return src
	var m: ShaderMaterial = src.duplicate()
	m.set_shader_parameter("albedo", to)
	# Whatever else the material tints (gradient top, glow) moves by the same amount.
	var dh := to.h - from.h
	var ks := to.s / maxf(from.s, 0.02)
	var kv := to.v / maxf(from.v, 0.02)
	for k in ["albedo2", "glow_color"]:
		var c = src.get_shader_parameter(k)
		if c is Color:
			m.set_shader_parameter(k, Color.from_hsv(fposmod(c.h + dh, 1.0), clampf(c.s * ks, 0.0, 1.0),
				clampf(c.v * kv, 0.0, 1.0), c.a))
	return m


static func _target(from: Color, nm: String, skin: Dictionary) -> Color:
	var colors: Dictionary = skin["colors"]
	var best := ""
	if colors.has(nm):
		best = nm
	else:
		for k in colors:
			if nm.contains(k) and String(k).length() > best.length():
				best = k
	if best != "":
		var c: Color = colors[best]
		return Color(c.r, c.g, c.b, from.a)
	for k in KEEP:
		if nm.contains(k):
			return from
	var sh: Array = skin.get("shift", [0.0, 1.0, 1.0])
	return Color.from_hsv(fposmod(from.h + float(sh[0]), 1.0), clampf(from.s * float(sh[1]), 0.0, 1.0),
		clampf(from.v * float(sh[2]), 0.0, 1.0), from.a)

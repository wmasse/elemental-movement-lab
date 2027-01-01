extends RefCounted
## Words for the home screen: who each hero is, and one line per map.
## Names, titles and stories come from the character scripts (scripts/characters/*_character.gd);
## the kit lines shown on the hero page are read live from scripts/elements/<element>.gd help().

const ORDER := ["earth", "ice", "air", "fire", "water"]

const HEROES := {
	"earth": {
		"name": "Odo Karst", "title": "the Keystone", "role": "Raise the ground you need, then launch off it.",
		"story": "A mason-monk who re-laid the same canyon wall for thirty years. When the cliff took the monastery, he took the cliff with him.",
	},
	"ice": {
		"name": "Ilse Varn", "title": "the Needle", "role": "Freeze a road in front of you and skate it.",
		"story": "A champion speed-skater struck from the record for racing on ice nobody else could see. Now she skates roads she freezes herself.",
	},
	"air": {
		"name": "Wren", "title": "the sky courier", "role": "Jump, dash and glide. Touching down is optional.",
		"story": "Ran messages between cliff-top towers and never quite learned to stay on the ground. Happiest upside down.",
	},
	"fire": {
		"name": "Vesper Flint", "title": "the Encore", "role": "Jet flight, hover and rocket jumps.",
		"story": "A fire-eater who headlined a travelling carnival until the finale burned the big top down. Every run since is the comeback show.",
	},
	"water": {
		"name": "Sael", "title": "the Tide-Walker", "role": "Swing and zip on a water tendril. Ride the geyser.",
		"story": "A ferry-pilgrim who stepped off the last drowned lighthouse and has followed the tide ever since. Never hurries, never arrives late.",
	},
}

const MAP_LINES := {
	"sunwash": "A sun-bleached canyon basin around one great dune.",
	"duskwater": "Flooded ruins at dusk: quays, ramps and drowned towers.",
	"cloudrest": "A monastery above the clouds: courts, stairs and long drops.",
}


## One kit line from an element's help(): "LMB (hold) Ice path: freezes a road" ->
## ["LMB (hold)", "Ice path", "freezes a road"]. Keys and text are separated by 2+ spaces
## (or a single space after a closing bracket), name and description by the first colon.
static func split_help(line: String) -> Array:
	var keys := line
	var rest := ""
	var cut := line.find("  ")
	if cut < 0:
		cut = line.find(") ")
		if cut >= 0:
			cut += 1
	if cut >= 0:
		keys = line.substr(0, cut).strip_edges()
		rest = line.substr(cut).strip_edges()
	var colon := rest.find(": ")
	if colon < 0:
		return [keys, rest, ""]
	var desc := rest.substr(colon + 2).strip_edges()
	return [keys, rest.substr(0, colon), desc.substr(0, 1).to_upper() + desc.substr(1)]

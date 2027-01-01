extends RefCounted
## Every skin beyond the free recolours, in a FIXED order. The position in this list is the number
## that travels between players, so: never reorder, never remove, add new lines at the end only.
##
## A skin is "in the game" as soon as its file exists: scripts/skins/<element>/<id>/skin.gd
## (see tools/SKIN_PRODUCTION.md). Until then it is left out of the home screen and anybody
## who somehow wears it shows up in the default look. So building a skin from this list needs
## no edit here at all.

const LEGENDARY := "legendary"
const MYTHIC := "mythic"

const LIST := {
	"earth": [
		{"id": "stonebake", "name": "Stonebake", "tier": LEGENDARY},
		{"id": "keepwalker", "name": "Keepwalker", "tier": LEGENDARY},
		{"id": "old_growth", "name": "Old Growth", "tier": LEGENDARY},
		{"id": "core_sample", "name": "Core Sample", "tier": LEGENDARY},
		{"id": "goldmend", "name": "Goldmend", "tier": MYTHIC},
	],
	"ice": [
		{"id": "winding_down", "name": "Winding Down", "tier": LEGENDARY},
		{"id": "rose_window", "name": "Rose Window", "tier": LEGENDARY},
		{"id": "perihelion", "name": "Perihelion", "tier": LEGENDARY},
		{"id": "brain_freeze", "name": "Brain Freeze", "tier": LEGENDARY},
		{"id": "white_hart", "name": "White Hart", "tier": MYTHIC},
	],
	"air": [
		{"id": "thousand_folds", "name": "Thousand Folds", "tier": LEGENDARY},
		{"id": "last_order", "name": "Last Order", "tier": LEGENDARY},
		{"id": "cloud_corsair", "name": "Cloud Corsair", "tier": LEGENDARY},
		{"id": "moth_hour", "name": "Moth Hour", "tier": LEGENDARY},
		{"id": "carillon", "name": "Carillon", "tier": MYTHIC},
	],
	"fire": [
		{"id": "totality", "name": "Totality", "tier": LEGENDARY},
		{"id": "shadow_play", "name": "Shadow Play", "tier": LEGENDARY},
		{"id": "flash_in_the_pan", "name": "Flash in the Pan", "tier": LEGENDARY},
		{"id": "double_dare", "name": "Double Dare", "tier": LEGENDARY},
		{"id": "grand_parade", "name": "Grand Parade", "tier": MYTHIC},
	],
	"water": [
		{"id": "spring_tide", "name": "Spring Tide", "tier": LEGENDARY},
		{"id": "long_steep", "name": "Long Steep", "tier": LEGENDARY},
		{"id": "last_light", "name": "Last Light", "tier": LEGENDARY},
		{"id": "bloom", "name": "Bloom", "tier": LEGENDARY},
		{"id": "inkfathom", "name": "Inkfathom", "tier": MYTHIC},
	],
}


static func script_path(element: String, id: String) -> String:
	return "res://scripts/skins/%s/%s/skin.gd" % [element, id]


static func exists(element: String, id: String) -> bool:
	return ResourceLoader.exists(script_path(element, id))

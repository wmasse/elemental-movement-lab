extends RefCounted
## The three looks of the home screen. All are "Line & Wash" (cream paper, dark ink, slanted
## plates, like scripts/hud.gd); they differ in what is behind the menu and how it is laid out.
## The player picks one in Settings, or with `-- --hometheme=a|b|c`.
##
##   a  OVERLOOK    the live map as the backdrop, your hero on a floating plinth, ink-card
##                  menu down the left
##   b  TITLE CARD  a painted dusk sky with all five heroes lined up, title centred, the
##                  menu as a block of cards along the bottom
##   c  SKETCHBOOK  plain paper, the hero as a figure study with pencil notes, the menu as
##                  a hand list with a marker stroke on the chosen line
##
## Keys: backdrop "map" / "card" / "paper";  menu "column" / "block";  button "card" / "text";
## lineup = show all five heroes on the main page;  paper / ink / accent / dim = UI colours;
## title_ink / title_fill = the title lettering;  veil = tint laid over the 3D picture.

const Hud = preload("res://scripts/hud.gd")

const IDS := ["a", "b", "c"]
const THEMES := {
	"a": {
		"name": "Overlook", "backdrop": "map", "menu": "column", "button": "card", "lineup": false,
		"paper": Hud.PAPER, "ink": Hud.INK, "accent": Hud.GATE, "dim": Hud.PAPER_DIM,
		"title_fill": Hud.PAPER, "title_ink": Hud.INK, "veil": Color(0.13, 0.11, 0.16, 0.0),
		"text_on_bg": Hud.PAPER,
	},
	"b": {
		"name": "Title Card", "backdrop": "card", "menu": "block", "button": "card", "lineup": true,
		"paper": Color(0.99, 0.95, 0.86), "ink": Color(0.16, 0.1, 0.2), "accent": Color(1.0, 0.62, 0.3),
		"dim": Color(0.9, 0.82, 0.74),
		"title_fill": Color(0.99, 0.95, 0.86), "title_ink": Color(0.16, 0.1, 0.2), "veil": Color(0, 0, 0, 0),
		"text_on_bg": Color(0.99, 0.95, 0.86),
	},
	"c": {
		"name": "Sketchbook", "backdrop": "paper", "menu": "column", "button": "text", "lineup": false,
		"paper": Color(0.96, 0.93, 0.85), "ink": Color(0.17, 0.16, 0.22), "accent": Color(1.0, 0.86, 0.36),
		"dim": Color(0.87, 0.83, 0.75),
		"title_fill": Color(0.17, 0.16, 0.22), "title_ink": Color(0.17, 0.16, 0.22), "veil": Color(0, 0, 0, 0),
		"text_on_bg": Color(0.17, 0.16, 0.22),
	},
}


static func pick(saved: String) -> String:
	var id := saved
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--hometheme="):
			id = a.substr(12).to_lower()
	return id if id in IDS else "a"


static func theme(id: String) -> Dictionary:
	return THEMES[id if id in IDS else "a"]

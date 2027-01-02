extends RefCounted
## THE WORDS AND THE ORDER of every tutorial. Change text here; nothing else needs to change.
## Each hero teaches their own kit, in their own voice: a short character note sits above each.
##
## One step = one thing to do. The player does it to go on; nothing else moves it along
## (except holding the skip key).
##
##   say    the prompt. {action} is drawn as a key cap with the key bound right now, so name
##          actions, never keys: {jump} {slide} {ability_1..4} {ultimate} {move} {look} {respawn}
##   pad_say, pad_hint   said instead while a controller is in use, where the plain line does not fit
##   hint   a second, smaller line that only appears after HINT_AFTER seconds on the step
##   need   what has to happen: the name of a check in checks.gd, then its numbers
##   at     the station of the training map it is taught at (scripts/world/training/world.gd):
##          the marker leads there, and falling or Respawn puts the player back there
##   prop   something "another hero" built, set down for the step: "rink", "puddle", "ramp", "pillar"
##   mark   what the on-screen marker points at: "prop", "anchor" (rock to swing from), "ring"
##   charge true = the ultimate is filled for this step

const HINT_AFTER := 9.0

## Everyone's first steps, in front of the first tutorial played (then never again). What has to
## be done is the same for all; how it is said is up to whoever is teaching (BASICS_SAY).
const BASICS := [
	{"need": ["travel", 14.0], "at": "avenue", "hint": "The dot in the middle is where your abilities go"},
	{"need": ["slide", 0.45], "at": "avenue", "hint": "You need some speed first. Downhill, a slide keeps getting faster"},
	{"need": ["slide_jump"], "at": "avenue", "hint": "Keep {slide} held and tap {jump}. The speed comes with you"},
]
const BASICS_SAY := {
	"earth": ["Look around with the mouse, run with {move}. Learn the ground first",
		"Run, then hold {slide} to slide. Let the hill do the work",
		"Mid-slide, press {jump} to leap. A good stone skips"],
	"ice": ["Look around with the mouse, run with {move}. Eyes up",
		"Run, then hold {slide} to slide. Low and clean",
		"Mid-slide, press {jump} to leap. Never give speed away"],
	"air": ["Look around with the mouse, run with {move}. Just until we take off",
		"Run, then hold {slide} to slide. Faster than stairs!",
		"Mid-slide, press {jump} to leap. There, that's the good part"],
	"fire": ["Look around with the mouse, run with {move}. Find your light",
		"Run, then hold {slide} to slide. Always make an entrance",
		"Mid-slide, press {jump} to leap. Big finish!"],
	"water": ["Look around with the mouse, run with {move}. There is time",
		"Run, then hold {slide} to slide. Water knows the way down",
		"Mid-slide, press {jump} to leap. Even a river jumps"],
}

const STEPS := {
	# ODO KARST, the Keystone. A mason-monk: patient, dry, sure of his hands. Talks in short flat
	# statements, the way a wall is laid. Cares that a thing holds.
	"earth": [
		{"say": "Look at your feet and press {ability_1}. The pillar will carry you", "need": ["stand_on", "pillar"], "at": "step",
			"hint": "Stand still and aim at the ground right in front of you"},
		{"say": "Hold {jump}, then press {ability_1} at your feet. Now it throws you", "need": ["thrown", 22.0], "at": "ledge",
			"hint": "{jump} first and keep it held. The high wall wants a throw, not a ride"},
		{"say": "Press {ability_2} for a rampart. Low in the middle, so you see over", "need": ["event", "rampart"], "at": "high",
			"hint": "Look at the floor a little way ahead. It stops shots, and it lasts"},
		{"say": "Jump, then press {ability_3} to slam. Land like a cornerstone", "need": ["event", "slam"], "at": "far",
			"hint": "Push a direction as you land to choose where the speed goes"},
		{"say": "Ice is poor masonry. Aim at it and press {ability_1}", "need": ["shatter"], "at": "court",
			"prop": "rink", "mark": "prop", "hint": "A pillar through it or a slam from above: both break ice"},
		{"say": "Now lay it all in one course: five rings, no gaps", "need": ["line"], "at": "line", "mark": "ring",
			"hint": "Run, hold {jump} at the edge and press {ability_1}: it throws you through the first ring. {respawn} starts the run again"},
		{"say": "Press {ultimate} and surf the stone. It goes where you look", "need": ["ult"], "at": "circle", "charge": true,
			"hint": "{jump} as it ends throws you off the crest"},
	],
	# ILSE VARN, the Needle. Struck-off champion skater: exact, cool, proud. Gives orders like a
	# coach with a stopwatch. Cares about the line, and hates a wasted motion.
	"ice": [
		{"say": "Hold {ability_1}. It freezes a road ahead of you: skate it", "need": ["skate", 1.2], "at": "yard",
			"hint": "The road follows your eyes. Look level to keep it flat"},
		{"say": "Keep {ability_1} held and look up. The road climbs, so do you", "need": ["climb", 3.5], "at": "yard",
			"hint": "It works in mid-air too"},
		{"say": "Press {ability_3} to dash. Then jump the gap. Do not coast", "need": ["event", "dash"], "at": "high",
			"hint": "You dash the way you are moving"},
		{"say": "Full speed, then press {ability_2}. A wall stops you dead", "need": ["wall_stop"], "at": "lane",
			"hint": "Skate or dash first. The wall rises across your path"},
		{"say": "Look at the ground, press {ability_4}, and skate the rink", "need": ["on_ice", "sheet", 0.5], "at": "court"},
		{"say": "Water is ice without discipline. Aim at the pool, press {ability_4}", "need": ["freeze"], "at": "court",
			"prop": "puddle", "mark": "prop", "hint": "Get closer if it does not take. Reach is 32 m"},
		{"say": "Five rings, one clean line. I am watching your edges", "need": ["line"], "at": "line", "mark": "ring",
			"hint": "Hold {ability_1} over the gaps, skate the rest. {respawn} starts the run again"},
		{"say": "Press {ultimate}, then hold {ability_1}. No judges. No limit", "need": ["ult"], "at": "circle", "charge": true,
			"hint": "The road is free and wide, and its banks turn you"},
	],
	# WREN, the sky courier. Light, quick, friendly, always half out of the door. Talks as if
	# already in the air. Cares about getting there, by the silliest route that works.
	"air": [
		{"say": "Jump, then press {jump} twice more up there. Floors are optional", "need": ["air_jumps", 2], "at": "step",
			"hint": "Each air jump is higher than the first"},
		{"say": "Look at the ground, press {ability_3}, hop into the wind. Going up!", "need": ["updraft", 6.0], "at": "ledge_back",
			"hint": "Aim it close to you. It lasts 8 seconds"},
		{"say": "Jump off the edge and hold {ability_2} to glide. Lovely view!", "need": ["glide", 1.2], "at": "high",
			"hint": "You float the way you look"},
		{"say": "{ability_1} dashes exactly where you look. So look far!", "need": ["event", "dash"], "at": "lane",
			"hint": "You get two in the air. Landing gives them back"},
		{"say": "Look, a stone ramp! Run off the top, then hold {ability_2}", "need": ["ramp_glide", 0.7], "at": "court",
			"prop": "ramp", "mark": "prop", "hint": "Earth gives you the height, Air keeps it"},
		{"say": "Special delivery! Five rings, and try not to land", "need": ["line"], "at": "line", "mark": "ring",
			"hint": "Jump, glide and dash between them. {respawn} starts the run again"},
		{"say": "Press {ultimate}, then hold {jump} to rise. Sky's all ours", "need": ["ult"], "at": "circle", "charge": true,
			"hint": "Jumps and dashes never run out inside the storm"},
	],
	# VESPER FLINT, the Encore. Fire-eater and headliner: bold, warm, plays to the back row.
	# Talks in stage directions. Cares about the crowd, and about never closing on a flop.
	"fire": [
		{"say": "Hold {ability_1} to jet where you look. Curtain up!", "need": ["mode", "jet", 0.9], "at": "yard",
			"hint": "Look up a little to leave the ground"},
		{"say": "In the air, hold {jump} to hover. Let them take it in", "need": ["mode", "hover", 0.8], "at": "ledge",
			"hint": "Fuel comes back fastest on the ground"},
		{"say": "Look across the gap, press {ability_3}. No stopping mid-act!", "need": ["mode", "burn", 0.5], "at": "high",
			"hint": "The afterburner is locked to where you look as you press it"},
		{"say": "Look at your feet, press {ability_2}: rocket jump. I do my own stunts", "need": ["rocket", 12.0], "at": "lane_end",
			"hint": "Stand still and look almost straight down"},
		{"say": "Ice, on my stage? Aim at it and press {ability_2}", "need": ["melt"], "at": "court",
			"prop": "rink", "mark": "prop", "hint": "The blast is short range. Stand on the ice and aim at it"},
		{"say": "Full run-through! Five rings, one take", "need": ["line"], "at": "line", "mark": "ring",
			"hint": "Fuel comes back fastest on the ground. {respawn} starts the run again"},
		{"say": "Press {ultimate}, pick your spot, and dive. Grand finale!", "need": ["ult"], "at": "circle", "charge": true,
			"hint": "You dive where you look"},
	],
	# SAEL, the Tide-Walker. Ferry-pilgrim: calm, kind, a little strange. Speaks slowly, as if the
	# sea had time. Cares about going on, and never about hurrying.
	"water": [
		{"say": "Hold {ability_1} to swing. Look where you wish to be", "need": ["mode", "swing", 0.8], "at": "yard",
			"mark": "anchor", "hint": "The tendril needs something tall. Look at the gate frame"},
		{"say": "Aim at the wall and hold {ability_2}. Let it draw you in", "need": ["zip_arrive", 6.5], "at": "ledge_back",
			"hint": "Hold on until you arrive. Reach is 48 m"},
		{"say": "Swing over the gap, and let go of {ability_1} as you rise", "need": ["fling", 3.0], "at": "high", "mark": "anchor",
			"hint": "Going up is the moment. Going down is too late"},
		{"say": "Press {ability_3}. The geyser lifts, you only stand there", "need": ["event", "geyser"], "at": "lane_end"},
		{"say": "Good stone makes a good mooring. Hold {ability_1} to swing from it", "need": ["swing_earth", 0.4], "at": "court",
			"prop": "pillar", "mark": "prop", "hint": "Aim at the top of the pillar, from a few steps away"},
		{"say": "Five rings, like stones across a stream. Flow", "need": ["line"], "at": "line", "mark": "ring",
			"hint": "Swing from the gate frames, and let go as you rise. {respawn} starts the run again"},
		{"say": "Press {ultimate}, then look far and press {ability_1}. The deep has eight arms", "need": ["ult"], "at": "circle", "charge": true,
			"hint": "Each press throws an arm where you look. Throw again before you land, and it goes faster"},
	],
}

## The last word, on the finish card.
const FAREWELL := {
	"earth": "It holds. Now go and lean your weight on it.",
	"ice": "Acceptable. Now do it faster.",
	"air": "Signed for and delivered! Race you there.",
	"fire": "They'll talk about this one. Encore?",
	"water": "You arrive just when you should. Go on.",
}

## The lines the system itself uses.
const SKIP := "hold {tut_skip} to skip"
static var FINISHED := ""          # the line on the finish card: of() sets it to the hero's FAREWELL
const AGAIN := "{tut_again} Again"
const NEXT := "{tut_skip} Next: %s"
const COURSE := "{tut_play} Race the course"


static func of(element: String, with_basics: bool) -> Array:
	FINISHED = FAREWELL[element]
	var out: Array = []
	if with_basics:
		for i in BASICS.size():
			var s: Dictionary = BASICS[i].duplicate()
			s["say"] = BASICS_SAY[element][i]
			if i == 0:
				s["pad_say"] = s["say"].replace("with the mouse", "with {look}")
			out.append(s)
	out.append_array(STEPS[element])
	return out

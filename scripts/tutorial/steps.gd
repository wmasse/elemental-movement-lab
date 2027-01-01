extends RefCounted
## THE WORDS AND THE ORDER of every tutorial. Change text here; nothing else needs to change.
##
## One step = one thing to do. The player does it to go on; nothing else moves it along
## (except holding the skip key).
##
##   say    the prompt. {action} is drawn as a key cap with the key bound right now, so name
##          actions, never keys: {jump} {slide} {ability_1..4} {ultimate} {el_1..5} {move} {look}
##   pad_say, pad_hint   said instead while a controller is in use, where the plain line does not
##          fit: a controller has no button per element, it goes through them with {el_cycle}
##   hint   a second, smaller line that only appears after HINT_AFTER seconds on the step
##   need   what has to happen: the name of a check in checks.gd, then its numbers
##   el     the element the step is played with (default: the tutorial's own). Playing another
##          one shows "Press N for X" until it is right. "any" = the step does not mind
##   prop   something to work on, put in front of the player if there is none: "rink", "puddle"
##   mark   what the on-screen marker points at: "prop", or "anchor" (rock to swing from)
##   charge true = the ultimate is filled for this step

const HINT_AFTER := 9.0

## Everyone's first steps, in front of the first tutorial played (then never again).
const BASICS := [
	{"say": "Look around with the mouse, run with {move}", "need": ["travel", 14.0],
		"pad_say": "Look around with {look}, run with {move}",
		"hint": "The dot in the middle is where your abilities go"},
	{"say": "Hold {slide} while running to slide", "need": ["slide", 0.45],
		"hint": "You need some speed first. Downhill, a slide keeps getting faster"},
	{"say": "Slide, then press {jump} to leap out of it", "need": ["slide_jump"],
		"hint": "Keep {slide} held and tap {jump}. The speed comes with you"},
]

const TO_EARTH := "Any element, any time: {el_cycle} until you are Earth"
const TO_ICE := "Any element, any time: {el_cycle} until you are Ice"
const TO_FIRE := "Any element, any time: {el_cycle} until you are Fire"

const STEPS := {
	"earth": [
		{"say": "Look down at your feet and press {ability_1}: ride the pillar up", "need": ["stand_on", "pillar"],
			"hint": "Stand still and aim at the ground right in front of you"},
		{"say": "Hold {jump} while you raise one under you: it throws you", "need": ["thrown", 22.0],
			"hint": "Hold {jump} first, then press {ability_1} at your feet"},
		{"say": "Press {ability_2} to raise a ramp, then run off the top", "need": ["ramp_off"],
			"hint": "Built rock is faster to run on than sand"},
		{"say": "In the air, press {ability_3} to slam down and land running", "need": ["event", "slam"],
			"hint": "Jump first. Push a direction to choose where the speed goes"},
		{"say": "Any element, any time: press {el_2} for Ice", "pad_say": TO_ICE, "need": ["element", "ice"], "el": "any"},
		{"say": "Look at the ground and press {ability_4} to freeze a rink", "need": ["event", "sheet"], "el": "ice"},
		{"say": "Earth breaks ice: slam into the rink, or raise a pillar through it", "need": ["shatter"],
			"prop": "rink", "mark": "prop", "hint": "Aim at the ice and press {ability_1}"},
		{"say": "Ultimate ready. Press {ultimate} and surf the stone", "need": ["ult"], "charge": true,
			"hint": "It goes where you look"},
	],
	"ice": [
		{"say": "Hold {ability_1} to freeze a road, and skate it", "need": ["skate", 1.2],
			"hint": "The road follows your view. Look level to keep it flat"},
		{"say": "Keep {ability_1} held and look up: the road climbs", "need": ["climb", 4.0],
			"hint": "It works in mid-air too"},
		{"say": "Press {ability_3} for a burst of speed", "need": ["event", "dash"]},
		{"say": "At speed, press {ability_2}: a wall stops you dead", "need": ["wall_stop"],
			"hint": "Skate or dash first. The wall rises across your path"},
		{"say": "Look at the ground and press {ability_4}: skate the rink", "need": ["on_ice", "sheet", 0.5]},
		{"say": "Any element, any time: press {el_4} for Fire", "pad_say": TO_FIRE, "need": ["element", "fire"], "el": "any"},
		{"say": "Fire melts ice: aim at the rink and press {ability_2}", "need": ["melt"], "el": "fire",
			"prop": "rink", "mark": "prop", "hint": "The blast is short range. Stand on the ice and aim at it"},
		{"say": "Ultimate ready. Press {ultimate}, then hold {ability_1}", "need": ["ult"], "charge": true,
			"hint": "The road is free, wide and has banked walls"},
	],
	"air": [
		{"say": "Jump, then press {jump} twice more in the air", "need": ["air_jumps", 2]},
		{"say": "Press {ability_1} to dash exactly where you look", "need": ["event", "dash"],
			"hint": "You get two in the air. Landing gives them back"},
		{"say": "In the air, hold {ability_2} to glide", "need": ["glide", 1.2],
			"hint": "Jump high first. You float the way you look"},
		{"say": "Look at the ground, press {ability_3}, and step into the updraft", "need": ["updraft", 6.0],
			"hint": "Aim it close to you. It lasts 8 seconds"},
		{"say": "Any element, any time: press {el_1} for Earth", "pad_say": TO_EARTH, "need": ["element", "earth"], "el": "any"},
		{"say": "Hold {jump} and press {ability_1} at your feet. In the air, press {el_3} and hold {ability_2}", "need": ["throw_glide", 0.7],
			"pad_say": "Hold {jump} and press {ability_1} at your feet. In the air, {el_cycle} to Air and hold {ability_2}",
			"pad_hint": "Earth throws you up, Air keeps you there. {el_cycle} back to Earth to try again",
			"el": "any", "hint": "Earth throws you up, Air keeps you there. {el_1} to try again"},
		{"say": "Ultimate ready. Press {ultimate}, then hold {jump} to rise", "need": ["ult"], "charge": true,
			"hint": "Jumps and dashes never run out inside the storm"},
	],
	"fire": [
		{"say": "Hold {ability_1} to jet where you look", "need": ["mode", "jet", 0.9],
			"hint": "Look up a little to leave the ground"},
		{"say": "In the air, hold {jump} to hover", "need": ["mode", "hover", 0.8],
			"hint": "Fuel only comes back on the ground"},
		{"say": "Look at your feet and press {ability_2}: rocket jump", "need": ["rocket", 12.0]},
		{"say": "Press {ability_3} for the afterburner", "need": ["mode", "burn", 0.5],
			"hint": "It is locked to where you look as you press it"},
		{"say": "Any element, any time: press {el_2} for Ice", "pad_say": TO_ICE, "need": ["element", "ice"], "el": "any"},
		{"say": "Look at the ground and press {ability_4} to freeze a rink", "need": ["event", "sheet"], "el": "ice"},
		{"say": "Fire melts ice: aim at the rink and press {ability_2}", "need": ["melt"],
			"prop": "rink", "mark": "prop", "hint": "The blast is short range. Stand on the ice and aim at it"},
		{"say": "Ultimate ready. Press {ultimate}, then pick where to dive", "need": ["ult"], "charge": true},
	],
	"water": [
		{"say": "Hold {ability_1} to swing. Look where you want to go", "need": ["mode", "swing", 0.8],
			"mark": "anchor", "hint": "The tendril needs tall rock in reach. Turn until the marker is in view"},
		{"say": "Swing again and let go on the way up", "need": ["fling", 3.0], "mark": "anchor",
			"hint": "Let go of {ability_1} once you are rising"},
		{"say": "Aim at any rock and hold {ability_2} until you reach it", "need": ["zip_arrive", 6.5],
			"hint": "Reach is 48 m"},
		{"say": "Press {ability_3}: a geyser throws you up", "need": ["event", "geyser"]},
		{"say": "Any element, any time: press {el_2} for Ice", "pad_say": TO_ICE, "need": ["element", "ice"], "el": "any"},
		{"say": "Ice freezes water: aim at the puddle and press {ability_4}", "need": ["freeze"], "el": "ice",
			"prop": "puddle", "mark": "prop"},
		{"say": "Ultimate ready. Press {ultimate}, then move with {move}", "need": ["ult"], "charge": true,
			"hint": "{jump} climbs, {slide} sinks"},
	],
}

## The lines the system itself uses.
const WRONG_ELEMENT := "Press {%s} for %s"
const WRONG_ELEMENT_PAD := "{el_cycle} back to %s"
const SKIP := "hold {tut_skip} to skip"
const FINISHED := "That is the whole kit. The rest is speed."
const AGAIN := "{tut_again} Again"
const NEXT := "{tut_skip} Next: %s"
const COURSE := "{tut_play} Race the course"


static func of(element: String, with_basics: bool) -> Array:
	var out: Array = BASICS.duplicate() if with_basics else []
	out.append_array(STEPS[element])
	return out

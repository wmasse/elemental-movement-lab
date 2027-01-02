extends RefCounted
## The guns of 1v1 and 2v2: every number that decides how they play, in one table. How they look is in
## scripts/looks/weapons/, how they sound in scripts/audio/sound_table.gd, what fires them in
## scripts/modes/inkshot.gd.
##
## A player has HEALTH points, drawn as three blots of two. Two hits of the longshot, three of the
## sidearm, six of the repeater or two full blasts of the scatter take a player out. The sidearm is meant to
## win its share against all of them: a chest gun is easier or reaches further, not simply better.
## Running, flying and falling never widen a shot: in this game people are meant to fire on the move.

const HEALTH := 6
const START := "sidearm"           # everybody starts with it, and it never runs out

## gap       s from one shot to the next (fire held down goes on firing)
## mag       shots before a reload of `reload` s
## reserve   shots beyond the first magazine; -1 = endless
## hurt      points a hit takes (one pellet of the scatter: see points())
## head      points a hit on the head takes: half as much again (a heart is 2 points). The scatter has none.
## pellets   lines per shot
## spread    deg, half the cone; `bloom` is added by every shot up to `bloom_max`, and fades again
## kick      deg the view jumps up; it comes back by itself
## reach     m; nothing is hit beyond
## near, far m; full strength up to `near`, half of it at `far` and less beyond (0 = always full)
## zoom      share of the normal field of view while zoomed; 1 = no zoom. Zoomed, it has no spread
const LIST := {
	"sidearm": {"name": "SIDEARM", "gap": 0.27, "mag": 8, "reserve": -1, "reload": 1.1, "hurt": 2, "head": 3, "pellets": 1,
		"spread": 0.0, "bloom": 0.0, "bloom_max": 0.0, "kick": 0.5, "reach": 140.0, "near": 0.0, "far": 0.0, "zoom": 1.0},
	"repeater": {"name": "REPEATER", "gap": 0.12, "mag": 24, "reserve": 24, "reload": 1.7, "hurt": 1, "head": 2, "pellets": 1,
		"spread": 0.6, "bloom": 0.2, "bloom_max": 2.2, "kick": 0.35, "reach": 80.0, "near": 0.0, "far": 0.0, "zoom": 1.0},
	"scatter": {"name": "SCATTER", "gap": 1.0, "mag": 4, "reserve": 4, "reload": 1.9, "hurt": 3, "pellets": 8,
		"spread": 5.5, "bloom": 0.0, "bloom_max": 0.0, "kick": 1.6, "reach": 24.0, "near": 6.0, "far": 15.0, "zoom": 1.0},
	"longshot": {"name": "LONGSHOT", "gap": 1.5, "mag": 4, "reserve": 4, "reload": 1.9, "hurt": 4, "head": 6, "pellets": 1,
		"spread": 2.5, "bloom": 0.0, "bloom_max": 0.0, "kick": 2.2, "reach": 200.0, "near": 0.0, "far": 0.0, "zoom": 0.35},
}
## A blow with whatever is in the hands. `lunge`: m from which it pulls the player onto somebody in front.
const MELEE := "melee"
const BLOW := {"name": "MELEE", "gap": 0.85, "hurt": 3, "pellets": 1, "reach": 3.4, "lunge": 7.0, "strike": 0.11}
const BLOOM_FADE := 5.0            # deg a second


static func has(id) -> bool:
	return id is String and LIST.has(id)


## Points taken by `pellets` of one shot that landed `dist` metres away. With one line a hit is a
## hit; a blast takes all its points when at least two thirds of the pellets land.
static func points(id: String, pellets: int, dist: float, head := false) -> int:
	if id == MELEE:
		return int(BLOW["hurt"]) if pellets > 0 and dist <= float(BLOW["reach"]) + 2.5 else 0      # (both were moving)
	var w: Dictionary = LIST[id]
	if pellets <= 0 or dist > float(w["reach"]) + 5.0:
		return 0
	var most: int = w.get("head", w["hurt"]) if head else w["hurt"]
	var v := float(most)
	if int(w["pellets"]) > 1:
		v = float(most) * minf(float(pellets) / (float(w["pellets"]) * 0.67), 1.0)
	var near: float = w["near"]
	var far: float = w["far"]
	if far > near and dist > near:
		v *= maxf(0.25, 1.0 - 0.5 * (dist - near) / (far - near))
	return clampi(int(round(v)), 1, most)


# ---------------------------------------------------------------- what is in a chest

## The guns that lie on the map, in turn, so there is the same number of each: the ordinary places and the better ones.
const LIES := [[], ["repeater", "scatter"], ["longshot", "repeater", "longshot", "scatter"]]


## [weapon, how many times its usual reserve, s until it is back]. What you see is what you get.
static func loot(tier: int, gun: String) -> Array:
	if tier < 2:
		return [gun, 1, 20.0]
	return [gun, 1 if gun == "longshot" else 3, randf_range(35.0, 50.0)]

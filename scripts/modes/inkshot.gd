extends "res://scripts/modes/mode_base.gd"
## 1v1 AND 2v2, the main modes ("inkshot" is only the internal name). Everybody has HEALTH points, drawn as three blots of two; whoever takes the
## last one scores. Everybody starts with a sidearm (three hits); better guns are in chests.
##
##   - The player who is out starts again, clean and with the sidearm, out of sight of the others but
##     not far from them, and cannot be hit for PROTECT seconds (or until they fire).
##   - First to goal() points, or most when the clock runs out. Hits come from the guns only: the heroes'
##     kits stay what they are, ways to move and things to hide behind.
##   - THE GUNS and all their numbers: scripts/weapons/arsenal.gd. A gun from a chest has limited
##     ammunition; empty, it is dropped for the sidearm. Fire can be held, reload is R (an empty gun
##     reloads by itself), the longshot zooms.
##   - THE CHESTS: scripts/weapons/chests.gd. They are all over the map, the better ones up high, in the
##     air and far out. They work while waiting for the round too; a round starts with all of them full.
##   - SHOTS AND ELEMENTS
##       rock, ice   stop shots, and wear away (scripts/modes/shot_cover.gd says how)
##       air         a fresh updraft stops shots that come into it; from inside one you can shoot out
##       water       so does a geyser. The arms and the guard of the water ultimate stop shots too
##       fire        and so does the fire ultimate, rising and diving
##     The guns do not fire while the water ultimate's guard is up.
##   - MELEE: a blow with whatever is in the hands, a heart and a half. It pulls the player onto somebody close
##     in front, and breaks cover. Two blows, or one and a headshot, take a player out (melee(), Arsenal.BLOW).
##   - Respawn (pause menu) is no way out of a fight: it is refused for HUNTED s after a hit, and what
##     you have taken stays. Falling out of the map always brings you back.
##   - Alone: target practice, four moving targets with the same health.
##
## THE TWO SIDES (the host seats everybody, see seat()). 1v1 is the same as 2v2 with one player a side.
##   - Newcomers go to the smaller side. The host can move players while waiting (move_player(): number
##     keys, or the F1 menu). A start with an empty side moves somebody over, so two players in 2v2 play
##     one against one.
##   - Team mates: shots pass through them and their ultimates, and the host refuses such a hit. What
##     they build is cover against everybody.
##   - Two against one: what the one alone takes out counts double.
##   - Who finds no place watches: no body, no gun, the camera follows a player (fire: the next one). In
##     2v2 a watcher or a newcomer takes a place that comes free at once, in 1v1 in the next round.
##   - A round whose one side is empty is over, and the side that is left wins.
##
## WHAT THE MATCH DISPLAY READS (scripts/ui/match/match_hud.gd; made here when the file exists, with
## setup(this node), and then the drawing in this file and in mode_base.gd is off). Read only.
##   the match   phase "wait" "count" "play" "over" · time_left (s) · round_no · is_host() · title · rules
##               team_size 1 or 2 · goal() points to win · solo() alone: target practice
##   sides       sides {player id: 0, 1, or -1 = watching} · members(side) -> [ids] · team_scores [a, b]
##               side_name(side) · shade_of(id) · winner_side() 0, 1 or -1 = a draw · worth(id)
##   players     ids · my_id() · my_side() · is_mate(id) · name_of(id) · shade_of(id) the side's colour
##               scores {id: taken out} · downs {id: times out} · points_left(id) 0..Arsenal.HEALTH
##               safe {id: s of protection left} · holding(id) gun · body_of(id) body or null
##   own gun     weapon (key of Arsenal.LIST: name, mag, zoom ...) · ammo · reserve (-1 = endless) · mag()
##               reload_progress() 0..1, or -1 when not reloading · zoom_progress() 0..1 · spread_now() deg
##   watching    watching() · watched (id of the player shown)
##   chests      chests.items [{"at", "tier" 1 or 2, "left" s until it is full, 0 = full}] · chests.back
##               {index: msec tick until which a better chest is pointed out}
##   places      markers() [[position, colour, text, "chest" "mate" or "enemy"], ...]
##   event(what, data) is called with
##     hit          victim (id, 0 = a target), points, protected, head       this player hit somebody (at once)
##     hurt         from, at (Vector3), points, left                   this player was hit
##     out          from, victim, from_side, victim_side, worth, mine (I did it), me (it was me), gun
##     mate_down    who, from
##     chest_taken  who, side, mine, mate, gun, tier, at, shots
##     chest_ready  index, at                                          a better chest is full again
##     low_ammo     left, mag, reserve                                 once, a quarter of the magazine is left
##     round_start  no                                                 "play" begins
##     round_end    no                                                 broken off without a result (restarted)
##     match_end    no, winner_side, won, draw, left (the other side is empty)
##     notice       text, colour       "NO RESPAWN IN A FIGHT", "AGAIN TO RESTART ...", "THE MATCH IS FULL ..."
##     target_out   (practice) none
##   One round is one match: after match_end the next one begins with "wait".
##
## THE SHOT. What the crosshair covers is worked out from the camera; then a second line goes from the
## gun to that point, and the first thing on THAT line is hit. So cover beside the shooter counts,
## and when the gun itself pokes through a wall the line starts at the body. It is instant. The
## scatter does this for every pellet.
## WHO JUDGES: the shooter's machine says what was hit, by what it saw (other players are shown a
## tenth of a second or so in the past, and nobody should have to aim ahead of that). The host alone
## counts: it refuses a shot number it has already had, a protected player and another round, and it
## works out the points itself. So a hit counts once, and two players can take each other out at the
## same moment.
##
## MESSAGES  everyone  "shot" [gun, [end, normal, kind, for every pellet]]: draw it     "reload" []   "bash" []: a blow
##           claims    "hit" [shot number, round, gun, [[player, pellets, metres, head], ...]]   "fired"
##                     "chest" [which]   "drop" [gun]
##           events    "hit" and "out" [from, to, points taken, where from, points of this hit, worth]
##                     "got" [who, which chest, gun, times its reserve, s until it is full again]
##           guest     "where" []: asks the host for the chests; the answer is "chests"
## Other remote players have no collision here (player.gd), so a hit is geometry: a line and a capsule.

const Settings = preload("res://scripts/ui/settings/settings.gd")
const Style = preload("res://scripts/style/style.gd")
const Modes = preload("res://scripts/modes/modes.gd")
const Arsenal = preload("res://scripts/weapons/arsenal.gd")
const Chests = preload("res://scripts/weapons/chests.gd")
const ShotCover = preload("res://scripts/modes/shot_cover.gd")
const VIEW := "res://scripts/looks/weapons/weapon_view.gd"
const MATCH_HUD := "res://scripts/ui/match/match_hud.gd"
const Schemes = preload("res://scripts/ui/match/schemes.gd")      # the sides' colours and their names, as this player picked them

enum { NOTHING, GROUND, ROCK, ICE, WIND, WATER, BODY, TARGET, FIRE }

const GOAL := 5
const TEAM_GOAL := 8
const WATCHER := Color(0.75, 0.75, 0.78)
const SOLO_GOAL := 12
const PROTECT := 2.0
const QUIET := 1.6                # s without a shot after which the sidearm is full again
const HUNTED := 6.0
const HEAD_R := 0.25               # m round the middle of a head
const HIT_R := 0.55               # m from the middle line of a body (the body itself is 0.4)
const HIT_R_PAD := {"off": 0.55, "light": 0.7, "strong": 0.85}
const HALF_LINE := 0.5            # the capsule's middle line, up and down from its centre
const ARENA := 26.0               # the ring a round starts on
const SPOTS := 12
const HOMES := [18.0, 34.0, 50.0, 66.0]      # rings of the places to come back to
const HOME_AWAY := 38.0           # m from the nearest opponent: what a place to come back to should be
const FAR_MARK := 35.0            # opponents farther than this get a marker
const FAR_SOUND := 45.0           # from here on a shot has its distant sound
const WHIZ := 2.5                 # m past the head
const ZOOM_TIME := 0.12
const RED := Color(1.0, 0.42, 0.36)
const WHITE := Color(1.0, 1.0, 1.0)
## The actions this mode adds. Their keys are in settings.gd (LATE_DEFAULTS).
const KEYS := ["shoot", "melee", "reload", "zoom", "scoreboard"]

var team_size := 1                # 1: 1v1, 2: 2v2
var sides := {}                   # id -> 0, 1, or -1 = watching
var team_scores := [0, 0]
var downs := {}                   # id -> how often out
var watched := 0                  # watching: whom
var match_hud                     # scripts/ui/match/match_hud.gd, or null

var marks := {}                   # id -> points taken (0 .. HEALTH - 1)
var safe := {}                    # id -> s of protection left
var holds := {}                   # id -> the gun everybody else has; the player's own is `weapon`
var weapon := Arsenal.START
var ammo := 0
var reserve := -1                 # shots beyond the magazine; -1 = endless
var shot_no := 0
var spots: Array = []             # where a round starts
var homes: Array = []             # where a player comes back
var chests

var _last_shot := {}              # host: id -> the last shot number that counted
var _solo_round := false
var _side_was := -2               # the own side a tick ago; -2 = not known
var _on_watch := false
var _key_was := false
var _hidden := {}                 # id -> true: a watcher's body, out of sight
var _tag_t := 0.0
var _cool := 0.0
var _reload := 0.0
var _quiet := 99.0
var _bloom := 0.0                 # deg added to the spread by firing fast
var _zoom := 0.0                  # 0 .. 1
var _zoom_on := false             # the controller's switch
var _fov_added := 0.0
var _recoil := 0.0                # radians the view still has to come down
var _pitch_was := 0.0
var _zoom_min := 1.0              # the field of view of the gun that was zoomed last
var _mouse_set := -1.0            # look speeds: what this wrote last, and the player's own
var _mouse_own := 0.0
var _stick_set := Vector2(-1, -1)
var _stick_own := Vector2.ONE
var _ask_t := 0.0
var _looks                        # scripts/looks/weapons/weapon_view.gd
var _fired := {}                  # id -> the gun of the last shot, for who took out whom with what
var _guns := {}                   # id -> {"node", "bubble", "shade", "weapon", "first"}
const TARGET_HEAD := 0.86           # m from the middle of a target to the middle of its head
var _heads := {}                  # id -> [character, skeleton, bone]: _head_of()
var _blow := 0.0                  # s until the next blow is possible
var _strike := -1.0               # s until the one under way lands; < 0 = none
var _targets: Array = []          # {node, mat, base, side, t, speed, marks, back}
var _mark_at := -100000           # when the crosshair's hit marker was shown, and how
var _mark_col := WHITE
var _mark_big := false
var _hurt_at := -100000
var _hurt_from := Vector3.ZERO
var _hunted_at := -100000         # when somebody last hit this player, in this life
var _news := ""
var _news_at := -100000


class ZoomPre extends Node:
	## Runs just before the player's _process and takes last frame's zoom off the field of view again,
	## so the camera's own smoothing never sees it (as scripts/ultimates/ult_system.gd does).
	var mode
	func _process(_d: float) -> void:
		if mode._fov_added != 0.0 and is_instance_valid(mode.player) and mode.player.cam != null:
			mode.player.cam.fov -= mode._fov_added
			mode._fov_added = 0.0


func _init() -> void:
	mode_id = "inkshot"
	team_size = 2 if Modes.current_id() == "inkshot2" else 1
	title = Modes.display_name(Modes.current_id())
	round_time = 240.0


func _ready() -> void:
	_make_actions()
	if ResourceLoader.exists(VIEW):
		_looks = load(VIEW)
	chests = Chests.new()
	chests.mode = self
	add_child(chests)
	var pre := ZoomPre.new()
	pre.mode = self
	pre.process_priority = -100
	add_child(pre)
	_equip(Arsenal.START)
	super()
	if player != null:
		player.may_respawn = may_respawn
	if ResourceLoader.exists(MATCH_HUD) and not "--oldhud" in OS.get_cmdline_user_args():      # (the flag is for tests)
		var script = load(MATCH_HUD)
		if script != null and script.can_instantiate():
			match_hud = script.new()
			add_child(match_hud)
			match_hud.setup(self)
			_canvas.visible = false


func _exit_tree() -> void:
	if is_instance_valid(player):
		_look_speed(Vector2.ONE)


func _hud_event(what: String, data := {}) -> void:
	if match_hud != null:
		match_hud.event(what, data)


func flash(text: String, col := GOLD) -> void:
	super(text, col)
	_hud_event("notice", {"text": text, "colour": col})


## The mode's keys. Made here, before the settings learn the defaults; a key the player has already given
## to something else is left alone. (The controller's buttons come from scripts/input/pad_table.gd.)
func _make_actions() -> void:
	for act in KEYS:
		if InputMap.has_action(act):
			continue
		InputMap.add_action(act)
		var taken := []
		for row in Settings.ACTIONS:
			if row[0] != act:
				taken.append_array(Settings.slots(row[0]))
		for t in Settings.LATE_DEFAULTS[act]:
			if not t in taken:
				InputMap.action_add_event(act, Settings._event(t))


func setup() -> void:
	centre = flat_spot(ARENA * 0.8)
	for i in SPOTS:
		var ang := i * TAU / SPOTS
		var dir := Vector3(cos(ang), 0, sin(ang))
		for k in 5:
			var at := centre + dir * ARENA * (1.0 - 0.17 * k)
			if not has_ground(at, 15.0):
				continue
			var g := ground_at(at, 15.0)
			if absf(g.y - centre.y) < 14.0:
				spots.append(g + Vector3.UP)
				break
	if spots.is_empty():
		spots.append(centre + Vector3.UP)
	for r: float in HOMES:
		var n := int(r / 4.0) + 4
		for i in n:
			var ang := (i + 0.5 * r) * TAU / n
			var at: Vector3 = centre + Vector3(cos(ang), 0, sin(ang)) * r
			if not has_ground(at, 25.0):
				continue
			var g := ground_at(at, 25.0) + Vector3.UP
			if absf(g.y - centre.y) < 20.0 and player._is_free(g, []) and not player._inside_rock(g) and not player._below_surface(g):
				homes.append(g)
	if homes.is_empty():
		homes = spots.duplicate()
	print("GM inkshot arena at ", centre, " spots=", spots.size(), " homes=", homes.size())
	if is_host():
		chests.find()


## Another game's round: also another game's guns and chests.
func _fresh_start() -> void:
	super()
	holds = {}
	sides = {}
	team_scores = [0, 0]
	downs = {}
	_side_was = -2
	_equip(Arsenal.START)
	if not is_host():
		chests.clear()             # the host is asked for its own
	elif not chests.known:
		chests.find()
	else:
		chests.refill()


# ---------------------------------------------------------------- the two sides

func members(side: int) -> Array:
	return ids.filter(func(id): return sides.get(id, -1) == side)


func _seated() -> int:
	return members(0).size() + members(1).size()


func my_side() -> int:
	return int(sides.get(my_id(), -1))


func is_mate(id: int) -> bool:
	return id != my_id() and my_side() >= 0 and int(sides.get(id, -1)) == my_side()


func watching() -> bool:
	return int(sides.get(my_id(), 0)) < 0


func solo() -> bool:
	return _seated() < 2 and phase != "over"


func goal() -> int:
	return SOLO_GOAL if _solo_round else (GOAL if team_size == 1 else TEAM_GOAL)


func side_name(side: int) -> String:
	if side < 0:
		return ""
	var who := members(side)
	if team_size == 1:
		return name_of(who[0]).to_upper() if not who.is_empty() else ""
	return Schemes.word(side, my_side())


## What it counts when this player takes somebody out: double for one alone against two.
func worth(id: int) -> int:
	var side := int(sides.get(id, -1))
	return 2 if side >= 0 and members(side).size() == 1 and members(1 - side).size() == 2 else 1


func points_left(id: int) -> int:
	return Arsenal.HEALTH - int(marks.get(id, 0))


func shade_of(id: int) -> Color:
	var side := int(sides.get(id, 0))
	return Schemes.side(side, my_side()) if side >= 0 else WATCHER


## Host, every tick: newcomers and watchers get a place when one is free.
func seat() -> void:
	for id in sides.keys():
		if not ids.has(id):
			sides.erase(id)
	# in a 1v1 somebody new may not take over the score of the one who left
	var open := phase in ["wait", "count"] or (phase == "play" and (team_size > 1 or _solo_round))
	for id in ids:
		if int(sides.get(id, -1)) >= 0:
			continue
		var a := members(0).size()
		var b := members(1).size()
		sides[id] = -1 if not open or a + b >= team_size * 2 else (0 if a <= b else 1)


## Host, at the start: nobody plays against an empty side, and nobody two against none.
func _even_out() -> void:
	for side in 2:
		while members(side).size() > members(1 - side).size() + 1:
			sides[members(side).back()] = 1 - side


## Host, while waiting: to the other side, in exchange for somebody there when it is full. A watcher gets
## the place of the last player.
func move_player(id: int) -> bool:
	if not is_host() or phase != "wait" or not sides.has(id):
		return false
	var side: int = sides[id]
	if side < 0:
		var seated := members(0) + members(1)
		seated.sort()
		if seated.size() < 2:
			return false
		var last: int = seated.back()
		sides[id] = sides[last]
		sides[last] = -1
	else:
		var there := members(1 - side)
		if there.size() >= team_size:
			sides[there[mini(members(side).find(id), there.size() - 1)]] = side
		sides[id] = 1 - side
	_tell()
	return true


## The side that won: the one that is left, or the one with more points. -1 = a draw.
func winner_side() -> int:
	for side in 2:
		if members(1 - side).is_empty() and not members(side).is_empty():
			return side
	if team_scores[0] == team_scores[1]:
		return -1
	return 0 if team_scores[0] > team_scores[1] else 1


func winner_text() -> String:
	if _solo_round:
		return "PRACTICE OVER"
	var w := winner_side()
	if w < 0:
		return "A DRAW"
	return side_name(w) + (" WINS" if team_size == 1 else " TEAM WINS")


func _score_log() -> String:
	return "%d-%d sides=%s " % [team_scores[0], team_scores[1], str(sides)] + super()


## A watcher has no body and no say: the player's own body rides along with somebody who plays.
func _keep_watch() -> void:
	var side := int(sides.get(my_id(), -2))
	if watching() != _on_watch:
		_on_watch = watching()
		player.end_abilities()
		player.set_physics_process(not _on_watch)
		if player.character != null and is_instance_valid(player.character):
			player.character.visible = not _on_watch
		if player.view != null and player.view.arms != null:
			player.view.arms.visible = player.view.on and not _on_watch
		if _on_watch:
			flash("THE MATCH IS FULL: YOU WATCH UNTIL A PLACE IS FREE", PAPER)
	if phase == "play" and _side_was == -1 and side >= 0:
		_equip(Arsenal.START)
		_stand(_best_spot())
	_side_was = side
	if not _on_watch:
		return
	var who := members(0) + members(1)
	if who.is_empty():
		return
	var i := who.find(watched)
	if i < 0 or Input.is_action_just_pressed("shoot"):
		i = (i + 1) % who.size()
	watched = who[i]
	player.velocity = Vector3.ZERO
	if body_of(watched) != null:
		player.global_position = body_of(watched).visual_position()


## Watchers are out of sight. A team mate's name shows through walls, an enemy's does not in 2v2.
func _dress(delta: float) -> void:
	for id in ids:
		var b = body_of(id)
		if id == my_id() or b == null:
			continue
		if int(sides.get(id, 0)) < 0:
			b.visible = false
			_hidden[id] = true
		elif _hidden.has(id):
			_hidden.erase(id)
			b.visible = true
	if _on_watch and player.view != null and player.view.arms != null:
		player.view.arms.visible = false
	_tag_t -= delta
	var net = _net()
	if _tag_t > 0.0 or net == null:
		return
	_tag_t = 0.25
	for id in ids:
		if not net.peers.has(id) or net.peers[id]["puppet"].tag == null:
			continue
		var tag: Label3D = net.peers[id]["puppet"].tag
		tag.modulate = shade_of(id).lightened(0.25)
		tag.no_depth_test = team_size == 1 or is_mate(id) or watching()


# ---------------------------------------------------------------- the round

func on_phase(now: String, old: String) -> void:
	if is_host() and now in ["count", "play"]:
		_even_out()
	match now:
		"count":
			if old == "play":
				_hud_event("round_end", {"no": round_no})
			if is_host():
				team_scores = [0, 0]
				downs = {}
			holds = {}
			_equip(Arsenal.START)
			chests.refill()
			if not watching():
				# the two sides face each other, mates side by side
				var side := maxi(my_side(), 0)
				var slot := maxi(members(side).find(my_id()), 0)
				_stand(spots[(side * spots.size() / 2 + slot) % spots.size()])
		"play":
			marks = {}
			safe = {}
			_solo_round = _seated() < 2
			if old != "count" and not watching():
				_equip(Arsenal.START)
				_stand(_best_spot())          # joined in the middle of a round
			_hud_event("round_start", {"no": round_no})
		"wait", "over":
			marks = {}
			safe = {}
	if now == "over":
		var w := winner_side()
		_hud_event("match_end", {"no": round_no, "winner_side": w, "won": w >= 0 and w == my_side(), "draw": w < 0,
			"left": not _solo_round and (members(0).is_empty() or members(1).is_empty())})
	_hunted_at = -100000
	_show_targets(now == "play" and is_host() and _solo_round)


func _stand(at: Vector3) -> void:
	var d := centre - at
	place(at, atan2(-d.x, -d.z) if Vector2(d.x, d.z).length() > 1.0 else 0.0)


## Where to come back: out of the enemies' sight, near enough to be back in it in a few seconds, and the
## nearer to a team mate the better.
func _best_spot() -> Vector3:
	var others: Array = []
	var mates: Array = []
	for id in ids:
		var b = body_of(id)
		if id == my_id() or b == null or int(sides.get(id, 0)) < 0:
			continue
		if is_mate(id):
			mates.append(b.global_position)
		else:
			others.append(b.global_position)
	if others.is_empty():
		return spots.pick_random()
	var best: Vector3 = homes[0]
	var best_v := -1e9
	for s in homes:
		var at: Vector3 = s
		var near := 1e9
		var seen := false
		for o in others:
			var there: Vector3 = o
			near = minf(near, there.distance_to(at))
			seen = seen or player.ray(there + Vector3.UP * 0.6, at + Vector3.UP * 0.6).is_empty()
		var v := randf() * 10.0 - absf(near - HOME_AWAY)
		if near < 20.0:
			v -= 60.0
		if seen:
			v -= 25.0
		for m in mates:
			var mate: Vector3 = m
			v -= minf(mate.distance_to(at), 60.0) * 0.6
		if v > best_v:
			best_v = v
			best = at
	return best


func respawn_spot() -> Dictionary:
	if not is_setup or spots.is_empty():
		return {}
	var at := _best_spot()
	var d := centre - at
	return {"position": at, "yaw": atan2(-d.x, -d.z)}


## player.gd asks before it respawns on the player's own wish (never for a fall).
func may_respawn() -> bool:
	if phase == "count" or watching():
		return false
	if phase == "play" and Time.get_ticks_msec() - _hunted_at < HUNTED * 1000.0:
		flash("NO RESPAWN IN A FIGHT", PAPER)
		return false
	return true


func limit_reached() -> bool:
	return maxi(team_scores[0], team_scores[1]) >= goal()


func host_tick(delta: float) -> void:
	# practice ends when somebody joins, a real round when one side is empty
	if _solo_round and _seated() > 1 or not _solo_round and (members(0).is_empty() or members(1).is_empty()):
		time_left = 0.0
		return
	for id in ids:
		if not marks.has(id):
			marks[id] = 0
			if round_time - time_left > 1.0:
				safe[id] = PROTECT         # came in the middle of the round
		safe[id] = maxf(0.0, float(safe.get(id, 0.0)) - delta)


func on_claim(from: int, what: String, a: Array) -> void:
	match what:
		"chest":
			if phase in ["wait", "play"] and a.size() == 1 and a[0] is int:
				_open_chest(from, a[0])
		"drop":
			if a.size() == 1 and a[0] is String and holds.get(from, "") == a[0]:
				holds[from] = Arsenal.START
		"fired":
			if phase == "play":
				safe[from] = 0.0
		"hit":
			if phase == "play":
				_count_hits(from, a)


func _open_chest(from: int, i: int) -> void:
	var b = body_of(from)
	if b == null or int(sides.get(from, -1)) < 0 or not chests.is_full(i) or b.global_position.distance_to(chests.items[i]["at"]) > 25.0:
		return
	var loot: Array = Arsenal.loot(chests.items[i]["tier"], chests.items[i]["gun"])
	event("got", [from, i, loot[0], loot[1], loot[2]])


func _count_hits(from: int, a: Array) -> void:
	if a.size() != 4 or not (a[0] is int) or not (a[1] is int) or not (Arsenal.has(a[2]) or a[2] is String and a[2] == Arsenal.MELEE) or not (a[3] is Array):
		return
	var n: int = a[0]
	var side := int(sides.get(from, -1))
	if a[1] != round_no or n <= int(_last_shot.get(from, 0)) or side < 0:
		return
	_last_shot[from] = n
	safe[from] = 0.0
	var gun: String = a[2]
	var left: int = Arsenal.LIST[gun]["pellets"] if gun != Arsenal.MELEE else 1
	var shooter = body_of(from)
	var at: Vector3 = shooter.global_position if shooter != null else centre
	var any_out := false
	for h in a[3]:
		if not (h is Array) or h.size() != 4 or not (h[0] is int) or not (h[1] is int) or not (h[2] is float) or not (h[3] is bool):
			return
		var victim: int = h[0]
		if h[1] < 1 or h[1] > left or victim == from or not ids.has(victim):
			return
		left -= h[1]
		if int(sides.get(victim, -1)) != 1 - side or float(safe.get(victim, 0.0)) > 0.0:
			continue                       # a team mate, a watcher, or protected
		var hurt := Arsenal.points(gun, h[1], h[2], h[3])
		var m := int(marks.get(victim, 0)) + hurt
		if hurt > 0 and m < Arsenal.HEALTH:
			marks[victim] = m
			event("hit", [from, victim, m, at, hurt, 0])
		elif hurt > 0:
			marks[victim] = 0
			safe[victim] = PROTECT
			add_score(from, 1.0)
			team_scores[side] += worth(from)
			downs[victim] = int(downs.get(victim, 0)) + 1
			event("out", [from, victim, 0, at, hurt, worth(from)])
			any_out = true
	if any_out:
		_tell()


func on_event(what: String, a: Array) -> void:
	if what == "got":
		_on_got(a)
		return
	if not what in ["hit", "out"] or a.size() != 6 or not (a[0] is int) or not (a[1] is int) \
			or not (a[2] is int) or not (a[3] is Vector3) or not (a[4] is int) or not (a[5] is int):
		return
	var from: int = a[0]
	var victim: int = a[1]
	marks[victim] = a[2]
	if what == "out":
		safe[victim] = PROTECT
		holds[victim] = Arsenal.START
		print("GM inkshot out ", name_of(from), " -> ", name_of(victim))
		_hud_event("out", {"from": from, "victim": victim, "from_side": int(sides.get(from, -1)),
			"victim_side": int(sides.get(victim, -1)), "worth": a[5], "mine": from == my_id(), "me": victim == my_id(),
			"gun": _fired.get(from, holding(from))})
		if is_mate(victim):
			_hud_event("mate_down", {"who": victim, "from": from})
	if victim == my_id():
		_hurt_at = Time.get_ticks_msec()
		_hurt_from = a[3]
		_hunted_at = _hurt_at
		_rumble(0.5, 0.7, 0.18)
		_sound("wpn_hurt")
		_hud_event("hurt", {"from": from, "at": _hurt_from, "points": a[4], "left": 0 if what == "out" else points_left(victim)})
		if what == "out":
			_hunted_at = -100000
			super.flash("OUT: %s GOT YOU" % name_of(from).to_upper(), RED)
			_equip(Arsenal.START)
			_stand(_best_spot())
	elif from == my_id():
		if what == "out":
			super.flash("%s IS OUT  +%d" % [name_of(victim).to_upper(), a[5]], Color(0.6, 1.0, 0.6))
			_hit_mark(GOLD, true)
			_sound("wpn_elim")
			give_ult(8.0)
		else:
			give_ult(float(a[4]))


## The host gave somebody a chest.
func _on_got(a: Array) -> void:
	if a.size() != 5 or not (a[0] is int) or not (a[1] is int) or not Arsenal.has(a[2]) or not (a[3] is int) or not (a[4] is float):
		return
	var who: int = a[0]
	var i: int = a[1]
	var gun: String = a[2]
	holds[who] = gun
	if i >= 0 and i < chests.items.size():
		var at: Vector3 = chests.items[i]["at"]
		chests.take(i, a[4])
		_sound("chest_open", null if who == my_id() else at)
		var tier := int(chests.items[i]["tier"])
		if is_mate(who) or (tier > 1 and who != my_id()):
			_tell_news("%s %s TOOK A %s" % ["TEAM MATE" if is_mate(who) else "ENEMY", name_of(who).to_upper(), Arsenal.LIST[gun]["name"]])
		_hud_event("chest_taken", {"who": who, "side": int(sides.get(who, -1)), "mine": who == my_id(), "mate": is_mate(who),
			"gun": gun, "tier": tier, "at": at, "shots": int(Arsenal.LIST[gun]["mag"]) + maxi(int(Arsenal.LIST[gun]["reserve"]), 0) * clampi(a[3], 1, 5)})
	print("GM inkshot chest ", i, " -> ", name_of(who), " ", gun)
	if who == my_id():
		_equip(gun, clampi(a[3], 1, 5))
		_sound("wpn_%s_equip" % gun)
		_rumble(0.3, 0.2, 0.1)
		_tell_news("%s  %d SHOTS" % [Arsenal.LIST[gun]["name"], ammo + reserve])


## A better chest is full again (chests.gd).
func better_chest_back(i: int) -> void:
	_hud_event("chest_ready", {"index": i, "at": chests.items[i]["at"]})
	_tell_news("A %s IS BACK UP HIGH" % Arsenal.LIST[chests.items[i]["gun"]]["name"])
	_sound("chest_open", null, -8.0, 1.4)


func _tell_news(text: String) -> void:
	_news = text
	_news_at = Time.get_ticks_msec()


func pack_extra() -> Array:
	var m := []
	var s := []
	var h := []
	for id in ids:
		m.append(int(marks.get(id, 0)))
		s.append(float(safe.get(id, 0.0)))
		h.append(holding(id))
	return [m, s, h, chests.pack(), ids.map(func(id): return int(sides.get(id, -1))), team_scores,
		ids.map(func(id): return int(downs.get(id, 0)))]


func unpack_extra(a: Array) -> void:
	if a.size() != 7:
		return
	for part in a:
		if not (part is Array):
			return
	for k in [0, 1, 2, 4, 6]:
		if a[k].size() != ids.size():
			return
	if a[5].size() != 2:
		return
	team_scores = [int(a[5][0]), int(a[5][1])]
	sides = {}
	downs = {}
	for i in ids.size():
		marks[ids[i]] = int(a[0][i])
		safe[ids[i]] = float(a[1][i])
		sides[ids[i]] = clampi(int(a[4][i]), -1, 1)
		downs[ids[i]] = int(a[6][i])
		if Arsenal.has(a[2][i]):
			holds[ids[i]] = a[2][i]
	chests.unpack(a[3])


# ---------------------------------------------------------------- the gun in hand

## What a player holds. The player's own gun is known here first, the others' from the host.
func holding(id: int) -> String:
	return weapon if id == my_id() else String(holds.get(id, Arsenal.START))


func mag() -> int:
	return Arsenal.LIST[weapon]["mag"]


func reload_progress() -> float:
	return 1.0 - _reload / float(Arsenal.LIST[weapon]["reload"]) if _reload > 0.0 else -1.0


func zoom_progress() -> float:
	return _zoom


## How wide the next shot may go, in degrees from the crosshair.
func spread_now() -> float:
	var w: Dictionary = Arsenal.LIST[weapon]
	return (float(w["spread"]) + _bloom) * (1.0 - _zoom if float(w["zoom"]) < 1.0 else 1.0)


## A fresh gun, full.
func _equip(id: String, times := 1) -> void:
	var w: Dictionary = Arsenal.LIST[id]
	weapon = id
	holds[my_id()] = id
	ammo = w["mag"]
	reserve = int(w["reserve"]) * times if int(w["reserve"]) >= 0 else -1
	_cool = 0.2
	_reload = 0.0
	_bloom = 0.0
	_zoom_on = false


func local_tick(delta: float) -> void:
	_keep_watch()
	_move_keys()
	title = "TARGET PRACTICE" if solo() else Modes.display_name(Modes.current_id())
	if phase == "wait":
		_write_rules()
	if not is_host():
		for id in safe:
			safe[id] = maxf(0.0, float(safe[id]) - delta)
		_ask_t -= delta
		if not chests.known and _ask_t <= 0.0:
			_ask_t = 1.0
			link.send("where", [])
	_move_targets(delta)
	chests.tick(delta)
	var w: Dictionary = Arsenal.LIST[weapon]
	_cool -= delta
	_blow -= delta
	if _strike >= 0.0:
		_strike -= delta
		if _strike < 0.0:
			_land_blow()
	_quiet += delta
	_bloom = maxf(0.0, _bloom - Arsenal.BLOOM_FADE * delta)
	var may := phase in ["wait", "play"] and not _on_watch
	if _reload > 0.0:
		_reload -= delta
		if _reload <= 0.0:
			var n: int = int(w["mag"]) - ammo
			if reserve >= 0:
				n = mini(n, reserve)
				reserve -= n
			ammo += n
	elif ammo <= 0 and reserve == 0:
		if _cool <= 0.0:
			claim("drop", [weapon])           # empty: back to the sidearm
			_equip(Arsenal.START)
			_sound("wpn_%s_equip" % weapon)
			return
	elif ammo <= 0:
		reload()
	elif reserve < 0 and ammo < int(w["mag"]) and _quiet > QUIET:
		ammo = w["mag"]
	if not may:
		return
	if Input.is_action_just_pressed("melee"):
		melee()
	if Input.is_action_just_pressed("reload"):
		reload()
	if Input.is_action_just_pressed("shoot"):
		if ammo <= 0:
			_sound("wpn_dry")
		else:
			_reload = 0.0                     # a new pull on the trigger breaks off a reload
	if Input.is_action_pressed("shoot") and _cool <= 0.0 and _reload <= 0.0 and ammo > 0 and not _guard_up():
		fire()


## A blow: pulls the player onto somebody near in front, and lands a moment later. (Also called by tools/mode_bot.gd.)
func melee() -> void:
	if _blow > 0.0 or _guard_up():
		return
	_blow = Arsenal.BLOW["gap"]
	_strike = Arsenal.BLOW["strike"]
	_reload = 0.0
	_cool = maxf(_cool, 0.3)
	if phase == "play" and float(safe.get(my_id(), 0.0)) > 0.0:
		safe[my_id()] = 0.0
		claim("fired")
	_show_blow(my_id())
	link.send("bash", [])
	_rumble(0.2, 0.4, 0.1)
	var near := _in_front(Arsenal.BLOW["lunge"], 0.80)
	if near.is_empty():
		return
	var to: Vector3 = near["at"] - player.global_position
	if to.length() > 1.6:
		var speed := clampf((to.length() - 1.2) / float(Arsenal.BLOW["strike"]), 14.0, 46.0)
		player.velocity = to.normalized() * maxf(speed, player.velocity.dot(to.normalized()))


## The nearest enemy or target within `reach` m whose direction is `cosine` or closer to the crosshair, with nothing
## solid in between: {"kind", "who", "at", "far"}; {} = nobody.
func _in_front(reach: float, cosine: float) -> Dictionary:
	var out := {}
	var from: Vector3 = player.global_position
	var dir: Vector3 = player.cam_forward()
	var all: Array = []
	for id in ids:
		var b = body_of(id)
		if id != my_id() and b != null and not is_mate(id) and int(sides.get(id, 0)) >= 0:
			all.append([BODY, id, b.visual_position()])
	for i in _targets.size():
		if _targets[i]["node"].visible:
			all.append([TARGET, i, _targets[i]["node"].global_position])
	for e in all:
		var to: Vector3 = e[2] - from
		var far := to.length()
		if far > reach or (far > 1.3 and to.normalized().dot(dir) < cosine) or (not out.is_empty() and far >= out["far"]):
			continue
		if _solid(from, e[2]).is_empty():
			out = {"kind": e[0], "who": e[1], "at": e[2], "far": far}
	return out


func _land_blow() -> void:
	if not phase in ["wait", "play"] or _on_watch:
		return
	var hit := _in_front(Arsenal.BLOW["reach"], 0.35)
	var points := int(Arsenal.BLOW["hurt"])
	if hit.is_empty():
		var wall: Dictionary = player.ray(player.global_position, player.global_position + player.cam_forward() * float(Arsenal.BLOW["reach"]))
		if not wall.is_empty() and wall["collider"].is_in_group("structure"):
			ShotCover.wear(wall["collider"], wall["position"], points * 3, player)
			_sound("wpn_melee_hit", wall["position"])
		return
	_sound("wpn_melee_hit", hit["at"])
	_rumble(0.5, 0.8, 0.12)
	if player.velocity.length() > 20.0:
		player.velocity *= 0.45              # he stops on the one he hit, instead of flying through
	if hit["kind"] == TARGET:
		_hit_target(hit["who"], points)
		return
	var who: int = hit["who"]
	var covered := float(safe.get(who, 0.0)) > 0.0
	_hud_event("hit", {"victim": who, "points": points, "protected": covered, "head": false})
	if covered:
		_hit_mark(Color(0.7, 0.7, 0.75), false)
	else:
		_hit_felt(points)
	if phase == "play":
		shot_no += 1
		_fired[my_id()] = Arsenal.MELEE
		claim("hit", [shot_no, round_no, Arsenal.MELEE, [[who, 1, float(hit["far"]), false]]])


func _show_blow(id: int) -> void:
	_fired[id] = Arsenal.MELEE               # (until the next shot: for the line that says who took whom out)
	_sound("wpn_melee", null if id == my_id() else _place_of(id))
	if _guns.has(id) and _guns[id]["node"].has_method("bash"):
		_guns[id]["node"].bash()


## The host's number keys while waiting: player 1 to 8 in the list to the other side.
func _move_keys() -> void:
	var down := -1
	for k in 8:
		if Input.is_physical_key_pressed(KEY_1 + k):
			down = k
	if down >= 0 and not _key_was and phase == "wait" and is_host() and ids.size() > 1 and down < ids.size() and not _menu_open():
		move_player(ids[down])
	_key_was = down >= 0


func _menu_open() -> bool:
	return Input.mouse_mode == Input.MOUSE_MODE_VISIBLE and not get_tree().current_scene.get("dev")


## Fills up the magazine, also a half empty one.
func reload() -> void:
	var w: Dictionary = Arsenal.LIST[weapon]
	if _reload > 0.0 or ammo >= int(w["mag"]) or reserve == 0:
		return
	_reload = w["reload"]
	_sound("wpn_%s_reload" % weapon)
	_show_reload(my_id())
	link.send("reload", [])


func _show_reload(id: int) -> void:
	if _guns.has(id) and _guns[id]["node"].has_method("reload"):
		_guns[id]["node"].reload(float(Arsenal.LIST[_guns[id]["weapon"]]["reload"]))


func _guard_up() -> bool:
	return player.ult != null and player.ult.ult != null and player.ult.ult.get("guarding") == true


## One shot along the crosshair. (Also called by tools/mode_bot.gd.)
func fire() -> void:
	var w: Dictionary = Arsenal.LIST[weapon]
	shot_no += 1
	ammo -= 1
	var low := maxi(int(w["mag"]) / 4, 1)
	if ammo == low:
		_hud_event("low_ammo", {"left": ammo, "mag": int(w["mag"]), "reserve": reserve})
	_cool = float(w["gap"]) + clampf(_cool, -0.016, 0.0)      # the rate does not depend on the tick
	_quiet = 0.0
	if phase == "play" and float(safe.get(my_id(), 0.0)) > 0.0:
		safe[my_id()] = 0.0
		claim("fired")
	var from := _muzzle()
	var ahead: Vector3 = player.cam_forward()
	var wide := spread_now()
	_bloom = minf(_bloom + float(w["bloom"]), float(w["bloom_max"]))
	var lines: Array = []          # end, normal, kind of every pellet
	var bodies := {}               # player -> [pellets, metres]
	var targets := {}              # target -> the same
	var pieces := {}               # built piece -> [pellets, metres, where]
	var pellets: int = w["pellets"]
	for i in pellets:
		var res := _trace(from, _stray(ahead, wide, i, pellets), float(w["reach"]))
		var at: Vector3 = res["at"]
		var kind: int = res["kind"]
		lines.append_array([at, res["normal"], kind])
		var into := {}
		var key = null
		match kind:
			ROCK, ICE:
				into = pieces
				key = res["node"]
			BODY:
				into = bodies
				key = res["who"]
			TARGET:
				into = targets
				key = res["who"]
			_:
				continue
		if not into.has(key):
			into[key] = [0, from.distance_to(at), at, false]
		into[key][0] += 1
		if res.get("head", false) and pellets == 1:
			into[key][3] = true
	_draw_shot(my_id(), weapon, from, lines)
	link.send("shot", [weapon, lines])
	_rumble(0.25, 0.3 if float(w["kick"]) > 1.0 else 0.0, 0.06)
	for s in pieces:
		# once for all pellets of a blast: a full one does its 4 points, not 4 for every pellet
		ShotCover.wear(s, pieces[s][2], Arsenal.points(weapon, pieces[s][0], pieces[s][1]), player)
	var hits: Array = []
	for who in bodies:
		var head: bool = bodies[who][3]
		var took := Arsenal.points(weapon, bodies[who][0], bodies[who][1], head)
		hits.append([who, bodies[who][0], bodies[who][1], head])
		_hud_event("hit", {"victim": who, "points": took, "protected": float(safe.get(who, 0.0)) > 0.0, "head": head})
		if float(safe.get(who, 0.0)) > 0.0:
			_hit_mark(Color(0.7, 0.7, 0.75), false)
		else:
			_hit_felt(took, head)
	if phase == "play" and not hits.is_empty():
		claim("hit", [shot_no, round_no, weapon, hits])
	for i in targets:
		_hit_target(i, Arsenal.points(weapon, targets[i][0], targets[i][1], targets[i][3]), targets[i][3])
	# the view jumps after the shot, never before it
	var up: float = minf(player.pitch + deg_to_rad(float(w["kick"])), 1.3) - player.pitch
	player.pitch += up
	_recoil += up
	_pitch_was = player.pitch


func _hit_felt(points: int, head := false) -> void:
	_hit_mark(WHITE, false)
	_sound("wpn_hit_heavy" if points >= 3 or head else "wpn_hit")


## The direction of pellet `i` of `n` inside a cone of `wide` degrees. Several are laid out in an even
## sunflower pattern, turned at random: a blast is never all on one side.
func _stray(ahead: Vector3, wide: float, i: int, n: int) -> Vector3:
	if wide <= 0.0:
		return ahead
	var side := _up_for(ahead).cross(ahead).normalized()
	var up := ahead.cross(side)
	var ang := randf() * TAU
	var r := sqrt(randf())
	if n > 1:
		ang = i * 2.39996 + randf() * 0.5
		r = sqrt((i + randf()) / n)
	r *= tan(deg_to_rad(wide))
	return (ahead + side * cos(ang) * r + up * sin(ang) * r).normalized()


## Where the shot starts: the tip of the gun, or the body when something solid is in between
## (the gun is through a wall).
func _muzzle() -> Vector3:
	var body: Vector3 = player.global_position + Vector3.UP * 0.5
	var tip: Vector3 = body + player.cam_forward() * 0.5
	if _guns.has(my_id()):
		tip = _tip_of(my_id())
	if tip.distance_to(body) > 2.5 or not _solid(body, tip).is_empty():
		return body
	return tip


func _tip_of(id: int) -> Vector3:
	var node: Node3D = _guns[id]["node"]
	var muzzle = node.get("muzzle")
	return muzzle.global_position if muzzle != null else node.global_position


func _trace(from: Vector3, dir_eye: Vector3, reach: float) -> Dictionary:
	# as player.gd aim_ray(): level with the player, so nothing between camera and player is aimed at
	var eye: Vector3 = player.cam.global_position + player.cam_forward() * player.arm.get_hit_length()
	var seen := _first(eye, eye + dir_eye * reach)
	var aim: Vector3 = seen["at"]
	var dir := (aim - from).normalized()
	if aim.distance_to(from) < 0.3 or dir.dot(dir_eye) < 0.2:
		dir = dir_eye         # the crosshair is on something at arm's length, beside or behind the gun
		aim = from + dir_eye * 1.5
	return _first(from, aim + dir * 0.7 if seen["kind"] != NOTHING else aim)


## The first solid thing between two points. The player's own cover may let the player's own shots
## through (shot_cover.gd).
func _solid(a: Vector3, b: Vector3) -> Dictionary:
	var skip: Array = []
	for i in 12:
		var hit: Dictionary = player.ray(a, b, skip)
		if hit.is_empty() or not hit["collider"].is_in_group("structure") or not ShotCover.lets_through(hit["collider"], player):
			return hit
		skip.append(hit["rid"])
	return {}


## The first thing on the line from `a` to `b` that stops a shot.
func _first(a: Vector3, b: Vector3) -> Dictionary:
	var dir := (b - a).normalized()
	var far := a.distance_to(b)
	var out := {"at": b, "normal": -dir, "kind": NOTHING, "who": 0, "node": null}
	var hit := _solid(a, b)
	if not hit.is_empty():
		var at: Vector3 = hit["position"]
		far = a.distance_to(at)
		out["at"] = at
		out["normal"] = hit["normal"]
		out["kind"] = GROUND
		var c = hit["collider"]
		if c != null and c.is_in_group("structure"):
			out["node"] = c
			if c.element == "earth":
				out["kind"] = ROCK
			elif c.element == "ice":
				out["kind"] = ICE
	# columns of moving air and of water
	for group in ["wind", "spout"]:
		for n in get_tree().get_nodes_in_group(group):
			if not ShotCover.stops_shots(n):
				continue
			var w: Array = n.get_meta(group)
			var foot: Vector3 = w[0]
			var top: Vector3 = w[1]
			var r: float = w[2]
			if absf((top - foot).normalized().y) < 0.9:
				continue              # the wake of a dash is wind too, but nobody can see it well enough
			if a.distance_to(Geometry3D.get_closest_point_to_segment(a, foot, top)) <= r:
				continue              # fired from inside it
			var near := Geometry3D.get_closest_points_between_segments(a, b, foot, top)
			var gap := near[0].distance_to(near[1])
			var d := a.distance_to(near[0]) - sqrt(maxf(r * r - gap * gap, 0.0))
			if gap < r and d < far:
				far = maxf(d, 0.0)
				out = {"at": a + dir * far, "normal": -dir, "kind": WIND if group == "wind" else WATER, "who": 0, "node": null}
	# the arms and the guard of an enemy's water ultimate, the flames of a fire one
	for id in ids:
		if id == my_id() or is_mate(id) or int(sides.get(id, 0)) < 0:
			continue
		var b2 = body_of(id)
		var mirror = b2.get_node_or_null("UltMirror") if b2 != null else null
		var u = mirror.get("ult") if mirror != null else null
		if u == null or not u.has_method("blocks") or not u.blocks(a, a + dir * far):
			continue
		var lo := 0.0
		for k in 7:
			var mid := (lo + far) * 0.5
			if u.blocks(a, a + dir * mid):
				far = mid
			else:
				lo = mid
		out = {"at": a + dir * far, "normal": -dir, "kind": FIRE if b2.el_name == "fire" else WATER, "who": 0, "node": null}
	# players, and the targets when alone
	var reach := HIT_R
	if Settings.pad_mode:
		reach = float(HIT_R_PAD.get(String(Settings.val("pad_assist")), HIT_R))
	for id in ids:
		var b3 = body_of(id)
		if id == my_id() or b3 == null or is_mate(id) or int(sides.get(id, 0)) < 0:
			continue                      # shots pass through team mates
		var d2 := _meets(a, b, b3.visual_position(), reach)
		if d2 >= 0.0 and d2 < far:
			far = d2
			out = {"at": a + dir * far, "normal": -dir, "kind": BODY, "who": id, "node": null}
		var d4 := _meets_head(a, b, _head_of(id, b3))
		if d4 >= 0.0 and (d4 < far or out["who"] == id and out["kind"] == BODY and d4 < far + HEAD_R * 2.0):
			far = d4
			out = {"at": a + dir * far, "normal": -dir, "kind": BODY, "who": id, "node": null, "head": true}
	for i in _targets.size():
		if not _targets[i]["node"].visible:
			continue
		var d3 := _meets(a, b, _targets[i]["node"].global_position, reach)
		if d3 >= 0.0 and d3 < far:
			far = d3
			out = {"at": a + dir * far, "normal": -dir, "kind": TARGET, "who": i, "node": null}
		var d5 := _meets_head(a, b, _targets[i]["node"].global_position + Vector3.UP * TARGET_HEAD)
		if d5 >= 0.0 and (d5 < far or out["kind"] == TARGET and out["who"] == i and d5 < far + HEAD_R * 2.0):
			far = d5
			out = {"at": a + dir * far, "normal": -dir, "kind": TARGET, "who": i, "node": null, "head": true}
	return out


## Where the middle of a player's head is, as it is drawn: a leaning or sliding hero has it elsewhere than
## a standing one. All heroes and skins have a bone "head", with the head about 0.11 m above it.
func _head_of(id: int, body) -> Vector3:
	var who = body.get("character")
	if _heads.get(id, [null])[0] != who:
		var skel: Skeleton3D = null
		if who != null:
			for n in who.find_children("*", "Skeleton3D", true, false):
				if n.find_bone("head") >= 0:
					skel = n
					break
		_heads[id] = [who, skel, skel.find_bone("head") if skel != null else -1]
	var h: Array = _heads[id]
	var mid: Vector3 = body.visual_position()
	if h[1] != null and is_instance_valid(h[1]):
		var at: Transform3D = h[1].get_global_transform_interpolated() * h[1].get_bone_global_pose(h[2])
		var p := at.origin + at.basis.y.normalized() * 0.11
		if p.is_finite() and p.distance_to(mid) < 1.6:
			return p
	return mid + Vector3.UP * 0.72


## As _meets(), for a head.
func _meets_head(a: Vector3, b: Vector3, head: Vector3) -> float:
	var p := Geometry3D.get_closest_point_to_segment(head, a, b)
	return maxf(a.distance_to(p) - HEAD_R, 0.0) if p.distance_to(head) <= HEAD_R else -1.0


## How far along a -> b the line meets a body standing at `at`; -1 when it passes by.
func _meets(a: Vector3, b: Vector3, at: Vector3, reach: float) -> float:
	var p := Geometry3D.get_closest_points_between_segments(a, b, at - Vector3.UP * HALF_LINE, at + Vector3.UP * HALF_LINE)
	if p[0].distance_to(p[1]) > reach:
		return -1.0
	return maxf(a.distance_to(p[0]) - 0.35, 0.0)



func on_msg(from: int, what: String, a: Array) -> void:
	match what:
		"where":
			if is_host() and chests.known:
				link.send("chests", chests.where())
		"chests":
			if from == 1 and not is_host():
				chests.unpack_where(a)
		"bash":
			_show_blow(from)
		"reload":
			_show_reload(from)
			_sound("wpn_%s_reload" % holding(from), _place_of(from), -4.0)
		"shot":
			if a.size() != 2 or not Arsenal.has(a[0]) or not (a[1] is Array) or body_of(from) == null:
				return
			var lines: Array = a[1]
			if lines.size() != int(Arsenal.LIST[a[0]]["pellets"]) * 3:
				return
			for i in range(0, lines.size(), 3):
				if not (lines[i] is Vector3) or not (lines[i + 1] is Vector3) or not (lines[i + 2] is int) \
						or not lines[i].is_finite() or not lines[i + 1].is_finite():
					return
			_draw_shot(from, a[0], _tip_of(from) if _guns.has(from) else _place_of(from), lines)


func _place_of(id: int) -> Vector3:
	var b = body_of(id)
	return b.visual_position() + Vector3.UP * 0.5 if b != null else centre


# ---------------------------------------------------------------- what a shot looks and sounds like

func _audio() -> Node:
	var scene := get_tree().current_scene
	return scene.get_node_or_null("Audio") if scene != null else null


func _sound(what: String, at = null, gain := 0.0, pitch := 1.0) -> void:
	var audio = _audio()
	if audio != null:
		audio.play(what, at, gain, pitch)


func _rumble(weak: float, strong: float, seconds: float) -> void:
	var scene := get_tree().current_scene
	var pad = scene.get_node_or_null("Pad") if scene != null else null
	if pad != null:
		pad.rumble(weak, strong, seconds)


func _hit_mark(c: Color, big: bool) -> void:
	_mark_at = Time.get_ticks_msec()
	_mark_col = c
	_mark_big = big


func _up_for(dir: Vector3) -> Vector3:
	return Vector3.RIGHT if absf(dir.y) > 0.95 else Vector3.UP


## `lines`: end, normal and kind of every pellet.
func _draw_shot(who: int, gun: String, from: Vector3, lines: Array) -> void:
	_fired[who] = gun
	var first: Vector3 = lines[0]
	# the shooter's arm and eyes go to the spot (scripts/characters/aim.gd); here for the player's own
	# shots and everybody else's alike
	var shooter = body_of(who)
	if shooter != null and shooter.character != null and is_instance_valid(shooter.character) and shooter.character.has_method("aim_at"):
		shooter.character.aim_at(first)
	if _guns.has(who) and _guns[who]["weapon"] == gun and _guns[who]["node"].has_method("fire"):
		_guns[who]["node"].fire()
	if who == my_id():
		_sound("wpn_%s_fire" % gun)
	else:
		var ear: Vector3 = player.cam.global_position
		_sound(("wpn_%s_fire_far" if from.distance_to(ear) > FAR_SOUND else "wpn_%s_fire") % gun, from)
		# one that went past the player's head
		var by := Geometry3D.get_closest_point_to_segment(ear, from, first)
		if by.distance_to(ear) < WHIZ and by.distance_to(from) > 4.0 and by.distance_to(first) > 1.5:
			_sound("wpn_whiz", by)
	match lines[2]:
		GROUND: _sound("earth_chip", first, -4.0, 1.3)
		ROCK: _sound("earth_chip", first, 2.0)
		ICE: _sound("ice_shatter", first, -5.0, 1.5)
		WIND, WATER: _sound("steam_hiss", first, -4.0, 1.5)
		FIRE: _sound("fire_jet_end", first, -6.0, 1.6)
	if _looks == null:
		return
	var c := shade_of(who)
	_looks.flash(self, from, (first - from).normalized(), gun, c)
	for i in range(0, lines.size(), 3):
		_looks.tracer(self, from, lines[i], gun, c)
		if lines[i + 2] != NOTHING:
			_looks.impact(self, lines[i], lines[i + 1], lines[i + 2], c)


# ---------------------------------------------------------------- the guns in everybody's hands

func _drop_gun(id: int) -> void:
	_guns[id]["node"].queue_free()
	_guns[id]["bubble"].queue_free()
	_guns.erase(id)


func _new_gun(id: int) -> Dictionary:
	var c := shade_of(id)
	var gun := holding(id)
	var node: Node3D = _looks.make(gun, c) if _looks != null else Node3D.new()
	node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(node)
	if node.has_method("equip"):
		node.equip()
	var ball := SphereMesh.new()
	ball.radius = 1.15
	ball.height = 2.3
	ball.radial_segments = 12
	ball.rings = 6
	var bubble := _mesh(ball, flat_mat(Color(c.r, c.g, c.b, 0.22)))
	add_child(bubble)
	bubble.visible = false
	return {"node": node, "bubble": bubble, "shade": c, "weapon": gun, "first": false}


func _process(delta: float) -> void:
	super(delta)
	if not is_setup or player == null or not is_instance_valid(player):
		return
	_view(delta)
	_dress(delta)
	for id in _guns.keys():
		if _guns[id]["shade"] != shade_of(id) and _guns[id]["node"].has_method("recolour"):      # another side, or other colours picked
			var c := shade_of(id)
			_guns[id]["shade"] = c
			_guns[id]["node"].recolour(c)
			_guns[id]["bubble"].material_override.albedo_color = Color(c.r, c.g, c.b, 0.22)
		if body_of(id) == null or not ids.has(id) or int(sides.get(id, 0)) < 0 or _guns[id]["shade"] != shade_of(id) or _guns[id]["weapon"] != holding(id):
			_drop_gun(id)
	for id in ids:
		var b = body_of(id)
		if b == null or int(sides.get(id, 0)) < 0:
			continue
		if not _guns.has(id):
			_guns[id] = _new_gun(id)
		var gun: Dictionary = _guns[id]
		var dir: Vector3 = b.cam_forward()
		var first: bool = id == my_id() and player.view != null and player.view.on
		if first != gun["first"]:
			gun["first"] = first
			if gun["node"].has_method("set_first_person"):
				gun["node"].set_first_person(first)
		if gun["node"].has_method("held_by"):
			gun["node"].held_by(b, dir, first, _zoom if id == my_id() else 0.0)      # (finds its place itself)
		var bubble: Node3D = gun["bubble"]
		bubble.visible = phase == "play" and not first and float(safe.get(id, 0.0)) > 0.0
		bubble.global_position = b.visual_position()


## The player's own view: the recoil comes down again, and the zoom.
func _view(delta: float) -> void:
	# what the player has already pulled down is not taken off a second time
	_recoil = maxf(0.0, _recoil + minf(player.pitch - _pitch_was, 0.0))
	var down := _recoil * (1.0 - exp(-11.0 * delta))
	player.pitch -= down
	_recoil -= down
	_pitch_was = player.pitch

	var least: float = Arsenal.LIST[weapon]["zoom"]
	if least < 1.0:
		if Input.is_action_just_pressed("zoom"):
			_zoom_on = not _zoom_on            # a tap switches it on a controller; a key is held
		_zoom_min = least
	else:
		_zoom_on = false
	var want: bool = _zoom_on if Settings.pad_mode else Input.is_action_pressed("zoom")
	want = want and least < 1.0 and phase in ["wait", "play"] and not _on_watch
	_zoom = move_toward(_zoom, 1.0 if want else 0.0, delta / ZOOM_TIME)
	# At 1.0x the picture moves under the crosshair as fast as it does without the zoom.
	var half := deg_to_rad(player.cam_fov) * 0.5
	var same := tan(half * lerpf(1.0, _zoom_min, _zoom)) / tan(half)
	_look_speed(Vector2(lerpf(1.0, float(Settings.val("zoom_sens")), _zoom), lerpf(1.0, float(Settings.val("pad_zoom_sens")), _zoom)) * same)
	if _zoom > 0.0 and player.cam != null:
		_fov_added = player.cam.fov * (_zoom_min - 1.0) * _zoom
		player.cam.fov += _fov_added


## Look speed (x: mouse, y: stick) as a share of the player's own setting. A value this did not write is a new setting.
func _look_speed(share: Vector2) -> void:
	if player.mouse_sens != _mouse_set:
		_mouse_own = player.mouse_sens
	if player.pad_sens != _stick_set:
		_stick_own = player.pad_sens
	_mouse_set = _mouse_own * share.x
	_stick_set = _stick_own * share.y
	player.mouse_sens = _mouse_set
	player.pad_sens = _stick_set


# ---------------------------------------------------------------- alone: the targets

func _mesh(m: Mesh, mat: Material) -> MeshInstance3D:
	var n := MeshInstance3D.new()
	n.mesh = m
	n.material_override = mat
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	return n


func _show_targets(yes: bool) -> void:
	if yes and _targets.is_empty():
		for i in 4:
			var root := Node3D.new()
			add_child(root)
			var mat := flat_mat(PAPER)
			var m := CapsuleMesh.new()
			m.radius = 0.4
			m.height = 1.55
			var body := _mesh(m, Style.wash_ex(Color(0.93, 0.86, 0.7), {"local": true}))
			body.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_INHERIT
			root.add_child(body)
			var ball := SphereMesh.new()
			ball.radius = HEAD_R - 0.02
			ball.height = ball.radius * 2.0
			var top := _mesh(ball, mat)
			top.position.y = TARGET_HEAD
			top.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_INHERIT
			root.add_child(top)
			var band := TorusMesh.new()
			band.inner_radius = 0.38
			band.outer_radius = 0.5
			var belt := _mesh(band, mat)
			belt.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_INHERIT
			root.add_child(belt)
			_targets.append({"node": root, "mat": mat, "base": centre, "side": Vector3.RIGHT, "t": 0.0,
				"speed": 0.9 + 0.35 * i, "hop": i % 2 == 1, "marks": 0, "back": 0.0})
	for i in _targets.size():
		_targets[i]["node"].visible = false
		_targets[i]["back"] = 0.0 if yes else INF
		if yes:
			_new_place(i)


func _new_place(i: int) -> void:
	var t: Dictionary = _targets[i]
	var ang := randf() * TAU
	t["base"] = centre + Vector3(cos(ang), 0, sin(ang)) * randf_range(6.0, ARENA * 0.7)
	t["side"] = Vector3(-sin(ang), 0, cos(ang))
	t["t"] = randf() * TAU
	t["marks"] = 0
	t["mat"].albedo_color = PAPER


func _move_targets(delta: float) -> void:
	if phase != "play" or not _solo_round:
		return
	for i in _targets.size():
		var t: Dictionary = _targets[i]
		var node: Node3D = t["node"]
		var fresh := false
		if not node.visible:
			t["back"] = float(t["back"]) - delta
			if t["back"] > 0.0:
				continue
			fresh = true
		t["t"] = float(t["t"]) + delta * float(t["speed"])
		var clock: float = t["t"]
		var at: Vector3 = t["base"] + t["side"] * sin(clock) * 7.0
		at = ground_at(at, 8.0) + Vector3.UP * (0.95 + (3.0 * absf(sin(clock * 2.0)) if t["hop"] else 0.0))
		node.global_position = at
		if fresh:
			node.visible = true
			node.reset_physics_interpolation()


func _hit_target(i: int, points: int, head := false) -> void:
	var t: Dictionary = _targets[i]
	t["marks"] = int(t["marks"]) + points
	_hud_event("hit", {"victim": 0, "points": points, "protected": false, "head": head})
	t["mat"].albedo_color = GOLD if int(t["marks"]) * 2 < Arsenal.HEALTH else RED
	if int(t["marks"]) < Arsenal.HEALTH:
		_hit_felt(points, head)
		return
	_hit_mark(GOLD, true)
	_sound("wpn_elim")
	super.flash("TARGET OUT  +1", Color(0.6, 1.0, 0.6))
	_hud_event("target_out")
	add_score(my_id(), 1.0)
	team_scores[maxi(my_side(), 0)] += 1
	t["node"].visible = false
	t["back"] = 1.0
	_new_place(i)


# ---------------------------------------------------------------- HUD

func hud_hint() -> String:
	if float(safe.get(my_id(), 0.0)) > 0.0:
		return "PROTECTED %.1f s · until you fire" % float(safe[my_id()])
	return ""


func markers() -> Array:
	var out := []
	if not phase in ["count", "play"]:
		return out
	var now := Time.get_ticks_msec()
	for i in chests.back.keys():
		if chests.back[i] < now:
			chests.back.erase(i)
		else:
			out.append([chests.items[i]["at"] + Vector3.UP * 1.2, GOLD, Arsenal.LIST[chests.items[i]["gun"]]["name"], "chest"])
	for id in ids:
		var b = body_of(id)
		if phase != "play" or id == my_id() or b == null or watching() or int(sides.get(id, 0)) < 0:
			continue
		if player.global_position.distance_to(b.global_position) > (12.0 if is_mate(id) else FAR_MARK):
			out.append([b.global_position + Vector3.UP * 2.0, shade_of(id), name_of(id), "mate" if is_mate(id) else "enemy"])
	return out


## Points taken, as three blots of two: half red, then red.
func _pips(mid: Vector2, taken: int, r: float, gap: float) -> void:
	for i in 3:
		var at := (mid + Vector2((i - 1) * gap, 0)) * _s
		var n := clampi(taken - i * 2, 0, 2)
		_canvas.draw_circle(at, (r + 1.8) * _s, INK)
		_canvas.draw_circle(at, r * _s, RED if n == 2 else PAPER)
		if n == 1:
			var half := PackedVector2Array()
			for k in 9:
				half.append(at + Vector2.from_angle(PI * 0.5 + k * PI / 8.0) * r * _s)
			_canvas.draw_colored_polygon(half, RED)


func _write_rules() -> void:
	rules = [
		"%s fires (hold it). Three sidearm hits take a player out: +1, and they start again clean." % Settings.cap_text("shoot"),
		"Better guns lie on the peaks and roofs, and a few in the air. Fly through one to take it. Melee: a blow up close takes a heart and a half.",
		"Rock and ice stop shots until they are shot to pieces. First to %d, or most when the time is up." % (GOAL if team_size == 1 else TEAM_GOAL),
	]
	if solo():
		rules[2] = "Alone you shoot at targets. The match starts when somebody joins."
	elif team_size > 1:
		rules.append("%s: %s     %s: %s" % [side_name(0), _list(0), side_name(1), _list(1)])
		if is_host():
			rules.append("Number keys move a player to the other team, as listed: " + ", ".join(ids.map(func(id): return "%d %s" % [ids.find(id) + 1, name_of(id)])))


func _list(side: int) -> String:
	var who := members(side)
	return "nobody" if who.is_empty() else ", ".join(who.map(func(id): return name_of(id)))


func _draw_hud() -> void:
	var plain := title
	if not _solo_round and phase in ["play", "over"]:
		title += "   %s %d : %d %s" % [side_name(0), team_scores[0], team_scores[1], side_name(1)]
	super()
	title = plain
	if phase == "over":
		return
	var c := Vector2(_w * 0.5, 360.0)
	var now := Time.get_ticks_msec()
	if phase == "play":
		# on the score chips (laid out as in mode_base.gd)
		var chip_w := 118.0
		for i in ids.size():
			_pips(Vector2(c.x - ids.size() * chip_w * 0.5 + i * chip_w + 30.0, 70.0), int(marks.get(ids[i], 0)), 4.0, 14.0)
		# over the others' heads, above their name
		var cam := get_viewport().get_camera_3d()
		for id in ids:
			var b = body_of(id)
			if cam == null or id == my_id() or b == null:
				continue
			var head: Vector3 = b.visual_position() + Vector3.UP * 1.45
			if cam.is_position_behind(head) or cam.global_position.distance_to(head) > 70.0:
				continue
			_pips(cam.unproject_position(head) / _s + Vector2(0, -26), int(marks.get(id, 0)), 5.5, 17.0)
		# your own, under the crosshair
		if ids.size() > 1:
			_pips(c + Vector2(0, 46), int(marks.get(my_id(), 0)), 5.0, 16.0)
	if _zoom > 0.5:
		_canvas.draw_arc(c * _s, 190.0 * _s, 0.0, TAU, 64, INK, 3.0 * _s, true)
		for d: Vector2 in [Vector2.LEFT, Vector2.RIGHT, Vector2.DOWN, Vector2.UP]:
			_canvas.draw_line((c + d * 60.0) * _s, (c + d * 190.0) * _s, Color(INK.r, INK.g, INK.b, 0.7), 1.6 * _s, true)
	if phase != "count":
		_draw_ammo(c)
	if now - _news_at < 2600:
		var fade := clampf((2600 - (now - _news_at)) / 500.0, 0.0, 1.0)
		_txt(Vector2(c.x, 132), _news, 16, Color(GOLD.r, GOLD.g, GOLD.b, fade), 1, 6.0, Color(INK.r, INK.g, INK.b, fade))
	# the hit marker
	var age := (now - _mark_at) / 1000.0
	var hold := 0.45 if _mark_big else 0.2
	if age < hold:
		var a := 1.0 - age / hold
		var near := 9.0 if _mark_big else 7.0
		var far := near + (13.0 if _mark_big else 8.0)
		for d in [Vector2(1, 1), Vector2(1, -1), Vector2(-1, 1), Vector2(-1, -1)]:
			_canvas.draw_line((c + d * near * 0.7) * _s, (c + d * far * 0.7) * _s, Color(INK.r, INK.g, INK.b, a), 5.5 * _s, true)
			_canvas.draw_line((c + d * near * 0.7) * _s, (c + d * far * 0.7) * _s, Color(_mark_col.r, _mark_col.g, _mark_col.b, a), 2.6 * _s, true)
	# where a hit came from: an arc round the crosshair
	var hurt := (now - _hurt_at) / 1000.0
	if hurt < 1.3:
		var to: Vector3 = Basis(Vector3.UP, player.yaw).inverse() * (_hurt_from - player.global_position)
		if Vector2(to.x, to.z).length() > 0.1:
			var ang := Vector2(to.x, to.z).angle()      # ahead (-z) is up on the screen (-y)
			var a2 := clampf((1.3 - hurt) * 1.6, 0.0, 1.0)
			_canvas.draw_arc(c * _s, 96.0 * _s, ang - 0.36, ang + 0.36, 18, Color(INK.r, INK.g, INK.b, a2), 13.0 * _s, true)
			_canvas.draw_arc(c * _s, 96.0 * _s, ang - 0.33, ang + 0.33, 18, Color(RED.r, RED.g, RED.b, a2), 8.0 * _s, true)


## A bar that empties right of the crosshair, one piece per shot while they are few; the gun's name and
## its numbers at the foot of the screen.
func _draw_ammo(c: Vector2) -> void:
	var w: Dictionary = Arsenal.LIST[weapon]
	var mag: int = w["mag"]
	var bits := mag if mag <= 8 else 10
	var full := float(ammo) / mag
	if _reload > 0.0:
		full = maxf(full, 1.0 - _reload / float(w["reload"]))
	for i in bits:
		var r := Rect2((c + Vector2(34, 16 - i * 7.0)) * _s, Vector2(9, 4) * _s)
		_canvas.draw_rect(r.grow(1.4 * _s), INK)
		var lit := i < int(ceil(full * bits - 0.01))
		_canvas.draw_rect(r, (GOLD if _reload <= 0.0 else Color(0.7, 0.7, 0.75)) if lit else Color(0.35, 0.33, 0.4))
	var count := "%d" % ammo if reserve < 0 else "%d / %d" % [ammo, reserve]
	_txt(Vector2(c.x - 8.0, 690), w["name"], 17, PAPER, 2, 6.0)
	_txt(Vector2(c.x + 8.0, 690), "RELOADING" if _reload > 0.0 else count, 17, PAPER if _reload > 0.0 else GOLD, 0, 6.0)


func log_extra() -> String:
	return "marks=%s shots=%d gun=%s chests=%d" % [str(marks), shot_no, weapon, chests.items.size()]

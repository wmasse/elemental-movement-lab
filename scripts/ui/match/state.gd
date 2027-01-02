extends RefCounted
## What the match HUD knows: a plain copy of the mode's state, read once a frame, plus the HUD's own memory
## (the feed, the tallies for the scoreboard, when things happened). Everything that depends on how
## the mode names its variables is in this one file; the looks only read this.

const Arsenal = preload("res://scripts/weapons/arsenal.gd")
const Settings = preload("res://scripts/ui/settings/settings.gd")
const Maps = preload("res://scripts/world/maps.gd")
const Schemes = preload("res://scripts/ui/match/schemes.gd")

const FEED_LIFE := 5.5
const FEED_MOST := 4

var mode
var t := 0.0                       # s since the HUD was made; every *_at below is on this clock

var phase := "wait"                # wait, count, play, over
var time_left := 0.0
var countdown := 4.0
var goal := 5
var size := 1                      # players a side this game is for (1 or 2)
var me := 1
var solo := true                   # alone: against the targets
var sides := [[], []]              # player ids: mine (me first), theirs
var points := [0, 0]
var round_no := 0
var people := {}                   # id -> {"name", "el", "skin", "parts", "hp", "safe", "gun", "side" 0 mine 1 theirs, "body"}
var map_name := ""
var is_host := true

var gun := "sidearm"
var mag := 6
var ammo := 6
var reserve := -1
var reload := -1.0                 # how far a reload is, 0..1; -1 = none
var zoom := 0.0
var spread := 0.0                  # deg, half the cone a shot can go into now
var energy := 1.0                  # 0..1
var endless := false
var ult := 0.0                     # 0..1: the charge, or what is left of a running one
var ult_state := ""                # "", "ready", "on"
var kit := []                      # [default key name, mark, 0..1 ready, can pay]
var better := []                   # where the better chests are that have just been filled
var eye := 1                       # whose health the foot shows: the player's, or the one watched
var watching := false
var watchers := []
var mine := 0                      # the mode's number of my side
var colors := [Color.WHITE, Color.WHITE, Color(1.0, 0.8, 0.26)]      # my side's, theirs, gold
var shots := [0, 0]                # the player's own this match: fired, landed

var tally := {}                    # id -> {"outs", "lost", "hurt", "chests"}; "hurt" = points dealt, the player's own only
var feed := []                     # {"at", "from", "to", "gun", ...}
var winner := -1                   # 0 mine, 1 theirs, 2 a draw: the last match

var phase_at := 0.0
var hit_at := -99.0
var hit_kind := 0                  # 1 hit, 2 heavy, 3 out, 4 no effect (protected)
var head_at := -99.0               # the player hit a head: its own mark, also when that took them out
var hurts := []                    # {"at", "where", "points"}
var hp_at := -99.0                 # the player's own health last went down
var fire_at := -99.0
var out_at := -99.0                # the player was taken out
var out_by := {}
var out_gun := ""
var got_at := -99.0                # the player took a chest
var score_at := [-99.0, -99.0]
var news := {}                     # the one line in the middle: {"at", "text", "sub", "col", "life", "big"}
var ult_at := -99.0
var last_out := {}                 # whom the player took out last
var walkover := false              # the other side left

const EVERY := 0.1                 # s between two looks at who plays, the scores and the health
var _people_at := -9.0
var _ids := []
var _phase_was := ""

var _last_hp := 6
var _last_ammo := 6
var _last_gun := ""
var _told_point := [false, false]
var _ult_was := ""


static func first(o, names: Array, other):
	for n in names:
		var v = o.get(n)
		if v != null:
			return v
	return other


## `full`: also what only has to be right 25 times a second.
func pull(delta: float, full := true) -> void:
	t += delta
	var now: String = mode.phase
	if now != phase:
		_phase(now)
	time_left = mode.time_left
	countdown = mode.countdown
	is_host = mode.is_host()
	me = mode.my_id()
	if t - _people_at >= EVERY or now != _phase_was or mode.ids != _ids:
		_people_at = t
		_phase_was = now
		_ids = mode.ids.duplicate()
		_people()
	else:
		for id in people:              # a body can go at any time
			people[id]["body"] = mode.body_of(id)
	round_no = mode.round_no
	_own()
	if full:
		_kit()
		better.clear()
		for m in mode.markers():
			if m[3] == "chest":
				better.append(m[0])
	if t - hp_at > 20.0 and hurts.size() > 0:
		hurts.clear()
	while not feed.is_empty() and t - float(feed[0]["at"]) > FEED_LIFE:
		feed.pop_front()


func _people() -> void:
	var ids: Array = mode.ids
	solo = mode.solo()
	watching = mode.watching()
	size = mode.team_size
	goal = mode.goal()
	mine = maxi(int(mode.my_side()), 0)
	colors = [Schemes.side(mine, mode.my_side()), Schemes.side(1 - mine, mode.my_side()), Schemes.accent]
	sides = [[], []]
	watchers = []
	for id in ids:
		var s := int(mode.sides.get(id, -1))
		if s < 0:
			watchers.append(id)
		else:
			sides[0 if s == mine else 1].append(id)
	if sides[0].has(me):               # the player first
		sides[0].erase(me)
		sides[0].push_front(me)
	eye = int(mode.watched) if watching else me
	for id in people.keys():
		if not ids.has(id):
			people.erase(id)
	for s in 2:
		for id in sides[s]:
			_person(id, s)
	for id in watchers:
		_person(id, -1)
	var was := points
	points = [int(mode.team_scores[mine]), int(mode.team_scores[1 - mine])]
	for s in 2:
		if points[s] > was[s]:
			score_at[s] = t
	if phase == "play" and not solo:
		for s in 2:
			if points[s] == goal - 1 and not _told_point[s] and goal > 1:
				_told_point[s] = true
				tell("MATCH POINT", "", s, 2.2)


func _person(id: int, side: int) -> void:
	var b = mode.body_of(id)
	var q: Dictionary = people.get(id, {"el": "earth", "skin": 0, "parts": 0})
	q["name"] = mode.name_of(id)
	q["side"] = side
	q["body"] = b
	q["hp"] = int(mode.points_left(id))
	q["safe"] = float(mode.safe.get(id, 0.0)) if phase == "play" else 0.0
	q["gun"] = mode.holding(id)
	if b != null:
		q["el"] = b.el_name
		q["skin"] = int(b.get_meta("skin", 0))
		q["parts"] = int(b.get_meta("skin_parts", 0))
	people[id] = q
	if not tally.has(id):
		tally[id] = {"chests": 0, "hurt": 0}
	tally[id]["outs"] = int(round(float(mode.scores.get(id, 0.0))))
	tally[id]["lost"] = int(mode.downs.get(id, 0))


# ---- the player's own ----

func _own() -> void:
	var hp: int = people[eye]["hp"] if people.has(eye) else Arsenal.HEALTH
	if hp < _last_hp:
		hp_at = t
	_last_hp = hp
	gun = mode.weapon
	mag = mode.mag()
	ammo = mode.ammo
	reserve = mode.reserve
	if gun == _last_gun and ammo < _last_ammo:
		fire_at = t
		shots[0] += _last_ammo - ammo
	_last_gun = gun
	_last_ammo = ammo
	var done: float = mode.reload_progress()
	reload = clampf(done, 0.0, 1.0) if done >= 0.0 else -1.0
	zoom = mode.zoom_progress()
	spread = mode.spread_now()
	var p = mode.player
	if p == null or not is_instance_valid(p):
		return
	energy = clampf(p.energy / maxf(p.max_energy, 0.001), 0.0, 1.0)
	endless = p.infinite_energy
	var sys = p.get("ult")
	ult_state = ""
	ult = 0.0
	if sys != null and sys.has_ult():
		ult_state = "on" if sys.is_active() else ("ready" if sys.is_ready() else "")
		ult = sys.time_frac() if sys.is_active() else clampf(sys.charge / 100.0, 0.0, 1.0)
	if ult_state == "ready" and _ult_was == "":
		ult_at = t
	_ult_was = ult_state


func _kit() -> void:
	var p = mode.player
	kit.clear()
	for row in preload("res://scripts/ui/match/icons.gd").KITS.get(p.el_name, []):
		var ready := 1.0
		if row[3] != "":
			var left := float(first(p.el, [row[3]], 0.0))
			var whole := float(first(p.el, [row[4]], 0.0)) if row[4] != "" else 0.0
			if left > 0.0 and whole > 0.0:
				ready = clampf(1.0 - left / whole, 0.0, 1.0)
			elif left > 0.0:
				ready = 0.0
		var cost := float(first(p.el, [row[2]], 0.0)) if row[2] != "" else 1.0
		kit.append([row[0], row[1], ready, endless or p.energy >= cost])


# ---------------------------------------------------------------- what happens

func _phase(now: String) -> void:
	phase = now
	phase_at = t
	match now:
		"count":
			fresh()
		"play":
			_told_point = [false, false]
			tell("GO", "", 0, 0.9, true)
		"wait":
			news = {}


func fresh() -> void:
	tally.clear()
	feed.clear()
	hurts.clear()
	news = {}
	winner = -1
	walkover = false
	shots = [0, 0]
	out_at = -99.0
	hit_at = -99.0
	head_at = -99.0


## The one line above the middle of the screen. `side`: 0 mine, 1 theirs, 2 gold.
func tell(text: String, sub := "", side := 2, life := 1.8, big := false) -> void:
	if phase == "over":
		return
	news = {"at": t, "text": text, "sub": sub, "side": side, "life": life, "big": big}


## See the top of scripts/modes/inkshot.gd.
func event(what: String, d: Dictionary) -> void:
	_people_at = -9.0                  # seen in the same frame
	match what:
		"hit":                     # the player hit somebody
			hit_at = t
			var n := int(d.get("points", 0))
			hit_kind = 4 if d.get("protected", false) else (2 if n >= 3 else 1)
			if d.get("head", false) and hit_kind != 4:
				head_at = t
			if hit_kind != 4:
				shots[1] += 1
				if tally.has(me):
					tally[me]["hurt"] += n
		"hurt":
			hurts.append({"at": t, "where": d.get("at", Vector3.ZERO), "points": int(d.get("points", 2))})
			if hurts.size() > 4:
				hurts.pop_front()
		"target_out":
			hit_at = t
			hit_kind = 3
			last_out = who(0)
		"out":
			var from := int(d.get("from", 0))
			var to := int(d.get("victim", 0))
			var with: String = d.get("gun", people[from]["gun"] if people.has(from) else "sidearm")
			if d.get("mine", false):
				hit_at = t
				hit_kind = 3
				last_out = who(to)
			if d.get("me", false):
				out_at = t
				out_by = who(from)
				out_gun = with
			if size > 1 or watching:   # one against one: the two players are told where they look anyway
				_feed({"from": who(from), "to": who(to), "gun": with, "mine": d.get("mine", false) or d.get("me", false)})
		"chest_taken":
			var id := int(d.get("who", 0))
			if tally.has(id):
				tally[id]["chests"] += 1
			if d.get("mine", false):
				got_at = t
			elif int(d.get("tier", 1)) > 1 and phase == "play":
				_feed({"from": who(id), "gun": String(d.get("gun", "")), "chest": true, "mine": false})
		"round_end":
			tell("STARTING OVER", "", 2, 1.6)
		"match_end":
			winner = 2 if d.get("draw", false) else (0 if d.get("won", false) or (watching and int(d.get("winner_side", -1)) == mine) else 1)
			walkover = bool(d.get("left", false))
		"mate_down":
			tell("%s IS OUT" % String(who(int(d.get("who", 0)))["name"]).to_upper(), "", 1, 1.3)
		"notice":
			tell(String(d.get("text", "")), "", 2, 1.8)


func _feed(row: Dictionary) -> void:
	row["at"] = t
	feed.append(row)
	if feed.size() > FEED_MOST:
		feed.pop_front()


## A copy: the feed still shows somebody who has left.
func who(id: int) -> Dictionary:
	if people.has(id):
		return {"id": id, "name": people[id]["name"], "side": people[id]["side"], "el": people[id]["el"], "skin": people[id]["skin"], "parts": people[id]["parts"]}
	return {"id": 0, "name": "Target" if id == 0 else "Player", "side": 1, "el": "", "skin": 0, "parts": 0}


func telling() -> bool:
	return not news.is_empty() and t - float(news["at"]) < float(news["life"])


func result() -> int:
	if solo:
		return 0
	if winner >= 0:
		return winner
	return 0 if points[0] > points[1] else (1 if points[1] > points[0] else 2)


static func key(text: String) -> String:
	return Settings.key_label(text).get_slice(" / ", 0)


func place() -> String:
	if map_name == "":
		map_name = Maps.display_name(Maps.current_id())
	return map_name

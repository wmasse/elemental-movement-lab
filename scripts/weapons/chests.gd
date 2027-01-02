extends Node3D
## The guns that lie on the map in 1v1 and 2v2 ("chests" only in the code): each place shows the gun it gives.
## Most are on peaks and roofs that take a hero's kit to reach. A child of the mode.
##
##   - Touch one, or fly through it, and it is yours: no key, no stop, no loss of speed. The faster
##     you go, the wider the reach.
##   - The good ones (tier 2, more ammunition) are on the highest places and in the air.
##   - Taken, a place shows its empty stand with a countdown, until the gun is back.
##
## WHERE: nothing is placed by hand. find() looks down on the map in a grid, keeps every level spot,
## sorts them by how far they stand above the ground beside them, and spreads the chests as far from
## each other as they will go. Each spot it takes is checked: room for a body, not in rock, not under
## the ground, open to the sky or to the sides.
## WHO DECIDES: the host. Only the host looks for spots; the others ask it ("where") and build the same
## list. Each machine notices its own player's touch and claims it; the host gives the chest to
## the first claim. The countdowns ride in the mode's state message, so a late joiner has them too.

const Arsenal = preload("res://scripts/weapons/arsenal.gd")
const VIEW := "res://scripts/looks/weapons/weapon_view.gd"
const AREA := 105.0                # m from the middle of the play area
const STEP := 5.0                  # the grid
const SPACING := 17.0              # chests are never closer than this
const AIR := 9.0                   # height of the ones in the air
const MID := 1.0                   # the middle of a chest above its foot
const REACH := 2.0                 # m; grows with speed up to REACH_FAST more
const REACH_FAST := 1.6
const HEAR := 22.0
const ENOUGH := 20
## [where, how many, how many of them are the better kind]
const PLAN := [["peak", 7, 5], ["roof", 7, 1], ["air", 4, 2], ["ledge", 3, 0], ["corner", 2, 0], ["ground", 1, 0]]

var mode
var known := false                 # the list is there (it may be empty)
var items: Array = []              # {"at", "tier", "left", "node", "label", "asked"}
var back := {}                     # index of a better chest -> msec tick until which it is pointed out

var _was := Vector3.ZERO
var _have_was := false
var _hum                           # the loop of the nearest full chest
var _hum_at: Node3D


# ---------------------------------------------------------------- where they go (host)

func find() -> void:
	var t0 := Time.get_ticks_msec()
	var tops := _tops()
	var spots: Array = []
	var tiers: Array = []
	for row in PLAN:
		var kind: String = row[0]
		var want: Array = tops.filter(func(t): return _is_kind(t, kind))
		for i in int(row[1]):
			var at = _pick(tops, want, kind)
			if at == null:
				break
			spots.append(at)
			tiers.append(2 if i < int(row[2]) else 1)
	while spots.size() < ENOUGH:       # a flat map has no roofs: the rest go wherever there is room
		var at = _pick(tops, tops.duplicate(), "")
		if at == null:
			break
		spots.append(at)
		tiers.append(1)
	var guns: Array = []
	var n := [0, 0, 0]
	for tier in tiers:
		guns.append(Arsenal.LIES[tier][n[tier] % Arsenal.LIES[tier].size()])
		n[tier] += 1
	build(spots, tiers, guns)
	print("GM chests ", spots.size(), " better=", tiers.count(2), " from ", tops.size(), " spots in ", Time.get_ticks_msec() - t0, " ms")


## Every level place in the area: {"at", "far" (from the middle), "drop" (above the lowest ground beside
## it), "near" (to the nearest chest so far)}.
func _tops() -> Array:
	var c: Vector3 = mode.centre
	var n := int(AREA / STEP)
	var cells := {}                # grid cell -> heights found there
	var out: Array = []
	for ix in range(-n, n + 1):
		for iz in range(-n, n + 1):
			var far := Vector2(ix, iz).length() * STEP
			if far > AREA:
				continue
			var x := c.x + ix * STEP
			var z := c.z + iz * STEP
			var y := c.y + 110.0
			for layer in 5:
				var hit: Dictionary = mode.map_ray(Vector3(x, y, z), Vector3(x, c.y - 45.0, z))
				if hit.is_empty():
					break
				var at: Vector3 = hit["position"]
				var normal: Vector3 = hit["normal"]
				y = at.y - 2.0
				var cell := Vector2i(ix, iz)
				cells[cell] = minf(float(cells.get(cell, 1e9)), at.y)
				if normal.y > 0.8 and at.y < c.y + 52.0 and at.y > -25.0:
					out.append({"at": at, "cell": cell, "far": far, "drop": 0.0, "near": 1e9})
	for t in out:
		var low: float = t["at"].y
		for dx in range(-2, 3):
			for dz in range(-2, 3):
				low = minf(low, float(cells.get(t["cell"] + Vector2i(dx, dz), 1e9)))
		t["drop"] = t["at"].y - low
	return out


func _is_kind(t: Dictionary, kind: String) -> bool:
	var drop: float = t["drop"]
	var far: float = t["far"]
	match kind:
		"peak": return drop >= 15.0
		"roof": return drop >= 8.0
		"ledge": return drop >= 3.0 and drop < 8.0
		"corner": return far >= 58.0 and drop < 8.0
		"air": return far <= 64.0 and drop < 3.0
	return far >= 12.0 and far <= 50.0 and drop < 3.0


## Takes the spot of `want` farthest from all chests so far; null when none is left.
func _pick(tops: Array, want: Array, kind: String):
	while not want.is_empty():
		var best := -1
		var best_v := SPACING
		for i in want.size():
			if float(want[i]["near"]) <= SPACING:
				continue
			# far from the others, and of two such places the higher one
			var v := minf(float(want[i]["near"]), 60.0) + (float(want[i]["drop"]) * 1.5 if kind in ["peak", "roof"] else 0.0)
			if v > best_v:
				best_v = v
				best = i
		if best < 0:
			return null
		var t: Dictionary = want[best]
		want.remove_at(best)
		var at: Vector3 = t["at"] + (Vector3.UP * AIR if kind == "air" else Vector3.ZERO)
		if not _is_good(at, kind == "air"):
			continue
		for o in tops:
			o["near"] = minf(float(o["near"]), at.distance_to(o["at"]))
		return at
	return null


func _is_good(at: Vector3, in_air: bool) -> bool:
	var p = mode.player
	var body := at + Vector3.UP
	if not p._is_free(body, []) or p._inside_rock(body) or p._below_surface(body):
		return false
	if mode.map_ray(body, body + Vector3.UP * 14.0).is_empty():
		return true
	if in_air:
		return false
	var open := 0                  # under a roof: then it has to be a wide open one
	for k in 8:
		var dir := Vector3(cos(k * TAU / 8.0), 0.1, sin(k * TAU / 8.0))
		if mode.map_ray(body, body + dir * 12.0).is_empty():
			open += 1
	return open >= 4


# ---------------------------------------------------------------- the list

func build(spots: Array, tiers: Array, guns: Array) -> void:
	clear()
	known = true
	var looks = load(VIEW) if ResourceLoader.exists(VIEW) else null
	for i in spots.size():
		var tier: int = tiers[i]
		var node: Node3D = looks.pickup(guns[i], tier) if looks != null else null
		if node == null:
			node = Node3D.new()
		add_child(node)
		node.global_position = spots[i]
		node.rotation.y = i * 2.4
		var label := Label3D.new()
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.font_size = 96
		label.outline_size = 28
		label.pixel_size = 0.007
		label.modulate = mode.GOLD if tier > 1 else mode.PAPER
		label.outline_modulate = mode.INK
		label.visible = false
		add_child(label)
		label.global_position = spots[i] + Vector3.UP * 1.7
		items.append({"at": spots[i], "tier": tier, "gun": guns[i], "left": 0.0, "node": node, "label": label, "asked": 0.0})


func clear() -> void:
	for it in items:
		it["node"].queue_free()
		it["label"].queue_free()
	items.clear()
	back.clear()
	known = false


## Host -> a guest that asked: [spots, tiers, guns].
func where() -> Array:
	return [items.map(func(it): return it["at"]), items.map(func(it): return it["tier"]), items.map(func(it): return it["gun"])]


func unpack_where(a: Array) -> void:
	if known or a.size() != 3 or not (a[0] is Array) or not (a[1] is Array) or not (a[2] is Array) or a[0].size() != a[1].size() or a[0].size() != a[2].size() or a[0].size() > 64:
		return
	for i in a[0].size():
		if not (a[0][i] is Vector3) or not a[0][i].is_finite() or not (a[1][i] is int) or not Arsenal.has(a[2][i]):
			return
	build(a[0], a[1], a[2])


## The countdowns, for the state message.
func pack() -> Array:
	return items.map(func(it): return it["left"])


func unpack(a: Array) -> void:
	if a.size() != items.size():
		return                     # not asked for yet
	for i in a.size():
		if not (a[i] is float):
			return
		var left: float = items[i]["left"]
		if absf(a[i] - left) < 0.8 and (a[i] > 0.0) == (left > 0.0):
			continue
		if a[i] > 0.0:
			if left > 0.0:
				items[i]["left"] = a[i]
			else:
				take(i, a[i])
		elif left > 0.8:
			_fill(i, true)


# ---------------------------------------------------------------- opening and closing

func is_full(i: int) -> bool:
	return i >= 0 and i < items.size() and float(items[i]["left"]) <= 0.0


func take(i: int, seconds: float) -> void:
	items[i]["left"] = seconds
	back.erase(i)
	if items[i]["node"].has_method("open"):
		items[i]["node"].open()


func _fill(i: int, tell: bool) -> void:
	items[i]["left"] = 0.0
	items[i]["label"].visible = false
	if items[i]["node"].has_method("close"):
		items[i]["node"].close()
	if tell and int(items[i]["tier"]) > 1:
		back[i] = Time.get_ticks_msec() + 7000
		mode.better_chest_back(i)


## A new round: all full, and the better ones are pointed out for a moment.
func refill() -> void:
	for i in items.size():
		if not is_full(i):
			_fill(i, false)
		if int(items[i]["tier"]) > 1:
			back[i] = Time.get_ticks_msec() + 12000


## Every physics tick of the mode.
func tick(delta: float) -> void:
	var p = mode.player
	var now: Vector3 = p.global_position
	var was := _was if _have_was and now.distance_to(_was) < 12.0 else now      # (not across a respawn)
	_was = now
	_have_was = true
	var speed: float = p.velocity.length()
	var reach := REACH + clampf((speed - 10.0) * 0.05, 0.0, REACH_FAST)
	var may: bool = mode.phase in ["wait", "play"] and not mode.watching()
	var nearest := -1
	var nearest_d := HEAR
	for i in items.size():
		var it: Dictionary = items[i]
		var mid: Vector3 = it["at"] + Vector3.UP * MID
		if float(it["left"]) > 0.0:
			it["left"] = float(it["left"]) - delta
			if it["left"] <= 0.0:
				_fill(i, true)
				continue
			var label: Label3D = it["label"]
			label.visible = now.distance_to(mid) < 60.0
			var text := str(int(ceil(it["left"])))
			if label.text != text:
				label.text = text
			continue
		it["asked"] = float(it["asked"]) - delta
		var d := Geometry3D.get_closest_point_to_segment(mid, was, now).distance_to(mid)
		if may and d < reach and it["asked"] <= 0.0:
			it["asked"] = 0.6      # the host's answer takes a moment; ask again if none came
			mode.claim("chest", [i])
		if d < nearest_d and is_full(i):
			nearest_d = d
			nearest = i
	_sing(nearest)


## The nearest full chest hums.
func _sing(i: int) -> void:
	if _hum == null:
		var audio = mode._audio()
		if i < 0 or audio == null:
			return
		if _hum_at == null:
			_hum_at = Node3D.new()
			add_child(_hum_at)
		_hum = audio.loop("chest_hum", _hum_at)
		if _hum == null:
			return
	_hum.level = 1.0 if i >= 0 else 0.0
	if i >= 0:
		_hum_at.global_position = items[i]["at"] + Vector3.UP * MID

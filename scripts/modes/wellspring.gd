extends "res://scripts/modes/mode_base.gd"
## WELLSPRING (prototype). Territory that is won with chemistry, not by standing on it.
##
##   - Five wells on the ground. A well is whatever matter lies in it: WATER, ICE, STONE, or DRY.
##     The newest piece in the well decides (take it away and what lay under it shows again).
##   - Whoever CHANGED a well last owns it. The changes are the heroes' real interactions:
##       ice    freezes the water, or lays a rink            -> ICE
##       fire   melts the ice (-> WATER, yours), boils the water, chips the stone (-> DRY, yours)
##       earth  raises rock in it (shattering ice)            -> STONE; breaks ice and rock -> DRY
##       water  floods a dry or capped well (geyser)          -> WATER
##       air    dries the water; a dash or an air jump over a well blows loose ice (a rink, a piece
##              of road) out of it -> what lay under it
##   - A turn is worth 2 points, and every well you own pays 1 point every 2 seconds.
##   - A dry well fills up again by itself after a few seconds (neutral water, nobody's), so there
##     is always something to freeze, boil or blow dry, with any two heroes.
##   - No cap lasts: 20 s after a well was capped with ice or stone its spring breaks through (the
##     ring shakes and the beam swells for the last 5 s). Everything in it breaks and it is nobody's
##     again. Capping your own cap does not start the 20 s anew; taking it from somebody does.
##   - First to 100, or most when the clock runs out.
##
## The host works all of it out from the built pieces it sees (they are synchronised already)
## and from where the players are; the others are only told the result.

const WELLS := 5
const RADIUS := 5.5
const RING_R := 26.0              # m from the middle well to the outer ones
const REFILL := 8.0               # s a well stays dry before its spring fills it
const TURN := 2.0
const HOLD_EVERY := 2.0
const GOAL := 100.0
const SAME_AGAIN := 3.0           # s before the same player can be paid for the same well again
const TURN_ULT := 6.0
const CAP_TIME := 20.0            # s a cap of ice or stone holds the spring down
const CAP_WARN := 5.0
const GUST_REACH := 10.0          # m a gust dash blows ahead of where it started
const STATES := ["DRY", "WATER", "ICE", "STONE"]
const STATE_COL := [Color(0.93, 0.78, 0.5), Color(0.3, 0.55, 1.0), Color(0.75, 0.95, 1.0), Color(0.62, 0.45, 0.3)]
const ELEMENT_STATE := {"water": 1, "ice": 2, "earth": 3}
## who can have taken a piece of that kind away
const REMOVERS := {1: ["fire", "air"], 2: ["fire", "earth"], 3: ["fire", "earth"]}

var wells: Array = []             # {pos, state, owner, node, top, top_el, known, dry_t, paid: {id: msec}, top_old,
                                  #  cap_left (s until the spring breaks through; -1 = not capped), blown: [id, msec]}
var _wired := {}
var prefixes := {}                # piece-id prefix -> player id (who built what)
var _scan_t := 0.0
var _hold_t := 0.0
var _hi_t := 0.0
var turns := {}


func _init() -> void:
	mode_id = "wellspring"
	title = "WELLSPRING"
	rules = [
		"Five wells. The newest matter in a well decides what it is: water, ice, stone or dry.",
		"Change a well with your element and it is yours: +2, and it pays while you hold it.",
		"Freeze it, melt it, flood it, dry it, cap it. A cap bursts after 20 s. First to 100.",
	]
	round_time = 240.0


func setup() -> void:
	centre = flat_spot(RING_R + 4.0)
	for i in WELLS:
		var at := centre
		if i > 0:
			var ang := (i - 1) * TAU / (WELLS - 1) + 0.6
			for shrink in 4:
				var p := centre + Vector3(cos(ang), 0, sin(ang)) * RING_R * (1.0 - 0.2 * shrink)
				if has_ground(p, 15.0):
					at = ground_at(p, 15.0)
					break
		var node := ring_node(RADIUS, STATE_COL[0], 26.0, 0.3)
		node.global_position = at + Vector3.UP * 0.25
		wells.append({"pos": at, "state": 0, "owner": -1, "node": node, "top": 0, "top_el": "", "known": {},
			"dry_t": 0.0, "paid": {}, "top_old": false,
			"cap_left": -1.0, "blown": [-1, -100000]})
	print("GM wellspring wells at ", centre)


func on_phase(now: String, _old: String) -> void:
	if now == "count":
		var i := maxi(ids.find(my_id()), 0)
		var ang := i * TAU / maxf(ids.size(), 1.0) + 0.2
		place(ground_at(centre + Vector3(cos(ang), 0, sin(ang)) * 12.0) + Vector3.UP, ang + PI * 0.5)
	if now == "play":
		turns = {}
		for w in wells:
			w.owner = -1
			w.paid = {}
			w.top = 0                 # forget the last round: its leftovers must not pay anybody
			w.state = 0
			w.known = {}
			w.top_old = false
			w.cap_left = -1.0
			w.blown = [-1, -100000]
			w.dry_t = REFILL          # every well starts with water in it
			if is_host():
				for s in _pieces(w):
					s.destroy(false)  # (the others clear their builds too, but that message may still be on its way)
		_show()


func limit_reached() -> bool:
	for id in ids:
		if float(scores.get(id, 0.0)) >= GOAL:
			return true
	return false


func local_tick(delta: float) -> void:
	# everybody says which pieces are theirs (the top bits of a piece id are its builder's)
	_hi_t -= delta
	if _hi_t <= 0.0 and link.net != null:
		_hi_t = 2.0
		prefixes[int(link.net._prefix)] = my_id()
		link.send("hi", [int(link.net._prefix)])
	# the warning before a spring breaks through
	for w in wells:
		if w.cap_left < 0.0:
			continue
		if not is_host():
			w.cap_left = maxf(w.cap_left - delta, 0.0)      # (the host's own count comes five times a second)
		_warn(w)


func on_msg(from: int, what: String, a: Array) -> void:
	if what == "hi" and a.size() == 1 and a[0] is int:
		prefixes[a[0]] = from


func respawn_spot() -> Dictionary:
	return {"position": ground_at(centre + Vector3(0, 0, RADIUS + 3.0), 15.0) + Vector3.UP, "yaw": 0.0} if is_setup else {}


func host_tick(delta: float) -> void:
	_wire()
	for i in wells.size():
		if wells[i].cap_left >= 0.0:
			wells[i].cap_left = maxf(wells[i].cap_left - delta, 0.0)
			if wells[i].cap_left <= 0.0:
				_burst(i)
	for w in wells:
		if w.owner > 0 and not ids.has(w.owner):
			w.owner = -1              # its owner left the game
			_show()
	_scan_t -= delta
	if _scan_t <= 0.0:
		_scan_t = 0.2
		for i in wells.size():
			_scan(i, 0.2)
	_hold_t -= delta
	if _hold_t <= 0.0:
		_hold_t = HOLD_EVERY
		for w in wells:
			if w.owner > 0 and ids.has(w.owner):
				add_score(w.owner, 1.0)


## The ring of a well about to burst shakes and flashes, and its beam swells.
func _warn(w: Dictionary) -> void:
	var node: Node3D = w.node
	var beam: Node3D = node.get_node_or_null("Beam")
	var near: float = clampf(1.0 - float(w.cap_left) / CAP_WARN, 0.0, 1.0) if phase == "play" else 0.0
	var now := Time.get_ticks_msec() / 1000.0
	node.position = w.pos + Vector3.UP * (0.25 + 0.35 * near * absf(sin(now * 14.0)))
	if beam != null:
		var fat := 1.0 + 9.0 * near * (0.7 + 0.3 * sin(now * 18.0))
		beam.scale = Vector3(fat, 1.0, fat)
	if near > 0.0:
		var calm: Color = shade_of(w.owner) if w.owner > 0 else STATE_COL[w.state]
		tint(node, STATE_COL[1] if int(now * 7.0) % 2 == 0 else calm)


func _calm(w: Dictionary) -> void:
	w.node.position = w.pos + Vector3.UP * 0.25
	var beam: Node3D = w.node.get_node_or_null("Beam")
	if beam != null:
		beam.scale = Vector3.ONE


## Host: the spring breaks through. Nobody did it, so nobody is paid; water is back in a moment.
func _burst(i: int) -> void:
	var w: Dictionary = wells[i]
	var was: int = w.owner
	for s in _pieces(w):
		s.destroy(false)
	w.cap_left = -1.0
	w.top = 0
	w.state = 0
	w.owner = -1
	w.top_old = false
	w.blown = [-1, -100000]
	w.dry_t = REFILL - 0.6
	event("burst", [i, was])
	_tell()


## Ability effects of every player, on the host (as keystone.gd does): an air gust over a well.
func _wire() -> void:
	for id in ids:
		var b = body_of(id)
		if b != null and not _wired.has(b.get_instance_id()):
			_wired[b.get_instance_id()] = true
			b.fx_fired.connect(_on_ability.bind(b))


func _on_ability(what: String, a: Array, b) -> void:
	if phase != "play" or not is_host() or not is_instance_valid(b) or b.el_name != "air" \
			or not what in ["dash", "jump"] or a.size() < 2 or not (a[0] is Vector3) or not (a[1] is Vector3):
		return
	var who := -1
	for id in ids:
		if body_of(id) == b:
			who = id
	var from: Vector3 = a[0]
	var to: Vector3 = from + a[1].normalized() * GUST_REACH if what == "dash" else from + Vector3.DOWN * 3.0
	for w in wells:
		var at: Vector3 = w.pos
		var near := Geometry3D.get_closest_point_to_segment(at, from, to)
		if Vector2(near.x - at.x, near.z - at.z).length() > RADIUS or absf(near.y - at.y) > 5.0:
			continue
		for s in _pieces(w):
			if s.element == "ice" and s.kind in ["sheet", "path"]:      # a wall of ice stands firm
				w.blown = [who, Time.get_ticks_msec()]
				s.destroy(false)


## Everything built that counts as lying in a well.
func _pieces(w: Dictionary) -> Array:
	var out := []
	for s in get_tree().get_nodes_in_group("structure"):
		if s.dying or s.is_queued_for_deletion() or not ELEMENT_STATE.has(s.element):
			continue
		var d: Vector3 = s.global_position - w.pos
		# a tall pillar's middle is metres up: go by where it stands
		if Vector2(d.x, d.z).length() > RADIUS or d.y < -3.0 or d.y - s.size.y * 0.5 > 3.0:
			continue
		out.append(s)
	return out


## The newest built piece in a well (mud does not count: it is what is left of dried water).
func _top_piece(w: Dictionary):
	var best = null
	for s in _pieces(w):
		if best == null or s.get_index() > best.get_index():
			best = s
	return best


func _scan(i: int, dt: float) -> void:
	var w: Dictionary = wells[i]
	var top = _top_piece(w)
	var top_id: int = top.get_instance_id() if top != null else 0
	var st: int = ELEMENT_STATE[top.element] if top != null else 0
	if top_id != w.top or st != w.state:
		var who := -1
		if top != null and not w.known.has(top_id):
			# something new was put here: its builder did it (melt water belongs to whoever melted the ice)
			if top.has_meta("gm_neutral"):
				who = 0
			else:
				who = int(prefixes.get(int(top.get_meta("net_id", 0)) >> 24, -1))
		elif top != null and top_id == w.top:
			who = nearest_player(w.pos, ["ice"] if st == 2 else [], 45.0)       # the same piece changed: frozen
		elif Time.get_ticks_msec() - int(w.blown[1]) < 1000:
			who = int(w.blown[0])            # an air player's gust
		elif not w.top_old:
			# the top piece was taken away (not: ran out its time)
			who = nearest_player(w.pos, REMOVERS.get(w.state, []), 45.0)
		_turned(i, st, who)
	if top != null:
		w.known[top_id] = true
		w.top_old = top.lifetime > 0.0 and top.age >= top.lifetime - 0.6
	w.top = top_id
	w.state = st
	if st == 0:
		w.dry_t += dt
		if w.dry_t >= REFILL:
			w.dry_t = 0.0
			var s = Fx.disc_structure(player.structures_root, w.pos + Vector3.UP * 0.03, 3.2, 0.06, "water", 45.0, "puddle")
			s.set_meta("gm_neutral", true)
	else:
		w.dry_t = 0.0


func _turned(i: int, st: int, who: int) -> void:
	var w: Dictionary = wells[i]
	var was: int = w.owner
	# the 20 s of a cap start when the well is capped, or when the cap changes hands or matter
	if st < 2:
		w.cap_left = -1.0
	elif w.cap_left < 0.0 or st != w.state or (who > 0 and who != was):
		w.cap_left = CAP_TIME
	w.state = st
	w.owner = who if who > 0 else -1
	if who > 0 and who != was and ids.has(who):      # (redoing your own well keeps it, but pays nothing)
		var now := Time.get_ticks_msec()
		if now - int(w.paid.get(who, -100000)) > SAME_AGAIN * 1000.0:
			w.paid[who] = now
			add_score(who, TURN)
			turns[who] = int(turns.get(who, 0)) + 1
			event("turn", [i, who, st])
			return
	if was != w.owner:
		_tell()
	_show()


func on_event(what: String, a: Array) -> void:
	if what == "turn" and a.size() == 3:
		if a[1] == my_id():
			flash("WELL TURNED: %s  +%d" % [STATES[clampi(a[2], 0, 3)], int(TURN)])
			give_ult(TURN_ULT)
		_show()
	elif what == "burst" and a.size() == 2 and a[0] is int and a[0] >= 0 and a[0] < wells.size():
		var w: Dictionary = wells[a[0]]
		if a[1] == my_id():
			flash("YOUR CAP BURST", Color(1.0, 0.5, 0.4))
		w.cap_left = -1.0
		print("GM wellspring burst well=", a[0])
		_show()


func pack_extra() -> Array:
	var out := []
	for w in wells:
		out.append(int(w.state))
		out.append(int(w.owner))
		out.append(float(w.cap_left))
	return out


func unpack_extra(a: Array) -> void:
	if a.size() != wells.size() * 3:
		return
	for i in wells.size():
		wells[i].state = clampi(int(a[i * 3]), 0, 3)
		wells[i].owner = int(a[i * 3 + 1])
		wells[i].cap_left = float(a[i * 3 + 2])
	_show()


func _show() -> void:
	for w in wells:
		if w.cap_left < 0.0:
			_calm(w)
		var c: Color = STATE_COL[w.state]
		if w.owner > 0:
			c = shade_of(w.owner)
		tint(w.node, c)
		var ring: MeshInstance3D = w.node.get_node("Ring")
		ring.scale = Vector3.ONE * (1.0 if w.owner > 0 else 0.93)


func hud_hint() -> String:
	var mine := 0
	for w in wells:
		if w.owner == my_id():
			mine += 1
	return "YOUR WELLS %d / %d   ·   first to %d" % [mine, wells.size(), int(GOAL)]


func markers() -> Array:
	var out := []
	for w in wells:
		var label: String = STATES[w.state]
		if w.owner > 0:
			label += " · " + ("YOURS" if w.owner == my_id() else name_of(w.owner))
		if w.cap_left >= 0.0 and w.cap_left <= CAP_WARN:
			label += " · BREAKS IN %d" % int(ceil(w.cap_left))
		out.append([w.pos + Vector3.UP * 3.0, shade_of(w.owner) if w.owner > 0 else STATE_COL[w.state], label])
	return out


func log_extra() -> String:
	var s := ""
	for w in wells:
		s += "%s/%d " % [STATES[w.state], w.owner]
	return "wells=" + s + " turns=" + str(turns)

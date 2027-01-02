extends Node
## What the prototype modes share (wake, wellspring, inkshot; hotfoot, keystone): the round, the
## scores, who is playing, the messages between machines, a small HUD and objective markers.
##
## main.gd sets `player` and `world` before adding this node, as for the time trial. The rest of
## the game only knows the time trial, so this keeps the few things it reads: `state` (IDLE /
## RUNNING / FINISHED), an empty `points` (no gates: hud.gd then draws no clock). The ultimate
## empties when a round starts, as it does for a run.
##
## THE ROUND (the host decides, everyone is told five times a second):
##   "wait"   free roam; starts by itself after `lobby` seconds (Backspace on the host: now)
##   "count"  3, 2, 1 (own builds are cleared)
##   "play"   `round_time` seconds, or until limit_reached()
##   "over"   the result card, then back to "wait"
## Solo it runs the same way with one player, so a mode can be tried alone.
##
## MESSAGES (mode_link.gd):   host -> all  "s" state, "e" event(what, args)
##                            guest -> host "c" claim(what, args): "I burnt", "I took ring 4"
## Movement is not checked by the host anywhere in this game (friends, not strangers): a claim
## is believed if it fits the round.
##
## HOUSE RULES (everybody's own machine): nobody casts or builds during the countdown, nor while
## casting_held() says so; no infinite energy online (alone it is fine, for practice).
##
## A mode overrides: setup(), on_phase(), host_tick(), local_tick(), on_claim(), on_event(),
## pack_extra() / unpack_extra(), limit_reached(), hud_hint(), markers(), score_text().
## Flags: --roundtime=S  --lobby=S  (tests use short rounds).

enum { IDLE, RUNNING, FINISHED }

const Fx = preload("res://scripts/fx.gd")
const PAPER := Color(1.0, 0.97, 0.88)
const INK := Color(0.13, 0.11, 0.16)
const GOLD := Color(1.0, 0.84, 0.28)
const SHADES := [Color(1.0, 0.78, 0.25), Color(0.45, 0.75, 1.0), Color(1.0, 0.5, 0.45), Color(0.55, 0.9, 0.55),
	Color(0.85, 0.6, 1.0), Color(1.0, 0.65, 0.85), Color(0.6, 0.95, 0.9), Color(0.9, 0.9, 0.6)]

var player
var world

# ---- read by the rest of the game ----
var state := IDLE
var points: Array[Vector3] = []

# ---- what a mode sets ----
var mode_id := ""
var title := "MODE"
var rules: Array = []             # two or three short lines for the waiting card
var round_time := 240.0
var lobby := 10.0
var countdown := 4.0
var over_time := 12.0

# ---- the round (same on every machine) ----
var phase := "wait"
var time_left := 0.0
var round_no := 0
var ids: Array = []               # who plays, in order (peer ids; 1 = the host or a solo player)
var scores := {}                  # id -> points
var names := {}                   # id -> name

var link
var centre := Vector3.ZERO        # the ground at the heart of the mode's play area
var is_setup := false
var _role := ""                    # "host" (also alone) or "guest": a change starts afresh
var _frames := 0
var _bcast_t := 0.0
var _last_n := 0
var _again_at := -100000           # host: when the restart key was pressed for the first time
var _log_t := 0.0
var _canvas: Control
var _flash := ""
var _flash_at := -100000
var _flash_col := GOLD
var _font: Font


func _ready() -> void:
	link = get_node_or_null("ModeLink")
	if link != null:
		link.msg.connect(_on_msg)
	if not InputMap.has_action("restart_run"):
		InputMap.add_action("restart_run")
		for k in [KEY_BACKSPACE, KEY_DELETE]:
			var ev := InputEventKey.new()
			ev.physical_keycode = k
			InputMap.action_add_event("restart_run", ev)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--roundtime="):
			round_time = maxf(5.0, float(a.substr(12)))
		elif a.begins_with("--lobby="):
			lobby = maxf(0.5, float(a.substr(8)))
	time_left = lobby
	if player != null:
		player.set("checkpoint", respawn_spot)
	_font = ThemeDB.fallback_font
	var layer := CanvasLayer.new()
	layer.layer = 4
	add_child(layer)
	_canvas = Control.new()
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.draw.connect(_draw_hud)
	layer.add_child(_canvas)


# ---------------------------------------------------------------- who plays

func my_id() -> int:
	return link.my_id() if link != null else 1


func is_host() -> bool:
	return link == null or link.is_host()


func _net():
	return link.net if link != null and link.online() else null


## Peer ids of everyone in the game, sorted (the host is 1).
func _present() -> Array:
	var out := [my_id()]
	var net = _net()
	if net != null:
		for id in net.peers:
			if net.peers[id]["known"] and not net.peers[id]["bad"]:
				out.append(id)
	out.sort()
	return out


func body_of(id: int):
	if id == my_id():
		return player
	var net = _net()
	if net != null and net.peers.has(id) and is_instance_valid(net.peers[id]["body"]):
		return net.peers[id]["body"]
	return null


func name_of(id: int) -> String:
	if id <= 0:
		return "nobody"
	return String(names.get(id, "Player"))


func shade_of(id: int) -> Color:
	return SHADES[maxi(ids.find(id), 0) % SHADES.size()]


func _my_name() -> String:
	var net = link.net if link != null else null
	if net == null:
		return "You"
	return net.shown_me if net.online and net.shown_me != "" else net.my_name


## The nearest player to a point whose element is one of `elements` (all of them when empty).
func nearest_player(at: Vector3, elements: Array, within := 1e9) -> int:
	var best := -1
	var best_d := within
	for id in ids:
		var b = body_of(id)
		if b == null or (not elements.is_empty() and not b.el_name in elements):
			continue
		var d: float = b.global_position.distance_to(at)
		if d < best_d:
			best_d = d
			best = id
	return best


# ---------------------------------------------------------------- the round

func _physics_process(delta: float) -> void:
	if player == null or link == null:
		return
	_frames += 1
	if _frames < 8:
		return          # the map's collision needs a few ticks before it can be asked anything
	if not is_setup:
		is_setup = true
		centre = ground_at(player.spawn, 60.0)
		setup()
	var r := "host" if is_host() else "guest"
	if r != _role:
		if _role != "":
			_fresh_start()
		_role = r
	if is_host():
		_host_flow(delta)
	_house_rules()
	local_tick(delta)
	_canvas.queue_redraw()


func _house_rules() -> void:
	player.no_casting = phase == "count" or casting_held()
	if player.no_casting and player.ult != null and player.ult.is_active():
		player.ult.end_ult(false)
	if player.infinite_energy and link.online():
		player.infinite_energy = false
		flash("NO INFINITE ENERGY ONLINE", PAPER)


## Joined somebody, or the host left: the round so far was another game's. (Without this a guest
## whose host leaves would go on with the host's score: both are player 1 in their own game.)
func _fresh_start() -> void:
	ids = [my_id()]
	scores = {}
	names = {}
	time_left = lobby
	if phase != "wait":
		var old := phase
		phase = "wait"
		_phase_changed(old)


func _host_flow(delta: float) -> void:
	ids = _present()
	names = {my_id(): _my_name()}
	var net = _net()
	if net != null:
		for id in ids:
			if id != my_id():
				names[id] = net.peers[id]["name"]
	for id in ids:
		if not scores.has(id):
			scores[id] = 0.0
	seat()
	time_left -= delta
	var again := Input.is_action_just_pressed("restart_run")
	match phase:
		"wait":
			if ids.size() != _last_n:
				time_left = maxf(time_left, minf(lobby, 5.0))     # somebody came or went: a moment to look
			if time_left <= 0.0 or again:
				_set_phase("count", countdown)
		"count":
			if time_left <= 0.0:
				round_no += 1
				scores = {}
				for id in ids:
					scores[id] = 0.0
				_set_phase("play", round_time)
		"play":
			host_tick(delta)
			if again and ids.size() > 1 and Time.get_ticks_msec() - _again_at > 2500:
				_again_at = Time.get_ticks_msec()      # one stray press must not end everybody's round
				flash("AGAIN TO RESTART THE ROUND FOR EVERYBODY", PAPER)
			elif again:
				_set_phase("count", countdown)
			elif time_left <= 0.0 or limit_reached():
				_set_phase("over", over_time)
		"over":
			if time_left <= 0.0 or again:
				_set_phase("wait", lobby)
	_last_n = ids.size()
	_bcast_t -= delta
	if _bcast_t <= 0.0:
		_bcast_t = 0.2
		_tell()


func _tell() -> void:
	var sc := []
	var nm := []
	for id in ids:
		sc.append(float(scores.get(id, 0.0)))
		nm.append(name_of(id))
	link.send("s", [phase, time_left, round_no, ids, sc, nm, pack_extra()])


func _set_phase(p: String, t: float) -> void:
	var old := phase
	phase = p
	time_left = t
	_phase_changed(old)
	_tell()


func _phase_changed(old: String) -> void:
	state = RUNNING if phase == "play" else (FINISHED if phase == "over" else IDLE)
	if phase == "count":
		if player.structures_root:
			Fx.clear_builds(player.structures_root)
	on_phase(phase, old)
	print("GM ", mode_id, " id=", my_id(), " phase=", phase, " round=", round_no, " scores=", _score_log())
	if phase == "over":
		print("GM RESULT ", mode_id, " id=", my_id(), " round=", round_no, " winner=", winner_text(), " scores=", _score_log())


func _score_log() -> String:
	var parts := []
	for id in ids:
		parts.append("%s:%.1f" % [name_of(id), float(scores.get(id, 0.0))])
	return ",".join(parts)


func _process(delta: float) -> void:
	if phase == "play":
		_log_t -= delta
		if _log_t <= 0.0:
			_log_t = 10.0
			print("GM ", mode_id, " id=", my_id(), " t=", int(time_left), " scores=", _score_log(), " ", log_extra())


func _on_msg(from: int, what: String, a: Array) -> void:
	if not is_setup:
		return          # the play area is not known yet; the state comes again in a moment
	match what:
		"s":
			if from != 1 or is_host() or a.size() != 7 or not (a[0] is String) or not (a[1] is float) \
					or not (a[2] is int) or not (a[3] is Array) or not (a[4] is Array) or not (a[5] is Array) \
					or not (a[6] is Array) or a[3].size() != a[4].size() or a[3].size() != a[5].size() or a[3].size() > 8:
				return
			ids = a[3]
			scores = {}
			names = {}
			for i in ids.size():
				scores[ids[i]] = float(a[4][i])
				names[ids[i]] = String(a[5][i])
			time_left = a[1]
			round_no = a[2]
			unpack_extra(a[6])
			if a[0] != phase and a[0] in ["wait", "count", "play", "over"]:
				var old := phase
				phase = a[0]
				_phase_changed(old)
		"e":
			if from == 1 and not is_host() and a.size() == 2 and a[0] is String and a[1] is Array:
				on_event(a[0], a[1])
		"c":
			if is_host() and a.size() == 2 and a[0] is String and a[1] is Array and ids.has(from):
				on_claim(from, a[0], a[1])
		_:
			on_msg(from, what, a)


## Host: something happened that every machine should show.
func event(what: String, args: Array) -> void:
	link.send("e", [what, args])
	on_event(what, args)


## Any machine: tell the host what this player just did.
func claim(what: String, args: Array = []) -> void:
	if is_host():
		on_claim(my_id(), what, args)
	else:
		link.send("c", [what, args])


func add_score(id: int, v: float) -> void:
	scores[id] = maxf(0.0, float(scores.get(id, 0.0)) + v)


func give_ult(percent: float) -> void:
	if player.get("ult") != null and player.ult != null:
		player.ult.add_charge(percent)


func flash(text: String, col := GOLD) -> void:
	_flash = text
	_flash_col = col
	_flash_at = Time.get_ticks_msec()


## Put the local player somewhere, standing still, looking along `yaw`.
func place(pos: Vector3, yaw: float) -> void:
	player.end_abilities()
	player.global_position = pos
	player.velocity = Vector3.ZERO
	player.yaw = yaw
	player.pitch = -0.15
	player.reset_physics_interpolation()


func ranking() -> Array:
	var order := ids.duplicate()
	order.sort_custom(func(a, b): return float(scores.get(a, 0.0)) > float(scores.get(b, 0.0)))
	return order


func winner_text() -> String:
	var r := ranking()
	if r.is_empty():
		return ""
	if r.size() == 1:
		return "ROUND OVER"
	if score_text(r[0]) == score_text(r[1]):      # a tie is what the card shows as a tie
		return "A DRAW"
	return name_of(r[0]).to_upper() + " WINS"


# ---------------------------------------------------------------- for a mode to override

func setup() -> void: pass
func respawn_spot() -> Dictionary: return {}   # {"position", "yaw"}; {} = the map's spawn point (player.gd respawn())
func on_phase(_now: String, _old: String) -> void: pass
func host_tick(_delta: float) -> void: pass
func seat() -> void: pass                      # host, every tick, right after `ids`: who is on which team
func local_tick(_delta: float) -> void: pass
func on_claim(_from: int, _what: String, _a: Array) -> void: pass
func on_event(_what: String, _a: Array) -> void: pass
func on_msg(_from: int, _what: String, _a: Array) -> void: pass
func pack_extra() -> Array: return []
func unpack_extra(_a: Array) -> void: pass
func limit_reached() -> bool: return false
func casting_held() -> bool: return false      # besides the countdown: nobody may cast right now
func hud_hint() -> String: return ""
func markers() -> Array: return []           # [[world position, colour, label], ...]
func log_extra() -> String: return ""
func score_text(id: int) -> String: return "%d" % int(round(float(scores.get(id, 0.0))))
func result_lines() -> Array:
	var out := []
	for id in ranking():
		out.append([name_of(id), score_text(id), shade_of(id)])
	return out


# ---------------------------------------------------------------- the ground

## A ray that sees the map only (built pieces are looked through).
func map_ray(a: Vector3, b: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(a, b, 1)
	var skip: Array[RID] = []
	for i in 24:
		var hit: Dictionary = player.get_world_3d().direct_space_state.intersect_ray(q)
		if hit.is_empty() or not hit.collider.is_in_group("structure"):
			return hit
		skip.append(hit.rid)
		q.exclude = skip
	return {}


## The ground under (or over) a point; the point itself when there is none.
func ground_at(at: Vector3, up := 40.0) -> Vector3:
	var hit := map_ray(at + Vector3.UP * up, at + Vector3.DOWN * 200.0)
	return at if hit.is_empty() else hit.position


func has_ground(at: Vector3, up := 40.0) -> bool:
	var hit := map_ray(at + Vector3.UP * up, at + Vector3.DOWN * 200.0)
	return not hit.is_empty() and hit.normal.y > 0.6


## The flattest stretch of ground near the spawn point, for modes that need a field: the middle
## of the `radius` m disc whose ground rises and falls least (a coarse search, the same on every
## machine because the maps are).
func flat_spot(radius: float, reach := 70.0, step := 10.0) -> Vector3:
	var from: Vector3 = player.spawn
	var best := ground_at(from)
	var best_cost := 1e9
	var n := int(reach / step)
	for ix in range(-n, n + 1):
		for iz in range(-n, n + 1):
			var c := from + Vector3(ix * step, 0, iz * step)
			var hit := map_ray(c + Vector3.UP * 30.0, c + Vector3.DOWN * 120.0)
			if hit.is_empty() or hit.normal.y < 0.9:
				continue
			var g: Vector3 = hit.position
			var lo := g.y
			var hi := g.y
			var ok := true
			for k in 12:
				var ang := k * TAU / 12.0
				var r := radius if k % 2 == 0 else radius * 0.5
				var p := g + Vector3(cos(ang) * r, 0, sin(ang) * r)
				var h := map_ray(p + Vector3.UP * 12.0, p + Vector3.DOWN * 30.0)
				if h.is_empty():
					ok = false
					break
				lo = minf(lo, h.position.y)
				hi = maxf(hi, h.position.y)
			if not ok:
				continue
			var cost := (hi - lo) + Vector2(ix, iz).length() * step * 0.02
			if cost < best_cost:
				best_cost = cost
				best = g
	return best


# ---------------------------------------------------------------- simple drawn things

func flat_mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c
	if c.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.disable_fog = true
	return m


## A flat ring lying on the ground (or upright with `upright`), with a thin light beam above it.
func ring_node(radius: float, c: Color, beam := 30.0, thick := 0.22) -> Node3D:
	var root := Node3D.new()
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = radius - thick
	torus.outer_radius = radius + thick
	torus.rings = 40
	torus.ring_segments = 8
	ring.mesh = torus
	ring.name = "Ring"
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.material_override = flat_mat(c)
	root.add_child(ring)
	if beam > 0.0:
		var b := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.08
		cyl.bottom_radius = 0.3
		cyl.height = beam
		cyl.radial_segments = 6
		cyl.cap_top = false
		cyl.cap_bottom = false
		b.mesh = cyl
		b.name = "Beam"
		b.position.y = beam * 0.5
		b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		b.material_override = flat_mat(Color(c.r, c.g, c.b, 0.35))
		root.add_child(b)
	add_child(root)
	return root


func tint(node: Node3D, c: Color) -> void:
	var ring: MeshInstance3D = node.get_node_or_null("Ring")
	if ring != null:
		ring.material_override.albedo_color = c
	var beam: MeshInstance3D = node.get_node_or_null("Beam")
	if beam != null:
		beam.material_override.albedo_color = Color(c.r, c.g, c.b, 0.35)


# ---------------------------------------------------------------- HUD

var _s := 1.0
var _w := 1280.0


func _txt(pos: Vector2, t: String, size: float, c: Color, align := 1, outline := 5.0, edge := INK) -> void:
	var fs := maxi(int(size * _s), 6)
	var w := _font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var p := pos * _s
	if align == 1:
		p.x -= w * 0.5
	elif align == 2:
		p.x -= w
	if outline > 0.0:
		_canvas.draw_string_outline(_font, p, t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, int(outline * _s), edge)
	_canvas.draw_string(_font, p, t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, c)


func _tw(t: String, size: float) -> float:
	return _font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(int(size * _s), 6)).x / _s


func _plate(x: float, y: float, w: float, h: float, fill := PAPER, line := 2.2) -> void:
	var r := Rect2(Vector2(x + 3, y + 3) * _s, Vector2(w, h) * _s)
	_canvas.draw_rect(r, Color(INK.r, INK.g, INK.b, 0.35))
	r.position = Vector2(x, y) * _s
	_canvas.draw_rect(r, fill)
	_canvas.draw_rect(r, INK, false, line * _s)


func _clock(t: float) -> String:
	var sec := int(ceil(maxf(t, 0.0)))
	return "%d:%02d" % [sec / 60, sec % 60]


func _draw_hud() -> void:
	var sz := _canvas.size
	_s = sz.y / 720.0
	_w = sz.x / _s
	var cx := _w * 0.5
	_draw_markers()

	# top centre: the mode, the clock, and everybody's score
	var chips := ids.size()
	var chip_w := 118.0
	var pw := maxf(250.0, chips * chip_w + 16.0)
	_plate(cx - pw * 0.5, 12, pw, 74)
	_txt(Vector2(cx - pw * 0.5 + 12, 34), title, 15, INK, 0, 0.0)
	var clock_text: String = _clock(time_left) if phase == "play" else String({"wait": "WAITING", "count": "READY", "over": "ROUND OVER"}.get(phase, ""))
	_txt(Vector2(cx + pw * 0.5 - 12, 36), clock_text, 20 if phase == "play" else 14, INK, 2, 0.0)
	var x0 := cx - chips * chip_w * 0.5
	for i in chips:
		var id: int = ids[i]
		var x := x0 + i * chip_w
		var col := shade_of(id)
		_canvas.draw_rect(Rect2(Vector2(x + 3, 44) * _s, Vector2(chip_w - 6, 36) * _s), Color(col.r, col.g, col.b, 0.55 if id != my_id() else 1.0))
		if id == my_id():
			_canvas.draw_rect(Rect2(Vector2(x + 3, 44) * _s, Vector2(chip_w - 6, 36) * _s), INK, false, 2.0 * _s)
		var nm := name_of(id)
		if nm.length() > 10:
			nm = nm.substr(0, 10)
		_txt(Vector2(x + 8, 59), nm, 11, INK, 0, 0.0)
		_txt(Vector2(x + chip_w - 9, 75), score_text(id), 17, INK, 2, 0.0)

	var hint := hud_hint()
	if hint != "" and phase == "play":
		_txt(Vector2(cx, 108), hint, 15, PAPER, 1, 6.0)

	match phase:
		"wait":
			var h := 64.0 + rules.size() * 22.0
			_plate(cx - 300, 196, 600, h)
			_txt(Vector2(cx, 226), title, 24, INK, 1, 0.0)
			for i in rules.size():
				_txt(Vector2(cx, 252 + i * 22.0), rules[i], 14, INK, 1, 0.0)
			var who := "Backspace: start now" if is_host() else "the host can start now"
			_txt(Vector2(cx, 252 + rules.size() * 22.0 + 28.0), "Round starts in %d   ·   %s" % [int(ceil(maxf(time_left, 0.0))), who], 15, PAPER, 1, 6.0)
		"count":
			_txt(Vector2(cx, 300), "%d" % int(ceil(maxf(time_left, 0.0))), 110, GOLD, 1, 12.0)
		"over":
			var lines := result_lines()
			var h2 := 112.0 + lines.size() * 28.0
			_plate(cx - 230, 170, 460, h2)
			_txt(Vector2(cx, 208), winner_text(), 28, INK, 1, 0.0)
			for i in lines.size():
				var y := 246.0 + i * 28.0
				_canvas.draw_rect(Rect2(Vector2(cx - 200, y - 18) * _s, Vector2(400, 24) * _s), Color(lines[i][2].r, lines[i][2].g, lines[i][2].b, 0.6))
				_txt(Vector2(cx - 190, y), String(lines[i][0]), 16, INK, 0, 0.0)
				_txt(Vector2(cx + 190, y), String(lines[i][1]), 16, INK, 2, 0.0)
			_txt(Vector2(cx, 246.0 + lines.size() * 28.0 + 16.0), "next round in %d" % int(ceil(maxf(time_left, 0.0))), 13, INK, 1, 0.0)

	var age := (Time.get_ticks_msec() - _flash_at) / 1000.0
	if _flash != "" and age < 1.8:
		var pop := 1.0 + 0.25 * maxf(0.0, 1.0 - age * 5.0)
		var col := Color(_flash_col.r, _flash_col.g, _flash_col.b, clampf((1.8 - age) * 3.0, 0.0, 1.0))
		_txt(Vector2(cx, 250), _flash, 34 * pop, col, 1, 8.0, Color(INK.r, INK.g, INK.b, col.a))


func _draw_markers() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or phase == "over":
		return
	var centre2 := Vector2(_w * 0.5, 360.0)
	var margin := 70.0
	for m in markers():
		var target: Vector3 = m[0]
		var col: Color = m[1]
		var label: String = m[2]
		var dist: float = player.global_position.distance_to(target)
		var local: Vector3 = cam.global_transform.affine_inverse() * target
		var sp := Vector2.ZERO
		var on_screen := false
		if local.z < -0.1:
			sp = cam.unproject_position(target) / _s
			on_screen = sp.x > margin and sp.x < _w - margin and sp.y > margin and sp.y < 720.0 - margin
		var text: String = ("%s  %d m" % [label, int(round(dist))]).strip_edges()
		if on_screen:
			if dist < 9.0:
				continue
			var p := sp + Vector2(0, -26)
			var tri := PackedVector2Array([(p + Vector2(-8, -11)) * _s, (p + Vector2(8, -11)) * _s, p * _s])
			_canvas.draw_colored_polygon(tri, col)
			_canvas.draw_polyline(PackedVector2Array([tri[0], tri[1], tri[2], tri[0]]), INK, 2.0 * _s, true)
			_txt(p + Vector2(0, -17), text, 13, PAPER, 1, 5.0)
			continue
		var dir := Vector2(local.x, -local.y)
		if local.z < -0.1:
			dir = sp - centre2
		if dir.length() < 0.001:
			dir = Vector2.DOWN
		dir = dir.normalized()
		var half := Vector2(_w * 0.5 - margin, 360.0 - margin)
		var k := minf(half.x / maxf(absf(dir.x), 0.0001), half.y / maxf(absf(dir.y), 0.0001))
		var q := centre2 + dir * k
		if q.y < 150.0:
			q.y = 150.0
		var side := dir.orthogonal()
		var a := 15.0
		var pts := PackedVector2Array([(q + dir * a) * _s, (q - dir * a * 0.7 + side * a * 0.8) * _s, (q - dir * a * 0.7 - side * a * 0.8) * _s])
		_canvas.draw_colored_polygon(pts, col)
		_canvas.draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[0]]), INK, 2.2 * _s, true)
		var clear_of := 24.0 + absf(dir.x) * _tw(text, 13) * 0.5        # the words stay off the arrow
		_txt(q - dir * clear_of + Vector2(0, 5), text, 13, PAPER, 1, 5.0)

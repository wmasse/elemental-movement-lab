extends "res://scripts/modes/mode_base.gd"
## INKSHOT (prototype, working name). A pistol each; three hits take a player out.
##
##   - Every hit leaves a mark. The third one scores a point for whoever fired it; the player who was
##     hit starts again, clean, at the spot farthest from everybody else, and cannot be marked for
##     PROTECT seconds (or until they fire).
##   - First to GOAL, or most when the clock runs out. Hits come from the pistol only: the heroes'
##     kits stay what they are, ways to move and things to hide behind.
##   - SHOTS AND ELEMENTS
##       rock   stops shots. Each one chips it a little (twelve or so break a pillar).
##       ice    stops shots, but a wall breaks at the second and a piece of road at the first.
##              A fire hero's shots are hot: they melt either at once and bite a hole in a rink.
##       air    an updraft stops shots that come into it; from inside one you can shoot out.
##       water  so does a geyser. The arms and the guard of the water ultimate stop shots too.
##   - The pistol: one shot every GAP s, SHOTS in a row, then RELOAD s. It fills up by itself when it
##     has been quiet for a moment. It does not fire while the water ultimate's guard is up.
##   - Alone: four moving targets, three hits each.
##
## THE SHOT. What the crosshair covers is worked out from the camera; then a second line goes from the
## pistol to that point, and the first thing on THAT line is hit. So cover beside the shooter counts,
## and when the pistol itself pokes through a wall the line starts at the body. It is instant.
## WHO JUDGES: the shooter's machine says what was hit, by what it saw (other players are shown a
## tenth of a second or so in the past, and nobody should have to aim ahead of that). The host alone
## counts: it refuses a shot number it has already had, a protected player and another round. So a hit
## counts once, and two players can take each other out at the same moment.
##
## MESSAGES: "shot" (everyone: draw it), claims "hit" and "fired", events "hit" and "out".
## Other remote players have no collision here (player.gd), so a hit is geometry: a line and a capsule.

const Settings = preload("res://scripts/ui/settings/settings.gd")
const Style = preload("res://scripts/style/style.gd")

enum { NOTHING, GROUND, ROCK, ICE, WIND, WATER, BODY, TARGET }

const HITS := 3
const GOAL := 5
const SOLO_GOAL := 12
const PROTECT := 2.0
const GAP := 0.35
const SHOTS := 6
const RELOAD := 1.2
const QUIET := 1.6                # s without a shot after which the pistol is full again
const REACH := 140.0
const HIT_R := 0.55               # m from the middle line of a body (the body itself is 0.4)
const HIT_R_PAD := {"off": 0.55, "light": 0.7, "strong": 0.85}
const HALF_LINE := 0.5            # the capsule's middle line, up and down from its centre
const CHIP := 12.0                # what one shot takes from rock (a pillar has 150)
const ARENA := 26.0
const SPOTS := 12
const FAR_MARK := 35.0            # opponents farther than this get a marker
const MAX_BLOTS := 40
const RED := Color(1.0, 0.42, 0.36)
const WHITE := Color(1.0, 1.0, 1.0)

var marks := {}                   # id -> hits taken (0 .. HITS - 1)
var safe := {}                    # id -> s of protection left
var shot_no := 0
var ammo := SHOTS
var spots: Array = []

var _last_shot := {}              # host: id -> the last shot number that counted
var _solo_round := false
var _cool := 0.0
var _reload := 0.0
var _quiet := 99.0
var _guns := {}                   # id -> {"root": Node3D, "muzzle": Node3D, "bubble": Node3D}
var _targets: Array = []          # {node, mat, base, side, t, speed, marks, back}
var _blots: Array = []
var _mark_at := -100000           # when the crosshair's hit marker was shown, and how
var _mark_col := WHITE
var _mark_big := false
var _hurt_at := -100000
var _hurt_from := Vector3.ZERO


func _init() -> void:
	mode_id = "inkshot"
	title = "INKSHOT"
	round_time = 240.0


func _ready() -> void:
	_make_action()
	super()


## The fire key. Made here, before the settings learn the defaults; a key the player has already given
## to something else is left alone. (The controller's buttons come from scripts/input/pad_table.gd.)
func _make_action() -> void:
	if InputMap.has_action("shoot"):
		return
	InputMap.add_action("shoot")
	var taken := []
	for row in Settings.ACTIONS:
		if row[0] != "shoot":
			taken.append_array(Settings.slots(row[0]))
	if not "m:%d" % MOUSE_BUTTON_XBUTTON1 in taken:
		var side := InputEventMouseButton.new()
		side.button_index = MOUSE_BUTTON_XBUTTON1
		InputMap.action_add_event("shoot", side)
	if not "k:%d" % KEY_G in taken:
		var key := InputEventKey.new()
		key.physical_keycode = KEY_G
		InputMap.action_add_event("shoot", key)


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
	print("GM inkshot arena at ", centre, " spots=", spots.size())


func _key() -> String:
	return Settings.cap_text("shoot")


# ---------------------------------------------------------------- the round

func on_phase(now: String, old: String) -> void:
	match now:
		"count":
			_full_pistol()
			var i := maxi(ids.find(my_id()), 0)
			_stand(spots[int(float(i) * spots.size() / maxi(ids.size(), 1)) % spots.size()])
		"play":
			marks = {}
			safe = {}
			_full_pistol()
			_solo_round = ids.size() < 2
			if old != "count":
				_stand(_best_spot())          # joined in the middle of a round
		"wait", "over":
			marks = {}
			safe = {}
	_show_targets(now == "play" and is_host() and ids.size() < 2)


func _full_pistol() -> void:
	ammo = SHOTS
	_cool = 0.0
	_reload = 0.0


func _stand(at: Vector3) -> void:
	var d := centre - at
	place(at, atan2(-d.x, -d.z) if Vector2(d.x, d.z).length() > 1.0 else 0.0)


## The starting spot farthest from everybody else; one they cannot see counts as farther.
func _best_spot() -> Vector3:
	var best: Vector3 = spots[0]
	var best_v := -1.0
	for s in spots:
		var at: Vector3 = s
		var v := 200.0
		for id in ids:
			var b = body_of(id)
			if id == my_id() or b == null:
				continue
			var there: Vector3 = b.global_position
			var d := there.distance_to(at)
			if not player.ray(there + Vector3.UP * 0.6, at + Vector3.UP * 0.6).is_empty():
				d += 12.0
			v = minf(v, d)
		v += randf() * 6.0            # not the same one every time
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


func limit_reached() -> bool:
	var goal := SOLO_GOAL if _solo_round else GOAL
	for id in ids:
		if float(scores.get(id, 0.0)) >= goal:
			return true
	return false


func host_tick(delta: float) -> void:
	# practice ends when somebody joins, a real round when nobody is left to play against
	if _solo_round != (ids.size() < 2):
		time_left = 0.0
		return
	for id in ids:
		if not marks.has(id):
			marks[id] = 0
			if round_time - time_left > 1.0:
				safe[id] = PROTECT         # came in the middle of the round
		safe[id] = maxf(0.0, float(safe.get(id, 0.0)) - delta)


func on_claim(from: int, what: String, a: Array) -> void:
	if phase != "play":
		return
	match what:
		"fired":
			safe[from] = 0.0
		"hit":
			if a.size() != 3 or not (a[0] is int) or not (a[1] is int) or not (a[2] is int):
				return
			var n: int = a[0]
			var victim: int = a[1]
			if a[2] != round_no or victim == from or not ids.has(victim) or n <= int(_last_shot.get(from, 0)):
				return
			_last_shot[from] = n
			safe[from] = 0.0
			if float(safe.get(victim, 0.0)) > 0.0:
				return
			var shooter = body_of(from)
			var at: Vector3 = shooter.global_position if shooter != null else centre
			var m := int(marks.get(victim, 0)) + 1
			if m < HITS:
				marks[victim] = m
				event("hit", [from, victim, m, at])
			else:
				marks[victim] = 0
				safe[victim] = PROTECT
				add_score(from, 1.0)
				event("out", [from, victim, 0, at])
				_tell()


func on_event(what: String, a: Array) -> void:
	if not what in ["hit", "out"] or a.size() != 4 or not (a[0] is int) or not (a[1] is int) \
			or not (a[2] is int) or not (a[3] is Vector3):
		return
	var from: int = a[0]
	var victim: int = a[1]
	marks[victim] = a[2]
	if what == "out":
		safe[victim] = PROTECT
		print("GM inkshot out ", name_of(from), " -> ", name_of(victim))
	if victim == my_id():
		_hurt_at = Time.get_ticks_msec()
		_hurt_from = a[3]
		_rumble(0.5, 0.7, 0.18)
		_sound("ult_water_latch", null, 2.0, 1.3)
		if what == "out":
			flash("OUT: %s GOT YOU" % name_of(from).to_upper(), RED)
			_full_pistol()
			_stand(_best_spot())
	elif from == my_id():
		if what == "out":
			flash("%s IS OUT  +1" % name_of(victim).to_upper(), Color(0.6, 1.0, 0.6))
			_hit_mark(GOLD, true)
			_sound("tt_gate")
			give_ult(8.0)
		else:
			give_ult(2.0)


func pack_extra() -> Array:
	var m := []
	var s := []
	for id in ids:
		m.append(int(marks.get(id, 0)))
		s.append(float(safe.get(id, 0.0)))
	return [m, s]


func unpack_extra(a: Array) -> void:
	if a.size() != 2 or not (a[0] is Array) or not (a[1] is Array) or a[0].size() != ids.size() or a[1].size() != ids.size():
		return
	for i in ids.size():
		marks[ids[i]] = int(a[0][i])
		safe[ids[i]] = float(a[1][i])


# ---------------------------------------------------------------- the pistol

func local_tick(delta: float) -> void:
	if not is_host():
		for id in safe:
			safe[id] = maxf(0.0, float(safe[id]) - delta)
	_move_targets(delta)
	_cool -= delta
	_quiet += delta
	if _reload > 0.0:
		_reload -= delta
		if _reload <= 0.0:
			ammo = SHOTS
	elif ammo < SHOTS and _quiet > QUIET:
		ammo = SHOTS
	if phase in ["wait", "play"] and Input.is_action_pressed("shoot") and _cool <= 0.0 and _reload <= 0.0 \
			and ammo > 0 and not _guard_up():
		fire()


func _guard_up() -> bool:
	return player.ult != null and player.ult.ult != null and player.ult.ult.get("guarding") == true


## One shot along the crosshair. (Also called by tools/mode_bot.gd.)
func fire() -> void:
	shot_no += 1
	ammo -= 1
	_cool = GAP
	_quiet = 0.0
	if ammo <= 0:
		_reload = RELOAD
	if phase == "play" and float(safe.get(my_id(), 0.0)) > 0.0:
		safe[my_id()] = 0.0
		claim("fired")
	var from := _muzzle()
	var res := _trace(from)
	var end: Vector3 = res["at"]
	var kind: int = res["kind"]
	_draw_shot(my_id(), from, end, res["normal"], kind)
	link.send("shot", [end, res["normal"], kind])
	_rumble(0.25, 0.0, 0.06)
	match kind:
		ROCK, ICE:
			_wear(res["node"], end)
		BODY:
			var who: int = res["who"]
			if float(safe.get(who, 0.0)) > 0.0:
				_hit_mark(Color(0.7, 0.7, 0.75), false)
			else:
				_hit_mark(WHITE, false)
				_sound("ui_select")
			if phase == "play":
				claim("hit", [shot_no, who, round_no])
		TARGET:
			_hit_target(int(res["who"]))


## Where the shot starts: the tip of the pistol, or the body when something solid is in between
## (the pistol is through a wall).
func _muzzle() -> Vector3:
	var body: Vector3 = player.global_position + Vector3.UP * 0.5
	var tip: Vector3 = body + player.cam_forward() * 0.5
	if _guns.has(my_id()):
		tip = _guns[my_id()]["muzzle"].global_position
	if tip.distance_to(body) > 2.5 or not player.ray(body, tip).is_empty():
		return body
	return tip


func _trace(from: Vector3) -> Dictionary:
	var fwd: Vector3 = player.cam_forward()
	# as player.gd aim_ray(): level with the player, so nothing between camera and player is aimed at
	var eye: Vector3 = player.cam.global_position + fwd * player.arm.get_hit_length()
	var seen := _first(eye, eye + fwd * REACH)
	var aim: Vector3 = seen["at"]
	var dir := (aim - from).normalized()
	if aim.distance_to(from) < 0.3 or dir.dot(fwd) < 0.2:
		dir = fwd             # the crosshair is on something at arm's length, beside or behind the pistol
		aim = from + fwd * 1.5
	return _first(from, aim + dir * 0.7 if seen["kind"] != NOTHING else aim)


## The first thing on the line from `a` to `b` that stops a shot.
func _first(a: Vector3, b: Vector3) -> Dictionary:
	var dir := (b - a).normalized()
	var far := a.distance_to(b)
	var out := {"at": b, "normal": -dir, "kind": NOTHING, "who": 0, "node": null}
	var hit: Dictionary = player.ray(a, b)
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
			if n.is_queued_for_deletion():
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
	# the arms and the guard of somebody else's water ultimate
	for id in ids:
		if id == my_id():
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
		out = {"at": a + dir * far, "normal": -dir, "kind": WATER, "who": 0, "node": null}
	# players, and the targets when alone
	var reach := HIT_R
	if Settings.pad_mode:
		reach = float(HIT_R_PAD.get(String(Settings.val("pad_assist")), HIT_R))
	for id in ids:
		var b3 = body_of(id)
		if id == my_id() or b3 == null:
			continue
		var d2 := _meets(a, b, b3.visual_position(), reach)
		if d2 >= 0.0 and d2 < far:
			far = d2
			out = {"at": a + dir * far, "normal": -dir, "kind": BODY, "who": id, "node": null}
	for i in _targets.size():
		if not _targets[i]["node"].visible:
			continue
		var d3 := _meets(a, b, _targets[i]["node"].global_position, reach)
		if d3 >= 0.0 and d3 < far:
			far = d3
			out = {"at": a + dir * far, "normal": -dir, "kind": TARGET, "who": i, "node": null}
	return out


## How far along a -> b the line meets a body standing at `at`; -1 when it passes by.
func _meets(a: Vector3, b: Vector3, at: Vector3, reach: float) -> float:
	var p := Geometry3D.get_closest_points_between_segments(a, b, at - Vector3.UP * HALF_LINE, at + Vector3.UP * HALF_LINE)
	if p[0].distance_to(p[1]) > reach:
		return -1.0
	return maxf(a.distance_to(p[0]) - 0.35, 0.0)


## What a shot does to the piece it hits. The shooter's machine does it; the others are told by the
## ordinary messages about built pieces (scripts/net/hook.gd).
func _wear(s, at: Vector3) -> void:
	if s == null or not is_instance_valid(s) or s.dying:
		return
	if s.element == "earth":
		s.hit(CHIP, "slam")
	elif player.el_name == "fire":
		if s.kind == "sheet":
			s.heat(at, at, 1.6, 2.4)
		else:
			s.hit(1.0, "fire")
	elif s.kind == "path" or (s.kind != "sheet" and s.hp <= 0.5):
		s.hit(1.0, "slam")
	elif s.kind != "sheet":
		s.hp = 0.5                    # cracked: the next one breaks it, whoever fires it
		s.NetHook.damaged(s)


func on_msg(from: int, what: String, a: Array) -> void:
	if what != "shot" or a.size() != 3 or not (a[0] is Vector3) or not (a[1] is Vector3) or not (a[2] is int):
		return
	var b = body_of(from)
	if b == null or not a[0].is_finite() or not a[1].is_finite():
		return
	var tip: Vector3 = b.visual_position() + Vector3.UP * 0.5
	if _guns.has(from):
		tip = _guns[from]["muzzle"].global_position
	_draw_shot(from, tip, a[0], a[1], a[2])


# ---------------------------------------------------------------- what a shot looks and sounds like

func _audio() -> Node:
	var scene := get_tree().current_scene
	return scene.get_node_or_null("Audio") if scene != null else null


func _sound(what: String, at = null, gain := 0.0, pitch := 1.0) -> void:
	var audio := _audio()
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


func _mesh(m: Mesh, mat: Material) -> MeshInstance3D:
	var n := MeshInstance3D.new()
	n.mesh = m
	n.material_override = mat
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	return n


func _ball(r: float, mat: Material) -> MeshInstance3D:
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	m.radial_segments = 12
	m.rings = 6
	return _mesh(m, mat)


func _box(size: Vector3, mat: Material) -> MeshInstance3D:
	var m := BoxMesh.new()
	m.size = size
	return _mesh(m, mat)


## Shows for `seconds`, shrinking away.
func _brief(n: Node3D, seconds: float, to: Vector3) -> void:
	var t := n.create_tween()
	t.tween_property(n, "scale", to, seconds)
	t.tween_callback(n.queue_free)


func _up_for(dir: Vector3) -> Vector3:
	return Vector3.RIGHT if absf(dir.y) > 0.95 else Vector3.UP


func _draw_shot(who: int, a: Vector3, b: Vector3, normal: Vector3, kind: int) -> void:
	var c := shade_of(who)
	var dir := (b - a).normalized()
	var far := a.distance_to(b)
	_sound("ult_water_throw", null if who == my_id() else a, 0.0 if who == my_id() else 3.0, 1.8)
	if far > 0.2:
		# a line of the player's ink with a dark one under it, gone in a moment
		for k in 2:
			var w := 0.03 if k == 0 else 0.05
			var line := _box(Vector3(w, w, far), flat_mat(INK if k == 0 else c))
			add_child(line)
			line.look_at_from_position((a + b) * 0.5, b, _up_for(dir))
			if k == 0:
				line.global_position += Vector3.DOWN * 0.04
			_brief(line, 0.13, Vector3(0.05, 0.05, 1.0))
	var puff := _ball(0.11, flat_mat(PAPER))
	add_child(puff)
	puff.global_position = a
	_brief(puff, 0.07, Vector3.ONE * 0.1)
	if kind == NOTHING:
		return
	# the splash
	var col := INK
	match kind:
		ICE: col = Color(0.75, 0.95, 1.0)
		WIND: col = PAPER
		WATER: col = Color(0.3, 0.55, 1.0)
		BODY, TARGET: col = c
	for k in 5:
		var drop := _ball(0.05 + 0.02 * (k % 3), flat_mat(col))
		add_child(drop)
		drop.global_position = b
		var away := (normal + Vector3(randf() - 0.5, randf() - 0.3, randf() - 0.5) * 1.6).normalized()
		drop.create_tween().tween_property(drop, "global_position", b + away * randf_range(0.3, 0.7), 0.22)
		_brief(drop, 0.24, Vector3.ONE * 0.1)
	match kind:
		GROUND: _sound("earth_chip", b, -4.0, 1.3)
		ROCK: _sound("earth_chip", b, 2.0, 1.0)
		ICE: _sound("ice_shatter", b, -5.0, 1.5)
		WIND, WATER: _sound("steam_hiss", b, -4.0, 1.5)
	if kind == GROUND or kind == ROCK:
		_blot(b, normal, c, 8.0 if kind == GROUND else 1.5)


## A flat blot of ink where a shot landed.
func _blot(at: Vector3, normal: Vector3, c: Color, seconds: float) -> void:
	if normal.length() < 0.5:
		return
	var m := CylinderMesh.new()
	m.top_radius = 0.16
	m.bottom_radius = 0.16
	m.height = 0.02
	m.radial_segments = 9
	var n := _mesh(m, flat_mat(INK.lerp(c, 0.35)))
	add_child(n)
	n.global_transform = Transform3D(Fx.basis_from_up(normal), at + normal * 0.012)
	_blots.append(n)
	var t := n.create_tween()
	t.tween_interval(seconds)
	t.tween_property(n, "scale", Vector3.ONE * 0.02, 0.4)
	t.tween_callback(n.queue_free)
	_blots = _blots.filter(func(x): return is_instance_valid(x) and not x.is_queued_for_deletion())
	if _blots.size() > MAX_BLOTS:
		_blots.pop_front().queue_free()


# ---------------------------------------------------------------- the pistol in the hand

## An ink pistol: a fat glass bottle of the player's colour lying on a short brass barrel.
## Built looking along -Z, the grip at the origin.
func _new_gun(c: Color) -> Dictionary:
	var root := Node3D.new()
	root.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(root)
	var brass: Material = Style.wash_ex(Color(0.85, 0.62, 0.28), {"local": true})
	var dark: Material = Style.wash_ex(Color(0.27, 0.24, 0.34), {"local": true})
	var ink: Material = Style.wash_ex(c, {"local": true})
	var grip := _box(Vector3(0.05, 0.16, 0.07), dark)
	grip.position = Vector3(0, -0.03, 0.03)
	grip.rotation.x = 0.3
	root.add_child(grip)
	var frame := _box(Vector3(0.06, 0.06, 0.24), dark)
	frame.position = Vector3(0, 0.07, -0.07)
	root.add_child(frame)
	for part in [[0.03, 0.26, Vector3(0, 0.085, -0.28), brass], [0.046, 0.05, Vector3(0, 0.085, -0.41), brass],
			[0.055, 0.15, Vector3(0, 0.145, -0.07), ink], [0.035, 0.04, Vector3(0, 0.145, 0.025), brass]]:
		var tube := CylinderMesh.new()
		tube.top_radius = part[0]
		tube.bottom_radius = part[0]
		tube.height = part[1]
		tube.radial_segments = 12
		var n := _mesh(tube, part[3])
		n.position = part[2]
		n.rotation.x = PI * 0.5
		root.add_child(n)
	var muzzle := Node3D.new()
	muzzle.position = Vector3(0, 0.085, -0.45)
	root.add_child(muzzle)
	var bubble := _ball(1.15, flat_mat(Color(c.r, c.g, c.b, 0.22)))
	add_child(bubble)
	bubble.visible = false
	return {"root": root, "muzzle": muzzle, "bubble": bubble, "shade": c}


func _drop_gun(id: int) -> void:
	_guns[id]["root"].queue_free()
	_guns[id]["bubble"].queue_free()
	_guns.erase(id)


func _process(delta: float) -> void:
	super(delta)
	if not is_setup or player == null or not is_instance_valid(player):
		return
	for id in _guns.keys():
		if body_of(id) == null or not ids.has(id) or _guns[id]["shade"] != shade_of(id):
			_drop_gun(id)
	for id in ids:
		var b = body_of(id)
		if b == null:
			continue
		if not _guns.has(id):
			_guns[id] = _new_gun(shade_of(id))
		var gun: Dictionary = _guns[id]
		var dir: Vector3 = b.cam_forward()
		var first: bool = id == my_id() and player.view != null and player.view.on
		var size := 0.55 if first else 1.0
		var kick := 0.0
		if id == my_id():
			kick = clampf(_cool / GAP, 0.0, 1.0)
			if _reload > 0.0:
				kick = 2.0                    # tipped up while it fills
		var at: Vector3 = b.hand_position()
		var turn := Basis.looking_at(dir, _up_for(dir)) * Basis(Vector3.RIGHT, 0.35 * kick)
		gun["root"].global_transform = Transform3D(turn.scaled(Vector3.ONE * size), at)
		var bubble: Node3D = gun["bubble"]
		bubble.visible = phase == "play" and not first and float(safe.get(id, 0.0)) > 0.0
		bubble.global_position = b.visual_position()


# ---------------------------------------------------------------- alone: the targets

func _show_targets(yes: bool) -> void:
	if yes and _targets.is_empty():
		for i in 4:
			var root := Node3D.new()
			add_child(root)
			var mat := flat_mat(PAPER)
			var m := CapsuleMesh.new()
			m.radius = 0.4
			m.height = 1.8
			var body := _mesh(m, Style.wash_ex(Color(0.93, 0.86, 0.7), {"local": true}))
			body.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_INHERIT
			root.add_child(body)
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


func _hit_target(i: int) -> void:
	var t: Dictionary = _targets[i]
	t["marks"] = int(t["marks"]) + 1
	t["mat"].albedo_color = [PAPER, GOLD, RED, RED][mini(int(t["marks"]), 3)]
	if int(t["marks"]) < HITS:
		_hit_mark(WHITE, false)
		_sound("ui_select")
		return
	_hit_mark(GOLD, true)
	_sound("tt_gate")
	flash("TARGET OUT  +1", Color(0.6, 1.0, 0.6))
	add_score(my_id(), 1.0)
	t["node"].visible = false
	t["back"] = 1.0
	_new_place(i)


# ---------------------------------------------------------------- HUD

func hud_hint() -> String:
	if float(safe.get(my_id(), 0.0)) > 0.0:
		return "PROTECTED %.1f s · until you fire" % float(safe[my_id()])
	return "%s: fire   ·   3 hits take a player out   ·   first to %d" % [_key(), SOLO_GOAL if _solo_round else GOAL]


func markers() -> Array:
	var out := []
	if phase != "play":
		return out
	for id in ids:
		var b = body_of(id)
		if id != my_id() and b != null and player.global_position.distance_to(b.global_position) > FAR_MARK:
			out.append([b.global_position + Vector3.UP * 2.0, shade_of(id), name_of(id)])
	return out


## Hits taken, as three blots: filled = a hit.
func _pips(mid: Vector2, n: int, r: float, gap: float) -> void:
	for i in HITS:
		var at := (mid + Vector2((i - (HITS - 1) * 0.5) * gap, 0)) * _s
		_canvas.draw_circle(at, (r + 1.8) * _s, INK)
		_canvas.draw_circle(at, r * _s, RED if i < n else PAPER)


func _draw_hud() -> void:
	rules = [
		"%s fires. Three hits take a player out: +1, and they start again clean." % _key(),
		"Rock and ice stop shots, so build cover. Ice breaks at the second one; fire melts it.",
		"An updraft or a geyser stops shots too. First to %d, or most when the time is up." % GOAL,
	]
	super()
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
	# shots left, right of the crosshair
	for i in SHOTS:
		var full := i < ammo
		if _reload > 0.0:
			full = i < int(SHOTS * (1.0 - _reload / RELOAD))
		var r := Rect2((c + Vector2(34, 16 - i * 7.0)) * _s, Vector2(9, 4) * _s)
		_canvas.draw_rect(r.grow(1.4 * _s), INK)
		_canvas.draw_rect(r, (GOLD if _reload <= 0.0 else Color(0.7, 0.7, 0.75)) if full else Color(0.35, 0.33, 0.4))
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


func log_extra() -> String:
	return "marks=%s shots=%d" % [str(marks), shot_no]

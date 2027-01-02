extends "res://scripts/dev/capture.gd"
## Scripted players for the prototype modes (scripts/modes/): proves that a round starts,
## scores and ends the same on two machines, and takes the shots for the contact sheets.
## These are puppets on rails (they are put where they need to be and call the same Fx functions
## the kits call); they prove the RULES and the SYNC, not that a mode is fun.
##
##   host : <godot> --path . -- --host --port=25031 --noupnp --name=Ana --mode=hotfoot --lobby=4 --roundtime=40 \
##              --run=res://tools/mode_bot.gd --out=<dir> [--shots]
##   guest: <godot> --path . -- --join=127.0.0.1:25031 --noupnp --name=Ben \
##              --run=res://tools/mode_bot.gd --out=<dir> [--shots]       (it follows the host's mode)
##   solo : <godot> --path . -- --solo --mode=wake --run=res://tools/mode_bot.gd --out=<dir>
## 1v1 or 2v2 (--mode=1v1, --mode=2v2) alone runs a list of checks first and needs --roundtime=90 (see the end of this file).
## Put --audio-driver Dummy before the "--", and --headless when no pictures are wanted.
## 1v1 with a third copy: it has to watch.  --leave=S: this copy quits S s into the round.  --rounds=N: stay
## for N rounds.  2v2: four copies; start one of them late to see it join in the middle of a round.
## Ends by itself after the first round's result card. Log lines: "GM ..." (from the mode) and "BOT ...".

const FxLib = preload("res://scripts/fx.gd")
const Modes = preload("res://scripts/modes/modes.gd")

var out := ""
var shots := false
var role := "solo"
var mode
var t := 0.0                # seconds of play this round
var step := 0
var _next := 0.0
var _charge := 0.0
var _dir := Vector3.ZERO
var _shot_n := 0
var _shot_at := [3.0, 12.0, 22.0]
var _over_shot := false
var _wait_shot := false
var _ang := 0.0
var _rounds := 0


func arg(prefix: String, fallback: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with(prefix):
			return a.substr(prefix.length())
	return fallback


func run() -> void:
	out = arg("--out=", "")
	shots = "--shots" in OS.get_cmdline_user_args()
	role = "host" if "--host" in OS.get_cmdline_user_args() else ("guest" if arg("--join=", "") != "" else "solo")
	if shots:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_size(Vector2i(1600, 900))
		DisplayServer.window_set_position(Vector2i(40 if role != "guest" else 1700, 60))
	await wait(1.0)
	mode = main.mode
	if mode == null or mode.get("mode_id") == null:
		print("BOT no prototype mode here (", Modes.current_id(), ")")
		if role != "guest":
			finish()          # (a guest is about to be reloaded into the host's mode, and this script with it)
		return
	var els := {"hotfoot": ["earth", "fire"], "wellspring": ["ice", "fire"], "keystone": ["air", "earth"], "wake": ["air", "water"],
		"inkshot": ["earth", "fire"]}
	player().set_element(els[mode.mode_id][1 if role == "guest" else 0])
	player().infinite_energy = true
	print("BOT ", role, " in ", mode.mode_id, " as ", player().el_name)
	get_tree().physics_frame.connect(_tick)


func _put(pos: Vector3, vel := Vector3.ZERO) -> void:
	player().global_position = pos
	player().velocity = vel


func _snap(name: String) -> void:
	if not shots or out == "":
		return
	await shot("%s/%s_%s_%s.png" % [out, mode.mode_id, role, name])


func _tick() -> void:
	var dt := 1.0 / 60.0
	if mode.phase == "wait" and not _wait_shot and mode.time_left < 2.5 and mode.is_setup:
		_wait_shot = true
		_snap("0wait")
	if mode.phase == "over":
		if not _over_shot:
			_over_shot = true
			_rounds += 1
			print("BOT ", role, " saw the result: ", mode.winner_text(), " scores=", mode._score_log())
			if _rounds < int(arg("--rounds=", "1")):
				return
			await wait(1.5)
			await _snap("9over")
			await wait(1.0)
			finish()
		return
	_over_shot = false
	if _rounds > 0 and mode.mode_id == "inkshot" and role == "host" and mode.phase == "count" and once("next"):
		check(mode.members(0).size() == 1 and mode.members(1).size() == 1, "the next round has both sides filled", mode.sides)
	if mode.mode_id == "inkshot" and mode.team_size == 2 and role == "host" and mode.phase == "wait" and mode.ids.size() > 2 and once("lobby"):
		_lobby()
	if mode.phase != "play":
		t = 0.0
		_late = mode.phase != "count"
		return
	t += dt
	if t > float(arg("--leave=", "1e9")) and once("leave"):
		print("BOT ", role, " leaves")
		finish()
		return
	if _shot_n < _shot_at.size() and t >= _shot_at[_shot_n]:
		_shot_n += 1
		_snap("%dplay" % _shot_n)
	match mode.mode_id:
		"hotfoot": _hotfoot(dt)
		"wellspring": _wellspring(dt)
		"keystone": _keystone(dt)
		"wake": _wake(dt)
		"inkshot": _inkshot(dt)


# ---------------------------------------------------------------- hotfoot
# Host (earth) stands on rock it built, then on an ice floe. Guest (fire) hangs in the air, touches
# down now and then (burns), and at 14 s melts the floe under the host (the host burns).

var _perch := Vector3.ZERO
var _floe := Vector3.ZERO

func _hotfoot(_dt: float) -> void:
	var c: Vector3 = mode.centre
	var root: Node = player().structures_root
	if role != "guest":
		if step == 0:
			step = 1
			_perch = mode.ground_at(c + Vector3(6, 0, 0)) + Vector3.UP * 6.0
			FxLib.box_structure(root, Transform3D(Basis.IDENTITY, _perch - Vector3.UP * 3.0), Vector3(4, 6, 4), "earth", 150.0, -1.0, "pillar")
			_put(_perch + Vector3.UP * 1.0)
		elif step == 1 and t > 9.0:
			step = 2
			_floe = mode.ground_at(c + Vector3(-8, 0, 4))
			FxLib.disc_structure(root, _floe + Vector3.UP * 0.04, 5.0, 0.1, "ice", 40.0, "sheet")
			_put(_floe + Vector3.UP * 1.1)
	else:
		var hang: Vector3 = mode.ground_at(c + Vector3(-8, 0, 12)) + Vector3.UP * 7.0
		if t > _next:
			_next = t + 6.0
			_put(hang - Vector3.UP * 6.0)          # down onto the bare ground
			step += 1
			if step == 3:
				# melt whatever ice is near the host's floe
				FxLib.damage_radius(get_tree(), mode.ground_at(c + Vector3(-8, 0, 4)), 7.0, 60.0, "fire")
				print("BOT guest melted the floe")
		elif t > _next - 4.5:
			_put(hang)


# ---------------------------------------------------------------- wellspring
# Host (ice) goes round four wells freezing them; guest (fire) follows two wells behind, melting and boiling.
# The fifth well is left to the cap test: the host puts rock in it at once (the spring must break
# through 20 s later: "GM wellspring burst"), then a rink, and blows that out as an air hero.

var _cap := 0

func _wellspring(_dt: float) -> void:
	if mode.wells.is_empty():
		return
	var n: int = mode.wells.size() - 1
	if role != "guest":
		var last: Vector3 = mode.wells[n].pos
		if _cap == 0 and t > 1.0:
			_cap = 1
			FxLib.box_structure(player().structures_root, Transform3D(Basis.IDENTITY, last + Vector3.UP), Vector3(3, 2, 3), "earth", 150.0, -1.0, "pillar")
			print("BOT capped the last well")
		elif _cap == 1 and t > 24.0:
			_cap = 2
			FxLib.disc_structure(player().structures_root, last + Vector3.UP * 0.04, 4.0, 0.1, "ice", 20.0, "sheet")
			print("BOT laid a rink in the last well")
		elif _cap == 2 and t > 27.0:
			_cap = 3
			player().set_element("air")
			player().fx_event("dash", [last + Vector3(-5, 1, 0), Vector3.RIGHT, 30.0])
			print("BOT blew on the last well: ", mode.log_extra())
		elif _cap == 3 and t > 28.0:
			_cap = 4
			print("BOT the last well after the gust: ", mode.log_extra())
	if t < _next or _cap > 2:
		return
	_next = t + 2.5
	var i := (step + (0 if role != "guest" else n - 2)) % n
	step += 1
	var at: Vector3 = mode.wells[i].pos
	_put(at + Vector3.UP * 1.2)
	if player().el_name == "ice":
		FxLib.damage_radius(get_tree(), at, 5.0, 0.0, "ice")
		if step % 2 == 0:
			FxLib.disc_structure(player().structures_root, at + Vector3.UP * 0.04, 5.0, 0.1, "ice", 20.0, "sheet")
	else:
		FxLib.damage_radius(get_tree(), at, 6.0, 60.0, "fire")


# ---------------------------------------------------------------- keystone
# Both run into the stone towards the ring they score in; the host three times as often.

func _keystone(dt: float) -> void:
	if mode.goals.is_empty():
		return
	var ball: Vector3 = mode.ball_view.global_position
	var target: Vector3 = mode.goals[1 - mode.side_of(mode.my_id())]
	if _charge > 0.0:
		_charge -= dt
		_put(player().global_position + _dir * 26.0 * dt, _dir * 26.0)
		return
	if t < _next:
		return
	_next = t + (1.4 if role != "guest" else 4.2)
	_dir = target - ball
	_dir.y = 0.0
	_dir = _dir.normalized()
	_put(ball - _dir * 7.0 + Vector3.UP * 0.2, _dir * 26.0)
	_charge = 0.4


# ---------------------------------------------------------------- wake
# The leader flies a circle. The chaser goes ring to ring, and lets every fifth one fade.

func _wake(dt: float) -> void:
	if not mode.go:
		return
	if mode.leader == mode.my_id():
		_ang += 16.0 / 26.0 * dt
		var c: Vector3 = mode.centre
		var tan := Vector3(-sin(_ang), 0, cos(_ang))
		_put(c + Vector3(cos(_ang) * 26.0, 7.0 + 3.0 * sin(_ang * 3.0), sin(_ang) * 26.0), tan * 16.0)
		return
	for r in mode.rings:
		if r.idx == mode.next_idx:
			if r.idx % 5 == 4:
				_put(player().global_position, Vector3.ZERO)      # lets it fade
				return
			var to: Vector3 = r.pos - player().global_position
			var go := minf(to.length(), 45.0 * dt)
			_put(player().global_position + to.normalized() * go, to.normalized() * 30.0)
			return
	_put(player().global_position, Vector3.ZERO)


# ---------------------------------------------------------------- inkshot
# TWO COPIES (use --roundtime=40). They stand 12 m apart and shoot at each other, the host three times as
# often; nobody scores more than 3 before 15 s, and nobody fires from then to 31 s, so that the round lasts.
#   4 s   the host puts rock between them, at 12 s ice: no hit gets through until it is shot to pieces
#   16 s  the guest goes to a chest: both machines must agree which gun it has now
#   24 s  the guest (fire) uses the ultimate: on the host's machine its flames must stop shots
# ALONE: _bench() checks R, the cover, the chests and the guns one by one, then shoots at the targets.
# Every check is one line, "BOT OK ..." or "BOT FAIL ...".

var _cover := 0
var _late := true          # the round was already going when this copy came
var _busy := false
var _told := {}
var _flames := {}          # phase of the other's fire ultimate -> [shots stopped, shots tried]


func check(ok: bool, what: String, got = "") -> void:
	print("BOT ", "OK   " if ok else "FAIL ", what, "" if str(got) == "" else "   (%s)" % str(got))


func once(key: String) -> bool:
	if _told.has(key):
		return false
	_told[key] = true
	return true


func _aim(at: Vector3) -> void:
	var p = player()
	var eye: Vector3 = p.cam.global_position + p.cam_forward() * p.arm.get_hit_length()
	var d: Vector3 = (at - eye).normalized()
	p.yaw = atan2(-d.x, -d.z)
	p.pitch = asin(clampf(d.y, -1.0, 1.0))


func _other() -> int:
	for id in mode.ids:
		if id != mode.my_id() and mode.body_of(id) != null and int(mode.sides.get(id, -1)) == 1 - mode.my_side():
			return id
	return 0


## 2v2, the host, waiting with three players: how they are spread, and moving them.
func _lobby() -> void:
	await wait(0.5)
	check(mode.members(0).size() + mode.members(1).size() == 3 and absi(mode.members(0).size() - mode.members(1).size()) == 1,
		"three players: two against one", mode.sides)
	var was: Dictionary = mode.sides.duplicate()
	var two: int = 0 if mode.members(0).size() == 2 else 1
	var one: int = mode.members(1 - two)[0]
	check(mode.worth(one) == 2 and mode.worth(mode.members(two)[0]) == 1, "the one alone counts double")
	mode.move_player(one)
	check(mode.sides[one] == two and mode.members(two).size() == 2, "moved to a full team: changes places", mode.sides)
	mode.move_player(one)
	check(mode.sides[one] == 1 - two and mode.members(0).size() + mode.members(1).size() == 3, "...and back", [was, mode.sides])


## 2v2. Mates stand in one line, the front one between the other and the enemies, 12 m away: every shot of the
## one behind has to go through the mate. The host also claims a hit on its mate that it must refuse.
func _teams(foe: int) -> void:
	var p = player()
	var side: int = mode.my_side()
	var line: Array = mode.members(side)
	var slot := line.find(mode.my_id())
	var x := (6.0 + 3.0 * slot) * (1.0 if side == 0 else -1.0)
	if _late and t > 0.3 and once("late"):
		check(mode.members(0).size() == 2 and mode.members(1).size() == 2 and side >= 0, "the late one is in the smaller team", mode.sides)
		check(mode.weapon == "sidearm" and mode.chests.known, "...with a gun, and knows the chests", mode.chests.items.size())
		var near := 1e9
		for id in mode.members(1 - side):
			near = minf(near, mode.body_of(id).global_position.distance_to(p.global_position))
		check(near > 15.0, "...and came in away from the enemies", near)
	if t > 1.0:
		_put(mode.ground_at(mode.centre + Vector3(x, 0, 0), 8.0) + Vector3.UP)
	if foe == 0 or t < 2.0:
		return
	_aim(mode.body_of(foe).global_position)
	var mate := 0
	for id in line:
		if id != mode.my_id() and mode.body_of(id) != null:
			mate = id
	if mate != 0 and role == "host" and t > 4.0 and once("through"):
		var at: Vector3 = mode.body_of(mate).visual_position()
		var from: Vector3 = at + Vector3(4, 0, 0)
		var res: Dictionary = mode._first(from, at - Vector3(30, 0, 0))
		check(res["kind"] != mode.BODY or res["who"] != mate, "a shot goes through a team mate", res["who"])
		var before := [mode.marks.get(mate, 0), mode.team_scores.duplicate()]
		mode.marks[mate] = 5
		mode.safe[mate] = 0.0
		mode.shot_no += 1
		mode.claim("hit", [mode.shot_no, mode.round_no, "longshot", [[mate, 1, 5.0, false]]])
		check(mode.marks[mate] == 5 and mode.team_scores == before[1], "...and the host refuses a hit on one", mode.marks[mate])
		mode.marks[mate] = before[0]
	if mate != 0 and t > 5.0 and once("tag"):
		var tag = main.net.peers[mate]["puppet"].tag if main.net.peers.has(mate) else null
		var other = main.net.peers[foe]["puppet"].tag if main.net.peers.has(foe) else null
		check(tag != null and tag.no_depth_test and other != null and not other.no_depth_test, "the mate's name shows through walls, the enemy's does not")
	if t > _next and mode._cool <= 0.0 and mode._reload <= 0.0 and mode.ammo > 0 and mode.team_scores[side] < 6:
		_next = t + 1.2 + 0.4 * slot
		mode.fire()


func _inkshot(_dt: float) -> void:
	if role == "solo" and once("bench"):
		_busy = true
		_bench()
	if _busy:
		return
	var p = player()
	if mode.watching():
		if t > 4.0 and once("watch"):
			var b = mode.body_of(mode.watched)
			check(b != null and b.global_position.distance_to(p.global_position) < 4.0, "the third one watches a player", mode.name_of(mode.watched))
			var n: int = mode.shot_no
			Input.action_press("shoot")
			await wait(0.3)
			Input.action_release("shoot")
			check(mode.shot_no == n, "...and cannot shoot")
		return
	var foe := _other()
	if role != "solo" and mode.team_size == 2:
		_teams(foe)
		return
	if role == "host" and t > 6.0 and mode.ids.size() > 2 and once("hidden"):
		for id in mode.ids:
			if mode.sides[id] < 0:
				check(not mode.body_of(id).visible, "a watcher is out of sight", mode.name_of(id))
	if role != "solo":
		_duel(foe)
	var away: bool = role == "guest" and ((t > 16.0 and t < 18.0) or (t > 24.0 and t < 31.0))
	if away:
		return
	var side := -6.0 if role == "guest" else 6.0
	_put(mode.ground_at(mode.centre + Vector3(side if role != "solo" else 0.0, 0, 0), 8.0) + Vector3.UP * 1.0)
	if role == "solo" and t > 1.0 and mode._targets.size() > 0 and mode._targets[0]["node"].visible and once("heads"):
		_heads_check()
	if foe != 0 and t > 3.0 and once("foe head"):
		var him = mode.body_of(foe)
		var head: Vector3 = mode._head_of(foe, him)
		var up: Vector3 = head - him.visual_position()
		check(mode._heads[foe][1] != null and up.y > 0.3 and up.length() < 1.5, "the other player's head is found", up)
	var aim = mode.body_of(foe).global_position if foe != 0 else null
	for g in mode._targets:
		if aim == null and g["node"].visible:
			aim = g["node"].global_position
	if aim == null:
		return
	_aim(aim)
	var enough: bool = role != "solo" and t < 31.0 and (t > 15.0 or float(mode.scores.get(mode.my_id(), 0.0)) >= 3.0)
	if t > maxf(_next, 0.6) and not enough and mode._cool <= 0.0 and mode._reload <= 0.0 and mode.ammo > 0:
		_next = t + (1.1 if role == "guest" else 0.36)
		mode.fire()


func _duel(foe: int) -> void:
	var p = player()
	if t > 3.0 and once("chests"):
		check(mode.chests.known and mode.chests.items.size() >= 12, "%s knows the chests" % role, mode.chests.items.size())
	if role == "host":
		if _cover < 2 and t > [4.0, 12.0][_cover]:
			var at: Vector3 = mode.ground_at(mode.centre, 8.0) + Vector3.UP * 1.5
			FxLib.box_structure(p.structures_root, Transform3D(Basis.IDENTITY, at), Vector3(0.8, 4, 6),
				["earth", "ice"][_cover], [60.0, 100.0][_cover], 30.0, ["pillar", "wall"][_cover])
			_cover += 1
			print("BOT cover ", _cover, " up, scores=", mode._score_log())
		if foe != 0 and t > 18.0 and once("gun"):
			check(mode.holding(foe) != "sidearm", "the host sees the guest's gun from the chest", mode.holding(foe))
		if foe != 0 and t > 24.0:
			_shoot_at_flames(mode.body_of(foe))
		if t > 31.0 and once("flames"):
			for ph in ["rise", "dive"]:
				var n: Array = _flames.get(ph, [0, 0])
				check(n[1] > 0 and n[0] == n[1], "fire's ultimate stops shots in its %s" % ph, n)
		return
	if t > 16.0 and t < 18.0:
		var near := -1
		for i in mode.chests.items.size():
			if mode.chests.is_full(i) and (near < 0 or _to_chest(i) < _to_chest(near)):
				near = i
		if near >= 0 and once("go"):
			_put(mode.chests.items[near]["at"] + Vector3.UP)
	elif t > 18.0 and once("got"):
		check(mode.weapon != "sidearm", "the guest got a gun from a chest", mode.weapon)
	elif t > 24.0 and once("ult"):
		p.ult.charge = 100.0
		check(p.ult.start_ult(), "the guest's ultimate starts")


func _to_chest(i: int) -> float:
	return mode.chests.items[i]["at"].distance_to(mode.centre)


## Would a shot at the other player be stopped by the flames? Asked every tick; nothing is fired.
func _shoot_at_flames(b) -> void:
	var bird = b.get_node_or_null("UltFireRemote")
	if bird == null or not bird.phase in ["rise", "dive"]:
		return
	var from: Vector3 = player().global_position + Vector3.UP * 0.5
	var to: Vector3 = b.visual_position()
	if from.distance_to(to) < 3.0 or not player().ray(from, to).is_empty():
		return
	var n: Array = _flames.get(bird.phase, [0, 0])
	n[1] += 1
	if mode._first(from, to)["kind"] == mode.FIRE:
		n[0] += 1
	_flames[bird.phase] = n


func _bench() -> void:
	var p = player()
	var Settings = load("res://scripts/ui/settings/settings.gd")
	var Arsenal = load("res://scripts/weapons/arsenal.gd")
	var stand: Vector3 = mode.ground_at(mode.centre, 8.0) + Vector3.UP * 1.0
	mode._show_targets(false)          # nothing may walk into the line of fire
	_put(stand)
	await wait(0.5)

	# R reloads, and moves nobody
	var key := InputEventKey.new()
	key.physical_keycode = KEY_R
	check(InputMap.event_is_action(key, "reload") and not InputMap.event_is_action(key, "respawn"), "R is the reload key, not respawn")
	mode.ammo = 3
	mode._quiet = 0.0
	var was: Vector3 = p.global_position
	key.pressed = true
	Input.parse_input_event(key)
	await wait(0.1)
	check(mode._reload > 0.0, "R starts a reload of a part-empty magazine", mode.ammo)
	var up: InputEventKey = key.duplicate()
	up.pressed = false
	Input.parse_input_event(up)
	await wait(1.3)
	check(mode.ammo == mode.mag(), "...which fills it", mode.ammo)
	check(p.global_position.distance_to(was) < 1.0, "...and the player stays where they are", p.global_position.distance_to(was))
	var kept: Dictionary = Settings.binds.duplicate(true)
	Settings.binds = {"respawn": ["k:%d" % KEY_R, "k:%d" % KEY_P]}
	Settings._settle_old_binds()
	check(Settings.binds["respawn"] == ["k:%d" % KEY_P], "an old saved R for respawn is dropped", Settings.binds["respawn"])
	Settings.binds = kept
	mode._hunted_at = Time.get_ticks_msec()
	check(not mode.may_respawn(), "no respawn right after a hit")
	mode._hunted_at = -100000
	check(mode.may_respawn(), "...and one is allowed otherwise")

	# how much the cover takes
	for row in [["earth", "pillar", 240.0, "sidearm", 16], ["ice", "wall", 100.0, "sidearm", 5], ["earth", "pillar", 240.0, "longshot", 8]]:
		mode._equip(row[3])
		var at: Vector3 = mode.ground_at(stand + Vector3(0, 0, -8), 8.0) + Vector3.UP * 2.0
		var s = FxLib.box_structure(p.structures_root, Transform3D(Basis.IDENTITY, at), Vector3(5, 5, 1.5), row[0], row[2], -1.0, row[1])
		await wait(0.3)
		var n := 0
		var tries := 0
		while is_instance_valid(s) and not s.dying and tries < 40:
			var left: float = s.hp
			_put(stand)
			_aim(at)
			await get_tree().physics_frame
			await get_tree().process_frame
			mode.ammo = 2
			mode._cool = 1.0          # so that the mode itself does nothing with the gun
			mode._reload = 0.0
			mode._zoom = 1.0          # the longshot without its spread
			mode.fire()
			if not is_instance_valid(s) or s.dying or s.hp < left:      # shots that land: the view may still be turning
				n += 1
			tries += 1
		check(n == row[4], "%s shots to break %s %s: %d" % [row[3], row[0], row[1], row[4]], n)
		await wait(0.5)

	# a blast is one hit, whatever lands
	check(Arsenal.points("scatter", 8, 5.0) == 3 and Arsenal.points("scatter", 1, 5.0) == 1 and Arsenal.points("scatter", 8, 23.0) <= 1
		and Arsenal.points("sidearm", 1, 100.0) == 2, "the points of a hit")

	# the chests
	var chests = mode.chests
	var better := 0
	for it in chests.items:
		better += 1 if it["tier"] > 1 else 0
		check(chests._is_good(it["at"], false), "chest at %s has room round it" % str(it["at"]))
	check(chests.items.size() >= 15 and better >= 4, "chests on the map, and better ones", [chests.items.size(), better])
	for i in chests.items.size():
		mode._equip("sidearm")
		var mid: Vector3 = chests.items[i]["at"] + Vector3.UP
		for k in range(-4, 5):        # through it at 72 m/s
			_put(mid + Vector3(1.2 * k, 0, 0), Vector3(72, 0, 0))
			await get_tree().physics_frame
		check(not chests.is_full(i) and mode.weapon == chests.items[i]["gun"], "flying through place %d gives the gun it shows" % i, mode.weapon)
	# a blow: it pulls the player onto a target and takes a heart and a half; out of reach it takes nothing
	mode._equip("sidearm")
	for row in [[5.0, 3], [12.0, 0]]:
		mode._show_targets(true)
		_put(stand)
		await wait(0.9)
		var g: Dictionary = mode._targets[0]
		for o in mode._targets:
			o["node"].visible = false
			o["back"] = INF
		mode.set_physics_process(true)
		g["base"] = stand + Vector3(0, 0, -float(row[0]))
		g["side"] = Vector3.ZERO
		g["hop"] = false
		g["back"] = 0.0
		g["marks"] = 0
		await wait(0.15)
		_aim(g["node"].global_position)
		await get_tree().physics_frame
		mode._blow = 0.0
		mode.melee()
		await wait(0.3)
		check(int(g["marks"]) == row[1], "a blow from %d m takes %d points" % row, [g["marks"], g["node"].global_position.distance_to(p.global_position)])
	mode._show_targets(false)
	_put(stand)
	mode.ammo = 1
	mode.reserve = 0
	mode._cool = 0.0
	_put(stand)
	mode.fire()
	await wait(1.6)
	check(mode.weapon == "sidearm", "an empty gun is dropped for the sidearm", mode.weapon)
	for id in Arsenal.LIST:
		mode._equip(id)
		await wait(0.3)
		_snap("gun_" + id)
		await wait(0.3)
	mode._equip("sidearm")
	mode._show_targets(true)
	_busy = false


## A shot at a head takes half as much again, one at the body does not; the scatter has no such thing.
func _heads_check() -> void:
	var c: Vector3 = mode._targets[0]["node"].global_position
	var high: Vector3 = c + Vector3.UP * mode.TARGET_HEAD
	var side := Vector3(3, 0, 0)
	check(mode._first(high + side, high - side).get("head", false), "a shot at a target's head is a headshot")
	check(not mode._first(c + side, c - side).get("head", false), "one at its middle is not")
	var got: Array = []
	for g in ["sidearm", "repeater", "scatter", "longshot"]:
		got.append([mode.Arsenal.points(g, 99 if g == "scatter" else 1, 3.0), mode.Arsenal.points(g, 99 if g == "scatter" else 1, 3.0, true)])
	check(got == [[2, 3], [1, 2], [3, 3], [4, 6]], "points for body and head", got)
	var me: Vector3 = mode._head_of(mode.my_id(), player()) - player().visual_position()
	check(mode._heads[mode.my_id()][1] != null and me.y > 0.3, "the hero's head is found", me)

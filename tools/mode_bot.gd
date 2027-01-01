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
			print("BOT ", role, " saw the result: ", mode.winner_text(), " scores=", mode._score_log())
			await wait(1.5)
			await _snap("9over")
			await wait(1.0)
			finish()
		return
	if mode.phase != "play":
		t = 0.0
		return
	t += dt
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
# Both stand 12 m apart and shoot at each other, the host three times as often. At 4 s the host puts
# rock between them, at 12 s ice: nobody may be hit through either until it is shot to pieces.
# Alone: shoots at the moving targets.

var _cover := 0

func _inkshot(_dt: float) -> void:
	var p = player()
	var side := -6.0 if role == "guest" else 6.0
	_put(mode.ground_at(mode.centre + Vector3(side if role != "solo" else 0.0, 0, 0), 8.0) + Vector3.UP * 1.0)
	if role == "host" and _cover < 2 and t > [4.0, 12.0][_cover]:
		var at: Vector3 = mode.ground_at(mode.centre, 8.0) + Vector3.UP * 1.5
		FxLib.box_structure(p.structures_root, Transform3D(Basis.IDENTITY, at), Vector3(0.8, 4, 6),
			["earth", "ice"][_cover], [60.0, 1.0][_cover], 30.0, ["pillar", "wall"][_cover])
		_cover += 1
		print("BOT cover ", _cover, " up, scores=", mode._score_log())
	var aim = null
	for id in mode.ids:
		var b = mode.body_of(id)
		if id != mode.my_id() and b != null:
			aim = b.global_position
	for g in mode._targets:
		if aim == null and g["node"].visible:
			aim = g["node"].global_position
	if aim == null:
		return
	var eye: Vector3 = p.cam.global_position + p.cam_forward() * p.arm.get_hit_length()
	var d: Vector3 = (aim - eye).normalized()
	p.yaw = atan2(-d.x, -d.z)
	p.pitch = asin(clampf(d.y, -1.0, 1.0))
	if t > maxf(_next, 0.6) and mode._cool <= 0.0 and mode._reload <= 0.0 and mode.ammo > 0:
		_next = t + (1.1 if role == "guest" else 0.36)
		mode.fire()

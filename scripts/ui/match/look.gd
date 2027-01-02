extends RefCounted
## The half of the match HUD that is not its style: the crosshair of every gun, hit marks, where a hit came from,
## the marks in the world, and the contents of the scoreboard. look_b.gd draws the rest.

const Kit = preload("res://scripts/ui/match/kit.gd")
const Icons = preload("res://scripts/ui/match/icons.gd")
const Arsenal = preload("res://scripts/weapons/arsenal.gd")

const BAD := Kit.BAD
const COLUMNS := [["OUTS", "outs"], ["DOWNS", "lost"], ["CHESTS", "chests"]]
const MARGIN := 84.0               # marks at the edge of the screen keep this far from it
const PLATE_FAR := 60.0

var INK: Color:                    # the scheme's (schemes.gd)
	get: return Kit.INK
var PAPER: Color:
	get: return Kit.PAPER
var GOLD: Color:
	get: return Kit.GOLD

var hud
var st
var portraits
var k := Kit.new()
var W := 1280.0
var H := 720.0
var x0 := 24.0
var x1 := 1256.0

var hp_shown := 6.0                # runs after the real one, so that a loss can be seen
var energy_shown := 1.0
var spread_shown := 0.0
var board_t := 0.0
var _sight := {}                   # player -> [clear line of sight, when asked, how much of the plate shows]


func tick(delta: float) -> void:
	var hp: float = st.people[st.eye]["hp"] if st.people.has(st.eye) else 6.0
	hp_shown = hp if hp > hp_shown else move_toward(hp_shown, hp, delta * (10.0 if st.t - st.hp_at > 0.18 else 0.0))
	energy_shown = lerpf(energy_shown, st.energy, 1.0 - exp(-16.0 * delta))
	if absf(energy_shown - st.energy) < 0.004:
		energy_shown = st.energy
	spread_shown = lerpf(spread_shown, st.spread, 1.0 - exp(-24.0 * delta))
	board_t = move_toward(board_t, 1.0 if hud.held and st.phase != "over" else 0.0, delta / 0.12)


func face(id: int) -> Texture2D:
	var q: Dictionary = st.people.get(id, {})
	return portraits.face(q["el"], q["skin"], q["parts"]) if q.has("el") and q["el"] != "" else null


# ---- what each canvas shows; drawn again when it changes ----

func top_key() -> Array:
	var out := [st.phase, int(ceil(st.time_left)), st.points, st.goal, st.solo, st.telling()]
	for s in 2:
		for id in st.sides[s]:
			var q: Dictionary = st.people[id]
			out.append_array([id, q["name"], q["hp"], q["safe"] > 0.0, q["el"], face(id) != null])
	return out


func foot_key() -> Array:
	var out := [st.eye, st.watching, st.people[st.eye]["hp"] if st.people.has(st.eye) else 0, snappedf(st.people[st.eye]["safe"], 0.05) if st.people.has(st.eye) else 0.0, snappedf(hp_shown, 0.02), st.kit.size()]
	if st.people.has(st.eye):
		out.append_array([face(st.eye) != null, st.people[st.eye]["el"], st.people[st.eye]["name"], st.people[st.eye]["side"]])
	return out


func energy_key() -> Array:
	return [roundi(energy_shown * 168.0), st.endless, st.watching, st.kit.size(), st.eye]


func gun_key() -> Array:
	return [st.gun, st.ammo, st.reserve, st.reload if st.reload >= 0.0 else -1.0, portraits.gun(st.gun) != null, st.watching, st.kit.size()]


func kit_key() -> Array:
	var out := [st.watching, roundi(st.ult * 100.0), st.ult_state, st.key("LMB"), st.key("X"), st.key("Q"), st.people[st.me]["el"] if st.people.has(st.me) else ""]
	for a in st.kit:
		out.append_array([snappedf(a[2], 0.04), a[3]])
	return out


func feed_key() -> Array:
	return [st.feed.size(), st.phase, hud.roster, st.feed[-1]["at"] if not st.feed.is_empty() else 0.0]


func big_key() -> Array:
	var out := [st.phase, int(ceil(st.time_left)) if st.phase != "play" or board_t > 0.0 else 0, board_t, st.people.size(), st.points, st.telling(), st.t - st.out_at < 2.4, st.hit_kind == 3 and st.t - st.hit_at < 1.5]
	for id in st.people:
		out.append(face(id) != null)
	return out


func busy(n: String) -> bool:
	match n:
		"top":
			return st.t - maxf(st.score_at[0], st.score_at[1]) < 0.7 or st.t - st.phase_at < 0.5
		"foot":
			return st.t - st.hp_at < 0.7 or (st.people.has(st.eye) and st.people[st.eye]["hp"] <= 2)
		"kit":
			return st.t - st.ult_at < 0.6
		"gun":
			return st.t - st.got_at < 0.5 or st.t - st.fire_at < 0.15
		"feed":
			for f in st.feed:          # only while a row comes or goes
				var age: float = st.t - f["at"]
				if age < 0.4 or age > st.FEED_LIFE - 0.4:
					return true
		"big":
			return st.phase == "count" or (st.phase == "over" and st.t - st.phase_at < 1.6) or _moving(st.t - st.out_at, 2.4) \
				or (st.hit_kind == 3 and _moving(st.t - st.hit_at, 1.5)) \
				or (not st.news.is_empty() and _moving(st.t - st.news["at"], st.news["life"]))
	return false


## Something that comes in, stands still and goes: only the coming and the going are drawn every frame.
func _moving(age: float, life: float) -> bool:
	return age < 0.5 or (age > life - 0.3 and age < life + 0.1)


# ---------------------------------------------------------------- the aim

## A short line with an ink edge, so it holds on sand and on sky.
func _tick(a: Vector2, b: Vector2, col: Color, w := 2.0) -> void:
	var d := (b - a).normalized() * 1.0
	k.line(a - d, b + d, Color(INK.r, INK.g, INK.b, 0.75 * col.a), w + 2.0)
	k.line(a, b, col, w)


func draw_aim() -> void:
	var c := Vector2(W, H) * 0.5
	var cam = st.mode.player.cam
	var px := 360.0 / tan(deg_to_rad(cam.fov * 0.5)) * (H / 720.0)          # units per tangent
	var wide := tan(deg_to_rad(spread_shown)) * px
	var kick := Kit.out_cubic(1.0 - (st.t - st.fire_at) / 0.16) if st.t - st.fire_at < 0.16 else 0.0
	var busy_gun: bool = st.reload >= 0.0
	var col := PAPER if st.ammo > 0 or busy_gun else BAD
	if busy_gun:
		col = Color(PAPER.r, PAPER.g, PAPER.b, 0.45)
	if st.zoom > 0.35 and st.gun == "longshot":
		_scope(c, clampf((st.zoom - 0.35) / 0.5, 0.0, 1.0), col)
	else:
		match st.gun:
			"scatter":            # the ring is where the pellets go
				var r := wide + kick * 7.0
				for i in 4:
					var a := PI * 0.25 + i * PI * 0.5
					k.ring(c, r, Color(INK.r, INK.g, INK.b, 0.7 * col.a), 4.0, a - 0.50, a + 0.50)
					k.ring(c, r, col, 2.0, a - 0.47, a + 0.47)
			"longshot":           # unzoomed it is a guess: wide brackets, no promise
				var r := 20.0 + kick * 10.0
				for d: float in [-1.0, 1.0]:
					_tick(c + Vector2(d * r, -7), c + Vector2(d * r, 7), col)
					_tick(c + Vector2(d * r, -7), c + Vector2(d * (r - 5), -7), col)
					_tick(c + Vector2(d * r, 7), c + Vector2(d * (r - 5), 7), col)
			"repeater":
				var g := 6.0 + wide + kick * 2.0
				for d: Vector2 in [Vector2.LEFT, Vector2.RIGHT, Vector2.DOWN]:
					_tick(c + d * g, c + d * (g + 7.0), col)
			_:
				var g := 7.0 + kick * 6.0
				for d: Vector2 in [Vector2.LEFT, Vector2.RIGHT, Vector2.DOWN, Vector2.UP]:
					_tick(c + d * g, c + d * (g + 5.0), col)
	if st.zoom < 0.35 or st.gun != "longshot":
		k.disc(c, 2.5, Color(INK.r, INK.g, INK.b, 0.8 * col.a))
		k.disc(c, 1.5, col)
	if busy_gun:
		var f: float = st.reload
		k.ring(c, 27.0, Color(INK.r, INK.g, INK.b, 0.55), 5.0)
		k.ring(c, 27.0, PAPER, 2.5, -PI * 0.5, -PI * 0.5 + TAU * f)
	elif st.ammo > 0 and st.ammo <= maxi(1, int(st.mag * 0.2)) and st.gun != "longshot":
		# the last shots, beside the aim, because that is where the eyes are
		for i in mini(st.ammo, 6):
			_tick(c + Vector2(36.0 + i * 5.0, 12), c + Vector2(36.0 + i * 5.0, 18), GOLD)
	_hit(c)
	_head(c)
	_hurt(c)


## Through the longshot's glass: a clear disc in an ink surround, hairlines that stop short of the middle.
func _scope(c: Vector2, a: float, col: Color) -> void:
	var r := 250.0 + (1.0 - a) * 60.0
	var far := Vector2(W, H).length() * 0.5 + 20.0
	var t := (far + r) * 0.5
	k.ring(c, t, Color(INK.r, INK.g, INK.b, 0.88 * a), far - r)
	k.ring(c, r, Color(INK.r, INK.g, INK.b, a), 3.0)
	k.ring(c, r - 5.0, Color(PAPER.r, PAPER.g, PAPER.b, 0.35 * a), 1.0)
	for d: Vector2 in [Vector2.LEFT, Vector2.RIGHT, Vector2.DOWN]:
		k.line(c + d * 60.0, c + d * (r - 5.0), Color(INK.r, INK.g, INK.b, 0.85 * a), 2.5)
		k.line(c + d * 14.0, c + d * 60.0, Color(INK.r, INK.g, INK.b, 0.9 * a), 1.2)
	for i in range(1, 4):
		k.line(c + Vector2(-6, 60.0 + i * 24.0), c + Vector2(6, 60.0 + i * 24.0), Color(INK.r, INK.g, INK.b, 0.85 * a), 1.5)
	k.disc(c, 2.6, Color(INK.r, INK.g, INK.b, 0.8 * a))
	k.disc(c, 1.5, Color(BAD.r, BAD.g, BAD.b, a) if col.a > 0.5 else col)


## Hit: four short strokes. Heavy: longer, thicker. Out: gold, they fly apart.
func _hit(c: Vector2) -> void:
	var age: float = st.t - st.hit_at
	var kind: int = st.hit_kind
	var life: float = [0.0, 0.22, 0.30, 0.55, 0.22][kind]
	if age >= life:
		return
	var f := age / life
	var a := 1.0 - f * f
	var near: float = [0.0, 7.0, 7.0, 8.0, 7.0][kind] + (Kit.out_cubic(f) * (14.0 if kind == 3 else 3.0))
	var long: float = [0.0, 6.0, 9.0, 11.0, 4.0][kind]
	var w: float = [0.0, 2.0, 3.0, 3.2, 2.0][kind]
	var col: Color = [PAPER, Color.WHITE, Color.WHITE, GOLD, Kit.NEUTRAL][kind]
	for d: Vector2 in [Vector2(1, 1), Vector2(1, -1), Vector2(-1, 1), Vector2(-1, -1)]:
		var n := d * 0.7071
		_tick(c + n * near, c + n * (near + long), Color(col.r, col.g, col.b, a), w)


## A headshot: a gold diamond that closes round the hit mark. No other hit has a closed shape or comes inwards.
func _head(c: Vector2) -> void:
	var age: float = st.t - st.head_at
	if age >= 0.6:
		return
	var a := clampf((0.6 - age) / 0.25, 0.0, 1.0)
	var r := 25.0 + 16.0 * (1.0 - Kit.out_cubic(age / 0.14))
	var pts := PackedVector2Array([c + Vector2(0, -r), c + Vector2(r, 0), c + Vector2(0, r), c + Vector2(-r, 0)])
	k.edge(pts, Color(INK.r, INK.g, INK.b, 0.8 * a), 5.5)
	k.edge(pts, Color(GOLD.r, GOLD.g, GOLD.b, a), 3.0)


## Where hits came from: a blade round the aim for each, as thick as the hit was heavy.
func _hurt(c: Vector2) -> void:
	var p = st.mode.player
	for h in st.hurts:
		var age: float = st.t - h["at"]
		if age > 1.4:
			continue
		var to: Vector3 = Basis(Vector3.UP, p.yaw).inverse() * (h["where"] - p.global_position)
		if Vector2(to.x, to.z).length() < 0.1:
			continue
		var ang := Vector2(to.x, to.z).angle()          # ahead (-z) is up on the screen (-y)
		var a := clampf((1.4 - age) * 1.8, 0.0, 1.0)
		var r := 112.0 + 10.0 * (1.0 - Kit.out_cubic(age / 0.18))
		blade(c, r, ang, 0.27, 4.0 + 1.5 * float(h["points"]), a)


func blade(c: Vector2, r: float, ang: float, half: float, thick: float, a: float) -> void:
	for pass_i in 2:
		var g := 2.0 if pass_i == 0 else 0.0
		var outer := PackedVector2Array()
		var inner := PackedVector2Array()
		for i in 15:
			var f := i / 14.0 * 2.0 - 1.0
			var th := thick * (1.0 - f * f) + g
			var d := Vector2.from_angle(ang + f * (half + g * 0.008))
			outer.append(c + d * (r + th))
			inner.append(c + d * (r - g * 0.5))
		inner.reverse()
		outer.append_array(inner)
		k.poly(outer, Color(INK.r, INK.g, INK.b, 0.8 * a) if pass_i == 0 else Color(BAD.r, BAD.g, BAD.b, a), false)


# ---------------------------------------------------------------- marks in the world

func draw_world() -> void:
	var cam: Camera3D = hud.get_viewport().get_camera_3d()
	if cam == null or st.zoom > 0.6:
		return
	var p = st.mode.player
	_chest_hints(cam, p)
	_chest_clocks(cam, p)
	if st.phase != "play":
		return
	for s in 2:
		for id in st.sides[s]:
			if id == st.eye or st.people[id]["body"] == null:
				continue
			var at: Vector3 = st.people[id]["body"].visual_position() + Vector3.UP * 1.45
			var far := cam.global_position.distance_to(at)
			var seen := _sees(id, cam, at)
			if seen > 0.02:
				var v := _screen(cam, at)
				if v.z > 0.0:
					k.alpha = seen
					plate(Vector2(v.x, v.y), st.people[id], clampf(1.15 - far / 120.0, 0.75, 1.0))
					k.alpha = 1.0
			if seen < 0.98 and (s == 0 or far > float(st.mode.FAR_MARK)):
				# a mate always has a mark; an opponent only from afar, so nobody has to go looking for the game
				k.alpha = 1.0 - seen
				_mark(cam, at, "", st.colors[s], far)
				k.alpha = 1.0


## The better chests, when they have just been filled: the nearest two that are in the picture, without words.
func _chest_hints(cam: Camera3D, p) -> void:
	var near := []
	for at: Vector3 in st.better:
		if not cam.is_position_behind(at):
			near.append([p.global_position.distance_to(at), at])
	near.sort_custom(func(a, b): return a[0] < b[0])
	for row in near.slice(0, 2):
		var v := _screen(cam, row[1])
		if v.z <= 0.0 or v.x < MARGIN or v.x > W - MARGIN or v.y < 110.0 or v.y > H - 110.0 or row[0] < 7.0:
			continue
		k.alpha = 0.8 * clampf((Vector2(v.x - W * 0.5, v.y - H * 0.5).length() - 40.0) / 90.0, 0.0, 1.0)
		mark(Vector2(v.x, v.y) - Vector2(0, 14), "chest", GOLD, "", Vector2.ZERO)
	k.alpha = 1.0


## Can this player be seen? Asked five times a second, shown softly. 0..1.
func _sees(id: int, cam: Camera3D, at: Vector3) -> float:
	var row: Array = _sight.get(id, [false, -9.0, 0.0, st.t])
	if st.t - row[1] > 0.2:
		row[1] = st.t
		row[0] = cam.global_position.distance_to(at) < PLATE_FAR and st.mode.player.ray(cam.global_position, at).is_empty()
	row[2] = move_toward(row[2], 1.0 if row[0] else 0.0, (st.t - row[3]) / 0.15)
	row[3] = st.t
	_sight[id] = row
	return row[2]


## x, y in units; z = 1 in front of the camera, else 0.
func _screen(cam: Camera3D, at: Vector3) -> Vector3:
	if cam.is_position_behind(at):
		return Vector3.ZERO
	var v := cam.unproject_position(at) / k.s
	return Vector3(v.x, v.y, 1.0)


## Chests that were taken: how long until they are full, where somebody near can see them.
func _chest_clocks(cam: Camera3D, p) -> void:
	var chests = st.mode.get("chests")
	if chests == null or not chests.get("items") is Array:
		return
	for it in chests.items:
		var left: float = it["left"]
		if left <= 0.0 or left > 15.0:
			continue
		var at: Vector3 = it["at"] + Vector3.UP * 1.5
		var far: float = p.global_position.distance_to(at)
		var better: bool = int(it["tier"]) > 1
		if far > (70.0 if better else 30.0):
			continue
		var v := _screen(cam, at)
		if v.z > 0.0 and absf(v.x - W * 0.5) + absf(v.y - H * 0.5) > 60.0:
			chest_clock(Vector2(v.x, v.y), left, better, clampf(1.2 - far / 70.0, 0.55, 1.0))


func chest_clock(v: Vector2, left: float, better: bool, a: float) -> void:
	var col := GOLD if better else PAPER
	k.disc(v, 12.0, Color(INK.r, INK.g, INK.b, 0.72 * a))
	k.ring(v, 9.5, Color(col.r, col.g, col.b, a), 2.0, -PI * 0.5, -PI * 0.5 + TAU * (1.0 - left / 15.0))
	k.text(v + Vector2(0, 4), str(int(ceil(left))), Kit.XS, Color(PAPER.r, PAPER.g, PAPER.b, a), 1, Kit.num)


## A mark with its distance: over the thing itself, or at the edge of the screen with an arrow.
func _mark(cam: Camera3D, where: Vector3, icon: String, col: Color, far: float) -> void:
	var v := _screen(cam, where)
	var inside := v.z > 0.0 and v.x > MARGIN and v.x < W - MARGIN and v.y > 96.0 and v.y < H - 96.0
	var label := "%d m" % roundi(far)
	if inside:
		if far < 7.0:
			return
		# faint near the aim: it must not hide what is being shot at
		var off := Vector2(v.x - W * 0.5, v.y - H * 0.5).length()
		var was := k.alpha
		k.alpha *= clampf((off - 30.0) / 70.0, 0.15, 1.0)
		mark(Vector2(v.x, v.y) - Vector2(0, 16), icon, col, label, Vector2.ZERO)
		k.alpha = was
		return
	var local: Vector3 = cam.global_transform.affine_inverse() * where
	var dir := Vector2(local.x, -local.y)
	if v.z > 0.0:
		dir = Vector2(v.x - W * 0.5, v.y - H * 0.5)
	dir = dir.normalized() if dir.length() > 0.001 else Vector2.DOWN
	var half := Vector2(minf(W, hud.WIDEST) * 0.5 - MARGIN, H * 0.5 - 100.0)
	var f := minf(half.x / maxf(absf(dir.x), 0.0001), half.y / maxf(absf(dir.y), 0.0001))
	mark(Vector2(W, H) * 0.5 + dir * f, icon, col, label, dir)


# ---- drawn by look_b.gd ----

func plate(_v: Vector2, _q: Dictionary, _size: float) -> void: pass
func mark(_v: Vector2, _icon: String, _col: Color, _label: String, _dir: Vector2) -> void: pass
func draw_top() -> void: pass
func draw_energy() -> void: pass
func draw_foot() -> void: pass
func draw_kit() -> void: pass
func draw_gun() -> void: pass
func draw_feed() -> void: pass
func draw_big() -> void: pass


# ---- words and numbers ----

func clock_text() -> String:
	return Kit.clock(st.time_left) if st.phase == "play" else ("0:00" if st.phase == "over" else Kit.clock(st.mode.round_time))


func late() -> bool:
	return st.phase == "play" and st.time_left <= 20.0


func title() -> String:
	return "PRACTICE" if st.solo else "%dv%d" % [st.size, st.size]


## What is being waited for, and who can do what about it.
func wait_lines() -> Array:
	var n: int = st.sides[0].size() + st.sides[1].size()
	var most: int = st.size * 2
	var head := "WARM-UP" if n >= 2 else "WAITING FOR AN OPPONENT"
	var left := int(ceil(maxf(st.time_left, 0.0)))
	var sub := "Target practice in %d" % left if n < 2 else ("%d of %d players   ·   match in %d" % [n, most, left] if n < most else "Match in %d" % left)
	return [head, sub, ("%s starts it now" % st.key("Backspace")) if st.is_host else "The host can start now"]


## The player's own match, in a line.
func own_line() -> String:
	var t: Dictionary = st.tally.get(st.me, {})
	if t.is_empty() or st.watching:
		return ""
	var share := roundi(100.0 * minf(float(st.shots[1]) / maxf(st.shots[0], 1.0), 1.0))
	return "You:  %d damage   ·   %d%% of %d shots on target" % [t["hurt"], share, st.shots[0]]


## [[id, side], ...] best first.
func rows() -> Array:
	var out := []
	for s in 2:
		var ids: Array = st.sides[s].duplicate()
		ids.sort_custom(func(a, b): return st.tally[a]["outs"] > st.tally[b]["outs"])
		for id in ids:
			out.append([id, s])
	return out


func verdict() -> String:
	if st.solo:
		return "TIME" if st.points[0] < st.goal else "CLEARED"
	if st.watching:
		return "DRAW" if st.result() == 2 else "%s WINS" % st.mode.side_name(st.mine if st.result() == 0 else 1 - st.mine)
	return ["VICTORY", "DEFEAT", "DRAW"][st.result()]

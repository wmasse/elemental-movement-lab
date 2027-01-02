extends "res://scripts/ui/match/look.gd"
## "Wash": no slabs. Brush marks on the picture: paper strokes with ink words on them, a wash of the
## side's colour that has slipped a little, round faces. Your own things are one line at the foot: you and your
## health, the kit and the ultimate on a stroke of ink, the gun on a stroke of paper. The corners stay empty.

const STROKE := preload("res://assets/ui/match/stroke.png")
const SHORT := preload("res://assets/ui/match/stroke_short.png")
const SHEET := preload("res://assets/ui/match/sheet.png")
const BLOT := preload("res://assets/ui/match/blot.png")
const SPLASH := preload("res://assets/ui/match/splash.png")

var SOFT: Color:                   # ink words that matter less
	get: return Color(INK.r, INK.g, INK.b, 0.62)


## A paper stroke with its slipped wash. `dry`: which end runs out of paint, 1 right, -1 left.
func _paper(r: Rect2, wash: Color, dry := 1, slip := 4.0, paper := PAPER) -> void:
	var t: Texture2D = STROKE if r.size.x > r.size.y * 4.2 else SHORT
	if wash.a > 0.0:
		k.pic(t, Rect2(r.position + Vector2(slip * dry, slip), r.size), wash, dry < 0)
	k.pic(t, r, paper, dry < 0)


## A bar that is a brush mark, painted as far as `f`.
func _bar(r: Rect2, f: float, col: Color, back := Color(1, 1, 1, 0), dry := 1) -> void:
	k.pic(STROKE, r, back, dry < 0)
	if f <= 0.0:
		return
	var w := r.size.x * f
	if dry > 0:
		k.pic(STROKE, Rect2(r.position, Vector2(w, r.size.y)), col, false, Rect2(0, 0, f, 1))
	else:
		k.pic(STROKE, Rect2(r.position + Vector2(r.size.x - w, 0), Vector2(w, r.size.y)), col, true, Rect2(0, 0, f, 1))


func _round(id_or: Dictionary, m: Vector2, r: float, rim: Color, flip := false) -> void:
	k.disc(m, r + 3.0, INK)
	k.disc(m, r + 1.6, rim)
	k.disc(m, r - 1.0, Kit.hero(id_or.get("el", "")).lerp(PAPER, 0.25))
	var t: Texture2D = portraits.face(id_or["el"], id_or["skin"], id_or["parts"]) if id_or.get("el", "") != "" else null
	if t != null:
		k.cut(t, Kit.round_shape(m, r - 1.0), Rect2(m.x - r * 1.12, m.y - r * 1.06, r * 2.24, r * 2.24), Color.WHITE, flip)
	elif id_or.get("el", "") != "":
		Icons.draw(k, id_or["el"], m, r * 0.55, INK)


## Health as the game counts it: three blots of two.
func _blots(m: Vector2, hp: int, r: float, gap: float, col: Color) -> void:
	for i in 3:
		var c := m + Vector2((i - 1) * gap, 0)
		var n := clampi(hp - i * 2, 0, 2)
		k.disc(c, r + 1.6, INK)
		k.disc(c, r, Color(PAPER.r, PAPER.g, PAPER.b, 0.2))      # the empty part, so that a half is seen to be one
		if n == 2:
			k.disc(c, r, col)
		elif n == 1:
			var half := PackedVector2Array()
			for j in 11:
				half.append(c + Vector2.from_angle(PI * 0.5 + j * PI / 10.0) * r)
			k.poly(half, col)


# ---------------------------------------------------------------- the score

func draw_top() -> void:
	var cx := W * 0.5
	var y := 14.0
	for s in 2:
		var d := 1.0 if s == 1 else -1.0
		var ids: Array = st.sides[s]
		var col: Color = st.colors[s]
		var since: float = st.t - st.score_at[s]
		var n := maxi(ids.size(), 1)
		# with one a side the name is on the paint too, in ink; the stroke runs out behind it
		var w := 244.0 if n == 1 else 142.0 + (n - 1) * 46.0
		if st.solo and s == 1:
			col = PAPER
		var r := Rect2(cx + 30.0 if s == 1 else cx - 30.0 - w, y, w, 40.0)
		k.pic(STROKE, Rect2(r.position + Vector2(2.0 * d, 3.0), r.size), INK, s == 0)
		k.pic(STROKE, r, col, s == 0)
		if since < 0.6:
			var f := Kit.out_cubic(since / 0.5)
			k.pic(SPLASH, Rect2(cx + d * 74.0 - 50.0 - 30.0 * f, y + 20.0 - 50.0 - 30.0 * f, 100.0 + 60.0 * f, 100.0 + 60.0 * f), Color(col.r, col.g, col.b, 1.0 - f))
		if st.solo and s == 1:
			k.text(Vector2(cx + 74.0, y + 29.0), "of %d" % st.goal, Kit.L, INK, 1, Kit.num)
		else:
			var f := 1.0 + 0.35 * (1.0 - Kit.out_cubic(since / 0.45))
			k.grown(Vector2(cx + d * 74.0, y + 20.0 + 12.2 * f), str(st.points[s]) if st.phase == "play" else "–", 34.0, f, INK, Kit.num)
		for i in n:
			var m := Vector2(cx + d * (128.0 + i * 50.0), y + 22.0)
			if st.solo and s == 1:
				Icons.draw(k, "target", m, 14.0, INK)
				k.text(m + Vector2(30.0, 4.5), "Targets", Kit.M, INK)
				continue
			if i >= ids.size():
				k.ring(m, 17.0, INK, 2.0)
				k.text(m + Vector2(0, 7), "?", Kit.L, INK, 1, Kit.num)
				continue
			var q: Dictionary = st.people[ids[i]]
			_round(q, m, 21.0, PAPER, s == 0)
			_blots(m + Vector2(0, 27.0), q["hp"], 5.0, 13.4, PAPER if q["hp"] > 2 else BAD)
			if n == 1:
				k.text(m + Vector2(d * 30.0, 4.5), k.fit(q["name"], Kit.M, 82.0), Kit.M, INK, 0 if s == 1 else 2)
		if not st.solo and st.phase == "play" and not st.telling() and st.points[s] == st.goal - 1:
			k.pic(SHORT, Rect2(cx + d * 73.0 - 33.0, y + 43.0, 66.0, 18.0), INK, s == 0)
			k.text(Vector2(cx + d * 73.0, y + 56.0), "Match point", Kit.XS, GOLD, 1)
	# the clock on a blot of ink
	k.pic(BLOT, Rect2(cx - 43.0, y - 22.0, 86.0, 86.0), INK)
	k.digits(Vector2(cx, y + 28.0), clock_text(), 26.0, BAD.lerp(PAPER, 0.3) if late() else PAPER)
	k.text(Vector2(cx, y + 43.0), title() if st.phase != "play" or st.solo else "to %d" % st.goal, Kit.XS, Color(PAPER.r, PAPER.g, PAPER.b, 0.7), 1)


# ---------------------------------------------------------------- the foot

const LINE := 46.0                 # its middle, from the lower edge

func draw_foot() -> void:
	if not st.people.has(st.eye):
		return
	var q: Dictionary = st.people[st.eye]
	_health(Vector2(_left(), H - LINE), q)


func _half() -> float:             # of the stroke with the kit on it, which is in the middle
	return st.kit.size() * 20.0 + 34.0


func _left() -> float:             # the middle of the player's face
	return W * 0.5 - (104.0 if st.watching else _half() + 236.0)


func _hero() -> Color:
	return Kit.hero(st.people[st.eye]["el"]) if st.people.has(st.eye) else Kit.NEUTRAL


func draw_energy() -> void:
	if st.watching:
		return
	var e := Rect2(_left() + 24.0, H - LINE + 11.0, 168.0, 12.0)
	k.pic(STROKE, e.grow(2.0), INK)
	var low: bool = energy_shown <= 0.15 and not st.endless
	_bar(e, 1.0 if st.endless else energy_shown, BAD if low else _hero().lerp(Color.WHITE, 0.15))


func draw_gun() -> void:
	if not st.watching:
		_gun(Rect2(W * 0.5 + _half() + 12.0, H - LINE - 28.0, 228.0, 56.0), _hero())


func draw_kit() -> void:
	if st.watching:
		return
	var cx := W * 0.5
	var y := H - LINE
	var n: int = st.kit.size()
	var half := _half()
	# the kit: paper marks on ink, their keys under them
	k.pic(STROKE, Rect2(cx - half - 4.0, y - 27.0, half * 2.0 + 12.0, 54.0), Color(INK.r, INK.g, INK.b, 0.94))
	for i in n:
		var a: Array = st.kit[i]
		var on: bool = a[2] >= 1.0 and a[3]
		var m := Vector2(cx - half + 24.0 + i * 40.0, y - 7.0)
		Icons.draw(k, a[1], m, 10.5, PAPER if on else Color(PAPER.r, PAPER.g, PAPER.b, 0.30))
		if a[2] < 1.0:
			k.ring(m, 14.5, PAPER, 1.8, -PI * 0.5, -PI * 0.5 + TAU * a[2])
		k.text(m + Vector2(0, 26.0), st.key(a[0]), Kit.XS, Color(PAPER.r, PAPER.g, PAPER.b, 0.75 if on else 0.35), 1)
	_ult(Vector2(cx + half - 30.0, y), _hero())


## The face at `m`, the health to the right of it.
func _health(m: Vector2, q: Dictionary) -> void:
	var hp: int = q["hp"]
	var shake := 0.0
	if st.t - st.hp_at < 0.25:
		shake = sin((st.t - st.hp_at) * 90.0) * 3.0 * (1.0 - (st.t - st.hp_at) / 0.25)
	var r := Rect2(m.x + 20.0 + shake, m.y - 24.0, 204.0, 29.0)
	k.pic(STROKE, r.grow(2.5), INK)
	var col: Color = PAPER if hp > 2 else BAD.lerp(PAPER, 0.25 + 0.25 * sin(st.t * 9.0))
	_bar(r, hp_shown / 6.0, Color(BAD.r, BAD.g, BAD.b, 0.5))
	_bar(r, hp / 6.0, col)
	for i in [1, 2]:
		var x: float = r.position.x + r.size.x * i / 3.0
		k.line(Vector2(x, r.position.y + 2.0), Vector2(x, r.end.y - 2.0), INK, 3.0)
	for i: float in [1.0, 3.0, 5.0]:      # half hearts: a notch at the foot
		var x := r.position.x + r.size.x * i / 6.0
		k.line(Vector2(x, r.end.y - 9.0), Vector2(x, r.end.y - 2.0), INK, 1.6)
	if st.watching:
		k.text(Vector2(m.x + 40.0, m.y + 23.0), "Watching " + q["name"], Kit.M, PAPER, 0, null, 0.0, 2.2)
	_round(q, m, 31.0, st.colors[maxi(q["side"], 0)])
	if q["safe"] > 0.0:
		k.ring(m, 37.5, GOLD, 3.0, -PI * 0.5, -PI * 0.5 + TAU * clampf(q["safe"] / 2.0, 0.0, 1.0))


func _ult(c: Vector2, el: Color) -> void:
	var on: bool = st.ult_state != ""
	var pop := 1.0 - clampf((st.t - st.ult_at) / 0.5, 0.0, 1.0)
	var r := 23.0
	if pop > 0.0 and on:
		var f := 1.0 - pop
		k.pic(SPLASH, Rect2(c - Vector2.ONE * (34.0 + 26.0 * f), Vector2.ONE * (68.0 + 52.0 * f)), Color(el.r, el.g, el.b, pop))
	k.pic(BLOT, Rect2(c - Vector2.ONE * 36.0, Vector2.ONE * 72.0), INK)
	if on:
		k.pic(BLOT, Rect2(c - Vector2.ONE * 27.0, Vector2.ONE * 54.0), el)
	k.ring(c, r, Color(1, 1, 1, 0.16), 4.0)
	k.ring(c, r, GOLD if st.ult_state == "ready" else el.lerp(Color.WHITE, 0.25), 4.0, -PI * 0.5, -PI * 0.5 + TAU * st.ult)
	if st.people.has(st.me):
		Icons.draw(k, st.people[st.me]["el"], c, 11.0, PAPER if on else Color(PAPER.r, PAPER.g, PAPER.b, 0.5))
	if st.ult_state == "ready":
		k.text(c + Vector2(0, -36.0), st.key("X"), Kit.M, PAPER, 1, null, 0.0, 2.2)


## The gun on paper, its shots in ink.
func _gun(r: Rect2, el: Color) -> void:
	_paper(r, el)
	var t: Texture2D = portraits.gun(st.gun)
	var got := 1.0 - clampf((st.t - st.got_at) / 0.4, 0.0, 1.0)
	if t != null:
		k.pic(t, Rect2(r.position.x + 10.0 - 8.0 * got, r.position.y + 7.5, 105.0, 41.0), _gun_ink().lerp(GOLD, got * 0.6))
	var col := INK
	if st.ammo <= maxi(1, int(st.mag * 0.25)):
		col = BAD.lerp(INK, 0.15)
	var right := r.position.x + 186.0      # before the stroke runs dry
	var tail := "∞" if st.reserve < 0 else str(st.reserve)      # the sidearm never runs dry
	var tw := k.width(tail, Kit.L, Kit.num) + 6.0 if tail != "" else 0.0
	var jump := 0.1 * (1.0 - clampf((st.t - st.fire_at) / 0.12, 0.0, 1.0))
	if st.reload >= 0.0:
		col = Color(INK.r, INK.g, INK.b, 0.4)
		_bar(Rect2(r.position.x + 14.0, r.end.y - 11.0, 172.0, 7.0), st.reload, INK, Color(INK.r, INK.g, INK.b, 0.2))
	k.grown(Vector2(right - tw - k.width(str(st.ammo), 38.0, Kit.num) * 0.5, r.position.y + 41.0), str(st.ammo), 38.0, 1.0 + jump, col, Kit.num)
	if tail != "":
		k.text(Vector2(right, r.position.y + 41.0), tail, Kit.L, SOFT, 2, Kit.num)


## A gun's picture on paper: the ink, a little lighter, so that its tones are still told apart.
func _gun_ink() -> Color:
	return INK.lerp(PAPER, 0.24)


# ---------------------------------------------------------------- who took out whom

func draw_feed() -> void:
	var y: float = 14.0 + hud.roster
	for i in range(st.feed.size() - 1, -1, -1):
		var f: Dictionary = st.feed[i]
		var age: float = st.t - f["at"]
		k.alpha = Kit.hold(age, st.FEED_LIFE)
		var from: Dictionary = f["from"]
		var nw := k.width(from["name"], Kit.S)
		var vw: float = k.width(f["to"]["name"], Kit.S) if f.has("to") else 18.0
		var w := nw + vw + 132.0
		var x := x1 - w
		var show := Kit.out_cubic(age / 0.25)
		var wash: Color = st.colors[from["side"]] if from["side"] >= 0 else Kit.NEUTRAL
		_paper(Rect2(x + w * (1.0 - show), y, w * show, 30.0), wash, -1, 3.0, PAPER if not f["mine"] else PAPER.lerp(GOLD, 0.35))
		k.text(Vector2(x + 30.0, y + 20.0), from["name"], Kit.S, INK)
		var g: Texture2D = portraits.gun(f["gun"]) if not f["gun"] in ["", "melee"] else null
		if f["gun"] == "melee":
			Icons.draw(k, "melee", Vector2(x + 65.0 + nw, y + 15.0), 10.0, INK)
		if g != null:
			k.pic(g, Rect2(x + 38.0 + nw, y + 4.5, 54.0, 21.0), _gun_ink())
		if f.has("to"):
			k.text(Vector2(x + 100.0 + nw, y + 20.0), f["to"]["name"], Kit.S, INK)
		else:
			Icons.draw(k, "chest", Vector2(x + 110.0 + nw, y + 15.0), 8.0, GOLD.darkened(0.25))
		y += 35.0
	k.alpha = 1.0


# ---------------------------------------------------------------- the big things

func draw_big() -> void:
	match st.phase:
		"wait":
			_wait()
		"count":
			_versus()
		"play":
			_news()
			_confirm()
			_lost()
		"over":
			_result()
	if board_t > 0.0 and st.phase in ["play", "wait"]:
		_board()


func _wait() -> void:
	var cx := W * 0.5
	var l := wait_lines()
	var w := k.width(l[0], Kit.L, Kit.head) + 90.0
	var y := 96.0
	_paper(Rect2(cx - w * 0.5, y, w, 42.0), st.colors[0])
	k.text(Vector2(cx, y + 29.0), l[0], Kit.L, INK, 1, Kit.head)
	k.text(Vector2(cx, y + 66.0), l[1], Kit.M, PAPER, 1, null, 0.0, 2.2)
	k.text(Vector2(cx, y + 88.0), l[2], Kit.S, PAPER, 1, null, 0.0, 2.2)
	if st.size > 1 and st.is_host and st.people.size() > 1:
		var names := []
		for i in st.mode.ids.size():
			names.append("%d %s" % [i + 1, st.mode.name_of(st.mode.ids[i])])
		k.text(Vector2(cx, y + 110.0), "Change sides:  " + "    ".join(names), Kit.S, PAPER, 1, null, 0.0, 2.2)


func _versus() -> void:
	var age: float = st.t - st.phase_at
	var left: float = st.time_left
	var away := clampf((0.35 - left) / 0.3, 0.0, 1.0)
	var cx := W * 0.5
	var y := -8.0                 # where the score bar is otherwise: the aim stays free
	k.alpha = 1.0 - away
	for s in 2:
		if st.solo and s == 1:
			continue
		var d := 1.0 if s == 1 else -1.0
		var go := Kit.out_cubic((age - 0.08 * s) / 0.4)
		var ids: Array = st.sides[s]
		var n := maxi(ids.size(), 1)
		var w := 500.0 * go
		var r := Rect2(cx + 40.0 if s == 1 else cx - 40.0 - w, y + 36.0, w, 92.0)
		k.pic(STROKE, Rect2(r.position + Vector2(5.0 * d, 6.0), r.size), INK, s == 0)
		k.pic(STROKE, r, st.colors[s], s == 0)
		for i in ids.size():
			var q: Dictionary = st.people[ids[i]]
			var m := Vector2(cx + d * ((154.0 if n == 1 else 138.0) + i * 176.0), y + 84.0)
			var rr := (68.0 if n == 1 else 58.0) * Kit.pop((age - 0.15 - 0.08 * i) / 0.35)
			if rr <= 1.0:
				continue
			_round(q, m, rr, PAPER, s == 0)
			if n == 1:
				var tx := m.x + d * (rr + 20.0)
				k.text(Vector2(tx, y + 90.0), k.fit(q["name"], 36.0, 190.0, Kit.head), 36.0, INK, 0 if s == 1 else 2, Kit.head)
				k.text(Vector2(tx, y + 114.0), String(q["el"]).capitalize() + ("  ·  you" if ids[i] == st.me else ""), Kit.M, INK, 0 if s == 1 else 2)
			else:
				k.text(m + Vector2(0, rr + 24.0), k.fit(q["name"], Kit.L, 168.0), Kit.L, PAPER, 1, null, 0.0, 2.4)
	var nr := maxi(int(ceil(maxf(left, 0.0))), 1)
	var beat := Kit.out_cubic((float(nr) - left) / 0.25)
	k.pic(BLOT, Rect2(cx - 68.0, y + 14.0, 136.0, 136.0), INK)
	k.grown(Vector2(cx, y + 84.0 + 28.0), str(nr), 72.0, 1.2 - 0.2 * beat, PAPER, Kit.num)
	k.text(Vector2(cx, y + (180.0 if st.size == 1 else 196.0)), "%s   ·   first to %d   ·   %s" % [title(), st.goal, st.place()], Kit.M, PAPER, 1, null, 0.0, 2.2)
	k.alpha = 1.0


func _news() -> void:
	if st.news.is_empty() or (st.t - st.out_at < 2.4 and not st.news["big"]):
		return
	var age: float = st.t - st.news["at"]
	var a := Kit.hold(age, st.news["life"])
	if a <= 0.0:
		return
	k.alpha = a
	var cx := W * 0.5
	var col: Color = st.colors[st.news["side"]]
	if st.news["big"]:
		var f := Kit.pop(age / 0.25)
		k.pic(SPLASH, Rect2(cx - 130.0 * f, 168.0 - 90.0 * f, 260.0 * f, 180.0 * f), st.colors[0])
		k.grown(Vector2(cx, 192.0), st.news["text"], Kit.X3, f, INK, Kit.head)
	else:
		var w := (k.width(st.news["text"], Kit.XL, Kit.head) + 110.0) * Kit.out_cubic(age / 0.25)
		_paper(Rect2(cx - w * 0.5, 108.0, w, 50.0), col)
		if age > 0.1:
			k.text(Vector2(cx, 143.0), st.news["text"], Kit.XL, INK, 1, Kit.head)
	k.alpha = 1.0


func _confirm() -> void:
	if st.hit_kind != 3 or st.last_out.is_empty():
		return
	var age: float = st.t - st.hit_at
	var a := Kit.hold(age, 1.5, 0.08)
	if a <= 0.0:
		return
	k.alpha = a
	var c := Vector2(W * 0.5, H * 0.5 + 112.0)
	var nm := "%s  out" % st.last_out["name"]
	var w := (k.width(nm, Kit.L, Kit.head) + 70.0) * Kit.out_cubic(age / 0.16)
	var col: Color = st.colors[1]
	k.pic(SHORT if w < 150.0 else STROKE, Rect2(c.x - w * 0.5 + 2.0, c.y - 15.0, w, 36.0), INK)
	k.pic(SHORT if w < 150.0 else STROKE, Rect2(c.x - w * 0.5, c.y - 18.0, w, 36.0), col)
	if age > 0.06:
		k.text(c + Vector2(0, 7.0), nm, Kit.L, INK, 1, Kit.head)
	k.alpha = 1.0


func _lost() -> void:
	var age: float = st.t - st.out_at
	var a := Kit.hold(age, 2.4, 0.1)
	if a <= 0.0 or st.out_by.is_empty():
		return
	k.alpha = a
	var cx := W * 0.5
	var nm: String = st.out_by["name"]
	var w := (k.width(nm, Kit.L, Kit.head) + 210.0) * Kit.out_cubic(age / 0.25)
	var y := 190.0
	_paper(Rect2(cx - w * 0.5, y, w, 50.0), st.colors[1])
	_round(st.out_by, Vector2(cx - w * 0.5 + 10.0, y + 25.0), 28.0, st.colors[1])
	if age > 0.12:
		k.text(Vector2(cx - w * 0.5 + 50.0, y + 32.0), nm, Kit.L, INK, 0, Kit.head)
		var g: Texture2D = portraits.gun(st.out_gun)
		if g != null:
			k.pic(g, Rect2(cx + w * 0.5 - 132.0, y + 8.0, 88.0, 34.0), _gun_ink())
	k.text(Vector2(cx, y - 10.0), "Taken out by", Kit.M, PAPER, 1, null, 0.0, 2.2)
	k.alpha = 1.0


# ---- the table ----

func _table(x: float, y: float, w: float, a := 1.0) -> float:
	var right := x + w - 60.0      # the numbers stay where the stroke still has paint
	for i in COLUMNS.size():
		k.text(Vector2(right - (COLUMNS.size() - 1 - i) * 84.0 - 20.0, y), COLUMNS[i][0].capitalize(), Kit.S, Kit.fade(SOFT, a), 1)
	y += 8.0
	var was := 0
	for r in rows():
		var id: int = r[0]
		var q: Dictionary = st.people[id]
		if r[1] != was:
			was = r[1]
			y += 8.0
		var c: Color = st.colors[r[1]]
		k.pic(STROKE, Rect2(x + 6.0, y + 2.0, w + 24.0, 40.0), Color(c.r, c.g, c.b, (0.95 if id == st.me else 0.50) * a))
		k.alpha *= a
		_round(q, Vector2(x + 22.0, y + 22.0), 20.0, PAPER)
		k.alpha /= maxf(a, 0.001)
		k.text(Vector2(x + 56.0, y + 29.0), k.fit(q["name"], Kit.L, w - 108.0 - COLUMNS.size() * 84.0), Kit.L, Kit.fade(INK, a), 0, Kit.head)
		for i in COLUMNS.size():
			var v: int = st.tally[id][COLUMNS[i][1]]
			k.text(Vector2(right - (COLUMNS.size() - 1 - i) * 84.0 - 20.0, y + 30.0), str(v), Kit.L + 2.0, Kit.fade(INK, a * (1.0 if v > 0 else 0.45)), 1, Kit.num)
		y += 46.0
	return y


func _score(v: Vector2, size: float, a := 1.0) -> void:
	if st.solo:
		k.text(v, "%d of %d" % [st.points[0], st.goal], size, Kit.fade(INK, a), 1, Kit.num)
		return
	for s in 2:
		var d := 1.0 if s == 1 else -1.0
		var m := v + Vector2(d * size * 0.75, -size * 0.36)
		var col: Color = st.colors[s]
		k.pic(BLOT, Rect2(m - Vector2.ONE * size * 0.82, Vector2.ONE * size * 1.64), Kit.fade(col, a))
		k.text(v + Vector2(d * size * 0.75, 0), str(st.points[s]), size, Kit.fade(INK, a), 1, Kit.num)


func _sheet(r: Rect2, wash: Color) -> void:
	k.pic(SHEET, Rect2(r.position + Vector2(8, 9), r.size), wash)
	k.pic(SHEET, r, PAPER)


func _board() -> void:
	var n: int = st.people.size()
	var w := 640.0
	var h := 122.0 + n * 46.0
	var x := W * 0.5 - w * 0.5
	var y := 84.0
	k.alpha = board_t
	_sheet(Rect2(x - 44.0, y, w + 88.0, h + 24.0), st.colors[0])
	k.text(Vector2(x, y + 52.0), "%s  ·  %s" % [title(), st.place()], Kit.M, SOFT)
	_score(Vector2(W * 0.5, y + 56.0), 30.0)
	_table(x, y + 92.0, w)
	k.alpha = 1.0


## A sheet of paper laid on the picture: the winners stand on it, out over its edge.
func _result() -> void:
	var age: float = st.t - st.phase_at
	var a := Kit.out_cubic((age - 0.1) / 0.35)
	if a <= 0.0:
		return
	var won: int = st.result()
	var col: Color = st.colors[won] if won < 2 else PAPER.darkened(0.2)
	var n: int = st.people.size()
	var w := minf(980.0, W - 60.0)
	var h := 292.0 + n * 46.0
	var x := W * 0.5 - w * 0.5
	var y := maxf((H - h) * 0.5 + 24.0, 74.0) + (1.0 - a) * 40.0
	k.alpha = a
	k.poly(PackedVector2Array([Vector2(0, 0), Vector2(W, 0), Vector2(W, H), Vector2(0, H)]), Color(INK.r, INK.g, INK.b, 0.35), false)
	_sheet(Rect2(x, y, w, h), col)
	var b := Kit.out_cubic((age - 0.3) / 0.35)
	k.alpha = b
	var ids: Array = st.sides[won] if won < 2 else st.sides[0]
	var head_x := x + 60.0
	for i in mini(ids.size(), 2):
		var rr := 84.0 if ids.size() < 2 else 66.0
		var m := Vector2(x + 50.0 + rr + i * (rr * 2.0 - 8.0), y + 62.0)
		k.pic(SPLASH, Rect2(m - Vector2.ONE * rr * 1.5, Vector2.ONE * rr * 3.0), col)
		_round(st.people[ids[i]], m, rr * Kit.pop((age - 0.3 - 0.1 * i) / 0.35), PAPER)
		head_x = m.x + rr + 34.0
	k.text(Vector2(head_x, y + 112.0), verdict().capitalize(), Kit.X3 + 12.0, INK, 0, Kit.head)
	_score(Vector2(x + w - 130.0, y + 110.0), 52.0)
	var d := Kit.out_cubic((age - 0.5) / 0.4)
	k.alpha = d
	if st.walkover:
		k.text(Vector2(head_x + 2.0, y + 140.0), "The other side has left", Kit.M, SOFT)
	var end := _table(x + 50.0, y + 180.0, w - 100.0)
	k.text(Vector2(x + 56.0, end + 24.0), own_line(), Kit.M, INK)
	k.text(Vector2(x + w - 56.0, end + 24.0), "Next match in %d" % int(ceil(maxf(st.time_left, 0.0))), Kit.M, SOFT, 2)
	k.alpha = 1.0


# ---------------------------------------------------------------- in the world

func plate(v: Vector2, q: Dictionary, size: float) -> void:
	var col: Color = st.colors[maxi(q["side"], 0)]
	k.text(v + Vector2(0, -16.0 * size), q["name"], Kit.S * size, PAPER, 1, null, 0.0, 2.2)
	_blots(v + Vector2(0, -5.0), q["hp"], 5.5 * size, 15.0 * size, col if q["safe"] <= 0.0 else Kit.NEUTRAL)


func mark(v: Vector2, icon: String, col: Color, label: String, dir: Vector2) -> void:
	var r := 13.0 if icon != "" else 7.0
	k.disc(v, r + 2.0, INK)
	k.disc(v, r, col)
	if icon != "":
		Icons.draw(k, icon, v, 7.5, INK)
	if dir != Vector2.ZERO:
		var side := dir.orthogonal()
		var q := v + dir * (r + 13.0)
		k.poly(PackedVector2Array([q + dir * 2.0, q - dir * 9.0 + side * 8.0, q - dir * 9.0 - side * 8.0]), INK)
		k.poly(PackedVector2Array([q - dir, q - dir * 8.0 + side * 5.0, q - dir * 8.0 - side * 5.0]), col)
	k.text(v + Vector2(0, r + 16.0), label if icon == "" else "", Kit.S, PAPER, 1, null, 0.0, 2.2)

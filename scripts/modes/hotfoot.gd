extends "res://scripts/modes/mode_base.gd"
## HOTFOOT (prototype). The bare ground burns.
##
##   - Inside the ring of the field everybody earns 1 point a second while they are "clean".
##   - Touching the map's own ground (or mud, or rock somebody soaked) is a BURN: -10 for you,
##     +3 for everyone else, the ground throws you back up and gives you a breath of energy.
##   - Built terrain is safe, whoever built it: rock, ice, puddles. And it is the only place
##     energy comes back by itself. So everyone lives on what is built, and the way to score on
##     somebody is to take their footing away: melt it, shatter it, soak it, dry it.
##   - The field itself grows a neutral perch every few seconds (rock, ice floe, puddle), so two
##     heroes who build nothing (fire against air) still have something to fight over.
##   - Energy pickups are the only free fuel in the air.
##
## Each machine watches its own player (touching ground, inside the field) and tells the host;
## the host keeps the scores.

const FIELD := 62.0               # m radius of the field
const BURN_COST := 10.0
const BURN_GIFT := 3.0            # to every other player
const BURN_FUEL := 0.6            # share of the energy bar a burn leaves you with, at least
const BURN_KICK := 15.0           # m/s upward
const PERCH_EVERY := 5.0          # s between neutral perches
const STREAK := 15.0              # s clean for a chunk of ult
const STREAK_ULT := 8.0

var clean := {}                   # host: id -> bool (scoring right now)
var burns := {}                   # id -> burns this round
var _grace := 0.0
var _pause := 0.0                 # s left of "no points after a burn"
var _was_clean := false
var _streak := 0.0
var _prev := Vector3.ZERO
var _on := ""                     # footing() this tick
var _perch_t := 0.0
var _perch_n := 0
var _rng := RandomNumberGenerator.new()
var _wall: MeshInstance3D


func _init() -> void:
	mode_id = "hotfoot"
	title = "HOTFOOT"
	rules = [
		"The bare ground burns: -10 for you, +3 for the others.",
		"Rock, ice and puddles are safe, and the only place your energy comes back.",
		"Score by staying up. Win by taking the others' footing away.",
	]
	round_time = 240.0


func setup() -> void:
	_rng.seed = 7
	_wall = MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = FIELD
	cyl.bottom_radius = FIELD
	cyl.height = 90.0
	cyl.radial_segments = 64
	cyl.cap_top = false
	cyl.cap_bottom = false
	_wall.mesh = cyl
	_wall.material_override = flat_mat(Color(1.0, 0.45, 0.2, 0.07))
	_wall.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_wall)
	_wall.global_position = centre + Vector3.UP * 20.0


func on_phase(now: String, _old: String) -> void:
	if now == "play":
		_grace = 6.0
		_pause = 0.0
		_streak = 0.0
		_was_clean = false
		_prev = player.global_position
		burns = {}
		clean = {}
		_perch_t = 0.5
		flash("GET OFF THE GROUND")
	if now == "count":
		var i := maxi(ids.find(my_id()), 0)
		var ang := i * TAU / maxf(ids.size(), 1.0)
		place(ground_at(centre + Vector3(cos(ang), 0, sin(ang)) * 10.0) + Vector3.UP, ang + PI * 0.5)


func in_field(at: Vector3) -> bool:
	return Vector2(at.x - centre.x, at.z - centre.z).length() <= FIELD


## What the local player stands on: "built", "ground" or "" (in the air).
func footing() -> String:
	if not player.is_on_floor():
		return ""
	# Looked up here: player.surface is still the old one on the tick of a landing (that burnt you
	# for landing on rock), and it is read under the middle of the body only (standing on an edge).
	for off: Vector3 in [Vector3.ZERO, Vector3(0.38, 0, 0), Vector3(-0.38, 0, 0), Vector3(0, 0, 0.38), Vector3(0, 0, -0.38)]:
		var at: Vector3 = player.global_position + off
		var hit: Dictionary = player.ray(at, at + Vector3.DOWN * 1.5)
		if hit.is_empty():
			continue
		var col = hit.collider
		if col.is_in_group("ice") or col.is_in_group("water") or (col.is_in_group("earth") and col.wet <= 0.0):
			return "built"
	return "ground"


func local_tick(delta: float) -> void:
	if phase != "play":
		return
	var on := footing()
	_on = on
	# energy only comes back on built terrain
	if on != "built" and not player.infinite_energy:
		player.regen_wait = maxf(player.regen_wait, 0.2)
	var pos: Vector3 = player.global_position
	if pos.distance_to(_prev) > 4.0:        # (the fastest anyone moves is 1.5 m a tick)
		_grace = maxf(_grace, 3.0)          # respawned or was put somewhere: a moment to get up,
		_pause = maxf(_pause, 3.0)          # but it does not pay (R was a free way out of a fall)
		_streak = 0.0
	_prev = pos
	_grace -= delta
	_pause -= delta
	if on == "ground" and _grace <= 0.0:
		_grace = 1.6
		_pause = 2.0
		_streak = 0.0
		player.velocity.y = BURN_KICK
		player.energy = maxf(player.energy, player.max_energy * BURN_FUEL)
		flash("BURNT  -%d" % int(BURN_COST), Color(1.0, 0.45, 0.25))
		claim("burn")
	var ok := _pause <= 0.0 and on != "ground" and in_field(pos)
	if ok != _was_clean:
		_was_clean = ok
		claim("clean", [ok])
	if ok:
		_streak += delta
		if _streak >= STREAK:
			_streak -= STREAK
			give_ult(STREAK_ULT)


func on_claim(from: int, what: String, a: Array) -> void:
	if phase != "play":
		return
	match what:
		"burn":
			add_score(from, -BURN_COST)
			burns[from] = int(burns.get(from, 0)) + 1
			for id in ids:
				if id != from:
					add_score(id, BURN_GIFT)
			event("burn", [from])
		"clean":
			if a.size() == 1 and a[0] is bool:
				clean[from] = a[0]


func on_event(what: String, a: Array) -> void:
	if what == "burn" and a.size() == 1 and a[0] != my_id():
		flash("%s BURNT  +%d" % [name_of(a[0]).to_upper(), int(BURN_GIFT)], Color(0.6, 1.0, 0.6))


func host_tick(delta: float) -> void:
	for id in ids:
		if clean.get(id, false):
			add_score(id, delta)
	_perch_t -= delta
	if _perch_t <= 0.0:
		_perch_t = PERCH_EVERY
		_grow_perch()


## A neutral perch somewhere in the field. Built through Fx like any player's piece, so every
## machine gets it and it melts, shatters and soaks like one.
func _grow_perch() -> void:
	var root: Node = player.structures_root
	for attempt in 6:
		var ang := _rng.randf() * TAU
		var r := sqrt(_rng.randf()) * (FIELD - 8.0)
		var at := centre + Vector3(cos(ang) * r, 0, sin(ang) * r)
		var hit := map_ray(at + Vector3.UP * 40.0, at + Vector3.DOWN * 120.0)
		if hit.is_empty() or hit.normal.y < 0.8:
			continue
		var g: Vector3 = hit.position
		match _perch_n % 4:
			0, 2:
				var h := 5.0 + _rng.randf() * 5.0
				var s = Fx.box_structure(root, Transform3D(Basis.IDENTITY, g - Vector3.UP * h * 0.5), Vector3(3.4, h, 3.4), "earth", 120.0, 40.0, "pillar")
				Fx.rise(s, g + Vector3.UP * h * 0.5, 0.3)
			1:
				Fx.disc_structure(root, g + Vector3.UP * 0.04, 4.5, 0.1, "ice", 22.0, "sheet")
			3:
				Fx.puddle(root, g, 3.0)
		_perch_n += 1
		return


func pack_extra() -> Array:
	var b := []
	for id in ids:
		b.append(int(burns.get(id, 0)))
	return b


func unpack_extra(a: Array) -> void:
	if a.size() == ids.size():
		for i in ids.size():
			burns[ids[i]] = int(a[i])


func hud_hint() -> String:
	if not in_field(player.global_position):
		return "OUTSIDE THE FIELD: no points out here"
	if _pause > 0.0:
		return "NO POINTS for %.1f s" % _pause
	if _on == "ground":
		return "GET UP: the ground burns in %.1f s" % maxf(_grace, 0.0)
	if _on == "built":
		return "SAFE FOOTING · energy refilling · burns %d" % int(burns.get(my_id(), 0))
	return "IN THE AIR · no energy refill · burns %d" % int(burns.get(my_id(), 0))


func markers() -> Array:
	if not in_field(player.global_position):
		return [[centre + Vector3.UP * 6.0, GOLD, "FIELD"]]
	return []


func log_extra() -> String:
	return "burns=%s" % str(burns)


func result_lines() -> Array:
	var out := []
	for id in ranking():
		out.append([name_of(id), "%s   (%d burns)" % [score_text(id), int(burns.get(id, 0))], shade_of(id)])
	return out

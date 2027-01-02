extends Node3D
## A weapon in the hand: the model, its moving parts, its recoil; and, as static functions, all that
## a shot shows in the world. Used by scripts/modes/inkshot.gd; decides nothing about the game.
##
##     const WeaponView = preload("res://scripts/looks/weapons/weapon_view.gd")
##     var gun := WeaponView.make("repeater", shade)      the grip is its origin, it looks along -Z
##     every frame: gun.held_by(body, aim, first, zoom)      it finds its own place: beside the shoulder of
##     the body's character (scripts/characters/aim.gd brings the hands), or in front of the eye in first
##     person. Recoil is its own business too: it is played on a node inside, so do not add any.
##     gun.fire()   gun.reload(1.6)   gun.equip()   gun.set_first_person(true)
##     WeaponView.flash(self, at, dir, id, shade)      it stays on the muzzle it was lit at
##     WeaponView.tracer(self, a, b, id, shade)
##     WeaponView.impact(self, at, normal, kind, shade)      kind = the enum in inkshot.gd
##     for s in WeaponView.shot_sounds(id, metres): _sound(s[0], at, s[1])      near, far, or both on the way
##
## The models are made by tools/weapon_<id>_build.py (Blender). Until a model is there, a stand-in of
## a few boxes in the same colours takes its place, with the same muzzle.
## The moments in CYCLE and BEATS are the ones of the sounds (tools/weapon_audio.py): change both.

const Style = preload("res://scripts/style/style.gd")
const Figure = preload("res://scripts/characters/figure.gd")
const WeaponFx = preload("res://scripts/looks/weapons/weapon_fx.gd")
const Schemes = preload("res://scripts/ui/match/schemes.gd")      # the match's ink colour
const CHEST := "res://scripts/looks/weapons/chest_view.gd"
const ART := "res://assets/weapons/"

## back m and up rad: where one shot throws the gun; side rad: at random; quick 1/s: how fast the spring is;
## part: what slides on a shot, travel m, time s (0 = by hand afterwards: CYCLE); brass: size of the spent shell
const GUNS := {
	"sidearm": {"back": 0.050, "up": 0.24, "side": 0.05, "quick": 24.0, "part": "slide", "travel": 0.030, "time": 0.085, "brass": 0.8, "tip": Vector3(0, 0.094, -0.300)},
	"repeater": {"back": 0.022, "up": 0.055, "side": 0.030, "quick": 30.0, "part": "bolt", "travel": 0.050, "time": 0.060, "brass": 0.8, "tip": Vector3(0, 0.092, -0.468)},
	"scatter": {"back": 0.095, "up": 0.34, "side": 0.06, "quick": 15.0, "part": "pump", "travel": 0.075, "time": 0.0, "brass": 1.7, "tip": Vector3(0, 0.108, -0.420)},
	"longshot": {"back": 0.110, "up": 0.26, "side": 0.04, "quick": 13.0, "part": "bolt", "travel": 0.090, "time": 0.0, "brass": 1.4, "tip": Vector3(0, 0.094, -0.850)},
}
const DAMP := 0.78                                   # of critical: one small swing past rest, then still
const MOST := 2.2                                    # automatic fire piles up to this many shots' worth
## After a shot, by hand: s when the part starts back, s when it starts home.
const CYCLE := {"scatter": [0.34, 0.50], "longshot": [0.42, 0.66]}
## A reload, in shares of its whole length: the magazine leaves, the new one is home, the action closes.
const BEATS := {"sidearm": [0.17, 0.50, 0.79], "repeater": [0.14, 0.53, 0.765], "longshot": [0.28, 0.545, 0.773]}
const SHELLS := [0.116, 0.305, 0.495]                # the scatter's: three cartridges, then the pump
const PUMP := [0.737, 0.821]
const EQUIP := {"sidearm": [0.30, 0.16], "repeater": [0.34, 0.26], "scatter": [0.40, 0.24], "longshot": [0.45, 0.30]}   # s to come up, s when its action is worked

## How a surface is shaded, by the longest of these words in its material's name: uniforms of gun.gdshader.
const SHADE := {
	"steel": {"metal": 0.85, "shine": 0.95, "dull": 0.22, "spark": 1.0, "edge": 1.0},
	"gunmetal": {"metal": 0.55, "shine": 0.55, "dull": 0.34, "spark": 0.7, "edge": 1.0, "edge_color": Color(0.66, 0.70, 0.80)},
	"frame": {"metal": 0.35, "shine": 0.45, "dull": 0.40, "spark": 0.5, "edge": 0.8, "edge_color": Color(0.62, 0.62, 0.78)},
	"polymer": {"metal": 0.0, "shine": 0.20, "dull": 0.75, "spark": 0.15, "spark_size": 0.10, "edge": 0.45, "edge_color": Color(0.42, 0.43, 0.50)},
	"grip": {"metal": 0.0, "shine": 0.10, "dull": 0.9, "spark": 0.06, "spark_size": 0.14, "edge": 0.5, "edge_color": Color(0.50, 0.42, 0.38)},
	"bone": {"metal": 0.0, "shine": 0.12, "dull": 0.8, "spark": 0.12, "edge": 0.4, "edge_color": Color(1.0, 0.97, 0.9)},
	"brass": {"metal": 0.9, "shine": 1.0, "dull": 0.25, "spark": 1.0, "edge": 0.9, "edge_color": Color(1.0, 0.86, 0.58)},
	"lens": {"metal": 0.0, "shine": 1.3, "dull": 0.05, "spark": 1.4, "edge": 0.0, "tint": Color(0.55, 0.80, 1.0)},
	"dark": {"metal": 0.0, "shine": 0.05, "dull": 0.9, "spark": 0.0, "edge": 0.2},
}
const GUN_SHADER := "res://scripts/looks/weapons/gun.gdshader"
const GLASS_SHADER := "res://scripts/looks/weapons/ink_glass.gdshader"
const BIG := 1.32                    # drawn this much bigger in third person: it is four metres away
const SMALL := 0.55                 # first person: everything is this small and that much closer (view/arms.gd)
## First person, before SMALL: where the grip is (right, up, back of the eye), and while it is being pulled up.
const EYE := {"sidearm": Vector3(0.14, -0.185, -0.46), "repeater": Vector3(0.19, -0.235, -0.36),
	"scatter": Vector3(0.20, -0.245, -0.34), "longshot": Vector3(0.19, -0.235, -0.30)}

static var _mats := {}              # every surface like it on every gun shares one
static var _outline := {}          # width -> material
static var _live: Array = []       # every weapon in the scene, so that a flash finds the muzzle it belongs to

var id := "sidearm"
var shade := Color.WHITE
var muzzle: Node3D
var support: Node3D                # where a left hand would hold it

var _kick := Node3D.new()          # recoil and handling move this, never the node itself
var _skel: Skeleton3D
var _bones := {}                   # name -> [index, rest position, rest rotation]
var _eject := Vector3(0.03, 0.11, -0.05)
var _first := false
var _who = null                    # the body that holds it (held_by)
var _cam: Camera3D
var _dir := Vector3.FORWARD
var _zoom := 0.0
var _parts := {}                   # moving parts that are objects of their own: name -> [node, its place]
var _mag_out := Vector3.DOWN
var _hand := Vector3.ZERO          # where the left hand is, in the gun's space
var _sway := Vector2.ZERO          # first person: the gun trails a turning view a little
var _look := Vector2.ZERO
var _busy := false                 # something on it is moving

var _x := Vector3.ZERO             # the spring: back (m), up (rad), side (rad)
var _v := Vector3.ZERO
var _tip_was := Vector3.INF        # where the muzzle was when the last shot went off
var _bash_t := 99.0                # s since the last blow with it (bash)
var _shot_t := 99.0                # s since the last shot
var _shell_due := false
var _re_t := 0.0                   # s into the reload, and its length (0 = none)
var _re_len := 0.0
var _up_t := 99.0                  # s since it was taken in hand


# ---------------------------------------------------------------- making one

static func make(weapon: String, colour: Color) -> Node3D:
	var v = load("res://scripts/looks/weapons/weapon_view.gd").new()
	v._build(weapon, colour)
	return v


static func chest(tier: int) -> Node3D:
	var c = load(CHEST).new()
	c.build(tier)
	return c


## The gun that lies somewhere on the map (pickup_view.gd).
static func pickup(weapon: String, tier: int) -> Node3D:
	var v = load("res://scripts/looks/weapons/pickup_view.gd").new()
	v.build(weapon, tier)
	return v


## Called by scripts/warmup.gd behind the home screen: the models are read once, ahead of time.
static func warm_up() -> void:
	for n in ["sidearm", "repeater", "scatter", "longshot"]:
		var s := model(n)
		if s != null:
			s.free()


## The model file of that name, or null when it has not been built.
static func model(n: String) -> Node3D:
	var path := ART + n + ".glb"
	if not FileAccess.file_exists(path) and not ResourceLoader.exists(path):
		return null
	return Figure.load_glb(path)


static func ink_glass(c: Color) -> ShaderMaterial:
	var key := "glass" + c.to_html()
	if not _mats.has(key):
		var m := ShaderMaterial.new()
		m.shader = load(GLASS_SHADER)
		m.set_shader_parameter("ink_color", c)
		_mats[key] = m
	return _mats[key]


## The materials of a weapon or a chest; its "glass" becomes `glass`. `line` = m, the ink outline: a
## hero's would swallow a trigger.
static func dress(scene: Node3D, glass: Material, line := 0.0016) -> void:
	for a in scene.find_children("*", "AnimationPlayer", true, false):
		a.queue_free()
	var ink: ShaderMaterial = _outline.get(line)
	if ink == null:
		ink = ShaderMaterial.new()
		ink.shader = load(Figure.HULL_SHADER)
		ink.set_shader_parameter("width", line)
		ink.set_shader_parameter("min_px", 0.8)
		ink.set_shader_parameter("max_px", 3.0)
		_outline[line] = ink
	Figure.dress(scene)                     # what casts the shadow, and how far off the outline is drawn
	for n in scene.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n
		mi.extra_cull_margin = 0.5
		if String(mi.name).ends_with("Hull"):
			mi.material_override = ink
		if mi.mesh == null or mi.material_override != null:
			continue
		for i in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(i)
			if src != null and src.resource_name.to_lower().contains("glass"):
				mi.set_surface_override_material(i, glass)
			elif src is BaseMaterial3D:
				mi.set_surface_override_material(i, _paint(src))


static func _paint(src: BaseMaterial3D) -> ShaderMaterial:
	var nm := src.resource_name.to_lower()
	var best := ""
	for k: String in SHADE:
		if nm.contains(k) and k.length() > best.length():
			best = k
	var key := "%s|%s|%s" % [best, src.albedo_color.to_html(), src.albedo_texture.get_rid() if src.albedo_texture != null else ""]
	if _mats.has(key):
		return _mats[key]
	var m := ShaderMaterial.new()
	m.shader = load(GUN_SHADER)
	m.set_shader_parameter("albedo", src.albedo_color)
	if src.albedo_texture != null:
		m.set_shader_parameter("paint", src.albedo_texture)
	var o: Dictionary = SHADE.get(best, SHADE["polymer"])
	for u in o:
		m.set_shader_parameter(u, o[u])
	_mats[key] = m
	return m


## The ink in the gun, changed while it is held.
func recolour(c: Color) -> void:
	var old: Material = ink_glass(shade)
	shade = c
	for n in find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n
		for i in mi.get_surface_override_material_count():
			if mi.get_surface_override_material(i) == old:
				mi.set_surface_override_material(i, ink_glass(c))


func _build(weapon: String, colour: Color) -> void:
	id = weapon if GUNS.has(weapon) else "sidearm"
	shade = colour
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_kick)
	muzzle = Node3D.new()
	support = Node3D.new()
	_kick.add_child(muzzle)
	_kick.add_child(support)
	muzzle.position = GUNS[id]["tip"]
	support.position = Vector3(0, 0.01, -0.22)
	var scene := model(id)
	if scene == null:
		_stand_in()
	else:
		_kick.add_child(scene)
		dress(scene, ink_glass(shade))
		_find_bones(scene)
	_hand = support.position
	_busy = true
	process_priority = 60              # after the player, its camera and the mode


func _enter_tree() -> void:
	_live.append(self)


func _exit_tree() -> void:
	_live.erase(self)


func _find_bones(scene: Node3D) -> void:
	var found := scene.find_children("*", "Skeleton3D", true, false)
	_skel = found[0] if not found.is_empty() else null
	var places := {}
	if _skel != null:
		var xf := _up_to_kick(_skel)
		for i in _skel.get_bone_count():
			var rest := _skel.get_bone_rest(i)
			_bones[_skel.get_bone_name(i)] = [i, rest.origin, rest.basis.get_rotation_quaternion()]
			places[_skel.get_bone_name(i)] = xf * _skel.get_bone_global_rest(i).origin
	for n in scene.find_children("*", "Node3D", true, false):
		var nm := String(n.name).to_lower()
		if not _bones.has(nm) and nm in ["slide", "hammer", "bolt", "pump", "shell", "mag", "trigger", "muzzle", "eject", "support", "sight", "butt", "mag_out"]:
			_parts[nm] = [n, (n as Node3D).transform]
			places[nm] = _up_to_kick(n).origin
	muzzle.position = places.get("muzzle", muzzle.position)
	support.position = places.get("support", support.position)
	_eject = places.get("eject", _eject)
	if places.has("mag_out") and places.has("mag"):
		var away: Vector3 = places["mag_out"] - places["mag"]
		if away.length() > 0.01:
			_mag_out = away.normalized()
	_part("shell", Vector3.ZERO, Quaternion.IDENTITY, 0.001)       # only seen going in


## Where a node of the model sits under _kick (it is not in the tree yet: there are no global transforms).
func _up_to_kick(n: Node) -> Transform3D:
	var xf := Transform3D.IDENTITY
	while n != null and n != _kick:
		if n is Node3D:
			xf = (n as Node3D).transform * xf
		n = n.get_parent()
	return xf


## Boxes in the right colours and lengths, for as long as there is no model.
func _stand_in() -> void:
	var tip: Vector3 = GUNS[id]["tip"]
	var long := -tip.z
	var dark: Material = Style.wash_ex(Color(0.23, 0.21, 0.33), {"local": true})
	var steel: Material = Style.wash_ex(Color(0.68, 0.71, 0.80), {"local": true})
	var cream: Material = Style.wash_ex(Color(0.94, 0.88, 0.76), {"local": true})
	var ink: Material = Style.wash_ex(shade, {"local": true})
	var fat := 0.066 if id == "scatter" else 0.046
	var rows := [[Vector3(0.042, 0.13, 0.065), Vector3(0, -0.025, 0.02), cream],
		[Vector3(fat, 0.060, long * 0.60), Vector3(0, 0.085, -long * 0.18), dark],
		[Vector3(fat * 0.5, fat * 0.5, long * 0.55), Vector3(0, tip.y, -long * 0.72), steel],
		[Vector3(0.034, 0.034, long * 0.40), Vector3(0, 0.040, -long * 0.50), ink]]
	if id != "sidearm":
		rows.append([Vector3(0.036, 0.080, 0.24), Vector3(0, 0.050, 0.22), cream])
	if id == "longshot":
		rows.append([Vector3(0.050, 0.050, 0.28), Vector3(0, 0.185, -0.04), dark])
	for r in rows:
		var box := BoxMesh.new()
		box.size = r[0]
		var mi := MeshInstance3D.new()
		mi.mesh = box
		mi.material_override = r[2]
		mi.position = r[1]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_kick.add_child(mi)


# ---------------------------------------------------------------- what it is told to do

func fire() -> void:
	var g: Dictionary = GUNS[id]
	_re_len = 0.0
	_up_t = 99.0
	_shot_t = 0.0
	_shell_due = true
	# most of the throw is there on the next frame, the rest follows as speed: a hit, not a push
	var throw := Vector3(float(g["back"]), float(g["up"]), randf_range(-1.0, 1.0) * float(g["side"]))
	if _first:
		throw *= Vector3(1.25, 0.45, 0.6)            # in front of the eye: more back, less up, or it hides the target
	var most := throw.abs() * MOST + Vector3.ONE * 0.001
	_x = (_x + throw * 0.65).clamp(-most, most)
	_v = throw * float(g["quick"]) * 0.9
	_tip_was = muzzle.global_position if is_inside_tree() else Vector3.INF
	_apply()                             # now, so that the hands go with it in this very frame
	_busy = true


## A blow with the gun: drawn back, thrown forward and across, and back in its place.
func bash() -> void:
	_re_len = 0.0
	_up_t = 99.0
	_bash_t = 0.0
	_apply()
	_busy = true


func reload(seconds: float) -> void:
	_re_t = 0.0
	_re_len = maxf(seconds, 0.2)
	_busy = true


func equip() -> void:
	_re_len = 0.0
	_shot_t = 99.0
	_up_t = 0.0
	_x = Vector3.ZERO
	_v = Vector3.ZERO
	_apply()
	_busy = true


## Your own gun in first person: recoil that stays out of the crosshair, and no shadow (the body still has its
## own).
func set_first_person(on: bool) -> void:
	if on == _first:
		return
	_first = on
	for n in _kick.find_children("*", "MeshInstance3D", true, false):
		if String(n.name).ends_with("_Shadow"):
			(n as MeshInstance3D).visible = not on


## Called every frame by the mode. `body` = the player (or the copy of another one), `aim` = where he looks,
## `zoom` 0..1. The longshot goes out of the way while zoomed: its scope is drawn by the HUD.
func held_by(body, aim: Vector3, first: bool, zoom := 0.0) -> void:
	_who = body
	_dir = aim
	_zoom = zoom
	if "cam_side_scope" in body:
		body.cam_side_scope = 0.4 if _scoped() else 0.0
	set_first_person(first)
	_cam = body.cam if first else null
	if first:
		if body.view != null and body.view.arms != null:
			body.view.arms.gun = self
	# (in first person too: the fingers in view are copies of the body's, and its shadow has the arms up)
	var ch = body.character
	if ch != null and is_instance_valid(ch) and ch.get("gun") != null:
		ch.gun.take({"two": id != "sidearm", "help": first or _re_len > 0.0, "support": support.position, "size": BIG, "node": self,
			"aiming": zoom > 0.05 or _re_len > 0.0})


func reloading() -> bool:
	return _re_len > 0.0


## For who holds it: how the gun is thrown and turned in its place right now ...
func handling() -> Transform3D:
	return _kick.transform


## ... and where the left hand belongs, in the gun's own space: the fore-end, the magazine while it is changed.
func left_hand() -> Vector3:
	return _hand


## First person: the grip and the left hand in the space of the camera, before everything is drawn SMALL.
func eye_place() -> Transform3D:
	var at: Vector3 = EYE[id]
	var t := Time.get_ticks_msec() * 0.001
	at += Vector3(_sway.x * 0.05, _sway.y * 0.05 + sin(t * 1.7) * 0.003, 0.0)
	# zoomed: towards the middle and down, out of the way of the scope's picture
	at += Vector3(-0.10, -0.55, 0.10) * smoothstep(0.1, 0.8, _zoom)
	return Transform3D(Basis(Vector3.UP, 0.035 + _sway.x * 0.25) * Basis(Vector3.RIGHT, 0.02 + _sway.y * 0.25), at)


## Your own longshot is out of sight while its scope fills the screen (in both views: it reached into the glass).
func _scoped() -> bool:
	return id == "longshot" and _zoom >= 0.55


func _set_place(dt: float) -> void:
	if _who == null or not is_instance_valid(_who):
		return
	if _first:
		if _cam == null or not is_instance_valid(_cam):
			return
		var now := Vector2(_who.yaw, _who.pitch)
		var turned := Vector2(wrapf(now.x - _look.x, -PI, PI), now.y - _look.y) / maxf(dt, 0.001)
		_look = now
		var drag := Vector2(clampf(turned.x, -7.0, 7.0) * 0.07, clampf(-turned.y, -7.0, 7.0) * 0.07)
		drag.y -= clampf(_who.velocity.y, -30.0, 30.0) * 0.006
		_sway = _sway.lerp(drag, 1.0 - exp(-11.0 * dt))
		var e := eye_place()
		visible = not _scoped()
		global_transform = _cam.global_transform * Transform3D(e.basis.scaled(Vector3.ONE * SMALL), e.origin * SMALL)
		return
	visible = not _scoped()
	var ch = _who.character
	if ch != null and is_instance_valid(ch) and ch.get("gun") != null and ch.gun.holding():
		global_transform = ch.gun.gun_place()
	else:
		global_transform = Transform3D(Basis.looking_at(_dir, Vector3.RIGHT if absf(_dir.y) > 0.95 else Vector3.UP), _who.hand_position())


# ---------------------------------------------------------------- moving

func _process(delta: float) -> void:
	_set_place(delta)
	if not _busy:
		return
	var dt := minf(delta, 0.05)
	var quick: float = GUNS[id]["quick"]
	var left := dt
	while left > 0.0:                                 # small steps: the same swing at 60 and at 240 frames a second
		var h := minf(left, 0.004)
		left -= h
		_v += (-_x * quick * quick - _v * 2.0 * DAMP * quick) * h
		_x += _v * h
	_shot_t += dt
	_bash_t += dt
	_up_t += dt
	if _shell_due and _shot_t >= (0.02 if not CYCLE.has(id) else float(CYCLE[id][0]) + 0.05):
		_shell_due = false
		_throw_shell()
	if _re_len > 0.0:
		var was := _re_t / _re_len
		_re_t += dt
		_knocks(was, _re_t / _re_len)
		if _re_t >= _re_len:
			_re_len = 0.0
	_apply()
	if _re_len <= 0.0 and _bash_t > 0.6 and _shot_t > 1.2 and _up_t > 0.8 and _x.length() < 0.0008 and _v.length() < 0.01:
		_x = Vector3.ZERO
		_v = Vector3.ZERO
		_apply()
		_busy = false


## The jolt in the gun each time metal meets metal during a reload.
func _knocks(was: float, now: float) -> void:
	var rows := []                                    # [share, back, up]
	if id == "scatter":
		for s in SHELLS:
			rows.append([s, 0.10, 0.9])
		rows.append([PUMP[0], 0.45, -0.6])
		rows.append([PUMP[1], -0.55, 1.2])
	else:
		rows = [[BEATS[id][0], 0.0, -0.7], [BEATS[id][1], 0.05, 1.7], [BEATS[id][2], -0.40, -1.1]]
	for r in rows:
		if was < float(r[0]) and now >= float(r[0]):
			_v += Vector3(float(r[1]), float(r[2]), 0.0)


## 0 at a, up to 1 from a to a + up, back to 0 from b to b + down.
static func _bump(v: float, a: float, up: float, b: float, down: float) -> float:
	return smoothstep(a, a + up, v) * (1.0 - smoothstep(b, b + down, v))


func _part(n: String, move: Vector3, turn := Quaternion.IDENTITY, size := 1.0) -> void:
	if _parts.has(n):
		var own: Transform3D = _parts[n][1]
		(_parts[n][0] as Node3D).transform = Transform3D(Basis(turn) * own.basis * Basis.from_scale(Vector3.ONE * size), own.origin + move)
	if _skel == null or not _bones.has(n):
		return
	var b: Array = _bones[n]
	var at: Vector3 = b[1]
	var rest: Quaternion = b[2]
	_skel.set_bone_pose_position(b[0], at + move)
	_skel.set_bone_pose_rotation(b[0], turn * rest)
	_skel.set_bone_pose_scale(b[0], Vector3.ONE * size)


## Everything as it stands at this moment, from the clocks alone.
func _apply() -> void:
	var g: Dictionary = GUNS[id]
	var at := Vector3(0, 0, _x.x)
	var tilt := Vector3(_x.y, _x.z, _x.z * 0.6)       # pitch (up), yaw, roll
	if _bash_t < 0.5:
		var back := _bump(_bash_t, 0.0, 0.05, 0.05, 0.05)
		var out := _bump(_bash_t, 0.05, 0.07, 0.15, 0.30)
		at += Vector3(-0.05 * out, 0.03 * out, 0.10 * back - (0.30 if _first else 0.34) * out)
		tilt += Vector3(0.25 * back - 0.15 * out, 0.95 * out - 0.35 * back, 0.55 * out)
	var travel: float = g["travel"]
	var open := 0.0                                   # 0..1: how far the action is back
	var lift := 0.0                                   # 0..1: the longshot's bolt handle
	# a shot
	if CYCLE.has(id):
		var c: Array = CYCLE[id]
		open = _bump(_shot_t, float(c[0]), 0.08, float(c[1]), 0.10)
		if id == "longshot":
			open = _bump(_shot_t, float(c[0]) + 0.07, 0.09, float(c[1]), 0.10)
			lift = _bump(_shot_t, float(c[0]), 0.07, float(c[1]) + 0.10, 0.08)
			tilt.z += 0.10 * lift
		tilt.x += 0.07 * open
	else:
		var full: float = g["time"]
		open = _bump(_shot_t, 0.0, full * 0.22, full * 0.35, full * 0.65) if _shot_t < full else 0.0
	_part("trigger", Vector3.ZERO, Quaternion(Vector3.RIGHT, -0.30 * (1.0 - smoothstep(0.05, 0.14, _shot_t))))
	_part("hammer", Vector3.ZERO, Quaternion(Vector3.RIGHT, 0.55 * _bump(_shot_t, 0.0, 0.02, 0.04, 0.05)))

	# a reload
	var left := support.position
	if id == "scatter":
		left.z += travel * open
	var mag := Vector3.ZERO
	var mag_turn := Quaternion.IDENTITY
	var mag_size := 1.0
	if _re_len > 0.0:
		var k := _re_t / _re_len
		var hold := smoothstep(0.0, 0.12, k) * (1.0 - smoothstep(0.84, 1.0, k))
		tilt += Vector3(0.30, 0.10, 0.48) * hold * (0.7 if _first else 1.0)     # turned so that the magazine shows
		at += Vector3(-0.01, 0.02 if not _first else 0.05, 0.02) * hold
		if id == "scatter":
			tilt += Vector3(0.10, 0.0, 0.55) * hold                             # belly up: the cartridges go in there
			open = _bump(k, PUMP[0], 0.045, PUMP[1], 0.05)
			var seen := 0.001
			var from := Vector3.ZERO
			for s in SHELLS:
				if k > s - 0.13 and k <= s:
					seen = 1.0
					from = Vector3(0.0, -0.13, 0.03) * (1.0 - smoothstep(s - 0.13, s, k))
			_part("shell", from, Quaternion.IDENTITY, seen)
			if k < SHELLS[2] + 0.05:
				var port := Vector3(0, 0.0, support.position.z * 0.3)
				left = port + (from if seen > 0.5 else Vector3(0.0, -0.13, 0.03))
			left.z += travel * open
		else:
			var beat: Array = BEATS[id]
			var out: float = beat[0]
			var home: float = beat[1]
			var shut: float = beat[2]
			if k < home:
				# the old one falls, and is gone; the new one comes up and is pushed the last bit home
				var fall := maxf(0.0, (k - out) * _re_len)
				var come := smoothstep(home - 0.20, home, k)
				if k < home - 0.20:
					mag = _mag_out * minf(fall * fall * 6.0 + fall * 0.35, 0.6) + Vector3(0, 0, 0.02 * minf(fall * 4.0, 1.0))
					mag_turn = Quaternion(Vector3.RIGHT, minf(fall * 1.6, 0.6))
					mag_size = 1.0 if mag.length() < 0.55 else 0.001
				else:
					mag = (_mag_out * 0.20 + Vector3(0.02, 0.0, 0.03)) * (1.0 - come)
					mag_turn = Quaternion(Vector3.RIGHT, 0.35 * (1.0 - come))
			# the left hand leaves the fore-end, fetches the magazine and comes back
			var well: Vector3 = _bones["mag"][1] if _bones.has("mag") else (_parts["mag"][1].origin if _parts.has("mag") else Vector3(0, -0.02, -0.06))
			var fetch := _bump(k, 0.04, 0.10, home + 0.02, 0.12)
			left = left.lerp(well + _mag_out * 0.09 + (mag if mag.length() < 0.3 else _mag_out * 0.25), fetch)
			if id == "longshot":
				lift = _bump(k, 0.05, 0.05, shut + 0.06, 0.05)
				open = _bump(k, 0.10, 0.05, shut, 0.06)
			else:
				open = _bump(k, shut - 0.10, 0.07, shut, 0.03)                  # drawn back, let go
	elif _bones.has("shell"):
		_part("shell", Vector3.ZERO, Quaternion.IDENTITY, 0.001)

	# being taken in hand
	var e: Array = EQUIP[id]
	var rise := clampf(_up_t / float(e[0]), 0.0, 1.0)
	if rise < 1.0:
		var q := 1.0 - rise
		q = q * q * q
		at += Vector3(0.05, -0.30, 0.10) * q
		tilt += Vector3(-1.1, 0.35, -0.3) * q
	if _up_t < 0.8:
		open = maxf(open, _bump(_up_t, float(e[1]) - 0.06, 0.06, float(e[1]) + 0.06, 0.07))
		if id == "longshot":
			lift = maxf(lift, _bump(_up_t, float(e[1]) - 0.10, 0.05, float(e[1]) + 0.13, 0.06))

	_hand = left
	_part("mag", mag, mag_turn, mag_size)
	_part(String(g["part"]), Vector3(0, 0, travel * open), Quaternion(Vector3.BACK, 1.05 * lift))
	_kick.position = at
	# the gun turns round the wrist, a little behind and below the grip
	var turn := Basis(Vector3.UP, tilt.y) * Basis(Vector3.RIGHT, tilt.x) * Basis(Vector3.BACK, tilt.z)
	var wrist := Vector3(0, -0.03, 0.06)
	_kick.transform = Transform3D(turn, at + wrist - turn * wrist)


func _throw_shell() -> void:
	if not is_inside_tree():
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null or cam.global_position.distance_to(global_position) > 22.0:
		return
	var fx := WeaponFx.of(self)
	var b := _kick.global_basis.orthonormalized()
	var size: float = float(GUNS[id]["brass"]) * _kick.global_basis.get_scale().x
	fx.shell(_kick.global_transform * _eject, b * Vector3(randf_range(1.6, 2.4), randf_range(1.6, 2.6), randf_range(0.2, 0.9)), b.z, size, WeaponFx.BRASS)


# ---------------------------------------------------------------- what a shot shows

static func flash(parent: Node, at: Vector3, dir: Vector3, weapon: String, colour: Color) -> void:
	var fx := WeaponFx.of(parent)
	if fx == null:
		return
	# hung on the muzzle it came out of: the shooter moves metres while it burns
	var hold: Node3D = null
	var best := 0.3
	for v in _live:
		# (the shot left from where the muzzle was before this kick)
		var d: float = minf(v.muzzle.global_position.distance_to(at), v._tip_was.distance_to(at))
		if d < best:
			best = d
			hold = v.muzzle
	fx.flash(at, dir, weapon, colour, hold)


static func tracer(parent: Node, a: Vector3, b: Vector3, weapon: String, colour: Color) -> void:
	var fx := WeaponFx.of(parent)
	if fx != null:
		fx.tracer(a, b, weapon, colour)


## kind: NOTHING, GROUND, ROCK, ICE, WIND, WATER, BODY, TARGET, FIRE (the enum in inkshot.gd)
static func impact(parent: Node, at: Vector3, normal: Vector3, kind: int, colour: Color) -> void:
	var fx := WeaponFx.of(parent)
	if fx == null or kind <= 0 or not at.is_finite() or normal.length() < 0.5:
		return
	var n := normal.normalized()
	var ink: Color = Schemes.ink
	var cream: Color = WeaponFx.CREAM
	if fx.crowd() > 3:            # the later pellets of a blast: a mark and a glint each
		fx.spark(at, n, 2, 0.25, cream)
		if kind == 1 or kind == 2:
			fx.blot(at, n, ink.lerp(colour, 0.45), 0.26, 5.0 if kind == 1 else 1.5)
		return
	match kind:
		1:       # the map: a splash of ink that stays, a few drops
			fx.spark(at, n, 3, 0.22, cream)
			fx.burst(at, n, 5, 4.5, 0.55, 0.06, colour, ink)
			fx.blot(at, n, ink.lerp(colour, 0.45), 0.42, 8.0)
		2:       # built rock: chips
			fx.spark(at, n, 4, 0.28, cream)
			fx.burst(at, n, 7, 6.0, 0.6, 0.07, Color(0.60, 0.47, 0.38), colour)
			fx.blot(at, n, ink.lerp(colour, 0.45), 0.34, 1.5)
		3:       # ice: bright splinters, quick
			fx.spark(at, n, 6, 0.34, Color(0.85, 0.97, 1.0))
			fx.burst(at, n, 8, 7.5, 0.7, 0.05, Color(0.75, 0.95, 1.0), cream)
		4:       # moving air takes it along: up
			fx.burst(at, (n + Vector3.UP * 1.5).normalized(), 5, 5.0, 0.4, 0.05, cream, colour)
		5:       # water: a crown
			fx.burst(at, (n + Vector3.UP * 0.8).normalized(), 8, 5.5, 0.6, 0.08, Color(0.30, 0.55, 1.0), Color(0.80, 0.92, 1.0))
		8:       # a wall of fire: it goes up in sparks
			fx.spark(at, n, 4, 0.30, Color(1.0, 0.86, 0.45))
			fx.burst(at, (n + Vector3.UP).normalized(), 7, 6.0, 0.6, 0.05, Color(1.0, 0.55, 0.18), Color(1.0, 0.86, 0.45))
		_:       # somebody: the biggest, in the shooter's colour, so a hit is seen from far off
			fx.spark(at, n, 7, 0.50, cream)
			fx.burst(at, n, 11, 6.5, 0.9, 0.11, colour, colour.lerp(cream, 0.5))


## What to play for a shot heard from `metres` away: [[name, dB], ...]. Close by the near recording, from 65 m
## on the far one, both in between. Your own shot: 0 metres.
static func shot_sounds(weapon: String, metres: float) -> Array:
	var near := "wpn_%s_fire" % weapon
	var k := clampf((metres - 30.0) / 35.0, 0.0, 1.0)
	if k <= 0.0:
		return [[near, 0.0]]
	if k >= 1.0:
		return [[near + "_far", 0.0]]
	return [[near, linear_to_db(cos(k * PI * 0.5))], [near + "_far", linear_to_db(sin(k * PI * 0.5))]]

extends Node3D
## Base of a skin's moving extras: one of these sits on every character that wears the skin,
## in the game, on other players' screens and on the home screen. Runs after the hero's own
## animation each frame, so it may turn bones a little further (turn_bone).
##
##   pieces["key"]      a "Rig_key__<bone>" piece of the .glb (a Node3D to turn, move, scale)
##   parts["Ice_head"]  a skinned mesh of the skin
##
## Override start() and move(); use speed, state, charge and ult below.

var skin                       # scripts/skins/skin.gd
var character: Node3D
var skel: Skeleton3D
var pieces := {}
var parts := {}

var player = null              # the player body, or null on the home screen
var delta := 0.0
var t := 0.0                   # s since the skin was put on
var velocity := Vector3.ZERO
var speed := 0.0               # m/s
var on_floor := true
var mode := ""                 # what the kit is doing: "trail", "jet", "hover", "burn", ...
var ult := 0.0                 # 0..1, eased: the ultimate is running
var charge := 0.0              # mythics: 0..1
var intro_t := 99.0            # s since the intro began (home screen)


func setup() -> void:
	process_priority = 10
	var b = character.get("player")
	if b != null and is_instance_valid(b) and b is CharacterBody3D:
		player = b
		b.fx_fired.connect(_fx)
	start()


## Build what you need.
func start() -> void:
	pass


## Every rendered frame, after the hero has been posed.
func move() -> void:
	pass


## A one-shot ability effect of the wearer ("dash", "blast", "ult_impact", ...).
func event(_what: String, _args: Array) -> void:
	pass


## Home screen: the skin was just picked. move() reads intro_t to play skin.intro_time seconds.
func intro() -> void:
	intro_t = 0.0


func _fx(what: String, args: Array) -> void:
	event(what, args)


func _process(d: float) -> void:
	delta = minf(d, 0.05)
	t += delta
	intro_t += delta
	var on := false
	if player != null and is_instance_valid(player):
		velocity = player.velocity
		on_floor = bool(player.remote_anim.get("on_floor", false)) if player.remote else player.is_on_floor()
		mode = String(player.el.vis().get("mode", "")) if player.el != null else ""      # (water has no vis_mode)
		if player.remote:
			var bird = player.get_node_or_null("UltFireRemote")
			var mirror = player.get_node_or_null("UltMirror")
			on = (bird != null and bird.phase != "") or (mirror != null and not mirror.ending) or mode == "tide"
		elif player.get("ult") != null:
			on = player.ult.is_active()
		charge = float(player.get_meta("skin_charge", 0.0))
	speed = velocity.length()
	ult = move_toward(ult, 1.0 if on else 0.0, delta * 3.0)
	if skel != null and is_instance_valid(skel):
		move()


## 0 -> 1 -> 0 over the intro, with soft ends.
func intro_k() -> float:
	var f := intro_t / maxf(skin.intro_time, 0.01)
	return smoothstep(0.0, 0.18, f) * (1.0 - smoothstep(0.75, 1.0, f)) if f < 1.0 else 0.0


## Turn a bone further than the hero's pose, `angle` radians round `axis` (skeleton space: x =
## the character's right, y = up, z = back).
func turn_bone(bone: String, axis: Vector3, angle: float) -> void:
	var b := skel.find_bone(bone)
	if b < 0 or absf(angle) < 0.0001:
		return
	# (the parents' turn, multiplied up here: asking the skeleton for a global pose between two
	# changes makes it work out every bone again, which cost 0.2 ms per wearer)
	var turn := Quaternion.IDENTITY
	var par := skel.get_bone_parent(b)
	while par >= 0:
		turn = skel.get_bone_pose_rotation(par) * turn
		par = skel.get_bone_parent(par)
	var local := (turn.inverse() * axis).normalized()
	skel.set_bone_pose_rotation(b, Quaternion(local, angle) * skel.get_bone_pose_rotation(b))


## Turn a hanging piece from its rest position.
func turn_piece(piece: String, axis: Vector3, angle: float, size := 1.0) -> void:
	var n: Node3D = pieces.get(piece)
	if n != null:
		n.transform = (n.get_meta("rest") as Transform3D) * Transform3D(Basis(axis, angle).scaled(Vector3.ONE * size), Vector3.ZERO)


func _exit_tree() -> void:
	if player != null and is_instance_valid(player) and player.fx_fired.is_connected(_fx):
		player.fx_fired.disconnect(_fx)

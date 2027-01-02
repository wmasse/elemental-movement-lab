extends RefCounted
## Aiming a pistol, shared by the five hero rigs: when a shot goes off, the arm comes up along the
## line of fire, the chest and the eyes turn with it, and a moment later the pose lets go again.
## It is laid over whatever the body is doing (running, falling, an ability), by weight.
##
##     const Aim = preload("res://scripts/characters/aim.gd")
##     var gun := Aim.new()
##     func aim_at(point: Vector3, seconds := 0.7): gun.at(point, seconds)     a shot went to `point`
##     gun.step(dt, self, look)       every frame, first thing in animate(). look = where the player looks
##
## What a rig reads afterwards:
##   k       0..1   how much of the aiming pose: up in about 0.1 s, down in about 0.35 s
##   dir     where the arm points, in the WORLD (unit length, the kick of the shot included)
##   kick    1..0   just after a shot
##
## The body faces where it runs, which can be away from the target, and no chest turns that far. So
## past what the chest and the arm can reach, step() turns the whole character round its own
## middle for as long as the pose lasts (`turn`).
##
## HOLDING (Inkshot): while take() is called every frame, the pose stays up all the time and the gun
## has a place of its own: beside the right shoulder, on the line of fire. Each rig calls
##     gun.hold(dt, self, skel, state)       last thing in animate(), after its bones are written
## which decides where the gun is (`place`, in the character's own space) and brings the hands to it,
## whatever the rest of the body does. An ability that needs a hand gets it for its moment (_need()).
## Afterwards: palm(side) is the world position of a hand, 0 left, 1 right.

const LN2 := 0.69314718
const REACH_LEFT := 0.6          # radians the chest and the right arm cover without the body turning,
const REACH_RIGHT := 1.1         # across the chest and out to the right

var k := 0.0
var dir := Vector3.FORWARD
var kick := 0.0
var turn := 0.0

var _point := Vector3.ZERO
var _has_point := false
var _left := 0.0
var _age := 99.0

# ---- holding
## The bones of an arm have other names in every rig.
const UPPER := ["upperarm_", "upper_arm_", "arm_u_"]
const LOWER := ["forearm_", "arm_l_"]
const PALM := 0.075              # m from the wrist to the middle of the palm
## Where the grip is on a level line of fire (right, up, back): x from the shoulder joint outward, so that
## the gun shows past the shoulder from behind, y and z from the middle between the shoulders.
const READY_ONE := Vector3(0.13, 0.11, -0.40)
const READY_TWO := Vector3(0.10, 0.11, -0.20)
## Not firing: the muzzle comes up and in, which shows the gun from its side (radians up, left).
const REST_ONE := Vector2(0.45, 0.15)
const REST_TWO := Vector2(0.42, 0.50)
const REST_AFTER := 1.1          # s without a shot
const FORE_FINGERS := Vector3(0.62, 0.30, -0.72)      # the hand under the fore-end: where its fingers point, and
const FORE_SPOT := Vector3(-0.024, -0.030, 0.0)       # where its palm is from the gun's support point
const TWIST_TWO := -0.80         # both hands on a long gun: the left shoulder comes forward

var held := {}                   # what take() gave; empty = nothing in the hands
var place := Transform3D.IDENTITY     # the gun in the character's space, size included
var hands := [0.0, 0.0]          # how far each hand is on the gun (left, right)
var gun_side := 1                # the hand that holds it: 1 right, 0 left (the right one is on a rope)

var sleeve := 1.0                # a rig with wide sleeves: how much a forearm shrinks while its hand is on a gun
var left_grip := [30.0, 60.0, 30.0]      # how far the left fingers close (face.gd): round a fore-end, tighter round a pistol
var on_rope := false             # the left hand is on a rope (the water hero)

var _shrunk := false
var _held_left := 0.0
var _rest := 0.0                 # 0 on the line of fire .. 1 at rest
var _sides := []
var _skel: Skeleton3D
var _palms := [Vector3.ZERO, Vector3.ZERO]
var _body: Node3D
var _side_k := 1.0               # eased gun_side


## The player has this in the hands; call it every frame. `spec`: "two" (both hands), "support" (Vector3,
## where the left palm goes, in the gun's space), "size" (drawn size), "node" (the weapon view or null).
func take(spec: Dictionary) -> void:
	held = spec
	_held_left = 0.3


func holding() -> bool:
	return not held.is_empty() and _body != null      # (before the first hold() no hand has a place)


func at(point: Vector3, seconds := 0.7) -> void:
	_has_point = point.is_finite()
	_point = point if _has_point else Vector3.ZERO
	_left = clampf(seconds, 0.0, 5.0)
	_age = 0.0
	kick = 1.0


## `body` = the character (its parent is the node that faces the way the player runs; front = -Z).
func step(dt: float, body: Node3D, look: Vector3) -> void:
	_left -= dt
	_age += dt
	_held_left -= dt
	if _held_left <= 0.0 and not held.is_empty():
		held = {}
	var on := _left > 0.0 or not held.is_empty()
	k = lerpf(k, 1.0 if on else 0.0, _damp(dt, 0.03 if on else 0.1))
	kick = lerpf(kick, 0.0, _damp(dt, 0.06))
	if not on and k < 0.004:
		k = 0.0
		kick = 0.0
		if turn != 0.0:
			turn = 0.0
			body.rotation.y = 0.0
		return
	# at the point that was hit first, then wherever the player looks (the pistol does the same)
	var d := look.normalized() if look.length() > 0.01 else dir
	var from := body.global_position + Vector3.UP * 0.45
	if _has_point and _point.distance_to(from) > 1.0:
		var pd := (_point - from).normalized()
		if pd.dot(d) > -0.5:
			d = pd.lerp(d, smoothstep(0.15, 0.5, _age)).normalized()
	d = (d + Vector3.UP * 0.2 * kick * (1.0 - absf(d.y))).normalized()
	# (a fresh pose starts on the line at once: there is no old direction to come from)
	if k < 0.3 or dir.dot(d) < -0.5:
		dir = d
	else:
		dir = dir.lerp(d, _damp(dt, 0.025)).normalized()
	# turn the body when the line leaves the reach of chest and arm
	var want := 0.0
	var par := body.get_parent() as Node3D
	if on and par != null and Vector2(dir.x, dir.z).length() > 0.15:
		var l := par.global_basis.orthonormalized().inverse() * dir
		var a := atan2(-l.x, -l.z)                 # + = to the left
		var reach := REACH_LEFT if a > 0.0 else REACH_RIGHT
		if not held.is_empty():
			reach = 0.45
		want = signf(a) * maxf(0.0, absf(a) - reach)
	turn = wrapf(lerp_angle(turn, want, _damp(dt, 0.05)), -PI, PI)
	body.rotation.y = turn


static func _damp(dt: float, halflife: float) -> float:
	return 1.0 - exp(-LN2 * dt / maxf(halflife, 0.0001))


# ---- for the rigs whose front is -Z and whose arms hang straight down at rest

## How far left (+) of the front a direction lies, radians; fades out when it is nearly vertical.
static func side(d: Vector3) -> float:
	var flat := Vector2(d.x, d.z).length()
	return atan2(-d.x, -d.z) * smoothstep(0.05, 0.3, flat) if flat > 0.001 else 0.0


## Turn of an upper arm that points it along `d` (given in the chest's frame). The elbow's hinge
## stays level, so the forearm bends upward; `drop` radians lower to leave room for that bend.
static func arm(d: Vector3, drop := 0.0) -> Quaternion:
	return Quaternion(Vector3.UP, side(d)) * Quaternion(Vector3.RIGHT, acos(clampf(-d.y, -1.0, 1.0)) - drop)


## Turn of a head that looks along `d` (given in the frame of whatever the head sits on).
static func gaze(d: Vector3) -> Quaternion:
	return Quaternion(Vector3.UP, clampf(side(d), -1.1, 1.1)) \
			* Quaternion(Vector3.RIGHT, clampf(asin(clampf(d.y, -1.0, 1.0)), -0.7, 0.7))


## Twist for the chest: part of the way toward the line, the right shoulder leading.
static func chest(d: Vector3) -> float:
	return clampf(side(d) * 0.4, -0.5, 0.5) + 0.3


## The same for this moment: a long gun wants the other shoulder forward.
func twist(d: Vector3) -> float:
	if held.is_empty():
		return chest(d)
	return clampf(side(d) * 0.75, -0.7, 0.7) + (TWIST_TWO * hands[0] if held.get("two", false) else 0.15)


# ---------------------------------------------------------------- holding a gun

## Which hands an ability needs right now: [left, right], 0..1.
func _need(state: Dictionary) -> Array:
	var mode := String(state.get("mode", ""))
	var l := 0.0
	var r := 0.0
	match mode:
		"glide", "jet", "hover", "burn", "trail":
			l = 1.0              # one wing, one palm, one hand on the ice; the other keeps the gun
		"zip":
			l = 1.0
		"slam":
			l = 1.0
			r = 1.0
	if float(state.get("since_cast", 99.0)) < 0.30:
		l = 1.0
		r = 1.0
	if String(state.get("ult", "")) != "":
		l = 1.0
		r = 1.0
	if _age < 0.35 and mode != "slam":
		r = 0.0                  # a shot just now: the gun comes first
		l = l if mode != "" else 0.0
	return [l, r]


## `rope`: the hand that is on a rope, 0 or 1; -1 = none.
func hold(dt: float, body: Node3D, skel: Skeleton3D, state: Dictionary, rope := -1) -> void:
	_body = body
	if held.is_empty() or k < 0.01 or skel == null:
		hands = [0.0, 0.0]
		if _shrunk:
			_shrink(1.0, 1.0)
		return
	if _skel != skel:
		_skel = skel
		_measure(body, skel)
	if _sides.size() < 2:
		return
	if sleeve < 1.0:
		_shrink(lerpf(1.0, sleeve, hands[0] * k), lerpf(1.0, sleeve, k))
	left_grip = [30.0, 60.0, 30.0] if held.get("two", false) else [60.0, 80.0, 45.0]
	gun_side = 0 if rope == 1 else 1
	on_rope = rope >= 0
	_side_k = lerpf(_side_k, float(gun_side), _damp(dt, 0.05))
	var need := _need(state)
	var off := 1 - gun_side
	var want := [0.0, 0.0]
	want[gun_side] = 1.0 - float(need[1]) * 0.85
	want[off] = (1.0 - float(need[0])) if (held.get("two", false) or held.get("help", false)) and rope < 0 else 0.0
	for i in 2:
		hands[i] = lerpf(hands[i], want[i], _damp(dt, 0.045 if want[i] < hands[i] else 0.07))

	var to_body := body.global_transform.affine_inverse() * skel.global_transform
	var size: float = held.get("size", 1.0)
	var sh := [Vector3.ZERO, Vector3.ZERO]
	for i in 2:
		sh[i] = to_body * skel.get_bone_global_pose(_sides[i]["u"]).origin
	var mid: Vector3 = (sh[0] + sh[1]) * 0.5
	var d := (body.global_basis.orthonormalized().inverse() * dir).normalized()
	var flat := Vector3(d.x, 0, d.z)
	var line := Basis.looking_at(d, Vector3.RIGHT if absf(d.y) > 0.97 else Vector3.UP)
	# the arms follow the line up and down, but not all the way: straight down it would be in the legs
	var level := Basis.looking_at(flat.normalized() if flat.length() > 0.1 else Vector3.FORWARD, Vector3.UP)
	var arms := level * Basis(Vector3.RIGHT, clampf(asin(clampf(d.y, -1.0, 1.0)), -0.85, 0.95))
	var two: bool = held.get("two", false)
	var ready: Vector3 = READY_TWO if two else READY_ONE
	ready.x = (ready.x + sh[0].distance_to(sh[1]) * 0.5) * lerpf(-1.0, 1.0, _side_k)
	var calm: bool = _age > REST_AFTER and not held.get("aiming", false)
	_rest = lerpf(_rest, 1.0 if calm else 0.0, _damp(dt, 0.12 if calm else 0.012))
	var easy: Vector2 = REST_TWO if two else REST_ONE
	line = line * Basis(Vector3.UP, easy.y * _rest * lerpf(-1.0, 1.0, _side_k)) * Basis(Vector3.RIGHT, easy.x * _rest * (1.0 - absf(d.y)))
	var at := mid + arms * ready
	# nothing is held farther away than the arm is long
	var s: Dictionary = _sides[gun_side]
	var reach: float = (s["l1"] + s["l2"]) * 0.97
	var from: Vector3 = sh[gun_side]
	if at.distance_to(from) > reach:
		at = from + (at - from).normalized() * reach
	# ... and a long gun comes in until the other hand reaches its fore-end
	if two and rope < 0:
		var o: Dictionary = _sides[off]
		var fore: Vector3 = held.get("support", Vector3(0, 0, -0.2))
		var far_hand := at + line * ((fore + FORE_SPOT) * size) - line * FORE_FINGERS.normalized() * PALM
		var lack: float = far_hand.distance_to(sh[off]) - (o["l1"] + o["l2"]) * 0.97
		if lack > 0.0:
			at += (sh[off] - far_hand).normalized() * minf(lack, 0.25) * hands[off]
	# while an ability has the hand, the gun goes where the hand goes, its muzzle up
	var free: float = 1.0 - hands[gun_side]
	if free > 0.01:
		var hb := to_body * skel.get_bone_global_pose(s["h"])
		var palm_now := hb.origin + (hb.basis.orthonormalized() * (s["rest_down"] as Vector3)) * PALM
		at = at.lerp(palm_now, smoothstep(0.0, 1.0, free))
		line = line * Basis(Vector3.RIGHT, 0.5 * free)
	place = Transform3D(line * Basis.from_scale(Vector3.ONE * size), at)
	# the gun's own kick and handling move the hands with it
	var node = held.get("node")
	var moved := place
	var support: Vector3 = held.get("support", Vector3(0, 0, -0.2))
	if node != null and is_instance_valid(node):
		moved = place * node.handling()
		support = node.left_hand()
	var g := moved.basis.orthonormalized()
	for i in 2:
		var w: float = smoothstep(0.0, 1.0, hands[i]) * k
		if w > 0.004:
			var fingers := Vector3(0.0, -0.25, -1.0)
			var thumb := Vector3(0.0, 1.0, -0.25)
			var spot := Vector3(0.008 if i == 1 else -0.008, -0.012, 0.012)
			if i != gun_side:
				# under the fore-end, palm up, the thumb on the near side
				fingers = FORE_FINGERS
				thumb = Vector3(-0.75, 0.30, -0.55)
				spot = support + FORE_SPOT
			var target := moved * spot - (g * fingers).normalized() * PALM
			if i != gun_side:
				# out of reach for a moment (recoil, a stride): the hand slides back along the gun, never off it
				var arm_long: float = (_sides[i]["l1"] + _sides[i]["l2"]) * 0.985
				for n in 3:
					var short: float = target.distance_to(sh[i]) - arm_long
					if short > 0.0:
						target += g.z * minf(short * 1.4, 0.10)
			_reach(skel, to_body, i, sh[i], target, g * fingers, g * thumb, w)
		var hp := to_body * skel.get_bone_global_pose(_sides[i]["h"])
		_palms[i] = hp.origin + (hp.basis.orthonormalized() * (_sides[i]["rest_down"] as Vector3)) * PALM


## The forearms (left, right), sleeves and all, this much smaller; the hands keep their size.
func _shrink(left: float, right: float) -> void:
	_shrunk = minf(left, right) < 0.999
	if _skel == null or not is_instance_valid(_skel) or _sides.size() < 2:
		return
	for i in 2:
		var s: Dictionary = _sides[i]
		var by := left if i == 0 else right
		s["l2"] = float(s["l2_full"]) * by
		_skel.set_bone_pose_scale(s["l"], Vector3.ONE * by)
		_skel.set_bone_pose_scale(s["h"], Vector3.ONE / by)


## World position of a hand, in the frame as it is drawn.
func palm(i: int) -> Vector3:
	return _body.get_global_transform_interpolated() * (_palms[i] as Vector3)


## Where the gun is, in the world, as it is drawn.
func gun_place() -> Transform3D:
	return _body.get_global_transform_interpolated() * place


func _measure(body: Node3D, skel: Skeleton3D) -> void:
	_sides.clear()
	var to_body := (body.global_transform.affine_inverse() * skel.global_transform).basis.orthonormalized()
	# (only which way the skeleton faces: 0 or half a turn; the pose of the moment may lean it)
	var turned := Basis.IDENTITY if to_body.z.z > 0.0 else Basis(Vector3.UP, PI)
	for tag in ["L", "R"]:
		var s := {}
		for row in [["u", UPPER], ["l", LOWER], ["h", ["hand_"]]]:
			s[row[0]] = -1
			for n in row[1]:
				if skel.find_bone(n + tag) >= 0:
					s[row[0]] = skel.find_bone(n + tag)
		if s["u"] < 0 or s["l"] < 0 or s["h"] < 0:
			_sides.clear()
			return
		var ru := turned * skel.get_bone_global_rest(s["u"]).basis
		var rl := turned * skel.get_bone_global_rest(s["l"]).basis
		var rh := turned * skel.get_bone_global_rest(s["h"]).basis
		var ou: Vector3 = turned * skel.get_bone_global_rest(s["u"]).origin
		var ol: Vector3 = turned * skel.get_bone_global_rest(s["l"]).origin
		var oh: Vector3 = turned * skel.get_bone_global_rest(s["h"]).origin
		s["l1"] = ou.distance_to(ol)
		s["l2"] = ol.distance_to(oh)
		s["l2_full"] = s["l2"]
		s["ru"] = _frame(ol - ou, Vector3.FORWARD).inverse() * ru
		s["rl"] = _frame(oh - ol, Vector3.FORWARD).inverse() * rl
		s["rh"] = _frame(oh - ol, Vector3.FORWARD).inverse() * rh
		s["rest_down"] = rh.inverse() * (oh - ol).normalized()
		_sides.append(s)


## A frame whose first axis runs along `d`, the second as near to `ref` as it can.
static func _frame(d: Vector3, ref: Vector3) -> Basis:
	var x := d.normalized()
	var y := ref - x * ref.dot(x)
	if y.length() < 0.01:
		y = Vector3.UP - x * x.y
	y = y.normalized()
	return Basis(x, y, x.cross(y))


## Two bones to a wrist at `to`, by weight `w`, over the pose that is there.
func _reach(skel: Skeleton3D, to_body: Transform3D, i: int, root: Vector3, to: Vector3, fingers: Vector3, thumb: Vector3, w: float) -> void:
	var s: Dictionary = _sides[i]
	var sg := -1.0 if i == 0 else 1.0
	var l1: float = s["l1"]
	var l2: float = s["l2"]
	var v := to - root
	var far := clampf(v.length(), absf(l1 - l2) + 0.03, (l1 + l2) * 0.995)
	v = v.normalized()
	var a := (l1 * l1 - l2 * l2 + far * far) / (2.0 * far)
	var h := sqrt(maxf(l1 * l1 - a * a, 0.0))
	var pole := Vector3(sg * 0.55, -1.0, 0.15)
	pole = (pole - v * pole.dot(v)).normalized()
	var elbow := root + v * a + pole * h
	var wrist := root + v * far
	var space := to_body.basis.orthonormalized().inverse()
	_turn(skel, s["u"], space * (_frame(elbow - root, wrist - elbow) * (s["ru"] as Basis)), w)
	_turn(skel, s["l"], space * (_frame(wrist - elbow, thumb) * (s["rl"] as Basis)), w)
	_turn(skel, s["h"], space * (_frame(fingers, thumb) * (s["rh"] as Basis)), w)


## Give a bone this orientation in the skeleton's space.
static func _turn(skel: Skeleton3D, b: int, want: Basis, w: float) -> void:
	var par := skel.get_bone_parent(b)
	var above := skel.get_bone_global_pose(par).basis.orthonormalized() if par >= 0 else Basis.IDENTITY
	var local := (above.inverse() * want).get_rotation_quaternion()
	skel.set_bone_pose_rotation(b, skel.get_bone_pose_rotation(b).slerp(local, w))

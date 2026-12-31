extends Node
## Drives one remote player's body on this machine.
##
## The body is a normal scripts/player.gd with `remote = true`: it never reads input, owns
## no active camera and runs no physics of its own. This node (a child of that body):
##   - buffers the position updates the owner sends about 30 times a second and plays them
##     back a moment in the past, interpolated, so movement is smooth;
##   - copies the small "what is the kit doing" state onto the body's element kit, so the
##     same visual code that draws the local player's abilities draws this player's too;
##   - replays one-shot ability effects (blast, slam, dash rings, ...);
##   - carries the name tag.
##
## pack() is the other half: it turns the local player into one update.

const ELS := ["earth", "ice", "air", "fire", "water"]
const SURFACES := ["ground", "ice", "water", "earth"]
## Kit variables the visuals read, per element. Sent with every update, in this order.
const KIT_VARS := {
	"earth": ["slamming"],
	"ice": ["trailing", "head", "dir"],
	"air": ["gliding"],
	"fire": ["jet_time", "burn_left", "jet_dir", "burn_dir"],
	"water": ["mode", "anchor", "rope_len"],
}
const KIT_TYPES := {
	"earth": [TYPE_BOOL],
	"ice": [TYPE_BOOL, TYPE_VECTOR3, TYPE_VECTOR3],
	"air": [TYPE_BOOL],
	"fire": [TYPE_FLOAT, TYPE_FLOAT, TYPE_VECTOR3, TYPE_VECTOR3],
	"water": [TYPE_INT, TYPE_VECTOR3, TYPE_FLOAT],
}
const HEAD := 15                 # fixed fields before the kit variables
const DELAY := 0.1               # seconds in the past the copy is shown (hides network jitter)
const MAX_EXTRAPOLATE := 0.25    # how long to coast on the last known velocity when updates stop
const INK := Color(0.13, 0.11, 0.16)
const PAPER := Color(0.97, 0.94, 0.86)

var p                      # the remote body (scripts/player.gd)
var net                    # scripts/net/net.gd
var peer_id := 0
var player_name := "Player"
var tag: Label3D
var updates := 0           # how many updates have arrived (for tests)

var _snaps: Array = []     # [time, position, velocity, model yaw], oldest first
var _offset := 0.0         # local clock minus the sender's clock
var _have_offset := false
var _model_yaw := 0.0
var _placed := false


# ---------------------------------------------------------------- sending side

## One update describing the local player.
static func pack(pl) -> Array:
	var el = pl.el
	var flags := 0
	if pl.is_on_floor():
		flags |= 1
	if pl.sliding:
		flags |= 2
	if pl.infinite_energy:
		flags |= 4
	var a := [
		Time.get_ticks_msec(), pl.global_position, pl.velocity, pl.model.rotation.y, pl.yaw, pl.pitch,
		flags, maxi(0, SURFACES.find(pl.surface)), pl.air_time, pl.wish_dir,
		clampf(pl.energy / maxf(pl.max_energy, 0.001), 0.0, 1.0), maxi(0, ELS.find(pl.el_name)),
		String(el.vis_mode), float(el.since_cast), el.vis_target,
	]
	for k in KIT_VARS[pl.el_name]:
		a.append(el.get(k))
	return a


## Reject anything that is not shaped like an update (it comes from another machine).
static func valid(a: Array) -> bool:
	if a.size() < HEAD:
		return false
	var types := [TYPE_INT, TYPE_VECTOR3, TYPE_VECTOR3, TYPE_FLOAT, TYPE_FLOAT, TYPE_FLOAT,
		TYPE_INT, TYPE_INT, TYPE_FLOAT, TYPE_VECTOR3, TYPE_FLOAT, TYPE_INT,
		TYPE_STRING, TYPE_FLOAT, TYPE_VECTOR3]
	for i in HEAD:
		if typeof(a[i]) != types[i]:
			return false
	if a[11] < 0 or a[11] >= ELS.size() or a[7] < 0 or a[7] >= SURFACES.size():
		return false
	var kt: Array = KIT_TYPES[ELS[a[11]]]
	if a.size() != HEAD + kt.size():
		return false
	for i in kt.size():
		if typeof(a[HEAD + i]) != kt[i]:
			return false
	var pos: Vector3 = a[1]
	var vel: Vector3 = a[2]
	return pos.is_finite() and vel.is_finite() and pos.length() < 100000.0


# ---------------------------------------------------------------- setup

func setup(body, the_net, id: int, shown_name: String) -> void:
	p = body
	net = the_net
	peer_id = id
	tag = Label3D.new()
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.no_depth_test = true
	tag.fixed_size = true
	tag.pixel_size = 0.0011
	tag.font_size = 30
	tag.outline_size = 10
	tag.modulate = PAPER
	tag.outline_modulate = INK
	tag.position = Vector3(0, 1.45, 0)
	tag.render_priority = 5
	tag.outline_render_priority = 4
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Bahnschrift", "Segoe UI Semibold", "Segoe UI", "Arial"])
	f.font_weight = 700
	tag.font = f
	p.add_child(tag)
	set_player_name(shown_name)
	p.visible = false   # until the first position arrives


func set_player_name(n: String) -> void:
	player_name = n
	if tag:
		tag.text = n


# ---------------------------------------------------------------- receiving side

func push(a: Array) -> void:
	updates += 1
	var el_name: String = ELS[a[11]]
	if p.el_name != el_name:
		p.set_element(el_name)

	var now := Time.get_ticks_msec() / 1000.0
	var sent: float = a[0] / 1000.0
	var off := now - sent
	if not _have_offset or absf(off - _offset) > 1.0:
		_offset = off
		_have_offset = true
	else:
		# Follow the fastest packets: a late packet must not push the whole timeline back.
		_offset = minf(off, lerpf(_offset, off, 0.02))
	var t := sent + _offset
	if not _snaps.is_empty() and t <= _snaps[-1][0]:
		return
	_snaps.append([t, a[1], a[2], a[3]])
	while _snaps.size() > 40:
		_snaps.pop_front()

	p.yaw = a[4]
	p.pitch = a[5]
	var flags: int = a[6]
	p.sliding = flags & 2 != 0
	p.infinite_energy = flags & 4 != 0
	p.surface = SURFACES[a[7]]
	p.air_time = a[8]
	p.wish_dir = a[9]
	p.energy = a[10] * p.max_energy
	p.remote_anim = {
		"on_floor": flags & 1 != 0, "sliding": p.sliding, "surface": p.surface,
		"air_time": p.air_time, "wish_dir": p.wish_dir,
	}

	var el = p.el
	el.vis_mode = a[12]
	el.since_cast = a[13]
	el.vis_target = a[14]
	var vars: Array = KIT_VARS[el_name]
	if el_name == "water":
		_water(el, a[HEAD], a[HEAD + 1])
	for i in vars.size():
		el.set(vars[i], a[HEAD + i])


## The water tendril is thrown / dropped by the kit when its mode changes: do the same here.
func _water(el, new_mode: int, anchor: Vector3) -> void:
	if new_mode == el.mode or not is_instance_valid(el.fx):
		return
	if new_mode != 0:
		el.anchor = anchor
		el.fx.cast(anchor, new_mode == 2)
	else:
		el.fx.release()


## A one-shot effect the owner's kit fired. Mirrors the calls in scripts/elements/<element>.gd.
func fx(el_name: String, what: String, a: Array) -> void:
	if not ELS.has(el_name):
		return
	if p.el_name != el_name:
		p.set_element(el_name)
	var el = p.el
	var root: Node = p.get_parent()
	match [el_name, what]:
		["earth", "build"]:
			if _args(a, [TYPE_VECTOR3, TYPE_VECTOR3, TYPE_FLOAT, TYPE_VECTOR3, TYPE_FLOAT]):
				el.EarthFx.cast(root, p.hand_position(), a[0])
				el.EarthFx.build_burst(root, a[0], a[1], a[2], a[3], a[4])
		["earth", "slam"]:
			if _args(a, [TYPE_VECTOR3, TYPE_VECTOR3]):
				el.EarthFx.slam_land(root, a[0], a[1], 7.0)
		["ice", "dash"]:
			if _args(a, [TYPE_VECTOR3]):
				el.IceFx.get_inst().dash(p, a[0])
		["ice", "wall"]:
			if _args(a, [TYPE_VECTOR3, TYPE_BASIS, TYPE_FLOAT, TYPE_FLOAT]):
				el.IceFx.get_inst().cast_wall(p, a[0], a[1], a[2], a[3])
		["ice", "sheet"]:
			if _args(a, [TYPE_VECTOR3, TYPE_FLOAT]):
				el.IceFx.get_inst().cast_sheet(p, a[0], a[1])
		["air", "jump"]:
			if _args(a, [TYPE_VECTOR3, TYPE_VECTOR3]):
				el.AirFx.jump(root, a[0], a[1])
		["air", "dash"]:
			if _args(a, [TYPE_VECTOR3, TYPE_VECTOR3, TYPE_FLOAT]):
				el.AirFx.dash(root, a[0], a[1], a[2])
		["fire", "blast"]:
			if _args(a, [TYPE_VECTOR3, TYPE_VECTOR3]) and is_instance_valid(el.fx):
				el.fx.blast(a[0], a[1])
		["water", "geyser"]:
			if _args(a, [TYPE_VECTOR3, TYPE_BOOL]) and is_instance_valid(el.fx):
				el.fx.geyser(a[0], a[1])


func _args(a: Array, types: Array) -> bool:
	if a.size() != types.size():
		return false
	for i in types.size():
		if typeof(a[i]) != types[i]:
			return false
	return true


# ---------------------------------------------------------------- playback

func _physics_process(delta: float) -> void:
	if p == null or _snaps.is_empty():
		return
	p.el.since_cast += delta
	var t := Time.get_ticks_msec() / 1000.0 - DELAY
	while _snaps.size() > 2 and _snaps[1][0] <= t:
		_snaps.pop_front()
	var a: Array = _snaps[0]
	var pos: Vector3 = a[1]
	var vel: Vector3 = a[2]
	var yaw: float = a[3]
	if _snaps.size() > 1 and t > a[0]:
		var b: Array = _snaps[1]
		var span: float = b[0] - a[0]
		if t <= b[0] and span > 0.0001:
			var k: float = (t - a[0]) / span
			pos = pos.lerp(b[1], k)
			vel = vel.lerp(b[2], k)
			yaw = lerp_angle(yaw, b[3], k)
		else:
			# Past the newest update: coast on its velocity for a moment, then hold.
			pos = b[1] + b[2] * clampf(t - b[0], 0.0, MAX_EXTRAPOLATE)
			vel = b[2]
			yaw = b[3]
	elif _snaps.size() == 1 and t > a[0]:
		pos += vel * clampf(t - a[0], 0.0, MAX_EXTRAPOLATE)

	# A respawn / restart moves the owner far in one step: jump there instead of sliding.
	var jumped: bool = not _placed or p.global_position.distance_to(pos) > 6.0 + vel.length() * 0.2
	p.global_position = pos
	p.velocity = vel
	_model_yaw = yaw
	p.model.rotation.y = yaw
	if jumped:
		p.reset_physics_interpolation()
	if not _placed:
		_placed = true
		p.visible = true


## Every rendered frame (called by the body instead of its own _process).
func frame(delta: float) -> void:
	if not _placed:
		return
	# The ice breath / skate spray lives in one shared effect node that can only follow one
	# skater at a time, so only one ice player per screen gets it (the local one first).
	# Ice effects are per player now (scripts/looks/ice/ice_fx.gd), so every skater shows them.
	p.el.frame(delta)
	if p.character:
		p.character.animate(delta, p.anim_state())

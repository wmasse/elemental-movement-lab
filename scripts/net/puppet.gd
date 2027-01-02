extends Node
## Drives one remote player's body on this machine.
##
## The body is a normal scripts/player.gd with `remote = true`: it never reads input, owns
## no active camera and runs no physics of its own. This node (a child of that body):
##   - buffers the position updates the owner sends about 30 times a second and plays them
##     back a moment in the past, interpolated, so movement is smooth. How far in the past
##     adapts to the connection: about 0.1 s on a good one, more when updates arrive unevenly.
##     When updates stop it coasts briefly on the last velocity, then stands still; when they
##     come back it eases to the true position instead of popping. A respawn is a jump, never
##     a slide across the map;
##   - copies the small "what is the kit doing" state onto the body's element kit, so the
##     same visual code that draws the local player's abilities draws this player's too;
##   - replays one-shot ability effects (blast, slam, dash rings, ...);
##   - carries the name tag.
##
## pack() is the other half: it turns the local player into one update.

const Worn = preload("res://scripts/skins/worn.gd")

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
const SEND_DT := 1.0 / 30.0      # time between two updates from the owner
const DELAY_MIN := 0.08          # seconds in the past the copy is shown, on a perfect connection
const DELAY_MAX := 0.35          # ...and on the worst one we still try to smooth
const MAX_EXTRAPOLATE := 0.25    # how long to coast on the last known velocity when updates stop
const EASE_BACK := 0.07          # seconds to ease out a position error after coasting
const INK := Color(0.13, 0.11, 0.16)
const PAPER := Color(0.97, 0.94, 0.86)

var p                      # the remote body (scripts/player.gd)
var tag: Label3D
var updates := 0           # how many updates have arrived (for tests)
var delay := 0.1           # seconds in the past the copy is shown right now (adapts, see _physics_process)
var stat_ticks := 0        # for tests: physics ticks played back,
var stat_coast := 0        # ...of which past the newest update (coasting or standing still),
var stat_jumps := 0        # ...and how many times the copy was moved in one step (respawns)

var _snaps: Array = []     # [time, position, velocity, model yaw], oldest first
var _offset := 0.0         # local clock minus the sender's clock
var _have_offset := false
var _placed := false
var _jitter := 0.0         # how unevenly updates arrive (seconds, recent worst)
var _last_arrive := 0.0
var _last_sent := 0.0
var _coasting := false
var _err := Vector3.ZERO   # shown position minus true position, eased to zero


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
	flags |= (int(pl.get_meta("skin", 0)) & 0xFF) << 8   # chosen skin (scripts/skins/): bits 8-15,
	flags |= (int(pl.get_meta("skin_parts", 0)) & 0x1FF) << 16   # a mythic's parts and colourway: 16-24,
	flags |= roundi(clampf(float(pl.get_meta("skin_charge", 0.0)), 0.0, 1.0) * 15.0) << 25   # its charge: 25-28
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

func setup(body, _net, _id: int, shown_name: String) -> void:
	p = body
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
	tag.text = n


# ---------------------------------------------------------------- receiving side

func push(a: Array) -> void:
	updates += 1
	var el_name: String = ELS[a[11]]
	# scripts/skins/skin_keeper.gd puts the skin on the figure; known before the kit is made, so its
	# effects are right from the start
	p.set_meta("skin", (a[6] >> 8) & 0xFF)
	p.set_meta("skin_parts", (a[6] >> 16) & 0x1FF)
	p.set_meta("skin_charge_to", ((a[6] >> 25) & 15) / 15.0)
	if p.el_name != el_name:
		p.set_element(el_name)
	Worn.act(p)

	var now := Time.get_ticks_msec() / 1000.0
	var sent: float = a[0] / 1000.0
	var off := now - sent
	if _last_arrive > 0.0 and sent > _last_sent:
		# Uneven arrival = the gap between two arrivals differs from the gap between their sending.
		var dev := absf((now - _last_arrive) - (sent - _last_sent))
		if dev < 1.0:
			_jitter = maxf(dev, _jitter * 0.99)
	_last_arrive = now
	_last_sent = maxf(_last_sent, sent)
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
	Worn.act(p)
	p.fx_fired.emit(what, a)   # sound hook (scripts/audio/)
	# ULTIMATES hook: every "ult_..." event belongs to scripts/ultimates/remote.gd.
	if what.begins_with("ult_"):
		load("res://scripts/ultimates/remote.gd").fx(p, el_name, what, a)
		return
	var el = p.el
	var root: Node = p.get_parent()
	match [el_name, what]:
		["earth", "build"]:
			if _args(a, [TYPE_VECTOR3, TYPE_VECTOR3, TYPE_FLOAT, TYPE_VECTOR3, TYPE_FLOAT]):
				el.EarthFx.cast(root, p.hand_position(), a[0])
				el.EarthFx.build_burst(root, a[0], a[1], a[2], a[3], a[4])
		["earth", "rampart"]:
			pass                           # (its three blocks each came as a "build")
		["earth", "slam"]:
			if _args(a, [TYPE_VECTOR3, TYPE_VECTOR3]):
				el.EarthFx.slam_land(root, a[0], a[1], 7.0)
		["earth", "step"]:
			if _args(a, [TYPE_VECTOR3, TYPE_VECTOR3]):
				el.EarthFx.build_burst(root, a[0], a[1], 0.9)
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
	stat_ticks += 1
	# Show the copy far enough in the past that the next update has normally arrived: two
	# update intervals (one may be lost) plus however unevenly they have been arriving lately.
	# Changed slowly, so the copy never visibly speeds up or stalls to catch up.
	var want := clampf(SEND_DT * 2.0 + 0.015 + _jitter * 1.5, DELAY_MIN, DELAY_MAX)
	delay = move_toward(delay, want, delta * (0.2 if want > delay else 0.04))
	var t := Time.get_ticks_msec() / 1000.0 - delay
	while _snaps.size() > 2 and _snaps[1][0] <= t:
		_snaps.pop_front()
	var a: Array = _snaps[0]
	var pos: Vector3 = a[1]
	var vel: Vector3 = a[2]
	var yaw: float = a[3]
	var coasting := false
	var last: Array = a
	if _snaps.size() > 1 and t > a[0]:
		var b: Array = _snaps[1]
		var span: float = b[0] - a[0]
		if t <= b[0] and span > 0.0001:
			# A respawn / restart moves the owner far in one step: wait at the old spot and jump
			# when its time comes, instead of sliding across the map (and dragging effects along).
			var reach: float = maxf(a[2].length(), b[2].length()) * span * 2.5 + 3.0
			if a[1].distance_to(b[1]) <= reach:
				var k: float = (t - a[0]) / span
				pos = pos.lerp(b[1], k)
				vel = vel.lerp(b[2], k)
				yaw = lerp_angle(yaw, b[3], k)
		else:
			last = b
			coasting = true
	elif t > a[0]:
		coasting = true
	if coasting:
		# Past the newest update: coast on its velocity for a moment, then stand still.
		var over: float = t - last[0]
		pos = last[1] + last[2] * clampf(over, 0.0, MAX_EXTRAPOLATE)
		vel = last[2] if over <= MAX_EXTRAPOLATE else Vector3.ZERO
		yaw = last[3]
		stat_coast += 1
	elif _coasting and _placed:
		# Updates are back: start from where the copy was shown and ease to where it really is.
		var e: Vector3 = p.global_position - pos
		_err = e if e.length() < 4.0 else Vector3.ZERO
	_coasting = coasting
	_err *= exp(-delta / EASE_BACK)
	pos += _err

	var jumped: bool = not _placed or p.global_position.distance_to(pos) > 6.0 + vel.length() * 0.2
	if jumped:
		pos -= _err
		_err = Vector3.ZERO
		if _placed:
			stat_jumps += 1
	p.global_position = pos
	p.velocity = vel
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
	Worn.act(p)
	p.set_meta("skin_charge", lerpf(float(p.get_meta("skin_charge", 0.0)), float(p.get_meta("skin_charge_to", 0.0)), 1.0 - exp(-6.0 * delta)))
	p.el.frame(delta)
	if p.character:
		p.character.animate(delta, p.anim_state())

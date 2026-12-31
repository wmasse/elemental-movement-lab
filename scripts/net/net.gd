extends Node
## Multiplayer: one player hosts, up to seven others join (ENet, Godot high-level multiplayer).
##
## How it works, in one place:
##   - PLAYERS. Every machine simulates only its own player, with the normal controller, and
##     sends its state ~30 times a second (unreliable). Everyone else shows a copy driven by
##     scripts/net/puppet.gd. Nobody's movement is checked by the host: this is a game between
##     friends, and it keeps movement exactly as responsive as solo play.
##   - BUILT TERRAIN. scripts/fx.gd tells this node (through scripts/net/hook.gd) whenever a
##     piece is built. The *creation call* is sent to everyone (reliable), and each machine
##     builds the piece itself through the same Fx functions, so looks and collision match.
##     Breaking, melting, freezing and damage are sent as events by piece id. The events are
##     idempotent ("piece X is gone"), so two players hitting the same piece cannot disagree.
##   - JOINING LATE. The host sends the newcomer the list of pieces that exist right now.
##   - The time trial is not synchronised: everybody races their own clock.
##
## The node must be called "Net" and sit directly under the main scene on every machine,
## because remote calls are addressed by node path.
##
## Command line (after `--`):  --host  --join=IP[:port]  --name=X  --port=N  --solo  --noupnp

signal changed            # status, player list or addresses changed (the menu redraws)
signal notice(text)       # a short message for the player ("Ana joined")

const Hook = preload("res://scripts/net/hook.gd")
const Fx = preload("res://scripts/fx.gd")
const Puppet = preload("res://scripts/net/puppet.gd")

const PROTOCOL := 1               # bump when the messages change, so mismatched builds say so
const DEFAULT_PORT := 24565       # UDP
const DISCOVERY_PORT := 24566     # UDP broadcast, so games on the same network list themselves
const MAX_PLAYERS := 8
const SEND_EVERY := 2             # physics ticks between state updates (60 / 2 = 30 Hz)
const CONNECT_TIMEOUT := 8.0
const KINDS := ["box", "pillar", "ramp", "path", "wall", "sheet", "puddle", "disc"]

var main                          # scripts/main.gd
var player                        # the local player
var ui                            # scripts/net/net_ui.gd

var online := false               # connected to other players right now (as host or guest)
var hosting := false
var connecting := false
var applying := false             # a change from another machine is being applied locally
var my_name := "Player"
var port := DEFAULT_PORT
var host_address := ""            # what a guest connected to
var use_upnp := true
var lan_addresses: Array = []     # this machine's addresses on the local network
var upnp_state := ""              # "", "working", "ok", "failed"
var external_address := ""
var peers := {}                   # peer id -> {"name": String, "puppet": Node, "body": Node}
var ice_owner := 0                # which remote ice player gets the shared ice effects (see puppet.gd)
var found_games := {}             # "ip:port" -> {"name", "ip", "port", "players", "seen"}

var _structs := {}                # piece id -> node
var _mine := {}                   # ids of pieces built on this machine
var _prefix := 0
var _counter := 0
var _apply_id := 0
var _chains := {}                 # peer id -> ice path chain (visual hand-over, see ice_look.gd)
var _tick := 0
var _connect_t := 0.0
var _upnp_thread: Thread
var _upnp: UPNP
var _beacon: PacketPeerUDP
var _beacon_t := 0.0
var _listener: PacketPeerUDP
var _listen_retry := 0.0


func _ready() -> void:
	Hook.inst = self
	player = main.player
	if not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer):
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()   # left over from before a map change
	_prefix = (randi() & 0x3FFFFFFF) + 1
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)

	var cfg := ConfigFile.new()
	if not main.dev and cfg.load("user://multiplayer.cfg") == OK:
		my_name = String(cfg.get_value("player", "name", my_name))
	var want_host := false
	var want_join := ""
	var solo := false
	for a in OS.get_cmdline_user_args():
		if a == "--host":
			want_host = true
		elif a.begins_with("--join="):
			want_join = a.substr(7)
		elif a.begins_with("--name="):
			my_name = clean_name(a.substr(7))
		elif a.begins_with("--port="):
			port = clampi(int(a.substr(7)), 1024, 65535)
		elif a == "--solo":
			solo = true
		elif a == "--noupnp":
			use_upnp = false

	var ui_script = load("res://scripts/net/net_ui.gd")
	ui = ui_script.new()
	ui.net = self
	add_child(ui)

	if Hook.rejoin != "":
		# We just reloaded into the host's map: go straight back to the game we were joining.
		my_name = Hook.rejoin_name
		var back := Hook.rejoin
		Hook.rejoin = ""
		join(back)
	elif want_host:
		host(port)
	elif want_join != "":
		join(want_join)
	elif not main.dev and not solo and not Hook.menu_seen and DisplayServer.get_name() != "headless":
		ui.open_menu.call_deferred()
	Hook.menu_seen = true


func _exit_tree() -> void:
	if Hook.inst == self:
		Hook.inst = null
	_close_peer()
	_stop_beacon()
	if _upnp_thread != null:
		# Quit while the router was still answering: undo the mapping if it was made.
		var r: Array = _upnp_thread.wait_to_finish()
		_upnp_thread = null
		if r[1]:
			r[0].delete_port_mapping(r[3], "UDP")
	if _upnp != null and upnp_state == "ok":
		_upnp.delete_port_mapping(port, "UDP")


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_close_peer()   # tell the others straight away instead of letting them time out


static func clean_name(n: String) -> String:
	n = n.strip_edges().replace("\n", " ").replace("\t", " ")
	if n.length() > 16:
		n = n.substr(0, 16)
	return n if n != "" else "Player"


func save_name() -> void:
	if main.dev:
		return
	var cfg := ConfigFile.new()
	cfg.set_value("player", "name", my_name)
	cfg.save("user://multiplayer.cfg")


# ---------------------------------------------------------------- hosting / joining

func host(on_port := DEFAULT_PORT) -> bool:
	leave(true)
	port = on_port
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, MAX_PLAYERS - 1)
	if err != OK:
		notice.emit("Could not host on port %d (is another game already using it?)" % port)
		changed.emit()
		return false
	multiplayer.multiplayer_peer = peer
	online = true
	hosting = true
	lan_addresses = _local_addresses()
	_start_beacon()
	if use_upnp:
		if _upnp_thread != null:
			_upnp_finish(_upnp_thread.wait_to_finish())
		upnp_state = "working"
		_upnp_thread = Thread.new()
		_upnp_thread.start(_upnp_work.bind(port))
	print("NET hosting on port ", port)
	notice.emit("Hosting. Friends can join now.")
	changed.emit()
	return true


## `address` is "ip", "ip:port" or a host name.
func join(address: String) -> bool:
	leave(true)
	address = address.strip_edges()
	var ip := address
	var on_port := DEFAULT_PORT
	if address.count(":") == 1:
		ip = address.get_slice(":", 0)
		on_port = clampi(int(address.get_slice(":", 1)), 1, 65535)
	if ip == "":
		notice.emit("Type the host's address first.")
		return false
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(ip, on_port)
	if err != OK:
		notice.emit("That address does not work: %s" % address)
		changed.emit()
		return false
	multiplayer.multiplayer_peer = peer
	connecting = true
	_connect_t = 0.0
	host_address = "%s:%d" % [ip, on_port]
	print("NET joining ", host_address)
	changed.emit()
	return true


## Back to solo play. Built pieces stay where they are.
func leave(quiet := false) -> void:
	var was := online or connecting
	_close_peer()
	_go_offline()
	if was and not quiet:
		notice.emit("You left the game.")
	changed.emit()


func _close_peer() -> void:
	var peer := multiplayer.multiplayer_peer
	if peer is ENetMultiplayerPeer:
		peer.close()


func _go_offline() -> void:
	if not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer):
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	for id in peers.keys():
		_remove_peer(id)
	online = false
	connecting = false
	if hosting:
		hosting = false
		_stop_beacon()
		_close_port()
	upnp_state = ""
	external_address = ""
	_chains.clear()


func _on_connected() -> void:
	connecting = false
	online = true
	# Our own solo builds do not exist for anyone else: drop them, the host's list follows.
	_forget_all_structures()
	print("NET connected to ", host_address)
	notice.emit("Joined the game.")
	changed.emit()


func _on_connection_failed() -> void:
	_close_peer()
	_go_offline()
	print("NET connection failed")
	notice.emit("Could not reach that game. Check the address, and that the host is hosting.")
	changed.emit()


func _on_server_disconnected() -> void:
	_go_offline()
	print("NET host left")
	notice.emit("The host left. You are back in solo play.")
	changed.emit()


func _on_peer_connected(id: int) -> void:
	_peer(id)
	rpc_id(id, "_r_hello", PROTOCOL, my_name, map_name())
	if hosting:
		rpc_id(id, "_r_snapshot", _snapshot())
	changed.emit()


func _on_peer_disconnected(id: int) -> void:
	if peers.has(id):
		var n: String = peers[id]["name"]
		print("NET peer left ", id, " ", n)
		if peers[id]["known"]:
			notice.emit("%s left." % n)
		_remove_peer(id)
	changed.emit()


## The map this machine is playing: an id from scripts/world/maps.gd ("" if that file is gone).
func map_name() -> String:
	if "--greybox" in OS.get_cmdline_user_args():
		return "greybox"
	var maps = _maps()
	return String(maps.current_id()) if maps != null else ""


func _maps():
	var path := "res://scripts/world/maps.gd"
	return load(path) if ResourceLoader.exists(path) else null


## The host's map wins. A guest on another map selects the host's map, reloads the scene
## into it (that is how maps.gd switches maps) and joins again automatically.
func _follow_host_map(host_map: String) -> void:
	if host_map == map_name():
		return
	var maps = _maps()
	if maps == null or map_name() == "greybox" or not maps.select(host_map):
		notice.emit("The host is on a different map. Things will not line up.")
		return
	print("NET switching to the host's map: ", host_map)
	Hook.rejoin = host_address
	Hook.rejoin_name = my_name
	leave(true)
	get_tree().reload_current_scene.call_deferred()


func _peer(id: int) -> Dictionary:
	if peers.has(id):
		return peers[id]
	var body = load("res://scripts/player.gd").new()
	body.name = "Remote%d" % id
	body.remote = true
	body.dev_mode = true
	body.structures_root = player.structures_root
	body.position = player.spawn
	var pup = Puppet.new()
	pup.name = "Puppet"
	body.puppet = pup
	main.add_child(body)
	body.add_child(pup)
	pup.setup(body, self, id, "Player")
	peers[id] = {"name": "Player", "puppet": pup, "body": body, "known": false}
	return peers[id]


func _remove_peer(id: int) -> void:
	if not peers.has(id):
		return
	var body = peers[id]["body"]
	peers.erase(id)
	_chains.erase(id)
	if is_instance_valid(body):
		if body.el != null:
			body.el.exit()   # kits park effects outside the body; let them clean up
		body.queue_free()


func player_names() -> Array:
	var out := [my_name]
	var ids := peers.keys()
	ids.sort()
	for id in ids:
		out.append(peers[id]["name"])
	return out


# ---------------------------------------------------------------- per frame

func _process(delta: float) -> void:
	if connecting:
		_connect_t += delta
		if _connect_t > CONNECT_TIMEOUT:
			_on_connection_failed()
	# Which remote ice player may use the shared ice effect node (never one if we are ice ourselves).
	ice_owner = 0
	if online and player.el_name != "ice":
		for id in peers:
			if peers[id]["body"].el_name == "ice" and (ice_owner == 0 or id < ice_owner):
				ice_owner = id
	_run_beacon(delta)
	_run_listener(delta)


func _physics_process(_delta: float) -> void:
	if not online or peers.is_empty():
		return
	_tick += 1
	if _tick % SEND_EVERY == 0:
		rpc("_r_state", Puppet.pack(player))


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _r_state(a: Array) -> void:
	var id := multiplayer.get_remote_sender_id()
	if not online or id == 0 or not Puppet.valid(a):
		return
	_peer(id)["puppet"].push(a)


@rpc("any_peer", "call_remote", "reliable")
func _r_hello(protocol: int, shown_name: String, their_map: String) -> void:
	var id := multiplayer.get_remote_sender_id()
	if not online or id == 0:
		return
	var e := _peer(id)
	var first: bool = not e["known"]
	e["known"] = true
	e["name"] = clean_name(shown_name)
	e["puppet"].set_player_name(e["name"])
	print("NET peer joined ", id, " ", e["name"])
	if id == 1 and first:
		_follow_host_map(their_map)
	if first:
		if protocol != PROTOCOL:
			notice.emit("%s has a different version of the game. Things may not match." % e["name"])
		else:
			notice.emit("%s joined." % e["name"])
	changed.emit()


@rpc("any_peer", "call_remote", "reliable")
func _r_fx(el_name: String, what: String, args: Array) -> void:
	var id := multiplayer.get_remote_sender_id()
	if online and peers.has(id):
		peers[id]["puppet"].fx(el_name, what, args)


func on_fx(p: Node, what: String, args: Array) -> void:
	if online and p == player and not peers.is_empty():
		rpc("_r_fx", player.el_name, what, args)


# ---------------------------------------------------------------- built pieces: local -> others

func _id_of(s: Node) -> int:
	return int(s.get_meta("net_id", 0)) if is_instance_valid(s) else 0


func piece(id: int) -> Node:
	var s = _structs.get(id)
	if s != null and is_instance_valid(s):
		return s
	return null


func piece_count() -> int:
	var n := 0
	for id in _structs:
		if is_instance_valid(_structs[id]):
			n += 1
	return n


func _shape_of(s: Node) -> int:
	if s is Area3D:
		return 2
	for c in s.get_children():
		if c is CollisionShape3D:
			return 1 if c.shape is CylinderShape3D else 0
	return 0


func on_built(s: Node, xf: Transform3D, extra) -> void:
	var id := _apply_id
	if not applying:
		_counter += 1
		id = (_prefix << 24) | (_counter & 0xFFFFFF)
		_mine[id] = true
	s.set_meta("net_id", id)
	_structs[id] = s
	if online and not applying:
		rpc("_r_build", _describe(s, xf, extra))


func _describe(s: Node, xf: Transform3D, extra) -> Array:
	var shape := _shape_of(s)
	if shape == 2:
		return [_id_of(s), 2, xf, Vector3.ZERO, "air", 0.0, float(s.life), "updraft", null]
	return [_id_of(s), shape, xf, s.size, s.element, float(s.hp), float(s.lifetime), s.kind, extra]


func on_rise(s: Node, to: Vector3, dur: float) -> void:
	s.set_meta("net_rest", to)
	if online and not applying and _id_of(s) != 0:
		rpc("_r_rise", _id_of(s), to, dur)


func on_destroyed(s: Node, melted: bool) -> void:
	var id := _id_of(s)
	if id == 0:
		return
	_structs.erase(id)
	_mine.erase(id)
	# A piece that simply ran out its lifetime does so on every machine by itself: no message.
	var expired: bool = not melted and s.get("lifetime") != null and s.lifetime > 0.0 and s.age >= s.lifetime
	if online and not applying and not expired:
		rpc("_r_destroy", id, melted)


func on_freed(s: Node) -> void:
	on_destroyed(s, false)


func on_froze(s: Node) -> void:
	if online and not applying and _id_of(s) != 0:
		rpc("_r_freeze", _id_of(s))


func on_damaged(s: Node) -> void:
	if online and not applying and _id_of(s) != 0:
		rpc("_r_hp", _id_of(s), float(s.hp))


func keeps(s: Node) -> bool:
	return online and not _mine.has(_id_of(s))


## Remove every built piece without telling anyone (used when joining someone else's world).
func _forget_all_structures() -> void:
	for c in player.structures_root.get_children():
		c.set_meta("net_id", 0)
		c.queue_free()
	_structs.clear()
	_mine.clear()


# ---------------------------------------------------------------- built pieces: others -> local

@rpc("any_peer", "call_remote", "reliable")
func _r_build(d: Array) -> void:
	if online:
		_build(d, multiplayer.get_remote_sender_id())


func _build(d: Array, from: int) -> void:
	if d.size() < 9 or typeof(d[0]) != TYPE_INT or typeof(d[1]) != TYPE_INT \
			or typeof(d[2]) != TYPE_TRANSFORM3D or typeof(d[3]) != TYPE_VECTOR3 \
			or typeof(d[4]) != TYPE_STRING or typeof(d[5]) != TYPE_FLOAT \
			or typeof(d[6]) != TYPE_FLOAT or typeof(d[7]) != TYPE_STRING:
		return
	var id: int = d[0]
	var xf: Transform3D = d[2]
	var size: Vector3 = d[3]
	var element: String = d[4]
	var kind: String = d[7]
	if id == 0 or piece(id) != null or not xf.is_finite():
		return
	var root: Node = player.structures_root
	applying = true
	_apply_id = id
	if d[1] == 2:
		Fx.updraft(root, xf.origin)
		var a := piece(id)
		if a != null:
			a.life = clampf(d[6], 0.1, 8.0)
	elif Fx.COLORS.has(element) and KINDS.has(kind) and size.is_finite() \
			and size.x > 0.01 and size.y > 0.01 and size.z > 0.01 and size.length() < 60.0:
		if d[1] == 1:
			Fx.disc_structure(root, xf.origin, size.x * 0.5, size.y, element, d[6], kind)
		else:
			var chained := _chain_begin(from, kind, xf, d[8])
			Fx.box_structure(root, xf, size, element, d[5], d[6], kind)
			if chained:
				_look("ice").path_done()
	applying = false
	_apply_id = 0


func _look(element: String):
	return Fx.look_for(element)


## Ice path pieces are drawn as one joined ribbon: hand the look the same data the owner's kit did.
func _chain_begin(from: int, kind: String, xf: Transform3D, extra) -> bool:
	if kind != "path" or typeof(extra) != TYPE_ARRAY or extra.size() != 4 \
			or typeof(extra[0]) != TYPE_BOOL or typeof(extra[1]) != TYPE_TRANSFORM3D \
			or typeof(extra[2]) != TYPE_FLOAT or typeof(extra[3]) != TYPE_FLOAT:
		return false
	var look = _look("ice")
	if look == null or not look.has_method("path_next") or not look.has_method("path_done"):
		return false
	var chain = null if extra[0] else _chains.get(from)
	_chains[from] = look.path_next(chain, extra[1], xf, extra[2], extra[3])
	return true


@rpc("any_peer", "call_remote", "reliable")
func _r_rise(id: int, to: Vector3, dur: float) -> void:
	var s := piece(id)
	if not online or s == null or not to.is_finite():
		return
	s.set_meta("net_rest", to)
	s.create_tween().tween_property(s, "global_position", to, clampf(dur, 0.01, 2.0))


@rpc("any_peer", "call_remote", "reliable")
func _r_destroy(id: int, melted: bool) -> void:
	var s := piece(id)
	if not online or s == null:
		return
	applying = true
	if s.has_method("destroy"):
		s.destroy(melted)
	else:
		_structs.erase(id)
		s.set_meta("net_id", 0)
		s.queue_free()
	applying = false


@rpc("any_peer", "call_remote", "reliable")
func _r_freeze(id: int) -> void:
	var s := piece(id)
	if not online or s == null or not s.has_method("freeze") or s.get("element") != "water":
		return
	applying = true
	s.freeze()
	applying = false


@rpc("any_peer", "call_remote", "reliable")
func _r_hp(id: int, hp: float) -> void:
	var s := piece(id)
	if online and s != null and s.get("hp") != null:
		s.hp = minf(s.hp, hp)


## Everything that is built right now, for a player who just joined.
func _snapshot() -> Array:
	var out := []
	for s in player.structures_root.get_children():
		if _id_of(s) == 0 or s.is_queued_for_deletion() or s.get("dying") == true:
			continue
		var xf: Transform3D = s.global_transform
		if s.has_meta("net_rest"):
			xf.origin = s.get_meta("net_rest")
		var d := _describe(s, xf, null)
		if d[1] != 2 and s.lifetime > 0.0:
			d[6] = maxf(0.2, s.lifetime - s.age)   # send the time it has left
		out.append(d)
	return out


@rpc("authority", "call_remote", "reliable")
func _r_snapshot(list: Array) -> void:
	if not online:
		return
	_forget_all_structures()
	for d in list:
		if typeof(d) == TYPE_ARRAY:
			_build(d, 0)
	print("NET snapshot pieces=", list.size())


# ---------------------------------------------------------------- addresses, UPnP, LAN discovery

func _local_addresses() -> Array:
	var out := []
	for a in IP.get_local_addresses():
		if a.count(".") != 3:
			continue
		if a.begins_with("192.168.") or a.begins_with("10."):
			out.append(a)
		elif a.begins_with("172."):
			var second := int(a.get_slice(".", 1))
			if second >= 16 and second <= 31:
				out.append(a)
	return out


## Runs on a thread: asks the router (if it supports UPnP) to send our port to this machine.
func _upnp_work(on_port: int) -> Array:
	var u := UPNP.new()
	var ok := false
	var ext := ""
	if u.discover(2000, 2, "InternetGatewayDevice") == UPNP.UPNP_RESULT_SUCCESS \
			and u.get_gateway() != null and u.get_gateway().is_valid_gateway():
		ok = u.add_port_mapping(on_port, on_port, "Elemental Movement Lab", "UDP", 0) == UPNP.UPNP_RESULT_SUCCESS
		if ok:
			ext = u.query_external_address()
	_upnp_done.call_deferred()
	return [u, ok, ext, on_port]


func _upnp_done() -> void:
	if _upnp_thread != null and not _upnp_thread.is_alive():
		_upnp_finish(_upnp_thread.wait_to_finish())


func _upnp_finish(r: Array) -> void:
	_upnp_thread = null
	var u: UPNP = r[0]
	var ok: bool = r[1]
	var ext: String = r[2]
	var on_port: int = r[3]
	if not hosting or on_port != port or upnp_state != "working":
		if ok:
			u.delete_port_mapping(on_port, "UDP")   # stopped hosting while the router was answering
		return
	_upnp = u
	upnp_state = "ok" if ok else "failed"
	external_address = ext
	print("NET upnp ", upnp_state)
	changed.emit()


func _close_port() -> void:
	if _upnp != null and upnp_state == "ok":
		_upnp.delete_port_mapping(port, "UDP")
	_upnp = null


func _start_beacon() -> void:
	_beacon = PacketPeerUDP.new()
	_beacon.set_broadcast_enabled(true)
	_beacon.set_dest_address("255.255.255.255", DISCOVERY_PORT)
	_beacon_t = 0.0


func _stop_beacon() -> void:
	if _beacon != null:
		_beacon.close()
		_beacon = null


func _run_beacon(delta: float) -> void:
	if _beacon == null:
		return
	_beacon_t -= delta
	if _beacon_t > 0.0:
		return
	_beacon_t = 1.5
	var msg := {"game": "elemental-movement-lab", "v": PROTOCOL, "name": my_name, "port": port,
		"players": peers.size() + 1}
	_beacon.put_packet(JSON.stringify(msg).to_utf8_buffer())


## The menu asks for this while it is open and we are not in a game.
func listen_for_games(on: bool) -> void:
	if on and _listener == null:
		_listener = PacketPeerUDP.new()
		if _listener.bind(DISCOVERY_PORT) != OK:
			_listener = null   # another copy of the game on this machine is already listening
			_listen_retry = 3.0
	elif not on and _listener != null:
		_listener.close()
		_listener = null
		found_games.clear()


func _run_listener(delta: float) -> void:
	if _listener == null:
		return
	var now := Time.get_ticks_msec() / 1000.0
	var dirty := false
	while _listener.get_available_packet_count() > 0:
		var raw := _listener.get_packet()
		var ip := _listener.get_packet_ip()
		var parsed = JSON.parse_string(raw.get_string_from_utf8())
		if typeof(parsed) != TYPE_DICTIONARY or parsed.get("game") != "elemental-movement-lab":
			continue
		var key := "%s:%d" % [ip, int(parsed.get("port", DEFAULT_PORT))]
		dirty = dirty or not found_games.has(key)
		found_games[key] = {"name": clean_name(str(parsed.get("name", "Player"))), "ip": ip,
			"port": int(parsed.get("port", DEFAULT_PORT)), "players": int(parsed.get("players", 1)),
			"seen": now}
	for key in found_games.keys():
		if now - found_games[key]["seen"] > 5.0:
			found_games.erase(key)
			dirty = true
	if dirty:
		changed.emit()
	_listen_retry -= delta

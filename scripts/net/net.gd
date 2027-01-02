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
##   - VERSIONS. Both sides say which PROTOCOL they speak when they meet. A guest whose
##     protocol differs from the host's is told so in plain words and is not let in.
##
## Command line (after `--`):  --host  --join=IP[:port]  --name=X  --port=N  --solo  --noupnp
## Testing a bad connection (each copy delays / drops what IT sends):
##   --netlag=MS  --netjitter=MS  --netloss=PERCENT

signal changed            # status, player list or addresses changed (the menu redraws)
signal notice(text)       # a short message for the player ("Ana joined")
signal wrong_version(update_helps)      # could not join: false = the host has the older game, so an update does not help

const Hook = preload("res://scripts/net/hook.gd")
const Fx = preload("res://scripts/fx.gd")
const Maps = preload("res://scripts/world/maps.gd")
const Puppet = preload("res://scripts/net/puppet.gd")
const Worn = preload("res://scripts/skins/worn.gd")
const Invites = preload("res://scripts/invite/invites.gd")
const Code = preload("res://scripts/invite/code.gd")

const PROTOCOL := 10              # bump when the messages change, so mismatched builds say so
const DEFAULT_PORT := 24565       # UDP
const DISCOVERY_PORT := 24566     # UDP broadcast, so games on the same network list themselves
const MAX_PLAYERS := 8
const SEND_EVERY := 2             # physics ticks between state updates (60 / 2 = 30 Hz)
const CONNECT_TIMEOUT := 8.0
const LAN_TIMEOUT := 2.5          # an invite tries the host's own network first, when it could be the same one
const HELLO_TIMEOUT := 5.0        # a peer that has not introduced itself by then speaks another protocol
const PEER_TIMEOUT_MIN := 4000    # ms without an answer before a vanished peer is dropped (ENet default 5000)
const PEER_TIMEOUT_MAX := 10000   # ms: dropped by then whatever happens (ENet default 30000)
const KINDS := ["box", "pillar", "ramp", "path", "wall", "sheet", "puddle", "disc", "mud"]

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
var found_games := {}             # "ip:port" -> {"name", "ip", "port", "players", "seen"}
var shown_me := ""                # what the host calls me ("Sam (2)"); "" = my own name
var _names := {}                  # guests: peer id -> the name the host gave that player

var _structs := {}                # piece id -> node
var _mine := {}                   # ids of pieces built on this machine
var _gone := {}                   # piece id -> when (ms) it was broken, melted or cleared (not: ran out its time)
var _prefix := 0
var _counter := 0
var _apply_id := 0
var _chains := {}                 # peer id -> ice path chain (visual hand-over, see ice_look.gd)
var _tick := 0
var _connect_t := 0.0
var _tries: Array = []            # an invite's other addresses, when the first does not answer
var _pairs := {}                  # host: peer id -> what it was given to become a friend (scripts/invite/invites.gd)
var _upnp_thread: Thread
var _upnp: UPNP
var _beacon: PacketPeerUDP
var _beacon_t := 0.0
var _listener: PacketPeerUDP
var protocol := PROTOCOL          # what this copy says it speaks (tests override it: --fakeproto=N)

# Simulated bad connection, for testing (see _send). All zero = off, messages go out directly.
var sim_lag := 0.0                # seconds added to everything this machine sends
var sim_jitter := 0.0             # plus a random 0..this many seconds per message
var sim_loss := 0.0               # share (0..1) of messages lost: unreliable ones vanish, reliable ones arrive late
var sim_dropped := 0
var sim_sent := 0
var _outbox: Array = []           # [due time, target peer (0 = everyone), method, arguments]
var _sim_rel_t := 0.0
var _cap_t := 0.0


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
		elif a.begins_with("--netlag="):
			sim_lag = clampf(float(a.substr(9)) / 1000.0, 0.0, 2.0)
		elif a.begins_with("--netjitter="):
			sim_jitter = clampf(float(a.substr(12)) / 1000.0, 0.0, 2.0)
		elif a.begins_with("--netloss="):
			sim_loss = clampf(float(a.substr(10)) / 100.0, 0.0, 0.9)
		elif a.begins_with("--fakeproto="):
			protocol = int(a.substr(12))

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
		# --port applies to joining too, unless the address names a port itself.
		if want_join.count(":") != 1 and port != DEFAULT_PORT:
			want_join = "%s:%d" % [want_join, port]
		join(want_join)
	elif not main.dev and not solo and not Hook.menu_seen and DisplayServer.get_name() != "headless" and not in_tutorial():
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
			_unmap(r[0], r[3])
	if _upnp != null and upnp_state == "ok":
		_unmap(_upnp, port)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_close_peer()   # tell the others straight away instead of letting them time out


## Names come from other machines: keep them short, on one line and free of invisible or
## direction-changing characters (they would garble the player list).
static func clean_name(n: String, longest := 16) -> String:
	var out := ""
	for i in n.length():
		var c := n.unicode_at(i)
		if c < 32 or c == 127:
			c = 32
		if (c >= 0x80 and c <= 0x9F) or (c >= 0x200B and c <= 0x200F) or (c >= 0x202A and c <= 0x202E) \
				or (c >= 0x2060 and c <= 0x206F) or c == 0xFEFF or c == 0xFFFC or c == 0xFFFD \
				or (c >= 0xD800 and c <= 0xDFFF) or (c >= 0xE000 and c <= 0xF8FF):
			continue
		out += String.chr(c)
	n = out.strip_edges()
	while n.contains("  "):
		n = n.replace("  ", " ")
	if n.length() > longest:
		n = n.substr(0, longest).strip_edges()
	return n if n != "" else "Player"


## Two players with the same name are told apart everywhere: "Sam", "Sam (2)". Only the host
## decides (and tells everyone, _r_names), so every screen shows the same names.
func _shown_name(wanted: String, for_id: int) -> String:
	var taken := [my_name]
	for id in peers:
		if id != for_id and peers[id]["known"] and not peers[id]["bad"]:
			taken.append(peers[id]["name"])
	if not taken.has(wanted):
		return wanted
	for k in range(2, MAX_PLAYERS + 2):
		var alt := "%s (%d)" % [wanted, k]
		if not taken.has(alt):
			return alt
	return wanted


func save_name() -> void:
	if main.dev:
		return
	var cfg := ConfigFile.new()
	cfg.set_value("player", "name", my_name)
	cfg.save("user://multiplayer.cfg")


# ---------------------------------------------------------------- hosting / joining

## Play Together is closed while the tutorial runs (scripts/tutorial/): its steps, props and
## resets are for one player, and a guest would be pulled out of it by the host's map. The
## tutorial goes on untouched; the player is told why nothing happened.
func in_tutorial() -> bool:
	if main == null:
		return false
	if main.get_node_or_null("Tutorial") != null:
		return true
	# (this node is made before the Tutorial node: a tutorial asked for on the command line)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--tutorial") and not main.is_node_ready():
			return true
	return false


func _tutorial_says_no() -> bool:
	if not in_tutorial():
		return false
	notice.emit("Finish or leave the tutorial to play together.")
	changed.emit()
	return true


func host(on_port := DEFAULT_PORT) -> bool:
	if _tutorial_says_no():
		return false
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
	Invites.of(get_tree()).listen(ear_port())
	if use_upnp:
		if _upnp_thread != null:
			_upnp_finish(_upnp_thread.wait_to_finish())
		upnp_state = "working"
		_upnp_thread = Thread.new()
		_upnp_thread.start(_upnp_work.bind(port, ear_port()))
	print("NET hosting on port ", port)
	notice.emit("Hosting. Friends can join now.")
	changed.emit()
	return true


## The port beside the game's, where friends ask whether this player is hosting (scripts/invite/invites.gd).
func ear_port() -> int:
	return port + 2 if port < 65534 else port - 2


## What a friend needs to join this game; "" when not hosting. The link is Code.link() of it.
func invite_code() -> String:
	return Code.make(protocol, port, external_address, lan_addresses) if hosting else ""


## `address` is an invite (link or code), "ip", "ip:port" or a host name.
func join(address: String) -> bool:
	if _tutorial_says_no():
		return false
	leave(true)
	var invite := Code.read(address)
	if invite.is_empty():
		return _dial(address.strip_edges())
	if invite["protocol"] != protocol & 255:
		_wrong_version(int(invite["protocol"]))
		return false
	_tries = Code.route(invite, _local_addresses())
	if _tries.is_empty():
		notice.emit("That invite only works on the host's own network: their router did not open the port.")
		changed.emit()
		return false
	return _dial(_tries.pop_front())


func _dial(address: String) -> bool:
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
	_tries.clear()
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
	_names.clear()
	_pairs.clear()
	shown_me = ""
	if not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer):
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	for id in peers.keys():
		_remove_peer(id)
	_outbox.clear()
	_sim_rel_t = 0.0
	online = false
	connecting = false
	if hosting:
		hosting = false
		_stop_beacon()
		_close_port()
		Invites.of(get_tree()).stop_listening()
	upnp_state = ""
	external_address = ""
	_chains.clear()


func _on_connected() -> void:
	connecting = false
	online = true
	_tries.clear()
	_tune_peer(1)
	# Our own solo builds do not exist for anyone else: drop them, the host's list follows.
	_forget_all_structures()
	print("NET connected to ", host_address)
	notice.emit("Joined the game.")
	changed.emit()


func _on_connection_failed() -> void:
	_close_peer()
	_go_offline()
	if not _tries.is_empty():
		_dial(_tries.pop_front())
		return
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
	if hosting:
		_tune_peer(id)
	_send(id, "_r_hello", [protocol, my_name, map_name()])
	if hosting:
		_send(id, "_r_snapshot", [_snapshot()])
	changed.emit()


## A player whose game was killed or whose connection died is noticed after 4 to 10 seconds
## instead of ENet's default 5 to 30 (their copy would stand frozen in the world all that time).
func _tune_peer(id: int) -> void:
	var mp := multiplayer.multiplayer_peer
	if mp is ENetMultiplayerPeer:
		var pp: ENetPacketPeer = mp.get_peer(id)
		if pp != null:
			pp.set_timeout(32, PEER_TIMEOUT_MIN, PEER_TIMEOUT_MAX)


## Every message to other machines goes through here. Normally it is sent at once. With a
## simulated bad connection (--netlag / --netjitter / --netloss) it waits in a queue first:
## unreliable messages (player movement) are delayed, reordered and dropped like real UDP;
## reliable ones (builds, breaks) keep their order and a "lost" one holds up those behind it
## for a resend time, like real reliable delivery.
func _send(to: int, method: String, args: Array, reliable := true) -> void:
	sim_sent += 1
	if sim_lag <= 0.0 and sim_jitter <= 0.0 and sim_loss <= 0.0:
		_emit(to, method, args)
		return
	var at := Time.get_ticks_msec() / 1000.0 + sim_lag + randf() * sim_jitter
	if reliable:
		if randf() < sim_loss:
			at += 0.2 + sim_lag * 2.0
		at = maxf(at, _sim_rel_t)
		_sim_rel_t = at
	elif randf() < sim_loss:
		sim_dropped += 1
		return
	_outbox.append([at, to, method, args, reliable])


func _emit(to: int, method: String, args: Array) -> void:
	if not online:
		return
	if to != 0 and not multiplayer.get_peers().has(to):
		return
	var mp := multiplayer.multiplayer_peer
	if mp == null or mp.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return
	var call := [to, method]
	call.append_array(args)
	callv("rpc_id", call)


func _flush_outbox() -> void:
	if _outbox.is_empty():
		return
	var now := Time.get_ticks_msec() / 1000.0
	var keep: Array = []
	var held := false          # a reliable message still waiting holds back the ones behind it
	for m in _outbox:
		if m[0] <= now and not (m[4] and held):
			_emit(m[1], m[2], m[3])
		else:
			keep.append(m)
			held = held or m[4]
	_outbox = keep


func _on_peer_disconnected(id: int) -> void:
	if peers.has(id):
		var n: String = peers[id]["name"]
		print("NET peer left ", id, " ", n)
		if peers[id]["known"] and not peers[id]["bad"]:
			notice.emit("%s left." % n)
		_remove_peer(id)
	changed.emit()


## The map this machine is playing: an id from scripts/world/maps.gd.
func map_name() -> String:
	if "--greybox" in OS.get_cmdline_user_args():
		return "greybox"
	return Maps.current_id()


## The host's map wins. A guest on another map selects the host's map, reloads the scene
## into it (that is how maps.gd switches maps) and joins again automatically.
func _follow_host_map(host_map: String) -> void:
	if host_map == map_name():
		return
	if map_name() == "greybox" or not Maps.select(host_map):
		notice.emit("The host is on a different map. Things will not line up.")
		return
	print("NET switching to the host's map: ", host_map)
	_change_map.call_deferred(host_address)


## Not from inside a message: closing the connection while it is being read crashes the released game.
func _change_map(address: String) -> void:
	if not online or hosting or host_address != address:
		return
	Hook.rejoin = address
	Hook.rejoin_name = my_name
	leave(true)
	get_tree().reload_current_scene()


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
	peers[id] = {"name": "Player", "puppet": pup, "body": body, "known": false, "bad": false,
		"since": Time.get_ticks_msec() / 1000.0, "kick_at": 0.0, "announced": false}
	return peers[id]


func _remove_peer(id: int) -> void:
	if not peers.has(id):
		return
	var body = peers[id]["body"]
	peers.erase(id)
	_names.erase(id)
	_chains.erase(id)
	if is_instance_valid(body):
		if body.el != null:
			body.el.exit()   # kits park effects outside the body; let them clean up
		body.queue_free()


func player_names() -> Array:
	var out := [shown_me if online and shown_me != "" else my_name]
	var ids := peers.keys()
	ids.sort()
	for id in ids:
		if not peers[id]["bad"]:
			out.append(peers[id]["name"])
	return out


# ---------------------------------------------------------------- per frame

func _process(delta: float) -> void:
	if connecting:
		_connect_t += delta
		if _connect_t > (CONNECT_TIMEOUT if _tries.is_empty() else LAN_TIMEOUT):
			_on_connection_failed()
	_flush_outbox()
	if online:
		_check_peers()
		if hosting:
			_cap_t -= delta
			if _cap_t <= 0.0:
				_cap_t = 0.5
				_keep_cap()
	_run_beacon(delta)
	_run_listener(delta)


func _physics_process(_delta: float) -> void:
	if not online or peers.is_empty():
		return
	_tick += 1
	if _tick % SEND_EVERY == 0:
		_send(0, "_r_state", [Puppet.pack(player)], false)


## True for a message from a player who is in the game right now and has introduced itself.
## (An update can still arrive just after its sender left: it must not bring the copy back.)
func _from_player(id: int) -> bool:
	return online and peers.has(id) and peers[id]["known"] and not peers[id]["bad"]


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _r_state(a: Array) -> void:
	var id := multiplayer.get_remote_sender_id()
	if not _from_player(id) or not Puppet.valid(a):
		return
	peers[id]["puppet"].push(a)


@rpc("any_peer", "call_remote", "reliable")
func _r_hello(their_protocol: int, shown_name: String, their_map: String) -> void:
	var id := multiplayer.get_remote_sender_id()
	if not online or id == 0 or not multiplayer.get_peers().has(id):
		return
	var e := _peer(id)
	var first: bool = not e["known"]
	e["known"] = true
	e["name"] = _shown_name(clean_name(shown_name), id) if hosting else _names.get(id, clean_name(shown_name))
	e["puppet"].set_player_name(e["name"])
	if their_protocol != protocol:
		# Different builds do not speak the same messages: never mix them in one world.
		e["bad"] = true
		print("NET version mismatch with ", id, " ", e["name"], ": theirs ", their_protocol, ", ours ", protocol)
		if id == 1:
			_version_leave.call_deferred(their_protocol)
		elif hosting and first:
			e["kick_at"] = Time.get_ticks_msec() / 1000.0 + 1.5   # give their game time to say why
			notice.emit("%s could not join: they have a different version of the game." % e["name"] if their_protocol < protocol else
				"%s could not join: they have a newer version. Update yours on the home screen." % e["name"])
		changed.emit()
		return
	print("NET peer joined ", id, " ", e["name"])
	if id == 1 and first:
		_follow_host_map(their_map)
	if hosting:
		_send_names()
		if first:
			_pairs[id] = Invites.of(get_tree()).meet(ear_port())
			_send(id, "_r_meet", _pairs[id])
	_announce(id)
	changed.emit()


## The host gives every guest a secret for the two of them; with it they can invite each other later.
@rpc("authority", "call_remote", "reliable")
func _r_meet(uid: String, pair: String, key: String, ear: int) -> void:
	if not online or hosting or multiplayer.get_remote_sender_id() != 1:
		return
	var inv = Invites.of(get_tree())
	inv.met(uid, _names.get(1, peers[1]["name"] if peers.has(1) else "Player"), pair, key, host_address.get_slice(":", 0), ear)
	_send(1, "_r_met", [inv.my_uid])


@rpc("any_peer", "call_remote", "reliable")
func _r_met(uid: String) -> void:
	var id := multiplayer.get_remote_sender_id()
	if not hosting or not _from_player(id) or not _pairs.has(id):
		return
	var p: Array = _pairs[id]
	_pairs.erase(id)
	var enet: ENetPacketPeer = multiplayer.multiplayer_peer.get_peer(id)
	if enet != null:
		Invites.of(get_tree()).met(uid, peers[id]["name"], p[1], p[2], enet.get_remote_address(), DEFAULT_PORT + 2)


## "Ana joined", once, and on a guest only when the host has said what Ana is called.
func _announce(id: int) -> void:
	var e: Dictionary = peers[id]
	if e["known"] and not e["bad"] and not e["announced"] and (hosting or _names.has(id)):
		e["announced"] = true
		notice.emit("%s joined." % e["name"])


func _send_names() -> void:
	var table := {1: my_name}
	for id in peers:
		if peers[id]["known"] and not peers[id]["bad"]:
			table[id] = peers[id]["name"]
	_send(0, "_r_names", [table])


@rpc("authority", "call_remote", "reliable")
func _r_names(table: Dictionary) -> void:
	if not online or hosting or table.size() > MAX_PLAYERS:
		return
	for id in table:
		if typeof(id) != TYPE_INT or typeof(table[id]) != TYPE_STRING:
			continue
		var n := clean_name(table[id], 24)       # room for the " (2)" after a long name
		if id == multiplayer.get_unique_id():
			shown_me = n
			continue
		_names[id] = n
		if peers.has(id):
			peers[id]["name"] = n
			peers[id]["puppet"].set_player_name(n)
			_announce(id)
	changed.emit()


func _version_leave(theirs: int) -> void:
	if not online or hosting:
		return
	_close_peer()
	_go_offline()
	_wrong_version(theirs)


func _wrong_version(theirs: int) -> void:
	var which := "a newer" if theirs > protocol else "an older"
	notice.emit("Could not join: the host has %s version of the game. Everyone needs the same version." % which)
	wrong_version.emit(theirs > protocol)
	changed.emit()


## Peers that never introduced themselves (another build's messages do not even parse here),
## and guests that were told they cannot stay.
func _check_peers() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	for id in peers.keys():
		var e: Dictionary = peers[id]
		if not e["known"] and now - e["since"] > HELLO_TIMEOUT:
			if id == 1:
				print("NET no hello from the host: version mismatch")
				_close_peer()
				_go_offline()
				notice.emit("Could not join: that game is a different version. Everyone needs the same version.")
				wrong_version.emit(true)
				changed.emit()
				return
			elif hosting:
				e["known"] = true
				e["bad"] = true
				e["kick_at"] = now
				notice.emit("Someone could not join: they have a different version of the game.")
		if hosting and e["bad"] and e["kick_at"] > 0.0 and now >= e["kick_at"]:
			e["kick_at"] = 0.0
			var mp := multiplayer.multiplayer_peer
			if mp is ENetMultiplayerPeer and multiplayer.get_peers().has(id):
				print("NET kicking ", id, " (version)")
				mp.disconnect_peer(id)


@rpc("any_peer", "call_remote", "reliable")
func _r_fx(el_name: String, what: String, args: Array) -> void:
	var id := multiplayer.get_remote_sender_id()
	if _from_player(id):
		peers[id]["puppet"].fx(el_name, what, args)


func on_fx(p: Node, what: String, args: Array) -> void:
	if online and p == player and not peers.is_empty():
		_send(0, "_r_fx", [player.el_name, what, args])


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
	if s.kind in ["sheet", "puddle", "mud", "disc"]:
		return 1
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
	if extra != null:
		s.set_meta("net_extra", extra)   # kept so a late joiner can be sent the same visual data
	_structs[id] = s
	if online and not applying:
		_send(0, "_r_build", [_describe(s, xf, extra)])
		_trim_extra(s.get_parent())


## The piece cap (Fx.MAX_STRUCTURES) is kept by whoever builds: they break the oldest piece.
## Two players building in the same moment can both pick the SAME oldest piece, and then the
## world is one over the cap for good; over a long session that adds up. So a builder who
## finds the world more than one over breaks the extra ones too (at most a few per build).
func _trim_extra(root: Node) -> void:
	if root == null or root.get_child_count() <= Fx.MAX_STRUCTURES + 1:
		return
	var live: Array = []
	for c in root.get_children():
		if c.has_method("destroy") and not c.dying:
			live.append(c)
	var extra := mini(live.size() - (Fx.MAX_STRUCTURES + 1), 4)
	for i in extra:
		live[i].destroy(false)


## Builders keep the cap themselves (above), but with several people building in the same
## moment each of them trims against a world that is a few messages old, and when they all stop
## the world stays some pieces over (eight players: 227 for a cap of 220). The host has the last
## word: twice a second it breaks the oldest pieces over the cap, and everyone is told.
func _keep_cap() -> void:
	var root: Node = player.structures_root
	if root == null or root.get_child_count() <= Fx.MAX_STRUCTURES:
		return
	var live: Array = []
	for c in root.get_children():
		if c.has_method("destroy") and not c.dying:
			live.append(c)
	for i in mini(live.size() - Fx.MAX_STRUCTURES, 16):
		live[i].destroy(false)


func _describe(s: Node, xf: Transform3D, extra) -> Array:
	var shape := _shape_of(s)
	var skin := int(s.get_meta("skin_code", 0))      # its builder's skin (scripts/skins/worn.gd)
	if shape == 2:
		return [_id_of(s), 2, xf, Vector3.ZERO, "air", 0.0, float(s.life), "updraft", null, skin]
	return [_id_of(s), shape, xf, s.size, s.element, float(s.hp), float(s.lifetime), s.kind, extra, skin]


func on_rise(s: Node, to: Vector3, dur: float) -> void:
	s.set_meta("net_rest", to)
	if online and not applying and _id_of(s) != 0:
		_send(0, "_r_rise", [_id_of(s), to, dur])


func on_destroyed(s: Node, melted: bool) -> void:
	var id := _id_of(s)
	if id == 0:
		return
	_structs.erase(id)
	_mine.erase(id)
	# A piece that simply ran out its lifetime does so on every machine by itself: no message.
	var expired: bool = not melted and s.get("lifetime") != null and s.lifetime > 0.0 and s.age >= s.lifetime
	if not expired:
		_remember_gone(id)
	if online and not applying and not expired:
		_send(0, "_r_destroy", [id, melted])


func on_freed(s: Node) -> void:
	on_destroyed(s, false)


## Pieces that were taken away on purpose are remembered for a minute, so a "freeze" that was
## already on its way from another machine cannot bring one of them back (see _r_freeze).
func _remember_gone(id: int) -> void:
	var now := Time.get_ticks_msec()
	_gone[id] = now
	if _gone.size() > 600:
		for k in _gone.keys():
			if now - _gone[k] > 60000:
				_gone.erase(k)


func on_froze(s: Node) -> void:
	if online and not applying and _id_of(s) != 0:
		_send(0, "_r_freeze", [_id_of(s), s.global_position, s.size])


## Melting, drying and wetness: the piece itself knows what the message means.
func on_changed(s: Node, what: String, args: Array) -> void:
	if online and not applying and _id_of(s) != 0:
		_send(0, "_r_change", [_id_of(s), what, args])


func on_damaged(s: Node) -> void:
	if online and not applying and _id_of(s) != 0:
		_send(0, "_r_hp", [_id_of(s), float(s.hp)])


func keeps(s: Node) -> bool:
	return online and not _mine.has(_id_of(s))


## Remove every built piece without telling anyone (used when joining someone else's world).
func _forget_all_structures() -> void:
	for c in player.structures_root.get_children():
		c.set_meta("net_id", 0)
		c.queue_free()
	_structs.clear()
	_mine.clear()
	_gone.clear()


# ---------------------------------------------------------------- built pieces: others -> local

@rpc("any_peer", "call_remote", "reliable")
func _r_build(d: Array) -> void:
	var id := multiplayer.get_remote_sender_id()
	if online and not (peers.has(id) and peers[id]["bad"]):
		_build(d)


func _build(d: Array) -> void:
	if d.size() < 10 or typeof(d[9]) != TYPE_INT or typeof(d[0]) != TYPE_INT or typeof(d[1]) != TYPE_INT \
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
	var acting = Worn.cur
	Worn.begin_far(d[9])
	if d[1] == 2:
		Fx.updraft(root, xf.origin)
		var a := piece(id)
		if a != null:
			a.life = clampf(d[6], 0.1, 8.0)
	elif Fx.COLORS.has(element) and KINDS.has(kind) and size.is_finite() \
			and size.x > 0.01 and size.y > 0.01 and size.z > 0.01 and size.length() < 60.0:
		if d[1] == 1:
			Fx.disc_structure(root, xf.origin, size.x * 0.5, size.y, element, d[6], kind, [xf, d[8]])
		else:
			var chained := _chain_begin(id, kind, xf, d[8])
			if chained:
				Fx.build_extra = d[8]   # stays with the piece (see on_built)
			Fx.box_structure(root, xf, size, element, d[5], d[6], kind)
			Fx.build_extra = null
			if chained:
				Fx.look_for("ice").path_done()
		if d.size() > 10 and piece(id) != null:
			piece(id).set_net_state(d[10])
			piece(id).set_meta("joined", true)     # (what had to give way to it did so long ago)
	Worn.end_far(acting)
	applying = false
	_apply_id = 0


## Ice path pieces are drawn as one joined ribbon: hand the look the same data the owner's kit did.
## Chains are kept per builder: the top bits of a piece id say who built it.
func _chain_begin(id: int, kind: String, xf: Transform3D, extra) -> bool:
	if kind != "path" or typeof(extra) != TYPE_ARRAY or extra.size() != 4 \
			or typeof(extra[0]) != TYPE_BOOL or typeof(extra[1]) != TYPE_TRANSFORM3D \
			or typeof(extra[2]) != TYPE_FLOAT or typeof(extra[3]) != TYPE_FLOAT:
		return false
	if not extra[1].is_finite() or not is_finite(extra[2]) or not is_finite(extra[3]):
		return false
	var from := id >> 24
	var chain = null if extra[0] else _chains.get(from)
	_chains[from] = Fx.look_for("ice").path_next(chain, extra[1], xf, extra[2], extra[3])
	return true


@rpc("any_peer", "call_remote", "reliable")
func _r_rise(id: int, to: Vector3, dur: float) -> void:
	var s := piece(id)
	if not online or s == null or not to.is_finite():
		return
	# Through the same helper the builder used: it moves the piece on physics ticks, in step
	# with the bodies standing on it (a frame-time tween can jump it through a player).
	applying = true
	Fx.rise(s, to, clampf(dur, 0.01, 2.0))
	applying = false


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


## A puddle froze on another machine. Puddles dry up by themselves on every machine (no message),
## and a message takes time: the puddle can already have dried up here when "it froze" arrives.
## The message therefore says where and how big it was, and the ice is made from that, so every
## machine ends up with the same 20 second ice sheet. (A puddle that was boiled or cleared away
## here stays gone: the other machine gets that "gone" message and removes its ice too.)
@rpc("any_peer", "call_remote", "reliable")
func _r_freeze(id: int, pos: Vector3, size: Vector3) -> void:
	var from := multiplayer.get_remote_sender_id()
	if not online or id == 0 or (peers.has(from) and peers[from]["bad"]):
		return
	var s := piece(id)
	if s != null:
		if s.has_method("freeze") and s.get("element") == "water":
			applying = true
			s.freeze()
			applying = false
		return
	if _gone.has(id) or not pos.is_finite() or not size.is_finite() \
			or size.x < 0.1 or size.x > 40.0 or size.y < 0.01 or size.y > 2.0:
		return
	applying = true
	_apply_id = id
	Fx.disc_structure(player.structures_root, pos, size.x * 0.5, size.y, "ice", 20.0, "sheet")
	applying = false
	_apply_id = 0


@rpc("any_peer", "call_remote", "reliable")
func _r_change(id: int, what: String, args: Array) -> void:
	var s := piece(id)
	if not online or s == null or not s.has_method("apply_change"):
		return
	applying = true
	s.apply_change(what, args)
	applying = false


@rpc("any_peer", "call_remote", "reliable")
func _r_hp(id: int, hp: float) -> void:
	var s := piece(id)
	if online and s != null and s.get("hp") != null:
		s.hp = minf(s.hp, hp)


## Everything that is built right now, for a player who just joined.
func _snapshot() -> Array:
	var out := []
	var last_path := {}   # builder -> number of the last path piece sent (to spot gaps in an ice path)
	for s in player.structures_root.get_children():
		var id := _id_of(s)
		if id == 0 or s.is_queued_for_deletion() or s.get("dying") == true:
			continue
		var xf: Transform3D = s.global_transform
		if s.has_meta("net_rest"):
			xf.origin = s.get_meta("net_rest")
		var extra = s.get_meta("net_extra") if s.has_meta("net_extra") else null
		if s.get("ground") != null and not s.ground.is_empty():
			extra = s.ground          # rinks and puddles: how they lie on the ground
		elif s.get("kind") != "path" or typeof(extra) != TYPE_ARRAY or extra.size() != 4:
			extra = null
		else:
			# Ice paths are drawn joined to the piece before. If that piece is gone already
			# (melted, expired), this one starts a new run.
			var from := id >> 24
			var n := id & 0xFFFFFF
			if last_path.get(from, -2) != n - 1 and extra[0] == false:
				extra = [true, extra[1], extra[2], extra[3]]
			last_path[from] = n
		var d := _describe(s, xf, extra)
		if d[1] != 2 and s.lifetime > 0.0:
			d[6] = maxf(0.2, s.lifetime - s.age)   # send the time it has left
		elif d[1] == 2:
			d[6] = maxf(0.1, float(s.life))
		if s.has_method("net_state"):
			d.append(s.net_state())
		out.append(d)
	return out


@rpc("authority", "call_remote", "reliable")
func _r_snapshot(list: Array) -> void:
	if not online:
		return
	_forget_all_structures()
	_chains.clear()
	for d in list:
		if typeof(d) == TYPE_ARRAY:
			_build(d)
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
func _upnp_work(on_port: int, ear: int) -> Array:
	var u := UPNP.new()
	var ok := false
	var ext := ""
	if u.discover(2000, 2, "InternetGatewayDevice") == UPNP.UPNP_RESULT_SUCCESS \
			and u.get_gateway() != null and u.get_gateway().is_valid_gateway():
		ok = u.add_port_mapping(on_port, on_port, "Elemental Movement Lab", "UDP", 0) == UPNP.UPNP_RESULT_SUCCESS
		if ok:
			ext = u.query_external_address()
			u.add_port_mapping(ear, ear, "Elemental Movement Lab invites", "UDP", 0)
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
			_unmap(u, on_port)   # stopped hosting while the router was answering
		return
	_upnp = u
	upnp_state = "ok" if ok else "failed"
	external_address = ext
	print("NET upnp ", upnp_state)
	changed.emit()


static func _unmap(u: UPNP, game_port: int) -> void:
	u.delete_port_mapping(game_port, "UDP")
	u.delete_port_mapping(game_port + 2 if game_port < 65534 else game_port - 2, "UDP")


func _close_port() -> void:
	if _upnp != null and upnp_state == "ok":
		_unmap(_upnp, port)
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
			"v": int(parsed.get("v", 0)), "seen": now}
	for key in found_games.keys():
		if now - found_games[key]["seen"] > 5.0:
			found_games.erase(key)
			dirty = true
	if dirty:
		changed.emit()

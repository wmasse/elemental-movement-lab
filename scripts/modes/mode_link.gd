extends Node
## The modes' line to the other players. A child of every mode node (see modes.gd).
##
## Nothing new was added to scripts/net/net.gd for the modes: messages ride the existing one-shot
## effect channel (player.fx_event -> net.gd _r_fx -> puppet.gd fx(), the way the ultimates'
## "ult_..." events do), with names that start with "gm_". puppet.gd re-emits every effect on the
## sender's remote body (fx_fired), which is where this node listens, so it also knows who sent it.
##
##   send(what, args)               to everyone else (reliable, in order)
##   signal msg(from, what, args)   a mode message from the player with that peer id
##
## It also keeps everyone in the host's mode: the host says "gm_mode" once a second; a guest in
## another mode selects it, reloads the scene and joins again (exactly how net.gd follows the
## host's map).

signal msg(from: int, what: String, args: Array)

const Hook = preload("res://scripts/net/hook.gd")
const Modes = preload("res://scripts/modes/modes.gd")

var main
var net
var _wired := {}
var _wire_t := 0.0
var _say_t := 0.0
var _following := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	main = get_tree().current_scene


func online() -> bool:
	return net != null and is_instance_valid(net) and net.online


func is_host() -> bool:
	return not online() or net.hosting


func my_id() -> int:
	return net.multiplayer.get_unique_id() if online() else 1


func send(what: String, args: Array) -> void:
	if online() and not net.peers.is_empty() and main.player != null:
		Hook.fx(main.player, "gm_" + what, args)


func _process(delta: float) -> void:
	if net == null:
		net = main.get("net") if main != null else null
		return
	_wire_t -= delta
	if _wire_t <= 0.0:
		_wire_t = 0.3
		for id in net.peers:
			var body = net.peers[id]["body"]
			if is_instance_valid(body) and not _wired.has(body.get_instance_id()):
				_wired[body.get_instance_id()] = true
				body.fx_fired.connect(_on_fx.bind(id))
	_say_t -= delta
	if _say_t <= 0.0 and online() and net.hosting:
		_say_t = 1.0
		send("mode", [Modes.current_id()])


func _on_fx(what: String, args: Array, from: int) -> void:
	if not what.begins_with("gm_") or not online():
		return
	if what == "gm_mode":
		if from == 1 and not net.hosting and args.size() == 1 and args[0] is String:
			_follow(args[0])
		return
	msg.emit(from, what.substr(3), args)


func _follow(id: String) -> void:
	if _following or id == Modes.current_id() or not Modes.select(id):
		return
	_following = true
	print("MODE switching to the host's mode: ", id)
	_change_mode.call_deferred(net.host_address)


## Not from inside a message (see _change_map in scripts/net/net.gd).
func _change_mode(address: String) -> void:
	if not online() or net.hosting or net.host_address != address:
		return
	Hook.rejoin = address
	Hook.rejoin_name = net.my_name
	net.leave(true)
	get_tree().reload_current_scene()

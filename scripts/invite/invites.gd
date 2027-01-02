extends CanvasLayer
## Invites between friends, without any server.
##   - FRIENDS are the people you have played with. When two copies meet in a game the host gives the guest a
##     secret made for just the two of them (net.gd, _r_meet); both keep it in user://friends.cfg.
##   - While the game is open and you are not in a game, it asks each friend's last address now and then "are you
##     hosting?" (one small packet). Only a host listens, on a port opened next to the game's own, so a player who
##     is not hosting has nothing open to the internet. The host sees who asked: those friends are in the game now,
##     and INVITE puts the invite into the next answer.
##   - Every packet is signed with the pair's secret. Anything else is dropped without an answer.
##   - LINKS: the game started by an invite link hands it to a copy that is already open (port LOCAL_PORT, this PC
##     only) and closes again.
## If a friend's address has changed since you last played together, they do not show up: send the link instead.

const Code = preload("res://scripts/invite/code.gd")
const Hook = preload("res://scripts/net/hook.gd")

signal changed            # somebody came online or went away

const LOCAL_PORT := 24568
const ASK_EVERY := 4.0
const AWAY_AFTER := 13.0          # s without a question: not in the game any more
const KEEP := 24                  # friends remembered
const ASKED := 12                 # the latest friends are asked
const CARD_TIME := 40.0
const INK := Color(0.16, 0.11, 0.24)
const PAPER := Color(0.99, 0.95, 0.86)
const GOLD := Color(1.0, 0.84, 0.28)

static var _inst: Node = null

var my_uid := ""
var friends := {}                 # uid -> {"name", "pair" (hex), "key" (hex), "addr", "port", "met"}
var here := {}                    # host: uid -> when they last asked (s)
var invited := {}                 # host: uid -> number of the invite, sent with every answer until they join
var card := {}                    # the invite on screen: {"from", "code", "until"}

var _file := "user://friends.cfg"
var _ask: PacketPeerUDP           # asks friends
var _answer: PacketPeerUDP        # the host's ear
var _local: PacketPeerUDP         # links opened while the game runs
var _ask_t := 1.0
var _nonces := {}                 # uid -> the last question sent
var _seen := {}                   # uid -> number of the last invite shown
var _crypto := Crypto.new()
var _box: Control
var _saves := true


static func of(tree: SceneTree) -> Node:
	if not is_instance_valid(_inst):
		_inst = load("res://scripts/invite/invites.gd").new()
		_inst.name = "Invites"
		_inst.layer = 60
		_inst.process_mode = Node.PROCESS_MODE_ALWAYS
		_inst._begin()
		tree.root.add_child.call_deferred(_inst)
	return _inst


func _begin() -> void:
	var dev := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--run=") or a == "--selftest" or a == "--playtest":
			dev = true
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--friends="):        # tests keep their own list
			_file = a.substr(10)
			dev = false
	_saves = not dev
	var cfg := ConfigFile.new()
	if _saves and cfg.load(_file) == OK:
		my_uid = String(cfg.get_value("me", "id", ""))
		for uid in (cfg.get_section_keys("friends") if cfg.has_section("friends") else PackedStringArray()):
			var f = cfg.get_value("friends", uid)
			if f is Dictionary and _hex(uid, 8) and _hex(f.get("pair", ""), 8) and _hex(f.get("key", ""), 32):
				friends[uid] = {"name": String(f.get("name", "Player")), "pair": f["pair"], "key": f["key"],
					"addr": String(f.get("addr", "")), "port": int(f.get("port", 0)), "met": int(f.get("met", 0))}
	if not _hex(my_uid, 8):
		my_uid = _crypto.generate_random_bytes(8).hex_encode()
		_save()
	if DisplayServer.get_name() != "headless" and not dev:
		_local = PacketPeerUDP.new()
		if _local.bind(LOCAL_PORT, "127.0.0.1") != OK:
			_local = null


static func _hex(v, bytes: int) -> bool:
	return v is String and v.length() == bytes * 2 and v.is_valid_hex_number()


func _save() -> void:
	if not _saves:
		return
	var cfg := ConfigFile.new()
	cfg.set_value("me", "id", my_uid)
	for uid in friends:
		cfg.set_value("friends", uid, friends[uid])
	cfg.save(_file)


# ---------------------------------------------------------------- invite links

## The invite this copy was started with ("" = none).
static func started_with() -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--invite="):
			var t: String = a.substr(9)
			return t if not Code.read(t).is_empty() else ""
	return ""


## Hands the invite to a copy that is already open. True = it took it, and this one can close.
static func hand_over(text: String) -> bool:
	var u := PacketPeerUDP.new()
	if u.connect_to_host("127.0.0.1", LOCAL_PORT) != OK:
		return false
	u.put_packet(("EML-OPEN " + text).to_utf8_buffer())
	for i in 40:
		OS.delay_msec(10)
		if u.get_available_packet_count() > 0:
			return u.get_packet().get_string_from_utf8() == "EML-OK"
	return false


func _read_local() -> void:
	while _local != null and _local.get_available_packet_count() > 0:
		var t := _local.get_packet().get_string_from_utf8()
		var from := _local.get_packet_port()
		if _local.get_packet_ip() != "127.0.0.1" or not t.begins_with("EML-OPEN ") or Code.read(t.substr(9)).is_empty():
			continue
		_local.set_dest_address("127.0.0.1", from)
		_local.put_packet("EML-OK".to_utf8_buffer())
		if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_MINIMIZED:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		DisplayServer.window_move_to_foreground()
		var net = _net()
		if net != null and net.online:
			show_card("", t.substr(9))         # leaving a game is the player's choice
		else:
			accept(t.substr(9))


## Joins, from wherever the player is.
func accept(text: String) -> void:
	hide_card()
	var net = _net()
	if net != null:
		net.join(text)
		return
	load("res://scripts/ui/home/boot.gd").start_game(get_tree(), {"join": text})


func _net():
	var n = Hook.inst
	return n if n != null and is_instance_valid(n) and n.is_inside_tree() else null


# ---------------------------------------------------------------- friends

## Host: a guest came in for real. Returns [my id, pair, key, port] for them (net.gd sends it).
func meet(port: int) -> Array:
	return [my_uid, _crypto.generate_random_bytes(8).hex_encode(), _crypto.generate_random_bytes(32).hex_encode(), port]


func met(uid, called: String, pair, key, addr: String, port: int) -> void:
	if not _hex(uid, 8) or not _hex(pair, 8) or not _hex(key, 32) or uid == my_uid or port < 1024 or port > 65535:
		return
	friends[uid] = {"name": called, "pair": pair, "key": key, "addr": addr, "port": port, "met": int(Time.get_unix_time_from_system())}
	invited.erase(uid)
	here.erase(uid)
	while friends.size() > KEEP:
		friends.erase(latest()[-1])
	_save()
	changed.emit()


## Friends, the last one played with first.
func latest() -> Array:
	var ids := friends.keys()
	ids.sort_custom(func(a, b): return friends[a]["met"] > friends[b]["met"])
	return ids


func is_here(uid: String) -> bool:
	return here.has(uid) and _now() - float(here[uid]) < AWAY_AFTER


func invite(uid: String) -> void:
	if friends.has(uid):
		invited[uid] = randi() & 0x7FFFFFFF
		changed.emit()


## net.gd calls this when hosting starts and ends. The port is the one beside the game's own.
func listen(port: int) -> bool:
	stop_listening()
	_answer = PacketPeerUDP.new()
	if _answer.bind(port) != OK:
		_answer = null
		return false
	return true


func stop_listening() -> void:
	if _answer != null:
		_answer.close()
	_answer = null
	here.clear()
	invited.clear()


static func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


func _process(delta: float) -> void:
	_read_local()
	if _answer != null:
		_hear_questions()
	var net = _net()
	if net != null and (net.online or net.connecting):
		if _ask != null:
			_ask.close()
			_ask = null
	else:
		_ask_friends(delta)
	if not card.is_empty() and _now() > float(card["until"]):
		hide_card()


# Packets: "EML" kind(1) pair(8) nonce(8) body... signature(16)

func _pack(kind: int, f: Dictionary, nonce: PackedByteArray, body: PackedByteArray) -> PackedByteArray:
	var b := "EML".to_ascii_buffer()
	b.append(kind)
	b.append_array(String(f["pair"]).hex_decode())
	b.append_array(nonce)
	b.append_array(body)
	b.append_array(_sign(f, b))
	return b


func _sign(f: Dictionary, b: PackedByteArray) -> PackedByteArray:
	return _crypto.hmac_digest(HashingContext.HASH_SHA256, String(f["key"]).hex_decode(), b).slice(0, 16)


## The friend a packet really comes from; "" = nobody we know.
func _sender(b: PackedByteArray, kind: int) -> String:
	if b.size() < 36 or b.size() > 120 or b.slice(0, 3) != "EML".to_ascii_buffer() or b[3] != kind:
		return ""
	var pair := b.slice(4, 12).hex_encode()
	for uid in friends:
		if friends[uid]["pair"] == pair:
			return uid if _crypto.constant_time_compare(_sign(friends[uid], b.slice(0, -16)), b.slice(-16)) else ""
	return ""


func _ask_friends(delta: float) -> void:
	if friends.is_empty():
		return
	if _ask == null:
		_ask = PacketPeerUDP.new()
		if _ask.bind(0) != OK:
			_ask = null
			return
	for i in 32:
		if _ask.get_available_packet_count() == 0:
			break
		_hear_answer(_ask.get_packet())
	_ask_t -= delta
	if _ask_t > 0.0:
		return
	_ask_t = ASK_EVERY
	for uid in latest().slice(0, ASKED):
		var f: Dictionary = friends[uid]
		if not String(f["addr"]).is_valid_ip_address() or _ask.set_dest_address(f["addr"], f["port"]) != OK:
			continue
		_nonces[uid] = _crypto.generate_random_bytes(8)
		_ask.put_packet(_pack(1, f, _nonces[uid], PackedByteArray()))


func _hear_questions() -> void:
	for i in 32:
		if _answer.get_available_packet_count() == 0:
			return
		var b := _answer.get_packet()
		var ip := _answer.get_packet_ip()
		var port := _answer.get_packet_port()
		var uid := _sender(b, 1)
		if uid == "" or port <= 0:
			continue
		var was := is_here(uid)
		here[uid] = _now()
		if not was:
			changed.emit()
		var body := PackedByteArray()
		var net = _net()
		if invited.has(uid) and net != null and net.hosting:
			body.resize(4)
			body.encode_u32(0, invited[uid])
			body.append_array(String(net.invite_code()).to_ascii_buffer())
		if _answer.set_dest_address(ip, port) == OK:
			_answer.put_packet(_pack(2, friends[uid], b.slice(12, 20), body))


func _hear_answer(b: PackedByteArray) -> void:
	var uid := _sender(b, 2)
	if uid == "" or b.slice(12, 20) != _nonces.get(uid, PackedByteArray()) or b.size() <= 40:
		return
	var number := b.decode_u32(20)
	if _seen.get(uid, -1) == number:
		return
	var code := b.slice(24, -16).get_string_from_ascii()
	if Code.read(code).is_empty():
		return
	_seen[uid] = number
	show_card(friends[uid]["name"], code)


# ---------------------------------------------------------------- the card

func show_card(from: String, code: String) -> void:
	hide_card()
	card = {"from": from, "code": code, "until": _now() + CARD_TIME}
	print("INVITE from ", from)
	_box = Control.new()
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.draw.connect(_draw_card)
	add_child(_box)
	_card_button("JOIN", "F2", 24.0, accept.bind(code))
	_card_button("NOT NOW", "F3", 184.0, hide_card)
	_place_card()
	get_viewport().size_changed.connect(_place_card)


func hide_card() -> void:
	card = {}
	if get_viewport() != null and get_viewport().size_changed.is_connected(_place_card):
		get_viewport().size_changed.disconnect(_place_card)
	if is_instance_valid(_box):
		_box.queue_free()
	_box = null


func _place_card() -> void:
	var size := get_viewport().get_visible_rect().size
	var s := clampf(size.y / 720.0, 0.6, 3.0)
	_box.scale = Vector2(s, s)
	_box.position = Vector2(size.x - 372.0 * s, 96.0 * s)


func _font() -> Font:
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Bahnschrift", "Segoe UI Semibold", "Segoe UI", "Arial"])
	f.font_weight = 700
	return f


func _card_button(text: String, key: String, x: float, fn: Callable) -> void:
	var b := Button.new()
	b.text = "%s   %s" % [text, key]
	b.position = Vector2(x, 66.0)
	b.size = Vector2(148, 38)
	b.focus_mode = Control.FOCUS_NONE         # never takes the keyboard away from the page below
	b.add_theme_font_override("font", _font())
	b.add_theme_font_size_override("font_size", 17)
	for look in [["normal", GOLD if x < 100.0 else PAPER], ["hover", Color.WHITE], ["pressed", INK]]:
		var box := StyleBoxFlat.new()
		box.bg_color = look[1]
		box.border_color = INK
		box.set_border_width_all(2)
		box.skew = Vector2(0.18, 0)
		b.add_theme_stylebox_override(look[0], box)
	for c in ["font_color", "font_hover_color"]:
		b.add_theme_color_override(c, INK)
	b.add_theme_color_override("font_pressed_color", PAPER)
	b.pressed.connect(fn)
	_box.add_child(b)


func _draw_card() -> void:
	var shape := PackedVector2Array([Vector2(22, 0), Vector2(352, 0), Vector2(330, 120), Vector2(0, 120)])
	_box.draw_colored_polygon(Transform2D(0.0, Vector2(6, 6)) * shape, GOLD)
	_box.draw_colored_polygon(shape, PAPER)
	shape.append(shape[0])
	_box.draw_polyline(shape, INK, 3.0, true)
	var from: String = card.get("from", "")
	var big: String = "%s INVITES YOU" % from.to_upper() if from != "" else "JOIN THIS INVITE?"
	var size := 21
	while size > 12 and _font().get_string_size(big, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > 300.0:
		size -= 1
	_box.draw_string(_font(), Vector2(30, 32), big, HORIZONTAL_ALIGNMENT_LEFT, -1, size, INK)
	_box.draw_string(_font(), Vector2(28, 52), "to play together" if from != "" else "You leave the game you are in.", HORIZONTAL_ALIGNMENT_LEFT, -1, 13,
		Color(INK, 0.7))


func _input(e: InputEvent) -> void:
	if card.is_empty() or not e.is_pressed() or e.is_echo():
		return
	if e is InputEventKey and e.keycode == KEY_F2 or e is InputEventJoypadButton and e.button_index == JOY_BUTTON_BACK:
		get_viewport().set_input_as_handled()
		accept(card["code"])
	elif e is InputEventKey and e.keycode == KEY_F3:
		get_viewport().set_input_as_handled()
		hide_card()

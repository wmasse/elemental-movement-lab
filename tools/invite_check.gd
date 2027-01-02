extends "res://scripts/dev/capture.gd"
## Invites (scripts/invite/). Alone: the codes. With a second copy: two that met once, then the guest leaves and
## the host invites it back. Both without a window, each with its own friends file:
##   <godot> --headless --path . -- --run=res://tools/invite_check.gd --host --port=25071 --noupnp --name=Ana --friends=<file a>
##   <godot> --headless --path . -- --run=res://tools/invite_check.gd --join=127.0.0.1:25071 --name=Ben --friends=<file b>

const Code = preload("res://scripts/invite/code.gd")
const Invites = preload("res://scripts/invite/invites.gd")

var bad := 0


func check(ok: bool, what: String, more = "") -> void:
	bad += 0 if ok else 1
	print("INV ", "OK   " if ok else "FAIL ", what, "   ", more)


func until(fn: Callable, limit: float) -> bool:
	var t := 0.0
	while t < limit:
		if fn.call():
			return true
		await get_tree().create_timer(0.1).timeout
		t += 0.1
	return false


func _ready() -> void:
	codes()
	await get_tree().create_timer(0.5).timeout
	var inv = Invites.of(get_tree())
	var net = main.net
	if net.hosting:
		check(await until(func(): return net.peers.size() == 1 and inv.friends.size() == 1, 25.0), "the guest became a friend", inv.friends.size())
		check(await until(func(): return net.peers.is_empty(), 20.0), "the guest left")
		check(await until(func(): return inv.is_here(inv.latest()[0]), 12.0), "the host sees them in the game")
		inv.invite(inv.latest()[0])
		check(await until(func(): return net.peers.size() == 1, 25.0), "the invited friend came back")
		await get_tree().create_timer(2.0).timeout
	elif net.connecting or net.online:
		check(await until(func(): return inv.friends.size() == 1, 20.0), "the host became a friend")
		var f: Dictionary = inv.friends[inv.latest()[0]]
		check(f["name"] == "Ana", "with their name", f["name"])
		await get_tree().create_timer(1.0).timeout
		net.leave()
		check(inv.card.is_empty(), "no invite yet")
		var forged: PackedByteArray = inv._pack(2, {"pair": f["pair"], "key": "00".repeat(32)}, PackedByteArray([0, 0, 0, 0, 0, 0, 0, 0]), PackedByteArray())
		check(inv._sender(forged, 2) == "", "a packet signed with another key is nobody's")
		check(await until(func(): return not inv.card.is_empty(), 25.0), "the invite arrives", inv.card.get("from", ""))
		var invite := Code.read(inv.card.get("code", ""))
		check(invite.get("port", 0) == 25071, "it names the host's port")
		inv.accept(inv.card["code"])
		check(await until(func(): return net.online, 14.0), "and joins")
		await get_tree().create_timer(1.0).timeout
	print("INV DONE ", bad, " failed")
	get_tree().quit()


func codes() -> void:
	var c := Code.make(10, 24565, "93.184.216.34", ["192.168.1.20", "10.0.0.4"])
	var want := {"protocol": 10, "port": 24565, "outside": "93.184.216.34", "lan": ["192.168.1.20", "10.0.0.4"]}
	check(Code.read(c) == want, "a code reads back", c)
	check(Code.read(Code.link(c)) == want and Code.read(Code.SCHEME + c) == want and Code.read(Code.SCHEME + c + "/") == want, "as a link and as an address too")
	var broken := 0
	for i in c.length():
		var t := c.substr(0, i) + ("A" if c[i] != "A" else "B") + c.substr(i + 1)
		broken += 0 if Code.read(t) != want else 1
	check(broken == 0, "a changed letter is never the same invite")
	for t in ["", "192.168.1.20", "192.168.1.20:24565", "localhost", "my-friends-house.example.com", "https://example.com/#--run=res://x.gd", c + "\" --run=x"]:
		check(Code.read(t).is_empty(), "not an invite", t)
	check(Code.read(Code.make(10, 24565, "100.70.1.2", [])).is_empty(), "an address of the provider's own network is no way in")
	check(Code.route(want, ["192.168.1.7"]) == ["192.168.1.20:24565", "93.184.216.34:24565"], "same network first, then the internet")
	check(Code.route(want, ["192.168.0.7"]) == ["93.184.216.34:24565"], "another network: only the internet")

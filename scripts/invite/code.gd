extends RefCounted
## An invite is one short code: where the host's game is, for friends on the internet and on the same network.
## It travels as a link, https://.../join/#CODE. The part after # never reaches the web server: the page there
## (docs/join/index.html) hands it to the game through the address elementallab://join/CODE, which the installer
## registers. JOIN accepts the link, that address and the bare code.
## Bytes: 1, protocol, port (2), internet address (4, zeros = not reachable), up to 3 addresses on the host's own
## network (4 each), a check byte.

const PAGE := "https://wmasse.github.io/elemental-movement-lab/join/#"
const SCHEME := "elementallab://join/"
const LAN_MAX := 3


static func make(protocol: int, port: int, outside: String, lan: Array) -> String:
	var b := PackedByteArray([1, protocol & 255, port >> 8, port & 255])
	b.append_array(_ip_bytes(outside if is_public(outside) else ""))
	for a in lan.slice(0, LAN_MAX):
		b.append_array(_ip_bytes(a))
	b.append(_check(b))
	return Marshalls.raw_to_base64(b).replace("+", "-").replace("/", "_").trim_suffix("=").trim_suffix("=")


static func link(code: String) -> String:
	return PAGE + code


## {"protocol", "port", "outside" ("" = none), "lan": [...]}; {} when `text` is not an invite.
static func read(text: String) -> Dictionary:
	var t := text.strip_edges()
	if t.length() > 300:
		return {}
	if "#" in t:
		t = t.get_slice("#", t.get_slice_count("#") - 1)
	elif t.to_lower().begins_with(SCHEME):
		t = t.substr(SCHEME.length())
	t = t.trim_suffix("/")
	if t.length() < 12 or t.length() > 32 or t.length() % 4 == 1:
		return {}
	for c in t:
		if not (c >= "0" and c <= "9" or c >= "A" and c <= "Z" or c >= "a" and c <= "z" or c == "-" or c == "_"):
			return {}
	var b := Marshalls.base64_to_raw(t.replace("-", "+").replace("_", "/") + "=".repeat((4 - t.length() % 4) % 4))
	if b.size() < 9 or b.size() > 9 + 4 * LAN_MAX or (b.size() - 9) % 4 != 0 or b[0] != 1 or b[-1] != _check(b.slice(0, -1)):
		return {}
	var port := b[2] << 8 | b[3]
	var outside := _ip_text(b, 4)
	var lan: Array = []
	for i in range(8, b.size() - 1, 4):
		if is_private(_ip_text(b, i)):
			lan.append(_ip_text(b, i))
	if port < 1024 or (outside != "0.0.0.0" and not is_public(outside)) or (outside == "0.0.0.0" and lan.is_empty()):
		return {}
	return {"protocol": b[1], "port": port, "outside": "" if outside == "0.0.0.0" else outside, "lan": lan}


## The addresses to try, best first. One on the host's own network only when this PC is on a network with the same
## numbers: many homes use the same ones, so the internet address always follows.
static func route(invite: Dictionary, mine: Array) -> Array:
	var out: Array = []
	for a in invite["lan"]:
		for m in mine:
			if _net_of(a) == _net_of(m):
				out.append("%s:%d" % [a, invite["port"]])
				break
	if invite["outside"] != "":
		out.append("%s:%d" % [invite["outside"], invite["port"]])
	return out


static func is_private(a: String) -> bool:
	var n := _parts(a)
	return n.size() == 4 and (n[0] == 10 or (n[0] == 192 and n[1] == 168) or (n[0] == 172 and n[1] >= 16 and n[1] <= 31))


## An address the internet can reach: not private, not the provider's own (100.64...), not a special one.
static func is_public(a: String) -> bool:
	var n := _parts(a)
	return n.size() == 4 and not is_private(a) and n[0] > 0 and n[0] < 224 and n[0] != 127 \
		and not (n[0] == 100 and n[1] >= 64 and n[1] <= 127) and not (n[0] == 169 and n[1] == 254)


static func _net_of(a: String) -> String:
	return a.substr(0, a.rfind("."))


static func _parts(a: String) -> Array:
	var out: Array = []
	for p in a.split("."):
		if not p.is_valid_int() or int(p) < 0 or int(p) > 255:
			return []
		out.append(int(p))
	return out if out.size() == 4 else []


static func _ip_bytes(a: String) -> PackedByteArray:
	var n := _parts(a)
	return PackedByteArray(n if n.size() == 4 else [0, 0, 0, 0])


static func _ip_text(b: PackedByteArray, i: int) -> String:
	return "%d.%d.%d.%d" % [b[i], b[i + 1], b[i + 2], b[i + 3]]


static func _check(b: PackedByteArray) -> int:
	var h := 7
	for v in b:
		h = (h * 31 + v) & 0xFFFF
	return (h ^ h >> 8) & 255

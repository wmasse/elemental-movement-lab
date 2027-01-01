extends "res://scripts/dev/capture.gd"
## The home screen's ambience follows the chosen map, cross-fading. Needs a window (the home
## screen is silent headless):
##   <godot> --path <project> --windowed --resolution 1280x720 -- --home --run=res://tools/home_ambience_check.gd
##        --settings=user://ambience_test.cfg [--hometheme=b]
## Prints what is playing on the Ambience bus after each change; ends with "AMBIENCE ok" or "AMBIENCE FAIL".

static var step := 0
static var good := true

const ORDER := ["duskwater", "cloudrest", "sunwash"]


func beds() -> Dictionary:
	var d := {}
	for n in get_tree().root.find_children("*", "AudioStreamPlayer", true, false):
		if n.bus == "Ambience" and n.playing:
			for f in main.get_node("Audio")._streams:
				if main.get_node("Audio")._streams[f] == n.stream:
					d[f] = snappedf(n.volume_db, 0.1)
	return d


func look_at_beds(map: String) -> void:
	var both := false
	for i in 12:
		await wait(0.25)
		var b := beds()
		both = both or b.size() == 2
		if i in [0, 2, 4, 11]:
			print("  +%.2f s  %s" % [(i + 1) * 0.25, b])
	var end := beds()
	var fine: bool = end.size() == 1 and end.has("amb_%s.ogg" % map) and (both or step == 0)
	good = good and fine
	print("OK   " if fine else "FAIL ", map, "  overlapped: ", both)


func run() -> void:
	var home = main.get_node("Home")
	var ids := ORDER
	if step == 0:
		home._pick_map("sunwash")
		await look_at_beds(home.map_id)
		step = 1
	elif home.world != null:
		await look_at_beds(home.map_id)
		step += 1
	while step <= ids.size():
		var id: String = ids[step - 1]
		print("PICK ", id)
		home._pick_map(id)
		if home.world != null:
			return          # the scene loads again and run() goes on there
		await look_at_beds(id)
		step += 1
	print("AMBIENCE ", "ok" if good else "FAIL")
	finish()

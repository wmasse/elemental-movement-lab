extends "res://scripts/dev/capture.gd"
## The music through the real game: home loop, then into a game (cross-fade), then another map
## (plays on without a gap), and a recording of the loop point of both loops.
##   <godot> --path <project> --windowed --resolution 1280x720 -- --home --run=res://tools/music_check.gd
##        --settings=user://music_test.cfg --out=<folder>
## Writes seam_home.wav and seam_game.wav (the last 3 s of the loop and the first 3) and prints
## MUSIC ok / MUSIC FAIL. The person's own volume settings are not touched.

const Boot = preload("res://scripts/ui/home/boot.gd")

static var step := 0
static var good := true
static var at_before := 0.0
static var clock_before := 0


func music() -> Node:
	return get_tree().root.get_node_or_null("Music")


func check(what: String, ok: bool) -> void:
	good = good and ok
	print("OK    " if ok else "FAIL  ", what)


func songs() -> String:
	var out := []
	for s in music()._decks:
		var d: Dictionary = music()._decks[s]
		out.append("%s %.1f dB at %.1f s" % [s, d.node.volume_db, d.node.get_playback_position()])
	return ", ".join(out)


func record_seam(song: String) -> void:
	var folder := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			folder = a.substr(6)
	if folder == "":
		return
	var p: AudioStreamPlayer = music()._decks[song].node
	var bus := AudioServer.get_bus_index("Music")
	var rec := AudioEffectRecord.new()
	AudioServer.add_bus_effect(bus, rec)
	p.seek(p.stream.get_length() - 3.0)
	await wait(0.2)
	rec.set_recording_active(true)
	await wait(5.5)
	rec.set_recording_active(false)
	rec.get_recording().save_to_wav(folder.path_join("seam_%s.wav" % song.get_slice("/", 1)))
	AudioServer.remove_bus_effect(bus, AudioServer.get_bus_effect_count(bus) - 1)
	check("%s went round its loop point (now at %.1f s)" % [song, p.get_playback_position()], p.get_playback_position() < 10.0)


func run() -> void:
	var pick: String = load("res://scripts/audio/sound_table.gd").MUSIC_PICK
	step += 1
	await wait(5.0)
	print("STEP ", step, "  ", songs())
	var bus := AudioServer.get_bus_index("Music")
	if step == 1:
		check("home song alone", music()._decks.keys() == [pick + "/home"])
		print("      file ", "read raw" if music()._decks[pick + "/home"].node.stream.resource_path == "" else "imported")
		await record_seam(pick + "/home")
		Boot.in_game = true
		get_tree().reload_current_scene()
	elif step == 2:
		check("game song took over", music()._decks.keys() == [pick + "/game"])
		await record_seam(pick + "/game")
		var S = load("res://scripts/ui/settings/settings.gd")
		var was = S.val("vol_music")
		S._volume("Music", 0.5)
		check("music volume 50%% = %.1f dB on the bus" % AudioServer.get_bus_volume_db(bus), absf(AudioServer.get_bus_volume_db(bus) + 6.02) < 0.1)
		S._volume("Music", 0.0)
		check("music volume 0 mutes", AudioServer.is_bus_mute(bus))
		S._volume("Music", float(was))
		main.get_node("Audio").duck(0.5)
		await wait(0.05)
		check("a big hit pushes it down (%.1f dB)" % music().duck_db, music().duck_db < -2.0)
		at_before = music()._decks[pick + "/game"].node.get_playback_position()
		clock_before = Time.get_ticks_msec()
		get_tree().reload_current_scene()
	else:
		var gone := (Time.get_ticks_msec() - clock_before) / 1000.0
		var moved: float = music()._decks[pick + "/game"].node.get_playback_position() - at_before
		check("played on through a reload: %.2f s of music in %.2f s" % [moved, gone], absf(moved - gone) < 0.25)
		print("MUSIC ", "ok" if good else "FAIL")
		finish()

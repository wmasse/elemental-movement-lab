extends Node
## The game's sound. One node, made by main.gd; nothing else in the game calls it.
##
## It plays sounds by NAME; which file a name means, how loud, how varied, is all in
## sound_table.gd. The two helpers decide WHEN:
##   player_voice.gd   one per player body (yours and every remote player's): steps, jumps,
##                     landings, the wind of speed, ability loops, one-shot ability effects
##   world_voice.gd    built pieces (rise, crumble, shatter, melt, freeze), the map's ambience,
##                     the time trial, menus
## and music.gd plays the music.
##
##     play("fire_blast", pos)        one-shot at a place in the world (3D)
##     play("ui_select")              one-shot that is not placed (your own body, UI)
##     var l = loop("wind_low_loop")  a loop; l.level = 0..1 and l.pitch are then set every frame
##
## Buses: Master > SFX, Music, UI, and Ambience (which feeds SFX, so the SFX volume covers it).
## They are made here if missing; volumes belong to the settings menu and are never touched.
##
## Paused (the pause menu stops the scene tree): this node keeps running so menus still
## click and the music plays on, the two helpers stop watching, every loop but ambience fades out.
##
## Voices: one-shots come from two fixed pools (Table.VOICES_3D + Table.VOICES_2D). When a
## pool is busy a new sound cuts off the oldest voice of the lowest priority, if that is not
## more important than itself; otherwise it is not played.
##
## Files are read in two ways, so the game sounds the same everywhere: an exported build (and
## the editor) has imported them, and load() returns that; run straight from source, with no
## import step, the raw .wav / .ogg is read instead.

const Table = preload("res://scripts/audio/sound_table.gd")
const Worn = preload("res://scripts/skins/worn.gd")
const PlayerVoice = preload("res://scripts/audio/player_voice.gd")
const WorldVoice = preload("res://scripts/audio/world_voice.gd")
const Music = preload("res://scripts/audio/music.gd")

static var _streams := {}          # file -> AudioStream or null; kept across map changes

var main                           # scripts/main.gd, set by it
var world_voice: Node
var tracing := false               # dev: record every sound played into `trace`
var trace: Array[String] = []
var stats := {"played": 0, "stolen": 0, "dropped": 0, "gapped": 0, "peak_voices": 0, "peak_loops": 0}

var _pool_3d: Array[AudioStreamPlayer3D] = []
var _pool_2d: Array[AudioStreamPlayer] = []
var _clock := 0.0                  # game seconds since this node was made
var _born := {}                    # player -> _clock when it last started
var _prio := {}                    # player -> priority of what it is playing
var _last := {}                    # sound name -> _clock when it last played
var _bag := {}                     # sound name -> takes not yet used this round
var _loops: Array = []             # Loop
var _duck := 0.0                   # 1 right after a ducking sound, back to 0 over _duck_time
var _duck_time := 0.5


## A running loop. Set `level` (0 = silent and stopped, 1 = its table volume) and `pitch`
## whenever you like; the change is eased over the sound's fade times.
class Loop:
	var name := ""
	var level := 0.0
	var pitch := 1.0
	var node: Node                 # AudioStreamPlayer or AudioStreamPlayer3D
	var now := 0.0                 # level actually sounding
	var db := 0.0
	var rise := 0.15
	var out := 0.25
	var bed := false
	var grid := false              # starts on a beat shared by all such loops (a skin's layers), not anywhere
	var world := true              # part of the game world: fades out while the game is paused


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_buses()
	for name in Table.SOUNDS:
		_sound_streams(name)
	for i in Table.VOICES_3D:
		var p3 := AudioStreamPlayer3D.new()
		p3.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		add_child(p3)
		_pool_3d.append(p3)
	for i in Table.VOICES_2D:
		var p2 := AudioStreamPlayer.new()
		add_child(p2)
		_pool_2d.append(p2)

	world_voice = WorldVoice.new()
	world_voice.process_mode = Node.PROCESS_MODE_PAUSABLE
	world_voice.audio = self
	world_voice.main = main
	add_child(world_voice)
	if main.player != null:
		_add_voice(main.player)
	main.child_entered_tree.connect(_on_main_child)   # remote players join later


## Leaving (quit, or a map change reloading the scene). The engine reports every sound still
## playing at quit as a leaked object, because its mixer thread lets go of a stopped sound only
## on its next pass. So: stop everything, then give the mixer time for a couple of passes.
func _exit_tree() -> void:
	for n in get_children():
		if n is AudioStreamPlayer or n is AudioStreamPlayer3D:
			n.stop()
	for l in _loops:
		if is_instance_valid(l.node):
			l.node.stop()
	OS.delay_msec(100)


func _on_main_child(n: Node) -> void:
	if n.get("remote") == true and n.has_signal("fx_fired"):
		_add_voice(n)


func _add_voice(body: Node) -> void:
	var v := PlayerVoice.new()
	v.process_mode = Node.PROCESS_MODE_PAUSABLE
	v.audio = self
	v.p = body
	add_child(v)


static func _ensure_buses() -> void:
	for n in ["SFX", "Music", "UI", "Ambience"]:
		if AudioServer.get_bus_index(n) < 0:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, n)
			# A bus can only feed one to its left; Ambience is made after SFX, so that holds.
			AudioServer.set_bus_send(i, "SFX" if n == "Ambience" else "Master")
	# Many loud voices at once must never clip the output.
	var has_limiter := false
	for e in AudioServer.get_bus_effect_count(0):
		if AudioServer.get_bus_effect(0, e) is AudioEffectHardLimiter:
			has_limiter = true
	if not has_limiter:
		var lim := AudioEffectHardLimiter.new()
		lim.ceiling_db = -0.5
		AudioServer.add_bus_effect(0, lim)


# ---------------------------------------------------------------- files

static func _stream(file: String, looped: bool) -> AudioStream:
	if _streams.has(file):
		return _streams[file]
	var path: String = file if file.begins_with("res://") else Table.DIR + file      # (skins bring full paths)
	var s: AudioStream = null
	if ResourceLoader.exists(path):
		s = load(path)                                   # imported: exported build, editor
	elif FileAccess.file_exists(path):
		if file.ends_with(".ogg"):                       # run from source: the raw file
			s = AudioStreamOggVorbis.load_from_file(path)
		else:
			s = AudioStreamWAV.load_from_file(path)
	if s == null:
		push_warning("Audio: cannot load %s" % path)
	elif looped:
		if s is AudioStreamWAV:
			s.loop_mode = AudioStreamWAV.LOOP_FORWARD
			s.loop_begin = 0
			s.loop_end = int(s.get_length() * s.mix_rate)
		else:
			s.set("loop", true)
	_streams[file] = s
	return s


## What the table says about a sound. "ice/winding_down:ice_dash" is a skin's own version of one
## (scripts/skins/worn.gd): its entry laid over the normal one.
var _own := {}

func _entry(name: String) -> Dictionary:
	if not name.contains("/"):
		return Table.SOUNDS.get(name, {})
	if not _own.has(name):
		_own[name] = Worn.sound_entry(name, Table.SOUNDS)
	return _own[name]


## The streams behind a sound name (one per take); empty when the name or its files are missing.
func _sound_streams(name: String) -> Array:
	var d: Dictionary = _entry(name)
	var out: Array = []
	if d.is_empty():
		return out
	var looped: bool = d.get("loop", false)
	if d.has("n"):
		for i in int(d.n):
			out.append(_stream(d.f % (i + 1), looped))
	else:
		out.append(_stream(d.f, looped))
	return out.filter(func(s): return s != null)


# ---------------------------------------------------------------- one-shots

## Play a sound by name. `at` = a world position for a placed (3D) sound, or null.
## Returns false when it was not played (unknown name, too soon after itself, no free voice).
func play(name: String, at = null, gain_db := 0.0, pitch_mul := 1.0) -> bool:
	var d: Dictionary = _entry(name)
	if d.is_empty():
		return false
	if _clock - float(_last.get(name, -100.0)) < float(d.get("gap", 0.04)):
		stats.gapped += 1
		return false
	var streams := _sound_streams(name)
	if streams.is_empty():
		return false
	# Shuffle bag: every take once before any repeats.
	var bag: Array = _bag.get(name, [])
	if bag.is_empty():
		bag = range(streams.size())
		bag.shuffle()
	var take: int = bag.pop_back()
	_bag[name] = bag

	var prio: int = d.get("prio", 1)
	var node = _free_voice(_pool_3d if at != null else _pool_2d, prio)
	if node == null:
		stats.dropped += 1
		return false
	var vary: float = d.get("vary", 1.0)
	var pv: float = d.get("pitch", 0.04)
	node.stream = streams[take]
	node.bus = d.get("bus", "SFX")
	node.volume_db = float(d.get("vol", 0.0)) + Table.TRIM_DB + gain_db + randf_range(-vary, vary)
	node.pitch_scale = maxf(0.05, pitch_mul * (1.0 + randf_range(-pv, pv)))
	if at != null:
		node.unit_size = d.get("reach", 16.0)
		node.max_distance = d.get("far", 140.0)
		node.global_position = at
	node.play()
	_born[node] = _clock
	_prio[node] = prio
	_last[name] = _clock
	if d.has("duck"):
		duck(d.duck)
	stats.played += 1
	if tracing:
		note("%s  %s  %s" % [name, "2D" if at == null else "3D %s" % Vector3(at).snapped(Vector3.ONE * 0.1),
			"%.1f dB" % node.volume_db])
	return true


func _free_voice(pool: Array, prio: int):
	var best = null
	for v in pool:
		if not v.playing:
			return v
		if int(_prio.get(v, 1)) <= prio:
			if best == null or int(_prio[v]) < int(_prio[best]) \
					or (int(_prio[v]) == int(_prio[best]) and float(_born[v]) < float(_born[best])):
				best = v
	if best != null:
		best.stop()
		stats.stolen += 1
	return best


## Push the beds (wind, ambience, music) down for a moment so a big hit has room.
func duck(seconds: float) -> void:
	_duck = 1.0
	_duck_time = maxf(seconds, 0.05)


# ---------------------------------------------------------------- loops

## Make a loop (silent until its level is raised). With `parent` it is placed: a 3D sound that
## follows that node and is freed with it. Null when the name or its file is missing.
func loop(name: String, parent: Node3D = null, offset := Vector3.ZERO) -> Loop:
	var streams := _sound_streams(name)
	if streams.is_empty():
		return null
	var d: Dictionary = _entry(name)
	var l := Loop.new()
	l.name = name
	l.db = float(d.get("vol", 0.0)) + Table.TRIM_DB
	l.rise = d.get("rise", 0.15)
	l.out = d.get("out", 0.25)
	l.bed = d.get("bed", false)
	l.grid = d.get("grid", false)
	l.world = not d.get("bus", "SFX") in ["Ambience", "Music"]
	if parent != null:
		var p3 := AudioStreamPlayer3D.new()
		p3.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		p3.unit_size = d.get("reach", 16.0)
		p3.max_distance = d.get("far", 140.0)
		p3.position = offset
		parent.add_child(p3)
		l.node = p3
	else:
		l.node = AudioStreamPlayer.new()
		add_child(l.node)
	l.node.stream = streams[0]
	l.node.bus = d.get("bus", "SFX")
	_loops.append(l)
	return l


## Stop a loop for good.
func drop(l: Loop) -> void:
	if l == null:
		return
	_loops.erase(l)
	if is_instance_valid(l.node):
		l.node.queue_free()


## Play the music of a place: "home" or "game" (MUSIC in sound_table.gd).
func play_music(place: String) -> void:
	Music.node(get_tree()).play(place, func(file: String): return _stream(file, true))


## Seconds since this node was made.
func now() -> float:
	return _clock


## A bed that is still fading out while the scene is loaded again (the home screen changing
## its map): it hangs on the tree root, so it outlives this node, and then removes itself.
class Leaving extends AudioStreamPlayer:
	var left := 1.0
	var fade := 2.0
	var from_db := 0.0

	func _process(delta: float) -> void:
		left -= minf(delta, 0.1) / fade          # a long loading frame must not cut it short
		if left <= 0.0:
			queue_free()
		else:
			volume_db = from_db + linear_to_db(left)

	func _exit_tree() -> void:
		stop()


func leave_behind(l: Loop) -> void:
	if l == null or not (l.node is AudioStreamPlayer) or not l.node.playing:
		return
	var n := Leaving.new()
	n.stream = l.node.stream
	n.bus = l.node.bus
	n.pitch_scale = l.node.pitch_scale
	n.from_db = l.node.volume_db
	n.volume_db = n.from_db
	n.fade = maxf(l.out, 0.1)
	n.process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().root.add_child(n)
	n.play(l.node.get_playback_position())
	l.node.stop()
	_loops.erase(l)
	if tracing:
		note("%s  left fading" % l.name)


func _process(delta: float) -> void:
	_clock += delta
	_duck = maxf(0.0, _duck - delta / _duck_time)
	Music.node(get_tree()).duck_db = Table.DUCK_DB * _duck
	var paused := get_tree().paused
	var sounding := 0
	for i in range(_loops.size() - 1, -1, -1):
		var l: Loop = _loops[i]
		if not is_instance_valid(l.node):
			_loops.remove_at(i)          # its parent (a remote player, an updraft) is gone
			continue
		var want := 0.0 if paused and l.world else clampf(l.level, 0.0, 1.0)
		l.now = move_toward(l.now, want, delta / maxf(l.rise if want > l.now else l.out, 0.01))
		if l.now <= 0.0005:
			if l.node.playing:
				l.node.stop()
				if tracing:
					note("%s  loop off" % l.name)
			continue
		if not l.node.playing:
			if not l.node.is_inside_tree():
				continue
			# Start somewhere random in the loop so it never opens on the same moment twice.
			var long: float = l.node.stream.get_length()
			l.node.play(fposmod(_clock, maxf(long, 0.01)) if l.grid else randf() * long)
			if tracing:
				note("%s  loop on" % l.name)
		sounding += 1
		l.node.volume_db = l.db + linear_to_db(l.now) + (Table.DUCK_DB * _duck if l.bed else 0.0)
		l.node.pitch_scale = clampf(l.pitch, 0.05, 4.0)
	stats.peak_loops = maxi(stats.peak_loops, sounding)
	var voices := 0
	for v in _pool_3d:
		if v.playing:
			voices += 1
	for v in _pool_2d:
		if v.playing:
			voices += 1
	stats.peak_voices = maxi(stats.peak_voices, voices)


# ---------------------------------------------------------------- dev

## Add a line to the trace (capture scripts mark what they are doing with this).
func note(text: String) -> void:
	trace.append("%8.3f  %s" % [_clock, text])

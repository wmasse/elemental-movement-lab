extends Node
## The music. One node on the tree root, so it plays on without a gap while the scene is loaded
## again (another map, home screen to game and back): same song, it just continues; another
## song, the two cross-fade. Which songs: MUSIC in sound_table.gd.
##
## Made and fed by audio.gd. Everything goes to the "Music" bus, whose volume is the player's
## own setting and is never touched here.

const Table = preload("res://scripts/audio/sound_table.gd")

static var _only: Node = null

var duck_db := 0.0                 # set by audio.gd every frame: big hits push the music down

var _decks := {}                   # song "A/home" -> {node, now (0..1), db}
var _song := ""


## The one music node (made on first use; it joins the tree at the end of this frame).
static func node(tree: SceneTree) -> Node:
	if not is_instance_valid(_only):
		_only = new()
		_only.name = "Music"
		_only.process_mode = Node.PROCESS_MODE_ALWAYS
		tree.root.add_child.call_deferred(_only)
	return _only


## Play a place's song ("home" or "game"); "" for silence. `load_file` turns a file name into a looped stream.
func play(place: String, load_file: Callable) -> void:
	var songs: Dictionary = Table.MUSIC.get(Table.MUSIC_PICK, {})
	_song = "%s/%s" % [Table.MUSIC_PICK, place] if songs.has(place) else ""
	if _song == "" or _decks.has(_song):
		return
	var d: Dictionary = songs[place]
	var stream: AudioStream = load_file.call(d.f)
	if stream == null:
		return
	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.bus = "Music"
	p.volume_db = -80.0
	add_child(p)
	_decks[_song] = {node = p, now = 0.0, db = float(d.get("vol", 0.0)) + Table.TRIM_DB}


func _process(delta: float) -> void:
	var step := minf(delta, 0.1)             # a long loading frame must not cut a fade short
	for s in _decks.keys():
		var d: Dictionary = _decks[s]
		var p: AudioStreamPlayer = d.node
		var want := 1.0 if s == _song else 0.0
		d.now = move_toward(d.now, want, step / (Table.MUSIC_RISE if want > d.now else Table.MUSIC_OUT))
		if d.now <= 0.0 and want == 0.0:
			p.stop()
			p.queue_free()
			_decks.erase(s)
			continue
		if not p.playing:
			p.play()                         # from the top: every song has an opening
		# sine curve: two songs crossing keep the same loudness
		p.volume_db = d.db + duck_db + linear_to_db(maxf(sin(d.now * PI * 0.5), 0.0001))


## Quitting: see audio.gd, _exit_tree().
func _exit_tree() -> void:
	for d in _decks.values():
		d.node.stop()
	OS.delay_msec(50)

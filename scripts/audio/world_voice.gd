extends Node
## The sounds that do not belong to a player: built pieces, the map's ambience and the music,
## the time trial, and menus. Like player_voice.gd it only watches and listens:
##   - built pieces: every child added to main's "Structures" node, and its `destroyed` signal
##   - time trial:   the public state of scripts/modes/time_trial.gd (passes, splits, result)
##   - menus:        every button that enters the scene tree

const Table = preload("res://scripts/audio/sound_table.gd")
const Worn = preload("res://scripts/skins/worn.gd")

var split_delay := 0.12          # s after the gate chime before the ahead / behind cue
var medal_delay := 0.9           # s after the finish before the medal
var best_delay := 1.1            # s after that before the "new best" flourish
var ridge_gap := 0.8             # s between build sounds while Stone Tide raises its ridge (a piece every
                                 # 0.13 s): its loop is the rumble, these are stones locking inside it
var ridge_db := -7.0             # and they are this much quieter than a pillar
var ridge_gone_gap := 0.45       # the same when the ridge crumbles again, piece after piece
var ridge_gone_db := -4.0

var audio                         # scripts/audio/audio.gd
var main                          # scripts/main.gd

var _tt_state := 0
var _tt_passes := 0
var _tt_result := -100000
var _beds := {}                   # ambience sound name -> its Loop
var _bed := ""                    # the one that is up
var _hp := {}                     # built earth -> the strength it had when last looked at
var _ridge_at := -100.0
var _ridge_gone_at := -100.0


func _ready() -> void:
	process_physics_priority = 100    # after the game mode has updated
	var id := ""
	if main.get("world") != null:
		id = load("res://scripts/world/maps.gd").current_id()
	set_map(id)
	audio.play_music("home" if main.get_node_or_null("Home") != null else "game")

	var structures: Node = main.get_node_or_null("Structures")
	if structures != null:
		structures.child_entered_tree.connect(_on_piece)

	get_tree().node_added.connect(_on_node)
	_wire_menus(get_tree().root)


## The ambience of a map, cross-faded with the one before. The game calls this once; the home
## screen has no world of its own sound, so it says which map is chosen (scripts/ui/home/home.gd).
func set_map(id: String) -> void:
	var bed: String = Table.AMBIENCE.get(id, Table.AMBIENCE[""])
	if bed == _bed:
		return
	if _beds.get(_bed) != null:
		_beds[_bed].level = 0.0
	_bed = bed
	if not _beds.has(bed):
		_beds[bed] = audio.loop(bed)
	if _beds[bed] != null:
		_beds[bed].level = 1.0


## The scene is about to be loaded again with another map: let this bed fade out across it.
func leave_bed() -> void:
	audio.leave_behind(_beds.get(_bed))
	_beds.erase(_bed)
	_bed = ""


# ---------------------------------------------------------------- built pieces

func _on_piece(s: Node) -> void:
	# The piece is put in place right after it enters the tree, so wait for that.
	_piece_built.call_deferred(s)


func _piece_built(s: Node) -> void:
	if not is_instance_valid(s) or not s.is_inside_tree() or not (s is Node3D):
		return
	var key := "air:updraft"
	if s.has_signal("destroyed"):
		key = "%s:%s" % [s.element, s.kind]
		s.destroyed.connect(_piece_broken.bind(s))
		s.child_entered_tree.connect(_piece_child.bind(s, String(s.element)))
		if s.element == "earth":
			_hp[s] = float(s.hp)
			s.tree_exiting.connect(_forget.bind(s))
	else:      # an updraft
		var l = audio.loop(Table.UPDRAFT_LOOP, s, Vector3(0, 6, 0))
		if l != null:
			l.level = 1.0
	if _is_ridge(s):
		if audio.now() - _ridge_at >= ridge_gap:
			_ridge_at = audio.now()
			audio.play(_sound(Table.BUILT[key], s), s.global_position, ridge_db)
	elif Table.BUILT.has(key):
		audio.play(_sound(Table.BUILT[key], s), s.global_position)


## A piece sounds like its builder's skin.
func _sound(name: String, s: Node) -> String:
	return Worn.sound(name, Worn.for_piece(s, String(s.get("element")) if s.get("element") != null else "air"))


## A piece of the wall Stone Tide leaves behind: the only built earth that has a lifetime.
func _is_ridge(s: Node) -> bool:
	return s.get("element") == "earth" and s.get("kind") == "pillar" and float(s.lifetime) > 0.0


func _forget(s: Node) -> void:
	_hp.erase(s)


## Built earth that was hurt but still stands: nothing says so, its strength just went down.
func _chips() -> void:
	for s in _hp:
		if s.hp < _hp[s]:
			_hp[s] = float(s.hp)
			if s.hp > 0.0 and not s.dying:
				audio.play("earth_chip", s.global_position)


func _piece_broken(melted: bool, s: Node) -> void:
	var how := "break"
	if melted:
		how = "melt"
	elif s.lifetime > 0.0 and s.age >= s.lifetime:
		how = "fade"
	var key := "%s:%s" % [s.element, how]
	_hp.erase(s)
	if how == "fade" and _is_ridge(s):
		if audio.now() - _ridge_gone_at >= ridge_gone_gap:
			_ridge_gone_at = audio.now()
			audio.play(_sound(Table.BROKEN[key], s), s.global_position, ridge_gone_db)
		return
	if Table.BROKEN.has(key):
		audio.play(_sound(Table.BROKEN[key], s), s.global_position)


## A puddle that freezes gets a new "Visual" child and becomes ice (structure.gd, freeze()).
func _piece_child(child: Node, s: Node, built_as: String) -> void:
	if String(child.name).begins_with("Visual") and built_as == "water" and s.element == "ice":
		audio.play(Table.FROZE, s.global_position)


# ---------------------------------------------------------------- time trial

func _physics_process(_delta: float) -> void:
	# The keys themselves, so they answer even when nothing changes (a restart while waiting at the start).
	if Input.is_action_just_pressed("respawn"):
		audio.play("respawn")
	if InputMap.has_action("restart_run") and Input.is_action_just_pressed("restart_run"):
		audio.play("tt_restart")
	_chips()
	var m = main.get("mode")
	if m == null or not is_instance_valid(m) or m.get("passes") == null:
		return
	var state: int = m.state
	if state != _tt_state:
		if state == m.RUNNING:
			audio.play("tt_start")
		elif state == m.IDLE:
			audio.play("tt_restart")     # a run was thrown away (restart key, element changed)
		_tt_state = state
	elif state == m.RUNNING and m.passes > _tt_passes:
		audio.play("tt_gate")
		if m.split_has_delta:
			_later(split_delay, "tt_split_ahead" if m.split_delta < 0.0 else "tt_split_behind")
	_tt_passes = m.passes
	if m.result_stamp != _tt_result:
		_tt_result = m.result_stamp
		if not m.result.is_empty():
			audio.play("tt_finish")
			var wait := medal_delay
			if String(m.result.get("medal", "")) != "":
				_later(wait, "tt_medal_" + m.result.medal)
				wait += best_delay
			if m.result.get("new_best", false):
				_later(wait, "tt_best")


func _later(seconds: float, sound: String) -> void:
	get_tree().create_timer(seconds).timeout.connect(audio.play.bind(sound))


# ---------------------------------------------------------------- menus

func _on_node(n: Node) -> void:
	if n is BaseButton:
		n.pressed.connect(_pressed.bind(n))
		n.mouse_entered.connect(_hover.bind(n))
		n.focus_entered.connect(_hover.bind(n))


func _wire_menus(n: Node) -> void:
	_on_node(n)
	for c in n.get_children():
		_wire_menus(c)


func _hover(b: BaseButton) -> void:
	if not b.disabled and b.is_visible_in_tree():
		audio.play("ui_move")


## Buttons that leave or close something sound like "back"; everything else like "select".
func _pressed(b: BaseButton) -> void:
	var text := String(b.get("text")).to_lower() if b.get("text") != null else ""
	var back := false
	for word in ["back", "cancel", "close", "leave", "stop", "quit", "exit"]:
		if text.contains(word):
			back = true
	audio.play("ui_back" if back else "ui_select")

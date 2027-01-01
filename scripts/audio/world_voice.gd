extends Node
## The sounds that do not belong to a player: built pieces, the map's ambience and the music,
## the time trial, and menus. Like player_voice.gd it only watches and listens:
##   - built pieces: every child added to main's "Structures" node, and its `destroyed` signal
##   - time trial:   the public state of scripts/modes/time_trial.gd (passes, splits, result)
##   - menus:        every button that enters the scene tree

const Table = preload("res://scripts/audio/sound_table.gd")

var split_delay := 0.12          # s after the gate chime before the ahead / behind cue
var medal_delay := 0.9           # s after the finish before the medal
var best_delay := 1.1            # s after that before the "new best" flourish

var audio                         # scripts/audio/audio.gd
var main                          # scripts/main.gd

var _tt_state := 0
var _tt_passes := 0
var _tt_result := -100000


func _ready() -> void:
	process_physics_priority = 100    # after the game mode has updated
	var id := ""
	var maps_path := "res://scripts/world/maps.gd"
	if main.get("world") != null and ResourceLoader.exists(maps_path):
		id = load(maps_path).current_id()
	for bed in [Table.AMBIENCE.get(id, Table.AMBIENCE[""]), Table.MUSIC]:
		var l = audio.loop(bed)
		if l != null:
			l.level = 1.0

	var structures: Node = main.get_node_or_null("Structures")
	if structures != null:
		structures.child_entered_tree.connect(_on_piece)

	get_tree().node_added.connect(_on_node)
	_wire_menus(get_tree().root)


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
	else:
		var l = audio.loop(Table.UPDRAFT_LOOP, s, Vector3(0, 6, 0))
		if l != null:
			l.level = 1.0
	if Table.BUILT.has(key):
		audio.play(Table.BUILT[key], s.global_position)


func _piece_broken(melted: bool, s: Node) -> void:
	var how := "break"
	if melted:
		how = "melt"
	elif s.lifetime > 0.0 and s.age >= s.lifetime:
		how = "fade"
	var key := "%s:%s" % [s.element, how]
	if Table.BROKEN.has(key):
		audio.play(Table.BROKEN[key], s.global_position)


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

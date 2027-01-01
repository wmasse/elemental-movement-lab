extends Node
## Takes the one-off costs of "the first time" off the critical path.
##
## The first use of a hero, a kit, an effect or an ultimate used to stall the game while its
## scripts were compiled, its shaders loaded and its model file parsed (85 to 250 ms for a
## change of hero, also when ANOTHER player changed). This node does that work ahead of
## time, a little every frame, starting behind the home screen:
##   1. every script and shader under DIRS is loaded on a background thread, one at a time,
##      and kept (so it is never compiled twice)
##   2. each hero model is parsed once into the cache in scripts/characters/figure.gd
##   3. every look script with a `static func warm_up()` gets it called (shared meshes,
##      noise textures and materials that are otherwise built on the first cast)
## Main adds one of these on every scene load; after the first it has nothing to do.
## It only holds Resources (never nodes), so nothing outlives the scene tree.

const Figure = preload("res://scripts/characters/figure.gd")
const DIRS := ["res://scripts/characters", "res://scripts/elements", "res://scripts/looks",
	"res://scripts/ultimates", "res://scripts/pickups"]

static var _keep := {}      # path -> Script or Shader
static var _done := false

var _queue := PackedStringArray()
var _models := PackedStringArray()
var _looks: Array[Script] = []
var _loading := ""


static func is_done() -> bool:
	return _done


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if _done:
		queue_free()
		return
	var dirs := DIRS.duplicate()
	while not dirs.is_empty():
		var d: String = dirs.pop_back()
		for f in ResourceLoader.list_directory(d):
			if f.ends_with("/"):
				dirs.append(d.path_join(f.trim_suffix("/")))
			elif (f.ends_with(".gd") or f.ends_with(".gdshader")) and not _keep.has(d.path_join(f)):
				_queue.append(d.path_join(f))


func _process(_delta: float) -> void:
	if _loading != "":
		var status := ResourceLoader.load_threaded_get_status(_loading)
		if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			return
		if status == ResourceLoader.THREAD_LOAD_LOADED:
			_took(_loading, ResourceLoader.load_threaded_get(_loading))
		_loading = ""
	while not _queue.is_empty():
		var path := _queue[-1]
		_queue.remove_at(_queue.size() - 1)
		if ResourceLoader.has_cached(path):
			_took(path, load(path))
		elif ResourceLoader.load_threaded_request(path) == OK:
			_loading = path
			return
	if not _models.is_empty():
		var model := _models[-1]
		_models.remove_at(_models.size() - 1)
		var scene := Figure.load_glb(model)
		if scene != null:
			scene.free()
		return
	if not _looks.is_empty():
		_looks.pop_back().call("warm_up")
		return
	_done = true
	queue_free()


func _took(path: String, res: Resource) -> void:
	if res == null:
		return
	_keep[path] = res
	if not res is Script:
		return
	if path.begins_with("res://scripts/characters/"):
		var glb = res.get_script_constant_map().get("GLB")
		if glb is String:
			_models.append(glb)
	elif path.begins_with("res://scripts/looks/"):
		for m in res.get_script_method_list():
			if m["name"] == "warm_up" and m["flags"] & METHOD_FLAG_STATIC and m["args"].is_empty():
				_looks.append(res)
